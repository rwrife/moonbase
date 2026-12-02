class_name ColonySimulation
extends RefCounted

signal changed
signal notification(message: String)

const MAP_RADIUS := 10
const NEIGHBORS: Array[Vector2i] = [
	Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN
]
const STARTING_CREDITS := 1800.0
const BULLDOZE_COST := 15.0
const CYCLE_DAYS := 30
const DAYLIGHT_DAYS := 24
const TWILIGHT_DAYS := 1.5

const CONDITION_OPERATIONAL := "operational"
const CONDITION_DAMAGED := "damaged"
const CONDITION_REPAIRING := "repairing"
const VALID_CONDITIONS: Array[String] = [
	CONDITION_OPERATIONAL, CONDITION_DAMAGED, CONDITION_REPAIRING
]

const STARTER_LANDING_PAD_CELL := Vector2i(0, -2)
const SUPPLY_DELIVERY_AMOUNT := 4.0
const SUPPLY_DELIVERY_UNIT := "t"
const SUPPLY_DELIVERY_INTERVAL := 20.0
const SUPPLY_DELIVERY_INTERVAL_MIN := 14.0
const SUPPLY_DELIVERY_INTERVAL_MAX := 26.0
const DELIVERY_APPROACH_DURATION := 1.2
const DELIVERY_DESCEND_DURATION := 0.8
const DELIVERY_OFFLOAD_DURATION := 0.4
const DELIVERY_DEPART_DURATION := 0.6
const DELIVERY_VISIT_DURATION := (
	DELIVERY_APPROACH_DURATION + DELIVERY_DESCEND_DURATION
	+ DELIVERY_OFFLOAD_DURATION + DELIVERY_DEPART_DURATION
)
const STARTER_INITIAL_APPROACH_OFFSET := 0.2

var buildings: Dictionary = {}
## Dedicated HV power lines keyed by cell (can occupy open tiles or cross over tunnels).
var power_lines: Dictionary = {}
## Cells flattened into construction pads (insertion order is grading order).
var graded: Dictionary = {}
## Cells covered by immovable landmark craters or boulders -> "crater" / "boulder".
var blocked: Dictionary = SiteSurvey.blocked_cells(MAP_RADIUS)
## Authoritative electrical networks (traversing Power Connectors and Power Lines).
var power_networks: Array[Dictionary] = []
## Authoritative service corridor networks (humans, water, oxygen, heat, resources).
var service_networks: Array[Dictionary] = []
## Convenience alias matching service_networks for HUD/test compatibility.
var networks: Array[Dictionary] = []
var last_network_evaluation: Dictionary = {}
var reserve_policy: String = UtilityNetwork.RESERVE_POLICY_PROTECT_ESSENTIAL
var reserve_floor := 0.25
## Seeded forecastable hazard, thermal-runaway and mitigation controller.
var hazards := HazardSystem.new()
## Independent delivery schedules keyed by landing pad building id.
var deliveries: Dictionary = {}
var credits := STARTING_CREDITS
var supplies := 0.0
var deliveries_completed := 0
var day := 1
var day_accumulator := 0.0
var morale := 85.0
var science := 0.0
var exports := 0.0
var crew := 0
var safe_crew := 0
var charter_complete := false
var last_report := ""
var next_id := 1


func _init() -> void:
	reset()


func reset() -> void:
	buildings.clear()
	power_lines.clear()
	graded.clear()
	deliveries.clear()
	credits = STARTING_CREDITS
	supplies = 0.0
	deliveries_completed = 0
	day = 1
	day_accumulator = 0.0
	morale = 85.0
	science = 0.0
	exports = 0.0
	next_id = 1
	charter_complete = false
	reserve_policy = UtilityNetwork.RESERVE_POLICY_PROTECT_ESSENTIAL
	reserve_floor = 0.25
	hazards.reset()
	# Starter outpost demonstrates 2-port linear chaining + a 4-way adapter branching to solar.
	_add(Vector2i(-3, 0), "ice", 1, true)
	_add(Vector2i(-2, 0), "oxygen", 1, true)
	_add(Vector2i(-1, 0), "habitat", 1, true)
	_add(Vector2i(0, 0), "support_hub", 0, true)
	_add(Vector2i(0, 1), "solar", 2, true)
	var pad_id := _add(STARTER_LANDING_PAD_CELL, "landing_pad", 0, true)
	if deliveries.has(pad_id):
		var entry: Dictionary = deliveries[pad_id]
		var approach_t := _delivery_approach_time(float(entry["interval"]))
		entry["cycle_time"] = approach_t + STARTER_INITIAL_APPROACH_OFFSET
		_refresh_delivery_phase(entry)
	last_report = "Founding grant received. Supply lander approaching; build reliable power before night."
	recalculate()
	changed.emit()


func _add(cell: Vector2i, kind: String, facing: int = 0, auto_orient: bool = true) -> int:
	var canonical := BuildingCatalog.canonical_kind(kind)
	var id := next_id
	buildings[cell] = {
		"id": id,
		"kind": canonical,
		"facing": BuildingCatalog.normalize_facing(facing),
		"auto_orient": auto_orient,
		"service_mask": 0,
		"power_mask": 0,
		"active": false,
		"powered": false,
		"network": -1,
		"service_network": -1,
		"power_network": -1,
		"build_progress": 1.0,
		"condition": CONDITION_OPERATIONAL,
		"repair_progress": 1.0,
		"repair_days_total": 2,
		"repair_active": false,
		"isolated": false,
		"status_reason": "Operational",
		"stored": {},
	}
	graded[cell] = true
	next_id += 1
	if canonical == "landing_pad":
		var entry := {
			"building_id": id,
			"cell": cell,
			"cycle_time": 0.0,
			"interval": _roll_delivery_interval(id, 1, cell),
			"phase": "waiting",
			"phase_progress": 0.0,
			"visit_id": 1,
			"cargo_credited": false,
		}
		_refresh_delivery_phase(entry)
		deliveries[id] = entry
	return id


static func _roll_delivery_interval(building_id: int, visit_id: int, cell: Vector2i) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([building_id, visit_id, cell.x, cell.y])
	rng.randf()
	var span := SUPPLY_DELIVERY_INTERVAL_MAX - SUPPLY_DELIVERY_INTERVAL_MIN
	return snappedf(SUPPLY_DELIVERY_INTERVAL_MIN + rng.randf() * span, 0.1)


static func _delivery_approach_time(interval: float) -> float:
	return maxf(0.0, interval - DELIVERY_VISIT_DURATION)


static func _delivery_credit_time(interval: float) -> float:
	return maxf(0.0, interval - DELIVERY_DEPART_DURATION)


func _add_power_line(cell: Vector2i) -> int:
	var id := next_id
	power_lines[cell] = {
		"id": id,
		"power_mask": 0,
		"power_network": -1,
		"active": false,
	}
	next_id += 1
	return id


