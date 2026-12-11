# ==============================================================================
# Dialog System — `DialogLine`, `Conversation`, Character Slots & `DialogHandler`
# ==============================================================================
# Manages character voice playback, sequential multi-character conversations,
# anti-oversounding priority arbitration, on-screen subtitles, and real-time
# bus-peak audio visualization for the Potion Orb (`PotionOrb` & `WorldPotionOrb`),
# Wizard, and Demon Orb.

module Dialog
  POTION_ORB_BUS = "PotionOrbVoice"
  WIZARD_BUS     = "WizardVoice"
  DEMON_ORB_BUS  = "DemonOrbVoice"

  CHARACTER_BUSES = {
    POTION_ORB_BUS,
    WIZARD_BUS,
    DEMON_ORB_BUS,
  }

  enum Character : Int64
    PotionOrb = 0
    Wizard    = 1
    DemonOrb  = 2

    def display_name : String
      case self
      when PotionOrb then "Potion Orb"
      when Wizard    then "Wizard"
      when DemonOrb  then "Demon Orb"
      else                "Unknown"
      end
    end

    def bus_name : String
      case self
      when PotionOrb then POTION_ORB_BUS
      when Wizard    then WIZARD_BUS
      when DemonOrb  then DEMON_ORB_BUS
      else                POTION_ORB_BUS
      end
    end

    def subtitle_color : Godot::Color
      case self
      when PotionOrb then Godot::Color.new(0.45_f32, 0.95_f32, 0.80_f32, 1.0_f32)
      when Wizard    then Godot::Color.new(0.96_f32, 0.82_f32, 0.42_f32, 1.0_f32)
      when DemonOrb  then Godot::Color.new(0.96_f32, 0.36_f32, 0.46_f32, 1.0_f32)
      else                Godot::Color.new(0.92_f32, 0.92_f32, 0.92_f32, 1.0_f32)
      end
    end
  end

  enum Priority : Int64
    AmbientBark     = 0 # Opposite-hand pickup comments (`ooo_*`, `ugh_*`)
    ActionReaction  = 1 # Eating ingredients (`tastes_like_*`) & thrown orb hits (`oof`, `owwie`, `ouch`)
    OutcomeReaction = 2 # Brew immediately turning into `failed_brew`
    Conversation    = 3 # Multi-line `Conversation` playback
  end

  struct LineUsageRecord
    property times_played : Int32 = 0
    property last_played_clock : Float32 = -10_000.0_f32
    property skipped_triggers : Int32 = 0
  end

  @@audio_cache = Hash(String, Godot::AudioStream).new
  @@audio_hook_registered : Bool = false

  private def self.ensure_audio_shutdown_hook! : Void
    return if @@audio_hook_registered
    @@audio_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@audio_cache.clear
    end
  end

  def self.load_audio_safe(res_path : String) : Godot::AudioStream?
    clean = res_path.strip
    return nil if clean.empty? || !Godot::Bridge.init_done?
    ensure_audio_shutdown_hook!

    if cached = @@audio_cache[clean]?
      return cached if !cached.pointer.null? && cached.alive?
    end

    if Godot::ResourceLoader.exists(clean)
      res = Godot::ResourceLoader.load(clean)
      if !res.pointer.null?
        if stream = res.godot_as?(Godot::AudioStream)
          @@audio_cache[clean] = stream
          return stream
        end
      end
    end
    nil
  end

  def self.ensure_character_buses! : Void
    return unless Godot::Bridge.init_done?
    GameSettings.ensure_audio_buses!
    send_target = Godot::AudioServer.get_bus_index(GameSettings::SFX_BUS) >= 0 ? GameSettings::SFX_BUS : GameSettings::MASTER_BUS

    CHARACTER_BUSES.each do |bus_name|
      idx = Godot::AudioServer.get_bus_index(bus_name)
      if idx < 0
        Godot::AudioServer.add_bus(-1_i64)
        new_idx = Godot::AudioServer.get_bus_count - 1_i64
        if new_idx >= 0
          Godot::AudioServer.set_bus_name(new_idx, bus_name)
          Godot::AudioServer.set_bus_send(new_idx, send_target)
        end
      end
    end
  end
end

