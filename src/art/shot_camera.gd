extends Camera3D
## Dev camera for screenshots and frame timing. Command-line user args:
##   --cam=x,y,z  --look=x,y,z  --fov=deg
##   --render-size=WxH   render offscreen at this size (e.g. 3840x2160), independent of the window
##   --offscreen-shot=/abs/out.png  save the offscreen render after --shot-frames frames, then quit
##   --timing   vsync off; print mean frame time (GPU-bound) every 120 frames
##   --disable=a,b  switch features off to measure their cost:
##              ssao, shadows, msaa, fxaa, outline, snow, fog, probe, sparkle
## Used by the art preview scenes. For window-sized shots use DevCapture's --shot instead.

var _frames := 0
var _timing := false
var _t0 := 0
var _sub: SubViewport
var _shot_path := ""
var _shot_frames := 90


func _ready() -> void:
	var look := Vector3.ZERO
	var has_look := false
	var size := Vector2i.ZERO
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cam="):
			global_position = _vec(arg.trim_prefix("--cam="))
		elif arg.begins_with("--look="):
			look = _vec(arg.trim_prefix("--look="))
			has_look = true
		elif arg.begins_with("--fov="):
			fov = float(arg.trim_prefix("--fov="))
		elif arg.begins_with("--render-size="):
			var p := arg.trim_prefix("--render-size=").split("x")
			size = Vector2i(int(p[0]), int(p[1]))
		elif arg.begins_with("--offscreen-shot="):
			_shot_path = arg.trim_prefix("--offscreen-shot=")
		elif arg.begins_with("--shot-frames="):
			_shot_frames = int(arg.trim_prefix("--shot-frames="))
		elif arg == "--timing":
			_timing = true
	if has_look:
		look_at(look)
	make_current()
	if size != Vector2i.ZERO:
		_make_offscreen(size)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--disable="):
			_disable.call_deferred(arg.trim_prefix("--disable=").split(","))
	if _timing:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0


func _make_offscreen(size: Vector2i) -> void:
	var root_vp := get_viewport()
	_sub = SubViewport.new()
	_sub.size = size
	_sub.world_3d = root_vp.world_3d
	_sub.msaa_3d = root_vp.msaa_3d
	_sub.screen_space_aa = root_vp.screen_space_aa
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam := Camera3D.new()
	cam.fov = fov
	_sub.add_child(cam)
	add_child(_sub)
	cam.global_transform = global_transform
	cam.current = true
	root_vp.disable_3d = true


func _process(delta: float) -> void:
	_frames += 1
	if _timing:
		if _frames == 60:
			_t0 = Time.get_ticks_usec()
		elif _frames > 60 and (_frames - 60) % 120 == 0:
			var n := _frames - 60
			var ms := (Time.get_ticks_usec() - _t0) / 1000.0 / n
			var vp: Viewport = _sub if _sub else get_viewport()
			print("TIMING render=%s frames=%d mean_frame_ms=%.2f fps=%.0f draw_calls=%d prims=%d" % [
				vp.get_visible_rect().size, n, ms, 1000.0 / ms,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	if _shot_path != "" and _frames == _shot_frames:
		await RenderingServer.frame_post_draw
		var vp: Viewport = _sub if _sub else get_viewport()
		vp.get_texture().get_image().save_png(_shot_path)
		print("saved ", _shot_path)
		get_tree().quit()


func _disable(features: PackedStringArray) -> void:
	var vp: Viewport = _sub if _sub else get_viewport()
	var tree_root := get_tree().root
	for f in features:
		match f:
			"msaa":
				vp.msaa_3d = Viewport.MSAA_DISABLED
			"fxaa":
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			"outline":
				Toon.outline_material().set_shader_parameter("width_px", 0.0)
				for n in tree_root.find_children("*", "MeshInstance3D", true, false):
					var mi := n as MeshInstance3D
					for i in mi.get_surface_override_material_count():
						var m := mi.get_surface_override_material(i)
						if m and m.next_pass:
							var c := m.duplicate()
							c.next_pass = null
							mi.set_surface_override_material(i, c)
			"snow":
				for n in tree_root.find_children("Snowfall", "GPUParticles3D", true, false):
					n.visible = false
					n.emitting = false
			"probe":
				for n in tree_root.find_children("*", "ReflectionProbe", true, false):
					n.visible = false
			"sparkle":
				(load("res://src/art/snow_material.tres") as ShaderMaterial).set_shader_parameter("sparkle_density", 0.0)
		for we in tree_root.find_children("*", "WorldEnvironment", true, false):
			var env: Environment = (we as WorldEnvironment).environment
			match f:
				"ssao":
					env.ssao_enabled = false
				"fog":
					env.fog_enabled = false
		for l in tree_root.find_children("*", "DirectionalLight3D", true, false):
			if f == "shadows":
				(l as DirectionalLight3D).shadow_enabled = false
	print("disabled: ", features)


func _vec(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))
