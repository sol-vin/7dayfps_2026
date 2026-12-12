require "spec"
require "../src/main"

describe MainNode do
  it "registers MainNode with Godot ClassRegistry" do
    entry = Godot::ClassRegistry.find("MainNode")
    entry.should_not be_nil
    entry.not_nil!.parent_name.should eq("Node3D")
    entry.not_nil!.signals.map(&.name).should contain("initialized")
  end

  it "registers SUCC and SolvinTrenchbroom classes in ClassRegistry" do
    [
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
    ].each do |cls|
      Godot::ClassRegistry.find(cls).should_not be_nil
    end
  end

  it "exposes PotionOrb signals and CrShader::Liquid shake-to-mix & slow settling" do
    orb_entry = Godot::ClassRegistry.find("PotionOrb").not_nil!
    orb_entry.parent_name.should eq("Control")
    sig_names = orb_entry.signals.map(&.name)
    sig_names.should contain("ingredient_eaten")
    sig_names.should contain("mix_progressed")
    sig_names.should contain("mix_completed")
    sig_names.should contain("shake_started")
    sig_names.should contain("shake_ended")

    cfg = CrShader::Liquid::OrbLiquidConfig.new(require_shake_to_mix: true)
    state = CrShader::Liquid::OrbLiquidState.new(fill_amount: 0.40_f32, viscosity: 0.22_f32)
    state.feed_ingredient!(CrShader::Liquid::RgbaColor.hex("#f43f5e"), 0.15_f32, 0.35_f32, 1.0_f32, cfg)

    # Remains unmixed while stationary
    20.times { state.step!(0.05_f32, cfg) }
    state.mixing_active.should be_true
    state.mix_progress.should be_close(cfg.initial_unmixed_reveal, 0.001_f32)

    # Advances mix_progress when shaken
    state.apply_shake_impulse!(1500.0_f32, 400.0_f32, -12.0_f32, cfg)
    snap = state.step!(1.0_f32 / 30.0_f32, cfg)
    snap.wobble_tilt.finite?.should be_true
    snap.mix_progress.should be > cfg.initial_unmixed_reveal
  end

  it "keeps passive mouse-look and movement sway subtle and framerate-independent without mixing" do
    orb_entry = Godot::ClassRegistry.find("PotionOrb").not_nil!
    prop_names = orb_entry.properties.map(&.name)
    prop_names.should contain("look_sway_intensity")
    prop_names.should contain("locomotion_sway_intensity")

    cfg = CrShader::Liquid::OrbLiquidConfig.new(require_shake_to_mix: true)

    # Simulate a 90-degree mouse-look turn over 0.4s at 60 FPS vs 144 FPS
    state_60 = CrShader::Liquid::OrbLiquidState.new(fill_amount: 0.50_f32, viscosity: 0.22_f32)
    state_144 = CrShader::Liquid::OrbLiquidState.new(fill_amount: 0.50_f32, viscosity: 0.22_f32)
    total_turn = (Math::PI * 0.5).to_f32

    peak_tilt_60 = 0.0_f32
    24.times do
      ix, iy, iang = PotionOrb.compute_passive_sway_impulses(0.0_f32, 0.0_f32, total_turn / 24.0_f32)
      state_60.apply_motion_impulse!(ix, iy, iang, cfg)
      snap = state_60.step!(1.0_f32 / 60.0_f32, cfg)
      peak_tilt_60 = Math.max(peak_tilt_60, snap.wobble_tilt.abs)
    end

    peak_tilt_144 = 0.0_f32
    58.times do
      ix, iy, iang = PotionOrb.compute_passive_sway_impulses(0.0_f32, 0.0_f32, total_turn / 58.0_f32)
      state_144.apply_motion_impulse!(ix, iy, iang, cfg)
      snap = state_144.step!(1.0_f32 / 144.0_f32, cfg)
      peak_tilt_144 = Math.max(peak_tilt_144, snap.wobble_tilt.abs)
    end

    # Subtle lean (~1-2 deg, < 0.04 rad) and consistent across framerates
    peak_tilt_60.should be > 0.002_f32
    peak_tilt_60.should be < 0.04_f32
    peak_tilt_144.should be_close(peak_tilt_60, 0.005_f32)
    state_144.agitation.should be < 0.05_f32

    # Wrap-around across -PI / +PI boundary produces no spike
    prev_yaw = 3.12_f32
    next_yaw = -3.12_f32
    _, _, wrap_ang = PotionOrb.compute_passive_sway_impulses(0.0_f32, 0.0_f32, next_yaw - prev_yaw)
    wrap_ang.abs.should be < 0.02_f32

    # Starting a 6 m/s strafe over 0.2s produces only gentle sway (< 0.05 rad)
    state_walk = CrShader::Liquid::OrbLiquidState.new(fill_amount: 0.50_f32, viscosity: 0.22_f32)
    12.times do
      ix, iy, iang = PotionOrb.compute_passive_sway_impulses(6.0_f32 / 12.0_f32, 0.0_f32, 0.0_f32)
      state_walk.apply_motion_impulse!(ix, iy, iang, cfg)
      state_walk.step!(1.0_f32 / 60.0_f32, cfg)
    end
    state_walk.wobble_tilt.abs.should be < 0.05_f32
    state_walk.agitation.should be < 0.07_f32
  end

  it "integrates bubble, wave, and swirl phases monotonically without scrolling backward on movement stop and preserves phase across WorldPotionOrb drop/pickup" do
    orb = PotionOrb.new
    orb.fill_amount = 0.45_f32
    orb.viscosity = 0.20_f32
    orb.eat_ingredient(Color.new(0.95_f32, 0.25_f32, 0.37_f32, 1.0_f32), 0.10_f32, 0.55_f32, 1.0_f32)

    prev_b = 0.0_f32
    prev_w = 0.0_f32
    prev_s = 0.0_f32

    # 1. Start moving & shaking vigorously
    24.times do |i|
      dir = i.even? ? 1.0_f32 : -1.0_f32
      ix, iy, iang = PotionOrb.compute_passive_sway_impulses(dir * 1.2_f32, 0.5_f32, dir * 0.08_f32)
      orb.apply_sway_impulse(ix, iy, iang)
      snap = orb.simulate_step!(1.0_f32 / 60.0_f32)
      snap.bubble_phase.should be > prev_b
      snap.wave_phase.should be > prev_w
      snap.swirl_phase.should be > prev_s
      prev_b = snap.bubble_phase
      prev_w = snap.wave_phase
      prev_s = snap.swirl_phase
    end

    # 2. Abruptly stop moving while agitation & viscosity settle — phases must never rewind
    90.times do
      snap = orb.simulate_step!(1.0_f32 / 60.0_f32)
      (snap.bubble_phase - prev_b).should be > 0.0_f32
      (snap.wave_phase - prev_w).should be > 0.0_f32
      (snap.swirl_phase - prev_s).should be > 0.0_f32
      prev_b = snap.bubble_phase
      prev_w = snap.wave_phase
      prev_s = snap.swirl_phase
    end

    # 3. Drop into WorldPotionOrb, simulate in 3D world, and re-pickup into PotionOrb without phase reset/jump
    dropped_snap = orb.export_snapshot(extra_agitation: 0.25_f32)
    dropped_snap.bubble_phase.should be_close(prev_b, 0.0001_f32)

    world_orb = WorldPotionOrb.new
    world_orb.apply_snapshot!(dropped_snap)
    world_step_snap = world_orb.simulate_world_step!(1.0_f32 / 60.0_f32, 0.4_f32, -0.2_f32, 0.1_f32)
    world_step_snap.bubble_phase.should be > prev_b

    pickup_snap = world_orb.brew_snapshot
    restored_orb = PotionOrb.new
    restored_orb.restore_snapshot!(pickup_snap)
    next_snap = restored_orb.simulate_step!(1.0_f32 / 60.0_f32)
    next_snap.bubble_phase.should be > world_step_snap.bubble_phase
  end

  it "registers MainMenuScene, GameMenuOverlay, PauseMenuController, MenuCameraRig, and CreditsScene and persists clean non-lsdjam GameSettings" do
    [
      "MainMenuScene",
      "GameMenuOverlay",
      "PauseMenuController",
      "MenuCameraRig",
      "CreditsScene",
    ].each do |cls|
      Godot::ClassRegistry.find(cls).should_not be_nil
    end

    GameSettings.persistence_enabled = false
    begin
      GameSettings.reset_defaults!
      GameSettings::RESOLUTIONS.map(&.label).should eq([
        "1280 x 720",
        "1600 x 900",
        "1920 x 1080",
        "2560 x 1440",
        "3840 x 2160",
      ])

      action_ids = InputBindings::REBINDABLE_ACTIONS.map(&.id)
      action_ids.should contain("forward")
      action_ids.should contain("jump")
      action_ids.should contain("crouch")
      action_ids.should contain("sprint")
      action_ids.should contain("hand_left")
      action_ids.should contain("hand_right")
      action_ids.should contain("use_left")
      action_ids.should contain("use_right")
      action_ids.should contain("use_secondary_left")
      action_ids.should contain("use_secondary_right")
      action_ids.should contain("interact")
      action_ids.should_not contain("tape_inspect")
      action_ids.should_not contain("crosshair_reveal")

      GameSettings.fullscreen = true
      GameSettings.resolution_index = 3
      GameSettings.render_scale = 0.75_f32
      GameSettings.vsync = false
      GameSettings.master_volume = 0.80_f32
      GameSettings.music_volume = 0.55_f32
      GameSettings.sfx_volume = 0.70_f32
      GameSettings.mouse_sensitivity = 3.2_f32
      GameSettings.fov = 98.0_f32
      GameSettings.invert_mouse_y = true
      GameSettings.view_bob = false
      GameSettings.controller_sensitivity = 1.9_f32
      GameSettings.invert_controller_y = true
      InputBindings.set_kbm_binding!("use_left", InputBindings::BindingSpec.key(Godot::Key::Z), apply: false).should be_true

      ini = GameSettings.to_ini
      ini.includes?("mobile_shader_quality").should be_false
      ini.includes?("perf_overlay_enabled").should be_false
      ini.includes?("speech_volume").should be_false
      ini.includes?("toggle_tape_inspect").should be_false
      ini.includes?("touch_controls_mode").should be_false

      GameSettings.reset_defaults!
      GameSettings.load_from_ini!(ini)
      GameSettings.fullscreen.should be_true
      GameSettings.resolution_index.should eq(3)
      GameSettings.render_scale.should be_close(0.75_f32, 0.001_f32)
      GameSettings.vsync.should be_false
      GameSettings.master_volume.should be_close(0.80_f32, 0.001_f32)
      GameSettings.music_volume.should be_close(0.55_f32, 0.001_f32)
      GameSettings.sfx_volume.should be_close(0.70_f32, 0.001_f32)
      GameSettings.mouse_sensitivity.should be_close(3.2_f32, 0.001_f32)
      GameSettings.fov.should be_close(98.0_f32, 0.01_f32)
      GameSettings.invert_mouse_y.should be_true
      GameSettings.view_bob.should be_false
      GameSettings.controller_sensitivity.should be_close(1.9_f32, 0.001_f32)
      GameSettings.invert_controller_y.should be_true
      InputBindings.kbm_binding_for("use_left").code.should eq(Godot::Key::Z.value)

      # Verify CreditsScene BBCode text, upward scroll, end-of-credits flash, final screen, & Steam URLs
      CreditsScene::DEFAULT_CREDITS_TEXT.should contain("[b]sol.vin[/b]\nProgramming\nPotion Orb VA\n\n[b]null[/b]\nArt\nConcept\n\n[b]Lighthoof Dryden[/b]\nWizard VA\n\n[b]Rek U[/b]\nDemon Orb VA\n\n[b]Vindsvept[/b]\nMusic")
      credits = CreditsScene.new
      credits.standalone_scene_change = false
      credits.external_links_enabled = false
      credits.scroll_speed = 100.0_f32
      vp = Godot::Vector2.new(1152.0_f32, 648.0_f32)
      credits.reset_scroll!(vp)
      credits.showing_final_screen?.should be_false
      start_y = credits.scroll_y
      start_y.should be > 648.0_f32
      credits.step_scroll!(1.0_f32, fast_forward: false, viewport_size: vp).should be_false
      credits.scroll_y.should be_close(start_y - 100.0_f32, 0.01_f32)
      credits.step_scroll!(12.0_f32, fast_forward: false, viewport_size: vp).should be_true
      credits.finished?.should be_true
      credits.showing_final_screen?.should be_true
      credits.flash_alpha.should be_close(CreditsScene::FLASH_PEAK_ALPHA, 0.01_f32)
      credits.step_flash!(0.20_f32).should be < CreditsScene::FLASH_PEAK_ALPHA
      credits.step_flash!(0.50_f32).should eq(0.0_f32)
      credits.open_game_url!(CreditsScene::SOLO_OASIS_STEAM_URL).should be_true
      credits.open_game_url!(CreditsScene::DISINHERITED_STEAM_URL).should be_true
      credits.opened_urls.should eq([
        "https://store.steampowered.com/app/4903000/Solo_Oasis__Unlimited_Places/",
        "https://store.steampowered.com/app/2935710/Disinherited/",
      ])
    ensure
      GameSettings.reset_defaults!
      GameSettings.persistence_enabled = true
    end
  end
end
