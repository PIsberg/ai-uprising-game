shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// The workstation's monitor as a pane of light 60 m wide: a slow two-tone
// wallpaper under visible pixels. `tint` recolours it by state, `flash` pulls
// it to white-red for a wrong key, `alarm` runs the red bars.
uniform vec3 tint : source_color = vec3(0.05, 0.22, 0.4);
uniform float flash = 0.0;
uniform float alarm = 0.0;
uniform float energy = 2.4;
uniform vec2 pixels = vec2(480.0, 256.0);

void fragment() {
	vec2 px = floor(UV * pixels) / pixels;
	float band = sin(px.x * 5.0 + sin(px.y * 4.0 + TIME * 0.13) * 1.7 + TIME * 0.09);
	float hill = smoothstep(0.0, 0.02, px.y - 0.62 - 0.08 * band);
	vec3 sky = mix(tint * 0.35, tint, 1.0 - px.y);
	vec3 col = mix(sky, tint * vec3(0.16, 0.5, 0.42), hill);
	float bar = smoothstep(0.35, 0.5, abs(fract(px.y * 6.0 - TIME * 0.8) - 0.5));
	col = mix(col, vec3(0.75, 0.04, 0.02) * (0.35 + 0.65 * bar), alarm);
	col = mix(col, vec3(1.0, 0.18, 0.1), flash);
	// The pixel grid, faded out with distance so it never shimmers.
	vec2 g = abs(fract(UV * pixels) - 0.5);
	float near = clamp(1.0 - fwidth(UV.x * pixels.x) * 1.6, 0.0, 1.0);
	col *= 1.0 - near * 0.4 * smoothstep(0.38, 0.5, max(g.x, g.y));
	ALBEDO = col * energy;
}
