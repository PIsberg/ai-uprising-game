shader_type spatial;
render_mode unshaded, shadows_disabled;
// The light under the giant keyboard's keys: a rainbow that rolls along the
// board. `wake` (0..1) fades it in when the session is asked for.
uniform float wake = 0.25;
uniform float alarm = 0.0;
varying vec3 lp;
vec3 hue(float h) { return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0); }
void vertex() { lp = VERTEX; }
void fragment() {
	vec3 col = hue(fract(lp.x * 0.022 + lp.z * 0.012 - TIME * 0.09));
	col = mix(col, vec3(1.0, 0.06, 0.03), alarm);
	ALBEDO = col * (0.35 + 1.5 * wake);
}
