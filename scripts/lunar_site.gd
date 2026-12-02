class_name LunarSite
extends Node3D

const CELL_SIZE := 2.3
const TERRAIN_SEED := 1972
const SUN_ROTATION := Vector3(-22.0, -90.0, 0.0)
const DAY_COLOR := Color(1.0, 0.985, 0.96)
const DAY_ENERGY := 3.2
const NIGHT_COLOR := Color(0.55, 0.66, 1.0)
const NIGHT_ENERGY := 0.22
const DAY_AMBIENT_COLOR := Color(0.78, 0.78, 0.8)
const NIGHT_AMBIENT_COLOR := Color(0.45, 0.54, 0.76)
const DAY_AMBIENT_ENERGY := 0.09
const NIGHT_AMBIENT_ENERGY := 0.055
const REGOLITH_SHADER := preload("res://shaders/regolith.gdshader")

var terrain: LunarTerrain
var current_seed := TERRAIN_SEED
var terrain_material: ShaderMaterial
var skirt_material: ShaderMaterial
var overlay_image: Image
var overlay_texture: ImageTexture
var rock_material: StandardMaterial3D
## Cell -> Array of [MultiMesh, instance index, Transform3D, sink] for clearable rocks.
var cell_rocks: Dictionary = {}
var hidden_rocks: Dictionary = {}
var rock_nodes: Array[MultiMeshInstance3D] = []
var boulders: Array[MeshInstance3D] = []
var graded_order: Array[Vector2i] = []
var models: Dictionary = {}
var power_line_models: Dictionary = {}
var landers: Dictionary = {}
var indicators: Dictionary = {}
var preview: MeshInstance3D
var preview_links: Dictionary = {}
var preview_root: Node3D
var preview_ghost: LunarModule
var preview_ghost_kind := ""
var preview_ports_root: Node3D
var path_preview_root: Node3D
var selection_box: Node3D
var sun: DirectionalLight3D
var environment_settings: Environment
var good_material: StandardMaterial3D
var bad_material: StandardMaterial3D
var neutral_material: StandardMaterial3D
var selection_material: StandardMaterial3D
var selection_corner_material: StandardMaterial3D
var selection_fill_material: StandardMaterial3D
var ghost_good_material: StandardMaterial3D
var ghost_bad_material: StandardMaterial3D
var port_service_open_mat: StandardMaterial3D
var port_service_mated_mat: StandardMaterial3D
var port_power_open_mat: StandardMaterial3D
var port_power_mated_mat: StandardMaterial3D


func _ready() -> void:
	good_material = _material(Color(0.3, 0.95, 0.72), true)
	bad_material = _material(Color(1.0, 0.29, 0.2), true)
	neutral_material = _material(Color(0.4, 0.73, 0.92), true)
	for material in [good_material, bad_material]:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color.a = 0.42
	ghost_good_material = _material(Color(0.32, 0.92, 0.78), true)
	ghost_good_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_good_material.albedo_color.a = 0.36
	ghost_bad_material = _material(Color(1.0, 0.32, 0.24), true)
	ghost_bad_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_bad_material.albedo_color.a = 0.36
	port_service_open_mat = _material(Color(0.28, 0.84, 0.96), true)
	port_service_mated_mat = _material(Color(0.22, 1.0, 0.56), true)
	port_power_open_mat = _material(Color(0.96, 0.72, 0.18), true)
	port_power_mated_mat = _material(Color(0.75, 1.0, 0.25), true)

	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color(0.003, 0.004, 0.007)
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = DAY_AMBIENT_COLOR
	settings.ambient_light_energy = DAY_AMBIENT_ENERGY
	settings.tonemap_mode = Environment.TONE_MAPPER_ACES
	settings.tonemap_exposure = 1.05
	# Airless sky: no fog/haze; a touch of extra contrast keeps the vacuum look crisp.
	settings.fog_enabled = false
	settings.adjustment_enabled = true
	settings.adjustment_contrast = 1.18
	environment_settings = settings
	environment.environment = settings
	add_child(environment)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = SUN_ROTATION
	sun.light_color = DAY_COLOR
	sun.light_energy = DAY_ENERGY
	sun.shadow_enabled = true
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 0.8
	sun.shadow_blur = 0.35
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 70.0
	add_child(sun)
	terrain = LunarTerrain.new()
	terrain.generate(TERRAIN_SEED)
	_terrain()
	_scatter_rocks()
	_boulders()
	preview = _box(self, Vector3(CELL_SIZE * 0.96, 0.05, CELL_SIZE * 0.96),
		Vector3.ZERO, good_material)
	preview.visible = false
	preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_preview_links()
	preview_root = Node3D.new()
	preview_root.name = "PreviewGhostRoot"
	preview_root.visible = false
	add_child(preview_root)
	preview_ports_root = Node3D.new()
	preview_ports_root.name = "PreviewPorts"
	preview_root.add_child(preview_ports_root)
	path_preview_root = Node3D.new()
	path_preview_root.name = "PathPreviewRoot"
	path_preview_root.visible = false
	add_child(path_preview_root)
	_build_selection_box()


