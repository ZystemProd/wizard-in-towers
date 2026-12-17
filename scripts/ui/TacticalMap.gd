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
##
## THE MAP READS IN SQUADS
##   The player commands squads, not soldiers (DESIGN.md, pillar 2). A click on
##   any soldier selects his whole squad, a box selects every squad it touches,
##   and orders are DRAWN: press on a squad, drag an ink arrow to where it should
##   go, release. Same verb as casting a rune. Pressing on empty paper is a box
##   select instead, so the two never collide. Right-click still orders the
##   selection, as a fallback while the drawn order is being playtested.
##   The squad arithmetic lives in SquadOrders so it can be tested headless.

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
## Grab radius, in map pixels, around a soldier blip. Pressing within it picks
## up that soldier's whole squad. Generous on purpose: the map is small on
## screen and a drawn order that starts as a box-select is a frustrating miss.
@export var select_radius: float = 14.0
## Drag further than this and a press becomes a box or an order, not a click.
@export var box_select_threshold: float = 6.0
## Ink points closer together than this are dropped, so a slow drag does not
## pile up thousands of points in the arrow.
@export var ink_point_spacing: float = 3.0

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
## Iron-gall ink for drawn orders: near black with a little violet, so it reads
## as handwriting rather than as one of the team colours.
@export var ink_color: Color = Color(0.12, 0.09, 0.16)
@export var ink_width: float = 2.5
## Optional. Assign the tower camera to draw its field of view on the map.
@export var camera: Camera3D
@export var view_cone_color: Color = Color(0.40, 0.30, 0.16, 0.35)
## Map redraws per second. Blips move, but 20 Hz is plenty and cheaper than
## redrawing the whole panel every frame. Drawing and telegraph countdowns
## redraw every frame regardless, since they must feel immediate.
@export_range(1.0, 60.0, 1.0) var refresh_hz: float = 20.0

@export_group("Squad markers")
## Each squad is drawn as a little banner planted at its centre: a pole and a
## numbered flag above the soldiers, so it never hides the blips themselves.
@export var marker_pole_height: float = 14.0
@export var marker_flag_size: Vector2 = Vector2(16.0, 11.0)
@export var marker_font_size: int = 9

@export_group("Enemy telegraph")
## Danger red, brighter than enemy_color so a warning is never mistaken for
## an enemy counter.
@export var telegraph_color: Color = Color(0.92, 0.08, 0.05)
## Smallest warning ring in map pixels, so a small blast radius on a big map
## is still impossible to miss.
@export var telegraph_min_radius: float = 12.0
## Seconds the ring flashes after the timer runs out or the spell lands.
@export var telegraph_impact_time: float = 0.4

## Units the player currently commands. Read-only from outside.
var selected: Array[Node] = []

enum PressMode { NONE, BOX, SQUAD }

var _press_mode: PressMode = PressMode.NONE
var _drag_start: Vector2 = Vector2.ZERO
var _drag_current: Vector2 = Vector2.ZERO
## The squad picked up by the current press, when it started on one.
var _grabbed_squad: Array[Node] = []
## The arrow being drawn, in map pixels.
var _ink: PackedVector2Array = PackedVector2Array()
## The last arrow, left on the paper to fade after the order is given.
var _fading_ink: PackedVector2Array = PackedVector2Array()
var _fading_ink_life: float = 0.0
var _order_marker: Vector2 = Vector2.ZERO
var _order_marker_life: float = 0.0
var _refresh_accumulator: float = 0.0
## Enemy spells being charged: { position: Vector3, delay, remaining, radius }.
var _telegraphs: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Keeps blips and the view cone from spilling outside the panel.
	clip_contents = true
	GameEvents.enemy_spell_telegraphed.connect(_on_enemy_spell_telegraphed)
	GameEvents.enemy_spell_cast.connect(_on_enemy_spell_cast)


func _process(delta: float) -> void:
	if _order_marker_life > 0.0:
		_order_marker_life -= delta
	if _fading_ink_life > 0.0:
		_fading_ink_life -= delta
	_tick_telegraphs(delta)

	var animating := not _telegraphs.is_empty() or _press_mode != PressMode.NONE \
			or _fading_ink_life > 0.0
	_refresh_accumulator += delta
	if animating or _refresh_accumulator >= 1.0 / refresh_hz:
		_refresh_accumulator = 0.0
		queue_redraw()


