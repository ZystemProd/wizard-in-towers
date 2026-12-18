class_name WarTableTokens
extends Node
## Keeps one SquadToken on the war table for every living squad, both teams, and
## walks it around as the squad moves.
##
## It only reads the units (groups, squad_id, health) and the board's public
## seams (world_to_uv, uv_to_local, get_token_root); it never names TacticalMap
## beyond reading its `selected` list, so the table can be re-skinned freely.
##
## Squads are regrouped a few times a second, because grouping 40-odd soldiers
## by key every frame buys nothing; the tokens glide toward the regrouped
## centroids every frame, so the pieces look like they walk by themselves.

## How often squads are regrouped, per second.
@export_range(1.0, 30.0, 1.0) var regroup_hz: float = 8.0
## Glide rate, per second. The token closes 1 - e^-rate of the gap each second;
## 10 settles in about a third of a second, which follows a marching squad
## without visibly lagging behind it.
@export var glide_rate: float = 10.0
## Seconds a token takes to appear and to drop out when its squad is gone.
@export var pop_time: float = 0.3

var _board: WarBoard
var _map: TacticalMap
## { squad_key: Entry dictionary }: token, smoothed uv, target uv, scale, dying.
var _entries: Dictionary = {}
var _accumulator: float = 0.0
## Highest total max_health seen per squad, so strength reads against the squad's
## full size, not the shrinking survivors (the same trick the map's flag bar uses).
var _full_strength: Dictionary = {}
## { squad_key: figurine id } for squads that came out of a summon, so their
## token wears the figurine that made them. Other squads fall back to their role.
var _summoned_as: Dictionary = {}


func setup(board: WarBoard, map: TacticalMap) -> void:
	_board = board
	_map = map
	# Regroup at once when someone ducks into or out of cover, so a hidden enemy
	# squad's token never lingers for a regroup tick.
	GameEvents.squad_summoned.connect(_on_squad_summoned)
	if GameEvents.has_signal("unit_concealment_changed") \
			and not GameEvents.is_connected("unit_concealment_changed", _on_concealment_changed):
		GameEvents.connect("unit_concealment_changed", _on_concealment_changed)


func _on_squad_summoned(_team: int, _squad_id: int, figurine_id: StringName, units: Array) -> void:
	if units.is_empty() or not is_instance_valid(units[0]):
		return
	_summoned_as[SquadOrders.squad_key(units[0])] = figurine_id


## The figure a squad's token wears: the summoned figurine, else by role
## (melee a footman, ranged an archer) so the opening armies read the same way.
func _figure_for(key: String, unit: Node) -> StringName:
	if _summoned_as.has(key):
		return _summoned_as[key]
	return &"archer" if int(unit.get("role")) == Unit.Role.RANGED else &"footman"


func _on_concealment_changed(_unit: Node, _hidden: bool) -> void:
	_accumulator = 0.0


func _process(delta: float) -> void:
	if _board == null or not is_instance_valid(_board):
		return
	_accumulator -= delta
	if _accumulator <= 0.0:
		_accumulator = 1.0 / regroup_hz
		_regroup()
	_glide(delta)


## Number of tokens currently standing (not counting ones dropping out). For tests.
func token_count() -> int:
	var count := 0
	for key in _entries:
		if not _entries[key]["dying"]:
			count += 1
	return count


func token_for(squad_key: String) -> SquadToken:
	var entry: Dictionary = _entries.get(squad_key, {})
	return entry.get("token") if not entry.is_empty() else null


func _regroup() -> void:
	var seen := {}
	for group in [Unit.GROUP_FRIENDLY, Unit.GROUP_ENEMY]:
		var squads := SquadOrders.group_by_squad(get_tree().get_nodes_in_group(group))
		for key in squads:
			var members: Array[Node] = squads[key]
			# An enemy squad is drawn from its visible soldiers only: all hidden
			# means no token, and a partly hidden one stands on the visible ones
			# so the centroid does not point into the trees.
			if group == Unit.GROUP_ENEMY:
				members = members.filter(func(u: Node) -> bool: return not TacticalMap._is_concealed(u))
				if members.is_empty():
					continue
			# Squadless stragglers are squads of one in SquadOrders; they get no token.
			if not SquadOrders.has_squad(members[0]):
				continue
			seen[key] = true
			_update_entry(key, members)

	for key in _entries.keys():
		if not seen.has(key):
			_entries[key]["dying"] = true


func _update_entry(key: String, members: Array[Node]) -> void:
	var centre := SquadOrders.centroid(members)
	var uv := _board.world_to_uv(centre)
	var squad_id := int(members[0].get("squad_id"))

	var now := 0.0
	var max_now := 0.0
	for member in members:
		now += float(member.get("health"))
		max_now += float(member.get("max_health"))
	var full := maxf(float(_full_strength.get(key, 0.0)), max_now)
	_full_strength[key] = full

	var entry: Dictionary = _entries.get(key, {})
	if entry.is_empty() or entry["dying"]:
		if entry.is_empty():
			var fresh := SquadToken.new()
			fresh.set_team(int(members[0].get("team")))
			fresh.set_label(str(squad_id + 1))
			fresh.set_figurine(_figure_for(key, members[0]))
			_board.get_token_root().add_child(fresh)
			entry = {"token": fresh, "uv": uv, "scale": 0.0, "dying": false}
			_entries[key] = entry
		entry["dying"] = false
	entry["target"] = uv
	var is_friendly := int(members[0].get("team")) == Unit.Team.FRIENDLY
	var token: SquadToken = entry["token"]
	token.set_selected(is_friendly and _map != null and _map.selected.has(members[0]))
	token.set_strength(clampf(now / full, 0.0, 1.0) if full > 0.0 else 1.0)


func _glide(delta: float) -> void:
	var follow := 1.0 - exp(-glide_rate * delta)
	var step := delta / maxf(pop_time, 0.01)
	for key in _entries.keys():
		var entry: Dictionary = _entries[key]
		var token: SquadToken = entry["token"]
		if entry["dying"]:
			entry["scale"] = maxf(0.0, float(entry["scale"]) - step)
			if entry["scale"] <= 0.0:
				token.queue_free()
				_entries.erase(key)
				_full_strength.erase(key)
				_summoned_as.erase(key)
				continue
		else:
			entry["scale"] = minf(1.0, float(entry["scale"]) + step)
			entry["uv"] = (entry["uv"] as Vector2).lerp(entry["target"], follow)
		token.position = _board.uv_to_local(entry["uv"])
		var s: float = entry["scale"]
		token.scale = Vector3.ONE * maxf(s, 0.001)