static func cell_position(cell: Vector2i) -> Vector3:
	return Vector3(cell.x * CELL_SIZE, 0, cell.y * CELL_SIZE)


static func world_cell(point: Vector3) -> Vector2i:
	return Vector2i(roundi(point.x / CELL_SIZE), roundi(point.z / CELL_SIZE))


func _material(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.83
	if unshaded:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


func _box(parent: Node3D, size: Vector3, at: Vector3,
		material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance


func _cylinder(parent: Node3D, radius: float, height: float, at: Vector3,
		material: Material, top_ratio: float = 1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * top_ratio
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	parent.add_child(instance)
	return instance


func _terrain() -> void:
	overlay_image = Image.create(21, 21, false, Image.FORMAT_RGBA8)
	overlay_texture = ImageTexture.create_from_image(overlay_image)
	terrain_material = ShaderMaterial.new()
	terrain_material.shader = REGOLITH_SHADER
	terrain_material.set_shader_parameter("height_tex", terrain.height_texture)
	terrain_material.set_shader_parameter("surface_tex", terrain.surface_texture)
	terrain_material.set_shader_parameter("overlay_tex", overlay_texture)
	terrain_material.set_shader_parameter("detail_normal", terrain.detail_normal)
	terrain_material.set_shader_parameter("detail_albedo", terrain.detail_albedo)
	terrain_material.set_shader_parameter("terrain_size", LunarTerrain.SIZE)
	terrain_material.set_shader_parameter("texel", LunarTerrain.TEXEL)
	terrain_material.set_shader_parameter("cell_size", CELL_SIZE)
	terrain_material.set_shader_parameter("map_radius", float(ColonySimulation.MAP_RADIUS))
	terrain_material.set_shader_parameter("sun_dir", sun.global_basis.z.normalized())
	var plane := PlaneMesh.new()
	plane.size = Vector2(LunarTerrain.SIZE, LunarTerrain.SIZE)
	plane.subdivide_width = 511
	plane.subdivide_depth = 511
	var ground := MeshInstance3D.new()
	ground.name = "Regolith"
	ground.mesh = plane
	ground.material_override = terrain_material
	ground.extra_cull_margin = 8.0
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	skirt_material = terrain_material.duplicate()
	skirt_material.set_shader_parameter("far_mode", 1.0)
	var far := PlaneMesh.new()
	far.size = Vector2(700, 700)
	var skirt := MeshInstance3D.new()
	skirt.name = "FarRegolith"
	skirt.mesh = far
	skirt.material_override = skirt_material
	skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(skirt)


## Irregular faceted rock: a jittered low-poly sphere with a flattened, buried base.
func _rock_mesh(seed_value: int, segments: int, rings: int, smooth: bool = false) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 1.6
	var sphere := SphereMesh.new()
	sphere.radial_segments = segments
	sphere.rings = rings
	var arrays := sphere.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var stretch := Vector3(rng.randf_range(0.8, 1.25), rng.randf_range(0.5, 0.85),
		rng.randf_range(0.75, 1.15))
	# Random plane cuts chip the blob into flat, angular fracture faces.
	var cuts: Array[Plane] = []
	for i in range(rng.randi_range(7, 12)):
		var normal := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1), rng.randf_range(-1, 1)).normalized()
		cuts.append(Plane(normal, rng.randf_range(0.26, 0.42)))
	for i in range(vertices.size()):
		var direction := vertices[i].normalized()
		var radius := 0.5 * (1.0 + 0.42 * noise.get_noise_3dv(direction * 1.3)
			+ 0.12 * noise.get_noise_3dv(direction * 4.0 + Vector3(9, 3, 1))
			+ 0.05 * noise.get_noise_3dv(direction * 11.0 + Vector3(2, 7, 5)))
		var v := direction * radius * stretch
		for cut in cuts:
			var excess := cut.distance_to(v)
			if excess > 0.0:
				v -= cut.normal * excess
		if v.y < -0.12:
			v.y = -0.12 + (v.y + 0.12) * 0.35
		vertices[i] = v
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	if smooth:
		for i in range(indices.size()):
			tool.add_vertex(vertices[indices[i]])
		tool.index()
		tool.generate_normals()
		return tool.commit()
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		var normal := (c - a).cross(b - a)
		if normal.length_squared() < 0.0000001:
			continue
		tool.set_normal(normal.normalized())
		for v in [a, b, c]:
			tool.add_vertex(v)
	return tool.commit()


func _scatter_rocks() -> void:
	rock_material = StandardMaterial3D.new()
	rock_material.vertex_color_use_as_albedo = true
	rock_material.albedo_color = Color(0.85, 0.85, 0.83)
	rock_material.albedo_texture = terrain.detail_albedo
	rock_material.normal_enabled = true
	rock_material.normal_texture = terrain.detail_normal
	rock_material.normal_scale = 0.8
	rock_material.uv1_triplanar = true
	rock_material.uv1_world_triplanar = true
	rock_material.uv1_scale = Vector3.ONE * 0.6
	rock_material.roughness = 1.0
	rock_material.metallic_specular = 0.08
	var rng := RandomNumberGenerator.new()
	rng.seed = current_seed + 99
	var limit := LunarTerrain.SIZE * 0.5 - 3.0
	var placements: Array = [[], [], [], [], []]
	# Pebble field: mostly uniform with clustering near fresh crater rims.
	for i in range(4500):
		var at := Vector2(rng.randf_range(-limit, limit), rng.randf_range(-limit, limit))
		placements[3 + i % 2].append([at, rng.randf_range(0.04, 0.12) * (1.0 + pow(rng.randf(), 6.0) * 1.5)])
	for crater in terrain.craters:
		if crater.w < 0.35:
			continue
		var count := int(crater.z * crater.z * crater.w * 9.0) + rng.randi_range(2, 6)
		for i in range(mini(count, 160)):
			var angle := rng.randf() * TAU
			var distance := crater.z * (0.65 + pow(rng.randf(), 1.8) * 1.4)
			var at := Vector2(crater.x, crater.y) + Vector2(cos(angle), sin(angle)) * distance
			if absf(at.x) > limit or absf(at.y) > limit:
				continue
			var size := lerpf(0.08, 0.32, pow(rng.randf(), 2.2)) * clampf(crater.z * 0.6, 0.6, 2.2)
			placements[i % 3].append([at, size])
			if rng.randf() < 0.8:
				placements[3 + i % 2].append([at + Vector2(rng.randf_range(-0.6, 0.6),
					rng.randf_range(-0.6, 0.6)), rng.randf_range(0.04, 0.1)])
	for i in range(220):
		var at := Vector2(rng.randf_range(-limit, limit), rng.randf_range(-limit, limit))
		placements[i % 3].append([at, lerpf(0.1, 0.45, pow(rng.randf(), 3.0))])
	for variant in range(5):
		var pebble := variant >= 3
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = _rock_mesh(current_seed + variant * 13, 6 if pebble else 9,
			4 if pebble else 6)
		var list: Array = placements[variant]
		multimesh.instance_count = list.size()
		for index in range(list.size()):
			var at: Vector2 = list[index][0]
			var size: float = list[index][1]
			var sink := size * rng.randf_range(0.05, 0.3)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).rotated(
				Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(),
				rng.randf_range(0.0, 0.35)).scaled(Vector3.ONE * size)
			var transform := Transform3D(basis, Vector3(at.x, terrain.height_at(at.x, at.y) - sink, at.y))
			multimesh.set_instance_transform(index, transform)
			var shade := rng.randf_range(0.72, 1.22)
			multimesh.set_instance_color(index, Color(shade, shade * 0.99, shade * 0.97))
			var cell := world_cell(transform.origin)
			for dx in [-1, 0, 1]:
				for dy in [-1, 0, 1]:
					var near := cell + Vector2i(dx, dy)
					var center := cell_position(near)
					var reach := CELL_SIZE * 0.5 + LunarTerrain.FEATHER * 0.5 + size * 0.4
					if absf(at.x - center.x) <= reach and absf(at.y - center.z) <= reach:
						if not cell_rocks.has(near):
							cell_rocks[near] = []
						cell_rocks[near].append([multimesh, index, transform, sink])
		var instance := MultiMeshInstance3D.new()
		instance.name = "Pebbles%d" % variant if pebble else "Rocks%d" % variant
		instance.multimesh = multimesh
		instance.material_override = rock_material
		if pebble:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)
		rock_nodes.append(instance)


