# ==============================================================================
# Potion Orb Sanctuary Brush Entities — `PotionOrbHome` & `PotionOrbBeam`
# ==============================================================================
# - `potion_orb_home` (`PotionOrbHome < Node3D`): Non-solid TrenchBroom brush entity
#   marking the exact 3D hover target where the Potion Orb floats gently up and down
#   by `25%` of the orb's height (`2 * WorldPotionOrb::ORB_RADIUS = 0.38m`).
# - `potion_orb_beam` (`PotionOrbBeam < Area3D`): Vertical TrenchBroom brush shaft
#   rendering a soft downward-shining translucent light column (`potion_orb_beam.gdshader`).
#   Captures any `WorldPotionOrb` thrown (or placed) into the beam, smoothly pulls
#   its visual center to `PotionOrbHome`, and cradles it in a sinusoidal hover until
#   picked up by the player.

module Alchemy
  ORB_BEAM_SHADER_PATH = "res://shaders/potion_orb_beam.gdshader"

  def self.parse_fgd_color(raw : Godot::Variant, fallback : Godot::Color) : Godot::Color
    if col = (raw.as_color rescue nil)
      return col
    end
    str = (raw.as_s rescue "").strip
    return fallback if str.empty?
    parts = str.split(/[\s,]+/).compact_map(&.to_f32?)
    return fallback if parts.size < 3
    scale = (parts[0] > 1.0_f32 || parts[1] > 1.0_f32 || parts[2] > 1.0_f32) ? (1.0_f32 / 255.0_f32) : 1.0_f32
    a = parts.size >= 4 ? (parts[3] > 1.0_f32 ? parts[3] / 255.0_f32 : parts[3]) : fallback.a.to_f32
    Godot::Color.new(
      (parts[0] * scale).clamp(0.0_f32, 1.0_f32),
      (parts[1] * scale).clamp(0.0_f32, 1.0_f32),
      (parts[2] * scale).clamp(0.0_f32, 1.0_f32),
      a.clamp(0.0_f32, 1.0_f32)
    )
  end

  def self.transform_aabb(xf : Godot::Transform3D, aabb : Godot::AABB) : Godot::AABB
    p0 = aabb.position
    p1 = aabb.position + aabb.size
    first = xf * p0
    min_v = first
    max_v = first

    {
      Godot::Vector3.new(p1.x, p0.y, p0.z),
      Godot::Vector3.new(p0.x, p1.y, p0.z),
      Godot::Vector3.new(p1.x, p1.y, p0.z),
      Godot::Vector3.new(p0.x, p0.y, p1.z),
      Godot::Vector3.new(p1.x, p0.y, p1.z),
      Godot::Vector3.new(p0.x, p1.y, p1.z),
      p1,
    }.each do |c|
      wc = xf * c
      min_v = Godot::Vector3.new(Math.min(min_v.x, wc.x), Math.min(min_v.y, wc.y), Math.min(min_v.z, wc.z))
      max_v = Godot::Vector3.new(Math.max(max_v.x, wc.x), Math.max(max_v.y, wc.y), Math.max(max_v.z, wc.z))
    end

    Godot::AABB.new(min_v, max_v - min_v)
  end

  # Pure math helper: checks whether segment `[p0 -> p1]` intersects `aabb` inflated by `margin`.
  # Prevents high-speed full-charge throws (`16..20 m/s`) from ever tunneling across a narrow beam.
  def self.segment_intersects_expanded_aabb?(
    p0 : Godot::Vector3,
    p1 : Godot::Vector3,
    aabb : Godot::AABB,
    margin : Float32 = WorldPotionOrb::ORB_RADIUS,
  ) : Bool
    min_b = aabb.position - Godot::Vector3.new(margin, margin, margin)
    max_b = aabb.position + aabb.size + Godot::Vector3.new(margin, margin, margin)

    d = p1 - p0
    t_min = 0.0_f32
    t_max = 1.0_f32

    {
      {p0.x, d.x, min_b.x, max_b.x},
      {p0.y, d.y, min_b.y, max_b.y},
      {p0.z, d.z, min_b.z, max_b.z},
    }.each do |(orig, dir, lo, hi)|
      if dir.abs < 1e-6_f32
        return false if orig < lo || orig > hi
      else
        inv_d = 1.0_f32 / dir
        t1 = (lo - orig) * inv_d
        t2 = (hi - orig) * inv_d
        if t1 > t2
          t1, t2 = t2, t1
        end
        t_min = Math.max(t_min, t1)
        t_max = Math.min(t_max, t2)
        return false if t_min > t_max
      end
    end

    t_min <= t_max
  end

  # Pure math helper: computes exact feedforward + exponential tractor velocity `(m/s)`
  # pulling `cur_pos` smoothly to `base_pos + (0, bob_y, 0)` and locking with zero phase lag
  # onto a `bob_height_ratio * orb_height` peak-to-trough sinusoidal hover.
  def self.compute_orb_beam_servo_velocity(
    cur_pos : Godot::Vector3,
    cur_vel : Godot::Vector3,
    base_node_pos : Godot::Vector3,
    hover_phase_rad : Float32,
    dt : Float32,
    bob_height_ratio : Float32 = 0.25_f32,
    bob_frequency_hz : Float32 = 0.52_f32,
    pull_stiffness : Float32 = 14.0_f32,
    max_pull_speed : Float32 = 9.5_f32,
  ) : Tuple(Godot::Vector3, Godot::Vector3)
    orb_height = WorldPotionOrb::ORB_RADIUS * 2.0_f32
    bob_amp = orb_height * bob_height_ratio.clamp(0.0_f32, 2.0_f32) * 0.5_f32
    omega_bob = 2.0_f32 * Math::PI.to_f32 * bob_frequency_hz.clamp(0.05_f32, 4.0_f32)

    bob_y = Math.sin(hover_phase_rad).to_f32 * bob_amp
    bob_vy = Math.cos(hover_phase_rad).to_f32 * omega_bob * bob_amp

    target_pos = base_node_pos + Godot::Vector3.new(0.0_f32, bob_y, 0.0_f32)
    target_vel = Godot::Vector3.new(0.0_f32, bob_vy, 0.0_f32)

    pos_err = target_pos - cur_pos
    k_pos = pull_stiffness.clamp(2.0_f32, 40.0_f32) * 0.75_f32
    pull_vel = pos_err * k_pos
    max_spd = Math.max(max_pull_speed, 0.5_f32)
    if pull_vel.length > max_spd
      pull_vel = pull_vel.normalized * max_spd
    end

    desired_vel = target_vel + pull_vel
    near_lock = 1.0_f32 - (pos_err.length / 0.35_f32).clamp(0.0_f32, 1.0_f32)
    base_blend = (1.0_f32 - Math.exp(-pull_stiffness.clamp(2.0_f32, 40.0_f32) * 1.25_f32 * Math.max(dt, 0.0_f32))).to_f32.clamp(0.0_f32, 1.0_f32)
    blend = (base_blend + (1.0_f32 - base_blend) * (near_lock * near_lock)).clamp(0.0_f32, 1.0_f32)
    next_vel = cur_vel + (desired_vel - cur_vel) * blend
    {next_vel, target_pos}
  end
