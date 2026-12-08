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
end