## True while a press is held, so PlayerController keeps focus here even if
## the cursor leaves the panel mid-drag.
func is_capturing() -> bool:
	return _press_mode != PressMode.NONE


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


## Map pixels per world metre, for sizing rings drawn around world radii.
func pixels_per_metre() -> float:
	if world_bounds.size.x == 0.0:
		return 1.0
	return map_area().size.x / world_bounds.size.x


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
# Input. Left press on a squad: click selects it, drag draws an order.
# Left press on paper: click clears, drag box-selects. Right click: fallback
# order for the current selection.
# -----------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				press_at(button.position)
			elif _press_mode != PressMode.NONE:
				release_at(button.position, button.shift_pressed)
			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			_issue_move_order(button.position)
			accept_event()

	elif event is InputEventMouseMotion and _press_mode != PressMode.NONE:
		drag_to((event as InputEventMouseMotion).position)
		accept_event()


## Left button went down. Split out of _gui_input so tests can drive it.
func press_at(at: Vector2) -> void:
	_drag_start = at
	_drag_current = at
	_grabbed_squad = squad_at(at)
	_press_mode = PressMode.SQUAD if not _grabbed_squad.is_empty() else PressMode.BOX
	_ink = PackedVector2Array([at])
	queue_redraw()


func drag_to(at: Vector2) -> void:
	_drag_current = at
	if _press_mode == PressMode.SQUAD and (_ink.is_empty()
			or _ink[_ink.size() - 1].distance_to(at) >= ink_point_spacing):
		_ink.append(at)
	queue_redraw()


func release_at(at: Vector2, additive: bool) -> void:
	var mode := _press_mode
	_press_mode = PressMode.NONE
	var was_click := _drag_start.distance_to(at) < box_select_threshold

	if mode == PressMode.SQUAD and not was_click:
		_ink.append(at)
		_order_drawn(_grabbed_squad, at, additive)
	elif mode == PressMode.SQUAD:
		_finish_selection(_grabbed_squad, additive)
	elif not was_click:
		var box := Rect2(_drag_start, at - _drag_start).abs()
		var touched: Array[Node] = []
		for unit in _friendly_units():
			if box.has_point(world_to_map(unit.global_position)):
				touched.append(unit)
		_finish_selection(SquadOrders.expand_to_squads(touched, _friendly_units()), additive)
	else:
		# A click on bare paper: deselect, unless adding.
		_finish_selection([] as Array[Node], additive)

	_grabbed_squad = []
	_ink = PackedVector2Array()
	queue_redraw()


## The friendly squad under a map point: the one owning the nearest blip within
## select_radius, or whose banner the point is on. Empty if none.
func squad_at(at: Vector2) -> Array[Node]:
	var friendly := _friendly_units()
	var closest: Node = null
	var closest_distance := select_radius
	for unit in friendly:
		var distance := world_to_map(unit.global_position).distance_to(at)
		if distance <= closest_distance:
			closest_distance = distance
			closest = unit
	if closest == null:
		var squads := SquadOrders.group_by_squad(friendly)
		for key in squads:
			var members: Array[Node] = squads[key]
			if SquadOrders.has_squad(members[0]) \
					and _banner_rect(world_to_map(SquadOrders.centroid(members))).has_point(at):
				closest = members[0]
				break
	if closest == null:
		return [] as Array[Node]
	return SquadOrders.expand_to_squads([closest], friendly)


func _finish_selection(picked: Array[Node], additive: bool) -> void:
	if additive:
		for unit in picked:
			if not selected.has(unit):
				selected.append(unit)
	else:
		selected = picked.duplicate()

	_apply_selection_flags()
	GameEvents.units_selected.emit(selected)
	queue_redraw()


## A drawn arrow was released. The squad it started on goes to the arrow's end;
## if that squad was already selected, the rest of the selection goes too, in
## formation around it. An unselected squad becomes the selection, so its
## orders stay legible on the map.
func _order_drawn(squad: Array[Node], at: Vector2, additive: bool) -> void:
	_prune_selection()
	var squad_is_selected := false
	for unit in squad:
		if selected.has(unit):
			squad_is_selected = true
			break

	var ordered: Array[Node] = squad.duplicate()
	if squad_is_selected:
		for unit in selected:
			if not ordered.has(unit):
				ordered.append(unit)
	else:
		_finish_selection(squad, additive)

	_fading_ink = _ink
	_fading_ink_life = 1.2
	order_units(ordered, SquadOrders.centroid(squad), at)


