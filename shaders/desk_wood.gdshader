shader_type spatial;
// The desk of The Air Gap: dark walnut, grain running along X, one unit to the
// centimetre. World-space, so the top and its edges share one grain. The rings
// are coffee: `rings` holds three of them as (x, z, radius).
uniform vec3 dark : source_color = vec3(0.055, 0.026, 0.014);
uniform vec3 light : source_color = vec3(0.2, 0.095, 0.045);
uniform vec3 rings[3];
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
	// Planks across the desk, each with its own grain and tone.
	float plank = floor((p.y + 60.0) / 15.0);
	float seam = smoothstep(0.0, 0.09, abs(fract((p.y + 60.0) / 15.0) - 0.5) * 15.0 - 7.35);
	p.x += plank * 37.0;
	float warp = noise(p * vec2(0.03, 0.22) + plank * 9.0) * 5.0;
	float figure = noise(vec2(p.x * 0.05 + warp, p.y * 1.1 + warp * 1.6));
	float fibre = noise(p * vec2(0.35, 11.0)) * 0.6 + noise(p * vec2(1.4, 34.0)) * 0.4;
	float t = figure * 0.7 + fibre * 0.32 + (hash(vec2(plank, 3.0)) - 0.5) * 0.28;
	vec3 col = mix(dark, light, clamp(t, 0.0, 1.0));
	col *= 1.0 - seam * 0.75;
	float stain = 0.0;
	for (int i = 0; i < 3; i++) {
		float d = abs(distance(wp.xz, rings[i].xy) - rings[i].z);
		stain = max(stain, (1.0 - smoothstep(0.12, 0.55, d)) * (0.45 + 0.55 * noise(wp.xz * 0.9)));
	}
	col = mix(col, dark * 0.45, stain * 0.7 * step(0.5, rings[0].z + rings[1].z + rings[2].z));
	ALBEDO = col;
	ROUGHNESS = 0.42 + fibre * 0.22 + stain * 0.15;
	SPECULAR = 0.45;
}
