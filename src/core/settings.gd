extends Node
## Player display settings, persisted to user://settings.cfg. Autoload name: `Settings`.
##
## API for UI (all safe to call at any time; changes apply immediately and are saved):
##   Settings.render_scale: float          current 3D render scale, 0.5..1.0 (default 1.0)
##   Settings.vsync: bool                  vsync on/off (default true)
##   Settings.set_render_scale(v: float)   clamps to RENDER_SCALE_MIN..1.0; below 1.0 uses FSR 1.0 upscaling
##   Settings.set_vsync(on: bool)
##   Settings.RENDER_SCALE_STEPS           suggested values for a selector: [0.5, 0.67, 0.75, 0.85, 1.0]
##   Settings.reset_to_defaults()
##   signal changed                        emitted after any setting changes
## The 2D UI is never scaled; only the 3D viewport is.

signal changed

const PATH := "user://settings.cfg"
const RENDER_SCALE_MIN := 0.5
const RENDER_SCALE_STEPS: Array[float] = [0.5, 0.67, 0.75, 0.85, 1.0]
const DEFAULT_RENDER_SCALE := 1.0
const DEFAULT_VSYNC := true

var render_scale := DEFAULT_RENDER_SCALE
var vsync := DEFAULT_VSYNC


func _ready() -> void:
	_load()
	_apply()


func set_render_scale(value: float) -> void:
	render_scale = clampf(value, RENDER_SCALE_MIN, 1.0)
	_apply()
	_save()
	changed.emit()


func set_vsync(on: bool) -> void:
	vsync = on
	_apply()
	_save()
	changed.emit()


func reset_to_defaults() -> void:
	render_scale = DEFAULT_RENDER_SCALE
	vsync = DEFAULT_VSYNC
	_apply()
	_save()
	changed.emit()


func _apply() -> void:
	var vp := get_viewport()
	vp.scaling_3d_scale = render_scale
	# Bilinear at native scale costs nothing; FSR only when actually upscaling.
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if render_scale >= 0.999 \
			else Viewport.SCALING_3D_MODE_FSR
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	render_scale = clampf(float(cfg.get_value("display", "render_scale", DEFAULT_RENDER_SCALE)),
			RENDER_SCALE_MIN, 1.0)
	vsync = bool(cfg.get_value("display", "vsync", DEFAULT_VSYNC))


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "render_scale", render_scale)
	cfg.set_value("display", "vsync", vsync)
	cfg.save(PATH)
