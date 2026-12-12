shader_type canvas_item;

uniform float voice_glow : hint_range(0.0, 2.0) = 0.0;
uniform float ready_pulse : hint_range(0.0, 1.5) = 0.0;
uniform float pulse_phase : hint_range(0.0, 628.318) = 0.0;
uniform vec4 modulate_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform bool is_eyes_layer = false;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	if (tex.a <= 0.008) {
		COLOR = vec4(0.0);
	} else {
		// Isolate crimson red features (pentagram spikes, orbiting shards, outer aura,
		// and diamond eye irises) while preserving crisp black slit pupils & sketchy ink strokes.
		float crimson_delta = max(tex.r - max(tex.g, tex.b), 0.0);
		float feature_mask = smoothstep(0.06, 0.26, crimson_delta);

		vec2 centered = (UV - vec2(0.5)) * 2.0;
		float radial = length(centered);
		float inner_void = 1.0 - smoothstep(0.44, 0.74, radial);

		float breathe = 0.5 + 0.5 * sin(pulse_phase);
		float ready_energy = ready_pulse * (0.45 + 0.55 * breathe);
		float voice_energy = clamp(voice_glow, 0.0, 2.0);

		vec3 rgb = tex.rgb * modulate_tint.rgb;

		if (is_eyes_layer) {
			// Subtle living ember glow on open crimson diamond irises even while on cooldown
			float idle_ember = 0.10 + 0.08 * breathe;
			rgb += vec3(0.75, 0.08, 0.12) * feature_mask * idle_ember;

			// Begging crimson throb in irises (black slit pupils & closed-blink ink stay dark via feature_mask)
			rgb += vec3(0.96, 0.16, 0.22) * feature_mask * ready_energy * 0.62;

			// Real-time syllable-synced hellfire flare in the eyes when speaking
			vec3 eye_speech = mix(vec3(1.0, 0.20, 0.22), vec3(1.0, 0.58, 0.24), clamp(voice_energy * 0.60, 0.0, 1.0));
			rgb += eye_speech * feature_mask * voice_energy * 0.95;
		} else {
			// Abyssal dark-sphere inner warmth when begging or speaking
			float core_glow = (1.0 - feature_mask) * inner_void * (ready_energy * 0.11 + voice_energy * 0.15);
			rgb += vec3(0.40, 0.04, 0.07) * core_glow;

			// Begging crimson throb along the sketchy pentagram thorns & floating shards
			vec3 beg_tint = vec3(0.92, 0.14, 0.20);
			rgb += beg_tint * feature_mask * ready_energy * (0.50 + 0.24 * inner_void);

			// Real-time syllable-synced hellfire surge along spikes & shards when speaking
			vec3 speech_tint = mix(vec3(1.0, 0.18, 0.22), vec3(1.0, 0.50, 0.22), clamp(voice_energy * 0.55, 0.0, 1.0));
			rgb += speech_tint * feature_mask * voice_energy * (0.72 + 0.36 * inner_void);
		}

		COLOR = vec4(clamp(rgb, vec3(0.0), vec3(1.65)), tex.a * modulate_tint.a);
	}
}
