extends Node
# Headless check of Fireball feedback (DESIGN.md, "Feedback pass 1"):
#   - the player's Fireball emits fireball_detonated exactly once on landing,
#     with the right position, radius, caster team, hits and kills
#   - the enemy wizard's Fireball does the same for the player's units
#   - a Fireball spawns no sphere flash (FireballImpactFx draws it); Lightning
#     still does
#   - a soldier killed by the blast is flung up and outward, then freed
#   - Unit.knock_back shoves a living soldier away from the blast over a few
#     metres, then stops, without sinking him through the ground
#
# Run through tests/fireball_feel_test.gd, which loads this file at runtime.

var _failures := 0
var _events: Array = []


func run() -> void:
	GameEvents.fireball_detonated.connect(
			func(at: Vector3, radius: float, team: int, hits: int, kills: int) -> void:
				_events.append([at, radius, team, hits, kills]))

	var world := Node3D.new()
	get_tree().root.add_child(world)
	var effects := SpellEffects.new()
	world.add_child(effects)
	# No camera: the ball launches from 60 m above the target and still lands.

	var fireball := SpellLibrary.get_by_id(SpellLibrary.FIREBALL)
	var lightning := SpellLibrary.get_by_id(SpellLibrary.LIGHTNING)
	var radius := fireball.effect_radius

	# --- Player Fireball ----------------------------------------------------
	var centre := Vector3(0, 0, 0)
	var doomed := _unit(world, Unit.Team.ENEMY, centre + Vector3(0.5, 0, 0))
	doomed.health = 5.0
	var hurt := _unit(world, Unit.Team.ENEMY, centre + Vector3(-1.0, 0, 0))
	var also_hurt := _unit(world, Unit.Team.ENEMY, centre + Vector3(0, 0, 1.0))
	var outside := _unit(world, Unit.Team.ENEMY, centre + Vector3(radius + 5.0, 0, 0))
	var own := _unit(world, Unit.Team.FRIENDLY, centre + Vector3(0, 0, -1.0))

	GameEvents.spell_cast.emit(fireball, centre, null)
	_check("nothing emitted at cast time", _events.size(), 0)
	await get_tree().create_timer(2.8).timeout

	_check("player blast emitted once", _events.size(), 1)
	if _events.size() >= 1:
		var e: Array = _events[0]
		_check("position is the target", int((e[0] as Vector3).distance_to(centre) < 0.01), 1)
		_check("radius is the spell's", int(is_equal_approx(e[1], radius)), 1)
		_check("caster team is FRIENDLY", e[2], Unit.Team.FRIENDLY)
		_check("hits counts the three enemies inside", e[3], 3)
		_check("kills counts the one that died", e[4], 1)
	_check("outside unit untouched", int(outside.health == outside.max_health), 1)
	_check("own unit untouched", int(own.health == own.max_health), 1)
	_check("no sphere flash for Fireball", _flash_count(effects), 0)

	# The fling began at the blast, ~0.6 s ago, so the body is mid-arc or just
	# down. Check where it went from the stored start.
	_check("doomed soldier is dead", int(doomed.is_dead()), 1)
	var flung_out := is_instance_valid(doomed) \
			and Vector2(doomed.global_position.x, doomed.global_position.z).length() > 3.0
	_check("killed soldier flung outward", int(flung_out), 1)

	# --- Fling arc shape, sampled on a fresh kill ---------------------------
	var victim := _unit(world, Unit.Team.ENEMY, Vector3(200, 0, 0))
	victim.health = 1.0
	var peak_y := 0.0
	victim.take_damage(10.0)
	victim.knock_back(Vector3(198, 0, 0), 1.0)
	var t := 0.0
	while t < victim.fling_duration and is_instance_valid(victim):
		await get_tree().process_frame
		t += get_process_delta_time()
		peak_y = maxf(peak_y, victim.global_position.y)
	_check("fling rises well above the ground", int(peak_y > victim.fling_height * 0.8), 1)
	await get_tree().create_timer(0.1).timeout
	_check("fling lands back at ground height",
			int(is_instance_valid(victim) and absf(victim.global_position.y) < 0.3), 1)
	_check("fling carried him away from the blast",
			int(is_instance_valid(victim) and victim.global_position.x > 205.0), 1)
	var late := _unit(world, Unit.Team.ENEMY, Vector3(300, 0, 0))
	late.health = 1.0
	late.take_damage(10.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var late_pos := late.global_position
	late.knock_back(Vector3(298, 0, 0), 1.0)
	await get_tree().create_timer(0.3).timeout
	_check("knock_back on an older corpse does nothing",
			int(is_instance_valid(late) and late.global_position.x <= late_pos.x + 0.01), 1)
	await get_tree().create_timer(2.8).timeout
	_check("flung body is freed like any corpse", int(is_instance_valid(victim)), 0)

	# --- Enemy Fireball -----------------------------------------------------
	_events.clear()
	var enemy_target := Vector3(0, 0, 150)
	var a := _unit(world, Unit.Team.FRIENDLY, enemy_target + Vector3(1, 0, 0))
	var b := _unit(world, Unit.Team.FRIENDLY, enemy_target + Vector3(-1, 0, 0))
	a.health = 5.0
	b.health = 5.0
	var c := _unit(world, Unit.Team.FRIENDLY, enemy_target + Vector3(0, 0, 2))
	var spared := _unit(world, Unit.Team.ENEMY, enemy_target)
	GameEvents.enemy_spell_cast.emit(fireball, enemy_target)
	_check("enemy blast emitted once", _events.size(), 1)
	if _events.size() >= 1:
		var e: Array = _events[0]
		_check("enemy caster team is ENEMY", e[2], Unit.Team.ENEMY)
		_check("enemy hits counts three friendlies", e[3], 3)
		_check("enemy kills counts two", e[4], 2)
	_check("enemy blast damaged the survivor", int(c.health < c.max_health and not c.is_dead()), 1)
	_check("enemy blast spares its own side", int(spared.health == spared.max_health), 1)
	_check("no sphere flash for enemy Fireball", _flash_count(effects), 0)

	# --- Lightning still flashes --------------------------------------------
	GameEvents.spell_cast.emit(lightning, Vector3(-200, 0, 0), null)
	_check("Lightning still spawns its sphere", _flash_count(effects), 1)
	_check("Lightning emits no fireball_detonated", _events.size(), 1)

	# --- Knock-back on a living soldier, on a real floor --------------------
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	world.add_child(floor_body)
	floor_body.global_position = Vector3(0, -0.5, -400)

	var walker := _unit(world, Unit.Team.FRIENDLY, Vector3(5, 0.05, -400), true)
	await get_tree().create_timer(0.3).timeout  # settle on the floor
	var before := walker.global_position
	walker.knock_back(Vector3(0, 0, -400), 1.0)
	_check("knock_back is active at once", int(walker.is_knocked_back()), 1)
	await get_tree().create_timer(0.15).timeout
	var moving_x := walker.global_position.x
	_check("pushed away from the blast", int(moving_x > before.x + 0.5), 1)
	await get_tree().create_timer(0.5).timeout
	_check("knock_back has ended", int(walker.is_knocked_back()), 0)
	var stopped := walker.global_position
	var shove := stopped.x - before.x
	_check("shove is a few metres (2.5-5 m), got %.2f" % shove, int(shove > 2.5 and shove < 5.0), 1)
	_check("shove stays on the ground plane", int(absf(stopped.z - before.z) < 0.05), 1)
	_check("not pushed through the floor", int(stopped.y > -0.1), 1)
	await get_tree().create_timer(0.3).timeout
	_check("stays put after the shove",
			int(walker.global_position.distance_to(stopped) < 0.05), 1)

	print("fireball_feel_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


## Spheres SpellEffects has spawned and not yet freed.
func _flash_count(effects: Node) -> int:
	var n := 0
	for child in effects.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh is SphereMesh:
			n += 1
	return n


## A bare Unit. Frozen unless `physics` is set: with no floor it would fall
## away from the blast. A physical one gets a capsule so it stands on a floor.
func _unit(parent: Node, team: Unit.Team, at: Vector3, physics: bool = false) -> Unit:
	var unit := Unit.new()
	unit.team = team
	unit.auto_engage = false
	if physics:
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.4
		capsule.height = 1.8
		shape.shape = capsule
		shape.position = Vector3.UP * 0.9
		unit.add_child(shape)
	parent.add_child(unit)
	unit.global_position = at
	unit.set_physics_process(physics)
	return unit


func _check(label: String, got: int, wanted: int) -> void:
	if got == wanted:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
