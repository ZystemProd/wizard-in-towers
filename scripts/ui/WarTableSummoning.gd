class_name WarTableSummoning
extends Node
## The summoning half of the war table (Milestone 3): the figurine tray on the
## table's near edge, picking a figurine up and dropping it on the board, and the
## ghost that marks a paid summon until its squad stands on the field.
##
## It calls only the seams: WarBoard (tray slots, ray_to_uv, uv_to_local,
## get_token_root), Figurine (set_*), FigurineLibrary and Summoner (reads only).
## It never touches mana and never spawns anything: a drop emits
## GameEvents.summon_requested and PlayerController answers it. It does not name
## TacticalMap, so the book, the map and the world view stay unaware of it.
##
## Picking up an unavailable figurine is allowed on purpose: the held copy is
## dimmed, and on release PlayerController says why it was refused ("not enough
## mana", "squad cap 5/5", "cooldown 9 s"). That is one gesture for every case
## and needs no separate hover tooltip, which the 3D table cannot show anyway.

## Seconds a ghost outlives its summon's delay before it is dropped as stale
## (a summon whose squad never arrived, e.g. the match ended).
@export var ghost_grace: float = 2.0

## Which side the player is, as a Unit.Team value (kept an int so this script
## does not need Unit to compile).
const FRIENDLY_TEAM: int = 0

var _board: WarBoard
var _player: Node
## Tray figurines by slot index: [{ "id": StringName, "node": Figurine }].
var _tray: Array = []
var _held: Figurine = null
var _held_id: StringName = &""
## Paid summons still on their way: { "id", "node": Figurine, "delay", "age" }.
var _ghosts: Array = []


## `player` is the PlayerController: read for `mana` and `camera` only.
func setup(board: WarBoard, player: Node) -> void:
	_board = board
	_player = player
	var root := _board.get_token_root()
	var figurines := FigurineLibrary.all()
	for i in mini(figurines.size(), _board.tray_slot_count()):
		var data: FigurineData = figurines[i]
		var figure := Figurine.new()
		figure.name = "Tray_%s" % data.id
		root.add_child(figure)
		figure.position = _board.tray_slot_local(i)
		figure.set_figurine(data.id)
		figure.set_team(FRIENDLY_TEAM)
		figure.set_cost(int(data.mana_cost))
		_tray.append({"id": data.id, "node": figure})
	GameEvents.squad_summon_started.connect(_on_summon_started)
	GameEvents.squad_summoned.connect(_on_squad_summoned)


func is_holding() -> bool:
	return _held != null


## The id on the figurine being carried, or &"" when the hand is empty.
func held_id() -> StringName:
	return _held_id


func ghost_count() -> int:
	return _ghosts.size()


func tray_figurine(index: int) -> Figurine:
	return _tray[index]["node"] if index >= 0 and index < _tray.size() else null


func _process(delta: float) -> void:
	if _board == null:
		return
	_refresh_tray()
	_age_ghosts(delta)


## Offers a mouse or key event to the tray. Returns true when it took the event.
## Called by PlayerController only while the table is focused.
func handle_input(event: InputEvent) -> bool:
	if _board == null:
		return false
	var button := event as InputEventMouseButton
	if _held != null:
		if event is InputEventMouseMotion:
			_move_held((event as InputEventMouseMotion).position)
			return true
		if button != null:
			if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
				cancel_hold()
				return true
			if button.button_index == MOUSE_BUTTON_LEFT and not button.pressed:
				_drop(button.position)
				return true
			return true
		return false
	if button != null and button.button_index == MOUSE_BUTTON_LEFT and button.pressed:
		var slot := _slot_under(button.position)
		if slot >= 0:
			_pick_up(slot, button.position)
			return true
	return false


## Puts the held figurine back (Escape, right click, or a drop off the board).
func cancel_hold() -> void:
	if _held == null:
		return
	_held.queue_free()
	_held = null
	_held_id = &""


# -----------------------------------------------------------------------------
# Tray
# -----------------------------------------------------------------------------

## The tray figurines are the player's gauges: affordable and ready, or dimmed
## with the cooldown sweep. Mana is read from the player, the rest from Summoner.
func _refresh_tray() -> void:
	var summoner := _summoner()
	var mana: float = float(_player.get("mana")) if _player != null else 0.0
	for entry in _tray:
		var id: StringName = entry["id"]
		var figure: Figurine = entry["node"]
		var data := FigurineLibrary.get_figurine(id)
		var ready := data != null and mana >= data.mana_cost
		var cooldown := 0.0
		if summoner != null:
			ready = ready and summoner.refusal(FRIENDLY_TEAM, id) == ""
			cooldown = summoner.cooldown_fraction(FRIENDLY_TEAM, id)
		figure.set_available(ready)
		figure.set_cooldown(cooldown)
		# The carried copy is dimmed by the same rule, so a doomed drop reads as one.
		if _held != null and id == _held_id:
			_held.set_available(ready)


