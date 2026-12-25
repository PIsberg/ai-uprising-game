shader_type spatial;
// The 03:14 order on its way over the floor from a loudspeaker (DayShift): rings of sound
// behind one bright front, and the edge of what the loudspeaker reaches.
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, blend_add;

uniform vec4 col : source_color = vec4(1.0, 0.16, 0.08, 1.0);
uniform float reach = 15.0;        // m, half the size of the plane
uniform float front = 0.0;         // m the order has come
uniform float edge : hint_range(0.0, 1.0) = 0.0; // how plainly the reach is shown
uniform float fade : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float r = length(UV * 2.0 - 1.0) * reach;
	float behind = front - r;
	float lead = smoothstep(0.5, 0.0, abs(behind));
	float train = step(0.0, behind) * exp(-behind * 0.45) * (0.5 + 0.5 * cos(behind * 5.0));
	float a = atan(UV.y - 0.5, UV.x - 0.5);
	float dash = smoothstep(0.2, 0.3, abs(fract(a * 9.549 + TIME * 0.4) - 0.5));
	float rim = smoothstep(0.16, 0.04, abs(r - reach + 0.2)) * dash * edge;
	float inside = step(r, reach);
	ALBEDO = col.rgb;
	ALPHA = clamp((lead * 0.95 + train * 0.4) * step(0.01, front) + rim * 0.8, 0.0, 1.0) * inside * fade;
}
