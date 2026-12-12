# ==============================================================================
# Master Ingredient System, Procedural Flat Sprite Swatches & FGD Auto-Sync
# ==============================================================================

module Alchemy
  DEFAULT_INGREDIENTS_PATH = "res://resources/master_ingredients.tres"
  DEFAULT_PROJECT_FGD_PATH = "res://fgd/7dayfps_fgd.tres"
  FGD_SYNC_SCRIPT_PATH     = "res://scripts/fgd_ingredient_sync.gd"
  INGREDIENTS_TEX_DIR      = "res://textures/ingredients"

  @@raw_texture_cache = Hash(String, Godot::Texture2D).new
  @@raw_tex_hook_registered : Bool = false

  private def self.ensure_raw_tex_shutdown_hook! : Void
    return if @@raw_tex_hook_registered
    @@raw_tex_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@raw_texture_cache.clear
    end
  end

  # Loads a `Texture2D` from `res_path` via `ResourceLoader`, falling back to
  # direct `Image.load_from_file` (cached) if Godot hasn't generated `.import` yet.
  def self.load_texture_safe(res_path : String) : Godot::Texture2D?
    clean = res_path.strip
    return nil if clean.empty? || !Godot::Bridge.init_done?
    ensure_raw_tex_shutdown_hook!

    if cached = @@raw_texture_cache[clean]?
      return cached if !cached.pointer.null? && cached.alive?
    end

    if Godot::ResourceLoader.exists(clean)
      res = Godot::ResourceLoader.load(clean)
      if !res.pointer.null?
        if tex = res.godot_as?(Godot::Texture2D)
          @@raw_texture_cache[clean] = tex
          return tex
        end
      end
    end

    if Godot::FileAccess.file_exists(clean)
      img = Godot::Image.load_from_file(clean)
      if !img.pointer.null? && !img.is_empty
        tex = Godot::ImageTexture.create_from_image(img)
        if !tex.pointer.null?
          @@raw_texture_cache[clean] = tex
          return tex
        end
      end
    end
    nil
  end

  # Canonical snake_case ID normalizer (strips apostrophes so `"Imp's Tail"` -> `"imps_tail"`).
  def self.normalize_ingredient_id(raw : String) : String
    raw.strip.downcase.gsub(/['’]+/, "").gsub(/[^a-z0-9_]+/, "_").gsub(/^_+|_+$/, "")
  end

  # Returns `true` when `raw` identifies a crushed herbal paste (`*_paste`).
  def self.paste_ingredient_id?(raw : String) : Bool
    normalize_ingredient_id(raw).ends_with?("_paste")
  end

  # Resolves convention sprite paths inside `res://textures/ingredients/<id>.png`
  # (or `res://textures/<id>.png`) when present in the project.
  def self.default_texture_path_for(ingredient_id : String) : String?
    clean = normalize_ingredient_id(ingredient_id)
    return nil if clean.empty?

    candidates = {
      "#{INGREDIENTS_TEX_DIR}/#{clean}.png",
      "res://textures/#{clean}.png",
    }
    if Godot::Bridge.init_done?
      candidates.each do |candidate|
        return candidate if Godot::ResourceLoader.exists(candidate) || Godot::FileAccess.file_exists(candidate)
      end
    else
      candidates.each do |candidate|
        disk_rel = candidate.lchop("res://")
        return candidate if File.exists?(disk_rel)
      end
    end
    nil
  end

  def self.load_default_texture_for(ingredient_id : String) : Godot::Texture2D?
    if path = default_texture_path_for(ingredient_id)
      return load_texture_safe(path)
    end
    nil
  end

  # Pure-Crystal value mirror of an `IngredientDef` usable in both Godot runtime
  # and headless unit specs without requiring live `RefCounted` allocation.
  struct IngredientSpec
    property id : String
    property display_name : String
    property description : String
    property color : Godot::Color
    property viscosity : Float32
    property fill_delta : Float32
    property world_size : Float32
    property generate_fgd_entity : Bool
    property is_potion : Bool
    property flask_id : String
    property flask_fill : Float32

    def initialize(
      @id : String,
      @display_name : String,
      @color : Godot::Color,
      @viscosity : Float32 = 0.22_f32,
      @fill_delta : Float32 = 0.14_f32,
      @world_size : Float32 = 0.28_f32,
      @generate_fgd_entity : Bool = true,
      @description : String = "",
      @is_potion : Bool = false,
      @flask_id : String = "",
      @flask_fill : Float32 = PotionFlasks::DEFAULT_FLASK_FILL,
    )
    end

    def potion? : Bool
      @is_potion
    end

    def effective_flask_id : String
      return "" unless potion?
      clean = Alchemy.canonical_flask_id(@flask_id)
      return clean unless clean.empty?
      def_id = Alchemy.canonical_flask_id(FlaskList.load_master.default_flask_id)
      def_id.empty? ? "test_tube" : def_id
    end

    def flask_profile : FlaskProfile?
      return nil unless potion?
      FlaskList.load_master.resolve_profile(effective_flask_id)
    end

    def flask? : Bool
      !flask_profile.nil?
    end
  end

  # Canonical starter ingredient list (exact specifications — no extra generated items).
  def self.starter_ingredient_specs : ::Array(IngredientSpec)
    [
      IngredientSpec.new(
        id: "greenleaf",
        display_name: "Greenleaf",
        color: Godot::Color.new(0.18_f32, 0.80_f32, 0.44_f32, 1.0_f32),
        viscosity: 0.20_f32,
        fill_delta: 0.14_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Fresh alchemical herb leaf."
      ),
      IngredientSpec.new(
        id: "demonweed",
        display_name: "Demonweed",
        color: Godot::Color.new(0.62_f32, 0.16_f32, 0.82_f32, 1.0_f32),
        viscosity: 0.30_f32,
        fill_delta: 0.14_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Volatile barbed weed. Reacts violently when doubled."
      ),
      IngredientSpec.new(
        id: "skullcap",
        display_name: "Skullcap",
        color: Godot::Color.new(0.24_f32, 0.44_f32, 0.92_f32, 1.0_f32),
        viscosity: 0.26_f32,
        fill_delta: 0.14_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Bitter azure cavern herb with a hood-shaped blossom."
      ),
      IngredientSpec.new(
        id: "greenleaf_paste",
        display_name: "Greenleaf Paste",
        color: Godot::Color.new(0.11_f32, 0.62_f32, 0.33_f32, 1.0_f32),
        viscosity: 0.68_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Thick herbal paste formed by shaking two Greenleafs together."
      ),
      IngredientSpec.new(
        id: "skullcap_paste",
        display_name: "Skullcap Paste",
        color: Godot::Color.new(0.15_f32, 0.28_f32, 0.72_f32, 1.0_f32),
        viscosity: 0.72_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Dense herbal paste formed by shaking two Skullcaps together."
      ),
      IngredientSpec.new(
        id: "honeyfrond",
        display_name: "Honeyfrond",
        color: Godot::Color.new(0.96_f32, 0.74_f32, 0.14_f32, 1.0_f32),
        viscosity: 0.34_f32,
        fill_delta: 0.14_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Nectar-laden golden frond dripping with sweet alchemical resin."
      ),
      IngredientSpec.new(
        id: "honeyfrond_paste",
        display_name: "Honeyfrond Paste",
        color: Godot::Color.new(0.78_f32, 0.48_f32, 0.08_f32, 1.0_f32),
        viscosity: 0.76_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Sticky amber paste concentrated from crushed Honeyfronds."
      ),
      IngredientSpec.new(
        id: "imps_tail",
        display_name: "Imp's Tail",
        color: Godot::Color.new(0.90_f32, 0.26_f32, 0.56_f32, 1.0_f32),
        viscosity: 0.38_f32,
        fill_delta: 0.16_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Spade-tipped fiendish tail still twitching with brimstone heat."
      ),
      IngredientSpec.new(
        id: "eye_of_beholding",
        display_name: "Eye of Beholding",
        color: Godot::Color.new(0.78_f32, 0.56_f32, 0.96_f32, 1.0_f32),
        viscosity: 0.44_f32,
        fill_delta: 0.18_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Unblinking aberrant eyeball pulsing with arcane awareness."
      ),
      IngredientSpec.new(
        id: "essence_of_imp",
        display_name: "Essence of Imp",
        color: Godot::Color.new(0.98_f32, 0.46_f32, 0.16_f32, 1.0_f32),
        viscosity: 0.32_f32,
        fill_delta: 0.20_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Concentrated mischievous essence distilled from an Imp's Tail.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.66_f32
      ),
      IngredientSpec.new(
        id: "essence_of_gaze",
        display_name: "Essence of Gaze",
        color: Godot::Color.new(0.18_f32, 0.82_f32, 0.96_f32, 1.0_f32),
        viscosity: 0.30_f32,
        fill_delta: 0.20_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Luminous clairvoyant essence extracted from an Eye of Beholding.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.66_f32
      ),
      IngredientSpec.new(
        id: "essence_of_hell",
        display_name: "Essence of Hell",
        color: Godot::Color.new(0.68_f32, 0.08_f32, 0.18_f32, 1.0_f32),
        viscosity: 0.48_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Seething infernal essence radiating abyssal heat.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.74_f32
      ),
      IngredientSpec.new(
        id: "basic_salve",
        display_name: "Basic Salve",
        color: Godot::Color.new(0.38_f32, 0.88_f32, 0.62_f32, 1.0_f32),
        viscosity: 0.36_f32,
        fill_delta: 0.18_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Soothing salve brewed from a single shaken Greenleaf.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "concentrated_salve",
        display_name: "Concentrated Salve",
        color: Godot::Color.new(0.16_f32, 0.96_f32, 0.78_f32, 1.0_f32),
        viscosity: 0.50_f32,
        fill_delta: 0.30_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Potent salve brewed by folding an extra Greenleaf into Basic Salve.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.76_f32
      ),
      IngredientSpec.new(
        id: "failed_brew",
        display_name: "Failed Brew",
        color: Godot::Color.new(0.32_f32, 0.28_f32, 0.23_f32, 1.0_f32),
        viscosity: 0.86_f32,
        fill_delta: 0.18_f32,
        world_size: 0.32_f32,
        generate_fgd_entity: true,
        description: "Inert, murky alchemical sludge produced by an invalid combination.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.58_f32
      ),
      IngredientSpec.new(
        id: "super_concetrated_salve",
        display_name: "Super Concentrated Salve",
        color: Godot::Color.new(0.08_f32, 0.96_f32, 0.86_f32, 1.0_f32),
        viscosity: 0.58_f32,
        fill_delta: 0.34_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Ultra-potent restorative salve brewed by infusing Greenleaf Paste into Concentrated Salve.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "bombshine",
        display_name: "Boomshine",
        color: Godot::Color.new(0.96_f32, 0.76_f32, 0.34_f32, 1.0_f32),
        viscosity: 0.34_f32,
        fill_delta: 0.32_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Volatile explosive brew crafted by folding two Demonweeds sequentially into Skullcap Paste. Explodes on contact when tossed.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "spider",
        display_name: "Spider",
        color: Godot::Color.new(0.16_f32, 0.12_f32, 0.18_f32, 1.0_f32),
        viscosity: 0.42_f32,
        fill_delta: 0.18_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Cavern web spider blasted loose from its web."
      ),
      IngredientSpec.new(
        id: "mandrake",
        display_name: "Mandrake",
        color: Godot::Color.new(0.64_f32, 0.38_f32, 0.24_f32, 1.0_f32),
        viscosity: 0.40_f32,
        fill_delta: 0.18_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Thick little chonky dude, cries if out of the soil for too long."
      ),
      IngredientSpec.new(
        id: "potion_of_hot_ass",
        display_name: "Potion of Hot Ass",
        color: Godot::Color.new(0.54_f32, 0.75_f32, 0.31_f32, 1.0_f32),
        viscosity: 0.42_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "A demon's fart distilled, purified, and enhanced for maximum potency.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.72_f32
      ),
      IngredientSpec.new(
        id: "potion_of_the_third_eye",
        display_name: "Potion of the Third Eye",
        color: Godot::Color.new(0.22_f32, 0.19_f32, 0.98_f32, 1.0_f32),
        viscosity: 0.46_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Opens your third eye. This is probably not a good thing.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.74_f32
      ),
      IngredientSpec.new(
        id: "meadow_mead",
        display_name: "Meadow Mead",
        color: Godot::Color.new(0.66_f32, 0.88_f32, 0.22_f32, 1.0_f32),
        viscosity: 0.30_f32,
        fill_delta: 0.22_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Refreshing herbal tonic that tastes faintly of lawn clippings and bad decisions. Cures nothing, pairs well with cheese.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.74_f32
      ),
      IngredientSpec.new(
        id: "wizards_nyquil",
        display_name: "Wizard's NyQuil",
        color: Godot::Color.new(0.36_f32, 0.49_f32, 0.98_f32, 1.0_f32),
        viscosity: 0.44_f32,
        fill_delta: 0.22_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Knocks the drinker unconscious for fourteen hours. Side effects include vivid prophetic dreams about overdue guild taxes.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.70_f32
      ),
      IngredientSpec.new(
        id: "itchy_salve",
        display_name: "Itchy Salve",
        color: Godot::Color.new(0.48_f32, 0.55_f32, 0.27_f32, 1.0_f32),
        viscosity: 0.56_f32,
        fill_delta: 0.22_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Technically a soothing topical salve, except for all the microscopic spider hairs suspended inside it.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.66_f32
      ),
      IngredientSpec.new(
        id: "troll_sweat",
        display_name: "Troll Sweat",
        color: Godot::Color.new(0.45_f32, 0.72_f32, 0.09_f32, 1.0_f32),
        viscosity: 0.78_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Thick regenerative unguent that smells aggressively like a goblin locker room after a three-day siege.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.78_f32
      ),
      IngredientSpec.new(
        id: "liquid_sunshine",
        display_name: "Liquid Sunshine",
        color: Godot::Color.new(1.00_f32, 0.83_f32, 0.23_f32, 1.0_f32),
        viscosity: 0.24_f32,
        fill_delta: 0.18_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Bottled golden optimism distilled from a single Honeyfrond. Attracts every wasp within three miles.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.70_f32
      ),
      IngredientSpec.new(
        id: "heartburn_hooch",
        display_name: "Heartburn Hooch",
        color: Godot::Color.new(1.00_f32, 0.42_f32, 0.10_f32, 1.0_f32),
        viscosity: 0.32_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Sweet going down, volcanic coming back up. Banned in seven wizard taverns.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "toddlers_temper",
        display_name: "Toddler's Temper",
        color: Godot::Color.new(0.97_f32, 0.51_f32, 0.67_f32, 1.0_f32),
        viscosity: 0.52_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Pure weaponized sugar rush obtained by feeding sweet golden nectar to a screaming root vegetable.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.72_f32
      ),
      IngredientSpec.new(
        id: "bottled_cobweb",
        display_name: "Bottled Cobweb",
        color: Godot::Color.new(0.85_f32, 0.87_f32, 0.91_f32, 1.0_f32),
        viscosity: 0.88_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Impossibly sticky alchemical glue. Do not drink unless you want your ribs permanently laminated.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.66_f32
      ),
      IngredientSpec.new(
        id: "goblin_hair_gel",
        display_name: "Goblin Hair Gel",
        color: Godot::Color.new(0.90_f32, 0.29_f32, 0.50_f32, 1.0_f32),
        viscosity: 0.85_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Holds mohawks upright through category-five fireballs. Mildly sentient.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.76_f32
      ),
      IngredientSpec.new(
        id: "liquid_migraine",
        display_name: "Liquid Migraine",
        color: Godot::Color.new(0.23_f32, 0.36_f32, 0.86_f32, 1.0_f32),
        viscosity: 0.26_f32,
        fill_delta: 0.18_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Distilled essence of walking into the alchemy lab and immediately forgetting why you came in.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.64_f32
      ),
      IngredientSpec.new(
        id: "potion_of_overthinking",
        display_name: "Potion of Overthinking",
        color: Godot::Color.new(0.47_f32, 0.31_f32, 0.95_f32, 1.0_f32),
        viscosity: 0.38_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Grants crystal-clear recall of every awkward thing you said at the apprentice mixer twelve years ago.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.72_f32
      ),
      IngredientSpec.new(
        id: "sludge_of_regret",
        display_name: "Sludge of Regret",
        color: Godot::Color.new(0.17_f32, 0.40_f32, 0.44_f32, 1.0_f32),
        viscosity: 0.84_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Two perfectly good herbal pastes mashed into something with the flavor and structural integrity of wet mortar.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.80_f32
      ),
      IngredientSpec.new(
        id: "widows_whisper",
        display_name: "Widow's Whisper",
        color: Godot::Color.new(0.37_f32, 0.15_f32, 0.80_f32, 1.0_f32),
        viscosity: 0.50_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Velvety dark draught favored by dramatic court alchemists who monologue before dinner.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.64_f32
      ),
      IngredientSpec.new(
        id: "demon_spit",
        display_name: "Demon Spit",
        color: Godot::Color.new(0.75_f32, 0.29_f32, 0.86_f32, 1.0_f32),
        viscosity: 0.28_f32,
        fill_delta: 0.18_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "A single shaken Demonweed yields a fizzy purple mouthwash that smells of singed eyebrows and bad intentions.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.62_f32
      ),
      IngredientSpec.new(
        id: "lukewarm_purgatory",
        display_name: "Lukewarm Purgatory",
        color: Godot::Color.new(0.69_f32, 0.59_f32, 0.99_f32, 1.0_f32),
        viscosity: 0.30_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Healing and cursing cancel each other out completely, leaving room-temperature tap water that quietly judges you.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.70_f32
      ),
      IngredientSpec.new(
        id: "bottled_tantrum",
        display_name: "Bottled Tantrum",
        color: Godot::Color.new(0.85_f32, 0.42_f32, 0.22_f32, 1.0_f32),
        viscosity: 0.42_f32,
        fill_delta: 0.20_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Muffled screaming echoes faintly inside the glass whenever you tilt the flask.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "hush_syrup",
        display_name: "Hush Syrup",
        color: Godot::Color.new(0.61_f32, 0.21_f32, 0.71_f32, 1.0_f32),
        viscosity: 0.60_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Finally convinces a Bottled Tantrum to take a nap. Tastes like cherry cough drops and potting soil.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "dad_bod_draught",
        display_name: "Dad Bod Draught",
        color: Godot::Color.new(0.76_f32, 0.52_f32, 0.30_f32, 1.0_f32),
        viscosity: 0.62_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Brewed from a thick little chonky dude. Grants unshakable confidence while standing near a charcoal grill.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.78_f32
      ),
      IngredientSpec.new(
        id: "arachnid_espresso",
        display_name: "Arachnid Espresso",
        color: Godot::Color.new(0.22_f32, 0.15_f32, 0.20_f32, 1.0_f32),
        viscosity: 0.36_f32,
        fill_delta: 0.18_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Eight legs' worth of jittery energy per sip. Your eyelids may vibrate audibly.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.62_f32
      ),
      IngredientSpec.new(
        id: "caramel_crawlchiato",
        display_name: "Caramel Crawlchiato",
        color: Godot::Color.new(0.69_f32, 0.45_f32, 0.27_f32, 1.0_f32),
        viscosity: 0.48_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Artisanal dungeon cold brew. Costs twelve gold pieces and still has legs floating in the foam.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.76_f32
      ),
      IngredientSpec.new(
        id: "thermonuclear_colon",
        display_name: "Thermonuclear Colon",
        color: Godot::Color.new(0.72_f32, 1.00_f32, 0.08_f32, 1.0_f32),
        viscosity: 0.40_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Weaponized Potion of Hot Ass pushed far past guild safety regulations. The wizard council begs you to stop.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.76_f32
      ),
      IngredientSpec.new(
        id: "devils_hot_sauce",
        display_name: "Devil's Hot Sauce",
        color: Godot::Color.new(0.94_f32, 0.24_f32, 0.24_f32, 1.0_f32),
        viscosity: 0.54_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Sweet brimstone glaze. One drop ruins a cauldron of stew; two drops strip rust off plate armor.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "gremlin_juice",
        display_name: "Gremlin Juice",
        color: Godot::Color.new(0.94_f32, 0.24_f32, 0.42_f32, 1.0_f32),
        viscosity: 0.35_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Compels the drinker to reorganize somebody else's potion shelf by smell at three in the morning.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.70_f32
      ),
      IngredientSpec.new(
        id: "staring_contest_champion",
        display_name: "Staring Contest Champion",
        color: Godot::Color.new(0.08_f32, 0.67_f32, 0.75_f32, 1.0_f32),
        viscosity: 0.44_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Prevents blinking for six consecutive days. Eye drops sold separately.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "potion_of_hindsight",
        display_name: "Potion of Hindsight",
        color: Godot::Color.new(0.22_f32, 0.85_f32, 0.66_f32, 1.0_f32),
        viscosity: 0.28_f32,
        fill_delta: 0.22_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Reveals with perfect 20/20 clarity which ingredient you should have added five minutes ago.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.66_f32
      ),
      IngredientSpec.new(
        id: "satans_maple_syrup",
        display_name: "Satan's Maple Syrup",
        color: Godot::Color.new(0.71_f32, 0.11_f32, 0.14_f32, 1.0_f32),
        viscosity: 0.82_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Smoky abyssal reduction tailored for cursed waffles. Surprisingly rich finish.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.78_f32
      ),
      IngredientSpec.new(
        id: "abyssal_hangover",
        display_name: "Abyssal Hangover",
        color: Godot::Color.new(0.44_f32, 0.10_f32, 0.36_f32, 1.0_f32),
        viscosity: 0.55_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Skips the fun part of the party entirely and delivers tomorrow morning's regret instantaneously.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.66_f32
      ),
      IngredientSpec.new(
        id: "lawnmower_latte",
        display_name: "Lawnmower Latte",
        color: Godot::Color.new(0.37_f32, 0.85_f32, 0.40_f32, 1.0_f32),
        viscosity: 0.34_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Cold-pressed grass tonic spiked with spider caffeine. Tastes like Saturday morning yardwork at 400 BPM.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.76_f32
      ),
      IngredientSpec.new(
        id: "sleepwalking_draught",
        display_name: "Sleepwalking Draught",
        color: Godot::Color.new(0.41_f32, 0.47_f32, 0.94_f32, 1.0_f32),
        viscosity: 0.40_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Your brain stays sound asleep while your legs sprint laps around the dungeon.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.70_f32
      ),
      IngredientSpec.new(
        id: "flea_collar_elixir",
        display_name: "Flea Collar Elixir",
        color: Godot::Color.new(0.59_f32, 0.67_f32, 0.18_f32, 1.0_f32),
        viscosity: 0.48_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Repels fleas, ticks, mosquitoes, and polite dinner conversation within a forty-foot radius.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.66_f32
      ),
      IngredientSpec.new(
        id: "immortal_armpit",
        display_name: "Immortal Armpit",
        color: Godot::Color.new(0.42_f32, 0.72_f32, 0.08_f32, 1.0_f32),
        viscosity: 0.74_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Grants legendary troll regeneration exclusively to your left armpit. Smells accordingly.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.78_f32
      ),
      IngredientSpec.new(
        id: "wizard_denture_glue",
        display_name: "Wizard Denture Glue",
        color: Godot::Color.new(0.92_f32, 0.89_f32, 0.82_f32, 1.0_f32),
        viscosity: 0.92_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Industrial-strength archmage adhesive. Guaranteed to hold false teeth through Latin incantations.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.74_f32
      ),
      IngredientSpec.new(
        id: "punk_rock_pomade",
        display_name: "Punk Rock Pomade",
        color: Godot::Color.new(0.96_f32, 0.23_f32, 0.47_f32, 1.0_f32),
        viscosity: 0.84_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Spikes your hair so sharply it counts as piercing damage if you headbutt a skeleton.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.74_f32
      ),
      IngredientSpec.new(
        id: "dragon_bile_bourbon",
        display_name: "Dragon Bile Bourbon",
        color: Godot::Color.new(0.95_f32, 0.33_f32, 0.11_f32, 1.0_f32),
        viscosity: 0.34_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Aged zero minutes in a charred imp boot. Melts pewter tankards before the toast finishes.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.70_f32
      ),
      IngredientSpec.new(
        id: "temper_tantrum_xl",
        display_name: "Temper Tantrum XL",
        color: Godot::Color.new(1.00_f32, 0.30_f32, 0.47_f32, 1.0_f32),
        viscosity: 0.56_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Double-concentrated screaming root syrup. Dropping this flask makes nearby gargoyles apologize.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.80_f32
      ),
      IngredientSpec.new(
        id: "imposter_syndrome_tonic",
        display_name: "Imposter Syndrome Tonic",
        color: Godot::Color.new(0.37_f32, 0.29_f32, 0.89_f32, 1.0_f32),
        viscosity: 0.46_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Convinces even a level-ninety archmage that they only passed wizard school due to a clerical error.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.72_f32
      ),
      IngredientSpec.new(
        id: "dungeon_grout",
        display_name: "Dungeon Grout",
        color: Godot::Color.new(0.24_f32, 0.35_f32, 0.36_f32, 1.0_f32),
        viscosity: 0.94_f32,
        fill_delta: 0.30_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "All three noble herbal pastes combined into world-class bathroom tile sealant.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.82_f32
      ),
      IngredientSpec.new(
        id: "goth_phase_elixir",
        display_name: "Goth Phase Elixir",
        color: Godot::Color.new(0.18_f32, 0.07_f32, 0.30_f32, 1.0_f32),
        viscosity: 0.48_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Turns your cloak collar upright and makes you sigh dramatically whenever someone lights a torch.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "beige_limbo",
        display_name: "Beige Limbo",
        color: Godot::Color.new(0.78_f32, 0.75_f32, 0.67_f32, 1.0_f32),
        viscosity: 0.36_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Tastes exactly like waiting in line at the Department of Magical Vehicles.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "hellfire_gargle",
        display_name: "Hellfire Gargle",
        color: Godot::Color.new(0.72_f32, 0.13_f32, 0.43_f32, 1.0_f32),
        viscosity: 0.28_f32,
        fill_delta: 0.24_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Cures bad breath by incinerating every bacteria and taste bud in your mouth.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.66_f32
      ),
      IngredientSpec.new(
        id: "couch_lock_cordial",
        display_name: "Couch-Lock Cordial",
        color: Godot::Color.new(0.56_f32, 0.29_f32, 0.38_f32, 1.0_f32),
        viscosity: 0.66_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Instantly summons a phantom leather recliner and compels you to rest your eyes for 'just five minutes.'",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.76_f32
      ),
      IngredientSpec.new(
        id: "pumpkin_spice_abomination",
        display_name: "Pumpkin Spice Abomination",
        color: Godot::Color.new(0.85_f32, 0.42_f32, 0.15_f32, 1.0_f32),
        viscosity: 0.52_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Seasonal dungeon beverage served in a scarf. Screams softly when stirred with a cinnamon stick.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.76_f32
      ),
      IngredientSpec.new(
        id: "screaming_salad_dressing",
        display_name: "Screaming Salad Dressing",
        color: Godot::Color.new(0.48_f32, 0.63_f32, 0.23_f32, 1.0_f32),
        viscosity: 0.44_f32,
        fill_delta: 0.22_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Zesty vinaigrette with notes of fresh garden herbs and existential root vegetable panic.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.70_f32
      ),
      IngredientSpec.new(
        id: "eight_legged_lemonade",
        display_name: "Eight-Legged Lemonade",
        color: Godot::Color.new(0.83_f32, 0.65_f32, 0.16_f32, 1.0_f32),
        viscosity: 0.30_f32,
        fill_delta: 0.22_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Refreshing sweet-and-crunchy summer cooler, provided you drink it with your eyes tightly shut.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.72_f32
      ),
      IngredientSpec.new(
        id: "eyeball_boba",
        display_name: "Eyeball Boba",
        color: Godot::Color.new(0.73_f32, 0.55_f32, 0.88_f32, 1.0_f32),
        viscosity: 0.64_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Sweet chewy tapioca pearls that blink accusingly up the straw before you sip.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.78_f32
      ),
      IngredientSpec.new(
        id: "pants_on_fire",
        display_name: "Pants on Fire",
        color: Godot::Color.new(1.00_f32, 0.42_f32, 0.08_f32, 1.0_f32),
        viscosity: 0.46_f32,
        fill_delta: 0.30_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Final boss of gastrointestinal alchemy. Merely uncorking the flask voids your robe warranty.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.74_f32
      ),
      IngredientSpec.new(
        id: "buffalo_brimstone",
        display_name: "Buffalo Brimstone",
        color: Godot::Color.new(0.84_f32, 0.16_f32, 0.12_f32, 1.0_f32),
        viscosity: 0.68_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Sticky game-day wing glaze forged in the ninth circle. Blue cheese dressing cannot save you.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.74_f32
      ),
      IngredientSpec.new(
        id: "goblin_mode_elixir",
        display_name: "Goblin Mode Elixir",
        color: Godot::Color.new(0.66_f32, 0.88_f32, 0.12_f32, 1.0_f32),
        viscosity: 0.38_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Unleashes feral 4 AM pantry-raiding energy. You will eat shredded cheese straight from the sack.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.72_f32
      ),
      IngredientSpec.new(
        id: "dry_eye_of_doom",
        display_name: "Dry Eye of Doom",
        color: Godot::Color.new(0.23_f32, 0.77_f32, 0.72_f32, 1.0_f32),
        viscosity: 0.42_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Your unblinking stare becomes so bloodshot and intense that mirrors crack out of sympathy.",
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.68_f32
      ),
      IngredientSpec.new(
        id: "monday_morning_clairvoyance",
        display_name: "Monday Morning Clairvoyance",
        color: Godot::Color.new(0.29_f32, 0.84_f32, 0.66_f32, 1.0_f32),
        viscosity: 0.36_f32,
        fill_delta: 0.26_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Lets you critique everyone else's quest decisions with unbearable smugness after the dungeon collapses.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.70_f32
      ),
      IngredientSpec.new(
        id: "potion_of_fourth_wall",
        display_name: "Potion of the Fourth Wall",
        color: Godot::Color.new(0.44_f32, 0.17_f32, 1.00_f32, 1.0_f32),
        viscosity: 0.50_f32,
        fill_delta: 0.30_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Opens a fourth eye that stares directly out of the monitor at whoever is holding the mouse.",
        is_potion: true,
        flask_id: "triangle_flask",
        flask_fill: 0.78_f32
      ),
      IngredientSpec.new(
        id: "brunch_of_the_damned",
        display_name: "Brunch of the Damned",
        color: Godot::Color.new(0.55_f32, 0.11_f32, 0.14_f32, 1.0_f32),
        viscosity: 0.62_f32,
        fill_delta: 0.30_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Bottomless infernal brunch special. Served with burnt toast and a forty-five-minute wait.",
        is_potion: true,
        flask_id: "round_flask",
        flask_fill: 0.80_f32
      ),
      IngredientSpec.new(
        id: "hair_of_the_hellhound",
        display_name: "Hair of the Hellhound",
        color: Godot::Color.new(0.71_f32, 0.20_f32, 0.16_f32, 1.0_f32),
        viscosity: 0.48_f32,
        fill_delta: 0.28_f32,
        world_size: 0.35_f32,
        generate_fgd_entity: true,
        description: "Attempts to cure an Abyssal Hangover by lighting another fire on top of it. Bold strategy.",
        is_potion: true,
        flask_id: "beaker",
        flask_fill: 0.74_f32
      ),
    ]
  end

  # Generates & caches deterministic flat `32x32` RGBA8 `ImageTexture` swatches
  # so world `Sprite3D` items and HUD cards work cleanly without external art files.
  module PlaceholderTextures
    @@cache = Hash(String, Godot::ImageTexture).new
    @@orb_tex : Godot::ImageTexture? = nil
    @@hook_registered : Bool = false

    private def self.ensure_shutdown_hook! : Void
      return if @@hook_registered
      @@hook_registered = true
      Godot::Bridge.register_shutdown_callback do
        @@cache.clear
        @@orb_tex = nil
      end
    end

    def self.for_color(id : String, col : Godot::Color, size : Int32 = 32) : Godot::ImageTexture?
      return nil unless Godot::Bridge.init_done?
      ensure_shutdown_hook!

      r8 = (col.r.to_f32.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255).to_u8
      g8 = (col.g.to_f32.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255).to_u8
      b8 = (col.b.to_f32.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255).to_u8
      key = "#{id}:#{r8}:#{g8}:#{b8}:#{size}"

      if cached = @@cache[key]?
        return cached if !cached.pointer.null? && cached.alive?
      end

      w = Math.max(size, 8)
      h = Math.max(size, 8)
      buf = Bytes.new(w * h * 4, 0_u8)

      dark_r = (r8.to_i32 * 38 // 100).clamp(12, 255).to_u8
      dark_g = (g8.to_i32 * 38 // 100).clamp(12, 255).to_u8
      dark_b = (b8.to_i32 * 38 // 100).clamp(12, 255).to_u8

      hi_r = Math.min(255, r8.to_i32 + 58).to_u8
      hi_g = Math.min(255, g8.to_i32 + 58).to_u8
      hi_b = Math.min(255, b8.to_i32 + 58).to_u8

      cx = (w - 1).to_f32 * 0.5_f32
      cy = (h - 1).to_f32 * 0.5_f32
      max_r = Math.min(w, h).to_f32 * 0.44_f32

      h.times do |y|
        w.times do |x|
          idx = (y * w + x) * 4
          # Rounded flat token / diamond-badge silhouette with crisp outline
          dx = (x.to_f32 - cx).abs
          dy = (y.to_f32 - cy).abs
          cheb = Math.max(dx, dy)
          manh = (dx + dy) * 0.70_f32
          dist = Math.max(cheb * 0.85_f32, manh * 0.82_f32)

          if dist > max_r
            buf[idx] = 0_u8
            buf[idx + 1] = 0_u8
            buf[idx + 2] = 0_u8
            buf[idx + 3] = 0_u8
          elsif dist > max_r - 2.0_f32
            buf[idx] = dark_r
            buf[idx + 1] = dark_g
            buf[idx + 2] = dark_b
            buf[idx + 3] = 255_u8
          elsif x + y < (w + h) // 2 - 3 && dist > max_r - 5.2_f32
            buf[idx] = hi_r
            buf[idx + 1] = hi_g
            buf[idx + 2] = hi_b
            buf[idx + 3] = 255_u8
          else
            buf[idx] = r8
            buf[idx + 1] = g8
            buf[idx + 2] = b8
            buf[idx + 3] = 255_u8
          end
        end
      end

      img = Godot::Image.create_from_data(w.to_i64, h.to_i64, false, Godot::Image::Format::FormatRgba8, buf)
      return nil if img.pointer.null?
      tex = Godot::ImageTexture.create_from_image(img)
      return nil if tex.pointer.null?
      @@cache[key] = tex
      tex
    end
  end
end

@[Tool]
resource IngredientDef < Resource do
  @[Export]
  property id : String = "greenleaf"

  @[Export]
  property display_name : String = "Greenleaf"

  @[ExportMultiline]
  property description : String = ""

  @[Export]
  property color : Color = Color.new(0.18_f32, 0.80_f32, 0.44_f32, 1.0_f32)

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property viscosity : Float32 = 0.22_f32

  @[Export(range: 0.02_f32..0.60_f32, step: 0.01_f32)]
  property fill_delta : Float32 = 0.14_f32

  @[Export(range: 0.08_f32..1.50_f32, step: 0.01_f32)]
  property world_size : Float32 = 0.28_f32

  @[Export]
  property generate_fgd_entity : Bool = true

  @[Export]
  property sprite_texture : Godot::Texture2D? = nil

  @[ExportGroup("Potion & Flask")]
  @[Export]
  property is_potion : Bool = false

  @[Export]
  property flask_id : String = ""

  @[Export(range: 0.10_f32..0.95_f32, step: 0.01_f32)]
  property flask_fill : Float32 = 0.68_f32

  @[Export]
  property flask_override : FlaskDef? = nil

  def normalized_id : String
    Alchemy.normalize_ingredient_id(@id)
  end

  def effective_display_name : String
    clean = @display_name.strip
    clean.empty? ? normalized_id : clean
  end

  def potion? : Bool
    @is_potion
  end

  def effective_flask_id : String
    return "" unless potion?
    if (ov = @flask_override) && !ov.pointer.null? && ov.alive?
      oid = ov.normalized_id
      return oid unless oid.empty?
    end
    clean = Alchemy.normalize_flask_id(@flask_id)
    return clean unless clean.empty?
    def_id = Alchemy.normalize_flask_id(FlaskList.load_master.default_flask_id)
    def_id.empty? ? "test_tube" : def_id
  end

  def effective_flask_profile : Alchemy::FlaskProfile?
    return nil unless potion?
    if (ov = @flask_override) && !ov.pointer.null? && ov.alive?
      return ov.to_profile
    end
    FlaskList.load_master.resolve_profile(effective_flask_id)
  end

  def flask_potion? : Bool
    !effective_flask_profile.nil?
  end

  def to_spec : Alchemy::IngredientSpec
    Alchemy::IngredientSpec.new(
      id: normalized_id,
      display_name: effective_display_name,
      color: @color,
      viscosity: @viscosity,
      fill_delta: @fill_delta,
      world_size: @world_size,
      generate_fgd_entity: @generate_fgd_entity,
      description: @description,
      is_potion: potion?,
      flask_id: potion? ? effective_flask_id : @flask_id,
      flask_fill: @flask_fill
    )
  end

  def apply_spec!(spec : Alchemy::IngredientSpec) : self
    @id = spec.id
    @display_name = spec.display_name
    @description = spec.description
    @color = spec.color
    @viscosity = spec.viscosity
    @fill_delta = spec.fill_delta
    @world_size = spec.world_size
    @generate_fgd_entity = spec.generate_fgd_entity
    @is_potion = spec.potion?
    @flask_id = spec.flask_id
    @flask_fill = spec.flask_fill
    self
  end

  def effective_texture : Godot::Texture2D?
    if tex = @sprite_texture
      return tex if !tex.pointer.null? && tex.alive? && !flask_potion?
    end
    if prof = effective_flask_profile
      if ftex = Alchemy::PotionFlasks.composite_texture(prof, @color, @flask_fill)
        return ftex
      end
    end
    if conv_tex = Alchemy.load_default_texture_for(normalized_id)
      @sprite_texture = conv_tex
      return conv_tex
    end
    Alchemy::PlaceholderTextures.for_color(normalized_id, @color)
  end

  def effective_icon_texture : Godot::Texture2D?
    if tex = @sprite_texture
      return tex if !tex.pointer.null? && tex.alive? && !flask_potion?
    end
    if prof = effective_flask_profile
      if itex = Alchemy::PotionFlasks.composite_icon_texture(prof, @color, @flask_fill)
        return itex
      end
    end
    effective_texture
  end
end

@[Tool]
resource PotionDef < IngredientDef do
  godot_initialize do
    @is_potion = true
    @flask_id = "test_tube" if @flask_id.empty?
  end

  def potion? : Bool
    true
  end
end

@[Tool]
resource IngredientList < Resource do
  @[Export]
  property ingredients : ::Array(IngredientDef) = [] of IngredientDef

  @[Export]
  property failed_result_id : String = "failed_brew"

  @[Export]
  property target_fgd : Godot::Resource? = nil

  # Inspector tool button: finds all items in the target FGD list with
  # `get_meta("ingredient") == true`, deletes them, and replaces them with
  # updated `FuncGodotFGDPointClass` definitions from this master list.
  @[ExportToolButton("Sync FGD Ingredients")]
  def sync_fgd_ingredients : Void
    run_fgd_sync
  end

  def run_fgd_sync : Int32
    res = sync_fgd_ingredients!(save_to_disk: true, export_trenchbroom_fgd: true)
    if res[:ok]
      Godot.print("[IngredientList] Synced FGD ingredients (removed #{res[:removed]}, added #{res[:added]}, total #{res[:total]} entities).")
      res[:added]
    else
      Godot.printerr("[IngredientList] Failed to sync FGD ingredients: #{res[:error]}")
      -1
    end
  end

  def populate_defaults : Void
    populate_starter_defaults!
  end

  def populate_starter_defaults! : self
    @ingredients.clear
    Alchemy.starter_ingredient_specs.each do |spec|
      def_res : IngredientDef = spec.potion? ? self.create(PotionDef) : self.create(IngredientDef)
      def_res.apply_spec!(spec)
      if Godot::Bridge.init_done? && !def_res.flask_potion?
        if conv_tex = Alchemy.load_default_texture_for(spec.id)
          def_res.sprite_texture = conv_tex
        end
      end
      @ingredients << def_res
    end
    @failed_result_id = "failed_brew"
    self
  end

  def bind_available_textures! : self
    return self unless Godot::Bridge.init_done?
    @ingredients.each do |ing|
      next if ing.flask_potion?
      cur = ing.sprite_texture
      if cur.nil? || cur.not_nil!.pointer.null? || !cur.not_nil!.alive?
        if conv_tex = Alchemy.load_default_texture_for(ing.normalized_id)
          ing.sprite_texture = conv_tex
        end
      end
    end
    self
  end

  def ensure_defaults_if_empty! : self
    if @ingredients.empty?
      populate_starter_defaults!
    else
      bind_available_textures!
    end
    self
  end

  def find(ingredient_id : String) : IngredientDef?
    key = Alchemy.normalize_ingredient_id(ingredient_id)
    return nil if key.empty?
    @ingredients.find { |item| item.normalized_id == key }
  end

  def find_spec(ingredient_id : String) : Alchemy::IngredientSpec?
    if found = find(ingredient_id)
      return found.to_spec
    end
    key = Alchemy.normalize_ingredient_id(ingredient_id)
    Alchemy.starter_ingredient_specs.find { |s| s.id == key }
  end

  def failed_ingredient : IngredientDef?
    find(@failed_result_id) || find("failed_brew")
  end

  def failed_spec : Alchemy::IngredientSpec
    find_spec(@failed_result_id) ||
      find_spec("failed_brew") ||
      Alchemy::IngredientSpec.new(
        id: "failed_brew",
        display_name: "Failed Brew",
        color: Color.new(0.32_f32, 0.28_f32, 0.23_f32, 1.0_f32),
        viscosity: 0.86_f32,
        fill_delta: 0.18_f32,
        generate_fgd_entity: false,
        is_potion: true,
        flask_id: "test_tube",
        flask_fill: 0.58_f32
      )
  end

  # Builds the array of `Dictionary` specs for all FGD-enabled ingredients.
  def build_fgd_sync_payload : ::Array(Godot::Dictionary)
    payload = [] of Godot::Dictionary
    seen = Set(String).new
    @ingredients.each do |ing|
      next unless ing.generate_fgd_entity
      nid = ing.normalized_id
      next if nid.empty? || !seen.add?(nid)
      d = Godot::Dictionary.new
      d["id"] = nid
      d["display_name"] = ing.effective_display_name
      d["description"] = ing.description
      d["color"] = ing.color
      d["world_size"] = ing.world_size.to_f64
      payload << d
    end
    payload
  end

  # Synchronizes `get_meta("ingredient") == true` entries on `fgd_override` (or `@target_fgd`,
  # falling back to `res://fgd/7dayfps_fgd.tres`).
  def sync_fgd_ingredients!(
    fgd_override : Godot::Resource? = nil,
    save_to_disk : Bool = true,
    export_trenchbroom_fgd : Bool = false,
  ) : NamedTuple(ok: Bool, removed: Int32, added: Int32, total: Int32, error: String)
    unless Godot::Bridge.init_done?
      return {ok: false, removed: 0, added: 0, total: 0, error: "Godot runtime bridge not initialized"}
    end

    fgd_res : Godot::Resource? = fgd_override || @target_fgd
    if fgd_res.nil? || fgd_res.not_nil!.pointer.null?
      if Godot::ResourceLoader.exists(Alchemy::DEFAULT_PROJECT_FGD_PATH)
        loaded = Godot::ResourceLoader.load(Alchemy::DEFAULT_PROJECT_FGD_PATH)
        fgd_res = loaded unless loaded.pointer.null?
      end
    end

    guard_fgd = fgd_res
    if guard_fgd.nil? || guard_fgd.pointer.null? || !guard_fgd.alive?
      return {ok: false, removed: 0, added: 0, total: 0, error: "Target FuncGodotFGDFile could not be loaded"}
    end

    unless Godot::ResourceLoader.exists(Alchemy::FGD_SYNC_SCRIPT_PATH)
      return {ok: false, removed: 0, added: 0, total: 0, error: "Missing #{Alchemy::FGD_SYNC_SCRIPT_PATH}"}
    end

    sync_script = Godot::ResourceLoader.load(Alchemy::FGD_SYNC_SCRIPT_PATH)
    if sync_script.pointer.null?
      return {ok: false, removed: 0, added: 0, total: 0, error: "Failed to load #{Alchemy::FGD_SYNC_SCRIPT_PATH}"}
    end

    specs_arr = build_fgd_sync_payload
    raw_ret = sync_script.call("sync_fgd", guard_fgd, specs_arr, save_to_disk, export_trenchbroom_fgd)
    res_dict = raw_ret.as_dict rescue Godot::Dictionary.new
    ok = res_dict.has_key?("ok") ? (res_dict["ok"].as_bool rescue false) : false
    removed = res_dict.has_key?("removed") ? (res_dict["removed"].as_i64.to_i32 rescue 0) : 0
    added = res_dict.has_key?("added") ? (res_dict["added"].as_i64.to_i32 rescue 0) : 0
    total = res_dict.has_key?("total") ? (res_dict["total"].as_i64.to_i32 rescue 0) : 0
    err_msg = res_dict.has_key?("error") ? (res_dict["error"].as_s rescue "") : ""
    {ok: ok, removed: removed, added: added, total: total, error: err_msg}
  end

  @@cached_master : IngredientList? = nil
  @@master_hook_registered : Bool = false

  protected def self.register_master_cleanup! : Void
    return if @@master_hook_registered
    @@master_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@cached_master = nil
    end
  end

  def self.load_master(reload : Bool = false) : IngredientList
    if Godot::Bridge.init_done?
      register_master_cleanup!
      if !reload && (cached = @@cached_master) && !cached.pointer.null? && cached.alive?
        return cached
      end
      if Godot::ResourceLoader.exists(Alchemy::DEFAULT_INGREDIENTS_PATH)
        cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
        res = Godot::ResourceLoader.load(Alchemy::DEFAULT_INGREDIENTS_PATH, "", cache_mode)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(IngredientList)
            typed.ensure_defaults_if_empty!
            @@cached_master = typed
            return typed
          end
        end
      end
      inst = IngredientList.create
      inst.populate_starter_defaults!
      @@cached_master = inst
      inst
    else
      inst = IngredientList.new
      inst.populate_starter_defaults!
      inst
    end
  end
end
