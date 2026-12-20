shader_type canvas_item;
varying vec4 stage_tint;

void vertex() {
	stage_tint = COLOR;
}

bool blue_body(vec3 color) {
	return color.b > 0.20 && color.b > color.r * 1.4 && color.b > color.g * 1.01;
}

void fragment() {
	vec4 source = texture(TEXTURE, UV);
	vec2 atlas_size = vec2(textureSize(TEXTURE, 0));
	bool chop = abs(atlas_size.x - 1920.0) < 0.5 && abs(atlas_size.y - 640.0) < 0.5;
	bool walk = abs(atlas_size.x - 5120.0) < 0.5 && abs(atlas_size.y - 640.0) < 0.5;
	bool rest = abs(atlas_size.x - 3840.0) < 0.5 && abs(atlas_size.y - 640.0) < 0.5;
	if ((chop || walk || rest) && source.a > 0.0) {
		vec2 point = UV * atlas_size;
		int frame = int(floor(point.x / 640.0));
		point.x = mod(point.x, 640.0);
		vec4 region = walk ? vec4(210.0, 380.0, 260.0, 170.0) : (frame == 0 ? vec4(24.0, 100.0, 305.0, 225.0) : vec4(430.0, 380.0, 210.0, 210.0));
		if (rest) region = vec4(430.0, 410.0, 130.0, 210.0);
		bool inside = point.x >= region.x && point.x <= region.x + region.z && point.y >= region.y && point.y <= region.y + region.w;
		if (inside && !blue_body(source.rgb)) {
			// Preserve original blue mittens and their ink; the equipped axe is
			// drawn beneath them. Other stage textures never enter this branch.
			bool hand_ink = false;
			if (max(source.r, max(source.g, source.b)) < 0.22) {
				for (int x = -1; x <= 1; x++) {
					for (int y = -1; y <= 1; y++) {
						hand_ink = hand_ink || blue_body(texture(TEXTURE, UV + vec2(float(x), float(y)) * 8.0 / atlas_size).rgb);
					}
				}
			}
			if (!hand_ink) source.a = 0.0;
		}
	}
	COLOR = source * stage_tint;
}
