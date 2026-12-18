class_name Unit
extends CharacterBody3D
## A soldier on the battlefield: takes orders from the tactical map, picks its
## own fights when it has none, and can be killed by either.
##
## It is a CharacterBody3D so it carries a collider, which serves double duty:
## targeting rays from the tower can hit it, and it will not sink through the
## ground. Replace the movement below with a NavigationAgent3D once you have a
## baked navigation mesh; command_move_to() is the seam where that swap happens.
##
## THE ORIGIN IS AT THE FEET, not the centre of the body. Spawning is then just
## "sample the ground height and put it there", and the same is true of every
## height the map reads back.
##
## HOW A FIGHT RUNS
##   A player order always wins: an ordered unit walks to its destination and
##   only strikes what comes within reach along the way. An unordered unit
##   looks for the nearest enemy inside aggro_range, closes, and attacks.
##   Attacks are resolved by distance in code, not by collision, so a blow can
##   never be lost to a physics tick landing at the wrong moment.
##   A unit with neither orders nor an enemy in sight marches on the other
##   side's TowerWard and attacks it from the tower's edge. Once any ward
##   breaks the match is over and every unit stands where it is.

## Groups are how the map and the AI find units without holding references.
## Every living unit is in GROUP_ALL plus exactly one team group; the dead are
## in neither, which is what keeps corpses from being chased or shot.
const GROUP_ALL: StringName = &"units"
const GROUP_FRIENDLY: StringName = &"friendly_units"
const GROUP_ENEMY: StringName = &"enemy_units"

## Physics layers 2 and 3, named "Friendly Units" and "Enemy Units" in the
## project settings. Set from `team` at startup, so one scene can serve both
## armies without the layers becoming a lie.
const LAYER_FRIENDLY: int = 0b10
const LAYER_ENEMY: int = 0b100

signal died(unit: Unit)
signal health_changed(current: float, maximum: float)
## Fired the instant a swing begins, not when it lands. Hook audio here.
## `target` is a Unit or a TowerWard.
signal attack_started(target: Node3D)

enum Team { FRIENDLY, ENEMY }
## MELEE closes to sword reach; RANGED stops at bow range and looses an arrow.
enum Role { MELEE, RANGED }

@export var team: Team = Team.FRIENDLY
@export var role: Role = Role.MELEE

@export_group("Movement")
@export var move_speed: float = 10.0
## Share of move_speed left in water at wade_full_depth or deeper. 0.4 turns a
## 65 m river into ~16 s of wading for a footman instead of ~7 s on dry land:
## long enough to fireball a squad caught mid-stream.
@export_range(0.05, 1.0) var wade_speed_factor: float = 0.4
## Depth (water surface above the feet) at which the full slow applies. Less
## than this slows proportionally, so the shallows at the bank ease in.
@export var wade_full_depth: float = 0.6
## Stop this close to an ordered destination, so units do not jitter on arrival.
@export var arrive_radius: float = 1.2
## Head for the next point of a drawn path once this close to the current one.
## Looser than arrive_radius so a soldier flows through waypoints instead of
## braking at each. 1.5 m keeps the worst corner cut, a right angle, to about
## a metre off the drawn line (inside separation_radius, so it does not read as
## leaving the path) while being a quarter-second of running at move_speed.
@export var path_pass_radius: float = 1.5
## How hard neighbours push each other apart, in metres per second. Units do
## not collide with one another (their masks only see terrain), so without this
## an entire company converges into one man.
@export var separation_strength: float = 3.4
## Neighbours closer than this push back.
@export var separation_radius: float = 1.5
## Degrees per second the body turns. Snapping instantly to face a new target
## reads as a glitch at this distance.
@export var turn_speed: float = 540.0

