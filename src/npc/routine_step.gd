class_name RoutineStep
extends Resource
## One step of a villager's daily routine. Set per NPC in the level scene as an
## Array[RoutineStep] on the Villager. `target` is a NodePath resolved from the villager.

enum Action {
	GO_TO,     ## walk to `target` (a Marker3D or any Node3D)
	ANIMATE,   ## stand and play `animation` for `duration` seconds (at `target` if set)
	USE,       ## walk to `target` (an Interactable) and interact with it
	SIT,       ## walk to `target`, snap to its transform and play `sit` for `duration`
	WAIT,      ## idle for `duration` seconds
}

@export var action: Action = Action.GO_TO
@export var target: NodePath
@export var animation: StringName = &"idle"
@export var duration := 2.0
## Movement speed override in m/s (0 = villager default). The skater laps fast.
@export var speed := 0.0
