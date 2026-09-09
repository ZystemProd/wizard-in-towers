class_name DiegeticSurface
extends Area3D
## A 2D interface painted onto a surface that exists in the 3D world — the page
## of the book in the wizard's left hand, the map lying on the parapet stone.
##
## "Diegetic" means the interface is part of the fiction: the player is looking
## at a real book, not at a HUD. Practically that means it can be held at an
## angle, catch the light, and sit in perspective, which a screen-anchored
## Control never can.
##
## HOW IT WORKS
##   1. A SubViewport renders an ordinary Control (SpellbookDrawer, TacticalMap)
##      off-screen, exactly as if it were a normal 2D UI.
##   2. That viewport's texture is painted onto a quad mesh in the world.
##   3. Mouse input runs the other way: PlayerController casts a ray from the
##      cursor, hits this surface's collider, and asks us to convert the hit
##      point into viewport pixels. We then push a rewritten event into the
##      SubViewport, where the Control receives it as a perfectly normal click.
##
## The Controls themselves need no changes at all — they still work in their own
## local pixel space and have no idea they are being displayed on a book page.
##
## The mesh and collision shape are built at runtime from `size`, so the quad,
## the collider and the coordinate maths can never drift out of sync.

## Physical size of the interactive surface, in metres. When
## `match_viewport_aspect` is on, only `size.x` is authored and the height is
## derived from the viewport; read `quad_size()` for what was actually built.
@export var size: Vector2 = Vector2(0.32, 0.24):
	set(value):
		size = value
		if is_inside_tree():
			_rebuild()

## The SubViewport holding the Control to display. Must be a child.
@export var viewport: SubViewport

## Correct `size.y` so the quad matches the viewport's aspect ratio. Leave on
## unless you deliberately want a stretched image.
@export var match_viewport_aspect: bool = true

## Unshaded keeps the interface readable regardless of the time of day. Turn it
## off once the art is in and you want the page to catch the sunset properly.
@export var unshaded: bool = true

## Slight glow, so the page reads as lit by its own magic in dim scenes.
@export_range(0.0, 2.0, 0.05) var emission_energy: float = 0.0

@export_group("Stowing")
## Where the surface sits when lowered, as an offset from its authored pose in
## the parent's space. Because these surfaces are children of the camera, -Y is
## straight down the screen and +Z is back towards the eye.
##
## The point of lowering is not to hide the object but to get it out of the way
## while leaving an edge of it in frame, so the player can still see they are
## holding something.
@export var stowed_offset: Vector3 = Vector3.ZERO
## Extra rotation when lowered, in degrees, added to the authored pose.
@export var stowed_rotation: Vector3 = Vector3.ZERO
## Seconds to raise or lower. Long enough to read as an arm movement, short
## enough that it never delays a cast.
@export var stow_time: float = 0.26
## Begin the game lowered.
@export var start_stowed: bool = false

## False while lowered. A lowered surface takes no mouse input at all, and its
## collider leaves the physics query entirely, so the space it used to occupy
## becomes ordinary battlefield you can aim through.
var raised: bool = true

var _mesh_instance: MeshInstance3D
var _collision: CollisionShape3D
var _last_position: Vector2 = Vector2.ZERO
## The pose authored in the scene, captured before anything moves it. Lowering
## is always measured from here, so repeated toggles cannot drift.
var _raised_position: Vector3 = Vector3.ZERO
var _raised_rotation: Vector3 = Vector3.ZERO
var _stow_tween: Tween
## The size the quad and collider were actually built at. Kept separate from
## `size` so aspect correction never writes back into the exported property,
## which would send the setter straight back into _rebuild().
var _quad_size: Vector2 = Vector2.ZERO


func _ready() -> void:
	# We only ever raycast against this; we never need overlap callbacks.
	monitoring = false
	monitorable = false
	input_ray_pickable = true

	# Capture the authored pose before anything animates it.
	_raised_position = position
	_raised_rotation = rotation_degrees

	if viewport != null:
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		# Without this the Control inside never receives the events we push.
		viewport.gui_disable_input = false
	_rebuild()

	if start_stowed:
		set_raised(false, false)


## The Control being displayed, or null. Used by PlayerController to reach the
## SpellbookDrawer / TacticalMap without caring that they live in a viewport.
func get_content() -> Control:
	if viewport == null:
		return null
	for child in viewport.get_children():
		if child is Control:
			return child as Control
	return null


# -----------------------------------------------------------------------------
# Stowing
# -----------------------------------------------------------------------------

