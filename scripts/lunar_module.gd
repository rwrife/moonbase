class_name LunarModule
extends Node3D

const SURFACE_SHADER := preload("res://shaders/module_surface.gdshader")
const DUST_COLOR := Color(0.23, 0.22, 0.20)
const SERVICE_PORT_Y := 0.78
const POWER_PORT_Y := 0.28
const RADIATOR_STOWED_YAW := 0.0
const RADIATOR_STOWED_CANT := 0.48
const RADIATOR_FEATHER_SWEEP := 0.22

var active := false
var operating_time := 0.0
var state_time := 0.0
var heat_load := 0.0
var radiator_phase := 0.0
var flow_time := 0.0
var storage_fill := 0.0
var storage_flow := 0
var crew_occupancy := 1.0
var eva_active := false
var eva_cycle_time := 0.0
var build_progress := 1.0
var condition := ColonySimulation.CONDITION_OPERATIONAL
var repair_progress := 1.0
var facing := 0
var service_mask := 0
var power_mask := 0
var _radiator_wings: Array[Node3D] = []

var foundation_root: Node3D
var body_root: Node3D
var construction_rig: Node3D
var construction_arm: Node3D
var construction_carriage: Node3D
var construction_tiers: Array[Node3D] = []
var construction_segments: Array[MeshInstance3D] = []
var damage_rig: Node3D
var hazard_placard: Node3D
var bent_panel: Node3D
var warning_lamps: Array[MeshInstance3D] = []
var repair_rig: Node3D
var repair_arm: Node3D
var repair_segments: Array[MeshInstance3D] = []
var _body_parts: Array[Dictionary] = []
var _rig_height := 1.8

## Dynamic cardinal port groups keyed by local/world Vector2i direction.
var _service_sleeves: Dictionary = {}
var _service_caps: Dictionary = {}
var _power_arms: Dictionary = {}
var _port_leds: Dictionary = {}

var mechanism: Node3D
var status: MeshInstance3D
var lamps: Array[MeshInstance3D] = []
var eva_hatch_lamps: Array[MeshInstance3D] = []
var flow_lamps: Array[MeshInstance3D] = []
var storage_segments: Array[MeshInstance3D] = []
var storage_gauge_bar: MeshInstance3D
var storage_gauge_pointer: Node3D
var _gauge_track_bottom := 0.0
var _gauge_track_height := 0.56
var windows: Array[MeshInstance3D] = []
var work_light: OmniLight3D
var silver: StandardMaterial3D
var white: StandardMaterial3D
var dark: StandardMaterial3D
var gold: ShaderMaterial
var blue: ShaderMaterial
var accent: StandardMaterial3D
var power_amber: StandardMaterial3D
var service_cyan: StandardMaterial3D
var lit: StandardMaterial3D
var unlit: StandardMaterial3D
var warn_lit: StandardMaterial3D
var warn_unlit: StandardMaterial3D
var repair_lit: StandardMaterial3D
var glass: StandardMaterial3D
var status_material: StandardMaterial3D
var _base_colors: Dictionary = {}
var _base_roughness: Dictionary = {}


func build(kind: String) -> void:
	var canonical := BuildingCatalog.canonical_kind(kind)
	set_meta("kind", canonical)
	silver = _material(Color(0.57, 0.61, 0.65), 0.8, 0.32)
	white = _material(Color(0.86, 0.87, 0.84), 0.15, 0.6)
	dark = _material(Color(0.055, 0.067, 0.08), 0.5, 0.75)
	accent = _material(BuildingCatalog.definition(canonical)["color"], 0.25, 0.5)
	power_amber = _material(Color(0.92, 0.66, 0.16), 0.35, 0.42)
	service_cyan = _material(Color(0.28, 0.76, 0.86), 0.2, 0.4)
	gold = ShaderMaterial.new()
	gold.shader = SURFACE_SHADER
	gold.set_shader_parameter("base_color", Color(0.72, 0.52, 0.22))
	blue = ShaderMaterial.new()
	blue.shader = SURFACE_SHADER
	blue.set_shader_parameter("solar_cells", true)
	blue.set_shader_parameter("base_color", Color(0.025, 0.075, 0.19))
	lit = _material(Color(0.32, 0.8, 0.67), 0.0, 0.4)
	lit.emission_enabled = true
	lit.emission = Color(0.12, 0.65, 0.42)
	lit.emission_energy_multiplier = 1.8
	unlit = _material(Color(0.07, 0.12, 0.12))
	warn_lit = _material(Color(0.95, 0.72, 0.18), 0.0, 0.35)
	warn_lit.emission_enabled = true
	warn_lit.emission = Color(0.95, 0.55, 0.08)
	warn_lit.emission_energy_multiplier = 2.2
	warn_unlit = _material(Color(0.16, 0.12, 0.08))
	repair_lit = _material(Color(0.32, 0.78, 0.96), 0.0, 0.35)
	repair_lit.emission_enabled = true
	repair_lit.emission = Color(0.18, 0.64, 0.92)
	repair_lit.emission_energy_multiplier = 1.9
	glass = _material(Color(0.035, 0.07, 0.1), 0.6, 0.2)
	glass.emission_enabled = true
	status_material = _material(Color(0.8, 0.19, 0.07))
	status_material.emission_enabled = true
	status_material.emission = Color(0.8, 0.09, 0.025)

	_base_colors = {
		"silver": silver.albedo_color,
		"white": white.albedo_color,
		"accent": accent.albedo_color,
		"gold": Color(0.72, 0.52, 0.22),
		"blue": Color(0.025, 0.075, 0.19),
	}
	_base_roughness = {
		"silver": silver.roughness,
		"white": white.roughness,
		"accent": accent.roughness,
	}

	foundation_root = Node3D.new()
	foundation_root.name = "Foundation"
	add_child(foundation_root)
	body_root = Node3D.new()
	body_root.name = "PrimaryStructure"
	add_child(body_root)

	_foundation(canonical)
	match canonical:
		"support_hub":
			_support_hub()
		"tunnel":
			_connection_tunnel()
		"power_line":
			_power_line()
		"habitat", "lab":
			_pressure_module(canonical)
		"medical_bay":
			_medical_bay()
		"galley_cupola":
			_galley_cupola()
		"eva_airlock":
			_eva_airlock()
		"solar":
			_solar_array()
		"ice", "oxygen":
			_processing_module(canonical)
		"reactor":
			_reactor()
		"radiator":
			_radiator_array()
		"battery":
			_battery_bank()
		"water_tank":
			_water_tank_farm()
		"oxygen_tank":
			_oxygen_reserve()
		"mine":
			_refinery()
		"landing_pad":
			_landing_pad()

	if not (canonical in ["support_hub", "tunnel", "power_line"]):
		_build_standard_connectors(canonical)

	var status_y := 0.24 if canonical == "landing_pad" else (0.34 if canonical == "power_line" else 0.46)
	status = _box(self, Vector3(0.24, 0.045, 0.1), Vector3(0, status_y, 1.06),
		status_material)
	status.name = "OperatingStatus"
	if not (canonical in ["tunnel", "power_line"]):
		var fixture_at := Vector3(-0.74, 1.52, -0.74) if canonical == "landing_pad" else Vector3(0.78, 1.5, 0.85)
		_box(body_root, Vector3(0.13, 0.08, 0.12), fixture_at, dark)
		_box(body_root, Vector3(0.09, 0.025, 0.08),
			fixture_at + Vector3(0, -0.045, 0.02), glass)
		work_light = OmniLight3D.new()
		work_light.name = "ServiceLight"
		work_light.position = fixture_at + Vector3(0, -0.12, 0.12)
		work_light.light_color = Color(1.0, 0.83, 0.59)
		work_light.light_energy = 0.45
		work_light.omni_range = 2.4
		body_root.add_child(work_light)

	_collect_body_parts()
	_build_state_overlays(canonical)
	build_progress = 1.0
	condition = ColonySimulation.CONDITION_OPERATIONAL
	repair_progress = 1.0
	active = false
	facing = 0
	service_mask = 0
	power_mask = 0
	_apply_connection_visuals()
	_apply_visual_state(true)


func set_facing(new_facing: int) -> void:
	var canonical := str(get_meta("kind", ""))
	var normalized := 0 if (canonical in ["support_hub", "tunnel", "power_line"]) else BuildingCatalog.normalize_facing(new_facing)
	if facing == normalized:
		return
	facing = normalized
	var deg := float(facing) * 90.0
	if foundation_root != null:
		foundation_root.rotation_degrees.y = deg
	if body_root != null:
		body_root.rotation_degrees.y = deg
	_apply_connection_visuals()
	_apply_radiator_pose()


func set_heat_load(load: float) -> void:
	heat_load = clampf(load, 0.0, 1.0)


func _sun_edge_on_yaw() -> float:
	var sun_euler := Vector3(
		deg_to_rad(LunarSite.SUN_ROTATION.x),
		deg_to_rad(LunarSite.SUN_ROTATION.y),
		deg_to_rad(LunarSite.SUN_ROTATION.z)
	)
	var sun_dir := -Basis.from_euler(sun_euler).z
	var world_yaw := atan2(-sun_dir.z, sun_dir.x)
	return wrapf(world_yaw - deg_to_rad(float(facing) * 90.0), -PI, PI)


func _apply_radiator_pose() -> void:
	if str(get_meta("kind", "")) != "radiator" or mechanism == null:
		return
	var deployed := active and _is_operational_visual()
	if deployed:
		mechanism.rotation.y = _sun_edge_on_yaw() + sin(radiator_phase) * RADIATOR_FEATHER_SWEEP
		for wing in _radiator_wings:
			wing.rotation.y = 0.0
	else:
		mechanism.rotation.y = RADIATOR_STOWED_YAW
		for i in range(_radiator_wings.size()):
			var side := -1.0 if i == 0 else 1.0
			_radiator_wings[i].rotation.y = side * RADIATOR_STOWED_CANT


func set_connections(new_service_mask: int, new_power_mask: int) -> void:
	if service_mask == new_service_mask and power_mask == new_power_mask:
		return
	service_mask = new_service_mask
	power_mask = new_power_mask
	_apply_connection_visuals()


func _apply_connection_visuals() -> void:
	var canonical := str(get_meta("kind", ""))
	var world_aligned := canonical in ["support_hub", "tunnel", "power_line"]
	for local_dir: Vector2i in _service_sleeves:
		var world_dir := local_dir if world_aligned else BuildingCatalog.rotate_dir(local_dir, facing)
		var connected := (service_mask & BuildingCatalog.dir_bit(world_dir)) != 0
		(_service_sleeves[local_dir] as Node3D).visible = connected
		if _service_caps.has(local_dir):
			(_service_caps[local_dir] as Node3D).visible = not connected
		if _port_leds.has(local_dir):
			var led: MeshInstance3D = _port_leds[local_dir]
			led.material_override = lit if (connected and active and _is_operational_visual()) else (service_cyan if connected else unlit)
	for local_dir: Vector2i in _power_arms:
		var world_dir := local_dir if world_aligned else BuildingCatalog.rotate_dir(local_dir, facing)
		var p_connected := (power_mask & BuildingCatalog.dir_bit(world_dir)) != 0
		var s_connected := (service_mask & BuildingCatalog.dir_bit(world_dir)) != 0
		if canonical == "support_hub":
			# Show dedicated HV power tap on open faces wired to a power line.
			(_power_arms[local_dir] as Node3D).visible = p_connected and not s_connected
		else:
			(_power_arms[local_dir] as Node3D).visible = p_connected


func set_active(value: bool) -> void:
	var was_active := active
	active = value
	_apply_connection_visuals()
	_apply_visual_state(not active or not was_active)


func set_storage_state(fill_ratio: float, flow_direction: int) -> void:
	var clamped_fill := clampf(fill_ratio, 0.0, 1.0)
	var clamped_flow := clampi(flow_direction, -1, 1)
	if is_equal_approx(storage_fill, clamped_fill) and storage_flow == clamped_flow:
		return
	storage_fill = clamped_fill
	storage_flow = clamped_flow
	_apply_storage_visuals()


func set_crew_support_state(occupancy: float, is_eva: bool) -> void:
	var clamped_occ := clampf(occupancy, 0.0, 1.0)
	if is_equal_approx(crew_occupancy, clamped_occ) and eva_active == is_eva:
		return
	crew_occupancy = clamped_occ
	eva_active = is_eva
	_apply_visual_state(false)


func set_build_progress(progress: float) -> void:
	var clamped := clampf(progress, 0.0, 1.0)
	if is_equal_approx(build_progress, clamped):
		return
	build_progress = clamped
	_apply_visual_state(true)


