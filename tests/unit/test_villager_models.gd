extends GutTest
## Every Level 2 villager model must carry the shared animation set and attachment bones.

const MODELS: Array[String] = [
	"res://assets/villagers/baker.glb",
	"res://assets/villagers/greengrocer.glb",
	"res://assets/villagers/knitter.glb",
	"res://assets/villagers/shopper.glb",
]
const ANIMS: Array[String] = [
	"idle", "walk", "run", "sit", "reach", "shoo", "startled", "fall", "get_up", "carry_walk", "look_around",
]
const BONES: Array[String] = ["head_top", "grip_r", "grip_l", "hand_r", "hand_l"]


func test_level_two_villagers_have_full_animation_set() -> void:
	for path in MODELS:
		var model := (load(path) as PackedScene).instantiate()
		add_child_autofree(model)
		var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		assert_not_null(player, "%s has an AnimationPlayer" % path)
		if player == null:
			continue
		for anim in ANIMS:
			assert_true(player.has_animation(anim), "%s has animation '%s'" % [path, anim])
		var skeleton := model.find_child("Skeleton3D", true, false) as Skeleton3D
		assert_not_null(skeleton, "%s has a Skeleton3D" % path)
		if skeleton == null:
			continue
		for bone in BONES:
			assert_gt(skeleton.find_bone(bone), -1, "%s has bone '%s'" % [path, bone])
