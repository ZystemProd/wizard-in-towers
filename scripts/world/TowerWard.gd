class_name TowerWard
extends Node3D
## The health pool on a wizard's tower. Break the enemy's ward to win.
##
## Place one at the foot of each tower with `team` set to the side that owns
## it. Units find wards through the `tower_wards` group, so nothing has to be
## wired: an idle soldier asks TowerWard.target_for() which ward to march on.
##
## The ward is a gameplay object only. It draws nothing; the tower model and
## the HUD bar (which listens to GameEvents.ward_changed) are what the player
## sees.

const GROUP: StringName = &"tower_wards"

## Fired on every hit that lands. Hook impact VFX and audio here.
signal damaged(amount: float)
## Fired once, the moment health reaches zero.
signal broken()

## The side this ward protects. Its own soldiers ignore it; the other side's
## march on it.
@export var team: Unit.Team = Unit.Team.FRIENDLY
## Tuned so one full footman squad takes about a minute to break it: three
## footmen at 14 damage per 1.1 s is about 38 damage a second, and 38 x 60 is
## roughly 2300. A whole opening army (six footmen and three archers, about
## 92 damage a second) breaks it in under half a minute, which keeps a match
## that has been won on the field from dragging on.
@export var max_health: float = 2400.0
## Ground distance from this node to the tower's outer wall, in metres.
## Attackers measure their reach from here, so a swordsman stops against the
## stones instead of trying to walk into the middle of the tower.
@export var radius: float = 6.0
## Height above this node that arrows fly at. The tower is tall; aiming at its
## feet would bury every arrow in the ground.
@export var aim_height: float = 3.0

var health: float = 0.0
var _broken: bool = false


## The ward `attacker_team` should march on: the nearest unbroken ward that
## belongs to the other side, or null if there is none. `from` picks the
## nearest when there are several.
static func target_for(from: Node3D, attacker_team: Unit.Team) -> TowerWard:
	if from == null or not from.is_inside_tree():
		return null
	var best: TowerWard = null
	var best_distance := INF
	for node in from.get_tree().get_nodes_in_group(GROUP):
		var ward := node as TowerWard
		if ward == null or ward.team == attacker_team or ward.is_broken():
			continue
		var distance := from.global_position.distance_squared_to(ward.global_position)
		if distance < best_distance:
			best_distance = distance
			best = ward
	return best


## True once any ward has broken, i.e. the match is decided. Lets a unit that
## spawns after the end know without having heard the signal.
static func match_is_over(tree: SceneTree) -> bool:
	if tree == null:
		return false
	for node in tree.get_nodes_in_group(GROUP):
		var ward := node as TowerWard
		if ward != null and ward.is_broken():
			return true
	return false


func _ready() -> void:
	health = max_health
	add_to_group(GROUP)
	# Deferred because the HUD that listens is later in the tree and has not
	# connected yet when the world readies.
	_announce.call_deferred()


func is_broken() -> bool:
	return _broken


## Where arrows fly at. Same name as Unit.aim_point(), so an Arrow can be shot
## at either.
func aim_point() -> Vector3:
	return global_position + Vector3.UP * aim_height


func take_damage(amount: float) -> void:
	if _broken or amount <= 0.0:
		return
	health = maxf(0.0, health - amount)
	damaged.emit(amount)
	_announce()
	if health <= 0.0:
		_break()


func _break() -> void:
	# Another ward broke first (both fell on the same frame): the match is
	# already over and must not be decided twice.
	var already_decided := match_is_over(get_tree())
	_broken = true
	broken.emit()
	if not already_decided:
		var winner := Unit.Team.ENEMY if team == Unit.Team.FRIENDLY else Unit.Team.FRIENDLY
		GameEvents.match_ended.emit(winner)


func _announce() -> void:
	GameEvents.ward_changed.emit(team, health, max_health)
