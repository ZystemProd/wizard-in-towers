class_name FigurineData
extends Resource
## One summonable figurine: which squad it raises, what it costs and how long
## it takes (Milestone 3). Built by FigurineLibrary; a Resource for the same
## reason SpellData is, so figurines can move to .tres files later.
##
## Holds no runtime state. Cooldowns are per team and live in the Summoner,
## because both wizards share these definitions.

@export_group("Identity")
## Stable machine name (&"footman", &"archer"). Use this in code and signals.
@export var id: StringName = &""
## Shown on the figurine's tag and in notices.
@export var display_name: String = ""

@export_group("Squad")
## A Unit.Role value (0 melee, 1 ranged). Held as an int so this file, which
## lives in scripts/core, does not name Unit: Unit uses GameEvents, and naming
## it here would break any headless --script that loads the library.
@export var role: int = 0
## Soldiers in a summoned squad. Matches the opening squads (10 / 8).
@export_range(1, 50, 1) var squad_size: int = 10

@export_group("Cost and timing")
## Paid by the caller (PlayerController or the enemy ManaPool) before summoning.
@export_range(0.0, 500.0, 1.0) var mana_cost: float = 50.0
## Seconds before the same team can summon this figurine again.
@export_range(0.0, 300.0, 0.1) var cooldown: float = 15.0
## Seconds between paying and the squad appearing at its summon point.
@export_range(0.0, 30.0, 0.1) var summon_delay: float = 3.0

@export_group("Unlock")
## Id of the CaptureTower that grants this figurine while held. Empty means
## always available. Unused in the first build (DESIGN Milestone 3, decision 3).
@export var unlocked_by: StringName = &""
