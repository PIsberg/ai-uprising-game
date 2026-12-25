shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The floor of a level that runs on its music (Groove), as a record: thin rings that
// leave the middle on the beat and travel out one spacing a beat. In the break they
// stand still and dim; the drop sends one broad ring across the whole of it.

uniform float beats = 0.0;
uniform float resting = 0.0;
uniform float dropped = 0.0;   // 1 on the drop, 0 after 1.6 s
uniform float strength = 1.0;
varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	float r = length(at.xz);
	const float SPACE = 7.0;
	float f = fract(beats);
	// Out in a jump and a rest, as a needle steps, not a glide.
	float go = 1.0 - pow(1.0 - f, 3.0);
	float ph = r / SPACE - go;
	float d = abs(fract(ph) - 0.5) * SPACE; // 3.5 on a ring's line, 0 between two
	float near = 3.5 - d;
	float w = fwidth(r) + 0.02;
	float line = 1.0 - smoothstep(0.05, 0.05 + w * 1.5, near);
	float glow = exp(-near * 1.8) * 0.35;
	float punch = 0.45 + 0.55 * exp(-f * 4.0);
	// Fine grooves, only seen close up.
	float fine = (0.5 + 0.5 * sin(r * 42.0)) * (1.0 - smoothstep(0.02, 0.08, fwidth(r)));
	vec3 pink = vec3(1.0, 0.22, 0.8);
	vec3 violet = vec3(0.5, 0.25, 1.0);
	vec3 col = mix(pink, violet, smoothstep(6.0, 34.0, r));
	float a = (line * 0.75 + glow) * punch * mix(1.0, 0.22, resting) + fine * 0.05;
	float wave = (1.0 - dropped) * 62.0;
	float drop = dropped * exp(-abs(r - wave) * 0.45);
	col = mix(col, vec3(1.0, 0.8, 0.35), clamp(drop * 2.0, 0.0, 1.0));
	a = max(a, drop * 0.85) * strength;
	ALBEDO = col * 1.25;
	ALPHA = clamp(a, 0.0, 0.9);
}
