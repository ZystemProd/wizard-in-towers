class_name DebugSpawnPanel
extends PanelContainer
## Screen-corner panel for putting units on the field while testing.
##
## Deliberately NOT diegetic. The book and the map are part of the fiction and
## have to be earned; this is scaffolding, it lives in plain screen space, and
## it is meant to be deleted. Press F1 to hide it and the shot is clean.
##
## It owns no game logic at all — every button calls UnitSpawner, which is what
## real reinforcements will call too.

## The spawner that actually places units. Assign it in the scene.
@export var spawner: UnitSpawner
## Hidden at startup unless this is on. Toggle in game with `toggle_key`.
@export var start_visible: bool = true
@export var toggle_key: Key = KEY_F1
## Soldiers per spawned squad. Matches the opening deployment, so a debug
## squad reads and handles like any other on the map.
@export var squad_size: int = 3
## How many squads a shift-click spawns, for filling a field quickly.
@export var bulk_squads: int = 3
## Seconds between refreshes of the unit tally.
@export var count_interval: float = 0.25

var _role_picker: OptionButton
var _tally: Label
var _count_timer: float = 0.0


func _ready() -> void:
	_build()
	visible = start_visible
	_refresh_tally()


func _process(delta: float) -> void:
	if not visible:
		return
	_count_timer -= delta
	if _count_timer <= 0.0:
		_count_timer = count_interval
		_refresh_tally()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == toggle_key:
		visible = not visible
		get_viewport().set_input_as_handled()


# -----------------------------------------------------------------------------
# Actions
# -----------------------------------------------------------------------------

func _spawn(team: Unit.Team) -> void:
	if spawner == null:
		push_warning("DebugSpawnPanel: no UnitSpawner assigned.")
		return
	# Reading the modifier here rather than from the button signal keeps this
	# working whether the click came from the mouse or from a keyboard press.
	var squads := bulk_squads if Input.is_key_pressed(KEY_SHIFT) else 1
	var muster := spawner.friendly_muster if team == Unit.Team.FRIENDLY \
			else spawner.enemy_muster
	for i in squads:
		# Each squad gets its own spot in the muster area, so two clicks make two
		# readable groups on the map rather than one blended crowd.
		var centre := muster + Vector3(
				randf_range(-0.5, 0.5) * spawner.muster_spread.x, 0.0,
				randf_range(-0.5, 0.5) * spawner.muster_spread.y)
		spawner.deploy_squad(team, _selected_role(), squad_size, centre)
	_refresh_tally()


func _selected_role() -> Unit.Role:
	if _role_picker == null:
		return Unit.Role.MELEE
	return Unit.Role.RANGED if _role_picker.selected == 1 else Unit.Role.MELEE


func _clear() -> void:
	if spawner == null:
		return
	spawner.clear_all()
	_refresh_tally()


func _refresh_tally() -> void:
	if _tally == null or spawner == null:
		return
	_tally.text = "Friendly %d    Enemy %d" % [
		spawner.count(Unit.Team.FRIENDLY),
		spawner.count(Unit.Team.ENEMY),
	]


# -----------------------------------------------------------------------------
# Construction
# -----------------------------------------------------------------------------

func _build() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)

	var title := Label.new()
	title.text = "DEBUG   (F1)"
	title.add_theme_color_override("font_color", Color(0.72, 0.70, 0.66))
	column.add_child(title)

	_role_picker = OptionButton.new()
	_role_picker.add_item("Footman (sword)")
	_role_picker.add_item("Archer (bow)")
	_role_picker.selected = 0
	column.add_child(_role_picker)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	column.add_child(buttons)
	buttons.add_child(_button("+ Friendly", Color(0.42, 0.58, 0.86),
			func() -> void: _spawn(Unit.Team.FRIENDLY)))
	buttons.add_child(_button("+ Enemy", Color(0.86, 0.44, 0.38),
			func() -> void: _spawn(Unit.Team.ENEMY)))

	column.add_child(_button("Clear field", Color(0.75, 0.73, 0.70), _clear))

	var hint := Label.new()
	hint.text = "a squad of %d   ·   shift-click: %d squads" % [squad_size, bulk_squads]
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.62, 0.60, 0.57))
	column.add_child(hint)

	_tally = Label.new()
	column.add_child(_tally)


func _button(text: String, colour: Color, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_color_override("font_color", colour)
	button.add_theme_color_override("font_hover_color", colour.lightened(0.3))
	button.pressed.connect(action)
	return button
