# Base interactive 3D object (`Interactable < StaticBody3D`) and `CustomInteractable` mixin
# for TrenchBroom & FuncGodot interactive entities.

@[Tool]
node Interactable < StaticBody3D do
  include Attachable
  include FacingBrushEntity

  @[Export]
  property prompt_text : String = "Interact"

  @[Export]
  property interact_icon : String = ""

  def interact_icon : String
    @interact_icon.empty? ? default_interact_icon : @interact_icon
  end

  def interact_icon=(val : String)
    @interact_icon = val.strip
  end

  def default_interact_icon : String
    "hand-point-up"
  end

  def effective_interact_icon : String
    raw = @interact_icon.strip.downcase
    if raw.empty? || raw == "default" || raw == "auto"
      default_interact_icon
    else
      raw = raw.lchop("fa-regular ").lchop("far ").lchop("fa-").strip
      raw.empty? ? default_interact_icon : raw
    end
  end

  def can_interact? : Bool
    @show_focus_reticle
  end

  @[Export]
  property show_focus_reticle : Bool = true

  @[ExportGroup("Signal Expressions")]
  signal_expr on_focus
  signal_expr on_unfocus
  signal_expr on_interact

  def func_godot_properties=(props : Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if alive?
  end

  signal focused
  signal unfocused
  signal interacted(actor : Godot::Node3D)

  @is_focused : Bool = false

  def _ready : Void
    set_meta("attach_to", @attach_to) unless @attach_to.empty?
    ensure_interact_collider
  end

  def _func_godot_apply_properties(props : Dictionary) : Void
    @func_godot_properties = props
    Helpers.apply_entity_name(self, props)
    Helpers.apply_point_entity_angles!(self, props)
    if props.has_key?("prompt_text")
      s = props["prompt_text"].as_s rescue ""
      @prompt_text = s unless s.empty?
    end
    if props.has_key?("interact_icon")
      @interact_icon = (props["interact_icon"].as_s rescue "").strip
    end
    if props.has_key?("show_focus_reticle")
      v = props["show_focus_reticle"]
      @show_focus_reticle = (v.as_bool rescue (v.as_i64 != 0 rescue true))
    end
    if props.has_key?("on_focus")
      @on_focus = (props["on_focus"].as_s rescue "").strip
    end
    if props.has_key?("on_unfocus")
      @on_unfocus = (props["on_unfocus"].as_s rescue "").strip
    end
    if props.has_key?("on_interact")
      @on_interact = (props["on_interact"].as_s rescue "").strip
    end
    @attach_to = Attachment.apply_property(self, props)
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    ensure_interact_collider
  end

  def focused? : Bool
    @is_focused
  end

  def focus : Void
    return if @is_focused
    @is_focused = true
    set_process(true) if !@pointer.null? && alive? && !Engine.is_editor_hint
    run_on_focus(resolve_last_interactor)
    emit(focused)
  end

  def unfocus : Void
    return unless @is_focused
    @is_focused = false
    run_on_unfocus(resolve_last_interactor)
    emit(unfocused)
  end

  def interact : Void
    interact_with(nil)
  end

  def interact(actor : Godot::Node3D?) : Void
    interact_with(actor)
  end

  def resolve_last_interactor(actor : Godot::Node3D? = nil) : Godot::Node3D?
    return actor if actor && actor.alive?
    if alive? && has_meta("last_interactor")
      ptr = get_meta("last_interactor")
      if !ptr.null?
        if inst = Godot::Bridge.find_alive_instance(ptr)
          if n3d = inst.as?(Node3D)
            return n3d if n3d.alive?
          end
        end
        obj = Godot::Object.new(ptr)
        if obj.alive?
          return (obj.godot_as?(Node3D) rescue nil)
        end
      end
    end
    nil
  end

  def interact_with(actor : Godot::Node3D? = nil) : Void
    resolved_actor = resolve_last_interactor(actor)
    run(resolved_actor)
    run_on_interact(resolved_actor)
    if a = resolved_actor
      emit(interacted, a)
    else
      emit(interacted, self)
    end
  end

  def run(_actor : Godot::Node3D? = nil) : Void
  end

  def _process(_delta : Float64) : Void
    if @is_focused && @show_focus_reticle && !Engine.is_editor_hint && Diorite::DebugDrawManager.active_count > 0
      fwd = (global_basis * Vector3::FORWARD).normalized
      DebugDraw.reticle_3d(global_position + Vector3.new(0.0_f32, 0.25_f32, 0.0_f32), fwd, 0.25_f32, SolvinTrenchbroom::DebugColors::YELLOW)
    end
  end

  def ensure_interact_collider : Void
    return unless alive?
    existing_auto : CollisionShape3D? = nil
    children.each do |ch|
      if cs = ch.godot_as?(CollisionShape3D)
        next unless cs.alive?
        if cs.get_name.to_s == "AutoInteractCollider"
          existing_auto = cs
        elsif cs.get_shape
          return
        end
      end
    end

    mesh_instances = [] of MeshInstance3D
    collect_mesh_instances(self, mesh_instances)
    return if mesh_instances.empty?

    if shape = Helpers.create_combined_trimesh_shape(self, mesh_instances)
      if auto_cs = existing_auto
        auto_cs.set_shape(shape)
        auto_cs.set_transform(Transform3D::IDENTITY)
      else
        auto_cs = Godot.create(CollisionShape3D)
        auto_cs.set_name("AutoInteractCollider")
        auto_cs.set_shape(shape)
        add_child(auto_cs)
      end
    end
  end

  private def collect_mesh_instances(root : Godot::Node, list : Array(MeshInstance3D)) : Void
    return unless root.alive?
    if mi = root.godot_as?(MeshInstance3D)
      list << mi if mi.get_mesh
    end
    root.children.each { |ch| collect_mesh_instances(ch, list) }
  end
end

gmodule CustomInteractable do
  @[Export]
  property interact_icon : String = ""

  def default_interact_icon : String
    "hand"
  end

  def effective_interact_icon : String
    raw = @interact_icon.strip.downcase
    if raw.empty? || raw == "default" || raw == "auto"
      default_interact_icon
    else
      raw = raw.lchop("fa-classic ").lchop("fa-regular ").lchop("far ").lchop("fa-").strip
      raw.empty? ? default_interact_icon : raw
    end
  end

  def can_interact? : Bool
    true
  end

  def apply_interact_icon_property!(props : Godot::Dictionary) : Void
    return if props.empty?
    if props.has_key?("interact_icon")
      @interact_icon = (props["interact_icon"].as_s rescue "").strip
    end
  end

  def sync_interactable_meta! : Void
    return unless alive?
    if !SolvinTrenchbroom::Hooks.gameplay_runtime_active?(self) || has_meta("serialize_on_rebuild")
      remove_meta("is_interactable") if has_meta("is_interactable")
      remove_meta("interact_icon") if has_meta("interact_icon")
      return
    end
    set_meta("is_interactable", can_interact?)
    set_meta("interact_icon", effective_interact_icon)
  end
end
