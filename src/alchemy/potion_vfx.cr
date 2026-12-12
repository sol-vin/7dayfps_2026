# ==============================================================================
# Potion Shatter VFX, Soulantern Fire, Vapor Clouds, Meadow Grass, Flash & Webs
# ==============================================================================
# Triggered whenever a `WorldIngredient` potion flask shatters on impact:
# - `PotionFirePatch`: Soulantern crossed-quad `res://shaders/fire.gdshader` +
#   3D `burn.mp3` audio & dynamic `OmniLight3D` for fire-based and hot+stinky potions.
# - `PotionVaporCloud`: Multi-card 3D `res://shaders/potion_vapor.gdshader` billowing
#   cloud supporting green healing crosses (Salves), dissolving eyes (`Essence of Gaze`),
#   wavy stink lines, shimmering hot heat-lines, mixed red/green hot+stink clouds, and
#   proximity Wizard VA reactions (`stink1..7`, `fourth_wall_break1..5`, `third_eye1..6`,
#   `itchy_salve3..4`).
# - `MeadowGrassPatch`: Surface-aligned 3D carpet of ~120 wind-swaying grass blades
#   (`res://shaders/meadow_grass.gdshader`) lasting 2 minutes (`120s`) before fading.
# - `SunshineFlashVfx`: High-energy golden `OmniLight3D` + screen-space flash wash.
# - `Alchemy.spawn_ceiling_cobweb!`: Spawns a live `SpiderWeb` when `Bottled Cobweb`
#   hits a downward-facing ceiling surface (`contact_normal.y <= -0.35`).

