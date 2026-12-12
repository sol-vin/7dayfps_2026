# ==============================================================================
# Spider Webs, Off-Screen `web_position_*` Spawner, Radial Spiders & Explosion VFX
# ==============================================================================

module Alchemy
  DESTROYABLE_COLLISION_LAYER = 4_u32 # Physics Layer 3: Destroyable

  WEB_TEX_PATH         = "res://textures/spider/web.png"
  WEB_SPIDER_TEX_PATH  = "res://textures/spider/spider.png"
  EXPLODE_VFX_TEX_PATH = "res://textures/vfx/explode.png"

  # World-space planar geometry extracted from a TrenchBroom `ReferenceBrush`
  # named `web_position_*` whose front face is painted with `spider/web`.
  struct WebSlotGeometry
    property slot_key : String
    property slot_name : String
    property center : Godot::Vector3
    property normal : Godot::Vector3
    property right : Godot::Vector3
    property up : Godot::Vector3
    property half_width : Float32
    property half_height : Float32
    property corners : StaticArray(Godot::Vector3, 4)

    def initialize(
      @slot_key : String,
      @slot_name : String,
      @center : Godot::Vector3,
      normal : Godot::Vector3 = Godot::Vector3::BACK,
      right : Godot::Vector3 = Godot::Vector3::RIGHT,
      @half_width : Float32 = 1.75_f32,
      @half_height : Float32 = 1.50_f32,
    )
      n = normal.length_squared > 1e-6_f32 ? normal.normalized : Godot::Vector3::BACK
      r_proj = right - (n * right.dot(n))
      if r_proj.length_squared < 1e-6_f32
        fallback_up = n.dot(Godot::Vector3::UP).abs < 0.95_f32 ? Godot::Vector3::UP : Godot::Vector3::FORWARD
        r_proj = fallback_up.cross(n)
      end
      r = r_proj.normalized
      u = n.cross(r).normalized
      r = u.cross(n).normalized

      @normal = n
      @right = r
      @up = u
      @half_width = Math.max(@half_width, 0.15_f32)
      @half_height = Math.max(@half_height, 0.15_f32)

      c0 = @center - r * @half_width - u * @half_height
      c1 = @center + r * @half_width - u * @half_height
      c2 = @center + r * @half_width + u * @half_height
      c3 = @center - r * @half_width + u * @half_height
      @corners = StaticArray[c0, c1, c2, c3]
    end

    def plane_basis : Godot::Basis
      Helpers.basis_from_axes(@right, @up, @normal)
    end

    def plane_transform : Godot::Transform3D
      Godot::Transform3D.new(plane_basis, @center)
    end

    def closest_point_on_web(world_pt : Godot::Vector3) : Godot::Vector3
      rel = world_pt - @center
      qx = rel.dot(@right).clamp(-@half_width, @half_width)
      qy = rel.dot(@up).clamp(-@half_height, @half_height)
      @center + @right * qx + @up * qy
    end
  end

  def self.web_position_reference?(node : Godot::Node) : Bool
    return false if node.pointer.null? || !node.alive?
    nm = node.get_name.to_s.downcase
    return true if nm.starts_with?("web_position_")
    if node.has_meta("entity_raw_name")
      raw_nm = (node.get_meta_str("entity_raw_name") rescue "").downcase
      return true if raw_nm.starts_with?("web_position_")
    end
    if rb = node.godot_as?(ReferenceBrush)
      props = rb.func_godot_properties
      if props.has_key?("name")
        pnm = (props["name"].as_s rescue "").strip.downcase
        return true if pnm.starts_with?("web_position_")
      end
    end
    false
  end

  # Extracts the exact authored `spider/web` quad plane & local `ArrayMesh` from a `ReferenceBrush`.
  def self.extract_web_slot_from_brush(node : Godot::Node3D) : Tuple(WebSlotGeometry, Godot::ArrayMesh?)?
    return nil if node.pointer.null? || !node.alive?
    slot_name = node.get_name.to_s
    slot_key = "#{slot_name}:#{node.get_instance_id}"

    mi = Helpers.find_brush_mesh_instance(node)
    if mi.nil?
      node.children.each do |ch|
        if cand = ch.godot_as?(Godot::MeshInstance3D)
          mi = cand if cand.alive?
          break if mi
        end
      end
    end

    if (mesh_inst = mi) && mesh_inst.alive?
      if (arr_mesh = mesh_inst.get_mesh.try(&.godot_as?(Godot::ArrayMesh))) && arr_mesh.alive? && arr_mesh.get_surface_count > 0
        surf_cnt = arr_mesh.get_surface_count.to_i32
        web_surf_idx = -1
        surf_cnt.times do |idx|
          sname = arr_mesh.surface_get_name(idx.to_i64).to_s.downcase
          if sname == "spider/web" || sname.ends_with?("/web") || sname.includes?("spider/web")
            web_surf_idx = idx
            break
          end
        end
        web_surf_idx = 0 if web_surf_idx < 0

        mdt = Godot.create(Godot::MeshDataTool)
        if mdt.create_from_surface(arr_mesh, web_surf_idx.to_i64) == Godot::Error::Ok && mdt.get_face_count > 0 && mdt.get_vertex_count >= 3
          mesh_world_xf = if mesh_inst.is_inside_tree
                            mesh_inst.global_transform
                          elsif node.is_inside_tree
                            node.global_transform * mesh_inst.get_transform
                          else
                            node.get_transform * mesh_inst.get_transform
                          end
          basis_w = mesh_world_xf.basis

          avg_normal = Godot::Vector3::ZERO
          avg_uv_right = Godot::Vector3::ZERO
          avg_uv_up = Godot::Vector3::ZERO

          fc = mdt.get_face_count.to_i32
          fc.times do |fi|
            i0 = mdt.get_face_vertex(fi.to_i64, 0_i64)
            i1 = mdt.get_face_vertex(fi.to_i64, 1_i64)
            i2 = mdt.get_face_vertex(fi.to_i64, 2_i64)

            p0 = mesh_world_xf * mdt.get_vertex(i0)
            p1 = mesh_world_xf * mdt.get_vertex(i1)
            p2 = mesh_world_xf * mdt.get_vertex(i2)

            uv0 = mdt.get_vertex_uv(i0)
            uv1 = mdt.get_vertex_uv(i1)
            uv2 = mdt.get_vertex_uv(i2)

            dp1 = p1 - p0
            dp2 = p2 - p0
            area_w = Math.max(dp1.cross(dp2).length, 1e-6_f32)

            fn_local = mdt.get_face_normal(fi.to_i64)
            vn_local = mdt.get_vertex_normal(i0)
            if fn_local.length_squared < 1e-6_f32
              fn_local = vn_local
            elsif vn_local.length_squared > 1e-6_f32 && fn_local.dot(vn_local) < 0.0_f32
              fn_local = -fn_local
            end
            fn_world = (basis_w * fn_local)
            if fn_world.length_squared < 1e-6_f32
              # Godot front-face winding `(p2 - p0) x (p1 - p0)`
              fn_world = dp2.cross(dp1)
            end
            if fn_world.length_squared > 1e-6_f32
              avg_normal = avg_normal + fn_world.normalized * area_w
            end

            du1 = uv1.x - uv0.x
            dv1 = uv1.y - uv0.y
            du2 = uv2.x - uv0.x
            dv2 = uv2.y - uv0.y
            det = du1 * dv2 - du2 * dv1
            if det.abs > 1e-8_f32
              inv_det = 1.0_f32 / det
              t_u = (dp1 * dv2 - dp2 * dv1) * inv_det
              t_v = (dp1 * du2 - dp2 * du1) * inv_det
              avg_uv_right = avg_uv_right + t_u.normalized * area_w if t_u.length_squared > 1e-8_f32
              avg_uv_up = avg_uv_up + (-t_v).normalized * area_w if t_v.length_squared > 1e-8_f32
            end
          end

          normal = avg_normal.length_squared > 1e-6_f32 ? avg_normal.normalized : Godot::Vector3::BACK
          right_cand = avg_uv_right - (normal * avg_uv_right.dot(normal))
          if right_cand.length_squared < 1e-6_f32 && avg_uv_up.length_squared > 1e-6_f32
            up_cand = (avg_uv_up - (normal * avg_uv_up.dot(normal))).normalized
            right_cand = up_cand.cross(normal)
          end
          if right_cand.length_squared < 1e-6_f32
            p0_w = mesh_world_xf * mdt.get_vertex(0_i64)
            p1_w = mesh_world_xf * mdt.get_vertex(1_i64)
            right_cand = (p1_w - p0_w) - normal * (p1_w - p0_w).dot(normal)
          end
          right = right_cand.length_squared > 1e-6_f32 ? right_cand.normalized : Godot::Vector3::RIGHT
          up = normal.cross(right).normalized
          right = up.cross(normal).normalized

          min_x = Float32::MAX
          max_x = -Float32::MAX
          min_y = Float32::MAX
          max_y = -Float32::MAX
          min_z = Float32::MAX
          max_z = -Float32::MAX

          vc = mdt.get_vertex_count.to_i32
          vc.times do |vi|
            pw = mesh_world_xf * mdt.get_vertex(vi.to_i64)
            px = pw.dot(right)
            py = pw.dot(up)
            pz = pw.dot(normal)
            min_x = px if px < min_x
            max_x = px if px > max_x
            min_y = py if py < min_y
            max_y = py if py > max_y
            min_z = pz if pz < min_z
            max_z = pz if pz > max_z
          end

          cx = (min_x + max_x) * 0.5_f32
          cy = (min_y + max_y) * 0.5_f32
          cz = (min_z + max_z) * 0.5_f32
          center = right * cx + up * cy + normal * cz
          hw = Math.max((max_x - min_x) * 0.5_f32, 0.15_f32)
          hh = Math.max((max_y - min_y) * 0.5_f32, 0.15_f32)

          geom = WebSlotGeometry.new(
            slot_key: slot_key,
            slot_name: slot_name,
            center: center,
            normal: normal,
            right: right,
            half_width: hw,
            half_height: hh
          )

          # Normalize integer UV tile wrap so TrenchBroom's negative/wrapped UVs
          # (e.g. `v ∈ [-0.957, -0.020]`, `u ∈ [0.939, 2.033]`) center cleanly inside `[0..1, 0..1]`!
          min_u = Float32::MAX
          max_u = -Float32::MAX
          min_v = Float32::MAX
          max_v = -Float32::MAX
          vc.times do |vi|
            uv = mdt.get_vertex_uv(vi.to_i64)
            min_u = uv.x if uv.x < min_u
            max_u = uv.x if uv.x > max_u
            min_v = uv.y if uv.y < min_v
            max_v = uv.y if uv.y > max_v
          end
          u_span = Math.max(max_u - min_u, 0.001_f32)
          v_span = Math.max(max_v - min_v, 0.001_f32)
          rescale_u = u_span < 0.90_f32 || u_span > 1.15_f32
          rescale_v = v_span < 0.90_f32 || v_span > 1.15_f32
          u_shift = -((min_u + max_u) * 0.5_f32).floor
          v_shift = -((min_v + max_v) * 0.5_f32).floor

          # Re-bake the single `spider/web` surface into `geom.plane_transform`'s local space
          # with normalized `[0..1]` UVs so `web.png` renders 1:1 across the authored brush bounds!
          to_plane_local = geom.plane_transform.affine_inverse * mesh_world_xf
          local_mesh = Godot.create(Godot::ArrayMesh)
          st = Godot.create(Godot::SurfaceTool)
          st.begin(Godot::Mesh::PrimitiveType::PrimitiveTriangles)
          n_local = Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32)

          fc.times do |fi|
            3.times do |corner_i|
              vi = mdt.get_face_vertex(fi.to_i64, corner_i.to_i64)
              pos_local = to_plane_local * mdt.get_vertex(vi)
              uv_orig = mdt.get_vertex_uv(vi)
              nu = rescale_u ? ((uv_orig.x - min_u) / u_span) : (uv_orig.x + u_shift)
              nv = rescale_v ? ((uv_orig.y - min_v) / v_span) : (uv_orig.y + v_shift)
              st.set_normal(n_local)
              st.set_uv(Godot::Vector2.new(nu, nv))
              st.add_vertex(pos_local)
            end
          end
          st.commit(local_mesh)
          local_mesh.surface_set_name(0_i64, "spider/web") if local_mesh.get_surface_count > 0

          return {geom, local_mesh}
        end
      end
    end

    # Fallback when a synthetic `ReferenceBrush` / `Node3D` is created in unit tests without a compiled `ArrayMesh`
    world_xf = node.is_inside_tree ? node.global_transform : node.get_transform
    center = if rb = node.godot_as?(ReferenceBrush)
               rb.world_center
             else
               world_xf.origin
             end
    aabb_sz = if rb = node.godot_as?(ReferenceBrush)
                rb.brush_aabb.size
              else
                Godot::Vector3.new(3.0_f32, 3.0_f32, 0.2_f32)
              end
    normal = (world_xf.basis * Godot::Vector3::BACK).normalized
    right = (world_xf.basis * Godot::Vector3::RIGHT).normalized
    geom = WebSlotGeometry.new(
      slot_key: slot_key,
      slot_name: slot_name,
      center: center,
      normal: normal,
      right: right,
      half_width: Math.max(aabb_sz.x * 0.5_f32, 0.25_f32),
      half_height: Math.max(aabb_sz.y * 0.5_f32, 0.25_f32)
    )
    {geom, nil}
  end

  def self.build_web_material : Godot::StandardMaterial3D
    mat = Godot::StandardMaterial3D.create
    mat.set("shading_mode", 0_i64) # SHADING_MODE_UNSHADED (matches SpiderSprite so web stays bright in dark corners)
    mat.set("transparency", 2_i64) # TRANSPARENCY_ALPHA_SCISSOR
    mat.set("alpha_scissor_threshold", 0.12_f64)
    mat.set("cull_mode", 2_i64)      # CULL_DISABLED (double-sided)
    mat.set("texture_filter", 0_i64) # TEXTURE_FILTER_NEAREST (samples crisp Mip 0 strands without mip alpha fade)
    mat.set("texture_repeat", false)
    if tex = load_texture_safe(WEB_TEX_PATH)
      mat.set("albedo_texture", tex)
    end
    mat
  end

  def self.build_fallback_quad_mesh(half_w : Float32, half_h : Float32) : Godot::ArrayMesh
    mesh = Godot.create(Godot::ArrayMesh)
    st = Godot.create(Godot::SurfaceTool)
    st.begin(Godot::Mesh::PrimitiveType::PrimitiveTriangles)

    p0 = Godot::Vector3.new(-half_w, -half_h, 0.0_f32)
    p1 = Godot::Vector3.new(half_w, -half_h, 0.0_f32)
    p2 = Godot::Vector3.new(half_w, half_h, 0.0_f32)
    p3 = Godot::Vector3.new(-half_w, half_h, 0.0_f32)
    n = Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32)

    # Triangle 1 (clockwise facing +Z in Godot): p0 -> p2 -> p1
    st.set_normal(n)
    st.set_uv(Godot::Vector2.new(0.0_f32, 1.0_f32))
    st.add_vertex(p0)
    st.set_normal(n)
    st.set_uv(Godot::Vector2.new(1.0_f32, 0.0_f32))
    st.add_vertex(p2)
    st.set_normal(n)
    st.set_uv(Godot::Vector2.new(1.0_f32, 1.0_f32))
    st.add_vertex(p1)

    # Triangle 2: p0 -> p3 -> p2
    st.set_normal(n)
    st.set_uv(Godot::Vector2.new(0.0_f32, 1.0_f32))
    st.add_vertex(p0)
    st.set_normal(n)
    st.set_uv(Godot::Vector2.new(0.0_f32, 0.0_f32))
    st.add_vertex(p3)
    st.set_normal(n)
    st.set_uv(Godot::Vector2.new(1.0_f32, 0.0_f32))
    st.add_vertex(p2)

    st.commit(mesh)
    mesh.surface_set_name(0_i64, "spider/web") if mesh.get_surface_count > 0
    mesh
  end

  def self.spawn_explosion_vfx!(parent : Godot::Node?, world_pos : Godot::Vector3, blast_scale : Float32 = 2.4_f32) : ExplosionVfx?
    return nil unless Godot::Bridge.init_done?
    return nil unless parent && !parent.pointer.null? && parent.alive?

    vfx = Godot.create(ExplosionVfx)
    vfx.set_name("ExplosionVfx")
    vfx.max_world_diameter = blast_scale
    parent.add_child(vfx)
    if vfx.is_inside_tree
      vfx.global_position = world_pos
    else
      vfx.position = world_pos
    end
    vfx
  end
