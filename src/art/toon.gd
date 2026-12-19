class_name Toon
extends RefCounted
## Converts imported models to the game's toon look (cel shading + ink outline).
##
## Usage: `Toon.apply(model_root)` once after instancing a .glb (or a whole level).
## Each StandardMaterial3D surface becomes a shared toon ShaderMaterial with the
## same albedo colour/texture; materials whose name contains "felt" get the felt
## variant, materials named "snow*" get the sparkly snow shader and "noline" ones skip
## the outline. With `outline`, an inverted-hull ink pass is chained as next_pass and
## meshes with hard edges get smoothed normals in CUSTOM0 so the hull never splits.
## Safe to call repeatedly: already converted surfaces are left alone.
## Set meta "no_outline" = true on a MeshInstance3D to skip its outline.

const TOON_SHADER := preload("res://src/shaders/toon.gdshader")
const FELT_SHADER := preload("res://src/shaders/toon_felt.gdshader")
const OUTLINE_SHADER := preload("res://src/shaders/toon_outline.gdshader")
const SNOW_MATERIAL := preload("res://src/art/snow_material.tres")
const INK := Color("#26222B")

## Give meshes with hard edges smoothed outline normals (CUSTOM0). Disable to debug.
static var smooth_hard_edges := true

static var _materials: Dictionary = {}
static var _smoothed: Dictionary = {}
static var _outline: ShaderMaterial


## Walks `root`, replacing each surface's StandardMaterial3D with the toon shader
## (keeping its albedo colour/texture) and optionally adding an ink outline pass.
static func apply(root: Node, outline: bool = true) -> void:
	if root is MeshInstance3D:
		_convert(root as MeshInstance3D, outline)
	for child in root.get_children():
		apply(child, outline)


## A toon material for a flat colour, shared by everything with the same settings.
static func make_material(color: Color, felt: bool = false, outline: bool = true) -> ShaderMaterial:
	var key := "%s|%s|%s" % [color.to_html(), felt, outline]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = FELT_SHADER if felt else TOON_SHADER
	m.set_shader_parameter("albedo", color)
	if outline:
		m.next_pass = outline_material()
	_materials[key] = m
	return m


## Gives everything under `root` its own, heavier (or lighter) ink outline, leaving the shared
## materials alone. Used for the goose so its white body reads against white snow.
static func set_outline_width(root: Node, width_px: float) -> void:
	var ink := outline_material().duplicate() as ShaderMaterial
	ink.set_shader_parameter("width_px", width_px)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			var m := mi.get_surface_override_material(i)
			if m != null and m.next_pass == outline_material():
				var own := m.duplicate() as Material
				own.next_pass = ink
				mi.set_surface_override_material(i, own)


## The shared ink outline material (tweak its `width_px` to restyle every outline).
static func outline_material() -> ShaderMaterial:
	if _outline == null:
		_outline = ShaderMaterial.new()
		_outline.shader = OUTLINE_SHADER
		_outline.set_shader_parameter("outline_color", INK)
	return _outline


static func _convert(mi: MeshInstance3D, outline: bool) -> void:
	var mesh := mi.mesh
	if mesh == null:
		return
	var want_outline: bool = outline and not mi.get_meta("no_outline", false)
	if want_outline and smooth_hard_edges and mesh is ArrayMesh:
		mesh = _smooth_normals(mesh as ArrayMesh)
		if mesh != mi.mesh:
			mi.mesh = mesh
	for i in mesh.get_surface_count():
		var src := mi.get_surface_override_material(i)
		if src == null:
			src = mesh.surface_get_material(i)
		if src is BaseMaterial3D:
			var toon := _toon_from(src as BaseMaterial3D, want_outline)
			if toon != null:
				mi.set_surface_override_material(i, toon)