func set_condition(state: String, new_repair_progress: float = -1.0) -> void:
	var next_condition := state if (state in ColonySimulation.VALID_CONDITIONS) else condition
	var next_repair := repair_progress
	if next_condition == ColonySimulation.CONDITION_OPERATIONAL:
		next_repair = 1.0
	elif next_condition == ColonySimulation.CONDITION_DAMAGED:
		next_repair = 0.0
	elif new_repair_progress >= 0.0:
		next_repair = clampf(new_repair_progress, 0.0, 1.0)
	if next_condition == condition and is_equal_approx(next_repair, repair_progress):
		return
	var condition_changed := next_condition != condition
	condition = next_condition
	repair_progress = next_repair
	_apply_visual_state(condition_changed)


func set_repair_progress(progress: float) -> void:
	var clamped := clampf(progress, 0.0, 1.0)
	if is_equal_approx(repair_progress, clamped):
		return
	repair_progress = clamped
	_apply_visual_state(false)


func _is_operational_visual() -> bool:
	return build_progress >= 1.0 and condition == ColonySimulation.CONDITION_OPERATIONAL


func _apply_visual_state(reset_lamps: bool) -> void:
	var under_construction := build_progress < 1.0
	var damaged := not under_construction and condition == ColonySimulation.CONDITION_DAMAGED
	var repairing := not under_construction and condition == ColonySimulation.CONDITION_REPAIRING
	var operational_active := active and _is_operational_visual()

	# Progressive reveal of primary body parts from foundation upward.
	for entry: Dictionary in _body_parts:
		var node: Node3D = entry["node"]
		var threshold: float = entry["threshold"]
		node.visible = (not under_construction) or (build_progress >= threshold)

	# Construction rig visibility, truss tiers, crane elevation and progress strip.
	if construction_rig != null:
		construction_rig.visible = under_construction
		if under_construction:
			for i in range(construction_tiers.size()):
				var tier_threshold := float(i) / float(maxi(1, construction_tiers.size()))
				construction_tiers[i].visible = build_progress >= tier_threshold * 0.85
			if construction_carriage != null:
				construction_carriage.position.y = lerpf(0.38, maxf(0.56, _rig_height - 0.14), build_progress)
			_update_segment_strip(construction_segments, build_progress, warn_lit)

	# Damage rig visibility (non-color bent panel, hazard placard, twin strobe post).
	if damage_rig != null:
		damage_rig.visible = damaged

	# Repair rig visibility (repair arm, EVA tool rack, segmented progress bar).
	if repair_rig != null:
		repair_rig.visible = repairing
		if repairing:
			_update_segment_strip(repair_segments, repair_progress, repair_lit)

	# Dust darkening on shared structure materials.
	var wear := 0.0
	if damaged:
		wear = 1.0
	elif repairing:
		wear = clampf(1.0 - repair_progress * 0.85, 0.15, 1.0)
	_update_surface_wear(wear)

	# Status indicator, windows, work light and telemetry lamps.
	if under_construction:
		status_material.albedo_color = Color(0.92, 0.72, 0.24)
		status_material.emission = Color(0.78, 0.54, 0.12)
		status_material.emission_energy_multiplier = 1.1
	elif damaged:
		status_material.albedo_color = Color(0.92, 0.24, 0.08)
		status_material.emission = Color(0.85, 0.16, 0.04)
		status_material.emission_energy_multiplier = 1.4
	elif repairing:
		status_material.albedo_color = Color(0.28, 0.74, 0.95)
		status_material.emission = Color(0.16, 0.56, 0.85)
		status_material.emission_energy_multiplier = 1.3
	else:
		status_material.albedo_color = Color(0.19, 0.8, 0.5) if operational_active else Color(0.8, 0.19, 0.07)
		status_material.emission = Color(0.08, 0.55, 0.28) if operational_active else Color(0.6, 0.06, 0.015)
		status_material.emission_energy_multiplier = 1.4 if operational_active else 0.6

	var kind_str := str(get_meta("kind", ""))
	if operational_active and kind_str in ["medical_bay", "galley_cupola", "eva_airlock"]:
		var lit_windows := crew_occupancy > 0.001
		var base_color := Color(1.0, 0.72, 0.34) if kind_str == "galley_cupola" else Color(0.84, 0.92, 1.0)
		glass.emission = base_color if lit_windows else Color.BLACK
		var max_e := 1.15 if kind_str == "galley_cupola" else 0.85
		glass.emission_energy_multiplier = lerpf(0.22, max_e, crew_occupancy) if lit_windows else 0.0
	else:
		glass.emission = Color(0.8, 0.48, 0.18) if operational_active else Color.BLACK
		glass.emission_energy_multiplier = 0.65 if operational_active else 0.0
	if work_light != null:
		work_light.visible = operational_active

	if reset_lamps:
		for lamp in lamps:
			lamp.material_override = lit if operational_active else unlit
		for i in range(warning_lamps.size()):
			warning_lamps[i].material_override = warn_lit if (damaged and i == 0) else warn_unlit
	_apply_eva_hatch_lamps(operational_active)
	_apply_radiator_pose()
	_apply_storage_visuals()


func _apply_eva_hatch_lamps(operational_active: bool) -> void:
	if eva_hatch_lamps.is_empty():
		return
	if not operational_active or not eva_active:
		for lamp in eva_hatch_lamps:
			lamp.material_override = unlit
		return
	var phase_a := fposmod(eva_cycle_time * 2.5, 2.0) < 1.0
	for i in range(eva_hatch_lamps.size()):
		var on_a := (i % 2 == 0) == phase_a
		eva_hatch_lamps[i].material_override = warn_lit if on_a else repair_lit


func _apply_storage_visuals() -> void:
	var operational_active := active and _is_operational_visual()
	var count := storage_segments.size()
	if count > 0:
		var filled := int(round(clampf(storage_fill, 0.0, 1.0) * float(count)))
		if storage_fill > 0.001 and filled == 0:
			filled = 1
		for i in range(count):
			var on := i < filled
			var seg := storage_segments[i]
			seg.material_override = (lit if operational_active else accent) if on else unlit
			seg.scale = Vector3(1.18, 1.12, 1.45) if on else Vector3(0.84, 0.86, 0.65)
	if storage_gauge_bar != null:
		var clamped := clampf(storage_fill, 0.0, 1.0)
		var bar_h := maxf(0.03, clamped * _gauge_track_height)
		storage_gauge_bar.scale.y = bar_h / _gauge_track_height
		storage_gauge_bar.position.y = _gauge_track_bottom + bar_h * 0.5
		storage_gauge_bar.material_override = (lit if operational_active else accent) if clamped > 0.001 else unlit
	if storage_gauge_pointer != null:
		storage_gauge_pointer.position.y = _gauge_track_bottom + clampf(storage_fill, 0.0, 1.0) * _gauge_track_height
	_update_flow_lamps(operational_active)


func _update_flow_lamps(operational_active: bool) -> void:
	var n := flow_lamps.size()
	if n == 0:
		return
	if not operational_active or storage_flow == 0:
		for lamp in flow_lamps:
			lamp.material_override = unlit
		return
	var head := fposmod(flow_time, float(n))
	var wave_mat: Material = lit if storage_flow > 0 else warn_lit
	for i in range(n):
		var dist := absf(float(i) - head)
		dist = minf(dist, float(n) - dist)
		flow_lamps[i].material_override = wave_mat if dist <= 1.05 else unlit


func _update_surface_wear(wear: float) -> void:
	if _base_colors.is_empty():
		return
	white.albedo_color = (_base_colors["white"] as Color).lerp(DUST_COLOR, wear * 0.62)
	silver.albedo_color = (_base_colors["silver"] as Color).lerp(DUST_COLOR, wear * 0.58)
	accent.albedo_color = (_base_colors["accent"] as Color).lerp(DUST_COLOR, wear * 0.52)
	white.roughness = lerpf(float(_base_roughness["white"]), 0.94, wear)
	silver.roughness = lerpf(float(_base_roughness["silver"]), 0.86, wear)
	accent.roughness = lerpf(float(_base_roughness["accent"]), 0.90, wear)
	gold.set_shader_parameter("base_color", (_base_colors["gold"] as Color).lerp(DUST_COLOR, wear * 0.58))
	blue.set_shader_parameter("base_color", (_base_colors["blue"] as Color).lerp(DUST_COLOR, wear * 0.55))


func _update_segment_strip(segments: Array[MeshInstance3D], progress: float,
		active_mat: Material) -> void:
	var count := segments.size()
	if count == 0:
		return
	var filled := int(round(clampf(progress, 0.0, 1.0) * float(count)))
	for i in range(count):
		var on := i < filled
		segments[i].material_override = active_mat if on else unlit
		segments[i].scale.y = 1.25 if on else 0.72


func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	if build_progress < 1.0:
		state_time += delta
		if construction_arm != null:
			# Crane boom sweeps inward over the structure; stays strictly within cell bounds.
			construction_arm.rotation.y = sin(state_time * 1.15) * 0.42
		return
	if condition == ColonySimulation.CONDITION_DAMAGED:
		state_time += delta
		# Double-pulse warning lamp pattern (distinct from normal chasing telemetry).
		var cycle := fposmod(state_time * 2.4, 2.0)
		var pulse_a := (cycle < 0.28) or (cycle >= 0.48 and cycle < 0.76)
		var pulse_b := (cycle >= 1.0 and cycle < 1.28) or (cycle >= 1.48 and cycle < 1.76)
		for i in range(warning_lamps.size()):
			var on := pulse_a if (i % 2 == 0) else pulse_b
			warning_lamps[i].material_override = warn_lit if on else warn_unlit
		# Deterministic erratic telemetry flicker.
		for i in range(lamps.size()):
			var flicker := sin(state_time * 17.0 + float(i) * 2.7) * cos(state_time * 9.3 - float(i))
			lamps[i].material_override = warn_lit if flicker > 0.58 else unlit
		status_material.emission_energy_multiplier = 2.0 if (pulse_a or pulse_b) else 0.35
		return
	if condition == ColonySimulation.CONDITION_REPAIRING:
		state_time += delta
		if repair_arm != null:
			repair_arm.rotation.y = sin(state_time * 1.4) * 0.36
			repair_arm.rotation.x = sin(state_time * 2.1) * 0.10
		return
	if not active:
		return
	operating_time += delta
	var kind: String = get_meta("kind")
	if mechanism != null:
		match kind:
			"solar":
				# Slow bounded tracking, not a spinning array or a lunar wind effect.
				mechanism.rotation.x = -0.22 + sin(operating_time * 0.12) * 0.12
			"ice":
				mechanism.rotation.y = operating_time * 2.5
			"oxygen":
				mechanism.position.y = 1.06 + sin(operating_time * 3.0) * 0.065
			"habitat", "lab", "support_hub", "medical_bay":
				mechanism.rotation.y = sin(operating_time * 0.35) * 0.65
			"galley_cupola":
				mechanism.rotation.y = sin(operating_time * 0.25) * 0.55
			"eva_airlock":
				if eva_active:
					eva_cycle_time += delta
					mechanism.rotation.y = eva_cycle_time * 2.4
					_apply_eva_hatch_lamps(true)
			"mine":
				mechanism.rotation.x = operating_time * 1.8
			"landing_pad":
				mechanism.rotation.y = sin(operating_time * 0.55) * 0.85
			"radiator":
				var load_rate := lerpf(0.35, 2.2, heat_load)
				radiator_phase += delta * load_rate
				_apply_radiator_pose()
			"battery":
				if storage_flow != 0:
					flow_time += delta * 3.0 * float(storage_flow)
					mechanism.rotation.y = flow_time * 0.9
			"water_tank":
				if storage_flow != 0:
					flow_time += delta * 3.0 * float(storage_flow)
					mechanism.rotation.z = flow_time * 1.4
			"oxygen_tank":
				if storage_flow != 0:
					flow_time += delta * 3.0 * float(storage_flow)
					mechanism.rotation.y = flow_time * 1.2
	var lamp_clock := radiator_phase * 1.4 if kind == "radiator" else operating_time * 2.0
	for i in range(lamps.size()):
		var on := fposmod(lamp_clock - float(i) * 0.35, 2.0) < 1.0
		lamps[i].material_override = lit if on else unlit
	_update_flow_lamps(true)


