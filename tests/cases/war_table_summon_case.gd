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
		# Snapped: no towers are held yet, so every drop lands on the home muster.
		var muster: Vector3 = summoner.summon_points(Unit.Team.FRIENDLY)[0]["position"]
		_check("destination snaps to the nearest summon point (home muster)",
				Vector2(at.x, at.z).distance_to(Vector2(muster.x, muster.z)) < 0.01)
		_check("the snap is not the drop point itself (uv %s)" % uv,
				uv.distance_to(Vector2(0.4, 0.7)) > 0.03)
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

	# --- a held tower's point wins when it is nearer
	var towers := get_tree().get_nodes_in_group(&"capture_towers")
	var tower: Node3D = towers[0] if not towers.is_empty() else null
	_check("scene has a capture tower", tower != null)
	if tower != null:
		tower.set("owner_team", Unit.Team.FRIENDLY)
		var home_point: Vector3 = summoner.summon_points(Unit.Team.FRIENDLY)[0]["position"]
		var tower_point: Vector3 = summoner.tower_point(tower, home_point)
		var tower_uv := board.world_to_uv(tower.global_position)
		var at_tower := camera.unproject_position(board.to_global(board.uv_to_local(tower_uv)))
		player.mana = 100.0
		requested.clear()
		_press(player, _tray_screen(ui, board, camera, 1))
		_motion(player, at_tower)
		_check("held copy stands on the snapped point",
				board.to_global(ui._held.position).distance_to(
						board.to_global(board.uv_to_local(board.world_to_uv(tower_point)))) < 0.002)
		_release(player, at_tower)
		_check("drop near the held tower emits one request", requested.size() == 1)
		if requested.size() == 1:
			_check("destination is the held tower's summon point",
					(requested[0][1] as Vector3).distance_to(tower_point) < 0.01)
		_check("squad cap or refusal did not eat it (summon pending)",
				summoner.pending_count(Unit.Team.FRIENDLY) >= 1)

	# --- the squad arrives after the delay and the ghost goes
	var arrived := []
	GameEvents.squad_summoned.connect(func(t: int, _s: int, id: StringName, _u: Array) -> void: arrived.append([t, id]))
	await get_tree().create_timer(3.5).timeout
	_check("squad arrived", not arrived.is_empty() and arrived[0][1] == &"footman")
	_check("ghost gone", ui.ghost_count() == 0)
	_check("two more friendly squads (footman, archer)", summoner.squad_count(Unit.Team.FRIENDLY) == squads_before + 2)

	# --- double-click on the table: home castle and a capture tower
	if tower != null:
		player.teleport_cooldown = 0.0
		player._teleport_cooldown_left = 0.0
		GameEvents.teleport_requested.emit(tower)
		_check("teleported to the held tower", player.current_tower == tower)
		player.set_table_focused(true)
		await get_tree().create_timer(0.6).timeout
		camera = player.camera
		var ward: TowerWard = null
		for node in get_tree().get_nodes_in_group(TowerWard.GROUP):
			if (node as TowerWard).team == Unit.Team.FRIENDLY:
				ward = node
		_check("friendly home ward exists", ward != null)
		if ward != null:
			var up := board.global_transform.basis.y.normalized()
			var foot := board.to_global(board.uv_to_local(board.world_to_uv(ward.global_position)))
			var aim := camera.unproject_position(foot + up * 0.036 * 1.7 * 0.8)
			var flat = board.ray_to_uv(camera.project_ray_origin(aim), camera.project_ray_normal(aim))
			var miss_px: float = ((flat as Vector2) - board.world_to_uv(ward.global_position)).length() \
					* float(player._table_viewport.size.x)
			print("  info press on the castle roof misses its foot by %.0f map px on the base plane" % miss_px)
			_check("the aimed press is outside the old select radius (a real regression)", miss_px > 24.0)
			_check("pick_table_tower finds the castle there",
					player.pick_table_tower(camera.project_ray_origin(aim), camera.project_ray_normal(aim)) != null)
			player._teleport_cooldown_left = 0.0
			_press(player, aim)
			_release(player, aim)
			_check("one click does not teleport", player.current_tower == tower)
			_press(player, aim)
			_release(player, aim)
			_check("double click on the home castle teleports home", player.current_tower == null)

			# Capture tower piece: same gesture, back to it. Teleporting closed the
			# table, so turn to it again from home.
			player.set_table_focused(true)
			await get_tree().create_timer(0.6).timeout
			camera = player.camera
			var t_foot := board.to_global(board.uv_to_local(board.world_to_uv(tower.global_position)))
			var t_aim := camera.unproject_position(t_foot + up * 0.036 * 0.8)
			player._teleport_cooldown_left = 0.0
			_press(player, t_aim)
			_release(player, t_aim)
			_press(player, t_aim)
			_release(player, t_aim)
			_check("double click on a capture tower piece still teleports", player.current_tower == tower)

			# A press on empty board still goes through as before.
			var empty_aim := camera.unproject_position(board.to_global(board.uv_to_local(Vector2(0.5, 0.5))))
			_check("empty board press is not a tower", player.pick_table_tower(
					camera.project_ray_origin(empty_aim), camera.project_ray_normal(empty_aim)) == null
					or board.world_to_uv(tower.global_position).distance_to(Vector2(0.5, 0.5)) < 0.1)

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
