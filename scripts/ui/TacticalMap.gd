class_name TacticalMap
extends Control
## The right-hand map table. A top-down view of the battlefield that turns 2D
## clicks into 3D world coordinates, and 3D unit positions back into 2D blips.
##
## THE COORDINATE CHAIN
##   panel pixels  ->  uv (0..1 across the map)  ->  world XZ  ->  world XYZ
##
## Godot's 3D ground plane is XZ, with Y up. So the map's horizontal axis maps
## to world X and its vertical axis maps to world Z; the height Y is filled in
## afterwards by probing the terrain, which keeps orders correct on a hill.
##
## Keeping the conversion in these two functions (map_to_world / world_to_map)
## and nowhere else is the point of this script. Swap this Control for a real
## 3D table mesh later and only those two functions change: raycast onto the
## table, take the hit's position in the table's local space, and feed that in
## as the uv. Everything else keeps working.

@export_group("World mapping")
## The battlefield footprint on the world XZ plane.
## `position` is the (x, z) corner drawn at the TOP-LEFT of the map,
## `size` is how many metres wide (x) and deep (z) the field is.
@export var world_bounds: Rect2 = Rect2(-100.0, -100.0, 200.0, 200.0)
## Flip the vertical axis, for when the map should read with north at the top
## but your battlefield runs the other way.
@export var flip_north: bool = false
## Y used when no terrain is found beneath a point.
@export var ground_y: float = 0.0
## Probe the terrain so orders follow hills instead of floating at ground_y.
@export var sample_terrain_height: bool = true
## Physics layer the terrain lives on. Layer 1 by default.
@export_flags_3d_physics var terrain_mask: int = 0b1
## How far above and below ground_y the height probe reaches.
@export var terrain_probe_height: float = 500.0

@export_group("Interaction")
## Click radius, in map pixels, for picking a single unit.
@export var select_radius: float = 14.0
## Drag further than this and it becomes a box selection instead of a click.
@export var box_select_threshold: float = 6.0

@export_group("Appearance")
## Aged paper.
@export var background_color: Color = Color(0.80, 0.72, 0.55)
@export var border_color: Color = Color(0.42, 0.30, 0.18)
## Faint surveyor grid ruled in pencil.
@export var grid_color: Color = Color(0.30, 0.22, 0.14, 0.22)
@export var grid_divisions: int = 8
@export var padding: float = 8.0
## Blue and red counters, as drawn on a real campaign map.
@export var friendly_color: Color = Color(0.17, 0.33, 0.60)
@export var enemy_color: Color = Color(0.66, 0.19, 0.15)
## Amber, so a selection reads clearly against both counters and the paper.
@export var selection_color: Color = Color(0.85, 0.55, 0.10)
@export var blip_radius: float = 4.0
## Optional. Assign the tower camera to draw its field of view on the map.
@export var camera: Camera3D
@export var view_cone_color: Color = Color(0.40, 0.30, 0.16, 0.35)
## Map redraws per second. Blips move, but 20 Hz is plenty and cheaper than
## redrawing the whole panel every frame.
@export_range(1.0, 60.0, 1.0) var refresh_hz: float = 20.0

## Units the player currently commands. Read-only from outside.
var selected: Array[Node] = []

var _dragging: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _drag_current: Vector2 = Vector2.ZERO
var _order_marker: Vector2 = Vector2.ZERO
var _order_marker_life: float = 0.0
var _refresh_accumulator: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Keeps blips and the view cone from spilling outside the panel.
	clip_contents = true


func _process(delta: float) -> void:
	if _order_marker_life > 0.0:
		_order_marker_life -= delta

	_refresh_accumulator += delta
	if _refresh_accumulator >= 1.0 / refresh_hz:
		_refresh_accumulator = 0.0
		queue_redraw()


## True while a drag is in progress, so PlayerController keeps focus here even
## if the cursor leaves the panel mid box-select.
func is_capturing() -> bool:
	return _dragging


# -----------------------------------------------------------------------------
# Coordinate conversion. The heart of this script.
# -----------------------------------------------------------------------------

## The rectangle the map is actually drawn in: the panel minus its padding.
func map_area() -> Rect2:
	return Rect2(Vector2.ZERO, size).grow(-padding)