func is_building_operational(building: Dictionary) -> bool:
	return (
		float(building.get("build_progress", 1.0)) >= 1.0
		and str(building.get("condition", CONDITION_OPERATIONAL)) == CONDITION_OPERATIONAL
	)


func set_building_build_progress(cell: Vector2i, progress: float) -> bool:
	if not buildings.has(cell):
		return false
	buildings[cell]["build_progress"] = clampf(progress, 0.0, 1.0)
	_sync_delivery_for_pad_state(cell)
	recalculate()
	changed.emit()
	return true


func set_building_condition(cell: Vector2i, condition: String,
		repair_progress: float = -1.0) -> bool:
	if not buildings.has(cell) or not (condition in VALID_CONDITIONS):
		return false
	var building: Dictionary = buildings[cell]
	building["condition"] = condition
	building["repair_active"] = false
	if condition == CONDITION_OPERATIONAL:
		building["repair_progress"] = 1.0
	elif condition == CONDITION_DAMAGED:
		building["repair_progress"] = 0.0
	elif repair_progress >= 0.0:
		building["repair_progress"] = clampf(repair_progress, 0.0, 1.0)
	else:
		building["repair_progress"] = clampf(float(building.get("repair_progress", 0.0)), 0.0, 1.0)
	_sync_delivery_for_pad_state(cell)
	recalculate()
	changed.emit()
	return true


func set_building_isolated(cell: Vector2i, isolated: bool) -> bool:
	if not buildings.has(cell):
		return false
	buildings[cell]["isolated"] = isolated
	_sync_delivery_for_pad_state(cell)
	recalculate()
	changed.emit()
	return true


func set_reserve_policy(policy: String, floor_ratio: float = -1.0) -> bool:
	if not (policy in UtilityNetwork.VALID_RESERVE_POLICIES):
		return false
	reserve_policy = policy
	if floor_ratio >= 0.0:
		reserve_floor = clampf(floor_ratio, 0.0, 1.0)
	recalculate()
	changed.emit()
	return true


func set_hazard_severity(new_severity: String) -> bool:
	if not hazards.set_severity(new_severity):
		return false
	changed.emit()
	return true


func set_destructive_hazards_enabled(enabled: bool) -> void:
	hazards.set_destructive_enabled(enabled)
	changed.emit()


func set_hazard_seed(new_seed: int) -> void:
	hazards.reset(new_seed, hazards.severity, hazards.destructive_enabled)
	changed.emit()


func set_solar_shelter(active: bool) -> void:
	hazards.set_solar_shelter(active)
	report("Solar shelter posture %s." % ("engaged" if active else "stood down"))
	changed.emit()


func repair_cost(cell: Vector2i) -> Dictionary:
	if not buildings.has(cell):
		return {"credits": 0.0, "days": 0}
	return HazardSystem.repair_estimate(str(buildings[cell]["kind"]), BuildingCatalog.DATA)


func repair_error(cell: Vector2i) -> String:
	if not buildings.has(cell):
		return "Select a damaged module to repair."
	var building: Dictionary = buildings[cell]
	var cond := str(building.get("condition", CONDITION_OPERATIONAL))
	if cond == CONDITION_REPAIRING:
		return "Repairs are already underway on this module."
	if cond != CONDITION_DAMAGED:
		return "Module does not require repair."
	var estimate := repair_cost(cell)
	var cost := float(estimate["credits"])
	if credits < cost:
		return "Need %.0f credits to start repairs." % cost
	return ""


func start_repair(cell: Vector2i) -> bool:
	var err := repair_error(cell)
	if not err.is_empty():
		report(err)
		return false
	var estimate := repair_cost(cell)
	var cost := float(estimate["credits"])
	var days := maxi(1, int(estimate["days"]))
	credits -= cost
	var building: Dictionary = buildings[cell]
	building["condition"] = CONDITION_REPAIRING
	building["repair_progress"] = 0.0
	building["repair_days_total"] = days
	building["repair_active"] = true
	_sync_delivery_for_pad_state(cell)
	recalculate()
	report("Repairs started (%d days, %.0f cr)." % [days, cost])
	changed.emit()
	return true


func service_error(cell: Vector2i) -> String:
	if not buildings.has(cell):
		return "Select a module for preventive maintenance."
	var building: Dictionary = buildings[cell]
	if not is_building_operational(building):
		return "Only operational modules can be serviced."
	if credits < HazardSystem.SERVICE_COST:
		return "Need %.0f credits for preventive maintenance." % HazardSystem.SERVICE_COST
	return ""


func service_building(cell: Vector2i) -> bool:
	var err := service_error(cell)
	if not err.is_empty():
		report(err)
		return false
	credits -= HazardSystem.SERVICE_COST
	var outcome := hazards.service_cell(cell)
	var averted: Array = outcome.get("averted_hazard_ids", [])
	if not averted.is_empty():
		report("Preventive maintenance averted an imminent equipment failure.")
	else:
		report("Preventive maintenance completed (%.0f cr)." % HazardSystem.SERVICE_COST)
	changed.emit()
	return true


func reinforce_error(cell: Vector2i) -> String:
	if not buildings.has(cell):
		return "Select a module to reinforce."
	var building: Dictionary = buildings[cell]
	if not is_building_operational(building):
		return "Only operational modules can be reinforced."
	if credits < HazardSystem.REINFORCE_COST:
		return "Need %.0f credits to reinforce module." % HazardSystem.REINFORCE_COST
	return ""


func reinforce_building(cell: Vector2i, duration_days: int = 4) -> bool:
	var err := reinforce_error(cell)
	if not err.is_empty():
		report(err)
		return false
	credits -= HazardSystem.REINFORCE_COST
	hazards.reinforce_cell(cell, duration_days)
	report("Reinforced plating installed at (%d, %d) for %d days." % [cell.x, cell.y, duration_days])
	changed.emit()
	return true


func scram_reactor(cell: Vector2i) -> bool:
	if not buildings.has(cell) or str(buildings[cell]["kind"]) != "reactor":
		report("Select a fission reactor to SCRAM.")
		return false
	buildings[cell]["isolated"] = true
	hazards.scram_reactor(cell)
	recalculate()
	report("Emergency SCRAM executed on reactor at (%d, %d); core cooling." % [cell.x, cell.y])
	changed.emit()
	return true


func _sync_delivery_for_pad_state(cell: Vector2i) -> void:
	if not buildings.has(cell):
		return
	var building: Dictionary = buildings[cell]
	if building["kind"] != "landing_pad":
		return
	var id: int = building["id"]
	if not deliveries.has(id):
		return
	if not is_building_operational(building):
		var entry: Dictionary = deliveries[id]
		var approach_t := _delivery_approach_time(float(entry.get("interval", SUPPLY_DELIVERY_INTERVAL)))
		if not entry["cargo_credited"] and float(entry["cycle_time"]) >= approach_t:
			entry["cycle_time"] = 0.0
			_refresh_delivery_phase(entry)


func is_night() -> bool:
	return (day - 1) % CYCLE_DAYS >= DAYLIGHT_DAYS


