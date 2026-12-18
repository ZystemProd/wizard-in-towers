extends Node
# Headless check of the Summoner (Milestone 3):
#   - FigurineLibrary holds the decided numbers
#   - origin choice: home muster, a held tower (just outside its circle, on the
#     home side), never a tower the team does not hold
#   - a summon emits squad_summon_started at once and squad_summoned after the
#     delay, with a full squad sharing the emitted squad_id, marching to the drop
#   - a tower lost during the delay sends the squad out of home instead
#   - cooldown refusal and expiry; squad cap refusal, pending summons included
#   - the FriendlyCommander leaves a summoned player squad alone, even after it
#     arrives; the EnemyCommander adopts a summoned enemy squad
#   - nothing is summoned after match_ended
#
# Time is driven by hand (Summoner.advance), so nothing here waits on frames.
# Run through tests/summon_test.gd.

var _failures := 0
var _started: Array = []
var _summoned: Array = []


func run() -> void:
	_library()

	var world := Node3D.new()
	get_tree().root.add_child(world)

	var spawner := UnitSpawner.new()
	spawner.footman_scene = load("res://scenes/units/Footman.tscn")
	spawner.archer_scene = load("res://scenes/units/Archer.tscn")
	spawner.opening_footmen = 0
	spawner.opening_archers = 0
	spawner.friendly_muster = Vector3(0, 0, 525)
	spawner.enemy_muster = Vector3(0, 0, -525)
	spawner.units_root = world
	world.add_child(spawner)

	var west := _tower(world, Vector3(-420, 0, 260))
	var centre := _tower(world, Vector3(0, 0, 0))

	var summoner := Summoner.new()
	summoner.spawner = spawner
	world.add_child(summoner)
	summoner.set_physics_process(false)

	var friendly_cmd := EnemyCommander.new()
	friendly_cmd.team = Unit.Team.FRIENDLY
	friendly_cmd.active = false
	world.add_child(friendly_cmd)
	var enemy_cmd := EnemyCommander.new()
	enemy_cmd.team = Unit.Team.ENEMY
	enemy_cmd.active = false
	world.add_child(enemy_cmd)

	GameEvents.squad_summon_started.connect(
			func(team: int, id: StringName, origin: Vector3, dest: Vector3, delay: float) -> void:
				_started.append({"team": team, "id": id, "origin": origin, "dest": dest, "delay": delay}))
	GameEvents.squad_summoned.connect(
			func(team: int, squad_id: int, id: StringName, units: Array) -> void:
				# Frozen: no floor in this test, and the order is what is checked.
				for unit in units:
					(unit as Node).set_physics_process(false)
				_summoned.append({"team": team, "squad": squad_id, "id": id, "units": units}))

	_check("in group summoner", summoner.is_in_group(Summoner.GROUP))

	# --- Origin choice ------------------------------------------------------
	var home := Vector3(0, 0, 525)
	var near_west := Vector3(-400, 0, 250)
	_check("no towers held: home muster",
			summoner.summon_origin(0, near_west).is_equal_approx(home))
	west.owner_team = Unit.Team.FRIENDLY
	var west_point := summoner.summon_origin(0, near_west)
	var off_axis := _flat(west_point - west.global_position)
	_check("held tower nearest the drop: its point (%.1f m off axis)" % off_axis,
			absf(off_axis - (west.capture_radius + summoner.tower_clearance)) < 0.01)
	_check("tower point is outside the capture circle with the squad's spread",
			off_axis - spawner.squad_spread.length() * 0.5 > west.capture_radius)
	_check("tower point is on the home side",
			_flat(west_point - home) < _flat(west.global_position - home))
	_check("drop near home still uses home",
			summoner.summon_origin(0, Vector3(30, 0, 480)).is_equal_approx(home))
	_check("the other side's tower is not ours to use",
			summoner.summon_origin(1, near_west).is_equal_approx(Vector3(0, 0, -525)))

	# --- A summon from the held tower ---------------------------------------
	_check("footman allowed", summoner.refusal(0, &"footman") == "")
	_check("summon accepted", summoner.summon(0, &"footman", near_west))
	_check("started emitted once", _started.size() == 1)
	if _started.size() == 1:
		var s: Dictionary = _started[0]
		_check("started: team, id, delay", s["team"] == 0 and s["id"] == &"footman"
				and is_equal_approx(s["delay"], 3.0))
		_check("started: origin is the tower point", (s["origin"] as Vector3).is_equal_approx(west_point))
		_check("started: destination is the drop", (s["dest"] as Vector3).is_equal_approx(near_west))
	_check("pending summon counts toward the cap", summoner.squad_count(0) == 1)
	_check("cooldown 15 s started", is_equal_approx(summoner.cooldown_remaining(0, &"footman"), 15.0))
	_check("cooldown fraction 1", is_equal_approx(summoner.cooldown_fraction(0, &"footman"), 1.0))
	_check("refusal names the cooldown (%s)" % summoner.refusal(0, &"footman"),
			summoner.refusal(0, &"footman") == "cooldown 15 s")
	_check("enemy cooldown is separate", summoner.refusal(1, &"footman") == "")

	summoner.advance(2.9)
	_check("nothing on the field before the delay", _summoned.is_empty() and spawner.count(0) == 0)
	summoner.advance(0.2)
	_check("summoned emitted after the delay", _summoned.size() == 1)
	var footmen: Array = _summoned[0]["units"] if _summoned.size() == 1 else []
	_check("ten footmen", footmen.size() == 10 and spawner.count(0) == 10)
	var squad_ok := not footmen.is_empty()
	for unit: Unit in footmen:
		squad_ok = squad_ok and unit.squad_id == _summoned[0]["squad"] and unit.team == Unit.Team.FRIENDLY \
				and unit.role == Unit.Role.MELEE and unit.has_destination()
	_check("one squad_id, team, role; all ordered", squad_ok)
	_check("squad stands at the tower point",
			_flat(_centroid(footmen) - west_point) < spawner.squad_spread.length())
	_check("squad marches to the drop", _flat(_dest_centroid(footmen) - near_west) < 0.5)
	_check("still one squad", summoner.squad_count(0) == 1)

	# --- FriendlyCommander leaves it alone ----------------------------------
	friendly_cmd.think()
	_check("FriendlyCommander keeps the summon order",
			_flat(_dest_centroid(footmen) - near_west) < 0.5)
	for unit: Unit in footmen:
		unit.stop()  # as if they had arrived
	friendly_cmd.think()
	var idle := true
	for unit: Unit in footmen:
		idle = idle and not unit.has_destination()
	_check("FriendlyCommander does not grab it after it arrives", idle)
	# Control: an unsummoned friendly squad is still run by the commander.
	var control := spawner.deploy_squad(Unit.Team.FRIENDLY, Unit.Role.MELEE, 3, Vector3(0, 0, 400))
	for unit in control:
		unit.set_physics_process(false)
	friendly_cmd.think()
	_check("control: an opening-style squad is still sent to a tower",
			control[0].has_destination() and _flat(control[0].get_destination() - centre.global_position)
			<= friendly_cmd.gather_radius + 0.1)

	# --- Tower lost during the delay ----------------------------------------
	_check("archer summon accepted", summoner.summon(0, &"archer", near_west))
	_check("archer starts at the tower point",
			(_started[_started.size() - 1]["origin"] as Vector3).is_equal_approx(west_point))
	west.owner_team = CaptureTower.NEUTRAL
	summoner.advance(3.1)
	var archers: Array = _summoned[_summoned.size() - 1]["units"]
	_check("eight archers", archers.size() == 8 and (archers[0] as Unit).role == Unit.Role.RANGED)
	_check("tower lost: archers come out of home",
			_flat(_centroid(archers) - home) < spawner.squad_spread.length())
	_check("and still march to the drop", _flat(_dest_centroid(archers) - near_west) < 0.5)

	# --- Cooldown expiry ----------------------------------------------------
	# 6.2 s have passed since the footman summon.
	summoner.advance(8.7)
	_check("footman still cooling just before 15 s", summoner.refusal(0, &"footman").begins_with("cooldown"))
	summoner.advance(0.2)
	_check("footman ready after 15 s", summoner.refusal(0, &"footman") == "")
	_check("fraction back to 0", summoner.cooldown_fraction(0, &"footman") == 0.0)

	# --- Squad cap ----------------------------------------------------------
	_check("three friendly squads living (footmen, control, archers)", summoner.squad_count(0) == 3)
	var extra := spawner.deploy_squad(Unit.Team.FRIENDLY, Unit.Role.MELEE, 2, Vector3(50, 0, 500))
	for unit in extra:
		unit.set_physics_process(false)
	_check("summon to five accepted", summoner.summon(0, &"footman", home))
	_check("five counted with one pending", summoner.squad_count(0) == 5)
	var started_before := _started.size()
	_check("cap refuses (%s)" % summoner.refusal(0, &"archer"), summoner.refusal(0, &"archer") == "squad cap")
	_check("summon at the cap returns false", not summoner.summon(0, &"archer", home))
	_check("nothing emitted for a refused summon", _started.size() == started_before)
	_check("enemy not capped by friendly squads", summoner.squad_count(1) == 0)
	summoner.advance(3.1)
	_check("still five once deployed", summoner.squad_count(0) == 5)
	for unit: Unit in control:
		unit.take_damage(10000.0)
	_check("a squad counts until its last soldier dies", summoner.squad_count(0) == 4)
	# The archer summoned 15.1 s ago is still cooling (20 s): the cap is no
	# longer the reason.
	_check("room again: refusal is the cooldown, not the cap (%s)" % summoner.refusal(0, &"archer"),
			summoner.refusal(0, &"archer").begins_with("cooldown"))

	# --- EnemyCommander adopts an enemy summon ------------------------------
	var enemy_drop := Vector3(0, 0, -100)
	_check("enemy summon accepted", summoner.summon(1, &"footman", enemy_drop))
	summoner.advance(3.1)
	var enemies: Array = _summoned[_summoned.size() - 1]["units"]
	_check("enemy squad on the field", enemies.size() == 10 and (enemies[0] as Unit).team == Unit.Team.ENEMY)
	enemy_cmd.think()
	var adopted := true
	for unit: Unit in enemies:
		var d := unit.get_destination()
		adopted = adopted and unit.has_destination() and (
				_flat(d - centre.global_position) <= enemy_cmd.gather_radius + 0.1
				or _flat(d - west.global_position) <= enemy_cmd.gather_radius + 0.1)
	_check("EnemyCommander sends the summoned squad to a tower", adopted)

	# --- Match over ---------------------------------------------------------
	_check("enemy archer summon accepted", summoner.summon(1, &"archer", enemy_drop))
	var summoned_before := _summoned.size()
	GameEvents.match_ended.emit(Unit.Team.FRIENDLY)
	summoner.advance(5.0)
	_check("pending summon dropped at match end", _summoned.size() == summoned_before)
	_check("refused after match end", summoner.refusal(1, &"footman") == "match over"
			and not summoner.summon(1, &"footman", enemy_drop))

	world.free()
	print("summon_test: %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _library() -> void:
	var footman := FigurineLibrary.get_figurine(&"footman")
	var archer := FigurineLibrary.get_figurine(&"archer")
	_check("library has footman and archer", FigurineLibrary.all().size() == 2
			and footman != null and archer != null)
	if footman == null or archer == null:
		return
	_check("footman: melee, 10, 50 mana, 15 s, 3 s", footman.role == Unit.Role.MELEE
			and footman.squad_size == 10 and footman.mana_cost == 50.0
			and footman.cooldown == 15.0 and footman.summon_delay == 3.0
			and footman.unlocked_by == &"")
	_check("archer: ranged, 8, 60 mana, 20 s, 3 s", archer.role == Unit.Role.RANGED
			and archer.squad_size == 8 and archer.mana_cost == 60.0
			and archer.cooldown == 20.0 and archer.summon_delay == 3.0
			and archer.unlocked_by == &"")


func _tower(parent: Node, at: Vector3) -> CaptureTower:
	var tower := CaptureTower.new()
	tower.starting_owner = CaptureTower.NEUTRAL
	tower.position = at
	parent.add_child(tower)
	# Ownership is set by hand here; no capture rules running.
	tower.set_physics_process(false)
	return tower


func _centroid(units: Array) -> Vector3:
	var sum := Vector3.ZERO
	for unit: Node3D in units:
		sum += unit.global_position
	return sum / maxf(1.0, units.size())


func _dest_centroid(units: Array) -> Vector3:
	var sum := Vector3.ZERO
	for unit: Unit in units:
		sum += unit.get_destination()
	return sum / maxf(1.0, units.size())


func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


func _check(label: String, ok: bool) -> void:
	if ok:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s" % label)
