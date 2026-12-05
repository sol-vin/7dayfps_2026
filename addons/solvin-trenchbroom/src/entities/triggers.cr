# Spatial triggers (`Trigger`, `PlaneTrigger`, `Sightline`) for `solvin-trenchbroom`.

@[Tool]
node Trigger < Area3D do
  @[Export]
  property trigger_size : Vector3 = Vector3.new(2.0_f32, 2.0_f32, 2.0_f32)

  @[Export]
  property one_shot : Bool = false

  @[Export]
  property show_debug : Bool = true

  @[Export]
  property debug_color : Color = SolvinTrenchbroom::DebugColors::YELLOW

  @[Export]
  property facing_material : Material? = nil

  def facing_material : Material?
    if fm = @facing_material
      return fm if fm.alive?
    end
    @facing_material = Helpers.default_facing_material
  end

  @[ExportGroup("Signal Expressions")]
  signal_expr on_enter
  signal_expr on_exit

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
    set_meta("attach_to", val) if alive?
  end

  signal triggered(body : Godot::Node3D)
  signal trigger_exited(body : Godot::Node3D)

  @has_fired : Bool = false
  @last_trigger_size : Vector3 = Vector3::ZERO
  @pending_size_hash : UInt64 = 0_u64
  @last_size_hash : UInt64 = 0_u64
  @rebuild_debounce : Float64 = 0.0_f64
  @cached_trimesh_edges : Array(Tuple(Vector3, Vector3)) = [] of Tuple(Vector3, Vector3)
  @cached_shape_aabb_id : UInt64 = 0_u64
  @cached_shape_aabb : AABB = AABB.new(Vector3::ZERO, Vector3::ZERO)

  def initialize(pointer : Void* = Pointer(Void).null)
    super(pointer)
    if !pointer.null? && alive?
      if get_collision_layer == 1_u32 && get_collision_mask == 1_u32
        set_collision_layer(0_u32)
        set_collision_mask(2_u32)
      end
    end
  end

  @[ExportToolButton("Rebuild Trigger Shape")]
  def rebuild : Void
    return unless alive?
    ensure_default_trigger_layers!
    apply_brush_bounds!
    ensure_collision_shape
    Helpers.apply_common_entity_properties!(self)
    @last_trigger_size = @trigger_size
    @last_size_hash = @trigger_size.hash.to_u64!
    @pending_size_hash = @last_size_hash
    @rebuild_debounce = 0.0_f64
  end

  def _ready : Void
    set_meta("attach_to", @attach_to) unless @attach_to.empty?
    rebuild
    if !Helpers.scene_authoring_mode?(self)
      body_entered.connect { |body| handle_body_entered(body) }
      body_exited.connect { |body| handle_body_exited(body) }
    end
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props)
    if props.has_key?("one_shot")
      v = props["one_shot"]
      @one_shot = (v.as_bool rescue (v.as_i64 != 0 rescue (v.as_s != "0")))
    end
    if props.has_key?("show_debug")
      v = props["show_debug"]
      @show_debug = (v.as_bool rescue (v.as_i64 != 0 rescue true))
    end
    if props.has_key?("on_enter")
      @on_enter = (props["on_enter"].as_s rescue "").strip
    end
    if props.has_key?("on_exit")
      @on_exit = (props["on_exit"].as_s rescue "").strip
    end
    @attach_to = Attachment.apply_property(self, props)
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    apply_brush_bounds!
    rebuild
  end

  protected def fallback_facing_patterns : Array(String)
    ["special/trigger", "special/marking_*"]
  end

  protected def resolve_scene_owner : Godot::Node?
    if is_inside_tree
      if tree = get_tree
        if !tree.pointer.null? && tree.alive? && Helpers.scene_authoring_mode?(self)
          if esr = tree.get_edited_scene_root
            if !esr.pointer.null? && esr.alive? && (esr.pointer == pointer || esr.is_ancestor_of(self))
              return esr
            end
          end
        end
      end
    end
    if ow = get_owner
      return ow if !ow.pointer.null? && ow.alive?
    end
    return self if has_meta("serialize_on_rebuild")
    nil
  end

  protected def ensure_default_trigger_layers! : Void
    return unless alive?
    props = Helpers.resolve_entity_properties(self, @func_godot_properties)
    has_custom_layer = props && props.has_key?("collision_layer") && !(props["collision_layer"].as_s rescue props["collision_layer"].to_s).strip.empty?
    has_custom_mask = props && props.has_key?("collision_mask") && !(props["collision_mask"].as_s rescue props["collision_mask"].to_s).strip.empty?
    if !has_custom_layer && !has_custom_mask
      cur_layer = get_collision_layer
      cur_mask = get_collision_mask
      if (cur_layer == 1_u32 && cur_mask == 1_u32) || (cur_layer == 2_u32 && cur_mask == 2_u32)
        set_collision_layer(0_u32)
        set_collision_mask(2_u32)
      end
    end
  end

  protected def resolve_entity_collision_mode : Int32
    if props = Helpers.resolve_entity_properties(self, @func_godot_properties)
      if props.has_key?("collision")
        return Helpers.parse_int(props["collision"], -1).clamp(-1, 4)
      end
    end
    -1
  end

  protected def compute_brush_local_transform(
    info : Helpers::FacingInfo,
    raw_mi : Godot::MeshInstance3D?
  ) : Tuple(Transform3D, Vector3)
    if info.has_facing_surface
      sz = Vector3.new(Math.max(0.2_f32, info.width), Math.max(0.2_f32, info.height), Math.max(0.2_f32, info.depth))
      return {Transform3D.new(info.basis.orthonormalized, info.local_center), sz}
    end

    sz = if raw_mi && raw_mi.alive? && (aabb = Helpers.compute_combined_local_aabb(self, [raw_mi]))
           Vector3.new(Math.max(0.2_f32, aabb.size.x), Math.max(0.2_f32, aabb.size.y), Math.max(0.2_f32, aabb.size.z))
         elsif has_meta("trigger_unfaced_size")
           get_meta_vector3("trigger_unfaced_size")
         else
           Vector3.new(Math.max(0.2_f32, info.width), Math.max(0.2_f32, info.height), Math.max(0.2_f32, info.depth))
         end
    {Transform3D::IDENTITY, sz}
  end

  private def find_func_godot_collision_shape : CollisionShape3D?
    children.each do |ch|
      next unless ch.alive?
      if cs = ch.godot_as?(CollisionShape3D)
        cn = cs.get_name.to_s
        if cn != "TriggerShape" && cn != "AutoTriggerShape" && cn.ends_with?("_collision_shape") && cs.get_shape
          return cs
        end
      end
    end
    nil
  end

  private def build_transformed_brush_mesh(mesh : Godot::Mesh, local_xf : Transform3D) : ArrayMesh
    combined = Godot.create(ArrayMesh)
    st = Godot.create(SurfaceTool)
    surf_count = mesh.get_surface_count
    surf_count.times do |s|
      st.begin(Mesh::PrimitiveType::PrimitiveTriangles)
      st.append_from(mesh, s.to_i64, local_xf)
      st.commit(combined)
    end
    combined
  end

  private def cache_wireframe_edges_from_mesh!(mesh : Godot::Mesh, local_xf : Transform3D) : Void
    @cached_trimesh_edges.clear
    return unless Engine.is_editor_hint
    am = mesh.godot_as?(ArrayMesh)
    return unless am && am.alive?
    mdt = Godot.create(MeshDataTool)
    seen = Set(UInt64).new
    max_edges = 512

    quantize_pt = ->(v : Vector3) : UInt64 do
      qx = (v.x * 256.0_f32).round.to_i64 & 0x1FFFFF_i64
      qy = (v.y * 256.0_f32).round.to_i64 & 0x1FFFFF_i64
      qz = (v.z * 256.0_f32).round.to_i64 & 0x1FFFFF_i64
      ((qx.to_u64 << 42) | (qy.to_u64 << 21) | qz.to_u64)
    end

    surf_count = am.get_surface_count
    surf_count.times do |s|
      break if @cached_trimesh_edges.size >= max_edges
      next unless am.surface_get_primitive_type(s.to_i64) == Mesh::PrimitiveType::PrimitiveTriangles
      next unless mdt.create_from_surface(am, s.to_i64) == Godot::Error::Ok
      fc = mdt.get_face_count.to_i32
      fc.times do |fi|
        break if @cached_trimesh_edges.size >= max_edges
        i0 = mdt.get_face_vertex(fi.to_i64, 0_i64)
        i1 = mdt.get_face_vertex(fi.to_i64, 1_i64)
        i2 = mdt.get_face_vertex(fi.to_i64, 2_i64)
        p0 = local_xf * mdt.get_vertex(i0)
        p1 = local_xf * mdt.get_vertex(i1)
        p2 = local_xf * mdt.get_vertex(i2)
        [{p0, p1}, {p1, p2}, {p2, p0}].each do |(a, b)|
          break if @cached_trimesh_edges.size >= max_edges
          ka = quantize_pt.call(a)
          kb = quantize_pt.call(b)
          next if ka == kb
          lo = ka < kb ? ka : kb
          hi = ka < kb ? kb : ka
          edge_key = lo &* 1099511628211_u64 ^ hi
          @cached_trimesh_edges << {a, b} if seen.add?(edge_key)
        end
      end
    end
  end

  private def upsert_trigger_shape!(shape : Shape3D?, col_mode : Int32) : CollisionShape3D
    trig_cs = get_node_or_null("TriggerShape").try(&.godot_as?(CollisionShape3D))
    if !trig_cs
      trig_cs = Godot.create(CollisionShape3D)
      trig_cs.set_name("TriggerShape")
      add_child(trig_cs)
    end
    trig_cs.set_transform(Transform3D::IDENTITY)
    if shape && shape.alive?
      if concave = shape.godot_as?(ConcavePolygonShape3D)
        concave.set_backface_collision_enabled(true)
      end
      trig_cs.set_shape(shape)
    end
    trig_cs.set_disabled(col_mode == 0)
    Helpers.set_owner_if_in_editor(trig_cs, resolve_scene_owner)

    if auto_cs = get_node_or_null("AutoTriggerShape")
      if auto_cs.alive?
        remove_child(auto_cs)
        auto_cs.queue_free
      end
    end
    trig_cs
  end

  def apply_brush_bounds! : Bool
    return false unless alive?
    raw_mi = Helpers.find_brush_mesh_instance(self)
    has_live_brush_mesh = false
    if rmi = raw_mi
      if rmi.alive? && rmi.pointer != self.pointer
        if (m = rmi.get_mesh) && m.alive? && m.get_surface_count > 0
          has_live_brush_mesh = true
        end
      end
    end

    col_mode = resolve_entity_collision_mode

    if has_live_brush_mesh && (rmi = raw_mi)
      m = rmi.get_mesh.not_nil!
      if info = Helpers.get_facing_info(self, facing_material, allow_unfaced_fallback: true, fallback_facing_names: fallback_facing_patterns)
        delta_xf, new_size = compute_brush_local_transform(info, rmi)
        if delta_xf == Transform3D::IDENTITY
          set_meta("trigger_unfaced_size", new_size)
        elsif has_meta("trigger_unfaced_size")
          remove_meta("trigger_unfaced_size")
        end

        local_mesh_xf = delta_xf.affine_inverse * rmi.get_transform
        fg_cs = find_func_godot_collision_shape
        fg_concave = fg_cs.try(&.get_shape).try(&.godot_as?(ConcavePolygonShape3D))

        built_shape : Shape3D? = nil
        case col_mode
        when 1
          src_mesh = local_mesh_xf == Transform3D::IDENTITY ? m : build_transformed_brush_mesh(m, local_mesh_xf)
          built_shape = src_mesh.create_convex_shape(true, false) if src_mesh.get_surface_count > 0
        when 3
          box = Godot.create(BoxShape3D)
          box.set_size(new_size)
          built_shape = box
        when 4
          cyl = Godot.create(CylinderShape3D)
          cyl.set_height(new_size.y)
          cyl.set_radius(Math.max(0.05_f32, Math.max(new_size.x, new_size.z) * 0.5_f32))
          built_shape = cyl
        else
          if delta_xf == Transform3D::IDENTITY && rmi.get_transform == Transform3D::IDENTITY && fg_concave && fg_concave.alive?
            built_shape = fg_concave
          elsif local_mesh_xf == Transform3D::IDENTITY
            built_shape = m.create_trimesh_shape
          else
            combined = build_transformed_brush_mesh(m, local_mesh_xf)
            built_shape = combined.create_trimesh_shape if combined.get_surface_count > 0
          end
        end

        cache_wireframe_edges_from_mesh!(m, local_mesh_xf)
        upsert_trigger_shape!(built_shape, col_mode)

        remove_child(rmi)
        rmi.queue_free
        Helpers.clear_direct_collision_shapes(self, ["TriggerShape"])

        if delta_xf != Transform3D::IDENTITY
          old_xf = get_transform
          new_origin = old_xf * delta_xf.origin
          new_basis = (old_xf.basis * delta_xf.basis).orthonormalized
          set_transform(Transform3D.new(new_basis, new_origin))
        end

        @trigger_size = new_size
        return true
      end
    end

    if fg_cs = find_func_godot_collision_shape
      if sh = fg_cs.get_shape
        if sh.alive?
          if rmi = raw_mi
            if rmi.alive? && rmi.pointer != self.pointer
              remove_child(rmi)
              rmi.queue_free
            end
          end
          upsert_trigger_shape!(sh, col_mode)
          Helpers.clear_direct_collision_shapes(self, ["TriggerShape"])
          dbg = sh.get_debug_mesh
          if dbg.alive?
            aabb = dbg.get_aabb
            if aabb.size.length_squared > 1e-6_f32
              @trigger_size = Vector3.new(Math.max(0.2_f32, aabb.size.x), Math.max(0.2_f32, aabb.size.y), Math.max(0.2_f32, aabb.size.z))
              set_meta("trigger_unfaced_size", @trigger_size)
            end
          end
          return true
        end
      end
    end

    has_existing_trig_shape = false
    if existing_ts = get_node_or_null("TriggerShape").try(&.godot_as?(CollisionShape3D))
      if existing_ts.alive? && (sh = existing_ts.get_shape) && sh.alive?
        has_existing_trig_shape = true
        if concave = sh.godot_as?(ConcavePolygonShape3D)
          concave.set_backface_collision_enabled(true)
        end
        existing_ts.set_disabled(col_mode == 0)
        Helpers.set_owner_if_in_editor(existing_ts, resolve_scene_owner)
      end
    end

    if has_meta("trigger_unfaced_size")
      @trigger_size = get_meta_vector3("trigger_unfaced_size")
      return true
    elsif info = Helpers.load_cached_facing_info(self, nil)
      _, sz = compute_brush_local_transform(info, nil)
      @trigger_size = sz
      return true
    end

    has_existing_trig_shape
  end

  def handle_body_entered(body : Godot::Node3D) : Void
    return if Engine.is_editor_hint
    return unless body.alive?
    return if @one_shot && @has_fired
    return unless accepts_body?(body)

    @has_fired = true
    run_on_enter(body)
    on_triggered(body)
    emit(triggered, body)
  end

  def handle_body_exited(body : Godot::Node3D) : Void
    return if Engine.is_editor_hint
    return unless body.alive?
    return unless accepts_body?(body)

    run_on_exit(body)
    on_trigger_exited(body)
    emit(trigger_exited, body)
  end

  def accepts_body?(body : Godot::Node3D) : Bool
    SolvinTrenchbroom::Hooks.is_player_node?(body)
  end

  def on_triggered(_body : Godot::Node3D) : Void
  end

  def on_trigger_exited(_body : Godot::Node3D) : Void
  end

  def _process(delta : Float64) : Void
    if Engine.is_editor_hint
      if Helpers.tool_poll_frame?(self, delta, @last_size_hash, @pending_size_hash, @rebuild_debounce) &&
         Helpers.should_rebuild_tool_node?(
           @trigger_size.hash.to_u64!,
           pointerof(@last_size_hash),
           pointerof(@pending_size_hash),
           pointerof(@rebuild_debounce),
           delta,
           self
         )
        rebuild
      end
    end
    if @show_debug && Engine.is_editor_hint && Diorite::DebugDrawManager.active_count > 0
      draw_diorite_gizmos
    end
  end

  def draw_diorite_gizmos : Void
    drawn_custom = false
    children.each do |ch|
      if cs = ch.godot_as?(CollisionShape3D)
        next unless cs.alive? && cs.get_name != "AutoTriggerShape"
        if sh = cs.get_shape
          next unless sh.alive?
          pos = cs.global_position
          bas = cs.global_basis
          if box = sh.godot_as?(BoxShape3D)
            DebugDraw.obb_3d(pos, box.get_size, bas, @debug_color)
            drawn_custom = true
          elsif sph = sh.godot_as?(SphereShape3D)
            DebugDraw.sphere_3d(pos, sph.get_radius.to_f32, @debug_color)
            drawn_custom = true
          elsif cyl = sh.godot_as?(CylinderShape3D)
            DebugDraw.cylinder_3d(pos, cyl.get_radius.to_f32, cyl.get_height.to_f32, @debug_color)
            drawn_custom = true
          elsif sh.godot_as?(ConcavePolygonShape3D) || sh.godot_as?(ConvexPolygonShape3D)
            if !@cached_trimesh_edges.empty?
              gxf = cs.global_transform
              @cached_trimesh_edges.each do |(a, b)|
                DebugDraw.line_3d(gxf * a, gxf * b, @debug_color)
              end
            else
              sid = sh.instance_id
              if @cached_shape_aabb_id != sid
                dbg = sh.get_debug_mesh
                if dbg.alive?
                  @cached_shape_aabb = dbg.get_aabb
                  @cached_shape_aabb_id = sid
                end
              end
              if @cached_shape_aabb.size.length_squared > 1e-6_f32
                center_world = cs.global_transform * (@cached_shape_aabb.position + @cached_shape_aabb.size * 0.5_f32)
                DebugDraw.obb_3d(center_world, @cached_shape_aabb.size, bas, @debug_color)
              else
                DebugDraw.obb_3d(global_position, @trigger_size, global_basis, @debug_color)
              end
            end
            drawn_custom = true
          end
        end
      end
    end

    DebugDraw.obb_3d(global_position, @trigger_size, global_basis, @debug_color) unless drawn_custom

    from_pos = global_position
    Expressions.resolve_gizmo_targets(self, @on_enter, @on_exit).each do |n3d|
      DebugDraw.arrow_3d(from_pos, n3d.global_position, @debug_color, 0.16_f32) if n3d.alive?
    end
  end

  protected def ensure_collision_shape : Void
    ow = resolve_scene_owner
    children.each do |ch|
      if cs = ch.godot_as?(CollisionShape3D)
        if cs.alive? && cs.get_name != "AutoTriggerShape" && cs.get_shape
          Helpers.set_owner_if_in_editor(cs, ow)
          return
        end
      end
    end

    auto_cs = get_node_or_null("AutoTriggerShape").try(&.godot_as?(CollisionShape3D))
    if !auto_cs
      auto_cs = Godot.create(CollisionShape3D)
      auto_cs.set_name("AutoTriggerShape")
      add_child(auto_cs)
    end
    Helpers.set_owner_if_in_editor(auto_cs, ow)
    box = auto_cs.get_shape.try(&.godot_as?(BoxShape3D)) || Godot.create(BoxShape3D)
    box.set_size(@trigger_size)
    auto_cs.set_shape(box)
  end
