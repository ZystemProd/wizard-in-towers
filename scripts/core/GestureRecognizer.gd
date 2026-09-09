class_name GestureRecognizer
extends RefCounted
## Shape matcher for mouse strokes. Pure maths: no nodes, no state.
##
## The approach is the well-known "$1 recognizer". Rather than hand-writing
## rules like "if it is closed and roundish it is a circle", we normalise both
## the player's stroke and every spell's template into the same canonical form,
## then pick whichever template sits closest to the stroke.
##
## Normalising means four steps:
##   1. RESAMPLE  - rewrite the stroke as exactly N evenly spaced points, so a
##                  slow scribble with 400 points and a quick flick with 12
##                  become directly comparable.
##   2. ROTATE    - optionally spin the stroke so its "indicative angle" points
##                  the same way every time, which makes matching angle-blind.
##   3. SCALE     - fit into a fixed box, so a small circle and a big circle
##                  score alike. Scaling is uniform (aspect ratio preserved) on
##                  purpose: that is what keeps a thin line distinct from a
##                  round circle.
##   4. TRANSLATE - centre on the origin, so where on the panel you drew it
##                  stops mattering.
##
## After that, "how similar" is just the average distance between corresponding
## points, remapped to a 0..1 score.
##
## Every function is static, so call them as GestureRecognizer.recognize(...)
## without creating an instance.

## Points every stroke is resampled to. Higher is more faithful and slower.
## 64 is plenty for shapes this simple.
const RESAMPLE_COUNT: int = 64

## Side length of the canonical box, in arbitrary units.
const NORMALIZED_SIZE: float = 100.0

## Half the diagonal of that box: the largest distance two normalised points can
## sit apart. Used to turn a raw distance into a 0..1 score.
const _HALF_DIAGONAL: float = NORMALIZED_SIZE * 0.70710678


## Compares one stroke against every candidate spell.
##
## Returns a Dictionary with:
##   "spell"  - the best matching SpellData, or null if nothing could be scored
##   "score"  - that match's confidence, 0.0 (unlike) to 1.0 (identical)
##   "scores" - every candidate as { spell_id: score }, useful for debugging
##              and for tuning the acceptance threshold
static func recognize(stroke: PackedVector2Array, candidates: Array[SpellData]) -> Dictionary:
	var result: Dictionary = {"spell": null, "score": 0.0, "scores": {}}
	if stroke.size() < 2 or candidates.is_empty():
		return result

	# Two normalisations of the same stroke: one spun to a canonical angle for
	# rotation-invariant spells, one left as drawn for spells whose orientation
	# carries meaning. Plus the same pair for the stroke walked backwards, which
	# is how a clockwise circle is matched against a counter-clockwise template.
	# All computed once here instead of once per candidate.
	var backwards_stroke := stroke.duplicate()
	backwards_stroke.reverse()
	var probe_rotated := normalize(stroke, true)
	var probe_fixed := normalize(stroke, false)
	var back_rotated := normalize(backwards_stroke, true)
	var back_fixed := normalize(backwards_stroke, false)
	if probe_rotated.is_empty():
		return result

	for spell in candidates:
		if spell == null or spell.gesture.size() < 2:
			continue
		var template := normalize(spell.gesture, spell.rotation_invariant)
		if template.is_empty():
			continue
		var score := similarity(probe_rotated if spell.rotation_invariant else probe_fixed, template)
		if spell.direction_invariant:
			var backwards := similarity(back_rotated if spell.rotation_invariant else back_fixed, template)
			score = maxf(score, backwards)
		# Point distance alone cannot tell a deliberate slash from an idle drag, so
		# temper it with how well the two shapes agree on wiggliness.
		score *= complexity_agreement(probe_rotated, template)
		result["scores"][spell.id] = score
		if score > float(result["score"]):
			result["score"] = score
			result["spell"] = spell
	return result