func cycle_day() -> float:
	return float((day - 1) % CYCLE_DAYS) + clampf(day_accumulator, 0.0, 1.0)


## Returns a smooth illumination factor in [0.0, 1.0] (1.0 = full sunlight,
## 0.0 = full lunar night) with smoothstep dusk/dawn transitions.
func daylight_factor() -> float:
	var pos := cycle_day()
	var dusk_start := float(DAYLIGHT_DAYS) - TWILIGHT_DAYS
	var dawn_start := float(CYCLE_DAYS) - TWILIGHT_DAYS
	if pos < dusk_start:
		return 1.0
	if pos < float(DAYLIGHT_DAYS):
		return 1.0 - smoothstep(dusk_start, float(DAYLIGHT_DAYS), pos)
	if pos < dawn_start:
		return 0.0
	return smoothstep(dawn_start, float(CYCLE_DAYS), pos)


func is_inside(cell: Vector2i) -> bool:
	return absi(cell.x) <= MAP_RADIUS and absi(cell.y) <= MAP_RADIUS


func has_ice(cell: Vector2i) -> bool:
	return cell.x <= -3 and cell.y >= -4 and cell.y <= 4 and is_inside(cell)


func has_service_port_toward(cell: Vector2i, direction: Vector2i) -> bool:
	if not buildings.has(cell):
		return false
	var b: Dictionary = buildings[cell]
	if bool(b.get("isolated", false)):
		return false
	var ports := BuildingCatalog.world_service_ports(str(b["kind"]), int(b.get("facing", 0)))
	return direction in ports


func service_connected(a: Vector2i, b: Vector2i) -> bool:
	var direction := b - a
	return has_service_port_toward(a, direction) and has_service_port_toward(b, -direction)


func has_power_port_toward(cell: Vector2i, direction: Vector2i) -> bool:
	if power_lines.has(cell):
		return direction in BuildingCatalog.ALL_DIRS
	if not buildings.has(cell):
		return false
	var b: Dictionary = buildings[cell]
	if bool(b.get("isolated", false)):
		return false
	var ports := BuildingCatalog.world_power_ports(str(b["kind"]), int(b.get("facing", 0)))
	return direction in ports


func power_connected(a: Vector2i, b: Vector2i) -> bool:
	var direction := b - a
	return has_power_port_toward(a, direction) and has_power_port_toward(b, -direction)


## Computes the best orientation (0..3) for a module at cell to align its Service/Power ports.
func compute_auto_facing(kind: String, cell: Vector2i) -> int:
	var canonical := BuildingCatalog.canonical_kind(kind)
	if not BuildingCatalog.has_kind(canonical):
		return 0
	if BuildingCatalog.is_power_only(canonical) or canonical in ["support_hub", "tunnel"]:
		return 0
	var best_facing := 0
	var best_score := -1
	for facing in range(4):
		var score := 0
		var s_ports := BuildingCatalog.world_service_ports(canonical, facing)
		var p_ports := BuildingCatalog.world_power_ports(canonical, facing)
		for dir in s_ports:
			var neighbor := cell + dir
			if buildings.has(neighbor):
				var nb: Dictionary = buildings[neighbor]
				if has_service_port_toward(neighbor, -dir):
					score += 100 if str(nb["kind"]) == "support_hub" else 50
				elif bool(nb.get("auto_orient", true)) and int(nb.get("service_mask", 0)) == 0:
					score += 18
		for dir in p_ports:
			var neighbor := cell + dir
			if power_lines.has(neighbor):
				score += 12
			elif buildings.has(neighbor) and has_power_port_toward(neighbor, -dir):
				score += 4
		if score > best_score:
			best_score = score
			best_facing = facing
	return best_facing


## Returns the preview connection masks { "service": int, "power": int } if kind is placed at cell.
func preview_connection_masks(kind: String, cell: Vector2i, facing: int) -> Dictionary:
	var canonical := BuildingCatalog.canonical_kind(kind)
	var s_mask := 0
	var p_mask := 0
	if not BuildingCatalog.has_kind(canonical):
		return {"service": 0, "power": 0}
	var s_ports := BuildingCatalog.world_service_ports(canonical, facing)
	var p_ports := BuildingCatalog.world_power_ports(canonical, facing)
	for dir in s_ports:
		var neighbor := cell + dir
		if has_service_port_toward(neighbor, -dir):
			s_mask |= BuildingCatalog.dir_bit(dir)
	for dir in p_ports:
		var neighbor := cell + dir
		if has_power_port_toward(neighbor, -dir):
			p_mask |= BuildingCatalog.dir_bit(dir)
	return {"service": s_mask, "power": p_mask}


func placement_error(kind: String, cell: Vector2i) -> String:
	if not BuildingCatalog.has_kind(kind):
		return "Unknown building type."
	var canonical := BuildingCatalog.canonical_kind(kind)
	if not is_inside(cell):
		return "Outside the surveyed site."
	if blocked.has(cell):
		return "An immovable %s blocks this tile." % blocked[cell]
	if canonical == "power_line":
		if power_lines.has(cell):
			return "This tile already has a power line."
		if buildings.has(cell) and str(buildings[cell]["kind"]) != "tunnel":
			return "This tile is occupied by a module."
		if credits < float(BuildingCatalog.definition(canonical)["cost"]):
			return "Insufficient credits."
		return ""
	if buildings.has(cell):
		return "This tile is occupied."
	if power_lines.has(cell) and canonical != "tunnel":
		return "Remove the power line on this tile first."
	if canonical == "ice" and not has_ice(cell):
		return "Ice extractors require a frosted ice-deposit tile."
	if credits < float(BuildingCatalog.definition(canonical)["cost"]):
		return "Insufficient credits."
	return ""


## Places a module or power line. Pass facing = -1 to auto-orient toward connected neighbors.
func place(kind: String, cell: Vector2i, facing: int = -1) -> bool:
	var error := placement_error(kind, cell)
	if not error.is_empty():
		report(error)
		return false
	var canonical := BuildingCatalog.canonical_kind(kind)
	credits -= float(BuildingCatalog.definition(canonical)["cost"])
	if canonical == "power_line":
		_add_power_line(cell)
	else:
		var auto_orient := facing < 0
		var chosen_facing := compute_auto_facing(canonical, cell) if auto_orient else BuildingCatalog.normalize_facing(facing)
		_add(cell, canonical, chosen_facing, auto_orient)
		_snap_isolated_auto_neighbors(cell)
	recalculate()
	report("%s commissioned." % BuildingCatalog.definition(canonical)["name"])
	changed.emit()
	return true


