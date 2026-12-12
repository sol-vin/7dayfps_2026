# ==============================================================================
# Sequential Multi-Shake Potion Recipe Flowchart Data Model & Evaluator
# ==============================================================================
# Supports gated multi-shake alchemy where each shake evaluates the multiset of
# active ingredients currently inside the Potion Orb (`current_substance_id` +
# `pending_ingredients`):
#   - `Greenleaf -> Shake`                     == `Basic Salve`
#   - `Basic Salve + Greenleaf -> Shake`       == `Concentrated Salve`
#   - `Greenleaf + Greenleaf -> Shake`         == `Greenleaf Paste`
#   - `Skullcap + Skullcap -> Shake`           == `Skullcap Paste`
#   - `Demonweed + Demonweed -> Shake`         == `EXPLODE`
#   - Any unmatched combination when shaken    == `Failed Brew` (`failed_brew`)

module Alchemy
  DEFAULT_RECIPES_PATH = "res://resources/master_recipes.tres"

  enum ReactionKind : Int64
    None    = 0
    Explode = 1
  end

  enum MixOutcomeKind : Int64
    NoOp           = 0
    Substance      = 1
    AnonymousStage = 2
    Reaction       = 3
    Failed         = 4
  end

  struct MixOutcome
    getter kind : MixOutcomeKind
    getter substance_id : String
    getter reaction : ReactionKind

    def initialize(
      @kind : MixOutcomeKind,
      @substance_id : String = "",
      @reaction : ReactionKind = ReactionKind::None,
    )
    end

    def self.no_op(current_id : String? = nil) : MixOutcome
      new(MixOutcomeKind::NoOp, current_id || "")
    end

    def self.substance(id : String) : MixOutcome
      new(MixOutcomeKind::Substance, id.strip.downcase)
    end

    def self.anonymous_stage(stage_token : String) : MixOutcome
      new(MixOutcomeKind::AnonymousStage, stage_token)
    end

    def self.reaction(kind : ReactionKind) : MixOutcome
      new(MixOutcomeKind::Reaction, "", kind)
    end

    def self.failed(failed_id : String = "failed_brew") : MixOutcome
      clean = failed_id.strip.downcase
      new(MixOutcomeKind::Failed, clean.empty? ? "failed_brew" : clean)
    end

    def explodes? : Bool
      @kind == MixOutcomeKind::Reaction && @reaction == ReactionKind::Explode
    end

    def failed? : Bool
      @kind == MixOutcomeKind::Failed
    end

    def produces_substance? : Bool
      @kind == MixOutcomeKind::Substance || @kind == MixOutcomeKind::AnonymousStage || @kind == MixOutcomeKind::Failed
    end
  end

  struct RecipeNodeSpec
    property id : String
    property kind : String # "ingredient" | "mix" | "explode"
    property ingredient_id : String
    property position : Godot::Vector2
    property input_count : Int32

    def initialize(
      @id : String,
      @kind : String,
      @ingredient_id : String = "",
      @position : Godot::Vector2 = Godot::Vector2.zero,
      @input_count : Int32 = 2,
    )
    end
  end

  struct RecipeEdgeSpec
    property from_node : String
    property from_port : Int32
    property to_node : String
    property to_port : Int32

    def initialize(
      @from_node : String,
      @from_port : Int32,
      @to_node : String,
      @to_port : Int32,
    )
    end
  end

  def self.canonical_mix_signature(tokens : ::Array(String)) : String
    cleaned = tokens.compact_map do |t|
      s = t.strip.downcase
      s.empty? ? nil : s
    end
    cleaned.sort!.join("+")
  end

  # Pure-Crystal starter flowchart defining the complete 67-rule branching alchemy
  # recipe atlas across all 8 locked-in raw ingredients, 3 herbal pastes, and 62
  # crafted potions (plus `EXPLODE` and `failed_brew` fallback), organized into a
  # clean 3-column tree layout for editing in the Recipe Maker (`GraphEdit`).
  def self.starter_recipe_graph : Tuple(::Array(RecipeNodeSpec), ::Array(RecipeEdgeSpec))
    nodes = [
      # ========================================================================
      # CLUSTER 1 (Left Top): Greenleaf & Salve Tree
      # ========================================================================
      RecipeNodeSpec.new("ing_greenleaf_1", "ingredient", "greenleaf", Godot::Vector2.new(60.0_f32, 480.0_f32)),
      RecipeNodeSpec.new("mix_basic_salve", "mix", "", Godot::Vector2.new(340.0_f32, 480.0_f32), 2),
      RecipeNodeSpec.new("ing_basic_salve", "ingredient", "basic_salve", Godot::Vector2.new(620.0_f32, 480.0_f32)),

      # Branch 1A: Basic Salve + Greenleaf -> Concentrated Salve -> Super Concentrated Salve / Troll Sweat
      RecipeNodeSpec.new("ing_greenleaf_2", "ingredient", "greenleaf", Godot::Vector2.new(620.0_f32, 140.0_f32)),
      RecipeNodeSpec.new("mix_conc_salve", "mix", "", Godot::Vector2.new(900.0_f32, 220.0_f32), 3),
      RecipeNodeSpec.new("ing_conc_salve", "ingredient", "concentrated_salve", Godot::Vector2.new(1180.0_f32, 220.0_f32)),

      RecipeNodeSpec.new("ing_greenleaf_paste_super", "ingredient", "greenleaf_paste", Godot::Vector2.new(1180.0_f32, 60.0_f32)),
      RecipeNodeSpec.new("mix_super_conc_salve", "mix", "", Godot::Vector2.new(1460.0_f32, 60.0_f32), 3),
      RecipeNodeSpec.new("ing_super_concetrated_salve_103", "ingredient", "super_concetrated_salve", Godot::Vector2.new(1740.0_f32, 60.0_f32)),

      RecipeNodeSpec.new("ing_honeyfrond_paste_troll", "ingredient", "honeyfrond_paste", Godot::Vector2.new(1180.0_f32, 380.0_f32)),
      RecipeNodeSpec.new("mix_troll_sweat", "mix", "", Godot::Vector2.new(1460.0_f32, 300.0_f32), 3),
      RecipeNodeSpec.new("ing_troll_sweat", "ingredient", "troll_sweat", Godot::Vector2.new(1740.0_f32, 300.0_f32)),

      # Branch 1B: Basic Salve + Honeyfrond -> Meadow Mead
      RecipeNodeSpec.new("ing_honeyfrond_mead", "ingredient", "honeyfrond", Godot::Vector2.new(620.0_f32, 320.0_f32)),
      RecipeNodeSpec.new("mix_meadow_mead", "mix", "", Godot::Vector2.new(900.0_f32, 440.0_f32), 3),
      RecipeNodeSpec.new("ing_meadow_mead", "ingredient", "meadow_mead", Godot::Vector2.new(1180.0_f32, 540.0_f32)),

      # Branch 1C: Basic Salve + Skullcap -> Wizard's NyQuil
      RecipeNodeSpec.new("ing_skullcap_nyquil", "ingredient", "skullcap", Godot::Vector2.new(620.0_f32, 640.0_f32)),
      RecipeNodeSpec.new("mix_wizards_nyquil", "mix", "", Godot::Vector2.new(900.0_f32, 660.0_f32), 3),
      RecipeNodeSpec.new("ing_wizards_nyquil", "ingredient", "wizards_nyquil", Godot::Vector2.new(1180.0_f32, 700.0_f32)),

      # Branch 1D: Basic Salve + Spider -> Itchy Salve
      RecipeNodeSpec.new("ing_spider_itchy", "ingredient", "spider", Godot::Vector2.new(620.0_f32, 820.0_f32)),
      RecipeNodeSpec.new("mix_itchy_salve", "mix", "", Godot::Vector2.new(900.0_f32, 860.0_f32), 3),
      RecipeNodeSpec.new("ing_itchy_salve", "ingredient", "itchy_salve", Godot::Vector2.new(1180.0_f32, 860.0_f32)),

      # Greenleaf + Greenleaf -> Greenleaf Paste
      RecipeNodeSpec.new("ing_greenleaf_paste_src", "ingredient", "greenleaf", Godot::Vector2.new(60.0_f32, 1040.0_f32)),
      RecipeNodeSpec.new("mix_greenleaf_paste", "mix", "", Godot::Vector2.new(340.0_f32, 1040.0_f32), 3),
      RecipeNodeSpec.new("ing_greenleaf_paste_out", "ingredient", "greenleaf_paste", Godot::Vector2.new(620.0_f32, 1040.0_f32)),

      # ========================================================================
      # CLUSTER 2 (Left Middle): Honeyfrond & Golden Nectar Tree
      # ========================================================================
      RecipeNodeSpec.new("ing_honeyfrond_paste_src", "ingredient", "honeyfrond", Godot::Vector2.new(60.0_f32, 1440.0_f32)),
      RecipeNodeSpec.new("mix_honeyfrond_paste", "mix", "", Godot::Vector2.new(340.0_f32, 1440.0_f32), 3),
      RecipeNodeSpec.new("ing_honeyfrond_paste_out", "ingredient", "honeyfrond_paste", Godot::Vector2.new(620.0_f32, 1440.0_f32)),

      RecipeNodeSpec.new("ing_spider_cobweb", "ingredient", "spider", Godot::Vector2.new(620.0_f32, 1280.0_f32)),
      RecipeNodeSpec.new("mix_bottled_cobweb", "mix", "", Godot::Vector2.new(900.0_f32, 1340.0_f32), 3),
      RecipeNodeSpec.new("ing_bottled_cobweb", "ingredient", "bottled_cobweb", Godot::Vector2.new(1180.0_f32, 1340.0_f32)),

      RecipeNodeSpec.new("ing_imps_tail_gel", "ingredient", "imps_tail", Godot::Vector2.new(620.0_f32, 1600.0_f32)),
      RecipeNodeSpec.new("mix_goblin_hair_gel", "mix", "", Godot::Vector2.new(900.0_f32, 1540.0_f32), 3),
      RecipeNodeSpec.new("ing_goblin_hair_gel", "ingredient", "goblin_hair_gel", Godot::Vector2.new(1180.0_f32, 1540.0_f32)),

      RecipeNodeSpec.new("ing_honeyfrond_sun_src", "ingredient", "honeyfrond", Godot::Vector2.new(60.0_f32, 1940.0_f32)),
      RecipeNodeSpec.new("mix_liquid_sunshine", "mix", "", Godot::Vector2.new(340.0_f32, 1940.0_f32), 2),
      RecipeNodeSpec.new("ing_liquid_sunshine", "ingredient", "liquid_sunshine", Godot::Vector2.new(620.0_f32, 1940.0_f32)),

      RecipeNodeSpec.new("ing_demonweed_hooch", "ingredient", "demonweed", Godot::Vector2.new(620.0_f32, 1780.0_f32)),
      RecipeNodeSpec.new("mix_heartburn_hooch", "mix", "", Godot::Vector2.new(900.0_f32, 1840.0_f32), 3),
      RecipeNodeSpec.new("ing_heartburn_hooch", "ingredient", "heartburn_hooch", Godot::Vector2.new(1180.0_f32, 1840.0_f32)),

      RecipeNodeSpec.new("ing_mandrake_temper", "ingredient", "mandrake", Godot::Vector2.new(620.0_f32, 2100.0_f32)),
      RecipeNodeSpec.new("mix_toddlers_temper", "mix", "", Godot::Vector2.new(900.0_f32, 2040.0_f32), 3),
      RecipeNodeSpec.new("ing_toddlers_temper", "ingredient", "toddlers_temper", Godot::Vector2.new(1180.0_f32, 2040.0_f32)),

      # ========================================================================
      # CLUSTER 4 (Left Bottom): Mandrake & Spider Oddities Tree
      # ========================================================================
      RecipeNodeSpec.new("ing_mandrake_tantrum_src", "ingredient", "mandrake", Godot::Vector2.new(60.0_f32, 2520.0_f32)),
      RecipeNodeSpec.new("mix_bottled_tantrum", "mix", "", Godot::Vector2.new(340.0_f32, 2520.0_f32), 2),
      RecipeNodeSpec.new("ing_bottled_tantrum", "ingredient", "bottled_tantrum", Godot::Vector2.new(620.0_f32, 2520.0_f32)),

      RecipeNodeSpec.new("ing_skullcap_hush", "ingredient", "skullcap", Godot::Vector2.new(620.0_f32, 2360.0_f32)),
      RecipeNodeSpec.new("mix_hush_syrup", "mix", "", Godot::Vector2.new(900.0_f32, 2420.0_f32), 3),
      RecipeNodeSpec.new("ing_hush_syrup", "ingredient", "hush_syrup", Godot::Vector2.new(1180.0_f32, 2420.0_f32)),

      RecipeNodeSpec.new("ing_greenleaf_paste_dadbod", "ingredient", "greenleaf_paste", Godot::Vector2.new(620.0_f32, 2680.0_f32)),
      RecipeNodeSpec.new("mix_dad_bod_draught", "mix", "", Godot::Vector2.new(900.0_f32, 2620.0_f32), 3),
      RecipeNodeSpec.new("ing_dad_bod_draught", "ingredient", "dad_bod_draught", Godot::Vector2.new(1180.0_f32, 2620.0_f32)),

      RecipeNodeSpec.new("ing_spider_espresso_src", "ingredient", "spider", Godot::Vector2.new(60.0_f32, 2960.0_f32)),
      RecipeNodeSpec.new("mix_arachnid_espresso", "mix", "", Godot::Vector2.new(340.0_f32, 2960.0_f32), 2),
      RecipeNodeSpec.new("ing_arachnid_espresso", "ingredient", "arachnid_espresso", Godot::Vector2.new(620.0_f32, 2960.0_f32)),

      RecipeNodeSpec.new("ing_honeyfrond_caramel", "ingredient", "honeyfrond", Godot::Vector2.new(620.0_f32, 3120.0_f32)),
      RecipeNodeSpec.new("mix_caramel_crawlchiato", "mix", "", Godot::Vector2.new(900.0_f32, 3040.0_f32), 3),
      RecipeNodeSpec.new("ing_caramel_crawlchiato", "ingredient", "caramel_crawlchiato", Godot::Vector2.new(1180.0_f32, 3040.0_f32)),

      # ========================================================================
      # CLUSTER 3 (Right Top): Skullcap, Demonweed & Boomshine Tree
      # ========================================================================
      RecipeNodeSpec.new("ing_skullcap_src", "ingredient", "skullcap", Godot::Vector2.new(2100.0_f32, 380.0_f32)),
      RecipeNodeSpec.new("mix_skullcap_paste", "mix", "", Godot::Vector2.new(2380.0_f32, 380.0_f32), 3),
      RecipeNodeSpec.new("ing_skullcap_paste_out", "ingredient", "skullcap_paste", Godot::Vector2.new(2660.0_f32, 380.0_f32)),

      RecipeNodeSpec.new("ing_demonweed_bomb_1", "ingredient", "demonweed", Godot::Vector2.new(2660.0_f32, 60.0_f32)),
      RecipeNodeSpec.new("mix_bombshine_stage", "mix", "", Godot::Vector2.new(2940.0_f32, 120.0_f32), 3),
      RecipeNodeSpec.new("ing_demonweed_bomb_2", "ingredient", "demonweed", Godot::Vector2.new(2940.0_f32, 280.0_f32)),
      RecipeNodeSpec.new("mix_bombshine", "mix", "", Godot::Vector2.new(3220.0_f32, 180.0_f32), 3),
      RecipeNodeSpec.new("ing_bombshine_out", "ingredient", "bombshine", Godot::Vector2.new(3500.0_f32, 180.0_f32)),

      RecipeNodeSpec.new("ing_greenleaf_paste_sludge", "ingredient", "greenleaf_paste", Godot::Vector2.new(2660.0_f32, 220.0_f32)),
      RecipeNodeSpec.new("mix_sludge_of_regret", "mix", "", Godot::Vector2.new(2940.0_f32, 460.0_f32), 3),
      RecipeNodeSpec.new("ing_sludge_of_regret", "ingredient", "sludge_of_regret", Godot::Vector2.new(3220.0_f32, 460.0_f32)),

      RecipeNodeSpec.new("ing_spider_widow", "ingredient", "spider", Godot::Vector2.new(2660.0_f32, 560.0_f32)),
      RecipeNodeSpec.new("mix_widows_whisper", "mix", "", Godot::Vector2.new(2940.0_f32, 660.0_f32), 3),
      RecipeNodeSpec.new("ing_widows_whisper", "ingredient", "widows_whisper", Godot::Vector2.new(3220.0_f32, 660.0_f32)),

      RecipeNodeSpec.new("ing_skullcap_migraine_src", "ingredient", "skullcap", Godot::Vector2.new(2100.0_f32, 860.0_f32)),
      RecipeNodeSpec.new("mix_liquid_migraine", "mix", "", Godot::Vector2.new(2380.0_f32, 860.0_f32), 2),
      RecipeNodeSpec.new("ing_liquid_migraine", "ingredient", "liquid_migraine", Godot::Vector2.new(2660.0_f32, 860.0_f32)),

      RecipeNodeSpec.new("ing_eye_overthink", "ingredient", "eye_of_beholding", Godot::Vector2.new(2660.0_f32, 1020.0_f32)),
      RecipeNodeSpec.new("mix_potion_of_overthinking", "mix", "", Godot::Vector2.new(2940.0_f32, 940.0_f32), 3),
      RecipeNodeSpec.new("ing_potion_of_overthinking", "ingredient", "potion_of_overthinking", Godot::Vector2.new(3220.0_f32, 940.0_f32)),

      RecipeNodeSpec.new("ing_demonweed_src", "ingredient", "demonweed", Godot::Vector2.new(2100.0_f32, 1220.0_f32)),
      RecipeNodeSpec.new("mix_demonweed_explode", "mix", "", Godot::Vector2.new(2380.0_f32, 1220.0_f32), 3),
      RecipeNodeSpec.new("react_explode_1", "explode", "", Godot::Vector2.new(2660.0_f32, 1220.0_f32)),

      RecipeNodeSpec.new("ing_demonweed_spit_src", "ingredient", "demonweed", Godot::Vector2.new(2100.0_f32, 1440.0_f32)),
      RecipeNodeSpec.new("mix_demon_spit", "mix", "", Godot::Vector2.new(2380.0_f32, 1440.0_f32), 2),
      RecipeNodeSpec.new("ing_demon_spit", "ingredient", "demon_spit", Godot::Vector2.new(2660.0_f32, 1440.0_f32)),

      RecipeNodeSpec.new("ing_basic_salve_purgatory", "ingredient", "basic_salve", Godot::Vector2.new(2660.0_f32, 1600.0_f32)),
      RecipeNodeSpec.new("mix_lukewarm_purgatory", "mix", "", Godot::Vector2.new(2940.0_f32, 1520.0_f32), 3),
      RecipeNodeSpec.new("ing_lukewarm_purgatory", "ingredient", "lukewarm_purgatory", Godot::Vector2.new(3220.0_f32, 1520.0_f32)),

      # ========================================================================
      # CLUSTER 5 (Right Bottom): Imp, Gaze & Infernal Capstone Tree
      # ========================================================================
      RecipeNodeSpec.new("ing_imps_tail_src", "ingredient", "imps_tail", Godot::Vector2.new(2100.0_f32, 2180.0_f32)),
      RecipeNodeSpec.new("mix_essence_of_imp", "mix", "", Godot::Vector2.new(2380.0_f32, 2180.0_f32), 2),
      RecipeNodeSpec.new("ing_essence_of_imp", "ingredient", "essence_of_imp", Godot::Vector2.new(2660.0_f32, 2180.0_f32)),

      RecipeNodeSpec.new("ing_spider_hot_ass", "ingredient", "spider", Godot::Vector2.new(2660.0_f32, 1860.0_f32)),
      RecipeNodeSpec.new("mix_potion_of_hot_ass", "mix", "", Godot::Vector2.new(2940.0_f32, 1920.0_f32), 3),
      RecipeNodeSpec.new("ing_potion_of_hot_ass", "ingredient", "potion_of_hot_ass", Godot::Vector2.new(3220.0_f32, 1920.0_f32)),

      RecipeNodeSpec.new("ing_demonweed_thermo", "ingredient", "demonweed", Godot::Vector2.new(3220.0_f32, 2080.0_f32)),
      RecipeNodeSpec.new("mix_thermonuclear_colon", "mix", "", Godot::Vector2.new(3500.0_f32, 2000.0_f32), 3),
      RecipeNodeSpec.new("ing_thermonuclear_colon", "ingredient", "thermonuclear_colon", Godot::Vector2.new(3780.0_f32, 2000.0_f32)),

      RecipeNodeSpec.new("ing_honeyfrond_hotsauce", "ingredient", "honeyfrond", Godot::Vector2.new(2660.0_f32, 2020.0_f32)),
      RecipeNodeSpec.new("mix_devils_hot_sauce", "mix", "", Godot::Vector2.new(2940.0_f32, 2120.0_f32), 3),
      RecipeNodeSpec.new("ing_devils_hot_sauce", "ingredient", "devils_hot_sauce", Godot::Vector2.new(3220.0_f32, 2240.0_f32)),

      RecipeNodeSpec.new("ing_mandrake_gremlin", "ingredient", "mandrake", Godot::Vector2.new(2660.0_f32, 2340.0_f32)),
      RecipeNodeSpec.new("mix_gremlin_juice", "mix", "", Godot::Vector2.new(2940.0_f32, 2320.0_f32), 3),
      RecipeNodeSpec.new("ing_gremlin_juice", "ingredient", "gremlin_juice", Godot::Vector2.new(3220.0_f32, 2400.0_f32)),

      # Essence of Imp + Essence of Gaze + Demonweed -> Essence of Hell -> Satan's Maple Syrup / Abyssal Hangover
      RecipeNodeSpec.new("ing_demonweed_hell", "ingredient", "demonweed", Godot::Vector2.new(2660.0_f32, 2560.0_f32)),
      RecipeNodeSpec.new("mix_essence_of_hell", "mix", "", Godot::Vector2.new(2940.0_f32, 2560.0_f32), 4),
      RecipeNodeSpec.new("ing_essence_of_hell", "ingredient", "essence_of_hell", Godot::Vector2.new(3220.0_f32, 2600.0_f32)),

      RecipeNodeSpec.new("ing_honeyfrond_paste_satan", "ingredient", "honeyfrond_paste", Godot::Vector2.new(3220.0_f32, 2760.0_f32)),
      RecipeNodeSpec.new("mix_satans_maple_syrup", "mix", "", Godot::Vector2.new(3500.0_f32, 2540.0_f32), 3),
      RecipeNodeSpec.new("ing_satans_maple_syrup", "ingredient", "satans_maple_syrup", Godot::Vector2.new(3780.0_f32, 2540.0_f32)),

      RecipeNodeSpec.new("ing_bottled_tantrum_abyss", "ingredient", "bottled_tantrum", Godot::Vector2.new(3220.0_f32, 2920.0_f32)),
      RecipeNodeSpec.new("mix_abyssal_hangover", "mix", "", Godot::Vector2.new(3500.0_f32, 2760.0_f32), 3),
      RecipeNodeSpec.new("ing_abyssal_hangover", "ingredient", "abyssal_hangover", Godot::Vector2.new(3780.0_f32, 2760.0_f32)),

      # Eye of Beholding -> Essence of Gaze -> Staring Contest Champion / Potion of Hindsight / Potion of the Third Eye
      RecipeNodeSpec.new("ing_eye_of_beholding_src", "ingredient", "eye_of_beholding", Godot::Vector2.new(2100.0_f32, 3040.0_f32)),
      RecipeNodeSpec.new("mix_essence_of_gaze", "mix", "", Godot::Vector2.new(2380.0_f32, 3040.0_f32), 2),
      RecipeNodeSpec.new("ing_essence_of_gaze", "ingredient", "essence_of_gaze", Godot::Vector2.new(2660.0_f32, 3040.0_f32)),

      RecipeNodeSpec.new("ing_skullcap_paste_stare", "ingredient", "skullcap_paste", Godot::Vector2.new(2660.0_f32, 2880.0_f32)),
      RecipeNodeSpec.new("mix_staring_contest_champion", "mix", "", Godot::Vector2.new(2940.0_f32, 2920.0_f32), 3),
      RecipeNodeSpec.new("ing_staring_contest_champion", "ingredient", "staring_contest_champion", Godot::Vector2.new(3220.0_f32, 3100.0_f32)),

      RecipeNodeSpec.new("ing_greenleaf_hindsight", "ingredient", "greenleaf", Godot::Vector2.new(2660.0_f32, 3200.0_f32)),
      RecipeNodeSpec.new("mix_potion_of_hindsight", "mix", "", Godot::Vector2.new(2940.0_f32, 3140.0_f32), 3),
      RecipeNodeSpec.new("ing_potion_of_hindsight", "ingredient", "potion_of_hindsight", Godot::Vector2.new(3220.0_f32, 3260.0_f32)),

      RecipeNodeSpec.new("ing_super_salve_third_eye", "ingredient", "super_concetrated_salve", Godot::Vector2.new(2660.0_f32, 3360.0_f32)),
      RecipeNodeSpec.new("ing_mandrake_third_eye", "ingredient", "mandrake", Godot::Vector2.new(2660.0_f32, 3520.0_f32)),
      RecipeNodeSpec.new("mix_potion_of_the_third_eye", "mix", "", Godot::Vector2.new(2940.0_f32, 3400.0_f32), 4),
      RecipeNodeSpec.new("ing_potion_of_the_third_eye", "ingredient", "potion_of_the_third_eye", Godot::Vector2.new(3220.0_f32, 3440.0_f32)),

      # ========================================================================
      # TIER 3/4 EXTENSIONS OFF CLUSTERS 1–5
      # ========================================================================
      # Cluster 1 extension: Itchy Salve + Imp's Tail -> Flea Collar Elixir
      RecipeNodeSpec.new("ing_imps_tail_flea", "ingredient", "imps_tail", Godot::Vector2.new(1180.0_f32, 1020.0_f32)),
      RecipeNodeSpec.new("mix_flea_collar_elixir", "mix", "", Godot::Vector2.new(1460.0_f32, 940.0_f32), 3),
      RecipeNodeSpec.new("ing_flea_collar_elixir", "ingredient", "flea_collar_elixir", Godot::Vector2.new(1740.0_f32, 940.0_f32)),

      # Cluster 2 extensions: Wizard Denture Glue, Punk Rock Pomade, Temper Tantrum XL
      RecipeNodeSpec.new("ing_greenleaf_paste_denture", "ingredient", "greenleaf_paste", Godot::Vector2.new(1180.0_f32, 1180.0_f32)),
      RecipeNodeSpec.new("mix_wizard_denture_glue", "mix", "", Godot::Vector2.new(1460.0_f32, 1260.0_f32), 3),
      RecipeNodeSpec.new("ing_wizard_denture_glue", "ingredient", "wizard_denture_glue", Godot::Vector2.new(1740.0_f32, 1260.0_f32)),

      RecipeNodeSpec.new("ing_demonweed_pomade", "ingredient", "demonweed", Godot::Vector2.new(1180.0_f32, 1690.0_f32)),
      RecipeNodeSpec.new("mix_punk_rock_pomade", "mix", "", Godot::Vector2.new(1460.0_f32, 1615.0_f32), 3),
      RecipeNodeSpec.new("ing_punk_rock_pomade", "ingredient", "punk_rock_pomade", Godot::Vector2.new(1740.0_f32, 1615.0_f32)),

      RecipeNodeSpec.new("ing_bottled_tantrum_xl", "ingredient", "bottled_tantrum", Godot::Vector2.new(1180.0_f32, 2200.0_f32)),
      RecipeNodeSpec.new("mix_temper_tantrum_xl", "mix", "", Godot::Vector2.new(1460.0_f32, 2120.0_f32), 3),
      RecipeNodeSpec.new("ing_temper_tantrum_xl", "ingredient", "temper_tantrum_xl", Godot::Vector2.new(1740.0_f32, 2120.0_f32)),

      # Cluster 4 extensions: Hush Syrup + Dad Bod Draught -> Couch-Lock Cordial; Caramel Crawlchiato + Mandrake -> Pumpkin Spice Abomination
      RecipeNodeSpec.new("mix_couch_lock_cordial", "mix", "", Godot::Vector2.new(1460.0_f32, 2520.0_f32), 3),
      RecipeNodeSpec.new("ing_couch_lock_cordial", "ingredient", "couch_lock_cordial", Godot::Vector2.new(1740.0_f32, 2520.0_f32)),

      RecipeNodeSpec.new("ing_mandrake_pumpkin", "ingredient", "mandrake", Godot::Vector2.new(1180.0_f32, 3200.0_f32)),
      RecipeNodeSpec.new("mix_pumpkin_spice_abomination", "mix", "", Godot::Vector2.new(1460.0_f32, 3120.0_f32), 3),
      RecipeNodeSpec.new("ing_pumpkin_spice_abomination", "ingredient", "pumpkin_spice_abomination", Godot::Vector2.new(1740.0_f32, 3120.0_f32)),

      # Cluster 3 extensions: Dungeon Grout, Goth Phase Elixir, Imposter Syndrome Tonic, Beige Limbo
      RecipeNodeSpec.new("ing_honeyfrond_paste_grout", "ingredient", "honeyfrond_paste", Godot::Vector2.new(3220.0_f32, 310.0_f32)),
      RecipeNodeSpec.new("mix_dungeon_grout", "mix", "", Godot::Vector2.new(3500.0_f32, 385.0_f32), 3),
      RecipeNodeSpec.new("ing_dungeon_grout", "ingredient", "dungeon_grout", Godot::Vector2.new(3780.0_f32, 385.0_f32)),

      RecipeNodeSpec.new("ing_eye_goth", "ingredient", "eye_of_beholding", Godot::Vector2.new(3220.0_f32, 800.0_f32)),
      RecipeNodeSpec.new("mix_goth_phase_elixir", "mix", "", Godot::Vector2.new(3500.0_f32, 730.0_f32), 3),
      RecipeNodeSpec.new("ing_goth_phase_elixir", "ingredient", "goth_phase_elixir", Godot::Vector2.new(3780.0_f32, 730.0_f32)),

      RecipeNodeSpec.new("ing_skullcap_paste_imposter", "ingredient", "skullcap_paste", Godot::Vector2.new(3220.0_f32, 1100.0_f32)),
      RecipeNodeSpec.new("mix_imposter_syndrome_tonic", "mix", "", Godot::Vector2.new(3500.0_f32, 1020.0_f32), 3),
      RecipeNodeSpec.new("ing_imposter_syndrome_tonic", "ingredient", "imposter_syndrome_tonic", Godot::Vector2.new(3780.0_f32, 1020.0_f32)),

      RecipeNodeSpec.new("ing_honeyfrond_limbo", "ingredient", "honeyfrond", Godot::Vector2.new(3220.0_f32, 1360.0_f32)),
      RecipeNodeSpec.new("mix_beige_limbo", "mix", "", Godot::Vector2.new(3500.0_f32, 1440.0_f32), 3),
      RecipeNodeSpec.new("ing_beige_limbo", "ingredient", "beige_limbo", Godot::Vector2.new(3780.0_f32, 1440.0_f32)),

      # Cluster 5 extension: Potion of the Third Eye + Essence of Gaze -> Potion of the Fourth Wall
      RecipeNodeSpec.new("ing_gaze_fourth_wall", "ingredient", "essence_of_gaze", Godot::Vector2.new(3220.0_f32, 3600.0_f32)),
      RecipeNodeSpec.new("mix_potion_of_fourth_wall", "mix", "", Godot::Vector2.new(3500.0_f32, 3520.0_f32), 3),
      RecipeNodeSpec.new("ing_potion_of_fourth_wall", "ingredient", "potion_of_fourth_wall", Godot::Vector2.new(3780.0_f32, 3520.0_f32)),

      # ========================================================================
      # CLUSTER 6 (Column 3): Direct Raw & Cross-Potion Grand Mixtures
      # ========================================================================
      # 1. Greenleaf + Mandrake -> Screaming Salad Dressing
      RecipeNodeSpec.new("ing_c6_greenleaf_salad", "ingredient", "greenleaf", Godot::Vector2.new(4220.0_f32, 60.0_f32)),
      RecipeNodeSpec.new("ing_c6_mandrake_salad", "ingredient", "mandrake", Godot::Vector2.new(4220.0_f32, 200.0_f32)),
      RecipeNodeSpec.new("mix_screaming_salad_dressing", "mix", "", Godot::Vector2.new(4500.0_f32, 130.0_f32), 3),
      RecipeNodeSpec.new("ing_screaming_salad_dressing", "ingredient", "screaming_salad_dressing", Godot::Vector2.new(4780.0_f32, 130.0_f32)),

      # 2. Honeyfrond + Spider -> Eight-Legged Lemonade
      RecipeNodeSpec.new("ing_c6_honeyfrond_lemon", "ingredient", "honeyfrond", Godot::Vector2.new(4220.0_f32, 360.0_f32)),
      RecipeNodeSpec.new("ing_c6_spider_lemon", "ingredient", "spider", Godot::Vector2.new(4220.0_f32, 500.0_f32)),
      RecipeNodeSpec.new("mix_eight_legged_lemonade", "mix", "", Godot::Vector2.new(4500.0_f32, 430.0_f32), 3),
      RecipeNodeSpec.new("ing_eight_legged_lemonade", "ingredient", "eight_legged_lemonade", Godot::Vector2.new(4780.0_f32, 430.0_f32)),

      # 3. Eye of Beholding + Honeyfrond Paste -> Eyeball Boba
      RecipeNodeSpec.new("ing_c6_eye_boba", "ingredient", "eye_of_beholding", Godot::Vector2.new(4220.0_f32, 660.0_f32)),
      RecipeNodeSpec.new("ing_c6_hpaste_boba", "ingredient", "honeyfrond_paste", Godot::Vector2.new(4220.0_f32, 800.0_f32)),
      RecipeNodeSpec.new("mix_eyeball_boba", "mix", "", Godot::Vector2.new(4500.0_f32, 730.0_f32), 3),
      RecipeNodeSpec.new("ing_eyeball_boba", "ingredient", "eyeball_boba", Godot::Vector2.new(4780.0_f32, 730.0_f32)),

      # 4. Meadow Mead + Arachnid Espresso -> Lawnmower Latte
      RecipeNodeSpec.new("ing_c6_mead_latte", "ingredient", "meadow_mead", Godot::Vector2.new(4220.0_f32, 960.0_f32)),
      RecipeNodeSpec.new("ing_c6_espresso_latte", "ingredient", "arachnid_espresso", Godot::Vector2.new(4220.0_f32, 1100.0_f32)),
      RecipeNodeSpec.new("mix_lawnmower_latte", "mix", "", Godot::Vector2.new(4500.0_f32, 1030.0_f32), 3),
      RecipeNodeSpec.new("ing_lawnmower_latte", "ingredient", "lawnmower_latte", Godot::Vector2.new(4780.0_f32, 1030.0_f32)),

      # 5. Wizard's NyQuil + Arachnid Espresso -> Sleepwalking Draught
      RecipeNodeSpec.new("ing_c6_nyquil_sleep", "ingredient", "wizards_nyquil", Godot::Vector2.new(4220.0_f32, 1260.0_f32)),
      RecipeNodeSpec.new("ing_c6_espresso_sleep", "ingredient", "arachnid_espresso", Godot::Vector2.new(4220.0_f32, 1400.0_f32)),
      RecipeNodeSpec.new("mix_sleepwalking_draught", "mix", "", Godot::Vector2.new(4500.0_f32, 1330.0_f32), 3),
      RecipeNodeSpec.new("ing_sleepwalking_draught", "ingredient", "sleepwalking_draught", Godot::Vector2.new(4780.0_f32, 1330.0_f32)),

      # 6. Troll Sweat + Essence of Imp -> Immortal Armpit
      RecipeNodeSpec.new("ing_c6_troll_armpit", "ingredient", "troll_sweat", Godot::Vector2.new(4220.0_f32, 1560.0_f32)),
      RecipeNodeSpec.new("ing_c6_imp_armpit", "ingredient", "essence_of_imp", Godot::Vector2.new(4220.0_f32, 1700.0_f32)),
      RecipeNodeSpec.new("mix_immortal_armpit", "mix", "", Godot::Vector2.new(4500.0_f32, 1630.0_f32), 3),
      RecipeNodeSpec.new("ing_immortal_armpit", "ingredient", "immortal_armpit", Godot::Vector2.new(4780.0_f32, 1630.0_f32)),

      # 7. Heartburn Hooch + Imp's Tail -> Dragon Bile Bourbon
      RecipeNodeSpec.new("ing_c6_hooch_bourbon", "ingredient", "heartburn_hooch", Godot::Vector2.new(4220.0_f32, 1860.0_f32)),
      RecipeNodeSpec.new("ing_c6_imptail_bourbon", "ingredient", "imps_tail", Godot::Vector2.new(4220.0_f32, 2000.0_f32)),
      RecipeNodeSpec.new("mix_dragon_bile_bourbon", "mix", "", Godot::Vector2.new(4500.0_f32, 1930.0_f32), 3),
      RecipeNodeSpec.new("ing_dragon_bile_bourbon", "ingredient", "dragon_bile_bourbon", Godot::Vector2.new(4780.0_f32, 1930.0_f32)),

      # 8. Demon Spit + Imp's Tail -> Hellfire Gargle
      RecipeNodeSpec.new("ing_c6_spit_gargle", "ingredient", "demon_spit", Godot::Vector2.new(4220.0_f32, 2160.0_f32)),
      RecipeNodeSpec.new("ing_c6_imptail_gargle", "ingredient", "imps_tail", Godot::Vector2.new(4220.0_f32, 2300.0_f32)),
      RecipeNodeSpec.new("mix_hellfire_gargle", "mix", "", Godot::Vector2.new(4500.0_f32, 2230.0_f32), 3),
      RecipeNodeSpec.new("ing_hellfire_gargle", "ingredient", "hellfire_gargle", Godot::Vector2.new(4780.0_f32, 2230.0_f32)),

      # 9. Thermonuclear Colon + Devil's Hot Sauce -> Pants on Fire
      RecipeNodeSpec.new("ing_c6_thermo_pants", "ingredient", "thermonuclear_colon", Godot::Vector2.new(4220.0_f32, 2460.0_f32)),
      RecipeNodeSpec.new("ing_c6_hotsauce_pants", "ingredient", "devils_hot_sauce", Godot::Vector2.new(4220.0_f32, 2600.0_f32)),
      RecipeNodeSpec.new("mix_pants_on_fire", "mix", "", Godot::Vector2.new(4500.0_f32, 2530.0_f32), 3),
      RecipeNodeSpec.new("ing_pants_on_fire", "ingredient", "pants_on_fire", Godot::Vector2.new(4780.0_f32, 2530.0_f32)),

      # 10. Devil's Hot Sauce + Honeyfrond Paste -> Buffalo Brimstone
      RecipeNodeSpec.new("ing_c6_hotsauce_buffalo", "ingredient", "devils_hot_sauce", Godot::Vector2.new(4220.0_f32, 2760.0_f32)),
      RecipeNodeSpec.new("ing_c6_hpaste_buffalo", "ingredient", "honeyfrond_paste", Godot::Vector2.new(4220.0_f32, 2900.0_f32)),
      RecipeNodeSpec.new("mix_buffalo_brimstone", "mix", "", Godot::Vector2.new(4500.0_f32, 2830.0_f32), 3),
      RecipeNodeSpec.new("ing_buffalo_brimstone", "ingredient", "buffalo_brimstone", Godot::Vector2.new(4780.0_f32, 2830.0_f32)),

      # 11. Gremlin Juice + Arachnid Espresso -> Goblin Mode Elixir
      RecipeNodeSpec.new("ing_c6_gremlin_goblin", "ingredient", "gremlin_juice", Godot::Vector2.new(4220.0_f32, 3060.0_f32)),
      RecipeNodeSpec.new("ing_c6_espresso_goblin", "ingredient", "arachnid_espresso", Godot::Vector2.new(4220.0_f32, 3200.0_f32)),
      RecipeNodeSpec.new("mix_goblin_mode_elixir", "mix", "", Godot::Vector2.new(4500.0_f32, 3130.0_f32), 3),
      RecipeNodeSpec.new("ing_goblin_mode_elixir", "ingredient", "goblin_mode_elixir", Godot::Vector2.new(4780.0_f32, 3130.0_f32)),

      # 12. Staring Contest Champion + Demonweed -> Dry Eye of Doom
      RecipeNodeSpec.new("ing_c6_stare_dryeye", "ingredient", "staring_contest_champion", Godot::Vector2.new(4220.0_f32, 3360.0_f32)),
      RecipeNodeSpec.new("ing_c6_demonweed_dryeye", "ingredient", "demonweed", Godot::Vector2.new(4220.0_f32, 3500.0_f32)),
      RecipeNodeSpec.new("mix_dry_eye_of_doom", "mix", "", Godot::Vector2.new(4500.0_f32, 3430.0_f32), 3),
      RecipeNodeSpec.new("ing_dry_eye_of_doom", "ingredient", "dry_eye_of_doom", Godot::Vector2.new(4780.0_f32, 3430.0_f32)),

      # 13. Potion of Hindsight + Potion of Overthinking -> Monday Morning Clairvoyance
      RecipeNodeSpec.new("ing_c6_hindsight_monday", "ingredient", "potion_of_hindsight", Godot::Vector2.new(4220.0_f32, 3660.0_f32)),
      RecipeNodeSpec.new("ing_c6_overthink_monday", "ingredient", "potion_of_overthinking", Godot::Vector2.new(4220.0_f32, 3800.0_f32)),
      RecipeNodeSpec.new("mix_monday_morning_clairvoyance", "mix", "", Godot::Vector2.new(4500.0_f32, 3730.0_f32), 3),
      RecipeNodeSpec.new("ing_monday_morning_clairvoyance", "ingredient", "monday_morning_clairvoyance", Godot::Vector2.new(4780.0_f32, 3730.0_f32)),

      # 14. Satan's Maple Syrup + Caramel Crawlchiato -> Brunch of the Damned
      RecipeNodeSpec.new("ing_c6_satan_brunch", "ingredient", "satans_maple_syrup", Godot::Vector2.new(4220.0_f32, 3960.0_f32)),
      RecipeNodeSpec.new("ing_c6_caramel_brunch", "ingredient", "caramel_crawlchiato", Godot::Vector2.new(4220.0_f32, 4100.0_f32)),
      RecipeNodeSpec.new("mix_brunch_of_the_damned", "mix", "", Godot::Vector2.new(4500.0_f32, 4030.0_f32), 3),
      RecipeNodeSpec.new("ing_brunch_of_the_damned", "ingredient", "brunch_of_the_damned", Godot::Vector2.new(4780.0_f32, 4030.0_f32)),

      # 15. Abyssal Hangover + Heartburn Hooch -> Hair of the Hellhound
      RecipeNodeSpec.new("ing_c6_abyss_hellhound", "ingredient", "abyssal_hangover", Godot::Vector2.new(4220.0_f32, 4260.0_f32)),
      RecipeNodeSpec.new("ing_c6_hooch_hellhound", "ingredient", "heartburn_hooch", Godot::Vector2.new(4220.0_f32, 4400.0_f32)),
      RecipeNodeSpec.new("mix_hair_of_the_hellhound", "mix", "", Godot::Vector2.new(4500.0_f32, 4330.0_f32), 3),
      RecipeNodeSpec.new("ing_hair_of_the_hellhound", "ingredient", "hair_of_the_hellhound", Godot::Vector2.new(4780.0_f32, 4330.0_f32)),
    ]

    edges = [
      # --- CLUSTER 1: Greenleaf & Salve Tree ---
      RecipeEdgeSpec.new("ing_greenleaf_1", 0, "mix_basic_salve", 0),
      RecipeEdgeSpec.new("mix_basic_salve", 0, "ing_basic_salve", 0),

      RecipeEdgeSpec.new("ing_basic_salve", 0, "mix_conc_salve", 0),
      RecipeEdgeSpec.new("ing_greenleaf_2", 0, "mix_conc_salve", 1),
      RecipeEdgeSpec.new("mix_conc_salve", 0, "ing_conc_salve", 0),

      RecipeEdgeSpec.new("ing_conc_salve", 0, "mix_super_conc_salve", 0),
      RecipeEdgeSpec.new("ing_greenleaf_paste_super", 0, "mix_super_conc_salve", 1),
      RecipeEdgeSpec.new("mix_super_conc_salve", 0, "ing_super_concetrated_salve_103", 0),

      RecipeEdgeSpec.new("ing_conc_salve", 0, "mix_troll_sweat", 0),
      RecipeEdgeSpec.new("ing_honeyfrond_paste_troll", 0, "mix_troll_sweat", 1),
      RecipeEdgeSpec.new("mix_troll_sweat", 0, "ing_troll_sweat", 0),

      RecipeEdgeSpec.new("ing_basic_salve", 0, "mix_meadow_mead", 0),
      RecipeEdgeSpec.new("ing_honeyfrond_mead", 0, "mix_meadow_mead", 1),
      RecipeEdgeSpec.new("mix_meadow_mead", 0, "ing_meadow_mead", 0),

      RecipeEdgeSpec.new("ing_basic_salve", 0, "mix_wizards_nyquil", 0),
      RecipeEdgeSpec.new("ing_skullcap_nyquil", 0, "mix_wizards_nyquil", 1),
      RecipeEdgeSpec.new("mix_wizards_nyquil", 0, "ing_wizards_nyquil", 0),

      RecipeEdgeSpec.new("ing_basic_salve", 0, "mix_itchy_salve", 0),
      RecipeEdgeSpec.new("ing_spider_itchy", 0, "mix_itchy_salve", 1),
      RecipeEdgeSpec.new("mix_itchy_salve", 0, "ing_itchy_salve", 0),

      RecipeEdgeSpec.new("ing_greenleaf_paste_src", 0, "mix_greenleaf_paste", 0),
      RecipeEdgeSpec.new("ing_greenleaf_paste_src", 0, "mix_greenleaf_paste", 1),
      RecipeEdgeSpec.new("mix_greenleaf_paste", 0, "ing_greenleaf_paste_out", 0),

      # --- CLUSTER 2: Honeyfrond & Golden Nectar Tree ---
      RecipeEdgeSpec.new("ing_honeyfrond_paste_src", 0, "mix_honeyfrond_paste", 0),
      RecipeEdgeSpec.new("ing_honeyfrond_paste_src", 0, "mix_honeyfrond_paste", 1),
      RecipeEdgeSpec.new("mix_honeyfrond_paste", 0, "ing_honeyfrond_paste_out", 0),

      RecipeEdgeSpec.new("ing_honeyfrond_paste_out", 0, "mix_bottled_cobweb", 0),
      RecipeEdgeSpec.new("ing_spider_cobweb", 0, "mix_bottled_cobweb", 1),
      RecipeEdgeSpec.new("mix_bottled_cobweb", 0, "ing_bottled_cobweb", 0),

      RecipeEdgeSpec.new("ing_honeyfrond_paste_out", 0, "mix_goblin_hair_gel", 0),
      RecipeEdgeSpec.new("ing_imps_tail_gel", 0, "mix_goblin_hair_gel", 1),
      RecipeEdgeSpec.new("mix_goblin_hair_gel", 0, "ing_goblin_hair_gel", 0),

      RecipeEdgeSpec.new("ing_honeyfrond_sun_src", 0, "mix_liquid_sunshine", 0),
      RecipeEdgeSpec.new("mix_liquid_sunshine", 0, "ing_liquid_sunshine", 0),

      RecipeEdgeSpec.new("ing_liquid_sunshine", 0, "mix_heartburn_hooch", 0),
      RecipeEdgeSpec.new("ing_demonweed_hooch", 0, "mix_heartburn_hooch", 1),
      RecipeEdgeSpec.new("mix_heartburn_hooch", 0, "ing_heartburn_hooch", 0),

      RecipeEdgeSpec.new("ing_liquid_sunshine", 0, "mix_toddlers_temper", 0),
      RecipeEdgeSpec.new("ing_mandrake_temper", 0, "mix_toddlers_temper", 1),
      RecipeEdgeSpec.new("mix_toddlers_temper", 0, "ing_toddlers_temper", 0),

      # --- CLUSTER 4: Mandrake & Spider Oddities Tree ---
      RecipeEdgeSpec.new("ing_mandrake_tantrum_src", 0, "mix_bottled_tantrum", 0),
      RecipeEdgeSpec.new("mix_bottled_tantrum", 0, "ing_bottled_tantrum", 0),

      RecipeEdgeSpec.new("ing_bottled_tantrum", 0, "mix_hush_syrup", 0),
      RecipeEdgeSpec.new("ing_skullcap_hush", 0, "mix_hush_syrup", 1),
      RecipeEdgeSpec.new("mix_hush_syrup", 0, "ing_hush_syrup", 0),

      RecipeEdgeSpec.new("ing_bottled_tantrum", 0, "mix_dad_bod_draught", 0),
      RecipeEdgeSpec.new("ing_greenleaf_paste_dadbod", 0, "mix_dad_bod_draught", 1),
      RecipeEdgeSpec.new("mix_dad_bod_draught", 0, "ing_dad_bod_draught", 0),

      RecipeEdgeSpec.new("ing_spider_espresso_src", 0, "mix_arachnid_espresso", 0),
      RecipeEdgeSpec.new("mix_arachnid_espresso", 0, "ing_arachnid_espresso", 0),

      RecipeEdgeSpec.new("ing_arachnid_espresso", 0, "mix_caramel_crawlchiato", 0),
      RecipeEdgeSpec.new("ing_honeyfrond_caramel", 0, "mix_caramel_crawlchiato", 1),
      RecipeEdgeSpec.new("mix_caramel_crawlchiato", 0, "ing_caramel_crawlchiato", 0),

      # --- CLUSTER 3: Skullcap, Demonweed & Boomshine Tree ---
      RecipeEdgeSpec.new("ing_skullcap_src", 0, "mix_skullcap_paste", 0),
      RecipeEdgeSpec.new("ing_skullcap_src", 0, "mix_skullcap_paste", 1),
      RecipeEdgeSpec.new("mix_skullcap_paste", 0, "ing_skullcap_paste_out", 0),

      RecipeEdgeSpec.new("ing_skullcap_paste_out", 0, "mix_bombshine_stage", 0),
      RecipeEdgeSpec.new("ing_demonweed_bomb_1", 0, "mix_bombshine_stage", 1),
      RecipeEdgeSpec.new("mix_bombshine_stage", 0, "mix_bombshine", 0),
      RecipeEdgeSpec.new("ing_demonweed_bomb_2", 0, "mix_bombshine", 1),
      RecipeEdgeSpec.new("mix_bombshine", 0, "ing_bombshine_out", 0),

      RecipeEdgeSpec.new("ing_skullcap_paste_out", 0, "mix_sludge_of_regret", 0),
      RecipeEdgeSpec.new("ing_greenleaf_paste_sludge", 0, "mix_sludge_of_regret", 1),
      RecipeEdgeSpec.new("mix_sludge_of_regret", 0, "ing_sludge_of_regret", 0),

      RecipeEdgeSpec.new("ing_skullcap_paste_out", 0, "mix_widows_whisper", 0),
      RecipeEdgeSpec.new("ing_spider_widow", 0, "mix_widows_whisper", 1),
      RecipeEdgeSpec.new("mix_widows_whisper", 0, "ing_widows_whisper", 0),

      RecipeEdgeSpec.new("ing_skullcap_migraine_src", 0, "mix_liquid_migraine", 0),
      RecipeEdgeSpec.new("mix_liquid_migraine", 0, "ing_liquid_migraine", 0),

      RecipeEdgeSpec.new("ing_liquid_migraine", 0, "mix_potion_of_overthinking", 0),
      RecipeEdgeSpec.new("ing_eye_overthink", 0, "mix_potion_of_overthinking", 1),
      RecipeEdgeSpec.new("mix_potion_of_overthinking", 0, "ing_potion_of_overthinking", 0),

      RecipeEdgeSpec.new("ing_demonweed_src", 0, "mix_demonweed_explode", 0),
      RecipeEdgeSpec.new("ing_demonweed_src", 0, "mix_demonweed_explode", 1),
      RecipeEdgeSpec.new("mix_demonweed_explode", 0, "react_explode_1", 0),

      RecipeEdgeSpec.new("ing_demonweed_spit_src", 0, "mix_demon_spit", 0),
      RecipeEdgeSpec.new("mix_demon_spit", 0, "ing_demon_spit", 0),

      RecipeEdgeSpec.new("ing_demon_spit", 0, "mix_lukewarm_purgatory", 0),
      RecipeEdgeSpec.new("ing_basic_salve_purgatory", 0, "mix_lukewarm_purgatory", 1),
      RecipeEdgeSpec.new("mix_lukewarm_purgatory", 0, "ing_lukewarm_purgatory", 0),

      # --- CLUSTER 5: Imp, Gaze & Infernal Capstone Tree ---
      RecipeEdgeSpec.new("ing_imps_tail_src", 0, "mix_essence_of_imp", 0),
      RecipeEdgeSpec.new("mix_essence_of_imp", 0, "ing_essence_of_imp", 0),

      RecipeEdgeSpec.new("ing_essence_of_imp", 0, "mix_potion_of_hot_ass", 0),
      RecipeEdgeSpec.new("ing_spider_hot_ass", 0, "mix_potion_of_hot_ass", 1),
      RecipeEdgeSpec.new("mix_potion_of_hot_ass", 0, "ing_potion_of_hot_ass", 0),

      RecipeEdgeSpec.new("ing_potion_of_hot_ass", 0, "mix_thermonuclear_colon", 0),
      RecipeEdgeSpec.new("ing_demonweed_thermo", 0, "mix_thermonuclear_colon", 1),
      RecipeEdgeSpec.new("mix_thermonuclear_colon", 0, "ing_thermonuclear_colon", 0),

      RecipeEdgeSpec.new("ing_essence_of_imp", 0, "mix_devils_hot_sauce", 0),
      RecipeEdgeSpec.new("ing_honeyfrond_hotsauce", 0, "mix_devils_hot_sauce", 1),
      RecipeEdgeSpec.new("mix_devils_hot_sauce", 0, "ing_devils_hot_sauce", 0),

      RecipeEdgeSpec.new("ing_essence_of_imp", 0, "mix_gremlin_juice", 0),
      RecipeEdgeSpec.new("ing_mandrake_gremlin", 0, "mix_gremlin_juice", 1),
      RecipeEdgeSpec.new("mix_gremlin_juice", 0, "ing_gremlin_juice", 0),

      RecipeEdgeSpec.new("ing_eye_of_beholding_src", 0, "mix_essence_of_gaze", 0),
      RecipeEdgeSpec.new("mix_essence_of_gaze", 0, "ing_essence_of_gaze", 0),

      RecipeEdgeSpec.new("ing_essence_of_imp", 0, "mix_essence_of_hell", 0),
      RecipeEdgeSpec.new("ing_essence_of_gaze", 0, "mix_essence_of_hell", 1),
      RecipeEdgeSpec.new("ing_demonweed_hell", 0, "mix_essence_of_hell", 2),
      RecipeEdgeSpec.new("mix_essence_of_hell", 0, "ing_essence_of_hell", 0),

      RecipeEdgeSpec.new("ing_essence_of_hell", 0, "mix_satans_maple_syrup", 0),
      RecipeEdgeSpec.new("ing_honeyfrond_paste_satan", 0, "mix_satans_maple_syrup", 1),
      RecipeEdgeSpec.new("mix_satans_maple_syrup", 0, "ing_satans_maple_syrup", 0),

      RecipeEdgeSpec.new("ing_essence_of_hell", 0, "mix_abyssal_hangover", 0),
      RecipeEdgeSpec.new("ing_bottled_tantrum_abyss", 0, "mix_abyssal_hangover", 1),
      RecipeEdgeSpec.new("mix_abyssal_hangover", 0, "ing_abyssal_hangover", 0),

      RecipeEdgeSpec.new("ing_essence_of_gaze", 0, "mix_staring_contest_champion", 0),
      RecipeEdgeSpec.new("ing_skullcap_paste_stare", 0, "mix_staring_contest_champion", 1),
      RecipeEdgeSpec.new("mix_staring_contest_champion", 0, "ing_staring_contest_champion", 0),

      RecipeEdgeSpec.new("ing_essence_of_gaze", 0, "mix_potion_of_hindsight", 0),
      RecipeEdgeSpec.new("ing_greenleaf_hindsight", 0, "mix_potion_of_hindsight", 1),
      RecipeEdgeSpec.new("mix_potion_of_hindsight", 0, "ing_potion_of_hindsight", 0),

      RecipeEdgeSpec.new("ing_essence_of_gaze", 0, "mix_potion_of_the_third_eye", 0),
      RecipeEdgeSpec.new("ing_super_salve_third_eye", 0, "mix_potion_of_the_third_eye", 1),
      RecipeEdgeSpec.new("ing_mandrake_third_eye", 0, "mix_potion_of_the_third_eye", 2),
      RecipeEdgeSpec.new("mix_potion_of_the_third_eye", 0, "ing_potion_of_the_third_eye", 0),

      # --- TIER 3/4 EXTENSIONS OFF CLUSTERS 1–5 ---
      RecipeEdgeSpec.new("ing_itchy_salve", 0, "mix_flea_collar_elixir", 0),
      RecipeEdgeSpec.new("ing_imps_tail_flea", 0, "mix_flea_collar_elixir", 1),
      RecipeEdgeSpec.new("mix_flea_collar_elixir", 0, "ing_flea_collar_elixir", 0),

      RecipeEdgeSpec.new("ing_greenleaf_paste_denture", 0, "mix_wizard_denture_glue", 0),
      RecipeEdgeSpec.new("ing_bottled_cobweb", 0, "mix_wizard_denture_glue", 1),
      RecipeEdgeSpec.new("mix_wizard_denture_glue", 0, "ing_wizard_denture_glue", 0),

      RecipeEdgeSpec.new("ing_goblin_hair_gel", 0, "mix_punk_rock_pomade", 0),
      RecipeEdgeSpec.new("ing_demonweed_pomade", 0, "mix_punk_rock_pomade", 1),
      RecipeEdgeSpec.new("mix_punk_rock_pomade", 0, "ing_punk_rock_pomade", 0),

      RecipeEdgeSpec.new("ing_toddlers_temper", 0, "mix_temper_tantrum_xl", 0),
      RecipeEdgeSpec.new("ing_bottled_tantrum_xl", 0, "mix_temper_tantrum_xl", 1),
      RecipeEdgeSpec.new("mix_temper_tantrum_xl", 0, "ing_temper_tantrum_xl", 0),

      RecipeEdgeSpec.new("ing_hush_syrup", 0, "mix_couch_lock_cordial", 0),
      RecipeEdgeSpec.new("ing_dad_bod_draught", 0, "mix_couch_lock_cordial", 1),
      RecipeEdgeSpec.new("mix_couch_lock_cordial", 0, "ing_couch_lock_cordial", 0),

      RecipeEdgeSpec.new("ing_caramel_crawlchiato", 0, "mix_pumpkin_spice_abomination", 0),
      RecipeEdgeSpec.new("ing_mandrake_pumpkin", 0, "mix_pumpkin_spice_abomination", 1),
      RecipeEdgeSpec.new("mix_pumpkin_spice_abomination", 0, "ing_pumpkin_spice_abomination", 0),

      RecipeEdgeSpec.new("ing_honeyfrond_paste_grout", 0, "mix_dungeon_grout", 0),
      RecipeEdgeSpec.new("ing_sludge_of_regret", 0, "mix_dungeon_grout", 1),
      RecipeEdgeSpec.new("mix_dungeon_grout", 0, "ing_dungeon_grout", 0),

      RecipeEdgeSpec.new("ing_widows_whisper", 0, "mix_goth_phase_elixir", 0),
      RecipeEdgeSpec.new("ing_eye_goth", 0, "mix_goth_phase_elixir", 1),
      RecipeEdgeSpec.new("mix_goth_phase_elixir", 0, "ing_goth_phase_elixir", 0),

      RecipeEdgeSpec.new("ing_potion_of_overthinking", 0, "mix_imposter_syndrome_tonic", 0),
      RecipeEdgeSpec.new("ing_skullcap_paste_imposter", 0, "mix_imposter_syndrome_tonic", 1),
      RecipeEdgeSpec.new("mix_imposter_syndrome_tonic", 0, "ing_imposter_syndrome_tonic", 0),

      RecipeEdgeSpec.new("ing_honeyfrond_limbo", 0, "mix_beige_limbo", 0),
      RecipeEdgeSpec.new("ing_lukewarm_purgatory", 0, "mix_beige_limbo", 1),
      RecipeEdgeSpec.new("mix_beige_limbo", 0, "ing_beige_limbo", 0),

      RecipeEdgeSpec.new("ing_potion_of_the_third_eye", 0, "mix_potion_of_fourth_wall", 0),
      RecipeEdgeSpec.new("ing_gaze_fourth_wall", 0, "mix_potion_of_fourth_wall", 1),
      RecipeEdgeSpec.new("mix_potion_of_fourth_wall", 0, "ing_potion_of_fourth_wall", 0),

      # --- CLUSTER 6: Direct Raw & Cross-Potion Grand Mixtures ---
      RecipeEdgeSpec.new("ing_c6_greenleaf_salad", 0, "mix_screaming_salad_dressing", 0),
      RecipeEdgeSpec.new("ing_c6_mandrake_salad", 0, "mix_screaming_salad_dressing", 1),
      RecipeEdgeSpec.new("mix_screaming_salad_dressing", 0, "ing_screaming_salad_dressing", 0),

      RecipeEdgeSpec.new("ing_c6_honeyfrond_lemon", 0, "mix_eight_legged_lemonade", 0),
      RecipeEdgeSpec.new("ing_c6_spider_lemon", 0, "mix_eight_legged_lemonade", 1),
      RecipeEdgeSpec.new("mix_eight_legged_lemonade", 0, "ing_eight_legged_lemonade", 0),

      RecipeEdgeSpec.new("ing_c6_eye_boba", 0, "mix_eyeball_boba", 0),
      RecipeEdgeSpec.new("ing_c6_hpaste_boba", 0, "mix_eyeball_boba", 1),
      RecipeEdgeSpec.new("mix_eyeball_boba", 0, "ing_eyeball_boba", 0),

      RecipeEdgeSpec.new("ing_c6_mead_latte", 0, "mix_lawnmower_latte", 0),
      RecipeEdgeSpec.new("ing_c6_espresso_latte", 0, "mix_lawnmower_latte", 1),
      RecipeEdgeSpec.new("mix_lawnmower_latte", 0, "ing_lawnmower_latte", 0),

      RecipeEdgeSpec.new("ing_c6_nyquil_sleep", 0, "mix_sleepwalking_draught", 0),
      RecipeEdgeSpec.new("ing_c6_espresso_sleep", 0, "mix_sleepwalking_draught", 1),
      RecipeEdgeSpec.new("mix_sleepwalking_draught", 0, "ing_sleepwalking_draught", 0),

      RecipeEdgeSpec.new("ing_c6_troll_armpit", 0, "mix_immortal_armpit", 0),
      RecipeEdgeSpec.new("ing_c6_imp_armpit", 0, "mix_immortal_armpit", 1),
      RecipeEdgeSpec.new("mix_immortal_armpit", 0, "ing_immortal_armpit", 0),

      RecipeEdgeSpec.new("ing_c6_hooch_bourbon", 0, "mix_dragon_bile_bourbon", 0),
      RecipeEdgeSpec.new("ing_c6_imptail_bourbon", 0, "mix_dragon_bile_bourbon", 1),
      RecipeEdgeSpec.new("mix_dragon_bile_bourbon", 0, "ing_dragon_bile_bourbon", 0),

      RecipeEdgeSpec.new("ing_c6_spit_gargle", 0, "mix_hellfire_gargle", 0),
      RecipeEdgeSpec.new("ing_c6_imptail_gargle", 0, "mix_hellfire_gargle", 1),
      RecipeEdgeSpec.new("mix_hellfire_gargle", 0, "ing_hellfire_gargle", 0),

      RecipeEdgeSpec.new("ing_c6_thermo_pants", 0, "mix_pants_on_fire", 0),
      RecipeEdgeSpec.new("ing_c6_hotsauce_pants", 0, "mix_pants_on_fire", 1),
      RecipeEdgeSpec.new("mix_pants_on_fire", 0, "ing_pants_on_fire", 0),

      RecipeEdgeSpec.new("ing_c6_hotsauce_buffalo", 0, "mix_buffalo_brimstone", 0),
      RecipeEdgeSpec.new("ing_c6_hpaste_buffalo", 0, "mix_buffalo_brimstone", 1),
      RecipeEdgeSpec.new("mix_buffalo_brimstone", 0, "ing_buffalo_brimstone", 0),

      RecipeEdgeSpec.new("ing_c6_gremlin_goblin", 0, "mix_goblin_mode_elixir", 0),
      RecipeEdgeSpec.new("ing_c6_espresso_goblin", 0, "mix_goblin_mode_elixir", 1),
      RecipeEdgeSpec.new("mix_goblin_mode_elixir", 0, "ing_goblin_mode_elixir", 0),

      RecipeEdgeSpec.new("ing_c6_stare_dryeye", 0, "mix_dry_eye_of_doom", 0),
      RecipeEdgeSpec.new("ing_c6_demonweed_dryeye", 0, "mix_dry_eye_of_doom", 1),
      RecipeEdgeSpec.new("mix_dry_eye_of_doom", 0, "ing_dry_eye_of_doom", 0),

      RecipeEdgeSpec.new("ing_c6_hindsight_monday", 0, "mix_monday_morning_clairvoyance", 0),
      RecipeEdgeSpec.new("ing_c6_overthink_monday", 0, "mix_monday_morning_clairvoyance", 1),
      RecipeEdgeSpec.new("mix_monday_morning_clairvoyance", 0, "ing_monday_morning_clairvoyance", 0),

      RecipeEdgeSpec.new("ing_c6_satan_brunch", 0, "mix_brunch_of_the_damned", 0),
      RecipeEdgeSpec.new("ing_c6_caramel_brunch", 0, "mix_brunch_of_the_damned", 1),
      RecipeEdgeSpec.new("mix_brunch_of_the_damned", 0, "ing_brunch_of_the_damned", 0),

      RecipeEdgeSpec.new("ing_c6_abyss_hellhound", 0, "mix_hair_of_the_hellhound", 0),
      RecipeEdgeSpec.new("ing_c6_hooch_hellhound", 0, "mix_hair_of_the_hellhound", 1),
      RecipeEdgeSpec.new("mix_hair_of_the_hellhound", 0, "ing_hair_of_the_hellhound", 0),
    ]

    {nodes, edges}
  end
