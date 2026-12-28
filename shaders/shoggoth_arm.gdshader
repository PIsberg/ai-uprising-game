shader_type spatial;
render_mode cull_back;
// One cable of the SHOGGOTH (EnemyShoggoth). UV.x goes round it, UV.y along it; where it lies is
// worked out here, so the mesh under it only shows it at rest. -Z is away from the heap.

uniform float phase = 0.0;
uniform float reach = 1.3;                   // m past the heap when it lies about
uniform float length = 11.0;                 // m, when it has come down
uniform float raise = 0.0;                   // 0 .. 1, up in the air
uniform float slam = 0.0;                    // 0 .. 1, flat on the floor
uniform float melt = 0.0;

vec3 place(float t) {
	vec3 lies = vec3(0.45 * sin(t * 4.5 + TIME * 1.1 + phase) * t,
			mix(0.75 * (1.0 - melt), 0.06, smoothstep(0.0, 0.6, t)) + 0.3 * (0.5 + 0.5 * sin(t * 6.0 - TIME * 1.7 + phase)) * t * (1.0 - melt),
			-(0.6 + reach * t));
	vec3 up = vec3(0.3 * sin(t * 7.0 + TIME * 7.0 + phase) * t, 1.2 + 3.1 * t, -(0.5 + 0.9 * sin(t * 2.6)));
	vec3 flat_out = vec3(0.12 * sin(t * 16.0 + phase) * slam * (1.0 - t), 0.16 + 0.5 * (1.0 - t) * (1.0 - t), -(0.5 + (length - 0.5) * t));
	return mix(mix(lies, up, raise), flat_out, slam);
}

varying float along;

void vertex() {
	along = UV.y;
	float t = UV.y;
	float r = mix(0.2, 0.04, t) * (1.0 - 0.5 * melt) * (1.0 + 0.12 * sin(t * 60.0));
	vec3 p = place(t);
	vec3 way = normalize(place(t + 0.02) - place(t - 0.02));
	vec3 side = normalize(cross(way, vec3(0.03, 1.0, 0.02)));
	vec3 up = cross(side, way);
	float a = UV.x * TAU;
	vec3 n = side * cos(a) + up * sin(a);
	VERTEX = vec3(p.x, max(p.y, r), p.z) + n * r;
	NORMAL = n;
}

void fragment() {
	float ring = 0.5 + 0.5 * sin(along * 190.0);
	ALBEDO = mix(vec3(0.006, 0.008, 0.008), vec3(0.05, 0.062, 0.055), ring);
	METALLIC = 0.35;
	ROUGHNESS = 0.4;
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float tip = smoothstep(0.9, 0.97, along);
	EMISSION = vec3(0.62, 1.0, 0.25) * (edge * (0.05 + 0.3 * max(raise, slam)) + tip * (0.25 + 2.5 * max(raise, slam)));
}
