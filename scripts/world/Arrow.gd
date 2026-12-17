class_name Arrow
extends Node3D
## An arrow in flight. Built in code, like the soldier that fired it.
##
## WHY IT IS NOT A PHYSICS BODY
##   An arrow crosses 30 metres in under a second. A RigidBody3D moving that
##   fast tunnels straight through a capsule between two physics ticks unless
##   you turn on continuous collision detection, and then it still misses a
##   target that stepped sideways. So the flight is parametric instead: the
##   arrow interpolates from the bow to the target and re-reads where the
##   target is on every frame, which means it curves after a moving man and
##   always connects.
##
##   The consequence is that arrows never miss. That is a design decision, not
##   an oversight — when you want misses, roll for one at the moment of firing
##   and pass the roll in as a fixed aim point rather than a target.

## What was shot at: a Unit or a TowerWard, or anything else with aim_point()
## and take_damage(). Cleared if it dies or breaks mid-flight, in which case the
## arrow finishes its arc into the ground and fizzles.
var target: Node3D
var damage: float = 10.0
## Metres per second along the ground, ignoring the arc.
var speed: float = 38.0
## Height of the parabola at its peak, in metres.
var arc: float = 1.6

## Where it was fired from. The parabola is measured between here and the aim
## point, so it stays sane over any range.
var _origin: Vector3 = Vector3.ZERO
## Last known aim point, kept so a shot at a dying man still lands somewhere.
var _aim: Vector3 = Vector3.ZERO
var _elapsed: float = 0.0
var _flight_time: float = 0.5
var _spent: bool = false


## Creates an arrow already in flight. `parent` should be a long-lived node:
## the arrow outlives the archer's swing and must not be freed with it.
static func fire(parent: Node, from: Vector3, at: Node3D, hit_damage: float,
		flight_speed: float = 38.0, arc_height: float = 1.6) -> Arrow:
	if parent == null or at == null:
		return null
	var arrow := Arrow.new()
	arrow.name = "Arrow"
	arrow.target = at
	arrow.damage = hit_damage
	arrow.speed = flight_speed
	arrow.arc = arc_height
	parent.add_child(arrow)
	arrow.global_position = from
	arrow._begin(from)
	return arrow


func _begin(from: Vector3) -> void:
	_origin = from
	_aim = _aim_point()
	# Long shots hang in the air longer, which is both correct and readable.
	_flight_time = maxf(_origin.distance_to(_aim) / maxf(speed, 1.0), 0.08)
	# A steeper arc over distance, so a volley across the field looks lobbed
	# while a point-blank shot stays flat.
	arc *= clampf(_origin.distance_to(_aim) / 20.0, 0.35, 2.2)


func _ready() -> void:
	_build_mesh()


func _process(delta: float) -> void:
	if _spent:
		return

	_elapsed += delta
	var t := clampf(_elapsed / _flight_time, 0.0, 1.0)

	if is_live_target(target):
		_aim = _aim_point()
	else:
		target = null

	var previous := global_position
	global_position = _point_at(t)

	# Point the arrow along its own path rather than at the target, so the
	# nose drops through the arc the way a real shaft does.
	var travel := global_position - previous
	if travel.length_squared() > 0.000001:
		look_at(global_position + travel, Vector3.UP)

	if t >= 1.0:
		_land()


## Straight line from bow to target, bent upwards by a parabola that is zero at
## both ends and `arc` high in the middle.
func _point_at(t: float) -> Vector3:
	var flat := _origin.lerp(_aim, t)
	flat.y += arc * 4.0 * t * (1.0 - t)
	return flat


## Whether `node` can still be hit: a living Unit or an unbroken TowerWard.
## Shared with Unit so a swing and an arrow agree on what counts as alive.
static func is_live_target(node: Node3D) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node is Unit:
		return not (node as Unit).is_dead()
	if node is TowerWard:
		return not (node as TowerWard).is_broken()
	return node.has_method(&"take_damage")


func _aim_point() -> Vector3:
	if is_instance_valid(target):
		return target.call(&"aim_point")
	return _aim


func _land() -> void:
	_spent = true
	if is_live_target(target):
		target.call(&"take_damage", damage)
	queue_free()


func _build_mesh() -> void:
	var shaft_material := StandardMaterial3D.new()
	shaft_material.albedo_color = Color(0.36, 0.26, 0.15)
	shaft_material.roughness = 0.9

	var head_material := StandardMaterial3D.new()
	head_material.albedo_color = Color(0.70, 0.71, 0.74)
	head_material.roughness = 0.5

	var fletch_material := StandardMaterial3D.new()
	fletch_material.albedo_color = Color(0.88, 0.85, 0.78)
	fletch_material.roughness = 0.95

	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.016
	shaft.bottom_radius = 0.016
	shaft.height = 0.62
	shaft.radial_segments = 5
	shaft.rings = 0
	shaft.material = shaft_material
	# A cylinder's axis runs along +Y, so both the shaft and the head are laid
	# down along -Z, the direction look_at() aims.
	_part("Shaft", shaft, Vector3.ZERO, Vector3(-90.0, 0.0, 0.0))

	var head := CylinderMesh.new()
	head.top_radius = 0.0
	head.bottom_radius = 0.032
	head.height = 0.11
	head.radial_segments = 5
	head.rings = 0
	head.material = head_material
	_part("Head", head, Vector3(0.0, 0.0, -0.36), Vector3(-90.0, 0.0, 0.0))

	var fletching := BoxMesh.new()
	fletching.size = Vector3(0.09, 0.005, 0.13)
	fletching.material = fletch_material
	# The box is already flat in the XZ plane and already runs along the shaft,
	# so it needs no turning of its own.
	_part("Fletching", fletching, Vector3(0.0, 0.0, 0.26), Vector3.ZERO)


func _part(node_name: String, mesh: Mesh, at: Vector3, turn: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = at
	instance.rotation_degrees = turn
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance
