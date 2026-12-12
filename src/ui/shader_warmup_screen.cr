require "./game_settings"

# ==============================================================================
# ShaderWarmupScreen — Multi-Frame Startup GPU Shader & VFX Pre-Compilation Screen
# ==============================================================================
# Crucial for Web (WebGL2 / HTML5) and Forward+ / Compatibility builds:
# - Renders an opaque full-screen loading UI on Frame 1 BEFORE heavy world/VFX
#   instantiation begins, preventing blank-canvas browser freezes.
# - Steps across frames (`1` stage per rendered frame), instantiating real 3D and
#   2D VFX/item/UI primitives directly inside the live main `Viewport` / `World3D`
#   (locked `1.85m` in front of the active `Camera3D` so 0 primitives are frustum-
#   culled) and an active 2D canvas pass behind the opaque loading backdrop.
# - Forces real GPU draw calls (`glCompileShader` + `glLinkProgram` + render-pass
#   pipeline creation, including `hint_depth_texture` copy passes and `SubViewport`
#   targets), holds for 2 rendered flush frames, frees all temporary warmup nodes
#   with zero audio/gameplay side effects, and fades smoothly into the Main Menu.

node ShaderWarmupScreen < CanvasLayer do
  ALL_SHADER_PATHS = [
    "res://shaders/potion_orb_beam.gdshader",
    "res://shaders/world_item_sprite.gdshader",
    "res://shaders/world_item_glass.gdshader",
    "res://shaders/potion_orb.gdshader",
    "res://shaders/demon_orb.gdshader",
    "res://shaders/fire.gdshader",
    "res://shaders/potion_vapor.gdshader",
    "res://shaders/meadow_grass.gdshader",
    "res://shaders/potion_splash_decal.gdshader",
    "res://shaders/page_turn.gdshader",
    "res://shaders/eye_open.gdshader",
  ]

  STAGE_DESCRIPTIONS = [
    "Preparing the Wizard's Spire...",
    "Loading spire geometry & sanctuary beam...",
    "Compiling lit 3D world sprite & glass shaders...",
    "Compiling Potion Orb & alchemical flask liquid shaders...",
    "Compiling Demon Orb shaders...",
    "Compiling Soulantern fire & burning cobweb shaders...",
    "Compiling alchemical vapor cloud shaders...",
    "Compiling wind-swaying meadow grass shaders...",
    "Compiling depth-projected potion splash decal shaders...",
    "Compiling blast, sunshine flash & botanical materials...",
    "Compiling Potionomicon page-curl & eyelid shaders...",
    "Finalizing GPU render pipelines...",
  ]

  BUILD_STAGE_COUNT = 10
  FLUSH_FRAME_COUNT =  2
  TOTAL_STEP_UNITS  = BUILD_STAGE_COUNT + FLUSH_FRAME_COUNT
  FADE_OUT_SEC      = 0.28_f32

  @@warmed_up : Bool = false
  @@shutdown_hooked : Bool = false

  def self.warmed_up? : Bool
    @@warmed_up
  end

  def self.reset_warmed_up! : Void
    @@warmed_up = false
  end

  def self.mark_warmed_up! : Void
    if Godot::Bridge.init_done? && !@@shutdown_hooked
      @@shutdown_hooked = true
      Godot::Bridge.register_shutdown_callback do
        @@warmed_up = false
      end
    end
    @@warmed_up = true
  end

  signal warmup_progressed(progress : Float64, stage_label : String)
  signal warmup_completed

  getter current_stage : Int32 = 0
  getter flush_frames_done : Int32 = 0
  getter progress : Float32 = 0.0_f32
  getter current_status_text : String = STAGE_DESCRIPTIONS[0]
  getter compiled_shader_paths : ::Array(String) = [] of String
  # NOTE: Never name a getter `active?` on a `Godot::Object` subclass — `Godot::Object#active?`
  # is Lapis's internal `!@destroyed` lifecycle check used by `Bridge.find_alive_instance`!
  getter? warmup_running : Bool = false
  getter? fading_out : Bool = false
  getter? completed : Bool = false
  getter fade_alpha : Float32 = 1.0_f32

  @presented_initial_frame : Bool = false
  @last_auto_tick_frame : Int64 = -1_i64
  @last_auto_tick_source : Int32 = 0
  @world_prepare_callback : (-> Godot::Node?)? = nil
  @host_world_override : Godot::Node? = nil

  # 2D UI & hidden 2D shader canvas (mounted BEFORE `@ui_root` so `@backdrop` covers it visually)
  @warmup_canvas_2d : Godot::Control? = nil
  @ui_root : Godot::Control? = nil
  @backdrop : Godot::ColorRect? = nil
  @title_label : Godot::Label? = nil
  @status_label : Godot::Label? = nil
  @percent_label : Godot::Label? = nil
  @bar_bg : Godot::ColorRect? = nil
  @bar_fill : Godot::ColorRect? = nil

  # Hidden-behind-backdrop 3D warmup rig inside the active `World3D`
  @warmup_stage_3d : Godot::Node3D? = nil
  @fallback_camera_3d : Godot::Camera3D? = nil

  def warmup_stage_3d : Godot::Node3D?
    @warmup_stage_3d
  end

  def warmup_canvas_2d : Godot::Control?
    @warmup_canvas_2d
  end

  def bind_world_preparer(&block : -> Godot::Node?) : Void
    @world_prepare_callback = block
  end

  def host_world_override=(node : Godot::Node?) : Godot::Node?
    @host_world_override = node
  end

  def _ready : Void
    if !@pointer.null? && alive?
      set_layer(90_i64)
      set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
      build_loading_ui!
      sync_loading_ui!
      set_process(!Godot.editor_hint?)
    end
  end

  def _exit_tree : Void
    cleanup_warmup_nodes!
  end

  def start_warmup! : self
    cleanup_warmup_nodes!
    @compiled_shader_paths.clear
    @current_stage = 0
    @flush_frames_done = 0
    @progress = 0.0_f32
    @current_status_text = STAGE_DESCRIPTIONS[0]
    @presented_initial_frame = false
    @last_auto_tick_frame = -1_i64
    @last_auto_tick_source = 0
    @warmup_running = true
    @fading_out = false
    @completed = false
    @fade_alpha = 1.0_f32

    if !@pointer.null? && alive?
      build_loading_ui! if @ui_root.nil?
      if (ur = @ui_root) && !ur.pointer.null? && ur.alive?
        ur.set_visible(true)
      end
      set_visible(true)
      sync_loading_ui!
      set_process(!Godot.editor_hint?)
    end
    self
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
    return unless @warmup_running || @fading_out
    if Godot::Bridge.init_done?
      frame_now = Godot::Engine.get_process_frames
      if frame_now == @last_auto_tick_frame && @last_auto_tick_source != 0 && @last_auto_tick_source != source_id
        return
      end
      @last_auto_tick_frame = frame_now
      @last_auto_tick_source = source_id
    end
    step_warmup!(dt)
  end

  # Advances the staged shader warmup by one frame step (callable directly in headless specs & Godot tests).
  def step_warmup!(dt : Float32) : Float32
    return @progress unless @warmup_running || @fading_out
    clamped_dt = dt.finite? && dt > 0.0_f32 ? Math.min(dt, 0.05_f32) : 0.016_f32

    if @fading_out
      @fade_alpha = Math.max(0.0_f32, @fade_alpha - clamped_dt / FADE_OUT_SEC)
      sync_loading_ui!
      if @fade_alpha <= 0.005_f32
        finish_and_hide!
      end
      return @progress
    end

    # Frame 1: Present the opaque loading screen UI to the browser/OS window BEFORE starting heavy work!
    if !@presented_initial_frame
      @presented_initial_frame = true
      sync_loading_ui!
      return @progress
    end

    if @current_stage < BUILD_STAGE_COUNT
      @current_stage += 1
      begin
        execute_build_stage!(@current_stage)
        sync_warmup_3d_to_active_camera!
      rescue ex
        Godot.printerr("[ShaderWarmupScreen] Stage #{@current_stage} warning: #{ex.message}") if Godot::Bridge.init_done?
      end
      update_progress_metrics!
      sync_loading_ui!
      if !@pointer.null? && alive?
        emit(warmup_progressed, @progress.to_f64, @current_status_text)
      end
      return @progress
    end

    # Hold all spawned 3D & 2D shader draw calls across `FLUSH_FRAME_COUNT` rendered frames
    # so every SubViewport and main Viewport pass links and draws on the GPU.
    if @flush_frames_done < FLUSH_FRAME_COUNT
      @flush_frames_done += 1
      begin
        sync_warmup_3d_to_active_camera!
      rescue
      end
      @current_status_text = STAGE_DESCRIPTIONS.last
      update_progress_metrics!
      sync_loading_ui!
      if !@pointer.null? && alive?
        emit(warmup_progressed, @progress.to_f64, @current_status_text)
      end
      if @flush_frames_done >= FLUSH_FRAME_COUNT
        cleanup_warmup_nodes!
        ShaderWarmupScreen.mark_warmed_up!
        @warmup_running = false
        @completed = true
        @fading_out = true
        if !@pointer.null? && alive?
          emit(warmup_completed)
        end
      end
    end

    @progress
  end

  # Immediately completes any remaining warmup stages, frees all temporary warmup nodes,
  # and hides the loading screen (used when `start_game!` is called synchronously in tests).
  def complete_immediately! : Void
    while @current_stage < BUILD_STAGE_COUNT
      @current_stage += 1
      record_stage_shaders_only!(@current_stage)
    end
    if cb = @world_prepare_callback
      cb.call
    end
    @flush_frames_done = FLUSH_FRAME_COUNT
    @progress = 1.0_f32
    cleanup_warmup_nodes!
    ShaderWarmupScreen.mark_warmed_up!
    finish_and_hide!
  end

  private def finish_and_hide! : Void
    cleanup_warmup_nodes!
    @warmup_running = false
    @fading_out = false
    @completed = true
    @fade_alpha = 0.0_f32
    if !@pointer.null? && alive?
      if (ur = @ui_root) && !ur.pointer.null? && ur.alive?
        ur.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
        ur.set_visible(false)
      end
      set_visible(false)
      set_process(false)
    end
  end

  private def update_progress_metrics! : Void
    done_units = (@current_stage + @flush_frames_done).clamp(0, TOTAL_STEP_UNITS)
    @progress = (done_units.to_f32 / TOTAL_STEP_UNITS.to_f32).clamp(0.0_f32, 1.0_f32)
    desc_idx = @current_stage.clamp(0, STAGE_DESCRIPTIONS.size - 1)
    @current_status_text = STAGE_DESCRIPTIONS[desc_idx] if @flush_frames_done == 0
  end

  private def record_compiled_shader!(path : String) : Void
    @compiled_shader_paths << path unless @compiled_shader_paths.includes?(path)
  end

  private def record_stage_shaders_only!(stage : Int32) : Void
    case stage
    when 1  then record_compiled_shader!(Alchemy::ORB_BEAM_SHADER_PATH)
    when 2  then record_compiled_shader!(Alchemy::WORLD_SPRITE_SHADER_PATH); record_compiled_shader!(Alchemy::WORLD_GLASS_SHADER_PATH)
    when 3  then record_compiled_shader!(Alchemy::FLASK_SHADER_PATH)
    when 4  then record_compiled_shader!(Alchemy::DEMON_ORB_SHADER_PATH)
    when 5  then record_compiled_shader!(Alchemy::SOULANTERN_FIRE_SHADER_PATH)
    when 6  then record_compiled_shader!(Alchemy::POTION_VAPOR_SHADER_PATH)
    when 7  then record_compiled_shader!(Alchemy::MEADOW_GRASS_SHADER_PATH)
    when 8  then record_compiled_shader!(Alchemy::SPLASH_DECAL_SHADER_PATH)
    when 10 then record_compiled_shader!(Alchemy::PAGE_TURN_SHADER_PATH); record_compiled_shader!(Cutscene::EYE_OPEN_SHADER_PATH)
    end
  end

  private def execute_build_stage!(stage : Int32) : Void
    record_stage_shaders_only!(stage)
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    case stage
    when 1
      # Stage 1: Instantiate WorldScene (`main.tscn` + `start.tscn`) & PotionOrbBeam shader
      if cb = @world_prepare_callback
        @host_world_override = cb.call
      end
      s3d = ensure_warmup_stage_3d!
      return unless s3d
      if sh = load_shader_safe(Alchemy::ORB_BEAM_SHADER_PATH)
        beam_mi = Godot.create(Godot::MeshInstance3D)
        beam_mi.set_name("WarmupBeam")
        cyl = Godot::CylinderMesh.create
        cyl.top_radius = 0.16_f64
        cyl.bottom_radius = 0.16_f64
        cyl.height = 0.55_f64
        beam_mi.set_mesh(cyl)
        bmat = Godot::ShaderMaterial.create
        bmat.set_shader(sh)
        beam_mi.set_material_override(bmat)
        beam_mi.set_position(Vector3.new(-0.42_f32, 0.18_f32, 0.0_f32))
        s3d.add_child(beam_mi)
      end
    when 2
      # Stage 2: 3D Lit World Sprite (`world_item_sprite.gdshader`) & World Glass (`world_item_glass.gdshader`)
      s3d = ensure_warmup_stage_3d!
      return unless s3d
      sample_tex = WorldPotionomicon.load_book_texture ||
                   Alchemy::PlaceholderTextures.for_color("warmup_spr", Color.new(0.4_f32, 0.8_f32, 0.5_f32, 1.0_f32), 32)
      spr_opaque = Godot.create(Godot::Sprite3D)
      spr_opaque.set_name("WarmupWorldSprite")
      spr_opaque.set_texture(sample_tex) if sample_tex
      spr_opaque.call("set_pixel_size", 0.002_f64)
      Alchemy.apply_world_sprite_lighting!(spr_opaque, sample_tex, glass: false, billboard_mode: 2_i64)
      spr_opaque.set_position(Vector3.new(-0.26_f32, 0.16_f32, 0.0_f32))
      s3d.add_child(spr_opaque)

      spr_glass = Godot.create(Godot::Sprite3D)
      spr_glass.set_name("WarmupWorldGlass")
      spr_glass.set_texture(sample_tex) if sample_tex
      spr_glass.call("set_pixel_size", 0.002_f64)
      Alchemy.apply_world_sprite_lighting!(spr_glass, sample_tex, glass: true, billboard_mode: 2_i64)
      spr_glass.set_position(Vector3.new(-0.08_f32, 0.16_f32, 0.0_f32))
      s3d.add_child(spr_glass)
    when 3
      # Stage 3: 2D `potion_orb.gdshader` in both Orb (`use_orb_textures = true`) & Flask modes
      c2d = ensure_warmup_canvas_2d!
      return unless c2d
      if sh = load_shader_safe(Alchemy::FLASK_SHADER_PATH)
        orb_rect = Godot.create(Godot::ColorRect)
        orb_rect.set_name("WarmupPotionOrb2D")
        orb_rect.set_position(Vector2.new(16.0_f32, 16.0_f32))
        orb_rect.set_size(Vector2.new(96.0_f32, 96.0_f32))
        omat = Godot::ShaderMaterial.create
        omat.set_shader(sh)
        omat.call("set_shader_parameter", "use_orb_textures", true)
        omat.call("set_shader_parameter", "opaque_glass_body", true)
        omat.call("set_shader_parameter", "fill_amount", 0.55_f32)
        if lmask = Alchemy.load_texture_safe("res://textures/potion_orb/liquid_mask.png")
          omat.call("set_shader_parameter", "liquid_mask_tex", lmask)
        end
        if ftex = Alchemy.load_texture_safe("res://textures/potion_orb/potion_orb_face.png")
          omat.call("set_shader_parameter", "face_tex", ftex)
        end
        if etex = Alchemy.potion_orb_eye_texture(Alchemy::ORB_EYES_OPEN_PATHS[0])
          omat.call("set_shader_parameter", "eyes_tex", etex)
        end
        if gtex = Alchemy.load_texture_safe("res://textures/potion_orb/potion_orb_glass.png")
          omat.call("set_shader_parameter", "glass_tex", gtex)
        end
        orb_rect.set_material(omat)
        c2d.add_child(orb_rect)
      end

      if prof = FlaskList.load_master.resolve_profile("round_flask")
        st = Alchemy::PotionFlasks.build_liquid_state(Color.new(0.30_f32, 0.85_f32, 0.55_f32, 1.0_f32), 0.68_f32, 0.35_f32, prof)
        if fmat = Alchemy::PotionFlasks.build_shader_material(prof, st.snapshot, container_tilt: 0.0_f32, auto_slosh: 0.0_f32)
          flask_tex = Godot.create(Godot::TextureRect)
          flask_tex.set_name("WarmupFlask2D")
          flask_tex.set_position(Vector2.new(124.0_f32, 16.0_f32))
          flask_tex.set_size(Vector2.new(96.0_f32, 96.0_f32))
          if ft = prof.resolve_front_texture
            flask_tex.set_texture(ft)
          end
          flask_tex.set_material(fmat)
          c2d.add_child(flask_tex)
        end
      end
    when 4
      # Stage 4: 2D `demon_orb.gdshader` layered body + eyes shader
      c2d = ensure_warmup_canvas_2d!
      return unless c2d
      if sh = load_shader_safe(Alchemy::DEMON_ORB_SHADER_PATH)
        drect = Godot.create(Godot::TextureRect)
        drect.set_name("WarmupDemonOrb2D")
        drect.set_position(Vector2.new(232.0_f32, 16.0_f32))
        drect.set_size(Vector2.new(96.0_f32, 96.0_f32))
        dmat = Godot::ShaderMaterial.create
        dmat.set_shader(sh)
        if btex = Alchemy.demon_orb_body_texture(0)
          drect.set_texture(btex)
          dmat.call("set_shader_parameter", "body_tex", btex)
        end
        if etex = Alchemy.demon_orb_eyes_texture(0)
          dmat.call("set_shader_parameter", "eyes_tex", etex)
          dmat.call("set_shader_parameter", "has_eyes_tex", true)
        end
        dmat.call("set_shader_parameter", "voice_glow", 0.35_f32)
        dmat.call("set_shader_parameter", "ready_pulse", 0.45_f32)
        drect.set_material(dmat)
        c2d.add_child(drect)
      end
    when 5
      # Stage 5: Soulantern `fire.gdshader` (`PotionFirePatch`, silent) + `SpiderWeb` alpha-scissor material
      s3d = ensure_warmup_stage_3d!
      return unless s3d
      fire = Godot.create(PotionFirePatch)
      fire.set_name("WarmupSoulanternFire")
      fire.play_burn_sound = false
      fire.warmup_silent_mode = true
      fire.target_scale = 0.24_f32
      fire.burn_duration = 12.0_f32
      s3d.add_child(fire)
      fire.position = Vector3.new(0.14_f32, -0.10_f32, 0.0_f32)

      web_mi = Godot.create(Godot::MeshInstance3D)
      web_mi.set_name("WarmupCobwebMesh")
      web_mi.set_mesh(Alchemy.build_fallback_quad_mesh(0.18_f32, 0.18_f32))
      web_mi.set_material_override(Alchemy.build_web_material)
      web_mi.set_position(Vector3.new(0.36_f32, 0.16_f32, 0.0_f32))
      s3d.add_child(web_mi)
    when 6
      # Stage 6: `potion_vapor.gdshader` (`PotionVaporCloud` with crosses, eyes, stink & hot lines enabled silently)
      s3d = ensure_warmup_stage_3d!
      return unless s3d
      cloud = Godot.create(PotionVaporCloud)
      cloud.set_name("WarmupVaporCloud")
      cloud.warmup_silent_mode = true
      cloud.cloud_radius = 0.32_f32
      cloud.lifetime = 15.0_f32
      cloud.dual_color_mix = 0.65_f32
      cloud.has_healing_crosses = true
      cloud.has_dissolving_eyes = true
      cloud.has_stink_lines = true
      cloud.has_hot_lines = true
      s3d.add_child(cloud)
      cloud.position = Vector3.new(-0.32_f32, -0.14_f32, 0.0_f32)
      cloud.step_cloud!(0.20_f32)
    when 7
      # Stage 7: `meadow_grass.gdshader` (`MeadowGrassPatch` lit 3D grass blades)
      s3d = ensure_warmup_stage_3d!
      return unless s3d
      grass = Godot.create(MeadowGrassPatch)
      grass.set_name("WarmupMeadowGrass")
      grass.patch_radius = 0.24_f32
      grass.lifetime = 30.0_f32
      s3d.add_child(grass)
      grass.position = Vector3.new(0.0_f32, -0.22_f32, 0.0_f32)
      grass.step_grass!(0.15_f32)
    when 8
      # Stage 8: `potion_splash_decal.gdshader` projected onto an opaque depth receiver quad
      # so the main viewport's `hint_depth_texture` copy pipeline & Reverse-Z decal compile!
      s3d = ensure_warmup_stage_3d!
      return unless s3d
      receiver = Godot.create(Godot::MeshInstance3D)
      receiver.set_name("WarmupDepthReceiver")
      rbox = Godot::BoxMesh.create
      rbox.size = Vector3.new(0.45_f32, 0.45_f32, 0.06_f32)
      receiver.set_mesh(rbox)
      rmat = Godot::StandardMaterial3D.create
      rmat.set("albedo_color", Color.new(0.35_f32, 0.33_f32, 0.30_f32, 1.0_f32))
      receiver.set_material_override(rmat)
      receiver.set_position(Vector3.new(0.34_f32, -0.16_f32, -0.04_f32))
      s3d.add_child(receiver)

      Alchemy.spawn_potion_splash_decal!(
        parent: receiver,
        contact_pos: receiver.global_position + Vector3.new(0.0_f32, 0.0_f32, 0.03_f32),
        contact_normal: Vector3::BACK,
        color: Color.new(0.24_f32, 0.86_f32, 0.62_f32, 1.0_f32),
        viscosity: 0.38_f32,
        fill_delta: 0.16_f32,
        impact_speed: 6.0_f32,
        lifetime: 20.0_f32
      )
    when 9
      # Stage 9: `ExplosionVfx` (`explode.png` + `BlastFlash`), `SunshineFlashVfx`, and vine textures
      s3d = ensure_warmup_stage_3d!
      return unless s3d
      exp = Godot.create(ExplosionVfx)
      exp.set_name("WarmupExplosionVfx")
      exp.max_world_diameter = 0.30_f32
      exp.duration = 12.0_f32
      s3d.add_child(exp)
      exp.position = Vector3.new(-0.08_f32, -0.14_f32, 0.0_f32)

      0.upto(2) do |vstage|
        if vtex = Alchemy.load_default_vine_texture(vstage)
          vs = Godot.create(Godot::Sprite3D)
          vs.set_name("WarmupVine_#{vstage}")
          vs.set_texture(vtex)
          vs.call("set_pixel_size", 0.001_f64)
          Alchemy.apply_world_sprite_lighting!(vs, vtex, glass: false, billboard_mode: 2_i64)
          vs.set_position(Vector3.new(-0.38_f32 + vstage.to_f32 * 0.08_f32, 0.0_f32, 0.0_f32))
          s3d.add_child(vs)
        end
      end
    when 10
      # Stage 10: `page_turn.gdshader` deformable 2D mesh & `eye_open.gdshader` eyelid shader
      c2d = ensure_warmup_canvas_2d!
      return unless c2d
      if psh = load_shader_safe(Alchemy::PAGE_TURN_SHADER_PATH)
        pmi = Godot.create(Godot::MeshInstance2D)
        pmi.set_name("WarmupPageTurnMesh2D")
        q2d = Godot::QuadMesh.create
        q2d.size = Vector2.new(96.0_f32, 128.0_f32)
        pmi.set_mesh(q2d)
        pmi.set_position(Vector2.new(392.0_f32, 80.0_f32))
        pmat = Godot::ShaderMaterial.create
        pmat.set_shader(psh)
        if ptex = WorldPotionomicon.load_book_texture
          pmat.call("set_shader_parameter", "front_tex", ptex)
          pmat.call("set_shader_parameter", "back_tex", ptex)
        end
        pmat.call("set_shader_parameter", "turn_progress", 0.35_f32)
        pmi.set_material(pmat)
        c2d.add_child(pmi)
      end

      if esh = load_shader_safe(Cutscene::EYE_OPEN_SHADER_PATH)
        erect = Godot.create(Godot::ColorRect)
        erect.set_name("WarmupEyeOpen2D")
        erect.set_position(Vector2.new(460.0_f32, 16.0_f32))
        erect.set_size(Vector2.new(96.0_f32, 96.0_f32))
        emat = Godot::ShaderMaterial.create
        emat.set_shader(esh)
        emat.call("set_shader_parameter", "openness", 0.45_f32)
        erect.set_material(emat)
        c2d.add_child(erect)
      end
    end
  end

  private def load_shader_safe(res_path : String) : Godot::Shader?
    return nil unless Godot::Bridge.init_done?
    return nil unless Godot::ResourceLoader.exists(res_path)
    sh = Godot::ResourceLoader.load(res_path).godot_as?(Godot::Shader)
    (sh && !sh.pointer.null? && sh.alive?) ? sh : nil
  end

  private def resolve_3d_host : Godot::Node3D?
    if (ov = @host_world_override) && !ov.pointer.null? && ov.alive?
      if n3 = ov.godot_as?(Godot::Node3D)
        return n3
      end
    end
    if !@pointer.null? && alive?
      if (p = get_parent) && !p.pointer.null? && p.alive?
        if (ws = p.get_node_or_null("WorldScene")) && !ws.pointer.null? && ws.alive?
          if wn3 = ws.godot_as?(Godot::Node3D)
            return wn3
          end
        end
        if pn3 = p.godot_as?(Godot::Node3D)
          return pn3
        end
      end
    end
    nil
  end

  private def ensure_warmup_stage_3d! : Godot::Node3D?
    if (existing = @warmup_stage_3d) && !existing.pointer.null? && existing.alive?
      return existing
    end
    host = resolve_3d_host
    return nil unless host

    stage = Godot.create(Godot::Node3D)
    stage.set_name("__ShaderWarmupStage3D")
    host.add_child(stage)

    # Dedicated local point light so both lit (`world_item_sprite`, `meadow_grass`, `potion_splash_decal`)
    # and unshaded shaders compile their light-interaction variants immediately.
    omni = Godot.create(Godot::OmniLight3D)
    omni.set_name("WarmupOmniLight")
    omni.set("light_color", Color.new(1.0_f32, 0.90_f32, 0.72_f32, 1.0_f32))
    omni.set("omni_range", 4.5_f64)
    omni.set("light_energy", 1.8_f64)
    omni.set_position(Vector3.new(0.0_f32, 0.35_f32, 0.45_f32))
    stage.add_child(omni)

    @warmup_stage_3d = stage
    sync_warmup_3d_to_active_camera!
    stage
  end

  # Locks `__ShaderWarmupStage3D` `1.85m` directly in front of the active `Camera3D`
  # so zero warmup meshes are frustum-culled while remaining invisible behind our opaque `layer = 90` UI.
  private def sync_warmup_3d_to_active_camera! : Void
    stage = @warmup_stage_3d
    return unless stage && !stage.pointer.null? && stage.alive? && stage.is_inside_tree

    cam : Godot::Camera3D? = nil
    if (vp = stage.get_viewport) && !vp.pointer.null? && vp.alive?
      c = vp.get_camera_3d
      cam = c if !c.pointer.null? && c.alive?
    end
    if cam.nil?
      if (fb = @fallback_camera_3d) && !fb.pointer.null? && fb.alive?
        cam = fb
      else
        created_cam = Godot.create(Godot::Camera3D)
        created_cam.set_name("WarmupFallbackCamera3D")
        stage.get_parent.try { |par| par.add_child(created_cam) if !par.pointer.null? && par.alive? }
        created_cam.global_position = Vector3.new(0.0_f32, 2.0_f32, 0.0_f32)
        created_cam.make_current if created_cam.is_inside_tree
        @fallback_camera_3d = created_cam
        cam = created_cam
      end
    end

    if (c = cam) && !c.pointer.null? && c.alive? && c.is_inside_tree
      cxf = c.global_transform
      fwd = (cxf.basis * Vector3::FORWARD).normalized
      stage.global_transform = Transform3D.new(cxf.basis, cxf.origin + fwd * 1.85_f32)
    end
  end

  private def ensure_warmup_canvas_2d! : Godot::Control?
    if (existing = @warmup_canvas_2d) && !existing.pointer.null? && existing.alive?
      return existing
    end
    return nil if @pointer.null? || !alive?
    build_loading_ui! if @ui_root.nil?

    c2d = Godot.create(Godot::Control)
    c2d.set_name("__ShaderWarmupCanvas2D")
    c2d.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    c2d.set_position(Vector2.zero)
    c2d.set_size(Vector2.new(640.0_f32, 240.0_f32))
    add_child(c2d)
    # Move to child index 0 so it renders BEFORE (behind) the opaque `@ui_root` backdrop!
    move_child(c2d, 0_i64)
    @warmup_canvas_2d = c2d
    c2d
  end

  def cleanup_warmup_nodes! : Void
    if (s3d = @warmup_stage_3d)
      @warmup_stage_3d = nil
      if !s3d.pointer.null? && s3d.alive?
        s3d.get_parent.try { |p| p.remove_child(s3d) if !p.pointer.null? && p.alive? }
        s3d.free
      end
    end
    if (fb_cam = @fallback_camera_3d)
      @fallback_camera_3d = nil
      if !fb_cam.pointer.null? && fb_cam.alive?
        fb_cam.get_parent.try { |p| p.remove_child(fb_cam) if !p.pointer.null? && p.alive? }
        fb_cam.free
      end
    end
    if (c2d = @warmup_canvas_2d)
      @warmup_canvas_2d = nil
      if !c2d.pointer.null? && c2d.alive?
        c2d.get_parent.try { |p| p.remove_child(c2d) if !p.pointer.null? && p.alive? }
        c2d.free
      end
    end
  end

  private def build_loading_ui! : Void
    return if @pointer.null? || !alive? || !@ui_root.nil?

    root = Godot.create(Godot::Control)
    root.set_name("LoadingScreenRoot")
    root.set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    root.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterStop)
    if f = GameSettings.game_font
      thm = Godot.create(Godot::Theme)
      thm.set_default_font(f)
      root.set_theme(thm)
    end
    add_child(root)
    @ui_root = root

    # Full-screen opaque backdrop matching the minimalist white/black Main Menu aesthetic with crisp framed card
    bd = Godot.create(Godot::ColorRect)
    bd.set_name("LoadingBackdrop")
    bd.set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    bd.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterStop)
    bd.set_color(Color.new(0.05_f32, 0.05_f32, 0.08_f32, 1.0_f32))
    root.add_child(bd)
    @backdrop = bd

    center = Godot.create(Godot::CenterContainer)
    center.set_name("LoadingCenter")
    center.set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
    center.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    root.add_child(center)

    card = Godot.create(Godot::PanelContainer)
    card.set_name("LoadingCard")
    card.set_custom_minimum_size(Vector2.new(460.0_f32, 152.0_f32))
    card.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    sb = Godot.create(Godot::StyleBoxFlat)
    sb.set_bg_color(Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32))
    sb.set_border_color(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32))
    sb.set_border_width_all(2_i64)
    sb.set_border_width(Godot::Side::Left, 5_i64)
    sb.set_content_margin(Godot::Side::Left, 28.0_f64)
    sb.set_content_margin(Godot::Side::Right, 28.0_f64)
    sb.set_content_margin(Godot::Side::Top, 22.0_f64)
    sb.set_content_margin(Godot::Side::Bottom, 22.0_f64)
    card.add_theme_stylebox_override("panel", sb)
    center.add_child(card)

    vbox = Godot.create(Godot::VBoxContainer)
    vbox.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    vbox.add_theme_constant_override("separation", 12_i64)
    card.add_child(vbox)

    hdr_row = Godot.create(Godot::HBoxContainer)
    hdr_row.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    vbox.add_child(hdr_row)

    title = Godot.create(Godot::Label)
    title.set_name("LoadingTitleLabel")
    title.set_text("PREPARING THE SPIRE")
    title.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    title.add_theme_font_size_override("font_size", 20_i64)
    title.add_theme_color_override("font_color", Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32))
    hdr_row.add_child(title)
    @title_label = title

    pct = Godot.create(Godot::Label)
    pct.set_name("LoadingPercentLabel")
    pct.set_text("0%")
    pct.set_horizontal_alignment(Godot::HorizontalAlignment::Right)
    pct.add_theme_font_size_override("font_size", 18_i64)
    pct.add_theme_color_override("font_color", Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32))
    hdr_row.add_child(pct)
    @percent_label = pct

    bar_outer = Godot.create(Godot::ColorRect)
    bar_outer.set_name("LoadingBarOuter")
    bar_outer.set_custom_minimum_size(Vector2.new(404.0_f32, 14.0_f32))
    bar_outer.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    bar_outer.set_color(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32))
    vbox.add_child(bar_outer)

    bar_inner = Godot.create(Godot::ColorRect)
    bar_inner.set_name("LoadingBarInner")
    bar_inner.set_position(Vector2.new(2.0_f32, 2.0_f32))
    bar_inner.set_size(Vector2.new(400.0_f32, 10.0_f32))
    bar_inner.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    bar_inner.set_color(Color.new(0.92_f32, 0.92_f32, 0.92_f32, 1.0_f32))
    bar_outer.add_child(bar_inner)
    @bar_bg = bar_inner

    fill = Godot.create(Godot::ColorRect)
    fill.set_name("LoadingBarFill")
    fill.set_position(Vector2.new(2.0_f32, 2.0_f32))
    fill.set_size(Vector2.new(0.0_f32, 10.0_f32))
    fill.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    fill.set_color(Color.new(0.0_f32, 0.0_f32, 0.0_f32, 1.0_f32))
    bar_outer.add_child(fill)
    @bar_fill = fill

    status = Godot.create(Godot::Label)
    status.set_name("LoadingStatusLabel")
    status.set_text(@current_status_text)
    status.add_theme_font_size_override("font_size", 14_i64)
    status.add_theme_color_override("font_color", Color.new(0.28_f32, 0.28_f32, 0.28_f32, 1.0_f32))
    vbox.add_child(status)
    @status_label = status
  end

  private def sync_loading_ui! : Void
    return if @pointer.null? || !alive?
    build_loading_ui! if @ui_root.nil?
    return unless (root = @ui_root) && !root.pointer.null? && root.alive?

    alpha = (@fading_out ? @fade_alpha : 1.0_f32).clamp(0.0_f32, 1.0_f32)
    root.set_modulate(Color.new(1.0_f32, 1.0_f32, 1.0_f32, alpha))
    block_mouse = @warmup_running && !@fading_out
    root.set_mouse_filter(block_mouse ? Godot::Control::MouseFilter::MouseFilterStop : Godot::Control::MouseFilter::MouseFilterIgnore)
    if (bd = @backdrop) && !bd.pointer.null? && bd.alive?
      bd.set_mouse_filter(block_mouse ? Godot::Control::MouseFilter::MouseFilterStop : Godot::Control::MouseFilter::MouseFilterIgnore)
    end

    pct_int = (@progress * 100.0_f32).round.to_i32.clamp(0, 100)
    if (pl = @percent_label) && !pl.pointer.null? && pl.alive?
      pl.set_text("#{pct_int}%")
    end
    if (sl = @status_label) && !sl.pointer.null? && sl.alive?
      sl.set_text(@current_status_text)
    end
    if (bf = @bar_fill) && !bf.pointer.null? && bf.alive?
      bf.set_size(Vector2.new(400.0_f32 * @progress.clamp(0.0_f32, 1.0_f32), 10.0_f32))
    end
  end
end
