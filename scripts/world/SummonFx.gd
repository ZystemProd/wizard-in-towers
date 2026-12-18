class_name SummonFx
extends Node3D
## The summoning effect: when a squad is paid for, a glowing rune circle opens on
## the ground at the summon point, a column of light rises out of it, and at the
## moment the squad appears the whole thing bursts. Built from the
## GameEvents.squad_summon_started signal; one instance in Main.tscn does every
## summon for both sides. Effects free themselves after the burst.
##
## CONTRACT: put one SummonFx anywhere under World. It needs no other wiring.
## Uses GameEvents, so headless --script tests must not name this class.
##
## READABILITY. The player summons from a tower 600 m+ from the enemy muster, so
## the column is the thing that reads: 12 m wide at the foot, 200 m tall, with a
## bright core. The circle (14 m across) is for the near field and for the
## squad's feet. Tuned by eye against the tower view at 600 m.
##
## SOUND. A soft rising shimmer for `delay` seconds and a low thump with a bell
## on the burst, synthesised in code like FireballSound (no audio files), mono
## 22.05 kHz, soft-clipped. Cached per delay. Distance attenuation is the
## AudioStreamPlayer3D's.

const FRIENDLY_COLOR := Color(0.30, 0.55, 1.0)
const ENEMY_COLOR := Color(1.0, 0.32, 0.22)

## Radius of the rune circle on the ground, metres. A squad stands in about 12 m.
@export var circle_radius: float = 7.0
## Height of the light column, metres.
@export var column_height: float = 200.0
## Radius of the column at its foot and at the top, metres.
@export var column_foot_radius: float = 6.0
@export var column_top_radius: float = 3.5
## Seconds the effect lingers after the burst before it frees itself.
@export var afterglow: float = 1.1
@export_group("Sound")
@export var sound_enabled: bool = true
@export var sound_volume_db: float = -2.0
## Distance at which the sound is at full volume, metres. Large because the
## summon is usually heard from across the field.
@export var sound_unit_size: float = 60.0
@export var sound_max_distance: float = 2500.0

const CIRCLE_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color = vec4(0.4, 0.6, 1.0, 1.0);
uniform float reveal = 0.0;
uniform float strength = 1.0;
float line(float d, float w) { return 1.0 - smoothstep(0.0, w, abs(d)); }
float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float v = 0.0;
	v += line(r - 0.97, 0.022);
	v += 0.8 * line(r - 0.86, 0.012);
	v += 0.7 * line(r - 0.50, 0.014);
	// Glyph band between the two outer rings, turning slowly.
	float cells = 28.0;
	float c = ((ang + TIME * 0.5) / 6.28318 + 0.5) * cells;
	float id = floor(c);
	float f = fract(c) - 0.5;
	float h = hash(id);
	float len = 0.04 + 0.05 * h;
	float stroke = step(abs(f), 0.09) * step(0.865, r) * step(r, 0.865 + len);
	float bar = step(h, 0.55) * step(abs(f), 0.3) * step(abs(r - 0.905), 0.007);
	v += 0.9 * max(stroke, bar);
	// Hexagram: two triangles turning against the glyph band.
	float s = -TIME * 0.35;
	float apothem = 0.34;
	float m1 = mod(ang + s, 2.0943951);
	float m2 = mod(ang + s + 1.0471976, 2.0943951);
	float t1 = line(r * cos(m1 - 1.0471976) - apothem, 0.014);
	float t2 = line(r * cos(m2 - 1.0471976) - apothem, 0.014);
	v += 0.85 * max(t1, t2) * step(r, 0.72);
	v += 0.14 * step(r, 0.97) * (1.0 - r * 0.6);
	v += 0.7 * exp(-r * r * 20.0) * (0.75 + 0.25 * sin(TIME * 4.0));
	float mask = 1.0 - smoothstep(reveal * 1.04 - 0.1, reveal * 1.04, r);
	mask *= step(r, 1.0);
	ALBEDO = tint.rgb * v * strength * 1.6;
	ALPHA = clamp(mask, 0.0, 1.0);
}
"""

const COLUMN_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color = vec4(0.4, 0.6, 1.0, 1.0);
uniform float rise = 0.0;
uniform float intensity = 1.0;
uniform float column_height = 200.0;
varying float hv;
varying float av;
void vertex() {
	hv = VERTEX.y / column_height + 0.5;
	av = atan(VERTEX.z, VERTEX.x);
}
void fragment() {
	float fres = pow(abs(dot(NORMAL, VIEW)), 1.1);
	float head = 1.0 - smoothstep(rise - 0.05, rise, hv);
	float base = pow(1.0 - hv, 0.55);
	float streak = 0.65 + 0.35 * sin(av * 5.0 + hv * column_height * 0.12 - TIME * 9.0);
	float core = mix(0.35, 1.0, fres);
	vec3 col = mix(tint.rgb, vec3(1.0), fres * 0.55);
	ALBEDO = col * (0.8 + 1.4 * fres) * intensity;
	ALPHA = clamp(core * (0.12 + 0.88 * base) * streak * head * min(intensity, 1.0) * 0.9, 0.0, 1.0);
}
"""

