shader_type spatial;
// The front lawn of a smart home (SmartHome): mown in stripes, a line of light round it in the
// colour of whoever the house belongs to, and `live` current running through the wet grass.
render_mode cull_back, shadows_disabled;

uniform vec4 owner_col : source_color = vec4(1.0, 0.25, 0.15, 1.0);
uniform vec2 size = vec2(7.0, 6.0);
uniform float live : hint_range(0.0, 1.0) = 0.0;
uniform float wet : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = UV * size;
	float blade = noise(p * vec2(26.0, 9.0)) * 0.6 + noise(p * 60.0) * 0.4;
	float stripe = step(0.5, fract(p.x / 1.75));
	vec3 grass = mix(vec3(0.035, 0.085, 0.03), vec3(0.075, 0.17, 0.05), blade) * mix(0.8, 1.25, stripe);
	vec2 rim = min(p, size - p);
	float edge = min(rim.x, rim.y);
	float line = smoothstep(0.1, 0.05, edge);
	// Current looks for the shortest way: thin bright veins that jump 14 times a second.
	float beat = floor(TIME * 14.0);
	float n = noise(p * 1.7 + vec2(beat * 3.1, -beat * 1.7)) + 0.5 * noise(p * 4.1 - vec2(beat * 2.3, beat * 1.1));
	float vein = smoothstep(0.035, 0.0, abs(n - 0.75)) * live;
	ALBEDO = grass * mix(1.0, 0.6, wet);
	ROUGHNESS = mix(0.95, 0.25, wet);
	SPECULAR = mix(0.2, 0.6, wet);
	EMISSION = owner_col.rgb * line * 0.9 + vec3(0.45, 0.8, 1.0) * vein * 3.0 + vec3(0.05, 0.12, 0.2) * live * 0.5;
}
