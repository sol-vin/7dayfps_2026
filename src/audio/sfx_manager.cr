# ==============================================================================
# SfxManager — Pooled 2D & 3D Sound Effects Router (`res://sounds/sfx`)
# ==============================================================================
# Discovers, caches, and plays randomized non-repeating sound effects across all
# physical 3D world item collisions/shatters (`AudioStreamPlayer3D`) and 2D HUD
# interactions (`AudioStreamPlayer`), routed through `GameSettings::SFX_BUS`.

module Audio
  DEFAULT_SFX_DIR = "res://sounds/sfx"
  SFX_EXTENSIONS  = {".wav", ".ogg", ".mp3"}

  # Solid thick-glass impacts vs shard-scattering glass smashes within `hammer hits glass 1..7.wav`
  ORB_SOLID_HAMMER_INDICES     = {1, 6, 7}
  GLASS_SHATTER_HAMMER_INDICES = {2, 3, 4, 5}

  enum SfxBank : Int64
    BookFlop        =  0 # `book flopping around 1..11.wav`
    BookHandled     =  1 # `book handled 1..14.wav`
    BookPickup      =  2 # `book pick up 1..5.wav`
    BookThrow       =  3 # `book throw 1..13.wav`
    BottleDrop      =  4 # `bottle drop 1..6.wav`
    LiquidShaken    =  5 # `bottle with liquid shaken 1..11.wav`
    GlassClink      =  6 # `glass clink 1..10.wav`
    GlassDing       =  7 # `glass ding 1..5.wav`
    HammerHitsGlass =  8 # `hammer hits glass 1..7.wav` (full bank)
    OrbHardImpact   =  9 # `hammer hits glass 1, 6, 7` (solid unbroken thick-glass slam)
    GlassShatter    = 10 # `hammer hits glass 2, 3, 4, 5` (cracking/shattering glass shards)
    Crying          = 11 # `crying1..4.ogg` (Toddler's Temper, Bottled Tantrum, etc.)
    Fart            = 12 # `fart1..2.ogg`, `fart3.wav` (Thermonuclear Colon, Potion of Hot Ass, etc.)
    FireBurn        = 13 # `burn.mp3` (Soulantern burning fire loop/decay)
    Shush           = 14 # `shush1..2.wav` (Hush Syrup "sssshhhhh")

    def filename_prefix : String
      case self
      when BookFlop        then "book flopping around "
      when BookHandled     then "book handled "
      when BookPickup      then "book pick up "
      when BookThrow       then "book throw "
      when BottleDrop      then "bottle drop "
      when LiquidShaken    then "bottle with liquid shaken "
      when GlassClink      then "glass clink "
      when GlassDing       then "glass ding "
      when HammerHitsGlass then "hammer hits glass "
      when OrbHardImpact   then "hammer hits glass "
      when GlassShatter    then "hammer hits glass "
      when Crying          then "crying"
      when Fart            then "fart"
      when FireBurn        then "burn"
      when Shush           then "shush"
      else                      ""
      end
    end
  end

  struct SfxEventRecord
    getter bank : SfxBank
    getter path : String
    getter volume_db : Float32
    getter pitch_scale : Float32
    getter spatial_3d : Bool
    getter position_3d : Godot::Vector3

    def initialize(
      @bank : SfxBank,
      @path : String,
      @volume_db : Float32,
      @pitch_scale : Float32,
      @spatial_3d : Bool,
      @position_3d : Godot::Vector3 = Godot::Vector3.zero,
    )
    end
  end

  @@sfx_dir_cache = Hash(String, ::Array(String)).new
  @@sfx_bank_cache = Hash(Tuple(String, SfxBank), ::Array(String)).new
  @@sfx_stream_cache = Hash(String, Godot::AudioStream).new
  @@sfx_cache_hooked : Bool = false

  private def self.ensure_sfx_shutdown_hook! : Void
    return if @@sfx_cache_hooked
    @@sfx_cache_hooked = true
    Godot::Bridge.register_shutdown_callback do
      @@sfx_dir_cache.clear
      @@sfx_bank_cache.clear
      @@sfx_stream_cache.clear
    end
  end

  def self.clear_sfx_caches! : Void
    @@sfx_dir_cache.clear
    @@sfx_bank_cache.clear
    @@sfx_stream_cache.clear
  end

  def self.normalize_sfx_filename(raw_entry : String) : String?
    name = raw_entry.strip
    return nil if name.empty? || name.starts_with?(".")

    lower = name.downcase
    if lower.ends_with?(".import")
      name = name[0, name.size - 7]
      lower = name.downcase
    elsif lower.ends_with?(".remap")
      name = name[0, name.size - 6]
      lower = name.downcase
    end

    return nil if lower.ends_with?(".uid")
    return name if SFX_EXTENSIONS.any? { |ext| lower.ends_with?(ext) }
    nil
  end

  # Extracts trailing clip number (e.g. `"glass clink 10.wav"` -> `10`) for natural sort & subset filtering.
  def self.extract_trailing_clip_number(path_or_name : String) : Int32?
    base = File.basename(path_or_name)
    ext = File.extname(base)
    stem = ext.empty? ? base : base[0, base.size - ext.size]
    trimmed = stem.rstrip
    return nil if trimmed.empty?

    idx = trimmed.size - 1
    while idx >= 0 && trimmed[idx].ascii_number?
      idx -= 1
    end
    return nil if idx == trimmed.size - 1
    trimmed[(idx + 1)..].to_i32?
  end

  # Discovers all audio files inside `dir_path` (default `"res://sounds/sfx"`) across
  # `ResourceLoader.list_directory`, `DirAccess`, and pure-Crystal disk fallback.
  def self.discover_all_sfx_files(dir_path : String = DEFAULT_SFX_DIR) : ::Array(String)
    clean_dir = dir_path.strip.rstrip('/')
    clean_dir = DEFAULT_SFX_DIR if clean_dir.empty?

    if Godot::Bridge.init_done?
      ensure_sfx_shutdown_hook!
    end
    if cached = @@sfx_dir_cache[clean_dir]?
      return cached unless cached.empty?
    end

    seen = Set(String).new
    filenames = [] of String

    if Godot::Bridge.init_done?
      begin
        listed = Godot::ResourceLoader.list_directory(clean_dir)
        i = 0_i64
        while i < listed.size
          if norm = normalize_sfx_filename(listed[i].to_s)
            if seen.add?(norm.downcase)
              filenames << norm
            end
          end
          i += 1_i64
        end
      rescue
      end

      begin
        raw_files = Godot::DirAccess.get_files_at(clean_dir)
        i = 0_i64
        while i < raw_files.size
          if norm = normalize_sfx_filename(raw_files[i].to_s)
            if seen.add?(norm.downcase)
              filenames << norm
            end
          end
          i += 1_i64
        end
      rescue
      end
    else
      disk_dir = clean_dir.starts_with?("res://") ? clean_dir[6..] : clean_dir
      if !disk_dir.empty? && ::Dir.exists?(disk_dir)
        ::Dir.children(disk_dir).each do |entry|
          if norm = normalize_sfx_filename(entry)
            if seen.add?(norm.downcase)
              filenames << norm
            end
          end
        end
      end
    end

    filenames.sort! do |a, b|
      na = extract_trailing_clip_number(a)
      nb = extract_trailing_clip_number(b)
      pa = a.downcase.gsub(/\d+\.[a-z0-9]+$/, "")
      pb = b.downcase.gsub(/\d+\.[a-z0-9]+$/, "")
      if pa == pb && na && nb
        na <=> nb
      else
        a.downcase <=> b.downcase
      end
    end

    full_paths = filenames.map { |fn| "#{clean_dir}/#{fn}" }
    @@sfx_dir_cache[clean_dir] = full_paths unless full_paths.empty?
    full_paths
  end

  # Returns the naturally-sorted list of `res://` clip paths belonging to `bank`.
  def self.sfx_paths_for(bank : SfxBank, dir_path : String = DEFAULT_SFX_DIR) : ::Array(String)
    clean_dir = dir_path.strip.rstrip('/')
    clean_dir = DEFAULT_SFX_DIR if clean_dir.empty?
    key = {clean_dir, bank}

    if cached = @@sfx_bank_cache[key]?
      return cached unless cached.empty?
    end

    prefix = bank.filename_prefix.downcase
    all = discover_all_sfx_files(clean_dir)
    matched = all.select do |full_path|
      File.basename(full_path).downcase.starts_with?(prefix)
    end

    filtered = case bank
               when SfxBank::OrbHardImpact
                 sub = matched.select do |p|
                   if n = extract_trailing_clip_number(p)
                     ORB_SOLID_HAMMER_INDICES.includes?(n)
                   else
                     false
                   end
                 end
                 sub.empty? ? matched : sub
               when SfxBank::GlassShatter
                 sub = matched.select do |p|
                   if n = extract_trailing_clip_number(p)
                     GLASS_SHATTER_HAMMER_INDICES.includes?(n)
                   else
                     false
                   end
                 end
                 sub.empty? ? matched : sub
               else
                 matched
               end

    @@sfx_bank_cache[key] = filtered unless filtered.empty?
    filtered
  end

  # Picks a random clip index `[0 ... count)` guaranteed not to repeat `last_index` when `count > 1`.
  def self.pick_non_repeating_index(count : Int32, last_index : Int32, rng : Random? = nil) : Int32
    return -1 if count <= 0
    return 0 if count == 1
    idx = rng ? rng.rand(count) : rand(count)
    if idx == last_index
      step = rng ? rng.rand(count - 1) : rand(count - 1)
      idx = (idx + 1 + step) % count
    end
    idx
  end

  # Maps physical collision speed (`m/s`) across `[min_speed .. full_speed]` to smooth dB attenuation.
  def self.impact_speed_to_volume_db(
    impact_speed : Float32,
    min_speed : Float32,
    full_speed : Float32,
    min_db : Float32 = -17.0_f32,
    max_db : Float32 = 0.0_f32,
  ) : Float32
    span = Math.max(full_speed - min_speed, 0.05_f32)
    t = ((impact_speed - min_speed) / span).clamp(0.0_f32, 1.0_f32)
    # Perceptual square-root curve so medium drops still feel present while tiny taps stay delicate
    shaped = Math.sqrt(t).to_f32
    (min_db + (max_db - min_db) * shaped).clamp(-60.0_f32, 6.0_f32)
  end

  def self.disable_stream_loop!(stream : Godot::AudioStream) : Void
    return if stream.pointer.null? || !stream.alive?
    if stream.has_method("has_loop") && stream.has_method("set_loop")
      has_lp = (stream.call("has_loop").as_bool rescue false)
      stream.call("set_loop", false) if has_lp
    elsif stream.has_method("get_loop_mode") && stream.has_method("set_loop_mode")
      lp_mode = (stream.call("get_loop_mode").as_i64 rescue 0_i64)
      stream.call("set_loop_mode", 0_i64) if lp_mode != 0_i64
    end
  end

  def self.load_sfx_stream(res_path : String) : Godot::AudioStream?
    clean = res_path.strip
    return nil if clean.empty? || !Godot::Bridge.init_done?
    ensure_sfx_shutdown_hook!

    if cached = @@sfx_stream_cache[clean]?
      return cached if !cached.pointer.null? && cached.alive?
    end

    if Godot::ResourceLoader.exists(clean)
      res = Godot::ResourceLoader.load(clean)
      if !res.pointer.null?
        if stream = res.godot_as?(Godot::AudioStream)
          disable_stream_loop!(stream)
          @@sfx_stream_cache[clean] = stream
          return stream
        end
      end
    end

    lower = clean.downcase
    if Godot::FileAccess.file_exists(clean)
      bytes = Godot::FileAccess.get_file_as_bytes(clean)
      if bytes.size > 0
        fallback_stream : Godot::AudioStream? = if lower.ends_with?(".ogg")
                                                  ogg = Godot::AudioStreamOggVorbis.load_from_buffer(bytes)
                                                  ogg.pointer.null? ? nil : ogg.godot_as?(Godot::AudioStream)
                                                elsif lower.ends_with?(".wav")
                                                  wav = Godot::AudioStreamWAV.load_from_buffer(bytes)
                                                  wav.pointer.null? ? nil : wav.godot_as?(Godot::AudioStream)
                                                elsif lower.ends_with?(".mp3")
                                                  mp3 = Godot::AudioStreamMP3.load_from_buffer(bytes)
                                                  mp3.pointer.null? ? nil : mp3.godot_as?(Godot::AudioStream)
                                                else
                                                  nil
                                                end
        if st = fallback_stream
          disable_stream_loop!(st)
          @@sfx_stream_cache[clean] = st
          return st
        end
      end
    end
    nil
  end
