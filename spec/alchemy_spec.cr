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
      "IngredientDef",
      "IngredientList",
      "RecipeBook",
      "WorldIngredient",
      "WorldPotionOrb",
      "PlayerHands",
      "RecipeFlowchartPanel",
    ].each do |cls|
      Godot::ClassRegistry.find(cls).should_not be_nil
    end
  end

  it "defines only the exact approved starter ingredients (and no demonweed_paste)" do
    list = IngredientList.new.populate_starter_defaults!
    ids = list.ingredients.map(&.normalized_id)
    ids.should eq([
      "greenleaf",
      "redshroom",
      "demonweed",
      "greenleaf_paste",
      "redshroom_paste",
      "basic_salve",
      "concentrated_salve",
      "failed_brew",
    ])
    ids.should_not contain("demonweed_paste")

    fgd_ids = list.ingredients.select(&.generate_fgd_entity).map(&.normalized_id)
    fgd_ids.should eq([
      "greenleaf",
      "redshroom",
      "demonweed",
      "greenleaf_paste",
      "redshroom_paste",
      "basic_salve",
      "concentrated_salve",
      "failed_brew",
    ])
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

  it "evaluates Redshroom Paste, Demonweed EXPLODE reaction, and Failed Brew fallback" do
    ing_list = IngredientList.new.populate_starter_defaults!
    book = RecipeBook.new.populate_starter_defaults!
    redshroom = ing_list.find_spec("redshroom").not_nil!
    demonweed = ing_list.find_spec("demonweed").not_nil!

    # Redshroom + Redshroom -> Redshroom Paste
    orb = PotionOrb.new
    orb.ingredient_list_override = ing_list
    orb.recipe_book_override = book
    orb.feed_recipe_ingredient(redshroom)
    orb.feed_recipe_ingredient(redshroom)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("redshroom_paste")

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

    # Unmatched combination (Redshroom + Demonweed) -> Failed Brew
    orb.feed_recipe_ingredient(redshroom)
    orb.feed_recipe_ingredient(demonweed)
    shake_until_mixed!(orb)
    orb.current_substance_id.should eq("failed_brew")
    orb.liquid_color.r.should be_close(ing_list.failed_spec.color.r, 0.01)
  end

  it "supports direct anonymous MIX -> MIX chaining across sequential shakes" do
    nodes = [
      Alchemy::RecipeNodeSpec.new("n_g", "ingredient", "greenleaf"),
      Alchemy::RecipeNodeSpec.new("n_r", "ingredient", "redshroom"),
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

    out1 = custom_book.evaluate_mix(nil, ["greenleaf", "redshroom"])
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
end
