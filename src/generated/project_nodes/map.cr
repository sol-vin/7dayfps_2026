# Generated strongly typed wrapper for GDScript node `Map`
# Script Path: res://scripts/map.gd
module Godot
  class Map < Godot::Node3D
    def initialize(pointer : Void* = Pointer(Void).null)
      super(pointer)
    end

    def self.from(node : Godot::Object) : self
      new(node.pointer)
    end

    # Property `_build_func` (Void)
    def _build_func : String
      call_str("get", "_build_func")
    end

    def _build_func=(val) : Void
      call("set", "_build_func", val)
    end

    # Property `_clear_func` (Void)
    def _clear_func : String
      call_str("get", "_clear_func")
    end

    def _clear_func=(val) : Void
      call("set", "_clear_func", val)
    end

    # Property `_open_tb_func` (Void)
    def _open_tb_func : String
      call_str("get", "_open_tb_func")
    end

    def _open_tb_func=(val) : Void
      call("set", "_open_tb_func", val)
    end

    # Property `local_map_file` (String)
    def local_map_file : String
      call_str("get", "local_map_file")
    end

    def local_map_file=(val) : Void
      call("set", "local_map_file", val)
    end

    # Property `global_map_file` (String)
    def global_map_file : String
      call_str("get", "global_map_file")
    end

    def global_map_file=(val) : Void
      call("set", "global_map_file", val)
    end

    # Property `_map_file_internal` (String)
    def _map_file_internal : String
      call_str("get", "_map_file_internal")
    end

    def _map_file_internal=(val) : Void
      call("set", "_map_file_internal", val)
    end

    # Property `map_settings` (Godot::FuncGodotMapSettings?)
    def map_settings : Godot::FuncGodotMapSettings?
      call_obj_as(Godot::FuncGodotMapSettings, "get", "map_settings")
    end

    def map_settings=(val) : Void
      call("set", "map_settings", val)
    end

    # Property `build_flags` (Int64)
    def build_flags : Int64
      call_i64("get", "build_flags")
    end

    def build_flags=(val) : Void
      call("set", "build_flags", val)
    end

    # Property `hyperplane_size` (Float64)
    def hyperplane_size : Float64
      call_f64("get", "hyperplane_size")
    end

    def hyperplane_size=(val) : Void
      call("set", "hyperplane_size", val)
    end

    # Method `_ready` -> Void
    def _ready : Void
      call("_ready")
      nil
    end

    # Method `verify_and_build` -> Void
    def verify_and_build : Void
      call("verify_and_build")
      nil
    end

    # Method `build` -> Void
    def build : Void
      call("build")
      nil
    end

    # Method `on_build_complete` -> Void
    def on_build_complete : Void
      call("on_build_complete")
      nil
    end

    # Method `_on_unhandled_map_child` -> Void
    def _on_unhandled_map_child(_child : Godot::Node, _scene_owner : Godot::Node) : Void
      call("_on_unhandled_map_child", _child, _scene_owner)
      nil
    end

    # Method `_on_post_map_build` -> Void
    def _on_post_map_build(_scene_owner : Godot::Node) : Void
      call("_on_post_map_build", _scene_owner)
      nil
    end

    # Method `_make_attachment_list` -> Void
    def _make_attachment_list : Void
      call("_make_attachment_list")
      nil
    end

    # Method `_run_attachment` -> Void
    def _run_attachment(list : Godot::Dictionary, node : Godot::Node, scene_owner : Godot::Node) : Void
      call("_run_attachment", list, node, scene_owner)
      nil
    end

    # Method `_get_attach_to_target` -> String
    def _get_attach_to_target(n : Godot::Node) : String
      call_str("_get_attach_to_target", n)
    end

    # Method `_clear_owner_recursive` -> Void
    def _clear_owner_recursive(node : Godot::Node) : Void
      call("_clear_owner_recursive", node)
      nil
    end

    # Method `_set_owner_recursive` -> Void
    def _set_owner_recursive(node : Godot::Node, new_owner : Godot::Node) : Void
      call("_set_owner_recursive", node, new_owner)
      nil
    end

    # Method `fail_build` -> Void
    def fail_build(reason : String, notify : Bool) : Void
      call("fail_build", reason, notify)
      nil
    end

    # Method `clear_children` -> Void
    def clear_children : Void
      call("clear_children")
      nil
    end

    # Method `verify` -> Int64
    def verify : Int64
      call_i64("verify")
    end

    # Method `open_in_trenchbroom` -> Int64
    def open_in_trenchbroom : Int64
      call_i64("open_in_trenchbroom")
    end

    # Bound Signal `on_rebuild_complete`
    def on_rebuild_complete : Godot::BoundSignal
      signal("on_rebuild_complete")
    end

    # Bound Signal `build_failed`
    def build_failed : Godot::BoundSignal
      signal("build_failed")
    end

    # Bound Signal `build_complete`
    def build_complete : Godot::BoundSignal
      signal("build_complete")
    end
  end
end

alias Map = Godot::Map
