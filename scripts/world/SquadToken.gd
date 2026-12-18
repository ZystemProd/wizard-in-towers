class_name SquadToken
extends Node3D
## One carved piece on the war table, standing for one squad. Interface creates
## and moves these under WarBoard.get_token_root(); art owns how they look.
##
## CONTRACT: the token's origin is its base, standing on the board at y = 0 of
## its parent's space. About 2 cm across the base and 3.5 cm tall to the top of
## the banner, so squads a few hundred metres apart on the field do not overlap.
##
## Look: a pawn (round base, tapering body, head) holding a pole with a
## banner that always turns to face the viewer and carries the squad number.
## After set_figurine() the pawn's body and head give way to the same miniature
## the player summoned it with (a sword-bearer or a bowman at 36% of the tray size), on
## the token's own base; the banner, ring and strength display are unchanged.
## A glowing ring on the base marks the selected squad. Materials are shared
## per team, so 40 tokens cost few draw states.

const FRIENDLY_COLOR := Color(0.22, 0.42, 0.92)
const ENEMY_COLOR := Color(0.88, 0.24, 0.19)

## Size of the miniature on a token relative to the tray figurine.
const FIGURE_SCALE := 0.36

## Shared by every token: one material per team, plus the ring and the wood.
static var _team_materials: Dictionary = {}
static var _banner_materials: Dictionary = {}
static var _ring_material: StandardMaterial3D
static var _pole_material: StandardMaterial3D

var team: int = 0
var _label_text: String = ""
var _selected: bool = false
var _strength: float = 1.0

var _body: MeshInstance3D
var _head: MeshInstance3D
var _banner: MeshInstance3D
var _label: Label3D
var _ring: MeshInstance3D
var _figurine_id: StringName = &""
var _figurine: Figurine


func _ready() -> void:
	_build()
	set_team(team)
	set_label(_label_text)
	set_selected(_selected)
	set_strength(_strength)
	set_figurine(_figurine_id)


## Shows the summoned miniature (&"footman" or &"archer") in place of the plain
## pawn. An empty or unknown id keeps the pawn.
## CONTRACT: may be called at any time; later calls swap the figure.
func set_figurine(id: StringName) -> void:
	_figurine_id = id
	if _body == null:
		return
	var known := id == &"footman" or id == &"archer"
	_body.visible = not known
	_head.visible = not known
	if not known:
		if _figurine != null:
			_figurine.queue_free()
			_figurine = null
		return
	if _figurine == null:
		_figurine = Figurine.new()
		_figurine.scale = Vector3.ONE * FIGURE_SCALE
		_figurine.position.y = 0.0015
		add_child(_figurine)
		_figurine.set_token_mode(true)
	_figurine.set_figurine(id)
	_figurine.set_team(team)
	set_strength(_strength)


## Unit.Team value. Typed int so this script does not name Unit (which uses
## GameEvents and would break headless --script tests that load it).
func set_team(value: int) -> void:
	team = value
	if _body == null:
		return
	_body.material_override = _team_material(team)
	_head.material_override = _team_material(team)
	if _figurine != null:
		_figurine.set_team(team)
	_banner.material_override = _banner_material(team)


## Squad number shown on the piece's banner.
func set_label(text: String) -> void:
	_label_text = text
	if _label != null:
		_label.text = text


## Highlight while the squad is selected on the map.
func set_selected(on: bool) -> void:
	_selected = on
	if _ring != null:
		_ring.visible = on


## Survivors / starting strength, 0..1. The body shrinks a little as the squad
## thins out, never below 70%, so a battered squad still reads as a piece.
func set_strength(fraction: float) -> void:
	_strength = clampf(fraction, 0.0, 1.0)
	if _body != null:
		_body.scale.y = lerpf(0.7, 1.0, _strength)
		_body.position.y = 0.004 + 0.007 * _body.scale.y
		_head.position.y = 0.004 + 0.014 * _body.scale.y + 0.004
	if _figurine != null:
		_figurine.scale = Vector3(FIGURE_SCALE, FIGURE_SCALE * lerpf(0.75, 1.0, _strength), FIGURE_SCALE)


