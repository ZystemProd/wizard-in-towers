extends SceneTree
# Headless check that a ShieldDome soaks damage for its own team inside its
# radius, passes overflow through, ignores enemies and outsiders, and stops
# absorbing once broken.

var _failures := 0


func _initialize() -> void:
	# The root is not inside the tree yet during _initialize, so nodes added
	# now have no get_tree(). Run once the loop has started.
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)

	var dome := ShieldDome.spawn(world, Vector3.ZERO, Color.BLUE, Unit.Team.FRIENDLY,
			10.0, 50.0, 8.0)

	var inside := _unit(world, Unit.Team.FRIENDLY, Vector3(3, 0, 0))
	var outside := _unit(world, Unit.Team.FRIENDLY, Vector3(12, 0, 0))
	var enemy := _unit(world, Unit.Team.ENEMY, Vector3(2, 0, 0))
	var on_slope := _unit(world, Unit.Team.FRIENDLY, Vector3(0, 6, 9.5))

	inside.take_damage(30.0)
	_check("absorbed hit leaves health full", inside.health, 100.0)
	_check("pool drained by hit", dome.remaining(), 20.0)

	outside.take_damage(30.0)
	_check("unit outside radius is hit", outside.health, 70.0)

	enemy.take_damage(30.0)
	_check("enemy inside dome is hit", enemy.health, 70.0)
	_check("enemy hit costs the pool nothing", dome.remaining(), 20.0)

	on_slope.take_damage(5.0)
	_check("radius is measured on the ground", on_slope.health, 100.0)

	inside.take_damage(25.0)
	_check("overflow past the pool reaches health", inside.health, 90.0)
	_check("broken dome leaves its group",
			float(get_nodes_in_group(ShieldDome.GROUP).size()), 0.0)

	inside.take_damage(10.0)
	_check("broken dome absorbs nothing", inside.health, 80.0)

	print("shield_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	quit(1 if _failures > 0 else 0)


func _unit(parent: Node, team: Unit.Team, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.team = team
	parent.add_child(unit)
	unit.global_position = at
	return unit


func _check(label: String, got: float, wanted: float) -> void:
	if is_equal_approx(got, wanted):
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
