shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled, shadows_disabled;
// Shell of the fireball head: a teardrop mesh whose V runs from the tip (0) to
// the open back (1). A scrolling noise minus a V gradient is the alpha, so the
// flame covers the front and erodes into tongues towards the back; the
// gradient also hides the noise texture's hard edges. Colour is HDR raw.

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec4 flame_colour = vec4(2.0, 1.3, 0.6, 1.0);
// Pan in UV units per second; mostly along V so the flame streams backwards.
uniform vec2 pan = vec2(0.1, 3.0);
uniform vec2 noise_scale = vec2(3.0, 0.7);
// How much of the mesh the fire covers: larger = burns off sooner.
uniform float gradient_strength = 1.4;
uniform float bias = 0.1;
uniform float gain = 3.0;

void fragment() {
	vec2 uv = UV * noise_scale - vec2(TIME * pan.x, TIME * pan.y);
	float n = texture(noise_tex, uv).r;
	ALBEDO = flame_colour.rgb;
	ALPHA = clamp((n + bias - UV.y * gradient_strength) * gain, 0.0, 1.0);
}
