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
##   The player commands squads, not soldiers (DESIGN.md, pillar 2). The left
##   button only selects: a click on any soldier or flag takes his whole squad, a
##   drag is always a box select (shift adds). The right button orders: a click
##   sends the selection straight to a point, formation kept; hold and drag draws
##   an ink path and the selected squads walk ALONG it, formation sliding down
##   the line. With nothing selected, a right-drag that starts on a friendly squad
##   orders (and selects) that squad.
##   The squad arithmetic lives in SquadOrders so it can be tested headless.

@export_group("World mapping")
## The battlefield footprint on the world XZ plane.
## `position` is the (x, z) corner drawn at the TOP-LEFT of the map,
## `size` is how many metres wide (x) and deep (z) the field is.
@export var world_bounds: Rect2 = Rect2(-100.0, -100.0, 200.0, 200.0)
## Ink for the river, and for the bridges drawn across it.
@export var water_ink_color: Color = Color(0.25, 0.45, 0.62, 0.55)
@export var bridge_ink_color: Color = Color(0.40, 0.28, 0.16, 0.95)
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
## screen and a missed click is frustrating.
@export var select_radius: float = 14.0
## Drag further than this and a press becomes a box or a path, not a click.
@export var box_select_threshold: float = 6.0
## Ink points closer together than this are dropped, so a slow drag does not
## pile up thousands of points in the path.
@export var ink_point_spacing: float = 3.0
## A drawn path is resampled to about one waypoint per this many world metres.
@export var path_waypoint_spacing: float = 4.0

@export_group("War table overlay")
## Draw only the ink layer, on a transparent background, to be laid over the 3D
## war table: no paper, grid, river or soldier blips (the relief and the squad
## tokens show those). The coordinate chain drops its padding, so one pixel of
## this Control is exactly one pixel of the board's uv. PlayerController turns
## this on; it is off by default so the paper map and its tests are unchanged.
@export var overlay_mode: bool = false
## Line widths, grab radii, drag thresholds and banner sizes are multiplied by
## this in overlay mode. The 1024 px viewport is stretched over a board that is
## about half that many screen pixels, so the paper map's sizes read too thin.
@export var overlay_scale: float = 2.0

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
## Squad health bar above each flag: the living soldiers' health as a share of
## the squad's full strength. Replaces the per-soldier bars over their heads.
@export var marker_bar_height: float = 3.0
@export var health_good_color: Color = Color(0.35, 0.75, 0.30)
@export var health_low_color: Color = Color(0.85, 0.22, 0.15)

@export_group("Forests")
## Forest patch fill on the paper map. Ignored in overlay mode: the war table
## relief draws forests itself.
@export var forest_color: Color = Color(0.13, 0.33, 0.15, 0.55)
## What a burned patch turns into.
@export var forest_burned_color: Color = Color(0.10, 0.09, 0.09, 0.70)
## Dashed ring round the player's own squads while they hide in a forest.
@export var hidden_ring_color: Color = Color(0.55, 0.85, 0.60, 0.95)

@export_group("Towers")
## Colour of a tower nobody holds.
@export var neutral_color: Color = Color(0.50, 0.48, 0.45)
## Half-size of a tower icon in map pixels; the home towers draw 30% larger.
@export var tower_icon_size: float = 6.0
## Grab radius around a tower icon for the teleport double-click, in map pixels.
@export var tower_select_radius: float = 12.0
## Two clicks on the same tower within this many milliseconds ask to teleport.
@export var double_click_msec: int = 400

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

enum PressMode { NONE, BOX, PATH }