## Right-click fallback: the selection's centre goes to the clicked point.
func _issue_move_order(at: Vector2) -> void:
	_prune_selection()
	if selected.is_empty():
		return
	order_units(selected, SquadOrders.centroid(selected), at)


## Moves `units` so that `anchor` (a world point, usually a squad's centre)
## lands on the map point `at`, each soldier keeping his offset from it.
func order_units(units: Array[Node], anchor: Vector3, at: Vector2) -> void:
	if units.is_empty():
		return
	var destination := map_to_world(at)
	var targets := SquadOrders.formation_targets(units, anchor, destination)
	for unit in targets:
		var target: Vector3 = targets[unit]
		# A squad ordered to the edge would push its outer ranks off the map.
		target.x = clampf(target.x, world_bounds.position.x, world_bounds.end.x)
		target.z = clampf(target.z, world_bounds.position.y, world_bounds.end.y)
		if sample_terrain_height:
			target.y = _sample_height(target.x, target.z)
		if unit.has_method("command_move_to"):
			unit.command_move_to(target)

	_order_marker = at
	_order_marker_life = 1.0
	GameEvents.move_order_issued.emit(units, destination)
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
# Enemy telegraphs
# -----------------------------------------------------------------------------

func _on_enemy_spell_telegraphed(spell: SpellData, target_position: Vector3, delay: float) -> void:
	var radius := spell.effect_radius if spell != null else 4.0
	_telegraphs.append({
		"position": target_position,
		"delay": maxf(delay, 0.01),
		"remaining": delay,
		"radius": radius,
	})
	queue_redraw()


## The spell landed: skip straight to the impact flash for its warning, in case
## it arrived a little before the telegraphed delay ran out.
func _on_enemy_spell_cast(_spell: SpellData, target_position: Vector3) -> void:
	for telegraph in _telegraphs:
		var at: Vector3 = telegraph["position"]
		if at.distance_to(target_position) < 1.0 and telegraph["remaining"] > 0.0:
			telegraph["remaining"] = 0.0


func _tick_telegraphs(delta: float) -> void:
	if _telegraphs.is_empty():
		return
	var live: Array[Dictionary] = []
	for telegraph in _telegraphs:
		telegraph["remaining"] -= delta
		if telegraph["remaining"] > -telegraph_impact_time:
			live.append(telegraph)
	_telegraphs = live


## Number of warnings on the map right now. For tests and debugging.
func telegraph_count() -> int:
	return _telegraphs.size()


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
	_draw_squad_markers()
	_draw_telegraphs()
	_draw_order_marker()
	_draw_ink(_fading_ink, clampf(_fading_ink_life, 0.0, 1.0) * 0.6)
	if _press_mode == PressMode.SQUAD and _drag_start.distance_to(_drag_current) >= box_select_threshold:
		_draw_ink(_ink + PackedVector2Array([_drag_current]), 1.0)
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


## Where a squad's flag is drawn, given its centre on the map. Shared by the
## drawing and the hit test so the two cannot drift apart.
func _banner_rect(centre: Vector2) -> Rect2:
	var top_left := centre + Vector2(0.0, -marker_pole_height - marker_flag_size.y)
	return Rect2(top_left, marker_flag_size)


## One banner per squad, both teams: a pole planted at the squad's centre and a
## flag numbered with its squad_id + 1. Squadless soldiers get no banner; their
## blip is the whole story.
func _draw_squad_markers() -> void:
	var font := get_theme_default_font()
	for team_units in [_enemy_units(), _friendly_units()]:
		var squads := SquadOrders.group_by_squad(team_units)
		for key in squads:
			var members: Array[Node] = squads[key]
			if not SquadOrders.has_squad(members[0]):
				continue
			var is_friendly: bool = int(members[0].get("team")) == Unit.Team.FRIENDLY
			var colour := friendly_color if is_friendly else enemy_color
			var centre := world_to_map(SquadOrders.centroid(members))
			var flag := _banner_rect(centre)
			var squad_selected := is_friendly and selected.has(members[0])

			draw_line(centre, Vector2(centre.x, flag.end.y), ink_color, 1.5, true)
			draw_circle(centre, 1.8, ink_color)
			draw_rect(flag, colour.darkened(0.15), true)
			draw_rect(flag, selection_color if squad_selected else ink_color, false,
					2.0 if squad_selected else 1.0)
			if font != null:
				var label := str(int(members[0].get("squad_id")) + 1)
				var baseline := flag.position.y + flag.size.y * 0.5 + marker_font_size * 0.35
				draw_string(font, Vector2(flag.position.x, baseline), label,
						HORIZONTAL_ALIGNMENT_CENTER, flag.size.x, marker_font_size,
						background_color.lightened(0.3))


