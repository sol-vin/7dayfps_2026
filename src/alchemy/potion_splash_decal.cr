# ==============================================================================
# PotionSplashDecal — Procedural 3D `ShaderMaterial` Liquid Splash Volume Decal
# ==============================================================================
# Projects procedural 2D liquid SDFs (central splat, radial splash rays, flying
# satellite droplets, and gravity-driven wall drips) onto arbitrary 3D world
# geometry using Godot 4.8's Reverse-Z depth buffer (`potion_splash_decal.gdshader`)
# with wet meniscus PBR normals that respond naturally to 3D `Light3D` lighting.

module Alchemy
  SPLASH_DECAL_SHADER_PATH = "res://shaders/potion_splash_decal.gdshader"
  MAX_ACTIVE_SPLASH_DECALS = 48_i32

  @@splash_box_mesh : Godot::BoxMesh? = nil
  @@splash_shader : Godot::Shader? = nil
  @@active_splash_decals = [] of PotionSplashDecal
  @@splash_seed_counter : Int32 = 1
  @@splash_hook_registered : Bool = false

  private def self.ensure_splash_shutdown_hook! : Void
    return if @@splash_hook_registered
    @@splash_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@splash_box_mesh = nil
      @@splash_shader = nil
      @@active_splash_decals.clear
    end
  end

  def self.shared_splash_box_mesh : Godot::BoxMesh?
    return nil unless Godot::Bridge.init_done?
    ensure_splash_shutdown_hook!
    if (m = @@splash_box_mesh) && !m.pointer.null? && m.alive?
      return m
    end
    box = Godot::BoxMesh.create
    return nil if box.pointer.null?
    box.size = Godot::Vector3.new(1.0_f32, 1.0_f32, 1.0_f32)
    @@splash_box_mesh = box
    box
  end

  def self.shared_splash_decal_shader : Godot::Shader?
    return nil unless Godot::Bridge.init_done?
    ensure_splash_shutdown_hook!
    if (sh = @@splash_shader) && !sh.pointer.null? && sh.alive?
      return sh
    end
    return nil unless Godot::ResourceLoader.exists(SPLASH_DECAL_SHADER_PATH)
    loaded = Godot::ResourceLoader.load(SPLASH_DECAL_SHADER_PATH).godot_as?(Godot::Shader)
    if loaded && !loaded.pointer.null? && loaded.alive?
      @@splash_shader = loaded
      return loaded
    end
    nil
  end

  def self.next_splash_seed : Float32
    s = @@splash_seed_counter
    @@splash_seed_counter = (s % 4096) + 1
    s.to_f32 * 1.618034_f32
  end

  def self.active_splash_decal_count : Int32
    @@active_splash_decals.reject! { |d| d.pointer.null? || !d.alive? || d.finished? }
    @@active_splash_decals.size
  end

  def self.spawn_potion_splash_decal!(
    parent : Godot::Node,
    contact_pos : Godot::Vector3,
    contact_normal : Godot::Vector3,
    color : Godot::Color,
    viscosity : Float32 = 0.36_f32,
    fill_delta : Float32 = 0.20_f32,
    impact_speed : Float32 = 8.0_f32,
    incoming_velocity : Godot::Vector3 = Godot::Vector3.zero,
    ingredient_id : String = "",
    lifetime : Float32 = PotionSplashDecal::DEFAULT_LIFETIME_SECONDS,
    fade_duration : Float32 = PotionSplashDecal::DEFAULT_FADE_DURATION_SECONDS,
  ) : PotionSplashDecal?
    return nil unless Godot::Bridge.init_done? && !parent.pointer.null? && parent.alive?
    ensure_splash_shutdown_hook!

    @@active_splash_decals.reject! { |d| d.pointer.null? || !d.alive? || d.finished? }
    while @@active_splash_decals.size >= MAX_ACTIVE_SPLASH_DECALS
      oldest = @@active_splash_decals.shift
      if !oldest.pointer.null? && oldest.alive?
        oldest.queue_free
      end
    end

    decal = Godot.create(PotionSplashDecal)
    return nil if decal.pointer.null?

    clean_id = ingredient_id.strip
    decal.set_name(clean_id.empty? ? "PotionSplashDecal" : "Splash_#{clean_id}")
    decal.ingredient_id = clean_id
    decal.liquid_color = color
    decal.viscosity = viscosity.clamp(0.0_f32, 1.0_f32)
    decal.splash_seed = next_splash_seed
    decal.lifetime = lifetime
    decal.fade_duration = fade_duration

    # Scale splash radius organically with potion volume (`fill_delta`) and impact speed
    vol_boost = ((fill_delta.clamp(0.10_f32, 0.45_f32) - 0.18_f32) * 0.95_f32).clamp(-0.08_f32, 0.26_f32)
    spd_boost = ((impact_speed.clamp(5.0_f32, 18.0_f32) - 6.2_f32) * 0.024_f32).clamp(0.0_f32, 0.28_f32)
    decal.splash_radius = (0.64_f32 + vol_boost + spd_boost).clamp(0.42_f32, 1.25_f32)
    decal.drip_length = (0.28_f32 + (1.0_f32 - decal.viscosity) * 0.20_f32).clamp(0.12_f32, 0.65_f32)

    parent.add_child(decal)
    decal.align_to_surface!(contact_pos, contact_normal, incoming_velocity)
    decal.begin_impact_animation!
    @@active_splash_decals << decal
    decal
  end
