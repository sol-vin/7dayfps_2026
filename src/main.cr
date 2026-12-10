require "lapis"
require "diorite/diorite"
require "crshader/addon"
require "succ_cr"
require "solvin-trenchbroom/addon"

include Godot

require "./alchemy/potion_flasks"
require "./alchemy/ingredients"
require "./alchemy/recipe_graph"
require "./alchemy/world_lighting"
require "./alchemy/potion_splash_decal"
require "./alchemy/world_items"
require "./alchemy/potionomicon"
require "./potion_orb"
require "./alchemy/hand_system"
require "./alchemy/spiders"
require "./alchemy/editor/recipe_flowchart_editor"
require "./**"

# In non-release builds, load in-editor test suites so they register with Lapis::Test
{% unless flag?(:release) || flag?(:headless_spec) || flag?(:wasm) || flag?(:web) || flag?(:android) %}
  ARGV.clear
  require "../spec/editor/**"
{% end %}

# Main root scene controller for 7dayfps_2026
node MainNode < Node3D do
  signal initialized

  def _ready : Void
    if !Godot.editor_hint?
      if player = find_world_player
        Alchemy.configure_player_physics!(player)
      end
      ensure_spider_web_manager!
    end
    Godot.print("[7dayfps_2026] Starter template initialized.")
    emit(initialized)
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

  def _unhandled_input(event : Godot::InputEvent) : Void
    return if Godot.editor_hint?
    player = find_world_player
    return unless player && player.alive?

    if Godot::InputMap.has_action?("pause_menu") && event.is_action_pressed("pause_menu", false, false)
      if player.game_state == SUCC::GameState::PAUSED
        player.set_game_state(SUCC::GameState::PLAYING)
      elsif player.game_state == SUCC::GameState::PLAYING
        player.set_game_state(SUCC::GameState::PAUSED)
      end
    elsif (mb = event.as_a?(Godot::InputEventMouseButton)) && mb.is_pressed && mb.get_button_index.value == 1_i64
      if player.game_state == SUCC::GameState::PAUSED
        player.set_game_state(SUCC::GameState::PLAYING)
      end
    end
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
