class_name SpellbookDrawer
extends Control
## The left-hand spellbook page. Captures a mouse stroke, draws it as ink, and
## hands it to GestureRecognizer to be identified.
##
## Everything is drawn in _draw() rather than with a Line2D. For a single stroke
## that is redrawn every frame this is simpler: no node churn, and the ink,
## the rune previews and the status text all live in one place with a shared
## coordinate space.
##
## Coordinates: _gui_input gives positions already local to this Control, so the
## stroke needs no conversion before being drawn or recognised.

@export_group("Capture")
## Points closer together than this are dropped. Keeps strokes small without
## visibly changing their shape.
@export var min_point_distance: float = 4.0
## Strokes shorter than this (total ink length, in pixels) are treated as a
## stray click rather than a gesture.
@export var min_stroke_length: float = 40.0
## How confident a match must be to count. Lower it if good strokes get
## rejected, raise it if unrelated scribbles trigger spells. The score of every
## attempt is printed under the page, so you can tune against real strokes.
##
## 0.80 comes from tests/gesture_bench.gd, which scores 800 synthetic hand-like
## strokes against 800 random scribbles:
##     threshold   recall   false accepts
##       0.74      100.0%       4.8%
##       0.80      100.0%       1.6%
##       0.84      100.0%       0.5%
##       0.90       98.3%       0.1%
## Re-run that benchmark after adding a spell; a new template can eat into a
## neighbour's margin.
@export_range(0.0, 1.0, 0.01) var min_match_score: float = 0.80
## Seconds the finished stroke lingers on the page before fading away.
@export var linger_time: float = 1.2
## Seconds of the "rune took" snap: the stroke flashes in the spell's colour,
## pulls toward a clean line and the page glows. Purely visual; the next stroke
## can start at once and cancels it.
@export var snap_time: float = 0.25
## Seconds of the softer fizzle on a rejected stroke.
@export var fizzle_time: float = 0.3

@export_group("Appearance")
## Parchment. The page is lit by the scene, so keep it bright enough to read
## against a sunset sky.
@export var background_color: Color = Color(0.76, 0.70, 0.57)
## Tooled leather edge of the page.
@export var border_color: Color = Color(0.42, 0.30, 0.18)
## Iron-gall ink, not glowing UI cyan.
@export var ink_color: Color = Color(0.16, 0.12, 0.10)
## Handwritten notes in the margin.
@export var text_color: Color = Color(0.30, 0.22, 0.15)
@export var ink_width: float = 4.0
## Draw the known runes along the bottom as a reminder of what can be cast.
@export var show_rune_previews: bool = true
@export var rune_preview_height: float = 56.0

@export_group("Debug")
## Prints each finished stroke as pasteable GDScript, for authoring new
## gesture templates. See GestureRecognizer.to_source().
@export var debug_print_strokes: bool = false

var _stroke: PackedVector2Array = PackedVector2Array()
var _drawing: bool = false
var _linger_remaining: float = 0.0
var _matched: SpellData = null
var _last_score: float = 0.0
var _status: String = "Draw a rune"
var _prepared: SpellData = null
## Seconds left of the snap / fizzle animation, and the clean version of the
## stroke the snap settles toward.
var _snap_left: float = 0.0
var _fizzle_left: float = 0.0
var _clean_stroke: PackedVector2Array = PackedVector2Array()


func _ready() -> void:
	# STOP means clicks land here and never reach PlayerController, which is
	# what keeps drawing a rune from also firing a spell into the battlefield.
	mouse_filter = Control.MOUSE_FILTER_STOP
	GameEvents.spell_prepared.connect(_on_spell_prepared)
	GameEvents.spell_cleared.connect(_on_spell_cleared)
	GameEvents.cast_failed.connect(_on_cast_failed)


func _process(delta: float) -> void:
	if _snap_left > 0.0 or _fizzle_left > 0.0:
		_snap_left = maxf(0.0, _snap_left - delta)
		_fizzle_left = maxf(0.0, _fizzle_left - delta)
		queue_redraw()
	if _linger_remaining <= 0.0:
		return
	_linger_remaining -= delta
	if _linger_remaining <= 0.0:
		_stroke.clear()
		_matched = null
	queue_redraw()


## True while a stroke is in progress. PlayerController asks this so the
## spellbook keeps focus even if the cursor wanders off the page mid-stroke.
func is_capturing() -> bool:
	return _drawing


