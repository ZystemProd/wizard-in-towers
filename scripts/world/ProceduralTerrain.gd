class_name ProceduralTerrain
extends Node3D
## The battlefield, built in code: a 1 km height field with a flat pad under
## each tower, a walkable battle floor, a shallow river and a ring of hills.
##
## Everything is built synchronously in _ready(), so the collider is in the tree
## before the first physics frame. UnitSpawner raycasts down on that frame to
## place soldiers and would otherwise find nothing (see SETUP section 2).
##
## Replaces the Blender-made terrain.glb, whose rules it keeps (SETUP section 6):
## pads at exactly height 0, a battle floor gentle enough for units that have no
## pathfinding, and a river shallow and wide enough to wade across.

const TERRAIN_LAYER := 1

@export_group("Size")
## Side of the square terrain, centred on the origin, in metres.
@export var size: float = 1000.0
## Grid cell edge in metres. 4 m gives ~63k vertices; coarser looks faceted.
@export_range(1.0, 16.0, 0.5) var cell_size: float = 4.0
## Noise seed. The same seed always builds the same field.
@export var terrain_seed: int = 1215

@export_group("Pads")
## Centres of the flat pads, one under each tower. The **y** component is the
## pad's height: 0 for a pad on the plain, more for a tower on a hill (the home
## towers are raised so the player looks down over the field). The terrain
## eases to that height, over a wider blend the higher the pad, so the slope
## stays walkable (about 0.35 for a 30 m hill).
@export var pad_positions: Array[Vector3] = [Vector3(0, 0, 200), Vector3(0, 0, -200)]
## Radius of the fully flat part of each pad, in metres.
@export var pad_radius: float = 40.0
## Distance over which terrain eases back in beyond the pad radius.
@export var pad_blend: float = 50.0

@export_group("Shape")
## Rolling-noise amplitude on open ground, in metres, before battle-floor damping.
@export var rolling_amplitude: float = 7.0
## Half extents (x, z) of the walkable battle floor between the towers.
@export var battle_floor_half: Vector2 = Vector2(150.0, 200.0)
## Fraction of the rolling noise kept inside the battle floor. Tuned so max
## slope there stays under ~0.4.
@export_range(0.0, 1.0) var battle_floor_roughness: float = 0.08
## Height of the horizon hills at the terrain edge, in metres.
@export var hill_amplitude: float = 70.0
## Distance from the axes (Chebyshev) at which the hill ring starts rising.
@export var hill_start: float = 330.0

@export_group("River")
## Depth of the river bed below the banks, in metres.
@export var river_depth: float = 5.0
## Gaussian width of the channel, in metres. Wide keeps the banks gentle.
@export var river_width: float = 26.0
## Sideways swing of the meander, in metres.
@export var river_meander: float = 30.0
## Water surface height. Slightly below bank level, hidden where land is higher.
@export var water_level: float = -1.8

@export_group("Colours")
@export var grass_color: Color = Color(0.36, 0.55, 0.24)
@export var valley_color: Color = Color(0.20, 0.38, 0.18)
@export var hilltop_color: Color = Color(0.62, 0.66, 0.40)
@export var dirt_color: Color = Color(0.52, 0.42, 0.28)
@export var water_color: Color = Color(0.22, 0.42, 0.55, 0.78)

## Triangle count of the ground mesh, filled in by the build.
var triangle_count: int = 0
## Milliseconds the last build took.
var build_ms: int = 0

var _rolling := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _meander := FastNoiseLite.new()
var _tint := FastNoiseLite.new()


func _ready() -> void:
	build()


## Samples the same function the mesh is made from.
func height_at(x: float, z: float) -> float:
	var rolling := _rolling.get_noise_2d(x, z) * rolling_amplitude \
			+ _detail.get_noise_2d(x, z) * rolling_amplitude * 0.25
	# 0 inside the battle floor, 1 well outside it.
	var fx := absf(x) / battle_floor_half.x
	var fz := absf(z) / battle_floor_half.y
	var open := smoothstep(1.0, 2.0, maxf(fx, fz))
	rolling *= lerpf(battle_floor_roughness, 1.0, open)

	var edge := maxf(absf(x), absf(z))
	var hill_w := smoothstep(hill_start, size * 0.5, edge)
	var hills := (_hills.get_noise_2d(x, z) * 0.5 + 0.5) * hill_amplitude * hill_w * hill_w * 1.4
	hills += hill_amplitude * 0.45 * hill_w

	var dz := z - river_center(x)
	var river := -river_depth * exp(-(dz * dz) / (river_width * river_width))
	# The channel stops cutting once the hills take over.
	river *= 1.0 - hill_w

	var h := rolling + hills + river
	for pad in pad_positions:
		var d := Vector2(x - pad.x, z - pad.z).length()
		var blend := pad_blend + absf(pad.y) * 3.0
		h = lerpf(pad.y, h, smoothstep(pad_radius, pad_radius + blend, d))
	return h


## World z of the river's centre line at a given x.
func river_center(x: float) -> float:
	return sin(x * 0.011) * river_meander * 0.7 + _meander.get_noise_1d(x) * river_meander * 0.6


