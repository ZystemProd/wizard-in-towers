class_name FireballVisual
extends Node3D
## What a Fireball looks like in flight, in three parts:
##   head   - a teardrop shell of rolling HDR flame (scrolling noise minus a
##            V gradient is its alpha) with a soft inverted-Fresnel core inside
##   trail  - a camera-facing ribbon along the recorded flight path, braided
##            wisps panned along it, HDR yellow to deep red, fading to nothing
##   sparks - a few stretched embers thrown backwards
## Built in code; FireballProjectile instantiates it and keeps the two things
## it needs, `body` (hidden on arrival) and `embers` (its lifetime decides how
## long the projectile lingers).
##
## Colours are above 1.0 so WorldEnvironment glow blooms them; the handoff lists
## the glow settings Main.tscn should have. The node orients itself from its own
## motion, so the flight code never calls into it. A real model replaces this
## node; the seam is `body` and `embers`.
##
## SCALE
##   The camera is 60-90 m up and the ball flies 400-1200 m away, so the head is
##   ~5 m across and ~13 m long and the trail ~4 m wide and ~100 m long.

## Base ball colour (the caster's tint). Set before adding to the tree.
var colour: Color = Color(1.0, 0.45, 0.1)

## Hidden by the projectile on arrival; also stops the trail recording.
var body: Node3D
## Sparks. Its `lifetime` is how long the projectile lingers after landing.
var embers: CPUParticles3D

const TRAIL_TIME: float = 0.4
const TRAIL_HALF_WIDTH: float = 2.8
const TRAIL_MAX_POINTS: int = 48
## Head shell: radius and length (metres). Teardrop, tip forward.
const HEAD_RADIUS: float = 2.4
const HEAD_LENGTH: float = 11.0
const HEAD_RINGS: int = 24
const HEAD_SEGMENTS: int = 20

const HEAD_SHADER := preload("res://assets/shaders/FireballHead.gdshader")
const CORE_SHADER := preload("res://assets/shaders/FireballCore.gdshader")
const TRAIL_SHADER := preload("res://assets/shaders/FireballFlame.gdshader")

## Shared by every ball.
static var _noise: NoiseTexture2D
static var _wisps: ImageTexture

var _ribbon: MeshInstance3D
var _roar: AudioStreamPlayer3D
var _ribbon_mesh: ArrayMesh
## Newest first: { "p": Vector3, "t": float }.
var _history: Array = []
var _clock: float = 0.0
var _last_position: Vector3
var _have_last: bool = false


static func shared_noise() -> NoiseTexture2D:
	if _noise == null:
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.fractal_type = FastNoiseLite.FRACTAL_FBM
		fn.fractal_octaves = 4
		fn.frequency = 0.02
		_noise = NoiseTexture2D.new()
		_noise.noise = fn
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.normalize = true
	return _noise


## Tileable (along X) texture of white braided wisps on black: five sinuous
## strands with noise-varied thickness. Generated once, in code.
static func shared_wisps() -> ImageTexture:
	if _wisps != null:
		return _wisps
	var w := 256
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_L8)
	var fn := FastNoiseLite.new()
	fn.frequency = 0.04
	var strands := 5
	for x in w:
		var fx := float(x) / float(w)
		for y in h:
			var fy := float(y) / float(h)
			var v := 0.0
			for k in strands:
				# Integer cycle counts keep the pattern tileable in X.
				var cycles := float(1 + k % 3)
				var centre := 0.5 + 0.28 * sin(TAU * (fx * cycles + float(k) * 0.37))
				# Noise sampled on a circle in x so thickness also tiles.
				var nx := cos(TAU * fx) * 40.0
				var nz := sin(TAU * fx) * 40.0
				var thick := 0.09 + 0.07 * (fn.get_noise_3d(nx, float(k) * 17.0, nz) + 1.0)
				var d := absf(fy - centre) / thick
				v = maxf(v, clampf(1.0 - d, 0.0, 1.0))
			img.set_pixel(x, y, Color(v, v, v))
	_wisps = ImageTexture.create_from_image(img)
	return _wisps


