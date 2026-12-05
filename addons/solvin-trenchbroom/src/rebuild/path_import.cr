# TrenchBroom-to-`Path3D` spline importer (`Path3D.import`, `Path3D#import!`, `Path3D.build_curve`, and `PathImporter < RebuildHandler`).

enum PathCurveMode
  LINEAR         = 0
  CATMULL_ROM    = 1
  FACING_TANGENT = 2

  Linear        = LINEAR
  CatmullRom    = CATMULL_ROM
  FacingTangent = FACING_TANGENT
end

enum PathOriginMode
  CENTER        = 0
  BOTTOM_CENTER = 1
  BACK_FACE     = 2
  FRONT_FACE    = 3

  Center       = CENTER
  BottomCenter = BOTTOM_CENTER
  BackFace     = BACK_FACE
  FrontFace    = FRONT_FACE
end

struct PathWaypointData
  property node : Godot::Node3D
  property name : String
  property explicit_index : Int32
  property prefix : String
  property has_trailing_number : Bool
  property trailing_number : Int32
  property child_order : Int32

  property world_position : Godot::Vector3
  property world_basis : Godot::Basis
  property has_facing : Bool
  property facing_normal : Godot::Vector3
  property facing_up : Godot::Vector3
  property facing_roll_rad : Float32
  property brush_size : Godot::Vector3
  property brush_depth : Float32

  property curve_tension : Float32
  property sharp_corner : Bool
  property handle_in_length : Float32
  property handle_out_length : Float32
  property has_explicit_handle_in : Bool
  property handle_in : Godot::Vector3
  property has_explicit_handle_out : Bool
  property handle_out : Godot::Vector3
  property use_facing_tangent : Int32
  property scale_tangent_by_brush : Bool
  property tilt_deg : Float32
  property path_offset : Godot::Vector3

  def initialize(
    @node : Godot::Node3D,
    @name : String,
    @explicit_index : Int32 = -1,
    @prefix : String = "",
    @has_trailing_number : Bool = false,
    @trailing_number : Int32 = -1,
    @child_order : Int32 = 0,
    @world_position : Godot::Vector3 = Godot::Vector3::ZERO,
    @world_basis : Godot::Basis = Godot::Basis::IDENTITY,
    @has_facing : Bool = false,
    @facing_normal : Godot::Vector3 = Godot::Vector3.new(0.0_f32, 0.0_f32, -1.0_f32),
    @facing_up : Godot::Vector3 = Godot::Vector3::UP,
    @facing_roll_rad : Float32 = 0.0_f32,
    @brush_size : Godot::Vector3 = Godot::Vector3.new(1.0_f32, 1.0_f32, 1.0_f32),
    @brush_depth : Float32 = 1.0_f32,
    @curve_tension : Float32 = -1.0_f32,
    @sharp_corner : Bool = false,
    @handle_in_length : Float32 = -1.0_f32,
    @handle_out_length : Float32 = -1.0_f32,
    @has_explicit_handle_in : Bool = false,
    @handle_in : Godot::Vector3 = Godot::Vector3::ZERO,
    @has_explicit_handle_out : Bool = false,
    @handle_out : Godot::Vector3 = Godot::Vector3::ZERO,
    @use_facing_tangent : Int32 = -1,
    @scale_tangent_by_brush : Bool = false,
    @tilt_deg : Float32 = 0.0_f32,
    @path_offset : Godot::Vector3 = Godot::Vector3::ZERO
  )
  end
end

