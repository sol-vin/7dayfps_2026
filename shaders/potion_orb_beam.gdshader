shader_type spatial;

render_mode blend_add, depth_draw_never, unshaded;

uniform vec4 beam_color : source_color = vec4(0.64, 0.95, 0.90, 1.0);
uniform vec4 core_color : source_color = vec4(0.88, 0.99, 0.97, 1.0);
uniform float beam_opacity : hint_range(0.0, 1.0) = 0.11;
uniform float edge_power : hint_range(0.5, 6.0) = 2.15;
uniform float beam_height : hint_range(0.2, 64.0) = 8.5;
uniform float home_height_norm : hint_range(0.0, 1.0) = 0.08;
uniform float flow_speed : hint_range(0.0, 4.0) = 0.55;
uniform float shimmer_amount : hint_range(0.0, 1.0) = 0.22;
uniform float capture_pulse : hint_range(0.0, 1.5) = 0.0;
uniform bool is_inner_core = false;

varying float v_height_norm;
varying vec2 v_local_xz;

void vertex() {
	float h_safe = max(beam_height, 0.10);
	v_height_norm = clamp(((VERTEX.y / h_safe) + 0.5), 0.0, 1.0);
	v_local_xz = vec2(VERTEX.x, VERTEX.z);
}

void fragment() {
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_fade = pow(clamp(ndotv, 0.0, 1.0), edge_power);
	float ang = atan(v_local_xz.y, v_local_xz.x);
	float ray_a = ((sin(((ang * 5.0) + (sin(((v_height_norm * 4.0) + (TIME * (flow_speed * 0.6)))) * 0.45))) * 0.5) + 0.5);
	float ray_b = ((sin((((ang * 9.0) - (TIME * 0.25)) + (v_height_norm * 2.5))) * 0.5) + 0.5);
	float down_wave_1 = ((sin(((v_height_norm * 14.0) + (TIME * (flow_speed * 3.1)))) * 0.5) + 0.5);
	float down_wave_2 = ((sin((((v_height_norm * 27.0) + (TIME * (flow_speed * 5.4))) + (ang * 2.0))) * 0.5) + 0.5);
	float shimmer = mix(1.0, ((0.74 + ((0.32 * ((ray_a * 0.55) + (ray_b * 0.45))) * (0.65 + (0.35 * down_wave_1)))) + (0.12 * down_wave_2)), shimmer_amount);
	float top_fade = smoothstep(1.0, 0.90, v_height_norm);
	float bottom_fade = smoothstep(0.0, 0.055, v_height_norm);
	float vertical_grade = mix(0.76, 1.16, v_height_norm);
	float home_halo = (exp((-abs((v_height_norm - home_height_norm)) * 11.0)) * (0.28 + (capture_pulse * 0.55)));
	float cam_dist = length(VERTEX);
	float cam_fade = smoothstep(0.16, 0.62, cam_dist);
	vec3 base_col = ((is_inner_core) ? (mix(beam_color.rgb, core_color.rgb, 0.65)) : (beam_color.rgb));
	float pulse_boost = (1.0 + (capture_pulse * 0.65));
	float alpha_out = clamp(((((((beam_opacity * edge_fade) * top_fade) * bottom_fade) * ((vertical_grade * shimmer) + home_halo)) * cam_fade) * pulse_boost), 0.0, 1.0);
	ALBEDO = base_col;
	ALPHA = alpha_out;
}

