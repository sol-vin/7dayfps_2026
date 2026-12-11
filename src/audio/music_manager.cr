# ==============================================================================
# MusicManager — Looped `res://music` Playlist & Natural Voice-Sidechain Ducking
# ==============================================================================
# Discovers all audio tracks in `res://music` (`.ogg`, `.mp3`, `.wav`), plays them
# continuously in a looped playlist routed through the `"Music"` audio bus
# (respecting `GameSettings.music_volume`), fades in gently on game startup, and
# naturally ducks volume whenever any character voice speaks (`PotionOrb`,
# `Wizard`, or `DemonOrb`).

module Audio
  DEFAULT_MUSIC_DIR = "res://music"
  MUSIC_EXTENSIONS  = {".ogg", ".mp3", ".wav"}

  @@music_stream_cache = Hash(String, Godot::AudioStream).new
  @@music_cache_hooked : Bool = false

  private def self.ensure_cache_shutdown_hook! : Void
    return if @@music_cache_hooked
    @@music_cache_hooked = true
    Godot::Bridge.register_shutdown_callback do
      @@music_stream_cache.clear
    end
  end

  # Strips Godot export/import suffixes (`.import`, `.remap`) and returns the clean
  # audio filename if it has a supported music extension, or `nil` otherwise.
  def self.normalize_music_filename(raw_entry : String) : String?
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
    return name if MUSIC_EXTENSIONS.any? { |ext| lower.ends_with?(ext) }
    nil
  end

  # Scans `dir_path` (default `"res://music"`) across Godot's `ResourceLoader`,
  # `DirAccess`, and local filesystem fallback, returning a sorted, deduplicated
  # list of `res://` track paths.
  def self.discover_music_tracks(dir_path : String = DEFAULT_MUSIC_DIR) : ::Array(String)
    clean_dir = dir_path.strip.rstrip('/')
    clean_dir = DEFAULT_MUSIC_DIR if clean_dir.empty?

    seen = Set(String).new
    filenames = [] of String

    if Godot::Bridge.init_done?
      # 1. Godot 4.4+ ResourceLoader.list_directory (works seamlessly in exported .pck builds)
      begin
        listed = Godot::ResourceLoader.list_directory(clean_dir)
        i = 0_i64
        while i < listed.size
          if norm = normalize_music_filename(listed[i].to_s)
            key = norm.downcase
            if seen.add?(key)
              filenames << norm
            end
          end
          i += 1_i64
        end
      rescue
      end

      # 2. DirAccess.get_files_at fallback (catches raw & .import files in editor/dev runs)
      begin
        raw_files = Godot::DirAccess.get_files_at(clean_dir)
        i = 0_i64
        while i < raw_files.size
          if norm = normalize_music_filename(raw_files[i].to_s)
            key = norm.downcase
            if seen.add?(key)
              filenames << norm
            end
          end
          i += 1_i64
        end
      rescue
      end
    else
      # 3. Pure-Crystal unit-spec fallback (`res://music` -> `music`)
      disk_dir = clean_dir.starts_with?("res://") ? clean_dir[6..] : clean_dir
      if !disk_dir.empty? && ::Dir.exists?(disk_dir)
        ::Dir.children(disk_dir).each do |entry|
          if norm = normalize_music_filename(entry)
            key = norm.downcase
            if seen.add?(key)
              filenames << norm
            end
          end
        end
      end
    end

    filenames.sort_by!(&.downcase)
    filenames.map { |fn| "#{clean_dir}/#{fn}" }
  end

  def self.load_music_stream(res_path : String) : Godot::AudioStream?
    clean = res_path.strip
    return nil if clean.empty? || !Godot::Bridge.init_done?
    ensure_cache_shutdown_hook!

    if cached = @@music_stream_cache[clean]?
      return cached if !cached.pointer.null? && cached.alive?
    end

    if Godot::ResourceLoader.exists(clean)
      res = Godot::ResourceLoader.load(clean)
      if !res.pointer.null?
        if stream = res.godot_as?(Godot::AudioStream)
          @@music_stream_cache[clean] = stream
          return stream
        end
      end
    end
    nil
  end