## Builds an orthogonal L-path between start and end, choosing the bend with fewer blocked tiles.
func compute_line_path(kind: String, start: Vector2i, end: Vector2i) -> Array[Vector2i]:
	var hv: Array[Vector2i] = []
	var vh: Array[Vector2i] = []
	var step_x := 1 if end.x >= start.x else -1
	var step_y := 1 if end.y >= start.y else -1
	var x := start.x
	while true:
		hv.append(Vector2i(x, start.y))
		if x == end.x:
			break
		x += step_x
	var y := start.y
	while y != end.y:
		y += step_y
		hv.append(Vector2i(end.x, y))

	y = start.y
	while true:
		vh.append(Vector2i(start.x, y))
		if y == end.y:
			break
		y += step_y
	x = start.x
	while x != end.x:
		x += step_x
		vh.append(Vector2i(x, end.y))

	return hv if _path_invalid_count(kind, hv) <= _path_invalid_count(kind, vh) else vh


func _path_invalid_count(kind: String, path: Array[Vector2i]) -> int:
	var canonical := BuildingCatalog.canonical_kind(kind)
	var invalid := 0
	for cell in path:
		if _is_existing_same_line(canonical, cell):
			continue
		if not _line_cell_geometry_error(canonical, cell).is_empty():
			invalid += 1
	return invalid


func _is_existing_same_line(canonical: String, cell: Vector2i) -> bool:
	if canonical == "power_line":
		return power_lines.has(cell)
	if canonical == "tunnel":
		return buildings.has(cell) and str(buildings[cell]["kind"]) == "tunnel"
	return false


func _line_cell_geometry_error(canonical: String, cell: Vector2i) -> String:
	if not is_inside(cell):
		return "Outside the surveyed site."
	if blocked.has(cell):
		return "An immovable %s blocks this tile." % blocked[cell]
	if canonical == "power_line":
		if buildings.has(cell) and str(buildings[cell]["kind"]) != "tunnel":
			return "This tile is occupied by a module."
		return ""
	if buildings.has(cell):
		return "This tile is occupied."
	return ""


## Places a dragged tunnel or power_line run atomically (skipping existing identical line tiles).
func place_line_path(kind: String, cells: Array[Vector2i]) -> int:
	var canonical := BuildingCatalog.canonical_kind(kind)
	if not BuildingCatalog.has_kind(canonical) or not BuildingCatalog.is_line_tool(canonical):
		report("Line routing requires a tunnel or power line tool.")
		return 0
	var to_place: Array[Vector2i] = []
	var seen: Dictionary = {}
	for cell in cells:
		if seen.has(cell):
			continue
		seen[cell] = true
		if _is_existing_same_line(canonical, cell):
			continue
		var geom_err := _line_cell_geometry_error(canonical, cell)
		if not geom_err.is_empty():
			report(geom_err)
			return 0
		to_place.append(cell)
	if to_place.is_empty():
		report("Line is already in place along this path.")
		return 0
	var unit_cost := float(BuildingCatalog.definition(canonical)["cost"])
	var total_cost := unit_cost * float(to_place.size())
	if credits < total_cost:
		report("Insufficient credits (need %.0f cr for %d segments)." % [total_cost, to_place.size()])
		return 0
	credits -= total_cost
	for cell in to_place:
		if canonical == "power_line":
			_add_power_line(cell)
		else:
			_add(cell, canonical, 0, true)
			_snap_isolated_auto_neighbors(cell)
	recalculate()
	report("%s routed (%d segment%s)." % [
		BuildingCatalog.definition(canonical)["name"],
		to_place.size(),
		"" if to_place.size() == 1 else "s"
	])
	changed.emit()
	return to_place.size()


func _snap_isolated_auto_neighbors(placed_cell: Vector2i) -> void:
	for dir in BuildingCatalog.ALL_DIRS:
		var neighbor := placed_cell + dir
		if not buildings.has(neighbor):
			continue
		var nb: Dictionary = buildings[neighbor]
		if not bool(nb.get("auto_orient", true)):
			continue
		var nb_kind := str(nb["kind"])
		if nb_kind in ["support_hub", "tunnel"]:
			continue
		# Only auto-rotate an existing module if it has no existing service connections yet.
		var existing_links := 0
		for n_dir in BuildingCatalog.world_service_ports(nb_kind, int(nb.get("facing", 0))):
			var other := neighbor + n_dir
			if other == placed_cell:
				continue
			if has_service_port_toward(other, -n_dir):
				existing_links += 1
		if existing_links == 0:
			nb["facing"] = compute_auto_facing(nb_kind, neighbor)


func bulldoze_error(cell: Vector2i) -> String:
	if not is_inside(cell):
		return "Outside the surveyed site."
	if blocked.has(cell):
		return "An immovable %s cannot be cleared." % blocked[cell]
	if graded.has(cell):
		return "This tile is already a graded pad."
	if credits < BULLDOZE_COST:
		return "Insufficient credits."
	return ""


## Clears rocks and levels regolith into a pad. Construction grades for free.
func bulldoze(cell: Vector2i) -> bool:
	var error := bulldoze_error(cell)
	if not error.is_empty():
		report(error)
		return false
	credits -= BULLDOZE_COST
	graded[cell] = true
	report("Regolith graded into a level pad.")
	changed.emit()
	return true


func demolish(cell: Vector2i) -> bool:
	# If a power line crosses over a tunnel (or stands alone), remove the power line first.
	if power_lines.has(cell):
		credits += float(BuildingCatalog.definition("power_line")["cost"]) * 0.25
		power_lines.erase(cell)
		recalculate()
		report("Power line dismantled; 25% of construction cost recovered.")
		changed.emit()
		return true
	if not buildings.has(cell):
		report("Select an occupied tile to demolish.")
		return false
	var building: Dictionary = buildings[cell]
	var kind: String = building["kind"]
	var id: int = building["id"]
	credits += float(BuildingCatalog.definition(kind)["cost"]) * 0.25
	buildings.erase(cell)
	deliveries.erase(id)
	hazards.on_building_removed(cell)
	recalculate()
	report("Module dismantled; 25% of construction cost recovered.")
	changed.emit()
	return true


func report(message: String) -> void:
	last_report = message
	notification.emit(message)


func _refresh_connection_masks() -> void:
	for cell: Vector2i in buildings:
		var b: Dictionary = buildings[cell]
		var s_mask := 0
		var p_mask := 0
		for dir in BuildingCatalog.ALL_DIRS:
			var neighbor := cell + dir
			if service_connected(cell, neighbor):
				s_mask |= BuildingCatalog.dir_bit(dir)
			if power_connected(cell, neighbor):
				p_mask |= BuildingCatalog.dir_bit(dir)
		b["service_mask"] = s_mask
		b["power_mask"] = p_mask
	for cell: Vector2i in power_lines:
		var entry: Dictionary = power_lines[cell]
		var p_mask := 0
		for dir in BuildingCatalog.ALL_DIRS:
			var neighbor := cell + dir
			if power_connected(cell, neighbor):
				p_mask |= BuildingCatalog.dir_bit(dir)
		entry["power_mask"] = p_mask


