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
    ].each do |cls|
      Godot::ClassRegistry.find(cls).should_not be_nil
    end
  end
end