@export_group("Combat")
@export var max_health: float = 100.0
@export var attack_damage: float = 14.0
## Reach in metres. Sword is about two paces; a bow covers a third of the field.
@export var attack_range: float = 2.4
## Seconds between the start of one attack and the start of the next.
@export var attack_cooldown: float = 1.1
## Seconds from the swing beginning to the damage landing. The animation is
## given the same number, so the blow lands on the frame the blade arrives.
@export var attack_windup: float = 0.38
## How far a unit will look for a fight of its own. Ignored while it has orders.
@export var aggro_range: float = 45.0
## Turn off for a unit that should only ever do what it is told.
@export var auto_engage: bool = true
## Seconds between target searches. Every unit scanning every other unit every
## frame is the one thing here that would not scale, so it is throttled.
@export var retarget_interval: float = 0.35
## Seconds between separation refreshes. Much shorter than retarget_interval,
## because a man running at six metres a second crosses the whole separation
## radius in a quarter of a second and would otherwise walk through a comrade
## before noticing him.
@export var separation_interval: float = 0.1

@export_group("Archery")
@export var arrow_speed: float = 42.0
@export var arrow_arc: float = 1.4

@export_group("Concealment")
## Seconds a hidden soldier stays revealed after starting an attack. A blow or
## an arrow gives the position away; 5 s is the agreed starting value
## (DESIGN.md, Milestone 2b), long enough to answer with a Fireball.
@export var attack_reveal_time: float = 5.0
## A living enemy soldier this close, flat on the ground, reveals a hidden one
## for as long as it stays. 30 m is inside every aggro_range (40-60 m), so a
## squad walking into an ambush finds it before swords cross but not from
## across the field.
@export var reveal_distance: float = 30.0
## Seconds between forest and proximity checks. A soldier walking 10 m/s moves
## 2 m in that time, well under the 30 m reveal ring, and 28 men a side each
## scanning the other side five times a second is ~4000 distance checks a
## second: nothing.
@export var concealment_interval: float = 0.2

@export_group("Blast reaction")
## Metres a living soldier is shoved by a knock_back of strength 1 (the centre
## of a Fireball). Modest on purpose: the shove goes through move_and_slide, so
## terrain stops it, but 4 m is short enough that a man on a 10 m-wide bridge
## is not thrown into the river by a blast beside him.
@export var knockback_distance: float = 4.0
## Seconds the shove lasts. It decays linearly to zero over this time, so it
## reads as a stagger rather than a slide.
@export var knockback_duration: float = 0.4
## Metres a soldier killed by a blast flies outward at strength 1. A body
## sailing ~10 m and climbing ~6 m is a few pixels of arc at 400 m: enough to
## read as "that one died" where a plain topple is invisible.
@export var fling_distance: float = 10.0
## Peak height of the death arc, metres above where he stood.
@export var fling_height: float = 6.0
## Seconds from blast to landing.
@export var fling_duration: float = 0.8
## Share of the full fling a man at the very rim of the blast still gets, so
## every kill reads, not just those at ground zero.
@export_range(0.0, 1.0) var fling_min_share: float = 0.5

@export_group("Scene wiring")
## Shown while this unit is selected on the map.
@export var highlight: Node3D
## The body that swings the weapon. Found by type if left empty.
@export var visual: SoldierVisual
## Found by type if left empty.
@export var health_bar: HealthBar3D

var health: float = 0.0
## The squad this soldier fights in, or -1 for none. Set by UnitSpawner before
## the unit enters the tree; the map selects and orders whole squads by it.
var squad_id: int = -1
## Set by TacticalMap. A plain property so the map can toggle it without this
## class needing to know the map exists.
var selected: bool = false:
	set(value):
		selected = value
		if highlight != null:
			highlight.visible = value and not is_dead()

var _destination: Vector3 = Vector3.ZERO
var _has_destination: bool = false
## The ordered route, world space. A plain move order is a one-point path, so
## there is one way of walking. _destination is always its last point.
var _path: Array[Vector3] = []
## Index into _path of the waypoint being walked to.
var _path_index: int = 0
## Where the current leg began: the previous waypoint, or where the unit stood
## when the order came. Used to tell when a waypoint has been walked past.
var _leg_start: Vector3 = Vector3.ZERO
var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))