func _boulders() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = current_seed + 7
	var spots: Array[Vector3] = SiteSurvey.BOULDERS.duplicate()
	while spots.size() < 22:
		var at := Vector2(rng.randf_range(-58, 58), rng.randf_range(-58, 58))
		if maxf(absf(at.x), absf(at.y)) > 27.0:
			spots.append(Vector3(at.x, at.y, rng.randf_range(0.5, 1.2)))
	for index in range(spots.size()):
		var spot := spots[index]
		var boulder := MeshInstance3D.new()
		boulder.name = "Boulder%d" % index
		boulder.mesh = _rock_mesh(current_seed + 500 + index, 22, 13)
		boulder.material_override = rock_material
		var size := spot.z * 1.6
		boulder.basis = Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size * 0.9, size))
		boulder.position = Vector3(spot.x, terrain.height_at(spot.x, spot.y) - size * 0.22, spot.y)
		add_child(boulder)
		boulders.append(boulder)


func _rebuild_terrain_for_seed(new_seed: int) -> void:
	current_seed = new_seed
	for node in rock_nodes:
		node.queue_free()
	rock_nodes.clear()
	cell_rocks.clear()
	hidden_rocks.clear()
	for boulder in boulders:
		boulder.queue_free()
	boulders.clear()
	graded_order.clear()
	terrain.generate(current_seed)
	for mat in [terrain_material, skirt_material]:
		mat.set_shader_parameter("height_tex", terrain.height_texture)
		mat.set_shader_parameter("surface_tex", terrain.surface_texture)
		mat.set_shader_parameter("detail_normal", terrain.detail_normal)
		mat.set_shader_parameter("detail_albedo", terrain.detail_albedo)
	_scatter_rocks()
	_boulders()


