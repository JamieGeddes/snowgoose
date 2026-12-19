extends Node3D
## NPC sandbox: bakes the navmesh at start and optionally logs every fact.
## Run: godot --path . res://src/npc/npc_sandbox.tscn [-- --log-facts]

@export var log_facts := false


func _ready() -> void:
	if "--log-facts" in OS.get_cmdline_user_args():
		log_facts = true
	var region := $NavigationRegion3D as NavigationRegion3D
	if region.navigation_mesh == null:
		region.navigation_mesh = NavigationMesh.new()
	var mesh := region.navigation_mesh
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = 1
	mesh.agent_radius = 0.5
	mesh.agent_height = 1.75
	mesh.cell_size = 0.25
	mesh.cell_height = 0.25
	region.bake_navigation_mesh(false)
	if log_facts:
		Events.fact.connect(func(n: StringName, d: Dictionary) -> void: print("[fact] ", n, " ", d))
		Events.task_completed.connect(func(id: StringName) -> void: print("[task] completed ", id))
