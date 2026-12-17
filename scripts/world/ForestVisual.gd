class_name ForestVisual
extends Node3D
## Placeholder look of a stealth forest: a dense scatter of trees inside the
## parent ForestPatch's radius, and the scorched look after it burns.
##
## CONTRACT
##   Add as a child of a ForestPatch (Node3D with `radius: float` and
##   `is_burned: bool`, in group "forests"). Read duck-typed, so this script
##   does not depend on ForestPatch.gd. Trees have no colliders: units walk
##   through. Burning is driven by GameEvents.forest_burned(forest) for the
##   parent; a patch that is already burned at start is built scorched.
##
## Look: two MultiMeshes of crowns (spruce cones and broad balls) plus one of
## trunks, so a patch is three draw calls. Crowns are packed tighter than they
## are wide and coloured darker than ProceduralTerrain.grass_color, because the
## patch is read from a 60-90 m tower 400+ m away as one dark-green mass.
## Heights come from ProceduralTerrain.height_at, the function the terrain mesh
## is built from, so trees sit on the ground without a raycast.


## Seconds the fire runs before the scorched look is final.
const BURN_SECONDS := 3.0

@export_group("Scatter")
## Trees per square metre inside the radius. 0.09 is about a 3.3 m spacing,
## which with ~5 m crowns closes the canopy (checked at 400 m by screenshot).
@export var density: float = 0.09
## Hard cap on trees per patch, so a huge radius cannot stall the first frame.
@export var max_trees: int = 2500
## Changes the layout. The patch position is mixed in, so patches differ even
## with the same seed.
@export var seed_value: int = 4242
## Share of trees that are broad balls rather than cones.
@export_range(0.0, 1.0, 0.05) var ball_share: float = 0.3

@export_group("Trees")
## Mean tree height in metres, trunk base to crown tip.
@export var tree_height: float = 8.0
## Random size spread, plus and minus this fraction.
@export_range(0.0, 0.8, 0.05) var size_variation: float = 0.3
## Crown colours: each tree picks a blend between these two, then a brightness
## jitter. Both darker than the terrain grass (0.36, 0.55, 0.24).
@export var crown_color_a: Color = Color(0.03, 0.12, 0.05)
@export var crown_color_b: Color = Color(0.06, 0.17, 0.05)
@export var trunk_color: Color = Color(0.22, 0.14, 0.08)

@export_group("Burned")
## Colour of trunks once burned.
@export var charred_color: Color = Color(0.04, 0.035, 0.03)
## Colour of the scorched ground disc at its centre.
@export var scorch_color: Color = Color(0.05, 0.04, 0.035)

var _terrain: ProceduralTerrain
var _radius := 30.0
var _crown_material: StandardMaterial3D
var _trunk_material: StandardMaterial3D
var _crowns: Array[MultiMeshInstance3D] = []
var _trunks: MultiMeshInstance3D
var _scorch: MeshInstance3D
var _fire: CPUParticles3D
var _light: OmniLight3D
var _burning := false
var _burn_time := 0.0


func _ready() -> void:
	_radius = maxf(float(_parent_get("radius", 30.0)), 1.0)
	var events := get_node_or_null("/root/GameEvents")
	if events != null and events.has_signal("forest_burned"):
		events.connect("forest_burned", _on_forest_burned)
	_build_when_terrain_ready()


func _process(delta: float) -> void:
	if not _burning:
		return
	_burn_time += delta
	var t := clampf(_burn_time / BURN_SECONDS, 0.0, 1.0)
	# Green -> hot orange -> black, with the glow peaking mid-burn.
	var heat := Color(1.0, 0.42, 0.1)
	var tint := Color.WHITE.lerp(heat, smoothstep(0.0, 0.3, t))
	tint = tint.lerp(Color(0.03, 0.02, 0.02), smoothstep(0.45, 0.9, t))
	_crown_material.albedo_color = tint
	_crown_material.emission_energy_multiplier = sin(t * PI) * 2.5
	_light.light_energy = sin(t * PI) * (3.0 + sin(_burn_time * 23.0) * 0.8 + sin(_burn_time * 9.0) * 0.6)
	if t >= 1.0:
		_finish_burn()


func _parent_get(property: String, fallback: Variant) -> Variant:
	var p := get_parent()
	if p == null:
		return fallback
	var value: Variant = p.get(property)
	return fallback if value == null else value


