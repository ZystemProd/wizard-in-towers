class_name TowerParapet
extends Node3D
## Builds a crenellated tower top: a stone floor with a ring of merlons and
## gaps around it. Placeholder for the Blender parapet model.
##
## It exists because the tower top is the single most visible piece of geometry
## in the game — it frames the bottom of every shot — and a bare cylinder makes
## the composition impossible to judge against the concept art.
##
## The node's origin sits at the FLOOR SURFACE, so the player's eye height is
## simply a positive Y offset from here and stays correct if the wall changes.

@export_group("Shape")
## Outer radius of the tower top, in metres.
@export var radius: float = 5.4
## How thick the floor slab is. Only its top face is ever seen from up here.
@export var floor_thickness: float = 0.5
## Height of a merlon (the tall blocks) above the floor.
@export var wall_height: float = 1.05
## How deep the wall blocks are, measured radially.
@export var wall_thickness: float = 0.45
## Blocks around the ring. Half become merlons, half become the gaps between
## them, so keep it even.
@export var segments: int = 24
## Height of the low blocks between merlons, as a fraction of `wall_height`.
@export_range(0.0, 1.0, 0.01) var crenel_ratio: float = 0.34

@export_group("Look")
@export var stone_color: Color = Color(0.52, 0.49, 0.46)
@export var stone_roughness: float = 0.92
## Alternate blocks are tinted very slightly, so the ring reads as courses of
## separate stones rather than one extruded band.
@export_range(0.0, 0.3, 0.01) var stone_variation: float = 0.06


func _ready() -> void:
	rebuild()


## Clears and regenerates the geometry. Safe to call again after changing any
## exported value.
func rebuild() -> void:
	for child in get_children():
		child.queue_free()

	_add_floor()
	_add_ring()


func _add_floor() -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = floor_thickness
	mesh.radial_segments = segments
	mesh.material = _stone_material(0.0)

	var instance := MeshInstance3D.new()
	instance.name = "Floor"
	instance.mesh = mesh
	# Origin of this node is the floor SURFACE, so the slab hangs below it.
	instance.position = Vector3(0.0, -floor_thickness * 0.5, 0.0)
	add_child(instance)


## Lays blocks around the circle, alternating tall (merlon) and short (crenel).
func _add_ring() -> void:
	if segments < 3:
		return

	# Chord length of one segment, plus a little overlap so no daylight shows
	# through the corners where two blocks meet at an angle.
	var chord := 2.0 * radius * sin(PI / float(segments)) * 1.06
	var ring_radius := radius - wall_thickness * 0.5

	for i in segments:
		var tall := i % 2 == 0
		var height := wall_height if tall else wall_height * crenel_ratio
		if height <= 0.0:
			continue

		var mesh := BoxMesh.new()
		mesh.size = Vector3(chord, height, wall_thickness)
		mesh.material = _stone_material(stone_variation if tall else -stone_variation)

		var angle := TAU * float(i) / float(segments)
		var instance := MeshInstance3D.new()
		instance.name = "Merlon%d" % i if tall else "Crenel%d" % i
		instance.mesh = mesh
		instance.position = Vector3(sin(angle) * ring_radius, height * 0.5, cos(angle) * ring_radius)
		# Turn each block so its thin axis points radially outward.
		instance.rotation_degrees = Vector3(0.0, rad_to_deg(angle), 0.0)
		add_child(instance)


func _stone_material(shade: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = (stone_color.lightened(shade) if shade >= 0.0
			else stone_color.darkened(-shade))
	material.roughness = stone_roughness
	return material
