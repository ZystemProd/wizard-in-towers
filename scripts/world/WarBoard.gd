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
## Look (art pass): a wooden table with a carved frame round a raised-relief
## miniature sampled from ProceduralTerrain, a sunken glass river, plank bridges
## and small tower pieces tinted by owner. The ink overlay is a second mesh that
## hugs the relief (a Decal would skip the transparent glass river).
##
## Figurine tray (Milestone 3): a shelf along the near edge, the west edge, local
## -X, because the wizard stands to the west of the table and faces +X when he
## leans over it. It sits entirely outside the layer-16 surface collider and has
## no collider of its own, so ray_to_uv for the board is unaffected. A ray that
## misses the board but crosses its base plane still gives a uv; the tray slots
## lie at u < 0. Slot 0 and 1 are nearest the middle and later slots fan out
## alternately, so the first few figurines sit centred.
## Uses GameEvents, so headless --script tests must not name this class.


## Physics layer the clickable top sits on: layer 5, the interface-surface
## layer, so targeting rays (layers 1-3) pass through and surface rays hit it.
const SURFACE_LAYER := 16

## Owner value for "nobody", as CaptureTower.NEUTRAL and the GameEvents signals.
const NEUTRAL_OWNER := -1

const WOOD_DARK := Color(0.30, 0.19, 0.10)
const WOOD_LIGHT := Color(0.52, 0.34, 0.18)
const STONE := Color(0.62, 0.60, 0.56)
const FRIENDLY_COLOR := Color(0.25, 0.45, 0.92)
const ENEMY_COLOR := Color(0.88, 0.25, 0.20)
## Forest patches on the miniature: dark green so they read against the grass,
## then near-black once burned.
const FOREST_GROUND := Color(0.10, 0.27, 0.11)
const FOREST_TREE := Color(0.06, 0.20, 0.08)
const FOREST_SCORCHED := Color(0.07, 0.06, 0.05)

## The battlefield footprint the board shows, on world XZ. Must match
## TacticalMap.world_bounds.
@export var world_bounds: Rect2 = Rect2(-750.0, -750.0, 1500.0, 1500.0)
## Size of the play surface in metres (x across, z deep).
@export var surface_size: Vector2 = Vector2(0.9, 0.9)

@export_group("Tray")
## Figurine slots on the tray. Two are used now; the rest wait for tower bonuses.
@export_range(4, 10, 1) var tray_slots: int = 6
## Centre to centre distance of neighbouring slots, metres.
@export var tray_spacing: float = 0.08
## Depth of the tray shelf beyond the carved frame, metres.
@export var tray_depth: float = 0.15
## Height of the shelf top above the board base, metres. Below the frame bead so
## the frame is still the highest line of the table.
@export var tray_top: float = 0.018

@export_group("Relief")
## Grid cells per side of the miniature. 128 is about 33k triangles, twice
## over (relief and ink overlay).
@export_range(32, 256, 8) var grid_cells: int = 128
## Height of the full relief above the table base, metres, before the
## exaggeration. Kept to a couple of cm so tokens and ink stay readable.
@export var relief_height: float = 0.025
## Real height that maps to the full relief_height, metres. The 1.5 km field is
## nearly flat (measured: rolling ground within a few metres, pads at 30 m), so
## the scale is set by the rolling ground, not the distant 100 m hills. Taller
## ground is allowed up to 1.3x.
@export var relief_reference: float = 10.0
## Multiplier on all relief, hills and river bed alike.
@export_range(0.0, 3.0, 0.1) var relief_exaggeration: float = 1.0
## Metres of miniature per metre of real depth below sea level. The real river
## is 3 m deep on a 1.5 km field, which at true scale is a scratch; this makes
## it a visible groove.
@export var river_relief_per_metre: float = 0.0012
## Height of the ground at real height 0, so the river bed stays above the base.
@export var ground_baseline: float = 0.016
## Hills are lifted by pow(h / relief_reference, this): below 1 so the gentle rolling
## ground still shows beside 70 m hills.
@export_range(0.3, 1.0, 0.05) var hill_curve: float = 0.7

