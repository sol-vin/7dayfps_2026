shader_type spatial;

render_mode blend_mix, depth_draw_never, depth_test_disabled, cull_front, specular_schlick_ggx;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
group_uniforms Liquid_Appearance;
uniform vec4 liquid_color : source_color = vec4(0.2196, 0.8784, 0.6196, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.6196, 0.9686, 0.8314, 1.0);
uniform float liquid_opacity : hint_range(0.05, 1.0) = 0.92;
uniform float viscosity : hint_range(0.0, 1.0) = 0.36;
uniform float rim_thickness : hint_range(0.01, 0.30) = 0.085;
uniform float roughness_val : hint_range(0.02, 1.0) = 0.14;
uniform float specular_val : hint_range(0.0, 1.5) = 0.72;
uniform float absorption_strength : hint_range(0.1, 4.0) = 1.45;
group_uniforms Splash_Shape_Droplets;
uniform float splash_seed = 1.0;
uniform float splash_expand : hint_range(0.05, 1.25) = 1.0;
uniform float core_radius : hint_range(0.08, 0.75) = 0.36;
uniform float lobe_count : hint_range(3.0, 16.0) = 7.0;
uniform float lobe_amplitude : hint_range(0.0, 0.30) = 0.11;
uniform float finger_amplitude : hint_range(0.0, 0.35) = 0.13;
uniform float noise_distortion : hint_range(0.0, 0.35) = 0.10;
uniform float droplet_amount : hint_range(0.0, 1.0) = 0.72;
uniform float droplet_grid_scale : hint_range(3.0, 14.0) = 6.5;
uniform vec2 impact_stretch = vec2(1.0, 1.0);
group_uniforms Wall_Drips_Projection;
uniform float wall_steepness : hint_range(0.0, 1.0) = 0.0;
uniform float drip_length : hint_range(0.0, 0.85) = 0.32;
uniform float drip_progress : hint_range(0.0, 1.0) = 1.0;
uniform float drip_density : hint_range(2.0, 18.0) = 6.5;
uniform float normal_fade_min : hint_range(0.0, 0.8) = 0.28;
uniform float normal_fade_max : hint_range(0.05, 0.95) = 0.58;
uniform float fade_alpha : hint_range(0.0, 1.0) = 1.0;
group_uniforms;

varying vec3 v_inv_axis_x;
varying vec3 v_inv_axis_y;
varying vec3 v_inv_axis_z;
varying vec3 v_decal_origin;
varying vec3 v_decal_normal;
varying vec3 v_decal_right;
varying vec3 v_decal_down;

vec3 reconstruct_view_pos(vec2 uv, float raw_depth, mat4 inv_proj) {
	vec3 ndc = vec3(((uv * 2.0) - 1.0), raw_depth);
	vec4 view_h = (inv_proj * vec4(ndc, 1.0));
	return (view_h.xyz / max(abs(view_h.w), 0.000001));
}

float hash11(float p) {
	vec3 p3 = fract((vec3(p, p, p) * 0.1031));
	p3 += dot(p3, (p3.yzx + 33.33));
	return fract(((p3.x + p3.y) * p3.z));
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = ((f * f) * (3.0 - (2.0 * f)));
	float a = hash11((i.x + (i.y * 57.0)));
	float b = hash11(((i.x + 1.0) + (i.y * 57.0)));
	float c = hash11((i.x + ((i.y + 1.0) * 57.0)));
	float d = hash11(((i.x + 1.0) + ((i.y + 1.0) * 57.0)));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract((vec3(p.x, p.y, p.x) * vec3(0.1031, 0.1030, 0.0973)));
	p3 += dot(p3, (p3.yzx + 33.33));
	return fract(((p3.xx + p3.yz) * p3.zy));
}

float smin(float a, float b, float k) {
	float h = clamp((0.5 + ((0.5 * (b - a)) / k)), 0.0, 1.0);
	return (mix(b, a, h) - ((k * h) * (1.0 - h)));
}

