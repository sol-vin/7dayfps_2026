# ==============================================================================
# Opening Start Game Cutscene — `EyeOpenOverlay` & `OpeningCutsceneController`
# ==============================================================================
# Orchestrates the heavily-gated waking sequence at the start of a new game:
#   1. Wizard starts laying on the floor (`base_y = 0.24m`, rolled `26°` on his
#      side, pitch `+20°`) behind a pitch-black curved-eyelid blink shader
#      (`res://shaders/eye_open.gdshader`) as `sounds/wizard/tutorial1.ogg` plays.
#   2. Absorbs the world's `WorldPotionOrb` into the Wizard's Left Hand (`"but I'm
#      already here"`), sliding his arms & the glowing speaking Orb up into view
#      on `potion_orb/tutorial2.ogg` (*"It's your orb..."*), then pushing himself
#      upright to standing height (`1.626m`) across `wizard/tutorial3` -> `orb/tutorial3`.
#   3. Steps through all 5 anti-softlock interaction gates (`move_and_look`,
#      `grab_ingredient`, `feed_and_shake`, `extract_with_tab`, `grab_and_flip_book`)
#      across all 16 tutorial voice clips (`wizard/tutorial1..7` & `potion_orb/tutorial1..9`),
#      unlocking full player drop/throw & sandbox control at completion.

module Cutscene
  EYE_OPEN_SHADER_PATH = "res://shaders/eye_open.gdshader"

  enum Stage : Int64
    Inactive           =  0
    FloorWakeup        =  1
    WaitMoveAndLook    =  2
    PreGrabDialog      =  3
    WaitGrabIngredient =  4
    WaitFeedAndShake   =  5
    PostMixDialog      =  6
    WaitExtractTab     =  7
    PostExtractDialog  =  8
    WaitBookFlip       =  9
    FinaleDialog       = 10
    Completed          = 11
  end

  private def self.smoothstep(edge0 : Float32, edge1 : Float32, x : Float32) : Float32
    denom = edge1 - edge0
    return (x >= edge1 ? 1.0_f32 : 0.0_f32) if denom.abs < 1e-6_f32
    t = ((x - edge0) / denom).clamp(0.0_f32, 1.0_f32)
    t * t * (3.0_f32 - 2.0_f32 * t)
  end

  # Deterministic groggy double-blink eye-opening curve (`0.0` pitch black -> `1.0` fully clear):
  # - `0.00..0.30s`: pitch black (`0.0`)
  # - `0.30..1.35s`: heavy first squint (`0.0 -> 0.38`)
  # - `1.35..1.75s`: drowsy eyelid blink droop (`0.38 -> 0.08`)
  # - `1.75..3.25s`: eyes open fully (`0.08 -> 1.0`)
  def self.compute_eye_openness(elapsed : Float32) : Float32
    return 0.0_f32 if elapsed <= 0.30_f32
    if elapsed < 1.35_f32
      0.38_f32 * smoothstep(0.30_f32, 1.35_f32, elapsed)
    elsif elapsed < 1.75_f32
      0.38_f32 - 0.30_f32 * smoothstep(1.35_f32, 1.75_f32, elapsed)
    elsif elapsed < 3.25_f32
      0.08_f32 + 0.92_f32 * smoothstep(1.75_f32, 3.25_f32, elapsed)
    else
      1.0_f32
    end
  end
end

@[Tool]
node EyeOpenOverlay < CanvasLayer do
  getter openness : Float32 = 1.0_f32

  @rect : Godot::ColorRect? = nil
  @shader_mat : Godot::ShaderMaterial? = nil

  def shader_material : Godot::ShaderMaterial?
    @shader_mat
  end

  def _ready : Void
    return if @pointer.null? || !alive?
    set_layer(15_i64)
    build_overlay_rect!
    apply_openness!(@openness)
  end

  def set_openness!(value : Float32) : Void
    @openness = value.clamp(0.0_f32, 1.0_f32)
    apply_openness!(@openness)
  end

  private def build_overlay_rect! : Void
    return if @pointer.null? || !alive? || !@rect.nil?
    cr = Godot.create(Godot::ColorRect)
    cr.set_name("EyelidRect")
    cr.set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    cr.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    cr.set_color(Godot::Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32))

    if Godot::ResourceLoader.exists(Cutscene::EYE_OPEN_SHADER_PATH)
      if sh = Godot::ResourceLoader.load(Cutscene::EYE_OPEN_SHADER_PATH).godot_as?(Godot::Shader)
        if !sh.pointer.null? && sh.alive?
          mat = Godot::ShaderMaterial.create
          mat.set_shader(sh)
          mat.call("set_shader_parameter", "openness", @openness)
          cr.set_material(mat)
          @shader_mat = mat
        end
      end
    end

    add_child(cr)
    @rect = cr
  end

  private def apply_openness!(val : Float32) : Void
    return if @pointer.null? || !alive?
    build_overlay_rect! if @rect.nil?
    show = val < 0.999_f32
    set_visible(show)
    if (r = @rect) && !r.pointer.null? && r.alive?
      r.set_visible(show)
      if (mat = @shader_mat) && !mat.pointer.null? && mat.alive?
        mat.call("set_shader_parameter", "openness", val)
      else
        r.set_color(Godot::Color.new(0.0_f32, 0.0_f32, 0.0_f32, (1.0_f32 - val).clamp(0.0_f32, 1.0_f32)))
      end
    end
  end
end