const FLASH_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;
uniform vec4 tint : source_color = vec4(0.4, 0.6, 1.0, 1.0);
uniform float fade = 1.0;
void fragment() {
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 1.5);
	ALBEDO = mix(tint.rgb, vec3(1.0), 0.5) * 2.0;
	ALPHA = fade * (0.35 + 0.5 * (1.0 - fres));
}
"""

const SHOCK_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color = vec4(0.4, 0.6, 1.0, 1.0);
uniform float fade = 1.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ring = 1.0 - smoothstep(0.0, 0.14, abs(r - 0.84));
	ALBEDO = mix(tint.rgb, vec3(1.0), 0.4) * 2.2;
	ALPHA = ring * fade * step(r, 1.0);
}
"""

const SAMPLE_RATE := 22050

static var _shaders: Dictionary = {}
static var _sounds: Dictionary = {}
static var _dot_texture: GradientTexture2D


## One live effect: the nodes it made and where it is in its timeline.
class Effect:
	extends RefCounted
	var root: Node3D
	var team: int = 0
	var delay: float = 3.0
	var t: float = 0.0
	var burst: bool = false
	var circle: MeshInstance3D
	var column: MeshInstance3D
	var flash: MeshInstance3D
	var shock: MeshInstance3D
	var motes: CPUParticles3D
	var sparks: CPUParticles3D
	var light: OmniLight3D
	var voice: AudioStreamPlayer3D


var _effects: Array[Effect] = []


func _ready() -> void:
	GameEvents.squad_summon_started.connect(_on_summon_started)
	# Rendering the sound costs about 100 ms of script; do it once at start, not
	# on the first summon mid-match.
	if sound_enabled:
		_summon_sound.call_deferred(3.0)


func _process(delta: float) -> void:
	for i in range(_effects.size() - 1, -1, -1):
		var fx := _effects[i]
		fx.t += delta
		if _step(fx):
			fx.root.queue_free()
			_effects.remove_at(i)


## Number of effects running, for tests.
func active_count() -> int:
	return _effects.size()


## Starts an effect without the signal, e.g. for a preview.
func spawn(team: int, origin: Vector3, delay: float) -> void:
	_on_summon_started(team, &"", origin, origin, delay)


func _on_summon_started(team: int, _figurine_id: StringName, origin: Vector3, _destination: Vector3, delay: float) -> void:
	var fx := Effect.new()
	fx.team = team
	fx.delay = maxf(delay, 0.3)
	fx.root = Node3D.new()
	fx.root.name = "Summon"
	add_child(fx.root)
	fx.root.global_position = _ground(origin)
	var color := FRIENDLY_COLOR if team == 0 else ENEMY_COLOR
	_build(fx, color)
	_effects.append(fx)
	_step(fx)


## Puts the effect on the terrain under the summon point, if the physics space
## answers; otherwise where the Summoner said.
func _ground(origin: Vector3) -> Vector3:
	if not is_inside_tree():
		return origin
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin + Vector3.UP * 40.0, origin + Vector3.DOWN * 40.0, 1)
	var hit := space.intersect_ray(query)
	return hit["position"] if not hit.is_empty() else origin


