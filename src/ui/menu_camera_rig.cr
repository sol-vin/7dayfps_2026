# Dynamic 3D background camera rig for Main Menu (and optional Pause Menu background).
#
# Resolves `reference_brush` waypoints (`pause_camera_1` and `pause_camera_2`) if placed in the map,
# or synthesizes a scenic workshop camera glide looking across the alchemy room toward the `WorldPotionOrb`
# when no explicit `pause_camera_*` brushes are authored yet.
node MenuCameraRig < Node3D do
  INVERSE_SCALE = 32.0_f32

  @[Export]
  property camera_1_name : String = "pause_camera_1"

  @[Export]
  property camera_2_name : String = "pause_camera_2"

  @[Export]
  property fallback_map_path : String = "res://maps/main.map"

  @[Export(range: 1.0_f32..120.0_f32, step: 0.5_f32)]
  property leg_duration_sec : Float32 = 14.0_f32

  @[Export(range: 40.0_f32..120.0_f32, step: 1.0_f32)]
  property camera_fov : Float32 = 80.0_f32

  @[Export]
  property active : Bool = true

  getter pose_1 : Transform3D = Transform3D::IDENTITY
  getter pose_2 : Transform3D = Transform3D::IDENTITY
  getter has_resolved_poses : Bool = false
  getter elapsed_sec : Float64 = 0.0

  @camera : Godot::Camera3D? = nil
  @search_root : Godot::Node? = nil

  def self.camera_basis_from_forward_and_up(forward : Vector3, up_hint : Vector3 = Vector3::UP) : Basis
    fwd = forward.length_squared > 1e-6_f32 ? forward.normalized : Vector3.new(0.0_f32, 0.0_f32, -1.0_f32)
    cam_z = -fwd
    up_ref = up_hint.length_squared > 1e-6_f32 ? up_hint.normalized : Vector3::UP
    if up_ref.cross(cam_z).length_squared < 1e-5_f32
      up_ref = cam_z.y.abs < 0.9_f32 ? Vector3::UP : Vector3.new(0.0_f32, 0.0_f32, -1.0_f32)
    end
    cam_x = up_ref.cross(cam_z).normalized
    cam_y = cam_z.cross(cam_x).normalized
    Basis.from_axes(cam_x, cam_y, cam_z).orthonormalized
  end

  def self.look_at_pose(eye : Vector3, target : Vector3, up_hint : Vector3 = Vector3::UP) : Transform3D
    dir = target - eye
    fwd = dir.length_squared > 1e-5_f32 ? dir.normalized : Vector3::FORWARD
    Transform3D.new(camera_basis_from_forward_and_up(fwd, up_hint), eye)
  end

  def self.blend_factor_at(elapsed : Float64, leg_duration : Float32) : Float32
    dur = Math.max(0.25_f64, leg_duration.to_f64)
    phase = elapsed / dur
    (0.5_f64 - 0.5_f64 * Math.cos(Math::PI * phase)).to_f32.clamp(0.0_f32, 1.0_f32)
  end

  def self.interpolate_poses(a : Transform3D, b : Transform3D, t : Float32) : Transform3D
    u = t.clamp(0.0_f32, 1.0_f32)
    pos = a.origin.lerp(b.origin, u)
    qa = SUCCCamera.basis_to_quaternion(a.basis)
    qb = SUCCCamera.basis_to_quaternion(b.basis)
    dot = qa.x * qb.x + qa.y * qb.y + qa.z * qb.z + qa.w * qb.w
    if dot < 0.0_f32
      qb = Quaternion.new(-qb.x, -qb.y, -qb.z, -qb.w)
    end
    q_blend = qa.slerp(qb, u).normalized
    Transform3D.new(SUCCCamera.quaternion_to_basis(q_blend), pos)
  end

  def camera : Godot::Camera3D?
    ensure_camera! if alive?
    @camera
  end

  def _ready : Void
    set_process_mode(Godot::Node::ProcessMode::ProcessModeAlways)
    ensure_camera!
    resolve_waypoints!(@search_root)
    apply_current_pose!
    sync_camera_active!
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    return unless @active
    step_camera(delta)
  end

  def set_rig_active(enabled : Bool, restore_camera : Godot::Camera3D? = nil) : Void
    @active = enabled
    sync_camera_active!(restore_camera)
    apply_current_pose! if @active
  end

  def step_camera(delta : Float64) : Void
    return unless alive?
    resolve_waypoints!(@search_root) unless @has_resolved_poses
    @elapsed_sec += Math.max(0.0, delta)
    apply_current_pose!
  end

  def current_pose : Transform3D
    u = MenuCameraRig.blend_factor_at(@elapsed_sec, @leg_duration_sec)
    MenuCameraRig.interpolate_poses(@pose_1, @pose_2, u)
  end

  def resolve_waypoints!(search_root : Godot::Node? = nil) : Bool
    @search_root = search_root if search_root

    root = resolve_search_root(search_root || @search_root)
    p1 = root ? find_scene_camera_pose(root, @camera_1_name) : nil
    p2 = root ? find_scene_camera_pose(root, @camera_2_name) : nil

    if p1 && p2
      @pose_1 = p1
      @pose_2 = p2
      @has_resolved_poses = true
      apply_current_pose!
      return true
    elsif only_pose = (p1 || p2)
      @pose_1 = only_pose
      @pose_2 = only_pose
      @has_resolved_poses = true
      apply_current_pose!
      return true
    end

    # Scenic workshop fallback derived from `PlayerSpawn` & `WorldPotionOrb`
    if root
      scenic_1, scenic_2 = compute_scenic_fallback_poses(root)
      @pose_1 = scenic_1
      @pose_2 = scenic_2
      @has_resolved_poses = true
      apply_current_pose!
      return true
    end

    false
  end

  private def compute_scenic_fallback_poses(root : Godot::Node) : Tuple(Transform3D, Transform3D)
    focal = Vector3.new(0.0_f32, 1.05_f32, -0.25_f32)
    spawn_base = Vector3.new(-3.2_f32, 0.0_f32, 1.25_f32)

    found_orbs = root.find_children("*", "WorldPotionOrb", true, false)
    if found_orbs.size > 0_i64
      if orb_3d = found_orbs[0_i64].godot_as?(Godot::Node3D)
        op = orb_3d.is_inside_tree ? orb_3d.global_position : orb_3d.position
        focal = op + Vector3.new(0.0_f32, 0.30_f32, 0.0_f32)
      end
    end

    found_spawns = root.find_children("*", "PlayerSpawn", true, false)
    if found_spawns.size > 0_i64
      if sp_3d = found_spawns[0_i64].godot_as?(Godot::Node3D)
        spawn_base = sp_3d.is_inside_tree ? sp_3d.global_position : sp_3d.position
      end
    elsif succ = root.get_node_or_null("SUCCCharacter").try(&.godot_as?(Godot::Node3D))
      spawn_base = succ.is_inside_tree ? succ.global_position : succ.position
    end

    eye_base = spawn_base + Vector3.new(0.0_f32, 1.72_f32, 0.0_f32)
    to_focal = focal - eye_base
    flat = Vector3.new(to_focal.x, 0.0_f32, to_focal.z)
    fwd_flat = flat.length_squared > 0.01_f32 ? flat.normalized : Vector3.new(0.85_f32, 0.0_f32, -0.52_f32).normalized
    right_flat = Vector3.new(-fwd_flat.z, 0.0_f32, fwd_flat.x).normalized

    eye_1 = eye_base - right_flat * 0.65_f32 + fwd_flat * 0.25_f32
    eye_2 = eye_base + right_flat * 0.95_f32 + fwd_flat * 0.65_f32 + Vector3.new(0.0_f32, 0.22_f32, 0.0_f32)

    {
      MenuCameraRig.look_at_pose(eye_1, focal),
      MenuCameraRig.look_at_pose(eye_2, focal + Vector3.new(0.0_f32, 0.10_f32, 0.0_f32)),
    }
  end

  private def apply_current_pose! : Void
    return unless alive? && @has_resolved_poses
    xf = current_pose
    if is_inside_tree
      self.global_transform = xf
    else
      self.transform = xf
    end
    if cam = @camera
      if cam.alive?
        cam.transform = Transform3D::IDENTITY
        cam.set_fov(@camera_fov.clamp(40.0_f32, 120.0_f32).to_f64)
      end
    end
  end

  private def ensure_camera! : Godot::Camera3D?
    return nil unless alive?
    if existing = @camera
      return existing if !existing.pointer.null? && existing.alive?
    end
    cam = get_node_or_null("MenuCamera3D").try(&.godot_as?(Godot::Camera3D))
    if !cam || cam.not_nil!.pointer.null? || !cam.not_nil!.alive?
      cam = Godot.create(Godot::Camera3D)
      cam.set_name("MenuCamera3D")
      cam.set_near(0.05_f64)
      cam.set_fov(@camera_fov.clamp(40.0_f32, 120.0_f32).to_f64)
      add_child(cam)
    end
    @camera = cam
    cam
  end

  private def sync_camera_active!(restore_camera : Godot::Camera3D? = nil) : Void
    cam = ensure_camera!
    return unless cam && cam.alive?
    cam.set_fov(@camera_fov.clamp(40.0_f32, 120.0_f32).to_f64)
    if @active
      if cam.is_inside_tree
        cam.make_current
      else
        cam.set_current(true)
      end
    else
      cam.set_current(false)
      if rc = restore_camera
        if !rc.pointer.null? && rc.alive?
          if rc.is_inside_tree
            rc.make_current
          else
            rc.set_current(true)
          end
        end
      end
    end
  end

  private def resolve_search_root(explicit : Godot::Node?) : Godot::Node?
    if ex = explicit
      return ex if !ex.pointer.null? && ex.alive?
    end
    if alive? && is_inside_tree
      tree = get_tree
      if !tree.pointer.null? && tree.alive?
        cs = tree.get_current_scene
        return cs if !cs.pointer.null? && cs.alive?
        r = tree.get_root
        return r if !r.pointer.null? && r.alive?
      end
    end
    if alive?
      p = get_parent
      return p if p && !p.pointer.null? && p.alive?
    end
    nil
  end

  private def find_scene_camera_pose(root : Godot::Node, target_name : String) : Transform3D?
    clean = target_name.strip
    return nil if clean.empty?

    matched_node : Godot::Node3D? = nil
    found_direct = root.find_children(clean, "Node3D", true, false)
    if found_direct.size > 0_i64
      matched_node = found_direct[0_i64].godot_as?(Godot::Node3D)
    end

    if matched_node.nil?
      matched_node = search_entity_by_prop_name(root, clean)
    end
    return nil unless node = matched_node
    return nil unless node.alive?

    if mi = Helpers.find_brush_mesh_instance(node)
      mi.set_visible(false) if mi.alive?
    end

    local_center = Vector3::ZERO
    local_normal = Vector3.new(0.0_f32, 0.0_f32, -1.0_f32)
    local_up = Vector3::UP

    if info = Helpers.get_facing_info(node, Helpers.default_facing_material, allow_unfaced_fallback: false, fallback_facing_names: ["special/camera", "special/waypoint", "special/link", "special/marking_*"])
      local_center = info.local_center
      local_normal = info.normal
      local_up = info.up
    elsif node.has_meta("facing_has_cache")
      local_normal = node.get_meta_vector3("facing_normal")
      local_up = node.get_meta_vector3("facing_up")
      if node.has_meta("reference_center")
        local_center = node.get_meta_vector3("reference_center")
      end
    end

    world_pos = if rb = node.godot_as?(ReferenceBrush)
                  rb.world_center
                else
                  node.is_inside_tree ? node.to_global(local_center) : (node.global_transform * local_center)
                end

    gb = node.global_basis
    world_fwd = (gb * local_normal).normalized
    world_up = (gb * local_up).normalized
    cam_basis = MenuCameraRig.camera_basis_from_forward_and_up(world_fwd, world_up)
    Transform3D.new(cam_basis, world_pos)
  end

  private def search_entity_by_prop_name(node : Godot::Node, target_name : String) : Godot::Node3D?
    return nil if node.pointer.null? || !node.alive?
    if rb = node.godot_as?(ReferenceBrush)
      props = rb.func_godot_properties
      if props.has_key?("name")
        nm = (props["name"].as_s rescue "").strip
        return rb if nm == target_name
      end
    end
    node.children.each do |ch|
      if found = search_entity_by_prop_name(ch, target_name)
        return found
      end
    end
    nil
  end
end
