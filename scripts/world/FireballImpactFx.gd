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
@export var smoke_colour: Color = Color(0.58, 0.55, 0.52)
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
## Impact gain in dB. Keep at or below 0: the samples are normalised to 0.7 of
## full scale. Audibility far away comes from the logarithmic falloff.
@export var boom_volume_db: float = 0.0
## Metres at which a blast is at full level; beyond it the level falls 6 dB per
## doubling (logarithmic). 120 m keeps a 1 km blast about -18 dB: far but audible.
@export var boom_unit_size: float = 120.0
@export var boom_max_distance: float = 3500.0
## Speed of sound for the delay between flash and boom, and the cap on it. Real
## speed (343 m/s) is 3 s at 1 km; the cap keeps far blasts from feeling
## disconnected.
@export var speed_of_sound: float = 343.0
@export var max_sound_delay: float = 0.8
@export var whoosh_volume_db: float = 0.0

const FALLBACK_RADIUS: float = 6.0

var _scorches: Array[MeshInstance3D] = []
var _scorch_textures: Array[Texture2D] = []
var _puff_sphere: SphereMesh
var _fire_material: ShaderMaterial
var _smoke_material: ShaderMaterial
var _dust_material: ShaderMaterial
var _glow_texture: Texture2D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	for k in 3:
		_scorch_textures.append(_blob_texture(11 + k * 5, 128, 0.2, 0.2, 0.45))
	_build_puff_assets()
	_glow_texture = _radial_texture([0.0, 0.5, 1.0],
			[Color(1, 1, 1, 1), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
	if DisplayServer.get_name() != "headless":
		_warm_sounds.call_deferred()
	GameEvents.fireball_detonated.connect(_on_detonated)
	GameEvents.spell_cast.connect(_on_spell_cast)


## Renders the sound variants one per frame so no frame hitches on first use.
func _warm_sounds() -> void:
	for step in FireballSound.warm_steps():
		await get_tree().process_frame
		step.call()


# --- Events ------------------------------------------------------------------

func _on_spell_cast(spell: SpellData, _target: Vector3, _collider: Node) -> void:
	if spell == null or spell.id != SpellLibrary.FIREBALL:
		return
	var player := AudioStreamPlayer.new()
	player.stream = FireballSound.cast()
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

	# Longest thing in the root is the smoke (~9 s) or a delayed boom.
	get_tree().create_timer(12.0).timeout.connect(root.queue_free)


## Shared mesh and one material per kind; per-puff state is instance uniforms.
func _build_puff_assets() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 32
	sphere.rings = 16
	_puff_sphere = sphere
	var shader := load("res://assets/shaders/FireballPuff.gdshader") as Shader
	var noise := FireballVisual.shared_noise()
	_fire_material = _puff_material(shader, noise, Color(0.2, 0.17, 0.15), 1.0, 0.0, 0.45, 0.95)
	_smoke_material = _puff_material(shader, noise, smoke_colour, 0.0, 0.9, 0.55, 0.92)
	_dust_material = _puff_material(shader, noise, dust_colour, 0.0, 0.3, 0.4, 0.85)


func _puff_material(shader: Shader, noise: Texture2D, albedo: Color, fire: float,
		under: float, displace: float, alpha: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("noise_tex", noise)
	m.set_shader_parameter("albedo_colour", albedo)
	m.set_shader_parameter("fire_amount", fire)
	m.set_shader_parameter("underglow", under)
	m.set_shader_parameter("displace", displace)
	m.set_shader_parameter("alpha_scale", alpha)
	m.render_priority = 0
	return m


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


## A few expanding HDR fire blobs. They are real lumpy spheres, not quads, and
## they hand over to smoke as heat drains (yellow, orange, dark red, grey).
func _spawn_fire(root: Node3D, r: float) -> void:
	var tween := root.create_tween().set_parallel(true)
	for i in 7:
		var dir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.1, 1.0), _rng.randf_range(-1, 1)).normalized()
		var end_radius := r * fire_scale * _rng.randf_range(0.5, 0.8)
		var puff := _puff(root, _fire_material, r * 0.3, dir * r * 0.4 + Vector3.UP * r * 0.4)
		var dur := _rng.randf_range(0.9, 1.4)
		_animate(tween, puff, dir * r * _rng.randf_range(0.8, 1.6) + Vector3.UP * r * 1.0,
				end_radius, dur, 0.2 * i / 7.0, 1.0, dur * 0.7, 1.0)


## Dust: low, flattened lumpy puffs rolling out along the ground.
func _spawn_shockwave(root: Node3D, r: float) -> void:
	var reach := r * shockwave_reach
	var tween := root.create_tween().set_parallel(true)
	for i in 10:
		var ang := TAU * (float(i) + _rng.randf()) / 10.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var puff := _puff(root, _dust_material, r * 0.5, dir * r * 0.4 + Vector3.UP * r * 0.15)
		puff.scale = Vector3(1.0, 0.4, 1.0) * r * 0.5
		var size := r * _rng.randf_range(1.0, 1.5)
		_animate(tween, puff, dir * reach * _rng.randf_range(0.7, 1.0) + Vector3.UP * r * 0.25,
				size, _rng.randf_range(1.4, 1.9), _rng.randf() * 0.15, 0.0, 0.0, 0.4)


## A column of billows born over about two seconds, each its own size, speed
## and delay, leaning on a random wind and dissolving as it climbs.
func _spawn_smoke(root: Node3D, r: float, s: float) -> void:
	var height := smoke_height * s
	var wind := Vector3(Vector2.from_angle(_rng.randf() * TAU).x, 0.0, Vector2.from_angle(_rng.randf() * TAU).y)
	var tween := root.create_tween().set_parallel(true)
	for i in 16:
		var k := float(i) / 15.0
		var start := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.2, 0.8), _rng.randf_range(-1, 1)) * r * 0.5
		var puff := _puff(root, _smoke_material, r * 0.8, start)
		var rise := height * lerpf(0.3, 1.0, k) * _rng.randf_range(0.85, 1.1)
		var end := start + Vector3.UP * rise + wind * rise * _rng.randf_range(0.1, 0.3)
		end += Vector3(_rng.randf_range(-1, 1), 0.0, _rng.randf_range(-1, 1)) * r * 0.6
		var size := r * _rng.randf_range(1.9, 3.1) * lerpf(0.9, 1.5, k)
		_animate(tween, puff, end, size, _rng.randf_range(5.0, 7.0), k * 1.8 + _rng.randf() * 0.3,
				0.9, 1.2, 1.0)