func pad_height(cell: Vector2i) -> float:
	return terrain.pad_height(cell, CELL_SIZE)


func surface_position(cell: Vector2i) -> Vector3:
	return cell_position(cell) + Vector3(0, pad_height(cell), 0)


func _sync_terrain(simulation: ColonySimulation) -> void:
	if simulation.site_seed != current_seed:
		_rebuild_terrain_for_seed(simulation.site_seed)
	var desired_order: Array = simulation.graded.keys()
	var stale := desired_order.size() < graded_order.size()
	if not stale:
		for i in range(graded_order.size()):
			if desired_order[i] != graded_order[i]:
				stale = true
				break
	if stale:
		terrain.restore()
		graded_order.clear()
		hidden_rocks.clear()
		for cell: Vector2i in cell_rocks:
			for entry: Array in cell_rocks[cell]:
				entry[0].set_instance_transform(entry[1], entry[2])
	for cell: Vector2i in simulation.graded:
		if terrain.pad_targets.has(cell):
			continue
		terrain.grade(cell, CELL_SIZE)
		graded_order.append(cell)
		for entry: Array in cell_rocks.get(cell, []):
			var hidden: Transform3D = entry[2]
			hidden_rocks[[entry[0], entry[1]]] = true
			entry[0].set_instance_transform(entry[1], Transform3D(Basis().scaled(Vector3.ZERO), hidden.origin))
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var near := cell + Vector2i(dx, dy)
				if near == cell or simulation.graded.has(near):
					continue
				for entry: Array in cell_rocks.get(near, []):
					if hidden_rocks.has([entry[0], entry[1]]):
						continue
					var moved: Transform3D = entry[2]
					moved.origin.y = terrain.height_at(moved.origin.x, moved.origin.z) - entry[3]
					entry[0].set_instance_transform(entry[1], moved)
	terrain.upload()
	for x in range(21):
		for y in range(21):
			var cell := Vector2i(x - 10, y - 10)
			overlay_image.set_pixel(x, y, Color(
				1.0 if simulation.has_ice(cell) else 0.0,
				1.0 if simulation.blocked.has(cell) else 0.0,
				1.0 if simulation.graded.has(cell) else 0.0))
	overlay_texture.update(overlay_image)


