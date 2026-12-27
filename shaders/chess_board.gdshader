shader_type spatial;
// DeepBlue's board: 8 x 8 squares of marble, and what the pieces mean on them.
// heat, one texel a square: r a black piece attacks it, g somebody of ours does,
// b the next move goes there (1: at a person), a somebody stands on it.
uniform sampler2D heat : filter_nearest, repeat_disable;
uniform vec3 pale : source_color = vec3(0.62, 0.64, 0.66);
uniform vec3 deep : source_color = vec3(0.045, 0.07, 0.13);
uniform float awake = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.1) * 0.27 + noise(p * 4.3) * 0.15 + noise(p * 8.9) * 0.08;
}
void fragment() {
	vec2 p = UV * 8.0;
	vec2 cell = clamp(floor(p), 0.0, 7.0);
	vec2 q = fract(p);
	float odd = mod(cell.x + cell.y, 2.0);
	vec2 r = p * 1.7 + cell * 13.7;
	float vein = pow(1.0 - abs(fbm(r + fbm(r * 1.4) * 1.6) * 2.0 - 1.0), 7.0);
	vec3 col = mix(pale * (0.86 + 0.2 * fbm(r * 0.7)) - vein * 0.24, deep + vein * vec3(0.07, 0.11, 0.2), odd);
	vec2 m = min(q, 1.0 - q);             // 0 at the edge of the square
	float edge = min(m.x, m.y);
	col *= 1.0 - 0.6 * (1.0 - smoothstep(0.0, 0.008, edge));

	vec4 h = texture(heat, (cell + 0.5) / 8.0);
	float px = fwidth(p.x) + fwidth(p.y);
	// Attacked by black: a red frame and a hatch, so it is there without the colour.
	float frame = 1.0 - smoothstep(0.035, 0.05 + px, abs(edge - 0.055));
	float hatch = smoothstep(0.32, 0.4, abs(fract((q.x + q.y) * 5.0) - 0.5)) * step(0.1, edge);
	vec3 glow = vec3(1.0, 0.1, 0.04) * h.r * (frame * 1.5 + hatch * 0.2);
	// Attacked by you: a bracket in each corner and a dot.
	vec2 d = abs(q - 0.5);
	float arm = step(0.2, max(d.x, d.y)) * step(max(d.x, d.y), 0.36) * step(0.24, min(d.x, d.y)) * step(0.33, max(d.x, d.y));
	float corner = max(arm, step(0.33, min(d.x, d.y)) * step(max(d.x, d.y), 0.36) + step(0.33, d.x) * step(d.x, 0.36) * step(0.22, d.y) * step(d.y, 0.36) + step(0.33, d.y) * step(d.y, 0.36) * step(0.22, d.x) * step(d.x, 0.36));
	float dot_ = 1.0 - smoothstep(0.05, 0.06 + px, length(q - 0.5));
	glow += vec3(0.25, 1.0, 0.9) * h.g * (clamp(corner, 0.0, 1.0) + dot_) * 1.5;
	// The next move goes here.
	float beat = 0.55 + 0.45 * sin(TIME * 18.0);
	float shut = step(0.6, h.b);
	float wave = 1.0 - smoothstep(0.0, 0.05, abs(edge - fract(-TIME * 1.6) * 0.5));
	glow += mix(vec3(1.0, 0.6, 0.15) * 0.7, vec3(1.0, 0.08, 0.02) * 2.6, shut) * smoothstep(0.0, 0.4, h.b) * (wave + 0.35 * beat * shut);
	// You.
	glow += vec3(1.0) * h.a * (1.0 - smoothstep(0.008, 0.012 + px, abs(edge - 0.015))) * 1.4;
	ALBEDO = col;
	ROUGHNESS = 0.12 + 0.16 * fbm(r * 2.0);
	SPECULAR = 0.55;
	EMISSION = glow * awake;
}