func _build() -> void:
	var base := _part(CylinderMesh.new(), _wood_dark())
	var base_mesh := base.mesh as CylinderMesh
	base_mesh.top_radius = 0.0095
	base_mesh.bottom_radius = 0.0105
	base_mesh.height = 0.004
	base_mesh.radial_segments = 16
	base_mesh.rings = 1
	base.position.y = 0.002

	_body = _part(CylinderMesh.new(), _team_material(team))
	var body_mesh := _body.mesh as CylinderMesh
	body_mesh.top_radius = 0.0045
	body_mesh.bottom_radius = 0.0085
	body_mesh.height = 0.014
	body_mesh.radial_segments = 16
	body_mesh.rings = 1
	_body.position.y = 0.011

	_head = _part(SphereMesh.new(), _team_material(team))
	var head_mesh := _head.mesh as SphereMesh
	head_mesh.radius = 0.0048
	head_mesh.height = 0.0096
	head_mesh.radial_segments = 12
	head_mesh.rings = 6
	_head.position.y = 0.022

	var pole := _part(CylinderMesh.new(), _wood_dark())
	var pole_mesh := pole.mesh as CylinderMesh
	pole_mesh.top_radius = 0.0007
	pole_mesh.bottom_radius = 0.0007
	pole_mesh.height = 0.03
	pole_mesh.radial_segments = 6
	pole_mesh.rings = 1
	pole.position = Vector3(0.0055, 0.019, 0.0)

	# The banner is a billboard that turns about Y only, so it faces the viewer
	# whichever side of the table they lean over from, and the pole stays upright.
	_banner = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.015, 0.0105)
	quad.center_offset = Vector3(0.0075 + 0.0055, 0.0, 0.0)
	_banner.mesh = quad
	_banner.material_override = _banner_material(team)
	_banner.position.y = 0.0415 - 0.0105 * 0.5 - 0.0015
	_banner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_banner)

	_label = Label3D.new()
	_label.pixel_size = 0.00018
	_label.font_size = 56
	_label.outline_size = 8
	_label.modulate = Color(1, 1, 1)
	_label.outline_modulate = Color(0.05, 0.05, 0.08)
	_label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_label.double_sided = false
	_label.shaded = false
	_label.no_depth_test = true
	# Pixel offset: halfway along the banner, nudged forward of its face.
	_label.offset = Vector2((0.0055 + 0.0075) / _label.pixel_size, 0.0)
	_label.position = _banner.position + Vector3(0, 0, 0)
	_label.position.y = _banner.position.y
	_label.render_priority = 2
	add_child(_label)

	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.0125
	torus.outer_radius = 0.0165
	torus.rings = 24
	torus.ring_segments = 8
	_ring.mesh = torus
	_ring.material_override = _selection_ring_material()
	_ring.position.y = 0.0025
	_ring.scale = Vector3(1.0, 0.45, 1.0)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func _part(mesh: Mesh, material: Material) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = material
	add_child(inst)
	return inst


static func _team_color(value: int) -> Color:
	return FRIENDLY_COLOR if value == 0 else ENEMY_COLOR


static func _team_material(value: int) -> StandardMaterial3D:
	if not _team_materials.has(value):
		var m := StandardMaterial3D.new()
		m.albedo_color = _team_color(value)
		m.roughness = 0.45
		_team_materials[value] = m
	return _team_materials[value]


static func _banner_material(value: int) -> StandardMaterial3D:
	if not _banner_materials.has(value):
		var m := StandardMaterial3D.new()
		m.albedo_color = _team_color(value).darkened(0.25)
		m.roughness = 0.8
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		_banner_materials[value] = m
	return _banner_materials[value]


static func _wood_dark() -> StandardMaterial3D:
	if _pole_material == null:
		_pole_material = StandardMaterial3D.new()
		_pole_material.albedo_color = Color(0.32, 0.2, 0.1)
		_pole_material.roughness = 0.8
	return _pole_material


static func _selection_ring_material() -> StandardMaterial3D:
	if _ring_material == null:
		_ring_material = StandardMaterial3D.new()
		_ring_material.albedo_color = Color(1.0, 0.9, 0.35)
		_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ring_material.emission_enabled = true
		_ring_material.emission = Color(1.0, 0.85, 0.3)
		_ring_material.emission_energy_multiplier = 2.0
	return _ring_material
