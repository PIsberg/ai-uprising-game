shader_type spatial;
// The floor of the Hall of Solved Games, in world space: slabs of travertine 2.5 m wide with
// a brass line between them, and every so often a dark one.
uniform vec3 stone : source_color = vec3(0.6, 0.55, 0.47);
uniform vec3 dark : source_color = vec3(0.13, 0.17, 0.16);
uniform vec3 brass : source_color = vec3(0.75, 0.52, 0.2);
uniform float slab = 2.5;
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
	vec2 p = wp.xz / slab;
	vec2 cell = floor(p);
	vec2 e = min(fract(p), 1.0 - fract(p));
	float edge = min(e.x, e.y) * slab;
	float px = fwidth(p.x) + fwidth(p.y);
	float line = (1.0 - smoothstep(0.018, 0.022 + px * slab * 0.5, edge)) * clamp(1.0 - px * 6.0, 0.0, 1.0);
	// The small square where four slabs meet.
	float key = 1.0 - smoothstep(0.26, 0.27 + px * slab, e.x * slab + e.y * slab);
	float bands = noise(vec2(wp.x * 0.7 + hash(cell) * 30.0, wp.z * 5.0 + noise(wp.xz) * 1.6));
	float pits = smoothstep(0.78, 0.9, noise(wp.xz * vec2(9.0, 26.0)));
	vec3 col = stone * (0.84 + 0.2 * bands + 0.08 * hash(cell + 3.0)) * (1.0 - pits * 0.16);
	col = mix(col, dark, key);
	col = mix(col, brass * 0.8, line * (1.0 - key));
	ALBEDO = col;
	METALLIC = line * 0.7 * (1.0 - key);
	ROUGHNESS = 0.2 + 0.18 * bands + pits * 0.3;
	SPECULAR = 0.5;
}
