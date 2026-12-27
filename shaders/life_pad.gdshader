shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, depth_draw_never;
// The board of the Game of Life event (GameOfLife), one square a cell. INSTANCE_CUSTOM:
// x 1 where something is born next, y 1 where something lives, w how far away from the
// middle it is (0..1), for the board drawing itself from there.
// Amber closes in on the middle of a square as the generation runs out: full is born.

uniform float beat : hint_range(0.0, 1.0) = 0.0;
uniform float drawn : hint_range(0.0, 1.0) = 0.0;
uniform float gone : hint_range(0.0, 1.0) = 0.0;
varying flat vec4 st;

void vertex() {
	st = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = abs(UV - 0.5) * 2.0;
	float e = max(p.x, p.y);
	float line = smoothstep(0.93, 0.955, e) * (1.0 - smoothstep(0.985, 1.0, e));
	float corner = line * step(0.62, min(p.x, p.y));
	vec3 c = vec3(0.25, 0.95, 0.6);
	float a = corner * 0.3 + line * 0.07;
	float frame = smoothstep(0.80, 0.83, e) * (1.0 - smoothstep(0.985, 1.0, e));
	float fill = smoothstep(1.0 - beat - 0.04, 1.0 - beat, e) * (1.0 - smoothstep(0.985, 1.0, e));
	float born = st.x * (1.0 - st.y);
	// On a dark backing: amber on the sand of the Sunblind Expanse was next to nothing.
	float hot = max(frame, fill * 0.6);
	c = mix(c, mix(vec3(0.02, 0.015, 0.0), vec3(1.0, 0.66, 0.1) * 1.6, hot), born);
	a = mix(a, max(0.62 * step(e, 0.985), hot * 0.97), born);
	a = max(a, st.y * 0.35);
	float edge = drawn * 1.3 - st.w;
	a *= smoothstep(0.0, 0.12, edge) * (1.0 - gone);
	c += vec3(0.6, 1.0, 0.8) * smoothstep(0.12, 0.0, abs(edge)) * step(drawn, 0.999);
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 1.0);
}