## Throws away the current stroke without attempting recognition.
func clear() -> void:
	_stroke.clear()
	_drawing = false
	_matched = null
	_linger_remaining = 0.0
	_status = "Draw a rune"
	queue_redraw()


# -----------------------------------------------------------------------------
# Input
# -----------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				_begin_stroke(button.position)
			elif _drawing:
				_end_stroke()
			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			clear()
			accept_event()

	elif event is InputEventMouseMotion and _drawing:
		_add_point((event as InputEventMouseMotion).position)
		accept_event()


func _begin_stroke(at: Vector2) -> void:
	_drawing = true
	_matched = null
	_linger_remaining = 0.0
	_stroke = PackedVector2Array([at])
	_snap_left = 0.0
	_fizzle_left = 0.0
	_status = "..."
	GameEvents.gesture_started.emit()
	queue_redraw()


func _add_point(at: Vector2) -> void:
	if _stroke.is_empty():
		_stroke.append(at)
	elif _stroke[_stroke.size() - 1].distance_to(at) >= min_point_distance:
		_stroke.append(at)
		GameEvents.gesture_updated.emit(_stroke.size())
	queue_redraw()


func _end_stroke() -> void:
	_drawing = false

	if GestureRecognizer.path_length(_stroke) < min_stroke_length:
		_reject(0.0, "too short")
		return

	if debug_print_strokes:
		print("[Spellbook] ", GestureRecognizer.to_source(_stroke))

	var result := GestureRecognizer.recognize(_stroke, SpellLibrary.all())
	var spell := result["spell"] as SpellData
	_last_score = float(result["score"])

	if spell == null or _last_score < min_match_score:
		_reject(_last_score, "no match")
		return

	_matched = spell
	_linger_remaining = linger_time
	_status = "%s (%d%%)" % [spell.display_name, roundi(_last_score * 100.0)]
	_snap_left = snap_time
	_clean_stroke = _smooth(_stroke, 9)
	GameEvents.gesture_recognized.emit(spell, _last_score)
	queue_redraw()


func _reject(score: float, reason: String) -> void:
	_last_score = score
	_matched = null
	_linger_remaining = linger_time * 0.5
	if reason != "too short":
		_fizzle_left = fizzle_time
	_status = "%s (%d%%)" % [reason, roundi(score * 100.0)]
	GameEvents.gesture_rejected.emit(score)
	queue_redraw()


# -----------------------------------------------------------------------------
# GameEvents reactions
# -----------------------------------------------------------------------------

func _on_spell_prepared(spell: SpellData) -> void:
	_prepared = spell
	_status = "%s ready - click the field" % spell.display_name
	queue_redraw()


func _on_spell_cleared() -> void:
	_prepared = null
	_status = "Draw a rune"
	queue_redraw()


func _on_cast_failed(_spell: SpellData, reason: String) -> void:
	_status = reason
	queue_redraw()


# -----------------------------------------------------------------------------
# Drawing
# -----------------------------------------------------------------------------

func _draw() -> void:
	var page := Rect2(Vector2.ZERO, size)
	draw_rect(page, background_color, true)

	# A prepared spell tints the border, so the armed state is readable from
	# the corner of the eye while the player is looking at the battlefield.
	var frame := border_color if _prepared == null else _prepared.color
	draw_rect(page, frame, false, 2.0)

	# Runes and status sit along the TOP of the page: the left hand grips the
	# lower-left corner, and anything down there would be hidden behind fingers.
	var runes_height := rune_preview_height if show_rune_previews else 0.0
	if show_rune_previews:
		_draw_rune_previews(Rect2(Vector2.ZERO, Vector2(size.x, runes_height)))

	_draw_feedback_glow(page)
	_draw_ink()
	_draw_status(Vector2(12.0, runes_height + 20.0))


