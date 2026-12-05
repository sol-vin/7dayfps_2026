# Scene, node, 3D UV-facing orientation (`FacingInfo`, `get_facing_info`), TrenchBroom entity
# property parsing, wildcard matching, and brush mesh/collider utilities for `solvin-trenchbroom`.

module Helpers
  extend self

  # Default facing marker material path used in TrenchBroom to designate the front face and UV "up" direction of a brush.
  DEFAULT_FACING_MATERIAL_PATH = "res://textures/special/frame.tres"

  # Default directional water material path used in TrenchBroom (`special/water`).
  DEFAULT_WATER_MATERIAL_PATH = "res://textures/special/water.tres"

  # Default standing / still water material path used in TrenchBroom (`special/water_still`).
  DEFAULT_STILL_WATER_MATERIAL_PATH = "res://textures/special/water_still.tres"

  # Default fast-flowing water material path used in TrenchBroom (`special/water_fast`).
  DEFAULT_FAST_WATER_MATERIAL_PATH = "res://textures/special/water_fast.tres"

  # Default outward-flowing water ripple decal material path used in TrenchBroom (`special/water_ripple`).
  DEFAULT_WATER_RIPPLE_MATERIAL_PATH = "res://textures/special/water_ripple.tres"

  # Full 3D orientation, oriented bounding box dimensions, and material data extracted from a brush
  # painted with `facing_material` (`res://textures/special/frame.tres`) on its front face.
  struct FacingInfo
    getter basis : Godot::Basis
    getter normal : Godot::Vector3
    getter up : Godot::Vector3
    getter right : Godot::Vector3
    getter width : Float32
    getter height : Float32
    getter depth : Float32
    getter local_center : Godot::Vector3
    getter back_face_center : Godot::Vector3
    getter front_face_center : Godot::Vector3
    getter facing_quad_center : Godot::Vector3
    getter facing_quad_size : Godot::Vector2
    getter dominant_material : Godot::Material?
    getter back_material : Godot::Material?
    getter left_right_material : Godot::Material?
    getter other_sides_material : Godot::Material?
    getter top_bottom_material : Godot::Material?
    getter lateral_sides_material : Godot::Material?
    getter mesh_node : Godot::MeshInstance3D?
    getter double_sided_facing : Bool
    getter has_facing_surface : Bool

    def initialize(
      @basis : Godot::Basis,
      @normal : Godot::Vector3,
      @up : Godot::Vector3,
      @right : Godot::Vector3,
      @width : Float32,
      @height : Float32,
      @depth : Float32,
      @local_center : Godot::Vector3,
      @back_face_center : Godot::Vector3,
      @front_face_center : Godot::Vector3,
      @dominant_material : Godot::Material? = nil,
      @mesh_node : Godot::MeshInstance3D? = nil,
      @double_sided_facing : Bool = false,
      facing_quad_center : Godot::Vector3? = nil,
      @has_facing_surface : Bool = true,
      back_material : Godot::Material? = nil,
      facing_quad_size : Godot::Vector2? = nil,
      left_right_material : Godot::Material? = nil,
      other_sides_material : Godot::Material? = nil,
      top_bottom_material : Godot::Material? = nil,
      lateral_sides_material : Godot::Material? = nil
    )
      @facing_quad_center = facing_quad_center || @front_face_center
      @facing_quad_size = facing_quad_size || Godot::Vector2.new(@width, @height)
      @back_material = back_material || @dominant_material
      @left_right_material = left_right_material || @dominant_material
      @other_sides_material = other_sides_material || @back_material || @dominant_material
      @top_bottom_material = top_bottom_material || @dominant_material || @other_sides_material
      @lateral_sides_material = lateral_sides_material || @left_right_material || @back_material || @dominant_material
    end

    def self.materials_distinct?(a : Godot::Material?, b : Godot::Material?) : Bool
      return false unless a && b && a.alive? && b.alive?
      return false if a.pointer == b.pointer
      if a.instance_id != 0_u64 && b.instance_id != 0_u64
        pa = a.get_path.to_s
        pb = b.get_path.to_s
        return pa != pb if !pa.empty? && !pb.empty?
      end
      true
    end

    def primary_rim_material : Godot::Material?
      @top_bottom_material || @dominant_material
    end

    def secondary_rim_material : Godot::Material?
      @left_right_material || @lateral_sides_material || @top_bottom_material || @dominant_material
    end

    def opposite_face_material : Godot::Material?
      @back_material || @dominant_material
    end

    def has_distinct_secondary_rim? : Bool
      FacingInfo.materials_distinct?(secondary_rim_material, primary_rim_material)
    end

    def has_distinct_opposite_face? : Bool
      FacingInfo.materials_distinct?(opposite_face_material, primary_rim_material)
    end

    def cuboid_main_material : Godot::Material?
      @top_bottom_material || @dominant_material
    end

    def cuboid_label_material : Godot::Material?
      @left_right_material || @lateral_sides_material || @top_bottom_material || @dominant_material
    end

    def side_material : Godot::Material?
      @dominant_material
    end

    def rotation : Godot::Vector3
      m12 = @basis.y.z.clamp(-1.0_f32, 1.0_f32)
      pitch = Math.asin(-m12)
      if m12.abs < 0.99999_f32
        yaw = Math.atan2(@basis.x.z, @basis.z.z)
        roll = Math.atan2(@basis.y.x, @basis.y.y)
      else
        yaw = Math.atan2(-@basis.z.x, @basis.x.x)
        roll = 0.0_f32
      end
      Godot::Vector3.new(pitch, yaw, roll)
    end

    def size : Godot::Vector3
      Godot::Vector3.new(@width, @height, @depth)
    end

    def bottom_center : Godot::Vector3
      @local_center - (@up * (@height * 0.5_f32))
    end

    def up_oriented_basis : Godot::Basis
      return @basis unless @has_facing_surface
      y_col = @normal.normalized
      x_raw = @right - (y_col * @right.dot(y_col))
      if x_raw.length_squared < 1e-6_f32
        ref = y_col.y.abs < 0.9_f32 ? Godot::Vector3::UP : Godot::Vector3::RIGHT
        x_raw = ref.cross(y_col)
      end
      x_col = x_raw.normalized
      z_col = x_col.cross(y_col).normalized
      x_col = y_col.cross(z_col).normalized
      Helpers.basis_from_axes(x_col, y_col, z_col)
    end

    def up_oriented_bottom_center : Godot::Vector3
      @has_facing_surface ? @back_face_center : bottom_center
    end

    def up_oriented_size : Godot::Vector3
      @has_facing_surface ? Godot::Vector3.new(@width, @depth, @height) : Godot::Vector3.new(@width, @height, @depth)
    end
  end

  def default_facing_material : Godot::Material?
    if Godot::ResourceLoader.exists(DEFAULT_FACING_MATERIAL_PATH, "")
      return Godot::ResourceLoader.load(DEFAULT_FACING_MATERIAL_PATH, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
    end
    nil
  end

  def default_water_material : Godot::Material?
    if Godot::ResourceLoader.exists(DEFAULT_WATER_MATERIAL_PATH, "")
      return Godot::ResourceLoader.load(DEFAULT_WATER_MATERIAL_PATH, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
    end
    nil
  end

  def default_still_water_material : Godot::Material?
    if Godot::ResourceLoader.exists(DEFAULT_STILL_WATER_MATERIAL_PATH, "")
      return Godot::ResourceLoader.load(DEFAULT_STILL_WATER_MATERIAL_PATH, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
    end
    default_water_material
  end

  def default_fast_water_material : Godot::Material?
    if Godot::ResourceLoader.exists(DEFAULT_FAST_WATER_MATERIAL_PATH, "")
      return Godot::ResourceLoader.load(DEFAULT_FAST_WATER_MATERIAL_PATH, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
    end
    default_water_material
  end

  def default_water_ripple_material : Godot::Material?
    if Godot::ResourceLoader.exists(DEFAULT_WATER_RIPPLE_MATERIAL_PATH, "")
      return Godot::ResourceLoader.load(DEFAULT_WATER_RIPPLE_MATERIAL_PATH, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
    end
    nil
  end

  def special_material(name : String) : Godot::Material?
    clean = name.strip.downcase.lstrip('/')
    return nil if clean.empty?
    path = if clean.starts_with?("res://")
             clean.ends_with?(".tres") ? clean : "#{clean}.tres"
           elsif clean.starts_with?("textures/")
             clean.ends_with?(".tres") ? "res://#{clean}" : "res://#{clean}.tres"
           elsif clean.starts_with?("special/")
             clean.ends_with?(".tres") ? "res://textures/#{clean}" : "res://textures/#{clean}.tres"
           else
             clean.ends_with?(".tres") ? "res://textures/special/#{clean}" : "res://textures/special/#{clean}.tres"
           end
    if Godot::ResourceLoader.exists(path, "")
      return Godot::ResourceLoader.load(path, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
    end
    nil
  end

  def marking_material(color : String) : Godot::Material?
    clean = color.strip.downcase.lstrip('/')
    return nil if clean.empty?
    stem = File.basename(clean, ".tres")
    stem = "marking_#{stem}" unless stem.starts_with?("marking_")
    special_material(stem)
  end

  private INVISIBLE_DEV_STEMS = {
    "trans", "frame", "trigger", "camera", "waypoint", "seam", "sightline", "link",
    "exclude", "ruler", "todo", "wip", "skip", "clip", "origin",
  }

  private STRIPPABLE_HELPER_STEMS = {
    "frame", "trigger", "camera", "waypoint", "seam", "sightline", "link",
    "exclude", "ruler", "todo", "wip", "skip", "clip", "origin",
  }

  @@extra_invisible_dev_stems = Set(String).new

  def register_invisible_dev_stem(stem : String) : Void
    clean = stem.strip.downcase
    @@extra_invisible_dev_stems << clean unless clean.empty?
  end

  def special_surface_stem(surf_name : String, smat_path : String = "") : String
    sn = surf_name.strip.downcase.lstrip('/')
    if sn == "skip" || sn == "clip" || sn == "origin"
      return sn
    end
    if sn.starts_with?("special/") || sn.includes?("/special/")
      return File.basename(sn, File.extname(sn))
    end
    if sn.ends_with?("/skip") || sn.ends_with?("/clip") || sn.ends_with?("/origin") || sn.ends_with?("/frame")
      return File.basename(sn, File.extname(sn))
    end
    mp = smat_path.strip.downcase
    if mp.includes?("/special/") || mp.starts_with?("special/")
      return File.basename(mp, File.extname(mp))
    end
    ""
  end

  def invisible_dev_surface?(surf_name : String, smat_path : String = "") : Bool
    mp = smat_path.strip.downcase
    return true if mp.ends_with?("textures/trans.tres") || mp.ends_with?("special/trans.tres")
    stem = special_surface_stem(surf_name, smat_path)
    return false if stem.empty?
    return false if stem.starts_with?("blockout_") || stem.starts_with?("water")
    return true if stem.starts_with?("marking_")
    INVISIBLE_DEV_STEMS.includes?(stem) || @@extra_invisible_dev_stems.includes?(stem)
  end

  def strippable_helper_surface?(surf_name : String, smat_path : String = "") : Bool
    stem = special_surface_stem(surf_name, smat_path)
    return false if stem.empty?
    return true if stem.starts_with?("marking_")
    STRIPPABLE_HELPER_STEMS.includes?(stem)
  end

  def surface_matches_special_pattern?(surf_name : String, smat_path : String, pattern : String) : Bool
    pat_stem = File.basename(pattern.strip.downcase.lstrip('/'), ".tres")
    return false if pat_stem.empty?
    surf_stem = special_surface_stem(surf_name, smat_path)
    return false if surf_stem.empty?
    if pat_stem.ends_with?('*')
      prefix = pat_stem.rstrip('*')
      surf_stem.starts_with?(prefix)
    else
      surf_stem == pat_stem
    end
  end

  def single_sided_surface?(mesh : Godot::ArrayMesh, surf_idx : Int32) : Bool
    return false unless mesh.alive? && surf_idx >= 0 && surf_idx < mesh.get_surface_count
    mdt = Godot.create(Godot::MeshDataTool)
    return false if mdt.create_from_surface(mesh, surf_idx.to_i64) != Godot::Error::Ok
    fc = mdt.get_face_count.to_i32
    return false if fc <= 0

    first_n : Godot::Vector3? = nil
    fc.times do |fi|
      i0 = mdt.get_face_vertex(fi.to_i64, 0_i64)
      fn = mdt.get_face_normal(fi.to_i64)
      vn = mdt.get_vertex_normal(i0)
      if fn.length_squared < 1e-6_f32
        fn = vn
      elsif vn.length_squared > 1e-6_f32 && fn.dot(vn) < 0.0_f32
        fn = -fn
      end
      next if fn.length_squared < 1e-6_f32
      fn = fn.normalized
      if ref_n = first_n
        return false if fn.dot(ref_n) < 0.5_f32
      else
        first_n = fn
      end
    end
    !first_n.nil?
  end

  def blockout_palette_color(stem : String) : String?
    case stem
    when "blockout_white"  then "white"
    when "blockout_grey"   then "light_grey"
    when "blockout_dark"   then "dark_grey"
    when "blockout_blue"   then "blue"
    when "blockout_orange" then "orange"
    else                        nil
    end
  end

  @@ignored_generated_mesh_names : Set(String) = Set{
    "ButtonMesh", "ButtonBaseMesh", "ButtonPlungerMesh", "ForceFieldMesh",
  }
  @@ignored_generated_mesh_prefixes = [] of String
  @@default_keep_collider_names = [
    "CollisionShape", "TriggerShape", "AutoTriggerShape", "GateTriggerShape", "AutoInteractCollider",
  ]
  @@keep_collider_prefixes = [] of String
  @@non_brush_self_mesh_predicates = [] of Proc(Godot::MeshInstance3D, Bool)

  def ignored_generated_mesh_names : Set(String)
    @@ignored_generated_mesh_names
  end

  def default_keep_collider_names : Array(String)
    @@default_keep_collider_names
  end

  def register_generated_mesh_names(*names : String) : Void
    names.each { |n| @@ignored_generated_mesh_names << n unless n.empty? }
  end

  def register_generated_mesh_prefixes(*prefixes : String) : Void
    prefixes.each { |p| @@ignored_generated_mesh_prefixes << p unless p.empty? || @@ignored_generated_mesh_prefixes.includes?(p) }
  end

  def register_keep_collider_names(*names : String) : Void
    names.each { |n| @@default_keep_collider_names << n unless n.empty? || @@default_keep_collider_names.includes?(n) }
  end

  def register_keep_collider_prefixes(*prefixes : String) : Void
    prefixes.each { |p| @@keep_collider_prefixes << p unless p.empty? || @@keep_collider_prefixes.includes?(p) }
  end

  def register_non_brush_self_mesh_predicate(&block : Godot::MeshInstance3D -> Bool) : Void
    @@non_brush_self_mesh_predicates << block
  end

  # Finds the generated `FuncGodot` brush `MeshInstance3D` child under `node` (ignoring registered procedural child meshes).
  def find_brush_mesh_instance(node : Godot::Node?) : Godot::MeshInstance3D?
    return nil unless node && node.alive?
    count = node.get_child_count
    count.times do |i|
      if ch = node.get_child(i)
        next unless ch.alive?
        if mi = ch.godot_as?(Godot::MeshInstance3D)
          cname = mi.get_name.to_s
          next if @@ignored_generated_mesh_names.includes?(cname)
          next if @@ignored_generated_mesh_prefixes.any? { |pfx| cname.starts_with?(pfx) }
          return mi
        end
      end
    end
    if mi = node.godot_as?(Godot::MeshInstance3D)
      return nil if @@non_brush_self_mesh_predicates.any? { |pred| pred.call(mi) }
      if m = mi.get_mesh
        return mi if m.alive?
      end
    end
    nil
  end

  # Removes any direct `CollisionShape3D` children generated by `FuncGodot` on a brush entity
  # when the entity replaces its raw brush collider with a custom collider.
  def clear_direct_collision_shapes(node : Godot::Node?, keep_names : Array(String) = @@default_keep_collider_names) : Void
    return unless node && node.alive?
    use_default_prefixes = keep_names.same?(@@default_keep_collider_names)
    to_remove = [] of Godot::Node
    node.children.each do |ch|
      next unless ch.alive?
      if cs = ch.godot_as?(Godot::CollisionShape3D)
        cname = cs.get_name.to_s
        next if keep_names.includes?(cname)
        next if use_default_prefixes && @@keep_collider_prefixes.any? { |pfx| cname.starts_with?(pfx) }
        next if keep_names.includes?("WaterCollider") && cname.starts_with?("WaterCollider_")
        to_remove << cs
      end
    end
    to_remove.each do |cs|
      next unless cs.alive?
      node.remove_child(cs)
      cs.queue_free
    end
  end

  @@texture_search_directories = [
    "res://textures",
    "res://textures/gradients",
    "res://textures/full",
    "res://textures/glass",
  ]

  def texture_search_directories : Array(String)
    @@texture_search_directories
  end

  def register_texture_directory(dir_res_path : String) : Void
    clean = dir_res_path.strip.rstrip('/')
    @@texture_search_directories << clean unless clean.empty? || @@texture_search_directories.includes?(clean)
  end

  # Loads a material resource matching a TrenchBroom texture/surface name across registered texture directories.
  def load_texture_material_by_name(surf_name : String) : Godot::Material?
    clean = surf_name.strip
    return nil if clean.empty?
    if clean.starts_with?("res://")
      p = clean.ends_with?(".tres") || clean.ends_with?(".material") || clean.ends_with?(".res") ? clean : "#{clean}.tres"
      if Godot::ResourceLoader.exists(p, "")
        if mat = Godot::ResourceLoader.load(p, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
          return mat if mat.alive?
        end
      end
      return nil
    end

    @@texture_search_directories.each do |dir|
      path = "#{dir}/#{clean}.tres"
      if Godot::ResourceLoader.exists(path, "")
        if mat = Godot::ResourceLoader.load(path, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
          return mat if mat.alive?
        end
      end
    end
    nil
  end

  def resolve_material_override(spec : String) : Godot::Material?
    clean = spec.strip
    return nil if clean.empty?
    if loaded = load_texture_material_by_name(clean)
      return loaded
    end
    SolvinTrenchbroom::Hooks.resolve_named_material(clean)
  end

  def resolve_override_material(
    brush_mat : Godot::Material?,
    color_override : String,
    style_hint : String = "",
    fallback_color : String = "white"
  ) : Godot::Material?
    if hooked = SolvinTrenchbroom::Hooks.resolve_override_material(brush_mat, color_override, style_hint, fallback_color)
      return hooked
    end
    c_clean = color_override.strip
    if !c_clean.empty? && c_clean != "none" && c_clean != "auto" && c_clean != "0" && !c_clean.starts_with?("None")
      if m = resolve_material_override(c_clean)
        return m
      end
    end
    return brush_mat if brush_mat && brush_mat.alive?
    fb_clean = fallback_color.strip
    return nil if fb_clean.empty? || fb_clean == "none" || fb_clean == "auto"
    resolve_material_override(fb_clean)
  end

  def material_ptr_hash(mat : Godot::Material?) : UInt64
    (mat && mat.alive?) ? mat.pointer.address : 0_u64
  end

  def surface_material_for(mesh_node : Godot::MeshInstance3D, mesh : Godot::Mesh, s : Int64) : Godot::Material?
    if over_s = mesh_node.get_surface_override_material(s)
      return over_s if over_s.alive?
    end
    if over_m = mesh_node.get_material_override
      return over_m if over_m.alive?
    end
    if surf_m = mesh.surface_get_material(s)
      return surf_m if surf_m.alive?
    end
    if am = mesh.godot_as?(Godot::ArrayMesh)
      sname = am.surface_get_name(s).to_s
      if !sname.empty?
        return load_texture_material_by_name(sname)
      end
    end
    nil
  end

  def materials_match_facing?(surf_mat : Godot::Material?, facing_material : Godot::Material?) : Bool
    return false unless surf_mat && surf_mat.alive?
    surf_path = surf_mat.get_path
    if fm = facing_material
      if fm.alive?
        return true if surf_mat.pointer == fm.pointer
        fm_path = fm.get_path
        return true if !fm_path.empty? && surf_path == fm_path
      end
    end
    return true if surf_path.ends_with?("special/frame.tres") || surf_path.ends_with?("/frame.tres")
    false
  end

  def cache_facing_info!(node : Godot::Node, info : FacingInfo) : Void
    return unless node.alive?
    node.set_meta("facing_has_cache", true)
    node.set_meta("facing_right", info.right)
    node.set_meta("facing_up", info.up)
    node.set_meta("facing_normal", info.normal)
    node.set_meta("facing_width", info.width.to_f64)
    node.set_meta("facing_height", info.height.to_f64)
    node.set_meta("facing_depth", info.depth.to_f64)
    node.set_meta("facing_local_center", info.local_center)
    node.set_meta("facing_back_center", info.back_face_center)
    node.set_meta("facing_front_center", info.front_face_center)
    node.set_meta("facing_quad_center", info.facing_quad_center)
    node.set_meta("facing_quad_width", info.facing_quad_size.x.to_f64)
    node.set_meta("facing_quad_height", info.facing_quad_size.y.to_f64)
    node.set_meta("facing_double_sided", info.double_sided_facing)
    node.set_meta("facing_has_surface", info.has_facing_surface)
    if dom = info.dominant_material
      if dom.alive? && !dom.get_path.empty?
        node.set_meta("facing_dominant_material_path", dom.get_path)
      end
    end
    if bmat = info.back_material
      if bmat.alive? && !bmat.get_path.empty?
        node.set_meta("facing_back_material_path", bmat.get_path)
      end
    end
    if lrmat = info.left_right_material
      if lrmat.alive? && !lrmat.get_path.empty?
        node.set_meta("facing_left_right_material_path", lrmat.get_path)
      end
    end
    if osmat = info.other_sides_material
      if osmat.alive? && !osmat.get_path.empty?
        node.set_meta("facing_other_sides_material_path", osmat.get_path)
      end
    end
    if tbmat = info.top_bottom_material
      if tbmat.alive? && !tbmat.get_path.empty?
        node.set_meta("facing_top_bottom_material_path", tbmat.get_path)
      end
    end
    if lsmat = info.lateral_sides_material
      if lsmat.alive? && !lsmat.get_path.empty?
        node.set_meta("facing_lateral_sides_material_path", lsmat.get_path)
      end
    end
  end

  def basis_from_axes(col_x : Godot::Vector3, col_y : Godot::Vector3, col_z : Godot::Vector3) : Godot::Basis
    Godot::Basis.new(
      Godot::Vector3.new(col_x.x, col_y.x, col_z.x),
      Godot::Vector3.new(col_x.y, col_y.y, col_z.y),
      Godot::Vector3.new(col_x.z, col_y.z, col_z.z)
    )
  end

  def load_cached_facing_info(node : Godot::Node?, mesh_node : Godot::MeshInstance3D? = nil) : FacingInfo?
    return nil unless node && node.alive?
    return nil unless node.has_meta("facing_has_cache")

    right = node.get_meta_vector3("facing_right")
    up = node.get_meta_vector3("facing_up")
    normal = node.get_meta_vector3("facing_normal")
    return nil if normal.length_squared < 1e-6_f32

    basis = basis_from_axes(right, up, normal)
    width = node.get_meta_f64("facing_width").to_f32
    height = node.get_meta_f64("facing_height").to_f32
    depth = node.get_meta_f64("facing_depth").to_f32
    local_center = node.get_meta_vector3("facing_local_center")
    back_center = node.get_meta_vector3("facing_back_center")
    front_center = node.get_meta_vector3("facing_front_center")
    quad_center = node.has_meta("facing_quad_center") ? node.get_meta_vector3("facing_quad_center") : front_center
    quad_w = node.has_meta("facing_quad_width") ? node.get_meta_f64("facing_quad_width").to_f32 : width
    quad_h = node.has_meta("facing_quad_height") ? node.get_meta_f64("facing_quad_height").to_f32 : height
    quad_size = Godot::Vector2.new(quad_w, quad_h)
    double_sided = node.has_meta("facing_double_sided") ? (node.call_bool("get_meta", "facing_double_sided") rescue false) : false
    has_surf = node.has_meta("facing_has_surface") ? (node.call_bool("get_meta", "facing_has_surface") rescue true) : true

    dom_mat : Godot::Material? = nil
    if node.has_meta("facing_dominant_material_path")
      mpath = node.get_meta_str("facing_dominant_material_path")
      if !mpath.empty? && Godot::ResourceLoader.exists(mpath, "")
        dom_mat = Godot::ResourceLoader.load(mpath, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
      end
    end

    back_mat : Godot::Material? = nil
    if node.has_meta("facing_back_material_path")
      bpath = node.get_meta_str("facing_back_material_path")
      if !bpath.empty? && Godot::ResourceLoader.exists(bpath, "")
        back_mat = Godot::ResourceLoader.load(bpath, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
      end
    end
    back_mat ||= dom_mat

    lr_mat : Godot::Material? = nil
    if node.has_meta("facing_left_right_material_path")
      lrpath = node.get_meta_str("facing_left_right_material_path")
      if !lrpath.empty? && Godot::ResourceLoader.exists(lrpath, "")
        lr_mat = Godot::ResourceLoader.load(lrpath, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
      end
    end
    lr_mat ||= dom_mat

    os_mat : Godot::Material? = nil
    if node.has_meta("facing_other_sides_material_path")
      ospath = node.get_meta_str("facing_other_sides_material_path")
      if !ospath.empty? && Godot::ResourceLoader.exists(ospath, "")
        os_mat = Godot::ResourceLoader.load(ospath, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
      end
    end
    os_mat ||= back_mat || dom_mat

    tb_mat : Godot::Material? = nil
    if node.has_meta("facing_top_bottom_material_path")
      tbpath = node.get_meta_str("facing_top_bottom_material_path")
      if !tbpath.empty? && Godot::ResourceLoader.exists(tbpath, "")
        tb_mat = Godot::ResourceLoader.load(tbpath, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
      end
    end
    tb_mat ||= dom_mat || os_mat

    ls_mat : Godot::Material? = nil
    if node.has_meta("facing_lateral_sides_material_path")
      lspath = node.get_meta_str("facing_lateral_sides_material_path")
      if !lspath.empty? && Godot::ResourceLoader.exists(lspath, "")
        ls_mat = Godot::ResourceLoader.load(lspath, "", Godot::ResourceLoader::CacheMode::CacheModeReuse).try(&.godot_as?(Godot::Material))
      end
    end
    ls_mat ||= lr_mat || back_mat || dom_mat

    FacingInfo.new(
      basis: basis,
      normal: normal,
      up: up,
      right: right,
      width: width,
      height: height,
      depth: depth,
      local_center: local_center,
      back_face_center: back_center,
      front_face_center: front_center,
      dominant_material: dom_mat,
      mesh_node: mesh_node,
      double_sided_facing: double_sided,
      facing_quad_center: quad_center,
      has_facing_surface: has_surf,
      back_material: back_mat,
      facing_quad_size: quad_size,
      left_right_material: lr_mat,
      other_sides_material: os_mat,
      top_bottom_material: tb_mat,
      lateral_sides_material: ls_mat
    )
  end

  def get_facing_info(
    node : Godot::Node?,
    facing_material : Godot::Material? = nil,
    allow_unfaced_fallback : Bool = false,
    fallback_facing_names : Array(String) = [] of String
  ) : FacingInfo?
    return nil unless node && node.alive?

    mesh_node = find_brush_mesh_instance(node)
    if !mesh_node
      return load_cached_facing_info(node)
    end

    mesh = mesh_node.get_mesh.try(&.godot_as?(Godot::ArrayMesh))
    if !mesh || !mesh.alive? || mesh.get_surface_count <= 0
      return load_cached_facing_info(node)
    end

    explicit_facing_mat = (facing_material && facing_material.alive?) ? facing_material : nil
    target_facing_mat = explicit_facing_mat || default_facing_material
    target_path = target_facing_mat ? target_facing_mat.get_path : ""
    target_is_water = target_path.ends_with?("special/water.tres") || target_path.ends_with?("special/water_still.tres") || target_path.ends_with?("special/water_fast.tres") || target_path.ends_with?("special/water_ripple.tres")
    target_is_explicit_non_frame = !explicit_facing_mat.nil? && !target_is_water && !target_path.ends_with?("special/frame.tres") && !target_path.ends_with?("/frame.tres")
    explicit_stem = target_is_explicit_non_frame && !target_path.empty? ? File.basename(target_path.downcase, ".tres") : ""

    surf_count = mesh.get_surface_count.to_i32
    facing_surf_idx = -1
    frame_surf_idx = -1
    detected_still_water = false
    detected_fast_water = false
    dominant_mat : Godot::Material? = nil

    surf_count.times do |s|
      smat = surface_material_for(mesh_node, mesh, s.to_i64)
      surf_name = mesh.surface_get_name(s.to_i64).to_s
      smat_path = (smat && smat.alive?) ? smat.get_path : ""
      is_frame = surf_name == "special/frame" || surf_name.ends_with?("/frame") || smat_path.ends_with?("special/frame.tres")
      is_still_water_surf = target_is_water && (surf_name == "special/water_still" || surf_name.ends_with?("/water_still") || smat_path.ends_with?("special/water_still.tres"))
      is_fast_water_surf = target_is_water && (surf_name == "special/water_fast" || surf_name.ends_with?("/water_fast") || smat_path.ends_with?("special/water_fast.tres"))
      is_ripple_water_surf = target_is_water && (surf_name == "special/water_ripple" || surf_name.ends_with?("/water_ripple") || smat_path.ends_with?("special/water_ripple.tres"))
      is_water_surf = target_is_water && (is_still_water_surf || is_fast_water_surf || is_ripple_water_surf || surf_name == "special/water" || surf_name.ends_with?("/water") || smat_path.ends_with?("special/water.tres"))

      is_facing = if target_is_explicit_non_frame
                    exact_ptr = smat && smat.alive? && target_facing_mat && smat.pointer == target_facing_mat.not_nil!.pointer
                    exact_path = !target_path.empty? && smat_path == target_path
                    exact_name = !explicit_stem.empty? && surface_matches_special_pattern?(surf_name, smat_path, explicit_stem)
                    !!(exact_ptr || exact_path || exact_name)
                  else
                    materials_match_facing?(smat, target_facing_mat) || is_frame || is_water_surf
                  end

      detected_still_water = true if is_still_water_surf
      detected_fast_water = true if is_fast_water_surf
      frame_surf_idx = s if is_frame && frame_surf_idx < 0
      if is_facing
        facing_surf_idx = s if facing_surf_idx < 0
      elsif dominant_mat.nil? && smat && smat.alive? && !invisible_dev_surface?(surf_name, smat_path)
        dominant_mat = smat
      end
    end
    if target_is_water
      node.set_meta("facing_is_still_water", detected_still_water)
      node.set_meta("facing_is_fast_water", detected_fast_water)
    end
    if frame_surf_idx >= 0 && !target_is_explicit_non_frame
      facing_surf_idx = frame_surf_idx
    end

    if facing_surf_idx < 0 && !fallback_facing_names.empty?
      fallback_facing_names.each do |pattern|
        break if facing_surf_idx >= 0
        surf_count.times do |s|
          smat = surface_material_for(mesh_node, mesh, s.to_i64)
          surf_name = mesh.surface_get_name(s.to_i64).to_s
          smat_path = (smat && smat.alive?) ? smat.get_path : ""
          if surface_matches_special_pattern?(surf_name, smat_path, pattern) && single_sided_surface?(mesh, s)
            facing_surf_idx = s
            break
          end
        end
      end
    end

    if facing_surf_idx < 0
      if !allow_unfaced_fallback
        if node.has_meta("facing_has_cache")
          return load_cached_facing_info(node, mesh_node)
        end
        return nil
      end
    end

    mdt = Godot.create(Godot::MeshDataTool)
    active_surf_idx = facing_surf_idx >= 0 ? facing_surf_idx : 0
    if mdt.create_from_surface(mesh, active_surf_idx.to_i64) != Godot::Error::Ok
      return load_cached_facing_info(node)
    end

    f_count = mdt.get_face_count.to_i32
    return load_cached_facing_info(node) if f_count <= 0

    avg_normal = Godot::Vector3::ZERO
    avg_uv_up = Godot::Vector3::ZERO
    avg_uv_right = Godot::Vector3::ZERO
    ref_normal : Godot::Vector3? = nil
    double_sided_facing = false

    if facing_surf_idx >= 0
      first_n : Godot::Vector3? = nil
      has_ortho_faces = false
      best_up_n : Godot::Vector3? = nil
      best_up_y = 0.5_f32
      up_face_area = 0.0_f32
      best_side_n : Godot::Vector3? = nil
      best_side_area = 0.0_f32
      f_count.times do |fi|
        i0 = mdt.get_face_vertex(fi.to_i64, 0_i64)
        i1 = mdt.get_face_vertex(fi.to_i64, 1_i64)
        i2 = mdt.get_face_vertex(fi.to_i64, 2_i64)
        p0 = mdt.get_vertex(i0)
        p1 = mdt.get_vertex(i1)
        p2 = mdt.get_vertex(i2)
        area = (p1 - p0).cross(p2 - p0).length
        fn = mdt.get_face_normal(fi.to_i64)
        vn = mdt.get_vertex_normal(i0)
        if fn.length_squared < 1e-6_f32
          fn = vn
        elsif vn.length_squared > 1e-6_f32 && fn.dot(vn) < 0.0_f32
          fn = -fn
        end
        next if fn.length_squared < 1e-6_f32
        fn = fn.normalized
        if fn0 = first_n
          has_ortho_faces = true if fn.dot(fn0).abs < 0.5_f32
        else
          first_n = fn
        end
        if fn.y > 0.5_f32
          up_face_area += area
          if fn.y > best_up_y
            best_up_y = fn.y
            best_up_n = fn
          end
        elsif fn.y.abs < 0.35_f32 && area > best_side_area
          best_side_area = area
          best_side_n = fn
        end
      end
      if has_ortho_faces
        if detected_fast_water && best_side_n && (best_side_area * 2.0_f32) > up_face_area * 1.25_f32
          ref_normal = best_side_n
        elsif best_up_n
          ref_normal = best_up_n
        end
      end

      f_count.times do |fi|
        i0 = mdt.get_face_vertex(fi.to_i64, 0_i64)
        i1 = mdt.get_face_vertex(fi.to_i64, 1_i64)
        i2 = mdt.get_face_vertex(fi.to_i64, 2_i64)

        p0 = mdt.get_vertex(i0)
        p1 = mdt.get_vertex(i1)
        p2 = mdt.get_vertex(i2)

        uv0 = mdt.get_vertex_uv(i0)
        uv1 = mdt.get_vertex_uv(i1)
        uv2 = mdt.get_vertex_uv(i2)

        dp1 = p1 - p0
        dp2 = p2 - p0
        tri_cross = dp1.cross(dp2)
        tri_area_2x = tri_cross.length
        weight = Math.max(tri_area_2x, 1e-6_f32)

        fn = mdt.get_face_normal(fi.to_i64)
        vn = mdt.get_vertex_normal(i0)
        if fn.length_squared < 1e-6_f32
          fn = vn.length_squared > 1e-6_f32 ? vn : (tri_area_2x > 1e-6_f32 ? (tri_cross / tri_area_2x) : Godot::Vector3::BACK)
        elsif vn.length_squared > 1e-6_f32 && fn.dot(vn) < 0.0_f32
          fn = -fn
        end
        fn = fn.normalized

        if rn = ref_normal
          dot_rn = fn.dot(rn)
          if dot_rn < -0.5_f32
            double_sided_facing = true
            next
          elsif dot_rn < 0.2_f32
            next
          end
        else
          ref_normal = fn
        end

        avg_normal = avg_normal + (fn * weight)

        du1 = uv1.x - uv0.x
        dv1 = uv1.y - uv0.y
        du2 = uv2.x - uv0.x
        dv2 = uv2.y - uv0.y
        det = du1 * dv2 - du2 * dv1

        if det.abs > 1e-8_f32
          inv_det = 1.0_f32 / det
          t_u = (dp1 * dv2 - dp2 * dv1) * inv_det
          t_up = (dp1 * du2 - dp2 * du1) * inv_det

          if t_up.length_squared > 1e-8_f32
            avg_uv_up = avg_uv_up + (t_up.normalized * weight)
          end
          if t_u.length_squared > 1e-8_f32
            avg_uv_right = avg_uv_right + (t_u.normalized * weight)
          end
        end
      end
    else
      best_horiz_weight = -1.0_f32
      best_any_weight = -1.0_f32
      best_normal = Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32)
      surf_count.times do |s|
        mdt.clear
        next if mdt.create_from_surface(mesh, s.to_i64) != Godot::Error::Ok
        fc = mdt.get_face_count.to_i32
        fc.times do |fi|
          i0 = mdt.get_face_vertex(fi.to_i64, 0_i64)
          i1 = mdt.get_face_vertex(fi.to_i64, 1_i64)
          i2 = mdt.get_face_vertex(fi.to_i64, 2_i64)
          p0 = mdt.get_vertex(i0)
          p1 = mdt.get_vertex(i1)
          p2 = mdt.get_vertex(i2)
          area = (p1 - p0).cross(p2 - p0).length
          fn = mdt.get_face_normal(fi.to_i64)
          next if fn.length_squared < 1e-6_f32
          fn = fn.normalized
          if fn.y.abs < 0.7_f32 && area > best_horiz_weight
            best_horiz_weight = area
            best_normal = fn
          elsif best_horiz_weight < 0.0_f32 && area > best_any_weight
            best_any_weight = area
            best_normal = fn
          end
        end
      end
      avg_normal = best_normal
    end

    normal = avg_normal.length_squared > 1e-8_f32 ? avg_normal.normalized : Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32)

    up_proj = avg_uv_up - (normal * avg_uv_up.dot(normal))
    if up_proj.length_squared < 1e-6_f32 && avg_uv_right.length_squared > 1e-6_f32
      right_proj = (avg_uv_right - (normal * avg_uv_right.dot(normal))).normalized
      up_proj = normal.cross(right_proj)
    end
    if up_proj.length_squared < 1e-6_f32
      ref_up = normal.dot(Godot::Vector3::UP).abs < 0.98_f32 ? Godot::Vector3::UP : Godot::Vector3.new(0.0_f32, 0.0_f32, -1.0_f32)
      up_proj = ref_up - (normal * ref_up.dot(normal))
    end

    up = up_proj.normalized
    right = up.cross(normal).normalized
    up = normal.cross(right).normalized
    basis = basis_from_axes(right, up, normal)

    min_x = Float32::MAX
    max_x = -Float32::MAX
    min_y = Float32::MAX
    max_y = -Float32::MAX
    min_z = Float32::MAX
    max_z = -Float32::MAX
    has_verts = false

    f_min_x = Float32::MAX
    f_max_x = -Float32::MAX
    f_min_y = Float32::MAX
    f_max_y = -Float32::MAX
    f_min_z = Float32::MAX
    f_max_z = -Float32::MAX
    has_facing_verts = false

    mesh_local_xf = (mesh_node.pointer == node.pointer) ? Godot::Transform3D::IDENTITY : mesh_node.get_transform
    side_weights = Hash(UInt64, Tuple(Godot::Material, Float32)).new
    back_weights = Hash(UInt64, Tuple(Godot::Material, Float32)).new
    left_right_weights = Hash(UInt64, Tuple(Godot::Material, Float32)).new
    other_sides_weights = Hash(UInt64, Tuple(Godot::Material, Float32)).new
    top_bottom_weights = Hash(UInt64, Tuple(Godot::Material, Float32)).new
    lateral_sides_weights = Hash(UInt64, Tuple(Godot::Material, Float32)).new

    surf_count.times do |s|
      mdt.clear
      next if mdt.create_from_surface(mesh, s.to_i64) != Godot::Error::Ok
      vc = mdt.get_vertex_count.to_i32
      smat = surface_material_for(mesh_node, mesh, s.to_i64)
      surf_name = mesh.surface_get_name(s.to_i64).to_s
      smat_path = (smat && smat.alive?) ? smat.get_path : ""
      is_water_surf = target_is_water && (surf_name == "special/water" || surf_name.ends_with?("/water") || surf_name == "special/water_still" || surf_name.ends_with?("/water_still") || surf_name == "special/water_fast" || surf_name.ends_with?("/water_fast") || smat_path.ends_with?("special/water.tres") || smat_path.ends_with?("special/water_still.tres") || smat_path.ends_with?("special/water_fast.tres"))
      is_facing_surf = (s == facing_surf_idx) || (!target_is_explicit_non_frame && (materials_match_facing?(smat, target_facing_mat) || surf_name == "special/frame" || surf_name.ends_with?("/frame") || is_water_surf))
      vc.times do |vi|
        v_local = mesh_local_xf * mdt.get_vertex(vi.to_i64)
        px = v_local.dot(right)
        py = v_local.dot(up)
        pz = v_local.dot(normal)
        min_x = px if px < min_x
        max_x = px if px > max_x
        min_y = py if py < min_y
        max_y = py if py > max_y
        min_z = pz if pz < min_z
        max_z = pz if pz > max_z
        has_verts = true

        if is_facing_surf
          f_min_x = px if px < f_min_x
          f_max_x = px if px > f_max_x
          f_min_y = py if py < f_min_y
          f_max_y = py if py > f_max_y
          f_min_z = pz if pz < f_min_z
          f_max_z = pz if pz > f_max_z
          has_facing_verts = true
        end
      end

      if !is_facing_surf && smat && smat.alive? && !invisible_dev_surface?(surf_name, smat_path)
        mkey = smat.pointer.address
        fc = mdt.get_face_count.to_i32
        fc.times do |fi|
          i0 = mdt.get_face_vertex(fi.to_i64, 0_i64)
          i1 = mdt.get_face_vertex(fi.to_i64, 1_i64)
          i2 = mdt.get_face_vertex(fi.to_i64, 2_i64)
          p0 = mdt.get_vertex(i0)
          p1 = mdt.get_vertex(i1)
          p2 = mdt.get_vertex(i2)
          tri_cross = (p1 - p0).cross(p2 - p0)
          tri_area_2x = tri_cross.length
          w_area = Math.max(tri_area_2x, 1e-6_f32)
          fn = mdt.get_face_normal(fi.to_i64)
          vn = mdt.get_vertex_normal(i0)
          if fn.length_squared < 1e-6_f32
            fn = vn.length_squared > 1e-6_f32 ? vn : (tri_area_2x > 1e-6_f32 ? (tri_cross / tri_area_2x) : Godot::Vector3::BACK)
          elsif vn.length_squared > 1e-6_f32 && fn.dot(vn) < 0.0_f32
            fn = -fn
          end
          fn = fn.normalized
          if fn.dot(normal) < -0.5_f32
            prev = back_weights[mkey]?
            back_weights[mkey] = {smat, (prev ? prev[1] : 0.0_f32) + w_area}
          else
            prev = side_weights[mkey]?
            side_weights[mkey] = {smat, (prev ? prev[1] : 0.0_f32) + w_area}
          end
          if fn.dot(right).abs > 0.5_f32
            prev_lr = left_right_weights[mkey]?
            left_right_weights[mkey] = {smat, (prev_lr ? prev_lr[1] : 0.0_f32) + w_area}
          else
            prev_os = other_sides_weights[mkey]?
            other_sides_weights[mkey] = {smat, (prev_os ? prev_os[1] : 0.0_f32) + w_area}
          end
          if fn.dot(up).abs > 0.5_f32
            prev_tb = top_bottom_weights[mkey]?
            top_bottom_weights[mkey] = {smat, (prev_tb ? prev_tb[1] : 0.0_f32) + w_area}
          elsif fn.dot(normal) >= -0.5_f32
            prev_ls = lateral_sides_weights[mkey]?
            lateral_sides_weights[mkey] = {smat, (prev_ls ? prev_ls[1] : 0.0_f32) + w_area}
          end
        end
      end
    end

    best_side_w = -1.0_f32
    side_mat : Godot::Material? = nil
    side_weights.each_value { |mat_cand, w_cand| if w_cand > best_side_w; best_side_w = w_cand; side_mat = mat_cand; end }

    best_back_w = -1.0_f32
    back_mat : Godot::Material? = nil
    back_weights.each_value { |mat_cand, w_cand| if w_cand > best_back_w; best_back_w = w_cand; back_mat = mat_cand; end }

    best_lr_w = -1.0_f32
    left_right_mat : Godot::Material? = nil
    left_right_weights.each_value { |mat_cand, w_cand| if w_cand > best_lr_w; best_lr_w = w_cand; left_right_mat = mat_cand; end }

    best_os_w = -1.0_f32
    other_sides_mat : Godot::Material? = nil
    other_sides_weights.each_value { |mat_cand, w_cand| if w_cand > best_os_w; best_os_w = w_cand; other_sides_mat = mat_cand; end }

    best_tb_w = -1.0_f32
    top_bottom_mat : Godot::Material? = nil
    top_bottom_weights.each_value { |mat_cand, w_cand| if w_cand > best_tb_w; best_tb_w = w_cand; top_bottom_mat = mat_cand; end }

    best_ls_w = -1.0_f32
    lateral_sides_mat : Godot::Material? = nil
    lateral_sides_weights.each_value { |mat_cand, w_cand| if w_cand > best_ls_w; best_ls_w = w_cand; lateral_sides_mat = mat_cand; end }

    dominant_mat = side_mat || back_mat || dominant_mat
    back_mat ||= dominant_mat
    left_right_mat ||= other_sides_mat || dominant_mat
    other_sides_mat ||= left_right_mat || back_mat || dominant_mat
    top_bottom_mat ||= dominant_mat || other_sides_mat
    lateral_sides_mat ||= left_right_mat || back_mat || dominant_mat

    if !has_verts
      min_x, max_x = -0.5_f32, 0.5_f32
      min_y, max_y = -0.5_f32, 0.5_f32
      min_z, max_z = -0.05_f32, 0.05_f32
    end

    width = Math.max(0.01_f32, max_x - min_x)
    height = Math.max(0.01_f32, max_y - min_y)
    depth = Math.max(0.005_f32, max_z - min_z)

    cx = (min_x + max_x) * 0.5_f32
    cy = (min_y + max_y) * 0.5_f32
    cz = (min_z + max_z) * 0.5_f32

    local_center = (right * cx) + (up * cy) + (normal * cz)
    back_center = (right * cx) + (up * cy) + (normal * min_z)
    front_center = (right * cx) + (up * cy) + (normal * max_z)

    facing_quad_center = if has_facing_verts
      fcx = (f_min_x + f_max_x) * 0.5_f32
      fcy = (f_min_y + f_max_y) * 0.5_f32
      fcz = (f_min_z + f_max_z) * 0.5_f32
      (right * fcx) + (up * fcy) + (normal * fcz)
    else
      front_center
    end

    facing_quad_size = if has_facing_verts
      Godot::Vector2.new(Math.max(0.01_f32, f_max_x - f_min_x), Math.max(0.01_f32, f_max_y - f_min_y))
    else
      Godot::Vector2.new(width, height)
    end

    info = FacingInfo.new(
      basis: basis,
      normal: normal,
      up: up,
      right: right,
      width: width,
      height: height,
      depth: depth,
      local_center: local_center,
      back_face_center: back_center,
      front_face_center: front_center,
      dominant_material: dominant_mat,
      mesh_node: mesh_node,
      double_sided_facing: double_sided_facing,
      facing_quad_center: facing_quad_center,
      has_facing_surface: (facing_surf_idx >= 0),
      back_material: back_mat,
      facing_quad_size: facing_quad_size,
      left_right_material: left_right_mat,
      other_sides_material: other_sides_mat,
      top_bottom_material: top_bottom_mat,
      lateral_sides_material: lateral_sides_mat
    )
    cache_facing_info!(node, info)
    info
  end

  def strip_facing_surface!(
    mesh : Godot::ArrayMesh?,
    mesh_node : Godot::MeshInstance3D? = nil,
    facing_material : Godot::Material? = nil
  ) : Bool
    return false unless mesh && mesh.alive?
    surf_count = mesh.get_surface_count.to_i32
    return false if surf_count <= 0

    target_facing_mat = (facing_material && facing_material.alive?) ? facing_material : default_facing_material
    keep_indices = [] of Tuple(Int32, Godot::Material?, String)
    removed_any = false

    surf_count.times do |s|
      smat = mesh_node && mesh_node.alive? ? surface_material_for(mesh_node, mesh, s.to_i64) : mesh.surface_get_material(s.to_i64)
      surf_name = mesh.surface_get_name(s.to_i64).to_s
      smat_path = (smat && smat.alive?) ? smat.get_path : ""
      is_facing = materials_match_facing?(smat, target_facing_mat) || surf_name == "special/frame" || surf_name.ends_with?("/frame") || strippable_helper_surface?(surf_name, smat_path)
      if is_facing
        removed_any = true
      else
        keep_indices << {s, smat, surf_name}
      end
    end

    return false unless removed_any

    if keep_indices.empty?
      mesh.clear_surfaces
      return true
    end

    temp_mesh = Godot.create(Godot::ArrayMesh)
    st = Godot.create(Godot::SurfaceTool)

    keep_indices.each_with_index do |(s_idx, smat, sname), new_idx|
      st.clear
      st.begin(Godot::Mesh::PrimitiveType::PrimitiveTriangles)
      st.append_from(mesh, s_idx.to_i64, Godot::Transform3D::IDENTITY)
      if smat && smat.alive?
        st.set_material(smat)
      end
      st.commit(temp_mesh)
      if !sname.empty? && new_idx < temp_mesh.get_surface_count
        temp_mesh.surface_set_name(new_idx.to_i64, sname)
      end
    end

    mesh.clear_surfaces
    kept_total = temp_mesh.get_surface_count.to_i32
    kept_total.times do |idx|
      smat = temp_mesh.surface_get_material(idx.to_i64)
      sname = temp_mesh.surface_get_name(idx.to_i64).to_s
      st.clear
      st.begin(Godot::Mesh::PrimitiveType::PrimitiveTriangles)
      st.append_from(temp_mesh, idx.to_i64, Godot::Transform3D::IDENTITY)
      if smat && smat.alive?
        st.set_material(smat)
      end
      st.commit(mesh)
      if !sname.empty? && idx < mesh.get_surface_count
        mesh.surface_set_name(idx.to_i64, sname)
      end
      if mn = mesh_node
        if mn.alive? && idx < mesh.get_surface_count
          mn.call("set_surface_override_material", idx.to_i64, nil)
        end
      end
    end

    true
  end

  def parse_vector3(val : Godot::Variant, fallback : Godot::Vector3 = Godot::Vector3::ZERO) : Godot::Vector3
    case r = val.raw
    when Godot::Vector3
      return r
    when Godot::Vector3i
      return Godot::Vector3.new(r.x.to_f32, r.y.to_f32, r.z.to_f32)
    when String
      raw = r.strip
      return fallback if raw.empty?
      parts = raw.split(/[\s,]+/).compact_map(&.to_f32?)
      if parts.size >= 3
        return Godot::Vector3.new(parts[0], parts[1], parts[2])
      end
    end
    fallback
  end

  def parse_float(val : Godot::Variant, fallback : Float32 = 0.0_f32) : Float32
    case r = val.raw
    when Float64
      return r.to_f32
    when Int64
      return r.to_f32
    when String
      raw = r.strip
      if !raw.empty?
        if parsed = raw.to_f32?
          return parsed
        end
      end
    end
    fallback
  end

  def parse_int(val : Godot::Variant, fallback : Int32 = 0) : Int32
    case r = val.raw
    when Int64
      return r.to_i32
    when Float64
      return r.round.to_i32
    when String
      raw = r.strip
      if !raw.empty?
        if parsed = raw.to_i32?
          return parsed
        elsif fparsed = raw.to_f32?
          return fparsed.round.to_i32
        end
      end
    end
    fallback
  end

  def parse_int(val : Godot::Variant, fallback : Int64) : Int64
    parse_int64(val, fallback)
  end

  def parse_int64(val : Godot::Variant, fallback : Int64 = 0_i64) : Int64
    case r = val.raw
    when Int64
      return r
    when Float64
      return r.round.to_i64
    when String
      raw = r.strip
      if !raw.empty?
        if parsed = raw.to_i64?
          return parsed
        elsif fparsed = raw.to_f64?
          return fparsed.round.to_i64
        end
      end
    end
    fallback
  end

  def parse_bool(val : Godot::Variant, fallback : Bool = false) : Bool
    case r = val.raw
    when Bool
      return r
    when Int64
      return r != 0_i64
    when Float64
      return r.abs > 1e-6
    when String
      clean = r.strip.downcase
      return true if clean == "true" || clean == "1" || clean == "yes"
      return false if clean == "false" || clean == "0" || clean == "no"
    end
    fallback
  end

  def parse_bitmask(val : Godot::Variant | String | Int32 | Int64 | UInt32 | Nil, default_val : UInt32? = nil) : UInt32?
    case val
    when UInt32
      return val
    when Int32
      return val >= 0 ? val.to_u32! : default_val
    when Int64
      return val >= 0_i64 ? (val & 0xFFFFFFFF_i64).to_u32! : default_val
    when String
      return parse_bitmask_string(val, default_val)
    when Godot::Variant
      case r = val.raw
      when Int64
        return r >= 0_i64 ? (r & 0xFFFFFFFF_i64).to_u32! : default_val
      when Float64
        iv = r.round.to_i64
        return iv >= 0_i64 ? (iv & 0xFFFFFFFF_i64).to_u32! : default_val
      when String
        return parse_bitmask_string(r, default_val)
      end
    end
    default_val
  end

  private def parse_bitmask_string(raw : String, default_val : UInt32? = nil) : UInt32?
    clean = raw.strip.gsub(/[\s_]+/, "")
    return default_val if clean.empty?
    if clean.starts_with?("0b") || clean.starts_with?("0B")
      bits = clean[2..]
      return default_val if bits.empty?
      if parsed = bits.to_u64?(base: 2)
        return (parsed & 0xFFFFFFFF_u64).to_u32!
      end
      return default_val
    elsif clean.starts_with?("0x") || clean.starts_with?("0X")
      hex = clean[2..]
      return default_val if hex.empty?
      if parsed = hex.to_u64?(base: 16)
        return (parsed & 0xFFFFFFFF_u64).to_u32!
      end
      return default_val
    else
      if parsed = clean.to_i64?
        return parsed >= 0_i64 ? (parsed & 0xFFFFFFFF_i64).to_u32! : default_val
      end
    end
    default_val
  end

  def wildcard_match?(pattern : String, candidate : String) : Bool
    return true if pattern == "*" || pattern == candidate
    return false if pattern.empty?

    if !pattern.includes?('?')
      star_count = pattern.count('*')
      if star_count == 0
        return pattern == candidate
      elsif star_count == 1
        if pattern.starts_with?('*')
          return candidate.ends_with?(pattern[1..])
        elsif pattern.ends_with?('*')
          return candidate.starts_with?(pattern[0...-1])
        end
      elsif star_count == 2 && pattern.starts_with?('*') && pattern.ends_with?('*')
        return candidate.includes?(pattern[1...-1])
      end
    end

    p_idx = 0
    c_idx = 0
    star_idx = -1
    match_idx = 0
    p_bytes = pattern.to_slice
    c_bytes = candidate.to_slice

    while c_idx < c_bytes.size
      if p_idx < p_bytes.size && (p_bytes[p_idx] == '?'.ord.to_u8 || p_bytes[p_idx] == c_bytes[c_idx])
        p_idx += 1
        c_idx += 1
      elsif p_idx < p_bytes.size && p_bytes[p_idx] == '*'.ord.to_u8
        star_idx = p_idx
        match_idx = c_idx
        p_idx += 1
      elsif star_idx != -1
        p_idx = star_idx + 1
        match_idx += 1
        c_idx = match_idx
      else
        return false
      end
    end

    while p_idx < p_bytes.size && p_bytes[p_idx] == '*'.ord.to_u8
      p_idx += 1
    end

    p_idx == p_bytes.size
  end

  def clear_owner_recursively(node : Godot::Node) : Void
    return unless !node.pointer.null? && node.alive?
    node.set_owner(nil)
    node.children.each do |child|
      clear_owner_recursively(child) if !child.pointer.null? && child.alive?
    end
  end

  def set_owner_recursively(root : Godot::Node, node : Godot::Node) : Void
    return unless root.alive? && node.alive?
    node.children.each do |child|
      next unless child.alive?
      child.set_owner(root)
      set_owner_recursively(root, child)
    end
  end

  def set_owner_if_in_editor(child : Godot::Node, owner : Godot::Node?) : Void
    return unless child.alive?
    return unless Helpers.scene_authoring_mode?(child) || child.has_meta("serialize_on_rebuild") || child.get_parent.try { |p| p.alive? && p.has_meta("serialize_on_rebuild") }
    if (ow = owner) && !ow.pointer.null? && ow.alive? && ow.pointer != child.pointer
      child.set_owner(ow)
    end
  end

  @@entity_props_cache = Hash(UInt64, Godot::Dictionary).new
  @@entity_props_shutdown_hooked : Bool = false

  private def ensure_entity_props_shutdown_hook! : Void
    return if @@entity_props_shutdown_hooked
    @@entity_props_shutdown_hooked = true
    Godot::Bridge.register_shutdown_callback do
      @@entity_props_cache.clear
    end
  end

  def apply_entity_name(node : Godot::Node, props : Godot::Dictionary) : String
    return "" unless node.alive?
    if !props.empty?
      ensure_entity_props_shutdown_hook!
      @@entity_props_cache[node.instance_id] = props
      node.set_meta("has_func_godot_properties", true)
    end
    raw_name = ""
    if props.has_key?("name")
      raw_name = (props["name"].as_s rescue "").strip
    end
    if raw_name.empty? && props.has_key?("targetname")
      raw_name = (props["targetname"].as_s rescue "").strip
    end
    return "" if raw_name.empty?

    if node.has_meta("entity_raw_name") && node.get_meta_str("entity_raw_name") == raw_name
      assigned_prev = node.has_meta("entity_assigned_name") ? node.get_meta_str("entity_assigned_name") : ""
      if !assigned_prev.empty? && node.get_name.to_s == assigned_prev
        return assigned_prev
      end
    end

    candidate = raw_name
    if parent = node.get_parent
      if parent.alive?
        has_conflict = false
        parent.children.each do |sib|
          next unless sib.alive?
          next if sib.pointer == node.pointer
          if sib.get_name.to_s == raw_name
            has_conflict = true
            break
          end
        end
        if has_conflict && !raw_name[-1].ascii_number?
          candidate = "#{raw_name}_1"
        end
      end
    end

    node.set_name(candidate)
    assigned = node.get_name.to_s
    node.set_meta("entity_raw_name", raw_name)
    node.set_meta("entity_assigned_name", assigned)
    assigned
  end

  def resolve_entity_properties(node : Godot::Node, explicit_props : Godot::Dictionary? = nil) : Godot::Dictionary?
    return nil unless node.alive?
    if ep = explicit_props
      if !ep.empty?
        @@entity_props_cache[node.instance_id] = ep
        node.set_meta("has_func_godot_properties", true)
        return ep
      end
    end
    if inst = Godot::Bridge.find_alive_instance(node.pointer)
      if inst.responds_to?(:func_godot_properties)
        p = inst.func_godot_properties
        if !p.empty?
          @@entity_props_cache[node.instance_id] = p
          node.set_meta("has_func_godot_properties", true)
          return p
        end
      end
    end
    @@entity_props_cache[node.instance_id]?
  end

  def separate_map_entity?(child : Godot::Node) : Bool
    return false unless child.alive?
    return true if child.has_meta("has_func_godot_properties") || child.has_meta("func_godot_properties")
    return true if child.has_meta("attached_from_map") || child.has_meta("is_reference_node")
    if inst = Godot::Bridge.find_alive_instance(child.pointer)
      return true if inst.responds_to?(:func_godot_properties)
    end
    false
  end

  def collect_entity_visual_instances(entity_node : Godot::Node) : Array(Godot::GeometryInstance3D)
    list = [] of Godot::GeometryInstance3D
    return list unless entity_node.alive?

    is_ref_or_trigger = entity_node.has_meta("is_reference_node") ||
                        entity_node.is_a?(ReferenceBrush) ||
                        entity_node.is_a?(Trigger) ||
                        entity_node.is_a?(PlaneTrigger) ||
                        entity_node.is_a?(Sightline) ||
                        entity_node.is_a?(AreaSeamGate)
    return list if is_ref_or_trigger

    raw_brush_mi = find_brush_mesh_instance(entity_node)
    is_raw_brush_entity = entity_node.is_a?(WorldSpawn) || entity_node.is_a?(Illusion) ||
                          entity_node.get_class.to_s == "WorldSpawn" || entity_node.get_class.to_s == "Illusion"

    if gi = entity_node.godot_as?(Godot::GeometryInstance3D)
      list << gi
    end

    collect_entity_visual_children_recursive(entity_node, entity_node, raw_brush_mi, is_raw_brush_entity, list)
    list
  end

  private def collect_entity_visual_children_recursive(
    root_entity : Godot::Node,
    curr : Godot::Node,
    raw_brush_mi : Godot::MeshInstance3D?,
    is_raw_brush_entity : Bool,
    list : Array(Godot::GeometryInstance3D)
  ) : Void
    curr.children.each do |ch|
      next unless ch.alive?
      next if separate_map_entity?(ch)
      if gi = ch.godot_as?(Godot::GeometryInstance3D)
        skip_raw = false
        if rmi = raw_brush_mi
          if rmi.alive? && gi.pointer == rmi.pointer && !is_raw_brush_entity && !gi.is_visible
            skip_raw = true
          end
        end
        list << gi unless skip_raw
      end
      collect_entity_visual_children_recursive(root_entity, ch, raw_brush_mi, is_raw_brush_entity, list)
    end
  end

  def collect_entity_mesh_instances(entity_node : Godot::Node) : Array(Godot::MeshInstance3D)
    meshes = [] of Godot::MeshInstance3D
    collect_entity_visual_instances(entity_node).each do |gi|
      if mi = gi.godot_as?(Godot::MeshInstance3D)
        if (m = mi.get_mesh) && m.alive? && m.get_surface_count > 0
          meshes << mi
        end
      end
    end
    meshes
  end

  def compute_combined_local_aabb(entity_node : Godot::Node, meshes : Array(Godot::MeshInstance3D)) : Godot::AABB?
    return nil if meshes.empty? || !entity_node.alive?
    min_pt = Godot::Vector3.new(Float32::MAX, Float32::MAX, Float32::MAX)
    max_pt = Godot::Vector3.new(-Float32::MAX, -Float32::MAX, -Float32::MAX)
    any_valid = false

    meshes.each do |mi|
      next unless mi.alive?
      aabb = mi.get_aabb
      next if aabb.size.length_squared < 1e-8_f32
      any_valid = true
      rel_xf = compute_relative_transform(entity_node, mi)
      pos = aabb.position
      sz = aabb.size
      2.times do |ix|
        x = pos.x + (ix == 0 ? 0.0_f32 : sz.x)
        2.times do |iy|
          y = pos.y + (iy == 0 ? 0.0_f32 : sz.y)
          2.times do |iz|
            z = pos.z + (iz == 0 ? 0.0_f32 : sz.z)
            pt = rel_xf * Godot::Vector3.new(x, y, z)
            min_pt = Godot::Vector3.new(Math.min(min_pt.x, pt.x), Math.min(min_pt.y, pt.y), Math.min(min_pt.z, pt.z))
            max_pt = Godot::Vector3.new(Math.max(max_pt.x, pt.x), Math.max(max_pt.y, pt.y), Math.max(max_pt.z, pt.z))
          end
        end
      end
    end

    return nil unless any_valid
    Godot::AABB.new(min_pt, max_pt - min_pt)
  end

  private def compute_relative_transform(ancestor : Godot::Node, descendant : Godot::Node3D) : Godot::Transform3D
    return Godot::Transform3D::IDENTITY if ancestor.pointer == descendant.pointer
    xf = descendant.get_transform
    curr = descendant.get_parent
    while curr && curr.alive? && curr.pointer != ancestor.pointer
      if c3d = curr.godot_as?(Godot::Node3D)
        xf = c3d.get_transform * xf
      end
      curr = curr.get_parent
    end
    xf
  end

  def collect_entity_collision_objects(entity_node : Godot::Node) : Array(Godot::CollisionObject3D)
    bodies = [] of Godot::CollisionObject3D
    return bodies unless entity_node.alive?
    if co = entity_node.godot_as?(Godot::CollisionObject3D)
      bodies << co
    end
    collect_entity_collision_children_recursive(entity_node, bodies)
    bodies
  end

  private def collect_entity_collision_children_recursive(curr : Godot::Node, bodies : Array(Godot::CollisionObject3D)) : Void
    curr.children.each do |ch|
      next unless ch.alive?
      next if separate_map_entity?(ch)
      if co = ch.godot_as?(Godot::CollisionObject3D)
        bodies << co
      end
      collect_entity_collision_children_recursive(ch, bodies)
    end
  end

  def apply_entity_collision_override!(
    entity_node : Godot::Node,
    col_mode : Int32,
    meshes : Array(Godot::MeshInstance3D)
  ) : Void
    return unless entity_node.alive?
    if col_mode == 0
      if ebody = entity_node.get_node_or_null("EntityCollisionBody")
        if ebody.alive?
          entity_node.remove_child(ebody)
          ebody.queue_free
        end
      end
      collect_entity_collision_objects(entity_node).each do |co|
        next unless co.alive?
        co.children.each do |ch|
          next unless ch.alive?
          if cs = ch.godot_as?(Godot::CollisionShape3D)
            cs.set_disabled(true)
          end
        end
      end
      return
    end

    return unless col_mode >= 1 && col_mode <= 4
    return if meshes.empty?

    if (entity_node.is_a?(WorldSpawn) || entity_node.get_class.to_s == "WorldSpawn") && (col_mode == 1 || col_mode == 2)
      existing_shapes = [] of Godot::CollisionShape3D
      entity_node.children.each do |ch|
        if cs = ch.godot_as?(Godot::CollisionShape3D)
          existing_shapes << cs if cs.alive? && cs.get_name.to_s != "EntityOverrideCollider"
        end
      end
      if !existing_shapes.empty?
        first_shape = existing_shapes.first.get_shape
        matches_type = if first_shape && first_shape.alive?
                         (col_mode == 1 && first_shape.godot_as?(Godot::ConvexPolygonShape3D) != nil) ||
                           (col_mode == 2 && first_shape.godot_as?(Godot::ConcavePolygonShape3D) != nil)
                       else
                         false
                       end
        if matches_type
          existing_shapes.each { |cs| cs.set_disabled(false) }
          return
        end
      end
    end

    target_body : Godot::CollisionObject3D? = entity_node.godot_as?(Godot::CollisionObject3D)
    if !target_body
      bodies = collect_entity_collision_objects(entity_node)
      target_body = bodies.first?
    end
    if !target_body
      sb = Godot.create(Godot::StaticBody3D)
      sb.set_name("EntityCollisionBody")
      entity_node.add_child(sb)
      if ow = entity_node.get_owner
        sb.set_owner(ow) if ow.alive?
      end
      target_body = sb
    end
    return unless target_body && target_body.alive?

    target_body.children.each do |ch|
      next unless ch.alive?
      if cs = ch.godot_as?(Godot::CollisionShape3D)
        if cs.get_name.to_s != "EntityOverrideCollider"
          cs.set_disabled(true)
        end
      end
    end

    override_cs = target_body.get_node_or_null("EntityOverrideCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if !override_cs
      override_cs = Godot.create(Godot::CollisionShape3D)
      override_cs.set_name("EntityOverrideCollider")
      target_body.add_child(override_cs)
      if ow = entity_node.get_owner
        override_cs.set_owner(ow) if ow.alive?
      end
    end
    override_cs.set_disabled(false)

    case col_mode
    when 1, 2
      combined = combine_mesh_instances_relative(entity_node, meshes)
      if combined.get_surface_count > 0
        shape = col_mode == 1 ? combined.create_convex_shape(true, false) : combined.create_trimesh_shape
        override_cs.set_transform(Godot::Transform3D::IDENTITY)
        override_cs.set_shape(shape) if shape && shape.alive?
      end
    when 3
      if aabb = compute_combined_local_aabb(entity_node, meshes)
        box = Godot.create(Godot::BoxShape3D)
        box.size = Godot::Vector3.new(
          Math.max(0.02_f32, aabb.size.x),
          Math.max(0.02_f32, aabb.size.y),
          Math.max(0.02_f32, aabb.size.z)
        )
        override_cs.set_transform(Godot::Transform3D.new(Godot::Basis.identity, aabb.position + (aabb.size * 0.5_f32)))
        override_cs.set_shape(box)
      end
    when 4
      if aabb = compute_combined_local_aabb(entity_node, meshes)
        cyl = Godot.create(Godot::CylinderShape3D)
        cyl.height = Math.max(0.02_f32, aabb.size.y)
        cyl.radius = Math.max(0.01_f32, Math.max(aabb.size.x, aabb.size.z) * 0.5_f32)
        override_cs.set_transform(Godot::Transform3D.new(Godot::Basis.identity, aabb.position + (aabb.size * 0.5_f32)))
        override_cs.set_shape(cyl)
      end
    end
  end

  def apply_entity_occluder_settings!(
    entity_node : Godot::Node,
    occ_mode : Int32,
    occ_layer : UInt32?,
    occ_mask : UInt32?,
    meshes : Array(Godot::MeshInstance3D)
  ) : Void
    return unless entity_node.alive?

    existing_occs = [] of Godot::OccluderInstance3D
    entity_node.children.each do |ch|
      next unless ch.alive?
      if occ = ch.godot_as?(Godot::OccluderInstance3D)
        existing_occs << occ
      end
    end

    if occ_mode == 0
      existing_occs.each do |occ|
        next unless occ.alive?
        entity_node.remove_child(occ)
        occ.queue_free
      end
      return
    end

    if occ_mode == 1
      is_raw_brush_entity = entity_node.is_a?(WorldSpawn) || entity_node.is_a?(Illusion) ||
                            entity_node.get_class.to_s == "WorldSpawn" || entity_node.get_class.to_s == "Illusion"
      if existing_occs.empty? || !is_raw_brush_entity
        if aabb = compute_combined_local_aabb(entity_node, meshes)
          occ_inst = entity_node.get_node_or_null("EntityOccluder").try(&.godot_as?(Godot::OccluderInstance3D))
          if !occ_inst
            occ_inst = Godot.create(Godot::OccluderInstance3D)
            occ_inst.set_name("EntityOccluder")
            entity_node.add_child(occ_inst)
            if ow = entity_node.get_owner
              occ_inst.set_owner(ow) if ow.alive?
            end
            existing_occs << occ_inst
          end
          box_occ = Godot.create(Godot::BoxOccluder3D)
          box_occ.size = Godot::Vector3.new(
            Math.max(0.02_f32, aabb.size.x),
            Math.max(0.02_f32, aabb.size.y),
            Math.max(0.02_f32, aabb.size.z)
          )
          occ_inst.occluder = box_occ
          occ_inst.position = aabb.position + (aabb.size * 0.5_f32)
          occ_inst.set_visible(true)
        end
      else
        existing_occs.each { |occ| occ.set_visible(true) if occ.alive? }
      end
    end

    if occ_layer || occ_mask
      existing_occs.each do |occ|
        next unless occ.alive?
        occ.set_layer_mask(occ_layer.not_nil!.to_i64) if occ_layer
        occ.set_bake_mask(occ_mask.not_nil!.to_i64) if occ_mask
      end
    end
  end

  # Universal post-build entity property applicator for TrenchBroom `@SolidClass` and `@PointClass` entities.
  # Applies standard Godot `EntityBase`, `CollisionBase`, and `VisualBase` properties, then dispatches
  # registered project/addon hooks via `SolvinTrenchbroom::Hooks.run_entity_property_hooks!`.
  def apply_common_entity_properties!(node : Godot::Node?, explicit_props : Godot::Dictionary? = nil) : Void
    return unless node && node.alive?
    props = resolve_entity_properties(node, explicit_props)
    return unless props && !props.empty?

    if props.has_key?("name") || props.has_key?("targetname")
      apply_entity_name(node, props)
    end
    if props.has_key?("attach_to")
      Attachment.apply_property(node, props)
    end
    if props.has_key?("groups")
      raw_groups = (props["groups"].as_s rescue props["groups"].to_s).strip
      if !raw_groups.empty?
        raw_groups.split(/[\s,]+/).each do |g|
          clean_g = g.strip
          node.add_to_group(clean_g, true) unless clean_g.empty?
        end
      end
    end
    if props.has_key?("notes")
      notes_str = (props["notes"].as_s rescue props["notes"].to_s).strip
      node.set_editor_description(notes_str) unless notes_str.empty?
    end
    if props.has_key?("visible")
      vis = parse_bool(props["visible"], true)
      if n3d = node.godot_as?(Godot::Node3D)
        n3d.set_visible(vis)
      elsif ci = node.godot_as?(Godot::CanvasItem)
        ci.set_visible(vis)
      end
    end
    if props.has_key?("process_mode")
      pm_val = parse_int(props["process_mode"], 0).clamp(0, 4)
      pm_enum = Godot::Node::ProcessMode.from_value?(pm_val.to_i64) || Godot::Node::ProcessMode::ProcessModeInherit
      node.set_process_mode(pm_enum)
    end
    if props.has_key?("top_level")
      tl = parse_bool(props["top_level"], false)
      if n3d = node.godot_as?(Godot::Node3D)
        if n3d.is_set_as_top_level != tl
          saved_xf = n3d.is_inside_tree ? n3d.global_transform : n3d.get_transform
          n3d.set_as_top_level(tl)
          if n3d.is_inside_tree
            n3d.global_transform = saved_xf
          else
            n3d.set_transform(saved_xf)
          end
        end
      end
    end

    visual_instances = collect_entity_visual_instances(node)
    mesh_instances = [] of Godot::MeshInstance3D
    visual_instances.each do |gi|
      if mi = gi.godot_as?(Godot::MeshInstance3D)
        if (m = mi.get_mesh) && m.alive? && m.get_surface_count > 0
          mesh_instances << mi
        end
      end
    end

    if props.has_key?("collision")
      col_mode = parse_int(props["collision"], -1).clamp(-1, 4)
      apply_entity_collision_override!(node, col_mode, mesh_instances) if col_mode >= 0
    end

    col_layer = props.has_key?("collision_layer") ? parse_bitmask(props["collision_layer"]) : nil
    col_mask = props.has_key?("collision_mask") ? parse_bitmask(props["collision_mask"]) : nil
    if col_layer || col_mask
      collect_entity_collision_objects(node).each do |co|
        next unless co.alive?
        co.set_collision_layer(col_layer.not_nil!.to_i64) if col_layer
        co.set_collision_mask(col_mask.not_nil!.to_i64) if col_mask
      end
    end

    vis_layer = props.has_key?("visual_layer") ? parse_bitmask(props["visual_layer"]) : nil
    shadows_mode = props.has_key?("shadows") ? parse_int(props["shadows"], -1) : -1
    has_vis_range_mode = props.has_key?("visibility_range_mode")
    vis_range_mode = has_vis_range_mode ? parse_int(props["visibility_range_mode"], 0).clamp(0, 2) : 0
    has_vis_begin = props.has_key?("visibility_range_begin")
    vis_begin = has_vis_begin ? Math.max(0.0_f32, parse_float(props["visibility_range_begin"], 0.0_f32)) : 0.0_f32
    has_vis_begin_margin = props.has_key?("visibility_range_begin_margin")
    vis_begin_margin = has_vis_begin_margin ? Math.max(0.0_f32, parse_float(props["visibility_range_begin_margin"], 0.0_f32)) : 0.0_f32
    has_vis_end = props.has_key?("visibility_range_end")
    vis_end = has_vis_end ? Math.max(0.0_f32, parse_float(props["visibility_range_end"], 0.0_f32)) : 0.0_f32
    has_vis_end_margin = props.has_key?("visibility_range_end_margin")
    vis_end_margin = has_vis_end_margin ? Math.max(0.0_f32, parse_float(props["visibility_range_end_margin"], 0.0_f32)) : 0.0_f32

    visual_instances.each do |gi|
      next unless gi.alive?
      gi.set_layer_mask(vis_layer.not_nil!.to_i64) if vis_layer
      if shadows_mode >= 0 && shadows_mode <= 3
        setting = Godot::GeometryInstance3D::ShadowCastingSetting.from_value?(shadows_mode.to_i64) ||
                  Godot::GeometryInstance3D::ShadowCastingSetting::ShadowCastingSettingOn
        gi.set_cast_shadows_setting(setting)
      end
      if has_vis_range_mode && vis_range_mode > 0
        fade_enum = Godot::GeometryInstance3D::VisibilityRangeFadeMode.from_value?(vis_range_mode.to_i64) ||
                    Godot::GeometryInstance3D::VisibilityRangeFadeMode::VisibilityRangeFadeDisabled
        gi.set_visibility_range_fade_mode(fade_enum)
      elsif has_vis_range_mode && vis_range_mode == 0 && (has_vis_begin || has_vis_end)
        gi.set_visibility_range_fade_mode(Godot::GeometryInstance3D::VisibilityRangeFadeMode::VisibilityRangeFadeDisabled)
      end
      gi.set_visibility_range_begin(vis_begin.to_f64) if has_vis_begin && vis_begin > 0.0_f32
      gi.set_visibility_range_begin_margin(vis_begin_margin.to_f64) if has_vis_begin_margin && vis_begin_margin > 0.0_f32
      gi.set_visibility_range_end(vis_end.to_f64) if has_vis_end && vis_end > 0.0_f32
      gi.set_visibility_range_end_margin(vis_end_margin.to_f64) if has_vis_end_margin && vis_end_margin > 0.0_f32
    end

    occ_mode = props.has_key?("occluder") ? parse_int(props["occluder"], -1).clamp(-1, 1) : -1
    occ_layer = props.has_key?("occluder_layer") ? parse_bitmask(props["occluder_layer"]) : nil
    occ_mask = props.has_key?("occluder_mask") ? parse_bitmask(props["occluder_mask"]) : nil
    if occ_mode >= 0 || occ_layer || occ_mask
      apply_entity_occluder_settings!(node, occ_mode, occ_layer, occ_mask, mesh_instances)
    end

    SolvinTrenchbroom::Hooks.run_entity_property_hooks!(node, props, visual_instances)
  end

  def parse_targets_property(props : Godot::Dictionary, key : String = "targets") : Array(String)
    list = [] of String
    keys = key == "targets" ? ["targets", "target"] : [key]
    keys.each do |k|
      next unless props.has_key?(k)
      val = props[k]
      raw_str = (val.as_s rescue val.to_s).strip
      raw_str.split(',').each do |part|
        clean = part.strip
        list << clean unless clean.empty? || list.includes?(clean)
      end
    end
    list
  end

  def apply_point_entity_angles!(node : Godot::Node3D, props : Godot::Dictionary) : Void
    return unless node.alive?
    if props.has_key?("angles") || props.has_key?("mangle")
      key = props.has_key?("angles") ? "angles" : "mangle"
      vec = parse_vector3(props[key])
      if vec.length_squared > 1e-6_f32
        deg_to_rad = Math::PI.to_f32 / 180.0_f32
        node.rotation = Godot::Vector3.new(vec.x * deg_to_rad, vec.y * deg_to_rad, vec.z * deg_to_rad)
      end
    elsif props.has_key?("angle")
      yaw_deg = parse_float(props["angle"], 0.0_f32)
      if yaw_deg.abs > 1e-4_f32
        node.rotation = Godot::Vector3.new(0.0_f32, yaw_deg * (Math::PI.to_f32 / 180.0_f32), 0.0_f32)
      end
    end
  end

  def turn_on(node : Godot::Node?) : Void
    return unless node && node.alive?
    if inst = Godot::Bridge.find_alive_instance(node.pointer)
      if inst.responds_to?(:on_target_signal)
        inst.on_target_signal(true)
        return
      end
    end
    if ci = node.godot_as?(Godot::CanvasItem)
      ci.set_visible(true)
    end
    if n3d = node.godot_as?(Godot::Node3D)
      n3d.set_visible(true)
    end
    if cs = node.godot_as?(Godot::CollisionShape3D)
      cs.set_disabled(false)
    end
    if light = node.godot_as?(Godot::Light3D)
      light.set_visible(true)
    end
    node.set_process(true)
    node.set_physics_process(true)
    node.set_process_mode(Godot::Node::ProcessMode::ProcessModeInherit)
    node.children.each { |child| turn_on(child) }
  end

  def turn_off(node : Godot::Node?) : Void
    return unless node && node.alive?
    if inst = Godot::Bridge.find_alive_instance(node.pointer)
      if inst.responds_to?(:on_target_signal)
        inst.on_target_signal(false)
        return
      end
    end
    if ci = node.godot_as?(Godot::CanvasItem)
      ci.set_visible(false)
    end
    if n3d = node.godot_as?(Godot::Node3D)
      n3d.set_visible(false)
    end
    if cs = node.godot_as?(Godot::CollisionShape3D)
      cs.set_disabled(true)
    end
    if light = node.godot_as?(Godot::Light3D)
      light.set_visible(false)
    end
    node.set_process(false)
    node.set_physics_process(false)
    node.set_process_mode(Godot::Node::ProcessMode::ProcessModeDisabled)
    node.children.each { |child| turn_off(child) }
  end

  def toggle(node : Godot::Node?) : Void
    return unless node && node.alive?
    if inst = Godot::Bridge.find_alive_instance(node.pointer)
      if inst.responds_to?(:on_target_toggle)
        inst.on_target_toggle
        return
      end
    end
    currently_on = if n3d = node.godot_as?(Godot::Node3D)
                     n3d.is_visible
                   elsif ci = node.godot_as?(Godot::CanvasItem)
                     ci.is_visible
                   else
                     node.get_process_mode != Godot::Node::ProcessMode::ProcessModeDisabled
                   end
    currently_on ? turn_off(node) : turn_on(node)
  end

  def rebuild(node : Godot::Node?) : Void
    return unless node && node.alive?
    if !SolvinTrenchbroom::Hooks.try_rebuild_node!(node) && node.has_method("rebuild")
      node.call("rebuild")
    end
    node.children.each { |child| rebuild(child) }
  end

  def find_first_material(node : Godot::Node?) : Godot::Material?
    return nil unless node && node.alive?
    if mi = node.godot_as?(Godot::MeshInstance3D)
      if over = mi.get_material_override
        return over if over.alive?
      end
      if m = mi.get_mesh
        surf_count = m.get_surface_count
        surf_count.times do |i|
          if sm = mi.get_surface_override_material(i)
            return sm if sm.alive?
          end
          if mm = m.surface_get_material(i)
            return mm if mm.alive?
          end
        end
      end
    end
    node.children.each do |child|
      if found = find_first_material(child)
        return found
      end
    end
    nil
  end

  def find_material_indexes_in_mesh(mesh : Godot::Mesh?, material : Godot::Material?) : Array(Int32)
    result = [] of Int32
    return result unless mesh && mesh.alive? && material && material.alive?
    target_path = material.get_path
    count = mesh.get_surface_count
    count.times do |i|
      if surf_mat = mesh.surface_get_material(i)
        if surf_mat.pointer == material.pointer || (!target_path.empty? && surf_mat.get_path == target_path)
          result << i.to_i32
        end
      end
    end
    result
  end

  def weighted_random_index(weights : Array(Float32), rng : Random? = nil) : Int32
    return 0 if weights.empty?
    total = 0.0_f32
    weights.each { |w| total += Math.max(0.0_f32, w) }
    if total <= 0.0_f32
      return rng ? rng.rand(weights.size) : Random.rand(weights.size)
    end

    pick = rng ? rng.rand(total) : Random.rand(total)
    acc = 0.0_f32
    weights.each_with_index do |w, idx|
      acc += Math.max(0.0_f32, w)
      return idx if pick <= acc
    end
    weights.size - 1
  end

  def relative_transform_to(node : Godot::Node3D, ancestor : Godot::Node) : Godot::Transform3D
    xf = Godot::Transform3D::IDENTITY
    curr : Godot::Node? = node
    while curr && curr.alive? && curr.pointer != ancestor.pointer
      if n3d = curr.godot_as?(Godot::Node3D)
        xf = n3d.get_transform * xf
      end
      curr = curr.get_parent
    end
    xf
  end

  def combine_mesh_instances_relative(
    root : Godot::Node,
    meshes : Array(Godot::MeshInstance3D)
  ) : Godot::ArrayMesh
    combined = Godot.create(Godot::ArrayMesh)
    st = Godot.create(Godot::SurfaceTool)
    groups = Hash(UInt64, Tuple(Godot::Material?, Array(Tuple(Godot::Mesh, Int64, Godot::Transform3D)))).new

    meshes.each do |mi|
      next unless mi.alive?
      mesh = mi.get_mesh
      next unless mesh && mesh.alive?
      rel_xf = relative_transform_to(mi, root)
      surf_count = mesh.get_surface_count
      surf_count.times do |s|
        mat = surface_material_for(mi, mesh, s)
        key = mat && mat.alive? ? mat.pointer.address : 0_u64
        entry = groups[key]?
        if !entry
          entry = {mat, [] of Tuple(Godot::Mesh, Int64, Godot::Transform3D)}
          groups[key] = entry
        end
        entry[1] << {mesh, s, rel_xf}
      end
    end

    groups.each_value do |mat, items|
      next if items.empty?
      st.clear
      items.each { |mesh, surf_idx, xf| st.append_from(mesh, surf_idx, xf) }
      st.set_material(mat) if mat && mat.alive?
      st.commit(combined)
    end

    combined
  end

  def create_combined_trimesh_shape(
    root : Godot::Node,
    meshes : Array(Godot::MeshInstance3D)
  ) : Godot::ConcavePolygonShape3D?
    return nil if meshes.empty?
    if meshes.size == 1
      mi = meshes[0]
      if mi.alive? && (m = mi.get_mesh) && m.alive? && m.get_surface_count > 0
        if relative_transform_to(mi, root) == Godot::Transform3D::IDENTITY
          shape = m.create_trimesh_shape
          return shape if shape && shape.alive?
        end
      end
    end
    combined = combine_mesh_instances_relative(root, meshes)
    return nil unless combined.get_surface_count > 0
    shape = combined.create_trimesh_shape
    (shape && shape.alive?) ? shape : nil
  end

  def combine_mesh_instances(
    meshes : Array(Godot::MeshInstance3D),
    inv_root : Godot::Transform3D = Godot::Transform3D::IDENTITY
  ) : Godot::ArrayMesh
    combined = Godot.create(Godot::ArrayMesh)
    st = Godot.create(Godot::SurfaceTool)
    groups = Hash(UInt64, Tuple(Godot::Material?, Array(Tuple(Godot::Mesh, Int64, Godot::Transform3D)))).new

    meshes.each do |mi|
      next unless mi.alive?
      mesh = mi.get_mesh
      next unless mesh && mesh.alive?
      rel_xf = inv_root * mi.get_transform
      surf_count = mesh.get_surface_count
      surf_count.times do |s|
        mat = surface_material_for(mi, mesh, s)
        key = mat && mat.alive? ? mat.pointer.address : 0_u64
        entry = groups[key]?
        if !entry
          entry = {mat, [] of Tuple(Godot::Mesh, Int64, Godot::Transform3D)}
          groups[key] = entry
        end
        entry[1] << {mesh, s, rel_xf}
      end
    end

    groups.each_value do |mat, items|
      next if items.empty?
      st.clear
      items.each { |mesh, surf_idx, xf| st.append_from(mesh, surf_idx, xf) }
      st.set_material(mat) if mat && mat.alive?
      st.commit(combined)
    end

    combined
  end

  def self.scene_authoring_mode?(context : Godot::Node? = nil) : Bool
    return true if Godot::Engine.is_editor_hint
    if ml = Godot::Engine.get_main_loop
      if !ml.pointer.null? && (st = ml.godot_as?(Godot::SceneTree)) && st.alive?
        esr = st.get_edited_scene_root
        return true if !esr.pointer.null? && esr.alive?
        r = st.get_root
        return true if !r.pointer.null? && r.alive? && r.has_meta("is_map_compiler")
      end
    end
    if ctx = context
      if ctx.alive? && ctx.is_inside_tree
        tree = ctx.get_tree
        if !tree.pointer.null? && tree.alive?
          esr2 = tree.get_edited_scene_root
          return true if !esr2.pointer.null? && esr2.alive?
          r2 = tree.get_root
          return true if !r2.pointer.null? && r2.alive? && r2.has_meta("is_map_compiler")
        end
      end
    end
    false
  end

  def self.editor_typing_in_inspector?(context : Godot::Node? = nil) : Bool
    return true if Godot.editor_text_input_focused?
    if ctx = context
      return false unless Godot.editor_hint? && ctx.alive?
      vp = ctx.get_viewport rescue nil
      if vp && !vp.pointer.null?
        focus = vp.call_obj("gui_get_focus_owner") rescue nil
        if focus && !focus.pointer.null?
          return true if (focus.call_bool("is_class", "LineEdit") rescue false)
          return true if (focus.call_bool("is_class", "TextEdit") rescue false)
        end
      end
    end
    false
  end

  def self.should_rebuild_tool_node?(
    current_hash : UInt64,
    last_hash : UInt64,
    pending_hash : UInt64,
    timer : Float64,
    delta : Float64,
    context : Godot::Node? = nil,
    debounce_sec : Float64 = 0.2_f64
  ) : Tuple(Bool, UInt64, Float64)
    return {false, current_hash, 0.0_f64} if current_hash == last_hash
    return {true, current_hash, 0.0_f64} if last_hash == 0_u64
    return {false, current_hash, 0.0_f64} if current_hash != pending_hash
    return {false, current_hash, 0.0_f64} if editor_typing_in_inspector?(context)
    next_timer = timer + delta
    if next_timer >= debounce_sec
      {true, current_hash, 0.0_f64}
    else
      {false, current_hash, next_timer}
    end
  end

  def self.tool_poll_frame?(node : Godot::Object, delta : Float64 = 0.0_f64, last_hash : UInt64 = 0_u64, pending_hash : UInt64 = 0_u64, timer : Float64 = 0.0_f64) : Bool
    return true if last_hash == 0_u64 || last_hash != pending_hash || timer > 0.0_f64 || delta >= 0.09_f64
    frames = Godot::Engine.get_process_frames
    return true if frames == 0_u64
    ((frames &+ (node.pointer.address >> 4)) & 15_u64) == 0_u64
  end

  def self.should_rebuild_tool_node?(
    current_hash : UInt64,
    last_hash_ptr : UInt64*,
    pending_hash_ptr : UInt64*,
    timer_ptr : Float64*,
    delta : Float64,
    context : Godot::Node? = nil,
    debounce_sec : Float64 = 0.2_f64
  ) : Bool
    do_rebuild, next_pending, next_timer = should_rebuild_tool_node?(
      current_hash,
      last_hash_ptr.value,
      pending_hash_ptr.value,
      timer_ptr.value,
      delta,
      context,
      debounce_sec
    )
    pending_hash_ptr.value = next_pending
    timer_ptr.value = next_timer
    do_rebuild
  end

  def deterministic_node_seed(node : Godot::Node3D, salt : Int64 = 0_i64) : Int64
    return (salt == 0_i64 ? 42_i64 : salt.abs) unless node.alive?
    pos = node.is_inside_tree ? node.global_transform.origin : node.get_position
    h = node.get_name.hash.to_i64! &+ salt
    h = h &* 31_i64 &+ (pos.x * 100.0_f32).round.to_i64
    h = h &* 31_i64 &+ (pos.y * 100.0_f32).round.to_i64
    h = h &* 31_i64 &+ (pos.z * 100.0_f32).round.to_i64
    h &= 0x3FFF_FFFF_FFFF_FFFF_i64
    h == 0_i64 ? 8443_i64 : h
  end

  @@mb_shader_get_param : Void* = Pointer(Void).null

  def shader_param_int?(mat : Godot::ShaderMaterial, param : String) : Int32?
    return nil if mat.pointer.null? || !mat.alive?
    if @@mb_shader_get_param.null?
      @@mb_shader_get_param = Godot::Bridge.get_method_bind("ShaderMaterial", "get_shader_parameter", 2760726917_i64)
    end
    return nil if @@mb_shader_get_param.null?
    sn = Godot::Bridge.make_string_name(param)
    begin
      args = StaticArray[sn]
      ret_var = StaticArray(UInt8, 24).new(0_u8)
      Godot::Bridge.ptrcall(@@mb_shader_get_param, mat.pointer, args.to_unsafe.as(Void**), ret_var.to_unsafe.as(Void*))
      v_type = ret_var.to_unsafe.as(Int32*).value
      if v_type == 2
        i_val = 0_i64
        Godot::Bridge.type_from_variant(2, pointerof(i_val).as(Void*), ret_var.to_unsafe.as(Void*))
        i_val.to_i32
      elsif v_type == 3
        f_val = 0.0_f64
        Godot::Bridge.type_from_variant(3, pointerof(f_val).as(Void*), ret_var.to_unsafe.as(Void*))
        f_val.round.to_i32
      else
        nil
      end
    ensure
      Godot::Bridge.free_string_name(sn) if sn
    end
  end

  def resolve_surface_material_for_direction(
    mi : Godot::MeshInstance3D?,
    local_dir : Godot::Vector3,
    local_point : Godot::Vector3? = nil,
    facing_material : Godot::Material? = nil
  ) : Godot::Material?
    return nil unless mi && !mi.pointer.null? && mi.alive?

    ovr = mi.get_material_override
    return ovr if !ovr.pointer.null? && ovr.alive?

    mesh = mi.get_mesh.try(&.godot_as?(Godot::ArrayMesh))
    return nil unless mesh && mesh.alive?

    surf_count = mesh.get_surface_count.to_i32
    return nil if surf_count <= 0

    dir = local_dir.length_squared > 1e-6_f32 ? local_dir.normalized : Godot::Vector3.new(0.0_f32, 1.0_f32, 0.0_f32)
    fmat_path = (facing_material && !facing_material.pointer.null? && facing_material.alive?) ? facing_material.get_path.to_s : ""

    best_mat : Godot::Material? = nil
    best_score = -Float32::MAX
    fallback_mat : Godot::Material? = nil

    mdt = Godot.create(Godot::MeshDataTool)
    surf_count.times do |s|
      surf_name = mesh.surface_get_name(s.to_i64).to_s
      smat = mi.get_surface_override_material(s.to_i64)
      if smat.pointer.null? || !smat.alive?
        smat = mesh.surface_get_material(s.to_i64)
      end
      next if smat.pointer.null? || !smat.alive?

      smat_path = smat.get_path.to_s
      next if !fmat_path.empty? && smat_path == fmat_path
      next if invisible_dev_surface?(surf_name, smat_path)

      fallback_mat ||= smat

      if mdt.create_from_surface(mesh, s.to_i64) == Godot::Error::Ok
        fc = mdt.get_face_count.to_i32
        fc.times do |fi|
          i0 = mdt.get_face_vertex(fi.to_i64, 0_i64)
          i1 = mdt.get_face_vertex(fi.to_i64, 1_i64)
          i2 = mdt.get_face_vertex(fi.to_i64, 2_i64)
          fn = mdt.get_face_normal(fi.to_i64)
          vn = mdt.get_vertex_normal(i0)
          if fn.length_squared < 1e-6_f32
            fn = vn
          elsif vn.length_squared > 1e-6_f32 && fn.dot(vn) < 0.0_f32
            fn = -fn
          end
          next if fn.length_squared < 1e-6_f32
          fn = fn.normalized
          dot = fn.dot(dir)
          next if dot < 0.25_f32

          score = dot * 10.0_f32
          if pt = local_point
            v0 = mdt.get_vertex(i0)
            v1 = mdt.get_vertex(i1)
            v2 = mdt.get_vertex(i2)
            centroid = (v0 + v1 + v2) * (1.0_f32 / 3.0_f32)
            dist = (centroid - pt).length
            score -= dist * 0.02_f32
          end

          if score > best_score
            best_score = score
            best_mat = smat
          end
        end
        mdt.clear
      end
    end

    best_mat || fallback_mat
  end
end