func _build(fx: Effect, color: Color) -> void:
	# Rune circle, lying flat a hand above the ground so grass and bumps do not
	# bury it.
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * circle_radius * 2.0
	fx.circle = _shape(fx.root, plane, CIRCLE_SHADER, color)
	fx.circle.position.y = 0.35

	# Column of light: an open cone-ish tube so it works from any side.
	var tube := CylinderMesh.new()
	tube.top_radius = column_top_radius
	tube.bottom_radius = column_foot_radius
	tube.height = column_height
	tube.radial_segments = 24
	tube.rings = 4
	tube.cap_top = false
	tube.cap_bottom = false
	fx.column = _shape(fx.root, tube, COLUMN_SHADER, color)
	fx.column.position.y = column_height * 0.5
	(fx.column.material_override as ShaderMaterial).set_shader_parameter("column_height", column_height)

	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 20
	ball.rings = 10
	fx.flash = _shape(fx.root, ball, FLASH_SHADER, color)
	fx.flash.position.y = 3.0
	fx.flash.visible = false

	var ring_plane := PlaneMesh.new()
	ring_plane.size = Vector2.ONE * 2.0
	fx.shock = _shape(fx.root, ring_plane, SHOCK_SHADER, color)
	fx.shock.position.y = 0.5
	fx.shock.visible = false

	fx.motes = _particles(color, 70, 2.2, false)
	fx.motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	fx.motes.emission_sphere_radius = circle_radius * 0.8
	fx.motes.direction = Vector3.UP
	fx.motes.spread = 6.0
	fx.motes.initial_velocity_min = 6.0
	fx.motes.initial_velocity_max = 14.0
	fx.motes.gravity = Vector3.ZERO
	fx.motes.scale_amount_min = 0.5
	fx.motes.scale_amount_max = 1.1
	fx.motes.position.y = 0.4
	fx.root.add_child(fx.motes)

	fx.sparks = _particles(color, 90, 1.5, true)
	fx.sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fx.sparks.emission_sphere_radius = 2.0
	fx.sparks.direction = Vector3.UP
	fx.sparks.spread = 70.0
	fx.sparks.initial_velocity_min = 8.0
	fx.sparks.initial_velocity_max = 26.0
	fx.sparks.gravity = Vector3(0, -7.0, 0)
	fx.sparks.scale_amount_min = 0.7
	fx.sparks.scale_amount_max = 1.6
	fx.sparks.position.y = 1.0
	fx.sparks.emitting = false
	fx.root.add_child(fx.sparks)

	fx.light = OmniLight3D.new()
	fx.light.light_color = color.lightened(0.25)
	fx.light.omni_range = 36.0
	fx.light.light_energy = 0.0
	fx.light.position.y = 4.0
	fx.light.shadow_enabled = false
	fx.root.add_child(fx.light)

	if sound_enabled:
		fx.voice = AudioStreamPlayer3D.new()
		fx.voice.stream = _summon_sound(fx.delay)
		fx.voice.volume_db = sound_volume_db
		fx.voice.unit_size = sound_unit_size
		fx.voice.max_distance = sound_max_distance
		fx.voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_LOGARITHMIC
		fx.voice.max_db = 0.0
		fx.voice.attenuation_filter_cutoff_hz = 7000.0
		fx.voice.position.y = 3.0
		fx.root.add_child(fx.voice)
		fx.voice.play()


## Advances one effect to time fx.t. True when it is finished.
func _step(fx: Effect) -> bool:
	var u := fx.t / fx.delay
	var p := clampf(u, 0.0, 1.0)
	var circle_mat := fx.circle.material_override as ShaderMaterial
	var column_mat := fx.column.material_override as ShaderMaterial
	if not fx.burst:
		var open := clampf(fx.t / minf(0.8, fx.delay * 0.3), 0.0, 1.0)
		circle_mat.set_shader_parameter("reveal", 1.0 - pow(1.0 - open, 3.0))
		circle_mat.set_shader_parameter("strength", 0.55 + 0.7 * p)
		var climb := smoothstep(0.08, 0.85, p)
		column_mat.set_shader_parameter("rise", climb * 1.05)
		column_mat.set_shader_parameter("intensity", 0.5 + 0.6 * p)
		fx.light.light_energy = 0.4 + 5.0 * p
		if fx.t >= fx.delay:
			_burst(fx)
		return false

	var a := fx.t - fx.delay
	# Flash and shockwave die in half a second; the column and circle in the afterglow.
	var quick := clampf(a / 0.5, 0.0, 1.0)
	var slow := clampf(a / afterglow, 0.0, 1.0)
	fx.flash.scale = Vector3.ONE * lerpf(2.0, 11.0, 1.0 - pow(1.0 - quick, 2.0))
	(fx.flash.material_override as ShaderMaterial).set_shader_parameter("fade", 1.0 - quick)
	fx.shock.scale = Vector3.ONE * lerpf(circle_radius * 0.5, circle_radius * 2.4, 1.0 - pow(1.0 - quick, 2.0))
	(fx.shock.material_override as ShaderMaterial).set_shader_parameter("fade", (1.0 - quick) * 0.9)
	column_mat.set_shader_parameter("intensity", lerpf(3.0, 0.0, slow))
	circle_mat.set_shader_parameter("strength", lerpf(2.2, 0.0, slow))
	fx.light.light_energy = lerpf(24.0, 0.0, pow(slow, 0.6))
	return a >= afterglow + 0.3 and (fx.voice == null or not fx.voice.playing)


