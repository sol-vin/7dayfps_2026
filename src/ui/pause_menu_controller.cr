require "../core/input_bindings"
require "./game_settings"
require "./game_menu_overlay"
require "./menu_camera_rig"

# Runtime Pause Menu controller (`Escape` / `pause_menu` / `ui_cancel`) mounted under `MainNode`.
#
# Runs on `ProcessModeAlways` so input handling and the right-fading `Options` panel
# remain responsive while `SceneTree.paused == true` freezes gameplay nodes.
node PauseMenuController < Node do
  @[Export]
  property use_pause_cameras : Bool = false

  @[Export]
  property main_menu_scene_path : String = "res://scenes/main_menu.tscn"

  @[Export]
  property auto_quit_on_exit : Bool = true

  property suppressed : Bool = false

  signal paused_state_changed(paused : Bool)
  signal return_to_main_menu_triggered
  signal exit_requested

  getter is_paused : Bool = false

  @overlay : GameMenuOverlay? = nil
  @pause_camera_rig : MenuCameraRig? = nil
  @was_hands_visible : Bool = true

  def overlay : GameMenuOverlay?
    ensure_overlay! if alive?
    @overlay
  end

  def pause_camera_rig : MenuCameraRig?
    @pause_camera_rig
  end

  def _ready : Void
    set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
    return if Godot.editor_hint?
    ensure_overlay!
  end

  def _exit_tree : Void
    if @is_paused && is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.set_pause(false)
      end
    end
    @is_paused = false
  end

  def _unhandled_input(event : Godot::InputEvent) : Void
    return if Godot.editor_hint?
    return if @suppressed
    return unless InputBindings.pin_event!(event)

    if @is_paused
      if ov_rebind = @overlay
        return if ov_rebind.alive? && ov_rebind.is_listening_for_rebind?
      end
    end

    if @is_paused && InputBindings.is_joypad_button_press?(event, Godot::JoyButton::B)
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
      resume_game!
      return
    end

    return unless is_escape_or_cancel?(event)

    mark_input_handled!

    if @is_paused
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
      resume_game!
    else
      pause_game!
    end
  end

  def toggle_pause! : Bool
    @is_paused ? resume_game! : pause_game!
  end

  def pause_game! : Bool
    return false unless alive?
    return false if @suppressed || @is_paused

    host = resolve_host_root
    player = find_player(host)

    if hands = find_player_hands(player)
      if hands.alive?
        @was_hands_visible = hands.is_visible
        hands.set_visible(false)
      end
    end

    if @use_pause_cameras
      if rig = ensure_pause_camera_rig!(host)
        rig.resolve_waypoints!(host)
        rig.set_rig_active(true)
      end
    end

    @is_paused = true

    if p = player
      p.set_game_state(SUCC::GameState::PAUSED) if p.alive?
    end
    Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeVisible

    if is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.set_pause(true)
      end
    end

    if ov = ensure_overlay!
      if ov.alive?
        ov.configure_mode!(GameMenuMode::PAUSE_MENU)
        ov.open_menu!(reset_options: true)
      end
    end

    emit(paused_state_changed, true)
    true
  end

  def resume_game! : Bool
    return false unless alive? && @is_paused

    @is_paused = false

    if ov = @overlay
      ov.close_menu! if ov.alive?
    end

    if is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.set_pause(false)
      end
    end

    host = resolve_host_root
    player = find_player(host)
    player_cam = find_player_camera(player)

    if rig = @pause_camera_rig
      rig.set_rig_active(false, restore_camera: player_cam) if rig.alive?
    elsif pc = player_cam
      if pc.alive? && pc.is_inside_tree
        pc.make_current
      end
    end

    if hands = find_player_hands(player)
      hands.set_visible(@was_hands_visible) if hands.alive?
    end

    GameSettings.apply_to_player!(player)
    if p = player
      p.set_game_state(SUCC::GameState::PLAYING) if p.alive?
    end
    {% if flag?(:android) %}
      Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeVisible
    {% else %}
      Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeCaptured
    {% end %}

    emit(paused_state_changed, false)
    true
  end

  def return_to_main_menu!(change_scene : Bool = true) : Void
    was_paused = @is_paused
    @is_paused = false

    if ov = @overlay
      ov.close_menu! if ov.alive?
    end

    if is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.set_pause(false)
      end
    end

    host = resolve_host_root
    if mn = host.try(&.godot_as?(MainNode))
      mn.stop_opening_cutscene!(restore_standing: false) if mn.alive?
    end
    DialogHandler.instance.try(&.stop_all!)

    if rig = @pause_camera_rig
      rig.set_rig_active(false) if rig.alive?
    end

    InputBindings.reset_trigger_latches!
    GameSettings.clear_cached_player!

    emit(paused_state_changed, false) if was_paused
    emit(return_to_main_menu_triggered)

    return unless change_scene

    if mms = find_ancestor_main_menu_scene(host)
      if mms.alive?
        if is_inside_tree && !Godot.editor_hint? && !@main_menu_scene_path.strip.empty?
          tree = get_tree
          if !tree.pointer.null? && tree.alive?
            cs = tree.get_current_scene
            if !cs.pointer.null? && cs.alive? && cs.pointer == mms.pointer
              Alchemy::DiscoveryJournal.active.reset!
              tree.change_scene_to_file(@main_menu_scene_path.strip)
              return
            end
          end
        end
        mms.reload_from_start!
        return
      end
    end

    Alchemy::DiscoveryJournal.active.reset!
    if is_inside_tree && !@main_menu_scene_path.strip.empty?
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.change_scene_to_file(@main_menu_scene_path.strip)
      end
    end
  end

  def exit_game! : Void
    if is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.set_pause(false)
      end
    end
    emit(exit_requested)
    if @auto_quit_on_exit && is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        tree.quit(0_i64)
      end
    end
  end

  private def ensure_overlay! : GameMenuOverlay?
    return nil unless alive?
    if existing = @overlay
      return existing if !existing.pointer.null? && existing.alive?
    end
    ov = get_node_or_null("PauseMenuOverlay").try(&.godot_as?(GameMenuOverlay))
    if !ov || ov.not_nil!.pointer.null? || !ov.not_nil!.alive?
      created = GameMenuOverlay.create
      created.set_name("PauseMenuOverlay")
      created.menu_mode_raw = GameMenuMode::PAUSE_MENU.value
      add_child(created)
      created.configure_mode!(GameMenuMode::PAUSE_MENU)
      created.close_menu!
      created.resume_game_requested.connect { resume_game! }
      created.return_to_main_menu_requested.connect { return_to_main_menu!(true) }
      created.exit_game_requested.connect { exit_game! }
      ov = created
    end
    @overlay = ov
    ov
  end

  private def ensure_pause_camera_rig!(host : Godot::Node?) : MenuCameraRig?
    if existing = @pause_camera_rig
      return existing if !existing.pointer.null? && existing.alive?
    end
    target_parent = host && host.alive? ? host : self
    rig = target_parent.get_node_or_null("PauseCameraRig").try(&.godot_as?(MenuCameraRig))
    if !rig || rig.not_nil!.pointer.null? || !rig.not_nil!.alive?
      created = MenuCameraRig.create
      created.set_name("PauseCameraRig")
      created.active = false
      target_parent.add_child(created)
      rig = created
    end
    @pause_camera_rig = rig
    rig
  end

  private def is_escape_or_cancel?(event : Godot::InputEvent) : Bool
    if Godot::InputMap.has_action?("pause_menu") && event.is_action_pressed("pause_menu", false, false)
      return true
    end
    if InputBindings.is_joypad_button_press?(event, Godot::JoyButton::Start)
      return true
    end
    if Godot::InputMap.has_action?("ui_cancel") && event.is_action_pressed("ui_cancel", false, false)
      return true
    end
    if ke = event.as_a?(Godot::InputEventKey)
      if ke.is_pressed && !ke.is_echo
        kc = ke.get_keycode
        pkc = ke.get_physical_keycode
        return true if kc == Godot::Key::Escape || pkc == Godot::Key::Escape || kc == Godot::Key::Back || pkc == Godot::Key::Back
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

  private def resolve_host_root : Godot::Node?
    return nil unless alive?
    p = get_parent
    return p if p && !p.pointer.null? && p.alive?
    nil
  end

  private def find_ancestor_main_menu_scene(start_node : Godot::Node?) : MainMenuScene?
    curr = start_node || (alive? ? get_parent : nil)
    while curr && !curr.pointer.null? && curr.alive?
      if mms = curr.godot_as?(MainMenuScene)
        return mms
      end
      curr = curr.get_parent
    end
    nil
  end

  private def find_player(host : Godot::Node?) : SUCC?
    return nil unless h = host
    return nil unless h.alive?
    if direct = h.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))
      return direct if direct.alive?
    end
    search_succ_recursive(h)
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
end
