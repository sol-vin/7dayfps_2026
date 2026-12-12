shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform vec4 base_color : source_color = vec4(0.13, 0.44, 0.15, 1.0);
uniform vec4 tip_color : source_color = vec4(0.58, 0.90, 0.24, 1.0);
uniform float wind_speed = 2.35;
uniform float wind_strength = 0.075;
uniform float growth : hint_range(0.0, 1.2) = 1.0;

varying float blade_t;

void vertex() {
	// UV.y = 1.0 at root (y = 0), 0.0 at blade tip; COLOR.r = per-blade random phase
	float h_frac = clamp(1.0 - UV.y, 0.0, 1.0);
	blade_t = h_frac;
	float phase = COLOR.r * 6.2831853 + VERTEX.x * 2.7 + VERTEX.z * 2.3;
	float bend = h_frac * h_frac;
	float sway_x = sin(TIME * wind_speed + phase) * wind_strength * bend;
	float sway_z = cos(TIME * (wind_speed * 0.83) + phase * 1.17) * (wind_strength * 0.65) * bend;

	VERTEX.y *= growth;
	VERTEX.x += sway_x * growth;
	VERTEX.z += sway_z * growth;
}

void fragment() {
	vec3 col = mix(base_color.rgb, tip_color.rgb, smoothstep(0.05, 0.95, blade_t));
	ALBEDO = col;
	ROUGHNESS = 0.72;
	SPECULAR = 0.18;
	EMISSION = col * 0.16;
}