func recalculate() -> void:
	power_networks.clear()
	service_networks.clear()
	networks.clear()
	crew = 0
	safe_crew = 0
	_refresh_connection_masks()

	# Build per-layer directional port nodes for UtilityNetwork (buildings + standalone power_lines).
	var solver_nodes: Dictionary = {}
	for cell: Vector2i in buildings:
		var b: Dictionary = buildings[cell]
		var kind: String = str(b["kind"])
		var facing := int(b.get("facing", 0))
		var s_ports := BuildingCatalog.world_service_ports(kind, facing)
		var p_ports := BuildingCatalog.ALL_DIRS if power_lines.has(cell) else BuildingCatalog.world_power_ports(kind, facing)
		var node := b.duplicate(false)
		node["ports"] = {
			"power": p_ports,
			"water": s_ports,
			"oxygen": s_ports,
			"heat": s_ports,
		}
		solver_nodes[cell] = node
	for cell: Vector2i in power_lines:
		if solver_nodes.has(cell):
			continue
		var pl: Dictionary = power_lines[cell]
		solver_nodes[cell] = {
			"id": int(pl["id"]),
			"kind": "power_line",
			"build_progress": 1.0,
			"condition": CONDITION_OPERATIONAL,
			"repair_progress": 1.0,
			"isolated": false,
			"layers": ["power"],
			"ports": {"power": BuildingCatalog.ALL_DIRS},
			"stored": {},
		}

	last_network_evaluation = UtilityNetwork.evaluate(
		solver_nodes, is_night(), BuildingCatalog.DATA, reserve_policy, reserve_floor
	)
	var layer_graph: Dictionary = last_network_evaluation["layer_graph"]
	var layer_results: Dictionary = last_network_evaluation["layer_results"]
	var active_map: Dictionary = last_network_evaluation["active"]
	var reasons: Dictionary = last_network_evaluation["status_reasons"]
	var eval_networks: Array = last_network_evaluation["networks"]
	var union_cell_to_net: Dictionary = last_network_evaluation["cell_to_network"]

	# Pass 1: Electrical networks (from UtilityNetwork power layer).
	var p_components: Array = layer_graph["power"]["components"]
	var p_results: Array = layer_results["power"]
	for p_index in range(p_components.size()):
		var p_comp: Dictionary = p_components[p_index]
		var p_eval: Dictionary = p_results[p_index]
		var cells: Array[Vector2i] = p_comp["cells"]
		var p_supply := float(p_eval["supply"])
		var p_demand := float(p_eval["demand"])
		var p_shed: Array = p_eval["shed"]
		var p_powered: bool = (p_supply + UtilityNetwork.EPSILON >= p_demand) and p_shed.is_empty()
		power_networks.append({
			"cells": cells,
			"supply": p_supply,
			"demand": p_demand,
			"powered": p_powered,
			"shed_cells": p_shed,
		})
		for cell in cells:
			if buildings.has(cell):
				var b: Dictionary = buildings[cell]
				b["power_network"] = p_index
				if not is_building_operational(b) or bool(b.get("isolated", false)):
					b["powered"] = false
				else:
					var kind := str(b["kind"])
					var data := BuildingCatalog.definition(kind)
					if kind == "solar":
						b["powered"] = not is_night()
					elif float(data.get("power_use", 0.0)) > UtilityNetwork.EPSILON:
						b["powered"] = bool(p_eval["served"].get(cell, false))
					else:
						b["powered"] = true
			if power_lines.has(cell):
				power_lines[cell]["power_network"] = p_index
				power_lines[cell]["active"] = p_supply > UtilityNetwork.EPSILON

	# Pass 2: Service networks (mated Service Connectors: humans, water, oxygen, heat, resources).
	var sorted_building_cells: Array[Vector2i] = []
	for cell: Vector2i in buildings:
		sorted_building_cells.append(cell)
	sorted_building_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	var service_visited: Dictionary = {}
	for origin in sorted_building_cells:
		if service_visited.has(origin):
			continue
		var queue: Array[Vector2i] = [origin]
		var cells: Array[Vector2i] = []
		service_visited[origin] = true
		var cursor := 0
		while cursor < queue.size():
			var cell := queue[cursor]
			cursor += 1
			cells.append(cell)
			for direction in BuildingCatalog.ALL_DIRS:
				var neighbor := cell + direction
				if buildings.has(neighbor) and not service_visited.has(neighbor):
					if service_connected(cell, neighbor):
						service_visited[neighbor] = true
						queue.append(neighbor)
		cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return a.x < b.x if a.x != b.x else a.y < b.y
		)
		var s_net := _build_service_network_summary(
			cells, layer_graph, layer_results, active_map, reasons, eval_networks, union_cell_to_net
		)
		var s_index := service_networks.size()
		service_networks.append(s_net)
		for cell in cells:
			buildings[cell]["service_network"] = s_index
			buildings[cell]["network"] = s_index
	networks = service_networks