func _ready() -> void:
	body = Node3D.new()
	body.name = "Body"
	add_child(body)

	var base_head := Color(2.0, 1.3, 0.6)
	var tint_head := Color(colour.r * 2.0, colour.g * 2.4, colour.b * 2.4)
	var head_hdr := base_head.lerp(tint_head, 0.35)
	var core_hdr := Color(colour.r * 2.0, colour.g * 1.2, colour.b * 1.2)
	var trail_head := Color(3.0, 1.5, 0.2).lerp(Color(colour.r * 3.0, colour.g * 3.3, colour.b * 2.0), 0.35)
	var trail_tail := Color(0.7, 0.08, 0.03).lerp(colour.darkened(0.6), 0.3)

	_build_core(body, core_hdr)
	_build_head(body, head_hdr)

	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = colour.lerp(Color(1.0, 0.7, 0.3), 0.4)
	light.light_energy = 5.0
	light.omni_range = 30.0
	light.shadow_enabled = false
	body.add_child(light)

	_ribbon_mesh = ArrayMesh.new()
	_ribbon = MeshInstance3D.new()
	_ribbon.name = "TrailRibbon"
	_ribbon.mesh = _ribbon_mesh
	_ribbon.top_level = true
	_ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ribbon.extra_cull_margin = 200.0
	var tm := ShaderMaterial.new()
	tm.shader = TRAIL_SHADER
	tm.set_shader_parameter("wisp_tex", shared_wisps())
	tm.set_shader_parameter("head_colour", trail_head)
	tm.set_shader_parameter("tail_colour", trail_tail)
	_ribbon.material_override = tm
	add_child(_ribbon)

	embers = _build_sparks(body, head_hdr)
	_build_roar(body)


func _process(delta: float) -> void:
	_clock += delta
	if not body.visible and _roar != null and _roar.playing:
		# Landed: let the roar die away instead of cutting it.
		_roar.volume_db = move_toward(_roar.volume_db, -60.0, delta * 150.0)
		if _roar.volume_db <= -59.0:
			_roar.stop()

	if body.visible:
		var here := body.global_position
		if _have_last:
			var step := here - _last_position
			if step.length_squared() > 0.0001:
				var dir := step.normalized()
				if absf(dir.y) < 0.98:
					# -Z leads, so the +Z spirals trail behind.
					body.look_at(here + dir, Vector3.UP)
		_last_position = here
		_have_last = true
		_history.push_front({"p": here, "t": _clock})
		if _history.size() > TRAIL_MAX_POINTS:
			_history.pop_back()
	while not _history.is_empty() and _clock - _history.back()["t"] > TRAIL_TIME:
		_history.pop_back()
	_rebuild_ribbon()


