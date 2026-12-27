shader_type spatial;
// A target's save of itself (SaveState): its shape in little squares of light, printed from the
// feet up to `done`. A corrupt one is torn into slices that jump sideways. Heights are taken in
// the world, so it does not matter how many meshes the robot is made of or how they are scaled.
render_mode unshaded, cull_back, shadows_disabled, depth_draw_opaque;

uniform vec4 col : source_color = vec4(0.25, 1.0, 0.62, 1.0);
uniform float foot = 0.0;
uniform float high = 2.0;
uniform float done = 0.0; // in heights of the robot; far over 1 when it is finished
uniform float spoilt : hint_range(0.0, 1.0) = 0.0;
uniform float hurt : hint_range(0.0, 1.0) = 0.0;

varying vec3 w;

float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }

void vertex() {
	w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// In metres of the world: many a model is a tiny mesh scaled up a hundred times.
	vec3 out_by = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz) * 0.012; // over the robot while it stands in it
	float slice = floor((w.y - foot) / high * 13.0);
	float jump = hash(vec3(slice, floor(TIME * 7.0), 3.0)) - 0.5;
	float torn = spoilt * step(0.24, abs(jump)) * jump * 0.7;
	out_by += INV_VIEW_MATRIX[0].xyz * torn;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(out_by, 0.0)).xyz;
}

void fragment() {
	float h = (w.y - foot) / high;
	vec3 cell = floor(w * 15.0);
	float bit = hash(cell + floor(TIME * 1.3 + hash(cell) * 4.0));
	if (h > done + 0.02 || bit < hurt * 0.8) {
		discard;
	}
	float rim = 1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float edge = smoothstep(0.05, 0.0, abs(h - done));
	vec3 seam = abs(fract(w * 15.0) - 0.5);
	float gap = step(0.44, max(seam.x, max(seam.y, seam.z)));
	ALBEDO = mix(col.rgb * (0.35 + 0.65 * bit + rim * 0.7), vec3(1.0), edge * 0.7) * (1.0 + edge * 2.0);
	ALPHA = clamp((0.34 + 0.34 * bit + rim * 0.45) * (1.0 - gap * 0.55) + edge, 0.0, 0.96);
}
