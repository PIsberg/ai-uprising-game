shader_type spatial;
// The half that is down, being printed again (TwinGhost): drawn from the feet up to
// `done`, with a bright line where the print stands. World height, so the capsule's
// own shape does not matter.
render_mode unshaded, cull_back, shadows_disabled, depth_draw_never;

uniform vec4 col : source_color = vec4(0.35, 0.62, 1.0, 1.0);
uniform float done : hint_range(0.0, 1.0) = 0.0;
uniform float height = 1.9;

varying float h;

void vertex() { h = VERTEX.y / height + 0.5; }

void fragment() {
	float rim = 1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float scan = 0.55 + 0.45 * sin(h * 95.0 - TIME * 7.0);
	float printed = step(h, done);
	float line = smoothstep(0.045, 0.0, abs(h - done));
	float a = 0.10 + 0.08 * scan + printed * (0.35 + 0.5 * rim) * scan + line;
	ALBEDO = mix(col.rgb, vec3(1.0), line * 0.6) * (0.9 + rim * 0.8 + line * 1.5);
	ALPHA = clamp(a, 0.0, 0.95);
}
