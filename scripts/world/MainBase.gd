class_name MainBase
extends Node3D
## Dresses a home tower so it reads as the main base, not just another tower:
## a wide stepped foundation, four buttress turrets, and a large banner of the
## owner's colour hanging down the shaft. Capture towers get none of this, so
## the three kinds of tower are told apart by silhouette from 400 m away.
##
## Placeholder geometry built in code, like TowerParapet. Put it on the tower
## rig (the node whose origin is the foot of the shaft). A real model replaces
## this node wholesale.

## Whose base this is: a Unit.Team value. Sets the banner colour.
@export var team: int = 0
## Radius of the stepped foundation, metres.
@export var foundation_radius: float = 16.0
## Height of the foundation's two steps, metres.
@export var foundation_height: float = 9.0
## Radius of the ring the four buttress turrets stand on.
@export var turret_ring_radius: float = 11.0
## Height of the turrets. Their roofs stay well below the parapet.
@export var turret_height: float = 32.0
## Banner size in metres (width, height), hung on the side facing the field.
@export var banner_size: Vector2 = Vector2(11.0, 40.0)
## Which way the banner faces, as a world direction on the ground plane.
## Defaults to the field for the enemy base and away from it for the
## player's own, so it never hangs in front of the player's camera.
@export var banner_facing: Vector3 = Vector3.ZERO

const STONE := Color(0.5, 0.47, 0.42)
const STONE_DARK := Color(0.4, 0.37, 0.34)


func _ready() -> void:
	_build()


func _build() -> void:
	for step in 2:
		var radius := foundation_radius * (1.0 - 0.28 * step)
		var height := foundation_height * (1.0 - 0.45 * step)
		_cylinder("Foundation%d" % step, radius, radius * 1.06, height,
				Vector3(0, height * 0.5 + step * foundation_height * 0.55 - 0.5, 0), STONE_DARK)

	for i in 4:
		var angle := TAU * float(i) / 4.0 + PI * 0.25
		var at := Vector3(cos(angle), 0.0, sin(angle)) * turret_ring_radius
		_cylinder("Turret%d" % i, 2.6, 3.2, turret_height,
				at + Vector3(0, turret_height * 0.5 - 0.5, 0), STONE)
		# A pointed roof in the team colour: the strongest cue at distance.
		var roof := CylinderMesh.new()
		roof.top_radius = 0.0
		roof.bottom_radius = 3.6
		roof.height = 6.0
		roof.radial_segments = 12
		roof.material = _flat(CaptureTower.color_for(team))
		var roof_node := MeshInstance3D.new()
		roof_node.name = "Roof%d" % i
		roof_node.mesh = roof
		roof_node.position = at + Vector3(0, turret_height + 2.5, 0)
		add_child(roof_node)

	_build_banner()


func _build_banner() -> void:
	var facing := banner_facing
	if facing == Vector3.ZERO:
		# Toward the middle of the field: z = 0 from wherever this rig stands.
		facing = Vector3(0, 0, -signf(global_position.z))
		# The player's own banner goes on the far side of the tower: on the
		# field side it hangs 3.6 m in front of the wizard's camera and fills the
		# whole view with a blue wall (seen in the first playtest of the base).
		# The enemy's still faces the field, so the player sees it across it.
		if team == Unit.Team.FRIENDLY:
			facing = -facing
	facing.y = 0.0
	facing = facing.normalized()

	var mat := StandardMaterial3D.new()
	mat.albedo_color = CaptureTower.color_for(team)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 0.3
	var quad := QuadMesh.new()
	quad.size = banner_size
	quad.material = mat
	var banner := MeshInstance3D.new()
	banner.name = "Banner"
	banner.mesh = quad
	# Hung just proud of the shaft (radius up to 6.8 m at its foot), above the
	# turrets so it is not hidden behind them.
	banner.position = facing * 7.2 + Vector3(0, turret_height + 6.0 + banner_size.y * 0.5, 0)
	# A QuadMesh faces +Z; turn it to face outward along `facing`.
	banner.rotation.y = atan2(facing.x, facing.z)
	banner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(banner)


func _cylinder(node_name: String, top: float, bottom: float, height: float,
		at: Vector3, colour: Color) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 24
	mesh.material = _flat(colour)
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.position = at
	add_child(node)


func _flat(colour: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 0.93
	return mat
