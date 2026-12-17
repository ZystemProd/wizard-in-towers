class_name SquadToken
extends Node3D
## One carved piece on the war table, standing for one squad. Interface creates
## and moves these under WarBoard.get_token_root(); art owns how they look.
##
## CONTRACT: the token's origin is its base, standing on the board at y = 0 of
## its parent's space. Size is set by the art pass; keep it about 2-3 cm across
## so squads a few hundred metres apart on the field do not overlap.
##
## This is the placeholder: a coloured cylinder.

var team: int = 0
var _body: MeshInstance3D
var _material: StandardMaterial3D


func _ready() -> void:
	_body = MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.008
	mesh.bottom_radius = 0.011
	mesh.height = 0.03
	_body.mesh = mesh
	_body.position.y = 0.015
	_material = StandardMaterial3D.new()
	_body.material_override = _material
	add_child(_body)
	set_team(team)


## Unit.Team value. Typed int so this script does not name Unit (which uses
## GameEvents and would break headless --script tests that load it).
func set_team(value: int) -> void:
	team = value
	if _material != null:
		_material.albedo_color = Color(0.25, 0.45, 0.9) if team == 0 else Color(0.85, 0.25, 0.2)


## Squad number shown on the piece's banner.
func set_label(_text: String) -> void:
	pass


## Highlight while the squad is selected on the map.
func set_selected(_on: bool) -> void:
	pass


## Survivors / starting strength, 0..1. Optional visual.
func set_strength(_fraction: float) -> void:
	pass