## Raises or lowers the surface. Pass `animate = false` to snap, which is what
## the initial `start_stowed` pose does so nothing swings into place on frame one.
func set_raised(value: bool, animate: bool = true) -> void:
	raised = value

	# Drop the collider out of the physics query the instant it starts moving,
	# rather than when it arrives. A surface on its way down should not be
	# swallowing clicks meant for the battlefield behind it.
	if _collision != null:
		_collision.disabled = not raised
	input_ray_pickable = raised

	var target_position := _raised_position
	var target_rotation := _raised_rotation
	if not raised:
		target_position += stowed_offset
		target_rotation += stowed_rotation

	if _stow_tween != null:
		_stow_tween.kill()

	if not animate or stow_time <= 0.0 or not is_inside_tree():
		position = target_position
		rotation_degrees = target_rotation
		return

	_stow_tween = create_tween().set_parallel()
	_stow_tween.tween_property(self, "position", target_position, stow_time) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_stow_tween.tween_property(self, "rotation_degrees", target_rotation, stow_time) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func toggle_raised() -> void:
	set_raised(not raised)


func is_raised() -> bool:
	return raised


# -----------------------------------------------------------------------------
# Coordinate conversion
# -----------------------------------------------------------------------------

## A point on this surface in world space -> pixel coordinates in the viewport.
##
## The quad is built in the local XY plane, centred on the origin and facing
## local +Z, so the maths is a straight remap. Note the Y flip: quad Y climbs
## upwards, texture V climbs downwards.
func world_to_viewport(world_point: Vector3) -> Vector2:
	if viewport == null or _quad_size.x <= 0.0 or _quad_size.y <= 0.0:
		return Vector2.ZERO
	var local := global_transform.affine_inverse() * world_point
	var u := (local.x + _quad_size.x * 0.5) / _quad_size.x
	var v := 1.0 - (local.y + _quad_size.y * 0.5) / _quad_size.y
	return Vector2(u * float(viewport.size.x), v * float(viewport.size.y))


## Where a ray crosses this surface's plane, in viewport pixels.
##
## Deliberately uses the infinite plane rather than the quad's bounds, so a
## stroke that runs off the edge of the page keeps tracking instead of freezing.
## The Control clamps it anyway.
func ray_to_viewport(from: Vector3, direction: Vector3) -> Vector2:
	var plane := Plane(global_transform.basis.z.normalized(), global_position)
	var crossing = plane.intersects_ray(from, direction)
	if crossing == null:
		return _last_position
	return world_to_viewport(crossing)


# -----------------------------------------------------------------------------
# Input forwarding
# -----------------------------------------------------------------------------

## Rewrites a mouse event to sit at `at` in viewport space and delivers it.
func push(event: InputEvent, at: Vector2) -> void:
	if viewport == null or not raised:
		return
	var converted := event.duplicate()

	if converted is InputEventMouseButton:
		var button := converted as InputEventMouseButton
		button.position = at
		button.global_position = at
	elif converted is InputEventMouseMotion:
		var motion := converted as InputEventMouseMotion
		# The real event's `relative` is in screen pixels, which are a different
		# scale to this surface. Recompute it from our own last position or
		# drawing speed would be wrong wherever the surface is angled.
		motion.relative = at - _last_position
		motion.velocity = Vector2.ZERO
		motion.position = at
		motion.global_position = at

	_last_position = at
	viewport.push_input(converted, true)


# -----------------------------------------------------------------------------
# Construction
# -----------------------------------------------------------------------------

## The size actually used for the quad, after optional aspect correction.
func quad_size() -> Vector2:
	if viewport != null and match_viewport_aspect and viewport.size.x > 0:
		return Vector2(size.x, size.x * float(viewport.size.y) / float(viewport.size.x))
	return size


func _rebuild() -> void:
	_quad_size = quad_size()

	if _mesh_instance == null:
		_mesh_instance = MeshInstance3D.new()
		_mesh_instance.name = "Surface"
		add_child(_mesh_instance)
	if _collision == null:
		_collision = CollisionShape3D.new()
		_collision.name = "SurfaceCollision"
		add_child(_collision)

	var quad := QuadMesh.new()
	quad.size = _quad_size
	_mesh_instance.mesh = quad
	_mesh_instance.material_override = _build_material()

	# A very thin box rather than a plane: rays hit it reliably from any angle.
	var box := BoxShape3D.new()
	box.size = Vector3(_quad_size.x, _quad_size.y, 0.005)
	_collision.shape = box
	# _rebuild() can run long after the surface was lowered, so it has to honour
	# the current state rather than assuming the collider should be live.
	_collision.disabled = not raised


func _build_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	if viewport != null:
		material.albedo_texture = viewport.get_texture()
	material.shading_mode = (BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded
			else BaseMaterial3D.SHADING_MODE_PER_PIXEL)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if emission_energy > 0.0:
		material.emission_enabled = true
		material.emission = Color.WHITE
		material.emission_energy_multiplier = emission_energy
		material.emission_texture = material.albedo_texture
	return material
