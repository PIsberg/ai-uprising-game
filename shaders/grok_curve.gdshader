shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The plot over a GROKKING elite (GrokCurve): what it knows by heart goes up at once, what it
// understands lies on the floor for the whole run and then does not.

uniform float run : hint_range(0.0, 1.0) = 0.0;   // how far both curves are drawn
uniform float got : hint_range(0.0, 1.0) = 0.0;   // how far the second one has gone up

const vec3 BY_HEART = vec3(1.0, 0.72, 0.15);
const vec3 PALE = vec3(0.85, 0.92, 1.0);
const vec3 RED = vec3(1.0, 0.16, 0.1);
const float JUMP = 0.8;   // where on the plot it happens

void vertex() {
	// Faces whoever looks, upright.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

float wobble(float x) {
	return 0.018 * sin(x * 61.0) + 0.012 * sin(x * 147.0 + 1.3);
}

float heart(float x) {
	return 0.06 + 0.86 * (1.0 - exp(-x * 22.0)) + 0.4 * wobble(x);
}

float test(float x) {
	return 0.09 + wobble(x) + got * 0.82 * smoothstep(JUMP, JUMP + 0.09, x);
}

// Ink of a line of the function's value y at x, as wide on a slope as on the flat.
float line(float y, float at, float steep) {
	return 1.0 - smoothstep(0.022, 0.045, abs(y - at) / sqrt(1.0 + steep * steep * 0.3));
}

void fragment() {
	vec2 p = vec2(UV.x, 1.0 - UV.y);
	vec2 q = (p - vec2(0.08, 0.1)) / vec2(0.86, 0.82);
	float end = run * JUMP + got * (1.0 - JUMP);
	float e = 0.004;
	vec3 c = vec3(0.02, 0.03, 0.05);
	float a = 0.78;
	float axes = max(step(abs(q.x), 0.012) * step(-0.02, q.y) * step(q.y, 1.0), step(abs(q.y), 0.02) * step(-0.01, q.x) * step(q.x, 1.0));
	c = mix(c, PALE * 0.6, axes);
	if (q.x > 0.0 && q.x < end) {
		float h = line(q.y, heart(q.x), (heart(q.x + e) - heart(q.x - e)) / (2.0 * e));
		float t = line(q.y, test(q.x), (test(q.x + e) - test(q.x - e)) / (2.0 * e));
		c = mix(c, BY_HEART * 1.3, h);
		c = mix(c, mix(PALE, RED, got) * 1.6, t);
		a = max(a, max(h, t));
	}
	// The head of the second curve, so that the run is seen to go on.
	float head = 1.0 - smoothstep(0.03, 0.06, length((q - vec2(end, test(end))) * vec2(1.85, 1.0)));
	c = mix(c, mix(PALE, RED, max(got, smoothstep(0.75, 1.0, run))) * 2.0, head);
	ALBEDO = c;
	ALPHA = max(a, max(axes, head)) * step(abs(p.x - 0.5), 0.495) * step(abs(p.y - 0.5), 0.49);
}