func _build_service_network_summary(
		cells: Array[Vector2i],
		layer_graph: Dictionary,
		layer_results: Dictionary,
		active_map: Dictionary,
		reasons: Dictionary,
		eval_networks: Array,
		union_cell_to_net: Dictionary
) -> Dictionary:
	var local_safe_crew := 0
	for cell in cells:
		var building: Dictionary = buildings[cell]
		var is_active := bool(active_map.get(cell, false))
		building["active"] = is_active
		building["status_reason"] = str(reasons.get(cell, "Operational" if is_active else "Offline"))
		if building["kind"] == "habitat" and is_building_operational(building) and not bool(building.get("isolated", false)):
			crew += 8
			if is_active:
				local_safe_crew += 8
				safe_crew += 8

	var missing_crew_access := false
	for cell in cells:
		var building: Dictionary = buildings[cell]
		building["crew_access"] = local_safe_crew > 0
		if not is_building_operational(building) or bool(building.get("isolated", false)):
			continue
		var data := BuildingCatalog.definition(str(building["kind"]))
		if bool(data.get("requires_crew_access", false)) and local_safe_crew <= 0:
			building["active"] = false
			building["status_reason"] = "No crew access (connect service corridor to habitat)"
			missing_crew_access = true

	var supply := {"power": 0.0, "water": 0.0, "oxygen": 0.0, "heat": 0.0}
	var demand := {"power": 0.0, "water": 0.0, "oxygen": 0.0, "heat": 0.0}
	var storage := {}
	var reserve_days := {}
	var layers_summary := {}
	var shortages: Array[String] = []
	var shed_seen: Dictionary = {}
	var shed_cells: Array[Vector2i] = []

	for layer in UtilityNetwork.LAYERS:
		var comp_ids: Dictionary = {}
		for cell in cells:
			if layer_graph[layer]["cell_to_component"].has(cell):
				comp_ids[int(layer_graph[layer]["cell_to_component"][cell])] = true
		var stored_sum := 0.0
		var cap_sum := 0.0
		var net_flow_sum := 0.0
		var discharge_sum := 0.0
		var layer_short := false
		var min_reserve := -1.0
		for comp_id: int in comp_ids:
			var comp_eval: Dictionary = layer_results[layer][comp_id]
			supply[layer] += float(comp_eval["supply"])
			demand[layer] += float(comp_eval["demand"])
			stored_sum += float(comp_eval["storage_stored"])
			cap_sum += float(comp_eval["storage_capacity"])
			net_flow_sum += float(comp_eval["net_flow"])
			discharge_sum += float(comp_eval["discharge_used"])
			var comp_shed: Array = comp_eval["shed"]
			if not comp_shed.is_empty() or float(comp_eval["supply"]) + UtilityNetwork.EPSILON < float(comp_eval["demand"]):
				layer_short = true
			for sc: Vector2i in comp_shed:
				if sc in cells and not shed_seen.has(sc):
					shed_seen[sc] = true
					shed_cells.append(sc)
			var rd := float(comp_eval["reserve_days"])
			if rd >= 0.0:
				min_reserve = rd if min_reserve < 0.0 else minf(min_reserve, rd)
		if layer_short:
			shortages.append(layer.capitalize())
		storage[layer] = {
			"stored": stored_sum,
			"capacity": cap_sum,
			"net_flow": net_flow_sum,
			"discharge_used": discharge_sum,
		}
		reserve_days[layer] = min_reserve
		layers_summary[layer] = {
			"supply": supply[layer],
			"demand": demand[layer],
			"shortage": layer_short,
			"reserve_days": min_reserve,
			"component_count": comp_ids.size(),
		}

	if missing_crew_access:
		shortages.append("Crew access")
	shed_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	var causes: Array[String] = []
	var seen_union: Dictionary = {}
	for cell in cells:
		if union_cell_to_net.has(cell):
			var u_idx := int(union_cell_to_net[cell])
			if not seen_union.has(u_idx):
				seen_union[u_idx] = true
				for cause: String in eval_networks[u_idx].get("causes", []):
					if not (cause in causes):
						causes.append(cause)
	if missing_crew_access:
		causes.append("Crew access required: connect service corridor to an active habitat.")
	return {
		"cells": cells,
		"supply": supply,
		"demand": demand,
		"supported": shortages.is_empty(),
		"safe_crew": local_safe_crew,
		"shortages": shortages,
		"storage": storage,
		"reserve_days": reserve_days,
		"layers": layers_summary,
		"shed_cells": shed_cells,
		"causes": causes,
		"iterations": int(last_network_evaluation.get("iterations", 0)),
		"converged": bool(last_network_evaluation.get("converged", true)),
	}


func advance(elapsed_days: float) -> void:
	if elapsed_days <= 0.0:
		return
	var delivery_changed := advance_deliveries(elapsed_days)
	day_accumulator += elapsed_days
	var ticked := false
	while day_accumulator >= 1.0 - 0.000001:
		day_accumulator = maxf(0.0, day_accumulator - 1.0)
		_tick_day()
		ticked = true
	if delivery_changed and not ticked:
		changed.emit()


func advance_deliveries(elapsed_days: float) -> bool:
	if elapsed_days <= 0.0:
		return false
	var credited_any := false
	var ids: Array = deliveries.keys()
	ids.sort()
	for id: int in ids:
		var entry: Dictionary = deliveries[id]
		var cell: Vector2i = entry["cell"]
		if not buildings.has(cell):
			deliveries.erase(id)
			continue
		var building: Dictionary = buildings[cell]
		var operational := is_building_operational(building) and bool(building["active"])
		var remaining := elapsed_days
		while remaining > 0.000001:
			var interval := maxf(DELIVERY_VISIT_DURATION, float(entry.get("interval", SUPPLY_DELIVERY_INTERVAL)))
			entry["interval"] = interval
			var approach_t := _delivery_approach_time(interval)
			var credit_t := _delivery_credit_time(interval)
			var cycle_time: float = float(entry["cycle_time"])
			var credited: bool = bool(entry["cargo_credited"])
			if not operational:
				if credited:
					var to_depart := interval - cycle_time
					if remaining >= to_depart - 0.000001:
						entry["cycle_time"] = 0.0
						entry["cargo_credited"] = false
						entry["visit_id"] = int(entry["visit_id"]) + 1
						entry["interval"] = _roll_delivery_interval(id, int(entry["visit_id"]), cell)
						remaining = 0.0
					else:
						entry["cycle_time"] = cycle_time + remaining
						remaining = 0.0
				else:
					if cycle_time >= approach_t:
						entry["cycle_time"] = 0.0
					remaining = 0.0
				break
			if not credited:
				var to_credit := credit_t - cycle_time
				if remaining >= to_credit - 0.000001:
					remaining = maxf(0.0, remaining - maxf(0.0, to_credit))
					entry["cycle_time"] = credit_t
					entry["cargo_credited"] = true
					supplies += SUPPLY_DELIVERY_AMOUNT
					deliveries_completed += 1
					credited_any = true
					report("Supply lander delivered %.0f %s supplies to Landing pad #%d." % [
						SUPPLY_DELIVERY_AMOUNT, SUPPLY_DELIVERY_UNIT, id
					])
				else:
					entry["cycle_time"] = cycle_time + remaining
					remaining = 0.0
			else:
				var to_reset := interval - cycle_time
				if remaining >= to_reset - 0.000001:
					remaining = maxf(0.0, remaining - maxf(0.0, to_reset))
					entry["cycle_time"] = 0.0
					entry["cargo_credited"] = false
					entry["visit_id"] = int(entry["visit_id"]) + 1
					entry["interval"] = _roll_delivery_interval(id, int(entry["visit_id"]), cell)
				else:
					entry["cycle_time"] = cycle_time + remaining
					remaining = 0.0
		_refresh_delivery_phase(entry)
	return credited_any


func _refresh_delivery_phase(entry: Dictionary) -> void:
	var interval := maxf(DELIVERY_VISIT_DURATION, float(entry.get("interval", SUPPLY_DELIVERY_INTERVAL)))
	entry["interval"] = interval
	var approach_t := _delivery_approach_time(interval)
	var descend_t := approach_t + DELIVERY_APPROACH_DURATION
	var deliver_t := descend_t + DELIVERY_DESCEND_DURATION
	var credit_t := _delivery_credit_time(interval)
	var t := clampf(float(entry["cycle_time"]), 0.0, interval)
	entry["cycle_time"] = t
	if t < approach_t:
		entry["phase"] = "waiting"
		entry["phase_progress"] = (t / approach_t) if approach_t > 0.0 else 1.0
	elif t < descend_t:
		entry["phase"] = "approaching"
		entry["phase_progress"] = (t - approach_t) / DELIVERY_APPROACH_DURATION
	elif t < deliver_t:
		entry["phase"] = "descending"
		entry["phase_progress"] = (t - descend_t) / DELIVERY_DESCEND_DURATION
	elif t < credit_t:
		entry["phase"] = "delivering"
		entry["phase_progress"] = (t - deliver_t) / DELIVERY_OFFLOAD_DURATION
	else:
		entry["phase"] = "departing"
		entry["phase_progress"] = (t - credit_t) / DELIVERY_DEPART_DURATION


