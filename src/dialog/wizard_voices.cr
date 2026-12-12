# ==============================================================================
# Wizard Voice Bank & Gameplay Reactions (`WizardVoiceBank`)
# ==============================================================================
# Maps all 160 gameplay Wizard voice clips in `res://sounds/wizard/*.ogg`
# (excluding `tutorial1..7`, which belong to `opening_tutorial_dialog.cr`) to
# Inspector-editable `DialogLine` resources (`res://resources/dialog/wizard/*.tres`)
# and master `WizardVoiceBank` (`res://resources/dialog/wizard_voices.tres`):
# - Specific potion & paste brew reactions (all 58 named potions/pastes, 72 clips)
# - Generic brew boasts (`success1..7` + `wow`)
# - Failed / foul brew laments & disgust (`failure1..6` + `foul_brew1..9`, 15 clips)
# - Raw ingredient pickup barks (`greenleaf`, `demonweed`, `skullcap`, `honeyfrond`,
#   `imps_tail`, `eye_of_beholding`, `mandrake`, `spider`, 23 clips)
# - Explosions (`wow` + `explosion1..4`, non-interruptible)
# - Spider kills (`killing_spider1..3`, non-interruptible)
# - Stink vapor cloud reactions (`stink1..7`)
# - Potion of the Third Eye epiphanies (`third_eye1..6`)
# - Potion of the Fourth Wall meta vapor reactions (`fourth_wall_break1..4` + `fouth_wall_break5`)
# - Itchy Salve vapor discomfort (`itchy_salve3..4`)
# - Shady Seller door-knock remarks (`seller_knocks1..5`)