var _press_mode: PressMode = PressMode.NONE
var _drag_start: Vector2 = Vector2.ZERO
var _drag_current: Vector2 = Vector2.ZERO
## The squad under the press point, when it started on one.
var _grabbed_squad: Array[Node] = []
## The path being drawn, in map pixels.
var _ink: PackedVector2Array = PackedVector2Array()
## The last path, left on the paper to fade after the order is given.
var _fading_ink: PackedVector2Array = PackedVector2Array()
var _fading_ink_life: float = 0.0
var _order_marker: Vector2 = Vector2.ZERO
var _order_marker_life: float = 0.0
var _refresh_accumulator: float = 0.0
## Enemy spells being charged: { position: Vector3, delay, remaining, radius }.
var _telegraphs: Array[Dictionary] = []
## The tower the player stands on (null = home), from player_teleported.
var _standing_on: Node3D = null
var _last_tower_click_msec: int = 0
var _last_tower_clicked: Node3D = null
## Needed because a null tower is the home tower, so null cannot mean "none".
var _tower_click_pending: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Keeps blips and the view cone from spilling outside the panel.
	clip_contents = true
	GameEvents.enemy_spell_telegraphed.connect(_on_enemy_spell_telegraphed)
	GameEvents.enemy_spell_cast.connect(_on_enemy_spell_cast)
	# By name, and guarded: the forest signals belong to GameEvents, which this
	# script must still run without.
	for signal_name in ["unit_concealment_changed", "forest_burned"]:
		if GameEvents.has_signal(signal_name):
			GameEvents.connect(signal_name, _on_forest_signal)
	GameEvents.player_teleported.connect(func(tower: Node3D) -> void:
		_standing_on = tower
		queue_redraw())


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
	if overlay_mode:
		return Rect2(Vector2.ZERO, size)
	return Rect2(Vector2.ZERO, size).grow(-padding)


## Size multiplier for ink, grab radii and thresholds: 1 on the paper map.
func _k() -> float:
	return overlay_scale if overlay_mode else 1.0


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
# Input. Left: click selects a squad, drag box-selects, always. Right: click
# orders a straight move, drag draws a path to walk.
# -----------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				if _press_mode == PressMode.NONE \
						and not try_tower_double_click(button.position, Time.get_ticks_msec()):
					press_at(button.position)
			elif _press_mode == PressMode.BOX:
				release_at(button.position, button.shift_pressed)
			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT:
			if button.pressed:
				if _press_mode == PressMode.NONE:
					press_path_at(button.position)
			elif _press_mode == PressMode.PATH:
				release_path_at(button.position)
			accept_event()

	elif event is InputEventMouseMotion and _press_mode != PressMode.NONE:
		drag_to((event as InputEventMouseMotion).position)
		accept_event()


func _begin_press(at: Vector2, mode: PressMode) -> void:
	_drag_start = at
	_drag_current = at
	_grabbed_squad = squad_at(at)
	_press_mode = mode
	_ink = PackedVector2Array([at])
	queue_redraw()


## Left button went down. Split out of _gui_input so tests can drive it.
func press_at(at: Vector2) -> void:
	_begin_press(at, PressMode.BOX)


## Right button went down.
func press_path_at(at: Vector2) -> void:
	_begin_press(at, PressMode.PATH)


func drag_to(at: Vector2) -> void:
	_drag_current = at
	if _press_mode == PressMode.PATH and (_ink.is_empty()
			or _ink[_ink.size() - 1].distance_to(at) >= ink_point_spacing * _k()):
		_ink.append(at)
	queue_redraw()


## Left button released: a click picks a squad (or clears), a drag box-selects.
func release_at(at: Vector2, additive: bool) -> void:
	_press_mode = PressMode.NONE
	var was_click := _drag_start.distance_to(at) < box_select_threshold * _k()

	if not was_click:
		var box := Rect2(_drag_start, at - _drag_start).abs()
		var touched: Array[Node] = []
		for unit in _friendly_units():
			if box.has_point(world_to_map(unit.global_position)):
				touched.append(unit)
		_finish_selection(SquadOrders.expand_to_squads(touched, _friendly_units()), additive)
	else:
		# A click: the squad under it, or bare paper, which deselects unless adding.
		_finish_selection(_grabbed_squad, additive)

	_grabbed_squad = []
	_ink = PackedVector2Array()
	queue_redraw()


## Right button released: a click is a straight move for the selection, a drag
## is a path for the selection (or for the squad it started on, if none).
func release_path_at(at: Vector2) -> void:
	_press_mode = PressMode.NONE
	var was_click := _drag_start.distance_to(at) < box_select_threshold * _k()
	var squad := _grabbed_squad
	_grabbed_squad = []

	if was_click:
		_issue_move_order(at)
	else:
		_ink.append(at)
		_path_drawn(squad)

	_ink = PackedVector2Array()
	queue_redraw()


