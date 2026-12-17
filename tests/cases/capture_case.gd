extends Node
# Headless check of CaptureTower's rules: capture speed for one soldier and a
# squad, contested freeze, flipping an enemy tower through neutral with one
# signal per change, decay, the dead and outsiders not counting, the stop at
# match end, and the arrival transform.
#
# Time is driven by calling tower.advance() with fixed 0.05 s steps; no real
# frames pass while run() executes, so units never move.
#
# Run through tests/capture_test.gd, which loads this file at runtime.

const STEP := 0.05
const F := 0  # Unit.Team.FRIENDLY
const E := 1  # Unit.Team.ENEMY

var _failures := 0
var _events: Array = []


func run() -> void:
	GameEvents.tower_owner_changed.connect(
			func(tower, new_owner, previous): _events.append([tower, new_owner, previous]))

	_lone_unit()
	_squad()
	_speed_cap()
	_contested()
	_flip_enemy_tower()
	_decay()
	_dead_and_outside()
	_stand_transform()
	_match_end()  # Last: match_ended reaches every listener.

	print("capture_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _lone_unit() -> void:
	var world := _world()
	var tower := _tower(world, -1)
	_unit(world, F, Vector3(10, 0, 0))
	_advance(tower, 14.8)
	_check("lone unit: not yet at 14.8 s", tower.owner_team, -1)
	_check("lone unit: progress is theirs", tower.capture_team, F)
	_advance(tower, 0.3)
	_check("lone unit: captured by 15.1 s", tower.owner_team, F)
	_check("lone unit: one signal", _events.size(), 1)
	_check_true("lone unit: signal args", _events.size() == 1
			and _events[0][0] == tower and _events[0][1] == F and _events[0][2] == -1)
	_advance(tower, 5.0)
	_check("lone unit: no repeat signal while held", _events.size(), 1)
	_check_near("lone unit: held tower rests at 1", tower.capture_amount, 1.0)
	_done(world)


func _squad() -> void:
	var world := _world()
	var tower := _tower(world, -1)
	for i in 3:
		_unit(world, E, Vector3(i * 2.0, 0, 5))
	_advance(tower, 7.3)
	_check("squad: not yet at 7.3 s", tower.owner_team, -1)
	_advance(tower, 0.3)
	_check("squad: captured by 7.6 s", tower.owner_team, E)
	_done(world)


func _speed_cap() -> void:
	var world := _world()
	var tower := _tower(world, -1)
	for i in 8:
		_unit(world, F, Vector3(i, 0, 0))
	_advance(tower, 7.3)
	_check("eight units: capped at squad speed", tower.owner_team, -1)
	_done(world)


func _contested() -> void:
	var world := _world()
	var tower := _tower(world, -1)
	_unit(world, F, Vector3(5, 0, 0))
	_advance(tower, 6.0)
	var before: float = tower.capture_amount
	_unit(world, E, Vector3(-5, 0, 0))
	_advance(tower, 20.0)
	_check_near("contested: frozen", tower.capture_amount, before)
	_check("contested: no owner", tower.owner_team, -1)
	_check("contested: no signal", _events.size(), 0)
	_done(world)


func _flip_enemy_tower() -> void:
	var world := _world()
	var tower := _tower(world, E)
	_check("enemy start: owned", tower.owner_team, E)
	_check_near("enemy start: full", tower.capture_amount, 1.0)
	for i in 3:
		_unit(world, F, Vector3(i * 2.0, 0, -5))
	_advance(tower, 7.3)
	_check("flip: still enemy at 7.3 s", tower.owner_team, E)
	_check_true("flip: draining enemy progress", tower.capture_team == E
			and tower.capture_amount < 0.05)
	_advance(tower, 0.3)
	_check("flip: neutral after drain", tower.owner_team, -1)
	_check("flip: one signal so far", _events.size(), 1)
	_check_true("flip: enemy -> neutral", _events.size() >= 1
			and _events[0][1] == -1 and _events[0][2] == E)
	_advance(tower, 7.0)
	_check("flip: still neutral at 14.6 s", tower.owner_team, -1)
	_advance(tower, 0.6)
	_check("flip: friendly by 15.2 s", tower.owner_team, F)
	_check("flip: two signals total", _events.size(), 2)
	_check_true("flip: neutral -> friendly", _events.size() == 2
			and _events[1][1] == F and _events[1][2] == -1)
	_done(world)


func _decay() -> void:
	# Neutral: a half-built capture fades to empty over decay_time.
	var world := _world()
	var tower := _tower(world, -1)
	var unit := _unit(world, F, Vector3(3, 0, 0))
	_advance(tower, 7.5)
	_check_near("decay: half built", tower.capture_amount, 0.5)
	unit.free()
	_advance(tower, 7.5)
	_check_near("decay: quarter after 7.5 s alone", tower.capture_amount, 0.25)
	_advance(tower, 10.0)
	_check_near("decay: empty", tower.capture_amount, 0.0)
	_check("decay: progress nobody's", tower.capture_team, -1)
	_done(world)

	# Held: a half-drained tower refills for its holder.
	world = _world()
	tower = _tower(world, E)
	unit = _unit(world, F, Vector3(3, 0, 0))
	_advance(tower, 7.5)
	_check_near("refill: half drained", tower.capture_amount, 0.5)
	unit.free()
	_advance(tower, 30.0)
	_check_near("refill: back to full", tower.capture_amount, 1.0)
	_check("refill: still enemy", tower.owner_team, E)
	_check("refill: no signal", _events.size(), 0)
	_done(world)


func _dead_and_outside() -> void:
	var world := _world()
	var tower := _tower(world, -1)
	_unit(world, F, Vector3(25.5, 0, 0))  # Just outside 25 m.
	_unit(world, F, Vector3(0, 30, 24.5))  # Inside on XZ, high up: counts.
	var dead := _unit(world, E, Vector3(1, 0, 0))
	dead.take_damage(10000.0)
	_check("count: outsider skipped, height ignored", tower.units_inside(F), 1)
	_check("count: dead skipped", tower.units_inside(E), 0)
	_done(world)


func _stand_transform() -> void:
	var world := _world()
	# Home layout first: a tower at (0,0,200) looking at (0,0,-200) must give
	# exactly the Player node's transform in Main.tscn.
	var home := _tower(world, -1, Vector3(0, 0, 200))
	var t: Transform3D = home.stand_transform()
	_check_true("stand: home origin", t.origin.is_equal_approx(Vector3(0, 62.2, 196.4)))
	_check_true("stand: home basis is identity", t.basis.is_equal_approx(Basis.IDENTITY))

	var west := _tower(world, -1, Vector3(-150, 0, 70))
	t = west.stand_transform()
	_check_near("stand: 62.2 m up", t.origin.y, 62.2)
	var off := Vector2(t.origin.x + 150.0, t.origin.z - 70.0)
	_check_near("stand: 3.6 m off axis", off.length(), 3.6)
	var to_target := Vector3(0 - -150, 0, -200 - 70).normalized()
	_check_true("stand: -Z faces look_target", (-t.basis.z).is_equal_approx(to_target))
	_check_true("stand: offset toward look_target",
			Vector3(off.x, 0, off.y).normalized().is_equal_approx(to_target))
	_check_true("stand: upright", t.basis.y.is_equal_approx(Vector3.UP))
	_check_true("in group", west.is_in_group(&"capture_towers"))
	_done(world)


func _match_end() -> void:
	var world := _world()
	var tower := _tower(world, -1)
	_unit(world, F, Vector3(3, 0, 0))
	_advance(tower, 3.0)
	var before: float = tower.capture_amount
	GameEvents.match_ended.emit(F)
	_advance(tower, 30.0)
	_check_near("match end: progress stops", tower.capture_amount, before)
	_check("match end: no owner change", tower.owner_team, -1)
	_done(world)


# --- Helpers -----------------------------------------------------------------

func _world() -> Node3D:
	_events.clear()
	var world := Node3D.new()
	get_tree().root.add_child(world)
	return world


func _done(world: Node3D) -> void:
	# free(), not queue_free(): no frame runs between cases, and freed units
	# must leave their groups before the next case counts.
	world.free()


func _tower(parent: Node, owner_team: int, at := Vector3.ZERO) -> Node3D:
	var tower: Node3D = load("res://scripts/world/CaptureTower.gd").new()
	tower.starting_owner = owner_team
	tower.position = at
	parent.add_child(tower)
	return tower


func _unit(parent: Node, team: int, at: Vector3) -> Node3D:
	var unit: Node3D = load("res://scripts/world/Unit.gd").new()
	unit.team = team
	parent.add_child(unit)
	unit.global_position = at
	return unit


func _advance(tower: Node3D, seconds: float) -> void:
	for i in roundi(seconds / STEP):
		tower.advance(STEP)


func _check(label: String, got: int, wanted: int) -> void:
	_check_true("%s (got %d, wanted %d)" % [label, got, wanted], got == wanted)


func _check_near(label: String, got: float, wanted: float) -> void:
	_check_true("%s (got %.4f, wanted %.4f)" % [label, got, wanted], absf(got - wanted) < 0.002)


func _check_true(label: String, ok: bool) -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s" % label)