module Dialog
  WIZARD_VOICE_BANK_PATH = "res://resources/dialog/wizard_voices.tres"

  struct WizardClipMeta
    getter file_stem : String
    getter line_id : String
    getter caption : String
    getter approx_duration : Float32

    def initialize(@file_stem : String, @caption : String, @approx_duration : Float32 = 2.40_f32)
      @line_id = "wizard_#{@file_stem}"
    end

    def audio_path : String
      "#{WIZARD_SOUNDS_DIR}/#{@file_stem}.ogg"
    end

    def resource_path : String
      "#{WIZARD_DIALOG_DIR}/#{@file_stem}.tres"
    end
  end

  # Verbatim transcriptions for all 160 gameplay Wizard voice clips in `res://sounds/wizard/*.ogg`
  WIZARD_BREW_CLIPS = {
    # --- Generic Brew Failure & Foul Brew Reactions (15 clips) ---
    "failure1"   => WizardClipMeta.new("failure1", "Another failure...", 2.29_f32),
    "failure2"   => WizardClipMeta.new("failure2", "I guess learning is really its own reward.", 3.92_f32),
    "failure3"   => WizardClipMeta.new("failure3", "Jesus, I'm a fraud.", 2.60_f32),
    "failure4"   => WizardClipMeta.new("failure4", "What a fool I have been.", 2.66_f32),
    "failure5"   => WizardClipMeta.new("failure5", "Maybe the orb is right... maybe I am a shitty wizard.", 4.11_f32),
    "failure6"   => WizardClipMeta.new("failure6", "Abysmal.", 1.17_f32),
    "foul_brew1" => WizardClipMeta.new("foul_brew1", "A brew most foul.", 2.10_f32),
    "foul_brew2" => WizardClipMeta.new("foul_brew2", "How repulsive.", 1.75_f32),
    "foul_brew3" => WizardClipMeta.new("foul_brew3", "Repulsive.", 1.45_f32),
    "foul_brew4" => WizardClipMeta.new("foul_brew4", "Disgusting.", 1.50_f32),
    "foul_brew5" => WizardClipMeta.new("foul_brew5", "Oh God, it smells so bad!", 2.55_f32),
    "foul_brew6" => WizardClipMeta.new("foul_brew6", "What an awful brew.", 2.05_f32),
    "foul_brew7" => WizardClipMeta.new("foul_brew7", "What a foul brew.", 1.95_f32),
    "foul_brew8" => WizardClipMeta.new("foul_brew8", "Most evil brew.", 1.90_f32),
    "foul_brew9" => WizardClipMeta.new("foul_brew9", "I'm gonna get banned from the kingdom for this one.", 3.30_f32),

    # --- Generic Brew Success Boasts & Exclamations (8 clips) ---
    "success1" => WizardClipMeta.new("success1", "Genius personified!", 2.10_f32),
    "success2" => WizardClipMeta.new("success2", "I truly am a genius!", 2.32_f32),
    "success3" => WizardClipMeta.new("success3", "I guess even a broken clock like me could be right twice a day.", 4.12_f32),
    "success4" => WizardClipMeta.new("success4", "I am a beacon of knowledge in a sea of ignorance!", 4.08_f32),
    "success5" => WizardClipMeta.new("success5", "Oh, yes, I remember that one now.", 3.06_f32),
    "success6" => WizardClipMeta.new("success6", "Ah, a most splendiferous potion!", 2.87_f32),
    "success7" => WizardClipMeta.new("success7", "I wonder, if I make one this good, if my ex-wife will come back.", 4.56_f32),
    "wow"      => WizardClipMeta.new("wow", "Wow!", 1.50_f32),

    # --- Specific Potion & Paste Brew Lines (72 clips + 2 itchy vapor lines) ---
    "abyssal_hangover1"            => WizardClipMeta.new("abyssal_hangover1", "Abyssal Hangover.", 1.85_f32),
    "arachnid_expresso1"           => WizardClipMeta.new("arachnid_expresso1", "Arachnid Expresso.", 1.90_f32),
    "basic_salve1"                 => WizardClipMeta.new("basic_salve1", "Ah, yes, Basic Salve.", 2.30_f32),
    "beige_limbo1"                 => WizardClipMeta.new("beige_limbo1", "Beige Limbo.", 1.65_f32),
    "boomshine1"                   => WizardClipMeta.new("boomshine1", "Boomshine.", 1.50_f32),
    "boomshine2"                   => WizardClipMeta.new("boomshine2", "Boomshine. I could certainly kill some spiders with this.", 3.80_f32),
    "boomshine3"                   => WizardClipMeta.new("boomshine3", "Ah, yes, Boomshine. A perfectly reasonable way to clear some cobwebs.", 4.50_f32),
    "bottled_cobweb1"              => WizardClipMeta.new("bottled_cobweb1", "Bottled Cobweb.", 1.75_f32),
    "bottled_tantrum1"             => WizardClipMeta.new("bottled_tantrum1", "Bottled Tantrum.", 1.80_f32),
    "brunch_of_the_damned1"        => WizardClipMeta.new("brunch_of_the_damned1", "Brunch of the Damned.", 2.00_f32),
    "buffalo_brimstone1"           => WizardClipMeta.new("buffalo_brimstone1", "Buffalo Brimstone.", 1.90_f32),
    "caramel_crawlchiato1"         => WizardClipMeta.new("caramel_crawlchiato1", "Caramel Crawlchiato.", 2.05_f32),
    "concentrated_salve1"          => WizardClipMeta.new("concentrated_salve1", "Concentrated Salve.", 1.95_f32),
    "couch_lock_cordial1"          => WizardClipMeta.new("couch_lock_cordial1", "Couch-Lock Cordial.", 1.95_f32),
    "dad_bod_draught1"             => WizardClipMeta.new("dad_bod_draught1", "Dad Bod Draught.", 1.85_f32),
    "demons_spit1"                 => WizardClipMeta.new("demons_spit1", "Demon's Spit.", 1.70_f32),
    "devils_hot_sauce1"            => WizardClipMeta.new("devils_hot_sauce1", "Devil's Hot Sauce.", 1.90_f32),
    "dragon_bile_bourbon1"         => WizardClipMeta.new("dragon_bile_bourbon1", "Dragon Bile Bourbon.", 2.05_f32),
    "dry_eye_of_doom1"             => WizardClipMeta.new("dry_eye_of_doom1", "Dry Eye of Doom.", 1.90_f32),
    "dungeon_grout1"               => WizardClipMeta.new("dungeon_grout1", "Dungeon Grout.", 1.75_f32),
    "eight_legged_lemonade1"       => WizardClipMeta.new("eight_legged_lemonade1", "Eight-Legged Lemonade.", 2.05_f32),
    "essence_of_gaze1"             => WizardClipMeta.new("essence_of_gaze1", "Essence of... gays? Oh, Gaze. Wrong gaze.", 4.40_f32),
    "essence_of_gaze2"             => WizardClipMeta.new("essence_of_gaze2", "Essence of Gaze?", 1.85_f32),
    "essence_of_gaze3"             => WizardClipMeta.new("essence_of_gaze3", "Essence of... Gaze?", 2.15_f32),
    "essence_of_gaze4"             => WizardClipMeta.new("essence_of_gaze4", "Essence of Gaze? Yeah, I'm not gonna touch that one.", 3.70_f32),
    "essence_of_gaze5"             => WizardClipMeta.new("essence_of_gaze5", "Essence of Gaze, huh? I know a couple twinks who would love this.", 4.30_f32),
    "essence_of_gaze6"             => WizardClipMeta.new("essence_of_gaze6", "Happy Pride Month.", 1.80_f32),
    "essence_of_hell1"             => WizardClipMeta.new("essence_of_hell1", "Essence of Hell.", 1.80_f32),
    "essence_of_hell2"             => WizardClipMeta.new("essence_of_hell2", "Essence of Hell. Smells just like Satan's asshole.", 3.90_f32),
    "essence_of_imp1"              => WizardClipMeta.new("essence_of_imp1", "Essence of Imp. More like essence of an imp's ass.", 3.85_f32),
    "essence_of_imp2"              => WizardClipMeta.new("essence_of_imp2", "Essence of Imp. More like ass-ence of imp! I crack myself up.", 5.10_f32),
    "eyeball_boba1"                => WizardClipMeta.new("eyeball_boba1", "Eyeball Boba.", 1.70_f32),
    "flea_collar_elixir1"          => WizardClipMeta.new("flea_collar_elixir1", "Flea Collar Elixir.", 1.95_f32),
    "goblin_hair_gel"              => WizardClipMeta.new("goblin_hair_gel", "Goblin Hair Gel.", 1.85_f32),
    "goblin_mode_elixir1"          => WizardClipMeta.new("goblin_mode_elixir1", "Goblin Mode Elixir.", 1.95_f32),
    "goth_phase_elixir1"           => WizardClipMeta.new("goth_phase_elixir1", "Goth Phase Elixir.", 1.95_f32),
    "greenleaf_paste1"             => WizardClipMeta.new("greenleaf_paste1", "Roll this in your joint and smoke it.", 2.60_f32),
    "greenleaf_paste2"             => WizardClipMeta.new("greenleaf_paste2", "Perfectly ground into a paste.", 2.35_f32),
    "greenleaf_paste3"             => WizardClipMeta.new("greenleaf_paste3", "Just like Willie taught me how to do it. That crazy old country wizard.", 4.60_f32),
    "gremlin_juice1"               => WizardClipMeta.new("gremlin_juice1", "Gremlin Juice.", 1.70_f32),
    "hair_of_the_hellhound1"       => WizardClipMeta.new("hair_of_the_hellhound1", "Hair of the Hellhound.", 2.00_f32),
    "heartburn_hooch1"             => WizardClipMeta.new("heartburn_hooch1", "Heartburn's Hooch.", 1.85_f32),
    "hellfire_gargle1"             => WizardClipMeta.new("hellfire_gargle1", "Hellfire Gargle.", 1.85_f32),
    "honeyfrond_paste1"            => WizardClipMeta.new("honeyfrond_paste1", "Honeyfrond Paste. Extra sticky.", 2.75_f32),
    "hush_syrup1"                  => WizardClipMeta.new("hush_syrup1", "Hush Syrup.", 1.65_f32),
    "immortal_armpit1"             => WizardClipMeta.new("immortal_armpit1", "Immortal Armpit.", 1.85_f32),
    "imposter_syndrome_tonic1"     => WizardClipMeta.new("imposter_syndrome_tonic1", "Imposter Syndrome Tonic.", 2.20_f32),
    "itchy_salve1"                 => WizardClipMeta.new("itchy_salve1", "Oh shit, Itchy Salve. Keep this shit the fuck away from me.", 4.10_f32),
    "itchy_salve2"                 => WizardClipMeta.new("itchy_salve2", "Itchy Salve? I have many fond memories of pranking my professors with this one.", 5.10_f32),
    "itchy_salve3"                 => WizardClipMeta.new("itchy_salve3", "Oh God, I'm so itchy.", 2.45_f32),
    "itchy_salve4"                 => WizardClipMeta.new("itchy_salve4", "I really don't like this one.", 2.30_f32),
    "lawnmower_latte1"             => WizardClipMeta.new("lawnmower_latte1", "Lawnmower Latte.", 1.85_f32),
    "liquid_migrane1"              => WizardClipMeta.new("liquid_migrane1", "Liquid Migraine.", 1.85_f32),
    "liquid_sunshine1"             => WizardClipMeta.new("liquid_sunshine1", "Liquid Sunshine.", 1.85_f32),
    "lukewarm_purgatory1"          => WizardClipMeta.new("lukewarm_purgatory1", "Lukewarm Purgatory.", 2.05_f32),
    "meadows_mead1"                => WizardClipMeta.new("meadows_mead1", "Meadow's Mead.", 1.75_f32),
    "monday_morning_clairvoyance1" => WizardClipMeta.new("monday_morning_clairvoyance1", "Monday Morning Clairvoyance.", 2.35_f32),
    "pants_on_fire1"               => WizardClipMeta.new("pants_on_fire1", "Pants on Fire.", 1.75_f32),
    "pants_on_fire2"               => WizardClipMeta.new("pants_on_fire2", "Pants on Fire. Good thing I don't wear any pants.", 3.65_f32),
    "potion_of_hindsight1"         => WizardClipMeta.new("potion_of_hindsight1", "Potion of Hindsight.", 1.95_f32),
    "potion_of_hot_ass1"           => WizardClipMeta.new("potion_of_hot_ass1", "Potion of Hot Ass.", 1.95_f32),
    "potion_of_hot_ass2"           => WizardClipMeta.new("potion_of_hot_ass2", "Potion of Hot Ass. Why the fuck would I make this?", 3.85_f32),
    "potion_of_overthinking1"      => WizardClipMeta.new("potion_of_overthinking1", "Potion of Overthinking.", 2.15_f32),
    "potion_of_the_fourth_wall1"   => WizardClipMeta.new("potion_of_the_fourth_wall1", "Potion of the Fourth Wall.", 2.10_f32),
    "potion_of_the_fourth_wall2"   => WizardClipMeta.new("potion_of_the_fourth_wall2", "Potion of the Fourth Wall. This shit's about to get real meta.", 4.10_f32),
    "potion_of_the_third_eye1"     => WizardClipMeta.new("potion_of_the_third_eye1", "Potion of the Third Eye.", 2.10_f32),
    "pumpkin_spice_abomination1"   => WizardClipMeta.new("pumpkin_spice_abomination1", "Pumpkin Spice Abomination.", 2.30_f32),
    "punk_rock_pomade1"            => WizardClipMeta.new("punk_rock_pomade1", "Punk Rock Pomade.", 1.85_f32),
    "satans_maple_syrup1"          => WizardClipMeta.new("satans_maple_syrup1", "Satan's Maple Syrup.", 2.05_f32),
    "screaming_salad_dressing1"    => WizardClipMeta.new("screaming_salad_dressing1", "Screaming Salad Dressing.", 2.20_f32),
    "skullcap_paste1"              => WizardClipMeta.new("skullcap_paste1", "Skullcap Paste. So very minty.", 2.85_f32),
    "sleepwalking_draught1"        => WizardClipMeta.new("sleepwalking_draught1", "Sleepwalking Draught.", 1.95_f32),
    "sludge_of_regret"             => WizardClipMeta.new("sludge_of_regret", "Sludge of Regret.", 1.90_f32),
    "staring_contest_champion1"    => WizardClipMeta.new("staring_contest_champion1", "Staring Contest Champion.", 2.20_f32),
    "super_concentrated_salve1"    => WizardClipMeta.new("super_concentrated_salve1", "Super Concentrated Salve.", 2.25_f32),
    "temper_tantrum_xl1"           => WizardClipMeta.new("temper_tantrum_xl1", "Temper Tantrum XL.", 2.00_f32),
    "thermonuclear_colon1"         => WizardClipMeta.new("thermonuclear_colon1", "Thermonuclear Colon.", 2.05_f32),
    "toddlers_temper1"             => WizardClipMeta.new("toddlers_temper1", "Toddler's Temper.", 1.85_f32),
    "troll_sweat1"                 => WizardClipMeta.new("troll_sweat1", "Troll Sweat. Disgusting.", 2.55_f32),
    "troll_sweat2"                 => WizardClipMeta.new("troll_sweat2", "Ugh, Troll Sweat. Why the fuck would I make this?", 3.85_f32),
    "widows_whisper1"              => WizardClipMeta.new("widows_whisper1", "Widow's Whisper.", 1.85_f32),
    "wizard_denture_glue1"         => WizardClipMeta.new("wizard_denture_glue1", "Wizard Denture Glue.", 2.00_f32),
    "wizards_nyquil1"              => WizardClipMeta.new("wizards_nyquil1", "Wizard's NyQuil.", 1.85_f32),
    "wizards_nyquil2"              => WizardClipMeta.new("wizards_nyquil2", "Wizard's NyQuil. Great for sleeping, even better for a quick DXM hit.", 4.75_f32),

    # --- Raw Ingredient Pickup Lines (23 clips) ---
    "demonweed1"        => WizardClipMeta.new("demonweed1", "Ah, Demonweed. A premier ingredient from Hell.", 3.60_f32),
    "demonweed2"        => WizardClipMeta.new("demonweed2", "Smells like sulfur.", 1.85_f32),
    "eye_of_beholding1" => WizardClipMeta.new("eye_of_beholding1", "Ah, an Eye of Beholding. The beholder must not have needed it anymore.", 4.70_f32),
    "eye_of_beholding2" => WizardClipMeta.new("eye_of_beholding2", "Squishy.", 1.25_f32),
    "eye_of_beholding3" => WizardClipMeta.new("eye_of_beholding3", "Squishy, like a grape.", 2.05_f32),
    "eye_of_beholding4" => WizardClipMeta.new("eye_of_beholding4", "The eye of a beholder. What a foul beast this is.", 3.90_f32),
    "eye_of_beholding5" => WizardClipMeta.new("eye_of_beholding5", "I be holdin' the eye of the beholder.", 2.75_f32),
    "greenleaf1"        => WizardClipMeta.new("greenleaf1", "Ah, greenleaf. Haven't touched this shit since wizard college.", 4.10_f32),
    "greenleaf2"        => WizardClipMeta.new("greenleaf2", "I remember when Merlin and I got greened out behind the castle. Good times.", 4.90_f32),
    "greenleaf3"        => WizardClipMeta.new("greenleaf3", "Hmm, I should try making some brownies with these.", 3.30_f32),
    "honeyfrond1"       => WizardClipMeta.new("honeyfrond1", "Honeyfrond. I forgot how sticky this shit really is.", 3.85_f32),
    "honeyfrond2"       => WizardClipMeta.new("honeyfrond2", "Oh God, I got it all over my robe.", 2.75_f32),
    "honeyfrond3"       => WizardClipMeta.new("honeyfrond3", "Delectable honeyfrond, but very sticky nonetheless.", 3.80_f32),
    "imp_tail1"         => WizardClipMeta.new("imp_tail1", "Smells like a hot fart.", 2.05_f32),
    "imp_tail2"         => WizardClipMeta.new("imp_tail2", "The devil's not gonna miss this one.", 2.55_f32),
    "imp_tail3"         => WizardClipMeta.new("imp_tail3", "Imp tail. I better get the gloves.", 2.70_f32),
    "mandrake1"         => WizardClipMeta.new("mandrake1", "Mandrake. Better get this into Potion Orb before it starts wailing like a little bitch.", 5.10_f32),
    "mandrake2"         => WizardClipMeta.new("mandrake2", "A most ugly-looking plant.", 2.35_f32),
    "mandrake3"         => WizardClipMeta.new("mandrake3", "I hate these little fucking ugly bastards.", 2.85_f32),
    "mandrake4"         => WizardClipMeta.new("mandrake4", "The wizard who invented these things should be... humanely put down.", 4.55_f32),
    "skullcap1"         => WizardClipMeta.new("skullcap1", "Skullcap. Most deadly if consumed in large quantity. Psychedelic in the right dose.", 5.60_f32),
    "skullcap2"         => WizardClipMeta.new("skullcap2", "I'm lucky this stuff just grows in the cracks.", 2.95_f32),
    "spider1"           => WizardClipMeta.new("spider1", "Oh look, a spider.", 1.85_f32),

    # --- Explosion & Spider-Killing Exclamations (7 clips) ---
    "explosion1"      => WizardClipMeta.new("explosion1", "Probably should be just a little more careful.", 2.85_f32),
    "explosion2"      => WizardClipMeta.new("explosion2", "Oh, Lord!", 1.35_f32),
    "explosion3"      => WizardClipMeta.new("explosion3", "Oh, God!", 1.35_f32),
    "explosion4"      => WizardClipMeta.new("explosion4", "Most explosive.", 1.75_f32),
    "killing_spider1" => WizardClipMeta.new("killing_spider1", "I cast fuck you, spider!", 2.25_f32),
    "killing_spider2" => WizardClipMeta.new("killing_spider2", "You pay no rent here, fiend!", 2.45_f32),
    "killing_spider3" => WizardClipMeta.new("killing_spider3", "This will make a fine ingredient.", 2.55_f32),

    # --- Stink Cloud Walk-By Reactions (7 clips) ---
    "stink1" => WizardClipMeta.new("stink1", "Oh god, that reeks!", 2.10_f32),
    "stink2" => WizardClipMeta.new("stink2", "Oh god, what the fuck is that?!", 2.50_f32),
    "stink3" => WizardClipMeta.new("stink3", "Potion Orb, you know you're lactose intolerant, right?", 3.45_f32),
    "stink4" => WizardClipMeta.new("stink4", "Oh god, who cut the cheese?", 2.35_f32),
    "stink5" => WizardClipMeta.new("stink5", "That stinks!", 1.55_f32),
    "stink6" => WizardClipMeta.new("stink6", "Fucking Christ, smells like a chamber pot!", 3.15_f32),
    "stink7" => WizardClipMeta.new("stink7", "By the gods, that stinks!", 2.25_f32),

    # --- Potion of the Third Eye Epiphanies (6 clips) ---
    "third_eye1" => WizardClipMeta.new("third_eye1", "Maybe I am a dumbass.", 2.15_f32),
    "third_eye2" => WizardClipMeta.new("third_eye2", "Maybe I am a shitty wizard.", 2.35_f32),
    "third_eye3" => WizardClipMeta.new("third_eye3", "Maybe all of this is for naught.", 2.65_f32),
    "third_eye4" => WizardClipMeta.new("third_eye4", "I think my heart medication expired a long time ago.", 3.65_f32),
    "third_eye5" => WizardClipMeta.new("third_eye5", "Potion Orb has been taking a small amount of poop and putting it in my morning coffee.", 5.10_f32),
    "third_eye6" => WizardClipMeta.new("third_eye6", "I see my ex-wife, and she has valid reasons to have left me. Oh god.", 5.40_f32),

    # --- Potion of the Fourth Wall Meta Cloud Lines (5 clips — note `fouth_wall_break5`!) ---
    "fourth_wall_break1" => WizardClipMeta.new("fourth_wall_break1", "Hey player, you should play Solo Oasis: Unlimited Places. Why would I say that?", 5.10_f32),
    "fourth_wall_break2" => WizardClipMeta.new("fourth_wall_break2", "Hey player, you should play the game Disinherited by Lighthoof Dryden. It's pretty sick.", 5.20_f32),
    "fourth_wall_break3" => WizardClipMeta.new("fourth_wall_break3", "I have a feeling that you should play the game Bring Me Hope. Demo out now on Steam.", 5.10_f32),
    "fourth_wall_break4" => WizardClipMeta.new("fourth_wall_break4", "I have a strong desire to make jokes about Jeffrey Epstein, and I have no idea who that is.", 5.60_f32),
    "fouth_wall_break5"  => WizardClipMeta.new("fouth_wall_break5", "I am, uh, receiving a transmission from beyond to tell you to play Solo Oasis: Unlimited Places. It's on Steam!", 6.40_f32),

    # --- Shady Seller Door-Knock Remarks (5 clips) ---
    "seller_knocks1" => WizardClipMeta.new("seller_knocks1", "Ah, that must be my most trusted merchant.", 3.05_f32),
    "seller_knocks2" => WizardClipMeta.new("seller_knocks2", "Ah, my favorite potion seller.", 2.65_f32),
    "seller_knocks3" => WizardClipMeta.new("seller_knocks3", "Ah, who could that be?", 2.05_f32),
    "seller_knocks4" => WizardClipMeta.new("seller_knocks4", "Sounds like the potion seller is here once again.", 3.25_f32),
    "seller_knocks5" => WizardClipMeta.new("seller_knocks5", "I should answer the door. That sounds like the potion seller.", 3.85_f32),
  }

  WIZARD_GAMEPLAY_CLIPS = WIZARD_BREW_CLIPS

  WIZARD_FAILURE_STEMS = {
    "failure1",
    "failure2",
    "failure3",
    "failure4",
    "failure5",
    "failure6",
    "foul_brew1",
    "foul_brew2",
    "foul_brew3",
    "foul_brew4",
    "foul_brew5",
    "foul_brew6",
    "foul_brew7",
    "foul_brew8",
    "foul_brew9",
  }

  WIZARD_SUCCESS_STEMS = {
    "success1",
    "success2",
    "success3",
    "success4",
    "success5",
    "success6",
    "success7",
    "wow",
  }

  WIZARD_EXPLOSION_STEMS = {
    "wow",
    "explosion1",
    "explosion2",
    "explosion3",
    "explosion4",
  }

  WIZARD_KILLING_SPIDER_STEMS = {
    "killing_spider1",
    "killing_spider2",
    "killing_spider3",
  }

  WIZARD_STINK_STEMS = {
    "stink1",
    "stink2",
    "stink3",
    "stink4",
    "stink5",
    "stink6",
    "stink7",
  }

  WIZARD_THIRD_EYE_STEMS = {
    "third_eye1",
    "third_eye2",
    "third_eye3",
    "third_eye4",
    "third_eye5",
    "third_eye6",
  }

  WIZARD_FOURTH_WALL_STEMS = {
    "fourth_wall_break1",
    "fourth_wall_break2",
    "fourth_wall_break3",
    "fourth_wall_break4",
    "fouth_wall_break5",
  }

  WIZARD_ITCHY_EXPOSURE_STEMS = {
    "itchy_salve3",
    "itchy_salve4",
  }

  WIZARD_SELLER_KNOCKS_STEMS = {
    "seller_knocks1",
    "seller_knocks2",
    "seller_knocks3",
    "seller_knocks4",
    "seller_knocks5",
  }

  WIZARD_INGREDIENT_PICKUP_STEMS = {
    "greenleaf"        => ["greenleaf1", "greenleaf2", "greenleaf3"],
    "demonweed"        => ["demonweed1", "demonweed2"],
    "skullcap"         => ["skullcap1", "skullcap2"],
    "honeyfrond"       => ["honeyfrond1", "honeyfrond2", "honeyfrond3"],
    "imps_tail"        => ["imp_tail1", "imp_tail2", "imp_tail3"],
    "eye_of_beholding" => ["eye_of_beholding1", "eye_of_beholding2", "eye_of_beholding3", "eye_of_beholding4", "eye_of_beholding5"],
    "mandrake"         => ["mandrake1", "mandrake2", "mandrake3", "mandrake4"],
    "spider"           => ["spider1"],
  }

  # Maps every canonical `IngredientSpec#id` for potions and pastes to its dedicated Wizard brew clips
  WIZARD_SUBSTANCE_BREW_STEMS = {
    "abyssal_hangover"            => ["abyssal_hangover1"],
    "arachnid_espresso"           => ["arachnid_expresso1"],
    "basic_salve"                 => ["basic_salve1"],
    "beige_limbo"                 => ["beige_limbo1"],
    "bombshine"                   => ["boomshine1", "boomshine2", "boomshine3"],
    "bottled_cobweb"              => ["bottled_cobweb1"],
    "bottled_tantrum"             => ["bottled_tantrum1"],
    "brunch_of_the_damned"        => ["brunch_of_the_damned1"],
    "buffalo_brimstone"           => ["buffalo_brimstone1"],
    "caramel_crawlchiato"         => ["caramel_crawlchiato1"],
    "concentrated_salve"          => ["concentrated_salve1"],
    "couch_lock_cordial"          => ["couch_lock_cordial1"],
    "dad_bod_draught"             => ["dad_bod_draught1"],
    "demon_spit"                  => ["demons_spit1"],
    "devils_hot_sauce"            => ["devils_hot_sauce1"],
    "dragon_bile_bourbon"         => ["dragon_bile_bourbon1"],
    "dry_eye_of_doom"             => ["dry_eye_of_doom1"],
    "dungeon_grout"               => ["dungeon_grout1"],
    "eight_legged_lemonade"       => ["eight_legged_lemonade1"],
    "essence_of_gaze"             => ["essence_of_gaze1", "essence_of_gaze2", "essence_of_gaze3", "essence_of_gaze4", "essence_of_gaze5", "essence_of_gaze6"],
    "essence_of_hell"             => ["essence_of_hell1", "essence_of_hell2"],
    "essence_of_imp"              => ["essence_of_imp1", "essence_of_imp2"],
    "eyeball_boba"                => ["eyeball_boba1"],
    "flea_collar_elixir"          => ["flea_collar_elixir1"],
    "goblin_hair_gel"             => ["goblin_hair_gel"],
    "goblin_mode_elixir"          => ["goblin_mode_elixir1"],
    "goth_phase_elixir"           => ["goth_phase_elixir1"],
    "greenleaf_paste"             => ["greenleaf_paste1", "greenleaf_paste2", "greenleaf_paste3"],
    "gremlin_juice"               => ["gremlin_juice1"],
    "hair_of_the_hellhound"       => ["hair_of_the_hellhound1"],
    "heartburn_hooch"             => ["heartburn_hooch1"],
    "hellfire_gargle"             => ["hellfire_gargle1"],
    "honeyfrond_paste"            => ["honeyfrond_paste1"],
    "hush_syrup"                  => ["hush_syrup1"],
    "immortal_armpit"             => ["immortal_armpit1"],
    "imposter_syndrome_tonic"     => ["imposter_syndrome_tonic1"],
    "itchy_salve"                 => ["itchy_salve1", "itchy_salve2"],
    "lawnmower_latte"             => ["lawnmower_latte1"],
    "liquid_migraine"             => ["liquid_migrane1"],
    "liquid_sunshine"             => ["liquid_sunshine1"],
    "lukewarm_purgatory"          => ["lukewarm_purgatory1"],
    "meadow_mead"                 => ["meadows_mead1"],
    "monday_morning_clairvoyance" => ["monday_morning_clairvoyance1"],
    "pants_on_fire"               => ["pants_on_fire1", "pants_on_fire2"],
    "potion_of_hindsight"         => ["potion_of_hindsight1"],
    "potion_of_hot_ass"           => ["potion_of_hot_ass1", "potion_of_hot_ass2"],
    "potion_of_overthinking"      => ["potion_of_overthinking1"],
    "potion_of_fourth_wall"       => ["potion_of_the_fourth_wall1", "potion_of_the_fourth_wall2"],
    "potion_of_the_third_eye"     => ["potion_of_the_third_eye1"],
    "pumpkin_spice_abomination"   => ["pumpkin_spice_abomination1"],
    "punk_rock_pomade"            => ["punk_rock_pomade1"],
    "satans_maple_syrup"          => ["satans_maple_syrup1"],
    "screaming_salad_dressing"    => ["screaming_salad_dressing1"],
    "skullcap_paste"              => ["skullcap_paste1"],
    "sleepwalking_draught"        => ["sleepwalking_draught1"],
    "sludge_of_regret"            => ["sludge_of_regret"],
    "staring_contest_champion"    => ["staring_contest_champion1"],
    "super_concetrated_salve"     => ["super_concentrated_salve1"],
    "temper_tantrum_xl"           => ["temper_tantrum_xl1"],
    "thermonuclear_colon"         => ["thermonuclear_colon1"],
    "toddlers_temper"             => ["toddlers_temper1"],
    "troll_sweat"                 => ["troll_sweat1", "troll_sweat2"],
    "widows_whisper"              => ["widows_whisper1"],
    "wizard_denture_glue"         => ["wizard_denture_glue1"],
    "wizards_nyquil"              => ["wizards_nyquil1", "wizards_nyquil2"],
  }

  WIZARD_SUBSTANCE_ALIASES = {
    "boomshine"                  => "bombshine",
    "super_concentrated_salve"   => "super_concetrated_salve",
    "potion_of_the_fourth_wall"  => "potion_of_fourth_wall",
    "meadows_mead"               => "meadow_mead",
    "demons_spit"                => "demon_spit",
    "arachnid_expresso"          => "arachnid_espresso",
    "liquid_migrane"             => "liquid_migraine",
    "imp_tail"                   => "imps_tail",
  }

  def self.canonical_wizard_item_id(raw_id : String) : String
    norm = Alchemy.normalize_ingredient_id(raw_id)
    WIZARD_SUBSTANCE_ALIASES[norm]? || norm
  end

  WIZARD_FAILURE_LINE_IDS = {
    "wizard_failure1",
    "wizard_failure2",
    "wizard_failure3",
    "wizard_failure4",
    "wizard_failure5",
    "wizard_failure6",
    "wizard_foul_brew1",
    "wizard_foul_brew2",
    "wizard_foul_brew3",
    "wizard_foul_brew4",
    "wizard_foul_brew5",
    "wizard_foul_brew6",
    "wizard_foul_brew7",
    "wizard_foul_brew8",
    "wizard_foul_brew9",
  }

  WIZARD_SUCCESS_LINE_IDS = {
    "wizard_success1",
    "wizard_success2",
    "wizard_success3",
    "wizard_success4",
    "wizard_success5",
    "wizard_success6",
    "wizard_success7",
    "wizard_wow",
  }

  WIZARD_EXPLOSION_LINE_IDS = {
    "wizard_wow",
    "wizard_explosion1",
    "wizard_explosion2",
    "wizard_explosion3",
    "wizard_explosion4",
  }

  WIZARD_KILLING_SPIDER_LINE_IDS = {
    "wizard_killing_spider1",
    "wizard_killing_spider2",
    "wizard_killing_spider3",
  }

  WIZARD_STINK_LINE_IDS = {
    "wizard_stink1",
    "wizard_stink2",
    "wizard_stink3",
    "wizard_stink4",
    "wizard_stink5",
    "wizard_stink6",
    "wizard_stink7",
  }

  WIZARD_THIRD_EYE_LINE_IDS = {
    "wizard_third_eye1",
    "wizard_third_eye2",
    "wizard_third_eye3",
    "wizard_third_eye4",
    "wizard_third_eye5",
    "wizard_third_eye6",
  }

  WIZARD_FOURTH_WALL_LINE_IDS = {
    "wizard_fourth_wall_break1",
    "wizard_fourth_wall_break2",
    "wizard_fourth_wall_break3",
    "wizard_fourth_wall_break4",
    "wizard_fouth_wall_break5",
  }

  WIZARD_ITCHY_EXPOSURE_LINE_IDS = {
    "wizard_itchy_salve3",
    "wizard_itchy_salve4",
  }

  WIZARD_SELLER_KNOCKS_LINE_IDS = {
    "wizard_seller_knocks1",
    "wizard_seller_knocks2",
    "wizard_seller_knocks3",
    "wizard_seller_knocks4",
    "wizard_seller_knocks5",
  }

  @@wizard_line_cache = Hash(String, DialogLine).new
  @@wizard_cache_hooked : Bool = false

  protected def self.ensure_wizard_cache_hook! : Void
    return if @@wizard_cache_hooked
    @@wizard_cache_hooked = true
    Godot::Bridge.register_shutdown_callback do
      @@wizard_line_cache.clear
    end
  end

  def self.load_or_build_wizard_brew_line(file_stem : String) : DialogLine?
    raw_clean = file_stem.strip.downcase
    clean = WIZARD_BREW_CLIPS.has_key?(raw_clean) ? raw_clean : raw_clean.lchop("wizard_")
    meta = WIZARD_BREW_CLIPS[clean]?
    return nil unless meta

    if Godot::Bridge.init_done?
      ensure_wizard_cache_hook!
      if (cached = @@wizard_line_cache[clean]?) && !cached.pointer.null? && cached.alive?
        return cached
      end

      if Godot::ResourceLoader.exists(meta.resource_path)
        loaded = Godot::ResourceLoader.load(meta.resource_path)
        if !loaded.pointer.null?
          if dl = Godot::Bridge.find_alive_instance(loaded.pointer).as?(DialogLine)
            dl.line_id = meta.line_id if dl.line_id.strip.empty?
            dl.audio_path = meta.audio_path if dl.audio_path.strip.empty?
            dl.caption = meta.caption if dl.caption.strip.empty?
            dl.speaker = Character::Wizard
            dl.non_interruptible = true if default_non_interruptible_id?(meta.line_id)
            @@wizard_line_cache[clean] = dl
            return dl
          end
        end
      end
    end

    built = DialogLine.build(
      line_id: meta.line_id,
      caption: meta.caption,
      audio_path: meta.audio_path,
      speaker: Character::Wizard,
      fallback_duration: meta.approx_duration
    )
    if Godot::Bridge.init_done? && !built.pointer.null?
      @@wizard_line_cache[clean] = built
    end
    built
  end