class Godot::Path3D
  def self.import(
    map : Godot::Node,
    pattern : String | Array(String),
    *,
    curve_mode : PathCurveMode = PathCurveMode::CATMULL_ROM,
    tension : Float32 = 0.35_f32,
    closed : Bool = false,
    origin_mode : PathOriginMode = PathOriginMode::CENTER,
    bake_interval : Float32 = 0.2_f32,
    up_vector_enabled : Bool = true,
    use_facing_tangents : Bool = true,
    use_facing_roll_as_tilt : Bool = false,
    scale_tangents_by_brush : Bool = false,
    facing_material : Godot::Material? = nil,
    parent : Godot::Node? = nil,
    name : String = ""
  ) : Godot::Path3D
    path_node = Godot.create(Godot::Path3D)
    resolved_name = !name.strip.empty? ? name.strip : derive_default_path_name(pattern)
    path_node.set_name(resolved_name)

    if p = parent
      p.add_child(path_node) if p.alive?
    end

    path_node.import!(
      map,
      pattern,
      curve_mode: curve_mode,
      tension: tension,
      closed: closed,
      origin_mode: origin_mode,
      bake_interval: bake_interval,
      up_vector_enabled: up_vector_enabled,
      use_facing_tangents: use_facing_tangents,
      use_facing_roll_as_tilt: use_facing_roll_as_tilt,
      scale_tangents_by_brush: scale_tangents_by_brush,
      facing_material: facing_material
    )
    path_node
  end

  def import!(
    map : Godot::Node,
    pattern : String | Array(String),
    *,
    curve_mode : PathCurveMode = PathCurveMode::CATMULL_ROM,
    tension : Float32 = 0.35_f32,
    closed : Bool = false,
    origin_mode : PathOriginMode = PathOriginMode::CENTER,
    bake_interval : Float32 = 0.2_f32,
    up_vector_enabled : Bool = true,
    use_facing_tangents : Bool = true,
    use_facing_roll_as_tilt : Bool = false,
    scale_tangents_by_brush : Bool = false,
    facing_material : Godot::Material? = nil
  ) : Godot::Curve3D
    path_xf = is_inside_tree ? global_transform : get_transform
    built_curve = Godot::Path3D.build_curve(
      map,
      pattern,
      curve_mode: curve_mode,
      tension: tension,
      closed: closed,
      origin_mode: origin_mode,
      bake_interval: bake_interval,
      up_vector_enabled: up_vector_enabled,
      use_facing_tangents: use_facing_tangents,
      use_facing_roll_as_tilt: use_facing_roll_as_tilt,
      scale_tangents_by_brush: scale_tangents_by_brush,
      facing_material: facing_material,
      path_world_transform: path_xf,
      existing_curve: get_curve
    )
    set_curve(built_curve)
    built_curve
  end

  def self.build_curve(
    map : Godot::Node,
    pattern : String | Array(String),
    *,
    curve_mode : PathCurveMode = PathCurveMode::CATMULL_ROM,
    tension : Float32 = 0.35_f32,
    closed : Bool = false,
    origin_mode : PathOriginMode = PathOriginMode::CENTER,
    bake_interval : Float32 = 0.2_f32,
    up_vector_enabled : Bool = true,
    use_facing_tangents : Bool = true,
    use_facing_roll_as_tilt : Bool = false,
    scale_tangents_by_brush : Bool = false,
    facing_material : Godot::Material? = nil,
    path_world_transform : Godot::Transform3D = Godot::Transform3D::IDENTITY,
    existing_curve : Godot::Curve3D? = nil
  ) : Godot::Curve3D
    curve = if ex = existing_curve
              ex.alive? ? ex : Godot.create(Godot::Curve3D)
            else
              Godot.create(Godot::Curve3D)
            end
    curve.clear_points
    curve.set_bake_interval(Math.max(0.01_f32, bake_interval).to_f64)
    curve.set_up_vector_enabled(up_vector_enabled)

    waypoints = resolve_waypoints(map, pattern, origin_mode, facing_material)
    n = waypoints.size
    if n == 0
      curve.set_closed(false)
      return curve
    end

    inv_xf = path_world_transform.affine_inverse
    inv_basis = inv_xf.basis
    local_positions = Array(Godot::Vector3).new(n) { |i| inv_xf * waypoints[i].world_position }

    is_closed = closed && n >= 3
    curve.set_closed(is_closed)

    n.times do |i|
      wp = waypoints[i]
      pos = local_positions[i]
      in_vec, out_vec = compute_waypoint_handles(
        i, waypoints, local_positions, inv_basis, is_closed, curve_mode, tension, use_facing_tangents, scale_tangents_by_brush
      )
      curve.add_point(pos, in_vec, out_vec, -1_i64)

      tilt_rad = wp.tilt_deg * (Math::PI.to_f32 / 180.0_f32)
      tilt_rad += wp.facing_roll_rad if use_facing_roll_as_tilt && wp.has_facing
      curve.set_point_tilt(i.to_i64, tilt_rad.to_f64)
    end

    curve
  end

  def self.resolve_waypoints(
    map : Godot::Node,
    pattern : String | Array(String),
    origin_mode : PathOriginMode = PathOriginMode::CENTER,
    facing_material : Godot::Material? = nil
  ) : Array(PathWaypointData)
    results = [] of PathWaypointData
    return results unless map.alive?

    patterns = case pattern
               when String        then RebuildHandler.collect_pattern_list([pattern])
               when Array(String) then RebuildHandler.collect_pattern_list(pattern)
               else                    [] of String
               end
    return results if patterns.empty?

    matched_nodes = [] of Godot::Node
    seen = Set(UInt64).new

    search_roots = [] of Godot::Node
    if direct_map = map.get_node_or_null("Map")
      search_roots << direct_map if direct_map.alive?
    end
    search_roots << map

    search_roots.each do |root|
      patterns.each do |pat|
        is_wildcard = pat.includes?('*') || pat.includes?('?')
        candidates = [] of Godot::Node
        if !is_wildcard
          if direct = root.get_node_or_null(pat)
            candidates << direct if direct.alive?
          end
          if candidates.empty?
            query_pat = pat.includes?('/') ? pat : "**/#{pat}"
            candidates.concat(root * query_pat)
          end
        else
          query_pat = pat.includes?('/') ? pat : "**/#{pat}"
          candidates.concat(root * query_pat)
        end

        candidates.each do |ch|
          next unless ch.alive?
          next if ch.has_meta("aligner_id")
          next unless Helpers.separate_map_entity?(ch) || ch.is_a?(ReferenceBrush) || ch.is_a?(ReferencePoint) || ch.has_meta("is_reference_node")
          if ch.godot_as?(Godot::Node3D) && !seen.includes?(ch.instance_id)
            seen << ch.instance_id
            matched_nodes << ch
          end
        end
      end
    end

    active_facing_mat = facing_material || Helpers.default_facing_material

    matched_nodes.each_with_index do |node, idx|
      if n3d = node.godot_as?(Godot::Node3D)
        results << extract_waypoint_data(n3d, idx, origin_mode, active_facing_mat)
      end
    end

    results.sort! do |a, b|
      a_has_exp = a.explicit_index >= 0 ? 0 : 1
      b_has_exp = b.explicit_index >= 0 ? 0 : 1
      cmp = a_has_exp <=> b_has_exp
      cmp = a.explicit_index <=> b.explicit_index if cmp == 0 && a.explicit_index >= 0
      cmp = a.prefix <=> b.prefix if cmp == 0
      if cmp == 0
        a_has_num = a.has_trailing_number ? 0 : 1
        b_has_num = b.has_trailing_number ? 0 : 1
        cmp = a_has_num <=> b_has_num
      end
      cmp = a.trailing_number <=> b.trailing_number if cmp == 0 && a.has_trailing_number
      cmp = a.child_order <=> b.child_order if cmp == 0
      cmp
    end

    results
  end

  def self.parse_natural_name_suffix(name : String) : Tuple(String, Bool, Int32)
    s = name.strip
    return {"", false, -1} if s.empty?

    i = s.size - 1
    while i >= 0 && s[i].ascii_number?
      i -= 1
    end

    if i < s.size - 1
      prefix = i >= 0 ? s[0..i] : ""
      num_str = s[(i + 1)..-1]
      if num = num_str.to_i32?
        return {prefix, true, num}
      end
    end
    {s, false, -1}
  end

  private def self.derive_default_path_name(pattern : String | Array(String)) : String
    first = case pattern
            when String        then pattern.split(',').first?.try(&.strip) || "ImportedPath3D"
            when Array(String) then pattern.first?.try(&.strip) || "ImportedPath3D"
            else                    "ImportedPath3D"
            end
    base = first.gsub('*', "").gsub('?', "").rstrip('_').rstrip('-').strip
    base.empty? ? "ImportedPath3D" : "#{base}_path"
  end

  private def self.extract_waypoint_data(
    n3d : Godot::Node3D,
    child_order : Int32,
    origin_mode : PathOriginMode,
    facing_mat : Godot::Material?
  ) : PathWaypointData
    node_name = n3d.get_name.to_s
    prefix, has_num, trailing_num = parse_natural_name_suffix(node_name)

    world_basis = n3d.is_inside_tree ? n3d.global_basis : n3d.get_basis
    world_pos = n3d.is_inside_tree ? n3d.global_position : n3d.get_position
    has_facing = false
    facing_normal = (world_basis * Godot::Vector3.new(0.0_f32, 0.0_f32, -1.0_f32)).normalized
    facing_up = (world_basis * Godot::Vector3.new(0.0_f32, 1.0_f32, 0.0_f32)).normalized
    facing_roll_rad = 0.0_f32
    brush_size = Godot::Vector3.new(1.0_f32, 1.0_f32, 1.0_f32)
    brush_depth = 1.0_f32

    if info = Helpers.get_facing_info(n3d, facing_mat, allow_unfaced_fallback: false, fallback_facing_names: ["special/waypoint", "special/camera", "special/link", "special/marking_*"])
      has_facing = info.has_facing_surface
      brush_size = Godot::Vector3.new(Math.max(info.width, 0.01_f32), Math.max(info.height, 0.01_f32), Math.max(info.depth, 0.01_f32))
      brush_depth = Math.max(info.depth, 0.01_f32)

      local_origin = case origin_mode
                     when PathOriginMode::BOTTOM_CENTER
                       aabb = resolve_node_local_aabb(n3d)
                       Godot::Vector3.new(aabb.position.x + aabb.size.x * 0.5_f32, aabb.position.y, aabb.position.z + aabb.size.z * 0.5_f32)
                     when PathOriginMode::BACK_FACE
                       info.back_face_center
                     when PathOriginMode::FRONT_FACE
                       info.front_face_center
                     else
                       info.local_center
                     end
      world_pos = n3d.is_inside_tree ? n3d.to_global(local_origin) : (n3d.get_position + (world_basis * local_origin))
      if has_facing
        facing_normal = (world_basis * info.normal).normalized
        facing_up = (world_basis * info.up).normalized
        facing_roll_rad = compute_roll_around_normal(facing_normal, facing_up)
      end
    else
      aabb = resolve_node_local_aabb(n3d)
      if aabb.size.length_squared > 0.0001_f32
        brush_size = Godot::Vector3.new(Math.max(aabb.size.x, 0.01_f32), Math.max(aabb.size.y, 0.01_f32), Math.max(aabb.size.z, 0.01_f32))
        brush_depth = Math.max(aabb.size.x, Math.max(aabb.size.y, aabb.size.z))
        local_origin = case origin_mode
                       when PathOriginMode::BOTTOM_CENTER
                         Godot::Vector3.new(aabb.position.x + aabb.size.x * 0.5_f32, aabb.position.y, aabb.position.z + aabb.size.z * 0.5_f32)
                       else
                         aabb.position + (aabb.size * 0.5_f32)
                       end
        world_pos = n3d.is_inside_tree ? n3d.to_global(local_origin) : (n3d.get_position + (world_basis * local_origin))
      end
    end

    curve_tension = -1.0_f32
    sharp_corner = false
    handle_in_length = -1.0_f32
    handle_out_length = -1.0_f32
    has_explicit_handle_in = n3d.has_meta("has_explicit_handle_in")
    handle_in = Godot::Vector3::ZERO
    has_explicit_handle_out = n3d.has_meta("has_explicit_handle_out")
    handle_out = Godot::Vector3::ZERO
    use_facing_tangent = -1
    scale_tangent_by_brush = false
    tilt_deg = 0.0_f32
    path_offset = Godot::Vector3::ZERO
    explicit_index = -1

    if inst = Godot::Bridge.find_alive_instance(n3d.pointer)
      if rb = inst.as?(ReferenceBrush)
        curve_tension = rb.curve_tension
        sharp_corner = rb.sharp_corner
        handle_in_length = rb.handle_in_length
        handle_out_length = rb.handle_out_length
        handle_in = rb.handle_in
        has_explicit_handle_in ||= handle_in.length_squared > 0.000001_f32
        handle_out = rb.handle_out
        has_explicit_handle_out ||= handle_out.length_squared > 0.000001_f32
        use_facing_tangent = rb.use_facing_tangent
        scale_tangent_by_brush = rb.scale_tangent_by_brush
        tilt_deg = rb.tilt_deg
        path_offset = rb.path_offset
        explicit_index = rb.path_index
      elsif rp = inst.as?(ReferencePoint)
        curve_tension = rp.curve_tension
        sharp_corner = rp.sharp_corner
        handle_in_length = rp.handle_in_length
        handle_out_length = rp.handle_out_length
        handle_in = rp.handle_in
        has_explicit_handle_in ||= handle_in.length_squared > 0.000001_f32
        handle_out = rp.handle_out
        has_explicit_handle_out ||= handle_out.length_squared > 0.000001_f32
        use_facing_tangent = rp.use_facing_tangent
        scale_tangent_by_brush = rp.scale_tangent_by_brush
        tilt_deg = rp.tilt_deg
        path_offset = rp.path_offset
        explicit_index = rp.path_index
      end
    end

    if props = Helpers.resolve_entity_properties(n3d)
      if curve_tension < 0.0_f32
        if props.has_key?("curve_tension")
          curve_tension = Helpers.parse_float(props["curve_tension"], curve_tension)
        elsif props.has_key?("tension")
          curve_tension = Helpers.parse_float(props["tension"], curve_tension)
        end
      end
      if !sharp_corner
        if props.has_key?("sharp_corner")
          sharp_corner = Helpers.parse_bool(props["sharp_corner"], sharp_corner)
        elsif props.has_key?("corner")
          sharp_corner = Helpers.parse_bool(props["corner"], sharp_corner)
        elsif props.has_key?("sharp")
          sharp_corner = Helpers.parse_bool(props["sharp"], sharp_corner)
        end
      end
      if handle_in_length < 0.0_f32
        if props.has_key?("handle_in_length")
          handle_in_length = Helpers.parse_float(props["handle_in_length"], handle_in_length)
        elsif props.has_key?("in_length")
          handle_in_length = Helpers.parse_float(props["in_length"], handle_in_length)
        end
      end
      if handle_out_length < 0.0_f32
        if props.has_key?("handle_out_length")
          handle_out_length = Helpers.parse_float(props["handle_out_length"], handle_out_length)
        elsif props.has_key?("out_length")
          handle_out_length = Helpers.parse_float(props["out_length"], handle_out_length)
        end
      end
      if !has_explicit_handle_in
        if props.has_key?("handle_in")
          s = (props["handle_in"].as_s rescue "").strip
          if !s.empty?
            handle_in = Helpers.parse_vector3(props["handle_in"], handle_in)
            has_explicit_handle_in = true
          end
        elsif props.has_key?("point_in")
          s = (props["point_in"].as_s rescue "").strip
          if !s.empty?
            handle_in = Helpers.parse_vector3(props["point_in"], handle_in)
            has_explicit_handle_in = true
          end
        end
      end
      if !has_explicit_handle_out
        if props.has_key?("handle_out")
          s = (props["handle_out"].as_s rescue "").strip
          if !s.empty?
            handle_out = Helpers.parse_vector3(props["handle_out"], handle_out)
            has_explicit_handle_out = true
          end
        elsif props.has_key?("point_out")
          s = (props["point_out"].as_s rescue "").strip
          if !s.empty?
            handle_out = Helpers.parse_vector3(props["point_out"], handle_out)
            has_explicit_handle_out = true
          end
        end
      end
      if use_facing_tangent == -1 && props.has_key?("use_facing_tangent")
        use_facing_tangent = Helpers.parse_int(props["use_facing_tangent"], use_facing_tangent).clamp(-1, 1)
      end
      if !scale_tangent_by_brush && props.has_key?("scale_tangent_by_brush")
        scale_tangent_by_brush = Helpers.parse_bool(props["scale_tangent_by_brush"], scale_tangent_by_brush)
      end
      if tilt_deg == 0.0_f32
        if props.has_key?("tilt_deg")
          tilt_deg = Helpers.parse_float(props["tilt_deg"], tilt_deg)
        elsif props.has_key?("tilt")
          tilt_deg = Helpers.parse_float(props["tilt"], tilt_deg)
        end
      end
      if path_offset.length_squared <= 0.000001_f32
        if props.has_key?("path_offset")
          path_offset = Helpers.parse_vector3(props["path_offset"], path_offset)
        elsif props.has_key?("offset")
          path_offset = Helpers.parse_vector3(props["offset"], path_offset)
        end
      end
      if explicit_index < 0
        if props.has_key?("path_index")
          explicit_index = Helpers.parse_int(props["path_index"], explicit_index)
        elsif props.has_key?("order")
          explicit_index = Helpers.parse_int(props["order"], explicit_index)
        end
      end
      if !has_facing && (props.has_key?("angles") || props.has_key?("mangle") || props.has_key?("angle"))
        facing_normal = (world_basis * Godot::Vector3.new(0.0_f32, 0.0_f32, -1.0_f32)).normalized
        facing_up = (world_basis * Godot::Vector3.new(0.0_f32, 1.0_f32, 0.0_f32)).normalized
        facing_roll_rad = compute_roll_around_normal(facing_normal, facing_up)
        has_facing = true if n3d.is_a?(ReferencePoint)
      end
    end

    world_pos += path_offset if path_offset.length_squared > 0.000001_f32

    PathWaypointData.new(
      node: n3d,
      name: node_name,
      explicit_index: explicit_index,
      prefix: prefix,
      has_trailing_number: has_num,
      trailing_number: trailing_num,
      child_order: child_order,
      world_position: world_pos,
      world_basis: world_basis,
      has_facing: has_facing,
      facing_normal: facing_normal,
      facing_up: facing_up,
      facing_roll_rad: facing_roll_rad,
      brush_size: brush_size,
      brush_depth: brush_depth,
      curve_tension: curve_tension,
      sharp_corner: sharp_corner,
      handle_in_length: handle_in_length,
      handle_out_length: handle_out_length,
      has_explicit_handle_in: has_explicit_handle_in,
      handle_in: handle_in,
      has_explicit_handle_out: has_explicit_handle_out,
      handle_out: handle_out,
      use_facing_tangent: use_facing_tangent,
      scale_tangent_by_brush: scale_tangent_by_brush,
      tilt_deg: tilt_deg,
      path_offset: path_offset
    )
  end

  private def self.resolve_node_local_aabb(n3d : Godot::Node3D) : Godot::AABB
    if rb = n3d.godot_as?(ReferenceBrush)
      return rb.brush_aabb
    end
    if n3d.has_meta("reference_aabb_size")
      return Godot::AABB.new(n3d.get_meta_vector3("reference_aabb_pos"), n3d.get_meta_vector3("reference_aabb_size"))
    end
    if mi = Helpers.find_brush_mesh_instance(n3d)
      return mi.get_aabb if mi.alive?
    end
    Godot::AABB.new(Godot::Vector3::ZERO, Godot::Vector3::ZERO)
  end

  private def self.compute_roll_around_normal(normal : Godot::Vector3, up_vec : Godot::Vector3) : Float32
    fwd = normal.normalized
    ref_up = fwd.dot(Godot::Vector3::UP).abs > 0.98_f32 ? Godot::Vector3.new(0.0_f32, 0.0_f32, 1.0_f32) : Godot::Vector3::UP
    right = fwd.cross(ref_up).normalized
    ortho_up = right.cross(fwd).normalized
    proj_up = (up_vec - fwd * up_vec.dot(fwd))
    return 0.0_f32 if proj_up.length_squared < 0.0001_f32
    proj_up = proj_up.normalized
    Math.atan2(proj_up.dot(right), proj_up.dot(ortho_up))
  end

  private def self.compute_waypoint_handles(
    idx : Int32,
    waypoints : Array(PathWaypointData),
    local_positions : Array(Godot::Vector3),
    inv_basis : Godot::Basis,
    is_closed : Bool,
    curve_mode : PathCurveMode,
    default_tension : Float32,
    use_facing_tangents : Bool,
    scale_tangents_by_brush : Bool
  ) : Tuple(Godot::Vector3, Godot::Vector3)
    n = waypoints.size
    wp = waypoints[idx]

    if n <= 1 || wp.sharp_corner
      in_v = wp.has_explicit_handle_in ? wp.handle_in : Godot::Vector3::ZERO
      out_v = wp.has_explicit_handle_out ? wp.handle_out : Godot::Vector3::ZERO
      return {in_v, out_v}
    end

    tau = wp.curve_tension >= 0.0_f32 ? wp.curve_tension : default_tension
    if curve_mode == PathCurveMode::LINEAR && wp.curve_tension < 0.0_f32 && wp.use_facing_tangent != 1 && wp.handle_in_length < 0.0_f32 && wp.handle_out_length < 0.0_f32
      in_v = wp.has_explicit_handle_in ? wp.handle_in : Godot::Vector3::ZERO
      out_v = wp.has_explicit_handle_out ? wp.handle_out : Godot::Vector3::ZERO
      return {in_v, out_v}
    end

    if tau <= 0.0001_f32 && wp.handle_in_length < 0.0_f32 && wp.handle_out_length < 0.0_f32 && !wp.has_explicit_handle_in && !wp.has_explicit_handle_out
      return {Godot::Vector3::ZERO, Godot::Vector3::ZERO}
    end

    has_prev = is_closed || idx > 0
    has_next = is_closed || idx < (n - 1)
    prev_idx = (idx - 1 + n) % n
    next_idx = (idx + 1) % n

    pos = local_positions[idx]
    d_prev = has_prev ? (pos - local_positions[prev_idx]) : Godot::Vector3::ZERO
    d_next = has_next ? (local_positions[next_idx] - pos) : Godot::Vector3::ZERO
    len_prev = d_prev.length
    len_next = d_next.length

    should_use_facing = case wp.use_facing_tangent
                        when 1 then true
                        when 0 then false
                        else        (curve_mode == PathCurveMode::FACING_TANGENT && wp.has_facing) || (use_facing_tangents && wp.has_facing)
                        end

    tangent_dir = if should_use_facing
                    local_n = inv_basis * wp.facing_normal
                    local_n.length_squared > 0.0001_f32 ? local_n.normalized : Godot::Vector3.new(0.0_f32, 0.0_f32, -1.0_f32)
                  elsif has_prev && has_next
                    u_prev = len_prev > 0.0001_f32 ? (d_prev / len_prev) : Godot::Vector3::ZERO
                    u_next = len_next > 0.0001_f32 ? (d_next / len_next) : Godot::Vector3::ZERO
                    sum = u_prev + u_next
                    if sum.length_squared > 0.0001_f32
                      sum.normalized
                    elsif len_next > 0.0001_f32
                      u_next
                    else
                      u_prev
                    end
                  elsif has_next
                    len_next > 0.0001_f32 ? (d_next / len_next) : Godot::Vector3::ZERO
                  elsif has_prev
                    len_prev > 0.0001_f32 ? (d_prev / len_prev) : Godot::Vector3::ZERO
                  else
                    Godot::Vector3::ZERO
                  end

    brush_mult = (scale_tangents_by_brush || wp.scale_tangent_by_brush) ? Math.max(0.05_f32, wp.brush_depth) : 1.0_f32
    ref_len = if has_prev && has_next
                (len_prev + len_next) * 0.5_f32
              elsif has_next
                len_next
              elsif has_prev
                len_prev
              else
                1.0_f32
              end

    in_len = if wp.handle_in_length >= 0.0_f32
               wp.handle_in_length * brush_mult
             elsif has_prev
               len_prev * tau * brush_mult
             elsif should_use_facing
               ref_len * tau * brush_mult
             else
               0.0_f32
             end

    out_len = if wp.handle_out_length >= 0.0_f32
                wp.handle_out_length * brush_mult
              elsif has_next
                len_next * tau * brush_mult
              elsif should_use_facing
                ref_len * tau * brush_mult
              else
                0.0_f32
              end

    in_vec = wp.has_explicit_handle_in ? wp.handle_in : (-tangent_dir * in_len)
    out_vec = wp.has_explicit_handle_out ? wp.handle_out : (tangent_dir * out_len)
    {in_vec, out_vec}
  end
