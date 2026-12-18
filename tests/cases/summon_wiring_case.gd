extends Node
# Summoning in the real Main.tscn, with real frames: the wiring the gameplay
# handoff asks the manager to add (World/Summoner, World/EnemyMana, the rival
# EnemyCommander on auto_summon, EnemyWizard paying from the pool). If the
# scene already has World/Summoner this uses it as wired, so the check keeps
# working after the merge.
#
# Runs ~70 s of game time at 8x and checks: the enemy summons and its squads
# leave home for a tower, the cap holds, the wizard still casts, and a
# friendly squad summoned the way PlayerController will (Summoner.summon) is
# left alone by the FriendlyCommander and holds where it was sent.
#
# Run through tests/summon_wiring_test.gd. Slow (~10-20 s wall clock).

const GAME_SECONDS := 70.0
const TIME_SCALE := 8.0
const FRIENDLY_DROP := Vector3(-200, 0, 380)

var _failures := 0
var _enemy_summons := 0
var _casts := 0
var _friendly_squad := -1
var _friendly_units: Array = []


func run() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	var world: Node = main.get_node("World")
	if not world.has_node("Summoner"):
		print("  (wiring Summoner and EnemyMana in code, as the handoff describes)")
		var summoner := Summoner.new()
		summoner.name = "Summoner"
		summoner.spawner = world.get_node("UnitSpawner")
		world.add_child(summoner)
		var pool := ManaPool.new()
		pool.name = "EnemyMana"
		pool.team = 1
		world.add_child(pool)
		var cmd: EnemyCommander = world.get_node("EnemyCommander")
		cmd.auto_summon = true
		cmd.mana_pool = pool
		cmd.summoner = summoner
		(world.get_node("EnemyWizard") as EnemyWizard).mana_pool = pool
	get_tree().root.add_child(main)

	var summoner: Summoner = world.get_node("Summoner")
	var pool: ManaPool = world.get_node("EnemyMana")
	_check("EnemyWizard reserved a Fireball in EnemyMana", pool.reserved == 25.0)
	_check("FriendlyCommander does not auto-summon",
			not (world.get_node("FriendlyCommander") as EnemyCommander).auto_summon)

	GameEvents.squad_summon_started.connect(
			func(team: int, _id: StringName, _o: Vector3, _d: Vector3, _delay: float) -> void:
				if team == 1:
					_enemy_summons += 1)
	GameEvents.squad_summoned.connect(
			func(team: int, squad_id: int, _id: StringName, units: Array) -> void:
				if team == 0:
					_friendly_squad = squad_id
					_friendly_units = units)
	GameEvents.enemy_spell_telegraphed.connect(
			func(_s: SpellData, _at: Vector3, _d: float) -> void: _casts += 1)

	# Let the opening armies deploy, then summon for the player as
	# PlayerController will once the war table is in (mana is not modelled).
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("player summon accepted", summoner.summon(0, &"footman", FRIENDLY_DROP))

	Engine.time_scale = TIME_SCALE
	var most := 0
	var lowest := INF
	# A SceneTreeTimer runs on scaled time, so this is game seconds.
	var clock := get_tree().create_timer(GAME_SECONDS)
	var started_ms := Time.get_ticks_msec()
	while clock.time_left > 0.0:
		await get_tree().physics_frame
		most = maxi(most, summoner.squad_count(1))
		lowest = minf(lowest, pool.current)
	Engine.time_scale = 1.0
	var elapsed := GAME_SECONDS
	print("  wall clock %.1f s" % ((Time.get_ticks_msec() - started_ms) / 1000.0))

	var away := 0
	var enemy_home := (world.get_node("UnitSpawner") as UnitSpawner).enemy_muster
	for node in get_tree().get_nodes_in_group(Unit.GROUP_ENEMY):
		var unit := node as Unit
		if unit != null and not unit.is_dead() and unit.global_position.distance_to(enemy_home) > 80.0:
			away += 1
	print("  %.0f s: enemy summons %d, most enemy squads %d, Fireballs %d, lowest mana %.1f, enemy soldiers off home %d" % [
			elapsed, _enemy_summons, most, _casts, lowest, away])
	_check("enemy summoned", _enemy_summons >= 2)
	_check("enemy squads never past the cap", most <= summoner.max_squads)
	_check("wizard cast", _casts >= 5)
	_check("enemy army left home", away > 0)

	var living: Array = _friendly_units.filter(
			func(u) -> bool: return is_instance_valid(u) and not (u as Unit).is_dead())
	_check("friendly summon arrived on the field", _friendly_squad >= 0 and living.size() > 0)
	if living.size() > 0:
		var centre := Vector3.ZERO
		for unit: Unit in living:
			centre += unit.global_position
		centre /= living.size()
		var off := Vector2(centre.x - FRIENDLY_DROP.x, centre.z - FRIENDLY_DROP.z).length()
		_check("friendly summon holds at its drop (%.1f m off)" % off, off < 12.0)

	main.queue_free()
	print("summon_wiring_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _check(label: String, ok: bool) -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s" % label)
