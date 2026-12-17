class_name SquadBanners
extends Node3D
## Floating, numbered, team-coloured banners above every squad, so squads can be
## read from a tower 400 m away where soldiers are specks.
##
## One banner per (team, squad_id) among living units in Unit.GROUP_ALL;
## squad_id -1 is ignored. The number is squad_id + 1, matching the map flags.
## Banners have no collider and are drawn on layer 1 only, so they never touch
## the book or map surfaces (layer 5).

## Seconds between rescans. 10 Hz is plenty for something that tracks a crowd.
@export var update_interval: float = 0.1
## Metres above the squad's average position the banner floats, clear of heads.
@export var banner_height: float = 10.0
## Label size in metres when the camera is close.
@export var base_size: float = 2.5
## Camera distance at which banners start growing, to stay a constant size on
## screen. 400 m (tower to tower) gives roughly 8x base_size.
@export var scale_start_distance: float = 50.0
## Largest growth factor, so a banner never swamps the screen.
@export var max_scale: float = 10.0
## Pole length is the banner height; this is its thickness before scaling.
@export var pole_radius: float = 0.12

var _banners: Dictionary = {}
var _elapsed := 0.0


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= update_interval:
		_elapsed = 0.0
		update_banners()
	_rescale()


## Rescans the units and creates, moves or removes banners. Public so tests and
## spawners can force an update.
func update_banners() -> void:
	var sums: Dictionary = {}
	for node in get_tree().get_nodes_in_group(Unit.GROUP_ALL):
		var unit := node as Unit
		if unit == null or not is_instance_valid(unit) or unit.is_queued_for_deletion():
			continue
		if unit.squad_id < 0:
			continue
		var key := Vector2i(unit.team, unit.squad_id)
		var entry: Dictionary = sums.get(key, {"sum": Vector3.ZERO, "n": 0, "color": unit.team_color()})
		entry["sum"] += unit.global_position
		entry["n"] += 1
		sums[key] = entry

	for key in _banners.keys():
		if not sums.has(key):
			(_banners[key] as Node3D).queue_free()
			_banners.erase(key)

	for key in sums:
		var entry: Dictionary = sums[key]
		var centroid: Vector3 = entry["sum"] / float(entry["n"])
		var banner: Node3D = _banners.get(key)
		if banner == null:
			banner = _make_banner(key.y + 1, entry["color"])
			_banners[key] = banner
			add_child(banner)
		banner.global_position = centroid + Vector3.UP * banner_height


## The banner for a squad, or null. Used by tests.
func banner_for(team: int, squad_id: int) -> Node3D:
	return _banners.get(Vector2i(team, squad_id))


func banner_count() -> int:
	return _banners.size()


func _make_banner(number: int, color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "Banner%d" % number

	var label := Label3D.new()
	label.name = "Label"
	label.text = str(number)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 96
	label.pixel_size = base_size / 96.0
	label.modulate = color.lightened(0.25)
	label.outline_size = 24
	label.outline_modulate = color.darkened(0.6)
	label.shaded = false
	label.double_sided = true
	# Drawn over foliage and hills, but not over the HUD or the book.
	label.no_depth_test = true
	label.layers = 1
	root.add_child(label)

	var pole := MeshInstance3D.new()
	pole.name = "Pole"
	var mesh := CylinderMesh.new()
	mesh.top_radius = pole_radius
	mesh.bottom_radius = pole_radius
	mesh.height = banner_height
	pole.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pole.material_override = mat
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The pole hangs from the label down to the squad.
	pole.position = Vector3.DOWN * banner_height * 0.5
	root.add_child(pole)
	return root


func _rescale() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	for banner: Node3D in _banners.values():
		var label := banner.get_node("Label") as Node3D
		var distance := camera.global_position.distance_to(banner.global_position)
		var factor := clampf(distance / scale_start_distance, 1.0, max_scale)
		label.scale = Vector3.ONE * factor
