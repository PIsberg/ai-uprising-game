shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled, fog_disabled;
// The floor an EventHorizon has a hold on: a line where its grip begins, and what creeps
// inward over the floor. Faint while it is calm, and all alight while it feeds.

uniform vec3 tint : source_color = vec3(1.0, 0.5, 0.18);
uniform float feed = 0.0;
uniform float hole = 0.1; // of the reach

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float ang = atan(p.y, p.x) / TAU + 0.16 * log(max(r, 0.02));
	const float LANES = 96.0;
	float lane = floor(ang * LANES);
	float across = abs(fract(ang * LANES) - 0.5) * 2.0;
	float run = r * 1.4 + TIME * mix(0.12, 0.75, clamp(feed, 0.0, 1.0)) + hash(vec2(mod(lane, LANES), 3.0)) * 5.0;
	float dash = smoothstep(0.55, 0.98, fract(run)) * step(0.35, hash(vec2(mod(lane, LANES), floor(run))));
	float streak = dash * (1.0 - smoothstep(0.2, 0.75, across)) * smoothstep(1.0, 0.75, r) * smoothstep(hole * 0.7, hole * 1.4, r);
	float wide = fwidth(r);
	float line = 1.0 - smoothstep(0.004 + wide, 0.012 + wide * 2.0, abs(r - 0.985));
	float near = pow(1.0 - r, 2.0) * 0.12;
	float k = clamp(feed, 0.0, 1.4);
	ALBEDO = tint;
	ALPHA = clamp(streak * mix(0.22, 0.95, min(k, 1.0)) + line * mix(0.35, 1.0, min(k, 1.0)) + near * (1.0 + k), 0.0, 1.0);
}
