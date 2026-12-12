require "spec"
require "../src/main"

private def shake_until_mixed!(orb : PotionOrb, max_steps : Int32 = 180) : Void
  cfg = CrShader::Liquid::OrbLiquidConfig.new(require_shake_to_mix: true, shake_mix_sensitivity: 0.72_f32)
  max_steps.times do |frame|
    dir = (frame // 6).even? ? 1.0_f32 : -1.0_f32
    orb.@liquid_state.apply_shake_impulse!(dir * 1800.0_f32, 450.0_f32, -dir * 14.0_f32, cfg)
    orb.simulate_step!(1.0_f32 / 60.0_f32)
    break if orb.pending_ingredients.empty? && !orb.@liquid_state.mixing_active
  end
end

describe "Potion Alchemy, FGD Master List & Dual-Hand System" do
  it "registers all alchemy classes in Godot::ClassRegistry" do
    [
      "FlaskDef",
      "FlaskList",
      "IngredientDef",
      "PotionDef",
      "IngredientList",
      "RecipeBook",
      "WorldIngredient",
      "WorldPotionOrb",
      "WorldPotionomicon",
      "DiscoveryPopup",
      "PotionomiconOverlay",
      "PlayerHands",
      "RecipeFlowchartPanel",
      "ExplosionVfx",
      "PotionSplashDecal",
      "SpiderWeb",
      "SpiderWebManager",
      "MusicManager",
      "SfxManager",
      "PlantDef",
      "PlantList",
      "WorldSeed",
      "PlantYieldSlot",
      "PlantPot",
      "EyeOpenOverlay",
      "TutorialObjectiveOverlay",
      "OpeningCutsceneController",
      "WizardVoiceBank",
      "DemonOrbVoiceBank",
      "HeldDemonOrb",
      "WorldDemonOrb",
    ].each do |cls|
      Godot::ClassRegistry.find(cls).should_not be_nil
    end
    PotionDef.godot_parent_class_name.should eq("IngredientDef")
  end

  it "defines locked-in raw ingredients & pastes alongside flasked Essence potions and branching PotionDef recipes (no extra raw ingredients)" do
    list = IngredientList.new.populate_starter_defaults!
    ids = list.ingredients.map(&.normalized_id)

    # Strict non-potion lock-in: exactly 8 raw ingredients + 3 pastes = 11 non-potion items
    non_potion_ids = list.ingredients.reject(&.potion?).map(&.normalized_id)
    non_potion_ids.should eq([
      "greenleaf",
      "demonweed",
      "skullcap",
      "greenleaf_paste",
      "skullcap_paste",
      "honeyfrond",
      "honeyfrond_paste",
      "imps_tail",
      "eye_of_beholding",
      "spider",
      "mandrake",
    ])

    potion_ids = list.ingredients.select(&.potion?).map(&.normalized_id)
    potion_ids.size.should eq(63)
    [
      "essence_of_imp",
      "essence_of_gaze",
      "essence_of_hell",
      "potion_of_hot_ass",
      "potion_of_the_third_eye",
      "thermonuclear_colon",
      "satans_maple_syrup",
      "abyssal_hangover",
      "lawnmower_latte",
      "pants_on_fire",
      "potion_of_fourth_wall",
      "brunch_of_the_damned",
      "hair_of_the_hellhound",
    ].each do |pid|
      potion_ids.should contain(pid)
    end
    ids.size.should eq(74)

    ids.should_not contain("redshroom")
    ids.should_not contain("redshroom_paste")
    ids.should_not contain("demonweed_paste")
    ids.should_not contain("greenleaf_seed")
    ids.should_not contain("honeyfrond_seed")
    ids.should_not contain("demonseed")
    ids.should_not contain("babydrake")
    ids.should_not contain("mother_natures_breath")
    list.find("Imp's Tail").not_nil!.normalized_id.should eq("imps_tail")

    fgd_ids = list.ingredients.select(&.generate_fgd_entity).map(&.normalized_id)
    fgd_ids.should eq(ids)
  end

  it "registers 2-layer FlaskDef profiles in FlaskList, converts Essences to PotionDef flasks, and evaluates all 41 branching recipes" do
    flask_list = FlaskList.new.populate_starter_defaults!
    flask_list.flasks.map(&.normalized_id).should eq(["test_tube", "round_flask", "beaker", "triangle_flask"])
    tt = flask_list.find("test_tube").not_nil!
    tt.effective_front_path.should eq("res://textures/potions/test_tube/front.png")
    tt.effective_mask_path.should eq("res://textures/potions/test_tube/liquid_mask.png")

    # Legacy `"small_round_flask"` ID resolves seamlessly via canonical alias to `"round_flask"`
    flask_list.find("small_round_flask").not_nil!.normalized_id.should eq("round_flask")

    list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!

    # Required PotionDef & flask_id mappings (including Essences converted to Potions!):
    {
      "essence_of_imp"          => "test_tube",
      "essence_of_gaze"         => "triangle_flask",
      "essence_of_hell"         => "round_flask",
      "basic_salve"             => "test_tube",
      "concentrated_salve"      => "test_tube",
      "failed_brew"             => "test_tube",
      "super_concetrated_salve" => "round_flask",
      "bombshine"               => "round_flask",
      "potion_of_hot_ass"       => "beaker",
      "potion_of_the_third_eye" => "beaker",
      "thermonuclear_colon"     => "round_flask",
      "satans_maple_syrup"      => "beaker",
      "abyssal_hangover"        => "triangle_flask",
    }.each do |pid, expected_flask|
      pdef = list.find(pid).not_nil!
      pdef.is_a?(PotionDef).should be_true
      pdef.potion?.should be_true
      pdef.is_potion.should be_true
      pdef.effective_flask_id.should eq(expected_flask)
      pdef.effective_flask_profile.not_nil!.id.should eq(expected_flask)
      list.find_spec(pid).not_nil!.flask_profile.not_nil!.id.should eq(expected_flask)
    end
    list.find_spec("bombshine").not_nil!.display_name.should eq("Boomshine")

    # Only the 8 locked-in raw ingredients and 3 pastes remain non-potion IngredientDef items
    [
      "greenleaf",
      "demonweed",
      "skullcap",
      "greenleaf_paste",
      "skullcap_paste",
      "honeyfrond",
      "honeyfrond_paste",
      "imps_tail",
      "eye_of_beholding",
      "spider",
      "mandrake",
    ].each do |raw_id|
      idef = list.find(raw_id).not_nil!
      idef.is_a?(PotionDef).should be_false
      idef.potion?.should be_false
      idef.is_potion.should be_false
      idef.effective_flask_id.should eq("")
      idef.flask_potion?.should be_false
      list.find_spec(raw_id).not_nil!.flask?.should be_false
    end

    # Every MIX rule in the 67-rule branching flowchart compiles with zero signature collisions,
    # and every paste (3) + every craftable potion (62, excluding failed_brew) is reachable!
    compiled = book.compile_rules!
    compiled.size.should eq(67)
    ["greenleaf_paste", "skullcap_paste", "honeyfrond_paste"].each do |paste_id|
      book.produces_substance_id?(paste_id).should be_true
    end
    list.ingredients.select(&.potion?).each do |pdef|
      next if pdef.normalized_id == "failed_brew"
      book.produces_substance_id?(pdef.normalized_id).should be_true
    end

    # Verify multi-tier recipe branches and cross-potion mixtures across all 6 clusters:
    book.evaluate_mix("concentrated_salve", ["greenleaf_paste"]).substance_id.should eq("super_concetrated_salve")
    book.evaluate_mix("concentrated_salve", ["honeyfrond_paste"]).substance_id.should eq("troll_sweat")
    book.evaluate_mix("troll_sweat", ["essence_of_imp"]).substance_id.should eq("immortal_armpit")
    book.evaluate_mix("meadow_mead", ["arachnid_espresso"]).substance_id.should eq("lawnmower_latte")
    book.evaluate_mix("wizards_nyquil", ["arachnid_espresso"]).substance_id.should eq("sleepwalking_draught")
    book.evaluate_mix(nil, ["honeyfrond", "honeyfrond"]).substance_id.should eq("honeyfrond_paste")
    book.evaluate_mix("honeyfrond_paste", ["spider"]).substance_id.should eq("bottled_cobweb")
    book.evaluate_mix("bottled_cobweb", ["greenleaf_paste"]).substance_id.should eq("wizard_denture_glue")
    book.evaluate_mix("sludge_of_regret", ["honeyfrond_paste"]).substance_id.should eq("dungeon_grout")
    book.evaluate_mix(nil, ["greenleaf", "mandrake"]).substance_id.should eq("screaming_salad_dressing")
    book.evaluate_mix(nil, ["honeyfrond", "spider"]).substance_id.should eq("eight_legged_lemonade")
    book.evaluate_mix("dad_bod_draught", ["hush_syrup"]).substance_id.should eq("couch_lock_cordial")
    book.evaluate_mix(nil, ["imps_tail"]).substance_id.should eq("essence_of_imp")
    book.evaluate_mix("essence_of_imp", ["spider"]).substance_id.should eq("potion_of_hot_ass")
    book.evaluate_mix("potion_of_hot_ass", ["demonweed"]).substance_id.should eq("thermonuclear_colon")
    book.evaluate_mix("thermonuclear_colon", ["devils_hot_sauce"]).substance_id.should eq("pants_on_fire")
    book.evaluate_mix(nil, ["eye_of_beholding"]).substance_id.should eq("essence_of_gaze")
    book.evaluate_mix("essence_of_gaze", ["super_concetrated_salve", "mandrake"]).substance_id.should eq("potion_of_the_third_eye")
    book.evaluate_mix("potion_of_the_third_eye", ["essence_of_gaze"]).substance_id.should eq("potion_of_fourth_wall")
    book.evaluate_mix("essence_of_imp", ["essence_of_gaze", "demonweed"]).substance_id.should eq("essence_of_hell")
    book.evaluate_mix("essence_of_hell", ["honeyfrond_paste"]).substance_id.should eq("satans_maple_syrup")
    book.evaluate_mix("satans_maple_syrup", ["caramel_crawlchiato"]).substance_id.should eq("brunch_of_the_damned")
    book.evaluate_mix("essence_of_hell", ["bottled_tantrum"]).substance_id.should eq("abyssal_hangover")
    book.evaluate_mix("abyssal_hangover", ["heartburn_hooch"]).substance_id.should eq("hair_of_the_hellhound")

    # Registering a new FlaskDef and referencing it from a new PotionDef works cleanly
    tall_vial = FlaskDef.new
    tall_vial.id = "tall_vial"
    tall_vial.display_name = "Tall Vial"
    flask_list.register_flask!(tall_vial)
    flask_list.find("tall_vial").should_not be_nil

    venom_potion = PotionDef.new
    venom_potion.id = "spider_venom_elixir"
    venom_potion.display_name = "Spider Venom Elixir"
    venom_potion.flask_id = "small_round_flask"
    venom_potion.flask_fill = 0.72_f32
    venom_potion.potion?.should be_true
    venom_potion.to_spec.flask?.should be_true
    venom_potion.to_spec.flask_profile.not_nil!.id.should eq("round_flask")

    beaker_potion = PotionDef.new
    beaker_potion.id = "beaker_draught"
    beaker_potion.flask_id = "beaker"
    beaker_potion.to_spec.flask_profile.not_nil!.id.should eq("beaker")

    tri_potion = PotionDef.new
    tri_potion.id = "conical_tincture"
    tri_potion.flask_id = "triangle_flask"
    tri_potion.to_spec.flask_profile.not_nil!.id.should eq("triangle_flask")

    # Plain IngredientDef marked with `is_potion = true` and `flask_id` also works as a potion
    marked_ing = IngredientDef.new
    marked_ing.id = "custom_tonic"
    marked_ing.is_potion = true
    marked_ing.flask_id = "test_tube"
    marked_ing.potion?.should be_true
    marked_ing.effective_flask_profile.not_nil!.id.should eq("test_tube")
  end

  it "gates sequential shakes: (Greenleaf -> Shake -> +Greenleaf -> Shake == Concentrated Salve) != (Greenleaf + Greenleaf -> Shake == Greenleaf Paste)" do
    ing_list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!
    greenleaf = ing_list.find_spec("greenleaf").not_nil!

    # Path A: 1 Greenleaf -> Shake (Basic Salve) -> +1 Greenleaf -> Shake (Concentrated Salve)
    orb_staged = PotionOrb.new
    orb_staged.ingredient_list_override = ing_list
    orb_staged.recipe_book_override = book

    orb_staged.feed_recipe_ingredient(greenleaf)
    orb_staged.pending_ingredients.should eq(["greenleaf"])
    shake_until_mixed!(orb_staged)
    orb_staged.current_substance_id.should eq("basic_salve")
    orb_staged.pending_ingredients.should be_empty

    orb_staged.feed_recipe_ingredient(greenleaf)
    shake_until_mixed!(orb_staged)
    orb_staged.current_substance_id.should eq("concentrated_salve")

    # Path B: 2 Greenleafs added together -> Single Shake (Greenleaf Paste)
    orb_batch = PotionOrb.new
    orb_batch.ingredient_list_override = ing_list
    orb_batch.recipe_book_override = book

    orb_batch.feed_recipe_ingredient(greenleaf)
    orb_batch.feed_recipe_ingredient(greenleaf)
    orb_batch.pending_ingredients.should eq(["greenleaf", "greenleaf"])
    shake_until_mixed!(orb_batch)
    orb_batch.current_substance_id.should eq("greenleaf_paste")
  end

  it "evaluates Skullcap Paste, Demonweed EXPLODE reaction, and Failed Brew fallback" do
    ing_list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!
    skullcap = ing_list.find_spec("skullcap").not_nil!
    demonweed = ing_list.find_spec("demonweed").not_nil!

    # Skullcap + Skullcap -> Skullcap Paste
    orb = PotionOrb.new
    orb.ingredient_list_override = ing_list
    orb.recipe_book_override = book
    orb.feed_recipe_ingredient(skullcap)
    orb.feed_recipe_ingredient(skullcap)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("skullcap_paste")

    # Dump orb via secondary use (`TAB` / `R`)
    orb.dump_contents!
    orb.current_substance_id.should be_nil
    orb.fill_amount.should eq(0.0_f32)

    # Demonweed + Demonweed -> EXPLODE
    orb.feed_recipe_ingredient(demonweed)
    orb.feed_recipe_ingredient(demonweed)
    shake_until_mixed!(orb)
    orb.last_reaction.should eq(Alchemy::ReactionKind::Explode)
    orb.current_substance_id.should be_nil
    orb.fill_amount.should eq(0.0_f32)

    # Unmatched combination (Skullcap + Demonweed) -> Failed Brew
    orb.feed_recipe_ingredient(skullcap)
    orb.feed_recipe_ingredient(demonweed)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("failed_brew")
    orb.liquid_color.r.should be_close(ing_list.failed_spec.color.r, 0.01)
  end

  it "supports direct anonymous MIX -> MIX chaining across sequential shakes" do
    nodes = [
      Alchemy::RecipeNodeSpec.new("n_g", "ingredient", "greenleaf"),
      Alchemy::RecipeNodeSpec.new("n_r", "ingredient", "skullcap"),
      Alchemy::RecipeNodeSpec.new("n_d", "ingredient", "demonweed"),
      Alchemy::RecipeNodeSpec.new("mix_stage_1", "mix"),
      Alchemy::RecipeNodeSpec.new("mix_stage_2", "mix"),
      Alchemy::RecipeNodeSpec.new("n_out", "ingredient", "concentrated_salve"),
    ]
    edges = [
      Alchemy::RecipeEdgeSpec.new("n_g", 0, "mix_stage_1", 0),
      Alchemy::RecipeEdgeSpec.new("n_r", 0, "mix_stage_1", 1),
      Alchemy::RecipeEdgeSpec.new("mix_stage_1", 0, "mix_stage_2", 0),
      Alchemy::RecipeEdgeSpec.new("n_d", 0, "mix_stage_2", 1),
      Alchemy::RecipeEdgeSpec.new("mix_stage_2", 0, "n_out", 0),
    ]
    custom_book = RecipeBook.new.set_graph!(nodes, edges)

    out1 = custom_book.evaluate_mix(nil, ["greenleaf", "skullcap"])
    out1.kind.should eq(Alchemy::MixOutcomeKind::AnonymousStage)

    out2 = custom_book.evaluate_mix(out1.substance_id, ["demonweed"])
    out2.kind.should eq(Alchemy::MixOutcomeKind::Substance)
    out2.substance_id.should eq("concentrated_salve")
  end

  it "handles dual-hand Q/E drag-to-orb feeding, drag-away cancellation, TAB/R dump, charge-to-throw scaling, and snapshot persistence" do
    vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
    ing_list = IngredientList.new.populate_starter_defaults!
    greenleaf = ing_list.find_spec("greenleaf").not_nil!

    hands = PlayerHands.new
    hands.left_slot.empty?.should be_true
    hands.right_slot.empty?.should be_true

    # Equip Greenleaf in Left Hand, PotionOrb in Right Hand
    hands.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
    orb = hands.equip_orb!(Alchemy::HandSide::Right).not_nil!
    orb.ingredient_list_override = ing_list

    # 1. Hold Q, drag slightly upward/left (NOT over Right Hand orb), release Q -> NOT consumed!
    hands.begin_use!(Alchemy::HandSide::Left).should be_true
    hands.feed_use_mouse_delta!(Alchemy::HandSide::Left, 30.0_f32, -80.0_f32, vp)
    hands.end_use!(Alchemy::HandSide::Left, vp).should be_false
    hands.left_slot.holds_ingredient?.should be_true
    orb.pending_ingredients.should be_empty

    # 2. Hold Q, drag across screen onto Right Hand PotionOrb center, release Q -> EATEN!
    orb_rect = orb.screen_drop_rect(vp)
    orb_center = orb_rect.position + orb_rect.size * 0.5_f32
    cur_center = hands.left_slot.current_card_center(vp)
    delta_to_orb = orb_center - cur_center

    hands.begin_use!(Alchemy::HandSide::Left).should be_true
    hands.feed_use_mouse_delta!(Alchemy::HandSide::Left, delta_to_orb.x, delta_to_orb.y, vp)
    hands.end_use!(Alchemy::HandSide::Left, vp).should be_true
    hands.left_slot.empty?.should be_true
    orb.pending_ingredients.should eq(["greenleaf"])

    # 3. Snapshot round-trip when transferring orb from Right Hand to Left Hand
    saved_snap = orb.export_snapshot
    saved_snap.pending_ingredients.should eq(["greenleaf"])

    # 4. Charge-to-throw velocity scaling: tap vs partial charge vs full charge
    hands.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
    hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_true
    hands.advance_throw_charge!(Alchemy::HandSide::Left, 0.05_f32) # quick tap <= 0.16s
    tap_res = hands.release_throw_charge!(Alchemy::HandSide::Left)
    tap_res[:thrown].should be_true
    tap_res[:ratio].should eq(0.0_f32)
    tap_res[:speed].should be_close(hands.min_drop_speed, 0.01_f32)

    # Full charge on Right Hand orb
    hands.begin_throw_charge!(Alchemy::HandSide::Right).should be_true
    hands.advance_throw_charge!(Alchemy::HandSide::Right, 1.50_f32) # >= max_throw_charge_time
    full_res = hands.release_throw_charge!(Alchemy::HandSide::Right)
    full_res[:thrown].should be_true
    full_res[:ratio].should eq(1.0_f32)
    full_res[:speed].should be_close(hands.max_throw_speed, 0.01_f32)
    full_res[:speed].should be > tap_res[:speed]
    hands.right_slot.empty?.should be_true

    # Re-pick up orb into Left Hand with saved snapshot (unshaken greenleaf) and dump via Secondary Use (`TAB`)
    left_orb = hands.equip_orb!(Alchemy::HandSide::Left, saved_snap).not_nil!
    left_orb.held_side.should eq(Alchemy::HandSide::Left)
    left_orb.pending_ingredients.should eq(["greenleaf"])
    hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_true
    left_orb.pending_ingredients.should be_empty
    left_orb.fill_amount.should eq(0.0_f32)
    hands.right_slot.empty?.should be_true
  end

  it "preserves live liquid slosh kinematics across WorldPotionOrb drop/bounce/pickup and extracts potion results on dump" do
    ing_list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!
    greenleaf = ing_list.find_spec("greenleaf").not_nil!

    hands = PlayerHands.new
    orb = hands.equip_orb!(Alchemy::HandSide::Right).not_nil!
    orb.ingredient_list_override = ing_list
    orb.recipe_book_override = book

    # Brew Basic Salve in Right Hand orb while Left Hand is EMPTY
    orb.feed_recipe_ingredient(greenleaf)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("basic_salve")

    # Export snapshot mid-slosh into a WorldPotionOrb, simulate a floor bounce, and re-export
    orb.@liquid_state.wobble_tilt = 0.28_f32
    orb.@liquid_state.wobble_velocity = -1.45_f32
    dropped_snap = orb.export_snapshot(extra_agitation: 0.30_f32)
    dropped_snap.wobble_tilt.should be_close(0.28_f32, 0.001_f32)
    dropped_snap.wobble_velocity.should be_close(-1.45_f32, 0.001_f32)

    world_orb = WorldPotionOrb.new
    world_orb.apply_snapshot!(dropped_snap)
    bounce_snap = world_orb.simulate_world_step!(1.0_f32 / 60.0_f32, horiz_dv: 4.2_f32, vert_dv: -6.5_f32, roll_rate: 5.0_f32)
    bounce_snap.fill_amount.should be > 0.10_f32
    bounce_snap.agitation.should be > 0.30_f32
    world_orb.live_liquid_state.wobble_tilt.abs.should be > 0.01_f32

    picked_up_snap = world_orb.brew_snapshot
    picked_up_snap.current_substance_id.should eq("basic_salve")
    picked_up_snap.wobble_tilt.should be_close(world_orb.live_liquid_state.wobble_tilt, 0.001_f32)

    # 1. Dump with Left Hand EMPTY -> pours `basic_salve` directly into Left Hand!
    hands.left_slot.empty?.should be_true
    hands.trigger_secondary_use!(Alchemy::HandSide::Right).should be_true
    orb.current_substance_id.should be_nil
    orb.fill_amount.should eq(0.0_f32)
    hands.left_slot.holds_ingredient?.should be_true
    hands.left_slot.ingredient.not_nil!.id.should eq("basic_salve")
    hands.last_extracted_to_hand_id.should eq("basic_salve")
    hands.last_dumped_at_feet_id.should be_nil

    # 2. Brew Greenleaf Paste in Right Hand orb while Left Hand STILL holds `basic_salve` (both hands full!)
    orb.feed_recipe_ingredient(greenleaf)
    orb.feed_recipe_ingredient(greenleaf)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("greenleaf_paste")

    # Dump with BOTH hands full -> keeps `basic_salve` in Left Hand and dumps `greenleaf_paste` at feet!
    hands.trigger_secondary_use!(Alchemy::HandSide::Right).should be_true
    orb.current_substance_id.should be_nil
    hands.left_slot.ingredient.not_nil!.id.should eq("basic_salve")
    hands.last_dumped_at_feet_id.should eq("greenleaf_paste")
  end

  it "mixes thrown WorldPotionOrb contents on high-force collisions while ignoring gentle drop bounces" do
    ing_list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!
    greenleaf = ing_list.find_spec("greenleaf").not_nil!
    demonweed = ing_list.find_spec("demonweed").not_nil!
    skullcap = ing_list.find_spec("skullcap").not_nil!

    # 1. Feed 1 Greenleaf without shaking, export snapshot to WorldPotionOrb
    orb = PotionOrb.new
    orb.ingredient_list_override = ing_list
    orb.recipe_book_override = book
    orb.feed_recipe_ingredient(greenleaf)
    orb.pending_ingredients.should eq(["greenleaf"])

    world_orb = WorldPotionOrb.new
    world_orb.ingredient_list_override = ing_list
    world_orb.recipe_book_override = book
    world_orb.apply_snapshot!(orb.export_snapshot(extra_agitation: 0.25_f32))

    # Gentle tap-drop floor impact (4.2 m/s < min_mix_impact_speed 7.5 m/s) -> sloshes ONLY, does NOT mix!
    world_orb.handle_collision_impact!(4.2_f32).should be_false
    gentle_snap = world_orb.brew_snapshot
    gentle_snap.pending_ingredients.should eq(["greenleaf"])
    gentle_snap.current_substance_id.should be_nil
    world_orb.live_liquid_state.agitation.should be > 0.25_f32

    # Forceful charged-throw wall/floor impact (11.5 m/s >= 7.5 m/s) -> MIXES into `basic_salve`!
    world_orb.handle_collision_impact!(11.5_f32).should be_true
    mixed_snap = world_orb.brew_snapshot
    mixed_snap.pending_ingredients.should be_empty
    mixed_snap.current_substance_id.should eq("basic_salve")

    # Re-pick up into PlayerHands, add 2nd Greenleaf, throw forcefully again -> `concentrated_salve`!
    hands = PlayerHands.new
    held_orb = hands.equip_orb!(Alchemy::HandSide::Right, mixed_snap).not_nil!
    held_orb.ingredient_list_override = ing_list
    held_orb.recipe_book_override = book
    held_orb.current_substance_id.should eq("basic_salve")
    held_orb.feed_recipe_ingredient(greenleaf)

    world_orb_2 = WorldPotionOrb.new
    world_orb_2.ingredient_list_override = ing_list
    world_orb_2.recipe_book_override = book
    world_orb_2.apply_snapshot!(held_orb.export_snapshot)
    world_orb_2.handle_collision_impact!(10.5_f32).should be_true
    world_orb_2.brew_snapshot.current_substance_id.should eq("concentrated_salve")

    # Invalid combo thrown hard -> `failed_brew`
    orb_bad = PotionOrb.new
    orb_bad.ingredient_list_override = ing_list
    orb_bad.recipe_book_override = book
    orb_bad.feed_recipe_ingredient(skullcap)
    orb_bad.feed_recipe_ingredient(demonweed)
    w_bad = WorldPotionOrb.new
    w_bad.ingredient_list_override = ing_list
    w_bad.recipe_book_override = book
    w_bad.apply_snapshot!(orb_bad.export_snapshot)
    w_bad.handle_collision_impact!(9.5_f32).should be_true
    w_bad.brew_snapshot.current_substance_id.should eq("failed_brew")

    # Volatile 2x Demonweed thrown hard -> `Explode` reaction & empties orb!
    orb_boom = PotionOrb.new
    orb_boom.ingredient_list_override = ing_list
    orb_boom.recipe_book_override = book
    orb_boom.feed_recipe_ingredient(demonweed)
    orb_boom.feed_recipe_ingredient(demonweed)
    w_boom = WorldPotionOrb.new
    w_boom.ingredient_list_override = ing_list
    w_boom.recipe_book_override = book
    w_boom.apply_snapshot!(orb_boom.export_snapshot)
    w_boom.handle_collision_impact!(13.0_f32).should be_true
    w_boom.last_reaction.should eq(Alchemy::ReactionKind::Explode)
    w_boom.brew_snapshot.current_substance_id.should be_nil
    w_boom.brew_snapshot.pending_ingredients.should be_empty
    w_boom.fill_amount.should eq(0.0_f32)
  end

  it "rotates around PivotPoint within 25% arm-height soft play, catches up on far cross-screen drags, and smoothly springs back" do
    vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
    ing_list = IngredientList.new.populate_starter_defaults!
    greenleaf = ing_list.find_spec("greenleaf").not_nil!

    hands = PlayerHands.new
    hands.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
    orb = hands.equip_orb!(Alchemy::HandSide::Right).not_nil!
    orb.ingredient_list_override = ing_list

    rest_left_marker = hands.rest_hold_marker_position(Alchemy::HandSide::Left, vp)
    rest_left_marker.x.should be_close(252.0_f32, 0.5_f32)
    rest_left_marker.y.should be_close(534.0_f32, 0.5_f32)

    rest_left_pivot = hands.rest_pivot_position(Alchemy::HandSide::Left, vp)
    rest_left_pivot.x.should be_close(189.0_f32, 0.5_f32)
    rest_left_pivot.y.should be_close(792.0_f32, 0.5_f32)

    # 1. Mid-range horizontal drag (+130 px): forearm rotates around PivotPoint more than PivotPoint moves!
    hands.begin_use!(Alchemy::HandSide::Left).should be_true
    hands.feed_use_mouse_delta!(Alchemy::HandSide::Left, 130.0_f32, 0.0_f32, vp)
    mid_marker = hands.current_hold_marker_position(Alchemy::HandSide::Left, vp)
    mid_pivot = hands.current_pivot_position(Alchemy::HandSide::Left, vp)
    hold_travel = (mid_marker - rest_left_marker).length
    pivot_travel = (mid_pivot - rest_left_pivot).length
    hold_travel.should be > 95.0_f32
    pivot_travel.should be < 126.0_f32 # within 25% of 504px arm height
    pivot_travel.should be < (hold_travel * 0.45_f32)
    hands.end_use!(Alchemy::HandSide::Left, vp).should be_false
    90.times { hands._process(1.0 / 60.0) }

    # 2. Attempt to drag way past the top of the screen (-900 px) -> rotated cut-edge guard keeps forearm bottom off-screen!
    hands.begin_use!(Alchemy::HandSide::Left).should be_true
    hands.feed_use_mouse_delta!(Alchemy::HandSide::Left, 120.0_f32, -900.0_f32, vp)
    clamped_marker = hands.current_hold_marker_position(Alchemy::HandSide::Left, vp)
    clamped_marker.y.should be > 350.0_f32
    hands.end_use!(Alchemy::HandSide::Left, vp).should be_false
    90.times { hands._process(1.0 / 60.0) }

    # 3. Drag Left Hand all the way across onto Right Hand's PotionOrb -> PivotPoint catches up so HoldMarker feeds orb!
    orb_center = orb.screen_drop_rect(vp).position + orb.screen_drop_rect(vp).size * 0.5_f32
    cur_marker = hands.current_hold_marker_position(Alchemy::HandSide::Left, vp)
    delta = orb_center - cur_marker

    hands.begin_use!(Alchemy::HandSide::Left).should be_true
    hands.feed_use_mouse_delta!(Alchemy::HandSide::Left, delta.x, delta.y, vp)
    hands.end_use!(Alchemy::HandSide::Left, vp).should be_true
    hands.left_slot.empty?.should be_true
    # Immediately after releasing Q over the orb, the empty hand hasn't snapped back in 1 frame:
    hands.left_slot.drag_offset.x.should be > 400.0_f32

    # Stepping `_process` smoothly returns the empty hand back to rest (0, 0)
    90.times { hands._process(1.0 / 60.0) }
    hands.left_slot.drag_offset.length.should be < 1.0_f32
  end

  it "tracks one-time item discoveries on pickup & brewing, fades DiscoveryPopup, and turns Potionomicon spreads via Secondary Use drag" do
    vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
    ing_list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!
    journal = Alchemy::DiscoveryJournal.new

    greenleaf = ing_list.find_spec("greenleaf").not_nil!
    skullcap = ing_list.find_spec("skullcap").not_nil!

    hands = PlayerHands.new
    hands.journal_override = journal

    # Equip Potionomicon in Left Hand and open it via Q (`begin_use!`)
    hands.equip_potionomicon!(Alchemy::HandSide::Left).should be_true
    hands.left_slot.holds_potionomicon?.should be_true
    hands.left_slot.book_open.should be_false

    hands.begin_use!(Alchemy::HandSide::Left).should be_true
    hands.left_slot.book_open.should be_true
    ov = hands.potionomicon_overlay.not_nil!
    plist = PlantList.new.populate_starter_defaults!
    ov.ingredient_list_override = ing_list
    ov.plant_list_override = plist
    ov.is_open?.should be_true
    ov.held_side.should eq(Alchemy::HandSide::Left)
    ov.spread_index.should eq(0)

    # Tall portrait folio dimensions (~100%+ bigger than old 162px strip)
    PotionomiconOverlay::PAGE_VP_HEIGHT.should be > PotionomiconOverlay::PAGE_VP_WIDTH
    book_rect = ov.layout_book_in_bottom_quarter!(vp)
    book_rect.size.y.should be >= 340.0_f32
    book_rect.size.x.should be >= 500.0_f32

    # 4 ordered sections (Seeds -> Ingredients -> Pastes -> Potions), each starting with a Section Cover Page!
    cov_seeds = ov.find_cover_page_index(Alchemy::BookSection::Seeds).not_nil!
    cov_ings = ov.find_cover_page_index(Alchemy::BookSection::Ingredients).not_nil!
    cov_pastes = ov.find_cover_page_index(Alchemy::BookSection::Pastes).not_nil!
    cov_potions = ov.find_cover_page_index(Alchemy::BookSection::Potions).not_nil!
    cov_seeds.should eq(0)
    cov_ings.should eq(5)     # 1 cover + 4 seeds
    cov_pastes.should eq(14)  # + 1 cover + 8 raw ingredients
    cov_potions.should eq(18) # + 1 cover + 3 pastes
    ov.total_pages.should eq(82) # + 1 cover + 63 potions = 82 pages (41 spreads)

    {
      cov_seeds   => "Seeds",
      cov_ings    => "Ingredients",
      cov_pastes  => "Pastes",
      cov_potions => "Potions",
    }.each do |cidx, expected_sec_title|
      cdata = ov.page_display_data(cidx)
      cdata[:is_cover].should be_true
      cdata[:discovered].should be_true
      cdata[:title].should eq(expected_sec_title)
      cdata[:description].should contain("Discovered: 0 /")
    end

    # Picking up a seed (`greenleaf_seed`) unlocks it in the Seeds section and updates the Seeds cover counter!
    gl_seed_spec = plist.find_spec_by_seed_id("greenleaf_seed").not_nil!
    seed_page = ov.find_page_index_for_item("greenleaf_seed").not_nil!
    ov.page_display_data(seed_page)[:title].should eq("???")
    hands.equip_seed!(Alchemy::HandSide::Right, gl_seed_spec).should be_true
    journal.discovered?("greenleaf_seed").should be_true
    ov.page_display_data(seed_page)[:title].should eq("Greenleaf Seed")
    ov.page_display_data(cov_seeds)[:description].should contain("Discovered: 1 / 4")
    hands.begin_throw_charge!(Alchemy::HandSide::Right).should be_true
    hands.release_throw_charge!(Alchemy::HandSide::Right)[:thrown].should be_true
    3.times { hands.discovery_popup.not_nil!.step_popup!(5.0_f32) }

    # All ingredient entries start greyed-out & hidden ("???") before discovery
    gl_page = ov.find_page_index_for_item("greenleaf").not_nil!
    gl_locked = ov.page_display_data(gl_page)
    gl_locked[:discovered].should be_false
    gl_locked[:title].should eq("???")

    # Picking up Greenleaf in Right Hand unlocks it ONCE and triggers DiscoveryPopup
    hands.equip_ingredient!(Alchemy::HandSide::Right, greenleaf).should be_true
    journal.discovered?("greenleaf").should be_true
    popup = hands.discovery_popup.not_nil!
    popup.active?.should be_true
    popup.current_message.should eq("Greenleaf has been discovered!")

    # Step popup through fade-in -> hold -> fade-out
    popup.step_popup!(0.35_f32).should be > 0.95_f32
    popup.step_popup!(1.90_f32)
    popup.step_popup!(0.65_f32).should eq(0.0_f32)
    popup.active?.should be_false

    # Greenleaf's page in the Ingredients section now reveals its real name and description!
    gl_unlocked = ov.page_display_data(gl_page)
    gl_unlocked[:discovered].should be_true
    gl_unlocked[:section].should eq(Alchemy::BookSection::Ingredients)
    gl_unlocked[:title].should eq("Greenleaf")
    gl_unlocked[:description].should contain("herb")

    # Dropping and re-picking up Greenleaf does NOT trigger a duplicate popup!
    hands.begin_throw_charge!(Alchemy::HandSide::Right).should be_true
    hands.release_throw_charge!(Alchemy::HandSide::Right)[:thrown].should be_true
    hands.equip_ingredient!(Alchemy::HandSide::Right, greenleaf).should be_true
    popup.active?.should be_false

    # Brewing `skullcap_paste` in a PotionOrb also unlocks it in the journal!
    orb = PotionOrb.new
    orb.ingredient_list_override = ing_list
    orb.recipe_book_override = book
    orb.journal_override = journal
    orb.feed_recipe_ingredient(skullcap)
    orb.feed_recipe_ingredient(skullcap)
    shake_until_mixed!(orb)
    journal.discovered?("skullcap_paste").should be_true

    # Turn page forward (Spread 0 -> Spread 1) by holding TAB (`trigger_secondary_use!`) and dragging mouse LEFT
    hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_true
    hands.left_slot.is_turning_page.should be_true
    hands.feed_page_turn_mouse_delta!(Alchemy::HandSide::Left, -110.0_f32)
    ov.turn_direction.should eq(1)
    ov.turn_progress.should be > 0.30_f32
    hands.end_page_turn_drag!(Alchemy::HandSide::Left).should be_true
    30.times { ov.step_turn!(1.0_f32 / 60.0_f32) }
    ov.spread_index.should eq(1)
    ov.turn_direction.should eq(0)

    # Small cancelled drag right (< threshold) springs back to 0 without changing spread
    hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_true
    hands.feed_page_turn_mouse_delta!(Alchemy::HandSide::Left, 20.0_f32)
    hands.end_page_turn_drag!(Alchemy::HandSide::Left).should be_true
    30.times { ov.step_turn!(1.0_f32 / 60.0_f32) }
    ov.spread_index.should eq(1)

    # Full drag right turns backward (Spread 1 -> Spread 0)
    hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_true
    hands.feed_page_turn_mouse_delta!(Alchemy::HandSide::Left, 120.0_f32)
    ov.turn_direction.should eq(-1)
    hands.end_page_turn_drag!(Alchemy::HandSide::Left).should be_true
    30.times { ov.step_turn!(1.0_f32 / 60.0_f32) }
    ov.spread_index.should eq(0)

    # Starting a throw while the book is open automatically closes the book overlay!
    hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_true
    hands.left_slot.book_open.should be_false
    ov.is_open?.should be_false
    hands.release_throw_charge!(Alchemy::HandSide::Left)[:item_id].should eq("potionomicon")
  end

  it "keeps player and world item physics layers mutually non-colliding while preserving raycast pickup" do
    (Alchemy::PLAYER_COLLISION_MASK & Alchemy::ITEM_COLLISION_LAYER).should eq(0_u32)
    (Alchemy::ITEM_COLLISION_MASK & Alchemy::PLAYER_COLLISION_LAYER).should eq(0_u32)
    (Alchemy::PLAYER_COLLISION_MASK & 1_u32).should eq(1_u32) # Player still collides with Level
    (Alchemy::ITEM_COLLISION_MASK & 1_u32).should eq(1_u32)   # Items still collide with Level
    (Alchemy::ITEM_COLLISION_MASK & 8_u32).should eq(8_u32)   # Items still collide with other Items
    (Alchemy::ITEM_COLLISION_MASK & Alchemy::DESTROYABLE_COLLISION_LAYER).should eq(Alchemy::DESTROYABLE_COLLISION_LAYER)
    (Alchemy::INTERACT_RAY_MASK & Alchemy::ITEM_COLLISION_LAYER).should eq(Alchemy::ITEM_COLLISION_LAYER)
  end

  it "brews Bombshine via sequential skullcap_paste + demonweed -> mix -> demonweed -> mix and rejects unshaken shortcut" do
    ing_list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!
    skullcap = ing_list.find_spec("skullcap").not_nil!
    skullcap_paste = ing_list.find_spec("skullcap_paste").not_nil!
    demonweed = ing_list.find_spec("demonweed").not_nil!
    spider = ing_list.find_spec("spider").not_nil!

    # 1. Full in-orb chain: Skullcap + Skullcap -> Mix (Skullcap Paste) -> +Demonweed -> Mix -> +Demonweed -> Mix == Bombshine
    hands = PlayerHands.new
    orb = hands.equip_orb!(Alchemy::HandSide::Right).not_nil!
    orb.ingredient_list_override = ing_list
    orb.recipe_book_override = book

    orb.feed_recipe_ingredient(skullcap)
    orb.feed_recipe_ingredient(skullcap)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("skullcap_paste")

    orb.feed_recipe_ingredient(demonweed)
    shake_until_mixed!(orb)
    stage_id = orb.current_substance_id.not_nil!
    stage_id.starts_with?("__mix:").should be_true

    orb.feed_recipe_ingredient(demonweed)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("bombshine")

    # Pour Bombshine into empty Left Hand via Secondary Use (`R`)
    hands.trigger_secondary_use!(Alchemy::HandSide::Right).should be_true
    hands.left_slot.holds_ingredient?.should be_true
    hands.left_slot.ingredient.not_nil!.id.should eq("bombshine")

    # 2. Starting directly from extracted `skullcap_paste` item + `demonweed` -> Mix -> +`demonweed` -> Mix == Bombshine
    orb.feed_recipe_ingredient(skullcap_paste)
    orb.feed_recipe_ingredient(demonweed)
    shake_until_mixed!(orb)
    orb.current_substance_id.not_nil!.starts_with?("__mix:").should be_true

    orb.feed_recipe_ingredient(demonweed)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("bombshine")
    orb.dump_contents!

    # 3. Adding both Demonweeds simultaneously without intermediate mix fails -> `failed_brew`
    orb.feed_recipe_ingredient(skullcap_paste)
    orb.feed_recipe_ingredient(demonweed)
    orb.feed_recipe_ingredient(demonweed)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("failed_brew")
    orb.dump_contents!

    # 4. Harvested Spider can be fed cleanly into the PotionOrb
    orb.feed_recipe_ingredient(spider)
    orb.pending_ingredients.should eq(["spider"])
    orb.fill_amount.should be >= 0.0_f32
  end

  it "spawns spider webs every 60±15s ONLY when player looks away, moves spiders radially within web bounds, and animates ExplosionVfx" do
    mgr = SpiderWebManager.new
    mgr.seed_rng!(42_i64)

    # 1. Verify 60 ± 15s spawn interval distribution
    min_rolled = 999.0_f32
    max_rolled = 0.0_f32
    64.times do
      d = mgr.roll_next_spawn_delay
      d.should be >= 45.0_f32
      d.should be <= 75.0_f32
      min_rolled = Math.min(min_rolled, d)
      max_rolled = Math.max(max_rolled, d)
    end
    (max_rolled - min_rolled).should be > 15.0_f32

    # 2. Register a ceiling-corner web at `(0, 9.4, -6.0)` (`3.5m x 3.0m`)
    slot = Alchemy::WebSlotGeometry.new(
      slot_key: "web_position_0:test",
      slot_name: "web_position_0",
      center: Godot::Vector3.new(0.0_f32, 9.4_f32, -6.0_f32),
      normal: Godot::Vector3.new(0.0_f32, -0.6_f32, 0.8_f32),
      right: Godot::Vector3::RIGHT,
      half_width: 1.75_f32,
      half_height: 1.50_f32
    )
    mgr.register_slot_geometry!(slot).should be_true
    mgr.registered_slot_count.should eq(1)
    mgr.set_spawn_timer!(60.0_f32)

    cam_pos = Godot::Vector3.new(0.0_f32, 1.626_f32, 0.0_f32)
    looking_at_web = (slot.center - cam_pos).normalized
    looking_peripheral = Godot::Vector3.new(0.55_f32, 0.35_f32, -0.75_f32).normalized
    looking_away = Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32) # facing +Z, completely away from -Z web

    mgr.player_looking_away?(slot, cam_pos, looking_at_web).should be_false
    mgr.player_looking_away?(slot, cam_pos, looking_peripheral).should be_false
    mgr.player_looking_away?(slot, cam_pos, looking_away).should be_true

    # Timer reaches 0 while player is looking AT or peripherally near the web -> MUST NOT SPAWN!
    mgr.step_spawner!(65.0_f32, cam_pos, looking_at_web).should be_nil
    mgr.time_until_next_spawn.should eq(0.0_f32)
    mgr.active_web_count.should eq(0)

    mgr.step_spawner!(1.0_f32, cam_pos, looking_peripheral).should be_nil
    mgr.active_web_count.should eq(0)

    # Player turns away -> IMMEDIATELY spawns the web and rolls next 45..75s timer!
    web = mgr.step_spawner!(0.016_f32, cam_pos, looking_away).not_nil!
    mgr.active_web_count.should eq(1)
    mgr.time_until_next_spawn.should be >= 45.0_f32
    mgr.time_until_next_spawn.should be <= 75.0_f32

    # Occupied slot does not double-spawn even after another 80s looking away
    mgr.step_spawner!(80.0_f32, cam_pos, looking_away).should be_nil
    mgr.active_web_count.should eq(1)

    # 3. Radial spider motion & random rotations strictly inside web bounds
    web.seed_rng!(1337_i64)
    ext = web.max_spider_extents
    start_r = web.radial_frac
    start_rot = web.spider_rotation
    saw_radial_change = false
    saw_rot_change = false

    360.times do
      pos2d = web.step_spider!(1.0_f32 / 60.0_f32)
      nx = pos2d.x / ext.x
      ny = pos2d.y / ext.y
      (nx * nx + ny * ny).should be <= 1.001_f32
      saw_radial_change = true if (web.radial_frac - start_r).abs > 0.15_f32
      saw_rot_change = true if (web.spider_rotation - start_rot).abs > 0.08_f32
    end
    saw_radial_change.should be_true
    saw_rot_change.should be_true

    # 4. ExplosionVfx lifecycle
    vfx = ExplosionVfx.new
    vfx.duration = 0.40_f32
    vfx.step_vfx!(0.08_f32).should be_false
    vfx.current_scale_factor.should be > 0.60_f32
    vfx.current_alpha.should eq(1.0_f32)
    vfx.step_vfx!(0.20_f32).should be_false
    vfx.current_alpha.should be < 0.85_f32
    vfx.step_vfx!(0.20_f32).should be_true
    vfx.finished?.should be_true
    vfx.current_alpha.should eq(0.0_f32)
  end

  it "maps 3D light attenuation and irradiance to 2D CanvasItem modulation accurately" do
    # Zero irradiance (pitch-dark unlit room) -> pure black modulate
    dark = Alchemy::WorldLightSampler.irradiance_to_canvas_modulate(0.0_f32, 0.0_f32, 0.0_f32)
    dark.r.should eq(0.0_f32)
    dark.g.should eq(0.0_f32)
    dark.b.should eq(0.0_f32)
    dark.a.should eq(1.0_f32)

    # Unit neutral irradiance -> full neutral white modulate (1, 1, 1)
    lit = Alchemy::WorldLightSampler.irradiance_to_canvas_modulate(1.0_f32, 1.0_f32, 1.0_f32)
    lit.r.should be_close(1.0_f32, 0.01_f32)
    lit.g.should be_close(1.0_f32, 0.01_f32)
    lit.b.should be_close(1.0_f32, 0.01_f32)

    # Colored warm torch irradiance -> warm red/amber dominance
    warm = Alchemy::WorldLightSampler.irradiance_to_canvas_modulate(0.95_f32, 0.45_f32, 0.12_f32)
    warm.r.should be > warm.g
    warm.g.should be > warm.b

    # Omni attenuation decays monotonically with distance and vanishes at/past range
    near_att = Alchemy::WorldLightSampler.omni_attenuation(1.5_f32, 10.0_f32, 1.0_f32)
    far_att = Alchemy::WorldLightSampler.omni_attenuation(7.5_f32, 10.0_f32, 1.0_f32)
    out_att = Alchemy::WorldLightSampler.omni_attenuation(10.5_f32, 10.0_f32, 1.0_f32)
    near_att.should be > far_att
    far_att.should be > 0.0_f32
    out_att.should eq(0.0_f32)
  end

  it "shatters flask potions on high-force impacts, keeps gentle drops intact, and aligns PotionSplashDecal basis for wall drips and floors" do
    # 1. Vertical wall alignment -> +Y column along wall normal, +Z column straight downhill (+Vector3::DOWN), right-handed basis
    wall_norm = Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32)
    wall_aligned = PotionSplashDecal.build_surface_basis(wall_norm, Godot::Vector3.new(2.0_f32, -1.5_f32, -10.0_f32))
    wb = wall_aligned[:basis]
    wall_aligned[:wall_steepness].should be_close(1.0_f32, 0.001_f32)
    wb.col_y.dot(wall_norm).should be_close(1.0_f32, 0.001_f32)
    wb.col_z.dot(Godot::Vector3::DOWN).should be_close(1.0_f32, 0.001_f32)
    wb.col_x.cross(wb.col_y).dot(wb.col_z).should be_close(1.0_f32, 0.001_f32)
    # Verify Basis * local_vec maps +Y to wall_norm and +Z to Vector3::DOWN
    (wb * Godot::Vector3::UP).dot(wall_norm).should be_close(1.0_f32, 0.001_f32)
    (wb * Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32)).dot(Godot::Vector3::DOWN).should be_close(1.0_f32, 0.001_f32)

    # 2. Horizontal floor alignment -> zero wall steepness, +Z column along tangential throw direction with directional stretch
    floor_aligned = PotionSplashDecal.build_surface_basis(Godot::Vector3::UP, Godot::Vector3.new(8.0_f32, -4.0_f32, 0.0_f32))
    fb = floor_aligned[:basis]
    floor_aligned[:wall_steepness].should eq(0.0_f32)
    fb.col_y.dot(Godot::Vector3::UP).should be_close(1.0_f32, 0.001_f32)
    fb.col_z.dot(Godot::Vector3::RIGHT).should be_close(1.0_f32, 0.001_f32)
    floor_aligned[:impact_stretch].y.should be > 1.05_f32
    floor_aligned[:impact_stretch].x.should be < 0.98_f32

    # 3. Impact burst & viscosity-scaled drip settling + default 60s life followed by 5s smooth fade-out
    decal = PotionSplashDecal.new
    decal.lifetime.should eq(60.0_f32)
    decal.fade_duration.should eq(5.0_f32)
    decal.total_duration.should eq(65.0_f32)
    decal.viscosity = 0.25_f32
    decal.begin_impact_animation!
    decal.splash_expand.should be < 1.0_f32
    decal.drip_progress.should eq(0.0_f32)

    decal.step_decal!(0.10_f32).should be_false
    decal.splash_expand.should be_close(1.0_f32, 0.001_f32)
    decal.drip_progress.should be > 0.05_f32
    decal.drip_progress.should be < 1.0_f32

    decal.step_decal!(1.20_f32).should be_false
    decal.drip_progress.should eq(1.0_f32)
    decal.fade_alpha.should eq(1.0_f32)
    decal.finished?.should be_false

    # Full opacity all the way to 60.0 seconds of life (1.30s + 58.70s == 60.00s)
    decal.step_decal!(58.70_f32).should be_false
    decal.fade_alpha.should eq(1.0_f32)
    decal.finished?.should be_false

    # Smooth 5-second fade-out from 60.0s to 65.0s
    decal.step_decal!(1.25_f32).should be_false # t = 61.25s (25% into fade)
    a_quarter = decal.fade_alpha
    a_quarter.should be < 0.90_f32
    a_quarter.should be > 0.75_f32

    decal.step_decal!(1.25_f32).should be_false # t = 62.50s (50% into fade)
    decal.fade_alpha.should be_close(0.50_f32, 0.01_f32)

    decal.step_decal!(1.25_f32).should be_false # t = 63.75s (75% into fade)
    decal.fade_alpha.should be < 0.25_f32
    decal.fade_alpha.should be > 0.05_f32

    decal.step_decal!(1.25_f32).should be_true # t = 65.00s (100% faded -> finished!)
    decal.finished?.should be_true
    decal.fade_alpha.should eq(0.0_f32)

    # Custom lifetime & permanent (lifetime == 0) overrides still work cleanly
    permanent = PotionSplashDecal.new
    permanent.lifetime = 0.0_f32
    permanent.step_decal!(120.0_f32).should be_false
    permanent.fade_alpha.should eq(1.0_f32)
    permanent.finished?.should be_false

    # 4. Raw ingredients never shatter; gentle potion drops survive; forceful throws shatter; Boomshine shatters + detonates
    raw_ing = WorldIngredient.new
    raw_ing.ingredient_id = "skullcap"
    raw_ing.flask_potion?.should be_false
    raw_ing.handle_potion_collision_impact!(15.0_f32).should be_false
    raw_ing.shattered?.should be_false

    salve = WorldIngredient.new
    salve.ingredient_id = "basic_salve"
    salve.flask_potion?.should be_true
    salve.handle_potion_collision_impact!(4.2_f32).should be_false
    salve.shattered?.should be_false
    salve.handle_potion_collision_impact!(11.5_f32).should be_true
    salve.shattered?.should be_true
    salve.handle_potion_collision_impact!(11.5_f32).should be_false

    bomb = WorldIngredient.new
    bomb.ingredient_id = "bombshine"
    bomb.flask_potion?.should be_true
    bomb.handle_potion_collision_impact!(9.0_f32).should be_true
    bomb.shattered?.should be_true
    bomb.detonated?.should be_true
  end

  it "keeps PotionOrb shake rig unconditionally stable at low FPS and framerate-independent between 60 FPS and 300 FPS" do
    # 1. Low-FPS stability test (20 FPS, dt = 0.05s): single mouse impulse must settle smoothly without Nyquist sign-flip oscillation!
    orb_low = PotionOrb.new
    orb_low.set_shake_held(true, manage_mouse_capture: false)
    orb_low.feed_shake_mouse_delta(60.0_f32, 0.0_f32)
    orb_low.step_shake_rig!(0.05_f32)
    x_first = orb_low.hand_offset.x
    x_first.should be > 5.0_f32

    15.times do
      orb_low.step_shake_rig!(0.05_f32)
      # Must never violently invert past -5px on zero-input decay (previous Euler bug ping-ponged ±73.6px every frame!)
      orb_low.hand_offset.x.should be > -3.0_f32
    end

    # 2. Framerate-independence test: identical 0.6s 4 Hz mouse shake at 60 FPS vs 300 FPS
    ing_list = IngredientList.load_master
    book = RecipeBook.load_master

    orb_60 = PotionOrb.new
    orb_60.ingredient_list_override = ing_list
    orb_60.recipe_book_override = book
    orb_60.feed_recipe_ingredient_id("greenleaf").should be_true
    orb_60.set_shake_held(true, manage_mouse_capture: false)

    orb_300 = PotionOrb.new
    orb_300.ingredient_list_override = ing_list
    orb_300.recipe_book_override = book
    orb_300.feed_recipe_ingredient_id("greenleaf").should be_true
    orb_300.set_shake_held(true, manage_mouse_capture: false)

    dt_60 = 1.0_f32 / 60.0_f32
    21.times do |i|
      t_mid = (i.to_f32 + 0.5_f32) * dt_60
      dx = Math.cos(t_mid * 25.0_f32).to_f32 * 1450.0_f32 * dt_60
      dy = Math.sin(t_mid * 18.0_f32).to_f32 * 420.0_f32 * dt_60
      orb_60.feed_shake_mouse_delta(dx, dy)
      orb_60.step_shake_rig!(dt_60)
      orb_60.simulate_step!(dt_60)
    end

    dt_300 = 1.0_f32 / 300.0_f32
    105.times do |i|
      t_mid = (i.to_f32 + 0.5_f32) * dt_300
      dx = Math.cos(t_mid * 25.0_f32).to_f32 * 1450.0_f32 * dt_300
      dy = Math.sin(t_mid * 18.0_f32).to_f32 * 420.0_f32 * dt_300
      orb_300.feed_shake_mouse_delta(dx, dy)
      orb_300.step_shake_rig!(dt_300)
      orb_300.simulate_step!(dt_300)
    end

    (orb_60.hand_offset.x - orb_300.hand_offset.x).abs.should be < 2.5_f32
    (orb_60.hand_rotation_rad - orb_300.hand_rotation_rad).abs.should be < 0.03_f32
    orb_60.mix_progress.should be > 0.35_f32
    orb_60.mix_progress.should be < 0.92_f32
    (orb_60.mix_progress - orb_300.mix_progress).abs.should be < 0.06_f32

    # Continue shaking another 0.45s -> both 60 FPS and 300 FPS complete the Basic Salve mix!
    27.times do |k|
      i = 21 + k
      t_mid = (i.to_f32 + 0.5_f32) * dt_60
      dx = Math.cos(t_mid * 25.0_f32).to_f32 * 1450.0_f32 * dt_60
      dy = Math.sin(t_mid * 18.0_f32).to_f32 * 420.0_f32 * dt_60
      orb_60.feed_shake_mouse_delta(dx, dy)
      orb_60.step_shake_rig!(dt_60)
      orb_60.simulate_step!(dt_60)
    end

    135.times do |k|
      i = 105 + k
      t_mid = (i.to_f32 + 0.5_f32) * dt_300
      dx = Math.cos(t_mid * 25.0_f32).to_f32 * 1450.0_f32 * dt_300
      dy = Math.sin(t_mid * 18.0_f32).to_f32 * 420.0_f32 * dt_300
      orb_300.feed_shake_mouse_delta(dx, dy)
      orb_300.step_shake_rig!(dt_300)
      orb_300.simulate_step!(dt_300)
    end

    orb_60.current_substance_id.should eq("basic_salve")
    orb_300.current_substance_id.should eq("basic_salve")

    # 3. Verify 4-frame quick flick (-55, -35) pivots Right Hand past 0.10 rad smoothly
    hands = PlayerHands.new
    vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
    h_orb = hands.equip_orb!(Alchemy::HandSide::Right).not_nil!
    hands.begin_use!(Alchemy::HandSide::Right).should be_true
    hands.feed_use_mouse_delta!(Alchemy::HandSide::Right, -55.0_f32, -35.0_f32, vp)
    4.times do
      h_orb.step_shake_rig!(dt_60)
      hands._process(dt_60.to_f64)
    end
    h_orb.@hold_marker_rot.abs.should be > 0.102_f32
  end

  it "registers DialogLine, Conversation, PotionOrbVoiceBank, and DialogHandler (DialogManager) and arbitrates multi-character anti-oversounding" do
    [
      "DialogLine",
      "Conversation",
      "IngredientDialogEntry",
      "PotionOrbVoiceBank",
      "DialogHandler",
    ].each do |cls|
      Godot::ClassRegistry.find(cls).should_not be_nil
    end
    DialogManager.should eq(DialogHandler)

    handler = DialogHandler.new
    DialogHandler.instance = handler
    begin
      orb_line = DialogLine.build("orb_greet", "Hello there!", speaker: Dialog::Character::PotionOrb, post_delay: 0.10_f32, fallback_duration: 0.40_f32)
      wiz_line = DialogLine.build("wiz_reply", "Quiet, orb.", speaker: Dialog::Character::Wizard, post_delay: 0.10_f32, fallback_duration: 0.40_f32)
      dem_line = DialogLine.build("dem_laugh", "Burn it all!", speaker: Dialog::Character::DemonOrb, post_delay: 0.05_f32, fallback_duration: 0.40_f32)

      # 1. Cross-character anti-oversounding: Wizard speaking blocks PotionOrb and DemonOrb single lines
      handler.play_line(wiz_line, Dialog::Priority::ActionReaction).should be_true
      handler.character_speaking?(Dialog::Character::Wizard).should be_true
      handler.current_subtitle_text.should eq("Quiet, orb.")
      handler.current_subtitle_speaker.should eq(Dialog::Character::Wizard)

      # PotionOrb cannot step over Wizard even with OutcomeReaction!
      orb_scold = DialogLine.build("shitty_wizard", "Shitty wizard.", speaker: Dialog::Character::PotionOrb, fallback_duration: 0.50_f32)
      handler.play_line(orb_scold, Dialog::Priority::OutcomeReaction).should be_false
      handler.active_line.not_nil!.effective_id.should eq("wiz_reply")

      # While Wizard is speaking, Potion Orb audio-visualizer level stays strictly 0.0!
      handler.step_dialog!(0.05_f32)
      handler.orb_voice_level.should eq(0.0_f32)

      # 2. Sequential multi-character Conversation across PotionOrb -> Wizard -> DemonOrb
      conv = Conversation.build("trio_intro", [orb_line, wiz_line, dem_line], interruptible: false)
      handler.play_conversation(conv).should be_true
      handler.in_conversation?.should be_true
      handler.active_line.not_nil!.effective_id.should eq("orb_greet")

      # Conversation blocks all outside barks
      handler.play_line(orb_scold, Dialog::Priority::OutcomeReaction).should be_false

      # While PotionOrb speaks line 0 of conversation, orb_voice_level pulses > 0.0
      5.times { handler.step_dialog!(0.05_f32) }
      handler.orb_voice_level.should be > 0.15_f32

      # Advance past line 0 (remaining 0.15s + 0.10s post_delay) -> transitions to Wizard (line 1)
      8.times { handler.step_dialog!(0.05_f32) }
      handler.conversation_line_index.should eq(1)
      handler.active_line.not_nil!.effective_id.should eq("wiz_reply")
      handler.current_subtitle_speaker.should eq(Dialog::Character::Wizard)

      # Advance past line 1 (0.40s + 0.10s post_delay) -> transitions to DemonOrb (line 2)
      11.times { handler.step_dialog!(0.05_f32) }
      handler.conversation_line_index.should eq(2)
      handler.active_line.not_nil!.effective_id.should eq("dem_laugh")
      handler.current_subtitle_speaker.should eq(Dialog::Character::DemonOrb)

      # Finish line 2 -> Conversation finishes cleanly and orb_voice_level decays back to 0.0
      15.times { handler.step_dialog!(0.05_f32) }
      handler.in_conversation?.should be_false
      handler.speaking?.should be_false
      handler.orb_voice_level.should be < 0.01_f32
    ensure
      DialogHandler.instance = nil
    end
  end

  it "triggers exact Potion Orb voice lines for eating ingredients, opposite-hand pickups, failed brews, thrown impacts, and voice_glow" do
    handler = DialogHandler.new
    DialogHandler.instance = handler
    begin
      ing_list = IngredientList.new.populate_starter_defaults!
      book = RecipeBook.new.populate_starter_defaults!

      # 1. Verify every requested ingredient eat line (`tastes_like_*`)
      expected_eat_lines = {
        "greenleaf"        => "tastes_like_green",
        "honeyfrond"       => "tastes_like_yellow",
        "skullcap"         => "tastes_like_blue",
        "spider"           => "tastes_like_spiders",
        "demonweed"        => "tastes_like_brown",
        "eye_of_beholding" => "tastes_like_grape",
        "imps_tail"        => "tastes_like_ass",
        "greenleaf_paste"  => "tastes_like_paste",
        "honeyfrond_paste" => "tastes_like_paste",
        "skullcap_paste"   => "tastes_like_mint",
        "mandrake"         => "tastes_like_diapers",
        "essence_of_hell"  => "tastes_like_red",
        "essence_of_imp"   => "tastes_like_red",
        "essence_of_gaze"  => "tastes_like_blue",
      }

      expected_eat_lines.each do |ing_id, expected_clip_id|
        handler.stop_all!
        handler.reset_spoken_history!
        orb = PotionOrb.new
        orb.ingredient_list_override = ing_list
        orb.recipe_book_override = book
        spec = ing_list.find_spec(ing_id) || Alchemy::IngredientSpec.new(
          id: ing_id,
          display_name: ing_id.capitalize,
          color: Godot::Color.new(0.55_f32, 0.36_f32, 0.20_f32, 1.0_f32)
        )
        orb.feed_recipe_ingredient(spec)
        orb.last_dialog_line_id.should eq(expected_clip_id)
        handler.last_played_line_id.should eq(expected_clip_id)
        handler.current_subtitle_text.should_not be_empty

        # Stepping dialog + orb updates `current_voice_glow` > 0.0
        handler.step_dialog!(0.04_f32)
        orb.simulate_step!(0.04_f32)
        orb.current_voice_glow.should be > 0.10_f32
      end

      # 2. Opposite-hand pickup lines (`ooo_greenleaf`, `ooo_honeyfrond`, `ugh_skullcap`) + Wizard raw ingredient pickup barks
      handler.stop_all!
      handler.reset_spoken_history!
      hands_no_orb = PlayerHands.new
      hands_no_orb.equip_ingredient!(Alchemy::HandSide::Left, ing_list.find_spec("greenleaf").not_nil!).should be_true
      # Without Orb in opposite hand, PotionOrb stays quiet while Wizard remarks on the raw Greenleaf!
      handler.character_speaking?(Dialog::Character::PotionOrb).should be_false
      handler.character_speaking?(Dialog::Character::Wizard).should be_true
      ["wizard_greenleaf1", "wizard_greenleaf2", "wizard_greenleaf3"].includes?(handler.last_played_line_id).should be_true

      expected_pickup_lines = {
        "greenleaf"        => "ooo_greenleaf",
        "honeyfrond"       => "ooo_honeyfrond",
        "skullcap"         => "ugh_skullcap",
        "eye_of_beholding" => "ooo_eye_of_beholder",
        "imps_tail"        => "ooo_imps_tail",
        "mandrake"         => "mandrake_crying",
      }
      expected_pickup_lines.each do |ing_id, expected_clip_id|
        handler.stop_all!
        hands = PlayerHands.new
        hands.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
        hands.equip_ingredient!(Alchemy::HandSide::Left, ing_list.find_spec(ing_id).not_nil!).should be_true
        handler.last_played_line_id.should eq(expected_clip_id)
      end

      # Ambient pickup bark does NOT interrupt an already-playing eat line
      handler.stop_all!
      handler.reset_spoken_history!
      hands_busy = PlayerHands.new
      busy_orb = hands_busy.equip_orb!(Alchemy::HandSide::Right).not_nil!
      busy_orb.ingredient_list_override = ing_list
      busy_orb.feed_recipe_ingredient(ing_list.find_spec("spider").not_nil!)
      handler.last_played_line_id.should eq("tastes_like_spiders")
      hands_busy.equip_ingredient!(Alchemy::HandSide::Left, ing_list.find_spec("skullcap").not_nil!).should be_true
      handler.active_line.not_nil!.effective_id.should eq("tastes_like_spiders")
      # Because `ugh_skullcap` was blocked by active speech on its first attempt, its first usage was NOT consumed!
      handler.has_said_line?("ugh_skullcap").should be_false

      # 3. Brew turning `failed_brew` immediately preempts `tastes_like_*` with a failed-brew scold!
      handler.stop_all!
      handler.reset_spoken_history!
      failed_ids = Dialog::FAILED_BREW_LINE_IDS.to_a
      fail_orb = PotionOrb.new
      fail_orb.ingredient_list_override = ing_list
      fail_orb.recipe_book_override = book
      fail_orb.feed_recipe_ingredient(ing_list.find_spec("greenleaf").not_nil!)
      fail_orb.feed_recipe_ingredient(ing_list.find_spec("spider").not_nil!) # greenleaf + spider -> failed_brew
      handler.last_played_line_id.should eq("tastes_like_spiders")

      shake_until_mixed!(fail_orb)
      fail_orb.current_substance_id.should eq("failed_brew")
      failed_ids.includes?(fail_orb.last_dialog_line_id).should be_true
      handler.last_played_line_id.should eq(fail_orb.last_dialog_line_id)

      # Single-ingredient failed brew (`greenleaf_paste` alone -> `failed_brew`) never says "mix those two things"
      # and alternates between Potion Orb scolds and Wizard failure laments!
      all_failed_ids = Dialog::FAILED_BREW_LINE_IDS.to_a + Dialog::WIZARD_FAILURE_LINE_IDS.to_a
      seen_orb_fail = false
      seen_wiz_fail = false
      20.times do
        handler.stop_all!
        single_fail = PotionOrb.new
        single_fail.ingredient_list_override = ing_list
        single_fail.recipe_book_override = book
        single_fail.feed_recipe_ingredient(ing_list.find_spec("greenleaf_paste").not_nil!)
        shake_until_mixed!(single_fail)
        single_fail.current_substance_id.should eq("failed_brew")
        single_fail.last_dialog_line_id.should_not eq("why_would_you_mix_those_two_things")
        all_failed_ids.includes?(single_fail.last_dialog_line_id).should be_true
        seen_orb_fail = true if Dialog::FAILED_BREW_LINE_IDS.includes?(single_fail.last_dialog_line_id)
        seen_wiz_fail = true if Dialog::WIZARD_FAILURE_LINE_IDS.includes?(single_fail.last_dialog_line_id)
      end
      seen_orb_fail.should be_true
      seen_wiz_fail.should be_true

      # 3b. Wizard specific paste & potion brew lines + `success1..7` boasts play on brews, `vomit` plays on spit-up without cutting off Wizard,
      #     non-interruptible `wizard_wow` / `wizard_explosion1..4` play on Orb explosion, and `oh_god_please_dont_throw_me` plays on PotionOrb throw windup!
      handler.stop_all!
      handler.reset_spoken_history!
      paste_orb = PotionOrb.new
      paste_orb.ingredient_list_override = ing_list
      paste_orb.recipe_book_override = book
      paste_orb.feed_recipe_ingredient(ing_list.find_spec("greenleaf").not_nil!)
      paste_orb.feed_recipe_ingredient(ing_list.find_spec("greenleaf").not_nil!)
      handler.stop_all!
      shake_until_mixed!(paste_orb)
      paste_orb.current_substance_id.should eq("greenleaf_paste")
      ["wizard_greenleaf_paste1", "wizard_greenleaf_paste2", "wizard_greenleaf_paste3"].includes?(handler.active_line.not_nil!.effective_id).should be_true

      # Spitting up unmixed/paste contents plays `vomit` ("Blegh!") concurrently on PotionOrb's own channel!
      paste_orb.extract_or_dump_contents!.should eq("greenleaf_paste")
      handler.active_line_for(Dialog::Character::PotionOrb).not_nil!.effective_id.should eq("vomit")

      # First `basic_salve` brew plays specific `"wizard_basic_salve1"` ("Ah, yes, Basic Salve."),
      # and repeat brews alternate between generic `WIZARD_SUCCESS_LINE_IDS` boasts and `"wizard_basic_salve1"`!
      handler.reset_spoken_history!
      wiz_brew_seen = [] of String
      8.times do |brew_i|
        handler.stop_all!
        succ_orb = PotionOrb.new
        succ_orb.ingredient_list_override = ing_list
        succ_orb.recipe_book_override = book
        succ_orb.feed_recipe_ingredient(ing_list.find_spec("greenleaf").not_nil!)
        shake_until_mixed!(succ_orb)
        succ_orb.current_substance_id.should eq("basic_salve")
        wiz_line = handler.active_line.not_nil!
        wiz_line.speaker.should eq(Dialog::Character::Wizard)
        if brew_i == 0
          wiz_line.effective_id.should eq("wizard_basic_salve1")
        elsif brew_i.odd?
          Dialog::WIZARD_SUCCESS_LINE_IDS.includes?(wiz_line.effective_id).should be_true
        else
          wiz_line.effective_id.should eq("wizard_basic_salve1")
        end
        wiz_brew_seen << wiz_line.effective_id

        # Pressing Tab immediately while Wizard is still boasting plays `vomit` ("Blegh!") on PotionOrb's own channel
        # WITHOUT cutting off the Wizard, shows BOTH subtitles stacked, cannot be interrupted by eat/pickup barks,
        # and continues playing cleanly even after a shorter Wizard line finishes!
        succ_orb.extract_or_dump_contents!.should eq("basic_salve")
        handler.active_line.not_nil!.effective_id.should eq(wiz_line.effective_id)
        handler.character_speaking?(Dialog::Character::Wizard).should be_true
        handler.character_speaking?(Dialog::Character::PotionOrb).should be_true
        handler.active_line_for(Dialog::Character::PotionOrb).not_nil!.effective_id.should eq("vomit")
        handler.visible_subtitle_speakers.should eq([Dialog::Character::Wizard, Dialog::Character::PotionOrb])
        handler.subtitle_text_for(Dialog::Character::Wizard).should eq(wiz_line.caption)
        handler.subtitle_text_for(Dialog::Character::PotionOrb).should eq("Blegh!")
        handler.step_dialog!(0.05_f32)
        handler.orb_voice_level.should be > 0.05_f32

        # Non-interruptible protection: feeding or picking up an ingredient mid-vomit CANNOT cut off "Blegh!"
        Dialog::PotionOrbVoices.trigger_opposite_hand_pickup!("greenleaf", handler: handler).should be_nil
        Dialog::PotionOrbVoices.trigger_eat_ingredient!("greenleaf", handler: handler).should be_nil
        handler.active_line_for(Dialog::Character::PotionOrb).not_nil!.effective_id.should eq("vomit")
      end
      # Direct `WizardVoiceBank#next_success_line` still cycles all 8 generic success lines without repeats
      fresh_wbank = WizardVoiceBank.new.populate_defaults!
      (0...8).map { fresh_wbank.next_success_line.not_nil!.effective_id }.sort.should eq(Dialog::WIZARD_SUCCESS_LINE_IDS.to_a.sort)

      # Verify full Non-Interruptible list + Wizard finishing a short line NEVER cuts off an ongoing PotionOrb `vomit`,
      # and PotionOrb saying `oof`/`ouch`/`owwie` plays concurrently while Wizard & DemonOrb are talking!
      Dialog::DEFAULT_NON_INTERRUPTIBLE_LINE_IDS.should eq([
        "vomit",
        "oof",
        "ouch",
        "owwie",
        "oh_god_please_dont_throw_me",
        "congrats",
        "wizard_wow",
        "wizard_explosion1",
        "wizard_explosion2",
        "wizard_explosion3",
        "wizard_explosion4",
        "wizard_killing_spider1",
        "wizard_killing_spider2",
        "wizard_killing_spider3",
        "demon_seed",
        "imps_tail",
        "eye_of_beholding",
      ])
      Dialog::DEFAULT_NON_INTERRUPTIBLE_LINE_IDS.each do |nid|
        handler.line_id_non_interruptible?(nid).should be_true
      end

      handler.stop_all!
      short_wiz = DialogLine.build("wiz_short_boast", "Ha!", speaker: Dialog::Character::Wizard, post_delay: 0.0_f32, fallback_duration: 0.35_f32)
      handler.play_line(short_wiz, Dialog::Priority::OutcomeReaction).should be_true
      Dialog::PotionOrbVoices.trigger_vomit!(handler: handler).should_not be_nil
      handler.visible_subtitle_speakers.should eq([Dialog::Character::Wizard, Dialog::Character::PotionOrb])
      # Step 0.50s: Wizard's 0.35s line finishes, while PotionOrb's 1.49s `vomit` MUST STILL BE PLAYING!
      10.times { handler.step_dialog!(0.05_f32) }
      handler.character_speaking?(Dialog::Character::Wizard).should be_false
      handler.character_speaking?(Dialog::Character::PotionOrb).should be_true
      handler.active_line_for(Dialog::Character::PotionOrb).not_nil!.effective_id.should eq("vomit")

      # Multi-character concurrent reaction: Wizard AND DemonOrb talking while thrown PotionOrb says "Ouch!"
      handler.stop_all!
      20.times { handler.step_dialog!(0.05_f32) }
      long_wiz = DialogLine.build("wiz_monologue", "Observe my arcane mastery!", speaker: Dialog::Character::Wizard, fallback_duration: 3.0_f32)
      handler.play_line(long_wiz, Dialog::Priority::OutcomeReaction).should be_true
      Dialog::DemonOrbVoices.trigger_reward_granted!("demonseed", handler: handler).should_not be_nil
      ouch_orb = WorldPotionOrb.new
      ouch_orb.seed_launch_velocity!(Godot::Vector3.new(0.0_f32, 1.5_f32, -7.0_f32))
      ouch_orb.handle_collision_impact!(3.8_f32)
      Dialog::IMPACT_LINE_IDS.includes?(ouch_orb.last_dialog_line_id).should be_true

      handler.character_speaking?(Dialog::Character::Wizard).should be_true
      handler.character_speaking?(Dialog::Character::DemonOrb).should be_true
      handler.character_speaking?(Dialog::Character::PotionOrb).should be_true
      handler.visible_subtitle_speakers.should eq([
        Dialog::Character::Wizard,
        Dialog::Character::DemonOrb,
        Dialog::Character::PotionOrb,
      ])

      # Double-Demonweed explosion in hand triggers non-interruptible `wizard_wow` / `wizard_explosion1..4`
      handler.stop_all!
      20.times { handler.step_dialog!(0.05_f32) }
      boom_orb = PotionOrb.new
      boom_orb.ingredient_list_override = ing_list
      boom_orb.recipe_book_override = book
      boom_orb.feed_recipe_ingredient(ing_list.find_spec("demonweed").not_nil!)
      boom_orb.feed_recipe_ingredient(ing_list.find_spec("demonweed").not_nil!)
      shake_until_mixed!(boom_orb)
      Dialog::WIZARD_EXPLOSION_LINE_IDS.includes?(handler.active_line.not_nil!.effective_id).should be_true

      # Holding throw charge below 100% does NOT trigger `oh_god_please_dont_throw_me`; reaching 100% (1.0 ratio) triggers it reliably every time!
      handler.stop_all!
      handler.reset_spoken_history!
      throw_hands = PlayerHands.new
      throw_hands.equip_orb!(Alchemy::HandSide::Left).should_not be_nil
      throw_hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_true
      partial_ratio = throw_hands.advance_throw_charge!(Alchemy::HandSide::Left, 0.50_f32)
      partial_ratio.should be > 0.30_f32
      partial_ratio.should be < 0.99_f32
      handler.speaking?.should be_false

      full_ratio = throw_hands.advance_throw_charge!(Alchemy::HandSide::Left, 0.65_f32)
      full_ratio.should eq(1.0_f32)
      handler.active_line.not_nil!.effective_id.should eq("oh_god_please_dont_throw_me")

      # Re-charging to 100% a second time reliably plays `oh_god_please_dont_throw_me` again (no repeat-cooldown skip)
      throw_hands.cancel_throw_charge!(Alchemy::HandSide::Left)
      handler.stop_all!
      throw_hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_true
      throw_hands.advance_throw_charge!(Alchemy::HandSide::Left, 1.15_f32).should eq(1.0_f32)
      handler.active_line.not_nil!.effective_id.should eq("oh_god_please_dont_throw_me")

      # Wall impact immediately preempts `oh_god_please_dont_throw_me` with `oof` / `owwie` / `ouch`!
      preempt_orb = WorldPotionOrb.new
      preempt_orb.ingredient_list_override = ing_list
      preempt_orb.recipe_book_override = book
      preempt_orb.seed_launch_velocity!(Godot::Vector3.new(0.0_f32, 1.5_f32, -8.0_f32))
      preempt_orb.handle_collision_impact!(4.0_f32)
      Dialog::IMPACT_LINE_IDS.includes?(handler.active_line.not_nil!.effective_id).should be_true

      # 4. Thrown `WorldPotionOrb` surface hits play `oof` / `owwie` / `ouch` spatially with bounce cooldown
      handler.stop_all!
      20.times { handler.step_dialog!(0.05_f32) }
      w_orb = WorldPotionOrb.new
      w_orb.ingredient_list_override = ing_list
      w_orb.recipe_book_override = book
      # Resting unthrown orb hit gently does NOT grunt
      w_orb.handle_collision_impact!(2.5_f32)
      handler.speaking?.should be_false

      # Thrown orb hitting floor triggers `oof` / `owwie` / `ouch` spatially from `w_orb`!
      w_orb.seed_launch_velocity!(Godot::Vector3.new(0.0_f32, 1.5_f32, -6.0_f32))
      w_orb.was_thrown?.should be_true
      w_orb.handle_collision_impact!(3.2_f32)
      Dialog::IMPACT_LINE_IDS.includes?(w_orb.last_dialog_line_id).should be_true
      handler.active_is_spatial_3d?.should be_true

      first_hit_total = handler.total_lines_played
      # Immediate micro-bounce 0.05s later is suppressed by IMPACT_BARK_COOLDOWN & active impact bark
      handler.step_dialog!(0.05_f32)
      w_orb.simulate_world_step!(0.05_f32)
      w_orb.current_voice_glow.should be > 0.10_f32
      w_orb.handle_collision_impact!(2.2_f32)
      handler.total_lines_played.should eq(first_hit_total)

      # After the first `oof` finishes (~0.8s), the next bounce plays another impact line!
      20.times { handler.step_dialog!(0.05_f32) }
      w_orb.handle_collision_impact!(2.4_f32)
      handler.total_lines_played.should eq(first_hit_total + 1)
      Dialog::IMPACT_LINE_IDS.includes?(handler.last_played_line_id).should be_true
    ensure
      DialogHandler.instance = nil
    end
  end

  it "prevents overusing automatic lines (ooo_*, ugh_*, tastes_like_*) by playing on first usage and only periodically thereafter" do
    handler = DialogHandler.new
    DialogHandler.instance = handler
    begin
      ing_list = IngredientList.new.populate_starter_defaults!
      greenleaf = ing_list.find_spec("greenleaf").not_nil!
      honeyfrond = ing_list.find_spec("honeyfrond").not_nil!

      # 1. First pickup of Greenleaf with Orb in opposite hand ALWAYS plays `ooo_greenleaf` immediately
      hands = PlayerHands.new
      hands.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
      hands.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
      handler.last_played_line_id.should eq("ooo_greenleaf")
      handler.line_play_count("ooo_greenleaf").should eq(1)
      handler.stop_all!

      # 2. Repeated Greenleaf pickups right afterward suppress `ooo_greenleaf` on PotionOrb,
      #    let the Wizard play each of his 3 unheard `greenleaf1..3` lines once, and then throttle BOTH to silence!
      5.times do |rep_i|
        h_rep = PlayerHands.new
        h_rep.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
        h_rep.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
        handler.character_speaking?(Dialog::Character::PotionOrb).should be_false
        if rep_i < 3
          handler.character_speaking?(Dialog::Character::Wizard).should be_true
          handler.stop_all!
        else
          handler.speaking?.should be_false
        end
      end
      handler.line_play_count("ooo_greenleaf").should eq(1)
      handler.line_skipped_count("ooo_greenleaf").should eq(5)

      # Meanwhile, a DIFFERENT unheard ingredient (`ooo_honeyfrond`) still plays immediately on its FIRST usage!
      h_other = PlayerHands.new
      h_other.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
      h_other.equip_ingredient!(Alchemy::HandSide::Left, honeyfrond).should be_true
      handler.last_played_line_id.should eq("ooo_honeyfrond")
      handler.line_play_count("ooo_honeyfrond").should eq(1)
      handler.stop_all!

      # 3. Once `ambient_repeat_cooldown_sec` (75s) has elapsed AND enough pickups were skipped (>= 2),
      #    `ooo_greenleaf` plays periodically once more, then resets its cooldown & skip counter!
      handler.advance_dialog_clock!(80.0_f32)
      h_ready = PlayerHands.new
      h_ready.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
      h_ready.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
      handler.speaking?.should be_true
      handler.last_played_line_id.should eq("ooo_greenleaf")
      handler.line_play_count("ooo_greenleaf").should eq(2)
      handler.line_skipped_count("ooo_greenleaf").should eq(0)
      handler.stop_all!

      # 4. If cooldown elapses (80s, < 2x cooldown 150s) with 0 skipped triggers yet, PotionOrb skips 2 pickups before repeating on the 3rd
      handler.advance_dialog_clock!(80.0_f32)
      2.times do
        h_skip = PlayerHands.new
        h_skip.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
        h_skip.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
        handler.character_speaking?(Dialog::Character::PotionOrb).should be_false
        handler.stop_all!
      end
      handler.line_play_count("ooo_greenleaf").should eq(2)
      handler.line_skipped_count("ooo_greenleaf").should eq(2)

      h_third = PlayerHands.new
      h_third.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
      h_third.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
      handler.speaking?.should be_true
      handler.line_play_count("ooo_greenleaf").should eq(3)
      handler.stop_all!

      # 5. Same periodic protection applies to `tastes_like_*` when grinding multiple of the same herb
      orb = PotionOrb.new
      orb.ingredient_list_override = ing_list
      orb.feed_recipe_ingredient(greenleaf)
      handler.line_play_count("tastes_like_green").should eq(1)
      handler.stop_all!

      # Feeding a 2nd and 3rd Greenleaf right away does NOT spam "Tastes like... green."
      orb.feed_recipe_ingredient(greenleaf)
      handler.speaking?.should be_false
      orb.feed_recipe_ingredient(greenleaf)
      handler.speaking?.should be_false
      handler.line_play_count("tastes_like_green").should eq(1)
      handler.line_skipped_count("tastes_like_green").should eq(2)

      # After `reaction_repeat_cooldown_sec` (40s) + 2 skips, the periodic taste comment plays again
      handler.advance_dialog_clock!(45.0_f32)
      orb.feed_recipe_ingredient(greenleaf)
      handler.speaking?.should be_true
      handler.line_play_count("tastes_like_green").should eq(2)
    ensure
      DialogHandler.instance = nil
    end
  end

  it "registers PotionOrbBeam and PotionOrbHome, catches fast-thrown segments, pulls to home, and hovers 25% of orb height" do
    Godot::ClassRegistry.find("PotionOrbBeam").should_not be_nil
    Godot::ClassRegistry.find("PotionOrbHome").should_not be_nil

    beam_aabb = Godot::AABB.new(
      Godot::Vector3.new(-0.375_f32, 0.80_f32, -0.35_f32),
      Godot::Vector3.new(0.75_f32, 8.50_f32, 0.70_f32)
    )

    # 1. Fast throw tunneling across beam in a single tick is caught by segment-vs-AABB sweep
    Alchemy.segment_intersects_expanded_aabb?(
      Godot::Vector3.new(-1.5_f32, 2.4_f32, 0.0_f32),
      Godot::Vector3.new(1.5_f32, 2.2_f32, 0.0_f32),
      beam_aabb,
      WorldPotionOrb::ORB_RADIUS * 0.65_f32
    ).should be_true

    # Throw missing wide to the side is NOT captured
    Alchemy.segment_intersects_expanded_aabb?(
      Godot::Vector3.new(-1.5_f32, 2.4_f32, 1.8_f32),
      Godot::Vector3.new(1.5_f32, 2.2_f32, 1.8_f32),
      beam_aabb,
      WorldPotionOrb::ORB_RADIUS * 0.65_f32
    ).should be_false

    # 2. PotionOrbHome offsets node target by -ORB_RADIUS so visual globe center sits at hover_center_world
    home = PotionOrbHome.new
    home.headless_center = Godot::Vector3.new(-0.02_f32, 1.273_f32, 0.01_f32)
    base_node = home.orb_base_node_position
    (base_node.y - (1.273_f32 - WorldPotionOrb::ORB_RADIUS)).abs.should be < 0.0001_f32

    orb = WorldPotionOrb.new
    orb.seed_launch_velocity!(Godot::Vector3.new(11.0_f32, -2.5_f32, -7.0_f32))
    orb.was_thrown?.should be_true

    beam = PotionOrbBeam.new
    beam.bind_home!(home)
    beam.capture_orb!(orb).should be_true
    orb.captured_by_beam?.should be_true
    orb.was_thrown?.should be_false

    # 3. Simulate tractor pull from high entry point `(0.30, 3.80, -0.25)` into `PotionOrbHome`
    dt = 1.0_f32 / 60.0_f32
    pos = Godot::Vector3.new(0.30_f32, 3.80_f32, -0.25_f32)
    vel = Godot::Vector3.new(11.0_f32, -2.5_f32, -7.0_f32)
    phase = 0.0_f32
    omega_bob = 2.0_f32 * Math::PI.to_f32 * home.bob_frequency_hz

    120.times do
      phase = (phase + omega_bob * dt) % (2.0_f32 * Math::PI.to_f32)
      vel, _target = Alchemy.compute_orb_beam_servo_velocity(
        cur_pos: pos,
        cur_vel: vel,
        base_node_pos: base_node,
        hover_phase_rad: phase,
        dt: dt,
        bob_height_ratio: home.bob_height_ratio,
        bob_frequency_hz: home.bob_frequency_hz
      )
      pos = pos + vel * dt
    end

    # Horizontal position has converged strictly onto `home` X/Z
    (pos.x - base_node.x).abs.should be < 0.002_f32
    (pos.z - base_node.z).abs.should be < 0.002_f32

    # 4. Measure steady-state hover min/max over 2 full cycles -> peak-to-trough == 25% of orb height (`0.095m`)!
    min_center_y = Float32::MAX
    max_center_y = -Float32::MAX
    240.times do
      phase = (phase + omega_bob * dt) % (2.0_f32 * Math::PI.to_f32)
      vel, _target = Alchemy.compute_orb_beam_servo_velocity(
        cur_pos: pos,
        cur_vel: vel,
        base_node_pos: base_node,
        hover_phase_rad: phase,
        dt: dt,
        bob_height_ratio: home.bob_height_ratio,
        bob_frequency_hz: home.bob_frequency_hz
      )
      pos = pos + vel * dt
      visual_center_y = pos.y + WorldPotionOrb::ORB_RADIUS
      min_center_y = Math.min(min_center_y, visual_center_y)
      max_center_y = Math.max(max_center_y, visual_center_y)
    end

    orb_height = WorldPotionOrb::ORB_RADIUS * 2.0_f32 # 0.38m
    expected_span = orb_height * 0.25_f32             # 0.095m
    actual_span = max_center_y - min_center_y
    mid_y = (min_center_y + max_center_y) * 0.5_f32
    (actual_span - expected_span).abs.should be < 0.004_f32
    (mid_y - home.hover_center_world.y).abs.should be < 0.003_f32
  end

  it "discovers res://music tracks, loops the playlist seamlessly, fades in on startup, and naturally ducks volume when voices speak" do
    # 1. Verify res://music discovery finds all 4 Vindsvept .ogg tracks sorted & deduplicated without .import suffixes
    tracks = Audio.discover_music_tracks("res://music")
    tracks.size.should eq(4)
    tracks.all? { |t| t.starts_with?("res://music/") && t.ends_with?(".ogg") }.should be_true
    tracks[0].should contain("49 Illuminate.ogg")
    tracks[1].should contain("54 Moonless Night.ogg")
    tracks[2].should contain("55 Wildfire, part one.ogg")
    tracks[3].should contain("56 Wildfire, part two.ogg")

    Audio.normalize_music_filename("Track.ogg.import").should eq("Track.ogg")
    Audio.normalize_music_filename("Track.mp3.remap").should eq("Track.mp3")
    Audio.normalize_music_filename("Track.gd.uid").should be_nil

    # 2. Verify natural startup fade-in and continuous looped playlist wrap-around (0 -> 1 -> 2 -> 3 -> 0)
    dh = DialogHandler.new
    mgr = MusicManager.new
    mgr.dialog_handler_override = dh
    mgr.synthetic_track_duration = 2.0_f32
    mgr.reload_playlist!("res://music").size.should eq(4)
    mgr.start_playlist!(0).should be_true
    mgr.playing_playlist?.should be_true
    mgr.current_track_index.should eq(0)

    initial_db = mgr.effective_volume_db
    initial_db.should be < (mgr.base_volume_db - 20.0_f32)

    dt = 1.0_f32 / 60.0_f32
    # Step 0.8s (halfway through 1.6s startup fade while still in track 0)
    48.times { mgr.step_music!(dt) }
    mid_fade_db = mgr.effective_volume_db
    mid_fade_db.should be > initial_db
    mid_fade_db.should be < mgr.base_volume_db

    # Step to 1.8s (startup fade complete -> settles at base_volume_db = -6.0 dB, still in track 0)
    60.times { mgr.step_music!(dt) }
    mgr.current_track_index.should eq(0)
    (mgr.effective_volume_db - mgr.base_volume_db).abs.should be < 0.05_f32

    # Finish track 0 (at 2.0s) -> advances to track 1 (at 0.3s into track 1)
    30.times { mgr.step_music!(dt) }
    mgr.current_track_index.should eq(1)

    # Advance through tracks 1 -> 2 -> 3 -> wraps around to 0 (`loop_count == 1`)
    120.times { mgr.step_music!(dt) }
    mgr.current_track_index.should eq(2)
    120.times { mgr.step_music!(dt) }
    mgr.current_track_index.should eq(3)
    mgr.loop_count.should eq(0)
    120.times { mgr.step_music!(dt) }
    mgr.current_track_index.should eq(0)
    mgr.loop_count.should eq(1)

    # 3. Verify natural voice ducking across single lines & multi-character conversations (PotionOrb -> Wizard -> DemonOrb)
    unducked_db = mgr.effective_volume_db
    orb_line = DialogLine.build("orb_test", "", "Hello wizard!", Dialog::Character::PotionOrb, fallback_duration: 1.0_f32, post_delay: 0.25_f32)
    wiz_line = DialogLine.build("wiz_test", "", "Quiet, orb.", Dialog::Character::Wizard, fallback_duration: 1.0_f32)
    conv = Conversation.build("duck_conv", [orb_line, wiz_line])

    dh.play_conversation(conv).should be_true

    # Fast smooth attack: after 0.25s of speech, music has ducked smoothly by > 9 dB without an instant 1-frame snap
    mgr.step_music!(dt)
    first_frame_drop = unducked_db - mgr.effective_volume_db
    first_frame_drop.should be > 0.5_f32
    first_frame_drop.should be < 5.0_f32

    15.times do
      dh.step_dialog!(dt)
      mgr.step_music!(dt)
    end
    ducked_db = mgr.effective_volume_db
    (unducked_db - ducked_db).should be > 9.0_f32

    # Step across the 0.25s inter-line post_delay between PotionOrb and Wizard: music stays smoothly ducked (no pumping!)
    55.times do
      dh.step_dialog!(dt)
      mgr.step_music!(dt)
    end
    dh.speaking?.should be_true
    (unducked_db - mgr.effective_volume_db).should be > 9.5_f32

    # Finish Wizard's line so conversation ends completely
    80.times do
      dh.step_dialog!(dt)
      mgr.step_music!(dt)
    end
    dh.speaking?.should be_false

    # Immediately after speech ends, hold keeps music ducked briefly before swelling back
    (unducked_db - mgr.effective_volume_db).should be > 7.5_f32

    # After ~3.0s of silence, music swells smoothly all the way back to full base_volume_db
    180.times { mgr.step_music!(dt) }
    mgr.duck_amount.should eq(0.0_f32)
    (mgr.effective_volume_db - unducked_db).abs.should be < 0.05_f32
  end

  it "registers the 4 plants in PlantList, grows over 2 minutes through vine0->vine1->vine2, regrows Greenleaf x4 & Honeyfrond x2, destroys Mandrake & Demonweed on pick, and blocks feeding seeds to PotionOrb" do
    plist = PlantList.new.populate_starter_defaults!
    ing_list = IngredientList.new.populate_starter_defaults!

    plist.plants.map(&.normalized_id).should eq([
      "greenleaf_plant",
      "honeyfrond_plant",
      "mandrake_plant",
      "demonweed_plant",
    ])

    gl = plist.find_by_seed_id("greenleaf_seed").not_nil!
    gl.yield_count.should eq(4_i64)
    gl.normalized_yield_id.should eq("greenleaf")
    gl.grow_duration_sec.should eq(120.0_f32)
    gl.regrows_after_harvest.should be_true

    hf = plist.find_by_seed_id("honeyfrond_seed").not_nil!
    hf.yield_count.should eq(2_i64)
    hf.normalized_yield_id.should eq("honeyfrond")
    hf.grow_duration_sec.should eq(120.0_f32)
    hf.regrows_after_harvest.should be_true

    md = plist.find_by_seed_id("babydrake").not_nil!
    md.yield_count.should eq(1_i64)
    md.normalized_yield_id.should eq("mandrake")
    md.grow_duration_sec.should eq(120.0_f32)
    md.regrows_after_harvest.should be_false

    dw = plist.find_by_seed_id("demonseed").not_nil!
    dw.yield_count.should eq(1_i64)
    dw.normalized_yield_id.should eq("demonweed")
    dw.grow_duration_sec.should eq(120.0_f32)
    dw.regrows_after_harvest.should be_false

    # Verify tangent yield layouts alternate left/right along the central vine
    layout_4 = Alchemy.compute_tangent_yield_layout(4, 0.72_f32)
    layout_4.size.should eq(4)
    (layout_4[0].offset.x < 0.0_f32).should be_true
    (layout_4[1].offset.x > 0.0_f32).should be_true
    (layout_4[2].offset.x < 0.0_f32).should be_true
    (layout_4[3].offset.x > 0.0_f32).should be_true

    layout_2 = Alchemy.compute_tangent_yield_layout(2, 0.72_f32)
    layout_2.size.should eq(2)
    (layout_2[0].offset.x < 0.0_f32).should be_true
    (layout_2[1].offset.x > 0.0_f32).should be_true

    # 1. Greenleaf Plant: 2-minute growth (vine0 -> vine1 -> vine2) -> yields x4 greenleaf -> resets & regrows!
    pot = PlantPot.new
    pot.plant_list_override = plist
    pot.ingredient_list_override = ing_list
    pot.empty?.should be_true

    pot.plant_seed!("greenleaf_seed").should be_true
    pot.empty?.should be_false
    # Cannot overwrite an already-planted pot with another seed
    pot.plant_seed!("demonseed").should be_false

    pot.step_growth!(20.0_f32) # 20s / 120s = 16.7% -> vine0
    pot.current_vine_stage.should eq(0)
    pot.mature?.should be_false
    pot.harvest_next_available!.should be_nil

    pot.step_growth!(40.0_f32) # 60s / 120s = 50% -> vine1
    pot.current_vine_stage.should eq(1)
    pot.mature?.should be_false

    pot.step_growth!(40.0_f32) # 100s / 120s = 83.3% -> vine2
    pot.current_vine_stage.should eq(2)
    pot.mature?.should be_false

    pot.step_growth!(20.0_f32) # 120s / 120s = 100% -> mature!
    pot.mature?.should be_true
    pot.remaining_yield_count.should eq(4)

    3.times do |i|
      picked = pot.harvest_next_available!.not_nil!
      picked.id.should eq("greenleaf")
      pot.mature?.should be_true
      pot.remaining_yield_count.should eq(3 - i)
    end
    # Picking the 4th (last) Greenleaf resets to Stage 0 and regrows over 2 minutes!
    fourth = pot.harvest_next_available!.not_nil!
    fourth.id.should eq("greenleaf")
    pot.empty?.should be_false
    pot.mature?.should be_false
    pot.growth_progress.should eq(0.0_f32)
    pot.regrow_cycles.should eq(1)

    pot.step_growth!(120.0_f32)
    pot.mature?.should be_true
    pot.remaining_yield_count.should eq(4)

    # 2. Honeyfrond Plant: yields x2 honeyfrond and regrows after 2nd pick
    hf_pot = PlantPot.new
    hf_pot.plant_list_override = plist
    hf_pot.ingredient_list_override = ing_list
    hf_pot.plant_seed!("honeyfrond_seed").should be_true
    hf_pot.step_growth!(120.0_f32)
    hf_pot.remaining_yield_count.should eq(2)
    hf_pot.harvest_next_available!.not_nil!.id.should eq("honeyfrond")
    hf_pot.remaining_yield_count.should eq(1)
    hf_pot.harvest_next_available!.not_nil!.id.should eq("honeyfrond")
    hf_pot.empty?.should be_false
    hf_pot.mature?.should be_false
    hf_pot.regrow_cycles.should eq(1)

    # 3. Mandrake (`babydrake`) & Demonweed (`demonseed`): yield x1 and destroy the plant on harvest!
    md_pot = PlantPot.new
    md_pot.plant_list_override = plist
    md_pot.ingredient_list_override = ing_list
    md_pot.plant_seed!("babydrake").should be_true
    md_pot.step_growth!(120.0_f32)
    md_pot.remaining_yield_count.should eq(1)
    md_pot.harvest_next_available!.not_nil!.id.should eq("mandrake")
    md_pot.empty?.should be_true
    md_pot.planted?.should be_false

    dw_pot = PlantPot.new
    dw_pot.plant_list_override = plist
    dw_pot.ingredient_list_override = ing_list
    dw_pot.plant_seed!("demonseed").should be_true
    dw_pot.step_growth!(120.0_f32)
    dw_pot.remaining_yield_count.should eq(1)
    dw_pot.harvest_next_available!.not_nil!.id.should eq("demonweed")
    dw_pot.empty?.should be_true

    # 4. Seeds are rejected by PotionOrb and cannot be dragged-and-fed into a held PotionOrb
    orb = PotionOrb.new
    orb.ingredient_list_override = ing_list
    orb.feed_recipe_ingredient_id("greenleaf_seed").should be_false
    orb.feed_recipe_ingredient_id("babydrake").should be_false
    orb.feed_recipe_ingredient_id("demonseed").should be_false
    orb.feed_recipe_ingredient_id("honeyfrond_seed").should be_false

    hands = PlayerHands.new
    hands.equip_orb!(Alchemy::HandSide::Right, orb_instance: orb).should_not be_nil
    hands.equip_seed!(Alchemy::HandSide::Left, gl.to_spec).should be_true
    hands.left_slot.holds_seed?.should be_true

    vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
    hands.begin_use!(Alchemy::HandSide::Left).should be_true
    hands.feed_use_mouse_delta!(Alchemy::HandSide::Left, 760.0_f32, 0.0_f32, vp)
    hands.end_use!(Alchemy::HandSide::Left, vp).should be_false
    hands.left_slot.holds_seed?.should be_true
    orb.pending_ingredients.should be_empty

    # Planting held seed directly into empty `md_pot` consumes the seed from Left Hand
    hands.try_plant_held_seed_into_pot!(Alchemy::HandSide::Left, md_pot).should be_true
    hands.left_slot.empty?.should be_true
    md_pot.planted?.should be_true
  end

  it "discovers all 95 SFX clips across 15 banks, plays PotionOrb liquid shaking only while shaking with rapid fade-out, and triggers Potionomicon, Orb, and glass flask impact SFX" do
    Audio.clear_sfx_caches!
    all_sfx = Audio.discover_all_sfx_files("res://sounds/sfx")
    all_sfx.size.should eq(95)

    Audio.sfx_paths_for(Audio::SfxBank::BookFlop).size.should eq(11)
    Audio.sfx_paths_for(Audio::SfxBank::BookHandled).size.should eq(14)
    Audio.sfx_paths_for(Audio::SfxBank::BookPickup).size.should eq(5)
    Audio.sfx_paths_for(Audio::SfxBank::BookThrow).size.should eq(13)
    Audio.sfx_paths_for(Audio::SfxBank::BottleDrop).size.should eq(6)
    Audio.sfx_paths_for(Audio::SfxBank::LiquidShaken).size.should eq(11)
    Audio.sfx_paths_for(Audio::SfxBank::GlassClink).size.should eq(10)
    Audio.sfx_paths_for(Audio::SfxBank::GlassDing).size.should eq(5)
    Audio.sfx_paths_for(Audio::SfxBank::HammerHitsGlass).size.should eq(7)
    Audio.sfx_paths_for(Audio::SfxBank::OrbHardImpact).size.should eq(3)
    Audio.sfx_paths_for(Audio::SfxBank::GlassShatter).size.should eq(4)
    Audio.sfx_paths_for(Audio::SfxBank::Crying).size.should eq(4)
    Audio.sfx_paths_for(Audio::SfxBank::Fart).size.should eq(3)
    Audio.sfx_paths_for(Audio::SfxBank::FireBurn).size.should eq(1)
    Audio.sfx_paths_for(Audio::SfxBank::Shush).size.should eq(2)

    sfx_mgr = SfxManager.new
    SfxManager.instance = sfx_mgr
    begin
      # Non-repeating variation picker never selects the same clip back-to-back
      prev_pick = ""
      25.times do
        chosen = sfx_mgr.pick_clip_path!(Audio::SfxBank::GlassDing).not_nil!
        chosen.should_not eq(prev_pick)
        prev_pick = chosen
      end

      ing_list = IngredientList.new.populate_starter_defaults!
      book = RecipeBook.new.populate_starter_defaults!
      greenleaf = ing_list.find_spec("greenleaf").not_nil!
      dt = 1.0_f32 / 60.0_f32

      # 1. PotionOrb Liquid Shaking SFX:
      # (a) Empty orb shaken vigorously -> completely silent!
      orb = PotionOrb.new
      orb.ingredient_list_override = ing_list
      orb.recipe_book_override = book
      orb.has_liquid_for_shake_sfx?.should be_false
      orb.set_shake_held(true, manage_mouse_capture: false)
      10.times do |i|
        dir = i.even? ? 1.0_f32 : -1.0_f32
        orb.feed_shake_mouse_delta(dir * 28.0_f32, -8.0_f32)
        orb.step_shake_rig!(dt)
        orb.simulate_step!(dt)
      end
      orb.shake_sfx_playing?.should be_false
      orb.shake_sfx_gain.should eq(0.0_f32)
      orb.set_shake_held(false, manage_mouse_capture: false)

      # (b) Feed Greenleaf so orb has liquid, hold Q/E WITHOUT moving mouse -> still silent!
      orb.feed_recipe_ingredient(greenleaf)
      orb.has_liquid_for_shake_sfx?.should be_true
      orb.set_shake_held(true, manage_mouse_capture: false)
      12.times do
        orb.step_shake_rig!(dt)
        orb.simulate_step!(dt)
      end
      orb.shake_sfx_playing?.should be_false
      orb.shake_sfx_gain.should eq(0.0_f32)

      # (c) Actively shake mouse -> starts `bottle with liquid shaken` & ramps up quickly
      12.times do |i|
        dir = (i // 3).even? ? 1.0_f32 : -1.0_f32
        orb.feed_shake_mouse_delta(dir * 32.0_f32, dir * 10.0_f32)
        orb.step_shake_rig!(dt)
        orb.simulate_step!(dt)
      end
      orb.shake_sfx_playing?.should be_true
      orb.shake_sfx_actively_shaking?.should be_true
      orb.shake_sfx_gain.should be > 0.55_f32
      orb.current_shake_sfx_path.should contain("bottle with liquid shaken")

      # (d) Pause mouse mid-clutch while keeping Q/E held -> turnaround hold expires & fades down quickly!
      24.times do
        orb.step_shake_rig!(dt)
        orb.simulate_step!(dt)
      end
      orb.shake_sfx_actively_shaking?.should be_false
      orb.shake_sfx_gain.should eq(0.0_f32)
      orb.shake_sfx_playing?.should be_false

      # (e) Shake continuously across >2.3s (even after potion finishes mixing into `basic_salve`!) -> chains clips,
      #     and releasing Q/E (`set_shake_held(false)`) begins rapid fade-down on frame 1 and silences within ~0.14s!
      150.times do |i|
        dir = (i // 4).even? ? 1.0_f32 : -1.0_f32
        orb.feed_shake_mouse_delta(dir * 30.0_f32, -dir * 8.0_f32)
        orb.step_shake_rig!(dt)
        orb.simulate_step!(dt)
      end
      orb.current_substance_id.should eq("basic_salve")
      orb.shake_sfx_playing?.should be_true
      orb.shake_sfx_clip_changes.should be >= 2
      peak_gain = orb.shake_sfx_gain
      peak_gain.should be > 0.60_f32

      orb.set_shake_held(false, manage_mouse_capture: false)
      # Frame 3 (~50ms): actively fading down smoothly (not an abrupt 1-frame pop, not stuck at full volume)
      3.times do
        orb.step_shake_rig!(dt)
        orb.simulate_step!(dt)
      end
      orb.shake_sfx_actively_shaking?.should be_false
      orb.shake_sfx_gain.should be < peak_gain
      orb.shake_sfx_gain.should be > 0.05_f32

      # By ~0.15s total (6 more frames = 9 frames = 150ms): completely faded out & stopped!
      7.times do
        orb.step_shake_rig!(dt)
        orb.simulate_step!(dt)
      end
      orb.shake_sfx_gain.should eq(0.0_f32)
      orb.shake_sfx_playing?.should be_false

      # 2. Potionomicon 3D collisions & 2D pickup/open/page-turn SFX:
      sfx_mgr.reset_telemetry!
      w_book = WorldPotionomicon.new
      w_book.handle_collision_impact!(1.6_f32).should eq(Audio::SfxBank::BookFlop)
      sfx_mgr.last_event.not_nil!.path.should contain("book flopping around")
      # Immediate same-frame duplicate contact suppressed by cooldown
      w_book.handle_collision_impact!(2.0_f32).should be_nil
      w_book.step_impact_cooldown!(0.15_f32)
      w_book.handle_collision_impact!(6.5_f32).should eq(Audio::SfxBank::BookThrow)
      sfx_mgr.last_event.not_nil!.path.should contain("book throw")

      hands = PlayerHands.new
      hands.equip_potionomicon!(Alchemy::HandSide::Left).should be_true
      sfx_mgr.last_event.not_nil!.bank.should eq(Audio::SfxBank::BookPickup)
      pickup_2d_count = sfx_mgr.total_2d_played

      # Opening & turning pages uses PotionomiconOverlay's single monophonic motion-gated voice
      # (zero overlapping pooled SfxManager voices, and quick fade-out as soon as page motion stops!)
      hands.begin_use!(Alchemy::HandSide::Left).should be_true
      ov = hands.potionomicon_overlay.not_nil!
      ov.ingredient_list_override = ing_list
      ov.book_sfx_playing?.should be_true
      ov.current_book_sfx_path.should contain("book handled")
      sfx_mgr.total_2d_played.should eq(pickup_2d_count)

      # Let open rustle settle completely (~0.40s)
      30.times { ov.step_book_sfx!(dt) }
      ov.book_sfx_playing?.should be_false
      ov.book_sfx_gain.should eq(0.0_f32)

      starts_before_turns = ov.book_sfx_starts
      hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_true
      # Rapidly flick through 2 spreads in a row -> rides a SINGLE voice without stacking or re-triggering
      hands.feed_page_turn_mouse_delta!(Alchemy::HandSide::Left, -260.0_f32)
      ov.book_sfx_playing?.should be_true
      hands.feed_page_turn_mouse_delta!(Alchemy::HandSide::Left, -260.0_f32)
      ov.book_sfx_starts.should eq(starts_before_turns + 1)
      sfx_mgr.total_2d_played.should eq(pickup_2d_count)

      # Fades out crisply (~0.16s) right after the page lands flat instead of playing a 3s clip tail
      14.times { ov.step_book_sfx!(dt) }
      ov.book_sfx_playing?.should be_false
      ov.book_sfx_gain.should eq(0.0_f32)

      # 3. WorldPotionOrb & Glass Flask WorldIngredient 3D impact & shatter SFX:
      w_orb = WorldPotionOrb.new
      w_orb.ingredient_list_override = ing_list
      w_orb.recipe_book_override = book
      w_orb.handle_collision_impact!(1.1_f32)
      w_orb.last_impact_sfx_bank.should eq(Audio::SfxBank::GlassClink)
      w_orb.step_impact_cooldown!(0.10_f32)

      w_orb.handle_collision_impact!(3.4_f32)
      w_orb.last_impact_sfx_bank.should eq(Audio::SfxBank::GlassDing)
      w_orb.step_impact_cooldown!(0.10_f32)

      # Glass-on-glass hit at medium speed prioritizes crisp `GlassClink`
      w_orb.handle_collision_impact!(3.4_f32, hit_glass: true)
      w_orb.last_impact_sfx_bank.should eq(Audio::SfxBank::GlassClink)
      w_orb.step_impact_cooldown!(0.10_f32)

      w_orb.handle_collision_impact!(8.5_f32)
      w_orb.last_impact_sfx_bank.should eq(Audio::SfxBank::OrbHardImpact)
      w_orb.last_impact_sfx_path.should contain("hammer hits glass")

      flask_item = WorldIngredient.new
      flask_item.ingredient_id = "basic_salve"
      flask_item.handle_flask_bounce_sfx!(1.0_f32).should eq(Audio::SfxBank::GlassClink)
      flask_item.step_impact_cooldown!(0.10_f32)
      flask_item.handle_flask_bounce_sfx!(3.1_f32).should eq(Audio::SfxBank::BottleDrop)
      flask_item.step_impact_cooldown!(0.10_f32)
      flask_item.handle_potion_collision_impact!(7.5_f32).should be_true
      flask_item.last_impact_sfx_bank.should eq(Audio::SfxBank::GlassShatter)
      flask_item.last_impact_sfx_path.should contain("hammer hits glass")
    ensure
      SfxManager.instance = nil
    end
  end

  it "supports pauseable Conversation gates on DialogHandler while suppressing ambient Orb barks and unducking music" do
    handler = DialogHandler.new
    DialogHandler.instance = handler
    begin
      line1 = DialogLine.build("test_line1", "Wake up.", "", Dialog::Character::PotionOrb, post_delay: 0.05_f32, fallback_duration: 0.25_f32, pause_conversation_after: true, gate_key: "wake_gate")
      line2 = DialogLine.build("test_line2", "Good job.", "", Dialog::Character::Wizard, post_delay: 0.05_f32, fallback_duration: 0.25_f32)
      conv = Conversation.build("test_pause_conv", [line1, line2], interruptible: false)

      paused_gates = [] of String
      finished_ids = [] of String
      handler.register_conversation_paused_hook(101_u64) { |_cid, _idx, gate| paused_gates << gate }
      handler.register_conversation_finished_hook(101_u64) { |cid| finished_ids << cid }

      handler.play_conversation(conv).should be_true
      handler.in_conversation?.should be_true
      handler.speaking?.should be_true
      handler.active_line.not_nil!.line_id.should eq("test_line1")

      # Step past line1's fallback_duration (0.25s) + post_delay (0.05s) -> enters paused gate!
      10.times { handler.step_dialog!(0.05_f32) }
      handler.in_conversation?.should be_true
      handler.conversation_paused?.should be_true
      handler.active_conversation_gate.should eq("wake_gate")
      paused_gates.should eq(["wake_gate"])
      # While paused at an interaction gate, speaking? is false (music un-ducks),
      # while in_conversation? stays true so lower-priority ambient/reaction barks cannot hijack the conversation!
      handler.speaking?.should be_false

      bark = DialogLine.build("ambient_bark", "Tastes like green.", "", Dialog::Character::PotionOrb, 0.05_f32, 0.30_f32)
      handler.play_line(bark, Dialog::Priority::ActionReaction).should be_false
      handler.conversation_paused?.should be_true

      # Further time stepping does NOT advance until resume_conversation! is called
      handler.step_dialog!(2.0_f32)
      handler.conversation_paused?.should be_true
      finished_ids.should be_empty

      handler.resume_conversation!.should be_true
      handler.conversation_paused?.should be_false
      handler.speaking?.should be_true
      handler.active_line.not_nil!.line_id.should eq("test_line2")

      10.times { handler.step_dialog!(0.05_f32) }
      handler.in_conversation?.should be_false
      finished_ids.should eq(["test_pause_conv"])
    ensure
      handler.unregister_hooks(101_u64)
      DialogHandler.instance = nil
    end
  end

  it "runs the 16-clip interleaved OpeningCutsceneController across all 5 anti-softlock gates from floor wake-up to full control" do
    conv = Dialog.build_opening_tutorial_conversation
    conv.lines.size.should eq(16)
    conv.lines.map(&.line_id).should eq([
      "wizard_tutorial1",
      "orb_tutorial1",
      "wizard_tutorial2",
      "orb_tutorial2",
      "wizard_tutorial3",
      "orb_tutorial3",
      "wizard_tutorial4",
      "orb_tutorial4",
      "orb_tutorial5",
      "wizard_tutorial5",
      "orb_tutorial6",
      "wizard_tutorial6",
      "orb_tutorial7",
      "wizard_tutorial7",
      "orb_tutorial8",
      "orb_tutorial9",
    ])
    conv.lines.select(&.pause_conversation_after).map(&.gate_key).should eq([
      Dialog::GATE_MOVE_AND_LOOK,
      Dialog::GATE_GRAB_INGREDIENT,
      Dialog::GATE_FEED_AND_SHAKE,
      Dialog::GATE_EXTRACT_WITH_TAB,
      Dialog::GATE_GRAB_AND_FLIP_BOOK,
    ])

    # Verify double-blink eye-opening curve (`0.0 -> ~0.38 -> ~0.08 -> 1.0`)
    Cutscene.compute_eye_openness(0.0_f32).should eq(0.0_f32)
    Cutscene.compute_eye_openness(1.34_f32).should be_close(0.38_f32, 0.02_f32)
    Cutscene.compute_eye_openness(1.74_f32).should be_close(0.08_f32, 0.02_f32)
    Cutscene.compute_eye_openness(3.30_f32).should eq(1.0_f32)

    handler = DialogHandler.new
    DialogHandler.instance = handler
    hands = PlayerHands.new
    ctrl = OpeningCutsceneController.new
    ctrl.dialog_override = handler
    ctrl.hands_override = hands
    ctrl.conversation_override = conv

    begin
      ctrl.start_cutscene!.should be_true
      ctrl.stage.should eq(Cutscene::Stage::FloorWakeup)
      ctrl.current_objective_text.should eq("")
      ctrl.eye_openness.should eq(0.0_f32)
      ctrl.current_camera_height.should be_close(OpeningCutsceneController::FLOOR_VIEW_HEIGHT, 0.001_f32)
      ctrl.current_camera_roll_rad.should be > 0.40_f32
      ctrl.current_hand_y_offset.should eq(OpeningCutsceneController::TUCKED_HAND_Y_OFFSET)
      hands.left_slot.holds_orb?.should be_true
      hands.external_mouse_look_locked.should be_true

      # Anti-softlock during FloorWakeup: cannot throw Left-Hand Orb, shake, extract, or pick up anything
      hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_false
      hands.begin_use!(Alchemy::HandSide::Left).should be_false
      hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_false
      hands.can_tutorial_pickup_kind?(Alchemy::HandSide::Right, :ingredient).should be_false

      # Advance dialog + cutscene until Gate 1 (`move_and_look`) pauses after `orb_tutorial3`
      dt = 0.05_f32
      700.times do
        handler.step_dialog!(dt)
        ctrl.step_cutscene!(dt)
        break if handler.conversation_paused? && handler.active_conversation_gate == Dialog::GATE_MOVE_AND_LOOK
      end
      ctrl.stage.should eq(Cutscene::Stage::WaitMoveAndLook)
      ctrl.current_objective_text.should eq("Move the mouse to look around and use WASD to walk")
      ctrl.eye_openness.should eq(1.0_f32)
      ctrl.current_camera_height.should be_close(OpeningCutsceneController::DEFAULT_STANDING_HEIGHT, 0.01_f32)
      ctrl.current_camera_roll_rad.should eq(0.0_f32)
      ctrl.current_hand_y_offset.should eq(0.0_f32)
      hands.external_mouse_look_locked.should be_false
      # Still cannot throw Orb or pick up items during Gate 1!
      hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_false
      hands.can_tutorial_pickup_kind?(Alchemy::HandSide::Right, :ingredient).should be_false

      # Satisfy Gate 1: look around first (narrows objective to walking), then walk with WASD
      ctrl.record_look_delta!(0.40_f32)
      ctrl.step_cutscene!(dt)
      ctrl.current_objective_text.should eq("Use WASD to walk around the spire")
      ctrl.record_walk_distance!(0.75_f32)
      ctrl.step_cutscene!(dt)
      ctrl.current_objective_text.should eq("")
      handler.conversation_paused?.should be_false
      handler.active_line.not_nil!.line_id.should eq("wizard_tutorial4")

      # Advance to Gate 2 (`grab_ingredient` after `orb_tutorial4`)
      300.times do
        handler.step_dialog!(dt)
        ctrl.step_cutscene!(dt)
        break if handler.conversation_paused? && handler.active_conversation_gate == Dialog::GATE_GRAB_INGREDIENT
      end
      ctrl.stage.should eq(Cutscene::Stage::WaitGrabIngredient)
      ctrl.current_objective_text.should eq("Right-Click an ingredient to grab it with your right hand")
      # Anti-softlock at Gate 2: ONLY right-hand ingredient pickup allowed (no seeds, no book, no orb throw!)
      hands.can_tutorial_pickup_kind?(Alchemy::HandSide::Right, :ingredient).should be_true
      hands.can_tutorial_pickup_kind?(Alchemy::HandSide::Right, :potionomicon).should be_false
      hands.can_tutorial_pickup_kind?(Alchemy::HandSide::Right, :other).should be_false
      hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_false

      hands.equip_ingredient_id!(Alchemy::HandSide::Right, "greenleaf").should be_true
      ctrl.step_cutscene!(dt)
      # Immediately locks right-hand throw so player cannot throw away the grabbed ingredient!
      hands.begin_throw_charge!(Alchemy::HandSide::Right).should be_false
      handler.conversation_paused?.should be_false
      handler.active_line.not_nil!.line_id.should eq("orb_tutorial5")

      # Advance to Gate 3 (`feed_and_shake` after `orb_tutorial5`)
      200.times do
        handler.step_dialog!(dt)
        ctrl.step_cutscene!(dt)
        break if handler.conversation_paused? && handler.active_conversation_gate == Dialog::GATE_FEED_AND_SHAKE
      end
      ctrl.stage.should eq(Cutscene::Stage::WaitFeedAndShake)
      ctrl.current_objective_text.should eq("Hold E and drag the ingredient to the Orb's mouth")
      # Step 3a: Hold E (`begin_use!(Right)`), drag ingredient onto the Left-Hand Orb mouth, and release E (`end_use!`)
      vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
      orb = hands.left_slot.orb.not_nil!
      hands.begin_use!(Alchemy::HandSide::Right).should be_true
      hands.begin_use!(Alchemy::HandSide::Left).should be_false
      orb_center = orb.screen_drop_rect(vp).position + orb.screen_drop_rect(vp).size * 0.5_f32
      right_pos = hands.current_hold_marker_position(Alchemy::HandSide::Right, vp)
      delta_to_orb = orb_center - right_pos
      hands.feed_use_mouse_delta!(Alchemy::HandSide::Right, delta_to_orb.x, delta_to_orb.y, vp)
      hands.end_use!(Alchemy::HandSide::Right, vp).should be_true
      hands.right_slot.empty?.should be_true
      orb.pending_ingredients.should eq(["greenleaf"])

      ctrl.step_cutscene!(dt)
      ctrl.current_objective_text.should eq("Hold Q and move the mouse to shake the Orb")
      # Anti-softlock while pending in Orb: cannot grab a 2nd ingredient (prevents double-Demonweed explosion!) and cannot press Tab yet!
      hands.can_tutorial_pickup_kind?(Alchemy::HandSide::Right, :ingredient).should be_false
      hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_false
      hands.begin_use!(Alchemy::HandSide::Left).should be_true

      # Step 3b: Shake Orb until mixed (single `greenleaf` -> `basic_salve`)
      shake_until_mixed!(orb)
      hands.end_use!(Alchemy::HandSide::Left, vp)
      orb.current_substance_id.should eq("basic_salve")

      ctrl.step_cutscene!(dt)
      handler.conversation_paused?.should be_false
      handler.active_line.not_nil!.line_id.should eq("wizard_tutorial5")

      # Advance to Gate 4 (`extract_with_tab` after `orb_tutorial6`)
      160.times do
        handler.step_dialog!(dt)
        ctrl.step_cutscene!(dt)
        break if handler.conversation_paused? && handler.active_conversation_gate == Dialog::GATE_EXTRACT_WITH_TAB
      end
      ctrl.stage.should eq(Cutscene::Stage::WaitExtractTab)
      ctrl.current_objective_text.should eq("Press Tab to extract the potion from the Orb")
      hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_false
      hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_true
      hands.right_slot.holds_ingredient?.should be_true
      hands.right_slot.ingredient.not_nil!.id.should eq("basic_salve")
      # Tutorial Gate 4 Tab extraction MUST play PotionOrb `vomit` ("Blegh!")!
      handler.active_line_for(Dialog::Character::PotionOrb).not_nil!.effective_id.should eq("vomit")

      ctrl.step_cutscene!(dt)
      # Cannot throw the newly extracted flask during `wizard_tutorial6` before `orb_tutorial7` arms Gate 5!
      hands.begin_throw_charge!(Alchemy::HandSide::Right).should be_false
      handler.conversation_paused?.should be_false
      handler.active_line.not_nil!.line_id.should eq("wizard_tutorial6")
      # Both PotionOrb ("Blegh!") and Wizard ("Oh, Lord, where did this flask come from?") play & show stacked subtitles concurrently!
      handler.character_speaking?(Dialog::Character::PotionOrb).should be_true
      handler.character_speaking?(Dialog::Character::Wizard).should be_true
      handler.visible_subtitle_speakers.should eq([Dialog::Character::PotionOrb, Dialog::Character::Wizard])

      # Advance to Gate 5 (`grab_and_flip_book` after `orb_tutorial7`)
      260.times do
        handler.step_dialog!(dt)
        ctrl.step_cutscene!(dt)
        break if handler.conversation_paused? && handler.active_conversation_gate == Dialog::GATE_GRAB_AND_FLIP_BOOK
      end
      ctrl.stage.should eq(Cutscene::Stage::WaitBookFlip)
      ctrl.current_objective_text.should eq("Right-Click the Potionomicon on the table to grab it")

      # Test 1-click smart swap from held flask directly to Potionomicon!
      hands.try_smart_swap_to_potionomicon!(Alchemy::HandSide::Right).should be_true
      hands.right_slot.holds_potionomicon?.should be_true
      ctrl.step_cutscene!(dt)
      ctrl.current_objective_text.should eq("Press R to open and flip through the Potionomicon")
      # Holding Potionomicon in Gate 5: cannot throw it away before flipping!
      hands.begin_throw_charge!(Alchemy::HandSide::Right).should be_false

      # Tap R (`trigger_secondary_use!` + `end_page_turn_drag!`) while book is closed -> 1st press auto-opens book, 2nd quick-tap flips a spread!
      hands.trigger_secondary_use!(Alchemy::HandSide::Right).should be_true
      hands.right_slot.book_open.should be_true
      hands.end_page_turn_drag!(Alchemy::HandSide::Right).should be_true
      ctrl.step_cutscene!(dt)
      # Merely opening the book has 0 page turns committed yet -> still waiting for flip!
      ctrl.stage.should eq(Cutscene::Stage::WaitBookFlip)
      ctrl.current_objective_text.should eq("Press R (or hold R and drag) to flip a page in the Potionomicon")

      # 2nd tap of R on open book starts & commits a quick-tap page flip across `step_turn!`!
      hands.trigger_secondary_use!(Alchemy::HandSide::Right).should be_true
      hands.end_page_turn_drag!(Alchemy::HandSide::Right).should be_true
      25.times { hands.potionomicon_overlay.not_nil!.step_turn!(1.0_f32 / 60.0_f32) }
      hands.potionomicon_overlay.not_nil!.total_turns_committed.should eq(1)

      ctrl.step_cutscene!(dt)
      ctrl.stage.should eq(Cutscene::Stage::FinaleDialog)
      ctrl.current_objective_text.should eq("")
      handler.conversation_paused?.should be_false
      handler.active_line.not_nil!.line_id.should eq("wizard_tutorial7")

      # Advance through `wizard_tutorial7` -> `orb_tutorial8` -> `orb_tutorial9` to completion!
      400.times do
        handler.step_dialog!(dt)
        ctrl.step_cutscene!(dt)
        break if ctrl.completed?
      end
      ctrl.completed?.should be_true
      ctrl.stage.should eq(Cutscene::Stage::Completed)
      ctrl.current_objective_text.should eq("")
      hands.tutorial_gate_policy.active.should be_false
      hands.can_tutorial_throw?(Alchemy::HandSide::Left).should be_true
      hands.can_tutorial_throw?(Alchemy::HandSide::Right).should be_true
    ensure
      DialogHandler.instance = nil
    end
  end

  it "begs every 60 seconds with Demon Orb voice clips, grants demonseed, imps_tail, or eye_of_beholding with matching voice lines, and resets to cooldown" do
    Dialog::DEMON_ORB_CLIPS.size.should eq(6)
    bank = DemonOrbVoiceBank.new.populate_defaults!
    bank.begging_lines.size.should eq(3)
    [
      bank.reward_line_for("demonseed"),
      bank.reward_line_for("imps_tail"),
      bank.reward_line_for("eye_of_beholding"),
    ].each do |opt_line|
      line = opt_line.not_nil!
      line.speaker.should eq(Dialog::Character::DemonOrb)
      line.speaker.bus_name.should eq(Dialog::DEMON_ORB_BUS)
    end

    handler = DialogHandler.new
    DialogHandler.instance = handler
    journal = Alchemy::DiscoveryJournal.new
    begin
      worb = WorldDemonOrb.new
      worb.voice_bank_override = bank
      worb.cooldown_duration_sec.should be_close(60.0_f32, 0.001_f32)
      worb.ready_to_claim?.should be_false
      worb.cooldown_remaining.should be_close(60.0_f32, 0.001_f32)

      # Advance 59.5s (in 0.1s clamped steps -> call step_offering_and_visuals! 595 times)
      595.times { worb.step_offering_and_visuals!(0.10_f32) }
      worb.ready_to_claim?.should be_false
      worb.cooldown_remaining.should be_close(0.50_f32, 0.02_f32)

      # While an active tutorial Conversation is running, Demon Orb defers begging cleanly
      conv = Conversation.build("test_suppress", [DialogLine.build(line_id: "test_wiz", caption: "(groan)", audio_path: "res://sounds/wizard/tutorial1.ogg", speaker: Dialog::Character::Wizard, post_delay: 0.1_f32, fallback_duration: 1.0_f32)], interruptible: false)
      handler.play_conversation(conv).should be_true
      10.times { worb.step_offering_and_visuals!(0.10_f32) }
      worb.ready_to_claim?.should be_false
      handler.stop_all!

      # Once conversation ends, cooldown finishes and Demon Orb enters begging state + speaks begging plea!
      rng = Random::PCG32.new(42_u64)
      20.times { worb.step_offering_and_visuals!(0.10_f32, rng) }
      worb.ready_to_claim?.should be_true
      active_beg = handler.active_line.not_nil!
      active_beg.speaker.should eq(Dialog::Character::DemonOrb)
      {
        "claim_whats_yours",
        "reach_in_not_too_deep",
        "reach_in_not_too_deep_2",
      }.includes?(active_beg.effective_id).should be_true

      # Demon Orb voice visualizer activates without cross-triggering Potion Orb voice level
      handler.step_dialog!(0.05_f32)
      handler.demon_orb_voice_level.should be > 0.02_f32
      handler.orb_voice_level.should eq(0.0_f32)

      hands = PlayerHands.new
      hands.journal_override = journal
      hands.aimed_world_demon_orb_override = worb
      claimed_ids = [] of String

      # Empty-hand Q / E (`begin_use!`) and Tab / R (`trigger_secondary_use!`) must NOT claim from Demon Orb
      hands.begin_use!(Alchemy::HandSide::Left).should be_false
      hands.begin_use!(Alchemy::HandSide::Right).should be_false
      hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_false
      hands.trigger_secondary_use!(Alchemy::HandSide::Right).should be_false
      worb.ready_to_claim?.should be_true

      # Pull #1: Right-clicking (`try_pickup_or_world_interact!(Right)`) the begging WorldDemonOrb with an empty Right Hand
      # pulls the item into Right Hand instead of picking up the Demon Orb!
      hands.try_pickup_or_world_interact!(Alchemy::HandSide::Right).should be_true
      hands.right_slot.holds_demon_orb?.should be_false
      worb.ready_to_claim?.should be_false
      worb.cooldown_remaining.should be_close(60.0_f32, 0.01_f32)
      first_id = hands.last_claimed_demon_item_id.not_nil!
      claimed_ids << first_id
      if first_id == "demonseed"
        hands.right_slot.holds_seed?.should be_true
        hands.right_slot.seed.not_nil!.seed_id.should eq("demonseed")
        handler.active_line.not_nil!.effective_id.should eq("demon_seed")
      else
        hands.right_slot.holds_ingredient?.should be_true
        hands.right_slot.ingredient.not_nil!.id.should eq(first_id)
        expected_line = first_id == "imps_tail" ? "imps_tail" : "eye_of_beholding"
        handler.active_line.not_nil!.effective_id.should eq(expected_line)
      end

      # Clicking the WorldDemonOrb with an empty Left Hand while it is on cooldown picks up the Demon Orb normally!
      hands.right_slot.clear_item!
      hands.try_pickup_or_world_interact!(Alchemy::HandSide::Left).should be_true
      hands.left_slot.holds_demon_orb?.should be_true
      hands.aimed_world_demon_orb_override = nil
      held_demon = hands.left_slot.demon_orb.not_nil!
      held_demon.voice_bank_override = bank
      held_demon.ready_to_claim?.should be_false
      handler.stop_all!

      # Advance 60s until HeldDemonOrb begs in Left Hand -> Right-clicking with empty Right Hand reaches into it and pulls item #2!
      605.times { held_demon.step_held!(0.10_f32, rng) }
      held_demon.ready_to_claim?.should be_true
      hands.try_pickup_or_world_interact!(Alchemy::HandSide::Right).should be_true
      held_demon.ready_to_claim?.should be_false
      held_demon.cooldown_remaining.should be_close(60.0_f32, 0.01_f32)
      second_id = hands.last_claimed_demon_item_id.not_nil!
      claimed_ids << second_id
      hands.last_extracted_to_hand_id.should eq(second_id)

      # Pull #3 with BOTH hands full (Left Hand = HeldDemonOrb, Right Hand = PotionOrb) via Tab -> dumps at feet!
      hands.right_slot.clear_item!
      hands.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
      handler.stop_all!
      605.times { held_demon.step_held!(0.10_f32, rng) }
      held_demon.ready_to_claim?.should be_true
      hands.trigger_secondary_use!(Alchemy::HandSide::Left).should be_true
      third_id = hands.last_claimed_demon_item_id.not_nil!
      claimed_ids << third_id
      hands.last_dumped_at_feet_id.should eq(third_id)
      journal.discovered?(third_id).should be_true

      # Shuffled 3-bag guarantees all 3 offerings appear across 3 consecutive 1-minute cycles!
      claimed_ids.sort.should eq(["demonseed", "eye_of_beholding", "imps_tail"])
    ensure
      DialogHandler.instance = nil
    end
  end

  it "floats without gravity inside spire confines within Wizard reach and floats back to home_center after being picked up and thrown" do
    rng = Random::PCG32.new(777_u64)
    worb = WorldDemonOrb.new
    home = Godot::Vector3.new(2.4_f32, 1.45_f32, -1.6_f32)
    worb.set_home_center!(home)
    worb.set_world_position!(home)

    dt = 1.0_f32 / 60.0_f32
    max_disp = 0.0_f32

    # 1. Zero-gravity spire wandering stays strictly inside spire confines and Wizard vertical reach
    1200.times do
      worb.step_zero_g_flight!(dt, rng)
      pos = worb.current_world_position
      horiz_r = Math.sqrt(pos.x * pos.x + pos.z * pos.z).to_f32
      horiz_r.should be <= (worb.spire_max_radius + 0.08_f32)
      pos.y.should be >= (worb.min_hover_height - 0.15_f32)
      pos.y.should be <= (worb.max_hover_height + 0.15_f32)
      max_disp = Math.max(max_disp, (pos - home).length)
    end
    max_disp.should be > 0.55_f32
    worb.returning_to_center?.should be_false

    # 2. Pick up into PlayerHands -> snapshot preserves home_center -> throw far out toward spire window -> floats back to home_center!
    hands = PlayerHands.new
    held = hands.equip_demon_orb!(Alchemy::HandSide::Right, worb.export_snapshot).not_nil!
    held.export_snapshot.home_center.x.should be_close(home.x, 0.001_f32)
    held.export_snapshot.home_center.y.should be_close(home.y, 0.001_f32)
    held.export_snapshot.home_center.z.should be_close(home.z, 0.001_f32)

    thrown_orb = WorldDemonOrb.new
    thrown_orb.apply_snapshot!(held.export_snapshot)
    thrown_orb.set_world_position!(Godot::Vector3.new(6.8_f32, 3.1_f32, -2.5_f32))
    thrown_orb.seed_launch_velocity!(Godot::Vector3.new(8.5_f32, 2.2_f32, -3.5_f32))
    thrown_orb.was_thrown?.should be_true
    thrown_orb.returning_to_center?.should be_true

    360.times do
      thrown_orb.step_zero_g_flight!(dt, rng)
      break unless thrown_orb.returning_to_center?
    end
    final_dist = (thrown_orb.current_world_position - home).length
    final_dist.should be <= 0.45_f32
    thrown_orb.returning_to_center?.should be_false
    thrown_orb.was_thrown?.should be_false

    # And after returning to home_center, it resumes spire-confined wandering cleanly
    180.times { thrown_orb.step_zero_g_flight!(dt, rng) }
    resumed_pos = thrown_orb.current_world_position
    Math.sqrt(resumed_pos.x * resumed_pos.x + resumed_pos.z * resumed_pos.z).to_f32.should be <= (thrown_orb.spire_max_radius + 0.08_f32)

    # 3. Verify layered DemonOrbAnimator cycles all 3 body boil frames (`0..2`), open-eye boil (`0..1`), and 5-frame eyelid blinks (`2..4`)
    Alchemy::DEMON_ORB_BODY_FRAME_PATHS.size.should eq(3)
    Alchemy::DEMON_ORB_EYES_FRAME_PATHS.size.should eq(5)

    anim = Alchemy::DemonOrbAnimator.new
    seen_body = Set(Int32).new
    seen_eyes = Set(Int32).new
    360.times do
      anim.step!(dt, ready_to_claim: true, voice_glow: 0.5_f32, rng: rng)
      seen_body << anim.body_frame_index
      seen_eyes << anim.eyes_frame_index
    end
    seen_body.to_a.sort.should eq([0, 1, 2])
    seen_eyes.to_a.sort.should eq([0, 1, 2, 3, 4])
    anim.blink_count.should be >= 1
    anim.eye_offset.length.should be <= (Alchemy::DemonOrbAnimator::MAX_EYE_OFFSET_PX + 0.05_f32)
  end

  it "maps all 160 Wizard gameplay VA clips across specific potions/pastes/ingredients/events and classifies potion shatter VFX profiles, proximity clouds, 2-min grass, flash, and ceiling-only cobwebs" do
    Dialog::WIZARD_BREW_CLIPS.size.should eq(160)
    # Every single one of the 160 gameplay Wizard clips exists on disk in `sounds/wizard/*.ogg`
    Dialog::WIZARD_BREW_CLIPS.each_value do |meta|
      disk_path = meta.audio_path.lchop("res://")
      File.exists?(disk_path).should be_true
      meta.caption.strip.should_not be_empty
    end

    ing_list = IngredientList.new.populate_starter_defaults!
    wbank = WizardVoiceBank.new.populate_defaults!
    wbank.success_lines.size.should eq(8)
    wbank.failure_lines.size.should eq(15) # failure1..6 + foul_brew1..9
    wbank.explosion_lines.size.should eq(5)
    wbank.killing_spider_lines.size.should eq(3)
    wbank.stink_lines.size.should eq(7)
    wbank.third_eye_lines.size.should eq(6)
    wbank.fourth_wall_lines.size.should eq(5)
    wbank.itchy_exposure_lines.size.should eq(2)
    wbank.seller_knocks_lines.size.should eq(5)

    # Every named potion (excluding `failed_brew`) AND all 3 pastes have dedicated Wizard brew lines!
    Alchemy.starter_ingredient_specs.each do |spec|
      next if spec.id == "failed_brew"
      if spec.potion? || Alchemy.paste_ingredient_id?(spec.id)
        wbank.substance_brew_lines_for(spec.id).should_not be_empty
      else
        wbank.ingredient_pickup_lines_for(spec.id).should_not be_empty
      end
    end

    # Multi-clip potions play all unique jokes before alternating with generic boasts
    gaze_seen = (0...6).map { wbank.next_substance_brew_line("essence_of_gaze", true).not_nil!.effective_id }
    gaze_seen.uniq.size.should eq(6)

    # Verify PotionEffectProfile mappings across explicit & combined hot+stinky rules
    imp = Alchemy.effect_profile_for_potion("essence_of_imp")
    imp.spawns_vapor.should be_true
    imp.has_hot_lines.should be_true
    imp.spawns_fire.should be_true

    gaze = Alchemy.effect_profile_for_potion("essence_of_gaze")
    gaze.spawns_vapor.should be_true
    gaze.has_dissolving_eyes.should be_true

    hell = Alchemy.effect_profile_for_potion("essence_of_hell")
    hell.spawns_vapor.should be_true
    hell.has_hot_lines.should be_true
    hell.spawns_fire.should be_true

    {"basic_salve", "concentrated_salve", "super_concetrated_salve", "itchy_salve"}.each do |salve_id|
      sp = Alchemy.effect_profile_for_potion(salve_id)
      sp.spawns_vapor.should be_true
      sp.has_healing_crosses.should be_true
    end
    Alchemy.effect_profile_for_potion("itchy_salve").itchy_cloud_va.should be_true

    # Hot + Stinky combined potions (`potion_of_hot_ass`, `thermonuclear_colon`, `pants_on_fire`)
    {"potion_of_hot_ass", "thermonuclear_colon", "pants_on_fire"}.each do |combo_id|
      cp = Alchemy.effect_profile_for_potion(combo_id)
      cp.hot_and_stinky?.should be_true
      cp.spawns_fire.should be_true
      cp.has_hot_lines.should be_true
      cp.has_stink_lines.should be_true
      cp.stink_walk_by_va.should be_true
      cp.fart_sfx.should be_true
      cp.vapor_dual_mix.should be > 0.5_f32
    end

    Alchemy.effect_profile_for_potion("troll_sweat").has_stink_lines.should be_true
    Alchemy.effect_profile_for_potion("troll_sweat").stink_walk_by_va.should be_true
    Alchemy.effect_profile_for_potion("liquid_sunshine").spawns_sunshine_flash.should be_true
    Alchemy.effect_profile_for_potion("heartburn_hooch").spawns_fire.should be_true
    Alchemy.effect_profile_for_potion("demon_spit").has_hot_lines.should be_true
    Alchemy.effect_profile_for_potion("toddlers_temper").crying_sfx.should be_true
    Alchemy.effect_profile_for_potion("bottled_tantrum").crying_sfx.should be_true
    Alchemy.effect_profile_for_potion("temper_tantrum_xl").crying_sfx.should be_true
    Alchemy.effect_profile_for_potion("hush_syrup").shush_sfx.should be_true
    Alchemy.effect_profile_for_potion("meadow_mead").spawns_grass.should be_true
    Alchemy.effect_profile_for_potion("meadow_mead").grass_lifetime.should eq(120.0_f32)
    Alchemy.effect_profile_for_potion("bottled_cobweb").spawns_ceiling_cobweb.should be_true

    # Ceiling check for `Bottled Cobweb`: only downward-facing normals (`y <= -0.35`) spawn cobwebs!
    Alchemy.ceiling_surface?(Godot::Vector3::DOWN).should be_true
    Alchemy.ceiling_surface?(Godot::Vector3.new(0.2_f32, -0.85_f32, 0.1_f32)).should be_true
    Alchemy.ceiling_surface?(Godot::Vector3::UP).should be_false
    Alchemy.ceiling_surface?(Godot::Vector3::RIGHT).should be_false

    # Headless simulation of `PotionVaporCloud` walk-by VA triggers, `MeadowGrassPatch` 2-minute lifetime, `PotionFirePatch`, and `SunshineFlashVfx`
    handler = DialogHandler.new
    DialogHandler.instance = handler
    sfx_mgr = SfxManager.new
    SfxManager.instance = sfx_mgr
    begin
      handler.reset_spoken_history!

      # 1. Potion of the Fourth Wall: quiet while Wizard is far away, remarks on Disinherited / Solo Oasis / meta when Wizard walks into cloud!
      fw_cloud = PotionVaporCloud.new.configure_from_profile!(Alchemy.effect_profile_for_potion("potion_of_fourth_wall"))
      fw_cloud.step_cloud!(0.35_f32, Godot::Vector3.new(12.0_f32, 1.0_f32, 0.0_f32))
      handler.speaking?.should be_false
      fw_cloud.step_cloud!(0.10_f32, Godot::Vector3.new(0.5_f32, 0.5_f32, 0.0_f32))
      fw_cloud.wizard_inside_cloud?.should be_true
      Dialog::WIZARD_FOURTH_WALL_LINE_IDS.includes?(handler.last_played_line_id).should be_true

      # 2. Potion of Hot Ass stink cloud: walking within range triggers `"Oh god, that reeks!"` / `stink1..7`
      handler.stop_all!
      handler.advance_dialog_clock!(10.0_f32)
      hot_ass_cloud = PotionVaporCloud.new.configure_from_profile!(Alchemy.effect_profile_for_potion("potion_of_hot_ass"))
      hot_ass_cloud.step_cloud!(0.35_f32, Godot::Vector3.new(10.0_f32, 1.0_f32, 0.0_f32))
      hot_ass_cloud.step_cloud!(0.10_f32, Godot::Vector3.new(0.8_f32, 0.4_f32, 0.0_f32))
      Dialog::WIZARD_STINK_LINE_IDS.includes?(handler.last_played_line_id).should be_true

      # 3. Potion of the Third Eye shatter triggers `third_eye1..6` ("Maybe I am a dumbass.", etc.), and SFX triggers fire cleanly
      handler.stop_all!
      te_res = Alchemy.trigger_potion_shatter_effects!(nil, "potion_of_the_third_eye", Godot::Vector3.zero, Godot::Vector3::UP)
      te_res.profile.third_eye_shatter_va.should be_true
      Dialog::WIZARD_THIRD_EYE_LINE_IDS.includes?(handler.last_played_line_id).should be_true

      sfx_mgr.reset_telemetry!
      colon_res = Alchemy.trigger_potion_shatter_effects!(nil, "thermonuclear_colon", Godot::Vector3.zero, Godot::Vector3::UP)
      colon_res.sfx_banks_played.includes?(Audio::SfxBank::Fart).should be_true
      sfx_mgr.last_event.not_nil!.bank.should eq(Audio::SfxBank::Fart)

      hush_res = Alchemy.trigger_potion_shatter_effects!(nil, "hush_syrup", Godot::Vector3.zero, Godot::Vector3::UP)
      hush_res.sfx_banks_played.includes?(Audio::SfxBank::Shush).should be_true
      sfx_mgr.last_event.not_nil!.bank.should eq(Audio::SfxBank::Shush)

      tantrum_res = Alchemy.trigger_potion_shatter_effects!(nil, "toddlers_temper", Godot::Vector3.zero, Godot::Vector3::UP)
      tantrum_res.sfx_banks_played.includes?(Audio::SfxBank::Crying).should be_true
      sfx_mgr.last_event.not_nil!.bank.should eq(Audio::SfxBank::Crying)

      # 4. MeadowGrassPatch sprouts over 0.48s, stays lush for ~2 minutes, then withers and finishes at 120.0s
      grass = MeadowGrassPatch.new
      grass.step_grass!(0.50_f32).should be_false
      grass.current_growth.should eq(1.0_f32)
      grass.step_grass!(115.0_f32).should be_false
      grass.current_growth.should eq(1.0_f32)
      grass.step_grass!(3.0_f32).should be_false # 118.5s -> mid-wither
      grass.current_growth.should be < 0.5_f32
      grass.step_grass!(2.0_f32).should be_true  # 120.5s -> finished!
      grass.finished?.should be_true

      # 5. SpiderWeb#knock_down! triggers non-interruptible `killing_spider1..3`
      handler.stop_all!
      web = SpiderWeb.new
      web.knock_down!(Godot::Vector3.zero)
      Dialog::WIZARD_KILLING_SPIDER_LINE_IDS.includes?(handler.last_played_line_id).should be_true
    ensure
      DialogHandler.instance = nil
      SfxManager.instance = nil
    end
  end

  it "drives PotionOrbExpressionFSM across Neutral blinking, Angry scolds, Closed impact/vomit winces, and Startled mid-air throws" do
    # All 12 eye expression PNGs exist on disk
    Alchemy::ALL_POTION_ORB_EYE_PATHS.size.should eq(12)
    Alchemy::ALL_POTION_ORB_EYE_PATHS.each do |res_p|
      File.exists?(res_p.lchop("res://")).should be_true
    end

    # Verify matched `OrbExpression` tags across gameplay & tutorial Potion Orb lines
    Dialog.load_or_build_orb_line("shitty_wizard").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Angry)
    Dialog.load_or_build_orb_line("why_would_we_do_that").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Angry)
    Dialog.load_or_build_orb_line("mandrake_crying").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Angry)
    Dialog.load_or_build_orb_line("oh_god_please_dont_throw_me").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Startled)
    Dialog.load_or_build_orb_line("ooo_eye_of_beholder").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Startled)
    Dialog.load_or_build_orb_line("oof").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Closed)
    Dialog.load_or_build_orb_line("ouch").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Closed)
    Dialog.load_or_build_orb_line("vomit").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Closed)
    Dialog.load_or_build_orb_line("tastes_like_ass").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Closed)
    Dialog.load_or_build_orb_line("tastes_like_green").not_nil!.orb_expression.should eq(Dialog::OrbExpression::Neutral)

    tut_conv = Dialog.build_opening_tutorial_conversation
    tut_by_id = tut_conv.lines.index_by(&.effective_id)
    tut_by_id["orb_tutorial1"].orb_expression.should eq(Dialog::OrbExpression::Neutral)
    tut_by_id["orb_tutorial2"].orb_expression.should eq(Dialog::OrbExpression::Angry)
    tut_by_id["orb_tutorial6"].orb_expression.should eq(Dialog::OrbExpression::Angry)
    tut_by_id["orb_tutorial8"].orb_expression.should eq(Dialog::OrbExpression::Angry)

    # 1. Idle `Neutral` cycles 2-frame open boil + 5-frame eyelid blinks (`blink3..5`)
    rng = Random::PCG32.new(90210_u64)
    fsm = Alchemy::PotionOrbExpressionFSM.new
    seen_neutral_paths = Set(String).new
    360.times do
      fsm.step!(1.0_f32 / 60.0_f32, rng: rng)
      seen_neutral_paths << fsm.current_frame_path
    end
    fsm.current_expression.should eq(Dialog::OrbExpression::Neutral)
    fsm.blink_count.should be >= 1
    seen_neutral_paths.includes?("res://textures/potion_orb/potion_orb_eyes_open.png").should be_true
    seen_neutral_paths.includes?("res://textures/potion_orb/potion_orb_blink3.png").should be_true
    seen_neutral_paths.includes?("res://textures/potion_orb/potion_orb_blink5.png").should be_true

    # 2. Held PotionOrb + DialogHandler: Angry scold, Closed vomit/ass-taste, and Startled throw windup!
    handler = DialogHandler.new
    DialogHandler.instance = handler
    begin
      ing_list = IngredientList.new.populate_starter_defaults!
      book = RecipeBook.new.populate_starter_defaults!
      orb = PotionOrb.new
      orb.ingredient_list_override = ing_list
      orb.recipe_book_override = book

      # Feeding Imp's Tail -> `tastes_like_ass` -> `Closed` (`>_<`) wince!
      orb.feed_recipe_ingredient(ing_list.find_spec("imps_tail").not_nil!)
      orb.simulate_step!(0.05_f32)
      orb.current_expression.should eq(Dialog::OrbExpression::Closed)
      orb.current_eyes_texture_path.should contain("potion_orb_closed")

      # Failed brew (`greenleaf` + `spider` on Orb's turn 0) -> `Angry` (`potion_orb_angry1..2`)!
      handler.stop_all!
      handler.reset_spoken_history!
      fail_orb = PotionOrb.new
      fail_orb.ingredient_list_override = ing_list
      fail_orb.recipe_book_override = book
      fail_orb.feed_recipe_ingredient(ing_list.find_spec("greenleaf").not_nil!)
      fail_orb.feed_recipe_ingredient(ing_list.find_spec("spider").not_nil!)
      shake_until_mixed!(fail_orb)
      fail_orb.current_expression.should eq(Dialog::OrbExpression::Angry)
      fail_orb.current_eyes_texture_path.should contain("potion_orb_angry")

      # Spitting up contents (`vomit`) -> immediately transitions to `Closed` (`>_<`)!
      fail_orb.extract_or_dump_contents!
      fail_orb.simulate_step!(0.02_f32)
      fail_orb.current_expression.should eq(Dialog::OrbExpression::Closed)
      fail_orb.current_eyes_texture_path.should contain("potion_orb_closed")

      # Charging throw windup in PlayerHands -> held PotionOrb becomes `Startled`!
      handler.stop_all!
      hands = PlayerHands.new
      held_orb = hands.equip_orb!(Alchemy::HandSide::Left).not_nil!
      held_orb.current_expression.should eq(Dialog::OrbExpression::Neutral)
      hands.begin_throw_charge!(Alchemy::HandSide::Left).should be_true
      hands.advance_throw_charge!(Alchemy::HandSide::Left, 1.15_f32).should eq(1.0_f32)
      held_orb.current_expression.should eq(Dialog::OrbExpression::Startled)
      held_orb.current_eyes_texture_path.should contain("potion_orb_startled")

      # 3. Throwing WorldPotionOrb in the air -> immediately `Startled` in flight, `Closed` on impact (`oof`/`ouch`/`owwie`), and `Neutral` once settled!
      handler.stop_all!
      20.times { handler.step_dialog!(0.05_f32) }
      worb = WorldPotionOrb.new
      worb.seed_launch_velocity!(Godot::Vector3.new(0.0_f32, 3.5_f32, -8.0_f32))
      worb.airborne_startled?.should be_true
      worb.current_expression.should eq(Dialog::OrbExpression::Startled)
      worb.current_eyes_texture_path.should contain("potion_orb_startled")

      worb.simulate_world_step!(0.08_f32)
      worb.current_expression.should eq(Dialog::OrbExpression::Startled)

      # Impact with floor/wall (`3.2 m/s`) -> `oof`/`ouch`/`owwie` + `Closed` wince!
      worb.handle_collision_impact!(3.2_f32)
      worb.current_expression.should eq(Dialog::OrbExpression::Closed)
      worb.current_eyes_texture_path.should contain("potion_orb_closed")

      # Once pain line & wince finish on the ground, returns cleanly to `Neutral`
      handler.stop_all!
      20.times do
        handler.step_dialog!(0.05_f32)
        worb.simulate_world_step!(0.05_f32)
      end
      worb.current_expression.should eq(Dialog::OrbExpression::Neutral)
      (worb.current_eyes_texture_path.includes?("eyes_open") || worb.current_eyes_texture_path.includes?("blink")).should be_true
    ensure
      DialogHandler.instance = nil
    end
  end

  it "plays post-shake dizzy1..3 before potion spit-out, plays thats_a_seed1..3 on any seed pickup, plays congrats on 100% Potionomicon completion, and doubles Potionomicon item size" do
    Dialog::POTION_ORB_CLIPS.size.should eq(37)
    {"dizzy1", "dizzy2", "dizzy3"}.each do |did|
      Dialog.default_orb_expression_for_id(did).should eq(Dialog::OrbExpression::Closed)
    end
    Dialog.default_non_interruptible_id?("congrats").should be_true

    # 2x Potionomicon world & held item dimensions (0.42 -> 0.84m, 120 -> 240px)
    WorldPotionomicon::DEFAULT_WORLD_SIZE.should be_close(0.84_f32, 0.001_f32)
    WorldPotionomicon.new.world_size.should be_close(0.84_f32, 0.001_f32)
    PlayerHands::POTIONOMICON_HUD_ICON_SIZE.should be_close(Alchemy::HandSlot::ICON_SIZE * 2.0_f32, 0.01_f32)

    handler = DialogHandler.new
    DialogHandler.instance = handler
    begin
      ing_list = IngredientList.new.populate_starter_defaults!
      plant_list = PlantList.new.populate_starter_defaults!
      book = RecipeBook.new.populate_starter_defaults!
      journal = Alchemy::DiscoveryJournal.new

      # 1. Empty orb shake never plays dizzy
      orb = PotionOrb.new
      orb.ingredient_list_override = ing_list
      orb.recipe_book_override = book
      orb.journal_override = journal
      orb.set_shake_held(true, manage_mouse_capture: false)
      orb.feed_shake_mouse_delta(140.0_f32, 0.0_f32)
      orb.step_shake_rig!(0.016_f32)
      orb.simulate_step!(0.016_f32)
      orb.set_shake_held(false, manage_mouse_capture: false)
      handler.active_line_for(Dialog::Character::PotionOrb).should be_nil

      # 2. Shaking an orb with ingredients plays dizzy1..3 (`Closed` eyes) right after shaking stops and BEFORE Tab spits out the potion!
      orb.feed_recipe_ingredient(ing_list.find_spec("greenleaf").not_nil!)
      handler.stop_all!
      orb.set_shake_held(true, manage_mouse_capture: false)
      40.times do |i|
        dir = (i % 2 == 0) ? 1.0_f32 : -1.0_f32
        orb.feed_shake_mouse_delta(dir * 52.0_f32, 12.0_f32)
        orb.step_shake_rig!(0.016_f32)
        orb.simulate_step!(0.016_f32)
        handler.step_dialog!(0.016_f32)
      end
      # Release shake clutch before pressing Tab -> dizzy plays even if Wizard simultaneously announces the brewed potion!
      orb.set_shake_held(false, manage_mouse_capture: false)
      orb.simulate_step!(0.016_f32)
      dizzy_line = handler.active_line_for(Dialog::Character::PotionOrb)
      dizzy_line.should_not be_nil
      Dialog::DIZZY_LINE_IDS.includes?(dizzy_line.not_nil!.effective_id).should be_true
      orb.current_expression.should eq(Dialog::OrbExpression::Closed)

      # Pressing Tab (`extract_or_dump_contents!`) immediately preempts dizzy with `vomit` ("Blegh!")!
      orb.extract_or_dump_contents!.should eq("basic_salve")
      handler.active_line_for(Dialog::Character::PotionOrb).try(&.effective_id).should eq("vomit")

      # Also verify stopping mouse motion while still holding Q plays dizzy before releasing Q (without double-firing on release)
      handler.stop_all!
      orb.feed_recipe_ingredient(ing_list.find_spec("honeyfrond").not_nil!)
      handler.stop_all!
      orb.set_shake_held(true, manage_mouse_capture: false)
      6.times do |i|
        dir = (i % 2 == 0) ? 1.0_f32 : -1.0_f32
        orb.feed_shake_mouse_delta(dir * 38.0_f32, 0.0_f32)
        orb.step_shake_rig!(0.016_f32)
        orb.simulate_step!(0.016_f32)
      end
      # Stop moving mouse while holding Q for ~0.45s
      30.times do
        orb.step_shake_rig!(0.016_f32)
        orb.simulate_step!(0.016_f32)
      end
      paused_dizzy = handler.active_line_for(Dialog::Character::PotionOrb)
      paused_dizzy.should_not be_nil
      paused_id = paused_dizzy.not_nil!.effective_id
      Dialog::DIZZY_LINE_IDS.includes?(paused_id).should be_true
      paused_id.should_not eq(dizzy_line.not_nil!.effective_id)
      orb.set_shake_held(false, manage_mouse_capture: false)
      handler.active_line_for(Dialog::Character::PotionOrb).try(&.effective_id).should eq(paused_id)
      orb.extract_or_dump_contents!

      # 3. Picking up ANY seed plays `thats_a_seed1` ("...put it into a pot...") first, then `thats_a_seed2` and `thats_a_seed3`!
      handler.stop_all!
      handler.reset_spoken_history!
      hands = PlayerHands.new
      hands.journal_override = journal
      hands.equip_orb!(Alchemy::HandSide::Left)

      seed_order = [
        {"greenleaf_seed", "thats_a_seed1"},
        {"honeyfrond_seed", "thats_a_seed2"},
        {"babydrake", "thats_a_seed3"},
      ]
      seed_order.each do |(sid, expected_line)|
        pspec = plant_list.find_spec_by_seed_id(sid).not_nil!
        hands.equip_seed!(Alchemy::HandSide::Right, pspec).should be_true
        spoken = handler.active_line_for(Dialog::Character::PotionOrb)
        spoken.should_not be_nil
        spoken.not_nil!.effective_id.should eq(expected_line)
        hands.right_slot.clear_item!
        handler.stop_all!
      end

      # `demonseed` pickup after long-idle cooldown also triggers a seed line
      handler.advance_dialog_clock!(160.0_f32)
      demon_pspec = plant_list.find_spec_by_seed_id("demonseed").not_nil!
      hands.equip_seed!(Alchemy::HandSide::Right, demon_pspec).should be_true
      dseed_line = handler.active_line_for(Dialog::Character::PotionOrb)
      dseed_line.should_not be_nil
      Dialog::SEED_PICKUP_LINE_IDS.includes?(dseed_line.not_nil!.effective_id).should be_true

      # 4. Discovering every entry in the Potionomicon triggers `congrats` once (non-interruptibly, even over Wizard boasts!)
      handler.stop_all!
      journal.reset!
      all_ids = Alchemy::DiscoveryJournal.required_catalog_ids(ing_list, plant_list).to_a
      all_ids.size.should eq(ing_list.ingredients.size + plant_list.plants.size)

      all_ids[0...-1].each do |cid|
        journal.discover!(cid, ing_list, notify: true, plant_list: plant_list)
      end
      journal.completed?(ing_list, plant_list).should be_false
      journal.congrats_announced?.should be_false
      handler.has_said_line?("congrats").should be_false

      # Simulate Wizard announcing the final brewed potion right as the final Potionomicon entry unlocks!
      Dialog::WizardVoices.trigger_substance_brewed!(all_ids.last, true, handler: handler)
      journal.discover!(all_ids.last, ing_list, notify: true, plant_list: plant_list).should_not be_nil
      journal.completed?(ing_list, plant_list).should be_true
      journal.congrats_announced?.should be_true
      congrats_active = handler.active_line_for(Dialog::Character::PotionOrb)
      congrats_active.should_not be_nil
      congrats_active.not_nil!.effective_id.should eq("congrats")
      congrats_active.not_nil!.caption.should contain("filled out the entire Potionomicon")
    ensure
      DialogHandler.instance = nil
    end
  end

  it "burns cobwebs within a tight 1.25m radius for fire-effect potions, supports persistent and live tutorial skipping, and runs multi-frame startup shader warmup across all 11 shaders" do
    # 1. Fire-effect potions burn cobwebs within 1.25m (vs Bombshine's 4.25m), while non-fire potions do not
    Alchemy::FIRE_COBWEB_BURN_RADIUS.should be_close(1.25_f32, 0.01_f32)
    fire_ids = [
      "heartburn_hooch", "essence_of_imp", "essence_of_hell", "demon_spit",
      "potion_of_hot_ass", "thermonuclear_colon", "pants_on_fire",
      "devils_hot_sauce", "buffalo_brimstone", "dragon_bile_bourbon",
      "hellfire_gargle", "satans_maple_syrup", "brunch_of_the_damned", "hair_of_the_hellhound",
    ]
    fire_ids.each do |fid|
      Alchemy.effect_profile_for_potion(fid).spawns_fire.should be_true
    end
    {"basic_salve", "troll_sweat", "meadow_mead", "liquid_sunshine", "hush_syrup"}.each do |nfid|
      Alchemy.effect_profile_for_potion(nfid).spawns_fire.should be_false
    end

    mgr = SpiderWebManager.new
    mgr.seed_rng!(777_u64)
    near_geom = Alchemy::WebSlotGeometry.new(
      slot_key: "near_web",
      slot_name: "web_position_near",
      center: Godot::Vector3.new(0.0_f32, 1.5_f32, 0.0_f32),
      normal: Godot::Vector3::BACK,
      half_width: 0.75_f32,
      half_height: 0.75_f32
    )
    far_geom = Alchemy::WebSlotGeometry.new(
      slot_key: "far_web",
      slot_name: "web_position_far",
      center: Godot::Vector3.new(3.4_f32, 1.5_f32, 0.0_f32),
      normal: Godot::Vector3::BACK,
      half_width: 0.75_f32,
      half_height: 0.75_f32
    )
    mgr.register_slot_geometry!(near_geom).should be_true
    mgr.register_slot_geometry!(far_geom).should be_true
    near_web = mgr.spawn_web_on_slot!(SpiderWebManager::RegisteredSlot.new(near_geom))
    far_web = mgr.spawn_web_on_slot!(SpiderWebManager::RegisteredSlot.new(far_geom))
    mgr.active_web_count.should eq(2)

    fire_prof = Alchemy.effect_profile_for_potion("heartburn_hooch")
    mgr.burn_webs_at!(Godot::Vector3.new(0.55_f32, 1.5_f32, 0.25_f32), Alchemy::FIRE_COBWEB_BURN_RADIUS, fire_prof)
    near_web.burning?.should be_true
    near_web.harvested?.should be_true
    far_web.burning?.should be_false
    far_web.harvested?.should be_false
    mgr.active_web_count.should eq(1)

    near_web.step_burn!(0.40_f32).should be_false
    near_web.burn_progress.should be > 0.40_f32
    near_web.step_burn!(0.60_f32).should be_true
    near_web.burn_progress.should eq(1.0_f32)
    near_web.burning?.should be_false

    # 2. Persistent `GameSettings.skip_tutorial` + live `OpeningCutsceneController` skip (instant & 0.5s Backspace hold)
    GameSettings.reset_defaults!
    GameSettings.skip_tutorial.should be_false
    GameSettings.skip_tutorial = true
    ini_text = GameSettings.to_ini
    ini_text.should contain("[gameplay]")
    ini_text.should contain("skip_tutorial=true")
    GameSettings.reset_defaults!
    GameSettings.skip_tutorial.should be_false
    GameSettings.load_from_ini!(ini_text)
    GameSettings.skip_tutorial.should be_true
    GameSettings.reset_defaults!

    handler = DialogHandler.new
    DialogHandler.instance = handler
    begin
      hands = PlayerHands.new
      ctrl = OpeningCutsceneController.new
      ctrl.hands_override = hands
      ctrl.dialog_override = handler

      # Direct skip at game start (`Skip Tutorial: ON`)
      ctrl.skip_cutscene!.should be_true
      ctrl.completed?.should be_true
      ctrl.eye_openness.should eq(1.0_f32)
      ctrl.stand_progress.should eq(1.0_f32)
      hands.left_slot.holds_orb?.should be_true
      hands.tutorial_gate_policy.active.should be_false

      # Mid-tutorial `Hold [Backspace]` (`0.50s`) skip during FloorWakeup
      hands2 = PlayerHands.new
      ctrl2 = OpeningCutsceneController.new
      ctrl2.hands_override = hands2
      ctrl2.dialog_override = handler
      ctrl2.start_cutscene!.should be_true
      ctrl2.stage.should eq(Cutscene::Stage::FloorWakeup)
      hands2.tutorial_gate_policy.active.should be_true

      4.times { ctrl2.advance_skip_hold!(0.05_f32, true).should be_false }
      ctrl2.skip_hold_progress.should be_close(0.40_f32, 0.02_f32)
      ctrl2.active?.should be_true
      5.times { ctrl2.advance_skip_hold!(0.05_f32, true).should be_false }
      ctrl2.advance_skip_hold!(0.05_f32, true).should be_true
      ctrl2.completed?.should be_true
      ctrl2.eye_openness.should eq(1.0_f32)
      hands2.left_slot.holds_orb?.should be_true
      hands2.tutorial_gate_policy.active.should be_false
      handler.in_conversation?.should be_false
    ensure
      DialogHandler.instance = nil
    end

    # 3. `ShaderWarmupScreen` covers all 11 project `.gdshader` files and steps Frame 1 -> Stages 1..10 -> 2 flush frames -> fade-out
    ShaderWarmupScreen::ALL_SHADER_PATHS.size.should eq(11)
    ShaderWarmupScreen::ALL_SHADER_PATHS.each do |spath|
      File.exists?(spath.lchop("res://")).should be_true
    end

    ShaderWarmupScreen.reset_warmed_up!
    warmup = ShaderWarmupScreen.new
    warmup.start_warmup!
    warmup.warmup_running?.should be_true
    warmup.progress.should eq(0.0_f32)

    # Frame 1 presents the UI at 0% before starting stage 1
    warmup.step_warmup!(0.016_f32).should eq(0.0_f32)
    warmup.current_stage.should eq(0)

    prev_prog = 0.0_f32
    ShaderWarmupScreen::TOTAL_STEP_UNITS.times do
      p = warmup.step_warmup!(0.016_f32)
      p.should be > prev_prog
      prev_prog = p
    end
    warmup.progress.should eq(1.0_f32)
    warmup.completed?.should be_true
    warmup.fading_out?.should be_true
    ShaderWarmupScreen.warmed_up?.should be_true
    warmup.compiled_shader_paths.sort.should eq(ShaderWarmupScreen::ALL_SHADER_PATHS.sort)

    10.times { warmup.step_warmup!(0.05_f32) }
    warmup.fading_out?.should be_false
    warmup.fade_alpha.should eq(0.0_f32)
    ShaderWarmupScreen.reset_warmed_up!
  end
end
