# ==============================================================================
# Plant Cultivation Entities — `WorldSeed`, `PlantYieldSlot`, & `PlantPot`
# ==============================================================================
# - `WorldSeed < RigidBody3D`: Physical 3D non-ingredient seed pickup/throw item
#   (`greenleaf_seed`, `honeyfrond_seed`, `babydrake`, `demonseed`). Cannot be
#   fed into `PotionOrb`; planted by placing/clicking or tossing into `PlantPot`.
# - `PlantYieldSlot < StaticBody3D`: Individual yielded ingredient growing
#   tangentially off the mature `vine2.png` central stalk.
# - `PlantPot < StaticBody3D`: TrenchBroom `plant_pot` point entity with built-in
#   3D clay pot & dark soil mesh, 2-minute (`120s`) `vine0 -> vine1 -> vine2`
#   growth, indestructible perennial regrowth (`Greenleaf x4`, `Honeyfrond x2`),
#   and single-harvest plant destruction (`Mandrake x1`, `Demonweed x1`).

module Alchemy
  INTERACTABLE_COLLISION_LAYER = 16_u32 # Physics Layer 5: Interactable

  struct VineGrowthVisualState
    getter stage : Int32
    getter height_scale : Float32

    def initialize(@stage : Int32, @height_scale : Float32)
    end
  end

  struct VineYieldPlacement
    getter offset : Godot::Vector3
    getter tilt_z_rad : Float32
    getter item_size : Float32

    def initialize(@offset : Godot::Vector3, @tilt_z_rad : Float32, @item_size : Float32)
    end
  end

  # Maps normalized growth `progress` (`0.0..1.0` over 120s) to `vine0 -> vine1 -> vine2`
  # and a smooth upward growth scale factor.
  def self.compute_vine_stage_and_scale(progress : Float32) : VineGrowthVisualState
    p = progress.clamp(0.0_f32, 1.0_f32)
    if p < 0.34_f32
      u = (p / 0.34_f32).clamp(0.0_f32, 1.0_f32)
      smooth = u * u * (3.0_f32 - 2.0_f32 * u)
      VineGrowthVisualState.new(0, 0.38_f32 + 0.34_f32 * smooth)
    elsif p < 0.68_f32
      u = ((p - 0.34_f32) / 0.34_f32).clamp(0.0_f32, 1.0_f32)
      smooth = u * u * (3.0_f32 - 2.0_f32 * u)
      VineGrowthVisualState.new(1, 0.68_f32 + 0.24_f32 * smooth)
    else
      u = ((p - 0.68_f32) / 0.32_f32).clamp(0.0_f32, 1.0_f32)
      smooth = u * u * (3.0_f32 - 2.0_f32 * u)
      VineGrowthVisualState.new(2, 0.84_f32 + 0.16_f32 * smooth)
    end
  end

  # Computes tangent-plane placements relative to the soil center `(0, SOIL_SURFACE_Y, 0)`
  # so yielded ingredients sprout tangentially off the central `vine2.png` stalk.
  def self.compute_tangent_yield_layout(
    yield_count : Int32,
    vine_height : Float32 = 0.72_f32,
  ) : ::Array(VineYieldPlacement)
    count = yield_count.clamp(1, 16)
    vh = Math.max(vine_height, 0.25_f32)
    out = [] of VineYieldPlacement

    case count
    when 1
      out << VineYieldPlacement.new(
        offset: Godot::Vector3.new(0.030_f32, vh * 0.64_f32, 0.030_f32),
        tilt_z_rad: -0.18_f32,
        item_size: 0.27_f32
      )
    when 2
      out << VineYieldPlacement.new(
        offset: Godot::Vector3.new(-0.125_f32, vh * 0.46_f32, 0.030_f32),
        tilt_z_rad: 0.38_f32,
        item_size: 0.25_f32
      )
      out << VineYieldPlacement.new(
        offset: Godot::Vector3.new(0.115_f32, vh * 0.72_f32, 0.030_f32),
        tilt_z_rad: -0.38_f32,
        item_size: 0.25_f32
      )
    when 4
      out << VineYieldPlacement.new(
        offset: Godot::Vector3.new(-0.135_f32, vh * 0.30_f32, 0.030_f32),
        tilt_z_rad: 0.44_f32,
        item_size: 0.22_f32
      )
      out << VineYieldPlacement.new(
        offset: Godot::Vector3.new(0.130_f32, vh * 0.47_f32, 0.030_f32),
        tilt_z_rad: -0.44_f32,
        item_size: 0.22_f32
      )
      out << VineYieldPlacement.new(
        offset: Godot::Vector3.new(-0.115_f32, vh * 0.64_f32, 0.030_f32),
        tilt_z_rad: 0.40_f32,
        item_size: 0.21_f32
      )
      out << VineYieldPlacement.new(
        offset: Godot::Vector3.new(0.100_f32, vh * 0.80_f32, 0.030_f32),
        tilt_z_rad: -0.36_f32,
        item_size: 0.20_f32
      )
    else
      count.times do |idx|
        frac = count == 1 ? 0.62_f32 : (0.28_f32 + 0.54_f32 * (idx.to_f32 / (count - 1).to_f32))
        side_sign = idx.even? ? -1.0_f32 : 1.0_f32
        taper = 1.0_f32 - 0.26_f32 * frac
        out << VineYieldPlacement.new(
          offset: Godot::Vector3.new(side_sign * 0.135_f32 * taper, vh * frac, 0.030_f32),
          tilt_z_rad: -side_sign * 0.40_f32,
          item_size: 0.21_f32
        )
      end
    end

    out
  end
