# TrenchBroom & FuncGodot map entities (`WorldSpawn`, `Illusion`, `ReferenceBrush`, `ReferencePoint`,
# `PlayerSpawn`) and the `Attachment` reparenting system for `solvin-trenchbroom`.

module Attachment
  extend self

  META_KEY        = "attach_to"
  FROM_MAP_META   = "attached_from_map"
  SOURCE_MAP_META = "attached_source_map"

  def make_list(map_node : Godot::Node) : Hash(String, Godot::Node)
    list = Hash(String, Godot::Node).new
    return list unless map_node.alive?
    map_node.children.each do |ch|
      next unless ch.alive?
      list[ch.get_name.to_s] = ch
    end
    list
  end

  def handle(props : Godot::Dictionary) : String
    if props.has_key?("attach_to")
      return props["attach_to"].as_s rescue ""
    end
    ""
  end

  def apply_property(node : Godot::Node, props : Godot::Dictionary) : String
    return "" unless node.alive?
    target = handle(props)
    if !target.empty?
      node.set_meta(META_KEY, target)
      return target
    end
    ""
  end

  def run(
    list : Hash(String, Godot::Node),
    node : Godot::Node,
    scene_root : Godot::Node? = nil
  ) : Bool
    return false unless node.alive?
    target = ""
    if node.has_meta(META_KEY)
      target = node.get_meta_str(META_KEY)
    end
    if target.empty?
      if alive_inst = Godot::Bridge.find_alive_instance(node.pointer)
        if alive_inst.responds_to?(:attach_to)
          target = alive_inst.attach_to
        end
      end
    end
    return false if target.empty?

    dest = list[target]?
    return false unless dest && dest.alive?
    return false if dest.pointer == node.pointer

    saved_global_xf : Godot::Transform3D? = nil
    if n3d = node.godot_as?(Godot::Node3D)
      saved_global_xf = n3d.is_inside_tree ? n3d.global_transform : n3d.get_transform
    end

    owner_node = scene_root || node.get_owner || dest.get_owner
    src_map_name = node.get_parent.try { |p| p.alive? ? p.get_name.to_s : "" } || ""
    Helpers.clear_owner_recursively(node)
    if parent = node.get_parent
      parent.remove_child(node) if parent.alive?
    end
    dest.add_child(node)
    node.set_meta(FROM_MAP_META, true)
    node.set_meta(SOURCE_MAP_META, src_map_name) unless src_map_name.empty?

    if xf = saved_global_xf
      if n3d = node.godot_as?(Godot::Node3D)
        if n3d.is_inside_tree
          n3d.global_transform = xf
        elsif dest_3d = dest.godot_as?(Godot::Node3D)
          n3d.set_transform(dest_3d.get_transform.affine_inverse * xf)
        else
          n3d.set_transform(xf)
        end
      end
    end

    if root = owner_node
      if root.alive? && (root.pointer == dest.pointer || root.is_ancestor_of(dest))
        assign_owner_recursive(node, root)
      end
    end
    true
  end

  def find_target_node(search_root : Godot::Node?, target_name : String) : Godot::Node?
    return nil unless search_root && search_root.alive?
    clean = target_name.strip
    return nil if clean.empty?

    if !clean.includes?('*') && !clean.includes?('?')
      if direct = search_root.get_node_or_null(clean)
        return direct if direct.alive?
      end
      return search_root if search_root.get_name.to_s == clean
    end

    query_pat = clean.includes?('/') ? clean : "**/#{clean}"
    matches = search_root * query_pat
    matches.each do |node|
      return node if node.alive?
    end
    nil
  end

  def attach_entity!(
    entity : Godot::Node,
    target_name : String,
    attachments_root : Godot::Node? = nil,
    fallback_root : Godot::Node? = nil,
    scene_root : Godot::Node? = nil
  ) : Bool
    return false unless entity.alive? && !target_name.empty?

    primary_root = attachments_root || entity.get_parent
    dest = find_target_node(primary_root, target_name) || find_target_node(fallback_root, target_name)
    return false unless dest && dest.alive?
    return false if dest.pointer == entity.pointer

    saved_global_xf : Godot::Transform3D? = nil
    if n3d = entity.godot_as?(Godot::Node3D)
      saved_global_xf = n3d.is_inside_tree ? n3d.global_transform : n3d.get_transform
    end

    src_map_name = entity.get_parent.try { |p| p.alive? ? p.get_name.to_s : "" } || ""
    Helpers.clear_owner_recursively(entity)
    if parent = entity.get_parent
      parent.remove_child(entity) if parent.alive?
    end
    dest.add_child(entity)
    entity.set_meta(FROM_MAP_META, true)
    entity.set_meta(SOURCE_MAP_META, src_map_name) unless src_map_name.empty?

    if xf = saved_global_xf
      if n3d = entity.godot_as?(Godot::Node3D)
        if n3d.is_inside_tree
          n3d.global_transform = xf
        elsif dest_3d = dest.godot_as?(Godot::Node3D)
          n3d.set_transform(dest_3d.get_transform.affine_inverse * xf)
        else
          n3d.set_transform(xf)
        end
      end
    end

    if root = scene_root
      if root.alive? && (root.pointer == dest.pointer || root.is_ancestor_of(dest))
        assign_owner_recursive(entity, root)
      end
    end
    true
  end

  def assign_owner_recursive(node : Godot::Node, owner_node : Godot::Node) : Void
    return unless node.alive? && owner_node.alive?
    node.set_owner(owner_node) if node.pointer != owner_node.pointer
    Helpers.set_owner_recursively(owner_node, node)
  end

  def reparent_attached_entities!(
    map_node : Godot::Node,
    attachments_root : Godot::Node? = nil,
    scene_root : Godot::Node? = nil
  ) : Int32
    return 0 unless map_node.alive?
    primary = attachments_root || map_node
    fallback = scene_root || map_node.get_parent || map_node

    to_attach = [] of Tuple(Godot::Node, String)
    map_node.children.each do |ch|
      next unless ch.alive?
      target = ""
      if ch.has_meta(META_KEY)
        target = ch.get_meta_str(META_KEY)
      end
      if target.empty?
        if alive_inst = Godot::Bridge.find_alive_instance(ch.pointer)
          if alive_inst.responds_to?(:attach_to)
            target = alive_inst.attach_to
          end
        end
      end
      to_attach << {ch, target} unless target.empty?
    end

    count = 0
    to_attach.each do |entity, target_name|
      count += 1 if attach_entity!(entity, target_name, primary, fallback, scene_root)
    end
    count
  end

  def clear_previously_attached!(root : Godot::Node?, source_map_name : String? = nil) : Int32
    return 0 unless root && root.alive?
    removed = 0
    to_remove = [] of Godot::Node
    stack = [root.as(Godot::Node)]
    while !stack.empty?
      curr = stack.shift
      next unless curr.alive?
      if curr.has_meta(FROM_MAP_META) && (curr.call_bool("get_meta", FROM_MAP_META) rescue false)
        matches_source = true
        if src_filter = source_map_name
          if !src_filter.empty? && curr.has_meta(SOURCE_MAP_META)
            recorded_src = curr.get_meta_str(SOURCE_MAP_META) rescue ""
            matches_source = recorded_src.empty? || recorded_src == src_filter
          end
        end
        if matches_source
          to_remove << curr
          next
        end
      end
      curr.children.each { |ch| stack << ch if ch.alive? }
    end
    to_remove.each do |n|
      next unless n.alive?
      if p = n.get_parent
        p.remove_child(n) if p.alive?
      end
      n.queue_free
      removed += 1
    end
    removed
  end
