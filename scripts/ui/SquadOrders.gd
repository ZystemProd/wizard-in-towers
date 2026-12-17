class_name SquadOrders
extends RefCounted
## Pure squad arithmetic for the tactical map: grouping soldiers into squads,
## finding a squad's centre, and spreading a move order across a group so it
## arrives in the shape it left in.
##
## Kept apart from TacticalMap so it can be tested headless with no mouse and
## no drawing, and so the map script stays about input and ink.
##
## A unit with squad_id -1 (no squad) is treated as a squad of one. That keeps
## the map usable before the spawner assigns squads, and for debug-spawned
## stragglers afterwards.


## A key that names the squad a unit belongs to. Includes the team, so two
## sides that happen to number their squads the same way never merge; a
## squadless unit gets a key of its own.
static func squad_key(unit: Node) -> String:
	var team := int(unit.get("team")) if "team" in unit else 0
	var id := int(unit.get("squad_id")) if "squad_id" in unit else -1
	if id < 0:
		return "u%d" % unit.get_instance_id()
	return "%d:%d" % [team, id]


## True if the unit fights in a real squad rather than alone.
static func has_squad(unit: Node) -> bool:
	return "squad_id" in unit and int(unit.get("squad_id")) >= 0


## Groups units by squad. Returns { squad_key: Array[Node] }, in the order each
## squad was first seen. Freed units are skipped.
static func group_by_squad(units: Array) -> Dictionary:
	var squads := {}
	for unit in units:
		if not is_instance_valid(unit):
			continue
		var key := squad_key(unit)
		if not squads.has(key):
			squads[key] = [] as Array[Node]
		(squads[key] as Array[Node]).append(unit)
	return squads


## Every unit in `pool` that shares a squad with any unit in `members`.
## This is how a click on one soldier becomes a selection of his whole squad.
static func expand_to_squads(members: Array, pool: Array) -> Array[Node]:
	var wanted := {}
	for unit in members:
		if is_instance_valid(unit):
			wanted[squad_key(unit)] = true
	var result: Array[Node] = []
	for unit in pool:
		if is_instance_valid(unit) and wanted.has(squad_key(unit)) and not result.has(unit):
			result.append(unit)
	return result


## Mean world position of the units. Vector3.ZERO for an empty list.
static func centroid(units: Array) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for unit in units:
		if is_instance_valid(unit):
			sum += (unit as Node3D).global_position
			count += 1
	return sum / float(count) if count > 0 else Vector3.ZERO


## Where each unit should go so that `anchor` lands on `destination` and every
## unit keeps its offset from the anchor. Returns { unit: Vector3 }.
##
## A pure translation on the ground plane: it preserves every soldier's offset
## from his own squad's centre, and every squad's offset from the others, so a
## squad arrives as a block instead of all converging on one point and then
## shoving apart through the separation force. Y is copied from `destination`;
## the caller re-samples terrain height per soldier if it cares about hills.
static func formation_targets(units: Array, anchor: Vector3, destination: Vector3) -> Dictionary:
	var targets := {}
	var shift := Vector3(destination.x - anchor.x, 0.0, destination.z - anchor.z)
	for unit in units:
		if not is_instance_valid(unit):
			continue
		var from := (unit as Node3D).global_position
		targets[unit] = Vector3(from.x + shift.x, destination.y, from.z + shift.z)
	return targets


## A drawn polyline resampled to one point about every `spacing` metres of
## ground distance (XZ), so a slow or jittery drag becomes a sparse, even run of
## waypoints. Keeps the first point; the last point is always the final one, and
## a final point nearly on top of the previous one replaces it rather than
## doubling up. Y is interpolated; callers re-sample terrain anyway.
static func resample_path(points: Array[Vector3], spacing: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if points.is_empty():
		return result
	result.append(points[0])
	spacing = maxf(spacing, 0.01)
	var carried := 0.0  # ground distance walked since the last emitted point
	for i in range(1, points.size()):
		var from := points[i - 1]
		var to := points[i]
		var segment := Vector2(to.x - from.x, to.z - from.z).length()
		if segment < 0.0001:
			continue
		var walked := 0.0
		while carried + (segment - walked) >= spacing:
			walked += spacing - carried
			carried = 0.0
			result.append(from.lerp(to, walked / segment))
		carried += segment - walked
	var last := points[points.size() - 1]
	var tail := result[result.size() - 1]
	var gap := Vector2(last.x - tail.x, last.z - tail.z).length()
	if gap < 0.0001 and result.size() == 1:
		pass  # a stroke that never moved is a single point
	elif gap < spacing * 0.25 and result.size() > 1:
		result[result.size() - 1] = last
	else:
		result.append(last)
	return result


## One walking path per unit: `path` translated so that `anchor` sits on its
## first point, each unit keeping his offset from the anchor on the ground plane.
## The formation slides along the line. Returns { unit: Array[Vector3] }.
static func shift_path(units: Array, anchor: Vector3, path: Array[Vector3]) -> Dictionary:
	var paths := {}
	if path.is_empty():
		return paths
	for unit in units:
		if not is_instance_valid(unit):
			continue
		var from := (unit as Node3D).global_position
		var offset := Vector3(from.x - anchor.x, 0.0, from.z - anchor.z)
		var points: Array[Vector3] = []
		for point in path:
			points.append(point + offset)
		paths[unit] = points
	return paths
