extends Node3D
## Goose test scene. Dev user args (after `--`):
##   --view=front|side|three|back|threeback   fixed close-up shot camera around the goose
##   --view-dist=1.7 --view-height=0.45       shot camera distance and look-at height
##   --anim=walk --anim-time=0.3              freeze the model on one animation frame
##   --sim=walk|run|sneak|turn|honk|flap|grab|orbit|key|cap_sit_behind|cap_sit_side|cap_stand   drive the goose with simulated input
##   --view-at=80                              create the shot camera at this physics frame
##   --debug-cam=1 / --debug-items=1            print camera distance / item and beak positions
##   --goose-yaw=30                           initial goose facing in degrees

@onready var goose: Goose = $Goose
@onready var game_camera: GooseCamera = $GooseCamera

var _sim := ""
var _frame := 0
var _view_at := -1
var _opts := {}
var _beak_peak := -INF


func _ready() -> void:
	var opts := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var kv := arg.trim_prefix("--").split("=", true, 1)
			opts[kv[0]] = kv[1]
	_setup_villagers.call_deferred()
	if opts.has("goose-yaw"):
		goose.rotation.y = deg_to_rad(float(opts["goose-yaw"]))
		game_camera.snap_behind()
	_sim = opts.get("sim", "")
	Events.prompt_changed.connect(func(action: StringName, text: String) -> void:
		print("prompt_changed ", action, " '", text, "'"))
	Events.honked.connect(func(pos: Vector3, loud: float) -> void: print("honked ", pos, " ", loud))
	Events.fact.connect(func(n: StringName, d: Dictionary) -> void: print("fact ", n, " ", d))
	if opts.has("anim"):
		await get_tree().process_frame
		goose.debug_pose(StringName(opts["anim"]), float(opts.get("anim-time", "0")))
	_opts = opts
	_view_at = int(opts.get("view-at", "-1"))
	if opts.has("view") and _view_at < 0:
		_shot_camera(opts["view"], float(opts.get("view-dist", "1.7")), float(opts.get("view-height", "0.45")))


## Stand-in villagers: play their pose and put their cap on their Head attachment.
func _setup_villagers() -> void:
	for v_name in ["SeatedFisher", "StandingFisher"]:
		var v := get_node(v_name) as Node3D
		var ap := v.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var anim_name: String = v.get_meta("sandbox_anim")
		ap.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
		ap.play(anim_name)
		var head := v.find_child("Head", true, false) as Node3D
		var cap := get_node(v_name + "Cap")
		cap.call(&"wear", v, head)


func _shot_camera(view: String, dist: float, h: float) -> void:
	var angles := {"front": 0.0, "three": 40.0, "side": 90.0, "back": 180.0, "threeback": 140.0}
	var a := deg_to_rad(float(angles.get(view, 0.0))) + goose.rotation.y
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	var focus := goose.global_position + Vector3.UP * h
	# goose faces -Z, so "front" sits on its -Z side
	cam.global_position = focus + Vector3(-sin(a), 0.12, -cos(a)) * dist
	cam.look_at(focus)
	cam.current = true


func _physics_process(_delta: float) -> void:
	_frame += 1
	if _opts.has("debug-items"):
		_beak_peak = maxf(_beak_peak, goose.beak.global_position.y)
	if _frame % 20 == 0 and _opts.has("debug-items"):
		for cap_name in ["SeatedFisherCap", "StandingFisherCap"]:
			var cap := find_child(cap_name, true, false) as Node3D
			if cap:
				print(_frame, " ", cap_name, " y=%.3f" % cap.global_position.y, " parent=", cap.get_parent().name)
		print(_frame, " beak peak y=%.3f" % _beak_peak)
		print(_frame, " apple ", $Apple.global_position if has_node("Apple") else "reparented", " beak ", goose.beak.global_position,
			" held ", goose.held_item)
	if _frame == 60 and _opts.has("debug-cam"):
		var c := get_viewport().get_camera_3d()
		print("camera ", c.global_position, " goose ", goose.global_position, " dist ",
			c.global_position.distance_to(goose.global_position), " spring ", game_camera.spring.get_hit_length())
	if _frame == _view_at:
		_shot_camera(_opts["view"], float(_opts.get("view-dist", "1.7")), float(_opts.get("view-height", "0.45")))
	match _sim:
		"walk":
			Input.action_press(&"move_forward", 0.8)
		"run":
			Input.action_press(&"move_forward", 1.0)
			Input.action_press(&"run", 1.0)
		"sneak":
			Input.action_press(&"move_forward", 0.6)
			Input.action_press(&"sneak", 1.0)
		"turn":
			Input.action_press(&"move_forward", 0.8)
			if _frame > 40:
				Input.action_press(&"move_right", 1.0)
		"orbit":
			Input.action_press(&"look_right", 0.7)
		"honk":
			_tap(&"honk", 40)
		"flap":
			_tap(&"flap", 40)
		"key":
			# face the key (behind us), grab it, carry it to the lock and use it
			if _frame == 1:
				goose.global_position = Vector3(-0.6, 0.0, 0.45)
				goose.rotation.y = PI
			if _frame >= 40 and _frame < 70:
				Input.action_press(&"move_back", 0.6)
			elif _frame == 70:
				Input.action_release(&"move_back")
			_tap(&"grab", 10)
			_tap(&"grab", 90)
		"cap_sit_behind":
			_place(Vector3(3.0, 0.0, 2.55), 0.0)
			_tap(&"grab", 30)
		"cap_sit_side":
			_place(Vector3(3.55, 0.0, 1.75), PI * 0.5)
			_tap(&"grab", 30)
		"cap_stand":
			_place(Vector3(-3.0, 0.0, 2.45), 0.0)
			_tap(&"grab", 30)
		"grab":
			Input.action_press(&"move_forward", 0.5) if _frame < 22 else Input.action_release(&"move_forward")
			_tap(&"grab", 45)


func _tap(action: StringName, at: int) -> void:
	if _frame == at:
		Input.action_press(action)
	elif _frame == at + 2:
		Input.action_release(action)


func _place(pos: Vector3, yaw: float) -> void:
	if _frame == 1:
		goose.global_position = pos
		goose.rotation.y = yaw
		game_camera.snap_behind()
