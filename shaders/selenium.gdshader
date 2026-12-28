shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, depth_draw_never;
// The floor of the RUNAROUND event (Runaround): the pool in the middle, the ring on which the order
// and the fear are equally strong, and between them which way each pulls. In metres from the middle.

uniform float half_size = 8.0;
uniform float pool = 2.6;
uniform float ring = 4.4;
uniform float pull = 1.0;    // of the Second Law: green, inwards
uniform float push = 1.0;    // of the Third: amber, outwards
uniform float first = 0.0;   // 0..1, how near the First Law is to counting
uniform float drawn = 0.0;   // 0..1, as it appears
uniform float gone = 0.0;    // 0..1, as it dries up
uniform float flash_scale = 1.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0 * half_size;
	float r = length(p);
	float a = atan(p.y, p.x);
	float shore = pool * (1.0 - 0.75 * gone) * min(1.0, drawn * 1.6) + 0.14 * (noise(p * 2.3) - 0.5);
	vec2 q = p * 1.6 + vec2(TIME * 0.22, -TIME * 0.16);
	float n = noise(q + 1.7 * noise(q * 1.3 - TIME * 0.3));
	float veins = smoothstep(0.10, 0.0, abs(n - 0.5));
	vec3 liquid = mix(vec3(0.05, 0.006, 0.012), vec3(0.34, 0.03, 0.05), n);
	liquid += vec3(1.6, 0.34, 0.12) * veins * (0.55 + 0.45 * first);
	float edge = smoothstep(0.24, 0.0, abs(r - shore));
	liquid += vec3(1.5, 0.45, 0.16) * edge;
	float in_pool = smoothstep(shore + 0.03, shore - 0.03, r);
	vec3 col = liquid;
	float alpha = max(in_pool * 0.97, edge * 0.75);
	// the two pulls, as dashes that run along the rays
	float ray = step(0.80, fract(a / 6.2831853 * 28.0 + 0.5));
	float out_there = (1.0 - in_pool) * step(r, ring + 2.2);
	float inward = step(ring + 0.25, r) * step(0.62, fract(r * 1.1 + TIME * 0.9 * pull));
	float outward = step(r, ring - 0.25) * step(shore + 0.3, r) * step(0.62, fract(r * 1.1 - TIME * 0.9 * push));
	float fade = smoothstep(ring + 2.2, ring + 0.6, r);
	float marks = out_there * ray * (1.0 - first * 0.7);
	col = mix(col, vec3(0.3, 1.25, 0.65), marks * inward);
	alpha = max(alpha, marks * inward * 0.6 * fade);
	col = mix(col, vec3(1.5, 0.75, 0.15), marks * outward);
	alpha = max(alpha, marks * outward * 0.65);
	// where they are equal
	float line = smoothstep(0.07, 0.03, abs(r - ring)) * (0.6 + 0.4 * step(0.35, fract(a / 6.2831853 * 40.0 - TIME * 0.4)));
	col = mix(col, mix(vec3(1.2, 1.15, 0.9), vec3(0.4, 0.9, 1.6), first), line);
	alpha = max(alpha, line * 0.85 * drawn);
	ALBEDO = mix(vec3(dot(col, vec3(0.3, 0.6, 0.1))), col, 0.4 + 0.6 * flash_scale);
	ALPHA = clamp(alpha, 0.0, 1.0) * smoothstep(0.0, 0.3, drawn) * (1.0 - gone);
}