end

@[Tool]
node WorldSpawn < AnimatableBody3D do
  @[Export]
  property func_godot_properties : Dictionary = Dictionary.new

  def func_godot_properties=(props : Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if alive?
  end

  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta(Attachment::META_KEY, val) if alive?
  end

  @[ExportToolButton("Rebuild WorldSpawn")]
  def rebuild_button_action : Void
    rebuild
  end

  def _ready : Void
    set_meta(Attachment::META_KEY, @attach_to) unless @attach_to.empty?
    SolvinTrenchbroom::Hooks.notify_brush_ready!(self)
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props)
    if props.has_key?("attach_to")
      s = props["attach_to"].as_s rescue ""
      self.attach_to = s
    end
    if props.has_key?("SyncToPhysics")
      v = props["SyncToPhysics"]
      sync = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0")))
      set_sync_to_physics(sync)
    else
      set_sync_to_physics(false)
    end
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    Helpers.apply_entity_name(self, @func_godot_properties) unless @func_godot_properties.empty?
    if mi = Helpers.find_brush_mesh_instance(self)
      if mi.alive?
        mi.set_name("Mesh")
        if @func_godot_properties.has_key?("has_mesh")
          v = @func_godot_properties["has_mesh"]
          show_mesh = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0")))
          mi.set_visible(show_mesh)
        end
      end
    end
    if @func_godot_properties.has_key?("has_collision")
      v = @func_godot_properties["has_collision"]
      has_col = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0")))
      children.each do |ch|
        if cs = ch.godot_as?(CollisionShape3D)
          cs.set_disabled(!has_col) if cs.alive?
        end
      end
    end
    if @func_godot_properties.has_key?("has_occlusion")
      v = @func_godot_properties["has_occlusion"]
      has_occ = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0")))
      children.each do |ch|
        if occ = ch.godot_as?(OccluderInstance3D)
          occ.set_visible(has_occ) if occ.alive?
        end
      end
    end
    rebuild
  end

  def rebuild : Void
    return unless alive?
    SolvinTrenchbroom::Hooks.notify_brush_rebuilt!(self, false)
    if @func_godot_properties.has_key?("has_mesh")
      v = @func_godot_properties["has_mesh"]
      show_mesh = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0")))
      children.each do |ch|
        if cmi = ch.godot_as?(MeshInstance3D)
          cmi.set_visible(show_mesh) if cmi.alive?
        end
      end
    end
    Helpers.apply_common_entity_properties!(self)
  end

  def resolve_scene_root : Godot::Node?
    if is_inside_tree
      if tree = get_tree
        if Helpers.scene_authoring_mode?(self)
          if esr = tree.get_edited_scene_root
            return esr if !esr.pointer.null? && esr.alive?
          end
        end
        if cs = tree.get_current_scene
          return cs if !cs.pointer.null? && cs.alive?
        end
      end
    end
    if ow = get_owner
      return ow if ow.alive?
    end
    cur : Godot::Node = self
    while p = cur.get_parent
      break unless p.alive?
      cur = p
    end
    cur
  end
