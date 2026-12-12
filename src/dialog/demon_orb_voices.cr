# ==============================================================================
# Demon Orb Voice Bank & Verbatim 6-Clip Dialog Registry
# ==============================================================================
# Maps every recorded Demon Orb voice clip in `res://sounds/demon_orb/*.wav`
# (`Dialog::Character::DemonOrb` -> `VoiceDemonOrb` bus) to an Inspector-editable
# `DialogLine` resource (`res://resources/dialog/demon_orb/*.tres`) and master
# `DemonOrbVoiceBank` (`res://resources/dialog/demon_orb_voices.tres`).

module Dialog
  DEMON_ORB_VOICE_BANK_PATH = "res://resources/dialog/demon_orb_voices.tres"
  DEMON_ORB_DIALOG_DIR      = "res://resources/dialog/demon_orb"
  DEMON_ORB_SOUNDS_DIR      = "res://sounds/demon_orb"

  struct DemonOrbClipMeta
    getter id : String
    getter audio_path : String
    getter resource_path : String
    getter caption : String
    getter approx_duration : Float32
    getter post_delay : Float32

    def initialize(
      @id : String,
      @audio_path : String,
      @resource_path : String,
      @caption : String,
      @approx_duration : Float32 = 3.20_f32,
      @post_delay : Float32 = 0.14_f32,
    )
    end
  end

  DEMON_ORB_CLIPS = {
    # --- Begging / Ready-to-Claim Pleas (every 60s cooldown) ---
    "claim_whats_yours" => DemonOrbClipMeta.new(
      "claim_whats_yours",
      "#{DEMON_ORB_SOUNDS_DIR}/claim whats yours.wav",
      "#{DEMON_ORB_DIALOG_DIR}/claim_whats_yours.tres",
      "Master... reach into me. Claim what is yours.",
      4.30_f32,
      0.16_f32
    ),
    "reach_in_not_too_deep" => DemonOrbClipMeta.new(
      "reach_in_not_too_deep",
      "#{DEMON_ORB_SOUNDS_DIR}/reach in not too deep.wav",
      "#{DEMON_ORB_DIALOG_DIR}/reach_in_not_too_deep.tres",
      "Master, reach into me... but not too deep.",
      3.85_f32,
      0.16_f32
    ),
    "reach_in_not_too_deep_2" => DemonOrbClipMeta.new(
      "reach_in_not_too_deep_2",
      "#{DEMON_ORB_SOUNDS_DIR}/reach in not too deep 2.wav",
      "#{DEMON_ORB_DIALOG_DIR}/reach_in_not_too_deep_2.tres",
      "Master... reach into me, but not too deep.",
      3.90_f32,
      0.16_f32
    ),

    # --- Item-Specific Offering Lines ---
    "demon_seed" => DemonOrbClipMeta.new(
      "demon_seed",
      "#{DEMON_ORB_SOUNDS_DIR}/demon seed.wav",
      "#{DEMON_ORB_DIALOG_DIR}/demon_seed.tres",
      "Master... this is Demon Seed. Don't ask how I got it.",
      4.50_f32,
      0.16_f32
    ),
    "eye_of_beholding" => DemonOrbClipMeta.new(
      "eye_of_beholding",
      "#{DEMON_ORB_SOUNDS_DIR}/eye of beholding.wav",
      "#{DEMON_ORB_DIALOG_DIR}/eye_of_beholding.tres",
      "Master... this is an Eye of Beholding.",
      3.40_f32,
      0.14_f32
    ),
    "imps_tail" => DemonOrbClipMeta.new(
      "imps_tail",
      "#{DEMON_ORB_SOUNDS_DIR}/imps tail.wav",
      "#{DEMON_ORB_DIALOG_DIR}/imps_tail.tres",
      "Master... I give you Imp's Tail.",
      3.25_f32,
      0.14_f32
    ),
  }

  DEMON_ORB_BEGGING_IDS = [
    "claim_whats_yours",
    "reach_in_not_too_deep",
    "reach_in_not_too_deep_2",
  ]

  # Maps granted item ID (`"demonseed"`, `"imps_tail"`, `"eye_of_beholding"`) to its Demon Orb voice clip ID.
  DEMON_ORB_REWARD_CLIP_MAP = {
    "demonseed"        => "demon_seed",
    "imps_tail"        => "imps_tail",
    "eye_of_beholding" => "eye_of_beholding",
  }

  @@demon_line_cache = Hash(String, DialogLine).new
  @@demon_cache_hooked : Bool = false

  protected def self.ensure_demon_cache_hook! : Void
    return if @@demon_cache_hooked
    @@demon_cache_hooked = true
    Godot::Bridge.register_shutdown_callback do
      @@demon_line_cache.clear
    end
  end

  def self.load_or_build_demon_orb_line(clip_id : String) : DialogLine?
    clean = clip_id.strip.downcase
    return nil if clean.empty?

    if Godot::Bridge.init_done?
      ensure_demon_cache_hook!
      if cached = @@demon_line_cache[clean]?
        return cached if !cached.pointer.null? && cached.alive?
      end
    end

    meta = DEMON_ORB_CLIPS[clean]?
    if Godot::Bridge.init_done?
      res_path = meta ? meta.resource_path : "#{DEMON_ORB_DIALOG_DIR}/#{clean}.tres"
      if Godot::ResourceLoader.exists(res_path)
        loaded = Godot::ResourceLoader.load(res_path)
        if !loaded.pointer.null?
          if dl = Godot::Bridge.find_alive_instance(loaded.pointer).as?(DialogLine)
            if meta
              dl.line_id = meta.id if dl.line_id.strip.empty?
              dl.audio_path = meta.audio_path if dl.audio_path.strip.empty?
              dl.caption = meta.caption if dl.caption.strip.empty?
              dl.speaker = Character::DemonOrb
              dl.non_interruptible = true if default_non_interruptible_id?(meta.id)
            end
            @@demon_line_cache[clean] = dl
            return dl
          end
        end
      end
    end

    return nil unless m = meta
    built = DialogLine.build(
      line_id: m.id,
      caption: m.caption,
      audio_path: m.audio_path,
      speaker: Character::DemonOrb,
      volume_db: 0.0_f32,
      post_delay: m.post_delay,
      fallback_duration: m.approx_duration
    )
    if Godot::Bridge.init_done? && !built.pointer.null?
      @@demon_line_cache[clean] = built
    end
    built
  end
