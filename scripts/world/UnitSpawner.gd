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
## field for the debug panel to fill. Footmen are split into two squads (A gets
## the odd one), archers form a third.
## Playtest 2026-12-17: squads were too small to read as units, so footman
## squads are 10 strong and the archer squad 8 (28 a side, was 9).
@export var opening_footmen: int = 20
@export var opening_archers: int = 8
## Distance between the centres of neighbouring squads along the line, in
## metres. Wide enough that a Fireball (6 m radius) over one squad does not
## reach the next, so the enemy wizard always has to choose.
@export var squad_spacing: float = 20.0
## Size of the rectangle one squad is scattered across. Tight enough to read as
## one group from the tower, loose enough that separation is not fighting it.
@export var squad_spread: Vector2 = Vector2(10.0, 8.0)
## How far the archers stand behind the footmen, towards their own tower.
@export var archer_setback: float = 5.0

@export_group("Ground sampling")
@export_flags_3d_physics var terrain_mask: int = 0b1
## The probe drops from this height and continues the same distance below zero,
## so it finds hilltops and river beds alike.
@export var probe_height: float = 300.0


## Counts every unit ever made, so names stay unique for the life of the run.
var _serial: int = 0
## Next squad id to hand out. Shared by both teams, so an id alone says which
## squad a unit is in without also checking its team.
var _next_squad_id: int = 0


## The opening armies cannot be placed from _ready(): the terrain's collider is
## in the tree by then, but the physics space has not been stepped, so a ray
## cast at it finds nothing and every soldier is dropped at height zero. Waiting
## for the first physics frame is the cheapest correct fix.
func _ready() -> void:
	set_physics_process(opening_footmen > 0 or opening_archers > 0)


func _physics_process(_delta: float) -> void:
	set_physics_process(false)
	deploy_opening_armies()


## Each side gets three squads abreast across its muster: Footmen A on the
## left, Archers in the middle and a little back, Footmen B on the right ("left"
## as seen from that side's own tower). Returns every squad made, as arrays of
## units, friendly first.
func deploy_opening_armies() -> Array[Array]:
	var squads: Array[Array] = []
	var footmen_a := ceili(opening_footmen / 2.0)
	var footmen_b := opening_footmen - footmen_a
	for team in [Unit.Team.FRIENDLY, Unit.Team.ENEMY]:
		var centre := friendly_muster if team == Unit.Team.FRIENDLY else enemy_muster
		# Each side's "forward" points at the other, so left/right and back flip.
		var facing := -1.0 if team == Unit.Team.FRIENDLY else 1.0
		var left := Vector3(squad_spacing * facing, 0.0, 0.0)
		var back := Vector3(0.0, 0.0, -archer_setback * facing)
		for plan in [
			[Unit.Role.MELEE, footmen_a, centre + left],
			[Unit.Role.RANGED, opening_archers, centre + back],
			[Unit.Role.MELEE, footmen_b, centre - left],
		]:
			if plan[1] <= 0:
				continue
			squads.append(deploy_squad(team, plan[0], plan[1], plan[2]))
	return squads


## Makes a new squad of `count` units clustered around `centre` and returns
## them. Every unit in it shares a fresh squad_id.
func deploy_squad(team: Unit.Team, role: Unit.Role, count: int, centre: Vector3) -> Array[Unit]:
	var id := new_squad_id()
	var spawned: Array[Unit] = []
	for i in maxi(count, 0):
		var unit := spawn(team, role, id, centre, squad_spread)
		if unit != null:
			spawned.append(unit)
	return spawned


## Hands out a squad id no other squad, on either side, has used this run.
func new_squad_id() -> int:
	_next_squad_id += 1
	return _next_squad_id - 1


## Puts one unit on the field and returns it, or null if no scene is assigned.
## With no `centre`, it lands anywhere in its side's muster and belongs to no
## squad unless one is given.
func spawn(team: Unit.Team, role: Unit.Role, squad_id: int = -1,
		centre: Variant = null, spread: Vector2 = Vector2.ZERO) -> Unit:
	var scene := archer_scene if role == Unit.Role.RANGED else footman_scene
	if scene == null:
		push_warning("UnitSpawner: no scene assigned for role %d." % role)
		return null

	var unit := scene.instantiate() as Unit
	if unit == null:
		push_warning("UnitSpawner: %s is not a Unit scene." % scene.resource_path)
		return null

	# All set before the node enters the tree: Unit._ready() reads team and role
	# to join the right group and colour and arm itself, and the map may read
	# squad_id the moment the unit appears.
	unit.team = team
	unit.role = role
	unit.squad_id = squad_id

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
	if centre is Vector3:
		unit.global_position = _place_around(centre, spread)
	else:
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
	return _place_around(centre, muster_spread)


## A random point in a `spread`-sized rectangle around `centre`, on the ground.
func _place_around(centre: Vector3, spread: Vector2) -> Vector3:
	var x := centre.x + randf_range(-spread.x, spread.x) * 0.5
	var z := centre.z + randf_range(-spread.y, spread.y) * 0.5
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
