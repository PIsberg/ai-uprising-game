// A robot seen as heat through a wall (ThermalScope). Drawn only where the world
// stands in front of it, so what is in plain sight keeps its own look, and never
// over the gun in the player's hands.
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
instance uniform float heat = 0.0; // 0 in the cone .. 1 under the crosshair
instance uniform float shown = 0.0; // fades in and out

void fragment() {
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_texture, SCREEN_UV).r, 1.0);
	float world = -behind.z / behind.w;
	float here = -VERTEX.z;
	if (world > here - 0.25 || world < 1.6) {
		discard;
	}
	float rim = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	// White-hot in the middle of the body, through orange, to violet at its edge.
	vec3 cold = vec3(0.16, 0.02, 0.32);
	vec3 warm = vec3(0.62, 0.08, 0.02);
	vec3 hot = vec3(1.0, 0.55, 0.1);
	vec3 col = mix(mix(warm, hot, heat), warm, smoothstep(0.1, 0.5, rim));
	col = mix(col, cold, smoothstep(0.45, 0.95, rim));
	float scan = 0.82 + 0.18 * step(0.5, fract(FRAGCOORD.y / 5.0 - TIME * 1.5));
	ALBEDO = col * scan;
	ALPHA = shown * mix(0.6, 0.9, heat);
}
