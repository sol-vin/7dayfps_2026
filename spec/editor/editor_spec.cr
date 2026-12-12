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
      "MainMenuScene",
      "GameMenuOverlay",
      "PauseMenuController",
      "MenuCameraRig",
      "CreditsScene",
      "SfxManager",
      "PlantDef",
      "PlantList",
      "WorldSeed",
      "PlantYieldSlot",
      "PlantPot",
    ].each do |cls_name|
      assert_true Godot::ClassDB.class_exists(cls_name), "Expected #{cls_name} to be registered in ClassDB"
    end
    assert_eq Godot::ClassDB.get_parent_class("PotionDef"), "IngredientDef", "PotionDef must inherit IngredientDef in ClassDB"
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
      assert_eq res[:added], 74, "Expected all 74 starter ingredients, pastes & potions to be added as FGD entities"
      assert_eq res[:total], 75, "Expected 1 preserved potion_orb + 74 synced ingredient/potion entities"

      info = sync_script.call("inspect_fgd_fixture", fgd).as_dict
      tagged_count = info["ingredient_tagged"].as_a.size
      assert_eq tagged_count, 74, "Expected 74 entities with get_meta('ingredient') == true"
    end

    # 1. Raw flat ingredients & pastes in `res://textures/ingredients/` load directly with valid dimensions (essences converted to Potions!)
    master = IngredientList.load_master(reload: true)
    assert_nil master.find("redshroom"), "Removed redshroom must not exist in master list"
    assert_nil master.find("redshroom_paste"), "Removed redshroom_paste must not exist in master list"
    assert_nil master.find("greenleaf_seed"), "Removed greenleaf_seed must not exist in IngredientList"
    assert_nil master.find("demonseed"), "Removed demonseed must not exist in IngredientList"
    assert_nil master.find("honeyfrond_seed"), "Removed honeyfrond_seed must not exist in IngredientList"
    assert_nil master.find("babydrake"), "Removed babydrake must not exist in IngredientList"
    assert_nil master.find("mother_natures_breath"), "Removed mother_natures_breath must not exist in IngredientList"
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
      "mandrake",
    ].each do |id|
      ing_def = master.find(id)
      assert_not_nil ing_def, "Master list must contain #{id}"
      if idef = ing_def
        assert_false idef.potion?, "Raw ingredient/paste #{id} must have potion? == false"
        assert_false idef.is_a?(PotionDef), "Raw ingredient/paste #{id} must not be a PotionDef"
        assert_false idef.flask_potion?, "Raw ingredient/paste #{id} must not be marked as a flask potion"
        tex = idef.effective_texture
        assert_not_nil tex, "Ingredient #{id} must resolve effective_texture"
        if t = tex
          assert_true t.get_width >= 64_i64 && t.get_height >= 64_i64, "Expected #{id} to load non-empty PNG from res://textures/ingredients/#{id}.png (got #{t.get_width}x#{t.get_height})"
        end
      end
    end

    # 2. Verify 2-layer orb & all 4 master_flasks.tres FlaskDef entries (with legacy back.png deleted)!
    assert_false Godot::FileAccess.file_exists("res://textures/potion_orb/back.png"), "Legacy potion_orb/back.png must be deleted"
    assert_true Godot::FileAccess.file_exists("res://textures/potion_orb/potion_orb.png"), "New 272x246 potion_orb.png must exist"
    assert_true(
      Godot::FileAccess.file_exists("res://textures/potion_orb/liquid_mask.png") ||
      Godot::FileAccess.file_exists("res://textures/potion_orb/orb_mask.png"),
      "PotionOrb liquid_mask.png (or orb_mask.png) must exist"
    )
    assert_false Godot::FileAccess.file_exists("res://textures/potions/test_tube/back.png"), "Legacy test_tube/back.png must be deleted"
    assert_false Godot::FileAccess.file_exists("res://textures/potions/small_round_flask/front.png"), "Replaced small_round_flask folder must be deleted"
    master_flasks = FlaskList.load_master(reload: true)
    ["test_tube", "round_flask", "beaker", "triangle_flask"].each do |fid|
      assert_not_nil master_flasks.find(fid), "master_flasks.tres must register #{fid} FlaskDef"
    end
    assert_not_nil master_flasks.find("small_round_flask"), "small_round_flask alias must resolve to round_flask"

    expected_flasks = {
      "essence_of_imp"          => "test_tube",
      "essence_of_gaze"         => "triangle_flask",
      "essence_of_hell"         => "round_flask",
      "basic_salve"             => "test_tube",
      "concentrated_salve"      => "test_tube",
      "super_concetrated_salve" => "round_flask",
      "bombshine"               => "round_flask",
      "failed_brew"             => "test_tube",
      "potion_of_hot_ass"       => "beaker",
      "potion_of_the_third_eye" => "beaker",
      "thermonuclear_colon"     => "round_flask",
      "satans_maple_syrup"      => "beaker",
      "abyssal_hangover"        => "triangle_flask",
    }
    expected_flasks.each do |pid, expected_folder|
      pdef = master.find(pid)
      assert_not_nil pdef, "Master list must contain potion #{pid}"
      if pd = pdef
        assert_true pd.is_a?(PotionDef), "Master potion #{pid} must deserialize as a PotionDef subclass"
        assert_true pd.potion?, "Master potion #{pid} must report potion? == true"
        assert_eq pd.effective_flask_id, expected_folder, "Expected #{pid} effective_flask_id == #{expected_folder}"
        prof = pd.effective_flask_profile
        assert_not_nil prof, "Potion #{pid} must resolve a FlaskProfile"
        if pr = prof
          assert_eq pr.id, expected_folder, "Expected #{pid} to use flask #{expected_folder}"
        end

        full_tex = pd.effective_texture
        icon_tex = pd.effective_icon_texture
        assert_not_nil full_tex, "Potion #{pid} must composite 256x256 effective_texture"
        assert_not_nil icon_tex, "Potion #{pid} must composite framed 144x144 effective_icon_texture"
        if (ft = full_tex) && (it = icon_tex)
          assert_eq ft.get_width, 256_i64, "Expected #{pid} effective_texture width 256"
          assert_eq ft.get_height, 256_i64, "Expected #{pid} effective_texture height 256"
          assert_eq it.get_width, 144_i64, "Expected #{pid} effective_icon_texture width 144"
          assert_eq it.get_height, 144_i64, "Expected #{pid} effective_icon_texture height 144"

          # Sample a filled lower-cavity pixel to verify liquid tinting inside the glass flask
          fimg = ft.get_image
          sample_x = 124_i64
          sample_y = 190_i64
          px_col = fimg.get_pixel(sample_x, sample_y)
          assert_true px_col.a > 0.70_f64, "Expected opaque/translucent filled liquid pixel at (#{sample_x}, #{sample_y}) for #{pid} (got a=#{px_col.a})"
          if pid == "bombshine"
            assert_true px_col.r > px_col.b, "Expected warm golden-amber liquid tint inside Boomshine flask (got #{px_col})"
          elsif pid == "basic_salve" || pid == "concentrated_salve" || pid == "super_concetrated_salve"
            assert_true px_col.g > px_col.r, "Expected green/aqua salve liquid tint inside #{pid} flask (got #{px_col})"
          end
        end
      end
    end

    spider_def = master.find("spider")
    assert_not_nil spider_def, "Master list must contain spider"
    if sdef = spider_def
      stex = sdef.effective_texture
      assert_not_nil stex, "Ingredient spider must resolve effective_texture"
      if t = stex
        assert_eq t.get_width, 220_i64, "Expected spider ingredient texture width 220"
        assert_eq t.get_height, 181_i64, "Expected spider ingredient texture height 181"
      end
    end

    # 3. Verify custom procedural 2-layer FlaskDef (front + liquid_mask only) bound to a new PotionDef composites cleanly
    c_front_img = Godot::Image.create_empty(256_i64, 256_i64, false, Godot::Image::Format::FormatRgba8)
    c_Front_col = Godot::Color.new(0.75_f32, 0.88_f32, 0.96_f32, 1.0_f32)
    c_front_img.fill_rect(Godot::Rect2i.new(88_i64, 64_i64, 80_i64, 128_i64), c_Front_col)
    c_mask_img = Godot::Image.create_empty(256_i64, 256_i64, false, Godot::Image::Format::FormatRgba8)
    c_mask_img.fill_rect(Godot::Rect2i.new(96_i64, 80_i64, 64_i64, 104_i64), Godot::Color.new(1.0_f32, 0.0_f32, 0.0_f32, 1.0_f32))

    custom_flask = FlaskDef.create
    custom_flask.id = "square_beaker"
    custom_flask.display_name = "Square Beaker"
    custom_flask.front_texture = Godot::ImageTexture.create_from_image(c_front_img)
    custom_flask.liquid_mask_texture = Godot::ImageTexture.create_from_image(c_mask_img)

    custom_pot = PotionDef.create
    custom_pot.id = "custom_beaker_brew"
    custom_pot.display_name = "Custom Beaker Brew"
    custom_pot.color = Godot::Color.new(0.92_f32, 0.22_f32, 0.78_f32, 1.0_f32)
    custom_pot.flask_override = custom_flask
    custom_pot.flask_fill = 0.75_f32

    assert_true custom_pot.potion?, "New PotionDef must be marked as a potion"
    assert_eq custom_pot.effective_flask_id, "square_beaker", "PotionDef with flask_override must resolve override's flask_id"
    cb_tex = custom_pot.effective_texture
    cb_icon = custom_pot.effective_icon_texture
    assert_not_nil cb_tex, "Custom 2-layer FlaskDef + PotionDef must composite 256x256 texture"
    assert_not_nil cb_icon, "Custom 2-layer FlaskDef + PotionDef must composite 144x144 icon"
    if (cbt = cb_tex) && (cbi = cb_icon)
      assert_eq cbt.get_width, 256_i64, "Custom beaker full texture width must be 256"
      assert_eq cbi.get_width, 144_i64, "Custom beaker icon width must be 144"
      mid_px = cbt.get_image.get_pixel(128_i64, 150_i64)
      assert_true mid_px.a > 0.70_f64 && mid_px.r > mid_px.g, "Custom beaker filled pixel must reflect magenta brew color (got #{mid_px})"
    end
  end

  test "RecipeFlowchartPanel loads GraphEdit, auto-grows MIX input ports, and trims ports on delete" do
    panel = Godot.create(RecipeFlowchartPanel)
    assert_not_nil panel, "RecipeFlowchartPanel should instantiate"
    if p = panel
      p.autosave_disabled = true
      p._ready

      base_nodes = p.graph_node_count
      base_conns = p.graph_connection_count
      assert_true base_nodes >= 20, "Master RecipeBook should populate >= 20 GraphNodes including Boomshine (got #{base_nodes})"
      assert_true base_conns >= 19, "Master RecipeBook should populate >= 19 GraphEdit connections including Boomshine (got #{base_conns})"

      # Verify Recipe Maker palette buttons and GraphNode cards bind crisp 144x144 flask icons for all potions!
      ["basic_salve", "concentrated_salve", "super_concetrated_salve", "bombshine", "failed_brew"].each do |pid|
        pal_tex = p.palette_icon_texture_for(pid)
        assert_not_nil pal_tex, "RecipeFlowchartPanel palette must display flask icon for #{pid}"
        if pt = pal_tex
          assert_eq pt.get_width, 144_i64, "Palette flask icon for #{pid} should be framed 144x144"
        end
      end
      ["ing_basic_salve", "ing_conc_salve", "ing_super_concetrated_salve_103", "ing_bombshine_out"].each do |gn_id|
        node_tex = p.node_icon_texture_for(gn_id)
        assert_not_nil node_tex, "RecipeFlowchartPanel GraphNode #{gn_id} must display flask icon"
        if nt = node_tex
          assert_eq nt.get_width, 144_i64, "GraphNode flask icon #{gn_id} should be framed 144x144"
        end
      end

      # `mix_greenleaf_paste` starts with 2 connected inputs (ports 0, 1) -> `input_count == 3` (1 spare slot `In 3` at port 2)
      mix_before = p.node_spec_for("mix_greenleaf_paste")
      assert_not_nil mix_before, "mix_greenleaf_paste should exist in live_nodes"
      if mb = mix_before
        assert_eq mb.input_count, 3, "2-input MIX node should expose 3 slots (2 connected + 1 spare)"
      end

      # Spawn a new ingredient node and connect it into port 2 (`In 3`) -> MIX should auto-grow to 4 slots (`In 4` open)!
      extra_id = p.spawn_ingredient_for_test!("skullcap")
      p.connect_ports_for_test!(extra_id, 0, "mix_greenleaf_paste", 2)

      mix_grown = p.node_spec_for("mix_greenleaf_paste")
      if mg = mix_grown
        assert_eq mg.input_count, 4, "Connecting port 2 should auto-grow MIX node to 4 slots"
      end
      assert_eq p.graph_connection_count, base_conns + 1, "Connection count should increase by 1"

      # Delete the extra ingredient node -> disconnects wire and trims MIX node back down to 3 slots!
      p.select_and_delete_node_for_test!(extra_id)
      mix_trimmed = p.node_spec_for("mix_greenleaf_paste")
      if mt = mix_trimmed
        assert_eq mt.input_count, 3, "Deleting connected node should trim MIX node back to 3 slots"
      end
      assert_eq p.graph_connection_count, base_conns, "Connection count should return to baseline"

      # Clicking a palette item or a GraphNode emits `item_selected_for_inspector` with its IngredientDef / PotionDef!
      emitted_ids = [] of String
      p.connect("item_selected_for_inspector") do |args|
        if args.size >= 1
          emitted_ids << (args[0].as_s rescue "")
        end
      end

      assert_true p.click_palette_item_for_test!("greenleaf"), "Clicking greenleaf in left palette must succeed"
      assert_eq p.last_inspected_ingredient_id, "greenleaf", "Palette click must inspect greenleaf"
      assert_not_nil p.last_inspected_definition, "Palette click must bind IngredientDef"
      if gdef = p.last_inspected_definition
        assert_false gdef.potion?, "Inspected greenleaf must be a non-potion IngredientDef"
      end

      assert_true p.click_graph_node_for_test!("ing_pants_on_fire"), "Clicking ing_pants_on_fire GraphNode must succeed"
      assert_eq p.last_inspected_ingredient_id, "pants_on_fire", "GraphNode click must inspect pants_on_fire"
      if pdef = p.last_inspected_definition
        assert_true pdef.is_a?(PotionDef) && pdef.potion?, "Inspected pants_on_fire must be a PotionDef"
        orig_name = pdef.display_name
        pdef.display_name = "Extra Crispy Pants"
        p.on_inspected_definition_edited
        if gn = p.get_node_or_null("VBoxContainer").try { |_| nil } || p.find_child("ing_pants_on_fire", true, false).try(&.godot_as?(Godot::GraphNode))
          assert_eq gn.get_title, "Extra Crispy Pants", "Editing inspected PotionDef must live-update GraphNode title"
        end
        pdef.display_name = orig_name
        p.on_inspected_definition_edited
      end
      assert_true emitted_ids.includes?("greenleaf") && emitted_ids.includes?("pants_on_fire"), "item_selected_for_inspector signal must fire for both palette and GraphNode clicks"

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
      assert_true wi.flask_potion?, "WorldIngredient concentrated_salve must activate layered flask mode"
      assert_not_nil wi.world_flask_viewport, "WorldIngredient flask must create 256x256 WorldFlaskViewport"
      assert_not_nil wi.world_flask_shader_material, "WorldIngredient flask must bind potion_orb.gdshader ShaderMaterial"
      flask_snap = wi.simulate_flask_step!(1.0_f32 / 60.0_f32, horiz_dv: 4.0_f32, vert_dv: -3.5_f32, roll_rate: 3.0_f32)
      assert_true flask_snap.fill_amount > 0.50_f32, "WorldIngredient flask fill must match potion fill"
      assert_true wi.live_liquid_state.wobble_tilt.abs > 0.003_f32, "WorldIngredient flask liquid must slosh on motion"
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
          assert_true (grect.size.x - 272.0_f32).abs < 1.0_f32 && (grect.size.y - 246.0_f32).abs < 1.0_f32, "Held OrbHolder must be 272x246 (got #{grect.size})"
        end
        if subvp = o.orb_subviewport
          assert_eq subvp.get_size.x, 272_i32, "OrbViewport width must be 272"
          assert_eq subvp.get_size.y, 246_i32, "OrbViewport height must be 246"
          if ospr = subvp.get_node_or_null("OrbSprite").try(&.godot_as?(Godot::Sprite2D))
            assert_true (ospr.get_position.x - 136.0_f32).abs < 0.5_f32 && (ospr.get_position.y - 123.0_f32).abs < 0.5_f32, "OrbSprite must be centered at (136, 123) inside 272x246 OrbViewport"
          end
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

        # Verify WorldPotionOrb live SubViewport (272x246) + ShaderMaterial + physical bounce sloshing!
        w_orb = Godot.create(WorldPotionOrb)
        assert_not_nil w_orb, "WorldPotionOrb should instantiate"
        if wo = w_orb
          root.add_child(wo)
          wo.apply_snapshot!(o.export_snapshot(extra_agitation: 0.25_f32))
          wvp = wo.world_orb_viewport
          assert_not_nil wvp, "WorldPotionOrb must create WorldOrbViewport SubViewport"
          if sub = wvp
            assert_eq sub.get_size.x, 272_i32, "WorldOrbViewport width must match held orb (272)"
            assert_eq sub.get_size.y, 246_i32, "WorldOrbViewport height must match held orb (246)"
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
        assert_not_nil h.held_flask_shader_material_for(Alchemy::HandSide::Left), "Left Hand holding concentrated_salve must bind live flask ShaderMaterial"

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

  test "player_hands.tscn removes all helper Labels, locks HandLeft/HandRight HoldMarkers to moving items, and mixes thrown WorldPotionOrb on forceful impact" do
    packed = Godot::ResourceLoader.load("res://scenes/player_hands.tscn").godot_as?(Godot::PackedScene)
    assert_not_nil packed, "res://scenes/player_hands.tscn must load as PackedScene"

    if ps = packed
      inst = ps.instantiate.godot_as?(PlayerHands)
      assert_not_nil inst, "player_hands.tscn root must instantiate as PlayerHands"
      if ph = inst
        root.add_child(ph)

        # 1. Verify all removed action/helper HUD labels remain absent from PlayerHands
        assert_nil ph.get_node_or_null("AimPromptLabel"), "AimPromptLabel must not exist"
        assert_nil ph.get_node_or_null("OrbStatusLabel"), "OrbStatusLabel must not exist"
        assert_nil ph.get_node_or_null("LeftHandCard/NameLabel"), "LeftHandCard/NameLabel must not exist"
        assert_nil ph.get_node_or_null("RightHandCard/NameLabel"), "RightHandCard/NameLabel must not exist"

        hl = ph.hand_sprite_for(Alchemy::HandSide::Left)
        hlm = ph.hold_marker_for(Alchemy::HandSide::Left)
        hlp = ph.pivot_marker_for(Alchemy::HandSide::Left)
        hr = ph.hand_sprite_for(Alchemy::HandSide::Right)
        hrm = ph.hold_marker_for(Alchemy::HandSide::Right)
        hrp = ph.pivot_marker_for(Alchemy::HandSide::Right)
        assert_not_nil hl, "HandLeft Sprite2D must be cached from player_hands.tscn"
        assert_not_nil hlm, "HandLeft/HoldMarker Marker2D must be cached"
        assert_not_nil hlp, "HandLeft/PivotPoint Marker2D must be cached"
        assert_not_nil hr, "HandRight Sprite2D must be cached from player_hands.tscn"
        assert_not_nil hrm, "HandRight/HoldMarker Marker2D must be cached"
        assert_not_nil hrp, "HandRight/PivotPoint Marker2D must be cached"

        vp = ph.get_viewport_rect.size
        vp = Godot::Vector2.new(1152.0_f32, 648.0_f32) if vp.x < 100.0_f32 || vp.y < 100.0_f32

        # 2. Equip ingredient in Left Hand and PotionOrb in Right Hand; verify soft-origin PivotPoint rotation & 1:1 HoldMarker lock!
        assert_true ph.equip_ingredient_id!(Alchemy::HandSide::Left, "greenleaf")
        orb = ph.equip_orb!(Alchemy::HandSide::Right)
        assert_not_nil orb, "PotionOrb should equip into Right Hand"

        if (lspr = hl) && (lmark = hlm) && (lpiv = hlp) && (lcard = ph.held_ingredient_control_for(Alchemy::HandSide::Left))
          marker_rest = lspr.get_transform * lmark.get_position
          pivot_rest = lspr.get_transform * lpiv.get_position
          card_center_rest = lcard.get_position + Godot::Vector2.new(Alchemy::HandSlot::ICON_HALF, Alchemy::HandSlot::ICON_HALF)
          assert_true (marker_rest - card_center_rest).length < 0.5_f32, "Resting ingredient center #{card_center_rest} must match HoldMarker #{marker_rest}"

          # Mid-range drag (+130 px): HandLeft must rotate around PivotPoint more than PivotPoint moves!
          assert_true ph.begin_use!(Alchemy::HandSide::Left)
          ph.feed_use_mouse_delta!(Alchemy::HandSide::Left, 130.0_f32, 0.0_f32, vp)
          marker_mid = lspr.get_transform * lmark.get_position
          pivot_mid = lspr.get_transform * lpiv.get_position
          hold_dist = (marker_mid - marker_rest).length
          piv_dist = (pivot_mid - pivot_rest).length
          assert_true lspr.get_rotation.abs > 0.25_f64, "HandLeft must rotate around PivotPoint when moving ingredient (got #{lspr.get_rotation} rad)"
          assert_true piv_dist < hold_dist * 0.45_f32, "PivotPoint play (#{piv_dist}) must be much smaller than HoldMarker arc travel (#{hold_dist})"

          # Continue dragging further (+180, -60) -> ingredient stays 1:1 locked to HoldMarker!
          ph.feed_use_mouse_delta!(Alchemy::HandSide::Left, 180.0_f32, -60.0_f32, vp)
          marker_moved = lspr.get_transform * lmark.get_position
          card_center_moved = lcard.get_position + Godot::Vector2.new(Alchemy::HandSlot::ICON_HALF, Alchemy::HandSlot::ICON_HALF)
          assert_true (marker_moved - card_center_moved).length < 0.5_f32, "Dragged ingredient center #{card_center_moved} must stay locked to HoldMarker #{marker_moved}"

          if rspr = hr
            assert_true lspr.get_z_index > rspr.get_z_index, "Actively dragged hand must layer in front of opposite hand"
          end
          ph.end_use!(Alchemy::HandSide::Left, vp)

          # While springing back after releasing Q, HandLeft and ingredient MUST remain locked together every frame!
          5.times { ph._process(1.0 / 60.0) }
          marker_spring = lspr.get_transform * lmark.get_position
          card_center_spring = lcard.get_position + Godot::Vector2.new(Alchemy::HandSlot::ICON_HALF, Alchemy::HandSlot::ICON_HALF)
          assert_true (marker_spring - card_center_spring).length < 0.5_f32, "Spring-returning ingredient center #{card_center_spring} must stay locked to HoldMarker #{marker_spring}"
        end

        # 3. Shake Right Hand PotionOrb -> HandRight MUST pivot around PivotPoint with minimal elbow drift!
        if (rspr = hr) && (rmark = hrm) && (rpiv = hrp) && (o = orb) && (holder = o.orb_holder_control)
          rmarker_rest = rspr.get_transform * rmark.get_position
          rpivot_rest = rspr.get_transform * rpiv.get_position
          assert_true ph.begin_use!(Alchemy::HandSide::Right)
          ph.feed_use_mouse_delta!(Alchemy::HandSide::Right, -55.0_f32, -35.0_f32, vp)
          4.times do
            o._process(1.0 / 60.0)
            ph._process(1.0 / 60.0)
          end
          rmarker_now = rspr.get_transform * rmark.get_position
          rpivot_now = rspr.get_transform * rpiv.get_position
          rhold_dist = (rmarker_now - rmarker_rest).length
          rpiv_dist = (rpivot_now - rpivot_rest).length
          assert_true rspr.get_rotation.abs > 0.10_f64, "HandRight must pivot/rotate when shaking PotionOrb (got #{rspr.get_rotation} rad)"
          assert_true rpiv_dist < rhold_dist * 0.50_f32, "Shaking PivotPoint play (#{rpiv_dist}) must stay smaller than HoldMarker swing (#{rhold_dist})"
          orb_grip_now = holder.get_position + PotionOrb.grip_pivot
          assert_true (rmarker_now - orb_grip_now).length < 0.5_f32, "Shaken PotionOrb grip #{orb_grip_now} must match HandRight HoldMarker #{rmarker_now}"
          ph.end_use!(Alchemy::HandSide::Right, vp)
        end

        # 4. Verify live WorldPotionOrb mixes on high-force impact in Godot SceneTree
        if o = orb
          assert_true o.feed_recipe_ingredient_id("greenleaf")
          w_orb = Godot.create(WorldPotionOrb)
          if wo = w_orb
            root.add_child(wo)
            wo.apply_snapshot!(o.export_snapshot)
            assert_false wo.handle_collision_impact!(3.5_f32), "Gentle bounce must not mix WorldPotionOrb"
            assert_eq wo.brew_snapshot.pending_ingredients.size, 1, "Pending ingredient must remain unmixed after gentle bounce"
            assert_true wo.handle_collision_impact!(11.0_f32), "Forceful impact must mix WorldPotionOrb"
            assert_eq wo.brew_snapshot.current_substance_id, "basic_salve", "Forceful collision must mix Greenleaf into basic_salve"
            assert_eq wo.brew_snapshot.pending_ingredients.size, 0, "Pending ingredients must clear after collision mix"
            wo.free
          end
        end

        ph.free
      end
    end
  end

  test "WorldPotionomicon, discovery_popup.tscn, and PotionomiconOverlay deformable page-turn mesh work live in Godot" do
    Alchemy::DiscoveryJournal.active.reset!

    # 1. Verify WorldPotionomicon loads res://textures/items/potionomicon.png (>= 256px)
    book_tex = WorldPotionomicon.load_book_texture
    assert_not_nil book_tex, "res://textures/items/potionomicon.png must load"
    if bt = book_tex
      assert_true bt.get_width >= 256_i64 && bt.get_height >= 256_i64, "Expected potionomicon.png dimensions >= 256px"
    end

    w_book = Godot.create(WorldPotionomicon)
    assert_not_nil w_book, "WorldPotionomicon must instantiate"
    if wb = w_book
      wb._ready
      assert_true (wb.world_size - 0.84_f32).abs < 0.005_f32, "WorldPotionomicon default world_size must be 2x (0.84m, got #{wb.world_size})"
      assert_eq wb.get_collision_layer.to_u32, 24_u32, "WorldPotionomicon must use Item | Interactable collision layer"
      assert_eq (wb.get_collision_mask.to_u32 & Alchemy::PLAYER_COLLISION_LAYER), 0_u32, "WorldPotionomicon must not collide with Player layer"
      pm_book = wb.get_physics_material_override
      assert_false pm_book.pointer.null?, "WorldPotionomicon must have a PhysicsMaterial override"
      assert_false pm_book.is_absorbent, "WorldPotionomicon PhysicsMaterial must not be absorbent"
      assert_true pm_book.get_bounce >= 0.15_f64, "WorldPotionomicon must have subtle tome bounce"
      wb.free
    end

    w_ing_check = Godot.create(WorldIngredient)
    if wic = w_ing_check
      wic._ready
      assert_eq (wic.get_collision_mask.to_u32 & Alchemy::PLAYER_COLLISION_LAYER), 0_u32, "WorldIngredient must not collide with Player layer"
      pm_ing = wic.get_physics_material_override
      assert_false pm_ing.pointer.null?, "WorldIngredient must have a PhysicsMaterial override"
      assert_false pm_ing.is_absorbent, "WorldIngredient PhysicsMaterial must not be absorbent"
      assert_true pm_ing.get_bounce >= 0.18_f64, "WorldIngredient PhysicsMaterial must have natural bounce"
      wic.free
    end

    w_orb_check = Godot.create(WorldPotionOrb)
    if woc = w_orb_check
      woc._ready
      assert_eq (woc.get_collision_mask.to_u32 & Alchemy::PLAYER_COLLISION_LAYER), 0_u32, "WorldPotionOrb must not collide with Player layer"
      pm_orb = woc.get_physics_material_override
      assert_false pm_orb.pointer.null?, "WorldPotionOrb must have a glass-ball PhysicsMaterial override"
      assert_false pm_orb.is_absorbent, "WorldPotionOrb PhysicsMaterial must NOT be absorbent (must bounce off walls!)"
      assert_true pm_orb.get_bounce >= 0.60_f64, "WorldPotionOrb must have lively unbreakable glass-ball bounce (>=0.60)"
      woc.free
    end

    succ_packed = Godot::ResourceLoader.load("res://addons/succ_cr/scenes/succ_character.tscn").godot_as?(Godot::PackedScene)
    if sp = succ_packed
      if succ_inst = sp.instantiate.godot_as?(SUCC)
        Alchemy.configure_player_physics!(succ_inst)
        assert_eq succ_inst.get_collision_layer.to_u32, Alchemy::PLAYER_COLLISION_LAYER, "SUCCCharacter must be on Player collision layer (2)"
        assert_eq (succ_inst.get_collision_mask.to_u32 & Alchemy::ITEM_COLLISION_LAYER), 0_u32, "SUCCCharacter mask must exclude Item/Interactable layers"
        succ_inst.free
      end
    end

    # 2. Verify editable res://scenes/discovery_popup.tscn scene instantiates and fades message
    dp_packed = Godot::ResourceLoader.load("res://scenes/discovery_popup.tscn").godot_as?(Godot::PackedScene)
    assert_not_nil dp_packed, "res://scenes/discovery_popup.tscn must load as PackedScene"
    if dps = dp_packed
      dp_inst = dps.instantiate.godot_as?(DiscoveryPopup)
      assert_not_nil dp_inst, "discovery_popup.tscn root must instantiate as DiscoveryPopup"
      if dp = dp_inst
        root.add_child(dp)
        assert_false dp.is_visible, "DiscoveryPopup should start hidden at runtime"
        dp.announce!("Demonweed")
        assert_true dp.is_visible, "DiscoveryPopup must become visible on announce!"
        if lbl = dp.get_node_or_null("%MessageLabel").try(&.godot_as?(Godot::Label))
          assert_eq lbl.get_text, "Demonweed has been discovered!", "MessageLabel must display discovery message"
        end
        dp.step_popup!(0.35_f32)
        assert_true dp.current_alpha > 0.90_f32, "DiscoveryPopup must fade in to full alpha"
        dp.step_popup!(1.95_f32)
        dp.step_popup!(0.65_f32)
        assert_false dp.is_visible, "DiscoveryPopup must hide cleanly after fade out"
        dp.free
      end
    end

    # 3. Verify PotionomiconOverlay bottom-25% hand placement, deformable 36x24 ArrayMesh, and drag page turning
    ph_packed = Godot::ResourceLoader.load("res://scenes/player_hands.tscn").godot_as?(Godot::PackedScene)
    if ps = ph_packed
      if ph = ps.instantiate.godot_as?(PlayerHands)
        root.add_child(ph)
        vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)

        assert_true ph.equip_potionomicon!(Alchemy::HandSide::Left)
        assert_true ph.toggle_potionomicon!(Alchemy::HandSide::Left, vp)

        ov = ph.potionomicon_overlay
        assert_not_nil ov, "PlayerHands must create PotionomiconOverlay"
        if overlay = ov
          assert_true overlay.is_visible, "Open PotionomiconOverlay must be visible"
          assert_not_nil overlay.deformable_page_mesh, "PotionomiconOverlay must build subdivided deformable ArrayMesh"
          if mesh = overlay.deformable_page_mesh
            assert_eq mesh.get_surface_count, 1_i64, "Deformable page mesh must contain 1 triangle surface"
          end

          if frame = overlay.book_frame_control
            fpos = frame.get_position
            fsz = frame.get_size
            assert_true fpos.x < 100.0_f32, "Left-hand book must dock on bottom-left (got x=#{fpos.x})"
            assert_true fsz.y >= 340.0_f32, "Open book must use tall ~100% bigger portrait layout (>=340px tall, got h=#{fsz.y})"
            assert_true fpos.y <= vp.y * 0.46_f32, "Tall open book top should reach mid-screen (got y=#{fpos.y}, h=#{fsz.y})"
          end

          # Verify all 4 dedicated Section Cover Pages (Seeds, Ingredients, Pastes, Potions)
          {
            Alchemy::BookSection::Seeds       => "Seeds",
            Alchemy::BookSection::Ingredients => "Ingredients",
            Alchemy::BookSection::Pastes      => "Pastes",
            Alchemy::BookSection::Potions     => "Potions",
          }.each do |sec, expected_sec_title|
            cidx = overlay.find_cover_page_index(sec)
            assert_not_nil cidx, "PotionomiconOverlay must include cover page for #{expected_sec_title}"
            if ci = cidx
              cdata = overlay.page_display_data(ci)
              assert_true cdata[:is_cover], "Section cover page #{ci} must have is_cover == true"
              assert_eq cdata[:title], expected_sec_title, "Cover page #{ci} title must match #{expected_sec_title}"
            end
          end

          # Before discovering Greenleaf, its page in Ingredients shows greyed-out "???"
          gl_page = overlay.find_page_index_for_item("greenleaf")
          assert_not_nil gl_page, "Greenleaf must appear in Ingredients section"
          if gp = gl_page
            assert_eq overlay.page_display_data(gp)[:title], "???", "Undiscovered item must be hidden as ???"

            # Equipping Greenleaf in Right Hand unlocks it -> popup triggers & Greenleaf's page updates live!
            assert_true ph.equip_ingredient_id!(Alchemy::HandSide::Right, "greenleaf")
            assert_eq overlay.page_display_data(gp)[:title], "Greenleaf", "Discovered item must reveal real title"
          end

          # Drag-turn forward to Spread 1 via TAB (`trigger_secondary_use!`) + leftward mouse drag
          assert_true ph.trigger_secondary_use!(Alchemy::HandSide::Left)
          ph.feed_page_turn_mouse_delta!(Alchemy::HandSide::Left, -140.0_f32)
          assert_true overlay.turn_progress > 0.25_f32, "Mouse drag must advance deformable page curl progress"
          assert_true ph.end_page_turn_drag!(Alchemy::HandSide::Left)
          30.times { overlay.step_turn!(1.0_f32 / 60.0_f32) }
          assert_eq overlay.spread_index, 1, "Page turn must commit to Spread 1"
        end

        ph.free
      end
    end
    Alchemy::DiscoveryJournal.active.reset!
  end

  test "SpiderWebManager discovers start.tscn web_position_* brushes, Bombshine brews & detonates with explode.png VFX, and harvested Spider feeds into PotionOrb" do
    # 1. Verify spider, web, bombshine, and explosion VFX textures all load cleanly
    web_tex = Alchemy.load_texture_safe(Alchemy::WEB_TEX_PATH)
    spider_tex = Alchemy.load_texture_safe(Alchemy::WEB_SPIDER_TEX_PATH)
    explode_tex = Alchemy.load_texture_safe(Alchemy::EXPLODE_VFX_TEX_PATH)
    assert_not_nil web_tex, "res://textures/spider/web.png must load"
    assert_not_nil spider_tex, "res://textures/spider/spider.png must load"
    assert_not_nil explode_tex, "res://textures/vfx/explode.png must load"
    if wt = web_tex
      assert_eq wt.get_width, 407_i64, "Expected web.png width 407"
      assert_eq wt.get_height, 430_i64, "Expected web.png height 430"
    end
    if st = spider_tex
      assert_eq st.get_width, 220_i64, "Expected spider/spider.png width 220"
      assert_eq st.get_height, 181_i64, "Expected spider/spider.png height 181"
    end
    if et = explode_tex
      assert_eq et.get_width, 256_i64, "Expected vfx/explode.png width 256"
    end

    # 2. Load start.tscn and discover all 6 authored `web_position_*` ReferenceBrushes
    start_packed = Godot::ResourceLoader.load("res://scenes/levels/start.tscn").godot_as?(Godot::PackedScene)
    assert_not_nil start_packed, "res://scenes/levels/start.tscn must load"
    if sp = start_packed
      test_stage = Godot.create(Godot::Node3D)
      root.add_child(test_stage)

      lvl = sp.instantiate
      test_stage.add_child(lvl)

      mgr = Godot.create(SpiderWebManager)
      mgr.set_name("SpiderWebManager")
      test_stage.add_child(mgr)
      mgr.clear_registered_slots!
      discovered = mgr.discover_web_positions!(lvl)
      assert_eq discovered, 6, "Expected all 6 web_position_0..5 ReferenceBrushes in start.tscn"

      # Set timer ready to spawn and look directly AT all corners from far below? No — looking toward +X/-Z blocks that corner while unseen corners behind can spawn!
      mgr.seed_rng!(99_i64)
      mgr.set_spawn_timer!(0.5_f32)
      cam_pos = Godot::Vector3.new(0.0_f32, 1.626_f32, 0.0_f32)
      cam_fwd = Godot::Vector3.new(0.0_f32, 0.0_f32, -1.0_f32)
      spawned_web = mgr.step_spawner!(1.0_f32, cam_pos, cam_fwd)
      assert_not_nil spawned_web, "Should spawn 1 SpiderWeb on an off-screen web_position_* behind camera"
      assert_eq mgr.active_web_count, 1, "Exactly 1 web should be active after 1 interval"

      if web = spawned_web
        # Verify the spawned web could NOT have been in front of the player (`cam_fwd = -Z`)
        assert_true mgr.player_looking_away?(web.slot_geometry, cam_pos, cam_fwd), "Spawned web must strictly be looked away from"
        assert_true (web.slot_geometry.half_width - 1.75_f32).abs < 0.05_f32, "Web half_width should match 3.5m brush (~1.75m, got #{web.slot_geometry.half_width})"
        assert_true (web.slot_geometry.half_height - 1.50_f32).abs < 0.05_f32, "Web half_height should match 3.0m brush (~1.50m, got #{web.slot_geometry.half_height})"

        if wmi = web.web_mesh_instance
          assert_true wmi.is_visible, "Spawned WebMesh must be visible"
          assert_eq wmi.get_layer_mask, 1_u32, "Spawned WebMesh must be on Visual Layer 1 (not ReferenceBrush's hidden layer 0)"
          if (wmesh = wmi.get_mesh.try(&.godot_as?(Godot::ArrayMesh))) && wmesh.get_surface_count > 0
            mdt_chk = Godot.create(Godot::MeshDataTool)
            assert_eq mdt_chk.create_from_surface(wmesh, 0_i64), Godot::Error::Ok, "WebMesh surface 0 must be readable"
            vc_chk = mdt_chk.get_vertex_count.to_i32
            assert_true vc_chk >= 4, "WebMesh must have >= 4 vertices"
            sum_u = 0.0_f32
            sum_v = 0.0_f32
            vc_chk.times do |vi|
              uv_c = mdt_chk.get_vertex_uv(vi.to_i64)
              sum_u += uv_c.x
              sum_v += uv_c.y
            end
            avg_u = sum_u / vc_chk.to_f32
            avg_v = sum_v / vc_chk.to_f32
            assert_true avg_u > 0.25_f32 && avg_u < 0.75_f32, "WebMesh UV U-center must be normalized into [0..1] (got #{avg_u})"
            assert_true avg_v > 0.25_f32 && avg_v < 0.75_f32, "WebMesh UV V-center must be normalized into [0..1] (got #{avg_v})"
          end
        end
        if wmat = web.web_material
          assert_eq wmat.call("get_cull_mode").as_i64, 2_i64, "Web material must be double-sided (CULL_DISABLED == 2)"
          assert_eq wmat.call("get_transparency").as_i64, 2_i64, "Web material must enable alpha-scissor transparency (2)"
          assert_eq wmat.call("get_shading_mode").as_i64, 0_i64, "Web material must be unshaded (0) so webs stay visible in dark ceiling corners"
        end
        if whb = web.web_hit_body
          assert_eq whb.get_collision_layer, Alchemy::DESTROYABLE_COLLISION_LAYER, "WebHitBody must sit on Destroyable layer (4)"
        end

        # Advance radial spider motion and verify in-plane movement
        p_before = web.spider_local_pos
        120.times { web.step_spider!(1.0_f32 / 60.0_f32) }
        p_after = web.spider_local_pos
        assert_true (p_after - p_before).length > 0.05_f32, "Spider must move radially across the web"

        # 3. Brew Bombshine live using master RecipeBook: skullcap_paste + demonweed -> mix -> demonweed -> mix
        orb = Godot.create(PotionOrb)
        test_stage.add_child(orb)
        assert_true orb.feed_recipe_ingredient_id("skullcap_paste"), "Master list must feed skullcap_paste"
        assert_true orb.feed_recipe_ingredient_id("demonweed"), "Master list must feed 1st demonweed"
        orb.shake_orb(1.8_f32)
        130.times { orb.simulate_step!(1.0_f32 / 60.0_f32) }
        assert_true (orb.current_substance_id || "").starts_with?("__mix:"), "First Bombshine mix must produce intermediate stage"

        assert_true orb.feed_recipe_ingredient_id("demonweed"), "Master list must feed 2nd demonweed"
        orb.shake_orb(1.8_f32)
        130.times { orb.simulate_step!(1.0_f32 / 60.0_f32) }
        assert_eq orb.current_substance_id, "bombshine", "Second Bombshine mix must produce bombshine"

        # 4. Arm a tossed Bombshine WorldIngredient and detonate it on contact with the SpiderWeb!
        bomb = Godot.create(WorldIngredient)
        bomb.ingredient_id = "bombshine"
        test_stage.add_child(bomb)
        bomb.global_position = web.slot_geometry.center + web.slot_geometry.normal * 0.20_f32
        bomb.arm_for_impact!
        assert_true bomb.armed_for_impact, "Tossed Bombshine must arm for impact"
        assert_true bomb.get_linear_damp < 0.35_f64, "Armed Bombshine must lower air drag so throws reach ceiling webs"

        dropped_spiders = bomb.detonate_bombshine!(test_stage)
        assert_true bomb.detonated?, "Bombshine must mark detonated"
        assert_eq mgr.active_web_count, 0, "Detonation must clear the SpiderWeb and free its web_position_* slot"
        assert_eq dropped_spiders.size, 1, "Detonation must knock down 1 physical Spider WorldIngredient"

        # Verify ExplosionVfx (`explode.png`) was spawned in `test_stage`
        found_vfx : ExplosionVfx? = nil
        test_stage.children.each do |ch|
          if v = ch.godot_as?(ExplosionVfx)
            found_vfx = v
            break
          end
        end
        assert_not_nil found_vfx, "Bombshine detonation must spawn ExplosionVfx in scene"
        if vfx = found_vfx
          if vspr = vfx.vfx_sprite
            assert_not_nil vspr.get_texture, "ExplosionVfx Sprite3D must bind explode.png texture"
          end
          vfx.step_vfx!(0.10_f32)
          assert_true vfx.current_scale_factor > 0.70_f32, "ExplosionVfx must expand rapidly on burst"
        end

        # 5. Verify knocked-down physical Spider WorldIngredient can be picked up into PlayerHands & fed into PotionOrb!
        harvested_spider = dropped_spiders[0]
        assert_eq harvested_spider.ingredient_id, "spider", "Knocked-down world item must have ingredient_id == spider"
        assert_eq harvested_spider.get_collision_layer, Alchemy::ITEM_COLLISION_LAYER, "Knocked-down spider must be a physical pickupable item"

        orb.dump_contents!
        hands = Godot.create(PlayerHands)
        test_stage.add_child(hands)
        vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
        held_orb = hands.equip_orb!(Alchemy::HandSide::Right).not_nil!
        assert_true hands.equip_ingredient!(Alchemy::HandSide::Left, harvested_spider.resolved_spec), "PlayerHands must equip knocked-down Spider"

        drop_center = held_orb.screen_drop_rect(vp).position + held_orb.screen_drop_rect(vp).size * 0.5_f32
        delta_to_orb = drop_center - hands.left_slot.current_card_center(vp)
        assert_true hands.begin_use!(Alchemy::HandSide::Left)
        hands.feed_use_mouse_delta!(Alchemy::HandSide::Left, delta_to_orb.x, delta_to_orb.y, vp)
        assert_true hands.end_use!(Alchemy::HandSide::Left, vp), "Releasing Q over PotionOrb must feed harvested Spider into orb"
        assert_eq held_orb.pending_ingredients, ["spider"], "PotionOrb must receive spider ingredient"
      end

      test_stage.free
    end
    Alchemy::DiscoveryJournal.active.reset!
  end

  test "World slime, ingredients, and potions enable 3D spatial lighting, preserve true shader colors, and modulate held items to 3D lights" do
    # 1. Verify loaded potion_orb.gdshader uses v_modulate instead of multiplying fragment COLOR by back_tex
    orb_shader = Godot::ResourceLoader.load("res://shaders/potion_orb.gdshader").godot_as?(Godot::Shader)
    assert_not_nil orb_shader, "res://shaders/potion_orb.gdshader must load as Godot::Shader"
    if sh = orb_shader
      orb_shader_code = sh.get_code
      assert_true orb_shader_code.includes?("v_modulate"), "potion_orb.gdshader must pass vertex v_modulate to avoid back_tex tinting"
      assert_false orb_shader_code.includes?("out_rgb * COLOR.rgb"), "potion_orb.gdshader must not multiply out_rgb by fragment COLOR.rgb (back_tex)"
    end

    stage = Godot.create(Godot::Node3D)
    root.add_child(stage)
    begin
      # 2. Verify WorldPotionOrb (slime), raw WorldIngredient, and flask WorldIngredient (potion) all enable FlagShaded + lit ShaderMaterial
    w_orb = Godot.create(WorldPotionOrb)
    stage.add_child(w_orb)
    orb_spr = w_orb.get_node_or_null("OrbWorldSprite").try(&.godot_as?(Godot::Sprite3D))
    assert_not_nil orb_spr, "WorldPotionOrb must create OrbWorldSprite"
    if os = orb_spr
      assert_true os.get_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagShaded), "WorldPotionOrb Sprite3D must be shaded by 3D lights"
      assert_not_nil os.get_material_override.try(&.godot_as?(Godot::ShaderMaterial)), "WorldPotionOrb Sprite3D must bind lit world_item_glass ShaderMaterial"
    end

    w_leaf = Godot.create(WorldIngredient)
    w_leaf.ingredient_id = "greenleaf"
    stage.add_child(w_leaf)
    leaf_spr = w_leaf.get_node_or_null("FlatSprite").try(&.godot_as?(Godot::Sprite3D))
    assert_not_nil leaf_spr, "WorldIngredient greenleaf must create FlatSprite"
    if ls = leaf_spr
      assert_true ls.get_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagShaded), "WorldIngredient raw ingredient Sprite3D must be shaded by 3D lights"
      assert_not_nil ls.get_material_override.try(&.godot_as?(Godot::ShaderMaterial)), "WorldIngredient raw ingredient must bind lit world_item_sprite ShaderMaterial"
    end

    w_potion = Godot.create(WorldIngredient)
    w_potion.ingredient_id = "bombshine"
    stage.add_child(w_potion)
    pot_spr = w_potion.get_node_or_null("FlatSprite").try(&.godot_as?(Godot::Sprite3D))
    assert_not_nil pot_spr, "WorldIngredient bombshine must create FlatSprite"
    if ps = pot_spr
      assert_true ps.get_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagShaded), "WorldIngredient flask potion Sprite3D must be shaded by 3D lights"
      assert_not_nil ps.get_material_override.try(&.godot_as?(Godot::ShaderMaterial)), "WorldIngredient flask potion must bind lit world_item_glass ShaderMaterial"
    end

    # 3. Verify PlayerHands modulates held slime, ingredients, potions, and hands from 3D OmniLight3D & Environment
    cam = Godot.create(Godot::Camera3D)
    stage.add_child(cam)
    cam.global_position = Godot::Vector3.new(0.0_f32, 1.6_f32, 0.0_f32)
    cam.make_current

    we = Godot.create(Godot::WorldEnvironment)
    env = Godot::Environment.create
    env.set_ambient_source(Godot::Environment::AmbientSource::AmbientSourceDisabled)
    we.set_environment(env)
    stage.add_child(we)

    omni = Godot.create(Godot::OmniLight3D)
    omni.set_color(Godot::Color.new(1.0_f32, 0.45_f32, 0.15_f32, 1.0_f32))
    omni.set_param(Godot::Light3D::Param::ParamEnergy, 3.2_f64)
    omni.omni_range = 8.0_f64
    stage.add_child(omni)
    omni.global_position = Godot::Vector3.new(0.0_f32, 2.5_f32, -0.5_f32)

    ph_packed = Godot::ResourceLoader.load("res://scenes/player_hands.tscn").godot_as?(Godot::PackedScene)
    if ps_ph = ph_packed
      if ph = ps_ph.instantiate.godot_as?(PlayerHands)
        stage.add_child(ph)
        ph.equip_ingredient_id!(Alchemy::HandSide::Left, "bombshine")
        held_orb = ph.equip_orb!(Alchemy::HandSide::Right)

        warm_mod = ph.refresh_world_lighting!(0.0_f32)
        assert_true warm_mod.r > warm_mod.b + 0.15_f64, "Warm orange OmniLight3D must tint held items warm (got #{warm_mod})"
        if ho = held_orb
          assert_true ho.current_light_modulate.r > ho.current_light_modulate.b + 0.15_f64, "Held PotionOrb slime must receive 3D light modulation"
        end

          omni.set_visible(false)
          dark_mod = ph.refresh_world_lighting!(0.0_f32)
          assert_true dark_mod.r < 0.02_f64 && dark_mod.g < 0.02_f64 && dark_mod.b < 0.02_f64, "Turning off all 3D lights & ambient must darken held items (got #{dark_mod})"
        end
      end
    ensure
      stage.free
    end
  end

  test "Forceful potion collisions shatter flasks and project ShaderMaterial PotionSplashDecal onto walls and floors" do
    splash_shader = Godot::ResourceLoader.load("res://shaders/potion_splash_decal.gdshader").godot_as?(Godot::Shader)
    assert_not_nil splash_shader, "potion_splash_decal.gdshader must load as Godot::Shader"
    if sh = splash_shader
      code = sh.get_code
      assert_true code.includes?("hint_depth_texture"), "potion_splash_decal.gdshader must project onto 3D surfaces via hint_depth_texture"
      assert_true code.includes?("drip_progress"), "potion_splash_decal.gdshader must animate gravity wall drips"
    end

    stage = Godot.create(Godot::Node3D)
    begin
      # 1. Non-explosive flask potion survives gentle drop, then shatters onto vertical wall with matching liquid color
      salve = Godot.create(WorldIngredient)
      salve.ingredient_id = "concentrated_salve"
      stage.add_child(salve)
      salve._ready
      assert_true salve.flask_potion?, "concentrated_salve WorldIngredient must be recognized as a flask potion"
      assert_true salve.is_contact_monitor_enabled, "Flask WorldIngredient must enable contact_monitor for collision shattering"

      gentle_hit = salve.handle_potion_collision_impact!(
        4.0_f32,
        Godot::Vector3.new(0.0_f32, 0.2_f32, 0.0_f32),
        Godot::Vector3::UP,
        Godot::Vector3.new(0.0_f32, -4.0_f32, 0.0_f32),
        stage
      )
      assert_true !gentle_hit && !salve.shattered?, "Gentle drop below min_shatter_impact_speed must keep flask intact"

      wall_hit = salve.handle_potion_collision_impact!(
        11.5_f32,
        Godot::Vector3.new(0.0_f32, 1.5_f32, -2.0_f32),
        Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32),
        Godot::Vector3.new(0.0_f32, -1.5_f32, -11.5_f32),
        stage
      )
      assert_true wall_hit && salve.shattered?, "High-speed wall collision must shatter flask potion"

      decal = salve.last_splash_decal
      assert_not_nil decal, "Shattering flask potion must spawn a PotionSplashDecal"
      if d = decal
        assert_not_nil d.get_mesh.try(&.godot_as?(Godot::BoxMesh)), "PotionSplashDecal must assign shared 1x1x1 BoxMesh volume"
        assert_not_nil d.get_material_override.try(&.godot_as?(Godot::ShaderMaterial)), "PotionSplashDecal must bind procedural ShaderMaterial override"
        assert_true d.wall_steepness > 0.95_f32, "Vertical wall splash decal must compute wall_steepness ~ 1.0"
        assert_true d.global_transform.basis.col_y.normalized.dot(Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32)) > 0.99_f32, "Vertical wall decal +Y column must point along outward wall normal"
        assert_true d.global_transform.basis.col_z.normalized.dot(Godot::Vector3::DOWN) > 0.99_f32, "Vertical wall decal +Z column must point straight downhill"
        expected_col = salve.resolved_spec.color
        assert_true (d.liquid_color.r - expected_col.r).abs < 0.02_f64 && (d.liquid_color.g - expected_col.g).abs < 0.02_f64, "PotionSplashDecal must inherit the shattered potion's liquid_color"
        prev_drip = d.drip_progress
        d.step_decal!(0.25_f32)
        assert_true d.drip_progress > prev_drip, "Stepping PotionSplashDecal must advance downward wall drip_progress"

        # Verify default 60s full-opacity life followed by 5s smooth fade-out and SceneTree cleanup
        assert_true (d.lifetime - 60.0_f32).abs < 0.001_f32, "Spawned PotionSplashDecal must default to 60.0s lifetime"
        assert_true (d.fade_duration - 5.0_f32).abs < 0.001_f32, "Spawned PotionSplashDecal must default to 5.0s fade_duration"
        d._process(59.75) # elapsed == 60.0s -> still 100% opaque and processing
        assert_true (d.fade_alpha - 1.0_f32).abs < 0.001_f32 && !d.finished?, "PotionSplashDecal must stay at full opacity through 60.0s of life"
        assert_true d.is_processing, "PotionSplashDecal must remain processing after drip settles so 60s fade timer runs"
        d._process(2.5) # elapsed == 62.5s -> halfway through 5.0s fade
        assert_true (d.fade_alpha - 0.50_f32).abs < 0.02_f32 && !d.finished?, "PotionSplashDecal must be ~50% faded at 62.5s (got #{d.fade_alpha})"
        if smat = d.splash_shader_material
          sh_fade = smat.call("get_shader_parameter", "fade_alpha").as_f64
          assert_true (sh_fade - 0.50_f64).abs < 0.02_f64, "ShaderMaterial fade_alpha uniform must update during 5s fade-out (got #{sh_fade})"
        end
        d._process(2.5) # elapsed == 65.0s -> finished & queued for deletion
        assert_true d.finished? && d.fade_alpha <= 0.0001_f32, "PotionSplashDecal must finish and reach 0 alpha after 60s life + 5s fade"
        assert_true d.is_queued_for_deletion, "Finished PotionSplashDecal must queue_free itself to clean up old spills"
      end

      # 2. Boomshine shatters onto floor AND triggers ExplosionVfx detonation
      bomb = Godot.create(WorldIngredient)
      bomb.ingredient_id = "bombshine"
      stage.add_child(bomb)
      bomb._ready
      bomb_hit = bomb.handle_potion_collision_impact!(
        9.5_f32,
        Godot::Vector3.new(1.5_f32, 0.0_f32, -1.0_f32),
        Godot::Vector3::UP,
        Godot::Vector3.new(2.5_f32, -9.0_f32, 0.0_f32),
        stage
      )
      assert_true bomb_hit && bomb.shattered? && bomb.detonated?, "Boomshine impact must shatter flask and detonate"
      assert_not_nil bomb.last_splash_decal, "Boomshine shatter must also project golden liquid splash decal"
      if bd = bomb.last_splash_decal
        assert_true bd.wall_steepness < 0.01_f32, "Floor splash decal must have zero wall_steepness"
      end
      saw_vfx = (stage * "**").any? { |n| !n.godot_as?(ExplosionVfx).nil? }
      assert_true saw_vfx, "Boomshine shatter must still spawn ExplosionVfx"
    ensure
      stage.free
    end
  end

  test "Held PotionOrb shaking maintains fixed 272x246 SubViewport, zero mid-frame transform conflict, and framerate-independent smooth motion" do
    ph_packed = Godot::ResourceLoader.load("res://scenes/player_hands.tscn").godot_as?(Godot::PackedScene)
    assert_not_nil ph_packed, "res://scenes/player_hands.tscn must load"
    if ps = ph_packed
      ph = ps.instantiate.godot_as?(PlayerHands)
      assert_not_nil ph, "player_hands.tscn must instantiate as PlayerHands"
      if hands = ph
        root.add_child(hands)
        begin
          vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
          orb = hands.equip_orb!(Alchemy::HandSide::Right)
          assert_not_nil orb, "PotionOrb must equip into Right Hand"
          if o = orb
            holder = o.orb_holder_control
            subvp = o.orb_subviewport
            assert_not_nil holder, "OrbHolder must exist"
            assert_not_nil subvp, "OrbViewport must exist"
            if (h_ctrl = holder) && (svp = subvp)
              if svc = h_ctrl.godot_as?(Godot::SubViewportContainer)
                assert_false svc.is_stretch_enabled, "OrbHolder SubViewportContainer must disable stretch to prevent 271<->272 Vulkan render-target resizing"
              end

              assert_true o.feed_recipe_ingredient_id("greenleaf")
              assert_true hands.begin_use!(Alchemy::HandSide::Right)

              # Step 24 frames at low FPS (dt = 0.045s) AND 60 frames at high FPS (dt = 1/240s)
              # verifying zero single-frame >95px Nyquist snap, fixed 272x246 SubViewport, and 1:1 HoldMarker grip lock
              prev_pos = h_ctrl.get_position
              24.times do |i|
                dt_low = 0.045
                dx = Math.cos(i.to_f32 * 0.55_f32).to_f32 * 45.0_f32
                dy = Math.sin(i.to_f32 * 0.70_f32).to_f32 * 20.0_f32
                hands.feed_use_mouse_delta!(Alchemy::HandSide::Right, dx, dy, vp)

                pos_before_orb = h_ctrl.get_position
                o._process(dt_low)
                # PotionOrb._process must NOT overwrite OrbHolder with stale previous-frame transform when managed_by_hands
                assert_true (h_ctrl.get_position - pos_before_orb).length < 0.01_f32, "PotionOrb._process must not write stale OrbHolder transform when managed by PlayerHands"

                hands._process(dt_low)
                cur_pos = h_ctrl.get_position
                step_jump = (cur_pos - prev_pos).length
                assert_true step_jump < 95.0_f32, "OrbHolder must move smoothly without alternating-frame Nyquist strobe jumps (got #{step_jump} px jump)"
                assert_eq svp.get_size.x, 272_i32, "OrbViewport width must stay strictly 272 during shaking"
                assert_eq svp.get_size.y, 246_i32, "OrbViewport height must stay strictly 246 during shaking"

                if (rspr = hands.hand_sprite_for(Alchemy::HandSide::Right)) && (rmark = hands.hold_marker_for(Alchemy::HandSide::Right))
                  hm_now = rspr.get_transform * rmark.get_position
                  grip_now = cur_pos + PotionOrb.grip_pivot
                  assert_true (hm_now - grip_now).length < 0.25_f32, "OrbHolder grip #{grip_now} must lock 1:1 to HoldMarker #{hm_now}"
                end
                prev_pos = cur_pos
              end

              60.times do |i|
                dt_hi = 1.0 / 240.0
                dx = Math.cos(i.to_f32 * 0.14_f32).to_f32 * 14.0_f32
                hands.feed_use_mouse_delta!(Alchemy::HandSide::Right, dx, 0.0_f32, vp)
                o._process(dt_hi)
                hands._process(dt_hi)
                assert_eq svp.get_size.x, 272_i32, "OrbViewport width must stay strictly 272 at 240 FPS"
                assert_eq svp.get_size.y, 246_i32, "OrbViewport height must stay strictly 246 at 240 FPS"
              end

              hands.end_use!(Alchemy::HandSide::Right, vp)
            end
          end
        ensure
          hands.free
        end
      end
    end
  end

  test "main_menu.tscn, credits.tscn, and PauseMenuController run live with Resolution & Controls options and zero lsdjam options" do
    GameSettings.persistence_enabled = false
    GameSettings.reset_defaults!
    begin
      # 1. Verify standalone res://scenes/credits.tscn contains exact credits text and scrolls upward
      credits_packed = Godot::ResourceLoader.load("res://scenes/credits.tscn").godot_as?(Godot::PackedScene)
      assert_not_nil credits_packed, "res://scenes/credits.tscn must load as PackedScene"
      if cp = credits_packed
        c_inst = cp.instantiate.godot_as?(CreditsScene)
        assert_not_nil c_inst, "credits.tscn root must instantiate as CreditsScene"
        if cs = c_inst
          cs.standalone_scene_change = false
          root.add_child(cs)
          begin
            rtl_opt = cs.credits_label
            assert_not_nil rtl_opt, "credits.tscn must provide CreditsText as RichTextLabel"
            if rtl = rtl_opt
              assert_true rtl.using_bbcode?, "CreditsText RichTextLabel must have bbcode_enabled = true"
            end

            txt = cs.credits_text
            assert_true txt.includes?("[b]CREDITS[/b]\n\n"), "credits.tscn must include bold CREDITS heading followed by full blank line"
            assert_true txt.includes?("[b]sol.vin[/b]\nProgramming\nPotion Orb VA"), "credits.tscn must include stacked bold sol.vin BBCode block"
            assert_true txt.includes?("[b]null[/b]\nArt\nConcept"), "credits.tscn must include stacked bold null BBCode block"
            assert_true txt.includes?("[b]Lighthoof Dryden[/b]\nWizard"), "credits.tscn must include stacked bold Lighthoof Dryden BBCode block"

            parsed = cs.parsed_credits_text
            assert_false parsed.includes?("[b]"), "BBCode tags must be parsed and stripped from rendered text"
            assert_true parsed.includes?("sol.vin\nProgramming\nPotion Orb VA"), "Parsed BBCode credits must preserve stacked roles"

            y0 = cs.scroll_y
            cs.step_scroll!(0.5_f32)
            assert_true cs.scroll_y < y0 - 20.0_f32, "CreditsScene must scroll text upward over time"
            assert_not_nil cs.back_button, "credits.tscn must provide BackButton"
            assert_false cs.showing_final_screen?, "FinalScreen must remain hidden while credits are still scrolling"

            # Verify Steam title art textures & headings on FinalScreen
            assert_eq cs.thanks_heading_text, "Thanks for playing!", "FinalScreen must display 'Thanks for playing!'"
            assert_eq cs.other_games_heading_text, "Check out our other games", "FinalScreen must display 'Check out our other games'"
            so_art = cs.solo_oasis_art
            di_art = cs.disinherited_art
            assert_not_nil so_art, "credits.tscn must include SoloOasisButton/Art TextureRect"
            assert_not_nil di_art, "credits.tscn must include DisinheritedButton/Art TextureRect"
            if (sa = so_art) && (da = di_art)
              so_tex = sa.get_texture
              di_tex = da.get_texture
              assert_true !so_tex.pointer.null? && so_tex.get_width == 460_i64 && so_tex.get_height == 215_i64, "Solo Oasis Steam title art must load at 460x215"
              assert_true !di_tex.pointer.null? && di_tex.get_width == 460_i64 && di_tex.get_height == 215_i64, "Disinherited Steam title art must load at 460x215"
            end

            # Finish scroll -> verify flash & FinalScreen reveal + clickable Steam buttons
            cs.external_links_enabled = false
            assert_true cs.step_scroll!(25.0_f32), "Stepping past end of credits must complete scroll"
            assert_true cs.showing_final_screen?, "Completing scroll must show FinalScreen"
            assert_true cs.flash_alpha > 0.80_f32, "Completing scroll must trigger screen flash"
            if fs = cs.final_screen
              assert_true fs.is_visible, "FinalScreen container must become visible after scroll completes"
            end
            cs.step_flash!(0.60_f32)
            assert_true cs.flash_alpha <= 0.001_f32, "Flash overlay must decay cleanly to transparent"

            if sb = cs.solo_oasis_button
              sb.emit_signal("pressed")
            end
            if db = cs.disinherited_button
              db.emit_signal("pressed")
            end
            assert_eq cs.opened_urls, [
              "https://store.steampowered.com/app/4903000/Solo_Oasis__Unlimited_Places/",
              "https://store.steampowered.com/app/2935710/Disinherited/",
            ], "Clicking Steam title art cards must open Solo Oasis first and Disinherited second"
          ensure
            cs.free
          end
        end
      end

      # 2. Verify res://scenes/main_menu.tscn loads 3D world, glides MenuCameraRig, exposes Resolution & Controls without lsdjam options, opens Credits, starts game, and pauses
      mm_packed = Godot::ResourceLoader.load("res://scenes/main_menu.tscn").godot_as?(Godot::PackedScene)
      assert_not_nil mm_packed, "res://scenes/main_menu.tscn must load as PackedScene"
      if mp = mm_packed
        mm_inst = mp.instantiate.godot_as?(MainMenuScene)
        assert_not_nil mm_inst, "main_menu.tscn root must instantiate as MainMenuScene"
        if mms = mm_inst
          mms.auto_quit_on_exit = false
          root.add_child(mms)
          begin
            assert_true mms.in_main_menu, "MainMenuScene must start in main menu mode"
            ov = mms.overlay
            assert_not_nil ov, "MainMenuScene must mount GameMenuOverlay"
            if overlay = ov
              assert_eq overlay.visible_menu_button_labels, ["Start Game", "Options", "Credits", "Exit Game"], "Main Menu must display Start Game, Options, Credits, Exit Game"

              # Open Options and audit all labels across GENERAL and CONTROLS tabs
              overlay.set_options_open(true, immediate: true)
              all_lbls = overlay.all_option_labels
              assert_true all_lbls.includes?("Fullscreen"), "Options must include Fullscreen"
              assert_true all_lbls.includes?("Resolution"), "Options must include Resolution"
              assert_true all_lbls.includes?("Render Scale"), "Options must include Render Scale"
              assert_true all_lbls.includes?("VSync"), "Options must include VSync"
              assert_true all_lbls.includes?("Master Volume"), "Options must include Master Volume"
              assert_true all_lbls.includes?("Mouse Sensitivity"), "Options must include Mouse Sensitivity"
              assert_true all_lbls.includes?("Field of View"), "Options must include Field of View"
              assert_true all_lbls.includes?("Use / Shake Left Hand"), "Controls tab must include Use / Shake Left Hand"
              assert_true all_lbls.includes?("Use / Shake Right Hand"), "Controls tab must include Use / Shake Right Hand"
              assert_true all_lbls.includes?("Left Hand (Pick Up / Throw)"), "Controls tab must include Left Hand (Pick Up / Throw)"

              # Must NOT contain any lsdjam_2026 options!
              forbidden = [
                "Mobile Fast Shader",
                "Performance Overlay",
                "Speech Volume",
                "Toggle Tape Inspect (TAB)",
                "Touch Controls",
                "TAPE DECK INSPECT SHORTCUTS",
              ]
              forbidden.each do |bad|
                assert_false all_lbls.includes?(bad), "Options menu must not include lsdjam-specific option '#{bad}'"
              end

              # Test interactive key rebinding on CONTROLS tab
              overlay.switch_options_tab!(OptionsTab::CONTROLS)
              assert_true overlay.begin_rebind!("use_left", controller: false), "Controls tab must enter rebind listening mode for use_left"
              key_z = Godot::InputEventKey.create
              key_z.ensure_ref_initialized!
              key_z.set_pressed(true)
              key_z.set_physical_keycode(Godot::Key::Z)
              key_z.set_keycode(Godot::Key::Z)
              assert_true overlay.handle_rebind_input_event!(key_z), "Rebind listener must capture Z key press"
              key_z.unreference
              assert_false overlay.is_listening_for_rebind?, "Rebind listener must exit after capturing key"
              assert_eq InputBindings.kbm_binding_for("use_left").code, Godot::Key::Z.value, "use_left must rebind to Key::Z"
              overlay.trigger_reset_controls!
              assert_eq InputBindings.kbm_binding_for("use_left").code, Godot::Key::Q.value, "Reset Controls must restore use_left to Key::Q"
              overlay.set_options_open(false, immediate: true)
            end

            # Open Credits from Main Menu and close back to Main Menu
            opened_cs = mms.open_credits!
            assert_not_nil opened_cs, "MainMenuScene#open_credits! must instantiate CreditsScene"
            assert_true mms.credits_open?, "MainMenuScene must report credits_open? == true"
            if ocs = opened_cs
              assert_true ocs.credits_text.includes?("[b]Lighthoof Dryden[/b]\nWizard"), "Opened credits must load BBCode credits.tscn text"
              ocs.close_credits!
            end
            assert_false mms.credits_open?, "Closing CreditsScene must return cleanly to MainMenuScene"
            assert_true mms.in_main_menu, "MainMenuScene must remain active after closing Credits"

            # Start Game -> transitions SUCCCharacter to PLAYING, shows PlayerHands, and enables PauseMenuController
            assert_true mms.start_game!, "MainMenuScene#start_game! must succeed"
            assert_false mms.in_main_menu, "MainMenuScene must leave main menu on Start Game"
            if world = mms.world_instance.try(&.godot_as?(MainNode))
              if player = world.find_world_player
                assert_eq player.game_state, SUCC::GameState::PLAYING, "Start Game must transition SUCCCharacter to PLAYING"
                if hands = player.get_node_or_null("PlayerHands").try(&.godot_as?(PlayerHands))
                  assert_true hands.is_visible, "Start Game must make PlayerHands visible"
                end
              end

              assert_true world.pause_game!, "MainNode#pause_game! must pause active gameplay"
              assert_true world.is_game_paused?, "MainNode must report paused state"
              if pmc = world.pause_menu_controller
                if pov = pmc.overlay
                  assert_eq pov.visible_menu_button_labels, ["Resume Game", "Options", "Main Menu", "Exit Game"], "Pause Menu must display Resume Game, Options, Main Menu, Exit Game"
                end
              end
              assert_true world.resume_game!, "MainNode#resume_game! must resume gameplay cleanly"
              assert_false world.is_game_paused?, "MainNode must clear paused state after resume"
            end
          ensure
            root.get_tree.set_pause(false)
            mms.free
          end
        end
      end
    ensure
      GameSettings.reset_defaults!
      GameSettings.persistence_enabled = true
    end
  end

  test "DialogLine, Conversation, PotionOrbVoiceBank, DialogHandler buses, 26 .tres voice clips, and live PotionOrb/WorldPotionOrb voice_glow" do
    [
      "DialogLine",
      "Conversation",
      "IngredientDialogEntry",
      "PotionOrbVoiceBank",
      "WizardVoiceBank",
      "DialogHandler",
    ].each do |cls|
      assert_true Godot::ClassDB.class_exists(cls), "#{cls} must be registered in Godot ClassDB"
    end

    handler = Godot.create(DialogHandler)
    root.add_child(handler)
    begin
      # 1. Verify dedicated character voice buses exist on AudioServer and send to SFX
      [Dialog::POTION_ORB_BUS, Dialog::WIZARD_BUS, Dialog::DEMON_ORB_BUS].each do |bus_name|
        b_idx = Godot::AudioServer.get_bus_index(bus_name)
        assert_true b_idx >= 0_i64, "AudioServer must create character bus '#{bus_name}'"
        assert_eq Godot::AudioServer.get_bus_send(b_idx), GameSettings::SFX_BUS, "Character bus '#{bus_name}' must route to SFX"
      end

      # 2. Verify 2D & 3D character audio slots for PotionOrb, Wizard, and DemonOrb + subtitle overlay
      [Dialog::Character::PotionOrb, Dialog::Character::Wizard, Dialog::Character::DemonOrb].each do |ch|
        assert_not_nil handler.player_2d_for(ch), "DialogHandler must create 2D AudioStreamPlayer for #{ch}"
        assert_not_nil handler.player_3d_for(ch), "DialogHandler must create 3D AudioStreamPlayer3D for #{ch}"
      end
      assert_not_nil handler.get_node_or_null("DialogSubtitlesLayer"), "DialogHandler must mount DialogSubtitlesLayer"

      # 3. Verify all 26 .tres DialogLine resources & master potion_orb_voices.tres load valid AudioStreams & captions
      Dialog::POTION_ORB_CLIPS.each do |clip_id, meta|
        assert_true Godot::ResourceLoader.exists(meta.resource_path), "DialogLine resource #{meta.resource_path} must exist"
        loaded_line = Dialog.load_or_build_orb_line(clip_id)
        assert_not_nil loaded_line, "Dialog.load_or_build_orb_line('#{clip_id}') must succeed"
        if dl = loaded_line
          assert_eq dl.effective_id, clip_id, "DialogLine effective_id must match #{clip_id}"
          assert_false dl.caption.strip.empty?, "DialogLine #{clip_id} must have a non-empty subtitle caption"
          stream = dl.resolve_audio_stream
          assert_not_nil stream, "DialogLine #{clip_id} must resolve a valid AudioStream from #{meta.audio_path}"
          assert_true dl.effective_duration > 0.20_f32, "DialogLine #{clip_id} AudioStream must report real duration > 0.2s (got #{dl.effective_duration})"
        end
      end

      bank = PotionOrbVoiceBank.load_master(reload: true)
      assert_eq Dialog::POTION_ORB_CLIPS.size, 37, "POTION_ORB_CLIPS must register all 37 gameplay clips"
      assert_eq bank.impact_lines.size, 3, "PotionOrbVoiceBank must load 3 impact lines (oof, owwie, ouch)"
      assert_eq bank.failed_brew_lines.size, 6, "PotionOrbVoiceBank must load 6 failed_brew lines"
      assert_eq bank.dizzy_lines.size, 3, "PotionOrbVoiceBank must load 3 post-shake dizzy lines (dizzy1..3)"
      assert_eq bank.seed_pickup_lines.size, 3, "PotionOrbVoiceBank must load 3 seed pickup lines (thats_a_seed1..3)"
      assert_eq bank.congrats_line.try(&.effective_id), "congrats", "PotionOrbVoiceBank must bind congrats_line"
      assert_not_nil bank.eat_line_for("greenleaf"), "VoiceBank must map greenleaf eat -> tastes_like_green"
      assert_eq bank.eat_line_for("eye_of_beholding").try(&.effective_id), "tastes_like_grape", "VoiceBank must map eye_of_beholding eat -> tastes_like_grape"
      assert_eq bank.eat_line_for("imps_tail").try(&.effective_id), "tastes_like_ass", "VoiceBank must map imps_tail eat -> tastes_like_ass"
      assert_eq bank.eat_line_for("skullcap").try(&.effective_id), "tastes_like_blue", "VoiceBank must map skullcap eat -> tastes_like_blue"
      assert_not_nil bank.eat_line_for("skullcap_paste"), "VoiceBank must map skullcap_paste eat -> tastes_like_mint"
      assert_not_nil bank.opposite_pickup_line_for("skullcap"), "VoiceBank must map opposite-hand skullcap -> ugh_skullcap"
      assert_eq bank.opposite_pickup_line_for("eye_of_beholding").try(&.effective_id), "ooo_eye_of_beholder", "VoiceBank must map opposite-hand eye_of_beholding -> ooo_eye_of_beholder"
      assert_eq bank.opposite_pickup_line_for("imps_tail").try(&.effective_id), "ooo_imps_tail", "VoiceBank must map opposite-hand imps_tail -> ooo_imps_tail"
      assert_eq bank.opposite_pickup_line_for("mandrake").try(&.effective_id), "mandrake_crying", "VoiceBank must map opposite-hand mandrake -> mandrake_crying"
      assert_eq bank.vomit_line.try(&.effective_id), "vomit", "VoiceBank must bind vomit_line"
      assert_eq bank.throw_plea_line.try(&.effective_id), "oh_god_please_dont_throw_me", "VoiceBank must bind throw_plea_line"

      # 3b. Verify all 160 Wizard gameplay .tres/.ogg clips & wizard_voices.tres load valid AudioStreams & captions
      assert_eq Dialog::WIZARD_BREW_CLIPS.size, 160, "WIZARD_BREW_CLIPS must register all 160 gameplay Wizard clips"
      Dialog::WIZARD_BREW_CLIPS.each do |stem, wmeta|
        assert_true Godot::ResourceLoader.exists(wmeta.resource_path), "Wizard DialogLine resource #{wmeta.resource_path} must exist"
        wline = Dialog.load_or_build_wizard_brew_line(stem)
        assert_not_nil wline, "Dialog.load_or_build_wizard_brew_line('#{stem}') must succeed"
        if wl = wline
          assert_eq wl.effective_id, wmeta.line_id, "Wizard DialogLine effective_id must match #{wmeta.line_id}"
          assert_eq wl.speaker, Dialog::Character::Wizard, "Wizard DialogLine speaker must be Wizard"
          assert_false wl.caption.strip.empty?, "Wizard DialogLine #{stem} must have a non-empty subtitle caption"
          assert_not_nil wl.resolve_audio_stream, "Wizard DialogLine #{stem} must resolve a valid AudioStream from #{wmeta.audio_path}"
          assert_true wl.effective_duration > 0.35_f32, "Wizard DialogLine #{stem} AudioStream must report real duration > 0.35s (got #{wl.effective_duration})"
        end
      end
      assert_true Godot::ResourceLoader.exists(Dialog::WIZARD_VOICE_BANK_PATH), "res://resources/dialog/wizard_voices.tres must exist"
      wiz_bank = WizardVoiceBank.load_master(reload: true)
      assert_eq wiz_bank.success_lines.size, 8, "WizardVoiceBank must load 8 success_lines (success1..7 + wow)"
      assert_eq wiz_bank.failure_lines.size, 15, "WizardVoiceBank must load 15 failure_lines (failure1..6 + foul_brew1..9)"
      assert_eq wiz_bank.explosion_lines.size, 5, "WizardVoiceBank must load 5 explosion_lines"
      assert_eq wiz_bank.killing_spider_lines.size, 3, "WizardVoiceBank must load 3 killing_spider_lines"
      assert_eq wiz_bank.stink_lines.size, 7, "WizardVoiceBank must load 7 stink_lines"
      assert_eq wiz_bank.third_eye_lines.size, 6, "WizardVoiceBank must load 6 third_eye_lines"
      assert_eq wiz_bank.fourth_wall_lines.size, 5, "WizardVoiceBank must load 5 fourth_wall_lines"
      assert_eq wiz_bank.seller_knocks_lines.size, 5, "WizardVoiceBank must load 5 seller_knocks_lines"
      assert_true wiz_bank.substance_brew_entries.size >= 57, "WizardVoiceBank must populate substance_brew_entries for all potions & pastes"
      assert_eq wiz_bank.ingredient_pickup_entries.size, 8, "WizardVoiceBank must populate ingredient_pickup_entries for all 8 raw ingredients"
      assert_eq wiz_bank.wow_line.try(&.effective_id), "wizard_wow", "WizardVoiceBank must bind wow_line"

      # 4. Verify live held PotionOrb & 3D WorldPotionOrb pulse `voice_glow` shader uniform and 3D `OrbVoiceLight`!
      orb_packed = Godot::ResourceLoader.load("res://scenes/potion_orb.tscn").godot_as?(Godot::PackedScene)
      assert_not_nil orb_packed, "res://scenes/potion_orb.tscn must load"
      if op = orb_packed
        held_orb = op.instantiate.godot_as?(PotionOrb)
        assert_not_nil held_orb, "potion_orb.tscn must instantiate as PotionOrb"
        if ho = held_orb
          root.add_child(ho)
          begin
            assert_true ho.feed_recipe_ingredient_id("greenleaf"), "Feeding greenleaf must succeed"
            assert_eq ho.last_dialog_line_id, "tastes_like_green", "Feeding greenleaf must trigger tastes_like_green"
            handler.step_dialog!(0.05_f32)
            ho._process(0.05)
            assert_true ho.current_voice_glow > 0.08_f32, "Held PotionOrb current_voice_glow must pulse > 0 while speaking (got #{ho.current_voice_glow})"
            if spr = ho.get_node_or_null("OrbHolder/OrbViewport/OrbSprite").try(&.godot_as?(Godot::Sprite2D))
              if smat = spr.get_material.try(&.godot_as?(Godot::ShaderMaterial))
                vg_param = smat.call("get_shader_parameter", "voice_glow").as_f64
                assert_true vg_param > 0.08_f64, "Held PotionOrb shader uniform voice_glow must update > 0 while speaking (got #{vg_param})"
              end
            end
          ensure
            ho.free
          end
        end
      end

      handler.stop_all!
      w_orb = Godot.create(WorldPotionOrb)
      root.add_child(w_orb)
      begin
        w_orb._ready
        vlight = w_orb.orb_voice_light
        assert_not_nil vlight, "WorldPotionOrb must build child OrbVoiceLight (OmniLight3D)"
        if vl = vlight
          assert_false vl.is_visible, "OrbVoiceLight must be hidden while silent"
        end

        w_orb.seed_launch_velocity!(Godot::Vector3.new(0.0_f32, 1.0_f32, -5.0_f32))
        w_orb.handle_collision_impact!(3.5_f32)
        assert_true Dialog::IMPACT_LINE_IDS.includes?(w_orb.last_dialog_line_id), "Thrown WorldPotionOrb impact must play oof/owwie/ouch"
        handler.step_dialog!(0.05_f32)
        w_orb.simulate_world_step!(0.05_f32)
        assert_true w_orb.current_voice_glow > 0.08_f32, "WorldPotionOrb current_voice_glow must pulse > 0 while speaking"
        if smat = w_orb.world_shader_material
          vg_w = smat.call("get_shader_parameter", "voice_glow").as_f64
          assert_true vg_w > 0.08_f64, "WorldPotionOrb shader uniform voice_glow must update > 0 while speaking"
        end
        if vl = vlight
          assert_true vl.is_visible, "OrbVoiceLight must turn visible while WorldPotionOrb speaks"
          assert_true vl.get_param(Godot::Light3D::Param::ParamEnergy) > 0.15_f64, "OrbVoiceLight energy must pulse with voice volume"
        end

        handler.stop_all!
        w_orb.simulate_world_step!(0.05_f32)
        assert_true w_orb.current_voice_glow <= 0.001_f32, "WorldPotionOrb voice_glow must return to 0 when speech stops"
        if vl = vlight
          assert_false vl.is_visible, "OrbVoiceLight must hide again when speech stops"
        end
      ensure
        w_orb.free
      end

      # 5. Verify compact shrink-to-fit SubtitlePanel sizing across short, medium, and long captions
      sub_panel = handler.subtitle_panel
      assert_not_nil sub_panel, "DialogHandler must expose compact SubtitlePanel"
      if sp = sub_panel
        oof_line = Dialog.load_or_build_orb_line("oof").not_nil!
        green_line = Dialog.load_or_build_orb_line("tastes_like_green").not_nil!
        skull_line = Dialog.load_or_build_orb_line("ugh_skullcap").not_nil!

        handler.stop_all!
        assert_true handler.play_line(oof_line, Dialog::Priority::OutcomeReaction), "oof line must play"
        oof_min = sp.get_combined_minimum_size
        assert_true oof_min.x < 130.0_f32 && oof_min.y < 52.0_f32, "Short 'Oof!' caption box must shrink tightly around text (got #{oof_min})"

        handler.stop_all!
        assert_true handler.play_line(green_line, Dialog::Priority::OutcomeReaction), "tastes_like_green line must play"
        green_min = sp.get_combined_minimum_size
        assert_true green_min.x > oof_min.x + 30.0_f32 && green_min.x < 250.0_f32, "Medium 'Tastes like... green.' caption box must fit text width snugly (got #{green_min})"

        handler.stop_all!
        assert_true handler.play_line(skull_line, Dialog::Priority::OutcomeReaction), "ugh_skullcap line must play"
        skull_min = sp.get_combined_minimum_size
        assert_true skull_min.x > green_min.x && skull_min.x <= 425.0_f32, "Long 'Ugh, Skullcap?...' caption box must wrap cleanly <= 425px instead of fixed 620px (got #{skull_min})"
      end

      # 6. Verify saved non_interruptible .tres flags & 3-character simultaneous stacked subtitles live in Godot
      vomit_dl = Dialog.load_or_build_orb_line("vomit").not_nil!
      ouch_dl = Dialog.load_or_build_orb_line("ouch").not_nil!
      wow_dl = Dialog.load_or_build_wizard_brew_line("wow").not_nil!
      dseed_dl = Dialog.load_or_build_demon_orb_line("demon_seed").not_nil!
      assert_true vomit_dl.non_interruptible, "vomit.tres must be marked non_interruptible"
      assert_true ouch_dl.non_interruptible, "ouch.tres must be marked non_interruptible"
      assert_true wow_dl.non_interruptible, "wizard/wow.tres must be marked non_interruptible"
      assert_true dseed_dl.non_interruptible, "demon_orb/demon_seed.tres must be marked non_interruptible"

      handler.stop_all!
      wiz_boast = Dialog.load_or_build_wizard_brew_line("success1").not_nil!
      assert_true handler.play_line(wiz_boast, Dialog::Priority::OutcomeReaction), "Wizard success1 must play"
      assert_true handler.play_line(dseed_dl, Dialog::Priority::OutcomeReaction), "DemonOrb non-interruptible demon_seed must play concurrently over Wizard"
      assert_true handler.play_orb_spit_overlay!(vomit_dl), "PotionOrb vomit must play concurrently over Wizard and DemonOrb"
      assert_eq handler.visible_subtitle_count, 3, "All 3 character subtitle panels must be visible simultaneously"

      Dialog::ALL_CHARACTERS.each do |ch|
        ch_panel = handler.subtitle_panel_for(ch)
        assert_not_nil ch_panel, "DialogHandler must provide dedicated SubtitlePanel for #{ch}"
        if cp = ch_panel
          assert_true cp.is_visible, "SubtitlePanel for #{ch} must be visible when all 3 characters speak simultaneously"
        end
      end
    ensure
      handler.stop_all!
      handler.free
    end
  end

  test "NovaCut-Regular.ttf is configured globally and used across menus, credits BBCode, subtitles, discovery popup, and Potionomicon pages" do
    ps = Godot::Object.new(Godot::ProjectSettings.singleton_ptr)
    assert_eq ps.call("get_setting", "gui/theme/custom_font").as_s, GameSettings::GAME_FONT_PATH, "project.godot must set gui/theme/custom_font to NovaCut-Regular.ttf"
    assert_eq ps.call("get_setting", "gui/theme/custom").as_s, GameSettings::GAME_THEME_PATH, "project.godot must set gui/theme/custom to game_theme.tres"

    nova_font = GameSettings.game_font
    assert_not_nil nova_font, "NovaCut-Regular.ttf must load as Godot::Font"
    nf = nova_font.not_nil!

    fallback_f = Godot::ThemeDB.get_fallback_font
    assert_true !fallback_f.pointer.null? && fallback_f.resource_path == GameSettings::GAME_FONT_PATH, "ThemeDB fallback_font must be NovaCut-Regular.ttf (got #{fallback_f.resource_path})"

    proj_theme = Godot::ThemeDB.get_project_theme
    assert_true !proj_theme.pointer.null? && proj_theme.get_default_font.resource_path == GameSettings::GAME_FONT_PATH, "Project Theme default_font must be NovaCut-Regular.ttf"

    # 1. DialogHandler subtitle labels
    dh = Godot.create(DialogHandler)
    root.add_child(dh)
    begin
      if spk = dh.subtitle_speaker_label
        assert_eq spk.get_theme_default_font.resource_path, GameSettings::GAME_FONT_PATH, "Dialog SpeakerLabel must use NovaCut-Regular.ttf"
      end
      if cap = dh.subtitle_caption_label
        assert_eq cap.get_theme_default_font.resource_path, GameSettings::GAME_FONT_PATH, "Dialog CaptionLabel must use NovaCut-Regular.ttf"
      end
    ensure
      dh.free
    end

    # 2. Main Menu / Options overlay & Credits BBCode RichTextLabel (including bold FontVariation!)
    ov = Godot.create(GameMenuOverlay)
    root.add_child(ov)
    begin
      ov.set_options_open(true, immediate: true)
      if card = ov.options_panel
        assert_eq card.get_theme_default_font.resource_path, GameSettings::GAME_FONT_PATH, "GameMenuOverlay Options panel must use NovaCut-Regular.ttf"
      end
    ensure
      ov.free
    end

    credits_packed = Godot::ResourceLoader.load("res://scenes/credits.tscn").godot_as?(Godot::PackedScene)
    assert_not_nil credits_packed, "credits.tscn must load"
    if cp = credits_packed
      if cs = cp.instantiate.godot_as?(CreditsScene)
        cs.standalone_scene_change = false
        root.add_child(cs)
        begin
          if rtl = cs.credits_label
            normal_f = rtl.get_theme_font("normal_font", "RichTextLabel")
            bold_f = rtl.get_theme_font("bold_font", "RichTextLabel")
            assert_eq normal_f.resource_path, GameSettings::GAME_FONT_PATH, "Credits RichTextLabel normal_font must be NovaCut-Regular.ttf"
            if fv = bold_f.godot_as?(Godot::FontVariation)
              assert_eq fv.get_base_font.resource_path, GameSettings::GAME_FONT_PATH, "Credits RichTextLabel bold_font FontVariation must wrap NovaCut-Regular.ttf"
            else
              assert_eq bold_f.resource_path, GameSettings::GAME_FONT_PATH, "Credits RichTextLabel bold_font must use NovaCut-Regular.ttf"
            end
          end
        ensure
          cs.free
        end
      end
    end

    # 3. DiscoveryPopup & PotionomiconOverlay SubViewport page labels
    dp_packed = Godot::ResourceLoader.load("res://scenes/discovery_popup.tscn").godot_as?(Godot::PackedScene)
    assert_not_nil dp_packed, "discovery_popup.tscn must load"
    if dpp = dp_packed
      if dp = dpp.instantiate.godot_as?(DiscoveryPopup)
        root.add_child(dp)
        begin
          if ml = dp.get_node_or_null("BannerPanel/Margin/MessageLabel").try(&.godot_as?(Godot::Label))
            assert_eq ml.get_theme_default_font.resource_path, GameSettings::GAME_FONT_PATH, "DiscoveryPopup MessageLabel must use NovaCut-Regular.ttf"
          end
        ensure
          dp.free
        end
      end
    end

    book_ov = Godot.create(PotionomiconOverlay)
    root.add_child(book_ov)
    begin
      book_ov.open_for_hand!(Alchemy::HandSide::Left, Godot::Vector2.new(1152.0_f32, 648.0_f32))
      book_labels = book_ov.find_children("*", "Label", true, false)
      assert_true book_labels.size >= 3_i64, "PotionomiconOverlay must build SubViewport page Labels"
      i = 0_i64
      while i < book_labels.size
        if bl = book_labels[i].godot_as?(Godot::Label)
          assert_eq bl.get_theme_default_font.resource_path, GameSettings::GAME_FONT_PATH, "Potionomicon SubViewport Label #{bl.get_name} must inherit NovaCut-Regular.ttf"
        end
        i += 1_i64
      end
    ensure
      book_ov.free
    end
    assert_eq nf.resource_path, GameSettings::GAME_FONT_PATH
  end

  test "potion_orb_beam and potion_orb_home compile into start.tscn, render translucent downward beam, pull thrown WorldPotionOrb to home, and hover 25% of orb height" do
    assert_true Godot::ClassDB.class_exists("PotionOrbBeam"), "PotionOrbBeam must be registered in ClassDB"
    assert_true Godot::ClassDB.class_exists("PotionOrbHome"), "PotionOrbHome must be registered in ClassDB"

    # 1. Verify 7dayfps_fgd.tres includes potion_orb_beam & potion_orb_home without ingredient metadata tag
    sync_script = Godot::ResourceLoader.load("res://scripts/fgd_ingredient_sync.gd")
    fgd_res = Godot::ResourceLoader.load(Alchemy::DEFAULT_PROJECT_FGD_PATH)
    assert_false fgd_res.pointer.null?, "7dayfps_fgd.tres must load"
    fgd_info = sync_script.call("inspect_fgd_fixture", fgd_res).as_dict
    cnames = fgd_info["classnames"].as_a.map(&.as_s)
    tagged = fgd_info["ingredient_tagged"].as_a.map(&.as_s)
    assert_true cnames.includes?("potion_orb_beam"), "7dayfps_fgd.tres must register potion_orb_beam"
    assert_true cnames.includes?("potion_orb_home"), "7dayfps_fgd.tres must register potion_orb_home"
    assert_false tagged.includes?("potion_orb_beam"), "potion_orb_beam must not be tagged as an auto-deleted ingredient"
    assert_false tagged.includes?("potion_orb_home"), "potion_orb_home must not be tagged as an auto-deleted ingredient"

    # 2. Instantiate compiled res://scenes/levels/start.tscn and verify PotionOrbBeam & PotionOrbHome brush entities
    start_packed = Godot::ResourceLoader.load("res://scenes/levels/start.tscn").godot_as?(Godot::PackedScene)
    assert_not_nil start_packed, "res://scenes/levels/start.tscn must load"
    if sp = start_packed
      lvl = sp.instantiate
      root.add_child(lvl)
      begin
        found_beam : PotionOrbBeam? = nil
        found_home : PotionOrbHome? = nil
        (lvl * "**").each do |n|
          if b = n.godot_as?(PotionOrbBeam)
            found_beam = b
          elsif h = n.godot_as?(PotionOrbHome)
            found_home = h
          end
        end

        assert_not_nil found_beam, "Compiled start.tscn must contain PotionOrbBeam from swapped main.map brush"
        assert_not_nil found_home, "Compiled start.tscn must contain PotionOrbHome from swapped main.map brush"

        if (beam = found_beam) && (home = found_home)
          assert_not_nil beam.get_node_or_null(PotionOrbBeam::OUTER_MESH_NAME), "PotionOrbBeam must build translucent BeamOuterShaft mesh"
          assert_not_nil beam.get_node_or_null(PotionOrbBeam::CORE_MESH_NAME), "PotionOrbBeam must build translucent BeamInnerCore mesh"
          assert_not_nil beam.outer_beam_material, "PotionOrbBeam must bind potion_orb_beam.gdshader ShaderMaterial"
          assert_true beam.world_beam_aabb.size.y > 7.5_f32, "PotionOrbBeam brush AABB height must match ~8.5m shaft (got #{beam.world_beam_aabb.size.y})"

          # Authoring special/marking_red mesh on PotionOrbBeam must stay hidden at runtime
          beam.children.each do |ch|
            if mi = ch.godot_as?(Godot::MeshInstance3D)
              nm = mi.get_name.to_s
              if nm != PotionOrbBeam::OUTER_MESH_NAME && nm != PotionOrbBeam::CORE_MESH_NAME
                assert_false mi.is_visible, "Authoring marking brush mesh #{nm} must be hidden at runtime"
              end
            end
          end

          # 3. Verify throwing a WorldPotionOrb into PotionOrbBeam captures it, pulls it to PotionOrbHome, and hovers 25% of orb height
          beam.release_captured_orb!
          thrown_orb = Godot.create(WorldPotionOrb)
          lvl.add_child(thrown_orb)
          thrown_orb._ready

          wb = beam.world_beam_aabb
          entry_pt = Godot::Vector3.new(
            wb.position.x + wb.size.x * 0.5_f32,
            home.hover_center_world.y + 1.8_f32,
            wb.position.z + wb.size.z * 0.5_f32
          )
          thrown_orb.global_position = entry_pt
          thrown_orb.seed_launch_velocity!(Godot::Vector3.new(4.5_f32, -2.0_f32, -3.5_f32))

          assert_true beam.capture_orb!(thrown_orb), "PotionOrbBeam must capture thrown WorldPotionOrb"
          assert_true thrown_orb.captured_by_beam?, "Captured WorldPotionOrb must enter beam-capture mode"
          assert_true thrown_orb.get_gravity_scale.abs < 0.001_f64, "Captured WorldPotionOrb must zero gravity_scale while floating"

          dt = 1.0_f32 / 60.0_f32
          120.times do
            beam.step_beam_physics!(dt)
            thrown_orb.global_position = thrown_orb.global_position + thrown_orb.get_linear_velocity * dt
          end

          min_y = Float32::MAX
          max_y = -Float32::MAX
          240.times do
            beam.step_beam_physics!(dt)
            thrown_orb.global_position = thrown_orb.global_position + thrown_orb.get_linear_velocity * dt
            vis_y = thrown_orb.global_position.y + WorldPotionOrb::ORB_RADIUS
            min_y = Math.min(min_y, vis_y)
            max_y = Math.max(max_y, vis_y)
          end

          span = max_y - min_y
          expected_span = WorldPotionOrb::ORB_RADIUS * 2.0_f32 * 0.25_f32 # 0.095m
          mid_y = (min_y + max_y) * 0.5_f32
          assert_true (span - expected_span).abs < 0.006_f32, "Hovering WorldPotionOrb must oscillate 25% of orb height (~0.095m), got #{span}"
          assert_true (mid_y - home.hover_center_world.y).abs < 0.006_f32, "Hovering WorldPotionOrb visual center must center on PotionOrbHome (#{home.hover_center_world.y}), got #{mid_y}"
          assert_true (thrown_orb.global_position.x - home.hover_center_world.x).abs < 0.006_f32, "Hovering WorldPotionOrb X must align with PotionOrbHome"
          assert_true (thrown_orb.global_position.z - home.hover_center_world.z).abs < 0.006_f32, "Hovering WorldPotionOrb Z must align with PotionOrbHome"

          # 4. Verify picking up all WorldPotionOrb instances leaves O(1) zero-lag beam idle ticks,
          #    and throwing a new WorldPotionOrb across the beam auto-captures via WorldPotionOrb.active_world_orbs
          WorldPotionOrb.active_world_orbs.dup.each(&.free)
          assert_true WorldPotionOrb.active_world_orbs.empty?, "WorldPotionOrb registry must be empty when orb is held"
          t0 = Time.instant
          120.times { beam.step_beam_physics!(dt) }
          elapsed_ms = (Time.instant - t0).total_milliseconds
          assert_nil beam.captured_orb, "PotionOrbBeam must clear captured_orb once orb is picked up"
          assert_true elapsed_ms < 15.0_f64, "120 idle PotionOrbBeam physics ticks while holding orb must be O(1) (<15ms, took #{elapsed_ms.round(3)}ms)"

          fast_orb = Godot.create(WorldPotionOrb)
          lvl.add_child(fast_orb)
          fast_orb._ready
          beam_mid_y = home.hover_center_world.y + 1.0_f32
          fast_orb.global_position = Godot::Vector3.new(wb.position.x - 1.2_f32, beam_mid_y, wb.position.z + wb.size.z * 0.5_f32)
          beam.step_beam_physics!(dt)
          fast_orb.global_position = Godot::Vector3.new(wb.position.x + wb.size.x + 1.2_f32, beam_mid_y, wb.position.z + wb.size.z * 0.5_f32)
          beam.step_beam_physics!(dt)
          assert_true fast_orb.captured_by_beam?, "Fast-thrown WorldPotionOrb crossing beam must auto-capture via O(1) registry sweep"
        end
      ensure
        lvl.free
      end
    end
  end

  test "MusicManager discovers res://music .ogg tracks, starts automatically on Music bus, loops playlist, and naturally ducks on voice dialog" do
    assert_true ClassDB.class_exists("MusicManager"), "MusicManager must register in ClassDB"

    tracks = Audio.discover_music_tracks("res://music")
    assert_eq tracks.size, 4, "res://music must contain 4 Vindsvept .ogg tracks"
    tracks.each do |tp|
      st = Audio.load_music_stream(tp)
      assert_not_nil st, "Music track #{tp} must load as AudioStream"
      if s = st
        len = s.get_length.to_f32
        assert_true len > 60.0_f32, "Music track #{tp} must report full OGG length (>60s, got #{len}s)"
      end
    end

    mgr = Godot.create(MusicManager)
    dh = Godot.create(DialogHandler)
    assert_not_nil mgr, "MusicManager must instantiate"
    assert_not_nil dh, "DialogHandler must instantiate"

    if (m = mgr) && (h = dh)
      root.add_child(h)
      root.add_child(m)
      begin
        m.dialog_handler_override = h
        assert_true m.playing_playlist?, "MusicManager must auto-start playing playlist on _ready"
        assert_eq m.playlist.size, 4, "MusicManager playlist must load all 4 tracks"
        assert_eq m.current_track_index, 0, "MusicManager must start on track 0"
        assert_eq m.get_process_mode.value, Godot::Node::ProcessMode::ProcessModeAlways.value, "MusicManager must use ProcessModeAlways across pause/menus"

        sp = m.stream_player
        assert_not_nil sp, "MusicManager must build MusicStreamPlayer child"
        if player = sp
          assert_eq player.get_bus.to_s, GameSettings::MUSIC_BUS, "MusicStreamPlayer must route through Music bus"
          assert_false player.get_stream.pointer.null?, "MusicStreamPlayer must bind loaded AudioStreamOggVorbis"
        end

        dt = 1.0_f32 / 60.0_f32
        # Complete 1.6s startup fade-in
        120.times { m.step_music!(dt) }
        full_vol_db = m.effective_volume_db
        assert_true (full_vol_db - m.base_volume_db).abs < 0.05_f32, "MusicManager must fade smoothly up to base_volume_db (#{m.base_volume_db}), got #{full_vol_db}"

        # Trigger real Potion Orb voice line and verify smooth natural ducking on MusicStreamPlayer
        bank = PotionOrbVoiceBank.load_master
        eat_line = bank.eat_line_for("greenleaf")
        assert_not_nil eat_line, "tastes_like_green DialogLine must load"
        if line = eat_line
          assert_true h.play_line(line), "DialogHandler must play tastes_like_green"
          20.times do
            h.step_dialog!(dt)
            m.step_music!(dt)
          end
          ducked_db = m.effective_volume_db
          assert_true (full_vol_db - ducked_db) > 9.0_f32, "MusicManager must naturally duck >9 dB while voice speaks (full=#{full_vol_db}, ducked=#{ducked_db})"
          if player = sp
            assert_true (player.get_volume_db.to_f32 - ducked_db).abs < 0.05_f32, "MusicStreamPlayer volume_db must match ducked effective_volume_db"
          end

          h.stop_all!
          180.times { m.step_music!(dt) }
          recovered_db = m.effective_volume_db
          assert_true (recovered_db - full_vol_db).abs < 0.08_f32, "MusicManager must swell smoothly back to full volume after speech finishes (got #{recovered_db})"
        end

        # Verify seamless playlist advance & wrap-around loop (0 -> 1 -> 2 -> 3 -> 0)
        m.advance_to_next_track!
        assert_eq m.current_track_index, 1, "Playlist must advance to track 1"
        m.advance_to_next_track!
        assert_eq m.current_track_index, 2, "Playlist must advance to track 2"
        m.advance_to_next_track!
        assert_eq m.current_track_index, 3, "Playlist must advance to track 3"
        m.advance_to_next_track!
        assert_eq m.current_track_index, 0, "Playlist must loop back to track 0 after last track"
        assert_eq m.loop_count, 1, "Playlist loop_count must increment on wrap-around"
      ensure
        m.free
        h.free
      end
    end
  end

  test "PlantList master_plants.tres, plant_pot FGD, WorldSeed bowl planting, 2-minute vine0->vine1->vine2 growth, explosion immunity, and perennial vs single-harvest rules work live in Godot" do
    # 1. Verify master_plants.tres loads all 4 plants, seed textures, and vine0/vine1/vine2 textures
    plist = PlantList.load_master(reload: true)
    assert_eq plist.plants.size, 4, "master_plants.tres must contain 4 PlantDef entries"

    {
      {"greenleaf_plant", "greenleaf_seed", "greenleaf", 4_i64, true},
      {"honeyfrond_plant", "honeyfrond_seed", "honeyfrond", 2_i64, true},
      {"mandrake_plant", "babydrake", "mandrake", 1_i64, false},
      {"demonweed_plant", "demonseed", "demonweed", 1_i64, false},
    }.each do |(pid, sid, yid, ycount, regrows)|
      pdef = plist.find(pid)
      assert_not_nil pdef, "master_plants.tres must register #{pid}"
      if pd = pdef
        assert_eq pd.normalized_seed_id, sid, "#{pid} seed_id must equal #{sid}"
        assert_eq pd.normalized_yield_id, yid, "#{pid} yield_ingredient_id must equal #{yid}"
        assert_eq pd.yield_count, ycount, "#{pid} yield_count must equal #{ycount}"
        assert_eq pd.regrows_after_harvest, regrows, "#{pid} regrows_after_harvest must equal #{regrows}"
        assert_true (pd.grow_duration_sec - 120.0_f32).abs < 0.01_f32, "#{pid} must grow over 120s (2 minutes)"
        assert_not_nil pd.effective_seed_texture, "#{pid} must load seed texture for #{sid}"
        assert_not_nil pd.effective_vine_texture(0), "#{pid} must load vine0.png"
        assert_not_nil pd.effective_vine_texture(1), "#{pid} must load vine1.png"
        assert_not_nil pd.effective_vine_texture(2), "#{pid} must load vine2.png"
      end
    end

    # 2. Verify plant_pot.tres & FGD coexistence between IngredientList#sync_fgd_ingredients! and PlantList#sync_fgd_seeds!
    assert_true Godot::ResourceLoader.exists("res://fgd/plant_pot.tres"), "res://fgd/plant_pot.tres must exist"
    pot_fgd = Godot::ResourceLoader.load("res://fgd/plant_pot.tres")
    assert_false pot_fgd.pointer.null?, "plant_pot.tres must load"
    assert_eq pot_fgd.call("get", "classname").as_s, "plant_pot", "plant_pot.tres classname must be plant_pot"
    assert_eq pot_fgd.call("get", "node_class").as_s, "PlantPot", "plant_pot.tres node_class must be PlantPot"

    sync_script = Godot::ResourceLoader.load("res://scripts/fgd_ingredient_sync.gd")
    if raw_fixture = sync_script.call_obj("create_test_fgd_fixture")
      fgd_fix = Godot::Resource.new(raw_fixture.pointer)
      ing_res = IngredientList.load_master.sync_fgd_ingredients!(fgd_override: fgd_fix, save_to_disk: false, export_trenchbroom_fgd: false)
      seed_res = plist.sync_fgd_seeds!(fgd_override: fgd_fix, save_to_disk: false, export_trenchbroom_fgd: false)
      assert_true ing_res[:ok], "Ingredient FGD sync must succeed"
      assert_true seed_res[:ok], "Plant seed FGD sync must succeed"
      assert_eq seed_res[:added], 4, "PlantList must add 4 seed_* FGD point entities"

      # Re-running ingredient sync must preserve all 4 `seed_*` entities!
      ing_res_2 = IngredientList.load_master.sync_fgd_ingredients!(fgd_override: fgd_fix, save_to_disk: false, export_trenchbroom_fgd: false)
      assert_true ing_res_2[:ok], "Second ingredient FGD sync must succeed"
      insp = sync_script.call("inspect_fgd_fixture", fgd_fix).as_dict
      cnames = insp["classnames"].as_a.map(&.as_s)
      seed_tagged = insp["seed_tagged"].as_a.map(&.as_s)
      assert_eq seed_tagged.size, 4, "Ingredient FGD sync must preserve all 4 metadata/plant_seed entities"
      assert_true cnames.includes?("seed_greenleaf_seed"), "FGD must contain seed_greenleaf_seed"
      assert_true cnames.includes?("seed_honeyfrond_seed"), "FGD must contain seed_honeyfrond_seed"
      assert_true cnames.includes?("seed_babydrake"), "FGD must contain seed_babydrake"
      assert_true cnames.includes?("seed_demonseed"), "FGD must contain seed_demonseed"
      assert_false cnames.includes?("ingredient_greenleaf_seed"), "FGD must NOT contain removed ingredient_greenleaf_seed"
      assert_false cnames.includes?("ingredient_babydrake"), "FGD must NOT contain removed ingredient_babydrake"
      assert_false cnames.includes?("ingredient_mother_natures_breath"), "FGD must NOT contain removed ingredient_mother_natures_breath"
    end

    # 3. Verify live 3D PlantPot meshes, WorldSeed bowl consumption, vine0->vine1->vine2 stages, Boomshine indestructibility, and regrowth vs destruction
    stage = Godot.create(Godot::Node3D)
    root.add_child(stage)
    begin
      pot = Godot.create(PlantPot)
      stage.add_child(pot)
      pot._ready

      assert_not_nil pot.get_node_or_null(PlantPot::POT_BODY_NAME), "PlantPot must build 3D PotBodyMesh"
      assert_not_nil pot.get_node_or_null(PlantPot::POT_RIM_NAME), "PlantPot must build 3D PotRimMesh"
      assert_not_nil pot.get_node_or_null(PlantPot::POT_SOIL_NAME), "PlantPot must build 3D PotSoilMesh"
      assert_not_nil pot.get_node_or_null(PlantPot::SEED_CATCH_AREA_NAME), "PlantPot must build SeedCatchArea"
      assert_true pot.empty?, "Fresh PlantPot must start empty"

      # Drop a WorldSeed directly into the pot bowl -> consumed and planted!
      wseed = Godot.create(WorldSeed)
      wseed.seed_id = "greenleaf_seed"
      stage.add_child(wseed)
      wseed._ready
      wseed.global_position = pot.global_position + Godot::Vector3.new(0.0_f32, PlantPot::SOIL_SURFACE_Y + 0.05_f32, 0.0_f32)
      pot._physics_process(1.0 / 60.0)

      assert_false pot.empty?, "PlantPot must consume WorldSeed dropped into soil bowl"
      assert_true wseed.is_queued_for_deletion, "Consumed WorldSeed must be queued for deletion"
      assert_eq pot.yield_slots.size, 4, "Greenleaf PlantPot must spawn 4 tangent PlantYieldSlot nodes"

      pot.step_growth!(20.0_f32)
      assert_eq pot.current_vine_stage, 0, "At 20s PlantPot must display stage 0 (vine0.png)"
      pot.step_growth!(40.0_f32)
      assert_eq pot.current_vine_stage, 1, "At 60s PlantPot must display stage 1 (vine1.png)"
      pot.step_growth!(40.0_f32)
      assert_eq pot.current_vine_stage, 2, "At 100s PlantPot must display stage 2 (vine2.png)"
      pot.step_growth!(20.0_f32)
      assert_true pot.mature?, "At 120s PlantPot must reach maturity"
      assert_eq pot.remaining_yield_count, 4, "Mature Greenleaf PlantPot must expose 4 harvestable leaves"
      assert_true pot.yield_slots.all?(&.is_visible), "All 4 tangent Greenleaf slots must be visible when mature"

      # Detonate a Boomshine bomb right next to the mature PlantPot -> plant and pot MUST remain completely unharmed!
      bomb = Godot.create(WorldIngredient)
      bomb.ingredient_id = "bombshine"
      stage.add_child(bomb)
      bomb._ready
      bomb.global_position = pot.global_position + Godot::Vector3.new(0.35_f32, 0.20_f32, 0.0_f32)
      bomb.detonate_bombshine!(stage)

      assert_true pot.alive? && !pot.is_queued_for_deletion, "PlantPot must never be destroyed by Boomshine explosion"
      assert_true pot.planted? && pot.mature?, "Planted vine must remain intact after Boomshine explosion"
      assert_eq pot.remaining_yield_count, 4, "Mature vine yields must remain intact after Boomshine explosion"

      # Harvest all 4 Greenleafs -> plant resets to 0% and regrows (perennial)
      4.times do
        picked = pot.harvest_next_available!
        assert_not_nil picked, "Harvesting Greenleaf slot must return IngredientSpec"
        assert_eq picked.not_nil!.id, "greenleaf", "Harvested item must be greenleaf"
      end
      assert_false pot.empty?, "Greenleaf plant must NOT be destroyed after picking all 4 leaves"
      assert_false pot.mature?, "Greenleaf plant must reset to regrowing after all 4 leaves are picked"
      assert_eq pot.regrow_cycles, 1, "Greenleaf plant must increment regrow_cycles"

      # Mandrake (`babydrake`) & Demonweed (`demonseed`) single-harvest destruction check
      md_pot = Godot.create(PlantPot)
      stage.add_child(md_pot)
      md_pot._ready
      assert_true md_pot.plant_seed!("babydrake"), "Babydrake must plant in empty PlantPot"
      md_pot.step_growth!(120.0_f32)
      assert_eq md_pot.remaining_yield_count, 1, "Mature Mandrake plant must yield 1 mandrake"
      md_item = md_pot.harvest_next_available!
      assert_not_nil md_item, "Mandrake harvest must succeed"
      assert_eq md_item.not_nil!.id, "mandrake", "Babydrake plant must yield mandrake"
      assert_true md_pot.empty?, "Mandrake plant must be destroyed after picking its single Mandrake"
    ensure
      stage.free
    end
  end

  test "WorldPotionOrb, WorldIngredient, WorldSeed, and WorldPotionomicon use oversized co-centered SphereShape3D colliders that never sink at any 3D rotation and non-absorbent glass/material bounce" do
    # 1. WorldPotionOrb: unbreakable glass-ball bounce + oversized co-centered SphereShape3D
    orb = Godot.create(WorldPotionOrb)
    root.add_child(orb)
    begin
      orb._ready
      pm_orb = orb.get_physics_material_override
      assert_false pm_orb.is_absorbent, "WorldPotionOrb PhysicsMaterial must not be absorbent"
      assert_true (pm_orb.get_bounce - WorldPotionOrb::ORB_BOUNCE).abs < 0.01_f64, "WorldPotionOrb bounce must equal #{WorldPotionOrb::ORB_BOUNCE}"

      orb_col = orb.get_node_or_null("OrbCollider").try(&.godot_as?(Godot::CollisionShape3D))
      orb_spr = orb.get_node_or_null("OrbWorldSprite").try(&.godot_as?(Godot::Sprite3D))
      assert_not_nil orb_col, "WorldPotionOrb must have OrbCollider"
      assert_not_nil orb_spr, "WorldPotionOrb must have OrbWorldSprite"
      if (c = orb_col) && (s = orb_spr)
        sph = c.get_shape.godot_as?(Godot::SphereShape3D)
        assert_not_nil sph, "OrbCollider must use SphereShape3D"
        assert_true (c.get_position - s.get_position).length < 0.0001_f32, "OrbCollider and OrbWorldSprite must share exact local center"
        assert_true (orb.get_center_of_mass - c.get_position).length < 0.0001_f32, "WorldPotionOrb center_of_mass must match OrbCollider center"
      end
    ensure
      orb.free
    end

    # 2. WorldIngredient (both raw herb & glass flask): SphereShape3D radius > half visual sprite height at ALL rotations!
    {"greenleaf", "basic_salve", "eye_of_beholding"}.each do |iid|
      ing = Godot.create(WorldIngredient)
      ing.ingredient_id = iid
      root.add_child(ing)
      begin
        ing._ready
        pm = ing.get_physics_material_override
        assert_false pm.is_absorbent, "WorldIngredient(#{iid}) PhysicsMaterial must not be absorbent"
        assert_true pm.get_bounce >= 0.20_f64, "WorldIngredient(#{iid}) must have positive bounce"
        if iid == "basic_salve"
          assert_true pm.get_bounce >= 0.40_f64, "Flask potion #{iid} must have glass vial bounce (>=0.40)"
        elsif iid == "eye_of_beholding"
          assert_true pm.get_bounce >= 0.50_f64, "Eye of Beholding must have bouncy eyeball restitution (>=0.50)"
        end

        col = ing.get_node_or_null("ItemCollider").try(&.godot_as?(Godot::CollisionShape3D))
        spr = ing.get_node_or_null("FlatSprite").try(&.godot_as?(Godot::Sprite3D))
        assert_not_nil col, "WorldIngredient(#{iid}) must have ItemCollider"
        assert_not_nil spr, "WorldIngredient(#{iid}) must have FlatSprite"
        if (c = col) && (s = spr)
          sph = c.get_shape.godot_as?(Godot::SphereShape3D)
          assert_not_nil sph, "WorldIngredient(#{iid}) must use SphereShape3D (not flat BoxShape3D) so rotated items never sink"
          rad = sph.not_nil!.radius.to_f32
          spec = ing.resolved_spec
          vis_half_h = (ing.flask_potion? ? spec.world_size * 1.15_f32 : spec.world_size) * 0.5_f32
          assert_true rad > vis_half_h, "SphereShape3D radius (#{rad}) must exceed sprite half-height (#{vis_half_h}) for #{iid}"
          assert_true (c.get_position - s.get_position).length < 0.0001_f32, "ItemCollider and FlatSprite must be co-centered"
          assert_true (ing.get_center_of_mass - c.get_position).length < 0.0001_f32, "WorldIngredient center_of_mass must match ItemCollider"
        end
      ensure
        ing.free
      end
    end

    # 3. WorldSeed & WorldPotionomicon: co-centered oversized SphereShape3D + non-absorbent bounce
    wseed = Godot.create(WorldSeed)
    wseed.seed_id = "babydrake"
    root.add_child(wseed)
    begin
      wseed._ready
      pm_s = wseed.get_physics_material_override
      assert_false pm_s.is_absorbent, "WorldSeed PhysicsMaterial must not be absorbent"
      assert_true pm_s.get_bounce >= 0.30_f64, "WorldSeed must have seed-pod bounce (>=0.30)"
      scol = wseed.get_node_or_null("SeedCollider").try(&.godot_as?(Godot::CollisionShape3D))
      sspr = wseed.get_node_or_null("SeedSprite").try(&.godot_as?(Godot::Sprite3D))
      if (c = scol) && (s = sspr)
        sph = c.get_shape.godot_as?(Godot::SphereShape3D)
        assert_not_nil sph, "WorldSeed must use SphereShape3D"
        assert_true sph.not_nil!.radius.to_f32 > wseed.resolved_plant_spec.seed_world_size * 0.5_f32, "WorldSeed collider radius must exceed sprite half-height"
        assert_true (c.get_position - s.get_position).length < 0.0001_f32, "SeedCollider and SeedSprite must be co-centered"
      end
    ensure
      wseed.free
    end

    wbook = Godot.create(WorldPotionomicon)
    root.add_child(wbook)
    begin
      wbook._ready
      bcol = wbook.get_node_or_null("BookCollider").try(&.godot_as?(Godot::CollisionShape3D))
      bspr = wbook.get_node_or_null("BookSprite").try(&.godot_as?(Godot::Sprite3D))
      if (c = bcol) && (s = bspr)
        sph = c.get_shape.godot_as?(Godot::SphereShape3D)
        assert_not_nil sph, "WorldPotionomicon must use SphereShape3D"
        assert_true sph.not_nil!.radius.to_f32 > wbook.world_size * 0.5_f32, "WorldPotionomicon collider radius must exceed sprite half-height"
        assert_true (c.get_position - s.get_position).length < 0.0001_f32, "BookCollider and BookSprite must be co-centered"
      end
    ensure
      wbook.free
    end
  end

  test "SfxManager loads all 95 audio streams on SFX bus, plays PotionOrb shaking audio with rapid fade-out, and triggers 3D book, orb, glass shatter, crying, fart, shush, and fire SFX live in Godot" do
    assert_true Godot::ClassDB.class_exists("SfxManager"), "SfxManager must register in ClassDB"

    Audio.clear_sfx_caches!
    all_sfx = Audio.discover_all_sfx_files("res://sounds/sfx")
    assert_eq all_sfx.size, 95, "res://sounds/sfx must discover all 95 SFX clips (got #{all_sfx.size})"

    all_sfx.each do |sfx_path|
      st = Audio.load_sfx_stream(sfx_path)
      assert_not_nil st, "SFX WAV #{sfx_path} must load as AudioStream"
      if s = st
        len = s.get_length.to_f32
        assert_true len > 0.25_f32, "SFX WAV #{sfx_path} must have valid length >0.25s (got #{len}s)"
      end
    end

    stage = Godot.create(Godot::Node3D)
    root.add_child(stage)
    sfx_mgr = Godot.create(SfxManager)
    sfx_mgr.set_name("SfxManager")
    stage.add_child(sfx_mgr)
    begin
      sfx_mgr._ready
      assert_eq sfx_mgr.players_2d_count, SfxManager::POOL_2D_SIZE, "SfxManager must build 2D voice pool"
      assert_eq sfx_mgr.players_3d_count, SfxManager::POOL_3D_SIZE, "SfxManager must build 3D voice pool"

      p2 = sfx_mgr.get_node_or_null("SfxVoice2D_0").try(&.godot_as?(Godot::AudioStreamPlayer))
      p3 = sfx_mgr.get_node_or_null("SfxVoice3D_0").try(&.godot_as?(Godot::AudioStreamPlayer3D))
      assert_not_nil p2, "SfxVoice2D_0 must exist"
      assert_not_nil p3, "SfxVoice3D_0 must exist"
      if (v2 = p2) && (v3 = p3)
        assert_eq v2.get_bus.to_s, GameSettings::SFX_BUS, "SfxVoice2D_0 must route through SFX bus"
        assert_eq v3.get_bus.to_s, GameSettings::SFX_BUS, "SfxVoice3D_0 must route through SFX bus"
      end

      # 1. Live PotionOrb shake audio envelope & quick fade-out
      orb = Godot.create(PotionOrb)
      stage.add_child(orb)
      orb._ready
      dt = 1.0_f32 / 60.0_f32

      # Empty orb shake -> silent
      orb.set_shake_held(true, manage_mouse_capture: false)
      6.times do |i|
        orb.feed_shake_mouse_delta((i.even? ? 1.0_f32 : -1.0_f32) * 30.0_f32, 6.0_f32)
        orb._process(dt.to_f64)
      end
      assert_false orb.shake_sfx_playing?, "Empty PotionOrb must not play liquid shaking SFX"
      orb.set_shake_held(false, manage_mouse_capture: false)

      # Feed Greenleaf and shake -> OrbShakeVoiceA/B binds stream on SFX bus and ramps up
      assert_true orb.feed_recipe_ingredient_id("greenleaf"), "PotionOrb must accept greenleaf"
      orb.set_shake_held(true, manage_mouse_capture: false)
      10.times do |i|
        dir = (i // 2).even? ? 1.0_f32 : -1.0_f32
        orb.feed_shake_mouse_delta(dir * 34.0_f32, -dir * 9.0_f32)
        orb._process(dt.to_f64)
      end
      assert_true orb.shake_sfx_playing?, "Liquid-filled PotionOrb must play shaking SFX while shaken"
      assert_true orb.shake_sfx_gain > 0.55_f32, "Shake SFX gain must ramp up quickly while shaking"
      va = orb.get_node_or_null("OrbShakeVoiceA").try(&.godot_as?(Godot::AudioStreamPlayer))
      assert_not_nil va, "PotionOrb must create OrbShakeVoiceA child"
      if voice_a = va
        assert_eq voice_a.get_bus.to_s, GameSettings::SFX_BUS, "OrbShakeVoiceA must route through SFX bus"
        assert_false voice_a.get_stream.pointer.null?, "OrbShakeVoiceA must bind liquid shaken stream"
      end

      # Stop shaking -> fades down quickly over ~0.13s to silence!
      orb.set_shake_held(false, manage_mouse_capture: false)
      3.times { orb._process(dt.to_f64) }
      assert_true orb.shake_sfx_gain > 0.04_f32 && orb.shake_sfx_gain < 0.70_f32, "Shake SFX must fade down smoothly across ~0.13s when shaking stops"
      8.times { orb._process(dt.to_f64) }
      assert_false orb.shake_sfx_playing?, "Shake SFX must stop cleanly once quick fade-down finishes"
      assert_eq orb.shake_sfx_gain, 0.0_f32, "Shake SFX gain must reach 0.0 after fade-down"

      # 2. Live 3D collisions on WorldPotionomicon, WorldPotionOrb, and shattering WorldIngredient flask
      sfx_mgr.reset_telemetry!
      wbook = Godot.create(WorldPotionomicon)
      stage.add_child(wbook)
      wbook._ready
      assert_eq wbook.handle_collision_impact!(5.2_f32), Audio::SfxBank::BookThrow, "Hard WorldPotionomicon impact must trigger BookThrow"
      assert_eq sfx_mgr.total_3d_played, 1, "SfxManager must play 3D BookThrow voice"

      worb = Godot.create(WorldPotionOrb)
      stage.add_child(worb)
      worb._ready
      worb.handle_collision_impact!(3.0_f32)
      assert_eq worb.last_impact_sfx_bank, Audio::SfxBank::GlassDing, "Medium WorldPotionOrb bounce must trigger GlassDing"

      wflask = Godot.create(WorldIngredient)
      wflask.ingredient_id = "basic_salve"
      stage.add_child(wflask)
      wflask._ready
      assert_eq wflask.handle_flask_bounce_sfx!(2.8_f32), Audio::SfxBank::BottleDrop, "Medium glass flask drop must trigger BottleDrop"
      wflask.step_impact_cooldown!(0.15_f32)
      assert_true wflask.handle_potion_collision_impact!(8.0_f32, Godot::Vector3.new(1.0_f32, 0.5_f32, -1.0_f32), Godot::Vector3::UP, Godot::Vector3.new(0.0_f32, -8.0_f32, 0.0_f32), stage), "Hard glass flask impact must shatter"
      assert_eq wflask.last_impact_sfx_bank, Audio::SfxBank::GlassShatter, "Shattering glass flask must trigger GlassShatter on SfxManager surviving queue_free"
    ensure
      stage.free
    end
  end

  test "OpeningCutsceneController, EyeOpenOverlay shader, TutorialObjectiveOverlay, player_spawn alignment, 16 wizard/potion_orb tutorial .ogg/.tres clips, and MainMenuScene start_game! floor wake-up" do
    assert_true Godot::ClassDB.class_exists("EyeOpenOverlay"), "EyeOpenOverlay must be registered in Godot ClassDB"
    assert_true Godot::ClassDB.class_exists("TutorialObjectiveOverlay"), "TutorialObjectiveOverlay must be registered in Godot ClassDB"
    assert_true Godot::ClassDB.class_exists("OpeningCutsceneController"), "OpeningCutsceneController must be registered in Godot ClassDB"
    assert_true Godot::ResourceLoader.exists(Cutscene::EYE_OPEN_SHADER_PATH), "eye_open.gdshader must exist at #{Cutscene::EYE_OPEN_SHADER_PATH}"

    # 1. Verify all 16 tutorial voice clips (.ogg + saved .tres DialogLine) and opening_tutorial.tres Conversation
    assert_eq Dialog::OPENING_TUTORIAL_SEQUENCE.size, 16, "Opening tutorial must define all 16 interleaved clips (wizard 1..7 + orb 1..9)"
    Dialog::OPENING_TUTORIAL_SEQUENCE.each do |spec|
      stream = Dialog.load_audio_safe(spec.audio_path)
      assert_not_nil stream, "Audio stream must load for #{spec.audio_path}"
      if st = stream
        assert_true st.get_length > 0.4_f64, "Audio stream #{spec.audio_path} must have valid positive duration"
      end
      assert_true Godot::ResourceLoader.exists(spec.resource_path), "Saved DialogLine .tres must exist at #{spec.resource_path}"
    end

    assert_true Godot::ResourceLoader.exists(Dialog::OPENING_TUTORIAL_CONV_PATH), "Saved Conversation .tres must exist at #{Dialog::OPENING_TUTORIAL_CONV_PATH}"
    conv = Dialog.load_or_build_opening_tutorial_conversation(reload: true)
    assert_eq conv.lines.size, 16, "opening_tutorial.tres must contain 16 DialogLines"
    assert_eq conv.lines.count(&.pause_conversation_after), 5, "opening_tutorial.tres must contain 5 pause gates"

    # 2. Verify EyeOpenOverlay compiles eye_open.gdshader and drives openness parameter
    eye_ov = Godot.create(EyeOpenOverlay)
    root.add_child(eye_ov)
    begin
      eye_ov._ready
      assert_not_nil eye_ov.shader_material, "EyeOpenOverlay must compile and bind eye_open.gdshader ShaderMaterial"
      eye_ov.set_openness!(0.0_f32)
      assert_true eye_ov.is_visible, "EyeOpenOverlay must be visible while closed (0.0)"
      eye_ov.set_openness!(1.0_f32)
      assert_false eye_ov.is_visible, "EyeOpenOverlay must auto-hide once fully open (1.0)"
    ensure
      eye_ov.free
    end

    # 3. Verify live MainMenuScene#start_game! launches OpeningCutsceneController on the floor with Left-Hand Orb
    GameSettings.persistence_enabled = false
    packed_opt = Godot::ResourceLoader.load("res://scenes/main_menu.tscn").godot_as?(Godot::PackedScene)
    assert_not_nil packed_opt, "res://scenes/main_menu.tscn must load"
    if packed = packed_opt
      mms_opt = packed.instantiate.godot_as?(MainMenuScene)
      assert_not_nil mms_opt, "main_menu.tscn root must be MainMenuScene"
      if mms = mms_opt
        mms.auto_quit_on_exit = false
        root.add_child(mms)
        begin
          # While still in Main Menu, WorldPotionOrb remains hovering in the sanctuary background
          world = mms.world_instance.try(&.godot_as?(MainNode))
          assert_not_nil world, "MainMenuScene must host WorldScene (MainNode)"
          if mn = world
            assert_true mn.find_children("*", "WorldPotionOrb", true, false).size >= 1_i64, "WorldPotionOrb must remain in sanctuary during Main Menu flythrough"
            spawn_opt = MainNode.find_default_player_spawn(mn)
            assert_not_nil spawn_opt, "start.tscn must provide default PlayerSpawn (player_spawn)"
            if (spawn = spawn_opt) && (player = mn.find_world_player)
              assert_true (player.global_position - spawn.global_position).length < 0.05_f32, "SUCCCharacter must be aligned to player_spawn on MainNode load"
            end
          end

          assert_true mms.start_game!, "MainMenuScene#start_game! must succeed and begin opening cutscene"
          if mn = world
            if (spawn = MainNode.find_default_player_spawn(mn)) && (player = mn.find_world_player)
              assert_true (player.global_position - spawn.global_position).length < 0.05_f32, "SUCCCharacter must spawn at player_spawn when starting the game"
              assert_true player.global_position.length > 2.0_f32, "player_spawn must place SUCCCharacter away from (0, 0.1, 0) center pedestal"
            end
            ctrl_opt = mn.opening_cutscene_controller
            assert_not_nil ctrl_opt, "Start Game must mount OpeningCutsceneController on MainNode"
            if ctrl = ctrl_opt
              assert_true ctrl.active?, "OpeningCutsceneController must be active after Start Game"
              assert_eq ctrl.stage, Cutscene::Stage::FloorWakeup, "OpeningCutsceneController must start in FloorWakeup"
              assert_eq ctrl.eye_openness, 0.0_f32, "Eyes must start pitch-black closed (0.0) on frame 0"
              assert_not_nil ctrl.objective_overlay, "OpeningCutsceneController must mount TutorialObjectiveOverlay HUD"
              if obj_ov = ctrl.objective_overlay
                assert_not_nil obj_ov.objective_panel, "TutorialObjectiveOverlay must build ObjectivePanel"
                obj_ov.set_objective!("Move the mouse to look around and use WASD to walk", immediate: true)
                assert_true obj_ov.is_visible, "TutorialObjectiveOverlay must become visible when an objective is set"
                obj_ov.clear_immediate!
                assert_false obj_ov.is_visible, "TutorialObjectiveOverlay must hide when objective is cleared"
              end

              if player = mn.find_world_player
                assert_true player.movement_suppressed, "Movement must be locked while laying on the floor"
                assert_true player.mouse_look_suppressed, "Mouse look must be locked while laying on the floor"
                if rig = player.camera_rig
                  assert_true rig.base_y < 0.35_f32, "CameraRig base_y must be lowered to floor height (~0.24m)"
                end
                if hands = player.get_node_or_null("PlayerHands").try(&.godot_as?(PlayerHands))
                  assert_true hands.left_slot.holds_orb?, "WorldPotionOrb must be equipped into Wizard's Left Hand ('but I'm already here')"
                  assert_eq hands.tutorial_hand_y_offset, OpeningCutsceneController::TUCKED_HAND_Y_OFFSET, "Hands must start tucked below screen before rising on orb_tutorial2"
                end
              end

              # Step 2.0s via MainNode#_process (host frame loop) -> eyes mid-opening & shader uniform advancing
              40.times { mn._process(0.05) }
              assert_true ctrl.eye_openness > 0.05_f32, "Eyelids must open progressively during FloorWakeup via MainNode#_process"
              if eov = ctrl.eye_overlay
                assert_true eov.openness > 0.05_f32, "EyeOpenOverlay#openness must advance during FloorWakeup"
              end

              # Step another 1.5s (total 3.5s > 3.25s) -> eyes fully open (1.0) and EyeOpenOverlay hides itself!
              30.times { mn._process(0.05) }
              assert_eq ctrl.eye_openness, 1.0_f32, "Eyelids must reach 1.0 openness after 3.25s"
              if eov = ctrl.eye_overlay
                assert_false eov.is_visible, "EyeOpenOverlay must hide completely once eyes finish opening"
              end

              # Finishing cutscene restores standing height (1.626m) and full unrestricted player controls
              ctrl.finish_cutscene!
              assert_true ctrl.completed?, "finish_cutscene! must transition to Completed"
              if player = mn.find_world_player
                assert_false player.movement_suppressed, "finish_cutscene! must unlock player movement"
                assert_false player.mouse_look_suppressed, "finish_cutscene! must unlock player mouse look"
                if rig = player.camera_rig
                  assert_true rig.base_y > 1.50_f32, "finish_cutscene! must restore standing camera height (~1.626m)"
                end
                if hands = player.get_node_or_null("PlayerHands").try(&.godot_as?(PlayerHands))
                  assert_false hands.tutorial_gate_policy.active, "finish_cutscene! must clear tutorial_gate_policy"
                end
              end
            end
          end
        ensure
          DialogHandler.instance.try(&.stop_all!)
          root.get_tree.set_pause(false)
          mms.free
        end
      end
    end
  ensure
    GameSettings.reset_defaults!
    GameSettings.persistence_enabled = true
  end

  test "WorldDemonOrb, HeldDemonOrb, demon_orb FGD point entity, 6 Demon Orb .wav/.tres clips, zero-gravity physics, and return-to-center flight" do
    assert_true Godot::ClassDB.class_exists("DemonOrbVoiceBank"), "DemonOrbVoiceBank must be registered in Godot ClassDB"
    assert_true Godot::ClassDB.class_exists("HeldDemonOrb"), "HeldDemonOrb must be registered in Godot ClassDB"
    assert_true Godot::ClassDB.class_exists("WorldDemonOrb"), "WorldDemonOrb must be registered in Godot ClassDB"

    # 1. Verify TrenchBroom FGD point entity `demon_orb` (`WorldDemonOrb`)
    assert_true Godot::ResourceLoader.exists("res://fgd/demon_orb.tres"), "res://fgd/demon_orb.tres must exist"
    demon_fgd = Godot::ResourceLoader.load("res://fgd/demon_orb.tres")
    assert_false demon_fgd.pointer.null?, "res://fgd/demon_orb.tres must load"
    if !demon_fgd.pointer.null?
      assert_eq demon_fgd.call("get", "classname").as_s, "demon_orb", "demon_orb.tres classname must be demon_orb"
      assert_eq demon_fgd.call("get", "node_class").as_s, "WorldDemonOrb", "demon_orb.tres node_class must be WorldDemonOrb"
    end

    fgd_opt = Godot::ResourceLoader.load("res://fgd/7dayfps_fgd.tres")
    sync_script = Godot::ResourceLoader.load("res://scripts/fgd_ingredient_sync.gd")
    assert_false fgd_opt.pointer.null?, "res://fgd/7dayfps_fgd.tres must load"
    if !fgd_opt.pointer.null? && !sync_script.pointer.null?
      info = sync_script.call("inspect_fgd_fixture", fgd_opt).as_dict
      cnames = info["classnames"].as_a.map(&.as_s)
      assert_true cnames.includes?("demon_orb"), "res://fgd/7dayfps_fgd.tres must include demon_orb entity definition"
    end

    # 0. Verify saved res://default_bus_layout.tres and ProjectSettings wiring for all 6 buses
    ps_audio = Godot::Object.new(Godot::ProjectSettings.singleton_ptr)
    assert_eq ps_audio.call("get_setting", "audio/buses/default_bus_layout").as_s, GameSettings::AUDIO_BUS_LAYOUT_PATH, "project.godot must wire audio/buses/default_bus_layout to res://default_bus_layout.tres"
    assert_true Godot::ResourceLoader.exists(GameSettings::AUDIO_BUS_LAYOUT_PATH), "res://default_bus_layout.tres must exist on disk"
    bus_res = Godot::ResourceLoader.load(GameSettings::AUDIO_BUS_LAYOUT_PATH)
    assert_false bus_res.pointer.null?, "res://default_bus_layout.tres must load cleanly"
    assert_not_nil bus_res.godot_as?(Godot::AudioBusLayout), "res://default_bus_layout.tres must be an AudioBusLayout resource"
    {GameSettings::MASTER_BUS, GameSettings::MUSIC_BUS, GameSettings::SFX_BUS, Dialog::POTION_ORB_BUS, Dialog::WIZARD_BUS, Dialog::DEMON_ORB_BUS}.each do |bname|
      bidx = Godot::AudioServer.get_bus_index(bname)
      assert_true bidx >= 0, "AudioServer must include bus '#{bname}' from default_bus_layout.tres"
    end
    assert_eq Godot::AudioServer.get_bus_send(Godot::AudioServer.get_bus_index(GameSettings::MUSIC_BUS)), GameSettings::MASTER_BUS
    assert_eq Godot::AudioServer.get_bus_send(Godot::AudioServer.get_bus_index(GameSettings::SFX_BUS)), GameSettings::MASTER_BUS
    {Dialog::POTION_ORB_BUS, Dialog::WIZARD_BUS, Dialog::DEMON_ORB_BUS}.each do |vb_name|
      assert_eq Godot::AudioServer.get_bus_send(Godot::AudioServer.get_bus_index(vb_name)), GameSettings::SFX_BUS, "Character bus #{vb_name} must send to SFX"
    end

    # 2. Verify all 6 Demon Orb WAV clips, saved DialogLine .tres resources, DemonOrbVoiceBank .tres, 3 body + 5 eye sprites, and demon_orb.gdshader
    assert_true Godot::ResourceLoader.exists(Alchemy::DEMON_ORB_TEX_PATH), "Demon Orb primary body texture must exist at #{Alchemy::DEMON_ORB_TEX_PATH}"
    assert_not_nil Alchemy.load_texture_safe(Alchemy::DEMON_ORB_TEX_PATH), "Demon Orb primary body texture must load as Texture2D"
    Alchemy::DEMON_ORB_BODY_FRAME_PATHS.each do |bpath|
      btex = Alchemy.load_texture_safe(bpath)
      assert_not_nil btex, "Demon Orb body frame #{bpath} must load as Texture2D"
      if bt = btex
        assert_true bt.get_width == 490_i64 && bt.get_height == 468_i64, "Demon Orb body frame #{bpath} must load at 490x468"
      end
    end
    Alchemy::DEMON_ORB_EYES_FRAME_PATHS.each do |epath|
      etex = Alchemy.load_texture_safe(epath)
      assert_not_nil etex, "Demon Orb eyes frame #{epath} must load as Texture2D"
      if et = etex
        assert_true et.get_width == 490_i64 && et.get_height == 468_i64, "Demon Orb eyes frame #{epath} must load at 490x468"
      end
    end
    assert_true Godot::ResourceLoader.exists(Alchemy::DEMON_ORB_SHADER_PATH), "demon_orb.gdshader must exist at #{Alchemy::DEMON_ORB_SHADER_PATH}"

    Dialog::DEMON_ORB_CLIPS.each_value do |spec|
      st = Dialog.load_audio_safe(spec.audio_path)
      assert_not_nil st, "Demon Orb WAV stream must load for #{spec.audio_path}"
      if s = st
        assert_true s.get_length > 1.5_f64, "Demon Orb WAV #{spec.audio_path} must have valid positive duration (>1.5s)"
      end
      assert_true Godot::ResourceLoader.exists(spec.resource_path), "Saved Demon Orb DialogLine .tres must exist at #{spec.resource_path}"
    end

    assert_true Godot::ResourceLoader.exists(Dialog::DEMON_ORB_VOICE_BANK_PATH), "Saved DemonOrbVoiceBank .tres must exist at #{Dialog::DEMON_ORB_VOICE_BANK_PATH}"
    bank = DemonOrbVoiceBank.load_master(reload: true)
    assert_eq bank.begging_lines.size, 3, "demon_orb_voices.tres must populate all 3 begging DialogLines"
    assert_not_nil bank.reward_line_for("demonseed"), "demon_orb_voices.tres must populate demonseed line"
    assert_not_nil bank.reward_line_for("imps_tail"), "demon_orb_voices.tres must populate imps_tail line"
    assert_not_nil bank.reward_line_for("eye_of_beholding"), "demon_orb_voices.tres must populate eye_of_beholding line"

    # 3. Verify live WorldDemonOrb zero-gravity physics, visuals, crimson voice light, and return-to-center flight
    stage = Godot.create(Godot::Node3D)
    root.add_child(stage)
    begin
      w_demon = Godot.create(WorldDemonOrb)
      w_demon.start_ready = true
      stage.add_child(w_demon)
      w_demon.global_position = Godot::Vector3.new(2.2_f32, 1.45_f32, -1.4_f32)
      w_demon._ready
      w_demon.set_home_center!(Godot::Vector3.new(2.2_f32, 1.45_f32, -1.4_f32))

      assert_true w_demon.get_gravity_scale.abs < 0.0001_f64, "WorldDemonOrb must have zero gravity (gravity_scale == 0.0)"
      assert_true w_demon.ready_to_claim?, "WorldDemonOrb with start_ready=true must begin ready to claim"
      col = w_demon.get_node_or_null("DemonOrbCollider").try(&.godot_as?(Godot::CollisionShape3D))
      spr = w_demon.get_node_or_null("DemonWorldSprite").try(&.godot_as?(Godot::Sprite3D))
      vp = w_demon.get_node_or_null("WorldDemonOrbViewport").try(&.godot_as?(Godot::SubViewport))
      vlight = w_demon.demon_voice_light
      assert_not_nil col, "WorldDemonOrb must build DemonOrbCollider"
      assert_not_nil spr, "WorldDemonOrb must build DemonWorldSprite"
      assert_not_nil vp, "WorldDemonOrb must build WorldDemonOrbViewport"
      assert_not_nil vlight, "WorldDemonOrb must build crimson DemonVoiceLight"
      if v = vp
        assert_true v.get_size.x == 490 && v.get_size.y == 468, "WorldDemonOrbViewport must match 490x468 native sprite dimensions"
        assert_not_nil v.get_node_or_null("DemonOrbSprite2D").try(&.godot_as?(Godot::Sprite2D)), "WorldDemonOrbViewport must build DemonOrbSprite2D body layer"
        assert_not_nil v.get_node_or_null("DemonOrbEyes2D").try(&.godot_as?(Godot::Sprite2D)), "WorldDemonOrbViewport must build DemonOrbEyes2D eyes layer"
      end
      if (c = col) && (s = spr)
        assert_true (c.get_position - s.get_position).length < 0.0001_f32, "DemonOrbCollider and DemonWorldSprite must be co-centered"
      end

      w_demon.voice_glow_override = 1.0_f32
      w_demon.step_offering_and_visuals!(1.0_f32 / 60.0_f32)
      if vl = vlight
        assert_true vl.is_visible, "DemonVoiceLight must turn visible when begging/speaking"
        assert_true vl.get_param(Godot::Light3D::Param::ParamEnergy) > 1.0_f64, "DemonVoiceLight must emit crimson light while speaking"
      end

      # Launch away from home_center -> verify zero-G return-to-center steering brings it closer to home_center
      w_demon.global_position = Godot::Vector3.new(4.8_f32, 1.85_f32, -3.2_f32)
      start_dist = (w_demon.global_position - w_demon.home_center).length
      w_demon.seed_launch_velocity!(Godot::Vector3.new(3.0_f32, 0.4_f32, -1.5_f32))
      90.times do
        w_demon.step_zero_g_flight!(1.0_f32 / 60.0_f32)
        w_demon.global_position = w_demon.global_position + w_demon.get_linear_velocity * (1.0_f32 / 60.0_f32)
      end
      end_dist = (w_demon.global_position - w_demon.home_center).length
      assert_true end_dist < start_dist, "Thrown WorldDemonOrb must decelerate and steer back toward home_center (start=#{start_dist}, end=#{end_dist})"

      # 4. Verify empty-hand click on begging WorldDemonOrb gives the item instead of picking up the orb,
      #    and clicking on cooldown picks up HeldDemonOrb with compiled ShaderMaterial
      hands = Godot.create(PlayerHands)
      stage.add_child(hands)
      hands._ready
      hands.aimed_world_demon_orb_override = w_demon
      assert_false hands.begin_use!(Alchemy::HandSide::Right), "Pressing E with an empty hand must NOT claim from begging WorldDemonOrb"
      assert_true hands.try_pickup_or_world_interact!(Alchemy::HandSide::Right), "Right-clicking begging WorldDemonOrb with an empty hand must pull its offering"
      assert_false hands.right_slot.empty?, "Clicked empty Right Hand must receive the Demon Orb offering"
      assert_false hands.right_slot.holds_demon_orb?, "Clicking begging WorldDemonOrb must grant the item, not pick up the Demon Orb"
      assert_false w_demon.ready_to_claim?, "Claiming offering must reset WorldDemonOrb onto its 60-second cooldown"
      hands.aimed_world_demon_orb_override = nil

      held_opt = hands.equip_demon_orb!(Alchemy::HandSide::Left, w_demon.export_snapshot)
      assert_not_nil held_opt, "PlayerHands#equip_demon_orb! must mount HeldDemonOrb in Left Hand"
      if held = held_opt
        holder = held.get_node_or_null("DemonOrbHolder").try(&.godot_as?(Godot::Control))
        assert_not_nil holder, "HeldDemonOrb must create DemonOrbHolder"
        if h = holder
          icon = h.get_node_or_null("DemonOrbIcon").try(&.godot_as?(Godot::TextureRect))
          eyes = h.get_node_or_null("DemonOrbEyes").try(&.godot_as?(Godot::TextureRect))
          assert_not_nil icon, "HeldDemonOrb must create DemonOrbIcon body layer"
          assert_not_nil eyes, "HeldDemonOrb must create DemonOrbEyes blinking eyes layer"
          if ic = icon
            assert_false ic.get_material.pointer.null?, "DemonOrbIcon must bind compiled demon_orb.gdshader ShaderMaterial"
          end
          if ey = eyes
            assert_false ey.get_material.pointer.null?, "DemonOrbEyes must bind compiled demon_orb.gdshader ShaderMaterial"
          end
          held.trigger_blink!
          assert_eq held.eyes_frame_index, 2, "trigger_blink! on HeldDemonOrb must start eyelid closing sequence (frame 2 = eyes_3)"
          15.times { held.step_held!(0.03_f32) }
          assert_true held.body_frame_index >= 0 && held.body_frame_index < 3, "HeldDemonOrb must cycle body boil frames cleanly"
        end
      end
    ensure
      DialogHandler.instance.try(&.stop_all!)
      stage.free
    end
  end

  test "Potion shatter VFX spawns Soulantern fire.gdshader patches, vapor clouds (crosses, dissolving eyes, stink/hot lines, proximity VA), 2-min meadow grass, sunshine flash, and ceiling-only Bottled Cobwebs live in Godot" do
    ["PotionFirePatch", "PotionVaporCloud", "MeadowGrassPatch", "SunshineFlashVfx"].each do |cls|
      assert_true Godot::ClassDB.class_exists(cls), "#{cls} must be registered in Godot ClassDB"
    end
    assert_true Godot::ResourceLoader.exists(Alchemy::SOULANTERN_FIRE_SHADER_PATH), "fire.gdshader must exist"
    assert_true Godot::ResourceLoader.exists(Alchemy::POTION_VAPOR_SHADER_PATH), "potion_vapor.gdshader must exist"
    assert_true Godot::ResourceLoader.exists(Alchemy::MEADOW_GRASS_SHADER_PATH), "meadow_grass.gdshader must exist"

    stage = Godot.create(Godot::Node3D)
    root.add_child(stage)
    dh = Godot.create(DialogHandler)
    stage.add_child(dh)
    sfx_mgr = Godot.create(SfxManager)
    stage.add_child(sfx_mgr)
    begin
      dh._ready
      sfx_mgr._ready
      dh.reset_spoken_history!

      # 1. Heartburn Hooch -> Soulantern PotionFirePatch (`FireMesh` + `FireMesh2` + `fire.gdshader` + `BurnAudio` on SFX bus)
      hooch = Godot.create(WorldIngredient)
      hooch.ingredient_id = "heartburn_hooch"
      stage.add_child(hooch)
      hooch._ready
      assert_true hooch.handle_potion_collision_impact!(9.5_f32, Godot::Vector3.new(1.0_f32, 0.0_f32, 0.0_f32), Godot::Vector3::UP, Godot::Vector3.new(0.0_f32, -9.5_f32, 0.0_f32), stage), "Heartburn Hooch must shatter"
      hooch_res = hooch.last_shatter_result.not_nil!
      assert_not_nil hooch_res.fire_patch, "Heartburn Hooch must spawn Soulantern PotionFirePatch"
      if fp = hooch_res.fire_patch
        assert_not_nil fp.shader_material, "PotionFirePatch must compile and bind Soulantern fire.gdshader"
        assert_not_nil fp.get_node_or_null("FireMesh"), "PotionFirePatch must build FireMesh"
        assert_not_nil fp.get_node_or_null("FireMesh2"), "PotionFirePatch must build crossed FireMesh2"
        assert_not_nil fp.burn_audio_player, "PotionFirePatch must attach BurnAudio player"
      end

      # 2. Basic Salve & Essence of Gaze -> PotionVaporCloud with compiled potion_vapor.gdshader (`has_healing_crosses` / `has_dissolving_eyes`)
      salve_res = Alchemy.trigger_potion_shatter_effects!(stage, "basic_salve", Godot::Vector3.new(3.0_f32, 0.0_f32, 0.0_f32), Godot::Vector3::UP)
      assert_not_nil salve_res.vapor_cloud, "Basic Salve must spawn green healing PotionVaporCloud"
      if vc = salve_res.vapor_cloud
        assert_true vc.has_healing_crosses, "Salve PotionVaporCloud must enable has_healing_crosses"
        assert_eq vc.card_materials.size, PotionVaporCloud::CARD_COUNT, "PotionVaporCloud must compile potion_vapor.gdshader cards"
      end

      gaze_res = Alchemy.trigger_potion_shatter_effects!(stage, "essence_of_gaze", Godot::Vector3.new(5.0_f32, 0.0_f32, 0.0_f32), Godot::Vector3::UP)
      assert_not_nil gaze_res.vapor_cloud, "Essence of Gaze must spawn dissolving-eye PotionVaporCloud"
      if gvc = gaze_res.vapor_cloud
        assert_true gvc.has_dissolving_eyes, "Essence of Gaze PotionVaporCloud must enable has_dissolving_eyes"
      end

      # 3. Potion of Hot Ass -> red/green mixed stink+hot vapor + fire + fart SFX + `stink1..7` walk-by VA!
      dh.stop_all!
      dh.reset_spoken_history!
      hot_ass_res = Alchemy.trigger_potion_shatter_effects!(stage, "potion_of_hot_ass", Godot::Vector3.new(-3.0_f32, 0.0_f32, 0.0_f32), Godot::Vector3::UP)
      assert_not_nil hot_ass_res.fire_patch, "Potion of Hot Ass (hot & stinky) must spawn mixed Soulantern fire"
      assert_not_nil hot_ass_res.vapor_cloud, "Potion of Hot Ass must spawn red/green stink vapor cloud"
      if hav = hot_ass_res.vapor_cloud
        assert_true hav.has_stink_lines && hav.has_hot_lines, "Potion of Hot Ass cloud must enable both stink lines and hot lines"
        hav.step_cloud!(0.35_f32, Godot::Vector3.new(-3.0_f32, 0.8_f32, 0.0_f32))
        assert_true Dialog::WIZARD_STINK_LINE_IDS.includes?(dh.last_played_line_id), "Walking near Potion of Hot Ass cloud must trigger stink1..7 VA (got #{dh.last_played_line_id})"
      end

      # 4. Potion of the Fourth Wall -> walking into vapor cloud triggers Disinherited / Solo Oasis / meta VA!
      dh.stop_all!
      dh.reset_spoken_history!
      fw_res = Alchemy.trigger_potion_shatter_effects!(stage, "potion_of_fourth_wall", Godot::Vector3.new(0.0_f32, 0.0_f32, -6.0_f32), Godot::Vector3::UP)
      if fwc = fw_res.vapor_cloud
        fwc.step_cloud!(0.35_f32, Godot::Vector3.new(0.0_f32, 1.0_f32, 4.0_f32)) # far away
        assert_false dh.speaking?, "Fourth Wall cloud must wait until Wizard walks into the vapor"
        fwc.step_cloud!(0.15_f32, Godot::Vector3.new(0.0_f32, 0.9_f32, -6.0_f32)) # walk into cloud!
        assert_true Dialog::WIZARD_FOURTH_WALL_LINE_IDS.includes?(dh.last_played_line_id), "Walking into Fourth Wall vapor must trigger fourth_wall_break VA"
      end

      # 5. Meadow's Mead -> MeadowGrassPatch (`meadow_grass.gdshader` ArrayMesh carpet, 120s lifetime)
      mead_res = Alchemy.trigger_potion_shatter_effects!(stage, "meadow_mead", Godot::Vector3.new(2.0_f32, 0.0_f32, 2.0_f32), Godot::Vector3::UP)
      assert_not_nil mead_res.grass_patch, "Meadow's Mead must grow a MeadowGrassPatch"
      if gp = mead_res.grass_patch
        assert_not_nil gp.grass_mesh_instance, "MeadowGrassPatch must build GrassCarpetMesh"
        assert_not_nil gp.shader_material, "MeadowGrassPatch must compile meadow_grass.gdshader"
        assert_eq gp.lifetime, 120.0_f32, "MeadowGrassPatch must last 2 minutes (120s)"
      end

      # 6. Liquid Sunshine -> SunshineFlashVfx (`OmniLight3D` + screen wash)
      sun_res = Alchemy.trigger_potion_shatter_effects!(stage, "liquid_sunshine", Godot::Vector3.new(0.0_f32, 1.2_f32, 0.0_f32), Godot::Vector3::UP)
      assert_not_nil sun_res.sunshine_flash, "Liquid Sunshine must spawn SunshineFlashVfx"
      if sf = sun_res.sunshine_flash
        assert_not_nil sf.flash_light, "SunshineFlashVfx must create high-energy OmniLight3D"
        assert_not_nil sf.screen_wash_rect, "SunshineFlashVfx must create screen flash wash"
      end

      # 7. Bottled Cobweb -> floor/wall hits do NOT spawn a cobweb; ceiling hits (`normal.y <= -0.35`) DO spawn a live `SpiderWeb`!
      floor_web_res = Alchemy.trigger_potion_shatter_effects!(stage, "bottled_cobweb", Godot::Vector3.new(0.0_f32, 0.0_f32, 0.0_f32), Godot::Vector3::UP)
      assert_nil floor_web_res.ceiling_cobweb, "Bottled Cobweb hitting the floor must NOT create a cobweb"
      wall_web_res = Alchemy.trigger_potion_shatter_effects!(stage, "bottled_cobweb", Godot::Vector3.new(0.0_f32, 2.0_f32, 0.0_f32), Godot::Vector3::RIGHT)
      assert_nil wall_web_res.ceiling_cobweb, "Bottled Cobweb hitting a vertical wall must NOT create a cobweb"
      ceil_web_res = Alchemy.trigger_potion_shatter_effects!(stage, "bottled_cobweb", Godot::Vector3.new(0.0_f32, 4.5_f32, 0.0_f32), Godot::Vector3::DOWN)
      assert_not_nil ceil_web_res.ceiling_cobweb, "Bottled Cobweb hitting the ceiling must spawn a live SpiderWeb"
      if cweb = ceil_web_res.ceiling_cobweb
        assert_not_nil cweb.web_mesh_instance, "Ceiling Bottled Cobweb must build WebMesh"
        assert_not_nil cweb.spider_sprite, "Ceiling Bottled Cobweb must spawn crawling SpiderSprite"
      end

      # 8. Verify 12 Potion Orb 719x695 eye expression textures, saved DialogLine orb_expression metadata,
      #    held angry/closed shader binding, and mid-air Startled WorldPotionOrb throws live in Godot!
      Alchemy::ALL_POTION_ORB_EYE_PATHS.each do |epath|
        etex = Alchemy.potion_orb_eye_texture(epath)
        assert_not_nil etex, "Potion Orb eye frame #{epath} must load as Texture2D"
        if et = etex
          assert_true et.get_width == 719_i64 && et.get_height == 695_i64, "Potion Orb eye frame #{epath} must be 719x695 (got #{et.get_width}x#{et.get_height})"
        end
      end
      assert_eq Dialog.load_or_build_orb_line("shitty_wizard").not_nil!.orb_expression, Dialog::OrbExpression::Angry, "shitty_wizard.tres must persist Angry expression"
      assert_eq Dialog.load_or_build_orb_line("oh_god_please_dont_throw_me").not_nil!.orb_expression, Dialog::OrbExpression::Startled, "throw plea .tres must persist Startled expression"
      assert_eq Dialog.load_or_build_orb_line("vomit").not_nil!.orb_expression, Dialog::OrbExpression::Closed, "vomit.tres must persist Closed expression"

      orb_packed = Godot::ResourceLoader.load("res://scenes/potion_orb.tscn").godot_as?(Godot::PackedScene)
      assert_not_nil orb_packed, "potion_orb.tscn must load for expression test"
      if op = orb_packed
        if held_orb = op.instantiate.godot_as?(PotionOrb)
          stage.add_child(held_orb)
          dh.stop_all!
          held_orb._process(0.016)
          assert_true held_orb.eyes_opacity > 0.95_f32, "Held PotionOrb must enable eyes_opacity = 1.0"
          assert_eq held_orb.current_expression, Dialog::OrbExpression::Neutral, "Idle held PotionOrb must start Neutral"

          angry_line = Dialog.load_or_build_orb_line("shitty_wizard").not_nil!
          assert_true dh.play_line(angry_line, Dialog::Priority::OutcomeReaction), "Angry orb line must play"
          held_orb._process(0.032)
          assert_eq held_orb.current_expression, Dialog::OrbExpression::Angry, "Held PotionOrb must switch to Angry eyes when speaking shitty_wizard"
          if spr = held_orb.get_node_or_null("OrbHolder/OrbViewport/OrbSprite").try(&.godot_as?(Godot::Sprite2D))
            if smat = spr.get_material.try(&.godot_as?(Godot::ShaderMaterial))
              bound_etex = smat.call("get_shader_parameter", "eyes_tex").as_obj.try(&.godot_as?(Godot::Texture2D))
              assert_not_nil bound_etex, "Held PotionOrb shader must bind eyes_tex Texture2D"
              if bet = bound_etex
                assert_true bet.resource_path.includes?("potion_orb_angry"), "Held PotionOrb eyes_tex must bind angry sprite (got #{bet.resource_path})"
              end
            end
          end
        end
      end

      dh.stop_all!
      thrown_worb = Godot.create(WorldPotionOrb)
      stage.add_child(thrown_worb)
      thrown_worb.global_position = Godot::Vector3.new(0.0_f32, 3.0_f32, 0.0_f32)
      thrown_worb._ready
      thrown_worb.seed_launch_velocity!(Godot::Vector3.new(2.0_f32, 4.0_f32, -7.5_f32))
      thrown_worb.simulate_world_step!(0.032_f32)
      assert_eq thrown_worb.current_expression, Dialog::OrbExpression::Startled, "Airborne thrown WorldPotionOrb must switch to Startled expression"
      if wsmat = thrown_worb.world_shader_material
        w_etex = wsmat.call("get_shader_parameter", "eyes_tex").as_obj.try(&.godot_as?(Godot::Texture2D))
        assert_not_nil w_etex, "WorldPotionOrb shader must bind eyes_tex Texture2D"
        if wet = w_etex
          assert_true wet.resource_path.includes?("potion_orb_startled"), "Thrown WorldPotionOrb eyes_tex must bind startled sprite (got #{wet.resource_path})"
        end
      end

      # 9. Verify post-shake dizzy1..3 (`Closed` eyes), seed pickup (`thats_a_seed1..3`),
      #    100% Potionomicon `congrats`, and 2x held Potionomicon icon size live in Godot!
      {"dizzy1", "dizzy2", "dizzy3"}.each do |did|
        assert_eq Dialog.load_or_build_orb_line(did).not_nil!.orb_expression, Dialog::OrbExpression::Closed, "#{did}.tres must persist Closed expression"
      end
      congrats_dl = Dialog.load_or_build_orb_line("congrats").not_nil!
      assert_true congrats_dl.non_interruptible, "congrats.tres must be non_interruptible"

      hands_packed = Godot::ResourceLoader.load("res://scenes/player_hands.tscn").godot_as?(Godot::PackedScene)
      assert_not_nil hands_packed, "player_hands.tscn must load"
      if hp = hands_packed
        if live_hands = hp.instantiate.godot_as?(PlayerHands)
          stage.add_child(live_hands)
          dh.stop_all!
          dh.reset_spoken_history!
          live_journal = Alchemy::DiscoveryJournal.new
          live_hands.journal_override = live_journal
          live_orb = live_hands.equip_orb!(Alchemy::HandSide::Left)
          assert_not_nil live_orb, "PlayerHands must equip left PotionOrb"

          # Held closed Potionomicon renders at 2x size (240x240)
          assert_true live_hands.equip_potionomicon!(Alchemy::HandSide::Right), "PlayerHands must equip right Potionomicon"
          if r_tex = live_hands.get_node_or_null("RightHeldItemCard/Icon").try(&.godot_as?(Godot::TextureRect))
            assert_true (r_tex.get_size.x.to_f32 - 240.0_f32).abs < 0.5_f32 && (r_tex.get_size.y.to_f32 - 240.0_f32).abs < 0.5_f32,
              "Held closed Potionomicon icon must be 240x240 (2x size, got #{r_tex.get_size})"
          end
          live_hands.right_slot.clear_item!

          # Picking up any seed triggers `thats_a_seed1`
          assert_true live_hands.equip_seed_id!(Alchemy::HandSide::Right, "greenleaf_seed"), "PlayerHands must equip greenleaf_seed"
          assert_eq dh.active_line_for(Dialog::Character::PotionOrb).try(&.effective_id), "thats_a_seed1",
            "Picking up first seed must play thats_a_seed1"
          live_hands.right_slot.clear_item!
          dh.stop_all!

          # Post-shake dizzy line plays right after shaking stops and before Tab spits out the potion
          if lorb = live_orb
            lorb.journal_override = live_journal
            assert_true lorb.feed_recipe_ingredient_id("greenleaf"), "PotionOrb must accept greenleaf"
            dh.stop_all!
            lorb.set_shake_held(true, manage_mouse_capture: false)
            10.times do |i|
              dir = (i % 2 == 0) ? 1.0_f32 : -1.0_f32
              lorb.feed_shake_mouse_delta(dir * 36.0_f32, 0.0_f32)
              lorb._process(0.016)
            end
            lorb.set_shake_held(false, manage_mouse_capture: false)
            lorb._process(0.016)
            live_dizzy = dh.active_line_for(Dialog::Character::PotionOrb)
            assert_not_nil live_dizzy, "Releasing shake before spit-out must play dizzy1..3"
            if ld = live_dizzy
              assert_true Dialog::DIZZY_LINE_IDS.includes?(ld.effective_id), "Expected dizzy1..3 (got #{ld.effective_id})"
            end
            assert_eq lorb.current_expression, Dialog::OrbExpression::Closed, "Dizzy PotionOrb must display Closed eyes"
            lorb.extract_or_dump_contents!
            assert_eq dh.active_line_for(Dialog::Character::PotionOrb).try(&.effective_id), "vomit", "Spitting out potion must immediately play vomit"
          end

          # Discovering final Potionomicon entry plays `congrats`
          dh.stop_all!
          req_ids = Alchemy::DiscoveryJournal.required_catalog_ids.to_a
          req_ids[0...-1].each { |cid| live_journal.discover!(cid) }
          assert_false live_journal.completed?, "Journal must not be completed with 1 entry remaining"
          live_journal.discover!(req_ids.last)
          assert_true live_journal.completed?, "Journal must report completed? once all entries are discovered"
          assert_eq dh.active_line_for(Dialog::Character::PotionOrb).try(&.effective_id), "congrats",
            "Completing 100% of the Potionomicon must play congrats"
        end
      end

      # 10. Verify fire-effect potions burn cobwebs within a small 1.25m radius using Soulantern fire VFX
      #     and drop physical Spider items while leaving distant webs untouched!
      dh.stop_all!
      near_web = Alchemy.spawn_ceiling_cobweb!(stage, Godot::Vector3.new(6.0_f32, 4.5_f32, 0.0_f32), Godot::Vector3::DOWN, 0.85_f32)
      far_web = Alchemy.spawn_ceiling_cobweb!(stage, Godot::Vector3.new(9.2_f32, 4.5_f32, 0.0_f32), Godot::Vector3::DOWN, 0.85_f32)
      assert_not_nil near_web, "Near ceiling cobweb must spawn"
      assert_not_nil far_web, "Far ceiling cobweb must spawn"
      if (nw = near_web) && (fw = far_web)
        fire_burn_res = Alchemy.trigger_potion_shatter_effects!(
          stage,
          "demon_spit",
          Godot::Vector3.new(6.4_f32, 4.45_f32, 0.0_f32),
          Godot::Vector3::DOWN
        )
        assert_eq fire_burn_res.burned_spiders.size, 1, "Fire potion within 1.25m must drop 1 spider from near cobweb"
        assert_eq fire_burn_res.burned_spiders[0].ingredient_id, "spider", "Dropped item from burned cobweb must be 'spider'"
        assert_true nw.burning?, "Near cobweb must enter burning state"
        assert_eq nw.burn_fire_patches.size, 2, "Burning cobweb must mount Soulantern PotionFirePatch flames across the web"
        assert_false fw.burning?, "Cobweb 2.8m away must NOT burn from small-radius fire potion"
        assert_false fw.harvested?, "Distant cobweb spider must remain unharvested"

        nw.step_burn!(0.45_f32)
        if wmat = nw.web_material
          sc_mid = wmat.call("get_alpha_scissor_threshold").as_f64
          assert_true sc_mid > 0.25_f64, "Burning cobweb must char and raise alpha_scissor_threshold (got #{sc_mid})"
        end
        assert_true nw.step_burn!(0.55_f32), "Burning cobweb must complete burn and queue_free after 0.85s"
      end

      # 11. Verify persistent & live Tutorial Skip option + multi-frame ShaderWarmupScreen live in Godot!
      GameSettings.persistence_enabled = false
      begin
        mm_packed = Godot::ResourceLoader.load("res://scenes/main_menu.tscn").godot_as?(Godot::PackedScene)
        assert_not_nil mm_packed, "main_menu.tscn must load for warmup & tutorial-skip test"
        if mp = mm_packed
          if mms = mp.instantiate.godot_as?(MainMenuScene)
            mms.auto_quit_on_exit = false
            stage.add_child(mms)

            if ov = mms.overlay
              assert_true ov.all_option_labels.includes?("Skip Tutorial"), "Options -> GENERAL must expose 'Skip Tutorial'"
            end

            # Live multi-frame ShaderWarmupScreen compiles & renders all 11 shaders via engine `_process` and cleans up temporary nodes
            ShaderWarmupScreen.reset_warmed_up!
            ws_opt = mms.begin_shader_warmup!(force: true)
            assert_not_nil ws_opt, "MainMenuScene#begin_shader_warmup! must mount ShaderWarmupScreen"
            if ws = ws_opt
              # Verify `Godot.create` / `find_alive_instance` identity was NOT split by `Godot::Object#active?` shadowing!
              looked_up = mms.get_node_or_null("ShaderWarmupScreen").try(&.godot_as?(ShaderWarmupScreen))
              assert_not_nil looked_up, "ShaderWarmupScreen must resolve back to the exact same Crystal instance"
              if lu = looked_up
                assert_true lu.warmup_running?, "Engine-registered ShaderWarmupScreen instance must have warmup_running? == true"
                assert_eq ws.get_child_count, 1_i64, "ShaderWarmupScreen must have exactly 1 LoadingScreenRoot child before stages run"
              end

              # Tick through real `_process(delta)` just like Godot's SceneTree main loop!
              ws._process(0.016) # Frame 1 UI presentation
              ShaderWarmupScreen::BUILD_STAGE_COUNT.times do
                ws._process(0.016)
              end
              assert_not_nil ws.warmup_stage_3d, "ShaderWarmupScreen must mount live 3D warmup stage during build"
              assert_not_nil ws.warmup_canvas_2d, "ShaderWarmupScreen must mount live 2D warmup canvas during build"
              assert_eq ws.compiled_shader_paths.size, 11, "ShaderWarmupScreen must compile all 11 project shaders"

              ShaderWarmupScreen::FLUSH_FRAME_COUNT.times do
                ws._process(0.016)
              end
              assert_true ws.completed?, "ShaderWarmupScreen must mark completed? after GPU flush frames"
              assert_nil ws.warmup_stage_3d, "ShaderWarmupScreen must free temporary 3D warmup stage after flush"
              assert_nil ws.warmup_canvas_2d, "ShaderWarmupScreen must free temporary 2D warmup canvas after flush"
              10.times { ws._process(0.04) }
              assert_false mms.shader_warmup_active?, "ShaderWarmupScreen must finish fading out"
              assert_false ws.is_visible, "ShaderWarmupScreen CanvasLayer must hide itself once fade-out completes"
            end

            # Start Game with `GameSettings.skip_tutorial = true` -> upright at PlayerSpawn with Left-Hand Orb & no tutorial lock!
            GameSettings.skip_tutorial = true
            assert_true mms.start_game!, "MainMenuScene#start_game! with skip_tutorial=true must succeed"
            if world = mms.world_instance.try(&.godot_as?(MainNode))
              assert_false world.opening_cutscene_active?, "Opening tutorial must be skipped when GameSettings.skip_tutorial is true"
              if ctrl = world.opening_cutscene_controller
                assert_true ctrl.completed?, "OpeningCutsceneController must transition directly to Completed"
                assert_true (ctrl.eye_openness - 1.0_f32).abs < 0.01_f32, "Eyes must be 100% open when tutorial is skipped"
              end
              if player = world.find_world_player
                if ph = player.get_node_or_null("PlayerHands").try(&.godot_as?(PlayerHands))
                  assert_true ph.left_slot.holds_orb?, "Skipping tutorial must still equip PotionOrb into Left Hand"
                  assert_false ph.tutorial_gate_policy.active, "Skipping tutorial must leave hand controls completely unrestricted"
                end
              end

              # Also verify skipping a running cutscene mid-flight via `skip_opening_cutscene!`
              GameSettings.skip_tutorial = false
              assert_true world.start_opening_cutscene!, "start_opening_cutscene! must start tutorial when skip_tutorial is false"
              assert_true world.opening_cutscene_active?, "Opening cutscene must be active before live skip"
              assert_true world.skip_opening_cutscene!, "MainNode#skip_opening_cutscene! must skip active tutorial"
              assert_false world.opening_cutscene_active?, "Opening cutscene must no longer be active after live skip"
            end
          end
        end
      ensure
        GameSettings.reset_defaults!
        GameSettings.persistence_enabled = true
      end
    ensure
      dh.stop_all!
      stage.free
    end
  end
end

describe "In-Editor Test Suite" do
  it "registers in-editor test suites with Lapis::Test" do
    Registry.for_category("Nodes").should_not be_empty
  end
end
