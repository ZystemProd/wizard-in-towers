class_name ShieldDome
extends Node3D
## A Shield spell standing on the ground. Units of the protected team inside it
## pay for incoming hits out of the dome's pool instead of their own health,
## until the pool is spent or the dome expires.
##
## Units ask for protection from take_damage() rather than the dome tracking who
## is inside, so every damage source (blades, arrows, future spells) passes one
## gate and there is no Area3D overlap bookkeeping to go stale.

const GROUP: StringName = &"shield_domes"
## Short, so the cast reads immediately and the collapse is visible.
const FADE_TIME: float = 0.3
## Opacity at a full pool. The dome thins as the pool drains, so the player can
## see a shield is about to break without any HUD.
const FULL_ALPHA: float = 0.28

@export var team: Unit.Team = Unit.Team.FRIENDLY
@export var radius: float = 10.0
## Total damage the dome soaks before collapsing.
@export var capacity: float = 150.0
## Seconds before the dome collapses on its own.
@export var duration: float = 8.0
@export var colour: Color = Color(0.16, 0.40, 0.62)

var _remaining: float = 0.0
var _time_left: float = 0.0
var _collapsing: bool = false
var _material: StandardMaterial3D


## Builds a dome, parents it and places it. `at` is a point on the ground.
static func spawn(parent: Node, at: Vector3, tint: Color, protects: Unit.Team,
		dome_radius: float, pool: float, lifetime: float) -> ShieldDome:
	var dome := ShieldDome.new()
	dome.team = protects
	dome.radius = dome_radius
	dome.capacity = pool
	dome.duration = lifetime
	dome.colour = tint
	parent.add_child(dome)
	dome.global_position = at
	return dome


## Runs `amount` through every dome covering `unit` and returns what is left
## for the unit's own health. Overlapping domes drain in tree order.
static func absorb(unit: Unit, amount: float) -> float:
	for node in unit.get_tree().get_nodes_in_group(GROUP):
		var dome := node as ShieldDome
		if dome == null or not dome.covers(unit):
			continue
		amount = dome._soak(amount)
		if amount <= 0.0:
			return 0.0
	return amount


func _ready() -> void:
	_remaining = capacity
	_time_left = duration
	add_to_group(GROUP)
	_build_visual()


func _process(delta: float) -> void:
	if _collapsing:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		_collapse()


## Ground distance, so a unit on a slope at the dome's edge is judged the same
## way Unit judges reach.
func covers(unit: Unit) -> bool:
	if _collapsing or unit.team != team:
		return false
	var offset := unit.global_position - global_position
	offset.y = 0.0
	return offset.length() <= radius


func remaining() -> float:
	return _remaining


func _soak(amount: float) -> float:
	var taken := minf(amount, _remaining)
	_remaining -= taken
	if _remaining <= 0.0:
		_collapse()
	elif _material != null:
		_material.albedo_color.a = _alpha_for_pool()
	return amount - taken


func _alpha_for_pool() -> float:
	return FULL_ALPHA * (0.35 + 0.65 * _remaining / capacity)


## Leaves the group first so nothing more is absorbed, then fades out.
func _collapse() -> void:
	if _collapsing:
		return
	_collapsing = true
	remove_from_group(GROUP)
	if _material == null:
		queue_free()
		return
	var fade := create_tween()
	fade.tween_property(_material, "albedo_color:a", 0.0, FADE_TIME)
	fade.tween_callback(queue_free)


## Placeholder hemisphere, built in code like the other effects.
func _build_visual() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius
	mesh.is_hemisphere = true

	_material = StandardMaterial3D.new()
	_material.albedo_color = Color(colour, 0.0)
	_material.emission_enabled = true
	_material.emission = colour
	_material.emission_energy_multiplier = 1.2
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material = _material

	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)

	var fade_in := create_tween()
	fade_in.tween_property(_material, "albedo_color:a", FULL_ALPHA, FADE_TIME)
