shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
// Sand something is digging under (DeepLearner): a hump that travels, a broken wake
// behind it (+Z), and the level's own sand on both, so its edge is not seen.

uniform float rise : hint_range(0.0, 1.0) = 0.0;
uniform float shaking = 0.0;
// Where it will come up: x, z, radius, and how much of the warning has gone (0..1).
// The mound covers the ring on the floor, so it wears the ring itself.
uniform vec4 strike = vec4(0.0);
uniform vec4 tint : source_color = vec4(0.98, 0.78, 0.5, 1.0);
uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap_anisotropic, hint_default_white;
uniform float tile = 0.28;
varying float high;
varying vec3 world;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float lumps(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float height(vec2 l, vec2 w) {
	// The hump is rounder ahead than behind.
	float z = l.y > 0.0 ? l.y * 0.55 : l.y;
	float d = length(vec2(l.x, z));
	float h = exp(-d * d * 0.2) * 1.75;
	float wake = exp(-l.x * l.x * 0.45) * smoothstep(0.0, 2.0, l.y) * (1.0 - smoothstep(3.0, 15.0, l.y));
	h += wake * 0.6;
	h *= 0.62 + 0.76 * lumps(w * 1.7);
	h += shaking * exp(-d * d * 0.1) * 0.22 * lumps(w * 3.1 + floor(TIME * 22.0) * 7.3);
	return h * rise;
}
void vertex() {
	vec2 l = VERTEX.xz;
	mat3 m = mat3(MODEL_MATRIX);
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec2 ex = (m * vec3(0.2, 0.0, 0.0)).xz;
	vec2 ez = (m * vec3(0.0, 0.0, 0.2)).xz;
	high = height(l, w);
	float hx = height(l + vec2(0.2, 0.0), w + ex);
	float hz = height(l + vec2(0.0, 0.2), w + ez);
	VERTEX.y += high;
	NORMAL = normalize(vec3(high - hx, 0.2, high - hz));
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	if (high < 0.03) {
		discard;
	}
	vec3 g = texture(grain, world.xz * tile).rgb;
	// Freshly turned: damper on top, and it thins out into the sand round it.
	float turned = smoothstep(0.05, 0.6, high);
	ALBEDO = tint.rgb * g * mix(1.0, 0.62, turned);
	ROUGHNESS = 1.0;
	if (shaking > 0.0) {
		float r = distance(world.xz, strike.xy);
		float rim = 1.0 - smoothstep(0.1, 0.34, abs(r - strike.z));
		float run = 1.0 - smoothstep(0.08, 0.3, abs(r - strike.z * strike.w));
		EMISSION = vec3(1.0, 0.2, 0.09) * (rim * 1.7 + run * 1.1 + (1.0 - step(strike.z, r)) * 0.5 * strike.w);
	}
}
