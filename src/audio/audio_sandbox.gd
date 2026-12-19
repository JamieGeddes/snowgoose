extends Node3D
## Headless integration check for the Sfx autoload: a real goose walks from snow onto a
## pond_ice zone, runs, sneaks, flaps and honks, while scripted events exercise every other
## sound path. Prints what Sfx played and exits 1 if anything expected was missing.
## Run: godot --headless --path . --fixed-fps 60 res://src/audio/audio_sandbox.tscn --quit-after 100000

const EXPECTED := [&"honk", &"step_snow", &"step_ice", &"flap", &"pickup", &"drop", &"plop", &"bell",
	&"radio", &"sign", &"gate", &"hm", &"grumble", &"gasp", &"oof", &"thud", &"hmph", &"task_done",
	&"reveal", &"fanfare"]

var _goose: Node3D
var _item: Node3D
var _inters: Dictionary = {}
var _frame := 0
var _start := -1
var _chase_peak := 0.0
var _settled := 1.0


func _ready() -> void:
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	add_child(floor_body)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 3, 5)
	add_child(cam)
	cam.current = true

	var zone := Zone.new()
	zone.zone_id = &"pond_ice"
	var zs := CollisionShape3D.new()
	var zbox := BoxShape3D.new()
	zbox.size = Vector3(20, 2, 4)
	zs.shape = zbox
	zone.add_child(zs)
	zone.position = Vector3(0, 0.5, -4.5)
	add_child(zone)

	_goose = (load("res://src/goose/goose.tscn") as PackedScene).instantiate()
	add_child(_goose)

	var stub := GDScript.new()
	stub.source_code = "extends Node3D\nvar npc_id: StringName = &\"skater\"\n"
	stub.reload()
	var villager := Node3D.new()
	villager.set_script(stub)
	villager.add_to_group(&"villager")
	villager.position = Vector3(3, 0, -3)
	add_child(villager)

	_item = Item.new()
	_item.item_id = &"flask"
	_item.position = Vector3(-2, 0.3, -1)
	add_child(_item)

	for id in [&"bell", &"radio", &"hut_sign", &"market_gate"]:
		var it: Interactable = ToggleInteractable.new() if id in [&"radio", &"hut_sign"] else Interactable.new()
		it.target_id = id
		it.position = Vector3(-3, 0.5, -2)
		add_child(it)
		_inters[id] = it


func _physics_process(_delta: float) -> void:
	_frame += 1
	if _start < 0:
		if Sfx.bank_ready:
			_start = _frame
			print("sandbox: Sfx bank ready after %d ms wall clock" % Time.get_ticks_msec())
		elif Time.get_ticks_msec() > 20000:
			_finish("Sfx bank never became ready")
		return
	var f := _frame - _start
	match f:
		1: Input.action_press(&"move_forward")
		120: Input.action_press(&"run")
		200:
			Input.action_release(&"run")
			Input.action_press(&"sneak")
		260: _tap(&"honk")
		280:
			Input.action_release(&"sneak")
			_tap(&"flap")
		320: _tap(&"honk")
		340: Input.action_release(&"move_forward")
		350: Events.emit_fact(&"item_picked_up", {item = &"flask", by = &"goose"})
		370: Events.emit_fact(&"item_dropped", {item = &"flask", by = &"goose"})
		380: _item.call(&"consume")
		400: _inters[&"bell"].interact(&"goose")
		440: _inters[&"radio"].interact(&"goose")
		480: _inters[&"hut_sign"].interact(&"goose")
		520: _inters[&"market_gate"].interact(&"goose")
		560: Events.emit_fact(&"npc_state", {npc = &"skater", state = &"noticing"})
		600: Events.emit_fact(&"npc_state", {npc = &"skater", state = &"chasing"})
		900:
			Events.emit_fact(&"npc_state", {npc = &"skater", state = &"startled"})
		930: Events.emit_fact(&"npc_state", {npc = &"skater", state = &"fallen"})
		1000: Events.emit_fact(&"npc_state", {npc = &"skater", state = &"getting_up"})
		1040: Events.emit_fact(&"npc_state", {npc = &"skater", state = &"routine"})
		1060:
			Events.task_completed.emit(&"pond_08_final_gate")
			Events.task_revealed.emit(&"pond_08_final_gate")
			Events.level_completed.emit(&"pond")
		1700: _finish("")
	if f >= 600 and f < 900:
		_chase_peak = maxf(_chase_peak, _music_intensity())
	if f == 1690:
		_settled = _music_intensity()
	if f > 1 and f % 30 == 0 and f <= 340:
		print("  f%d goose z %.2f speed %.2f stats %s" % [f, _goose.global_position.z,
			Vector2((_goose as CharacterBody3D).velocity.x, (_goose as CharacterBody3D).velocity.z).length(),
			{s = Sfx.stats.get(&"step_snow", 0), i = Sfx.stats.get(&"step_ice", 0)}])


func _tap(action: StringName) -> void:
	Input.action_press(action)
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release(action)


func _music_intensity() -> float:
	# The generator is not pulled by the headless dummy driver, so read the target Sfx feeds it
	# (the music engine's own response to it is checked offline by audio_check).
	return float(Sfx.call(&"_target_intensity"))


func _finish(error: String) -> void:
	var missing: Array = EXPECTED.filter(func(k: StringName) -> bool: return int(Sfx.stats.get(k, 0)) == 0)
	print("sandbox: Sfx stats ", Sfx.stats)
	var still := Sfx.get_children().filter(func(c: Node) -> bool: return c is AudioStreamPlayer3D and c.playing)
	print("sandbox: 3D players still playing at exit: %d (audio driver %s; with --fixed-fps the mixer lags the game clock)" % [
		still.size(), AudioServer.get_driver_name()])
	print("sandbox: music intensity target while chasing %.2f, after chase ended %.2f" % [_chase_peak, _settled])
	print("sandbox: buses ", range(AudioServer.bus_count).map(func(i: int) -> String:
		return "%s %.1f dB" % [AudioServer.get_bus_name(i), AudioServer.get_bus_volume_db(i)]))
	var ok := error == "" and missing.is_empty() and _chase_peak > 0.9 and _settled < 0.01
	if error != "":
		printerr("sandbox: ", error)
	if not missing.is_empty():
		printerr("sandbox: never played ", missing)
	print("AUDIO SANDBOX: ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
