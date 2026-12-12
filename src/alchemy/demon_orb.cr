# ==============================================================================
# Demon Orb — 1-Minute Begging Offering Loop, Zero-G Spire Wander & Held HUD
# ==============================================================================
# - `Alchemy::DemonOrbSnapshot`: Lossless state snapshot persisting the 60-second
#   offering cooldown, begging cadence, shuffled reward bag (`demonseed`,
#   `imps_tail`, `eye_of_beholding`), and persistent `home_center` spire spot
#   across `WorldDemonOrb <-> HeldDemonOrb` pickups and throws.
# - `HeldDemonOrb < Control`: 2D HUD held Demon Orb docked in Left or Right Hand
#   via `PlayerHands`, supporting charge-to-throw, `Q`/`E` jostle, live 2D voice
#   glow, and `Tab`/`R` (or `Q`/`E`) item extraction.
# - `WorldDemonOrb < RigidBody3D`: TrenchBroom `demon_orb` point entity floating
#   without gravity (`gravity_scale = 0.0`) from spot to spot inside the spire
#   within reach of the Wizard, bouncing off walls when thrown and smoothly
#   drifting back to its center spot.

module Alchemy
  DEMON_ORB_TEX_PATH         = "res://textures/demon_orb/demon_orb_body_1.png"
  DEMON_ORB_LEGACY_BASE_PATH = "res://textures/demon_orb/base.png"
  DEMON_ORB_SHADER_PATH      = "res://shaders/demon_orb.gdshader"

  DEMON_ORB_SPRITE_WIDTH  = 490_i32
  DEMON_ORB_SPRITE_HEIGHT = 468_i32

  DEMON_ORB_BODY_FRAME_PATHS = [
    "res://textures/demon_orb/demon_orb_body_1.png",
    "res://textures/demon_orb/demon_orb_body_2.png",
    "res://textures/demon_orb/demon_orb_body_3.png",
  ]

  DEMON_ORB_EYES_FRAME_PATHS = [
    "res://textures/demon_orb/demon_orb_eyes_1.png",
    "res://textures/demon_orb/demon_orb_eyes_2.png",
    "res://textures/demon_orb/demon_orb_eyes_3.png",
    "res://textures/demon_orb/demon_orb_eyes_4.png",
    "res://textures/demon_orb/demon_orb_eyes_5.png",
  ]

  def self.demon_orb_body_texture(frame_idx : Int32) : Godot::Texture2D?
    n = DEMON_ORB_BODY_FRAME_PATHS.size
    return nil if n == 0
    path = DEMON_ORB_BODY_FRAME_PATHS[frame_idx.clamp(0, n - 1)]
    load_texture_safe(path)
  end

  def self.demon_orb_eyes_texture(frame_idx : Int32) : Godot::Texture2D?
    n = DEMON_ORB_EYES_FRAME_PATHS.size
    return nil if n == 0
    path = DEMON_ORB_EYES_FRAME_PATHS[frame_idx.clamp(0, n - 1)]
    load_texture_safe(path)
  end

  # Pure-Crystal layered animation state machine for the Demon Orb's 3-frame sketchy
  # body boil (`demon_orb_body_1..3.png`), 2-frame wide-open eye boil (`demon_orb_eyes_1..2.png`),
  # 5-frame natural eyelid blinks (`3 -> 4 -> 5 -> 5 -> 4 -> 3`), and floating gaze parallax.
  struct DemonOrbAnimator
    BODY_FRAME_COUNT     = 3
    OPEN_EYE_FRAME_COUNT = 2
    BLINK_SEQUENCE       = StaticArray[2, 3, 4, 4, 3, 2]
    BLINK_STEP_SEC       = 0.042_f32
    MIN_BLINK_INTERVAL   = 2.35_f32
    MAX_BLINK_INTERVAL   = 4.85_f32
    MAX_EYE_OFFSET_PX    = 8.50_f32

    getter body_frame_index : Int32 = 0
    getter eyes_frame_index : Int32 = 0
    getter eye_offset : Godot::Vector2 = Godot::Vector2.zero
    getter blink_count : Int32 = 0
    getter body_transition_count : Int32 = 0
    getter? blinking : Bool = false

    @body_timer : Float32 = 0.0_f32
    @open_eyes_boil_timer : Float32 = 0.0_f32
    @open_eyes_boil_idx : Int32 = 0
    @next_blink_timer : Float32 = 1.80_f32
    @blink_step_idx : Int32 = 0
    @blink_step_timer : Float32 = 0.0_f32
    @queued_second_blink : Bool = false
    @gaze_phase : Float32 = 0.0_f32

    def trigger_blink!(double_blink : Bool = false) : Void
      @blinking = true
      @blink_step_idx = 0
      @blink_step_timer = 0.0_f32
      @queued_second_blink = double_blink
      @eyes_frame_index = BLINK_SEQUENCE[0]
      @blink_count += 1
    end

    def step!(
      dt : Float32,
      ready_to_claim : Bool = false,
      voice_glow : Float32 = 0.0_f32,
      motion_hint : Godot::Vector2 = Godot::Vector2.zero,
      rng : Random? = nil,
    ) : Void
      return unless dt.finite? && dt > 0.0_f32
      clamped = Math.min(dt, 0.10_f32)

      energy = Math.max(ready_to_claim ? 0.65_f32 : 0.0_f32, voice_glow.clamp(0.0_f32, 1.25_f32))

      # 1. 3-frame hand-drawn pentagram-thorn & shard boil (`8.5 FPS` idle -> `~15 FPS` begging/speaking)
      body_fps = 8.5_f32 + energy * 5.2_f32
      @body_timer += clamped * body_fps
      while @body_timer >= 1.0_f32
        @body_timer -= 1.0_f32
        @body_frame_index = (@body_frame_index + 1) % BODY_FRAME_COUNT
        @body_transition_count += 1
      end

      # 2. 2-frame open eye line-boil (`eyes_1 <-> eyes_2`) + organic blinking (`eyes_3 -> 4 -> 5 -> 4 -> 3`)
      @open_eyes_boil_timer += clamped * (7.0_f32 + energy * 4.0_f32)
      while @open_eyes_boil_timer >= 1.0_f32
        @open_eyes_boil_timer -= 1.0_f32
        @open_eyes_boil_idx = (@open_eyes_boil_idx + 1) % OPEN_EYE_FRAME_COUNT
      end

      if @blinking
        @blink_step_timer += clamped
        while @blink_step_timer >= BLINK_STEP_SEC && @blinking
          @blink_step_timer -= BLINK_STEP_SEC
          @blink_step_idx += 1
          if @blink_step_idx < BLINK_SEQUENCE.size
            @eyes_frame_index = BLINK_SEQUENCE[@blink_step_idx]
          else
            @blinking = false
            @eyes_frame_index = @open_eyes_boil_idx
            if @queued_second_blink
              @queued_second_blink = false
              @next_blink_timer = 0.16_f32
            else
              u = rng ? rng.rand.to_f32 : rand.to_f32
              @next_blink_timer = MIN_BLINK_INTERVAL + u * (MAX_BLINK_INTERVAL - MIN_BLINK_INTERVAL)
            end
          end
        end
      else
        @eyes_frame_index = @open_eyes_boil_idx
        @next_blink_timer -= clamped
        if @next_blink_timer <= 0.0_f32
          u_dbl = rng ? rng.rand.to_f32 : rand.to_f32
          trigger_blink!(double_blink: u_dbl < 0.22_f32)
        end
      end

      # 3. Subtle floating eye parallax inside the dark void sphere (`490x468` space)
      @gaze_phase = (@gaze_phase + clamped * (1.75_f32 + energy * 1.35_f32)) % (Math::PI.to_f32 * 200.0_f32)
      drift_x = Math.sin(@gaze_phase).to_f32 * 3.1_f32 + Math.cos(@gaze_phase * 2.13_f32).to_f32 * (1.2_f32 * energy)
      drift_y = Math.cos(@gaze_phase * 0.83_f32).to_f32 * 2.3_f32 + Math.sin(@gaze_phase * 3.10_f32).to_f32 * (1.0_f32 * voice_glow.clamp(0.0_f32, 1.0_f32))
      target_off = Godot::Vector2.new(drift_x + motion_hint.x, drift_y + motion_hint.y)
      len = target_off.length
      if len > MAX_EYE_OFFSET_PX && len > 1e-4_f32
        target_off = target_off * (MAX_EYE_OFFSET_PX / len)
      end
      k = (1.0_f32 - Math.exp(-14.0_f32 * clamped)).to_f32.clamp(0.0_f32, 1.0_f32)
      @eye_offset = Godot::Vector2.new(
        @eye_offset.x + (target_off.x - @eye_offset.x) * k,
        @eye_offset.y + (target_off.y - @eye_offset.y) * k
      )
    end
  end

  DEFAULT_DEMON_COOLDOWN_SEC    = 60.0_f32
  DEFAULT_DEMON_BEG_REPEAT_SEC  = 16.0_f32
  DEFAULT_SPIRE_MAX_RADIUS      =  5.10_f32
  DEFAULT_DEMON_WANDER_RADIUS   =  4.60_f32
  DEFAULT_PEDESTAL_AVOID_RADIUS =  1.10_f32
  DEFAULT_DEMON_MIN_HEIGHT      =  1.05_f32
  DEFAULT_DEMON_MAX_HEIGHT      =  1.95_f32

  enum DemonOrbReward : Int32
    Demonseed      = 0
    ImpsTail       = 1
    EyeOfBeholding = 2

    def item_id : String
      case self
      when Demonseed      then "demonseed"
      when ImpsTail       then "imps_tail"
      when EyeOfBeholding then "eye_of_beholding"
      else                     "imps_tail"
      end
    end

    def seed? : Bool
      self == Demonseed
    end

    def self.from_index(idx : Int32) : DemonOrbReward
      case idx % 3
      when 0 then Demonseed
      when 1 then ImpsTail
      else        EyeOfBeholding
      end
    end

    def self.from_item_id?(raw_id : String) : DemonOrbReward?
      case Alchemy.normalize_ingredient_id(raw_id)
      when "demonseed"        then Demonseed
      when "imps_tail"        then ImpsTail
      when "eye_of_beholding" then EyeOfBeholding
      else                         nil
      end
    end
  end

  # Clamps any 3D point into the reachable interior volume of the Wizard's Spire:
  # - `y` clamped to `[min_height .. max_height]` (always within standing Wizard arm reach
  #   and well below the `y >= 2.5m` open spire window arches).
  # - Horizontal distance from `spire_center` clamped to `<= spire_max_radius` (inside the
  #   `7.5m` octagonal walls and `5.6..7.1m` perimeter shelves), optionally nudged outside
  #   `pedestal_avoid_radius` so waypoints do not park inside the central Potion Orb beam.
  def self.clamp_point_to_spire_reach(
    pt : Godot::Vector3,
    spire_center : Godot::Vector2 = Godot::Vector2.zero,
    spire_max_radius : Float32 = DEFAULT_SPIRE_MAX_RADIUS,
    min_height : Float32 = DEFAULT_DEMON_MIN_HEIGHT,
    max_height : Float32 = DEFAULT_DEMON_MAX_HEIGHT,
    avoid_pedestal_radius : Float32 = 0.0_f32,
  ) : Godot::Vector3
    lo_y = Math.min(min_height, max_height).clamp(0.45_f32, 4.0_f32)
    hi_y = Math.max(min_height, max_height).clamp(lo_y + 0.10_f32, 4.5_f32)
    clamped_y = pt.y.clamp(lo_y, hi_y)

    max_r = Math.max(spire_max_radius, 0.75_f32)
    dx = pt.x - spire_center.x
    dz = pt.z - spire_center.y
    dist = Math.sqrt(dx * dx + dz * dz).to_f32

    if dist > max_r && dist > 1e-5_f32
      scale = max_r / dist
      dx *= scale
      dz *= scale
      dist = max_r
    end

    min_r = Math.min(avoid_pedestal_radius, max_r * 0.75_f32)
    if min_r > 0.01_f32 && dist < min_r
      if dist > 1e-4_f32
        scale = min_r / dist
        dx *= scale
        dz *= scale
      else
        dx = min_r
        dz = 0.0_f32
      end
    end

    Godot::Vector3.new(spire_center.x + dx, clamped_y, spire_center.y + dz)
  end

  struct DemonOrbSnapshot
    property cooldown_duration_sec : Float32
    property cooldown_remaining : Float32
    property beg_repeat_interval_sec : Float32
    property beg_repeat_timer : Float32
    property ready_to_claim : Bool
    property home_center : Godot::Vector3
    property has_home_center : Bool
    property spire_center : Godot::Vector2
    property spire_max_radius : Float32
    property wander_radius : Float32
    property pedestal_avoid_radius : Float32
    property min_hover_height : Float32
    property max_hover_height : Float32
    property last_beg_index : Int32
    property last_reward_index : Int32
    property reward_bag : ::Array(Int32)

    def initialize(
      @cooldown_duration_sec : Float32 = DEFAULT_DEMON_COOLDOWN_SEC,
      @cooldown_remaining : Float32 = DEFAULT_DEMON_COOLDOWN_SEC,
      @beg_repeat_interval_sec : Float32 = DEFAULT_DEMON_BEG_REPEAT_SEC,
      @beg_repeat_timer : Float32 = 0.0_f32,
      @ready_to_claim : Bool = false,
      @home_center : Godot::Vector3 = Godot::Vector3.new(0.0_f32, 1.45_f32, 0.0_f32),
      @has_home_center : Bool = false,
      @spire_center : Godot::Vector2 = Godot::Vector2.zero,
      @spire_max_radius : Float32 = DEFAULT_SPIRE_MAX_RADIUS,
      @wander_radius : Float32 = DEFAULT_DEMON_WANDER_RADIUS,
      @pedestal_avoid_radius : Float32 = DEFAULT_PEDESTAL_AVOID_RADIUS,
      @min_hover_height : Float32 = DEFAULT_DEMON_MIN_HEIGHT,
      @max_hover_height : Float32 = DEFAULT_DEMON_MAX_HEIGHT,
      @last_beg_index : Int32 = -1,
      @last_reward_index : Int32 = -1,
      @reward_bag : ::Array(Int32) = [] of Int32,
    )
    end

    # Advances the 1-minute offering cooldown & periodic begging timer by `dt`.
    # Returns `:beg_now` whenever the Demon Orb should speak a begging plea.
    def step_timer!(dt : Float32, suppress_begging : Bool = false) : Bool
      return false unless dt.finite? && dt > 0.0_f32

      if !@ready_to_claim
        @cooldown_remaining = Math.max(0.0_f32, @cooldown_remaining - dt)
        if @cooldown_remaining <= 0.0_f32
          if suppress_begging
            # Wait until any active tutorial Conversation finishes before starting to beg
            @cooldown_remaining = 1.25_f32
            return false
          end
          @ready_to_claim = true
          @beg_repeat_timer = Math.max(@beg_repeat_interval_sec, 4.0_f32)
          return true
        end
        false
      else
        return false if suppress_begging
        @beg_repeat_timer -= dt
        if @beg_repeat_timer <= 0.0_f32
          @beg_repeat_timer = Math.max(@beg_repeat_interval_sec, 4.0_f32)
          return true
        end
        false
      end
    end

    # Claims 1 item (`Demonseed`, `ImpsTail`, or `EyeOfBeholding`) when `@ready_to_claim`
    # is true and resets the Demon Orb back onto its 60-second cooldown.
    def claim_reward!(
      forced_reward : DemonOrbReward? = nil,
      rng : Random? = nil,
    ) : DemonOrbReward?
      return nil unless @ready_to_claim

      chosen = if fr = forced_reward
                 @last_reward_index = fr.value
                 fr
               else
                 if @reward_bag.empty?
                   bag = [0, 1, 2]
                   if r = rng
                     bag.shuffle!(r)
                   else
                     bag.shuffle!
                   end
                   # Avoid back-to-back duplicate across bag boundary
                   if bag.last == @last_reward_index && bag.size > 1
                     bag[0], bag[bag.size - 1] = bag[bag.size - 1], bag[0]
                   end
                   @reward_bag = bag
                 end
                 idx = @reward_bag.pop
                 @last_reward_index = idx
                 DemonOrbReward.from_index(idx)
               end

      @ready_to_claim = false
      @cooldown_remaining = Math.max(@cooldown_duration_sec, 1.0_f32)
      @beg_repeat_timer = 0.0_f32
      chosen
    end
  end
