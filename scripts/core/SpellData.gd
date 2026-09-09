class_name SpellData
extends Resource
## One spell: its identity, its cost, how it is targeted, and the drawn
## gesture that arms it.
##
## This extends Resource rather than being a plain Dictionary so that later you
## can right-click in the FileSystem dock > New Resource > SpellData and author
## spells as `.tres` files that a designer can tweak without touching code.
## For now SpellLibrary builds them in GDScript, which is easier to read.

## How the player picks where the spell lands.
enum Targeting {
	## Needs a click in the 3D view; the ray hit point is the target.
	POINT,
	## Needs a click in the 3D view that lands on a unit's collider.
	UNIT,
	## Fires the moment the gesture is recognised; no world click needed.
	SELF,
}

@export_group("Identity")
## Stable machine name. Use this in code and save files, never `display_name`.
@export var id: StringName = &""
@export var display_name: String = "Unnamed Spell"
@export_multiline var description: String = ""
## Tints the ink trail, the map marker and the reticle while this spell is armed.
@export var color: Color = Color.WHITE

@export_group("Casting")
@export var targeting: Targeting = Targeting.POINT
@export_range(0.0, 500.0, 1.0) var mana_cost: float = 20.0
@export_range(0.0, 120.0, 0.1) var cooldown: float = 3.0
## Radius of effect in metres. Drawn as a ring on the ground preview.
@export_range(0.0, 100.0, 0.1) var effect_radius: float = 4.0

@export_group("Gesture")
## The ideal stroke, as raw 2D points in any coordinate space and any scale.
## GestureRecognizer normalises both this and the player's stroke before
## comparing them, so only the *shape* matters here.
@export var gesture: PackedVector2Array = PackedVector2Array()
## When true the stroke matches at any angle (good for circles and slashes).
## Turn it off for shapes whose orientation is part of their identity.
@export var rotation_invariant: bool = true
## When true the stroke also matches drawn backwards. Enable for symmetric
## shapes like circles, where clockwise and counter-clockwise should both work;
## leave off for shapes with a deliberate stroke order.
@export var direction_invariant: bool = false

## Runtime-only: seconds remaining before this spell can be cast again.
## Not exported, so it never gets written into a saved `.tres`.
var cooldown_remaining: float = 0.0

func is_ready() -> bool:
	return cooldown_remaining <= 0.0


func needs_world_target() -> bool:
	return targeting != Targeting.SELF
