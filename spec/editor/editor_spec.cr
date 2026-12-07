require "spec"
require "lapis"

include Lapis::Test

test_suite "Nodes" do
  test "MainNode, SUCC, solvin-trenchbroom, and Alchemy classes register in ClassDB" do
    [
      "MainNode",
      "SUCC",
      "SUCCCamera",
      "SUCCConfig",
      "WorldSpawn",
      "Illusion",
      "Level",
      "Areas",
      "PlayerSpawn",
      "Trigger",
      "Interactable",
      "InteractButton",
      "PotionOrb",
      "IngredientDef",
      "IngredientList",
      "RecipeBook",
      "WorldIngredient",
      "WorldPotionOrb",
      "PlayerHands",
      "RecipeFlowchartPanel",
    ].each do |cls_name|
      assert_true Godot::ClassDB.class_exists(cls_name), "Expected #{cls_name} to be registered in ClassDB"
    end
  end

  test "MainNode signal reflection in CrystalScript" do
    script = Godot.create(Godot::CrystalScript)
    assert_not_nil script, "CrystalScript instance should be created"
    if sc = script
      sc.script_class_name = "MainNode"
      sc.sync_class_metadata
      assert_true sc.has_script_signal("initialized"), "Script should have 'initialized' signal"
    end
  end

  test "IngredientList#sync_fgd_ingredients! replaces metadata/ingredient == true FGD entries while preserving non-ingredients" do
    sync_script = Godot::ResourceLoader.load("res://scripts/fgd_ingredient_sync.gd")
    assert_false sync_script.pointer.null?, "FGDIngredientSync script should load"

    raw_obj = sync_script.call_obj("create_test_fgd_fixture")
    assert_not_nil raw_obj, "Should instantiate test FuncGodotFGDFile fixture"

    if obj = raw_obj
      fgd = Godot::Resource.new(obj.pointer)
      list = IngredientList.create
      list.populate_starter_defaults!
      res = list.sync_fgd_ingredients!(fgd_override: fgd, save_to_disk: false, export_trenchbroom_fgd: false)

      assert_true res[:ok], "Expected sync_fgd_ingredients! to succeed: #{res[:error]}"
      assert_eq res[:removed], 2, "Expected 2 stale ingredient entities to be removed"
      assert_eq res[:added], 8, "Expected all 8 ingredients & byproducts to be added as FGD entities"
      assert_eq res[:total], 9, "Expected 1 preserved potion_orb + 8 synced ingredient/byproduct entities"

      info = sync_script.call("inspect_fgd_fixture", fgd).as_dict
      tagged_count = info["ingredient_tagged"].as_a.size
      assert_eq tagged_count, 8, "Expected 8 entities with get_meta('ingredient') == true"
    end

    # Verify all 7 sprites in `res://textures/ingredients/` load directly as 256x256 textures
    master = IngredientList.load_master(reload: true)
    ["greenleaf", "redshroom", "demonweed", "greenleaf_paste", "redshroom_paste", "basic_salve", "concentrated_salve"].each do |id|
      ing_def = master.find(id)
      assert_not_nil ing_def, "Master list must contain #{id}"
      if idef = ing_def
        tex = idef.effective_texture
        assert_not_nil tex, "Ingredient #{id} must resolve effective_texture"
        if t = tex
          assert_eq t.get_width, 256_i64, "Expected #{id} to load 256x256 PNG from res://textures/ingredients/#{id}.png"
        end
      end
    end
  end

  test "RecipeFlowchartPanel loads GraphEdit, auto-grows MIX input ports, and trims ports on delete" do
    panel = Godot.create(RecipeFlowchartPanel)
    assert_not_nil panel, "RecipeFlowchartPanel should instantiate"
    if p = panel
      p.autosave_disabled = true
      p._ready

      assert_eq p.graph_node_count, 15, "Starter RecipeBook should populate 15 GraphNodes"
      assert_eq p.graph_connection_count, 14, "Starter RecipeBook should populate 14 GraphEdit connections"

      # `mix_greenleaf_paste` starts with 2 connected inputs (ports 0, 1) -> `input_count == 3` (1 spare slot `In 3` at port 2)
      mix_before = p.node_spec_for("mix_greenleaf_paste")
      assert_not_nil mix_before, "mix_greenleaf_paste should exist in live_nodes"
      if mb = mix_before
        assert_eq mb.input_count, 3, "2-input MIX node should expose 3 slots (2 connected + 1 spare)"
      end

      # Spawn a new ingredient node and connect it into port 2 (`In 3`) -> MIX should auto-grow to 4 slots (`In 4` open)!
      extra_id = p.spawn_ingredient_for_test!("redshroom")
      p.connect_ports_for_test!(extra_id, 0, "mix_greenleaf_paste", 2)

      mix_grown = p.node_spec_for("mix_greenleaf_paste")
      if mg = mix_grown
        assert_eq mg.input_count, 4, "Connecting port 2 should auto-grow MIX node to 4 slots"
      end
      assert_eq p.graph_connection_count, 15, "Connection count should increase to 15"

      # Delete the extra ingredient node -> disconnects wire and trims MIX node back down to 3 slots!
      p.select_and_delete_node_for_test!(extra_id)
      mix_trimmed = p.node_spec_for("mix_greenleaf_paste")
      if mt = mix_trimmed
        assert_eq mt.input_count, 3, "Deleting connected node should trim MIX node back to 3 slots"
      end
      assert_eq p.graph_connection_count, 14, "Connection count should return to 14"

      p.free
    end
  end

  test "PlayerHands, PotionOrb, and WorldItems execute drag-to-orb and staged shaking live in Godot" do
    w_ing = Godot.create(WorldIngredient)
    assert_not_nil w_ing, "WorldIngredient should instantiate"
    if wi = w_ing
      wi.set_freeze_enabled(true) # simulate editor-baked freeze = true in built level .tscn
      wi.ingredient_id = "concentrated_salve"
      wi._ready
      assert_eq wi.get_collision_layer, 24_u32, "WorldIngredient should use Item (8) | Interactable (16) layers"
      assert_false wi.is_freeze_enabled, "WorldIngredient must unfreeze automatically at runtime"
      wi.free
    end

    dummy_player = Godot.create(Godot::Node3D)
    root.add_child(dummy_player)

    hands = Godot.create(PlayerHands)
    assert_not_nil hands, "PlayerHands should instantiate"
    if h = hands
      dummy_player.add_child(h)
      assert_true h.left_slot.empty?, "Player Left Hand must start empty"
      assert_true h.right_slot.empty?, "Player Right Hand must start empty"

      vp = h.get_viewport_rect.size
      vp = Godot::Vector2.new(1152.0_f32, 648.0_f32) if vp.x < 100.0_f32 || vp.y < 100.0_f32

      orb = h.equip_orb!(Alchemy::HandSide::Right)
      assert_not_nil orb, "Should equip PotionOrb into Right Hand"
      if o = orb
        assert_true o.is_visible_in_tree, "Held PotionOrb must be visible in SceneTree"
        assert_true o.get_size.x > 200.0_f32 && o.get_size.y > 200.0_f32, "Held PotionOrb must fill full viewport rect (got #{o.get_size})"
        if holder = o.orb_holder_control
          grect = holder.get_global_rect
          assert_true grect.position.x >= 0.0_f32 && grect.position.y >= 0.0_f32, "Held OrbHolder must be positioned on-screen (got #{grect})"
          assert_true (grect.size.x - 378.0_f32).abs < 1.0_f32 && (grect.size.y - 278.0_f32).abs < 1.0_f32, "Held OrbHolder must be 378x278 (got #{grect.size})"
        end
        if subvp = o.orb_subviewport
          assert_eq subvp.get_size.x, 189_i32, "OrbViewport width must remain 189"
          assert_eq subvp.get_size.y, 139_i32, "OrbViewport height must remain 139"
        end
      end

      # Equip Greenleaf in Left Hand; drag slightly away from Right Hand's orb -> NOT consumed!
      assert_true h.equip_ingredient_id!(Alchemy::HandSide::Left, "greenleaf"), "Should equip greenleaf in Left Hand"
      assert_true h.begin_use!(Alchemy::HandSide::Left)
      h.feed_use_mouse_delta!(Alchemy::HandSide::Left, 40.0_f32, -25.0_f32, vp)
      assert_false h.end_use!(Alchemy::HandSide::Left, vp), "Releasing Q away from orb must NOT consume ingredient"
      assert_true h.left_slot.holds_ingredient?, "Greenleaf must remain in Left Hand"

      # Now drag Greenleaf across to Right Hand's PotionOrb and release Q -> CONSUMED!
      if o = orb
        drop_rect = o.screen_drop_rect(vp)
        drop_center = drop_rect.position + drop_rect.size * 0.5_f32
        card_center = h.left_slot.current_card_center(vp)
        delta_to_orb = drop_center - card_center

        assert_true h.begin_use!(Alchemy::HandSide::Left)
        h.feed_use_mouse_delta!(Alchemy::HandSide::Left, delta_to_orb.x, delta_to_orb.y, vp)
        assert_true h.end_use!(Alchemy::HandSide::Left, vp), "Releasing Q over orb must consume Greenleaf"
        assert_true h.left_slot.empty?, "Left Hand should now be empty"

        # Shake 1: Greenleaf -> Basic Salve
        o.shake_orb(1.6_f32)
        120.times { o.simulate_step!(1.0_f32 / 60.0_f32) }
        assert_eq o.current_substance_id, "basic_salve", "First shake of 1 Greenleaf must produce basic_salve"

        # Feed 2nd Greenleaf and Shake 2: Basic Salve + Greenleaf -> Concentrated Salve
        assert_true o.feed_recipe_ingredient_id("greenleaf")
        o.shake_orb(1.6_f32)
        120.times { o.simulate_step!(1.0_f32 / 60.0_f32) }
        assert_eq o.current_substance_id, "concentrated_salve", "Second shake (+ Greenleaf) must produce concentrated_salve"

        # Verify WorldPotionOrb live SubViewport (189x139) + ShaderMaterial + physical bounce sloshing!
        w_orb = Godot.create(WorldPotionOrb)
        assert_not_nil w_orb, "WorldPotionOrb should instantiate"
        if wo = w_orb
          root.add_child(wo)
          wo.apply_snapshot!(o.export_snapshot(extra_agitation: 0.25_f32))
          wvp = wo.world_orb_viewport
          assert_not_nil wvp, "WorldPotionOrb must create WorldOrbViewport SubViewport"
          if sub = wvp
            assert_eq sub.get_size.x, 189_i32, "WorldOrbViewport width must match held orb (189)"
            assert_eq sub.get_size.y, 139_i32, "WorldOrbViewport height must match held orb (139)"
            assert_true sub.has_transparent_background, "WorldOrbViewport must use transparent background"
          end
          assert_not_nil wo.world_shader_material, "WorldPotionOrb must create potion_orb.gdshader ShaderMaterial"
          slosh_snap = wo.simulate_world_step!(1.0_f32 / 60.0_f32, horiz_dv: 4.5_f32, vert_dv: -5.0_f32, roll_rate: 3.5_f32)
          assert_true slosh_snap.fill_amount > 0.15_f32, "WorldPotionOrb liquid fill must remain visible"
          assert_true wo.live_liquid_state.wobble_tilt.abs > 0.005_f32, "WorldPotionOrb liquid must physically slosh on bounce"
          wo.free
        end

        # Secondary Use (`R` on Right Hand) while Left Hand is EMPTY: pours `concentrated_salve` into Left Hand!
        assert_true h.left_slot.empty?, "Left Hand should be empty before pouring"
        assert_true h.trigger_secondary_use!(Alchemy::HandSide::Right)
        assert_nil o.current_substance_id, "Orb should be empty after pouring into empty hand"
        assert_true h.left_slot.holds_ingredient?, "Left Hand should now hold poured potion result"
        assert_eq h.left_slot.ingredient.try(&.id), "concentrated_salve", "Left Hand must receive concentrated_salve"

        # Simultaneous 2x Greenleaf + 1 Shake -> Greenleaf Paste while Left Hand holds `concentrated_salve`
        assert_true o.feed_recipe_ingredient_id("greenleaf")
        assert_true o.feed_recipe_ingredient_id("greenleaf")
        o.shake_orb(1.6_f32)
        120.times { o.simulate_step!(1.0_f32 / 60.0_f32) }
        assert_eq o.current_substance_id, "greenleaf_paste", "Simultaneous 2x Greenleaf shake must produce greenleaf_paste"

        # Secondary Use (`R` on Right Hand) while BOTH hands are FULL: spawns `greenleaf_paste` on ground at player's feet!
        assert_true h.trigger_secondary_use!(Alchemy::HandSide::Right)
        assert_nil o.current_substance_id, "Orb should be empty after dumping at feet"
        assert_eq h.left_slot.ingredient.try(&.id), "concentrated_salve", "Left Hand item must remain untouched"
        dumped_world = h.last_dumped_world_item
        assert_not_nil dumped_world, "Full-hand dump must spawn physical WorldIngredient at player's feet"
        if dw = dumped_world
          assert_eq dw.ingredient_id, "greenleaf_paste", "Spawned world item at feet must be greenleaf_paste"
          dw.free
        end

        # Feed 2x Demonweed + Shake -> EXPLODE!
        assert_true o.feed_recipe_ingredient_id("demonweed")
        assert_true o.feed_recipe_ingredient_id("demonweed")
        o.shake_orb(1.6_f32)
        120.times { o.simulate_step!(1.0_f32 / 60.0_f32) }
        assert_eq o.last_reaction, Alchemy::ReactionKind::Explode, "2x Demonweed shake must trigger EXPLODE reaction"
        assert_nil o.current_substance_id, "Exploded orb should clear its contents"
        # Also verify docking into Left Hand stays strictly on-screen!
        o.dock_in_hand!(Alchemy::HandSide::Left)
        if holder = o.orb_holder_control
          lrect = holder.get_global_rect
          assert_true lrect.position.x >= 0.0_f32 && lrect.position.y >= 0.0_f32, "Left-hand OrbHolder must be positioned on-screen (got #{lrect})"
        end
      end

      h.free
    end
    dummy_player.free
  end
end

describe "In-Editor Test Suite" do
  it "registers in-editor test suites with Lapis::Test" do
    Registry.for_category("Nodes").should_not be_empty
  end
end