end

@[Tool]
node Illusion < Node3D do
  @[Export]
  property func_godot_properties : Dictionary = Dictionary.new

  def func_godot_properties=(props : Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if alive?
  end

  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta(Attachment::META_KEY, val) if alive?
  end

  @[ExportToolButton("Rebuild Illusion")]
  def rebuild_button_action : Void
    rebuild
  end

  def _ready : Void
    set_meta(Attachment::META_KEY, @attach_to) unless @attach_to.empty?
    SolvinTrenchbroom::Hooks.notify_brush_ready!(self)
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props)
    if props.has_key?("attach_to")
      s = props["attach_to"].as_s rescue ""
      self.attach_to = s
    end
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    Helpers.apply_entity_name(self, @func_godot_properties) unless @func_godot_properties.empty?
    if mi = Helpers.find_brush_mesh_instance(self)
      mi.set_name("Mesh") if mi.alive?
    end
    rebuild
  end

  def rebuild : Void
    return unless alive?
    SolvinTrenchbroom::Hooks.notify_brush_rebuilt!(self, false)
    if @func_godot_properties.has_key?("has_mesh")
      v = @func_godot_properties["has_mesh"]
      show_mesh = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0")))
      children.each do |ch|
        if cmi = ch.godot_as?(MeshInstance3D)
          cmi.set_visible(show_mesh) if cmi.alive?
        end
      end
    end
    Helpers.apply_common_entity_properties!(self)
  end

  def resolve_scene_root : Godot::Node?
    if is_inside_tree
      if tree = get_tree
        if Helpers.scene_authoring_mode?(self)
          if esr = tree.get_edited_scene_root
            return esr if !esr.pointer.null? && esr.alive?
          end
        end
        if cs = tree.get_current_scene
          return cs if !cs.pointer.null? && cs.alive?
        end
      end
    end
    if ow = get_owner
      return ow if ow.alive?
    end
    cur : Godot::Node = self
    while p = cur.get_parent
      break unless p.alive?
      cur = p
    end
    cur
  end
end

