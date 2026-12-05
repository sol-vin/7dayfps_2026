# Composable scene rebuild orchestration (`RebuildHandler`, `Aligner`, `Targetter`, `MultiMeshScatter`)
# for `solvin-trenchbroom`.

enum TargetVisibilityAction
  NONE     = 0
  TURN_ON  = 1
  TURN_OFF = 2
end

@[Tool]
node RebuildHandler < Node3D do
  signal on_rebuild

  @[Export]
  property rebuild_children : Bool = true

  @rebuilding_self : Bool = false

  @[ExportToolButton("Rebuild")]
  def rebuild_button_action : Void
    rebuild
  end

  def rebuild : Void
    return unless alive?
    return if @rebuilding_self
    @rebuilding_self = true
    begin
      Expressions.clear_node_cache!
      perform_rebuild_step
      if @rebuild_children
        rebuild_descendants!
      end
      SolvinTrenchbroom::Hooks.notify_rebuild_handler_completed!(self)
      emit(on_rebuild)
    ensure
      @rebuilding_self = false
    end
  end

  def perform_rebuild_step : Void
  end

  def resolve_references_root(explicit_ref : Godot::Node? = nil) : Godot::Node?
    return explicit_ref if explicit_ref && explicit_ref.alive?

    if direct = get_node_or_null("Map")
      return direct if direct.alive?
    end

    if p = get_parent
      if p.alive?
        if map_node = p.get_node_or_null("Map")
          return map_node if map_node.alive?
        end
      end
    end

    curr = get_parent
    while curr && curr.alive?
      if map_node = curr.get_node_or_null("Map")
        return map_node if map_node.alive?
      end
      if areas_node = curr.get_node_or_null("Areas")
        return areas_node if areas_node.alive?
      end
      curr = curr.get_parent
    end

    get_parent
  end

  def self.collect_pattern_list(target_array : Array(String)) : Array(String)
    list = [] of String
    target_array.each do |v|
      v.to_s.split(',').each do |part|
        clean = part.strip
        list << clean unless clean.empty? || list.includes?(clean)
      end
    end
    list
  end

  def resolve_target_nodes_in_root(
    root : Godot::Node?,
    patterns : Array(String),
    results : Array(Godot::Node),
    seen : Set(UInt64),
    include_references_only : Bool = false,
    skip_spawned_duplicates : Bool = false
  ) : Void
    return unless root && root.alive?

    patterns.each do |raw_pat|
      pat = raw_pat.strip
      next if pat.empty?

      candidates = [] of Godot::Node
      is_wildcard = pat.includes?('*') || pat.includes?('?')

      if !is_wildcard
        if direct = root.get_node_or_null(pat)
          candidates << direct if direct.alive?
        end
        if candidates.empty?
          query_pat = pat.includes?('/') ? pat : "**/#{pat}"
          candidates.concat(root * query_pat)
        end
      else
        query_pat = pat.includes?('/') ? pat : "**/#{pat}"
        candidates.concat(root * query_pat)
      end

      candidates.each do |ch|
        next unless ch.alive?
        next if ch.pointer == pointer
        next if skip_spawned_duplicates && ch.has_meta("aligner_id")
        is_ref = !include_references_only || ch.is_a?(ReferenceBrush) || ch.is_a?(ReferencePoint) || ch.is_a?(PlayerSpawn) || ch.has_meta("is_reference_node")
        if is_ref && !seen.includes?(ch.instance_id)
          seen << ch.instance_id
          results << ch
        end
      end
    end
  end

  def find_named_target(target_name : String, search_root : Godot::Node? = nil) : Godot::Node?
    find_matching_targets([target_name], search_root).first?
  end

  def find_matching_targets(
    patterns : Array(String),
    search_root : Godot::Node? = nil,
    include_references_only : Bool = false,
    skip_spawned_duplicates : Bool = false
  ) : Array(Godot::Node)
    results = [] of Godot::Node
    clean_patterns = patterns.map(&.strip).reject(&.empty?)
    return results if clean_patterns.empty?

    seen = Set(UInt64).new
    root = resolve_references_root(search_root)
    resolve_target_nodes_in_root(root, clean_patterns, results, seen, include_references_only, skip_spawned_duplicates)

    if search_root.nil?
      if p = get_parent
        if p.alive?
          p.children.each do |sib|
            next unless sib.alive?
            next if root && sib.pointer == root.not_nil!.pointer
            if (sib.has_method("verify") || sib.has_method("verify_and_build")) && sib.has_method("clear_children")
              resolve_target_nodes_in_root(sib, clean_patterns, results, seen, include_references_only, skip_spawned_duplicates)
            end
          end
          if root.nil? || p.pointer != root.not_nil!.pointer
            resolve_target_nodes_in_root(p, clean_patterns, results, seen, include_references_only, skip_spawned_duplicates)
          end
        end
      end
    end

    results
  end

  def self.apply_alignment_to_node!(
    dest : Godot::Node3D,
    target_node : Godot::Node,
    align_rotation : Bool = true,
    use_back_face_origin : Bool = false,
    scale_to_brush : Bool = false,
    position_offset : Vector3 = Vector3::ZERO,
    rotation_offset_deg : Vector3 = Vector3::ZERO,
    facing_material : Material? = nil
  ) : Bool
    return false unless dest.alive? && target_node.alive?
    t3d = target_node.godot_as?(Node3D)
    return false unless t3d && t3d.alive?

    target_world_basis = t3d.is_inside_tree ? t3d.global_basis : t3d.basis
    target_world_pos = t3d.is_inside_tree ? t3d.global_position : t3d.position
    computed_basis = target_world_basis
    brush_scale = Vector3.new(1.0_f32, 1.0_f32, 1.0_f32)

    if ps = t3d.godot_as?(PlayerSpawn)
      aabb = ps.player_hull_aabb
      brush_scale = Vector3.new(Math.max(aabb.size.x, 0.01_f32), Math.max(aabb.size.y, 0.01_f32), Math.max(aabb.size.z, 0.01_f32))
    elsif info = Helpers.get_facing_info(t3d, facing_material, allow_unfaced_fallback: false, fallback_facing_names: ["special/camera", "special/waypoint", "special/link", "special/marking_*"])
      local_origin = use_back_face_origin ? info.back_face_center : info.local_center
      target_world_pos = t3d.is_inside_tree ? t3d.to_global(local_origin) : (t3d.position + (target_world_basis * local_origin))
      computed_basis = target_world_basis * info.basis
      brush_scale = Vector3.new(Math.max(info.width, 0.01_f32), Math.max(info.height, 0.01_f32), Math.max(info.depth, 0.01_f32))
    elsif rb = t3d.godot_as?(ReferenceBrush)
      target_world_pos = rb.world_center
      aabb = rb.brush_aabb
      brush_scale = Vector3.new(Math.max(aabb.size.x, 0.01_f32), Math.max(aabb.size.y, 0.01_f32), Math.max(aabb.size.z, 0.01_f32))
    elsif t3d.has_meta("reference_center")
      local_c = t3d.get_meta_vector3("reference_center")
      target_world_pos = t3d.is_inside_tree ? t3d.to_global(local_c) : (t3d.position + (target_world_basis * local_c))
      if t3d.has_meta("reference_aabb_size")
        sz = t3d.get_meta_vector3("reference_aabb_size")
        brush_scale = Vector3.new(Math.max(sz.x, 0.01_f32), Math.max(sz.y, 0.01_f32), Math.max(sz.z, 0.01_f32))
      end
    elsif mi = Helpers.find_brush_mesh_instance(t3d)
      if mi.alive?
        aabb = mi.get_aabb
        local_c = aabb.position + (aabb.size * 0.5_f32)
        target_world_pos = t3d.is_inside_tree ? t3d.to_global(local_c) : (t3d.position + (target_world_basis * local_c))
        brush_scale = Vector3.new(Math.max(aabb.size.x, 0.01_f32), Math.max(aabb.size.y, 0.01_f32), Math.max(aabb.size.z, 0.01_f32))
      end
    end

    if align_rotation
      rot_basis = computed_basis.orthonormalized
      if rotation_offset_deg.length_squared > 0.00001_f32
        rad = Vector3.new(
          rotation_offset_deg.x * (Math::PI.to_f32 / 180.0_f32),
          rotation_offset_deg.y * (Math::PI.to_f32 / 180.0_f32),
          rotation_offset_deg.z * (Math::PI.to_f32 / 180.0_f32)
        )
        rot_basis = rot_basis * Basis.from_euler(rad)
      end
      if dest.is_inside_tree
        dest.global_basis = rot_basis
      else
        dest.basis = rot_basis
      end
    end

    active_basis = dest.is_inside_tree ? dest.global_basis : dest.basis
    final_pos = target_world_pos + (active_basis.orthonormalized * position_offset)
    if dest.is_inside_tree
      dest.global_position = final_pos
    else
      dest.position = final_pos
    end

    dest.scale = brush_scale if scale_to_brush
    true
  end

  private def rebuild_descendants! : Void
    children.each do |ch|
      rebuild_phase_1_recursive(ch) if ch.alive?
    end
    children.each do |ch|
      rebuild_phase_2_recursive(ch) if ch.alive?
    end
    SolvinTrenchbroom::Hooks.run_post_rebuild_passes!(self)
  end

  protected def resolve_authoring_scene_root(fallback_node : Godot::Node? = nil) : Godot::Node?
    if is_inside_tree
      if tree = get_tree
        if !tree.pointer.null? && tree.alive? && Helpers.scene_authoring_mode?(self)
          esr = tree.get_edited_scene_root
          return esr if !esr.pointer.null? && esr.alive?
        end
      end
    end
    if ow = get_owner
      return ow if !ow.pointer.null? && ow.alive?
    end
    if fb = fallback_node
      if fb.alive?
        if fb_ow = fb.get_owner
          return fb_ow if !fb_ow.pointer.null? && fb_ow.alive?
        end
        return fb if fb.is_a?(Level)
      end
    end
    self.is_a?(Level) ? self : nil
  end

  private def rebuild_phase_1_recursive(curr : Godot::Node) : Void
    return unless curr.alive?
    if rb = curr.godot_as?(ReferenceBrush)
      rb.rebuild
    elsif (curr.has_method("verify") || curr.has_method("verify_and_build")) && curr.has_method("clear_children")
      local_map = (curr.call_str("get", "local_map_file") rescue "")
      global_map = (curr.call_str("get", "global_map_file") rescue "")
      if !local_map.empty? || !global_map.empty?
        Attachment.clear_previously_attached!(self, source_map_name: curr.get_name.to_s)
        curr.call("build")
        if curr.alive? && !curr.has_method("on_build_complete")
          Attachment.reparent_attached_entities!(curr, self, resolve_authoring_scene_root(curr))
        end
      end
    elsif curr.has_method("rebuild_references")
      curr.call("rebuild_references")
    end
    curr.children.each do |ch|
      rebuild_phase_1_recursive(ch) if ch.alive?
    end
  end

  private def rebuild_phase_2_recursive(curr : Godot::Node) : Void
    return unless curr.alive?
    if rh = curr.godot_as?(RebuildHandler)
      scr = curr.get_script
      if !scr.null?
        Godot::Bridge.object_call(curr.pointer, "rebuild")
      else
        rh.rebuild
      end
      return
    end

    if tr = curr.godot_as?(Trigger)
      tr.rebuild
    elsif sg = curr.godot_as?(AreaSeamGate)
      sg.rebuild
    elsif ws = curr.godot_as?(WorldSpawn)
      ws.rebuild
    elsif il = curr.godot_as?(Illusion)
      il.rebuild
    elsif ps = curr.godot_as?(PlayerSpawn)
      ps.rebuild
    elsif btn = curr.godot_as?(InteractButton)
      btn.rebuild
    elsif SolvinTrenchbroom::Hooks.try_rebuild_node!(curr)
      # Rebuilt via registered addon/project Crystal rebuilder
    elsif curr.has_method("rebuild")
      curr.call("rebuild")
    end
    Helpers.apply_common_entity_properties!(curr)

    curr.children.each do |ch|
      rebuild_phase_2_recursive(ch) if ch.alive?
    end
  end