## The friendly squad under a map point: the one owning the nearest blip within
## select_radius, or whose banner the point is on. Empty if none.
func squad_at(at: Vector2) -> Array[Node]:
	var friendly := _friendly_units()
	var closest: Node = null
	var closest_distance := select_radius * _k()
	for unit in friendly:
		var distance := world_to_map(unit.global_position).distance_to(at)
		if distance <= closest_distance:
			closest_distance = distance
			closest = unit
	if closest == null:
		var squads := SquadOrders.group_by_squad(friendly)
		for key in squads:
			var members: Array[Node] = squads[key]
			if not SquadOrders.has_squad(members[0]):
				continue
			var centre := world_to_map(SquadOrders.centroid(members))
			# On the table the token stands at the centroid, so that is the target.
			if (overlay_mode and centre.distance_to(at) <= select_radius * _k()) \
					or _banner_rect(centre).has_point(at):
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


## A path was drawn. The current selection walks it; with no selection the squad
## the stroke started on does, and becomes the selection so its orders stay
## legible on the map. A stroke from bare paper with nothing selected does nothing.
func _path_drawn(squad: Array[Node]) -> void:
	_prune_selection()
	if selected.is_empty():
		if squad.is_empty():
			return
		_finish_selection(squad, false)

	_fading_ink = _ink
	_fading_ink_life = 1.2
	var units: Array[Node] = selected.duplicate()
	var paths := build_unit_paths(units, _ink)
	for unit in paths:
		var points: Array[Vector3] = paths[unit]
		if unit.has_method("command_follow_path"):
			unit.command_follow_path(points)
		elif unit.has_method("command_move_to"):
			unit.command_move_to(points[points.size() - 1])

	_order_marker = _ink[_ink.size() - 1]
	_order_marker_life = 1.0
	GameEvents.move_order_issued.emit(units, map_to_world(_ink[_ink.size() - 1]))
	queue_redraw()


## The world waypoints each unit should walk for an ink stroke in map pixels:
## the stroke resampled to one point per path_waypoint_spacing metres, the group's
## centroid placed on its first point, every soldier keeping his offset from the
## centroid. Clamped to world_bounds, heights sampled. Returns { unit: Array[Vector3] }.
func build_unit_paths(units: Array[Node], ink: PackedVector2Array) -> Dictionary:
	var world_points: Array[Vector3] = []
	for point in ink:
		world_points.append(map_to_world(point))
	var resampled := SquadOrders.resample_path(world_points, path_waypoint_spacing)
	var shifted := SquadOrders.shift_path(units, SquadOrders.centroid(units), resampled)
	for unit in shifted:
		var points: Array[Vector3] = shifted[unit]
		for i in points.size():
			var p := points[i]
			p.x = clampf(p.x, world_bounds.position.x, world_bounds.end.x)
			p.z = clampf(p.z, world_bounds.position.y, world_bounds.end.y)
			if sample_terrain_height:
				p.y = _sample_height(p.x, p.z)
			points[i] = p
	return shifted


## Right-click: the selection's centre goes to the clicked point.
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


func _on_forest_signal(_a: Variant = null, _b: Variant = null) -> void:
	queue_redraw()


## Enemies the player can see. Soldiers hiding in a forest are dropped here, so
## no blip, banner or centroid gives them away (a squad's banner then stands at
## its visible soldiers only). Nothing on the map selects enemies, so this is
## the single seam.
func _enemy_units() -> Array[Node]:
	var seen: Array[Node] = []
	for unit in get_tree().get_nodes_in_group(Unit.GROUP_ENEMY):
		if not _is_concealed(unit):
			seen.append(unit)
	return seen


## Duck-typed so the map runs without the forest feature.
static func _is_concealed(unit: Node) -> bool:
	return unit.has_method("is_hidden") and bool(unit.call("is_hidden"))


