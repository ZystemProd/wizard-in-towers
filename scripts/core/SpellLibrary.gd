class_name SpellLibrary
extends RefCounted
## The list of spells the game knows about, built once and shared.
##
## This is a "static class": you never instantiate it, you just call
## SpellLibrary.all() or SpellLibrary.get_by_id(&"fireball"). It is not an
## autoload, because static variables already give us one shared copy.
##
## Adding a spell is three steps:
##   1. Add an id constant below.
##   2. Build a SpellData for it in _build().
##   3. Give it a gesture. Either use a GestureRecognizer.make_* helper, or run
##      the game with SpellbookDrawer.debug_print_strokes enabled, draw the
##      shape you want, and paste the printed PackedVector2Array here.
##
## Later, when a designer wants to tune costs without touching code, swap
## _build() for a scan of a res://spells/ folder full of .tres SpellData files.

const FIREBALL: StringName = &"fireball"
const SHIELD: StringName = &"shield"
const LIGHTNING: StringName = &"lightning"
const RALLY: StringName = &"rally"

static var _spells: Array[SpellData] = []


## Every registered spell. Built lazily on first use.
static func all() -> Array[SpellData]:
	if _spells.is_empty():
		_build()
	return _spells


static func get_by_id(id: StringName) -> SpellData:
	for spell in all():
		if spell.id == id:
			return spell
	return null


## Advances every cooldown. PlayerController calls this once per frame so
## cooldown state lives in one place rather than being tracked per caster.
static func tick_cooldowns(delta: float) -> void:
	for spell in all():
		if spell.cooldown_remaining > 0.0:
			spell.cooldown_remaining = maxf(0.0, spell.cooldown_remaining - delta)


static func _build() -> void:
	var fireball := SpellData.new()
	fireball.id = FIREBALL
	fireball.display_name = "Fireball"
	fireball.description = "Draw a straight slash. Lobs an explosive orb at a point on the field."
	fireball.color = Color(0.76, 0.26, 0.09)
	fireball.targeting = SpellData.Targeting.POINT
	fireball.mana_cost = 25.0
	fireball.cooldown = 2.0
	fireball.effect_radius = 6.0
	fireball.gesture = GestureRecognizer.make_line()
	# A slash means the same thing whichever way you swipe it.
	fireball.rotation_invariant = true
	fireball.direction_invariant = true

	var shield := SpellData.new()
	shield.id = SHIELD
	shield.display_name = "Shield"
	shield.description = "Draw a circle. Raises a protective dome over a patch of ground."
	shield.color = Color(0.16, 0.40, 0.62)
	shield.targeting = SpellData.Targeting.POINT
	shield.mana_cost = 40.0
	shield.cooldown = 8.0
	shield.effect_radius = 10.0
	shield.gesture = GestureRecognizer.make_circle()
	shield.rotation_invariant = true
	# Clockwise or counter-clockwise, a circle is a circle.
	shield.direction_invariant = true

	var lightning := SpellData.new()
	lightning.id = LIGHTNING
	lightning.display_name = "Lightning"
	lightning.description = "Draw a zigzag. Arcs down onto the target point."
	lightning.color = Color(0.36, 0.26, 0.58)
	lightning.targeting = SpellData.Targeting.POINT
	lightning.mana_cost = 35.0
	lightning.cooldown = 5.0
	lightning.effect_radius = 4.0
	lightning.gesture = GestureRecognizer.make_zigzag()
	lightning.rotation_invariant = true
	# A zigzag drawn backwards is a different shape, so keep stroke order.
	lightning.direction_invariant = false

	var rally := SpellData.new()
	rally.id = RALLY
	rally.display_name = "Rally"
	rally.description = "Draw a triangle, then click one of your units to steady it."
	rally.color = Color(0.62, 0.44, 0.10)
	# UNIT targeting refuses to fire unless the ray lands on a unit's collider.
	# The third mode, SpellData.Targeting.SELF, fires the instant the gesture is
	# recognised and never waits for a world click.
	rally.targeting = SpellData.Targeting.UNIT
	rally.mana_cost = 20.0
	rally.cooldown = 6.0
	rally.effect_radius = 8.0
	rally.gesture = GestureRecognizer.make_triangle()
	rally.rotation_invariant = true
	rally.direction_invariant = false

	_spells = [fireball, shield, lightning, rally]
