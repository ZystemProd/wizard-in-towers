extends Node
# Headless check of the enemy's mana (Milestone 3, decision 6):
#   - ManaPool: starts full, spend is all-or-nothing, base regen plus the
#     per-tower bonus, capped at max
#   - EnemyWizard with a pool pays 25 a Fireball, and when it cannot pay it
#     retries within mana_retry_interval rather than a whole cast_interval
#   - EnemyCommander auto_summon keeps one Fireball in reserve when the wizard
#     draws on the pool, and not when it does not
#   - the summon mix is two footmen to one archer
#   - 60 s of simulated time: the enemy summons, the wizard still casts, and
#     the squad count never passes the cap
#
# Time is driven by hand, so nothing here waits on frames.
# Run through tests/enemy_mana_test.gd.

var _failures := 0
var _telegraphs := 0


func run() -> void:
	var world := Node3D.new()
	get_tree().root.add_child(world)
	GameEvents.enemy_spell_telegraphed.connect(
			func(_s: SpellData, _at: Vector3, _d: float) -> void: _telegraphs += 1)

	var spawner := UnitSpawner.new()
	spawner.footman_scene = load("res://scenes/units/Footman.tscn")
	spawner.archer_scene = load("res://scenes/units/Archer.tscn")
	spawner.opening_footmen = 0
	spawner.opening_archers = 0
	spawner.friendly_muster = Vector3(0, 0, 525)
	spawner.enemy_muster = Vector3(0, 0, -525)
	spawner.units_root = world
	world.add_child(spawner)
	GameEvents.squad_summoned.connect(
			func(_t: int, _sq: int, _id: StringName, units: Array) -> void:
				for unit in units:
					(unit as Node).set_physics_process(false))

	var west := CaptureTower.new()
	west.position = Vector3(-420, 0, -260)
	world.add_child(west)
	west.set_physics_process(false)
	var centre := CaptureTower.new()
	centre.position = Vector3.ZERO
	world.add_child(centre)
	centre.set_physics_process(false)

	# A friendly target for the wizard, frozen in place.
	var target := Unit.new()
	target.team = Unit.Team.FRIENDLY
	world.add_child(target)
	target.global_position = Vector3(0, 0, 300)
	target.set_physics_process(false)

	_pool(world, west)
	_wizard(world)
	_reserve(world, spawner)
	_mix(world, spawner)
	_sixty_seconds(world, spawner)

	world.free()
	print("enemy_mana_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _pool(world: Node, tower: CaptureTower) -> void:
	var pool := _new_pool(world)
	_check("pool starts full", pool.current == 100.0)
	_check("spend 30 succeeds", pool.spend(30.0) and pool.current == 70.0)
	_check("spend beyond the pool fails and takes nothing", not pool.spend(80.0) and pool.current == 70.0)
	pool.advance(1.0)
	_check("6/s base regen (%.2f)" % pool.current, is_equal_approx(pool.current, 76.0))
	tower.owner_team = Unit.Team.ENEMY
	pool.advance(1.0)
	_check("+1.5/s per held tower (%.2f)" % pool.current, is_equal_approx(pool.current, 83.5))
	tower.owner_team = Unit.Team.FRIENDLY
	pool.advance(1.0)
	_check("the other side's tower adds nothing", is_equal_approx(pool.current, 89.5))
	tower.owner_team = CaptureTower.NEUTRAL
	pool.advance(100.0)
	_check("capped at max", pool.current == 100.0)
	pool.queue_free()


func _wizard(world: Node) -> void:
	var pool := _new_pool(world)
	pool.current = 30.0
	var wizard := EnemyWizard.new()
	wizard.mana_pool = pool
	wizard.first_cast_delay = 0.1
	wizard.telegraph_delay = 0.5
	wizard.cast_interval = 8.0
	world.add_child(wizard)
	wizard.set_process(false)
	_check("wizard reserves one Fireball in its pool", pool.reserved == 25.0)

	var before := _telegraphs
	wizard._process(0.2)
	_check("first cast telegraphed", _telegraphs == before + 1)
	_check("it cost 25 (%.1f left)" % pool.current, is_equal_approx(pool.current, 5.0))
	# Land it and wait out the interval with no income.
	# The next cast is due at 8.2 s; by 8.7 s it has been tried and held.
	for i in 85:
		wizard._process(0.1)
	_check("second cast held for mana", _telegraphs == before + 1)
	pool.current = 25.0
	wizard._process(0.6)
	_check("held cast goes out within the retry interval", _telegraphs == before + 2)
	_check("and is paid for", is_equal_approx(pool.current, 0.0))
	wizard.queue_free()
	pool.queue_free()


func _reserve(world: Node, spawner: UnitSpawner) -> void:
	var summoner := _new_summoner(world, spawner)
	var pool := _new_pool(world)
	pool.reserved = 25.0  # as EnemyWizard sets it
	var cmd := _new_commander(world, pool, summoner)

	pool.current = 74.0
	_check("no footman that would eat the Fireball reserve", cmd.try_summon() == &"")
	_check("nothing spent", pool.current == 74.0)
	pool.current = 75.0
	_check("footman once the reserve is covered", cmd.try_summon() == &"footman")
	_check("50 spent, the reserve left (%.1f)" % pool.current, is_equal_approx(pool.current, 25.0))
	_check("summoner got it", summoner.pending_count(1) == 1)

	# With no wizard drawing on the pool there is nothing to hold back.
	var free_pool := _new_pool(world)
	free_pool.current = 50.0
	var summoner2 := _new_summoner(world, spawner)
	var cmd2 := _new_commander(world, free_pool, summoner2)
	_check("no reserve without a wizard on the pool", cmd2.try_summon() == &"footman"
			and free_pool.current == 0.0)

	# The friendly instance never summons on its own.
	var fresh := EnemyCommander.new()
	_check("auto_summon defaults off", not fresh.auto_summon)
	fresh.free()
	for node in [cmd, cmd2, summoner, summoner2, pool, free_pool]:
		node.free()


func _mix(world: Node, spawner: UnitSpawner) -> void:
	var summoner := _new_summoner(world, spawner)
	summoner.max_squads = 100
	var pool := _new_pool(world)
	var cmd := _new_commander(world, pool, summoner)
	var order: Array = []
	for i in 6:
		pool.current = 1000.0
		order.append(String(cmd.try_summon()))
		summoner.advance(25.0)  # past every cooldown and delay
	_check("mix is two footmen per archer (%s)" % ", ".join(order),
			order == ["footman", "footman", "archer", "footman", "footman", "archer"])
	for node in [cmd, summoner, pool]:
		node.free()
	for unit in get_tree().get_nodes_in_group(Unit.GROUP_ENEMY):
		unit.free()


func _sixty_seconds(world: Node, spawner: UnitSpawner) -> void:
	var summoner := _new_summoner(world, spawner)
	var pool := _new_pool(world)
	var wizard := EnemyWizard.new()
	wizard.mana_pool = pool
	world.add_child(wizard)
	wizard.set_process(false)
	var cmd := _new_commander(world, pool, summoner)

	# Two squads already out, as if from the opening army, so the cap binds.
	for i in 2:
		for unit in spawner.deploy_squad(Unit.Team.ENEMY, Unit.Role.MELEE, 3, Vector3(i * 20, 0, -525)):
			unit.set_physics_process(false)

	var summons := {"footman": 0, "archer": 0}
	var most := 0
	var lowest := INF
	var casts_before := _telegraphs
	var dt := 0.1
	var think_left := 0.0
	for step in 600:
		pool.advance(dt)
		wizard._process(dt)
		summoner.advance(dt)
		think_left -= dt
		if think_left <= 0.0:
			think_left = cmd.think_interval
			cmd.think()
			var got := cmd.try_summon()
			if got != &"":
				summons[String(got)] += 1
		most = maxi(most, summoner.squad_count(1))
		lowest = minf(lowest, pool.current)
	var casts := _telegraphs - casts_before
	print("  60 s: footmen %d, archers %d, Fireballs %d, most squads %d, lowest mana %.1f" % [
			summons["footman"], summons["archer"], casts, most, lowest])
	_check("enemy summoned over 60 s", summons["footman"] + summons["archer"] >= 3)
	_check("never past the cap of 5", most <= 5)
	_check("reached the cap", most == 5)
	_check("wizard kept casting (%d)" % casts, casts >= 6)
	_check("pool never negative", lowest >= 0.0)
	for node in [cmd, wizard, summoner, pool]:
		node.free()


func _new_pool(world: Node) -> ManaPool:
	var pool := ManaPool.new()
	pool.team = Unit.Team.ENEMY
	world.add_child(pool)
	pool.set_physics_process(false)
	return pool


func _new_summoner(world: Node, spawner: UnitSpawner) -> Summoner:
	var summoner := Summoner.new()
	summoner.spawner = spawner
	world.add_child(summoner)
	summoner.set_physics_process(false)
	return summoner


func _new_commander(world: Node, pool: ManaPool, summoner: Summoner) -> EnemyCommander:
	var cmd := EnemyCommander.new()
	cmd.team = Unit.Team.ENEMY
	cmd.active = false
	cmd.auto_summon = true
	cmd.mana_pool = pool
	cmd.summoner = summoner
	world.add_child(cmd)
	return cmd


func _check(label: String, ok: bool) -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s" % label)
