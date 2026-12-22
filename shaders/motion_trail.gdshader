shader_type spatial;
render_mode blend_add, depth_draw_never, unshaded, cull_disabled, shadows_disabled, fog_disabled;
// The ribbon MotionTrail (scripts/fx/motion_trail.gd) draws. Trail3D's own
// materials clamp at 1.0 (its vertex colours are 8 bit), which the glow pass
// never picks up; this one multiplies them by `energy`.
uniform float energy = 2.6;
uniform float core = 0.25; // how far a white-hot middle reaches across the ribbon
uniform float near_fade = 2.2; // m from the camera at which it is at full strength

void vertex() {
	// Trail3D's billboarding: CUSTOM0 is the ribbon's tangent and half width.
	// It is zero on a ribbon that keeps its own plane (a blade's).
	if (dot(CUSTOM0.xyz, CUSTOM0.xyz) > 0.0) {
		vec3 eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		VERTEX += CUSTOM0.w * normalize(cross(VERTEX - eye, CUSTOM0.xyz));
	}
}

void fragment() {
	float across = 1.0 - abs(UV.y * 2.0 - 1.0); // 0 at the edges, 1 along the middle
	float hot = smoothstep(1.0 - core, 1.0, across);
	ALBEDO = mix(COLOR.rgb, vec3(1.0), hot * 0.35 * COLOR.a) * energy;
	// A round that reaches the player would pull its ribbon across the whole view.
	float near = smoothstep(0.3, near_fade, length(VERTEX));
	ALPHA = COLOR.a * smoothstep(0.0, 0.55, across) * near;
}
