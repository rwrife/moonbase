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
const PROSPECT_DURATION_DAYS := 2.0
const NO_LAB_CELL := Vector2i(999, 999)

const SAVE_SCHEMA_VERSION := SaveSchema.CURRENT_VERSION
const DEFAULT_SITE_SEED := 1972
const DEFAULT_SCENARIO_ID := "founding_charter"

static var _colony_serial := 0

var colony_id := ""
var site_seed := DEFAULT_SITE_SEED
var site_id: String = SiteSurvey.DEFAULT_SITE_ID
var rng := RandomNumberGenerator.new()
var buildings: Dictionary = {}
## Dedicated HV power lines keyed by cell (can occupy open tiles or cross over tunnels).
var power_lines: Dictionary = {}
## Cells flattened into construction pads (insertion order is grading order).
var graded: Dictionary = {}
## Cells covered by immovable landmark craters or boulders -> "crater" / "boulder".
var blocked: Dictionary = SiteSurvey.blocked_cells(MAP_RADIUS)
## Deterministic subsurface geology seed and generated deposit map (Vector2i -> Dictionary).
var survey_seed: int = SiteSurvey.DEFAULT_SURVEY_SEED
var subsurface: Dictionary = {}
## Sparse extraction tracker keyed by cell (Vector2i -> {"ice": float, "ore": float}).
var deposit_depletion: Dictionary = {}
## Cells whose subsurface geology has been surveyed (Vector2i -> true).
var surveyed: Dictionary = {}
## Active or paused prospecting scan jobs keyed by target cell (Vector2i -> Dictionary).
var prospect_jobs: Dictionary = {}
## Persistent survey flags keyed by stable flag id (int -> Dictionary).
var flags: Dictionary = {}
var next_flag_id := 1
var auto_flag_discoveries := true
var prospect_radius_bonus := 0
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
var crew_health := 100.0
var crew_roles: Dictionary = {}
var science := 0.0
var exports := 0.0
var utility_storage: Dictionary = {}
var research_unlocked: Array[String] = []
var research_active := ""
var research_progress := 0.0
var crew := 0
var safe_crew := 0
var scenario_id := DEFAULT_SCENARIO_ID
var scenario_flags: Dictionary = {}
var charter_complete := false
var last_report := ""
var next_id := 1


func _init() -> void:
	reset()


static func _allocate_colony_id(seed_value: int) -> String:
	_colony_serial += 1
	return "colony-%d-%d-%d" % [seed_value, int(Time.get_unix_time_from_system()), _colony_serial]


func reset(
		new_seed: int = DEFAULT_SITE_SEED,
		new_colony_id: String = "",
		new_survey_seed: int = -1,
		new_site_id: String = SiteSurvey.DEFAULT_SITE_ID
) -> void:
	site_seed = new_seed
	site_id = SiteSurvey.canonical_site_id(new_site_id)
	colony_id = new_colony_id if not new_colony_id.is_empty() else _allocate_colony_id(site_seed)
	rng = RandomNumberGenerator.new()
	rng.seed = site_seed
	buildings.clear()
	power_lines.clear()
	graded.clear()
	deliveries.clear()
	prospect_jobs.clear()
	flags.clear()
	deposit_depletion.clear()
	next_flag_id = 1
	if new_survey_seed >= 0:
		survey_seed = new_survey_seed
	elif new_seed != DEFAULT_SITE_SEED:
		survey_seed = new_seed
	else:
		survey_seed = SiteSurvey.DEFAULT_SURVEY_SEED
	subsurface = SiteSurvey.generate_subsurface_map(MAP_RADIUS, survey_seed, site_id)
	surveyed = SiteSurvey.starter_surveyed_cells(MAP_RADIUS)
	auto_flag_discoveries = true
	prospect_radius_bonus = 0
	utility_storage.clear()
	crew_roles.clear()
	research_unlocked.clear()
	research_active = ""
	research_progress = 0.0
	scenario_id = DEFAULT_SCENARIO_ID
	scenario_flags.clear()
	credits = STARTING_CREDITS
	supplies = 0.0
	deliveries_completed = 0
	day = 1
	day_accumulator = 0.0
	morale = 85.0
	crew_health = 100.0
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


func is_fresh_starter_state() -> bool:
	return (
		day == 1
		and is_zero_approx(day_accumulator)
		and is_equal_approx(credits, STARTING_CREDITS)
		and is_zero_approx(supplies)
		and deliveries_completed == 0
		and is_zero_approx(science)
		and is_zero_approx(exports)
		and buildings.size() == 6
		and power_lines.is_empty()
		and graded.size() == 6
		and next_id == 7
		and not charter_complete
	)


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
		"storage_layer": BuildingCatalog.storage_layer(canonical),
		"storage_capacity": BuildingCatalog.storage_capacity(canonical),
		"storage_fill": 0.0,
		"storage_flow": 0,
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


func set_building_stored(cell: Vector2i, layer: String, amount: float) -> bool:
	if not buildings.has(cell):
		return false
	var building: Dictionary = buildings[cell]
	var cap := BuildingCatalog.storage_capacity(str(building["kind"]), layer)
	if cap <= UtilityNetwork.EPSILON:
		return false
	if not building.has("stored") or not (building["stored"] is Dictionary):
		building["stored"] = {}
	building["stored"][layer] = clampf(amount, 0.0, cap)
	recalculate()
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