## Runs the full four-step normalisation. Safe to call on templates too.
static func normalize(points: PackedVector2Array, rotation_invariant: bool) -> PackedVector2Array:
	if points.size() < 2:
		return PackedVector2Array()
	var out := _resample(points, RESAMPLE_COUNT)
	if rotation_invariant:
		out = _rotate_to_zero(out)
	out = _scale_uniform(out, NORMALIZED_SIZE)
	out = _translate_to_origin(out)
	return out


## Similarity of two ALREADY NORMALISED point sets, as 0.0 to 1.0.
static func similarity(a: PackedVector2Array, b: PackedVector2Array) -> float:
	if a.size() != b.size() or a.is_empty():
		return 0.0
	var total := 0.0
	for i in a.size():
		total += a[i].distance_to(b[i])
	var average := total / float(a.size())
	return clampf(1.0 - average / _HALF_DIAGONAL, 0.0, 1.0)


## How wiggly a normalised stroke is: its total ink length divided by the
## diagonal of its bounding box. A straight line scores about 1.0, a circle
## about 2.2, a zigzag about 2.6.
##
## This is the one thing point-by-point distance is blind to. Without it a
## lazy drag across the page scores as well as a deliberate slash, because
## after centring and scaling a wandering squiggle and a straight line put
## their points in roughly the same places.
static func complexity(points: PackedVector2Array) -> float:
	var diagonal := bounding_box(points).size.length()
	if diagonal <= 0.00001:
		return 0.0
	return path_length(points) / diagonal


