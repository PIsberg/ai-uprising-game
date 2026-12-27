shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
// A mark on the floor of Relay Node 9 (AntColony): an arrow head the way the feet went.
// INSTANCE_CUSTOM: when it was laid, what it is (0 a player's trail, 1 a scout's line, 2 a ring,
// 3 one that is going, below 0 none), how many metres along it lies.

uniform float clock = 0.0;
uniform float life = 26.0;
uniform vec3 trail : source_color = vec3(1.0, 0.25, 0.75);
uniform vec3 line : source_color = vec3(1.0, 0.45, 0.1);
uniform vec3 ring : source_color = vec3(1.0, 0.86, 0.3);

varying flat vec4 mark;

void vertex() {
	mark = INSTANCE_CUSTOM;
	float up = step(1.5, mark.y);
	VERTEX *= step(-0.5, mark.y) * (1.0 + 0.35 * up);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float v = abs(p.y + 0.25 - abs(p.x) * 0.75);
	float shape = (1.0 - smoothstep(0.16, 0.26, v)) * (1.0 - smoothstep(0.75, 0.9, abs(p.x)));
	float age = clock - mark.x;
	float there = smoothstep(0.0, 0.15, age) * (1.0 - smoothstep(life * 0.5, life, age));
	vec3 col = trail;
	float run = fract(mark.z * 0.07 - clock * 0.8); // a wave towards the feet
	float glow = 0.55 + 1.3 * smoothstep(0.75, 1.0, run);
	if (mark.y > 0.5 && mark.y < 1.5) {
		col = line;
		glow = 0.9;
	} else if (mark.y > 2.5) {
		col = mix(ring, vec3(1.0), 0.4);
		there = 1.0 - smoothstep(0.0, 0.6, age);
		glow = 2.0;
	} else if (mark.y > 1.5) {
		col = ring;
		there = 1.0;
		glow = 1.0 + 2.2 * smoothstep(0.6, 1.0, fract(mark.z * 0.14 - clock * 1.1));
	}
	ALBEDO = col * glow;
	ALPHA = shape * there;
}