end

# Master Demon Orb voice bank (`res://resources/dialog/demon_orb_voices.tres`).
@[Tool]
resource DemonOrbVoiceBank < Resource do
  @[Export]
  property begging_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property reward_entries : ::Array(IngredientDialogEntry) = [] of IngredientDialogEntry

  @last_beg_idx : Int32 = -1

  def populate_defaults! : self
    @begging_lines.clear
    Dialog::DEMON_ORB_BEGGING_IDS.each do |cid|
      if line = Dialog.load_or_build_demon_orb_line(cid)
        @begging_lines << line
      end
    end

    @reward_entries.clear
    Dialog::DEMON_ORB_REWARD_CLIP_MAP.each do |item_id, cid|
      if line = Dialog.load_or_build_demon_orb_line(cid)
        @reward_entries << IngredientDialogEntry.build(item_id, line)
      end
    end

    self
  end

  def ensure_defaults_if_empty! : Void
    if @begging_lines.empty? && @reward_entries.empty?
      populate_defaults!
    end
  end

  def next_begging_line(last_index : Int32 = @last_beg_idx, rng : Random? = nil) : Tuple(DialogLine?, Int32)
    ensure_defaults_if_empty!
    return {nil, -1} if @begging_lines.empty?
    if @begging_lines.size == 1
      @last_beg_idx = 0
      return {@begging_lines[0], 0}
    end
    idx = rng ? rng.rand(@begging_lines.size) : rand(@begging_lines.size)
    if idx == last_index
      step = rng ? rng.rand(@begging_lines.size - 1) : rand(@begging_lines.size - 1)
      idx = (idx + 1 + step) % @begging_lines.size
    end
    @last_beg_idx = idx
    {@begging_lines[idx], idx}
  end

  def reward_line_for(item_id : String) : DialogLine?
    ensure_defaults_if_empty!
    norm = Alchemy.normalize_ingredient_id(item_id)
    return nil if norm.empty?
    @reward_entries.each do |entry|
      if entry.normalized_ingredient_id == norm
        if dl = entry.dialog_line
          return dl
        end
      end
    end
    if fallback_cid = Dialog::DEMON_ORB_REWARD_CLIP_MAP[norm]?
      return Dialog.load_or_build_demon_orb_line(fallback_cid)
    end
    nil
  end

  @@cached_master : DemonOrbVoiceBank? = nil
  @@master_hooked : Bool = false

  def self.clear_cache! : Void
    @@cached_master = nil
  end

  def self.load_master(reload : Bool = false) : DemonOrbVoiceBank
    if Godot::Bridge.init_done?
      unless @@master_hooked
        @@master_hooked = true
        Godot::Bridge.register_shutdown_callback { @@cached_master = nil }
      end

      if !reload && (cached = @@cached_master) && !cached.pointer.null? && cached.alive?
        return cached
      end

      if Godot::ResourceLoader.exists(Dialog::DEMON_ORB_VOICE_BANK_PATH)
        cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
        res = Godot::ResourceLoader.load(Dialog::DEMON_ORB_VOICE_BANK_PATH, "", cache_mode)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(DemonOrbVoiceBank)
            typed.ensure_defaults_if_empty!
            @@cached_master = typed
            return typed
          end
        end
      end

      inst = DemonOrbVoiceBank.create
      inst.populate_defaults!
      @@cached_master = inst
      inst
    else
      inst = DemonOrbVoiceBank.new
      inst.populate_defaults!
      inst
    end
  end
