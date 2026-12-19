class_name VillagerSenses
extends RefCounted
## Snapshot of what a villager perceives this tick. Filled by the Villager node, read by
## VillagerBrain. Plain data so the brain can be unit-tested.

var sees_goose := false
var goose_distance := INF
## Goose is inside one of this villager's protected zones.
var goose_in_protected_zone := false
## item_id of an owned item the goose is carrying (and the villager can see), or empty.
var goose_holding_owned: StringName = &""
## item_id of an owned item lying loose away from home that the villager can see.
var visible_loose_owned: StringName = &""
## item_id of an owned item the villager has noticed is missing.
var missing_owned: StringName = &""
## item_id the villager is holding, or empty.
var holding: StringName = &""
## Navigation finished for the current move target.
var arrived := false
## Current horizontal speed (m/s).
var speed := 0.0
## The item being retrieved can still be fetched (not consumed, not out of reach).
var target_available := true