# Single spoken voice line pairing an `AudioStream` with a subtitle `caption` and `speaker`.
@[Tool]
resource DialogLine < Resource do
  @[Export]
  property line_id : String = ""

  @[Export]
  property speaker : Dialog::Character = Dialog::Character::PotionOrb

  @[Export]
  property audio_stream : Godot::AudioStream? = nil

  @[Export]
  property audio_path : String = ""

  @[ExportMultiline]
  property caption : String = ""

  @[Export(range: -24.0_f32..12.0_f32, step: 0.5_f32)]
  property volume_db : Float32 = 0.0_f32

  @[Export(range: 0.0_f32..3.0_f32, step: 0.05_f32)]
  property post_delay : Float32 = 0.12_f32

  @[Export(range: 0.20_f32..20.0_f32, step: 0.05_f32)]
  property fallback_duration : Float32 = 1.60_f32

  @[ExportGroup("Auto Repeat Throttling")]
  @[Export(range: -1.0_f32..300.0_f32, step: 0.5_f32)]
  property repeat_cooldown_sec : Float32 = -1.0_f32

  @[Export(range: -1_i64..20_i64, step: 1_i64)]
  property repeat_skip_triggers : Int64 = -1_i64

  def has_custom_repeat_policy? : Bool
    @repeat_cooldown_sec >= 0.0_f32 || @repeat_skip_triggers >= 0_i64
  end

  def self.build(
    line_id : String,
    caption : String,
    audio_path : String = "",
    speaker : Dialog::Character = Dialog::Character::PotionOrb,
    volume_db : Float32 = 0.0_f32,
    post_delay : Float32 = 0.10_f32,
    fallback_duration : Float32 = 1.50_f32,
  ) : DialogLine
    inst = Godot::Bridge.init_done? ? DialogLine.create : DialogLine.new
    inst.line_id = line_id
    inst.caption = caption
    inst.audio_path = audio_path
    inst.speaker = speaker
    inst.volume_db = volume_db
    inst.post_delay = post_delay
    inst.fallback_duration = fallback_duration
    if Godot::Bridge.init_done? && !audio_path.empty?
      inst.audio_stream = Dialog.load_audio_safe(audio_path)
    end
    inst
  end

  def effective_id : String
    clean = @line_id.strip
    return clean unless clean.empty?
    if !@audio_path.strip.empty?
      base = File.basename(@audio_path.strip)
      ext = File.extname(base)
      return ext.empty? ? base : base[0...(base.size - ext.size)]
    end
    "dialog_line"
  end

  def resolve_audio_stream : Godot::AudioStream?
    if s = @audio_stream
      return s if !s.pointer.null? && s.alive?
    end
    if !@audio_path.strip.empty?
      if loaded = Dialog.load_audio_safe(@audio_path)
        @audio_stream = loaded
        return loaded
      end
    end
    nil
  end

  def effective_duration : Float32
    if Godot::Bridge.init_done?
      if s = resolve_audio_stream
        len = (s.get_length.to_f32 rescue 0.0_f32)
        return len if len.finite? && len > 0.05_f32
      end
    end
    @fallback_duration.clamp(0.20_f32, 30.0_f32)
  end
end

# Sequential multi-line dialog conversation across `PotionOrb`, `Wizard`, and `DemonOrb`.
@[Tool]
resource Conversation < Resource do
  @[Export]
  property conversation_id : String = ""

  @[Export]
  property lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property interruptible : Bool = false

  def self.build(
    conversation_id : String,
    lines : ::Array(DialogLine),
    interruptible : Bool = false,
  ) : Conversation
    inst = Godot::Bridge.init_done? ? Conversation.create : Conversation.new
    inst.conversation_id = conversation_id
    inst.lines = lines
    inst.interruptible = interruptible
    inst
  end

  def empty? : Bool
    @lines.empty?
  end
end

