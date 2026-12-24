shader_type spatial;
// The ice over a frozen robot (IceShell), laid over its own materials: it closes from
// patches (`cover`), whitens at the rim, and its veins light up as it cracks.
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform float cover : hint_range(0.0, 1.0) = 0.0;
uniform float crack : hint_range(0.0, 1.0) = 0.0;
uniform float hit : hint_range(0.0, 1.0) = 0.0;

varying vec3 w;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	float s = max(length(MODEL_MATRIX[0].xyz), 0.0001);
	VERTEX += NORMAL * 0.02 * cover / s;
	w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float patchy = noise(w * 2.3);
	float on = smoothstep(patchy - 0.12, patchy + 0.08, cover * 1.15);
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	float vein = pow(1.0 - abs(2.0 * noise(w * 6.5) - 1.0), 14.0);
	ALBEDO = mix(vec3(0.55, 0.80, 0.97), vec3(0.95, 0.99, 1.0), clamp(fres + vein * 0.7, 0.0, 1.0));
	ROUGHNESS = 0.08;
	SPECULAR = 0.7;
	EMISSION = vec3(0.35, 0.68, 1.0) * (0.10 + 0.35 * fres + vein * (0.2 + 2.2 * crack) + hit * 0.9);
	ALPHA = on * clamp(0.50 + 0.38 * fres + 0.35 * vein, 0.0, 0.96);
}
