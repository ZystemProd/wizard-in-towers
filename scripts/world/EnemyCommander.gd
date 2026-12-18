class_name EnemyCommander
extends Node
## Army orders for one team (Milestone 2): sends every squad of `team` to take
## a capture tower its side does not hold yet, then on to the next one. When no
## such tower is left, the squads are released and Unit's own default takes
## over: march on the other side's ward.
##
## One instance runs the rival (team ENEMY) and one the player's idle squads
## (team FRIENDLY). A player squad is only run until the player orders it:
## the first destination the commander did not set marks the squad as the
## player's, and it is never touched again. Without that, a squad sent to a
## spot on the map would be pulled back to a tower the moment it arrived.
##
## Before this, soldiers ignored the towers and walked straight at the other
## ward, so towers were never fought over.
##
## Squads are told where to go through Unit.command_move_to, the same seam the
## player's map uses. A soldier that arrives has its order cleared, and with no
## enemy in sight its default would be to leave for the ward, so the commander
## re-sends it on every think until the tower is the enemy's.

## Seconds between re-reading the field. Half a second keeps arrivals from
## wandering off the capture circle for long, and costs one pass over 28 men.
@export var think_interval: float = 0.5
## Turn off to keep the army still while testing something else.
@export var active: bool = true
## Whose soldiers this commander runs: a Unit.Team value (0 friendly, 1 enemy).
@export var team: int = 1

@export_group("Assignment")
## Metres of extra distance counted against a tower for each squad of the same
## kind already headed there. 250 m is about half the gap from a home muster to
## its flank tower, so two footman squads split up rather than stack.
@export var crowding_penalty: float = 250.0
## Metres knocked off the cost of a tower that a footman squad is heading for,
## when the squad choosing is archers: bowmen stay with the swords.
@export var escort_bonus: float = 150.0
## Radius of the ring soldiers are sent to around the tower axis, so a squad
## spreads over the capture circle instead of piling onto one point.
@export var gather_radius: float = 7.0

@export_group("Summoning")
## Raise new squads from figurines whenever the pool can pay (Milestone 3).
## On for the rival only; the FriendlyCommander leaves summoning to the player.
@export var auto_summon: bool = false
## Pays for the figurines. Summons only spend above ManaPool.reserved, which
## EnemyWizard sets to one Fireball, so the wizard is never starved.
@export var mana_pool: ManaPool
## Places the squads and owns cooldowns and the cap.
@export var summoner: Summoner
## Footman summons for every archer summon. 2 is the DESIGN ratio (decision 6).
@export var footmen_per_archer: int = 2

## squad_id -> instance id of the tower it is sent to.
var _assignment: Dictionary = {}
## squad_id -> true for squads the player has ordered; left alone for good.
var _manual: Dictionary = {}
## unit instance id -> the destination this commander gave it.
var _issued: Dictionary = {}
var _think_left: float = 0.0
var _match_over: bool = false
## Footman summons since the last archer summon, for the 2:1 mix.
var _footmen_since_archer: int = 0


func _ready() -> void:
	GameEvents.match_ended.connect(func(_winner: int): _match_over = true)
	GameEvents.squad_summoned.connect(_on_squad_summoned)


func _physics_process(delta: float) -> void:
	if _match_over or not active:
		return
	_think_left -= delta
	if _think_left > 0.0:
		return
	_think_left = think_interval
	think()
	if auto_summon:
		try_summon()


## One pass: regroup the enemy by squad, settle who goes where, re-send anyone
## who stopped short. Public so a test can drive it without waiting.
func think() -> void:
	var squads := _gather_squads()
	var towers := _open_towers()

	var squad_info: Array = []
	for id in squads:
		var members: Array = squads[id]
		squad_info.append({
			"id": id,
			"centre": _centre_of(members),
			"ranged": (members[0] as Unit).role == Unit.Role.RANGED,
		})
	var target_points := {}
	for key in towers:
		target_points[key] = (towers[key] as Node3D).global_position

	var previous := _assignment
	_assignment = assign(squad_info, target_points, previous, crowding_penalty, escort_bonus)

	for id in squads:
		var members: Array = squads[id]
		if not _assignment.has(id):
			# Released: nothing left to take. Cancel the old walk once, so the
			# default behaviour (march on the ward) can start.
			if previous.has(id):
				for unit in members:
					(unit as Unit).stop()
			continue
		var tower := towers[_assignment[id]] as Node3D
		for i in members.size():
			var unit := members[i] as Unit
			if unit.has_destination() and previous.get(id, -1) == _assignment[id]:
				continue
			var spot := _spot_for(tower, i, members.size())
			unit.command_move_to(spot, true)
			_issued[unit.get_instance_id()] = spot