var _target: Unit = null
var _retarget_left: float = 0.0
var _separation_left: float = 0.0
var _cooldown_left: float = 0.0
## Seconds until the blow in flight lands. Zero means no swing is in progress.
var _windup_left: float = 0.0
## Who the swing already under way is aimed at: a Unit or a TowerWard. Held
## separately from _target so a blow cannot be redirected halfway through.
var _swing_target: Node3D = null
## The enemy ward this unit marches on when it has nothing better to do.
## Refreshed on the retarget clock, so it is null on a field with no wards.
var _ward: TowerWard = null
## Set by any order that did not ask to keep advancing (the player's map).
## After such an order the unit stands where it ended up, fighting whatever
## comes within aggro_range, until the next order, instead of marching on the
## ward by itself. EnemyCommander's orders keep the default march.
var _holds_position: bool = false
## 1 on dry ground, down to wade_speed_factor in deep water. Refreshed on the
## separation clock, which is often enough for a soldier walking 10 m/s.
var _speed_factor: float = 1.0
var _terrain: ProceduralTerrain = null
var _separation: Vector3 = Vector3.ZERO
var _dead: bool = false
## Set when a ward breaks. A finished match leaves everyone standing.
var _match_over: bool = false

## Hidden from the other side right now. Cached so is_hidden() is free for the
## map and the AI, which ask about every soldier.
var _hidden: bool = false
## The unburned forest this soldier stands in, from the last check, or null.
var _cover: ForestPatch = null
## A living enemy soldier was within reveal_distance at the last check.
var _enemy_near: bool = false
## Seconds left of the reveal from attacking (or from reveal()).
var _reveal_left: float = 0.0
var _concealment_left: float = 0.0

## Ground-plane velocity of the current shove, at its start. Scaled down
## linearly by _knockback_left / knockback_duration each frame.
var _knockback: Vector3 = Vector3.ZERO
var _knockback_left: float = 0.0
## True from _die() until the end of that frame: a knock_back arriving in the
## same blast that killed him turns the topple into a fling. Later calls on a
## corpse do nothing.
var _can_fling: bool = false
## The topple-and-sink started by _die(), so a fling can replace it.
var _death_tween: Tween = null


func _ready() -> void:
	health = max_health
	add_to_group(GROUP_ALL)
	add_to_group(own_group())
	collision_layer = LAYER_FRIENDLY if team == Team.FRIENDLY else LAYER_ENEMY

	# Found by type when not wired up, so a unit scene can be reorganised
	# without breaking, and a hand-built one works with no wiring at all.
	if visual == null:
		visual = _first_child_of_type(SoldierVisual) as SoldierVisual
	if health_bar == null:
		health_bar = _first_child_of_type(HealthBar3D) as HealthBar3D

	if visual != null:
		var wanted := SoldierVisual.Weapon.BOW if role == Role.RANGED \
				else SoldierVisual.Weapon.SWORD
		# Assigning rebuilds the soldier, so only do it when it actually differs.
		if visual.weapon != wanted:
			visual.weapon = wanted
		visual.team_color = team_color()
	if health_bar != null:
		health_bar.set_ratio(1.0)
	if highlight != null:
		highlight.visible = false

	# Stagger the first search so a whole squad spawned on one frame does not
	# scan on the same frame forever after.
	_retarget_left = randf() * retarget_interval
	_separation_left = randf() * separation_interval
	# Not checked here: the spawner places the unit after adding it, so the
	# position is not final yet. The first check runs within one interval.
	_concealment_left = randf() * concealment_interval

	GameEvents.match_ended.connect(_on_match_ended)
	GameEvents.forest_burned.connect(_on_forest_burned)
	# A unit spawned after the end never heard the signal.
	if TowerWard.match_is_over(get_tree()):
		_on_match_ended(-1)


func _physics_process(delta: float) -> void:
	if _dead:
		return

	_advance_concealment(delta)

	if _match_over:
		# Still fall onto the ground and keep spacing, but take no steps of our own.
		_separation_left -= delta
		if _separation_left <= 0.0:
			_separation_left = separation_interval
			_recompute_separation()
		_apply_velocity(_separation, delta)
		return

	_cooldown_left = maxf(0.0, _cooldown_left - delta)
	_advance_swing(delta)

	_retarget_left -= delta
	if _retarget_left <= 0.0:
		_retarget_left = retarget_interval
		_acquire_target()

	_separation_left -= delta
	if _separation_left <= 0.0:
		_separation_left = separation_interval
		_recompute_separation()

	var desired := Vector3.ZERO

	if _has_destination:
		# Orders outrank instinct: walk there, but cut down anything that comes
		# into reach on the way rather than marching past it.
		_advance_waypoints()
		var to_waypoint := _flat(_path[_path_index] - global_position)
		if _path_index == _path.size() - 1 and to_waypoint.length() <= arrive_radius:
			_clear_orders()
		else:
			desired = to_waypoint.normalized() * move_speed
			_face(global_position + to_waypoint, delta)
		_strike_anything_in_reach()
	elif _has_live_target():
		var to_target := _flat(_target.global_position - global_position)
		# Stop a little inside reach, so a step backwards by the target does not
		# immediately break contact.
		var close_enough := attack_range * 0.85
		if to_target.length() > close_enough:
			desired = to_target.normalized() * move_speed
			_face(global_position + to_target, delta)
		else:
			_face(_target.global_position, delta)
			_begin_attack(_target)
	elif not _holds_position and _has_live_ward():
		# Nothing to fight and nowhere to be: go and hit the tower. Reach is
		# measured to the tower's wall, so archers stand off and swordsmen
		# stop against the stones.
		var to_ward := _flat(_ward.global_position - global_position)
		if _reach_to(_ward) > attack_range * 0.85:
			desired = to_ward.normalized() * move_speed
			_face(global_position + to_ward, delta)
		else:
			_face(_ward.global_position, delta)
			_begin_attack(_ward)

	_apply_velocity(desired + _separation, delta)


func _apply_velocity(desired: Vector3, delta: float) -> void:
	desired *= _speed_factor
	var speed_cap := move_speed * 1.25 * _speed_factor
	if desired.length() > speed_cap:
		desired = desired.normalized() * speed_cap

	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = 0.0
	velocity.x = desired.x
	velocity.z = desired.z
	# The shove rides on top of the walk, uncapped and unslowed by water, and
	# still goes through move_and_slide so terrain stops it.
	if _knockback_left > 0.0:
		var share := _knockback_left / knockback_duration
		velocity.x += _knockback.x * share
		velocity.z += _knockback.z * share
		_knockback_left = maxf(0.0, _knockback_left - delta)
	move_and_slide()


# -----------------------------------------------------------------------------
# Identity
# -----------------------------------------------------------------------------

func is_dead() -> bool:
	return _dead


func own_group() -> StringName:
	return GROUP_FRIENDLY if team == Team.FRIENDLY else GROUP_ENEMY


func enemy_group() -> StringName:
	return GROUP_ENEMY if team == Team.FRIENDLY else GROUP_FRIENDLY


func team_color() -> Color:
	# The same two colours the map draws its counters in, so a unit on the field
	# and its marker on the paper are recognisably the same man.
	return Color(0.24, 0.36, 0.62) if team == Team.FRIENDLY else Color(0.64, 0.24, 0.20)


## Chest height in world space: what arrows fly at and what a blow lands on.
func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.15


# -----------------------------------------------------------------------------
# Orders
# -----------------------------------------------------------------------------

## Called by TacticalMap. The one entry point for movement, so swapping in
## pathfinding later means changing only this class.
func command_move_to(target_position: Vector3, keep_advancing: bool = false) -> void:
	var single: Array[Vector3] = [target_position]
	command_follow_path(single, keep_advancing)


## Called by TacticalMap for a drawn path: walk through `points` in order,
## world space, ground height already sampled. The last point is the final
## destination. Replaces any order already held.
func command_follow_path(points: Array[Vector3], keep_advancing: bool = false) -> void:
	if _dead or _match_over or points.is_empty():
		return
	_holds_position = not keep_advancing
	_path = points.duplicate()
	_path_index = 0
	_leg_start = global_position
	_destination = _path[_path.size() - 1]
	_has_destination = true


