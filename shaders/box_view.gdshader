shader_type canvas_item;
// The world out of the slot of a cardboard box (Masquerade): corrugated card round the edge of
// the picture, torn a little, dark on the inside, with a strip of tape across one corner.
uniform vec3 card : source_color = vec3(0.36, 0.24, 0.13);
uniform vec2 edge = vec2(0.045, 0.05); // share of the picture's height the card takes, sides and top

float hash(vec2 p) { // whole numbers: a sine's last digits differ from one cell to the next, and the edge jumps
	uvec2 q = uvec2(ivec2(p) + 4096) * uvec2(1597334673u, 3812015801u);
	return float((q.x ^ q.y) * 1597334673u) / 4294967295.0;
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	float wide = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 p = vec2(UV.x * wide, UV.y); // one unit is the height of the picture
	vec2 mid = vec2(wide, 1.0) * 0.5;
	float tear = (noise(p * 34.0) - 0.5) * 0.008 + (noise(p * 7.0) - 0.5) * 0.014;
	vec2 q = abs(p - mid) - (mid - edge - vec2(0.05));
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - 0.05 + tear; // over 0: card
	float px = SCREEN_PIXEL_SIZE.y;
	float solid = smoothstep(-px, px * 1.5, d);
	float shade = smoothstep(-0.05, 0.0, d) * 0.45; // and its shadow on what lies behind
	float ribs = 0.5 + 0.5 * sin(p.x * 520.0);
	float cut = 1.0 - smoothstep(0.0, 0.007, d); // the cut shows the lighter core, with its waves
	vec3 c = card * (0.5 + 0.18 * noise(p * vec2(60.0, 9.0)) + 0.05 * ribs) * (1.0 - smoothstep(0.0, 0.12, d) * 0.55);
	c = mix(c, vec3(0.72, 0.55, 0.36) * (0.65 + 0.35 * ribs), cut * 0.75);
	COLOR = vec4(c * solid, max(solid, shade));
}