@[Tool]
node ReferenceBrush < Node3D do
  @[Export]
  property func_godot_properties : Dictionary = Dictionary.new

  def func_godot_properties=(props : Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if alive?
  end

  @[Export]
  property facing_material : Material? = nil

  def facing_material : Material?
    if fm = @facing_material
      return fm if fm.alive?
    end
    @facing_material = Helpers.default_facing_material
  end

  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta(Attachment::META_KEY, val) if alive?
  end

  @[ExportGroup("Path3D Waypoint Settings")]
  @[Export(range: -1.0_f32..2.0_f32, step: 0.05_f32)]
  property curve_tension : Float32 = -1.0_f32

  @[Export]
  property sharp_corner : Bool = false

  @[Export(range: -1.0_f32..50.0_f32, step: 0.1_f32)]
  property handle_in_length : Float32 = -1.0_f32

  @[Export(range: -1.0_f32..50.0_f32, step: 0.1_f32)]
  property handle_out_length : Float32 = -1.0_f32

  @[Export]
  property handle_in : Vector3 = Vector3::ZERO

  @[Export]
  property handle_out : Vector3 = Vector3::ZERO

  @[Export(range: -1..1, step: 1)]
  property use_facing_tangent : Int32 = -1

  @[Export]
  property scale_tangent_by_brush : Bool = false

  @[Export(range: -360.0_f32..360.0_f32, step: 1.0_f32)]
  property tilt_deg : Float32 = 0.0_f32

  @[Export]
  property path_offset : Vector3 = Vector3::ZERO

  @[Export]
  property path_index : Int32 = -1

  def reference_name : String
    get_name.to_s
  end

  def reference_name=(val : String)
    set_name(val) if alive? && !val.empty?
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props)
    Helpers.apply_point_entity_angles!(self, props)
    if props.has_key?("attach_to")
      s = props["attach_to"].as_s rescue ""
      self.attach_to = s
    end
    apply_path_waypoint_properties!(props)
    set_meta("is_reference_node", true)
  end

  def apply_path_waypoint_properties!(props : Dictionary) : Void
    if props.has_key?("curve_tension")
      @curve_tension = Helpers.parse_float(props["curve_tension"], @curve_tension)
    elsif props.has_key?("tension")
      @curve_tension = Helpers.parse_float(props["tension"], @curve_tension)
    end
    if props.has_key?("sharp_corner")
      @sharp_corner = Helpers.parse_bool(props["sharp_corner"], @sharp_corner)
    elsif props.has_key?("corner")
      @sharp_corner = Helpers.parse_bool(props["corner"], @sharp_corner)
    elsif props.has_key?("sharp")
      @sharp_corner = Helpers.parse_bool(props["sharp"], @sharp_corner)
    end
    if props.has_key?("handle_in_length")
      @handle_in_length = Helpers.parse_float(props["handle_in_length"], @handle_in_length)
    elsif props.has_key?("in_length")
      @handle_in_length = Helpers.parse_float(props["in_length"], @handle_in_length)
    end
    if props.has_key?("handle_out_length")
      @handle_out_length = Helpers.parse_float(props["handle_out_length"], @handle_out_length)
    elsif props.has_key?("out_length")
      @handle_out_length = Helpers.parse_float(props["out_length"], @handle_out_length)
    end
    if props.has_key?("handle_in")
      s = (props["handle_in"].as_s rescue "").strip
      if !s.empty?
        @handle_in = Helpers.parse_vector3(props["handle_in"], @handle_in)
        set_meta("has_explicit_handle_in", true) if alive?
      end
    elsif props.has_key?("point_in")
      s = (props["point_in"].as_s rescue "").strip
      if !s.empty?
        @handle_in = Helpers.parse_vector3(props["point_in"], @handle_in)
        set_meta("has_explicit_handle_in", true) if alive?
      end
    end
    if props.has_key?("handle_out")
      s = (props["handle_out"].as_s rescue "").strip
      if !s.empty?
        @handle_out = Helpers.parse_vector3(props["handle_out"], @handle_out)
        set_meta("has_explicit_handle_out", true) if alive?
      end
    elsif props.has_key?("point_out")
      s = (props["point_out"].as_s rescue "").strip
      if !s.empty?
        @handle_out = Helpers.parse_vector3(props["point_out"], @handle_out)
        set_meta("has_explicit_handle_out", true) if alive?
      end
    end
    if props.has_key?("use_facing_tangent")
      @use_facing_tangent = Helpers.parse_int(props["use_facing_tangent"], @use_facing_tangent).clamp(-1, 1)
    end
    if props.has_key?("scale_tangent_by_brush")
      @scale_tangent_by_brush = Helpers.parse_bool(props["scale_tangent_by_brush"], @scale_tangent_by_brush)
    end
    if props.has_key?("tilt_deg")
      @tilt_deg = Helpers.parse_float(props["tilt_deg"], @tilt_deg)
    elsif props.has_key?("tilt")
      @tilt_deg = Helpers.parse_float(props["tilt"], @tilt_deg)
    end
    if props.has_key?("path_offset")
      @path_offset = Helpers.parse_vector3(props["path_offset"], @path_offset)
    elsif props.has_key?("offset")
      @path_offset = Helpers.parse_vector3(props["offset"], @path_offset)
    end
    if props.has_key?("path_index")
      @path_index = Helpers.parse_int(props["path_index"], @path_index)
    elsif props.has_key?("order")
      @path_index = Helpers.parse_int(props["order"], @path_index)
    end
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    rebuild
  end

  def rebuild : Void
    return unless alive?
    set_meta("is_reference_node", true)

    Helpers.get_facing_info(
      self,
      facing_material,
      allow_unfaced_fallback: false,
      fallback_facing_names: ["special/camera", "special/waypoint", "special/link", "special/marking_*"]
    )

    if mi = Helpers.find_brush_mesh_instance(self)
      if mi.alive?
        aabb = mi.get_aabb
        set_meta("reference_aabb_pos", aabb.position)
        set_meta("reference_aabb_size", aabb.size)
        set_meta("reference_center", aabb.position + (aabb.size * 0.5_f32))
        mi.set_visible(false)
      end
    end
    Helpers.apply_common_entity_properties!(self)
  end

  def brush_aabb : AABB
    if has_meta("reference_aabb_size")
      return AABB.new(get_meta_vector3("reference_aabb_pos"), get_meta_vector3("reference_aabb_size"))
    end
    if mi = Helpers.find_brush_mesh_instance(self)
      return mi.get_aabb if mi.alive?
    end
    AABB.new(Vector3.new(-0.5_f32, -0.5_f32, -0.5_f32), Vector3.new(1.0_f32, 1.0_f32, 1.0_f32))
  end

  def world_center : Vector3
    local_c = has_meta("reference_center") ? get_meta_vector3("reference_center") : (brush_aabb.position + brush_aabb.size * 0.5_f32)
    is_inside_tree ? to_global(local_c) : (position + local_c)
  end
