shader_type spatial;
render_mode unshaded, blend_mix, cull_front, depth_draw_always, shadows_disabled, fog_disabled;
stencil_mode read, compare_equal, 5; // where water.gdshader has drawn, and nowhere else

// A robot upside down under the water: the same mesh once more, turned over at the surface.
// It lies behind the bed that way, so its depth is moved in front of everything; what clips
// it to the water is the stencil. Turned over, a triangle's front is its back (cull_front).

uniform sampler2D skin : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 colour : source_color = vec4(1.0);
uniform sampler2D glow : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 glow_colour : source_color = vec3(0.0);
uniform float glow_by = 1.0;

group_uniforms water;
instance uniform float level = 0.0;   // m, the surface
instance uniform float truth = 0.0;   // 1: the picture leaves this one out
instance uniform float shown = 1.0;

varying vec3 real;   // where the point is
varying vec3 facing;

void vertex() {
	real = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float up = max(real.y - level, 0.0);
	vec3 w = vec3(real.x, 2.0 * level - real.y, real.z);
	// The swell shears it, more the higher the thing stands.
	float sway = sin(up * 5.0 - TIME * 2.6 + real.x * 0.3) * 0.6 + sin(up * 11.0 + TIME * 3.9) * 0.4;
	vec4 v = VIEW_MATRIX * vec4(w, 1.0);
	v.x += sway * 0.035 * min(up, 4.0);
	vec4 p = PROJECTION_MATRIX * v;
	p.z = p.w * clamp(0.6 + 6.0 * p.z / max(p.w, 0.001), 0.0, 0.999);
	POSITION = p;
}

void fragment() {
	if (real.y < level) {
		discard;
	}
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 seen = vec3(real.x, 2.0 * level - real.y, real.z);
	vec3 ray = seen - eye;
	vec3 at = eye + ray * clamp((level - eye.y) / min(ray.y, -0.001), 0.0, 1.0); // on the water
	float ripple = sin(at.x * 3.1 + TIME * 1.7) + sin(at.z * 4.3 - TIME * 2.3) + sin((at.x + at.z) * 7.7 + TIME * 3.1);
	float light = 0.45 + 0.55 * max(dot(normalize(facing), normalize(vec3(0.45, 0.6, 0.6))), 0.0);
	vec3 c = texture(skin, UV).rgb * colour.rgb * light * vec3(0.8, 1.0, 1.12) * 1.5;
	c += texture(glow, UV).rgb * glow_colour * glow_by;
	float edge = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	c = mix(c, c + vec3(0.25, 0.9, 1.0) * (0.35 + edge * 0.9), truth);
	// Solid, or an eye behind a skull would shine through it: the water's own colour is mixed in.
	ALBEDO = mix(vec3(0.012, 0.04, 0.075), c, clamp(0.7 + 0.1 * ripple, 0.3, 0.95));
	ALPHA = shown;
}
