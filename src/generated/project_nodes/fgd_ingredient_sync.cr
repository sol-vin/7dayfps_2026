# Generated strongly typed wrapper for GDScript node `FGDIngredientSync`
# Script Path: res://scripts/fgd_ingredient_sync.gd
module Godot
  class FGDIngredientSync < Godot::RefCounted
    def initialize(pointer : Void* = Pointer(Void).null)
      super(pointer)
    end

    def self.from(node : Godot::Object) : self
      new(node.pointer)
    end

    # Method `create_test_fgd_fixture` -> Godot::FuncGodotFGDFile?
    def create_test_fgd_fixture : Godot::FuncGodotFGDFile?
      call_obj_as(Godot::FuncGodotFGDFile, "create_test_fgd_fixture")
    end

    # Method `inspect_fgd_fixture` -> Void
    def inspect_fgd_fixture(target_fgd : Godot::Resource) : Void
      call("inspect_fgd_fixture", target_fgd)
      nil
    end

    # Method `sync_fgd` -> Void
    def sync_fgd(target_fgd : Godot::Resource, specs : Godot::Array, save_to_disk : Bool, export_trenchbroom_fgd : Bool) : Void
      call("sync_fgd", target_fgd, specs, save_to_disk, export_trenchbroom_fgd)
      nil
    end

    # Method `sync_plant_seeds_fgd` -> Void
    def sync_plant_seeds_fgd(target_fgd : Godot::Resource, specs : Godot::Array, save_to_disk : Bool, export_trenchbroom_fgd : Bool) : Void
      call("sync_plant_seeds_fgd", target_fgd, specs, save_to_disk, export_trenchbroom_fgd)
      nil
    end
  end
end

alias FGDIngredientSync = Godot::FGDIngredientSync
