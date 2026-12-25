shader_type spatial;
// The OVERSEER's world model (WorldModel): walls, decks and towers of the level at 1 to 22, dark
// card with a drawn edge. `lost` is a model nobody believes any more: it tears and goes red.
render_mode cull_back;

uniform vec4 line : source_color = vec4(0.35, 0.8, 1.0, 1.0);
uniform vec4 card : source_color = vec4(0.09, 0.12, 0.17, 1.0);
uniform float lost : hint_range(0.0, 1.0) = 0.0;
uniform float grid = 0.0; // m between the lines of the ground plate; 0 is a block, with edges
uniform float height = 0.92; // of the board: what stands higher over it is lighter

varying vec3 at; // in metres, from the middle of the block
varying vec3 half_size;
varying vec3 face;
varying float up;

float hash(float n) {
	return fract(sin(n * 91.7) * 4375.5);
}

void vertex() {
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	half_size = s * 0.5;
	at = VERTEX * s;
	face = NORMAL;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = w.y;
	float slice = floor(w.y * 40.0) + floor(TIME * 12.0) * 7.0;
	VERTEX.x += lost * (hash(slice) - 0.5) * 0.16 * step(0.55, hash(slice + 3.0)) / max(s.x, 0.001);
}

void fragment() {
	float edge = 0.0;
	if (grid > 0.0) {
		vec2 g = abs(fract(at.xz / grid + 0.5) - 0.5) * grid;
		edge = smoothstep(0.004, 0.0015, min(g.x, g.y)) * 0.35;
	} else {
		vec3 d = half_size - abs(at);
		// The two axes that lie in this face: how near is the rim of it.
		vec3 a = abs(face);
		float m = a.x > 0.5 ? min(d.y, d.z) : (a.y > 0.5 ? min(d.x, d.z) : min(d.x, d.y));
		edge = smoothstep(0.007, 0.003, m);
	}
	vec3 l = mix(line.rgb, vec3(1.0, 0.18, 0.12), lost);
	float flick = 1.0 - lost * 0.6 * step(0.5, hash(floor(TIME * 9.0)));
	ALBEDO = card.rgb * (1.0 + 2.2 * clamp((up - height) * 2.0, 0.0, 1.0));
	ROUGHNESS = 0.85;
	EMISSION = l * edge * 0.9 * flick;
}
