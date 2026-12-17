class_name CaptureTower
extends Node3D
## A neutral 60 m tower that soldiers take by standing around its foot, and
## that the wizard can teleport to once their side holds it (Milestone 2a).
##
## HOW A CAPTURE RUNS (rules and defaults are in docs/DESIGN.md, Milestone 2a)
##   Progress is one number, `capture_amount` (0..1), always measured toward
##   `capture_team`. A held tower rests at capture_team = owner_team, amount 1.
##   - One team alone in the circle: if the progress is theirs (or nobody's),
##     it fills; at 1 they own the tower. If it belongs to the other team, it
##     drains first; at 0 the tower drops to NEUTRAL and the progress becomes
##     theirs. So flipping an enemy tower always passes through neutral, and
##     tower_owner_changed fires once for each step.
##   - Both teams in the circle: nothing moves.
##   - Nobody in the circle: progress drifts back to the holder, or down to
##     empty on a neutral tower, over `decay_time`.
##   After match_ended nothing moves at all.
##
## The tower has no collider on purpose. Units walk in straight lines and have
## no pathfinding, so a solid shaft in the middle of the circle would snag
## every squad sent to capture it. The parapet floor is never stood on by
## physics either: the player node is placed, not simulated.
##
## Placeholder geometry is built in code, like the home towers in Main.tscn. A
## real model needs only to sit under this node with its parapet floor at
## `tower_height`; the ring and flag are separate and can stay.

## Owner value for "nobody". Matches the -1 the GameEvents signals use.
const NEUTRAL: int = -1
## Group the map and PlayerController find towers by.
const GROUP: StringName = &"capture_towers"

## Where the player node stands relative to the parapet, copied from the home
## tower in Main.tscn: Player sits at (0, 62.2, -3.6) of TowerRig, whose
## parapet floor is at 60. 2.2 m above the floor, 3.6 m off the axis toward
## the enemy, so the arrival view matches the view from home exactly.
const STAND_ABOVE_FLOOR: float = 2.2
const STAND_OFF_AXIS: float = 3.6

## Neutral grey for ring and flag.
const NEUTRAL_COLOR := Color(0.62, 0.62, 0.60)

@export_group("Identity")
## Name shown on the map and in messages ("Centre", "West", ...). Falls back
## to the node name when empty.
@export var display_name: String = ""
## Who holds the tower when the match starts. NEUTRAL (-1) or a Unit.Team.
@export var starting_owner: int = NEUTRAL

@export_group("Capture")
## Radius of the capture circle in metres, measured flat on XZ from the axis.
## 25 m: wide enough for a 3-man squad plus a fight, well inside the 40 m pad.
@export var capture_radius: float = 25.0
## Seconds for ONE soldier to fill an empty tower. A squad is faster.
@export var capture_time: float = 15.0
## Speed added per soldier beyond the first, as a fraction of the base rate.
## 0.5 makes a 3-man squad exactly twice as fast (7.5 s).
@export var extra_unit_speedup: float = 0.5
## Cap on the speed multiplier, so a blob of ten is no faster than a squad.
@export var max_speedup: float = 2.0
## Seconds for a full bar to drift back when nobody stands in the circle.
@export var decay_time: float = 30.0

@export_group("Placement")
## World point the player faces on arrival: the enemy's home tower by default.
@export var look_target: Vector3 = Vector3(0, 0, -200)
## Height of the parapet floor above this node's origin. 60 m like home.
@export var tower_height: float = 60.0

@export_group("Look")
## How far the shaft continues below the origin, so it never floats where the
## ground under the pad is a little lower than the origin.
@export var shaft_sink: float = 4.0
## Height of the flagpole above the parapet floor. 14 m puts the flag clearly
## above the merlons from the other home tower 400 m away.
@export var pole_height: float = 14.0
## Flag size in metres (width, height). Measured readable at 400 m against the
## default 70 degree camera.
@export var flag_size: Vector2 = Vector2(7.0, 4.5)

## Current holder: NEUTRAL or a Unit.Team value.
var owner_team: int = NEUTRAL
## Team the progress belongs to, or NEUTRAL when it is empty. Equals
## owner_team on a held tower at rest.
var capture_team: int = NEUTRAL
## Progress 0..1 toward capture_team.
var capture_amount: float = 0.0

