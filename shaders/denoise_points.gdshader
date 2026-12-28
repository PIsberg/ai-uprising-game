shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, skip_vertex_transform;
// A robot on its way out of noise (TextToRobot, MultiMesh): every speck has a place on the
// robot (its instance's) and one in the noise (INSTANCE_CUSTOM.xyz, normally distributed), and
// stands between the two as a diffusion model has it: sqrt(1 - n^2) of the one, n of the other.

uniform float noise = 1.0;   // how much of it is noise still
uniform vec3 mid = vec3(0.0); // of the noise, world
uniform float spread = 1.35;  // m, one standard deviation
uniform float speck = 0.05;   // m
uniform vec3 coat : source_color = vec3(0.6);
uniform float shine = 0.35;
uniform float clock = 0.0;
uniform float flash = 1.0;    // the player's setting for flashes: at 0 the noise stands still

varying flat vec3 tone;

void vertex() {
	vec3 own = INSTANCE_CUSTOM.xyz;
	vec3 seat = MODEL_MATRIX[3].xyz;
	vec3 wander = vec3(sin(clock * 2.1 + own.y * 9.0), sin(clock * 1.7 + own.z * 9.0), sin(clock * 2.6 + own.x * 9.0)) * 0.09 * flash;
	vec3 at = mid + sqrt(max(0.0, 1.0 - noise * noise)) * (seat - mid) + noise * (own + wander) * spread * vec3(1.0, 0.85, 1.0);
	vec4 v = VIEW_MATRIX * vec4(at, 1.0);
	v.xy += VERTEX.xy * speck * (1.0 + 0.7 * noise);
	VERTEX = v.xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	vec3 raw = clamp(0.5 + 0.42 * own, 0.03, 1.0); // the colours of a latent
	vec3 done = coat * (0.55 + 0.6 * INSTANCE_CUSTOM.w) + shine * pow(INSTANCE_CUSTOM.w, 6.0);
	tone = mix(done, raw * raw * 1.25, smoothstep(0.08, 0.8, noise));
}

void fragment() {
	ALBEDO = tone;
}
