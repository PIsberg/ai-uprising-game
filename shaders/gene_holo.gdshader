shader_type spatial;
// A parent of the next wave (GeneShow): the robot itself as light, its shape read off the
// normals so that a spider still looks like a spider. `gone` eats it from the top down.
render_mode unshaded, cull_back, shadows_disabled, blend_add, depth_draw_always;

uniform vec4 col : source_color = vec4(0.45, 0.85, 1.0, 1.0);
uniform float gone : hint_range(0.0, 1.0) = 0.0;
uniform float foot = 2.0; // world height of its feet
uniform float tall = 2.6;

varying float y;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() { y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }

void fragment() {
	float up = clamp((y - foot) / tall, 0.0, 1.0);
	vec3 n = normalize(NORMAL);
	float rim = 1.0 - clamp(dot(n, normalize(VIEW)), 0.0, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz;
	float lit = 0.22 + 0.4 * clamp(dot(world, normalize(vec3(0.4, 0.8, 0.45))), 0.0, 1.0);
	float scan = 0.78 + 0.22 * sin(y * 70.0 - TIME * 5.0);
	float edge = 1.0 - gone * 1.15 + hash(floor(FRAGCOORD.xy * 0.25)) * 0.15;
	if (up > edge && gone > 0.0) discard;
	float burn = gone > 0.0 ? smoothstep(0.12, 0.0, edge - up) : 0.0;
	ALBEDO = mix(col.rgb, vec3(1.0, 0.75, 0.4), burn) * (lit + rim * rim * 0.9 + burn * 2.0) * scan;
	ALPHA = 1.0;
}
