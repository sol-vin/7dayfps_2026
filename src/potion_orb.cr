# ==============================================================================
# PotionOrb — Diegetic 2D SubViewport Held Alchemical Orb HUD Controller
# ==============================================================================
# Supports:
# - Docking in either Left Hand (`Q` to shake, `TAB` to dump) or Right Hand
#   (`E` to shake, `R` to dump) via `PlayerHands`, as well as standalone preview.
# - Sequential multi-shake recipe evaluation (`RecipeBook#evaluate_mix`) where
#   shaking combines `current_substance_id` + `pending_ingredients` into a named
#   potion/paste/salve, an intermediate brew stage, `failed_brew`, or `EXPLODE`.
# - Lossless `OrbBrewSnapshot` persistence across world drops, charged throws,
#   and re-pickups with either hand.
@[Tool]
node PotionOrb < Control do
  ORB_HOLDER_WIDTH  = 272.0_f32
  ORB_HOLDER_HEIGHT = 246.0_f32
  ORB_GRIP_PIVOT_X  = 132.5_f32
  ORB_GRIP_PIVOT_Y  = 121.5_f32
  ORB_MARGIN_X      =  60.0_f32
  ORB_MARGIN_BOTTOM =  48.0_f32

  def self.grip_pivot : Vector2
    Vector2.new(ORB_GRIP_PIVOT_X, ORB_GRIP_PIVOT_Y)
  end

  signal ingredient_eaten(color : Color, target_fill : Float64)
  signal mix_progressed(progress : Float64)
  signal mix_completed(final_color : Color)
  signal shake_started
  signal shake_ended
  signal recipe_mixed(result_id : String)
  signal orb_exploded
  signal orb_dumped

  # --- One-Click Editor / Runtime Preview Actions ---
  @[ExportToolButton("Shake Orb")]
  def preview_shake_orb : Void
    shake_orb(1.15_f32)
  end

  @[ExportToolButton("Eat Ingredient Color")]
  def preview_eat_ingredient : Void
    eat_ingredient(@ingredient_color, 0.10_f32, -1.0_f32, 1.1_f32)
  end

  @[ExportToolButton("Dump Orb")]
  def preview_dump_orb : Void
    dump_contents!
  end

  # --- Per-Layer Opacity Controls (0.0 .. 1.0) ---
  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property back_opacity : Float32 = 0.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property liquid_opacity : Float32 = 0.94_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property face_opacity : Float32 = 0.92_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property eyes_opacity : Float32 = 1.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property glass_opacity : Float32 = 0.22_f32

  # --- Liquid State, Mixing & Slosh Sliders ---
  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property fill_amount : Float32 = 0.0_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property viscosity : Float32 = 0.22_f32

  @[Export]
  property liquid_color : Color = Color.new(0.24_f32, 0.36_f32, 0.34_f32, 1.0_f32)

  @[Export]
  property ingredient_color : Color = Color.new(0.18_f32, 0.80_f32, 0.44_f32, 1.0_f32)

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

  # --- Diegetic Shake & Return Tuning ---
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
  property debug_feed_hotkeys : Bool = false

  @[Export]
  property managed_by_hands : Bool = false

  @[Export(range: 1.0_f32..25.0_f32, step: 0.5_f32)]
  property explosion_knockback_speed : Float32 = 9.5_f32

  @[Export(range: -1.0_f32..2.0_f32, step: 0.01_f32)]
  property voice_glow_override : Float32 = -1.0_f32

  @[ExportGroup("Shake Audio")]
  @[Export(range: -24.0_f32..6.0_f32, step: 0.5_f32)]
  property shake_sfx_volume_db : Float32 = -2.5_f32

  @[Export(range: 0.01_f32..0.25_f32, step: 0.005_f32)]
  property shake_sfx_fade_in_sec : Float32 = 0.045_f32

  @[Export(range: 0.02_f32..0.50_f32, step: 0.01_f32)]
  property shake_sfx_fade_out_sec : Float32 = 0.13_f32

  getter current_voice_glow : Float32 = 0.0_f32
  getter last_dialog_line_id : String = ""

  # Diegetic liquid-shaking audio state (`bottle with liquid shaken 1..11.wav`)
  SHAKE_SFX_CROSSFADE_SEC        =  0.16_f32
  SHAKE_SFX_TURNAROUND_SEC       =  0.11_f32
  FALLBACK_SHAKE_CLIP_LEN        =  2.10_f32
  POST_SHAKE_DIZZY_MIN_MOUSE_PX  = 85.0_f32
  POST_SHAKE_DIZZY_QUIET_PAUSE_S =  0.26_f32

  getter shake_sfx_gain : Float32 = 0.0_f32
  getter shake_sfx_effective_db : Float32 = -60.0_f32
  getter? shake_sfx_playing : Bool = false
  getter? shake_sfx_actively_shaking : Bool = false
  getter current_shake_sfx_path : String = ""
  getter shake_sfx_clip_changes : Int32 = 0

  @liquid_state : CrShader::Liquid::OrbLiquidState = CrShader::Liquid::OrbLiquidState.new(fill_amount: 0.0_f32)
  @liquid_config : CrShader::Liquid::OrbLiquidConfig = CrShader::Liquid::OrbLiquidConfig.new
  @orb_viewport : Godot::SubViewport? = nil
  @orb_sprite : Godot::Sprite2D? = nil
  @orb_holder : Godot::Control? = nil
  @shader_mat : Godot::ShaderMaterial? = nil

  # Dual-hand & sequential recipe state
  getter held_side : Alchemy::HandSide = Alchemy::HandSide::Right
  getter current_substance_id : String? = nil
  getter pending_ingredients : ::Array(String) = [] of String
  getter last_reaction : Alchemy::ReactionKind = Alchemy::ReactionKind::None
  property recipe_book_override : RecipeBook? = nil
  property ingredient_list_override : IngredientList? = nil
  property journal_override : Alchemy::DiscoveryJournal? = nil

  # Charge-to-throw windup pose & hover anticipation driven by `PlayerHands`
  property external_windup_offset : Vector2 = Vector2.zero
  property external_windup_rot : Float32 = 0.0_f32
  property external_throw_charge_ratio : Float32 = 0.0_f32
  @ingredient_hover_active : Bool = false
  @expression_fsm : Alchemy::PotionOrbExpressionFSM = Alchemy::PotionOrbExpressionFSM.new
  @last_bound_eyes_path : String = ""

  def current_expression : Dialog::OrbExpression
    @expression_fsm.current_expression
  end

  def current_eyes_texture_path : String
    @expression_fsm.current_frame_path
  end

  def expression_fsm : Alchemy::PotionOrbExpressionFSM
    @expression_fsm
  end

  def trigger_expression!(expr : Dialog::OrbExpression, hold_sec : Float32 = 0.55_f32) : Void
    @expression_fsm.trigger_timed_override!(expr, hold_sec)
    sync_eyes_shader_parameters!
  end

  def trigger_blink!(double_blink : Bool = false) : Void
    @expression_fsm.trigger_blink!(double_blink)
    sync_eyes_shader_parameters!
  end
  @has_hold_marker_anchor : Bool = false
  @hold_marker_pos : Vector2 = Vector2.zero
  @hold_marker_rot : Float32 = 0.0_f32

  getter? has_hold_marker_anchor : Bool
  getter hold_marker_pos : Vector2

  # Diegetic clutch & spring-tethered 2D hand rig state
  @is_holding_shake : Bool = false
  @captured_mouse_standalone : Bool = false
  @has_rest_offsets : Bool = false
  @rest_left : Float32 = -(ORB_MARGIN_X + ORB_HOLDER_WIDTH)
  @rest_top : Float32 = -(ORB_MARGIN_BOTTOM + ORB_HOLDER_HEIGHT)
  @rest_right : Float32 = -ORB_MARGIN_X
  @rest_bottom : Float32 = -ORB_MARGIN_BOTTOM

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
  getter current_light_modulate : Color = Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
  @has_light_sample : Bool = false

  @shake_voice_a : Godot::AudioStreamPlayer? = nil
  @shake_voice_b : Godot::AudioStreamPlayer? = nil
  @shake_primary_is_a : Bool = true
  @shake_primary_elapsed : Float32 = 0.0_f32
  @shake_primary_duration : Float32 = FALLBACK_SHAKE_CLIP_LEN
  @shake_crossfade_alpha : Float32 = 1.0_f32 # 1.0 = full primary voice, < 1.0 = crossfading from secondary
  @shake_last_clip_index : Int32 = -1
  @shake_motion_hold : Float32 = 0.0_f32
  @shake_motion_sampled_this_frame : Bool = false
  @shake_sfx_intensity : Float32 = 0.0_f32
  @shake_distance_this_clutch : Float32 = 0.0_f32
  @post_shake_dizzy_armed : Bool = false
  @post_shake_quiet_timer : Float32 = 0.0_f32

  getter? post_shake_dizzy_armed : Bool

  def resolve_voice_glow_level : Float32
    if @voice_glow_override >= 0.0_f32
      @voice_glow_override.clamp(0.0_f32, 2.0_f32)
    elsif h = DialogHandler.instance
      # Only glow in HUD when the Potion Orb is not speaking from a separate 3D WorldPotionOrb!
      return 0.0_f32 if h.character_is_spatial_3d?(Dialog::Character::PotionOrb)
      h.orb_voice_level.clamp(0.0_f32, 2.0_f32)
    else
      0.0_f32
    end
  end

  def apply_external_light_modulate!(col : Color) : Void
    @current_light_modulate = col
    @has_light_sample = true
    refresh_holder_light_with_voice!
  end

  private def refresh_holder_light_with_voice! : Void
    return unless (holder = @orb_holder) && !holder.pointer.null? && holder.alive?
    base = @has_light_sample ? @current_light_modulate : Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
    if @current_voice_glow > 0.005_f32
      self_lit = (@current_voice_glow * 0.78_f32).clamp(0.0_f32, 1.0_f32)
      holder.set_modulate(Color.new(
        base.r.to_f32 + (1.0_f32 - base.r.to_f32) * self_lit,
        base.g.to_f32 + (1.0_f32 - base.g.to_f32) * self_lit,
        base.b.to_f32 + (1.0_f32 - base.b.to_f32) * self_lit,
        base.a.to_f32
      ))
    else
      holder.set_modulate(base)
    end
  end

  def _ready : Void
    if !@pointer.null? && alive?
      set("layout_mode", 1_i64)
      set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
      set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      set_visible(true)
    end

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
    @liquid_state.mixing_active = !@pending_ingredients.empty?
    @was_mixing = @liquid_state.mixing_active

    cache_scene_nodes
    dock_in_hand!(@held_side)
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
    set_process_input(!@managed_by_hands)
    set_process_unhandled_input(!@managed_by_hands)
  end

  def _exit_tree : Void
    stop_shake_sfx_immediately!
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

  def orb_holder_control : Godot::Control?
    @orb_holder
  end

  def orb_subviewport : Godot::SubViewport?
    @orb_viewport
  end

  # Docks `OrbHolder` into the Left Hand (bottom-left) or Right Hand (bottom-right) HUD slot.
  def dock_in_hand!(side : Alchemy::HandSide) : Void
    @held_side = side
    if side == Alchemy::HandSide::Left
      @rest_left = ORB_MARGIN_X
      @rest_top = -(ORB_MARGIN_BOTTOM + ORB_HOLDER_HEIGHT)
      @rest_right = ORB_MARGIN_X + ORB_HOLDER_WIDTH
      @rest_bottom = -ORB_MARGIN_BOTTOM
    else
      @rest_left = -(ORB_MARGIN_X + ORB_HOLDER_WIDTH)
      @rest_top = -(ORB_MARGIN_BOTTOM + ORB_HOLDER_HEIGHT)
      @rest_right = -ORB_MARGIN_X
      @rest_bottom = -ORB_MARGIN_BOTTOM
    end
    @has_rest_offsets = true

    if !@pointer.null? && alive?
      set("layout_mode", 1_i64)
      set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
      set_visible(true)
    end

    cache_scene_nodes if @orb_holder.nil?

    if holder = @orb_holder
      if !holder.pointer.null? && holder.alive?
        if svc = holder.godot_as?(Godot::SubViewportContainer)
          svc.set_stretch(false)
        end
        ax = side == Alchemy::HandSide::Left ? 0.0_f64 : 1.0_f64
        holder.set("layout_mode", 1_i64)
        holder.set_visible(true)
        holder.set_anchor(0_i64, ax, false, false)
        holder.set_anchor(1_i64, 1.0_f64, false, false)
        holder.set_anchor(2_i64, ax, false, false)
        holder.set_anchor(3_i64, 1.0_f64, false, false)
        holder.set_pivot_offset(Vector2.new(ORB_GRIP_PIVOT_X, ORB_GRIP_PIVOT_Y))
        apply_holder_transform unless @managed_by_hands && @has_hold_marker_anchor
      end
    end

    if (vp = @orb_viewport) && !vp.pointer.null? && vp.alive?
      target_sz = Vector2i.new(ORB_HOLDER_WIDTH.to_i32, ORB_HOLDER_HEIGHT.to_i32)
      vp.set_size(target_sz) if vp.get_size != target_sz
    end

    if (spr = @orb_sprite) && !spr.pointer.null? && spr.alive?
      spr.set_visible(true)
      spr.set_position(Vector2.new(ORB_HOLDER_WIDTH * 0.5_f32, ORB_HOLDER_HEIGHT * 0.5_f32))
      spr.set_scale(Vector2.new(Alchemy::ORB_VIEWPORT_SPRITE_SCALE, Alchemy::ORB_VIEWPORT_SPRITE_SCALE))
    end
  end

  # Anchors `OrbHolder` so its visual glass cavity center (`ORB_GRIP_PIVOT`) locks 1:1
  # onto the holding hand's `HoldMarker` with matching wrist rotation.
  def sync_to_hold_marker!(marker_pos : Vector2, total_rot : Float32) : Void
    @has_hold_marker_anchor = true
    @hold_marker_pos = marker_pos
    @hold_marker_rot = total_rot
    apply_holder_transform
    if (mat = @shader_mat) && !mat.pointer.null? && mat.alive?
      mat.call("set_shader_parameter", "container_tilt", total_rot)
    end
  end

  # Returns the 2D HUD drop zone `Rect2` in viewport coordinates for drag-to-feed hit testing.
  def screen_drop_rect(viewport_size : Vector2 = Vector2.new(1152.0_f32, 648.0_f32), padding : Float32 = 22.0_f32) : Rect2
    if (holder = @orb_holder) && !holder.pointer.null? && holder.alive? && holder.is_inside_tree
      gr = holder.get_global_rect
      if gr.size.x > 4.0_f32 && gr.size.y > 4.0_f32
        return Rect2.new(
          Vector2.new(gr.position.x - padding, gr.position.y - padding),
          Vector2.new(gr.size.x + padding * 2.0_f32, gr.size.y + padding * 2.0_f32)
        )
      end
    end

    if @has_hold_marker_anchor
      base_x = @hold_marker_pos.x - ORB_GRIP_PIVOT_X
      base_y = @hold_marker_pos.y - ORB_GRIP_PIVOT_Y
      return Rect2.new(
        Vector2.new(base_x - padding, base_y - padding),
        Vector2.new(ORB_HOLDER_WIDTH + padding * 2.0_f32, ORB_HOLDER_HEIGHT + padding * 2.0_f32)
      )
    end

    base_x = if @held_side == Alchemy::HandSide::Left
               ORB_MARGIN_X + @hand_offset.x + @external_windup_offset.x
             else
               viewport_size.x - ORB_MARGIN_X - ORB_HOLDER_WIDTH + @hand_offset.x + @external_windup_offset.x
             end
    base_y = viewport_size.y - ORB_MARGIN_BOTTOM - ORB_HOLDER_HEIGHT + @hand_offset.y + @external_windup_offset.y

    Rect2.new(
      Vector2.new(base_x - padding, base_y - padding),
      Vector2.new(ORB_HOLDER_WIDTH + padding * 2.0_f32, ORB_HOLDER_HEIGHT + padding * 2.0_f32)
    )
  end

  def set_ingredient_hover!(hovering : Bool) : Void
    if hovering && !@ingredient_hover_active
      @liquid_state.eat_ripple = Math.max(@liquid_state.eat_ripple, 0.25_f32)
    end
    @ingredient_hover_active = hovering
  end

  # Exports a complete value snapshot of the orb's liquid and sequential recipe state.
  def export_snapshot(extra_agitation : Float32 = 0.0_f32) : Alchemy::OrbBrewSnapshot
    Alchemy::OrbBrewSnapshot.new(
      fill_amount: @fill_amount.clamp(0.0_f32, 1.0_f32),
      viscosity: @viscosity.clamp(0.0_f32, 1.0_f32),
      liquid_color: @liquid_color,
      ingredient_color: @ingredient_color,
      mix_progress: @mix_progress.clamp(0.0_f32, 1.0_f32),
      swirl_strength: @swirl_strength.clamp(0.0_f32, 2.5_f32),
      wobble_tilt: @liquid_state.wobble_tilt.clamp(-1.2_f32, 1.2_f32),
      wobble_velocity: @liquid_state.wobble_velocity,
      agitation: (@agitation + extra_agitation).clamp(0.0_f32, 1.5_f32),
      eat_ripple: @liquid_state.eat_ripple.clamp(0.0_f32, 1.0_f32),
      current_substance_id: @current_substance_id,
      pending_ingredients: @pending_ingredients.dup,
      bubble_phase: @liquid_state.bubble_phase,
      wave_phase: @liquid_state.wave_phase,
      swirl_phase: @liquid_state.swirl_phase,
      expression: @expression_fsm.current_expression,
      expression_hold_sec: @expression_fsm.override_timer
    )
  end

  # Restores a previously exported `OrbBrewSnapshot` when picked up into either hand.
  def restore_snapshot!(snap : Alchemy::OrbBrewSnapshot) : Void
    @fill_amount = snap.fill_amount.clamp(0.0_f32, 1.0_f32)
    @viscosity = snap.viscosity.clamp(0.0_f32, 1.0_f32)
    @liquid_color = snap.liquid_color
    @ingredient_color = snap.ingredient_color
    @mix_progress = snap.mix_progress.clamp(0.0_f32, 1.0_f32)
    @swirl_strength = snap.swirl_strength.clamp(0.0_f32, 2.5_f32)
    @wobble_tilt = snap.wobble_tilt.clamp(-1.2_f32, 1.2_f32)
    @agitation = snap.agitation.clamp(0.0_f32, 1.5_f32)
    @eat_ripple = snap.eat_ripple.clamp(0.0_f32, 1.0_f32)
    @current_substance_id = snap.current_substance_id
    @pending_ingredients = snap.pending_ingredients.dup
    @last_reaction = Alchemy::ReactionKind::None
    @shake_distance_this_clutch = 0.0_f32
    @post_shake_dizzy_armed = false
    @post_shake_quiet_timer = 0.0_f32
    @expression_fsm.restore_state!(snap.expression, snap.expression_hold_sec)

    @liquid_state.fill_amount = @fill_amount
    @liquid_state.target_fill = @fill_amount
    @liquid_state.viscosity = @viscosity
    @liquid_state.target_viscosity = @viscosity
    @liquid_state.liquid_color = to_rgba(@liquid_color)
    @liquid_state.ingredient_color = to_rgba(@ingredient_color)
    @liquid_state.mix_progress = @mix_progress
    @liquid_state.swirl_strength = @swirl_strength
    @liquid_state.wobble_tilt = @wobble_tilt
    @liquid_state.wobble_velocity = snap.wobble_velocity
    @liquid_state.agitation = @agitation
    @liquid_state.eat_ripple = @eat_ripple
    @liquid_state.bubble_phase = snap.bubble_phase
    @liquid_state.wave_phase = snap.wave_phase
    @liquid_state.swirl_phase = snap.swirl_phase
    @liquid_state.mixing_active = !@pending_ingredients.empty?
    @was_mixing = @liquid_state.mixing_active
    @last_runtime_fill = @fill_amount
    @last_runtime_visc = @viscosity

    if !@pointer.null? && alive?
      sync_shader_uniforms(@liquid_state.snapshot)
    end
  end

  # Feeds a registered alchemy ingredient into the orb, queueing it into `@pending_ingredients`
  # until the player shakes the orb to complete the mix!
  def feed_recipe_ingredient(spec : Alchemy::IngredientSpec, gulp_impulse : Float32 = 1.05_f32) : Void
    ing_id = spec.id.strip.downcase
    return if ing_id.empty?

    was_completely_empty = @fill_amount <= 0.015_f32 &&
                           @liquid_state.target_fill <= 0.015_f32 &&
                           (@current_substance_id.nil? || @current_substance_id.not_nil!.empty?) &&
                           @pending_ingredients.empty?

    if was_completely_empty
      # Seed a muted dark herbal base in the empty cavity so even a single-ingredient
      # recipe (`Greenleaf -> Mix == Basic Salve`) displays a clear unmixed ribbon until shaken!
      muted = Color.new(
        (spec.color.r.to_f32 * 0.35_f32 + 0.08_f32).clamp(0.0_f32, 1.0_f32),
        (spec.color.g.to_f32 * 0.35_f32 + 0.10_f32).clamp(0.0_f32, 1.0_f32),
        (spec.color.b.to_f32 * 0.35_f32 + 0.10_f32).clamp(0.0_f32, 1.0_f32),
        1.0_f32
      )
      @liquid_color = muted
      @liquid_state.liquid_color = to_rgba(muted)
    end

    @pending_ingredients << ing_id
    @last_reaction = Alchemy::ReactionKind::None
    eat_ingredient(spec.color, spec.fill_delta, spec.viscosity, gulp_impulse)
    if played = Dialog::PotionOrbVoices.trigger_eat_ingredient!(ing_id)
      @last_dialog_line_id = played.effective_id
    end
  end

  def feed_recipe_ingredient(ing_def : IngredientDef, gulp_impulse : Float32 = 1.05_f32) : Void
    feed_recipe_ingredient(ing_def.to_spec, gulp_impulse)
  end

  def feed_recipe_ingredient_id(ingredient_id : String, gulp_impulse : Float32 = 1.05_f32) : Bool
    list = @ingredient_list_override || IngredientList.load_master
    if spec = list.find_spec(ingredient_id)
      feed_recipe_ingredient(spec, gulp_impulse)
      true
    else
      false
    end
  end

  def feed_ingredient_by_id(ingredient_id : String) : Bool
    feed_recipe_ingredient_id(ingredient_id)
  end

  # Extracts the completed named potion/byproduct result (when `@pending_ingredients` is empty)
  # while dumping & resetting the orb's liquid state.
  def extract_or_dump_contents! : String?
    had_contents = @fill_amount > 0.01_f32 ||
                   @liquid_state.target_fill > 0.01_f32 ||
                   !@pending_ingredients.empty? ||
                   !(@current_substance_id.nil? || @current_substance_id.not_nil!.empty?)
    extracted_id : String? = nil
    if @pending_ingredients.empty?
      if (cid = @current_substance_id) && !cid.empty? && !cid.starts_with?("__mix:")
        extracted_id = cid
      end
    end

    @current_substance_id = nil
    @pending_ingredients.clear
    @was_mixing = false
    @last_reaction = Alchemy::ReactionKind::None
    @shake_distance_this_clutch = 0.0_f32
    @post_shake_dizzy_armed = false
    @post_shake_quiet_timer = 0.0_f32

    @fill_amount = 0.0_f32
    @mix_progress = 0.0_f32
    @last_runtime_fill = 0.0_f32

    @liquid_state.fill_amount = 0.0_f32
    @liquid_state.target_fill = 0.0_f32
    @liquid_state.mix_progress = 0.0_f32
    @liquid_state.mixing_active = false
    @liquid_state.eat_ripple = 0.65_f32
    @liquid_state.agitation = 0.55_f32

    dir = @held_side == Alchemy::HandSide::Left ? -1.0_f32 : 1.0_f32
    @hand_rot_vel += dir * 6.5_f32
    @hand_vel = Vector2.new(@hand_vel.x + dir * 90.0_f32, @hand_vel.y + 140.0_f32)

    if had_contents
      @expression_fsm.trigger_timed_override!(Dialog::OrbExpression::Closed, 0.65_f32)
      if played = Dialog::PotionOrbVoices.trigger_vomit!(context: self)
        @last_dialog_line_id = played.effective_id
      end
    end

    if !@pointer.null? && alive?
      sync_shader_uniforms(@liquid_state.snapshot)
      emit(orb_dumped)
    end
    extracted_id
  end

  # Secondary Use (`TAB` Left Hand / `R` Right Hand): dumps out all liquid & resets recipe state.
  def dump_contents! : Void
    extract_or_dump_contents!
  end

  # Programmatic / headless step helper for unit tests and simulation ticks.
  def simulate_step!(dt : Float32) : CrShader::Liquid::ShaderUniformSnapshot
    sync_config_from_exports
    step_shake_burst(dt)
    snap = @liquid_state.step!(dt, @liquid_config)
    @fill_amount = snap.fill_amount
    @viscosity = snap.viscosity
    @last_runtime_fill = @fill_amount
    @last_runtime_visc = @viscosity
    @wobble_tilt = snap.wobble_tilt
    @agitation = snap.agitation
    @eat_ripple = snap.eat_ripple
    @mix_progress = snap.mix_progress
    @current_voice_glow = resolve_voice_glow_level

    if @was_mixing && !@liquid_state.mixing_active
      finalize_completed_shake!(snap)
    end
    step_expression_fsm!(dt)
    step_shake_sfx!(dt)
    step_post_shake_dizzy!(dt)
    snap
  end

  # Programmatic / input hook to engage or release the shake clutch.
  def set_shake_held(held : Bool, manage_mouse_capture : Bool = true) : Void
    return if held == @is_holding_shake
    if held
      @is_holding_shake = true
      @pending_mouse_dx = 0.0_f32
      @pending_mouse_dy = 0.0_f32
      @shake_distance_this_clutch = 0.0_f32
      @post_shake_quiet_timer = 0.0_f32
      if !@managed_by_hands && manage_mouse_capture && !Godot.editor_hint? && find_succ_player.nil?
        if Godot::Input.mouse_mode != Godot::Input::MouseMode::MouseModeCaptured
          Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeCaptured
          @captured_mouse_standalone = true
        end
      end
      emit(shake_started) if !@pointer.null? && alive?
    else
      should_play_dizzy = @post_shake_dizzy_armed && has_liquid_for_shake_sfx?
      @is_holding_shake = false
      @pending_mouse_dx = 0.0_f32
      @pending_mouse_dy = 0.0_f32
      @hand_target = Vector2.zero
      @shake_motion_hold = 0.0_f32
      @shake_motion_sampled_this_frame = false
      @shake_distance_this_clutch = 0.0_f32
      @post_shake_quiet_timer = 0.0_f32
      @post_shake_dizzy_armed = false
      if @captured_mouse_standalone
        Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeVisible
        @captured_mouse_standalone = false
      end
      if should_play_dizzy
        emit_post_shake_dizzy!
      end
      emit(shake_ended) if !@pointer.null? && alive?
    end
  end

  # Feeds raw mouse delta `(dx, dy)` while the orb is clutched in shake mode.
  def feed_shake_mouse_delta(dx : Float32, dy : Float32) : Void
    return unless dx.finite? && dy.finite?
    @pending_mouse_dx += dx
    @pending_mouse_dy += dy
    if @is_holding_shake && has_liquid_for_shake_sfx?
      dist = Math.hypot(dx, dy).to_f32
      if dist > 0.01_f32
        @shake_distance_this_clutch += dist
        @post_shake_quiet_timer = 0.0_f32
        if @shake_distance_this_clutch >= POST_SHAKE_DIZZY_MIN_MOUSE_PX
          @post_shake_dizzy_armed = true
        end
      end
    end
  end

  # Triggers a synthetic preview shake burst (used by the Editor Inspector tool button).
  def shake_orb(intensity : Float32 = 1.0_f32) : Void
    s = intensity.clamp(0.1_f32, 3.0_f32)
    @shake_burst_timer = 0.65_f32
    @editor_sim_timer = 4.5_f32 if !@pointer.null? && Godot.editor_hint?
    if has_liquid_for_shake_sfx? && (Godot::Bridge.init_done? ? !Godot.editor_hint? : true)
      @post_shake_dizzy_armed = true
      @post_shake_quiet_timer = 0.0_f32
    end
    dir = @liquid_state.wobble_tilt >= 0.0_f32 ? -1.0_f32 : 1.0_f32
    sync_config_from_exports
    @liquid_state.apply_shake_impulse!(dir * 1650.0_f32 * s, 550.0_f32 * s, -dir * 14.0_f32 * s, @liquid_config)
    @liquid_state.eat_ripple = (@liquid_state.eat_ripple + 0.45_f32 * s).clamp(0.0_f32, 1.0_f32)
  end

  # Feeds a raw color/fill ingredient into the orb's liquid physics solver.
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
    if !@pointer.null? && alive?
      @editor_sim_timer = 4.0_f32 if Godot.editor_hint?
      emit(ingredient_eaten, new_color, @liquid_state.target_fill.to_f64)
    end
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

  # Standalone scene preview input (disabled automatically when `@managed_by_hands == true`).
  def _input(event : Godot::InputEvent) : Void
    return if @managed_by_hands || Godot.editor_hint?

    if mb = event.as_a?(Godot::InputEventMouseButton)
      if mb.get_button_index.value == 2_i64
        if mb.is_pressed
          unless player_paused?
            set_shake_held(true)
            get_viewport.try(&.set_input_as_handled) if @lock_camera_while_shaking
          end
        elsif @is_holding_shake
          set_shake_held(false)
          get_viewport.try(&.set_input_as_handled) if @lock_camera_while_shaking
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
    return if @managed_by_hands || Godot.editor_hint?
    return unless @debug_feed_hotkeys

    if (ke = event.as_a?(Godot::InputEventKey)) && ke.is_pressed && !ke.is_echo
      case ke.get_physical_keycode.value
      when 49_i64 then feed_recipe_ingredient_id("greenleaf")
      when 50_i64 then feed_recipe_ingredient_id("redshroom")
      when 51_i64 then feed_recipe_ingredient_id("demonweed")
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

  private def finalize_completed_shake!(snap : CrShader::Liquid::ShaderUniformSnapshot) : Void
    @was_mixing = false
    @liquid_color = from_rgba(snap.liquid_color)

    if !@pending_ingredients.empty?
      book = @recipe_book_override || RecipeBook.load_master
      ing_list = @ingredient_list_override || IngredientList.load_master
      mixed_item_count = @pending_ingredients.size + ((@current_substance_id.nil? || @current_substance_id.not_nil!.empty?) ? 0 : 1)
      outcome = book.evaluate_mix(@current_substance_id, @pending_ingredients, ing_list.failed_result_id)
      @pending_ingredients.clear

      case outcome.kind
      when Alchemy::MixOutcomeKind::Reaction
        if outcome.explodes?
          @last_reaction = Alchemy::ReactionKind::Explode
          trigger_explosion!
          return
        end
      when Alchemy::MixOutcomeKind::Substance, Alchemy::MixOutcomeKind::Failed
        @current_substance_id = outcome.substance_id
        resolved_spec = ing_list.find_spec(outcome.substance_id)
        if spec = resolved_spec
          apply_resolved_substance_visuals!(spec)
        elsif outcome.failed?
          apply_resolved_substance_visuals!(ing_list.failed_spec)
        end
        if outcome.failed? || outcome.substance_id == ing_list.failed_result_id
          if played = Dialog.trigger_brew_failed_reaction!(mixed_item_count)
            @last_dialog_line_id = played.effective_id
          end
        elsif spec = resolved_spec
          if played = Dialog::WizardVoices.trigger_substance_brewed!(spec.id, spec.potion?)
            @last_dialog_line_id = played.effective_id
          end
        end
        if j = (@journal_override || (!@pointer.null? && alive? ? Alchemy::DiscoveryJournal.active : nil))
          j.discover!(outcome.substance_id, ing_list)
        end
        if !@pointer.null? && alive?
          emit(recipe_mixed, outcome.substance_id)
        end
      when Alchemy::MixOutcomeKind::AnonymousStage
        @current_substance_id = outcome.substance_id
        if !@pointer.null? && alive?
          emit(recipe_mixed, outcome.substance_id)
        end
      end

      if (@is_holding_shake || @shake_burst_timer > 0.0_f32) && has_liquid_for_shake_sfx?
        @post_shake_dizzy_armed = true
      end
    end

    if !@pointer.null? && alive?
      emit(mix_progressed, 1.0_f64)
      emit(mix_completed, @liquid_color)
    end
  end

  private def apply_resolved_substance_visuals!(spec : Alchemy::IngredientSpec) : Void
    @liquid_color = spec.color
    @ingredient_color = spec.color
    @viscosity = spec.viscosity.clamp(0.0_f32, 1.0_f32)
    @last_runtime_visc = @viscosity
    @liquid_state.liquid_color = to_rgba(spec.color)
    @liquid_state.ingredient_color = to_rgba(spec.color)
    @liquid_state.viscosity = @viscosity
    @liquid_state.target_viscosity = @viscosity
    @liquid_state.eat_ripple = Math.max(@liquid_state.eat_ripple, 0.55_f32)
  end

  def trigger_explosion! : Void
    @current_substance_id = nil
    @pending_ingredients.clear
    @was_mixing = false
    @shake_distance_this_clutch = 0.0_f32
    @post_shake_dizzy_armed = false
    @post_shake_quiet_timer = 0.0_f32
    @fill_amount = 0.0_f32
    @mix_progress = 0.0_f32
    @last_runtime_fill = 0.0_f32

    @liquid_state.fill_amount = 0.0_f32
    @liquid_state.target_fill = 0.0_f32
    @liquid_state.mix_progress = 0.0_f32
    @liquid_state.mixing_active = false
    @liquid_state.agitation = 1.5_f32
    @liquid_state.eat_ripple = 1.0_f32

    # Violent 2D hand recoil kick
    kick_dir = @held_side == Alchemy::HandSide::Left ? -1.0_f32 : 1.0_f32
    @hand_vel = Vector2.new(kick_dir * 420.0_f32, 360.0_f32)
    @hand_rot_vel = kick_dir * 16.0_f32
    @expression_fsm.trigger_timed_override!(Dialog::OrbExpression::Closed, 0.75_f32)

    if played = Dialog::WizardVoices.trigger_explosion!
      @last_dialog_line_id = played.effective_id
    end

    if !@pointer.null? && alive?
      # Knock back SUCC player & nearby RigidBody3D world items
      if player = find_succ_player
        back_dir = (player.global_transform.basis * Vector3::BACK).normalized
        kb = back_dir * @explosion_knockback_speed + Vector3.new(0.0_f32, @explosion_knockback_speed * 0.48_f32, 0.0_f32)
        player.velocity = player.velocity + kb
      end
      if is_inside_tree && !Godot.editor_hint?
        SfxManager.play_2d!(Audio::SfxBank::GlassShatter, volume_db: 0.0_f32, pitch_min: 0.88_f32, pitch_max: 0.96_f32, context: self)
        SfxManager.play_2d!(Audio::SfxBank::GlassDing, volume_db: -6.5_f32, pitch_min: 0.85_f32, pitch_max: 0.95_f32, context: self)
      end
      sync_shader_uniforms(@liquid_state.snapshot)
      emit(orb_exploded)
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
    step_standalone_world_lighting(dt) unless @managed_by_hands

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
      finalize_completed_shake!(snap)
      snap = @liquid_state.snapshot
    end

    @current_voice_glow = resolve_voice_glow_level
    step_expression_fsm!(dt)
    step_shake_sfx!(dt)
    step_post_shake_dizzy!(dt)
    sync_shader_uniforms(snap)
  end

  MAX_RIG_SUBSTEP_DT = 0.0025_f32

  # Advances the spring-tethered 2D shake rig by `dt` seconds (callable directly in headless specs).
  def step_shake_rig!(dt : Float32) : Void
    sync_config_from_exports
    step_diegetic_hand_rig(dt)
  end

  private def step_diegetic_hand_rig(dt : Float32) : Void
    clamped_dt = Math.min(dt, 0.05_f32)
    return if clamped_dt <= 0.00005_f32

    max_x = Math.max(@max_shake_offset.x.abs, 8.0_f32)
    max_y = Math.max(@max_shake_offset.y.abs, 8.0_f32)
    limit_x = max_x * 1.15_f32
    limit_y = max_y * 1.15_f32
    max_tilt_rad = @max_shake_tilt_deg * (Math::PI.to_f32 / 180.0_f32)
    limit_rot = max_tilt_rad * 1.2_f32

    dx = @pending_mouse_dx
    dy = @pending_mouse_dy
    @pending_mouse_dx = 0.0_f32
    @pending_mouse_dy = 0.0_f32

    # Sub-step at <= 4ms so the spring-damper is unconditionally stable and identical
    # across 20 FPS frame spikes, 60 Hz VSync, and 240..1000+ FPS uncapped rendering.
    steps = Math.max(1, (clamped_dt / MAX_RIG_SUBSTEP_DT).ceil.to_i32)
    sub_dt = clamped_dt / steps.to_f32

    if @is_holding_shake
      sub_dx = dx / steps.to_f32
      sub_dy = dy / steps.to_f32
      tether_relax = Math.exp(-4.5_f32 * sub_dt).to_f32
      omega_h = 30.0_f32
      zeta_h = 0.86_f32
      omega_r = 28.0_f32
      zeta_r = 0.86_f32

      steps.times do
        tx = (@hand_target.x * tether_relax + sub_dx * 0.90_f32).clamp(-max_x, max_x)
        ty = (@hand_target.y * tether_relax + sub_dy * 0.80_f32).clamp(-max_y, max_y)
        @hand_target = Vector2.new(tx, ty)

        acc_x = (omega_h * omega_h) * (@hand_target.x - @hand_offset.x) - (2.0_f32 * zeta_h * omega_h) * @hand_vel.x
        acc_y = (omega_h * omega_h) * (@hand_target.y - @hand_offset.y) - (2.0_f32 * zeta_h * omega_h) * @hand_vel.y

        vx = @hand_vel.x + acc_x * sub_dt
        vy = @hand_vel.y + acc_y * sub_dt
        nx = @hand_offset.x + vx * sub_dt
        ny = @hand_offset.y + vy * sub_dt

        if nx > limit_x
          nx = limit_x
          vx = 0.0_f32 if vx > 0.0_f32
        elsif nx < -limit_x
          nx = -limit_x
          vx = 0.0_f32 if vx < 0.0_f32
        end
        if ny > limit_y
          ny = limit_y
          vy = 0.0_f32 if vy > 0.0_f32
        elsif ny < -limit_y
          ny = -limit_y
          vy = 0.0_f32 if vy < 0.0_f32
        end

        @hand_vel = Vector2.new(vx, vy)
        @hand_offset = Vector2.new(nx, ny)

        target_rot = ((@hand_offset.x / max_x) * 0.96_f32 + (@hand_vel.x / 1200.0_f32) * 0.28_f32).clamp(-1.0_f32, 1.0_f32) * max_tilt_rad
        rot_acc = (omega_r * omega_r) * (target_rot - @hand_rot) - (2.0_f32 * zeta_r * omega_r) * @hand_rot_vel
        rv = @hand_rot_vel + rot_acc * sub_dt
        nr = @hand_rot + rv * sub_dt
        if nr > limit_rot
          nr = limit_rot
          rv = 0.0_f32 if rv > 0.0_f32
        elsif nr < -limit_rot
          nr = -limit_rot
          rv = 0.0_f32 if rv < 0.0_f32
        end
        @hand_rot_vel = rv
        @hand_rot = nr
      end

      # Framerate-independent velocity change (Δv = ∫ a dt) without `1/dt` high-FPS blowup
      dv_x = (@hand_vel.x - @prev_hand_vel.x).clamp(-1400.0_f32, 1400.0_f32)
      dv_y = (@hand_vel.y - @prev_hand_vel.y).clamp(-1200.0_f32, 1200.0_f32)
      d_rot_vel = (@hand_rot_vel - @prev_hand_rot_vel).clamp(-18.0_f32, 18.0_f32)

      if dx.abs > 0.01_f32 || dy.abs > 0.01_f32 || @hand_vel.length_squared > 1.0_f32 || @hand_target.length_squared > 1.0_f32
        @liquid_state.apply_shake_impulse!(dv_x * 1.45_f32, dv_y * 1.15_f32, -d_rot_vel * 0.45_f32, @liquid_config)
      end

      mouse_spd = Math.hypot(dx, dy).to_f32 / Math.max(clamped_dt, 0.004_f32)
      rig_spd = @hand_vel.length + @hand_rot_vel.abs * 28.0_f32
      motion_energy = Math.max(mouse_spd / 320.0_f32, rig_spd / 260.0_f32).clamp(0.0_f32, 1.35_f32)
      if mouse_spd >= 45.0_f32
        @shake_motion_hold = SHAKE_SFX_TURNAROUND_SEC
        @shake_motion_sampled_this_frame = true
        @shake_sfx_intensity = (@shake_sfx_intensity * 0.50_f32 + motion_energy.clamp(0.28_f32, 1.0_f32) * 0.50_f32).clamp(0.0_f32, 1.0_f32)
      elsif @shake_motion_hold > 0.001_f32
        @shake_sfx_intensity = (@shake_sfx_intensity * 0.70_f32 + motion_energy.clamp(0.20_f32, 1.0_f32) * 0.30_f32).clamp(0.0_f32, 1.0_f32)
      end
    else
      hover_lift_y = @ingredient_hover_active ? -12.0_f32 : 0.0_f32
      omega_ret = @return_spring_speed.clamp(4.0_f32, 30.0_f32)
      zeta_ret = 0.92_f32

      steps.times do
        acc_x = -(omega_ret * omega_ret) * @hand_offset.x - (2.0_f32 * zeta_ret * omega_ret) * @hand_vel.x
        acc_y = (omega_ret * omega_ret) * (hover_lift_y - @hand_offset.y) - (2.0_f32 * zeta_ret * omega_ret) * @hand_vel.y
        @hand_vel = Vector2.new(@hand_vel.x + acc_x * sub_dt, @hand_vel.y + acc_y * sub_dt)
        @hand_offset = Vector2.new(@hand_offset.x + @hand_vel.x * sub_dt, @hand_offset.y + @hand_vel.y * sub_dt)

        rot_acc = -(omega_ret * omega_ret) * @hand_rot - (2.0_f32 * zeta_ret * omega_ret) * @hand_rot_vel
        @hand_rot_vel += rot_acc * sub_dt
        @hand_rot += @hand_rot_vel * sub_dt
      end

      if !@ingredient_hover_active && @hand_offset.length_squared < 0.02_f32 && @hand_vel.length_squared < 0.25_f32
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

    # When managed by `PlayerHands`, let `PlayerHands` (priority 1) be the sole writer
    # of `OrbHolder`'s transform using this frame's solved `HoldMarker` pose.
    apply_holder_transform unless @managed_by_hands && @has_hold_marker_anchor
  end

  private def apply_holder_transform : Void
    holder = @orb_holder
    return unless holder && !holder.pointer.null? && holder.alive?

    if @has_hold_marker_anchor
      if holder.get_anchor(0_i64) != 0.0_f64 || holder.get_anchor(1_i64) != 0.0_f64 ||
         holder.get_anchor(2_i64) != 0.0_f64 || holder.get_anchor(3_i64) != 0.0_f64
        holder.set_anchor(0_i64, 0.0_f64, false, false)
        holder.set_anchor(1_i64, 0.0_f64, false, false)
        holder.set_anchor(2_i64, 0.0_f64, false, false)
        holder.set_anchor(3_i64, 0.0_f64, false, false)
      end
      cur_sz = holder.get_size
      if (cur_sz.x - ORB_HOLDER_WIDTH).abs > 0.01_f32 || (cur_sz.y - ORB_HOLDER_HEIGHT).abs > 0.01_f32
        holder.set_size(Vector2.new(ORB_HOLDER_WIDTH, ORB_HOLDER_HEIGHT))
      end
      holder.set_pivot_offset(Vector2.new(ORB_GRIP_PIVOT_X, ORB_GRIP_PIVOT_Y))
      left = @hold_marker_pos.x - ORB_GRIP_PIVOT_X
      top = @hold_marker_pos.y - ORB_GRIP_PIVOT_Y
      holder.set_position(Vector2.new(left, top))
      holder.set_rotation(@hold_marker_rot.to_f64)
      return
    end

    return unless @has_rest_offsets
    tot_x = @hand_offset.x + @external_windup_offset.x
    tot_y = @hand_offset.y + @external_windup_offset.y
    tot_rot = @hand_rot + @external_windup_rot

    holder.set_offset(0_i64, (@rest_left + tot_x).to_f64)
    holder.set_offset(1_i64, (@rest_top + tot_y).to_f64)
    holder.set_offset(2_i64, (@rest_right + tot_x).to_f64)
    holder.set_offset(3_i64, (@rest_bottom + tot_y).to_f64)
    holder.set_rotation(tot_rot.to_f64)
  end

  private def step_shake_burst(dt : Float32) : Void
    return unless @shake_burst_timer > 0.0_f32
    clamped_dt = Math.min(dt, 0.05_f32)
    @shake_burst_timer = Math.max(0.0_f32, @shake_burst_timer - dt)
    @shake_clock += clamped_dt * 34.0_f32
    osc = Math.sin(@shake_clock).to_f32
    env = (@shake_burst_timer / 0.65_f32).clamp(0.0_f32, 1.0_f32)
    dt_scale = clamped_dt * 60.0_f32
    @liquid_state.apply_shake_impulse!(
      osc * 420.0_f32 * env * dt_scale,
      (osc.abs - 0.5_f32) * 180.0_f32 * env * dt_scale,
      -osc * 3.5_f32 * env * dt_scale,
      @liquid_config
    )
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
      @absorption_density, @inner_glow, @bubble_amount, @voice_glow_override,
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
    @current_voice_glow = resolve_voice_glow_level
    mat.call("set_shader_parameter", "voice_glow", @current_voice_glow)
    mat.call("set_shader_parameter", "use_integrated_phase", false)
    refresh_holder_light_with_voice!
  end

  private def cache_scene_nodes : Void
    if holder = get_node_or_null("OrbHolder").try(&.as_a?(Godot::Control))
      @orb_holder = holder
      if svc = holder.godot_as?(Godot::SubViewportContainer)
        svc.set_stretch(false)
      end
      unless @has_rest_offsets
        @rest_left = holder.get_offset(0_i64).to_f32
        @rest_top = holder.get_offset(1_i64).to_f32
        @rest_right = holder.get_offset(2_i64).to_f32
        @rest_bottom = holder.get_offset(3_i64).to_f32
        holder.set_pivot_offset(Vector2.new(ORB_GRIP_PIVOT_X, ORB_GRIP_PIVOT_Y))
        @has_rest_offsets = true
      end
    end

    if vp = get_node_or_null("OrbHolder/OrbViewport").try(&.as_a?(Godot::SubViewport))
      @orb_viewport = vp
      target_sz = Vector2i.new(ORB_HOLDER_WIDTH.to_i32, ORB_HOLDER_HEIGHT.to_i32)
      vp.set_size(target_sz) if vp.get_size != target_sz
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
    mat.call("set_shader_parameter", "use_mouth_cutout", false)
    mat.call("set_shader_parameter", "opaque_glass_body", true)
    mat.call("set_shader_parameter", "cavity_center", Alchemy::ORB_CALIBRATED_CAVITY_CENTER)
    mat.call("set_shader_parameter", "cavity_radius", Alchemy::ORB_CALIBRATED_CAVITY_RADIUS)
    mat.call("set_shader_parameter", "cavity_half_width", Alchemy::ORB_CALIBRATED_CAVITY_HALF_WIDTH)
    if mt = (Alchemy.load_texture_safe("res://textures/potion_orb/liquid_mask.png") || Alchemy.load_texture_safe("res://textures/potion_orb/orb_mask.png"))
      mat.call("set_shader_parameter", "liquid_mask_tex", mt)
    end
    @last_bound_eyes_path = ""
    sync_eyes_shader_parameters!
    mat.call("set_shader_parameter", "auto_slosh", 0.0_f32) unless Godot.editor_hint?
  end

  private def step_expression_fsm!(dt : Float32) : Void
    d_expr = Alchemy.active_potion_orb_dialog_expression(nil)
    shaking_hard = @is_holding_shake && @agitation > 0.72_f32
    @expression_fsm.step!(
      dt: dt,
      dialog_expression: d_expr,
      airborne_thrown: false,
      throw_charge_ratio: @external_throw_charge_ratio,
      violently_shaking: shaking_hard,
      voice_glow: @current_voice_glow,
      slosh_tilt: @wobble_tilt
    )
    sync_eyes_shader_parameters!
  end

  private def sync_eyes_shader_parameters! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    mat = @shader_mat
    return unless mat && !mat.pointer.null? && mat.alive?
    path = @expression_fsm.current_frame_path
    if path != @last_bound_eyes_path
      if etex = Alchemy.potion_orb_eye_texture(path)
        mat.call("set_shader_parameter", "eyes_tex", etex)
        @last_bound_eyes_path = path
      end
    end
    mat.call("set_shader_parameter", "eyes_uv_offset", @expression_fsm.eye_uv_offset)
  end

  private def find_succ_player : SUCC?
    curr : Godot::Node? = get_parent
    while curr && !curr.pointer.null? && curr.alive?
      if p = curr.godot_as?(SUCC)
        return p
      end
      curr = curr.get_parent
    end
    return nil if @pointer.null? || !is_inside_tree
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

  private def step_standalone_world_lighting(dt : Float32) : Void
    return if @pointer.null? || !alive? || !is_inside_tree
    target = Alchemy::WorldLightSampler.sample_for_context(self, find_succ_player, force_rescan: dt <= 0.0001_f32)
    next_col = if !@has_light_sample || dt <= 0.0001_f32
                 target
               else
                 k = (1.0_f32 - Math.exp(-18.0_f32 * Math.min(dt, 0.10_f32))).to_f32.clamp(0.0_f32, 1.0_f32)
                 Color.new(
                   @current_light_modulate.r.to_f32 + (target.r.to_f32 - @current_light_modulate.r.to_f32) * k,
                   @current_light_modulate.g.to_f32 + (target.g.to_f32 - @current_light_modulate.g.to_f32) * k,
                   @current_light_modulate.b.to_f32 + (target.b.to_f32 - @current_light_modulate.b.to_f32) * k,
                   1.0_f32
                 )
               end
    apply_external_light_modulate!(next_col)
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

    eff_tilt = @has_hold_marker_anchor ? @hold_marker_rot : (@hand_rot + @external_windup_rot)
    mat.call("set_shader_parameter", "container_tilt", eff_tilt)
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
    @current_voice_glow = resolve_voice_glow_level
    mat.call("set_shader_parameter", "voice_glow", @current_voice_glow)
    mat.call("set_shader_parameter", "auto_slosh", 0.0_f32)
    mat.call("set_shader_parameter", "use_integrated_phase", true)
    mat.call("set_shader_parameter", "integrated_phase", Vector3.new(snap.bubble_phase, snap.wave_phase, snap.swirl_phase))
    sync_eyes_shader_parameters!
    refresh_holder_light_with_voice!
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

  # Returns `true` whenever the orb currently holds liquid, a brewed potion/byproduct,
  # or unmixed ingredients (`false` when empty so shaking an empty glass orb stays silent).
  def has_liquid_for_shake_sfx? : Bool
    Math.max(@fill_amount, @liquid_state.target_fill) > 0.015_f32 ||
      !@pending_ingredients.empty? ||
      !(@current_substance_id.nil? || @current_substance_id.not_nil!.empty?)
  end

  def stop_shake_sfx_immediately! : Void
    @shake_sfx_gain = 0.0_f32
    @shake_sfx_effective_db = -60.0_f32
    @shake_sfx_playing = false
    @shake_sfx_actively_shaking = false
    @shake_motion_hold = 0.0_f32
    @shake_motion_sampled_this_frame = false
    @shake_crossfade_alpha = 1.0_f32
    if (va = @shake_voice_a) && !va.pointer.null? && va.alive? && va.is_playing
      va.stop
    end
    if (vb = @shake_voice_b) && !vb.pointer.null? && vb.alive? && vb.is_playing
      vb.stop
    end
  end

  # Advances the `bottle with liquid shaken` audio envelope (`dt` seconds):
  # - Plays ONLY while the orb has liquid inside it AND is actively being shaken.
  # - Chains randomized non-repeating clips seamlessly across sustained shakes.
  # - Fades down quickly (`@shake_sfx_fade_out_sec ≈ 0.13s`) as soon as shaking stops.
  def step_shake_sfx!(dt : Float32) : Void
    return if dt <= 0.0_f32
    clamped_dt = Math.min(dt, 0.10_f32)

    if @is_holding_shake
      if @shake_motion_sampled_this_frame
        @shake_motion_sampled_this_frame = false
      elsif @shake_motion_hold > 0.0_f32
        @shake_motion_hold = Math.max(0.0_f32, @shake_motion_hold - clamped_dt)
      end
    else
      @shake_motion_hold = 0.0_f32
      @shake_motion_sampled_this_frame = false
    end

    burst_shaking = @shake_burst_timer > 0.01_f32
    if burst_shaking
      burst_env = (@shake_burst_timer / 0.55_f32).clamp(0.45_f32, 1.0_f32)
      @shake_sfx_intensity = Math.max(@shake_sfx_intensity, burst_env)
    end

    motion_active = (@is_holding_shake && @shake_motion_hold > 0.001_f32) || burst_shaking
    want_active = has_liquid_for_shake_sfx? && motion_active
    @shake_sfx_actively_shaking = want_active

    if want_active
      fill_lvl = Math.max(@fill_amount, @liquid_state.target_fill).clamp(0.0_f32, 1.0_f32)
      target_gain = ((0.58_f32 + 0.42_f32 * @shake_sfx_intensity.clamp(0.25_f32, 1.0_f32)) * (0.74_f32 + 0.26_f32 * fill_lvl)).clamp(0.35_f32, 1.0_f32)
      fade_in = Math.max(@shake_sfx_fade_in_sec, 0.008_f32)
      if @shake_sfx_gain < target_gain
        @shake_sfx_gain = Math.min(target_gain, @shake_sfx_gain + clamped_dt / fade_in)
      else
        blend = (1.0_f32 - Math.exp(-10.0_f32 * clamped_dt)).to_f32.clamp(0.0_f32, 1.0_f32)
        @shake_sfx_gain = @shake_sfx_gain + (target_gain - @shake_sfx_gain) * blend
      end

      if !@shake_sfx_playing
        start_next_shake_clip!(crossfade: false)
      else
        @shake_primary_elapsed += clamped_dt
        if @shake_crossfade_alpha < 1.0_f32
          @shake_crossfade_alpha = Math.min(1.0_f32, @shake_crossfade_alpha + clamped_dt / SHAKE_SFX_CROSSFADE_SEC)
          if @shake_crossfade_alpha >= 0.999_f32
            stop_secondary_shake_voice!
          end
        end
        remaining = @shake_primary_duration - @shake_primary_elapsed
        if remaining <= SHAKE_SFX_CROSSFADE_SEC || (!live_primary_shake_voice_playing? && @shake_primary_elapsed >= 0.12_f32)
          start_next_shake_clip!(crossfade: true)
        end
      end

      sync_shake_voice_volumes!
    else
      @shake_sfx_intensity = Math.max(0.0_f32, @shake_sfx_intensity - clamped_dt * 4.5_f32)
      if @shake_sfx_gain > 0.0_f32 || @shake_sfx_playing
        fade_out = Math.max(@shake_sfx_fade_out_sec, 0.02_f32)
        @shake_sfx_gain = Math.max(0.0_f32, @shake_sfx_gain - clamped_dt / fade_out)
        if @shake_sfx_playing
          @shake_primary_elapsed += clamped_dt
          if @shake_crossfade_alpha < 1.0_f32
            @shake_crossfade_alpha = Math.min(1.0_f32, @shake_crossfade_alpha + clamped_dt / SHAKE_SFX_CROSSFADE_SEC)
          end
        end

        if @shake_sfx_gain <= 0.004_f32
          stop_shake_sfx_immediately!
        else
          sync_shake_voice_volumes!
        end
      end
    end
  end

  private def step_post_shake_dizzy!(dt : Float32) : Void
    return if dt <= 0.0_f32
    if !@post_shake_dizzy_armed
      @post_shake_quiet_timer = 0.0_f32
      return
    end
    if !has_liquid_for_shake_sfx?
      @post_shake_dizzy_armed = false
      @post_shake_quiet_timer = 0.0_f32
      return
    end

    if @shake_sfx_actively_shaking
      @post_shake_quiet_timer = 0.0_f32
    else
      @post_shake_quiet_timer += Math.min(dt, 0.10_f32)
      if @post_shake_quiet_timer >= POST_SHAKE_DIZZY_QUIET_PAUSE_S
        emit_post_shake_dizzy!
      end
    end
  end

  private def emit_post_shake_dizzy! : Void
    @post_shake_dizzy_armed = false
    @post_shake_quiet_timer = 0.0_f32
    @shake_distance_this_clutch = 0.0_f32
    return unless has_liquid_for_shake_sfx?
    if played = Dialog::PotionOrbVoices.trigger_dizzy!(context: self)
      @last_dialog_line_id = played.effective_id
    end
  end

  private def ensure_shake_audio_voices! : Bool
    return false if @pointer.null? || !alive? || !Godot::Bridge.init_done? || Godot.editor_hint?
    GameSettings.ensure_audio_buses!

    if (va = @shake_voice_a).nil? || va.not_nil!.pointer.null? || !va.not_nil!.alive?
      pa = Godot.create(Godot::AudioStreamPlayer)
      pa.set_name("OrbShakeVoiceA")
      pa.set_bus(GameSettings::SFX_BUS)
      add_child(pa)
      @shake_voice_a = pa
    end

    if (vb = @shake_voice_b).nil? || vb.not_nil!.pointer.null? || !vb.not_nil!.alive?
      pb = Godot.create(Godot::AudioStreamPlayer)
      pb.set_name("OrbShakeVoiceB")
      pb.set_bus(GameSettings::SFX_BUS)
      add_child(pb)
      @shake_voice_b = pb
    end

    true
  end

  private def primary_shake_voice : Godot::AudioStreamPlayer?
    @shake_primary_is_a ? @shake_voice_a : @shake_voice_b
  end

  private def secondary_shake_voice : Godot::AudioStreamPlayer?
    @shake_primary_is_a ? @shake_voice_b : @shake_voice_a
  end

  private def stop_secondary_shake_voice! : Void
    if (sec = secondary_shake_voice) && !sec.pointer.null? && sec.alive? && sec.is_playing
      sec.stop
    end
  end

  private def live_primary_shake_voice_playing? : Bool
    return true if @pointer.null? || !alive? || !Godot::Bridge.init_done? || Godot.editor_hint?
    drv = (Godot::AudioServer.get_driver_name rescue "").strip.downcase
    return true if drv.empty? || drv == "dummy"
    if (pri = primary_shake_voice) && !pri.pointer.null? && pri.alive?
      return pri.is_playing
    end
    true
  end

  private def start_next_shake_clip!(crossfade : Bool) : Void
    paths = Audio.sfx_paths_for(Audio::SfxBank::LiquidShaken)
    return if paths.empty?

    idx = Audio.pick_non_repeating_index(paths.size, @shake_last_clip_index)
    return if idx < 0
    @shake_last_clip_index = idx
    chosen_path = paths[idx]

    if crossfade && @shake_sfx_playing
      @shake_primary_is_a = !@shake_primary_is_a
      @shake_crossfade_alpha = 0.0_f32
    else
      @shake_crossfade_alpha = 1.0_f32
    end

    @current_shake_sfx_path = chosen_path
    @shake_primary_elapsed = 0.0_f32
    @shake_primary_duration = FALLBACK_SHAKE_CLIP_LEN
    @shake_sfx_playing = true
    @shake_sfx_clip_changes += 1

    visc_pitch = (1.04_f32 - @viscosity.clamp(0.0_f32, 1.0_f32) * 0.11_f32) + ((rand.to_f32 - 0.5_f32) * 0.06_f32)
    pitch = visc_pitch.clamp(0.86_f32, 1.12_f32)

    if ensure_shake_audio_voices!
      if (stream = Audio.load_sfx_stream(chosen_path)) && (pri = primary_shake_voice) && !pri.pointer.null? && pri.alive?
        len = (stream.get_length.to_f32 rescue 0.0_f32)
        if len.finite? && len > 0.25_f32
          @shake_primary_duration = len
        end
        # Slight random seek offset on fresh starts when clip is long so rapid short shakes don't replay identical 0.0s attacks
        start_offset = (!crossfade && @shake_primary_duration > 1.8_f32) ? (rand.to_f32 * 0.22_f32) : 0.0_f32
        @shake_primary_elapsed = start_offset

        pri.stop if pri.is_playing
        pri.set_bus(GameSettings::SFX_BUS)
        pri.set_stream(stream)
        pri.set_pitch_scale(pitch.to_f64)
        pri.set_volume_db(gain_to_shake_db(@shake_sfx_gain * Math.sqrt(@shake_crossfade_alpha).to_f32).to_f64)
        pri.play(start_offset.to_f64) if pri.is_inside_tree
      end
    end
  end

  private def gain_to_shake_db(linear_gain : Float32) : Float32
    g = linear_gain.clamp(0.0_f32, 1.25_f32)
    return -60.0_f32 if g <= 0.001_f32
    offset_db = (20.0_f64 * Math.log10(g.to_f64)).to_f32
    (@shake_sfx_volume_db + offset_db).clamp(-60.0_f32, 6.0_f32)
  end

  private def sync_shake_voice_volumes! : Void
    @shake_sfx_effective_db = gain_to_shake_db(@shake_sfx_gain)
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done? || Godot.editor_hint?

    alpha = @shake_crossfade_alpha.clamp(0.0_f32, 1.0_f32)
    # Equal-power crossfade weights so chaining clips holds constant perceived loudness
    pri_weight = Math.sqrt(alpha).to_f32
    sec_weight = Math.sqrt(Math.max(0.0_f32, 1.0_f32 - alpha)).to_f32

    if (pri = primary_shake_voice) && !pri.pointer.null? && pri.alive? && pri.is_playing
      pri.set_volume_db(gain_to_shake_db(@shake_sfx_gain * pri_weight).to_f64)
    end
    if (sec = secondary_shake_voice) && !sec.pointer.null? && sec.alive? && sec.is_playing
      if sec_weight <= 0.005_f32
        sec.stop
      else
        sec.set_volume_db(gain_to_shake_db(@shake_sfx_gain * sec_weight).to_f64)
      end
    end
  end
end