end

# ==============================================================================
# HeldDemonOrb — 2D HUD Held Demon Orb Controller (`PlayerHands` Left / Right)
# ==============================================================================
@[Tool]
node HeldDemonOrb < Control do
  HOLDER_WIDTH  = 286.0_f32
  HOLDER_HEIGHT = 273.0_f32
  HOLDER_SIZE   = 286.0_f32
  GRIP_PIVOT_X  = 143.0_f32
  GRIP_PIVOT_Y  = 136.5_f32
  GRIP_PIVOT_XY = 143.0_f32

  signal begging_started(line_id : String)
  signal offering_claimed(item_id : String)

  property managed_by_hands : Bool = false
  property external_windup_offset : Vector2 = Vector2.zero
  property external_windup_rot : Float32 = 0.0_f32
  property voice_glow_override : Float32 = -1.0_f32
  property voice_bank_override : DemonOrbVoiceBank? = nil

  getter held_side : Alchemy::HandSide = Alchemy::HandSide::Left
  getter snapshot : Alchemy::DemonOrbSnapshot = Alchemy::DemonOrbSnapshot.new
  getter hand_offset : Vector2 = Vector2.zero
  getter hand_rotation_rad : Float32 = 0.0_f32
  getter current_voice_glow : Float32 = 0.0_f32
  getter last_dialog_line_id : String = ""
  getter current_light_modulate : Color = Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
  getter animator : Alchemy::DemonOrbAnimator = Alchemy::DemonOrbAnimator.new

  @has_light_sample : Bool = false
  @is_jostling : Bool = false
  @pending_mouse_dx : Float32 = 0.0_f32
  @pending_mouse_dy : Float32 = 0.0_f32
  @hand_target : Vector2 = Vector2.zero
  @hand_vel : Vector2 = Vector2.zero
  @hand_rot_vel : Float32 = 0.0_f32
  @has_hold_marker_anchor : Bool = false
  @hold_marker_pos : Vector2 = Vector2.zero
  @hold_marker_rot : Float32 = 0.0_f32
  @pulse_phase : Float32 = 0.0_f32
  @applied_body_frame : Int32 = -1
  @applied_eyes_frame : Int32 = -1

  @holder : Godot::Control? = nil
  @icon_rect : Godot::TextureRect? = nil
  @eyes_rect : Godot::TextureRect? = nil
  @shader_mat : Godot::ShaderMaterial? = nil
  @eyes_shader_mat : Godot::ShaderMaterial? = nil

  def body_frame_index : Int32
    @animator.body_frame_index
  end

  def eyes_frame_index : Int32
    @animator.eyes_frame_index
  end

  def trigger_blink!(double_blink : Bool = false) : Void
    @animator.trigger_blink!(double_blink)
    sync_shader_uniforms!
  end

  def ready_to_claim? : Bool
    @snapshot.ready_to_claim
  end

  def cooldown_remaining : Float32
    @snapshot.cooldown_remaining
  end

  def _ready : Void
    if !@pointer.null? && alive?
      set("layout_mode", 1_i64)
      set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
      set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      set_visible(true)
      build_hud_nodes!
      dock_in_hand!(@held_side)
      set_process(!Godot.editor_hint?)
    end
  end

  def dock_in_hand!(side : Alchemy::HandSide) : Void
    @held_side = side
    if !@pointer.null? && alive?
      build_hud_nodes! if @holder.nil?
      apply_holder_transform!
    end
  end

  def restore_snapshot!(snap : Alchemy::DemonOrbSnapshot) : Void
    @snapshot = snap
    @snapshot.reward_bag = snap.reward_bag.dup
    sync_shader_uniforms!
  end

  def export_snapshot : Alchemy::DemonOrbSnapshot
    out = @snapshot
    out.reward_bag = @snapshot.reward_bag.dup
    out
  end

  def set_jostle_held!(held : Bool) : Void
    @is_jostling = held
    if !held
      @hand_target = Vector2.zero
      @pending_mouse_dx = 0.0_f32
      @pending_mouse_dy = 0.0_f32
    end
  end

  def feed_jostle_mouse_delta!(dx : Float32, dy : Float32) : Void
    return unless @is_jostling && dx.finite? && dy.finite?
    @pending_mouse_dx += dx
    @pending_mouse_dy += dy
  end

  def sync_to_hold_marker!(marker_pos : Vector2, total_rot : Float32) : Void
    @has_hold_marker_anchor = true
    @hold_marker_pos = marker_pos
    @hold_marker_rot = total_rot
    apply_holder_transform!
  end

  def apply_external_light_modulate!(col : Color) : Void
    @current_light_modulate = col
    @has_light_sample = true
    sync_shader_uniforms!
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_held!(delta.to_f32)
  end

  def step_held!(dt : Float32, rng : Random? = nil) : Void
    return unless dt.finite? && dt > 0.0_f32
    clamped_dt = Math.min(dt, 0.10_f32)
    @pulse_phase = (@pulse_phase + clamped_dt * 3.4_f32) % (Math::PI.to_f32 * 200.0_f32)

    step_jostle_spring!(clamped_dt)

    suppress = DialogHandler.instance.try(&.in_conversation?) || false
    if @snapshot.step_timer!(clamped_dt, suppress_begging: suppress)
      emit_begging_plea!(rng)
    end

    @current_voice_glow = resolve_voice_glow
    motion_hint = Vector2.new(
      (-@hand_vel.x * 0.012_f32).clamp(-5.5_f32, 5.5_f32),
      (-@hand_vel.y * 0.012_f32).clamp(-4.5_f32, 4.5_f32)
    )
    @animator.step!(clamped_dt, @snapshot.ready_to_claim, @current_voice_glow, motion_hint, rng)
    sync_shader_uniforms!
  end

  def claim_offering!(
    forced_reward : Alchemy::DemonOrbReward? = nil,
    rng : Random? = nil,
    handler : DialogHandler? = DialogHandler.instance,
  ) : Alchemy::DemonOrbReward?
    reward = @snapshot.claim_reward!(forced_reward: forced_reward, rng: rng)
    return nil unless r = reward

    if played = Dialog::DemonOrbVoices.trigger_reward_granted!(r.item_id, source_3d: nil, handler: handler, bank: @voice_bank_override)
      @last_dialog_line_id = played.effective_id
    end
    # Flinch-blink & recoil kick on the held orb when an item is pulled out of it
    @animator.trigger_blink!
    @hand_vel = Vector2.new(@hand_vel.x, @hand_vel.y + 190.0_f32)
    sync_shader_uniforms!
    if !@pointer.null? && alive?
      emit(offering_claimed, r.item_id)
    end
    r
  end

  private def emit_begging_plea!(rng : Random? = nil) : Void
    played, next_idx = Dialog::DemonOrbVoices.trigger_begging_plea!(
      @snapshot.last_beg_index,
      source_3d: nil,
      handler: DialogHandler.instance,
      bank: @voice_bank_override,
      rng: rng
    )
    if line = played
      @snapshot.last_beg_index = next_idx
      @last_dialog_line_id = line.effective_id
      if !@pointer.null? && alive?
        emit(begging_started, line.effective_id)
      end
    else
      # Another voice was mid-sentence; retry shortly so the begging plea isn't swallowed for 16s
      @snapshot.beg_repeat_timer = 2.0_f32
    end
  end

  private def resolve_voice_glow : Float32
    if @voice_glow_override >= 0.0_f32
      return @voice_glow_override.clamp(0.0_f32, 2.0_f32)
    end
    if h = DialogHandler.instance
      return 0.0_f32 if h.character_is_spatial_3d?(Dialog::Character::DemonOrb)
      return h.demon_orb_voice_level.clamp(0.0_f32, 2.0_f32)
    end
    0.0_f32
  end

  private def step_jostle_spring!(dt : Float32) : Void
    if @is_jostling
      @hand_target = Vector2.new(
        (@hand_target.x + @pending_mouse_dx * 0.75_f32).clamp(-56.0_f32, 56.0_f32),
        (@hand_target.y + @pending_mouse_dy * 0.75_f32).clamp(-40.0_f32, 40.0_f32)
      )
    else
      @hand_target = Vector2.zero
    end
    @pending_mouse_dx = 0.0_f32
    @pending_mouse_dy = 0.0_f32

    k = 190.0_f32
    d = 22.0_f32
    acc = (@hand_target - @hand_offset) * k - @hand_vel * d
    @hand_vel = @hand_vel + acc * dt
    @hand_offset = @hand_offset + @hand_vel * dt
    if !@is_jostling && @hand_offset.length_squared < 0.04_f32 && @hand_vel.length_squared < 0.04_f32
      @hand_offset = Vector2.zero
      @hand_vel = Vector2.zero
    end

    target_rot = (@hand_offset.x / 56.0_f32).clamp(-1.0_f32, 1.0_f32) * 0.26_f32
    rot_acc = (target_rot - @hand_rotation_rad) * 180.0_f32 - @hand_rot_vel * 20.0_f32
    @hand_rot_vel += rot_acc * dt
    @hand_rotation_rad += @hand_rot_vel * dt
  end

  private def build_hud_nodes! : Void
    return if @pointer.null? || !alive? || !@holder.nil?

    holder = Godot.create(Godot::Control)
    holder.set_name("DemonOrbHolder")
    holder.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    holder.set_size(Vector2.new(HOLDER_WIDTH, HOLDER_HEIGHT))
    holder.set_pivot_offset(Vector2.new(GRIP_PIVOT_X, GRIP_PIVOT_Y))
    add_child(holder)
    @holder = holder

    icon = Godot.create(Godot::TextureRect)
    icon.set_name("DemonOrbIcon")
    icon.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    icon.set_position(Vector2.zero)
    icon.set_size(Vector2.new(HOLDER_WIDTH, HOLDER_HEIGHT))
    icon.call("set_expand_mode", 1_i64)
    icon.call("set_stretch_mode", 5_i64)
    if tex = Alchemy.demon_orb_body_texture(@animator.body_frame_index)
      icon.set_texture(tex)
      @applied_body_frame = @animator.body_frame_index
    end

    eyes = Godot.create(Godot::TextureRect)
    eyes.set_name("DemonOrbEyes")
    eyes.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    eyes.set_position(Vector2.zero)
    eyes.set_size(Vector2.new(HOLDER_WIDTH, HOLDER_HEIGHT))
    eyes.call("set_expand_mode", 1_i64)
    eyes.call("set_stretch_mode", 5_i64)
    if etex = Alchemy.demon_orb_eyes_texture(@animator.eyes_frame_index)
      eyes.set_texture(etex)
      @applied_eyes_frame = @animator.eyes_frame_index
    end

    if Godot::ResourceLoader.exists(Alchemy::DEMON_ORB_SHADER_PATH)
      if sh = Godot::ResourceLoader.load(Alchemy::DEMON_ORB_SHADER_PATH).godot_as?(Godot::Shader)
        if !sh.pointer.null? && sh.alive?
          mat = Godot::ShaderMaterial.create
          mat.set_shader(sh)
          mat.call("set_shader_parameter", "is_eyes_layer", false)
          icon.set_material(mat)
          @shader_mat = mat

          emat = Godot::ShaderMaterial.create
          emat.set_shader(sh)
          emat.call("set_shader_parameter", "is_eyes_layer", true)
          eyes.set_material(emat)
          @eyes_shader_mat = emat
        end
      end
    end

    holder.add_child(icon)
    holder.add_child(eyes)
    @icon_rect = icon
    @eyes_rect = eyes
    sync_shader_uniforms!
  end

  private def apply_holder_transform! : Void
    return unless (h = @holder) && !h.pointer.null? && h.alive?
    if @has_hold_marker_anchor
      h.set_position(Vector2.new(@hold_marker_pos.x - GRIP_PIVOT_X, @hold_marker_pos.y - GRIP_PIVOT_Y))
      h.set_rotation(@hold_marker_rot.to_f64)
    else
      vp = Vector2.new(1152.0_f32, 648.0_f32)
      if is_inside_tree && (v = get_viewport)
        vr = v.get_visible_rect
        vp = vr.size if vr.size.x >= 100.0_f32
      end
      rx = @held_side == Alchemy::HandSide::Left ? 60.0_f32 : (vp.x - 60.0_f32 - HOLDER_WIDTH)
      ry = vp.y - 44.0_f32 - HOLDER_HEIGHT
      h.set_position(Vector2.new(rx + @hand_offset.x + @external_windup_offset.x, ry + @hand_offset.y + @external_windup_offset.y))
      h.set_rotation((@hand_rotation_rad + @external_windup_rot).to_f64)
    end
  end

  private def sync_shader_uniforms! : Void
    @current_voice_glow = resolve_voice_glow
    return if @pointer.null? || !alive?
    base_col = @has_light_sample ? @current_light_modulate : Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
    ready_lvl = @snapshot.ready_to_claim ? 1.0_f32 : 0.0_f32

    if (ic = @icon_rect) && !ic.pointer.null? && ic.alive?
      b_idx = @animator.body_frame_index
      if b_idx != @applied_body_frame
        if btex = Alchemy.demon_orb_body_texture(b_idx)
          ic.set_texture(btex)
          @applied_body_frame = b_idx
        end
      end
    end

    if (er = @eyes_rect) && !er.pointer.null? && er.alive?
      e_idx = @animator.eyes_frame_index
      if e_idx != @applied_eyes_frame
        if etex = Alchemy.demon_orb_eyes_texture(e_idx)
          er.set_texture(etex)
          @applied_eyes_frame = e_idx
        end
      end
      hud_scale = HOLDER_WIDTH / Alchemy::DEMON_ORB_SPRITE_WIDTH.to_f32
      er.set_position(@animator.eye_offset * hud_scale)
    end

    if (mat = @shader_mat) && !mat.pointer.null? && mat.alive?
      mat.call("set_shader_parameter", "voice_glow", @current_voice_glow)
      mat.call("set_shader_parameter", "ready_pulse", ready_lvl)
      mat.call("set_shader_parameter", "pulse_phase", @pulse_phase)
      mat.call("set_shader_parameter", "modulate_tint", base_col)
    elsif (ic = @icon_rect) && !ic.pointer.null? && ic.alive?
      ic.set_modulate(base_col)
    end

    if (emat = @eyes_shader_mat) && !emat.pointer.null? && emat.alive?
      emat.call("set_shader_parameter", "voice_glow", @current_voice_glow)
      emat.call("set_shader_parameter", "ready_pulse", ready_lvl)
      emat.call("set_shader_parameter", "pulse_phase", @pulse_phase)
      emat.call("set_shader_parameter", "modulate_tint", base_col)
    elsif (er = @eyes_rect) && !er.pointer.null? && er.alive?
      er.set_modulate(base_col)
    end
  end
