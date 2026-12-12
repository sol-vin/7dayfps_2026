# ==============================================================================
# Opening Tutorial Conversation & Verbatim 16-Clip Dialog Registry
# ==============================================================================
# Interleaves `sounds/wizard/tutorial1..7.ogg` (`Wizard`) and
# `sounds/potion_orb/tutorial1..9.ogg` (`PotionOrb`) into an Inspector-editable
# `Conversation` resource (`res://resources/dialog/opening_tutorial.tres`) with
# 5 built-in interaction pause gates so the player completes each task before
# the conversation advances.

module Dialog
  OPENING_TUTORIAL_CONV_ID   = "opening_tutorial"
  OPENING_TUTORIAL_CONV_PATH = "res://resources/dialog/opening_tutorial.tres"
  WIZARD_DIALOG_DIR          = "res://resources/dialog/wizard"
  WIZARD_SOUNDS_DIR          = "res://sounds/wizard"

  GATE_MOVE_AND_LOOK      = "move_and_look"
  GATE_GRAB_INGREDIENT    = "grab_ingredient"
  GATE_FEED_AND_SHAKE     = "feed_and_shake"
  GATE_EXTRACT_WITH_TAB   = "extract_with_tab"
  GATE_GRAB_AND_FLIP_BOOK = "grab_and_flip_book"

  struct TutorialClipSpec
    getter line_id : String
    getter speaker : Character
    getter audio_path : String
    getter resource_path : String
    getter caption : String
    getter approx_duration : Float32
    getter post_delay : Float32
    getter pause_after : Bool
    getter gate_key : String
    getter orb_expression : OrbExpression

    def initialize(
      @line_id : String,
      @speaker : Character,
      @audio_path : String,
      @resource_path : String,
      @caption : String,
      @approx_duration : Float32 = 2.0_f32,
      @post_delay : Float32 = 0.16_f32,
      @pause_after : Bool = false,
      @gate_key : String = "",
      orb_expression : OrbExpression? = nil,
    )
      @orb_expression = orb_expression || Dialog.default_orb_expression_for_id(@line_id)
    end
  end

  OPENING_TUTORIAL_SEQUENCE = [
    TutorialClipSpec.new(
      line_id: "wizard_tutorial1",
      speaker: Character::Wizard,
      audio_path: "#{WIZARD_SOUNDS_DIR}/tutorial1.ogg",
      resource_path: "#{WIZARD_DIALOG_DIR}/tutorial1.tres",
      caption: "(Groans groggily...)",
      approx_duration: 1.25_f32,
      post_delay: 0.22_f32
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial1",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial1.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial1.tres",
      caption: "Oh, good. You're awake. I thought your heart really gave out this time.",
      approx_duration: 3.30_f32,
      post_delay: 0.18_f32
    ),
    TutorialClipSpec.new(
      line_id: "wizard_tutorial2",
      speaker: Character::Wizard,
      audio_path: "#{WIZARD_SOUNDS_DIR}/tutorial2.ogg",
      resource_path: "#{WIZARD_DIALOG_DIR}/tutorial2.tres",
      caption: "Who... who said that?!",
      approx_duration: 1.70_f32,
      post_delay: 0.14_f32
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial2",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial2.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial2.tres",
      caption: "It's your orb. You realize downing amnesia potions every weekend won't really make you feel any better, right? And it sure as hell won't bring her back. Get your shit together, man.",
      approx_duration: 7.45_f32,
      post_delay: 0.18_f32
    ),
    TutorialClipSpec.new(
      line_id: "wizard_tutorial3",
      speaker: Character::Wizard,
      audio_path: "#{WIZARD_SOUNDS_DIR}/tutorial3.ogg",
      resource_path: "#{WIZARD_DIALOG_DIR}/tutorial3.tres",
      caption: "What?! What are you talking about? Where am I?!",
      approx_duration: 2.85_f32,
      post_delay: 0.16_f32
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial3",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial3.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial3.tres",
      caption: "Yeah, don't worry about it, I know the drill. Let me catch you back up to speed. You're a wizard and you're in your spire, you make potions. Move the mouse to look around and WASD keys to walk.",
      approx_duration: 7.80_f32,
      post_delay: 0.14_f32,
      pause_after: true,
      gate_key: GATE_MOVE_AND_LOOK
    ),
    TutorialClipSpec.new(
      line_id: "wizard_tutorial4",
      speaker: Character::Wizard,
      audio_path: "#{WIZARD_SOUNDS_DIR}/tutorial4.ogg",
      resource_path: "#{WIZARD_DIALOG_DIR}/tutorial4.tres",
      caption: "I don't know what any of that means...",
      approx_duration: 2.30_f32,
      post_delay: 0.14_f32
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial4",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial4.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial4.tres",
      caption: "Yeah, you do. To make a potion, you need ingredients. Right-click one to grab it with your right hand. You can also use your left-click to grab things with your left hand, but I'm already here.",
      approx_duration: 7.80_f32,
      post_delay: 0.14_f32,
      pause_after: true,
      gate_key: GATE_GRAB_INGREDIENT
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial5",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial5.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial5.tres",
      caption: "Okay, feed them to me by holding E and dragging it to my mouth. Then hold Q and give me a good shake.",
      approx_duration: 4.95_f32,
      post_delay: 0.14_f32,
      pause_after: true,
      gate_key: GATE_FEED_AND_SHAKE
    ),
    TutorialClipSpec.new(
      line_id: "wizard_tutorial5",
      speaker: Character::Wizard,
      audio_path: "#{WIZARD_SOUNDS_DIR}/tutorial5.ogg",
      resource_path: "#{WIZARD_DIALOG_DIR}/tutorial5.tres",
      caption: "Colors...",
      approx_duration: 1.40_f32,
      post_delay: 0.15_f32
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial6",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial6.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial6.tres",
      caption: "Now, get this shit out of me with Tab.",
      approx_duration: 2.25_f32,
      post_delay: 0.12_f32,
      pause_after: true,
      gate_key: GATE_EXTRACT_WITH_TAB
    ),
    TutorialClipSpec.new(
      line_id: "wizard_tutorial6",
      speaker: Character::Wizard,
      audio_path: "#{WIZARD_SOUNDS_DIR}/tutorial6.ogg",
      resource_path: "#{WIZARD_DIALOG_DIR}/tutorial6.tres",
      caption: "Oh, Lord, where did this flask come from?",
      approx_duration: 2.55_f32,
      post_delay: 0.16_f32
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial7",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial7.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial7.tres",
      caption: "I don't know, but the resulting potion will be recorded in your Potionomicon. Go grab it from that table over there and flip through it with R.",
      approx_duration: 5.85_f32,
      post_delay: 0.14_f32,
      pause_after: true,
      gate_key: GATE_GRAB_AND_FLIP_BOOK
    ),
    TutorialClipSpec.new(
      line_id: "wizard_tutorial7",
      speaker: Character::Wizard,
      audio_path: "#{WIZARD_SOUNDS_DIR}/tutorial7.ogg",
      resource_path: "#{WIZARD_DIALOG_DIR}/tutorial7.tres",
      caption: "But there's nothing in here...",
      approx_duration: 2.20_f32,
      post_delay: 0.15_f32
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial8",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial8.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial8.tres",
      caption: "It's magically tied to your knowledge of potion making, hence why it's empty. Again.",
      approx_duration: 4.55_f32,
      post_delay: 0.22_f32
    ),
    TutorialClipSpec.new(
      line_id: "orb_tutorial9",
      speaker: Character::PotionOrb,
      audio_path: "#{POTION_ORB_SOUNDS_DIR}/tutorial9.ogg",
      resource_path: "#{POTION_ORB_DIALOG_DIR}/tutorial9.tres",
      caption: "You can click to gently drop an item you're holding, or hold it down and release it for a long throw.",
      approx_duration: 5.65_f32,
      post_delay: 0.15_f32
    ),
  ]

  def self.build_tutorial_line(spec : TutorialClipSpec) : DialogLine
    if Godot::Bridge.init_done? && Godot::ResourceLoader.exists(spec.resource_path)
      res = Godot::ResourceLoader.load(spec.resource_path)
      if !res.pointer.null?
        if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(DialogLine)
          typed.line_id = spec.line_id if typed.line_id.strip.empty?
          typed.audio_path = spec.audio_path if typed.audio_path.strip.empty?
          typed.caption = spec.caption if typed.caption.strip.empty?
          if typed.orb_expression == OrbExpression::Neutral && spec.orb_expression != OrbExpression::Neutral
            typed.orb_expression = spec.orb_expression
          end
          return typed
        end
      end
    end

    DialogLine.build(
      line_id: spec.line_id,
      caption: spec.caption,
      audio_path: spec.audio_path,
      speaker: spec.speaker,
      post_delay: spec.post_delay,
      fallback_duration: spec.approx_duration,
      pause_conversation_after: spec.pause_after,
      gate_key: spec.gate_key,
      orb_expression: spec.orb_expression
    )
  end

  def self.build_opening_tutorial_conversation : Conversation
    lines = OPENING_TUTORIAL_SEQUENCE.map { |spec| build_tutorial_line(spec) }
    Conversation.build(OPENING_TUTORIAL_CONV_ID, lines, interruptible: false)
  end

  def self.load_or_build_opening_tutorial_conversation(reload : Bool = false) : Conversation
    if Godot::Bridge.init_done? && Godot::ResourceLoader.exists(OPENING_TUTORIAL_CONV_PATH)
      cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
      res = Godot::ResourceLoader.load(OPENING_TUTORIAL_CONV_PATH, "", cache_mode)
      if !res.pointer.null?
        if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(Conversation)
          return typed unless typed.empty?
        end
      end
    end
    build_opening_tutorial_conversation
  end

  # Saves all 16 `DialogLine` `.tres` files (`res://resources/dialog/wizard/tutorial1..7.tres`
  # and `res://resources/dialog/potion_orb/tutorial1..9.tres`) plus the master
  # `res://resources/dialog/opening_tutorial.tres` `Conversation` resource for Inspector editing.
  def self.save_opening_tutorial_resources!(overwrite : Bool = true) : Bool
    return false unless Godot::Bridge.init_done?

    [WIZARD_DIALOG_DIR, POTION_ORB_DIALOG_DIR].each do |dir_res|
      abs_dir = Godot::ProjectSettings.globalize_path(dir_res)
      Godot::DirAccess.make_dir_recursive_absolute(abs_dir)
    end

    saved_lines = [] of DialogLine
    OPENING_TUTORIAL_SEQUENCE.each do |spec|
      if overwrite || !Godot::ResourceLoader.exists(spec.resource_path)
        line = DialogLine.build(
          line_id: spec.line_id,
          caption: spec.caption,
          audio_path: spec.audio_path,
          speaker: spec.speaker,
          post_delay: spec.post_delay,
          fallback_duration: spec.approx_duration,
          pause_conversation_after: spec.pause_after,
          gate_key: spec.gate_key,
          orb_expression: spec.orb_expression
        )
        if Godot::ResourceLoader.exists(spec.audio_path)
          if imported_stream = Godot::ResourceLoader.load(spec.audio_path).godot_as?(Godot::AudioStream)
            if !imported_stream.pointer.null? && imported_stream.alive?
              line.audio_stream = imported_stream
            end
          end
        end
        err = Godot::ResourceSaver.save(line, spec.resource_path, Godot::ResourceSaver::SaverFlags::FlagNone)
        if err != Godot::Error::Ok
          Godot.printerr("[Dialog] Failed saving #{spec.resource_path}: #{err}")
          return false
        end
      end

      loaded = Godot::ResourceLoader.load(spec.resource_path, "", Godot::ResourceLoader::CacheMode::CacheModeReplace)
      if !loaded.pointer.null?
        if typed_line = Godot::Bridge.find_alive_instance(loaded.pointer).as?(DialogLine)
          saved_lines << typed_line
          next
        end
      end
      saved_lines << build_tutorial_line(spec)
    end

    if overwrite || !Godot::ResourceLoader.exists(OPENING_TUTORIAL_CONV_PATH)
      conv = Conversation.build(OPENING_TUTORIAL_CONV_ID, saved_lines, interruptible: false)
      err_conv = Godot::ResourceSaver.save(conv, OPENING_TUTORIAL_CONV_PATH, Godot::ResourceSaver::SaverFlags::FlagNone)
      if err_conv != Godot::Error::Ok
        Godot.printerr("[Dialog] Failed saving #{OPENING_TUTORIAL_CONV_PATH}: #{err_conv}")
        return false
      end
    end

    true
  end
end