end

@[Tool]
node MusicManager < Node do
  DEFAULT_BASE_VOLUME_DB   = -6.0_f32
  DEFAULT_DUCK_DEPTH_DB    = 11.5_f32
  DEFAULT_STARTUP_FADE_SEC =  1.6_f32
  DEFAULT_DUCK_ATTACK_RATE = 13.5_f32
  DEFAULT_DUCK_RELEASE_RATE = 2.6_f32
  DEFAULT_DUCK_HOLD_SEC    =  0.32_f32
  FALLBACK_TRACK_DURATION  = 120.0_f32

  signal track_started(track_index : Int64, track_path : String)
  signal playlist_looped(loop_count : Int64)

  @[Export]
  property music_dir : String = Audio::DEFAULT_MUSIC_DIR

  @[Export]
  property autoplay_on_ready : Bool = true

  @[Export]
  property shuffle_playlist : Bool = false

  @[ExportGroup("Volume & Voice Ducking")]
  @[Export(range: -30.0_f32..6.0_f32, step: 0.5_f32)]
  property base_volume_db : Float32 = DEFAULT_BASE_VOLUME_DB

  @[Export(range: 0.0_f32..30.0_f32, step: 0.5_f32)]
  property duck_depth_db : Float32 = DEFAULT_DUCK_DEPTH_DB

  @[Export(range: 0.0_f32..5.0_f32, step: 0.1_f32)]
  property startup_fade_sec : Float32 = DEFAULT_STARTUP_FADE_SEC

  @[Export(range: 1.0_f32..40.0_f32, step: 0.5_f32)]
  property duck_attack_rate : Float32 = DEFAULT_DUCK_ATTACK_RATE

  @[Export(range: 0.3_f32..20.0_f32, step: 0.1_f32)]
  property duck_release_rate : Float32 = DEFAULT_DUCK_RELEASE_RATE

  @[Export(range: 0.0_f32..2.5_f32, step: 0.05_f32)]
  property duck_hold_sec : Float32 = DEFAULT_DUCK_HOLD_SEC

  getter playlist : ::Array(String) = [] of String
  getter current_track_index : Int32 = -1
  getter current_track_path : String = ""
  getter current_track_duration : Float32 = FALLBACK_TRACK_DURATION
  getter track_elapsed : Float32 = 0.0_f32
  getter loop_count : Int32 = 0
  getter? playing_playlist : Bool = false

  # `0.0` = full unducked music volume, `1.0` = fully ducked by `-duck_depth_db`
  getter duck_amount : Float32 = 0.0_f32
  getter startup_fade_progress : Float32 = 0.0_f32
  getter effective_volume_db : Float32 = -42.0_f32

  property dialog_handler_override : DialogHandler? = nil
  property synthetic_track_duration : Float32 = -1.0_f32

  @duck_hold_remaining : Float32 = 0.0_f32
  @stream_player : Godot::AudioStreamPlayer? = nil
  @live_stream_active : Bool = false
  @suppress_finish_callback : Bool = false

  @@active_instance : MusicManager? = nil
  @@shutdown_registered : Bool = false

  protected def self.register_shutdown_cleanup! : Void
    return if @@shutdown_registered
    @@shutdown_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@active_instance = nil
    end
  end

  def self.instance : MusicManager?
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

  def self.instance=(mgr : MusicManager?) : MusicManager?
    register_shutdown_cleanup! if Godot::Bridge.init_done?
    @@active_instance = mgr
  end

  def self.ensure_in_tree!(parent : Godot::Node) : MusicManager?
    return nil if parent.pointer.null? || !parent.alive? || !Godot::Bridge.init_done?
    return nil if Godot.editor_hint?
    register_shutdown_cleanup!

    if (existing = instance) && !existing.pointer.null? && existing.alive? && existing.is_inside_tree
      return existing
    end

    if found = parent.get_node_or_null("MusicManager").try(&.godot_as?(MusicManager))
      if found.alive?
        @@active_instance = found
        return found
      end
    end

    created = Godot.create(MusicManager)
    created.set_name("MusicManager")
    created.set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
    parent.add_child(created)
    @@active_instance = created
    created
  end

  def stream_player : Godot::AudioStreamPlayer?
    @stream_player
  end

  def _ready : Void
    return if Godot.editor_hint?
    MusicManager.register_shutdown_cleanup!
    if !@pointer.null? && alive?
      set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
    end
    GameSettings.ensure_audio_buses!
    Dialog.ensure_character_buses!
    ensure_stream_player!
    @@active_instance = self

    reload_playlist!(@music_dir)
    if @autoplay_on_ready && !@playlist.empty? && !@playing_playlist
      start_playlist!(0)
    end
    set_process(true)
  end

  def _exit_tree : Void
    if @@active_instance.same?(self)
      @@active_instance = nil
    end
  end

  # Scans `dir_path` (default `@music_dir`) and populates `@playlist`.
  def reload_playlist!(dir_path : String = @music_dir) : ::Array(String)
    @music_dir = dir_path
    discovered = Audio.discover_music_tracks(dir_path)
    if @shuffle_playlist && discovered.size > 1
      discovered.shuffle!
    end
    @playlist = discovered
    if @current_track_index >= @playlist.size
      @current_track_index = @playlist.empty? ? -1 : 0
    end
    @playlist
  end

  # Replaces the playlist explicitly (useful for custom playlists & deterministic unit tests).
  def set_playlist!(tracks : ::Array(String), auto_start : Bool = false) : Void
    @playlist = tracks.map(&.strip).reject(&.empty?)
    @current_track_index = -1
    @current_track_path = ""
    @loop_count = 0
    @playing_playlist = false
    if auto_start && !@playlist.empty?
      start_playlist!(0)
    end
  end

  def start_playlist!(start_index : Int32 = 0) : Bool
    reload_playlist!(@music_dir) if @playlist.empty?
    return false if @playlist.empty?

    @startup_fade_progress = @startup_fade_sec <= 0.01_f32 ? 1.0_f32 : 0.0_f32
    play_track_at_index!(start_index % @playlist.size)
  end

  def stop_playlist! : Void
    @playing_playlist = false
    @live_stream_active = false
    if (sp = @stream_player) && !sp.pointer.null? && sp.alive? && sp.is_playing
      @suppress_finish_callback = true
      sp.stop
      @suppress_finish_callback = false
    end
  end

  def play_track_at_index!(index : Int32) : Bool
    return false if @playlist.empty?
    wrapped = index % @playlist.size
    wrapped += @playlist.size if wrapped < 0

    @current_track_index = wrapped
    @current_track_path = @playlist[wrapped]
    @track_elapsed = 0.0_f32
    @playing_playlist = true
    @live_stream_active = false

    resolved_dur = @synthetic_track_duration > 0.01_f32 ? @synthetic_track_duration : FALLBACK_TRACK_DURATION

    if !@pointer.null? && alive? && Godot::Bridge.init_done?
      GameSettings.ensure_audio_buses!
      ensure_stream_player!
      if stream = Audio.load_music_stream(@current_track_path)
        # Ensure single-track internal loop is off when cycling multiple playlist songs
        if @playlist.size > 1
          disable_internal_stream_loop!(stream)
        end
        len = (stream.get_length.to_f32 rescue 0.0_f32)
        if @synthetic_track_duration <= 0.01_f32 && len.finite? && len > 0.05_f32
          resolved_dur = len
        end

        if (sp = @stream_player) && !sp.pointer.null? && sp.alive?
          @suppress_finish_callback = true
          sp.stop if sp.is_playing
          sp.set_bus(GameSettings::MUSIC_BUS)
          sp.set_stream(stream)
          recompute_effective_volume_db!
          sp.set_volume_db(@effective_volume_db.to_f64)
          sp.play(0.0_f64)
          @suppress_finish_callback = false
          @live_stream_active = true
        end
      end
    else
      recompute_effective_volume_db!
    end

    @current_track_duration = resolved_dur

    if !@pointer.null? && alive?
      emit(track_started, @current_track_index.to_i64, @current_track_path)
    end
    true
  end

  def advance_to_next_track! : Bool
    return false if @playlist.empty?
    next_idx = @current_track_index + 1
    if next_idx >= @playlist.size
      next_idx = 0
      @loop_count += 1
      if !@pointer.null? && alive?
        emit(playlist_looped, @loop_count.to_i64)
      end
    end
    play_track_at_index!(next_idx)
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_music!(delta.to_f32)
  end

  # Deterministic per-frame step callable from Godot `_process` and headless unit tests.
  def step_music!(dt : Float32) : Void
    return if dt <= 0.0_f32
    clamped_dt = Math.min(dt, 0.10_f32)

    # 1. Advance gentle startup fade-in
    if @playing_playlist && @startup_fade_progress < 1.0_f32
      if @startup_fade_sec <= 0.01_f32
        @startup_fade_progress = 1.0_f32
      else
        @startup_fade_progress = (@startup_fade_progress + clamped_dt / @startup_fade_sec).clamp(0.0_f32, 1.0_f32)
      end
    end

    # 2. Sample active character voices (`DialogHandler` + live voice audio buses) and update smooth ducking
    update_voice_ducking!(clamped_dt)

    # 3. Apply combined startup-fade + ducking volume to `MusicStreamPlayer`
    recompute_effective_volume_db!
    if (sp = @stream_player) && !sp.pointer.null? && sp.alive?
      sp.set_volume_db(@effective_volume_db.to_f64)
    end

    # 4. Advance track clock & loop playlist seamlessly when the current track finishes
    return unless @playing_playlist && !@playlist.empty?

    @track_elapsed += dt
    real_audio = Godot::Bridge.init_done? && !dummy_audio_driver?

    if @live_stream_active && real_audio
      if (sp = @stream_player) && !sp.pointer.null? && sp.alive?
        if !sp.is_playing && @track_elapsed >= 0.15_f32
          advance_to_next_track!
        end
      end
    else
      # Headless Dummy driver & pure-Crystal spec deterministic duration progression
      if @track_elapsed >= @current_track_duration
        advance_to_next_track!
      end
    end
  end

  # Returns the instantaneous target duck factor (`0.0` when silent, `0.88..1.0` when voices speak).
  def detect_voice_duck_target : Float32
    dh = @dialog_handler_override || DialogHandler.instance
    target = 0.0_f32

    if handler = dh
      if handler.speaking?
        # Hold a steady conversational duck floor across the full line & inter-line conversation gaps
        # so music never pumps awkwardly between words or speakers, with subtle extra dip on loud peaks.
        voice_peak = handler.orb_voice_level.clamp(0.0_f32, 1.2_f32)
        target = (0.88_f32 + voice_peak * 0.12_f32).clamp(0.88_f32, 1.0_f32)
      end
    end

    # Also check live character voice buses (`PotionOrbVoice`, `WizardVoice`, `DemonOrbVoice`)
    # directly so any voice stream routed to those buses naturally ducks the music.
    if Godot::Bridge.init_done? && !dummy_audio_driver?
      Dialog::CHARACTER_BUSES.each do |bus_name|
        idx = Godot::AudioServer.get_bus_index(bus_name)
        next if idx < 0
        l_db = Godot::AudioServer.get_bus_peak_volume_left_db(idx, 0_i64).to_f32
        r_db = Godot::AudioServer.get_bus_peak_volume_right_db(idx, 0_i64).to_f32
        peak_db = Math.max(l_db, r_db)
        if peak_db.finite? && peak_db > -44.0_f32
          bus_norm = ((peak_db + 44.0_f32) / 32.0_f32).clamp(0.0_f32, 1.0_f32)
          target = Math.max(target, (0.82_f32 + bus_norm * 0.18_f32).clamp(0.0_f32, 1.0_f32))
        end
      end
    end

    target
  end

  private def update_voice_ducking!(dt : Float32) : Void
    raw_target = detect_voice_duck_target

    if raw_target > 0.01_f32
      @duck_hold_remaining = @duck_hold_sec.clamp(0.0_f32, 3.0_f32)
    elsif @duck_hold_remaining > 0.0_f32
      @duck_hold_remaining = Math.max(0.0_f32, @duck_hold_remaining - dt)
    end

    effective_target = if raw_target > 0.01_f32
                         raw_target
                       elsif @duck_hold_remaining > 0.0_f32
                         # Hold current duck level briefly after the last word before swelling back up
                         @duck_amount
                       else
                         0.0_f32
                       end

    rate = effective_target > @duck_amount ? @duck_attack_rate.clamp(1.0_f32, 60.0_f32) : @duck_release_rate.clamp(0.2_f32, 30.0_f32)
    k = (1.0_f32 - Math.exp(-rate * dt)).to_f32.clamp(0.0_f32, 1.0_f32)
    @duck_amount = (@duck_amount + (effective_target - @duck_amount) * k).clamp(0.0_f32, 1.0_f32)
    @duck_amount = 0.0_f32 if @duck_amount < 0.002_f32 && effective_target <= 0.001_f32
  end

  private def recompute_effective_volume_db! : Float32
    # Smooth S-curve startup fade in linear gain (`-42 dB -> 0 dB` offset)
    u = @startup_fade_sec <= 0.01_f32 ? 1.0_f32 : @startup_fade_progress.clamp(0.0_f32, 1.0_f32)
    smooth_fade = u * u * (3.0_f32 - 2.0_f32 * u)
    fade_offset_db = if smooth_fade >= 0.9995_f32
                       0.0_f32
                     elsif smooth_fade <= 0.008_f32
                       -42.0_f32
                     else
                       (20.0_f64 * Math.log10(smooth_fade.to_f64)).to_f32.clamp(-42.0_f32, 0.0_f32)
                     end

    duck_offset_db = -(@duck_amount.clamp(0.0_f32, 1.0_f32) * @duck_depth_db.clamp(0.0_f32, 40.0_f32))
    @effective_volume_db = (@base_volume_db + fade_offset_db + duck_offset_db).clamp(-80.0_f32, 12.0_f32)
  end

  private def ensure_stream_player! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    if (existing = @stream_player) && !existing.pointer.null? && existing.alive?
      return
    end

    sp = Godot.create(Godot::AudioStreamPlayer)
    sp.set_name("MusicStreamPlayer")
    sp.set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
    sp.set_bus(GameSettings::MUSIC_BUS)
    sp.finished.connect { on_stream_player_finished }
    add_child(sp)
    @stream_player = sp
  end

  private def on_stream_player_finished : Void
    return if @suppress_finish_callback
    return unless @playing_playlist && !@playlist.empty?
    advance_to_next_track!
  end

  private def disable_internal_stream_loop!(stream : Godot::AudioStream) : Void
    return if stream.pointer.null? || !stream.alive?
    if stream.has_method("has_loop") && stream.has_method("set_loop")
      has_lp = (stream.call("has_loop").as_bool rescue false)
      stream.call("set_loop", false) if has_lp
    elsif stream.has_method("get_loop_mode") && stream.has_method("set_loop_mode")
      lp_mode = (stream.call("get_loop_mode").as_i64 rescue 0_i64)
      stream.call("set_loop_mode", 0_i64) if lp_mode != 0_i64
    end
  end

  private def dummy_audio_driver? : Bool
    return true unless Godot::Bridge.init_done?
    drv = (Godot::AudioServer.get_driver_name rescue "").strip.downcase
    drv.empty? || drv == "dummy"
  end
end
