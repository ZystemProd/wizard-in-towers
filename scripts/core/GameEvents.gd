extends Node
## Global signal bus. Registered as an autoload singleton named `GameEvents`,
## so every script can reach it by that name without holding a reference.
##
## Why a bus? The three interface panels (spellbook, world view, tactical map)
## should not know about each other. The spellbook only announces "the player
## drew a circle"; it does not care that a PlayerController is listening, or
## that a HUD wants to show a label. This keeps each panel replaceable and
## testable on its own.
##
## Rule of thumb: use signals for *notifications* (something happened) and
## direct method calls for *commands* (do this now).

# --- Spellbook / gesture recognition -----------------------------------------

## The player pressed the mouse down inside the spellbook and started a stroke.
signal gesture_started()

## Emitted while drawing, roughly once per captured point. Useful for VFX/audio.
signal gesture_updated(point_count: int)

## A finished stroke matched a known spell above the confidence threshold.
signal gesture_recognized(spell: SpellData, score: float)

## A finished stroke did not match anything. `best_score` is the closest miss,
## which is handy for tuning `SpellbookDrawer.min_match_score`.
signal gesture_rejected(best_score: float)

# --- Spell state -------------------------------------------------------------

## A spell is now armed and waiting for the player to pick a target.
signal spell_prepared(spell: SpellData)

## The armed spell was dropped (cast, cancelled, or timed out).
signal spell_cleared()

## The player committed the armed spell at a point in the 3D battlefield.
## `target_collider` is the body the ray hit (terrain, a unit, ...) or null.
signal spell_cast(spell: SpellData, target_position: Vector3, target_collider: Node)

## A cast attempt failed. `reason` is a short human-readable string, e.g.
## "not enough mana", "no valid target".
signal cast_failed(spell: SpellData, reason: String)

## Mana pool changed. Emitted by PlayerController.
signal mana_changed(current: float, maximum: float)

# --- Focus -------------------------------------------------------------------

## The active interface area changed. Values are `PlayerController.Focus`.
signal focus_changed(new_focus: int, previous_focus: int)

# --- Tactical map ------------------------------------------------------------

## The player's unit selection changed. `units` is an Array of Unit nodes.
signal units_selected(units: Array)

## A move order was issued from the map. `destination` is already converted
## into 3D world space by TacticalMap.map_to_world().
signal move_order_issued(units: Array, destination: Vector3)

# --- Match: enemy wizard, tower wards, win/lose --------------------------------

## The enemy wizard began charging a spell. `delay` is the seconds until it
## lands: the player's window to counter it.
signal enemy_spell_telegraphed(spell: SpellData, target_position: Vector3, delay: float)

## The enemy wizard's spell landed. Listeners apply its effect to the player's
## side, the same way spell_cast works for the player's own spells.
signal enemy_spell_cast(spell: SpellData, target_position: Vector3)

## A tower ward's health changed. `team` is a Unit.Team value.
signal ward_changed(team: int, current: float, maximum: float)

## A ward broke and the match is over. `winner` is the Unit.Team value of the
## side whose ward still stands.
signal match_ended(winner: int)

# --- Capturable towers and teleporting ----------------------------------------
# Owners are Unit.Team values, or -1 (CaptureTower.NEUTRAL) for nobody.
# A `tower` of null means the player's home tower, which cannot be captured.

## A CaptureTower changed hands. Emitted by the tower itself.
signal tower_owner_changed(tower: Node3D, new_owner: int, previous_owner: int)

## The player asked to teleport (double-click on the map, or the home key).
## PlayerController decides whether it is allowed; the map only asks.
signal teleport_requested(tower: Node3D)

## The player now stands on `tower`. Emitted by PlayerController.
signal player_teleported(tower: Node3D)

# --- Stealth forest (Milestone 2b) ---------------------------------------------

## A ForestPatch burned. It stays burned for the rest of the match: no cover,
## scorched ground. Emitted by the patch itself; the map and the tree visual
## listen to redraw it.
signal forest_burned(forest: Node3D)

## A soldier went into or out of hiding from the opposing side. Emitted by
## Unit whenever `Unit.is_hidden()` flips, so the map and war table can drop or
## restore its token without polling every frame.
signal unit_concealment_changed(unit: Node3D, hidden: bool)

# --- Feedback (Fireball feel pass) ---------------------------------------------

## A Fireball (either side's) just exploded and its damage has been applied.
## `caster_team` is a Unit.Team value. `hits` counts soldiers it damaged and
## `kills` those it killed, so camera shake, sound and the result popup can
## scale with how well the spell landed rather than firing the same every time.
## Emitted by SpellEffects after damage; purely a notification.
signal fireball_detonated(position: Vector3, radius: float, caster_team: int, hits: int, kills: int)

# --- Summoning with figurines (Milestone 3) -------------------------------------
# Figurine ids are FigurineLibrary ids (&"footman", &"archer"). Teams are
# Unit.Team values. Mana is paid by the caller before Summoner.summon(); the
# Summoner owns cooldowns, the squad cap and where a squad appears.

## The player dropped a figurine on the war table at `destination` (world
## space). Emitted by the table; PlayerController checks mana and
## Summoner.refusal(), pays, and calls Summoner.summon(). The table only asks,
## like teleport_requested. A refusal comes back as cast_failed(null, reason).
signal summon_requested(figurine_id: StringName, destination: Vector3)

## A summon was paid for and the squad is on its way: it appears at `origin`
## after `delay` seconds and then marches to `destination`. Emitted by the
## Summoner for both sides, so the summon effect and the map can show it.
signal squad_summon_started(team: int, figurine_id: StringName, origin: Vector3, destination: Vector3, delay: float)

## A summoned squad now stands on the field. `units` is an Array of Unit.
## Emitted by the Summoner once the delay has run out.
signal squad_summoned(team: int, squad_id: int, figurine_id: StringName, units: Array)
