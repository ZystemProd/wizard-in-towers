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
## Boom gain in dB. Keep at or below 0: the sample is normalised and gain
## above that clipped. Audibility at 400+ m comes from unit_size.
@export var boom_volume_db: float = 0.0
## Metres at which the boom has fallen to half amplitude (inverse falloff).
@export var boom_unit_size: float = 700.0
@export var boom_max_distance: float = 3500.0
## Speed-of-sound lag is distance / this, capped at max_sound_delay. Kept far
## below real so the boom still answers the flash.
@export var sound_delay_per_metre: float = 1500.0
@export var max_sound_delay: float = 0.4
@export var whoosh_volume_db: float = 0.0

const FALLBACK_RADIUS: float = 6.0
const SAMPLE_RATE: int = 22050

var _scorches: Array[MeshInstance3D] = []
var _scorch_textures: Array[Texture2D] = []
var _blob_a: Texture2D
var _blob_b: Texture2D
var _ring_texture: Texture2D
var _glow_texture: Texture2D
var _booms: Dictionary = {}
var _whoosh: AudioStreamWAV
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	for k in 3:
		_scorch_textures.append(_blob_texture(11 + k * 5, 128, 0.2, 0.2, 0.45))
	_blob_a = _blob_texture(3, 64, 0.16, 0.1, 0.25)
	_blob_b = _blob_texture(8, 64, 0.2, 0.05, 0.3)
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

	# A soft billboard glow, not a solid sphere: no edge to read as a dome.
	var material := _unshaded(Color(flash_colour, 1.0), true)
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.albedo_texture = _glow_texture
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.material = material
	var mesh := _mesh(root, quad)
	mesh.position.y = r * 0.8
	mesh.scale = Vector3.ONE * r * 1.2

	var tween := root.create_tween().set_parallel(true)
	tween.tween_property(light, "light_energy", 0.0, flash_time).set_ease(Tween.EASE_OUT)
	tween.tween_property(mesh, "scale", Vector3.ONE * r * fire_scale * 2.2, flash_time * 1.3)\
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(material, "albedo_color:a", 0.0, flash_time * 1.3)
	tween.chain().tween_callback(mesh.queue_free)
	tween.tween_callback(light.queue_free)


## Billows: many lumpy puffs thrown out at different speeds, each spinning and
## growing by its own amount, so the ball never reads as one shape.
func _spawn_fire(root: Node3D, r: float) -> void:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.65, 0.0))
	ramp.set_color(1, Color(0.12, 0.06, 0.03, 0.0))
	ramp.add_point(0.08, Color(1.0, 0.85, 0.5, 0.95))
	ramp.add_point(0.3, Color(fire_colour, 0.85))
	ramp.add_point(0.65, Color(fire_colour.darkened(0.55), 0.45))

	var p := _particles(root, _puff_mesh(r * 4.0, true, _blob_a), 110, 1.5, ramp, _grow_curve(0.4, 1.7))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = r * 0.6
	p.direction = Vector3.UP
	p.spread = 110.0
	p.initial_velocity_min = r * 0.6
	p.initial_velocity_max = r * 4.5
	p.gravity = Vector3(0, r * 1.2, 0)
	p.damping_min = r * 0.6
	p.damping_max = r * 2.0
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -140.0
	p.angular_velocity_max = 140.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.5
	p.explosiveness = 0.75
	p.randomness = 1.0
	p.position.y = r * 0.4
	p.emitting = true