module Alchemy
  SOULANTERN_FIRE_SHADER_PATH = "res://shaders/fire.gdshader"
  POTION_VAPOR_SHADER_PATH    = "res://shaders/potion_vapor.gdshader"
  MEADOW_GRASS_SHADER_PATH    = "res://shaders/meadow_grass.gdshader"
  SOULANTERN_BURN_SFX_PATH    = "res://sounds/sfx/burn.mp3"

  CEILING_COBWEB_MAX_NORMAL_Y = -0.35_f32
  MEADOW_GRASS_DEFAULT_LIFE   = 120.0_f32
  # Tight localized cobweb-ignition radius for fire-effect potions (~3.4x smaller than Bombshine's 4.25m blast!)
  FIRE_COBWEB_BURN_RADIUS     =   1.25_f32

  struct PotionEffectProfile
    property potion_id : String = ""

    # Soulantern Fire (`fire.gdshader` + `burn.mp3`)
    property spawns_fire : Bool = false
    property fire_core_color : Godot::Color = Godot::Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
    property fire_mid_color : Godot::Color = Godot::Color.new(1.0_f32, 0.12_f32, 0.0_f32, 1.0_f32)
    property fire_edge_color : Godot::Color = Godot::Color.new(0.22_f32, 0.01_f32, 0.0_f32, 1.0_f32)
    property fire_light_color : Godot::Color = Godot::Color.new(1.0_f32, 0.58_f32, 0.22_f32, 1.0_f32)
    property fire_scale : Float32 = 0.62_f32
    property fire_burn_duration : Float32 = 3.2_f32
    property fire_fade_duration : Float32 = 0.75_f32

    # Vapor Cloud (`potion_vapor.gdshader`)
    property spawns_vapor : Bool = false
    property vapor_primary_color : Godot::Color = Godot::Color.new(0.38_f32, 0.90_f32, 0.58_f32, 1.0_f32)
    property vapor_secondary_color : Godot::Color = Godot::Color.new(0.16_f32, 0.58_f32, 0.34_f32, 1.0_f32)
    property vapor_dual_mix : Float32 = 0.0_f32
    property vapor_radius : Float32 = 1.45_f32
    property vapor_lifetime : Float32 = 7.5_f32
    property has_healing_crosses : Bool = false
    property has_dissolving_eyes : Bool = false
    property has_stink_lines : Bool = false
    property has_hot_lines : Bool = false

    # Wizard VA Cloud / Shatter Triggers
    property stink_walk_by_va : Bool = false
    property fourth_wall_cloud_va : Bool = false
    property third_eye_shatter_va : Bool = false
    property itchy_cloud_va : Bool = false

    # World Geometry / Flash Spawners
    property spawns_grass : Bool = false
    property grass_radius : Float32 = 0.95_f32
    property grass_lifetime : Float32 = MEADOW_GRASS_DEFAULT_LIFE
    property spawns_sunshine_flash : Bool = false
    property spawns_ceiling_cobweb : Bool = false

    # Extra Potion Shatter SFX Banks
    property crying_sfx : Bool = false
    property fart_sfx : Bool = false
    property shush_sfx : Bool = false

    def initialize(@potion_id : String = "")
    end

    def hot? : Bool
      @spawns_fire || @has_hot_lines
    end

    def stinky? : Bool
      @has_stink_lines || @stink_walk_by_va
    end

    def hot_and_stinky? : Bool
      hot? && stinky?
    end
  end

  struct PotionShatterResult
    property profile : PotionEffectProfile
    property fire_patch : PotionFirePatch? = nil
    property vapor_cloud : PotionVaporCloud? = nil
    property grass_patch : MeadowGrassPatch? = nil
    property sunshine_flash : SunshineFlashVfx? = nil
    property ceiling_cobweb : SpiderWeb? = nil
    property burned_spiders : ::Array(WorldIngredient) = [] of WorldIngredient
    property sfx_banks_played : ::Array(Audio::SfxBank) = [] of Audio::SfxBank

    def initialize(@profile : PotionEffectProfile)
    end
  end

  def self.ceiling_surface?(contact_normal : Godot::Vector3) : Bool
    return false unless contact_normal.length_squared > 0.0001_f32
    contact_normal.normalized.y <= CEILING_COBWEB_MAX_NORMAL_Y
  end

  # Builds an orthonormal surface-aligned `Basis` whose `+Y` axis points along `surface_normal`
  # (matching Soulantern's `FireTrail.setup` orientation on floors, walls, slopes, and ceilings).
  def self.surface_aligned_basis(surface_normal : Godot::Vector3, spin_angle : Float32 = 0.0_f32) : Godot::Basis
    n = surface_normal.length_squared > 0.0001_f32 ? surface_normal.normalized : Godot::Vector3::UP
    base = if n.dot(Godot::Vector3::UP).abs < 0.99_f32
             right = n.cross(Godot::Vector3::UP).normalized
             if right.length_squared < 0.001_f32
               right = n.cross(Godot::Vector3::RIGHT).normalized
             end
             fwd = right.cross(n).normalized
             Godot::Basis.new(right, n, fwd).orthonormalized
           elsif n.dot(Godot::Vector3::UP) < -0.99_f32
             Godot::Basis.new(Godot::Vector3::RIGHT, -Godot::Vector3::UP, -Godot::Vector3::FORWARD).orthonormalized
           else
             Godot::Basis::IDENTITY
           end
    spin_angle.abs > 0.0001_f32 ? base.rotated(n, spin_angle) : base
  end

  private def self.apply_fire_preset!(
    p : PotionEffectProfile,
    scale : Float32 = 0.62_f32,
    duration : Float32 = 3.4_f32,
    core : Godot::Color = Godot::Color.new(1.0_f32, 1.0_f32, 0.92_f32, 1.0_f32),
    mid : Godot::Color = Godot::Color.new(1.0_f32, 0.14_f32, 0.0_f32, 1.0_f32),
    edge : Godot::Color = Godot::Color.new(0.24_f32, 0.01_f32, 0.0_f32, 1.0_f32),
    light : Godot::Color = Godot::Color.new(1.0_f32, 0.56_f32, 0.20_f32, 1.0_f32),
  ) : PotionEffectProfile
    p.spawns_fire = true
    p.fire_scale = scale
    p.fire_burn_duration = duration
    p.fire_core_color = core
    p.fire_mid_color = mid
    p.fire_edge_color = edge
    p.fire_light_color = light
    p
  end

  private def self.apply_hot_vapor!(
    p : PotionEffectProfile,
    primary : Godot::Color = Godot::Color.new(1.0_f32, 0.44_f32, 0.14_f32, 1.0_f32),
    secondary : Godot::Color = Godot::Color.new(0.58_f32, 0.10_f32, 0.06_f32, 1.0_f32),
    radius : Float32 = 1.45_f32,
    lifetime : Float32 = 6.0_f32,
  ) : PotionEffectProfile
    p.spawns_vapor = true
    p.vapor_primary_color = primary
    p.vapor_secondary_color = secondary
    p.vapor_radius = radius
    p.vapor_lifetime = lifetime
    p.has_hot_lines = true
    p
  end

  private def self.apply_stink_vapor!(
    p : PotionEffectProfile,
    primary : Godot::Color = Godot::Color.new(0.46_f32, 0.84_f32, 0.14_f32, 1.0_f32),
    secondary : Godot::Color = Godot::Color.new(0.24_f32, 0.46_f32, 0.08_f32, 1.0_f32),
    radius : Float32 = 1.65_f32,
    lifetime : Float32 = 12.5_f32,
  ) : PotionEffectProfile
    p.spawns_vapor = true
    p.vapor_primary_color = primary
    p.vapor_secondary_color = secondary
    p.vapor_radius = radius
    p.vapor_lifetime = lifetime
    p.has_stink_lines = true
    p.stink_walk_by_va = true
    p
  end

  private def self.apply_hot_and_stinky_mix!(
    p : PotionEffectProfile,
    fire_scale : Float32 = 0.56_f32,
    fire_duration : Float32 = 3.2_f32,
    vapor_radius : Float32 = 1.85_f32,
    vapor_lifetime : Float32 = 14.0_f32,
  ) : PotionEffectProfile
    # Mixed red/green noxious-infernal Soulantern fire + swirling red/green stink & heat vapor!
    p = apply_fire_preset!(
      p,
      scale: fire_scale,
      duration: fire_duration,
      core: Godot::Color.new(0.92_f32, 1.0_f32, 0.52_f32, 1.0_f32),
      mid: Godot::Color.new(0.96_f32, 0.28_f32, 0.06_f32, 1.0_f32),
      edge: Godot::Color.new(0.18_f32, 0.42_f32, 0.04_f32, 1.0_f32),
      light: Godot::Color.new(0.86_f32, 0.72_f32, 0.22_f32, 1.0_f32)
    )
    p.spawns_vapor = true
    p.vapor_primary_color = Godot::Color.new(0.46_f32, 0.90_f32, 0.16_f32, 1.0_f32)   # Noxious green stink
    p.vapor_secondary_color = Godot::Color.new(0.94_f32, 0.24_f32, 0.10_f32, 1.0_f32) # Blistering red heat
    p.vapor_dual_mix = 0.92_f32
    p.vapor_radius = vapor_radius
    p.vapor_lifetime = vapor_lifetime
    p.has_stink_lines = true
    p.has_hot_lines = true
    p.stink_walk_by_va = true
    p.fart_sfx = true
    p
  end

  # Resolves the complete shatter VFX/SFX/VA profile for any potion ID across the 63-item roster.
  def self.effect_profile_for_potion(raw_id : String) : PotionEffectProfile
    cid = Dialog.canonical_wizard_item_id(raw_id)
    p = PotionEffectProfile.new(cid)

    case cid
    # --- Essences ---
    when "essence_of_imp"
      p = apply_hot_vapor!(
        p,
        primary: Godot::Color.new(1.0_f32, 0.50_f32, 0.16_f32, 1.0_f32),
        secondary: Godot::Color.new(0.72_f32, 0.16_f32, 0.08_f32, 1.0_f32),
        radius: 1.55_f32,
        lifetime: 6.5_f32
      )
      p = apply_fire_preset!(p, scale: 0.45_f32, duration: 2.2_f32)
    when "essence_of_gaze"
      p.spawns_vapor = true
      p.vapor_primary_color = Godot::Color.new(0.24_f32, 0.88_f32, 1.0_f32, 1.0_f32)
      p.vapor_secondary_color = Godot::Color.new(0.46_f32, 0.22_f32, 0.86_f32, 1.0_f32)
      p.vapor_radius = 1.60_f32
      p.vapor_lifetime = 7.5_f32
      p.has_dissolving_eyes = true
    when "essence_of_hell"
      p = apply_hot_vapor!(
        p,
        primary: Godot::Color.new(0.95_f32, 0.22_f32, 0.14_f32, 1.0_f32),
        secondary: Godot::Color.new(0.45_f32, 0.04_f32, 0.08_f32, 1.0_f32),
        radius: 1.75_f32,
        lifetime: 7.5_f32
      )
      p = apply_fire_preset!(p, scale: 0.68_f32, duration: 3.6_f32)

    # --- Salves (Green Healing Vapor + Little Green Crosses) ---
    when "basic_salve", "concentrated_salve", "super_concetrated_salve"
      boost = cid == "super_concetrated_salve" ? 0.35_f32 : (cid == "concentrated_salve" ? 0.18_f32 : 0.0_f32)
      p.spawns_vapor = true
      p.vapor_primary_color = Godot::Color.new(0.24_f32, 0.96_f32, 0.56_f32, 1.0_f32)
      p.vapor_secondary_color = Godot::Color.new(0.10_f32, 0.62_f32, 0.38_f32, 1.0_f32)
      p.vapor_radius = 1.45_f32 + boost
      p.vapor_lifetime = 7.0_f32 + boost * 4.0_f32
      p.has_healing_crosses = true
    when "itchy_salve"
      p.spawns_vapor = true
      p.vapor_primary_color = Godot::Color.new(0.52_f32, 0.84_f32, 0.30_f32, 1.0_f32)
      p.vapor_secondary_color = Godot::Color.new(0.30_f32, 0.48_f32, 0.16_f32, 1.0_f32)
      p.vapor_radius = 1.50_f32
      p.vapor_lifetime = 9.0_f32
      p.has_healing_crosses = true
      p.itchy_cloud_va = true

    # --- Combined Hot + Stinky Potions (Red/Green Stink & Heat Mix + Fire + Fart + Stink VA) ---
    when "potion_of_hot_ass"
      p = apply_hot_and_stinky_mix!(p, fire_scale: 0.50_f32, fire_duration: 2.8_f32, vapor_radius: 1.85_f32, vapor_lifetime: 14.0_f32)
    when "thermonuclear_colon"
      p = apply_hot_and_stinky_mix!(p, fire_scale: 0.78_f32, fire_duration: 4.2_f32, vapor_radius: 2.15_f32, vapor_lifetime: 16.0_f32)
    when "pants_on_fire"
      p = apply_hot_and_stinky_mix!(p, fire_scale: 0.82_f32, fire_duration: 4.5_f32, vapor_radius: 2.05_f32, vapor_lifetime: 15.0_f32)

    # --- Stink-Based Potions ---
    when "troll_sweat", "immortal_armpit"
      p = apply_stink_vapor!(
        p,
        primary: Godot::Color.new(0.48_f32, 0.82_f32, 0.10_f32, 1.0_f32),
        secondary: Godot::Color.new(0.24_f32, 0.44_f32, 0.05_f32, 1.0_f32),
        radius: 1.75_f32,
        lifetime: 13.5_f32
      )
    when "flea_collar_elixir", "goblin_mode_elixir"
      p = apply_stink_vapor!(
        p,
        primary: Godot::Color.new(0.60_f32, 0.84_f32, 0.16_f32, 1.0_f32),
        secondary: Godot::Color.new(0.32_f32, 0.45_f32, 0.09_f32, 1.0_f32),
        radius: 1.60_f32,
        lifetime: 11.5_f32
      )
    when "failed_brew", "sludge_of_regret"
      p = apply_stink_vapor!(
        p,
        primary: Godot::Color.new(0.42_f32, 0.48_f32, 0.24_f32, 1.0_f32),
        secondary: Godot::Color.new(0.24_f32, 0.22_f32, 0.16_f32, 1.0_f32),
        radius: 1.35_f32,
        lifetime: 9.0_f32
      )

    # --- Third Eye & Fourth Wall Meta Potions ---
    when "potion_of_the_third_eye", "monday_morning_clairvoyance", "potion_of_hindsight"
      p.spawns_vapor = true
      p.vapor_primary_color = Godot::Color.new(0.34_f32, 0.30_f32, 1.0_f32, 1.0_f32)
      p.vapor_secondary_color = Godot::Color.new(0.16_f32, 0.72_f32, 0.88_f32, 1.0_f32)
      p.vapor_radius = 1.60_f32
      p.vapor_lifetime = 9.0_f32
      p.has_dissolving_eyes = true
      p.third_eye_shatter_va = true
    when "potion_of_fourth_wall"
      p.spawns_vapor = true
      p.vapor_primary_color = Godot::Color.new(0.62_f32, 0.24_f32, 1.0_f32, 1.0_f32)
      p.vapor_secondary_color = Godot::Color.new(0.18_f32, 0.92_f32, 0.96_f32, 1.0_f32)
      p.vapor_dual_mix = 0.65_f32
      p.vapor_radius = 1.95_f32
      p.vapor_lifetime = 24.0_f32
      p.has_dissolving_eyes = true
      p.fourth_wall_cloud_va = true

    # --- Other Eye-Based Potions ---
    when "dry_eye_of_doom", "staring_contest_champion", "eyeball_boba"
      p.spawns_vapor = true
      p.vapor_primary_color = Godot::Color.new(0.24_f32, 0.82_f32, 0.86_f32, 1.0_f32)
      p.vapor_secondary_color = Godot::Color.new(0.56_f32, 0.36_f32, 0.88_f32, 1.0_f32)
      p.vapor_radius = 1.45_f32
      p.vapor_lifetime = 6.5_f32
      p.has_dissolving_eyes = true

    # --- Meadow's Mead & Lawnmower Latte (Growing Grass Carpet) ---
    when "meadow_mead"
      p.spawns_grass = true
      p.grass_radius = 1.02_f32
      p.grass_lifetime = MEADOW_GRASS_DEFAULT_LIFE
    when "lawnmower_latte"
      p.spawns_grass = true
      p.grass_radius = 0.78_f32
      p.grass_lifetime = MEADOW_GRASS_DEFAULT_LIFE

    # --- Liquid Sunshine (Bright Flash) ---
    when "liquid_sunshine"
      p.spawns_sunshine_flash = true

    # --- Bottled Cobweb (Ceiling-Only SpiderWeb Spawner) ---
    when "bottled_cobweb"
      p.spawns_ceiling_cobweb = true

    # --- Fire & Hot Potions (Soulantern Fire + Hot Lines) ---
    when "heartburn_hooch"
      p = apply_fire_preset!(p, scale: 0.72_f32, duration: 4.0_f32)
      p = apply_hot_vapor!(p, radius: 1.50_f32, lifetime: 5.5_f32)
    when "demon_spit"
      p = apply_hot_vapor!(
        p,
        primary: Godot::Color.new(0.86_f32, 0.32_f32, 0.96_f32, 1.0_f32),
        secondary: Godot::Color.new(0.98_f32, 0.36_f32, 0.18_f32, 1.0_f32),
        radius: 1.45_f32,
        lifetime: 6.5_f32
      )
      p = apply_fire_preset!(
        p,
        scale: 0.48_f32,
        duration: 2.5_f32,
        core: Godot::Color.new(1.0_f32, 0.90_f32, 1.0_f32, 1.0_f32),
        mid: Godot::Color.new(0.84_f32, 0.16_f32, 0.88_f32, 1.0_f32),
        edge: Godot::Color.new(0.32_f32, 0.02_f32, 0.28_f32, 1.0_f32),
        light: Godot::Color.new(0.90_f32, 0.36_f32, 0.95_f32, 1.0_f32)
      )
    when "devils_hot_sauce", "buffalo_brimstone", "dragon_bile_bourbon",
         "hellfire_gargle", "satans_maple_syrup", "brunch_of_the_damned", "hair_of_the_hellhound"
      p = apply_fire_preset!(p, scale: 0.65_f32, duration: 3.6_f32)
      p = apply_hot_vapor!(p, radius: 1.50_f32, lifetime: 5.5_f32)

    # --- Tantrum / Crying Potions ---
    when "toddlers_temper", "bottled_tantrum", "temper_tantrum_xl",
         "screaming_salad_dressing", "pumpkin_spice_abomination"
      p.crying_sfx = true
      p.spawns_vapor = true
      p.vapor_primary_color = Godot::Color.new(0.96_f32, 0.42_f32, 0.56_f32, 1.0_f32)
      p.vapor_secondary_color = Godot::Color.new(0.68_f32, 0.22_f32, 0.26_f32, 1.0_f32)
      p.vapor_radius = 1.25_f32
      p.vapor_lifetime = 3.8_f32

    # --- Hush Syrup & Widow's Whisper (Sssshhhhh SFX) ---
    when "hush_syrup", "widows_whisper"
      p.shush_sfx = true
      p.spawns_vapor = true
      p.vapor_primary_color = Godot::Color.new(0.64_f32, 0.34_f32, 0.84_f32, 1.0_f32)
      p.vapor_secondary_color = Godot::Color.new(0.32_f32, 0.16_f32, 0.52_f32, 1.0_f32)
      p.vapor_radius = 1.30_f32
      p.vapor_lifetime = 4.5_f32
    end

    p
  end

  @@vfx_spawn_counter : UInt64 = 0_u64

  def self.next_vfx_counter : UInt64
    @@vfx_spawn_counter &+= 1_u64
    @@vfx_spawn_counter
  end

  # Spawns a live `SpiderWeb` flush against a downward-facing ceiling (`contact_normal.y <= -0.35`).
  def self.spawn_ceiling_cobweb!(
    parent : Godot::Node?,
    contact_pos : Godot::Vector3,
    contact_normal : Godot::Vector3,
    half_extent : Float32 = 1.05_f32,
  ) : SpiderWeb?
    return nil unless ceiling_surface?(contact_normal)
    return nil unless Godot::Bridge.init_done? && (p = parent) && !p.pointer.null? && p.alive?

    n = contact_normal.normalized
    ref_axis = n.dot(Godot::Vector3::FORWARD).abs < 0.90_f32 ? Godot::Vector3::FORWARD : Godot::Vector3::RIGHT
    right = ref_axis.cross(n).normalized
    seq = next_vfx_counter
    geom = WebSlotGeometry.new(
      slot_key: "bottled_cobweb_#{seq}",
      slot_name: "bottled_cobweb_#{seq}",
      center: contact_pos + n * 0.035_f32,
      normal: n,
      right: right,
      half_width: half_extent,
      half_height: half_extent
    )

    web = Godot.create(SpiderWeb)
    return nil if web.pointer.null?
    web.set_name("BottledCobweb_#{seq}")
    web.configure_slot!(geom, authored_local_mesh: nil, rng_seed: seq &* 2654435761_u64)
    p.add_child(web)
    web.global_transform = geom.plane_transform if web.is_inside_tree
    web.rebuild_visuals!
    web
  end

  # Ignites any managed or standalone `SpiderWeb` within `burn_radius` (`1.25m`) of `fire_origin`
  # using `profile`'s Soulantern fire palette, causing its spider to fall as a `WorldIngredient`.
  def self.burn_nearby_cobwebs!(
    scene_root : Godot::Node?,
    fire_origin : Godot::Vector3,
    profile : PotionEffectProfile,
    burn_radius : Float32 = FIRE_COBWEB_BURN_RADIUS,
  ) : ::Array(WorldIngredient)
    dropped = [] of WorldIngredient
    return dropped unless profile.spawns_fire
    return dropped unless (sc = scene_root) && (sc.pointer.null? || sc.alive?)
    rad = Math.max(burn_radius, 0.10_f32)

    if !sc.pointer.null? && Godot::Bridge.init_done?
      if mgr = SpiderWebManager.find_in_scene(sc)
        dropped.concat(mgr.burn_webs_at!(fire_origin, rad, profile, sc))
      end
      (sc * "**").each do |n|
        next unless n.alive?
        if (web = n.godot_as?(SpiderWeb)) && !web.harvested? && !web.burning?
          dist_sp = (web.spider_world_position - fire_origin).length
          dist_qd = (web.slot_geometry.closest_point_on_web(fire_origin) - fire_origin).length
          if Math.min(dist_sp, dist_qd) <= rad
            if item = web.ignite_and_burn!(fire_origin, profile, sc)
              dropped << item
            end
          end
        end
      end
    end
    dropped
  end

  # Executes all shatter VFX, surface spawns, SFX, and immediate VA triggers for `potion_id`.
  def self.trigger_potion_shatter_effects!(
    scene_root : Godot::Node?,
    potion_id : String,
    contact_pos : Godot::Vector3,
    contact_normal : Godot::Vector3,
    impact_speed : Float32 = 8.0_f32,
    sfx_context : Godot::Node? = nil,
  ) : PotionShatterResult
    prof = effect_profile_for_potion(potion_id)
    res = PotionShatterResult.new(prof)
    ctx = sfx_context || scene_root
    n = contact_normal.length_squared > 0.0001_f32 ? contact_normal.normalized : Godot::Vector3::UP

    # 1. Special Potion SFX (Crying, Fart, Shush)
    if prof.crying_sfx
      SfxManager.play_3d!(Audio::SfxBank::Crying, contact_pos, 1.5_f32, 0.96_f32, 1.05_f32, context: ctx)
      res.sfx_banks_played << Audio::SfxBank::Crying
    end
    if prof.fart_sfx
      SfxManager.play_3d!(Audio::SfxBank::Fart, contact_pos, 2.0_f32, 0.94_f32, 1.06_f32, context: ctx)
      res.sfx_banks_played << Audio::SfxBank::Fart
    end
    if prof.shush_sfx
      SfxManager.play_3d!(Audio::SfxBank::Shush, contact_pos, 1.5_f32, 0.96_f32, 1.04_f32, context: ctx)
      res.sfx_banks_played << Audio::SfxBank::Shush
    end
    if prof.spawns_fire
      res.sfx_banks_played << Audio::SfxBank::FireBurn
    end

    # 2. Immediate shatter VA (`Potion of the Third Eye`: "Maybe I am a dumbass.", etc.)
    if prof.third_eye_shatter_va
      Dialog::WizardVoices.trigger_third_eye!
    end

    # 3. Live 3D Scene VFX Nodes
    if Godot::Bridge.init_done? && (sc = scene_root) && !sc.pointer.null? && sc.alive?
      seq = next_vfx_counter

      if prof.spawns_fire
        fire = Godot.create(PotionFirePatch)
        if !fire.pointer.null?
          fire.set_name("PotionFire_#{prof.potion_id}_#{seq}")
          fire.configure_from_profile!(prof)
          sc.add_child(fire)
          fire.align_to_surface!(contact_pos, n, (seq.to_f32 * 1.618_f32) % (Math::PI.to_f32 * 2.0_f32))
          res.fire_patch = fire
        end
        res.burned_spiders = burn_nearby_cobwebs!(sc, contact_pos, prof, FIRE_COBWEB_BURN_RADIUS)
      end

      if prof.spawns_vapor
        cloud = Godot.create(PotionVaporCloud)
        if !cloud.pointer.null?
          cloud.set_name("PotionVapor_#{prof.potion_id}_#{seq}")
          cloud.configure_from_profile!(prof, seed_offset: seq.to_f32 * 3.17_f32)
          sc.add_child(cloud)
          cloud_origin = contact_pos + n * (prof.vapor_radius * 0.48_f32)
          if cloud.is_inside_tree
            cloud.global_position = cloud_origin
          else
            cloud.position = cloud_origin
          end
          res.vapor_cloud = cloud
        end
      end

      if prof.spawns_grass
        grass = Godot.create(MeadowGrassPatch)
        if !grass.pointer.null?
          grass.set_name("MeadowGrass_#{seq}")
          grass.patch_radius = prof.grass_radius
          grass.lifetime = prof.grass_lifetime
          grass.seed_rng!(seq &* 11400714819323198485_u64)
          sc.add_child(grass)
          grass.align_to_surface!(contact_pos, n)
          res.grass_patch = grass
        end
      end

      if prof.spawns_sunshine_flash
        flash = Godot.create(SunshineFlashVfx)
        if !flash.pointer.null?
          flash.set_name("SunshineFlash_#{seq}")
          sc.add_child(flash)
          flash_pos = contact_pos + n * 0.32_f32
          if flash.is_inside_tree
            flash.global_position = flash_pos
          else
            flash.position = flash_pos
          end
          flash.trigger_screen_wash_from_camera!
          res.sunshine_flash = flash
        end
      end

      if prof.spawns_ceiling_cobweb && ceiling_surface?(n)
        res.ceiling_cobweb = spawn_ceiling_cobweb!(sc, contact_pos, n)
      end
    end

    res
  end