## The waypoints still ahead, ending at the destination; empty with no orders.
## The map draws this for selected units.
func get_remaining_path() -> Array[Vector3]:
	var path: Array[Vector3] = []
	if _has_destination:
		for i in range(_path_index, _path.size()):
			path.append(_path[i])
	return path


func stop() -> void:
	_clear_orders()


func _clear_orders() -> void:
	_has_destination = false
	_path.clear()
	_path_index = 0


## Moves on past every intermediate waypoint already reached. A waypoint counts
## as reached inside path_pass_radius, or once the unit is beyond it along its
## leg: separation can shove a man wide of the circle, and he should carry on
## down the line rather than turn back for a point he has already passed.
## A loop, so points drawn closer together than the radius do not cost a frame
## each. The last point is never skipped here; it is arrived at.
func _advance_waypoints() -> void:
	while _path_index < _path.size() - 1:
		var waypoint := _path[_path_index]
		var to_waypoint := _flat(waypoint - global_position)
		var leg := _flat(waypoint - _leg_start)
		var passed := leg.length_squared() > 0.0001 and to_waypoint.dot(leg) <= 0.0
		if to_waypoint.length() > path_pass_radius and not passed:
			return
		_leg_start = waypoint
		_path_index += 1


func has_destination() -> bool:
	return _has_destination


func get_destination() -> Vector3:
	return _destination


# -----------------------------------------------------------------------------
# Target selection
# -----------------------------------------------------------------------------

## Nearest living enemy inside aggro_range, or null.
##
## A held target is kept while it stays inside aggro_range even if something
## closer appears, because units that re-pick every scan spin on the spot in a
## crowded melee instead of finishing anyone off.
func _acquire_target() -> void:
	if not auto_engage:
		_target = null
		_ward = null
		return
	if not _has_live_ward():
		_ward = TowerWard.target_for(self, team)
	# A held target that slips into cover is lost, like any other hidden man.
	if _has_live_target() and not _target.is_hidden() \
			and _ground_distance_to(_target) <= aggro_range:
		return

	var best: Unit = null
	var best_distance := aggro_range
	for node in get_tree().get_nodes_in_group(enemy_group()):
		var other := node as Unit
		# Hidden enemies are skipped, but anyone within reveal_distance of this
		# unit is revealed by it, so a fight at close quarters still happens.
		if other == null or other.is_dead() or other.is_hidden():
			continue
		var distance := _ground_distance_to(other)
		if distance < best_distance:
			best_distance = distance
			best = other
	_target = best


func _has_live_target() -> bool:
	if _target == null or not is_instance_valid(_target) or _target.is_dead():
		_target = null
		return false
	return true


func _has_live_ward() -> bool:
	if not Arrow.is_live_target(_ward):
		_ward = null
		return false
	return true


## Sum of the pushes from every neighbour standing too close.
##
## The falloff is 1/distance rather than linear: a linear push is far too weak
## at the range that actually matters, which is two men already overlapping.
## This way it is negligible at the edge of separation_radius and overwhelming
## when they are inside each other.
func _recompute_separation() -> void:
	_separation = Vector3.ZERO
	for node in get_tree().get_nodes_in_group(GROUP_ALL):
		var other := node as Node3D
		if other == null or other == self:
			continue
		var away := _flat(global_position - other.global_position)
		var distance := away.length()
		if distance >= separation_radius:
			continue
		if distance < 0.01:
			# Exactly co-located: shove in an arbitrary but stable direction
			# rather than dividing by zero.
			var angle := float(get_instance_id() % 628) * 0.01
			away = Vector3(cos(angle), 0.0, sin(angle))
			distance = 0.01
		# Capped, or a near-zero distance would fling a soldier off the map.
		_separation += away.normalized() * minf(separation_radius / distance - 1.0, 3.0)
	_separation *= separation_strength
	_update_wading()


## Slows the unit by how deep its feet are below the water. A soldier on a
## bridge stands above the water, so bridges need no special case.
func _update_wading() -> void:
	if _terrain == null or not is_instance_valid(_terrain):
		_terrain = ProceduralTerrain.find_in(get_tree())
		if _terrain == null:
			_speed_factor = 1.0
			return
	var depth := _terrain.water_level - global_position.y
	_speed_factor = lerpf(1.0, wade_speed_factor, clampf(depth / wade_full_depth, 0.0, 1.0))


