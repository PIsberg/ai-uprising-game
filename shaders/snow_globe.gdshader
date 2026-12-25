shader_type spatial;
render_mode depth_draw_never, shadows_disabled, cull_back;
// The glass of a SnowGlobe: clear in the middle, bright at the rim, milky while ARCHON's
// shield is up, and cracked for as much of its health as is gone.

uniform vec3 tint : source_color = vec3(1.0);
uniform float cloud : hint_range(0.0, 1.0) = 1.0;
uniform float crack : hint_range(0.0, 1.0) = 0.0;
uniform float glow = 0.4;
varying vec3 o;

vec3 hash(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

// How near the border between two cells is: 0 on it.
float cells(vec3 p) {
	vec3 c = floor(p);
	vec3 f = fract(p);
	float a = 9.0;
	float b = 9.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			for (int z = -1; z <= 1; z++) {
				vec3 g = vec3(float(x), float(y), float(z));
				float d = length(g + hash(c + g) - f);
				if (d < a) {
					b = a;
					a = d;
				} else if (d < b) {
					b = d;
				}
			}
		}
	}
	return b - a;
}

void vertex() {
	o = normalize(VERTEX);
}

void fragment() {
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.6);
	float broken = 0.0;
	if (crack > 0.01) {
		float w = 0.012 + 0.03 * crack;
		broken = 1.0 - smoothstep(w, w + 0.03, cells(o * 2.6 + 3.0));
		// They run out from one spot.
		broken *= smoothstep(1.05, 0.75, distance(o, normalize(vec3(0.4, 0.5, 0.75))) * 0.5 / max(crack, 0.05));
	}
	float swirl = 0.5 + 0.5 * sin(o.y * 7.0 + 3.0 * sin(o.x * 3.0 + TIME * 0.4) + TIME * 0.3);
	ALBEDO = mix(vec3(0.85, 0.92, 1.0), tint, 0.4);
	ROUGHNESS = 0.06;
	SPECULAR = 0.9;
	EMISSION = tint * f * (0.25 + 0.9 * glow) + tint * cloud * 0.12 * (0.6 + swirl) + vec3(0.85, 0.95, 1.0) * broken * 1.4;
	ALPHA = clamp(0.05 + 0.6 * f + cloud * (0.2 + 0.16 * swirl) + broken * 0.9, 0.0, 1.0);
}