end

# ==============================================================================
# PotionFirePatch — Soulantern Burning Fire (`fire.gdshader` + `burn.mp3`)
# ==============================================================================
node PotionFirePatch < Node3D do
  QUAD_WIDTH    = 3.345_f32
  QUAD_HEIGHT   = 5.020_f32
  QUAD_OFFSET_Y = 1.906_f32

  @[Export(range: 0.2_f32..20.0_f32, step: 0.1_f32)]
  property burn_duration : Float32 = 3.4_f32

  @[Export(range: 0.1_f32..5.0_f32, step: 0.05_f32)]
  property fade_duration : Float32 = 0.75_f32

  @[Export(range: 0.15_f32..2.5_f32, step: 0.05_f32)]
  property target_scale : Float32 = 0.62_f32

  @[Export]
  property color_core : Color = Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)

  @[Export]
  property color_mid : Color = Color.new(1.0_f32, 0.08_f32, 0.0_f32, 1.0_f32)

  @[Export]
  property color_edge : Color = Color.new(0.20_f32, 0.01_f32, 0.0_f32, 1.0_f32)

  @[Export]
  property light_color : Color = Color.new(1.0_f32, 0.58_f32, 0.22_f32, 1.0_f32)

  @[Export]
  property play_burn_sound : Bool = true

  property warmup_silent_mode : Bool = false

  getter elapsed : Float32 = 0.0_f32
  getter current_scale_factor : Float32 = 0.20_f32
  getter current_intensity_frac : Float32 = 1.0_f32
  getter? finished : Bool = false

  @shader_mat : Godot::ShaderMaterial? = nil
  @fire_mesh_1 : Godot::MeshInstance3D? = nil
  @fire_mesh_2 : Godot::MeshInstance3D? = nil
  @fire_light : Godot::OmniLight3D? = nil
  @burn_audio : Godot::AudioStreamPlayer3D? = nil
  @applied_profile : Alchemy::PotionEffectProfile? = nil
  @cobweb_scan_accum : Float32 = 0.0_f32

  def shader_material : Godot::ShaderMaterial?
    @shader_mat
  end

  def fire_light : Godot::OmniLight3D?
    @fire_light
  end

  def burn_audio_player : Godot::AudioStreamPlayer3D?
    @burn_audio
  end

  def configure_from_profile!(prof : Alchemy::PotionEffectProfile) : self
    @applied_profile = prof
    @target_scale = prof.fire_scale
    @burn_duration = prof.fire_burn_duration
    @fade_duration = prof.fire_fade_duration
    @color_core = prof.fire_core_color
    @color_mid = prof.fire_mid_color
    @color_edge = prof.fire_edge_color
    @light_color = prof.fire_light_color
    sync_material_colors!
    self
  end

  def align_to_surface!(hit_pos : Vector3, hit_normal : Vector3, spin_angle : Float32 = 0.0_f32) : Void
    return if @pointer.null? || !alive?
    n = hit_normal.length_squared > 0.0001_f32 ? hit_normal.normalized : Vector3::UP
    xf = Transform3D.new(Alchemy.surface_aligned_basis(n, spin_angle), hit_pos + n * 0.04_f32)
    if is_inside_tree
      self.global_transform = xf
    else
      self.transform = xf
    end
    apply_visual_frame!
  end

  def _ready : Void
    build_visuals!
    apply_visual_frame!
    set_process(!Godot.editor_hint?) unless @pointer.null? || !alive?
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_fire!(delta.to_f32)
  end

  def step_fire!(dt : Float32) : Bool
    return true if @finished
    return false if dt <= 0.0_f32

    @elapsed += dt
    grow_sec = 0.16_f32
    burn_end = grow_sec + Math.max(@burn_duration, 0.10_f32)
    fade_len = Math.max(@fade_duration, 0.10_f32)
    total = burn_end + fade_len

    if @elapsed < grow_sec
      t = (@elapsed / grow_sec).clamp(0.0_f32, 1.0_f32)
      eased = 1.0_f32 - (1.0_f32 - t) * (1.0_f32 - t)
      @current_scale_factor = @target_scale * (0.28_f32 + 0.72_f32 * eased)
      @current_intensity_frac = 0.45_f32 + 0.55_f32 * eased
    elsif @elapsed < burn_end
      @current_scale_factor = @target_scale
      @current_intensity_frac = 1.0_f32
    elsif @elapsed < total
      f = ((@elapsed - burn_end) / fade_len).clamp(0.0_f32, 1.0_f32)
      rem = 1.0_f32 - f * f
      @current_scale_factor = Math.max(@target_scale * rem, 0.01_f32)
      @current_intensity_frac = rem.clamp(0.0_f32, 1.0_f32)
    else
      @current_scale_factor = 0.01_f32
      @current_intensity_frac = 0.0_f32
      @finished = true
      apply_visual_frame!
      if !@pointer.null? && alive?
        @burn_audio.try { |a| a.stop if !a.pointer.null? && a.alive? }
        queue_free
      end
      return true
    end

    apply_visual_frame!
    if !@warmup_silent_mode && @current_intensity_frac > 0.35_f32 && !@pointer.null? && alive? && is_inside_tree
      @cobweb_scan_accum += dt
      if @cobweb_scan_accum >= 0.20_f32
        @cobweb_scan_accum = 0.0_f32
        if (t = get_tree) && !t.pointer.null? && t.alive?
          sc = t.get_current_scene
          host = (!sc.pointer.null? && sc.alive?) ? sc : get_parent
          if host && !host.pointer.null? && host.alive?
            prof = @applied_profile || begin
              fp = Alchemy::PotionEffectProfile.new("fire_patch")
              fp.spawns_fire = true
              fp.fire_core_color = @color_core
              fp.fire_mid_color = @color_mid
              fp.fire_edge_color = @color_edge
              fp.fire_light_color = @light_color
              fp.fire_scale = @target_scale
              fp
            end
            eff_rad = Alchemy::FIRE_COBWEB_BURN_RADIUS * (@target_scale / 0.62_f32).clamp(0.70_f32, 1.20_f32)
            Alchemy.burn_nearby_cobwebs!(host, global_position, prof, eff_rad)
          end
        end
      end
    end
    false
  end

  private def build_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    if Godot::ResourceLoader.exists(Alchemy::SOULANTERN_FIRE_SHADER_PATH)
      if sh = Godot::ResourceLoader.load(Alchemy::SOULANTERN_FIRE_SHADER_PATH).godot_as?(Godot::Shader)
        mat = Godot::ShaderMaterial.create
        mat.set_shader(sh)
        # Exact Soulantern `fire_trail.tscn` parameters
        mat.call("set_shader_parameter", "detail_strength", 14.94_f32)
        mat.call("set_shader_parameter", "scroll_speed", 0.75_f32)
        mat.call("set_shader_parameter", "fire_height", 0.485_f32)
        mat.call("set_shader_parameter", "fire_shape", 9.6_f32)
        mat.call("set_shader_parameter", "fire_thickness", 0.87_f32)
        mat.call("set_shader_parameter", "fire_sharpness", 1.0_f32)
        mat.call("set_shader_parameter", "intensity", 1.96_f32)
        mat.call("set_shader_parameter", "color_intensity", 4.0_f32)
        mat.call("set_shader_parameter", "color_mid_point", 0.5_f32)
        mat.call("set_shader_parameter", "use_color_ramp", false)
        mat.call("set_shader_parameter", "use_emissive_texture", false)
        mat.call("set_shader_parameter", "use_node_position", true)
        mat.call("set_shader_parameter", "node_position_scale", 0.5_f32)
        mat.call("set_shader_parameter", "alpha_scissor_threshold", 0.1_f32)
        mat.call("set_shader_parameter", "use_dither_alpha", false)
        mat.call("set_shader_parameter", "billboard", false)
        @shader_mat = mat
        sync_material_colors!
      end
    end

    quad = Godot::QuadMesh.create
    quad.size = Vector2.new(QUAD_WIDTH, QUAD_HEIGHT)

    m1 = get_node_or_null("FireMesh").try(&.godot_as?(Godot::MeshInstance3D))
    if m1.nil? || !m1.not_nil!.alive?
      m1 = Godot.create(Godot::MeshInstance3D)
      m1.set_name("FireMesh")
      add_child(m1)
    end
    fm1 = m1.not_nil!
    fm1.set_mesh(quad)
    fm1.set("cast_shadow", 0_i64)
    fm1.set_position(Vector3.new(0.0_f32, QUAD_OFFSET_Y, 0.0_f32))
    if sm = @shader_mat
      fm1.set_material_override(sm)
    end
    @fire_mesh_1 = fm1

    m2 = get_node_or_null("FireMesh2").try(&.godot_as?(Godot::MeshInstance3D))
    if m2.nil? || !m2.not_nil!.alive?
      m2 = Godot.create(Godot::MeshInstance3D)
      m2.set_name("FireMesh2")
      add_child(m2)
    end
    fm2 = m2.not_nil!
    fm2.set_mesh(quad)
    fm2.set("cast_shadow", 0_i64)
    fm2.set_position(Vector3.new(0.0_f32, QUAD_OFFSET_Y, 0.0_f32))
    fm2.set_rotation(Vector3.new(0.0_f32, Math::PI.to_f32 * 0.5_f32, 0.0_f32))
    if sm = @shader_mat
      fm2.set_material_override(sm)
    end
    @fire_mesh_2 = fm2

    fl = get_node_or_null("FireLight").try(&.godot_as?(Godot::OmniLight3D))
    if fl.nil? || !fl.not_nil!.alive?
      fl = Godot.create(Godot::OmniLight3D)
      fl.set_name("FireLight")
      add_child(fl)
    end
    light = fl.not_nil!
    light.set_position(Vector3.new(0.0_f32, 0.85_f32, 0.0_f32))
    light.set("light_color", @light_color)
    light.set("omni_range", 6.0_f64)
    light.set("light_energy", 3.4_f64)
    @fire_light = light

    if @play_burn_sound
      aud = get_node_or_null("BurnAudio").try(&.godot_as?(Godot::AudioStreamPlayer3D))
      if aud.nil? || !aud.not_nil!.alive?
        aud = Godot.create(Godot::AudioStreamPlayer3D)
        aud.set_name("BurnAudio")
        add_child(aud)
      end
      ap = aud.not_nil!
      GameSettings.ensure_audio_buses!
      ap.set_bus(GameSettings::SFX_BUS)
      ap.set_unit_size(6.0_f64)
      ap.set_max_distance(28.0_f64)
      ap.set_volume_db(-1.5_f64)
      if stream = (Audio.load_sfx_stream(Alchemy::SOULANTERN_BURN_SFX_PATH) || Dialog.load_audio_safe(Alchemy::SOULANTERN_BURN_SFX_PATH))
        ap.set_stream(stream)
        ap.play(0.0_f64) if ap.is_inside_tree
      end
      @burn_audio = ap
    end
  end

  private def sync_material_colors! : Void
    if (mat = @shader_mat) && !mat.pointer.null? && mat.alive?
      mat.call("set_shader_parameter", "color_core", @color_core)
      mat.call("set_shader_parameter", "color_mid", @color_mid)
      mat.call("set_shader_parameter", "color_edge", @color_edge)
    end
    if (l = @fire_light) && !l.pointer.null? && l.alive?
      l.set("light_color", @light_color)
    end
  end

  private def apply_visual_frame! : Void
    return if @pointer.null? || !alive?
    sc = @current_scale_factor.clamp(0.01_f32, 4.0_f32)
    set_scale(Vector3.new(sc, sc, sc))
    if (l = @fire_light) && !l.pointer.null? && l.alive?
      flicker = 1.0_f32 + Math.sin(@elapsed * 19.0_f32).to_f32 * 0.10_f32
      l.set("light_energy", (3.2_f32 * @current_intensity_frac * flicker).to_f64)
    end
    if (ap = @burn_audio) && !ap.pointer.null? && ap.alive?
      if @current_intensity_frac <= 0.002_f32
        ap.set_volume_db(-80.0_f64)
      else
        lin_db = 20.0_f32 * Math.log10(@current_intensity_frac.clamp(0.002_f32, 1.0_f32)).to_f32
        ap.set_volume_db((-1.5_f32 + lin_db).clamp(-80.0_f32, 3.0_f32).to_f64)
      end
    end
  end
