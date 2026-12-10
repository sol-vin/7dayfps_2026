# ==============================================================================
# PotionFlasks — Master Flask Registry (`FlaskDef` / `FlaskList`), 2-Layer
#                (`front.png` + `liquid_mask.png`) GPU Material & CPU Icons
# ==============================================================================
# Manages registered potion flask types (`res://resources/master_flasks.tres`)
# mirroring `IngredientDef` / `IngredientList`. Each flask requires only two
# textures (`front.png` and `liquid_mask.png` — no `back.png`) and renders with
# the same OKLab Beer-Lambert liquid, meniscus, top-cap, and glass-sheen stack
# as `PotionOrb`.

module Alchemy
  DEFAULT_FLASKS_PATH = "res://resources/master_flasks.tres"
  POTIONS_TEX_DIR     = "res://textures/potions"
  FLASK_SHADER_PATH   = "res://shaders/potion_orb.gdshader"

  def self.normalize_flask_id(raw : String) : String
    raw.strip.downcase.gsub(/['’]+/, "").gsub(/[^a-z0-9_]+/, "_").gsub(/^_+|_+$/, "")
  end

  # Maps legacy flask aliases (e.g. `"small_round_flask"`) to their canonical registered ID (`"round_flask"`).
  def self.canonical_flask_id(raw : String) : String
    clean = normalize_flask_id(raw)
    clean == "small_round_flask" ? "round_flask" : clean
  end

  def self.default_flask_front_path(flask_id : String) : String?
    clean = canonical_flask_id(flask_id)
    return nil if clean.empty?
    candidate = "#{POTIONS_TEX_DIR}/#{clean}/front.png"
    if Godot::Bridge.init_done?
      return candidate if Godot::ResourceLoader.exists(candidate) || Godot::FileAccess.file_exists(candidate)
    else
      return candidate if File.exists?(candidate.lchop("res://"))
    end
    nil
  end

  def self.default_flask_mask_path(flask_id : String) : String?
    clean = canonical_flask_id(flask_id)
    return nil if clean.empty?
    {
      "#{POTIONS_TEX_DIR}/#{clean}/liquid_mask.png",
      "#{POTIONS_TEX_DIR}/#{clean}/mask.png",
    }.each do |candidate|
      if Godot::Bridge.init_done?
        return candidate if Godot::ResourceLoader.exists(candidate) || Godot::FileAccess.file_exists(candidate)
      else
        return candidate if File.exists?(candidate.lchop("res://"))
      end
    end
    nil
  end

  # Pure-Crystal value mirror of a `FlaskDef` usable in both Godot runtime and
  # headless unit specs without requiring live `RefCounted` allocation.
  struct FlaskSpec
    property id : String
    property display_name : String
    property description : String
    property front_opacity : Float32
    property liquid_opacity : Float32
    property glass_opacity : Float32
    property auto_calibrate : Bool
    property cavity_center : Godot::Vector2
    property cavity_radius : Float32
    property cavity_half_width : Float32
    property icon_crop_x : Int32
    property icon_crop_y : Int32
    property icon_crop_size : Int32

    def initialize(
      @id : String,
      @display_name : String,
      @description : String = "",
      @front_opacity : Float32 = PotionFlasks::DEFAULT_FRONT_OPACITY,
      @liquid_opacity : Float32 = PotionFlasks::DEFAULT_LIQUID_OPACITY,
      @glass_opacity : Float32 = PotionFlasks::DEFAULT_GLASS_OPACITY,
      @auto_calibrate : Bool = true,
      @cavity_center : Godot::Vector2 = Godot::Vector2.new(0.50_f32, 0.54_f32),
      @cavity_radius : Float32 = 0.17_f32,
      @cavity_half_width : Float32 = 0.10_f32,
      @icon_crop_x : Int32 = 56,
      @icon_crop_y : Int32 = 64,
      @icon_crop_size : Int32 = 144,
    )
    end
  end

  struct FlaskProfile
    getter id : String
    getter display_name : String
    getter mask_path : String
    getter front_path : String
    getter front_texture : Godot::Texture2D?
    getter mask_texture : Godot::Texture2D?
    getter front_opacity : Float32
    getter liquid_opacity : Float32
    getter glass_opacity : Float32
    getter cavity_center : Godot::Vector2
    getter cavity_radius : Float32
    getter cavity_half_width : Float32
    getter icon_crop_x : Int32
    getter icon_crop_y : Int32
    getter icon_crop_size : Int32

    def initialize(
      @id : String,
      @cavity_center : Godot::Vector2,
      @cavity_radius : Float32,
      @cavity_half_width : Float32,
      @icon_crop_x : Int32 = 56,
      @icon_crop_y : Int32 = 64,
      @icon_crop_size : Int32 = 144,
      @display_name : String = "",
      @front_path : String = "",
      @mask_path : String = "",
      @front_texture : Godot::Texture2D? = nil,
      @mask_texture : Godot::Texture2D? = nil,
      @front_opacity : Float32 = PotionFlasks::DEFAULT_FRONT_OPACITY,
      @liquid_opacity : Float32 = PotionFlasks::DEFAULT_LIQUID_OPACITY,
      @glass_opacity : Float32 = PotionFlasks::DEFAULT_GLASS_OPACITY,
    )
      clean = Alchemy.normalize_flask_id(@id)
      @id = clean
      @display_name = clean if @display_name.empty?
      base = "#{POTIONS_TEX_DIR}/#{clean}"
      @front_path = "#{base}/front.png" if @front_path.empty?
      @mask_path = "#{base}/liquid_mask.png" if @mask_path.empty?
    end

    # Compatibility alias matching folder slug naming (`"test_tube"`, `"small_round_flask"`).
    def folder : String
      @id
    end

    def resolve_front_texture : Godot::Texture2D?
      if (ft = @front_texture) && !ft.pointer.null? && ft.alive?
        return ft
      end
      Alchemy.load_texture_safe(@front_path)
    end

    def resolve_mask_texture : Godot::Texture2D?
      if (mt = @mask_texture) && !mt.pointer.null? && mt.alive?
        return mt
      end
      Alchemy.load_texture_safe(@mask_path)
    end

    def cache_id : String
      ft_tok = if (ft = @front_texture) && !ft.pointer.null? && ft.alive?
                 p = ft.get_path
                 p.empty? ? "ptr#{ft.pointer.address}" : p
               else
                 @front_path
               end
      mt_tok = if (mt = @mask_texture) && !mt.pointer.null? && mt.alive?
                 p = mt.get_path
                 p.empty? ? "ptr#{mt.pointer.address}" : p
               else
                 @mask_path
               end
      fo = (@front_opacity * 100.0_f32).round.to_i32
      lo = (@liquid_opacity * 100.0_f32).round.to_i32
      go = (@glass_opacity * 100.0_f32).round.to_i32
      "#{@id}|#{ft_tok}|#{mt_tok}|#{fo}:#{lo}:#{go}"
    end
  end

  def self.starter_flask_specs : ::Array(FlaskSpec)
    [
      FlaskSpec.new(
        id: "test_tube",
        display_name: "Test Tube",
        description: "Slender cylindrical glass test tube with a rolled lip.",
        cavity_center: Godot::Vector2.new(0.486_f32, 0.521_f32),
        cavity_radius: 0.367_f32,
        cavity_half_width: 0.064_f32,
        icon_crop_x: 12,
        icon_crop_y: 12,
        icon_crop_size: 232
      ),
      FlaskSpec.new(
        id: "round_flask",
        display_name: "Round Flask",
        description: "Round-bottomed alchemical glass flask with a long slender neck.",
        cavity_center: Godot::Vector2.new(0.486_f32, 0.682_f32),
        cavity_radius: 0.201_f32,
        cavity_half_width: 0.232_f32,
        icon_crop_x: 12,
        icon_crop_y: 12,
        icon_crop_size: 232
      ),
      FlaskSpec.new(
        id: "beaker",
        display_name: "Beaker",
        description: "Wide-mouthed cylindrical alchemical glass beaker with a pouring spout.",
        cavity_center: Godot::Vector2.new(0.490_f32, 0.584_f32),
        cavity_radius: 0.273_f32,
        cavity_half_width: 0.256_f32,
        icon_crop_x: 16,
        icon_crop_y: 20,
        icon_crop_size: 224
      ),
      FlaskSpec.new(
        id: "triangle_flask",
        display_name: "Triangle Flask",
        description: "Conical Erlenmeyer alchemical glass flask with a narrow neck.",
        cavity_center: Godot::Vector2.new(0.506_f32, 0.695_f32),
        cavity_radius: 0.235_f32,
        cavity_half_width: 0.318_f32,
        icon_crop_x: 10,
        icon_crop_y: 10,
        icon_crop_size: 236
      ),
    ]
  end

  module PotionFlasks
    DEFAULT_BACK_OPACITY       = 0.00_f32
    DEFAULT_LIQUID_OPACITY     = 0.90_f32
    DEFAULT_FRONT_OPACITY      = 0.88_f32
    DEFAULT_EYES_OPACITY       = 0.00_f32
    DEFAULT_GLASS_OPACITY      = 0.24_f32
    DEFAULT_ABSORPTION_DENSITY = 0.85_f32
    DEFAULT_INNER_GLOW         = 0.32_f32
    DEFAULT_BUBBLE_AMOUNT      = 0.68_f32
    DEFAULT_FLASK_FILL         = 0.68_f32
    TARGET_ICON_SIZE           = 144_i32

    TEST_TUBE_PROFILE = FlaskProfile.new(
      id: "test_tube",
      display_name: "Test Tube",
      cavity_center: Godot::Vector2.new(0.486_f32, 0.521_f32),
      cavity_radius: 0.367_f32,
      cavity_half_width: 0.064_f32,
      icon_crop_x: 12,
      icon_crop_y: 12,
      icon_crop_size: 232
    )

    ROUND_FLASK_PROFILE = FlaskProfile.new(
      id: "round_flask",
      display_name: "Round Flask",
      cavity_center: Godot::Vector2.new(0.486_f32, 0.682_f32),
      cavity_radius: 0.201_f32,
      cavity_half_width: 0.232_f32,
      icon_crop_x: 12,
      icon_crop_y: 12,
      icon_crop_size: 232
    )

    SMALL_ROUND_FLASK_PROFILE = ROUND_FLASK_PROFILE

    BEAKER_PROFILE = FlaskProfile.new(
      id: "beaker",
      display_name: "Beaker",
      cavity_center: Godot::Vector2.new(0.490_f32, 0.584_f32),
      cavity_radius: 0.273_f32,
      cavity_half_width: 0.256_f32,
      icon_crop_x: 16,
      icon_crop_y: 20,
      icon_crop_size: 224
    )

    TRIANGLE_FLASK_PROFILE = FlaskProfile.new(
      id: "triangle_flask",
      display_name: "Triangle Flask",
      cavity_center: Godot::Vector2.new(0.506_f32, 0.695_f32),
      cavity_radius: 0.235_f32,
      cavity_half_width: 0.318_f32,
      icon_crop_x: 10,
      icon_crop_y: 10,
      icon_crop_size: 236
    )

    struct LayerBitmap
      getter width : Int32
      getter height : Int32
      getter pixels : Bytes

      def initialize(@width : Int32, @height : Int32, @pixels : Bytes)
      end

      @[AlwaysInline]
      def sample_rgba(x : Int32, y : Int32) : Tuple(Float32, Float32, Float32, Float32)
        cx = x.clamp(0, @width - 1)
        cy = y.clamp(0, @height - 1)
        idx = (cy * @width + cx) * 4
        {
          @pixels[idx].to_f32 * (1.0_f32 / 255.0_f32),
          @pixels[idx + 1].to_f32 * (1.0_f32 / 255.0_f32),
          @pixels[idx + 2].to_f32 * (1.0_f32 / 255.0_f32),
          @pixels[idx + 3].to_f32 * (1.0_f32 / 255.0_f32),
        }
      end

      @[AlwaysInline]
      def sample_rgba_uv(u : Float32, v : Float32) : Tuple(Float32, Float32, Float32, Float32)
        px = (u * @width.to_f32).floor.to_i32.clamp(0, @width - 1)
        py = (v * @height.to_f32).floor.to_i32.clamp(0, @height - 1)
        sample_rgba(px, py)
      end

      @[AlwaysInline]
      def sample_mask_uv(u : Float32, v : Float32) : Float32
        return 0.0_f32 if u < 0.0_f32 || u > 1.0_f32 || v < 0.0_f32 || v > 1.0_f32
        px = (u * @width.to_f32).floor.to_i32.clamp(0, @width - 1)
        py = (v * @height.to_f32).floor.to_i32.clamp(0, @height - 1)
        idx = (py * @width + px) * 4
        r = @pixels[idx].to_f32 * (1.0_f32 / 255.0_f32)
        a = @pixels[idx + 3].to_f32 * (1.0_f32 / 255.0_f32)
        Math.max(r, a)
      end
    end

    private record FlaskLayerSet, mask : LayerBitmap, front : LayerBitmap
    record CalibratedGeometry,
      cavity_center : Godot::Vector2,
      cavity_radius : Float32,
      cavity_half_width : Float32,
      icon_crop_x : Int32,
      icon_crop_y : Int32,
      icon_crop_size : Int32

    @@custom_profiles = Hash(String, FlaskProfile).new
    @@calibrated_cache = Hash(String, CalibratedGeometry).new
    @@layer_cache = Hash(String, FlaskLayerSet).new
    @@full_tex_cache = Hash(String, Godot::ImageTexture).new
    @@icon_tex_cache = Hash(String, Godot::ImageTexture).new
    @@hook_registered : Bool = false

    protected def self.ensure_shutdown_hook! : Void
      return if @@hook_registered
      @@hook_registered = true
      Godot::Bridge.register_shutdown_callback do
        @@custom_profiles.clear
        @@calibrated_cache.clear
        @@layer_cache.clear
        @@full_tex_cache.clear
        @@icon_tex_cache.clear
      end
    end

    def self.opacities_for(profile : FlaskProfile? = nil) : CrShader::Liquid::OrbLayerOpacities
      CrShader::Liquid::OrbLayerOpacities.new(
        back_opacity: DEFAULT_BACK_OPACITY,
        liquid_opacity: profile ? profile.liquid_opacity : DEFAULT_LIQUID_OPACITY,
        face_opacity: profile ? profile.front_opacity : DEFAULT_FRONT_OPACITY,
        eyes_opacity: DEFAULT_EYES_OPACITY,
        glass_opacity: profile ? profile.glass_opacity : DEFAULT_GLASS_OPACITY
      )
    end

    def self.default_opacities : CrShader::Liquid::OrbLayerOpacities
      opacities_for(nil)
    end

    def self.build_liquid_state(
      color : Godot::Color,
      fill_amount : Float32 = DEFAULT_FLASK_FILL,
      viscosity : Float32 = 0.36_f32,
      profile : FlaskProfile? = nil,
    ) : CrShader::Liquid::OrbLiquidState
      clamped_fill = fill_amount.clamp(0.10_f32, 0.95_f32)
      clamped_visc = viscosity.clamp(0.0_f32, 1.0_f32)
      rgba = CrShader::Liquid::RgbaColor.new(
        color.r.to_f32,
        color.g.to_f32,
        color.b.to_f32,
        1.0_f32
      )
      st = CrShader::Liquid::OrbLiquidState.new(
        fill_amount: clamped_fill,
        viscosity: clamped_visc,
        liquid_color: rgba,
        opacities: opacities_for(profile)
      )
      st.target_fill = clamped_fill
      st.target_viscosity = clamped_visc
      st.ingredient_color = rgba
      st.mix_progress = 0.0_f32
      st.swirl_strength = 0.25_f32
      st.mixing_active = false
      st
    end

    def self.calibrate_geometry(
      cache_key : String,
      mask_tex : Godot::Texture2D?,
      mask_path : String,
      front_tex : Godot::Texture2D?,
      front_path : String,
    ) : CalibratedGeometry?
      return nil unless Godot::Bridge.init_done?
      ensure_shutdown_hook!

      if cached = @@calibrated_cache[cache_key]?
        return cached
      end

      mask_bmp = load_layer_bitmap(mask_tex, mask_path)
      return nil unless mask_bmp

      w = mask_bmp.width
      h = mask_bmp.height
      min_x = w
      max_x = -1
      min_y = h
      max_y = -1
      h.times do |y|
        w.times do |x|
          r, _g, _b, a = mask_bmp.sample_rgba(x, y)
          if Math.max(r, a) >= 0.5_f32
            min_x = x if x < min_x
            max_x = x if x > max_x
            min_y = y if y < min_y
            max_y = y if y > max_y
          end
        end
      end

      return nil unless max_x >= min_x && max_y >= min_y

      cx = ((min_x + max_x + 1).to_f32 * 0.5_f32) / w.to_f32
      cy = ((min_y + max_y + 1).to_f32 * 0.5_f32) / h.to_f32
      hw = (((max_x - min_x + 1).to_f32 * 0.5_f32) / w.to_f32).clamp(0.02_f32, 0.46_f32)
      hh = ((max_y - min_y + 1).to_f32 * 0.5_f32) / h.to_f32
      rad = (hh / 1.08_f32).clamp(0.05_f32, 0.46_f32)

      vis_min_x = min_x
      vis_max_x = max_x
      vis_min_y = min_y
      vis_max_y = max_y
      if front_bmp = load_layer_bitmap(front_tex, front_path)
        front_bmp.height.times do |y|
          front_bmp.width.times do |x|
            _r, _g, _b, fa = front_bmp.sample_rgba(x, y)
            if fa > 0.06_f32
              vis_min_x = x if x < vis_min_x
              vis_max_x = x if x > vis_max_x
              vis_min_y = y if y < vis_min_y
              vis_max_y = y if y > vis_max_y
            end
          end
        end
      end

      span_px = Math.max(vis_max_x - vis_min_x + 1, vis_max_y - vis_min_y + 1)
      min_crop = Math.min(TARGET_ICON_SIZE, Math.min(w, h))
      crop_sz = Math.max((span_px.to_f32 * 1.25_f32).round.to_i32, min_crop).clamp(16, Math.min(w, h))
      vcx = (vis_min_x + vis_max_x) // 2
      vcy = (vis_min_y + vis_max_y) // 2
      crop_x = (vcx - crop_sz // 2).clamp(0, Math.max(0, w - crop_sz))
      crop_y = (vcy - crop_sz // 2).clamp(0, Math.max(0, h - crop_sz))

      geom = CalibratedGeometry.new(
        cavity_center: Godot::Vector2.new(cx, cy),
        cavity_radius: rad,
        cavity_half_width: hw,
        icon_crop_x: crop_x,
        icon_crop_y: crop_y,
        icon_crop_size: crop_sz
      )
      @@calibrated_cache[cache_key] = geom
      geom
    end

    def self.profile_for_folder(folder_name : String) : FlaskProfile?
      clean = Alchemy.canonical_flask_id(folder_name)
      return nil if clean.empty?
      case clean
      when "test_tube"      then return TEST_TUBE_PROFILE
      when "round_flask"    then return ROUND_FLASK_PROFILE
      when "beaker"         then return BEAKER_PROFILE
      when "triangle_flask" then return TRIANGLE_FLASK_PROFILE
      end

      if cached = @@custom_profiles[clean]?
        return cached
      end

      mask_path = Alchemy.default_flask_mask_path(clean) || "#{POTIONS_TEX_DIR}/#{clean}/liquid_mask.png"
      front_path = "#{POTIONS_TEX_DIR}/#{clean}/front.png"
      if geom = calibrate_geometry("folder:#{clean}", nil, mask_path, nil, front_path)
        prof = FlaskProfile.new(
          id: clean,
          display_name: clean.split('_').map(&.capitalize).join(' '),
          front_path: front_path,
          mask_path: mask_path,
          cavity_center: geom.cavity_center,
          cavity_radius: geom.cavity_radius,
          cavity_half_width: geom.cavity_half_width,
          icon_crop_x: geom.icon_crop_x,
          icon_crop_y: geom.icon_crop_y,
          icon_crop_size: geom.icon_crop_size
        )
        @@custom_profiles[clean] = prof
        return prof
      end

      nil
    end

    # Builds a live `ShaderMaterial` bound to `res://shaders/potion_orb.gdshader`
    # and the flask's 2-layer `front.png` + `liquid_mask.png` stack (no `back.png`).
    def self.build_shader_material(
      profile : FlaskProfile,
      snap : CrShader::Liquid::ShaderUniformSnapshot,
      container_tilt : Float32 = 0.0_f32,
      auto_slosh : Float32 = 0.0_f32,
    ) : Godot::ShaderMaterial?
      return nil unless Godot::Bridge.init_done?
      return nil unless Godot::ResourceLoader.exists(FLASK_SHADER_PATH)
      shader = Godot::ResourceLoader.load(FLASK_SHADER_PATH).godot_as?(Godot::Shader)
      return nil unless shader && !shader.pointer.null? && shader.alive?

      mat = Godot::ShaderMaterial.create
      return nil if mat.pointer.null?
      mat.set_shader(shader)
      configure_static_material!(mat, profile)
      sync_shader_material!(mat, profile, snap, container_tilt, auto_slosh)
      mat
    end

    def self.configure_static_material!(
      mat : Godot::ShaderMaterial,
      profile : FlaskProfile,
    ) : Void
      return if mat.pointer.null? || !mat.alive?
      mat.call("set_shader_parameter", "use_orb_textures", true)
      mat.call("set_shader_parameter", "use_mouth_cutout", false)
      mat.call("set_shader_parameter", "opaque_glass_body", false)
      mat.call("set_shader_parameter", "back_opacity", 0.0_f32)

      if mt = profile.resolve_mask_texture
        mat.call("set_shader_parameter", "liquid_mask_tex", mt)
      end
      if ft = profile.resolve_front_texture
        mat.call("set_shader_parameter", "face_tex", ft)
      end

      mat.call("set_shader_parameter", "cavity_center", profile.cavity_center)
      mat.call("set_shader_parameter", "cavity_radius", profile.cavity_radius)
      mat.call("set_shader_parameter", "cavity_half_width", profile.cavity_half_width)
      mat.call("set_shader_parameter", "absorption_density", DEFAULT_ABSORPTION_DENSITY)
      mat.call("set_shader_parameter", "inner_glow", DEFAULT_INNER_GLOW)
      mat.call("set_shader_parameter", "wave_frequency", 14.0_f32)
      mat.call("set_shader_parameter", "wave_amplitude", 0.014_f32)
      mat.call("set_shader_parameter", "perspective_tilt", 0.14_f32)
      mat.call("set_shader_parameter", "foam_color", Godot::Color.new(0.95_f32, 0.99_f32, 0.97_f32, 0.92_f32))
      mat.call("set_shader_parameter", "foam_width", 0.011_f32)
      mat.call("set_shader_parameter", "meniscus_height", 0.024_f32)
      mat.call("set_shader_parameter", "bubble_scale", 16.0_f32)
      mat.call("set_shader_parameter", "bubble_amount", DEFAULT_BUBBLE_AMOUNT)
      mat.call("set_shader_parameter", "rim_color", Godot::Color.new(0.729_f32, 0.902_f32, 0.992_f32, 1.0_f32))
      mat.call("set_shader_parameter", "rim_power", 2.8_f32)
      mat.call("set_shader_parameter", "glass_specular", 0.55_f32)
    end

    def self.sync_shader_material!(
      mat : Godot::ShaderMaterial,
      profile : FlaskProfile,
      snap : CrShader::Liquid::ShaderUniformSnapshot,
      container_tilt : Float32 = 0.0_f32,
      auto_slosh : Float32 = 0.0_f32,
    ) : Void
      return if mat.pointer.null? || !mat.alive?

      mat.call("set_shader_parameter", "cavity_center", profile.cavity_center)
      mat.call("set_shader_parameter", "cavity_radius", profile.cavity_radius)
      mat.call("set_shader_parameter", "cavity_half_width", profile.cavity_half_width)

      mat.call("set_shader_parameter", "back_opacity", 0.0_f32)
      mat.call("set_shader_parameter", "liquid_opacity", profile.liquid_opacity)
      mat.call("set_shader_parameter", "face_opacity", profile.front_opacity)
      mat.call("set_shader_parameter", "eyes_opacity", 0.0_f32)
      mat.call("set_shader_parameter", "glass_opacity", profile.glass_opacity)

      mat.call("set_shader_parameter", "container_tilt", container_tilt)
      mat.call("set_shader_parameter", "fill_amount", snap.fill_amount)
      mat.call("set_shader_parameter", "wobble_tilt", snap.wobble_tilt)
      mat.call("set_shader_parameter", "agitation", snap.agitation)
      mat.call("set_shader_parameter", "eat_ripple", snap.eat_ripple)
      mat.call("set_shader_parameter", "viscosity", snap.viscosity)
      mat.call("set_shader_parameter", "liquid_color", rgba_to_godot(snap.liquid_color))
      mat.call("set_shader_parameter", "shallow_tint", rgba_to_godot(snap.shallow_tint))
      mat.call("set_shader_parameter", "top_color", rgba_to_godot(snap.top_color))
      mat.call("set_shader_parameter", "ingredient_color", rgba_to_godot(snap.ingredient_color))
      mat.call("set_shader_parameter", "mix_progress", snap.mix_progress)
      mat.call("set_shader_parameter", "swirl_strength", snap.swirl_strength)
      mat.call("set_shader_parameter", "absorption_density", DEFAULT_ABSORPTION_DENSITY)
      mat.call("set_shader_parameter", "inner_glow", DEFAULT_INNER_GLOW)
      mat.call("set_shader_parameter", "bubble_amount", DEFAULT_BUBBLE_AMOUNT)
      mat.call("set_shader_parameter", "use_integrated_phase", true)
      mat.call("set_shader_parameter", "integrated_phase", Godot::Vector3.new(snap.bubble_phase, snap.wave_phase, snap.swirl_phase))
      mat.call("set_shader_parameter", "auto_slosh", auto_slosh)
    end

    # Composites & caches the full `256x256` RGBA8 `ImageTexture` for `profile` filled
    # with `liquid_color` at `fill_amount`, using only `liquid_mask` + `front`.
    def self.composite_texture(
      profile : FlaskProfile,
      liquid_color : Godot::Color,
      fill_amount : Float32 = DEFAULT_FLASK_FILL,
    ) : Godot::ImageTexture?
      return nil unless Godot::Bridge.init_done?
      ensure_shutdown_hook!

      key = cache_key_for(profile, liquid_color, fill_amount)
      if cached = @@full_tex_cache[key]?
        return cached if !cached.pointer.null? && cached.alive?
      end

      img = composite_image(profile, liquid_color, fill_amount)
      return nil unless img && !img.pointer.null?
      tex = Godot::ImageTexture.create_from_image(img)
      return nil if tex.pointer.null?
      @@full_tex_cache[key] = tex
      tex
    end

    # Composites & caches a tight-framed `144x144` square UI icon `ImageTexture` centered on
    # the flask silhouette so Recipe Maker (`RecipeFlowchartPanel`) palette buttons and
    # `GraphNode` cards display crisp, legible flask icons.
    def self.composite_icon_texture(
      profile : FlaskProfile,
      liquid_color : Godot::Color,
      fill_amount : Float32 = DEFAULT_FLASK_FILL,
    ) : Godot::ImageTexture?
      return nil unless Godot::Bridge.init_done?
      ensure_shutdown_hook!

      key = cache_key_for(profile, liquid_color, fill_amount)
      if cached = @@icon_tex_cache[key]?
        return cached if !cached.pointer.null? && cached.alive?
      end

      full_tex = composite_texture(profile, liquid_color, fill_amount)
      return nil unless full_tex && !full_tex.pointer.null? && full_tex.alive?
      full_img = full_tex.get_image
      return full_tex if full_img.pointer.null? || full_img.is_empty

      w = full_img.get_width.to_i32
      h = full_img.get_height.to_i32
      csz = profile.icon_crop_size.clamp(16, Math.min(w, h))
      cx = profile.icon_crop_x.clamp(0, Math.max(0, w - csz))
      cy = profile.icon_crop_y.clamp(0, Math.max(0, h - csz))

      cropped = full_img.get_region(Godot::Rect2i.new(cx.to_i64, cy.to_i64, csz.to_i64, csz.to_i64))
      return full_tex if cropped.pointer.null? || cropped.is_empty

      if cropped.get_width.to_i32 != TARGET_ICON_SIZE || cropped.get_height.to_i32 != TARGET_ICON_SIZE
        cropped.resize(TARGET_ICON_SIZE.to_i64, TARGET_ICON_SIZE.to_i64, Godot::Image::Interpolation::InterpolateBilinear)
      end

      icon_tex = Godot::ImageTexture.create_from_image(cropped)
      return full_tex if icon_tex.pointer.null?
      @@icon_tex_cache[key] = icon_tex
      icon_tex
    end

    private def self.cache_key_for(
      profile : FlaskProfile,
      col : Godot::Color,
      fill : Float32,
    ) : String
      r8 = (col.r.to_f32.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255)
      g8 = (col.g.to_f32.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255)
      b8 = (col.b.to_f32.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255)
      f_pct = (fill.clamp(0.0_f32, 1.0_f32) * 100.0_f32).round.to_i32
      "#{profile.cache_id}:#{r8}:#{g8}:#{b8}:#{f_pct}"
    end

    private def self.load_layer_set(profile : FlaskProfile) : FlaskLayerSet?
      key = profile.cache_id
      if cached = @@layer_cache[key]?
        return cached
      end
      mask = load_layer_bitmap(profile.mask_texture, profile.mask_path)
      front = load_layer_bitmap(profile.front_texture, profile.front_path)
      return nil unless mask && front
      set = FlaskLayerSet.new(mask, front)
      @@layer_cache[key] = set
      set
    end

    protected def self.load_layer_bitmap(tex_override : Godot::Texture2D?, res_path : String) : LayerBitmap?
      return nil unless Godot::Bridge.init_done?
      img : Godot::Image? = nil

      if (t = tex_override) && !t.pointer.null? && t.alive?
        from_ov = t.get_image
        img = from_ov if !from_ov.pointer.null? && !from_ov.is_empty
      end

      clean_path = res_path.strip
      if img.nil? && !clean_path.empty? && Godot::ResourceLoader.exists(clean_path)
        if tex = Alchemy.load_texture_safe(clean_path)
          from_tex = tex.get_image
          img = from_tex if !from_tex.pointer.null? && !from_tex.is_empty
        end
      end

      if img.nil? && !clean_path.empty? && Godot::FileAccess.file_exists(clean_path)
        loaded = Godot::Image.load_from_file(clean_path)
        img = loaded if !loaded.pointer.null? && !loaded.is_empty
      end

      resolved = img
      return nil unless resolved && !resolved.pointer.null? && !resolved.is_empty

      resolved.decompress if resolved.is_compressed?
      if resolved.get_format != Godot::Image::Format::FormatRgba8
        resolved.convert(Godot::Image::Format::FormatRgba8)
      end

      w = resolved.get_width.to_i32
      h = resolved.get_height.to_i32
      return nil if w <= 0 || h <= 0

      packed = resolved.get_data
      raw_slice = packed.to_slice
      expected = w * h * 4
      return nil if raw_slice.size < expected

      copy_buf = Bytes.new(expected)
      copy_buf.copy_from(raw_slice[0, expected])
      LayerBitmap.new(w, h, copy_buf)
    end

    private def self.composite_image(
      profile : FlaskProfile,
      liquid_color : Godot::Color,
      fill_amount : Float32,
    ) : Godot::Image?
      layers = load_layer_set(profile)
      return nil unless layers

      mask = layers.mask
      front = layers.front
      w = front.width
      h = front.height
      same_dims = (mask.width == w && mask.height == h)
      out_buf = Bytes.new(w * h * 4, 0_u8)

      core_rgba = CrShader::Liquid::RgbaColor.new(
        liquid_color.r.to_f32.clamp(0.0_f32, 1.0_f32),
        liquid_color.g.to_f32.clamp(0.0_f32, 1.0_f32),
        liquid_color.b.to_f32.clamp(0.0_f32, 1.0_f32),
        1.0_f32
      )
      white_rgba = CrShader::Liquid::RgbaColor.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
      shallow_rgba = CrShader::Liquid::RgbaColor.mix_oklab(core_rgba, white_rgba, 0.35_f32)
      top_rgba = CrShader::Liquid::RgbaColor.mix_oklab(core_rgba, white_rgba, 0.55_f32)

      foam_r = 0.95_f32
      foam_g = 0.99_f32
      foam_b = 0.97_f32
      foam_a = 0.92_f32

      rim_r = 0.729_f32
      rim_g = 0.902_f32
      rim_b = 0.992_f32

      cx = profile.cavity_center.x
      cy = profile.cavity_center.y
      rad = Math.max(profile.cavity_radius, 0.02_f32)
      hw = profile.cavity_half_width > 0.001_f32 ? profile.cavity_half_width : rad
      ui_aspect = h.to_f32 / Math.max(w.to_f32, 1.0_f32)

      fill_clamped = fill_amount.clamp(0.0_f32, 1.0_f32)
      fill_norm_c = fill_clamped * 2.0_f32 - 1.0_f32
      mask_top_hw = hw * ui_aspect * 1.06_f32 * Math.sqrt(Math.max(1.0_f32 - fill_norm_c * fill_norm_c * 0.68_f32, 0.30_f32)).to_f32
      span = rad * 1.08_f32
      fill_offset = -span + 2.0_f32 * span * fill_clamped
      aa = Math.max(1.25_f32 / h.to_f32, 0.0015_f32)
      has_surface = (fill_clamped >= 0.008_f32 && fill_clamped <= 0.992_f32) ? 1.0_f32 : 0.0_f32

      front_op = profile.front_opacity.clamp(0.0_f32, 1.0_f32)
      liquid_op = profile.liquid_opacity.clamp(0.0_f32, 1.0_f32)
      glass_op = profile.glass_opacity.clamp(0.0_f32, 1.0_f32)
      has_front_op = front_op > 0.001_f32 ? 1.0_f32 : 0.0_f32

      # Normalized light & half vectors matching `OrbOptics.glass_sheen`
      lx = -0.48_f32
      ly = 0.58_f32
      lz = 0.66_f32
      l_len = Math.sqrt(lx * lx + ly * ly + lz * lz).to_f32
      lx /= l_len; ly /= l_len; lz /= l_len
      hx = lx
      hy = ly
      hz = lz + 1.0_f32
      h_len = Math.sqrt(hx * hx + hy * hy + hz * hz).to_f32
      hx /= h_len; hy /= h_len; hz /= h_len

      d1 = hw * 0.22_f32
      d2 = hw * 0.52_f32
      d3 = hw * 0.88_f32

      h.times do |y|
        v = (y.to_f32 + 0.5_f32) / h.to_f32
        py = cy - v

        w.times do |x|
          u = (x.to_f32 + 0.5_f32) / w.to_f32
          px = (u - cx) * ui_aspect

          mr, _mg, _mb, ma = same_dims ? mask.sample_rgba(x, y) : mask.sample_rgba_uv(u, v)
          fr, fg, fb, fa = front.sample_rgba(x, y)

          raw_h = Math.max(mr, ma)
          cavity_alpha = raw_h >= 0.5_f32 ? 1.0_f32 : 0.0_f32
          front_presence = smoothstep(0.01_f32, 0.08_f32, fa) * has_front_op
          outer_alpha = Math.max(cavity_alpha, front_presence)

          # Start from transparent background (no `back.png` layer)
          comp_r = 0.0_f32
          comp_g = 0.0_f32
          comp_b = 0.0_f32
          comp_a = 0.0_f32

          nx = 0.0_f32
          ny = (-py / rad).clamp(-1.0_f32, 1.0_f32)
          nz = 1.0_f32

          if outer_alpha > 0.001_f32
            ml1 = mask.sample_mask_uv(u - d1, v)
            ml2 = mask.sample_mask_uv(u - d2, v)
            ml3 = mask.sample_mask_uv(u - d3, v)
            mr1 = mask.sample_mask_uv(u + d1, v)
            mr2 = mask.sample_mask_uv(u + d2, v)
            mr3 = mask.sample_mask_uv(u + d3, v)

            open_l = (ml1 + ml2 + ml3) * 0.33333334_f32
            open_r = (mr1 + mr2 + mr3) * 0.33333334_f32
            x_n = (open_l - open_r).clamp(-1.0_f32, 1.0_f32)
            est_hw = ((open_l + open_r) * 0.56_f32).clamp(0.02_f32, 1.0_f32) * hw
            wall_prox = (1.0_f32 - Math.min(open_l, open_r) * 1.45_f32).clamp(0.0_f32, 1.0_f32)

            # Pseudo-sphere surface normal
            len_xy = Math.sqrt(x_n * x_n + ny * ny).to_f32
            scale_xy = Math.min(1.0_f32, 0.98_f32 / Math.max(len_xy, 0.98_f32))
            cnx = x_n * scale_xy
            cny = ny * scale_xy
            cnz = Math.sqrt(Math.max(1.0_f32 - (cnx * cnx + cny * cny), 0.03_f32)).to_f32
            n_len = Math.sqrt(cnx * cnx + cny * cny + cnz * cnz).to_f32
            nx = cnx / n_len
            ny = cny / n_len
            nz = cnz / n_len

            # 1. Internal liquid mask layer (`liquid_mask.png`)
            if cavity_alpha > 0.5_f32 && fill_clamped > 0.005_f32
              h_plane = py - fill_offset
              meniscus_up = (wall_prox ** 2.3_f32) * 0.024_f32
              h_surf = h_plane - meniscus_up
              body_mask = (1.0_f32 - smoothstep(-aa, aa, h_surf)) * cavity_alpha

              top_half_w = Math.min(mask_top_hw, est_hw * ui_aspect * 1.25_f32)
              top_d = 1.0_f32
              if top_half_w > 0.003_f32
                rx_cap = Math.max(top_half_w, 0.003_f32)
                ry_cap = Math.max(rx_cap * 0.14_f32, 0.0015_f32)
                qx = px / rx_cap
                qy = h_plane / ry_cap
                top_d = (Math.sqrt(qx * qx + qy * qy).to_f32 - 1.0_f32) * ry_cap
              end
              top_cap_mask = (1.0_f32 - smoothstep(-aa, aa, top_d)) * cavity_alpha * has_surface

              raw_cov = Math.max(body_mask, top_cap_mask).clamp(0.0_f32, 1.0_f32) * liquid_op
              if raw_cov > 0.001_f32
                chord = nz.clamp(0.05_f32, 1.0_f32)
                beer = (1.0_f32 - Math.exp(-DEFAULT_ABSORPTION_DENSITY * chord * 2.2_f32).to_f32).clamp(0.0_f32, 1.0_f32)
                abs_r = lerp(shallow_rgba.r, core_rgba.r, beer)
                abs_g = lerp(shallow_rgba.g, core_rgba.g, beer)
                abs_b = lerp(shallow_rgba.b, core_rgba.b, beer)

                sub_fres = ((1.0_f32 - chord).clamp(0.0_f32, 1.0_f32) ** 2.2_f32) * 0.40_f32
                lit_r = lerp(abs_r, shallow_rgba.r * 1.25_f32, sub_fres) * (1.0_f32 + DEFAULT_INNER_GLOW * chord)
                lit_g = lerp(abs_g, shallow_rgba.g * 1.25_f32, sub_fres) * (1.0_f32 + DEFAULT_INNER_GLOW * chord)
                lit_b = lerp(abs_b, shallow_rgba.b * 1.25_f32, sub_fres) * (1.0_f32 + DEFAULT_INNER_GLOW * chord)

                depth_below = (-h_surf / Math.max(rad * 2.0_f32, 0.05_f32)).clamp(0.0_f32, 1.0_f32)
                depth_t = (depth_below * 1.35_f32).clamp(0.0_f32, 1.0_f32)
                sh_boost = 1.0_f32 + DEFAULT_INNER_GLOW * 0.40_f32
                body_r = lerp(shallow_rgba.r * sh_boost, lit_r, depth_t)
                body_g = lerp(shallow_rgba.g * sh_boost, lit_g, depth_t)
                body_b = lerp(shallow_rgba.b * sh_boost, lit_b, depth_t)

                cap_t = top_cap_mask * 0.88_f32
                liq_r = lerp(body_r, top_rgba.r * 0.92_f32, cap_t)
                liq_g = lerp(body_g, top_rgba.g * 0.92_f32, cap_t)
                liq_b = lerp(body_b, top_rgba.b * 0.92_f32, cap_t)

                foam_w = Math.max(0.011_f32, aa * 1.5_f32)
                h_foam = (1.0_f32 - smoothstep(0.0_f32, foam_w, h_surf.abs)) * cavity_alpha * has_surface
                c_foam = (1.0_f32 - smoothstep(0.0_f32, foam_w * 0.85_f32, top_d.abs)) * cavity_alpha * has_surface
                foam_band = (Math.max(h_foam, c_foam * 0.85_f32) * 0.75_f32).clamp(0.0_f32, 1.0_f32) * foam_a
                liq_r = lerp(liq_r, foam_r, foam_band)
                liq_g = lerp(liq_g, foam_g, foam_band)
                liq_b = lerp(liq_b, foam_b, foam_band)

                comp_r, comp_g, comp_b, comp_a = layer_over(comp_r, comp_g, comp_b, comp_a, liq_r, liq_g, liq_b, raw_cov)
              end
            end
          end

          # 2. Front glass & rim overlay (`front.png`)
          if fa > 0.001_f32
            comp_r, comp_g, comp_b, comp_a = layer_over(comp_r, comp_g, comp_b, comp_a, fr, fg, fb, fa * front_op)
          end

          # 3. Outer glass Fresnel rim & specular sheen
          if comp_a > 0.001_f32 && outer_alpha > 0.001_f32
            glass_mask = outer_alpha * glass_op * comp_a
            ndotv = nz.clamp(0.0_f32, 1.0_f32)
            fresnel_rim = (1.0_f32 - ndotv) ** 2.8_f32
            ndoth = (nx * hx + ny * hy + nz * hz).clamp(0.0_f32, 1.0_f32)
            spec = (ndoth ** 38.0_f32) * 0.55_f32
            comp_r += (rim_r * fresnel_rim + spec) * glass_mask
            comp_g += (rim_g * fresnel_rim + spec) * glass_mask
            comp_b += (rim_b * fresnel_rim + spec) * glass_mask
          end

          idx = (y * w + x) * 4
          out_buf[idx] = (comp_r.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255).to_u8
          out_buf[idx + 1] = (comp_g.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255).to_u8
          out_buf[idx + 2] = (comp_b.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255).to_u8
          out_buf[idx + 3] = (comp_a.clamp(0.0_f32, 1.0_f32) * 255.0_f32).round.to_i32.clamp(0, 255).to_u8
        end
      end

      Godot::Image.create_from_data(w.to_i64, h.to_i64, false, Godot::Image::Format::FormatRgba8, out_buf)
    end

    @[AlwaysInline]
    private def self.lerp(a : Float32, b : Float32, t : Float32) : Float32
      a + (b - a) * t
    end

    @[AlwaysInline]
    private def self.smoothstep(edge0 : Float32, edge1 : Float32, x : Float32) : Float32
      denom = edge1 - edge0
      return (x >= edge0 ? 1.0_f32 : 0.0_f32) if denom.abs < 1e-6_f32
      t = ((x - edge0) / denom).clamp(0.0_f32, 1.0_f32)
      t * t * (3.0_f32 - 2.0_f32 * t)
    end

    @[AlwaysInline]
    private def self.layer_over(
      dr : Float32, dg : Float32, db : Float32, da : Float32,
      sr : Float32, sg : Float32, sb : Float32, sa_in : Float32,
    ) : Tuple(Float32, Float32, Float32, Float32)
      sa = sa_in.clamp(0.0_f32, 1.0_f32)
      out_a = sa + da * (1.0_f32 - sa)
      return {dr, dg, db, 0.0_f32} if out_a <= 0.0001_f32
      inv_a = 1.0_f32 / out_a
      k_dst = da * (1.0_f32 - sa)
      {
        (sr * sa + dr * k_dst) * inv_a,
        (sg * sa + dg * k_dst) * inv_a,
        (sb * sa + db * k_dst) * inv_a,
        out_a,
      }
    end

    @[AlwaysInline]
    private def self.rgba_to_godot(c : CrShader::Liquid::RgbaColor) : Godot::Color
      Godot::Color.new(c.r, c.g, c.b, c.a)
    end
  end
end

# ==============================================================================
# FlaskDef & FlaskList — Registered 2-Layer Flask Resource Definitions
# ==============================================================================
@[Tool]
resource FlaskDef < Resource do
  @[Export]
  property id : String = "test_tube"

  @[Export]
  property display_name : String = "Test Tube"

  @[ExportMultiline]
  property description : String = ""

  @[ExportGroup("Flask Textures (Front + Liquid Mask)")]
  @[Export]
  property front_texture : Godot::Texture2D? = nil

  @[Export]
  property liquid_mask_texture : Godot::Texture2D? = nil

  @[ExportGroup("Glass & Liquid Opacity")]
  @[Export(range: 0.05_f32..1.0_f32, step: 0.01_f32)]
  property front_opacity : Float32 = 0.42_f32

  @[Export(range: 0.05_f32..1.0_f32, step: 0.01_f32)]
  property liquid_opacity : Float32 = 0.90_f32

  @[Export(range: 0.0_f32..1.0_f32, step: 0.01_f32)]
  property glass_opacity : Float32 = 0.24_f32

  @[ExportGroup("Cavity Calibration")]
  @[Export]
  property auto_calibrate : Bool = true

  @[Export]
  property cavity_center : Vector2 = Vector2.new(0.506_f32, 0.557_f32)

  @[Export(range: 0.04_f32..0.48_f32, step: 0.002_f32)]
  property cavity_radius : Float32 = 0.180_f32

  @[Export(range: 0.02_f32..0.48_f32, step: 0.002_f32)]
  property cavity_half_width : Float32 = 0.072_f32

  @[Export]
  property icon_crop_x : Int32 = 58

  @[Export]
  property icon_crop_y : Int32 = 67

  @[Export(range: 32..512, step: 1)]
  property icon_crop_size : Int32 = 144

  def normalized_id : String
    Alchemy.normalize_flask_id(@id)
  end

  def effective_display_name : String
    clean = @display_name.strip
    clean.empty? ? normalized_id.split('_').map(&.capitalize).join(' ') : clean
  end

  def effective_front_path : String
    if (ft = @front_texture) && !ft.pointer.null? && ft.alive?
      p = ft.get_path
      return p unless p.empty?
    end
    nid = normalized_id
    Alchemy.default_flask_front_path(nid) || (nid.empty? ? "" : "#{Alchemy::POTIONS_TEX_DIR}/#{nid}/front.png")
  end

  def effective_mask_path : String
    if (mt = @liquid_mask_texture) && !mt.pointer.null? && mt.alive?
      p = mt.get_path
      return p unless p.empty?
    end
    nid = normalized_id
    Alchemy.default_flask_mask_path(nid) || (nid.empty? ? "" : "#{Alchemy::POTIONS_TEX_DIR}/#{nid}/liquid_mask.png")
  end

  def effective_front_texture : Godot::Texture2D?
    if (ft = @front_texture) && !ft.pointer.null? && ft.alive?
      return ft
    end
    fpath = effective_front_path
    if !fpath.empty? && (loaded = Alchemy.load_texture_safe(fpath))
      @front_texture = loaded
      return loaded
    end
    nil
  end

  def effective_mask_texture : Godot::Texture2D?
    if (mt = @liquid_mask_texture) && !mt.pointer.null? && mt.alive?
      return mt
    end
    mpath = effective_mask_path
    if !mpath.empty? && (loaded = Alchemy.load_texture_safe(mpath))
      @liquid_mask_texture = loaded
      return loaded
    end
    nil
  end

  def apply_spec!(spec : Alchemy::FlaskSpec) : self
    @id = spec.id
    @display_name = spec.display_name
    @description = spec.description
    @front_opacity = spec.front_opacity
    @liquid_opacity = spec.liquid_opacity
    @glass_opacity = spec.glass_opacity
    @auto_calibrate = spec.auto_calibrate
    @cavity_center = spec.cavity_center
    @cavity_radius = spec.cavity_radius
    @cavity_half_width = spec.cavity_half_width
    @icon_crop_x = spec.icon_crop_x
    @icon_crop_y = spec.icon_crop_y
    @icon_crop_size = spec.icon_crop_size
    self
  end

  def to_spec : Alchemy::FlaskSpec
    Alchemy::FlaskSpec.new(
      id: normalized_id,
      display_name: effective_display_name,
      description: @description,
      front_opacity: @front_opacity,
      liquid_opacity: @liquid_opacity,
      glass_opacity: @glass_opacity,
      auto_calibrate: @auto_calibrate,
      cavity_center: @cavity_center,
      cavity_radius: @cavity_radius,
      cavity_half_width: @cavity_half_width,
      icon_crop_x: @icon_crop_x,
      icon_crop_y: @icon_crop_y,
      icon_crop_size: @icon_crop_size
    )
  end

  def to_profile : Alchemy::FlaskProfile
    nid = normalized_id
    fpath = effective_front_path
    mpath = effective_mask_path
    ftex = effective_front_texture
    mtex = effective_mask_texture

    cc = @cavity_center
    cr = @cavity_radius
    chw = @cavity_half_width
    icx = @icon_crop_x
    icy = @icon_crop_y
    ics = @icon_crop_size

    if @auto_calibrate && Godot::Bridge.init_done?
      ft_tok = (ftex && !ftex.pointer.null? && ftex.alive?) ? (fpath.empty? ? "ptr#{ftex.pointer.address}" : fpath) : fpath
      mt_tok = (mtex && !mtex.pointer.null? && mtex.alive?) ? (mpath.empty? ? "ptr#{mtex.pointer.address}" : mpath) : mpath
      if geom = Alchemy::PotionFlasks.calibrate_geometry("def:#{nid}:#{ft_tok}:#{mt_tok}", mtex, mpath, ftex, fpath)
        cc = geom.cavity_center
        cr = geom.cavity_radius
        chw = geom.cavity_half_width
        icx = geom.icon_crop_x
        icy = geom.icon_crop_y
        ics = geom.icon_crop_size
      end
    end

    Alchemy::FlaskProfile.new(
      id: nid,
      display_name: effective_display_name,
      front_path: fpath,
      mask_path: mpath,
      front_texture: ftex,
      mask_texture: mtex,
      front_opacity: @front_opacity,
      liquid_opacity: @liquid_opacity,
      glass_opacity: @glass_opacity,
      cavity_center: cc,
      cavity_radius: cr,
      cavity_half_width: chw,
      icon_crop_x: icx,
      icon_crop_y: icy,
      icon_crop_size: ics
    )
  end
end

@[Tool]
resource FlaskList < Resource do
  @[Export]
  property flasks : ::Array(FlaskDef) = [] of FlaskDef

  @[Export]
  property default_flask_id : String = "test_tube"

  @[ExportToolButton("Scan Potions Folder")]
  def scan_potions_folder : Void
    added = discover_potions_subfolders!(save_to_disk: true)
    Godot.print("[FlaskList] Scanned #{Alchemy::POTIONS_TEX_DIR} (added #{added} new flask(s), total #{@flasks.size}).")
  end

  def populate_starter_defaults! : self
    @flasks.clear
    Alchemy.starter_flask_specs.each do |spec|
      fdef = !@pointer.null? && Godot::Bridge.init_done? ? FlaskDef.create : FlaskDef.new
      fdef.apply_spec!(spec)
      if Godot::Bridge.init_done?
        fdef.effective_front_texture
        fdef.effective_mask_texture
      end
      @flasks << fdef
    end
    @default_flask_id = "test_tube"
    self
  end

  def bind_available_textures! : self
    return self unless Godot::Bridge.init_done?
    @flasks.each do |fdef|
      fdef.effective_front_texture
      fdef.effective_mask_texture
    end
    self
  end

  def ensure_defaults_if_empty! : self
    if @flasks.empty?
      populate_starter_defaults!
    else
      bind_available_textures!
    end
    self
  end

  # Scans `textures/potions/<id>/` for subfolders containing both `front.png` and
  # `liquid_mask.png`, auto-registering a `FlaskDef` for any folder not yet listed.
  def discover_potions_subfolders!(save_to_disk : Bool = false) : Int32
    disk_dir = if Godot::Bridge.init_done?
                 p = Godot::ProjectSettings.singleton.globalize_path(Alchemy::POTIONS_TEX_DIR)
                 p.empty? ? "textures/potions" : p
               else
                 "textures/potions"
               end
    return 0 unless Dir.exists?(disk_dir)

    existing = Set(String).new
    @flasks.each { |f| existing << f.normalized_id }

    added = 0
    Dir.children(disk_dir).sort!.each do |entry|
      sub_disk = File.join(disk_dir, entry)
      next unless Dir.exists?(sub_disk)
      nid = Alchemy.normalize_flask_id(entry)
      next if nid.empty? || existing.includes?(nid)
      has_mask = File.exists?(File.join(sub_disk, "liquid_mask.png")) || File.exists?(File.join(sub_disk, "mask.png"))
      next unless File.exists?(File.join(sub_disk, "front.png")) && has_mask

      fdef = !@pointer.null? && Godot::Bridge.init_done? ? FlaskDef.create : FlaskDef.new
      fdef.id = nid
      fdef.display_name = nid.split('_').map(&.capitalize).join(' ')
      fdef.auto_calibrate = true
      if Godot::Bridge.init_done?
        fdef.effective_front_texture
        fdef.effective_mask_texture
      end
      @flasks << fdef
      existing << nid
      added += 1
    end

    if save_to_disk && added > 0 && Godot::Bridge.init_done? && !@pointer.null?
      rpath = get_path
      target = rpath.empty? ? Alchemy::DEFAULT_FLASKS_PATH : rpath
      Godot::ResourceSaver.save(self, target)
    end
    added
  end

  def register_flask!(flask : FlaskDef) : self
    nid = flask.normalized_id
    return self if nid.empty?
    @flasks.reject! { |f| f.normalized_id == nid }
    @flasks << flask
    self
  end

  def find(flask_id : String) : FlaskDef?
    key = Alchemy.canonical_flask_id(flask_id)
    return nil if key.empty?
    @flasks.find { |f| Alchemy.canonical_flask_id(f.normalized_id) == key }
  end

  def find_spec(flask_id : String) : Alchemy::FlaskSpec?
    if found = find(flask_id)
      return found.to_spec
    end
    key = Alchemy.canonical_flask_id(flask_id)
    Alchemy.starter_flask_specs.find { |s| s.id == key }
  end

  def resolve_profile(flask_id : String) : Alchemy::FlaskProfile?
    key = Alchemy.canonical_flask_id(flask_id)
    key = Alchemy.canonical_flask_id(@default_flask_id) if key.empty?
    key = "test_tube" if key.empty?

    if found = find(key)
      return found.to_profile
    end
    Alchemy::PotionFlasks.profile_for_folder(key) ||
      find(@default_flask_id).try(&.to_profile) ||
      Alchemy::PotionFlasks::TEST_TUBE_PROFILE
  end

  @@cached_master : FlaskList? = nil
  @@master_hook_registered : Bool = false

  protected def self.register_master_cleanup! : Void
    return if @@master_hook_registered
    @@master_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@cached_master = nil
    end
  end

  def self.load_master(reload : Bool = false) : FlaskList
    if Godot::Bridge.init_done?
      register_master_cleanup!
      if !reload && (cached = @@cached_master) && !cached.pointer.null? && cached.alive?
        return cached
      end
      if Godot::ResourceLoader.exists(Alchemy::DEFAULT_FLASKS_PATH)
        cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
        res = Godot::ResourceLoader.load(Alchemy::DEFAULT_FLASKS_PATH, "", cache_mode)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(FlaskList)
            typed.ensure_defaults_if_empty!
            @@cached_master = typed
            return typed
          end
        end
      end
      inst = FlaskList.create
      inst.populate_starter_defaults!
      @@cached_master = inst
      inst
    else
      inst = FlaskList.new
      inst.populate_starter_defaults!
      inst
    end
  end
end
