shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The whole floor of a level as a children's game: plates of dark crust with fire in the
// cracks between them (CrowdVote). `amount` lets it come up through the floor.

uniform float amount : hint_range(0.0, 1.0) = 0.0;
varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 cell(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

void fragment() {
	vec2 p = at.xz * 0.42;
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = 0.5 + 0.42 * sin(TIME * 0.45 + 6.2831 * cell(i + g));
			float d = length(g + o - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	float edge = d2 - d1;
	float crack = 1.0 - smoothstep(0.0, 0.16 + 0.1 * amount, edge);
	float glow = exp(-edge * 4.5);
	vec3 crust = vec3(0.09, 0.03, 0.025);
	vec3 fire = mix(vec3(0.9, 0.13, 0.01), vec3(1.0, 0.45, 0.06), crack);
	float hot = clamp(crack + glow * 0.75, 0.0, 1.0);
	// Far off it is one colour, or it crawls.
	float far = smoothstep(0.25, 1.1, fwidth(p.x) + fwidth(p.y));
	hot = mix(hot, 0.5, far);
	ALBEDO = mix(crust, fire * 1.35, hot);
	ALPHA = 0.95 * smoothstep(0.0, 0.9, amount);
}
