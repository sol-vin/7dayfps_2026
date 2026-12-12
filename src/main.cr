require "lapis"
require "diorite/diorite"
require "crshader/addon"
require "succ_cr"
require "solvin-trenchbroom/addon"

include Godot

require "./core/input_bindings"
require "./ui/game_settings"
require "./alchemy/potion_flasks"
require "./alchemy/ingredients"
require "./alchemy/plants"
require "./alchemy/recipe_graph"
require "./dialog/dialog_system"
require "./dialog/potion_orb_voices"
require "./dialog/opening_tutorial_dialog"
require "./dialog/wizard_voices"
require "./dialog/demon_orb_voices"
require "./alchemy/potion_orb_expressions"
require "./audio/music_manager"
require "./audio/sfx_manager"
require "./alchemy/world_lighting"
require "./alchemy/potion_splash_decal"
require "./alchemy/world_items"
require "./alchemy/plant_pot"
require "./alchemy/orb_sanctuary"
require "./alchemy/potionomicon"
require "./potion_orb"
require "./alchemy/demon_orb"
require "./alchemy/hand_system"
require "./cutscene/opening_cutscene"
require "./alchemy/spiders"
require "./alchemy/potion_vfx"
require "./ui/menu_camera_rig"
require "./ui/game_menu_overlay"
require "./ui/pause_menu_controller"
require "./ui/credits_scene"
require "./ui/shader_warmup_screen"
require "./ui/main_menu_scene"
require "./alchemy/editor/recipe_flowchart_editor"
require "./**"

# In non-release builds, load in-editor test suites so they register with Lapis::Test
{% unless flag?(:release) || flag?(:headless_spec) || flag?(:wasm) || flag?(:web) || flag?(:android) %}
  ARGV.clear
  require "../spec/editor/**"
{% end %}

# Reopen `SUCC` to allow zero-glitch physics-interpolation snapping when teleporting to `PlayerSpawn`.
class SUCC
  def snap_physics_interpolation_to_current! : Void
    return if @pointer.null? || !alive?
    pos = is_inside_tree ? global_position : position
    @_phys_pos_prev = pos
    @_phys_pos_curr = pos
    @camera_rig.try(&.set_physics_offset(Godot::Vector3.zero))
  end
end