func delivery_for_cell(cell: Vector2i) -> Dictionary:
	if not buildings.has(cell):
		return {}
	var building: Dictionary = buildings[cell]
	if building["kind"] != "landing_pad":
		return {}
	return deliveries.get(building["id"], {})


func time_to_next_delivery(building_id: int) -> float:
	if not deliveries.has(building_id):
		return -1.0
	var entry: Dictionary = deliveries[building_id]
	var interval := maxf(DELIVERY_VISIT_DURATION, float(entry.get("interval", SUPPLY_DELIVERY_INTERVAL)))
	var t := float(entry["cycle_time"])
	var credit_t := _delivery_credit_time(interval)
	if not bool(entry["cargo_credited"]):
		return maxf(0.0, credit_t - t)
	var next_interval := _roll_delivery_interval(
		building_id, int(entry["visit_id"]) + 1, entry["cell"]
	)
	return maxf(0.0, (interval - t) + _delivery_credit_time(next_interval))


func next_delivery_summary() -> Dictionary:
	var active_pads := 0
	var soonest := -1.0
	var next_phase := ""
	var next_cell := Vector2i(999, 999)
	for id: int in deliveries:
		var entry: Dictionary = deliveries[id]
		var cell: Vector2i = entry["cell"]
		if not buildings.has(cell):
			continue
		var building: Dictionary = buildings[cell]
		if not is_building_operational(building) or not bool(building["active"]):
			continue
		active_pads += 1
		var remaining := time_to_next_delivery(id)
		if soonest < 0.0 or remaining < soonest:
			soonest = remaining
			next_phase = str(entry["phase"])
			next_cell = cell
	return {
		"active_pads": active_pads,
		"next_time": soonest,
		"next_phase": next_phase,
		"next_cell": next_cell,
	}


static func phase_label(phase: String) -> String:
	match phase:
		"waiting":
			return "Standby"
		"approaching":
			return "Approaching"
		"descending":
			return "Descending"
		"delivering":
			return "Offloading"
		"departing":
			return "Departing"
	return "Idle"


func tick() -> void:
	advance_deliveries(1.0)
	_tick_day()


func _tick_day() -> void:
	day += 1
	recalculate()
	if UtilityNetwork.apply_storage_step(buildings, last_network_evaluation, 1.0, BuildingCatalog.DATA):
		recalculate()
	var upkeep := 0.0
	var crew_safe := crew > 0 and safe_crew == crew
	for cell: Vector2i in buildings:
		var building: Dictionary = buildings[cell]
		var kind: String = building["kind"]
		upkeep += float(BuildingCatalog.definition(kind)["upkeep"])
		if building["active"] and crew_safe:
			if kind == "lab":
				science += 1.0
			elif kind == "mine":
				exports += 2.0
				credits += 24.0
	credits -= upkeep
	morale = clampf(morale + (0.5 if crew_safe else -3.0), 0.0, 100.0)
	var needs_recalc := false
	for cell: Vector2i in buildings:
		var building: Dictionary = buildings[cell]
		if (
			str(building.get("condition", CONDITION_OPERATIONAL)) == CONDITION_REPAIRING
			and bool(building.get("repair_active", false))
		):
			var total_days := maxi(1, int(building.get("repair_days_total", 2)))
			var speed := 1.0 if (crew_safe or crew == 0) else 0.5
			var progress := minf(1.0, float(building.get("repair_progress", 0.0)) + speed / float(total_days))
			building["repair_progress"] = progress
			if progress >= 1.0:
				building["condition"] = CONDITION_OPERATIONAL
				building["repair_active"] = false
				building["status_reason"] = "Operational"
				_sync_delivery_for_pad_state(cell)
				needs_recalc = true
				report("Repairs completed at (%d, %d)." % [cell.x, cell.y])
	var hazard_step := hazards.step_day({
		"day": day,
		"buildings": buildings,
		"blocked": blocked,
		"crew": crew,
		"safe_crew": safe_crew,
		"catalog": BuildingCatalog.DATA,
	})
	var hazard_morale := float(hazard_step.get("morale_delta", 0.0))
	if not is_zero_approx(hazard_morale):
		morale = clampf(morale + hazard_morale, 0.0, 100.0)
	for dmg: Dictionary in hazard_step.get("damaged_cells", []):
		var dcell: Vector2i = dmg["cell"]
		if buildings.has(dcell):
			var b: Dictionary = buildings[dcell]
			b["condition"] = CONDITION_DAMAGED
			b["repair_progress"] = 0.0
			b["status_reason"] = str(dmg.get("reason", "Damaged"))
			_sync_delivery_for_pad_state(dcell)
			needs_recalc = true
	for msg: String in hazard_step.get("reports", []):
		report(msg)
	if needs_recalc:
		recalculate()
	if (day - 1) % CYCLE_DAYS == 0:
		var grant := 300.0 + minf(science * 2.0, 300.0)
		credits += grant
		report("Funding board awarded %.0f credits for this cycle." % grant)
	elif (day - 1) % CYCLE_DAYS == DAYLIGHT_DAYS:
		report("Lunar night: solar arrays offline. Check power and heat.")
	elif not crew_safe:
		report("Life-support alert: %d/%d crew supplied. Inspect upstream utilities." % [
			safe_crew, crew
		])
	elif credits < 0:
		report("Budget deficit: exports or board funding are needed.")
	if (
		not charter_complete and day >= 30 and science >= 30 and exports >= 40
		and crew_safe and morale >= 65
	):
		charter_complete = true
		report("Founding charter complete! Continue expanding or restart.")
	changed.emit()


func totals(utility: String) -> Vector2:
	var result := Vector2.ZERO
	if utility == "power":
		for p_net in power_networks:
			result.x += float(p_net["supply"])
			result.y += float(p_net["demand"])
		return result
	for network in service_networks:
		result.x += float(network["supply"][utility])
		result.y += float(network["demand"][utility])
	return result