var _stopped: bool = false
var _ring_material: StandardMaterial3D
var _flag_material: StandardMaterial3D
var _flag: MeshInstance3D


func _ready() -> void:
	add_to_group(GROUP)
	if display_name.is_empty():
		display_name = String(name)
	owner_team = starting_owner
	capture_team = starting_owner
	capture_amount = 0.0 if starting_owner == NEUTRAL else 1.0
	_build_visuals()
	_refresh_visuals()
	GameEvents.match_ended.connect(_on_match_ended)


func _physics_process(delta: float) -> void:
	advance(delta)


## Steps the capture rules by `delta` seconds. Called every physics frame;
## public so tests can drive time with fixed steps.
func advance(delta: float) -> void:
	if _stopped or delta <= 0.0 or not is_inside_tree():
		return
	var friendly := units_inside(Unit.Team.FRIENDLY)
	var enemy := units_inside(Unit.Team.ENEMY)

	var before_team := capture_team
	var before_amount := capture_amount

	if friendly > 0 and enemy > 0:
		return  # Contested: frozen.
	elif friendly > 0:
		_push(Unit.Team.FRIENDLY, _rate(friendly) * delta)
	elif enemy > 0:
		_push(Unit.Team.ENEMY, _rate(enemy) * delta)
	else:
		_decay(delta)

	if capture_team != before_team or capture_amount != before_amount:
		_refresh_visuals()


## Living soldiers of `team` inside the capture circle, by flat distance.
func units_inside(team: int) -> int:
	var group := Unit.GROUP_FRIENDLY if team == Unit.Team.FRIENDLY else Unit.GROUP_ENEMY
	var centre := Vector2(global_position.x, global_position.z)
	var r2 := capture_radius * capture_radius
	var count := 0
	for node in get_tree().get_nodes_in_group(group):
		var unit := node as Unit
		if unit == null or unit.is_dead():
			continue
		var p := unit.global_position
		if centre.distance_squared_to(Vector2(p.x, p.z)) <= r2:
			count += 1
	return count


## The global transform the player node takes on arrival: 2.2 m above the
## parapet floor, 3.6 m off the axis toward look_target, facing it (-Z).
func stand_transform() -> Transform3D:
	var origin := global_position
	var flat := Vector3(look_target.x - origin.x, 0.0, look_target.z - origin.z)
	var forward := Vector3.FORWARD if flat.length_squared() < 0.0001 else flat.normalized()
	var facing := Basis.looking_at(forward, Vector3.UP)
	var spot := origin + Vector3(0.0, tower_height + STAND_ABOVE_FLOOR, 0.0) \
			+ forward * STAND_OFF_AXIS
	return Transform3D(facing, spot)


## Colour for an owner value: neutral grey or the team colour. The two team
## colours are the ones Unit.team_color() returns (kept in step by hand: that
## one is an instance method on a unit).
static func color_for(team: int) -> Color:
	match team:
		0:
			return Color(0.24, 0.36, 0.62)
		1:
			return Color(0.64, 0.24, 0.20)
	return NEUTRAL_COLOR


# --- Rules -------------------------------------------------------------------

## Progress per second for `count` soldiers.
func _rate(count: int) -> float:
	var speed := minf(1.0 + extra_unit_speedup * float(count - 1), max_speedup)
	return speed / maxf(capture_time, 0.001)


## Moves progress `step` toward `team`, draining the other side's first.
func _push(team: int, step: float) -> void:
	if capture_team != team and capture_team != NEUTRAL:
		capture_amount -= step
		if capture_amount > 0.0:
			return
		# Drained. If the other side held it, the tower is now nobody's.
		step = -capture_amount
		if owner_team != NEUTRAL:
			_set_owner(NEUTRAL)
		capture_amount = 0.0
		capture_team = NEUTRAL
		if step <= 0.0:
			return
	capture_team = team
	capture_amount = minf(capture_amount + step, 1.0)
	if capture_amount >= 1.0 and owner_team != team:
		_set_owner(team)