end

@[Tool]
node ReferencePoint < Marker3D do
  @[Export]
  property func_godot_properties : Dictionary = Dictionary.new

  def func_godot_properties=(props : Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if alive?
  end

  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta(Attachment::META_KEY, val) if alive?
  end

  @[ExportGroup("Path3D Waypoint Settings")]
  @[Export(range: -1.0_f32..2.0_f32, step: 0.05_f32)]
  property curve_tension : Float32 = -1.0_f32

  @[Export]
  property sharp_corner : Bool = false

  @[Export(range: -1.0_f32..50.0_f32, step: 0.1_f32)]
  property handle_in_length : Float32 = -1.0_f32

  @[Export(range: -1.0_f32..50.0_f32, step: 0.1_f32)]
  property handle_out_length : Float32 = -1.0_f32

  @[Export]
  property handle_in : Vector3 = Vector3::ZERO

  @[Export]
  property handle_out : Vector3 = Vector3::ZERO

  @[Export(range: -1..1, step: 1)]
  property use_facing_tangent : Int32 = -1

  @[Export]
  property scale_tangent_by_brush : Bool = false

  @[Export(range: -360.0_f32..360.0_f32, step: 1.0_f32)]
  property tilt_deg : Float32 = 0.0_f32

  @[Export]
  property path_offset : Vector3 = Vector3::ZERO

  @[Export]
  property path_index : Int32 = -1

  def reference_name : String
    get_name.to_s
  end

  def reference_name=(val : String)
    set_name(val) if alive? && !val.empty?
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props)
    Helpers.apply_point_entity_angles!(self, props)
    if props.has_key?("attach_to")
      s = props["attach_to"].as_s rescue ""
      self.attach_to = s
    end
    apply_path_waypoint_properties!(props)
    set_meta("is_reference_node", true)
  end

  def apply_path_waypoint_properties!(props : Dictionary) : Void
    if props.has_key?("curve_tension")
      @curve_tension = Helpers.parse_float(props["curve_tension"], @curve_tension)
    elsif props.has_key?("tension")
      @curve_tension = Helpers.parse_float(props["tension"], @curve_tension)
    end
    if props.has_key?("sharp_corner")
      @sharp_corner = Helpers.parse_bool(props["sharp_corner"], @sharp_corner)
    elsif props.has_key?("corner")
      @sharp_corner = Helpers.parse_bool(props["corner"], @sharp_corner)
    elsif props.has_key?("sharp")
      @sharp_corner = Helpers.parse_bool(props["sharp"], @sharp_corner)
    end
    if props.has_key?("handle_in_length")
      @handle_in_length = Helpers.parse_float(props["handle_in_length"], @handle_in_length)
    elsif props.has_key?("in_length")
      @handle_in_length = Helpers.parse_float(props["in_length"], @handle_in_length)
    end
    if props.has_key?("handle_out_length")
      @handle_out_length = Helpers.parse_float(props["handle_out_length"], @handle_out_length)
    elsif props.has_key?("out_length")
      @handle_out_length = Helpers.parse_float(props["out_length"], @handle_out_length)
    end
    if props.has_key?("handle_in")
      s = (props["handle_in"].as_s rescue "").strip
      if !s.empty?
        @handle_in = Helpers.parse_vector3(props["handle_in"], @handle_in)
        set_meta("has_explicit_handle_in", true) if alive?
      end
    elsif props.has_key?("point_in")
      s = (props["point_in"].as_s rescue "").strip
      if !s.empty?
        @handle_in = Helpers.parse_vector3(props["point_in"], @handle_in)
        set_meta("has_explicit_handle_in", true) if alive?
      end
    end
    if props.has_key?("handle_out")
      s = (props["handle_out"].as_s rescue "").strip
      if !s.empty?
        @handle_out = Helpers.parse_vector3(props["handle_out"], @handle_out)
        set_meta("has_explicit_handle_out", true) if alive?
      end
    elsif props.has_key?("point_out")
      s = (props["point_out"].as_s rescue "").strip
      if !s.empty?
        @handle_out = Helpers.parse_vector3(props["point_out"], @handle_out)
        set_meta("has_explicit_handle_out", true) if alive?
      end
    end
    if props.has_key?("use_facing_tangent")
      @use_facing_tangent = Helpers.parse_int(props["use_facing_tangent"], @use_facing_tangent).clamp(-1, 1)
    end
    if props.has_key?("scale_tangent_by_brush")
      @scale_tangent_by_brush = Helpers.parse_bool(props["scale_tangent_by_brush"], @scale_tangent_by_brush)
    end
    if props.has_key?("tilt_deg")
      @tilt_deg = Helpers.parse_float(props["tilt_deg"], @tilt_deg)
    elsif props.has_key?("tilt")
      @tilt_deg = Helpers.parse_float(props["tilt"], @tilt_deg)
    end
    if props.has_key?("path_offset")
      @path_offset = Helpers.parse_vector3(props["path_offset"], @path_offset)
    elsif props.has_key?("offset")
      @path_offset = Helpers.parse_vector3(props["offset"], @path_offset)
    end
    if props.has_key?("path_index")
      @path_index = Helpers.parse_int(props["path_index"], @path_index)
    elsif props.has_key?("order")
      @path_index = Helpers.parse_int(props["order"], @path_index)
    end
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    set_meta("is_reference_node", true)
    Helpers.apply_common_entity_properties!(self)
  end