func site_profile() -> Dictionary:
	return SiteSurvey.site_profile(site_id)


func cycle_days() -> int:
	return maxi(1, int(site_profile().get("cycle_days", CYCLE_DAYS)))


func daylight_days() -> int:
	return clampi(int(site_profile().get("daylight_days", DAYLIGHT_DAYS)), 1, cycle_days())


func is_night() -> bool:
	return (day - 1) % cycle_days() >= daylight_days()


func cycle_day() -> float:
	return float((day - 1) % cycle_days()) + clampf(day_accumulator, 0.0, 1.0)


## Returns a smooth illumination factor in [0.0, 1.0] (1.0 = full sunlight,
## 0.0 = full lunar night) with smoothstep dusk/dawn transitions.
func daylight_factor() -> float:
	var pos := cycle_day()
	var dl_days := float(daylight_days())
	var cyc_days := float(cycle_days())
	var dusk_start := dl_days - TWILIGHT_DAYS
	var dawn_start := cyc_days - TWILIGHT_DAYS
	if pos < dusk_start:
		return 1.0
	if pos < dl_days:
		return 1.0 - smoothstep(dusk_start, dl_days, pos)
	if pos < dawn_start:
		return 0.0
	return smoothstep(dawn_start, cyc_days, pos)


func is_inside(cell: Vector2i) -> bool:
	return absi(cell.x) <= MAP_RADIUS and absi(cell.y) <= MAP_RADIUS


## Public surface/terrain properties visible without subsurface prospecting.
func terrain_at(cell: Vector2i) -> Dictionary:
	if not is_inside(cell) or not subsurface.has(cell):
		return {}
	var entry: Dictionary = subsurface[cell]
	return {
		"site_id": site_id,
		"slope_deg": float(entry.get("slope_deg", 0.0)),
		"buildable_slope": bool(entry.get("buildable_slope", true)),
		"sunlight_factor": float(entry.get("sunlight_factor", 1.0)),
		"sunlit_ridge": bool(entry.get("sunlit_ridge", false)),
		"sheltered": bool(entry.get("sheltered", false)),
		"blocked_reason": str(blocked.get(cell, "")),
	}


func is_steep_slope(cell: Vector2i) -> bool:
	if not is_inside(cell) or not subsurface.has(cell):
		return false
	return not bool(subsurface[cell].get("buildable_slope", true))


func is_sheltered(cell: Vector2i) -> bool:
	if not is_inside(cell) or not subsurface.has(cell):
		return false
	return bool(subsurface[cell].get("sheltered", false))


func sheltered_cells_map() -> Dictionary:
	var result: Dictionary = {}
	for cell: Vector2i in subsurface:
		if bool(subsurface[cell].get("sheltered", false)):
			result[cell] = true
	return result


func sunlight_factor_at(cell: Vector2i) -> float:
	if not is_inside(cell) or not subsurface.has(cell):
		return 1.0
	return float(subsurface[cell].get("sunlight_factor", 1.0))


func ice_remaining_at(cell: Vector2i) -> float:
	if not is_inside(cell) or not subsurface.has(cell):
		return 0.0
	var max_res := float(subsurface[cell].get("ice_reserve_max", 0.0))
	if max_res <= UtilityNetwork.EPSILON:
		return 0.0
	var extracted := float((deposit_depletion.get(cell, {}) as Dictionary).get("ice", 0.0))
	return maxf(0.0, max_res - extracted)


func ore_remaining_at(cell: Vector2i) -> float:
	if not is_inside(cell) or not subsurface.has(cell):
		return 0.0
	var max_res := float(subsurface[cell].get("ore_reserve_max", 0.0))
	if max_res <= UtilityNetwork.EPSILON:
		return 0.0
	var extracted := float((deposit_depletion.get(cell, {}) as Dictionary).get("ore", 0.0))
	return maxf(0.0, max_res - extracted)


func is_ice_exhausted(cell: Vector2i) -> bool:
	if not has_ice(cell):
		return false
	return ice_remaining_at(cell) <= UtilityNetwork.EPSILON


func is_ore_exhausted(cell: Vector2i) -> bool:
	if not is_inside(cell) or not subsurface.has(cell):
		return false
	var max_res := float(subsurface[cell].get("ore_reserve_max", 0.0))
	if max_res <= UtilityNetwork.EPSILON:
		return true
	return ore_remaining_at(cell) <= UtilityNetwork.EPSILON


func set_deposit_extracted(cell: Vector2i, resource_kind: String, extracted: float) -> bool:
	if not is_inside(cell) or not subsurface.has(cell):
		return false
	if resource_kind != "ice" and resource_kind != "ore":
		return false
	var max_key := "ice_reserve_max" if resource_kind == "ice" else "ore_reserve_max"
	var max_res := float(subsurface[cell].get(max_key, 0.0))
	var clamped := clampf(extracted, 0.0, max_res)
	if not deposit_depletion.has(cell):
		deposit_depletion[cell] = {"ice": 0.0, "ore": 0.0}
	deposit_depletion[cell][resource_kind] = clamped
	recalculate()
	changed.emit()
	return true


