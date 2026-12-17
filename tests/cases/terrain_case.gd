extends Node
# Headless check of ProceduralTerrain: flat pads, a walkable battle floor, and a
# collider on layer 1 that matches height_at().
#
# Run through tests/terrain_test.gd, which loads this file at runtime.

var _failures := 0


func run() -> void:
	var terrain := ProceduralTerrain.new()
	get_tree().root.add_child(terrain)
	print("  built %d triangles in %d ms" % [terrain.triangle_count, terrain.build_ms])

	_check_true("pad under friendly tower is 0", absf(terrain.height_at(0, 200)) < 0.001)
	_check_true("pad under enemy tower is 0", absf(terrain.height_at(0, -200)) < 0.001)
	_check_true("pad edge is flat too", absf(terrain.height_at(30, 200)) < 0.001)

	# A raised pad: the y of a pad position is its height.
	terrain.pad_positions = [Vector3(0, 30, 200), Vector3(0, 0, -200)]
	_check_true("raised pad is at 30 m", absf(terrain.height_at(0, 200) - 30.0) < 0.001)
	_check_true("raised pad edge is flat", absf(terrain.height_at(30, 200) - 30.0) < 0.001)
	var steepest := 0.0
	var r := 40.0
	while r < 200.0:
		steepest = maxf(steepest, absf(terrain.height_at(0, 200 - r - 2.0) - terrain.height_at(0, 200 - r)) / 2.0)
		r += 2.0
	print("  steepest slope off a 30 m hill %.3f" % steepest)
	_check_true("hill slope is walkable (< 0.45)", steepest < 0.45)
	terrain.pad_positions = [Vector3(0, 0, 200), Vector3(0, 0, -200)]

	# Max slope on the battle floor, sampled finer than the mesh.
	var worst := 0.0
	var x := -150.0
	while x <= 150.0:
		var z := -200.0
		while z <= 200.0:
			var h := terrain.height_at(x, z)
			worst = maxf(worst, absf(terrain.height_at(x + 2, z) - h) / 2.0)
			worst = maxf(worst, absf(terrain.height_at(x, z + 2) - h) / 2.0)
			z += 4.0
		x += 4.0
	print("  max battle-floor slope %.3f" % worst)
	_check_true("battle floor slope under 0.4", worst < 0.4)

	_check_true("river bed is well under the water",
			terrain.height_at(0, terrain.river_center(0)) < terrain.water_level - 1.0)
	_check_true("open water is at least 50 m wide", terrain.water_half_width() * 2.0 > 50.0)
	# Godot culls back faces; a front face seen from above has
	# cross(b - a, c - a).y < 0, like the ground's own triangles.
	var water := terrain.get_node("Water") as MeshInstance3D
	var faces := water.mesh.get_faces()
	var up := faces.size() >= 3 and (faces[1] - faces[0]).cross(faces[2] - faces[0]).y < 0.0
	_check_true("water surface faces up (visible from the towers)", up)
	_check_true("hills close the horizon", terrain.height_at(480, 0) > 20.0)

	# Rays only see the collider once the physics space has stepped.
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := terrain.get_world_3d().direct_space_state
	for p in [Vector2(0, 200), Vector2(0, -200), Vector2(60, 40), Vector2(-120, -90),
			Vector2(0, terrain.river_center(0)), Vector2(400, 300), Vector2(-250, 10)]:
		var q := PhysicsRayQueryParameters3D.create(
				Vector3(p.x, 500, p.y), Vector3(p.x, -500, p.y), 1)
		var hit := space.intersect_ray(q)
		var want := terrain.height_at(p.x, p.y)
		var ok: bool = not hit.is_empty() and absf(hit["position"].y - want) < 0.1
		_check_true("ray at (%d, %d) hits layer 1 at height_at" % [p.x, p.y], ok)

	# Bridges: a ray over the middle lands on a deck above the water, and the
	# deck has no step a soldier could snag on along its length.
	for bx in terrain.bridge_x:
		var ends := terrain.bridge_ends(bx)
		var mid_z := terrain.river_center(bx)
		var mid := space.intersect_ray(PhysicsRayQueryParameters3D.create(
				Vector3(bx, 500, mid_z), Vector3(bx, -500, mid_z), 1))
		_check_true("bridge at x=%d: deck above the water" % bx,
				not mid.is_empty() and mid["position"].y > terrain.water_level + 1.0)
		var rise := 0.0
		var last := INF
		var z: float = ends[0].z
		while z <= ends[1].z:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
					Vector3(bx, 500, z), Vector3(bx, -500, z), 1))
			if not hit.is_empty():
				if last != INF:
					rise = maxf(rise, absf(hit["position"].y - last))
				last = hit["position"].y
			z += 0.5
		print("  bridge at x=%d: biggest rise per 0.5 m %.3f" % [bx, rise])
		_check_true("bridge at x=%d: no step along it" % bx, rise < 0.2)

	print("terrain_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _check_true(label: String, ok: bool) -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		print("  FAIL %s" % label)
		_failures += 1
