// The dark of a level nobody lit (EchoSight). One quad over every camera, drawn
// before anything else that is transparent: it blacks out what is opaque and
// paints points where a sound has just been. The level underneath is an ordinary
// lit one, so a muzzle flash shows a moment of it and the floodlights only have to
// push `lit_z` south.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

const int PULSES = 32;
const int BODIES = 24;
const int FLASHES = 4;

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform float dark : hint_range(0.0, 1.0) = 1.0;
uniform float lit_z = -10000.0; // the floodlights north of here are on
uniform vec4 lit_box = vec4(0.0); // x0, z0, x1, z1 of the room with a lamp in it
uniform int pulses = 0;
uniform vec4 pulse_at[PULSES];  // where it was made, how far it carries
uniform vec4 pulse_how[PULSES]; // age, speed, how long its points stay, tint
uniform vec4 tints[6];          // rgb, 1 = use this colour and not the distance ramp
uniform int bodies = 0;
uniform vec4 body_at[BODIES];   // a robot: its feet, its radius
uniform float body_tall[BODIES];
uniform int flashes = 0;
uniform vec4 flash_at[FLASHES]; // where, how far
uniform float flash_e[FLASHES];

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

// One point somewhere in every cell of side `s`; `px` is what a pixel covers here.
float points(vec2 p, float s, float px) {
	vec2 q = p / s;
	vec2 c = floor(q);
	vec3 h = hash3(c + s * 71.0);
	float d = length(q - c - (h.xy * 0.72 + 0.14));
	float soft = clamp(px / s, 0.02, 0.4);
	return (1.0 - smoothstep(0.13 - soft * 0.5, 0.13 + soft, d)) * step(0.18, h.z) * (0.3 + 0.7 * h.z);
}

vec3 ramp(float d) {
	vec3 c = mix(vec3(1.0, 0.93, 0.78), vec3(0.32, 0.95, 1.0), smoothstep(1.0, 8.0, d));
	c = mix(c, vec3(0.12, 0.42, 1.0), smoothstep(8.0, 22.0, d));
	return mix(c, vec3(0.42, 0.14, 0.95), smoothstep(22.0, 42.0, d));
}

// Raw depth is a straight ramp across a flat surface, so its second difference is
// zero there and jumps at every corner and outline.
float creases(vec2 uv, float d, vec2 px) {
	float x = texture(depth_tex, uv + vec2(px.x, 0.0)).r + texture(depth_tex, uv - vec2(px.x, 0.0)).r;
	float y = texture(depth_tex, uv + vec2(0.0, px.y)).r + texture(depth_tex, uv - vec2(0.0, px.y)).r;
	return smoothstep(0.004, 0.03, max(abs(x - 2.0 * d), abs(y - 2.0 * d)) / d);
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, max(depth, 0.000001), 1.0);
	v.xyz /= v.w;
	vec3 w = (INV_VIEW_MATRIX * vec4(v.xyz, 1.0)).xyz;
	float dist = length(v.xyz);
	vec3 n = mat3(INV_VIEW_MATRIX) * normalize(cross(dFdx(v.xyz), dFdy(v.xyz)));

	// What is lit for real: the room with the lamp, the rows that are on, a shot.
	vec2 out_of = max(max(lit_box.xy - w.xz, w.xz - lit_box.zw), vec2(0.0));
	float lit = 1.0 - smoothstep(0.0, 7.0, length(out_of));
	lit *= lit;
	lit = max(lit, smoothstep(0.0, 2.5, lit_z - w.z));
	for (int i = 0; i < flashes; i++) {
		float k = clamp(1.0 - distance(w, flash_at[i].xyz) / flash_at[i].w, 0.0, 1.0);
		lit = max(lit, flash_e[i] * k * k);
	}
	// Your own hands, and what they touch.
	lit = max(lit, 0.5 * (1.0 - smoothstep(0.8, 1.3, dist)));
	if (depth <= 0.0) {
		lit = min(lit, smoothstep(0.0, 2.5, lit_z - w.z));
	}

	vec3 glow = vec3(0.0);
	if (depth > 0.0 && dist > 1.0 && pulses > 0) {
		float body = 0.0;
		for (int i = 0; i < bodies; i++) {
			vec3 o = w - body_at[i].xyz;
			if (o.y > 0.06 && o.y < body_tall[i] && dot(o.xz, o.xz) < body_at[i].w * body_at[i].w) {
				body = 1.0;
				break;
			}
		}
		float paint = 0.0;
		float front = 0.0;
		vec4 tint = vec4(0.0);
		for (int i = 0; i < pulses; i++) {
			float reach = pulse_at[i].w;
			float d = distance(w, pulse_at[i].xyz);
			if (d >= reach) {
				continue;
			}
			vec4 how = pulse_how[i];
			float since = how.x - d / how.y;
			if (since < 0.0) {
				continue;
			}
			float dies = 1.0 - smoothstep(0.55, 1.0, d / reach);
			// A robot walks out of its own picture: its points go four times as fast.
			float p = exp(-since / (how.z * mix(1.0, 0.24, body))) * dies;
			float f = exp(-since * how.y * 0.8) * dies;
			if (p + f > paint + front) {
				tint = tints[int(how.w)];
			}
			paint = max(paint, p);
			front = max(front, f);
		}
		if (paint + front > 0.004) {
			vec3 a = abs(n);
			vec2 on = a.y > a.x && a.y > a.z ? w.xz : (a.x > a.z ? w.zy : w.xy);
			float px = dist * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
			// The grid doubles with distance; two sizes cross over so nothing pops.
			float lod = log2(max(dist, 3.0) / 3.0);
			float s = 0.058 * exp2(floor(lod));
			float dots = mix(points(on, s, px), points(on, s * 2.0, px), fract(lod));
			vec3 c = mix(ramp(dist), tint.rgb, tint.a);
			c = mix(c, vec3(1.0, 0.16, 0.05), body);
			// Aimed at what stands in front of you: less for the floor, least for the roof.
			// Past the knees of what the racks hold there is next to no echo: looking up
			// shows that something goes on up there, not what.
			float high = 1.0 - 0.98 * smoothstep(2.8, 5.6, w.y);
			float flat_on = 1.0 - 0.55 * smoothstep(0.6, 0.95, a.y) * (1.0 - body);
			float line = creases(SCREEN_UV, depth, max(1.0, VIEWPORT_SIZE.y / 1080.0) / VIEWPORT_SIZE);
			glow = c * paint * high * (dots * (1.5 + 1.6 * body) * flat_on + line * (0.5 + 1.2 * body))
				+ c * front * (0.08 + 1.5 * dots * flat_on + 0.8 * line) * mix(high, 1.0, 0.04);
		}
	}
	float shut = dark * (1.0 - clamp(lit, 0.0, 1.0));
	ALBEDO = glow * shut;
	ALPHA = shut;
}