end

@[Tool]
node PlayerSpawn < Marker3D do
  PLAYER_WIDTH      = 0.813_f32
  PLAYER_HEIGHT     = 1.829_f32
  PLAYER_EYE_HEIGHT = 1.626_f32

  @[Export]
  property spawn_id : String = "default"

  @[Export]
  property is_default : Bool = true

  @[Export]
  property auto_align_player : Bool = true

  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta(Attachment::META_KEY, val) if alive?
  end

  @[Export]
  property func_godot_properties : Dictionary = Dictionary.new

  def func_godot_properties=(props : Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if alive?
  end

  @[ExportToolButton("Align Player Here")]
  def align_player_button_action : Void
    align_player!
  end

  def _ready : Void
    apply_reference_metadata!
    set_process(Engine.is_editor_hint)
    if @is_default && @auto_align_player && !Helpers.scene_authoring_mode?(self) && !inside_streamed_level?
      call_deferred("align_player_deferred")
    end
  end

  def align_player_deferred : Void
    align_player! if alive? && @is_default && @auto_align_player && !inside_streamed_level?
  end

  private def inside_streamed_level? : Bool
    curr : Godot::Node? = get_parent
    while curr && !curr.pointer.null? && curr.alive?
      if curr.has_meta("streamed_at_runtime") && (curr.call_bool("get_meta", "streamed_at_runtime") rescue false)
        return true
      end
      curr = curr.get_parent
    end
    false
  end

  def _process(_delta : Float64) : Void
    unless Engine.is_editor_hint
      set_process(false) unless @pointer.null?
      return
    end
    return unless alive? && Diorite::DebugDrawManager.active_count > 0 && is_inside_tree && is_visible_in_tree
    draw_diorite_spawn_gizmo
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    @func_godot_properties = props
    raw_name = props.has_key?("name") ? (props["name"].as_s rescue "").strip : ""
    if !raw_name.empty?
      Helpers.apply_entity_name(self, props)
    else
      set_name("player_spawn")
    end
    Helpers.apply_point_entity_angles!(self, props)

    if props.has_key?("spawn_id")
      s = (props["spawn_id"].as_s rescue "").strip
      @spawn_id = s unless s.empty?
    end
    if props.has_key?("is_default")
      v = props["is_default"]
      @is_default = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0" && v.as_s.downcase != "false" rescue true)))
    end
    if props.has_key?("auto_align_player")
      v = props["auto_align_player"]
      @auto_align_player = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0" && v.as_s.downcase != "false" rescue true)))
    end
    if props.has_key?("attach_to")
      s = props["attach_to"].as_s rescue ""
      self.attach_to = s
    end
    apply_reference_metadata!
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    apply_reference_metadata!
    align_player! if @is_default && @auto_align_player
  end

  def rebuild : Void
    return unless alive?
    apply_reference_metadata!
    align_player! if @is_default && @auto_align_player
    Helpers.apply_common_entity_properties!(self)
  end

  def player_hull_aabb : AABB
    half_w = PLAYER_WIDTH * 0.5_f32
    AABB.new(
      Vector3.new(-half_w, 0.0_f32, -half_w),
      Vector3.new(PLAYER_WIDTH, PLAYER_HEIGHT, PLAYER_WIDTH)
    )
  end

  def align_player!(search_root : Godot::Node? = nil) : Bool
    return false unless alive?
    player = SolvinTrenchbroom::Hooks.find_player(search_root || self)
    return false unless player && player.alive?
    SolvinTrenchbroom::Hooks.align_player_to_spawn!(player, self)
  end

  private def apply_reference_metadata! : Void
    return unless alive?
    set_meta("is_reference_node", true)
    aabb = player_hull_aabb
    set_meta("reference_aabb_pos", aabb.position)
    set_meta("reference_aabb_size", aabb.size)
    set_meta("reference_center", aabb.position + (aabb.size * 0.5_f32))
  end

  private def draw_diorite_spawn_gizmo : Void
    xf = global_transform
    hull_center = xf * Vector3.new(0.0_f32, PLAYER_HEIGHT * 0.5_f32, 0.0_f32)
    hull_size = Vector3.new(PLAYER_WIDTH, PLAYER_HEIGHT, PLAYER_WIDTH)
    col = Color.new(0.31_f32, 0.86_f32, 0.47_f32, 0.9_f32)

    DebugDraw.obb_3d(hull_center, hull_size, xf.basis, col)
    eye_pos = xf * Vector3.new(0.0_f32, PLAYER_EYE_HEIGHT, 0.0_f32)
    look_tip = xf * Vector3.new(0.0_f32, PLAYER_EYE_HEIGHT, -0.65_f32)
    DebugDraw.sphere_3d(eye_pos, 0.07_f32, Color.new(0.2_f32, 0.95_f32, 1.0_f32, 0.95_f32))
    DebugDraw.arrow_3d(eye_pos, look_tip, Color.new(0.2_f32, 0.95_f32, 1.0_f32, 0.95_f32), 0.14_f32)
  end
end
