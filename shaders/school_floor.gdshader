shader_type spatial;
// The floors of the school (SchoolHall), in world space: varnished gym parquet
// (kind 0) or two-tone linoleum tiles (kind 1), with the scuffs of a lot of drills.
uniform int kind = 0;
uniform vec3 a : source_color = vec3(0.52, 0.31, 0.15);
uniform vec3 b : source_color = vec3(0.68, 0.45, 0.24);
varying vec3 wp;

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wp.xz;
	vec3 col;
	float rough;
	// Seams narrower than a pixel only shimmer: they fade out with distance.
	float far = smoothstep(6.0, 26.0, length(VERTEX));
	if (kind == 0) {
		float row = floor(p.x / 0.14);
		float along = p.y + hash(vec2(row, 1.0)) * 1.7;
		float plank = floor(along / 1.7);
		float tone = hash(vec2(row, plank));
		float grain = noise(vec2(p.x * 60.0, p.y * 2.4) + tone * 40.0);
		col = mix(a, b, clamp(tone * 0.7 + grain * 0.35, 0.0, 1.0));
		float gap = max(1.0 - smoothstep(0.0, 0.05, abs(fract(p.x / 0.14) - 0.5) * -1.0 + 0.5),
				1.0 - smoothstep(0.0, 0.004, abs(fract(along / 1.7) - 0.5) * -1.0 + 0.5));
		col *= 1.0 - gap * 0.55 * (1.0 - far);
		rough = 0.26 + grain * 0.12;
	} else {
		vec2 t = floor(p / 0.9);
		col = mix(a, b, mod(t.x + t.y, 2.0));
		vec2 e = abs(fract(p / 0.9) - 0.5);
		float gap = smoothstep(0.488, 0.497, max(e.x, e.y));
		col *= (0.93 + 0.14 * hash(t)) * (1.0 - gap * 0.35 * (1.0 - far));
		rough = 0.34 + 0.12 * noise(p * 3.0);
	}
	float scuff = smoothstep(0.62, 0.95, noise(p * vec2(1.7, 0.6)) * 0.6 + noise(p * 7.0) * 0.4);
	ALBEDO = col * (1.0 - scuff * 0.22);
	ROUGHNESS = rough + scuff * 0.3;
	SPECULAR = 0.45;
}
