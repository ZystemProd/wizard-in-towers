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
## World position of the summon point the carried figurine is snapped to, and
## whether there is one (no Summoner in the scene: it follows the cursor instead).
var _snap_world: Vector3 = Vector3.ZERO
var _has_snap: bool = false
## Glowing ring on the board at the snap point, and the faint line to the cursor.
var _ring: MeshInstance3D = null
var _line: MeshInstance3D = null
var _line_mesh: ImmediateMesh = null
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
	_has_snap = false
	if _ring != null:
		_ring.visible = false
	if _line != null:
		_line.visible = false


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


## The copy snaps to the nearest of the player's summon points (the home muster
## and a point beside each tower held) and stands there on the relief, with a ring
## under it and a faint line back to the cursor. Off the board it still snaps to
## the nearest point, so the figurine never hangs in the air while dragging out.
func _move_held(screen: Vector2) -> void:
	var uv = _uv_at(screen)
	if uv == null:
		return
	var cursor_uv := uv as Vector2
	var snap = snap_point(cursor_uv)
	var at_uv := cursor_uv
	if snap != null:
		_snap_world = snap as Vector3
		_has_snap = true
		at_uv = _board.world_to_uv(_snap_world)
	else:
		_has_snap = false
	_held.position = _board.uv_to_local(at_uv)
	_show_snap_marker(_board.uv_to_local(cursor_uv), _held.position, _has_snap)


## The player's summon point nearest to a board uv (flat distance on the ground),
## as a world Vector3, or null when there is no Summoner to ask. Public so tests
## and the drop use the same answer.
func snap_point(uv: Vector2) -> Variant:
	var summoner := _summoner()
	if summoner == null:
		return null
	var bounds := _board.world_bounds
	var ground := Vector2(bounds.position.x + uv.x * bounds.size.x,
			bounds.position.y + uv.y * bounds.size.y)
	var best: Variant = null
	var best_distance := INF
	for point in summoner.summon_points(FRIENDLY_TEAM):
		var position: Vector3 = point["position"]
		var distance := Vector2(position.x, position.z).distance_squared_to(ground)
		if distance < best_distance:
			best_distance = distance
			best = position
	return best


## The ring and the line live on the token root so they share the board's space.
func _show_snap_marker(cursor_local: Vector3, snap_local: Vector3, snapped: bool) -> void:
	if _ring == null:
		var torus := TorusMesh.new()
		torus.inner_radius = 0.016
		torus.outer_radius = 0.020
		torus.rings = 24
		torus.ring_segments = 6
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(0.35, 0.65, 1.0)
		material.emission_enabled = true
		material.emission = Color(0.35, 0.65, 1.0)
		material.emission_energy_multiplier = 2.0
		_ring = MeshInstance3D.new()
		_ring.name = "SnapRing"
		_ring.mesh = torus
		_ring.material_override = material
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_board.get_token_root().add_child(_ring)
		_line_mesh = ImmediateMesh.new()
		var line_material := StandardMaterial3D.new()
		line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		line_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		line_material.albedo_color = Color(0.35, 0.65, 1.0, 0.35)
		_line = MeshInstance3D.new()
		_line.name = "SnapLine"
		_line.mesh = _line_mesh
		_line.material_override = line_material
		_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_board.get_token_root().add_child(_line)
	_ring.visible = snapped
	_ring.position = snap_local + Vector3(0.0, 0.002, 0.0)
	_line.visible = snapped
	_line_mesh.clear_surfaces()
	if snapped:
		var lift := Vector3(0.0, 0.003, 0.0)
		_line_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		_line_mesh.surface_add_vertex(cursor_local + lift)
		_line_mesh.surface_add_vertex(snap_local + lift)
		_line_mesh.surface_end()


func _uv_at(screen: Vector2) -> Variant:
	var camera := _camera()
	if camera == null:
		return null
	return _board.ray_to_uv(camera.project_ray_origin(screen), camera.project_ray_normal(screen))


## Releasing anywhere over the board asks for a summon at the snapped point.
## Off the board, or with no point to snap to, it is a cancel.
func _drop(screen: Vector2) -> void:
	var id := _held_id
	var uv = _uv_at(screen)
	cancel_hold()
	if uv == null:
		return
	var at := uv as Vector2
	if at.x < 0.0 or at.x > 1.0 or at.y < 0.0 or at.y > 1.0:
		return
	# Recomputed at the release point, so a drop with no motion before it is right.
	var snap = snap_point(at)
	GameEvents.summon_requested.emit(id, snap if snap != null else uv_to_world(at))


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