end

@[Tool]
node PotionOrbHome < Node3D do
  @[Export(range: 0.0_f32..1.5_f32, step: 0.01_f32)]
  property bob_height_ratio : Float32 = 0.25_f32

  @[Export(range: 0.05_f32..3.0_f32, step: 0.02_f32)]
  property bob_frequency_hz : Float32 = 0.52_f32

  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta(Attachment::META_KEY, val) if !@pointer.null? && alive?
  end

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  property headless_center : Godot::Vector3 = Godot::Vector3.new(0.0_f32, 1.27_f32, 0.0_f32)

  @local_brush_aabb : Godot::AABB = Godot::AABB.new(
    Godot::Vector3.new(-0.25_f32, -0.25_f32, -0.25_f32),
    Godot::Vector3.new(0.50_f32, 0.50_f32, 0.50_f32)
  )
  @has_brush_aabb : Bool = false

  getter local_brush_aabb : Godot::AABB
  getter? has_brush_aabb : Bool

  @@active_homes : ::Array(PotionOrbHome) = [] of PotionOrbHome
  @@home_registry_hooked : Bool = false

  def self.active_homes : ::Array(PotionOrbHome)
    @@active_homes.reject! { |h| h.pointer.null? || !h.alive? || h.is_queued_for_deletion }
    @@active_homes
  end

  def self.register_home!(home : PotionOrbHome) : Void
    return if home.pointer.null? || !home.alive?
    unless @@home_registry_hooked
      @@home_registry_hooked = true
      Godot::Bridge.register_shutdown_callback { @@active_homes.clear }
    end
    unless @@active_homes.any? { |h| h.pointer == home.pointer }
      @@active_homes << home
    end
  end

  def self.unregister_home!(home : PotionOrbHome) : Void
    ptr = home.pointer
    @@active_homes.reject! { |h| h.same?(home) || (!ptr.null? && h.pointer == ptr) }
  end

  def _enter_tree : Void
    PotionOrbHome.register_home!(self)
  end

  def _exit_tree : Void
    PotionOrbHome.unregister_home!(self)
  end

  def _ready : Void
    PotionOrbHome.register_home!(self)
    set_meta(Attachment::META_KEY, @attach_to) if !@attach_to.empty? && !@pointer.null? && alive?
    refresh_brush_bounds_and_hide_authoring_mesh!
  end

  def _func_godot_apply_properties(props : Godot::Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props) if !@pointer.null? && alive?
    if props.has_key?("bob_height_ratio")
      @bob_height_ratio = Helpers.parse_float(props["bob_height_ratio"], @bob_height_ratio).clamp(0.0_f32, 1.5_f32)
    end
    if props.has_key?("bob_frequency_hz")
      @bob_frequency_hz = Helpers.parse_float(props["bob_frequency_hz"], @bob_frequency_hz).clamp(0.05_f32, 3.0_f32)
    end
    if props.has_key?("attach_to")
      @attach_to = Attachment.apply_property(self, props)
    end
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    refresh_brush_bounds_and_hide_authoring_mesh!
    Helpers.apply_common_entity_properties!(self) if !@pointer.null? && alive?
  end

  def refresh_brush_bounds_and_hide_authoring_mesh! : Void
    return if @pointer.null? || !alive?
    brush_meshes = [] of Godot::MeshInstance3D
    children.each do |ch|
      next if ch.pointer.null? || !ch.alive?
      if mi = ch.godot_as?(Godot::MeshInstance3D)
        brush_meshes << mi
        mi.set_layer_mask(0_i64)
        mi.set_cast_shadows_setting(Godot::GeometryInstance3D::ShadowCastingSetting::ShadowCastingSettingOff)
        mi.set_visible(false) unless Godot.editor_hint?
      end
    end

    if !brush_meshes.empty?
      if combined = Helpers.compute_combined_local_aabb(self, brush_meshes)
        if combined.size.length_squared > 1e-5_f32
          @local_brush_aabb = combined
          @has_brush_aabb = true
        end
      end
    end
  end

  # World-space 3D center of the `potion_orb_home` brush where the orb's visual sphere center hovers.
  def hover_center_world : Godot::Vector3
    if @pointer.null? || !alive?
      return @headless_center
    end
    xf = is_inside_tree ? global_transform : get_transform
    if @has_brush_aabb
      local_c = @local_brush_aabb.position + @local_brush_aabb.size * 0.5_f32
      xf * local_c
    else
      xf.origin
    end
  end

  # Target `WorldPotionOrb#global_position` at rest (offset by `-ORB_RADIUS` so the orb's
  # visual globe & sphere collider center `(0, ORB_RADIUS, 0)` aligns 1:1 with `hover_center_world`).
  def orb_base_node_position : Godot::Vector3
    hover_center_world - Godot::Vector3.new(0.0_f32, WorldPotionOrb::ORB_RADIUS, 0.0_f32)
  end