## True while the unit is slowed by water. For the map and tests.
func is_wading() -> bool:
	return _speed_factor < 0.999


# -----------------------------------------------------------------------------
# Attacking
# -----------------------------------------------------------------------------

## Used by an ordered unit: hit what is already in reach without chasing it.
## _acquire_target has already found the nearest enemy whether the unit is under
## orders or not, so this only has to ask whether that one is close enough.
func _strike_anything_in_reach() -> void:
	if _has_live_target():
		if _ground_distance_to(_target) <= attack_range:
			_begin_attack(_target)
	# A squad ordered up to the enemy tower should not stand idle against it.
	elif _has_live_ward() and _reach_to(_ward) <= attack_range:
		_begin_attack(_ward)


## Starts a swing at a Unit or a TowerWard. The damage is applied later, by
## _advance_swing, so the blade is where the animation says it is when the blow
## lands.
func _begin_attack(at: Node3D) -> void:
	if not Arrow.is_live_target(at):
		return
	if _cooldown_left > 0.0 or _windup_left > 0.0:
		return

	_swing_target = at
	_windup_left = attack_windup
	# Revealed from the swing's start, not the blow: the attack animation
	# plays from here, and an invisible sword arm would be the only tell.
	reveal(attack_reveal_time)
	_cooldown_left = attack_cooldown
	if visual != null:
		visual.play_attack(attack_windup, attack_cooldown - attack_windup)
	attack_started.emit(at)


func _advance_swing(delta: float) -> void:
	if _windup_left <= 0.0:
		return
	_windup_left -= delta
	if _windup_left > 0.0:
		return

	_windup_left = 0.0
	var struck := _swing_target
	_swing_target = null
	if not Arrow.is_live_target(struck):
		return

	# Archers loose a real arrow at wards too, rather than applying damage at
	# the end of the windup: Arrow already flies at anything with aim_point(),
	# so the tower visibly gets shot and damage lands when the arrow does.
	if role == Role.RANGED:
		Arrow.fire(_projectile_parent(), _launch_point(), struck, attack_damage,
				arrow_speed, arrow_arc)
	# A little slack on the reach check: the target has had a whole windup to
	# take a step, and a blow that visibly connects should not whiff.
	elif _reach_to(struck) <= attack_range * 1.4:
		struck.call(&"take_damage", attack_damage)


func _launch_point() -> Vector3:
	if visual != null:
		return visual.launch_point()
	return aim_point()


## Arrows have to outlive the archer, so they are parented to a container in
## the world rather than to the unit. Falls back to the scene root.
func _projectile_parent() -> Node:
	var container := get_tree().get_first_node_in_group(&"projectile_root")
	if container != null:
		return container
	return get_tree().current_scene


# -----------------------------------------------------------------------------
# Damage
# -----------------------------------------------------------------------------

func take_damage(amount: float) -> void:
	if _dead:
		return
	amount = ShieldDome.absorb(self, amount)
	if amount <= 0.0:
		return
	health = maxf(0.0, health - amount)
	health_changed.emit(health, max_health)
	if health_bar != null:
		health_bar.set_ratio(health / max_health)
	if visual != null:
		visual.flash_hit()
	if health <= 0.0:
		_die()


## A blast at `from` shoves this soldier outward along the ground. `strength`
## is a share of knockback_distance (SpellEffects passes its falloff), so 1 is
## ground zero. On a soldier the same blast just killed, it flings the body
## instead; see _fling(). Never moves a man who was already dead.
func knock_back(from: Vector3, strength: float) -> void:
	if strength <= 0.0:
		return
	var away := _flat(global_position - from)
	if away.length_squared() < 0.0001:
		# Dead centre: any direction reads; a stable one keeps tests repeatable.
		var angle := float(get_instance_id() % 628) * 0.01
		away = Vector3(cos(angle), 0.0, sin(angle))
	away = away.normalized()
	if _dead:
		if _can_fling:
			_can_fling = false
			_fling(away, strength)
		return
	# Linear decay over the duration covers half of what the start speed would
	# cover in it, hence the 2.
	var duration := maxf(knockback_duration, 0.01)
	_knockback = away * (2.0 * knockback_distance * strength / duration)
	_knockback_left = duration


