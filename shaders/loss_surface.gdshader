shader_type spatial;
// The Loss Landscape: dark ground, and the lines of equal loss on it. They are coloured by
// height, and light runs down over them, so that downhill can be seen from anywhere.
uniform float top = 62.0;
uniform sampler2D ramp : source_color, repeat_disable;

varying vec3 at;
varying vec3 up;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL;
}

// A line at every `every` metres of height, `wide` metres broad on the ground.
float line(float h, float every, float slope, float wide, float px) {
	float d = abs(fract(h / every - 0.5) - 0.5) * every;
	float half_w = max(wide * slope, px * 0.8);
	return (1.0 - smoothstep(half_w * 0.6, half_w * 1.3, d)) * smoothstep(0.015, 0.07, slope);
}

void fragment() {
	vec3 n = normalize(up);
	float slope = length(n.xz) / max(n.y, 0.05);
	float px = fwidth(at.y);
	vec3 c = texture(ramp, vec2(clamp(at.y / top, 0.0, 1.0), 0.5)).rgb;
	float big = line(at.y, 5.0, slope, 0.13, px);
	float small = line(at.y, 1.0, slope, 0.045, px) * (1.0 - smoothstep(0.12, 0.4, px));
	vec2 g = abs(fract(at.xz / 10.0 - 0.5) - 0.5) * 10.0;
	vec2 gw = fwidth(at.xz) * 0.9 + 0.02;
	float grid = max(1.0 - smoothstep(gw.x * 0.5, gw.x, g.x), 1.0 - smoothstep(gw.y * 0.5, gw.y, g.y));
	float run = pow(0.5 + 0.5 * sin(at.y * 0.42 + TIME * 2.2), 10.0) * smoothstep(0.03, 0.2, slope);
	ALBEDO = mix(vec3(0.018, 0.02, 0.035), c * 0.16, 0.55);
	ROUGHNESS = 0.72;
	METALLIC = 0.0;
	SPECULAR = 0.2;
	EMISSION = c * (big * (1.1 + run * 2.2) + small * (0.32 + run * 0.7) + grid * 0.09 + run * 0.035);
}
