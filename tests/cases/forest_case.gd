extends Node
# Headless check of the stealth forest (Milestone 2b):
#   - a soldier standing in an unburned ForestPatch is hidden; an enemy one
#     also vanishes from the 3D view, a friendly one does not
#   - the enemy wizard will not aim at hidden soldiers, and holds its cast
#     when every target is hidden
#   - unit target acquisition skips a hidden enemy, and drops a held target
#     that slips back into cover
#   - an enemy soldier within reveal_distance reveals; leaving re-hides
#   - attacking reveals for attack_reveal_time, then the soldier hides again
#   - a Fireball whose blast reaches the patch burns it at once, reveals,
#     emits forest_burned once, stays burned, and deals exactly its usual
#     damage; the enemy's Fireball burns patches too
#
# Run through tests/forest_test.gd, which loads this file at runtime.

var _failures := 0
var _clock := 0.0
## Unit -> Array of `hidden` values, in emission order.
var _flips: Dictionary = {}
var _burned: Array[Node3D] = []


func _process(delta: float) -> void:
	_clock += delta


func run() -> void:
	var world := Node3D.new()
	get_tree().root.add_child(world)

	# Units fall under gravity; a floor keeps everyone where they were put.
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3000, 1, 3000)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	world.add_child(floor_body)
	floor_body.position = Vector3(0, -0.5, 0)

	var projectiles := Node3D.new()
	projectiles.add_to_group(&"projectile_root")
	world.add_child(projectiles)

	var effects := SpellEffects.new()
	world.add_child(effects)

	GameEvents.unit_concealment_changed.connect(
			func(unit: Node3D, hidden: bool) -> void:
				if not _flips.has(unit):
					_flips[unit] = []
				_flips[unit].append(hidden))
	GameEvents.forest_burned.connect(func(forest: Node3D) -> void: _burned.append(forest))

	# Radius 20 m: the size used throughout. Main.tscn patches will be larger,
	# but nothing here depends on the size.
	var woods := _forest(world, Vector3.ZERO, 20.0)
	var far_woods := _forest(world, Vector3(500, 0, 0), 20.0)

	# --- A friendly archer hides; the enemy wizard cannot see him ------------
	var archer := _unit(world, Unit.Team.FRIENDLY, Vector3(500, 0, 0))
	archer.role = Unit.Role.RANGED
	archer.attack_range = 40.0
	archer.aggro_range = 60.0
	archer.attack_cooldown = 2.1
	archer.attack_windup = 0.55
	archer.auto_engage = false
	await _wait(0.4)
	_check("friendly in forest is hidden", int(archer.is_hidden()), 1)
	_check("friendly hidden one stays visible in 3D", int(archer.visible), 1)
	_check("hide emitted once, as true", _flips.get(archer, []), [true])

	var wizard := EnemyWizard.new()
	wizard.active = false
	world.add_child(wizard)
	wizard.global_position = Vector3(0, 0, -600)
	wizard._telegraph()
	_check_int("wizard holds its cast when every target is hidden",
			int(wizard._pending_left > 0.0), 0)

	# --- An enemy footman hides in the near woods ----------------------------
	var hider := _unit(world, Unit.Team.ENEMY, Vector3.ZERO)
	hider.auto_engage = false
	await _wait(0.4)
	_check_int("enemy in forest is hidden", int(hider.is_hidden()), 1)
	_check_int("enemy hidden one is not drawn", int(hider.visible), 0)
	_check("enemy hide emitted once", _flips.get(hider, []), [true])

	# A friendly footman 40 m off: inside aggro_range (45), outside the 30 m
	# reveal ring. Frozen, so the test decides where it stands.
	var seeker := _unit(world, Unit.Team.FRIENDLY, Vector3(0, 0, 40))
	seeker.set_physics_process(false)
	await _wait(0.4)
	seeker._acquire_target()
	_check_int("acquisition skips a hidden enemy", int(seeker._target == null), 1)
	_check_int("still hidden at 40 m", int(hider.is_hidden()), 1)
	_check_int("wizard aims at the visible soldier, not the hidden one",
			int(EnemyWizard.best_target_point([archer, seeker], 6.0)
				.is_equal_approx(seeker.global_position)), 1)

	# --- Proximity reveals --------------------------------------------------
	seeker.global_position = Vector3(0, 0, 25)
	await _wait(0.4)
	_check_int("enemy within 30 m reveals", int(hider.is_hidden()), 0)
	_check_int("revealed enemy is drawn again", int(hider.visible), 1)
	seeker._acquire_target()
	_check_int("revealed enemy is acquired", int(seeker._target == hider), 1)

	seeker.global_position = Vector3(0, 0, 40)
	await _wait(0.4)
	_check_int("hides again once the enemy steps back", int(hider.is_hidden()), 1)
	seeker._acquire_target()
	_check_int("a held target that hides is dropped", int(seeker._target == null), 1)
	_check("flips so far: hide, reveal, hide", _flips.get(hider, []), [true, false, true])

	# --- Attacking reveals for attack_reveal_time ----------------------------
	# A target 35 m from the archer: outside the reveal ring, inside his
	# 40 m bow range, so only the shot can give him away.
	var mark := _unit(world, Unit.Team.ENEMY, Vector3(535, 0, 0))
	mark.set_physics_process(false)
	mark.max_health = 10000.0
	mark.health = 10000.0
	await _wait(0.4)
	_check_int("archer still hidden with an enemy at 35 m", int(archer.is_hidden()), 1)

	var shots: Array[float] = []
	archer.attack_started.connect(func(_at: Node3D) -> void: shots.append(_clock))
	archer.auto_engage = true
	var give_up := _clock + 2.0
	while shots.is_empty() and _clock < give_up:
		await get_tree().physics_frame
	_check_int("archer attacked", int(not shots.is_empty()), 1)
	_check_int("attacking reveals at once", int(archer.is_hidden()), 0)
	# Stop shooting, so the reveal is the one from that last attack.
	archer.auto_engage = false
	archer._target = null
	var last_shot: float = shots[shots.size() - 1] if not shots.is_empty() else _clock
	await _wait(maxf(0.0, last_shot + 4.5 - _clock))
	_check_int("still revealed 4.5 s after the attack", int(archer.is_hidden()), 0)
	await _wait(maxf(0.0, last_shot + 5.4 - _clock))
	_check_int("hidden again once the 5 s reveal runs out", int(archer.is_hidden()), 1)

	# --- Player Fireball burns the near woods --------------------------------
	seeker.global_position = Vector3(0, 0, 200)
	await _wait(0.4)
	_check_int("enemy hidden before the fireball", int(hider.is_hidden()), 1)
	var fireball := SpellLibrary.get_by_id(SpellLibrary.FIREBALL)
	var health_before := hider.health
	var flips_before: int = _flips.get(hider, []).size()
	var blast_at := Vector3(1, 0, 0)
	# The usual falloff for where he actually stands (his feet settle a hair
	# off y = 0 on the floor), computed before anything forest-related happens.
	var expected := effects.point_damage \
			* (1.0 - hider.global_position.distance_to(blast_at) / fireball.effect_radius)
	GameEvents.spell_cast.emit(fireball, blast_at, null)
	await _wait(2.8)
	_check_int("player fireball burns the patch", int(woods.is_burned), 1)
	_check_int("forest_burned emitted once for it", _burned.count(woods), 1)
	_check_int("burn reveals the hider", int(hider.is_hidden()), 0)
	_check_int("burn reveal emitted once", _flips.get(hider, []).size() - flips_before, 1)
	_check_int("revealed by fire is drawn", int(hider.visible), 1)
	_check_int("blast damage unchanged by the forest",
			int(is_equal_approx(health_before - hider.health, expected)), 1)

	# A second blast: no second burn event, and the patch never regrows.
	GameEvents.spell_cast.emit(fireball, Vector3(-5, 0, 0), null)
	await _wait(2.8)
	_check_int("burned stays burned", int(woods.is_burned), 1)
	_check_int("no second forest_burned", _burned.count(woods), 1)
	_check_int("no cover in a burned forest", int(hider.is_hidden()), 0)

	# --- Enemy Fireball: blast edge only just reaching the patch ------------
	# Centre 24 m out, blast 6 m, patch 20 m: overlaps by 2 m.
	_check_int("archer hidden before the enemy fireball", int(archer.is_hidden()), 1)
	GameEvents.enemy_spell_cast.emit(fireball, Vector3(524, 0, 0))
	_check_int("enemy fireball burns the patch it reaches", int(far_woods.is_burned), 1)
	_check_int("which reveals at once", int(archer.is_hidden()), 0)
	_check_int("archer out of the blast is unhurt", int(archer.health == archer.max_health), 1)

	# A blast that falls short of a patch leaves it alone.
	var spare := _forest(world, Vector3(-500, 0, 0), 20.0)
	GameEvents.enemy_spell_cast.emit(fireball, Vector3(-473, 0, 0))
	_check_int("a blast that misses leaves the patch", int(spare.is_burned), 0)
	_check_int("forest_burned count overall", _burned.size(), 2)

	# --- No stall: a parked hidden squad is still found and fought ----------
	# Three friendly footmen hold in the spare woods; an enemy footman is
	# ordered to a point 25 m off. On arrival his order clears, the squad is
	# revealed by him, and he must go in and fight rather than stand idle.
	var parked: Array[Unit] = []
	for i in 3:
		var man := _unit(world, Unit.Team.FRIENDLY, Vector3(-500 + i * 2.0, 0, 0))
		man.auto_engage = false
		parked.append(man)
	await _wait(0.4)
	var all_hidden := parked.all(func(u: Unit) -> bool: return u.is_hidden())
	_check_int("parked squad hidden", int(all_hidden), 1)
	var raider := _unit(world, Unit.Team.ENEMY, Vector3(-500, 0, 80))
	raider.command_move_to(Vector3(-500, 0, 25))
	var hurt := false
	give_up = _clock + 15.0
	while not hurt and _clock < give_up:
		await get_tree().physics_frame
		hurt = parked.any(func(u: Unit) -> bool: return u.health < u.max_health)
	_check_int("raider finds and strikes the parked squad", int(hurt), 1)

	print("forest_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _forest(parent: Node, at: Vector3, radius: float) -> ForestPatch:
	var forest := ForestPatch.new()
	forest.radius = radius
	parent.add_child(forest)
	forest.global_position = at
	return forest


func _unit(parent: Node, team: Unit.Team, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.team = team
	# A bare Unit has no shape and would fall through the floor.
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	shape.position = Vector3(0, 0.9, 0)
	unit.add_child(shape)
	parent.add_child(unit)
	unit.global_position = at
	return unit


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _check_int(label: String, got: int, wanted: int) -> void:
	_check(label, got, wanted)


func _check(label: String, got: Variant, wanted: Variant) -> void:
	if got == wanted:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
