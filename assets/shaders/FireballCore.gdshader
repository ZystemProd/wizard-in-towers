shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, fog_disabled, shadows_disabled;
// Soft glowing ball inside the head shell. Alpha is an inverted Fresnel, so it
// is opaque face-on and fades to nothing at the silhouette: no hard rim.

uniform vec4 core_colour = vec4(2.0, 0.55, 0.12, 1.0);
uniform float fresnel_power = 4.5;

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	ALBEDO = core_colour.rgb;
	ALPHA = pow(facing, fresnel_power);
}
