# Extension & lifecycle hook registry for `solvin-trenchbroom`.
#
# Allows companion addons (such as `solvin-proc`) and host game projects to tie in
# custom material resolvers, rendering/shader pipelines, player character controllers,
# rebuild passes, and level-streaming hooks without coupling `solvin-trenchbroom`
# to any specific shader or gameplay framework.

module SolvinTrenchbroom
  module DebugColors
    YELLOW     = Godot::Color.new(1.0_f32, 0.976_f32, 0.443_f32, 1.0_f32)
    LIME_GREEN = Godot::Color.new(0.608_f32, 0.835_f32, 0.278_f32, 1.0_f32)
    RED        = Godot::Color.new(0.933_f32, 0.188_f32, 0.275_f32, 1.0_f32)
    PINK       = Godot::Color.new(0.875_f32, 0.259_f32, 0.431_f32, 1.0_f32)
    LIGHT_BLUE = Godot::Color.new(0.498_f32, 0.827_f32, 0.902_f32, 1.0_f32)
    SKY_BLUE   = Godot::Color.new(0.780_f32, 0.969_f32, 0.949_f32, 1.0_f32)
    MIDNIGHT   = Godot::Color.new(0.047_f32, 0.031_f32, 0.165_f32, 1.0_f32)
    PEACH      = Godot::Color.new(1.0_f32, 0.310_f32, 0.310_f32, 1.0_f32)
    ORANGE     = Godot::Color.new(1.0_f32, 0.498_f32, 0.310_f32, 1.0_f32)
  end

  module Hooks
    extend self

    record PostRebuildPass, priority : Int32, name : String, callback : Proc(Godot::Node, Nil)

    @@node_rebuilders = [] of Proc(Godot::Node, Bool)
    @@post_rebuild_passes = [] of PostRebuildPass
    @@rebuild_handler_completed_hooks = [] of Proc(Godot::Node, Nil)
    @@targetter_processed_hooks = [] of Proc(Godot::Node, Godot::Node, Nil)

    @@brush_ready_hooks = [] of Proc(Godot::Node, Nil)
    @@brush_rebuilt_hooks = [] of Proc(Godot::Node, Bool, Nil)
    @@entity_property_hooks = [] of Proc(Godot::Node, Godot::Dictionary, Array(Godot::GeometryInstance3D), Nil)

    @@named_material_resolver : Proc(String, Godot::Material?)? = nil
    @@override_material_resolver : Proc(Godot::Material?, String, String, String, Godot::Material?)? = nil
    @@seam_force_field_material_builder : Proc(Godot::Node, Godot::Material?)? = nil

    @@player_finder : Proc(Godot::Node?, Godot::Node3D?)? = nil
    @@player_predicate : Proc(Godot::Node, Bool)? = nil
    @@player_spawn_aligner : Proc(Godot::Node3D, Godot::Node3D, Bool)? = nil
    @@player_relative_teleporter : Proc(Godot::Node3D, Godot::Node3D, Godot::Node3D, Bool)? = nil
    @@player_direct_teleporter : Proc(Godot::Node3D, Godot::Node3D, Bool)? = nil
    @@player_loading_blocker : Proc(Godot::Node3D, Bool, Nil)? = nil

    @@level_before_rebuild_hooks = [] of Proc(Godot::Node, Nil)
    @@level_after_rebuild_hooks = [] of Proc(Godot::Node, Nil)
    @@level_ready_hooks = [] of Proc(Godot::Node, Bool, Nil)
    @@level_unloading_hooks = [] of Proc(Godot::Node, Nil)
    @@level_removed_hooks = [] of Proc(String, Nil)
    @@level_mounted_hooks = [] of Proc(Godot::Node, Godot::Node, Godot::Node?, Set(String), Nil)
    @@capability_detectors = [] of Proc(Godot::Node, Set(String), Nil)
    @@deferred_scatter_predicates = [] of Proc(Godot::Node, Bool)
    @@areas_process_hooks = [] of Proc(Godot::Node, Float64, Nil)
    @@scene_scope_root_predicate : Proc(Godot::Node, Bool)? = nil
    @@gameplay_runtime_predicate : Proc(Godot::Node?, Bool)? = nil
    @@registered_fgds = Hash(String, Int32).new
    @@registered_patch_scripts = Hash(String, Int32).new

    # --- Modular FGD & Entity Patch Script Registration ---

    def register_fgd(res_path : String, priority : Int32 = 100) : Void
      clean = res_path.strip
      return if clean.empty?
      @@registered_fgds[clean] = priority
      sync_fgd_registry_to_engine!
    end

    def unregister_fgd(res_path : String) : Void
      clean = res_path.strip
      return if clean.empty?
      @@registered_fgds.delete(clean)
      sync_fgd_registry_to_engine!
    end

    def registered_fgds : Hash(String, Int32)
      @@registered_fgds.dup
    end

    def register_entity_patch_script(res_path : String, priority : Int32 = 100) : Void
      clean = res_path.strip
      return if clean.empty?
      @@registered_patch_scripts[clean] = priority
      sync_fgd_registry_to_engine!
    end

    def registered_entity_patch_scripts : Hash(String, Int32)
      @@registered_patch_scripts.dup
    end

    def sync_fgd_registry_to_engine! : Void
      return unless Godot::Bridge.init_done?
      begin
        eng = Godot::Engine.singleton
        return if eng.pointer.null?
        fgd_lines = String.build do |io|
          @@registered_fgds.each do |path, prio|
            io << prio << '|' << path << '\n'
          end
        end
        eng.set_meta("solvin_trenchbroom_crystal_fgds", fgd_lines)

        patch_lines = String.build do |io|
          @@registered_patch_scripts.each do |path, prio|
            io << prio << '|' << path << '\n'
          end
        end
        eng.set_meta("solvin_trenchbroom_crystal_patches", patch_lines)
      rescue
      end
    end

    # --- Rebuild & Post-Rebuild Passes ---

    def register_node_rebuilder(&block : Godot::Node -> Bool) : Void
      @@node_rebuilders << block
    end

    def try_rebuild_node!(node : Godot::Node) : Bool
      return false unless node.alive?
      @@node_rebuilders.each do |cb|
        return true if cb.call(node)
      end
      false
    end

    def register_post_rebuild_pass(name : String, priority : Int32 = 100, &block : Godot::Node -> Nil) : Void
      @@post_rebuild_passes.reject! { |p| p.name == name }
      @@post_rebuild_passes << PostRebuildPass.new(priority, name, block)
      @@post_rebuild_passes.sort_by!(&.priority)
    end

    def run_post_rebuild_passes!(root : Godot::Node) : Void
      return unless root.alive?
      @@post_rebuild_passes.each do |pass|
        pass.callback.call(root) if root.alive?
      end
    end

    def on_rebuild_handler_completed(&block : Godot::Node -> Nil) : Void
      @@rebuild_handler_completed_hooks << block
    end

    def notify_rebuild_handler_completed!(handler : Godot::Node) : Void
      return unless handler.alive?
      @@rebuild_handler_completed_hooks.each { |cb| cb.call(handler) if handler.alive? }
    end

    def on_targetter_processed(&block : Godot::Node, Godot::Node -> Nil) : Void
      @@targetter_processed_hooks << block
    end

    def notify_targetter_processed!(targetter : Godot::Node, target : Godot::Node) : Void
      return unless targetter.alive? && target.alive?
      @@targetter_processed_hooks.each { |cb| cb.call(targetter, target) if target.alive? }
    end

    # --- Brush & Entity Property Lifecycle ---

    def on_brush_ready(&block : Godot::Node -> Nil) : Void
      @@brush_ready_hooks << block
    end

    def notify_brush_ready!(entity : Godot::Node) : Void
      return unless entity.alive?
      @@brush_ready_hooks.each { |cb| cb.call(entity) if entity.alive? }
    end

    def on_brush_rebuilt(&block : Godot::Node, Bool -> Nil) : Void
      @@brush_rebuilt_hooks << block
    end

    def notify_brush_rebuilt!(entity : Godot::Node, force_reindex : Bool = false) : Void
      return unless entity.alive?
      @@brush_rebuilt_hooks.each { |cb| cb.call(entity, force_reindex) if entity.alive? }
    end

    def on_apply_entity_properties(&block : Godot::Node, Godot::Dictionary, Array(Godot::GeometryInstance3D) -> Nil) : Void
      @@entity_property_hooks << block
    end

    def run_entity_property_hooks!(
      node : Godot::Node,
      props : Godot::Dictionary,
      visual_instances : Array(Godot::GeometryInstance3D)
    ) : Void
      return unless node.alive?
      @@entity_property_hooks.each do |cb|
        cb.call(node, props, visual_instances) if node.alive?
      end
    end

    # --- Material Resolvers ---

    def set_named_material_resolver(&block : String -> Godot::Material?) : Void
      @@named_material_resolver = block
    end

    def resolve_named_material(spec : String) : Godot::Material?
      if cb = @@named_material_resolver
        return cb.call(spec)
      end
      nil
    end

    def set_override_material_resolver(&block : Godot::Material?, String, String, String -> Godot::Material?) : Void
      @@override_material_resolver = block
    end

    def resolve_override_material(
      brush_mat : Godot::Material?,
      color_override : String,
      style_hint : String = "",
      fallback_color : String = "white"
    ) : Godot::Material?
      if cb = @@override_material_resolver
        return cb.call(brush_mat, color_override, style_hint, fallback_color)
      end
      nil
    end

    def set_seam_force_field_material_builder(&block : Godot::Node -> Godot::Material?) : Void
      @@seam_force_field_material_builder = block
    end

    def build_seam_force_field_material(gate : Godot::Node) : Godot::Material
      if cb = @@seam_force_field_material_builder
        if mat = cb.call(gate)
          return mat if mat.alive?
        end
      end
      sm = Godot.create(Godot::StandardMaterial3D)
      sm.set_transparency(Godot::BaseMaterial3D::Transparency::TransparencyAlpha)
      sm.set_shading_mode(Godot::BaseMaterial3D::ShadingMode::ShadingModeUnshaded)
      sm.set_albedo(Godot::Color.new(0.498_f32, 0.827_f32, 0.902_f32, 0.45_f32))
      sm
    end

    # --- Player / Actor Controller Integration ---

    def set_player_finder(&block : Godot::Node? -> Godot::Node3D?) : Void
      @@player_finder = block
    end

    def find_player(context_node : Godot::Node? = nil) : Godot::Node3D?
      if cb = @@player_finder
        if p = cb.call(context_node)
          return p if p.alive?
        end
      end
      default_find_player(context_node)
    end

    def set_player_predicate(&block : Godot::Node -> Bool) : Void
      @@player_predicate = block
    end

    def is_player_node?(node : Godot::Node) : Bool
      return false unless node.alive?
      if cb = @@player_predicate
        return true if cb.call(node)
      end
      return true if node.is_a?(Godot::CharacterBody3D)
      return false if node.pointer.null?
      return true if Godot::Bridge.object_is_class(node.pointer, "CharacterBody3D")
      (node.is_in_group("player") rescue false)
    end

    def set_player_spawn_aligner(&block : Godot::Node3D, Godot::Node3D -> Bool) : Void
      @@player_spawn_aligner = block
    end

    def align_player_to_spawn!(player : Godot::Node3D, spawn_node : Godot::Node3D) : Bool
      return false unless player.alive? && spawn_node.alive?
      if cb = @@player_spawn_aligner
        return true if cb.call(player, spawn_node)
      end
      max_pitch = 89.0_f32 * Math::PI.to_f32 / 180.0_f32
      if spawn_node.is_inside_tree && player.is_inside_tree
        spawn_xf = spawn_node.global_transform
        player.global_position = spawn_xf.origin
        eul = spawn_xf.basis.get_euler
        player.global_rotation = Godot::Vector3.new(0.0_f32, eul.y, 0.0_f32)
        pitch = eul.x.clamp(-max_pitch, max_pitch)
      else
        player.position = spawn_node.position
        player.rotation = Godot::Vector3.new(0.0_f32, spawn_node.rotation.y, 0.0_f32)
        pitch = spawn_node.rotation.x.clamp(-max_pitch, max_pitch)
      end
      if rig = player.get_node_or_null("CameraRig").try(&.godot_as?(Godot::Node3D))
        rig.rotation = Godot::Vector3.new(pitch, 0.0_f32, 0.0_f32) if rig.alive?
      end
      if !Helpers.scene_authoring_mode?(spawn_node)
        if cb3d = player.godot_as?(Godot::CharacterBody3D)
          cb3d.set_velocity(Godot::Vector3::ZERO) if cb3d.alive?
        end
      end
      true
    end

    def set_player_relative_teleporter(&block : Godot::Node3D, Godot::Node3D, Godot::Node3D -> Bool) : Void
      @@player_relative_teleporter = block
    end

    def teleport_actor_relative!(caller : Godot::Node3D, body : Godot::Node3D, dest : Godot::Node3D) : Bool
      if cb = @@player_relative_teleporter
        return true if cb.call(caller, body, dest)
      end
      rel_xf = caller.global_transform.affine_inverse * body.global_transform
      body.global_transform = dest.global_transform * rel_xf
      true
    end

    def set_player_direct_teleporter(&block : Godot::Node3D, Godot::Node3D -> Bool) : Void
      @@player_direct_teleporter = block
    end

    def teleport_actor_direct!(body : Godot::Node3D, dest : Godot::Node3D) : Bool
      if cb = @@player_direct_teleporter
        return true if cb.call(body, dest)
      end
      if body.is_inside_tree && dest.is_inside_tree
        body.global_transform = dest.global_transform
      else
        body.transform = dest.transform
      end
      true
    end

    def set_player_loading_blocker(&block : Godot::Node3D, Bool -> Nil) : Void
      @@player_loading_blocker = block
    end

    def set_player_loading_blocked!(player : Godot::Node3D?, blocked : Bool) : Void
      return unless player && player.alive?
      if cb = @@player_loading_blocker
        cb.call(player, blocked)
      end
    end

    # --- Level & Areas Streaming Lifecycle ---

    def on_before_level_rebuild(&block : Godot::Node -> Nil) : Void
      @@level_before_rebuild_hooks << block
    end

    def on_after_level_rebuild(&block : Godot::Node -> Nil) : Void
      @@level_after_rebuild_hooks << block
    end

    def notify_before_level_rebuild!(level : Godot::Node) : Void
      return unless level.alive?
      @@level_before_rebuild_hooks.each { |cb| cb.call(level) if level.alive? }
    end

    def notify_after_level_rebuild!(level : Godot::Node) : Void
      return unless level.alive?
      @@level_after_rebuild_hooks.each { |cb| cb.call(level) if level.alive? }
    end

    def on_level_ready(&block : Godot::Node, Bool -> Nil) : Void
      @@level_ready_hooks << block
    end

    def notify_level_ready!(level : Godot::Node, streamed : Bool) : Void
      return unless level.alive?
      @@level_ready_hooks.each { |cb| cb.call(level, streamed) if level.alive? }
    end

    def on_level_unloading(&block : Godot::Node -> Nil) : Void
      @@level_unloading_hooks << block
    end

    def notify_level_unloading!(level : Godot::Node) : Void
      return unless level.alive?
      @@level_unloading_hooks.each { |cb| cb.call(level) if level.alive? }
    end

    def on_level_removed(&block : String -> Nil) : Void
      @@level_removed_hooks << block
    end

    def notify_level_removed!(level_slug : String) : Void
      @@level_removed_hooks.each { |cb| cb.call(level_slug) }
    end

    def register_capability_detector(&block : Godot::Node, Set(String) -> Nil) : Void
      @@capability_detectors << block
    end

    def detect_node_capabilities!(node : Godot::Node, caps : Set(String)) : Void
      return unless node.alive?
      @@capability_detectors.each { |cb| cb.call(node, caps) }
    end

    def on_level_mounted(&block : Godot::Node, Godot::Node, Godot::Node?, Set(String) -> Nil) : Void
      @@level_mounted_hooks << block
    end

    def notify_level_mounted!(
      areas : Godot::Node,
      scope_root : Godot::Node,
      level_node : Godot::Node?,
      capabilities : Set(String)
    ) : Void
      @@level_mounted_hooks.each do |cb|
        cb.call(areas, scope_root, level_node, capabilities)
      end
    end

    def register_deferred_scatter_predicate(&block : Godot::Node -> Bool) : Void
      @@deferred_scatter_predicates << block
    end

    def deferred_scatter_entity?(node : Godot::Node) : Bool
      return false unless node.alive?
      @@deferred_scatter_predicates.any? { |cb| cb.call(node) }
    end

    def on_areas_process_tick(&block : Godot::Node, Float64 -> Nil) : Void
      @@areas_process_hooks << block
    end

    def notify_areas_process_tick!(areas : Godot::Node, delta : Float64) : Void
      return unless areas.alive?
      @@areas_process_hooks.each { |cb| cb.call(areas, delta) if areas.alive? }
    end

    def set_scene_scope_root_predicate(&block : Godot::Node -> Bool) : Void
      @@scene_scope_root_predicate = block
    end

    def scene_scope_root?(node : Godot::Node) : Bool
      return false unless node.alive?
      if cb = @@scene_scope_root_predicate
        return true if cb.call(node)
      end
      node.get_class.to_s == "MainNode"
    end

    def set_gameplay_runtime_predicate(&block : Godot::Node? -> Bool) : Void
      @@gameplay_runtime_predicate = block
    end

    def gameplay_runtime_active?(context : Godot::Node? = nil) : Bool
      if cb = @@gameplay_runtime_predicate
        return cb.call(context)
      end
      return false unless Godot::Bridge.init_done?
      return false if Godot::Engine.is_editor_hint
      return false if Helpers.scene_authoring_mode?(context)
      true
    end

    private def default_find_player(context_node : Godot::Node?) : Godot::Node3D?
      return nil unless context_node && context_node.alive?
      top : Godot::Node = context_node
      curr : Godot::Node? = context_node.get_parent
      while curr && curr.alive?
        top = curr
        curr = curr.get_parent
      end
      if direct = top.get_node_or_null("Player").try(&.godot_as?(Godot::Node3D))
        return direct if direct.alive?
      end
      (top * "**").each do |n|
        next unless n.alive?
        if n.is_in_group("player")
          if n3d = n.godot_as?(Godot::Node3D)
            return n3d if n3d.alive?
          end
        end
      end
      nil
    end
  end

  def self.register_fgd(res_path : String, priority : Int32 = 100) : Void
    Hooks.register_fgd(res_path, priority)
  end

  def self.unregister_fgd(res_path : String) : Void
    Hooks.unregister_fgd(res_path)
  end

  def self.register_entity_patch_script(res_path : String, priority : Int32 = 100) : Void
    Hooks.register_entity_patch_script(res_path, priority)
  end
end