# Central dialog arbitrator, character-slot audio router, subtitle controller,
# and Potion Orb real-time voice audio-visualizer meter.
@[Tool]
node DialogHandler < Node do
  IMPACT_BARK_COOLDOWN = 0.34_f32
  SUBTITLE_FADE_IN_SEC = 0.10_f32
  SUBTITLE_HOLD_AFTER  = 0.28_f32
  SUBTITLE_FADE_OUT    = 0.28_f32

  SUBTITLE_MAX_TEXT_WIDTH    = 360.0_f32
  SUBTITLE_SPEAKER_FONT_SIZE =  10_i64
  SUBTITLE_CAPTION_FONT_SIZE =  13_i64
  SUBTITLE_PAD_H             =  11_i64
  SUBTITLE_PAD_V             =   5_i64

  DEFAULT_AMBIENT_REPEAT_COOLDOWN_SEC   = 75.0_f32
  DEFAULT_AMBIENT_REPEAT_SKIP_TRIGGERS  = 2_i64
  DEFAULT_REACTION_REPEAT_COOLDOWN_SEC  = 40.0_f32
  DEFAULT_REACTION_REPEAT_SKIP_TRIGGERS = 2_i64

  signal line_started(line_id : String, speaker : Int64, caption : String)
  signal line_finished(line_id : String, speaker : Int64)
  signal conversation_started(conversation_id : String)
  signal conversation_finished(conversation_id : String)

  @[Export]
  property subtitles_enabled : Bool = true

  @[ExportGroup("Auto Repeat Throttling")]
  @[Export(range: 0.0_f32..300.0_f32, step: 1.0_f32)]
  property ambient_repeat_cooldown_sec : Float32 = DEFAULT_AMBIENT_REPEAT_COOLDOWN_SEC

  @[Export(range: 0_i64..20_i64, step: 1_i64)]
  property ambient_repeat_skip_triggers : Int64 = DEFAULT_AMBIENT_REPEAT_SKIP_TRIGGERS

  @[Export(range: 0.0_f32..300.0_f32, step: 1.0_f32)]
  property reaction_repeat_cooldown_sec : Float32 = DEFAULT_REACTION_REPEAT_COOLDOWN_SEC

  @[Export(range: 0_i64..20_i64, step: 1_i64)]
  property reaction_repeat_skip_triggers : Int64 = DEFAULT_REACTION_REPEAT_SKIP_TRIGGERS

  @[ExportGroup("Speakers")]
  @[Export]
  property potion_orb_speaker_3d : Godot::Node3D? = nil

  @[Export]
  property wizard_speaker_3d : Godot::Node3D? = nil

  @[Export]
  property demon_orb_speaker_3d : Godot::Node3D? = nil

  getter active_line : DialogLine? = nil
  getter active_conversation : Conversation? = nil
  getter conversation_line_index : Int32 = 0
  getter active_priority : Dialog::Priority = Dialog::Priority::AmbientBark
  getter? active_is_impact_bark : Bool = false
  getter? active_is_spatial_3d : Bool = false
  getter active_source_3d : Godot::Node3D? = nil
  getter orb_voice_level : Float32 = 0.0_f32
  getter current_subtitle_text : String = ""
  getter current_subtitle_speaker : Dialog::Character = Dialog::Character::PotionOrb
  getter subtitle_alpha : Float32 = 0.0_f32
  getter last_played_line_id : String = ""
  getter total_lines_played : Int32 = 0
  getter dialog_clock : Float32 = 0.0_f32

  @active_elapsed : Float32 = 0.0_f32
  @active_duration : Float32 = 0.0_f32
  @post_delay_remaining : Float32 = 0.0_f32
  @waiting_post_delay : Bool = false
  @impact_cooldown : Float32 = 0.0_f32
  @live_player_active : Bool = false
  @synth_phase : Float32 = 0.0_f32
  @voice_level_override : Float32 = -1.0_f32
  @line_usage : Hash(String, Dialog::LineUsageRecord) = Hash(String, Dialog::LineUsageRecord).new

  @subtitle_fade_timer : Float32 = 0.0_f32
  @subtitle_lingering : Bool = false
  @last_fitted_subtitle : String = ""

  # Per-character 2D & 3D `AudioStreamPlayer` slots (`PotionOrb`, `Wizard`, `DemonOrb`)
  @players_2d : Hash(Dialog::Character, Godot::AudioStreamPlayer) = Hash(Dialog::Character, Godot::AudioStreamPlayer).new
  @players_3d : Hash(Dialog::Character, Godot::AudioStreamPlayer3D) = Hash(Dialog::Character, Godot::AudioStreamPlayer3D).new

  # Subtitle UI nodes
  @subtitle_layer : Godot::CanvasLayer? = nil
  getter subtitle_panel : Godot::PanelContainer? = nil
  @subtitle_panel_style : Godot::StyleBoxFlat? = nil
  getter subtitle_speaker_label : Godot::Label? = nil
  getter subtitle_caption_label : Godot::Label? = nil

  @@active_instance : DialogHandler? = nil
  @@shutdown_registered : Bool = false

  protected def self.register_shutdown_cleanup! : Void
    return if @@shutdown_registered
    @@shutdown_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@active_instance = nil
    end
  end

  def self.instance : DialogHandler?
    if (inst = @@active_instance)
      if inst.pointer.null?
        return inst
      elsif inst.alive?
        return inst
      else
        @@active_instance = nil
      end
    end
    nil
  end

  def self.instance=(handler : DialogHandler?) : DialogHandler?
    register_shutdown_cleanup! if Godot::Bridge.init_done?
    @@active_instance = handler
  end

  def self.ensure_in_tree!(parent : Godot::Node) : DialogHandler?
    return nil if parent.pointer.null? || !parent.alive? || !Godot::Bridge.init_done?
    register_shutdown_cleanup!
    if (existing = instance) && !existing.pointer.null? && existing.alive? && existing.is_inside_tree
      return existing
    end
    if found = parent.get_node_or_null("DialogHandler").try(&.godot_as?(DialogHandler))
      if found.alive?
        @@active_instance = found
        return found
      end
    end
    created = Godot.create(DialogHandler)
    created.set_name("DialogHandler")
    parent.add_child(created)
    @@active_instance = created
    created
  end

  def _ready : Void
    return if Godot.editor_hint?
    DialogHandler.register_shutdown_cleanup!
    Dialog.ensure_character_buses!
    build_character_audio_slots!
    build_subtitle_overlay!
    @@active_instance = self
    set_process(true)
  end

  def _exit_tree : Void
    if @@active_instance.same?(self)
      @@active_instance = nil
    end
  end

  def set_voice_level_override!(level : Float32) : Void
    @voice_level_override = level
    if level >= 0.0_f32
      @orb_voice_level = level.clamp(0.0_f32, 1.5_f32)
    end
  end

  def clear_voice_level_override! : Void
    @voice_level_override = -1.0_f32
  end

  # Binds or clears the 3D world speaker node for `PotionOrb`, `Wizard`, or `DemonOrb`.
  def bind_character_speaker_3d!(character : Dialog::Character, speaker_node : Godot::Node3D?) : Void
    case character
    when Dialog::Character::PotionOrb
      @potion_orb_speaker_3d = speaker_node
    when Dialog::Character::Wizard
      @wizard_speaker_3d = speaker_node
    when Dialog::Character::DemonOrb
      @demon_orb_speaker_3d = speaker_node
    end
  end

  def character_speaker_3d(character : Dialog::Character) : Godot::Node3D?
    node = case character
           when Dialog::Character::PotionOrb then @potion_orb_speaker_3d
           when Dialog::Character::Wizard    then @wizard_speaker_3d
           when Dialog::Character::DemonOrb  then @demon_orb_speaker_3d
           else                                   nil
           end
    if n = node
      return n if !Godot::Bridge.init_done? || (!n.pointer.null? && n.alive?)
    end
    nil
  end

  def player_2d_for(character : Dialog::Character) : Godot::AudioStreamPlayer?
    @players_2d[character]?
  end

  def player_3d_for(character : Dialog::Character) : Godot::AudioStreamPlayer3D?
    @players_3d[character]?
  end

  def speaking? : Bool
    !@active_line.nil? || !@active_conversation.nil?
  end

  def character_speaking?(character : Dialog::Character) : Bool
    if line = @active_line
      return !@waiting_post_delay && line.speaker == character
    end
    false
  end

  def in_conversation? : Bool
    !@active_conversation.nil?
  end

  def line_play_count(line_id : String) : Int32
    clean = line_id.strip
    return 0 if clean.empty?
    @line_usage[clean]?.try(&.times_played) || 0
  end

  def line_skipped_count(line_id : String) : Int32
    clean = line_id.strip
    return 0 if clean.empty?
    @line_usage[clean]?.try(&.skipped_triggers) || 0
  end

  def has_said_line?(line_id : String) : Bool
    line_play_count(line_id) > 0
  end

  def reset_spoken_history! : Void
    @line_usage.clear
    @dialog_clock = 0.0_f32
  end

  def advance_dialog_clock!(seconds : Float32) : Void
    @dialog_clock += Math.max(seconds, 0.0_f32)
  end

  # Arbitrates and plays a single `DialogLine`. Returns `true` if accepted and started,
  # or `false` if suppressed to prevent oversounding / overusing repeated automatic barks.
  def play_line(
    line : DialogLine,
    priority : Dialog::Priority = Dialog::Priority::ActionReaction,
    source_3d : Godot::Node3D? = nil,
    is_impact_bark : Bool = false,
    track_auto_repeat : Bool = false,
  ) : Bool
    if is_impact_bark && @impact_cooldown > 0.001_f32
      return false
    end

    if track_auto_repeat || line.has_custom_repeat_policy?
      unless allow_auto_line_trigger?(line, priority)
        return false
      end
    end

    unless can_start_single_line?(line.speaker, priority, is_impact_bark)
      return false
    end

    # Cancel any preempted lower-priority single line cleanly so two streams NEVER overlap
    stop_all_audio_players!
    @active_conversation = nil
    @conversation_line_index = 0
    @waiting_post_delay = false
    @post_delay_remaining = 0.0_f32

    @impact_cooldown = IMPACT_BARK_COOLDOWN if is_impact_bark
    start_line_internal!(line, priority, source_3d, is_impact_bark)
    true
  end

  # Starts a multi-line `Conversation` across `PotionOrb`, `Wizard`, and `DemonOrb`.
  def play_conversation(
    conv : Conversation,
    force_replace : Bool = false,
  ) : Bool
    return false if conv.empty?

    if existing = @active_conversation
      return false unless force_replace || existing.interruptible
    end

    stop_all_audio_players!
    @active_conversation = conv
    @conversation_line_index = 0
    @waiting_post_delay = false
    @post_delay_remaining = 0.0_f32

    if !@pointer.null? && alive?
      emit(conversation_started, conv.conversation_id)
    end

    first_line = conv.lines[0]
    start_line_internal!(first_line, Dialog::Priority::Conversation, nil, false)
    true
  end

  # Fixed-arity Godot ClassDB bindings so GDScript, AnimationPlayer, and map triggers
  # can invoke `DialogHandler` directly alongside Crystal callers.
  def play_dialog_line(line : DialogLine) : Bool
    play_line(line, Dialog::Priority::ActionReaction, nil, false)
  end

  def play_dialog_line_with_priority(line : DialogLine, priority_raw : Int64) : Bool
    prio = case priority_raw
           when 0_i64 then Dialog::Priority::AmbientBark
           when 2_i64 then Dialog::Priority::OutcomeReaction
           when 3_i64 then Dialog::Priority::Conversation
           else            Dialog::Priority::ActionReaction
           end
    play_line(line, prio, nil, false)
  end

  def play_dialog_line_at(line : DialogLine, source_3d : Godot::Node3D) : Bool
    play_line(line, Dialog::Priority::ActionReaction, source_3d, false)
  end

  def play_dialog_conversation(conv : Conversation) : Bool
    play_conversation(conv, false)
  end

  def get_orb_voice_level : Float64
    @orb_voice_level.to_f64
  end

  def get_current_subtitle_text : String
    @current_subtitle_text
  end

  def stop_all! : Void
    stop_all_audio_players!
    @active_line = nil
    @active_conversation = nil
    @conversation_line_index = 0
    @waiting_post_delay = false
    @post_delay_remaining = 0.0_f32
    @active_is_impact_bark = false
    @active_is_spatial_3d = false
    @active_source_3d = nil
    @orb_voice_level = 0.0_f32 if @voice_level_override < 0.0_f32
    @subtitle_lingering = false
    @subtitle_alpha = 0.0_f32
    sync_subtitle_widgets!
  end

  # Seamlessly hands off an active Potion Orb voice line from 2D HUD (`PotionOrb`)
  # to a newly dropped/thrown 3D `WorldPotionOrb` at the exact playback timestamp.
  def transfer_potion_orb_to_world!(world_orb : Godot::Node3D) : Void
    return if world_orb.pointer.null? || !world_orb.alive?
    @potion_orb_speaker_3d = world_orb
    return unless (line = @active_line) && line.speaker == Dialog::Character::PotionOrb && !@waiting_post_delay
    return if @active_is_spatial_3d

    p2d = @players_2d[Dialog::Character::PotionOrb]?
    p3d = @players_3d[Dialog::Character::PotionOrb]?
    @active_source_3d = world_orb
    @active_is_spatial_3d = true
    sync_active_3d_position!

    if p2d && p3d && !p2d.pointer.null? && p2d.alive? && !p3d.pointer.null? && p3d.alive?
      if p2d.is_playing
        pos = p2d.get_playback_position
        stream = line.resolve_audio_stream
        p2d.stop
        if stream
          p3d.set_stream(stream)
          p3d.set_volume_db(line.volume_db.to_f64)
          p3d.play(pos)
        end
      end
    end
  end

  # Seamlessly hands off an active 3D `WorldPotionOrb` voice line back to 2D HUD
  # when the player catches or picks up the speaking orb!
  def transfer_potion_orb_to_held! : Void
    @potion_orb_speaker_3d = nil
    return unless (line = @active_line) && line.speaker == Dialog::Character::PotionOrb && !@waiting_post_delay
    return unless @active_is_spatial_3d

    p2d = @players_2d[Dialog::Character::PotionOrb]?
    p3d = @players_3d[Dialog::Character::PotionOrb]?
    @active_source_3d = nil
    @active_is_spatial_3d = false

    if p2d && p3d && !p2d.pointer.null? && p2d.alive? && !p3d.pointer.null? && p3d.alive?
      if p3d.is_playing
        pos = p3d.get_playback_position
        stream = line.resolve_audio_stream
        p3d.stop
        if stream
          p2d.set_stream(stream)
          p2d.set_volume_db(line.volume_db.to_f64)
          p2d.play(pos)
        end
      end
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_dialog!(delta.to_f32)
  end

  # Deterministic simulation tick callable directly in headless unit specs & Godot runtime.
  def step_dialog!(dt : Float32) : Void
    return if dt <= 0.0_f32
    @dialog_clock += dt
    clamped_dt = Math.min(dt, 0.10_f32)

    if @impact_cooldown > 0.0_f32
      @impact_cooldown = Math.max(0.0_f32, @impact_cooldown - clamped_dt)
    end

    sync_active_3d_position!

    if line = @active_line
      if @waiting_post_delay
        @post_delay_remaining -= clamped_dt
        if @post_delay_remaining <= 0.0_f32
          advance_after_post_delay!
        end
      else
        @active_elapsed += clamped_dt
        stream_done = false
        if @live_player_active && !dummy_audio_driver?
          if @active_elapsed >= 0.08_f32 && !active_character_player_playing?(line.speaker)
            stream_done = true
          end
        end
        if @active_elapsed >= @active_duration
          stream_done = true
        end

        if stream_done
          finish_current_line!(line)
        end
      end
    end

    update_orb_voice_visualizer!(clamped_dt)
    update_subtitle_envelope!(clamped_dt)
  end

  private def default_repeat_cooldown_for(priority : Dialog::Priority) : Float32
    case priority
    when Dialog::Priority::AmbientBark    then Math.max(@ambient_repeat_cooldown_sec, 0.0_f32)
    when Dialog::Priority::ActionReaction then Math.max(@reaction_repeat_cooldown_sec, 0.0_f32)
    else                                       0.0_f32
    end
  end

  private def default_repeat_skips_for(priority : Dialog::Priority) : Int32
    case priority
    when Dialog::Priority::AmbientBark    then Math.max(@ambient_repeat_skip_triggers.to_i32, 0)
    when Dialog::Priority::ActionReaction then Math.max(@reaction_repeat_skip_triggers.to_i32, 0)
    else                                       0
    end
  end

  # First usage (`times_played == 0`) is always allowed immediately.
  # Subsequent usages of an automatically said line require `elapsed >= cooldown_sec`
  # AND either `skipped_triggers >= min_skips` or a long idle pause (`elapsed >= cooldown_sec * 2`).
  private def allow_auto_line_trigger?(line : DialogLine, priority : Dialog::Priority) : Bool
    lid = line.effective_id
    rec = @line_usage[lid]? || Dialog::LineUsageRecord.new
    return true if rec.times_played == 0

    cooldown_sec = line.repeat_cooldown_sec >= 0.0_f32 ? line.repeat_cooldown_sec : default_repeat_cooldown_for(priority)
    min_skips = line.repeat_skip_triggers >= 0_i64 ? line.repeat_skip_triggers.to_i32 : default_repeat_skips_for(priority)
    return true if cooldown_sec <= 0.001_f32 && min_skips <= 0

    elapsed = @dialog_clock - rec.last_played_clock
    long_idle_ready = cooldown_sec > 0.001_f32 && elapsed >= cooldown_sec * 2.0_f32
    periodic_ready = elapsed >= cooldown_sec && (rec.skipped_triggers >= min_skips || long_idle_ready)

    if periodic_ready
      true
    else
      rec.skipped_triggers += 1
      @line_usage[lid] = rec
      false
    end
  end

  private def record_line_spoken!(line_id : String) : Void
    clean = line_id.strip
    return if clean.empty?
    rec = @line_usage[clean]? || Dialog::LineUsageRecord.new
    rec.times_played += 1
    rec.last_played_clock = @dialog_clock
    rec.skipped_triggers = 0
    @line_usage[clean] = rec
  end

  private def can_start_single_line?(
    speaker : Dialog::Character,
    priority : Dialog::Priority,
    is_impact_bark : Bool,
  ) : Bool
    # 1. Never step over an active uninterruptible Conversation!
    if conv = @active_conversation
      return false unless conv.interruptible && priority.value >= Dialog::Priority::OutcomeReaction.value
    end

    return true if @active_line.nil?

    # If we are only in the tiny post-line silence tail of a single bark, allow next reaction
    return true if @waiting_post_delay && @active_conversation.nil?

    cur_line = @active_line.not_nil!

    # 2. Never allow one character to talk over a DIFFERENT character!
    if cur_line.speaker != speaker
      return false
    end

    # 3. Same speaker arbitration:
    # - AmbientBark (`ooo_*`, `ugh_*`) never interrupts anything already playing.
    return false if priority == Dialog::Priority::AmbientBark

    # - Thrown impact barks (`oof`, `owwie`, `ouch`) do not cut off an already-playing
    #   impact bark or failed-brew scold; they only preempt a lingering pickup AmbientBark.
    if is_impact_bark
      return @active_priority == Dialog::Priority::AmbientBark
    end

    # - `OutcomeReaction` (`failed_brew`) preempts lower-priority `AmbientBark` or `ActionReaction`
    #   (`tastes_like_*`) on the orb itself so it fires the exact moment the brew fails!
    # - `ActionReaction` (`tastes_like_*` on eat) preempts `AmbientBark` (`ooo_*` pickup)
    #   or an older `tastes_like_*` when the player rapidly feeds consecutive ingredients!
    if priority.value > @active_priority.value
      return true
    end
    if priority == Dialog::Priority::ActionReaction && @active_priority == Dialog::Priority::ActionReaction && !@active_is_impact_bark
      return true
    end

    false
  end

  private def start_line_internal!(
    line : DialogLine,
    priority : Dialog::Priority,
    source_3d : Godot::Node3D?,
    is_impact_bark : Bool,
  ) : Void
    @active_line = line
    @active_priority = priority
    @active_is_impact_bark = is_impact_bark
    @active_elapsed = 0.0_f32
    @active_duration = line.effective_duration
    @waiting_post_delay = false
    @post_delay_remaining = 0.0_f32
    @live_player_active = false

    resolved_3d : Godot::Node3D? = nil
    if (s3 = source_3d) && (!Godot::Bridge.init_done? || (!s3.pointer.null? && s3.alive?))
      resolved_3d = s3
    elsif bound_3d = character_speaker_3d(line.speaker)
      resolved_3d = bound_3d
    end

    @active_source_3d = resolved_3d
    @active_is_spatial_3d = !resolved_3d.nil?

    if !@pointer.null? && alive? && Godot::Bridge.init_done?
      Dialog.ensure_character_buses!
      build_character_audio_slots! if @players_2d.empty?
      sync_active_3d_position!

      if stream = line.resolve_audio_stream
        if @active_is_spatial_3d && (p3 = @players_3d[line.speaker]?) && !p3.pointer.null? && p3.alive?
          p3.set_bus(line.speaker.bus_name)
          p3.set_stream(stream)
          p3.set_volume_db(line.volume_db.to_f64)
          p3.play(0.0_f64)
          @live_player_active = true
        elsif (p2 = @players_2d[line.speaker]?) && !p2.pointer.null? && p2.alive?
          p2.set_bus(line.speaker.bus_name)
          p2.set_stream(stream)
          p2.set_volume_db(line.volume_db.to_f64)
          p2.play(0.0_f64)
          @live_player_active = true
        end
      end
    end

    @last_played_line_id = line.effective_id
    @total_lines_played += 1
    record_line_spoken!(@last_played_line_id)

    cap = line.caption.strip
    if !cap.empty? && @subtitles_enabled
      @current_subtitle_text = cap
      @current_subtitle_speaker = line.speaker
      @subtitle_lingering = false
      @subtitle_fade_timer = 0.0_f32
      @subtitle_alpha = Math.max(@subtitle_alpha, 0.25_f32)
    else
      @current_subtitle_text = ""
      @subtitle_lingering = false
      @subtitle_alpha = 0.0_f32
    end
    sync_subtitle_widgets!

    if !@pointer.null? && alive?
      emit(line_started, line.effective_id, line.speaker.value, cap)
    end
  end

  private def finish_current_line!(line : DialogLine) : Void
    stop_all_audio_players!
    @live_player_active = false

    if !@pointer.null? && alive?
      emit(line_finished, line.effective_id, line.speaker.value)
    end

    if !@current_subtitle_text.empty?
      @subtitle_lingering = true
      @subtitle_fade_timer = SUBTITLE_HOLD_AFTER + SUBTITLE_FADE_OUT
    end

    delay = Math.max(line.post_delay, 0.0_f32)
    if @active_conversation && delay > 0.005_f32
      @waiting_post_delay = true
      @post_delay_remaining = delay
    else
      advance_after_post_delay!
    end
  end

  private def advance_after_post_delay! : Void
    @waiting_post_delay = false
    @post_delay_remaining = 0.0_f32

    if conv = @active_conversation
      next_idx = @conversation_line_index + 1
      if next_idx < conv.lines.size
        @conversation_line_index = next_idx
        next_line = conv.lines[next_idx]
        start_line_internal!(next_line, Dialog::Priority::Conversation, nil, false)
        return
      else
        cid = conv.conversation_id
        @active_conversation = nil
        @conversation_line_index = 0
        @active_line = nil
        @active_source_3d = nil
        @active_is_spatial_3d = false
        @active_is_impact_bark = false
        if !@pointer.null? && alive?
          emit(conversation_finished, cid)
        end
        return
      end
    end

    @active_line = nil
    @active_source_3d = nil
    @active_is_spatial_3d = false
    @active_is_impact_bark = false
  end

  private def sync_active_3d_position! : Void
    return unless @active_is_spatial_3d
    return unless (line = @active_line) && (src = @active_source_3d)
    return if src.pointer.null? || !src.alive?
    if (p3 = @players_3d[line.speaker]?) && !p3.pointer.null? && p3.alive?
      pos = src.is_inside_tree ? src.global_position : src.position
      if p3.is_inside_tree
        p3.global_position = pos + Godot::Vector3.new(0.0_f32, 0.18_f32, 0.0_f32)
      else
        p3.position = pos + Godot::Vector3.new(0.0_f32, 0.18_f32, 0.0_f32)
      end
    end
  end

  private def active_character_player_playing?(character : Dialog::Character) : Bool
    if @active_is_spatial_3d
      if (p3 = @players_3d[character]?) && !p3.pointer.null? && p3.alive?
        return p3.is_playing
      end
    else
      if (p2 = @players_2d[character]?) && !p2.pointer.null? && p2.alive?
        return p2.is_playing
      end
    end
    false
  end

  private def stop_all_audio_players! : Void
    @players_2d.each_value do |p|
      p.stop if !p.pointer.null? && p.alive? && p.is_playing
    end
    @players_3d.each_value do |p|
      p.stop if !p.pointer.null? && p.alive? && p.is_playing
    end
  end

  private def dummy_audio_driver? : Bool
    return true unless Godot::Bridge.init_done?
    drv = (Godot::AudioServer.get_driver_name rescue "").strip.downcase
    drv.empty? || drv == "dummy"
  end

  private def update_orb_voice_visualizer!(dt : Float32) : Void
    if @voice_level_override >= 0.0_f32
      @orb_voice_level = @voice_level_override.clamp(0.0_f32, 1.5_f32)
      return
    end

    target_level = 0.0_f32
    if character_speaking?(Dialog::Character::PotionOrb)
      if Godot::Bridge.init_done? && !dummy_audio_driver? && @live_player_active
        bus_idx = Godot::AudioServer.get_bus_index(Dialog::POTION_ORB_BUS)
        if bus_idx >= 0
          l_db = Godot::AudioServer.get_bus_peak_volume_left_db(bus_idx, 0_i64).to_f32
          r_db = Godot::AudioServer.get_bus_peak_volume_right_db(bus_idx, 0_i64).to_f32
          peak_db = Math.max(l_db, r_db)
          if peak_db.finite? && peak_db > -65.0_f32
            norm = ((peak_db + 46.0_f32) / 40.0_f32).clamp(0.0_f32, 1.0_f32)
            # True audio-visualizer envelope: silent gaps drop to 0 while vowel peaks (-12..-6 dB) surge brightly
            target_level = (norm * norm * 1.32_f32).clamp(0.0_f32, 1.40_f32)
          else
            target_level = 0.0_f32
          end
        end
      else
        # Deterministic speech-syllable cadence fallback for headless Dummy driver & Crystal specs
        @synth_phase += dt * 19.0_f32
        syllable = (Math.sin(@synth_phase) * 0.5 + 0.5).to_f32
        flutter = (Math.sin(@synth_phase * 2.37_f32) * 0.5 + 0.5).to_f32
        target_level = (0.28_f32 + syllable * 0.55_f32 + flutter * 0.25_f32).clamp(0.0_f32, 1.20_f32)
      end
    end

    rate = target_level > @orb_voice_level ? 32.0_f32 : 11.5_f32
    k = (1.0_f32 - Math.exp(-rate * dt)).to_f32.clamp(0.0_f32, 1.0_f32)
    @orb_voice_level = @orb_voice_level + (target_level - @orb_voice_level) * k
    @orb_voice_level = 0.0_f32 if @orb_voice_level < 0.002_f32 && target_level <= 0.001_f32
  end

  private def update_subtitle_envelope!(dt : Float32) : Void
    if !@subtitles_enabled || @current_subtitle_text.empty?
      @subtitle_alpha = 0.0_f32
      @subtitle_lingering = false
      sync_subtitle_widgets!
      return
    end

    if !@active_line.nil? && !@subtitle_lingering
      step = dt / Math.max(SUBTITLE_FADE_IN_SEC, 0.02_f32)
      @subtitle_alpha = (@subtitle_alpha + step).clamp(0.0_f32, 1.0_f32)
    elsif @subtitle_lingering
      @subtitle_fade_timer = Math.max(0.0_f32, @subtitle_fade_timer - dt)
      if @subtitle_fade_timer <= 0.0_f32
        @subtitle_alpha = 0.0_f32
        @subtitle_lingering = false
        @current_subtitle_text = ""
      elsif @subtitle_fade_timer < SUBTITLE_FADE_OUT
        @subtitle_alpha = (@subtitle_fade_timer / SUBTITLE_FADE_OUT).clamp(0.0_f32, 1.0_f32)
      else
        @subtitle_alpha = 1.0_f32
      end
    else
      @subtitle_alpha = 0.0_f32
    end

    sync_subtitle_widgets!
  end

  private def build_character_audio_slots! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    {
      Dialog::Character::PotionOrb,
      Dialog::Character::Wizard,
      Dialog::Character::DemonOrb,
    }.each do |ch|
      unless @players_2d.has_key?(ch)
        p2 = Godot.create(Godot::AudioStreamPlayer)
        p2.set_name("#{ch}Voice2D")
        p2.set_bus(ch.bus_name)
        add_child(p2)
        @players_2d[ch] = p2
      end

      unless @players_3d.has_key?(ch)
        p3 = Godot.create(Godot::AudioStreamPlayer3D)
        p3.set_name("#{ch}Voice3D")
        p3.set_bus(ch.bus_name)
        p3.call("set_unit_size", 4.5_f64)
        p3.set_max_distance(24.0_f64)
        add_child(p3)
        @players_3d[ch] = p3
      end
    end
  end

  private def build_subtitle_overlay! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    return if @subtitle_layer

    layer = Godot.create(Godot::CanvasLayer)
    layer.set_name("DialogSubtitlesLayer")
    layer.set_layer(18_i64)
    add_child(layer)
    @subtitle_layer = layer

    root_margin = Godot.create(Godot::MarginContainer)
    root_margin.set_name("SubtitleRoot")
    root_margin.set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    root_margin.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    root_margin.add_theme_constant_override("margin_left", 36_i64)
    root_margin.add_theme_constant_override("margin_top", 24_i64)
    root_margin.add_theme_constant_override("margin_right", 36_i64)
    root_margin.add_theme_constant_override("margin_bottom", 26_i64)
    layer.add_child(root_margin)

    valign = Godot.create(Godot::VBoxContainer)
    valign.set_name("SubtitleVAlign")
    valign.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    valign.call("set_alignment", 2_i64) # BoxContainer::ALIGNMENT_END
    root_margin.add_child(valign)

    halign = Godot.create(Godot::HBoxContainer)
    halign.set_name("SubtitleHAlign")
    halign.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    halign.call("set_alignment", 1_i64) # BoxContainer::ALIGNMENT_CENTER
    valign.add_child(halign)

    panel = Godot.create(Godot::PanelContainer)
    panel.set_name("SubtitlePanel")
    panel.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    panel.set_h_size_flags(Godot::Control::SizeFlags::SizeShrinkCenter)
    panel.set_v_size_flags(Godot::Control::SizeFlags::SizeShrinkCenter)

    style = Godot.create(Godot::StyleBoxFlat)
    style.set_bg_color(Godot::Color.new(0.08_f32, 0.09_f32, 0.14_f32, 0.86_f32))
    style.set_border_width_all(1_i64)
    style.set_border_color(Godot::Color.new(0.45_f32, 0.95_f32, 0.80_f32, 0.68_f32))
    style.set_corner_radius_all(4_i64)
    @subtitle_panel_style = style
    panel.add_theme_stylebox_override("panel", style)
    panel.set_visible(false)
    halign.add_child(panel)
    @subtitle_panel = panel

    margin = Godot.create(Godot::MarginContainer)
    margin.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    margin.add_theme_constant_override("margin_left", SUBTITLE_PAD_H)
    margin.add_theme_constant_override("margin_top", SUBTITLE_PAD_V)
    margin.add_theme_constant_override("margin_right", SUBTITLE_PAD_H)
    margin.add_theme_constant_override("margin_bottom", SUBTITLE_PAD_V)
    panel.add_child(margin)

    vbox = Godot.create(Godot::VBoxContainer)
    vbox.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    vbox.add_theme_constant_override("separation", 1_i64)
    margin.add_child(vbox)

    spk_lbl = Godot.create(Godot::Label)
    spk_lbl.set_name("SpeakerLabel")
    spk_lbl.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    spk_lbl.call("set_horizontal_alignment", 1_i64)
    spk_lbl.add_theme_font_size_override("font_size", SUBTITLE_SPEAKER_FONT_SIZE)
    vbox.add_child(spk_lbl)
    @subtitle_speaker_label = spk_lbl

    cap_lbl = Godot.create(Godot::Label)
    cap_lbl.set_name("CaptionLabel")
    cap_lbl.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    cap_lbl.call("set_horizontal_alignment", 1_i64)
    cap_lbl.call("set_autowrap_mode", 0_i64)
    cap_lbl.add_theme_font_size_override("font_size", SUBTITLE_CAPTION_FONT_SIZE)
    cap_lbl.add_theme_color_override("font_color", Godot::Color.new(0.96_f32, 0.94_f32, 0.88_f32, 1.0_f32))
    vbox.add_child(cap_lbl)
    @subtitle_caption_label = cap_lbl
  end

  private def sync_subtitle_widgets! : Void
    panel = @subtitle_panel
    return unless panel && !panel.pointer.null? && panel.alive?

    show = @subtitles_enabled && !@current_subtitle_text.empty? && @subtitle_alpha > 0.01_f32
    panel.set_visible(show)
    if !show
      @last_fitted_subtitle = ""
      return
    end

    panel.set_modulate(Godot::Color.new(1.0_f32, 1.0_f32, 1.0_f32, @subtitle_alpha))
    spk_col = @current_subtitle_speaker.subtitle_color
    if (sl = @subtitle_speaker_label) && !sl.pointer.null? && sl.alive?
      sl.set_text(@current_subtitle_speaker.display_name)
      sl.add_theme_color_override("font_color", spk_col)
    end
    if (cl = @subtitle_caption_label) && !cl.pointer.null? && cl.alive?
      if @current_subtitle_text != @last_fitted_subtitle
        @last_fitted_subtitle = @current_subtitle_text
        cl.set_text(@current_subtitle_text)
        cl.call("set_autowrap_mode", 0_i64)
        cl.set_custom_minimum_size(Godot::Vector2.zero)
        natural_w = cl.get_minimum_size.x
        if natural_w > SUBTITLE_MAX_TEXT_WIDTH
          cl.call("set_autowrap_mode", 3_i64)
          cl.set_custom_minimum_size(Godot::Vector2.new(SUBTITLE_MAX_TEXT_WIDTH, 0.0_f32))
        end
        panel.set_size(Godot::Vector2.zero)
      end
    end
    if (style = @subtitle_panel_style) && !style.pointer.null? && style.alive?
      style.set_border_color(Godot::Color.new(spk_col.r.to_f32, spk_col.g.to_f32, spk_col.b.to_f32, 0.68_f32))
    end
  end
end

alias DialogManager = DialogHandler