## Rebuilds the camera-facing trail strip from the recorded path. Tapers to a
## point at the tail; UV.x is age (0 newest, 1 oldest) for the shader.
func _rebuild_ribbon() -> void:
	_ribbon_mesh.clear_surfaces()
	var n := _history.size()
	if n < 2:
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in n:
		var p: Vector3 = _history[i]["p"]
		var age := clampf((_clock - float(_history[i]["t"])) / TRAIL_TIME, 0.0, 1.0)
		var along: Vector3
		if i == 0:
			along = p - (_history[1]["p"] as Vector3)
		else:
			along = (_history[i - 1]["p"] as Vector3) - p
		if along.length_squared() < 0.000001:
			along = Vector3.FORWARD
		var view_dir := Vector3.UP
		if cam != null:
			view_dir = (cam.global_position - p).normalized()
		var side := along.cross(view_dir)
		if side.length_squared() < 0.000001:
			side = Vector3.RIGHT
		side = side.normalized()
		var half := TRAIL_HALF_WIDTH * pow(1.0 - age, 0.8)
		verts.append(p + side * half)
		verts.append(p - side * half)
		uvs.append(Vector2(age, 0.0))
		uvs.append(Vector2(age, 1.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	_ribbon_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)


## A continuous fire roar that rides on the ball, so a ball passing or heading
## away is heard moving (doppler on). Logarithmic falloff, audible a few
## hundred metres out.
func _build_roar(parent: Node3D) -> void:
	_roar = AudioStreamPlayer3D.new()
	_roar.name = "Roar"
	_roar.stream = FireballSound.flight_loop()
	_roar.volume_db = -4.0
	_roar.unit_size = 60.0
	_roar.max_distance = 2500.0
	_roar.attenuation_model = AudioStreamPlayer3D.ATTENUATION_LOGARITHMIC
	_roar.max_db = 0.0
	_roar.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
	_roar.pitch_scale = randf_range(0.95, 1.05)
	parent.add_child(_roar)
	_roar.play()


func _build_core(parent: Node3D, hdr: Color) -> void:
	var m := ShaderMaterial.new()
	m.shader = CORE_SHADER
	m.set_shader_parameter("core_colour", hdr)
	var sphere := SphereMesh.new()
	sphere.radius = HEAD_RADIUS * 0.7
	sphere.height = HEAD_RADIUS * 1.4
	sphere.radial_segments = 20
	sphere.rings = 10
	sphere.material = m
	var node := _mesh(parent, "Core", sphere)
	node.position = Vector3(0, 0, HEAD_RADIUS * 0.4)


## Teardrop shell: a hemisphere at the front (-Z, the travel direction) pulled
## out into a long taper that stays slightly open at the back. V runs 0 (tip)
## to 1 (back); U goes round.
func _build_head(parent: Node3D, hdr: Color) -> void:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var front := 0.22
	for j in HEAD_RINGS + 1:
		var v := float(j) / float(HEAD_RINGS)
		var r: float
		var z: float
		if v < front:
			var a := v / front * PI * 0.5
			r = HEAD_RADIUS * sin(a)
			z = -HEAD_RADIUS * cos(a)
		else:
			var t := (v - front) / (1.0 - front)
			r = HEAD_RADIUS * (0.04 + 0.96 * pow(1.0 - t, 1.2))
			z = t * HEAD_LENGTH
		for i in HEAD_SEGMENTS + 1:
			var u := float(i) / float(HEAD_SEGMENTS)
			var ang := u * TAU
			verts.append(Vector3(cos(ang) * r, sin(ang) * r, z))
			uvs.append(Vector2(u, v))
	var stride := HEAD_SEGMENTS + 1
	for j in HEAD_RINGS:
		for i in HEAD_SEGMENTS:
			var a0 := j * stride + i
			indices.append_array([a0, a0 + stride, a0 + 1, a0 + 1, a0 + stride, a0 + stride + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := ShaderMaterial.new()
	m.shader = HEAD_SHADER
	m.set_shader_parameter("noise_tex", shared_noise())
	m.set_shader_parameter("flame_colour", hdr)
	# Above the core so the shell composites over it.
	m.render_priority = 1
	var node := _mesh(parent, "Head", mesh)
	node.material_override = m


## A few sparks thrown backwards off the head. World space so they
## stay where they were dropped. CPU particles for the headless dummy renderer.
func _build_sparks(parent: Node3D, hdr: Color) -> CPUParticles3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(hdr.r, hdr.g * 0.9, hdr.b * 0.8)
	var dot := GradientTexture2D.new()
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	dot.width = 32
	dot.height = 32
	dot.gradient = Gradient.new()
	dot.gradient.set_color(0, Color.WHITE)
	dot.gradient.set_color(1, Color(1, 1, 1, 0))
	m.albedo_texture = dot
	var quad := QuadMesh.new()
	quad.size = Vector2(0.7, 0.7)
	quad.material = m

	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.0))

	var p := CPUParticles3D.new()
	p.name = "Embers"
	p.mesh = quad
	p.amount = 14
	p.lifetime = 0.4
	p.explosiveness = 0.4
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	p.emission_sphere_radius = HEAD_RADIUS * 0.6
	# Body's +Z is backwards along the flight; the node follows the body.
	p.direction = Vector3(0, 0, 1)
	p.spread = 25.0
	p.initial_velocity_min = 25.0
	p.initial_velocity_max = 50.0
	p.gravity = Vector3.ZERO
	p.scale_amount_min = 1.0
	p.scale_amount_max = 1.5
	p.scale_amount_curve = shrink
	p.emitting = true
	parent.add_child(p)
	return p


func _mesh(parent: Node, node_name: String, mesh: Mesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance
