shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec4 primary_color : source_color = vec4(0.35, 0.92, 0.55, 1.0);
uniform vec4 secondary_color : source_color = vec4(0.16, 0.62, 0.34, 1.0);
uniform float cloud_opacity : hint_range(0.0, 2.0) = 0.85;
uniform float time_offset = 0.0;
uniform float dual_color_mix : hint_range(0.0, 1.0) = 0.0;

uniform bool has_healing_crosses = false;
uniform bool has_dissolving_eyes = false;
uniform bool has_stink_lines = false;
uniform bool has_hot_lines = false;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float sum = 0.0;
	float amp = 0.52;
	for (int i = 0; i < 4; i++) {
		sum += vnoise(p) * amp;
		p = p * 2.07 + vec2(1.7, -1.3);
		amp *= 0.5;
	}
	return sum;
}

float sd_cross(vec2 p, float arm_len, float arm_half_thick) {
	vec2 q = abs(p);
	float horiz = max(q.x - arm_len, q.y - arm_half_thick);
	float vert = max(q.x - arm_half_thick, q.y - arm_len);
	return min(horiz, vert);
}

void vertex() {
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(normalize(INV_VIEW_MATRIX[0].xyz) * sx, 0.0),
		vec4(normalize(INV_VIEW_MATRIX[1].xyz) * sy, 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz) * sz, 0.0),
		vec4(MODEL_MATRIX[3].xyz, 1.0)
	);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	// Centered coordinates: x in [-1, 1], y in [-1 (bottom), +1 (top)]
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float t = TIME + time_offset;

	// Billowing FBM vapor body
	float rad = length(p * vec2(1.0, 1.08));
	float n1 = fbm(p * 2.35 - vec2(sin(t * 0.45) * 0.35, t * 0.72));
	float n2 = fbm(p * 4.10 + vec2(cos(t * 0.38) * 0.4, -t * 1.05));
	float billow = smoothstep(0.96, 0.20, rad - (n1 - 0.45) * 0.48);
	float mist_alpha = billow * clamp(0.45 + 0.85 * n2, 0.0, 1.0);

	float swirl_mix = clamp(n1 * 0.7 + n2 * 0.3, 0.0, 1.0);
	if (dual_color_mix > 0.01) {
		float sharp_swirl = smoothstep(0.32, 0.68, fbm(p * 2.8 + vec2(t * 0.35, -t * 0.85)));
		swirl_mix = mix(swirl_mix, sharp_swirl, dual_color_mix);
	}
	vec3 col = mix(secondary_color.rgb, primary_color.rgb, swirl_mix);
	float alpha = mist_alpha * 0.62;

	// 1. Little green healing crosses floating upward (Salves)
	if (has_healing_crosses) {
		for (int i = 0; i < 6; i++) {
			float fi = float(i);
			float cycle = fract(t * (0.28 + 0.03 * mod(fi, 3.0)) + fi * 0.173);
			float cx = sin(fi * 2.399 + floor(t * 0.28 + fi * 0.173)) * 0.56 + sin(t * 1.8 + fi * 1.4) * 0.06;
			float cy = mix(-0.62, 0.72, cycle);
			float fade = sin(cycle * 3.14159265);
			float c_scale = mix(0.085, 0.115, fract(fi * 0.37));
			float d = sd_cross(p - vec2(cx, cy), c_scale, c_scale * 0.34);
			float cross_fill = (1.0 - smoothstep(-0.008, 0.012, d)) * fade;
			float cross_glow = (1.0 - smoothstep(0.0, 0.055, d)) * fade * 0.45;
			vec3 cross_col = mix(vec3(0.22, 1.0, 0.48), vec3(0.82, 1.0, 0.88), cross_fill);
			col = mix(col, cross_col, clamp(cross_fill + cross_glow, 0.0, 1.0));
			alpha = max(alpha, (cross_fill * 0.95 + cross_glow) * smoothstep(1.05, 0.65, rad));
		}
	}

	// 2. Dissolving arcane eyes drifting upward & eroding into mist (Essence of Gaze)
	if (has_dissolving_eyes) {
		for (int i = 0; i < 4; i++) {
			float fi = float(i);
			float cycle = fract(t * 0.24 + fi * 0.25);
			float ex = sin(fi * 2.15 + 0.6) * 0.44 + cos(t * 1.1 + fi) * 0.05;
			float ey = mix(-0.45, 0.68, cycle);
			vec2 ep = (p - vec2(ex, ey)) / (0.26 + 0.06 * cycle);
			// Dissolve warp grows with cycle so the eye unravels into vapor as it rises
			float erode = fbm(ep * 3.2 + vec2(fi * 3.1, -t * 1.3));
			ep += (erode - 0.5) * (0.18 + 0.75 * cycle);

			float blink = smoothstep(0.02, 0.16, cycle) * (1.0 - smoothstep(0.68, 0.98, cycle));
			float lid_h = 0.52 * blink;
			float eye_upper = lid_h * (1.0 - ep.x * ep.x);
			float in_sclera = step(abs(ep.x), 1.0) * (1.0 - smoothstep(eye_upper - 0.08, eye_upper + 0.04, abs(ep.y)));
			float dissolve_mask = smoothstep(cycle * 0.92, cycle * 0.92 + 0.22, erode + 0.25);

			float iris_r = length(ep * vec2(1.0, 1.15));
			float iris = 1.0 - smoothstep(0.36, 0.44, iris_r);
			float pupil = 1.0 - smoothstep(0.13, 0.19, length(ep * vec2(1.55, 0.95)));
			float outline = (1.0 - smoothstep(0.0, 0.09, abs(abs(ep.y) - eye_upper))) * step(abs(ep.x), 1.02);

			float eye_vis = clamp((in_sclera * 0.85 + outline * 0.9) * dissolve_mask * blink, 0.0, 1.0);
			vec3 eye_col = mix(vec3(0.75, 0.97, 1.0), primary_color.rgb * 1.35, iris);
			eye_col = mix(eye_col, vec3(0.08, 0.04, 0.18), pupil);
			col = mix(col, eye_col, eye_vis);
			alpha = max(alpha, eye_vis * 0.94 * smoothstep(1.08, 0.70, rad));
		}
	}

	// 3. Rising wavy cartoon stink lines (Potion of Hot Ass, Troll Sweat, Thermonuclear Colon, etc.)
	if (has_stink_lines) {
		for (int i = 0; i < 3; i++) {
			float fi = float(i) - 1.0;
			float base_x = fi * 0.36;
			float wave = sin(p.y * 10.5 - t * 4.2 + fi * 2.1) * 0.075;
			float dx = abs(p.x - (base_x + wave));
			float y_env = smoothstep(-0.35, -0.05, p.y) * (1.0 - smoothstep(0.45, 0.95, p.y));
			float dash = 0.65 + 0.35 * sin(p.y * 7.0 - t * 3.4 + fi * 1.7);
			float ribbon = (1.0 - smoothstep(0.012, 0.042, dx)) * y_env * dash;
			vec3 stink_col = dual_color_mix > 0.25
				? mix(vec3(0.55, 0.98, 0.20), vec3(1.0, 0.38, 0.14), 0.5 + 0.5 * sin(p.y * 5.0 - t * 3.0 + fi))
				: vec3(0.62, 0.98, 0.22);
			col = mix(col, stink_col, ribbon * 0.92);
			alpha = max(alpha, ribbon * 0.86);
		}
	}

	// 4. Shimmering rising hot lines (Demon Spit, Essence of Imp/Hell, fire potions)
	if (has_hot_lines) {
		for (int i = 0; i < 4; i++) {
			float fi = float(i) - 1.5;
			float base_x = fi * 0.27;
			float wave = sin(p.y * 17.0 - t * 8.6 + fi * 1.9) * 0.048;
			float dx = abs(p.x - (base_x + wave));
			float y_env = smoothstep(-0.50, -0.10, p.y) * (1.0 - smoothstep(0.42, 0.96, p.y));
			float pulse = smoothstep(0.15, 0.85, 0.5 + 0.5 * sin(p.y * 9.5 - t * 7.2 + fi * 2.5));
			float heat_line = (1.0 - smoothstep(0.008, 0.034, dx)) * y_env * pulse;
			vec3 hot_col = mix(primary_color.rgb * 1.25, vec3(1.0, 0.88, 0.45), 0.65);
			col = mix(col, hot_col, heat_line * 0.95);
			alpha = max(alpha, heat_line * 0.88);
		}
	}

	float final_a = clamp(alpha * cloud_opacity, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = final_a;
}