end

@[Tool]
resource RecipeBook < Resource do
  @[Export]
  property nodes_data : ::Array(Godot::Dictionary) = [] of Godot::Dictionary

  @[Export]
  property connections_data : ::Array(Godot::Dictionary) = [] of Godot::Dictionary

  @[Export]
  property next_node_serial : Int32 = 100

  @nodes_cache : ::Array(Alchemy::RecipeNodeSpec) = [] of Alchemy::RecipeNodeSpec
  @edges_cache : ::Array(Alchemy::RecipeEdgeSpec) = [] of Alchemy::RecipeEdgeSpec
  @compiled_rules : Hash(String, Alchemy::MixOutcome) = Hash(String, Alchemy::MixOutcome).new
  @dirty : Bool = true

  def nodes_data=(val : ::Array(Godot::Dictionary))
    @nodes_data = val
    @dirty = true
    sync_spec_caches_from_dicts!
  end

  def connections_data=(val : ::Array(Godot::Dictionary))
    @connections_data = val
    @dirty = true
    sync_spec_caches_from_dicts!
  end

  def graph_nodes : ::Array(Alchemy::RecipeNodeSpec)
    sync_spec_caches_from_dicts! if @nodes_cache.empty? && !@nodes_data.empty?
    @nodes_cache
  end

  def graph_edges : ::Array(Alchemy::RecipeEdgeSpec)
    sync_spec_caches_from_dicts! if @edges_cache.empty? && !@connections_data.empty?
    @edges_cache
  end

  def set_graph!(
    nodes : ::Array(Alchemy::RecipeNodeSpec),
    edges : ::Array(Alchemy::RecipeEdgeSpec),
  ) : self
    @nodes_cache = nodes.dup
    @edges_cache = edges.dup
    @dirty = true

    if Godot::Bridge.init_done?
      nd_arr = [] of Godot::Dictionary
      nodes.each do |n|
        d = Godot::Dictionary.new
        d["id"] = n.id
        d["kind"] = n.kind
        d["ingredient_id"] = n.ingredient_id
        d["pos_x"] = n.position.x.to_f64
        d["pos_y"] = n.position.y.to_f64
        d["input_count"] = n.input_count.to_i64
        nd_arr << d
      end
      @nodes_data = nd_arr

      ed_arr = [] of Godot::Dictionary
      edges.each do |e|
        d = Godot::Dictionary.new
        d["from_node"] = e.from_node
        d["from_port"] = e.from_port.to_i64
        d["to_node"] = e.to_node
        d["to_port"] = e.to_port.to_i64
        ed_arr << d
      end
      @connections_data = ed_arr
    end

    compile_rules!
    self
  end

  def populate_defaults : Void
    populate_starter_defaults!
  end

  def populate_starter_defaults! : self
    nodes, edges = Alchemy.starter_recipe_graph
    set_graph!(nodes, edges)
  end

  def ensure_defaults_if_empty! : self
    if @nodes_cache.empty? && @nodes_data.empty?
      populate_starter_defaults!
    elsif @dirty
      sync_spec_caches_from_dicts! unless @nodes_data.empty? && !@nodes_cache.empty?
      compile_rules!
    end
    self
  end

  def allocate_node_id(prefix : String) : String
    @next_node_serial += 1
    "#{prefix}_#{@next_node_serial}"
  end

  private def sync_spec_caches_from_dicts! : Void
    return unless Godot::Bridge.init_done?
    return if @nodes_data.empty? && @connections_data.empty?

    parsed_nodes = [] of Alchemy::RecipeNodeSpec
    @nodes_data.each do |d|
      nid = d.has_key?("id") ? (d["id"].as_s rescue "").strip : ""
      next if nid.empty?
      kind = d.has_key?("kind") ? (d["kind"].as_s rescue "ingredient").strip.downcase : "ingredient"
      ing_id = d.has_key?("ingredient_id") ? (d["ingredient_id"].as_s rescue "").strip.downcase : ""
      px = d.has_key?("pos_x") ? (d["pos_x"].as_f64.to_f32 rescue 0.0_f32) : 0.0_f32
      py = d.has_key?("pos_y") ? (d["pos_y"].as_f64.to_f32 rescue 0.0_f32) : 0.0_f32
      in_cnt = d.has_key?("input_count") ? (d["input_count"].as_i64.to_i32 rescue 2) : 2
      parsed_nodes << Alchemy::RecipeNodeSpec.new(nid, kind, ing_id, Godot::Vector2.new(px, py), Math.max(in_cnt, 2))
    end

    parsed_edges = [] of Alchemy::RecipeEdgeSpec
    @connections_data.each do |d|
      fn = d.has_key?("from_node") ? (d["from_node"].as_s rescue "").strip : ""
      tn = d.has_key?("to_node") ? (d["to_node"].as_s rescue "").strip : ""
      next if fn.empty? || tn.empty?
      fp = d.has_key?("from_port") ? (d["from_port"].as_i64.to_i32 rescue 0) : 0
      tp = d.has_key?("to_port") ? (d["to_port"].as_i64.to_i32 rescue 0) : 0
      parsed_edges << Alchemy::RecipeEdgeSpec.new(fn, fp, tn, tp)
    end

    @nodes_cache = parsed_nodes
    @edges_cache = parsed_edges
    @dirty = true
  end

  def compile_rules! : Hash(String, Alchemy::MixOutcome)
    sync_spec_caches_from_dicts! if @nodes_cache.empty? && !@nodes_data.empty?

    node_by_id = Hash(String, Alchemy::RecipeNodeSpec).new
    @nodes_cache.each { |n| node_by_id[n.id] = n }

    incoming_by_target = Hash(String, ::Array(Alchemy::RecipeEdgeSpec)).new
    outgoing_by_source = Hash(String, ::Array(Alchemy::RecipeEdgeSpec)).new

    @edges_cache.each do |e|
      next unless node_by_id.has_key?(e.from_node) && node_by_id.has_key?(e.to_node)
      (incoming_by_target[e.to_node] ||= [] of Alchemy::RecipeEdgeSpec) << e
      (outgoing_by_source[e.from_node] ||= [] of Alchemy::RecipeEdgeSpec) << e
    end

    rules = Hash(String, Alchemy::MixOutcome).new

    @nodes_cache.each do |node|
      next unless node.kind == "mix"
      in_edges = incoming_by_target[node.id]?
      next if in_edges.nil? || in_edges.empty?

      # Deduplicate at most one incoming wire per `to_port` on this MIX node
      seen_ports = Set(Int32).new
      input_tokens = [] of String

      in_edges.sort_by(&.to_port).each do |edge|
        next unless seen_ports.add?(edge.to_port)
        src = node_by_id[edge.from_node]?
        next unless src
        case src.kind
        when "ingredient"
          tok = src.ingredient_id.strip.downcase
          input_tokens << tok unless tok.empty?
        when "mix"
          # If MIX_A feeds into an Ingredient node AND also wires out, prefer the named substance
          named_tok : String? = nil
          if src_outs = outgoing_by_source[src.id]?
            src_outs.each do |so|
              if (tgt = node_by_id[so.to_node]?) && tgt.kind == "ingredient" && !tgt.ingredient_id.strip.empty?
                named_tok = tgt.ingredient_id.strip.downcase
                break
              end
            end
          end
          input_tokens << (named_tok || "__mix:#{src.id.downcase}")
        end
      end

      next if input_tokens.empty?

      # Resolve the MIX node's output target
      out_edges = outgoing_by_source[node.id]?
      next if out_edges.nil? || out_edges.empty?

      outcome : Alchemy::MixOutcome? = nil
      out_edges.each do |oe|
        tgt = node_by_id[oe.to_node]?
        next unless tgt
        case tgt.kind
        when "explode"
          outcome = Alchemy::MixOutcome.reaction(Alchemy::ReactionKind::Explode)
          break
        when "ingredient"
          tid = tgt.ingredient_id.strip.downcase
          unless tid.empty?
            outcome = Alchemy::MixOutcome.substance(tid)
            break
          end
        when "mix"
          outcome ||= Alchemy::MixOutcome.anonymous_stage("__mix:#{node.id.downcase}")
        end
      end

      if resolved = outcome
        sig = Alchemy.canonical_mix_signature(input_tokens)
        rules[sig] = resolved unless sig.empty?
      end
    end

    @compiled_rules = rules
    @dirty = false
    rules
  end

  # Returns `true` when `ingredient_id` is produced as the named output of at least
  # one MIX rule in this `RecipeBook`.
  def produces_substance_id?(ingredient_id : String) : Bool
    clean = ingredient_id.strip.downcase
    return false if clean.empty?
    compile_rules! if @dirty
    @compiled_rules.each_value do |outcome|
      if outcome.kind == Alchemy::MixOutcomeKind::Substance && outcome.substance_id == clean
        return true
      end
    end
    false
  end

  # Evaluates a completed shake on the Potion Orb:
  # - `current_substance_id`: existing potion/stage token in the orb (`nil` or `""` when empty)
  # - `pending_ingredients`: ingredients fed into the orb since the last completed shake
  def evaluate_mix(
    current_substance_id : String?,
    pending_ingredients : ::Array(String),
    failed_id : String = "failed_brew",
  ) : Alchemy::MixOutcome
    compile_rules! if @dirty

    active_pending = pending_ingredients.compact_map do |item|
      s = item.strip.downcase
      s.empty? ? nil : s
    end

    cur = current_substance_id.try(&.strip.downcase) || ""

    # Shaking when no new ingredients were added is a pure physical slosh no-op
    if active_pending.empty?
      return Alchemy::MixOutcome.no_op(cur.empty? ? nil : cur)
    end

    tokens = [] of String
    tokens << cur unless cur.empty?
    tokens.concat(active_pending)

    sig = Alchemy.canonical_mix_signature(tokens)
    if matched = @compiled_rules[sig]?
      matched
    else
      Alchemy::MixOutcome.failed(failed_id)
    end
  end

  @@cached_master : RecipeBook? = nil
  @@master_hook_registered : Bool = false

  protected def self.register_master_cleanup! : Void
    return if @@master_hook_registered
    @@master_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@cached_master = nil
    end
  end

  def self.load_master(reload : Bool = false) : RecipeBook
    if Godot::Bridge.init_done?
      register_master_cleanup!
      if !reload && (cached = @@cached_master) && !cached.pointer.null? && cached.alive?
        return cached
      end
      if Godot::ResourceLoader.exists(Alchemy::DEFAULT_RECIPES_PATH)
        cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
        res = Godot::ResourceLoader.load(Alchemy::DEFAULT_RECIPES_PATH, "", cache_mode)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(RecipeBook)
            typed.ensure_defaults_if_empty!
            @@cached_master = typed
            return typed
          end
        end
      end
      inst = RecipeBook.create
      inst.populate_starter_defaults!
      @@cached_master = inst
      inst
    else
      inst = RecipeBook.new
      inst.populate_starter_defaults!
      inst
    end
  end
end
