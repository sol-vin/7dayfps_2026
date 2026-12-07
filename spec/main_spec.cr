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
end
