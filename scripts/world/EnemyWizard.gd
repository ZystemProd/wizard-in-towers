class_name EnemyWizard
extends Node3D
## The rival on the far tower, at its most basic: every few seconds it picks
## the spot where a Fireball would catch the most of the player's soldiers,
## marks it on the ground, and a moment later the Fireball lands there.
##
## The point is fixed when the marker appears. That delay is the player's
## window to answer: raise a Shield over it, or order the squad out. This is
## pillar 3 ("every spell has an answer") in its smallest form.
##
## It only announces. GameEvents.enemy_spell_cast is what SpellEffects turns
## into a flash and damage, the same way the player's own casts work, so this
## node never touches a unit.
##
## The Fireball is also seen in flight: a FireballProjectile leaves the top of
## this tower so that it lands exactly when the telegraph runs out. The ball is
## only a visual; the damage still waits for enemy_spell_cast, so the player's
## window to answer is `telegraph_delay` whatever the flight time.

## Seconds from one telegraph to the next.
@export var cast_interval: float = 8.0
## Seconds between the marker appearing and the Fireball landing. Two seconds
## is enough to draw a circle and click if the player reacts at once, and not
## enough if they hesitate.
@export var telegraph_delay: float = 2.0
## Seconds before the first cast, so the opening charge happens before the
## sky starts falling.
@export var first_cast_delay: float = 6.0
## Turn off to keep the wizard quiet while testing something else.
@export var active: bool = true

@export_group("Mana")
## The pool each Fireball is paid from (Milestone 3: the enemy mirrors the
## player's mana, 25 a Fireball, the player's own cost). Unset means free
## casts, the behaviour before Milestone 3.
@export var mana_pool: ManaPool
## Seconds to wait before looking again when the pool cannot pay for a cast.
## Short, so a cast held for mana goes out about when the mana arrives rather
## than a whole cast_interval later.
@export var mana_retry_interval: float = 0.5

## Height of the wizard's hand above this node, which sits at the foot of the
## tower rig: the parapet is 60 m up the rig, plus about 2 m to the hand.
@export var launch_height: float = 62.0

@export_group("Marker")
@export var marker_colour: Color = Color(0.85, 0.12, 0.08)
## Lift above the target point, so the disc is not hidden inside the terrain.
@export var marker_lift: float = 0.15

var _spell: SpellData
var _until_cast: float = 0.0
## Seconds until the telegraphed spell lands. Zero or less means none pending.
var _pending_left: float = 0.0
var _pending_point: Vector3 = Vector3.ZERO
var _marker: Node3D = null
## Seconds until the ball leaves the tower. Below zero means already launched
## or nothing pending.
var _launch_in: float = -1.0
var _ball: FireballProjectile = null
var _match_over: bool = false


func _ready() -> void:
	_spell = SpellLibrary.get_by_id(SpellLibrary.FIREBALL)
	_until_cast = first_cast_delay
	GameEvents.match_ended.connect(_on_match_ended)
	# Ask summoning to leave one Fireball in the pool for us.
	if mana_pool != null and _spell != null:
		mana_pool.reserved = maxf(mana_pool.reserved, _spell.mana_cost)


func _process(delta: float) -> void:
	if _match_over or not active or _spell == null:
		return

	if _pending_left > 0.0:
		if _launch_in >= 0.0:
			_launch_in -= delta
			if _launch_in <= 0.0:
				_launch_ball()
		_pending_left -= delta
		if _pending_left <= 0.0:
			_land()

	_until_cast -= delta
	if _until_cast <= 0.0:
		_until_cast = cast_interval
		if not _telegraph():
			_until_cast = mana_retry_interval


