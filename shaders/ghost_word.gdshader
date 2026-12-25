shader_type spatial;
render_mode unshaded, blend_add, depth_draw_opaque, cull_back, shadows_disabled;
// Who you would have been (NextToken): an outline full of letters that nobody wrote.

uniform vec3 tint : source_color = vec3(0.45, 1.0, 0.62);
uniform float fade = 1.0;

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	// Rows of glyph-sized blocks that keep being rewritten.
	vec2 cell = vec2(at.x * 9.0 + at.z * 9.0, at.y * 14.0);
	float on = step(0.45, hash(floor(cell) + floor(TIME * 6.0 + hash(floor(cell.yy)) * 9.0)));
	float row = step(0.25, fract(cell.y));
	ALBEDO = tint * (rim * 1.6 + 0.28 * on * row);
	ALPHA = fade * clamp(rim + 0.35 * on * row, 0.0, 1.0);
}
