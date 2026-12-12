# ==============================================================================
# Dialog System — `DialogLine`, `Conversation`, Character Slots & `DialogHandler`
# ==============================================================================
# Manages character voice playback, concurrent per-character voice channels,
# non-interruptible vocal reactions, sequential multi-character conversations,
# anti-oversounding priority arbitration, multi-character stacked subtitles, and
# real-time bus-peak audio visualization for the Potion Orb (`PotionOrb` &
# `WorldPotionOrb`), Wizard, and Demon Orb.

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

  ALL_CHARACTERS = {
    Character::PotionOrb,
    Character::Wizard,
    Character::DemonOrb,
  }

  enum Priority : Int64
    AmbientBark     = 0 # Opposite-hand pickup comments (`ooo_*`, `ugh_*`) & periodic begging
    ActionReaction  = 1 # Eating ingredients (`tastes_like_*`), `vomit`, & thrown orb hits (`oof`, `owwie`, `ouch`)
    OutcomeReaction = 2 # Brew immediately turning into `failed_brew` or Wizard brew outcome reactions
    Conversation    = 3 # Multi-line `Conversation` playback
  end

  # Visual eye expression states for the Potion Orb (`res://textures/potion_orb/potion_orb_*.png`).
  enum OrbExpression : Int64
    Neutral  = 0 # Normal open eyes (`eyes_open` / `blink1..2`) with periodic `blink3..5` blinks
    Angry    = 1 # Furrowed glare + red anger vein (`potion_orb_angry1..2`)
    Startled = 2 # Wide round shocked eyes + pinprick pupils (`potion_orb_startled1..2`)
    Closed   = 3 # Tight `>_<` wince + sweat drop (`potion_orb_closed1..2`)
  end

  # Explicit registry of voice lines / vocal sound effects that:
  # 1. Cannot be interrupted by normal ambient, taste, or brew-outcome barks once started, AND
  # 2. Can always be spoken concurrently while another character is talking (including across
  #    active or gate-paused Conversations on a different speaker).
  DEFAULT_NON_INTERRUPTIBLE_LINE_IDS = [
    # Potion Orb spit-up, impact pain, 100%-charge throw plea, and 100% Potionomicon completion
    "vomit",
    "oof",
    "ouch",
    "owwie",
    "oh_god_please_dont_throw_me",
    "congrats",
    # Wizard in-hand/world explosion & spider-killing exclamations
    "wizard_wow",
    "wizard_explosion1",
    "wizard_explosion2",
    "wizard_explosion3",
    "wizard_explosion4",
    "wizard_killing_spider1",
    "wizard_killing_spider2",
    "wizard_killing_spider3",
    # Demon Orb item-offering pull lines
    "demon_seed",
    "imps_tail",
    "eye_of_beholding",
  ]

  NON_INTERRUPTIBLE_LINE_SET = Set{
    "vomit",
    "oof",
    "ouch",
    "owwie",
    "oh_god_please_dont_throw_me",
    "congrats",
    "wizard_wow",
    "wizard_explosion1",
    "wizard_explosion2",
    "wizard_explosion3",
    "wizard_explosion4",
    "wizard_killing_spider1",
    "wizard_killing_spider2",
    "wizard_killing_spider3",
    "demon_seed",
    "imps_tail",
    "eye_of_beholding",
  }

  POST_SHAKE_DIZZY_LINE_SET = Set{
    "dizzy1",
    "dizzy2",
    "dizzy3",
  }

  def self.post_shake_dizzy_id?(line_id : String) : Bool
    clean = line_id.strip.downcase
    return false if clean.empty?
    POST_SHAKE_DIZZY_LINE_SET.includes?(clean)
  end

  def self.default_non_interruptible_id?(line_id : String) : Bool
    clean = line_id.strip.downcase
    return false if clean.empty?
    NON_INTERRUPTIBLE_LINE_SET.includes?(clean)
  end

  # Default matched `OrbExpression` for every Potion Orb gameplay & tutorial `line_id`.
  def self.default_orb_expression_for_id(line_id : String) : OrbExpression
    case line_id.strip.downcase
    when "why_would_we_do_that",
         "thats_really_stupid",
         "shitty_wizard",
         "shitty_wizard2",
         "you_are_a_shitty_wizard",
         "why_would_you_mix_those_two_things",
         "ugh_skullcap",
         "mandrake_crying",
         "no",
         "orb_tutorial2",
         "orb_tutorial6",
         "orb_tutorial8"
      OrbExpression::Angry
    when "oh_god_please_dont_throw_me",
         "ooo_eye_of_beholder",
         "ooo_imps_tail",
         "tastes_like_blue"
      OrbExpression::Startled
    when "oof",
         "ouch",
         "owwie",
         "vomit",
         "dizzy1",
         "dizzy2",
         "dizzy3",
         "tastes_like_ass",
         "tastes_like_diapers",
         "tastes_like_spiders"
      OrbExpression::Closed
    else
      OrbExpression::Neutral
    end
  end

  struct LineUsageRecord
    property times_played : Int32 = 0
    property last_played_clock : Float32 = -10_000.0_f32
    property skipped_triggers : Int32 = 0
  end

  class CharacterVoiceSlot
    getter character : Character
    property active_line : DialogLine? = nil
    property priority : Priority = Priority::AmbientBark
    property non_interruptible : Bool = false
    property is_impact_bark : Bool = false
    property is_spatial_3d : Bool = false
    property source_3d : Godot::Node3D? = nil
    property elapsed : Float32 = 0.0_f32
    property duration : Float32 = 0.0_f32
    property post_delay_remaining : Float32 = 0.0_f32
    property waiting_post_delay : Bool = false
    property live_player_active : Bool = false
    property is_conversation_line : Bool = false
    property started_order : UInt64 = 0_u64

    def initialize(@character : Character)
    end

    def actively_speaking? : Bool
      !@active_line.nil? && !@waiting_post_delay
    end

    def clear! : Void
      @active_line = nil
      @priority = Priority::AmbientBark
      @non_interruptible = false
      @is_impact_bark = false
      @is_spatial_3d = false
      @source_3d = nil
      @elapsed = 0.0_f32
      @duration = 0.0_f32
      @post_delay_remaining = 0.0_f32
      @waiting_post_delay = false
      @live_player_active = false
      @is_conversation_line = false
    end
  end

  class CharacterSubtitleCard
    getter character : Character
    property text : String = ""
    property alpha : Float32 = 0.0_f32
    property fade_timer : Float32 = 0.0_f32
    property lingering : Bool = false
    property started_order : UInt64 = 0_u64
    property last_fitted_text : String = ""

    property row : Godot::HBoxContainer? = nil
    property panel : Godot::PanelContainer? = nil
    property panel_style : Godot::StyleBoxFlat? = nil
    property speaker_label : Godot::Label? = nil
    property caption_label : Godot::Label? = nil

    def initialize(@character : Character)
    end

    def visible_now?(subtitles_enabled : Bool) : Bool
      subtitles_enabled && !@text.empty? && @alpha > 0.01_f32
    end

    def clear! : Void
      @text = ""
      @alpha = 0.0_f32
      @fade_timer = 0.0_f32
      @lingering = false
      @last_fitted_text = ""
    end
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
          if stream.has_method("get_loop_mode") && stream.has_method("set_loop_mode")
            lp_mode = (stream.call("get_loop_mode").as_i64 rescue 0_i64)
            stream.call("set_loop_mode", 0_i64) if lp_mode != 0_i64
          end
          @@audio_cache[clean] = stream
          return stream
        end
      end
    end

    if clean.downcase.ends_with?(".ogg") && Godot::FileAccess.file_exists(clean)
      bytes = Godot::FileAccess.get_file_as_bytes(clean)
      if bytes.size > 0
        ogg = Godot::AudioStreamOggVorbis.load_from_buffer(bytes)
        if !ogg.pointer.null?
          @@audio_cache[clean] = ogg
          return ogg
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

  # Ensures all 6 project buses (`Master`, `Music`, `SFX`, `PotionOrbVoice`, `WizardVoice`,
  # `DemonOrbVoice`) are registered in `AudioServer` and saves `res://default_bus_layout.tres`
  # whenever missing or when `overwrite` is true.
  def self.save_audio_bus_layout!(overwrite : Bool = false) : Bool
    return false unless Godot::Bridge.init_done?
    ensure_character_buses!
    if !overwrite && Godot::ResourceLoader.exists(GameSettings::AUDIO_BUS_LAYOUT_PATH)
      loaded = Godot::ResourceLoader.load(GameSettings::AUDIO_BUS_LAYOUT_PATH)
      if !loaded.pointer.null? && !loaded.godot_as?(Godot::AudioBusLayout).nil?
        return true
      end
    end

    # Normalize Master/Music/SFX faders to clean 0.0 dB before snapshotting the default layout resource
    {GameSettings::MASTER_BUS, GameSettings::MUSIC_BUS, GameSettings::SFX_BUS, POTION_ORB_BUS, WIZARD_BUS, DEMON_ORB_BUS}.each do |bname|
      bidx = Godot::AudioServer.get_bus_index(bname)
      if bidx >= 0
        Godot::AudioServer.set_bus_mute(bidx, false)
        Godot::AudioServer.set_bus_solo(bidx, false)
        Godot::AudioServer.set_bus_bypass_effects(bidx, false)
        Godot::AudioServer.set_bus_volume_db(bidx, 0.0_f64)
      end
    end

    layout = Godot::AudioServer.generate_bus_layout
    return false if layout.pointer.null? || !layout.alive?
    err = Godot::ResourceSaver.save(layout, GameSettings::AUDIO_BUS_LAYOUT_PATH, Godot::ResourceSaver::SaverFlags::FlagNone)
    GameSettings.apply_bus_volumes!(force: true)
    err == Godot::Error::Ok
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

  @[ExportGroup("Playback Policy")]
  @[Export]
  property non_interruptible : Bool = false

  @[Export]
  property orb_expression : Dialog::OrbExpression = Dialog::OrbExpression::Neutral

  @[ExportGroup("Auto Repeat Throttling")]
  @[Export(range: -1.0_f32..300.0_f32, step: 0.5_f32)]
  property repeat_cooldown_sec : Float32 = -1.0_f32

  @[Export(range: -1_i64..20_i64, step: 1_i64)]
  property repeat_skip_triggers : Int64 = -1_i64

  @[ExportGroup("Conversation Gating")]
  @[Export]
  property pause_conversation_after : Bool = false

  @[Export]
  property gate_key : String = ""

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
    pause_conversation_after : Bool = false,
    gate_key : String = "",
    non_interruptible : Bool? = nil,
    orb_expression : Dialog::OrbExpression? = nil,
  ) : DialogLine
    inst = DialogLine.create
    inst.line_id = line_id
    inst.caption = caption
    inst.audio_path = audio_path
    inst.speaker = speaker
    inst.volume_db = volume_db
    inst.post_delay = post_delay
    inst.fallback_duration = fallback_duration
    inst.pause_conversation_after = pause_conversation_after
    inst.gate_key = gate_key
    inst.non_interruptible = non_interruptible.nil? ? Dialog.default_non_interruptible_id?(line_id) : non_interruptible.not_nil!
    inst.orb_expression = orb_expression.nil? ? Dialog.default_orb_expression_for_id(line_id) : orb_expression.not_nil!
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
    inst = Conversation.create
    inst.conversation_id = conversation_id
    inst.lines = lines
    inst.interruptible = interruptible
    inst
  end

  def empty? : Bool
    @lines.empty?
  end