## Picks the target, pays and announces it. Does nothing on an empty field,
## so the first soldier to appear is not met by a fireball already in the air.
## Returns false only when the cast was held for lack of mana, so the caller
## retries soon instead of skipping a whole interval.
func _telegraph() -> bool:
	if _pending_left > 0.0:
		return true
	# Soldiers hidden in a forest cannot be seen from the far tower. If every
	# one is hidden the wizard holds this cast and looks again next interval.
	var targets := get_tree().get_nodes_in_group(Unit.GROUP_FRIENDLY).filter(
			func(node: Node) -> bool: return node is Unit and not (node as Unit).is_hidden())
	if targets.is_empty():
		return true
	if mana_pool != null and not mana_pool.spend(_spell.mana_cost):
		return false
	_pending_point = best_target_point(targets, _spell.effect_radius)
	_pending_left = telegraph_delay
	_show_marker(_pending_point, _spell.effect_radius)
	# Launch late enough that the ball's natural flight ends with the
	# telegraph. If the flight is longer than the telegraph, it leaves now and
	# is sped up to fit.
	var flight := FireballProjectile.flight_time_for(
			launch_point().distance_to(_pending_point))
	_launch_in = maxf(telegraph_delay - flight, 0.0)
	if _launch_in <= 0.0:
		_launch_ball()
	GameEvents.enemy_spell_telegraphed.emit(_spell, _pending_point, telegraph_delay)
	return true


## Where the ball leaves from: the top of this tower.
func launch_point() -> Vector3:
	return global_position + Vector3.UP * launch_height


func _launch_ball() -> void:
	_launch_in = -1.0
	# Flies for exactly what is left of the telegraph, so arrival and
	# enemy_spell_cast fall on the same frame.
	_ball = FireballProjectile.launch(self, launch_point(), _pending_point,
			_spell.color, Callable(), maxf(_pending_left, 0.05))


func _land() -> void:
	_pending_left = 0.0
	_launch_in = -1.0
	_clear_marker()
	# The ball's own clock may be a frame behind or ahead of ours; the damage
	# is what matters, so end the visual here.
	if _ball != null and is_instance_valid(_ball):
		_ball.fizzle()
	_ball = null
	GameEvents.enemy_spell_cast.emit(_spell, _pending_point)


## The point inside `units` where a blast of `radius` covers the most of them.
## Hidden soldiers are not counted: the wizard cannot aim at what it cannot see.
##
## Candidates are each unit's own position and the centre of the units around
## it, which finds the middle of a cluster without a search grid. Distance is
## the same straight-line metric SpellEffects uses to apply the damage, so what
## is counted here is what gets hit.
static func best_target_point(units: Array, radius: float) -> Vector3:
	var positions: Array[Vector3] = []
	for node in units:
		var unit := node as Unit
		if unit != null and not unit.is_dead() and not unit.is_hidden():
			positions.append(unit.global_position)
	if positions.is_empty():
		return Vector3.ZERO

	var best := positions[0]
	var best_hits := -1
	for centre in positions:
		var neighbours := Vector3.ZERO
		var near := 0
		for other in positions:
			if other.distance_to(centre) <= radius:
				neighbours += other
				near += 1
		for candidate in [centre, neighbours / float(near)]:
			var hits := _count_within(positions, candidate, radius)
			if hits > best_hits:
				best_hits = hits
				best = candidate
	return best


static func _count_within(positions: Array[Vector3], centre: Vector3, radius: float) -> int:
	var hits := 0
	for p in positions:
		if p.distance_to(centre) <= radius:
			hits += 1
	return hits


func _on_match_ended(_winner: int) -> void:
	_match_over = true
	_pending_left = 0.0
	_launch_in = -1.0
	_clear_marker()
	if _ball != null and is_instance_valid(_ball):
		_ball.fizzle()
	_ball = null


## Placeholder: a flat red disc the size of the blast that pulses until the
## spell lands. Art can replace this with a decal and a charging effect.
func _show_marker(at: Vector3, radius: float) -> void:
	_clear_marker()

	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.05
	mesh.radial_segments = 32
	mesh.rings = 0

	var material := StandardMaterial3D.new()
	material.albedo_color = Color(marker_colour, 0.25)
	material.emission_enabled = true
	material.emission = marker_colour
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Drawn over the terrain and the soldiers standing in it: the warning must
	# be visible on uneven ground and under a crowd.
	material.no_depth_test = true
	mesh.material = material

	var instance := MeshInstance3D.new()
	instance.name = "TelegraphMarker"
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	instance.global_position = at + Vector3.UP * marker_lift
	_marker = instance

	# A pulse, because a static disc on a busy field reads as scenery.
	var pulse := instance.create_tween().set_loops()
	pulse.tween_property(material, "albedo_color:a", 0.55, 0.25)
	pulse.tween_property(material, "albedo_color:a", 0.2, 0.25)


func _clear_marker() -> void:
	if _marker != null and is_instance_valid(_marker):
		_marker.queue_free()
	_marker = null