## Builds noise, mesh, collider and water. Safe to call again to rebuild.
func build() -> void:
	var t0 := Time.get_ticks_msec()
	for child in get_children():
		child.queue_free()
		remove_child(child)
	_setup_noise()

	var cells := int(round(size / cell_size))
	var n := cells + 1
	# A 16-bit index buffer holds 65 535 vertices. Past that Godot switches to
	# 32-bit indices, which is untested on the target GPU (an RX 5700 XT on
	# D3D12, which has been unstable here), so stay under it: 1500 m at 6 m cells
	# is 63 001 vertices. (The blue-sky playtest on 2026-12-17 turned out to be
	# the main-base banner, not this; the limit is kept as a precaution.)
	if n * n > 65535:
		push_warning("ProceduralTerrain: %d vertices is over 65535 (32-bit indices, untested here). Consider raising cell_size." % (n * n))
	var origin := -size * 0.5
	var step := size / cells

	var heights := PackedFloat32Array()
	heights.resize(n * n)
	for j in n:
		for i in n:
			heights[j * n + i] = height_at(origin + i * step, origin + j * step)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(n * n)
	normals.resize(n * n)
	colors.resize(n * n)
	for j in n:
		for i in n:
			var x := origin + i * step
			var z := origin + j * step
			var h := heights[j * n + i]
			var hl := heights[j * n + maxi(i - 1, 0)]
			var hr := heights[j * n + mini(i + 1, n - 1)]
			var hd := heights[maxi(j - 1, 0) * n + i]
			var hu := heights[mini(j + 1, n - 1) * n + i]
			var normal := Vector3(hl - hr, 2.0 * step, hd - hu).normalized()
			verts[j * n + i] = Vector3(x, h, z)
			normals[j * n + i] = normal
			colors[j * n + i] = _color_at(x, z, h, normal)

	var indices := PackedInt32Array()
	indices.resize(cells * cells * 6)
	var k := 0
	for j in cells:
		for i in cells:
			var a := j * n + i
			var b := a + 1
			var c := a + n
			var d := c + 1
			# Clockwise seen from above is front-facing in Godot.
			indices[k] = a; indices[k + 1] = b; indices[k + 2] = c
			indices[k + 3] = b; indices[k + 4] = d; indices[k + 5] = c
			k += 6
	triangle_count = cells * cells * 2

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	# The vertex-colour trap: without this the ground renders pure white.
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	mesh.surface_set_material(0, material)

	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = mesh
	add_child(ground)

	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = 1 << (TERRAIN_LAYER - 1)
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	add_child(body)

	add_child(_build_water())
	build_ms = Time.get_ticks_msec() - t0


func _setup_noise() -> void:
	_rolling.seed = terrain_seed
	_rolling.frequency = 0.004
	_rolling.fractal_octaves = 3
	_detail.seed = terrain_seed + 1
	_detail.frequency = 0.02
	_hills.seed = terrain_seed + 2
	_hills.frequency = 0.006
	_hills.fractal_octaves = 4
	_meander.seed = terrain_seed + 3
	_meander.frequency = 0.01
	_tint.seed = terrain_seed + 4
	_tint.frequency = 0.03


func _color_at(x: float, z: float, h: float, normal: Vector3) -> Color:
	var tint := _tint.get_noise_2d(x, z) * 0.5 + 0.5
	var c := grass_color.lerp(grass_color.lightened(0.18), tint)
	# Darker in valleys and on riverbanks, paler on hilltops.
	c = c.lerp(valley_color, clampf(-h / river_depth, 0.0, 1.0))
	c = c.lerp(hilltop_color, smoothstep(12.0, hill_amplitude * 0.9, h))
	# Steep ground shows bare earth.
	c = c.lerp(dirt_color, smoothstep(0.78, 0.55, normal.y) * 0.8)
	# Worn path along the tower-to-tower axis, fading out toward the hills.
	var path := smoothstep(14.0, 4.0, absf(x - river_center_axis(z)))
	var reach := absf(pad_positions[0].z) if pad_positions.size() > 0 else 200.0
	path *= smoothstep(reach * 1.4, reach * 1.1, absf(z))
	c = c.lerp(dirt_color.lerp(c, 0.25 + tint * 0.3), path * 0.85)
	return c


## The tower-to-tower axis. A straight line through the pad centres.
func river_center_axis(z: float) -> float:
	if pad_positions.size() < 2:
		return 0.0
	var a := pad_positions[0]
	var b := pad_positions[1]
	if is_equal_approx(a.z, b.z):
		return a.x
	return lerpf(a.x, b.x, (z - a.z) / (b.z - a.z))


func _build_water() -> MeshInstance3D:
	var half := size * 0.5
	var half_width := river_width * 1.6
	var segments := int(round(size / 8.0))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev_a := Vector3.ZERO
	var prev_b := Vector3.ZERO
	for s in segments + 1:
		var x := -half + size * s / segments
		var cz := river_center(x)
		var a := Vector3(x, water_level, cz - half_width)
		var b := Vector3(x, water_level, cz + half_width)
		if s > 0:
			for v in [prev_a, prev_b, a, prev_b, b, a]:
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
		prev_a = a
		prev_b = b
	var material := StandardMaterial3D.new()
	material.albedo_color = water_color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.15
	material.metallic = 0.2
	var water := MeshInstance3D.new()
	water.name = "Water"
	water.mesh = st.commit()
	water.material_override = material
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return water