## True while a shove is still moving this soldier. For tests.
func is_knocked_back() -> bool:
	return _knockback_left > 0.0


func heal(amount: float) -> void:
	if _dead:
		return
	health = minf(max_health, health + amount)
	health_changed.emit(health, max_health)
	if health_bar != null:
		health_bar.set_ratio(health / max_health)


## Leaves the groups first, then falls over. Leaving the groups is what makes
## the unit dead as far as everything else is concerned: the AI stops targeting
## it, spells stop counting it, and the map stops drawing it, all while the body
## is still on screen going down.
func _die() -> void:
	if _dead:
		return
	_dead = true
	_clear_orders()
	_target = null
	_swing_target = null
	selected = false
	# The fall is shown: a body appearing out of the trees tells the player
	# their spell found something, and the dead hide nothing any more.
	_set_hidden(false)

	remove_from_group(GROUP_ALL)
	remove_from_group(own_group())
	# Stop stopping targeting rays and spells from the tower.
	collision_layer = 0

	if health_bar != null:
		health_bar.visible = false
	if highlight != null:
		highlight.visible = false

	died.emit(self)

	_knockback_left = 0.0
	_can_fling = true
	_end_fling_window.call_deferred()

	_death_tween = create_tween()
	_death_tween.tween_property(self, "rotation_degrees:x", -82.0, 0.5) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_sink_and_free(_death_tween, position.y)


## Sink out of sight rather than popping: a body that vanishes mid-frame reads
## as a bug, and there is no corpse art to leave behind yet.
func _sink_and_free(tween: Tween, ground_y: float) -> void:
	tween.tween_interval(1.4)
	tween.tween_property(self, "position:y", ground_y - 1.6, 0.8) \
			.set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)


func _end_fling_window() -> void:
	_can_fling = false


## The body of a soldier killed by a blast flies up and out in an arc,
## tumbling, lands, then sinks and is freed like any corpse. Visual only: the
## unit is already out of every group with no collision layer, and
## _physics_process ignores the dead, so the tween owns the body outright.
func _fling(away: Vector3, strength: float) -> void:
	if _death_tween != null and _death_tween.is_valid():
		_death_tween.kill()
	var share := lerpf(fling_min_share, 1.0, clampf(strength, 0.0, 1.0))
	var start := global_position
	var end := start + away * fling_distance * share
	end.y = _landing_height(start, end)
	var peak := fling_height * share
	# Face away from the blast and pitch forward a full turn plus the usual
	# topple, so he tumbles head over heels outward and lands face down.
	rotation.y = atan2(-away.x, -away.z)
	_death_tween = create_tween()
	_death_tween.tween_method(_fling_step.bind(start, end, peak), 0.0, 1.0,
			maxf(fling_duration, 0.05))
	_death_tween.parallel().tween_property(self, "rotation_degrees:x", -82.0 - 360.0,
			maxf(fling_duration, 0.05))
	_sink_and_free(_death_tween, end.y)


## Straight line out plus a parabola up: 4h·t(1-t) peaks at h halfway.
func _fling_step(t: float, start: Vector3, end: Vector3, peak: float) -> void:
	var at := start.lerp(end, t)
	at.y += 4.0 * peak * t * (1.0 - t)
	global_position = at


## Where a flung body comes down. On the terrain, the terrain under the
## landing point, so a man thrown downhill does not hang in the air; anywhere
## else (a bridge, a test with no terrain) the height he stood at.
func _landing_height(start: Vector3, end: Vector3) -> float:
	var terrain := ProceduralTerrain.find_in(get_tree())
	if terrain == null:
		return start.y
	if absf(terrain.height_at(start.x, start.z) - start.y) > 0.5:
		return start.y
	return terrain.height_at(end.x, end.z)


# -----------------------------------------------------------------------------
# Concealment (Milestone 2b)
# -----------------------------------------------------------------------------

