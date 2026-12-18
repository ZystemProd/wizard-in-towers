class_name FireballImpactFx
extends Node3D
## Everything the senses get when a Fireball lands, and the whoosh when it is
## cast. One instance lives in Main.tscn under World; it listens to the
## GameEvents bus and owns no gameplay.
##
##   fireball_detonated -> flash + light, fire burst, ground dust ring and
##                         shockwave, smoke column, lasting scorch, boom
##   spell_cast         -> launch whoosh (Fireball only)
##
## Everything is generated in code (CPU particles, plain meshes, synthesised
## AudioStreamWAV), so it runs under the headless dummy renderer and needs no
## asset files. A real effect replaces the _spawn_* functions; the listener
## side is the seam.
##
## WHY SO LARGE
##   The player watches from a tower 60-90 m up, usually 400-1200 m from the
##   impact, through the WorldEnvironment haze that greys distant things. A
##   6 m blast is a few pixels out there, so every element is scaled well past
##   the real radius and the smoke is dark and tall to contrast with the haze.

@export_group("Scale")
## Fire and flash size as a multiple of the blast radius.
@export var fire_scale: float = 2.6
## How far the dust ring races, as a multiple of the blast radius.
@export var shockwave_reach: float = 2.0
## Smoke column height in metres at scale 1.
@export var smoke_height: float = 90.0
## Extra size per soldier hit and per kill. A blast that killed three should
## look bigger than one in empty grass.
@export var scale_per_hit: float = 0.04
@export var scale_per_kill: float = 0.09
## Upper bound on that growth.
@export var max_extra_scale: float = 0.8

@export_group("Colours")
@export var flash_colour: Color = Color(1.0, 0.85, 0.5)
@export var fire_colour: Color = Color(1.0, 0.45, 0.1)
@export var smoke_colour: Color = Color(0.09, 0.08, 0.08)
@export var dust_colour: Color = Color(0.62, 0.5, 0.36)

@export_group("Light")
@export var flash_energy: float = 18.0
@export var flash_time: float = 0.3

@export_group("Scorch")
## Marks kept for the rest of the match; the oldest is removed beyond this.
@export var scorch_cap: int = 40
## Scorch diameter as a multiple of the blast radius.
@export var scorch_size: float = 3.4
@export_range(0.0, 1.0) var scorch_opacity: float = 0.85

@export_group("Audio")
## Boom loudness at the source, in dB. Positional attenuation then takes it
## down; this plus unit_size keeps it audible at 400+ m.
@export var boom_volume_db: float = 12.0
## Metres at which the boom has fallen to half amplitude (inverse falloff).
@export var boom_unit_size: float = 220.0
@export var boom_max_distance: float = 3500.0
## Speed-of-sound lag is distance / this, capped at max_sound_delay. Kept far
## below real so the boom still answers the flash.
@export var sound_delay_per_metre: float = 1500.0
@export var max_sound_delay: float = 0.4
@export var whoosh_volume_db: float = 0.0

const FALLBACK_RADIUS: float = 6.0
const SAMPLE_RATE: int = 22050

