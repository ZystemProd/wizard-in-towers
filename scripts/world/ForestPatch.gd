class_name ForestPatch
extends Node3D
## A stretch of forest soldiers can hide in (Milestone 2b), until fire takes it.
##
## Only the rules live here: where the cover is, and whether it has burned.
## The trees are ForestVisual's (art), a child node that listens for
## GameEvents.forest_burned. Units ask contains() themselves on their
## concealment clock; this node never touches a soldier.
##
## The footprint is a circle on the ground plane around this node's origin. A
## polygon can replace it behind contains() if playtests ask for other shapes.
##
## Burning is instant and permanent for the rules, even though the visual may
## take a few seconds to char: the burn is what reveals the hiders, and a
## reveal that lagged the fireball would read as the spell missing.

const GROUP: StringName = &"forests"

## Radius of the cover, metres, measured flat on the ground.
@export var radius: float = 40.0
## Burned forest gives no cover to either side and never grows back. Settable
## in the inspector to place a patch already burned; at runtime use burn().
@export var is_burned: bool = false


func _ready() -> void:
	add_to_group(GROUP)


## True when `point` stands inside the patch, ignoring height: a soldier on a
## slope under the trees is in the forest whatever his feet's y.
func contains(point: Vector3) -> bool:
	var dx := point.x - global_position.x
	var dz := point.z - global_position.z
	return dx * dx + dz * dz <= radius * radius


## True when a blast circle of `blast_radius` around `centre` reaches the patch.
func overlaps_circle(centre: Vector3, blast_radius: float) -> bool:
	var reach := radius + blast_radius
	var dx := centre.x - global_position.x
	var dz := centre.z - global_position.z
	return dx * dx + dz * dz <= reach * reach


## Sets the patch on fire for good. Emits forest_burned once; burning an
## already burned patch does nothing.
func burn() -> void:
	if is_burned:
		return
	is_burned = true
	GameEvents.forest_burned.emit(self)


## The unburned patch covering `point`, or null. Few patches on the field, so
## a straight pass over the group is cheaper than any spatial index.
static func cover_at(tree: SceneTree, point: Vector3) -> ForestPatch:
	for node in tree.get_nodes_in_group(GROUP):
		var forest := node as ForestPatch
		if forest != null and not forest.is_burned and forest.contains(point):
			return forest
	return null
