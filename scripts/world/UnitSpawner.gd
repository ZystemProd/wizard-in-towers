class_name UnitSpawner
extends Node3D
## Puts units on the battlefield at the right height for the ground beneath
## them. Used by the debug panel now, and by whatever spawns reinforcements
## later; nothing here knows a button exists.

## One scene per role. Team is set on the instance afterwards, so a single
## scene serves both armies and there is only one place to edit a footman.
@export var footman_scene: PackedScene
@export var archer_scene: PackedScene

## Where spawned units are parented. Falls back to this node.
@export var units_root: Node3D

@export_group("Deployment")
## Centre of the friendly muster, in world space. Y is ignored: the ground is
## sampled for the real height.
@export var friendly_muster: Vector3 = Vector3(0.0, 0.0, 22.0)
@export var enemy_muster: Vector3 = Vector3(0.0, 0.0, -22.0)
## Size of the rectangle a squad is scattered across, in metres.
@export var muster_spread: Vector2 = Vector2(36.0, 10.0)
## Clearance above the sampled ground, so a unit starts just off the surface
## and settles rather than starting inside it.
@export var ground_clearance: float = 0.05

@export_group("Opening deployment")
## Units given to each side when the scene starts. Zero on both leaves an empty
## field for the debug panel to fill.
@export var opening_footmen: int = 6
@export var opening_archers: int = 3

@export_group("Ground sampling")
@export_flags_3d_physics var terrain_mask: int = 0b1
## The probe drops from this height and continues the same distance below zero,
## so it finds hilltops and river beds alike.
@export var probe_height: float = 300.0


## Counts every unit ever made, so names stay unique for the life of the run.
var _serial: int = 0


## The opening armies cannot be placed from _ready(): the terrain's collider is
## in the tree by then, but the physics space has not been stepped, so a ray
## cast at it finds nothing and every soldier is dropped at height zero. Waiting
## for the first physics frame is the cheapest correct fix.
func _ready() -> void:
	set_physics_process(opening_footmen > 0 or opening_archers > 0)


func _physics_process(_delta: float) -> void:
	set_physics_process(false)
	for team in [Unit.Team.FRIENDLY, Unit.Team.ENEMY]:
		spawn_squad(team, Unit.Role.MELEE, opening_footmen)
		spawn_squad(team, Unit.Role.RANGED, opening_archers)


## Puts one unit on the field and returns it, or null if no scene is assigned.
func spawn(team: Unit.Team, role: Unit.Role) -> Unit:
	var scene := archer_scene if role == Unit.Role.RANGED else footman_scene
	if scene == null:
		push_warning("UnitSpawner: no scene assigned for role %d." % role)
		return null

	var unit := scene.instantiate() as Unit
	if unit == null:
		push_warning("UnitSpawner: %s is not a Unit scene." % scene.resource_path)
		return null

	# Both must be set before the node enters the tree: Unit._ready() reads them
	# to join the right group and colour and arm itself.
	unit.team = team
	unit.role = role

	# Name them ourselves. add_child() otherwise invents "@CharacterBody3D@31"
	# for every unit after the first, which makes a debug print useless.
	_serial += 1
	unit.name = "%s%s%d" % [
		"Archer" if role == Unit.Role.RANGED else "Footman",
		"F" if team == Unit.Team.FRIENDLY else "E",
		_serial,
	]

	var parent := units_root if units_root != null else self
	parent.add_child(unit)
	unit.global_position = _place(team)
	# Face the enemy line, so a fresh squad is not standing back to front.
	unit.rotation.y = PI if team == Unit.Team.ENEMY else 0.0
	return unit


func spawn_squad(team: Unit.Team, role: Unit.Role, count: int) -> Array[Unit]:
	var spawned: Array[Unit] = []
	for i in maxi(count, 0):
		var unit := spawn(team, role)
		if unit != null:
			spawned.append(unit)
	return spawned


## Removes every living unit, both sides. The debug panel's reset.
func clear_all() -> void:
	for node in get_tree().get_nodes_in_group(Unit.GROUP_ALL):
		node.queue_free()


func count(team: Unit.Team) -> int:
	var group := Unit.GROUP_FRIENDLY if team == Unit.Team.FRIENDLY else Unit.GROUP_ENEMY
	return get_tree().get_nodes_in_group(group).size()


func _place(team: Unit.Team) -> Vector3:
	var centre := friendly_muster if team == Unit.Team.FRIENDLY else enemy_muster
	var x := centre.x + randf_range(-muster_spread.x, muster_spread.x) * 0.5
	var z := centre.z + randf_range(-muster_spread.y, muster_spread.y) * 0.5
	return Vector3(x, ground_height(x, z) + ground_clearance, z)


## Drops a ray straight down to find the terrain. Returns the muster height if
## it misses, which only happens outside the terrain mesh.
func ground_height(x: float, z: float) -> float:
	var world := get_world_3d()
	if world == null:
		return 0.0
	var query := PhysicsRayQueryParameters3D.create(
			Vector3(x, probe_height, z), Vector3(x, -probe_height, z), terrain_mask)
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return 0.0
	return (hit["position"] as Vector3).y
