# ==============================================================================
# Potion Orb Voice Bank & Trigger Routing (`PotionOrbVoiceBank`)
# ==============================================================================
# Maps every `sounds/potion_orb/*.ogg` `DialogLine` resource to its gameplay
# trigger (thrown surface impact, failed brew, eating ingredients, and picking up
# ingredients in the opposite hand while holding the Potion Orb).

module Dialog
  POTION_ORB_DIALOG_DIR       = "res://resources/dialog/potion_orb"
  DEFAULT_ORB_VOICE_BANK_PATH = "res://resources/dialog/potion_orb_voices.tres"
  POTION_ORB_SOUNDS_DIR       = "res://sounds/potion_orb"

  struct VoiceClipMeta
    getter id : String
    getter caption : String
    getter approx_duration : Float32
    getter volume_db : Float32
    getter expression : OrbExpression

    def initialize(
      @id : String,
      @caption : String,
      @approx_duration : Float32 = 1.60_f32,
      @volume_db : Float32 = 0.0_f32,
      expression : OrbExpression? = nil,
    )
      @expression = expression || Dialog.default_orb_expression_for_id(@id)
    end

    def audio_path : String
      "#{POTION_ORB_SOUNDS_DIR}/#{@id}.ogg"
    end

    def resource_path : String
      "#{POTION_ORB_DIALOG_DIR}/#{@id}.tres"
    end
  end

  # Verbatim transcriptions & matched `OrbExpression` states for all 37 gameplay voice clips in `res://sounds/potion_orb/`
  POTION_ORB_CLIPS = {
    "oof"                                => VoiceClipMeta.new("oof", "Oof!", 0.55_f32, 0.0_f32, OrbExpression::Closed),
    "ouch"                               => VoiceClipMeta.new("ouch", "Ouch!", 0.65_f32, 0.0_f32, OrbExpression::Closed),
    "owwie"                              => VoiceClipMeta.new("owwie", "Owwie!", 0.70_f32, 0.0_f32, OrbExpression::Closed),
    "why_would_we_do_that"               => VoiceClipMeta.new("why_would_we_do_that", "Why would you do that?", 1.45_f32, 0.0_f32, OrbExpression::Angry),
    "thats_really_stupid"                => VoiceClipMeta.new("thats_really_stupid", "That's really stupid.", 1.40_f32, 0.0_f32, OrbExpression::Angry),
    "shitty_wizard"                      => VoiceClipMeta.new("shitty_wizard", "Shitty wizard.", 1.15_f32, 0.0_f32, OrbExpression::Angry),
    "shitty_wizard2"                     => VoiceClipMeta.new("shitty_wizard2", "Shitty wizard.", 1.20_f32, 0.0_f32, OrbExpression::Angry),
    "you_are_a_shitty_wizard"            => VoiceClipMeta.new("you_are_a_shitty_wizard", "You are a very shitty wizard.", 1.95_f32, 0.0_f32, OrbExpression::Angry),
    "why_would_you_mix_those_two_things" => VoiceClipMeta.new("why_would_you_mix_those_two_things", "Why would you mix those two things?", 1.90_f32, 0.0_f32, OrbExpression::Angry),
    "tastes_like_green"                  => VoiceClipMeta.new("tastes_like_green", "Tastes like... green.", 1.75_f32, 0.0_f32, OrbExpression::Neutral),
    "tastes_like_yellow"                 => VoiceClipMeta.new("tastes_like_yellow", "Tastes like... yellow?", 1.80_f32, 0.0_f32, OrbExpression::Neutral),
    "tastes_like_red"                    => VoiceClipMeta.new("tastes_like_red", "Tastes kind of red, actually.", 1.95_f32, 0.0_f32, OrbExpression::Neutral),
    "tastes_like_spiders"                => VoiceClipMeta.new("tastes_like_spiders", "Yeah, that just tastes like spiders.", 2.15_f32, 0.0_f32, OrbExpression::Closed),
    "tastes_like_brown"                  => VoiceClipMeta.new("tastes_like_brown", "Tastes kind of brown, actually.", 1.95_f32, 0.0_f32, OrbExpression::Neutral),
    "tastes_like_grape"                  => VoiceClipMeta.new("tastes_like_grape", "Okay, weird. That just tastes like grape.", 2.63_f32, 0.0_f32, OrbExpression::Neutral),
    "tastes_like_ass"                    => VoiceClipMeta.new("tastes_like_ass", "Oh god, it tastes like ass!", 4.59_f32, 0.0_f32, OrbExpression::Closed),
    "tastes_like_paste"                  => VoiceClipMeta.new("tastes_like_paste", "Tastes like... paste.", 1.75_f32, 0.0_f32, OrbExpression::Neutral),
    "tastes_like_mint"                   => VoiceClipMeta.new("tastes_like_mint", "Ooh, minty!", 1.25_f32, 0.0_f32, OrbExpression::Neutral),
    "tastes_like_diapers"                => VoiceClipMeta.new("tastes_like_diapers", "Ugh, tastes just like soiled diapers.", 2.40_f32, 0.0_f32, OrbExpression::Closed),
    "tastes_like_blue"                   => VoiceClipMeta.new("tastes_like_blue", "Tastes blue. Why does that taste blue? That doesn't make any sense.", 4.75_f32, 0.0_f32, OrbExpression::Startled),
    "ooo_greenleaf"                      => VoiceClipMeta.new("ooo_greenleaf", "Ooh, Greenleaf? You, uh, hanging out with Merlin again?", 3.30_f32, 0.0_f32, OrbExpression::Neutral),
    "ooo_honeyfrond"                     => VoiceClipMeta.new("ooo_honeyfrond", "Ooh, I haven't had Honeyfrond in so long.", 2.65_f32, 0.0_f32, OrbExpression::Neutral),
    "ugh_skullcap"                       => VoiceClipMeta.new("ugh_skullcap", "Ugh, Skullcap? You know, like, people actually die from this, right?", 3.85_f32, 0.0_f32, OrbExpression::Angry),
    "ooo_eye_of_beholder"                => VoiceClipMeta.new("ooo_eye_of_beholder", "Where the hell did you get an Eye of the Beholder? That shit is literally illegal in like seven different states and the Kingdom of Asgard.", 10.39_f32, 0.0_f32, OrbExpression::Startled),
    "ooo_imps_tail"                      => VoiceClipMeta.new("ooo_imps_tail", "Ooh, Imp's Tail? Thought they, uh, banned that one.", 4.62_f32, 0.0_f32, OrbExpression::Startled),
    "mandrake_crying"                    => VoiceClipMeta.new("mandrake_crying", "Oh jeez, shut that fucking thing up!", 2.71_f32, 0.0_f32, OrbExpression::Angry),
    "vomit"                              => VoiceClipMeta.new("vomit", "Blegh!", 1.49_f32, 2.0_f32, OrbExpression::Closed),
    "oh_god_please_dont_throw_me"        => VoiceClipMeta.new("oh_god_please_dont_throw_me", "Oh god, please don't throw me!", 3.95_f32, 0.0_f32, OrbExpression::Startled),
    "dizzy1"                             => VoiceClipMeta.new("dizzy1", "Why is the world spinning so much?", 3.21_f32, 0.0_f32, OrbExpression::Closed),
    "dizzy2"                             => VoiceClipMeta.new("dizzy2", "Oh god, why is the world spinning so much?", 3.59_f32, 0.0_f32, OrbExpression::Closed),
    "dizzy3"                             => VoiceClipMeta.new("dizzy3", "Oh, my head...", 2.69_f32, 0.0_f32, OrbExpression::Closed),
    "thats_a_seed1"                      => VoiceClipMeta.new("thats_a_seed1", "That's a seed. You should take it and put it into a pot and grow it into a plant.", 6.36_f32, 0.0_f32, OrbExpression::Neutral),
    "thats_a_seed2"                      => VoiceClipMeta.new("thats_a_seed2", "Ah, a seed! Gonna start up the, uh, weed farm again?", 3.98_f32, 0.0_f32, OrbExpression::Neutral),
    "thats_a_seed3"                      => VoiceClipMeta.new("thats_a_seed3", "I got some, uh, spare pots over there if you want to plant that.", 3.88_f32, 0.0_f32, OrbExpression::Neutral),
    "congrats"                           => VoiceClipMeta.new("congrats", "Oh my god, you filled out the entire Potionomicon! That's insane. Great work!", 8.35_f32, 0.0_f32, OrbExpression::Neutral),
    "yes"                                => VoiceClipMeta.new("yes", "Yes!", 0.70_f32, 0.0_f32, OrbExpression::Neutral),
    "no"                                 => VoiceClipMeta.new("no", "No!", 0.75_f32, 0.0_f32, OrbExpression::Angry),
  }

  IMPACT_LINE_IDS = {
    "oof",
    "owwie",
    "ouch",
  }

  FAILED_BREW_LINE_IDS = {
    "why_would_we_do_that",
    "thats_really_stupid",
    "shitty_wizard",
    "shitty_wizard2",
    "you_are_a_shitty_wizard",
    "why_would_you_mix_those_two_things",
  }

  DEFAULT_EAT_INGREDIENT_MAP = {
    "greenleaf"        => "tastes_like_green",
    "honeyfrond"       => "tastes_like_yellow",
    "skullcap"         => "tastes_like_blue",
    "spider"           => "tastes_like_spiders",
    "demonweed"        => "tastes_like_brown",
    "eye_of_beholding" => "tastes_like_grape",
    "imps_tail"        => "tastes_like_ass",
    "greenleaf_paste"  => "tastes_like_paste",
    "honeyfrond_paste" => "tastes_like_paste",
    "skullcap_paste"   => "tastes_like_mint",
    "mandrake"         => "tastes_like_diapers",
    "essence_of_hell"  => "tastes_like_red",
    "essence_of_imp"   => "tastes_like_red",
    "essence_of_gaze"  => "tastes_like_blue",
  }

  DEFAULT_OPPOSITE_PICKUP_MAP = {
    "greenleaf"        => "ooo_greenleaf",
    "honeyfrond"       => "ooo_honeyfrond",
    "skullcap"         => "ugh_skullcap",
    "eye_of_beholding" => "ooo_eye_of_beholder",
    "imps_tail"        => "ooo_imps_tail",
    "mandrake"         => "mandrake_crying",
  }

  EXTRA_LINE_IDS = {
    "yes",
    "no",
  }

  DIZZY_LINE_IDS = {
    "dizzy1",
    "dizzy2",
    "dizzy3",
  }

  SEED_PICKUP_LINE_IDS = {
    "thats_a_seed1",
    "thats_a_seed2",
    "thats_a_seed3",
  }

  @@line_cache = Hash(String, DialogLine).new
  @@line_hook_registered : Bool = false

  private def self.ensure_line_cache_hook! : Void
    return if @@line_hook_registered
    @@line_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@line_cache.clear
    end
  end

  # Loads `res://resources/dialog/potion_orb/<clip_id>.tres` when running inside
  # Godot (so Inspector caption/audio edits take effect immediately), or constructs
  # a matching `DialogLine` from `POTION_ORB_CLIPS` in headless Crystal specs.
  def self.load_or_build_orb_line(clip_id : String) : DialogLine?
    clean = clip_id.strip.downcase
    meta = POTION_ORB_CLIPS[clean]?
    return nil unless meta

    if Godot::Bridge.init_done?
      ensure_line_cache_hook!
      if (cached = @@line_cache[clean]?) && !cached.pointer.null? && cached.alive?
        return cached
      end

      tres_path = meta.resource_path
      if Godot::ResourceLoader.exists(tres_path)
        res = Godot::ResourceLoader.load(tres_path)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(DialogLine)
            typed.line_id = meta.id if typed.line_id.strip.empty?
            typed.audio_path = meta.audio_path if typed.audio_path.strip.empty?
            typed.caption = meta.caption if typed.caption.strip.empty?
            typed.non_interruptible = true if default_non_interruptible_id?(meta.id)
            if typed.orb_expression == OrbExpression::Neutral && meta.expression != OrbExpression::Neutral
              typed.orb_expression = meta.expression
            end
            @@line_cache[clean] = typed
            return typed
          end
        end
      end

      built = DialogLine.build(
        line_id: meta.id,
        caption: meta.caption,
        audio_path: meta.audio_path,
        speaker: Character::PotionOrb,
        volume_db: meta.volume_db,
        fallback_duration: meta.approx_duration,
        orb_expression: meta.expression
      )
      @@line_cache[clean] = built
      built
    else
      DialogLine.build(
        line_id: meta.id,
        caption: meta.caption,
        audio_path: meta.audio_path,
        speaker: Character::PotionOrb,
        volume_db: meta.volume_db,
        fallback_duration: meta.approx_duration,
        orb_expression: meta.expression
      )
    end
  end