func has_ice(cell: Vector2i) -> bool:
	if not is_inside(cell):
		return false
	if subsurface.has(cell):
		return bool(subsurface[cell].get("ice", false))
	return SiteSurvey.is_starter_ice_strip(cell, MAP_RADIUS)


func is_surveyed(cell: Vector2i) -> bool:
	return is_inside(cell) and surveyed.has(cell)


func has_surveyed_ice(cell: Vector2i) -> bool:
	return is_surveyed(cell) and has_ice(cell) and not is_ice_exhausted(cell)


func raw_subsurface_at(cell: Vector2i) -> Dictionary:
	if not is_inside(cell) or not subsurface.has(cell):
		return {}
	var info := (subsurface[cell] as Dictionary).duplicate(true)
	info["ice_remaining"] = ice_remaining_at(cell)
	info["ore_remaining"] = ore_remaining_at(cell)
	info["ice_exhausted"] = is_ice_exhausted(cell)
	info["ore_exhausted"] = is_ore_exhausted(cell)
	return info


## Returns revealed subsurface geology for surveyed tiles, or {"surveyed": false} under fog-of-war.
func subsurface_at(cell: Vector2i) -> Dictionary:
	if not is_inside(cell):
		return {}
	if not is_surveyed(cell):
		return {"surveyed": false}
	var info := raw_subsurface_at(cell)
	info["surveyed"] = true
	return info


func effective_lab_prospect_radius(cell: Vector2i) -> int:
	if not buildings.has(cell):
		return 0
	var b: Dictionary = buildings[cell]
	if str(b.get("kind", "")) != "lab":
		return 0
	if not is_building_operational(b) or bool(b.get("isolated", false)):
		return 0
	if not bool(b.get("active", false)) or not bool(b.get("powered", false)):
		return 0
	if not bool(b.get("crew_access", false)):
		return 0
	var base_r := int(BuildingCatalog.definition("lab").get("prospect_radius", SiteSurvey.BASE_LAB_PROSPECT_RADIUS))
	return maxi(0, base_r + prospect_radius_bonus)


func operational_labs() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell: Vector2i in buildings:
		if effective_lab_prospect_radius(cell) > 0:
			result.append(cell)
	result.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	return result


## Returns the closest operational Science Lab covering cell (deterministic tie-break), or NO_LAB_CELL.
func covering_lab_for_cell(cell: Vector2i) -> Vector2i:
	if not is_inside(cell):
		return NO_LAB_CELL
	var best_cell := NO_LAB_CELL
	var best_dist_sq := INF
	for lab_cell in operational_labs():
		var radius := effective_lab_prospect_radius(lab_cell)
		var d := cell - lab_cell
		var dist_sq := float(d.x * d.x + d.y * d.y)
		if dist_sq <= float(radius * radius) + 0.001:
			if dist_sq < best_dist_sq - 0.0001:
				best_dist_sq = dist_sq
				best_cell = lab_cell
	return best_cell


func is_cell_in_lab_range(cell: Vector2i) -> bool:
	return covering_lab_for_cell(cell) != NO_LAB_CELL


func prospect_coverage_cells() -> Dictionary:
	var covered := {}
	for lab_cell in operational_labs():
		var radius := effective_lab_prospect_radius(lab_cell)
		for cell in SiteSurvey.cells_in_radius(lab_cell, radius, MAP_RADIUS):
			covered[cell] = true
	return covered


func prospect_error(cell: Vector2i) -> String:
	if not is_inside(cell):
		return "Outside the surveyed site."
	if is_surveyed(cell):
		return "This tile has already been surveyed."
	if prospect_jobs.has(cell):
		return "A prospecting scan is already queued on this tile."
	if covering_lab_for_cell(cell) == NO_LAB_CELL:
		var max_r := SiteSurvey.BASE_LAB_PROSPECT_RADIUS + prospect_radius_bonus
		return "Out of Science Lab prospecting range (requires an active, crewed Science Lab within R=%d)." % max_r
	return ""


func start_prospect(cell: Vector2i) -> bool:
	var error := prospect_error(cell)
	if not error.is_empty():
		report(error)
		return false
	var lab_cell := covering_lab_for_cell(cell)
	var lab_id := int(buildings[lab_cell]["id"])
	prospect_jobs[cell] = {
		"cell": cell,
		"lab_id": lab_id,
		"lab_cell": lab_cell,
		"progress": 0.0,
		"duration": PROSPECT_DURATION_DAYS,
		"paused": false,
		"pause_reason": "",
	}
	report("Prospecting scan queued at (%d, %d)." % [cell.x, cell.y])
	changed.emit()
	return true


func cancel_prospect(cell: Vector2i) -> bool:
	if not prospect_jobs.has(cell):
		return false
	prospect_jobs.erase(cell)
	report("Prospecting scan cancelled at (%d, %d)." % [cell.x, cell.y])
	changed.emit()
	return true


