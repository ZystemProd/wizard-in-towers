class_name Summoner
extends Node3D
## Raises squads from figurines (Milestone 3), for both sides by the same
## rules. It owns the per-team cooldowns, the squad cap and the summon points.
## It never touches mana: the caller (PlayerController for the player,
## EnemyCommander for the rival) checks refusal(), pays, then calls summon().
##
## A summon point is the team's home muster or a CaptureTower it holds. The
## squad appears at the point nearest the figurine's drop, `summon_delay`
## seconds after paying, then marches to the drop. That makes towers forward
## summon points (DESIGN Milestone 3, decision 1).
##
## A friendly summoned squad belongs to the player: EnemyCommander (as the
## FriendlyCommander) marks it as player-ordered when squad_summoned fires.
## An enemy one is adopted by the EnemyCommander on that same signal.

const GROUP: StringName = &"summoner"

## Places the squads. Its friendly_muster / enemy_muster are the home points.
@export var spawner: UnitSpawner
## Living squads a side may have, pending summons included (decision 4).
@export var max_squads: int = 5

@export_group("Summon points")
## Metres beyond a tower's capture radius at which its squads appear. A squad
## is scattered over UnitSpawner.squad_spread (10 x 8 m, so up to ~6.4 m from
## its centre); 10 m keeps every soldier outside the circle, so a fresh squad
## neither joins nor contests a capture fight it was not sent into.
@export var tower_clearance: float = 10.0

## "team:id" -> seconds until that team may summon that figurine again.
var _cooldowns: Dictionary = {}
## Summons paid for and not yet on the field. Each: team, figurine (FigurineData),
## origin, tower (CaptureTower or null for home), destination, left.
var _pending: Array = []
var _match_over: bool = false


func _ready() -> void:
	add_to_group(GROUP)
	GameEvents.match_ended.connect(_on_match_ended)


func _physics_process(delta: float) -> void:
	advance(delta)


## Steps cooldowns and pending summons by `delta` seconds. Public so tests can
## drive time with fixed steps.
func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	for key in _cooldowns.keys():
		_cooldowns[key] = maxf(0.0, _cooldowns[key] - delta)
	if _match_over:
		return
	var due: Array = []
	for entry in _pending:
		entry["left"] -= delta
		if entry["left"] <= 0.0:
			due.append(entry)
	for entry in due:
		_pending.erase(entry)
		_deploy(entry)


## Why `team` may not summon `figurine_id` now, or "" if it may. Mana is not
## checked here: the caller owns the purse.
func refusal(team: int, figurine_id: StringName) -> String:
	if _match_over:
		return "match over"
	var figurine := FigurineLibrary.get_figurine(figurine_id)
	if figurine == null:
		return "unknown figurine"
	if spawner == null:
		return "no spawner"
	if squad_count(team) >= max_squads:
		return "squad cap"
	var left := cooldown_remaining(team, figurine_id)
	if left > 0.0:
		return "cooldown %d s" % ceili(left)
	return ""


## Starts a summon that has already been paid for. Returns false, and changes
## nothing, if refusal() is not empty.
func summon(team: int, figurine_id: StringName, destination: Vector3) -> bool:
	if not refusal(team, figurine_id).is_empty():
		return false
	var figurine := FigurineLibrary.get_figurine(figurine_id)
	var point := _nearest_point(team, destination)
	_cooldowns[_key(team, figurine_id)] = figurine.cooldown
	_pending.append({
		"team": team,
		"figurine": figurine,
		"origin": point["position"],
		"tower": point["tower"],
		"destination": destination,
		"left": figurine.summon_delay,
	})
	GameEvents.squad_summon_started.emit(team, figurine_id, point["position"],
			destination, figurine.summon_delay)
	# A zero delay still deploys on the next advance, never inside this call,
	# so the caller always sees started before summoned.
	return true


func cooldown_remaining(team: int, figurine_id: StringName) -> float:
	return _cooldowns.get(_key(team, figurine_id), 0.0)


## 1 just after summoning, falling to 0 when ready again.
func cooldown_fraction(team: int, figurine_id: StringName) -> float:
	var figurine := FigurineLibrary.get_figurine(figurine_id)
	if figurine == null or figurine.cooldown <= 0.0:
		return 0.0
	return clampf(cooldown_remaining(team, figurine_id) / figurine.cooldown, 0.0, 1.0)


