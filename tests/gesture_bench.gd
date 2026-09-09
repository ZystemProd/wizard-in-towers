extends SceneTree
# Temporary benchmark: synthesises realistic strokes from each spell template
# and checks the recognizer picks the right spell, then checks that random
# scribbles are rejected.

const TRIALS := 200
const THRESHOLD := 0.75
## Matches SpellbookDrawer.min_point_distance.
const MIN_POINT_DISTANCE := 4.0


func _initialize() -> void:
	seed(20260908)
	var spells := SpellLibrary.all()
	var grand_hits := 0
	var grand_total := 0
	var genuine_scores: Array[float] = []

	print("--- per-spell accuracy over %d hand-like strokes each ---" % TRIALS)
	for spell in spells:
		var hits := 0
		var lowest := 1.0
		var sum := 0.0
		var confusions := {}
		for trial in TRIALS:
			var result := GestureRecognizer.recognize(_synthesize(spell), spells)
			var got := result["spell"] as SpellData
			var score := float(result["score"])
			sum += score
			lowest = minf(lowest, score)
			if got != null and got.id == spell.id:
				genuine_scores.append(score)
				if score >= THRESHOLD:
					hits += 1
			elif got != null and got.id != spell.id:
				confusions[got.id] = int(confusions.get(got.id, 0)) + 1
		grand_hits += hits
		grand_total += TRIALS
		print("%-12s %3d/%d  mean %.3f  worst %.3f  %s" % [
			spell.id, hits, TRIALS, sum / TRIALS, lowest,
			"" if confusions.is_empty() else "confused with %s" % confusions])

	var scribble_scores: Array[float] = []
	for trial in 800:
		scribble_scores.append(float(GestureRecognizer.recognize(_scribble(), spells)["score"]))

	print("--- threshold sweep ---")
	print("thresh   recall   false-accept")
	var t := 0.70
	while t <= 0.921:
		var kept := 0
		for score in genuine_scores:
			if score >= t:
				kept += 1
		var accepted := 0
		for score in scribble_scores:
			if score >= t:
				accepted += 1
		print("  %.2f   %5.1f%%   %5.1f%%" % [t,
			100.0 * kept / genuine_scores.size(),
			100.0 * accepted / scribble_scores.size()])
		t += 0.02
	quit()


## Builds a stroke the way a hand actually draws one: dense samples along the
## template, a smooth low-frequency wobble (real tremor drifts, it does not
## jump), a little sensor noise, arbitrary position/size/angle, and finally the
## same point decimation SpellbookDrawer applies.
func _synthesize(spell: SpellData) -> PackedVector2Array:
	var pts := spell.gesture.duplicate()
	if spell.direction_invariant and randf() < 0.5:
		pts.reverse()

	var angle := randf_range(-PI, PI) if spell.rotation_invariant else randf_range(-0.25, 0.25)
	var zoom := randf_range(0.6, 2.5)
	var offset := Vector2(randf_range(-300, 300), randf_range(-300, 300))
	var wobble_amplitude := randf_range(1.0, 4.0)
	var wobble_frequency := randf_range(1.0, 3.0)
	var wobble_phase := randf_range(0.0, TAU)

	var total_steps := 0
	for i in range(1, pts.size()):
		total_steps += maxi(int(pts[i - 1].distance_to(pts[i]) / 2.0), 2)

	var raw := PackedVector2Array()
	var walked := 0
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var steps := maxi(int(a.distance_to(b) / 2.0), 2)
		var normal := (b - a).normalized().orthogonal()
		for s in steps:
			var p := a.lerp(b, float(s) / float(steps))
			var t := float(walked) / float(maxi(total_steps, 1))
			p += normal * sin(t * TAU * wobble_frequency + wobble_phase) * wobble_amplitude
			p += Vector2(randf_range(-0.6, 0.6), randf_range(-0.6, 0.6))
			raw.append(offset + p.rotated(angle) * zoom)
			walked += 1
	raw.append(offset + pts[pts.size() - 1].rotated(angle) * zoom)

	return _decimate(raw)


## A meaningless squiggle, to check the threshold rejects nonsense.
func _scribble() -> PackedVector2Array:
	var raw := PackedVector2Array()
	var cursor := Vector2(randf_range(-100, 100), randf_range(-100, 100))
	var heading := randf_range(-PI, PI)
	for i in randi_range(20, 90):
		heading += randf_range(-1.1, 1.1)
		cursor += Vector2(randf_range(3, 12), 0).rotated(heading)
		raw.append(cursor)
	return _decimate(raw)


func _decimate(raw: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([raw[0]])
	for i in range(1, raw.size()):
		if out[out.size() - 1].distance_to(raw[i]) >= MIN_POINT_DISTANCE:
			out.append(raw[i])
	return out