end

# ==============================================================================
# PotionVaporCloud — Billowing Multi-Card 3D Vapor + Proximity VA Triggers
# ==============================================================================
node PotionVaporCloud < Node3D do
  CARD_COUNT = 3

  @[Export]
  property potion_id : String = ""

  @[Export(range: 0.4_f32..5.0_f32, step: 0.05_f32)]
  property cloud_radius : Float32 = 1.50_f32

  @[Export(range: 0.5_f32..60.0_f32, step: 0.25_f32)]
  property lifetime : Float32 = 7.5_f32

  @[Export(range: 0.8_f32..8.0_f32, step: 0.1_f32)]
  property trigger_radius : Float32 = 2.75_f32

  @[Export]
  property primary_color : Color = Color.new(0.35_f32, 0.92_f32, 0.55_f32, 1.0_f32)

  @[Export]
  property secondary_color : Color = Color.new(0.16_f32, 0.62_f32, 0.34_f32, 1.0_f32)

  @[Export(range: 0.0_f32..1.0_f32, step: 0.02_f32)]
  property dual_color_mix : Float32 = 0.0_f32

  @[Export]
  property has_healing_crosses : Bool = false

  @[Export]
  property has_dissolving_eyes : Bool = false

  @[Export]
  property has_stink_lines : Bool = false

  @[Export]
  property has_hot_lines : Bool = false

  @[Export]
  property stink_walk_by_va : Bool = false

  @[Export]
  property fourth_wall_cloud_va : Bool = false

  @[Export]
  property itchy_cloud_va : Bool = false

  property warmup_silent_mode : Bool = false

  getter elapsed : Float32 = 0.0_f32
  getter current_opacity : Float32 = 0.0_f32
  getter proximity_triggers_count : Int32 = 0
  getter last_triggered_line_id : String = ""
  getter? wizard_inside_cloud : Bool = false
  getter? finished : Bool = false

  @seed_offset : Float32 = 0.0_f32
  @card_materials : ::Array(Godot::ShaderMaterial) = [] of Godot::ShaderMaterial
  @vapor_light : Godot::OmniLight3D? = nil

  def card_materials : ::Array(Godot::ShaderMaterial)
    @card_materials
  end

  def configure_from_profile!(prof : Alchemy::PotionEffectProfile, seed_offset : Float32 = 0.0_f32) : self
    @potion_id = prof.potion_id
    @cloud_radius = prof.vapor_radius
    @lifetime = prof.vapor_lifetime
    @trigger_radius = Math.max(prof.vapor_radius + 1.15_f32, 2.55_f32)
    @primary_color = prof.vapor_primary_color
    @secondary_color = prof.vapor_secondary_color
    @dual_color_mix = prof.vapor_dual_mix
    @has_healing_crosses = prof.has_healing_crosses
    @has_dissolving_eyes = prof.has_dissolving_eyes
    @has_stink_lines = prof.has_stink_lines
    @has_hot_lines = prof.has_hot_lines
    @stink_walk_by_va = prof.stink_walk_by_va
    @fourth_wall_cloud_va = prof.fourth_wall_cloud_va
    @itchy_cloud_va = prof.itchy_cloud_va
    @seed_offset = seed_offset
    sync_shader_parameters!
    self
  end

  def _ready : Void
    build_visuals!
    apply_cloud_frame!
    set_process(!Godot.editor_hint?) unless @pointer.null? || !alive?
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_cloud!(delta.to_f32)
  end

  def step_cloud!(dt : Float32, player_pos_override : Vector3? = nil) : Bool
    return true if @finished
    return false if dt <= 0.0_f32

    @elapsed += dt
    life = Math.max(@lifetime, 0.40_f32)
    fade_in = Math.min(0.28_f32, life * 0.25_f32)
    fade_out = Math.min(1.60_f32, life * 0.35_f32)

    if @elapsed < fade_in
      @current_opacity = (@elapsed / Math.max(fade_in, 0.01_f32)).clamp(0.0_f32, 1.0_f32)
    elsif @elapsed < (life - fade_out)
      @current_opacity = 1.0_f32
    elsif @elapsed < life
      rem = (life - @elapsed) / Math.max(fade_out, 0.01_f32)
      @current_opacity = (rem * rem).clamp(0.0_f32, 1.0_f32)
    else
      @current_opacity = 0.0_f32
      @finished = true
      apply_cloud_frame!
      if !@pointer.null? && alive?
        queue_free
      end
      return true
    end

    evaluate_player_proximity!(player_pos_override) if !@warmup_silent_mode && @current_opacity > 0.12_f32
    apply_cloud_frame!
    false
  end

  private def resolve_cloud_world_pos : Vector3
    if !@pointer.null? && alive?
      is_inside_tree ? global_position : position
    else
      Vector3.zero
    end
  end

  private def evaluate_player_proximity!(player_pos_override : Vector3?) : Void
    return unless @stink_walk_by_va || @fourth_wall_cloud_va || @itchy_cloud_va

    p_pos : Vector3? = player_pos_override
    if p_pos.nil? && !@pointer.null? && alive?
      if player_3d = MainNode.find_succ_from_context(self)
        raw_p = player_3d.is_inside_tree ? player_3d.global_position : player_3d.position
        p_pos = raw_p + Vector3.new(0.0_f32, 0.85_f32, 0.0_f32)
      end
    end
    return unless target_pos = p_pos

    dist = (target_pos - resolve_cloud_world_pos).length
    inside_now = dist <= @trigger_radius
    if inside_now && !@wizard_inside_cloud
      @wizard_inside_cloud = true
      trigger_proximity_voice!
    elsif !inside_now && dist > (@trigger_radius + 0.45_f32)
      @wizard_inside_cloud = false
    end
  end

  private def trigger_proximity_voice! : Void
    played : DialogLine? = nil
    if @fourth_wall_cloud_va
      played = Dialog::WizardVoices.trigger_fourth_wall_break!
    elsif @stink_walk_by_va
      played = Dialog::WizardVoices.trigger_stink_reaction!
    elsif @itchy_cloud_va
      played = Dialog::WizardVoices.trigger_itchy_reaction!
    end
    if line = played
      @proximity_triggers_count += 1
      @last_triggered_line_id = line.effective_id
    end
  end

  private def build_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    shader : Godot::Shader? = nil
    if Godot::ResourceLoader.exists(Alchemy::POTION_VAPOR_SHADER_PATH)
      shader = Godot::ResourceLoader.load(Alchemy::POTION_VAPOR_SHADER_PATH).godot_as?(Godot::Shader)
    end

    @card_materials.clear
    diam = Math.max(@cloud_radius * 2.0_f32, 0.80_f32)
    offsets = StaticArray[
      Vector3.new(0.0_f32, 0.12_f32, 0.0_f32),
      Vector3.new(0.24_f32, 0.28_f32, -0.18_f32),
      Vector3.new(-0.22_f32, 0.22_f32, 0.20_f32),
    ]
    scales = StaticArray[1.0_f32, 0.86_f32, 0.82_f32]

    CARD_COUNT.times do |i|
      nm = "VaporCard_#{i}"
      mi = get_node_or_null(nm).try(&.godot_as?(Godot::MeshInstance3D))
      if mi.nil? || !mi.not_nil!.alive?
        mi = Godot.create(Godot::MeshInstance3D)
        mi.set_name(nm)
        add_child(mi)
      end
      card = mi.not_nil!
      q = Godot::QuadMesh.create
      q.size = Vector2.new(diam * scales[i], diam * 1.15_f32 * scales[i])
      card.set_mesh(q)
      card.set("cast_shadow", 0_i64)
      card.set_position(offsets[i])

      if sh = shader
        mat = Godot::ShaderMaterial.create
        mat.set_shader(sh)
        mat.call("set_shader_parameter", "time_offset", @seed_offset + i.to_f32 * 2.37_f32)
        card.set_material_override(mat)
        @card_materials << mat
      end
    end

    vl = get_node_or_null("VaporLight").try(&.godot_as?(Godot::OmniLight3D))
    if vl.nil? || !vl.not_nil!.alive?
      vl = Godot.create(Godot::OmniLight3D)
      vl.set_name("VaporLight")
      add_child(vl)
    end
    light = vl.not_nil!
    light.set("light_color", @primary_color)
    light.set("omni_range", (@cloud_radius * 2.4_f32).to_f64)
    light.set("light_energy", 1.15_f64)
    @vapor_light = light

    sync_shader_parameters!
  end

  private def sync_shader_parameters! : Void
    @card_materials.each_with_index do |mat, idx|
      next if mat.pointer.null? || !mat.alive?
      mat.call("set_shader_parameter", "primary_color", @primary_color)
      mat.call("set_shader_parameter", "secondary_color", @secondary_color)
      mat.call("set_shader_parameter", "dual_color_mix", @dual_color_mix)
      mat.call("set_shader_parameter", "has_healing_crosses", @has_healing_crosses && idx == 0)
      mat.call("set_shader_parameter", "has_dissolving_eyes", @has_dissolving_eyes && idx <= 1)
      mat.call("set_shader_parameter", "has_stink_lines", @has_stink_lines && idx == 0)
      mat.call("set_shader_parameter", "has_hot_lines", @has_hot_lines && idx <= 1)
    end
    if (l = @vapor_light) && !l.pointer.null? && l.alive?
      l.set("light_color", @primary_color)
    end
  end

  private def apply_cloud_frame! : Void
    return if @pointer.null? || !alive?
    grow = (0.72_f32 + 0.36_f32 * (@elapsed / Math.max(@lifetime, 1.0_f32)).clamp(0.0_f32, 1.0_f32))
    set_scale(Vector3.new(grow, grow, grow))

    @card_materials.each_with_index do |mat, idx|
      next if mat.pointer.null? || !mat.alive?
      layer_mul = idx == 0 ? 0.92_f32 : 0.58_f32
      mat.call("set_shader_parameter", "cloud_opacity", @current_opacity * layer_mul)
    end
    if (l = @vapor_light) && !l.pointer.null? && l.alive?
      l.set("light_energy", (1.15_f32 * @current_opacity).to_f64)
    end
  end
