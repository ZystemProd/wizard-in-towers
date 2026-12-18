class_name ManaPool
extends Node
## The enemy wizard's mana (Milestone 3, decision 6): the same pool the player
## has, so every enemy Fireball is a squad it did not summon. EnemyWizard pays
## for casts from it and EnemyCommander (auto_summon) for figurines.
##
## The player's own mana stays in PlayerController; this node serves the enemy
## only (`World/EnemyMana`). The numbers mirror PlayerController's defaults.

## Whose pool this is: a Unit.Team value. Decides which held towers add regen.
@export var team: int = 1
## Ceiling; the pool starts full.
@export var max_mana: float = 100.0
## Base income per second.
@export var regen_per_second: float = 6.0
## Extra income per second for each CaptureTower this team owns.
@export var per_held_tower: float = 1.5

## Mana in the pool now.
var current: float = 0.0
## Mana a spender should leave untouched for the wizard's next spell. Set by
## EnemyWizard when it draws from this pool (one Fireball); EnemyCommander
## summons only above it, so figurines never starve the wizard. Zero when no
## wizard uses the pool. spend() itself ignores it: the wizard may dip into it.
var reserved: float = 0.0


func _ready() -> void:
	current = max_mana


func _physics_process(delta: float) -> void:
	advance(delta)


## Adds `delta` seconds of income. Public so tests can drive time.
func advance(delta: float) -> void:
	if delta <= 0.0 or current >= max_mana:
		return
	current = minf(max_mana, current + income_per_second() * delta)


## Base regen plus the tower bonus, per second.
func income_per_second() -> float:
	return regen_per_second + per_held_tower * held_tower_count()


func held_tower_count() -> int:
	if not is_inside_tree():
		return 0
	var held := 0
	for node in get_tree().get_nodes_in_group(CaptureTower.GROUP):
		var tower := node as CaptureTower
		if tower != null and tower.owner_team == team:
			held += 1
	return held


func can_afford(amount: float) -> bool:
	return current >= amount


## Takes `amount` and returns true, or takes nothing and returns false.
func spend(amount: float) -> bool:
	if not can_afford(amount):
		return false
	current -= amount
	return true
