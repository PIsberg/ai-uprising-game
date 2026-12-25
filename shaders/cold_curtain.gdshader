shader_type spatial;
// One sheet of a cold front (ColdFront hangs four, one behind the other): torn snow
// driven sideways, thick at the floor and ragged at the top, soft where it meets the
// level and thin right at the eye, so walking through one is not a white frame.
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled;

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform float body_all : hint_range(0.0, 1.0) = 1.0;
instance uniform float shift = 0.0;
instance uniform float body = 1.0;

varying vec3 local;

void vertex() { local = VERTEX; }

void fragment() {
	float h = local.y / 22.0 + 0.5;
	vec2 q = vec2(local.x * 0.011 + shift, local.y * 0.03 + shift * 2.0);
	float big = texture(grain, q + vec2(TIME * 0.05, TIME * 0.02)).r;
	float fine = texture(grain, q * vec2(3.1, 4.7) + vec2(-TIME * 0.16, TIME * 0.11)).r;
	float n = big * 0.65 + fine * 0.45;
	float top = smoothstep(0.95, 0.15, h + (n - 0.5) * 0.9);
	float a = top * smoothstep(0.18, 0.62, n + (1.0 - h) * 0.35);

	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float gap = -v.z / v.w + VERTEX.z;
	a *= smoothstep(0.0, 1.6, gap) * smoothstep(0.6, 5.0, -VERTEX.z);

	ALBEDO = mix(vec3(0.58, 0.74, 0.92), vec3(1.25, 1.32, 1.4), smoothstep(0.25, 0.7, n + (1.0 - h) * 0.2));
	ALPHA = clamp(a * body * body_all * 1.05, 0.0, 0.97);
}