end

@[Tool]
node SfxManager < Node do
  POOL_2D_SIZE =  8
  POOL_3D_SIZE = 16
  MAX_HISTORY  = 32

  @[Export]
  property sfx_dir : String = Audio::DEFAULT_SFX_DIR

  @[Export(range: 1.0_f32..30.0_f32, step: 0.5_f32)]
  property spatial_unit_size : Float32 = 6.5_f32

  @[Export(range: 5.0_f32..80.0_f32, step: 1.0_f32)]
  property spatial_max_distance : Float32 = 28.0_f32

  getter total_2d_played : Int32 = 0
  getter total_3d_played : Int32 = 0
  getter last_event : Audio::SfxEventRecord? = nil
  getter recent_events : ::Array(Audio::SfxEventRecord) = [] of Audio::SfxEventRecord

  @last_bank_indices : Hash(Audio::SfxBank, Int32) = Hash(Audio::SfxBank, Int32).new
  @players_2d : ::Array(Godot::AudioStreamPlayer) = [] of Godot::AudioStreamPlayer
  @players_3d : ::Array(Godot::AudioStreamPlayer3D) = [] of Godot::AudioStreamPlayer3D
  @cursor_2d : Int32 = 0
  @cursor_3d : Int32 = 0

  @@active_instance : SfxManager? = nil
  @@shutdown_registered : Bool = false

  protected def self.register_shutdown_cleanup! : Void
    return if @@shutdown_registered
    @@shutdown_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@active_instance = nil
    end
  end

  def self.instance : SfxManager?
    if inst = @@active_instance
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

  def self.instance=(mgr : SfxManager?) : SfxManager?
    register_shutdown_cleanup! if Godot::Bridge.init_done?
    @@active_instance = mgr
  end

  def self.ensure_in_tree!(parent : Godot::Node) : SfxManager?
    return nil if parent.pointer.null? || !parent.alive? || !Godot::Bridge.init_done?
    return nil if Godot.editor_hint?
    register_shutdown_cleanup!

    if (existing = instance) && !existing.pointer.null? && existing.alive? && existing.is_inside_tree
      return existing
    end

    if found = parent.get_node_or_null("SfxManager").try(&.godot_as?(SfxManager))
      if found.alive?
        @@active_instance = found
        return found
      end
    end

    created = Godot.create(SfxManager)
    created.set_name("SfxManager")
    parent.add_child(created)
    @@active_instance = created
    created
  end

  # Resolves the active `SfxManager` or lazily attaches one to `context`'s current scene
  # so standalone levels and gameplay tests never drop SFX events.
  def self.resolve_for(context : Godot::Node? = nil) : SfxManager?
    if inst = instance
      return inst
    end
    return nil unless Godot::Bridge.init_done?
    return nil if Godot.editor_hint?

    if (ctx = context) && !ctx.pointer.null? && ctx.alive? && ctx.is_inside_tree
      if (tree = ctx.get_tree) && !tree.pointer.null? && tree.alive?
        if (scene = tree.get_current_scene) && !scene.pointer.null? && scene.alive?
          return ensure_in_tree!(scene)
        end
        if (root = tree.get_root) && !root.pointer.null? && root.alive?
          return ensure_in_tree!(root)
        end
      end
    end
    nil
  end

  def self.play_2d!(
    bank : Audio::SfxBank,
    volume_db : Float32 = 0.0_f32,
    pitch_min : Float32 = 0.96_f32,
    pitch_max : Float32 = 1.04_f32,
    context : Godot::Node? = nil,
  ) : String?
    if mgr = resolve_for(context)
      mgr.play_bank_2d!(bank, volume_db, pitch_min, pitch_max)
    else
      nil
    end
  end

  def self.play_3d!(
    bank : Audio::SfxBank,
    world_pos : Godot::Vector3,
    volume_db : Float32 = 0.0_f32,
    pitch_min : Float32 = 0.95_f32,
    pitch_max : Float32 = 1.05_f32,
    context : Godot::Node? = nil,
  ) : String?
    if mgr = resolve_for(context)
      mgr.play_bank_3d!(bank, world_pos, volume_db, pitch_min, pitch_max)
    else
      nil
    end
  end

  def players_2d_count : Int32
    @players_2d.size
  end

  def players_3d_count : Int32
    @players_3d.size
  end

  def reset_telemetry! : Void
    @total_2d_played = 0
    @total_3d_played = 0
    @last_event = nil
    @recent_events.clear
    @last_bank_indices.clear
  end

  def _ready : Void
    return if Godot.editor_hint?
    SfxManager.register_shutdown_cleanup!
    GameSettings.ensure_audio_buses!
    ensure_voice_pools!
    @@active_instance = self
  end

  def _exit_tree : Void
    if @@active_instance.same?(self)
      @@active_instance = nil
    end
  end

  # Picks the next non-repeating clip path from `bank` without repeating back-to-back.
  def pick_clip_path!(bank : Audio::SfxBank, rng : Random? = nil) : String?
    paths = Audio.sfx_paths_for(bank, @sfx_dir)
    return nil if paths.empty?
    prev_idx = @last_bank_indices[bank]? || -1
    idx = Audio.pick_non_repeating_index(paths.size, prev_idx, rng)
    return nil if idx < 0
    @last_bank_indices[bank] = idx
    paths[idx]
  end

  def play_bank_2d!(
    bank : Audio::SfxBank,
    volume_db : Float32 = 0.0_f32,
    pitch_min : Float32 = 0.96_f32,
    pitch_max : Float32 = 1.04_f32,
    rng : Random? = nil,
  ) : String?
    path = pick_clip_path!(bank, rng)
    return nil unless path

    pitch = sample_pitch(pitch_min, pitch_max, rng)
    vol = volume_db.clamp(-60.0_f32, 6.0_f32)

    if !@pointer.null? && alive? && Godot::Bridge.init_done? && !Godot.editor_hint?
      GameSettings.ensure_audio_buses!
      ensure_voice_pools!
      if (stream = Audio.load_sfx_stream(path)) && (voice = acquire_voice_2d)
        voice.stop if voice.is_playing
        voice.set_bus(GameSettings::SFX_BUS)
        voice.set_stream(stream)
        voice.set_volume_db(vol.to_f64)
        voice.set_pitch_scale(pitch.to_f64)
        voice.play(0.0_f64) if voice.is_inside_tree
      end
    end

    @total_2d_played += 1
    record_event!(Audio::SfxEventRecord.new(bank, path, vol, pitch, false))
    path
  end

  def play_bank_3d!(
    bank : Audio::SfxBank,
    world_pos : Godot::Vector3,
    volume_db : Float32 = 0.0_f32,
    pitch_min : Float32 = 0.95_f32,
    pitch_max : Float32 = 1.05_f32,
    rng : Random? = nil,
  ) : String?
    path = pick_clip_path!(bank, rng)
    return nil unless path

    pitch = sample_pitch(pitch_min, pitch_max, rng)
    vol = volume_db.clamp(-60.0_f32, 6.0_f32)

    if !@pointer.null? && alive? && Godot::Bridge.init_done? && !Godot.editor_hint?
      GameSettings.ensure_audio_buses!
      ensure_voice_pools!
      if (stream = Audio.load_sfx_stream(path)) && (voice = acquire_voice_3d)
        voice.stop if voice.is_playing
        if voice.is_inside_tree
          voice.global_position = world_pos
        else
          voice.position = world_pos
        end
        voice.set_bus(GameSettings::SFX_BUS)
        voice.set_stream(stream)
        voice.set_volume_db(vol.to_f64)
        voice.set_pitch_scale(pitch.to_f64)
        voice.play(0.0_f64) if voice.is_inside_tree
      end
    end

    @total_3d_played += 1
    record_event!(Audio::SfxEventRecord.new(bank, path, vol, pitch, true, world_pos))
    path
  end

  private def sample_pitch(p_min : Float32, p_max : Float32, rng : Random?) : Float32
    lo = Math.min(p_min, p_max).clamp(0.35_f32, 2.50_f32)
    hi = Math.max(p_min, p_max).clamp(0.35_f32, 2.50_f32)
    return lo if (hi - lo) <= 0.001_f32
    u = rng ? rng.rand(Float32) : rand.to_f32
    (lo + (hi - lo) * u).clamp(0.35_f32, 2.50_f32)
  end

  private def record_event!(ev : Audio::SfxEventRecord) : Void
    @last_event = ev
    @recent_events << ev
    if @recent_events.size > MAX_HISTORY
      @recent_events.shift
    end
  end

  private def ensure_voice_pools! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    @players_2d.reject! { |p| p.pointer.null? || !p.alive? }
    while @players_2d.size < POOL_2D_SIZE
      idx = @players_2d.size
      p2 = Godot.create(Godot::AudioStreamPlayer)
      p2.set_name("SfxVoice2D_#{idx}")
      p2.set_bus(GameSettings::SFX_BUS)
      add_child(p2)
      @players_2d << p2
    end

    @players_3d.reject! { |p| p.pointer.null? || !p.alive? }
    while @players_3d.size < POOL_3D_SIZE
      idx = @players_3d.size
      p3 = Godot.create(Godot::AudioStreamPlayer3D)
      p3.set_name("SfxVoice3D_#{idx}")
      p3.set_bus(GameSettings::SFX_BUS)
      p3.set_unit_size(@spatial_unit_size.clamp(1.0_f32, 40.0_f32).to_f64)
      p3.set_max_distance(@spatial_max_distance.clamp(4.0_f32, 120.0_f32).to_f64)
      p3.set_max_db(3.0_f64)
      p3.set_panning_strength(0.85_f64)
      add_child(p3)
      @players_3d << p3
    end
  end

  private def acquire_voice_2d : Godot::AudioStreamPlayer?
    return nil if @players_2d.empty?
    count = @players_2d.size
    count.times do |offset|
      idx = (@cursor_2d + offset) % count
      cand = @players_2d[idx]
      if !cand.pointer.null? && cand.alive? && !cand.is_playing
        @cursor_2d = (idx + 1) % count
        return cand
      end
    end
    chosen = @players_2d[@cursor_2d % count]
    @cursor_2d = (@cursor_2d + 1) % count
    (!chosen.pointer.null? && chosen.alive?) ? chosen : nil
  end

  private def acquire_voice_3d : Godot::AudioStreamPlayer3D?
    return nil if @players_3d.empty?
    count = @players_3d.size
    count.times do |offset|
      idx = (@cursor_3d + offset) % count
      cand = @players_3d[idx]
      if !cand.pointer.null? && cand.alive? && !cand.is_playing
        @cursor_3d = (idx + 1) % count
        return cand
      end
    end
    chosen = @players_3d[@cursor_3d % count]
    @cursor_3d = (@cursor_3d + 1) % count
    (!chosen.pointer.null? && chosen.alive?) ? chosen : nil
  end
end
