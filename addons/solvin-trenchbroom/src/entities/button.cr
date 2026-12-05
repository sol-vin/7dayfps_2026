# Interactive 3D push/toggle button (`InteractButton < Interactable`) built directly from its TrenchBroom brush mesh.

@[Tool]
node InteractButton < Interactable do
  include ToolRebuildable

  @[Export]
  property toggle : Bool = false

  def is_toggle : Bool
    @toggle
  end

  def is_toggle=(val : Bool)
    @toggle = val
  end

  @[Export]
  property pressed_state : Bool = false

  def pressed_state=(val : Bool)
    @pressed_state = val
    @momentary_timer = 0.0_f32 if !val
    if alive? && (Helpers.scene_authoring_mode?(self) || !is_inside_tree || @press_speed <= 0.0_f32)
      @press_progress = val ? 1.0_f32 : 0.0_f32
      update_button_visual!
    elsif alive? && !@pointer.null? && !Engine.is_editor_hint
      set_process(true)
    end
  end

  @[Export(range: 0.0_f32..2.0_f32, step: 0.05_f32)]
  property press_amount : Float32 = 0.5_f32

  @[Export(range: 0.5_f32..60.0_f32, step: 0.5_f32)]
  property press_speed : Float32 = 12.0_f32

  @[Export(range: 0.05_f32..5.0_f32, step: 0.05_f32)]
  property momentary_duration : Float32 = 0.2_f32

  @[ExportGroup("Signal Expressions")]
  signal_expr on_press
  signal_expr on_release
  signal_expr on_toggle

  signal button_pressed(active : Bool)

  getter press_normal : Vector3 = Vector3::BACK
  getter press_extent : Float32 = 0.0_f32
  getter press_progress : Float32 = 0.0_f32

  @momentary_timer : Float32 = 0.0_f32

  @[ExportToolButton("Rebuild Button")]
  def rebuild : Void
    return unless alive?
    stripped_facing = apply_brush_mesh!
    ensure_button_collider!(stripped_facing)
    if Helpers.scene_authoring_mode?(self) || !is_inside_tree || @press_speed <= 0.0_f32
      @press_progress = @pressed_state ? 1.0_f32 : 0.0_f32
    end
    update_button_visual!
    Helpers.apply_common_entity_properties!(self)
    mark_tool_rebuilt!
  end

  def _ready : Void
    set_meta("attach_to", @attach_to) unless @attach_to.empty?
    set_collision_layer(get_collision_layer | 3_u32)
    @press_progress = @pressed_state ? 1.0_f32 : 0.0_f32
    @momentary_timer = 0.0_f32
    rebuild
    if !@pointer.null? && !Engine.is_editor_hint && !@is_focused && (@toggle || !@pressed_state)
      set_process(false)
    end
  end

  def interact : Void
    super
  end

  def default_interact_icon : String
    "hand-point-up"
  end

  def focus : Void
    super
  end

  def unfocus : Void
    super
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    super(props)
    if props.has_key?("toggle")
      @toggle = Helpers.parse_bool(props["toggle"], @toggle)
    end
    if props.has_key?("pressed_state")
      @pressed_state = Helpers.parse_bool(props["pressed_state"], @pressed_state)
    end
    if props.has_key?("press_amount")
      @press_amount = Helpers.parse_float(props["press_amount"], @press_amount).clamp(0.0_f32, 4.0_f32)
    end
    if props.has_key?("press_speed")
      @press_speed = Helpers.parse_float(props["press_speed"], @press_speed).clamp(0.0_f32, 200.0_f32)
    end
    if props.has_key?("momentary_duration")
      @momentary_duration = Helpers.parse_float(props["momentary_duration"], @momentary_duration).clamp(0.01_f32, 30.0_f32)
    end
    if props.has_key?("on_press")
      @on_press = (props["on_press"].as_s rescue "").strip
    end
    if props.has_key?("on_release")
      @on_release = (props["on_release"].as_s rescue "").strip
    end
    if props.has_key?("on_toggle")
      @on_toggle = (props["on_toggle"].as_s rescue "").strip
    end
  end

  def _func_godot_build_complete : Void
    Helpers.apply_entity_name(self, @func_godot_properties) unless @func_godot_properties.empty?
    @press_progress = @pressed_state ? 1.0_f32 : 0.0_f32
    @momentary_timer = 0.0_f32
    rebuild
  end

  def apply_brush_mesh! : Bool
    return false unless alive?
    raw_mi = button_mesh_instance

    info = Helpers.get_facing_info(self, facing_material, allow_unfaced_fallback: false) ||
           Helpers.get_facing_info(self, facing_material, allow_unfaced_fallback: true)

    stripped_facing = false
    if raw_mi && raw_mi.alive?
      raw_mi.set_name("Mesh") if raw_mi.get_name.to_s != "Mesh"
      raw_mi.set_layer_mask(1_u32)
      if (ow = resolve_scene_owner) && raw_mi.owner.nil?
        raw_mi.set_owner(ow) if ow.pointer != raw_mi.pointer
      end
      unless raw_mi.has_meta("button_rest_pos")
        raw_mi.set_meta("button_rest_pos", raw_mi.get_position)
      end

      if mesh = raw_mi.get_mesh.try(&.godot_as?(ArrayMesh))
        if mesh.alive? && mesh.get_surface_count > 0
          if has_non_facing_surface?(mesh, raw_mi)
            if Helpers.strip_facing_surface!(mesh, raw_mi, facing_material)
              stripped_facing = true
              Helpers.clear_direct_collision_shapes(self, ["AutoInteractCollider"])
            end
          end
          SolvinTrenchbroom::Hooks.notify_brush_rebuilt!(self, stripped_facing)
        end
      end
    end

    resolve_press_axis_and_extent!(info, raw_mi)
    stripped_facing
  end

  def max_press_offset : Vector3
    @press_normal * (@press_extent * @press_amount)
  end

  def target_press_offset : Vector3
    @pressed_state ? max_press_offset : Vector3::ZERO
  end

  def current_press_offset : Vector3
    max_press_offset * @press_progress
  end

  def _process(delta : Float64) : Void
    super(delta)
    if Engine.is_editor_hint
      poll_tool_rebuild!(delta)
      if Diorite::DebugDrawManager.active_count > 0
        from_pos = global_position
        if @press_extent > 1e-4_f32 && @press_amount.abs > 1e-4_f32
          world_press_vec = global_basis * max_press_offset
          DebugDraw.arrow_3d(from_pos, from_pos + world_press_vec, SolvinTrenchbroom::DebugColors::SKY_BLUE, 0.06_f32)
        end
        Expressions.resolve_gizmo_targets(self, @on_press, @on_release, @on_toggle, @on_interact).each do |n3d|
          if n3d.alive?
            DebugDraw.arrow_3d(from_pos, n3d.global_position, SolvinTrenchbroom::DebugColors::RED, 0.14_f32)
          end
        end
      end
      return
    end

    dt = delta.to_f32
    return if dt <= 0.0_f32

    target = @pressed_state ? 1.0_f32 : 0.0_f32
    if (@press_progress - target).abs > 1e-5_f32
      if @press_speed <= 0.0_f32
        @press_progress = target
      else
        step = @press_speed * dt
        if @press_progress < target
          @press_progress = Math.min(target, @press_progress + step)
        else
          @press_progress = Math.max(target, @press_progress - step)
        end
      end
      update_button_visual!
    end

    if !@toggle && @pressed_state && @press_progress >= 0.999_f32
      @momentary_timer -= dt
      if @momentary_timer <= 0.0_f32
        @momentary_timer = 0.0_f32
        @pressed_state = false
        if @press_speed <= 0.0_f32 || !is_inside_tree
          @press_progress = 0.0_f32
          update_button_visual!
        end
        actor = resolve_last_interactor
        run_on_release(actor)
        run_on_toggle(actor, false)
        on_button_activated(false)
        emit(button_pressed, false)
      end
    end

    final_target = @pressed_state ? 1.0_f32 : 0.0_f32
    if !@is_focused && (@press_progress - final_target).abs <= 1e-5_f32 && (@toggle || !@pressed_state)
      set_process(false) unless @pointer.null?
    end
  end

  def run(actor : Godot::Node3D? = nil) : Void
    if @toggle
      @pressed_state = !@pressed_state
      @momentary_timer = 0.0_f32
    else
      @pressed_state = true
      @momentary_timer = Math.max(@momentary_duration, 0.01_f32)
    end

    if Helpers.scene_authoring_mode?(self) || !is_inside_tree || @press_speed <= 0.0_f32
      @press_progress = @pressed_state ? 1.0_f32 : 0.0_f32
      update_button_visual!
    elsif !@pointer.null? && !Engine.is_editor_hint
      set_process(true)
    end

    if @pressed_state
      run_on_press(actor)
    else
      run_on_release(actor)
    end
    run_on_toggle(actor, @pressed_state)
    on_button_activated(@pressed_state)
    emit(button_pressed, @pressed_state)
  end

  def on_button_activated(_active : Bool) : Void
  end

  protected def extra_button_config_hash : UInt64
    0_u64
  end

  def current_config_hash : UInt64
    {@press_amount, @press_speed, @momentary_duration, @pressed_state, @toggle, @press_normal, @press_extent, extra_button_config_hash}.hash.to_u64!
  end

  def button_mesh_instance : MeshInstance3D?
    if direct = get_node_or_null("Mesh").try(&.godot_as?(MeshInstance3D))
      return direct if direct.alive?
    end
    Helpers.find_brush_mesh_instance(self)
  end

  private def resolve_press_axis_and_extent!(info : Helpers::FacingInfo?, raw_mi : MeshInstance3D?) : Void
    norm = if info && info.normal.length_squared > 1e-6_f32
             info.normal.normalized
           elsif has_meta("facing_normal") && get_meta_vector3("facing_normal").length_squared > 1e-6_f32
             get_meta_vector3("facing_normal").normalized
           else
             Vector3::BACK
           end
    @press_normal = norm

    extent = 0.0_f32
    if info && info.depth > 1e-4_f32
      extent = info.depth
    elsif has_meta("facing_depth")
      cached_d = get_meta_f64("facing_depth").to_f32
      extent = cached_d if cached_d > 1e-4_f32
    end

    if extent <= 1e-4_f32 && raw_mi && raw_mi.alive?
      if m = raw_mi.get_mesh
        if m.alive?
          sz = m.get_aabb.size
          extent = norm.x.abs * sz.x + norm.y.abs * sz.y + norm.z.abs * sz.z
        end
      end
    end

    @press_extent = Math.max(0.0_f32, extent)
  end

  private def has_non_facing_surface?(mesh : ArrayMesh, raw_mi : MeshInstance3D) : Bool
    target_facing_mat = facing_material
    surf_count = mesh.get_surface_count.to_i32
    surf_count.times do |s|
      smat = Helpers.surface_material_for(raw_mi, mesh, s.to_i64)
      surf_name = mesh.surface_get_name(s.to_i64).to_s
      is_facing = Helpers.materials_match_facing?(smat, target_facing_mat) || surf_name == "special/frame" || surf_name.ends_with?("/frame")
      return true unless is_facing
    end
    false
  end

  private def ensure_button_collider!(force_rebuild : Bool = false) : Void
    return unless alive?
    existing_auto = get_node_or_null("AutoInteractCollider").try(&.godot_as?(CollisionShape3D))
    needs_build = force_rebuild || existing_auto.nil? || !existing_auto.not_nil!.alive? || existing_auto.not_nil!.get_shape.nil?

    if needs_build
      if raw_mi = button_mesh_instance
        rest_pos = raw_mi.has_meta("button_rest_pos") ? raw_mi.get_meta_vector3("button_rest_pos") : Vector3::ZERO
        raw_mi.set_position(rest_pos)
      end
      ensure_interact_collider
      existing_auto = get_node_or_null("AutoInteractCollider").try(&.godot_as?(CollisionShape3D))
      if existing_auto && existing_auto.alive?
        existing_auto.set_meta("button_rest_pos", Vector3::ZERO)
      end
    end

    if existing_auto && existing_auto.alive?
      unless existing_auto.has_meta("button_rest_pos")
        existing_auto.set_meta("button_rest_pos", existing_auto.get_position)
      end
      if (ow = resolve_scene_owner) && existing_auto.owner.nil?
        existing_auto.set_owner(ow) if ow.pointer != existing_auto.pointer
      end
    end
  end

  private def update_button_visual! : Void
    return unless alive?
    offset = current_press_offset
    if raw_mi = button_mesh_instance
      unless raw_mi.has_meta("button_rest_pos")
        raw_mi.set_meta("button_rest_pos", raw_mi.get_position)
      end
      rest_pos = raw_mi.get_meta_vector3("button_rest_pos")
      raw_mi.set_position(rest_pos + offset)
    end

    children.each do |ch|
      next unless ch.alive?
      if cs = ch.godot_as?(CollisionShape3D)
        unless cs.has_meta("button_rest_pos")
          cs.set_meta("button_rest_pos", cs.get_position)
        end
        cs_rest = cs.get_meta_vector3("button_rest_pos")
        cs.set_position(cs_rest + offset)
      end
    end
  end

  def resolve_scene_owner : Godot::Node?
    if ow = self.owner
      return ow if ow.alive?
    end
    if is_inside_tree
      if tree = get_tree
        if Helpers.scene_authoring_mode?(self)
          if esr = tree.get_edited_scene_root
            return esr if esr.alive? && esr.pointer != pointer && esr.is_ancestor_of(self)
          end
        end
      end
    end
    nil
  end

  def resolve_scene_root : Godot::Node?
    if ow = resolve_scene_owner
      return ow
    end
    if is_inside_tree
      if tree = get_tree
        if cs = tree.get_current_scene
          return cs if cs.alive?
        end
      end
    end
    cur : Godot::Node = self
    while p = cur.get_parent
      break unless p.alive?
      cur = p
    end
    cur
  end
end
