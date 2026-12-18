class_name FigurineLibrary
extends RefCounted
## The figurines the game knows about, built once and shared. A static class
## like SpellLibrary: call FigurineLibrary.all() or get_figurine(&"footman").
##
## Numbers are the Milestone 3 decisions (DESIGN.md, 2026-12-18): Footmen 50
## mana / 15 s, Archers 60 / 20 s, both a 3 s summon delay, squads full size.

const FOOTMAN: StringName = &"footman"
const ARCHER: StringName = &"archer"

## Unit.Role values, repeated here so core does not name Unit (see FigurineData).
const ROLE_MELEE: int = 0
const ROLE_RANGED: int = 1

static var _figurines: Array[FigurineData] = []


## Every figurine, in tray order. Built lazily on first use.
static func all() -> Array[FigurineData]:
	if _figurines.is_empty():
		_build()
	return _figurines


## The figurine with `id`, or null.
static func get_figurine(id: StringName) -> FigurineData:
	for figurine in all():
		if figurine.id == id:
			return figurine
	return null


static func _build() -> void:
	var footman := FigurineData.new()
	footman.id = FOOTMAN
	footman.display_name = "Footmen"
	footman.role = ROLE_MELEE
	footman.squad_size = 10
	footman.mana_cost = 50.0
	footman.cooldown = 15.0
	footman.summon_delay = 3.0
	_figurines.append(footman)

	var archer := FigurineData.new()
	archer.id = ARCHER
	archer.display_name = "Archers"
	archer.role = ROLE_RANGED
	archer.squad_size = 8
	archer.mana_cost = 60.0
	archer.cooldown = 20.0
	archer.summon_delay = 3.0
	_figurines.append(archer)