## Nobody in the circle: drift back to the holder, or to empty.
func _decay(delta: float) -> void:
	var step := delta / maxf(decay_time, 0.001)
	if owner_team != NEUTRAL:
		# A held tower's progress is always the holder's (draining to 0 makes
		# it neutral), so this only refills a half-drained bar.
		capture_amount = minf(capture_amount + step, 1.0)
	elif capture_amount > 0.0:
		capture_amount = maxf(capture_amount - step, 0.0)
		if capture_amount <= 0.0:
			capture_team = NEUTRAL


func _set_owner(new_owner: int) -> void:
	var previous := owner_team
	owner_team = new_owner
	_refresh_visuals()
	GameEvents.tower_owner_changed.emit(self, new_owner, previous)


func _on_match_ended(_winner: int) -> void:
	_stopped = true


# --- Placeholder visuals -----------------------------------------------------

func _build_visuals() -> void:
	var stone := StandardMaterial3D.new()
	# Same stone as the home towers' Material_stone in Main.tscn.
	stone.albedo_color = Color(0.6, 0.56, 0.48)
	stone.roughness = 0.93

	var shaft_mesh := CylinderMesh.new()
	# Slimmer than the home towers (5.4 / 6.8) and without their foundation
	# and turrets, so a capture tower never reads as a main base.
	shaft_mesh.top_radius = 4.2
	shaft_mesh.bottom_radius = 5.2
	shaft_mesh.height = tower_height + shaft_sink
	shaft_mesh.radial_segments = 24
	shaft_mesh.material = stone
	var shaft := MeshInstance3D.new()
	shaft.name = "TowerShaft"
	shaft.mesh = shaft_mesh
	shaft.position.y = (tower_height - shaft_sink) * 0.5
	add_child(shaft)

	var parapet := TowerParapet.new()
	parapet.name = "Parapet"
	parapet.wall_height = 0.85
	parapet.stone_color = Color(0.6, 0.55, 0.47)
	parapet.position.y = tower_height
	add_child(parapet)

	# Ground ring. Unshaded so the colour reads the same in shadow and from
	# the far tower. The pads under towers are flat at y = 0, so a ring just
	# above the origin never sinks into the ground.
	_ring_material = StandardMaterial3D.new()
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = capture_radius - 0.4
	ring_mesh.outer_radius = capture_radius + 0.4
	ring_mesh.rings = 96
	ring_mesh.ring_segments = 4
	ring_mesh.material = _ring_material
	var ring := MeshInstance3D.new()
	ring.name = "CaptureRing"
	ring.mesh = ring_mesh
	ring.position.y = 0.1
	ring.scale = Vector3(1.0, 0.3, 1.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.18
	pole_mesh.bottom_radius = 0.25
	pole_mesh.height = pole_height
	pole_mesh.radial_segments = 8
	pole_mesh.material = stone
	var pole := MeshInstance3D.new()
	pole.name = "FlagPole"
	pole.mesh = pole_mesh
	pole.position.y = tower_height + pole_height * 0.5
	add_child(pole)

	# The flag is the progress bar: it hangs at the foot of the pole when the
	# tower is empty and climbs to the top as capture_amount reaches 1, in the
	# colour of whoever the progress belongs to. Draining an enemy tower lowers
	# their flag; then yours goes up. Readable from the home tower.
	_flag_material = StandardMaterial3D.new()
	_flag_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flag_material.emission_enabled = true
	_flag_material.emission_energy_multiplier = 0.35
	var flag_mesh := QuadMesh.new()
	flag_mesh.size = flag_size
	flag_mesh.material = _flag_material
	_flag = MeshInstance3D.new()
	_flag.name = "Flag"
	_flag.mesh = flag_mesh
	add_child(_flag)


func _refresh_visuals() -> void:
	if _ring_material == null:
		return
	_ring_material.albedo_color = color_for(owner_team)
	var flag_color := color_for(capture_team)
	_flag_material.albedo_color = flag_color
	_flag_material.emission = flag_color

	# Bottom of travel clears the merlons; top puts the flag's top at the tip.
	var low := tower_height + 1.5 + flag_size.y * 0.5
	var high := tower_height + pole_height - flag_size.y * 0.5
	_flag.position = Vector3(flag_size.x * 0.5 + 0.25, lerpf(low, high, capture_amount), 0.0)
