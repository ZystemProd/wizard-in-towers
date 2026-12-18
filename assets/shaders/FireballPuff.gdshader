shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_disabled, shadows_disabled;
// One lumpy, lit billow of fire, smoke or dust, drawn on a low-poly sphere.
//
//  - The vertex stage pushes vertices along the normal by 3D-ish noise, and
//    tilts the normal to match, so the silhouette is lumpy, lit like a lumpy
//    thing, and changes over time.
//  - `life` (instance uniform, 0 -> 1) dissolves it from the edges inward by
//    comparing a second noise to a rising threshold.
//  - `heat` (instance uniform, 1 -> 0) drives HDR emission yellow -> orange ->
//    dark red -> nothing. For smoke it is a warm underglow on the lower side
//    only, as if lit by the fire below.
//  - Albedo is lit by the sun, lighter on top, darker beneath: that is the depth.
//  - Alpha fades where the puff meets other geometry (ground) via the depth
//    texture, and softens at the silhouette with a Fresnel term.

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 albedo_colour : source_color = vec4(0.45, 0.41, 0.37, 1.0);
uniform float displace = 0.4;
uniform float lump_scale = 0.45;
uniform float erode_scale = 0.8;
uniform float flow = 0.06;
// 1 for fire blobs (emit everywhere), 0 for smoke and dust (underglow only).
uniform float fire_amount = 0.0;
uniform float underglow = 0.8;
uniform float alpha_scale = 0.95;
uniform float soft_distance = 8.0;

instance uniform float life = 0.0;
instance uniform float heat = 0.0;
instance uniform float seed = 0.0;

varying vec3 lp;

float lump(vec3 p) {
	vec3 q = p * lump_scale + vec3(seed, seed * 0.7, seed * 0.3) + vec3(TIME * flow);
	return 0.5 * (textureLod(noise_tex, q.xy, 0.0).r + textureLod(noise_tex, q.zy + vec2(0.37), 0.0).r);
}

float disp_at(vec3 p) {
	return (lump(p) - 0.5) * displace * (1.0 + life * 0.6);
}

vec3 heat_colour(float h) {
	vec3 yellow = vec3(3.0, 2.2, 0.8);
	vec3 orange = vec3(2.4, 0.9, 0.15);
	vec3 red = vec3(0.7, 0.1, 0.03);
	if (h > 0.66) return mix(orange, yellow, (h - 0.66) / 0.34);
	if (h > 0.33) return mix(red, orange, (h - 0.33) / 0.33);
	return red * (h / 0.33);
}

void vertex() {
	vec3 p = VERTEX;
	float d0 = disp_at(p);
	float e = 0.08;
	vec3 g = vec3(disp_at(p + vec3(e, 0.0, 0.0)) - d0,
			disp_at(p + vec3(0.0, e, 0.0)) - d0,
			disp_at(p + vec3(0.0, 0.0, e)) - d0) / e;
	vec3 n = NORMAL;
	g -= n * dot(g, n);
	NORMAL = normalize(n - g);
	VERTEX = p + n * d0;
	lp = p;
}

void fragment() {
	vec2 t = vec2(TIME * 0.05, TIME * 0.12);
	float er = 0.5 * (texture(noise_tex, lp.xz * erode_scale + vec2(seed) + t).r
			+ texture(noise_tex, lp.xy * erode_scale + vec2(0.5 + seed * 0.3)).r);
	float fres = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float v = er - fres * 0.25 * (0.4 + life);
	float a = smoothstep(life, life + 0.18, v + 0.2);
	a *= 1.0 - pow(fres, 3.0) * 0.6;

	// Soft contact with the ground and anything else behind the puff.
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 sv = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = -sv.z / sv.w;
	float soft = clamp((scene_z + VERTEX.z) / soft_distance, 0.0, 1.0);

	// Lighter on top, darker underneath.
	float shade = mix(0.6, 1.15, clamp(lp.y * 0.5 + 0.5, 0.0, 1.0));
	ALBEDO = albedo_colour.rgb * shade;
	ROUGHNESS = 1.0;
	float under = smoothstep(0.15, -0.7, lp.y);
	EMISSION = heat_colour(heat) * heat * mix(under * underglow, 0.55 + 0.9 * er, fire_amount);
	ALPHA = clamp(a * alpha_scale * soft, 0.0, 1.0);
}