end

module Dialog
  def self.save_demon_orb_resources!(overwrite : Bool = true) : Bool
    return false unless Godot::Bridge.init_done?

    abs_dir = Godot::ProjectSettings.globalize_path(DEMON_ORB_DIALOG_DIR)
    Godot::DirAccess.make_dir_recursive_absolute(abs_dir)

    DEMON_ORB_CLIPS.each_value do |meta|
      if overwrite || !Godot::ResourceLoader.exists(meta.resource_path)
        line = DialogLine.build(
          line_id: meta.id,
          caption: meta.caption,
          audio_path: meta.audio_path,
          speaker: Character::DemonOrb,
          volume_db: 0.0_f32,
          post_delay: meta.post_delay,
          fallback_duration: meta.approx_duration
        )
        if Godot::ResourceLoader.exists(meta.audio_path)
          if imported_stream = Godot::ResourceLoader.load(meta.audio_path).godot_as?(Godot::AudioStream)
            if !imported_stream.pointer.null? && imported_stream.alive?
              line.audio_stream = imported_stream
            end
          end
        end
        err = Godot::ResourceSaver.save(line, meta.resource_path, Godot::ResourceSaver::SaverFlags::FlagNone)
        if err != Godot::Error::Ok
          Godot.printerr("[Dialog] Failed saving #{meta.resource_path}: #{err}")
          return false
        end
      end
    end

    @@demon_line_cache.clear
    if overwrite || !Godot::ResourceLoader.exists(DEMON_ORB_VOICE_BANK_PATH)
      bank = DemonOrbVoiceBank.create
      bank.populate_defaults!
      err_bank = Godot::ResourceSaver.save(bank, DEMON_ORB_VOICE_BANK_PATH, Godot::ResourceSaver::SaverFlags::FlagNone)
      if err_bank != Godot::Error::Ok
        Godot.printerr("[Dialog] Failed saving #{DEMON_ORB_VOICE_BANK_PATH}: #{err_bank}")
        return false
      end
      DemonOrbVoiceBank.clear_cache!
    end

    true
  end

  module DemonOrbVoices
    # Plays one of the 3 begging lines ("Master... reach into me...").
    # Uses `AmbientBark` priority with `track_auto_repeat: false` so it never interrupts
    # an active `Conversation` or `PotionOrb` reaction line, while repeating reliably on
    # the Demon Orb's begging interval until the Wizard claims the offering.
    def self.trigger_begging_plea!(
      last_beg_idx : Int32 = -1,
      source_3d : Godot::Node3D? = nil,
      handler : DialogHandler? = DialogHandler.instance,
      bank : DemonOrbVoiceBank? = nil,
      rng : Random? = nil,
    ) : Tuple(DialogLine?, Int32)
      vb = bank || DemonOrbVoiceBank.load_master
      line_opt, next_idx = vb.next_begging_line(last_beg_idx, rng)
      return {nil, last_beg_idx} unless (h = handler) && (line = line_opt)
      return {nil, last_beg_idx} if h.in_conversation?

      if h.play_line(line, Priority::AmbientBark, source_3d: source_3d, is_impact_bark: false, track_auto_repeat: false)
        {line, next_idx}
      else
        {nil, last_beg_idx}
      end
    end

    # Plays the Demon Orb's item-grant line ("Master... this is Demon Seed...", etc.)
    # at `OutcomeReaction` priority so pulling an item immediately cuts off an ongoing
    # Demon Orb begging plea on `Character::DemonOrb` (while never talking over a different
    # character or active uninterruptible `Conversation`).
    def self.trigger_reward_granted!(
      item_id : String,
      source_3d : Godot::Node3D? = nil,
      handler : DialogHandler? = DialogHandler.instance,
      bank : DemonOrbVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || DemonOrbVoiceBank.load_master
      return nil unless line = vb.reward_line_for(item_id)
      h.play_line(line, Priority::OutcomeReaction, source_3d: source_3d, is_impact_bark: false, track_auto_repeat: false) ? line : nil
    end
  end
end
