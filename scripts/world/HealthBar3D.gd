class_name HealthBar3D
extends Node3D
## A bar floating above a unit's head, built from two quads and turned to face
## the camera every frame.
##
## It hides itself while the unit is untouched. A battlefield where every
## soldier wears a bar is unreadable; a battlefield where only the wounded do
## tells you at a glance where the fighting is.
##
## WHY NOT MATERIAL BILLBOARDING
##   StandardMaterial3D.billboard_mode replaces each mesh's basis individually,
##   keeping its world translation. The fill quad is offset sideways from the
##   bar's centre, so that offset would stay pinned to the unit's facing and the
##   fill would slide out of its frame as the soldier turned. Rotating this one
##   node instead keeps the children in a single, screen-aligned frame.

## Bar width in metres. Read at roughly 1 screen pixel per 4 cm from the tower,
## so keep it comfortably wider than the soldier.
@export var width: float = 1.5
@export var bar_height: float = 0.17
## Dark surround, in metres, that separates the bar from whatever is behind it.
@export var border: float = 0.045

@export_group("Colours")
@export var full_color: Color = Color(0.35, 0.72, 0.26)
@export var mid_color: Color = Color(0.87, 0.66, 0.15)
@export var low_color: Color = Color(0.76, 0.17, 0.12)
@export var back_color: Color = Color(0.06, 0.05, 0.04)

## Turn off to keep the bar on screen at all times while debugging.
@export var hide_when_full: bool = true

var _fill: MeshInstance3D
var _fill_material: StandardMaterial3D
## Authored local position, restored each frame. Assigning global_transform
## writes back a local transform, and without this the bar would creep whenever
## the unit turned.
var _rest_position: Vector3 = Vector3.ZERO
var _ratio: float = 1.0


func _ready() -> void:
	_rest_position = position
	_build()
	set_ratio(1.0)


func _process(_delta: float) -> void:
	if not visible:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	position = _rest_position
	global_transform = Transform3D(camera.global_transform.basis, global_position)


## `ratio` is health / max_health, 0..1. Also decides whether the bar is shown.
func set_ratio(ratio: float) -> void:
	_ratio = clampf(ratio, 0.0, 1.0)
	visible = not (hide_when_full and _ratio >= 1.0)
	if _fill == null:
		return
	# Scaling the quad rather than rebuilding its mesh keeps this allocation
	# free, so it is safe to call on every point of damage.
	_fill.scale.x = maxf(_ratio, 0.001)
	# QuadMesh is centred on its origin, so shrinking alone would eat the bar
	# from both ends. Slide it left by half of what was lost.
	_fill.position.x = -width * (1.0 - _ratio) * 0.5
	_fill_material.albedo_color = _colour_for(_ratio)


func _colour_for(ratio: float) -> Color:
	# Two segments rather than one lerp: green straight to red passes through a
	# muddy olive at half health, which reads as a colour, not as a warning.
	if ratio >= 0.5:
		return mid_color.lerp(full_color, (ratio - 0.5) * 2.0)
	return low_color.lerp(mid_color, ratio * 2.0)


func _build() -> void:
	var back := _quad("Back", Vector2(width + border * 2.0, bar_height + border * 2.0), back_color)
	back.position = Vector3.ZERO
	add_child(back)

	_fill_material = _material(full_color)
	# 12 mm of clearance. Enough that the two quads never z-fight at the ranges
	# this game is played at, small enough to be invisible edge-on.
	_fill = _quad_with("Fill", Vector2(width, bar_height), _fill_material)
	_fill.position = Vector3(0.0, 0.0, 0.012)
	add_child(_fill)


func _quad(node_name: String, quad_size: Vector2, colour: Color) -> MeshInstance3D:
	return _quad_with(node_name, quad_size, _material(colour))


func _quad_with(node_name: String, quad_size: Vector2, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = quad_size
	mesh.material = material

	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	# The bar is information, not scenery: never let it cast or receive shadows.
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


func _material(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
