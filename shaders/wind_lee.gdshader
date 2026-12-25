shader_type spatial;
// The floor under a cold front (ColdFront). Before it comes: snow running over the
// ground with the wind, and a warm patch wherever something solid keeps it off
// (`lee_map`, one ray per metre). Behind it: rime on what it crossed, so the shapes
// it spared stay readable for a while.
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_back;

uniform sampler2D lee_map : filter_linear, repeat_disable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec2 extent = vec2(60.0);
uniform vec2 wind = vec2(1.0, 0.0);
uniform vec4 warm : source_color = vec4(1.0, 0.5, 0.07, 1.0);
uniform float edge = 9999.0;
uniform float warn : hint_range(0.0, 1.0) = 0.0;
uniform float rime : hint_range(0.0, 1.0) = 0.0;
uniform float mapped : hint_range(0.0, 1.0) = 1.0;

varying vec2 at;

void vertex() { at = VERTEX.xz; }

void fragment() {
	float raw = texture(lee_map, at / extent + 0.5).r;
	float lee = smoothstep(0.35, 0.65, raw);
	float line = smoothstep(0.22, 0.0, abs(raw - 0.5));
	float along = dot(at, wind);
	float across = dot(at, vec2(-wind.y, wind.x));
	// Long thin runs of snow: the grain is squeezed across the wind and moves with it.
	float n = texture(grain, vec2(along * 0.012 - TIME * 0.32, across * 0.16)).r;
	n = mix(n, texture(grain, vec2(along * 0.02 - TIME * 0.55, across * 0.33 + 0.4)).r, 0.45);
	float run = smoothstep(0.52, 0.72, n) * warn * (1.0 - lee * 0.92);
	float speck = texture(grain, at * 0.31).r;
	float crossed = smoothstep(edge + 1.0, edge - 5.0, along);
	float crust = rime * crossed * (1.0 - lee) * (0.45 + 0.5 * smoothstep(0.35, 0.7, speck));
	float safe = warn * mapped * lee * (0.62 + 0.08 * sin(TIME * 3.0));
	float rim = warn * mapped * line * 0.95;
	// Where it stands now: a bright line running over the floor.
	float brink = smoothstep(3.0, 0.0, abs(along - edge)) * (1.0 - lee * 0.6);

	vec3 white = vec3(0.90, 0.96, 1.0);
	float w = clamp(run * 0.75 + crust + brink, 0.0, 0.95);
	float a = clamp(safe + rim, 0.0, 0.85);
	ALBEDO = mix(white * (1.0 + 0.6 * brink), warm.rgb * 1.15, a / max(a + w, 0.001));
	ALPHA = clamp(w + a, 0.0, 0.92);
}
