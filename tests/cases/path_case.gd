extends Node
# Headless check that Unit.command_follow_path walks a drawn path: each
# waypoint passed close and in order, no stray off the drawn line, the last
# point arrived at, get_remaining_path() shrinking as it goes, a straight move
# mid-path replacing the route, and stop / match end dropping it.
#
# Movement is driven by calling _physics_process with a fixed 1/60 s step on
# flat ground (height pinned to 0), so the result does not depend on how fast
# the headless loop runs.
#
# Run through tests/path_test.gd, which loads this file at runtime.

const STEP := 1.0 / 60.0

var _failures := 0


func run() -> void:
	var world := Node3D.new()
	get_tree().root.add_child(world)

	_follow_zigzag(world)
	_move_replaces_path(world)
	_stop_and_match_end(world)

	print("path_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


## A zigzag with right-angle and sharper corners, points 4 m apart: the
## shape a player draws when steering round something.
func _follow_zigzag(world: Node3D) -> void:
	var unit := _unit(world, Vector3.ZERO)
	var points: Array[Vector3] = [
		Vector3(0, 0, -4), Vector3(0, 0, -8), Vector3(4, 0, -8),
		Vector3(8, 0, -8), Vector3(8, 0, -4), Vector3(12, 0, -4),
		Vector3(12, 0, -8), Vector3(16, 0, -12),
	]
	unit.command_follow_path(points)
	_check("remaining path is the whole path", unit.get_remaining_path().size(), points.size())
	_check("destination is the last point",
			int(unit.get_destination().is_equal_approx(points[-1])), 1)

	var polyline: Array[Vector3] = [Vector3.ZERO]
	polyline.append_array(points)

	var closest: Array[float] = []
	closest.resize(points.size())
	closest.fill(INF)
	var first_reached: Array[int] = []
	first_reached.resize(points.size())
	first_reached.fill(-1)
	var worst_stray := 0.0
	var shrank_monotonic := true
	var last_remaining := points.size()
	var frames := 0

	while unit.has_destination() and frames < 60 * 30:
		_step(unit)
		frames += 1
		var remaining := unit.get_remaining_path().size()
		if remaining > last_remaining:
			shrank_monotonic = false
		last_remaining = remaining
		for i in points.size():
			var d := _flat(unit.global_position - points[i])
			closest[i] = minf(closest[i], d)
			if first_reached[i] < 0 and d <= unit.path_pass_radius + 0.05:
				first_reached[i] = frames
		worst_stray = maxf(worst_stray, _distance_to_polyline(unit.global_position, polyline))

	_check("arrives (%d frames)" % frames, int(not unit.has_destination()), 1)
	_check("ends at the last point (%.2f m)" % _flat(unit.global_position - points[-1]),
			int(_flat(unit.global_position - points[-1]) <= unit.arrive_radius + 0.05), 1)
	for i in points.size() - 1:
		_check("passes waypoint %d (%.2f m)" % [i, closest[i]],
				int(closest[i] <= unit.path_pass_radius + 0.05), 1)
	var in_order := true
	for i in range(1, points.size()):
		if first_reached[i] < first_reached[i - 1]:
			in_order = false
	_check("waypoints reached in order", int(in_order), 1)
	_check("stays on the drawn line (worst %.2f m)" % worst_stray, int(worst_stray <= 1.2), 1)
	_check("remaining path only ever shrinks", int(shrank_monotonic), 1)
	_check("remaining path empty on arrival", unit.get_remaining_path().size(), 0)
	unit.queue_free()


func _move_replaces_path(world: Node3D) -> void:
	var unit := _unit(world, Vector3(40, 0, 0))
	var points: Array[Vector3] = [
		Vector3(40, 0, -5), Vector3(45, 0, -5), Vector3(45, 0, -10), Vector3(50, 0, -10),
	]
	unit.command_follow_path(points)
	for i in 70:
		_step(unit)
	var before := unit.get_remaining_path().size()
	_check("partway along, path has shrunk (%d left)" % before, int(before < points.size() and before > 0), 1)

	var target := Vector3(30, 0, 5)
	unit.command_move_to(target)
	var after := unit.get_remaining_path()
	_check("move order leaves one waypoint", after.size(), 1)
	_check("that waypoint is the move target",
			int(after.size() == 1 and after[0].is_equal_approx(target)), 1)
	_check("destination is the move target", int(unit.get_destination().is_equal_approx(target)), 1)

	var frames := 0
	while unit.has_destination() and frames < 60 * 20:
		_step(unit)
		frames += 1
	_check("arrives at the move target",
			int(_flat(unit.global_position - target) <= unit.arrive_radius + 0.05), 1)
	unit.queue_free()


func _stop_and_match_end(world: Node3D) -> void:
	var points: Array[Vector3] = [Vector3(-40, 0, -5), Vector3(-40, 0, -10)]

	var stopped := _unit(world, Vector3(-40, 0, 0))
	stopped.command_follow_path(points)
	stopped.stop()
	_check("stop clears the path", stopped.get_remaining_path().size(), 0)
	_check("stop clears the destination", int(stopped.has_destination()), 0)

	var empty: Array[Vector3] = []
	stopped.command_follow_path(empty)
	_check("an empty path is not an order", int(stopped.has_destination()), 0)

	var ended := _unit(world, Vector3(-50, 0, 0))
	ended.command_follow_path(points)
	ended._on_match_ended(0)
	_check("match end clears the path", ended.get_remaining_path().size(), 0)
	ended.command_follow_path(points)
	_check("no orders after match end", int(ended.has_destination()), 0)

	var dying := _unit(world, Vector3(-60, 0, 0))
	dying.command_follow_path(points)
	dying.take_damage(dying.max_health * 2.0)
	_check("the dead drop their path", dying.get_remaining_path().size(), 0)


## A bare Unit: no collider, no visual. auto_engage off so nothing but the
## order moves it, and physics processing off so only _step advances it.
func _unit(parent: Node, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.auto_engage = false
	parent.add_child(unit)
	unit.global_position = at
	unit.set_physics_process(false)
	return unit


func _step(unit: Unit) -> void:
	unit._physics_process(STEP)
	# Flat ground with no collider: hold the feet at zero instead of falling.
	unit.velocity.y = 0.0
	unit.global_position.y = 0.0


func _distance_to_polyline(p: Vector3, line: Array[Vector3]) -> float:
	var best := INF
	for i in line.size() - 1:
		var a := Vector2(line[i].x, line[i].z)
		var b := Vector2(line[i + 1].x, line[i + 1].z)
		var q := Vector2(p.x, p.z)
		var t := clampf((q - a).dot(b - a) / maxf((b - a).length_squared(), 0.0001), 0.0, 1.0)
		best = minf(best, q.distance_to(a + (b - a) * t))
	return best


func _flat(v: Vector3) -> float:
	v.y = 0.0
	return v.length()


func _check(label: String, got: int, wanted: int) -> void:
	if got == wanted:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