## Picks a tower for each squad. Pure, so it can be tested without a scene.
##
## `squads`: dictionaries with "id" (int), "centre" (Vector3), "ranged" (bool).
## `towers`: tower key -> world position, only the towers worth going for.
## `previous`: squad id -> tower key from the last pass. A squad whose tower is
## still in `towers` keeps it: switching every pass would send squads back and
## forth as others move. Returns squad id -> tower key; a squad is absent when
## there are no towers.
static func assign(squads: Array, towers: Dictionary, previous: Dictionary,
		crowding: float = 250.0, escort: float = 150.0) -> Dictionary:
	var result := {}
	if towers.is_empty():
		return result

	var melee_on := {}
	var ranged_on := {}
	for key in towers:
		melee_on[key] = 0
		ranged_on[key] = 0

	var pending: Array = []
	for squad in squads:
		var kept = previous.get(squad["id"], null)
		if kept != null and towers.has(kept):
			result[squad["id"]] = kept
			if squad["ranged"]:
				ranged_on[kept] += 1
			else:
				melee_on[kept] += 1
		else:
			pending.append(squad)

	# Swords choose first, so the archers can follow them.
	pending.sort_custom(func(a, b): return (not a["ranged"]) and b["ranged"])

	for squad in pending:
		var best = null
		var best_cost := INF
		for key in towers:
			var cost := _flat_distance(squad["centre"], towers[key])
			if squad["ranged"]:
				if melee_on[key] > 0:
					cost -= escort
				cost += crowding * ranged_on[key]
			else:
				cost += crowding * melee_on[key]
			if cost < best_cost:
				best_cost = cost
				best = key
		result[squad["id"]] = best
		if squad["ranged"]:
			ranged_on[best] += 1
		else:
			melee_on[best] += 1
	return result


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


## Summons one squad if the mix wants one and the pool and the Summoner
## allow it. Returns the figurine id summoned, or &"" for none. Public so a
## test can drive it without waiting.
##
## The mix is footmen_per_archer footmen, then an archer. When the archer is
## due but cannot be afforded yet, nothing is bought: spending on a footman
## instead would keep the pool below the archer's price for ever. When the
## figurine due is refused (cooldown, cap), the other is tried.
func try_summon() -> StringName:
	if _match_over or mana_pool == null or summoner == null:
		return &""
	var due := FigurineLibrary.ARCHER if _footmen_since_archer >= footmen_per_archer \
			else FigurineLibrary.FOOTMAN
	var other := FigurineLibrary.FOOTMAN if due == FigurineLibrary.ARCHER else FigurineLibrary.ARCHER
	var choice := due
	if not summoner.refusal(team, due).is_empty():
		choice = other
		if not summoner.refusal(team, other).is_empty():
			return &""
	var figurine := FigurineLibrary.get_figurine(choice)
	if mana_pool.current - figurine.mana_cost < mana_pool.reserved:
		return &""
	var destination := summon_destination(figurine.role == FigurineLibrary.ROLE_RANGED)
	if not mana_pool.spend(figurine.mana_cost):
		return &""
	if not summoner.summon(team, choice, destination):
		# Refusal was checked above, so this should not happen; refund rather
		# than lose the mana if it ever does.
		mana_pool.current += figurine.mana_cost
		return &""
	if choice == FigurineLibrary.ARCHER:
		_footmen_since_archer = 0
	else:
		_footmen_since_archer += 1
	return choice


