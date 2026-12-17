class_name FireballProjectile
extends Node3D
## A Fireball in flight, from the caster's tower top to the point it was aimed
## at. Built in code, like Arrow, so it runs before any art exists: an emissive
## core, a soft glow shell, a light, and a CPU particle trail.
##
## It carries no damage of its own. Whoever launches it passes `on_arrive`, and
## that callable is what applies the blast, at the moment the ball lands. This
## keeps the damage rules in one place (SpellEffects) and lets EnemyWizard use
## the same ball purely as a visual, timed to land with its telegraph.
##
## WHY PARAMETRIC, NOT A PHYSICS BODY
##   Same reason as Arrow: the ball crosses up to ~600 m in two seconds, far too
##   fast for a RigidBody3D to be reliable against a 1 km trimesh. The flight is
##   a fixed curve from origin to target, so it always lands exactly where the
##   player aimed and exactly when the timing says.
##
## A real model replaces _build_visual(); it must keep a node that follows the
## curve and a trail that can stop emitting at arrival.

## Ground speed used to size the flight time. 300 m/s puts a shot across the
## whole 400 m mid-field at about 1.3 s and a tower-to-tower lob (~1.2 km) at
## the 2.5 s cap: long enough to see it coming, short enough that the cast
## still feels like a cast and not a mortar.
const SPEED: float = 300.0
## Bounds on the flight, in seconds. The floor keeps a point-blank cast visible
## for more than a few frames; the ceiling keeps long shots snappy.
const MIN_FLIGHT: float = 1.2
const MAX_FLIGHT: float = 2.5
## The arc's peak above the straight line, as a fraction of the distance, and
## its clamp. A gentle lob reads as "thrown" without hiding behind the camera.
const ARC_PER_METRE: float = 0.08
const MIN_ARC: float = 3.0
const MAX_ARC: float = 45.0
## Every ball in flight is in this group, so tests and debug tools can find it.
const GROUP: StringName = &"fireball_projectiles"

## Fired once, on arrival, with the landing point. May be empty.
var on_arrive: Callable
var colour: Color = Color(1.0, 0.45, 0.1)

var _origin: Vector3 = Vector3.ZERO
var _target: Vector3 = Vector3.ZERO
var _arc: float = MIN_ARC
var _flight_time: float = MIN_FLIGHT
var _elapsed: float = 0.0
var _landed: bool = false
var _body: Node3D
var _trail: CPUParticles3D


## Seconds a ball takes to cover `distance` metres.
static func flight_time_for(distance: float) -> float:
	return clampf(distance / SPEED, MIN_FLIGHT, MAX_FLIGHT)


## Creates a ball already in flight. `flight_time` below zero means "work it out
## from the distance". `parent` should be long-lived: a node freed mid-flight
## takes the ball, and its pending blast, with it.
static func launch(parent: Node, from: Vector3, to: Vector3, tint: Color,
		arrive: Callable = Callable(), flight_time: float = -1.0) -> FireballProjectile:
	if parent == null:
		return null
	var ball := FireballProjectile.new()
	ball.name = "Fireball"
	ball.colour = tint
	ball.on_arrive = arrive
	ball._origin = from
	ball._target = to
	var distance := from.distance_to(to)
	ball._flight_time = flight_time if flight_time > 0.0 else flight_time_for(distance)
	ball._arc = clampf(distance * ARC_PER_METRE, MIN_ARC, MAX_ARC)
	parent.add_child(ball)
	ball.global_position = from
	return ball


func _ready() -> void:
	add_to_group(GROUP)
	_build_visual()


func _process(delta: float) -> void:
	if _landed:
		return
	_elapsed += delta
	var t := clampf(_elapsed / _flight_time, 0.0, 1.0)
	global_position = point_at(t)
	if t >= 1.0:
		_land()


## Straight line from origin to target, lifted by a parabola that is zero at
## both ends and `_arc` high in the middle.
func point_at(t: float) -> Vector3:
	var p := _origin.lerp(_target, t)
	p.y += _arc * 4.0 * t * (1.0 - t)
	return p


func flight_time() -> float:
	return _flight_time


func has_landed() -> bool:
	return _landed


## Ends the flight without the blast, e.g. when the match ends mid-air.
func fizzle() -> void:
	if _landed:
		return
	_landed = true
	_finish()


func _land() -> void:
	_landed = true
	global_position = _target
	if on_arrive.is_valid():
		on_arrive.call(_target)
	_finish()


## Hides the ball at once but lets the trail's last puffs fade out in place,
## so the smoke does not vanish the instant the flash appears.
func _finish() -> void:
	remove_from_group(GROUP)
	if _body != null:
		_body.visible = false
	if _trail == null:
		queue_free()
		return
	_trail.emitting = false
	get_tree().create_timer(_trail.lifetime).timeout.connect(queue_free)


func _build_visual() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	# Sized for a camera several hundred metres away: anything under a metre
	# is a pixel at the far end of the field.
	var core_material := StandardMaterial3D.new()
	core_material.albedo_color = colour.lerp(Color(1.0, 0.95, 0.7), 0.5)
	core_material.emission_enabled = true
	core_material.emission = colour.lerp(Color(1.0, 0.9, 0.5), 0.4)
	core_material.emission_energy_multiplier = 6.0
	core_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var core := SphereMesh.new()
	core.radius = 1.1
	core.height = 2.2
	core.radial_segments = 16
	core.rings = 8
	core.material = core_material
	_mesh(_body, "Core", core)

	var glow_material := StandardMaterial3D.new()
	glow_material.albedo_color = Color(colour, 0.35)
	glow_material.emission_enabled = true
	glow_material.emission = colour
	glow_material.emission_energy_multiplier = 3.0
	glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var glow := SphereMesh.new()
	glow.radius = 2.2
	glow.height = 4.4
	glow.radial_segments = 16
	glow.rings = 8
	glow.material = glow_material
	_mesh(_body, "Glow", glow)

	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = colour
	light.light_energy = 4.0
	light.omni_range = 18.0
	light.shadow_enabled = false
	_body.add_child(light)

	_trail = _build_trail()
	add_child(_trail)


## Billboard puffs left behind in world space, shading from hot core colour to
## a fading dark smoke. CPU particles so it also runs under the headless
## dummy renderer the tests use.
func _build_trail() -> CPUParticles3D:
	var puff_material := StandardMaterial3D.new()
	puff_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	puff_material.vertex_color_use_as_albedo = true
	var puff := QuadMesh.new()
	puff.size = Vector2(2.4, 2.4)
	puff.material = puff_material

	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.45, 0.9))
	ramp.set_color(1, Color(0.15, 0.12, 0.1, 0.0))
	ramp.add_point(0.3, Color(colour, 0.7))

	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.35))

	var trail := CPUParticles3D.new()
	trail.name = "Trail"
	trail.mesh = puff
	trail.amount = 80
	trail.lifetime = 0.6
	# World space: puffs stay where they were dropped, which is what draws the
	# line of the flight behind the ball.
	trail.local_coords = false
	trail.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = 0.8
	trail.direction = Vector3.UP
	trail.spread = 180.0
	trail.initial_velocity_min = 0.5
	trail.initial_velocity_max = 2.0
	trail.gravity = Vector3(0.0, 2.0, 0.0)
	trail.scale_amount_curve = shrink
	trail.color_ramp = ramp
	trail.emitting = true
	return trail


func _mesh(parent: Node, node_name: String, mesh: Mesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance
