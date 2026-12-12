# ==============================================================================
# Potion Orb Eye Expressions & Animated Layer FSM (`PotionOrbExpressionFSM`)
# ==============================================================================
# Drives the animated `719x695` eye expression overlay (`res://textures/potion_orb/`)
# across both the held 2D HUD `PotionOrb` and 3D `WorldPotionOrb`:
# - `Dialog::OrbExpression::Neutral`: `potion_orb_eyes_open` / `blink2` 2-frame
#   sketch boil + periodic natural 5-frame eyelid blinks (`blink3->4->5->4->3`).
# - `Dialog::OrbExpression::Angry`: `potion_orb_angry1..2` furrowed brows +
#   pulsing red anger vein (`💢`) whenever scolding/mad.
# - `Dialog::OrbExpression::Startled`: `potion_orb_startled1..2` wide round eyes
#   + trembling pinprick pupils when thrown into the air, held at high throw
#   windup (`oh_god_please_dont_throw_me`), or shocked by banned ingredients.
# - `Dialog::OrbExpression::Closed`: `potion_orb_closed1..2` tight `>_<` wince +
#   sweat drop on collision pain (`oof`/`ouch`/`owwie`), spitting up (`vomit`),
#   revolting tastes (`tastes_like_ass`/`diapers`/`spiders`), or violent shaking.

