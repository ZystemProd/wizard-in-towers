extends Node
# The player-facing summoning flow in the real Main.tscn: the tray, picking a
# figurine up and dropping it on the board (driven through the controller's own
# input path with synthetic mouse events), payment, refusals, the ghost, and the
# squad arriving after the delay. Run through tests/war_table_summon_test.gd.
# Real mouse feel and the look of the tray need a human.

var _failures := 0
var _notices: Array[String] = []


func run() -> void:
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	get_tree().root.add_child(main)
	GameEvents.cast_failed.connect(func(_s, reason: String) -> void: _notices.append(reason))
	await get_tree().physics_frame
	await get_tree().physics_frame

	var player: PlayerController = main.find_children("*", "PlayerController", true, false)[0]
	var board: WarBoard = player.war_board
	var summoner: Summoner = get_tree().get_first_node_in_group(Summoner.GROUP)
	var ui: WarTableSummoning = player._summoning
	_check("summoner is in the scene", summoner != null)
	_check("tray has a figurine per library entry",
			ui != null and ui.tray_figurine(FigurineLibrary.all().size() - 1) != null)

	# Tray availability follows mana, then the Summoner.
	player.mana = 10.0
	await get_tree().process_frame
	await get_tree().process_frame
	_check("figurines unavailable at 10 mana",
			not ui.tray_figurine(0).get("_available") and not ui.tray_figurine(1).get("_available"))
	player.mana = 100.0
	await get_tree().process_frame
	await get_tree().process_frame
	_check("figurines available at 100 mana",
			ui.tray_figurine(0).get("_available") and ui.tray_figurine(1).get("_available"))

	player.set_table_focused(true)
	await get_tree().create_timer(0.6).timeout
	var camera := player.camera

	# --- drop a footman on the board centre
	var squads_before := summoner.squad_count(Unit.Team.FRIENDLY)
	_press(player, _tray_screen(ui, board, camera, 0))
	_check("press on the tray picks up a figurine", ui.is_holding() and ui.held_id() == &"footman")
	var centre := camera.unproject_position(board.to_global(board.uv_to_local(Vector2(0.4, 0.7))))
	_motion(player, centre)
	var requested: Array = []
	GameEvents.summon_requested.connect(func(id: StringName, at: Vector3) -> void: requested.append([id, at]))
	_release(player, centre)
	_check("drop on the board emits summon_requested", requested.size() == 1)
	if requested.size() == 1:
		var at: Vector3 = requested[0][1]
		var uv := board.world_to_uv(at)
		_check("destination matches the drop point (uv %s)" % uv,
				uv.distance_to(Vector2(0.4, 0.7)) < 0.03)
	_check("not holding after the drop", not ui.is_holding())
	_check("50 mana spent", absf(player.mana - 50.0) < 1.0)
	_check("summon is pending", summoner.pending_count(Unit.Team.FRIENDLY) == 1)
	_check("ghost stands on the board", ui.ghost_count() == 1)

	# --- refusals
	_notices.clear()
	_press(player, _tray_screen(ui, board, camera, 0))
	_release(player, centre)
	_check("cooldown refusal reported (%s)" % [_notices], _notices.size() == 1 and _notices[0].begins_with("cooldown"))
	_check("refusal costs nothing", absf(player.mana - 50.0) < 1.0)

	_notices.clear()
	player.mana = 10.0
	_press(player, _tray_screen(ui, board, camera, 1))
	_release(player, centre)
	_check("low mana refusal reported (%s)" % [_notices], _notices == ["not enough mana"])
	_check("low mana refusal costs nothing", absf(player.mana - 10.0) < 1.0)

	# --- cancelling
	player.mana = 100.0
	requested.clear()
	_press(player, _tray_screen(ui, board, camera, 1))
	_key(player, KEY_ESCAPE)
	_check("Escape puts the figurine down", not ui.is_holding())
	_release(player, centre)
	_press(player, _tray_screen(ui, board, camera, 1))
	_release(player, Vector2(2.0, 2.0))
	_check("release off the board cancels", requested.is_empty() and not ui.is_holding())
	_press(player, _tray_screen(ui, board, camera, 1))
	_right_click(player, centre)
	_check("right click cancels", requested.is_empty() and not ui.is_holding())

	# --- the squad arrives after the delay and the ghost goes
	var arrived := []
	GameEvents.squad_summoned.connect(func(t: int, _s: int, id: StringName, _u: Array) -> void: arrived.append([t, id]))
	await get_tree().create_timer(3.5).timeout
	_check("squad arrived", not arrived.is_empty() and arrived[0][1] == &"footman")
	_check("ghost gone", ui.ghost_count() == 0)
	_check("one more friendly squad", summoner.squad_count(Unit.Team.FRIENDLY) == squads_before + 1)

	main.queue_free()
	print("war_table_summon_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _tray_screen(ui: WarTableSummoning, board: WarBoard, camera: Camera3D, slot: int) -> Vector2:
	return camera.unproject_position(ui.tray_figurine(slot).global_position + board.global_transform.basis.y * 0.03)


func _send(player: PlayerController, event: InputEvent) -> void:
	player._unhandled_input(event)


func _press(player: PlayerController, at: Vector2) -> void:
	_button(player, at, MOUSE_BUTTON_LEFT, true)


func _release(player: PlayerController, at: Vector2) -> void:
	_button(player, at, MOUSE_BUTTON_LEFT, false)


func _right_click(player: PlayerController, at: Vector2) -> void:
	_button(player, at, MOUSE_BUTTON_RIGHT, true)


func _button(player: PlayerController, at: Vector2, index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.position = at
	event.global_position = at
	_send(player, event)


func _motion(player: PlayerController, at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	_send(player, event)


func _key(player: PlayerController, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	_send(player, event)


func _check(label: String, ok: bool) -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s" % label)
