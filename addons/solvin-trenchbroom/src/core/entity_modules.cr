# Reusable Lapis `gmodule` and `@[Tool]` rebuild mixins for TrenchBroom & FuncGodot entities:
# - `Attachable`: `attach_to` TrenchBroom reparenting property with `"attach_to"` metadata sync.
# - `FacingBrushEntity`: Standard `func_godot_properties` and `facing_material` (`special/frame`) hooks.
# - `ToolRebuildable`: Debounced `@[Tool]` editor rebuild state tracking (`mark_rebuilt!`, `check_tool_rebuild!`).

gmodule Attachable do
  # Optional target entity name inside `Map` to reparent this node under after map build.
  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta("attach_to", val) if alive?
  end

  def apply_attach_to_property!(props : Godot::Dictionary) : Void
    if props.has_key?("attach_to")
      self.attach_to = (props["attach_to"].as_s rescue "").strip
    elsif !@attach_to.empty? && alive?
      set_meta("attach_to", @attach_to)
    end
  end

  def apply_attachable_properties!(props : Godot::Dictionary) : Void
    apply_attach_to_property!(props)
  end

  def sync_attach_to_meta! : Void
    if !@attach_to.empty? && alive?
      set_meta("attach_to", @attach_to)
    end
  end
end

gmodule FacingBrushEntity do
  # Raw `FuncGodot` entity property dictionary assigned by `FuncGodotEntityAssembler`.
  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if alive? && responds_to?(:_func_godot_apply_properties)
  end

  # Facing marker material (`res://textures/special/frame.tres`) used to orient the entity from its TrenchBroom brush.
  @[Export]
  property facing_material : Godot::Material? = nil

  def facing_material : Godot::Material?
    if fm = @facing_material
      return fm if fm.alive?
    end
    @facing_material = Helpers.default_facing_material
  end
end

module ToolRebuildable
  @last_config_hash : UInt64 = 0_u64
  @pending_config_hash : UInt64 = 0_u64
  @rebuild_debounce : Float64 = 0.0_f64
  @allocated_surfaces : Int64 = 0_i64

  def mark_rebuilt! : Void
    h = current_config_hash
    @last_config_hash = h
    @pending_config_hash = h
    @rebuild_debounce = 0.0_f64
  end

  def mark_tool_rebuilt! : Void
    mark_rebuilt!
  end

  def check_tool_rebuild!(delta : Float64) : Bool
    unless Godot.editor_hint?
      set_process(false) unless @pointer.null?
      return false
    end
    return false unless Helpers.tool_poll_frame?(self, delta, @last_config_hash, @pending_config_hash, @rebuild_debounce)
    if Helpers.should_rebuild_tool_node?(
         current_config_hash,
         pointerof(@last_config_hash),
         pointerof(@pending_config_hash),
         pointerof(@rebuild_debounce),
         delta,
         self
       )
      rebuild
      return true
    end
    false
  end

  def poll_tool_rebuild!(delta : Float64) : Bool
    check_tool_rebuild!(delta)
  end

  def editor_only_process!(delta : Float64) : Void
    check_tool_rebuild!(delta)
  end
end