## One lumpy billow node with its own random seed. Hidden until its delay.
func _puff(root: Node3D, material: ShaderMaterial, radius: float, at: Vector3) -> MeshInstance3D:
	var node := _mesh(root, _puff_sphere)
	node.material_override = material
	node.position = at
	node.scale = Vector3.ONE * radius
	node.set_instance_shader_parameter("seed", _rng.randf() * 10.0)
	node.set_instance_shader_parameter("life", 0.0)
	node.set_instance_shader_parameter("heat", 0.0)
	node.extra_cull_margin = radius * 2.0
	return node


## Moves, grows and dissolves a puff over `dur`. Heat drains from `heat_start`
## to 0 over `heat_time` (0 = never lit). `flatten` squashes Y (dust).
func _animate(tween: Tween, puff: MeshInstance3D, to: Vector3, end_radius: float,
		dur: float, delay: float, heat_start: float, heat_time: float, flatten: float) -> void:
	puff.visible = false
	tween.tween_callback(puff.show).set_delay(delay)
	tween.tween_property(puff, "position", to, dur).set_delay(delay)\
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(puff, "scale", Vector3(1.0, flatten, 1.0) * end_radius, dur).set_delay(delay)\
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_method(func(v: float) -> void:
			if is_instance_valid(puff):
				puff.set_instance_shader_parameter("life", v), 0.0, 1.0, dur).set_delay(delay)\
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	if heat_time > 0.0:
		tween.tween_method(func(v: float) -> void:
				if is_instance_valid(puff):
					puff.set_instance_shader_parameter("heat", v), heat_start, 0.0, heat_time).set_delay(delay)


func _spawn_scorch(ground: Vector3, r: float, terrain: ProceduralTerrain) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = _scorch_textures[_rng.randi() % _scorch_textures.size()]
	material.albedo_color = Color(0.07, 0.055, 0.045, scorch_opacity)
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


func _spawn_boom(root: Node3D, ground: Vector3, _kills: int, s: float) -> void:
	var distance := 0.0
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		distance = cam.global_position.distance_to(ground)
	var band := FireballSound.band_for(distance)
	var player := AudioStreamPlayer3D.new()
	player.stream = FireballSound.impact(_rng.randi() % FireballSound.VARIANTS, band)
	player.pitch_scale = _rng.randf_range(0.95, 1.05)
	player.volume_db = boom_volume_db + minf((s - 1.0) * 3.0, 2.0)
	player.unit_size = boom_unit_size
	player.max_distance = boom_max_distance
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_LOGARITHMIC
	player.max_db = 0.0
	# The far and mid renders are already dark; this adds a little air
	# absorption on top without touching the rumble.
	player.attenuation_filter_cutoff_hz = 6000.0
	player.attenuation_filter_db = -12.0
	player.position.y = 2.0
	root.add_child(player)

	var delay := minf(distance / speed_of_sound, max_sound_delay)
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
