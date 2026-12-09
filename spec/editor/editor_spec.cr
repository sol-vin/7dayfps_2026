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
      "WorldPotionomicon",
      "DiscoveryPopup",
      "PotionomiconOverlay",
      "PlayerHands",
      "RecipeFlowchartPanel",
      "ExplosionVfx",
      "SpiderWeb",
      "SpiderWebManager",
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
      assert_eq res[:added], 11, "Expected all 11 ingredients & potions to be added as FGD entities"
      assert_eq res[:total], 12, "Expected 1 preserved potion_orb + 11 synced ingredient/potion entities"

      info = sync_script.call("inspect_fgd_fixture", fgd).as_dict
      tagged_count = info["ingredient_tagged"].as_a.size
      assert_eq tagged_count, 11, "Expected 11 entities with get_meta('ingredient') == true"
    end

    # 1. Raw flat ingredients in `res://textures/ingredients/` load directly as 256x256 (and spider 155x201) Texture2D resources
    master = IngredientList.load_master(reload: true)
    ["greenleaf", "redshroom", "demonweed", "greenleaf_paste", "redshroom_paste"].each do |id|
      ing_def = master.find(id)
      assert_not_nil ing_def, "Master list must contain #{id}"
      if idef = ing_def
        assert_false idef.flask_potion?, "Raw ingredient #{id} must not be marked as a flask potion"
        tex = idef.effective_texture
        assert_not_nil tex, "Ingredient #{id} must resolve effective_texture"
        if t = tex
          assert_eq t.get_width, 256_i64, "Expected #{id} to load 256x256 PNG from res://textures/ingredients/#{id}.png"
        end
      end
    end

    # 2. End-result potions composite layered empty flasks (`textures/potions/<flask>/`) filled with their liquid color!
    expected_flasks = {
      "basic_salve"             => "test_tube",
      "concentrated_salve"      => "test_tube",
      "super_concetrated_salve" => "small_round_flask",
      "bombshine"               => "small_round_flask",
      "failed_brew"             => "test_tube",
    }
    expected_flasks.each do |pid, expected_folder|
      pdef = master.find(pid)
      assert_not_nil pdef, "Master list must contain potion #{pid}"
      if pd = pdef
        prof = pd.effective_flask_profile
        assert_not_nil prof, "Potion #{pid} must resolve a FlaskProfile"
        if pr = prof
          assert_eq pr.folder, expected_folder, "Expected #{pid} to use flask #{expected_folder}"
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
          sample_x = expected_folder == "test_tube" ? 130_i64 : 115_i64
          sample_y = 160_i64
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
        assert_eq t.get_width, 155_i64, "Expected spider ingredient texture width 155"
        assert_eq t.get_height, 201_i64, "Expected spider ingredient texture height 201"
      end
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
      extra_id = p.spawn_ingredient_for_test!("redshroom")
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

    # 1. Verify WorldPotionomicon loads res://textures/items/potionomicon.png (256x256)
    book_tex = WorldPotionomicon.load_book_texture
    assert_not_nil book_tex, "res://textures/items/potionomicon.png must load"
    if bt = book_tex
      assert_eq bt.get_width, 256_i64, "Expected potionomicon.png width 256"
    end

    w_book = Godot.create(WorldPotionomicon)
    assert_not_nil w_book, "WorldPotionomicon must instantiate"
    if wb = w_book
      wb._ready
      assert_eq wb.get_collision_layer.to_u32, 24_u32, "WorldPotionomicon must use Item | Interactable collision layer"
      assert_eq (wb.get_collision_mask.to_u32 & Alchemy::PLAYER_COLLISION_LAYER), 0_u32, "WorldPotionomicon must not collide with Player layer"
      pm_book = wb.get_physics_material_override
      assert_false pm_book.pointer.null?, "WorldPotionomicon must have a high-friction PhysicsMaterial override"
      assert_true pm_book.get_friction >= 2.8_f64 && pm_book.is_rough, "WorldPotionomicon PhysicsMaterial must be rough with high friction"
      wb.free
    end

    w_ing_check = Godot.create(WorldIngredient)
    if wic = w_ing_check
      wic._ready
      assert_eq (wic.get_collision_mask.to_u32 & Alchemy::PLAYER_COLLISION_LAYER), 0_u32, "WorldIngredient must not collide with Player layer"
      pm_ing = wic.get_physics_material_override
      assert_false pm_ing.pointer.null?, "WorldIngredient must have a high-friction PhysicsMaterial override"
      assert_true pm_ing.get_friction >= 2.5_f64 && pm_ing.is_rough, "WorldIngredient PhysicsMaterial must be rough with high friction"
      wic.free
    end

    w_orb_check = Godot.create(WorldPotionOrb)
    if woc = w_orb_check
      woc._ready
      assert_eq (woc.get_collision_mask.to_u32 & Alchemy::PLAYER_COLLISION_LAYER), 0_u32, "WorldPotionOrb must not collide with Player layer"
      pm_orb = woc.get_physics_material_override
      assert_false pm_orb.pointer.null?, "WorldPotionOrb must have a high-friction PhysicsMaterial override"
      assert_true pm_orb.get_friction >= 3.5_f64 && pm_orb.is_rough, "WorldPotionOrb PhysicsMaterial must have highest rough friction"
      assert_true woc.get_angular_damp >= 7.0_f64, "WorldPotionOrb must strongly damp rolling spin"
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
            assert_true fpos.y >= vp.y * 0.68_f32, "Open book must sit in bottom ~25% of screen (got y=#{fpos.y}, h=#{fsz.y})"
          end

          # Before discovering Greenleaf, page 0 shows greyed-out "???"
          assert_eq overlay.page_display_data(0)[:title], "???", "Undiscovered item must be hidden as ???"

          # Equipping Greenleaf in Right Hand unlocks it -> popup triggers & Page 0 updates live to "Greenleaf"!
          assert_true ph.equip_ingredient_id!(Alchemy::HandSide::Right, "greenleaf")
          assert_eq overlay.page_display_data(0)[:title], "Greenleaf", "Discovered item must reveal real title"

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
      assert_eq wt.get_width, 512_i64, "Expected web.png width 512"
    end
    if st = spider_tex
      assert_eq st.get_width, 130_i64, "Expected spider/spider.png width 130"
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

        # 3. Brew Bombshine live using master RecipeBook: redshroom_paste + demonweed -> mix -> demonweed -> mix
        orb = Godot.create(PotionOrb)
        test_stage.add_child(orb)
        assert_true orb.feed_recipe_ingredient_id("redshroom_paste"), "Master list must feed redshroom_paste"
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
end

describe "In-Editor Test Suite" do
  it "registers in-editor test suites with Lapis::Test" do
    Registry.for_category("Nodes").should_not be_empty
  end
end
