class_name FireballProjectile
extends Node3D
## A Fireball in flight, from the caster's tower top to the point it was aimed
## at. Built in code, like Arrow, so it runs before any art exists: a bloom-ready
## core, spinning flame ribbons, a tapering trail and sparks (FireballVisual).
##
## It carries no damage of its own. Whoever launches it passes `on_arrive`, and
## that callable is what applies the blast, at the moment the ball lands. This
## keeps the damage rules in one place (SpellEffects) and lets EnemyWizard use
## the same ball purely as a visual, timed to land with its telegraph.
##
## WHY PARAMETRIC, NOT A PHYSICS BODY
##   Same reason as Arrow: the ball crosses up to ~600 m in two seconds, far too
##   fast for a RigidBody3D to be reliable against a 1 km trimesh. The flight is
##   a fixed curve from origin to target, so it always lands exactly where the
##   player aimed and exactly when the timing says.
##
## A real model replaces _build_visual(); it must keep a node that follows the
## curve and a trail that can stop emitting at arrival.

## Ground speed used to size the flight time. 300 m/s puts a shot across the
## whole 400 m mid-field at about 1.3 s and a tower-to-tower lob (~1.2 km) at
## the 2.5 s cap: long enough to see it coming, short enough that the cast
## still feels like a cast and not a mortar.
const SPEED: float = 300.0
## Bounds on the flight, in seconds. The floor keeps a point-blank cast visible
## for more than a few frames; the ceiling keeps long shots snappy.
const MIN_FLIGHT: float = 1.2
const MAX_FLIGHT: float = 2.5
## The arc's peak above the straight line, as a fraction of the distance, and
## its clamp. A gentle lob reads as "thrown" without hiding behind the camera.
const ARC_PER_METRE: float = 0.08
const MIN_ARC: float = 3.0
const MAX_ARC: float = 45.0
## Every ball in flight is in this group, so tests and debug tools can find it.
const GROUP: StringName = &"fireball_projectiles"

## Fired once, on arrival, with the landing point. May be empty.
var on_arrive: Callable
var colour: Color = Color(1.0, 0.45, 0.1)

var _origin: Vector3 = Vector3.ZERO
var _target: Vector3 = Vector3.ZERO
var _arc: float = MIN_ARC
var _flight_time: float = MIN_FLIGHT
var _elapsed: float = 0.0
var _landed: bool = false
var _body: Node3D
var _trail: CPUParticles3D


## Seconds a ball takes to cover `distance` metres.
static func flight_time_for(distance: float) -> float:
	return clampf(distance / SPEED, MIN_FLIGHT, MAX_FLIGHT)


## Creates a ball already in flight. `flight_time` below zero means "work it out
## from the distance". `parent` should be long-lived: a node freed mid-flight
## takes the ball, and its pending blast, with it.
static func launch(parent: Node, from: Vector3, to: Vector3, tint: Color,
		arrive: Callable = Callable(), flight_time: float = -1.0) -> FireballProjectile:
	if parent == null:
		return null
	var ball := FireballProjectile.new()
	ball.name = "Fireball"
	ball.colour = tint
	ball.on_arrive = arrive
	ball._origin = from
	ball._target = to
	var distance := from.distance_to(to)
	ball._flight_time = flight_time if flight_time > 0.0 else flight_time_for(distance)
	ball._arc = clampf(distance * ARC_PER_METRE, MIN_ARC, MAX_ARC)
	parent.add_child(ball)
	ball.global_position = from
	return ball


func _ready() -> void:
	add_to_group(GROUP)
	_build_visual()


func _process(delta: float) -> void:
	if _landed:
		return
	_elapsed += delta
	var t := clampf(_elapsed / _flight_time, 0.0, 1.0)
	global_position = point_at(t)
	if t >= 1.0:
		_land()


## Straight line from origin to target, lifted by a parabola that is zero at
## both ends and `_arc` high in the middle.
func point_at(t: float) -> Vector3:
	var p := _origin.lerp(_target, t)
	p.y += _arc * 4.0 * t * (1.0 - t)
	return p


func flight_time() -> float:
	return _flight_time


func has_landed() -> bool:
	return _landed


## Ends the flight without the blast, e.g. when the match ends mid-air.
func fizzle() -> void:
	if _landed:
		return
	_landed = true
	_finish()


func _land() -> void:
	_landed = true
	global_position = _target
	if on_arrive.is_valid():
		on_arrive.call(_target)
	_finish()


## Hides the ball at once but lets the trail's last puffs fade out in place,
## so the smoke does not vanish the instant the flash appears.
func _finish() -> void:
	remove_from_group(GROUP)
	if _body != null:
		_body.visible = false
	if _trail == null:
		queue_free()
		return
	_trail.emitting = false
	get_tree().create_timer(_trail.lifetime).timeout.connect(queue_free)


## The look lives in FireballVisual (art-owned). This keeps the two handles the
## flight code needs: `_body` is hidden on arrival, `_trail` (the sparks) sets
## how long the node lingers.
func _build_visual() -> void:
	var visual := FireballVisual.new()
	visual.name = "Visual"
	visual.colour = colour
	add_child(visual)
	_body = visual.body
	_trail = visual.embers
