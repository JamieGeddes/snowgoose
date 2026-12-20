extends Node
## Player display settings, persisted to user://settings.cfg. Autoload name: `Settings`.
##
## API for UI (all safe to call at any time; changes apply immediately and are saved):
##   Settings.render_scale: float          current 3D render scale, 0.5..1.0 (default 1.0)
##   Settings.vsync: bool                  vsync on/off (default true)
##   Settings.set_render_scale(v: float)   clamps to RENDER_SCALE_MIN..1.0; below 1.0 uses FSR 1.0 upscaling
##   Settings.set_vsync(on: bool)
##   Settings.RENDER_SCALE_STEPS           suggested values for a selector: [0.5, 0.67, 0.75, 0.85, 1.0]
##   Settings.tips: bool                   Frozen Pond control tips on/off (default true)
##   Settings.tips_done: Array[StringName] tips already learned or seen (TutorialCoach ids)
##   Settings.set_tips(on: bool)           turning tips on clears tips_done, so they all show again
##   Settings.mark_tip_done(id)
##   Settings.reset_to_defaults()
##   signal changed                        emitted after any setting changes
## The 2D UI is never scaled; only the 3D viewport is.

signal changed

const PATH := "user://settings.cfg"
const RENDER_SCALE_MIN := 0.5
const RENDER_SCALE_STEPS: Array[float] = [0.5, 0.67, 0.75, 0.85, 1.0]
const DEFAULT_RENDER_SCALE := 1.0
const DEFAULT_VSYNC := true
const DEFAULT_TIPS := true
## Compatibility renderer only: the most 3D pixels per frame that still get 4x MSAA (a little
## over 1080p). Larger canvases, such as a Retina or 4K screen, get 2x.
const MSAA_4X_MAX_PIXELS := 2_600_000

var render_scale := DEFAULT_RENDER_SCALE
var vsync := DEFAULT_VSYNC
var tips := DEFAULT_TIPS
var tips_done: Array[StringName] = []


func _ready() -> void:
	_load()
	_apply()
	get_window().size_changed.connect(_apply_msaa)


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


func set_tips(on: bool) -> void:
	tips = on
	if on:
		tips_done.clear()
	_save()
	changed.emit()


func mark_tip_done(id: StringName) -> void:
	if tips_done.has(id):
		return
	tips_done.append(id)
	_save()


func reset_to_defaults() -> void:
	render_scale = DEFAULT_RENDER_SCALE
	vsync = DEFAULT_VSYNC
	tips = DEFAULT_TIPS
	_apply()
	_save()
	changed.emit()


func _apply() -> void:
	var vp := get_viewport()
	vp.scaling_3d_scale = render_scale
	# Bilinear at native scale costs nothing; FSR only when actually upscaling, and only where
	# the renderer has it (Compatibility, the web build, does not).
	var fsr := render_scale < 0.999 and RenderingServer.get_current_rendering_method() != "gl_compatibility"
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if fsr else Viewport.SCALING_3D_MODE_BILINEAR
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	_apply_msaa()


## Compatibility (the web build) has no screen-space AA, so it relies on MSAA, sized to the canvas.
## Forward+ keeps the project's own anti-aliasing settings.
func _apply_msaa() -> void:
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return
	get_viewport().msaa_3d = compatibility_msaa(get_window().size, render_scale)


static func compatibility_msaa(window_size: Vector2i, scale: float) -> Viewport.MSAA:
	var pixels := float(window_size.x) * float(window_size.y) * scale * scale
	return Viewport.MSAA_4X if pixels <= MSAA_4X_MAX_PIXELS else Viewport.MSAA_2X


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	render_scale = clampf(float(cfg.get_value("display", "render_scale", DEFAULT_RENDER_SCALE)),
			RENDER_SCALE_MIN, 1.0)
	vsync = bool(cfg.get_value("display", "vsync", DEFAULT_VSYNC))
	tips = bool(cfg.get_value("tutorial", "tips", DEFAULT_TIPS))
	tips_done.clear()
	for id in cfg.get_value("tutorial", "tips_done", []):
		tips_done.append(StringName(str(id)))


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "render_scale", render_scale)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("tutorial", "tips", tips)
	var ids: Array[String] = []
	for id in tips_done:
		ids.append(String(id))
	cfg.set_value("tutorial", "tips_done", ids)
	cfg.save(PATH)
