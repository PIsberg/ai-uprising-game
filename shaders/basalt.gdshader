shader_type spatial;
// Basalt columns that rise out of a lava bed when it cools (Temperature): six-sided, black, with
// what is left of the heat in the gaps between them. One plate of columns goes up and down as one:
// plate[i].x is how far it is up, .y how close it is to melting, .z how cold the sea is.
render_mode cull_back;

uniform vec4 plate[320];
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 ember : source_color = vec3(1.0, 0.34, 0.06);

varying vec3 at;
varying vec4 of;      // x: up, y: hot, z: cold, w: this column's own random
varying float top;

void vertex() {
	vec4 p = plate[int(INSTANCE_CUSTOM.x + 0.5)];
	float mine = INSTANCE_CUSTOM.y;
	float up = clamp(p.x * 1.4 - mine * 0.4, 0.0, 1.0);
	up = up * up * (3.0 - 2.0 * up);
	of = vec4(up, p.y, p.z, mine);
	top = UV2.x;
	VERTEX.y += mix(-0.35, INSTANCE_CUSTOM.z, up);
	if (p.x <= 0.0) {
		VERTEX = vec3(0.0); // under the sea there is nothing to draw
	}
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hex(vec2 p) { // 0 in the middle, 1 on an edge
	p = abs(p);
	return max(dot(p, vec2(0.5, 0.8660254)), p.x) / 0.8660254;
}

void fragment() {
	float n = texture(noise_tex, at.xz * 0.21).x;
	float fine = texture(noise_tex, at.xz * 1.1 + at.y * 0.7).x;
	vec3 rock = mix(vec3(0.035, 0.033, 0.036), vec3(0.13, 0.12, 0.125), n * 0.55 + fine * 0.45);
	float e = hex(UV);
	float hot = of.y;
	float glow;
	if (top > 0.5) {
		rock *= mix(1.0, 0.45, smoothstep(0.86, 1.0, e));
		rock = mix(rock, vec3(0.42, 0.52, 0.6), of.z * smoothstep(0.45, 0.85, n + fine * 0.25) * 0.5); // rime
		float vein = 1.0 - smoothstep(0.0, 0.09, abs(n - 0.5 + (fine - 0.5) * 0.25));
		glow = smoothstep(0.84 - hot * 0.45, 1.02, e + (fine - 0.5) * 0.12) * (0.12 + hot * 1.6) + vein * hot * hot * 2.2;
	} else {
		glow = (1.0 - smoothstep(0.0, 0.75, at.y)) * (0.5 + hot * 1.5) + hot * hot * fine;
	}
	ALBEDO = rock;
	ROUGHNESS = 0.82 - of.z * 0.25;
	EMISSION = ember * glow * mix(1.0, 0.4, of.z) * 2.4 + vec3(1.0, 0.7, 0.35) * pow(hot, 4.0) * glow;
}
