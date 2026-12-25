shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled, ambient_light_disabled;
// What a singularity does to the picture (EventHorizon). Every ray of the camera's that
// passes it is walked round it the way LightBend.path walks a shot, and shows what it
// meets: the screen where it comes out, the disk of what is falling in, or nothing. So the
// far half of the disk stands over the hole and under it, and there is a ring round the black.

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform float hole = 1.2;      // m, LightBend.hole
uniform float rim = 4.8;       // m, LightBend.rim
uniform float floor_y = 0.0;
uniform vec3 axis = vec3(0.0, 1.0, 0.0); // the disk's
uniform int steps = 34;
uniform int looks = 9;         // how often the way out is held against the depth
uniform float feed = 0.0;      // 0 to 1: it eats
uniform float bright = 1.0;
uniform vec3 hot : source_color = vec3(1.0, 0.86, 0.62);
uniform vec3 warm : source_color = vec3(1.0, 0.36, 0.08);
uniform vec3 far_off : source_color = vec3(0.03, 0.03, 0.07);

const float SHADOW = 2.598;
const float STRIDE = 0.16;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}

// Noise that comes round again after `per` in y.
float noise(vec2 p, float per) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float y0 = mod(i.y, per);
	float y1 = mod(i.y + 1.0, per);
	return mix(mix(hash(vec2(i.x, y0)), hash(vec2(i.x + 1.0, y0)), f.x),
		mix(hash(vec2(i.x, y1)), hash(vec2(i.x + 1.0, y1)), f.x), f.y);
}

// The disk where a ray going `v` crosses it at `p`.
vec4 disk(vec3 p, vec3 v, float core, float now) {
	float r = length(p);
	float inner = core * 2.9;
	float outer = core * mix(8.0, 9.6, feed);
	float k = (r - inner) / (outer - inner);
	if (k <= 0.0 || k >= 1.0) {
		return vec4(0.0);
	}
	vec3 e1 = normalize(cross(axis, vec3(0.0, 0.31, 0.95)));
	vec3 e2 = cross(axis, e1);
	float ang = atan(dot(p, e2), dot(p, e1)) / TAU;
	// Inside goes round faster, so the streaks wind up: two of them take turns.
	float spin = 0.62 * pow(inner / r, 1.5) * (1.0 + feed);
	float streaks = 0.0;
	for (int i = 0; i < 2; i++) {
		float turn = now * 0.16 + float(i) * 0.5;
		float age = fract(turn) - 0.5;
		float a = ang - now * 0.12 - age * spin * 6.0;
		float n = noise(vec2(r / core * 2.6 + floor(turn) * 7.0, a * 9.0), 9.0) * 0.6
			+ noise(vec2(r / core * 7.0 + floor(turn) * 3.0, a * 26.0), 26.0) * 0.4;
		streaks += n * (1.0 - abs(age) * 2.0);
	}
	float body = smoothstep(0.0, 0.09, k) * (1.0 - smoothstep(0.45, 1.0, k));
	body *= smoothstep(0.16, 0.72, streaks + 0.22 * (1.0 - k));
	// What comes toward the eye is brighter, what goes away is dimmer.
	float beta = 0.5 * sqrt(inner / r);
	float beam = 1.0 / (1.0 + beta * dot(normalize(cross(axis, p)), v));
	vec3 col = mix(hot, warm, smoothstep(0.0, 0.55, k)) * mix(3.4, 0.5, sqrt(k)) * beam * beam * beam;
	return vec4(col * bright * (1.0 + feed * 0.9), body * mix(0.96, 0.7, k));
}

// How far a point (in clip space) is behind what the screen shows there, and how far off it is.
vec2 behind(vec4 c, float p32, float p22) {
	vec2 there = c.xy / max(c.w, 0.05) * 0.5 + 0.5;
	float d = textureLod(depth_tex, there, 0.0).r;
	return vec2(c.w - p32 / max(d + p22, 0.00001), c.w);
}