# Main root scene controller for 7dayfps_2026
node MainNode < Node3D do
  @@trenchbroom_hooks_registered : Bool = false

  def self.ensure_trenchbroom_player_hooks! : Void
    return if @@trenchbroom_hooks_registered
    @@trenchbroom_hooks_registered = true

    SolvinTrenchbroom::Hooks.set_player_predicate do |node|
      !node.pointer.null? && node.alive? && !node.godot_as?(SUCC).nil?
    end

    SolvinTrenchbroom::Hooks.set_player_finder do |context_node|
      find_succ_from_context(context_node)
    end

    SolvinTrenchbroom::Hooks.set_player_spawn_aligner do |player_3d, spawn_node|
      align_node3d_player_to_spawn!(player_3d, spawn_node)
    end
  end

  def self.find_succ_from_context(context_node : Godot::Node?) : Godot::Node3D?
    if ctx = context_node
      return nil if ctx.pointer.null? || !ctx.alive?
      # Walk up to MainNode or top scene root
      curr : Godot::Node? = ctx
      top : Godot::Node = ctx
      while curr && !curr.pointer.null? && curr.alive?
        if mn = curr.godot_as?(MainNode)
          if p = mn.find_world_player
            return p
          end
        end
        top = curr
        curr = curr.get_parent
      end
      if direct = top.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))
        return direct if direct.alive?
      end
      found = top.find_children("*", "SUCC", true, false)
      i = 0_i64
      while i < found.size
        if s = found[i].godot_as?(SUCC)
          return s if s.alive?
        end
        i += 1
      end
    end
    nil
  end

  def self.align_node3d_player_to_spawn!(player : Godot::Node3D, spawn_node : Godot::Node3D) : Bool
    return false if player.pointer.null? || !player.alive? || spawn_node.pointer.null? || !spawn_node.alive?
    max_pitch = 89.0_f32 * Math::PI.to_f32 / 180.0_f32
    pitch = 0.0_f32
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
      if succ = player.godot_as?(SUCC)
        succ.velocity = Godot::Vector3::ZERO
        succ.snap_physics_interpolation_to_current!
      elsif cb3d = player.godot_as?(Godot::CharacterBody3D)
        cb3d.set_velocity(Godot::Vector3::ZERO) if cb3d.alive?
      end
    end
    true
  end

  def self.find_default_player_spawn(root : Godot::Node?) : PlayerSpawn?
    return nil unless (r = root) && !r.pointer.null? && r.alive?
    spawns = [] of PlayerSpawn
    found = r.find_children("*", "PlayerSpawn", true, false)
    i = 0_i64
    while i < found.size
      if sp = found[i].godot_as?(PlayerSpawn)
        spawns << sp if sp.alive?
      end
      i += 1
    end
    spawns.find(&.is_default) || spawns.first?
  end

  def self.align_player_to_default_spawn!(world_root : Godot::Node?) : Bool
    ensure_trenchbroom_player_hooks!
    return false unless (root = world_root) && !root.pointer.null? && root.alive?
    spawn = find_default_player_spawn(root)
    return false unless spawn && spawn.alive?
    if player_node = find_succ_from_context(root)
      return align_node3d_player_to_spawn!(player_node, spawn)
    end
    spawn.align_player!(root)
  end
  @[Export]
  property use_pause_cameras_on_pause : Bool = false

  @[Export]
  property play_opening_cutscene_when_standalone : Bool = true

  property suppress_pause_menu : Bool = false

  @opening_cutscene_ctrl : OpeningCutsceneController? = nil

  signal initialized

  def _ready : Void
    MainNode.ensure_trenchbroom_player_hooks!
    GameSettings.bootstrap!(self)
    if !Godot.editor_hint?
      MainNode.align_player_to_default_spawn!(self)
      if player = find_world_player
        Alchemy.configure_player_physics!(player)
      end
      ensure_dialog_handler!
      ensure_music_manager!
      ensure_sfx_manager!
      ensure_spider_web_manager!
      ensure_pause_menu_controller!
      if @play_opening_cutscene_when_standalone && is_standalone_root_scene?
        start_opening_cutscene!
      end
    end
    Godot.print("[7dayfps_2026] Starter template initialized.")
    emit(initialized)
  end

  def is_standalone_root_scene? : Bool
    return false unless alive? && is_inside_tree
    tree = get_tree
    return false if tree.pointer.null? || !tree.alive?
    cs = tree.get_current_scene
    !cs.pointer.null? && cs.alive? && cs.pointer == self.pointer
  end

  def ensure_opening_cutscene_controller! : OpeningCutsceneController?
    return nil unless alive? && Godot::Bridge.init_done?
    if cached = @opening_cutscene_ctrl
      return cached if !cached.pointer.null? && cached.alive?
    end
    if existing = get_node_or_null("OpeningCutsceneController").try(&.godot_as?(OpeningCutsceneController))
      if existing.alive?
        @opening_cutscene_ctrl = existing
        return existing
      end
    end
    ctrl = OpeningCutsceneController.create
    ctrl.set_name("OpeningCutsceneController")
    add_child(ctrl)
    @opening_cutscene_ctrl = ctrl
    ctrl
  end

  def opening_cutscene_controller : OpeningCutsceneController?
    return nil unless alive?
    if cached = @opening_cutscene_ctrl
      return cached if !cached.pointer.null? && cached.alive?
    end
    get_node_or_null("OpeningCutsceneController").try(&.godot_as?(OpeningCutsceneController))
  end

  def opening_cutscene_active? : Bool
    if ctrl = opening_cutscene_controller
      return ctrl.active? if ctrl.alive?
    end
    false
  end

  def start_opening_cutscene! : Bool
    ensure_dialog_handler!
    if ctrl = ensure_opening_cutscene_controller!
      if ctrl.alive?
        if GameSettings.skip_tutorial
          return ctrl.skip_cutscene!(self)
        end
        return ctrl.start_cutscene!(self)
      end
    end
    false
  end

  def skip_opening_cutscene! : Bool
    ensure_dialog_handler!
    if ctrl = ensure_opening_cutscene_controller!
      return ctrl.skip_cutscene!(self) if ctrl.alive?
    end
    false
  end

  def stop_opening_cutscene!(restore_standing : Bool = true) : Void
    if ctrl = opening_cutscene_controller
      ctrl.abort_cutscene!(restore_standing: restore_standing) if ctrl.alive?
    end
  end

  def save_opening_tutorial_resources : Bool
    Dialog.save_opening_tutorial_resources!(overwrite: true)
  end

  def save_potion_orb_resources : Bool
    Dialog.save_potion_orb_resources!(overwrite: true)
  end

  def save_wizard_brew_resources : Bool
    Dialog.save_wizard_brew_resources!(overwrite: true)
  end

  def save_demon_orb_resources : Bool
    Dialog.save_demon_orb_resources!(overwrite: true)
  end

  def save_audio_bus_layout : Bool
    Dialog.save_audio_bus_layout!(overwrite: false)
  end

  def trigger_seller_knocks : Bool
    ensure_dialog_handler!
    !Dialog::WizardVoices.trigger_seller_knocks!.nil?
  end

  def ensure_dialog_handler! : DialogHandler?
    return nil unless alive? && Godot::Bridge.init_done?
    DialogHandler.ensure_in_tree!(self)
  end

  def ensure_music_manager! : MusicManager?
    return nil unless alive? && Godot::Bridge.init_done?
    MusicManager.ensure_in_tree!(self)
  end

  def ensure_sfx_manager! : SfxManager?
    return nil unless alive? && Godot::Bridge.init_done?
    SfxManager.ensure_in_tree!(self)
  end

  def ensure_pause_menu_controller! : PauseMenuController?
    return nil unless alive? && Godot::Bridge.init_done?
    if existing = get_node_or_null("PauseMenuController").try(&.godot_as?(PauseMenuController))
      if existing.alive?
        existing.use_pause_cameras = @use_pause_cameras_on_pause
        existing.suppressed = @suppress_pause_menu
        return existing
      end
    end
    ctrl = PauseMenuController.create
    ctrl.set_name("PauseMenuController")
    ctrl.use_pause_cameras = @use_pause_cameras_on_pause
    ctrl.suppressed = @suppress_pause_menu
    add_child(ctrl)
    ctrl
  end

  def pause_menu_controller : PauseMenuController?
    return nil unless alive?
    get_node_or_null("PauseMenuController").try(&.godot_as?(PauseMenuController))
  end

  def pause_game! : Bool
    if ctrl = ensure_pause_menu_controller!
      return ctrl.pause_game! if ctrl.alive?
    end
    false
  end

  def resume_game! : Bool
    if ctrl = pause_menu_controller
      return ctrl.resume_game! if ctrl.alive?
    end
    false
  end

  def toggle_pause! : Bool
    if ctrl = ensure_pause_menu_controller!
      return ctrl.toggle_pause! if ctrl.alive?
    end
    false
  end

  def is_game_paused? : Bool
    if ctrl = pause_menu_controller
      return ctrl.is_paused if ctrl.alive?
    end
    false
  end

  def ensure_spider_web_manager! : SpiderWebManager?
    return nil unless alive? && Godot::Bridge.init_done?
    if existing = SpiderWebManager.find_in_scene(self)
      return existing
    end
    mgr = Godot.create(SpiderWebManager)
    mgr.set_name("SpiderWebManager")
    add_child(mgr)
    mgr
  end

  def _process(delta : Float64) : Void
    if Areas.instance_or_find(self).nil?
      Expressions.tick_timers!(delta)
    end
    if !Godot.editor_hint?
      if ctrl = @opening_cutscene_ctrl
        if !ctrl.pointer.null? && ctrl.alive? && ctrl.active?
          ctrl.tick_from_host!(delta.to_f32)
        end
      end
    end
  end

  def find_world_player : SUCC?
    return nil unless alive?
    if direct = get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))
      return direct if direct.alive?
    end
    (self * "**").each do |n|
      if s = n.godot_as?(SUCC)
        return s if s.alive?
      end
    end
    nil
  end

  # Executes all registered Lapis::Test::Registry in-editor test suites and returns failure count
  def run_all_editor_tests : Int32
    {% if flag?(:testing) || flag?(:editor) || (!flag?(:release) && !flag?(:no_testing)) %}
      results = Lapis::Test::Registry.run_all(self)
      failed = 0
      results.each do |r|
        if r.passed
          Godot.print("  [PASS] [#{r.category}] #{r.name}")
        else
          Godot.printerr("  [FAIL] [#{r.category}] #{r.name}: #{r.message}")
          failed += 1
        end
      end
      Godot.print("[MainNode] Executed #{results.size} in-editor tests (#{results.size - failed} passed, #{failed} failed)")
      set_meta("test_failed_count", failed.to_i64)
      failed
    {% else %}
      set_meta("test_failed_count", 0_i64)
      0
    {% end %}
  end

  # Executes registered Lapis::Test::Registry in-editor tests for a single category
  def run_editor_test_category(category : String) : Int32
    {% if flag?(:testing) || flag?(:editor) || (!flag?(:release) && !flag?(:no_testing)) %}
      results = Lapis::Test::Registry.run_category(category, self)
      failed = 0
      results.each do |r|
        if r.passed
          Godot.print("  [PASS] [#{r.category}] #{r.name}")
        else
          Godot.printerr("  [FAIL] [#{r.category}] #{r.name}: #{r.message}")
          failed += 1
        end
      end
      Godot.print("[MainNode] Executed #{results.size} in-editor tests in '#{category}' (#{results.size - failed} passed, #{failed} failed)")
      set_meta("test_failed_count", failed.to_i64)
      failed
    {% else %}
      set_meta("test_failed_count", 0_i64)
      0
    {% end %}
  end
end