## Where a new squad should march: the open tower this commander would assign
## it, judged from the home summon point, else the other side's ward. think()
## re-sends it to that tower's ring once it stands on the field.
func summon_destination(ranged: bool) -> Vector3:
	var towers := _open_towers()
	if not towers.is_empty():
		var squad_info: Array = []
		var squads := _gather_squads()
		for id in squads:
			var members: Array = squads[id]
			squad_info.append({
				"id": id,
				"centre": _centre_of(members),
				"ranged": (members[0] as Unit).role == Unit.Role.RANGED,
			})
		# A squad id no real squad uses; the spawner hands out ids from 0 up.
		var probe_id := -2
		var from := Vector3.ZERO
		if summoner != null:
			var points := summoner.summon_points(team)
			if not points.is_empty():
				from = points[0]["position"]
		squad_info.append({"id": probe_id, "centre": from, "ranged": ranged})
		var target_points := {}
		for key in towers:
			target_points[key] = (towers[key] as Node3D).global_position
		var plan := assign(squad_info, target_points, _assignment, crowding_penalty, escort_bonus)
		if plan.has(probe_id):
			var at := (towers[plan[probe_id]] as Node3D).global_position
			return Vector3(at.x, 0.0, at.z)
	for node in get_tree().get_nodes_in_group(TowerWard.GROUP):
		var ward := node as TowerWard
		if ward != null and int(ward.team) != team:
			return Vector3(ward.global_position.x, 0.0, ward.global_position.z)
	return Vector3.ZERO


## A squad of ours was just summoned. The player's summons are the player's
## orders, so the FriendlyCommander marks them hands-off at once: waiting to
## notice an order it did not give would miss a squad that arrives before the
## next think. The rival's summons are adopted: their march is counted as
## this commander's own order, so think() takes them over instead of
## mistaking the Summoner's order for the player's.
func _on_squad_summoned(summoned_team: int, squad_id: int, _figurine_id: StringName, units: Array) -> void:
	if summoned_team != team:
		return
	if team == Unit.Team.FRIENDLY:
		_manual[squad_id] = true
		return
	for node in units:
		var unit := node as Unit
		if unit != null and is_instance_valid(unit) and unit.has_destination():
			_issued[unit.get_instance_id()] = unit.get_destination()


## Live enemy soldiers grouped by squad. Soldiers with no squad (-1) are left
## to their own devices.
func _gather_squads() -> Dictionary:
	var squads := {}
	var group := Unit.GROUP_FRIENDLY if team == Unit.Team.FRIENDLY else Unit.GROUP_ENEMY
	var members: Array = get_tree().get_nodes_in_group(group)
	# First pass: any destination we did not set means the player gave an order.
	for node in members:
		var unit := node as Unit
		if unit == null or unit.is_dead() or unit.squad_id < 0 or not unit.has_destination():
			continue
		var mine = _issued.get(unit.get_instance_id(), null)
		if mine == null or unit.get_destination().distance_to(mine) > 0.5:
			_manual[unit.squad_id] = true
	for node in members:
		var unit := node as Unit
		if unit == null or unit.is_dead() or unit.squad_id < 0 or _manual.has(unit.squad_id):
			continue
		if not squads.has(unit.squad_id):
			squads[unit.squad_id] = []
		squads[unit.squad_id].append(unit)
	return squads


## Towers this team does not own: tower instance id -> tower.
func _open_towers() -> Dictionary:
	var open := {}
	for node in get_tree().get_nodes_in_group(CaptureTower.GROUP):
		var tower := node as CaptureTower
		if tower != null and tower.owner_team != team:
			open[tower.get_instance_id()] = tower
	return open


static func _centre_of(members: Array) -> Vector3:
	var sum := Vector3.ZERO
	for unit in members:
		sum += (unit as Node3D).global_position
	return sum / float(members.size())


## A spot on a ring around the tower for soldier `index` of `count`.
func _spot_for(tower: Node3D, index: int, count: int) -> Vector3:
	var angle := TAU * float(index) / float(maxi(count, 1))
	return tower.global_position + Vector3(cos(angle), 0.0, sin(angle)) * gather_radius