var _scorches: Array[MeshInstance3D] = []
var _scorch_texture: Texture2D
var _ring_texture: Texture2D
var _glow_texture: Texture2D
var _booms: Dictionary = {}
var _whoosh: AudioStreamWAV
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_scorch_texture = _radial_texture([0.0, 0.55, 1.0],
			[Color(0, 0, 0, 1), Color(0.02, 0.015, 0.01, 0.75), Color(0, 0, 0, 0)])
	_ring_texture = _radial_texture([0.0, 0.62, 0.86, 1.0],
			[Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	_glow_texture = _radial_texture([0.0, 0.5, 1.0],
			[Color(1, 1, 1, 1), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
	GameEvents.fireball_detonated.connect(_on_detonated)
	GameEvents.spell_cast.connect(_on_spell_cast)


# --- Events ------------------------------------------------------------------

func _on_spell_cast(spell: SpellData, _target: Vector3, _collider: Node) -> void:
	if spell == null or spell.id != SpellLibrary.FIREBALL:
		return
	if _whoosh == null:
		_whoosh = _make_whoosh()
	var player := AudioStreamPlayer.new()
	player.stream = _whoosh
	player.volume_db = whoosh_volume_db
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


func _on_detonated(pos: Vector3, radius: float, _team: int, hits: int, kills: int) -> void:
	if radius <= 0.0:
		radius = FALLBACK_RADIUS
	var extra := minf(hits * scale_per_hit + kills * scale_per_kill, max_extra_scale)
	var s := 1.0 + extra
	var ground := pos
	var terrain := ProceduralTerrain.find_in(get_tree())
	if terrain != null:
		ground.y = terrain.height_at(pos.x, pos.z)

	var root := Node3D.new()
	root.name = "FireballImpact"
	add_child(root)
	root.global_position = ground

	_spawn_flash(root, radius * s)
	_spawn_fire(root, radius * s)
	_spawn_shockwave(root, radius * s)
	_spawn_smoke(root, radius * s, s)
	_spawn_boom(root, ground, kills, s)
	_spawn_scorch(ground, radius * s, terrain)

	# Longest thing in the root is the smoke (~6 s) or a delayed boom.
	get_tree().create_timer(10.0).timeout.connect(root.queue_free)


# --- Visual pieces -----------------------------------------------------------

func _spawn_flash(root: Node3D, r: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = flash_colour
	light.light_energy = flash_energy
	light.omni_range = r * 8.0
	light.position.y = r * 0.6
	root.add_child(light)

	var material := _unshaded(flash_colour, true)
	material.albedo_color = Color(flash_colour, 1.0)
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 16
	ball.rings = 8
	ball.material = material
	var mesh := _mesh(root, ball)
	mesh.position.y = r * 0.5
	mesh.scale = Vector3.ONE * r * 0.5

	var tween := root.create_tween().set_parallel(true)
	tween.tween_property(light, "light_energy", 0.0, flash_time).set_ease(Tween.EASE_OUT)
	tween.tween_property(mesh, "scale", Vector3.ONE * r * fire_scale, flash_time)\
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(material, "albedo_color:a", 0.0, flash_time)
	tween.chain().tween_callback(mesh.queue_free)
	tween.tween_callback(light.queue_free)


func _spawn_fire(root: Node3D, r: float) -> void:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.65, 1.0))
	ramp.set_color(1, Color(0.1, 0.05, 0.03, 0.0))
	ramp.add_point(0.25, Color(fire_colour, 0.95))
	ramp.add_point(0.6, Color(fire_colour.darkened(0.5), 0.6))

	var p := _particles(root, _puff_mesh(r * 3.2, true), 70, 1.3, ramp, _grow_curve(0.5, 1.5))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = r * 0.5
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = r * 1.0
	p.initial_velocity_max = r * 3.0
	p.gravity = Vector3(0, r * 0.8, 0)
	p.damping_min = r * 0.8
	p.damping_max = r * 1.4
	p.position.y = r * 0.3
	p.emitting = true


func _spawn_shockwave(root: Node3D, r: float) -> void:
	var reach := r * shockwave_reach
	# Dust kicked up at the front: a ring of puffs thrown outward along the
	# ground. radial_accel integrates to ~reach over the lifetime.
	var life := 1.1
	var ramp := Gradient.new()
	ramp.set_color(0, Color(dust_colour, 0.0))
	ramp.set_color(1, Color(dust_colour, 0.0))
	ramp.add_point(0.15, Color(dust_colour, 0.8))
	ramp.add_point(0.6, Color(dust_colour.darkened(0.15), 0.45))
	var d := _particles(root, _puff_mesh(r * 3.0, false), 48, life, ramp, _grow_curve(0.6, 1.8))
	d.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	d.emission_ring_axis = Vector3.UP
	d.emission_ring_radius = r * 0.5
	d.emission_ring_inner_radius = r * 0.4
	d.emission_ring_height = 0.5
	d.direction = Vector3.UP
	d.spread = 8.0
	d.initial_velocity_min = 2.0
	d.initial_velocity_max = 5.0
	d.radial_accel_min = 2.0 * reach / (life * life) * 0.9
	d.radial_accel_max = 2.0 * reach / (life * life) * 1.1
	d.gravity = Vector3(0, 1.0, 0)
	d.position.y = 1.0
	d.emitting = true

	# The shock front itself: a thin bright ring that sweeps out and fades.
	var material := _unshaded(Color(1.0, 0.92, 0.75, 0.8), false)
	material.albedo_texture = _ring_texture
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	quad.orientation = PlaneMesh.FACE_Y
	quad.material = material
	var ring := _mesh(root, quad)
	ring.position.y = 1.5
	ring.scale = Vector3.ONE * r * 0.3
	var tween := root.create_tween().set_parallel(true)
	tween.tween_property(ring, "scale", Vector3.ONE * reach, 0.8)\
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.8).set_delay(0.15)
	tween.chain().tween_callback(ring.queue_free)


func _spawn_smoke(root: Node3D, r: float, s: float) -> void:
	var life := 7.0
	var height := smoke_height * s
	var rise := height / life
	var ramp := Gradient.new()
	ramp.set_color(0, Color(smoke_colour, 0.0))
	ramp.set_color(1, Color(smoke_colour.lightened(0.15), 0.0))
	ramp.add_point(0.08, Color(smoke_colour, 1.0))
	ramp.add_point(0.7, Color(smoke_colour.lightened(0.08), 0.95))
	# Puffs are far bigger than the blast so the column reads as one mass
	# from half a kilometre away.
	var p := _particles(root, _puff_mesh(r * 5.0, false), 90, life, ramp, _grow_curve(0.7, 2.2))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = r * 0.7
	p.direction = Vector3.UP
	p.spread = 12.0
	p.initial_velocity_min = rise * 0.7
	p.initial_velocity_max = rise * 1.5
	p.damping_min = 0.0
	p.damping_max = rise * 0.08
	p.gravity = Vector3.ZERO
	# Spread births over time so it is a column, not a ball.
	p.explosiveness = 0.25
	p.randomness = 0.6
	p.emitting = true


func _spawn_scorch(ground: Vector3, r: float, terrain: ProceduralTerrain) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = _scorch_texture
	material.albedo_color = Color(1, 1, 1, scorch_opacity)
	material.render_priority = -1
	var quad := QuadMesh.new()
	quad.orientation = PlaneMesh.FACE_Y
	quad.size = Vector2.ONE * r * scorch_size
	quad.material = material
	var mark := MeshInstance3D.new()
	mark.name = "Scorch"
	mark.mesh = quad
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mark)

	# Lie on the slope, not flat, so a mark on a hillside does not sink.
	var normal := Vector3.UP
	if terrain != null:
		var e := 2.0
		normal = Vector3(
				terrain.height_at(ground.x - e, ground.z) - terrain.height_at(ground.x + e, ground.z),
				2.0 * e,
				terrain.height_at(ground.x, ground.z - e) - terrain.height_at(ground.x, ground.z + e)).normalized()
	var basis := Basis(Quaternion(Vector3.UP, normal)) * Basis(Vector3.UP, _rng.randf() * TAU)
	basis = basis.scaled_local(Vector3(_rng.randf_range(0.85, 1.2), 1.0, _rng.randf_range(0.85, 1.2)))
	mark.global_transform = Transform3D(basis, ground + normal * 0.15)

	_scorches.append(mark)
	while _scorches.size() > scorch_cap:
		var old: MeshInstance3D = _scorches.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _spawn_boom(root: Node3D, ground: Vector3, kills: int, s: float) -> void:
	var tier := clampi(kills, 0, 2)
	if not _booms.has(tier):
		_booms[tier] = _make_boom(tier)
	var player := AudioStreamPlayer3D.new()
	player.stream = _booms[tier]
	player.volume_db = boom_volume_db + minf((s - 1.0) * 6.0, 4.0)
	player.unit_size = boom_unit_size
	player.max_distance = boom_max_distance
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.max_db = 9.0
	# Distance low-pass would muffle exactly the rumble that should carry.
	player.attenuation_filter_cutoff_hz = 20500.0
	player.position.y = 2.0
	root.add_child(player)

	var delay := 0.0
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		delay = minf(cam.global_position.distance_to(ground) / sound_delay_per_metre, max_sound_delay)
	if delay > 0.02:
		get_tree().create_timer(delay).timeout.connect(player.play)
	else:
		player.play()


# --- Helpers -----------------------------------------------------------------

func _unshaded(colour: Color, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = colour
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


func _mesh(parent: Node, mesh: Mesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


## A billboarded soft-disc quad for particles, tinted by the colour ramp.
func _puff_mesh(size: float, additive: bool) -> QuadMesh:
	var m := _unshaded(Color.WHITE, additive)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _glow_texture
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	q.material = m
	return q


func _particles(parent: Node3D, mesh: Mesh, amount: int, life: float,
		ramp: Gradient, scale_curve: Curve) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.9
	p.local_coords = false
	p.color_ramp = ramp
	p.scale_amount_curve = scale_curve
	p.emitting = false
	parent.add_child(p)
	return p


func _grow_curve(from: float, to: float) -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, from))
	c.add_point(Vector2(1.0, to))
	return c


func _radial_texture(offsets: Array, colours: Array) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colours)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 128
	t.height = 128
	return t