end

# ==============================================================================
# ExplosionVfx — Billboard `res://textures/vfx/explode.png` Burst + Flash Light
# ==============================================================================
node ExplosionVfx < Node3D do
  @[Export(range: 0.10_f32..2.0_f32, step: 0.02_f32)]
  property duration : Float32 = 0.42_f32

  @[Export(range: 0.40_f32..8.0_f32, step: 0.10_f32)]
  property max_world_diameter : Float32 = 2.40_f32

  getter elapsed : Float32 = 0.0_f32
  getter current_alpha : Float32 = 1.0_f32
  getter current_scale_factor : Float32 = 0.28_f32
  getter? finished : Bool = false

  @sprite : Godot::Sprite3D? = nil
  @flash_light : Godot::OmniLight3D? = nil
  @base_pixel_size : Float32 = 0.01_f32

  def vfx_sprite : Godot::Sprite3D?
    @sprite
  end

  def _ready : Void
    build_visuals!
    apply_vfx_frame!
    set_process(!Godot.editor_hint?) unless @pointer.null? || !alive?
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_vfx!(delta.to_f32)
  end

  def step_vfx!(dt : Float32) : Bool
    return true if @finished
    return false if dt <= 0.0_f32

    @elapsed += dt
    dur = Math.max(@duration, 0.05_f32)
    t = (@elapsed / dur).clamp(0.0_f32, 1.0_f32)

    # Fast punchy expansion in first 25% of burst, followed by gentle drift & smooth alpha fade
    if t < 0.25_f32
      p = t / 0.25_f32
      eased = 1.0_f32 - (1.0_f32 - p) * (1.0_f32 - p)
      @current_scale_factor = 0.28_f32 + 0.72_f32 * eased
      @current_alpha = 1.0_f32
    else
      p = (t - 0.25_f32) / 0.75_f32
      @current_scale_factor = 1.00_f32 + 0.24_f32 * p
      @current_alpha = (1.0_f32 - p * p).clamp(0.0_f32, 1.0_f32)
    end

    apply_vfx_frame!

    if t >= 1.0_f32
      @finished = true
      if !@pointer.null? && alive?
        queue_free
      end
      return true
    end
    false
  end

  private def build_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    spr = get_node_or_null("ExplodeSprite").try(&.godot_as?(Godot::Sprite3D))
    if spr.nil? || !spr.not_nil!.alive?
      spr = Godot.create(Godot::Sprite3D)
      spr.set_name("ExplodeSprite")
      add_child(spr)
    end
    s = spr.not_nil!
    s.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagShaded, false)
    s.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagDoubleSided, true)
    s.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagTransparent, true)
    s.call("set_texture_filter", 0_i64) # TEXTURE_FILTER_NEAREST
    s.call("set_billboard_mode", 1_i64) # BILLBOARD_ENABLED
    s.call("set_render_priority", 2_i64)

    tex = Alchemy.load_texture_safe(Alchemy::EXPLODE_VFX_TEX_PATH) ||
          Alchemy::PlaceholderTextures.for_color("explode_vfx", Color.new(0.96_f32, 0.52_f32, 0.24_f32, 1.0_f32), 64)
    if t = tex
      s.set_texture(t)
      max_dim = Math.max(Math.max(t.get_width.to_f32, t.get_height.to_f32), 1.0_f32)
      @base_pixel_size = Math.max(@max_world_diameter, 0.25_f32) / max_dim
      s.call("set_pixel_size", @base_pixel_size.to_f64)
    end
    @sprite = s

    light = get_node_or_null("BlastFlash").try(&.godot_as?(Godot::OmniLight3D))
    if light.nil? || !light.not_nil!.alive?
      light = Godot.create(Godot::OmniLight3D)
      light.set_name("BlastFlash")
      add_child(light)
    end
    l = light.not_nil!
    l.set("light_color", Color.new(1.0_f32, 0.68_f32, 0.32_f32, 1.0_f32))
    l.set("omni_range", 5.5_f64)
    l.set("light_energy", 2.8_f64)
    @flash_light = l
  end

  private def apply_vfx_frame! : Void
    return if @pointer.null? || !alive?
    if (s = @sprite) && !s.pointer.null? && s.alive?
      sc = @current_scale_factor.clamp(0.05_f32, 3.0_f32)
      s.set_scale(Vector3.new(sc, sc, sc))
      s.set_modulate(Color.new(1.0_f32, 1.0_f32, 1.0_f32, @current_alpha))
    end
    if (l = @flash_light) && !l.pointer.null? && l.alive?
      l.set("light_energy", (2.8_f32 * @current_alpha * @current_alpha).to_f64)
    end
  end
