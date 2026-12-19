@tool
extends EditorScenePostImport
## Post-import for villager .glb files: adds the attachment nodes the Villager scene looks for.
## `Hand` follows bone grip_r (mitten centre, upright when the forearm is level);
## `Head` follows bone head_top (crown of the skull; worn items sit at its origin).

const ATTACHMENTS := {"Hand": "grip_r", "Head": "head_top"}


func _post_import(scene: Node) -> Object:
	var skeleton := scene.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton == null:
		push_warning("villager_import: no Skeleton3D in %s" % scene.name)
		return scene
	for node_name: String in ATTACHMENTS:
		var attach := BoneAttachment3D.new()
		attach.name = node_name
		attach.bone_name = ATTACHMENTS[node_name]
		skeleton.add_child(attach)
		attach.owner = scene
	return scene