static func _toon_from(src: BaseMaterial3D, outline: bool) -> ShaderMaterial:
	# Leave see-through materials (glass, ice overlays) as they are.
	if src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and src.albedo_color.a < 0.99:
		return null
	var lname := src.resource_name.to_lower()
	if lname.contains("noline"):
		outline = false
	if lname.begins_with("snow"):
		return _snow(outline)
	var felt := lname.contains("felt")
	var tex := src.albedo_texture
	var emissive := src.emission_enabled
	var key := "%s|%s|%s|%s|%s|%s|%s" % [src.albedo_color.to_html(), tex.get_rid() if tex else "",
		felt, outline, src.uv1_scale, src.emission if emissive else "", src.emission_energy_multiplier if emissive else 0.0]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.resource_name = "toon_" + src.resource_name
	m.shader = FELT_SHADER if felt else TOON_SHADER
	m.set_shader_parameter("albedo", src.albedo_color)
	if tex:
		m.set_shader_parameter("albedo_texture", tex)
		m.set_shader_parameter("use_texture", true)
		m.set_shader_parameter("uv1_scale", src.uv1_scale)
		m.set_shader_parameter("uv1_offset", src.uv1_offset)
	if emissive:
		m.set_shader_parameter("emission", src.emission)
		m.set_shader_parameter("emission_energy", src.emission_energy_multiplier)
	if outline:
		m.next_pass = outline_material()
	_materials[key] = m
	return m


## Snow caps on props share the ground's sparkly snow shader.
static func _snow(outline: bool) -> ShaderMaterial:
	var key := "snow|%s" % outline
	if not _materials.has(key):
		var m: ShaderMaterial = SNOW_MATERIAL.duplicate()
		if outline:
			m.next_pass = outline_material()
		_materials[key] = m
	return _materials[key]


## Returns a copy of `mesh` with area-averaged normals in CUSTOM0 (w = 1) if it has
## hard edges, otherwise `mesh` itself. Skinned or blend-shaped meshes are returned
## unchanged (CUSTOM0 is not skinned; their organic shapes are smooth anyway).
static func _smooth_normals(mesh: ArrayMesh) -> ArrayMesh:
	if _smoothed.has(mesh):
		return _smoothed[mesh]
	var result := mesh
	if mesh.get_blend_shape_count() == 0:
		var all_arrays: Array = []
		var hard := false
		var ok := true
		for s in mesh.get_surface_count():
			var fmt := mesh.surface_get_format(s)
			if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES \
					or fmt & Mesh.ARRAY_FORMAT_BONES or fmt & Mesh.ARRAY_FORMAT_CUSTOM0:
				ok = false
				break
			all_arrays.append(mesh.surface_get_arrays(s))
		if ok:
			# Average normals per welded position across every surface, so hulls of
			# neighbouring material regions meet too.
			var sums: Dictionary = {}
			for arrays in all_arrays:
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
				if norms.is_empty():
					ok = false
					break
				for v in verts.size():
					var k := Vector3i((verts[v] * 2000.0).round())
					var n: Vector3 = norms[v]
					if sums.has(k):
						var prev: Vector3 = sums[k]
						if not hard and prev.normalized().dot(n) < 0.995:
							hard = true
						sums[k] = prev + n
					else:
						sums[k] = n
			if ok and hard:
				result = ArrayMesh.new()
				result.resource_name = mesh.resource_name
				for s in all_arrays.size():
					var arrays: Array = all_arrays[s]
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					var custom := PackedFloat32Array()
					custom.resize(verts.size() * 4)
					for v in verts.size():
						var n: Vector3 = sums[Vector3i((verts[v] * 2000.0).round())]
						n = n.normalized() if n.length_squared() > 1e-8 else Vector3.UP
						custom[v * 4] = n.x
						custom[v * 4 + 1] = n.y
						custom[v * 4 + 2] = n.z
						custom[v * 4 + 3] = 1.0
					arrays[Mesh.ARRAY_CUSTOM0] = custom
					var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
					result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
					result.surface_set_material(s, mesh.surface_get_material(s))
					result.surface_set_name(s, mesh.surface_get_name(s))
	_smoothed[mesh] = result
	return result
