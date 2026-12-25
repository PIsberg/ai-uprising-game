shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// A shot round a corner (BentTrace): UV.x is metres down its way, UV.y across it.

uniform vec3 tint : source_color = vec3(1.0, 0.8, 0.5);
uniform float head = 0.0;
uniform float fade = 1.0;

void fragment() {
	float across = abs(UV.y - 0.5) * 2.0;
	float gone = head - UV.x;
	if (gone < 0.0) {
		discard;
	}
	float hot = exp(-gone * 0.55);
	float core = 1.0 - smoothstep(0.0, 0.3, across);
	float halo = pow(1.0 - across, 2.0);
	ALBEDO = mix(tint, vec3(1.0), core * 0.7) * (1.0 + 2.5 * hot);
	ALPHA = clamp((core + halo * 0.5) * (0.35 + hot) * fade, 0.0, 1.0);
}
