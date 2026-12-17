// Stylised river water. One opaque surface, no screen reads (cheap on an
// RX 5700 XT). UV.x carries the water depth below the surface in metres,
// written per vertex by ProceduralTerrain; it is negative under dry land.
// Opaque and self-lit on purpose: a see-through ribbon vanished into grass and
// fog from the home tower, and any real specular turned the low sun into a
// white stripe. Sky reflection is faked by a capped fresnel mix instead.
shader_type spatial;
render_mode cull_back, specular_disabled, diffuse_lambert;

uniform vec3 deep_color : source_color = vec3(0.04, 0.20, 0.45);
uniform vec3 mid_color : source_color = vec3(0.16, 0.42, 0.72);
uniform vec3 shallow_color : source_color = vec3(0.34, 0.70, 0.78);
uniform vec3 sky_color : source_color = vec3(0.62, 0.78, 0.95);
uniform vec3 foam_color : source_color = vec3(0.90, 0.96, 0.98);
/// Metres of depth at which the colour is fully deep.
uniform float deep_depth = 2.2;
/// Width of the foam band at the shore, in metres of depth.
uniform float foam_width = 0.28;
/// Ripple scroll speed in m/s, along +x (the river's run).
uniform float flow_speed = 1.6;
uniform float ripple_scale = 0.35;
uniform float ripple_strength = 0.55;
/// Hard ceiling on how much sky the fresnel can mix in, so grazing angles never blow out.
uniform float max_reflection = 0.28;
uniform float self_light = 0.45;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Two scrolling layers at different speeds and angles: reads as flowing
// water with cross-chop, not a texture sliding on a plane.
float ripple_height(vec2 p, float t) {
	vec2 flow = vec2(flow_speed * t, 0.0);
	// Stretch along the flow so ripples read as streaks running downstream.
	vec2 q1 = (p - flow) * vec2(ripple_scale * 0.6, ripple_scale * 1.5);
	vec2 q2 = (p - flow * 0.6) * vec2(ripple_scale * 1.3, ripple_scale * 1.1) + vec2(17.0, 5.0);
	float h = vnoise(q1) * 0.6 + vnoise(q2 * 1.9 + vec2(0.0, t * 0.15)) * 0.4;
	return h;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME;
	vec2 p = world_pos.xz;
	float dist = length(world_pos - CAMERA_POSITION_WORLD);

	// Normal from the ripple height field by finite differences.
	float e = 0.35;
	float h0 = ripple_height(p, t);
	float hx = ripple_height(p + vec2(e, 0.0), t);
	float hz = ripple_height(p + vec2(0.0, e), t);
	// Ripples fade with distance: beyond ~250 m they only alias and shimmer.
	float detail = 1.0 - smoothstep(60.0, 260.0, dist);
	vec2 slope = vec2(h0 - hx, h0 - hz) / e * ripple_strength * detail;
	vec3 n = normalize(vec3(slope.x, 1.0, slope.y));

	float depth = UV.x;
	float dk = clamp(depth / deep_depth, 0.0, 1.0);
	vec3 col = mix(shallow_color, mid_color, smoothstep(0.0, 0.45, dk));
	col = mix(col, deep_color, smoothstep(0.35, 1.0, dk));

	// Large slow colour drift so a long reach is not one flat value.
	float drift = vnoise(p * 0.02 + vec2(TIME * 0.02, 0.0));
	col *= 0.9 + 0.2 * drift;

	// Ripple crests catch the light, troughs darken a touch.
	col *= 0.88 + 0.35 * h0 * (0.4 + 0.6 * detail);

	// Capped fresnel sky reflection, bent by the ripple normal.
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_pos);
	float fres = pow(1.0 - clamp(dot(n, view), 0.0, 1.0), 4.0);
	col = mix(col, sky_color, clamp(fres, 0.0, 1.0) * max_reflection);

	// Shoreline foam: a broken band where the water is shallower than foam_width.
	float breakup = vnoise(p * 0.9 + vec2(t * 0.35, 0.0)) * 0.6 + vnoise(p * 2.3 - vec2(t * 0.2, 0.0)) * 0.4;
	float edge = foam_width * (0.5 + breakup);
	float foam = 1.0 - smoothstep(edge * 0.4, edge, depth);
	// Soft pale band just outside the foam, a wet-shallows cue.
	float band = 1.0 - smoothstep(0.0, 0.9, depth);
	col = mix(col, shallow_color * 1.1, band * 0.25);
	col = mix(col, foam_color, foam * 0.85);

	ALBEDO = col;
	EMISSION = col * self_light;
	ROUGHNESS = 0.6;
	SPECULAR = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