@export_group("Table")
## Width of the carved frame round the play surface.
@export var frame_width: float = 0.07

var _token_root: Node3D
var _overlay_material: StandardMaterial3D
var _overlay_texture: Texture2D
var _heights := PackedFloat32Array()
var _built := false
var _tower_roofs: Dictionary = {}  # tower Node3D -> StandardMaterial3D
var _wood: StandardMaterial3D
var _stone_material: StandardMaterial3D
var _forest_pieces: Dictionary = {}  # ForestPatch Node3D -> Dictionary of materials


func _ready() -> void:
	_token_root = Node3D.new()
	_token_root.name = "Tokens"
	add_child(_token_root)

	_overlay_material = StandardMaterial3D.new()
	_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_overlay_material.no_depth_test = false
	_overlay_material.render_priority = 5
	_overlay_material.albedo_texture = _overlay_texture

	_stone_material = _flat_material(STONE, 0.9)
	_wood = _make_wood()
	_build_table()
	_build_tray()
	_build_collider()
	GameEvents.tower_owner_changed.connect(_on_tower_owner_changed)
	if GameEvents.has_signal("forest_burned"):
		GameEvents.connect("forest_burned", _on_forest_burned)
	_build_relief_when_ready()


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
## Bilinear on the relief grid, so it matches the mesh. Includes the river
## bed: tokens crossing the river stand on the bed under the glass. Zero until
## the relief is built.
func height_at_uv(uv: Vector2) -> float:
	if _heights.is_empty():
		return 0.0
	var n := grid_cells
	var fx := clampf(uv.x, 0.0, 1.0) * n
	var fz := clampf(uv.y, 0.0, 1.0) * n
	var ix := mini(int(fx), n - 1)
	var iz := mini(int(fz), n - 1)
	var tx := fx - ix
	var tz := fz - iz
	var stride := n + 1
	var h00 := _heights[iz * stride + ix]
	var h10 := _heights[iz * stride + ix + 1]
	var h01 := _heights[(iz + 1) * stride + ix]
	var h11 := _heights[(iz + 1) * stride + ix + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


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
	_overlay_texture = texture
	if _overlay_material != null:
		_overlay_material.albedo_texture = texture


## Number of figurine slots on the tray (at least 4).
## CONTRACT: slot indices are stable; unused ones simply stay empty.
func tray_slot_count() -> int:
	return tray_slots


## Where a figurine's base stands in slot `index`, in world space (the tray top,
## so a Figurine placed here sits on the wood). Clamped to the valid range.
func tray_slot_global(index: int) -> Vector3:
	return to_global(tray_slot_local(index))


## Same as tray_slot_global, in this node's local space.
func tray_slot_local(index: int) -> Vector3:
	var i := clampi(index, 0, tray_slots - 1)
	# 0, 1, 2, 3... -> -0.5, +0.5, -1.5, +1.5 ... slot widths from the middle.
	var rank := float(i / 2) + 0.5
	var side := -1.0 if i % 2 == 0 else 1.0
	return Vector3(_tray_x(), tray_top + 0.0016, side * rank * tray_spacing)


## Board centre in world space, for aiming the camera at it.
func centre_global() -> Vector3:
	return to_global(Vector3.ZERO)


# ---------------------------------------------------------------- table

func _build_table() -> void:
	var half := surface_size * 0.5
	var fw := frame_width
	# Core under the relief, so the miniature reads as a solid block from the side.
	_box("Core", Vector3(surface_size.x, 0.03, surface_size.y), Vector3(0, -0.013, 0), _flat_material(Color(0.25, 0.2, 0.14), 1.0))

	# Frame: four rails (long ones run the full width, so the corners are joined),
	# each a stacked moulding of a tall outer step and a lower inner lip.
	var outer_x := surface_size.x + fw * 2.0
	var outer_z := surface_size.y + fw * 2.0
	_box("RailN", Vector3(outer_x, 0.06, fw), Vector3(0, 0.0, -half.y - fw * 0.5), _wood)
	_box("RailS", Vector3(outer_x, 0.06, fw), Vector3(0, 0.0, half.y + fw * 0.5), _wood)
	_box("RailW", Vector3(fw, 0.06, surface_size.y), Vector3(-half.x - fw * 0.5, 0.0, 0), _wood)
	_box("RailE", Vector3(fw, 0.06, surface_size.y), Vector3(half.x + fw * 0.5, 0.0, 0), _wood)
	# Raised outer bead and inner lip catch the light along the frame.
	var bead := fw * 0.28
	_box("BeadN", Vector3(outer_x - bead, 0.012, bead), Vector3(0, 0.034, -half.y - fw + bead * 0.5 + 0.004), _wood)
	_box("BeadS", Vector3(outer_x - bead, 0.012, bead), Vector3(0, 0.034, half.y + fw - bead * 0.5 - 0.004), _wood)
	_box("BeadW", Vector3(bead, 0.012, outer_z - bead), Vector3(-half.x - fw + bead * 0.5 + 0.004, 0.034, 0), _wood)
	_box("BeadE", Vector3(bead, 0.012, outer_z - bead), Vector3(half.x + fw - bead * 0.5 - 0.004, 0.034, 0), _wood)

	# Corner posts with a turned finial.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var at := Vector3(sx * (half.x + fw * 0.5), 0.0, sz * (half.y + fw * 0.5))
			_box("Post", Vector3(fw * 1.25, 0.075, fw * 1.25), at + Vector3(0, 0.0075, 0), _wood)
			var ball := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = fw * 0.38
			sphere.height = fw * 0.76
			ball.mesh = sphere
			ball.material_override = _wood
			ball.position = at + Vector3(0, 0.0375 + 0.0075 + fw * 0.3, 0)
			add_child(ball)
			# Leg down to the parapet floor, 0.9 m below the board base.
			_box("Leg", Vector3(fw * 1.1, 0.88, fw * 1.1), at + Vector3(0, -0.44 - 0.03, 0), _wood)

	# Apron and stretchers under the top so the table reads as furniture.
	_box("ApronTop", Vector3(outer_x + 0.01, 0.07, outer_z + 0.01), Vector3(0, -0.06, 0), _wood)
	_box("StretcherX", Vector3(outer_x - fw, 0.04, 0.035), Vector3(0, -0.62, 0), _wood)
	_box("StretcherZ", Vector3(0.035, 0.04, outer_z - fw), Vector3(0, -0.62, 0), _wood)


func _tray_x() -> float:
	return -(surface_size.x * 0.5 + frame_width + tray_depth * 0.5)


## A shelf on two legs against the west rail, with a round recess under each
## slot. Purely visual: no collider, entirely outside the board's surface body.
func _build_tray() -> void:
	var width := tray_slots * tray_spacing + 0.04
	var x0 := _tray_x()
	var slab_h := 0.03
	_box("TrayTop", Vector3(tray_depth, slab_h, width), Vector3(x0, tray_top - slab_h * 0.5, 0), _wood)
	# Front lip, so a figurine cannot look like it hangs off the edge.
	_box("TrayLip", Vector3(0.012, 0.012, width + 0.012), Vector3(x0 - tray_depth * 0.5 + 0.006, tray_top + 0.002, 0), _wood)
	_box("TraySideN", Vector3(tray_depth, 0.012, 0.012), Vector3(x0, tray_top + 0.002, -width * 0.5 - 0.006), _wood)
	_box("TraySideS", Vector3(tray_depth, 0.012, 0.012), Vector3(x0, tray_top + 0.002, width * 0.5 + 0.006), _wood)
	for sz in [-1.0, 1.0]:
		_box("TrayLeg", Vector3(0.05, 0.88, 0.05), Vector3(x0 - tray_depth * 0.5 + 0.03, tray_top - 0.46, sz * (width * 0.5 - 0.02)), _wood)
		_box("TrayBracket", Vector3(tray_depth * 0.7, 0.03, 0.025), Vector3(x0 + 0.02, tray_top - slab_h - 0.015, sz * (width * 0.5 - 0.02)), _wood)
	var felt := _flat_material(Color(0.11, 0.14, 0.1), 1.0)
	var ring := _flat_material(Color(0.78, 0.58, 0.22), 0.4)
	for i in tray_slots:
		var at := tray_slot_local(i) - Vector3(0, 0.0016, 0)
		for pair in [[0.0345, 0.0007, ring], [0.0322, 0.0011, felt]]:
			var disc := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = pair[0]
			cyl.bottom_radius = pair[0]
			cyl.height = pair[1]
			cyl.radial_segments = 24
			cyl.rings = 1
			disc.mesh = cyl
			disc.material_override = pair[2]
			disc.position = at + Vector3(0, pair[1] * 0.5, 0)
			disc.name = "TraySlot%d" % i
			add_child(disc)
			at.y += 0.0004


func _build_collider() -> void:
	# Top sits 3 cm above the base so a surface ray lands on the relief rather
	# than slipping through the gaps between hills.
	var body := StaticBody3D.new()
	body.name = "Surface"
	body.collision_layer = SURFACE_LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var col := BoxShape3D.new()
	col.size = Vector3(surface_size.x, 0.07, surface_size.y)
	shape.shape = col
	shape.position.y = -0.005
	body.add_child(shape)
	add_child(body)


func _box(node_name: String, size: Vector3, at: Vector3, material: Material) -> void:
	var inst := MeshInstance3D.new()
	inst.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	inst.mesh = mesh
	inst.material_override = material
	inst.position = at
	add_child(inst)


static func _flat_material(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m


func _make_wood() -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.seed = 77
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([WOOD_DARK, WOOD_LIGHT])
	var tex := NoiseTexture2D.new()
	tex.width = 128
	tex.height = 128
	tex.noise = noise
	tex.color_ramp = ramp
	tex.seamless = true
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	# Object-space triplanar, stretched along one axis so the mottling reads as grain.
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(6.0, 1.0, 6.0)
	m.roughness = 0.7
	return m


# ---------------------------------------------------------------- relief

func _build_relief_when_ready() -> void:
	var terrain := ProceduralTerrain.find_in(get_tree())
	var tries := 0
	while (terrain == null or terrain.triangle_count == 0) and tries < 120:
		await get_tree().process_frame
		terrain = ProceduralTerrain.find_in(get_tree())
		tries += 1
	if terrain == null or terrain.triangle_count == 0:
		push_warning("WarBoard: no terrain to sample; the table stays flat.")
		return
	_build_relief(terrain)
	_build_bridges(terrain)
	_build_towers(terrain)
	_build_forests()
	_built = true


func _build_relief(terrain: ProceduralTerrain) -> void:
	var n := grid_cells
	var stride := n + 1
	var real := PackedFloat32Array()
	real.resize(stride * stride)
	for j in stride:
		for i in stride:
			var h := terrain.height_at(
					world_bounds.position.x + float(i) / n * world_bounds.size.x,
					world_bounds.position.y + float(j) / n * world_bounds.size.y)
			real[j * stride + i] = h

	_heights.resize(stride * stride)
	for k in real.size():
		_heights[k] = _miniature_height(real[k])
	var water_y := _miniature_height(terrain.water_level)

	var verts := PackedVector3Array()
	var over_verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	verts.resize(stride * stride)
	over_verts.resize(stride * stride)
	normals.resize(stride * stride)
	colors.resize(stride * stride)
	uvs.resize(stride * stride)
	var cell := Vector2(world_bounds.size.x / n, world_bounds.size.y / n)
	for j in stride:
		for i in stride:
			var k := j * stride + i
			var uv := Vector2(float(i) / n, float(j) / n)
			var y := _heights[k]
			verts[k] = Vector3((uv.x - 0.5) * surface_size.x, y, (uv.y - 0.5) * surface_size.y)
			over_verts[k] = Vector3(verts[k].x, maxf(y, water_y) + 0.002, verts[k].z)
			uvs[k] = uv
			# Normal from real heights, so the painted colour sees real slopes.
			var hl := real[j * stride + maxi(i - 1, 0)]
			var hr := real[j * stride + mini(i + 1, n)]
			var hd := real[maxi(j - 1, 0) * stride + i]
			var hu := real[mini(j + 1, n) * stride + i]
			var normal := Vector3(hl - hr, cell.x * 2.0, hd - hu).normalized()
			# The mesh itself is exaggerated, so shade with a flatter normal blend.
			var mesh_normal := Vector3(
					-(_heights[j * stride + mini(i + 1, n)] - _heights[j * stride + maxi(i - 1, 0)]) / (2.0 * surface_size.x / n),
					1.0,
					-(_heights[mini(j + 1, n) * stride + i] - _heights[maxi(j - 1, 0) * stride + i]) / (2.0 * surface_size.y / n)).normalized()
			normals[k] = mesh_normal
			var wx := world_bounds.position.x + uv.x * world_bounds.size.x
			var wz := world_bounds.position.y + uv.y * world_bounds.size.y
			colors[k] = _painted_color(terrain, wx, wz, real[k], normal)

	var indices := PackedInt32Array()
	var water_indices := PackedInt32Array()
	for j in n:
		for i in n:
			var a := j * stride + i
			var b := a + 1
			var c := a + stride
			var d := c + 1
			# Winding for upward-facing faces (Godot: clockwise from above is front).
			indices.append_array([a, b, c, b, d, c])
			if minf(minf(real[a], real[b]), minf(real[c], real[d])) < terrain.water_level:
				water_indices.append_array([a, b, c, b, d, c])

	var relief := MeshInstance3D.new()
	relief.name = "Relief"
	relief.mesh = _array_mesh(verts, normals, colors, uvs, indices)
	var terrain_mat := StandardMaterial3D.new()
	terrain_mat.vertex_color_use_as_albedo = true
	terrain_mat.roughness = 0.85
	relief.material_override = terrain_mat
	add_child(relief)

	if not water_indices.is_empty():
		var glass_verts := PackedVector3Array()
		glass_verts.resize(verts.size())
		var glass_normals := PackedVector3Array()
		glass_normals.resize(verts.size())
		for k in verts.size():
			glass_verts[k] = Vector3(verts[k].x, water_y, verts[k].z)
			glass_normals[k] = Vector3.UP
		var glass := MeshInstance3D.new()
		glass.name = "GlassRiver"
		glass.mesh = _array_mesh(glass_verts, glass_normals, PackedColorArray(), uvs, water_indices)
		var glass_mat := StandardMaterial3D.new()
		glass_mat.albedo_color = Color(0.14, 0.42, 0.85, 0.52)
		glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glass_mat.roughness = 0.04
		glass_mat.metallic_specular = 1.0
		glass_mat.rim_enabled = true
		glass_mat.rim = 0.3
		glass_mat.rim_tint = 0.6
		glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		glass_mat.render_priority = 1
		glass.material_override = glass_mat
		glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(glass)

	var ink := MeshInstance3D.new()
	ink.name = "InkOverlay"
	ink.mesh = _array_mesh(over_verts, normals, PackedColorArray(), uvs, indices)
	ink.material_override = _overlay_material
	ink.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ink)


func _array_mesh(verts: PackedVector3Array, normals: PackedVector3Array,
		colors: PackedColorArray, uvs: PackedVector2Array, indices: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Real terrain height -> height of the miniature above the table base.
func _miniature_height(real_h: float) -> float:
	var y := ground_baseline
	if real_h >= 0.0:
		y += pow(clampf(real_h / relief_reference, 0.0, 1.3), hill_curve) * relief_height * relief_exaggeration
	else:
		y += real_h * river_relief_per_metre * relief_exaggeration
	return maxf(y, 0.003)


## The terrain's own colouring, pushed towards a painted miniature: more
## saturated, banded in value, a pale dry-brush on the hilltops.
func _painted_color(terrain: ProceduralTerrain, x: float, z: float, h: float, normal: Vector3) -> Color:
	var c := terrain._color_at(x, z, h, normal)
	if h < terrain.water_level:
		c = c.lerp(terrain.water_color.darkened(0.55), 0.55)
	var banded := Color.from_hsv(c.h, minf(c.s * 1.15, 1.0), floorf(c.v * 7.0) / 7.0 + 0.07)
	c = c.lerp(banded, 0.4)
	c = c.lerp(Color(0.85, 0.82, 0.62), smoothstep(30.0, 90.0, h) * 0.25)
	c.a = 1.0
	return c


# ---------------------------------------------------------------- bridges

func _build_bridges(terrain: ProceduralTerrain) -> void:
	for bx in terrain.bridge_x:
		var ends := terrain.bridge_ends(bx)
		var a := uv_to_local(world_to_uv(ends[0]))
		var b := uv_to_local(world_to_uv(ends[1]))
		var deck_y := maxf(a.y, b.y) + 0.002
		var a_top := Vector3(a.x, deck_y, a.z)
		var b_top := Vector3(b.x, deck_y, b.z)
		var span := a_top.distance_to(b_top)
		# The real deck is 12 m, under 1 cm here: widened so it reads as planks.
		var width := maxf(terrain.bridge_width * surface_size.x / world_bounds.size.x, 0.014)
		var bridge := Node3D.new()
		bridge.name = "Bridge"
		bridge.position = (a_top + b_top) * 0.5
		add_child(bridge)
		bridge.look_at(to_global(b_top), Vector3.UP)
		var plank_material := _flat_material(terrain.bridge_color.lightened(0.1), 0.8)
		var planks := maxi(int(span / 0.004), 2)
		for p in planks:
			var plank := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			var seg := span / planks
			mesh.size = Vector3(width, 0.003, seg * 0.82)
			plank.mesh = mesh
			plank.material_override = plank_material
			# Local -Z is the bridge's forward after look_at.
			plank.position = Vector3(0, 0, -span * 0.5 + (p + 0.5) * seg)
			bridge.add_child(plank)
		for side in [-1.0, 1.0]:
			var rail := MeshInstance3D.new()
			var rail_mesh := BoxMesh.new()
			rail_mesh.size = Vector3(0.0018, 0.004, span)
			rail.mesh = rail_mesh
			rail.material_override = _wood
			rail.position = Vector3(side * width * 0.5, 0.003, 0)
			bridge.add_child(rail)


# ---------------------------------------------------------------- towers

func _build_towers(terrain: ProceduralTerrain) -> void:
	for node in get_tree().get_nodes_in_group("capture_towers"):
		var tower := node as Node3D
		if tower == null:
			continue
		var owner_team := int(tower.get("owner_team"))
		_make_tower_piece(tower, tower.global_position, owner_team, 1.0)
	for node in get_tree().root.find_children("*", "MainBase", true, false):
		var base := node as Node3D
		_make_tower_piece(base, base.global_position, int(base.get("team")), 1.7)


func _make_tower_piece(source: Node3D, world: Vector3, team: int, scale_factor: float) -> void:
	var piece := Node3D.new()
	piece.name = "TowerPiece"
	piece.position = uv_to_local(world_to_uv(world))
	var roof_material := _flat_material(_owner_color(team), 0.5)
	_tower_roofs[source] = roof_material
	var s := scale_factor
	_cylinder(piece, 0.0075 * s, 0.0095 * s, 0.017 * s, 0.0085 * s, _stone_material)
	_cylinder(piece, 0.0105 * s, 0.0105 * s, 0.004 * s, 0.019 * s, _stone_material)
	# Merlons round the crown.
	for m in 6:
		var ang := TAU * m / 6.0
		var block := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.004, 0.004, 0.004) * s
		block.mesh = bm
		block.material_override = _stone_material
		block.position = Vector3(cos(ang) * 0.0095 * s, 0.023 * s, sin(ang) * 0.0095 * s)
		block.rotation.y = -ang
		piece.add_child(block)
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 0.0075 * s
	cm.height = 0.012 * s
	cone.mesh = cm
	cone.material_override = roof_material
	cone.position.y = 0.027 * s
	piece.add_child(cone)
	if scale_factor > 1.2:
		# Main base: four little turrets.
		for t in 4:
			var ang := TAU * t / 4.0 + PI * 0.25
			_cylinder(piece, 0.003 * s, 0.0035 * s, 0.014 * s, 0.007 * s, _stone_material,
					Vector3(cos(ang), 0.0, sin(ang)) * 0.012 * s)
	add_child(piece)


func _cylinder(parent: Node3D, top: float, bottom: float, height: float, y: float,
		material: Material, offset: Vector3 = Vector3.ZERO) -> void:
	var inst := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 1
	inst.mesh = mesh
	inst.material_override = material
	inst.position = offset + Vector3(0, y, 0)
	parent.add_child(inst)


func _owner_color(team: int) -> Color:
	if team == NEUTRAL_OWNER:
		return STONE
	return FRIENDLY_COLOR if team == 0 else ENEMY_COLOR


func _on_tower_owner_changed(tower: Node3D, new_owner: int, _previous: int) -> void:
	var material := _tower_roofs.get(tower) as StandardMaterial3D
	if material != null:
		material.albedo_color = _owner_color(new_owner)


# ---------------------------------------------------------------- forests

## One dark-green disc plus a few tiny cone trees per patch in the "forests"
## group, read duck-typed (radius, is_burned) so this needs no ForestPatch.gd.
## Patches added after the relief is built are not shown.
func _build_forests() -> void:
	for node in get_tree().get_nodes_in_group("forests"):
		var forest := node as Node3D
		if forest == null:
			continue
		var radius := maxf(float(forest.get("radius")), 1.0)
		var r := maxf(radius * surface_size.x / world_bounds.size.x, 0.008)
		var centre := uv_to_local(world_to_uv(forest.global_position))
		var piece := Node3D.new()
		piece.name = "ForestPiece"
		piece.position = centre
		add_child(piece)

		var disc_material := _flat_material(FOREST_GROUND, 1.0)
		var disc := MeshInstance3D.new()
		var dm := CylinderMesh.new()
		dm.top_radius = r
		dm.bottom_radius = r * 1.05
		dm.height = 0.004
		dm.radial_segments = 20
		dm.rings = 1
		disc.mesh = dm
		disc.material_override = disc_material
		disc.position.y = 0.0015
		piece.add_child(disc)

		var tree_material := _flat_material(FOREST_TREE, 1.0)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.0022
		cone.height = 0.007
		cone.radial_segments = 5
		cone.rings = 1
		cone.cap_bottom = false
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = cone
		var count := clampi(int(r * r * 90000.0), 6, 120)
		mm.instance_count = count
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(forest.global_position)
		for i in count:
			var rr := sqrt(rng.randf()) * r * 0.88
			var a := rng.randf() * TAU
			var at := Vector3(cos(a) * rr, 0.0055, sin(a) * rr)
			var sc := rng.randf_range(0.8, 1.25)
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc, sc)), at))
		var trees := MultiMeshInstance3D.new()
		trees.multimesh = mm
		trees.material_override = tree_material
		piece.add_child(trees)

		_forest_pieces[forest] = {"trees": trees, "disc": disc_material}
		if bool(forest.get("is_burned")):
			_scorch_forest(forest)


func _on_forest_burned(forest: Node) -> void:
	_scorch_forest(forest)


func _scorch_forest(forest: Node) -> void:
	var piece: Dictionary = _forest_pieces.get(forest, {})
	if piece.is_empty():
		return
	(piece["trees"] as MultiMeshInstance3D).visible = false
	(piece["disc"] as StandardMaterial3D).albedo_color = FOREST_SCORCHED