end

# Inspector-editable mapping from an `item_id` (potion, paste, or raw ingredient)
# to one or more Wizard `DialogLine` variations.
@[Tool]
resource WizardItemDialogEntry < Resource do
  @[Export]
  property item_id : String = ""

  @[Export]
  property lines : ::Array(DialogLine) = [] of DialogLine

  def populate!(raw_id : String, line_list : ::Array(DialogLine)) : self
    @item_id = Dialog.canonical_wizard_item_id(raw_id)
    @lines = line_list
    self
  end

  def self.build(item_id : String, lines : ::Array(DialogLine)) : WizardItemDialogEntry
    inst = Godot::Bridge.init_done? ? WizardItemDialogEntry.create : WizardItemDialogEntry.new
    inst.populate!(item_id, lines)
  end

  def normalized_item_id : String
    Dialog.canonical_wizard_item_id(@item_id)
  end
end

# Master Wizard voice bank (`res://resources/dialog/wizard_voices.tres`).
@[Tool]
resource WizardVoiceBank < Resource do
  @[Export]
  property success_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property failure_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property wow_line : DialogLine? = nil

  @[Export]
  property explosion_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property killing_spider_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property stink_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property third_eye_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property fourth_wall_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property itchy_exposure_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property seller_knocks_lines : ::Array(DialogLine) = [] of DialogLine

  @[Export]
  property substance_brew_entries : ::Array(WizardItemDialogEntry) = [] of WizardItemDialogEntry

  @[Export]
  property ingredient_pickup_entries : ::Array(WizardItemDialogEntry) = [] of WizardItemDialogEntry

  @bags : Hash(String, ::Array(Int32)) = Hash(String, ::Array(Int32)).new
  @last_indices : Hash(String, Int32) = Hash(String, Int32).new
  @brew_counts : Hash(String, Int32) = Hash(String, Int32).new

  def reset_bags! : Void
    @bags.clear
    @last_indices.clear
    @brew_counts.clear
  end

  private def load_stem_list(stems : Indexable(String)) : ::Array(DialogLine)
    arr = [] of DialogLine
    stems.each do |stem|
      if line = Dialog.load_or_build_wizard_brew_line(stem)
        arr << line
      end
    end
    arr
  end

  def populate_defaults! : self
    @success_lines = load_stem_list(Dialog::WIZARD_SUCCESS_STEMS)
    @failure_lines = load_stem_list(Dialog::WIZARD_FAILURE_STEMS)
    @wow_line = Dialog.load_or_build_wizard_brew_line("wow")
    @explosion_lines = load_stem_list(Dialog::WIZARD_EXPLOSION_STEMS)
    @killing_spider_lines = load_stem_list(Dialog::WIZARD_KILLING_SPIDER_STEMS)
    @stink_lines = load_stem_list(Dialog::WIZARD_STINK_STEMS)
    @third_eye_lines = load_stem_list(Dialog::WIZARD_THIRD_EYE_STEMS)
    @fourth_wall_lines = load_stem_list(Dialog::WIZARD_FOURTH_WALL_STEMS)
    @itchy_exposure_lines = load_stem_list(Dialog::WIZARD_ITCHY_EXPOSURE_STEMS)
    @seller_knocks_lines = load_stem_list(Dialog::WIZARD_SELLER_KNOCKS_STEMS)

    @substance_brew_entries.clear
    Dialog::WIZARD_SUBSTANCE_BREW_STEMS.each do |sub_id, stems|
      lines = load_stem_list(stems)
      @substance_brew_entries << WizardItemDialogEntry.build(sub_id, lines) unless lines.empty?
    end

    @ingredient_pickup_entries.clear
    Dialog::WIZARD_INGREDIENT_PICKUP_STEMS.each do |ing_id, stems|
      lines = load_stem_list(stems)
      @ingredient_pickup_entries << WizardItemDialogEntry.build(ing_id, lines) unless lines.empty?
    end

    reset_bags!
    self
  end

  def ensure_defaults_if_empty! : self
    if @success_lines.empty? && @failure_lines.empty?
      return populate_defaults!
    end
    @wow_line ||= Dialog.load_or_build_wizard_brew_line("wow")
    if @failure_lines.size < Dialog::WIZARD_FAILURE_STEMS.size
      @failure_lines = load_stem_list(Dialog::WIZARD_FAILURE_STEMS)
    end
    @explosion_lines = load_stem_list(Dialog::WIZARD_EXPLOSION_STEMS) if @explosion_lines.empty?
    @killing_spider_lines = load_stem_list(Dialog::WIZARD_KILLING_SPIDER_STEMS) if @killing_spider_lines.empty?
    @stink_lines = load_stem_list(Dialog::WIZARD_STINK_STEMS) if @stink_lines.empty?
    @third_eye_lines = load_stem_list(Dialog::WIZARD_THIRD_EYE_STEMS) if @third_eye_lines.empty?
    @fourth_wall_lines = load_stem_list(Dialog::WIZARD_FOURTH_WALL_STEMS) if @fourth_wall_lines.empty?
    @itchy_exposure_lines = load_stem_list(Dialog::WIZARD_ITCHY_EXPOSURE_STEMS) if @itchy_exposure_lines.empty?
    @seller_knocks_lines = load_stem_list(Dialog::WIZARD_SELLER_KNOCKS_STEMS) if @seller_knocks_lines.empty?
    if @substance_brew_entries.empty?
      Dialog::WIZARD_SUBSTANCE_BREW_STEMS.each do |sub_id, stems|
        lines = load_stem_list(stems)
        @substance_brew_entries << WizardItemDialogEntry.build(sub_id, lines) unless lines.empty?
      end
    end
    if @ingredient_pickup_entries.empty?
      Dialog::WIZARD_INGREDIENT_PICKUP_STEMS.each do |ing_id, stems|
        lines = load_stem_list(stems)
        @ingredient_pickup_entries << WizardItemDialogEntry.build(ing_id, lines) unless lines.empty?
      end
    end
    self
  end

  private def pick_from_bag(key : String, pool : ::Array(DialogLine), rng : Random? = nil) : DialogLine?
    n = pool.size
    return nil if n == 0
    return pool[0] if n == 1

    bag = @bags[key]? || ([] of Int32)
    bag.reject! { |i| i < 0 || i >= n }
    last_idx = @last_indices[key]? || -1

    if bag.empty?
      bag = (0...n).to_a
      if r = rng
        bag.shuffle!(r)
      else
        bag.shuffle!
      end
      if bag.last == last_idx && bag.size > 1
        bag[0], bag[bag.size - 1] = bag[bag.size - 1], bag[0]
      end
    end

    idx = bag.pop
    @bags[key] = bag
    @last_indices[key] = idx
    pool[idx]
  end

  def substance_brew_lines_for(substance_id : String) : ::Array(DialogLine)
    ensure_defaults_if_empty!
    cid = Dialog.canonical_wizard_item_id(substance_id)
    @substance_brew_entries.each do |entry|
      return entry.lines if entry.normalized_item_id == cid && !entry.lines.empty?
    end
    [] of DialogLine
  end

  def ingredient_pickup_lines_for(ingredient_id : String) : ::Array(DialogLine)
    ensure_defaults_if_empty!
    cid = Dialog.canonical_wizard_item_id(ingredient_id)
    @ingredient_pickup_entries.each do |entry|
      return entry.lines if entry.normalized_item_id == cid && !entry.lines.empty?
    end
    [] of DialogLine
  end

  def next_success_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("success", @success_lines, rng)
  end

  def next_failure_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("failure", @failure_lines, rng)
  end

  def next_explosion_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("explosion", @explosion_lines, rng)
  end

  def next_killing_spider_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("killing_spider", @killing_spider_lines, rng)
  end

  def next_stink_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("stink", @stink_lines, rng)
  end

  def next_third_eye_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("third_eye", @third_eye_lines, rng)
  end

  def next_fourth_wall_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("fourth_wall", @fourth_wall_lines, rng)
  end

  def next_itchy_exposure_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("itchy_exposure", @itchy_exposure_lines, rng)
  end

  def next_seller_knocks_line(rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    pick_from_bag("seller_knocks", @seller_knocks_lines, rng)
  end

  def next_ingredient_pickup_line(ingredient_id : String, rng : Random? = nil) : DialogLine?
    cid = Dialog.canonical_wizard_item_id(ingredient_id)
    pool = ingredient_pickup_lines_for(cid)
    return nil if pool.empty?
    pick_from_bag("pickup:#{cid}", pool, rng)
  end

  # Selects the appropriate Wizard brew line for `substance_id`:
  # - Pastes (`is_potion == false`): plays the paste's dedicated line(s) (`greenleaf_paste1..3`, `honeyfrond_paste1`, `skullcap_paste1`).
  # - Potions (`is_potion == true`): plays every unheard specific clip for `substance_id` first
  #   (so first-time discoveries and multi-joke potions like `essence_of_gaze1..6` or `boomshine1..3`
  #   always play their unique lines!), then alternates between generic `success1..7` boasts and the
  #   potion's specific line(s) on repeat brews.
  def next_substance_brew_line(substance_id : String, is_potion : Bool, rng : Random? = nil) : DialogLine?
    ensure_defaults_if_empty!
    cid = Dialog.canonical_wizard_item_id(substance_id)
    specific = substance_brew_lines_for(cid)
    if !is_potion
      return specific.empty? ? nil : pick_from_bag("brew:#{cid}", specific, rng)
    end
    return next_success_line(rng) if specific.empty?

    seen_count = @brew_counts[cid]? || 0
    @brew_counts[cid] = seen_count + 1
    if seen_count < specific.size
      pick_from_bag("brew:#{cid}", specific, rng)
    elsif (seen_count - specific.size).even?
      next_success_line(rng)
    else
      pick_from_bag("brew:#{cid}", specific, rng)
    end
  end

  @@cached_master : WizardVoiceBank? = nil
  @@master_hooked : Bool = false

  def self.clear_cache! : Void
    @@cached_master = nil
  end

  def self.load_master(reload : Bool = false) : WizardVoiceBank
    if Godot::Bridge.init_done?
      unless @@master_hooked
        @@master_hooked = true
        Godot::Bridge.register_shutdown_callback { @@cached_master = nil }
      end

      if !reload && (cached = @@cached_master) && !cached.pointer.null? && cached.alive?
        return cached
      end

      if Godot::ResourceLoader.exists(Dialog::WIZARD_VOICE_BANK_PATH)
        cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
        res = Godot::ResourceLoader.load(Dialog::WIZARD_VOICE_BANK_PATH, "", cache_mode)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(WizardVoiceBank)
            typed.ensure_defaults_if_empty!
            @@cached_master = typed
            return typed
          end
        end
      end

      inst = WizardVoiceBank.create
      inst.populate_defaults!
      @@cached_master = inst
      inst
    else
      if !reload && (cached = @@cached_master)
        return cached
      end
      inst = WizardVoiceBank.new
      inst.populate_defaults!
      @@cached_master = inst
      inst
    end
  end
end

module Dialog
  def self.save_wizard_brew_resources!(overwrite : Bool = true) : Bool
    return false unless Godot::Bridge.init_done?

    abs_dir = Godot::ProjectSettings.globalize_path(WIZARD_DIALOG_DIR)
    Godot::DirAccess.make_dir_recursive_absolute(abs_dir)

    WIZARD_BREW_CLIPS.each_value do |meta|
      if overwrite || !Godot::ResourceLoader.exists(meta.resource_path)
        line = DialogLine.build(
          line_id: meta.line_id,
          caption: meta.caption,
          audio_path: meta.audio_path,
          speaker: Character::Wizard,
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

    @@wizard_line_cache.clear
    if overwrite || !Godot::ResourceLoader.exists(WIZARD_VOICE_BANK_PATH)
      bank = WizardVoiceBank.create
      bank.populate_defaults!
      err_bank = Godot::ResourceSaver.save(bank, WIZARD_VOICE_BANK_PATH, Godot::ResourceSaver::SaverFlags::FlagNone)
      if err_bank != Godot::Error::Ok
        Godot.printerr("[Dialog] Failed saving #{WIZARD_VOICE_BANK_PATH}: #{err_bank}")
        return false
      end
      WizardVoiceBank.clear_cache!
    end

    true
  end

  # Coordinates failed-brew voice reactions across the Potion Orb (`FAILED_BREW_LINE_IDS`)
  # and the Wizard (`failure1..6` + `foul_brew1..9`), alternating turns so the Orb scolds
  # on even failures and the Wizard laments/gags on odd failures.
  def self.trigger_brew_failed_reaction!(
    mixed_item_count : Int32 = 2,
    source_3d : Godot::Node3D? = nil,
    handler : DialogHandler? = DialogHandler.instance,
  ) : DialogLine?
    return nil unless h = handler
    return nil if h.in_conversation?

    turn = h.consume_failed_brew_turn!
    if turn.even?
      PotionOrbVoices.trigger_failed_brew!(mixed_item_count, source_3d: source_3d, handler: h)
    else
      WizardVoices.trigger_potion_failed!(handler: h) ||
        PotionOrbVoices.trigger_failed_brew!(mixed_item_count, source_3d: source_3d, handler: h)
    end
  end

  module WizardVoices
    STINK_REACTION_COOLDOWN_SEC       = 4.25_f32
    FOURTH_WALL_REACTION_COOLDOWN_SEC = 4.50_f32
    ITCHY_REACTION_COOLDOWN_SEC       = 4.25_f32

    @@last_stink_clock : Float32 = -10_000.0_f32
    @@last_fourth_wall_clock : Float32 = -10_000.0_f32
    @@last_itchy_clock : Float32 = -10_000.0_f32

    def self.reset_cooldowns! : Void
      @@last_stink_clock = -10_000.0_f32
      @@last_fourth_wall_clock = -10_000.0_f32
      @@last_itchy_clock = -10_000.0_f32
    end

    def self.trigger_substance_brewed!(
      substance_id : String,
      is_potion : Bool = true,
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation?
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_substance_brew_line(substance_id, is_potion, rng)
      h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false, allow_preempt_lower_orb: true) ? line : nil
    end

    def self.trigger_potion_succeeded!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation?
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_success_line(rng)
      h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false, allow_preempt_lower_orb: true) ? line : nil
    end

    def self.trigger_potion_failed!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation?
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_failure_line(rng)
      h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false, allow_preempt_lower_orb: true) ? line : nil
    end

    def self.trigger_wow!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || WizardVoiceBank.load_master
      vb.ensure_defaults_if_empty!
      return nil unless line = vb.wow_line
      h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false, allow_preempt_lower_orb: true) ? line : nil
    end

    def self.trigger_explosion!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_explosion_line(rng)
      h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false, allow_preempt_lower_orb: true) ? line : nil
    end

    def self.trigger_killing_spider!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
    ) : DialogLine?
      return nil unless h = handler
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_killing_spider_line(rng)
      h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false, allow_preempt_lower_orb: true) ? line : nil
    end

    def self.trigger_ingredient_pickup!(
      ingredient_id : String,
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation? || h.speaking?
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_ingredient_pickup_line(ingredient_id, rng)
      h.play_line(line, Priority::AmbientBark, source_3d: nil, is_impact_bark: false, track_auto_repeat: true) ? line : nil
    end

    def self.trigger_stink_reaction!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
      ignore_cooldown : Bool = false,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation?
      if !ignore_cooldown && h.dialog_clock >= @@last_stink_clock && (h.dialog_clock - @@last_stink_clock) < STINK_REACTION_COOLDOWN_SEC
        return nil
      end
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_stink_line(rng)
      if h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false)
        @@last_stink_clock = h.dialog_clock
        line
      else
        nil
      end
    end

    def self.trigger_third_eye!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation?
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_third_eye_line(rng)
      h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false) ? line : nil
    end

    def self.trigger_fourth_wall_break!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
      ignore_cooldown : Bool = false,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation?
      if !ignore_cooldown && h.dialog_clock >= @@last_fourth_wall_clock && (h.dialog_clock - @@last_fourth_wall_clock) < FOURTH_WALL_REACTION_COOLDOWN_SEC
        return nil
      end
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_fourth_wall_line(rng)
      if h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false)
        @@last_fourth_wall_clock = h.dialog_clock
        line
      else
        nil
      end
    end

    def self.trigger_itchy_reaction!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
      ignore_cooldown : Bool = false,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation?
      if !ignore_cooldown && h.dialog_clock >= @@last_itchy_clock && (h.dialog_clock - @@last_itchy_clock) < ITCHY_REACTION_COOLDOWN_SEC
        return nil
      end
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_itchy_exposure_line(rng)
      if h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false)
        @@last_itchy_clock = h.dialog_clock
        line
      else
        nil
      end
    end

    def self.trigger_seller_knocks!(
      handler : DialogHandler? = DialogHandler.instance,
      bank : WizardVoiceBank? = nil,
      rng : Random? = nil,
    ) : DialogLine?
      return nil unless h = handler
      return nil if h.in_conversation?
      vb = bank || WizardVoiceBank.load_master
      return nil unless line = vb.next_seller_knocks_line(rng)
      h.play_line(line, Priority::OutcomeReaction, source_3d: nil, is_impact_bark: false, track_auto_repeat: false) ? line : nil
    end
  end
end
