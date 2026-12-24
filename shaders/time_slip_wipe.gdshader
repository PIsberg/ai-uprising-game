shader_type canvas_item;
// Slipping between two times (TimeSlip): a ring opens from the middle of the view,
// dragging the picture with it and tearing it into tape lines, over a flash in the
// colour of the time you arrive in. `warning` shakes the edges before a flip you
// did not ask for.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec3 tint : source_color = vec3(0.45, 0.95, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 1.0;
uniform float warning : hint_range(0.0, 1.0) = 0.0;
// GraphicsSettings.flash_intensity. At 0 nothing flashes: the new time comes up out
// of the dark, and the warning is a steady glow.
uniform float flash : hint_range(0.0, 1.0) = 1.0;

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = (uv - 0.5) * vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	float d = length(c);
	float left = 1.0 - progress;
	float ring = exp(-pow((d - progress * 1.25) * 9.0, 2.0)) * left;
	vec2 dir = c / max(d, 0.0001);
	float edge = smoothstep(0.35, 0.95, d) * warning;
	float row = floor(uv.y * 90.0);
	float tear = (hash(row + floor(TIME * 30.0)) - 0.5) * (left * left * 0.06 + edge * 0.02);
	vec2 at = uv - dir * ring * 0.09 + vec2(tear, 0.0);
	float split = 0.004 * left + 0.006 * edge;
	vec3 col = vec3(
			texture(screen_tex, at + vec2(split, 0.0)).r,
			texture(screen_tex, at).g,
			texture(screen_tex, at - vec2(split, 0.0)).b);
	col *= mix(1.0 - left, 1.0, flash);
	col = mix(col, tint, clamp(ring * 0.55 + pow(left, 4.0) * 0.8, 0.0, 0.92) * flash);
	col += tint * edge * 0.28 * (0.6 + 0.4 * sin(TIME * 15.0) * flash); // 2.4 a second: under the 3 that can harm
	COLOR = vec4(col, 1.0);
}