end

# ==============================================================================
# MeadowGrassPatch — Surface-Aligned 3D Grass Carpet (Disappears After ~2 Mins)
# ==============================================================================
node MeadowGrassPatch < Node3D do
  BLADE_COUNT   =   116
  SPROUT_SEC    =  0.48_f32
  WITHER_SEC    =  3.00_f32

  @[Export(range: 0.3_f32..3.0_f32, step: 0.05_f32)]
  property patch_radius : Float32 = 1.02_f32

  @[Export(range: 1.0_f32..300.0_f32, step: 1.0_f32)]
  property lifetime : Float32 = Alchemy::MEADOW_GRASS_DEFAULT_LIFE

  getter elapsed : Float32 = 0.0_f32
  getter current_growth : Float32 = 0.0_f32
  getter blade_count : Int32 = BLADE_COUNT
  getter? finished : Bool = false

  @rng : Random = Random.new(0x5EAD_6A55_u64)
  @grass_mesh_instance : Godot::MeshInstance3D? = nil
  @shader_mat : Godot::ShaderMaterial? = nil

  def grass_mesh_instance : Godot::MeshInstance3D?
    @grass_mesh_instance
  end

  def shader_material : Godot::ShaderMaterial?
    @shader_mat
  end

  def seed_rng!(seed : UInt64) : Void
    @rng = Random.new(seed)
  end

  def align_to_surface!(hit_pos : Vector3, hit_normal : Vector3) : Void
    return if @pointer.null? || !alive?
    n = hit_normal.length_squared > 0.0001_f32 ? hit_normal.normalized : Vector3::UP
    xf = Transform3D.new(Alchemy.surface_aligned_basis(n), hit_pos + n * 0.012_f32)
    if is_inside_tree
      self.global_transform = xf
    else
      self.transform = xf
    end
  end

  def _ready : Void
    build_grass_carpet!
    apply_growth_frame!
    set_process(!Godot.editor_hint?) unless @pointer.null? || !alive?
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_grass!(delta.to_f32)
  end

  def step_grass!(dt : Float32) : Bool
    return true if @finished
    return false if dt <= 0.0_f32

    @elapsed += dt
    life = Math.max(@lifetime, 1.0_f32)
    wither_start = Math.max(life - WITHER_SEC, SPROUT_SEC)

    if @elapsed < SPROUT_SEC
      t = (@elapsed / SPROUT_SEC).clamp(0.0_f32, 1.0_f32)
      @current_growth = 1.0_f32 - (1.0_f32 - t) * (1.0_f32 - t)
    elsif @elapsed < wither_start
      @current_growth = 1.0_f32
    elsif @elapsed < life
      rem = ((life - @elapsed) / Math.max(life - wither_start, 0.05_f32)).clamp(0.0_f32, 1.0_f32)
      @current_growth = rem * rem
    else
      @current_growth = 0.0_f32
      @finished = true
      apply_growth_frame!
      if !@pointer.null? && alive?
        queue_free
      end
      return true
    end

    apply_growth_frame!
    false
  end

  private def build_grass_carpet! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    mi = get_node_or_null("GrassCarpetMesh").try(&.godot_as?(Godot::MeshInstance3D))
    if mi.nil? || !mi.not_nil!.alive?
      mi = Godot.create(Godot::MeshInstance3D)
      mi.set_name("GrassCarpetMesh")
      add_child(mi)
    end
    m_inst = mi.not_nil!

    mesh = Godot.create(Godot::ArrayMesh)
    st = Godot.create(Godot::SurfaceTool)
    st.begin(Godot::Mesh::PrimitiveType::PrimitiveTriangles)

    rad = Math.max(@patch_radius, 0.25_f32)
    BLADE_COUNT.times do |i|
      # Golden-angle disc distribution with organic jitter so center is lush and edges feather naturally
      frac = (i.to_f32 + 0.5_f32) / BLADE_COUNT.to_f32
      r_norm = Math.sqrt(frac).to_f32 * (0.86_f32 + @rng.next_float.to_f32 * 0.18_f32)
      theta = i.to_f32 * 2.3999632_f32 + (@rng.next_float.to_f32 - 0.5_f32) * 0.35_f32
      bx = Math.cos(theta).to_f32 * rad * r_norm
      bz = Math.sin(theta).to_f32 * rad * r_norm

      edge_taper = (1.15_f32 - r_norm * 0.58_f32).clamp(0.42_f32, 1.15_f32)
      blade_h = (0.20_f32 + @rng.next_float.to_f32 * 0.19_f32) * edge_taper
      half_w = (0.022_f32 + @rng.next_float.to_f32 * 0.014_f32)
      yaw = @rng.next_float.to_f32 * Math::PI.to_f32 * 2.0_f32
      lean = 0.04_f32 + @rng.next_float.to_f32 * 0.07_f32

      dx = Math.cos(yaw).to_f32 * half_w
      dz = Math.sin(yaw).to_f32 * half_w
      lx = -Math.sin(yaw).to_f32 * lean
      lz = Math.cos(yaw).to_f32 * lean
      n_blade = Vector3.new(-Math.sin(yaw).to_f32, 0.35_f32, Math.cos(yaw).to_f32).normalized

      p_left = Vector3.new(bx - dx, 0.0_f32, bz - dz)
      p_right = Vector3.new(bx + dx, 0.0_f32, bz + dz)
      p_mid_l = Vector3.new(bx - dx * 0.58_f32 + lx * 0.42_f32, blade_h * 0.52_f32, bz - dz * 0.58_f32 + lz * 0.42_f32)
      p_mid_r = Vector3.new(bx + dx * 0.58_f32 + lx * 0.42_f32, blade_h * 0.52_f32, bz + dz * 0.58_f32 + lz * 0.42_f32)
      p_tip = Vector3.new(bx + lx, blade_h, bz + lz)

      phase_col = Color.new(@rng.next_float.to_f32, 1.0_f32, 1.0_f32, 1.0_f32)

      # Lower quad (2 triangles) + tapered upper tip triangle
      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(0.0_f32, 1.0_f32))
      st.add_vertex(p_left)

      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(0.0_f32, 0.48_f32))
      st.add_vertex(p_mid_l)

      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(1.0_f32, 1.0_f32))
      st.add_vertex(p_right)

      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(1.0_f32, 1.0_f32))
      st.add_vertex(p_right)

      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(0.0_f32, 0.48_f32))
      st.add_vertex(p_mid_l)

      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(1.0_f32, 0.48_f32))
      st.add_vertex(p_mid_r)

      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(0.0_f32, 0.48_f32))
      st.add_vertex(p_mid_l)

      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(0.5_f32, 0.0_f32))
      st.add_vertex(p_tip)

      st.set_color(phase_col)
      st.set_normal(n_blade)
      st.set_uv(Vector2.new(1.0_f32, 0.48_f32))
      st.add_vertex(p_mid_r)
    end

    st.commit(mesh)
    m_inst.set_mesh(mesh)
    m_inst.set("cast_shadow", 0_i64)

    if Godot::ResourceLoader.exists(Alchemy::MEADOW_GRASS_SHADER_PATH)
      if sh = Godot::ResourceLoader.load(Alchemy::MEADOW_GRASS_SHADER_PATH).godot_as?(Godot::Shader)
        mat = Godot::ShaderMaterial.create
        mat.set_shader(sh)
        m_inst.set_material_override(mat)
        @shader_mat = mat
      end
    end

    @grass_mesh_instance = m_inst
  end

  private def apply_growth_frame! : Void
    return if @pointer.null? || !alive?
    g = @current_growth.clamp(0.0_f32, 1.2_f32)
    if (mat = @shader_mat) && !mat.pointer.null? && mat.alive?
      mat.call("set_shader_parameter", "growth", g)
    else
      set_scale(Vector3.new(1.0_f32, Math.max(g, 0.01_f32), 1.0_f32))
    end
  end
