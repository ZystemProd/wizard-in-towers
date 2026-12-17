extends Node
# Headless check of SquadBanners: one banner per (team, squad) at the squad's
# centroid, none for squad -1, and removal once a squad's units are freed.
#
# Run through tests/banners_test.gd, which loads this file at runtime.

var _failures := 0


func run() -> void:
	var world := Node3D.new()
	get_tree().root.add_child(world)
	var banners := SquadBanners.new()
	world.add_child(banners)

	var a1 := _unit(world, Unit.Team.FRIENDLY, 0, Vector3(0, 0, 0))
	var a2 := _unit(world, Unit.Team.FRIENDLY, 0, Vector3(10, 0, 20))
	var b1 := _unit(world, Unit.Team.FRIENDLY, 1, Vector3(50, 0, 0))
	var e1 := _unit(world, Unit.Team.ENEMY, 0, Vector3(0, 0, -100))
	_unit(world, Unit.Team.ENEMY, -1, Vector3(9, 0, 9))

	banners.update_banners()
	_check_true("one banner per (team, squad), -1 ignored", banners.banner_count() == 3)
	var pos := banners.banner_for(Unit.Team.FRIENDLY, 0).global_position
	_check_true("banner sits over the centroid",
			pos.is_equal_approx(Vector3(5, banners.banner_height, 10)))
	_check_true("number is squad_id + 1",
			(banners.banner_for(Unit.Team.ENEMY, 0).get_node("Label") as Label3D).text == "1")

	a2.free()
	banners.update_banners()
	_check_true("banner follows the survivors",
			banners.banner_for(Unit.Team.FRIENDLY, 0).global_position.is_equal_approx(
					Vector3(0, banners.banner_height, 0)))

	a1.free()
	b1.free()
	banners.update_banners()
	await get_tree().process_frame
	_check_true("banners vanish with their squads", banners.banner_count() == 1)
	_check_true("only the enemy banner remains", banners.banner_for(Unit.Team.ENEMY, 0) != null)
	e1.free()
	banners.update_banners()
	_check_true("no units, no banners", banners.banner_count() == 0)

	print("banners_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _unit(parent: Node, team: Unit.Team, squad: int, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.team = team
	unit.squad_id = squad
	parent.add_child(unit)
	unit.global_position = at
	return unit


func _check_true(label: String, ok: bool) -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		print("  FAIL %s" % label)
		_failures += 1