func _burst(fx: Effect) -> void:
	fx.burst = true
	fx.flash.visible = true
	fx.shock.visible = true
	fx.motes.emitting = false
	fx.sparks.emitting = true
	(fx.column.material_override as ShaderMaterial).set_shader_parameter("rise", 1.2)


func _shape(parent: Node3D, mesh: Mesh, shader_code: String, color: Color) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	var material := ShaderMaterial.new()
	material.shader = _shader(shader_code)
	material.set_shader_parameter("tint", color)
	inst.material_override = material
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Always in the frame when the column is: a 200 m mesh has a huge AABB anyway.
	inst.extra_cull_margin = 50.0
	parent.add_child(inst)
	return inst


static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var shader := Shader.new()
		shader.code = code
		_shaders[code] = shader
	return _shaders[code]


func _particles(color: Color, amount: int, lifetime: float, one_shot: bool) -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.one_shot = one_shot
	particles.explosiveness = 0.95 if one_shot else 0.0
	particles.local_coords = false
	particles.draw_order = CPUParticles3D.DRAW_ORDER_INDEX
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.9
	particles.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = _dot()
	material.albedo_color = color.lightened(0.3) * 1.5
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = false
	particles.material_override = material
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.0))
	ramp.add_point(0.15, Color(1, 1, 1, 1.0))
	ramp.set_color(1, Color(1, 1, 1, 0.0))
	particles.color_ramp = ramp
	return particles


static func _dot() -> Texture2D:
	if _dot_texture == null:
		_dot_texture = GradientTexture2D.new()
		_dot_texture.width = 32
		_dot_texture.height = 32
		_dot_texture.fill = GradientTexture2D.FILL_RADIAL
		_dot_texture.fill_from = Vector2(0.5, 0.5)
		_dot_texture.fill_to = Vector2(0.5, 0.0)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot_texture.gradient = g
	return _dot_texture


# ---------------------------------------------------------------- sound

## The summon sound for a given delay, rendered once. Rises for `delay`
## seconds (a shimmering chord climbing about an octave and a half), then a low
## thump and a bell for the burst. Pass the same delay and get the same stream.
static func _summon_sound(delay: float) -> AudioStreamWAV:
	var key := int(round(delay * 10.0))
	if _sounds.has(key):
		return _sounds[key]
	var tail := 1.6
	var total := int((delay + tail) * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(total)
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var phase := 0.0
	var thump_phase := 0.0
	var noise_lp := 0.0
	var peak := 0.0001
	for i in total:
		var t := float(i) / SAMPLE_RATE
		var s := 0.0
		if t < delay:
			var q := t / delay
			var freq := 140.0 * (1.0 + 2.1 * q * q)
			phase += TAU * freq / SAMPLE_RATE
			var amp := pow(q, 1.4) * 0.5 * (1.0 + 0.25 * sin(TAU * 6.0 * t))
			s += amp * (sin(phase) * 0.55 + sin(phase * 1.5) * 0.28 + sin(phase * 2.01) * 0.17)
			noise_lp += (rng.randf_range(-1.0, 1.0) - noise_lp) * 0.2
			s += noise_lp * amp * 0.18
		else:
			var a := t - delay
			thump_phase += TAU * (42.0 + 80.0 * exp(-9.0 * a)) / SAMPLE_RATE
			s += sin(thump_phase) * exp(-3.5 * a) * 0.9
			s += sin(TAU * 660.0 * a) * exp(-3.0 * a) * 0.30
			s += sin(TAU * 990.0 * a) * exp(-3.6 * a) * 0.22
			s += sin(TAU * 1320.0 * a) * exp(-4.5 * a) * 0.12
			noise_lp += (rng.randf_range(-1.0, 1.0) - noise_lp) * 0.08
			s += noise_lp * exp(-9.0 * a) * 0.5
		# Short fade in and out so the stream never clicks.
		s *= clampf(t * 200.0, 0.0, 1.0) * clampf(((delay + tail) - t) * 20.0, 0.0, 1.0)
		s = tanh(s * 1.4)
		buf[i] = s
		peak = maxf(peak, absf(s))
	var data := PackedByteArray()
	data.resize(total * 2)
	var scale := 0.7 / peak * 32767.0
	for i in total:
		data.encode_s16(i * 2, int(clampf(buf[i] * scale, -32767.0, 32767.0)))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	_sounds[key] = wav
	return wav
