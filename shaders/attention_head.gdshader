shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
// The Attention Head (AttentionHead): a stone eyelid the size of a moon, and what is
// behind it. It looks along its own -Z.

uniform float open : hint_range(0.0, 1.0) = 0.0;
uniform float looking : hint_range(0.0, 1.0) = 0.0;
uniform float focus : hint_range(0.0, 1.0) = 0.0;  // somebody is moving
uniform vec2 gaze = vec2(0.0);
varying vec3 n;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.1 + 7.0) * 0.28 + noise(p * 4.3 + 3.0) * 0.17;
}
void vertex() {
	n = normalize(VERTEX);
}
void fragment() {
	vec3 d = normalize(n);
	// -Z looks at the level, and seen from there +X is on the left.
	vec2 p = vec2(-d.x, d.y);
	float front = step(d.z, 0.0);
	float slot = max(0.0, 1.0 - p.x * p.x / 0.8);
	float edge = open * 0.6 * slot;
	float v = abs(p.y);
	// The lid: ridges that follow the slit, veins where they part.
	float ridge = fbm(vec2(p.x * 5.0, (v - edge) * 13.0 + p.x * p.x * 3.0));
	vec3 lid = mix(vec3(0.035, 0.028, 0.06), vec3(0.17, 0.13, 0.25), ridge);
	float round_ = clamp(-d.z, 0.0, 1.0);
	lid *= 0.35 + 0.9 * round_;
	float vein = 1.0 - smoothstep(0.0, 0.055, abs(fbm(p * 6.0 + 11.0) - 0.5));
	lid += vec3(0.12, 0.65, 0.35) * vein * (0.1 + 0.5 * open) * round_;
	float rim = exp(-max(0.0, v - edge) * 26.0) * slot;
	lid += vec3(0.75, 0.6, 1.0) * rim * (0.35 + 2.2 * open);
	lid += vec3(0.3, 0.22, 0.5) * pow(1.0 - round_, 3.0) * 0.5;
	// The eye.
	vec2 e = p - gaze;
	float r = length(e);
	float a = atan(e.y, e.x);
	float threads = noise(vec2(a * 14.0, r * 7.0 - TIME * 0.5)) * 0.6 + noise(vec2(a * 34.0, r * 3.0)) * 0.4;
	vec3 white = mix(vec3(0.42, 0.36, 0.62), vec3(0.1, 0.05, 0.2), smoothstep(0.38, 0.95, r)) * (0.7 + 0.5 * threads);
	float iris = 1.0 - smoothstep(0.37, 0.4, r);
	vec3 col = mix(vec3(0.15, 0.9, 0.45), vec3(0.62, 0.35, 1.0), smoothstep(0.12, 0.36, r)) * (0.35 + 1.5 * threads * threads);
	// Eight heads: the ring round the pupil is in eight parts, each looking for itself.
	float part = floor((a + PI) / TAU * 8.0);
	float gap = smoothstep(0.42, 0.47, abs(fract((a + PI) / TAU * 8.0) - 0.5));
	float ring = (1.0 - smoothstep(0.012, 0.03, abs(r - 0.24))) * (1.0 - gap);
	col += vec3(1.0, 0.95, 0.85) * ring * (0.6 + 1.6 * step(0.55, fract(hash(vec2(part, 3.0)) + TIME * 0.7)) * looking);
	col += vec3(1.0, 0.85, 1.0) * (1.0 - smoothstep(0.0, 0.035, abs(r - 0.38))) * 0.5;
	// A slit that draws in on what moves.
	float slit = length(vec2(e.x * mix(2.6, 4.6, focus), e.y * 0.8));
	float pupil = smoothstep(0.125, 0.16, slit);
	col = mix(vec3(0.0), col, pupil);
	col += vec3(1.0, 0.3, 0.2) * (1.0 - smoothstep(0.0, 0.05, abs(slit - 0.15))) * focus * 2.0;
	vec3 ball = mix(white, col, iris) * (0.5 + 0.5 * looking);
	ball *= smoothstep(0.0, 0.12, edge - v) * 0.8 + 0.2; // in the lids' shade
	float seen = front * step(v, edge);
	ALBEDO = mix(lid, ball, seen);
}