func _collect_body_parts() -> void:
	_body_parts.clear()
	var nodes: Array[Node3D] = []
	_gather_visual_nodes(body_root, nodes)
	if nodes.is_empty():
		_rig_height = 1.6
		return
	var min_y := 1e6
	var max_y := -1e6
	var centers: Array[float] = []
	for node in nodes:
		var local_pos := _relative_position(node, body_root)
		var top_y := local_pos.y
		var bot_y := local_pos.y
		if node is MeshInstance3D:
			var aabb := (node as MeshInstance3D).get_aabb()
			bot_y = local_pos.y + aabb.position.y
			top_y = local_pos.y + aabb.end.y
		min_y = minf(min_y, bot_y)
		max_y = maxf(max_y, top_y)
		centers.append((bot_y + top_y) * 0.5)
	_rig_height = clampf(max_y + 0.12, 0.72, 2.45)
	var span := maxf(max_y - min_y, 0.25)
	var order: Array[int] = []
	for i in range(nodes.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return centers[a] < centers[b])
	var total := float(maxi(1, order.size()))
	for rank in range(order.size()):
		var idx := order[rank]
		var height_frac := clampf((centers[idx] - min_y) / span, 0.0, 1.0)
		var rank_frac := float(rank) / total
		var threshold := lerpf(0.05, 0.96, height_frac * 0.65 + rank_frac * 0.35)
		_body_parts.append({"node": nodes[idx], "threshold": threshold})


func _gather_visual_nodes(parent: Node3D, out: Array[Node3D]) -> void:
	for child in parent.get_children():
		if child is MeshInstance3D or child is Label3D:
			out.append(child)
		elif child is Node3D:
			_gather_visual_nodes(child, out)


func _relative_position(node: Node3D, ancestor: Node3D) -> Vector3:
	var pos := node.position
	var current := node.get_parent()
	while current != null and current != ancestor and current is Node3D:
		pos = (current as Node3D).transform * pos
		current = current.get_parent()
	return pos


func _build_state_overlays(kind: String) -> void:
	var compact := kind == "tunnel"
	var cage_half := 0.90 if compact else 0.98
	var cage_h := 0.92 if compact else clampf(_rig_height, 1.55, 2.35)

	# 1. Shared construction truss cage + working crane arm + progress strip.
	construction_rig = Node3D.new()
	construction_rig.name = "ConstructionRig"
	add_child(construction_rig)
	for x in [-cage_half, cage_half]:
		for z in [-cage_half, cage_half]:
			_cylinder(construction_rig, 0.032, cage_h, Vector3(x, cage_h * 0.5 + 0.08, z), silver)
	var tier_count := 2 if compact else 3
	for t in range(tier_count):
		var tier := Node3D.new()
		tier.name = "TrussTier%d" % t
		construction_rig.add_child(tier)
		var y := lerpf(0.32, cage_h + 0.04, float(t + 1) / float(tier_count))
		for side in [-cage_half, cage_half]:
			_box(tier, Vector3(cage_half * 2.0, 0.035, 0.035), Vector3(0, y, side), silver)
			_box(tier, Vector3(0.035, 0.035, cage_half * 2.0), Vector3(side, y, 0), silver)
		if t == 0:
			_strut(tier, Vector3(-cage_half, 0.14, -cage_half), Vector3(cage_half, y, -cage_half), 0.018, accent)
			_strut(tier, Vector3(-cage_half, 0.14, cage_half), Vector3(cage_half, y, cage_half), 0.018, accent)
		construction_tiers.append(tier)

	# Crane carriage rides the back-left corner post and sweeps inward toward center.
	construction_carriage = Node3D.new()
	construction_carriage.name = "CraneCarriage"
	construction_carriage.position = Vector3(-cage_half, 0.5, -cage_half)
	construction_rig.add_child(construction_carriage)
	_box(construction_carriage, Vector3(0.14, 0.14, 0.14), Vector3.ZERO, dark)
	construction_arm = Node3D.new()
	construction_arm.name = "ConstructionCraneArm"
	construction_carriage.add_child(construction_arm)
	var boom_end := Vector3(0.62, 0.04, 0.62)
	_strut(construction_arm, Vector3.ZERO, boom_end, 0.028, accent)
	_strut(construction_arm, Vector3(0, 0.12, 0), boom_end * 0.72 + Vector3(0, 0.04, 0), 0.016, silver)
	_box(construction_arm, Vector3(0.12, 0.10, 0.12), boom_end + Vector3(0, -0.08, 0), dark)
	_box(construction_arm, Vector3(0.06, 0.05, 0.06), boom_end + Vector3(0, -0.15, 0), warn_lit)

	var build_bar_y := 0.34 if compact else 0.56
	_box(construction_rig, Vector3(0.74, 0.12, 0.05), Vector3(0, build_bar_y, 1.03), dark)
	for i in range(5):
		var seg := _box(construction_rig, Vector3(0.10, 0.06, 0.04),
			Vector3(-0.26 + float(i) * 0.13, build_bar_y, 1.055), warn_lit)
		construction_segments.append(seg)
	_label_on(construction_rig, "BUILD", Vector3(0, build_bar_y + 0.11, 1.04), 22, Color(0.95, 0.84, 0.42))

	# 2. Shared damage overlay: bent panel, high-contrast non-color hazard placard, twin strobe post.
	damage_rig = Node3D.new()
	damage_rig.name = "DamageRig"
	add_child(damage_rig)

	bent_panel = Node3D.new()
	bent_panel.name = "BentPanel"
	bent_panel.position = Vector3(-0.56, 0.36 if compact else 0.86, 0.84)
	bent_panel.rotation_degrees = Vector3(14.0, -22.0, 28.0)
	damage_rig.add_child(bent_panel)
	_box(bent_panel, Vector3(0.42, 0.28, 0.035), Vector3.ZERO, dark)
	_box(bent_panel, Vector3(0.38, 0.24, 0.04), Vector3(0.01, 0.01, 0.008), silver)
	_strut(bent_panel, Vector3(-0.18, -0.10, -0.02), Vector3(0.18, 0.10, 0.04), 0.014, dark)

	hazard_placard = Node3D.new()
	hazard_placard.name = "HazardPlacard"
	hazard_placard.position = Vector3(0.0, 0.42 if compact else 0.78, 1.03)
	hazard_placard.rotation_degrees.x = -14.0
	damage_rig.add_child(hazard_placard)
	var placard_face := _material(Color(0.95, 0.94, 0.90), 0.0, 0.45)
	placard_face.emission_enabled = true
	placard_face.emission = Color(0.28, 0.26, 0.22)
	placard_face.emission_energy_multiplier = 0.45
	_box(hazard_placard, Vector3(0.66, 0.32, 0.04), Vector3.ZERO, dark)
	_box(hazard_placard, Vector3(0.58, 0.24, 0.045), Vector3(0, 0, 0.006), placard_face)
	for sx in [-0.22, -0.11, 0.0, 0.11, 0.22]:
		var stripe := _box(hazard_placard, Vector3(0.045, 0.09, 0.05), Vector3(sx, -0.085, 0.01), dark)
		stripe.rotation_degrees.z = -28.0
	_label_on(hazard_placard, "! FAULT", Vector3(0, 0.035, 0.035), 24, Color(0.04, 0.04, 0.05))

	var post_h := 0.62 if compact else 1.38
	_cylinder(damage_rig, 0.028, post_h, Vector3(0.86, post_h * 0.5 + 0.08, 0.86), dark)
	_box(damage_rig, Vector3(0.14, 0.16, 0.12), Vector3(0.86, post_h + 0.06, 0.86), dark)
	for offset_y in [-0.04, 0.04]:
		var wlamp := _box(damage_rig, Vector3(0.16, 0.05, 0.14),
			Vector3(0.86, post_h + 0.06 + offset_y, 0.86), warn_lit)
		warning_lamps.append(wlamp)
	var fault_light := OmniLight3D.new()
	fault_light.name = "FaultBeaconLight"
	fault_light.position = Vector3(0.58, post_h + 0.10, 0.96)
	fault_light.light_color = Color(1.0, 0.68, 0.32)
	fault_light.light_energy = 0.35
	fault_light.omni_range = 2.0
	damage_rig.add_child(fault_light)

	# 3. Shared repair overlay: articulated repair arm, EVA tool rack prop, progress segment strip.
	repair_rig = Node3D.new()
	repair_rig.name = "RepairRig"
	add_child(repair_rig)

	var arm_base_y := 0.22 if compact else 0.30
	_cylinder(repair_rig, 0.10, 0.16, Vector3(-0.78, arm_base_y, 0.78), dark)
	repair_arm = Node3D.new()
	repair_arm.name = "RepairArm"
	repair_arm.position = Vector3(-0.78, arm_base_y + 0.08, 0.78)
	repair_rig.add_child(repair_arm)
	var elbow := Vector3(0.20, 0.44 if not compact else 0.24, -0.22)
	var wrist := Vector3(0.46, 0.54 if not compact else 0.28, -0.44)
	_strut(repair_arm, Vector3.ZERO, elbow, 0.028, silver)
	_box(repair_arm, Vector3(0.08, 0.08, 0.08), elbow, accent)
	_strut(repair_arm, elbow, wrist, 0.022, silver)
	_box(repair_arm, Vector3(0.09, 0.07, 0.09), wrist, dark)
	_box(repair_arm, Vector3(0.045, 0.045, 0.045), wrist + Vector3(0.03, 0, -0.03), repair_lit)
	var repair_light := OmniLight3D.new()
	repair_light.name = "RepairWorkLight"
	repair_light.position = wrist + Vector3(0.06, 0.12, 0.18)
	repair_light.light_color = Color(0.76, 0.90, 1.0)
	repair_light.light_energy = 0.40
	repair_light.omni_range = 2.2
	repair_arm.add_child(repair_light)

	var rack := Node3D.new()
	rack.name = "EVAToolRack"
	rack.position = Vector3(0.80, 0.34 if compact else 0.48, 0.78)
	repair_rig.add_child(rack)
	for rx in [-0.14, 0.14]:
		_cylinder(rack, 0.022, 0.48, Vector3(rx, 0, 0), silver)
	_box(rack, Vector3(0.32, 0.04, 0.18), Vector3(0, -0.18, 0), dark)
	_box(rack, Vector3(0.32, 0.035, 0.14), Vector3(0, 0.18, 0), silver)
	for tx in [-0.09, 0.0, 0.09]:
		_cylinder(rack, 0.026, 0.24, Vector3(tx, 0.0, 0.02), white if tx != 0.0 else accent)

	var rep_bar_y := 0.36 if compact else 0.62
	_box(repair_rig, Vector3(0.76, 0.14, 0.055), Vector3(0, rep_bar_y, 1.03), dark)
	for i in range(5):
		var seg := _box(repair_rig, Vector3(0.105, 0.07, 0.045),
			Vector3(-0.26 + float(i) * 0.13, rep_bar_y, 1.058), repair_lit)
		repair_segments.append(seg)
	_label_on(repair_rig, "REPAIR", Vector3(0, rep_bar_y + 0.12, 1.04), 22, Color(0.55, 0.88, 1.0))


func _material(color: Color, metallic: float = 0.0,
		roughness: float = 0.7) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


func _mesh(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.material_override = material
	parent.add_child(instance)
	return instance


func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, mesh, at, material)