vec3 liquid2d_mix_oklab(vec3 col_a, vec3 col_b, float mix_t) {
	float tc = clamp(mix_t, 0.0, 1.0);
	vec3 a = max(col_a, vec3(0.0, 0.0, 0.0));
	vec3 b = max(col_b, vec3(0.0, 0.0, 0.0));
	float la = pow(max((((0.41222147 * a.r) + (0.53633254 * a.g)) + (0.05144599 * a.b)), 0.0), 0.33333334);
	float ma = pow(max((((0.21190350 * a.r) + (0.68069955 * a.g)) + (0.10739696 * a.b)), 0.0), 0.33333334);
	float sa = pow(max((((0.08830246 * a.r) + (0.28171884 * a.g)) + (0.62997870 * a.b)), 0.0), 0.33333334);
	vec3 lab_a = vec3((((0.21045426 * la) + (0.79361779 * ma)) - (0.00407205 * sa)), (((1.97799850 * la) - (2.42859221 * ma)) + (0.45059371 * sa)), (((0.02590404 * la) + (0.78277177 * ma)) - (0.80867577 * sa)));
	float lb = pow(max((((0.41222147 * b.r) + (0.53633254 * b.g)) + (0.05144599 * b.b)), 0.0), 0.33333334);
	float mb = pow(max((((0.21190350 * b.r) + (0.68069955 * b.g)) + (0.10739696 * b.b)), 0.0), 0.33333334);
	float sb = pow(max((((0.08830246 * b.r) + (0.28171884 * b.g)) + (0.62997870 * b.b)), 0.0), 0.33333334);
	vec3 lab_b = vec3((((0.21045426 * lb) + (0.79361779 * mb)) - (0.00407205 * sb)), (((1.97799850 * lb) - (2.42859221 * mb)) + (0.45059371 * sb)), (((0.02590404 * lb) + (0.78277177 * mb)) - (0.80867577 * sb)));
	vec3 lab = mix(lab_a, lab_b, tc);
	float l_ = ((lab.x + (0.39633778 * lab.y)) + (0.21580376 * lab.z));
	float m_ = ((lab.x - (0.10556135 * lab.y)) - (0.06385417 * lab.z));
	float s_ = ((lab.x - (0.08948418 * lab.y)) - (1.29148555 * lab.z));
	float lc = ((l_ * l_) * l_);
	float mc = ((m_ * m_) * m_);
	float sc = ((s_ * s_) * s_);
	vec3 out_rgb = vec3((((4.07674166 * lc) - (3.30771159 * mc)) + (0.23096993 * sc)), (((-1.26843800 * lc) + (2.60975740 * mc)) - (0.34131940 * sc)), (((-0.00419609 * lc) - (0.70341861 * mc)) + (1.70761470 * sc)));
	return max(out_rgb, vec3(0.0, 0.0, 0.0));
}

void vertex() {
	vec3 col_x = MODEL_MATRIX[0].xyz;
	vec3 col_y = MODEL_MATRIX[1].xyz;
	vec3 col_z = MODEL_MATRIX[2].xyz;
	v_inv_axis_x = (col_x / max(dot(col_x, col_x), 0.000001));
	v_inv_axis_y = (col_y / max(dot(col_y, col_y), 0.000001));
	v_inv_axis_z = (col_z / max(dot(col_z, col_z), 0.000001));
	v_decal_origin = MODEL_MATRIX[3].xyz;
	v_decal_normal = normalize(col_y);
	v_decal_right = normalize(col_x);
	v_decal_down = normalize(col_z);
}