func _spawn_shockwave(root: Node3D, r: float) -> void:
	var reach := r * shockwave_reach
	var life := 1.5
	var ramp := Gradient.new()
	ramp.set_color(0, Color(dust_colour, 0.0))
	ramp.set_color(1, Color(dust_colour, 0.0))
	ramp.add_point(0.12, Color(dust_colour.lightened(0.1), 0.85))
	ramp.add_point(0.55, Color(dust_colour, 0.55))
	var d := _particles(root, _puff_mesh(r * 5.0, false, _blob_b), 80, life, ramp, _grow_curve(0.5, 2.0))
	d.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	d.emission_ring_axis = Vector3.UP
	d.emission_ring_radius = r * 0.6
	d.emission_ring_inner_radius = r * 0.3
	d.emission_ring_height = 1.0
	d.direction = Vector3.UP
	d.spread = 20.0
	d.initial_velocity_min = 1.0
	d.initial_velocity_max = 6.0
	var a := 2.0 * reach / (life * life)
	d.radial_accel_min = a * 0.5
	d.radial_accel_max = a * 1.4
	d.gravity = Vector3(0, 1.5, 0)
	d.angle_min = 0.0
	d.angle_max = 360.0
	d.angular_velocity_min = -50.0
	d.angular_velocity_max = 50.0
	d.scale_amount_min = 0.6
	d.scale_amount_max = 1.4
	d.explosiveness = 0.6
	d.randomness = 1.0
	d.position.y = 2.0
	d.emitting = true

	# The shock front: a thin ring that sweeps out and fades. Ragged so it is
	# not a perfect circle.
	var material := _unshaded(Color(1.0, 0.92, 0.75, 0.7), false)
	material.albedo_texture = _ring_texture
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	quad.orientation = PlaneMesh.FACE_Y
	quad.material = material
	var ring := _mesh(root, quad)
	ring.position.y = 1.5
	ring.rotation.y = _rng.randf() * TAU
	ring.scale = Vector3.ONE * r * 0.3
	var tween := root.create_tween().set_parallel(true)
	tween.tween_property(ring, "scale", Vector3(reach, 1.0, reach * _rng.randf_range(0.85, 1.0)), 0.9)\
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.8).set_delay(0.1)
	tween.chain().tween_callback(ring.queue_free)


## A column that churns and leans: puffs born over a couple of seconds, each
## spinning and growing differently, drifting on a random wind.
func _spawn_smoke(root: Node3D, r: float, s: float) -> void:
	var life := 7.5
	var height := smoke_height * s
	var rise := height / life
	var ramp := Gradient.new()
	ramp.set_color(0, Color(smoke_colour, 0.0))
	ramp.set_color(1, Color(smoke_colour.lightened(0.2), 0.0))
	ramp.add_point(0.07, Color(smoke_colour, 0.95))
	ramp.add_point(0.45, Color(smoke_colour.lightened(0.06), 0.9))
	ramp.add_point(0.8, Color(smoke_colour.lightened(0.14), 0.5))
	var p := _particles(root, _puff_mesh(r * 5.0, false, _blob_a), 150, life, ramp, _grow_curve(0.6, 2.3))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = r * 0.8
	p.direction = Vector3.UP
	p.spread = 22.0
	p.initial_velocity_min = rise * 0.5
	p.initial_velocity_max = rise * 1.7
	p.damping_min = 0.0
	p.damping_max = rise * 0.1
	var wind := Vector2.from_angle(_rng.randf() * TAU) * rise * _rng.randf_range(0.04, 0.12)
	p.gravity = Vector3(wind.x, 0.0, wind.y)
	p.tangential_accel_min = -rise * 0.15
	p.tangential_accel_max = rise * 0.15
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -35.0
	p.angular_velocity_max = 35.0
	p.scale_amount_min = 0.55
	p.scale_amount_max = 1.5
	p.explosiveness = 0.12
	p.randomness = 1.0
	p.emitting = true


func _spawn_scorch(ground: Vector3, r: float, terrain: ProceduralTerrain) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = _scorch_textures[_rng.randi() % _scorch_textures.size()]
	material.albedo_color = Color(0.03, 0.025, 0.02, scorch_opacity)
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
	# Loudness comes from the wide unit_size, not gain: the sample is
	# normalised to 0.7 full scale and boosting past 0 dB clipped it.
	player.volume_db = boom_volume_db + minf((s - 1.0) * 3.0, 2.0)
	player.unit_size = boom_unit_size
	player.max_distance = boom_max_distance
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.max_db = 0.0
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


## A soft billboard quad for particles, tinted by the colour ramp, using one
## of the lumpy blob textures so no puff is a perfect disc.
func _puff_mesh(size: float, additive: bool, tex: Texture2D) -> QuadMesh:
	var m := _unshaded(Color.WHITE, additive)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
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

