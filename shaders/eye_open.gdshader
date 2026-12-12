shader_type canvas_item;

uniform float openness : hint_range(0.0, 1.0) = 0.0;
uniform float eyelid_curve : hint_range(0.0, 0.75) = 0.28;
uniform float edge_softness : hint_range(0.02, 0.45) = 0.16;
uniform float groggy_vignette : hint_range(0.0, 1.0) = 0.68;

void fragment() {
	float t = clamp(openness, 0.0, 1.0);
	if (t <= 0.001) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else if (t >= 0.999) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		float nx = (SCREEN_UV.x - 0.5) * 2.0;
		float ny = abs(SCREEN_UV.y - 0.5) * 2.0;

		// Curved upper & lower eyelids parting from the horizontal midline
		float arch = max(1.0 - eyelid_curve * nx * nx, 0.16);
		float half_gap = pow(t, 1.12) * 1.44 * arch;
		float soft = max(edge_softness * (1.15 - 0.55 * t), 0.025);
		float lid_mask = smoothstep(half_gap - soft, half_gap + soft * 0.35, ny);

		// Drowsy peripheral vignette that clears completely as vision stabilizes
		float rad = length(vec2(nx * 0.82, (SCREEN_UV.y - 0.5) * 2.15));
		float vig = smoothstep(0.32 + t * 0.95, 1.38 + t * 0.65, rad) * groggy_vignette * (1.0 - t);

		float alpha = clamp(max(lid_mask, vig), 0.0, 1.0);
		// Final smooth dissolve over the last 8% so corners vanish imperceptibly
		alpha *= smoothstep(1.0, 0.92, t);
		COLOR = vec4(0.015 * (1.0 - lid_mask), 0.008 * (1.0 - lid_mask), 0.012 * (1.0 - lid_mask), alpha);
	}
}
