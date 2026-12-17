extends Node
# Headless check of the Fireball as a projectile:
#   - the player's Fireball launches a ball from the camera, deals no damage at
#     cast time, and deals the usual falloff damage when the ball lands
#   - a Shield raised while the ball is in the air still soaks the blast
#   - other POINT spells (Lightning) still hit at once
#   - the enemy wizard's ball leaves its tower top and lands with the telegraph,
#     and a Shield raised during the telegraph still protects
#
# Run through tests/fireball_test.gd, which loads this file at runtime.

var _failures := 0
var _enemy_casts: Array[float] = []
var _clock := 0.0


func _process(delta: float) -> void:
	_clock += delta


func run() -> void:
	var world := Node3D.new()
	get_tree().root.add_child(world)
	var effects := SpellEffects.new()
	world.add_child(effects)

	# A camera standing where the player's tower top would be. SpellEffects
	# finds it through the viewport, the same way it does in Main.tscn.
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.global_position = Vector3(0, 92, 300)
	camera.current = true

	var fireball := SpellLibrary.get_by_id(SpellLibrary.FIREBALL)
	var lightning := SpellLibrary.get_by_id(SpellLibrary.LIGHTNING)

	# --- Player Fireball: no damage at cast, damage on arrival -------------
	var hit := _unit(world, Unit.Team.ENEMY, Vector3(1, 0, 0))
	var shielded := _unit(world, Unit.Team.ENEMY, Vector3(40, 0, 0))

	GameEvents.spell_cast.emit(fireball, Vector3.ZERO, null)
	var balls := get_tree().get_nodes_in_group(FireballProjectile.GROUP)
	_check("cast launches one ball", balls.size(), 1)
	var ball := balls[0] as FireballProjectile if balls.size() > 0 else null
	_check("ball leaves from near the camera",
			int(ball != null and ball.global_position.distance_to(camera.global_position) < 3.0), 1)
	var flight := ball.flight_time() if ball != null else 0.0
	_check("flight time within 1.2-2.5 s", int(flight >= 1.2 and flight <= 2.5), 1)
	_check("no damage at cast time", int(hit.health == hit.max_health), 1)

	await get_tree().create_timer(flight * 0.5).timeout
	_check("no damage mid-flight", int(hit.health == hit.max_health), 1)
	_check("ball is airborne mid-flight",
			int(ball != null and is_instance_valid(ball) and ball.global_position.y > 10.0), 1)

	await get_tree().create_timer(flight * 0.5 + 0.2).timeout
	var expected := 60.0 * (1.0 - 1.0 / fireball.effect_radius)
	_check("falloff damage applied on arrival",
			int(is_equal_approx(hit.max_health - hit.health, expected)), 1)
	_check("ball has left its group on arrival",
			get_tree().get_nodes_in_group(FireballProjectile.GROUP).size(), 0)

	# --- Shield raised while the ball is in the air ------------------------
	GameEvents.spell_cast.emit(fireball, shielded.global_position, null)
	await get_tree().create_timer(0.3).timeout
	ShieldDome.spawn(world, shielded.global_position, Color.BLUE, Unit.Team.ENEMY,
			3.0, 500.0, 30.0)
	await get_tree().create_timer(2.6).timeout
	_check("shield raised mid-flight soaks the blast",
			int(shielded.health == shielded.max_health), 1)

	# --- Lightning stays instant --------------------------------------------
	var zapped := _unit(world, Unit.Team.ENEMY, Vector3(-40, 0, 0))
	GameEvents.spell_cast.emit(lightning, zapped.global_position, null)
	_check("lightning hits at once", int(zapped.health < zapped.max_health), 1)
	_check("lightning launches no ball",
			get_tree().get_nodes_in_group(FireballProjectile.GROUP).size(), 0)

	# --- Enemy wizard: ball from its tower, lands with the telegraph -------
	var target := _unit(world, Unit.Team.FRIENDLY, Vector3(0, 0, 100))
	GameEvents.enemy_spell_cast.connect(
			func(_s: SpellData, _at: Vector3) -> void: _enemy_casts.append(_clock))

	var wizard := EnemyWizard.new()
	wizard.first_cast_delay = 0.1
	wizard.telegraph_delay = 2.0
	wizard.cast_interval = 100.0
	world.add_child(wizard)
	wizard.global_position = Vector3(0, 30, -500)

	var telegraphed_at := -1.0
	var give_up := _clock + 1.0
	while telegraphed_at < 0.0 and _clock < give_up:
		await get_tree().process_frame
		if wizard._pending_left > 0.0:
			telegraphed_at = _clock
	_check("enemy telegraphed", int(telegraphed_at >= 0.0), 1)

	# The tower is ~600 m from the target: a 2.0 s flight, so it launches at
	# once. Look for it within a few frames.
	var enemy_ball: FireballProjectile = null
	for i in 5:
		for node in get_tree().get_nodes_in_group(FireballProjectile.GROUP):
			enemy_ball = node as FireballProjectile
		if enemy_ball != null:
			break
		await get_tree().process_frame
	_check("enemy ball launched", int(enemy_ball != null), 1)
	_check("enemy ball leaves from the tower top",
			int(enemy_ball != null and enemy_ball.global_position.y > 60.0), 1)

	# Shield up a second into the telegraph, well before the ball lands.
	await get_tree().create_timer(1.0).timeout
	_check("enemy blast not landed yet", _enemy_casts.size(), 0)
	_check("target untouched mid-flight", int(target.health == target.max_health), 1)
	ShieldDome.spawn(world, target.global_position, Color.BLUE, Unit.Team.FRIENDLY,
			3.0, 500.0, 30.0)

	await get_tree().create_timer(1.3).timeout
	_check("enemy blast landed once", _enemy_casts.size(), 1)
	var landed_after := (_enemy_casts[0] - telegraphed_at) if _enemy_casts.size() > 0 else -1.0
	_check("lands telegraph_delay after the marker (+-0.1 s)",
			int(absf(landed_after - 2.0) < 0.1), 1)
	_check("enemy ball gone after landing",
			get_tree().get_nodes_in_group(FireballProjectile.GROUP).size(), 0)
	_check("shield raised during the telegraph protects",
			int(target.health == target.max_health), 1)

	print("fireball_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _unit(parent: Node, team: Unit.Team, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.team = team
	parent.add_child(unit)
	unit.global_position = at
	# Frozen, as in enemy_wizard_case: with no floor they would fall away
	# from the blast.
	unit.set_physics_process(false)
	return unit


func _check(label: String, got: int, wanted: int) -> void:
	if got == wanted:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
