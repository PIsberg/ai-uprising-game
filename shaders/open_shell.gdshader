shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never;
// Light at the edges of something, over whatever it is made of (AdamBoss: open or shut).
uniform vec3 tint : source_color = vec3(1.0, 0.34, 0.12);
uniform float strength = 0.3;

void fragment() {
	float edge = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	ALBEDO = tint * strength * (0.12 + 1.6 * edge * edge * edge);
}