## Panel pixels -> 0..1 across the map, clamped so a click on the border still
## produces a valid order rather than a target off the edge of the battlefield.
func map_to_uv(map_position: Vector2) -> Vector2:
	var area := map_area()
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		return Vector2.ZERO
	var uv := (map_position - area.position) / area.size
	return Vector2(clampf(uv.x, 0.0, 1.0), clampf(uv.y, 0.0, 1.0))


## Panel pixels -> a point in the 3D world, ready to hand to a unit as a
## movement destination.
func map_to_world(map_position: Vector2) -> Vector3:
	var uv := map_to_uv(map_position)
	var v := 1.0 - uv.y if flip_north else uv.y
	var x := world_bounds.position.x + uv.x * world_bounds.size.x
	var z := world_bounds.position.y + v * world_bounds.size.y
	var y := _sample_height(x, z) if sample_terrain_height else ground_y
	return Vector3(x, y, z)


## The inverse: a 3D world position -> panel pixels. Used to place unit blips.
## Not clamped, so callers can draw things that are partly off the map; the
## panel's clip_contents takes care of the overflow.
func world_to_map(world_position: Vector3) -> Vector2:
	var area := map_area()
	if world_bounds.size.x == 0.0 or world_bounds.size.y == 0.0:
		return area.position
	var u := (world_position.x - world_bounds.position.x) / world_bounds.size.x
	var v := (world_position.z - world_bounds.position.y) / world_bounds.size.y
	if flip_north:
		v = 1.0 - v
	return area.position + Vector2(u, v) * area.size


## Drops a ray straight down at (x, z) to find the ground height.
##
## Note: with multi-threaded physics enabled in Project Settings this must move
## into _physics_process. On the default single-threaded setting, querying from
## _gui_input like this is fine.
func _sample_height(x: float, z: float) -> float:
	var world := camera.get_world_3d() if camera != null else get_viewport().world_3d
	if world == null:
		return ground_y
	var query := PhysicsRayQueryParameters3D.create(
			Vector3(x, ground_y + terrain_probe_height, z),
			Vector3(x, ground_y - terrain_probe_height, z),
			terrain_mask)
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return ground_y
	return (hit["position"] as Vector3).y


# -----------------------------------------------------------------------------
# Input: left button selects, right button orders
# -----------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				_dragging = true
				_drag_start = button.position
				_drag_current = button.position
			elif _dragging:
				_dragging = false
				_finish_selection(button.position, button.shift_pressed)
			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			_issue_move_order(button.position)
			accept_event()

	elif event is InputEventMouseMotion and _dragging:
		_drag_current = (event as InputEventMouseMotion).position
		queue_redraw()
		accept_event()


func _finish_selection(at: Vector2, additive: bool) -> void:
	var picked: Array[Node] = []

	if _drag_start.distance_to(at) < box_select_threshold:
		# A click: take the single closest friendly unit within select_radius.
		var closest: Node = null
		var closest_distance := select_radius
		for unit in _friendly_units():
			var distance := world_to_map(unit.global_position).distance_to(at)
			if distance <= closest_distance:
				closest_distance = distance
				closest = unit
		if closest != null:
			picked.append(closest)
	else:
		# A drag: take every friendly unit inside the box.
		var box := Rect2(_drag_start, at - _drag_start).abs()
		for unit in _friendly_units():
			if box.has_point(world_to_map(unit.global_position)):
				picked.append(unit)

	if additive:
		for unit in picked:
			if not selected.has(unit):
				selected.append(unit)
	else:
		selected = picked

	_apply_selection_flags()
	GameEvents.units_selected.emit(selected)
	queue_redraw()


func _issue_move_order(at: Vector2) -> void:
	_prune_selection()
	if selected.is_empty():
		return

	var destination := map_to_world(at)
	for unit in selected:
		if unit.has_method("command_move_to"):
			unit.command_move_to(destination)

	_order_marker = at
	_order_marker_life = 1.0
	GameEvents.move_order_issued.emit(selected, destination)
	queue_redraw()


func select_units(units: Array[Node]) -> void:
	selected = units.duplicate()
	_apply_selection_flags()
	GameEvents.units_selected.emit(selected)
	queue_redraw()