func _cylinder(parent: Node3D, radius: float, height: float, at: Vector3,
		material: Material, top_ratio: float = 1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius * top_ratio
	mesh.height = height
	mesh.radial_segments = 32
	return _mesh(parent, mesh, at, material)


func _strut(parent: Node3D, start: Vector3, end: Vector3, radius: float,
		material: Material) -> MeshInstance3D:
	var rod := _cylinder(parent, radius, start.distance_to(end), (start + end) * 0.5, material)
	rod.quaternion = Quaternion(Vector3.UP, (end - start).normalized())
	return rod


func _label(text: String, at: Vector3, size: int = 40) -> void:
	_label_on(body_root, text, at, size, Color(0.12, 0.18, 0.24))


func _label_on(parent: Node3D, text: String, at: Vector3, size: int,
		color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = size
	label.pixel_size = 0.004
	label.position = at
	label.modulate = color
	label.outline_size = 0
	parent.add_child(label)


func _dir_yaw(direction: Vector2i) -> float:
	if direction == BuildingCatalog.DIR_E:
		return PI * 0.5
	if direction == BuildingCatalog.DIR_N:
		return PI
	if direction == BuildingCatalog.DIR_W:
		return -PI * 0.5
	return 0.0


func _foundation(kind: String) -> void:
	if kind == "power_line":
		# Slender twin-foot portal base that straddles a Connection Tunnel cleanly when crossing.
		for x in [-0.78, 0.78]:
			_box(foundation_root, Vector3(0.28, 0.08, 0.44), Vector3(x, 0.04, 0), dark)
			_cylinder(foundation_root, 0.09, 0.06, Vector3(x, 0.09, 0), silver)
		return
	if kind == "tunnel":
		_box(foundation_root, Vector3(1.06, 0.11, 1.06), Vector3(0, 0.08, 0), dark)
		for x in [-0.42, 0.42]:
			for z in [-0.42, 0.42]:
				_cylinder(foundation_root, 0.10, 0.06, Vector3(x, 0.03, z), silver)
		return
	if kind == "landing_pad":
		_box(foundation_root, Vector3(2.18, 0.12, 2.18), Vector3(0, 0.08, 0), dark)
		for x in [-0.90, 0.90]:
			for z in [-0.90, 0.90]:
				_cylinder(foundation_root, 0.16, 0.07, Vector3(x, 0.035, z), silver)
		return
	_box(foundation_root, Vector3(2.18, 0.13, 2.18), Vector3(0, 0.1, 0), dark)
	for x in [-0.88, 0.88]:
		for z in [-0.88, 0.88]:
			_cylinder(foundation_root, 0.18, 0.08, Vector3(x, 0.04, z), silver)
			_cylinder(foundation_root, 0.075, 0.42, Vector3(x, 0.29, z), silver)
			_box(foundation_root, Vector3(0.14, 0.07, 0.14), Vector3(x, 0.48, z), white)
		_box(foundation_root, Vector3(0.1, 0.16, 1.85), Vector3(x, 0.28, 0), silver)
	for z in [-0.88, 0.88]:
		_box(foundation_root, Vector3(1.85, 0.16, 0.1), Vector3(0, 0.28, z), silver)
		_strut(foundation_root, Vector3(-0.85, 0.2, z), Vector3(0.85, 0.46, z), 0.025, silver)


## Standardized Service Connector collars (centerline, ±1.14) and HV Power Connector lugs on standard modules.
func _build_standard_connectors(kind: String) -> void:
	var data := BuildingCatalog.definition(kind)
	var service_ports: Array = data.get("service_ports", [])
	var power_ports: Array = data.get("power_ports", [])
	var low_pad := kind == "landing_pad"
	var s_y := 0.34 if low_pad else SERVICE_PORT_Y
	var s_h := 0.24 if low_pad else 0.54
	var s_w := 0.56 if low_pad else 0.62

	for dir: Vector2i in service_ports:
		var yaw := _dir_yaw(dir)
		# Mated docking sleeve extending flush to cell boundary (±1.145).
		var sleeve := Node3D.new()
		sleeve.name = "ServiceSleeve_%d_%d" % [dir.x, dir.y]
		sleeve.rotation.y = yaw
		body_root.add_child(sleeve)
		_box(sleeve, Vector3(s_w, s_h, 0.22), Vector3(0, s_y, 1.035), white)
		_box(sleeve, Vector3(s_w + 0.06, s_h + 0.05, 0.045), Vector3(0, s_y, 1.12), silver)
		_box(sleeve, Vector3(s_w * 0.72, 0.055, 0.20), Vector3(0, s_y + s_h * 0.5 + 0.02, 1.03), gold)
		_box(sleeve, Vector3(0.16, 0.08, 0.16), Vector3(0.42, POWER_PORT_Y, 1.06), power_amber)
		var led := _box(sleeve, Vector3(0.16, 0.032, 0.03), Vector3(0, s_y + s_h * 0.5 + 0.065, 1.09), service_cyan)
		_service_sleeves[dir] = sleeve
		_port_leds[dir] = led

		# Unmated sealed bulkhead collar sitting cleanly inside the module rim.
		var cap := Node3D.new()
		cap.name = "ServiceCap_%d_%d" % [dir.x, dir.y]
		cap.rotation.y = yaw
		body_root.add_child(cap)
		_box(cap, Vector3(s_w + 0.04, s_h + 0.04, 0.08), Vector3(0, s_y, 1.04), silver)
		_box(cap, Vector3(s_w - 0.08, s_h - 0.08, 0.09), Vector3(0, s_y, 1.055), dark)
		_box(cap, Vector3(0.26, 0.032, 0.03), Vector3(0, s_y + s_h * 0.5 + 0.035, 1.06), service_cyan)
		_service_caps[dir] = cap

	# Standardized HV Power Connector receptacles on every declared power face.
	for dir: Vector2i in power_ports:
		var yaw := _dir_yaw(dir)
		var base_x := 0.44 if (dir in service_ports) else 0.0
		var plug := Node3D.new()
		plug.name = "PowerSocket_%d_%d" % [dir.x, dir.y]
		plug.rotation.y = yaw
		foundation_root.add_child(plug)
		_box(plug, Vector3(0.24, 0.16, 0.12), Vector3(base_x, POWER_PORT_Y, 1.05), dark)
		_box(plug, Vector3(0.18, 0.09, 0.08), Vector3(base_x, POWER_PORT_Y + 0.01, 1.09), power_amber)

		if not (dir in service_ports):
			var arm := Node3D.new()
			arm.name = "PowerTap_%d_%d" % [dir.x, dir.y]
			arm.rotation.y = yaw
			body_root.add_child(arm)
			_box(arm, Vector3(0.14, 0.09, 0.10), Vector3(0, POWER_PORT_Y, 1.095), power_amber)
			_strut(arm, Vector3(0, POWER_PORT_Y + 0.06, 1.06), Vector3(0, 1.12, 1.06), 0.025, silver)
			_box(arm, Vector3(0.20, 0.06, 0.10), Vector3(0, 1.14, 1.08), power_amber)
			_power_arms[dir] = arm


## 4-Way Adapter / Support Hub: octagonal pressurized core with 4 dynamic N/E/S/W docking sleeves.
func _support_hub() -> void:
	_cylinder(body_root, 0.62, 1.18, Vector3(0, 0.96, 0), white)
	for y in [0.46, 0.96, 1.48]:
		_cylinder(body_root, 0.65, 0.06, Vector3(0, y, 0), silver)
	_cylinder(body_root, 0.56, 0.18, Vector3(0, 1.62, 0), gold, 0.86)
	# Overhead observation cupola brings hub height to ~2.05m (>= 1.7m readability rule).
	_cylinder(body_root, 0.34, 0.24, Vector3(0, 1.80, 0), silver)
	var cupola := _cylinder(body_root, 0.28, 0.14, Vector3(0, 1.84, 0), glass)
	windows.append(cupola)
	_cylinder(body_root, 0.24, 0.08, Vector3(0, 1.94, 0), white, 0.7)
	mechanism = Node3D.new()
	mechanism.name = "HubCommsScanner"
	mechanism.position = Vector3(0, 2.02, 0)
	body_root.add_child(mechanism)
	_cylinder(mechanism, 0.04, 0.14, Vector3(0, 0.05, 0), silver)
	_dish(mechanism, 0.20)
	_label("SELENE\nNODE-04", Vector3(0, 1.38, 0.65), 22)
	_lamp_strip(Vector3(-0.18, 1.56, 0.58), 4, Vector3(0.12, 0, 0))

	for dir in BuildingCatalog.ALL_DIRS:
		var yaw := _dir_yaw(dir)
		# Extended pressurized docking sleeve + lower utility/power umbilicals.
		var sleeve := Node3D.new()
		sleeve.name = "HubSleeve_%d_%d" % [dir.x, dir.y]
		sleeve.rotation.y = yaw
		body_root.add_child(sleeve)
		_box(sleeve, Vector3(0.62, 0.54, 0.56), Vector3(0, SERVICE_PORT_Y, 0.86), white)
		_box(sleeve, Vector3(0.66, 0.58, 0.06), Vector3(0, SERVICE_PORT_Y, 1.115), silver)
		_box(sleeve, Vector3(0.56, 0.08, 0.48), Vector3(0, SERVICE_PORT_Y + 0.30, 0.84), gold)
		for ox in [-0.22, 0.22]:
			_strut(sleeve, Vector3(ox, 0.34, 0.55), Vector3(ox, 0.34, 1.13), 0.032, silver if ox < 0 else power_amber)
		var led := _box(sleeve, Vector3(0.20, 0.036, 0.04), Vector3(0, SERVICE_PORT_Y + 0.36, 1.07), service_cyan)
		_service_sleeves[dir] = sleeve
		_port_leds[dir] = led

		# Sealed bulkhead hatch when port is unconnected.
		var cap := Node3D.new()
		cap.name = "HubCap_%d_%d" % [dir.x, dir.y]
		cap.rotation.y = yaw
		body_root.add_child(cap)
		var ring := _cylinder(cap, 0.32, 0.12, Vector3(0, SERVICE_PORT_Y, 0.62), silver)
		ring.rotation_degrees.x = 90
		var door := _cylinder(cap, 0.26, 0.14, Vector3(0, SERVICE_PORT_Y, 0.64), dark)
		door.rotation_degrees.x = 90
		_box(cap, Vector3(0.18, 0.05, 0.04), Vector3(0, SERVICE_PORT_Y, 0.72), service_cyan)
		_service_caps[dir] = cap

		# HV power tap shown if a Power Line plugs into an otherwise-unmated face.
		var p_arm := Node3D.new()
		p_arm.name = "HubPowerTap_%d_%d" % [dir.x, dir.y]
		p_arm.rotation.y = yaw
		body_root.add_child(p_arm)
		_box(p_arm, Vector3(0.22, 0.16, 0.48), Vector3(0, POWER_PORT_Y, 0.88), dark)
		_box(p_arm, Vector3(0.16, 0.09, 0.52), Vector3(0, POWER_PORT_Y + 0.02, 0.88), power_amber)
		_power_arms[dir] = p_arm


## 16-state auto-meshing pressurized Connection Tunnel (humans, water, O2, heat + power bus).
func _connection_tunnel() -> void:
	# Central octagonal corridor junction (height ~1.16m, clears overhead power_line crossings).
	_box(body_root, Vector3(0.76, 0.62, 0.76), Vector3(0, SERVICE_PORT_Y, 0), white)
	_box(body_root, Vector3(0.80, 0.08, 0.80), Vector3(0, SERVICE_PORT_Y + 0.33, 0), gold)
	_box(body_root, Vector3(0.82, 0.12, 0.82), Vector3(0, 0.40, 0), silver)
	_lamp_strip(Vector3(-0.12, SERVICE_PORT_Y + 0.39, 0.18), 3, Vector3(0.12, 0, 0))

	for dir in BuildingCatalog.ALL_DIRS:
		var yaw := _dir_yaw(dir)
		var arm := Node3D.new()
		arm.name = "TunnelArm_%d_%d" % [dir.x, dir.y]
		arm.rotation.y = yaw
		body_root.add_child(arm)
		_box(arm, Vector3(0.64, 0.54, 0.78), Vector3(0, SERVICE_PORT_Y, 0.755), white)
		_box(arm, Vector3(0.68, 0.58, 0.055), Vector3(0, SERVICE_PORT_Y, 1.118), silver)
		_box(arm, Vector3(0.56, 0.07, 0.74), Vector3(0, SERVICE_PORT_Y + 0.30, 0.75), gold)
		_box(arm, Vector3(0.76, 0.10, 0.78), Vector3(0, 0.36, 0.755), dark)
		# Lower integrated HV bus & coolant conduit along corridor underside.
		_strut(arm, Vector3(-0.26, 0.28, 0.36), Vector3(-0.26, 0.28, 1.135), 0.032, silver)
		_strut(arm, Vector3(0.26, 0.28, 0.36), Vector3(0.26, 0.28, 1.135), 0.032, power_amber)
		var led := _box(arm, Vector3(0.16, 0.03, 0.035), Vector3(0, SERVICE_PORT_Y + 0.35, 1.07), service_cyan)
		_service_sleeves[dir] = arm
		_port_leds[dir] = led

		var cap := Node3D.new()
		cap.name = "TunnelCap_%d_%d" % [dir.x, dir.y]
		cap.rotation.y = yaw
		body_root.add_child(cap)
		_box(cap, Vector3(0.52, 0.44, 0.06), Vector3(0, SERVICE_PORT_Y, 0.40), silver)
		_box(cap, Vector3(0.38, 0.32, 0.07), Vector3(0, SERVICE_PORT_Y, 0.415), dark)
		_service_caps[dir] = cap


## 16-state auto-meshing elevated HV Power Line gantry pylon (crosses cleanly over tunnels).
func _power_line() -> void:
	# Twin outer truss legs at x = ±0.78 clear a 0.76m-wide tunnel passing underneath!
	for x in [-0.78, 0.78]:
		_cylinder(body_root, 0.042, 1.54, Vector3(x, 0.85, 0), silver)
		_strut(body_root, Vector3(x, 0.18, -0.18), Vector3(x * 0.82, 1.56, 0), 0.022, silver)
		_strut(body_root, Vector3(x, 0.18, 0.18), Vector3(x * 0.82, 1.56, 0), 0.022, silver)
	# Overhead HV cross-arm at y = 1.60m with ceramic amber insulators.
	_box(body_root, Vector3(1.66, 0.08, 0.14), Vector3(0, 1.60, 0), dark)
	_box(body_root, Vector3(1.56, 0.05, 0.08), Vector3(0, 1.65, 0), silver)
	for ox in [-0.46, 0.0, 0.46]:
		_cylinder(body_root, 0.065, 0.14, Vector3(ox, 1.69, 0), power_amber)
	_lamp_strip(Vector3(-0.12, 1.60, 0.09), 3, Vector3(0.12, 0, 0))

	for dir in BuildingCatalog.ALL_DIRS:
		var yaw := _dir_yaw(dir)
		var span := Node3D.new()
		span.name = "PowerSpan_%d_%d" % [dir.x, dir.y]
		span.rotation.y = yaw
		body_root.add_child(span)
		# Twin taut insulated HV conductors running from overhead insulators to cell boundary (±1.145).
		for ox in [-0.28, 0.28]:
			_strut(span, Vector3(ox, 1.68, 0.0), Vector3(ox, 1.68, 1.14), 0.024, power_amber)
			_strut(span, Vector3(ox, 1.63, 0.0), Vector3(ox, 1.63, 1.14), 0.018, dark)
		_box(span, Vector3(0.62, 0.04, 0.05), Vector3(0, 1.66, 1.11), silver)
		_power_arms[dir] = span


func _pressure_module(kind: String) -> void:
	var hull := _cylinder(body_root, 0.77, 1.6, Vector3(0, 1.2, -0.08), white)
	hull.rotation_degrees.x = 90
	for z in [-0.72, -0.36, 0.0, 0.36, 0.72]:
		var band := _cylinder(body_root, 0.785, 0.055, Vector3(0, 1.2, z - 0.08), silver)
		band.rotation_degrees.x = 90
	for z in [-0.9, 0.75]:
		var cap := _cylinder(body_root, 0.77, 0.16, Vector3(0, 1.2, z), white, 0.82)
		cap.rotation_degrees.x = 90 if z > 0 else -90
	_box(body_root, Vector3(1.05, 0.18, 1.45), Vector3(0, 1.95, -0.08), gold)
	for x in [-0.8, 0.8]:
		_box(body_root, Vector3(0.17, 0.72, 1.15), Vector3(x, 0.9, -0.1), gold)
		for z in [-0.45, 0.35]:
			_strut(body_root, Vector3(x, 0.4, z), Vector3(x * 0.65, 0.8, z), 0.045, silver)
		for z in [-0.5, -0.2, 0.1, 0.4]:
			var frame := _cylinder(body_root, 0.14, 0.05, Vector3(x * 0.94, 1.43, z), silver)
			frame.rotation_degrees.z = 90
			var window := _cylinder(body_root, 0.105, 0.058, frame.position, glass)
			window.rotation_degrees.z = 90
			windows.append(window)
	var hatch := _cylinder(body_root, 0.43, 0.12, Vector3(0, 1.16, 0.91), silver)
	hatch.rotation_degrees.x = 90
	var door := _cylinder(body_root, 0.35, 0.13, Vector3(0, 1.16, 0.94), white)
	door.rotation_degrees.x = 90
	_box(body_root, Vector3(0.11, 0.28, 0.035), Vector3(0.2, 1.16, 1.02), dark)
	for i in range(12):
		var angle := TAU * float(i) / 12.0
		var bolt := _cylinder(body_root, 0.025, 0.025,
			Vector3(cos(angle) * 0.39, 1.16 + sin(angle) * 0.39, 0.98), dark)
		bolt.rotation_degrees.x = 90
	for y in [0.36, 0.51, 0.66]:
		_box(body_root, Vector3(0.65, 0.045, 0.14), Vector3(0, y, 1.0), silver)
	_label("SELENE\nHAB-01" if kind == "habitat" else "SELENE\nSCIENCE", Vector3(0, 1.66, 0.91), 28)
	_cylinder(body_root, 0.065, 0.55, Vector3(0.48, 2.18, -0.38), silver)
	mechanism = Node3D.new()
	mechanism.name = "TrackingAntenna"
	mechanism.position = Vector3(0.48, 2.43, -0.38)
	body_root.add_child(mechanism)
	_dish(mechanism, 0.28 if kind == "habitat" else 0.4)
	_equipment_box(Vector3(-0.52, 1.96, -0.4), Vector3(0.35, 0.3, 0.55))
	_lamp_strip(Vector3(0.55, 1.68, 0.86), 3, Vector3(0, -0.09, 0))


func _medical_bay() -> void:
	# Pressure hull with docking-style front hatch, dorsal external medical equipment rack,
	# and fictional SELENE crimson medical cross emblem (distinct from generic habitat).
	var hull := _cylinder(body_root, 0.72, 1.50, Vector3(0, 1.15, -0.06), white)
	hull.rotation_degrees.x = 90
	for z in [-0.66, -0.22, 0.22, 0.66]:
		var band := _cylinder(body_root, 0.74, 0.055, Vector3(0, 1.15, z - 0.06), silver)
		band.rotation_degrees.x = 90
	for z in [-0.82, 0.70]:
		var cap := _cylinder(body_root, 0.72, 0.14, Vector3(0, 1.15, z), white, 0.84)
		cap.rotation_degrees.x = 90 if z > 0 else -90
	# Raised dorsal medical equipment rack & cryo-supply canisters.
	_box(body_root, Vector3(0.86, 0.08, 1.24), Vector3(0, 1.90, -0.08), silver)
	for x in [-0.34, 0.34]:
		for z in [-0.52, 0.36]:
			_strut(body_root, Vector3(x, 1.72, z), Vector3(x, 1.92, z), 0.032, silver)
	for z in [-0.42, -0.08, 0.26]:
		var tank := _cylinder(body_root, 0.13, 0.26, Vector3(-0.20, 2.08, z), white)
		tank.rotation_degrees.z = 90
		_cylinder(body_root, 0.138, 0.04, Vector3(-0.20, 2.08, z), accent).rotation_degrees.z = 90
	_box(body_root, Vector3(0.28, 0.28, 0.92), Vector3(0.24, 2.08, -0.08), gold)
	# Side portholes & fictional SELENE medical cross markings on flanks + front.
	for x in [-0.74, 0.74]:
		for z in [-0.36, 0.26]:
			var frame := _cylinder(body_root, 0.13, 0.05, Vector3(x, 1.38, z), silver)
			frame.rotation_degrees.z = 90
			var window := _cylinder(body_root, 0.095, 0.058, frame.position, glass)
			window.rotation_degrees.z = 90
			windows.append(window)
		# Side medical placard with crimson cross emblem.
		var sx: float = float(x) * 1.03
		_box(body_root, Vector3(0.03, 0.34, 0.34), Vector3(sx, 0.98, -0.06), white)
		_box(body_root, Vector3(0.04, 0.22, 0.075), Vector3(sx, 0.98, -0.06), accent)
		_box(body_root, Vector3(0.04, 0.075, 0.22), Vector3(sx, 0.98, -0.06), accent)
	# Docking-style circular front hatch on +Z + front medical emblem.
	var collar := _cylinder(body_root, 0.45, 0.14, Vector3(0, 1.12, 0.86), silver)
	collar.rotation_degrees.x = 90
	var door := _cylinder(body_root, 0.36, 0.15, Vector3(0, 1.12, 0.89), white)
	door.rotation_degrees.x = 90
	_box(body_root, Vector3(0.24, 0.075, 0.04), Vector3(0, 1.12, 0.97), accent)
	_box(body_root, Vector3(0.075, 0.24, 0.04), Vector3(0, 1.12, 0.97), accent)
	_label("SELENE\nMED-BAY", Vector3(0, 1.68, 0.84), 26)
	_cylinder(body_root, 0.055, 0.36, Vector3(0.42, 2.26, -0.44), silver)
	mechanism = Node3D.new()
	mechanism.name = "MedTelemetryScanner"
	mechanism.position = Vector3(0.42, 2.44, -0.44)
	body_root.add_child(mechanism)
	_dish(mechanism, 0.22)
	_lamp_strip(Vector3(0.56, 1.62, 0.82), 3, Vector3(0, -0.09, 0))


func _galley_cupola() -> void:
	# Pressure hull crowned by a prominent elevated octagonal cupola viewport
	# with warm interior lighting driven by crew occupancy.
	var hull := _cylinder(body_root, 0.74, 1.48, Vector3(0, 1.10, -0.04), white)
	hull.rotation_degrees.x = 90
	for z in [-0.62, 0.0, 0.62]:
		var band := _cylinder(body_root, 0.755, 0.05, Vector3(0, 1.10, z - 0.04), silver)
		band.rotation_degrees.x = 90
	for z in [-0.80, 0.72]:
		var cap := _cylinder(body_root, 0.74, 0.14, Vector3(0, 1.10, z), white, 0.84)
		cap.rotation_degrees.x = 90 if z > 0 else -90
	# Elevated Cupola observation dome (distinct tall silhouette >= 2.55).
	_cylinder(body_root, 0.60, 0.22, Vector3(0, 1.88, -0.04), silver)
	_cylinder(body_root, 0.56, 0.42, Vector3(0, 2.18, -0.04), white, 0.78)
	_cylinder(body_root, 0.44, 0.12, Vector3(0, 2.44, -0.04), gold, 0.70)
	_cylinder(body_root, 0.46, 0.05, Vector3(0, 2.38, -0.04), accent)
	# 6 panoramic cupola viewport windows ringed around the dome.
	for i in range(6):
		var angle := TAU * float(i) / 6.0
		var wx := cos(angle) * 0.49
		var wz := -0.04 + sin(angle) * 0.49
		var win_frame := _box(body_root, Vector3(0.24, 0.26, 0.06), Vector3(wx, 2.18, wz), dark)
		win_frame.rotation.y = -angle + PI * 0.5
		var pane := _box(body_root, Vector3(0.19, 0.20, 0.075), Vector3(wx, 2.18, wz), glass)
		pane.rotation.y = -angle + PI * 0.5
		windows.append(pane)
	# Lower side galley portholes.
	for x in [-0.76, 0.76]:
		for z in [-0.28, 0.24]:
			var pf := _cylinder(body_root, 0.13, 0.05, Vector3(x, 1.24, z), silver)
			pf.rotation_degrees.z = 90
			var pw := _cylinder(body_root, 0.095, 0.058, pf.position, glass)
			pw.rotation_degrees.z = 90
			windows.append(pw)
	_label("SELENE\nGALLEY", Vector3(0, 1.62, 0.84), 26)
	# Top cupola glare-shutter baffle ring (slowly rotates when active).
	mechanism = Node3D.new()
	mechanism.name = "CupolaSunBaffle"
	mechanism.position = Vector3(0, 2.52, -0.04)
	body_root.add_child(mechanism)
	_box(mechanism, Vector3(0.56, 0.06, 0.16), Vector3(0, 0.04, 0.14), silver)
	_box(mechanism, Vector3(0.46, 0.04, 0.12), Vector3(0, 0.08, 0.14), gold)
	_lamp_strip(Vector3(0.56, 1.56, 0.82), 3, Vector3(0, -0.09, 0))


func _eva_airlock() -> void:
	# Compact/short stepped pressure hull with front suitport EVA hatch,
	# left external EVA tool rack, right dust-mitigation brush station, and cycling hatch lamps.
	var hull := _cylinder(body_root, 0.66, 1.04, Vector3(0, 1.12, -0.10), white)
	hull.rotation_degrees.x = 90
	for z in [-0.46, 0.0, 0.36]:
		var band := _cylinder(body_root, 0.68, 0.055, Vector3(0, 1.12, z - 0.10), silver)
		band.rotation_degrees.x = 90
	# Short rear pressure bulkhead and front EVA vestibule box.
	var rear_cap := _cylinder(body_root, 0.66, 0.14, Vector3(0, 1.12, -0.66), white, 0.82)
	rear_cap.rotation_degrees.x = -90
	_box(body_root, Vector3(0.96, 1.24, 0.44), Vector3(0, 1.04, 0.56), white)
	_box(body_root, Vector3(0.98, 0.08, 0.46), Vector3(0, 1.68, 0.56), accent)
	# Twin vertical suitport / EVA hatch bay on +Z.
	_box(body_root, Vector3(0.66, 0.92, 0.08), Vector3(0, 1.02, 0.80), dark)
	for ox in [-0.16, 0.16]:
		_box(body_root, Vector3(0.24, 0.72, 0.10), Vector3(ox, 1.02, 0.83), silver)
		var visor := _box(body_root, Vector3(0.14, 0.14, 0.12), Vector3(ox, 1.22, 0.84), glass)
		windows.append(visor)
	# Dedicated EVA hatch cycling lamps flanking the suitport (driven by eva_active).
	for ox in [-0.42, 0.42]:
		for oy in [1.34, 0.76]:
			var hlamp := _box(body_root, Vector3(0.075, 0.075, 0.075), Vector3(ox, oy, 0.83), unlit)
			eva_hatch_lamps.append(hlamp)
	# Left-side external EVA tool rack.
	_box(body_root, Vector3(0.24, 0.92, 0.78), Vector3(-0.84, 0.92, -0.02), silver)
	for tz in [-0.24, 0.0, 0.24]:
		_cylinder(body_root, 0.032, 0.68, Vector3(-0.92, 0.96, tz), dark)
		_box(body_root, Vector3(0.08, 0.14, 0.08), Vector3(-0.92, 1.24, tz), accent)
	# Right-side electrostatic dust-mitigation brush station (rotates ONLY while eva_active).
	_box(body_root, Vector3(0.26, 0.12, 0.58), Vector3(0.84, 0.44, 0.10), silver)
	_box(body_root, Vector3(0.26, 0.12, 0.58), Vector3(0.84, 1.48, 0.10), silver)
	mechanism = Node3D.new()
	mechanism.name = "DustMitigationBrush"
	mechanism.position = Vector3(0.84, 0.96, 0.10)
	body_root.add_child(mechanism)
	_cylinder(mechanism, 0.12, 0.92, Vector3.ZERO, dark)
	for i in range(4):
		var ang := TAU * float(i) / 4.0
		var bristle := _box(mechanism, Vector3(0.04, 0.84, 0.18), Vector3(cos(ang) * 0.12, 0.0, sin(ang) * 0.12), accent)
		bristle.rotation.y = -ang
	# Dorsal pressurization tanks & SELENE AIRLOCK label.
	for ox in [-0.22, 0.22]:
		var o2 := _cylinder(body_root, 0.14, 0.68, Vector3(ox, 1.88, -0.10), gold)
		o2.rotation_degrees.x = 90
	_label("SELENE\nAIRLOCK", Vector3(0, 1.92, 0.58), 26)
	_lamp_strip(Vector3(0.56, 1.56, 0.78), 3, Vector3(0, -0.09, 0))


func _dish(parent: Node3D, radius: float) -> void:
	var dish := _cylinder(parent, radius, 0.14, Vector3.ZERO, white, 0.35)
	dish.rotation_degrees.x = 65
	_strut(parent, Vector3(-radius * 0.7, 0, 0), Vector3(0, 0.12, 0.3), 0.015, silver)
	_strut(parent, Vector3(radius * 0.7, 0, 0), Vector3(0, 0.12, 0.3), 0.015, silver)
	_box(parent, Vector3(0.07, 0.08, 0.1), Vector3(0, 0.12, 0.3), dark)


func _solar_array() -> void:
	for x in [-0.72, 0.72]:
		_cylinder(body_root, 0.07, 1.35, Vector3(x, 0.98, 0), silver)
		for z in [-0.7, 0.7]:
			_strut(body_root, Vector3(x, 0.45, z), Vector3(x, 1.48, 0), 0.035, silver)
	mechanism = Node3D.new()
	mechanism.name = "SolarTracker"
	mechanism.position = Vector3(0, 1.68, 0)
	mechanism.rotation.x = -0.22
	body_root.add_child(mechanism)
	_strut(mechanism, Vector3(-1.0, -0.06, 0), Vector3(1.0, -0.06, 0), 0.055, silver)
	for x in [-0.55, 0.55]:
		_box(mechanism, Vector3(1.03, 0.065, 2.04), Vector3(x, 0, 0), silver)
		_box(mechanism, Vector3(0.96, 0.016, 1.96), Vector3(x, 0.04, 0), blue)
		for z in [-0.65, 0.0, 0.65]:
			_box(mechanism, Vector3(1.02, 0.018, 0.025), Vector3(x, 0.052, z), silver)
		_box(mechanism, Vector3(0.22, 0.12, 0.3), Vector3(x, -0.11, 0.6), dark)
	_equipment_box(Vector3(0, 0.57, 0.65), Vector3(0.72, 0.4, 0.48))
	_label("POWER / PV-01", Vector3(0, 0.61, 0.9), 24)
	_lamp_strip(Vector3(-0.2, 0.42, 0.91), 4, Vector3(0.13, 0, 0))


func _equipment_box(at: Vector3, size: Vector3) -> void:
	_box(body_root, size, at, white)
	_box(body_root, Vector3(size.x * 0.82, size.y * 0.7, 0.018),
		at + Vector3(0, 0, size.z * 0.5 + 0.01), dark)
	for i in range(5):
		_box(body_root, Vector3(size.x * 0.65, 0.018, 0.02),
			at + Vector3(0, (float(i) - 2.0) * size.y * 0.1, size.z * 0.5 + 0.025), silver)
	for x in [-0.43, 0.43]:
		for y in [-0.4, 0.4]:
			var bolt := _cylinder(body_root, 0.018, 0.02,
				at + Vector3(size.x * x, size.y * y, size.z * 0.5 + 0.015), silver)
			bolt.rotation_degrees.x = 90


func _service_panel(at: Vector3, size: Vector2) -> void:
	_box(body_root, Vector3(size.x, size.y, 0.035), at, silver)
	_box(body_root, Vector3(size.x - 0.06, size.y - 0.06, 0.04), at + Vector3(0, 0, 0.01), white)
	for y in [-size.y * 0.32, size.y * 0.32]:
		_box(body_root, Vector3(0.065, 0.1, 0.045), at + Vector3(-size.x * 0.42, y, 0.035), silver)
	_box(body_root, Vector3(0.035, size.y * 0.25, 0.05), at + Vector3(size.x * 0.32, 0, 0.04), dark)


func _valve(at: Vector3) -> void:
	var wheel := TorusMesh.new()
	wheel.inner_radius = 0.065
	wheel.outer_radius = 0.095
	wheel.rings = 16
	wheel.ring_segments = 8
	var instance := _mesh(body_root, wheel, at, accent)
	instance.rotation_degrees.x = 90
	_strut(body_root, at + Vector3(-0.075, 0, 0), at + Vector3(0.075, 0, 0), 0.014, silver)
	_strut(body_root, at + Vector3(0, -0.075, 0), at + Vector3(0, 0.075, 0), 0.014, silver)


func _tank(at: Vector3, radius: float, height: float) -> void:
	_cylinder(body_root, radius, height, at, white)
	for y in [-height * 0.38, height * 0.38]:
		_cylinder(body_root, radius * 1.025, 0.055, at + Vector3(0, y, 0), silver)
	var cap := SphereMesh.new()
	cap.radius = radius
	cap.height = radius * 2.0
	var top := _mesh(body_root, cap, at + Vector3(0, height * 0.5, 0), white)
	top.scale.y = 0.45
	_cylinder(body_root, 0.06, 0.14, at + Vector3(0, height * 0.5 + radius * 0.45, 0), silver)
	_box(body_root, Vector3(radius * 1.2, 0.1, 0.018), at + Vector3(0, 0.15, radius), accent)


func _processing_module(kind: String) -> void:
	_box(body_root, Vector3(0.93, 1.22, 1.38), Vector3(0.43, 1.08, -0.15), gold)
	_box(body_root, Vector3(1.02, 0.1, 1.48), Vector3(0.43, 1.75, -0.15), white)
	_equipment_box(Vector3(0.43, 1.08, 0.62), Vector3(0.82, 0.65, 0.12))
	for z in [-0.52, 0.32]:
		_tank(Vector3(-0.62, 1.08, z), 0.29, 1.12)
		_strut(body_root, Vector3(-0.62, 1.8, z), Vector3(0.32, 1.8, z), 0.035, silver)
		_strut(body_root, Vector3(-0.62, 0.52, z), Vector3(0.3, 0.52, z), 0.035, accent)
		for x in [-0.92, -0.32]:
			_strut(body_root, Vector3(x, 0.4, z), Vector3(x, 1.45, z), 0.026, silver)
		_valve(Vector3(-0.62, 0.59, z + 0.31))
	for x in [0.15, 0.71]:
		_service_panel(Vector3(x, 1.38, 0.57), Vector2(0.44, 0.32))
	_strut(body_root, Vector3(-0.32, 0.55, 0.72), Vector3(0.84, 0.55, 0.72), 0.028, silver)
	_strut(body_root, Vector3(0.84, 0.55, 0.72), Vector3(0.84, 1.56, 0.72), 0.028, silver)
	_label("H2O / ISRU" if kind == "ice" else "O2 / ECLSS", Vector3(0.43, 1.6, 0.59), 23)
	_lamp_strip(Vector3(0.17, 0.66, 0.71), 5, Vector3(0.12, 0, 0))
	if kind == "ice":
		for x in [0.12, 0.75]:
			_strut(body_root, Vector3(x, 0.4, 0.88), Vector3(0.43, 2.55, 0.88), 0.05, silver)
		for y in [1.3, 1.85, 2.4]:
			_box(body_root, Vector3(0.65, 0.07, 0.22), Vector3(0.43, y, 0.88), accent)
		mechanism = Node3D.new()
		mechanism.name = "ExtractionDrill"
		mechanism.position = Vector3(0.43, 1.18, 0.88)
		body_root.add_child(mechanism)
		_cylinder(mechanism, 0.09, 1.8, Vector3.ZERO, dark)
		for i in range(14):
			var tooth := _box(mechanism, Vector3(0.28, 0.04, 0.12),
				Vector3(0, -0.8 + float(i) * 0.12, 0), silver)
			tooth.rotation.y = float(i) * 0.7
		_equipment_box(Vector3(0.43, 2.52, 0.88), Vector3(0.42, 0.27, 0.4))
	else:
		_box(body_root, Vector3(0.75, 0.09, 0.65), Vector3(0.43, 1.89, -0.1), dark)
		for x in [0.14, 0.29, 0.44, 0.59, 0.74]:
			_box(body_root, Vector3(0.045, 0.34, 0.62), Vector3(x, 2.08, -0.1), silver)
		mechanism = Node3D.new()
		mechanism.name = "RecirculationPump"
		mechanism.position = Vector3(0.43, 1.06, 0.77)
		body_root.add_child(mechanism)
		for x in [-0.24, 0.24]:
			_cylinder(mechanism, 0.055, 0.28, Vector3(x, 0, 0), silver)
		_box(mechanism, Vector3(0.58, 0.08, 0.12), Vector3(0, 0.16, 0), accent)


## Shared double-sided spacecraft radiator panel with perimeter frame, heat-pipe ribs,
## and root coolant header manifold. Built in the local X-Y plane (thin along Z).
func _radiator_panel(parent: Node3D, at: Vector3, span: float, height: float,
		thickness: float, tube_count: int, panel_material: Material) -> Node3D:
	var panel := Node3D.new()
	panel.name = "RadiatorPanel"
	panel.position = at
	parent.add_child(panel)
	# Double-sided thin radiator surface.
	_box(panel, Vector3(span, height, thickness), Vector3.ZERO, panel_material)
	# Perimeter structural frame rails.
	var frame_t := thickness + 0.018
	var rail_w := 0.035
	_box(panel, Vector3(span + 0.02, rail_w, frame_t), Vector3(0, height * 0.5, 0), silver)
	_box(panel, Vector3(span + 0.02, rail_w, frame_t), Vector3(0, -height * 0.5, 0), silver)
	for sx in [-span * 0.5, span * 0.5]:
		_box(panel, Vector3(rail_w, height + rail_w, frame_t), Vector3(sx, 0, 0), silver)
	# Parallel vertical heat-pipe ribs visible on both faces.
	var rib_t := thickness + 0.024
	var rib_count := maxi(2, tube_count)
	for i in range(rib_count):
		var frac := float(i) / float(rib_count - 1)
		var rx := lerpf(-span * 0.44, span * 0.44, frac)
		_box(panel, Vector3(0.028, height - 0.06, rib_t), Vector3(rx, 0, 0), silver)
	# Root coolant header manifold bar along the lower edge.
	var header := _cylinder(panel, 0.036, span, Vector3(0, -height * 0.5 + 0.03, 0), silver)
	header.rotation_degrees.z = 90
	for mx in [-span * 0.28, span * 0.28]:
		var collar := _cylinder(panel, 0.044, 0.05, Vector3(mx, -height * 0.5 + 0.03, 0), accent)
		collar.rotation_degrees.z = 90
	return panel


func _reactor() -> void:
	_cylinder(body_root, 0.53, 1.45, Vector3(0, 1.17, -0.12), gold)
	for y in [0.55, 1.18, 1.86]:
		_cylinder(body_root, 0.57, 0.09, Vector3(0, y, -0.12), silver)
	_cylinder(body_root, 0.53, 0.25, Vector3(0, 2.01, -0.12), white, 0.6)
	for x in [-0.86, 0.86]:
		var fin := _radiator_panel(body_root, Vector3(x, 1.24, -0.03), 1.62, 1.56, 0.055, 8, dark)
		fin.rotation_degrees.y = 90.0
		for y in [0.57, 1.96]:
			_strut(body_root, Vector3(0, y, -0.12), Vector3(x, y, -0.12), 0.035, silver)
	_equipment_box(Vector3(0, 0.64, 0.77), Vector3(0.95, 0.4, 0.3))
	_label("FISSION / KEEP CLEAR", Vector3(0, 0.7, 0.94), 19)
	_lamp_strip(Vector3(-0.3, 0.5, 0.94), 6, Vector3(0.12, 0, 0))


func _radiator_array() -> void:
	# Central coolant manifold pedestal and rotary mast base.
	_cylinder(body_root, 0.34, 0.60, Vector3(0, 0.68, 0), gold)
	for y in [0.42, 0.70, 0.96]:
		_cylinder(body_root, 0.37, 0.06, Vector3(0, y, 0), silver)
	_cylinder(body_root, 0.22, 0.22, Vector3(0, 1.07, 0), silver, 0.84)
	# Twin lateral coolant accumulator tanks with isolation valves.
	for x in [-0.56, 0.56]:
		_cylinder(body_root, 0.14, 0.52, Vector3(x, 0.66, -0.18), white)
		for y in [0.48, 0.84]:
			_cylinder(body_root, 0.15, 0.035, Vector3(x, y, -0.18), silver)
		_strut(body_root, Vector3(x, 0.84, -0.18), Vector3(x * 0.45, 0.84, 0.0), 0.028, silver)
		_strut(body_root, Vector3(x, 0.50, -0.18), Vector3(x * 0.45, 0.50, 0.0), 0.028, accent)
		_valve(Vector3(x, 0.66, -0.02))
	# Flex coolant hoses routing from the central manifold to all four cardinal socket sides.
	for z_sign in [-1.0, 1.0]:
		for ox in [-0.16, 0.16]:
			_strut(body_root, Vector3(ox, 0.56, z_sign * 0.28), Vector3(ox * 1.15, 0.62, z_sign * 0.88), 0.026, dark)
			_box(body_root, Vector3(0.065, 0.065, 0.06), Vector3(ox * 1.15, 0.62, z_sign * 0.86), accent)
	for x_sign in [-1.0, 1.0]:
		for oz in [-0.12, 0.12]:
			_strut(body_root, Vector3(x_sign * 0.30, 0.54, oz), Vector3(x_sign * 0.90, 0.34, oz), 0.026, dark)
			_box(body_root, Vector3(0.06, 0.065, 0.065), Vector3(x_sign * 0.88, 0.34, oz), accent)
	# Front-left equipment box, front-right SELENE RAD-01 telemetry shroud, and coolant-loop lamps.
	_equipment_box(Vector3(-0.62, 0.66, 0.66), Vector3(0.42, 0.34, 0.24))
	_box(body_root, Vector3(0.46, 0.34, 0.22), Vector3(0.62, 0.66, 0.66), white)
	_box(body_root, Vector3(0.40, 0.28, 0.02), Vector3(0.62, 0.66, 0.775), silver)
	_label("SELENE\nRAD-01", Vector3(0.62, 0.70, 0.795), 18)
	_lamp_strip(Vector3(0.47, 0.53, 0.795), 4, Vector3(0.10, 0, 0))
	_lamp_strip(Vector3(-0.72, 0.53, 0.795), 2, Vector3(0.18, 0, 0))

	# Rotary sun-feathering mast and double-sided white vertical radiator wings (clears y <= 1.05 sleeves).
	mechanism = Node3D.new()
	mechanism.name = "RadiatorWingAssembly"
	mechanism.position = Vector3(0, 1.72, 0)
	body_root.add_child(mechanism)
	_cylinder(mechanism, 0.08, 1.24, Vector3.ZERO, silver)
	_cylinder(mechanism, 0.11, 0.08, Vector3(0, 0.64, 0), white, 0.7)
	_cylinder(mechanism, 0.028, 0.10, Vector3(0, 0.70, 0), dark)
	# Root coolant manifold cross-pipe and rotary flex bypass hoses.
	var root_manifold := _cylinder(mechanism, 0.052, 0.34, Vector3(0, -0.56, 0), silver)
	root_manifold.rotation_degrees.z = 90
	for sx in [-0.14, 0.14]:
		_strut(mechanism, Vector3(sx, -0.56, 0), Vector3(sx * 0.55, -0.64, 0), 0.026, dark)
	_radiator_wings.clear()
	for side in [-1.0, 1.0]:
		var wing_pivot := Node3D.new()
		wing_pivot.name = "RadiatorWing_%s" % ("L" if side < 0.0 else "R")
		wing_pivot.position = Vector3(side * 0.11, 0.0, 0.0)
		mechanism.add_child(wing_pivot)
		_radiator_panel(wing_pivot, Vector3(side * 0.43, 0.0, 0.0), 0.82, 1.16, 0.032, 6, white)
		_radiator_wings.append(wing_pivot)


func _refinery() -> void:
	_box(body_root, Vector3(1.2, 0.95, 1.25), Vector3(-0.24, 0.98, -0.12), gold)
	_equipment_box(Vector3(-0.24, 0.95, 0.55), Vector3(1.1, 0.65, 0.12))
	_cylinder(body_root, 0.43, 0.5, Vector3(-0.24, 1.72, -0.12), silver, 1.3)
	_cylinder(body_root, 0.39, 0.04, Vector3(-0.24, 1.98, -0.12), dark)
	for z in [-0.85, 0.85]:
		_strut(body_root, Vector3(0.72, 0.4, z), Vector3(0.72, 0.83, z), 0.045, silver)
	_box(body_root, Vector3(0.48, 0.08, 1.9), Vector3(0.72, 0.7, 0), dark)
	for x in [0.46, 0.98]:
		_box(body_root, Vector3(0.04, 0.16, 1.95), Vector3(x, 0.77, 0), silver)
	for z in [-0.8, -0.4, 0, 0.4, 0.8]:
		var roller := _cylinder(body_root, 0.055, 0.46, Vector3(0.72, 0.76, z), silver)
		roller.rotation_degrees.z = 90
	mechanism = Node3D.new()
	mechanism.name = "ConveyorDrive"
	mechanism.position = Vector3(0.72, 0.76, 0.9)
	body_root.add_child(mechanism)
	var drum := _cylinder(mechanism, 0.12, 0.48, Vector3.ZERO, accent)
	drum.rotation_degrees.z = 90
	_box(mechanism, Vector3(0.49, 0.04, 0.22), Vector3.ZERO, silver)
	_label("REGOLITH / ISRU", Vector3(-0.24, 1.32, 0.53), 24)
	_lamp_strip(Vector3(-0.54, 0.64, 0.64), 5, Vector3(0.14, 0, 0))


func _landing_pad() -> void:
	# Sintered regolith touchdown deck (top surface sits at y = 0.22).
	_box(body_root, Vector3(1.94, 0.08, 1.94), Vector3(0, 0.18, 0), dark)
	# Perimeter blast deflector berms stay strictly inside ±1.12.
	for z in [-0.98, 0.98]:
		var berm := _box(body_root, Vector3(1.86, 0.13, 0.14), Vector3(0, 0.21, z), silver)
		berm.rotation_degrees.x = 18.0 if z < 0.0 else -18.0
	for x in [-0.98, 0.98]:
		var berm := _box(body_root, Vector3(0.14, 0.13, 1.86), Vector3(x, 0.21, 0), silver)
		berm.rotation_degrees.z = -18.0 if x < 0.0 else 18.0
	# High-contrast landing target ring, corner brackets and central H marking.
	for x in [-0.30, 0.30]:
		_box(body_root, Vector3(0.08, 0.012, 0.68), Vector3(x, 0.226, 0), white)
	_box(body_root, Vector3(0.62, 0.012, 0.09), Vector3(0, 0.226, 0), accent)
	for cx in [-0.66, 0.66]:
		for cz in [-0.66, 0.66]:
			_box(body_root, Vector3(0.24, 0.012, 0.06), Vector3(cx, 0.226, cz), accent)
			_box(body_root, Vector3(0.06, 0.012, 0.24), Vector3(cx, 0.226, cz), accent)
	# Perimeter approach edge lights integrated with telemetry lamps.
	for lx in [-0.92, 0.92]:
		for lz in [-0.92, 0.92]:
			_cylinder(body_root, 0.055, 0.08, Vector3(lx, 0.27, lz), dark)
			lamps.append(_box(body_root, Vector3(0.065, 0.045, 0.065),
				Vector3(lx, 0.33, lz), lit))
	# Back-left approach beacon mast (stays clear of central touchdown zone, gives >=1.7 silhouette).
	var mast_at := Vector3(-0.82, 0.0, -0.82)
	_box(body_root, Vector3(0.32, 0.28, 0.30), mast_at + Vector3(0, 0.34, 0), gold)
	_cylinder(body_root, 0.05, 1.50, mast_at + Vector3(0, 1.08, 0), silver)
	_strut(body_root, mast_at + Vector3(0.14, 0.30, 0.14), mast_at + Vector3(0, 1.35, 0), 0.022, silver)
	_strut(body_root, mast_at + Vector3(-0.14, 0.30, 0.14), mast_at + Vector3(0, 1.15, 0), 0.022, silver)
	_box(body_root, Vector3(0.18, 0.12, 0.16), mast_at + Vector3(0, 1.62, 0), white)
	mechanism = Node3D.new()
	mechanism.name = "ApproachBeacon"
	mechanism.position = mast_at + Vector3(0, 1.84, 0)
	body_root.add_child(mechanism)
	_dish(mechanism, 0.22)
	lamps.append(_box(mechanism, Vector3(0.07, 0.07, 0.07), Vector3(0, 0.16, 0), lit))
	# Front-right cargo transfer cradle and pad telemetry signage on +Z.
	_box(body_root, Vector3(0.34, 0.05, 0.30), Vector3(0.60, 0.24, 0.46), silver)
	_box(body_root, Vector3(0.58, 0.14, 0.05), Vector3(0.0, 0.33, 0.96), white)
	_label("SELENE / PAD-01", Vector3(0.0, 0.34, 1.00), 19)


func _lamp_strip(at: Vector3, count: int, step: Vector3) -> void:
	for i in range(count):
		lamps.append(_box(body_root, Vector3(0.045, 0.035, 0.025), at + step * float(i), lit))


## Shared vertical fill-level gauge with physical sliding bar + pointer (non-color) and lit segment column.
func _storage_level_gauge(at: Vector3, track_height: float = 0.62, segment_count: int = 6) -> void:
	_gauge_track_height = track_height
	_gauge_track_bottom = at.y - track_height * 0.5
	# Outer dark housing and silver frame rails.
	_box(body_root, Vector3(0.28, track_height + 0.14, 0.055), at, dark)
	for rx in [-0.14, 0.14]:
		_box(body_root, Vector3(0.024, track_height + 0.16, 0.068), at + Vector3(rx, 0, 0.004), silver)
	for ry in [-track_height * 0.5 - 0.06, track_height * 0.5 + 0.06]:
		_box(body_root, Vector3(0.30, 0.032, 0.072), at + Vector3(0, ry, 0.006), silver)
	# Physical tick marks at Empty (0%), Half (50%), Full (100%) on the left rail.
	for frac: float in [0.0, 0.5, 1.0]:
		var ty := _gauge_track_bottom + frac * track_height
		_box(body_root, Vector3(0.045, 0.016, 0.03), Vector3(at.x - 0.125, ty, at.z + 0.032), white)
	# Left track: physical continuous fill bar + sliding white pointer collar.
	storage_gauge_bar = _box(body_root, Vector3(0.065, track_height, 0.028),
		Vector3(at.x - 0.055, at.y, at.z + 0.026), lit)
	storage_gauge_bar.name = "StorageGaugeBar"
	storage_gauge_pointer = Node3D.new()
	storage_gauge_pointer.name = "StorageGaugePointer"
	storage_gauge_pointer.position = Vector3(at.x - 0.055, _gauge_track_bottom, at.z + 0.042)
	body_root.add_child(storage_gauge_pointer)
	_box(storage_gauge_pointer, Vector3(0.115, 0.028, 0.026), Vector3.ZERO, white)
	_box(storage_gauge_pointer, Vector3(0.036, 0.044, 0.032), Vector3(-0.052, 0, 0.006), silver)
	# Right track: segmented level column (lit + protruding when filled).
	var step := track_height / float(maxi(1, segment_count))
	for i in range(segment_count):
		var sy := _gauge_track_bottom + (float(i) + 0.5) * step
		var seg := _box(body_root, Vector3(0.085, step * 0.64, 0.028),
			Vector3(at.x + 0.055, sy, at.z + 0.028), unlit)
		storage_segments.append(seg)


## Places directional charge/discharge flow lamps from socket end (start) toward storage vessels (end).
func _flow_lamp_run(start: Vector3, end: Vector3, count: int = 5) -> void:
	for i in range(count):
		var t := float(i) / float(maxi(1, count - 1))
		var pos := start.lerp(end, t)
		_box(body_root, Vector3(0.075, 0.045, 0.095), pos + Vector3(0, -0.01, 0), dark)
		var lamp := _box(body_root, Vector3(0.052, 0.036, 0.068), pos + Vector3(0, 0.018, 0), unlit)
		flow_lamps.append(lamp)


## Utility storage: Battery bank (racked MLI enclosures, outer radiator fins, central HV bus with flow lamps).
func _battery_bank() -> void:
	# Left & right racked, thermally blanketed battery enclosure cabinets.
	for sx: float in [-0.50, 0.50]:
		_box(body_root, Vector3(0.58, 1.18, 1.46), Vector3(sx, 1.06, -0.08), gold)
		_box(body_root, Vector3(0.62, 0.09, 1.52), Vector3(sx, 1.69, -0.08), white)
		_box(body_root, Vector3(0.62, 0.08, 1.52), Vector3(sx, 0.48, -0.08), silver)
		# Rack retention bands and corner posts.
		for y in [0.78, 1.12, 1.44]:
			_box(body_root, Vector3(0.62, 0.04, 1.50), Vector3(sx, y, -0.08), silver)
		for sz in [-0.80, 0.64]:
			for ox in [-0.28, 0.28]:
				_cylinder(body_root, 0.026, 1.24, Vector3(sx + ox, 1.08, sz), silver)
		# Outer thermal radiator fin bank along ±X flanks.
		var fin_x := sx + (0.35 if sx > 0.0 else -0.35)
		_box(body_root, Vector3(0.06, 1.02, 1.26), Vector3(fin_x, 1.08, -0.08), dark)
		for fz in [-0.54, -0.36, -0.18, 0.0, 0.18, 0.36, 0.54]:
			_box(body_root, Vector3(0.11, 0.96, 0.024), Vector3(fin_x, 1.08, fz - 0.08), silver)
		# Accent bus headers on top of each rack.
		_box(body_root, Vector3(0.18, 0.08, 1.18), Vector3(sx, 1.77, -0.08), accent)

	# Rear switchgear bridge connecting both racks.
	_box(body_root, Vector3(1.52, 0.36, 0.34), Vector3(0, 1.66, -0.68), white)
	_equipment_box(Vector3(0, 1.12, -0.66), Vector3(0.46, 0.72, 0.30))
	for ox in [-0.36, 0.0, 0.36]:
		_cylinder(body_root, 0.055, 0.18, Vector3(ox, 1.91, -0.68), power_amber)

	# Central HV bus bar running from front +Z socket to rear switchgear with flow lamps.
	_box(body_root, Vector3(0.24, 0.09, 1.62), Vector3(0, 0.54, 0.10), dark)
	for bx in [-0.07, 0.07]:
		_strut(body_root, Vector3(bx, 0.60, 0.94), Vector3(bx, 0.60, -0.56), 0.028, power_amber)
	for bz in [-0.36, 0.14, 0.64]:
		_strut(body_root, Vector3(-0.34, 0.62, bz), Vector3(0.34, 0.62, bz), 0.022, silver)
	_flow_lamp_run(Vector3(0, 0.61, 0.84), Vector3(0, 0.61, -0.36), 5)

	# Bus transfer cooling rotor / relay indicator (reverses with charge/discharge, stops when idle).
	mechanism = Node3D.new()
	mechanism.name = "BusTransferIndicator"
	mechanism.position = Vector3(0, 1.88, -0.10)
	body_root.add_child(mechanism)
	_cylinder(mechanism, 0.06, 0.14, Vector3.ZERO, silver)
	_box(mechanism, Vector3(0.36, 0.045, 0.08), Vector3(0, 0.06, 0), accent)
	_box(mechanism, Vector3(0.08, 0.045, 0.36), Vector3(0, 0.06, 0), white)
	_strut(body_root, Vector3(-0.50, 1.76, -0.10), Vector3(0.50, 1.76, -0.10), 0.032, silver)

	# Front-left physical fill-level gauge, front-right service panel & SELENE label.
	_storage_level_gauge(Vector3(-0.50, 1.14, 0.72), 0.66, 6)
	_service_panel(Vector3(0.50, 0.96, 0.70), Vector2(0.42, 0.34))
	_label("SELENE\nBATT-01", Vector3(0.50, 1.44, 0.71), 22)
	_lamp_strip(Vector3(0.34, 1.60, 0.70), 4, Vector3(0.11, 0, 0))


## Utility storage: Water tank farm (2x2 insulated vertical tanks with banding, overhead manifold, valves & flow lamps).
func _water_tank_farm() -> void:
	# 2x2 cluster of insulated vertical water tanks with banding rings and MLI top collars.
	for tx: float in [-0.46, 0.46]:
		for tz: float in [-0.40, 0.34]:
			_tank(Vector3(tx, 1.04, tz), 0.30, 1.14)
			_cylinder(body_root, 0.31, 0.14, Vector3(tx, 1.50, tz), gold)
			# Vertical tie-down frame posts on outer tank corners.
			var ox := tx + (0.31 if tx > 0.0 else -0.31)
			_strut(body_root, Vector3(ox, 0.40, tz), Vector3(ox, 1.66, tz), 0.024, silver)

	# Overhead transfer manifold bridging all four tank domes (height ~1.96m).
	for tx in [-0.46, 0.46]:
		_strut(body_root, Vector3(tx, 1.88, -0.40), Vector3(tx, 1.88, 0.34), 0.036, silver)
	for tz in [-0.40, 0.34]:
		_strut(body_root, Vector3(-0.46, 1.88, tz), Vector3(0.46, 1.88, tz), 0.036, silver)
	_box(body_root, Vector3(0.34, 0.14, 0.34), Vector3(0, 1.90, -0.03), white)
	_box(body_root, Vector3(0.24, 0.06, 0.24), Vector3(0, 1.98, -0.03), accent)

	# Front lower distribution manifold with valves and central feed line.
	_strut(body_root, Vector3(-0.52, 0.62, 0.74), Vector3(0.52, 0.62, 0.74), 0.036, silver)
	_strut(body_root, Vector3(-0.46, 0.62, 0.34), Vector3(-0.46, 0.62, 0.74), 0.032, accent)
	_strut(body_root, Vector3(0.46, 0.62, 0.34), Vector3(0.46, 0.62, 0.74), 0.032, accent)
	for vx in [-0.46, 0.46]:
		_valve(Vector3(vx, 0.62, 0.80))

	# Central intake/outlet conduit with animated directional flow lamps.
	_strut(body_root, Vector3(0, 0.90, 0.94), Vector3(0, 0.90, -0.42), 0.042, silver)
	_flow_lamp_run(Vector3(0, 0.93, 0.84), Vector3(0, 0.93, -0.34), 5)

	# Front manifold flow-meter impeller (reverses between fill and draw, stops when idle).
	mechanism = Node3D.new()
	mechanism.name = "ManifoldFlowMeter"
	mechanism.position = Vector3(0, 0.62, 0.84)
	body_root.add_child(mechanism)
	var hub := _cylinder(mechanism, 0.055, 0.06, Vector3.ZERO, dark)
	hub.rotation_degrees.x = 90
	_box(mechanism, Vector3(0.20, 0.032, 0.04), Vector3.ZERO, accent)
	_box(mechanism, Vector3(0.032, 0.20, 0.04), Vector3.ZERO, white)

	# Center front vertical level gauge, signage plate & telemetry lamps.
	_storage_level_gauge(Vector3(0, 1.44, 0.72), 0.60, 6)
	_box(body_root, Vector3(0.72, 0.22, 0.04), Vector3(0, 1.88, 0.44), white)
	_label("SELENE\nH2O-RES", Vector3(0, 1.88, 0.47), 20)
	_lamp_strip(Vector3(-0.18, 1.06, 0.74), 4, Vector3(0.12, 0, 0))


## Utility storage: Oxygen reserve (spherical COPV pressure vessels in protective spaceframe with flow lamps).
func _oxygen_reserve() -> void:
	# Protective outer silver spaceframe truss cage around the pressure vessels.
	var fx := 0.78
	var fz := 0.66
	for x in [-fx, fx]:
		for z in [-fz, fz]:
			_cylinder(body_root, 0.034, 1.34, Vector3(x, 1.06, z), silver)
		_strut(body_root, Vector3(x, 0.44, -fz), Vector3(x, 1.70, fz), 0.022, silver)
		_box(body_root, Vector3(0.05, 0.05, fz * 2.0), Vector3(x, 1.70, 0), silver)
	for z in [-fz, fz]:
		_box(body_root, Vector3(fx * 2.0, 0.05, 0.05), Vector3(0, 1.70, z), silver)
		_box(body_root, Vector3(fx * 2.0, 0.05, 0.05), Vector3(0, 0.48, z), silver)

	# Twin primary spherical COPV pressure vessels with equatorial girth rings and MLI caps.
	for sx in [-0.39, 0.39]:
		var sphere := SphereMesh.new()
		sphere.radius = 0.41
		sphere.height = 0.82
		sphere.radial_segments = 32
		sphere.rings = 16
		_mesh(body_root, sphere, Vector3(sx, 1.04, -0.06), white)
		_cylinder(body_root, 0.425, 0.06, Vector3(sx, 1.04, -0.06), silver)
		_cylinder(body_root, 0.42, 0.045, Vector3(sx, 1.18, -0.06), accent)
		_cylinder(body_root, 0.22, 0.18, Vector3(sx, 0.56, -0.06), dark)
		_cylinder(body_root, 0.14, 0.14, Vector3(sx, 1.48, -0.06), gold)
		_strut(body_root, Vector3(sx, 1.54, -0.06), Vector3(0, 1.54, -0.06), 0.032, silver)

	# Upper central COPV buffer sphere (lifts silhouette to ~1.98m).
	var top_sphere := SphereMesh.new()
	top_sphere.radius = 0.23
	top_sphere.height = 0.46
	top_sphere.radial_segments = 32
	top_sphere.rings = 14
	_mesh(body_root, top_sphere, Vector3(0, 1.76, -0.06), white)
	_cylinder(body_root, 0.24, 0.045, Vector3(0, 1.76, -0.06), accent)

	# Central high-pressure header with directional flow lamps along z.
	_strut(body_root, Vector3(0, 1.42, 0.88), Vector3(0, 1.42, -0.44), 0.038, silver)
	_flow_lamp_run(Vector3(0, 1.46, 0.78), Vector3(0, 1.46, -0.34), 5)

	# Front pressure-regulator manifold, valve and rotary pressure indicator.
	_equipment_box(Vector3(-0.36, 0.76, 0.66), Vector3(0.46, 0.34, 0.20))
	_valve(Vector3(-0.36, 1.04, 0.76))
	mechanism = Node3D.new()
	mechanism.name = "PressureRegulatorDrive"
	mechanism.position = Vector3(0, 1.76, 0.36)
	body_root.add_child(mechanism)
	_cylinder(mechanism, 0.055, 0.10, Vector3.ZERO, silver)
	_box(mechanism, Vector3(0.24, 0.04, 0.06), Vector3(0, 0.05, 0), accent)
	_box(mechanism, Vector3(0.06, 0.04, 0.24), Vector3(0, 0.05, 0), white)

	# Front-right vertical fill-level gauge, label & telemetry strip.
	_storage_level_gauge(Vector3(0.56, 1.12, 0.74), 0.64, 6)
	_box(body_root, Vector3(0.62, 0.22, 0.04), Vector3(-0.22, 1.56, 0.68), white)
	_label("SELENE\nO2-RES", Vector3(-0.22, 1.56, 0.71), 20)
	_lamp_strip(Vector3(-0.54, 0.56, 0.78), 4, Vector3(0.11, 0, 0))
