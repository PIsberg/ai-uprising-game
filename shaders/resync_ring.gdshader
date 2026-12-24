shader_type spatial;
// The clock on the floor under a TwinGhost: a ring that closes as the half that is
// down comes back.
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform vec4 col : source_color = vec4(0.35, 0.62, 1.0, 1.0);
uniform float done : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.x, -p.y) / 6.2831853 + 0.5;
	float band = smoothstep(0.76, 0.79, r) * smoothstep(1.0, 0.97, r);
	float hair = smoothstep(0.70, 0.71, r) * smoothstep(0.735, 0.725, r);
	float full = step(a, done);
	ALBEDO = col.rgb * (0.6 + full * 1.1);
	ALPHA = clamp(band * mix(0.35, 0.95, full) + hair * 0.8, 0.0, 1.0);
}