func _refresh_prospect_jobs_status() -> void:
	for cell: Vector2i in prospect_jobs:
		var job: Dictionary = prospect_jobs[cell]
		var lab_cell := covering_lab_for_cell(cell)
		if lab_cell == NO_LAB_CELL:
			job["paused"] = true
			job["pause_reason"] = "Paused: no active, crewed Science Lab in range."
		else:
			job["lab_cell"] = lab_cell
			job["lab_id"] = int(buildings[lab_cell]["id"])
			job["paused"] = false
			job["pause_reason"] = ""


func advance_prospect_jobs(elapsed_days: float) -> bool:
	if elapsed_days <= 0.0 or prospect_jobs.is_empty():
		return false
	var job_cells: Array[Vector2i] = []
	for cell: Vector2i in prospect_jobs:
		job_cells.append(cell)
	job_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	var changed_any := false
	for cell in job_cells:
		if not prospect_jobs.has(cell):
			continue
		var job: Dictionary = prospect_jobs[cell]
		var lab_cell := covering_lab_for_cell(cell)
		if lab_cell == NO_LAB_CELL:
			if not bool(job.get("paused", false)):
				job["paused"] = true
				job["pause_reason"] = "Paused: no active, crewed Science Lab in range."
				changed_any = true
			continue
		job["lab_cell"] = lab_cell
		job["lab_id"] = int(buildings[lab_cell]["id"])
		job["paused"] = false
		job["pause_reason"] = ""
		var duration := maxf(0.1, float(job.get("duration", PROSPECT_DURATION_DAYS)))
		var next_progress := clampf(float(job.get("progress", 0.0)) + elapsed_days / duration, 0.0, 1.0)
		job["progress"] = next_progress
		changed_any = true
		if next_progress >= 1.0 - 0.000001:
			_complete_prospect_job(cell)
	return changed_any


func _complete_prospect_job(cell: Vector2i) -> void:
	prospect_jobs.erase(cell)
	surveyed[cell] = true
	var info := raw_subsurface_at(cell)
	var primary := str(info.get("primary_resource", "none"))
	var summary_parts: Array[String] = []
	if bool(info.get("ice", false)):
		summary_parts.append("Water Ice (%.0f%%)" % (float(info.get("ice_grade", 0.0)) * 100.0))
	if bool(info.get("has_helium3", false)):
		summary_parts.append("Helium-3 (%.1f ppb)" % float(info.get("helium3_ppb", 0.0)))
	if float(info.get("ilmenite_pct", 0.0)) >= 9.0:
		summary_parts.append("Ilmenite %.1f%%" % float(info.get("ilmenite_pct", 0.0)))
	var landmark := str(info.get("landmark", ""))
	if not landmark.is_empty():
		summary_parts.append("Landmark: %s" % landmark.replace("_", " "))
	if auto_flag_discoveries and primary != "none" and flag_at(cell).is_empty() and not buildings.has(cell):
		var style := SiteSurvey.flag_style(primary)
		_add_flag(cell, primary, str(style["label"]), true)
	if summary_parts.is_empty():
		report("Survey complete at (%d, %d): barren regolith (Ilmenite %.1f%%)." % [
			cell.x, cell.y, float(info.get("ilmenite_pct", 0.0))
		])
	else:
		report("Survey complete at (%d, %d): %s." % [cell.x, cell.y, ", ".join(summary_parts)])


func place_flag_error(cell: Vector2i, kind: String = SiteSurvey.FLAG_NOTE) -> String:
	if not is_inside(cell):
		return "Outside the surveyed site."
	if not SiteSurvey.is_valid_flag_kind(kind):
		return "Unknown survey flag type."
	if buildings.has(cell):
		return "Cannot plant a survey flag on an occupied module tile."
	if not flag_at(cell).is_empty():
		return "This tile already has an active survey flag."
	return ""


func _add_flag(cell: Vector2i, kind: String, label: String, auto_placed: bool) -> int:
	var id := next_flag_id
	next_flag_id += 1
	var clean_label := label.strip_edges()
	if clean_label.is_empty():
		clean_label = str(SiteSurvey.flag_style(kind)["label"])
	flags[id] = {
		"id": id,
		"cell": cell,
		"kind": kind,
		"label": clean_label,
		"auto_placed": auto_placed,
		"stowed": false,
	}
	return id


func place_flag(cell: Vector2i, kind: String = SiteSurvey.FLAG_NOTE,
		label: String = "", auto_placed: bool = false) -> int:
	var error := place_flag_error(cell, kind)
	if not error.is_empty():
		report(error)
		return -1
	var id := _add_flag(cell, kind, label, auto_placed)
	report("Survey flag #%d (%s) planted at (%d, %d)." % [
		id, str(flags[id]["label"]), cell.x, cell.y
	])
	changed.emit()
	return id


func remove_flag(flag_id: int) -> bool:
	if not flags.has(flag_id):
		return false
	flags.erase(flag_id)
	report("Survey flag #%d removed." % flag_id)
	changed.emit()
	return true


func remove_flag_at(cell: Vector2i) -> bool:
	var existing := flag_at(cell)
	if existing.is_empty():
		return false
	return remove_flag(int(existing["id"]))