# --- Synthesised sound -------------------------------------------------------

## Low noise burst with a hard attack over a falling sine thump and a long,
## darkening rumble. `tier` 0 is a miss, 2 a blast that killed several.
func _make_boom(tier: int) -> AudioStreamWAV:
	var length := 1.6 + 0.8 * tier
	var n := int(length * SAMPLE_RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234 + tier
	var low := 0.0
	var low2 := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		# Noise through two one-pole low-passes whose cutoff falls with time:
		# bright crack first, then rumble.
		var cutoff := lerpf(0.35, 0.015, clampf(t / 0.6, 0.0, 1.0))
		var white := rng.randf_range(-1.0, 1.0)
		low += (white - low) * cutoff
		low2 += (low - low2) * cutoff
		var noise_env := minf(t / 0.004, 1.0) * exp(-t * (2.6 - 0.5 * tier))
		var crack_env := exp(-t * 40.0)
		var freq := 28.0 + 70.0 * exp(-t * 7.0)
		phase += TAU * freq / SAMPLE_RATE
		var thump := sin(phase) * minf(t / 0.003, 1.0) * exp(-t * 3.2)
		var v := low2 * 3.2 * noise_env + (white - low) * 0.5 * crack_env + thump * 0.9
		v = tanh(v * 1.4)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	return _wav(data)


## Short rising-then-falling air rush for the cast.
func _make_whoosh() -> AudioStreamWAV:
	var length := 0.5
	var n := int(length * SAMPLE_RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var low := 0.0
	var band := 0.0
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var k := t / length
		# Band-ish noise: a low-passed signal minus a slower one, with the
		# pass-band sweeping up as the ball leaves the hand.
		var cutoff := lerpf(0.04, 0.3, k)
		var white := rng.randf_range(-1.0, 1.0)
		low += (white - low) * cutoff
		band += (low - band) * cutoff * 0.3
		var env := minf(t / 0.03, 1.0) * pow(1.0 - k, 1.6) * sin(minf(k * 3.0, 1.0) * PI * 0.5)
		var v := (low - band) * 4.0 * env
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 28000.0))
	return _wav(data)


func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SAMPLE_RATE
	w.stereo = false
	w.data = data
	return w
