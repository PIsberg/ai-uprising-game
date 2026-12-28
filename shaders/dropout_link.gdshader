shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;
// A line between two robots that are on (Dropout): something runs along it, and it lights up
// when what hurt the one goes on to the other. INSTANCE_CUSTOM: its length, how lit it is.

uniform vec3 ink : source_color = vec3(0.35, 0.95, 1.0);
uniform vec3 hot : source_color = vec3(1.0, 0.5, 0.2);

varying vec3 at;

void vertex() {
	at = vec3((VERTEX.z + 0.5) * INSTANCE_CUSTOM.x, INSTANCE_CUSTOM.y, 0.0);
	VERTEX.xy *= 1.0 + 2.2 * INSTANCE_CUSTOM.y;
}

void fragment() {
	float run = smoothstep(0.82, 1.0, fract(at.x * 0.45 - TIME * 1.3));
	ALBEDO = mix(ink * (0.22 + run * 1.3), hot * 2.4, at.y);
}
