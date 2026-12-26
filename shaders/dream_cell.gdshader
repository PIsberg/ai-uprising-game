shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
// One cell of the Construct (ForgetfulWorld): blocks a metre wide with 16 pixels to the metre.
// INSTANCE_CUSTOM: which style, how far it is from its original (0..1), when it was made, a seed.
// A new cell comes out of noise a quarter of a metre at a time; a bad copy sags, mixes styles up
// and has noise left in it.

uniform sampler2D atlas : source_color, filter_nearest, repeat_disable; // a column of 16 px per style; rows: top, upper side, side
uniform vec4 mean[12] : source_color; // each tile from afar, a style's three after each other
uniform float clock = 0.0;
uniform float flash = 1.0; // the player's setting for flashes: how much a new cell flickers, at 0 it only clears up

const float STYLES = 4.0;

varying vec3 at;
varying vec3 out_of;
varying float tall;
varying flat vec4 cell;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec3 latent(vec3 q) {
	float h = hash(q);
	return 0.42 + 0.3 * cos(6.2831 * (h + vec3(0.0, 0.36, 0.62)));
}

void vertex() {
	cell = INSTANCE_CUSTOM;
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	tall = size.y;
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	out_of = NORMAL;
	float bad = cell.y * cell.y;
	vec3 sag = sin(at.yzx * 1.9 + cell.w * 6.28) * vec3(0.12, 0.1, 0.12) * bad;
	VERTEX += sag * step(0.05, at.y) / max(size, vec3(0.01));
}

void fragment() {
	float bad = cell.y * cell.y;
	float seed = floor(cell.w * 97.0);
	int row = 0;
	vec2 uv = at.xz;
	if (abs(out_of.y) < 0.5) {
		float down = tall - at.y;
		uv = vec2(abs(out_of.x) > 0.5 ? at.z : at.x, down);
		row = down < 1.0 ? 1 : 2;
	}
	float far = smoothstep(0.5, 1.6, max(fwidth(uv.x), fwidth(uv.y)) * 16.0);
	vec2 warp = vec2(hash(vec3(floor(uv * 4.0), seed)), hash(vec3(floor(uv * 4.0), seed + 5.0))) - 0.5;
	uv += warp * bad * 0.9;
	float s = cell.x;
	float other = hash(vec3(floor(uv * 2.0), seed + 11.0));
	if (other < bad * 0.4) {
		s = mod(s + 1.0 + floor(other * 97.0), STYLES);
	}
	ivec2 px = ivec2(clamp(floor(fract(uv) * 16.0), 0.0, 15.0));
	vec3 c = texelFetch(atlas, ivec2(int(s) * 16 + px.x, row * 16 + px.y), 0).rgb;
	c = mix(c, mean[int(s) * 3 + row].rgb, far);
	c *= 0.92 + 0.16 * hash(vec3(floor(uv), seed + 2.0));
	float left_over = step(hash(vec3(floor(uv * 8.0), seed + 7.0)), bad * 0.5);
	c = mix(c, latent(vec3(floor(uv * 8.0), seed)), left_over * (1.0 - 0.5 * far));
	float made = clamp((clock - cell.z) / 0.55, 0.0, 1.0);
	float raw = step(made, hash(floor(at * 4.0) + seed) * 0.98 + 0.01) * step(made, 0.999);
	vec3 n = mix(latent(floor(at * 4.0)), latent(floor(at * 4.0) + step(0.001, flash) * floor(clock * 12.0)), flash);
	ALBEDO = mix(c, n, raw);
	EMISSION = n * raw * 0.7;
	ROUGHNESS = 1.0;
}
