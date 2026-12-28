shader_type spatial;
render_mode cull_back;
// The smile tied on in front of the SHOGGOTH (EnemyShoggoth). The more it has taken the more it is
// cracked; it goes on smiling.

uniform float hurt = 0.0;
uniform vec3 paint : source_color = vec3(1.0, 0.78, 0.06);

varying vec3 at;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	at = VERTEX / 0.46;
}

void fragment() {
	vec2 p = vec2(-at.x, at.y); // as whoever stands before it sees it
	float front = step(at.z, 0.0);
	float eyes = smoothstep(1.0, 0.85, length((vec2(abs(p.x) - 0.3, p.y - 0.24)) / vec2(0.1, 0.19)));
	float d = length(p - vec2(0.0, 0.06));
	float smile = smoothstep(0.075, 0.05, abs(d - 0.58)) * smoothstep(0.02, -0.06, p.y + 0.1);
	float dimple = smoothstep(0.09, 0.06, length(vec2(abs(p.x) - 0.555, p.y + 0.09)));
	float ink = max(max(eyes, smile), dimple) * front;
	// Cracks: the edges between cells, more of them the more it has taken.
	vec2 g = p * 3.4;
	float a = 9.0;
	float b = 9.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 c = floor(g) + vec2(float(x), float(y));
			float m = length(c + vec2(hash(c), hash(c + 7.3)) - g);
			if (m < a) {
				b = a;
				a = m;
			} else if (m < b) {
				b = m;
			}
		}
	}
	float crack = smoothstep(0.07, 0.02, b - a) * step(hash(floor(g * 0.7) + 3.0), hurt * 1.15) * step(0.02, hurt);
	vec3 c = mix(paint, vec3(0.015), max(ink, crack));
	ALBEDO = mix(vec3(0.1, 0.08, 0.03), c, front);
	ROUGHNESS = 0.22;
	SPECULAR = 0.6;
	EMISSION = paint * 0.5 * (1.0 - max(ink, crack)) * front + vec3(0.4, 1.0, 0.2) * crack * 0.7 * front;
}
