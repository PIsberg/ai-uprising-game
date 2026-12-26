shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// What there is before anything has been made of it (ForgetfulWorld): slow blots of the four
// colours an image model thinks in, with fine static on them. The sea round the Construct, and
// with `tint` the skin in its gates.

uniform float clock = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.0); // a: how much of it
uniform float glow = 1.0;
uniform bool upright = false;
uniform float flash = 1.0; // the player's setting for flashes: how much the static flickers, at 0 it stands still

varying vec3 at;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float blot(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = upright ? at.xy * 2.0 : at.xz;
	vec2 big = floor(p * 1.5) / 1.5;
	vec2 fine = floor(p * 8.0);
	float a = blot(vec3(big * 0.33, clock * 0.22));
	float b = blot(vec3(big * 0.27 + 40.0, clock * 0.18));
	vec3 c = mix(vec3(0.42, 0.13, 0.33), vec3(0.08, 0.34, 0.38), smoothstep(0.3, 0.7, a));
	c = mix(c, vec3(0.62, 0.4, 0.12), smoothstep(0.58, 0.8, b));
	c = mix(c, vec3(0.12, 0.13, 0.3), smoothstep(0.42, 0.2, b));
	float far = smoothstep(0.4, 1.4, max(fwidth(p.x), fwidth(p.y)) * 8.0);
	float grain = mix(hash(vec3(fine, 0.0)), hash(vec3(fine, step(0.001, flash) * floor(clock * 7.0))), flash) - 0.5;
	c *= 1.0 + grain * 0.9 * (1.0 - far);
	c = mix(c, tint.rgb * (0.55 + 0.9 * a + grain * 0.3), tint.a);
	ALBEDO = c * glow;
}
