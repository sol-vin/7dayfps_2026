# ==============================================================================
# Physical 3D World Items — Flat-Sprite `WorldIngredient` & `WorldPotionOrb`
# ==============================================================================
# Physics Layers (from `project.godot`):
#   Layer 1 (bit 0 =  1): Level
#   Layer 2 (bit 1 =  2): Player
#   Layer 3 (bit 2 =  4): Destroyable
#   Layer 4 (bit 3 =  8): Item
#   Layer 5 (bit 4 = 16): Interactable
# The player resides on Layer 2 (`PLAYER_COLLISION_LAYER = 2`) with mask `Level | Destroyable` (`5`),
# while world items reside on Layer 4 | Layer 5 (`24`) and collide against `Level | Destroyable | Item` (`13`).
# Neither mask overlaps the other's layer, so the player never kicks or snags on world items while
# `SUCC`'s `InteractRay` (`25`) still detects items for pickup.

module Alchemy
  PLAYER_COLLISION_LAYER =  2_u32 # Player (2)
  PLAYER_COLLISION_MASK  =  5_u32 # Level (1) | Destroyable (4)
  ITEM_COLLISION_LAYER   = 24_u32 # Item (8) | Interactable (16)
  ITEM_COLLISION_MASK    = 13_u32 # Level (1) | Destroyable (4) | Item (8)
  INTERACT_RAY_MASK      = 25_u32 # Level (1) | Item (8) | Interactable (16)

  WORLD_SPRITE_SHADER_PATH = "res://shaders/world_item_sprite.gdshader"
  WORLD_GLASS_SHADER_PATH  = "res://shaders/world_item_glass.gdshader"

  # Configures a 3D `Sprite3D` world item (slime, ingredient, potion flask, or book)
  # with `FlagShaded = true` and the omnidirectional lit spatial billboard material
  # so flat 2D sprites receive accurate 3D lighting, light colors, and shadows from
  # overhead, front, side, and back `Light3D` sources.
  def self.apply_world_sprite_lighting!(
    sprite : Godot::Sprite3D,
    tex : Godot::Texture2D?,
    glass : Bool,
    billboard_mode : Int64,
  ) : Godot::ShaderMaterial?
    return nil if sprite.pointer.null? || !sprite.alive?

    sprite.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagShaded, true)
    sprite.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagDoubleSided, true)
    sprite.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagTransparent, glass)
    sprite.set_alpha_cut_mode(
      glass ? Godot::SpriteBase3D::AlphaCutMode::AlphaCutDisabled : Godot::SpriteBase3D::AlphaCutMode::AlphaCutDiscard
    )
    sprite.call("set_texture_filter", 0_i64)
    sprite.call("set_billboard_mode", billboard_mode)

    return nil unless Godot::Bridge.init_done?
    shader_path = glass ? WORLD_GLASS_SHADER_PATH : WORLD_SPRITE_SHADER_PATH
    return nil unless Godot::ResourceLoader.exists(shader_path)
    shader = Godot::ResourceLoader.load(shader_path).godot_as?(Godot::Shader)
    return nil unless shader && !shader.pointer.null? && shader.alive?

    mat = sprite.get_material_override.try(&.godot_as?(Godot::ShaderMaterial))
    if mat.nil? || mat.not_nil!.pointer.null? || !mat.not_nil!.alive?
      mat = Godot::ShaderMaterial.create
    end
    resolved_mat = mat.not_nil!
    return nil if resolved_mat.pointer.null?

    cur_sh = resolved_mat.get_shader
    if cur_sh.pointer != shader.pointer
      resolved_mat.set_shader(shader)
    end
    resolved_mat.call("set_shader_parameter", "billboard_mode", billboard_mode)
    resolved_mat.call("set_shader_parameter", "modulate_color", Godot::Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32))
    unless glass
      resolved_mat.call("set_shader_parameter", "alpha_cut_threshold", 0.5_f32)
    end
    if t = tex
      if !t.pointer.null? && t.alive?
        resolved_mat.call("set_shader_parameter", "sprite_tex", t)
      end
    end
    sprite.set_material_override(resolved_mat)
    resolved_mat
  end

  # Ensures `player` resides on `Player` (Layer 2) rather than `Level` (Layer 1) and never
  # physically collides with `Item` / `Interactable` rigid bodies during movement.
  def self.configure_player_physics!(player : Godot::CollisionObject3D) : Void
    return if player.pointer.null? || !player.alive?
    cur_layer = player.get_collision_layer.to_u32
    if cur_layer == 0_u32 || cur_layer == 1_u32
      player.set_collision_layer(PLAYER_COLLISION_LAYER.to_i64)
    else
      # Strip Layer 1 (Level) & Item bits so items never treat the player hull as a solid wall
      cleaned_layer = (cur_layer & ~(1_u32 | ITEM_COLLISION_LAYER)) | PLAYER_COLLISION_LAYER
      player.set_collision_layer(cleaned_layer.to_i64)
    end

    cur_mask = player.get_collision_mask.to_u32
    base_mask = (cur_mask == 0_u32 || cur_mask == 1_u32) ? PLAYER_COLLISION_MASK : cur_mask
    player.set_collision_mask((base_mask & ~ITEM_COLLISION_LAYER).to_i64)
  end

  # Builds a non-absorbent `PhysicsMaterial` (`absorbent = false` so Godot/Jolt combines
  # restitution via `max(item_bounce, surface_bounce)` instead of subtracting to 0!).
  def self.build_item_physics_material(
    friction : Float64 = 1.35_f64,
    bounce : Float64 = 0.24_f64,
    rough : Bool = false,
    absorbent : Bool = false,
  ) : Godot::PhysicsMaterial
    mat = Godot::PhysicsMaterial.create
    mat.set_friction(friction)
    mat.set_rough(rough)
    mat.set_bounce(bounce)
    mat.set_absorbent(absorbent)
    mat
  end

  # Material-tuned `{friction, bounce}` profile for dropped/thrown `WorldIngredient` items.
  def self.ingredient_physics_profile(spec : IngredientSpec) : NamedTuple(friction: Float64, bounce: Float64)
    return {friction: 0.72_f64, bounce: 0.44_f64} if spec.flask?
    case spec.id
    when "eye_of_beholding"
      {friction: 0.82_f64, bounce: 0.52_f64}
    when "mandrake", "imps_tail", "spider"
      {friction: 1.15_f64, bounce: 0.30_f64}
    else
      {friction: 1.35_f64, bounce: 0.22_f64}
    end
  end

  # Queries `PhysicsDirectBodyState3D` contacts for `body`, returning `{contact_pos, hit_glass_body}`.
  def self.inspect_body_glass_contacts(
    body : Godot::RigidBody3D,
    fallback_pos : Godot::Vector3,
  ) : Tuple(Godot::Vector3, Bool)
    return {fallback_pos, false} if body.pointer.null? || !body.alive?
    ds = Godot::PhysicsServer3D.body_get_direct_state(body.get_rid)
    return {fallback_pos, false} if ds.pointer.null?
    count = ds.get_contact_count
    return {fallback_pos, false} if count <= 0_i64

    pos = ds.get_contact_collider_position(0_i64)
    hit_glass = false
    i = 0_i64
    while i < count
      col_obj = ds.get_contact_collider_object(i)
      if !col_obj.pointer.null?
        if col_obj.godot_as?(WorldPotionOrb)
          hit_glass = true
          break
        elsif (wi = col_obj.godot_as?(WorldIngredient)) && wi.flask_potion?
          hit_glass = true
          break
        end
      end
      i += 1_i64
    end
    {pos, hit_glass}
  end

  enum HandSide : Int64
    Left  = 0
    Right = 1

    def opposite : HandSide
      self == Left ? Right : Left
    end
  end

  # Complete value snapshot of a `PotionOrb`'s liquid physics & sequential recipe state
  # so dropping, throwing, and re-picking up the orb with either hand is 100% lossless.
  struct OrbBrewSnapshot
    property fill_amount : Float32
    property viscosity : Float32
    property liquid_color : Godot::Color
    property ingredient_color : Godot::Color
    property mix_progress : Float32
    property swirl_strength : Float32
    property wobble_tilt : Float32
    property wobble_velocity : Float32
    property agitation : Float32
    property eat_ripple : Float32
    property current_substance_id : String?
    property pending_ingredients : ::Array(String)
    property bubble_phase : Float32
    property wave_phase : Float32
    property swirl_phase : Float32
    property expression : Dialog::OrbExpression
    property expression_hold_sec : Float32

    def initialize(
      @fill_amount : Float32 = 0.0_f32,
      @viscosity : Float32 = 0.22_f32,
      @liquid_color : Godot::Color = Godot::Color.new(0.38_f32, 0.88_f32, 0.62_f32, 1.0_f32),
      @ingredient_color : Godot::Color = Godot::Color.new(0.38_f32, 0.88_f32, 0.62_f32, 1.0_f32),
      @mix_progress : Float32 = 0.0_f32,
      @swirl_strength : Float32 = 0.85_f32,
      @wobble_tilt : Float32 = 0.0_f32,
      @wobble_velocity : Float32 = 0.0_f32,
      @agitation : Float32 = 0.0_f32,
      @eat_ripple : Float32 = 0.0_f32,
      @current_substance_id : String? = nil,
      @pending_ingredients : ::Array(String) = [] of String,
      @bubble_phase : Float32 = 0.0_f32,
      @wave_phase : Float32 = 0.0_f32,
      @swirl_phase : Float32 = 0.0_f32,
      @expression : Dialog::OrbExpression = Dialog::OrbExpression::Neutral,
      @expression_hold_sec : Float32 = 0.0_f32,
    )
    end

    def empty_brew? : Bool
      (@current_substance_id.nil? || @current_substance_id.not_nil!.empty?) &&
        @pending_ingredients.empty? &&
        @fill_amount <= 0.01_f32
    end
  end
end