## Dashed ring round each of the player's squads whose soldiers all hide.
func _draw_hidden_rings() -> void:
	var k := _k()
	var squads := SquadOrders.group_by_squad(_friendly_units())
	for key in squads:
		var members: Array[Node] = squads[key]
		var all_hidden := true
		for unit in members:
			if not _is_concealed(unit):
				all_hidden = false
				break
		if not all_hidden:
			continue
		var centre := world_to_map(SquadOrders.centroid(members))
		var radius := 18.0 * k
		for unit in members:
			radius = maxf(radius, world_to_map((unit as Node3D).global_position).distance_to(centre) + 10.0 * k)
		var dashes := 14
		for i in dashes:
			var a := TAU * i / dashes
			draw_arc(centre, radius, a, a + TAU / dashes * 0.5, 6, hidden_ring_color, 2.0 * k, true)


## Forest patches as dark green discs, scorched once burned. Read from the
## `forests` group each redraw; there are few of them.
func _draw_forests() -> void:
	for forest in get_tree().get_nodes_in_group("forests"):
		if not (forest is Node3D):
			continue
		var metres := float(forest.get("radius"))
		if metres <= 0.0:
			continue
		var burned := bool(forest.get("is_burned"))
		draw_circle(world_to_map((forest as Node3D).global_position), metres * pixels_per_metre(),
				forest_burned_color if burned else forest_color)


# -----------------------------------------------------------------------------
# Towers: icons, capture progress, and the double-click that asks to teleport
# -----------------------------------------------------------------------------
# Capture towers are found by duck type (group "capture_towers"), so the map
# never names that class. Home towers come from the TowerWards.

## Everything tower-shaped on the map: { tower: Node3D or null (home), position:
## Vector3, owner: int, radius: float, capture_team: int, amount: float,
## home: bool, own_home: bool }. `tower` null is the friendly home tower.
func tower_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for node in get_tree().get_nodes_in_group(TowerWard.GROUP):
		var ward := node as TowerWard
		if ward == null:
			continue
		entries.append({
			"tower": null,
			"position": ward.global_position,
			"owner": int(ward.team),
			"radius": 0.0,
			"capture_team": -1,
			"amount": 0.0,
			"home": true,
			"own_home": ward.team == Unit.Team.FRIENDLY,
		})
	for node in get_tree().get_nodes_in_group(&"capture_towers"):
		var tower := node as Node3D
		if tower == null:
			continue
		entries.append({
			"tower": tower,
			"position": tower.global_position,
			"owner": int(tower.get("owner_team")),
			"radius": float(tower.get("capture_radius")),
			"capture_team": int(tower.get("capture_team")),
			"amount": float(tower.get("capture_amount")),
			"home": false,
			"own_home": false,
		})
	return entries


