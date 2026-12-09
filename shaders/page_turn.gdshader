shader_type canvas_item;

group_uniforms Page_Textures;
uniform sampler2D front_tex : source_color, filter_linear;
uniform sampler2D back_tex : source_color, filter_linear;

group_uniforms Page_Curl_Geometry;
uniform vec2 page_size = vec2(236.0, 172.0);
uniform float turn_progress : hint_range(0.0, 1.0) = 0.0;
uniform float turn_dir : hint_range(-1.0, 1.0) = 1.0;
uniform float curl_radius : hint_range(0.04, 0.35) = 0.16;
uniform float corner_skew : hint_range(0.0, 0.30) = 0.12;
uniform bool render_back_half = false;
group_uniforms;

varying float v_face_z;
varying float v_shade;

void vertex() {
	float pi_val = 3.14159265;
	float t = clamp(turn_progress, 0.0, 1.0);
	float dir = (turn_dir >= 0.0) ? 1.0 : -1.0;
	float u = clamp(UV.x, 0.0, 1.0);
	float v = clamp(UV.y, 0.0, 1.0);

	float arch = sin(t * pi_val);
	float r = max(curl_radius * arch, 0.0008);
	float skew = corner_skew * arch * (v - 0.5);

	float raw_fold = (1.0 - t) * (1.0 + pi_val * r * 0.65) - (pi_val * r * 0.65) * t + skew;
	float fold_u = clamp(raw_fold, 0.0, 1.0);

	float s = u - fold_u;
	float x_norm = u;
	float z_norm = 0.0;
	float face_z = 1.0;
	float shade = 1.0;

	if (s <= 0.0) {
		x_norm = u;
		z_norm = 0.0;
		face_z = 1.0;
		shade = 1.0 - 0.15 * exp(s / max(r * 0.75, 0.005)) * arch;
	} else if (s < pi_val * r) {
		float phi = s / r;
		x_norm = fold_u + r * sin(phi);
		z_norm = r * (1.0 - cos(phi));
		face_z = cos(phi);
		shade = 0.80 + 0.28 * sin(phi);
	} else {
		float over = s - pi_val * r;
		x_norm = fold_u - over;
		z_norm = (2.0 * r) * exp(-over * 1.4);
		face_z = -1.0;
		shade = 0.93 + 0.07 * exp(-over * 2.5);
	}

	float persp_y = 1.0 + z_norm * 0.36;
	float persp_x = 1.0 + z_norm * 0.14;
	float px = dir * x_norm * page_size.x * persp_x;
	float py = ((v - 0.5) * page_size.y) * persp_y + 0.5 * page_size.y - z_norm * page_size.y * 0.14;

	VERTEX = vec2(px, py);
	v_face_z = face_z;
	v_shade = shade;
}

void fragment() {
	if (render_back_half) {
		if (v_face_z >= 0.0) {
			discard;
		}
		vec2 uv_back = (turn_dir >= 0.0) ? vec2(1.0 - UV.x, UV.y) : UV;
		vec4 tex_col = texture(back_tex, uv_back);
		COLOR = vec4(tex_col.rgb * v_shade, tex_col.a * COLOR.a);
	} else {
		if (v_face_z < 0.0) {
			discard;
		}
		vec2 uv_front = (turn_dir >= 0.0) ? UV : vec2(1.0 - UV.x, UV.y);
		vec4 tex_col = texture(front_tex, uv_front);
		COLOR = vec4(tex_col.rgb * v_shade, tex_col.a * COLOR.a);
	}
}