@[Tool]
node WorldIngredient < RigidBody3D do
  signal bomb_exploded(blast_origin : Vector3)
  signal potion_shattered(ingredient_id : String, impact_position : Vector3, impact_normal : Vector3)

  @[Export]
  property ingredient_id : String = "greenleaf"

  def ingredient_id=(val : String)
    clean = val.strip.downcase
    @ingredient_id = clean.empty? ? "greenleaf" : clean
    rebuild_visuals! if !@pointer.null? && alive? && is_inside_tree
  end

  @[Export]
  property billboard_sprite : Bool = true

  @[Export]
  property attach_to : String = ""

  @[Export]
  property armed_for_impact : Bool = false

  @[Export(range: 0.5_f32..15.0_f32, step: 0.25_f32)]
  property explosion_blast_radius : Float32 = 4.5_f32

  @[Export(range: 1.0_f32..25.0_f32, step: 0.5_f32)]
  property explosion_knockback_speed : Float32 = 9.0_f32

  @[ExportGroup("Flask Shatter")]
  @[Export(range: 1.5_f32..25.0_f32, step: 0.25_f32)]
  property min_shatter_impact_speed : Float32 = 6.2_f32

  getter? detonated : Bool = false
  getter? shattered : Bool = false
  getter last_splash_decal : PotionSplashDecal? = nil
  getter last_shatter_result : Alchemy::PotionShatterResult? = nil
  getter last_impact_sfx_bank : Audio::SfxBank? = nil
  getter last_impact_sfx_path : String = ""

  FLASK_VIEWPORT_SIZE       = 256_i32
  FLASK_IMPACT_SFX_COOLDOWN = 0.085_f32
  FLASK_MIN_CLINK_SPEED     = 0.50_f32
  FLASK_BOTTLE_DROP_SPEED   = 1.85_f32

  @liquid_state : CrShader::Liquid::OrbLiquidState = CrShader::Liquid::OrbLiquidState.new
  @liquid_config : CrShader::Liquid::OrbLiquidConfig = CrShader::Liquid::OrbLiquidConfig.new(
    require_shake_to_mix: true,
    settle_damping_scale: 0.95_f32
  )
  @liquid_initialized_for_id : String = ""
  @flask_profile : Alchemy::FlaskProfile? = nil
  @flask_viewport : Godot::SubViewport? = nil
  @flask_sprite_2d : Godot::Sprite2D? = nil
  @flask_shader_mat : Godot::ShaderMaterial? = nil
  @prev_linear_vel : Vector3 = Vector3.zero
  @has_prev_motion : Bool = false
  @prev_physics_vel : Vector3 = Vector3.zero
  @has_prev_physics_vel : Bool = false
  @low_air_drag_active : Bool = false
  @container_roll : Float32 = 0.0_f32
  @contact_ray_query : Godot::PhysicsRayQueryParameters3D? = nil
  @contact_ray_result : Godot::PhysicsIntersectRayResult3D? = nil
  @impact_sfx_cooldown : Float32 = 0.0_f32
  @startup_sfx_grace : Float32 = 0.35_f32

  def world_flask_viewport : Godot::SubViewport?
    @flask_viewport
  end

  def world_flask_shader_material : Godot::ShaderMaterial?
    @flask_shader_mat
  end

  def live_liquid_state : CrShader::Liquid::OrbLiquidState
    @liquid_state
  end

  def flask_potion? : Bool
    return true unless @flask_profile.nil?
    resolved_spec.flask?
  end

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  def _ready : Void
    configure_physics_body!
    rebuild_visuals!
    if !@pointer.null? && alive?
      set_freeze_enabled(Godot.editor_hint?)
      is_flask = flask_potion?
      set_process(!Godot.editor_hint? && is_flask)
      if @armed_for_impact
        arm_for_impact!
      elsif is_flask
        set_contact_monitor(true)
        set_max_contacts_reported(4_i64)
        set_physics_process(!Godot.editor_hint?)
      else
        set_physics_process(false)
      end
    end
  end

  # Seeds initial throw kinematics so mid-air launch never triggers a false impact delta
  # while point-blank wall hits on physics tick 1 measure the full pre-impact speed.
  def seed_launch_velocity!(
    lin_vel : Vector3,
    ang_vel : Vector3 = Vector3.zero,
    low_air_drag : Bool = false,
  ) : Void
    if !@pointer.null? && alive?
      set_linear_velocity(lin_vel)
      set_angular_velocity(ang_vel)
      if low_air_drag
        @low_air_drag_active = true
        set_linear_damp(0.24_f64)
      end
      if flask_potion? || @armed_for_impact
        set_contact_monitor(true)
        set_max_contacts_reported(4_i64)
        set_physics_process(!Godot.editor_hint?)
      end
    end
    @prev_physics_vel = lin_vel
    @has_prev_physics_vel = true
    @prev_linear_vel = lin_vel * 0.65_f32
    @has_prev_motion = true
    @startup_sfx_grace = 0.0_f32
  end

  # Arms a tossed explosive potion (`bombshine`) so it flies with low air drag
  # (reaching high ceiling webs) and detonates immediately on first contact.
  def arm_for_impact! : self
    @armed_for_impact = true
    @startup_sfx_grace = 0.0_f32
    if !@pointer.null? && alive?
      set_contact_monitor(true)
      set_max_contacts_reported(4_i64)
      set_linear_damp(0.22_f64)
      set_physics_process(!Godot.editor_hint?)
    end
    self
  end

  def step_impact_cooldown!(dt : Float32) : Void
    return if dt <= 0.0_f32
    @impact_sfx_cooldown = Math.max(0.0_f32, @impact_sfx_cooldown - dt)
    @startup_sfx_grace = Math.max(0.0_f32, @startup_sfx_grace - dt)
  end

  def _physics_process(delta : Float64) : Void
    return if Godot.editor_hint? || @detonated || @shattered
    dt = delta.to_f32
    return if dt <= 0.0001_f32

    step_impact_cooldown!(dt)

    vel_now = get_linear_velocity
    contacts = get_contact_count
    if contacts > 0_i64
      expected_free_vel = @has_prev_physics_vel ? (@prev_physics_vel + Vector3.new(0.0_f32, -9.8_f32 * dt, 0.0_f32)) : Vector3.zero
      impact_dv = @has_prev_physics_vel ? (vel_now - expected_free_vel).length : vel_now.length
      incoming_v = @has_prev_physics_vel ? @prev_physics_vel : vel_now

      if @armed_for_impact || (flask_potion? && impact_dv >= @min_shatter_impact_speed)
        c_pos, c_norm = query_first_contact_surface(incoming_v)
        eff_speed = Math.max(impact_dv, @armed_for_impact ? @min_shatter_impact_speed : 0.0_f32)
        if handle_potion_collision_impact!(eff_speed, c_pos, c_norm, incoming_v)
          return
        end
      else
        if @low_air_drag_active && !@armed_for_impact
          @low_air_drag_active = false
          set_linear_damp(0.65_f64)
        end
        if flask_potion? && @has_prev_physics_vel && @startup_sfx_grace <= 0.001_f32
          raw_dv = (vel_now - @prev_physics_vel).length
          motion_peak = Math.max(@prev_physics_vel.length, vel_now.length)
          if motion_peak >= 0.36_f32 && raw_dv >= FLASK_MIN_CLINK_SPEED
            ext = resolved_spec.world_size.clamp(0.10_f32, 1.50_f32)
            fallback_p = (is_inside_tree ? global_position : position) + Vector3.new(0.0_f32, ext * 0.5_f32, 0.0_f32)
            c_pos, hit_glass = Alchemy.inspect_body_glass_contacts(self, fallback_p)
            handle_flask_bounce_sfx!(raw_dv, c_pos, hit_glass)
          end
        end
      end
    end

    @prev_physics_vel = vel_now
    @has_prev_physics_vel = true
  end

  # Plays non-shattering 3D spatial glass vial foley when a potion flask drops, bounces, or clinks:
  # - Glass-on-glass contact or light tap (`0.50 .. 1.85 m/s`): `glass clink 1..10.wav`
  # - Floor/table/wall bottle drop or bounce (`1.85 .. < min_shatter_impact_speed`): `bottle drop 1..6.wav`
  def handle_flask_bounce_sfx!(
    impact_speed : Float32,
    contact_pos : Vector3? = nil,
    hit_glass : Bool = false,
  ) : Audio::SfxBank?
    return nil if @shattered || @detonated || !flask_potion?
    return nil unless impact_speed.finite? && impact_speed >= FLASK_MIN_CLINK_SPEED
    return nil if @impact_sfx_cooldown > 0.001_f32

    @impact_sfx_cooldown = FLASK_IMPACT_SFX_COOLDOWN
    ext = resolved_spec.world_size.clamp(0.10_f32, 1.50_f32)
    pos = contact_pos || begin
      if !@pointer.null? && alive?
        base_p = is_inside_tree ? global_position : position
        base_p + Vector3.new(0.0_f32, ext * 0.5_f32, 0.0_f32)
      else
        Vector3.zero
      end
    end

    bank, vol_db, p_min, p_max = if hit_glass || impact_speed < FLASK_BOTTLE_DROP_SPEED
                                   {
                                     Audio::SfxBank::GlassClink,
                                     Audio.impact_speed_to_volume_db(impact_speed, FLASK_MIN_CLINK_SPEED, 3.5_f32, -16.5_f32, -3.5_f32),
                                     1.00_f32,
                                     1.12_f32,
                                   }
                                 else
                                   {
                                     Audio::SfxBank::BottleDrop,
                                     Audio.impact_speed_to_volume_db(impact_speed, FLASK_BOTTLE_DROP_SPEED, @min_shatter_impact_speed, -9.0_f32, -1.0_f32),
                                     0.95_f32,
                                     1.06_f32,
                                   }
                                 end

    @last_impact_sfx_bank = bank
    if played = SfxManager.play_3d!(bank, pos, vol_db, p_min, p_max, context: self)
      @last_impact_sfx_path = played
    end
    bank
  end

  private def query_first_contact_surface(incoming_vel : Vector3) : Tuple(Vector3, Vector3)
    ext = resolved_spec.world_size.clamp(0.10_f32, 1.50_f32)
    center = (is_inside_tree ? global_position : position) + Vector3.new(0.0_f32, ext * 0.5_f32, 0.0_f32)

    if !@pointer.null? && alive?
      ds = Godot::PhysicsServer3D.body_get_direct_state(get_rid)
      if !ds.pointer.null? && ds.get_contact_count > 0_i64
        c_pos = ds.get_contact_collider_position(0_i64)
        c_norm = ds.get_contact_local_normal(0_i64)
        if c_norm.length_squared > 0.0001_f32
          return {c_pos, c_norm.normalized}
        end
      end

      if is_inside_tree
        world = get_world_3d
        if !world.pointer.null?
          space_state = world.direct_space_state
          if !space_state.pointer.null?
            dir = incoming_vel.length_squared > 0.001_f32 ? incoming_vel.normalized : Vector3::DOWN
            rq = @contact_ray_query || begin
              q = Godot.create(Godot::PhysicsRayQueryParameters3D)
              @contact_ray_query = q
              q
            end
            rr = @contact_ray_result || begin
              r = Godot::PhysicsIntersectRayResult3D.create
              @contact_ray_result = r
              r
            end
            rq.from = center - dir * 0.12_f32
            rq.to = center + dir * (ext + 0.45_f32)
            rq.collision_mask = 1_u32 | Alchemy::DESTROYABLE_COLLISION_LAYER
            if space_state.intersect_ray_into(rq, rr) && rr.normal.length_squared > 0.0001_f32
              return {rr.position, rr.normal.normalized}
            end
          end
        end
      end
    end

    fallback_n = incoming_vel.length_squared > 0.001_f32 ? (-incoming_vel).normalized : Vector3::UP
    {center, fallback_n}
  end

  # Evaluates a potion collision of magnitude `impact_speed` (`|Δv|` in `m/s`).
  # Shatters flask potions when `impact_speed >= @min_shatter_impact_speed` (or armed),
  # spawning a procedural `PotionSplashDecal` on the hit surface and freeing the flask.
  def handle_potion_collision_impact!(
    impact_speed : Float32,
    contact_pos : Vector3? = nil,
    contact_normal : Vector3? = nil,
    incoming_velocity : Vector3 = Vector3.zero,
    scene_override : Godot::Node? = nil,
  ) : Bool
    return false if @shattered || @detonated
    return false unless flask_potion? || @armed_for_impact
    return false unless impact_speed.finite? && (impact_speed >= @min_shatter_impact_speed || @armed_for_impact)

    spec = resolved_spec
    @shattered = true
    ext = spec.world_size.clamp(0.10_f32, 1.50_f32)

    hit_pos = contact_pos || begin
      if !@pointer.null? && alive?
        base_p = is_inside_tree ? global_position : position
        base_p + Vector3.new(0.0_f32, ext * 0.5_f32, 0.0_f32)
      else
        Vector3.zero
      end
    end
    hit_norm = if (cn = contact_normal) && cn.length_squared > 0.0001_f32
                 cn.normalized
               elsif incoming_velocity.length_squared > 0.0001_f32
                 (-incoming_velocity).normalized
               else
                 Vector3::UP
               end

    scene_root = scene_override || resolve_world_scene_root
    if (sc = scene_root) && !sc.pointer.null? && sc.alive?
      @last_splash_decal = Alchemy.spawn_potion_splash_decal!(
        parent: sc,
        contact_pos: hit_pos,
        contact_normal: hit_norm,
        color: spec.color,
        viscosity: spec.viscosity,
        fill_delta: spec.fill_delta,
        impact_speed: impact_speed,
        incoming_velocity: incoming_velocity,
        ingredient_id: spec.id
      )
    end

    shatter_vol = Audio.impact_speed_to_volume_db(impact_speed, @min_shatter_impact_speed, 16.0_f32, -2.0_f32, 1.5_f32)
    @last_impact_sfx_bank = Audio::SfxBank::GlassShatter
    if played = SfxManager.play_3d!(Audio::SfxBank::GlassShatter, hit_pos, shatter_vol, 0.95_f32, 1.07_f32, context: scene_root || self)
      @last_impact_sfx_path = played
    end

    @last_shatter_result = Alchemy.trigger_potion_shatter_effects!(
      scene_root: scene_root,
      potion_id: spec.id,
      contact_pos: hit_pos,
      contact_normal: hit_norm,
      impact_speed: impact_speed,
      sfx_context: scene_root || self
    )

    if !@pointer.null? && alive?
      emit(potion_shattered, spec.id, hit_pos, hit_norm)
    end

    if @armed_for_impact || spec.id == "bombshine" || spec.id == "boomshine"
      detonate_bombshine!(scene_root)
    elsif !@pointer.null? && alive?
      queue_free
    end
    true
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint? || !flask_potion?
    dt = delta.to_f32
    return if dt <= 0.0001_f32
    clamped_dt = Math.min(dt, 0.05_f32)

    vel = get_linear_velocity
    ang_vel = get_angular_velocity
    dv = if @has_prev_motion
           vel - @prev_linear_vel
         else
           @has_prev_motion = true
           vel * 0.35_f32
         end
    @prev_linear_vel = vel

    cam_right = Vector3::RIGHT
    cam_fwd = Vector3::FORWARD
    if !@pointer.null? && is_inside_tree
      vp = get_viewport
      if !vp.pointer.null? && vp.alive?
        cam = vp.get_camera_3d
        if !cam.pointer.null? && cam.alive?
          cam_basis = cam.global_transform.basis
          cam_right = (cam_basis * Vector3::RIGHT).normalized
          cam_fwd = (cam_basis * Vector3::FORWARD).normalized
        end
      end
    end

    horiz_dv = cam_right.dot(dv).to_f32.clamp(-18.0_f32, 18.0_f32)
    vert_dv = dv.y.to_f32.clamp(-22.0_f32, 22.0_f32)
    roll_rate = cam_fwd.dot(ang_vel).to_f32.clamp(-18.0_f32, 18.0_f32)
    simulate_flask_step!(clamped_dt, horiz_dv, vert_dv, roll_rate)
  end

  def simulate_flask_step!(
    dt : Float32,
    horiz_dv : Float32 = 0.0_f32,
    vert_dv : Float32 = 0.0_f32,
    roll_rate : Float32 = 0.0_f32,
  ) : CrShader::Liquid::ShaderUniformSnapshot
    spec = resolved_spec
    prof = @flask_profile || IngredientList.load_master.find(@ingredient_id).try(&.effective_flask_profile) || spec.flask_profile
    if @liquid_initialized_for_id != spec.id
      @liquid_state = Alchemy::PotionFlasks.build_liquid_state(spec.color, spec.flask_fill, spec.viscosity, prof)
      @liquid_initialized_for_id = spec.id
    end

    if horiz_dv.abs > 0.002_f32 || vert_dv.abs > 0.002_f32 || roll_rate.abs > 0.01_f32
      @liquid_state.apply_motion_impulse!(
        horiz_dv * 62.0_f32,
        vert_dv * 48.0_f32,
        -roll_rate * 0.22_f32,
        @liquid_config
      )
    end

    target_roll = (-roll_rate * 0.045_f32).clamp(-0.35_f32, 0.35_f32)
    roll_blend = (1.0_f32 - Math.exp(-10.0_f32 * dt)).clamp(0.0_f32, 1.0_f32)
    @container_roll = @container_roll + (target_roll - @container_roll) * roll_blend
    @container_roll = 0.0_f32 if @container_roll.abs < 0.0005_f32

    snap = @liquid_state.step!(dt, @liquid_config)
    if (p = prof) && (mat = @flask_shader_mat) && !mat.pointer.null? && mat.alive?
      Alchemy::PotionFlasks.sync_shader_material!(mat, p, snap, @container_roll, auto_slosh: 0.14_f32)
    end
    snap
  end

  def detonate_bombshine!(scene_override : Godot::Node? = nil) : ::Array(WorldIngredient)
    harvested = [] of WorldIngredient
    return harvested if @detonated
    @detonated = true
    @armed_for_impact = false

    ext = resolved_spec.world_size.clamp(0.10_f32, 1.50_f32)
    blast_origin = if !@pointer.null? && alive?
                     base_pos = is_inside_tree ? global_position : position
                     base_pos + Vector3.new(0.0_f32, ext * 0.5_f32, 0.0_f32)
                   else
                     Vector3.zero
                   end

    scene_root = scene_override || resolve_world_scene_root
    if !@shattered
      @last_impact_sfx_bank = Audio::SfxBank::GlassShatter
      if played = SfxManager.play_3d!(Audio::SfxBank::GlassShatter, blast_origin, 1.0_f32, 0.90_f32, 1.00_f32, context: scene_root || self)
        @last_impact_sfx_path = played
      end
    end
    if (sc = scene_root) && !sc.pointer.null? && sc.alive?
      Alchemy.spawn_explosion_vfx!(sc, blast_origin, 2.4_f32)

      # 1. Apply radial blast impulse to nearby players & world items BEFORE spawning harvested spiders
      rad = Math.max(@explosion_blast_radius, 0.5_f32)
      (sc * "**").each do |n|
        next if (!@pointer.null? && n.pointer == @pointer) || !n.alive?
        if succ = n.godot_as?(SUCC)
          delta_p = (succ.global_position + Vector3.new(0.0_f32, 0.9_f32, 0.0_f32)) - blast_origin
          dist = delta_p.length
          if dist <= rad
            atten = (1.0_f32 - dist / rad).clamp(0.15_f32, 1.0_f32)
            push_dir = dist > 0.05_f32 ? delta_p.normalized : Vector3::UP
            kb = push_dir * (@explosion_knockback_speed * atten) + Vector3.new(0.0_f32, @explosion_knockback_speed * 0.42_f32 * atten, 0.0_f32)
            succ.velocity = succ.velocity + kb
          end
        elsif rb = n.godot_as?(Godot::RigidBody3D)
          delta_r = rb.global_position - blast_origin
          dist = delta_r.length
          if dist <= rad
            atten = (1.0_f32 - dist / rad).clamp(0.15_f32, 1.0_f32)
            push_dir = dist > 0.05_f32 ? delta_r.normalized : Vector3::UP
            rb.set_linear_velocity(rb.get_linear_velocity + (push_dir + Vector3.new(0.0_f32, 0.45_f32, 0.0_f32)).normalized * (@explosion_knockback_speed * 0.85_f32 * atten))
          end
        end
      end

      # 2. Knock down spiders from any managed or standalone `SpiderWeb` within blast radius
      if mgr = SpiderWebManager.find_in_scene(sc)
        harvested.concat(mgr.detonate_at!(blast_origin, rad, sc))
      end
      (sc * "**").each do |n|
        next unless n.alive?
        if (web = n.godot_as?(SpiderWeb)) && !web.harvested?
          dist_sp = (web.spider_world_position - blast_origin).length
          dist_qd = (web.slot_geometry.closest_point_on_web(blast_origin) - blast_origin).length
          if Math.min(dist_sp, dist_qd) <= rad
            if item = web.knock_down!(blast_origin, sc)
              harvested << item
            end
          end
        end
      end
    end

    if harvested.empty?
      Dialog::WizardVoices.trigger_explosion!
    end

    if !@pointer.null? && alive?
      emit(bomb_exploded, blast_origin)
      queue_free
    end
    harvested
  end

  private def resolve_world_scene_root : Godot::Node?
    return nil if @pointer.null? || !alive?
    if is_inside_tree && (t = get_tree) && !t.pointer.null? && t.alive?
      cs = t.get_current_scene
      return cs if !cs.pointer.null? && cs.alive?
    end
    cur : Godot::Node = self
    while (p = cur.get_parent) && !p.pointer.null? && p.alive? && p.godot_as?(Godot::Window).nil?
      cur = p
    end
    cur.pointer == @pointer ? nil : cur
  end

  def _func_godot_apply_properties(props : Godot::Dictionary) : Void
    @func_godot_properties = props
    if props.has_key?("ingredient_id")
      s = (props["ingredient_id"].as_s rescue "").strip.downcase
      @ingredient_id = s unless s.empty?
    elsif props.has_key?("classname")
      cn = (props["classname"].as_s rescue "").strip.downcase
      if cn.starts_with?("ingredient_")
        @ingredient_id = cn.lchop("ingredient_")
      end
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
    rebuild_visuals! if alive?
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    configure_physics_body!
    rebuild_visuals!
  end

  def resolved_spec : Alchemy::IngredientSpec
    list = IngredientList.load_master
    list.find_spec(@ingredient_id) ||
      Alchemy::IngredientSpec.new(
        id: @ingredient_id,
        display_name: @ingredient_id.capitalize,
        color: Color.new(0.35_f32, 0.82_f32, 0.52_f32, 1.0_f32)
      )
  end

  def configure_physics_body! : Void
    return if @pointer.null? || !alive?
    spec = resolved_spec
    prof_phys = Alchemy.ingredient_physics_profile(spec)
    set_collision_layer(Alchemy::ITEM_COLLISION_LAYER)
    set_collision_mask(Alchemy::ITEM_COLLISION_MASK)
    set_physics_material_override(
      Alchemy.build_item_physics_material(
        friction: prof_phys[:friction],
        bounce: prof_phys[:bounce],
        rough: false,
        absorbent: false
      )
    )
    set_mass(0.35_f64)
    set_linear_damp(0.65_f64)
    set_angular_damp(4.2_f64)
    set_use_continuous_collision_detection(true)
  end

  def collider_radius : Float32
    spec = resolved_spec
    ext = spec.world_size.clamp(0.10_f32, 1.50_f32)
    ing_def = IngredientList.load_master.find(@ingredient_id)
    is_flask = !(ing_def.try(&.effective_flask_profile) || spec.flask_profile).nil?
    vis_ext = is_flask ? (ext * 1.15_f32) : ext
    Math.max(vis_ext * 0.54_f32, 0.12_f32)
  end

  def rebuild_visuals! : Void
    return if @pointer.null? || !alive?
    spec = resolved_spec
    ext = spec.world_size.clamp(0.10_f32, 1.50_f32)
    prof_phys = Alchemy.ingredient_physics_profile(spec)
    set_physics_material_override(
      Alchemy.build_item_physics_material(
        friction: prof_phys[:friction],
        bounce: prof_phys[:bounce],
        rough: false,
        absorbent: false
      )
    )

    list = IngredientList.load_master
    ing_def = list.find(@ingredient_id)
    prof = ing_def.try(&.effective_flask_profile) || spec.flask_profile
    @flask_profile = prof

    vis_ext = prof ? (ext * 1.15_f32) : ext
    col_rad = Math.max(vis_ext * 0.54_f32, 0.12_f32)

    col_node = get_node_or_null("ItemCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if col_node.nil? || !col_node.not_nil!.alive?
      col_node = Godot.create(Godot::CollisionShape3D)
      col_node.set_name("ItemCollider")
      add_child(col_node)
    end
    sph = Godot::SphereShape3D.create
    sph.radius = col_rad.to_f64
    col_node.not_nil!.set_shape(sph)
    col_node.not_nil!.set_position(Vector3.new(0.0_f32, col_rad, 0.0_f32))
    set_center_of_mass_mode(Godot::RigidBody3D::CenterOfMassMode::CenterOfMassModeCustom)
    set_center_of_mass(Vector3.new(0.0_f32, col_rad, 0.0_f32))

    spr = get_node_or_null("FlatSprite").try(&.godot_as?(Godot::Sprite3D))
    if spr.nil? || !spr.not_nil!.alive?
      spr = Godot.create(Godot::Sprite3D)
      spr.set_name("FlatSprite")
      add_child(spr)
    end

    s = spr.not_nil!
    s.set_position(Vector3.new(0.0_f32, col_rad, 0.0_f32))
    bboard_mode = @billboard_sprite ? 2_i64 : 0_i64

    if flask_prof = prof
      if @liquid_initialized_for_id != spec.id
        @liquid_state = Alchemy::PotionFlasks.build_liquid_state(spec.color, spec.flask_fill, spec.viscosity, flask_prof)
        @liquid_initialized_for_id = spec.id
      else
        rgba = CrShader::Liquid::RgbaColor.new(spec.color.r.to_f32, spec.color.g.to_f32, spec.color.b.to_f32, 1.0_f32)
        @liquid_state.liquid_color = rgba
        @liquid_state.ingredient_color = rgba
        @liquid_state.fill_amount = spec.flask_fill.clamp(0.10_f32, 0.95_f32)
        @liquid_state.target_fill = @liquid_state.fill_amount
        @liquid_state.viscosity = spec.viscosity.clamp(0.0_f32, 1.0_f32)
        @liquid_state.target_viscosity = @liquid_state.viscosity
      end

      bound_tex : Godot::Texture2D? = nil
      if !Godot.editor_hint?
        subvp = get_node_or_null("WorldFlaskViewport").try(&.godot_as?(Godot::SubViewport))
        if subvp.nil? || !subvp.not_nil!.alive?
          subvp = Godot.create(Godot::SubViewport)
          subvp.set_name("WorldFlaskViewport")
          add_child(subvp)
        end
        vp = subvp.not_nil!
        vp.set_size(Vector2i.new(FLASK_VIEWPORT_SIZE, FLASK_VIEWPORT_SIZE))
        vp.set_transparent_background(true)
        vp.set_disable_3d(true)
        vp.set_handle_input_locally(false)
        vp.set_default_canvas_item_texture_filter(Godot::Viewport::DefaultCanvasItemTextureFilter::DefaultCanvasItemTextureFilterNearest)
        vp.set_update_mode(Godot::SubViewport::UpdateMode::UpdateAlways)
        @flask_viewport = vp

        spr2d = vp.get_node_or_null("FlaskSprite").try(&.godot_as?(Godot::Sprite2D))
        if spr2d.nil? || !spr2d.not_nil!.alive?
          spr2d = Godot.create(Godot::Sprite2D)
          spr2d.set_name("FlaskSprite")
          vp.add_child(spr2d)
        end
        s2 = spr2d.not_nil!
        half_vp = FLASK_VIEWPORT_SIZE.to_f32 * 0.5_f32
        s2.set_position(Vector2.new(half_vp, half_vp))
        s2.call("set_texture_filter", 1_i64)
        @flask_sprite_2d = s2

        if front_tex = flask_prof.resolve_front_texture
          s2.set_texture(front_tex)
        end

        snap = @liquid_state.snapshot
        mat = @flask_shader_mat
        if mat.nil? || mat.not_nil!.pointer.null? || !mat.not_nil!.alive?
          mat = Alchemy::PotionFlasks.build_shader_material(flask_prof, snap, @container_roll, auto_slosh: 0.14_f32)
          @flask_shader_mat = mat
        else
          Alchemy::PotionFlasks.configure_static_material!(mat.not_nil!, flask_prof)
          Alchemy::PotionFlasks.sync_shader_material!(mat.not_nil!, flask_prof, snap, @container_roll, auto_slosh: 0.14_f32)
        end
        if (m = mat) && !m.pointer.null? && m.alive?
          s2.set_material(m)
        end

        vp_tex = vp.get_texture
        if !vp_tex.pointer.null? && vp_tex.alive?
          s.set_texture(vp_tex)
          s.call("set_pixel_size", ((ext * 1.15_f32) / FLASK_VIEWPORT_SIZE.to_f32).to_f64)
          bound_tex = vp_tex
        elsif ftex = ing_def.try(&.effective_texture) || Alchemy::PotionFlasks.composite_texture(flask_prof, spec.color, spec.flask_fill)
          s.set_texture(ftex)
          max_dim = Math.max(Math.max(ftex.get_width.to_f32, ftex.get_height.to_f32), 1.0_f32)
          s.call("set_pixel_size", ((ext * 1.15_f32) / max_dim).to_f64)
          bound_tex = ftex
        end
      else
        if ftex = ing_def.try(&.effective_texture) || Alchemy::PotionFlasks.composite_texture(flask_prof, spec.color, spec.flask_fill)
          s.set_texture(ftex)
          max_dim = Math.max(Math.max(ftex.get_width.to_f32, ftex.get_height.to_f32), 1.0_f32)
          s.call("set_pixel_size", ((ext * 1.15_f32) / max_dim).to_f64)
          bound_tex = ftex
        end
      end

      Alchemy.apply_world_sprite_lighting!(s, bound_tex, glass: true, billboard_mode: bboard_mode)
      if is_inside_tree
        set_process(!Godot.editor_hint?)
        set_contact_monitor(true)
        set_max_contacts_reported(4_i64)
        set_physics_process(!Godot.editor_hint?)
      end
    else
      if (old_vp = get_node_or_null("WorldFlaskViewport")) && !old_vp.pointer.null? && old_vp.alive?
        remove_child(old_vp)
        old_vp.free
      end
      @flask_viewport = nil
      @flask_sprite_2d = nil
      @flask_shader_mat = nil
      @liquid_initialized_for_id = ""

      tex = ing_def.try(&.effective_texture) ||
            Alchemy.load_default_texture_for(spec.id) ||
            Alchemy::PlaceholderTextures.for_color(spec.id, spec.color, 32)
      if t = tex
        s.set_texture(t)
        max_dim = Math.max(Math.max(t.get_width.to_f32, t.get_height.to_f32), 1.0_f32)
        s.call("set_pixel_size", (ext / max_dim).to_f64)
      end
      Alchemy.apply_world_sprite_lighting!(s, tex, glass: false, billboard_mode: bboard_mode)

      if is_inside_tree
        set_process(false)
        set_physics_process(!Godot.editor_hint? && @armed_for_impact)
      end
    end
  end
end

@[Tool]
node WorldPotionOrb < RigidBody3D do
  ORB_RADIUS          = 0.21_f32
  ORB_BOUNCE          = 0.68_f64
  ORB_FRICTION        = 0.36_f64
  ORB_VIEWPORT_WIDTH  = 272_i32
  ORB_VIEWPORT_HEIGHT = 246_i32

  ORB_SHADER_PATH = "res://shaders/potion_orb.gdshader"
  ORB_MASK_TEX        = "res://textures/potion_orb/liquid_mask.png"
  ORB_MASK_LEGACY_TEX = "res://textures/potion_orb/orb_mask.png"
  ORB_FACE_TEX    = "res://textures/potion_orb/potion_orb.png"

  # Default layer opacities & optical parameters matching `res://scenes/potion_orb.tscn`
  DEFAULT_BACK_OPACITY       = 0.00_f32
  DEFAULT_LIQUID_OPACITY     = 0.94_f32
  DEFAULT_FACE_OPACITY       = 0.92_f32
  DEFAULT_EYES_OPACITY       = 1.00_f32
  DEFAULT_GLASS_OPACITY      = 0.22_f32
  DEFAULT_ABSORPTION_DENSITY = 0.85_f32
  DEFAULT_INNER_GLOW         = 0.32_f32
  DEFAULT_BUBBLE_AMOUNT      = 0.72_f32

  signal recipe_mixed(result_id : String)
  signal orb_exploded

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property fill_amount : Float32 = 0.0_f32

  @[Export]
  property initial_substance_id : String = ""

  @[Export]
  property liquid_color : Color = Color.new(0.38_f32, 0.88_f32, 0.62_f32, 1.0_f32)

  @[Export]
  property attach_to : String = ""

  @[ExportGroup("Collision Mixing")]
  @[Export(range: 1.5_f32..25.0_f32, step: 0.25_f32)]
  property min_mix_impact_speed : Float32 = 7.5_f32

  @[Export(range: 0.5_f32..15.0_f32, step: 0.25_f32)]
  property explosion_blast_radius : Float32 = 4.5_f32

  @[Export(range: 1.0_f32..25.0_f32, step: 0.5_f32)]
  property explosion_knockback_speed : Float32 = 9.5_f32

  @[Export(range: 0.0_f32..30.0_f32, step: 0.5_f32)]
  property surface_friction_drag : Float32 = 3.2_f32

  @[Export(range: 0.3_f32..8.0_f32, step: 0.05_f32)]
  property min_ouch_impact_speed : Float32 = 1.15_f32

  @[Export(range: -1.0_f32..2.0_f32, step: 0.01_f32)]
  property voice_glow_override : Float32 = -1.0_f32

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  property recipe_book_override : RecipeBook? = nil
  property ingredient_list_override : IngredientList? = nil
  property journal_override : Alchemy::DiscoveryJournal? = nil
  getter last_reaction : Alchemy::ReactionKind = Alchemy::ReactionKind::None
  getter? was_thrown : Bool = false
  getter? captured_by_beam : Bool = false
  getter current_voice_glow : Float32 = 0.0_f32
  getter last_dialog_line_id : String = ""
  getter last_impact_sfx_bank : Audio::SfxBank? = nil
  getter last_impact_sfx_path : String = ""

  ORB_IMPACT_SFX_COOLDOWN = 0.075_f32
  ORB_MIN_CLINK_SPEED     = 0.48_f32
  ORB_MEDIUM_DING_SPEED   = 2.05_f32
  ORB_HARD_SLAM_SPEED     = 5.80_f32

  @brew_snapshot : Alchemy::OrbBrewSnapshot = Alchemy::OrbBrewSnapshot.new
  @has_explicit_snapshot : Bool = false
  @liquid_state_initialized : Bool = false

  @liquid_state : CrShader::Liquid::OrbLiquidState = CrShader::Liquid::OrbLiquidState.new
  @liquid_config : CrShader::Liquid::OrbLiquidConfig = CrShader::Liquid::OrbLiquidConfig.new(
    require_shake_to_mix: true,
    shake_mix_sensitivity: 0.72_f32,
    settle_damping_scale: 0.90_f32
  )

  @orb_viewport : Godot::SubViewport? = nil
  @orb_sprite_2d : Godot::Sprite2D? = nil
  @shader_mat : Godot::ShaderMaterial? = nil
  @world_sprite_mat : Godot::ShaderMaterial? = nil
  @orb_voice_light : Godot::OmniLight3D? = nil

  @prev_linear_vel : Vector3 = Vector3.zero
  @has_prev_physics : Bool = false
  @prev_physics_vel : Vector3 = Vector3.zero
  @has_prev_physics_vel : Bool = false
  @container_roll : Float32 = 0.0_f32
  @settled_timer : Float32 = 0.0_f32
  @impact_sfx_cooldown : Float32 = 0.0_f32
  @startup_sfx_grace : Float32 = 0.35_f32
  @expression_fsm : Alchemy::PotionOrbExpressionFSM = Alchemy::PotionOrbExpressionFSM.new
  @last_bound_eyes_path : String = ""
  @airborne_in_flight : Bool = false

  def current_expression : Dialog::OrbExpression
    @expression_fsm.current_expression
  end

  def current_eyes_texture_path : String
    @expression_fsm.current_frame_path
  end

  def expression_fsm : Alchemy::PotionOrbExpressionFSM
    @expression_fsm
  end

  def airborne_startled? : Bool
    @airborne_in_flight
  end

  def trigger_expression!(expr : Dialog::OrbExpression, hold_sec : Float32 = 0.55_f32) : Void
    @expression_fsm.trigger_timed_override!(expr, hold_sec)
    sync_world_eyes_parameters!
  end

  def orb_voice_light : Godot::OmniLight3D?
    @orb_voice_light
  end

  def mark_thrown!(thrown : Bool = true) : Void
    @was_thrown = thrown
    @airborne_in_flight = thrown
    @settled_timer = 0.0_f32
    if thrown
      @startup_sfx_grace = 0.0_f32
      @expression_fsm.trigger_timed_override!(Dialog::OrbExpression::Startled, 0.45_f32)
      sync_world_eyes_parameters!
    end
  end

  def step_impact_cooldown!(dt : Float32) : Void
    return if dt <= 0.0_f32
    @impact_sfx_cooldown = Math.max(0.0_f32, @impact_sfx_cooldown - dt)
    @startup_sfx_grace = Math.max(0.0_f32, @startup_sfx_grace - dt)
  end

  def engage_beam_capture! : Void
    @captured_by_beam = true
    @was_thrown = false
    @airborne_in_flight = false
    @settled_timer = 0.0_f32
    if !@pointer.null? && alive?
      set_gravity_scale(0.0_f64)
      set_can_sleep(false)
      set_sleeping(false)
    end
  end

  def release_beam_capture! : Void
    return unless @captured_by_beam
    @captured_by_beam = false
    if !@pointer.null? && alive?
      set_gravity_scale(1.0_f64)
      set_can_sleep(true)
    end
  end

  def resolve_world_voice_glow : Float32
    if @voice_glow_override >= 0.0_f32
      return @voice_glow_override.clamp(0.0_f32, 2.0_f32)
    end
    return 0.0_f32 unless h = DialogHandler.instance
    lvl = h.orb_voice_level.clamp(0.0_f32, 2.0_f32)
    return 0.0_f32 if lvl <= 0.001_f32
    if !@pointer.null?
      if src = (h.character_source_3d(Dialog::Character::PotionOrb) || h.character_speaker_3d(Dialog::Character::PotionOrb))
        return src.pointer == @pointer ? lvl : 0.0_f32
      end
    end
    lvl
  end

  def world_orb_viewport : Godot::SubViewport?
    @orb_viewport
  end

  def world_shader_material : Godot::ShaderMaterial?
    @shader_mat
  end

  def live_liquid_state : CrShader::Liquid::OrbLiquidState
    @liquid_state
  end

  private def build_snapshot_from_exports : Alchemy::OrbBrewSnapshot
    init_id = @initial_substance_id.strip.downcase
    col = @liquid_color
    visc = 0.22_f32
    fill = @fill_amount.clamp(0.0_f32, 1.0_f32)
    if !init_id.empty?
      if spec = IngredientList.load_master.find_spec(init_id)
        col = spec.color
        visc = spec.viscosity
        fill = Math.max(fill, spec.fill_delta.clamp(0.15_f32, 0.85_f32))
      end
    end
    Alchemy::OrbBrewSnapshot.new(
      fill_amount: fill,
      viscosity: visc,
      liquid_color: col,
      ingredient_color: col,
      mix_progress: 0.0_f32,
      swirl_strength: 0.20_f32,
      wobble_tilt: 0.0_f32,
      wobble_velocity: 0.0_f32,
      agitation: 0.0_f32,
      eat_ripple: 0.0_f32,
      current_substance_id: init_id.empty? ? nil : init_id,
      pending_ingredients: [] of String
    )
  end

  private def sync_liquid_state_from_snapshot!(snap : Alchemy::OrbBrewSnapshot) : Void
    opacities = CrShader::Liquid::OrbLayerOpacities.new(
      back_opacity: DEFAULT_BACK_OPACITY,
      liquid_opacity: DEFAULT_LIQUID_OPACITY,
      face_opacity: DEFAULT_FACE_OPACITY,
      eyes_opacity: DEFAULT_EYES_OPACITY,
      glass_opacity: DEFAULT_GLASS_OPACITY
    )
    @liquid_state = CrShader::Liquid::OrbLiquidState.new(
      fill_amount: snap.fill_amount.clamp(0.0_f32, 1.0_f32),
      viscosity: snap.viscosity.clamp(0.0_f32, 1.0_f32),
      liquid_color: to_rgba(snap.liquid_color),
      opacities: opacities
    )
    @liquid_state.target_fill = snap.fill_amount.clamp(0.0_f32, 1.0_f32)
    @liquid_state.target_viscosity = snap.viscosity.clamp(0.0_f32, 1.0_f32)
    @liquid_state.ingredient_color = to_rgba(snap.ingredient_color)
    @liquid_state.mix_progress = snap.mix_progress.clamp(0.0_f32, 1.0_f32)
    @liquid_state.swirl_strength = snap.swirl_strength.clamp(0.0_f32, 2.5_f32)
    @liquid_state.wobble_tilt = snap.wobble_tilt.clamp(-1.2_f32, 1.2_f32)
    @liquid_state.wobble_velocity = snap.wobble_velocity
    @liquid_state.agitation = snap.agitation.clamp(0.0_f32, 1.5_f32)
    @liquid_state.eat_ripple = snap.eat_ripple.clamp(0.0_f32, 1.0_f32)
    @liquid_state.bubble_phase = snap.bubble_phase
    @liquid_state.wave_phase = snap.wave_phase
    @liquid_state.swirl_phase = snap.swirl_phase
    @liquid_state.mixing_active = !snap.pending_ingredients.empty?
    @liquid_state_initialized = true
  end

  def brew_snapshot(pickup_agitation_boost : Float32 = 0.20_f32) : Alchemy::OrbBrewSnapshot
    base = @has_explicit_snapshot ? @brew_snapshot : build_snapshot_from_exports
    return base unless @liquid_state_initialized

    boost = base.fill_amount > 0.01_f32 || @liquid_state.fill_amount > 0.01_f32 ? pickup_agitation_boost : 0.0_f32
    Alchemy::OrbBrewSnapshot.new(
      fill_amount: @liquid_state.fill_amount.clamp(0.0_f32, 1.0_f32),
      viscosity: @liquid_state.viscosity.clamp(0.0_f32, 1.0_f32),
      liquid_color: from_rgba(@liquid_state.liquid_color),
      ingredient_color: from_rgba(@liquid_state.ingredient_color),
      mix_progress: @liquid_state.mix_progress.clamp(0.0_f32, 1.0_f32),
      swirl_strength: @liquid_state.swirl_strength,
      wobble_tilt: @liquid_state.wobble_tilt,
      wobble_velocity: @liquid_state.wobble_velocity,
      agitation: (@liquid_state.agitation + boost).clamp(0.0_f32, 1.5_f32),
      eat_ripple: @liquid_state.eat_ripple,
      current_substance_id: base.current_substance_id,
      pending_ingredients: base.pending_ingredients.dup,
      bubble_phase: @liquid_state.bubble_phase,
      wave_phase: @liquid_state.wave_phase,
      swirl_phase: @liquid_state.swirl_phase,
      expression: @expression_fsm.current_expression,
      expression_hold_sec: @expression_fsm.override_timer
    )
  end

  def apply_snapshot!(snap : Alchemy::OrbBrewSnapshot) : Void
    @brew_snapshot = snap
    @has_explicit_snapshot = true
    @last_reaction = Alchemy::ReactionKind::None
    @fill_amount = snap.fill_amount
    @liquid_color = snap.liquid_color
    @initial_substance_id = snap.current_substance_id || ""
    @expression_fsm.restore_state!(snap.expression, snap.expression_hold_sec)
    sync_liquid_state_from_snapshot!(snap)
    if !@pointer.null? && alive?
      if is_inside_tree && @shader_mat.nil?
        rebuild_visuals!
      else
        sync_world_shader_uniforms!(@liquid_state.snapshot)
      end
    end
  end

  # Seeds the orb's initial launch kinematics when thrown so mid-air launch never counts
  # as a collision delta, while point-blank wall hits on tick 1 measure full pre-impact speed.
  def seed_launch_velocity!(lin_vel : Vector3, ang_vel : Vector3 = Vector3.zero) : Void
    if !@pointer.null? && alive?
      set_linear_velocity(lin_vel)
      set_angular_velocity(ang_vel)
    end
    @was_thrown = true
    @airborne_in_flight = lin_vel.length >= 1.25_f32
    @settled_timer = 0.0_f32
    @startup_sfx_grace = 0.0_f32
    @prev_physics_vel = lin_vel
    @has_prev_physics_vel = true
    @prev_linear_vel = lin_vel * 0.65_f32
    @has_prev_physics = true
    if @airborne_in_flight
      @expression_fsm.trigger_timed_override!(Dialog::OrbExpression::Startled, 0.48_f32)
      sync_world_eyes_parameters!
    end
  end

  def _enter_tree : Void
    WorldPotionOrb.register_world_orb!(self)
  end

  def _exit_tree : Void
    @captured_by_beam = false
    WorldPotionOrb.unregister_world_orb!(self)
  end

  @@active_world_orbs : ::Array(WorldPotionOrb) = [] of WorldPotionOrb
  @@orb_registry_hooked : Bool = false

  def self.active_world_orbs : ::Array(WorldPotionOrb)
    @@active_world_orbs.reject! { |o| o.pointer.null? || !o.alive? || o.is_queued_for_deletion }
    @@active_world_orbs
  end

  def self.register_world_orb!(orb : WorldPotionOrb) : Void
    return if orb.pointer.null? || !orb.alive?
    unless @@orb_registry_hooked
      @@orb_registry_hooked = true
      Godot::Bridge.register_shutdown_callback { @@active_world_orbs.clear }
    end
    unless @@active_world_orbs.any? { |o| o.pointer == orb.pointer }
      @@active_world_orbs << orb
    end
  end

  def self.unregister_world_orb!(orb : WorldPotionOrb) : Void
    ptr = orb.pointer
    @@active_world_orbs.reject! { |o| o.same?(orb) || (!ptr.null? && o.pointer == ptr) }
  end

  def _ready : Void
    WorldPotionOrb.register_world_orb!(self)
    if !@has_explicit_snapshot
      @brew_snapshot = build_snapshot_from_exports
    end
    sync_liquid_state_from_snapshot!(@brew_snapshot) unless @liquid_state_initialized
    configure_physics_body!
    rebuild_visuals!
    if !@pointer.null? && alive?
      set_freeze_enabled(Godot.editor_hint?)
      set_process(!Godot.editor_hint?)
      set_physics_process(!Godot.editor_hint?)
    end
  end

  def _physics_process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0001_f32

    step_impact_cooldown!(dt)

    if @captured_by_beam
      cur_bv = get_linear_velocity
      @airborne_in_flight = cur_bv.length > 2.25_f32
      @prev_physics_vel = cur_bv
      @has_prev_physics_vel = true
      @settled_timer = 0.0_f32
      return
    end

    vel_now = get_linear_velocity
    contacts = get_contact_count
    if contacts == 0_i64 && (@was_thrown || vel_now.length >= 1.75_f32 || vel_now.y.abs >= 1.10_f32)
      @airborne_in_flight = true
    elsif contacts > 0_i64 && vel_now.length < 1.35_f32 && vel_now.y.abs < 0.45_f32
      @airborne_in_flight = false
    end
    if @has_prev_physics_vel && contacts > 0_i64
      motion_peak = Math.max(@prev_physics_vel.length, vel_now.length)
      raw_dv = (vel_now - @prev_physics_vel).length
      if motion_peak >= 0.24_f32 && raw_dv > 0.25_f32
        expected_free_vel = @prev_physics_vel + Vector3.new(0.0_f32, -9.8_f32 * dt, 0.0_f32)
        impact_dv = Math.max((vel_now - expected_free_vel).length, raw_dv)
        fallback_p = (is_inside_tree ? global_position : position) + Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32)
        c_pos, hit_glass = Alchemy.inspect_body_glass_contacts(self, fallback_p)
        handle_collision_impact!(
          impact_dv,
          contact_pos: c_pos,
          hit_glass: hit_glass,
          suppress_sfx: @startup_sfx_grace > 0.001_f32 || raw_dv < ORB_MIN_CLINK_SPEED
        )
      end
    end

    # Apply gentle rolling-stop resistance ONLY after the glass orb has finished bouncing
    # and is rolling slowly on a horizontal floor (never during wall hits or active bounces!).
    if contacts > 0_i64 && @surface_friction_drag > 0.0_f32
      cur_v = get_linear_velocity
      if cur_v.length < 1.60_f32 && cur_v.y.abs < 0.28_f32 && resting_on_floor_without_wall_contact?
        clamped_dt = Math.min(dt, 0.05_f32)
        drag = Math.exp(-@surface_friction_drag.clamp(0.0_f32, 30.0_f32) * clamped_dt).to_f32
        vx = cur_v.x * drag
        vz = cur_v.z * drag
        if (vx * vx + vz * vz) < 0.0009_f32 && cur_v.y.abs < 0.12_f32
          vx = 0.0_f32
          vz = 0.0_f32
        end
        braked_v = Vector3.new(vx, cur_v.y, vz)
        set_linear_velocity(braked_v)
        ang_drag = Math.exp(-(@surface_friction_drag * 1.35_f32).clamp(0.0_f32, 42.0_f32) * clamped_dt).to_f32
        ang_v = get_angular_velocity * ang_drag
        ang_v = Vector3.zero if ang_v.length_squared < 0.0016_f32
        set_angular_velocity(ang_v)
        vel_now = braked_v
      else
        vel_now = cur_v
      end
    end

    @prev_physics_vel = vel_now
    @has_prev_physics_vel = true
    if @was_thrown && contacts > 0_i64 && vel_now.length_squared < 0.0064_f32
      @settled_timer += dt
      @was_thrown = false if @settled_timer >= 0.40_f32
    else
      @settled_timer = 0.0_f32
    end
  end

  # Evaluates a physical collision of magnitude `impact_speed` (`|Δv|` in `m/s`).
  # Always sloshes the liquid; plays tiered 3D crystal-orb collision SFX (`glass clink`,
  # `glass ding`, `hammer hits glass`); and when `impact_speed >= @min_mix_impact_speed`
  # with unmixed `pending_ingredients`, completes the mix via `RecipeBook#evaluate_mix`.
  def handle_collision_impact!(
    impact_speed : Float32,
    contact_pos : Vector3? = nil,
    hit_glass : Bool = false,
    suppress_sfx : Bool = false,
  ) : Bool
    return false unless impact_speed.finite? && impact_speed > 0.0_f32
    base = @has_explicit_snapshot ? @brew_snapshot : build_snapshot_from_exports
    sync_liquid_state_from_snapshot!(base) unless @liquid_state_initialized

    dir = @liquid_state.wobble_tilt >= 0.0_f32 ? -1.0_f32 : 1.0_f32
    clamped_spd = impact_speed.clamp(0.0_f32, 28.0_f32)
    @liquid_state.apply_motion_impulse!(
      dir * clamped_spd * 55.0_f32,
      clamped_spd * 42.0_f32,
      -dir * clamped_spd * 0.45_f32,
      @liquid_config
    )
    @liquid_state.eat_ripple = (@liquid_state.eat_ripple + clamped_spd * 0.045_f32).clamp(0.0_f32, 1.0_f32)

    mixed_item_count = base.pending_ingredients.size + ((base.current_substance_id.nil? || base.current_substance_id.not_nil!.empty?) ? 0 : 1)

    if impact_speed < @min_mix_impact_speed || base.pending_ingredients.empty?
      trigger_orb_impact_sfx!(impact_speed, contact_pos, hit_glass) unless suppress_sfx
      if @was_thrown && impact_speed >= @min_ouch_impact_speed
        @airborne_in_flight = false if @pointer.null? || !is_inside_tree
        @expression_fsm.trigger_timed_override!(Dialog::OrbExpression::Closed, 0.50_f32)
        if played = Dialog::PotionOrbVoices.trigger_thrown_impact!(self)
          @last_dialog_line_id = played.effective_id
        end
      end
      if !@pointer.null? && alive?
        sync_world_shader_uniforms!(@liquid_state.snapshot)
      else
        @expression_fsm.step!(0.0_f32, dialog_expression: Alchemy.active_potion_orb_dialog_expression(self), airborne_thrown: @airborne_in_flight)
      end
      return false
    end

    book = @recipe_book_override || RecipeBook.load_master
    ing_list = @ingredient_list_override || IngredientList.load_master
    outcome = book.evaluate_mix(base.current_substance_id, base.pending_ingredients, ing_list.failed_result_id)

    case outcome.kind
    when Alchemy::MixOutcomeKind::Reaction
      if outcome.explodes?
        @last_reaction = Alchemy::ReactionKind::Explode
        trigger_world_explosion!
        return true
      end
    when Alchemy::MixOutcomeKind::Substance, Alchemy::MixOutcomeKind::Failed
      trigger_orb_impact_sfx!(impact_speed, contact_pos, hit_glass) unless suppress_sfx
      spec = ing_list.find_spec(outcome.substance_id) || (outcome.failed? ? ing_list.failed_spec : nil)
      if s = spec
        @liquid_color = s.color
        @liquid_state.liquid_color = to_rgba(s.color)
        @liquid_state.ingredient_color = to_rgba(s.color)
        @liquid_state.viscosity = s.viscosity.clamp(0.0_f32, 1.0_f32)
        @liquid_state.target_viscosity = @liquid_state.viscosity
      else
        @liquid_state.liquid_color = @liquid_state.ingredient_color
        @liquid_color = from_rgba(@liquid_state.liquid_color)
      end
      finalize_collision_substance!(outcome.substance_id)
      if outcome.failed? || outcome.substance_id == ing_list.failed_result_id
        @airborne_in_flight = false if @pointer.null? || !is_inside_tree
        if played = Dialog.trigger_brew_failed_reaction!(mixed_item_count, source_3d: self)
          @last_dialog_line_id = played.effective_id
        end
        @expression_fsm.step!(0.0_f32, dialog_expression: Alchemy.active_potion_orb_dialog_expression(self), airborne_thrown: @airborne_in_flight)
        sync_world_eyes_parameters!
      elsif s = spec
        if played = Dialog::WizardVoices.trigger_substance_brewed!(s.id, s.potion?)
          @last_dialog_line_id = played.effective_id
        elsif @was_thrown && impact_speed >= @min_ouch_impact_speed
          if played_ouch = Dialog::PotionOrbVoices.trigger_thrown_impact!(self)
            @last_dialog_line_id = played_ouch.effective_id
          end
        end
      elsif @was_thrown && impact_speed >= @min_ouch_impact_speed
        if played = Dialog::PotionOrbVoices.trigger_thrown_impact!(self)
          @last_dialog_line_id = played.effective_id
        end
      end
      return true
    when Alchemy::MixOutcomeKind::AnonymousStage
      trigger_orb_impact_sfx!(impact_speed, contact_pos, hit_glass) unless suppress_sfx
      @liquid_state.liquid_color = @liquid_state.ingredient_color
      @liquid_color = from_rgba(@liquid_state.liquid_color)
      finalize_collision_substance!(outcome.substance_id)
      if @was_thrown && impact_speed >= @min_ouch_impact_speed
        if played = Dialog::PotionOrbVoices.trigger_thrown_impact!(self)
          @last_dialog_line_id = played.effective_id
        end
      end
      return true
    end

    false
  end

  private def resolve_orb_sfx_origin(contact_pos : Vector3? = nil) : Vector3
    if cp = contact_pos
      return cp
    end
    if !@pointer.null? && alive?
      base_p = is_inside_tree ? global_position : position
      base_p + Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32)
    else
      Vector3.zero
    end
  end

  private def trigger_orb_impact_sfx!(
    impact_speed : Float32,
    contact_pos : Vector3? = nil,
    hit_glass : Bool = false,
  ) : Audio::SfxBank?
    return nil unless impact_speed.finite? && impact_speed >= ORB_MIN_CLINK_SPEED
    return nil if @impact_sfx_cooldown > 0.001_f32

    @impact_sfx_cooldown = ORB_IMPACT_SFX_COOLDOWN
    pos = resolve_orb_sfx_origin(contact_pos)

    if impact_speed >= ORB_HARD_SLAM_SPEED
      vol = Audio.impact_speed_to_volume_db(impact_speed, ORB_HARD_SLAM_SPEED, 16.0_f32, -4.5_f32, 0.5_f32)
      @last_impact_sfx_bank = Audio::SfxBank::OrbHardImpact
      if played = SfxManager.play_3d!(Audio::SfxBank::OrbHardImpact, pos, vol, 0.94_f32, 1.04_f32, context: self)
        @last_impact_sfx_path = played
      end
      # Subtle crystal bell overtone on hard wall/floor slams
      SfxManager.play_3d!(Audio::SfxBank::GlassDing, pos, vol - 8.5_f32, 0.94_f32, 1.03_f32, context: self)
      Audio::SfxBank::OrbHardImpact
    elsif hit_glass || impact_speed < ORB_MEDIUM_DING_SPEED
      vol = Audio.impact_speed_to_volume_db(impact_speed, ORB_MIN_CLINK_SPEED, 3.8_f32, -17.0_f32, -3.5_f32)
      @last_impact_sfx_bank = Audio::SfxBank::GlassClink
      if played = SfxManager.play_3d!(Audio::SfxBank::GlassClink, pos, vol, 0.94_f32, 1.04_f32, context: self)
        @last_impact_sfx_path = played
      end
      Audio::SfxBank::GlassClink
    else
      vol = Audio.impact_speed_to_volume_db(impact_speed, ORB_MEDIUM_DING_SPEED, ORB_HARD_SLAM_SPEED, -8.5_f32, -2.0_f32)
      @last_impact_sfx_bank = Audio::SfxBank::GlassDing
      if played = SfxManager.play_3d!(Audio::SfxBank::GlassDing, pos, vol, 0.95_f32, 1.05_f32, context: self)
        @last_impact_sfx_path = played
      end
      Audio::SfxBank::GlassDing
    end
  end

  private def finalize_collision_substance!(substance_id : String) : Void
    @last_reaction = Alchemy::ReactionKind::None
    @initial_substance_id = substance_id
    @liquid_state.fill_amount = Math.max(@liquid_state.fill_amount, @liquid_state.target_fill)
    @fill_amount = @liquid_state.fill_amount
    @liquid_state.mix_progress = 0.0_f32
    @liquid_state.mixing_active = false
    @liquid_state.agitation = Math.max(@liquid_state.agitation, 1.35_f32)
    @liquid_state.eat_ripple = Math.max(@liquid_state.eat_ripple, 0.90_f32)

    @brew_snapshot = Alchemy::OrbBrewSnapshot.new(
      fill_amount: @liquid_state.fill_amount.clamp(0.0_f32, 1.0_f32),
      viscosity: @liquid_state.viscosity.clamp(0.0_f32, 1.0_f32),
      liquid_color: from_rgba(@liquid_state.liquid_color),
      ingredient_color: from_rgba(@liquid_state.ingredient_color),
      mix_progress: 0.0_f32,
      swirl_strength: @liquid_state.swirl_strength,
      wobble_tilt: @liquid_state.wobble_tilt,
      wobble_velocity: @liquid_state.wobble_velocity,
      agitation: @liquid_state.agitation,
      eat_ripple: @liquid_state.eat_ripple,
      current_substance_id: substance_id,
      pending_ingredients: [] of String,
      bubble_phase: @liquid_state.bubble_phase,
      wave_phase: @liquid_state.wave_phase,
      swirl_phase: @liquid_state.swirl_phase
    )
    @has_explicit_snapshot = true

    ing_list = @ingredient_list_override || IngredientList.load_master
    if j = (@journal_override || (!@pointer.null? && alive? ? Alchemy::DiscoveryJournal.active : nil))
      j.discover!(substance_id, ing_list)
    end
    if !@pointer.null? && alive?
      sync_world_shader_uniforms!(@liquid_state.snapshot)
      emit(recipe_mixed, substance_id)
    end
  end

  def trigger_world_explosion! : Void
    release_beam_capture!
    @initial_substance_id = ""
    @fill_amount = 0.0_f32
    @liquid_state.fill_amount = 0.0_f32
    @liquid_state.target_fill = 0.0_f32
    @liquid_state.mix_progress = 0.0_f32
    @liquid_state.mixing_active = false
    @liquid_state.agitation = 1.5_f32
    @liquid_state.eat_ripple = 1.0_f32

    @brew_snapshot = Alchemy::OrbBrewSnapshot.new(
      fill_amount: 0.0_f32,
      viscosity: @liquid_state.viscosity,
      liquid_color: @liquid_color,
      ingredient_color: @liquid_color,
      mix_progress: 0.0_f32,
      swirl_strength: @liquid_state.swirl_strength,
      wobble_tilt: @liquid_state.wobble_tilt,
      wobble_velocity: @liquid_state.wobble_velocity,
      agitation: 1.5_f32,
      eat_ripple: 1.0_f32,
      current_substance_id: nil,
      pending_ingredients: [] of String
    )
    @has_explicit_snapshot = true

    blast_sfx_pos = resolve_orb_sfx_origin
    @last_impact_sfx_bank = Audio::SfxBank::GlassShatter
    if played = SfxManager.play_3d!(Audio::SfxBank::GlassShatter, blast_sfx_pos, 0.5_f32, 0.88_f32, 0.96_f32, context: self)
      @last_impact_sfx_path = played
    end
    SfxManager.play_3d!(Audio::SfxBank::GlassDing, blast_sfx_pos, -6.0_f32, 0.86_f32, 0.94_f32, context: self)

    if !@pointer.null? && alive?
      recoil_vel = get_linear_velocity + Vector3.new(0.0_f32, 5.5_f32, 0.0_f32)
      set_linear_velocity(recoil_vel)
      @prev_physics_vel = recoil_vel

      if is_inside_tree && (tree = get_tree) && !tree.pointer.null? && tree.alive?
        if (scene = tree.get_current_scene) && !scene.pointer.null? && scene.alive?
          blast_origin = global_position + Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32)
          rad = Math.max(@explosion_blast_radius, 0.5_f32)
          Alchemy.spawn_explosion_vfx!(scene, blast_origin, 2.6_f32)
          (scene * "**").each do |n|
            next if n.pointer == @pointer || !n.alive?
            if succ = n.godot_as?(SUCC)
              delta_p = (succ.global_position + Vector3.new(0.0_f32, 0.9_f32, 0.0_f32)) - blast_origin
              dist = delta_p.length
              if dist <= rad
                atten = (1.0_f32 - dist / rad).clamp(0.15_f32, 1.0_f32)
                push_dir = dist > 0.05_f32 ? delta_p.normalized : Vector3::UP
                kb = push_dir * (@explosion_knockback_speed * atten) + Vector3.new(0.0_f32, @explosion_knockback_speed * 0.42_f32 * atten, 0.0_f32)
                succ.velocity = succ.velocity + kb
              end
            elsif rb = n.godot_as?(Godot::RigidBody3D)
              delta_r = rb.global_position - blast_origin
              dist = delta_r.length
              if dist <= rad
                atten = (1.0_f32 - dist / rad).clamp(0.15_f32, 1.0_f32)
                push_dir = dist > 0.05_f32 ? delta_r.normalized : Vector3::UP
                rb.set_linear_velocity(rb.get_linear_velocity + (push_dir + Vector3.new(0.0_f32, 0.45_f32, 0.0_f32)).normalized * (@explosion_knockback_speed * 0.85_f32 * atten))
              end
            end
          end
          knocked_spiders = SpiderWebManager.find_in_scene(scene).try(&.detonate_at!(blast_origin, rad, scene))
          if knocked_spiders.nil? || knocked_spiders.not_nil!.empty?
            if played = Dialog::WizardVoices.trigger_explosion!
              @last_dialog_line_id = played.effective_id
            end
          end
        end
      else
        if played = Dialog::WizardVoices.trigger_explosion!
          @last_dialog_line_id = played.effective_id
        end
      end

      sync_world_shader_uniforms!(@liquid_state.snapshot)
      emit(orb_exploded)
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0001_f32
    clamped_dt = Math.min(dt, 0.05_f32)

    vel = get_linear_velocity
    ang_vel = get_angular_velocity

    dv = Vector3.zero
    if @has_prev_physics
      dv = vel - @prev_linear_vel
    else
      @has_prev_physics = true
      # Initial release / air-launch slosh kick proportional to launch velocity
      dv = vel * 0.35_f32
    end
    @prev_linear_vel = vel

    cam_right = Vector3::RIGHT
    cam_fwd = Vector3::FORWARD
    if !@pointer.null? && is_inside_tree
      vp = get_viewport
      if !vp.pointer.null? && vp.alive?
        cam = vp.get_camera_3d
        if !cam.pointer.null? && cam.alive?
          cam_basis = cam.global_transform.basis
          cam_right = (cam_basis * Vector3::RIGHT).normalized
          cam_fwd = (cam_basis * Vector3::FORWARD).normalized
        end
      end
    end

    horiz_dv = cam_right.dot(dv).to_f32.clamp(-18.0_f32, 18.0_f32)
    vert_dv = dv.y.to_f32.clamp(-22.0_f32, 22.0_f32)
    roll_rate = cam_fwd.dot(ang_vel).to_f32.clamp(-18.0_f32, 18.0_f32)

    simulate_world_step!(clamped_dt, horiz_dv, vert_dv, roll_rate)
  end

  # Advances `WorldPotionOrb`'s liquid slosh physics by `dt` seconds given camera-projected
  # velocity deltas `(horiz_dv, vert_dv)` in `m/s` and angular roll rate `roll_rate` (`rad/s`).
  def simulate_world_step!(
    dt : Float32,
    horiz_dv : Float32 = 0.0_f32,
    vert_dv : Float32 = 0.0_f32,
    roll_rate : Float32 = 0.0_f32,
  ) : CrShader::Liquid::ShaderUniformSnapshot
    sync_liquid_state_from_snapshot!(@has_explicit_snapshot ? @brew_snapshot : build_snapshot_from_exports) unless @liquid_state_initialized

    if horiz_dv.abs > 0.002_f32 || vert_dv.abs > 0.002_f32 || roll_rate.abs > 0.01_f32
      @liquid_state.apply_motion_impulse!(
        horiz_dv * 68.0_f32,
        vert_dv * 52.0_f32,
        -roll_rate * 0.22_f32,
        @liquid_config
      )
    end

    target_roll = (-roll_rate * 0.045_f32).clamp(-0.35_f32, 0.35_f32)
    roll_blend = (1.0_f32 - Math.exp(-10.0_f32 * dt)).clamp(0.0_f32, 1.0_f32)
    @container_roll = @container_roll + (target_roll - @container_roll) * roll_blend
    @container_roll = 0.0_f32 if @container_roll.abs < 0.0005_f32

    snap = @liquid_state.step!(dt, @liquid_config)
    @fill_amount = snap.fill_amount
    @current_voice_glow = resolve_world_voice_glow
    @expression_fsm.step!(
      dt: dt,
      dialog_expression: Alchemy.active_potion_orb_dialog_expression(self),
      airborne_thrown: @airborne_in_flight,
      voice_glow: @current_voice_glow,
      slosh_tilt: @liquid_state.wobble_tilt
    )
    if !@pointer.null? && alive?
      sync_world_shader_uniforms!(snap)
    end
    snap
  end

  def _func_godot_apply_properties(props : Godot::Dictionary) : Void
    @func_godot_properties = props
    if props.has_key?("fill_amount")
      @fill_amount = Helpers.parse_float(props["fill_amount"], @fill_amount).clamp(0.0_f32, 1.0_f32)
    end
    if props.has_key?("initial_substance_id")
      @initial_substance_id = (props["initial_substance_id"].as_s rescue "").strip.downcase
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
    @brew_snapshot = build_snapshot_from_exports unless @has_explicit_snapshot
    sync_liquid_state_from_snapshot!(@brew_snapshot)
    rebuild_visuals! if alive?
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    @brew_snapshot = build_snapshot_from_exports unless @has_explicit_snapshot
    sync_liquid_state_from_snapshot!(@brew_snapshot)
    configure_physics_body!
    rebuild_visuals!
  end

  private def resting_on_floor_without_wall_contact? : Bool
    return false if @pointer.null? || !alive?
    ds = Godot::PhysicsServer3D.body_get_direct_state(get_rid)
    return false if ds.pointer.null?
    n_c = ds.get_contact_count
    return false if n_c <= 0_i64

    has_floor = false
    i = 0_i64
    while i < n_c
      norm = ds.get_contact_local_normal(i)
      return false if norm.y < 0.50_f32 # Wall or steep slope contact -> let Jolt bounce freely!
      has_floor = true if norm.y > 0.72_f32
      i += 1_i64
    end
    has_floor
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
    set_mass(0.65_f64)
    set_linear_damp(0.24_f64)
    set_angular_damp(2.2_f64)
    set_use_continuous_collision_detection(true)
    set_contact_monitor(true)
    set_max_contacts_reported(4_i64)
    set_center_of_mass_mode(Godot::RigidBody3D::CenterOfMassMode::CenterOfMassModeCustom)
    set_center_of_mass(Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32))
  end

  def rebuild_visuals! : Void
    return if @pointer.null? || !alive?
    sync_liquid_state_from_snapshot!(@has_explicit_snapshot ? @brew_snapshot : build_snapshot_from_exports) unless @liquid_state_initialized

    col_node = get_node_or_null("OrbCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if col_node.nil? || !col_node.not_nil!.alive?
      col_node = Godot.create(Godot::CollisionShape3D)
      col_node.set_name("OrbCollider")
      add_child(col_node)
    end
    sphere = Godot::SphereShape3D.create
    sphere.radius = ORB_RADIUS.to_f64
    col_node.not_nil!.set_shape(sphere)
    col_node.not_nil!.set_position(Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32))

    # 1. Dedicated `272x246` `SubViewport` rendering the exact same 2-layer `potion_orb.gdshader`
    #    stack (`orb_mask.png`, OKLab liquid + meniscus + bubbles, `potion_orb.png` with feature glaze,
    #    Fresnel glass sheen) as the held `PotionOrb`!
    subvp = get_node_or_null("WorldOrbViewport").try(&.godot_as?(Godot::SubViewport))
    if subvp.nil? || !subvp.not_nil!.alive?
      subvp = Godot.create(Godot::SubViewport)
      subvp.set_name("WorldOrbViewport")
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

    spr2d = vp.get_node_or_null("OrbSprite").try(&.godot_as?(Godot::Sprite2D))
    if spr2d.nil? || !spr2d.not_nil!.alive?
      spr2d = Godot.create(Godot::Sprite2D)
      spr2d.set_name("OrbSprite")
      vp.add_child(spr2d)
    end
    s2 = spr2d.not_nil!
    s2.set_position(Vector2.new(ORB_VIEWPORT_WIDTH.to_f32 * 0.5_f32, ORB_VIEWPORT_HEIGHT.to_f32 * 0.5_f32))
    s2.set_scale(Vector2.new(Alchemy::ORB_VIEWPORT_SPRITE_SCALE, Alchemy::ORB_VIEWPORT_SPRITE_SCALE))
    s2.call("set_texture_filter", 2_i64) # CanvasItem::TEXTURE_FILTER_LINEAR
    @orb_sprite_2d = s2

    if face_tex = Alchemy.load_texture_safe(ORB_FACE_TEX)
      s2.set_texture(face_tex)
    end

    mat = @shader_mat
    if mat.nil? || mat.not_nil!.pointer.null? || !mat.not_nil!.alive?
      mat = build_world_orb_shader_material
      @shader_mat = mat
    end
    if (m = mat) && !m.pointer.null? && m.alive?
      s2.set_material(m)
      sync_world_shader_uniforms!(@liquid_state.snapshot)
    end

    # 2. Camera-facing transparent `Sprite3D` displaying the live `WorldOrbViewport` texture
    spr_root = get_node_or_null("OrbWorldSprite").try(&.godot_as?(Godot::Sprite3D))
    if spr_root.nil? || !spr_root.not_nil!.alive?
      spr_root = Godot.create(Godot::Sprite3D)
      spr_root.set_name("OrbWorldSprite")
      add_child(spr_root)
    end

    s = spr_root.not_nil!
    s.set_position(Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32))
    # Place OrbWorldSprite on visual layer 2 so all normal 3D scene lights (mask 0xFFFFF)
    # still shade it, while its own internal `OrbVoiceLight` (mask 0xFFFFD) illuminates
    # surrounding 3D floors/walls without point-source overexposing the orb's eyes!
    s.set_layer_mask(2_i64)

    bound_orb_tex : Godot::Texture2D? = nil
    vp_tex = vp.get_texture
    if !vp_tex.pointer.null? && vp_tex.alive?
      s.set_texture(vp_tex)
      # In the 272x246 orb canvas, the 219px globe spans ~89% of canvas height;
      # scaling full canvas height to `ORB_RADIUS * 2.02` keeps the visible glass globe
      # (~0.90 * ORB_RADIUS) strictly inside the `ORB_RADIUS` sphere collider so it never clips floors/walls!
      px_sz = (ORB_RADIUS * 2.02_f32) / ORB_VIEWPORT_HEIGHT.to_f32
      s.call("set_pixel_size", px_sz.to_f64)
      bound_orb_tex = vp_tex
    elsif ptex = Alchemy::PlaceholderTextures.for_color("world_orb", @liquid_color, 32)
      s.set_texture(ptex)
      s.call("set_pixel_size", ((ORB_RADIUS * 2.0_f32) / 32.0_f32).to_f64)
      bound_orb_tex = ptex
    end

    # BaseMaterial3D::BILLBOARD_ENABLED (1) faces camera even looking straight down at feet,
    # while `apply_world_sprite_lighting!` shades the translucent glass & liquid with 3D scene lights!
    @world_sprite_mat = Alchemy.apply_world_sprite_lighting!(s, bound_orb_tex, glass: true, billboard_mode: 1_i64)

    # 3. Dynamic 3D `OmniLight3D` (`OrbVoiceLight`) illuminating surrounding surfaces in sync with `voice_glow`
    vlight = get_node_or_null("OrbVoiceLight").try(&.godot_as?(Godot::OmniLight3D))
    if vlight.nil? || !vlight.not_nil!.alive?
      vlight = Godot.create(Godot::OmniLight3D)
      vlight.set_name("OrbVoiceLight")
      add_child(vlight)
    end
    vl = vlight.not_nil!
    vl.set_position(Vector3.new(0.0_f32, ORB_RADIUS + 0.06_f32, 0.0_f32))
    vl.set_cull_mask(1048573_i64) # 0xFFFFF & ~2: lights world geometry & hands without self-blinding OrbWorldSprite
    vl.set_param(Godot::Light3D::Param::ParamRange, 3.0_f64)
    vl.set_param(Godot::Light3D::Param::ParamAttenuation, 1.10_f64)
    @orb_voice_light = vl
    sync_world_voice_light!
  end

  private def build_world_orb_shader_material : Godot::ShaderMaterial?
    return nil unless Godot::ResourceLoader.exists(ORB_SHADER_PATH)
    shader = Godot::ResourceLoader.load(ORB_SHADER_PATH).godot_as?(Godot::Shader)
    return nil unless shader && !shader.pointer.null? && shader.alive?

    mat = Godot::ShaderMaterial.create
    mat.set_shader(shader)
    mat.call("set_shader_parameter", "use_orb_textures", true)
    mat.call("set_shader_parameter", "use_mouth_cutout", false)
    mat.call("set_shader_parameter", "opaque_glass_body", true)

    if mt = (Alchemy.load_texture_safe(ORB_MASK_TEX) || Alchemy.load_texture_safe(ORB_MASK_LEGACY_TEX))
      mat.call("set_shader_parameter", "liquid_mask_tex", mt)
    end
    if ft = Alchemy.load_texture_safe(ORB_FACE_TEX)
      mat.call("set_shader_parameter", "face_tex", ft)
    end
    if et = Alchemy.potion_orb_eye_texture(@expression_fsm.current_frame_path)
      mat.call("set_shader_parameter", "eyes_tex", et)
      @last_bound_eyes_path = @expression_fsm.current_frame_path
    end

    # Exact calibration matching `res://scenes/potion_orb.tscn` (`719x695` scaled inside `272x246`)
    mat.call("set_shader_parameter", "cavity_center", Alchemy::ORB_CALIBRATED_CAVITY_CENTER)
    mat.call("set_shader_parameter", "cavity_radius", Alchemy::ORB_CALIBRATED_CAVITY_RADIUS)
    mat.call("set_shader_parameter", "cavity_half_width", Alchemy::ORB_CALIBRATED_CAVITY_HALF_WIDTH)
    mat.call("set_shader_parameter", "absorption_density", DEFAULT_ABSORPTION_DENSITY)
    mat.call("set_shader_parameter", "inner_glow", DEFAULT_INNER_GLOW)
    mat.call("set_shader_parameter", "wave_frequency", 12.0_f32)
    mat.call("set_shader_parameter", "wave_amplitude", 0.018_f32)
    mat.call("set_shader_parameter", "perspective_tilt", 0.051_f32)
    mat.call("set_shader_parameter", "foam_color", Color.new(0.925_f32, 0.992_f32, 0.961_f32, 1.0_f32))
    mat.call("set_shader_parameter", "foam_width", 0.013_f32)
    mat.call("set_shader_parameter", "meniscus_height", 0.032_f32)
    mat.call("set_shader_parameter", "bubble_scale", 14.0_f32)
    mat.call("set_shader_parameter", "bubble_amount", DEFAULT_BUBBLE_AMOUNT)
    mat.call("set_shader_parameter", "rim_color", Color.new(0.729_f32, 0.902_f32, 0.992_f32, 1.0_f32))
    mat.call("set_shader_parameter", "rim_power", 2.8_f32)
    mat.call("set_shader_parameter", "glass_specular", 0.55_f32)
    mat
  end

  private def sync_world_shader_uniforms!(snap : CrShader::Liquid::ShaderUniformSnapshot) : Void
    mat = @shader_mat
    return unless mat && !mat.pointer.null? && mat.alive?

    mat.call("set_shader_parameter", "back_opacity", snap.opacities.back_opacity)
    mat.call("set_shader_parameter", "liquid_opacity", snap.opacities.liquid_opacity)
    mat.call("set_shader_parameter", "face_opacity", snap.opacities.face_opacity)
    mat.call("set_shader_parameter", "eyes_opacity", snap.opacities.eyes_opacity)
    mat.call("set_shader_parameter", "glass_opacity", snap.opacities.glass_opacity)

    mat.call("set_shader_parameter", "container_tilt", @container_roll)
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
    mat.call("set_shader_parameter", "absorption_density", DEFAULT_ABSORPTION_DENSITY)
    mat.call("set_shader_parameter", "inner_glow", DEFAULT_INNER_GLOW)
    mat.call("set_shader_parameter", "bubble_amount", DEFAULT_BUBBLE_AMOUNT)
    @current_voice_glow = resolve_world_voice_glow
    mat.call("set_shader_parameter", "voice_glow", @current_voice_glow)
    mat.call("set_shader_parameter", "use_integrated_phase", true)
    mat.call("set_shader_parameter", "integrated_phase", Vector3.new(snap.bubble_phase, snap.wave_phase, snap.swirl_phase))
    # Subtle ambient slosh when filled so liquid visibly breathes even while resting on a table/floor
    idle_slosh = snap.fill_amount > 0.01_f32 ? 0.16_f32 : 0.0_f32
    mat.call("set_shader_parameter", "auto_slosh", idle_slosh)
    sync_world_eyes_parameters!
    sync_world_voice_light!
  end

  private def sync_world_eyes_parameters! : Void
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

  private def sync_world_voice_light! : Void
    vg = @current_voice_glow.clamp(0.0_f32, 2.0_f32)
    if (wmat = @world_sprite_mat) && !wmat.pointer.null? && wmat.alive?
      wmat.call("set_shader_parameter", "emission_strength", vg > 0.01_f32 ? vg * 1.35_f32 : 0.0_f32)
    end
    return unless (vl = @orb_voice_light) && !vl.pointer.null? && vl.alive?
    if vg > 0.01_f32
      vl.set_visible(true)
      vl.set_param(Godot::Light3D::Param::ParamEnergy, (vg * 1.45_f32).to_f64)
      tint = if @fill_amount > 0.02_f32
               Color.new(
                 (@liquid_color.r.to_f32 * 0.65_f32 + 0.35_f32).clamp(0.0_f32, 1.0_f32),
                 (@liquid_color.g.to_f32 * 0.65_f32 + 0.35_f32).clamp(0.0_f32, 1.0_f32),
                 (@liquid_color.b.to_f32 * 0.65_f32 + 0.35_f32).clamp(0.0_f32, 1.0_f32),
                 1.0_f32
               )
             else
               Color.new(0.73_f32, 0.90_f32, 0.99_f32, 1.0_f32)
             end
      vl.set_color(tint)
    else
      vl.set_param(Godot::Light3D::Param::ParamEnergy, 0.0_f64)
      vl.set_visible(false)
    end
  end

  private def to_rgba(c : Color) : CrShader::Liquid::RgbaColor
    CrShader::Liquid::RgbaColor.new(c.r.to_f32, c.g.to_f32, c.b.to_f32, c.a.to_f32)
  end

  private def from_rgba(c : CrShader::Liquid::RgbaColor) : Color
    Color.new(c.r, c.g, c.b, c.a)
  end
end
