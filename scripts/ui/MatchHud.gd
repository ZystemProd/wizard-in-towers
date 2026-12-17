class_name MatchHud
extends Control
## Screen-space match readout: both tower wards along the top centre, and a
## large "Victory" / "Defeat" when the match ends.
##
## Builds every child in code, so the scene only needs one full-rect Control
## running this script under UI/HUD. Listens to GameEvents only; it knows
## nothing about towers, wards or the enemy wizard.
##
## Everything here is mouse_filter IGNORE. The HUD covers the whole screen, and
## a Control that stops the mouse would swallow battlefield clicks, so spells
## would silently fail to cast (SETUP.md §3, step 9).
##
## Screen-space is a stopgap. The diegetic version would put each ward's glow
## on its tower; until then this keeps the win condition readable.

@export_group("Ward bars")
## Width of each ward bar, in screen pixels.
@export var bar_width: float = 260.0
@export var bar_height: float = 14.0
## Matches TacticalMap's counters, so blue is yours everywhere.
@export var friendly_color: Color = Color(0.25, 0.45, 0.85)
@export var enemy_color: Color = Color(0.80, 0.22, 0.18)
@export var bar_background: Color = Color(0.0, 0.0, 0.0, 0.55)

@export_group("Match over")
@export var victory_color: Color = Color(1.0, 0.85, 0.35)
@export var defeat_color: Color = Color(0.85, 0.20, 0.15)
@export var result_font_size: int = 96

var _bars: Dictionary = {}  # Unit.Team -> ProgressBar
var _result: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	GameEvents.ward_changed.connect(_on_ward_changed)
	GameEvents.match_ended.connect(_on_match_ended)


func _build() -> void:
	var column := VBoxContainer.new()
	column.name = "Wards"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	column.grow_horizontal = Control.GROW_DIRECTION_BOTH
	column.position.y = 12.0
	column.add_theme_constant_override("separation", 6)
	add_child(column)

	# Enemy on top: it is the far tower, and the one you are trying to break.
	column.add_child(_make_row("Enemy ward", Unit.Team.ENEMY, enemy_color))
	column.add_child(_make_row("Your ward", Unit.Team.FRIENDLY, friendly_color))

	_result = Label.new()
	_result.name = "Result"
	_result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_result.add_theme_font_size_override("font_size", result_font_size)
	_result.add_theme_constant_override("outline_size", 12)
	_result.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_result.visible = false
	add_child(_result)


func _make_row(title: String, team: int, colour: Color) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)

	var label := Label.new()
	label.text = title
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.custom_minimum_size.x = 90.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	row.add_child(label)

	var bar := ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size = Vector2(bar_width, bar_height)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	# Full until the first ward_changed arrives, which is what a fresh ward is.
	bar.value = 1.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = colour
	var back := StyleBoxFlat.new()
	back.bg_color = bar_background
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", back)
	row.add_child(bar)

	_bars[team] = bar
	return row


func _on_ward_changed(team: int, current: float, maximum: float) -> void:
	var bar: ProgressBar = _bars.get(team)
	if bar == null:
		return
	bar.value = clampf(current / maximum, 0.0, 1.0) if maximum > 0.0 else 0.0


func _on_match_ended(winner: int) -> void:
	var won := winner == Unit.Team.FRIENDLY
	_result.text = "Victory" if won else "Defeat"
	_result.add_theme_color_override("font_color", victory_color if won else defeat_color)
	_result.visible = true


## The bar's current fill, 0..1. For tests.
func ward_fraction(team: int) -> float:
	var bar: ProgressBar = _bars.get(team)
	return bar.value if bar != null else -1.0


## The match-over text, or "" while the match is running. For tests.
func result_text() -> String:
	return _result.text if _result != null and _result.visible else ""
