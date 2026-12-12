# Persistent player & presentation settings store (`user://settings.cfg`) for 7dayfps_2026.
#
# Manages:
# - Display: Fullscreen, Windowed Resolution presets, Render Scale, VSync
# - Audio: Master, Music, and SFX volume sliders backed by `Godot::AudioServer` buses
# - Camera & Comfort: Mouse Sensitivity, Invert Mouse Y, Field of View (FOV), and View Bob
# - Controls: Controller Sensitivity, Invert Controller Y, and custom KBM / Controller bindings
module GameSettings
  extend self

  MASTER_BUS = "Master"
  MUSIC_BUS  = "Music"
  SFX_BUS    = "SFX"

  CUSTOM_BUSES = {MUSIC_BUS, SFX_BUS}

  SETTINGS_USER_URI     = "user://settings.cfg"
  GAME_FONT_PATH        = "res://fonts/NovaCut-Regular.ttf"
  GAME_THEME_PATH       = "res://resources/game_theme.tres"
  AUDIO_BUS_LAYOUT_PATH = "res://default_bus_layout.tres"

  @@cached_game_font : Godot::Font? = nil
  @@font_hook_registered : Bool = false

  def game_font : Godot::Font?
    return nil unless Godot::Bridge.init_done?
    unless @@font_hook_registered
      @@font_hook_registered = true
      Godot::Bridge.register_shutdown_callback do
        @@cached_game_font = nil
      end
    end
    if (f = @@cached_game_font) && !f.pointer.null? && f.alive?
      return f
    end
    if Godot::ResourceLoader.exists(GAME_FONT_PATH)
      res = Godot::ResourceLoader.load(GAME_FONT_PATH)
      if !res.pointer.null?
        if loaded = res.godot_as?(Godot::Font)
          @@cached_game_font = loaded
          return loaded
        end
      end
    end
    nil
  end

  struct ResolutionPreset
    getter width : Int32
    getter height : Int32
    getter label : String

    def initialize(@width : Int32, @height : Int32, @label : String)
    end
  end

  RESOLUTIONS = [
    ResolutionPreset.new(1280, 720, "1280 x 720"),
    ResolutionPreset.new(1600, 900, "1600 x 900"),
    ResolutionPreset.new(1920, 1080, "1920 x 1080"),
    ResolutionPreset.new(2560, 1440, "2560 x 1440"),
    ResolutionPreset.new(3840, 2160, "3840 x 2160"),
  ]

  RENDER_SCALES = [
    0.50_f32,
    0.75_f32,
    1.00_f32,
  ]

  RENDER_SCALE_LABELS = [
    "50% (Fast)",
    "75% (Balanced)",
    "100% (Native)",
  ]

  DEFAULT_FULLSCREEN             = false
  DEFAULT_RESOLUTION_INDEX       = 2
  DEFAULT_VSYNC                  = true
  DEFAULT_RENDER_SCALE           = 1.00_f32
  DEFAULT_MASTER_VOLUME          = 1.0_f32
  DEFAULT_MUSIC_VOLUME           = 1.0_f32
  DEFAULT_SFX_VOLUME             = 1.0_f32
  DEFAULT_MOUSE_SENSITIVITY      = 2.5_f32
  DEFAULT_INVERT_MOUSE_Y         = false
  DEFAULT_FOV                    = 90.0_f32
  DEFAULT_VIEW_BOB               = true
  DEFAULT_CONTROLLER_SENSITIVITY = 2.4_f32
  DEFAULT_INVERT_CONTROLLER_Y    = false
  DEFAULT_SKIP_TUTORIAL          = false

  DEFAULT_BOB_AMOUNT = 0.01_f32
  DEFAULT_TILT_ANGLE = 1.5_f32

  @@fullscreen : Bool = DEFAULT_FULLSCREEN
  @@resolution_index : Int32 = DEFAULT_RESOLUTION_INDEX
  @@vsync : Bool = DEFAULT_VSYNC
  @@render_scale : Float32 = DEFAULT_RENDER_SCALE
  @@window_resize_hooked : Bool = false

  @@master_volume : Float32 = DEFAULT_MASTER_VOLUME
  @@music_volume : Float32 = DEFAULT_MUSIC_VOLUME
  @@sfx_volume : Float32 = DEFAULT_SFX_VOLUME

  @@mouse_sensitivity : Float32 = DEFAULT_MOUSE_SENSITIVITY
  @@invert_mouse_y : Bool = DEFAULT_INVERT_MOUSE_Y
  @@fov : Float32 = DEFAULT_FOV
  @@view_bob : Bool = DEFAULT_VIEW_BOB

  @@controller_sensitivity : Float32 = DEFAULT_CONTROLLER_SENSITIVITY
  @@invert_controller_y : Bool = DEFAULT_INVERT_CONTROLLER_Y
  @@skip_tutorial : Bool = DEFAULT_SKIP_TUTORIAL

  @@initialized : Bool = false
  @@loaded_from_disk : Bool = false
  @@persistence_enabled : Bool = true

  @@master_bus_idx : Int64 = -1_i64
  @@music_bus_idx : Int64 = -1_i64
  @@sfx_bus_idx : Int64 = -1_i64

  @@applied_master_vol : Float32 = -1.0_f32
  @@applied_music_vol : Float32 = -1.0_f32
  @@applied_sfx_vol : Float32 = -1.0_f32

  @@cached_player : SUCC? = nil

  def persistence_enabled? : Bool
    @@persistence_enabled
  end

  def persistence_enabled=(val : Bool) : Bool
    @@persistence_enabled = val
  end

  def initialized? : Bool
    @@initialized
  end

  def loaded_from_disk? : Bool
    @@loaded_from_disk
  end

  def fullscreen : Bool
    @@fullscreen
  end

  def fullscreen=(val : Bool) : Bool
    @@fullscreen = val
  end

  def resolution_index : Int32
    @@resolution_index.clamp(0, RESOLUTIONS.size - 1)
  end

  def resolution_index=(val : Int32) : Int32
    @@resolution_index = val.clamp(0, RESOLUTIONS.size - 1)
  end

  def current_resolution : ResolutionPreset
    RESOLUTIONS[resolution_index]
  end

  def vsync : Bool
    @@vsync
  end

  def vsync=(val : Bool) : Bool
    @@vsync = val
  end

  def mobile_platform? : Bool
    {% if flag?(:android) %}
      true
    {% else %}
      false
    {% end %}
  end

  def render_scale : Float32
    @@render_scale
  end

  def render_scale=(val : Float32) : Float32
    @@render_scale = val.clamp(0.25_f32, 1.0_f32)
  end

  def render_scale_index : Int32
    best_idx = RENDER_SCALES.size - 1
    best_dist = Float32::MAX
    RENDER_SCALES.each_with_index do |sc, idx|
      dist = (sc - @@render_scale).abs
      if dist < best_dist
        best_dist = dist
        best_idx = idx
      end
    end
    best_idx
  end

  def render_scale_index=(idx : Int32) : Int32
    clamped = idx.clamp(0, RENDER_SCALES.size - 1)
    @@render_scale = RENDER_SCALES[clamped]
    clamped
  end

  def master_volume : Float32
    @@master_volume
  end

  def master_volume=(val : Float32) : Float32
    @@master_volume = val.clamp(0.0_f32, 1.0_f32)
  end

  def music_volume : Float32
    @@music_volume
  end

  def music_volume=(val : Float32) : Float32
    @@music_volume = val.clamp(0.0_f32, 1.0_f32)
  end

  def sfx_volume : Float32
    @@sfx_volume
  end

  def sfx_volume=(val : Float32) : Float32
    @@sfx_volume = val.clamp(0.0_f32, 1.0_f32)
  end

  def mouse_sensitivity : Float32
    @@mouse_sensitivity
  end

  def mouse_sensitivity=(val : Float32) : Float32
    @@mouse_sensitivity = val.clamp(0.2_f32, 6.0_f32)
  end

  def invert_mouse_y : Bool
    @@invert_mouse_y
  end

  def invert_mouse_y=(val : Bool) : Bool
    @@invert_mouse_y = val
  end

  def fov : Float32
    @@fov
  end

  def fov=(val : Float32) : Float32
    @@fov = val.clamp(70.0_f32, 110.0_f32)
  end

  def view_bob : Bool
    @@view_bob
  end

  def view_bob=(val : Bool) : Bool
    @@view_bob = val
  end

  def controller_sensitivity : Float32
    @@controller_sensitivity
  end

  def controller_sensitivity=(val : Float32) : Float32
    @@controller_sensitivity = val.clamp(0.2_f32, 6.0_f32)
  end

  def invert_controller_y : Bool
    @@invert_controller_y
  end

  def invert_controller_y=(val : Bool) : Bool
    @@invert_controller_y = val
  end

  def skip_tutorial : Bool
    @@skip_tutorial
  end

  def skip_tutorial=(val : Bool) : Bool
    @@skip_tutorial = val
  end

  def clear_cached_player! : Void
    @@cached_player = nil
  end

  # Resets Controls-tab settings and custom key/button bindings back to factory defaults.
  def reset_controls_defaults! : Void
    @@controller_sensitivity = DEFAULT_CONTROLLER_SENSITIVITY
    @@invert_controller_y = DEFAULT_INVERT_CONTROLLER_Y
    @@skip_tutorial = DEFAULT_SKIP_TUTORIAL
    InputBindings.reset_default_bindings!
  end

  # Resets all in-memory settings and custom bindings back to factory defaults.
  def reset_defaults! : Void
    @@fullscreen = DEFAULT_FULLSCREEN
    @@resolution_index = DEFAULT_RESOLUTION_INDEX
    @@vsync = DEFAULT_VSYNC
    @@render_scale = DEFAULT_RENDER_SCALE
    @@master_volume = DEFAULT_MASTER_VOLUME
    @@music_volume = DEFAULT_MUSIC_VOLUME
    @@sfx_volume = DEFAULT_SFX_VOLUME
    @@mouse_sensitivity = DEFAULT_MOUSE_SENSITIVITY
    @@invert_mouse_y = DEFAULT_INVERT_MOUSE_Y
    @@fov = DEFAULT_FOV
    @@view_bob = DEFAULT_VIEW_BOB
    @@controller_sensitivity = DEFAULT_CONTROLLER_SENSITIVITY
    @@invert_controller_y = DEFAULT_INVERT_CONTROLLER_Y
    @@skip_tutorial = DEFAULT_SKIP_TUTORIAL
    InputBindings.reset_default_bindings!
  end

  def linear_to_db(linear : Float32) : Float32
    v = linear.clamp(0.0_f32, 1.0_f32)
    return -80.0_f32 if v <= 0.0005_f32
    (20.0_f64 * Math.log10(v.to_f64)).to_f32
  end

  def ensure_audio_buses! : Void
    return unless Godot::Bridge.init_done?

    if @@master_bus_idx >= 0 && @@music_bus_idx >= 0 && @@sfx_bus_idx >= 0 &&
       Godot::AudioServer.get_bus_count >= 3_i64
      return
    end

    CUSTOM_BUSES.each do |bus_name|
      idx = Godot::AudioServer.get_bus_index(bus_name)
      if idx < 0
        Godot::AudioServer.add_bus(-1_i64)
        new_idx = Godot::AudioServer.get_bus_count - 1_i64
        if new_idx >= 0
          Godot::AudioServer.set_bus_name(new_idx, bus_name)
          Godot::AudioServer.set_bus_send(new_idx, MASTER_BUS)
        end
      end
    end

    @@master_bus_idx = Godot::AudioServer.get_bus_index(MASTER_BUS)
    @@music_bus_idx = Godot::AudioServer.get_bus_index(MUSIC_BUS)
    @@sfx_bus_idx = Godot::AudioServer.get_bus_index(SFX_BUS)
  end

  def apply_bus_volumes!(force : Bool = false) : Void
    return unless Godot::Bridge.init_done?
    ensure_audio_buses!

    if force || (@@master_volume - @@applied_master_vol).abs > 1e-4_f32
      @@applied_master_vol = @@master_volume
      apply_bus_index_volume!(@@master_bus_idx, @@master_volume)
    end
    if force || (@@music_volume - @@applied_music_vol).abs > 1e-4_f32
      @@applied_music_vol = @@music_volume
      apply_bus_index_volume!(@@music_bus_idx, @@music_volume)
    end
    if force || (@@sfx_volume - @@applied_sfx_vol).abs > 1e-4_f32
      @@applied_sfx_vol = @@sfx_volume
      apply_bus_index_volume!(@@sfx_bus_idx, @@sfx_volume)
    end
  end

  def apply_audio!(_context : Godot::Node? = nil) : Void
    return unless Godot::Bridge.init_done?
    ensure_audio_buses!
    apply_bus_volumes!(force: true)
  end

  private def apply_bus_index_volume!(idx : Int64, linear : Float32) : Void
    return if idx < 0
    clamped = linear.clamp(0.0_f32, 1.0_f32)
    mute = clamped <= 0.0005_f32
    Godot::AudioServer.set_bus_mute(idx, mute)
    Godot::AudioServer.set_bus_volume_db(idx, linear_to_db(clamped).to_f64)
  end

  def can_mutate_os_window? : Bool
    return false unless Godot::Bridge.init_done?
    return false if Godot.editor_hint?
    drv = (Godot::DisplayServer.get_name rescue "").strip.downcase
    return false if drv.empty? || drv == "headless" || drv == "dummy"
    true
  end

  def apply_display!(resize_window : Bool = true, context : Godot::Node? = nil) : Void
    return unless can_mutate_os_window?

    begin
      vsync_mode = @@vsync ? Godot::DisplayServer::VSyncMode::VsyncEnabled : Godot::DisplayServer::VSyncMode::VsyncDisabled
      Godot::DisplayServer.window_set_vsync_mode(vsync_mode, 0_i64)
    rescue
    end

    unless Lapis.web? || mobile_platform?
      cur_mode = Godot::DisplayServer.window_get_mode(0_i64)
      is_currently_fullscreen = (cur_mode == Godot::DisplayServer::WindowMode::WindowModeFullscreen ||
                                 cur_mode == Godot::DisplayServer::WindowMode::WindowModeExclusiveFullscreen)

      if @@fullscreen
        unless is_currently_fullscreen
          Godot::DisplayServer.window_set_mode(Godot::DisplayServer::WindowMode::WindowModeFullscreen, 0_i64)
        end
      else
        if is_currently_fullscreen
          Godot::DisplayServer.window_set_mode(Godot::DisplayServer::WindowMode::WindowModeWindowed, 0_i64)
        end
        if resize_window
          preset = current_resolution
          target_sz = Godot::Vector2i.new(preset.width, preset.height)
          Godot::DisplayServer.window_set_size(target_sz, 0_i64)
          center_window_on_screen!(target_sz)
        end
      end
    end

    apply_render_scale!(context)
  end

  def apply_render_scale!(context : Godot::Node? = nil) : Void
    return unless Godot::Bridge.init_done?
    return if Godot.editor_hint?
    root_win = resolve_root_window(context)
    return unless w = root_win
    return if w.pointer.null? || !w.alive?

    unless @@window_resize_hooked
      @@window_resize_hooked = true
      begin
        w.size_changed.connect do
          GameSettings.apply_render_scale!
        end
      rescue
      end
    end

    scale = @@render_scale.clamp(0.25_f32, 1.0_f32)
    if scale < 0.999_f32
      w.set_content_scale_size(Godot::Vector2i.new(0, 0))
      w.set_content_scale_mode(Godot::Window::ContentScaleMode::ContentScaleModeViewport)
      w.set_content_scale_aspect(Godot::Window::ContentScaleAspect::ContentScaleAspectExpand)
      w.set_content_scale_factor((1.0_f32 / scale).to_f64)
    else
      w.set_content_scale_mode(Godot::Window::ContentScaleMode::ContentScaleModeDisabled)
      w.set_content_scale_factor(1.0_f64)
    end
  rescue
  end

  private def resolve_root_window(context : Godot::Node? = nil) : Godot::Window?
    if ctx = context
      if !ctx.pointer.null? && ctx.alive? && ctx.is_inside_tree
        tree = (ctx.get_tree rescue nil)
        if tree && !tree.pointer.null? && tree.alive?
          r = (tree.get_root rescue nil)
          return r if r && !r.pointer.null? && r.alive?
        end
      end
    end
    if tree = Godot.get_tree?
      if !tree.pointer.null? && tree.alive?
        r = (tree.get_root rescue nil)
        return r if r && !r.pointer.null? && r.alive?
      end
    end
    nil
  rescue
    nil
  end

  private def center_window_on_screen!(win_size : Godot::Vector2i) : Void
    screen_idx = Godot::DisplayServer.window_get_current_screen(0_i64)
    screen_pos = Godot::DisplayServer.screen_get_position(screen_idx)
    screen_sz = Godot::DisplayServer.screen_get_size(screen_idx)
    return if screen_sz.x <= 0 || screen_sz.y <= 0

    cx = screen_pos.x + Math.max(0, (screen_sz.x - win_size.x) // 2)
    cy = screen_pos.y + Math.max(24, (screen_sz.y - win_size.y) // 2)
    Godot::DisplayServer.window_set_position(Godot::Vector2i.new(cx, cy), 0_i64)
  rescue
  end

  def apply_to_player!(player : SUCC?) : Void
    return unless p = player
    return if p.pointer.null? || !p.alive?
    @@cached_player = p

    cfg = p.active_config
    cfg.mouse_sensitivity = @@mouse_sensitivity.clamp(0.2_f32, 6.0_f32)
    cfg.bob_amount = @@view_bob ? DEFAULT_BOB_AMOUNT : 0.0_f32
    cfg.tilt_angle = @@view_bob ? DEFAULT_TILT_ANGLE : 0.0_f32

    rig = p.get_node_or_null("CameraRig").try(&.godot_as?(SUCCCamera))
    if r = rig
      if r.alive?
        r.invert_mouse_y = @@invert_mouse_y
        r.controller_sensitivity = @@controller_sensitivity.clamp(0.2_f32, 6.0_f32)
        r.invert_controller_y = @@invert_controller_y
        cam = r.camera || r.get_node_or_null("Camera3D").try(&.godot_as?(Godot::Camera3D))
        if c = cam
          c.set_fov(@@fov.clamp(70.0_f32, 110.0_f32).to_f64) if c.alive?
        end
      end
    end
  end

  def apply_to_scene!(search_root : Godot::Node? = nil) : Void
    if cp = @@cached_player
      if !cp.pointer.null? && cp.alive? && cp.is_inside_tree
        apply_to_player!(cp)
        return
      end
    end

    roots = [] of Godot::Node
    if sr = search_root
      roots << sr if !sr.pointer.null? && sr.alive?
    end
    if Godot::Bridge.init_done?
      if tree = Godot.get_tree?
        if cs = (tree.get_current_scene rescue nil)
          if cs && !cs.pointer.null? && cs.alive? && !roots.any? { |n| n.pointer == cs.pointer }
            roots << cs
          end
        end
        if r = (tree.get_root rescue nil)
          if r && !r.pointer.null? && r.alive? && !roots.any? { |n| n.pointer == r.pointer }
            roots << r
          end
        end
      end
    end

    roots.each do |r|
      {"SUCCCharacter", "WorldScene/SUCCCharacter"}.each do |rel|
        if direct = r.get_node_or_null(rel).try(&.godot_as?(SUCC))
          if direct.alive?
            apply_to_player!(direct)
            return
          end
        end
      end
    end

    roots.each do |r|
      apply_to_players_shallow!(r, 0)
    end
  end

  private def apply_to_players_shallow!(node : Godot::Node, depth : Int32) : Void
    return if depth > 4 || node.pointer.null? || !node.alive?
    nm = node.get_name.to_s
    return if nm == "StartLevel" || nm == "Level" || nm == "Map" || nm == "Areas"
    if player = node.godot_as?(SUCC)
      apply_to_player!(player)
      return
    end
    node.children.each do |ch|
      apply_to_players_shallow!(ch, depth + 1)
    end
  end

  def bootstrap!(context : Godot::Node? = nil) : Void
    InputBindings.ensure_registered!
    if !@@initialized
      @@initialized = true
      Godot::Bridge.register_shutdown_callback do
        @@cached_player = nil
        @@window_resize_hooked = false
      end
      if @@persistence_enabled
        @@loaded_from_disk = load!
      end
      if !@@loaded_from_disk && can_mutate_os_window?
        sync_initial_display_from_window!
      end
    end

    apply_audio!(context)
    apply_display!(resize_window: @@loaded_from_disk, context: context)
    apply_to_scene!(context)
  end

  private def sync_initial_display_from_window! : Void
    vs = Godot::DisplayServer.window_get_vsync_mode(0_i64)
    @@vsync = (vs != Godot::DisplayServer::VSyncMode::VsyncDisabled)
    return if mobile_platform? || Lapis.web?

    mode = Godot::DisplayServer.window_get_mode(0_i64)
    @@fullscreen = (mode == Godot::DisplayServer::WindowMode::WindowModeFullscreen ||
                    mode == Godot::DisplayServer::WindowMode::WindowModeExclusiveFullscreen)
    sz = Godot::DisplayServer.window_get_size(0_i64)
    if sz.x > 0 && sz.y > 0
      best_idx = @@resolution_index
      best_dist = Int32::MAX
      RESOLUTIONS.each_with_index do |preset, idx|
        dist = (preset.width - sz.x).abs + (preset.height - sz.y).abs
        if dist < best_dist
          best_dist = dist
          best_idx = idx
        end
      end
      @@resolution_index = best_idx
    end
  rescue
  end

  def default_config_path : String
    return "" unless Godot::Bridge.init_done?
    (Godot::ProjectSettings.globalize_path(SETTINGS_USER_URI) rescue "").strip
  end

  def to_ini : String
    preset = current_resolution
    String.build do |io|
      io << "[display]\n"
      io << "fullscreen=" << (@@fullscreen ? "true" : "false") << "\n"
      io << "resolution_index=" << resolution_index << "\n"
      io << "width=" << preset.width << "\n"
      io << "height=" << preset.height << "\n"
      io << "vsync=" << (@@vsync ? "true" : "false") << "\n"
      io << "render_scale=" << @@render_scale.round(2) << "\n\n"

      io << "[audio]\n"
      io << "master_volume=" << @@master_volume.round(4) << "\n"
      io << "music_volume=" << @@music_volume.round(4) << "\n"
      io << "sfx_volume=" << @@sfx_volume.round(4) << "\n\n"

      io << "[camera]\n"
      io << "mouse_sensitivity=" << @@mouse_sensitivity.round(4) << "\n"
      io << "invert_mouse_y=" << (@@invert_mouse_y ? "true" : "false") << "\n"
      io << "fov=" << @@fov.round(2) << "\n"
      io << "view_bob=" << (@@view_bob ? "true" : "false") << "\n\n"

      io << "[controls]\n"
      io << "controller_sensitivity=" << @@controller_sensitivity.round(4) << "\n"
      io << "invert_controller_y=" << (@@invert_controller_y ? "true" : "false") << "\n\n"

      io << "[gameplay]\n"
      io << "skip_tutorial=" << (@@skip_tutorial ? "true" : "false") << "\n\n"

      io << "[bindings]\n"
      InputBindings::REBINDABLE_ACTIONS.each do |act|
        if kbm = InputBindings.custom_kbm_bindings[act.id]?
          io << "kbm_" << act.id << "=" << kbm.to_token << "\n"
        end
        if pad = InputBindings.custom_controller_bindings[act.id]?
          io << "pad_" << act.id << "=" << pad.to_token << "\n"
        end
      end
    end
  end

  def load_from_ini!(content : String) : Void
    section = ""
    loaded_w : Int32? = nil
    loaded_h : Int32? = nil
    explicit_res_idx : Int32? = nil
    saw_bindings_section = false

    content.each_line do |raw_line|
      line = raw_line.strip
      next if line.empty? || line.starts_with?("#") || line.starts_with?(";")
      if line.starts_with?("[") && line.ends_with?("]")
        section = line[1..-2].strip.downcase
        if section == "bindings" && !saw_bindings_section
          saw_bindings_section = true
          InputBindings.reset_default_bindings!(apply: false)
        end
        next
      end
      eq = line.index('=')
      next unless eq
      key = line[0...eq].strip.downcase
      val = line[(eq + 1)..-1].strip.gsub(/^"|"$/, "")

      case section
      when "display"
        case key
        when "fullscreen"       then @@fullscreen = parse_bool(val, @@fullscreen)
        when "resolution_index" then explicit_res_idx = val.to_i32?
        when "width"            then loaded_w = val.to_i32?
        when "height"           then loaded_h = val.to_i32?
        when "vsync"            then @@vsync = parse_bool(val, @@vsync)
        when "render_scale"     then self.render_scale = val.to_f32? || @@render_scale
        end
      when "audio"
        case key
        when "master_volume" then self.master_volume = val.to_f32? || @@master_volume
        when "music_volume"  then self.music_volume = val.to_f32? || @@music_volume
        when "sfx_volume"    then self.sfx_volume = val.to_f32? || @@sfx_volume
        end
      when "camera"
        case key
        when "mouse_sensitivity" then self.mouse_sensitivity = val.to_f32? || @@mouse_sensitivity
        when "invert_mouse_y"    then @@invert_mouse_y = parse_bool(val, @@invert_mouse_y)
        when "fov"               then self.fov = val.to_f32? || @@fov
        when "view_bob"          then @@view_bob = parse_bool(val, @@view_bob)
        end
      when "controls"
        case key
        when "controller_sensitivity" then self.controller_sensitivity = val.to_f32? || @@controller_sensitivity
        when "invert_controller_y"    then @@invert_controller_y = parse_bool(val, @@invert_controller_y)
        end
      when "gameplay"
        case key
        when "skip_tutorial" then @@skip_tutorial = parse_bool(val, @@skip_tutorial)
        end
      when "bindings"
        if key.starts_with?("kbm_")
          act_id = key[4..]
          if spec = InputBindings::BindingSpec.parse(val)
            InputBindings.set_kbm_binding!(act_id, spec, apply: false)
          end
        elsif key.starts_with?("pad_")
          act_id = key[4..]
          if spec = InputBindings::BindingSpec.parse(val)
            InputBindings.set_controller_binding!(act_id, spec, apply: false)
          end
        end
      end
    end

    if saw_bindings_section
      InputBindings.apply_bindings_to_input_map!
    end

    if idx = explicit_res_idx
      self.resolution_index = idx
    elsif (w = loaded_w) && (h = loaded_h)
      if match_idx = RESOLUTIONS.index { |p| p.width == w && p.height == h }
        self.resolution_index = match_idx
      end
    end
  end

  def save!(path : String? = nil) : Bool
    if path.nil?
      return false unless @@persistence_enabled
      if (Lapis.web? || mobile_platform?) && Godot::Bridge.init_done?
        fa = Godot::FileAccess.open(SETTINGS_USER_URI, Godot::FileAccess::ModeFlags::Write)
        return false if fa.pointer.null? || !fa.alive?
        fa.store_string(to_ini)
        fa.flush
        fa.close
        return true
      end
    end

    target = path || default_config_path
    return false if target.empty?

    dir = File.dirname(target)
    Dir.mkdir_p(dir) unless dir.empty? || Dir.exists?(dir)
    File.write(target, to_ini)
    true
  rescue
    false
  end

  def load!(path : String? = nil) : Bool
    if path.nil? && (Lapis.web? || mobile_platform?) && Godot::Bridge.init_done?
      return false unless Godot::FileAccess.file_exists(SETTINGS_USER_URI)
      content = Godot::FileAccess.get_file_as_string(SETTINGS_USER_URI).to_s
      return false if content.empty?
      load_from_ini!(content)
      return true
    end

    target = path || default_config_path
    return false if target.empty? || !File.file?(target)
    load_from_ini!(File.read(target))
    true
  rescue
    false
  end

  private def parse_bool(raw : String, fallback : Bool) : Bool
    case raw.strip.downcase
    when "true", "1", "yes", "on"  then true
    when "false", "0", "no", "off" then false
    else                                fallback
    end
  end
end