end

@[Tool]
node PotionOrbBeam < Area3D do
  OUTER_MESH_NAME = "BeamOuterShaft"
  CORE_MESH_NAME  = "BeamInnerCore"
  LIGHT_NODE_NAME = "BeamSanctuaryLight"
  AUTO_SHAPE_NAME = "AutoBeamCollider"

  signal orb_captured(orb : Godot::Node3D)
  signal orb_released

  @[Export]
  property target_home : String = ""

  @[Export]
  property beam_color : Godot::Color = Godot::Color.new(0.64_f32, 0.95_f32, 0.90_f32, 0.11_f32)

  @[Export(range: 2.0_f32..40.0_f32, step: 0.5_f32)]
  property pull_stiffness : Float32 = 14.0_f32

  @[Export(range: 1.0_f32..25.0_f32, step: 0.5_f32)]
  property max_pull_speed : Float32 = 9.5_f32

  @[Export]
  property fallback_beam_size : Godot::Vector3 = Godot::Vector3.new(0.75_f32, 8.50_f32, 0.70_f32)

  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta(Attachment::META_KEY, val) if !@pointer.null? && alive?
  end

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  getter captured_orb : WorldPotionOrb? = nil
  getter hover_phase : Float32 = 0.0_f32
  getter capture_pulse : Float32 = 0.0_f32
  getter local_beam_aabb : Godot::AABB = Godot::AABB.new(
    Godot::Vector3.new(-0.375_f32, -4.25_f32, -0.35_f32),
    Godot::Vector3.new(0.75_f32, 8.50_f32, 0.70_f32)
  )

  @has_brush_aabb : Bool = false
  @resolved_home : PotionOrbHome? = nil
  @outer_mat : Godot::ShaderMaterial? = nil
  @core_mat : Godot::ShaderMaterial? = nil
  @beam_light : Godot::OmniLight3D? = nil
  @tracked_orb_positions : Hash(UInt64, Godot::Vector3) = Hash(UInt64, Godot::Vector3).new
  @initial_overlap_checked : Bool = false

  def outer_beam_material : Godot::ShaderMaterial?
    @outer_mat
  end

  def core_beam_material : Godot::ShaderMaterial?
    @core_mat
  end

  def beam_light : Godot::OmniLight3D?
    @beam_light
  end

  def bind_home!(home : PotionOrbHome?) : Void
    @resolved_home = home
  end

  def _ready : Void
    set_meta(Attachment::META_KEY, @attach_to) if !@attach_to.empty? && !@pointer.null? && alive?
    configure_beam_area!
    extract_brush_bounds_and_hide_authoring_mesh!
    ensure_fallback_collider_if_needed!
    rebuild_beam_visuals!

    if !@pointer.null? && alive? && !Helpers.scene_authoring_mode?(self) && !Godot.editor_hint?
      body_entered.connect { |body| on_area_body_entered(body) }
      set_process(true)
      set_physics_process(true)
    else
      set_process(false)
      set_physics_process(false)
    end
  end

  def _exit_tree : Void
    release_captured_orb!
    @tracked_orb_positions.clear
  end

  def _func_godot_apply_properties(props : Godot::Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props) if !@pointer.null? && alive?
    if props.has_key?("target_home")
      @target_home = (props["target_home"].as_s rescue "").strip
    end
    if props.has_key?("beam_color")
      @beam_color = Alchemy.parse_fgd_color(props["beam_color"], @beam_color)
    end
    if props.has_key?("pull_stiffness")
      @pull_stiffness = Helpers.parse_float(props["pull_stiffness"], @pull_stiffness).clamp(2.0_f32, 40.0_f32)
    end
    if props.has_key?("max_pull_speed")
      @max_pull_speed = Helpers.parse_float(props["max_pull_speed"], @max_pull_speed).clamp(1.0_f32, 25.0_f32)
    end
    if props.has_key?("attach_to")
      @attach_to = Attachment.apply_property(self, props)
    end
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    configure_beam_area!
    extract_brush_bounds_and_hide_authoring_mesh!
    # Remove any transient runtime meshes before FuncGodot/Level packs `.tscn` so only
    # the brush mesh & collision shape serialize to disk, while `_ready` builds the shader shaft!
    if Helpers.scene_authoring_mode?(self)
      cleanup_transient_visuals_for_pack!
    else
      rebuild_beam_visuals!
    end
  end

  def world_beam_aabb : Godot::AABB
    if @pointer.null? || !alive?
      return @local_beam_aabb
    end
    xf = is_inside_tree ? global_transform : get_transform
    Alchemy.transform_aabb(xf, @local_beam_aabb)
  end

  def resolve_home : PotionOrbHome?
    if (cached = @resolved_home)
      if cached.pointer.null? || (cached.alive? && (!is_inside_tree || cached.is_inside_tree))
        return cached
      else
        @resolved_home = nil
      end
    end
    return nil if @pointer.null? || !alive? || !is_inside_tree

    homes = PotionOrbHome.active_homes
    return nil if homes.empty?

    want_name = @target_home.strip.downcase
    best_home : PotionOrbHome? = nil
    best_dist_sq = Float32::MAX
    my_center = world_beam_aabb.position + world_beam_aabb.size * 0.5_f32

    homes.each do |home|
      if !want_name.empty?
        nm = home.get_name.to_s.downcase
        raw_nm = home.has_meta("entity_raw_name") ? (home.get_meta_str("entity_raw_name") rescue "").downcase : ""
        if nm == want_name || raw_nm == want_name
          @resolved_home = home
          return home
        end
      end
      d2 = (home.hover_center_world - my_center).length_squared
      if d2 < best_dist_sq
        best_dist_sq = d2
        best_home = home
      end
    end

    @resolved_home = best_home
    best_home
  end

  # Captures `orb` into this beam, smoothly pulling it to `PotionOrbHome` and hovering it.
  def capture_orb!(orb : WorldPotionOrb) : Bool
    return false unless !Godot::Bridge.init_done? || (!orb.pointer.null? && orb.alive? && !orb.is_queued_for_deletion)
    if (cur = @captured_orb) && (cur.same?(orb) || (!cur.pointer.null? && cur.pointer == orb.pointer))
      return true
    end

    release_captured_orb!
    @captured_orb = orb
    orb.engage_beam_capture!
    @capture_pulse = 1.0_f32

    # Initialize hover phase closest to the orb's arrival height when near home so there is zero phase jump
    @hover_phase = 0.0_f32
    sync_beam_pulse_uniforms!

    if !@pointer.null? && alive? && !orb.pointer.null? && orb.alive?
      emit(orb_captured, orb)
    end
    true
  end

  def release_captured_orb! : Void
    if orb = @captured_orb
      @captured_orb = nil
      if orb.pointer.null? || (orb.alive? && !orb.is_queued_for_deletion)
        orb.release_beam_capture!
      end
      if !@pointer.null? && alive?
        emit(orb_released)
      end
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0001_f32

    if @capture_pulse > 0.001_f32
      @capture_pulse = Math.max(0.0_f32, @capture_pulse - dt * 1.35_f32)
      sync_beam_pulse_uniforms!
    end
  end

  def _physics_process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0001_f32
    step_beam_physics!(dt)
  end

  # Deterministic physics step callable from both Godot `_physics_process` and unit tests.
  def step_beam_physics!(dt : Float32) : Void
    return if dt <= 0.0_f32

    # 1. Check active captured orb validity (e.g. player picked it up -> queue_free, or exploded)
    if cur = @captured_orb
      still_valid = !Godot::Bridge.init_done? ? cur.captured_by_beam? : (!cur.pointer.null? && cur.alive? && !cur.is_queued_for_deletion && cur.captured_by_beam?)
      unless still_valid
        @captured_orb = nil
        if !@pointer.null? && alive?
          emit(orb_released)
        end
      end
    end

    # 2. Scan overlaps & fast-throw motion segments whenever no orb is currently captured
    if @captured_orb.nil? && !@pointer.null? && alive?
      scan_for_entering_world_orbs!
    end

    # 3. Drive tractor pull & 25%-orb-height sinusoidal hover at `PotionOrbHome`
    if orb = @captured_orb
      home = resolve_home
      bob_ratio = home ? home.bob_height_ratio : 0.25_f32
      bob_freq = home ? home.bob_frequency_hz : 0.52_f32
      base_node_pos = if h = home
                        h.orb_base_node_position
                      else
                        wb = world_beam_aabb
                        Godot::Vector3.new(
                          wb.position.x + wb.size.x * 0.5_f32,
                          wb.position.y + Math.min(0.48_f32, wb.size.y * 0.25_f32) - WorldPotionOrb::ORB_RADIUS,
                          wb.position.z + wb.size.z * 0.5_f32
                        )
                      end

      omega_bob = 2.0_f32 * Math::PI.to_f32 * bob_freq.clamp(0.05_f32, 4.0_f32)
      @hover_phase = (@hover_phase + omega_bob * dt) % (2.0_f32 * Math::PI.to_f32)

      if !orb.pointer.null? && orb.alive?
        cur_pos = orb.is_inside_tree ? orb.global_position : orb.get_position
        cur_vel = orb.get_linear_velocity
        next_vel, _target_pos = Alchemy.compute_orb_beam_servo_velocity(
          cur_pos: cur_pos,
          cur_vel: cur_vel,
          base_node_pos: base_node_pos,
          hover_phase_rad: @hover_phase,
          dt: dt,
          bob_height_ratio: bob_ratio,
          bob_frequency_hz: bob_freq,
          pull_stiffness: @pull_stiffness,
          max_pull_speed: @max_pull_speed
        )
        orb.set_linear_velocity(next_vel)

        # Gently damp residual throw spin to calm zero-spin hover
        ang_damp = Math.exp(-9.0_f32 * dt).to_f32
        orb.set_angular_velocity(orb.get_angular_velocity * ang_damp)
      end
    end
  end

  private def on_area_body_entered(body : Godot::Node3D) : Void
    return if body.pointer.null? || !body.alive?
    if orb = body.godot_as?(WorldPotionOrb)
      capture_orb!(orb) if @captured_orb.nil?
    end
  end

  private def scan_for_entering_world_orbs! : Void
    return unless @captured_orb.nil?

    # O(1) fast exit when no WorldPotionOrb exists in the 3D world (e.g. while held in PlayerHands):
    # avoids ALL FFI calls, Area3D overlap queries, and scene-tree scans!
    orbs = WorldPotionOrb.active_world_orbs
    if orbs.empty?
      @tracked_orb_positions.clear unless @tracked_orb_positions.empty?
      return
    end

    # A. Direct Area3D overlaps (catches initial pedestal orb on startup & normal-speed throws)
    if is_inside_tree && (!@initial_overlap_checked || monitoring)
      @initial_overlap_checked = true
      bodies = get_overlapping_bodies
      i = 0_i64
      while i < bodies.size
        b = bodies[i]
        if !b.pointer.null? && b.alive?
          if orb = b.godot_as?(WorldPotionOrb)
            if !orb.is_queued_for_deletion
              capture_orb!(orb)
              return
            end
          end
        end
        i += 1_i64
      end
    end

    # B. O(1) continuous segment-vs-AABB anti-tunneling sweep across active WorldPotionOrb registry
    wb = world_beam_aabb
    orbs.each do |orb|
      oid = orb.get_instance_id.to_u64!
      center_now = orb.global_position + Godot::Vector3.new(0.0_f32, WorldPotionOrb::ORB_RADIUS, 0.0_f32)
      prev_center = @tracked_orb_positions[oid]? || center_now
      @tracked_orb_positions[oid] = center_now

      if Alchemy.segment_intersects_expanded_aabb?(prev_center, center_now, wb, WorldPotionOrb::ORB_RADIUS * 0.65_f32)
        capture_orb!(orb)
        return
      end
    end

    if @tracked_orb_positions.size > orbs.size
      @tracked_orb_positions.reject! do |k, _|
        !orbs.any? { |o| o.get_instance_id.to_u64! == k }
      end
    end
  end

  private def configure_beam_area! : Void
    return if @pointer.null? || !alive?
    set_collision_layer(0_u32)
    set_collision_mask(Alchemy::ITEM_COLLISION_LAYER)
    set_monitoring(true)
    set_monitorable(false)
  end

  private def extract_brush_bounds_and_hide_authoring_mesh! : Void
    if @pointer.null? || !alive?
      @local_beam_aabb = Godot::AABB.new(@fallback_beam_size * -0.5_f32, @fallback_beam_size)
      return
    end

    brush_meshes = [] of Godot::MeshInstance3D
    children.each do |ch|
      next if ch.pointer.null? || !ch.alive?
      if mi = ch.godot_as?(Godot::MeshInstance3D)
        nm = mi.get_name.to_s
        next if nm == OUTER_MESH_NAME || nm == CORE_MESH_NAME
        brush_meshes << mi
        mi.set_layer_mask(0_i64)
        mi.set_cast_shadows_setting(Godot::GeometryInstance3D::ShadowCastingSetting::ShadowCastingSettingOff)
        mi.set_visible(false) unless Godot.editor_hint?
      end
    end

    if !brush_meshes.empty?
      if combined = Helpers.compute_combined_local_aabb(self, brush_meshes)
        if combined.size.length_squared > 1e-4_f32
          @local_beam_aabb = combined
          @has_brush_aabb = true
          return
        end
      end
    end

    sz = Godot::Vector3.new(
      Math.max(@fallback_beam_size.x, 0.20_f32),
      Math.max(@fallback_beam_size.y, 0.40_f32),
      Math.max(@fallback_beam_size.z, 0.20_f32)
    )
    @local_beam_aabb = Godot::AABB.new(sz * -0.5_f32, sz)
  end

  private def ensure_fallback_collider_if_needed! : Void
    return if @pointer.null? || !alive?
    has_fg_shape = false
    children.each do |ch|
      next if ch.pointer.null? || !ch.alive?
      if cs = ch.godot_as?(Godot::CollisionShape3D)
        if cs.get_name.to_s != AUTO_SHAPE_NAME && !cs.get_shape.pointer.null?
          has_fg_shape = true
          break
        end
      end
    end
    return if has_fg_shape

    auto_cs = get_node_or_null(AUTO_SHAPE_NAME).try(&.godot_as?(Godot::CollisionShape3D))
    if auto_cs.nil? || !auto_cs.not_nil!.alive?
      auto_cs = Godot.create(Godot::CollisionShape3D)
      auto_cs.set_name(AUTO_SHAPE_NAME)
      add_child(auto_cs)
    end
    box = Godot::BoxShape3D.create
    box.set_size(@local_beam_aabb.size)
    cs_node = auto_cs.not_nil!
    cs_node.set_shape(box)
    cs_node.set_position(@local_beam_aabb.position + @local_beam_aabb.size * 0.5_f32)
  end

  private def cleanup_transient_visuals_for_pack! : Void
    return if @pointer.null? || !alive?
    {OUTER_MESH_NAME, CORE_MESH_NAME, LIGHT_NODE_NAME, AUTO_SHAPE_NAME}.each do |nm|
      if n = get_node_or_null(nm)
        if !n.pointer.null? && n.alive?
          remove_child(n)
          n.free
        end
      end
    end
    @outer_mat = nil
    @core_mat = nil
    @beam_light = nil
  end

  def rebuild_beam_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    sz = @local_beam_aabb.size
    local_center = @local_beam_aabb.position + sz * 0.5_f32
    beam_h = Math.max(sz.y, 0.35_f32)
    outer_r = Math.max(Math.min(sz.x, sz.z) * 0.49_f32, 0.14_f32)
    core_r = outer_r * 0.54_f32

    home_norm = 0.08_f32
    if is_inside_tree && (h = resolve_home)
      wb = world_beam_aabb
      if wb.size.y > 0.1_f32
        home_norm = ((h.hover_center_world.y - wb.position.y) / wb.size.y).clamp(0.02_f32, 0.95_f32)
      end
    end

    # 1. Outer feathered downward light column
    outer_mi = get_node_or_null(OUTER_MESH_NAME).try(&.godot_as?(Godot::MeshInstance3D))
    if outer_mi.nil? || !outer_mi.not_nil!.alive?
      outer_mi = Godot.create(Godot::MeshInstance3D)
      outer_mi.set_name(OUTER_MESH_NAME)
      add_child(outer_mi)
    end
    omi = outer_mi.not_nil!
    omi.set_position(local_center)
    omi.set_cast_shadows_setting(Godot::GeometryInstance3D::ShadowCastingSetting::ShadowCastingSettingOff)

    outer_cyl = Godot.create(Godot::CylinderMesh)
    outer_cyl.set_top_radius((outer_r * 0.88_f32).to_f64)
    outer_cyl.set_bottom_radius((outer_r * 1.04_f32).to_f64)
    outer_cyl.set_height(beam_h.to_f64)
    outer_cyl.set_radial_segments(32_i64)
    outer_cyl.set_rings(8_i64)
    outer_cyl.set_cap_top(false)
    outer_cyl.set_cap_bottom(false)
    omi.set_mesh(outer_cyl)

    # 2. Soft inner core light shaft
    core_mi = get_node_or_null(CORE_MESH_NAME).try(&.godot_as?(Godot::MeshInstance3D))
    if core_mi.nil? || !core_mi.not_nil!.alive?
      core_mi = Godot.create(Godot::MeshInstance3D)
      core_mi.set_name(CORE_MESH_NAME)
      add_child(core_mi)
    end
    cmi = core_mi.not_nil!
    cmi.set_position(local_center)
    cmi.set_cast_shadows_setting(Godot::GeometryInstance3D::ShadowCastingSetting::ShadowCastingSettingOff)

    core_cyl = Godot.create(Godot::CylinderMesh)
    core_cyl.set_top_radius((core_r * 0.86_f32).to_f64)
    core_cyl.set_bottom_radius((core_r * 1.02_f32).to_f64)
    core_cyl.set_height(beam_h.to_f64)
    core_cyl.set_radial_segments(24_i64)
    core_cyl.set_rings(6_i64)
    core_cyl.set_cap_top(false)
    core_cyl.set_cap_bottom(false)
    cmi.set_mesh(core_cyl)

    if Godot::ResourceLoader.exists(Alchemy::ORB_BEAM_SHADER_PATH)
      if sh = Godot::ResourceLoader.load(Alchemy::ORB_BEAM_SHADER_PATH).godot_as?(Godot::Shader)
        base_alpha = @beam_color.a.to_f32 > 0.005_f32 ? @beam_color.a.to_f32.clamp(0.02_f32, 0.55_f32) : 0.11_f32

        omat = Godot::ShaderMaterial.create
        omat.set_shader(sh)
        omat.call("set_shader_parameter", "beam_color", Godot::Color.new(@beam_color.r.to_f32, @beam_color.g.to_f32, @beam_color.b.to_f32, 1.0_f32))
        omat.call("set_shader_parameter", "beam_opacity", base_alpha)
        omat.call("set_shader_parameter", "edge_power", 2.15_f32)
        omat.call("set_shader_parameter", "beam_height", beam_h)
        omat.call("set_shader_parameter", "home_height_norm", home_norm)
        omat.call("set_shader_parameter", "is_inner_core", false)
        omi.set_material_override(omat)
        @outer_mat = omat

        cmat = Godot::ShaderMaterial.create
        cmat.set_shader(sh)
        cmat.call("set_shader_parameter", "beam_color", Godot::Color.new(@beam_color.r.to_f32, @beam_color.g.to_f32, @beam_color.b.to_f32, 1.0_f32))
        cmat.call("set_shader_parameter", "beam_opacity", (base_alpha * 0.65_f32).clamp(0.015_f32, 0.45_f32))
        cmat.call("set_shader_parameter", "edge_power", 2.65_f32)
        cmat.call("set_shader_parameter", "beam_height", beam_h)
        cmat.call("set_shader_parameter", "home_height_norm", home_norm)
        cmat.call("set_shader_parameter", "is_inner_core", true)
        cmi.set_material_override(cmat)
        @core_mat = cmat
      end
    end

    # 3. Gentle ambient pool light near the pedestal / hover zone so the stone altar catches soft beam radiance
    #    Exclude visual layer 2 (`OrbWorldSprite`) via cull_mask `1048573` (`0xFFFFF & ~2`) so the orb sprite
    #    itself isn't overexposed at close range.
    blight = get_node_or_null(LIGHT_NODE_NAME).try(&.godot_as?(Godot::OmniLight3D))
    if blight.nil? || !blight.not_nil!.alive?
      blight = Godot.create(Godot::OmniLight3D)
      blight.set_name(LIGHT_NODE_NAME)
      add_child(blight)
    end
    bl = blight.not_nil!
    light_y = @local_beam_aabb.position.y + Math.min(0.65_f32, beam_h * 0.15_f32)
    bl.set_position(Godot::Vector3.new(local_center.x, light_y, local_center.z))
    bl.set_color(Godot::Color.new(@beam_color.r.to_f32, @beam_color.g.to_f32, @beam_color.b.to_f32, 1.0_f32))
    bl.set_cull_mask(1048573_i64)
    bl.set_param(Godot::Light3D::Param::ParamRange, 2.6_f64)
    bl.set_param(Godot::Light3D::Param::ParamEnergy, 0.28_f64)
    bl.set_param(Godot::Light3D::Param::ParamAttenuation, 1.25_f64)
    @beam_light = bl
    sync_beam_pulse_uniforms!
  end

  private def sync_beam_pulse_uniforms! : Void
    p = @capture_pulse.clamp(0.0_f32, 1.5_f32)
    if (om = @outer_mat) && !om.pointer.null? && om.alive?
      om.call("set_shader_parameter", "capture_pulse", p)
    end
    if (cm = @core_mat) && !cm.pointer.null? && cm.alive?
      cm.call("set_shader_parameter", "capture_pulse", p)
    end
    if (bl = @beam_light) && !bl.pointer.null? && bl.alive?
      bl.set_param(Godot::Light3D::Param::ParamEnergy, (0.28_f32 + p * 0.42_f32).to_f64)
    end
  end
end
