extends Node
## Dev tool: save a screenshot then quit, for automated visual checks.
## Usage: godot --path . res://some_scene.tscn --resolution 1920x1080 -- --shot=/abs/out.png [--shot-frames=90]

var _path := ""
var _frames := 90


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-frames="):
			_frames = int(arg.trim_prefix("--shot-frames="))
	set_process(_path != "")


func _process(_delta: float) -> void:
	_frames -= 1
	if _frames > 0:
		return
	set_process(false)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_path)
	get_tree().quit()
