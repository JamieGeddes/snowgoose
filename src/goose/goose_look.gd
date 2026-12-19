class_name GooseLook
extends SkeletonModifier3D
## Turns the upper neck and head towards a point of interest on top of the playing animation.
## The goose sets `yaw`, `pitch` (radians, relative to its facing) and `amount` (0..1) each frame.

## Share of the total yaw taken by each bone, base of the neck first.
const CHAIN: Array[StringName] = [&"neck_2", &"neck_3", &"neck_4", &"neck_5", &"head"]
const SHARE: Array[float] = [0.06, 0.10, 0.14, 0.18, 0.52]

var yaw := 0.0
var pitch := 0.0
var amount := 0.0

var _bones: PackedInt32Array = []


func _ready() -> void:
	_cache()


func _skeleton_changed(_old: Skeleton3D, _new: Skeleton3D) -> void:
	_cache()


func _cache() -> void:
	_bones.clear()
	var skel := get_skeleton()
	if skel == null:
		return
	for bone_name in CHAIN:
		_bones.append(skel.find_bone(bone_name))


func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null or amount <= 0.001 or _bones.is_empty() or _bones.has(-1):
		return
	var turn := yaw * amount
	for i in _bones.size():
		var bone := _bones[i]
		var parent_basis := skel.get_bone_global_pose(skel.get_bone_parent(bone)).basis
		var inv := parent_basis.inverse()
		var up := (inv * Vector3.UP).normalized()
		var rot := Quaternion(up, turn * SHARE[i]) * skel.get_bone_pose_rotation(bone)
		if i == _bones.size() - 1:
			# nod the head towards the target height, around the turned side axis
			var side := (inv * (Basis(Vector3.UP, turn) * Vector3.RIGHT)).normalized()
			rot = Quaternion(side, pitch * amount) * rot
		skel.set_bone_pose_rotation(bone, rot)
