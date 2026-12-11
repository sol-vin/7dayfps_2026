shader_type spatial;

render_mode blend_mix, depth_prepass_alpha, cull_disabled, specular_disabled;

uniform sampler2D sprite_tex : source_color, hint_default_transparent, filter_nearest;
uniform vec4 modulate_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform int billboard_mode = 1;
uniform float emission_strength = 0.0;

void vertex() {
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	mat4 scale_mat = mat4(vec4(sx, 0.0, 0.0, 0.0), vec4(0.0, sy, 0.0, 0.0), vec4(0.0, 0.0, sz, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	if ((billboard_mode == 1)) {
		MODELVIEW_MATRIX = ((VIEW_MATRIX * mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3])) * scale_mat);
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	} else if ((billboard_mode == 2)) {
		MODELVIEW_MATRIX = ((VIEW_MATRIX * mat4(vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0), MODEL_MATRIX[3])) * scale_mat);
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}

void fragment() {
	vec4 tex = texture(sprite_tex, UV);
	vec3 alb = (tex.rgb * modulate_color.rgb);
	ALBEDO = alb;
	ALPHA = (tex.a * modulate_color.a);
	EMISSION = (alb * max(emission_strength, 0.0));
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}

void light() {
	vec3 world_up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	float up_dot = max(dot(LIGHT, world_up_view), 0.0);
	float front_dot = max(dot(NORMAL, LIGHT), 0.0);
	float dir_wrap = mix(0.76, 1.0, max(front_dot, (up_dot * 0.92)));
	DIFFUSE_LIGHT = (DIFFUSE_LIGHT + (LIGHT_COLOR * ((ATTENUATION * dir_wrap) / PI)));
}

