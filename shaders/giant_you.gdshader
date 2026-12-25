shader_type spatial;
// Whoever leans over the OVERSEER's table, 40 m tall over the horizon (WorldModel): light with
// a rim to it, in lines. The haze does not swallow it, or nobody would know why the sky is green.
render_mode unshaded, cull_back, shadows_disabled, blend_mix, depth_draw_opaque, fog_disabled;

uniform vec3 col : source_color = vec3(0.4, 1.0, 0.5);
uniform float alpha : hint_range(0.0, 1.0) = 0.0;

varying float up;

void vertex() {
	up = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.0);
	float lines = 0.88 + 0.12 * sin(up * 9.0 - TIME * 5.0);
	float band = smoothstep(0.92, 1.0, fract(up * 0.02 - TIME * 0.25));
	ALBEDO = col * (0.35 + 1.3 * rim + 0.8 * band) * lines;
	// Not in the face of whoever stands in it.
	float near = smoothstep(4.0, 14.0, length(VERTEX));
	ALPHA = alpha * near * clamp(0.38 + 0.6 * rim + 0.3 * band, 0.0, 1.0);
}