func clear_selection() -> void:
	select_units([] as Array[Node])


## Units can be freed by combat at any time, so drop dead references before use.
func _prune_selection() -> void:
	var alive: Array[Node] = []
	for unit in selected:
		if is_instance_valid(unit):
			alive.append(unit)
	selected = alive


func _apply_selection_flags() -> void:
	_prune_selection()
	for unit in _friendly_units():
		if "selected" in unit:
			unit.selected = selected.has(unit)


func _friendly_units() -> Array[Node]:
	return get_tree().get_nodes_in_group(Unit.GROUP_FRIENDLY)


func _enemy_units() -> Array[Node]:
	return get_tree().get_nodes_in_group(Unit.GROUP_ENEMY)


# -----------------------------------------------------------------------------
# Drawing
# -----------------------------------------------------------------------------

func _draw() -> void:
	var panel := Rect2(Vector2.ZERO, size)
	draw_rect(panel, background_color, true)
	draw_rect(panel, border_color, false, 2.0)

	_draw_grid()
	_draw_view_cone()
	_draw_units()
	_draw_order_marker()
	_draw_selection_box()


func _draw_grid() -> void:
	var area := map_area()
	draw_rect(area, border_color * Color(1, 1, 1, 0.5), false, 1.0)
	if grid_divisions <= 0:
		return
	for i in range(1, grid_divisions):
		var t := float(i) / float(grid_divisions)
		var x := area.position.x + area.size.x * t
		var y := area.position.y + area.size.y * t
		draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), grid_color, 1.0)
		draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), grid_color, 1.0)


func _draw_units() -> void:
	for unit in _enemy_units():
		draw_circle(world_to_map(unit.global_position), blip_radius, enemy_color)

	for unit in _friendly_units():
		var at := world_to_map(unit.global_position)
		draw_circle(at, blip_radius, friendly_color)
		if selected.has(unit):
			draw_arc(at, blip_radius + 4.0, 0.0, TAU, 16, selection_color, 1.5, true)
			# A line to where the unit is headed, so orders stay legible.
			if unit.has_method("get_destination") and unit.has_method("has_destination"):
				if unit.has_destination():
					draw_line(at, world_to_map(unit.get_destination()),
							Color(selection_color, 0.45), 1.0, true)


func _draw_order_marker() -> void:
	if _order_marker_life <= 0.0:
		return
	# Expanding, fading ring: reads as "order received" without any animation code.
	var t := 1.0 - _order_marker_life
	draw_arc(_order_marker, 4.0 + t * 12.0, 0.0, TAU, 20,
			Color(selection_color, _order_marker_life), 2.0, true)


func _draw_selection_box() -> void:
	if not _dragging or _drag_start.distance_to(_drag_current) < box_select_threshold:
		return
	var box := Rect2(_drag_start, _drag_current - _drag_start).abs()
	draw_rect(box, Color(selection_color, 0.12), true)
	draw_rect(box, selection_color, false, 1.0)


## Shows where the tower camera is pointing, so the player can connect what
## they see out of the window with what they see on the table.
##
## Uses the camera's vertical FOV, which is close enough for an indicator; a
## wide window is slightly wider than the wedge drawn here.
func _draw_view_cone() -> void:
	if camera == null:
		return
	var flat_forward := -camera.global_transform.basis.z
	flat_forward.y = 0.0
	if flat_forward.length_squared() < 0.0001:
		return
	flat_forward = flat_forward.normalized()

	var half_fov := deg_to_rad(camera.fov * 0.5)
	var reach := maxf(world_bounds.size.x, world_bounds.size.y) * 0.7
	var origin := camera.global_position
	# Build the wedge in world space and convert, so the flip_north setting and
	# any non-square map are handled by world_to_map rather than duplicated here.
	var left := origin + flat_forward.rotated(Vector3.UP, half_fov) * reach
	var right := origin + flat_forward.rotated(Vector3.UP, -half_fov) * reach

	var eye := world_to_map(origin)
	draw_polyline(PackedVector2Array([world_to_map(left), eye, world_to_map(right)]),
			view_cone_color, 1.5, true)
	draw_circle(eye, 3.0, Color(view_cone_color, 0.9))
