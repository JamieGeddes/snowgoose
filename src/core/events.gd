extends Node
## Global signal bus. The only coupling point between goose, items, NPCs, tasks and UI.
## Systems emit here; the task system listens only to `fact`.

## Generic gameplay fact used by the task system. `data` values must be plain
## types (String/StringName/int/bool), never node references.
## Standard facts:
##   item_picked_up   {item, by}            by = "goose" or an npc id
##   item_dropped     {item, by}
##   item_in_zone     {item, zone}          emitted when a dropped/loose item settles in a zone
##   item_left_zone   {item, zone}          a counted item was picked up or left the zone
##   goose_in_zone    {zone}
##   npc_in_zone      {npc, zone}
##   npc_state        {npc, state}          e.g. state = "fallen", "chasing", "startled"
##   interacted       {target, by}          bells, signs, radios...
##   honk_heard       {npc}
##   goose_flapped    {}                    the goose starts a flap (sound/feel hook)
##   item_consumed    {item, zone}          a consuming zone (the fishing hole) swallowed an item
signal fact(name: StringName, data: Dictionary)

signal honked(position: Vector3, loudness: float)
signal goose_spotted(npc_id: StringName)
signal goose_lost(npc_id: StringName)

signal task_completed(task_id: StringName)
signal task_revealed(task_id: StringName)
signal level_completed(level_id: StringName)
signal level_unlocked(level_id: StringName)

## The goose walked into a level exit. Game loads `level_id` with the goose at `entry`
## (&"start", &"from_pond", ...) if that level has a scene, and ignores it otherwise.
signal travel_requested(level_id: StringName, entry: StringName)

## UI hints. `action` is an input action name, `text` the prompt ("Grab", "Ring bell"). Empty text hides it.
signal prompt_changed(action: StringName, text: String)


func emit_fact(fact_name: StringName, data: Dictionary = {}) -> void:
	fact.emit(fact_name, data)