## Rounded low thump over a warm rumble tail. The noise is low-passed hard (no
## hiss), the attack is a ~12 ms fade-in (no click), and the result is
## normalised to 0.7 of full scale so it cannot clip. `tier` 0 is a miss, 2 a
## blast that killed several.
func _make_boom(tier: int) -> AudioStreamWAV:
	var length := 2.2 + 0.7 * tier
	var n := int(length * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234 + tier
	var l1 := 0.0
	var l2 := 0.0
	var l3 := 0.0
	var phase := 0.0
	var peak := 0.0001
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var fade_in := smoothstep(0.0, 0.012, t)
		# Three cascaded one-pole low-passes: steep roll-off, a dull warm roar.
		var cutoff := lerpf(0.07, 0.012, clampf(t / 1.2, 0.0, 1.0))
		var white := rng.randf_range(-1.0, 1.0)
		l1 += (white - l1) * cutoff
		l2 += (l1 - l2) * cutoff
		l3 += (l2 - l3) * cutoff
		var rumble := l3 * 9.0 * exp(-t * (1.7 - 0.25 * tier))
		var freq := 34.0 + 46.0 * exp(-t * 6.0)
		phase += TAU * freq / SAMPLE_RATE
		var thump := sin(phase) * exp(-t * 2.6)
		var v := (rumble * 0.7 + thump * 0.8) * fade_in
		# Soft saturation rounds peaks instead of clipping them.
		v = tanh(v)
		buf[i] = v
		peak = maxf(peak, absf(v))
	# Fade the last 150 ms so the tail never ends on a step.
	var data := PackedByteArray()
	data.resize(n * 2)
	var tail := int(0.15 * SAMPLE_RATE)
	for i in n:
		var g := 0.7 / peak
		if i > n - tail:
			g *= float(n - i) / tail
		data.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32767.0))
	return _wav(data)


## Soft air rush for the cast: low-passed noise, slow swell, no sharp edge.
func _make_whoosh() -> AudioStreamWAV:
	var length := 0.6
	var n := int(length * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var l1 := 0.0
	var l2 := 0.0
	var l3 := 0.0
	var peak := 0.0001
	for i in n:
		var k := float(i) / n
		var cutoff := lerpf(0.03, 0.14, sin(k * PI))
		var white := rng.randf_range(-1.0, 1.0)
		l1 += (white - l1) * cutoff
		l2 += (l1 - l2) * cutoff
		l3 += (l2 - l3) * cutoff
		# Swell in over ~120 ms, ease out: smooth at both ends.
		var env := smoothstep(0.0, 0.2, k) * pow(1.0 - k, 1.4)
		var v := l3 * env
		buf[i] = v
		peak = maxf(peak, absf(v))
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(buf[i] / peak * 0.5 * 32767.0))
	return _wav(data)


func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SAMPLE_RATE
	w.stereo = false
	w.data = data
	return w


## Lobed, noisy-edged soft blob drawn into an Image. `lobes` sets how uneven the
## outline is; `core` how dense the middle stays; `streaks` adds fine breakup.
func _blob_texture(seed_value: int, size: int, lobes: float, core: float, streaks: float) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 1.0
	var fine := FastNoiseLite.new()
	fine.seed = seed_value + 7
	fine.frequency = 1.0
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var u := (float(x) + 0.5) / size * 2.0 - 1.0
			var v := (float(y) + 0.5) / size * 2.0 - 1.0
			var d := sqrt(u * u + v * v)
			var ang := atan2(v, u)
			var limit := 0.62 + lobes * noise.get_noise_2d(cos(ang) * 1.6, sin(ang) * 1.6) \
					+ lobes * 0.35 * noise.get_noise_2d(cos(ang) * 5.0 + 9.0, sin(ang) * 5.0)
			var a := 1.0 - smoothstep(limit * core, limit, d)
			a *= 1.0 - streaks * (fine.get_noise_2d(u * 3.5, v * 3.5) * 0.5 + 0.5)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)
