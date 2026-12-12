require "../core/input_bindings"
require "./game_settings"
require "./menu_camera_rig"
require "./game_menu_overlay"
require "./pause_menu_controller"
require "./credits_scene"
require "./shader_warmup_screen"

# Root entry scene (`res://scenes/main_menu.tscn`) for 7dayfps_2026.
#
# Instantiates the live 3D world (`res://scenes/main.tscn`) in the background,
# glides `MenuCameraRig` smoothly across the alchemy room, displays `GameMenuOverlay`
# (`Start Game` / `Options` / `Credits` / `Exit Game` + right-fading `Options`),
# plays `res://scenes/credits.tscn` when `Credits` is selected, and hands off
# seamlessly into `SUCC::GameState::PLAYING` when `Start Game` is clicked.
node MainMenuScene < Node3D do
  @[Export]
  property world_scene_path : String = "res://scenes/main.tscn"

  @[Export]
  property credits_scene_path : String = "res://scenes/credits.tscn"

  @[Export]
  property menu_title : String = "7DFPS 2026"

  @[Export]
  property auto_instantiate_world : Bool = true

  @[Export(range: 1.0_f32..120.0_f32, step: 0.5_f32)]
  property camera_leg_duration_sec : Float32 = 14.0_f32

  @[Export]
  property auto_quit_on_exit : Bool = true

  @[Export]
  property play_opening_cutscene_on_start : Bool = true

  @[Export]
  property enable_shader_warmup_on_boot : Bool = true

  signal game_started
  signal entered_main_menu
  signal credits_opened
  signal credits_closed
  signal exit_requested

  getter in_main_menu : Bool = true
  getter? credits_open : Bool = false

  @world_instance : Godot::Node? = nil
  @camera_rig : MenuCameraRig? = nil
  @overlay : GameMenuOverlay? = nil
  @credits_layer : Godot::CanvasLayer? = nil
  @active_credits : CreditsScene? = nil
  @warmup_screen : ShaderWarmupScreen? = nil

  def warmup_screen : ShaderWarmupScreen?
    @warmup_screen
  end

  def shader_warmup_active? : Bool
    if ws = @warmup_screen
      return (ws.warmup_running? || ws.fading_out?) if ws.pointer.null? || ws.alive?
    end
    false
  end

  def world_instance : Godot::Node?
    if @world_instance.nil? && @auto_instantiate_world && alive? && !Godot.editor_hint?
      ensure_world_instantiated!
    end
    @world_instance
  end

  def world_instance=(node : Godot::Node?) : Godot::Node?
    @world_instance = node
  end

  def camera_rig : MenuCameraRig?
    ensure_camera_rig! if alive?
    @camera_rig
  end

  def overlay : GameMenuOverlay?
    ensure_overlay! if alive?
    @overlay
  end

  def active_credits : CreditsScene?
    @active_credits
  end

  def _ready : Void
    MainNode.ensure_trenchbroom_player_hooks! if Godot::Bridge.init_done?
    GameSettings.bootstrap!(self)
    return if Godot.editor_hint?

    MusicManager.ensure_in_tree!(self)
    ensure_overlay!

    should_warmup = @enable_shader_warmup_on_boot &&
                    !ShaderWarmupScreen.warmed_up? &&
                    is_current_root_scene?

    if should_warmup
      # Defer heavy `WorldScene` instantiation to Stage 1 of `ShaderWarmupScreen` so Frame 1
      # immediately draws the loading screen UI on Web/HTML5 without a blank-canvas freeze!
      @in_main_menu = true
      if ov = @overlay
        if ov.alive?
          ov.set_header_title!(@menu_title)
          ov.configure_mode!(GameMenuMode::MAIN_MENU)
          ov.open_menu!(reset_options: true)
        end
      end
      begin_shader_warmup!(force: true)
    else
      ensure_world_instantiated! if @auto_instantiate_world
      ensure_camera_rig!
      enter_main_menu!
      call_deferred("enforce_menu_mode_deferred")
    end
  end

  def is_current_root_scene? : Bool
    return false unless alive? && is_inside_tree
    tree = get_tree
    return false if tree.pointer.null? || !tree.alive?
    cs = tree.get_current_scene
    !cs.pointer.null? && cs.alive? && cs.pointer == self.pointer
  end

  def ensure_world_ready_for_warmup! : Godot::Node?
    return nil unless alive?
    w = @auto_instantiate_world ? ensure_world_instantiated! : @world_instance
    ensure_camera_rig!
    apply_main_menu_world_state! if @in_main_menu && !@credits_open
    w
  end

  # Mounts and starts `ShaderWarmupScreen` over the Main Menu (`force: true` re-runs even if already warmed).
  def begin_shader_warmup!(force : Bool = false) : ShaderWarmupScreen?
    return nil unless alive?
    if !force && ShaderWarmupScreen.warmed_up?
      return @warmup_screen
    end

    ws = @warmup_screen
    if ws.nil? || (!ws.not_nil!.pointer.null? && !ws.not_nil!.alive?)
      ws = get_node_or_null("ShaderWarmupScreen").try(&.godot_as?(ShaderWarmupScreen))
    end
    if ws.nil? || (!ws.not_nil!.pointer.null? && !ws.not_nil!.alive?)
      created = ShaderWarmupScreen.create
      created.set_name("ShaderWarmupScreen")
      add_child(created)
      ws = created
    end

    screen = ws.not_nil!
    screen.bind_world_preparer { ensure_world_ready_for_warmup! }
    screen.start_warmup!
    @warmup_screen = screen
    set_process(true) if !@pointer.null? && alive?
    screen
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    if ws = @warmup_screen
      if !ws.pointer.null? && ws.alive? && (ws.warmup_running? || ws.fading_out?)
        ws.tick_from_host!(delta.to_f32)
      end
    end
  end

  def enforce_menu_mode_deferred : Void
    return unless alive? && @in_main_menu && !@credits_open
    apply_main_menu_world_state!
  end

  def _unhandled_input(event : Godot::InputEvent) : Void
    return if Godot.editor_hint?
    return if shader_warmup_active?
    return unless @in_main_menu && !@credits_open
    return unless InputBindings.pin_event!(event)

    if ov = @overlay
      return if ov.alive? && ov.is_listening_for_rebind?
    end

    if InputBindings.is_joypad_button_press?(event, Godot::JoyButton::Start)
      mark_input_handled!
      if ov = @overlay
        if ov.alive?
          return if ov.dismiss_open_dropdown_popup!
          if ov.options_open?
            ov.set_options_open(false, immediate: false)
            ov.focus_options_button!
            return
          end
        end
      end
      start_game!
      return
    end

    if is_escape_or_cancel?(event) || InputBindings.is_joypad_button_press?(event, Godot::JoyButton::B)
      if ov = @overlay
        if ov.alive?
          if ov.dismiss_open_dropdown_popup!
            mark_input_handled!
            return
          end
          if ov.options_open?
            ov.set_options_open(false, immediate: false)
            ov.focus_options_button!
            mark_input_handled!
          end
        end
      end
    end
  end

  def enter_main_menu! : Bool
    return false unless alive?

    close_credits!(restore_menu_focus: false) if @credits_open
    @in_main_menu = true

    if mn = active_world_root.godot_as?(MainNode)
      mn.stop_opening_cutscene!(restore_standing: true) if mn.alive?
    end
    DialogHandler.instance.try(&.stop_all!)

    if is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.set_pause(false)
      end
    end

    apply_main_menu_world_state!

    if ov = ensure_overlay!
      if ov.alive?
        ov.set_header_title!(@menu_title)
        ov.configure_mode!(GameMenuMode::MAIN_MENU)
        ov.open_menu!(reset_options: true)
      end
    end

    emit(entered_main_menu)
    true
  end

  def reload_from_start!(force_reinstantiate : Bool = false) : Bool
    return false unless alive?

    if is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.set_pause(false)
      end
    end

    close_credits!(restore_menu_focus: false) if @credits_open
    if mn = active_world_root.godot_as?(MainNode)
      mn.stop_opening_cutscene!(restore_standing: false) if mn.alive?
    end
    DialogHandler.instance.try(&.stop_all!)
    InputBindings.reset_trigger_latches!
    GameSettings.clear_cached_player!
    Alchemy::DiscoveryJournal.active.reset!

    clean_path = @world_scene_path.strip
    can_reinstantiate = (@auto_instantiate_world || force_reinstantiate) &&
                        !clean_path.empty? &&
                        Godot::ResourceLoader.exists(clean_path, "")

    if can_reinstantiate
      if old_w = (@world_instance || get_node_or_null("WorldScene"))
        if !old_w.pointer.null? && old_w.alive?
          if par = old_w.get_parent
            par.remove_child(old_w) if par.alive?
          end
          old_w.queue_free
        end
      end
      if old_rig = @camera_rig
        if !old_rig.pointer.null? && old_rig.alive?
          if rpar = old_rig.get_parent
            rpar.remove_child(old_rig) if rpar.alive?
          end
          old_rig.queue_free
        end
      end
      @world_instance = nil
      @camera_rig = nil
      ensure_world_instantiated!
      ensure_camera_rig!
    end

    enter_main_menu!
  end

  # Opens `res://scenes/credits.tscn` in a dedicated top-level `CanvasLayer` over the 3D background.
  def open_credits! : CreditsScene?
    @warmup_screen.try { |ws| ws.complete_immediately! if ws.alive? && (ws.warmup_running? || ws.fading_out?) }
    return @active_credits if @credits_open && @active_credits
    return nil unless alive?

    if ov = @overlay
      ov.close_menu! if ov.alive?
    end

    layer = ensure_credits_layer!
    return nil unless layer && layer.alive?

    credits_inst : CreditsScene? = nil
    clean_path = @credits_scene_path.strip
    if !clean_path.empty? && Godot::ResourceLoader.exists(clean_path, "")
      if packed = Godot::ResourceLoader.load(clean_path, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::PackedScene))
        if raw = packed.instantiate
          credits_inst = raw.godot_as?(CreditsScene)
          raw.queue_free if credits_inst.nil? && !raw.pointer.null? && raw.alive?
        end
      end
    end
    credits_inst ||= CreditsScene.create

    cs = credits_inst.not_nil!
    cs.standalone_scene_change = false
    layer.set_visible(true)
    layer.add_child(cs)
    cs.reset_scroll!
    cs.credits_closed.connect do
      close_credits!(restore_menu_focus: true)
    end

    @active_credits = cs
    @credits_open = true
    Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeVisible
    emit(credits_opened)
    cs
  end

  def close_credits!(restore_menu_focus : Bool = true) : Void
    was_open = @credits_open
    @credits_open = false

    if cs = @active_credits
      @active_credits = nil
      if !cs.pointer.null? && cs.alive?
        if par = cs.get_parent
          par.remove_child(cs) if par.alive?
        end
        cs.queue_free
      end
    end

    if layer = @credits_layer
      layer.set_visible(false) if layer.alive?
    end

    if @in_main_menu && restore_menu_focus
      if ov = ensure_overlay!
        if ov.alive?
          ov.configure_mode!(GameMenuMode::MAIN_MENU)
          ov.open_menu!(reset_options: true)
          ov.focus_credits_button!
        end
      end
    end

    emit(credits_closed) if was_open
  end

  def start_game! : Bool
    return false unless alive?
    @warmup_screen.try { |ws| ws.complete_immediately! if ws.alive? && (ws.warmup_running? || ws.fading_out?) }
    ensure_world_instantiated! if @world_instance.nil? && @auto_instantiate_world

    close_credits!(restore_menu_focus: false) if @credits_open
    @in_main_menu = false

    if ov = @overlay
      ov.close_menu! if ov.alive?
    end

    if is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.set_pause(false)
      end
    end

    world = active_world_root
    player = find_player(world)
    player_cam = find_player_camera(player)

    if rig = @camera_rig
      rig.set_rig_active(false, restore_camera: player_cam) if rig.alive?
    end
    if pc = player_cam
      if pc.alive? && pc.is_inside_tree
        pc.make_current
      elsif pc.alive?
        pc.set_current(true)
      end
    end

    if !MainNode.align_player_to_default_spawn!(world)
      if spawn = find_default_player_spawn(world)
        spawn.align_player!(world) if spawn.alive?
      end
    end

    if p = player
      if p.alive?
        p.stand if p.is_sitting
        p.set_visible(true)
        p.loading_blocked = false
        p.mouse_look_suppressed = false
        p.movement_suppressed = false
        p.velocity = Vector3::ZERO
        GameSettings.apply_to_player!(p)
        p.set_game_state(SUCC::GameState::PLAYING)
        if hands = find_player_hands(p)
          hands.set_visible(true) if hands.alive?
        end
      end
    end

    {% if flag?(:android) %}
      Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeVisible
    {% else %}
      Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeCaptured
    {% end %}

    set_pause_controller_suppressed!(world, false)
    GameSettings.apply_audio!(self)

    if @play_opening_cutscene_on_start
      if mn = world.godot_as?(MainNode)
        mn.start_opening_cutscene! if mn.alive?
      end
    end

    emit(game_started)
    true
  end

  def exit_game! : Void
    emit(exit_requested)
    if @auto_quit_on_exit && is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.quit(0_i64)
      end
    end
  end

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
      Godot.print("[MainMenuScene] Executed #{results.size} in-editor tests (#{results.size - failed} passed, #{failed} failed)")
      set_meta("test_failed_count", failed.to_i64)
      failed
    {% else %}
      set_meta("test_failed_count", 0_i64)
      0
    {% end %}
  end

  private def apply_main_menu_world_state! : Void
    world = active_world_root
    set_pause_controller_suppressed!(world, true)

    player = find_player(world)
    player_cam = find_player_camera(player)

    if !MainNode.align_player_to_default_spawn!(world)
      if spawn = find_default_player_spawn(world)
        spawn.align_player!(world) if spawn.alive?
      end
    end

    if p = player
      if p.alive?
        p.stand if p.is_sitting
        p.loading_blocked = true
        p.mouse_look_suppressed = false
        p.movement_suppressed = false
        p.velocity = Vector3::ZERO
        p.set_visible(false)
        p.set_game_state(SUCC::GameState::MENU)
        if hands = find_player_hands(p)
          hands.set_visible(false) if hands.alive?
        end
      end
    end

    if pc = player_cam
      pc.set_current(false) if pc.alive?
    end

    if rig = ensure_camera_rig!
      if rig.alive?
        rig.leg_duration_sec = @camera_leg_duration_sec
        rig.resolve_waypoints!(world)
        rig.set_rig_active(true)
      end
    end

    Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeVisible
  end

  private def ensure_world_instantiated! : Godot::Node?
    return nil unless alive?
    if existing = @world_instance
      return existing if !existing.pointer.null? && existing.alive?
    end

    if child = get_node_or_null("WorldScene")
      if !child.pointer.null? && child.alive?
        @world_instance = child
        return child
      end
    end

    clean_path = @world_scene_path.strip
    return nil if clean_path.empty? || !Godot::ResourceLoader.exists(clean_path, "")

    packed = Godot::ResourceLoader.load(clean_path, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::PackedScene))
    return nil unless ps = packed
    inst = ps.instantiate
    return nil if inst.pointer.null?

    inst.set_name("WorldScene")
    if mn = inst.godot_as?(MainNode)
      mn.suppress_pause_menu = true
    end
    add_child(inst)
    @world_instance = inst
    inst
  end

  private def ensure_camera_rig! : MenuCameraRig?
    return nil unless alive?
    if existing = @camera_rig
      return existing if !existing.pointer.null? && existing.alive?
    end

    parent_node : Godot::Node = self
    if w = @world_instance
      if !w.pointer.null? && w.alive? && w.godot_as?(Godot::Node3D)
        parent_node = w
      end
    end

    rig = parent_node.get_node_or_null("MainMenuCameraRig").try(&.godot_as?(MenuCameraRig))
    if !rig || rig.not_nil!.pointer.null? || !rig.not_nil!.alive?
      created = MenuCameraRig.create
      created.set_name("MainMenuCameraRig")
      created.leg_duration_sec = @camera_leg_duration_sec
      created.active = true
      parent_node.add_child(created)
      created.resolve_waypoints!(active_world_root)
      rig = created
    end
    @camera_rig = rig
    rig
  end

  private def ensure_overlay! : GameMenuOverlay?
    return nil unless alive?
    if existing = @overlay
      return existing if !existing.pointer.null? && existing.alive?
    end

    ov = get_node_or_null("MainMenuOverlay").try(&.godot_as?(GameMenuOverlay))
    if !ov || ov.not_nil!.pointer.null? || !ov.not_nil!.alive?
      created = GameMenuOverlay.create
      created.set_name("MainMenuOverlay")
      created.header_title = @menu_title
      created.menu_mode_raw = GameMenuMode::MAIN_MENU.value
      add_child(created)
      created.configure_mode!(GameMenuMode::MAIN_MENU)
      created.start_game_requested.connect { start_game! }
      created.credits_requested.connect { open_credits! }
      created.exit_game_requested.connect { exit_game! }
      ov = created
    end
    @overlay = ov
    ov
  end

  private def ensure_credits_layer! : Godot::CanvasLayer?
    return nil unless alive?
    if existing = @credits_layer
      return existing if !existing.pointer.null? && existing.alive?
    end
    cl = get_node_or_null("CreditsLayer").try(&.godot_as?(Godot::CanvasLayer))
    if !cl || cl.not_nil!.pointer.null? || !cl.not_nil!.alive?
      created = Godot.create(Godot::CanvasLayer)
      created.set_name("CreditsLayer")
      created.set_layer(25_i64)
      created.set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
      add_child(created)
      cl = created
    end
    @credits_layer = cl
    cl
  end

  private def active_world_root : Godot::Node
    if w = @world_instance
      return w if !w.pointer.null? && w.alive?
    end
    self
  end

  private def set_pause_controller_suppressed!(world : Godot::Node, flag : Bool) : Void
    return unless world.alive?
    if mn = world.godot_as?(MainNode)
      mn.suppress_pause_menu = flag
      if pmc = mn.pause_menu_controller
        if pmc.alive?
          pmc.suppressed = flag
        end
      end
      return
    end

    if pmc = world.get_node_or_null("PauseMenuController").try(&.godot_as?(PauseMenuController))
      pmc.suppressed = flag if pmc.alive?
    end
  end

  private def find_default_player_spawn(root : Godot::Node) : PlayerSpawn?
    return nil unless root.alive?
    spawns = [] of PlayerSpawn
    found = root.find_children("*", "PlayerSpawn", true, false)
    i = 0_i64
    n = found.size
    while i < n
      if sp = found[i].godot_as?(PlayerSpawn)
        spawns << sp if sp.alive?
      end
      i += 1
    end
    spawns.find(&.is_default) || spawns.first?
  end

  private def find_player(root : Godot::Node) : SUCC?
    return nil unless root.alive?
    if direct = root.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))
      return direct if direct.alive?
    end
    search_succ_recursive(root)
  end

  private def search_succ_recursive(node : Godot::Node) : SUCC?
    return nil if node.pointer.null? || !node.alive?
    if s = node.godot_as?(SUCC)
      return s
    end
    node.children.each do |ch|
      if found = search_succ_recursive(ch)
        return found
      end
    end
    nil
  end

  private def find_player_hands(player : SUCC?) : PlayerHands?
    return nil unless p = player
    return nil unless p.alive?
    p.get_node_or_null("PlayerHands").try(&.godot_as?(PlayerHands))
  end

  private def find_player_camera(player : SUCC?) : Godot::Camera3D?
    return nil unless p = player
    return nil unless p.alive?
    if rig = p.get_node_or_null("CameraRig").try(&.godot_as?(SUCCCamera))
      if rig.alive?
        if c = rig.camera
          return c if !c.pointer.null? && c.alive?
        end
        if c2 = rig.get_node_or_null("Camera3D").try(&.godot_as?(Godot::Camera3D))
          return c2 if c2.alive?
        end
      end
    end
    nil
  end

  private def is_escape_or_cancel?(event : Godot::InputEvent) : Bool
    if Godot::InputMap.has_action?("ui_cancel") && event.is_action_pressed("ui_cancel", false, false)
      return true
    end
    if ke = event.as_a?(Godot::InputEventKey)
      if ke.is_pressed && !ke.is_echo
        kc = ke.get_keycode
        pkc = ke.get_physical_keycode
        return true if kc == Godot::Key::Escape || pkc == Godot::Key::Escape
      end
    end
    false
  end

  private def mark_input_handled! : Void
    return unless alive? && is_inside_tree
    vp = get_viewport
    if !vp.pointer.null? && vp.alive?
      vp.set_input_as_handled
    end
  rescue
  end
end