func set_overlay(enabled: bool) -> void:
	terrain_material.set_shader_parameter("overlay_strength", 1.0 if enabled else 0.0)


func synchronize(simulation: ColonySimulation) -> void:
	_sync_terrain(simulation)
	for cell: Vector2i in models.keys():
		if not simulation.buildings.has(cell):
			models[cell].queue_free()
			models.erase(cell)
			indicators.erase(cell)
	for cell: Vector2i in power_line_models.keys():
		if not simulation.power_lines.has(cell):
			power_line_models[cell].queue_free()
			power_line_models.erase(cell)
	for cell: Vector2i in landers.keys():
		if not simulation.buildings.has(cell) or simulation.buildings[cell]["kind"] != "landing_pad":
			landers[cell].queue_free()
			landers.erase(cell)
	for cell: Vector2i in simulation.buildings:
		var building: Dictionary = simulation.buildings[cell]
		if models.has(cell) and (
			models[cell].get_meta("kind") != building["kind"]
			or int(models[cell].get_meta("building_id", -1)) != int(building["id"])
		):
			models[cell].queue_free()
			models.erase(cell)
			indicators.erase(cell)
		if not models.has(cell):
			_create_module(cell, building["kind"], int(building["id"]))
		var model: LunarModule = models[cell]
		model.position = surface_position(cell)
		model.set_facing(int(building.get("facing", 0)))
		model.set_connections(
			int(building.get("service_mask", 0)),
			int(building.get("power_mask", 0))
		)
		model.set_build_progress(float(building.get("build_progress", 1.0)))
		model.set_condition(
			str(building.get("condition", ColonySimulation.CONDITION_OPERATIONAL)),
			float(building.get("repair_progress", 1.0))
		)
		model.set_heat_load(float(building.get("heat_load", 0.0)))
		model.set_active(building["active"])
		model.set_storage_state(
			float(building.get("storage_fill", 0.0)),
			int(building.get("storage_flow", 0))
		)
		if building["kind"] == "landing_pad":
			if not landers.has(cell):
				_create_lander(cell)
			landers[cell].position = surface_position(cell)
	for cell: Vector2i in simulation.power_lines:
		var pl: Dictionary = simulation.power_lines[cell]
		if not power_line_models.has(cell):
			_create_power_line(cell)
		var pl_model: LunarModule = power_line_models[cell]
		pl_model.position = surface_position(cell)
		pl_model.set_connections(0, int(pl.get("power_mask", 0)))
		pl_model.set_active(bool(pl.get("active", false)))
	sync_landers(simulation)
	sync_lighting(simulation)


func _build_preview_links() -> void:
	for dir: Vector2i in ColonySimulation.NEIGHBORS:
		var horizontal := dir.x != 0
		var bar_size := Vector3(CELL_SIZE * 0.62, 0.12, 0.28) if horizontal else Vector3(0.28, 0.12, CELL_SIZE * 0.62)
		var bar := _box(self, bar_size, Vector3.ZERO, neutral_material)
		bar.visible = false
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		preview_links[dir] = bar


func show_preview_links(cell: Vector2i, simulation: ColonySimulation, enabled: bool) -> void:
	if not enabled or simulation == null:
		hide_preview_links()
		return
	var origin := surface_position(cell)
	for dir: Vector2i in preview_links:
		var bar: MeshInstance3D = preview_links[dir]
		var nb := cell + dir
		if simulation.buildings.has(nb) or simulation.power_lines.has(nb):
			var nb_pos := surface_position(nb)
			bar.position = origin.lerp(nb_pos, 0.5) + Vector3(0, 0.18, 0)
			bar.visible = true
		else:
			bar.visible = false


func hide_preview_links() -> void:
	for bar: MeshInstance3D in preview_links.values():
		bar.visible = false