## A pen stroke with an arrowhead at its end.
func _draw_ink(points: PackedVector2Array, alpha: float) -> void:
	if points.size() < 2 or alpha <= 0.0:
		return
	var colour := Color(ink_color, alpha)
	draw_polyline(points, colour, ink_width, true)

	# Aim the head along the last few pixels of the stroke, not just the final
	# segment, which is often a jittery one-pixel twitch.
	var tip := points[points.size() - 1]
	var back := tip
	for i in range(points.size() - 2, -1, -1):
		back = points[i]
		if back.distance_to(tip) >= 10.0:
			break
	if back.distance_to(tip) < 0.5:
		return
	var direction := (tip - back).normalized()
	var head := 9.0
	var left := tip - direction.rotated(0.45) * head
	var right := tip - direction.rotated(-0.45) * head
	draw_colored_polygon(PackedVector2Array([tip, left, right]), colour)


## Enemy spells being charged. Built to be unmissable: a pulsing filled disc
## the size of the blast, a thick ring, a countdown arc that empties as the
## spell charges, and the seconds left written beside it. The pulse quickens as
## time runs out. After the timer ends the ring flashes white-hot briefly.
func _draw_telegraphs() -> void:
	var font := get_theme_default_font()
	var now := Time.get_ticks_msec() / 1000.0
	for telegraph in _telegraphs:
		var centre := world_to_map(telegraph["position"])
		var radius := maxf(float(telegraph["radius"]) * pixels_per_metre(), telegraph_min_radius)
		var remaining: float = telegraph["remaining"]

		if remaining <= 0.0:
			var t := clampf(-remaining / telegraph_impact_time, 0.0, 1.0)
			draw_circle(centre, radius * (1.0 + t * 0.6), Color(1.0, 0.85, 0.4, 0.7 * (1.0 - t)))
			continue

		var fraction := clampf(remaining / float(telegraph["delay"]), 0.0, 1.0)
		var pulse_hz := lerpf(5.0, 1.5, fraction)
		var pulse := 0.5 + 0.5 * sin(now * TAU * pulse_hz)

		draw_circle(centre, radius, Color(telegraph_color, 0.18 + 0.22 * pulse))
		draw_arc(centre, radius, 0.0, TAU, 32, telegraph_color, 2.5, true)
		# Countdown: a full ring at the start that drains clockwise to nothing.
		draw_arc(centre, radius + 5.0, -PI * 0.5, -PI * 0.5 + TAU * fraction, 32,
				telegraph_color, 4.0, true)
		# Crosshair, so the exact aim point reads even under blips.
		draw_line(centre + Vector2(-radius * 0.5, 0), centre + Vector2(radius * 0.5, 0),
				telegraph_color, 1.5, true)
		draw_line(centre + Vector2(0, -radius * 0.5), centre + Vector2(0, radius * 0.5),
				telegraph_color, 1.5, true)
		if font != null:
			draw_string_outline(font, centre + Vector2(radius + 8.0, 4.0), "%.1f" % remaining,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, background_color)
			draw_string(font, centre + Vector2(radius + 8.0, 4.0), "%.1f" % remaining,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12, telegraph_color)


func _draw_order_marker() -> void:
	if _order_marker_life <= 0.0:
		return
	# Expanding, fading ring: reads as "order received" without any animation code.
	var t := 1.0 - _order_marker_life
	draw_arc(_order_marker, 4.0 + t * 12.0, 0.0, TAU, 20,
			Color(selection_color, _order_marker_life), 2.0, true)


func _draw_selection_box() -> void:
	if _press_mode != PressMode.BOX or _drag_start.distance_to(_drag_current) < box_select_threshold:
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