end

@[Tool]
node PlaneTrigger < Trigger do
  @[ExportGroup("Signal Expressions")]
  signal_expr on_front_to_back
  signal_expr on_back_to_front
  signal_expr on_enter_front
  signal_expr on_enter_back

  signal triggered_front_to_back
  signal triggered_back_to_front
  signal entered_front
  signal entered_back

  @entered_front : Bool = false

  def initialize(pointer : Void* = Pointer(Void).null)
    super(pointer)
    @debug_color = SolvinTrenchbroom::DebugColors::LIME_GREEN
    @trigger_size = Vector3.new(2.5_f32, 2.5_f32, 0.6_f32)
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    super(props)
    if props.has_key?("on_front_to_back")
      @on_front_to_back = (props["on_front_to_back"].as_s rescue "").strip
    end
    if props.has_key?("on_back_to_front")
      @on_back_to_front = (props["on_back_to_front"].as_s rescue "").strip
    end
    if props.has_key?("on_enter_front")
      @on_enter_front = (props["on_enter_front"].as_s rescue "").strip
    end
    if props.has_key?("on_enter_back")
      @on_enter_back = (props["on_enter_back"].as_s rescue "").strip
    end
  end

  protected def compute_brush_local_transform(
    info : Helpers::FacingInfo,
    _raw_mi : Godot::MeshInstance3D?
  ) : Tuple(Transform3D, Vector3)
    front_basis = Helpers.basis_from_axes(-info.right, info.up, -info.normal).orthonormalized
    sz = Vector3.new(Math.max(0.2_f32, info.width), Math.max(0.2_f32, info.height), Math.max(0.2_f32, info.depth))
    {Transform3D.new(front_basis, info.local_center), sz}
  end

  def bisect_plane : Plane
    Plane.new(Vector3::FORWARD, 0.0_f32)
  end

  def point_on_front?(world_pos : Vector3) : Bool
    local_p = to_local(world_pos)
    bisect_plane.distance_to(local_p) > 0.0_f32
  end

  def on_triggered(body : Godot::Node3D) : Void
    @entered_front = point_on_front?(body.global_position)
    if @entered_front
      run_on_enter_front(body)
      emit(entered_front)
    else
      run_on_enter_back(body)
      emit(entered_back)
    end
  end

  def on_trigger_exited(body : Godot::Node3D) : Void
    exited_front = point_on_front?(body.global_position)
    if @entered_front && !exited_front
      on_front_to_back(body)
      run_on_front_to_back(body)
      emit(triggered_front_to_back)
    elsif !@entered_front && exited_front
      on_back_to_front(body)
      run_on_back_to_front(body)
      emit(triggered_back_to_front)
    end
  end

  def on_front_to_back(_body : Godot::Node3D) : Void
  end

  def on_back_to_front(_body : Godot::Node3D) : Void
  end

  def draw_diorite_gizmos : Void
    super
    pos = global_position
    front_dir = (global_basis * Vector3::FORWARD).normalized
    back_dir = (global_basis * Vector3::BACK).normalized
    plane_sz = Vector2.new(@trigger_size.x, @trigger_size.y)

    DebugDraw.plane_3d(pos, front_dir, plane_sz, SolvinTrenchbroom::DebugColors::LIME_GREEN)
    DebugDraw.arrow_3d(pos, pos + front_dir * 1.0_f32, SolvinTrenchbroom::DebugColors::LIME_GREEN, 0.2_f32)
    DebugDraw.arrow_3d(pos, pos + back_dir * 1.0_f32, SolvinTrenchbroom::DebugColors::RED, 0.2_f32)

    Expressions.resolve_gizmo_targets(self, @on_front_to_back, @on_back_to_front, @on_enter_front, @on_enter_back).each do |n3d|
      DebugDraw.arrow_3d(pos, n3d.global_position, @debug_color, 0.16_f32) if n3d.alive?
    end
  end
