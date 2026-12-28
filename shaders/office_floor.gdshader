shader_type spatial;
// Floor 42, in world space: carpet in tiles of half a metre, each laid a quarter turn from the
// next, or (`panel` 1) the hung ceiling, with every sixth plate a lamp.
uniform vec3 one : source_color = vec3(0.1, 0.14, 0.19);
uniform vec3 two : source_color = vec3(0.13, 0.17, 0.22);
uniform float panel = 0.0;
uniform vec3 lamp : source_color = vec3(0.95, 0.97, 1.0);
uniform float lamp_energy = 1.7;
varying vec3 wp;

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	if (panel > 0.5) {
		vec2 p = wp.xz / vec2(1.2, 0.6);
		vec2 cell = floor(p);
		vec2 e = min(fract(p), 1.0 - fract(p)) * vec2(1.2, 0.6);
		float px = fwidth(wp.x) + fwidth(wp.z);
		float rail = (1.0 - smoothstep(0.012, 0.016 + px, min(e.x, e.y))) * clamp(1.0 - px * 9.0, 0.0, 1.0);
		float lit = step(abs(mod(cell.x, 4.0) - 1.0), 0.1) * step(mod(cell.y, 6.0), 1.5) * step(0.05, hash(floor(cell / vec2(4.0, 6.0))));
		vec3 c = one * (0.92 + 0.08 * hash(cell));
		ALBEDO = mix(c, vec3(0.55), rail * 0.6);
		EMISSION = lamp * lamp_energy * lit * (1.0 - rail);
		ROUGHNESS = 0.95;
	} else {
		vec2 p = wp.xz * 2.0;
		vec2 cell = floor(p);
		vec2 f = fract(p);
		float turn = mod(cell.x + cell.y, 2.0);
		float along = mix(f.x, f.y, turn);
		float far = clamp(1.0 - fwidth(p.x) * 5.0, 0.0, 1.0);
		float pile = 0.5 + 0.5 * sin(along * 62.8) * far;
		vec3 c = mix(one, two, turn * 0.6 + 0.4 * hash(cell));
		vec2 e = min(f, 1.0 - f);
		ALBEDO = c * (0.82 + 0.26 * pile) * (1.0 - 0.3 * far * (1.0 - smoothstep(0.0, 0.03, min(e.x, e.y))));
		ROUGHNESS = 0.97;
		SPECULAR = 0.15;
	}
}
