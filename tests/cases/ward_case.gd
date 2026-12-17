extends Node
# Headless check of the tower ward and the match ending:
#   - damage lowers health and announces ward_changed
#   - an idle footman marches on the enemy ward and hits it from its edge
#   - an idle archer shoots it with real arrows
#   - breaking it emits match_ended once, with the other side as winner
#   - a broken ward ignores damage, and a second break does not end it again
#   - after the end, units stand still and refuse orders
# Takes about eight seconds, because the soldiers really walk and swing.
#
# Run through tests/ward_test.gd, which loads this file at runtime.

var _failures := 0
var _ended: Array[int] = []
var _ward_events := 0
var _hits: Array[float] = []


func run() -> void:
	GameEvents.match_ended.connect(func(winner: int) -> void: _ended.append(winner))
	GameEvents.ward_changed.connect(
			func(_t: int, _c: float, _m: float) -> void: _ward_events += 1)

	var world := Node3D.new()
	get_tree().root.add_child(world)
	# Ground on layer 1, or the soldiers fall for the whole test and the archer
	# ends up shooting from far below the tower.
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	world.add_child(floor_body)
	floor_body.position = Vector3(0, -0.5, 0)

	var projectiles := Node3D.new()
	projectiles.add_to_group(&"projectile_root")
	world.add_child(projectiles)

	var enemy_ward := _ward(world, Unit.Team.ENEMY, Vector3.ZERO)
	var friendly_ward := _ward(world, Unit.Team.FRIENDLY, Vector3(0, 0, 200))
	enemy_ward.damaged.connect(func(amount: float) -> void: _hits.append(amount))

	_check("ward starts full", enemy_ward.health, 2400.0)
	_check("target_for picks the other side's ward",
			1.0 if TowerWard.target_for(world, Unit.Team.FRIENDLY) == enemy_ward else 0.0, 1.0)
	_check("target_for skips its own side",
			1.0 if TowerWard.target_for(world, Unit.Team.ENEMY) == friendly_ward else 0.0, 1.0)

	_ward_events = 0
	enemy_ward.take_damage(100.0)
	_check("damage lowers health", enemy_ward.health, 2300.0)
	_check("damage announces ward_changed", float(_ward_events), 1.0)
	_hits.clear()

	# Melee from 14 m outside the wall: walks ~2 s, then swings every 1.1 s.
	var footman := _unit(world, Unit.Team.FRIENDLY, Unit.Role.MELEE, Vector3(20, 0, 0))
	# Archer starts 34 m from the wall, out of its 30 m reach, so it must close.
	var archer := _unit(world, Unit.Team.FRIENDLY, Unit.Role.RANGED, Vector3(0, 0, -40))
	await get_tree().create_timer(6.0).timeout

	var footman_gap := _flat_distance(footman, enemy_ward) - enemy_ward.radius
	_check("footman stopped at the wall, not inside it",
			1.0 if footman_gap > 0.5 and footman_gap <= footman.attack_range else 0.0, 1.0)
	_check("footman blows landed (14 each)", 1.0 if _hits.has(14.0) else 0.0, 1.0)
	_check("archer arrows landed (11 each)", 1.0 if _hits.has(11.0) else 0.0, 1.0)
	_check("own ward untouched", friendly_ward.health, 2400.0)
	_check("no result yet", float(_ended.size()), 0.0)

	enemy_ward.take_damage(5000.0)
	_check("ward broke", 1.0 if enemy_ward.is_broken() else 0.0, 1.0)
	_check("match_ended emitted once", float(_ended.size()), 1.0)
	_check("winner is the attacker", float(_ended[0]) if _ended.size() > 0 else -1.0,
			float(Unit.Team.FRIENDLY))
	_check("match_is_over", 1.0 if TowerWard.match_is_over(get_tree()) else 0.0, 1.0)

	enemy_ward.take_damage(50.0)
	_check("broken ward ignores damage", enemy_ward.health, 0.0)
	friendly_ward.take_damage(5000.0)
	_check("second break does not end the match again", float(_ended.size()), 1.0)

	var stood_at := footman.global_position
	footman.command_move_to(Vector3(50, 0, 50))
	_hits.clear()
	await get_tree().create_timer(1.5).timeout
	_check("units stand after the end",
			Vector2(footman.global_position.x - stood_at.x,
					footman.global_position.z - stood_at.z).length(), 0.0)
	_check("orders refused after the end", 1.0 if footman.has_destination() else 0.0, 0.0)
	_check("no blows after the end", float(_hits.size()), 0.0)

	print("ward_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _ward(parent: Node, team: Unit.Team, at: Vector3) -> TowerWard:
	var ward := TowerWard.new()
	ward.team = team
	parent.add_child(ward)
	ward.global_position = at
	return ward


func _unit(parent: Node, team: Unit.Team, role: Unit.Role, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.team = team
	unit.role = role
	if role == Unit.Role.RANGED:
		# The Archer.tscn numbers, so the test exercises the real reach.
		unit.attack_range = 30.0
		unit.attack_damage = 11.0
		unit.attack_cooldown = 2.1
		unit.attack_windup = 0.55
	# The same capsule as the unit scenes, so the body stands on the floor.
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.8
	shape.shape = capsule
	shape.position = Vector3(0, 0.9, 0)
	unit.add_child(shape)
	parent.add_child(unit)
	unit.global_position = at
	return unit


func _flat_distance(a: Node3D, b: Node3D) -> float:
	var d := a.global_position - b.global_position
	d.y = 0.0
	return d.length()


func _check(label: String, got: float, wanted: float) -> void:
	if is_equal_approx(got, wanted):
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