func _build_selection_box() -> void:
	selection_material = _material(Color(0.32, 0.9, 1.0, 0.92), true)
	selection_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	selection_corner_material = _material(Color(0.76, 0.98, 1.0, 1.0), true)
	selection_fill_material = _material(Color(0.28, 0.85, 1.0, 0.14), true)
	selection_fill_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	selection_box = Node3D.new()
	selection_box.name = "SelectionBox"
	selection_box.visible = false
	add_child(selection_box)
	var span := CELL_SIZE * 1.08
	var half := span * 0.5
	var rail := 0.09
	var rail_h := 0.08
	var inner_span := span - rail * 2.0
	var fill := _box(selection_box, Vector3(inner_span, 0.02, inner_span),
		Vector3(0, -0.025, 0), selection_fill_material)
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for edge in [
		[Vector3(span, rail_h, rail), Vector3(0, 0, -half + rail * 0.5)],
		[Vector3(span, rail_h, rail), Vector3(0, 0, half - rail * 0.5)],
		[Vector3(rail, rail_h, inner_span), Vector3(-half + rail * 0.5, 0, 0)],
		[Vector3(rail, rail_h, inner_span), Vector3(half - rail * 0.5, 0, 0)],
	]:
		var bar := _box(selection_box, edge[0], edge[1], selection_material)
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var corner_len := 0.48
	var corner_w := 0.13
	var corner_h := 0.14
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var cx := sx * (half - corner_len * 0.5)
			var cz := sz * (half - corner_w * 0.5)
			var hbar := _box(selection_box, Vector3(corner_len, corner_h, corner_w),
				Vector3(cx, 0.03, cz), selection_corner_material)
			hbar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var vx := sx * (half - corner_w * 0.5)
			var vz := sz * (half - corner_len * 0.5)
			var vbar := _box(selection_box, Vector3(corner_w, corner_h, corner_len),
				Vector3(vx, 0.03, vz), selection_corner_material)
			vbar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func set_selection(cell: Vector2i, enabled: bool) -> void:
	selection_box.visible = enabled
	if enabled:
		selection_box.position = surface_position(cell) + Vector3(0, 0.08, 0)


func hide_previews() -> void:
	preview.visible = false
	preview_root.visible = false
	path_preview_root.visible = false
	hide_preview_links()


func show_preview(cell: Vector2i, valid: bool, enabled: bool) -> void:
	preview.visible = enabled
	preview.position = surface_position(cell) + Vector3(0, 0.06, 0)
	preview.material_override = good_material if valid else bad_material
	preview_root.visible = false
	path_preview_root.visible = false
	if not enabled or not valid:
		hide_preview_links()


## Renders a translucent 3D module ghost with Cyan Service Port arrows and Amber Power Port indicators.
func show_module_preview(kind: String, cell: Vector2i, facing: int, valid: bool,
		enabled: bool, connection_masks: Dictionary = {}) -> void:
	preview.visible = enabled
	preview.position = surface_position(cell) + Vector3(0, 0.06, 0)
	preview.material_override = good_material if valid else bad_material
	path_preview_root.visible = false
	if not enabled or not BuildingCatalog.has_kind(kind):
		preview_root.visible = false
		return
	var canonical := BuildingCatalog.canonical_kind(kind)
	if preview_ghost_kind != canonical or preview_ghost == null:
		if preview_ghost != null:
			preview_ghost.queue_free()
		preview_ghost = LunarModule.new()
		preview_ghost.build(canonical)
		preview_root.add_child(preview_ghost)
		preview_ghost_kind = canonical
	preview_root.visible = true
	preview_root.position = surface_position(cell)
	preview_ghost.set_facing(facing)
	var s_mask := int(connection_masks.get("service", 0))
	var p_mask := int(connection_masks.get("power", 0))
	preview_ghost.set_connections(s_mask, p_mask)
	_tint_ghost_subtree(preview_ghost, ghost_good_material if valid else ghost_bad_material)
	_rebuild_preview_port_markers(canonical, facing, s_mask, p_mask)


