shader_type spatial;
render_mode unshaded, shadows_disabled;
// The living cells of the Game of Life event (GameOfLife): one low box a square, folded away
// where nothing lives. INSTANCE_CUSTOM: x 1 living, y 1 dies next, z the clock when x changed.

uniform float beat : hint_range(0.0, 1.0) = 0.0;
uniform float clock = 0.0;
uniform float gone : hint_range(0.0, 1.0) = 0.0;
uniform vec3 half_size = vec3(0.66, 0.17, 0.66);
varying flat vec4 st;
varying vec3 at;

void vertex() {
	st = INSTANCE_CUSTOM;
	at = VERTEX / half_size;
	float t = clamp((clock - st.z) / 0.16, 0.0, 1.0);
	float up = mix(1.0 - t, t, st.x) * (1.0 - gone);
	float thin = mix(1.0, 0.5, st.x * st.y * beat);
	VERTEX.xz *= thin * mix(0.0, 1.0, step(0.001, up));
	VERTEX.y = (VERTEX.y + half_size.y) * up;
}

void fragment() {
	vec3 q = abs(at);
	float top = max(q.x, max(q.y, q.z));
	float low = min(q.x, min(q.y, q.z));
	float second = q.x + q.y + q.z - top - low;
	float edge = smoothstep(0.84, 0.95, second);
	vec3 base = mix(vec3(0.05, 0.85, 0.42), vec3(0.16, 0.36, 0.34), st.y * (0.35 + 0.65 * beat));
	ALBEDO = mix(base * 0.42, base * 1.7 + 0.12, edge);
}