end

# Central dialog arbitrator, concurrent character-slot audio router, multi-character
# stacked subtitle controller, and Potion Orb / Demon Orb real-time voice audio-visualizer meter.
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
  SUBTITLE_STACK_SEPARATION  =   6_i64

  DEFAULT_AMBIENT_REPEAT_COOLDOWN_SEC   = 75.0_f32
  DEFAULT_AMBIENT_REPEAT_SKIP_TRIGGERS  = 2_i64
  DEFAULT_REACTION_REPEAT_COOLDOWN_SEC  = 40.0_f32
  DEFAULT_REACTION_REPEAT_SKIP_TRIGGERS = 2_i64

  signal line_started(line_id : String, speaker : Int64, caption : String)
  signal line_finished(line_id : String, speaker : Int64)
  signal conversation_started(conversation_id : String)
  signal conversation_paused_at_gate(conversation_id : String, line_index : Int64, gate_key : String)
  signal conversation_resumed(conversation_id : String, line_index : Int64)
  signal conversation_finished(conversation_id : String)

  @[Export]
  property subtitles_enabled : Bool = true

  @[ExportGroup("Non-Interruptible Voice Lines")]
  @[Export]
  property non_interruptible_line_ids : ::Array(String) = Dialog::DEFAULT_NON_INTERRUPTIBLE_LINE_IDS.dup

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

  getter active_conversation : Conversation? = nil
  getter conversation_line_index : Int32 = 0
  getter? conversation_paused : Bool = false
  getter active_conversation_gate : String = ""
  getter orb_voice_level : Float32 = 0.0_f32
  getter demon_orb_voice_level : Float32 = 0.0_f32
  getter last_played_line_id : String = ""
  getter total_lines_played : Int32 = 0
  getter dialog_clock : Float32 = 0.0_f32

  @pending_manual_pause : Bool = false
  @impact_cooldown : Float32 = 0.0_f32
  @failed_brew_turn_count : Int32 = 0
  @synth_phase : Float32 = 0.0_f32
  @demon_synth_phase : Float32 = 0.0_f32
  @voice_level_override : Float32 = -1.0_f32
  @demon_voice_level_override : Float32 = -1.0_f32
  @line_usage : Hash(String, Dialog::LineUsageRecord) = Hash(String, Dialog::LineUsageRecord).new
  @order_counter : UInt64 = 0_u64

  # Concurrent per-character playback & subtitle slots (`PotionOrb`, `Wizard`, `DemonOrb`)
  @character_slots : Hash(Dialog::Character, Dialog::CharacterVoiceSlot) = {
    Dialog::Character::PotionOrb => Dialog::CharacterVoiceSlot.new(Dialog::Character::PotionOrb),
    Dialog::Character::Wizard    => Dialog::CharacterVoiceSlot.new(Dialog::Character::Wizard),
    Dialog::Character::DemonOrb  => Dialog::CharacterVoiceSlot.new(Dialog::Character::DemonOrb),
  }
  @subtitle_cards : Hash(Dialog::Character, Dialog::CharacterSubtitleCard) = {
    Dialog::Character::PotionOrb => Dialog::CharacterSubtitleCard.new(Dialog::Character::PotionOrb),
    Dialog::Character::Wizard    => Dialog::CharacterSubtitleCard.new(Dialog::Character::Wizard),
    Dialog::Character::DemonOrb  => Dialog::CharacterSubtitleCard.new(Dialog::Character::DemonOrb),
  }

  # Per-character 2D & 3D `AudioStreamPlayer` slots (`PotionOrb`, `Wizard`, `DemonOrb`)
  @players_2d : Hash(Dialog::Character, Godot::AudioStreamPlayer) = Hash(Dialog::Character, Godot::AudioStreamPlayer).new
  @players_3d : Hash(Dialog::Character, Godot::AudioStreamPlayer3D) = Hash(Dialog::Character, Godot::AudioStreamPlayer3D).new

  # Subtitle UI nodes
  @subtitle_layer : Godot::CanvasLayer? = nil
  @subtitle_stack : Godot::VBoxContainer? = nil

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

  def slot_for(character : Dialog::Character) : Dialog::CharacterVoiceSlot
    @character_slots[character]? || begin
      created = Dialog::CharacterVoiceSlot.new(character)
      @character_slots[character] = created
      created
    end
  end

  def subtitle_card_for(character : Dialog::Character) : Dialog::CharacterSubtitleCard
    @subtitle_cards[character]? || begin
      created = Dialog::CharacterSubtitleCard.new(character)
      @subtitle_cards[character] = created
      created
    end
  end

  # Returns `true` if `line` is configured as non-interruptible & cross-character concurrent
  # (either via `line.non_interruptible` on its `.tres` resource or listed in `non_interruptible_line_ids`).
  def line_non_interruptible?(line : DialogLine) : Bool
    return true if line.non_interruptible
    lid = line.effective_id.strip.downcase
    return false if lid.empty?
    @non_interruptible_line_ids.any? { |entry| entry.strip.downcase == lid }
  end

  def line_id_non_interruptible?(line_id : String) : Bool
    lid = line_id.strip.downcase
    return false if lid.empty?
    @non_interruptible_line_ids.any? { |entry| entry.strip.downcase == lid }
  end

  # Primary active voice slot (prefers an active `Conversation` slot, otherwise the highest-priority
  # and most recently started active character slot).
  private def primary_active_slot : Dialog::CharacterVoiceSlot?
    Dialog::ALL_CHARACTERS.each do |ch|
      s = slot_for(ch)
      return s if s.is_conversation_line && !s.active_line.nil?
    end

    best : Dialog::CharacterVoiceSlot? = nil
    Dialog::ALL_CHARACTERS.each do |ch|
      s = slot_for(ch)
      next if s.active_line.nil?
      if cur_best = best
        if s.priority.value > cur_best.priority.value ||
           (s.priority.value == cur_best.priority.value && s.started_order > cur_best.started_order)
          best = s
        end
      else
        best = s
      end
    end
    best
  end

  def active_line : DialogLine?
    primary_active_slot.try(&.active_line)
  end

  def active_line_for(character : Dialog::Character) : DialogLine?
    slot_for(character).active_line
  end

  def active_priority : Dialog::Priority
    primary_active_slot.try(&.priority) || Dialog::Priority::AmbientBark
  end

  def active_is_impact_bark? : Bool
    primary_active_slot.try(&.is_impact_bark) || false
  end

  def active_is_spatial_3d? : Bool
    primary_active_slot.try(&.is_spatial_3d) || false
  end

  def active_source_3d : Godot::Node3D?
    primary_active_slot.try(&.source_3d)
  end

  def character_is_spatial_3d?(character : Dialog::Character) : Bool
    slot_for(character).is_spatial_3d
  end

  def character_source_3d(character : Dialog::Character) : Godot::Node3D?
    slot_for(character).source_3d
  end

  # Primary subtitle card (prefers actively speaking cards over lingering cards, breaking ties
  # by most recent `started_order`, and falling back to `PotionOrb`'s card when idle so widget
  # getters are always available immediately after `_ready`).
  private def primary_subtitle_card : Dialog::CharacterSubtitleCard
    best : Dialog::CharacterSubtitleCard? = nil
    Dialog::ALL_CHARACTERS.each do |ch|
      card = subtitle_card_for(ch)
      next if card.text.empty?
      if cur = best
        card_active = !card.lingering
        cur_active = !cur.lingering
        if (card_active && !cur_active) ||
           (card_active == cur_active && card.started_order > cur.started_order)
          best = card
        end
      else
        best = card
      end
    end
    best || subtitle_card_for(Dialog::Character::PotionOrb)
  end

  def current_subtitle_text : String
    primary_subtitle_card.text
  end

  def current_subtitle_speaker : Dialog::Character
    primary_subtitle_card.character
  end

  def subtitle_alpha : Float32
    primary_subtitle_card.alpha
  end

  def subtitle_panel : Godot::PanelContainer?
    primary_subtitle_card.panel
  end

  def subtitle_speaker_label : Godot::Label?
    primary_subtitle_card.speaker_label
  end

  def subtitle_caption_label : Godot::Label?
    primary_subtitle_card.caption_label
  end

  def subtitle_panel_for(character : Dialog::Character) : Godot::PanelContainer?
    subtitle_card_for(character).panel
  end

  def subtitle_text_for(character : Dialog::Character) : String
    subtitle_card_for(character).text
  end

  def subtitle_alpha_for(character : Dialog::Character) : Float32
    subtitle_card_for(character).alpha
  end

  # Returns all characters currently displaying a visible subtitle card, ordered top-to-bottom.
  def visible_subtitle_speakers : ::Array(Dialog::Character)
    visible = [] of Dialog::CharacterSubtitleCard
    Dialog::ALL_CHARACTERS.each do |ch|
      card = subtitle_card_for(ch)
      visible << card if card.visible_now?(@subtitles_enabled)
    end
    visible.sort_by!(&.started_order)
    visible.map(&.character)
  end

  def visible_subtitle_count : Int32
    visible_subtitle_speakers.size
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

  def set_demon_voice_level_override!(level : Float32) : Void
    @demon_voice_level_override = level
    if level >= 0.0_f32
      @demon_orb_voice_level = level.clamp(0.0_f32, 1.5_f32)
    end
  end

  def clear_demon_voice_level_override! : Void
    @demon_voice_level_override = -1.0_f32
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

  @line_started_hooks : Hash(UInt64, Proc(String, Dialog::Character, Nil)) = Hash(UInt64, Proc(String, Dialog::Character, Nil)).new
  @conv_paused_hooks : Hash(UInt64, Proc(String, Int32, String, Nil)) = Hash(UInt64, Proc(String, Int32, String, Nil)).new
  @conv_finished_hooks : Hash(UInt64, Proc(String, Nil)) = Hash(UInt64, Proc(String, Nil)).new

  def register_line_started_hook(key : UInt64, &block : String, Dialog::Character -> Nil) : Void
    @line_started_hooks[key] = block
  end

  def register_conversation_paused_hook(key : UInt64, &block : String, Int32, String -> Nil) : Void
    @conv_paused_hooks[key] = block
  end

  def register_conversation_finished_hook(key : UInt64, &block : String -> Nil) : Void
    @conv_finished_hooks[key] = block
  end

  def unregister_hooks(key : UInt64) : Void
    @line_started_hooks.delete(key)
    @conv_paused_hooks.delete(key)
    @conv_finished_hooks.delete(key)
  end

  def speaking? : Bool
    any_slot = Dialog::ALL_CHARACTERS.any? { |ch| !slot_for(ch).active_line.nil? }
    any_slot || (!@active_conversation.nil? && !@conversation_paused)
  end

  def character_speaking?(character : Dialog::Character) : Bool
    slot_for(character).actively_speaking?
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
    @failed_brew_turn_count = 0
    Dialog::WizardVoices.reset_cooldowns!
    WizardVoiceBank.load_master.reset_bags!
    PotionOrbVoiceBank.load_master.reset_bags!
  end

  def consume_failed_brew_turn! : Int32
    turn = @failed_brew_turn_count
    @failed_brew_turn_count += 1
    turn
  end

  def advance_dialog_clock!(seconds : Float32) : Void
    @dialog_clock += Math.max(seconds, 0.0_f32)
  end

  # Arbitrates and plays a single `DialogLine` on `line.speaker`'s character channel.
  # Non-interruptible lines can play concurrently alongside other speaking characters
  # and cannot be cut off early by normal ambient, taste, or brew-outcome reactions.
  def play_line(
    line : DialogLine,
    priority : Dialog::Priority = Dialog::Priority::ActionReaction,
    source_3d : Godot::Node3D? = nil,
    is_impact_bark : Bool = false,
    track_auto_repeat : Bool = false,
    allow_preempt_lower_orb : Bool = false,
    force_vomit_spit : Bool = false,
    allow_concurrent_other_speakers : Bool = false,
  ) : Bool
    if is_impact_bark && @impact_cooldown > 0.001_f32
      return false
    end

    non_int = force_vomit_spit || line_non_interruptible?(line)
    is_vomit = force_vomit_spit || line.effective_id.strip.downcase == "vomit"

    if !is_vomit && (track_auto_repeat || line.has_custom_repeat_policy?)
      unless allow_auto_line_trigger?(line, priority)
        return false
      end
    end

    unless can_start_line_on_channel?(line, priority, non_int, is_impact_bark, is_vomit, allow_preempt_lower_orb, allow_concurrent_other_speakers)
      return false
    end

    # If an interruptible `Conversation` was explicitly preempted by a high-priority normal outcome, end it cleanly.
    if (conv = @active_conversation) && !non_int && conv.interruptible
      stop_conversation_channels!
      @active_conversation = nil
      @conversation_line_index = 0
      @conversation_paused = false
      @active_conversation_gate = ""
      @pending_manual_pause = false
    end

    # When a Wizard brew outcome (`allow_preempt_lower_orb`) starts while PotionOrb or DemonOrb is
    # playing a lower-priority *interruptible* bark (`tastes_like_*`, `ooo_*`, or DemonOrb begging),
    # stop ONLY that lower-priority interruptible channel — never touch any non-interruptible line
    # or post-shake `dizzy1..3` reaction!
    if allow_preempt_lower_orb && priority.value >= Dialog::Priority::OutcomeReaction.value
      {Dialog::Character::PotionOrb, Dialog::Character::DemonOrb}.each do |other_ch|
        next if other_ch == line.speaker
        oslot = slot_for(other_ch)
        if (oline = oslot.active_line) && !oslot.non_interruptible && !oslot.is_conversation_line &&
           !Dialog.post_shake_dizzy_id?(oline.effective_id) &&
           oslot.priority.value < Dialog::Priority::OutcomeReaction.value
          stop_character_slot!(other_ch, linger_subtitle: false)
        end
      end
    end

    @impact_cooldown = IMPACT_BARK_COOLDOWN if is_impact_bark
    start_line_on_slot!(
      line: line,
      priority: priority,
      non_interruptible: non_int,
      source_3d: source_3d,
      is_impact_bark: is_impact_bark,
      is_conversation_line: false
    )
    true
  end

  # Plays the Potion Orb's `"Blegh!"` (`vomit.ogg`) spit-up line whenever a potion or
  # unmixed ingredient is ejected with `Tab` / `R`:
  # - Routed as a first-class non-interruptible `PotionOrb` channel line so it plays
  #   concurrently over Wizard boasts, Demon Orb lines, and tutorial Gate 4 transitions,
  #   displays `"Potion Orb: Blegh!"` in the stacked subtitles, and is never cut off early!
  def play_orb_spit_overlay!(vomit_line : DialogLine, source_3d : Godot::Node3D? = nil) : Bool
    play_line(
      vomit_line,
      priority: Dialog::Priority::ActionReaction,
      source_3d: source_3d,
      is_impact_bark: false,
      track_auto_repeat: false,
      allow_preempt_lower_orb: false,
      force_vomit_spit: true
    )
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

    first_line = conv.lines[0]
    # Clear any pre-existing interruptible barks (and clear `first_line.speaker`'s mouth)
    # while allowing a non-interruptible clip on a *different* speaker to finish cleanly.
    Dialog::ALL_CHARACTERS.each do |ch|
      s = slot_for(ch)
      if force_replace || ch == first_line.speaker || !s.non_interruptible || s.is_conversation_line
        stop_character_slot!(ch, linger_subtitle: false)
      end
    end

    @active_conversation = conv
    @conversation_line_index = 0
    @conversation_paused = false
    @active_conversation_gate = ""
    @pending_manual_pause = false

    if !@pointer.null? && alive?
      emit(conversation_started, conv.conversation_id)
    end

    start_line_on_slot!(
      line: first_line,
      priority: Dialog::Priority::Conversation,
      non_interruptible: line_non_interruptible?(first_line),
      source_3d: nil,
      is_impact_bark: false,
      is_conversation_line: true
    )
    true
  end

  # Pauses an active `Conversation` between dialog lines (or requests a pause as soon as
  # the currently playing conversation line finishes unless `immediate` is true).
  def pause_conversation!(gate_key : String = "", immediate : Bool = false) : Bool
    conv = @active_conversation
    return false unless conv
    return true if @conversation_paused

    active_conv_slot : Dialog::CharacterVoiceSlot? = nil
    Dialog::ALL_CHARACTERS.each do |ch|
      s = slot_for(ch)
      if s.is_conversation_line && !s.active_line.nil?
        active_conv_slot = s
        break
      end
    end

    if !immediate && (cslot = active_conv_slot) && !cslot.waiting_post_delay
      cur = cslot.active_line.not_nil!
      @active_conversation_gate = gate_key.empty? ? cur.gate_key : gate_key
      @pending_manual_pause = true
      return true
    end

    stop_conversation_channels!
    @pending_manual_pause = false
    @conversation_paused = true
    @active_conversation_gate = gate_key

    cid = conv.conversation_id
    idx = @conversation_line_index
    if !@pointer.null? && alive?
      emit(conversation_paused_at_gate, cid, idx.to_i64, @active_conversation_gate)
    end
    @conv_paused_hooks.each_value { |cb| cb.call(cid, idx, @active_conversation_gate) }
    true
  end

  # Resumes a paused `Conversation`, advancing to the next `DialogLine` on its speaker's channel
  # without cutting off any concurrent non-interruptible voice line on other characters!
  def resume_conversation! : Bool
    conv = @active_conversation
    return false unless conv && @conversation_paused

    @conversation_paused = false
    @active_conversation_gate = ""
    @pending_manual_pause = false
    next_idx = @conversation_line_index + 1

    if next_idx < conv.lines.size
      @conversation_line_index = next_idx
      if !@pointer.null? && alive?
        emit(conversation_resumed, conv.conversation_id, next_idx.to_i64)
      end
      next_line = conv.lines[next_idx]
      start_line_on_slot!(
        line: next_line,
        priority: Dialog::Priority::Conversation,
        non_interruptible: line_non_interruptible?(next_line),
        source_3d: nil,
        is_impact_bark: false,
        is_conversation_line: true
      )
    else
      cid = conv.conversation_id
      @active_conversation = nil
      @conversation_line_index = 0
      if !@pointer.null? && alive?
        emit(conversation_finished, cid)
      end
      @conv_finished_hooks.each_value { |cb| cb.call(cid) }
    end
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
    current_subtitle_text
  end

  def stop_all! : Void
    stop_all_audio_players!
    Dialog::ALL_CHARACTERS.each do |ch|
      slot_for(ch).clear!
      subtitle_card_for(ch).clear!
    end
    @active_conversation = nil
    @conversation_line_index = 0
    @conversation_paused = false
    @active_conversation_gate = ""
    @pending_manual_pause = false
    @orb_voice_level = 0.0_f32 if @voice_level_override < 0.0_f32
    @demon_orb_voice_level = 0.0_f32 if @demon_voice_level_override < 0.0_f32
    sync_subtitle_widgets!
  end

  # Seamlessly hands off an active Potion Orb voice line from 2D HUD (`PotionOrb`)
  # to a newly dropped/thrown 3D `WorldPotionOrb` at the exact playback timestamp.
  def transfer_potion_orb_to_world!(world_orb : Godot::Node3D) : Void
    return if world_orb.pointer.null? || !world_orb.alive?
    @potion_orb_speaker_3d = world_orb
    orb_slot = slot_for(Dialog::Character::PotionOrb)
    return unless (line = orb_slot.active_line) && !orb_slot.waiting_post_delay
    return if orb_slot.is_spatial_3d

    p2d = @players_2d[Dialog::Character::PotionOrb]?
    p3d = @players_3d[Dialog::Character::PotionOrb]?
    orb_slot.source_3d = world_orb
    orb_slot.is_spatial_3d = true
    sync_character_3d_position!(Dialog::Character::PotionOrb)

    if p2d && p3d && !p2d.pointer.null? && p2d.alive? && !p3d.pointer.null? && p3d.alive?
      if p2d.is_playing
        pos = p2d.get_playback_position
        stream = line.resolve_audio_stream
        p2d.stop
        if stream
          p3d.set_bus(Dialog::Character::PotionOrb.bus_name)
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
    orb_slot = slot_for(Dialog::Character::PotionOrb)
    return unless (line = orb_slot.active_line) && !orb_slot.waiting_post_delay
    return unless orb_slot.is_spatial_3d

    p2d = @players_2d[Dialog::Character::PotionOrb]?
    p3d = @players_3d[Dialog::Character::PotionOrb]?
    orb_slot.source_3d = nil
    orb_slot.is_spatial_3d = false

    if p2d && p3d && !p2d.pointer.null? && p2d.alive? && !p3d.pointer.null? && p3d.alive?
      if p3d.is_playing
        pos = p3d.get_playback_position
        stream = line.resolve_audio_stream
        p3d.stop
        if stream
          p2d.set_bus(Dialog::Character::PotionOrb.bus_name)
          p2d.set_stream(stream)
          p2d.set_volume_db(line.volume_db.to_f64)
          p2d.play(pos)
        end
      end
    end
  end

  # Seamlessly hands off an active Demon Orb voice line from 2D HUD (`HeldDemonOrb`)
  # to a newly dropped/thrown 3D `WorldDemonOrb` at the exact playback timestamp.
  def transfer_demon_orb_to_world!(world_orb : Godot::Node3D) : Void
    return if world_orb.pointer.null? || !world_orb.alive?
    @demon_orb_speaker_3d = world_orb
    dem_slot = slot_for(Dialog::Character::DemonOrb)
    return unless (line = dem_slot.active_line) && !dem_slot.waiting_post_delay
    return if dem_slot.is_spatial_3d

    p2d = @players_2d[Dialog::Character::DemonOrb]?
    p3d = @players_3d[Dialog::Character::DemonOrb]?
    dem_slot.source_3d = world_orb
    dem_slot.is_spatial_3d = true
    sync_character_3d_position!(Dialog::Character::DemonOrb)

    if p2d && p3d && !p2d.pointer.null? && p2d.alive? && !p3d.pointer.null? && p3d.alive?
      if p2d.is_playing
        pos = p2d.get_playback_position
        stream = line.resolve_audio_stream
        p2d.stop
        if stream
          p3d.set_bus(Dialog::Character::DemonOrb.bus_name)
          p3d.set_stream(stream)
          p3d.set_volume_db(line.volume_db.to_f64)
          p3d.play(pos)
        end
      end
    end
  end

  # Seamlessly hands off an active 3D `WorldDemonOrb` voice line back to 2D HUD
  # when the player picks up the speaking Demon Orb!
  def transfer_demon_orb_to_held! : Void
    @demon_orb_speaker_3d = nil
    dem_slot = slot_for(Dialog::Character::DemonOrb)
    return unless (line = dem_slot.active_line) && !dem_slot.waiting_post_delay
    return unless dem_slot.is_spatial_3d

    p2d = @players_2d[Dialog::Character::DemonOrb]?
    p3d = @players_3d[Dialog::Character::DemonOrb]?
    dem_slot.source_3d = nil
    dem_slot.is_spatial_3d = false

    if p2d && p3d && !p2d.pointer.null? && p2d.alive? && !p3d.pointer.null? && p3d.alive?
      if p3d.is_playing
        pos = p3d.get_playback_position
        stream = line.resolve_audio_stream
        p3d.stop
        if stream
          p2d.set_bus(Dialog::Character::DemonOrb.bus_name)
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

    sync_all_3d_positions!

    Dialog::ALL_CHARACTERS.each do |ch|
      slot = slot_for(ch)
      next unless line = slot.active_line

      if slot.waiting_post_delay
        slot.post_delay_remaining -= clamped_dt
        if slot.post_delay_remaining <= 0.0_f32
          advance_slot_after_post_delay!(slot)
        end
      else
        slot.elapsed += clamped_dt
        stream_done = false
        if slot.live_player_active && !dummy_audio_driver?
          if slot.elapsed >= 0.08_f32 && !character_player_playing?(ch, slot.is_spatial_3d)
            stream_done = true
          end
        end
        if slot.elapsed >= slot.duration
          stream_done = true
        end

        if stream_done
          finish_slot_line!(slot, line)
        end
      end
    end

    update_orb_voice_visualizer!(clamped_dt)
    update_subtitle_envelope!(clamped_dt)
  end

  private def next_order! : UInt64
    @order_counter &+= 1_u64
    @order_counter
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

  private def can_start_line_on_channel?(
    line : DialogLine,
    priority : Dialog::Priority,
    non_interruptible : Bool,
    is_impact_bark : Bool,
    is_vomit_spit : Bool,
    allow_preempt_lower_orb : Bool,
    allow_concurrent_other_speakers : Bool = false,
  ) : Bool
    speaker = line.speaker
    own_slot = slot_for(speaker)

    # 1. Active Conversation rules:
    if conv = @active_conversation
      if non_interruptible
        # Non-interruptible lines (e.g. `vomit` at Gate 4, `oof`/`ouch` on thrown orb, `wizard_wow`)
        # are allowed during a Conversation (including when paused at a gate or while ANOTHER character
        # is speaking a tutorial line), unless this exact same speaker is mid-sentence on a tutorial line.
        if own_slot.is_conversation_line && own_slot.actively_speaking?
          return false
        end
      else
        return false unless conv.interruptible && priority.value >= Dialog::Priority::OutcomeReaction.value
      end
    end

    # 2. Cross-character rules (other characters' slots):
    if !non_interruptible && !allow_concurrent_other_speakers
      Dialog::ALL_CHARACTERS.each do |other_ch|
        next if other_ch == speaker
        other_slot = slot_for(other_ch)
        next unless other_slot.active_line
        next if other_slot.waiting_post_delay && !other_slot.is_conversation_line

        # Wizard brew outcomes (`allow_preempt_lower_orb`) may preempt lower-priority *interruptible*
        # Orb/DemonOrb barks, and may play concurrently if the Orb/DemonOrb is currently playing a
        # non-interruptible reflex (`vomit`, `oof`/`ouch`, `demon_seed`, etc.) without cutting it off!
        if allow_preempt_lower_orb && priority.value >= Dialog::Priority::OutcomeReaction.value
          if other_ch == Dialog::Character::PotionOrb || other_ch == Dialog::Character::DemonOrb
            if other_slot.non_interruptible || other_slot.priority.value < Dialog::Priority::OutcomeReaction.value
              next
            end
          end
        end

        return false
      end
    end

    # 3. Same-character rules (`own_slot` — one mouth per character):
    return true unless cur_line = own_slot.active_line
    return true if own_slot.waiting_post_delay && !own_slot.is_conversation_line

    # `vomit` ("Blegh!") ALWAYS plays immediately on `PotionOrb` every time a potion or ingredient is spit out!
    return true if is_vomit_spit

    # If `speaker` is already playing a non-interruptible line, protect it from being cut off:
    if own_slot.non_interruptible
      # Only wall-impact pain (`oof`, `ouch`, `owwie`) on `PotionOrb` cuts off its own 100%-charge throw plea!
      if is_impact_bark && cur_line.effective_id.strip.downcase == "oh_god_please_dont_throw_me"
        return true
      end
      return false
    end

    # Normal same-speaker arbitration when `own_slot` is currently playing an interruptible line:
    return false if priority == Dialog::Priority::AmbientBark

    if is_impact_bark
      return !own_slot.is_impact_bark
    end

    return true if non_interruptible

    if priority.value > own_slot.priority.value
      return true
    end
    if priority == Dialog::Priority::ActionReaction && own_slot.priority == Dialog::Priority::ActionReaction && !own_slot.is_impact_bark
      return true
    end

    false
  end

  private def start_line_on_slot!(
    line : DialogLine,
    priority : Dialog::Priority,
    non_interruptible : Bool,
    source_3d : Godot::Node3D?,
    is_impact_bark : Bool,
    is_conversation_line : Bool,
  ) : Void
    speaker = line.speaker
    slot = slot_for(speaker)

    # Stop only THIS speaker's previous stream so other speaking characters continue uninterrupted!
    stop_character_audio_players!(speaker)

    ord = next_order!
    slot.active_line = line
    slot.priority = priority
    slot.non_interruptible = non_interruptible
    slot.is_impact_bark = is_impact_bark
    slot.elapsed = 0.0_f32
    slot.duration = line.effective_duration
    slot.waiting_post_delay = false
    slot.post_delay_remaining = 0.0_f32
    slot.live_player_active = false
    slot.is_conversation_line = is_conversation_line
    slot.started_order = ord

    resolved_3d : Godot::Node3D? = nil
    if (s3 = source_3d) && (!Godot::Bridge.init_done? || (!s3.pointer.null? && s3.alive?))
      resolved_3d = s3
    elsif bound_3d = character_speaker_3d(speaker)
      resolved_3d = bound_3d
    end

    slot.source_3d = resolved_3d
    slot.is_spatial_3d = !resolved_3d.nil?

    if !@pointer.null? && alive? && Godot::Bridge.init_done?
      Dialog.ensure_character_buses!
      build_character_audio_slots! if @players_2d.empty?
      sync_character_3d_position!(speaker)

      if stream = line.resolve_audio_stream
        if slot.is_spatial_3d && (p3 = @players_3d[speaker]?) && !p3.pointer.null? && p3.alive?
          p3.set_bus(speaker.bus_name)
          p3.set_stream(stream)
          p3.set_volume_db(line.volume_db.to_f64)
          p3.play(0.0_f64)
          slot.live_player_active = true
        elsif (p2 = @players_2d[speaker]?) && !p2.pointer.null? && p2.alive?
          p2.set_bus(speaker.bus_name)
          p2.set_stream(stream)
          p2.set_volume_db(line.volume_db.to_f64)
          p2.play(0.0_f64)
          slot.live_player_active = true
        end
      end
    end

    @last_played_line_id = line.effective_id
    @total_lines_played += 1
    record_line_spoken!(@last_played_line_id)

    cap = line.caption.strip
    activate_character_subtitle!(speaker, cap, ord, is_conversation_line)
    sync_subtitle_widgets!

    if !@pointer.null? && alive?
      emit(line_started, line.effective_id, speaker.value, cap)
    end
    @line_started_hooks.each_value { |cb| cb.call(line.effective_id, speaker) }
  end

  private def activate_character_subtitle!(
    speaker : Dialog::Character,
    caption : String,
    ord : UInt64,
    is_conversation_line : Bool,
  ) : Void
    # In sequential turn-by-turn Conversations, retire already-finished (`lingering`) cards from
    # previous speakers so turn transitions stay crisp, while keeping any *actively speaking*
    # concurrent characters (e.g. PotionOrb `"Blegh!"` during `wizard_tutorial6`) visible!
    if is_conversation_line
      Dialog::ALL_CHARACTERS.each do |other_ch|
        next if other_ch == speaker
        ocard = subtitle_card_for(other_ch)
        if ocard.lingering && !slot_for(other_ch).actively_speaking?
          ocard.clear!
        end
      end
    end

    card = subtitle_card_for(speaker)
    if !caption.empty? && @subtitles_enabled
      was_hidden = !card.visible_now?(@subtitles_enabled)
      card.text = caption
      card.lingering = false
      card.fade_timer = 0.0_f32
      card.alpha = Math.max(card.alpha, 0.25_f32)
      card.started_order = ord

      if was_hidden
        if (stack = @subtitle_stack) && (row = card.row) &&
           !stack.pointer.null? && stack.alive? && !row.pointer.null? && row.alive?
          cnt = stack.get_child_count
          stack.move_child(row, cnt - 1_i64) if cnt > 1_i64
        end
      end
    else
      card.clear!
    end
  end

  private def finish_slot_line!(slot : Dialog::CharacterVoiceSlot, line : DialogLine) : Void
    speaker = slot.character
    stop_character_audio_players!(speaker)
    slot.live_player_active = false

    if !@pointer.null? && alive?
      emit(line_finished, line.effective_id, speaker.value)
    end

    card = subtitle_card_for(speaker)
    if !card.text.empty?
      card.lingering = true
      card.fade_timer = SUBTITLE_HOLD_AFTER + SUBTITLE_FADE_OUT
    end

    delay = Math.max(line.post_delay, 0.0_f32)
    if slot.is_conversation_line && @active_conversation && delay > 0.005_f32
      slot.waiting_post_delay = true
      slot.post_delay_remaining = delay
    else
      advance_slot_after_post_delay!(slot)
    end
  end

  private def advance_slot_after_post_delay!(slot : Dialog::CharacterVoiceSlot) : Void
    was_conv_line = slot.is_conversation_line
    finished_line = slot.active_line
    slot.clear!

    return unless was_conv_line
    conv = @active_conversation
    return unless conv

    should_pause = @pending_manual_pause || (finished_line ? finished_line.pause_conversation_after : false)
    next_idx = @conversation_line_index + 1

    if should_pause && next_idx <= conv.lines.size
      gate = !@active_conversation_gate.empty? ? @active_conversation_gate : (finished_line ? finished_line.gate_key : "")
      @pending_manual_pause = false
      @conversation_paused = true
      @active_conversation_gate = gate
      cid = conv.conversation_id
      idx = @conversation_line_index
      if !@pointer.null? && alive?
        emit(conversation_paused_at_gate, cid, idx.to_i64, gate)
      end
      @conv_paused_hooks.each_value { |cb| cb.call(cid, idx, gate) }
      return
    end

    if next_idx < conv.lines.size
      @conversation_line_index = next_idx
      next_line = conv.lines[next_idx]
      start_line_on_slot!(
        line: next_line,
        priority: Dialog::Priority::Conversation,
        non_interruptible: line_non_interruptible?(next_line),
        source_3d: nil,
        is_impact_bark: false,
        is_conversation_line: true
      )
    else
      cid = conv.conversation_id
      @active_conversation = nil
      @conversation_line_index = 0
      @conversation_paused = false
      @active_conversation_gate = ""
      if !@pointer.null? && alive?
        emit(conversation_finished, cid)
      end
      @conv_finished_hooks.each_value { |cb| cb.call(cid) }
    end
  end

  private def sync_all_3d_positions! : Void
    Dialog::ALL_CHARACTERS.each do |ch|
      sync_character_3d_position!(ch)
    end
  end

  private def sync_character_3d_position!(character : Dialog::Character) : Void
    slot = slot_for(character)
    return unless slot.is_spatial_3d
    return unless slot.active_line && (src = slot.source_3d)
    return if src.pointer.null? || !src.alive?
    if (p3 = @players_3d[character]?) && !p3.pointer.null? && p3.alive?
      pos = src.is_inside_tree ? src.global_position : src.position
      if p3.is_inside_tree
        p3.global_position = pos + Godot::Vector3.new(0.0_f32, 0.18_f32, 0.0_f32)
      else
        p3.position = pos + Godot::Vector3.new(0.0_f32, 0.18_f32, 0.0_f32)
      end
    end
  end

  private def character_player_playing?(character : Dialog::Character, spatial_3d : Bool) : Bool
    if spatial_3d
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

  private def stop_character_audio_players!(character : Dialog::Character) : Void
    if (p2 = @players_2d[character]?) && !p2.pointer.null? && p2.alive? && p2.is_playing
      p2.stop
    end
    if (p3 = @players_3d[character]?) && !p3.pointer.null? && p3.alive? && p3.is_playing
      p3.stop
    end
  end

  private def stop_character_slot!(character : Dialog::Character, linger_subtitle : Bool = false) : Void
    stop_character_audio_players!(character)
    slot_for(character).clear!
    card = subtitle_card_for(character)
    if linger_subtitle && !card.text.empty?
      card.lingering = true
      card.fade_timer = SUBTITLE_HOLD_AFTER + SUBTITLE_FADE_OUT
    else
      card.clear!
    end
  end

  private def stop_conversation_channels! : Void
    Dialog::ALL_CHARACTERS.each do |ch|
      s = slot_for(ch)
      if s.is_conversation_line
        stop_character_slot!(ch, linger_subtitle: false)
      end
    end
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
      update_demon_orb_voice_visualizer!(dt)
      return
    end

    target_level = 0.0_f32
    orb_slot = slot_for(Dialog::Character::PotionOrb)
    if orb_slot.actively_speaking?
      if Godot::Bridge.init_done? && !dummy_audio_driver? && orb_slot.live_player_active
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

    update_demon_orb_voice_visualizer!(dt)
  end

  private def update_demon_orb_voice_visualizer!(dt : Float32) : Void
    if @demon_voice_level_override >= 0.0_f32
      @demon_orb_voice_level = @demon_voice_level_override.clamp(0.0_f32, 1.5_f32)
      return
    end

    target_level = 0.0_f32
    dem_slot = slot_for(Dialog::Character::DemonOrb)
    if dem_slot.actively_speaking?
      if Godot::Bridge.init_done? && !dummy_audio_driver? && dem_slot.live_player_active
        bus_idx = Godot::AudioServer.get_bus_index(Dialog::DEMON_ORB_BUS)
        if bus_idx >= 0
          l_db = Godot::AudioServer.get_bus_peak_volume_left_db(bus_idx, 0_i64).to_f32
          r_db = Godot::AudioServer.get_bus_peak_volume_right_db(bus_idx, 0_i64).to_f32
          peak_db = Math.max(l_db, r_db)
          if peak_db.finite? && peak_db > -65.0_f32
            norm = ((peak_db + 46.0_f32) / 40.0_f32).clamp(0.0_f32, 1.0_f32)
            target_level = (norm * norm * 1.38_f32).clamp(0.0_f32, 1.45_f32)
          else
            target_level = 0.0_f32
          end
        end
      else
        @demon_synth_phase += dt * 13.5_f32
        syllable = (Math.sin(@demon_synth_phase) * 0.5 + 0.5).to_f32
        growl = (Math.sin(@demon_synth_phase * 2.13_f32) * 0.5 + 0.5).to_f32
        target_level = (0.32_f32 + syllable * 0.56_f32 + growl * 0.24_f32).clamp(0.0_f32, 1.25_f32)
      end
    end

    rate = target_level > @demon_orb_voice_level ? 28.0_f32 : 10.5_f32
    k = (1.0_f32 - Math.exp(-rate * dt)).to_f32.clamp(0.0_f32, 1.0_f32)
    @demon_orb_voice_level = @demon_orb_voice_level + (target_level - @demon_orb_voice_level) * k
    @demon_orb_voice_level = 0.0_f32 if @demon_orb_voice_level < 0.002_f32 && target_level <= 0.001_f32
  end

  private def update_subtitle_envelope!(dt : Float32) : Void
    if !@subtitles_enabled
      Dialog::ALL_CHARACTERS.each { |ch| subtitle_card_for(ch).clear! }
      sync_subtitle_widgets!
      return
    end

    Dialog::ALL_CHARACTERS.each do |ch|
      card = subtitle_card_for(ch)
      slot = slot_for(ch)
      if card.text.empty?
        card.alpha = 0.0_f32
        card.lingering = false
        next
      end

      if !slot.active_line.nil? && !card.lingering
        step = dt / Math.max(SUBTITLE_FADE_IN_SEC, 0.02_f32)
        card.alpha = (card.alpha + step).clamp(0.0_f32, 1.0_f32)
      elsif card.lingering
        card.fade_timer = Math.max(0.0_f32, card.fade_timer - dt)
        if card.fade_timer <= 0.0_f32
          card.clear!
        elsif card.fade_timer < SUBTITLE_FADE_OUT
          card.alpha = (card.fade_timer / SUBTITLE_FADE_OUT).clamp(0.0_f32, 1.0_f32)
        else
          card.alpha = 1.0_f32
        end
      else
        card.alpha = 0.0_f32
      end
    end

    sync_subtitle_widgets!
  end

  private def build_character_audio_slots! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    Dialog::ALL_CHARACTERS.each do |ch|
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
    valign.add_theme_constant_override("separation", SUBTITLE_STACK_SEPARATION)
    root_margin.add_child(valign)
    @subtitle_stack = valign

    Dialog::ALL_CHARACTERS.each do |ch|
      card = subtitle_card_for(ch)

      halign = Godot.create(Godot::HBoxContainer)
      halign.set_name("SubtitleHAlign_#{ch}")
      halign.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      halign.call("set_alignment", 1_i64) # BoxContainer::ALIGNMENT_CENTER
      halign.set_visible(false)
      valign.add_child(halign)
      card.row = halign

      panel = Godot.create(Godot::PanelContainer)
      panel.set_name(ch == Dialog::Character::PotionOrb ? "SubtitlePanel" : "SubtitlePanel_#{ch}")
      panel.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      panel.set_h_size_flags(Godot::Control::SizeFlags::SizeShrinkCenter)
      panel.set_v_size_flags(Godot::Control::SizeFlags::SizeShrinkCenter)

      spk_col = ch.subtitle_color
      style = Godot.create(Godot::StyleBoxFlat)
      style.set_bg_color(Godot::Color.new(0.08_f32, 0.09_f32, 0.14_f32, 0.86_f32))
      style.set_border_width_all(1_i64)
      style.set_border_color(Godot::Color.new(spk_col.r.to_f32, spk_col.g.to_f32, spk_col.b.to_f32, 0.68_f32))
      style.set_corner_radius_all(4_i64)
      card.panel_style = style
      panel.add_theme_stylebox_override("panel", style)
      panel.set_visible(false)
      halign.add_child(panel)
      card.panel = panel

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
      spk_lbl.set_text(ch.display_name)
      spk_lbl.add_theme_color_override("font_color", spk_col)
      vbox.add_child(spk_lbl)
      card.speaker_label = spk_lbl

      cap_lbl = Godot.create(Godot::Label)
      cap_lbl.set_name("CaptionLabel")
      cap_lbl.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      cap_lbl.call("set_horizontal_alignment", 1_i64)
      cap_lbl.call("set_autowrap_mode", 0_i64)
      cap_lbl.add_theme_font_size_override("font_size", SUBTITLE_CAPTION_FONT_SIZE)
      cap_lbl.add_theme_color_override("font_color", Godot::Color.new(0.96_f32, 0.94_f32, 0.88_f32, 1.0_f32))
      vbox.add_child(cap_lbl)
      card.caption_label = cap_lbl
    end
  end

  private def sync_subtitle_widgets! : Void
    Dialog::ALL_CHARACTERS.each do |ch|
      card = subtitle_card_for(ch)
      panel = card.panel
      row = card.row
      next unless panel && !panel.pointer.null? && panel.alive?

      show = card.visible_now?(@subtitles_enabled)
      panel.set_visible(show)
      if row && !row.pointer.null? && row.alive?
        row.set_visible(show)
      end
      if !show
        card.last_fitted_text = ""
        next
      end

      panel.set_modulate(Godot::Color.new(1.0_f32, 1.0_f32, 1.0_f32, card.alpha))
      spk_col = ch.subtitle_color
      if (sl = card.speaker_label) && !sl.pointer.null? && sl.alive?
        sl.set_text(ch.display_name)
        sl.add_theme_color_override("font_color", spk_col)
      end
      if (cl = card.caption_label) && !cl.pointer.null? && cl.alive?
        if card.text != card.last_fitted_text
          card.last_fitted_text = card.text
          cl.set_text(card.text)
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
      if (style = card.panel_style) && !style.pointer.null? && style.alive?
        style.set_border_color(Godot::Color.new(spk_col.r.to_f32, spk_col.g.to_f32, spk_col.b.to_f32, 0.68_f32))
      end
    end
  end
end

alias DialogManager = DialogHandler