func _summoner() -> Summoner:
	if _board == null or not _board.is_inside_tree():
		return null
	return _board.get_tree().get_first_node_in_group(Summoner.GROUP) as Summoner


## Index of the tray slot whose figurine the ray passes closest to, within the
## figurine's pick radius, or -1. The tray sits outside the board's collider, so
## this is plain geometry: distance from the slot's centre to the mouse ray.
func _slot_under(screen: Vector2) -> int:
	var camera := _camera()
	if camera == null:
		return -1
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var best := -1
	var best_distance := INF
	for i in _tray.size():
		var figure: Figurine = _tray[i]["node"]
		# Aim at the middle of the figure, not its foot: from the table view the
		# body, not the base, is what the cursor is on.
		var centre := figure.global_position + _board.global_transform.basis.y.normalized() * 0.03
		var reach := figure.pick_radius() * figure.global_transform.basis.get_scale().x
		var along := (centre - origin).dot(direction)
		if along <= 0.0:
			continue
		var distance := (centre - (origin + direction * along)).length()
		if distance <= reach and distance < best_distance:
			best_distance = distance
			best = i
	return best


func _camera() -> Camera3D:
	if _player == null:
		return null
	return _player.get("camera") as Camera3D


# -----------------------------------------------------------------------------
# Carrying
# -----------------------------------------------------------------------------

func _pick_up(slot: int, screen: Vector2) -> void:
	_held_id = _tray[slot]["id"]
	_held = Figurine.new()
	_held.name = "Held_%s" % _held_id
	_board.get_token_root().add_child(_held)
	_held.set_figurine(_held_id)
	_held.set_team(FRIENDLY_TEAM)
	_held.set_cost(0)
	_held.set_held(true)
	_move_held(screen)


## The copy follows the cursor on the board's flat base plane. Over the board it
## stands on the relief; off it, on the plane, so it never jumps while dragging
## out to the tray.
func _move_held(screen: Vector2) -> void:
	var uv = _uv_at(screen)
	if uv == null:
		return
	_held.position = _board.uv_to_local(uv as Vector2)


func _uv_at(screen: Vector2) -> Variant:
	var camera := _camera()
	if camera == null:
		return null
	return _board.ray_to_uv(camera.project_ray_origin(screen), camera.project_ray_normal(screen))


func _drop(screen: Vector2) -> void:
	var id := _held_id
	var uv = _uv_at(screen)
	cancel_hold()
	if uv == null:
		return
	var at := uv as Vector2
	if at.x < 0.0 or at.x > 1.0 or at.y < 0.0 or at.y > 1.0:
		return
	GameEvents.summon_requested.emit(id, uv_to_world(at))


## Board uv -> a world point on the ground. The same linear mapping as
## WarBoard.world_to_uv (no flip), with the height taken from the terrain
## collider the way TacticalMap.map_to_world does for map orders.
func uv_to_world(uv: Vector2) -> Vector3:
	var bounds := _board.world_bounds
	var x := bounds.position.x + uv.x * bounds.size.x
	var z := bounds.position.y + uv.y * bounds.size.y
	var y := 0.0
	var world := _board.get_world_3d()
	if world != null:
		var query := PhysicsRayQueryParameters3D.create(
				Vector3(x, 400.0, z), Vector3(x, -100.0, z), 0b1)
		var hit := world.direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			y = (hit["position"] as Vector3).y
	return Vector3(x, y, z)


# -----------------------------------------------------------------------------
# Ghosts
# -----------------------------------------------------------------------------

func _on_summon_started(team: int, id: StringName, _origin: Vector3,
		destination: Vector3, delay: float) -> void:
	if team != FRIENDLY_TEAM or _board == null:
		return
	var ghost := Figurine.new()
	ghost.name = "Ghost_%s" % id
	_board.get_token_root().add_child(ghost)
	ghost.set_figurine(id)
	ghost.set_team(FRIENDLY_TEAM)
	ghost.set_cost(0)
	ghost.set_available(false)
	ghost.position = _board.uv_to_local(_board.world_to_uv(destination))
	_ghosts.append({"id": id, "node": ghost, "delay": maxf(delay, 0.01), "age": 0.0})


func _on_squad_summoned(team: int, _squad_id: int, id: StringName, _units: Array) -> void:
	if team != FRIENDLY_TEAM:
		return
	for i in _ghosts.size():
		if _ghosts[i]["id"] == id:
			_free_ghost(i)
			return


func _age_ghosts(delta: float) -> void:
	for i in range(_ghosts.size() - 1, -1, -1):
		var ghost: Dictionary = _ghosts[i]
		ghost["age"] += delta
		var left: float = ghost["delay"] - ghost["age"]
		(ghost["node"] as Figurine).set_cooldown(clampf(left / ghost["delay"], 0.0, 1.0))
		if left < -ghost_grace:
			_free_ghost(i)


func _free_ghost(index: int) -> void:
	var node: Node = _ghosts[index]["node"]
	if is_instance_valid(node):
		node.queue_free()
	_ghosts.remove_at(index)