## 1.0 when two shapes are equally wiggly, falling towards 0.0 as they diverge.
## Used as a multiplier on the raw similarity score.
static func complexity_agreement(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var ca := complexity(a)
	var cb := complexity(b)
	var higher := maxf(ca, cb)
	if higher <= 0.00001:
		return 1.0
	return minf(ca, cb) / higher


# -----------------------------------------------------------------------------
# Normalisation steps
# -----------------------------------------------------------------------------

## Rewrites the stroke as exactly n points spread evenly along its length.
static func _resample(points: PackedVector2Array, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var total := path_length(points)
	if total <= 0.0 or n < 2:
		# Degenerate input: a tap, or a stroke that never moved. Fill with copies
		# so callers always get n points and never have to special-case this.
		for i in maxi(n, 1):
			out.append(points[0])
		return out

	var interval := total / float(n - 1)
	out.append(points[0])
	var walked := 0.0        # length consumed since the last emitted point
	var cursor := points[0]  # walks along the original polyline
	var i := 1
	while i < points.size():
		var target := points[i]
		var segment := cursor.distance_to(target)
		if walked + segment >= interval:
			# The next sample falls inside this segment. Emit it and leave the
			# cursor there, because one long segment can hold several samples.
			var t := (interval - walked) / segment
			cursor = cursor.lerp(target, t)
			out.append(cursor)
			walked = 0.0
		else:
			walked += segment
			cursor = target
			i += 1

	# Floating point drift can leave us a point short or long.
	while out.size() < n:
		out.append(points[points.size() - 1])
	if out.size() > n:
		out.resize(n)
	return out


## Spins the stroke so the centroid-to-first-point vector always aims at 0 rad.
static func _rotate_to_zero(points: PackedVector2Array) -> PackedVector2Array:
	var c := centroid(points)
	var angle := atan2(points[0].y - c.y, points[0].x - c.x)
	return _rotate_by(points, -angle)


static func _rotate_by(points: PackedVector2Array, angle: float) -> PackedVector2Array:
	var c := centroid(points)
	var out := PackedVector2Array()
	out.resize(points.size())
	for i in points.size():
		out[i] = c + (points[i] - c).rotated(angle)
	return out


## Fits the stroke into a box of side length target, keeping its aspect ratio.
##
## The original $1 recognizer stretches strokes to fill a square, which makes
## every straight line identical however it was drawn, and divides by zero on a
## perfectly axis-aligned one. Uniform scaling avoids both problems and keeps
## "long and thin" meaningfully different from "round".
static func _scale_uniform(points: PackedVector2Array, target: float) -> PackedVector2Array:
	var box := bounding_box(points)
	var longest := maxf(box.size.x, box.size.y)
	var out := PackedVector2Array()
	out.resize(points.size())
	if longest <= 0.00001:
		for i in points.size():
			out[i] = Vector2.ZERO
		return out
	var factor := target / longest
	for i in points.size():
		out[i] = (points[i] - box.position) * factor
	return out


static func _translate_to_origin(points: PackedVector2Array) -> PackedVector2Array:
	var c := centroid(points)
	var out := PackedVector2Array()
	out.resize(points.size())
	for i in points.size():
		out[i] = points[i] - c
	return out


# -----------------------------------------------------------------------------
# Geometry helpers. Public, because SpellbookDrawer reuses them for previews.
# -----------------------------------------------------------------------------

static func path_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total


static func centroid(points: PackedVector2Array) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for p in points:
		sum += p
	return sum / float(points.size())


static func bounding_box(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var lo := points[0]
	var hi := points[0]
	for p in points:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return Rect2(lo, hi - lo)


## Rescales a stroke to sit centred inside rect, preserving aspect ratio.
## Used to draw the small rune previews along the bottom of the spellbook.
static func fit_to_rect(points: PackedVector2Array, rect: Rect2, padding: float = 4.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	if points.size() < 2:
		return out
	var box := bounding_box(points)
	var usable := rect.size - Vector2(padding, padding) * 2.0
	var longest := maxf(box.size.x, box.size.y)
	if longest <= 0.00001 or usable.x <= 0.0 or usable.y <= 0.0:
		return out
	var factor := minf(usable.x, usable.y) / longest
	var scaled_size := box.size * factor
	var origin := rect.position + (rect.size - scaled_size) * 0.5
	out.resize(points.size())
	for i in points.size():
		out[i] = origin + (points[i] - box.position) * factor
	return out


# -----------------------------------------------------------------------------
# Template builders
# -----------------------------------------------------------------------------
# Templates only need enough points to describe the corners, because _resample
# fills in the rest. Coordinates live in an arbitrary 0..100 space; absolute
# scale is discarded during normalisation, so only proportions matter.

## A ring. After rotation normalisation a clockwise and a counter-clockwise
## circle are mirror images rather than matches, so give circular spells
## `direction_invariant = true` and one template here is enough.
static func make_circle(segments: int = 32, clockwise: bool = false) -> PackedVector2Array:
	var out := PackedVector2Array()
	var direction := -1.0 if clockwise else 1.0
	for i in segments + 1:
		var a := direction * TAU * float(i) / float(segments)
		out.append(Vector2(cos(a), sin(a)) * 50.0)
	return out


## A straight slash.
static func make_line() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])


## A "Z" style zigzag.
static func make_zigzag() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0, 0), Vector2(100, 0), Vector2(0, 70), Vector2(100, 70),
	])


## A closed triangle, drawn apex first.
static func make_triangle() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(50, 0), Vector2(100, 86), Vector2(0, 86), Vector2(50, 0),
	])


## A "V".
static func make_vee() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0, 0), Vector2(50, 86), Vector2(100, 0)])


# -----------------------------------------------------------------------------
# Authoring helper
# -----------------------------------------------------------------------------

## Prints a stroke as pasteable GDScript. Draw a shape you like in game with
## SpellbookDrawer.debug_print_strokes enabled, then copy the printed line into
## SpellLibrary as a new spell's gesture.
static func to_source(points: PackedVector2Array, sample_count: int = 16) -> String:
	if points.size() < 2:
		return "PackedVector2Array([])"
	var reduced := _resample(points, maxi(sample_count, 2))
	var box := bounding_box(reduced)
	var longest := maxf(maxf(box.size.x, box.size.y), 0.00001)
	var parts := PackedStringArray()
	for p in reduced:
		var q := (p - box.position) / longest * 100.0
		parts.append("Vector2(%.1f, %.1f)" % [q.x, q.y])
	return "PackedVector2Array([%s])" % ", ".join(parts)
