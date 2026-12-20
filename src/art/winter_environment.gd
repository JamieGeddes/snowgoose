class_name WinterEnvironment
extends Node3D
## Drop-in winter lighting: sky, low sun, ambient, haze, and snowfall that follows
## the active camera. Instance winter_environment.tscn once per level.

## Where the snow volume sits relative to the camera (ahead and above it).
@export var snow_offset := Vector3(0.0, 9.0, -6.0)
@export var snow_enabled := true:
	set(v):
		snow_enabled = v
		if is_node_ready():
			_snow.emitting = v
			_snow.visible = v

## Screen-space ambient occlusion. Off by default: costs about 5-6 ms at 4K on an M4
## and the outlines and coloured shadows already ground objects.
@export var ambient_occlusion := false:
	set(v):
		ambient_occlusion = v
		if is_node_ready():
			world_environment.environment.ssao_enabled = v

@onready var _snow: GPUParticles3D = $Snowfall
@onready var sun: DirectionalLight3D = $Sun
@onready var world_environment: WorldEnvironment = $WorldEnvironment


func _ready() -> void:
	# Cleaner shadow edges than the project default; the PSSM splits stay at 2.
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	_snow.emitting = snow_enabled
	_snow.visible = snow_enabled
	world_environment.environment.ssao_enabled = ambient_occlusion
	_move_ambient_into_shaders()


## On the Compatibility renderer (the web build) the toon shaders add the ambient light
## themselves (see `toon_ambient` in toon_light.gdshaderinc), so the engine's is switched off.
func _move_ambient_into_shaders() -> void:
	var ambient := Vector3.ZERO
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# The environment is shared between levels: change a copy, not the resource.
		var env := world_environment.environment.duplicate() as Environment
		var c := env.ambient_light_color.srgb_to_linear() * env.ambient_light_energy
		ambient = Vector3(c.r, c.g, c.b)
		env.ambient_light_energy = 0.0
		world_environment.environment = env
	RenderingServer.global_shader_parameter_set(&"toon_ambient", ambient)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not _snow.visible:
		return
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 1e-4 else Vector3.FORWARD
	var p := cam.global_position + fwd * -snow_offset.z
	p.y = cam.global_position.y + snow_offset.y
	_snow.global_position = p