## True while the other side cannot see this soldier: inside an unburned
## ForestPatch, no living enemy soldier within reveal_distance, and not
## revealed by an attack. Every "who can see him" check goes through here.
func is_hidden() -> bool:
	return _hidden


## Shows this soldier for at least `seconds`, even inside a forest. A longer
## reveal already running is not shortened.
func reveal(seconds: float) -> void:
	_reveal_left = maxf(_reveal_left, seconds)
	_apply_concealment()


func _advance_concealment(delta: float) -> void:
	if _reveal_left > 0.0:
		_reveal_left = maxf(0.0, _reveal_left - delta)
	_concealment_left -= delta
	if _concealment_left <= 0.0:
		_concealment_left = concealment_interval
		_scan_concealment()
	# Cheap, so every frame: an attack reveal ends on the frame it runs out.
	_apply_concealment()


## Which forest covers this soldier, and whether an enemy is close enough to
## see into it. The enemy scan only runs for a soldier in cover, which on most
## frames is nobody.
func _scan_concealment() -> void:
	_cover = ForestPatch.cover_at(get_tree(), global_position)
	_enemy_near = false
	if _cover == null:
		return
	var reach_squared := reveal_distance * reveal_distance
	for node in get_tree().get_nodes_in_group(enemy_group()):
		var other := node as Unit
		if other == null or other.is_dead():
			continue
		if _flat(other.global_position - global_position).length_squared() <= reach_squared:
			_enemy_near = true
			return


func _apply_concealment() -> void:
	var covered := _cover != null and is_instance_valid(_cover) and not _cover.is_burned
	_set_hidden(not _dead and covered and not _enemy_near and _reveal_left <= 0.0)


## The one place _hidden changes, so the signal fires exactly on a flip.
## Only the enemy's soldiers vanish from the 3D view: the player always sees
## their own. Toggling the whole unit hides the body, health bar and highlight
## together without touching the health bar's own show-when-hurt logic.
func _set_hidden(hidden: bool) -> void:
	if hidden == _hidden:
		return
	_hidden = hidden
	if team == Team.ENEMY:
		visible = not hidden
	GameEvents.unit_concealment_changed.emit(self, hidden)


## A burn takes the cover away at once, not at the next check, so the reveal
## lands with the Fireball. Rescanning (rather than just dropping cover) keeps a
## soldier hidden if he also stands in a second, unburned patch.
func _on_forest_burned(forest: Node3D) -> void:
	if _dead or forest != _cover:
		return
	_scan_concealment()
	_apply_concealment()


# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

## Distance ignoring height. Two men on a slope are in reach of each other even
## though their feet are a metre apart vertically.
func _ground_distance_to(other: Node3D) -> float:
	return _flat(other.global_position - global_position).length()


## Ground distance to the near edge of what is being attacked: a man's centre,
## or a tower's wall.
func _reach_to(other: Node3D) -> float:
	var distance := _ground_distance_to(other)
	if other is TowerWard:
		distance -= (other as TowerWard).radius
	return maxf(distance, 0.0)


## Stops everything for good: no more orders, no more fighting. A swing already
## in the air is dropped too, so no blow lands after the result is announced.
func _on_match_ended(_winner: int) -> void:
	_match_over = true
	_clear_orders()
	_target = null
	_ward = null
	_swing_target = null
	_windup_left = 0.0


func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v


## Turns towards a point at turn_speed. In Godot -Z is a node's forward, which
## is what look_at points, so this is a rate-limited look_at.
func _face(at: Vector3, delta: float) -> void:
	var to_target := _flat(at - global_position)
	if to_target.length_squared() < 0.0001:
		return
	var wanted := atan2(-to_target.x, -to_target.z)
	rotation.y = _rotate_towards(rotation.y, wanted, deg_to_rad(turn_speed) * delta)


func _rotate_towards(from: float, to: float, max_step: float) -> float:
	var difference := wrapf(to - from, -PI, PI)
	return from + clampf(difference, -max_step, max_step)


func _first_child_of_type(type: Variant) -> Node:
	for child in get_children():
		if is_instance_of(child, type):
			return child
	return null
