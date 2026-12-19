extends Node3D
## Preview of the Level 1 villagers side by side.
## Usage: godot --path . res://src/npc/models/villager_preview.tscn -- --anim=walk
## Optional: --cast=l1|l2|all (default l1), --seek=0.5 (freeze at that fraction of the animation), --view=front|side|back|three|top,
## --only=fisher, --zoom=1.0, --look=0.85 (camera target height),
## --toon=on|nolines|off, --props (attach Level 1 props to head_top / grip_r). Combine with DevCapture's --shot=/abs/out.png.

const MODELS: Array[String] = [
	"res://assets/villagers/fisher.glb",
	"res://assets/villagers/skater.glb",
	"res://assets/villagers/hut_keeper.glb",
]
const MODELS_L2: Array[String] = [
	"res://assets/villagers/baker.glb",
	"res://assets/villagers/greengrocer.glb",
	"res://assets/villagers/knitter.glb",
	"res://assets/villagers/shopper.glb",
]
const SPACING := 1.25
## Props shown with --props, attached to the shared attachment bones.
const PROPS := {
	"fisher": {"head_top": "res://assets/props/flat_cap.glb", "grip_r": "res://assets/props/fishing_rod.glb"},
	"skater": {"head_top": "res://assets/props/earmuffs.glb"},
	"hut_keeper": {"grip_r": "res://assets/props/mug.glb"},
}

var _anim := "idle"
var _seek := -1.0
var _view := "three"
var _only := ""
var _zoom := 1.0
var _look := 0.85
var _toon := "on"
var _props := false
var _cast := "l1"  # l1 | l2 | all


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--anim="):
			_anim = arg.trim_prefix("--anim=")
		elif arg.begins_with("--seek="):
			_seek = float(arg.trim_prefix("--seek="))
		elif arg.begins_with("--view="):
			_view = arg.trim_prefix("--view=")
		elif arg.begins_with("--only="):
			_only = arg.trim_prefix("--only=")
		elif arg.begins_with("--zoom="):
			_zoom = float(arg.trim_prefix("--zoom="))
		elif arg.begins_with("--toon="):
			_toon = arg.trim_prefix("--toon=")
		elif arg.begins_with("--cast="):
			_cast = arg.trim_prefix("--cast=")
		elif arg == "--props":
			_props = true
		elif arg.begins_with("--look="):
			_look = float(arg.trim_prefix("--look="))
	_build_stage()
	var all_paths: Array[String] = []
	if _cast != "l2":
		all_paths.append_array(MODELS)
	if _cast != "l1":
		all_paths.append_array(MODELS_L2)
	var paths := all_paths.filter(func(p: String) -> bool: return _only == "" or p.get_file().get_basename() == _only)
	for i in paths.size():
		var scene := load(paths[i]) as PackedScene
		var model := scene.instantiate() as Node3D
		model.position.x = (i - (paths.size() - 1) / 2.0) * SPACING
		add_child(model)
		if _props:
			_attach_props(model, paths[i].get_file().get_basename())
		if _toon != "off":
			Toon.apply(model, _toon != "nolines")
		_play(model)


func _attach_props(model: Node3D, character: String) -> void:
	var skeleton := model.find_child("Skeleton3D", true, false) as Skeleton3D
	var props: Dictionary = PROPS.get(character, {})
	for bone: String in props:
		var path: String = props[bone]
		if not ResourceLoader.exists(path):
			continue
		var attach := BoneAttachment3D.new()
		attach.bone_name = bone
		skeleton.add_child(attach)
		attach.add_child((load(path) as PackedScene).instantiate())


func _play(model: Node) -> void:
	var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player == null:
		push_warning("No AnimationPlayer in %s" % model.name)
		return
	if not player.has_animation(_anim):
		push_warning("%s has no animation '%s'; has %s" % [model.name, _anim, player.get_animation_list()])
		return
	player.play(_anim)
	if _seek >= 0.0:
		var length := player.get_animation(_anim).length
		player.seek(length * _seek, true)
		player.pause()


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#BFE3F5")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#C9D6EA")
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 150, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12, 12)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#F4F7FB")
	plane.material = mat
	ground.mesh = plane
	add_child(ground)

	# Characters face -Z, so the camera sits on the -Z side for the front view.
	var cam := Camera3D.new()
	var target := Vector3(0, _look, 0)
	var dist := 4.6 / _zoom
	if _only != "":
		dist = 2.6 / _zoom
	var dirs := {
		"front": Vector3(0, 0.15, -1),
		"three": Vector3(0.7, 0.25, -1),
		"side": Vector3(1, 0.12, 0),
		"back": Vector3(0, 0.2, 1),
		"top": Vector3(0.3, 1.2, -1),
	}
	var dir: Vector3 = dirs.get(_view, dirs["three"])
	cam.position = target + dir.normalized() * dist
	cam.fov = 40
	add_child(cam)
	cam.look_at(target)
	cam.current = true
