# ==============================================================================
# PotionOrb — Diegetic 2D SubViewport Held Alchemical Orb HUD Controller
# ==============================================================================
# Gameplay Interaction:
# - Eating an ingredient (`eat_ingredient` or debug keys `1`..`4`) drops an
#   unmixed ribbon of color into the orb (`mix_progress = 0.14`).
# - Holding Right-Click clutches the orb (locking `SUCCCamera` 3D mouse-look
#   while keeping WASD movement active) so rocking the mouse back and forth
#   physically rocks & tilts the orb around its resting position on screen,
#   sloshing and mixing the brew (`mix_progress -> 1.0`).
# - Releasing Right-Click smoothly springs the orb back to its exact resting
#   position on screen while the internal water slowly settles over ~3.5-4.5s.
@[Tool]
node PotionOrb < Control do
  signal ingredient_eaten(color : Color, target_fill : Float64)
  signal mix_progressed(progress : Float64)
  signal mix_completed(final_color : Color)
  signal shake_started
  signal shake_ended

  # --- One-Click Editor / Runtime Preview Actions ---
  @[ExportToolButton("Shake Orb")]
  def preview_shake_orb : Void
    shake_orb(1.15_f32)
  end

  @[ExportToolButton("Eat Ingredient Color")]
  def preview_eat_ingredient : Void
    eat_ingredient(@ingredient_color, 0.10_f32, -1.0_f32, 1.1_f32)
  end

  # --- Per-Layer Opacity Controls (0.0 .. 1.0) ---
  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property back_opacity : Float32 = 1.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property liquid_opacity : Float32 = 1.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property face_opacity : Float32 = 1.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property eyes_opacity : Float32 = 1.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property glass_opacity : Float32 = 0.22_f32

  # --- Liquid State, Mixing & Slosh Sliders ---
  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property fill_amount : Float32 = 0.40_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property viscosity : Float32 = 0.22_f32

  @[Export]
  property liquid_color : Color = Color.new(0.063_f32, 0.725_f32, 0.506_f32, 1.0_f32)

  @[Export]
  property ingredient_color : Color = Color.new(0.957_f32, 0.247_f32, 0.369_f32, 1.0_f32)

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property mix_progress : Float32 = 0.0_f32

  @[Export(range: 0.0_f32..2.5_f32, step: 0.05_f32)]
  property swirl_strength : Float32 = 0.85_f32

  @[Export(range: -1.2_f32..1.2_f32, step: 0.01_f32)]
  property wobble_tilt : Float32 = 0.0_f32

  @[Export(range: 0.0_f32..1.5_f32, step: 0.01_f32)]
  property agitation : Float32 = 0.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property eat_ripple : Float32 = 0.0_f32

  @[Export(range: 0.1_f32..5.0_f32, step: 0.05_f32)]
  property absorption_density : Float32 = 1.65_f32

  @[Export(range: 0.0_f32..3.0_f32, step: 0.05_f32)]
  property inner_glow : Float32 = 0.32_f32

  @[Export(range: 0.0_f32..1.5_f32, step: 0.05_f32)]
  property bubble_amount : Float32 = 0.72_f32

  # --- Diegetic Right-Click Shake & Return Tuning ---
  @[Export]
  property require_shake_to_mix : Bool = true

  @[Export]
  property lock_camera_while_shaking : Bool = true

  @[Export(range: 0.1_f32..2.5_f32, step: 0.05_f32)]
  property shake_mix_sensitivity : Float32 = 0.72_f32

  @[Export(range: 0.2_f32..3.0_f32, step: 0.05_f32)]
  property settle_damping_scale : Float32 = 1.0_f32

  @[Export]
  property max_shake_offset : Vector2 = Vector2.new(64.0_f32, 44.0_f32)

  @[Export(range: 2.0_f32..45.0_f32, step: 1.0_f32)]
  property max_shake_tilt_deg : Float32 = 22.0_f32

  @[Export(range: 4.0_f32..30.0_f32, step: 0.5_f32)]
  property return_spring_speed : Float32 = 14.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property look_sway_intensity : Float32 = 0.06_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property locomotion_sway_intensity : Float32 = 0.15_f32

  @[Export]
  property debug_feed_hotkeys : Bool = true

  @liquid_state : CrShader::Liquid::OrbLiquidState = CrShader::Liquid::OrbLiquidState.new
  @liquid_config : CrShader::Liquid::OrbLiquidConfig = CrShader::Liquid::OrbLiquidConfig.new
  @orb_viewport : Godot::SubViewport? = nil
  @orb_sprite : Godot::Sprite2D? = nil
  @orb_holder : Godot::Control? = nil
  @shader_mat : Godot::ShaderMaterial? = nil

  # Diegetic RMB clutch & spring-tethered 2D hand rig state
  @is_holding_shake : Bool = false
  @captured_mouse_standalone : Bool = false
  @has_rest_offsets : Bool = false
  @rest_left : Float32 = -438.0_f32
  @rest_top : Float32 = -326.0_f32
  @rest_right : Float32 = -60.0_f32
  @rest_bottom : Float32 = -48.0_f32

  @pending_mouse_dx : Float32 = 0.0_f32
  @pending_mouse_dy : Float32 = 0.0_f32
  @hand_target : Vector2 = Vector2.zero
  @hand_offset : Vector2 = Vector2.zero
  @hand_vel : Vector2 = Vector2.zero
  @prev_hand_vel : Vector2 = Vector2.zero
  @hand_rot : Float32 = 0.0_f32
  @hand_rot_vel : Float32 = 0.0_f32
  @prev_hand_rot_vel : Float32 = 0.0_f32

  @was_mixing : Bool = false
  @last_emitted_mix : Float32 = 0.0_f32
  @editor_sim_timer : Float32 = 0.0_f32
  @shake_burst_timer : Float32 = 0.0_f32
  @shake_clock : Float32 = 0.0_f32

  @prev_player_vel : Vector3 = Vector3.zero
  @prev_cam_yaw : Float32 = 0.0_f32
  @has_prev_player : Bool = false

  @has_inspector_cache : Bool = false
  @last_inspector_sig : UInt64 = 0_u64
  @last_runtime_fill : Float32 = -1.0_f32
  @last_runtime_visc : Float32 = -1.0_f32

  def _ready : Void
    sync_config_from_exports
    @liquid_state = CrShader::Liquid::OrbLiquidState.new(
      fill_amount: @fill_amount,
      viscosity: @viscosity,
      liquid_color: to_rgba(@liquid_color),
      opacities: current_opacities
    )
    @liquid_state.ingredient_color = to_rgba(@ingredient_color)
    @liquid_state.mix_progress = @mix_progress
    @liquid_state.swirl_strength = @swirl_strength
    @liquid_state.wobble_tilt = @wobble_tilt
    @liquid_state.agitation = @agitation
    @liquid_state.eat_ripple = @eat_ripple

    cache_scene_nodes
    push_static_textures_if_needed

    if !Godot.editor_hint?
      sync_shader_uniforms(@liquid_state.snapshot)
      @last_runtime_fill = @fill_amount
      @last_runtime_visc = @viscosity
    else
      @last_inspector_sig = compute_inspector_signature
      @has_inspector_cache = true
    end

    set_process(true)
    set_process_input(true)
    set_process_unhandled_input(true)
  end

  def is_shaking? : Bool
    @is_holding_shake
  end

  def hand_offset : Vector2
    @hand_offset
  end

  def hand_rotation_rad : Float32
    @hand_rot
  end

  def viewport_texture : Godot::ViewportTexture?
    @orb_viewport.try(&.get_texture)
  end

  # Programmatic / input hook to engage or release the Right-Click shake clutch.
  def set_shake_held(held : Bool, manage_mouse_capture : Bool = true) : Void
    return if held == @is_holding_shake
    if held
      @is_holding_shake = true
      @pending_mouse_dx = 0.0_f32
      @pending_mouse_dy = 0.0_f32
      if manage_mouse_capture && !Godot.editor_hint? && find_succ_player.nil?
        if Godot::Input.mouse_mode != Godot::Input::MouseMode::MouseModeCaptured
          Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeCaptured
          @captured_mouse_standalone = true
        end
      end
      emit(shake_started)
    else
      @is_holding_shake = false
      @pending_mouse_dx = 0.0_f32
      @pending_mouse_dy = 0.0_f32
      @hand_target = Vector2.zero
      if @captured_mouse_standalone
        Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeVisible
        @captured_mouse_standalone = false
      end
      emit(shake_ended)
    end
  end

  # Feeds raw mouse delta `(dx, dy)` while the orb is clutched in Right-Click shake mode.
  def feed_shake_mouse_delta(dx : Float32, dy : Float32) : Void
    return unless dx.finite? && dy.finite?
    @pending_mouse_dx += dx
    @pending_mouse_dy += dy
  end

  # Triggers a synthetic preview shake burst (used by the Editor Inspector tool button).
  def shake_orb(intensity : Float32 = 1.0_f32) : Void
    s = intensity.clamp(0.1_f32, 3.0_f32)
    @shake_burst_timer = 0.65_f32
    @editor_sim_timer = 4.5_f32 if Godot.editor_hint?
    dir = @liquid_state.wobble_tilt >= 0.0_f32 ? -1.0_f32 : 1.0_f32
    sync_config_from_exports
    @liquid_state.apply_shake_impulse!(dir * 1650.0_f32 * s, 550.0_f32 * s, -dir * 14.0_f32 * s, @liquid_config)
    @liquid_state.eat_ripple = (@liquid_state.eat_ripple + 0.45_f32 * s).clamp(0.0_f32, 1.0_f32)
  end

  # Feeds a new ingredient into the held orb. With `require_shake_to_mix = true`,
  # it appears as an unmixed color ribbon (`mix_progress ~ 0.14`) until shaken!
  def eat_ingredient(
    new_color : Color,
    fill_delta : Float32 = 0.12_f32,
    new_viscosity : Float32 = -1.0_f32,
    gulp_impulse : Float32 = 1.0_f32,
  ) : Void
    sync_config_from_exports
    visc_opt = new_viscosity >= 0.0_f32 ? new_viscosity : nil
    @ingredient_color = new_color
    @liquid_state.feed_ingredient!(to_rgba(new_color), fill_delta, visc_opt, gulp_impulse, @liquid_config)
    @mix_progress = @liquid_state.mix_progress
    @last_emitted_mix = @mix_progress
    @was_mixing = true
    @editor_sim_timer = 4.0_f32 if Godot.editor_hint?
    emit(ingredient_eaten, new_color, @liquid_state.target_fill.to_f64)
  end

  # Injects passive locomotion / camera sway without advancing shake-gated mixing.
  def apply_sway_impulse(accel_x : Float32, accel_y : Float32, angular_accel : Float32 = 0.0_f32) : Void
    sync_config_from_exports
    loco_scale = @locomotion_sway_intensity.clamp(0.0_f32, 2.0_f32)
    look_scale = @look_sway_intensity.clamp(0.0_f32, 2.0_f32)
    @liquid_state.apply_motion_impulse!(
      accel_x * loco_scale,
      accel_y * loco_scale,
      angular_accel * look_scale,
      @liquid_config
    )
  end

  # Computes framerate-independent, wrap-safe passive sway impulses `(ix, iy, iang)`
  # from per-frame local velocity deltas `(m/s)` and raw camera yaw change `(rad)`.
  def self.compute_passive_sway_impulses(
    local_dv_x : Float32,
    local_dv_y : Float32,
    raw_dyaw : Float32,
    locomotion_scale : Float32 = 0.15_f32,
    look_scale : Float32 = 0.06_f32,
  ) : Tuple(Float32, Float32, Float32)
    loco = locomotion_scale.clamp(0.0_f32, 2.0_f32)
    look = look_scale.clamp(0.0_f32, 2.0_f32)
    delta_yaw = Math.atan2(Math.sin(raw_dyaw), Math.cos(raw_dyaw)).to_f32.clamp(-0.15_f32, 0.15_f32)
    dv_x = local_dv_x.clamp(-3.0_f32, 3.0_f32)
    dv_y = local_dv_y.clamp(-4.0_f32, 4.0_f32)
    {
      dv_x * 65.0_f32 * loco,
      dv_y * 45.0_f32 * loco,
      -delta_yaw * 1.6_f32 * look,
    }
  end

  # Runs BEFORE `SUCC#_unhandled_input` so holding Right-Click cleanly locks
  # 3D FPS camera mouse-look while allowing WASD locomotion to continue.
  def _input(event : Godot::InputEvent) : Void
    return if Godot.editor_hint?

    if mb = event.as_a?(Godot::InputEventMouseButton)
      if mb.get_button_index.value == 2_i64 # MOUSE_BUTTON_RIGHT
        if mb.is_pressed
          unless player_paused?
            set_shake_held(true)
            get_viewport.try(&.set_input_as_handled) if @lock_camera_while_shaking
          end
        else
          if @is_holding_shake
            set_shake_held(false)
            get_viewport.try(&.set_input_as_handled) if @lock_camera_while_shaking
          end
        end
        return
      end
    end

    if (mm = event.as_a?(Godot::InputEventMouseMotion)) && @is_holding_shake
      if player_paused?
        set_shake_held(false)
        return
      end
      rel = mm.get_relative
      feed_shake_mouse_delta(rel.x.to_f32, rel.y.to_f32)
      if @lock_camera_while_shaking
        get_viewport.try(&.set_input_as_handled)
      end
    end
  end

  def _unhandled_input(event : Godot::InputEvent) : Void
    return if Godot.editor_hint?
    return unless @debug_feed_hotkeys

    if (ke = event.as_a?(Godot::InputEventKey)) && ke.is_pressed && !ke.is_echo
      case ke.get_physical_keycode.value
      when 49_i64 # Key 1: Crimson Vitality Berry (thin, fizzy)
        eat_ingredient(Color.new(0.957_f32, 0.247_f32, 0.369_f32, 1.0_f32), 0.10_f32, 0.14_f32, 1.0_f32)
      when 50_i64 # Key 2: Solar Amber Nectar (medium viscosity)
        eat_ingredient(Color.new(0.980_f32, 0.800_f32, 0.082_f32, 1.0_f32), 0.10_f32, 0.42_f32, 1.0_f32)
      when 51_i64 # Key 3: Arcane Violet Aether (luminous)
        eat_ingredient(Color.new(0.659_f32, 0.333_f32, 0.969_f32, 1.0_f32), 0.10_f32, 0.26_f32, 1.15_f32)
      when 52_i64 # Key 4: Heavy Emerald Slime (high viscosity)
        eat_ingredient(Color.new(0.063_f32, 0.725_f32, 0.506_f32, 1.0_f32), -0.18_f32, 0.82_f32, 0.9_f32)
      end
    end
  end

  def _process(delta : Float64) : Void
    dt = delta.to_f32
    return if dt <= 0.0_f32

    cache_scene_nodes if @shader_mat.nil?

    if Godot.editor_hint?
      process_editor_mode(dt)
    else
      process_runtime_mode(dt)
    end
  end

  private def process_editor_mode(dt : Float32) : Void
    if @editor_sim_timer > 0.0_f32
      @editor_sim_timer = Math.max(0.0_f32, @editor_sim_timer - dt)
      sync_config_from_exports
      step_shake_burst(dt)
      @liquid_state.opacities = current_opacities
      @liquid_state.swirl_strength = @swirl_strength
      snap = @liquid_state.step!(dt, @liquid_config)
      @fill_amount = snap.fill_amount
      @viscosity = snap.viscosity
      @wobble_tilt = snap.wobble_tilt
      @agitation = snap.agitation
      @eat_ripple = snap.eat_ripple
      @mix_progress = snap.mix_progress
      if @was_mixing && !@liquid_state.mixing_active
        @was_mixing = false
        @liquid_color = from_rgba(snap.liquid_color)
      end
      sync_shader_uniforms(snap)
      @last_inspector_sig = compute_inspector_signature
      @has_inspector_cache = true
      return
    end

    sig = compute_inspector_signature
    if !@has_inspector_cache
      @last_inspector_sig = sig
      @has_inspector_cache = true
      return
    end

    return if sig == @last_inspector_sig

    @last_inspector_sig = sig
    sync_config_from_exports
    @liquid_state.fill_amount = @fill_amount.clamp(0.0_f32, 1.0_f32)
    @liquid_state.target_fill = @liquid_state.fill_amount
    @liquid_state.viscosity = @viscosity.clamp(0.0_f32, 1.0_f32)
    @liquid_state.target_viscosity = @liquid_state.viscosity
    @liquid_state.liquid_color = to_rgba(@liquid_color)
    @liquid_state.ingredient_color = to_rgba(@ingredient_color)
    @liquid_state.mix_progress = @mix_progress.clamp(0.0_f32, 1.0_f32)
    @liquid_state.swirl_strength = @swirl_strength
    @liquid_state.wobble_tilt = @wobble_tilt
    @liquid_state.agitation = @agitation
    @liquid_state.eat_ripple = @eat_ripple
    @liquid_state.opacities = current_opacities
    push_inspector_properties_to_material
  end

  private def process_runtime_mode(dt : Float32) : Void
    sync_config_from_exports

    # Release clutch automatically if player paused
    if @is_holding_shake && player_paused?
      set_shake_held(false)
    end

    if (@fill_amount - @last_runtime_fill).abs > 0.001_f32
      @liquid_state.fill_amount = @fill_amount.clamp(0.0_f32, 1.0_f32)
      @liquid_state.target_fill = @liquid_state.fill_amount
    end
    if (@viscosity - @last_runtime_visc).abs > 0.001_f32
      @liquid_state.viscosity = @viscosity.clamp(0.0_f32, 1.0_f32)
      @liquid_state.target_viscosity = @liquid_state.viscosity
    end

    step_diegetic_hand_rig(dt)
    step_shake_burst(dt)
    sample_succ_player_motion(dt)

    @liquid_state.swirl_strength = @swirl_strength
    @liquid_state.opacities = current_opacities

    snap = @liquid_state.step!(dt, @liquid_config)
    @fill_amount = snap.fill_amount
    @viscosity = snap.viscosity
    @last_runtime_fill = @fill_amount
    @last_runtime_visc = @viscosity
    @wobble_tilt = snap.wobble_tilt
    @agitation = snap.agitation
    @eat_ripple = snap.eat_ripple
    @mix_progress = snap.mix_progress

    if @liquid_state.mixing_active && (@mix_progress - @last_emitted_mix).abs >= 0.02_f32
      @last_emitted_mix = @mix_progress
      emit(mix_progressed, @mix_progress.to_f64)
    end

    if @was_mixing && !@liquid_state.mixing_active
      @was_mixing = false
      @liquid_color = from_rgba(snap.liquid_color)
      emit(mix_progressed, 1.0_f64)
      emit(mix_completed, @liquid_color)
    end

    sync_shader_uniforms(snap)
  end

  # Updates the 2D HUD hand offset & wrist rotation around `OrbHolder`'s original
  # resting position, feeding real 2D reversal accelerations into `OrbLiquidState`
  # while Right-Click is held, and smoothly springing back to `(0, 0)` on release.
  private def step_diegetic_hand_rig(dt : Float32) : Void
    clamped_dt = Math.min(dt, 0.05_f32)
    return if clamped_dt <= 0.0001_f32

    max_x = Math.max(@max_shake_offset.x.abs, 8.0_f32)
    max_y = Math.max(@max_shake_offset.y.abs, 8.0_f32)
    max_tilt_rad = @max_shake_tilt_deg * (Math::PI.to_f32 / 180.0_f32)

    dx = @pending_mouse_dx
    dy = @pending_mouse_dy
    @pending_mouse_dx = 0.0_f32
    @pending_mouse_dy = 0.0_f32

    if @is_holding_shake
      # Leaky wrist tether around original resting spot + responsive spring follow
      tether_relax = Math.exp(-5.5_f32 * clamped_dt)
      tx = (@hand_target.x * tether_relax + dx * 0.92_f32).clamp(-max_x, max_x)
      ty = (@hand_target.y * tether_relax + dy * 0.82_f32).clamp(-max_y, max_y)
      @hand_target = Vector2.new(tx, ty)

      omega_h = 24.0_f32
      zeta_h = 0.76_f32
      acc_x = (omega_h * omega_h) * (@hand_target.x - @hand_offset.x) - (2.0_f32 * zeta_h * omega_h) * @hand_vel.x
      acc_y = (omega_h * omega_h) * (@hand_target.y - @hand_offset.y) - (2.0_f32 * zeta_h * omega_h) * @hand_vel.y

      @hand_vel = Vector2.new(@hand_vel.x + acc_x * clamped_dt, @hand_vel.y + acc_y * clamped_dt)
      @hand_offset = Vector2.new(
        (@hand_offset.x + @hand_vel.x * clamped_dt).clamp(-max_x * 1.15_f32, max_x * 1.15_f32),
        (@hand_offset.y + @hand_vel.y * clamped_dt).clamp(-max_y * 1.15_f32, max_y * 1.15_f32)
      )

      # Wrist tilts naturally with lateral offset and lateral mouse velocity
      target_rot = ((@hand_offset.x / max_x) * 0.65_f32 + (@hand_vel.x / 900.0_f32) * 0.45_f32).clamp(-1.0_f32, 1.0_f32) * max_tilt_rad
      omega_r = 22.0_f32
      zeta_r = 0.78_f32
      rot_acc = (omega_r * omega_r) * (target_rot - @hand_rot) - (2.0_f32 * zeta_r * omega_r) * @hand_rot_vel
      @hand_rot_vel += rot_acc * clamped_dt
      @hand_rot = (@hand_rot + @hand_rot_vel * clamped_dt).clamp(-max_tilt_rad * 1.2_f32, max_tilt_rad * 1.2_f32)

      # True 2nd-order screen acceleration spikes on back-and-forth reversals!
      orb_ax = ((@hand_vel.x - @prev_hand_vel.x) / clamped_dt).clamp(-5500.0_f32, 5500.0_f32)
      orb_ay = ((@hand_vel.y - @prev_hand_vel.y) / clamped_dt).clamp(-4500.0_f32, 4500.0_f32)
      orb_alpha = ((@hand_rot_vel - @prev_hand_rot_vel) / clamped_dt).clamp(-45.0_f32, 45.0_f32)

      # Only inject shake energy when the hand is genuinely accelerating/moving
      if dx.abs > 0.01_f32 || dy.abs > 0.01_f32 || @hand_vel.length_squared > 4.0_f32
        @liquid_state.apply_shake_impulse!(orb_ax * 0.55_f32, orb_ay * 0.45_f32, orb_alpha * 0.35_f32, @liquid_config)
      end
    else
      # Critically-damped smooth return to exact resting position & upright 0 rad
      omega_ret = @return_spring_speed.clamp(4.0_f32, 30.0_f32)
      zeta_ret = 0.92_f32

      acc_x = -(omega_ret * omega_ret) * @hand_offset.x - (2.0_f32 * zeta_ret * omega_ret) * @hand_vel.x
      acc_y = -(omega_ret * omega_ret) * @hand_offset.y - (2.0_f32 * zeta_ret * omega_ret) * @hand_vel.y
      @hand_vel = Vector2.new(@hand_vel.x + acc_x * clamped_dt, @hand_vel.y + acc_y * clamped_dt)
      @hand_offset = Vector2.new(@hand_offset.x + @hand_vel.x * clamped_dt, @hand_offset.y + @hand_vel.y * clamped_dt)

      rot_acc = -(omega_ret * omega_ret) * @hand_rot - (2.0_f32 * zeta_ret * omega_ret) * @hand_rot_vel
      @hand_rot_vel += rot_acc * clamped_dt
      @hand_rot += @hand_rot_vel * clamped_dt

      if @hand_offset.length_squared < 0.02_f32 && @hand_vel.length_squared < 0.25_f32
        @hand_offset = Vector2.zero
        @hand_vel = Vector2.zero
      end
      if @hand_rot.abs < 0.0005_f32 && @hand_rot_vel.abs < 0.005_f32
        @hand_rot = 0.0_f32
        @hand_rot_vel = 0.0_f32
      end
    end

    @prev_hand_vel = @hand_vel
    @prev_hand_rot_vel = @hand_rot_vel

    apply_holder_transform
  end

  private def apply_holder_transform : Void
    holder = @orb_holder
    return unless holder && holder.alive? && @has_rest_offsets

    holder.set_offset(0_i64, (@rest_left + @hand_offset.x).to_f64)
    holder.set_offset(1_i64, (@rest_top + @hand_offset.y).to_f64)
    holder.set_offset(2_i64, (@rest_right + @hand_offset.x).to_f64)
    holder.set_offset(3_i64, (@rest_bottom + @hand_offset.y).to_f64)
    holder.set_rotation(@hand_rot.to_f64)
  end

  private def step_shake_burst(dt : Float32) : Void
    return unless @shake_burst_timer > 0.0_f32
    @shake_burst_timer = Math.max(0.0_f32, @shake_burst_timer - dt)
    @shake_clock += dt * 34.0_f32
    osc = Math.sin(@shake_clock).to_f32
    env = (@shake_burst_timer / 0.65_f32).clamp(0.0_f32, 1.0_f32)
    @liquid_state.apply_shake_impulse!(osc * 420.0_f32 * env, (osc.abs - 0.5_f32) * 180.0_f32 * env, -osc * 3.5_f32 * env, @liquid_config)
  end

  private def sync_config_from_exports : Void
    @liquid_config.require_shake_to_mix = @require_shake_to_mix
    @liquid_config.shake_mix_sensitivity = @shake_mix_sensitivity.clamp(0.05_f32, 3.0_f32)
    @liquid_config.settle_damping_scale = @settle_damping_scale.clamp(0.15_f32, 4.0_f32)
  end

  private def compute_inspector_signature : UInt64
    h = 14695981039346656037_u64
    vals = StaticArray[
      @back_opacity, @liquid_opacity, @face_opacity, @eyes_opacity, @glass_opacity,
      @fill_amount, @viscosity, @mix_progress, @swirl_strength,
      @wobble_tilt, @agitation, @eat_ripple,
      @absorption_density, @inner_glow, @bubble_amount,
      @liquid_color.r.to_f32, @liquid_color.g.to_f32, @liquid_color.b.to_f32, @liquid_color.a.to_f32,
      @ingredient_color.r.to_f32, @ingredient_color.g.to_f32, @ingredient_color.b.to_f32, @ingredient_color.a.to_f32,
    ]
    vals.each do |v|
      bits = (v * 10000.0_f32).round.to_i64.to_u64!
      h = (h ^ bits) &* 1099511628211_u64
    end
    h
  end

  private def push_inspector_properties_to_material : Void
    mat = @shader_mat
    return unless mat && mat.alive?

    eff = CrShader::Liquid::RgbaColor.mix_oklab(to_rgba(@liquid_color), to_rgba(@ingredient_color), @mix_progress)
    white = CrShader::Liquid::RgbaColor.new(1.0_f32, 1.0_f32, 1.0_f32, eff.a)
    shallow = CrShader::Liquid::RgbaColor.mix_oklab(eff, white, 0.35_f32)
    top_c = CrShader::Liquid::RgbaColor.mix_oklab(eff, white, 0.55_f32)

    mat.call("set_shader_parameter", "back_opacity", @back_opacity)
    mat.call("set_shader_parameter", "liquid_opacity", @liquid_opacity)
    mat.call("set_shader_parameter", "face_opacity", @face_opacity)
    mat.call("set_shader_parameter", "eyes_opacity", @eyes_opacity)
    mat.call("set_shader_parameter", "glass_opacity", @glass_opacity)

    mat.call("set_shader_parameter", "fill_amount", @fill_amount)
    mat.call("set_shader_parameter", "viscosity", @viscosity)
    mat.call("set_shader_parameter", "liquid_color", @liquid_color)
    mat.call("set_shader_parameter", "shallow_tint", from_rgba(shallow))
    mat.call("set_shader_parameter", "top_color", from_rgba(top_c))
    mat.call("set_shader_parameter", "ingredient_color", @ingredient_color)
    mat.call("set_shader_parameter", "mix_progress", @mix_progress)
    mat.call("set_shader_parameter", "swirl_strength", @swirl_strength)
    mat.call("set_shader_parameter", "wobble_tilt", @wobble_tilt)
    mat.call("set_shader_parameter", "agitation", @agitation)
    mat.call("set_shader_parameter", "eat_ripple", @eat_ripple)
    mat.call("set_shader_parameter", "absorption_density", @absorption_density)
    mat.call("set_shader_parameter", "inner_glow", @inner_glow)
    mat.call("set_shader_parameter", "bubble_amount", @bubble_amount)
  end

  private def cache_scene_nodes : Void
    if holder = get_node_or_null("OrbHolder").try(&.as_a?(Godot::Control))
      @orb_holder = holder
      unless @has_rest_offsets
        @rest_left = holder.get_offset(0_i64).to_f32
        @rest_top = holder.get_offset(1_i64).to_f32
        @rest_right = holder.get_offset(2_i64).to_f32
        @rest_bottom = holder.get_offset(3_i64).to_f32
        w = (@rest_right - @rest_left).abs
        h = (@rest_bottom - @rest_top).abs
        holder.set_pivot_offset(Vector2.new(w * 0.5_f32, h * 0.5_f32))
        @has_rest_offsets = true
      end
    end

    if vp = get_node_or_null("OrbHolder/OrbViewport").try(&.as_a?(Godot::SubViewport))
      @orb_viewport = vp
    end

    if spr = get_node_or_null("OrbHolder/OrbViewport/OrbSprite").try(&.as_a?(Godot::Sprite2D))
      @orb_sprite = spr
      if mat = spr.get_material.try(&.as_a?(Godot::ShaderMaterial))
        @shader_mat = mat
      end
    end
  end

  private def push_static_textures_if_needed : Void
    mat = @shader_mat
    return unless mat && mat.alive?
    mat.call("set_shader_parameter", "use_orb_textures", true)
    mat.call("set_shader_parameter", "auto_slosh", 0.0_f32) unless Godot.editor_hint?
  end

  private def find_succ_player : SUCC?
    if parent = get_parent.try(&.godot_as?(SUCC))
      return parent if parent.alive?
    end
    tree = get_tree
    return nil unless tree && tree.alive?
    root = tree.get_current_scene
    return nil unless root && root.alive?
    if direct = root.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))
      return direct if direct.alive?
    end
    nil
  rescue
    nil
  end

  private def player_paused? : Bool
    if p = find_succ_player
      return p.game_state != SUCC::GameState::PLAYING
    end
    false
  end

  private def sample_succ_player_motion(dt : Float32) : Void
    return unless dt > 0.0001_f32
    p = find_succ_player
    return unless p

    vel = p.get_velocity
    yaw = p.get_rotation.y.to_f32
    if @has_prev_player && !player_paused?
      delta_vel = vel - @prev_player_vel
      raw_dyaw = yaw - @prev_cam_yaw
      basis = p.get_global_transform.basis
      local_dv_x = basis.x.dot(delta_vel).to_f32
      local_dv_y = delta_vel.y.to_f32

      ix, iy, iang = PotionOrb.compute_passive_sway_impulses(
        local_dv_x,
        local_dv_y,
        raw_dyaw,
        @locomotion_sway_intensity,
        @look_sway_intensity
      )
      sync_config_from_exports
      @liquid_state.apply_motion_impulse!(ix, iy, iang, @liquid_config)
    else
      @has_prev_player = true
    end
    @prev_player_vel = vel
    @prev_cam_yaw = yaw
  rescue
  end

  private def sync_shader_uniforms(snap : CrShader::Liquid::ShaderUniformSnapshot) : Void
    mat = @shader_mat
    return unless mat && mat.alive?

    mat.call("set_shader_parameter", "back_opacity", snap.opacities.back_opacity)
    mat.call("set_shader_parameter", "liquid_opacity", snap.opacities.liquid_opacity)
    mat.call("set_shader_parameter", "face_opacity", snap.opacities.face_opacity)
    mat.call("set_shader_parameter", "eyes_opacity", snap.opacities.eyes_opacity)
    mat.call("set_shader_parameter", "glass_opacity", snap.opacities.glass_opacity)

    # Counter-rotate internal gravity by `@hand_rot` so rotating `OrbHolder` on
    # screen keeps the liquid horizon horizontal to world gravity without clipping!
    mat.call("set_shader_parameter", "container_tilt", @hand_rot)
    mat.call("set_shader_parameter", "fill_amount", snap.fill_amount)
    mat.call("set_shader_parameter", "wobble_tilt", snap.wobble_tilt)
    mat.call("set_shader_parameter", "agitation", snap.agitation)
    mat.call("set_shader_parameter", "eat_ripple", snap.eat_ripple)
    mat.call("set_shader_parameter", "viscosity", snap.viscosity)
    mat.call("set_shader_parameter", "liquid_color", from_rgba(snap.liquid_color))
    mat.call("set_shader_parameter", "shallow_tint", from_rgba(snap.shallow_tint))
    mat.call("set_shader_parameter", "top_color", from_rgba(snap.top_color))
    mat.call("set_shader_parameter", "ingredient_color", from_rgba(snap.ingredient_color))
    mat.call("set_shader_parameter", "mix_progress", snap.mix_progress)
    mat.call("set_shader_parameter", "swirl_strength", snap.swirl_strength)
    mat.call("set_shader_parameter", "absorption_density", @absorption_density)
    mat.call("set_shader_parameter", "inner_glow", @inner_glow)
    mat.call("set_shader_parameter", "bubble_amount", @bubble_amount)
    mat.call("set_shader_parameter", "auto_slosh", 0.0_f32)
  end

  private def current_opacities : CrShader::Liquid::OrbLayerOpacities
    CrShader::Liquid::OrbLayerOpacities.new(
      back_opacity: @back_opacity.clamp(0.0_f32, 1.0_f32),
      liquid_opacity: @liquid_opacity.clamp(0.0_f32, 1.0_f32),
      face_opacity: @face_opacity.clamp(0.0_f32, 1.0_f32),
      eyes_opacity: @eyes_opacity.clamp(0.0_f32, 1.0_f32),
      glass_opacity: @glass_opacity.clamp(0.0_f32, 1.0_f32)
    )
  end

  private def to_rgba(c : Color) : CrShader::Liquid::RgbaColor
    CrShader::Liquid::RgbaColor.new(c.r.to_f32, c.g.to_f32, c.b.to_f32, c.a.to_f32)
  end

  private def from_rgba(c : CrShader::Liquid::RgbaColor) : Color
    Color.new(c.r, c.g, c.b, c.a)
  end
end
