# ==============================================================================
# Physical 3D World Items — Flat-Sprite `WorldIngredient` & `WorldPotionOrb`
# ==============================================================================
# Physics Layers (from `project.godot`):
#   Layer 1 (bit 0 =  1): Level
#   Layer 2 (bit 1 =  2): Player
#   Layer 3 (bit 2 =  4): Destroyable
#   Layer 4 (bit 3 =  8): Item
#   Layer 5 (bit 4 = 16): Interactable
# World items reside on Layer 4 | Layer 5 (24_u32) and collide against
# Layer 1 | Layer 4 (9_u32) so they rest/tumble physically on floors, tables,
# and other items while `SUCC`'s `InteractRay` detects them without player hull snagging.

module Alchemy
  ITEM_COLLISION_LAYER = 24_u32 # Item (8) | Interactable (16)
  ITEM_COLLISION_MASK  =  9_u32 # Level (1) | Item (8)
  INTERACT_RAY_MASK    = 25_u32 # Level (1) | Item (8) | Interactable (16)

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
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  def _ready : Void
    configure_physics_body!
    rebuild_visuals!
    set_freeze_enabled(Godot.editor_hint?) unless @pointer.null? || !alive?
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
    set_collision_layer(Alchemy::ITEM_COLLISION_LAYER)
    set_collision_mask(Alchemy::ITEM_COLLISION_MASK)
    set_mass(0.35_f64)
    set_linear_damp(0.85_f64)
    set_angular_damp(1.6_f64)
    set_use_continuous_collision_detection(true)
  end

  def rebuild_visuals! : Void
    return if @pointer.null? || !alive?
    spec = resolved_spec
    ext = spec.world_size.clamp(0.10_f32, 1.50_f32)

    col_node = get_node_or_null("ItemCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if col_node.nil? || !col_node.not_nil!.alive?
      col_node = Godot.create(Godot::CollisionShape3D)
      col_node.set_name("ItemCollider")
      add_child(col_node)
    end
    box = Godot::BoxShape3D.create
    box.size = Vector3.new(ext, ext, Math.max(ext * 0.35_f32, 0.08_f32))
    col_node.not_nil!.set_shape(box)
    col_node.not_nil!.set_position(Vector3.new(0.0_f32, ext * 0.5_f32, 0.0_f32))

    spr = get_node_or_null("FlatSprite").try(&.godot_as?(Godot::Sprite3D))
    if spr.nil? || !spr.not_nil!.alive?
      spr = Godot.create(Godot::Sprite3D)
      spr.set_name("FlatSprite")
      add_child(spr)
    end

    s = spr.not_nil!
    s.set_position(Vector3.new(0.0_f32, ext * 0.5_f32, 0.0_f32))
    s.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagDoubleSided, true)
    s.set_alpha_cut_mode(Godot::SpriteBase3D::AlphaCutMode::AlphaCutDiscard)
    s.call("set_texture_filter", 0_i64) # TEXTURE_FILTER_NEAREST
    # BILLBOARD_FIXED_Y (2) keeps the flat sprite upright in 3D space; 0 = pure flat card
    s.call("set_billboard_mode", @billboard_sprite ? 2_i64 : 0_i64)

    list = IngredientList.load_master
    tex = list.find(@ingredient_id).try(&.effective_texture) ||
          Alchemy.load_default_texture_for(spec.id) ||
          Alchemy::PlaceholderTextures.for_color(spec.id, spec.color, 32)
    if t = tex
      s.set_texture(t)
      max_dim = Math.max(Math.max(t.get_width.to_f32, t.get_height.to_f32), 1.0_f32)
      s.call("set_pixel_size", (ext / max_dim).to_f64)
    end
  end
end