func _draw_ink() -> void:
	if _stroke.size() < 2:
		return
	# Fade the stroke out over its linger time. While drawing, full opacity.
	var alpha := 1.0
	if not _drawing and linger_time > 0.0 and _linger_remaining > 0.0:
		alpha = clampf(_linger_remaining / linger_time, 0.0, 1.0)

	var colour := ink_color if _matched == null else _matched.color
	colour.a *= alpha
	var points := _stroke
	var width := ink_width
	if _snap_left > 0.0 and _clean_stroke.size() == _stroke.size():
		# t runs 0 -> 1 over the snap. The stroke eases onto its smoothed form
		# and the line swells then settles, which reads as a click into place.
		var t := 1.0 - _snap_left / maxf(snap_time, 0.001)
		var settle := 1.0 - pow(1.0 - t, 3.0)
		points = PackedVector2Array()
		for i in _stroke.size():
			points.append(_stroke[i].lerp(_clean_stroke[i], settle))
		width = ink_width * (1.0 + 1.2 * sin(t * PI))
		draw_polyline(points, Color(colour, 0.35 * (1.0 - t)), width * 3.0, true)
		colour = colour.lightened(0.35 * (1.0 - t))
	elif _fizzle_left > 0.0 and not _stroke.is_empty():
		# A rejected stroke shivers and drains to grey-red, then lingers as usual.
		var t := 1.0 - _fizzle_left / maxf(fizzle_time, 0.001)
		colour = colour.lerp(Color(0.55, 0.25, 0.22, colour.a), 0.6)
		points = PackedVector2Array()
		var amp := 3.0 * (1.0 - t)
		for i in _stroke.size():
			points.append(_stroke[i] + Vector2(sin(t * 60.0 + i * 0.7) * amp, 0.0))
	draw_polyline(points, colour, width, true)

	# Mark the start of the stroke, which makes stroke-order mistakes obvious
	# on gestures where direction matters (the zigzag, for instance).
	draw_circle(points[0], ink_width * 0.9, Color(colour, colour.a * 0.7))


func _draw_status(at: Vector2) -> void:
	var font := get_theme_default_font()
	if font == null:
		return
	var font_size := get_theme_default_font_size()
	draw_string(font, at, _status, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20.0, font_size,
			text_color)


## Draws every known spell as a small glyph in a row, so the player can learn
## the shapes without a separate tutorial. The glyph is the spell's own gesture
## template rescaled, so it can never drift out of sync with what is recognised.
func _draw_rune_previews(area: Rect2) -> void:
	var spells := SpellLibrary.all()
	if spells.is_empty():
		return

	var cell_width := area.size.x / float(spells.size())
	var font := get_theme_default_font()
	var font_size := maxi(get_theme_default_font_size() - 3, 8)

	for i in spells.size():
		var spell := spells[i]
		var cell := Rect2(area.position + Vector2(cell_width * i, 0.0),
				Vector2(cell_width, area.size.y))
		var glyph_box := Rect2(cell.position, Vector2(cell.size.x, cell.size.y - 14.0))

		var on_cooldown := not spell.is_ready()
		var tint := spell.color
		if on_cooldown:
			tint = tint.darkened(0.55)
		if _prepared == spell:
			draw_rect(cell.grow(-2.0), Color(spell.color, 0.18), true)

		var glyph := GestureRecognizer.fit_to_rect(spell.gesture, glyph_box, 12.0)
		if glyph.size() >= 2:
			draw_polyline(glyph, tint, 2.0, true)

		if font != null:
			var label := spell.display_name
			if on_cooldown:
				label = "%.1fs" % spell.cooldown_remaining
			draw_string(font, cell.position + Vector2(4.0, cell.size.y - 2.0), label,
					HORIZONTAL_ALIGNMENT_CENTER, cell.size.x - 8.0, font_size, tint)


## A brief tint across the page: the spell's colour on a snap, muted red on a
## fizzle. Drawn under the ink so the stroke stays readable.
func _draw_feedback_glow(page: Rect2) -> void:
	if _snap_left > 0.0 and _matched != null:
		var k := _snap_left / maxf(snap_time, 0.001)
		draw_rect(page, Color(_matched.color, 0.28 * k), true)
		draw_rect(page.grow(-1.0), Color(_matched.color, 0.9 * k), false, 5.0)
	elif _fizzle_left > 0.0:
		var k := _fizzle_left / maxf(fizzle_time, 0.001)
		draw_rect(page, Color(0.45, 0.2, 0.18, 0.16 * k), true)


## Moving average with the endpoints pinned, so the stroke keeps its extent.
static func _smooth(points: PackedVector2Array, window: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := points.size()
	var half := window / 2
	for i in n:
		var lo := maxi(0, i - half)
		var hi := mini(n - 1, i + half)
		var sum := Vector2.ZERO
		for j in range(lo, hi + 1):
			sum += points[j]
		out.append(sum / float(hi - lo + 1))
	if n > 0:
		out[0] = points[0]
		out[n - 1] = points[n - 1]
	return out
