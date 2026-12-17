extends Node
# Headless check of EnemyCommander: the pure assignment (swords spread out,
# archers follow swords, assignments stick, nothing to take means no orders)
# and one real think() pass that sends soldiers toward an open tower and
# releases them once the enemy holds every tower.
#
# Run through tests/enemy_commander_test.gd.

var _failures := 0


func run() -> void:
	_assignment()
	_think_pass()
	print("enemy_commander_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _assignment() -> void:
	var cmd = load("res://scripts/world/EnemyCommander.gd")
	# The real layout: the enemy muster at z = -525, flank towers at (+-420, -260).
	var towers := {
		1: Vector3(-420, 0, -260), 2: Vector3(420, 0, -260), 3: Vector3(0, 0, 0),
	}
	var squads := [
		{"id": 10, "centre": Vector3(-10, 0, -525), "ranged": false},
		{"id": 11, "centre": Vector3(10, 0, -525), "ranged": false},
		{"id": 12, "centre": Vector3(0, 0, -520), "ranged": true},
	]
	var plan: Dictionary = cmd.assign(squads, towers, {})
	_check("two sword squads take different towers", plan[10] != plan[11])
	_check("sword squads take the flank towers, not the centre", plan[10] != 3 and plan[11] != 3)
	_check("archers go where swords go", plan[12] == plan[10] or plan[12] == plan[11])

	var again: Dictionary = cmd.assign(squads, towers, plan)
	_check("assignments stick between passes", again == plan)

	var fewer := towers.duplicate()
	fewer.erase(plan[10])
	var moved: Dictionary = cmd.assign(squads, fewer, plan)
	_check("a squad whose tower is taken picks another", moved[10] != plan[10] and fewer.has(moved[10]))
	_check("a squad whose tower is still open keeps it", moved[11] == plan[11])

	_check("no open towers means no orders", cmd.assign(squads, {}, plan).is_empty())


func _think_pass() -> void:
	var world := Node3D.new()
	get_tree().root.add_child(world)

	var tower: Node3D = load("res://scripts/world/CaptureTower.gd").new()
	tower.starting_owner = -1
	tower.position = Vector3(100, 0, 0)
	world.add_child(tower)

	var units: Array = []
	for i in 3:
		var unit: Node3D = load("res://scripts/world/Unit.gd").new()
		unit.team = 1
		unit.squad_id = 5
		world.add_child(unit)
		unit.global_position = Vector3(-200 + i, 0, 0)
		units.append(unit)

	var commander: Node = load("res://scripts/world/EnemyCommander.gd").new()
	world.add_child(commander)
	commander.think()
	var heading := true
	for unit in units:
		heading = heading and unit.has_destination() \
				and unit.get_destination().distance_to(tower.global_position) <= commander.gather_radius + 0.1
	_check("soldiers are ordered to the open tower", heading)

	# The enemy takes the tower: the next pass releases them.
	tower.owner_team = 1
	commander.think()
	var released := true
	for unit in units:
		released = released and not unit.has_destination()
	_check("soldiers are released when every tower is held", released)

	# A squad the player orders is never touched again.
	tower.owner_team = -1
	units[0].command_move_to(Vector3(-50, 0, 40))
	commander.think()
	_check("a player-ordered squad keeps its own order",
			units[0].get_destination().distance_to(Vector3(-50, 0, 40)) < 0.1)

	world.free()


func _check(label: String, ok: bool) -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s" % label)