end

# ==============================================================================
# SpiderWeb — Active Spawned Web (`web.png`) + Radial Crawling Spider (`spider.png`)
# ==============================================================================
node SpiderWeb < Node3D do
  signal spider_harvested(slot_key : String)

  WEB_BURN_DURATION = 0.85_f32

  @[Export(range: 0.15_f32..2.0_f32, step: 0.02_f32)]
  property spider_world_size : Float32 = 0.62_f32

  @[Export(range: 0.10_f32..3.0_f32, step: 0.05_f32)]
  property radial_scuttle_speed : Float32 = 0.72_f32

  getter slot_geometry : Alchemy::WebSlotGeometry = Alchemy::WebSlotGeometry.new(
    slot_key: "default_web_slot",
    slot_name: "web_position_0",
    center: Vector3.zero
  )
  getter? harvested : Bool = false
  getter? burning : Bool = false
  getter burn_progress : Float32 = 0.0_f32
  getter burn_fire_patches : ::Array(PotionFirePatch) = [] of PotionFirePatch

  # Polar radial motion state in the web's local XY plane (`Z = +normal`)
  getter spoke_angle : Float32 = 0.0_f32
  getter radial_frac : Float32 = 0.08_f32
  getter spider_local_pos : Vector2 = Vector2.zero
  getter spider_rotation : Float32 = 0.0_f32

  @target_spoke_angle : Float32 = 0.0_f32
  @target_radial_frac : Float32 = 0.55_f32
  @target_rotation : Float32 = 0.0_f32
  @jitter_offset : Vector2 = Vector2.zero
  @target_jitter : Vector2 = Vector2.zero
  @pause_timer : Float32 = 0.0_f32
  @micro_twitch_timer : Float32 = 0.35_f32
  @burn_elapsed : Float32 = 0.0_f32
  @burn_ember_color : Color = Color.new(1.0_f32, 0.28_f32, 0.06_f32, 1.0_f32)
  @rng : Random = Random.new

  @authored_local_mesh : Godot::ArrayMesh? = nil
  @web_mesh_instance : Godot::MeshInstance3D? = nil
  @web_material : Godot::StandardMaterial3D? = nil
  @web_hit_body : Godot::StaticBody3D? = nil
  @spider_sprite : Godot::Sprite3D? = nil

  def web_mesh_instance : Godot::MeshInstance3D?
    @web_mesh_instance
  end

  def web_material : Godot::StandardMaterial3D?
    @web_material
  end

  def web_hit_body : Godot::StaticBody3D?
    @web_hit_body
  end

  def spider_sprite : Godot::Sprite3D?
    @spider_sprite
  end

  def seed_rng!(seed : Int64 | UInt64) : Void
    @rng = Random.new(seed.to_u64!)
  end

  def configure_slot!(
    geom : Alchemy::WebSlotGeometry,
    authored_local_mesh : Godot::ArrayMesh? = nil,
    rng_seed : UInt64? = nil,
  ) : self
    @slot_geometry = geom
    @authored_local_mesh = authored_local_mesh
    if s = rng_seed
      @rng = Random.new(s)
    end

    @spoke_angle = (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * Math::PI.to_f32
    @target_spoke_angle = @spoke_angle
    @radial_frac = 0.05_f32 + @rng.next_float.to_f32 * 0.15_f32
    @target_radial_frac = 0.45_f32 + @rng.next_float.to_f32 * 0.48_f32
    @spider_rotation = @spoke_angle - Math::PI.to_f32 * 0.5_f32
    @target_rotation = @spider_rotation
    @jitter_offset = Vector2.zero
    @target_jitter = Vector2.zero
    @pause_timer = 0.0_f32
    sync_spider_local_pos!

    if !@pointer.null? && alive?
      if is_inside_tree
        self.global_transform = geom.plane_transform
      else
        self.transform = geom.plane_transform
      end
      rebuild_visuals! if is_inside_tree
    end
    self
  end

  def _ready : Void
    if !@pointer.null? && alive?
      if is_inside_tree
        self.global_transform = @slot_geometry.plane_transform
      else
        self.transform = @slot_geometry.plane_transform
      end
      rebuild_visuals!
      set_process(!Godot.editor_hint?)
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    return if player_paused?
    if @burning
      step_burn!(delta.to_f32)
    elsif !@harvested
      step_spider!(delta.to_f32)
    end
  end

  def max_spider_extents : Vector2
    Vector2.new(
      Math.max(@slot_geometry.half_width * 0.78_f32, 0.10_f32),
      Math.max(@slot_geometry.half_height * 0.78_f32, 0.10_f32)
    )
  end

  def spider_world_position : Vector3
    @slot_geometry.center +
      @slot_geometry.right * @spider_local_pos.x +
      @slot_geometry.up * @spider_local_pos.y +
      @slot_geometry.normal * 0.03_f32
  end

  # Advances radial web crawling, short pauses, micro-jitters, and random body rotations.
  def step_spider!(dt : Float32) : Vector2
    return @spider_local_pos if dt <= 0.0_f32 || @harvested
    clamped_dt = Math.min(dt, 0.10_f32)

    if @pause_timer > 0.0_f32
      @pause_timer = Math.max(0.0_f32, @pause_timer - clamped_dt)
      @micro_twitch_timer -= clamped_dt
      if @micro_twitch_timer <= 0.0_f32
        @micro_twitch_timer = 0.18_f32 + @rng.next_float.to_f32 * 0.36_f32
        # Random little nervous rotation & tiny pawing micro-movement while paused on the web
        rot_twitch = (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.75_f32
        @target_rotation = wrap_angle(@spider_rotation + rot_twitch)
        @target_jitter = Vector2.new(
          (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.055_f32,
          (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.055_f32
        )
      end
      if @pause_timer <= 0.0_f32
        choose_next_radial_move!
      end
    else
      # Smoothly steer spoke angle (small lateral sidesteps or hub spoke switches)
      ang_diff = wrap_angle(@target_spoke_angle - @spoke_angle)
      max_ang_step = 2.6_f32 * clamped_dt
      if ang_diff.abs <= max_ang_step
        @spoke_angle = wrap_angle(@target_spoke_angle)
      else
        @spoke_angle = wrap_angle(@spoke_angle + (ang_diff >= 0.0_f32 ? max_ang_step : -max_ang_step))
      end

      # Scuttle radially inward or outward along the spoke from the web center
      rad_diff = @target_radial_frac - @radial_frac
      max_rad_step = @radial_scuttle_speed.clamp(0.10_f32, 3.0_f32) * clamped_dt
      if rad_diff.abs <= max_rad_step
        @radial_frac = @target_radial_frac.clamp(0.0_f32, 0.96_f32)
        @pause_timer = 0.28_f32 + @rng.next_float.to_f32 * 0.85_f32
        @micro_twitch_timer = 0.10_f32 + @rng.next_float.to_f32 * 0.25_f32
      else
        @radial_frac = (@radial_frac + (rad_diff >= 0.0_f32 ? max_rad_step : -max_rad_step)).clamp(0.0_f32, 0.96_f32)
      end
    end

    # Blend micro-jitter & body rotation smoothly
    j_blend = (1.0_f32 - Math.exp(-14.0_f32 * clamped_dt)).to_f32.clamp(0.0_f32, 1.0_f32)
    @jitter_offset = @jitter_offset + (@target_jitter - @jitter_offset) * j_blend

    rot_diff = wrap_angle(@target_rotation - @spider_rotation)
    rot_blend = (1.0_f32 - Math.exp(-12.0_f32 * clamped_dt)).to_f32.clamp(0.0_f32, 1.0_f32)
    @spider_rotation = wrap_angle(@spider_rotation + rot_diff * rot_blend)

    sync_spider_local_pos!
    apply_spider_visual_transform!
    @spider_local_pos
  end

  # Knocks the spider off the web, spawning a physical `WorldIngredient` (`ingredient_id = "spider"`)
  # that falls to the ground ready to be picked up and fed into the `PotionOrb`.
  def knock_down!(blast_origin : Vector3, parent_override : Godot::Node? = nil) : WorldIngredient?
    return nil if @harvested
    @harvested = true
    Dialog::WizardVoices.trigger_killing_spider!

    spawned_item : WorldIngredient? = nil
    if Godot::Bridge.init_done?
      dest_parent = resolve_drop_parent(parent_override)
      if dp = dest_parent
        if !dp.pointer.null? && dp.alive?
          w_spider = Godot.create(WorldIngredient)
          w_spider.set_name("HarvestedSpider")
          w_spider.ingredient_id = "spider"
          dp.add_child(w_spider)

          drop_pos = spider_world_position + @slot_geometry.normal * 0.14_f32
          if w_spider.is_inside_tree
            w_spider.global_position = drop_pos
          else
            w_spider.position = drop_pos
          end
          w_spider.rebuild_visuals!

          away = drop_pos - blast_origin
          away_dir = away.length_squared > 1e-4_f32 ? away.normalized : @slot_geometry.normal
          pop_vel = @slot_geometry.normal * 2.4_f32 + away_dir * 2.2_f32 + Vector3.new(0.0_f32, -0.8_f32, 0.0_f32)
          w_spider.set_linear_velocity(pop_vel)
          w_spider.set_angular_velocity(Vector3.new(
            (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 5.0_f32,
            (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 5.0_f32,
            (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 5.0_f32
          ))
          spawned_item = w_spider
        end
      end
    end

    if !@pointer.null? && alive?
      emit(spider_harvested, @slot_geometry.slot_key)
      queue_free
    end
    spawned_item
  end

  # Ignites the cobweb using `profile`'s Soulantern fire effect (`PotionFirePatch`):
  # - Immediately drops the crawling spider to the floor as a physical `WorldIngredient` (`"spider"`).
  # - Mounts Soulantern flame tongues directly across the web plane in `profile`'s fire palette.
  # - Chars and alpha-dissolves the web strands over `WEB_BURN_DURATION` (`0.85s`) before freeing.
  def ignite_and_burn!(
    burn_origin : Vector3,
    profile : Alchemy::PotionEffectProfile? = nil,
    parent_override : Godot::Node? = nil,
  ) : WorldIngredient?
    return nil if @harvested || @burning
    @harvested = true
    @burning = true
    @burn_elapsed = 0.0_f32
    @burn_progress = 0.0_f32

    prof = profile || Alchemy.effect_profile_for_potion("heartburn_hooch")
    @burn_ember_color = prof.fire_mid_color
    Dialog::WizardVoices.trigger_killing_spider!

    spawned_item : WorldIngredient? = nil
    if Godot::Bridge.init_done?
      if (s = @spider_sprite) && !s.pointer.null? && s.alive?
        s.set_visible(false)
      end
      if (hb = @web_hit_body) && !hb.pointer.null? && hb.alive?
        hb.set_collision_layer(0_u32)
      end

      dest_parent = resolve_drop_parent(parent_override)
      if (dp = dest_parent) && !dp.pointer.null? && dp.alive?
        w_spider = Godot.create(WorldIngredient)
        w_spider.set_name("HarvestedSpider")
        w_spider.ingredient_id = "spider"
        dp.add_child(w_spider)

        drop_pos = spider_world_position + @slot_geometry.normal * 0.14_f32
        if w_spider.is_inside_tree
          w_spider.global_position = drop_pos
        else
          w_spider.position = drop_pos
        end
        w_spider.rebuild_visuals!

        away = drop_pos - burn_origin
        away_dir = away.length_squared > 1e-4_f32 ? away.normalized : @slot_geometry.normal
        drop_vel = @slot_geometry.normal * 0.85_f32 + away_dir * 0.65_f32 + Vector3.new(0.0_f32, -1.15_f32, 0.0_f32)
        w_spider.set_linear_velocity(drop_vel)
        w_spider.set_angular_velocity(Vector3.new(
          (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 3.8_f32,
          (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 3.8_f32,
          (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 3.8_f32
        ))
        spawned_item = w_spider

        # Spawn Soulantern fire tongues directly across the burning cobweb strands!
        closest_pt = @slot_geometry.closest_point_on_web(burn_origin)
        flame_points = StaticArray[
          @slot_geometry.center + @slot_geometry.normal * 0.03_f32,
          (@slot_geometry.center + closest_pt) * 0.5_f32 + @slot_geometry.normal * 0.03_f32,
        ]
        flame_scale = (Math.min(@slot_geometry.half_width, @slot_geometry.half_height) * 0.44_f32).clamp(0.28_f32, 0.68_f32)
        @burn_fire_patches.clear
        flame_points.each_with_index do |fpt, idx|
          fp = Godot.create(PotionFirePatch)
          next if fp.pointer.null?
          fp.set_name("WebBurnFire_#{idx}")
          fp.play_burn_sound = false
          fp.warmup_silent_mode = true
          fp.configure_from_profile!(prof)
          fp.target_scale = flame_scale * (idx == 0 ? 1.0_f32 : 0.82_f32)
          fp.burn_duration = 0.52_f32
          fp.fade_duration = 0.38_f32
          dp.add_child(fp)
          fp.align_to_surface!(fpt, @slot_geometry.normal, idx.to_f32 * 1.15_f32)
          @burn_fire_patches << fp
        end
      end
    end

    apply_web_burn_visuals!
    if !@pointer.null? && alive?
      emit(spider_harvested, @slot_geometry.slot_key)
    end
    spawned_item
  end

  def step_burn!(dt : Float32) : Bool
    return false if !@burning || dt <= 0.0_f32
    @burn_elapsed += dt
    @burn_progress = (@burn_elapsed / WEB_BURN_DURATION).clamp(0.0_f32, 1.0_f32)
    apply_web_burn_visuals!
    if @burn_progress >= 1.0_f32
      @burning = false
      if !@pointer.null? && alive?
        queue_free
      end
      return true
    end
    false
  end

  private def apply_web_burn_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    mat = @web_material
    return unless mat && !mat.pointer.null? && mat.alive?

    t = @burn_progress.clamp(0.0_f32, 1.0_f32)
    ember = @burn_ember_color
    col = if t < 0.42_f32
            k = (t / 0.42_f32).clamp(0.0_f32, 1.0_f32)
            Color.new(
              1.0_f32 + (ember.r.to_f32 - 1.0_f32) * k,
              0.92_f32 + (ember.g.to_f32 - 0.92_f32) * k,
              0.80_f32 + (ember.b.to_f32 - 0.80_f32) * k,
              1.0_f32
            )
          else
            k = ((t - 0.42_f32) / 0.58_f32).clamp(0.0_f32, 1.0_f32)
            Color.new(
              ember.r.to_f32 + (0.08_f32 - ember.r.to_f32) * k,
              ember.g.to_f32 + (0.04_f32 - ember.g.to_f32) * k,
              ember.b.to_f32 + (0.03_f32 - ember.b.to_f32) * k,
              1.0_f32
            )
          end
    eased = t * t * (3.0_f32 - 2.0_f32 * t)
    scissor = (0.12_f32 + 0.86_f32 * eased).clamp(0.12_f32, 0.98_f32)
    mat.set("albedo_color", col)
    mat.set("alpha_scissor_threshold", scissor.to_f64)
  end

  def rebuild_visuals! : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    # 1. Double-sided alpha-scissor Web Mesh on Visual Layer 1
    mi = get_node_or_null("WebMesh").try(&.godot_as?(Godot::MeshInstance3D))
    if mi.nil? || !mi.not_nil!.alive?
      mi = Godot.create(Godot::MeshInstance3D)
      mi.set_name("WebMesh")
      add_child(mi)
    end
    m_inst = mi.not_nil!
    m_inst.set_transform(Transform3D.new(Basis::IDENTITY, Vector3.new(0.0_f32, 0.0_f32, 0.006_f32)))
    m_inst.set_layer_mask(1_u32)
    m_inst.set("cast_shadow", 0_i64)
    m_inst.set_visible(true)

    mesh_to_use = @authored_local_mesh || Alchemy.build_fallback_quad_mesh(@slot_geometry.half_width, @slot_geometry.half_height)
    m_inst.set_mesh(mesh_to_use)

    mat = @web_material || Alchemy.build_web_material
    @web_material = mat
    m_inst.set_material_override(mat)
    @web_mesh_instance = m_inst

    # 2. Thin `Destroyable` (Layer 3 = 4) hit body so tossed `Bombshine` detonates right on the web plane
    hb = get_node_or_null("WebHitBody").try(&.godot_as?(Godot::StaticBody3D))
    if hb.nil? || !hb.not_nil!.alive?
      hb = Godot.create(Godot::StaticBody3D)
      hb.set_name("WebHitBody")
      add_child(hb)
    end
    body = hb.not_nil!
    body.set_transform(Transform3D::IDENTITY)
    body.set_collision_layer(Alchemy::DESTROYABLE_COLLISION_LAYER)
    body.set_collision_mask(0_u32)

    col = body.get_node_or_null("WebCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if col.nil? || !col.not_nil!.alive?
      col = Godot.create(Godot::CollisionShape3D)
      col.set_name("WebCollider")
      body.add_child(col)
    end
    box = Godot::BoxShape3D.create
    box.size = Vector3.new(@slot_geometry.half_width * 2.0_f32, @slot_geometry.half_height * 2.0_f32, 0.08_f32)
    col.not_nil!.set_shape(box)
    col.not_nil!.set_transform(Transform3D::IDENTITY)
    @web_hit_body = body

    # 3. Flat in-plane Spider Sprite (`res://textures/spider/spider.png`)
    sp = get_node_or_null("SpiderSprite").try(&.godot_as?(Godot::Sprite3D))
    if sp.nil? || !sp.not_nil!.alive?
      sp = Godot.create(Godot::Sprite3D)
      sp.set_name("SpiderSprite")
      add_child(sp)
    end
    s = sp.not_nil!
    s.set_draw_flag(Godot::SpriteBase3D::DrawFlags::FlagDoubleSided, true)
    s.set_alpha_cut_mode(Godot::SpriteBase3D::AlphaCutMode::AlphaCutDiscard)
    s.call("set_texture_filter", 0_i64) # TEXTURE_FILTER_NEAREST
    s.call("set_billboard_mode", 0_i64) # Flat parallel to web plane!

    tex = Alchemy.load_texture_safe(Alchemy::WEB_SPIDER_TEX_PATH) ||
          Alchemy::PlaceholderTextures.for_color("web_spider", Color.new(0.12_f32, 0.08_f32, 0.14_f32, 1.0_f32), 32)
    if t = tex
      s.set_texture(t)
      max_dim = Math.max(Math.max(t.get_width.to_f32, t.get_height.to_f32), 1.0_f32)
      ext = @spider_world_size.clamp(0.15_f32, 2.0_f32)
      s.call("set_pixel_size", (ext / max_dim).to_f64)
    end
    @spider_sprite = s
    apply_spider_visual_transform!
  end

  private def choose_next_radial_move! : Void
    if @radial_frac < 0.22_f32
      # Near the web hub: pick a fresh radial spoke and scuttle outward!
      @target_spoke_angle = (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * Math::PI.to_f32
      @spoke_angle = @target_spoke_angle if @radial_frac < 0.08_f32
      @target_radial_frac = (0.35_f32 + @rng.next_float.to_f32 * 0.58_f32).clamp(0.25_f32, 0.95_f32)
    elsif @rng.next_float.to_f32 < 0.58_f32
      # Return radially toward the center hub (with slight spoke wiggle)
      @target_spoke_angle = wrap_angle(@spoke_angle + (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.18_f32)
      @target_radial_frac = (@rng.next_float.to_f32 * 0.22_f32).clamp(0.02_f32, 0.25_f32)
    else
      # Short radial hop / sidestep along the web threads
      @target_spoke_angle = wrap_angle(@spoke_angle + (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.42_f32)
      delta_r = (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.35_f32
      @target_radial_frac = (@radial_frac + delta_r).clamp(0.08_f32, 0.94_f32)
    end

    @target_jitter = Vector2.new(
      (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.04_f32,
      (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.04_f32
    )

    moving_outward = @target_radial_frac >= @radial_frac
    travel_heading = moving_outward ? @target_spoke_angle : wrap_angle(@target_spoke_angle + Math::PI.to_f32)
    heading_jitter = (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * 0.30_f32
    @target_rotation = wrap_angle(travel_heading - Math::PI.to_f32 * 0.5_f32 + heading_jitter)
  end

  private def sync_spider_local_pos! : Void
    ext = max_spider_extents
    raw_x = Math.cos(@spoke_angle).to_f32 * (@radial_frac * ext.x) + @jitter_offset.x
    raw_y = Math.sin(@spoke_angle).to_f32 * (@radial_frac * ext.y) + @jitter_offset.y

    # Strictly clamp within the elliptical web radius so legs never leave the brush bounds
    nx = raw_x / ext.x
    ny = raw_y / ext.y
    norm_sq = nx * nx + ny * ny
    if norm_sq > 1.0_f32
      inv = 1.0_f32 / Math.sqrt(norm_sq).to_f32
      raw_x *= inv
      raw_y *= inv
    end
    @spider_local_pos = Vector2.new(raw_x, raw_y)
  end

  private def apply_spider_visual_transform! : Void
    return if @pointer.null? || !alive?
    if (s = @spider_sprite) && !s.pointer.null? && s.alive?
      s.set_position(Vector3.new(@spider_local_pos.x, @spider_local_pos.y, 0.03_f32))
      s.set_rotation(Vector3.new(0.0_f32, 0.0_f32, @spider_rotation))
    end
  end

  private def resolve_drop_parent(parent_override : Godot::Node?) : Godot::Node?
    if po = parent_override
      return po if !po.pointer.null? && po.alive?
    end
    if !@pointer.null? && alive?
      if is_inside_tree && (t = get_tree) && !t.pointer.null? && t.alive?
        if (cs = t.get_current_scene) && !cs.pointer.null? && cs.alive?
          return cs
        end
      end
      if (p = get_parent) && !p.pointer.null? && p.alive?
        if (gp = p.get_parent) && !gp.pointer.null? && gp.alive?
          return gp
        end
        return p
      end
    end
    nil
  end

  private def player_paused? : Bool
    return false if @pointer.null? || !alive? || !is_inside_tree
    if (t = get_tree) && !t.pointer.null? && t.alive?
      if (cs = t.get_current_scene) && !cs.pointer.null? && cs.alive?
        if p = cs.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))
          return p.game_state != SUCC::GameState::PLAYING if p.alive?
        end
      end
    end
    false
  rescue
    false
  end

  private def wrap_angle(a : Float32) : Float32
    Math.atan2(Math.sin(a), Math.cos(a)).to_f32
  end
end

# ==============================================================================
# SpiderWebManager — Off-Screen `web_position_*` Spawner & Blast Registry
# ==============================================================================
node SpiderWebManager < Node3D do
  signal web_spawned(slot_name : String)
  signal spider_knocked_down(slot_name : String)

  @[Export(range: 1.0_f32..300.0_f32, step: 1.0_f32)]
  property spawn_interval_sec : Float32 = 60.0_f32

  @[Export(range: 0.0_f32..60.0_f32, step: 0.5_f32)]
  property spawn_jitter_sec : Float32 = 15.0_f32

  # Maximum allowed dot product `cam_fwd.dot((pt - cam_pos).normalized)` across ALL 5 points
  # (center + 4 corners) of a web quad for the player to count as looking away (`0.10` ≈ >84° off-axis).
  @[Export(range: -0.90_f32..0.50_f32, step: 0.05_f32)]
  property max_look_dot : Float32 = 0.10_f32

  getter time_until_next_spawn : Float32 = 60.0_f32

  struct RegisteredSlot
    property geometry : Alchemy::WebSlotGeometry
    property local_mesh : Godot::ArrayMesh?

    def initialize(@geometry : Alchemy::WebSlotGeometry, @local_mesh : Godot::ArrayMesh? = nil)
    end
  end

  @slots : ::Array(RegisteredSlot) = [] of RegisteredSlot
  @seen_slot_keys : Set(String) = Set(String).new
  @active_webs : Hash(String, SpiderWeb) = Hash(String, SpiderWeb).new
  @rng : Random = Random.new
  @rescan_accum : Float32 = 0.0_f32

  def self.find_in_scene(context : Godot::Node?) : SpiderWebManager?
    return nil unless context && !context.pointer.null? && context.alive?
    root : Godot::Node? = nil
    if context.is_inside_tree && (t = context.get_tree) && !t.pointer.null? && t.alive?
      cs = t.get_current_scene
      root = cs if !cs.pointer.null? && cs.alive?
    end
    if root.nil?
      cur : Godot::Node = context
      while (p = cur.get_parent) && !p.pointer.null? && p.alive?
        cur = p
      end
      root = cur
    end
    return nil unless r = root
    if direct = r.get_node_or_null("SpiderWebManager").try(&.godot_as?(SpiderWebManager))
      return direct if direct.alive?
    end
    (r * "**").each do |n|
      if mgr = n.godot_as?(SpiderWebManager)
        return mgr if mgr.alive?
      end
    end
    nil
  end

  def registered_slot_count : Int32
    @slots.size
  end

  def active_web_count : Int32
    prune_dead_webs!
    @active_webs.size
  end

  def active_webs : ::Array(SpiderWeb)
    prune_dead_webs!
    @active_webs.values
  end

  def slot_occupied?(slot_key : String) : Bool
    prune_dead_webs!
    @active_webs.has_key?(slot_key)
  end

  def seed_rng!(seed : Int64 | UInt64) : Void
    @rng = Random.new(seed.to_u64!)
  end

  def set_spawn_timer!(seconds : Float32) : Void
    @time_until_next_spawn = Math.max(0.0_f32, seconds)
  end

  def roll_next_spawn_delay : Float32
    base = Math.max(@spawn_interval_sec, 0.5_f32)
    jit = @spawn_jitter_sec.clamp(0.0_f32, base)
    offset = (@rng.next_float.to_f32 * 2.0_f32 - 1.0_f32) * jit
    Math.max(0.5_f32, base + offset)
  end

  def register_slot_geometry!(geom : Alchemy::WebSlotGeometry, local_mesh : Godot::ArrayMesh? = nil) : Bool
    return false if @seen_slot_keys.includes?(geom.slot_key)
    @seen_slot_keys << geom.slot_key
    @slots << RegisteredSlot.new(geom, local_mesh)
    true
  end

  def clear_registered_slots! : Void
    @slots.clear
    @seen_slot_keys.clear
  end

  # Scans `search_root` (defaulting to the current scene tree) for all TrenchBroom
  # `ReferenceBrush` markers matching `web_position_*`.
  def discover_web_positions!(search_root : Godot::Node? = nil) : Int32
    root = search_root || resolve_scene_search_root
    return 0 unless root && !root.pointer.null? && root.alive?

    added = 0
    (root * "**").each do |n|
      next unless n.alive? && Alchemy.web_position_reference?(n)
      if n3d = n.godot_as?(Godot::Node3D)
        if extracted = Alchemy.extract_web_slot_from_brush(n3d)
          geom, local_mesh = extracted
          added += 1 if register_slot_geometry!(geom, local_mesh)
        end
      end
    end
    added
  end

  # Returns `true` ONLY when the player is genuinely looking away from `geom`
  # (every corner and the center of the web are off-screen & behind `max_look_dot`).
  def player_looking_away?(
    geom : Alchemy::WebSlotGeometry,
    cam_pos : Vector3,
    cam_fwd : Vector3,
    camera : Godot::Camera3D? = nil,
  ) : Bool
    fwd = cam_fwd.length_squared > 1e-6_f32 ? cam_fwd.normalized : Vector3::FORWARD
    live_cam = (camera && !camera.not_nil!.pointer.null? && camera.not_nil!.alive? && camera.not_nil!.is_inside_tree) ? camera : nil

    sample_points = StaticArray[
      geom.center,
      geom.corners[0],
      geom.corners[1],
      geom.corners[2],
      geom.corners[3],
    ]

    sample_points.each do |pt|
      delta = pt - cam_pos
      if delta.length_squared > 1e-5_f32
        dot = fwd.dot(delta.normalized)
        return false if dot > @max_look_dot
      end
      if c = live_cam
        return false if c.is_position_in_frustum(pt)
      end
    end

    true
  end

  def _ready : Void
    @time_until_next_spawn = roll_next_spawn_delay
    unless Godot.editor_hint?
      discover_web_positions!
    end
    set_process(!Godot.editor_hint?) unless @pointer.null? || !alive?
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0_f32
    return if player_paused?

    @rescan_accum += dt
    if @slots.empty? || @rescan_accum >= 2.0_f32
      @rescan_accum = 0.0_f32
      discover_web_positions!
    end

    cam_pos, cam_fwd, cam = resolve_player_view
    step_spawner!(dt, cam_pos, cam_fwd, cam)
  end

  # Advances the spawn timer and spawns at most 1 unseen `SpiderWeb` when due.
  def step_spawner!(
    dt : Float32,
    cam_pos : Vector3,
    cam_fwd : Vector3,
    camera : Godot::Camera3D? = nil,
  ) : SpiderWeb?
    return nil if dt < 0.0_f32
    prune_dead_webs!

    @time_until_next_spawn = Math.max(0.0_f32, @time_until_next_spawn - dt)
    return nil if @time_until_next_spawn > 0.0_f32
    return nil if @slots.empty?

    candidates = [] of RegisteredSlot
    @slots.each do |reg|
      next if @active_webs.has_key?(reg.geometry.slot_key)
      if player_looking_away?(reg.geometry, cam_pos, cam_fwd, camera)
        candidates << reg
      end
    end

    return nil if candidates.empty?

    chosen = candidates[@rng.rand(candidates.size)]
    web = spawn_web_on_slot!(chosen)
    @time_until_next_spawn = roll_next_spawn_delay
    web
  end

  def spawn_web_on_slot!(reg : RegisteredSlot) : SpiderWeb
    seed_u64 = @rng.rand(UInt64)
    web = if !@pointer.null? && alive? && Godot::Bridge.init_done?
            inst = Godot.create(SpiderWeb)
            inst.set_name("SpiderWeb_#{reg.geometry.slot_name}")
            inst.configure_slot!(reg.geometry, reg.local_mesh, seed_u64)
            add_child(inst)
            inst.global_transform = reg.geometry.plane_transform if inst.is_inside_tree
            inst
          else
            inst = SpiderWeb.new
            inst.configure_slot!(reg.geometry, reg.local_mesh, seed_u64)
            inst
          end

    @active_webs[reg.geometry.slot_key] = web
    if !@pointer.null? && alive?
      emit(web_spawned, reg.geometry.slot_name)
    end
    web
  end

  # Evaluates an explosion at `blast_origin` with `blast_radius`, knocking down
  # all active web spiders in range into physical `WorldIngredient` (`"spider"`) items!
  def detonate_at!(
    blast_origin : Vector3,
    blast_radius : Float32,
    drop_parent_override : Godot::Node? = nil,
  ) : ::Array(WorldIngredient)
    prune_dead_webs!
    harvested = [] of WorldIngredient
    rad = Math.max(blast_radius, 0.1_f32)

    to_knock = [] of Tuple(String, SpiderWeb)
    @active_webs.each do |k, web|
      dist_spider = (web.spider_world_position - blast_origin).length
      dist_quad = (web.slot_geometry.closest_point_on_web(blast_origin) - blast_origin).length
      if Math.min(dist_spider, dist_quad) <= rad
        to_knock << {k, web}
      end
    end

    drop_parent = drop_parent_override || resolve_scene_search_root
    to_knock.each do |slot_key, web|
      @active_webs.delete(slot_key)
      slot_nm = web.slot_geometry.slot_name
      if item = web.knock_down!(blast_origin, drop_parent)
        harvested << item
      end
      if !@pointer.null? && alive?
        emit(spider_knocked_down, slot_nm)
      end
    end

    harvested
  end

  # Ignites active cobwebs within a tight `burn_radius` (`1.25m`) around `fire_origin`
  # using `profile`'s Soulantern fire VFX, causing their spiders to fall to the ground!
  def burn_webs_at!(
    fire_origin : Vector3,
    burn_radius : Float32,
    profile : Alchemy::PotionEffectProfile? = nil,
    drop_parent_override : Godot::Node? = nil,
  ) : ::Array(WorldIngredient)
    prune_dead_webs!
    harvested = [] of WorldIngredient
    rad = Math.max(burn_radius, 0.1_f32)

    to_burn = [] of Tuple(String, SpiderWeb)
    @active_webs.each do |k, web|
      next if web.harvested? || web.burning?
      dist_spider = (web.spider_world_position - fire_origin).length
      dist_quad = (web.slot_geometry.closest_point_on_web(fire_origin) - fire_origin).length
      if Math.min(dist_spider, dist_quad) <= rad
        to_burn << {k, web}
      end
    end

    drop_parent = drop_parent_override || resolve_scene_search_root
    to_burn.each do |slot_key, web|
      @active_webs.delete(slot_key)
      slot_nm = web.slot_geometry.slot_name
      if item = web.ignite_and_burn!(fire_origin, profile, drop_parent)
        harvested << item
      end
      if !@pointer.null? && alive?
        emit(spider_knocked_down, slot_nm)
      end
    end

    harvested
  end

  private def prune_dead_webs! : Void
    @active_webs.reject! do |_k, web|
      web.harvested? || (!web.pointer.null? && !web.alive?)
    end
  end

  private def resolve_scene_search_root : Godot::Node?
    return nil if @pointer.null? || !alive?
    if is_inside_tree && (t = get_tree) && !t.pointer.null? && t.alive?
      cs = t.get_current_scene
      return cs if !cs.pointer.null? && cs.alive?
    end
    cur : Godot::Node = self
    while (p = cur.get_parent) && !p.pointer.null? && p.alive?
      cur = p
    end
    cur
  end

  private def resolve_player_view : Tuple(Vector3, Vector3, Godot::Camera3D?)
    if !@pointer.null? && alive? && is_inside_tree
      if (vp = get_viewport) && !vp.pointer.null? && vp.alive?
        cam = vp.get_camera_3d
        if !cam.pointer.null? && cam.alive?
          xf = cam.global_transform
          fwd = (xf.basis * Vector3::FORWARD).normalized
          return {xf.origin, fwd, cam}
        end
      end
      if (root = resolve_scene_search_root)
        if (player = root.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))) && player.alive?
          if (rig = player.camera_rig) && (cam = rig.camera) && !cam.pointer.null? && cam.alive?
            xf = cam.global_transform
            return {xf.origin, (xf.basis * Vector3::FORWARD).normalized, cam}
          end
          pos = player.global_position + Vector3.new(0.0_f32, 1.626_f32, 0.0_f32)
          fwd = (player.global_transform.basis * Vector3::FORWARD).normalized
          return {pos, fwd, nil}
        end
      end
    end
    {Vector3.zero, Vector3::FORWARD, nil}
  end

  private def player_paused? : Bool
    return false if @pointer.null? || !alive? || !is_inside_tree
    if root = resolve_scene_search_root
      if (p = root.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))) && p.alive?
        return p.game_state != SUCC::GameState::PLAYING
      end
    end
    false
  rescue
    false
  end
end
