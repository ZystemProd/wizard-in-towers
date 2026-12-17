extends SceneTree
# Headless check of the tactical map's squad logic, with no mouse: squad
# grouping and centroids, squadless units acting as squads of one, click and
# box selection widening to whole squads, drawn orders preserving formation,
# the enemy telegraph countdown, and the match HUD's ward bars and result.
#
# The map is 216 px square with 8 px padding and world_bounds 200 m square
# centred on the origin, so one map pixel is one metre and world (x, z) is at
# map (x + 108, z + 108).

var _failures := 0


func _initialize() -> void:
	# The root is not inside the tree yet during _initialize, so nodes added
	# now have no get_tree(). Run once the loop has started.
	_run.call_deferred()


func _run() -> void:
	# The test script compiles before autoloads exist, so the GameEvents name
	# is not available here; look the instance up instead.
	var events: Node = root.get_node_or_null("GameEvents")
	if events == null:
		print("squad_map_test: FAIL (GameEvents autoload missing)")
		quit(1)
		return

	var world := Node3D.new()
	root.add_child(world)

	# TacticalMap and MatchHud name the GameEvents autoload, which does not exist
	# yet when this script compiles; load them now that it does.
	var map: Control = load("res://scripts/ui/TacticalMap.gd").new()
	map.sample_terrain_height = false
	map.size = Vector2(216, 216)
	root.add_child(map)

	# Squad 0: three soldiers around (-20, 0, 30). Squad 1: two around (40, 0, 30).
	var a0 := _unit(world, Unit.Team.FRIENDLY, 0, Vector3(-22, 0, 30))
	var a1 := _unit(world, Unit.Team.FRIENDLY, 0, Vector3(-20, 0, 33))
	var a2 := _unit(world, Unit.Team.FRIENDLY, 0, Vector3(-18, 0, 27))
	var b0 := _unit(world, Unit.Team.FRIENDLY, 1, Vector3(39, 0, 30))
	var b1 := _unit(world, Unit.Team.FRIENDLY, 1, Vector3(41, 0, 30))
	var loner := _unit(world, Unit.Team.FRIENDLY, -1, Vector3(0, 0, -50))
	var loner2 := _unit(world, Unit.Team.FRIENDLY, -1, Vector3(2, 0, -50))
	# Same squad number on the other team: must not merge with squad 0.
	var e0 := _unit(world, Unit.Team.ENEMY, 0, Vector3(-20, 0, -30))

	# --- SquadOrders ---------------------------------------------------------
	var squads := SquadOrders.group_by_squad([a0, a1, a2, b0, b1, loner, loner2, e0])
	_check("grouping: 2 squads + 2 loners + 1 enemy squad", squads.size(), 5)
	_check_v("centroid of squad 0", SquadOrders.centroid([a0, a1, a2]), Vector3(-20, 0, 30))
	_check("squadless unit is a squad of one",
			SquadOrders.expand_to_squads([loner], [a0, loner, loner2]).size(), 1)
	_check("same squad_id on enemy team does not merge",
			SquadOrders.expand_to_squads([a0], [a0, a1, a2, e0]).size(), 3)

	var targets := SquadOrders.formation_targets([a0, a1, a2], Vector3(-20, 0, 30),
			Vector3(10, 5, -10))
	_check_v("formation keeps offset (a0)", targets[a0], Vector3(8, 5, -10))
	_check_v("formation keeps offset (a1)", targets[a1], Vector3(10, 5, -7))
	_check_v("formation keeps offset (a2)", targets[a2], Vector3(12, 5, -13))

	# --- Click selection widens to the squad ---------------------------------
	map.press_at(_m(-22, 30))
	map.release_at(_m(-22, 30), false)
	_check("click on a soldier selects his squad", map.selected.size(), 3)
	_check("selection flag set", 1 if a1.selected else 0, 1)
	_check("other squad not flagged", 1 if b0.selected else 0, 0)

	map.press_at(_m(0, -50))
	map.release_at(_m(0, -50), true)
	_check("shift-click adds a loner alone", map.selected.size(), 4)

	map.press_at(_m(-90, -90))
	map.release_at(_m(-90, -90), false)
	_check("click on bare paper clears", map.selected.size(), 0)

	# --- Banner hit test ------------------------------------------------------
	# Squad 1's banner sits above its centroid (40, 30).
	var banner := _m(40, 30) + Vector2(map.marker_flag_size.x * 0.5,
			-map.marker_pole_height - map.marker_flag_size.y * 0.5)
	_check("pressing a squad banner picks the squad", map.squad_at(banner).size(), 2)

	# --- Box selection touching one soldier takes the whole squad ------------
	# Starts more than select_radius from any blip, or it would be an order.
	map.press_at(_m(25, 20))
	map.drag_to(_m(39.5, 34))
	map.release_at(_m(39.5, 34), false)
	_check("box touching one soldier selects whole squad", map.selected.size(), 2)

	map.press_at(_m(-60, -60))
	map.drag_to(_m(-70, -70))
	map.release_at(_m(-70, -70), false)
	_check("box on empty paper clears", map.selected.size(), 0)

	# --- Drawn order: unselected squad --------------------------------------
	var orders := []
	events.move_order_issued.connect(func(units, dest): orders.append([units, dest]))

	map.press_at(_m(-20, 33))
	_check("press on squad captures", 1 if map.is_capturing() else 0, 1)
	map.drag_to(_m(-10, 20))
	map.drag_to(_m(0, 10))
	map.release_at(_m(10, 0), false)
	_check("drawn order emits move_order_issued", orders.size(), 1)
	_check("drawn order moves the dragged squad only", (orders[0][0] as Array).size(), 3)
	_check_v("drawn order destination is arrow end", orders[0][1], Vector3(10, 0, 0))
	_check_v("a0 keeps formation", a0.get_destination(), Vector3(8, 0, 0))
	_check_v("a1 keeps formation", a1.get_destination(), Vector3(10, 0, 3))
	_check("other squad not ordered", 1 if b0.has_destination() else 0, 0)
	_check("ordered squad becomes the selection", map.selected.size(), 3)

	# --- Drawn order: selected squad carries the selection with it ----------
	map.press_at(_m(39, 30))
	map.release_at(_m(39, 30), true)
	_check("shift-click adds squad 1", map.selected.size(), 5)
	map.press_at(_m(41, 30))
	map.drag_to(_m(50, 50))
	map.release_at(_m(60, 70), false)
	_check("dragging a selected squad orders the whole selection",
			(orders[1][0] as Array).size(), 5)
	# Anchor is squad 1's centroid (40, 30) -> (60, 70): shift (+20, +40).
	_check_v("dragged squad lands on arrow end", b0.get_destination(), Vector3(59, 0, 70))
	_check_v("rest of selection keeps relative position",
			a0.get_destination(), Vector3(-2, 0, 70))

	# --- Drag starting on empty paper is a box, not an order -----------------
	var before := orders.size()
	map.press_at(_m(-80, 80))
	map.drag_to(_m(-60, 60))
	map.release_at(_m(-60, 60), false)
	_check("drag from empty paper issues no order", orders.size(), before)

	# --- Right-click fallback ------------------------------------------------
	map.select_units([b0, b1] as Array[Node])
	map._issue_move_order(_m(0, 0))
	_check_v("right-click keeps formation", b1.get_destination(), Vector3(1, 0, 0))

	# --- Orders are clamped to the battlefield ------------------------------
	map.select_units([b0, b1] as Array[Node])
	map.order_units(map.selected, Vector3(40, 0, 30), _m(100, 0))
	_check_v("formation clamped at map edge", b1.get_destination(), Vector3(100, 0, 0))

	# --- Telegraph ------------------------------------------------------------
	var fireball := SpellData.new()
	fireball.effect_radius = 6.0
	events.enemy_spell_telegraphed.emit(fireball, Vector3(0, 0, 20), 1.0)
	_check("telegraph appears", map.telegraph_count(), 1)
	map._tick_telegraphs(0.5)
	_check("telegraph still counting", map.telegraph_count(), 1)
	map._tick_telegraphs(0.6 + map.telegraph_impact_time)
	_check("telegraph gone after delay + flash", map.telegraph_count(), 0)
	events.enemy_spell_telegraphed.emit(fireball, Vector3(0, 0, 20), 3.0)
	events.enemy_spell_cast.emit(fireball, Vector3(0, 0, 20))
	map._tick_telegraphs(map.telegraph_impact_time + 0.01)
	_check("telegraph cleared when spell lands", map.telegraph_count(), 0)

	# --- Match HUD -------------------------------------------------------------
	var hud: Control = load("res://scripts/ui/MatchHud.gd").new()
	root.add_child(hud)
	_check("hud ignores the mouse", hud.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	var stoppers := 0
	for child in hud.find_children("*", "Control", true, false):
		if (child as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			stoppers += 1
	_check("no hud child takes the mouse", stoppers, 0)
	events.ward_changed.emit(Unit.Team.ENEMY, 25.0, 100.0)
	_check_f("enemy ward bar", hud.ward_fraction(Unit.Team.ENEMY), 0.25)
	_check_f("friendly ward bar untouched", hud.ward_fraction(Unit.Team.FRIENDLY), 1.0)
	_check("no result mid-match", 1 if hud.result_text() == "" else 0, 1)
	events.match_ended.emit(Unit.Team.FRIENDLY)
	_check("victory shown", 1 if hud.result_text() == "Victory" else 0, 1)
	events.match_ended.emit(Unit.Team.ENEMY)
	_check("defeat shown", 1 if hud.result_text() == "Defeat" else 0, 1)

	print("squad_map_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	quit(1 if _failures > 0 else 0)


## World (x, z) -> map pixels for this test's map.
func _m(x: float, z: float) -> Vector2:
	return Vector2(x + 108.0, z + 108.0)


func _unit(parent: Node, team: Unit.Team, squad: int, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.team = team
	unit.squad_id = squad
	parent.add_child(unit)
	unit.global_position = at
	return unit


func _check(label: String, got: int, wanted: int) -> void:
	if got == wanted:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])


func _check_f(label: String, got: float, wanted: float) -> void:
	if is_equal_approx(got, wanted):
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])


func _check_v(label: String, got: Vector3, wanted: Vector3) -> void:
	if got.is_equal_approx(wanted):
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
