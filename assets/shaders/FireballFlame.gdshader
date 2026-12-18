shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled, shadows_disabled;
// Flight trail ribbon. UV.x runs along it (0 at the ball, 1 at the tail), UV.y
// across. Alpha is a tileable texture of braided wisps, panned along the
// length, faded out at the tail. Colour runs from HDR yellow to deep red.

uniform sampler2D wisp_tex : repeat_enable, filter_linear;
uniform vec4 head_colour = vec4(3.0, 1.5, 0.2, 1.0);
uniform vec4 tail_colour = vec4(0.7, 0.08, 0.03, 1.0);
uniform float scroll_speed = 2.0;
uniform vec2 uv_scale = vec2(2.5, 1.0);

void fragment() {
	vec2 uv = vec2(UV.x * uv_scale.x + TIME * scroll_speed, UV.y * uv_scale.y);
	float w = texture(wisp_tex, uv).r;
	float u = UV.x;
	ALBEDO = mix(head_colour.rgb, tail_colour.rgb, smoothstep(0.0, 0.9, u));
	// Transparent stop exactly at the end so the tail has no seam.
	ALPHA = clamp(w * 1.6, 0.0, 1.0) * (1.0 - smoothstep(0.35, 1.0, u)) * smoothstep(0.0, 0.04, u + 0.04);
}
