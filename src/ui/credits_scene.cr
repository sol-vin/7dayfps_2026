require "../core/input_bindings"

# Simple upward-scrolling Credits screen (`res://scenes/credits.tscn`) with an
# end-of-credits flash into a "Thanks for playing!" final screen showcasing
# clickable Steam capsule links for Solo Oasis: Unlimited Places and Disinherited.
#
# Works both standalone (returning to `@main_menu_scene_path` when dismissed)
# and mounted inside `MainMenuScene` (`@standalone_scene_change = false`, emitting `credits_closed`).
node CreditsScene < Control do
  DEFAULT_CREDITS_TEXT = "[b]CREDITS[/b]\n\n[b]sol.vin[/b]\nProgramming\nPotion Orb VA\n\n[b]null[/b]\nArt\nConcept\n\n[b]Lighthoof Dryden[/b]\nWizard VA\n\n[b]Rek U[/b]\nDemon Orb VA\n\n[b]Vindsvept[/b]\nMusic"

  THANKS_HEADING_TEXT = "Thanks for playing!"
  OTHER_GAMES_TEXT    = "Check out our other games"

  SOLO_OASIS_TITLE     = "Solo Oasis: Unlimited Places"
  SOLO_OASIS_STEAM_URL = "https://store.steampowered.com/app/4903000/Solo_Oasis__Unlimited_Places/"
  SOLO_OASIS_ART_PATH  = "res://textures/credits/solo_oasis.jpg"

  DISINHERITED_TITLE     = "Disinherited"
  DISINHERITED_STEAM_URL = "https://store.steampowered.com/app/2935710/Disinherited/"
  DISINHERITED_ART_PATH  = "res://textures/credits/disinherited.jpg"

  FLASH_PEAK_ALPHA   = 0.90_f32
  FLASH_DURATION_SEC = 0.45_f32

  @[Export(range: 10.0_f32..400.0_f32, step: 1.0_f32)]
  property scroll_speed : Float32 = 65.0_f32

  @[Export(range: 1.0_f32..8.0_f32, step: 0.25_f32)]
  property fast_forward_multiplier : Float32 = 3.0_f32

  @[Export]
  property main_menu_scene_path : String = "res://scenes/main_menu.tscn"

  @[Export]
  property standalone_scene_change : Bool = true

  # Allows automated tests to verify Steam link activation without launching an OS browser tab.
  property external_links_enabled : Bool = true

  signal credits_finished
  signal final_screen_shown
  signal credits_closed
  signal external_link_requested

  getter scroll_y : Float32 = 648.0_f32
  getter? finished : Bool = false
  getter? showing_final_screen : Bool = false
  getter flash_alpha : Float32 = 0.0_f32
  getter last_opened_url : String = ""
  getter opened_urls : Array(String) = [] of String

  @background : Godot::ColorRect? = nil
  @scroll_clip : Godot::Control? = nil
  @credits_label : Godot::RichTextLabel? = nil
  @final_screen : Godot::CenterContainer? = nil
  @thanks_label : Godot::Label? = nil
  @other_games_label : Godot::Label? = nil
  @solo_oasis_button : Godot::Button? = nil
  @solo_oasis_art : Godot::TextureRect? = nil
  @solo_oasis_caption : Godot::Label? = nil
  @disinherited_button : Godot::Button? = nil
  @disinherited_art : Godot::TextureRect? = nil
  @disinherited_caption : Godot::Label? = nil
  @back_button : Godot::Button? = nil
  @flash_overlay : Godot::ColorRect? = nil
  @closed_emitted : Bool = false
  @signals_wired : Bool = false

  def credits_label : Godot::RichTextLabel?
    ensure_nodes! if !@pointer.null? && alive? && @credits_label.nil?
    @credits_label
  end

  def back_button : Godot::Button?
    ensure_nodes! if !@pointer.null? && alive? && @back_button.nil?
    @back_button
  end

  def final_screen : Godot::CenterContainer?
    ensure_nodes! if !@pointer.null? && alive? && @final_screen.nil?
    @final_screen
  end

  def solo_oasis_button : Godot::Button?
    ensure_nodes! if !@pointer.null? && alive? && @solo_oasis_button.nil?
    @solo_oasis_button
  end

  def disinherited_button : Godot::Button?
    ensure_nodes! if !@pointer.null? && alive? && @disinherited_button.nil?
    @disinherited_button
  end

  def solo_oasis_art : Godot::TextureRect?
    ensure_nodes! if !@pointer.null? && alive? && @solo_oasis_art.nil?
    @solo_oasis_art
  end

  def disinherited_art : Godot::TextureRect?
    ensure_nodes! if !@pointer.null? && alive? && @disinherited_art.nil?
    @disinherited_art
  end

  def thanks_heading_text : String
    ensure_nodes! if !@pointer.null? && alive? && @thanks_label.nil?
    if (lbl = @thanks_label) && !lbl.pointer.null? && lbl.alive?
      return lbl.get_text
    end
    THANKS_HEADING_TEXT
  end

  def other_games_heading_text : String
    ensure_nodes! if !@pointer.null? && alive? && @other_games_label.nil?
    if (lbl = @other_games_label) && !lbl.pointer.null? && lbl.alive?
      return lbl.get_text
    end
    OTHER_GAMES_TEXT
  end

  def credits_text : String
    if (lbl = credits_label) && !lbl.pointer.null? && lbl.alive?
      return lbl.get_text
    end
    DEFAULT_CREDITS_TEXT
  end

  def parsed_credits_text : String
    if (lbl = credits_label) && !lbl.pointer.null? && lbl.alive?
      return lbl.get_parsed_text
    end
    DEFAULT_CREDITS_TEXT.gsub("[b]", "").gsub("[/b]", "")
  end

  def _ready : Void
    set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
    if !@pointer.null? && alive?
      set("layout_mode", 1_i64)
      set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    end
    ensure_nodes!
    style_controls!
    unless Godot.editor_hint?
      Godot::Input.mouse_mode = Godot::Input::MouseMode::MouseModeVisible
      reset_scroll!
      if (btn = @back_button) && !btn.pointer.null? && btn.alive? && btn.is_inside_tree
        btn.grab_focus rescue nil
      end
    end
    set_process(!Godot.editor_hint?)
    set_process_unhandled_input(!Godot.editor_hint?)
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0_f32
    clamped_dt = dt.clamp(0.0_f32, 0.10_f32)

    if !@finished
      step_scroll!(clamped_dt, fast_forward: fast_forward_held?)
    elsif @flash_alpha > 0.0_f32
      step_flash!(clamped_dt)
    end
  end

  def _unhandled_input(event : Godot::InputEvent) : Void
    return if Godot.editor_hint?
    return unless InputBindings.pin_event!(event)

    if is_cancel_event?(event)
      mark_input_handled!
      close_credits!
    end
  end

  def reset_scroll!(viewport_size : Vector2 = current_viewport_size) : Void
    @finished = false
    @showing_final_screen = false
    @flash_alpha = 0.0_f32
    @closed_emitted = false
    @scroll_y = viewport_size.y + 24.0_f32

    if (clip = @scroll_clip) && !clip.pointer.null? && clip.alive?
      clip.set_visible(true)
    end
    if (fs = @final_screen) && !fs.pointer.null? && fs.alive?
      fs.set_visible(false)
    end
    apply_flash_visual!
    apply_scroll_position!(viewport_size)
  end

  def content_height : Float32
    if (lbl = @credits_label) && !lbl.pointer.null? && lbl.alive?
      ch = lbl.get_content_height.to_f32
      min_h = lbl.get_combined_minimum_size.y
      cur_h = lbl.get_size.y
      h = Math.max(ch, Math.max(min_h, cur_h))
      return h if h > 16.0_f32
    end
    460.0_f32
  end

  def step_scroll!(
    dt : Float32,
    fast_forward : Bool = false,
    viewport_size : Vector2 = current_viewport_size,
  ) : Bool
    return true if @finished
    return false if dt <= 0.0_f32

    mult = fast_forward ? Math.max(@fast_forward_multiplier, 1.0_f32) : 1.0_f32
    spd = Math.max(@scroll_speed, 5.0_f32) * mult
    @scroll_y -= spd * dt
    apply_scroll_position!(viewport_size)

    if @scroll_y + content_height < -32.0_f32
      show_final_screen!(with_flash: true)
      return true
    end

    false
  end

  def show_final_screen!(with_flash : Bool = true) : Void
    already_showing = @showing_final_screen
    @finished = true
    @showing_final_screen = true
    @flash_alpha = with_flash ? FLASH_PEAK_ALPHA : 0.0_f32

    if !@pointer.null? && alive?
      ensure_nodes!
      if (clip = @scroll_clip) && !clip.pointer.null? && clip.alive?
        clip.set_visible(false)
      end
      if (fs = @final_screen) && !fs.pointer.null? && fs.alive?
        fs.set_visible(true)
      end
      apply_flash_visual!

      if !already_showing
        emit(credits_finished)
        emit(final_screen_shown)
      end
    end
  end

  def step_flash!(dt : Float32) : Float32
    return @flash_alpha if dt <= 0.0_f32 || @flash_alpha <= 0.0_f32
    decay_rate = FLASH_PEAK_ALPHA / Math.max(FLASH_DURATION_SEC, 0.05_f32)
    @flash_alpha = Math.max(0.0_f32, @flash_alpha - decay_rate * dt)
    apply_flash_visual!
    @flash_alpha
  end

  def open_game_url!(url : String) : Bool
    clean = url.strip
    return false if clean.empty?
    @last_opened_url = clean
    @opened_urls << clean

    if !@pointer.null? && alive?
      emit(external_link_requested)
      if @external_links_enabled && !Godot.editor_hint?
        Godot::OS.shell_open(clean)
      end
    end
    true
  end

  def close_credits! : Void
    return if @closed_emitted
    @closed_emitted = true
    @finished = true

    if !@pointer.null? && alive?
      emit(credits_closed)
      if @standalone_scene_change && is_inside_tree && !Godot.editor_hint? && !@main_menu_scene_path.strip.empty?
        tree = get_tree
        if !tree.pointer.null? && tree.alive?
          tree.set_pause(false)
          tree.change_scene_to_file(@main_menu_scene_path.strip)
        end
      end
    end
  end

  private def apply_flash_visual! : Void
    return if @pointer.null? || !alive?
    if (fo = @flash_overlay) && !fo.pointer.null? && fo.alive?
      vis = @flash_alpha > 0.005_f32
      fo.set_visible(vis)
      fo.set_color(Color.new(1.0_f32, 1.0_f32, 1.0_f32, vis ? @flash_alpha : 0.0_f32))
    end
  end

  private def apply_scroll_position!(viewport_size : Vector2) : Void
    return if @pointer.null? || !alive?
    if (lbl = @credits_label) && !lbl.pointer.null? && lbl.alive?
      ch = lbl.get_content_height.to_f32
      min_h = lbl.get_combined_minimum_size.y
      h = Math.max(Math.max(ch, min_h), 360.0_f32)
      lbl.set_size(Vector2.new(viewport_size.x, h))
      lbl.set_position(Vector2.new(0.0_f32, @scroll_y))
    end
  end

  private def current_viewport_size : Vector2
    if !@pointer.null? && alive? && is_inside_tree
      if vp = (get_viewport rescue nil)
        if !vp.pointer.null? && vp.alive?
          sz = vp.get_visible_rect.size
          return sz if sz.x >= 100.0_f32 && sz.y >= 100.0_f32
        end
      end
    end
    Vector2.new(1152.0_f32, 648.0_f32)
  end

  private def fast_forward_held? : Bool
    return false unless Godot::Bridge.init_done?
    Godot::Input.is_physical_key_pressed(Godot::Key::Space) ||
      Godot::Input.is_physical_key_pressed(Godot::Key::Enter) ||
      Godot::Input.is_physical_key_pressed(Godot::Key::Down) ||
      (Godot::InputMap.has_action?("ui_accept") && Godot::Input.is_action_pressed("ui_accept")) ||
      (Godot::InputMap.has_action?("ui_down") && Godot::Input.is_action_pressed("ui_down"))
  rescue
    false
  end

  private def is_cancel_event?(event : Godot::InputEvent) : Bool
    if Godot::InputMap.has_action?("pause_menu") && event.is_action_pressed("pause_menu", false, false)
      return true
    end
    if Godot::InputMap.has_action?("ui_cancel") && event.is_action_pressed("ui_cancel", false, false)
      return true
    end
    if InputBindings.is_joypad_button_press?(event, Godot::JoyButton::B) ||
       InputBindings.is_joypad_button_press?(event, Godot::JoyButton::Start)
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

  private def load_capsule_texture(res_path : String) : Godot::Texture2D?
    if Godot::ResourceLoader.exists(res_path, "")
      if tex = Godot::ResourceLoader.load(res_path, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Texture2D))
        return tex
      end
    end
    if Godot::FileAccess.file_exists(res_path)
      img = Godot::Image.load_from_file(res_path)
      if !img.pointer.null? && img.alive? && img.get_width > 0_i64
        return Godot::ImageTexture.create_from_image(img)
      end
    end
    nil
  rescue
    nil
  end

  private def ensure_nodes! : Void
    return if @pointer.null? || !alive?

    bg = get_node_or_null("Background").try(&.godot_as?(Godot::ColorRect))
    if bg.nil?
      created_bg = Godot.create(Godot::ColorRect)
      created_bg.set_name("Background")
      created_bg.set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect, true)
      created_bg.set_color(Color.new(0.04_f32, 0.04_f32, 0.05_f32, 0.94_f32))
      created_bg.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterStop)
      add_child(created_bg)
      bg = created_bg
    end
    @background = bg

    clip = get_node_or_null("ScrollClip").try(&.godot_as?(Godot::Control))
    if clip.nil?
      created_clip = Godot.create(Godot::Control)
      created_clip.set_name("ScrollClip")
      created_clip.set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect, true)
      created_clip.set_clip_contents(true)
      created_clip.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      add_child(created_clip)
      clip = created_clip
    end
    @scroll_clip = clip

    lbl = clip.not_nil!.get_node_or_null("CreditsText").try(&.godot_as?(Godot::RichTextLabel))
    if lbl.nil?
      created_lbl = Godot.create(Godot::RichTextLabel)
      created_lbl.set_name("CreditsText")
      created_lbl.set_use_bbcode(true)
      created_lbl.set_fit_content(true)
      created_lbl.set_scroll_active(false)
      created_lbl.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      created_lbl.set_autowrap_mode(Godot::TextServer::AutowrapMode::AutowrapWordSmart)
      created_lbl.set_horizontal_alignment(Godot::HorizontalAlignment::Center)
      created_lbl.add_theme_font_size_override("normal_font_size", 24_i64)
      created_lbl.add_theme_font_size_override("bold_font_size", 24_i64)
      created_lbl.add_theme_font_size_override("italics_font_size", 24_i64)
      created_lbl.add_theme_font_size_override("bold_italics_font_size", 24_i64)
      created_lbl.add_theme_constant_override("line_separation", 4_i64)
      created_lbl.add_theme_color_override("default_color", Color.new(0.96_f32, 0.96_f32, 0.96_f32, 1.0_f32))
      created_lbl.set_text(DEFAULT_CREDITS_TEXT)
      clip.not_nil!.add_child(created_lbl)
      lbl = created_lbl
    end
    @credits_label = lbl

    ensure_final_screen_nodes!

    btn = get_node_or_null("BackButton").try(&.godot_as?(Godot::Button))
    if btn.nil?
      created_btn = Godot.create(Godot::Button)
      created_btn.set_name("BackButton")
      created_btn.set_text("Back")
      created_btn.set("layout_mode", 1_i64)
      created_btn.set_anchor(0_i64, 0.0_f64, false, false)
      created_btn.set_anchor(1_i64, 1.0_f64, false, false)
      created_btn.set_anchor(2_i64, 0.0_f64, false, false)
      created_btn.set_anchor(3_i64, 1.0_f64, false, false)
      created_btn.set_offset(0_i64, 52.0_f64)
      created_btn.set_offset(1_i64, -88.0_f64)
      created_btn.set_offset(2_i64, 196.0_f64)
      created_btn.set_offset(3_i64, -44.0_f64)
      add_child(created_btn)
      btn = created_btn
    end
    @back_button = btn

    flash = get_node_or_null("FlashOverlay").try(&.godot_as?(Godot::ColorRect))
    if flash.nil?
      created_flash = Godot.create(Godot::ColorRect)
      created_flash.set_name("FlashOverlay")
      created_flash.set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect, true)
      created_flash.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      created_flash.set_color(Color.new(1.0_f32, 1.0_f32, 1.0_f32, 0.0_f32))
      created_flash.set_visible(false)
      add_child(created_flash)
      flash = created_flash
    end
    @flash_overlay = flash

    wire_signals_once!
  end

  private def ensure_final_screen_nodes! : Void
    fs = get_node_or_null("FinalScreen").try(&.godot_as?(Godot::CenterContainer))
    if fs.nil?
      created_fs = Godot.create(Godot::CenterContainer)
      created_fs.set_name("FinalScreen")
      created_fs.set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect, true)
      created_fs.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterPass)
      created_fs.set_visible(false)
      add_child(created_fs)
      fs = created_fs
    end
    @final_screen = fs
    fs_node = fs.not_nil!

    vbox = fs_node.get_node_or_null("FinalVBox").try(&.godot_as?(Godot::VBoxContainer))
    if vbox.nil?
      created_vb = Godot.create(Godot::VBoxContainer)
      created_vb.set_name("FinalVBox")
      created_vb.add_theme_constant_override("separation", 16_i64)
      created_vb.set_alignment(Godot::BoxContainer::AlignmentMode::AlignmentCenter)
      fs_node.add_child(created_vb)
      vbox = created_vb
    end
    vb = vbox.not_nil!

    thanks = vb.get_node_or_null("ThanksLabel").try(&.godot_as?(Godot::Label))
    if thanks.nil?
      created_thanks = Godot.create(Godot::Label)
      created_thanks.set_name("ThanksLabel")
      created_thanks.set_text(THANKS_HEADING_TEXT)
      created_thanks.set_horizontal_alignment(Godot::HorizontalAlignment::Center)
      created_thanks.add_theme_font_size_override("font_size", 42_i64)
      created_thanks.add_theme_color_override("font_color", Color.new(0.98_f32, 0.98_f32, 0.98_f32, 1.0_f32))
      vb.add_child(created_thanks)
      thanks = created_thanks
    end
    @thanks_label = thanks

    other = vb.get_node_or_null("OtherGamesLabel").try(&.godot_as?(Godot::Label))
    if other.nil?
      created_other = Godot.create(Godot::Label)
      created_other.set_name("OtherGamesLabel")
      created_other.set_text(OTHER_GAMES_TEXT)
      created_other.set_horizontal_alignment(Godot::HorizontalAlignment::Center)
      created_other.add_theme_font_size_override("font_size", 22_i64)
      created_other.add_theme_color_override("font_color", Color.new(0.80_f32, 0.82_f32, 0.86_f32, 1.0_f32))
      vb.add_child(created_other)
      other = created_other
    end
    @other_games_label = other

    if vb.get_node_or_null("Spacer").nil?
      sp = Godot.create(Godot::Control)
      sp.set_name("Spacer")
      sp.set_custom_minimum_size(Vector2.new(0.0_f32, 8.0_f32))
      sp.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      vb.add_child(sp)
    end

    row = vb.get_node_or_null("GamesRow").try(&.godot_as?(Godot::HBoxContainer))
    if row.nil?
      created_row = Godot.create(Godot::HBoxContainer)
      created_row.set_name("GamesRow")
      created_row.add_theme_constant_override("separation", 36_i64)
      created_row.set_alignment(Godot::BoxContainer::AlignmentMode::AlignmentCenter)
      vb.add_child(created_row)
      row = created_row
    end
    games_row = row.not_nil!

    s_btn, s_art, s_cap = ensure_game_card!(
      games_row,
      "SoloOasisCard",
      "SoloOasisButton",
      "SoloOasisCaption",
      SOLO_OASIS_TITLE,
      SOLO_OASIS_ART_PATH
    )
    @solo_oasis_button = s_btn
    @solo_oasis_art = s_art
    @solo_oasis_caption = s_cap

    d_btn, d_art, d_cap = ensure_game_card!(
      games_row,
      "DisinheritedCard",
      "DisinheritedButton",
      "DisinheritedCaption",
      DISINHERITED_TITLE,
      DISINHERITED_ART_PATH
    )
    @disinherited_button = d_btn
    @disinherited_art = d_art
    @disinherited_caption = d_cap
  end

  private def ensure_game_card!(
    parent_row : Godot::HBoxContainer,
    card_name : String,
    btn_name : String,
    cap_name : String,
    title : String,
    art_path : String,
  ) : {Godot::Button, Godot::TextureRect, Godot::Label}
    card = parent_row.get_node_or_null(card_name).try(&.godot_as?(Godot::VBoxContainer))
    if card.nil?
      created_card = Godot.create(Godot::VBoxContainer)
      created_card.set_name(card_name)
      created_card.add_theme_constant_override("separation", 10_i64)
      created_card.set_alignment(Godot::BoxContainer::AlignmentMode::AlignmentCenter)
      parent_row.add_child(created_card)
      card = created_card
    end
    c = card.not_nil!

    btn = c.get_node_or_null(btn_name).try(&.godot_as?(Godot::Button))
    if btn.nil?
      created_btn = Godot.create(Godot::Button)
      created_btn.set_name(btn_name)
      created_btn.set_text("")
      created_btn.set_custom_minimum_size(Vector2.new(428.0_f32, 204.0_f32))
      created_btn.set_default_cursor_shape(Godot::Control::CursorShape::CursorPointingHand)
      created_btn.set_tooltip_text("Open #{title} on Steam")
      c.add_child(created_btn)
      btn = created_btn
    end
    b = btn.not_nil!
    b.set_default_cursor_shape(Godot::Control::CursorShape::CursorPointingHand)

    art = b.get_node_or_null("Art").try(&.godot_as?(Godot::TextureRect))
    if art.nil?
      created_art = Godot.create(Godot::TextureRect)
      created_art.set_name("Art")
      created_art.set("layout_mode", 1_i64)
      created_art.set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect, true)
      created_art.set_offset(0_i64, 4.0_f64)
      created_art.set_offset(1_i64, 4.0_f64)
      created_art.set_offset(2_i64, -4.0_f64)
      created_art.set_offset(3_i64, -4.0_f64)
      created_art.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      created_art.set_expand_mode(Godot::TextureRect::ExpandMode::ExpandIgnoreSize)
      created_art.set_stretch_mode(Godot::TextureRect::StretchMode::StretchKeepAspectCentered)
      b.add_child(created_art)
      art = created_art
    end
    a = art.not_nil!
    existing_tex = (a.get_texture rescue nil)
    if existing_tex.nil? || existing_tex.not_nil!.pointer.null?
      if loaded = load_capsule_texture(art_path)
        a.set_texture(loaded)
      end
    end

    cap = c.get_node_or_null(cap_name).try(&.godot_as?(Godot::Label))
    if cap.nil?
      created_cap = Godot.create(Godot::Label)
      created_cap.set_name(cap_name)
      created_cap.set_text(title)
      created_cap.set_horizontal_alignment(Godot::HorizontalAlignment::Center)
      created_cap.add_theme_font_size_override("font_size", 15_i64)
      created_cap.add_theme_color_override("font_color", Color.new(0.84_f32, 0.86_f32, 0.90_f32, 1.0_f32))
      c.add_child(created_cap)
      cap = created_cap
    end

    {b, a, cap.not_nil!}
  end

  private def wire_signals_once! : Void
    return if @signals_wired
    @signals_wired = true

    if (b = @back_button) && !b.pointer.null? && b.alive?
      b.pressed.connect { close_credits! }
    end

    if (sb = @solo_oasis_button) && !sb.pointer.null? && sb.alive?
      sb.pressed.connect { open_game_url!(SOLO_OASIS_STEAM_URL) }
      sb.mouse_entered.connect { set_card_highlight!(@solo_oasis_art, @solo_oasis_caption, true) }
      sb.mouse_exited.connect { set_card_highlight!(@solo_oasis_art, @solo_oasis_caption, false) }
      sb.focus_entered.connect { set_card_highlight!(@solo_oasis_art, @solo_oasis_caption, true) }
      sb.focus_exited.connect { set_card_highlight!(@solo_oasis_art, @solo_oasis_caption, false) }
    end

    if (db = @disinherited_button) && !db.pointer.null? && db.alive?
      db.pressed.connect { open_game_url!(DISINHERITED_STEAM_URL) }
      db.mouse_entered.connect { set_card_highlight!(@disinherited_art, @disinherited_caption, true) }
      db.mouse_exited.connect { set_card_highlight!(@disinherited_art, @disinherited_caption, false) }
      db.focus_entered.connect { set_card_highlight!(@disinherited_art, @disinherited_caption, true) }
      db.focus_exited.connect { set_card_highlight!(@disinherited_art, @disinherited_caption, false) }
    end
  end

  private def set_card_highlight!(art_opt : Godot::TextureRect?, cap_opt : Godot::Label?, highlighted : Bool) : Void
    if (art = art_opt) && !art.pointer.null? && art.alive?
      art.set_modulate(
        highlighted ? Color.new(1.06_f32, 1.06_f32, 1.06_f32, 1.0_f32) : Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
      )
    end
    if (cap = cap_opt) && !cap.pointer.null? && cap.alive?
      cap.add_theme_color_override(
        "font_color",
        highlighted ? Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32) : Color.new(0.84_f32, 0.86_f32, 0.90_f32, 1.0_f32)
      )
    end
  end

  private def style_controls! : Void
    style_back_button!
    style_game_card_button!(@solo_oasis_button)
    style_game_card_button!(@disinherited_button)
  end

  private def style_game_card_button!(btn_opt : Godot::Button?) : Void
    return unless (btn = btn_opt) && !btn.pointer.null? && btn.alive?
    dark_bg = Color.new(0.08_f32, 0.08_f32, 0.10_f32, 1.0_f32)
    hover_bg = Color.new(0.16_f32, 0.16_f32, 0.20_f32, 1.0_f32)
    press_bg = Color.new(0.05_f32, 0.05_f32, 0.06_f32, 1.0_f32)
    idle_border = Color.new(0.76_f32, 0.78_f32, 0.82_f32, 0.92_f32)
    bright_border = Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)

    btn.add_theme_stylebox_override("normal", make_card_box(dark_bg, idle_border, 2_i64))
    btn.add_theme_stylebox_override("hover", make_card_box(hover_bg, bright_border, 3_i64))
    btn.add_theme_stylebox_override("focus", make_card_box(hover_bg, bright_border, 3_i64))
    btn.add_theme_stylebox_override("pressed", make_card_box(press_bg, bright_border, 3_i64))
  end

  private def style_back_button! : Void
    return unless (btn = @back_button) && !btn.pointer.null? && btn.alive?
    white = Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
    hover_w = Color.new(0.93_f32, 0.93_f32, 0.93_f32, 1.0_f32)
    active_w = Color.new(0.87_f32, 0.87_f32, 0.87_f32, 1.0_f32)
    black = Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32)

    btn.add_theme_font_size_override("font_size", 16_i64)
    btn.add_theme_color_override("font_color", black)
    btn.add_theme_color_override("font_hover_color", black)
    btn.add_theme_color_override("font_pressed_color", black)
    btn.add_theme_color_override("font_focus_color", black)

    btn.add_theme_stylebox_override("normal", make_box(white, 1_i64, 1_i64))
    btn.add_theme_stylebox_override("hover", make_box(hover_w, 1_i64, 3_i64))
    btn.add_theme_stylebox_override("focus", make_box(hover_w, 2_i64, 4_i64))
    btn.add_theme_stylebox_override("pressed", make_box(active_w, 1_i64, 3_i64))
  end

  private def make_card_box(bg : Color, border : Color, border_w : Int64) : Godot::StyleBoxFlat
    sb = Godot.create(Godot::StyleBoxFlat)
    sb.set_bg_color(bg)
    sb.set_border_color(border)
    sb.set_border_width_all(border_w)
    sb.set_corner_radius_all(0_i64)
    sb
  end

  private def make_box(bg : Color, border_w : Int64, left_w : Int64) : Godot::StyleBoxFlat
    sb = Godot.create(Godot::StyleBoxFlat)
    sb.set_bg_color(bg)
    sb.set_border_color(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32))
    sb.set_border_width_all(border_w)
    sb.set_border_width(Godot::Side::Left, left_w)
    sb.set_corner_radius_all(0_i64)
    sb.set_content_margin(Godot::Side::Left, 16.0_f64)
    sb.set_content_margin(Godot::Side::Right, 16.0_f64)
    sb.set_content_margin(Godot::Side::Top, 8.0_f64)
    sb.set_content_margin(Godot::Side::Bottom, 8.0_f64)
    sb
  end

  private def mark_input_handled! : Void
    return unless !@pointer.null? && alive? && is_inside_tree
    vp = get_viewport
    if !vp.pointer.null? && vp.alive?
      vp.set_input_as_handled
    end
  rescue
  end
end
