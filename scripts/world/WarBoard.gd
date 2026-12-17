class_name WarBoard
extends Node3D
## The war table on the parapet: a miniature of the battlefield the wizard leans
## over to command squads. Replaces the paper map held in the right hand.
##
## CONTRACT (agreed by the manager; art owns the look, interface uses the seams)
##   Local space: the play surface is centred on this node's origin, its flat
##   base at y = 0, relief rising above. Local +X is world +X and local +Z is
##   world +Z at the home tower, so the far edge of the board is the far side
##   of the field.
##   uv (0..1, 0..1) is the same uv TacticalMap uses: (0, 0) is the corner at
##   world_bounds.position (min x, min z), u runs along x, v along z.
##
## This is the placeholder: a flat slab with the overlay laid on top. The art
## pass replaces the body (table, frame, relief, glass river, tower pieces) and
## keeps every function below with the same signature.

## Physics layer the clickable top sits on: layer 5, the interface-surface
## layer, so targeting rays (layers 1-3) pass through and surface rays hit it.
const SURFACE_LAYER := 16

## The battlefield footprint the board shows, on world XZ. Must match
## TacticalMap.world_bounds.
@export var world_bounds: Rect2 = Rect2(-750.0, -750.0, 1500.0, 1500.0)
## Size of the play surface in metres (x across, z deep).
@export var surface_size: Vector2 = Vector2(0.9, 0.9)

var _token_root: Node3D
var _overlay_material: StandardMaterial3D


func _ready() -> void:
	_token_root = Node3D.new()
	_token_root.name = "Tokens"
	add_child(_token_root)
	_build_placeholder()


## World XZ -> uv on the board. Clamped to the board edge.
func world_to_uv(world: Vector3) -> Vector2:
	var u := (world.x - world_bounds.position.x) / world_bounds.size.x
	var v := (world.z - world_bounds.position.y) / world_bounds.size.y
	return Vector2(clampf(u, 0.0, 1.0), clampf(v, 0.0, 1.0))


## uv -> a point on top of the board, in this node's local space. Includes the
## relief height, so a token placed here stands on the miniature ground.
func uv_to_local(uv: Vector2) -> Vector3:
	return Vector3((uv.x - 0.5) * surface_size.x, height_at_uv(uv), (uv.y - 0.5) * surface_size.y)


## Local point -> uv, ignoring height.
func local_to_uv(local: Vector3) -> Vector2:
	return Vector2(local.x / surface_size.x + 0.5, local.z / surface_size.y + 0.5)


## Height of the miniature ground above the board base at uv, in metres.
## Placeholder is flat.
func height_at_uv(_uv: Vector2) -> float:
	return 0.0


## Where a ray crosses the board, as uv, or null if it misses the board's plane.
## Uses the flat base plane, not the relief, so a drag that runs off the edge or
## over a hill keeps tracking smoothly (the same reason DiegeticSurface does).
## Not clamped: callers clamp if they need to.
func ray_to_uv(from: Vector3, direction: Vector3) -> Variant:
	var plane := Plane(global_transform.basis.y.normalized(), global_position)
	var crossing = plane.intersects_ray(from, direction)
	if crossing == null:
		return null
	return local_to_uv(global_transform.affine_inverse() * (crossing as Vector3))


## Parent for SquadToken nodes. Tokens are positioned in this node's space,
## which is the board's local space.
func get_token_root() -> Node3D:
	return _token_root


## The ink layer: selection, drawn paths, rings, markers. Drawn by TacticalMap
## into a transparent SubViewport and laid over the whole play surface.
func set_overlay_texture(texture: Texture2D) -> void:
	if _overlay_material != null:
		_overlay_material.albedo_texture = texture


## Board centre in world space, for aiming the camera at it.
func centre_global() -> Vector3:
	return to_global(Vector3.ZERO)


func _build_placeholder() -> void:
	var slab := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(surface_size.x, 0.04, surface_size.y)
	slab.mesh = box
	slab.position.y = -0.02
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.34, 0.45, 0.25)
	slab.material_override = wood
	add_child(slab)

	var overlay := MeshInstance3D.new()
	var quad := PlaneMesh.new()
	quad.size = surface_size
	overlay.mesh = quad
	overlay.position.y = 0.002
	_overlay_material = StandardMaterial3D.new()
	_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay.material_override = _overlay_material
	add_child(overlay)

	var body := StaticBody3D.new()
	body.collision_layer = SURFACE_LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var col := BoxShape3D.new()
	col.size = Vector3(surface_size.x, 0.05, surface_size.y)
	shape.shape = col
	shape.position.y = -0.02
	body.add_child(shape)
	add_child(body)