@[Tool]
node WorldPotionOrb < RigidBody3D do
  ORB_RADIUS          = 0.19_f32
  ORB_VIEWPORT_WIDTH  = 189_i32
  ORB_VIEWPORT_HEIGHT = 139_i32

  ORB_SHADER_PATH = "res://shaders/potion_orb.gdshader"
  ORB_BACK_TEX    = "res://textures/potion_orb/back.png"
  ORB_MASK_TEX    = "res://textures/potion_orb/liquid_mask.png"
  ORB_FACE_TEX    = "res://textures/potion_orb/face.png"
  ORB_EYES_TEX    = "res://textures/potion_orb/eyes.png"

  # Default layer opacities & optical parameters matching `res://scenes/potion_orb.tscn`
  DEFAULT_BACK_OPACITY       = 0.38_f32
  DEFAULT_LIQUID_OPACITY     = 0.82_f32
  DEFAULT_FACE_OPACITY       = 0.70_f32
  DEFAULT_EYES_OPACITY       = 1.00_f32
  DEFAULT_GLASS_OPACITY      = 0.22_f32
  DEFAULT_ABSORPTION_DENSITY = 0.70_f32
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

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  property recipe_book_override : RecipeBook? = nil
  property ingredient_list_override : IngredientList? = nil
  getter last_reaction : Alchemy::ReactionKind = Alchemy::ReactionKind::None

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

  @prev_linear_vel : Vector3 = Vector3.zero
  @has_prev_physics : Bool = false
  @prev_physics_vel : Vector3 = Vector3.zero
  @has_prev_physics_vel : Bool = false
  @container_roll : Float32 = 0.0_f32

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
      swirl_phase: @liquid_state.swirl_phase
    )
  end

  def apply_snapshot!(snap : Alchemy::OrbBrewSnapshot) : Void
    @brew_snapshot = snap
    @has_explicit_snapshot = true
    @last_reaction = Alchemy::ReactionKind::None
    @fill_amount = snap.fill_amount
    @liquid_color = snap.liquid_color
    @initial_substance_id = snap.current_substance_id || ""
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
    @prev_physics_vel = lin_vel
    @has_prev_physics_vel = true
    @prev_linear_vel = lin_vel * 0.65_f32
    @has_prev_physics = true
  end

  def _ready : Void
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

    vel_now = get_linear_velocity
    if @has_prev_physics_vel && get_contact_count > 0_i64
      expected_free_vel = @prev_physics_vel + Vector3.new(0.0_f32, -9.8_f32 * dt, 0.0_f32)
      impact_dv = (vel_now - expected_free_vel).length
      if impact_dv > 0.25_f32
        handle_collision_impact!(impact_dv)
      end
    end
    @prev_physics_vel = vel_now
    @has_prev_physics_vel = true
  end

  # Evaluates a physical collision of magnitude `impact_speed` (`|Δv|` in `m/s`).
  # Always sloshes the liquid; when `impact_speed >= @min_mix_impact_speed` and the orb has
  # unmixed `pending_ingredients`, completes the mix via `RecipeBook#evaluate_mix`.
  def handle_collision_impact!(impact_speed : Float32) : Bool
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

    if impact_speed < @min_mix_impact_speed || base.pending_ingredients.empty?
      if !@pointer.null? && alive?
        sync_world_shader_uniforms!(@liquid_state.snapshot)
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
      return true
    when Alchemy::MixOutcomeKind::AnonymousStage
      @liquid_state.liquid_color = @liquid_state.ingredient_color
      @liquid_color = from_rgba(@liquid_state.liquid_color)
      finalize_collision_substance!(outcome.substance_id)
      return true
    end

    false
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

    if !@pointer.null? && alive?
      sync_world_shader_uniforms!(@liquid_state.snapshot)
      emit(recipe_mixed, substance_id)
    end
  end

  def trigger_world_explosion! : Void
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

    if !@pointer.null? && alive?
      recoil_vel = get_linear_velocity + Vector3.new(0.0_f32, 5.5_f32, 0.0_f32)
      set_linear_velocity(recoil_vel)
      @prev_physics_vel = recoil_vel

      if is_inside_tree && (tree = get_tree) && !tree.pointer.null? && tree.alive?
        if (scene = tree.get_current_scene) && !scene.pointer.null? && scene.alive?
          blast_origin = global_position + Vector3.new(0.0_f32, ORB_RADIUS, 0.0_f32)
          rad = Math.max(@explosion_blast_radius, 0.5_f32)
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

  def configure_physics_body! : Void
    return if @pointer.null? || !alive?
    set_collision_layer(Alchemy::ITEM_COLLISION_LAYER)
    set_collision_mask(Alchemy::ITEM_COLLISION_MASK)
    set_mass(0.65_f64)
    set_linear_damp(0.75_f64)
    set_angular_damp(1.8_f64)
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

    # 1. Dedicated `189x139` `SubViewport` rendering the exact same `potion_orb.gdshader`
    #    stack (`back.png`, `liquid_mask.png`, OKLab liquid + meniscus + bubbles, `face.png`,
    #    `eyes.png`, Fresnel glass sheen) as the held `PotionOrb`!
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
    vp.set_default_canvas_item_texture_filter(Godot::Viewport::DefaultCanvasItemTextureFilter::DefaultCanvasItemTextureFilterNearest)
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
    s2.call("set_texture_filter", 1_i64) # CanvasItem::TEXTURE_FILTER_NEAREST
    @orb_sprite_2d = s2

    if Godot::ResourceLoader.exists(ORB_BACK_TEX)
      if back_tex = Godot::ResourceLoader.load(ORB_BACK_TEX).godot_as?(Godot::Texture2D)
        s2.set_texture(back_tex)
      end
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
    s.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagTransparent, true)
    s.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagShaded, false)
    s.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagDoubleSided, true)
    s.set_alpha_cut_mode(Godot::SpriteBase3D::AlphaCutMode::AlphaCutDisabled)
    s.call("set_texture_filter", 0_i64) # BaseMaterial3D::TEXTURE_FILTER_NEAREST
    s.call("set_billboard_mode", 1_i64) # BaseMaterial3D::BILLBOARD_ENABLED (faces camera even looking straight down at feet!)

    vp_tex = vp.get_texture
    if !vp_tex.pointer.null? && vp_tex.alive?
      s.set_texture(vp_tex)
      # In the 189x139 orb canvas, `cavity_radius = 0.285` (~64% of canvas height = outer glass globe);
      # scaling full canvas height to `ORB_RADIUS * 2.85` matches the visible glass globe to `2 * ORB_RADIUS` (0.38m).
      px_sz = (ORB_RADIUS * 2.85_f32) / ORB_VIEWPORT_HEIGHT.to_f32
      s.call("set_pixel_size", px_sz.to_f64)
    elsif ptex = Alchemy::PlaceholderTextures.for_color("world_orb", @liquid_color, 32)
      s.set_texture(ptex)
      s.call("set_pixel_size", ((ORB_RADIUS * 2.0_f32) / 32.0_f32).to_f64)
    end
  end

  private def build_world_orb_shader_material : Godot::ShaderMaterial?
    return nil unless Godot::ResourceLoader.exists(ORB_SHADER_PATH)
    shader = Godot::ResourceLoader.load(ORB_SHADER_PATH).godot_as?(Godot::Shader)
    return nil unless shader && !shader.pointer.null? && shader.alive?

    mat = Godot::ShaderMaterial.create
    mat.set_shader(shader)
    mat.call("set_shader_parameter", "use_orb_textures", true)

    if Godot::ResourceLoader.exists(ORB_BACK_TEX)
      if bt = Godot::ResourceLoader.load(ORB_BACK_TEX).godot_as?(Godot::Texture2D)
        mat.call("set_shader_parameter", "back_tex", bt)
      end
    end
    if Godot::ResourceLoader.exists(ORB_MASK_TEX)
      if mt = Godot::ResourceLoader.load(ORB_MASK_TEX).godot_as?(Godot::Texture2D)
        mat.call("set_shader_parameter", "liquid_mask_tex", mt)
      end
    end
    if Godot::ResourceLoader.exists(ORB_FACE_TEX)
      if ft = Godot::ResourceLoader.load(ORB_FACE_TEX).godot_as?(Godot::Texture2D)
        mat.call("set_shader_parameter", "face_tex", ft)
      end
    end
    if Godot::ResourceLoader.exists(ORB_EYES_TEX)
      if et = Godot::ResourceLoader.load(ORB_EYES_TEX).godot_as?(Godot::Texture2D)
        mat.call("set_shader_parameter", "eyes_tex", et)
      end
    end

    # Exact calibration matching `res://scenes/potion_orb.tscn`
    mat.call("set_shader_parameter", "cavity_center", Vector2.new(0.505_f32, 0.46_f32))
    mat.call("set_shader_parameter", "cavity_radius", 0.285_f32)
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
    mat.call("set_shader_parameter", "use_integrated_phase", true)
    mat.call("set_shader_parameter", "integrated_phase", Vector3.new(snap.bubble_phase, snap.wave_phase, snap.swirl_phase))
    # Subtle ambient slosh when filled so liquid visibly breathes even while resting on a table/floor
    idle_slosh = snap.fill_amount > 0.01_f32 ? 0.16_f32 : 0.0_f32
    mat.call("set_shader_parameter", "auto_slosh", idle_slosh)
  end

  private def to_rgba(c : Color) : CrShader::Liquid::RgbaColor
    CrShader::Liquid::RgbaColor.new(c.r.to_f32, c.g.to_f32, c.b.to_f32, c.a.to_f32)
  end

  private def from_rgba(c : CrShader::Liquid::RgbaColor) : Color
    Color.new(c.r, c.g, c.b, c.a)
  end
end