func _build_when_terrain_ready() -> void:
	var tries := 0
	_terrain = ProceduralTerrain.find_in(get_tree())
	while (_terrain == null or _terrain.triangle_count == 0) and tries < 120:
		await get_tree().process_frame
		_terrain = ProceduralTerrain.find_in(get_tree())
		tries += 1
	if _terrain == null or _terrain.triangle_count == 0:
		push_warning("ForestVisual: no terrain found; trees stand at the patch's own height.")
		_terrain = null
	_build_trees()
	if bool(_parent_get("is_burned", false)):
		_build_scorch()
		_finish_burn()


## World ground height at a world XZ, or this node's own height without terrain.
func _ground_y(wx: float, wz: float) -> float:
	if _terrain == null:
		return global_position.y
	return _terrain.height_at(wx, wz)


func _build_trees() -> void:
	var rng := RandomNumberGenerator.new()
	var origin := global_position
	rng.seed = hash(Vector3i(int(origin.x), int(origin.y), int(origin.z))) ^ seed_value
	var count := mini(int(density * PI * _radius * _radius), max_trees)

	var cone_xf: Array[Transform3D] = []
	var cone_col: Array[Color] = []
	var ball_xf: Array[Transform3D] = []
	var ball_col: Array[Color] = []
	var trunk_xf: Array[Transform3D] = []
	var inverse := global_transform.affine_inverse()

	for i in count:
		# sqrt gives uniform area; the edge is thinned and shrunk so the patch
		# has a ragged border rather than a cut disc.
		var r := sqrt(rng.randf()) * _radius
		var edge := r / _radius
		if edge > 0.8 and rng.randf() < (edge - 0.8) * 3.0:
			continue
		var ang := rng.randf() * TAU
		var wx := origin.x + cos(ang) * r
		var wz := origin.z + sin(ang) * r
		var ground := _ground_y(wx, wz)
		var size := (1.0 + rng.randf_range(-size_variation, size_variation)) * lerpf(1.0, 0.7, smoothstep(0.7, 1.0, edge))
		var h := tree_height * size
		var trunk_h := h * 0.35
		var yaw := rng.randf() * TAU
		var base := inverse * Vector3(wx, ground - 0.3, wz)

		var trunk_w := 0.55 * size
		trunk_xf.append(Transform3D(Basis.from_euler(Vector3(0, yaw, 0)).scaled(Vector3(trunk_w, trunk_h + 0.3, trunk_w)),
				base + Vector3(0, (trunk_h + 0.3) * 0.5, 0)))

		var shade := crown_color_a.lerp(crown_color_b, rng.randf())
		shade = shade.lightened(rng.randf_range(-0.05, 0.06))
		if rng.randf() < ball_share:
			var d := h * 0.62
			ball_xf.append(Transform3D(Basis.from_euler(Vector3(0, yaw, 0)).scaled(Vector3(d, d * 0.85, d)),
					base + Vector3(0, trunk_h + 0.3 + d * 0.4, 0)))
			ball_col.append(shade)
		else:
			var ch := h * 0.85
			var cw := h * 0.52
			cone_xf.append(Transform3D(Basis.from_euler(Vector3(0, yaw, 0)).scaled(Vector3(cw, ch, cw)),
					base + Vector3(0, trunk_h * 0.55 + ch * 0.5, 0)))
			cone_col.append(shade)

	# Crowns share one material; the burn animates it, so it is a per-patch copy.
	_crown_material = StandardMaterial3D.new()
	_crown_material.vertex_color_use_as_albedo = true
	_crown_material.roughness = 1.0
	_crown_material.emission_enabled = true
	_crown_material.emission = Color(1.0, 0.4, 0.08)
	_crown_material.emission_energy_multiplier = 0.0
	_trunk_material = StandardMaterial3D.new()
	_trunk_material.albedo_color = trunk_color
	_trunk_material.roughness = 1.0

	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.5
	cone.height = 1.0
	cone.radial_segments = 7
	cone.rings = 1
	cone.cap_bottom = false
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 8
	ball.rings = 4
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.7
	trunk.bottom_radius = 1.0
	trunk.height = 1.0
	trunk.radial_segments = 5
	trunk.rings = 1
	trunk.cap_top = false
	trunk.cap_bottom = false

	_crowns.append(_make_multimesh("Cones", cone, cone_xf, cone_col, _crown_material))
	_crowns.append(_make_multimesh("Balls", ball, ball_xf, ball_col, _crown_material))
	_trunks = _make_multimesh("Trunks", trunk, trunk_xf, [], _trunk_material)