end

@[Tool]
node Aligner < RebuildHandler do
  METADATA_TAG = "aligner_id"

  @[Export]
  property references : Node? = nil

  @[Export]
  property targets : Array(String) = [] of String

  @[Export]
  property destination : Node? = nil

  @[Export]
  property spawn_copies : Bool = false

  @[Export]
  property align_rotation : Bool = true

  @[Export]
  property use_back_face_origin : Bool = false

  @[Export]
  property scale_to_brush : Bool = false

  @[Export]
  property position_offset : Vector3 = Vector3::ZERO

  @[Export]
  property rotation_offset_deg : Vector3 = Vector3::ZERO

  @[Export(range: 0.0_f32..180.0_f32, step: 1.0_f32)]
  property random_yaw_deg : Float32 = 0.0_f32

  @[Export(range: 0.0_f32..0.9_f32, step: 0.05_f32)]
  property random_scale_range : Float32 = 0.0_f32

  @[Export]
  property random_seed : Int32 = 1337

  @[Export]
  property facing_material : Material? = nil

  def facing_material : Material?
    if fm = @facing_material
      return fm if fm.alive?
    end
    @facing_material = Helpers.default_facing_material
  end

  getter last_spawned_count : Int32 = 0
  getter last_aligned_count : Int32 = 0

  def clear_spawned! : Int32
    dest_parent = resolve_destination_parent
    return 0 unless dest_parent && dest_parent.alive?
    my_id = get_instance_id.to_i64
    my_name = get_name.to_s
    to_remove = [] of Godot::Node

    dest_parent.children.each do |ch|
      next unless ch.alive?
      next if ch.pointer == pointer
      if ch.has_meta(METADATA_TAG)
        meta_str = ch.get_meta_str(METADATA_TAG) rescue ""
        meta_id = ch.get_meta_i64(METADATA_TAG) rescue -1_i64
        id_match = (meta_id == my_id) || (meta_str == my_id.to_s)
        name_match = (!my_name.empty? && meta_str == my_name)
        to_remove << ch if id_match || name_match
      end
    end

    removed = 0
    to_remove.each do |n|
      next unless n.alive?
      dest_parent.remove_child(n)
      n.queue_free
      removed += 1
    end
    removed
  end

  def perform_rebuild_step : Void
    clear_spawned!
    @last_spawned_count = 0
    @last_aligned_count = 0

    patterns = RebuildHandler.collect_pattern_list(@targets)
    return if patterns.empty?

    matched_targets = find_matching_targets(patterns, @references, skip_spawned_duplicates: true)
    return if matched_targets.empty?

    templates = [] of Godot::Node3D
    children.each do |ch|
      next unless ch.alive?
      if n3d = ch.godot_as?(Node3D)
        templates << n3d
      end
    end

    has_wildcard = patterns.any? { |p| p.includes?('*') || p.includes?('?') }
    should_spawn = !templates.empty? && (@spawn_copies || has_wildcard || patterns.size > 1 || matched_targets.size > 1)

    if !should_spawn
      templates.each { |tmpl| Helpers.turn_on(tmpl) if tmpl.alive? }
      first_target = matched_targets.first
      extra_rot = @rotation_offset_deg
      rng = Random.new(@random_seed.to_i64)
      if @random_yaw_deg > 0.001_f32
        yaw_jitter = (rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * @random_yaw_deg
        extra_rot = Vector3.new(extra_rot.x, extra_rot.y + yaw_jitter, extra_rot.z)
      end
      if RebuildHandler.apply_alignment_to_node!(
           self,
           first_target,
           align_rotation: @align_rotation,
           use_back_face_origin: @use_back_face_origin,
           scale_to_brush: @scale_to_brush,
           position_offset: @position_offset,
           rotation_offset_deg: extra_rot,
           facing_material: facing_material
         )
        if @random_scale_range > 0.001_f32
          factor = 1.0_f32 + (rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * @random_scale_range
          self.scale = self.scale * factor
        end
        @last_aligned_count = 1
      end
      return
    end

    dest_parent = resolve_destination_parent
    return unless dest_parent && dest_parent.alive?

    rng = Random.new(@random_seed.to_i64)
    my_tag = get_name.to_s.empty? ? get_instance_id.to_s : get_name.to_s
    scene_owner = resolve_scene_owner(dest_parent)

    matched_targets.each_with_index do |target_node, idx|
      next unless target_node.alive?
      template = templates[idx % templates.size]
      next unless template.alive?

      dup_node = template.duplicate(15_i64)
      next unless dup_node && dup_node.alive?
      dup_3d = dup_node.godot_as?(Node3D)
      if !dup_3d
        dup_node.queue_free
        next
      end

      dup_3d.set_name("#{template.get_name}_#{target_node.get_name}")
      dup_3d.set_meta(METADATA_TAG, my_tag)
      dest_parent.add_child(dup_3d)
      if scene_owner && scene_owner.alive?
        Attachment.assign_owner_recursive(dup_3d, scene_owner)
      end

      Helpers.turn_on(dup_3d)

      extra_rot = @rotation_offset_deg
      if @random_yaw_deg > 0.001_f32
        yaw_jitter = (rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * @random_yaw_deg
        extra_rot = Vector3.new(extra_rot.x, extra_rot.y + yaw_jitter, extra_rot.z)
      end

      RebuildHandler.apply_alignment_to_node!(
        dup_3d,
        target_node,
        align_rotation: @align_rotation,
        use_back_face_origin: @use_back_face_origin,
        scale_to_brush: @scale_to_brush,
        position_offset: @position_offset,
        rotation_offset_deg: extra_rot,
        facing_material: facing_material
      )

      if @random_scale_range > 0.001_f32
        factor = 1.0_f32 + (rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * @random_scale_range
        dup_3d.scale = dup_3d.scale * factor
      end

      if rh = dup_3d.godot_as?(RebuildHandler)
        rh.rebuild
      elsif !SolvinTrenchbroom::Hooks.try_rebuild_node!(dup_3d) && dup_3d.has_method("rebuild")
        dup_3d.call("rebuild")
      end

      @last_spawned_count += 1
      @last_aligned_count += 1
    end

    templates.each { |tmpl| Helpers.turn_off(tmpl) if tmpl.alive? }
  end

  private def resolve_destination_parent : Godot::Node?
    if d = @destination
      return d if d.alive?
    end
    get_parent
  end

  private def resolve_scene_owner(dest_parent : Godot::Node) : Godot::Node?
    resolve_authoring_scene_root(dest_parent)
  end
end

@[Tool]
node Targetter < RebuildHandler do
  signal target_processed(target : Node)
  signal targets_completed(count : Int32)

  @[Export]
  property search_root : Node? = nil

  @[Export]
  property targets : Array(String) = [] of String

  @[Export]
  property call_method_name : String = ""

  @[Export]
  property call_method_arg : String = ""

  @[Export]
  property set_properties : Dictionary = Dictionary.new

  @[Export]
  property override_material : Material? = nil

  @[ExportEnum(TargetVisibilityAction)]
  property visibility_action : Int32 = TargetVisibilityAction::NONE.value

  @[Export]
  property reparent_targets : Bool = false

  @[Export]
  property reparent_destination : Node? = nil

  @[Export]
  property run_on_ready : Bool = false

  getter last_processed_count : Int32 = 0
  getter last_processed_names : Array(String) = [] of String

  @deferred_ready_until_mount : Bool = false

  def _ready : Void
    return unless @run_on_ready
    return if Helpers.scene_authoring_mode?(self)
    if enclosing_level_mounting?
      @deferred_ready_until_mount = true
    else
      rebuild
    end
  end

  def notify_level_mount_completed! : Void
    return unless alive? && @deferred_ready_until_mount && @run_on_ready
    return if Helpers.scene_authoring_mode?(self)
    @deferred_ready_until_mount = false
    rebuild
  end

  def self.flush_deferred_mount_targetters!(root : Godot::Node) : Void
    return unless root.alive?
    if tgt = root.godot_as?(Targetter)
      tgt.notify_level_mount_completed!
    end
    root.children.each do |ch|
      next unless ch.alive?
      nm = ch.get_name.to_s
      next if nm == "Map" || (!ch.pointer.null? && ch.has_method("verify_and_build"))
      flush_deferred_mount_targetters!(ch)
    end
  end

  private def enclosing_level_mounting? : Bool
    curr = get_parent
    while curr && curr.alive?
      if curr.has_meta("level_mounting_in_progress") && (curr.call_bool("get_meta", "level_mounting_in_progress") rescue false)
        return true
      end
      curr = curr.get_parent
    end
    false
  end

  private def warn_unserializable_persist_lambdas! : Void
    return unless Helpers.scene_authoring_mode?(self) && !@run_on_ready
    return if @pointer.null? || !alive?
    scr = call_obj_as(Godot::Script, "get_script") rescue nil
    return unless scr && !scr.pointer.null? && scr.alive?
    src = scr.call_str("get_source_code") rescue ""
    return if src.empty?
    if src.includes?("CONNECT_PERSIST") && src.matches?(/\.connect\s*\(\s*func\s*\(/)
      Godot.log_warn(
        "Targetter",
        "'#{get_name}' connects an anonymous 'func(...)' lambda with CONNECT_PERSIST; Godot's PackedScene saver cannot serialize anonymous lambdas into .tscn files. Connect a named method on '#{get_name}' or enable run_on_ready = true."
      )
    end
  end

  def perform_rebuild_step : Void
    @last_processed_count = 0
    @last_processed_names.clear
    warn_unserializable_persist_lambdas!

    matched = resolve_all_targets
    if matched.empty?
      emit(targets_completed, 0_i64)
      return
    end

    matched.each do |target|
      next unless target.alive?
      process_single_target!(target)
      @last_processed_count += 1
      @last_processed_names << target.get_name.to_s
      emit(target_processed, target)
    end

    emit(targets_completed, @last_processed_count.to_i64)
  end

  def process_single_target!(target : Godot::Node) : Void
    return unless target.alive?

    vis_mode = TargetVisibilityAction.from_value?(@visibility_action) || TargetVisibilityAction::NONE
    case vis_mode
    when TargetVisibilityAction::TURN_ON
      Helpers.turn_on(target)
    when TargetVisibilityAction::TURN_OFF
      Helpers.turn_off(target)
    end

    if !@set_properties.empty?
      @set_properties.keys.each do |k_var|
        prop_key = k_var.as_s rescue ""
        next if prop_key.empty?
        target.set(prop_key, @set_properties[k_var])
      end
    end

    if mat = @override_material
      apply_material_recursive(target, mat) if mat.alive?
    end

    if @reparent_targets
      dest = (@reparent_destination && @reparent_destination.try(&.alive?)) ? @reparent_destination.not_nil! : self
      if target.pointer != dest.pointer && target.get_parent.try(&.pointer) != dest.pointer
        saved_xform = nil
        if t3d = target.godot_as?(Node3D)
          saved_xform = t3d.is_inside_tree ? t3d.global_transform : t3d.transform
        end
        old_owner = target.get_owner
        old_parent = target.get_parent
        from_func_map = !!(old_parent && old_parent.alive? &&
                           (old_parent.has_method("verify") || old_parent.has_method("verify_and_build")) &&
                           old_parent.has_method("clear_children"))
        src_map_name = (from_func_map && old_parent) ? old_parent.get_name.to_s : ""
        if p = old_parent
          p.remove_child(target) if p.alive?
        end
        dest.add_child(target)
        if from_func_map
          target.set_meta(Attachment::FROM_MAP_META, true)
          target.set_meta(Attachment::SOURCE_MAP_META, src_map_name) unless src_map_name.empty?
        end
        if saved_xform && (t3d = target.godot_as?(Node3D))
          if t3d.is_inside_tree
            t3d.global_transform = saved_xform
          else
            t3d.transform = saved_xform
          end
        end
        scene_owner = resolve_authoring_scene_root(dest) || old_owner || get_owner
        if scene_owner && scene_owner.alive?
          Attachment.assign_owner_recursive(target, scene_owner)
        end
      end
    end

    SolvinTrenchbroom::Hooks.notify_targetter_processed!(self, target)

    clean_method = @call_method_name.strip
    invoke_target_method(target, clean_method, @call_method_arg) unless clean_method.empty?

    if !@pointer.null? && (Godot::Bridge.object_call_ret_bool(@pointer, "has_method", "target") rescue false)
      if !(call_bool("has_connections", "target_processed") rescue false)
        Godot::Bridge.object_call(@pointer, "target", target)
      end
    end

    children.each do |ch|
      next unless ch.alive?
      if ch.has_method("_on_targetter_process")
        ch.call("_on_targetter_process", target)
      end
    end
  end

  def resolve_all_targets : Array(Godot::Node)
    patterns = RebuildHandler.collect_pattern_list(@targets)
    return [] of Godot::Node if patterns.empty?

    results = [] of Godot::Node
    seen = Set(UInt64).new

    search_roots = [] of Godot::Node
    if sr = @search_root
      search_roots << sr if sr.alive?
    else
      if p = get_parent
        if p.alive?
          if map_node = p.get_node_or_null("Map")
            search_roots << map_node if map_node.alive?
          end
          p.children.each do |sib|
            next unless sib.alive?
            if (sib.has_method("verify") || sib.has_method("verify_and_build")) && sib.has_method("clear_children")
              search_roots << sib unless search_roots.any? { |r| r.pointer == sib.pointer }
            end
          end
          search_roots << p
        end
      end
      if refs = resolve_references_root
        search_roots << refs if refs.alive? && !search_roots.any? { |r| r.pointer == refs.pointer }
      end
    end

    search_roots.each do |root|
      next unless root.alive?
      resolve_target_nodes_in_root(root, patterns, results, seen, include_references_only: false, skip_spawned_duplicates: false)
    end

    results
  end

  private def apply_material_recursive(curr : Godot::Node, mat : Material) : Void
    return unless curr.alive?
    if mi = curr.godot_as?(MeshInstance3D)
      mi.set_material_override(mat)
    end
    curr.children.each { |ch| apply_material_recursive(ch, mat) if ch.alive? }
  end

  private def invoke_target_method(target : Godot::Node, method_name : String, arg : String) : Void
    return unless target.alive?
    if method_name == "rebuild"
      if rh = target.godot_as?(RebuildHandler)
        rh.rebuild
        return
      elsif tr = target.godot_as?(Trigger)
        tr.rebuild
        return
      elsif sg = target.godot_as?(AreaSeamGate)
        sg.rebuild
        return
      elsif ws = target.godot_as?(WorldSpawn)
        ws.rebuild
        return
      elsif il = target.godot_as?(Illusion)
        il.rebuild
        return
      elsif SolvinTrenchbroom::Hooks.try_rebuild_node!(target)
        return
      end
    elsif method_name == "turn_on"
      Helpers.turn_on(target)
      return
    elsif method_name == "turn_off"
      Helpers.turn_off(target)
      return
    end

    if target.has_method(method_name)
      if arg.empty?
        target.call(method_name)
      else
        target.call(method_name, arg)
      end
    end
  end
end

@[Tool]
node MultiMeshScatter < RebuildHandler do
  @[Export]
  property references : Node? = nil

  @[Export]
  property targets : Array(String) = [] of String

  @[Export(range: 1..10000, step: 1)]
  property instance_count : Int32 = 32

  @[Export]
  property random_seed : Int32 = 42

  @[Export]
  property random_yaw : Bool = true

  @[Export]
  property min_scale : Float32 = 0.85_f32

  @[Export]
  property max_scale : Float32 = 1.15_f32

  def perform_rebuild_step : Void
    patterns = RebuildHandler.collect_pattern_list(@targets)
    return if patterns.empty?
    matched = find_matching_targets(patterns, @references)
    return if matched.empty?
    target_node = matched.first
    return unless target_node && target_node.alive?

    aabb = if rb = target_node.godot_as?(ReferenceBrush)
             rb.brush_aabb
           elsif target_node.has_meta("reference_aabb_size")
             AABB.new(target_node.get_meta_vector3("reference_aabb_pos"), target_node.get_meta_vector3("reference_aabb_size"))
           elsif mi = Helpers.find_brush_mesh_instance(target_node)
             mi.get_aabb
           else
             AABB.new(Vector3.new(-1.0_f32, 0.0_f32, -1.0_f32), Vector3.new(2.0_f32, 0.0_f32, 2.0_f32))
           end

    if t3d = target_node.godot_as?(Node3D)
      if is_inside_tree && t3d.is_inside_tree
        global_transform = t3d.global_transform
      else
        transform = t3d.transform
      end
    end

    mmi = godot_as?(MultiMeshInstance3D) || get_node_or_null("MultiMeshInstance3D").try(&.godot_as?(MultiMeshInstance3D))
    if !mmi
      children.each do |ch|
        if found = ch.godot_as?(MultiMeshInstance3D)
          mmi = found
          break
        end
      end
    end
    return unless mmi && mmi.alive?

    mm = mmi.get_multimesh
    if !mm || !mm.alive?
      mm = Godot.create(MultiMesh)
      mm.set_transform_format(MultiMesh::TransformFormat::Transform3d)
      mmi.set_multimesh(mm)
    elsif mm.get_instance_count > 0
      mm.set_instance_count(0_i64)
      mm.set_transform_format(MultiMesh::TransformFormat::Transform3d)
    else
      mm.set_transform_format(MultiMesh::TransformFormat::Transform3d)
    end
    count = Math.max(@instance_count, 0)
    mm.set_instance_count(count.to_i64)

    rng = Random.new(@random_seed.to_i64)
    s_min = Math.min(@min_scale, @max_scale)
    s_max = Math.max(@min_scale, @max_scale)

    count.times do |i|
      rx = aabb.position.x + rng.next_float.to_f32 * aabb.size.x
      ry = aabb.position.y + rng.next_float.to_f32 * aabb.size.y
      rz = aabb.position.z + rng.next_float.to_f32 * aabb.size.z
      pos = Vector3.new(rx, ry, rz)

      b = Basis.identity
      if @random_yaw
        yaw = rng.next_float.to_f32 * (Math::PI.to_f32 * 2.0_f32)
        b = Basis.from_euler(Vector3.new(0.0_f32, yaw, 0.0_f32))
      end
      sc = s_min + rng.next_float.to_f32 * (s_max - s_min)
      b = b.scaled(Vector3.new(sc, sc, sc))

      mm.set_instance_transform(i.to_i64, Transform3D.new(b, pos))
    end
  end
end
