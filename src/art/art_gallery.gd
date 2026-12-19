extends Node3D
## Dev scene: lays out every generated prop/environment model on snow so the toon
## look can be checked in screenshots. Pass --set=props|environment (default props).

const SPACING := 1.4


func _ready() -> void:
	var dir := "res://assets/props/"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--set="):
			dir = "res://assets/%s/" % arg.trim_prefix("--set=")
	var files: Array[String] = []
	for f in ResourceLoader.list_directory(dir):
		if f.ends_with(".glb"):
			files.append(f)
	files.sort()
	var big := dir.contains("environment")
	var cols := 5 if big else 6
	var step := 7.0 if big else SPACING
	for i in files.size():
		var scene: PackedScene = load(dir + files[i])
		var inst := scene.instantiate()
		var row := i / cols
		inst.position = Vector3((i % cols - (cols - 1) * 0.5) * step, 0.0, -row * step)
		add_child(inst)
		var label := Label3D.new()
		label.text = files[i].get_basename()
		label.font_size = 24 if not big else 96
		label.pixel_size = 0.002
		label.modulate = Color("#26222B")
		label.outline_size = 0
		label.position = inst.position + Vector3(0, 0.02, 0.45 if not big else 2.5)
		label.rotation_degrees.x = -90
		add_child(label)
	var args := OS.get_cmdline_user_args()
	Toon.smooth_hard_edges = not args.has("--no-smooth")
	for a in args:
		if a == "--red-outline":
			Toon.outline_material().set_shader_parameter("outline_color", Color.RED)
		if a.begins_with("--outline-width="):
			Toon.outline_material().set_shader_parameter("width_px", float(a.get_slice("=", 1)))
	if not args.has("--no-toon"):
		Toon.apply(self, not args.has("--no-outline"))
