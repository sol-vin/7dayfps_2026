# ==============================================================================
# WorldLightSampler — 3D Scene Irradiance & Shadow Probe for Diegetic 2D Hands
# ==============================================================================
# Samples active 3D `Environment` ambient light and all visible `Light3D` nodes
# (`OmniLight3D`, `SpotLight3D`, `DirectionalLight3D`, including Layer-1 level
# shadow raycasts when `shadow_enabled` is true) at the player's hand position,
# mapping linear 3D irradiance to a 2D `CanvasItem.modulate` `Color` that matches
# Forward+ Filmic-lit 3D world sprites (`WorldPotionOrb` & `WorldIngredient`).

module Alchemy
  module WorldLightSampler
    LEVEL_SHADOW_MASK   =       1_u32 # Physics Layer 1: Level worldspawn geometry
    LIGHT_CACHE_TTL_USEC = 250_000_u64

    @@ray_query : Godot::PhysicsRayQueryParameters3D? = nil
    @@ray_result : Godot::PhysicsIntersectRayResult3D? = nil
    @@cached_root_id : UInt64 = 0_u64
    @@cached_lights : ::Array(Godot::Light3D) = [] of Godot::Light3D
    @@cached_world_env : Godot::WorldEnvironment? = nil
    @@cache_last_usec : UInt64 = 0_u64
    @@hook_registered : Bool = false

    def self.invalidate_cache! : Void
      @@cached_root_id = 0_u64
      @@cached_lights.clear
      @@cached_world_env = nil
      @@cache_last_usec = 0_u64
    end

    private def self.ensure_shutdown_hook! : Void
      return if @@hook_registered
      @@hook_registered = true
      Godot::Bridge.register_shutdown_callback do
        @@ray_query = nil
        @@ray_result = nil
        invalidate_cache!
      end
    end

    @[AlwaysInline]
    def self.srgb_to_linear(c : Float32) : Float32
      v = c.clamp(0.0_f32, 4.0_f32)
      v <= 0.04045_f32 ? (v / 12.92_f32) : (((v + 0.055_f32) / 1.055_f32) ** 2.4_f32).to_f32
    end

    @[AlwaysInline]
    def self.linear_to_srgb(c : Float32) : Float32
      v = Math.max(c, 0.0_f32)
      v <= 0.0031308_f32 ? (v * 12.92_f32) : (1.055_f32 * (v ** (1.0_f32 / 2.4_f32)).to_f32 - 0.055_f32)
    end

    def self.color_srgb_to_linear(col : Godot::Color) : Tuple(Float32, Float32, Float32)
      {
        srgb_to_linear(col.r.to_f32),
        srgb_to_linear(col.g.to_f32),
        srgb_to_linear(col.b.to_f32),
      }
    end

    # Godot 4 Forward+ `get_omni_attenuation(distance, inv_range, decay)`:
    #   nd = (d / range)^4; max(1 - nd, 0)^2 * max(d, 0.0001)^(-decay)
    def self.omni_attenuation(distance : Float32, range : Float32, decay : Float32 = 1.0_f32) : Float32
      return 0.0_f32 if range <= 0.001_f32 || distance >= range
      d = Math.max(distance, 0.05_f32)
      nd = d / range
      nd2 = nd * nd
      nd4 = nd2 * nd2
      window = Math.max(1.0_f32 - nd4, 0.0_f32)
      (window * window) * (d ** (-decay.clamp(0.0_f32, 8.0_f32))).to_f32
    end

    def self.spot_cone_attenuation(
      cos_theta : Float32,
      spot_angle_deg : Float32,
      angle_attenuation : Float32 = 1.0_f32,
    ) : Float32
      rad = spot_angle_deg.clamp(0.5_f32, 89.9_f32) * (Math::PI.to_f32 / 180.0_f32)
      cos_limit = Math.cos(rad).to_f32
      return 0.0_f32 if cos_theta <= cos_limit
      denom = Math.max(1.0_f32 - cos_limit, 0.0001_f32)
      scos = Math.max(cos_theta, cos_limit)
      spot_rim = Math.max(0.0001_f32, (1.0_f32 - scos) / denom)
      (1.0_f32 - (spot_rim ** angle_attenuation.clamp(0.05_f32, 16.0_f32)).to_f32).clamp(0.0_f32, 1.0_f32)
    end

    # Maps accumulated linear 3D diffuse irradiance `(er, eg, eb)` into a 2D
    # `CanvasItem.modulate` sRGB `Color` matched to Forward+ Filmic-lit 3D sprites.
    def self.irradiance_to_canvas_modulate(er : Float32, eg : Float32, eb : Float32) : Godot::Color
      r_in = Math.max(er, 0.0_f32)
      g_in = Math.max(eg, 0.0_f32)
      b_in = Math.max(eb, 0.0_f32)

      mr = (r_in * 1.65_f32) / (1.0_f32 + r_in * 0.65_f32)
      mg = (g_in * 1.65_f32) / (1.0_f32 + g_in * 0.65_f32)
      mb = (b_in * 1.65_f32) / (1.0_f32 + b_in * 0.65_f32)

      Godot::Color.new(
        linear_to_srgb(mr).clamp(0.0_f32, 1.15_f32),
        linear_to_srgb(mg).clamp(0.0_f32, 1.15_f32),
        linear_to_srgb(mb).clamp(0.0_f32, 1.15_f32),
        1.0_f32
      )
    end

    # Evaluates the 3D scene lighting at the player/camera hand anchor and returns
    # the target `CanvasItem.modulate` `Color`. Falls back to `Color(1, 1, 1, 1)`
    # when no 3D lights or `WorldEnvironment` exist (e.g. standalone 2D UI tests).
    def self.sample_for_context(
      anchor_node : Godot::Node,
      player : SUCC? = nil,
      force_rescan : Bool = false,
    ) : Godot::Color
      neutral = Godot::Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
      return neutral if anchor_node.pointer.null? || !anchor_node.alive? || !Godot::Bridge.init_done?
      return neutral unless anchor_node.is_inside_tree

      vp = anchor_node.get_viewport
      return neutral if vp.pointer.null? || !vp.alive?

      cam : Godot::Camera3D? = nil
      c_vp = vp.get_camera_3d
      if !c_vp.pointer.null? && c_vp.alive?
        cam = c_vp
      elsif (p = player) && p.alive?
        if (rig = p.camera_rig) && (rc = rig.camera) && !rc.pointer.null? && rc.alive?
          cam = rc
        end
      end

      scene_root = resolve_scene_root(anchor_node)
      return neutral unless scene_root && !scene_root.pointer.null? && scene_root.alive?

      refresh_scene_light_cache!(scene_root, force_rescan)
      env = resolve_environment(cam, scene_root)
      lights = collect_lights(scene_root)
      return neutral if cam.nil? && env.nil? && lights.empty?

      sample_pos, view_back = compute_hand_sample_point(cam, player)
      space_state = resolve_space_state(cam, player, scene_root)

      er, eg, eb = evaluate_ambient_irradiance(env)

      lights.each do |light|
        lr, lg, lb = evaluate_light_contribution(light, sample_pos, view_back, space_state)
        er += lr
        eg += lg
        eb += lb
      end

      irradiance_to_canvas_modulate(
        Math.max(er, 0.0_f32),
        Math.max(eg, 0.0_f32),
        Math.max(eb, 0.0_f32)
      )
    rescue
      Godot::Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
    end

    private def self.resolve_scene_root(node : Godot::Node) : Godot::Node?
      if (tree = node.get_tree) && !tree.pointer.null? && tree.alive?
        cs = tree.get_current_scene
        return cs if !cs.pointer.null? && cs.alive?
      end
      cur : Godot::Node = node
      while (p = cur.get_parent) && !p.pointer.null? && p.alive?
        cur = p
      end
      cur
    end

    private def self.refresh_scene_light_cache!(scene_root : Godot::Node, force_rescan : Bool) : Void
      ensure_shutdown_hook!
      root_id = scene_root.get_instance_id.to_u64
      now_usec = Godot::Time.get_ticks_usec.to_u64

      needs_refresh = force_rescan ||
                      root_id != @@cached_root_id ||
                      (now_usec >= @@cache_last_usec && (now_usec - @@cache_last_usec) >= LIGHT_CACHE_TTL_USEC)

      if !needs_refresh
        @@cached_lights.each do |l|
          if l.pointer.null? || !l.alive? || !l.is_inside_tree
            needs_refresh = true
            break
          end
        end
        if (we = @@cached_world_env) && (we.pointer.null? || !we.alive? || !we.is_inside_tree)
          needs_refresh = true
        end
      end

      return unless needs_refresh

      @@cached_root_id = root_id
      @@cache_last_usec = now_usec
      @@cached_lights.clear
      @@cached_world_env = nil

      if self_light = scene_root.godot_as?(Godot::Light3D)
        @@cached_lights << self_light if self_light.alive?
      end
      found_lights = scene_root.find_children("*", "Light3D", true, false)
      i = 0_i64
      n_lights = found_lights.size
      while i < n_lights
        item = found_lights[i]
        if !item.pointer.null? && item.alive?
          if l = item.godot_as?(Godot::Light3D)
            @@cached_lights << l
          end
        end
        i += 1
      end

      if self_we = scene_root.godot_as?(Godot::WorldEnvironment)
        @@cached_world_env = self_we if self_we.alive?
      else
        found_envs = scene_root.find_children("*", "WorldEnvironment", true, false)
        if found_envs.size > 0_i64
          first_we = found_envs[0_i64]
          if !first_we.pointer.null? && first_we.alive?
            @@cached_world_env = first_we.godot_as?(Godot::WorldEnvironment)
          end
        end
      end
    end

    private def self.resolve_environment(cam : Godot::Camera3D?, scene_root : Godot::Node) : Godot::Environment?
      if (c = cam) && !c.pointer.null? && c.alive?
        c_env = c.get_environment
        return c_env if !c_env.pointer.null? && c_env.alive?
        w3d = c.get_world_3d
        if !w3d.pointer.null? && w3d.alive?
          w_env = w3d.get_environment
          return w_env if !w_env.pointer.null? && w_env.alive?
        end
      end
      if (we = @@cached_world_env) && !we.pointer.null? && we.alive?
        e = we.get_environment
        return e if !e.pointer.null? && e.alive?
      end
      nil
    end

    private def self.collect_lights(_scene_root : Godot::Node) : ::Array(Godot::Light3D)
      out = ::Array(Godot::Light3D).new(@@cached_lights.size)
      @@cached_lights.each do |l|
        next if l.pointer.null? || !l.alive?
        out << l if l.is_visible_in_tree
      end
      out
    end

    private def self.compute_hand_sample_point(
      cam : Godot::Camera3D?,
      player : SUCC?,
    ) : Tuple(Godot::Vector3, Godot::Vector3)
      if (c = cam) && !c.pointer.null? && c.alive?
        xf = c.global_transform
        fwd = (xf.basis * Godot::Vector3::FORWARD).normalized
        back = -fwd
        fwd_dist = 0.36_f32
        if (p = player) && p.alive?
          if hit_pt = p.get_interact_hit_point
            wall_d = (hit_pt - xf.origin).length
            fwd_dist = Math.min(fwd_dist, Math.max(wall_d - 0.20_f32, 0.0_f32))
          end
        end
        pt = xf.origin + fwd * fwd_dist + Godot::Vector3.new(0.0_f32, -0.16_f32, 0.0_f32)
        return {pt, back}
      elsif (p = player) && p.alive?
        xf = p.global_transform
        fwd = (xf.basis * Godot::Vector3::FORWARD).normalized
        return {p.global_position + Godot::Vector3.new(0.0_f32, 1.45_f32, 0.0_f32) + fwd * 0.30_f32, -fwd}
      end
      {Godot::Vector3::ZERO, Godot::Vector3::BACK}
    end

    private def self.resolve_space_state(
      cam : Godot::Camera3D?,
      player : SUCC?,
      scene_root : Godot::Node,
    ) : Godot::PhysicsDirectSpaceState3D?
      n3d : Godot::Node3D? = cam || player || scene_root.godot_as?(Godot::Node3D)
      if n3d.nil?
        found_3d = scene_root.find_children("*", "Node3D", true, false)
        if found_3d.size > 0_i64
          cand = found_3d[0_i64]
          if !cand.pointer.null? && cand.alive?
            n3d = cand.godot_as?(Godot::Node3D)
          end
        end
      end
      if (ref_3d = n3d) && !ref_3d.pointer.null? && ref_3d.alive?
        w3d = ref_3d.get_world_3d
        if !w3d.pointer.null? && w3d.alive?
          ss = w3d.direct_space_state
          return ss if !ss.pointer.null?
        end
      end
      nil
    end

    private def self.shadow_occluded?(
      space_state : Godot::PhysicsDirectSpaceState3D?,
      from_pt : Godot::Vector3,
      to_pt : Godot::Vector3,
    ) : Bool
      ss = space_state
      return false unless ss && !ss.pointer.null?
      ensure_shutdown_hook!
      q = @@ray_query || Godot.create(Godot::PhysicsRayQueryParameters3D)
      r = @@ray_result || Godot::PhysicsIntersectRayResult3D.create
      @@ray_query = q
      @@ray_result = r
      q.from = from_pt
      q.to = to_pt
      q.collision_mask = LEVEL_SHADOW_MASK
      ss.intersect_ray_into(q, r)
    rescue
      false
    end

    private def self.evaluate_ambient_irradiance(env : Godot::Environment?) : Tuple(Float32, Float32, Float32)
      return {0.0_f32, 0.0_f32, 0.0_f32} unless (e = env) && !e.pointer.null? && e.alive?

      amb_src = e.get_ambient_source
      return {0.0_f32, 0.0_f32, 0.0_f32} if amb_src == Godot::Environment::AmbientSource::AmbientSourceDisabled

      bg_mode = e.get_background
      bg_mult = e.get_bg_energy_multiplier.to_f32.clamp(0.0_f32, 16.0_f32)
      amb_col = e.get_ambient_light_color
      amb_energy = e.get_ambient_light_energy.to_f32.clamp(0.0_f32, 16.0_f32)
      sky_contrib = e.get_ambient_light_sky_contribution.to_f32.clamp(0.0_f32, 1.0_f32)

      ar, ag, ab = color_srgb_to_linear(amb_col)

      # Estimate sky irradiance when BG_SKY or AMBIENT_SOURCE_SKY is active
      sr = 0.085_f32
      sg = 0.095_f32
      sb = 0.145_f32
      has_sky = false
      sky_obj = e.get_sky
      if !sky_obj.pointer.null? && sky_obj.alive?
        has_sky = true
        smat = sky_obj.get_material
        if !smat.pointer.null? && smat.alive?
          if psky = smat.godot_as?(Godot::ProceduralSkyMaterial)
            tr, tg, tb = color_srgb_to_linear(psky.get_sky_top_color)
            hr, hg, hb = color_srgb_to_linear(psky.get_sky_horizon_color)
            gr, gg, gb = color_srgb_to_linear(psky.get_ground_bottom_color)
            ghr, ghg, ghb = color_srgb_to_linear(psky.get_ground_horizon_color)
            # Spherical irradiance integral across upper & lower sky hemispheres (calibrated to Godot RD sky cubemap)
            sr = (tr * 0.20_f32 + hr * 0.18_f32 + ghr * 0.14_f32 + gr * 0.16_f32) * 0.68_f32
            sg = (tg * 0.20_f32 + hg * 0.18_f32 + ghg * 0.14_f32 + gg * 0.16_f32) * 0.68_f32
            sb = (tb * 0.20_f32 + hb * 0.18_f32 + ghb * 0.14_f32 + gb * 0.16_f32) * 0.68_f32
          end
        end
      end

      case amb_src
      when Godot::Environment::AmbientSource::AmbientSourceColor
        {ar * amb_energy, ag * amb_energy, ab * amb_energy}
      when Godot::Environment::AmbientSource::AmbientSourceSky
        k_sky = has_sky ? sky_contrib : 0.0_f32
        k_col = 1.0_f32 - k_sky
        {
          (ar * k_col + sr * bg_mult * k_sky) * amb_energy,
          (ag * k_col + sg * bg_mult * k_sky) * amb_energy,
          (ab * k_col + sb * bg_mult * k_sky) * amb_energy,
        }
      else # AmbientSourceBg
        if bg_mode == Godot::Environment::BGMode::BgSky && has_sky
          {sr * bg_mult, sg * bg_mult, sb * bg_mult}
        elsif bg_mode == Godot::Environment::BGMode::BgColor
          bg_c = e.get_bg_color
          br, bg_g, bb = color_srgb_to_linear(bg_c)
          {br * bg_mult, bg_g * bg_mult, bb * bg_mult}
        else
          {0.0_f32, 0.0_f32, 0.0_f32}
        end
      end
    end

    private def self.evaluate_light_contribution(
      light : Godot::Light3D,
      sample_pos : Godot::Vector3,
      view_back : Godot::Vector3,
      space_state : Godot::PhysicsDirectSpaceState3D?,
    ) : Tuple(Float32, Float32, Float32)
      return {0.0_f32, 0.0_f32, 0.0_f32} if light.pointer.null? || !light.alive? || !light.is_visible_in_tree

      cull_mask = light.get_cull_mask.to_u32
      return {0.0_f32, 0.0_f32, 0.0_f32} if (cull_mask & 1_u32) == 0_u32

      energy = light.get_param(Godot::Light3D::Param::ParamEnergy).to_f32
      return {0.0_f32, 0.0_f32, 0.0_f32} if energy <= 0.0001_f32

      sign = light.is_negative ? -1.0_f32 : 1.0_f32
      lcol = light.get_color
      lr, lg, lb = color_srgb_to_linear(lcol)
      has_shadow = light.has_shadow

      if dir_light = light.godot_as?(Godot::DirectionalLight3D)
        # Godot DirectionalLight3D shines along local -Z -> vector toward light source is +Z
        l_dir = (dir_light.global_transform.basis * Godot::Vector3::BACK).normalized
        if has_shadow && shadow_occluded?(space_state, sample_pos, sample_pos + l_dir * 120.0_f32)
          return {0.0_f32, 0.0_f32, 0.0_f32}
        end
        front_dot = Math.max(view_back.dot(l_dir), 0.0_f32)
        up_dot = Math.max(l_dir.y, 0.0_f32)
        wrap = 0.76_f32 + 0.24_f32 * Math.max(front_dot, up_dot * 0.92_f32)
        k = energy * wrap * sign
        return {lr * k, lg * k, lb * k}
      elsif omni = light.godot_as?(Godot::OmniLight3D)
        lpos = omni.global_position
        delta = lpos - sample_pos
        dist = delta.length
        range = omni.omni_range.to_f32
        return {0.0_f32, 0.0_f32, 0.0_f32} if dist >= range || range <= 0.001_f32

        decay = omni.omni_attenuation.to_f32
        att = omni_attenuation(dist, range, decay)
        return {0.0_f32, 0.0_f32, 0.0_f32} if att <= 0.0001_f32

        l_dir = dist > 0.001_f32 ? (delta / dist) : Godot::Vector3::UP
        if has_shadow && dist > 0.08_f32 && shadow_occluded?(space_state, sample_pos, lpos - l_dir * 0.05_f32)
          return {0.0_f32, 0.0_f32, 0.0_f32}
        end

        front_dot = Math.max(view_back.dot(l_dir), 0.0_f32)
        up_dot = Math.max(l_dir.y, 0.0_f32)
        wrap = 0.76_f32 + 0.24_f32 * Math.max(front_dot, up_dot * 0.92_f32)
        k = energy * att * wrap * sign
        return {lr * k, lg * k, lb * k}
      elsif spot = light.godot_as?(Godot::SpotLight3D)
        lpos = spot.global_position
        delta = lpos - sample_pos
        dist = delta.length
        range = spot.spot_range.to_f32
        return {0.0_f32, 0.0_f32, 0.0_f32} if dist >= range || range <= 0.001_f32

        l_dir = dist > 0.001_f32 ? (delta / dist) : Godot::Vector3::UP
        spot_fwd = (spot.global_transform.basis * Godot::Vector3::FORWARD).normalized
        cos_theta = (-l_dir).dot(spot_fwd)
        spot_ang = spot.spot_angle.to_f32
        ang_att_exp = spot.spot_angle_attenuation.to_f32
        cone = spot_cone_attenuation(cos_theta, spot_ang, ang_att_exp)
        return {0.0_f32, 0.0_f32, 0.0_f32} if cone <= 0.0001_f32

        decay = spot.spot_attenuation.to_f32
        att = omni_attenuation(dist, range, decay) * cone
        return {0.0_f32, 0.0_f32, 0.0_f32} if att <= 0.0001_f32

        if has_shadow && dist > 0.08_f32 && shadow_occluded?(space_state, sample_pos, lpos - l_dir * 0.05_f32)
          return {0.0_f32, 0.0_f32, 0.0_f32}
        end

        front_dot = Math.max(view_back.dot(l_dir), 0.0_f32)
        up_dot = Math.max(l_dir.y, 0.0_f32)
        wrap = 0.76_f32 + 0.24_f32 * Math.max(front_dot, up_dot * 0.92_f32)
        k = energy * att * wrap * sign
        return {lr * k, lg * k, lb * k}
      end

      {0.0_f32, 0.0_f32, 0.0_f32}
    end
  end
end
