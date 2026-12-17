extends Node
# Headless check of the player side of capturable towers, using a fake tower
# that only has the duck-typed CaptureTower properties: teleporting to a held
# tower, refusal when not held and on cooldown, going home, the bounce home
# when the tower is lost, mana income, the map's double-click, and the HUD notice.
#
# Run through tests/teleport_test.gd, which loads this file at runtime.

const FAKE_SOURCE := """extends Node3D
var owner_team: int = -1
var capture_team: int = -1
var capture_amount: float = 0.0
var capture_radius: float = 25.0
var display_name: String = "Fake"
func stand_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, global_position + Vector3(0, 60, 0))
"""

var _failures := 0
var _requests: Array = []
var _asked: Array = []


func run() -> void:
	var events: Node = get_tree().root.get_node_or_null("GameEvents")
	if events == null:
		print("teleport_test: FAIL (GameEvents autoload missing)")
		get_tree().quit(1)
		return

	var fake_script := GDScript.new()
	fake_script.source_code = FAKE_SOURCE
	fake_script.reload()

	var rig := Node3D.new()
	rig.position = Vector3(0, 0, 200)
	get_tree().root.add_child(rig)
	var player: PlayerController = load("res://scripts/player/PlayerController.gd").new()
	player.position = Vector3(0, 62, -3)
	player.teleport_fade = 0.0
	rig.add_child(player)

	var tower: Node3D = fake_script.new()
	tower.position = Vector3(-150, 0, 70)
	tower.add_to_group("capture_towers")
	get_tree().root.add_child(tower)
	await get_tree().process_frame

	var home := player.global_position
	events.cast_failed.connect(func(_s, reason: String) -> void: _requests.append(reason))
	var hud: Control = load("res://scripts/ui/MatchHud.gd").new()
	get_tree().root.add_child(hud)

	# Neutral tower: refused, player stays.
	events.teleport_requested.emit(tower)
	_check("neutral tower refused", player.current_tower == null, true)
	_check("refusal text sent", _requests.size() == 1, true)
	_check("hud shows the refusal", hud.notice_text() != "", true)

	# Held tower: allowed.
	tower.owner_team = Unit.Team.FRIENDLY
	events.teleport_requested.emit(tower)
	_check("teleported to held tower", player.current_tower == tower, true)
	_check_v("arrived at stand transform", player.global_position, Vector3(-150, 60, 70))

	# Cooldown refuses an immediate return.
	events.teleport_requested.emit(null)
	_check("cooldown blocks the hop home", player.current_tower == tower, true)
	player._teleport_cooldown_left = 0.0
	events.teleport_requested.emit(null)
	_check("home after cooldown", player.current_tower == null, true)
	_check_v("back at the home transform", player.global_position, home)

	# Mana income: one held tower adds mana_per_held_tower on top of regen.
	player.mana = 0.0
	player._regenerate_mana(1.0)
	_check_f("regen with one tower", player.mana, player.mana_regen_per_second + player.mana_per_held_tower)

	# Losing the tower you stand on bounces you home, ignoring the cooldown.
	player._teleport_cooldown_left = 0.0
	events.teleport_requested.emit(tower)
	_check("standing on tower again", player.current_tower == tower, true)
	tower.owner_team = Unit.Team.ENEMY
	events.tower_owner_changed.emit(tower, Unit.Team.ENEMY, Unit.Team.FRIENDLY)
	_check("thrown home on loss", player.current_tower == null, true)
	_check("tower lost notice", hud.notice_text().begins_with("Tower lost"), true)

	# Map: double-click asks, single click does not.
	var map: TacticalMap = load("res://scripts/ui/TacticalMap.gd").new()
	map.sample_terrain_height = false
	map.size = Vector2(516, 516)
	map.world_bounds = Rect2(-250, -250, 500, 500)
	get_tree().root.add_child(map)
	var at := map.world_to_map(tower.global_position)
	events.teleport_requested.connect(func(t) -> void: _asked.append(t))
	_check("first click does not teleport", map.try_tower_double_click(at, 1000), false)
	_check("no request yet", _asked.size(), 0)
	_check("second click requests", map.try_tower_double_click(at + Vector2(2, 1), 1200), true)
	_check("request carried the tower", _asked.size() == 1 and _asked[0] == tower, true)
	_check("slow second click does not", map.try_tower_double_click(at, 5000), false)
	_check("bare paper is not a tower", map.try_tower_double_click(Vector2(5, 5), 5100), false)

	print("teleport_test: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _check(label: String, got: Variant, wanted: Variant) -> void:
	if got != wanted:
		_failures += 1
		print("  FAIL ", label, ": got ", got, ", wanted ", wanted)


func _check_f(label: String, got: float, wanted: float) -> void:
	if absf(got - wanted) > 0.001:
		_failures += 1
		print("  FAIL ", label, ": got ", got, ", wanted ", wanted)


func _check_v(label: String, got: Vector3, wanted: Vector3) -> void:
	if got.distance_to(wanted) > 0.01:
		_failures += 1
		print("  FAIL ", label, ": got ", got, ", wanted ", wanted)