end

# ==============================================================================
# SunshineFlashVfx — Radiant 3D Golden Flash + Screen Wash (`liquid_sunshine`)
# ==============================================================================
node SunshineFlashVfx < Node3D do
  @[Export(range: 0.15_f32..3.0_f32, step: 0.05_f32)]
  property duration : Float32 = 0.68_f32

  @[Export(range: 2.0_f32..30.0_f32, step: 0.5_f32)]
  property peak_light_energy : Float32 = 15.0_f32

  @[Export(range: 3.0_f32..30.0_f32, step: 0.5_f32)]
  property flash_range : Float32 = 15.0_f32

  getter elapsed : Float32 = 0.0_f32
  getter current_flash_alpha : Float32 = 1.0_f32
  getter screen_wash_peak : Float32 = 0.82_f32
  getter? finished : Bool = false

  @flash_light : Godot::OmniLight3D? = nil
  @wash_layer : Godot::CanvasLayer? = nil
  @wash_rect : Godot::ColorRect? = nil

  def flash_light : Godot::OmniLight3D?
    @flash_light
  end

  def screen_wash_rect : Godot::ColorRect?
    @wash_rect
  end

  def _ready : Void
    build_visuals!
    apply_flash_frame!
    set_process(!Godot.editor_hint?) unless @pointer.null? || !alive?
  end

  def trigger_screen_wash_from_camera! : Void
    return if @pointer.null? || !alive? || !is_inside_tree
    vp = get_viewport
    if !vp.pointer.null? && vp.alive?
      cam = vp.get_camera_3d
      if !cam.pointer.null? && cam.alive?
        dist = (cam.global_position - global_position).length
        atten = (1.0_f32 - (dist / 16.0_f32)).clamp(0.18_f32, 1.0_f32)
        @screen_wash_peak = 0.88_f32 * atten
      end
    end
    apply_flash_frame!
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_flash!(delta.to_f32)
  end

  def step_flash!(dt : Float32) : Bool
    return true if @finished
    return false if dt <= 0.0_f32

    @elapsed += dt
    dur = Math.max(@duration, 0.10_f32)
    t = (@elapsed / dur).clamp(0.0_f32, 1.0_f32)
    rem = 1.0_f32 - t
    @current_flash_alpha = (rem * rem).clamp(0.0_f32, 1.0_f32)
    apply_flash_frame!

    if t >= 1.0_f32
      @finished = true
      if !@pointer.null? && alive?
        queue_free
      end
      return true
    end
    false
  end

  private def build_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    fl = get_node_or_null("SunshineOmniLight").try(&.godot_as?(Godot::OmniLight3D))
    if fl.nil? || !fl.not_nil!.alive?
      fl = Godot.create(Godot::OmniLight3D)
      fl.set_name("SunshineOmniLight")
      add_child(fl)
    end
    light = fl.not_nil!
    light.set("light_color", Color.new(1.0_f32, 0.94_f32, 0.68_f32, 1.0_f32))
    light.set("omni_range", @flash_range.to_f64)
    light.set("light_energy", @peak_light_energy.to_f64)
    @flash_light = light

    layer = get_node_or_null("SunshineScreenLayer").try(&.godot_as?(Godot::CanvasLayer))
    if layer.nil? || !layer.not_nil!.alive?
      layer = Godot.create(Godot::CanvasLayer)
      layer.set_name("SunshineScreenLayer")
      layer.set_layer(95_i64)
      add_child(layer)
    end
    cl = layer.not_nil!
    @wash_layer = cl

    rect = cl.get_node_or_null("SunshineWashRect").try(&.godot_as?(Godot::ColorRect))
    if rect.nil? || !rect.not_nil!.alive?
      rect = Godot.create(Godot::ColorRect)
      rect.set_name("SunshineWashRect")
      cl.add_child(rect)
    end
    cr = rect.not_nil!
    cr.set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    cr.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    cr.set_color(Color.new(1.0_f32, 0.96_f32, 0.76_f32, @screen_wash_peak))
    @wash_rect = cr
  end

  private def apply_flash_frame! : Void
    return if @pointer.null? || !alive?
    if (l = @flash_light) && !l.pointer.null? && l.alive?
      l.set("light_energy", (@peak_light_energy * @current_flash_alpha).to_f64)
    end
    if (cr = @wash_rect) && !cr.pointer.null? && cr.alive?
      a = (@screen_wash_peak * @current_flash_alpha * @current_flash_alpha).clamp(0.0_f32, 1.0_f32)
      cr.set_color(Color.new(1.0_f32, 0.96_f32, 0.76_f32, a))
      cr.set_visible(a > 0.004_f32)
    end
  end
end
