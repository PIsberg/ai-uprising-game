shader_type spatial;
// A beam between two robots (Tether): a unit cylinder scaled onto the line, one
// colour at each end, with beads of light running along it. `flow` sends the beads
// towards the far end (1), back (-1) or out of both ends at once (0); `jolt` is the
// flash of a hit passing from one to the other. Mixed, not added: GEMINI's floor is
// pale, and light added to that is no beam at all.
render_mode unshaded, cull_back, shadows_disabled, depth_draw_never;

uniform vec4 col_a : source_color = vec4(0.35, 0.62, 1.0, 1.0);
uniform vec4 col_b : source_color = vec4(1.0, 0.42, 0.75, 1.0);
uniform float power = 1.0;
uniform float len = 10.0;
uniform float flow = 0.0;
uniform float jolt = 0.0;

varying float u;

void vertex() { u = VERTEX.y + 0.5; }

void fragment() {
	float m = u * len;
	float facing = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float bead_f = smoothstep(0.80, 1.0, fract(m * 0.45 - TIME * 2.6));
	float bead_b = smoothstep(0.80, 1.0, fract(m * 0.45 + TIME * 2.6 + 0.5));
	float beads = flow > 0.5 ? bead_f : (flow < -0.5 ? bead_b : max(bead_f, bead_b));
	float shimmer = 0.85 + 0.15 * sin(m * 9.0 - TIME * 31.0);
	vec3 col = mix(col_a.rgb, col_b.rgb, smoothstep(0.35, 0.65, u));
	// A pale core in a saturated sheath, so the colour holds on any floor.
	float core = smoothstep(0.80, 0.98, facing);
	float hot = clamp(core * 0.55 + beads * 0.5 + jolt * 0.6, 0.0, 0.95);
	ALBEDO = mix(col, vec3(1.0), hot * 0.5) * (0.9 + power * (0.35 * shimmer + beads * 0.7 + jolt));
	ALPHA = clamp(smoothstep(0.0, 0.45, facing) * (0.25 + 0.75 * min(power, 1.0)), 0.0, 1.0);
}