func export_state() -> Dictionary:
	var graded_list: Array = []
	for cell: Vector2i in graded:
		graded_list.append([cell.x, cell.y])
	var building_list: Array = []
	for cell: Vector2i in buildings:
		var b: Dictionary = buildings[cell]
		building_list.append({
			"cell": [cell.x, cell.y],
			"id": int(b["id"]),
			"kind": str(b["kind"]),
			"facing": int(b.get("facing", 0)),
			"auto_orient": bool(b.get("auto_orient", true)),
			"build_progress": float(b.get("build_progress", 1.0)),
			"condition": str(b.get("condition", CONDITION_OPERATIONAL)),
			"repair_progress": float(b.get("repair_progress", 1.0)),
			"repair_days_total": int(b.get("repair_days_total", 2)),
			"repair_active": bool(b.get("repair_active", false)),
			"isolated": bool(b.get("isolated", false)),
			"stored": (b.get("stored", {}) as Dictionary).duplicate(true),
		})
	var power_line_list: Array = []
	for cell: Vector2i in power_lines:
		var pl: Dictionary = power_lines[cell]
		power_line_list.append({
			"cell": [cell.x, cell.y],
			"id": int(pl["id"]),
		})
	var delivery_list: Array = []
	var ids: Array = deliveries.keys()
	ids.sort()
	for id: int in ids:
		var d: Dictionary = deliveries[id]
		var cell: Vector2i = d["cell"]
		delivery_list.append({
			"building_id": int(d["building_id"]),
			"cell": [cell.x, cell.y],
			"cycle_time": float(d["cycle_time"]),
			"interval": float(d.get("interval", SUPPLY_DELIVERY_INTERVAL)),
			"visit_id": int(d["visit_id"]),
			"cargo_credited": bool(d["cargo_credited"]),
		})
	return {
		"version": 2,
		"day": day,
		"day_accumulator": day_accumulator,
		"credits": credits,
		"supplies": supplies,
		"deliveries_completed": deliveries_completed,
		"morale": morale,
		"science": science,
		"exports": exports,
		"charter_complete": charter_complete,
		"last_report": last_report,
		"next_id": next_id,
		"reserve_policy": reserve_policy,
		"reserve_floor": reserve_floor,
		"graded": graded_list,
		"buildings": building_list,
		"power_lines": power_line_list,
		"deliveries": delivery_list,
		"hazards": hazards.export_state(),
	}


func import_state(state: Dictionary) -> bool:
	var version := int(state.get("version", 0))
	if version != 1 and version != 2:
		return false
	buildings.clear()
	power_lines.clear()
	graded.clear()
	deliveries.clear()
	day = int(state.get("day", 1))
	day_accumulator = clampf(float(state.get("day_accumulator", 0.0)), 0.0, 1.0)
	credits = float(state.get("credits", STARTING_CREDITS))
	supplies = float(state.get("supplies", 0.0))
	deliveries_completed = int(state.get("deliveries_completed", 0))
	morale = clampf(float(state.get("morale", 85.0)), 0.0, 100.0)
	science = float(state.get("science", 0.0))
	exports = float(state.get("exports", 0.0))
	charter_complete = bool(state.get("charter_complete", false))
	last_report = str(state.get("last_report", ""))
	next_id = int(state.get("next_id", 1))
	var raw_policy := str(state.get("reserve_policy", UtilityNetwork.RESERVE_POLICY_PROTECT_ESSENTIAL))
	reserve_policy = (
		raw_policy if raw_policy in UtilityNetwork.VALID_RESERVE_POLICIES
		else UtilityNetwork.RESERVE_POLICY_PROTECT_ESSENTIAL
	)
	reserve_floor = clampf(float(state.get("reserve_floor", 0.25)), 0.0, 1.0)
	for raw_cell: Array in state.get("graded", []):
		graded[Vector2i(int(raw_cell[0]), int(raw_cell[1]))] = true
	for raw_b: Dictionary in state.get("buildings", []):
		var raw_cell: Array = raw_b["cell"]
		var cell := Vector2i(int(raw_cell[0]), int(raw_cell[1]))
		var kind := BuildingCatalog.canonical_kind(str(raw_b["kind"]))
		if not BuildingCatalog.has_kind(kind) or BuildingCatalog.is_power_only(kind):
			continue
		var condition := str(raw_b.get("condition", CONDITION_OPERATIONAL))
		if not (condition in VALID_CONDITIONS):
			condition = CONDITION_OPERATIONAL
		var facing := BuildingCatalog.normalize_facing(int(raw_b.get("facing", 0)))
		var auto_orient := bool(raw_b.get("auto_orient", true))
		buildings[cell] = {
			"id": int(raw_b["id"]),
			"kind": kind,
			"facing": facing,
			"auto_orient": auto_orient,
			"service_mask": 0,
			"power_mask": 0,
			"active": false,
			"powered": false,
			"network": -1,
			"service_network": -1,
			"power_network": -1,
			"build_progress": clampf(float(raw_b.get("build_progress", 1.0)), 0.0, 1.0),
			"condition": condition,
			"repair_progress": clampf(float(raw_b.get("repair_progress", 1.0)), 0.0, 1.0),
			"repair_days_total": maxi(1, int(raw_b.get("repair_days_total", 2))),
			"repair_active": bool(raw_b.get("repair_active", false)),
			"isolated": bool(raw_b.get("isolated", false)),
			"status_reason": "Operational",
			"stored": (raw_b.get("stored", {}) as Dictionary).duplicate(true) if raw_b.get("stored") is Dictionary else {},
		}
		graded[cell] = true
		next_id = maxi(next_id, int(raw_b["id"]) + 1)
	for raw_pl: Dictionary in state.get("power_lines", []):
		var raw_cell: Array = raw_pl["cell"]
		var cell := Vector2i(int(raw_cell[0]), int(raw_cell[1]))
		var id := int(raw_pl.get("id", next_id))
		power_lines[cell] = {
			"id": id,
			"power_mask": 0,
			"power_network": -1,
			"active": false,
		}
		next_id = maxi(next_id, id + 1)
	for raw_d: Dictionary in state.get("deliveries", []):
		var raw_cell: Array = raw_d["cell"]
		var cell := Vector2i(int(raw_cell[0]), int(raw_cell[1]))
		var id := int(raw_d["building_id"])
		if not buildings.has(cell) or int(buildings[cell]["id"]) != id:
			continue
		if buildings[cell]["kind"] != "landing_pad":
			continue
		var visit_id := int(raw_d.get("visit_id", 1))
		var default_interval := _roll_delivery_interval(id, visit_id, cell)
		var interval := clampf(
			float(raw_d.get("interval", default_interval)),
			DELIVERY_VISIT_DURATION,
			SUPPLY_DELIVERY_INTERVAL_MAX
		)
		var entry := {
			"building_id": id,
			"cell": cell,
			"cycle_time": clampf(float(raw_d.get("cycle_time", 0.0)), 0.0, interval),
			"interval": interval,
			"phase": "waiting",
			"phase_progress": 0.0,
			"visit_id": visit_id,
			"cargo_credited": bool(raw_d.get("cargo_credited", false)),
		}
		_refresh_delivery_phase(entry)
		deliveries[id] = entry
	# Ensure every restored landing pad has a delivery schedule.
	for cell: Vector2i in buildings:
		var b: Dictionary = buildings[cell]
		if b["kind"] == "landing_pad" and not deliveries.has(b["id"]):
			var entry := {
				"building_id": int(b["id"]),
				"cell": cell,
				"cycle_time": 0.0,
				"interval": _roll_delivery_interval(int(b["id"]), 1, cell),
				"phase": "waiting",
				"phase_progress": 0.0,
				"visit_id": 1,
				"cargo_credited": false,
			}
			_refresh_delivery_phase(entry)
			deliveries[int(b["id"])] = entry
	if state.has("hazards") and state["hazards"] is Dictionary:
		hazards.import_state(state["hazards"] as Dictionary)
	else:
		hazards.reset()
	recalculate()
	changed.emit()
	return true
