shader_type canvas_item;

// Only the wrapping draws use a skill tint. Leave the toys, black ink,
// highlights, and gold ribbon in their original colors.
varying vec3 paper;
varying float wrapped;

void vertex() {
	paper = COLOR.rgb;
	wrapped = float(paper.r < 0.97 && paper.g > 0.10 && paper.b > 0.10);
	if (wrapped > 0.5) {
		COLOR.rgb = vec3(1.0);
	}
}

void fragment() {
	if (wrapped > 0.5) {
		float red = max(0.0, COLOR.r - max(COLOR.g, COLOR.b));
		float mask = smoothstep(0.05, 0.35, red) * (1.0 - smoothstep(0.16, 0.43, COLOR.g - COLOR.b));
		vec3 dyed = paper * (red / 0.84) + vec3(min(COLOR.g, COLOR.b));
		COLOR.rgb = mix(COLOR.rgb, dyed, mask);
	}
}