## Living squads of `team` (a squad lives until its last soldier dies) plus
## summons still on their way. Soldiers with no squad (squad_id -1, from the
## debug panel) do not count.
func squad_count(team: int) -> int:
	var ids := {}
	if is_inside_tree():
		var group := Unit.GROUP_FRIENDLY if team == Unit.Team.FRIENDLY else Unit.GROUP_ENEMY
		for node in get_tree().get_nodes_in_group(group):
			var unit := node as Unit
			if unit != null and not unit.is_dead() and unit.squad_id >= 0:
				ids[unit.squad_id] = true
	return ids.size() + pending_count(team)


## Number of summons of `team` still waiting out their delay.
func pending_count(team: int) -> int:
	var count := 0
	for entry in _pending:
		if entry["team"] == team:
			count += 1
	return count


## Where a squad summoned now toward `destination` would appear.
func summon_origin(team: int, destination: Vector3) -> Vector3:
	return _nearest_point(team, destination)["position"]


## Every point `team` can summon at: dictionaries with "position" (Vector3,
## y 0: the spawner samples the ground) and "tower" (null for home).
func summon_points(team: int) -> Array:
	var points: Array = []
	if spawner == null:
		return points
	var home := spawner.friendly_muster if team == Unit.Team.FRIENDLY else spawner.enemy_muster
	home.y = 0.0
	points.append({"position": home, "tower": null})
	if not is_inside_tree():
		return points
	for node in get_tree().get_nodes_in_group(CaptureTower.GROUP):
		var tower := node as CaptureTower
		if tower == null or tower.owner_team != team:
			continue
		points.append({"position": tower_point(tower, home), "tower": tower})
	return points


## Just outside `tower`'s capture circle on the side facing `home`, so the
## squad appears behind the tower from its own side's point of view.
func tower_point(tower: CaptureTower, home: Vector3) -> Vector3:
	var at := tower.global_position
	at.y = 0.0
	var toward := Vector3(home.x - at.x, 0.0, home.z - at.z)
	if toward.length_squared() < 0.0001:
		toward = Vector3.FORWARD
	return at + toward.normalized() * (tower.capture_radius + tower_clearance)


func _nearest_point(team: int, destination: Vector3) -> Dictionary:
	var best := {"position": Vector3.ZERO, "tower": null}
	var best_distance := INF
	for point in summon_points(team):
		var p: Vector3 = point["position"]
		var d := Vector2(p.x - destination.x, p.z - destination.z).length()
		if d < best_distance:
			best_distance = d
			best = point
	return best


func _deploy(entry: Dictionary) -> void:
	var team: int = entry["team"]
	var figurine: FigurineData = entry["figurine"]
	var destination: Vector3 = entry["destination"]
	var origin: Vector3 = entry["origin"]
	# The tower may have fallen during the delay: then the squad comes out of
	# the nearest point the team still holds instead.
	var tower = entry["tower"]
	if tower != null and (not is_instance_valid(tower) or (tower as CaptureTower).owner_team != team):
		origin = summon_origin(team, destination)

	var units := spawner.deploy_squad(team as Unit.Team, figurine.role as Unit.Role,
			figurine.squad_size, origin)
	if units.is_empty():
		return
	# Each soldier keeps his offset from the squad's centre, the way a map
	# order moves a squad, so they do not all converge on one point.
	var centre := Vector3.ZERO
	for unit in units:
		centre += unit.global_position
	centre /= float(units.size())
	# The player's squad holds where the figurine stands, like a map order.
	# The enemy's keeps advancing until its commander picks it up.
	var keep_advancing := team != Unit.Team.FRIENDLY
	for unit in units:
		var offset := unit.global_position - centre
		offset.y = 0.0
		unit.command_move_to(destination + offset, keep_advancing)
	GameEvents.squad_summoned.emit(team, units[0].squad_id, figurine.id, units)


func _key(team: int, figurine_id: StringName) -> String:
	return "%d:%s" % [team, figurine_id]


func _on_match_ended(_winner: int) -> void:
	_match_over = true
	_pending.clear()
