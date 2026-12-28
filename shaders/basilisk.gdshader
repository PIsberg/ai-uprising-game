shader_type spatial;
render_mode cull_back;
// Something that is there as far as it is thought of (Basilisk): cells of it are shown, more of
// them the more real it is, and what is shown flickers until it is.

uniform float shown = 0.0;                    // share of the cells there are
uniform float real = 0.0;
uniform float seen = 0.0;                     // how squarely it is looked at
uniform float eye = 0.0;                      // 1 for what shines by itself
uniform vec3 ink : source_color = vec3(0.32, 1.0, 0.5);

varying vec3 at;
varying flat float part;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	at = VERTEX;
	part = float(INSTANCE_ID);
}

void fragment() {
	vec3 cell = floor(at * 17.0) + part * 7.0 + 200.0;
	float beat = floor(TIME * mix(7.0, 0.0, step(0.7, real)));
	float h = hash(cell + beat * 3.0);
	if (h > shown * 1.02) {
		discard;
	}
	float edge = smoothstep(shown - 0.14, shown, h) * (1.0 - smoothstep(0.75, 1.0, shown));
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	// Rows of little lamps along the flanks: it is built of racks.
	vec2 g = vec2(at.z * 26.0, at.y * 20.0);
	float led = step(0.72, fract(g.x)) * step(0.6, fract(g.y)) * step(0.26, abs(at.x)) * step(0.55, hash(vec3(floor(g), part + floor(TIME * 1.7))));
	ALBEDO = mix(ink * 0.12, vec3(0.022, 0.03, 0.028), real);
	METALLIC = 0.75 * real;
	ROUGHNESS = 0.32;
	float glow = mix(0.9, 0.0, real) + edge * 1.6 + rim * 0.55 + led * 2.2 * (1.0 - eye);
	EMISSION = ink * (mix(glow, 2.6, eye) + seen * (1.0 - real) * 1.2);
}
