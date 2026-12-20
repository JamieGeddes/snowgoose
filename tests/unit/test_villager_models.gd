extends GutTest
## Every Level 2, 3, 4 and 5 villager model must carry the shared animation set and attachment bones.

const MODELS: Array[String] = [
	"res://assets/villagers/baker.glb",
	"res://assets/villagers/greengrocer.glb",
	"res://assets/villagers/knitter.glb",
	"res://assets/villagers/shopper.glb",
	"res://assets/villagers/hire_keeper.glb",
	"res://assets/villagers/sledger.glb",
	"res://assets/villagers/sculptor.glb",
	"res://assets/villagers/fort_builder.glb",
	"res://assets/villagers/station_master.glb",
	"res://assets/villagers/porter.glb",
	"res://assets/villagers/ticket_clerk.glb",
	"res://assets/villagers/passenger.glb",
	"res://assets/villagers/mayor.glb",
	"res://assets/villagers/tuba_player.glb",
	"res://assets/villagers/cake_judge.glb",
	"res://assets/villagers/tombola_keeper.glb",
]
## Level 3 and 4 models are imported with `villager_import.gd`, like the Level 1 trio.
const HILL_MODELS: Array[String] = [
	"res://assets/villagers/hire_keeper.glb",
	"res://assets/villagers/sledger.glb",
	"res://assets/villagers/sculptor.glb",
	"res://assets/villagers/fort_builder.glb",
	"res://assets/villagers/station_master.glb",
	"res://assets/villagers/porter.glb",
	"res://assets/villagers/ticket_clerk.glb",
	"res://assets/villagers/passenger.glb",
]
const LOOPING: Array[String] = ["idle", "walk", "run", "sit", "shoo", "carry_walk", "look_around", "skate"]
const ANIMS: Array[String] = [
	"idle", "walk", "run", "sit", "reach", "shoo", "startled", "fall", "get_up", "carry_walk", "look_around",
]
const BONES: Array[String] = ["head_top", "grip_r", "grip_l", "hand_r", "hand_l"]


func test_villagers_have_full_animation_set() -> void:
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


func test_hill_and_station_villagers_have_bone_attachments_and_looping_cycles() -> void:
	for path in HILL_MODELS:
		var model := (load(path) as PackedScene).instantiate()
		add_child_autofree(model)
		var hand := model.find_child("Hand", true, false) as BoneAttachment3D
		assert_not_null(hand, "%s has a Hand attachment" % path)
		if hand != null:
			assert_eq(hand.bone_name, "grip_r", "%s Hand follows grip_r" % path)
		var head := model.find_child("Head", true, false) as BoneAttachment3D
		assert_not_null(head, "%s has a Head attachment" % path)
		if head != null:
			assert_eq(head.bone_name, "head_top", "%s Head follows head_top" % path)
		var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if player == null:
			continue
		for anim in LOOPING:
			assert_eq(player.get_animation(anim).loop_mode, Animation.LOOP_LINEAR, "%s loops '%s'" % [path, anim])