end

@[Tool]
node PathImporter < RebuildHandler do
  @[Export]
  property references : Node? = nil

  @[Export]
  property pattern : String = "path_*"

  @[Export]
  property targets : Array(String) = [] of String

  @[Export]
  property target_path_node : Path3D? = nil

  @[ExportEnum(PathCurveMode)]
  property curve_mode : Int32 = PathCurveMode::CATMULL_ROM.value

  @[Export(range: 0.0_f32..1.5_f32, step: 0.05_f32)]
  property tension : Float32 = 0.35_f32

  @[Export]
  property closed : Bool = false

  @[ExportEnum(PathOriginMode)]
  property origin_mode : Int32 = PathOriginMode::CENTER.value

  @[Export(range: 0.02_f32..5.0_f32, step: 0.02_f32)]
  property bake_interval : Float32 = 0.2_f32

  @[Export]
  property up_vector_enabled : Bool = true

  @[Export]
  property use_facing_tangents : Bool = true

  @[Export]
  property use_facing_roll_as_tilt : Bool = false

  @[Export]
  property scale_tangents_by_brush : Bool = false

  @[Export]
  property debug_draw_curve : Bool = true

  @[ExportToolButton("Import Path3D")]
  def import_path_button_action : Void
    rebuild
  end

  def _ready : Void
    set_process(Engine.is_editor_hint)
    perform_rebuild_step if !Helpers.scene_authoring_mode?(self)
  end

  def _process(_delta : Float64) : Void
    unless Engine.is_editor_hint
      set_process(false) unless @pointer.null?
      return
    end
    return unless alive? && @debug_draw_curve && Diorite::DebugDrawManager.active_count > 0 && is_inside_tree && is_visible_in_tree
    draw_diorite_curve_preview
  end

  def perform_rebuild_step : Void
    import_path!
  end

  def import_path!(explicit_root : Godot::Node? = nil) : Godot::Path3D?
    return nil unless alive?
    search_root = resolve_references_root(explicit_root || @references)
    return nil unless search_root && search_root.alive?

    all_patterns = [] of String
    all_patterns << @pattern.strip unless @pattern.strip.empty?
    all_patterns.concat(RebuildHandler.collect_pattern_list(@targets))
    return nil if all_patterns.empty?

    p3d = ensure_target_path_node!
    return nil unless p3d && p3d.alive?

    mode_val = PathCurveMode.from_value?(@curve_mode) || PathCurveMode::CATMULL_ROM
    orig_val = PathOriginMode.from_value?(@origin_mode) || PathOriginMode::CENTER

    p3d.import!(
      search_root,
      all_patterns,
      curve_mode: mode_val,
      tension: @tension,
      closed: @closed,
      origin_mode: orig_val,
      bake_interval: @bake_interval,
      up_vector_enabled: @up_vector_enabled,
      use_facing_tangents: @use_facing_tangents,
      use_facing_roll_as_tilt: @use_facing_roll_as_tilt,
      scale_tangents_by_brush: @scale_tangents_by_brush
    )
    p3d
  end

  def ensure_target_path_node! : Godot::Path3D?
    if tp = @target_path_node
      return tp if tp.alive?
    end
    if self_p3d = self.godot_as?(Godot::Path3D)
      return self_p3d
    end
    if existing = get_node_or_null("ImportedPath3D").try(&.godot_as?(Godot::Path3D))
      return existing if existing.alive?
    end
    created = Godot.create(Godot::Path3D)
    created.set_name("ImportedPath3D")
    add_child(created)
    if is_inside_tree
      if esr = get_tree.try(&.get_edited_scene_root)
        created.set_owner(esr) if esr.alive?
      elsif ow = get_owner
        created.set_owner(ow) if ow.alive?
      end
    end
    created
  end

  private def draw_diorite_curve_preview : Void
    p3d = @target_path_node || get_node_or_null("ImportedPath3D").try(&.godot_as?(Godot::Path3D))
    return unless p3d && p3d.alive?
    curve = p3d.get_curve
    return unless curve && curve.alive?
    pt_count = curve.get_point_count
    return if pt_count <= 0

    xf = p3d.is_inside_tree ? p3d.global_transform : global_transform
    curve_col = Color.new(0.20_f32, 0.90_f32, 1.00_f32, 0.95_f32)
    handle_col = Color.new(1.00_f32, 0.65_f32, 0.15_f32, 0.90_f32)
    pt_col = Color.new(0.30_f32, 1.00_f32, 0.45_f32, 0.95_f32)

    pt_count.times do |i|
      p_world = xf * curve.get_point_position(i)
      in_world = xf * (curve.get_point_position(i) + curve.get_point_in(i))
      out_world = xf * (curve.get_point_position(i) + curve.get_point_out(i))
      DebugDraw.sphere_3d(p_world, 0.08_f32, pt_col)
      if curve.get_point_in(i).length_squared > 0.0001_f32
        DebugDraw.line_3d(p_world, in_world, handle_col)
        DebugDraw.sphere_3d(in_world, 0.045_f32, handle_col)
      end
      if curve.get_point_out(i).length_squared > 0.0001_f32
        DebugDraw.line_3d(p_world, out_world, handle_col)
        DebugDraw.sphere_3d(out_world, 0.045_f32, handle_col)
      end
    end

    baked_len = curve.get_baked_length.to_f32
    if baked_len > 0.01_f32
      steps = (baked_len / Math.max(0.15_f32, @bake_interval)).ceil.to_i32.clamp(4, 256)
      prev_p = xf * curve.sample_baked(0.0_f64, true)
      (1..steps).each do |s|
        dist = (s.to_f32 / steps.to_f32) * baked_len
        curr_p = xf * curve.sample_baked(dist.to_f64, true)
        DebugDraw.line_3d(prev_p, curr_p, curve_col)
        prev_p = curr_p
      end
    end
  end
end
