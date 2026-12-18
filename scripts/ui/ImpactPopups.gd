class_name ImpactPopups
extends CanvasLayer
## Short result labels at a Fireball's impact: "x3" in fire colour when the
## player's blast lands, a smaller muted "-2" when the enemy's hits our side.
##
## Screen-space labels re-projected from the world point every frame rather than
## Label3D: they stay a readable size at 400-1200 m without per-distance tuning
## of pixel_size, and they cannot be occluded by the smoke column.
## Listens to GameEvents only; knows nothing about the book or the map.

@export_group("Popup")
## Seconds a popup rises and fades over.
@export var lifetime: float = 1.2
## Pixels the label climbs on screen over its lifetime.
@export var rise_pixels: float = 70.0
## Font size at 100 m; scaled by 1/distance and clamped. 400 m -> ~36, 1200 m -> 22.
@export var base_font_size: float = 90.0
@export var min_font_size: int = 22
@export var max_font_size: int = 64
## Enemy-fireball losses are drawn at this fraction of the size.
@export_range(0.3, 1.0, 0.05) var enemy_scale: float = 0.7
## Colour of the "-N" loss popup.
@export var loss_color: Color = Color(0.65, 0.4, 0.38)

var camera: Camera3D = null
var _popups: Array[Dictionary] = []


func _ready() -> void:
	layer = 20
	GameEvents.fireball_detonated.connect(_on_fireball_detonated)


func _on_fireball_detonated(position: Vector3, _radius: float, caster_team: int,
		hits: int, kills: int) -> void:
	if hits <= 0 or camera == null:
		return
	var friendly := caster_team == Unit.Team.FRIENDLY
	var text := ""
	var colour := loss_color
	var shrink := enemy_scale
	if friendly:
		text = "x%d" % (kills if kills > 0 else hits)
		var spell := SpellLibrary.get_by_id(SpellLibrary.FIREBALL)
		colour = spell.color.lightened(0.35) if spell != null else Color(1.0, 0.55, 0.2)
		shrink = 1.0
	else:
		# The enemy's blast is only a loss if it touched our side; the caller
		# reports hits on whoever it hit, so show the number as a loss either way.
		text = "-%d" % (kills if kills > 0 else hits)

	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", colour)
	label.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	var dist := maxf(camera.global_position.distance_to(position), 1.0)
	var font_size := clampi(roundi(base_font_size * 100.0 / dist * shrink * 3.0),
			roundi(min_font_size * shrink), roundi(max_font_size * shrink))
	label.add_theme_font_size_override("font_size", font_size)
	add_child(label)
	_popups.append({"label": label, "world": position + Vector3(0, 3.0, 0), "age": 0.0})


func _process(delta: float) -> void:
	for i in range(_popups.size() - 1, -1, -1):
		var p := _popups[i]
		var label := p["label"] as Label
		p["age"] = float(p["age"]) + delta
		var t := float(p["age"]) / lifetime
		var world := p["world"] as Vector3
		if t >= 1.0 or camera == null:
			label.queue_free()
			_popups.remove_at(i)
			continue
		if camera.is_position_behind(world):
			label.visible = false
			continue
		label.visible = true
		var screen := camera.unproject_position(world)
		# Pop in fast, then drift up and fade over the second half.
		screen.y -= rise_pixels * (1.0 - pow(1.0 - t, 2.0))
		label.reset_size()
		label.position = screen - label.size * 0.5
		label.modulate.a = 1.0 if t < 0.5 else 1.0 - (t - 0.5) * 2.0
