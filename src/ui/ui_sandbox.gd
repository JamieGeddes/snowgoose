extends Node
## Dev sandbox: instances the HUD and fakes events. Without args it loops a demo.
## Optional user arg: --demo=todo|toast|prompt|pause|settings|controls|confirm|complete|hints

const HUD := preload("res://src/ui/hud.tscn")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color("A9D8E8")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bgl := CanvasLayer.new()
	bgl.layer = -1
	bgl.add_child(bg)
	add_child(bgl)
	add_child(HUD.instantiate())
	var demo := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--demo="):
			demo = a.trim_prefix("--demo=")
	await get_tree().create_timer(0.3).timeout
	match demo:
		"todo":
			_open_todo()
		"toast":
			Events.task_completed.emit(&"pond_01_on_ice")
		"prompt":
			Events.prompt_changed.emit(&"grab", "Pick up fish")
		"pause", "settings", "controls", "confirm":
			Input.parse_input_event(_key(KEY_ESCAPE))
			await get_tree().create_timer(0.3, true).timeout
			if demo != "pause":
				var pm := get_child(get_child_count() - 1).get_node("PauseMenu") as PauseMenu
				pm._show_page(StringName(demo))
			# DevCapture is pausable, so the paused tree needs the sandbox to take the shot.
			await get_tree().create_timer(1.0, true).timeout
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--pause-shot="):
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(a.trim_prefix("--pause-shot="))
					get_tree().quit()
		"complete":
			Events.level_completed.emit(&"pond")
		"hints":
			pass
		"glyphs":
			_glyph_sheet()
		_:
			_loop()


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	return e


func _open_todo() -> void:
	var hud := get_child(get_child_count() - 1) as Hud
	hud.set_note_open(true)


func _loop() -> void:
	var ids: Array[StringName] = [&"pond_01_on_ice", &"pond_02_fish_to_nest", &"pond_03_flask_in_hole"]
	for id in ids:
		Events.prompt_changed.emit(&"grab", "Pick up")
		await get_tree().create_timer(1.0).timeout
		Events.task_completed.emit(id)
		Events.prompt_changed.emit(&"honk", "Honk")
		await get_tree().create_timer(1.0).timeout
		Events.prompt_changed.emit(&"honk", "")
	_open_todo()
	await get_tree().create_timer(1.0).timeout
	Events.level_completed.emit(&"pond")


func _glyph_sheet() -> void:
	var l := CanvasLayer.new()
	l.layer = 50
	add_child(l)
	var v := VBoxContainer.new()
	v.position = Vector2(120, 120)
	v.add_theme_constant_override("separation", 30)
	l.add_child(v)
	for joy in ["Xbox Controller", "PS5 Controller", "Nintendo Switch Pro Controller", ""]:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 30)
		for a in [&"grab", &"flap", &"honk", &"todo", &"run", &"sneak", &"pause", &"move", &"look"]:
			var g := GlyphIcon.new()
			h.add_child(g)
			g.set_glyph(Glyphs.glyph_for(a, joy), 90.0)
		v.add_child(h)