func flag_at(cell: Vector2i, include_stowed: bool = false) -> Dictionary:
	var ids: Array = flags.keys()
	ids.sort()
	for id: int in ids:
		var entry: Dictionary = flags[id]
		if entry["cell"] == cell and (include_stowed or not bool(entry.get("stowed", false))):
			return entry
	return {}


func active_flags() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var ids: Array = flags.keys()
	ids.sort()
	for id: int in ids:
		var entry: Dictionary = flags[id]
		if not bool(entry.get("stowed", false)):
			result.append(entry)
	return result


func _stow_flags_at(cell: Vector2i) -> bool:
	var stowed_any := false
	for id: int in flags:
		var entry: Dictionary = flags[id]
		if entry["cell"] == cell and not bool(entry.get("stowed", false)):
			entry["stowed"] = true
			stowed_any = true
	return stowed_any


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
	if is_steep_slope(cell):
		var slope := float(terrain_at(cell).get("slope_deg", SiteSurvey.MAX_BUILDABLE_SLOPE_DEG))
		return "Slope is too steep (%.1f deg; max buildable %.0f deg)." % [
			slope, SiteSurvey.MAX_BUILDABLE_SLOPE_DEG
		]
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
	if canonical == "solar" and is_sheltered(cell):
		return "Solar arrays cannot operate inside a sheltered lava tube."
	var def := BuildingCatalog.definition(canonical)
	if bool(def.get("requires_survey", false)) and not is_surveyed(cell):
		return "Unsurveyed tile: prospect within Science Lab range before extracting."
	if canonical == "ice":
		if not has_ice(cell):
			return "Ice extractors require a surveyed water-ice deposit."
		if is_ice_exhausted(cell):
			return "This water-ice deposit is exhausted."
	if canonical == "mine" and is_ore_exhausted(cell):
		return "This mineral deposit is exhausted."
	if credits < float(def["cost"]):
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
	_stow_flags_at(cell)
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
	if is_steep_slope(cell):
		var slope := float(terrain_at(cell).get("slope_deg", SiteSurvey.MAX_BUILDABLE_SLOPE_DEG))
		return "Slope is too steep (%.1f deg; max buildable %.0f deg)." % [
			slope, SiteSurvey.MAX_BUILDABLE_SLOPE_DEG
		]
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
		_stow_flags_at(cell)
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
	var profile := site_profile()
	var solar_base_scale := float(profile.get("solar_base_scale", 1.0))
	var shelter_heat_scale := float(profile.get("shelter_heat_scale", 0.65))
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
		var out_scale: Dictionary = {}
		var dem_scale: Dictionary = {}
		if kind == "solar":
			out_scale["power"] = sunlight_factor_at(cell) * solar_base_scale
		elif kind == "ice" and is_ice_exhausted(cell):
			out_scale["water"] = 0.0
		if is_sheltered(cell):
			dem_scale["heat"] = shelter_heat_scale
		if not out_scale.is_empty():
			node["output_scale"] = out_scale
		if not dem_scale.is_empty():
			node["demand_scale"] = dem_scale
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
	_refresh_prospect_jobs_status()
	_refresh_storage_states(layer_graph, layer_results)


func _refresh_storage_states(layer_graph: Dictionary, layer_results: Dictionary) -> void:
	for cell: Vector2i in buildings:
		var b: Dictionary = buildings[cell]
		var kind := str(b["kind"])
		var layer := BuildingCatalog.storage_layer(kind)
		var cap := BuildingCatalog.storage_capacity(kind, layer)
		b["storage_layer"] = layer
		b["storage_capacity"] = cap
		if layer.is_empty() or cap <= UtilityNetwork.EPSILON:
			b["storage_fill"] = 0.0
			b["storage_flow"] = 0
			continue
		var stored_dict: Variant = b.get("stored", {})
		var cur := 0.0
		if stored_dict is Dictionary:
			cur = clampf(float((stored_dict as Dictionary).get(layer, 0.0)), 0.0, cap)
		b["storage_fill"] = cur / cap
		var flow := 0
		if is_building_operational(b) and not bool(b.get("isolated", false)) and bool(b.get("active", false)):
			var cell_to_comp: Dictionary = layer_graph[layer]["cell_to_component"]
			if cell_to_comp.has(cell):
				var comp_id := int(cell_to_comp[cell])
				var comp_eval: Dictionary = layer_results[layer][comp_id]
				var discharge := float(comp_eval.get("discharge_used", 0.0))
				var charge := float(comp_eval.get("charge_planned", 0.0))
				if discharge > UtilityNetwork.EPSILON and cur > UtilityNetwork.EPSILON:
					flow = -1
				elif charge > UtilityNetwork.EPSILON and cur < cap - UtilityNetwork.EPSILON:
					flow = 1
		b["storage_flow"] = flow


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
		elif str(building["kind"]) == "ice" and is_ice_exhausted(cell):
			building["active"] = false
			building["status_reason"] = "Water-ice deposit exhausted"
		elif str(building["kind"]) == "mine" and is_ore_exhausted(cell):
			building["active"] = false
			building["status_reason"] = "Mineral deposit exhausted"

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
	var excess_heat := maxf(0.0, float(supply["heat"]) - float(demand["heat"]))
	var heat_rejection_capacity := 0.0
	var active_radiators: Array[Vector2i] = []
	for cell in cells:
		var building: Dictionary = buildings[cell]
		if str(building["kind"]) != "radiator":
			continue
		building["heat_rejected"] = 0.0
		building["heat_load"] = 0.0
		if bool(building.get("active", false)) and is_building_operational(building) and not bool(building.get("isolated", false)):
			var cap := float(BuildingCatalog.definition("radiator").get("heat_rejection", 0.0))
			if cap > UtilityNetwork.EPSILON:
				heat_rejection_capacity += cap
				active_radiators.append(cell)
	var total_heat_rejected := minf(excess_heat, heat_rejection_capacity)
	var shared_heat_load := clampf(total_heat_rejected / heat_rejection_capacity, 0.0, 1.0) if heat_rejection_capacity > UtilityNetwork.EPSILON else 0.0
	for cell in active_radiators:
		var building: Dictionary = buildings[cell]
		var cap := float(BuildingCatalog.definition("radiator").get("heat_rejection", 0.0))
		building["heat_load"] = shared_heat_load
		building["heat_rejected"] = cap * shared_heat_load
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
		"excess_heat": excess_heat,
		"heat_rejection_capacity": heat_rejection_capacity,
		"heat_rejected": total_heat_rejected,
	}


