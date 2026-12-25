shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// The selection of an image editor, turned to whoever looks (SelectionFrame): dashes that march
// round a square with a handle at each corner, and inside it noise that thickens.

uniform float size = 2.8;          // m across
uniform vec4 tint : source_color = vec4(1.0);
uniform float noise = 0.0;         // 0 none, 1 nothing else to be seen
uniform float ants = 1.0;
uniform float close_in = 0.0;      // 1: the frame is still coming in from outside

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	mat4 turned = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float grow = length(MODEL_MATRIX[0].xyz) * (1.0 + close_in * 0.8);
	MODELVIEW_MATRIX = turned * mat4(vec4(grow, 0, 0, 0), vec4(0, grow, 0, 0), vec4(0, 0, grow, 0), vec4(0, 0, 0, 1));
}

void fragment() {
	vec2 p = (UV - 0.5) * size;
	float half_size = size * 0.5 - 0.09;
	vec2 a = abs(p);
	float px = max(fwidth(p.x), 0.001);
	float wide = max(0.035, px * 1.6);
	float edge = max(a.x, a.y);
	float line = 1.0 - smoothstep(wide * 0.5, wide * 0.5 + px, abs(edge - half_size));
	float along = a.x > a.y ? p.y * sign(p.x) : -p.x * sign(p.y);
	float dash = step(0.5, fract(along / 0.36 - TIME * 1.6));
	vec3 col = mix(vec3(0.02), tint.rgb * 1.6, dash);
	float alpha = line * ants;
	vec2 c = abs(a - vec2(half_size));
	if (max(c.x, c.y) < 0.075) { // a handle
		col = tint.rgb * 1.8;
		alpha = ants;
	}
	float t = floor(TIME * 16.0);
	vec2 cell = floor(p / 0.075);
	float r = hash(cell + t * vec2(1.7, 9.2));
	float inside = 1.0 - smoothstep(0.72, 1.0, length(p) / half_size);
	if (edge < half_size && r < noise * inside * 1.05) {
		vec3 speck = vec3(hash(cell + t), hash(cell * 1.3 + t + 7.0), hash(cell * 1.7 + t + 13.0));
		col = mix(vec3(dot(speck, vec3(0.333))), speck, 0.55) * 0.95;
		alpha = 0.96;
	}
	ALBEDO = col;
	ALPHA = alpha;
}