void fragment() {
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 rd = normalize(world - cam);
	vec3 rel = cam - NODE_POSITION_WORLD;
	float b = dot(rel, rd);
	float h = b * b - dot(rel, rel) + rim * rim;
	if (h <= 0.0) {
		discard;
	}
	h = sqrt(h);
	float gone = max(0.0, -b - h);
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec3 seen = cam + rd * 4000.0;
	if (depth > 0.0) {
		vec4 at_view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		seen = (INV_VIEW_MATRIX * vec4(at_view.xyz / at_view.w, 1.0)).xyz;
	}
	float scene = distance(seen, cam);
	if (scene < gone) {
		discard;
	}
	// Something stands on this side of it: that is where it is, and straight ahead.
	bool before = scene < -b && seen.y > floor_y + 0.12;
	float core = hole / SHADOW;
	vec3 p = rel + rd * gone;
	vec3 v = rd;
	vec3 light = vec3(0.0);
	float left = 1.0;
	vec2 uv = SCREEN_UV;
	bool dark = false;
	bool found = false;
	float side = dot(p, axis);
	mat4 to_clip = PROJECTION_MATRIX * VIEW_MATRIX;
	for (int i = 0; i < steps; i++) {
		float r = length(p);
		if (r < core * 1.05) {
			dark = true;
			break;
		}
		if (r >= rim && dot(p, v) > 0.0) {
			break;
		}
		float ds = max(r * STRIDE, 0.03);
		vec3 turn = cross(p, v);
		v -= p * (1.5 * core * dot(turn, turn) / pow(r, 5.0) * (1.0 - smoothstep(0.6 * rim, rim, r)) * ds);
		vec3 q = p + v * ds;
		float other = dot(q, axis);
		float len = distance(p, q);
		if (side * other < 0.0) {
			float f = side / (side - other);
			vec3 cut = mix(p, q, f);
			if (!(before && gone + len * f > scene) && cut.y + NODE_POSITION_WORLD.y > floor_y) {
				vec4 d = disk(cut, normalize(v), core, TIME);
				light += d.rgb * d.a * left;
				left *= 1.0 - d.a;
			}
		}
		side = other;
		gone += len;
		vec3 was = p;
		p = q;
		if (before) {
			if (gone >= scene) {
				found = true;
				break;
			}
			continue;
		}
		float low = p.y + NODE_POSITION_WORLD.y - floor_y;
		if (low < 0.0) {
			float high = was.y + NODE_POSITION_WORLD.y - floor_y;
			vec4 c = to_clip * vec4(mix(was, p, high / max(high - low, 0.001)) + NODE_POSITION_WORLD, 1.0);
			if (c.w > 0.05) {
				uv = c.xy / c.w * 0.5 + 0.5;
			}
			found = true;
			break;
		}
		if (dot(p, v) > 0.0) {
			vec4 c = to_clip * vec4(p + NODE_POSITION_WORLD, 1.0);
			vec2 gap = behind(c, PROJECTION_MATRIX[3][2], PROJECTION_MATRIX[2][2]);
			if (gap.y > 0.05 && gap.x > 0.0 && gap.x < ds * 1.2 + 0.05) {
				uv = c.xy / c.w * 0.5 + 0.5;
				found = true;
				break;
			}
		}
	}
	if (!dark && !found) {
		vec3 dir = normalize(v);
		p += NODE_POSITION_WORLD;
		float land = dir.y < -0.001 ? (floor_y - p.y) / dir.y : 600.0; // where it meets the floor
		float was = 0.0;
		float ahead = 1.0;
		float end = min(land, 600.0);
		for (int i = 0; i < looks && was < land; i++) {
			vec2 gap = behind(to_clip * vec4(p + dir * min(ahead, land), 1.0), PROJECTION_MATRIX[3][2], PROJECTION_MATRIX[2][2]);
			if (gap.y < 0.05) {
				break;
			}
			if (gap.x > 0.0 && gap.x < (ahead - was) * 1.2 + 0.4) {
				// Something stood in its way since the last look: close in on where.
				float lo = was;
				float hi = min(ahead, land);
				for (int k = 0; k < 6; k++) {
					float mid = (lo + hi) * 0.5;
					if (behind(to_clip * vec4(p + dir * mid, 1.0), PROJECTION_MATRIX[3][2], PROJECTION_MATRIX[2][2]).x > 0.0) {
						hi = mid;
					} else {
						lo = mid;
					}
				}
				if (behind(to_clip * vec4(p + dir * hi, 1.0), PROJECTION_MATRIX[3][2], PROJECTION_MATRIX[2][2]).x < (ahead - was) * 0.05 + 0.2) {
					end = hi;
					break; // or it only went by behind it
				}
			}
			was = ahead;
			ahead *= 1.5;
		}
		vec4 c = to_clip * vec4(p + dir * end, 1.0);
		if (c.w > 0.05) {
			uv = c.xy / c.w * 0.5 + 0.5;
			// The screen shows something nearer there: what the ray meets is behind it, so
			// look beside it, or everything near the hole would be seen once too often.
			vec4 mid = to_clip * vec4(NODE_POSITION_WORLD, 1.0);
			vec2 out_ = normalize(uv - mid.xy / max(mid.w, 0.05) * 0.5 - 0.5 + vec2(0.00001));
			for (int i = 0; i < 6; i++) {
				float gap = behind(vec4((uv * 2.0 - 1.0) * c.w, 0.0, c.w), PROJECTION_MATRIX[3][2], PROJECTION_MATRIX[2][2]).x;
				if (gap < 0.3 + c.w * 0.1 || c.w - gap > length(rel) + 20.0) {
					break; // the skyline is far enough off to be what is there
				}
				uv += out_ * 0.022;
			}
		} else {
			uv = vec2(-1.0);
		}
	}
	vec3 back = vec3(0.0);
	if (!dark) {
		vec2 edge = smoothstep(vec2(-0.02), vec2(0.03), uv) * smoothstep(vec2(-0.02), vec2(0.03), 1.0 - uv);
		back = mix(far_off, textureLod(screen_tex, clamp(uv, vec2(0.001), vec2(0.999)), 0.0).rgb, edge.x * edge.y);
	}
	ALBEDO = light + back * left;
	float bent = length((uv - SCREEN_UV) * VIEWPORT_SIZE / VIEWPORT_SIZE.y);
	ALPHA = clamp(max(max(smoothstep(0.0004, 0.004, bent), 1.0 - left), dark ? 1.0 : 0.0), 0.0, 1.0);
}
