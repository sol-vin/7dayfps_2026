require "./game_settings"

enum GameMenuMode : Int64
  MAIN_MENU  = 0
  PAUSE_MENU = 1
end

enum OptionsTab : Int64
  GENERAL  = 0
  CONTROLS = 1
end

# Shared minimalist white-ground / black-text single-screen UI overlay (`CanvasLayer`)
# used by both the Main Menu (`MAIN_MENU`) and the in-game Pause Menu (`PAUSE_MENU`).
#
# Layout:
# - Top-left header card: game title (`DEFAULT_TITLE_TEXT`)
# - Left column:
#   - `MAIN_MENU`: `Start Game`, `Options`, `Credits`, `Exit Game`
#   - `PAUSE_MENU`: `Resume Game`, `Options`, `Main Menu`, `Exit Game`
# - Right column:
#   - Single-screen `Options` panel (`GENERAL` & `CONTROLS` tabs) smoothly fading in/out.
node GameMenuOverlay < CanvasLayer do
  DEFAULT_TITLE_TEXT = "7DFPS 2026"

  UI_WHITE          = Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
  UI_HOVER_WHITE    = Color.new(0.93_f32, 0.93_f32, 0.93_f32, 1.0_f32)
  UI_ACTIVE_WHITE   = Color.new(0.87_f32, 0.87_f32, 0.87_f32, 1.0_f32)
  UI_DISABLED_WHITE = Color.new(0.95_f32, 0.95_f32, 0.95_f32, 1.0_f32)
  UI_BLACK          = Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32)
  UI_MUTED_BLACK    = Color.new(0.45_f32, 0.45_f32, 0.45_f32, 1.0_f32)

  SAVE_DEBOUNCE_SEC = 0.40_f32

  @[Export]
  property menu_mode_raw : Int64 = GameMenuMode::MAIN_MENU.value

  @[Export]
  property header_title : String = DEFAULT_TITLE_TEXT

  @[Export(range: 0.05_f32..1.5_f32, step: 0.01_f32)]
  property options_fade_duration_sec : Float32 = 0.22_f32

  @[Export(range: 0.02_f32..0.50_f32, step: 0.01_f32)]
  property slider_apply_interval_sec : Float32 = 0.08_f32

  signal start_game_requested
  signal resume_game_requested
  signal credits_requested
  signal return_to_main_menu_requested
  signal exit_game_requested
  signal options_visibility_changed(open : Bool)
  signal skip_active_tutorial_requested

  getter menu_open : Bool = true
  getter options_open : Bool = false
  getter options_alpha : Float32 = 0.0_f32

  @built : Bool = false
  @syncing_controls : Bool = false

  @pending_audio_apply : Bool = false
  @pending_player_apply : Bool = false
  @pending_save : Bool = false
  @audio_apply_cooldown : Float32 = 0.0_f32
  @player_apply_cooldown : Float32 = 0.0_f32
  @save_debounce_timer : Float32 = 0.0_f32

  @backdrop : Godot::ColorRect? = nil
  @root_margin : Godot::MarginContainer? = nil
  @title_label : Godot::Label? = nil
  @subtitle_label : Godot::Label? = nil

  @start_btn : Godot::Button? = nil
  @resume_btn : Godot::Button? = nil
  @options_btn : Godot::Button? = nil
  @credits_btn : Godot::Button? = nil
  @main_menu_btn : Godot::Button? = nil
  @exit_btn : Godot::Button? = nil

  @options_slot : Godot::Control? = nil
  @options_card : Godot::PanelContainer? = nil

  @fullscreen_toggle : Godot::Button? = nil
  @resolution_option : Godot::OptionButton? = nil
  @render_scale_option : Godot::OptionButton? = nil
  @vsync_toggle : Godot::Button? = nil
  @compact_fold_margins : Bool = false

  @master_slider : Godot::HSlider? = nil
  @master_val_label : Godot::Label? = nil
  @music_slider : Godot::HSlider? = nil
  @music_val_label : Godot::Label? = nil
  @sfx_slider : Godot::HSlider? = nil
  @sfx_val_label : Godot::Label? = nil

  @sens_slider : Godot::HSlider? = nil
  @sens_val_label : Godot::Label? = nil
  @fov_slider : Godot::HSlider? = nil
  @fov_val_label : Godot::Label? = nil
  @invert_y_toggle : Godot::Button? = nil
  @view_bob_toggle : Godot::Button? = nil
  @skip_tutorial_toggle : Godot::Button? = nil
  @skip_now_row : Godot::HBoxContainer? = nil
  @skip_now_btn : Godot::Button? = nil

  @ctrl_sens_slider : Godot::HSlider? = nil
  @ctrl_sens_val_label : Godot::Label? = nil
  @invert_ctrl_y_toggle : Godot::Button? = nil
  @options_scroll : Godot::ScrollContainer? = nil
  @wants_options_focus : Bool = false
  @wants_menu_focus : Bool = false

  @active_options_tab : OptionsTab = OptionsTab::GENERAL
  @general_tab_btn : Godot::Button? = nil
  @controls_tab_btn : Godot::Button? = nil
  @general_page : Godot::VBoxContainer? = nil
  @controls_page : Godot::VBoxContainer? = nil
  @kbm_bind_buttons = Hash(String, Godot::Button).new
  @pad_bind_buttons = Hash(String, Godot::Button).new
  @rebind_listening : Bool = false
  @rebind_action_id : String = ""
  @rebind_controller : Bool = false
  @rebind_status_label : Godot::Label? = nil

  @btn_style_normal : Godot::StyleBoxFlat? = nil
  @btn_style_active : Godot::StyleBoxFlat? = nil
  @toggle_style_off : Godot::StyleBoxFlat? = nil
  @toggle_style_on : Godot::StyleBoxFlat? = nil
  @tab_style_selected : Godot::StyleBoxFlat? = nil
  @tab_style_unselected : Godot::StyleBoxFlat? = nil
  @bind_style_normal : Godot::StyleBoxFlat? = nil
  @bind_style_listening : Godot::StyleBoxFlat? = nil

  @slider_grabber_tex : Godot::ImageTexture? = nil
  @slider_grabber_hi_tex : Godot::ImageTexture? = nil
  @dropdown_arrow_tex : Godot::ImageTexture? = nil
  @popup_checked_tex : Godot::ImageTexture? = nil
  @popup_unchecked_tex : Godot::ImageTexture? = nil

  def mode : GameMenuMode
    @menu_mode_raw == GameMenuMode::PAUSE_MENU.value ? GameMenuMode::PAUSE_MENU : GameMenuMode::MAIN_MENU
  end

  def mode=(val : GameMenuMode) : GameMenuMode
    configure_mode!(val)
    val
  end

  def is_menu_open? : Bool
    @menu_open
  end

  def options_open? : Bool
    @options_open
  end

  def options_panel : Godot::PanelContainer?
    ensure_ui_built! if alive?
    @options_card
  end

  def active_options_tab : OptionsTab
    @active_options_tab
  end

  def is_listening_for_rebind? : Bool
    @rebind_listening
  end

  def rebind_target_action : String
    @rebind_action_id
  end

  def rebind_target_controller? : Bool
    @rebind_controller
  end

  def kbm_bind_button(action_id : String) : Godot::Button?
    ensure_ui_built! if alive?
    @kbm_bind_buttons[action_id.strip.downcase]?
  end

  def controller_bind_button(action_id : String) : Godot::Button?
    ensure_ui_built! if alive?
    @pad_bind_buttons[action_id.strip.downcase]?
  end

  def set_header_title!(new_title : String) : Void
    clean = new_title.strip
    @header_title = clean.empty? ? DEFAULT_TITLE_TEXT : clean
    if (lbl = @title_label) && !lbl.pointer.null? && lbl.alive?
      lbl.set_text(@header_title)
    end
  end

  def switch_options_tab!(tab : OptionsTab) : Void
    ensure_ui_built! if alive?
    cancel_rebind! if @rebind_listening && @active_options_tab != tab
    @active_options_tab = tab
    apply_options_tab_visuals!
    if sc = @options_scroll
      sc.set_v_scroll(0_i64) if sc.alive?
    end
  end

  def begin_rebind!(action_id : String, controller : Bool) : Bool
    ensure_ui_built! if alive?
    act = InputBindings.find_rebindable(action_id)
    return false unless act
    @rebind_listening = true
    @rebind_action_id = act.id
    @rebind_controller = controller
    refresh_binding_buttons!
    true
  end

  def cancel_rebind! : Void
    return unless @rebind_listening
    @rebind_listening = false
    @rebind_action_id = ""
    @rebind_controller = false
    refresh_binding_buttons!
  end

  def handle_rebind_input_event!(event : Godot::InputEvent) : Bool
    return false unless @rebind_listening
    return false unless InputBindings.pin_event!(event)

    if ke = event.as_a?(Godot::InputEventKey)
      if ke.is_pressed && !ke.is_echo
        kc = ke.get_keycode
        pkc = ke.get_physical_keycode
        if kc == Godot::Key::Escape || pkc == Godot::Key::Escape
          cancel_rebind!
          return true
        end
      end
    elsif jb = event.as_a?(Godot::InputEventJoypadButton)
      if jb.is_pressed && jb.get_button_index == Godot::JoyButton::Start
        cancel_rebind!
        return true
      end
    end

    if @rebind_controller
      if spec = InputBindings.capture_controller_binding(event)
        target_id = @rebind_action_id
        @rebind_listening = false
        @rebind_action_id = ""
        @rebind_controller = false
        InputBindings.set_controller_binding!(target_id, spec, apply: true)
        GameSettings.save!
        refresh_binding_buttons!
        return true
      end
      return true if event.as_a?(Godot::InputEventJoypadButton) || event.as_a?(Godot::InputEventKey)
      return false
    else
      if spec = InputBindings.capture_kbm_binding(event)
        target_id = @rebind_action_id
        @rebind_listening = false
        @rebind_action_id = ""
        @rebind_controller = false
        InputBindings.set_kbm_binding!(target_id, spec, apply: true)
        GameSettings.save!
        refresh_binding_buttons!
        return true
      end
      return true if event.as_a?(Godot::InputEventKey) || event.as_a?(Godot::InputEventJoypadButton)
      return false
    end
  end

  def title_text : String
    ensure_ui_built! if alive?
    if lbl = @title_label
      return lbl.get_text if lbl.alive?
    end
    @header_title
  end

  def visible_menu_button_labels : Array(String)
    ensure_ui_built! if alive?
    labels = [] of String
    {@start_btn, @resume_btn, @options_btn, @credits_btn, @main_menu_btn, @exit_btn}.each do |b_opt|
      if b = b_opt
        if b.alive? && b.is_visible
          labels << b.get_text
        end
      end
    end
    labels
  end

  # Collects all option label texts across both GENERAL and CONTROLS tabs for inspection/testing.
  def all_option_labels : Array(String)
    ensure_ui_built! if alive?
    labels = [] of String
    collect_labels_under(@general_page, labels)
    collect_labels_under(@controls_page, labels)
    labels
  end

  private def collect_labels_under(node : Godot::Node?, acc : Array(String)) : Void
    return unless n = node
    return if n.pointer.null? || !n.alive?
    if lbl = n.godot_as?(Godot::Label)
      acc << lbl.get_text
    end
    n.children.each do |ch|
      collect_labels_under(ch, acc)
    end
  end

  def _ready : Void
    set_layer(20_i64)
    set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
    ensure_ui_built!
    sync_controls_from_settings!
    apply_mode_visuals!
    apply_menu_open_state!
    apply_options_fade_visuals!
    if @menu_open
      @wants_menu_focus = !focus_primary_menu_button!
    end
  end

  def _exit_tree : Void
    flush_pending_settings!(save_now: @pending_save)
  end

  def _input(event : Godot::InputEvent) : Void
    return if Godot.editor_hint?
    return unless @menu_open && alive? && is_visible
    return unless InputBindings.pin_event!(event)

    if @rebind_listening
      if handle_rebind_input_event!(event)
        mark_overlay_input_handled!
      end
      return
    end

    if @options_open
      if InputBindings.is_joypad_button_press?(event, Godot::JoyButton::LeftShoulder)
        switch_options_tab!(OptionsTab::GENERAL)
        focus_first_options_control!
        mark_overlay_input_handled!
        return
      elsif InputBindings.is_joypad_button_press?(event, Godot::JoyButton::RightShoulder)
        switch_options_tab!(OptionsTab::CONTROLS)
        focus_first_options_control!
        mark_overlay_input_handled!
        return
      end
    end

    if InputBindings.is_joypad_button_press?(event, Godot::JoyButton::B)
      if dismiss_open_dropdown_popup!
        mark_overlay_input_handled!
        return
      end
      if @options_open
        set_options_open(false, immediate: false)
        focus_options_button!
        mark_overlay_input_handled!
        return
      end
      if mode == GameMenuMode::PAUSE_MENU
        mark_overlay_input_handled!
        trigger_resume_game!
        return
      end
    elsif InputBindings.is_joypad_event?(event)
      if !has_any_menu_focus?
        if @options_open
          focus_first_options_control!
        else
          focus_primary_menu_button!
        end
      end
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_overlay(delta.to_f32.clamp(0.0_f32, 0.25_f32))
  end

  def configure_mode!(new_mode : GameMenuMode) : Void
    @menu_mode_raw = new_mode.value
    ensure_ui_built! if alive?
    apply_mode_visuals!
  end

  def open_menu!(reset_options : Bool = true) : Void
    ensure_ui_built! if alive?
    cancel_rebind!
    @menu_open = true
    if reset_options
      @options_open = false
      @options_alpha = 0.0_f32
      @wants_options_focus = false
      @active_options_tab = OptionsTab::GENERAL
    end
    sync_controls_from_settings!
    apply_options_tab_visuals!
    apply_mode_visuals!
    apply_menu_open_state!
    apply_options_fade_visuals!
    @wants_menu_focus = !focus_primary_menu_button!
  end

  def close_menu! : Void
    cancel_rebind!
    flush_pending_settings!(save_now: @pending_save)
    dismiss_open_dropdown_popup!
    @menu_open = false
    @options_open = false
    @options_alpha = 0.0_f32
    @wants_options_focus = false
    @wants_menu_focus = false
    apply_menu_open_state!
    apply_options_fade_visuals!
  end

  def toggle_options! : Bool
    set_options_open(!@options_open, immediate: false)
    @options_open
  end

  def set_options_open(open : Bool, immediate : Bool = false) : Void
    ensure_ui_built! if alive?
    if !open
      cancel_rebind!
      dismiss_open_dropdown_popup!
      flush_pending_settings!(save_now: @pending_save)
      @wants_options_focus = false
    end
    changed = (@options_open != open)
    @options_open = open
    if open
      sync_controls_from_settings!
    end
    if immediate
      @options_alpha = open ? 1.0_f32 : 0.0_f32
    end
    update_options_button_highlight!
    apply_options_fade_visuals!
    if open
      @wants_options_focus = !focus_first_options_control!
    elsif changed && @menu_open
      focus_options_button!
    end
    emit(options_visibility_changed, @options_open) if changed
  end

  def step_overlay(dt : Float32) : Void
    return unless alive?
    ensure_ui_built! unless @built

    step_throttled_settings!(dt)

    target = (@menu_open && @options_open) ? 1.0_f32 : 0.0_f32
    if (@options_alpha - target).abs > 1e-4_f32
      dur = Math.max(0.04_f32, @options_fade_duration_sec)
      step = dt / dur
      if @options_alpha < target
        @options_alpha = Math.min(target, @options_alpha + step)
      else
        @options_alpha = Math.max(target, @options_alpha - step)
      end
      if (@options_alpha - target).abs < 0.002_f32
        @options_alpha = target
      end
    end

    apply_options_fade_visuals!

    if @menu_open
      if @wants_options_focus && @options_open
        @wants_options_focus = false if focus_first_options_control!
      elsif @wants_menu_focus && !@options_open
        @wants_menu_focus = false if focus_primary_menu_button!
      end
    end
  end

  def dismiss_open_dropdown_popup! : Bool
    {@resolution_option, @render_scale_option}.each do |opt_ref|
      if ro = opt_ref
        if ro.alive?
          popup = ro.get_popup
          if !popup.pointer.null? && popup.alive? && popup.is_visible
            popup.hide
            safe_grab_focus(ro)
            return true
          end
        end
      end
    end
    false
  end

  def focus_primary_menu_button! : Bool
    return false unless @menu_open && alive? && is_inside_tree
    primary = (mode == GameMenuMode::PAUSE_MENU) ? @resume_btn : @start_btn
    safe_grab_focus(primary) || safe_grab_focus(@options_btn)
  end

  def focus_options_button! : Bool
    return false unless @menu_open && alive? && is_inside_tree
    safe_grab_focus(@options_btn)
  end

  def focus_credits_button! : Bool
    return false unless @menu_open && alive? && is_inside_tree
    safe_grab_focus(@credits_btn) || focus_primary_menu_button!
  end

  def focus_first_options_control! : Bool
    return false unless @menu_open && @options_open && alive? && is_inside_tree
    if @active_options_tab == OptionsTab::CONTROLS
      first_bind = @kbm_bind_buttons["forward"]?
      return safe_grab_focus(first_bind) || safe_grab_focus(@controls_tab_btn)
    end
    safe_grab_focus(@fullscreen_toggle) || safe_grab_focus(@render_scale_option) || safe_grab_focus(@vsync_toggle) || safe_grab_focus(@master_slider)
  end

  def flush_pending_settings!(save_now : Bool = true) : Void
    if @pending_audio_apply
      @pending_audio_apply = false
      @audio_apply_cooldown = 0.0_f32
      GameSettings.apply_bus_volumes!
    end
    if @pending_player_apply
      @pending_player_apply = false
      @player_apply_cooldown = 0.0_f32
      GameSettings.apply_to_scene!(self)
    end
    if save_now && @pending_save
      @pending_save = false
      @save_debounce_timer = 0.0_f32
      GameSettings.save!
    end
  end

  def trigger_start_game! : Void
    flush_pending_settings!(save_now: @pending_save)
    emit(start_game_requested)
  end

  def trigger_resume_game! : Void
    flush_pending_settings!(save_now: @pending_save)
    emit(resume_game_requested)
  end

  def trigger_options_toggle! : Void
    toggle_options!
  end

  def trigger_credits! : Void
    flush_pending_settings!(save_now: @pending_save)
    emit(credits_requested)
  end

  def trigger_return_to_main_menu! : Void
    flush_pending_settings!(save_now: @pending_save)
    emit(return_to_main_menu_requested)
  end

  def trigger_exit_game! : Void
    flush_pending_settings!(save_now: @pending_save)
    emit(exit_game_requested)
  end

  def trigger_reset_defaults! : Void
    cancel_rebind!
    @pending_audio_apply = false
    @pending_player_apply = false
    @pending_save = false
    @audio_apply_cooldown = 0.0_f32
    @player_apply_cooldown = 0.0_f32
    @save_debounce_timer = 0.0_f32

    GameSettings.reset_defaults!
    GameSettings.apply_bus_volumes!(force: true)
    GameSettings.apply_display!(resize_window: true, context: self)
    GameSettings.apply_to_scene!(self)
    GameSettings.save!
    sync_controls_from_settings!
  end

  def trigger_reset_controls! : Void
    cancel_rebind!
    GameSettings.reset_controls_defaults!
    GameSettings.apply_to_scene!(self)
    GameSettings.save!
    sync_controls_from_settings!
  end

  def sync_controls_from_settings! : Void
    ensure_ui_built! if alive? && !@built
    @syncing_controls = true
    begin
      if fc = @fullscreen_toggle
        update_toggle_button_visual!(fc, GameSettings.fullscreen) if fc.alive?
      end
      if ro = @resolution_option
        if ro.alive?
          ro.select_val(GameSettings.resolution_index.to_i64)
          ro.set_disabled(GameSettings.fullscreen)
        end
      end
      if vc = @vsync_toggle
        update_toggle_button_visual!(vc, GameSettings.vsync) if vc.alive?
      end
      if rso = @render_scale_option
        rso.select_val(GameSettings.render_scale_index.to_i64) if rso.alive?
      end

      if ms = @master_slider
        ms.set_value_no_signal((GameSettings.master_volume * 100.0_f32).round.to_f64) if ms.alive?
      end
      if mus = @music_slider
        mus.set_value_no_signal((GameSettings.music_volume * 100.0_f32).round.to_f64) if mus.alive?
      end
      if sfx = @sfx_slider
        sfx.set_value_no_signal((GameSettings.sfx_volume * 100.0_f32).round.to_f64) if sfx.alive?
      end

      if ss = @sens_slider
        ss.set_value_no_signal(GameSettings.mouse_sensitivity.to_f64) if ss.alive?
      end
      if fs = @fov_slider
        fs.set_value_no_signal(GameSettings.fov.round.to_f64) if fs.alive?
      end
      if ic = @invert_y_toggle
        update_toggle_button_visual!(ic, GameSettings.invert_mouse_y) if ic.alive?
      end
      if vb = @view_bob_toggle
        update_toggle_button_visual!(vb, GameSettings.view_bob) if vb.alive?
      end
      if st = @skip_tutorial_toggle
        update_toggle_button_visual!(st, GameSettings.skip_tutorial) if st.alive?
      end
      if sn_row = @skip_now_row
        sn_row.set_visible(mode == GameMenuMode::PAUSE_MENU && active_opening_tutorial_in_tree?) if sn_row.alive?
      end
      if csl = @ctrl_sens_slider
        csl.set_value_no_signal(GameSettings.controller_sensitivity.to_f64) if csl.alive?
      end
      if icy = @invert_ctrl_y_toggle
        update_toggle_button_visual!(icy, GameSettings.invert_controller_y) if icy.alive?
      end

      refresh_value_labels!
      refresh_binding_buttons!
    ensure
      @syncing_controls = false
    end
  end

  private def step_throttled_settings!(dt : Float32) : Void
    if @audio_apply_cooldown > 0.0_f32
      @audio_apply_cooldown = Math.max(0.0_f32, @audio_apply_cooldown - dt)
    end
    if @pending_audio_apply && @audio_apply_cooldown <= 0.0_f32
      @pending_audio_apply = false
      @audio_apply_cooldown = Math.max(0.02_f32, @slider_apply_interval_sec)
      GameSettings.apply_bus_volumes!
    end

    if @player_apply_cooldown > 0.0_f32
      @player_apply_cooldown = Math.max(0.0_f32, @player_apply_cooldown - dt)
    end
    if @pending_player_apply && @player_apply_cooldown <= 0.0_f32
      @pending_player_apply = false
      @player_apply_cooldown = Math.max(0.02_f32, @slider_apply_interval_sec)
      GameSettings.apply_to_scene!(self)
    end

    if @pending_save
      @save_debounce_timer = Math.max(0.0_f32, @save_debounce_timer - dt)
      if @save_debounce_timer <= 0.0_f32
        @pending_save = false
        GameSettings.save!
      end
    end
  end

  private def queue_volume_apply! : Void
    @pending_save = true
    @save_debounce_timer = SAVE_DEBOUNCE_SEC
    if @audio_apply_cooldown <= 0.0_f32
      @pending_audio_apply = false
      @audio_apply_cooldown = Math.max(0.02_f32, @slider_apply_interval_sec)
      GameSettings.apply_bus_volumes!
    else
      @pending_audio_apply = true
    end
  end

  private def queue_player_apply! : Void
    @pending_save = true
    @save_debounce_timer = SAVE_DEBOUNCE_SEC
    if @player_apply_cooldown <= 0.0_f32
      @pending_player_apply = false
      @player_apply_cooldown = Math.max(0.02_f32, @slider_apply_interval_sec)
      GameSettings.apply_to_scene!(self)
    else
      @pending_player_apply = true
    end
  end

  private def refresh_value_labels! : Void
    if l = @master_val_label
      l.set_text("#{(GameSettings.master_volume * 100.0_f32).round.to_i32}%") if l.alive?
    end
    if l = @music_val_label
      l.set_text("#{(GameSettings.music_volume * 100.0_f32).round.to_i32}%") if l.alive?
    end
    if l = @sfx_val_label
      l.set_text("#{(GameSettings.sfx_volume * 100.0_f32).round.to_i32}%") if l.alive?
    end
    if l = @sens_val_label
      l.set_text(sprintf("%.1f", GameSettings.mouse_sensitivity)) if l.alive?
    end
    if l = @fov_val_label
      l.set_text("#{GameSettings.fov.round.to_i32} deg") if l.alive?
    end
    if l = @ctrl_sens_val_label
      l.set_text(sprintf("%.1f", GameSettings.controller_sensitivity)) if l.alive?
    end
  end

  private def apply_menu_open_state! : Void
    return unless alive?
    set_visible(@menu_open)
    if rm = @root_margin
      if rm.alive?
        rm.set_visible(@menu_open)
        rm.set_mouse_filter(@menu_open ? Godot::Control::MouseFilter::MouseFilterPass : Godot::Control::MouseFilter::MouseFilterIgnore)
      end
    end
    if bd = @backdrop
      if bd.alive?
        bd.set_visible(@menu_open)
        bd.set_mouse_filter(
          (@menu_open && mode == GameMenuMode::PAUSE_MENU) ? Godot::Control::MouseFilter::MouseFilterStop : Godot::Control::MouseFilter::MouseFilterIgnore
        )
      end
    end
  end

  private def apply_mode_visuals! : Void
    is_pause = (mode == GameMenuMode::PAUSE_MENU)

    if bd = @backdrop
      if bd.alive?
        if is_pause
          bd.set_color(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 0.18_f32))
        else
          bd.set_color(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 0.0_f32))
        end
      end
    end

    if sub = @subtitle_label
      if sub.alive?
        sub.set_visible(is_pause)
        if is_pause
          sub.set_text("PAUSED")
          sub.add_theme_color_override("font_color", UI_BLACK)
        end
      end
    end

    if b = @start_btn
      b.set_visible(!is_pause) if b.alive?
    end
    if b = @resume_btn
      b.set_visible(is_pause) if b.alive?
    end
    if b = @credits_btn
      b.set_visible(!is_pause) if b.alive?
    end
    if b = @main_menu_btn
      b.set_visible(is_pause) if b.alive?
    end
    if b = @options_btn
      b.set_visible(true) if b.alive?
    end
    if b = @exit_btn
      b.set_visible(true) if b.alive?
    end
    if sn_row = @skip_now_row
      sn_row.set_visible(is_pause && active_opening_tutorial_in_tree?) if sn_row.alive?
    end
    update_options_button_highlight!
  end

  private def update_options_button_highlight! : Void
    if ob = @options_btn
      if ob.alive?
        if @options_open
          if st = @btn_style_active
            ob.add_theme_stylebox_override("normal", st) if st.alive?
          end
        else
          if st = @btn_style_normal
            ob.add_theme_stylebox_override("normal", st) if st.alive?
          end
        end
        ob.add_theme_color_override("font_color", UI_BLACK)
      end
    end
  end

  private def apply_options_fade_visuals! : Void
    card = @options_card
    return unless card && card.alive?

    a = @options_alpha.clamp(0.0_f32, 1.0_f32)
    inv = 1.0_f32 - a
    eased = 1.0_f32 - (inv * inv * inv)

    show_card = @menu_open && a > 0.004_f32
    card.set_visible(show_card)
    card.set_modulate(Color.new(1.0_f32, 1.0_f32, 1.0_f32, eased))
    card.set_mouse_filter(
      (@menu_open && (@options_open || a > 0.5_f32)) ? Godot::Control::MouseFilter::MouseFilterStop : Godot::Control::MouseFilter::MouseFilterIgnore
    )

    slot_w = 620.0_f32
    slot_h = 520.0_f32
    if slot = @options_slot
      if slot.alive?
        sz = slot.get_size
        slot_w = sz.x if sz.x > 120.0_f32
        slot_h = sz.y if sz.y > 120.0_f32
      end
    end

    update_responsive_fold_margins!

    card_w = Math.min(600.0_f32, Math.max(380.0_f32, slot_w - 24.0_f32))
    min_h = @compact_fold_margins ? 200.0_f32 : 260.0_f32
    card_h = Math.min(540.0_f32, Math.max(min_h, slot_h))
    slide_x = (1.0_f32 - eased) * 14.0_f32

    card.set_position(Vector2.new(slide_x, 0.0_f32), false)
    card.set_size(Vector2.new(card_w, card_h), false)
  end

  private def update_responsive_fold_margins! : Void
    vp = (get_viewport rescue nil)
    return unless vp && !vp.pointer.null? && vp.alive?
    vsz = vp.get_visible_rect.size
    want_compact = vsz.y > 0.0_f32 && vsz.y < 500.0_f32
    return if want_compact == @compact_fold_margins
    @compact_fold_margins = want_compact

    if m = @root_margin
      if m.alive?
        h_pad = want_compact ? 28_i64 : 52_i64
        v_pad = want_compact ? 16_i64 : 44_i64
        m.add_theme_constant_override("margin_left", h_pad)
        m.add_theme_constant_override("margin_right", h_pad)
        m.add_theme_constant_override("margin_top", v_pad)
        m.add_theme_constant_override("margin_bottom", v_pad)
      end
    end
    if c = @options_card
      if c.alive?
        c.set_custom_minimum_size(Vector2.new(want_compact ? 380.0_f32 : 440.0_f32, want_compact ? 200.0_f32 : 260.0_f32))
      end
    end
  rescue
  end

  private def ensure_ui_built! : Void
    return if @built
    return unless alive?
    @built = true

    ensure_custom_icons!

    # 1. Fullscreen backdrop (transparent on Main Menu, light dim on Pause Menu)
    bd = Godot.create(Godot::ColorRect)
    bd.set_name("MenuBackdrop")
    bd.set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect, true)
    bd.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    bd.set_color(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 0.0_f32))
    add_child(bd)
    @backdrop = bd

    # 2. Outer margin container
    margin = Godot.create(Godot::MarginContainer)
    margin.set_name("MenuMargin")
    margin.set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect, true)
    margin.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterPass)
    margin.add_theme_constant_override("margin_left", 52_i64)
    margin.add_theme_constant_override("margin_right", 52_i64)
    margin.add_theme_constant_override("margin_top", 44_i64)
    margin.add_theme_constant_override("margin_bottom", 44_i64)
    add_child(margin)
    @root_margin = margin

    outer_vbox = Godot.create(Godot::VBoxContainer)
    outer_vbox.set_name("OuterLayout")
    outer_vbox.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterPass)
    outer_vbox.add_theme_constant_override("separation", 18_i64)
    margin.add_child(outer_vbox)

    # 3. Title Header Card above menu items on the left (clean white ground + black text)
    title_card = Godot.create(Godot::PanelContainer)
    title_card.set_name("TitleCard")
    title_card.set_h_size_flags(Godot::Control::SizeFlags::SizeShrinkBegin)
    title_card.add_theme_stylebox_override("panel", make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 18.0_f64, pad_v: 12.0_f64))
    outer_vbox.add_child(title_card)

    title_vbox = Godot.create(Godot::VBoxContainer)
    title_vbox.add_theme_constant_override("separation", 2_i64)
    title_card.add_child(title_vbox)

    t_lbl = Godot.create(Godot::Label)
    t_lbl.set_name("TitleLabel")
    clean_title = @header_title.strip.empty? ? DEFAULT_TITLE_TEXT : @header_title.strip
    t_lbl.set_text(clean_title)
    t_lbl.add_theme_font_size_override("font_size", 22_i64)
    t_lbl.add_theme_color_override("font_color", UI_BLACK)
    title_vbox.add_child(t_lbl)
    @title_label = t_lbl

    sub_lbl = Godot.create(Godot::Label)
    sub_lbl.set_name("SubtitleLabel")
    sub_lbl.set_text("PAUSED")
    sub_lbl.set_visible(false)
    sub_lbl.add_theme_font_size_override("font_size", 12_i64)
    sub_lbl.add_theme_color_override("font_color", UI_BLACK)
    title_vbox.add_child(sub_lbl)
    @subtitle_label = sub_lbl

    # 4. Main Content Row: Left menu buttons + Right fading Options panel
    cols = Godot.create(Godot::HBoxContainer)
    cols.set_name("MenuColumns")
    cols.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    cols.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterPass)
    cols.add_theme_constant_override("separation", 28_i64)
    outer_vbox.add_child(cols)

    left_col = Godot.create(Godot::VBoxContainer)
    left_col.set_name("LeftMenuColumn")
    left_col.set_custom_minimum_size(Vector2.new(256.0_f32, 0.0_f32))
    left_col.set_v_size_flags(Godot::Control::SizeFlags::SizeShrinkBegin)
    left_col.add_theme_constant_override("separation", 10_i64)
    cols.add_child(left_col)

    @btn_style_normal = make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 16.0_f64, pad_v: 10.0_f64)
    @btn_style_active = make_white_box_style(bg: UI_ACTIVE_WHITE, border_w: 1_i64, left_border_w: 3_i64, pad_h: 16.0_f64, pad_v: 10.0_f64)
    @toggle_style_off = make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)
    @toggle_style_on = make_white_box_style(bg: UI_ACTIVE_WHITE, border_w: 2_i64, left_border_w: 2_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)

    start_b = create_nav_button("StartGameButton", "Start Game")
    start_b.pressed.connect { trigger_start_game! }
    left_col.add_child(start_b)
    @start_btn = start_b

    resume_b = create_nav_button("ResumeGameButton", "Resume Game")
    resume_b.pressed.connect { trigger_resume_game! }
    left_col.add_child(resume_b)
    @resume_btn = resume_b

    opts_b = create_nav_button("OptionsButton", "Options")
    opts_b.pressed.connect { trigger_options_toggle! }
    left_col.add_child(opts_b)
    @options_btn = opts_b

    cred_b = create_nav_button("CreditsButton", "Credits")
    cred_b.pressed.connect { trigger_credits! }
    left_col.add_child(cred_b)
    @credits_btn = cred_b

    mm_b = create_nav_button("MainMenuButton", "Main Menu")
    mm_b.pressed.connect { trigger_return_to_main_menu! }
    left_col.add_child(mm_b)
    @main_menu_btn = mm_b

    exit_b = create_nav_button("ExitGameButton", "Exit Game")
    exit_b.pressed.connect { trigger_exit_game! }
    left_col.add_child(exit_b)
    @exit_btn = exit_b

    # 5. Right-side Options Slot & Fading Card
    slot = Godot.create(Godot::Control)
    slot.set_name("OptionsSlot")
    slot.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    slot.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    slot.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    cols.add_child(slot)
    @options_slot = slot

    build_options_card!(slot)
  end

  private def build_options_card!(slot : Godot::Control) : Void
    card = Godot.create(Godot::PanelContainer)
    card.set_name("OptionsPanel")
    card.set_custom_minimum_size(Vector2.new(440.0_f32, 260.0_f32))
    card.add_theme_stylebox_override("panel", make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 22.0_f64, pad_v: 16.0_f64))
    slot.add_child(card)
    @options_card = card

    card_vbox = Godot.create(Godot::VBoxContainer)
    card_vbox.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    card_vbox.add_theme_constant_override("separation", 10_i64)
    card.add_child(card_vbox)

    # Options Header Bar
    hdr = Godot.create(Godot::HBoxContainer)
    hdr.add_theme_constant_override("separation", 8_i64)
    card_vbox.add_child(hdr)

    hdr_lbl = Godot.create(Godot::Label)
    hdr_lbl.set_text("OPTIONS")
    hdr_lbl.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    hdr_lbl.add_theme_font_size_override("font_size", 17_i64)
    hdr_lbl.add_theme_color_override("font_color", UI_BLACK)
    hdr.add_child(hdr_lbl)

    reset_btn = create_small_action_button("ResetDefaultsButton", "Reset Defaults")
    reset_btn.pressed.connect { trigger_reset_defaults! }
    hdr.add_child(reset_btn)

    close_btn = create_small_action_button("CloseOptionsButton", "Close")
    close_btn.pressed.connect { set_options_open(false, immediate: false) }
    hdr.add_child(close_btn)

    sep = Godot.create(Godot::HSeparator)
    sep_line = Godot.create(Godot::StyleBoxLine)
    sep_line.set_color(UI_BLACK)
    sep_line.set_thickness(1_i64)
    sep.add_theme_stylebox_override("separator", sep_line)
    card_vbox.add_child(sep)

    # Sub-Tab Bar: GENERAL | CONTROLS
    @tab_style_selected = make_white_box_style(bg: UI_BLACK, border_w: 1_i64, left_border_w: 1_i64, pad_h: 14.0_f64, pad_v: 5.0_f64)
    @tab_style_unselected = make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 14.0_f64, pad_v: 5.0_f64)
    @bind_style_normal = make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 8.0_f64, pad_v: 4.0_f64)
    @bind_style_listening = make_white_box_style(bg: UI_BLACK, border_w: 2_i64, left_border_w: 2_i64, pad_h: 8.0_f64, pad_v: 4.0_f64)

    tab_bar = Godot.create(Godot::HBoxContainer)
    tab_bar.set_name("OptionsTabBar")
    tab_bar.add_theme_constant_override("separation", 8_i64)
    card_vbox.add_child(tab_bar)

    gen_tab_btn = create_small_action_button("GeneralTabButton", "GENERAL")
    gen_tab_btn.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    gen_tab_btn.pressed.connect { switch_options_tab!(OptionsTab::GENERAL) }
    tab_bar.add_child(gen_tab_btn)
    @general_tab_btn = gen_tab_btn

    ctrl_tab_btn = create_small_action_button("ControlsTabButton", "CONTROLS")
    ctrl_tab_btn.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    ctrl_tab_btn.pressed.connect { switch_options_tab!(OptionsTab::CONTROLS) }
    tab_bar.add_child(ctrl_tab_btn)
    @controls_tab_btn = ctrl_tab_btn

    # Scrollable Options Body
    scroll = Godot.create(Godot::ScrollContainer)
    scroll.set_name("OptionsScroll")
    scroll.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    scroll.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    scroll.set_follow_focus(true)
    style_v_scrollbar!(scroll.get_v_scroll_bar)
    card_vbox.add_child(scroll)
    @options_scroll = scroll

    root_body = Godot.create(Godot::VBoxContainer)
    root_body.set_name("OptionsBody")
    root_body.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    root_body.add_theme_constant_override("separation", 8_i64)
    scroll.add_child(root_body)

    body = Godot.create(Godot::VBoxContainer)
    body.set_name("GeneralPage")
    body.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    body.add_theme_constant_override("separation", 8_i64)
    root_body.add_child(body)
    @general_page = body

    # --- DISPLAY SECTION ---
    add_section_header!(body, "DISPLAY")

    unless GameSettings.mobile_platform?
      fs_btn = add_toggle_row!(body, "Fullscreen", GameSettings.fullscreen) do |pressed|
        next if @syncing_controls
        GameSettings.fullscreen = pressed
        if ro = @resolution_option
          ro.set_disabled(pressed) if ro.alive?
        end
        GameSettings.apply_display!(resize_window: !pressed, context: self)
        GameSettings.save!
      end
      @fullscreen_toggle = fs_btn

      res_opt = add_dropdown_row!(body, "Resolution", GameSettings::RESOLUTIONS.map(&.label), GameSettings.resolution_index) do |idx|
        next if @syncing_controls
        GameSettings.resolution_index = idx.to_i32
        GameSettings.apply_display!(resize_window: !GameSettings.fullscreen, context: self)
        GameSettings.save!
      end
      res_opt.set_disabled(GameSettings.fullscreen)
      @resolution_option = res_opt
    end

    rscale_opt = add_dropdown_row!(body, "Render Scale", GameSettings::RENDER_SCALE_LABELS, GameSettings.render_scale_index) do |idx|
      next if @syncing_controls
      GameSettings.render_scale_index = idx.to_i32
      GameSettings.apply_display!(resize_window: false, context: self)
      GameSettings.save!
    end
    @render_scale_option = rscale_opt

    vs_btn = add_toggle_row!(body, "VSync", GameSettings.vsync) do |pressed|
      next if @syncing_controls
      GameSettings.vsync = pressed
      GameSettings.apply_display!(resize_window: false, context: self)
      GameSettings.save!
    end
    @vsync_toggle = vs_btn

    # --- AUDIO SECTION ---
    add_section_header!(body, "AUDIO")

    m_sl, m_lbl = add_slider_row!(
      body,
      "Master Volume",
      0.0_f64,
      100.0_f64,
      1.0_f64,
      (GameSettings.master_volume * 100.0_f32).to_f64,
      on_drag_ended: -> { flush_pending_settings!(save_now: true) }
    ) do |val|
      next if @syncing_controls
      GameSettings.master_volume = (val / 100.0_f64).to_f32
      if l = @master_val_label
        l.set_text("#{(GameSettings.master_volume * 100.0_f32).round.to_i32}%") if l.alive?
      end
      queue_volume_apply!
    end
    @master_slider = m_sl
    @master_val_label = m_lbl

    mu_sl, mu_lbl = add_slider_row!(
      body,
      "Music Volume",
      0.0_f64,
      100.0_f64,
      1.0_f64,
      (GameSettings.music_volume * 100.0_f32).to_f64,
      on_drag_ended: -> { flush_pending_settings!(save_now: true) }
    ) do |val|
      next if @syncing_controls
      GameSettings.music_volume = (val / 100.0_f64).to_f32
      if l = @music_val_label
        l.set_text("#{(GameSettings.music_volume * 100.0_f32).round.to_i32}%") if l.alive?
      end
      queue_volume_apply!
    end
    @music_slider = mu_sl
    @music_val_label = mu_lbl

    fx_sl, fx_lbl = add_slider_row!(
      body,
      "SFX Volume",
      0.0_f64,
      100.0_f64,
      1.0_f64,
      (GameSettings.sfx_volume * 100.0_f32).to_f64,
      on_drag_ended: -> { flush_pending_settings!(save_now: true) }
    ) do |val|
      next if @syncing_controls
      GameSettings.sfx_volume = (val / 100.0_f64).to_f32
      if l = @sfx_val_label
        l.set_text("#{(GameSettings.sfx_volume * 100.0_f32).round.to_i32}%") if l.alive?
      end
      queue_volume_apply!
    end
    @sfx_slider = fx_sl
    @sfx_val_label = fx_lbl

    # --- CAMERA SECTION ---
    add_section_header!(body, "CAMERA")

    sn_sl, sn_lbl = add_slider_row!(
      body,
      "Mouse Sensitivity",
      0.2_f64,
      6.0_f64,
      0.1_f64,
      GameSettings.mouse_sensitivity.to_f64,
      on_drag_ended: -> { flush_pending_settings!(save_now: true) }
    ) do |val|
      next if @syncing_controls
      GameSettings.mouse_sensitivity = val.to_f32
      if l = @sens_val_label
        l.set_text(sprintf("%.1f", GameSettings.mouse_sensitivity)) if l.alive?
      end
      queue_player_apply!
    end
    @sens_slider = sn_sl
    @sens_val_label = sn_lbl

    fv_sl, fv_lbl = add_slider_row!(
      body,
      "Field of View",
      70.0_f64,
      110.0_f64,
      1.0_f64,
      GameSettings.fov.to_f64,
      on_drag_ended: -> { flush_pending_settings!(save_now: true) }
    ) do |val|
      next if @syncing_controls
      GameSettings.fov = val.to_f32
      if l = @fov_val_label
        l.set_text("#{GameSettings.fov.round.to_i32} deg") if l.alive?
      end
      queue_player_apply!
    end
    @fov_slider = fv_sl
    @fov_val_label = fv_lbl

    inv_btn = add_toggle_row!(body, "Invert Mouse Y", GameSettings.invert_mouse_y) do |pressed|
      next if @syncing_controls
      GameSettings.invert_mouse_y = pressed
      GameSettings.apply_to_scene!(self)
      GameSettings.save!
    end
    @invert_y_toggle = inv_btn

    bob_btn = add_toggle_row!(body, "View Bob", GameSettings.view_bob) do |pressed|
      next if @syncing_controls
      GameSettings.view_bob = pressed
      GameSettings.apply_to_scene!(self)
      GameSettings.save!
    end
    @view_bob_toggle = bob_btn

    # --- GAMEPLAY SECTION ---
    add_section_header!(body, "GAMEPLAY")

    skip_tut_btn = add_toggle_row!(body, "Skip Tutorial", GameSettings.skip_tutorial) do |pressed|
      next if @syncing_controls
      GameSettings.skip_tutorial = pressed
      GameSettings.save!
      if pressed && active_opening_tutorial_in_tree?
        skip_active_tutorial_in_tree!
        if sn_row = @skip_now_row
          sn_row.set_visible(false) if sn_row.alive?
        end
      end
    end
    @skip_tutorial_toggle = skip_tut_btn

    sn_row = Godot.create(Godot::HBoxContainer)
    sn_row.set_name("SkipCurrentTutorialRow")
    sn_row.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    sn_row.add_theme_constant_override("separation", 12_i64)
    sn_row.set_visible(false)
    body.add_child(sn_row)
    @skip_now_row = sn_row

    sn_lbl = Godot.create(Godot::Label)
    sn_lbl.set_text("Active Tutorial")
    sn_lbl.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    sn_lbl.add_theme_font_size_override("font_size", 15_i64)
    sn_lbl.add_theme_color_override("font_color", UI_BLACK)
    sn_row.add_child(sn_lbl)

    sn_btn = create_small_action_button("SkipCurrentTutorialButton", "Skip Now")
    sn_btn.set_custom_minimum_size(Vector2.new(126.0_f32, 30.0_f32))
    sn_btn.pressed.connect do
      if skip_active_tutorial_in_tree!
        sn_row.set_visible(false) if sn_row.alive?
        emit(skip_active_tutorial_requested)
        trigger_resume_game! if mode == GameMenuMode::PAUSE_MENU
      end
    end
    sn_row.add_child(sn_btn)
    @skip_now_btn = sn_btn

    # --- CONTROLS SUB-PAGE ---
    ctrl_page = Godot.create(Godot::VBoxContainer)
    ctrl_page.set_name("ControlsPage")
    ctrl_page.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    ctrl_page.add_theme_constant_override("separation", 8_i64)
    ctrl_page.set_visible(false)
    root_body.add_child(ctrl_page)
    @controls_page = ctrl_page

    bind_hdr_row = Godot.create(Godot::HBoxContainer)
    bind_hdr_row.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    bind_hdr_row.add_theme_constant_override("separation", 8_i64)
    ctrl_page.add_child(bind_hdr_row)

    act_col_lbl = Godot.create(Godot::Label)
    act_col_lbl.set_text("INPUT BINDINGS")
    act_col_lbl.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    act_col_lbl.add_theme_font_size_override("font_size", 12_i64)
    act_col_lbl.add_theme_color_override("font_color", UI_MUTED_BLACK)
    bind_hdr_row.add_child(act_col_lbl)

    kbm_col_lbl = Godot.create(Godot::Label)
    kbm_col_lbl.set_text("KEY / MOUSE")
    kbm_col_lbl.set_custom_minimum_size(Vector2.new(132.0_f32, 0.0_f32))
    kbm_col_lbl.set_horizontal_alignment(Godot::HorizontalAlignment::Center)
    kbm_col_lbl.add_theme_font_size_override("font_size", 11_i64)
    kbm_col_lbl.add_theme_color_override("font_color", UI_MUTED_BLACK)
    bind_hdr_row.add_child(kbm_col_lbl)

    pad_col_lbl = Godot.create(Godot::Label)
    pad_col_lbl.set_text("CONTROLLER")
    pad_col_lbl.set_custom_minimum_size(Vector2.new(120.0_f32, 0.0_f32))
    pad_col_lbl.set_horizontal_alignment(Godot::HorizontalAlignment::Center)
    pad_col_lbl.add_theme_font_size_override("font_size", 11_i64)
    pad_col_lbl.add_theme_color_override("font_color", UI_MUTED_BLACK)
    bind_hdr_row.add_child(pad_col_lbl)

    status_lbl = Godot.create(Godot::Label)
    status_lbl.set_name("RebindStatusLabel")
    status_lbl.set_text("Click any binding slot to remap (Esc cancels).")
    status_lbl.add_theme_font_size_override("font_size", 12_i64)
    status_lbl.add_theme_color_override("font_color", UI_MUTED_BLACK)
    ctrl_page.add_child(status_lbl)
    @rebind_status_label = status_lbl

    @kbm_bind_buttons.clear
    @pad_bind_buttons.clear
    InputBindings::REBINDABLE_ACTIONS.each do |act|
      add_rebind_row!(ctrl_page, act)
    end

    reset_ctrl_row = Godot.create(Godot::HBoxContainer)
    reset_ctrl_row.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    ctrl_page.add_child(reset_ctrl_row)

    reset_spacer = Godot.create(Godot::Control)
    reset_spacer.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    reset_ctrl_row.add_child(reset_spacer)

    reset_ctrl_btn = create_small_action_button("ResetControlsButton", "Reset Controls")
    reset_ctrl_btn.pressed.connect { trigger_reset_controls! }
    reset_ctrl_row.add_child(reset_ctrl_btn)

    add_section_header!(ctrl_page, "CONTROLLER LOOK")

    cs_sl, cs_lbl = add_slider_row!(
      ctrl_page,
      "Controller Sensitivity",
      0.2_f64,
      6.0_f64,
      0.1_f64,
      GameSettings.controller_sensitivity.to_f64,
      on_drag_ended: -> { flush_pending_settings!(save_now: true) }
    ) do |val|
      next if @syncing_controls
      GameSettings.controller_sensitivity = val.to_f32
      if l = @ctrl_sens_val_label
        l.set_text(sprintf("%.1f", GameSettings.controller_sensitivity)) if l.alive?
      end
      queue_player_apply!
    end
    @ctrl_sens_slider = cs_sl
    @ctrl_sens_val_label = cs_lbl

    inv_ctrl_btn = add_toggle_row!(ctrl_page, "Invert Controller Y", GameSettings.invert_controller_y) do |pressed|
      next if @syncing_controls
      GameSettings.invert_controller_y = pressed
      GameSettings.apply_to_scene!(self)
      GameSettings.save!
    end
    @invert_ctrl_y_toggle = inv_ctrl_btn

    apply_options_tab_visuals!
    refresh_binding_buttons!
  end

  private def add_rebind_row!(parent : Godot::VBoxContainer, act : InputBindings::RebindableAction) : Void
    row = Godot.create(Godot::HBoxContainer)
    row.set_name("BindRow_#{act.id}")
    row.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    row.add_theme_constant_override("separation", 8_i64)
    parent.add_child(row)

    lbl = Godot.create(Godot::Label)
    lbl.set_text(act.label)
    lbl.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    lbl.add_theme_font_size_override("font_size", 14_i64)
    lbl.add_theme_color_override("font_color", UI_BLACK)
    row.add_child(lbl)

    act_id = act.id

    kbm_btn = create_small_action_button("BindKbm_#{act_id}", InputBindings.kbm_display_for(act_id))
    kbm_btn.set_custom_minimum_size(Vector2.new(132.0_f32, 28.0_f32))
    kbm_btn.pressed.connect { begin_rebind!(act_id, controller: false) }
    row.add_child(kbm_btn)
    @kbm_bind_buttons[act_id] = kbm_btn

    pad_btn = create_small_action_button("BindPad_#{act_id}", InputBindings.controller_display_for(act_id))
    pad_btn.set_custom_minimum_size(Vector2.new(120.0_f32, 28.0_f32))
    pad_btn.pressed.connect { begin_rebind!(act_id, controller: true) }
    row.add_child(pad_btn)
    @pad_bind_buttons[act_id] = pad_btn
  end

  private def apply_options_tab_visuals! : Void
    is_ctrl = (@active_options_tab == OptionsTab::CONTROLS)
    if gp = @general_page
      gp.set_visible(!is_ctrl) if gp.alive?
    end
    if cp = @controls_page
      cp.set_visible(is_ctrl) if cp.alive?
    end
    apply_tab_button_style!(@general_tab_btn, !is_ctrl)
    apply_tab_button_style!(@controls_tab_btn, is_ctrl)
  end

  private def apply_tab_button_style!(btn_opt : Godot::Button?, selected : Bool) : Void
    return unless btn = btn_opt
    return unless btn.alive?
    if selected
      if st = @tab_style_selected
        btn.add_theme_stylebox_override("normal", st) if st.alive?
        btn.add_theme_stylebox_override("hover", st) if st.alive?
        btn.add_theme_stylebox_override("pressed", st) if st.alive?
      end
      btn.add_theme_color_override("font_color", UI_WHITE)
      btn.add_theme_color_override("font_hover_color", UI_WHITE)
      btn.add_theme_color_override("font_pressed_color", UI_WHITE)
      btn.add_theme_color_override("font_focus_color", UI_WHITE)
    else
      if st = @tab_style_unselected
        btn.add_theme_stylebox_override("normal", st) if st.alive?
      end
      hover = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 14.0_f64, pad_v: 5.0_f64)
      btn.add_theme_stylebox_override("hover", hover)
      apply_black_text_colors!(btn)
    end
  end

  private def refresh_binding_buttons! : Void
    InputBindings::REBINDABLE_ACTIONS.each do |act|
      id = act.id
      if kb = @kbm_bind_buttons[id]?
        if kb.alive?
          listening_here = @rebind_listening && !@rebind_controller && @rebind_action_id == id
          if listening_here
            kb.set_text("Press Key...")
            if st = @bind_style_listening
              kb.add_theme_stylebox_override("normal", st) if st.alive?
              kb.add_theme_stylebox_override("hover", st) if st.alive?
              kb.add_theme_stylebox_override("focus", st) if st.alive?
            end
            kb.add_theme_color_override("font_color", UI_WHITE)
            kb.add_theme_color_override("font_hover_color", UI_WHITE)
            kb.add_theme_color_override("font_focus_color", UI_WHITE)
          else
            kb.set_text(InputBindings.kbm_display_for(id))
            if st = @bind_style_normal
              kb.add_theme_stylebox_override("normal", st) if st.alive?
            end
            hover = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 8.0_f64, pad_v: 4.0_f64)
            focus = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 2_i64, left_border_w: 4_i64, pad_h: 8.0_f64, pad_v: 4.0_f64)
            kb.add_theme_stylebox_override("hover", hover)
            kb.add_theme_stylebox_override("focus", focus)
            apply_black_text_colors!(kb)
          end
        end
      end

      if pb = @pad_bind_buttons[id]?
        if pb.alive?
          listening_here = @rebind_listening && @rebind_controller && @rebind_action_id == id
          if listening_here
            pb.set_text("Press Btn...")
            if st = @bind_style_listening
              pb.add_theme_stylebox_override("normal", st) if st.alive?
              pb.add_theme_stylebox_override("hover", st) if st.alive?
              pb.add_theme_stylebox_override("focus", st) if st.alive?
            end
            pb.add_theme_color_override("font_color", UI_WHITE)
            pb.add_theme_color_override("font_hover_color", UI_WHITE)
            pb.add_theme_color_override("font_focus_color", UI_WHITE)
          else
            pb.set_text(InputBindings.controller_display_for(id))
            if st = @bind_style_normal
              pb.add_theme_stylebox_override("normal", st) if st.alive?
            end
            hover = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 8.0_f64, pad_v: 4.0_f64)
            focus = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 2_i64, left_border_w: 4_i64, pad_h: 8.0_f64, pad_v: 4.0_f64)
            pb.add_theme_stylebox_override("hover", hover)
            pb.add_theme_stylebox_override("focus", focus)
            apply_black_text_colors!(pb)
          end
        end
      end
    end

    if sl = @rebind_status_label
      if sl.alive?
        if @rebind_listening
          act_lbl = InputBindings.find_rebindable(@rebind_action_id).try(&.label) || @rebind_action_id
          dev_txt = @rebind_controller ? "controller button or trigger" : "key or mouse button"
          sl.set_text("Listening for #{act_lbl} (#{dev_txt}) — Esc cancels...")
          sl.add_theme_color_override("font_color", UI_BLACK)
        else
          sl.set_text("Click any binding slot to remap (Esc cancels).")
          sl.add_theme_color_override("font_color", UI_MUTED_BLACK)
        end
      end
    end
  end

  private def add_section_header!(parent : Godot::VBoxContainer, title : String) : Void
    lbl = Godot.create(Godot::Label)
    lbl.set_text(title)
    lbl.add_theme_font_size_override("font_size", 12_i64)
    lbl.add_theme_color_override("font_color", UI_MUTED_BLACK)
    parent.add_child(lbl)
  end

  private def add_toggle_row!(
    parent : Godot::VBoxContainer,
    label_text : String,
    initial : Bool,
    &on_toggled : Bool ->
  ) : Godot::Button
    row = Godot.create(Godot::HBoxContainer)
    row.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    row.add_theme_constant_override("separation", 12_i64)
    parent.add_child(row)

    lbl = Godot.create(Godot::Label)
    lbl.set_text(label_text)
    lbl.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    lbl.add_theme_font_size_override("font_size", 15_i64)
    lbl.add_theme_color_override("font_color", UI_BLACK)
    row.add_child(lbl)

    btn = Godot.create(Godot::Button)
    btn.set_toggle_mode(true)
    btn.set_custom_minimum_size(Vector2.new(78.0_f32, 30.0_f32))
    btn.add_theme_font_size_override("font_size", 14_i64)
    apply_black_text_colors!(btn)

    hover_sb = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)
    focus_sb = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 2_i64, left_border_w: 4_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)
    pressed_sb = @toggle_style_on || make_white_box_style(bg: UI_ACTIVE_WHITE, border_w: 2_i64, left_border_w: 2_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)
    btn.add_theme_stylebox_override("hover", hover_sb)
    btn.add_theme_stylebox_override("focus", focus_sb)
    btn.add_theme_stylebox_override("pressed", pressed_sb)
    btn.add_theme_stylebox_override("hover_pressed", pressed_sb)

    update_toggle_button_visual!(btn, initial)
    btn.toggled.connect do |pressed|
      update_toggle_button_visual!(btn, pressed)
      on_toggled.call(pressed)
    end
    row.add_child(btn)
    btn
  end

  private def update_toggle_button_visual!(btn : Godot::Button, state : Bool) : Void
    btn.set_pressed_no_signal(state)
    btn.set_text(state ? "On" : "Off")
    if state
      if st = @toggle_style_on
        btn.add_theme_stylebox_override("normal", st) if st.alive?
      end
    else
      if st = @toggle_style_off
        btn.add_theme_stylebox_override("normal", st) if st.alive?
      end
    end
  end

  private def add_dropdown_row!(
    parent : Godot::VBoxContainer,
    label_text : String,
    items : Array(String),
    selected_idx : Int32,
    &on_selected : Int64 ->
  ) : Godot::OptionButton
    row = Godot.create(Godot::HBoxContainer)
    row.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    row.add_theme_constant_override("separation", 12_i64)
    parent.add_child(row)

    lbl = Godot.create(Godot::Label)
    lbl.set_text(label_text)
    lbl.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    lbl.add_theme_font_size_override("font_size", 15_i64)
    lbl.add_theme_color_override("font_color", UI_BLACK)
    row.add_child(lbl)

    opt = Godot.create(Godot::OptionButton)
    opt.set_custom_minimum_size(Vector2.new(186.0_f32, 32.0_f32))
    opt.add_theme_font_size_override("font_size", 14_i64)
    apply_black_text_colors!(opt)

    normal_sb = make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 5.0_f64)
    hover_sb = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 5.0_f64)
    focus_sb = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 2_i64, left_border_w: 4_i64, pad_h: 12.0_f64, pad_v: 5.0_f64)
    pressed_sb = make_white_box_style(bg: UI_ACTIVE_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 5.0_f64)
    disabled_sb = make_white_box_style(bg: UI_DISABLED_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 5.0_f64)
    opt.add_theme_stylebox_override("normal", normal_sb)
    opt.add_theme_stylebox_override("hover", hover_sb)
    opt.add_theme_stylebox_override("focus", focus_sb)
    opt.add_theme_stylebox_override("pressed", pressed_sb)
    opt.add_theme_stylebox_override("disabled", disabled_sb)
    if arrow = @dropdown_arrow_tex
      opt.add_theme_icon_override("arrow", arrow) if arrow.alive?
    end

    style_popup_menu!(opt.get_popup)

    items.each_with_index do |item_label, idx|
      opt.add_item(item_label, idx.to_i64)
    end
    opt.select_val(selected_idx.clamp(0, Math.max(0, items.size - 1)).to_i64)
    opt.item_selected.connect do |idx|
      on_selected.call(idx)
    end
    row.add_child(opt)
    opt
  end

  private def add_slider_row!(
    parent : Godot::VBoxContainer,
    label_text : String,
    min_val : Float64,
    max_val : Float64,
    step_val : Float64,
    initial : Float64,
    on_drag_ended : (-> Void)? = nil,
    &on_changed : Float64 ->
  ) : Tuple(Godot::HSlider, Godot::Label)
    row = Godot.create(Godot::HBoxContainer)
    row.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    row.add_theme_constant_override("separation", 12_i64)
    parent.add_child(row)

    lbl = Godot.create(Godot::Label)
    lbl.set_text(label_text)
    lbl.set_custom_minimum_size(Vector2.new(160.0_f32, 0.0_f32))
    lbl.add_theme_font_size_override("font_size", 15_i64)
    lbl.add_theme_color_override("font_color", UI_BLACK)
    row.add_child(lbl)

    slider = Godot.create(Godot::HSlider)
    slider.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    slider.set_v_size_flags(Godot::Control::SizeFlags::SizeShrinkCenter)
    slider.set_custom_minimum_size(Vector2.new(160.0_f32, 24.0_f32))
    slider.set_min(min_val)
    slider.set_max(max_val)
    slider.set_step(step_val)
    slider.set_value_no_signal(initial)
    style_hslider!(slider)

    slider.value_changed.connect do |v|
      on_changed.call(v)
    end
    if drag_cb = on_drag_ended
      slider.drag_ended.connect do |_changed|
        drag_cb.call
      end
    end
    row.add_child(slider)

    val_lbl = Godot.create(Godot::Label)
    val_lbl.set_custom_minimum_size(Vector2.new(64.0_f32, 0.0_f32))
    val_lbl.set_horizontal_alignment(Godot::HorizontalAlignment::Right)
    val_lbl.add_theme_font_size_override("font_size", 14_i64)
    val_lbl.add_theme_color_override("font_color", UI_BLACK)
    row.add_child(val_lbl)

    {slider, val_lbl}
  end

  private def create_nav_button(node_name : String, text : String) : Godot::Button
    btn = Godot.create(Godot::Button)
    btn.set_name(node_name)
    btn.set_text(text)
    btn.set_custom_minimum_size(Vector2.new(256.0_f32, 44.0_f32))
    btn.set_text_alignment(Godot::HorizontalAlignment::Left)
    btn.add_theme_font_size_override("font_size", 17_i64)
    apply_black_text_colors!(btn)

    normal = @btn_style_normal || make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 16.0_f64, pad_v: 10.0_f64)
    hover = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 1_i64, left_border_w: 3_i64, pad_h: 16.0_f64, pad_v: 10.0_f64)
    focus = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 2_i64, left_border_w: 4_i64, pad_h: 16.0_f64, pad_v: 10.0_f64)
    pressed = make_white_box_style(bg: UI_ACTIVE_WHITE, border_w: 1_i64, left_border_w: 3_i64, pad_h: 16.0_f64, pad_v: 10.0_f64)

    btn.add_theme_stylebox_override("normal", normal)
    btn.add_theme_stylebox_override("hover", hover)
    btn.add_theme_stylebox_override("focus", focus)
    btn.add_theme_stylebox_override("pressed", pressed)
    btn
  end

  private def create_small_action_button(node_name : String, text : String) : Godot::Button
    btn = Godot.create(Godot::Button)
    btn.set_name(node_name)
    btn.set_text(text)
    btn.set_custom_minimum_size(Vector2.new(92.0_f32, 28.0_f32))
    btn.add_theme_font_size_override("font_size", 13_i64)
    apply_black_text_colors!(btn)

    normal = make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)
    hover = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)
    focus = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 2_i64, left_border_w: 4_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)
    pressed = make_white_box_style(bg: UI_ACTIVE_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 12.0_f64, pad_v: 4.0_f64)

    btn.add_theme_stylebox_override("normal", normal)
    btn.add_theme_stylebox_override("hover", hover)
    btn.add_theme_stylebox_override("focus", focus)
    btn.add_theme_stylebox_override("pressed", pressed)
    btn
  end

  private def apply_black_text_colors!(ctrl : Godot::Control) : Void
    ctrl.add_theme_color_override("font_color", UI_BLACK)
    ctrl.add_theme_color_override("font_hover_color", UI_BLACK)
    ctrl.add_theme_color_override("font_pressed_color", UI_BLACK)
    ctrl.add_theme_color_override("font_hover_pressed_color", UI_BLACK)
    ctrl.add_theme_color_override("font_focus_color", UI_BLACK)
    ctrl.add_theme_color_override("font_disabled_color", UI_MUTED_BLACK)
  end

  private def style_hslider!(slider : Godot::HSlider) : Void
    track = Godot.create(Godot::StyleBoxFlat)
    track.set_bg_color(UI_WHITE)
    track.set_border_color(UI_BLACK)
    track.set_border_width_all(1_i64)
    track.set_corner_radius_all(0_i64)
    track.set_content_margin(Godot::Side::Left, 0.0_f64)
    track.set_content_margin(Godot::Side::Right, 0.0_f64)
    track.set_content_margin(Godot::Side::Top, 4.0_f64)
    track.set_content_margin(Godot::Side::Bottom, 4.0_f64)

    fill = Godot.create(Godot::StyleBoxFlat)
    fill.set_bg_color(UI_BLACK)
    fill.set_border_color(UI_BLACK)
    fill.set_border_width_all(1_i64)
    fill.set_corner_radius_all(0_i64)
    fill.set_content_margin(Godot::Side::Top, 4.0_f64)
    fill.set_content_margin(Godot::Side::Bottom, 4.0_f64)

    focus_ring = Godot.create(Godot::StyleBoxFlat)
    focus_ring.set_bg_color(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 0.0_f32))
    focus_ring.set_border_color(UI_BLACK)
    focus_ring.set_border_width_all(2_i64)
    focus_ring.set_corner_radius_all(0_i64)
    focus_ring.set_expand_margin_all(3.0_f64)

    slider.add_theme_stylebox_override("slider", track)
    slider.add_theme_stylebox_override("grabber_area", fill)
    slider.add_theme_stylebox_override("grabber_area_highlight", fill)
    slider.add_theme_stylebox_override("focus", focus_ring)

    if g = @slider_grabber_tex
      slider.add_theme_icon_override("grabber", g) if g.alive?
      slider.add_theme_icon_override("grabber_disabled", g) if g.alive?
    end
    if gh = @slider_grabber_hi_tex
      slider.add_theme_icon_override("grabber_highlight", gh) if gh.alive?
    end
  end

  private def style_popup_menu!(popup : Godot::PopupMenu) : Void
    return if popup.pointer.null? || !popup.alive?
    panel = make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 8.0_f64, pad_v: 6.0_f64)
    hover = make_white_box_style(bg: UI_HOVER_WHITE, border_w: 0_i64, left_border_w: 0_i64, pad_h: 8.0_f64, pad_v: 4.0_f64)

    popup.add_theme_stylebox_override("panel", panel)
    popup.add_theme_stylebox_override("hover", hover)
    popup.add_theme_color_override("font_color", UI_BLACK)
    popup.add_theme_color_override("font_hover_color", UI_BLACK)
    popup.add_theme_color_override("font_accelerator_color", UI_MUTED_BLACK)
    popup.add_theme_color_override("font_disabled_color", UI_MUTED_BLACK)

    if chk = @popup_checked_tex
      popup.add_theme_icon_override("checked", chk) if chk.alive?
      popup.add_theme_icon_override("radio_checked", chk) if chk.alive?
    end
    if unchk = @popup_unchecked_tex
      popup.add_theme_icon_override("unchecked", unchk) if unchk.alive?
      popup.add_theme_icon_override("radio_unchecked", unchk) if unchk.alive?
    end
  end

  private def style_v_scrollbar!(bar : Godot::VScrollBar) : Void
    return if bar.pointer.null? || !bar.alive?
    scroll_bg = make_white_box_style(bg: UI_WHITE, border_w: 1_i64, left_border_w: 1_i64, pad_h: 3.0_f64, pad_v: 0.0_f64)
    grab = Godot.create(Godot::StyleBoxFlat)
    grab.set_bg_color(UI_BLACK)
    grab.set_corner_radius_all(0_i64)
    bar.add_theme_stylebox_override("scroll", scroll_bg)
    bar.add_theme_stylebox_override("grabber", grab)
    bar.add_theme_stylebox_override("grabber_highlight", grab)
    bar.add_theme_stylebox_override("grabber_pressed", grab)
  end

  private def ensure_custom_icons! : Void
    return if @slider_grabber_tex

    g_img = Godot::Image.create_empty(10_i64, 18_i64, false, Godot::Image::Format::FormatRgba8)
    g_img.fill(UI_BLACK)
    g_img.fill_rect(Rect2i.new(2, 2, 6, 14), UI_WHITE)
    @slider_grabber_tex = Godot::ImageTexture.create_from_image(g_img)

    gh_img = Godot::Image.create_empty(10_i64, 18_i64, false, Godot::Image::Format::FormatRgba8)
    gh_img.fill(UI_BLACK)
    gh_img.fill_rect(Rect2i.new(2, 2, 6, 14), UI_ACTIVE_WHITE)
    @slider_grabber_hi_tex = Godot::ImageTexture.create_from_image(gh_img)

    ar_img = Godot::Image.create_empty(11_i64, 7_i64, false, Godot::Image::Format::FormatRgba8)
    ar_img.fill(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 0.0_f32))
    ar_img.fill_rect(Rect2i.new(1, 1, 9, 1), UI_BLACK)
    ar_img.fill_rect(Rect2i.new(2, 2, 7, 1), UI_BLACK)
    ar_img.fill_rect(Rect2i.new(3, 3, 5, 1), UI_BLACK)
    ar_img.fill_rect(Rect2i.new(4, 4, 3, 1), UI_BLACK)
    ar_img.fill_rect(Rect2i.new(5, 5, 1, 1), UI_BLACK)
    @dropdown_arrow_tex = Godot::ImageTexture.create_from_image(ar_img)

    uchk_img = Godot::Image.create_empty(10_i64, 10_i64, false, Godot::Image::Format::FormatRgba8)
    uchk_img.fill(UI_BLACK)
    uchk_img.fill_rect(Rect2i.new(1, 1, 8, 8), UI_WHITE)
    @popup_unchecked_tex = Godot::ImageTexture.create_from_image(uchk_img)

    chk_img = Godot::Image.create_empty(10_i64, 10_i64, false, Godot::Image::Format::FormatRgba8)
    chk_img.fill(UI_BLACK)
    chk_img.fill_rect(Rect2i.new(1, 1, 8, 8), UI_WHITE)
    chk_img.fill_rect(Rect2i.new(3, 3, 4, 4), UI_BLACK)
    @popup_checked_tex = Godot::ImageTexture.create_from_image(chk_img)
  end

  private def make_white_box_style(
    bg : Color,
    border_w : Int64,
    left_border_w : Int64,
    pad_h : Float64,
    pad_v : Float64,
  ) : Godot::StyleBoxFlat
    sb = Godot.create(Godot::StyleBoxFlat)
    sb.set_bg_color(bg)
    sb.set_border_color(UI_BLACK)
    sb.set_border_width_all(border_w)
    sb.set_border_width(Godot::Side::Left, left_border_w)
    sb.set_corner_radius_all(0_i64)
    sb.set_content_margin(Godot::Side::Left, pad_h)
    sb.set_content_margin(Godot::Side::Right, pad_h)
    sb.set_content_margin(Godot::Side::Top, pad_v)
    sb.set_content_margin(Godot::Side::Bottom, pad_v)
    sb
  end

  private def safe_grab_focus(ctrl : Godot::Control?) : Bool
    return false unless c = ctrl
    return false if c.pointer.null? || !c.alive?
    return false unless c.is_inside_tree && c.is_visible_in_tree
    c.grab_focus
    true
  rescue
    false
  end

  private def has_any_menu_focus? : Bool
    return false unless alive? && is_inside_tree
    vp = get_viewport
    return false if vp.pointer.null? || !vp.alive?
    owner = vp.gui_get_focus_owner
    return false if owner.pointer.null? || !owner.alive?
    is_ancestor_of(owner)
  rescue
    false
  end

  def skip_tutorial_toggle_button : Godot::Button?
    ensure_ui_built! if alive?
    @skip_tutorial_toggle
  end

  def skip_current_tutorial_button : Godot::Button?
    ensure_ui_built! if alive?
    @skip_now_btn
  end

  private def find_opening_cutscene_controller_in_tree : OpeningCutsceneController?
    return nil unless !@pointer.null? && alive?
    cur : Godot::Node? = get_parent
    while cur && !cur.pointer.null? && cur.alive?
      if ctrl = cur.get_node_or_null("OpeningCutsceneController").try(&.godot_as?(OpeningCutsceneController))
        return ctrl if ctrl.alive?
      end
      if (ws = cur.get_node_or_null("WorldScene")) && !ws.pointer.null? && ws.alive?
        if ctrl2 = ws.get_node_or_null("OpeningCutsceneController").try(&.godot_as?(OpeningCutsceneController))
          return ctrl2 if ctrl2.alive?
        end
      end
      cur = cur.get_parent
    end
    if is_inside_tree && (t = get_tree) && !t.pointer.null? && t.alive?
      if (cs = t.get_current_scene) && !cs.pointer.null? && cs.alive?
        found = cs.find_children("*", "OpeningCutsceneController", true, false)
        if found.size > 0
          if c = found[0].godot_as?(OpeningCutsceneController)
            return c if c.alive?
          end
        end
      end
    end
    nil
  rescue
    nil
  end

  private def active_opening_tutorial_in_tree? : Bool
    find_opening_cutscene_controller_in_tree.try(&.active?) || false
  end

  private def skip_active_tutorial_in_tree! : Bool
    if ctrl = find_opening_cutscene_controller_in_tree
      if ctrl.active?
        return ctrl.skip_cutscene!(ctrl.get_parent)
      end
    end
    false
  end

  private def mark_overlay_input_handled! : Void
    return unless alive? && is_inside_tree
    vp = get_viewport
    if !vp.pointer.null? && vp.alive?
      vp.set_input_as_handled
    end
  rescue
  end
end