end

@[Tool]
node PotionSplashDecal < MeshInstance3D do
  DEFAULT_LIFETIME_SECONDS      = 60.0_f32
  DEFAULT_FADE_DURATION_SECONDS =  5.0_f32

  @[Export]
  property ingredient_id : String = ""

  @[Export]
  property liquid_color : Color = Color.new(0.22_f32, 0.88_f32, 0.62_f32, 1.0_f32)

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property viscosity : Float32 = 0.36_f32

  @[Export(range: 0.20_f32..3.0_f32, step: 0.02_f32)]
  property splash_radius : Float32 = 0.68_f32

  @[Export(range: 0.08_f32..1.20_f32, step: 0.02_f32)]
  property projection_depth : Float32 = 0.34_f32

  @[Export]
  property splash_seed : Float32 = 1.0_f32

  @[Export(range: 0.0_f32..0.85_f32, step: 0.01_f32)]
  property drip_length : Float32 = 0.32_f32

  # Full-opacity lifetime in seconds before the splatter begins fading out (`0.0` = permanent).
  @[Export(range: 0.0_f32..300.0_f32, step: 0.5_f32)]
  property lifetime : Float32 = DEFAULT_LIFETIME_SECONDS

  # Duration in seconds over which the splatter slowly fades away after `lifetime` elapses.
  @[Export(range: 0.0_f32..30.0_f32, step: 0.25_f32)]
  property fade_duration : Float32 = DEFAULT_FADE_DURATION_SECONDS

  def total_duration : Float32
    return 0.0_f32 if @lifetime <= 0.0_f32
    @lifetime + Math.max(@fade_duration, 0.0_f32)
  end

  getter wall_steepness : Float32 = 0.0_f32
  getter impact_stretch : Vector2 = Vector2.new(1.0_f32, 1.0_f32)
  getter splash_expand : Float32 = 1.0_f32
  getter drip_progress : Float32 = 1.0_f32
  getter fade_alpha : Float32 = 1.0_f32
  getter elapsed : Float32 = 0.0_f32
  getter? finished : Bool = false

  @shader_mat : Godot::ShaderMaterial? = nil
  @animating_impact : Bool = false
  @last_editor_sig : UInt64 = 0_u64

  def splash_shader_material : Godot::ShaderMaterial?
    @shader_mat
  end

  # Builds a right-handed orthonormal decal basis where:
  # - `+Y` = outward `surface_normal`
  # - `+Z` = projected world `DOWN` on sloped/vertical walls (so shader drips run straight down),
  #          or tangential `incoming_velocity` on horizontal floors/ceilings.
  def self.build_surface_basis(
    surface_normal : Vector3,
    incoming_velocity : Vector3 = Vector3.zero,
    fallback_angle : Float32 = 0.0_f32,
  ) : NamedTuple(basis: Basis, wall_steepness: Float32, impact_stretch: Vector2)
    up_n = surface_normal.length_squared > 0.0001_f32 ? surface_normal.normalized : Vector3::UP

    proj_down = Vector3::DOWN - up_n * Vector3::DOWN.dot(up_n)
    down_len = proj_down.length
    steepness = down_len.clamp(0.0_f32, 1.0_f32)

    z_axis : Vector3
    stretch = Vector2.new(1.0_f32, 1.0_f32)

    if down_len > 0.12_f32
      z_axis = proj_down / down_len
      tang_v = incoming_velocity - up_n * incoming_velocity.dot(up_n)
      if tang_v.length_squared > 1.0_f32
        down_comp = tang_v.dot(z_axis).abs
        side_comp = (tang_v - z_axis * tang_v.dot(z_axis)).length
        sx = (1.0_f32 + (side_comp * 0.025_f32)).clamp(0.88_f32, 1.24_f32)
        sy = (1.0_f32 + (down_comp * 0.022_f32)).clamp(0.90_f32, 1.26_f32)
        stretch = Vector2.new(sx, sy)
      end
    else
      steepness = 0.0_f32
      tang_v = incoming_velocity - up_n * incoming_velocity.dot(up_n)
      t_len = tang_v.length
      if t_len > 0.25_f32
        z_axis = tang_v / t_len
        elong = (1.0_f32 + (t_len * 0.032_f32)).clamp(1.0_f32, 1.34_f32)
        stretch = Vector2.new(1.0_f32 / Math.sqrt(elong).to_f32, elong)
      else
        cand = Vector3.new(Math.cos(fallback_angle).to_f32, 0.0_f32, Math.sin(fallback_angle).to_f32)
        proj_c = cand - up_n * cand.dot(up_n)
        if proj_c.length_squared > 0.001_f32
          z_axis = proj_c.normalized
        else
          alt = up_n.x.abs < 0.9_f32 ? Vector3::RIGHT : Vector3::FORWARD
          z_axis = (alt - up_n * alt.dot(up_n)).normalized
        end
      end
    end

    x_raw = up_n.cross(z_axis)
    x_axis = x_raw.length_squared > 0.0001_f32 ? x_raw.normalized : Vector3::RIGHT
    z_clean = x_axis.cross(up_n).normalized

    {
      basis:          Basis.from_axes(x_axis, up_n, z_clean),
      wall_steepness: steepness,
      impact_stretch: stretch,
    }
  end

  def _ready : Void
    rebuild_decal_visuals!
    if !@pointer.null? && alive?
      need_tick = Godot.editor_hint? || @animating_impact || @lifetime > 0.0_f32
      set_process(need_tick)
    end
  end

  def align_to_surface!(
    contact_pos : Vector3,
    contact_normal : Vector3,
    incoming_velocity : Vector3 = Vector3.zero,
  ) : self
    aligned = PotionSplashDecal.build_surface_basis(contact_normal, incoming_velocity, @splash_seed)
    @wall_steepness = aligned[:wall_steepness]
    @impact_stretch = aligned[:impact_stretch]

    diam = Math.max(@splash_radius * 2.0_f32, 0.20_f32)
    depth = Math.max(@projection_depth, 0.08_f32)
    b = aligned[:basis]
    scaled_basis = Basis.from_axes(
      b.col_x * diam,
      b.col_y * depth,
      b.col_z * diam
    )

    if !@pointer.null? && alive?
      # Nudge origin 1cm into the room so symmetric projection box spans generously across uneven brushes
      origin = contact_pos + b.col_y * 0.01_f32
      xf = Transform3D.new(scaled_basis, origin)
      if is_inside_tree
        self.global_transform = xf
      else
        self.transform = xf
      end
      rebuild_decal_visuals!
    end
    self
  end

  def begin_impact_animation! : self
    @elapsed = 0.0_f32
    @finished = false
    @animating_impact = true
    @splash_expand = 0.34_f32
    @drip_progress = 0.0_f32
    @fade_alpha = 1.0_f32
    sync_shader_uniforms!
    if !@pointer.null? && alive?
      set_process(true)
    end
    self
  end

  def drip_settle_duration : Float32
    0.58_f32 + @viscosity.clamp(0.0_f32, 1.0_f32) * 0.55_f32
  end

  def step_decal!(dt : Float32) : Bool
    return true if @finished
    return false if dt <= 0.0_f32

    @elapsed += dt
    was_animating = @animating_impact
    prev_fade = @fade_alpha

    if @animating_impact
      burst_t = (@elapsed / 0.085_f32).clamp(0.0_f32, 1.0_f32)
      @splash_expand = 0.34_f32 + 0.66_f32 * (1.0_f32 - (1.0_f32 - burst_t) * (1.0_f32 - burst_t))

      settle_dur = Math.max(drip_settle_duration, 0.15_f32)
      drip_t = (@elapsed / settle_dur).clamp(0.0_f32, 1.0_f32)
      inv_d = 1.0_f32 - drip_t
      @drip_progress = 1.0_f32 - (inv_d * inv_d * inv_d)

      if burst_t >= 1.0_f32 && drip_t >= 1.0_f32
        @splash_expand = 1.0_f32
        @drip_progress = 1.0_f32
        @animating_impact = false
      end
    end

    if @lifetime > 0.0_f32
      if @elapsed <= @lifetime
        @fade_alpha = 1.0_f32
      else
        eff_fade = Math.max(@fade_duration, 0.0_f32)
        fade_elapsed = @elapsed - @lifetime
        if eff_fade <= 0.001_f32 || fade_elapsed >= eff_fade
          @fade_alpha = 0.0_f32
          @finished = true
          if was_animating
            sync_shader_uniforms!
          else
            sync_fade_alpha_uniform!
          end
          return true
        else
          t = (fade_elapsed / eff_fade).clamp(0.0_f32, 1.0_f32)
          # Smooth C1 ease-in-out fade over `fade_duration` seconds
          @fade_alpha = (1.0_f32 - t * t * (3.0_f32 - 2.0_f32 * t)).clamp(0.0_f32, 1.0_f32)
        end
      end
    else
      @fade_alpha = 1.0_f32
    end

    if was_animating
      sync_shader_uniforms!
    elsif (@fade_alpha - prev_fade).abs > 0.00001_f32
      sync_fade_alpha_uniform!
    end
    false
  end

  def _process(delta : Float64) : Void
    return if @pointer.null? || !alive?
    if Godot.editor_hint?
      sig = compute_editor_signature
      if sig != @last_editor_sig
        @last_editor_sig = sig
        rebuild_decal_visuals!
      end
      return
    end

    done = step_decal!(delta.to_f32)
    if done
      set_process(false)
      queue_free
    elsif !@animating_impact && @lifetime <= 0.0_f32
      set_process(false)
    end
  end

  def rebuild_decal_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    if box = Alchemy.shared_splash_box_mesh
      set_mesh(box)
    end
    set_cast_shadows_setting(Godot::GeometryInstance3D::ShadowCastingSetting::ShadowCastingSettingOff)

    mat = @shader_mat
    if mat.nil? || mat.not_nil!.pointer.null? || !mat.not_nil!.alive?
      if sh = Alchemy.shared_splash_decal_shader
        created = Godot::ShaderMaterial.create
        if !created.pointer.null?
          created.set_shader(sh)
          mat = created
          @shader_mat = created
        end
      end
    end

    if (m = mat) && !m.pointer.null? && m.alive?
      set_material_override(m)
    end

    # When placed manually in the 3D Editor, derive `wall_steepness` from current +Y column axis
    if Godot.editor_hint?
      cur_up = (is_inside_tree ? global_transform.basis.col_y : transform.basis.col_y)
      if cur_up.length_squared > 0.0001_f32
        un = cur_up.normalized
        p_down = Vector3::DOWN - un * Vector3::DOWN.dot(un)
        @wall_steepness = p_down.length.clamp(0.0_f32, 1.0_f32)
      end
      diam = Math.max(@splash_radius * 2.0_f32, 0.20_f32)
      depth = Math.max(@projection_depth, 0.08_f32)
      cur_b = transform.basis
      ux = cur_b.col_x.length_squared > 0.0001_f32 ? cur_b.col_x.normalized : Vector3::RIGHT
      uy = cur_b.col_y.length_squared > 0.0001_f32 ? cur_b.col_y.normalized : Vector3::UP
      uz = cur_b.col_z.length_squared > 0.0001_f32 ? cur_b.col_z.normalized : Vector3::BACK
      self.transform = Transform3D.new(Basis.from_axes(ux * diam, uy * depth, uz * diam), transform.origin)
    end

    sync_shader_uniforms!
  end

  def sync_shader_uniforms! : Void
    mat = @shader_mat
    return unless mat && !mat.pointer.null? && mat.alive?

    core_rgba = CrShader::Liquid::RgbaColor.new(
      @liquid_color.r.to_f32.clamp(0.0_f32, 1.0_f32),
      @liquid_color.g.to_f32.clamp(0.0_f32, 1.0_f32),
      @liquid_color.b.to_f32.clamp(0.0_f32, 1.0_f32),
      1.0_f32
    )
    white_rgba = CrShader::Liquid::RgbaColor.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
    sh_rgba = CrShader::Liquid::RgbaColor.mix_oklab(core_rgba, white_rgba, 0.42_f32)
    shallow_col = Color.new(sh_rgba.r, sh_rgba.g, sh_rgba.b, 1.0_f32)

    lobe_cnt = 5.0_f32 + ((@splash_seed * 3.7_f32).abs % 5.0_f32).floor

    mat.call("set_shader_parameter", "liquid_color", @liquid_color)
    mat.call("set_shader_parameter", "shallow_color", shallow_col)
    mat.call("set_shader_parameter", "viscosity", @viscosity.clamp(0.0_f32, 1.0_f32))
    mat.call("set_shader_parameter", "splash_seed", @splash_seed)
    mat.call("set_shader_parameter", "splash_expand", @splash_expand)
    mat.call("set_shader_parameter", "lobe_count", lobe_cnt)
    mat.call("set_shader_parameter", "impact_stretch", @impact_stretch)
    mat.call("set_shader_parameter", "wall_steepness", @wall_steepness.clamp(0.0_f32, 1.0_f32))
    mat.call("set_shader_parameter", "drip_length", @drip_length.clamp(0.0_f32, 0.85_f32))
    mat.call("set_shader_parameter", "drip_progress", @drip_progress.clamp(0.0_f32, 1.0_f32))
    mat.call("set_shader_parameter", "fade_alpha", @fade_alpha.clamp(0.0_f32, 1.0_f32))
  end

  private def sync_fade_alpha_uniform! : Void
    mat = @shader_mat
    return unless mat && !mat.pointer.null? && mat.alive?
    mat.call("set_shader_parameter", "fade_alpha", @fade_alpha.clamp(0.0_f32, 1.0_f32))
  end

  private def compute_editor_signature : UInt64
    h = 14695981039346656037_u64
    {
      (@liquid_color.r.to_f32 * 1000).to_i64,
      (@liquid_color.g.to_f32 * 1000).to_i64,
      (@liquid_color.b.to_f32 * 1000).to_i64,
      (@viscosity * 1000).to_i64,
      (@splash_radius * 1000).to_i64,
      (@projection_depth * 1000).to_i64,
      (@splash_seed * 1000).to_i64,
      (@drip_length * 1000).to_i64,
    }.each do |v|
      h ^= v.to_u64!
      h &*= 1099511628211_u64
    end
    h
  end
end
