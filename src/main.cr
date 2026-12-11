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
require "./audio/music_manager"
require "./alchemy/world_lighting"
require "./alchemy/potion_splash_decal"
require "./alchemy/world_items"
require "./alchemy/plant_pot"
require "./alchemy/orb_sanctuary"
require "./alchemy/potionomicon"
require "./potion_orb"
require "./alchemy/hand_system"
require "./alchemy/spiders"
require "./ui/menu_camera_rig"
require "./ui/game_menu_overlay"
require "./ui/pause_menu_controller"
require "./ui/credits_scene"
require "./ui/main_menu_scene"
require "./alchemy/editor/recipe_flowchart_editor"
require "./**"

# In non-release builds, load in-editor test suites so they register with Lapis::Test
{% unless flag?(:release) || flag?(:headless_spec) || flag?(:wasm) || flag?(:web) || flag?(:android) %}
  ARGV.clear
  require "../spec/editor/**"
{% end %}

# Main root scene controller for 7dayfps_2026
node MainNode < Node3D do
  @[Export]
  property use_pause_cameras_on_pause : Bool = false

  property suppress_pause_menu : Bool = false

  signal initialized

  def _ready : Void
    GameSettings.bootstrap!(self)
    if !Godot.editor_hint?
      if player = find_world_player
        Alchemy.configure_player_physics!(player)
      end
      ensure_dialog_handler!
      ensure_music_manager!
      ensure_spider_web_manager!
      ensure_pause_menu_controller!
    end
    Godot.print("[7dayfps_2026] Starter template initialized.")
    emit(initialized)
  end

  def ensure_dialog_handler! : DialogHandler?
    return nil unless alive? && Godot::Bridge.init_done?
    DialogHandler.ensure_in_tree!(self)
  end

  def ensure_music_manager! : MusicManager?
    return nil unless alive? && Godot::Bridge.init_done?
    MusicManager.ensure_in_tree!(self)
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