void fragment() {
	float raw_d = texture(depth_tex, SCREEN_UV).r;
	vec3 view_p = reconstruct_view_pos(SCREEN_UV, raw_d, INV_PROJECTION_MATRIX);
	vec3 world_p = (INV_VIEW_MATRIX * vec4(view_p, 1.0)).xyz;
	vec3 dx_w = dFdx(world_p);
	vec3 dy_w = dFdy(world_p);
	if ((raw_d <= 0.00001)) {
		discard;
	}
	vec3 rel_w = (world_p - v_decal_origin);
	vec3 local_p = vec3(dot(rel_w, v_inv_axis_x), dot(rel_w, v_inv_axis_y), dot(rel_w, v_inv_axis_z));
	if ((((abs(local_p.x) > 0.5) || (abs(local_p.y) > 0.5)) || (abs(local_p.z) > 0.5))) {
		discard;
	}
	vec3 cross_n = cross(dy_w, dx_w);
	float cross_len = length(cross_n);
	vec3 surf_nw = (((cross_len > 0.0000001)) ? ((cross_n / cross_len)) : (v_decal_normal));
	float n_align = abs(dot(surf_nw, normalize(v_decal_normal)));
	float angle_fade = smoothstep(normal_fade_min, max(normal_fade_max, (normal_fade_min + 0.02)), n_align);
	float box_y_fade = (1.0 - smoothstep(0.32, 0.50, abs(local_p.y)));
	if ((((angle_fade * box_y_fade) * fade_alpha) <= 0.004)) {
		discard;
	}
	float exp_scale = max(splash_expand, 0.05);
	vec2 uv_p = ((vec2(local_p.x, local_p.z) * 2.0) / exp_scale);
	vec2 p_stretched = vec2((uv_p.x / max(impact_stretch.x, 0.25)), (uv_p.y / max(impact_stretch.y, 0.25)));
	vec2 seed_off = vec2(((fract((splash_seed * 0.3183099)) * 37.0) + 3.1), ((fract((splash_seed * 0.7548777)) * 53.0) + 7.7));
	float n_low = (value_noise(((p_stretched * 3.4) + seed_off)) - 0.5);
	float n_mid = (value_noise(((p_stretched * 7.2) - (seed_off * 1.3))) - 0.5);
	vec2 p_warped = (p_stretched + (vec2(n_low, n_mid) * noise_distortion));
	float r = length(p_warped);
	float ang = atan(p_warped.y, p_warped.x);
	float k1 = floor((max(lobe_count, 3.0) + 0.5));
	float k2 = ((k1 * 2.0) + 3.0);
	float k3 = ((k1 * 3.0) - 2.0);
	float ph1 = (splash_seed * 2.39996);
	float ph2 = (splash_seed * 4.18879);
	float ph3 = (splash_seed * 1.57080);
	float lobes = (((0.55 * sin(((ang * k1) + ph1))) + (0.32 * sin(((ang * k2) - ph2)))) + (0.22 * cos(((ang * k3) + ph3))));
	float fingers = (pow(max(sin(((ang * (k1 + 2.0)) + (ph2 * 0.7))), 0.0), 3.0) * finger_amplitude);
	float target_r = max(((core_radius + (lobe_amplitude * lobes)) + fingers), 0.05);
	float d_core = (r - target_r);
	float grid_sc = max(droplet_grid_scale, 2.0);
	vec2 cell_uv = ((p_stretched * grid_sc) + seed_off);
	vec2 cell_id = floor(cell_uv);
	vec2 cell_f = (fract(cell_uv) - vec2(0.5, 0.5));
	vec2 rnd = hash22((cell_id + (seed_off * 0.5)));
	vec2 drop_c = ((rnd - vec2(0.5, 0.5)) * 0.36);
	vec2 cell_world = ((((cell_id + vec2(0.5, 0.5)) + drop_c) - seed_off) / grid_sc);
	float cell_r = length(cell_world);
	float ring_w = (smoothstep((core_radius * 0.65), (core_radius * 1.08), cell_r) * (1.0 - smoothstep(0.62, 0.94, cell_r)));
	float spawn_prob = clamp(((droplet_amount * ring_w) * 1.40), 0.0, 0.96);
	float cell_hash = hash11((((cell_id.x * 19.31) + (cell_id.y * 47.73)) + (splash_seed * 13.17)));
	float has_drop = step((1.0 - spawn_prob), cell_hash);
	vec2 rad_dir = (cell_world / max(cell_r, 0.001));
	vec2 perp_dir = vec2(-rad_dir.y, rad_dir.x);
	vec2 rel_cell = (cell_f - drop_c);
	vec2 drop_local = vec2((dot(rel_cell, rad_dir) * 0.84), (dot(rel_cell, perp_dir) * 1.14));
	float drop_rad = ((0.08 + ((0.13 * rnd.x) * clamp((1.1 - (cell_r * 0.55)), 0.35, 1.0))) * has_drop);
	float d_drops = (((has_drop > 0.5)) ? (min(((length(drop_local) - drop_rad) / grid_sc), 0.14)) : (0.14));
	float d_drips = 4.0;
	float eff_drip_reach = ((wall_steepness * drip_length) * drip_progress);
	float d_dens;
	float x_col;
	float col_i;
	float col_f;
	float h_c1;
	float h_c2;
	float cx_off;
	float visc_mult;
	float span_mask;
	float active_drip;
	float col_len;
	float y_start;
	float y_end;
	float along_t;
	float neck_taper;
	float wiggle;
	float dx_drip;
	float dy_drip;
	float tip_bulb;
	float stream_w;
	if (((eff_drip_reach > 0.005) && (uv_p.y > -0.05))) {
		d_dens = max(drip_density, 2.0);
		x_col = ((uv_p.x * d_dens) + seed_off.x);
		col_i = floor(x_col);
		col_f = (fract(x_col) - 0.5);
		h_c1 = hash11(((col_i * 31.7) + (splash_seed * 7.9)));
		h_c2 = hash11(((col_i * 73.1) + (splash_seed * 3.3)));
		cx_off = ((h_c2 - 0.5) * 0.28);
		visc_mult = clamp((1.22 - (viscosity * 0.72)), 0.32, 1.25);
		span_mask = smoothstep((core_radius * 0.92), (core_radius * 0.14), abs(uv_p.x));
		active_drip = (step(0.30, h_c1) * span_mask);
		col_len = (((eff_drip_reach * visc_mult) * (0.38 + (0.82 * h_c1))) * active_drip);
		if ((col_len > 0.012)) {
			y_start = 0.0;
			y_end = min(((core_radius * 0.55) + (col_len * 1.75)), 0.92);
			along_t = clamp((uv_p.y / max(y_end, 0.05)), 0.0, 1.0);
			neck_taper = mix(1.18, 0.78, along_t);
			wiggle = ((sin(((uv_p.y * 13.0) + (h_c1 * 6.28318))) * 0.007) * wall_steepness);
			dx_drip = (((col_f - cx_off) / d_dens) + wiggle);
			dy_drip = (uv_p.y - clamp(uv_p.y, y_start, y_end));
			tip_bulb = (exp(-pow(((uv_p.y - y_end) * 16.0), 2.0)) * 0.020);
			stream_w = (((0.022 + (0.015 * viscosity)) * neck_taper) + tip_bulb);
			d_drips = (sqrt(((dx_drip * dx_drip) + (dy_drip * dy_drip))) - stream_w);
		}
	}
	float d_body = smin(d_core, d_drips, 0.058);
	float d_liquid = (smin(d_body, d_drops, 0.022) + ((1.0 - clamp(fade_alpha, 0.0, 1.0)) * 0.018));
	float aa = clamp((length(vec2(fwidth(uv_p.x), fwidth(uv_p.y))) * 0.65), 0.003, 0.024);
	float thickness = clamp((-d_liquid / max(rim_thickness, 0.01)), 0.0, 1.0);
	float grad_x = clamp((dFdx(thickness) * 6.0), -0.45, 0.45);
	float grad_y = clamp((dFdy(thickness) * 6.0), -0.45, 0.45);
	float shape_cov = (1.0 - smoothstep(-aa, aa, d_liquid));
	float total_cov = (((shape_cov * angle_fade) * box_y_fade) * fade_alpha);
	if ((total_cov <= 0.004)) {
		discard;
	}
	float beer = (1.0 - exp((-absorption_strength * (0.25 + (thickness * 1.85)))));
	vec3 liq_rgb = liquid2d_mix_oklab(shallow_color.rgb, liquid_color.rgb, clamp(beer, 0.0, 1.0));
	vec3 base_wn = (((dot(surf_nw, v_decal_normal) >= 0.0)) ? (surf_nw) : (-surf_nw));
	vec3 base_vn = normalize((VIEW_MATRIX * vec4(base_wn, 0.0)).xyz);
	NORMAL = normalize((base_vn + vec3(-grad_x, grad_y, 0.0)));
	float edge_sheen = (pow((1.0 - thickness), 2.4) * 0.14);
	ALBEDO = min((liq_rgb + (shallow_color.rgb * edge_sheen)), vec3(1.0, 1.0, 1.0));
	ALPHA = clamp((total_cov * mix((liquid_opacity * 0.74), liquid_opacity, thickness)), 0.0, 1.0);
	ROUGHNESS = clamp(mix(0.07, (roughness_val + 0.16), viscosity), 0.04, 0.95);
	METALLIC = 0.0;
	SPECULAR = (specular_val * clamp(fade_alpha, 0.0, 1.0));
}