end

# ==============================================================================
# WorldSeed — Physical 3D Seed Item (`seed_*` FGD Point Entities & Thrown Seeds)
# ==============================================================================
@[Tool]
node WorldSeed < RigidBody3D do
  @[Export]
  property seed_id : String = "greenleaf_seed"

  def seed_id=(val : String)
    clean = Alchemy.normalize_ingredient_id(val)
    @seed_id = clean.empty? ? "greenleaf_seed" : clean
    rebuild_visuals! if !@pointer.null? && alive? && is_inside_tree
  end

  @[Export]
  property billboard_sprite : Bool = true

  @[Export]
  property attach_to : String = ""

  @[Export(range: 0.0_f32..30.0_f32, step: 0.5_f32)]
  property surface_friction_drag : Float32 = 4.0_f32

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  @@active_world_seeds : ::Array(WorldSeed) = [] of WorldSeed
  @@seed_registry_hooked : Bool = false

  def self.active_world_seeds : ::Array(WorldSeed)
    @@active_world_seeds.reject! { |s| s.pointer.null? || !s.alive? || s.is_queued_for_deletion }
    @@active_world_seeds
  end

  def self.register_world_seed!(seed : WorldSeed) : Void
    return if seed.pointer.null? || !seed.alive?
    unless @@seed_registry_hooked
      @@seed_registry_hooked = true
      Godot::Bridge.register_shutdown_callback { @@active_world_seeds.clear }
    end
    unless @@active_world_seeds.any? { |s| s.pointer == seed.pointer }
      @@active_world_seeds << seed
    end
  end

  def self.unregister_world_seed!(seed : WorldSeed) : Void
    ptr = seed.pointer
    @@active_world_seeds.reject! { |s| s.same?(seed) || (!ptr.null? && s.pointer == ptr) }
  end

  def _enter_tree : Void
    WorldSeed.register_world_seed!(self)
  end

  def _exit_tree : Void
    WorldSeed.unregister_world_seed!(self)
  end

  def _ready : Void
    WorldSeed.register_world_seed!(self)
    configure_physics_body!
    rebuild_visuals! unless Helpers.scene_authoring_mode?(self)
    if !@pointer.null? && alive?
      set_freeze_enabled(Godot.editor_hint?)
      set_physics_process(!Godot.editor_hint?)
    end
  end

  def _physics_process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0001_f32

    if get_contact_count > 0_i64 && @surface_friction_drag > 0.0_f32
      cur_v = get_linear_velocity
      if cur_v.length < 1.35_f32 && cur_v.y.abs < 0.25_f32
        clamped_dt = Math.min(dt, 0.05_f32)
        drag = Math.exp(-@surface_friction_drag.clamp(0.0_f32, 30.0_f32) * clamped_dt).to_f32
        vx = cur_v.x * drag
        vz = cur_v.z * drag
        if (vx * vx + vz * vz) < 0.0016_f32 && cur_v.y.abs < 0.20_f32
          vx = 0.0_f32
          vz = 0.0_f32
        end
        set_linear_velocity(Godot::Vector3.new(vx, cur_v.y, vz))
        ang_drag = Math.exp(-(@surface_friction_drag * 1.4_f32).clamp(0.0_f32, 42.0_f32) * clamped_dt).to_f32
        ang_v = get_angular_velocity * ang_drag
        ang_v = Godot::Vector3.zero if ang_v.length_squared < 0.0025_f32
        set_angular_velocity(ang_v)
      end
    end
  end

  def _func_godot_apply_properties(props : Godot::Dictionary) : Void
    @func_godot_properties = props
    if props.has_key?("seed_id")
      sid = Alchemy.normalize_ingredient_id((props["seed_id"].as_s rescue ""))
      @seed_id = sid unless sid.empty?
    end
    if props.has_key?("name")
      nm = (props["name"].as_s rescue "").strip
      set_name(nm) if !nm.empty? && !@pointer.null? && alive?
    end
    if props.has_key?("attach_to")
      @attach_to = (props["attach_to"].as_s rescue "").strip
      set_meta(Attachment::META_KEY, @attach_to) if !@attach_to.empty? && !@pointer.null? && alive?
    end
    Helpers.apply_point_entity_angles!(self, props) if !@pointer.null? && alive?
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    configure_physics_body!
    rebuild_visuals! unless Helpers.scene_authoring_mode?(self)
  end

  def configure_physics_body! : Void
    return if @pointer.null? || !alive?
    set_collision_layer(Alchemy::ITEM_COLLISION_LAYER)
    set_collision_mask(Alchemy::ITEM_COLLISION_MASK)
    set_physics_material_override(
      Alchemy.build_item_physics_material(
        friction: 0.95_f64,
        bounce: 0.36_f64,
        rough: false,
        absorbent: false
      )
    )
    set_mass(0.24_f64)
    set_linear_damp(0.55_f64)
    set_angular_damp(3.8_f64)
    set_use_continuous_collision_detection(true)
    set_contact_monitor(true)
    set_max_contacts_reported(4_i64)
  end

  def resolved_plant_spec : Alchemy::PlantSpec
    list = PlantList.load_master
    list.find_any_spec(@seed_id) || Alchemy.starter_plant_specs.first
  end

  def collider_radius : Float32
    ext = resolved_plant_spec.seed_world_size.clamp(0.12_f32, 1.20_f32)
    Math.max(ext * 0.54_f32, 0.11_f32)
  end

  def rebuild_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    pspec = resolved_plant_spec
    ext = pspec.seed_world_size.clamp(0.12_f32, 1.20_f32)
    col_rad = Math.max(ext * 0.54_f32, 0.11_f32)

    col = get_node_or_null("SeedCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if col.nil? || !col.not_nil!.alive?
      col = Godot.create(Godot::CollisionShape3D)
      col.set_name("SeedCollider")
      add_child(col)
    end
    sph = Godot::SphereShape3D.create
    sph.radius = col_rad.to_f64
    col.not_nil!.set_shape(sph)
    col.not_nil!.set_position(Godot::Vector3.new(0.0_f32, col_rad, 0.0_f32))
    set_center_of_mass_mode(Godot::RigidBody3D::CenterOfMassMode::CenterOfMassModeCustom)
    set_center_of_mass(Godot::Vector3.new(0.0_f32, col_rad, 0.0_f32))

    spr = get_node_or_null("SeedSprite").try(&.godot_as?(Godot::Sprite3D))
    if spr.nil? || !spr.not_nil!.alive?
      spr = Godot.create(Godot::Sprite3D)
      spr.set_name("SeedSprite")
      add_child(spr)
    end
    s = spr.not_nil!
    s.set_position(Godot::Vector3.new(0.0_f32, col_rad, 0.0_f32))
    bboard_mode = @billboard_sprite ? 2_i64 : 0_i64

    pdef = PlantList.load_master.find_any(@seed_id)
    tex = pdef ? pdef.effective_seed_texture : Alchemy.load_default_seed_texture_for(pspec.seed_id)
    tex ||= Alchemy::PlaceholderTextures.for_color(pspec.seed_id, pspec.seed_color)
    if t = tex
      s.set_texture(t)
      max_dim = Math.max(Math.max(t.get_width.to_f32, t.get_height.to_f32), 1.0_f32)
      s.call("set_pixel_size", (ext / max_dim).to_f64)
    end
    Alchemy.apply_world_sprite_lighting!(s, tex, glass: false, billboard_mode: bboard_mode)
  end
end

# ==============================================================================
# PlantYieldSlot — Harvestable Ingredient Attached to the Mature Tangent Vine
# ==============================================================================
node PlantYieldSlot < StaticBody3D do
  property slot_index : Int32 = 0
  property ingredient_id : String = "greenleaf"
  getter? picked : Bool = false

  @owner_pot : PlantPot? = nil
  @collider : Godot::CollisionShape3D? = nil
  @sprite : Godot::Sprite3D? = nil

  def owner_pot : PlantPot?
    @owner_pot
  end

  def bind_owner_pot!(pot : PlantPot, index : Int32, ing_id : String, placement : Alchemy::VineYieldPlacement) : Void
    @owner_pot = pot
    @slot_index = index
    @ingredient_id = ing_id
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    set_position(placement.offset)
    set_rotation(Godot::Vector3.new(0.0_f32, 0.0_f32, placement.tilt_z_rad))

    col = @collider || get_node_or_null("YieldCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if col.nil? || !col.not_nil!.alive?
      col = Godot.create(Godot::CollisionShape3D)
      col.set_name("YieldCollider")
      add_child(col)
    end
    c = col.not_nil!
    sph = Godot::SphereShape3D.create
    sph.radius = Math.max(placement.item_size * 0.52_f32, 0.08_f32)
    c.set_shape(sph)
    @collider = c

    spr = @sprite || get_node_or_null("YieldSprite").try(&.godot_as?(Godot::Sprite3D))
    if spr.nil? || !spr.not_nil!.alive?
      spr = Godot.create(Godot::Sprite3D)
      spr.set_name("YieldSprite")
      add_child(spr)
    end
    s = spr.not_nil!
    @sprite = s

    ing_list = IngredientList.load_master
    ing_def = ing_list.find(ing_id)
    tex = ing_def ? ing_def.effective_texture : Alchemy.load_default_texture_for(ing_id)
    if (t = tex) && !t.pointer.null? && t.alive?
      s.set_texture(t)
      max_dim = Math.max(Math.max(t.get_width.to_f32, t.get_height.to_f32), 1.0_f32)
      s.call("set_pixel_size", (placement.item_size / max_dim).to_f64)
    end
    # No independent billboard (`billboard_mode = 0`) because parent `VineTangentRig`
    # rotates around +Y to face the camera while preserving `tilt_z_rad` tangent roll!
    Alchemy.apply_world_sprite_lighting!(s, tex, glass: false, billboard_mode: 0_i64)
  end

  def apply_harvestable_state!(is_mature : Bool, is_picked : Bool) : Void
    @picked = is_picked
    active = is_mature && !is_picked
    return if @pointer.null? || !alive?
    set_visible(active)
    set_collision_layer(active ? Alchemy::INTERACTABLE_COLLISION_LAYER : 0_u32)
    set_collision_mask(0_u32)
    if (c = @collider) && !c.pointer.null? && c.alive?
      c.set_disabled(!active)
    end
  end
end

# ==============================================================================
# PlantPot — `plant_pot` TrenchBroom Point Entity & 2-Minute Vine Cultivator
# ==============================================================================
@[Tool]
node PlantPot < StaticBody3D do
  POT_HEIGHT     = 0.30_f32
  SOIL_SURFACE_Y = 0.285_f32

  POT_BODY_NAME        = "PotBodyMesh"
  POT_RIM_NAME         = "PotRimMesh"
  POT_SOIL_NAME        = "PotSoilMesh"
  POT_COLLIDER_NAME    = "PotCollider"
  SEED_CATCH_AREA_NAME = "SeedCatchArea"
  VINE_SPRITE_NAME     = "VineSprite"
  TANGENT_RIG_NAME     = "VineTangentRig"

  signal seed_planted(plant_id : String, seed_id : String)
  signal growth_stage_changed(stage : Int64)
  signal plant_matured(plant_id : String, yield_count : Int64)
  signal yield_harvested(ingredient_id : String, remaining_count : Int64)
  signal plant_regrowing(plant_id : String, regrow_cycle : Int64)
  signal plant_destroyed(plant_id : String)

  @[Export]
  property initial_plant_id : String = ""

  @[Export]
  property start_grown : Bool = false

  @[Export(range: -1.0_f32..600.0_f32, step: 1.0_f32)]
  property grow_duration_override : Float32 = -1.0_f32

  @[Export(range: 0.30_f32..1.80_f32, step: 0.02_f32)]
  property vine_height : Float32 = 0.72_f32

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

  getter planted_spec : Alchemy::PlantSpec? = nil
  getter growth_elapsed : Float32 = 0.0_f32
  getter current_vine_stage : Int32 = -1
  getter current_vine_scale : Float32 = 0.0_f32
  getter regrow_cycles : Int32 = 0
  getter picked_flags : ::Array(Bool) = [] of Bool

  property plant_list_override : PlantList? = nil
  property ingredient_list_override : IngredientList? = nil

  @was_mature : Bool = false
  @vine_sprite : Godot::Sprite3D? = nil
  @tangent_rig : Godot::Node3D? = nil
  @seed_catch_area : Godot::Area3D? = nil
  @yield_slots : ::Array(PlantYieldSlot) = [] of PlantYieldSlot

  def empty? : Bool
    @planted_spec.nil?
  end

  def planted? : Bool
    !@planted_spec.nil?
  end

  def effective_grow_duration : Float32
    if @grow_duration_override > 0.05_f32
      @grow_duration_override
    elsif ps = @planted_spec
      Math.max(ps.grow_duration_sec, 0.10_f32)
    else
      Alchemy::DEFAULT_PLANT_GROW_SEC
    end
  end

  def growth_progress : Float32
    return 0.0_f32 unless @planted_spec
    (@growth_elapsed / effective_grow_duration).clamp(0.0_f32, 1.0_f32)
  end

  def mature? : Bool
    !@planted_spec.nil? && @growth_elapsed + 1e-4_f32 >= effective_grow_duration
  end

  def remaining_yield_count : Int32
    return 0 unless mature?
    @picked_flags.count { |picked| !picked }
  end

  def yield_slots : ::Array(PlantYieldSlot)
    @yield_slots
  end

  def _ready : Void
    set_meta(Attachment::META_KEY, @attach_to) if !@attach_to.empty? && !@pointer.null? && alive?
    configure_pot_physics!
    if !Helpers.scene_authoring_mode?(self)
      build_pot_visuals_and_catch_area!
      if !@initial_plant_id.strip.empty? && @planted_spec.nil?
        if plant_seed!(@initial_plant_id) && @start_grown
          @growth_elapsed = effective_grow_duration
          @was_mature = true
          refresh_vine_and_yield_visuals!(force_texture: true)
        end
      else
        refresh_vine_and_yield_visuals!(force_texture: true)
      end
    end

    if !@pointer.null? && alive? && !Helpers.scene_authoring_mode?(self) && !Godot.editor_hint?
      set_process(true)
      set_physics_process(true)
    else
      set_process(false)
      set_physics_process(false)
    end
  end

  def _func_godot_apply_properties(props : Godot::Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props) if !@pointer.null? && alive?
    if props.has_key?("initial_plant_id")
      @initial_plant_id = (props["initial_plant_id"].as_s rescue "").strip
    end
    if props.has_key?("start_grown")
      @start_grown = Helpers.parse_bool(props["start_grown"], @start_grown)
    end
    if props.has_key?("grow_duration_override")
      @grow_duration_override = Helpers.parse_float(props["grow_duration_override"], @grow_duration_override)
    end
    if props.has_key?("attach_to")
      @attach_to = Attachment.apply_property(self, props)
    end
    Helpers.apply_point_entity_angles!(self, props) if !@pointer.null? && alive?
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    configure_pot_physics!
    if Helpers.scene_authoring_mode?(self)
      cleanup_transient_children_for_pack!
    else
      build_pot_visuals_and_catch_area!
      refresh_vine_and_yield_visuals!(force_texture: true)
    end
  end

  # Plants `seed_or_plant_id` (or `PlantSpec`) into this pot if currently empty.
  # Returns `false` if already planted or if `seed_or_plant_id` is not a registered plant/seed.
  def plant_seed!(seed_or_plant_id : String) : Bool
    return false unless empty?
    plist = @plant_list_override || PlantList.load_master
    if spec = plist.find_any_spec(seed_or_plant_id)
      plant_seed!(spec)
    else
      false
    end
  end

  def plant_seed!(spec : Alchemy::PlantSpec) : Bool
    return false unless empty?
    @planted_spec = spec
    @growth_elapsed = 0.0_f32
    @was_mature = false
    @regrow_cycles = 0
    @picked_flags = ::Array(Bool).new(spec.yield_count.clamp(1, 16), false)
    @current_vine_stage = -1

    rebuild_yield_slot_nodes!(spec)
    refresh_vine_and_yield_visuals!(force_texture: true)

    if !@pointer.null? && alive?
      emit(seed_planted, spec.id, spec.seed_id)
    end
    true
  end

  # Consumes a physical 3D `WorldSeed` dropped or tossed into the pot bowl when empty.
  def try_consume_world_seed!(world_seed : WorldSeed) : Bool
    return false unless empty?
    return false if !Godot::Bridge.init_done? ? false : (world_seed.pointer.null? || !world_seed.alive? || world_seed.is_queued_for_deletion)
    pspec = world_seed.resolved_plant_spec
    return false unless plant_seed!(pspec)
    if Godot::Bridge.init_done? && !world_seed.pointer.null? && world_seed.alive?
      world_seed.queue_free
    end
    true
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0_f32
    step_growth!(dt)
    orient_tangent_rig_to_camera!
  end

  def _physics_process(_delta : Float64) : Void
    return if Godot.editor_hint?
    return unless empty?
    scan_entering_world_seeds!
  end

  # Deterministic simulation tick callable directly in headless unit specs & Godot runtime.
  def step_growth!(dt : Float32) : Void
    return if dt <= 0.0_f32
    return unless spec = @planted_spec

    dur = effective_grow_duration
    if @growth_elapsed < dur
      @growth_elapsed = Math.min(dur, @growth_elapsed + dt)
    end

    vis = Alchemy.compute_vine_stage_and_scale(growth_progress)
    stage_changed = (vis.stage != @current_vine_stage)
    @current_vine_stage = vis.stage
    @current_vine_scale = vis.height_scale

    if stage_changed && !@pointer.null? && alive?
      emit(growth_stage_changed, vis.stage.to_i64)
    end

    just_matured = (!@was_mature && mature?)
    if just_matured
      @was_mature = true
      if !@pointer.null? && alive?
        emit(plant_matured, spec.id, spec.yield_count.to_i64)
      end
    end

    refresh_vine_and_yield_visuals!(force_texture: stage_changed || just_matured)
  end

  # Harvests a specific `slot_index` (`0...yield_count`) off the mature vine.
  # Returns the yielded `Alchemy::IngredientSpec` (or `nil` if not mature or already picked).
  def harvest_slot!(slot_index : Int32) : Alchemy::IngredientSpec?
    spec = @planted_spec
    return nil unless spec && mature?
    return nil if slot_index < 0 || slot_index >= @picked_flags.size
    return nil if @picked_flags[slot_index]

    ing_list = @ingredient_list_override || IngredientList.load_master
    yield_spec = ing_list.find_spec(spec.yield_ingredient_id)
    return nil unless yield_spec

    @picked_flags[slot_index] = true
    if slot_node = @yield_slots[slot_index]?
      slot_node.apply_harvestable_state!(true, true)
    end

    rem = remaining_yield_count
    if !@pointer.null? && alive?
      emit(yield_harvested, yield_spec.id, rem.to_i64)
    end

    if rem == 0
      if spec.regrows_after_harvest
        # Perennial plants (`Greenleaf x4`, `Honeyfrond x2`) reset to Stage 0 and regrow over 2 minutes!
        @growth_elapsed = 0.0_f32
        @was_mature = false
        @picked_flags.fill(false)
        @regrow_cycles += 1
        @current_vine_stage = -1
        refresh_vine_and_yield_visuals!(force_texture: true)
        if !@pointer.null? && alive?
          emit(plant_regrowing, spec.id, @regrow_cycles.to_i64)
        end
      else
        # Single-harvest plants (`Mandrake x1`, `Demonweed x1`) destroy the plant when picked!
        destroy_plant_after_harvest!(spec.id)
      end
    end

    yield_spec
  end

  # Harvests the next unpicked ingredient slot on this mature plant.
  def harvest_next_available! : Alchemy::IngredientSpec?
    return nil unless mature?
    idx = @picked_flags.index(false)
    return nil unless idx
    harvest_slot!(idx)
  end

  private def destroy_plant_after_harvest!(finished_plant_id : String) : Void
    @planted_spec = nil
    @growth_elapsed = 0.0_f32
    @was_mature = false
    @current_vine_stage = -1
    @current_vine_scale = 0.0_f32
    @picked_flags.clear
    refresh_vine_and_yield_visuals!(force_texture: true)
    if !@pointer.null? && alive?
      emit(plant_destroyed, finished_plant_id)
    end
  end

  private def scan_entering_world_seeds! : Void
    return unless empty?
    seeds = WorldSeed.active_world_seeds
    return if seeds.empty?
    return if @pointer.null? || !alive? || !is_inside_tree

    if (area = @seed_catch_area) && !area.pointer.null? && area.alive? && area.monitoring
      bodies = area.get_overlapping_bodies
      i = 0_i64
      while i < bodies.size
        b = bodies[i]
        if !b.pointer.null? && b.alive?
          if ws = b.godot_as?(WorldSeed)
            return if try_consume_world_seed!(ws)
          end
        end
        i += 1_i64
      end
    end

    bowl_center = global_position + Godot::Vector3.new(0.0_f32, SOIL_SURFACE_Y + 0.06_f32, 0.0_f32)
    seeds.each do |ws|
      next unless ws.is_inside_tree
      d = ws.global_position - bowl_center
      horiz_sq = d.x * d.x + d.z * d.z
      if horiz_sq <= (0.28_f32 * 0.28_f32) && d.y >= -0.14_f32 && d.y <= 0.24_f32
        return if try_consume_world_seed!(ws)
      end
    end
  end

  private def on_seed_catch_body_entered(body : Godot::Node3D) : Void
    return unless empty?
    return if body.pointer.null? || !body.alive?
    if ws = body.godot_as?(WorldSeed)
      try_consume_world_seed!(ws)
    end
  end

  private def configure_pot_physics! : Void
    return if @pointer.null? || !alive?
    set_collision_layer(1_u32 | Alchemy::INTERACTABLE_COLLISION_LAYER)
    set_collision_mask(0_u32)
  end

  private def cleanup_transient_children_for_pack! : Void
    return if @pointer.null? || !alive?
    {
      POT_BODY_NAME,
      POT_RIM_NAME,
      POT_SOIL_NAME,
      POT_COLLIDER_NAME,
      SEED_CATCH_AREA_NAME,
      VINE_SPRITE_NAME,
      TANGENT_RIG_NAME,
    }.each do |nm|
      if ch = get_node_or_null(nm)
        remove_child(ch)
        ch.free
      end
    end
    @vine_sprite = nil
    @tangent_rig = nil
    @seed_catch_area = nil
    @yield_slots.clear
  end

  def build_pot_visuals_and_catch_area! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    # 1. Static pot collision cylinder (`Level | Interactable`)
    col = get_node_or_null(POT_COLLIDER_NAME).try(&.godot_as?(Godot::CollisionShape3D))
    if col.nil? || !col.not_nil!.alive?
      col = Godot.create(Godot::CollisionShape3D)
      col.set_name(POT_COLLIDER_NAME)
      add_child(col)
    end
    cyl_shape = Godot::CylinderShape3D.create
    cyl_shape.radius = 0.23_f64
    cyl_shape.height = (POT_HEIGHT + 0.02_f32).to_f64
    col.not_nil!.set_shape(cyl_shape)
    col.not_nil!.set_position(Godot::Vector3.new(0.0_f32, (POT_HEIGHT + 0.02_f32) * 0.5_f32, 0.0_f32))

    # 2. Built-in 3D Terracotta Clay Pot Body, Rolled Rim & Dark Soil Disk
    clay_mat = Godot::StandardMaterial3D.create
    clay_mat.set_albedo(Godot::Color.new(0.68_f32, 0.34_f32, 0.20_f32, 1.0_f32))
    clay_mat.set_roughness(0.88_f64)

    rim_mat = Godot::StandardMaterial3D.create
    rim_mat.set_albedo(Godot::Color.new(0.73_f32, 0.38_f32, 0.23_f32, 1.0_f32))
    rim_mat.set_roughness(0.84_f64)

    soil_mat = Godot::StandardMaterial3D.create
    soil_mat.set_albedo(Godot::Color.new(0.18_f32, 0.12_f32, 0.08_f32, 1.0_f32))
    soil_mat.set_roughness(0.96_f64)

    body_mi = get_node_or_null(POT_BODY_NAME).try(&.godot_as?(Godot::MeshInstance3D))
    if body_mi.nil? || !body_mi.not_nil!.alive?
      body_mi = Godot.create(Godot::MeshInstance3D)
      body_mi.set_name(POT_BODY_NAME)
      add_child(body_mi)
    end
    body_mesh = Godot.create(Godot::CylinderMesh)
    body_mesh.set_bottom_radius(0.145_f64)
    body_mesh.set_top_radius(0.212_f64)
    body_mesh.set_height(0.276_f64)
    body_mesh.set_radial_segments(20_i64)
    body_mi.not_nil!.set_mesh(body_mesh)
    body_mi.not_nil!.set_material_override(clay_mat)
    body_mi.not_nil!.set_position(Godot::Vector3.new(0.0_f32, 0.138_f32, 0.0_f32))

    rim_mi = get_node_or_null(POT_RIM_NAME).try(&.godot_as?(Godot::MeshInstance3D))
    if rim_mi.nil? || !rim_mi.not_nil!.alive?
      rim_mi = Godot.create(Godot::MeshInstance3D)
      rim_mi.set_name(POT_RIM_NAME)
      add_child(rim_mi)
    end
    rim_mesh = Godot.create(Godot::TorusMesh)
    rim_mesh.set_inner_radius(0.186_f64)
    rim_mesh.set_outer_radius(0.244_f64)
    rim_mesh.set_rings(22_i64)
    rim_mi.not_nil!.set_mesh(rim_mesh)
    rim_mi.not_nil!.set_material_override(rim_mat)
    rim_mi.not_nil!.set_position(Godot::Vector3.new(0.0_f32, POT_HEIGHT - 0.010_f32, 0.0_f32))

    soil_mi = get_node_or_null(POT_SOIL_NAME).try(&.godot_as?(Godot::MeshInstance3D))
    if soil_mi.nil? || !soil_mi.not_nil!.alive?
      soil_mi = Godot.create(Godot::MeshInstance3D)
      soil_mi.set_name(POT_SOIL_NAME)
      add_child(soil_mi)
    end
    soil_mesh = Godot.create(Godot::CylinderMesh)
    soil_mesh.set_bottom_radius(0.198_f64)
    soil_mesh.set_top_radius(0.204_f64)
    soil_mesh.set_height(0.016_f64)
    soil_mesh.set_radial_segments(20_i64)
    soil_mi.not_nil!.set_mesh(soil_mesh)
    soil_mi.not_nil!.set_material_override(soil_mat)
    soil_mi.not_nil!.set_position(Godot::Vector3.new(0.0_f32, SOIL_SURFACE_Y - 0.006_f32, 0.0_f32))

    # 3. `SeedCatchArea` (`Area3D`) above soil bowl to accept dropped/tossed `WorldSeed`s
    catch_area = get_node_or_null(SEED_CATCH_AREA_NAME).try(&.godot_as?(Godot::Area3D))
    if catch_area.nil? || !catch_area.not_nil!.alive?
      catch_area = Godot.create(Godot::Area3D)
      catch_area.set_name(SEED_CATCH_AREA_NAME)
      catch_area.set_collision_layer(0_u32)
      catch_area.set_collision_mask(Alchemy::ITEM_COLLISION_LAYER)
      catch_area.set_monitoring(true)
      catch_area.set_monitorable(false)
      catch_col = Godot.create(Godot::CollisionShape3D)
      catch_col.set_name("CatchShape")
      catch_cyl = Godot::CylinderShape3D.create
      catch_cyl.radius = 0.26_f64
      catch_cyl.height = 0.24_f64
      catch_col.set_shape(catch_cyl)
      catch_area.add_child(catch_col)
      catch_area.set_position(Godot::Vector3.new(0.0_f32, SOIL_SURFACE_Y + 0.08_f32, 0.0_f32))
      if !Godot.editor_hint? && !Helpers.scene_authoring_mode?(self)
        catch_area.body_entered.connect { |body| on_seed_catch_body_entered(body) }
      end
      add_child(catch_area)
    end
    @seed_catch_area = catch_area

    # 4. Central `VineSprite` (`Sprite3D`, bottom-anchored at `SOIL_SURFACE_Y`)
    vspr = get_node_or_null(VINE_SPRITE_NAME).try(&.godot_as?(Godot::Sprite3D))
    if vspr.nil? || !vspr.not_nil!.alive?
      vspr = Godot.create(Godot::Sprite3D)
      vspr.set_name(VINE_SPRITE_NAME)
      add_child(vspr)
    end
    @vine_sprite = vspr

    # 5. Camera-facing horizontal `VineTangentRig` (`Node3D`) carrying `PlantYieldSlot` children
    rig = get_node_or_null(TANGENT_RIG_NAME).try(&.godot_as?(Godot::Node3D))
    if rig.nil? || !rig.not_nil!.alive?
      rig = Godot.create(Godot::Node3D)
      rig.set_name(TANGENT_RIG_NAME)
      rig.set_position(Godot::Vector3.new(0.0_f32, SOIL_SURFACE_Y, 0.0_f32))
      add_child(rig)
    end
    @tangent_rig = rig
  end

  private def rebuild_yield_slot_nodes!(spec : Alchemy::PlantSpec) : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    build_pot_visuals_and_catch_area! if @tangent_rig.nil?
    rig = @tangent_rig
    return unless rig && !rig.pointer.null? && rig.alive?

    @yield_slots.each do |old_slot|
      if !old_slot.pointer.null? && old_slot.alive?
        rig.remove_child(old_slot) if old_slot.get_parent.pointer == rig.pointer
        old_slot.free
      end
    end
    @yield_slots.clear

    placements = Alchemy.compute_tangent_yield_layout(spec.yield_count, @vine_height)
    placements.each_with_index do |pl, idx|
      slot = Godot.create(PlantYieldSlot)
      slot.set_name("YieldSlot_#{idx}")
      rig.add_child(slot)
      slot.bind_owner_pot!(self, idx, spec.yield_ingredient_id, pl)
      slot.apply_harvestable_state!(false, false)
      @yield_slots << slot
    end
  end

  private def refresh_vine_and_yield_visuals!(force_texture : Bool = false) : Void
    vis = Alchemy.compute_vine_stage_and_scale(growth_progress)
    if @planted_spec
      @current_vine_stage = vis.stage if @current_vine_stage < 0
      @current_vine_scale = vis.height_scale
    else
      @current_vine_stage = -1
      @current_vine_scale = 0.0_f32
    end

    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    build_pot_visuals_and_catch_area! if @vine_sprite.nil? || @tangent_rig.nil?

    if (vs = @vine_sprite) && !vs.pointer.null? && vs.alive?
      if spec = @planted_spec
        vs.set_visible(true)
        plist = @plant_list_override || PlantList.load_master
        pdef = plist.find(spec.id)
        tex = pdef ? pdef.effective_vine_texture(@current_vine_stage) : Alchemy.load_default_vine_texture(@current_vine_stage)
        scaled_h = Math.max(@vine_height * @current_vine_scale, 0.08_f32)

        if (t = tex) && !t.pointer.null? && t.alive?
          if force_texture || vs.get_texture.pointer != t.pointer
            vs.set_texture(t)
            Alchemy.apply_world_sprite_lighting!(vs, t, glass: false, billboard_mode: 2_i64)
          end
          tex_h = Math.max(t.get_height.to_f32, 1.0_f32)
          vs.call("set_pixel_size", (scaled_h / tex_h).to_f64)
        end
        # Bottom-anchor at `SOIL_SURFACE_Y` so the stem rises straight up out of the dirt
        vs.set_position(Godot::Vector3.new(0.0_f32, SOIL_SURFACE_Y + scaled_h * 0.5_f32, 0.0_f32))
      else
        vs.set_visible(false)
      end
    end

    is_mat = mature?
    @yield_slots.each_with_index do |slot, idx|
      next if slot.pointer.null? || !slot.alive?
      is_picked = @picked_flags[idx]? || false
      slot.apply_harvestable_state!(is_mat, is_picked)
    end
  end

  private def orient_tangent_rig_to_camera! : Void
    return unless mature?
    return if @pointer.null? || !alive? || !is_inside_tree
    rig = @tangent_rig
    return unless rig && !rig.pointer.null? && rig.alive?

    vp = get_viewport
    return if vp.pointer.null? || !vp.alive?
    cam = vp.get_camera_3d
    return if cam.pointer.null? || !cam.alive?

    to_cam = cam.global_position - rig.global_position
    flat_len_sq = to_cam.x * to_cam.x + to_cam.z * to_cam.z
    return if flat_len_sq < 1e-4_f32

    yaw = Math.atan2(to_cam.x, to_cam.z).to_f32
    rig.set_global_rotation(Godot::Vector3.new(0.0_f32, yaw, 0.0_f32))
  end
end
