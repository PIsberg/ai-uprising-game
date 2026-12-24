shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, shadows_disabled, unshaded;
// What stands here in the OTHER time (TimeSlip): the outline of its box and a faint
// scan crawling over it, so a route can be read before you slip into it.

uniform vec3 tint : source_color = vec3(0.45, 0.95, 1.0);
uniform vec3 box_size = vec3(1.0);
uniform float strength : hint_range(0.0, 2.0) = 0.5;

varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	// Metres to the nearest box edge: the second smallest of the face distances.
	vec3 f = box_size * 0.5 - abs(local);
	float lo = min(f.x, min(f.y, f.z));
	float hi = max(f.x, max(f.y, f.z));
	float mid = f.x + f.y + f.z - lo - hi;
	float line = 1.0 - smoothstep(0.02, 0.09, mid);
	float scan = pow(0.5 + 0.5 * sin(local.y * 9.0 - TIME * 2.2), 18.0);
	float near = 1.0 - smoothstep(14.0, 34.0, length(VERTEX));
	float a = (line + scan * 0.10 + 0.012) * strength * near;
	ALBEDO = tint * a;
}
