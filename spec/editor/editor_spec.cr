require "spec"
require "lapis"

include Lapis::Test

test_suite "Nodes" do
  test "MainNode, SUCC, and solvin-trenchbroom classes register in ClassDB" do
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
end

describe "In-Editor Test Suite" do
  it "registers in-editor test suites with Lapis::Test" do
    Registry.for_category("Nodes").should_not be_empty
  end
end