@[Tool]
node TutorialObjectiveOverlay < CanvasLayer do
  FADE_IN_SPEED  = 7.5_f32
  FADE_OUT_SPEED = 8.5_f32
  MAX_TEXT_WIDTH = 420.0_f32

  getter objective_text : String = ""
  getter display_alpha : Float32 = 0.0_f32

  @panel : Godot::PanelContainer? = nil
  @panel_style : Godot::StyleBoxFlat? = nil
  @header_label : Godot::Label? = nil
  @objective_label : Godot::Label? = nil
  @pulse_timer : Float32 = 0.0_f32
  @last_applied_text : String = ""

  def objective_panel : Godot::PanelContainer?
    @panel
  end

  @skip_panel : Godot::PanelContainer? = nil
  @skip_fill_bar : Godot::ColorRect? = nil
  @skip_prompt_visible : Bool = false
  @skip_hold_ratio : Float32 = 0.0_f32

  getter? skip_prompt_visible : Bool
  getter skip_hold_ratio : Float32

  def skip_prompt_panel : Godot::PanelContainer?
    @skip_panel
  end

  def set_skip_prompt_state!(visible : Bool, hold_ratio : Float32 = 0.0_f32) : Void
    @skip_prompt_visible = visible
    @skip_hold_ratio = hold_ratio.clamp(0.0_f32, 1.0_f32)
    sync_widgets!
  end

  def _ready : Void
    return if @pointer.null? || !alive?
    set_layer(14_i64)
    build_widgets!
    sync_widgets!
  end

  def set_objective!(text : String, immediate : Bool = false) : Void
    clean = text.strip
    if clean != @objective_text
      @objective_text = clean
      if !clean.empty?
        @pulse_timer = 0.45_f32
        @display_alpha = 1.0_f32 if immediate || @pointer.null?
      elsif immediate || @pointer.null?
        @display_alpha = 0.0_f32
      end
    end
    sync_widgets!
  end

  def clear_immediate! : Void
    @objective_text = ""
    @display_alpha = 0.0_f32
    @pulse_timer = 0.0_f32
    @skip_prompt_visible = false
    @skip_hold_ratio = 0.0_f32
    sync_widgets!
  end

  def step_visual!(dt : Float32) : Void
    return unless dt.finite? && dt > 0.0_f32
    clamped = Math.min(dt, 0.10_f32)
    if @pulse_timer > 0.0_f32
      @pulse_timer = Math.max(0.0_f32, @pulse_timer - clamped)
    end

    target = @objective_text.empty? ? 0.0_f32 : 1.0_f32
    if target > @display_alpha
      @display_alpha = (@display_alpha + clamped * FADE_IN_SPEED).clamp(0.0_f32, 1.0_f32)
    elsif target < @display_alpha
      @display_alpha = (@display_alpha - clamped * FADE_OUT_SPEED).clamp(0.0_f32, 1.0_f32)
    end
    sync_widgets!
  end

  private def build_widgets! : Void
    return if @pointer.null? || !alive? || !@panel.nil?

    root_margin = Godot.create(Godot::MarginContainer)
    root_margin.set_name("ObjectiveRoot")
    root_margin.set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    root_margin.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    root_margin.add_theme_constant_override("margin_left", 28_i64)
    root_margin.add_theme_constant_override("margin_top", 28_i64)
    root_margin.add_theme_constant_override("margin_right", 28_i64)
    root_margin.add_theme_constant_override("margin_bottom", 28_i64)
    add_child(root_margin)

    valign = Godot.create(Godot::VBoxContainer)
    valign.set_name("ObjectiveVAlign")
    valign.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    valign.call("set_alignment", 0_i64) # BoxContainer::ALIGNMENT_BEGIN
    root_margin.add_child(valign)

    halign = Godot.create(Godot::HBoxContainer)
    halign.set_name("ObjectiveHAlign")
    halign.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    halign.call("set_alignment", 0_i64) # BoxContainer::ALIGNMENT_BEGIN
    valign.add_child(halign)

    panel = Godot.create(Godot::PanelContainer)
    panel.set_name("ObjectivePanel")
    panel.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    panel.set_h_size_flags(Godot::Control::SizeFlags::SizeShrinkBegin)
    panel.set_v_size_flags(Godot::Control::SizeFlags::SizeShrinkBegin)

    style = Godot.create(Godot::StyleBoxFlat)
    style.set_bg_color(Godot::Color.new(0.08_f32, 0.09_f32, 0.14_f32, 0.88_f32))
    style.set_border_width_all(2_i64)
    style.set_border_color(Godot::Color.new(0.84_f32, 0.69_f32, 0.36_f32, 0.88_f32))
    style.set_corner_radius_all(6_i64)
    @panel_style = style
    panel.add_theme_stylebox_override("panel", style)
    panel.set_visible(false)
    halign.add_child(panel)
    @panel = panel

    pad = Godot.create(Godot::MarginContainer)
    pad.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    pad.add_theme_constant_override("margin_left", 16_i64)
    pad.add_theme_constant_override("margin_top", 10_i64)
    pad.add_theme_constant_override("margin_right", 16_i64)
    pad.add_theme_constant_override("margin_bottom", 10_i64)
    panel.add_child(pad)

    vbox = Godot.create(Godot::VBoxContainer)
    vbox.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    vbox.add_theme_constant_override("separation", 3_i64)
    pad.add_child(vbox)

    hdr = Godot.create(Godot::Label)
    hdr.set_name("HeaderLabel")
    hdr.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    hdr.set_text("CURRENT OBJECTIVE")
    hdr.add_theme_font_size_override("font_size", 13_i64)
    hdr.add_theme_color_override("font_color", Godot::Color.new(0.92_f32, 0.77_f32, 0.38_f32, 1.0_f32))
    vbox.add_child(hdr)
    @header_label = hdr

    body = Godot.create(Godot::Label)
    body.set_name("ObjectiveLabel")
    body.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    body.add_theme_font_size_override("font_size", 18_i64)
    body.add_theme_color_override("font_color", Godot::Color.new(0.96_f32, 0.94_f32, 0.88_f32, 1.0_f32))
    vbox.add_child(body)
    @objective_label = body

    # Bottom-right unobtrusive "Hold [Backspace] to Skip Tutorial" prompt + progress bar
    skip_margin = Godot.create(Godot::MarginContainer)
    skip_margin.set_name("SkipPromptRoot")
    skip_margin.set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    skip_margin.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    skip_margin.add_theme_constant_override("margin_left", 24_i64)
    skip_margin.add_theme_constant_override("margin_top", 24_i64)
    skip_margin.add_theme_constant_override("margin_right", 24_i64)
    skip_margin.add_theme_constant_override("margin_bottom", 22_i64)
    add_child(skip_margin)

    skip_valign = Godot.create(Godot::VBoxContainer)
    skip_valign.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    skip_valign.call("set_alignment", 2_i64) # ALIGNMENT_END
    skip_margin.add_child(skip_valign)

    skip_halign = Godot.create(Godot::HBoxContainer)
    skip_halign.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    skip_halign.call("set_alignment", 2_i64) # ALIGNMENT_END
    skip_valign.add_child(skip_halign)

    sp_panel = Godot.create(Godot::PanelContainer)
    sp_panel.set_name("SkipTutorialPanel")
    sp_panel.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    sp_style = Godot.create(Godot::StyleBoxFlat)
    sp_style.set_bg_color(Godot::Color.new(0.06_f32, 0.07_f32, 0.11_f32, 0.78_f32))
    sp_style.set_border_width_all(1_i64)
    sp_style.set_border_color(Godot::Color.new(0.84_f32, 0.69_f32, 0.36_f32, 0.62_f32))
    sp_style.set_corner_radius_all(4_i64)
    sp_panel.add_theme_stylebox_override("panel", sp_style)
    sp_panel.set_visible(false)
    skip_halign.add_child(sp_panel)
    @skip_panel = sp_panel

    sp_pad = Godot.create(Godot::MarginContainer)
    sp_pad.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    sp_pad.add_theme_constant_override("margin_left", 12_i64)
    sp_pad.add_theme_constant_override("margin_top", 6_i64)
    sp_pad.add_theme_constant_override("margin_right", 12_i64)
    sp_pad.add_theme_constant_override("margin_bottom", 6_i64)
    sp_panel.add_child(sp_pad)

    sp_vbox = Godot.create(Godot::VBoxContainer)
    sp_vbox.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    sp_vbox.add_theme_constant_override("separation", 4_i64)
    sp_pad.add_child(sp_vbox)

    sp_lbl = Godot.create(Godot::Label)
    sp_lbl.set_name("SkipPromptLabel")
    sp_lbl.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    sp_lbl.set_text("Hold [Backspace] to Skip Tutorial")
    sp_lbl.add_theme_font_size_override("font_size", 13_i64)
    sp_lbl.add_theme_color_override("font_color", Godot::Color.new(0.92_f32, 0.88_f32, 0.78_f32, 0.92_f32))
    sp_vbox.add_child(sp_lbl)

    bar_bg = Godot.create(Godot::ColorRect)
    bar_bg.set_name("SkipBarBg")
    bar_bg.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    bar_bg.set_custom_minimum_size(Godot::Vector2.new(208.0_f32, 4.0_f32))
    bar_bg.set_color(Godot::Color.new(0.20_f32, 0.22_f32, 0.28_f32, 0.85_f32))
    sp_vbox.add_child(bar_bg)

    bar_fill = Godot.create(Godot::ColorRect)
    bar_fill.set_name("SkipBarFill")
    bar_fill.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    bar_fill.set_position(Godot::Vector2.zero)
    bar_fill.set_size(Godot::Vector2.new(0.0_f32, 4.0_f32))
    bar_fill.set_color(Godot::Color.new(0.94_f32, 0.78_f32, 0.36_f32, 0.98_f32))
    bar_bg.add_child(bar_fill)
    @skip_fill_bar = bar_fill
  end

  private def sync_widgets! : Void
    return if @pointer.null? || !alive?
    build_widgets! if @panel.nil?
    panel = @panel
    return unless panel && !panel.pointer.null? && panel.alive?

    if !@objective_text.empty? && @objective_text != @last_applied_text
      @last_applied_text = @objective_text
      if (lbl = @objective_label) && !lbl.pointer.null? && lbl.alive?
        lbl.set_text(@objective_text)
        lbl.call("set_autowrap_mode", 0_i64)
        lbl.set_custom_minimum_size(Godot::Vector2.zero)
        if lbl.get_minimum_size.x > MAX_TEXT_WIDTH
          lbl.call("set_autowrap_mode", 3_i64)
          lbl.set_custom_minimum_size(Godot::Vector2.new(MAX_TEXT_WIDTH, 0.0_f32))
        end
      end
      panel.set_size(Godot::Vector2.zero)
    end

    show_obj = @display_alpha > 0.01_f32 && (!@objective_text.empty? || !@last_applied_text.empty?)
    set_visible(show_obj || @skip_prompt_visible)
    panel.set_visible(show_obj)

    if (sp = @skip_panel) && !sp.pointer.null? && sp.alive?
      sp.set_visible(@skip_prompt_visible)
      if @skip_prompt_visible
        if (bf = @skip_fill_bar) && !bf.pointer.null? && bf.alive?
          bf.set_size(Godot::Vector2.new(208.0_f32 * @skip_hold_ratio.clamp(0.0_f32, 1.0_f32), 4.0_f32))
        end
      end
    end

    return unless show_obj

    panel.set_modulate(Godot::Color.new(1.0_f32, 1.0_f32, 1.0_f32, @display_alpha))
    if (st = @panel_style) && !st.pointer.null? && st.alive?
      p = (@pulse_timer / 0.45_f32).clamp(0.0_f32, 1.0_f32)
      st.set_border_color(Godot::Color.new(
        (0.84_f32 + 0.16_f32 * p).clamp(0.0_f32, 1.0_f32),
        (0.69_f32 + 0.24_f32 * p).clamp(0.0_f32, 1.0_f32),
        (0.36_f32 + 0.30_f32 * p).clamp(0.0_f32, 1.0_f32),
        0.92_f32
      ))
    end
  end