## The tower entry under a map point, within tower_select_radius, or {}. The
## enemy home is not clickable: you cannot go there.
func tower_entry_at(at: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := tower_select_radius * _k()
	for entry in tower_entries():
		if entry["home"] and not entry["own_home"]:
			continue
		var distance := world_to_map(entry["position"]).distance_to(at)
		if distance <= best_distance:
			best_distance = distance
			best = entry
	return best


## A left press at `at`. The second press on the same tower inside
## double_click_msec asks to teleport and returns true, so the caller skips
## the selection press; the first press returns false and selects as before.
## Own timing rather than InputEventMouseButton.double_click, which does not
## reliably survive being pushed into a SubViewport.
func try_tower_double_click(at: Vector2, now_msec: int) -> bool:
	var entry := tower_entry_at(at)
	if entry.is_empty():
		_tower_click_pending = false
		return false
	var tower: Node3D = entry["tower"]
	if _tower_click_pending and _last_tower_clicked == tower \
			and now_msec - _last_tower_click_msec <= double_click_msec:
		_tower_click_pending = false
		GameEvents.teleport_requested.emit(tower)
		return true
	_tower_click_pending = true
	_last_tower_click_msec = now_msec
	_last_tower_clicked = tower
	return false


func _team_colour(team: int) -> Color:
	if team == Unit.Team.FRIENDLY:
		return friendly_color
	if team == Unit.Team.ENEMY:
		return enemy_color
	return neutral_color


func _draw_towers() -> void:
	for entry in tower_entries():
		var centre := world_to_map(entry["position"])
		var colour := _team_colour(entry["owner"])
		var half: float = tower_icon_size * _k() * (1.3 if entry["home"] else 1.0)

		var radius_px: float = float(entry["radius"]) * pixels_per_metre()
		if radius_px > 1.0:
			draw_circle(centre, radius_px, Color(colour, 0.14))
			draw_arc(centre, radius_px, 0.0, TAU, 32, Color(colour, 0.7), 1.0, true)
			var amount: float = clampf(entry["amount"], 0.0, 1.0)
			if amount > 0.0:
				# Progress toward whoever is filling it, clockwise from the top.
				draw_arc(centre, radius_px + 3.0, -PI * 0.5, -PI * 0.5 + TAU * amount, 32,
						_team_colour(entry["capture_team"]), 3.0, true)

		var icon := Rect2(centre - Vector2(half, half), Vector2(half, half) * 2.0)
		draw_rect(icon, colour.darkened(0.1), true)
		draw_rect(icon, ink_color, false, 1.5)
		# Crenellation notch, so a tower reads as a tower and not a unit blip.
		draw_rect(Rect2(icon.position + Vector2(half * 0.6, -2.0),
				Vector2(half * 0.8, 3.0)), ink_color, true)

		var here: bool = entry["tower"] == _standing_on and (not entry["home"] or entry["own_home"])
		if here:
			_draw_standing_marker(centre, half)


## "You are here": an amber ring and a small wizard hat above the icon.
func _draw_standing_marker(centre: Vector2, half: float) -> void:
	draw_arc(centre, half + 4.0, 0.0, TAU, 20, selection_color, 2.0, true)
	var top := centre + Vector2(0.0, -half - 6.0)
	draw_colored_polygon(PackedVector2Array([top + Vector2(0, -7), top + Vector2(-4, 1),
			top + Vector2(4, 1)]), selection_color)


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
	if overlay_mode:
		_draw_overlay()
		return
	var panel := Rect2(Vector2.ZERO, size)
	draw_rect(panel, background_color, true)
	draw_rect(panel, border_color, false, 2.0)

	_draw_grid()
	_draw_water()
	_draw_forests()
	_draw_view_cone()
	_draw_towers()
	_draw_units()
	_draw_hidden_rings()
	_draw_squad_markers()
	_draw_telegraphs()
	_draw_order_marker()
	_draw_ink(_fading_ink, clampf(_fading_ink_life, 0.0, 1.0) * 0.6)
	if _press_mode == PressMode.PATH and _drag_start.distance_to(_drag_current) >= box_select_threshold * _k():
		_draw_ink(_ink + PackedVector2Array([_drag_current]), 1.0)
	_draw_selection_box()


## The ink layer alone, for the war table: everything the player writes or is
## warned about, nothing the 3D board already shows.
func _draw_overlay() -> void:
	_draw_towers()
	_draw_selection_rings()
	_draw_hidden_rings()
	_draw_telegraphs()
	_draw_order_marker()
	_draw_ink(_fading_ink, clampf(_fading_ink_life, 0.0, 1.0) * 0.6)
	if _press_mode == PressMode.PATH and _drag_start.distance_to(_drag_current) >= box_select_threshold * _k():
		_draw_ink(_ink + PackedVector2Array([_drag_current]), 1.0)
	_draw_selection_box()


## A ring round each selected squad and a line from every selected soldier to
## where it is headed. The squad token itself is lit by WarTableTokens.
func _draw_selection_rings() -> void:
	var k := _k()
	var squads := SquadOrders.group_by_squad(selected)
	for key in squads:
		var members: Array[Node] = squads[key]
		var centre := world_to_map(SquadOrders.centroid(members))
		var radius := 14.0 * k
		for unit in members:
			radius = maxf(radius, world_to_map((unit as Node3D).global_position).distance_to(centre) + 8.0 * k)
		draw_arc(centre, radius, 0.0, TAU, 40, Color(0.0, 0.0, 0.0, 0.5), 5.0 * k, true)
		draw_arc(centre, radius, 0.0, TAU, 40, selection_color, 3.0 * k, true)
		for unit in members:
			var at := world_to_map((unit as Node3D).global_position)
			draw_circle(at, 1.5 * k, selection_color)
			if unit.has_method("get_destination") and unit.has_method("has_destination") \
					and unit.has_destination():
				draw_line(at, world_to_map(unit.get_destination()),
						Color(selection_color, 0.6), 1.5 * k, true)


## The river as a blue band, broken where the ground is above the water (the
## ford at the centre tower), and each bridge as a brown plank across it.
## Read from the terrain each redraw: 120 samples, cheap next to the units.
func _draw_water() -> void:
	var terrain := ProceduralTerrain.find_in(get_tree())
	if terrain == null:
		return
	var width_px := terrain.water_half_width() * 2.0 * pixels_per_metre()
	if width_px <= 0.0:
		return
	var samples := 120
	var run := PackedVector2Array()
	for k in samples + 1:
		var x := world_bounds.position.x + world_bounds.size.x * k / samples
		var z := terrain.river_center(x)
		if terrain.height_at(x, z) < terrain.water_level:
			run.append(world_to_map(Vector3(x, 0.0, z)))
		else:
			if run.size() > 1:
				draw_polyline(run, water_ink_color, width_px, true)
			run.clear()
	if run.size() > 1:
		draw_polyline(run, water_ink_color, width_px, true)
	var plank_px := maxf(terrain.bridge_width * pixels_per_metre(), 3.0)
	for bx in terrain.bridge_x:
		var ends := terrain.bridge_ends(bx)
		draw_line(world_to_map(ends[0]), world_to_map(ends[1]), bridge_ink_color, plank_px)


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


## The way still ahead of a selected unit, so orders stay legible: the remaining
## waypoints when the unit reports them, else a line to its destination.
func _draw_unit_route(unit: Node, at: Vector2) -> void:
	var route := PackedVector2Array([at])
	if unit.has_method("get_remaining_path"):
		for point in unit.get_remaining_path():
			route.append(world_to_map(point))
	elif unit.has_method("get_destination") and unit.has_method("has_destination") \
			and unit.has_destination():
		route.append(world_to_map(unit.get_destination()))
	if route.size() >= 2:
		draw_polyline(route, Color(selection_color, 0.45), 1.0, true)


## Where a squad's flag is drawn, given its centre on the map. Shared by the
## drawing and the hit test so the two cannot drift apart.
func _banner_rect(centre: Vector2) -> Rect2:
	var top_left := centre + Vector2(0.0, -marker_pole_height - marker_flag_size.y) * _k()
	return Rect2(top_left, marker_flag_size * _k())


## One banner per squad, both teams: a pole planted at the squad's centre and a
## flag numbered with its squad_id + 1. Squadless soldiers get no banner; their
## blip is the whole story.
## Highest total max_health a squad has had, by squad id. The living members'
## max_health alone shrinks as men die, which would hide the losses.
var _squad_strength: Dictionary = {}


## Share of a squad's full strength still standing, 0..1.
func _squad_health_ratio(squad_id: int, members: Array[Node]) -> float:
	var now := 0.0
	var max_now := 0.0
	for member in members:
		now += float(member.get("health"))
		max_now += float(member.get("max_health"))
	var full := maxf(float(_squad_strength.get(squad_id, 0.0)), max_now)
	_squad_strength[squad_id] = full
	return clampf(now / full, 0.0, 1.0) if full > 0.0 else 1.0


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

			var ratio := _squad_health_ratio(int(members[0].get("squad_id")), members)
			var bar := Rect2(flag.position.x, flag.position.y - marker_bar_height - 2.0,
					flag.size.x, marker_bar_height)
			draw_rect(bar, Color(ink_color, 0.85), true)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)),
					health_low_color.lerp(health_good_color, ratio), true)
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
	draw_polyline(points, colour, ink_width * _k(), true)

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
	var head := 9.0 * _k()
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
		var radius := maxf(float(telegraph["radius"]) * pixels_per_metre(), telegraph_min_radius * _k())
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
	draw_arc(_order_marker, (4.0 + t * 12.0) * _k(), 0.0, TAU, 20,
			Color(selection_color, _order_marker_life), 2.0 * _k(), true)


func _draw_selection_box() -> void:
	if _press_mode != PressMode.BOX or _drag_start.distance_to(_drag_current) < box_select_threshold * _k():
		return
	var box := Rect2(_drag_start, _drag_current - _drag_start).abs()
	draw_rect(box, Color(selection_color, 0.12), true)
	draw_rect(box, selection_color, false, _k())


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
