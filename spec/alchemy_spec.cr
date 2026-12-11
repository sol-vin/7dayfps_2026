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
      "PlantDef",
      "PlantList",
      "WorldSeed",
      "PlantYieldSlot",
      "PlantPot",
    ].each do |cls|
      Godot::ClassRegistry.find(cls).should_not be_nil
    end
    PotionDef.godot_parent_class_name.should eq("IngredientDef")
  end

  it "defines only the exact approved starter ingredients (with Skullcap & new ingredients, and no Redshroom or demonweed_paste)" do
    list = IngredientList.new.populate_starter_defaults!
    ids = list.ingredients.map(&.normalized_id)
    expected_ids = [
      "greenleaf",
      "demonweed",
      "skullcap",
      "greenleaf_paste",
      "skullcap_paste",
      "honeyfrond",
      "honeyfrond_paste",
      "imps_tail",
      "eye_of_beholding",
      "essence_of_imp",
      "essence_of_gaze",
      "essence_of_hell",
      "basic_salve",
      "concentrated_salve",
      "failed_brew",
      "super_concetrated_salve",
      "bombshine",
      "spider",
      "mandrake",
    ]
    ids.should eq(expected_ids)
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
    fgd_ids.should eq(expected_ids)
  end

  it "registers 2-layer FlaskDef profiles in FlaskList and binds PotionDef subclasses to their registered flask_id" do
    flask_list = FlaskList.new.populate_starter_defaults!
    flask_list.flasks.map(&.normalized_id).should eq(["test_tube", "round_flask", "beaker", "triangle_flask"])
    tt = flask_list.find("test_tube").not_nil!
    tt.effective_front_path.should eq("res://textures/potions/test_tube/front.png")
    tt.effective_mask_path.should eq("res://textures/potions/test_tube/liquid_mask.png")

    # Legacy `"small_round_flask"` ID resolves seamlessly via canonical alias to `"round_flask"`
    flask_list.find("small_round_flask").not_nil!.normalized_id.should eq("round_flask")

    list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!

    # Required PotionDef & flask_id mappings:
    # Basic Salve -> Test Tube, Concentrated Salve -> Test Tube, Failed Brew -> Test Tube
    # Super Concentrated Salve -> Round Flask, Boomshine -> Round Flask
    {
      "basic_salve"             => "test_tube",
      "concentrated_salve"      => "test_tube",
      "failed_brew"             => "test_tube",
      "super_concetrated_salve" => "round_flask",
      "bombshine"               => "round_flask",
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

    # Raw ingredients, pastes, essences, spider, and mandrake remain non-potion IngredientDef items (seeds removed)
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
      "essence_of_imp",
      "essence_of_gaze",
      "essence_of_hell",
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

    # Verify Super Concentrated Salve recipe: Concentrated Salve + Greenleaf Paste -> Mix -> super_concetrated_salve
    super_out = book.evaluate_mix("concentrated_salve", ["greenleaf_paste"])
    super_out.kind.should eq(Alchemy::MixOutcomeKind::Substance)
    super_out.substance_id.should eq("super_concetrated_salve")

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
    ov.ingredient_list_override = ing_list
    ov.is_open?.should be_true
    ov.held_side.should eq(Alchemy::HandSide::Left)
    ov.spread_index.should eq(0)

    # All entries start greyed-out & hidden ("???") before discovery
    p0_locked = ov.page_display_data(0)
    p0_locked[:discovered].should be_false
    p0_locked[:title].should eq("???")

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

    # Page 0 now reveals Greenleaf's real name and description!
    p0_unlocked = ov.page_display_data(0)
    p0_unlocked[:discovered].should be_true
    p0_unlocked[:title].should eq("Greenleaf")
    p0_unlocked[:description].should contain("herb")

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
        "skullcap"         => "tastes_like_red",
        "spider"           => "tastes_like_spiders",
        "demonweed"        => "tastes_like_brown",
        "basic_salve"      => "tastes_like_grape",
        "greenleaf_paste"  => "tastes_like_paste",
        "honeyfrond_paste" => "tastes_like_paste",
        "skullcap_paste"   => "tastes_like_mint",
        "mandrake"         => "tastes_like_diapers",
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

      # 2. Opposite-hand pickup lines (`ooo_greenleaf`, `ooo_honeyfrond`, `ugh_skullcap`)
      handler.stop_all!
      hands_no_orb = PlayerHands.new
      hands_no_orb.equip_ingredient!(Alchemy::HandSide::Left, ing_list.find_spec("greenleaf").not_nil!).should be_true
      handler.speaking?.should be_false # Orb is NOT held in opposite hand!

      expected_pickup_lines = {
        "greenleaf"  => "ooo_greenleaf",
        "honeyfrond" => "ooo_honeyfrond",
        "skullcap"   => "ugh_skullcap",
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

      # Single-ingredient failed brew (`spider` alone -> `failed_brew`) never says "mix those two things"
      20.times do
        handler.stop_all!
        single_fail = PotionOrb.new
        single_fail.ingredient_list_override = ing_list
        single_fail.recipe_book_override = book
        single_fail.feed_recipe_ingredient(ing_list.find_spec("spider").not_nil!)
        shake_until_mixed!(single_fail)
        single_fail.current_substance_id.should eq("failed_brew")
        single_fail.last_dialog_line_id.should_not eq("why_would_you_mix_those_two_things")
        failed_ids.includes?(single_fail.last_dialog_line_id).should be_true
      end

      # 4. Thrown `WorldPotionOrb` surface hits play `oof` / `owwie` / `ouch` spatially with bounce cooldown
      handler.stop_all!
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

      # 2. Repeated Greenleaf pickups right afterward are suppressed (even when idle!)
      5.times do
        h_rep = PlayerHands.new
        h_rep.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
        h_rep.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
        handler.speaking?.should be_false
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

      # 4. If cooldown elapses (80s, < 2x cooldown 150s) with 0 skipped triggers yet, it skips 2 pickups before repeating on the 3rd
      handler.advance_dialog_clock!(80.0_f32)
      2.times do
        h_skip = PlayerHands.new
        h_skip.equip_orb!(Alchemy::HandSide::Right).should_not be_nil
        h_skip.equip_ingredient!(Alchemy::HandSide::Left, greenleaf).should be_true
        handler.speaking?.should be_false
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
end