module Alchemy
  ORB_NATIVE_TEX_WIDTH      = 719_i32
  ORB_NATIVE_TEX_HEIGHT     = 695_i32
  ORB_VIEWPORT_SPRITE_SCALE = 0.324_f32

  ORB_CALIBRATED_CAVITY_CENTER     = Godot::Vector2.new(0.494_f32, 0.488_f32)
  ORB_CALIBRATED_CAVITY_RADIUS     = 0.445_f32
  ORB_CALIBRATED_CAVITY_HALF_WIDTH = 0.444_f32

  ORB_EYES_OPEN_PATHS = StaticArray[
    "res://textures/potion_orb/potion_orb_eyes_open.png",
    "res://textures/potion_orb/potion_orb_blink2.png",
  ]

  ORB_EYES_BLINK_PATHS = StaticArray[
    "res://textures/potion_orb/potion_orb_blink1.png",
    "res://textures/potion_orb/potion_orb_blink2.png",
    "res://textures/potion_orb/potion_orb_blink3.png",
    "res://textures/potion_orb/potion_orb_blink4.png",
    "res://textures/potion_orb/potion_orb_blink5.png",
  ]

  ORB_EYES_ANGRY_PATHS = StaticArray[
    "res://textures/potion_orb/potion_orb_angry1.png",
    "res://textures/potion_orb/potion_orb_angry2.png",
  ]

  ORB_EYES_STARTLED_PATHS = StaticArray[
    "res://textures/potion_orb/potion_orb_startled1.png",
    "res://textures/potion_orb/potion_orb_startled2.png",
  ]

  ORB_EYES_CLOSED_PATHS = StaticArray[
    "res://textures/potion_orb/potion_orb_closed1.png",
    "res://textures/potion_orb/potion_orb_closed2.png",
  ]

  ALL_POTION_ORB_EYE_PATHS = [
    "res://textures/potion_orb/potion_orb_eyes_open.png",
    "res://textures/potion_orb/potion_orb_blink1.png",
    "res://textures/potion_orb/potion_orb_blink2.png",
    "res://textures/potion_orb/potion_orb_blink3.png",
    "res://textures/potion_orb/potion_orb_blink4.png",
    "res://textures/potion_orb/potion_orb_blink5.png",
    "res://textures/potion_orb/potion_orb_angry1.png",
    "res://textures/potion_orb/potion_orb_angry2.png",
    "res://textures/potion_orb/potion_orb_startled1.png",
    "res://textures/potion_orb/potion_orb_startled2.png",
    "res://textures/potion_orb/potion_orb_closed1.png",
    "res://textures/potion_orb/potion_orb_closed2.png",
  ]

  def self.potion_orb_eye_texture(res_path : String) : Godot::Texture2D?
    load_texture_safe(res_path)
  end

  # Resolves the currently spoken `Dialog::OrbExpression` for the Potion Orb from
  # `DialogHandler.instance`, honoring 2D vs 3D `WorldPotionOrb` speaker routing.
  def self.active_potion_orb_dialog_expression(world_orb : Godot::Node3D? = nil) : Dialog::OrbExpression?
    return nil unless h = DialogHandler.instance
    slot = h.slot_for(Dialog::Character::PotionOrb)
    return nil unless slot.actively_speaking?
    return nil unless line = slot.active_line

    if worb = world_orb
      if !worb.pointer.null?
        if src = (h.character_source_3d(Dialog::Character::PotionOrb) || h.character_speaker_3d(Dialog::Character::PotionOrb))
          return nil if !src.pointer.null? && src.pointer != worb.pointer
        end
      end
    else
      # Held HUD PotionOrb ignores lines spoken spatially by a separate 3D WorldPotionOrb
      return nil if h.character_is_spatial_3d?(Dialog::Character::PotionOrb)
    end

    line.orb_expression
  end

  struct PotionOrbExpressionFSM
    # Indices into `ORB_EYES_BLINK_PATHS` (`2` = blink3, `3` = blink4, `4` = blink5)
    BLINK_SEQUENCE          = StaticArray[2, 3, 4, 4, 3, 2]
    BLINK_STEP_SEC          = 0.042_f32
    MIN_BLINK_INTERVAL      = 2.40_f32
    MAX_BLINK_INTERVAL      = 5.10_f32
    DIALOG_LINGER_SEC       = 0.32_f32
    THROW_WINDUP_STARTLE_AT = 0.55_f32
    MAX_UV_OFFSET           = 0.012_f32

    getter current_expression : Dialog::OrbExpression = Dialog::OrbExpression::Neutral
    getter current_frame_path : String = ORB_EYES_OPEN_PATHS[0]
    getter boil_frame_index : Int32 = 0
    getter blink_frame_index : Int32 = 0
    getter eye_uv_offset : Godot::Vector2 = Godot::Vector2.zero
    getter blink_count : Int32 = 0
    getter state_transition_count : Int32 = 0
    getter? blinking : Bool = false

    @override_expression : Dialog::OrbExpression = Dialog::OrbExpression::Neutral
    @override_timer : Float32 = 0.0_f32
    @dialog_linger_expression : Dialog::OrbExpression = Dialog::OrbExpression::Neutral
    @dialog_linger_timer : Float32 = 0.0_f32

    @boil_timer : Float32 = 0.0_f32
    @next_blink_timer : Float32 = 1.95_f32
    @blink_step_idx : Int32 = 0
    @blink_step_timer : Float32 = 0.0_f32
    @queued_double_blink : Bool = false
    @motion_phase : Float32 = 0.0_f32

    def override_timer : Float32
      @override_timer
    end

    def override_expression : Dialog::OrbExpression
      @override_expression
    end

    # Immediately switches to `expr` for at least `hold_sec` seconds (e.g. `Startled`
    # on throw launch or `Closed` wince on impact / explosion / spit-up).
    def trigger_timed_override!(expr : Dialog::OrbExpression, hold_sec : Float32 = 0.55_f32) : Void
      @override_expression = expr
      @override_timer = Math.max(@override_timer, Math.max(hold_sec, 0.05_f32))
      transition_to!(expr)
      sync_frame_path!
    end

    def clear_override! : Void
      @override_timer = 0.0_f32
      @dialog_linger_timer = 0.0_f32
    end

    def restore_state!(expr : Dialog::OrbExpression, hold_sec : Float32 = 0.0_f32) : Void
      @current_expression = expr
      if hold_sec > 0.001_f32
        @override_expression = expr
        @override_timer = hold_sec
      else
        @override_timer = 0.0_f32
      end
      @blinking = false if expr != Dialog::OrbExpression::Neutral
      sync_frame_path!
    end

    def trigger_blink!(double_blink : Bool = false) : Void
      return unless @current_expression == Dialog::OrbExpression::Neutral
      @blinking = true
      @blink_step_idx = 0
      @blink_step_timer = 0.0_f32
      @queued_double_blink = double_blink
      @blink_frame_index = BLINK_SEQUENCE[0]
      @blink_count += 1
      sync_frame_path!
    end

    def step!(
      dt : Float32,
      dialog_expression : Dialog::OrbExpression? = nil,
      airborne_thrown : Bool = false,
      throw_charge_ratio : Float32 = 0.0_f32,
      violently_shaking : Bool = false,
      voice_glow : Float32 = 0.0_f32,
      slosh_tilt : Float32 = 0.0_f32,
      rng : Random? = nil,
    ) : Dialog::OrbExpression
      if !dt.finite? || dt <= 0.0_f32
        target_zero = resolve_target_expression(dialog_expression, airborne_thrown, throw_charge_ratio, violently_shaking)
        transition_to!(target_zero)
        sync_frame_path!
        return @current_expression
      end

      clamped = Math.min(dt, 0.10_f32)
      @override_timer = Math.max(0.0_f32, @override_timer - clamped)

      if (d_expr = dialog_expression) && d_expr != Dialog::OrbExpression::Neutral
        @dialog_linger_expression = d_expr
        @dialog_linger_timer = DIALOG_LINGER_SEC
      else
        @dialog_linger_timer = Math.max(0.0_f32, @dialog_linger_timer - clamped)
      end

      target = resolve_target_expression(dialog_expression, airborne_thrown, throw_charge_ratio, violently_shaking)
      transition_to!(target)

      # Advance 2-frame sketchy boil rate matched to emotional energy
      vg = voice_glow.clamp(0.0_f32, 1.5_f32)
      boil_fps = case @current_expression
                 when Dialog::OrbExpression::Startled then 13.5_f32 + vg * 3.0_f32
                 when Dialog::OrbExpression::Angry    then 10.0_f32 + vg * 3.5_f32
                 when Dialog::OrbExpression::Closed   then 11.0_f32 + vg * 2.5_f32
                 else                                      6.2_f32 + vg * 3.0_f32
                 end
      @boil_timer += clamped * boil_fps
      while @boil_timer >= 1.0_f32
        @boil_timer -= 1.0_f32
        @boil_frame_index = (@boil_frame_index + 1) % 2
      end

      # Advance 5-frame natural eyelid blinking when in `Neutral`
      if @current_expression == Dialog::OrbExpression::Neutral
        if @blinking
          @blink_step_timer += clamped
          while @blink_step_timer >= BLINK_STEP_SEC && @blinking
            @blink_step_timer -= BLINK_STEP_SEC
            @blink_step_idx += 1
            if @blink_step_idx < BLINK_SEQUENCE.size
              @blink_frame_index = BLINK_SEQUENCE[@blink_step_idx]
            else
              @blinking = false
              if @queued_double_blink
                @queued_double_blink = false
                @next_blink_timer = 0.15_f32
              else
                u = rng ? rng.rand.to_f32 : rand.to_f32
                @next_blink_timer = MIN_BLINK_INTERVAL + u * (MAX_BLINK_INTERVAL - MIN_BLINK_INTERVAL)
              end
            end
          end
        else
          @next_blink_timer -= clamped
          if @next_blink_timer <= 0.0_f32
            u_dbl = rng ? rng.rand.to_f32 : rand.to_f32
            trigger_blink!(double_blink: u_dbl < 0.20_f32)
          end
        end
      else
        @blinking = false
      end

      # Subtle UV gaze & emotional micro-motion (`eyes_uv_offset`)
      @motion_phase = (@motion_phase + clamped * (2.2_f32 + vg * 2.0_f32)) % (Math::PI.to_f32 * 200.0_f32)
      target_uv = case @current_expression
                  when Dialog::OrbExpression::Startled
                    # Rapid frightened pupil tremble
                    Godot::Vector2.new(
                      Math.sin(@motion_phase * 17.0_f32).to_f32 * 0.0042_f32,
                      Math.cos(@motion_phase * 21.0_f32).to_f32 * 0.0038_f32 - 0.003_f32
                    )
                  when Dialog::OrbExpression::Angry
                    Godot::Vector2.new(
                      Math.sin(@motion_phase * 11.0_f32).to_f32 * (0.0018_f32 + vg * 0.0022_f32),
                      0.0025_f32
                    )
                  when Dialog::OrbExpression::Closed
                    Godot::Vector2.new(
                      Math.sin(@motion_phase * 13.0_f32).to_f32 * 0.0025_f32,
                      0.0020_f32
                    )
                  else
                    Godot::Vector2.new(
                      Math.sin(@motion_phase * 0.85_f32).to_f32 * 0.0050_f32 + (slosh_tilt * 0.0055_f32).clamp(-0.005_f32, 0.005_f32),
                      Math.cos(@motion_phase * 0.68_f32).to_f32 * 0.0035_f32
                    )
                  end

      target_uv = Godot::Vector2.new(
        target_uv.x.clamp(-MAX_UV_OFFSET, MAX_UV_OFFSET),
        target_uv.y.clamp(-MAX_UV_OFFSET, MAX_UV_OFFSET)
      )
      blend = (@current_expression == Dialog::OrbExpression::Startled) ? 0.55_f32 : (1.0_f32 - Math.exp(-14.0_f32 * clamped)).to_f32.clamp(0.0_f32, 1.0_f32)
      @eye_uv_offset = Godot::Vector2.new(
        @eye_uv_offset.x + (target_uv.x - @eye_uv_offset.x) * blend,
        @eye_uv_offset.y + (target_uv.y - @eye_uv_offset.y) * blend
      )

      sync_frame_path!
      @current_expression
    end

    private def resolve_target_expression(
      dialog_expression : Dialog::OrbExpression?,
      airborne_thrown : Bool,
      throw_charge_ratio : Float32,
      violently_shaking : Bool,
    ) : Dialog::OrbExpression
      # 1. Acute pain / gagging / wince (`Closed` `>_<`) takes top priority on impact or spit-up
      if dialog_expression == Dialog::OrbExpression::Closed
        return Dialog::OrbExpression::Closed
      end
      if @override_timer > 0.0_f32 && @override_expression == Dialog::OrbExpression::Closed
        return Dialog::OrbExpression::Closed
      end

      # 2. Thrown in the air, high throw-charge windup, or startled speech -> `Startled`!
      if airborne_thrown || throw_charge_ratio >= THROW_WINDUP_STARTLE_AT || dialog_expression == Dialog::OrbExpression::Startled
        return Dialog::OrbExpression::Startled
      end
      if @override_timer > 0.0_f32 && @override_expression == Dialog::OrbExpression::Startled
        return Dialog::OrbExpression::Startled
      end

      # 3. Active spoken line expression (`Angry`, `Neutral`, etc.)
      if d_expr = dialog_expression
        return d_expr
      end

      # 4. Timed impulse override or brief post-dialog expression linger
      if @override_timer > 0.0_f32
        return @override_expression
      end
      if @dialog_linger_timer > 0.0_f32
        return @dialog_linger_expression
      end

      # 5. Vigorous shaking -> `Closed` (`>_<`) dizzy wince
      if violently_shaking
        return Dialog::OrbExpression::Closed
      end

      # 6. Default idle state
      Dialog::OrbExpression::Neutral
    end

    private def transition_to!(next_expr : Dialog::OrbExpression) : Void
      return if @current_expression == next_expr
      prev = @current_expression
      @current_expression = next_expr
      @state_transition_count += 1
      @boil_timer = 0.0_f32
      @boil_frame_index = 0
      if next_expr != Dialog::OrbExpression::Neutral
        @blinking = false
      elsif prev == Dialog::OrbExpression::Startled || prev == Dialog::OrbExpression::Closed
        # Quick recovery blink shortly after settling from a throw or wince
        @next_blink_timer = Math.min(@next_blink_timer, 0.35_f32)
      end
    end

    private def sync_frame_path! : Void
      idx = @boil_frame_index.clamp(0, 1)
      @current_frame_path = case @current_expression
                            when Dialog::OrbExpression::Angry
                              ORB_EYES_ANGRY_PATHS[idx]
                            when Dialog::OrbExpression::Startled
                              ORB_EYES_STARTLED_PATHS[idx]
                            when Dialog::OrbExpression::Closed
                              ORB_EYES_CLOSED_PATHS[idx]
                            else
                              if @blinking
                                ORB_EYES_BLINK_PATHS[@blink_frame_index.clamp(0, ORB_EYES_BLINK_PATHS.size - 1)]
                              else
                                ORB_EYES_OPEN_PATHS[idx]
                              end
                            end
    end
  end
end
