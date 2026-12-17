extends Node
# Headless check that UnitSpawner deploys each side's opening army as three
# squads: ids unique across both teams, one team and one role per squad, the
# 3/3/3 split, and each squad clustered in its own patch of the muster.
# Debug-panel spawns must stay squadless.
#
# Run through tests/squad_test.gd, which loads this file at runtime.

var _failures := 0


func run() -> void:
	var spawner := UnitSpawner.new()
	spawner.footman_scene = load("res://scenes/units/Footman.tscn")
	spawner.archer_scene = load("res://scenes/units/Archer.tscn")
	get_tree().root.add_child(spawner)
	# Deploy by hand instead of waiting for the first physics frame.
	spawner.set_physics_process(false)

	var squads := spawner.deploy_opening_armies()
	_check("six squads, three a side", squads.size(), 6)

	var ids := {}
	var per_team := {Unit.Team.FRIENDLY: [], Unit.Team.ENEMY: []}
	var total := 0
	for squad in squads:
		total += squad.size()
		var first: Unit = squad[0]
		var consistent := true
		for unit: Unit in squad:
			if unit.squad_id != first.squad_id or unit.team != first.team \
					or unit.role != first.role:
				consistent = false
		_check("squad %d: one id, team and role" % first.squad_id, int(consistent), 1)
		_check("squad %d: has an id" % first.squad_id, int(first.squad_id >= 0), 1)
		var wanted_size := 10 if first.role == Unit.Role.MELEE else 8
		_check("squad %d: full strength" % first.squad_id, squad.size(), wanted_size)
		ids[first.squad_id] = true

		var centroid := Vector3.ZERO
		for unit: Unit in squad:
			centroid += unit.global_position
		centroid /= squad.size()
		var widest := 0.0
		for unit: Unit in squad:
			widest = maxf(widest, _flat(unit.global_position - centroid))
		# Half the squad_spread diagonal is the furthest a man can be placed.
		var limit := spawner.squad_spread.length()
		_check("squad %d: clustered (%.1f m)" % [first.squad_id, widest],
				int(widest <= limit), 1)
		per_team[first.team].append(centroid)

	_check("fifty-six soldiers", total, 56)
	_check("ids unique across both teams", ids.size(), 6)

	for team in per_team:
		var centres: Array = per_team[team]
		var closest := INF
		for i in centres.size():
			for j in range(i + 1, centres.size()):
				closest = minf(closest, _flat(centres[i] - centres[j]))
		_check("team %d: squads apart (%.1f m)" % [team, closest], int(closest >= 8.0), 1)

	var loose := spawner.spawn_squad(Unit.Team.FRIENDLY, Unit.Role.MELEE, 2)
	_check("debug spawns have no squad",
			int(loose.size() == 2 and loose[0].squad_id == -1 and loose[1].squad_id == -1), 1)

	print("squad_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _flat(v: Vector3) -> float:
	v.y = 0.0
	return v.length()


func _check(label: String, got: int, wanted: int) -> void:
	if got == wanted:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s: got %s, wanted %s" % [label, got, wanted])
