extends Node
# Headless check of the enemy wizard's Fireball:
#   - it aims at the densest friendly cluster, not a lone soldier
#   - telegraph comes first, the cast lands `delay` later at the same point,
#     even if the target walked away in between
#   - SpellEffects damages friendlies only, with falloff, through Shield domes
#   - it stops casting after match_ended
#
# Run through tests/enemy_wizard_test.gd, which loads this file at runtime.

var _failures := 0
var _telegraphs: Array[Vector3] = []
var _casts: Array[Vector3] = []


func run() -> void:
	var world := Node3D.new()
	get_tree().root.add_child(world)
	var effects := SpellEffects.new()
	world.add_child(effects)

	var lone := _unit(world, Unit.Team.FRIENDLY, Vector3(30, 0, 0))
	var a := _unit(world, Unit.Team.FRIENDLY, Vector3(0, 0, 0))
	var b := _unit(world, Unit.Team.FRIENDLY, Vector3(2, 0, 0))
	var c := _unit(world, Unit.Team.FRIENDLY, Vector3(0, 0, 2))
	var enemy := _unit(world, Unit.Team.ENEMY, Vector3(1, 0, 1))

	var fireball := SpellLibrary.get_by_id(SpellLibrary.FIREBALL)
	var point := EnemyWizard.best_target_point(
			get_tree().get_nodes_in_group(Unit.GROUP_FRIENDLY), fireball.effect_radius)
	_check("aims at the cluster, not the lone soldier",
			int(point.distance_to(Vector3(0.67, 0, 0.67)) < 1.5), 1)

	GameEvents.enemy_spell_telegraphed.connect(
			func(_s: SpellData, at: Vector3, _d: float) -> void: _telegraphs.append(at))
	GameEvents.enemy_spell_cast.connect(
			func(_s: SpellData, at: Vector3) -> void: _casts.append(at))

	var wizard := EnemyWizard.new()
	wizard.first_cast_delay = 0.2
	wizard.telegraph_delay = 0.5
	wizard.cast_interval = 100.0
	world.add_child(wizard)

	# A Shield over `c` only: it sits 2 m from a and b, so a 1.5 m dome covers
	# just c.
	ShieldDome.spawn(world, c.global_position, Color.BLUE, Unit.Team.FRIENDLY,
			1.5, 500.0, 30.0)

	await get_tree().create_timer(0.4).timeout
	_check("telegraphed once", _telegraphs.size(), 1)
	_check("not cast yet", _casts.size(), 0)
	# The squad scatters after seeing the marker: the blast must not follow.
	var aimed_at := _telegraphs[0] if _telegraphs.size() > 0 else Vector3.INF
	b.global_position = Vector3(20, 0, 20)

	await get_tree().create_timer(0.6).timeout
	_check("cast once", _casts.size(), 1)
	_check("cast lands where it was telegraphed",
			int(_casts.size() > 0 and _casts[0].is_equal_approx(aimed_at)), 1)
	_check("friendly in the blast is hurt", int(a.health < a.max_health), 1)
	_check("friendly who moved out is spared", int(b.health == b.max_health), 1)
	_check("shielded friendly is spared", int(c.health == c.max_health), 1)
	_check("lone friendly far away is spared", int(lone.health == lone.max_health), 1)
	_check("enemy in the blast is spared", int(enemy.health == enemy.max_health), 1)
	var expected := 60.0 * (1.0 - a.global_position.distance_to(aimed_at) / 6.0)
	_check("falloff matches the player's Fireball",
			int(is_equal_approx(a.max_health - a.health, expected)), 1)

	GameEvents.match_ended.emit(Unit.Team.ENEMY)
	wizard.cast_interval = 0.1
	await get_tree().create_timer(0.8).timeout
	_check("silent after match_ended", _telegraphs.size() + _casts.size(), 2)

	print("enemy_wizard_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _unit(parent: Node, team: Unit.Team, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.team = team
	parent.add_child(unit)
	unit.global_position = at
	# Frozen: this test is about the spell, and with no floor the soldiers
	# would fall and shove each other, moving them relative to the blast.
	unit.set_physics_process(false)
	return unit


func _check(label: String, got: int, wanted: int) -> void:
	if got == wanted:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