func advance(elapsed_days: float) -> void:
	if elapsed_days <= 0.0:
		return
	var delivery_changed := advance_deliveries(elapsed_days)
	var prospect_changed := advance_prospect_jobs(elapsed_days)
	day_accumulator += elapsed_days
	var ticked := false
	while day_accumulator >= 1.0 - 0.000001:
		day_accumulator = maxf(0.0, day_accumulator - 1.0)
		_tick_day()
		ticked = true
	if (delivery_changed or prospect_changed) and not ticked:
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
	advance_prospect_jobs(1.0)
	_tick_day()


func _tick_day() -> void:
	day += 1
	recalculate()
	if UtilityNetwork.apply_storage_step(buildings, last_network_evaluation, 1.0, BuildingCatalog.DATA):
		recalculate()
	var upkeep := 0.0
	var crew_safe := crew > 0 and safe_crew == crew
	var needs_recalc := false
	for cell: Vector2i in buildings:
		var building: Dictionary = buildings[cell]
		var kind: String = building["kind"]
		upkeep += float(BuildingCatalog.definition(kind)["upkeep"])
		if building["active"]:
			if kind == "ice" and not is_ice_exhausted(cell):
				var ice_draw := float(BuildingCatalog.definition("ice").get("water", 4.0))
				if not deposit_depletion.has(cell):
					deposit_depletion[cell] = {"ice": 0.0, "ore": 0.0}
				var max_ice := float(subsurface.get(cell, {}).get("ice_reserve_max", 0.0))
				var new_ice := minf(max_ice, float(deposit_depletion[cell]["ice"]) + ice_draw)
				deposit_depletion[cell]["ice"] = new_ice
				if max_ice > UtilityNetwork.EPSILON and new_ice + UtilityNetwork.EPSILON >= max_ice:
					needs_recalc = true
					report("Water-ice deposit exhausted at (%d, %d)." % [cell.x, cell.y])
			elif crew_safe:
				if kind == "lab":
					science += 1.0
				elif kind == "mine" and not is_ore_exhausted(cell):
					exports += 2.0
					credits += 24.0
					if not deposit_depletion.has(cell):
						deposit_depletion[cell] = {"ice": 0.0, "ore": 0.0}
					var max_ore := float(subsurface.get(cell, {}).get("ore_reserve_max", 0.0))
					var new_ore := minf(max_ore, float(deposit_depletion[cell]["ore"]) + 2.0)
					deposit_depletion[cell]["ore"] = new_ore
					if max_ore > UtilityNetwork.EPSILON and new_ore + UtilityNetwork.EPSILON >= max_ore:
						needs_recalc = true
						report("Mineral deposit exhausted at (%d, %d)." % [cell.x, cell.y])
	credits -= upkeep
	morale = clampf(morale + (0.5 if crew_safe else -3.0), 0.0, 100.0)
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
		"sheltered_cells": sheltered_cells_map(),
		"radiation_multiplier": float(site_profile().get("radiation_multiplier", 1.0)),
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
	if (day - 1) % cycle_days() == 0:
		var grant := 300.0 + minf(science * 2.0, 300.0)
		credits += grant
		report("Funding board awarded %.0f credits for this cycle." % grant)
	elif (day - 1) % cycle_days() == daylight_days():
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
	var surveyed_cells: Array[Vector2i] = []
	for cell: Vector2i in surveyed:
		surveyed_cells.append(cell)
	surveyed_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	var surveyed_list: Array = []
	for cell in surveyed_cells:
		surveyed_list.append([cell.x, cell.y])
	var job_cells: Array[Vector2i] = []
	for cell: Vector2i in prospect_jobs:
		job_cells.append(cell)
	job_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	var prospect_job_list: Array = []
	for cell in job_cells:
		var job: Dictionary = prospect_jobs[cell]
		var lab_cell: Vector2i = job.get("lab_cell", NO_LAB_CELL)
		prospect_job_list.append({
			"cell": [cell.x, cell.y],
			"lab_id": int(job.get("lab_id", -1)),
			"lab_cell": [lab_cell.x, lab_cell.y],
			"progress": float(job.get("progress", 0.0)),
			"duration": float(job.get("duration", PROSPECT_DURATION_DAYS)),
			"paused": bool(job.get("paused", false)),
			"pause_reason": str(job.get("pause_reason", "")),
		})
	var flag_list: Array = []
	var flag_ids: Array = flags.keys()
	flag_ids.sort()
	for fid: int in flag_ids:
		var f: Dictionary = flags[fid]
		var fcell: Vector2i = f["cell"]
		flag_list.append({
			"id": int(f["id"]),
			"cell": [fcell.x, fcell.y],
			"kind": str(f.get("kind", SiteSurvey.FLAG_NOTE)),
			"label": str(f.get("label", "")),
			"auto_placed": bool(f.get("auto_placed", false)),
			"stowed": bool(f.get("stowed", false)),
		})
	var dep_cells: Array[Vector2i] = []
	for cell: Vector2i in deposit_depletion:
		dep_cells.append(cell)
	dep_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	var depletion_list: Array = []
	for cell in dep_cells:
		var entry: Dictionary = deposit_depletion[cell]
		depletion_list.append({
			"cell": [cell.x, cell.y],
			"ice": float(entry.get("ice", 0.0)),
			"ore": float(entry.get("ore", 0.0)),
		})
	return {
		"version": SAVE_SCHEMA_VERSION,
		"colony_id": colony_id,
		"site_seed": site_seed,
		"site_id": site_id,
		"deposit_depletion": depletion_list,
		"rng": {
			"seed": str(rng.seed),
			"state": str(rng.state),
		},
		"time": {
			"day": day,
			"day_accumulator": day_accumulator,
		},
		"resources": {
			"supplies": supplies,
			"science": science,
			"exports": exports,
			"storage": utility_storage.duplicate(true),
		},
		"economy": {
			"credits": credits,
			"deliveries_completed": deliveries_completed,
		},
		"crew": {
			"morale": morale,
			"health": crew_health,
			"roles": crew_roles.duplicate(true),
		},
		"research": {
			"unlocked": research_unlocked.duplicate(),
			"active": research_active,
			"progress": research_progress,
		},
		"scenario": {
			"id": scenario_id,
			"charter_complete": charter_complete,
			"flags": scenario_flags.duplicate(true),
			"last_report": last_report,
		},
		"next_id": next_id,
		"reserve_policy": reserve_policy,
		"reserve_floor": reserve_floor,
		"survey_seed": survey_seed,
		"surveyed": surveyed_list,
		"prospect_jobs": prospect_job_list,
		"flags": flag_list,
		"next_flag_id": next_flag_id,
		"auto_flag_discoveries": auto_flag_discoveries,
		"prospect_radius_bonus": prospect_radius_bonus,
		"graded": graded_list,
		"buildings": building_list,
		"power_lines": power_line_list,
		"deliveries": delivery_list,
		"hazards": hazards.export_state(),
	}


