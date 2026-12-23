// The hand of light a SHOVE sends out (PalmGhost): only its outline is lit, so
// the robots it is throwing stay in sight through it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_back;

uniform vec4 color : source_color = vec4(0.3, 0.8, 1.0, 1.0);
uniform float power = 1.0;

void fragment() {
	float rim = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float line = pow(rim, 3.0);
	ALBEDO = color.rgb * (0.5 + 1.6 * line);
	ALPHA = clamp((0.07 + line * 0.95) * power, 0.0, 1.0);
}
