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

    def initialize(@id : String, @caption : String, @approx_duration : Float32 = 1.60_f32)
    end

    def audio_path : String
      "#{POTION_ORB_SOUNDS_DIR}/#{@id}.ogg"
    end

    def resource_path : String
      "#{POTION_ORB_DIALOG_DIR}/#{@id}.tres"
    end
  end

  # Verbatim transcriptions for all 26 voice clips in `res://sounds/potion_orb/`
  POTION_ORB_CLIPS = {
    "oof"                                => VoiceClipMeta.new("oof", "Oof!", 0.55_f32),
    "ouch"                               => VoiceClipMeta.new("ouch", "Ouch!", 0.65_f32),
    "owwie"                              => VoiceClipMeta.new("owwie", "Owwie!", 0.70_f32),
    "why_would_we_do_that"               => VoiceClipMeta.new("why_would_we_do_that", "Why would you do that?", 1.45_f32),
    "thats_really_stupid"                => VoiceClipMeta.new("thats_really_stupid", "That's really stupid.", 1.40_f32),
    "shitty_wizard"                      => VoiceClipMeta.new("shitty_wizard", "Shitty wizard.", 1.15_f32),
    "shitty_wizard2"                     => VoiceClipMeta.new("shitty_wizard2", "Shitty wizard.", 1.20_f32),
    "you_are_a_shitty_wizard"            => VoiceClipMeta.new("you_are_a_shitty_wizard", "You are a very shitty wizard.", 1.95_f32),
    "why_would_you_mix_those_two_things" => VoiceClipMeta.new("why_would_you_mix_those_two_things", "Why would you mix those two things?", 1.90_f32),
    "tastes_like_green"                  => VoiceClipMeta.new("tastes_like_green", "Tastes like... green.", 1.75_f32),
    "tastes_like_yellow"                 => VoiceClipMeta.new("tastes_like_yellow", "Tastes like... yellow?", 1.80_f32),
    "tastes_like_red"                    => VoiceClipMeta.new("tastes_like_red", "Tastes kind of red, actually.", 1.95_f32),
    "tastes_like_spiders"                => VoiceClipMeta.new("tastes_like_spiders", "Yeah, that just tastes like spiders.", 2.15_f32),
    "tastes_like_brown"                  => VoiceClipMeta.new("tastes_like_brown", "Tastes kind of brown, actually.", 1.95_f32),
    "tastes_like_grape"                  => VoiceClipMeta.new("tastes_like_grape", "Okay, weird. That just tastes like grape.", 2.45_f32),
    "tastes_like_paste"                  => VoiceClipMeta.new("tastes_like_paste", "Tastes like... paste.", 1.75_f32),
    "tastes_like_mint"                   => VoiceClipMeta.new("tastes_like_mint", "Ooh, minty!", 1.25_f32),
    "tastes_like_diapers"                => VoiceClipMeta.new("tastes_like_diapers", "Ugh, tastes just like soiled diapers.", 2.40_f32),
    "ooo_greenleaf"                      => VoiceClipMeta.new("ooo_greenleaf", "Ooh, Greenleaf? You, uh, hanging out with Merlin again?", 3.30_f32),
    "ooo_honeyfrond"                     => VoiceClipMeta.new("ooo_honeyfrond", "Ooh, I haven't had Honeyfrond in so long.", 2.65_f32),
    "ugh_skullcap"                       => VoiceClipMeta.new("ugh_skullcap", "Ugh, Skullcap? You know, like, people actually die from this, right?", 3.85_f32),
    "tastes_like_blue"                   => VoiceClipMeta.new("tastes_like_blue", "Tastes blue. Why does that taste blue? That doesn't make any sense.", 3.70_f32),
    "vomit"                              => VoiceClipMeta.new("vomit", "Blegh!", 0.95_f32),
    "mandrake_crying"                    => VoiceClipMeta.new("mandrake_crying", "Oh jeez, shut that fucking thing up!", 2.20_f32),
    "yes"                                => VoiceClipMeta.new("yes", "Yes!", 0.70_f32),
    "no"                                 => VoiceClipMeta.new("no", "No!", 0.75_f32),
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
    "skullcap"         => "tastes_like_red",
    "spider"           => "tastes_like_spiders",
    "demonweed"        => "tastes_like_brown",
    "basic_salve"      => "tastes_like_grape",
    "greenleaf_paste"  => "tastes_like_paste",
    "honeyfrond_paste" => "tastes_like_paste",
    "skullcap_paste"   => "tastes_like_mint",
    "mandrake"         => "tastes_like_diapers",
  }

  DEFAULT_OPPOSITE_PICKUP_MAP = {
    "greenleaf"  => "ooo_greenleaf",
    "honeyfrond" => "ooo_honeyfrond",
    "skullcap"   => "ugh_skullcap",
  }

  EXTRA_LINE_IDS = {
    "tastes_like_blue",
    "vomit",
    "mandrake_crying",
    "yes",
    "no",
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
        fallback_duration: meta.approx_duration
      )
      @@line_cache[clean] = built
      built
    else
      DialogLine.build(
        line_id: meta.id,
        caption: meta.caption,
        audio_path: meta.audio_path,
        speaker: Character::PotionOrb,
        fallback_duration: meta.approx_duration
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
    inst = Godot::Bridge.init_done? ? IngredientDialogEntry.create : IngredientDialogEntry.new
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
  property extra_lines : ::Array(DialogLine) = [] of DialogLine

  @last_impact_idx : Int32 = -1
  @last_failed_id : String = ""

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

  @@cached_master : PotionOrbVoiceBank? = nil
  @@master_hook_registered : Bool = false

  protected def self.register_master_cleanup! : Void
    return if @@master_hook_registered
    @@master_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@cached_master = nil
    end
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
      inst = PotionOrbVoiceBank.new
      inst.populate_defaults!
      inst
    end
  end
end

module Dialog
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
  end
end