func import_state(state: Dictionary) -> bool:
	return bool(import_state_detailed(state)["ok"])


func import_state_detailed(raw_state: Variant) -> Dictionary:
	# Validate and migrate completely before mutating live simulation state.
	var validated := SaveSchema.migrate_and_validate(raw_state, blocked)
	if not validated["ok"]:
		return validated
	var state: Dictionary = validated["state"]
	var rng_sec: Dictionary = state["rng"]
	var time_sec: Dictionary = state["time"]
	var res_sec: Dictionary = state["resources"]
	var econ_sec: Dictionary = state["economy"]
	var crew_sec: Dictionary = state["crew"]
	var resch_sec: Dictionary = state["research"]
	var scen_sec: Dictionary = state["scenario"]

	var new_rng := RandomNumberGenerator.new()
	new_rng.seed = str(rng_sec["seed"]).to_int()
	new_rng.state = str(rng_sec["state"]).to_int()

	colony_id = str(state["colony_id"])
	site_seed = int(state["site_seed"])
	site_id = SiteSurvey.canonical_site_id(str(state.get("site_id", SiteSurvey.DEFAULT_SITE_ID)))
	rng = new_rng
	buildings.clear()
	power_lines.clear()
	graded.clear()
	deliveries.clear()
	prospect_jobs.clear()
	flags.clear()
	deposit_depletion.clear()
	survey_seed = int(state.get("survey_seed", SiteSurvey.DEFAULT_SURVEY_SEED))
	subsurface = SiteSurvey.generate_subsurface_map(MAP_RADIUS, survey_seed, site_id)
	for raw_dep: Dictionary in state.get("deposit_depletion", []):
		var raw_dcell: Array = raw_dep["cell"]
		var dcell := Vector2i(int(raw_dcell[0]), int(raw_dcell[1]))
		if is_inside(dcell):
			deposit_depletion[dcell] = {
				"ice": maxf(0.0, float(raw_dep.get("ice", 0.0))),
				"ore": maxf(0.0, float(raw_dep.get("ore", 0.0))),
			}
	surveyed.clear()
	if state.has("surveyed") and state["surveyed"] is Array:
		for raw_sc: Array in state["surveyed"]:
			var sc := Vector2i(int(raw_sc[0]), int(raw_sc[1]))
			if is_inside(sc):
				surveyed[sc] = true
	else:
		surveyed = SiteSurvey.starter_surveyed_cells(MAP_RADIUS)
	next_flag_id = maxi(1, int(state.get("next_flag_id", 1)))
	auto_flag_discoveries = bool(state.get("auto_flag_discoveries", true))
	prospect_radius_bonus = maxi(0, int(state.get("prospect_radius_bonus", 0)))
	day = int(time_sec["day"])
	day_accumulator = float(time_sec["day_accumulator"])
	supplies = float(res_sec["supplies"])
	science = float(res_sec["science"])
	exports = float(res_sec["exports"])
	utility_storage = (res_sec["storage"] as Dictionary).duplicate(true)
	credits = float(econ_sec["credits"])
	deliveries_completed = int(econ_sec["deliveries_completed"])
	morale = float(crew_sec["morale"])
	crew_health = float(crew_sec["health"])
	crew_roles = (crew_sec["roles"] as Dictionary).duplicate(true)
	research_unlocked.clear()
	for tech: String in resch_sec["unlocked"]:
		research_unlocked.append(tech)
	research_active = str(resch_sec["active"])
	research_progress = float(resch_sec["progress"])
	scenario_id = str(scen_sec["id"])
	charter_complete = bool(scen_sec["charter_complete"])
	scenario_flags = (scen_sec["flags"] as Dictionary).duplicate(true)
	last_report = str(scen_sec["last_report"])
	next_id = int(state["next_id"])
	var raw_policy := str(state.get("reserve_policy", UtilityNetwork.RESERVE_POLICY_PROTECT_ESSENTIAL))
	reserve_policy = (
		raw_policy if raw_policy in UtilityNetwork.VALID_RESERVE_POLICIES
		else UtilityNetwork.RESERVE_POLICY_PROTECT_ESSENTIAL
	)
	reserve_floor = clampf(float(state.get("reserve_floor", 0.25)), 0.0, 1.0)

	for raw_cell: Array in state["graded"]:
		graded[Vector2i(int(raw_cell[0]), int(raw_cell[1]))] = true
	for raw_b: Dictionary in state["buildings"]:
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
			"storage_layer": BuildingCatalog.storage_layer(kind),
			"storage_capacity": BuildingCatalog.storage_capacity(kind),
			"storage_fill": 0.0,
			"storage_flow": 0,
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
	# Restore prospecting scan jobs (skipping already-surveyed or out-of-bounds targets).
	for raw_job: Dictionary in state.get("prospect_jobs", []):
		if not (raw_job.get("cell") is Array):
			continue
		var raw_jcell: Array = raw_job["cell"]
		var jcell := Vector2i(int(raw_jcell[0]), int(raw_jcell[1]))
		if not is_inside(jcell) or surveyed.has(jcell):
			continue
		var lab_cell := NO_LAB_CELL
		if raw_job.get("lab_cell") is Array:
			var raw_lc: Array = raw_job["lab_cell"]
			lab_cell = Vector2i(int(raw_lc[0]), int(raw_lc[1]))
		prospect_jobs[jcell] = {
			"cell": jcell,
			"lab_id": int(raw_job.get("lab_id", -1)),
			"lab_cell": lab_cell,
			"progress": clampf(float(raw_job.get("progress", 0.0)), 0.0, 1.0),
			"duration": maxf(0.1, float(raw_job.get("duration", PROSPECT_DURATION_DAYS))),
			"paused": bool(raw_job.get("paused", false)),
			"pause_reason": str(raw_job.get("pause_reason", "")),
		}
	# Restore persistent survey flags.
	for raw_flag: Dictionary in state.get("flags", []):
		if not (raw_flag.get("cell") is Array):
			continue
		var raw_fcell: Array = raw_flag["cell"]
		var fcell := Vector2i(int(raw_fcell[0]), int(raw_fcell[1]))
		if not is_inside(fcell):
			continue
		var fid := int(raw_flag.get("id", next_flag_id))
		var fkind := str(raw_flag.get("kind", SiteSurvey.FLAG_NOTE))
		if not SiteSurvey.is_valid_flag_kind(fkind):
			fkind = SiteSurvey.FLAG_NOTE
		var flabel := str(raw_flag.get("label", "")).strip_edges()
		if flabel.is_empty():
			flabel = str(SiteSurvey.flag_style(fkind)["label"])
		flags[fid] = {
			"id": fid,
			"cell": fcell,
			"kind": fkind,
			"label": flabel,
			"auto_placed": bool(raw_flag.get("auto_placed", false)),
			"stowed": bool(raw_flag.get("stowed", false)),
		}
		next_flag_id = maxi(next_flag_id, fid + 1)
	recalculate()
	changed.emit()
	return {
		"ok": true,
		"error_code": "",
		"error": "",
		"migrated_from": int(validated["migrated_from"]),
	}

