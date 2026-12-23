// Chevrons climbing towards a grapple pad's lip (GrappleMark). On the pad's sides
// they are arrows; on the thin cords below it only their tips show, as beads.
// UV2.y is metres up, UV2.x metres from the middle.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

uniform vec4 color : source_color = vec4(0.35, 0.9, 1.0, 1.0);
uniform float power = 1.0; // 0 off .. 1 calling .. 2 the hook reaches
uniform float climb = 0.0; // metres the pattern has climbed

void fragment() {
	float p = fract((UV2.y + abs(UV2.x) * 0.8 - climb) / 1.4);
	float arrow = smoothstep(0.62, 0.72, p) * (1.0 - smoothstep(0.92, 1.0, p));
	ALBEDO = color.rgb * (0.6 + arrow * 2.0) * power;
	ALPHA = clamp((0.05 + arrow * 0.75) * min(power, 1.0), 0.0, 1.0);
}