end

# ==============================================================================
# WorldDemonOrb — Zero-Gravity Spire-Wandering & Return-to-Center 3D Demon Orb
# ==============================================================================
@[Tool]
node WorldDemonOrb < RigidBody3D do
  ORB_RADIUS          = 0.21_f32
  ORB_BOUNCE          = 0.64_f64
  ORB_FRICTION        = 0.22_f64
  ORB_VIEWPORT_WIDTH  = Alchemy::DEMON_ORB_SPRITE_WIDTH
  ORB_VIEWPORT_HEIGHT = Alchemy::DEMON_ORB_SPRITE_HEIGHT
  ORB_VIEWPORT_SIZE   = Alchemy::DEMON_ORB_SPRITE_WIDTH

  ORB_IMPACT_SFX_COOLDOWN = 0.080_f32
  ORB_MIN_CLINK_SPEED     = 0.50_f32
  ORB_MEDIUM_DING_SPEED   = 2.10_f32
  ORB_HARD_SLAM_SPEED     = 5.80_f32

  signal begging_started(line_id : String)
  signal offering_claimed(item_id : String)

  @[Export(range: 5.0_f32..300.0_f32, step: 1.0_f32)]
  property cooldown_duration_sec : Float32 = Alchemy::DEFAULT_DEMON_COOLDOWN_SEC

  @[Export]
  property start_ready : Bool = false

  @[Export(range: 4.0_f32..60.0_f32, step: 0.5_f32)]
  property beg_repeat_interval_sec : Float32 = Alchemy::DEFAULT_DEMON_BEG_REPEAT_SEC

  @[Export(range: 0.5_f32..7.0_f32, step: 0.1_f32)]
  property wander_radius : Float32 = Alchemy::DEFAULT_DEMON_WANDER_RADIUS

  @[Export(range: 1.0_f32..7.2_f32, step: 0.1_f32)]
  property spire_max_radius : Float32 = Alchemy::DEFAULT_SPIRE_MAX_RADIUS

  @[Export(range: 0.0_f32..3.0_f32, step: 0.05_f32)]
  property pedestal_avoid_radius : Float32 = Alchemy::DEFAULT_PEDESTAL_AVOID_RADIUS

  @[Export(range: 0.50_f32..2.40_f32, step: 0.05_f32)]
  property min_hover_height : Float32 = Alchemy::DEFAULT_DEMON_MIN_HEIGHT

  @[Export(range: 0.80_f32..2.50_f32, step: 0.05_f32)]
  property max_hover_height : Float32 = Alchemy::DEFAULT_DEMON_MAX_HEIGHT

  @[Export(range: 0.20_f32..4.0_f32, step: 0.05_f32)]
  property wander_speed : Float32 = 0.95_f32

  @[Export(range: 0.50_f32..10.0_f32, step: 0.1_f32)]
  property return_homing_speed : Float32 = 3.80_f32

  @[Export]
  property spire_center : Vector2 = Vector2.zero

  @[Export]
  property attach_to : String = ""

  @[Export(range: -1.0_f32..2.0_f32, step: 0.01_f32)]
  property voice_glow_override : Float32 = -1.0_f32

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  property voice_bank_override : DemonOrbVoiceBank? = nil
  getter current_voice_glow : Float32 = 0.0_f32
  getter last_dialog_line_id : String = ""
  getter last_impact_sfx_bank : Audio::SfxBank? = nil
  getter last_impact_sfx_path : String = ""
  getter? was_thrown : Bool = false
  getter? returning_to_center : Bool = false
  getter current_waypoint : Vector3 = Vector3.new(1.5_f32, 1.45_f32, 0.0_f32)
  getter animator : Alchemy::DemonOrbAnimator = Alchemy::DemonOrbAnimator.new

  @snapshot : Alchemy::DemonOrbSnapshot = Alchemy::DemonOrbSnapshot.new
  @has_explicit_snapshot : Bool = false
  @throw_glide_timer : Float32 = 0.0_f32
  @waypoint_pause_timer : Float32 = 0.0_f32
  @waypoint_leg_elapsed : Float32 = 0.0_f32
  @has_waypoint : Bool = false
  @hover_phase : Float32 = 0.0_f32
  @pulse_phase : Float32 = 0.0_f32
  @impact_sfx_cooldown : Float32 = 0.0_f32
  @startup_sfx_grace : Float32 = 0.35_f32
  @prev_physics_vel : Vector3 = Vector3.zero
  @has_prev_physics_vel : Bool = false
  @applied_body_frame : Int32 = -1
  @applied_eyes_frame : Int32 = -1

  # Pure-Crystal kinematic fallback position/velocity for headless unit specs
  @sim_position : Vector3 = Vector3.new(0.0_f32, 1.45_f32, 0.0_f32)
  @sim_velocity : Vector3 = Vector3.zero

  @orb_viewport : Godot::SubViewport? = nil
  @orb_sprite_2d : Godot::Sprite2D? = nil
  @orb_eyes_2d : Godot::Sprite2D? = nil
  @shader_mat : Godot::ShaderMaterial? = nil
  @eyes_shader_mat : Godot::ShaderMaterial? = nil
  @world_sprite_mat : Godot::ShaderMaterial? = nil
  @demon_voice_light : Godot::OmniLight3D? = nil

  def body_frame_index : Int32
    @animator.body_frame_index
  end

  def eyes_frame_index : Int32
    @animator.eyes_frame_index
  end

  def trigger_blink!(double_blink : Bool = false) : Void
    @animator.trigger_blink!(double_blink)
    sync_world_visuals!
  end

  @@active_demon_orbs : ::Array(WorldDemonOrb) = [] of WorldDemonOrb
  @@demon_registry_hooked : Bool = false

  def self.active_demon_orbs : ::Array(WorldDemonOrb)
    @@active_demon_orbs.reject! { |o| o.pointer.null? || !o.alive? || o.is_queued_for_deletion }
    @@active_demon_orbs
  end

  def self.register_demon_orb!(orb : WorldDemonOrb) : Void
    return if orb.pointer.null? || !orb.alive?
    unless @@demon_registry_hooked
      @@demon_registry_hooked = true
      Godot::Bridge.register_shutdown_callback { @@active_demon_orbs.clear }
    end
    unless @@active_demon_orbs.any? { |o| o.pointer == orb.pointer }
      @@active_demon_orbs << orb
    end
  end

  def self.unregister_demon_orb!(orb : WorldDemonOrb) : Void
    ptr = orb.pointer
    @@active_demon_orbs.reject! { |o| o.same?(orb) || (!ptr.null? && o.pointer == ptr) }
  end

  def demon_voice_light : Godot::OmniLight3D?
    @demon_voice_light
  end

  def ready_to_claim? : Bool
    ensure_snapshot_initialized!
    @snapshot.ready_to_claim
  end

  def cooldown_remaining : Float32
    ensure_snapshot_initialized!
    @snapshot.cooldown_remaining
  end

  def home_center : Vector3
    ensure_snapshot_initialized!
    @snapshot.home_center
  end

  def set_home_center!(center : Vector3) : Void
    ensure_snapshot_initialized!
    clamped = Alchemy.clamp_point_to_spire_reach(
      center,
      @spire_center,
      @spire_max_radius,
      @min_hover_height,
      @max_hover_height,
      0.0_f32
    )
    @snapshot.home_center = clamped
    @snapshot.has_home_center = true
    @sim_position = clamped if @pointer.null?
  end

  def current_world_position : Vector3
    if !@pointer.null? && alive?
      is_inside_tree ? global_position : position
    else
      @sim_position
    end
  end

  def set_world_position!(pos : Vector3) : Void
    @sim_position = pos
    if !@pointer.null? && alive?
      if is_inside_tree
        self.global_position = pos
      else
        self.position = pos
      end
    end
  end

  def current_world_velocity : Vector3
    if !@pointer.null? && alive?
      get_linear_velocity
    else
      @sim_velocity
    end
  end

  def set_world_velocity!(vel : Vector3) : Void
    @sim_velocity = vel
    if !@pointer.null? && alive?
      set_linear_velocity(vel)
    end
  end

  def export_snapshot : Alchemy::DemonOrbSnapshot
    ensure_snapshot_initialized!
    out = @snapshot
    out.reward_bag = @snapshot.reward_bag.dup
    out
  end

  def apply_snapshot!(snap : Alchemy::DemonOrbSnapshot) : Void
    @snapshot = snap
    @snapshot.reward_bag = snap.reward_bag.dup
    @has_explicit_snapshot = true
    @cooldown_duration_sec = snap.cooldown_duration_sec
    @beg_repeat_interval_sec = snap.beg_repeat_interval_sec
    @spire_center = snap.spire_center
    @spire_max_radius = snap.spire_max_radius
    @wander_radius = snap.wander_radius
    @pedestal_avoid_radius = snap.pedestal_avoid_radius
    @min_hover_height = snap.min_hover_height
    @max_hover_height = snap.max_hover_height
    sync_world_visuals!
  end

  def seed_launch_velocity!(lin_vel : Vector3, ang_vel : Vector3 = Vector3.zero) : Void
    ensure_snapshot_initialized!
    @sim_velocity = lin_vel
    if !@pointer.null? && alive?
      set_gravity_scale(0.0_f64)
      set_linear_velocity(lin_vel)
      set_angular_velocity(ang_vel)
    end
    @was_thrown = true
    @returning_to_center = true
    @throw_glide_timer = 0.48_f32
    @has_waypoint = false
    @startup_sfx_grace = 0.0_f32
    @prev_physics_vel = lin_vel
    @has_prev_physics_vel = true
  end

  def _enter_tree : Void
    WorldDemonOrb.register_demon_orb!(self)
  end

  def _exit_tree : Void
    WorldDemonOrb.unregister_demon_orb!(self)
  end

  def _ready : Void
    WorldDemonOrb.register_demon_orb!(self)
    ensure_snapshot_initialized!
    capture_initial_home_center_if_needed!
    configure_physics_body!
    rebuild_visuals!
    if !@pointer.null? && alive?
      set_freeze_enabled(Godot.editor_hint?)
      set_gravity_scale(0.0_f64)
      set_process(!Godot.editor_hint?)
      set_physics_process(!Godot.editor_hint?)
    end
  end

  def _func_godot_apply_properties(props : Godot::Dictionary) : Void
    @func_godot_properties = props
    if props.has_key?("cooldown_duration_sec")
      @cooldown_duration_sec = Helpers.parse_float(props["cooldown_duration_sec"], @cooldown_duration_sec).clamp(5.0_f32, 600.0_f32)
    end
    if props.has_key?("start_ready")
      raw_sr = props["start_ready"]
      @start_ready = (raw_sr.as_bool rescue false) || ((raw_sr.as_s rescue "").strip == "1") || ((raw_sr.as_i64 rescue 0_i64) != 0_i64)
    end
    if props.has_key?("beg_repeat_interval_sec")
      @beg_repeat_interval_sec = Helpers.parse_float(props["beg_repeat_interval_sec"], @beg_repeat_interval_sec).clamp(4.0_f32, 120.0_f32)
    end
    if props.has_key?("wander_radius")
      @wander_radius = Helpers.parse_float(props["wander_radius"], @wander_radius).clamp(0.5_f32, 7.0_f32)
    end
    if props.has_key?("spire_max_radius")
      @spire_max_radius = Helpers.parse_float(props["spire_max_radius"], @spire_max_radius).clamp(1.0_f32, 7.2_f32)
    end
    if props.has_key?("min_hover_height")
      @min_hover_height = Helpers.parse_float(props["min_hover_height"], @min_hover_height).clamp(0.50_f32, 2.40_f32)
    end
    if props.has_key?("max_hover_height")
      @max_hover_height = Helpers.parse_float(props["max_hover_height"], @max_hover_height).clamp(0.80_f32, 2.50_f32)
    end
    if props.has_key?("name")
      nm = (props["name"].as_s rescue "").strip
      set_name(nm) if !nm.empty? && alive?
    end
    if props.has_key?("attach_to")
      @attach_to = (props["attach_to"].as_s rescue "").strip
      set_meta("attach_to", @attach_to) if !@attach_to.empty? && alive?
    end
    Helpers.apply_point_entity_angles!(self, props) if alive?
    @has_explicit_snapshot = false
    ensure_snapshot_initialized!(force_rebuild: true)
    rebuild_visuals! if alive?
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    ensure_snapshot_initialized!(force_rebuild: !@has_explicit_snapshot)
    configure_physics_body!
    rebuild_visuals!
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_offering_and_visuals!(delta.to_f32)
  end

  def _physics_process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_zero_g_flight!(delta.to_f32)
  end

  # Advances the 1-minute cooldown, periodic begging pleas, and crimson voice/ready glow.
  def step_offering_and_visuals!(dt : Float32, rng : Random? = nil) : Void
    return unless dt.finite? && dt > 0.0_f32
    ensure_snapshot_initialized!
    clamped_dt = Math.min(dt, 0.10_f32)
    @pulse_phase = (@pulse_phase + clamped_dt * 3.4_f32) % (Math::PI.to_f32 * 200.0_f32)

    suppress = DialogHandler.instance.try(&.in_conversation?) || false
    if @snapshot.step_timer!(clamped_dt, suppress_begging: suppress)
      emit_world_begging_plea!(rng)
    end

    @current_voice_glow = resolve_world_voice_glow
    v3 = current_world_velocity
    motion_hint = Vector2.new(
      (v3.x * 1.45_f32).clamp(-4.5_f32, 4.5_f32),
      (-v3.y * 1.65_f32).clamp(-4.0_f32, 4.0_f32)
    )
    @animator.step!(clamped_dt, @snapshot.ready_to_claim, @current_voice_glow, motion_hint, rng)
    sync_world_visuals!
  end

  # Advances zero-gravity thrown deceleration, return-to-center homing, and random
  # spire-confined floating waypoints within Wizard reach.
  def step_zero_g_flight!(dt : Float32, rng : Random? = nil) : Void
    return unless dt.finite? && dt > 0.0001_f32
    ensure_snapshot_initialized!
    capture_initial_home_center_if_needed!

    clamped_dt = Math.min(dt, 0.05_f32)
    @impact_sfx_cooldown = Math.max(0.0_f32, @impact_sfx_cooldown - clamped_dt)
    @startup_sfx_grace = Math.max(0.0_f32, @startup_sfx_grace - clamped_dt)
    @hover_phase = (@hover_phase + clamped_dt * 1.85_f32) % (Math::PI.to_f32 * 200.0_f32)

    pos_now = current_world_position
    vel_now = current_world_velocity

    # 1. Physical collision detection & crystal/demonic bounce SFX in live Godot
    if !@pointer.null? && alive?
      contacts = get_contact_count
      if @has_prev_physics_vel && contacts > 0_i64
        motion_peak = Math.max(@prev_physics_vel.length, vel_now.length)
        raw_dv = (vel_now - @prev_physics_vel).length
        if motion_peak >= 0.24_f32 && raw_dv >= ORB_MIN_CLINK_SPEED
          fallback_p = pos_now + Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32)
          c_pos, hit_glass = Alchemy.inspect_body_glass_contacts(self, fallback_p)
          handle_collision_impact!(raw_dv, c_pos, hit_glass, suppress_sfx: @startup_sfx_grace > 0.001_f32)
        end
        # If wandering into a wall or furniture, pick a fresh clear waypoint inward toward home_center
        if !@returning_to_center
          choose_next_wander_waypoint!(pos_now, pull_inward: true, rng: rng)
        end
      end
    end

    # Check if orb drifted or was thrown outside the safe spire interior envelope
    dx_s = pos_now.x - @spire_center.x
    dz_s = pos_now.z - @spire_center.y
    horiz_r = Math.sqrt(dx_s * dx_s + dz_s * dz_s).to_f32
    outside_spire_envelope = horiz_r > (@spire_max_radius + 0.15_f32) ||
                             pos_now.y > (@max_hover_height + 0.35_f32) ||
                             pos_now.y < (@min_hover_height - 0.35_f32)

    next_vel = vel_now

    if @returning_to_center || outside_spire_envelope
      @returning_to_center = true
      if @throw_glide_timer > 0.0_f32 && !outside_spire_envelope
        @throw_glide_timer = Math.max(0.0_f32, @throw_glide_timer - clamped_dt)
        # Smooth zero-G air drag during initial throw glide
        drag = Math.exp(-1.75_f32 * clamped_dt).to_f32
        next_vel = vel_now * drag
      else
        @throw_glide_timer = 0.0_f32
        to_home = @snapshot.home_center - pos_now
        dist_home = to_home.length
        if dist_home <= 0.40_f32 && vel_now.length <= 1.25_f32
          @returning_to_center = false
          @was_thrown = false
          @has_waypoint = false
          @waypoint_pause_timer = 0.65_f32
          next_vel = vel_now * Math.exp(-4.5_f32 * clamped_dt).to_f32
        else
          dir_home = dist_home > 1e-4_f32 ? (to_home / dist_home) : Vector3.zero
          max_ret = Math.max(@return_homing_speed, 0.8_f32)
          # Ramp speed smoothly down as it approaches home_center so it never overshoots or oscillates
          desired_spd = Math.min(max_ret, dist_home * 2.40_f32)
          desired_vel = dir_home * desired_spd + Vector3.new(0.0_f32, Math.cos(@hover_phase).to_f32 * 0.10_f32, 0.0_f32)
          homing_rate = outside_spire_envelope ? 7.5_f32 : 5.5_f32
          steer_k = (1.0_f32 - Math.exp(-homing_rate * clamped_dt)).to_f32.clamp(0.0_f32, 1.0_f32)
          next_vel = vel_now + (desired_vel - vel_now) * steer_k
        end
      end
    else
      # Lazy Spire Floating Wander Mode
      if @waypoint_pause_timer > 0.0_f32
        @waypoint_pause_timer = Math.max(0.0_f32, @waypoint_pause_timer - clamped_dt)
        bob_vy = Math.cos(@hover_phase).to_f32 * 0.14_f32
        drift_vx = Math.sin(@hover_phase * 0.63_f32).to_f32 * 0.08_f32
        drift_vz = Math.cos(@hover_phase * 0.51_f32).to_f32 * 0.08_f32
        idle_vel = Vector3.new(drift_vx, bob_vy, drift_vz)
        # Gentle vertical keep-in-band nudge so bobbing never drifts out of [min_hover_height..max_hover_height]
        if pos_now.y < @min_hover_height
          idle_vel = Vector3.new(idle_vel.x, idle_vel.y + (@min_hover_height - pos_now.y) * 1.8_f32, idle_vel.z)
        elsif pos_now.y > @max_hover_height
          idle_vel = Vector3.new(idle_vel.x, idle_vel.y - (pos_now.y - @max_hover_height) * 1.8_f32, idle_vel.z)
        end
        blend = (1.0_f32 - Math.exp(-4.0_f32 * clamped_dt)).to_f32
        next_vel = vel_now + (idle_vel - vel_now) * blend
      else
        if !@has_waypoint || @waypoint_leg_elapsed >= 7.5_f32
          choose_next_wander_waypoint!(pos_now, pull_inward: false, rng: rng)
        end
        @waypoint_leg_elapsed += clamped_dt
        to_wp = @current_waypoint - pos_now
        dist_wp = to_wp.length
        if dist_wp <= 0.28_f32
          @has_waypoint = false
          @waypoint_leg_elapsed = 0.0_f32
          r_pause = rng ? rng.rand.to_f32 : rand.to_f32
          @waypoint_pause_timer = 1.40_f32 + r_pause * 1.90_f32
          next_vel = vel_now * Math.exp(-3.8_f32 * clamped_dt).to_f32
        else
          dir_wp = to_wp / dist_wp
          max_w = Math.max(@wander_speed, 0.25_f32)
          cruise_spd = Math.min(max_w, dist_wp * 1.55_f32)
          bob_vy = Math.cos(@hover_phase).to_f32 * 0.13_f32
          desired_vel = dir_wp * cruise_spd + Vector3.new(0.0_f32, bob_vy, 0.0_f32)
          steer_k = (1.0_f32 - Math.exp(-3.2_f32 * clamped_dt)).to_f32.clamp(0.0_f32, 1.0_f32)
          next_vel = vel_now + (desired_vel - vel_now) * steer_k
        end
      end
    end

    set_world_velocity!(next_vel)
    if !@pointer.null? && alive?
      # Bleed off any spin smoothly in zero-G
      ang_v = get_angular_velocity * Math.exp(-2.8_f32 * clamped_dt).to_f32
      set_angular_velocity(ang_v.length_squared < 0.001_f32 ? Vector3.zero : ang_v)
    else
      # Pure-Crystal kinematic integration for headless specs
      @sim_position = pos_now + next_vel * clamped_dt
    end

    @prev_physics_vel = next_vel
    @has_prev_physics_vel = true
  end

  def claim_offering!(
    forced_reward : Alchemy::DemonOrbReward? = nil,
    rng : Random? = nil,
    handler : DialogHandler? = DialogHandler.instance,
  ) : Alchemy::DemonOrbReward?
    ensure_snapshot_initialized!
    reward = @snapshot.claim_reward!(forced_reward: forced_reward, rng: rng)
    return nil unless r = reward

    if played = Dialog::DemonOrbVoices.trigger_reward_granted!(r.item_id, source_3d: self, handler: handler, bank: @voice_bank_override)
      @last_dialog_line_id = played.effective_id
    end
    @animator.trigger_blink!
    sync_world_visuals!
    if !@pointer.null? && alive?
      emit(offering_claimed, r.item_id)
    end
    r
  end

  def handle_collision_impact!(
    impact_speed : Float32,
    contact_pos : Vector3? = nil,
    hit_glass : Bool = false,
    suppress_sfx : Bool = false,
  ) : Audio::SfxBank?
    return nil if suppress_sfx
    return nil unless impact_speed.finite? && impact_speed >= ORB_MIN_CLINK_SPEED
    return nil if @impact_sfx_cooldown > 0.001_f32

    @impact_sfx_cooldown = ORB_IMPACT_SFX_COOLDOWN
    @animator.trigger_blink! if impact_speed >= ORB_MEDIUM_DING_SPEED
    pos = contact_pos || (current_world_position + Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32))

    if impact_speed >= ORB_HARD_SLAM_SPEED
      vol = Audio.impact_speed_to_volume_db(impact_speed, ORB_HARD_SLAM_SPEED, 16.0_f32, -5.0_f32, 0.0_f32)
      @last_impact_sfx_bank = Audio::SfxBank::OrbHardImpact
      if played = SfxManager.play_3d!(Audio::SfxBank::OrbHardImpact, pos, vol, 0.84_f32, 0.94_f32, context: self)
        @last_impact_sfx_path = played
      end
      Audio::SfxBank::OrbHardImpact
    elsif hit_glass || impact_speed < ORB_MEDIUM_DING_SPEED
      vol = Audio.impact_speed_to_volume_db(impact_speed, ORB_MIN_CLINK_SPEED, 3.8_f32, -17.5_f32, -4.0_f32)
      @last_impact_sfx_bank = Audio::SfxBank::GlassClink
      if played = SfxManager.play_3d!(Audio::SfxBank::GlassClink, pos, vol, 0.84_f32, 0.95_f32, context: self)
        @last_impact_sfx_path = played
      end
      Audio::SfxBank::GlassClink
    else
      vol = Audio.impact_speed_to_volume_db(impact_speed, ORB_MEDIUM_DING_SPEED, ORB_HARD_SLAM_SPEED, -9.0_f32, -2.5_f32)
      @last_impact_sfx_bank = Audio::SfxBank::GlassDing
      if played = SfxManager.play_3d!(Audio::SfxBank::GlassDing, pos, vol, 0.84_f32, 0.95_f32, context: self)
        @last_impact_sfx_path = played
      end
      Audio::SfxBank::GlassDing
    end
  end

  def configure_physics_body! : Void
    return if @pointer.null? || !alive?
    set_collision_layer(Alchemy::ITEM_COLLISION_LAYER)
    set_collision_mask(Alchemy::ITEM_COLLISION_MASK)
    set_physics_material_override(
      Alchemy.build_item_physics_material(
        friction: ORB_FRICTION,
        bounce: ORB_BOUNCE,
        rough: false,
        absorbent: false
      )
    )
    set_mass(0.60_f64)
    set_gravity_scale(0.0_f64)
    set_can_sleep(false)
    set_linear_damp(0.15_f64)
    set_angular_damp(2.4_f64)
    set_use_continuous_collision_detection(true)
    set_contact_monitor(true)
    set_max_contacts_reported(4_i64)
    set_center_of_mass_mode(Godot::RigidBody3D::CenterOfMassMode::CenterOfMassModeCustom)
    set_center_of_mass(Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32))
  end

  def rebuild_visuals! : Void
    return if @pointer.null? || !alive?
    ensure_snapshot_initialized!

    col_node = get_node_or_null("DemonOrbCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if col_node.nil? || !col_node.not_nil!.alive?
      col_node = Godot.create(Godot::CollisionShape3D)
      col_node.set_name("DemonOrbCollider")
      add_child(col_node)
    end
    sphere = Godot::SphereShape3D.create
    sphere.radius = ORB_RADIUS.to_f64
    col_node.not_nil!.set_shape(sphere)
    col_node.not_nil!.set_position(Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32))

    # 1. `490x468` SubViewport rendering layered `demon_orb_body_1..3` + `demon_orb_eyes_1..5` through `demon_orb.gdshader`
    subvp = get_node_or_null("WorldDemonOrbViewport").try(&.godot_as?(Godot::SubViewport))
    if subvp.nil? || !subvp.not_nil!.alive?
      subvp = Godot.create(Godot::SubViewport)
      subvp.set_name("WorldDemonOrbViewport")
      add_child(subvp)
    end
    vp = subvp.not_nil!
    vp.set_size(Vector2i.new(ORB_VIEWPORT_WIDTH, ORB_VIEWPORT_HEIGHT))
    vp.set_transparent_background(true)
    vp.set_disable_3d(true)
    vp.set_handle_input_locally(false)
    vp.set_default_canvas_item_texture_filter(Godot::Viewport::DefaultCanvasItemTextureFilter::DefaultCanvasItemTextureFilterLinear)
    vp.set_update_mode(Godot::SubViewport::UpdateMode::UpdateAlways)
    @orb_viewport = vp

    center_2d = Vector2.new(ORB_VIEWPORT_WIDTH.to_f32 * 0.5_f32, ORB_VIEWPORT_HEIGHT.to_f32 * 0.5_f32)

    spr2d = vp.get_node_or_null("DemonOrbSprite2D").try(&.godot_as?(Godot::Sprite2D))
    if spr2d.nil? || !spr2d.not_nil!.alive?
      spr2d = Godot.create(Godot::Sprite2D)
      spr2d.set_name("DemonOrbSprite2D")
      vp.add_child(spr2d)
    end
    s2 = spr2d.not_nil!
    s2.set_position(center_2d)
    s2.call("set_texture_filter", 2_i64)
    if body_tex = Alchemy.demon_orb_body_texture(@animator.body_frame_index)
      s2.set_texture(body_tex)
      @applied_body_frame = @animator.body_frame_index
    end
    @orb_sprite_2d = s2

    eyes2d = vp.get_node_or_null("DemonOrbEyes2D").try(&.godot_as?(Godot::Sprite2D))
    if eyes2d.nil? || !eyes2d.not_nil!.alive?
      eyes2d = Godot.create(Godot::Sprite2D)
      eyes2d.set_name("DemonOrbEyes2D")
      vp.add_child(eyes2d)
    end
    e2 = eyes2d.not_nil!
    e2.set_position(center_2d + @animator.eye_offset)
    e2.call("set_texture_filter", 2_i64)
    if eyes_tex = Alchemy.demon_orb_eyes_texture(@animator.eyes_frame_index)
      e2.set_texture(eyes_tex)
      @applied_eyes_frame = @animator.eyes_frame_index
    end
    @orb_eyes_2d = e2

    if @shader_mat.nil? || @shader_mat.not_nil!.pointer.null? || !@shader_mat.not_nil!.alive? ||
       @eyes_shader_mat.nil? || @eyes_shader_mat.not_nil!.pointer.null? || !@eyes_shader_mat.not_nil!.alive?
      if Godot::ResourceLoader.exists(Alchemy::DEMON_ORB_SHADER_PATH)
        if sh = Godot::ResourceLoader.load(Alchemy::DEMON_ORB_SHADER_PATH).godot_as?(Godot::Shader)
          if !sh.pointer.null? && sh.alive?
            mat = Godot::ShaderMaterial.create
            mat.set_shader(sh)
            mat.call("set_shader_parameter", "is_eyes_layer", false)
            @shader_mat = mat

            emat = Godot::ShaderMaterial.create
            emat.set_shader(sh)
            emat.call("set_shader_parameter", "is_eyes_layer", true)
            @eyes_shader_mat = emat
          end
        end
      end
    end
    if (m = @shader_mat) && !m.pointer.null? && m.alive?
      s2.set_material(m)
    end
    if (em = @eyes_shader_mat) && !em.pointer.null? && em.alive?
      e2.set_material(em)
    end

    # 2. Lit camera-facing `Sprite3D` co-centered with `DemonOrbCollider`
    spr3d = get_node_or_null("DemonWorldSprite").try(&.godot_as?(Godot::Sprite3D))
    if spr3d.nil? || !spr3d.not_nil!.alive?
      spr3d = Godot.create(Godot::Sprite3D)
      spr3d.set_name("DemonWorldSprite")
      add_child(spr3d)
    end
    s3 = spr3d.not_nil!
    s3.set_position(Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32))
    s3.set_layer_mask(2_i64)

    bound_tex : Godot::Texture2D? = nil
    vp_tex = vp.get_texture
    px_sz = (ORB_RADIUS * 2.55_f32) / ORB_VIEWPORT_WIDTH.to_f32
    if !vp_tex.pointer.null? && vp_tex.alive?
      s3.set_texture(vp_tex)
      s3.call("set_pixel_size", px_sz.to_f64)
      bound_tex = vp_tex
    elsif ftex = Alchemy.demon_orb_body_texture(0)
      s3.set_texture(ftex)
      s3.call("set_pixel_size", px_sz.to_f64)
      bound_tex = ftex
    end
    @world_sprite_mat = Alchemy.apply_world_sprite_lighting!(s3, bound_tex, glass: true, billboard_mode: 1_i64)

    # 3. Crimson 3D `OmniLight3D` (`DemonVoiceLight`) illuminating surrounding walls when begging or speaking
    vlight = get_node_or_null("DemonVoiceLight").try(&.godot_as?(Godot::OmniLight3D))
    if vlight.nil? || !vlight.not_nil!.alive?
      vlight = Godot.create(Godot::OmniLight3D)
      vlight.set_name("DemonVoiceLight")
      add_child(vlight)
    end
    vl = vlight.not_nil!
    vl.set_position(Vector3.new(0.0_f32, ORB_RADIUS + 0.06_f32, 0.0_f32))
    vl.set_cull_mask(1048573_i64) # 0xFFFFF & ~2
    vl.set_color(Color.new(0.96_f32, 0.18_f32, 0.22_f32, 1.0_f32))
    vl.set_param(Godot::Light3D::Param::ParamRange, 3.2_f64)
    vl.set_param(Godot::Light3D::Param::ParamAttenuation, 1.12_f64)
    @demon_voice_light = vl

    sync_world_visuals!
  end

  def resolve_world_voice_glow : Float32
    if @voice_glow_override >= 0.0_f32
      return @voice_glow_override.clamp(0.0_f32, 2.0_f32)
    end
    return 0.0_f32 unless h = DialogHandler.instance
    lvl = h.demon_orb_voice_level.clamp(0.0_f32, 2.0_f32)
    return 0.0_f32 if lvl <= 0.001_f32
    if !@pointer.null?
      if src = (h.character_source_3d(Dialog::Character::DemonOrb) || h.character_speaker_3d(Dialog::Character::DemonOrb))
        return src.pointer == @pointer ? lvl : 0.0_f32
      end
    end
    lvl
  end

  private def ensure_snapshot_initialized!(force_rebuild : Bool = false) : Void
    return if @has_explicit_snapshot && !force_rebuild
    @has_explicit_snapshot = true
    init_cd = @start_ready ? 0.0_f32 : @cooldown_duration_sec.clamp(1.0_f32, 600.0_f32)
    @snapshot = Alchemy::DemonOrbSnapshot.new(
      cooldown_duration_sec: @cooldown_duration_sec.clamp(1.0_f32, 600.0_f32),
      cooldown_remaining: init_cd,
      beg_repeat_interval_sec: @beg_repeat_interval_sec.clamp(4.0_f32, 120.0_f32),
      beg_repeat_timer: @start_ready ? 0.05_f32 : 0.0_f32,
      ready_to_claim: @start_ready,
      spire_center: @spire_center,
      spire_max_radius: @spire_max_radius,
      wander_radius: @wander_radius,
      pedestal_avoid_radius: @pedestal_avoid_radius,
      min_hover_height: @min_hover_height,
      max_hover_height: @max_hover_height
    )
  end

  private def capture_initial_home_center_if_needed! : Void
    return if @snapshot.has_home_center
    raw_pos = current_world_position
    clamped = Alchemy.clamp_point_to_spire_reach(
      raw_pos,
      @spire_center,
      @spire_max_radius,
      @min_hover_height,
      @max_hover_height,
      0.0_f32
    )
    @snapshot.home_center = clamped
    @snapshot.has_home_center = true
  end

  private def choose_next_wander_waypoint!(
    from_pos : Vector3,
    pull_inward : Bool = false,
    rng : Random? = nil,
  ) : Vector3
    center = @snapshot.home_center
    best_wp = Alchemy.clamp_point_to_spire_reach(
      center,
      @spire_center,
      @spire_max_radius,
      @min_hover_height,
      @max_hover_height,
      @pedestal_avoid_radius
    )

    6.times do
      u1 = rng ? rng.rand.to_f32 : rand.to_f32
      u2 = rng ? rng.rand.to_f32 : rand.to_f32
      u3 = rng ? rng.rand.to_f32 : rand.to_f32

      angle = u1 * Math::PI.to_f32 * 2.0_f32
      rad_scale = pull_inward ? (0.15_f32 + 0.45_f32 * Math.sqrt(u2).to_f32) : (0.25_f32 + 0.75_f32 * Math.sqrt(u2).to_f32)
      r = Math.max(@wander_radius, 0.5_f32) * rad_scale
      lo_y = Math.min(@min_hover_height, @max_hover_height)
      hi_y = Math.max(@min_hover_height, @max_hover_height)
      cand_y = lo_y + (hi_y - lo_y) * u3

      raw_cand = Vector3.new(
        center.x + Math.cos(angle).to_f32 * r,
        cand_y,
        center.z + Math.sin(angle).to_f32 * r
      )
      cand = Alchemy.clamp_point_to_spire_reach(
        raw_cand,
        @spire_center,
        @spire_max_radius,
        @min_hover_height,
        @max_hover_height,
        @pedestal_avoid_radius
      )
      cand = trim_waypoint_against_level_walls(from_pos, cand)

      if (cand - from_pos).length >= 0.45_f32
        best_wp = cand
        break
      end
      best_wp = cand
    end

    @current_waypoint = best_wp
    @waypoint_leg_elapsed = 0.0_f32
    @has_waypoint = true
    best_wp
  end

  private def trim_waypoint_against_level_walls(origin : Vector3, target : Vector3) : Vector3
    return target if @pointer.null? || !alive? || !is_inside_tree || !Godot::Bridge.init_done?
    w3d = get_world_3d
    return target if w3d.pointer.null? || !w3d.alive?
    space = w3d.get_direct_space_state
    return target if space.pointer.null? || !space.alive?

    delta = target - origin
    dist = delta.length
    return target if dist < 0.15_f32

    ray_start = origin + Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32)
    ray_end = target + Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32)
    query = Godot.create(Godot::PhysicsRayQueryParameters3D)
    query.from = ray_start
    query.to = ray_end
    query.collision_mask = 1_u32 # Layer 1: Level
    hit = space.intersect_ray(query)
    if hit.has_key?("position")
      if hit_pos = (hit["position"].as_vector3 rescue nil)
        safe_dist = Math.max(0.0_f32, (hit_pos - ray_start).length - (ORB_RADIUS + 0.48_f32))
        dir = delta / dist
        trimmed = origin + dir * safe_dist
        return Alchemy.clamp_point_to_spire_reach(
          trimmed,
          @spire_center,
          @spire_max_radius,
          @min_hover_height,
          @max_hover_height,
          @pedestal_avoid_radius
        )
      end
    end
    target
  end

  private def emit_world_begging_plea!(rng : Random? = nil) : Void
    played, next_idx = Dialog::DemonOrbVoices.trigger_begging_plea!(
      @snapshot.last_beg_index,
      source_3d: self,
      handler: DialogHandler.instance,
      bank: @voice_bank_override,
      rng: rng
    )
    if line = played
      @snapshot.last_beg_index = next_idx
      @last_dialog_line_id = line.effective_id
      if !@pointer.null? && alive?
        emit(begging_started, line.effective_id)
      end
    else
      @snapshot.beg_repeat_timer = 2.0_f32
    end
  end

  private def sync_world_visuals! : Void
    @current_voice_glow = resolve_world_voice_glow
    return if @pointer.null? || !alive?

    if (s2 = @orb_sprite_2d) && !s2.pointer.null? && s2.alive?
      b_idx = @animator.body_frame_index
      if b_idx != @applied_body_frame
        if btex = Alchemy.demon_orb_body_texture(b_idx)
          s2.set_texture(btex)
          @applied_body_frame = b_idx
        end
      end
    end

    if (e2 = @orb_eyes_2d) && !e2.pointer.null? && e2.alive?
      e_idx = @animator.eyes_frame_index
      if e_idx != @applied_eyes_frame
        if etex = Alchemy.demon_orb_eyes_texture(e_idx)
          e2.set_texture(etex)
          @applied_eyes_frame = e_idx
        end
      end
      center_2d = Vector2.new(ORB_VIEWPORT_WIDTH.to_f32 * 0.5_f32, ORB_VIEWPORT_HEIGHT.to_f32 * 0.5_f32)
      e2.set_position(center_2d + @animator.eye_offset)
    end

    ready_lvl = @snapshot.ready_to_claim ? 1.0_f32 : 0.0_f32
    if (mat = @shader_mat) && !mat.pointer.null? && mat.alive?
      mat.call("set_shader_parameter", "voice_glow", @current_voice_glow)
      mat.call("set_shader_parameter", "ready_pulse", ready_lvl)
      mat.call("set_shader_parameter", "pulse_phase", @pulse_phase)
    end
    if (emat = @eyes_shader_mat) && !emat.pointer.null? && emat.alive?
      emat.call("set_shader_parameter", "voice_glow", @current_voice_glow)
      emat.call("set_shader_parameter", "ready_pulse", ready_lvl)
      emat.call("set_shader_parameter", "pulse_phase", @pulse_phase)
    end

    breathe = 0.5_f32 + 0.5_f32 * Math.sin(@pulse_phase).to_f32
    beg_light = @snapshot.ready_to_claim ? (0.35_f32 + 0.35_f32 * breathe) : 0.0_f32
    total_energy = Math.max(@current_voice_glow * 1.55_f32, beg_light)

    if (wmat = @world_sprite_mat) && !wmat.pointer.null? && wmat.alive?
      wmat.call("set_shader_parameter", "emission_strength", total_energy > 0.01_f32 ? total_energy * 0.95_f32 : 0.0_f32)
    end

    return unless (vl = @demon_voice_light) && !vl.pointer.null? && vl.alive?
    if total_energy > 0.01_f32
      vl.set_visible(true)
      vl.set_param(Godot::Light3D::Param::ParamEnergy, total_energy.to_f64)
    else
      vl.set_param(Godot::Light3D::Param::ParamEnergy, 0.0_f64)
      vl.set_visible(false)
    end
  end
end