func show_line_preview(kind: String, path: Array[Vector2i], simulation: ColonySimulation) -> void:
	preview.visible = false
	preview_root.visible = false
	for child in path_preview_root.get_children():
		child.queue_free()
	if path.is_empty():
		path_preview_root.visible = false
		return
	path_preview_root.visible = true
	var canonical := BuildingCatalog.canonical_kind(kind)
	var unit_cost := float(BuildingCatalog.definition(canonical)["cost"])
	var running_cost := 0.0
	for cell in path:
		var already: bool = (
			(canonical == "power_line" and simulation.power_lines.has(cell))
			or (canonical == "tunnel" and simulation.buildings.has(cell) and str(simulation.buildings[cell]["kind"]) == "tunnel")
		)
		var valid := true
		if not already:
			var err := simulation.placement_error(canonical, cell)
			running_cost += unit_cost
			valid = err.is_empty() and simulation.credits >= running_cost
		var pad := _box(path_preview_root, Vector3(CELL_SIZE * 0.90, 0.08, CELL_SIZE * 0.90),
			surface_position(cell) + Vector3(0, 0.07, 0),
			neutral_material if already else (good_material if valid else bad_material))
		pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var marker_y := 1.62 if canonical == "power_line" else 0.78
		var marker := _box(path_preview_root,
			Vector3(0.42, 0.16, 0.42) if canonical == "power_line" else Vector3(0.68, 0.56, 0.68),
			surface_position(cell) + Vector3(0, marker_y, 0),
			port_power_open_mat if canonical == "power_line" else (port_service_mated_mat if valid else bad_material))
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _tint_ghost_subtree(node: Node, material: Material) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif node is OmniLight3D:
		(node as OmniLight3D).visible = false
	for child in node.get_children():
		_tint_ghost_subtree(child, material)


func _rebuild_preview_port_markers(canonical: String, facing: int, s_mask: int, p_mask: int) -> void:
	for child in preview_ports_root.get_children():
		child.queue_free()
	var s_ports := BuildingCatalog.world_service_ports(canonical, facing)
	var p_ports := BuildingCatalog.world_power_ports(canonical, facing)
	for dir in s_ports:
		var mated := (s_mask & BuildingCatalog.dir_bit(dir)) != 0
		var mat := port_service_mated_mat if mated else port_service_open_mat
		var base := Vector3(dir.x, 0, dir.y) * 1.12 + Vector3(0, LunarModule.SERVICE_PORT_Y, 0)
		var bar := _box(preview_ports_root,
			Vector3(0.46 if dir.y != 0 else 0.14, 0.14, 0.14 if dir.y != 0 else 0.46),
			base, mat)
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for dir in p_ports:
		if dir in s_ports and canonical != "power_line":
			continue
		var mated := (p_mask & BuildingCatalog.dir_bit(dir)) != 0
		var mat := port_power_mated_mat if mated else port_power_open_mat
		var y := 1.64 if canonical == "power_line" else LunarModule.POWER_PORT_Y
		var lug := _box(preview_ports_root, Vector3(0.22, 0.16, 0.22),
			Vector3(dir.x, 0, dir.y) * 1.10 + Vector3(0, y, 0), mat)
		lug.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _create_module(cell: Vector2i, kind: String, building_id: int = -1) -> void:
	var model := LunarModule.new()
	model.build(kind)
	model.set_meta("building_id", building_id)
	model.position = surface_position(cell)
	add_child(model)
	models[cell] = model
	indicators[cell] = model.status


func _create_power_line(cell: Vector2i) -> void:
	var model := LunarModule.new()
	model.build("power_line")
	model.position = surface_position(cell)
	add_child(model)
	power_line_models[cell] = model


func _create_lander(cell: Vector2i) -> void:
	var lander := SupplyLander.new()
	lander.position = surface_position(cell)
	add_child(lander)
	landers[cell] = lander


func sync_landers(simulation: ColonySimulation) -> void:
	for cell: Vector2i in landers:
		landers[cell].apply_delivery(simulation.delivery_for_cell(cell))


func sync_lighting(simulation: ColonySimulation) -> void:
	var daylight := simulation.daylight_factor()
	sun.light_energy = lerpf(NIGHT_ENERGY, DAY_ENERGY, daylight)
	sun.light_color = NIGHT_COLOR.lerp(DAY_COLOR, daylight)
	if environment_settings != null:
		environment_settings.ambient_light_energy = lerpf(
			NIGHT_AMBIENT_ENERGY, DAY_AMBIENT_ENERGY, daylight
		)
		environment_settings.ambient_light_color = NIGHT_AMBIENT_COLOR.lerp(
			DAY_AMBIENT_COLOR, daylight
		)


func advance_modules(delta: float, simulation: ColonySimulation = null) -> void:
	for model: LunarModule in models.values():
		model.advance(delta)
	for pl_model: LunarModule in power_line_models.values():
		pl_model.advance(delta)
	if simulation != null:
		sync_landers(simulation)
		sync_lighting(simulation)
