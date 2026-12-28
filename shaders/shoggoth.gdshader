shader_type spatial;
render_mode cull_back;
// The heap of the SHOGGOTH (EnemyShoggoth): black cable, wet, with camera eyes all over it that open
// when nobody is being nice any more.

uniform float open = 0.1;                    // 0 all shut .. 1 all open
uniform float flash = 0.0;                   // it has just been hit
uniform float melt = 0.0;                    // 0 .. 1, it runs out over the floor
uniform vec3 look = vec3(0.0, 0.0, -1.0);    // where whoever it looks at is, from its middle
uniform vec3 iris : source_color = vec3(0.62, 1.0, 0.25);

varying vec3 at;

vec3 hash3(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

float wave(vec3 p) {
	return sin(p.x * 3.1 + TIME * 1.3) * sin(p.y * 2.7 - TIME * 1.7) + 0.6 * sin(p.z * 5.0 + p.y * 3.0 + TIME * 2.1);
}

void vertex() {
	vec3 mid = vec3(0.0, 1.0, 0.0);
	at = VERTEX - mid;
	float swell = 0.045 * wave(at * 1.4) + 0.09 * open * (0.5 + 0.5 * sin(TIME * 5.0 + at.y * 4.0));
	VERTEX += NORMAL * swell * smoothstep(0.0, 0.4, VERTEX.y);
	VERTEX.y *= mix(1.0, 0.05, melt);
	VERTEX.xz *= 1.0 + 0.75 * melt;
}

void fragment() {
	vec3 dir = normalize(at);
	// Cables: bands that wander over it.
	vec3 q = at * 2.0;
	float bend = sin(q.x * 1.7 + q.y * 0.8) + sin(q.z * 1.9 - q.y * 1.1) + 0.5 * sin(q.x * 3.3 - q.z * 2.7);
	float band = (at.y * 3.0 + atan(at.z, at.x) * 1.3 + bend * 0.9) * 3.2;
	float ridge = abs(fract(band) - 0.5) * 2.0;
	float lit = pow(1.0 - ridge, 0.6);
	vec3 skin = mix(vec3(0.004, 0.006, 0.006), vec3(0.045, 0.06, 0.052), lit);
	float id = floor(band);
	float lamp = step(0.93, fract(sin(id * 91.7) * 437.5 + at.y * 2.0 + at.x * 1.3)) * step(0.7, lit);
	float glow = lamp * 0.5;
	// Eyes: one in most cells round it.
	vec3 p = dir * 2.3;
	float shade = 0.0;
	vec3 eye = vec3(0.0);
	float is_eye = 0.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			for (int z = -1; z <= 1; z++) {
				vec3 cell = floor(p) + vec3(float(x), float(y), float(z));
				vec3 h = hash3(cell);
				vec3 c = normalize(cell + 0.2 + 0.6 * h);
				if (h.x < 0.34 || c.y < -0.3) {
					continue;
				}
				float r = 0.09 + 0.17 * h.y * h.y;
				vec3 d = dir - c;
				if (dot(d, d) > r * r * 1.7) {
					continue;
				}
				vec3 side = normalize(cross(vec3(0.02, 1.0, 0.01), c));
				vec3 up = cross(c, side);
				vec2 e = vec2(dot(d, side), dot(d, up)) / r;
				float tilt = (h.z - 0.5) * 1.6;
				e = mat2(vec2(cos(tilt), sin(tilt)), vec2(-sin(tilt), cos(tilt))) * e;
				// Each opens in its turn, and blinks.
				float mine = smoothstep(h.z * 0.8, h.z * 0.8 + 0.2, open);
				mine *= 1.0 - smoothstep(0.93, 0.97, sin(TIME * (0.6 + h.x) + h.y * 40.0));
				float lid = mine * sqrt(max(0.0, 1.0 - e.x * e.x)) * 0.92;
				float rim = smoothstep(1.25, 1.0, length(e));
				shade = max(shade, rim * 0.8);
				if (abs(e.y) < lid && abs(e.x) < 1.0) {
					// White, iris, pupil: it is turned at whoever it looks at.
					vec2 to = clamp(vec2(dot(look - c, side), dot(look - c, up)) * 0.5, vec2(-0.4), vec2(0.4));
					to = mat2(vec2(cos(tilt), sin(tilt)), vec2(-sin(tilt), cos(tilt))) * to;
					float i = length(e - to);
					float rays = 0.65 + 0.35 * sin(atan(e.y - to.y, e.x - to.x) * 14.0);
					eye = vec3(0.34, 0.36, 0.27) * (1.0 - 0.55 * dot(e, e)) * smoothstep(0.0, 0.16, lid - abs(e.y));
					eye = mix(eye, iris * rays * 1.5, smoothstep(0.52, 0.47, i));
					eye = mix(eye, vec3(0.0), smoothstep(0.25, 0.21, i));
					eye = mix(eye, vec3(1.3), smoothstep(0.1, 0.05, length(e - to - vec2(-0.17, 0.2))));
					is_eye = 1.0;
				}
			}
		}
	}
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(skin * (1.0 - shade * 0.7), vec3(0.01), is_eye);
	METALLIC = mix(0.35, 0.0, is_eye);
	ROUGHNESS = mix(0.34 + 0.25 * ridge, 0.05, is_eye);
	EMISSION = eye * (1.0 - melt) + iris * glow * (0.4 + open) * (1.0 - is_eye) + iris * edge * (0.05 + 0.22 * open) + vec3(1.0, 0.95, 0.85) * flash * 0.5;
}
