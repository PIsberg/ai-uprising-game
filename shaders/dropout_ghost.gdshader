shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_opaque, shadows_disabled;
// A robot that is switched off (Dropout): its outline, and what is left inside of it in rows.

uniform vec3 ink : source_color = vec3(0.55, 0.66, 0.78);

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float row = step(0.82, fract(FRAGCOORD.y * 0.11));
	ALBEDO = ink;
	ALPHA = clamp(0.05 + rim * 0.75 + row * 0.12, 0.0, 0.9);
}