func _make_multimesh(node_name: String, mesh: Mesh, xforms: Array[Transform3D],
		colors: Array[Color], material: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var inst := MultiMeshInstance3D.new()
	inst.name = node_name
	inst.multimesh = mm
	inst.material_override = material
	# Trees reach well beyond the patch centre; cull by a box covering the patch.
	inst.custom_aabb = AABB(Vector3(-_radius, -20.0, -_radius), Vector3(_radius * 2.0, 60.0, _radius * 2.0))
	add_child(inst)
	return inst


# ---------------------------------------------------------------- burning

func _on_forest_burned(forest: Node) -> void:
	if forest != get_parent() or _burning or _trunks == null:
		return
	_burning = true
	_burn_time = 0.0
	_build_fire()


func _build_fire() -> void:
	_fire = CPUParticles3D.new()
	_fire.name = "Flames"
	_fire.amount = 220
	_fire.lifetime = 1.4
	_fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_fire.emission_sphere_radius = _radius * 0.8
	_fire.direction = Vector3.UP
	_fire.spread = 15.0
	_fire.initial_velocity_min = 3.0
	_fire.initial_velocity_max = 8.0
	_fire.gravity = Vector3.ZERO
	_fire.scale_amount_min = 0.7
	_fire.scale_amount_max = 1.5
	var quad := QuadMesh.new()
	quad.size = Vector2(6.0, 9.0)
	var flame := StandardMaterial3D.new()
	flame.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	flame.vertex_color_use_as_albedo = true
	# Soft round sprite; a bare quad shows as hard-edged squares.
	var glow := GradientTexture2D.new()
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(0.5, 0.0)
	glow.width = 64
	glow.height = 64
	var glow_ramp := Gradient.new()
	glow_ramp.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	glow.gradient = glow_ramp
	flame.albedo_texture = glow
	quad.material = flame
	_fire.mesh = quad
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1.0, 0.85, 0.3, 0.0), Color(1.0, 0.5, 0.12, 0.8), Color(0.25, 0.08, 0.04, 0.0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	_fire.color_ramp = ramp
	_fire.position.y = tree_height * 0.5
	_fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fire)

	_light = OmniLight3D.new()
	_light.name = "FireLight"
	_light.light_color = Color(1.0, 0.5, 0.15)
	_light.omni_range = _radius * 1.5
	_light.light_energy = 0.0
	_light.position.y = tree_height
	_light.shadow_enabled = false
	add_child(_light)


## The scorched end state: no crowns, black trunks, a dark disc on the ground.
func _finish_burn() -> void:
	_burning = false
	for c in _crowns:
		c.visible = false
	_trunk_material.albedo_color = charred_color
	if _fire != null:
		_fire.emitting = false
		get_tree().create_timer(_fire.lifetime).timeout.connect(_fire.queue_free)
		_fire = null
	if _light != null:
		_light.queue_free()
		_light = null
	if _scorch == null:
		_build_scorch()


## A disc hugging the terrain, opaque in the middle and fading out at the rim.
func _build_scorch() -> void:
	if _scorch != null:
		return
	var rings := 6
	var segs := 28
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var inverse := global_transform.affine_inverse()
	var origin := global_position
	verts.append(inverse * Vector3(origin.x, _ground_y(origin.x, origin.z) + 0.25, origin.z))
	colors.append(scorch_color)
	for ring in range(1, rings + 1):
		var f := float(ring) / rings
		for s in segs:
			var a := TAU * s / segs
			var wx := origin.x + cos(a) * _radius * 1.05 * f
			var wz := origin.z + sin(a) * _radius * 1.05 * f
			verts.append(inverse * Vector3(wx, _ground_y(wx, wz) + 0.25, wz))
			var c := scorch_color
			c.a = 1.0 - smoothstep(0.65, 1.0, f)
			colors.append(c)
	var indices := PackedInt32Array()
	for s in segs:
		indices.append_array([0, 1 + (s + 1) % segs, 1 + s])
	for ring in range(1, rings):
		for s in segs:
			var a := 1 + (ring - 1) * segs + s
			var b := 1 + (ring - 1) * segs + (s + 1) % segs
			var c := a + segs
			var d := b + segs
			indices.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	_scorch = MeshInstance3D.new()
	_scorch.name = "ScorchedGround"
	_scorch.mesh = mesh
	_scorch.material_override = m
	_scorch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_scorch)