end

@[Tool]
node Sightline < Trigger do
  @[Export(range: -1.0_f32..1.0_f32, step: 0.05_f32)]
  property min_look_dot : Float32 = 0.5_f32

  @[Export(range: 0.0_f32..100.0_f32, step: 0.5_f32)]
  property max_distance : Float32 = 25.0_f32

  @[ExportGroup("Signal Expressions")]
  signal_expr on_viewed
  signal_expr on_lost

  signal sightline_viewed
  signal sightline_lost

  @is_viewed : Bool = false
  @on_screen : Bool = false

  def initialize(pointer : Void* = Pointer(Void).null)
    super(pointer)
    @debug_color = SolvinTrenchbroom::DebugColors::PINK
  end

  protected def fallback_facing_patterns : Array(String)
    ["special/sightline", "special/trigger", "special/marking_*"]
  end

  protected def compute_brush_local_transform(
    info : Helpers::FacingInfo,
    _raw_mi : Godot::MeshInstance3D?
  ) : Tuple(Transform3D, Vector3)
    sz = Vector3.new(Math.max(0.2_f32, info.width), Math.max(0.2_f32, info.height), Math.max(0.2_f32, info.depth))
    {Transform3D.new(info.basis.orthonormalized, info.local_center), sz}
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    super(props)
    Helpers.apply_point_entity_angles!(self, props)
    if props.has_key?("min_look_dot")
      @min_look_dot = (props["min_look_dot"].as_f64 rescue @min_look_dot.to_f64).to_f32.clamp(-1.0_f32, 1.0_f32)
    end
    if props.has_key?("max_distance")
      @max_distance = Math.max(0.0_f32, (props["max_distance"].as_f64 rescue @max_distance.to_f64).to_f32)
    end
    if props.has_key?("on_viewed")
      @on_viewed = (props["on_viewed"].as_s rescue "").strip
    end
    if props.has_key?("on_lost")
      @on_lost = (props["on_lost"].as_s rescue "").strip
    end
  end

  def _ready : Void
    super
    ensure_notifier
  end

  def rebuild : Void
    super
    ensure_notifier if alive?
  end

  def viewed_by_camera?(cam_pos : Vector3, cam_forward : Vector3) : Bool
    fwd = cam_forward.normalized
    target_pt = global_position
    if is_inside_tree
      local_cam = to_local(cam_pos)
      local_fwd = (global_basis.inverse * fwd).normalized
      half = @trigger_size * 0.5_f32
      t_ray = Math.max(0.0_f32, -local_cam.dot(local_fwd))
      ray_pt = local_cam + local_fwd * t_ray
      clamped_local = Vector3.new(
        ray_pt.x.clamp(-half.x, half.x),
        ray_pt.y.clamp(-half.y, half.y),
        ray_pt.z.clamp(-half.z, half.z)
      )
      target_pt = to_global(clamped_local)
    end

    to_target = target_pt - cam_pos
    dist = to_target.length
    return false if @max_distance > 0.0_f32 && dist > @max_distance
    return true if dist <= 1e-4_f32
    dir = to_target / dist
    fwd.dot(dir) >= @min_look_dot
  end

  def on_screen_entered : Void
    @on_screen = true
  end

  def on_screen_exited : Void
    @on_screen = false
    update_sightline_view!(false)
  end

  def update_sightline_view!(now_viewed : Bool) : Void
    if now_viewed && !@is_viewed
      return if @one_shot && @has_fired
      @has_fired = true
      @is_viewed = true
      run_on_viewed
      emit(sightline_viewed)
    elsif !now_viewed && @is_viewed
      @is_viewed = false
      run_on_lost
      emit(sightline_lost)
    end
  end

  def _process(delta : Float64) : Void
    super(delta)
    return if Engine.is_editor_hint
    return unless @on_screen

    if vp = get_viewport
      if cam = vp.get_camera_3d
        if cam.alive?
          cam_fwd = cam.global_basis * Vector3::FORWARD
          now_viewed = viewed_by_camera?(cam.global_position, cam_fwd)
          update_sightline_view!(now_viewed)
        end
      end
    end
  end

  def draw_diorite_gizmos : Void
    super
    pos = global_position
    fwd = (global_basis * Vector3::FORWARD).normalized
    cone_deg = (Math.acos(@min_look_dot.clamp(-1.0_f32, 1.0_f32)) * (180.0 / Math::PI)).to_f32
    DebugDraw.vision_cone_3d(pos, fwd, cone_deg, Math.min(@max_distance, 4.0_f32), SolvinTrenchbroom::DebugColors::PINK)

    Expressions.resolve_gizmo_targets(self, @on_viewed, @on_lost).each do |n3d|
      DebugDraw.arrow_3d(pos, n3d.global_position, @debug_color, 0.16_f32) if n3d.alive?
    end
  end

  private def ensure_notifier : Void
    notifier = get_node_or_null("SightNotifier").try(&.godot_as?(VisibleOnScreenNotifier3D))
    if !notifier
      notifier = Godot.create(VisibleOnScreenNotifier3D)
      notifier.set_name("SightNotifier")
      notifier.screen_entered.connect { on_screen_entered }
      notifier.screen_exited.connect { on_screen_exited }
      add_child(notifier)
    end
    Helpers.set_owner_if_in_editor(notifier, resolve_scene_owner)
    half = @trigger_size * 0.5_f32
    notifier.set_aabb(AABB.new(-half, @trigger_size))
  end
end