end

@[Tool]
node OpeningCutsceneController < Node do
  FLOOR_VIEW_HEIGHT       =   0.24_f32
  DEFAULT_STANDING_HEIGHT =   1.626_f32
  FLOOR_PITCH_RAD         =  (20.0_f32 * Math::PI.to_f32 / 180.0_f32)
  FLOOR_ROLL_RAD          =  (26.0_f32 * Math::PI.to_f32 / 180.0_f32)
  TUCKED_HAND_Y_OFFSET    = 380.0_f32

  HAND_RISE_DURATION_SEC = 1.15_f32
  STAND_UP_DURATION_SEC  = 2.65_f32
  SKIP_HOLD_DURATION_SEC = 0.50_f32

  LOOK_THRESHOLD_RAD = 0.28_f32 # ~16 degrees camera rotation
  WALK_THRESHOLD_M   = 0.60_f32 # ~0.60 meters horizontal walk travel

  signal cutscene_started
  signal stage_changed(new_stage : Int64)
  signal cutscene_skipped
  signal cutscene_completed

  getter stage : Cutscene::Stage = Cutscene::Stage::Inactive
  getter elapsed : Float32 = 0.0_f32
  getter eye_openness : Float32 = 1.0_f32
  getter stand_progress : Float32 = 1.0_f32
  getter skip_hold_progress : Float32 = 0.0_f32
  getter current_camera_height : Float32 = DEFAULT_STANDING_HEIGHT
  getter current_camera_pitch_rad : Float32 = 0.0_f32
  getter current_camera_roll_rad : Float32 = 0.0_f32
  getter current_hand_y_offset : Float32 = 0.0_f32
  getter accumulated_look_rad : Float32 = 0.0_f32
  getter accumulated_walk_dist : Float32 = 0.0_f32
  getter current_objective_text : String = ""

  property dialog_override : DialogHandler? = nil
  property hands_override : PlayerHands? = nil
  property player_override : SUCC? = nil
  property conversation_override : Conversation? = nil

  @eye_overlay : EyeOpenOverlay? = nil
  @objective_overlay : TutorialObjectiveOverlay? = nil
  @standing_target_height : Float32 = DEFAULT_STANDING_HEIGHT
  @hands_rising : Bool = false
  @hand_rise_progress : Float32 = 0.0_f32
  @standing_up : Bool = false
  @move_look_unlocked : Bool = false

  @move_look_satisfied : Bool = false
  @grab_gate_armed : Bool = false
  @grab_ingredient_satisfied : Bool = false
  @feed_and_shake_satisfied : Bool = false
  @extract_gate_armed : Bool = false
  @extract_tab_satisfied : Bool = false
  @book_gate_armed : Bool = false
  @book_flip_satisfied : Bool = false
  @drop_throw_unlocked_early : Bool = false
  @turns_at_book_gate_start : Int32 = 0

  @has_prev_pose_sample : Bool = false
  @prev_player_pos : Godot::Vector3 = Godot::Vector3.zero
  @prev_player_yaw : Float32 = 0.0_f32
  @prev_cam_pitch : Float32 = 0.0_f32
  @last_auto_tick_frame : Int64 = -1_i64
  @last_auto_tick_source : Int32 = 0

  def active? : Bool
    @stage != Cutscene::Stage::Inactive && @stage != Cutscene::Stage::Completed
  end

  def completed? : Bool
    @stage == Cutscene::Stage::Completed
  end

  def eye_overlay : EyeOpenOverlay?
    @eye_overlay
  end

  def objective_overlay : TutorialObjectiveOverlay?
    @objective_overlay
  end

  def _ready : Void
    if !@pointer.null? && alive? && !Godot.editor_hint?
      set_process(true)
    end
  end

  def _exit_tree : Void
    active_dialog.try do |d|
      d.unregister_hooks(object_id)
      d.stop_all! if active?
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    tick_from_engine_frame!(delta.to_f32, source_id: 1)
  end

  def tick_from_host!(dt : Float32) : Void
    return if Godot.editor_hint?
    tick_from_engine_frame!(dt, source_id: 2)
  end

  private def tick_from_engine_frame!(dt : Float32, source_id : Int32) : Void
    return unless active? && dt > 0.0_f32
    if Godot::Bridge.init_done?
      frame_now = Godot::Engine.get_process_frames
      if frame_now == @last_auto_tick_frame && @last_auto_tick_source != 0 && @last_auto_tick_source != source_id
        return
      end
      @last_auto_tick_frame = frame_now
      @last_auto_tick_source = source_id
    end
    step_cutscene!(dt)
  end

  def start_cutscene!(world_root : Godot::Node? = nil) : Bool
    abort_cutscene!(restore_standing: false) if active?

    Alchemy::DiscoveryJournal.active.reset!
    if Godot::Bridge.init_done? && !world_root.nil?
      MainNode.align_player_to_default_spawn!(world_root)
    end

    player = resolve_player(world_root)
    hands = resolve_hands(player, world_root)
    dialog = resolve_dialog(world_root)
    return false unless hands && dialog

    if p = player
      @standing_target_height = p.active_config.standing_view_offset
      @standing_target_height = DEFAULT_STANDING_HEIGHT if @standing_target_height < 0.5_f32
    else
      @standing_target_height = DEFAULT_STANDING_HEIGHT
    end

    # Ensure the Wizard starts holding the Potion Orb in his Left Hand ("but I'm already here")
    absorb_world_orb_into_left_hand!(hands, world_root)

    @elapsed = 0.0_f32
    @eye_openness = 0.0_f32
    @stand_progress = 0.0_f32
    @skip_hold_progress = 0.0_f32
    @hands_rising = false
    @hand_rise_progress = 0.0_f32
    @standing_up = false
    @move_look_unlocked = false

    @move_look_satisfied = false
    @grab_gate_armed = false
    @grab_ingredient_satisfied = false
    @feed_and_shake_satisfied = false
    @extract_gate_armed = false
    @extract_tab_satisfied = false
    @book_gate_armed = false
    @book_flip_satisfied = false
    @drop_throw_unlocked_early = false
    @current_objective_text = ""
    @turns_at_book_gate_start = hands.potionomicon_overlay.try(&.total_turns_committed) || 0
    @accumulated_look_rad = 0.0_f32
    @accumulated_walk_dist = 0.0_f32
    @has_prev_pose_sample = false
    @last_auto_tick_frame = -1_i64
    @last_auto_tick_source = 0

    @current_camera_height = FLOOR_VIEW_HEIGHT
    @current_camera_pitch_rad = FLOOR_PITCH_RAD
    @current_camera_roll_rad = FLOOR_ROLL_RAD
    @current_hand_y_offset = TUCKED_HAND_Y_OFFSET

    # Lock movement, mouse look, and all hand controls during FloorWakeup
    apply_player_movement_and_look_locks!(player, hands, move_locked: true, look_locked: true)
    hands.tutorial_gate_policy = Alchemy::TutorialGatePolicy.all_locked
    hands.set_tutorial_hand_y_offset!(@current_hand_y_offset)
    apply_camera_floor_pose!(player)

    ensure_eye_overlay!(world_root).try(&.set_openness!(0.0_f32))
    ensure_objective_overlay!(world_root).try do |ov|
      ov.clear_immediate!
      ov.set_skip_prompt_state!(true, 0.0_f32)
    end
    transition_stage!(Cutscene::Stage::FloorWakeup)

    register_dialog_hooks!(dialog)
    conv = @conversation_override || Dialog.load_or_build_opening_tutorial_conversation
    dialog.play_conversation(conv, force_replace: true)

    if !@pointer.null? && alive?
      emit(cutscene_started)
    end
    true
  end

  def abort_cutscene!(restore_standing : Bool = true) : Void
    active_dialog.try do |d|
      d.unregister_hooks(object_id)
      d.stop_all!
    end
    player = resolve_player
    hands = resolve_hands(player)

    if h = hands
      h.tutorial_gate_policy = Alchemy::TutorialGatePolicy.unrestricted
      h.set_external_mouse_look_locked!(false)
      h.set_tutorial_hand_y_offset!(0.0_f32)
    end
    if restore_standing
      @stand_progress = 1.0_f32
      @eye_openness = 1.0_f32
      @current_camera_height = @standing_target_height
      @current_camera_pitch_rad = 0.0_f32
      @current_camera_roll_rad = 0.0_f32
      @current_hand_y_offset = 0.0_f32
      restore_upright_player_pose!(player)
    end
    @eye_overlay.try(&.set_openness!(1.0_f32))
    @current_objective_text = ""
    @skip_hold_progress = 0.0_f32
    @objective_overlay.try(&.clear_immediate!)
    @stage = Cutscene::Stage::Inactive
  end

  # Skips the opening cutscene & tutorial immediately (either on `Start Game` when
  # `GameSettings.skip_tutorial` is enabled, or mid-tutorial via `Hold [Backspace]` / Options),
  # placing the Wizard standing upright with his Potion Orb in his Left Hand and all gates unlocked.
  def skip_cutscene!(world_root : Godot::Node? = nil) : Bool
    was_active = active?
    if !was_active
      Alchemy::DiscoveryJournal.active.reset!
      if Godot::Bridge.init_done? && !world_root.nil?
        MainNode.align_player_to_default_spawn!(world_root)
      end
    end

    player = resolve_player(world_root)
    hands = resolve_hands(player, world_root)
    dialog = resolve_dialog(world_root)

    if p = player
      @standing_target_height = p.active_config.standing_view_offset
      @standing_target_height = DEFAULT_STANDING_HEIGHT if @standing_target_height < 0.5_f32
    else
      @standing_target_height = DEFAULT_STANDING_HEIGHT
    end

    dialog.try do |d|
      d.unregister_hooks(object_id)
      d.stop_all!
    end

    if h = hands
      if !was_active || (!h.left_slot.holds_orb? && !h.right_slot.holds_orb?)
        absorb_world_orb_into_left_hand!(h, world_root)
      end
      h.tutorial_gate_policy = Alchemy::TutorialGatePolicy.unrestricted
      h.set_external_mouse_look_locked!(false)
      h.set_tutorial_hand_y_offset!(0.0_f32)
    end

    @eye_openness = 1.0_f32
    @stand_progress = 1.0_f32
    @skip_hold_progress = 0.0_f32
    @move_look_unlocked = true
    @current_camera_height = @standing_target_height
    @current_camera_pitch_rad = 0.0_f32
    @current_camera_roll_rad = 0.0_f32
    @current_hand_y_offset = 0.0_f32

    restore_upright_player_pose!(player)
    @eye_overlay.try(&.set_openness!(1.0_f32))
    @current_objective_text = ""
    @objective_overlay.try(&.clear_immediate!)

    transition_stage!(Cutscene::Stage::Completed)
    if !@pointer.null? && alive?
      emit(cutscene_skipped)
      emit(cutscene_completed)
    end
    true
  end

  def advance_skip_hold!(dt : Float32, holding : Bool) : Bool
    return false unless active? && dt > 0.0_f32
    clamped = Math.min(dt, 0.10_f32)
    if holding
      @skip_hold_progress = (@skip_hold_progress + clamped / SKIP_HOLD_DURATION_SEC).clamp(0.0_f32, 1.0_f32)
      if @skip_hold_progress >= 1.0_f32
        skip_cutscene!
        return true
      end
    else
      @skip_hold_progress = Math.max(0.0_f32, @skip_hold_progress - clamped * 3.2_f32)
    end
    @objective_overlay.try(&.set_skip_prompt_state!(active?, @skip_hold_progress))
    false
  end

  def finish_cutscene! : Void
    return if @stage == Cutscene::Stage::Completed
    active_dialog.try(&.unregister_hooks(object_id))

    player = resolve_player
    hands = resolve_hands(player)

    @eye_openness = 1.0_f32
    @stand_progress = 1.0_f32
    @skip_hold_progress = 0.0_f32
    @current_camera_height = @standing_target_height
    @current_camera_pitch_rad = 0.0_f32
    @current_camera_roll_rad = 0.0_f32
    @current_hand_y_offset = 0.0_f32

    if h = hands
      h.tutorial_gate_policy = Alchemy::TutorialGatePolicy.unrestricted
      h.set_external_mouse_look_locked!(false)
      h.set_tutorial_hand_y_offset!(0.0_f32)
    end
    restore_upright_player_pose!(player)
    @eye_overlay.try(&.set_openness!(1.0_f32))
    @current_objective_text = ""
    @objective_overlay.try(&.clear_immediate!)

    transition_stage!(Cutscene::Stage::Completed)
    if !@pointer.null? && alive?
      emit(cutscene_completed)
    end
  end

  # Explicit simulation helpers for headless unit specs (also accumulated automatically from `SUCC` in live Godot).
  def record_look_delta!(radians : Float32) : Void
    return unless @move_look_unlocked && radians.finite? && radians > 0.0_f32
    @accumulated_look_rad += radians
  end

  def record_walk_distance!(meters : Float32) : Void
    return unless @move_look_unlocked && meters.finite? && meters > 0.0_f32
    @accumulated_walk_dist += meters
  end

  def step_cutscene!(dt : Float32) : Void
    return unless active? && dt > 0.0_f32
    clamped_dt = Math.min(dt, 0.10_f32)
    @elapsed += clamped_dt

    player = resolve_player
    hands = resolve_hands(player)
    dialog = active_dialog

    if Godot::Bridge.init_done? && !Godot.editor_hint?
      is_paused = if (p = player) && !p.pointer.null? && p.alive?
                    p.game_state != SUCC::GameState::PLAYING
                  else
                    false
                  end
      if !is_paused
        holding_skip = Godot::Input.is_physical_key_pressed(Godot::Key::Backspace) ||
                       Godot::Input.is_key_pressed(Godot::Key::Backspace)
        return if advance_skip_hold!(clamped_dt, holding_skip)
      end
    end

    # 1. Eyelid opening transition
    @eye_openness = Cutscene.compute_eye_openness(@elapsed)
    @eye_overlay.try(&.set_openness!(@eye_openness))

    # 2. Arms & Left-Hand Potion Orb rise smoothly into view once `orb_tutorial2` ("It's your orb...") begins
    @hands_rising = true if @elapsed >= 6.5_f32
    if @hands_rising && @hand_rise_progress < 1.0_f32
      @hand_rise_progress = (@hand_rise_progress + clamped_dt / HAND_RISE_DURATION_SEC).clamp(0.0_f32, 1.0_f32)
      inv = 1.0_f32 - @hand_rise_progress
      eased = 1.0_f32 - inv * inv * inv
      @current_hand_y_offset = TUCKED_HAND_Y_OFFSET * (1.0_f32 - eased)
      hands.try(&.set_tutorial_hand_y_offset!(@current_hand_y_offset))
    end

    # 3. Floor -> Standing push-up animation during `wizard_tutorial3` -> `orb_tutorial3`
    @standing_up = true if @elapsed >= 13.5_f32
    if @standing_up && @stand_progress < 1.0_f32
      @stand_progress = (@stand_progress + clamped_dt / STAND_UP_DURATION_SEC).clamp(0.0_f32, 1.0_f32)
      s = @stand_progress
      # Natural two-stage push-up: roll onto hands/knees first, then rise to full standing height
      eased_h = s * s * (3.0_f32 - 2.0_f32 * s)
      effort_dip = Math.sin(s * Math::PI.to_f32).to_f32 * -0.04_f32 * (1.0_f32 - s)
      @current_camera_height = (FLOOR_VIEW_HEIGHT + (@standing_target_height - FLOOR_VIEW_HEIGHT) * eased_h + effort_dip).clamp(FLOOR_VIEW_HEIGHT, @standing_target_height)

      roll_decay = (1.0_f32 - (s * 1.25_f32).clamp(0.0_f32, 1.0_f32))
      @current_camera_roll_rad = FLOOR_ROLL_RAD * roll_decay * roll_decay
      pitch_decay = 1.0_f32 - eased_h
      @current_camera_pitch_rad = FLOOR_PITCH_RAD * pitch_decay

      apply_camera_floor_pose!(player)

      if @stand_progress >= 0.995_f32
        @stand_progress = 1.0_f32
        @current_camera_height = @standing_target_height
        @current_camera_pitch_rad = 0.0_f32
        @current_camera_roll_rad = 0.0_f32
        unlock_move_and_look!(player, hands)
      end
    elsif !@move_look_unlocked
      apply_player_movement_and_look_locks!(player, hands, move_locked: true, look_locked: true)
      apply_camera_floor_pose!(player)
    end

    # 4. Sample live player look & walk deltas once unlocked
    sample_live_player_look_and_walk!(player) if @move_look_unlocked

    # 5. Authoritative gate state polling & anti-softlock policy updates
    evaluate_gates_and_policies!(player, hands, dialog)
    sync_objective_banner!(hands, clamped_dt)
  end

  private def register_dialog_hooks!(dialog : DialogHandler) : Void
    dialog.unregister_hooks(object_id)

    dialog.register_line_started_hook(object_id) do |line_id, _speaker|
      on_tutorial_line_started!(line_id)
    end

    dialog.register_conversation_paused_hook(object_id) do |conv_id, _idx, gate_key|
      if conv_id == Dialog::OPENING_TUTORIAL_CONV_ID
        on_tutorial_paused_at_gate!(gate_key)
      end
    end

    dialog.register_conversation_finished_hook(object_id) do |conv_id|
      if conv_id == Dialog::OPENING_TUTORIAL_CONV_ID
        finish_cutscene!
      end
    end
  end

  private def on_tutorial_line_started!(line_id : String) : Void
    return unless active?
    player = resolve_player
    hands = resolve_hands(player)

    case line_id
    when "orb_tutorial2"
      # "It's your orb..." -> bring Left Hand & glowing Orb smoothly up into view!
      @hands_rising = true
    when "wizard_tutorial3"
      # "What?! What are you talking about? Where am I?!" -> begin pushing up off the floor!
      @hands_rising = true
      @standing_up = true
    when "orb_tutorial3"
      @hands_rising = true
      @standing_up = true
    when "orb_tutorial4"
      # "...Right-click one to grab it with your right hand..." -> arm ingredient pickup right away
      @grab_gate_armed = true
      if h = hands
        pol = Alchemy::TutorialGatePolicy.all_locked
        pol.allow_right_pickup_ingredient = !h.right_slot.holds_ingredient?
        h.tutorial_gate_policy = pol
      end
    when "orb_tutorial5"
      # "Okay, feed them to me by holding E ... Then hold Q and give me a good shake."
      transition_stage!(Cutscene::Stage::WaitFeedAndShake)
      sync_feed_and_shake_policy!(hands)
    when "orb_tutorial6"
      # "Now, get this shit out of me with Tab." -> arm Tab extraction immediately
      @extract_gate_armed = true
      if h = hands
        pol = Alchemy::TutorialGatePolicy.all_locked
        pol.allow_secondary_left = true
        h.tutorial_gate_policy = pol
      end
    when "orb_tutorial7"
      # "...Go grab it from that table over there and flip through it with R."
      @book_gate_armed = true
      if h = hands
        @turns_at_book_gate_start = h.potionomicon_overlay.try(&.total_turns_committed) || 0
        sync_book_gate_policy!(h)
      end
    when "orb_tutorial9"
      # "You can click to gently drop an item you're holding, or hold it down and release it for a long throw."
      @drop_throw_unlocked_early = true
      hands.try { |h| h.tutorial_gate_policy = Alchemy::TutorialGatePolicy.unrestricted }
    end
  end

  private def on_tutorial_paused_at_gate!(gate_key : String) : Void
    return unless active?
    player = resolve_player
    hands = resolve_hands(player)

    case gate_key
    when Dialog::GATE_MOVE_AND_LOOK
      @stand_progress = 1.0_f32
      @hand_rise_progress = 1.0_f32
      @current_hand_y_offset = 0.0_f32
      hands.try(&.set_tutorial_hand_y_offset!(0.0_f32))
      unlock_move_and_look!(player, hands)
      transition_stage!(Cutscene::Stage::WaitMoveAndLook)
    when Dialog::GATE_GRAB_INGREDIENT
      @grab_gate_armed = true
      transition_stage!(Cutscene::Stage::WaitGrabIngredient)
    when Dialog::GATE_FEED_AND_SHAKE
      transition_stage!(Cutscene::Stage::WaitFeedAndShake)
    when Dialog::GATE_EXTRACT_WITH_TAB
      @extract_gate_armed = true
      transition_stage!(Cutscene::Stage::WaitExtractTab)
    when Dialog::GATE_GRAB_AND_FLIP_BOOK
      @book_gate_armed = true
      transition_stage!(Cutscene::Stage::WaitBookFlip)
    end

    evaluate_gates_and_policies!(player, hands, active_dialog)
    sync_objective_banner!(hands, 0.0_f32)
  end

  private def evaluate_gates_and_policies!(
    player : SUCC?,
    hands : PlayerHands?,
    dialog : DialogHandler?,
  ) : Void
    return unless (h = hands) && (d = dialog)

    # 1. Gate 1: Move & Look
    if @move_look_unlocked && !@move_look_satisfied
      if @accumulated_look_rad >= LOOK_THRESHOLD_RAD && @accumulated_walk_dist >= WALK_THRESHOLD_M
        @move_look_satisfied = true
      end
    end
    if @move_look_satisfied && d.conversation_paused? && d.active_conversation_gate == Dialog::GATE_MOVE_AND_LOOK
      transition_stage!(Cutscene::Stage::PreGrabDialog)
      d.resume_conversation!
      return
    end

    # 2. Gate 2: Grab an Ingredient into Right Hand
    if (@stage == Cutscene::Stage::PreGrabDialog || @stage == Cutscene::Stage::WaitGrabIngredient) && !@grab_ingredient_satisfied
      if h.right_slot.holds_ingredient?
        @grab_ingredient_satisfied = true
        # Lock throwing/dropping immediately so the player cannot lose the ingredient before feeding it!
        h.tutorial_gate_policy = Alchemy::TutorialGatePolicy.all_locked
      elsif @stage == Cutscene::Stage::WaitGrabIngredient
        pol = Alchemy::TutorialGatePolicy.all_locked
        pol.allow_right_pickup_ingredient = true
        h.tutorial_gate_policy = pol
      end
    end
    if @grab_ingredient_satisfied && d.conversation_paused? && d.active_conversation_gate == Dialog::GATE_GRAB_INGREDIENT
      transition_stage!(Cutscene::Stage::WaitFeedAndShake)
      sync_feed_and_shake_policy!(h)
      d.resume_conversation!
      return
    end

    # 3. Gate 3: Feed Ingredient (`E` + drag) & Shake (`Q` + mouse) until mixed
    if @stage == Cutscene::Stage::WaitFeedAndShake && !@feed_and_shake_satisfied
      sync_feed_and_shake_policy!(h)
      if (orb = h.left_slot.orb) && !orb.current_substance_id.nil? && orb.pending_ingredients.empty?
        @feed_and_shake_satisfied = true
        h.tutorial_gate_policy = Alchemy::TutorialGatePolicy.all_locked
      end
    end
    if @feed_and_shake_satisfied && d.conversation_paused? && d.active_conversation_gate == Dialog::GATE_FEED_AND_SHAKE
      transition_stage!(Cutscene::Stage::PostMixDialog)
      d.resume_conversation!
      return
    end

    # 4. Gate 4: Extract Brewed Flask with `Tab` (`use_secondary_left`)
    if (@stage == Cutscene::Stage::PostMixDialog || @stage == Cutscene::Stage::WaitExtractTab) && @feed_and_shake_satisfied && !@extract_tab_satisfied
      orb = h.left_slot.orb
      orb_emptied = orb.nil? || (orb.current_substance_id.nil? && orb.pending_ingredients.empty?)
      if orb_emptied && h.right_slot.holds_ingredient?
        @extract_tab_satisfied = true
        h.tutorial_gate_policy = Alchemy::TutorialGatePolicy.all_locked
      elsif @stage == Cutscene::Stage::WaitExtractTab
        pol = Alchemy::TutorialGatePolicy.all_locked
        pol.allow_secondary_left = true
        h.tutorial_gate_policy = pol
      end
    end
    if @extract_tab_satisfied && d.conversation_paused? && d.active_conversation_gate == Dialog::GATE_EXTRACT_WITH_TAB
      transition_stage!(Cutscene::Stage::PostExtractDialog)
      d.resume_conversation!
      return
    end

    # 5. Gate 5: Grab Potionomicon from table & flip through it with `R`
    if @book_gate_armed && !@book_flip_satisfied
      sync_book_gate_policy!(h)
      turns_now = h.potionomicon_overlay.try(&.total_turns_committed) || 0
      if h.right_slot.holds_potionomicon? && turns_now > @turns_at_book_gate_start
        @book_flip_satisfied = true
      end
    end
    if @book_flip_satisfied && d.conversation_paused? && d.active_conversation_gate == Dialog::GATE_GRAB_AND_FLIP_BOOK
      transition_stage!(Cutscene::Stage::FinaleDialog)
      # Keep E & R open during finale lines so player can keep flipping pages until `orb_tutorial9` unlocks everything
      unless @drop_throw_unlocked_early
        pol = Alchemy::TutorialGatePolicy.all_locked
        pol.allow_use_right = true
        pol.allow_secondary_right = true
        h.tutorial_gate_policy = pol
      end
      d.resume_conversation!
    end
  end

  private def sync_feed_and_shake_policy!(hands : PlayerHands?) : Void
    return unless h = hands
    pol = Alchemy::TutorialGatePolicy.all_locked
    orb = h.left_slot.orb
    if h.right_slot.holds_ingredient?
      # Step 3a: Hold E to drag ingredient onto the Left-Hand Orb
      pol.allow_use_right = true
    elsif orb && !orb.pending_ingredients.empty?
      # Step 3b: Hold Q and shake the Orb (Tab & extra pickups stay locked so player cannot dump or double-Demonweed explode!)
      pol.allow_use_left = true
    elsif orb && orb.current_substance_id.nil? && orb.pending_ingredients.empty?
      # Safety recovery: if somehow both right hand and orb were empty, re-allow grabbing 1 ingredient so tutorial can never stick
      pol.allow_right_pickup_ingredient = true
    end
    h.tutorial_gate_policy = pol
  end

  private def sync_book_gate_policy!(hands : PlayerHands) : Void
    return if @drop_throw_unlocked_early
    pol = Alchemy::TutorialGatePolicy.all_locked
    if hands.right_slot.holds_potionomicon?
      # Holding the Potionomicon: lock throwing it away, allow E (toggle open) & R (auto-open / flip page)!
      pol.allow_use_right = true
      pol.allow_secondary_right = true
    else
      # Allow either dropping the newly brewed flask via RMB OR right-clicking directly on WorldPotionomicon to swap in 1 click!
      pol.allow_right_throw = hands.right_slot.holds_ingredient?
      pol.allow_right_pickup_potionomicon = true
      pol.allow_smart_book_swap = true
    end
    hands.tutorial_gate_policy = pol
  end

  private def unlock_move_and_look!(player : SUCC?, hands : PlayerHands?) : Void
    return if @move_look_unlocked
    @move_look_unlocked = true
    restore_upright_player_pose!(player)
    apply_player_movement_and_look_locks!(player, hands, move_locked: false, look_locked: false)
    if (p = player) && !p.pointer.null? && p.alive?
      @prev_player_pos = p.is_inside_tree ? p.global_position : p.position
      @prev_player_yaw = p.rotation.y
      @prev_cam_pitch = p.camera_rig.try(&.rotation.x) || 0.0_f32
      @has_prev_pose_sample = true
    end
  end

  private def apply_player_movement_and_look_locks!(
    player : SUCC?,
    hands : PlayerHands?,
    move_locked : Bool,
    look_locked : Bool,
  ) : Void
    if (p = player) && (!Godot::Bridge.init_done? || (!p.pointer.null? && p.alive?))
      p.movement_suppressed = move_locked
      p.mouse_look_suppressed = look_locked
      p.velocity = Godot::Vector3.zero if move_locked && !p.pointer.null?
    end
    hands.try(&.set_external_mouse_look_locked!(look_locked))
  end

  private def apply_camera_floor_pose!(player : SUCC?) : Void
    return unless (p = player) && !p.pointer.null? && p.alive?
    if (rig = p.camera_rig) && !rig.pointer.null? && rig.alive?
      rig.base_y = @current_camera_height
      rot = rig.rotation
      rig.rotation = Godot::Vector3.new(@current_camera_pitch_rad, rot.y, 0.0_f32)
      if (cam = rig.camera) && !cam.pointer.null? && cam.alive?
        cam.rotation = Godot::Vector3.new(0.0_f32, 0.0_f32, @current_camera_roll_rad)
      end
    end
  end

  private def restore_upright_player_pose!(player : SUCC?) : Void
    return unless p = player
    p.movement_suppressed = false
    p.mouse_look_suppressed = false
    return if p.pointer.null? || !p.alive?
    if (rig = p.camera_rig) && !rig.pointer.null? && rig.alive?
      rig.base_y = @standing_target_height
      rot = rig.rotation
      rig.rotation = Godot::Vector3.new(0.0_f32, rot.y, 0.0_f32)
      if (cam = rig.camera) && !cam.pointer.null? && cam.alive?
        cam.rotation = Godot::Vector3.zero
      end
    end
  end

  private def sample_live_player_look_and_walk!(player : SUCC?) : Void
    return unless (p = player) && !p.pointer.null? && p.alive?
    pos_now = p.is_inside_tree ? p.global_position : p.position
    yaw_now = p.rotation.y
    pitch_now = p.camera_rig.try(&.rotation.x) || 0.0_f32

    if @has_prev_pose_sample
      dx = pos_now.x - @prev_player_pos.x
      dz = pos_now.z - @prev_player_pos.z
      horiz_step = Math.sqrt(dx * dx + dz * dz).to_f32
      if horiz_step.finite? && horiz_step > 0.0005_f32 && horiz_step < 3.0_f32
        @accumulated_walk_dist += horiz_step
      end

      dyaw = Math.atan2(Math.sin(yaw_now - @prev_player_yaw), Math.cos(yaw_now - @prev_player_yaw)).to_f32.abs
      dpitch = (pitch_now - @prev_cam_pitch).abs
      look_step = dyaw + dpitch
      if look_step.finite? && look_step > 0.0005_f32
        @accumulated_look_rad += look_step
      end
    else
      @has_prev_pose_sample = true
    end

    @prev_player_pos = pos_now
    @prev_player_yaw = yaw_now
    @prev_cam_pitch = pitch_now
  end

  private def absorb_world_orb_into_left_hand!(hands : PlayerHands, world_root : Godot::Node?) : Void
    if hands.left_slot.holds_orb?
      if w_orb = find_world_potion_orb(world_root)
        w_orb.queue_free if !w_orb.pointer.null? && w_orb.alive?
      end
      return
    end

    # If Left Hand somehow held something else, clear it before equipping the tutorial Orb
    unless hands.left_slot.empty?
      hands.left_slot.clear_item!(preserve_motion: false)
    end

    snap = Alchemy::OrbBrewSnapshot.new
    if w_orb = find_world_potion_orb(world_root)
      snap = w_orb.brew_snapshot
      w_orb.queue_free if !w_orb.pointer.null? && w_orb.alive?
    end
    hands.equip_orb!(Alchemy::HandSide::Left, snap)
    active_dialog.try(&.transfer_potion_orb_to_held!)
  end

  private def find_world_potion_orb(root_opt : Godot::Node?) : WorldPotionOrb?
    root = root_opt || (!@pointer.null? && alive? ? get_parent : nil)
    return nil unless root && !root.pointer.null? && root.alive?
    found = root.find_children("*", "WorldPotionOrb", true, false)
    i = 0_i64
    while i < found.size
      if worb = found[i].godot_as?(WorldPotionOrb)
        return worb if worb.alive? && !worb.is_queued_for_deletion
      end
      i += 1
    end
    nil
  end

  private def ensure_eye_overlay!(world_root : Godot::Node?) : EyeOpenOverlay?
    if existing = @eye_overlay
      return existing if existing.pointer.null? || existing.alive?
    end
    if !@pointer.null? && alive? && Godot::Bridge.init_done?
      host = world_root || get_parent || self
      if !host.pointer.null? && host.alive?
        if found = host.get_node_or_null("EyeOpenOverlay").try(&.godot_as?(EyeOpenOverlay))
          if found.alive?
            @eye_overlay = found
            return found
          end
        end
        ov = Godot.create(EyeOpenOverlay)
        ov.set_name("EyeOpenOverlay")
        host.add_child(ov)
        @eye_overlay = ov
        return ov
      end
    else
      ov = EyeOpenOverlay.new
      @eye_overlay = ov
      return ov
    end
    nil
  end

  private def ensure_objective_overlay!(world_root : Godot::Node? = nil) : TutorialObjectiveOverlay?
    if existing = @objective_overlay
      return existing if existing.pointer.null? || existing.alive?
    end
    if !@pointer.null? && alive? && Godot::Bridge.init_done?
      host = world_root || get_parent || self
      if !host.pointer.null? && host.alive?
        if found = host.get_node_or_null("TutorialObjectiveOverlay").try(&.godot_as?(TutorialObjectiveOverlay))
          if found.alive?
            @objective_overlay = found
            return found
          end
        end
        ov = Godot.create(TutorialObjectiveOverlay)
        ov.set_name("TutorialObjectiveOverlay")
        host.add_child(ov)
        @objective_overlay = ov
        return ov
      end
    else
      ov = TutorialObjectiveOverlay.new
      @objective_overlay = ov
      return ov
    end
    nil
  end

  private def resolve_current_objective_text(hands : PlayerHands?) : String
    return "" unless active?
    return "" if @drop_throw_unlocked_early || @stage == Cutscene::Stage::FinaleDialog

    if @move_look_unlocked && !@move_look_satisfied
      looked = @accumulated_look_rad >= LOOK_THRESHOLD_RAD
      walked = @accumulated_walk_dist >= WALK_THRESHOLD_M
      if looked && !walked
        return "Use WASD to walk around the spire"
      elsif walked && !looked
        return "Move the mouse to look around"
      else
        return "Move the mouse to look around and use WASD to walk"
      end
    end

    if (@grab_gate_armed || @stage == Cutscene::Stage::WaitGrabIngredient) && !@grab_ingredient_satisfied
      return "Right-Click an ingredient to grab it with your right hand"
    end

    if @stage == Cutscene::Stage::WaitFeedAndShake && !@feed_and_shake_satisfied
      if h = hands
        if h.right_slot.holds_ingredient?
          return "Hold E and drag the ingredient to the Orb's mouth"
        elsif (orb = h.left_slot.orb) && !orb.pending_ingredients.empty?
          return "Hold Q and move the mouse to shake the Orb"
        end
      end
      return "Right-Click an ingredient to grab it with your right hand"
    end

    if (@extract_gate_armed || @stage == Cutscene::Stage::WaitExtractTab) && @feed_and_shake_satisfied && !@extract_tab_satisfied
      return "Press Tab to extract the potion from the Orb"
    end

    if (@book_gate_armed || @stage == Cutscene::Stage::WaitBookFlip) && !@book_flip_satisfied
      if (h = hands) && h.right_slot.holds_potionomicon?
        if h.right_slot.book_open
          return "Press R (or hold R and drag) to flip a page in the Potionomicon"
        else
          return "Press R to open and flip through the Potionomicon"
        end
      end
      return "Right-Click the Potionomicon on the table to grab it"
    end

    ""
  end

  private def sync_objective_banner!(hands : PlayerHands?, dt : Float32) : Void
    next_obj = resolve_current_objective_text(hands)
    @current_objective_text = next_obj
    if ov = ensure_objective_overlay!
      ov.set_skip_prompt_state!(active?, @skip_hold_progress)
      ov.set_objective!(next_obj, immediate: dt <= 0.0001_f32)
      ov.step_visual!(dt) if dt > 0.0001_f32
    end
  end

  private def active_dialog : DialogHandler?
    @dialog_override || DialogHandler.instance
  end

  private def resolve_dialog(world_root : Godot::Node? = nil) : DialogHandler?
    if ov = @dialog_override
      return ov
    end
    if inst = DialogHandler.instance
      return inst
    end
    if (w = world_root) && !w.pointer.null? && w.alive?
      return DialogHandler.ensure_in_tree!(w)
    end
    if !@pointer.null? && alive?
      return DialogHandler.ensure_in_tree!(self)
    end
    nil
  end

  private def resolve_player(world_root : Godot::Node? = nil) : SUCC?
    if ov = @player_override
      return ov
    end
    root = world_root || (!@pointer.null? && alive? ? get_parent : nil)
    return nil unless root && !root.pointer.null? && root.alive?
    if mn = root.godot_as?(MainNode)
      return mn.find_world_player
    end
    if direct = root.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))
      return direct if direct.alive?
    end
    found = root.find_children("*", "SUCC", true, false)
    return found[0].godot_as?(SUCC) if found.size > 0
    nil
  end

  private def resolve_hands(player : SUCC?, world_root : Godot::Node? = nil) : PlayerHands?
    if ov = @hands_override
      return ov
    end
    if (p = player) && !p.pointer.null? && p.alive?
      if ph = p.get_node_or_null("PlayerHands").try(&.godot_as?(PlayerHands))
        return ph if ph.alive?
      end
    end
    root = world_root || (!@pointer.null? && alive? ? get_parent : nil)
    if root && !root.pointer.null? && root.alive?
      found = root.find_children("*", "PlayerHands", true, false)
      return found[0].godot_as?(PlayerHands) if found.size > 0
    end
    nil
  end

  private def transition_stage!(next_stage : Cutscene::Stage) : Void
    return if @stage == next_stage
    @stage = next_stage
    if !@pointer.null? && alive?
      emit(stage_changed, next_stage.value)
    end
  end
end