end

# Inspector-editable mapping from an `ingredient_id` to a `DialogLine`.
@[Tool]
resource IngredientDialogEntry < Resource do
  @[Export]
  property ingredient_id : String = ""

  @[Export]
  property dialog_line : DialogLine? = nil

  def self.build(ingredient_id : String, line : DialogLine?) : IngredientDialogEntry
    inst = IngredientDialogEntry.create
    inst.ingredient_id = Alchemy.normalize_ingredient_id(ingredient_id)
    inst.dialog_line = line
    inst
  end

  def normalized_ingredient_id : String
    Alchemy.normalize_ingredient_id(@ingredient_id)
  end
end

# Master Potion Orb voice bank (`res://resources/dialog/potion_orb_voices.tres`).
@[Tool]
resource PotionOrbVoiceBank < Resource do
  @[Export]
  property impact_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property failed_brew_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property eat_entries : ::Array(IngredientDialogEntry) = [] of IngredientDialogEntry

  @[Export]
  property opposite_pickup_entries : ::Array(IngredientDialogEntry) = [] of IngredientDialogEntry

  @[Export]
  property vomit_line : DialogLine? = nil

  @[Export]
  property throw_plea_line : DialogLine? = nil

  @[Export]
  property dizzy_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property seed_pickup_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property congrats_line : DialogLine? = nil

  @[Export]
  property extra_lines : ::Array(DialogLine) = [] of DialogLine

  @last_impact_idx : Int32 = -1
  @last_failed_id : String = ""
  @last_dizzy_id : String = ""
  @last_seed_id : String = ""
  @seed_intro_index : Int32 = 0

  def reset_bags! : Void
    @last_impact_idx = -1
    @last_failed_id = ""
    @last_dizzy_id = ""
    @last_seed_id = ""
    @seed_intro_index = 0
  end

  def populate_defaults! : self
    @impact_lines.clear
    Dialog::IMPACT_LINE_IDS.each do |cid|
      if line = Dialog.load_or_build_orb_line(cid)
        @impact_lines << line
      end
    end

    @failed_brew_lines.clear
    Dialog::FAILED_BREW_LINE_IDS.each do |cid|
      if line = Dialog.load_or_build_orb_line(cid)
        @failed_brew_lines << line
      end
    end

    @eat_entries.clear
    Dialog::DEFAULT_EAT_INGREDIENT_MAP.each do |ing_id, cid|
      if line = Dialog.load_or_build_orb_line(cid)
        @eat_entries << IngredientDialogEntry.build(ing_id, line)
      end
    end

    @opposite_pickup_entries.clear
    Dialog::DEFAULT_OPPOSITE_PICKUP_MAP.each do |ing_id, cid|
      if line = Dialog.load_or_build_orb_line(cid)
        @opposite_pickup_entries << IngredientDialogEntry.build(ing_id, line)
      end
    end

    @vomit_line = Dialog.load_or_build_orb_line("vomit")
    @throw_plea_line = Dialog.load_or_build_orb_line("oh_god_please_dont_throw_me")

    @dizzy_lines.clear
    Dialog::DIZZY_LINE_IDS.each do |cid|
      if line = Dialog.load_or_build_orb_line(cid)
        @dizzy_lines << line
      end
    end

    @seed_pickup_lines.clear
    Dialog::SEED_PICKUP_LINE_IDS.each do |cid|
      if line = Dialog.load_or_build_orb_line(cid)
        @seed_pickup_lines << line
      end
    end

    @congrats_line = Dialog.load_or_build_orb_line("congrats")

    @extra_lines.clear
    Dialog::EXTRA_LINE_IDS.each do |cid|
      if line = Dialog.load_or_build_orb_line(cid)
        @extra_lines << line
      end
    end

    self
  end

  def ensure_defaults_if_empty! : self
    if @impact_lines.empty? && @failed_brew_lines.empty? && @eat_entries.empty?
      return populate_defaults!
    end
    @vomit_line ||= Dialog.load_or_build_orb_line("vomit")
    @throw_plea_line ||= Dialog.load_or_build_orb_line("oh_god_please_dont_throw_me")
    if @dizzy_lines.empty?
      Dialog::DIZZY_LINE_IDS.each do |cid|
        if line = Dialog.load_or_build_orb_line(cid)
          @dizzy_lines << line
        end
      end
    end
    if @seed_pickup_lines.empty?
      Dialog::SEED_PICKUP_LINE_IDS.each do |cid|
        if line = Dialog.load_or_build_orb_line(cid)
          @seed_pickup_lines << line
        end
      end
    end
    @congrats_line ||= Dialog.load_or_build_orb_line("congrats")
    self
  end

  def eat_line_for(ingredient_id : String) : DialogLine?
    clean = Alchemy.normalize_ingredient_id(ingredient_id)
    return nil if clean.empty?
    ensure_defaults_if_empty!

    @eat_entries.each do |entry|
      if entry.normalized_ingredient_id == clean
        if line = entry.dialog_line
          return line
        end
      end
    end
    nil
  end

  def opposite_pickup_line_for(ingredient_id : String) : DialogLine?
    clean = Alchemy.normalize_ingredient_id(ingredient_id)
    return nil if clean.empty?
    ensure_defaults_if_empty!

    @opposite_pickup_entries.each do |entry|
      if entry.normalized_ingredient_id == clean
        if line = entry.dialog_line
          return line
        end
      end
    end
    nil
  end

  def next_impact_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    count = @impact_lines.size
    return nil if count == 0
    return @impact_lines[0] if count == 1

    idx = rng ? rng.rand(count) : rand(count)
    if idx == @last_impact_idx
      step = rng ? rng.rand(count - 1) : rand(count - 1)
      idx = (idx + 1 + step) % count
    end
    @last_impact_idx = idx
    @impact_lines[idx]
  end

  def next_failed_brew_line(mixed_item_count : Int32 = 2, rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    return nil if @failed_brew_lines.empty?

    eligible = @failed_brew_lines.select do |line|
      if mixed_item_count < 2 && line.effective_id == "why_would_you_mix_those_two_things"
        false
      else
        true
      end
    end
    eligible = @failed_brew_lines if eligible.empty?
    return eligible[0] if eligible.size == 1

    candidates = eligible.reject { |line| line.effective_id == @last_failed_id }
    candidates = eligible if candidates.empty?
    pick_idx = rng ? rng.rand(candidates.size) : rand(candidates.size)
    chosen = candidates[pick_idx]
    @last_failed_id = chosen.effective_id
    chosen
  end

  def next_dizzy_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    return nil if @dizzy_lines.empty?
    return @dizzy_lines[0] if @dizzy_lines.size == 1

    candidates = @dizzy_lines.reject { |line| line.effective_id == @last_dizzy_id }
    candidates = @dizzy_lines if candidates.empty?
    pick_idx = rng ? rng.rand(candidates.size) : rand(candidates.size)
    chosen = candidates[pick_idx]
    @last_dizzy_id = chosen.effective_id
    chosen
  end

  def next_seed_pickup_line(handler : DialogHandler? = nil, rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    return nil if @seed_pickup_lines.empty?
    return @seed_pickup_lines[0] if @seed_pickup_lines.size == 1

    if h = handler
      @seed_pickup_lines.each do |line|
        return line unless h.has_said_line?(line.effective_id)
      end
    elsif @seed_intro_index < @seed_pickup_lines.size
      line = @seed_pickup_lines[@seed_intro_index]
      @seed_intro_index += 1
      @last_seed_id = line.effective_id
      return line
    end

    candidates = @seed_pickup_lines.reject { |line| line.effective_id == @last_seed_id }
    candidates = @seed_pickup_lines if candidates.empty?
    pick_idx = rng ? rng.rand(candidates.size) : rand(candidates.size)
    candidates[pick_idx]
  end

  def mark_seed_line_played!(line_id : String) : Void
    @last_seed_id = line_id
  end

  @@cached_master : PotionOrbVoiceBank? = nil
  @@master_hook_registered : Bool = false

  protected def self.register_master_cleanup! : Void
    return if @@master_hook_registered
    @@master_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@cached_master = nil
    end
  end

  def self.clear_cache! : Void
    @@cached_master = nil
  end

  def self.load_master(reload : Bool = false) : PotionOrbVoiceBank
    if Godot::Bridge.init_done?
      register_master_cleanup!
      if !reload && (cached = @@cached_master) && !cached.pointer.null? && cached.alive?
        return cached
      end

      if Godot::ResourceLoader.exists(Dialog::DEFAULT_ORB_VOICE_BANK_PATH)
        cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
        res = Godot::ResourceLoader.load(Dialog::DEFAULT_ORB_VOICE_BANK_PATH, "", cache_mode)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(PotionOrbVoiceBank)
            typed.ensure_defaults_if_empty!
            @@cached_master = typed
            return typed
          end
        end
      end

      inst = PotionOrbVoiceBank.create
      inst.populate_defaults!
      @@cached_master = inst
      inst
    else
      if !reload && (cached = @@cached_master)
        return cached
      end
      inst = PotionOrbVoiceBank.new
      inst.populate_defaults!
      @@cached_master = inst
      inst
    end
  end
end

module Dialog
  def self.save_potion_orb_resources!(overwrite : Bool = true) : Bool
    return false unless Godot::Bridge.init_done?

    abs_dir = Godot::ProjectSettings.globalize_path(POTION_ORB_DIALOG_DIR)
    Godot::DirAccess.make_dir_recursive_absolute(abs_dir)

    POTION_ORB_CLIPS.each_value do |meta|
      if overwrite || !Godot::ResourceLoader.exists(meta.resource_path)
        line = DialogLine.build(
          line_id: meta.id,
          caption: meta.caption,
          audio_path: meta.audio_path,
          speaker: Character::PotionOrb,
          volume_db: meta.volume_db,
          fallback_duration: meta.approx_duration,
          orb_expression: meta.expression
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

    @@line_cache.clear
    if overwrite || !Godot::ResourceLoader.exists(DEFAULT_ORB_VOICE_BANK_PATH)
      bank = PotionOrbVoiceBank.create
      bank.populate_defaults!
      err_bank = Godot::ResourceSaver.save(bank, DEFAULT_ORB_VOICE_BANK_PATH, Godot::ResourceSaver::SaverFlags::FlagNone)
      if err_bank != Godot::Error::Ok
        Godot.printerr("[Dialog] Failed saving #{DEFAULT_ORB_VOICE_BANK_PATH}: #{err_bank}")
        return false
      end
      PotionOrbVoiceBank.clear_cache!
    end

    true
  end

  module PotionOrbVoices
    # Triggered when an ingredient is fed into the Potion Orb (`PotionOrb#feed_recipe_ingredient`).
    # Automatically tracked so each `tastes_like_*` line always plays on first usage and only periodically thereafter.
    def self.trigger_eat_ingredient!(
      ingredient_id : String,
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || PotionOrbVoiceBank.load_master
      return nil unless line = vb.eat_line_for(ingredient_id)
      h.play_line(line, Priority::ActionReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: true) ? line : nil
    end

    # Triggered the exact moment a brew turns into `failed_brew`.
    def self.trigger_failed_brew!(
      mixed_item_count : Int32 = 2,
      source_3d : Godot::Node3D? = nil,
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || PotionOrbVoiceBank.load_master
      return nil unless line = vb.next_failed_brew_line(mixed_item_count)
      h.play_line(line, Priority::OutcomeReaction, source_3d: source_3d, is_impact_bark: false, track_auto_repeat: false) ? line : nil
    end

    # Triggered each time a thrown `WorldPotionOrb` hits a surface in the 3D world.
    def self.trigger_thrown_impact!(
      world_orb : Godot::Node3D?,
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || PotionOrbVoiceBank.load_master
      return nil unless line = vb.next_impact_line
      h.play_line(line, Priority::ActionReaction, source_3d: world_orb, is_impact_bark: true, track_auto_repeat: false) ? line : nil
    end

    # Triggered when an ingredient is picked up in the opposite hand while holding the Potion Orb.
    # Automatically tracked so `ooo_*` / `ugh_*` always play on first usage and only periodically thereafter.
    def self.trigger_opposite_hand_pickup!(
      ingredient_id : String,
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || PotionOrbVoiceBank.load_master
      return nil unless line = vb.opposite_pickup_line_for(ingredient_id)
      h.play_line(line, Priority::AmbientBark, source_3d: nil, is_impact_bark: false, track_auto_repeat: true) ? line : nil
    end

    # Triggered when spitting up / extracting a potion or dumping an ingredient out of the Potion Orb (`Tab` / `R`).
    def self.trigger_vomit!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
      context : Godot::Node? = nil,
    ) : DialogLine?
      resolved_handler = handler
      if resolved_handler.nil? && (ctx = context) && Godot::Bridge.init_done? && !ctx.pointer.null? && ctx.alive? && ctx.is_inside_tree
        tree = ctx.get_tree
        if !tree.pointer.null? && tree.alive?
          cs = tree.get_current_scene
          host = (!cs.pointer.null? && cs.alive?) ? cs : ctx
          resolved_handler = DialogHandler.ensure_in_tree!(host)
        end
      end
      return nil unless h = resolved_handler
      vb = bank || PotionOrbVoiceBank.load_master
      vb.ensure_defaults_if_empty!
      return nil unless line = vb.vomit_line
      h.play_orb_spit_overlay!(line) ? line : nil
    end

    # Triggered when holding `LMB` / `RMB` to 100% full throw charge while holding the Potion Orb.
    def self.trigger_throw_windup!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || PotionOrbVoiceBank.load_master
      vb.ensure_defaults_if_empty!
      return nil unless line = vb.throw_plea_line
      h.play_line(line, Priority::ActionReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false) ? line : nil
    end

    # Triggered right after shaking stops while the potion/ingredients are still inside the Orb
    # (before `Tab` / `R` spits out the potion).
    def self.trigger_dizzy!(
      source_3d : Godot::Node3D? = nil,
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
      context : Godot::Node? = nil,
    ) : DialogLine?
      resolved_handler = handler
      if resolved_handler.nil? && (ctx = context) && Godot::Bridge.init_done? && !ctx.pointer.null? && ctx.alive? && ctx.is_inside_tree
        tree = ctx.get_tree
        if !tree.pointer.null? && tree.alive?
          cs = tree.get_current_scene
          host = (!cs.pointer.null? && cs.alive?) ? cs : ctx
          resolved_handler = DialogHandler.ensure_in_tree!(host)
        end
      end
      return nil unless h = resolved_handler
      if (cur = h.active_line_for(Character::PotionOrb)) && Dialog.post_shake_dizzy_id?(cur.effective_id)
        return nil
      end
      vb = bank || PotionOrbVoiceBank.load_master
      return nil unless line = vb.next_dizzy_line
      played = h.play_line(
        line,
        Priority::ActionReaction,
        source_3d: source_3d,
        is_impact_bark: false,
        track_auto_repeat: false,
        allow_concurrent_other_speakers: true
      )
      played ? line : nil
    end

    # Triggered whenever the player picks up any seed (`greenleaf_seed`, `honeyfrond_seed`, `babydrake`, `demonseed`).
    def self.trigger_seed_pickup!(
      seed_id : String = "",
      source_3d : Godot::Node3D? = nil,
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || PotionOrbVoiceBank.load_master
      return nil unless line = vb.next_seed_pickup_line(h)
      if h.play_line(line, Priority::AmbientBark, source_3d: source_3d, is_impact_bark: false, track_auto_repeat: true)
        vb.mark_seed_line_played!(line.effective_id)
        line
      else
        nil
      end
    end

    # Triggered once when the player discovers every entry across the entire Potionomicon!
    def self.trigger_congrats!(
      source_3d : Godot::Node3D? = nil,
      handler : DialogHandler? = DialogHandler.instance,
      bank : PotionOrbVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || PotionOrbVoiceBank.load_master
      vb.ensure_defaults_if_empty!
      return nil unless line = vb.congrats_line
      h.play_line(line, Priority::OutcomeReaction, source_3d: source_3d, is_impact_bark: false, track_auto_repeat: false) ? line : nil
    end
  end
end
