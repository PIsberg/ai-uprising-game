shader_type spatial;
render_mode world_vertex_coords;
// A robot in cubes (FewerBits, MultiMesh). Each cube has one colour, the one the robot's own
// picture has at that place (INSTANCE_CUSTOM.xy), rounded to as few shades as its bits allow.
// `melt` squashes it into a puddle on the floor and lets it come up again, cube by cube.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, hint_default_white;
uniform float shades = 12.0;   // steps between black and white; 1 is black or white
uniform float melt : hint_range(0.0, 1.0) = 0.0;
uniform float hot : hint_range(0.0, 1.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 foot = vec3(0.0); // where it stands, world

varying flat vec3 tint;
varying flat float own;

void vertex() {
	own = INSTANCE_CUSTOM.z;
	vec3 c = pow(textureLod(albedo_tex, INSTANCE_CUSTOM.xy, 3.0).rgb, vec3(1.0 / 2.2));
	if (shades < 1.5) {
		float l = dot(c, vec3(0.35, 0.5, 0.15));
		c = vec3(step(0.22 + own * 0.45, l)) * vec3(1.0, 0.97, 0.9);
	} else {
		c = floor(c * shades + 0.5) / shades;
	}
	tint = pow(max(c, vec3(0.025)), vec3(2.2));
	float k = smoothstep(0.0, 1.0, clamp(melt * 1.7 - own * 0.7, 0.0, 1.0));
	VERTEX.y = foot.y + mix(VERTEX.y - foot.y, (VERTEX.y - foot.y) * 0.03 + 0.05 + own * 0.08, k);
	VERTEX.xz = foot.xz + (VERTEX.xz - foot.xz) * (1.0 + 0.55 * k);
}

void fragment() {
	vec2 f = fract(UV * vec2(3.0, 2.0)); // BoxMesh lays its six faces out in 3 x 2
	float rim = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
	ALBEDO = tint * mix(0.45, 1.0, smoothstep(0.0, 0.07, rim));
	ROUGHNESS = 0.55;
	METALLIC = shades < 1.5 ? 0.0 : 0.35;
	vec3 glow = mix(vec3(1.0, 0.16, 0.02), vec3(1.0, 0.62, 0.2), clamp(hot * 1.3 - own * 0.5, 0.0, 1.0));
	EMISSION = glow * hot * (2.2 + own * 1.6) + vec3(1.0, 0.85, 0.75) * flash * 1.6;
}
