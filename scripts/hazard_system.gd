class_name HazardSystem
extends RefCounted

## Deterministic, seeded lunar hazard forecasting, defensive mitigation,
## reactor thermal-runaway tracking, and repair-cost calculations.
## Pure simulation state: no scene-tree or UI dependencies.

const SEVERITY_OFF := "off"
const SEVERITY_LOW := "low"
const SEVERITY_STANDARD := "standard"
const SEVERITY_HIGH := "high"
const VALID_SEVERITIES: Array[String] = [
	SEVERITY_OFF, SEVERITY_LOW, SEVERITY_STANDARD, SEVERITY_HIGH
]

const HAZARD_SOLAR_FLARE := "solar_flare"
const HAZARD_METEOROID_IMPACT := "meteoroid_impact"
const HAZARD_DUST_ABRASION := "dust_abrasion"
const HAZARD_EQUIPMENT_FAILURE := "equipment_failure"
const HAZARD_THERMAL_RUNAWAY := "thermal_runaway"
const VALID_HAZARD_KINDS: Array[String] = [
	HAZARD_SOLAR_FLARE,
	HAZARD_METEOROID_IMPACT,
	HAZARD_DUST_ABRASION,
	HAZARD_EQUIPMENT_FAILURE,
	HAZARD_THERMAL_RUNAWAY,
]

const PHASE_FORECAST := "forecast"
const PHASE_ACTIVE := "active"
const PHASE_RESOLVED := "resolved"

const THERMAL_NOMINAL := "nominal"
const THERMAL_ELEVATED := "elevated"
const THERMAL_CRITICAL := "critical"
const THERMAL_MELTDOWN := "meltdown"

const DEFAULT_SEED := 19690720
const NO_TARGET_CELL := Vector2i(999999, 999999)

const BASE_SOLAR_FLARE_WARNING := 3
const OBSERVATORY_WARNING_BONUS := 2
const BASE_METEOROID_WARNING := 2
const BASE_DUST_WARNING := 2
const BASE_EQUIPMENT_WARNING := 1

const CRATER_BLAST_REDUCTION := 0.6
const REPAIR_COST_RATIO := 0.25
const MIN_REPAIR_COST := 20.0
const SERVICE_COST := 15.0
const REINFORCE_COST := 25.0
const MAX_HISTORY := 20

const EXTERIOR_WEAR_KINDS: Array[String] = ["solar", "ice", "mine"]

var severity: String = SEVERITY_OFF
var destructive_enabled: bool = false
var rng_seed: int = DEFAULT_SEED
var next_hazard_id: int = 1
var cooldown_days: int = 4
var solar_shelter_active: bool = false
var active_hazards: Array[Dictionary] = []
var hazard_history: Array[Dictionary] = []
var reinforced_cells: Dictionary = {}
var dust_wear: Dictionary = {}
var reactor_temp: Dictionary = {}
var last_events: Array[Dictionary] = []

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	reset()


func reset(
		new_seed: int = DEFAULT_SEED,
		new_severity: String = SEVERITY_OFF,
		allow_destructive: bool = false
) -> void:
	rng_seed = new_seed
	_rng = RandomNumberGenerator.new()
	_rng.seed = rng_seed
	severity = new_severity if new_severity in VALID_SEVERITIES else SEVERITY_OFF
	destructive_enabled = allow_destructive
	next_hazard_id = 1
	cooldown_days = _severity_cooldown(severity)
	solar_shelter_active = false
	active_hazards.clear()
	hazard_history.clear()
	reinforced_cells.clear()
	dust_wear.clear()
	reactor_temp.clear()
	last_events.clear()


func set_severity(new_severity: String) -> bool:
	if not (new_severity in VALID_SEVERITIES):
		return false
	severity = new_severity
	if severity == SEVERITY_OFF:
		cooldown_days = 0
	elif cooldown_days <= 0:
		cooldown_days = _severity_cooldown(severity)
	return true


func set_destructive_enabled(enabled: bool) -> void:
	destructive_enabled = enabled


func set_solar_shelter(active: bool) -> void:
	solar_shelter_active = active


func reinforce_cell(cell: Vector2i, duration_days: int = 4) -> void:
	reinforced_cells[cell] = maxi(int(reinforced_cells.get(cell, 0)), maxi(1, duration_days))


func is_cell_reinforced(cell: Vector2i) -> bool:
	return int(reinforced_cells.get(cell, 0)) > 0


func get_dust_wear(cell: Vector2i) -> float:
	return clampf(float(dust_wear.get(cell, 0.0)), 0.0, 1.0)


func get_reactor_temp(cell: Vector2i) -> float:
	return clampf(float(reactor_temp.get(cell, 20.0)), 0.0, 100.0)


func get_reactor_stage(cell: Vector2i) -> String:
	return thermal_stage_for_temp(get_reactor_temp(cell))


static func thermal_stage_for_temp(temp: float) -> String:
	if temp >= 100.0:
		return THERMAL_MELTDOWN
	if temp >= 70.0:
		return THERMAL_CRITICAL
	if temp >= 40.0:
		return THERMAL_ELEVATED
	return THERMAL_NOMINAL


## Returns true if cell is inside or directly rimmed by a natural crater landmark,
## which provides ~60% blast/radiation spread containment for fission reactors.
static func is_crater_sited(cell: Vector2i, blocked: Dictionary) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			if str(blocked.get(cell + Vector2i(dx, dy), "")) == "crater":
				return true
	return false


static func repair_estimate(kind: String, catalog: Dictionary) -> Dictionary:
	var def: Dictionary = catalog.get(kind, {})
	var base_cost := float(def.get("cost", 80.0))
	var repair_credits := maxf(MIN_REPAIR_COST, snappedf(base_cost * REPAIR_COST_RATIO, 5.0))
	var repair_days := 2 if base_cost < 300.0 else 3
	return {
		"credits": repair_credits,
		"days": repair_days,
	}


func service_cell(cell: Vector2i) -> Dictionary:
	var cleared_wear := get_dust_wear(cell)
	dust_wear.erase(cell)
	var cooled := 0.0
	if reactor_temp.has(cell):
		var before := float(reactor_temp[cell])
		var after := maxf(20.0, before - 25.0)
		reactor_temp[cell] = after
		cooled = before - after
	var averted_ids: Array[int] = []
	var remaining: Array[Dictionary] = []
	for h: Dictionary in active_hazards:
		if (
			str(h.get("kind", "")) == HAZARD_EQUIPMENT_FAILURE
			and str(h.get("phase", "")) == PHASE_FORECAST
			and _dict_cell(h) == cell
		):
			h["phase"] = PHASE_RESOLVED
			h["outcome"] = "averted_by_maintenance"
			averted_ids.append(int(h["id"]))
			_record_history(h)
		else:
			remaining.append(h)
	active_hazards = remaining
	return {
		"cleared_wear": cleared_wear,
		"cooled": cooled,
		"averted_hazard_ids": averted_ids,
	}


func scram_reactor(cell: Vector2i) -> Dictionary:
	var before := get_reactor_temp(cell)
	reactor_temp[cell] = maxf(20.0, before - 45.0)
	var resolved_ids: Array[int] = []
	var remaining: Array[Dictionary] = []
	for h: Dictionary in active_hazards:
		if (
			str(h.get("kind", "")) == HAZARD_THERMAL_RUNAWAY
			and _dict_cell(h) == cell
		):
			h["phase"] = PHASE_RESOLVED
			h["outcome"] = "averted_by_scram"
			resolved_ids.append(int(h["id"]))
			_record_history(h)
		else:
			remaining.append(h)
	active_hazards = remaining
	return {
		"temp_before": before,
		"temp_after": float(reactor_temp[cell]),
		"resolved_hazard_ids": resolved_ids,
	}


func on_building_removed(cell: Vector2i) -> void:
	reinforced_cells.erase(cell)
	dust_wear.erase(cell)
	reactor_temp.erase(cell)
	var remaining: Array[Dictionary] = []
	for h: Dictionary in active_hazards:
		if _dict_cell(h) == cell:
			h["phase"] = PHASE_RESOLVED
			h["outcome"] = "target_removed"
			_record_history(h)
		else:
			remaining.append(h)
	active_hazards = remaining


func forecasts() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for h: Dictionary in active_hazards:
		if str(h.get("phase", "")) == PHASE_FORECAST:
			result.append(h.duplicate(true))
	return result


func ongoing_hazards() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for h: Dictionary in active_hazards:
		if str(h.get("phase", "")) == PHASE_ACTIVE:
			result.append(h.duplicate(true))
	return result


func schedule_hazard(
		kind: String,
		day: int,
		target_cell: Vector2i = NO_TARGET_CELL,
		warning_days: int = -1,
		duration_days: int = -1,
		has_observatory: bool = false
) -> Dictionary:
	if not (kind in VALID_HAZARD_KINDS):
		return {}
	var warn := warning_days if warning_days >= 0 else _default_warning_days(kind, has_observatory)
	var dur := duration_days if duration_days >= 1 else _default_duration_days(kind)
	var entry := {
		"id": next_hazard_id,
		"kind": kind,
		"phase": PHASE_FORECAST if warn > 0 else PHASE_ACTIVE,
		"created_day": day,
		"warning_remaining": warn,
		"duration_remaining": dur,
		"target_cell": [target_cell.x, target_cell.y] if target_cell != NO_TARGET_CELL else [],
		"cause": _default_cause_text(kind),
		"mitigation": _default_mitigation_text(kind),
		"outcome": "",
	}
	next_hazard_id += 1
	active_hazards.append(entry)
	return entry.duplicate(true)


## Advances hazard forecasts, active hazard effects, reactor core temperatures,
## and seeded hazard generation for one simulation day.
func step_day(context: Dictionary) -> Dictionary:
	last_events.clear()
	var result := {
		"damaged_cells": [] as Array[Dictionary],
		"morale_delta": 0.0,
		"reports": [] as Array[String],
		"events": [] as Array[Dictionary],
	}
	if severity == SEVERITY_OFF:
		return result

	var day := int(context.get("day", 1))
	var buildings: Dictionary = context.get("buildings", {})
	var blocked: Dictionary = context.get("blocked", {})
	var sheltered_cells: Dictionary = context.get("sheltered_cells", {})
	var radiation_multiplier := maxf(0.1, float(context.get("radiation_multiplier", 1.0)))
	var crew := int(context.get("crew", 0))
	var safe_crew := int(context.get("safe_crew", 0))
	var has_observatory := _has_early_warning_facility(buildings)

	# 1. Tick reinforcement durations.
	var expired_reinforcements: Array[Vector2i] = []
	for cell: Vector2i in reinforced_cells:
		var left := int(reinforced_cells[cell]) - 1
		if left <= 0:
			expired_reinforcements.append(cell)
		else:
			reinforced_cells[cell] = left
	for cell: Vector2i in expired_reinforcements:
		reinforced_cells.erase(cell)

	# 2. Update reactor thermal runaway tracking.
	_step_reactors(day, buildings, blocked, result)

	# 3. Advance existing forecasts and active hazards.
	var next_active: Array[Dictionary] = []
	for h: Dictionary in active_hazards:
		var phase := str(h.get("phase", PHASE_FORECAST))
		if phase == PHASE_FORECAST:
			var warn := int(h.get("warning_remaining", 0)) - 1
			h["warning_remaining"] = maxi(0, warn)
			if warn <= 0:
				h["phase"] = PHASE_ACTIVE
				_on_hazard_activated(
					h, day, buildings, blocked, sheltered_cells,
					radiation_multiplier, crew, safe_crew, result
				)
			if str(h.get("phase", "")) != PHASE_RESOLVED:
				next_active.append(h)
		elif phase == PHASE_ACTIVE:
			_apply_active_hazard_tick(
				h, day, buildings, blocked, sheltered_cells,
				radiation_multiplier, crew, safe_crew, result
			)
			var dur := int(h.get("duration_remaining", 1)) - 1
			h["duration_remaining"] = maxi(0, dur)
			if dur <= 0:
				h["phase"] = PHASE_RESOLVED
				if str(h.get("outcome", "")).is_empty():
					h["outcome"] = "completed"
				_record_history(h)
				_push_event(result, "resolved", h)
			else:
				next_active.append(h)
	active_hazards = next_active

	# 4. Roll for a new forecastable hazard if cooldown elapsed and no duplicate storm is active.
	cooldown_days = maxi(0, cooldown_days - 1)
	if cooldown_days == 0 and active_hazards.size() < _max_concurrent_hazards():
		_roll_next_hazard(day, buildings, has_observatory, result)

	last_events = (result["events"] as Array[Dictionary]).duplicate(true)
	return result


func _step_reactors(
		day: int,
		buildings: Dictionary,
		blocked: Dictionary,
		result: Dictionary
) -> void:
	var sorted_cells := _sorted_cells(buildings)
	for cell: Vector2i in sorted_cells:
		var b: Dictionary = buildings[cell]
		if str(b.get("kind", "")) != "reactor":
			continue
		var temp := get_reactor_temp(cell)
		var isolated := bool(b.get("isolated", false))
		var operational := (
			float(b.get("build_progress", 1.0)) >= 1.0
			and str(b.get("condition", "operational")) == "operational"
		)
		var active := bool(b.get("active", false))
		var has_cooling := _reactor_has_cooling(cell, buildings)
		if isolated or not operational or not active:
			temp = maxf(20.0, temp - 15.0)
		elif has_cooling:
			temp = maxf(20.0, temp - 8.0)
		else:
			var heat_gain := 18.0 * _severity_multiplier()
			temp = minf(100.0, temp + heat_gain)
		reactor_temp[cell] = temp
		var stage := thermal_stage_for_temp(temp)
		if stage == THERMAL_CRITICAL and not _has_hazard_for_cell(HAZARD_THERMAL_RUNAWAY, cell):
			var h := schedule_hazard(HAZARD_THERMAL_RUNAWAY, day, cell, 1, 1, false)
			result["reports"].append(
				"Reactor core critical at (%d, %d): SCRAM or restore cooling immediately." % [cell.x, cell.y]
			)
			_push_event(result, "forecast", h)
		elif stage == THERMAL_MELTDOWN:
			if destructive_enabled:
				var crater_sited := is_crater_sited(cell, blocked)
				_damage_cell(
					result,
					cell,
					"Reactor thermal meltdown",
					0,
					HAZARD_THERMAL_RUNAWAY
				)
				var blast_radius := 1 if crater_sited else 2
				for other_cell: Vector2i in sorted_cells:
					if other_cell == cell:
						continue
					var dist := absi(other_cell.x - cell.x) + absi(other_cell.y - cell.y)
					if dist <= blast_radius:
						if crater_sited and dist > 1:
							continue
						# Crater-sited reactors cut blast spread by 60%: only immediate orthogonal
						# neighbors can be affected and with reduced blast severity.
						if crater_sited and _rng.randf() < CRATER_BLAST_REDUCTION:
							continue
						_damage_cell(
							result,
							other_cell,
							"Damaged by reactor meltdown blast",
							0,
							HAZARD_THERMAL_RUNAWAY
						)
				reactor_temp[cell] = 20.0
				result["morale_delta"] = float(result["morale_delta"]) - (4.0 if crater_sited else 10.0)
				result["reports"].append(
					"Reactor meltdown at (%d, %d)%s." % [
						cell.x,
						cell.y,
						" (crater bowl contained spread by 60%)" if crater_sited else ""
					]
				)
			else:
				reactor_temp[cell] = 95.0
				result["reports"].append(
					"Reactor thermal runaway threshold at (%d, %d); destructive meltdowns disabled." % [
						cell.x, cell.y
					]
				)


func _on_hazard_activated(
		h: Dictionary,
		day: int,
		buildings: Dictionary,
		blocked: Dictionary,
		sheltered_cells: Dictionary,
		radiation_multiplier: float,
		crew: int,
		safe_crew: int,
		result: Dictionary
) -> void:
	_push_event(result, "activated", h)
	var kind := str(h.get("kind", ""))
	if kind == HAZARD_METEOROID_IMPACT:
		var target := _dict_cell(h)
		if target != NO_TARGET_CELL and buildings.has(target):
			if sheltered_cells.has(target):
				h["outcome"] = "mitigated_by_shelter"
				result["reports"].append(
					"Lava-tube rock canopy deflected meteoroid impact at (%d, %d)." % [target.x, target.y]
				)
			elif is_cell_reinforced(target):
				h["outcome"] = "mitigated_by_reinforcement"
				result["reports"].append(
					"Reinforced plating deflected meteoroid impact at (%d, %d)." % [target.x, target.y]
				)
			elif destructive_enabled:
				h["outcome"] = "damaged_structure"
				_damage_cell(
					result,
					target,
					"Damaged by meteoroid impact",
					int(h["id"]),
					HAZARD_METEOROID_IMPACT
				)
				result["reports"].append(
					"Meteoroid impact damaged module at (%d, %d). Repair or isolate to prevent cascades." % [
						target.x, target.y
					]
				)
			else:
				h["outcome"] = "non_destructive_glancing"
				result["reports"].append(
					"Meteoroid near-miss at (%d, %d); destructive hazards disabled." % [target.x, target.y]
				)
		else:
			h["outcome"] = "no_target"
		h["phase"] = PHASE_RESOLVED
		_record_history(h)
		_push_event(result, "resolved", h)
	elif kind == HAZARD_EQUIPMENT_FAILURE:
		var target := _dict_cell(h)
		if target != NO_TARGET_CELL and buildings.has(target):
			if destructive_enabled:
				h["outcome"] = "equipment_fault"
				_damage_cell(
					result,
					target,
					"Equipment failure",
					int(h["id"]),
					HAZARD_EQUIPMENT_FAILURE
				)
				result["reports"].append(
					"Equipment failure took module offline at (%d, %d). Start repairs to restore." % [
						target.x, target.y
					]
				)
			else:
				h["outcome"] = "non_destructive_warning"
				result["reports"].append(
					"Telemetry fault logged at (%d, %d); destructive hazards disabled." % [target.x, target.y]
				)
		else:
			h["outcome"] = "no_target"
		h["phase"] = PHASE_RESOLVED
		_record_history(h)
		_push_event(result, "resolved", h)
	else:
		_apply_active_hazard_tick(
			h, day, buildings, blocked, sheltered_cells,
			radiation_multiplier, crew, safe_crew, result
		)
		h["duration_remaining"] = maxi(0, int(h.get("duration_remaining", 1)) - 1)
		if int(h["duration_remaining"]) <= 0:
			h["phase"] = PHASE_RESOLVED
			if str(h.get("outcome", "")).is_empty():
				h["outcome"] = "completed"
			_record_history(h)
			_push_event(result, "resolved", h)


func _apply_active_hazard_tick(
		h: Dictionary,
		_day: int,
		buildings: Dictionary,
		_blocked: Dictionary,
		sheltered_cells: Dictionary,
		radiation_multiplier: float,
		crew: int,
		safe_crew: int,
		result: Dictionary
) -> void:
	var kind := str(h.get("kind", ""))
	if kind == HAZARD_SOLAR_FLARE:
		var all_habs_sheltered := false
		var hab_count := 0
		var sheltered_habs := 0
		for cell: Vector2i in buildings:
			var b: Dictionary = buildings[cell]
			if str(b.get("kind", "")) == "habitat":
				hab_count += 1
				if sheltered_cells.has(cell):
					sheltered_habs += 1
		if hab_count > 0 and sheltered_habs == hab_count:
			all_habs_sheltered = true
		var sheltered := solar_shelter_active or all_habs_sheltered or (crew > 0 and safe_crew == crew)
		if sheltered:
			h["outcome"] = "crew_sheltered"
			result["reports"].append("Solar flare active: crew safely sheltered in pressurized habitats.")
		else:
			var penalty := 4.0 * _severity_multiplier() * radiation_multiplier
			result["morale_delta"] = float(result["morale_delta"]) - penalty
			h["outcome"] = "crew_exposed"
			result["reports"].append(
				"Solar flare exposure: %d/%d crew unsheltered (-%.1f morale)." % [
					maxi(0, crew - safe_crew), crew, penalty
				]
			)
	elif kind == HAZARD_DUST_ABRASION:
		var wear_step := 0.35 * _severity_multiplier()
		for cell: Vector2i in _sorted_cells(buildings):
			var b: Dictionary = buildings[cell]
			if not (str(b.get("kind", "")) in EXTERIOR_WEAR_KINDS):
				continue
			if str(b.get("condition", "operational")) != "operational":
				continue
			if is_cell_reinforced(cell) or sheltered_cells.has(cell):
				continue
			var wear := minf(1.0, get_dust_wear(cell) + wear_step)
			dust_wear[cell] = wear
			if wear >= 1.0 and destructive_enabled:
				_damage_cell(
					result,
					cell,
					"Damaged by dust abrasion",
					int(h["id"]),
					HAZARD_DUST_ABRASION
				)
				dust_wear[cell] = 0.0
				result["reports"].append(
					"Dust abrasion disabled module at (%d, %d). Service exterior units during dust storms." % [
						cell.x, cell.y
					]
				)


func _roll_next_hazard(
		day: int,
		buildings: Dictionary,
		has_observatory: bool,
		result: Dictionary
) -> void:
	var candidates := _operational_cells(buildings)
	if candidates.is_empty():
		cooldown_days = _severity_cooldown(severity)
		return
	var roll := _rng.randf()
	var kind := HAZARD_SOLAR_FLARE
	var target := NO_TARGET_CELL
	if roll < 0.35:
		kind = HAZARD_SOLAR_FLARE
	elif roll < 0.65:
		kind = HAZARD_METEOROID_IMPACT
		target = candidates[_rng.randi_range(0, candidates.size() - 1)]
	elif roll < 0.85:
		kind = HAZARD_DUST_ABRASION
	else:
		kind = HAZARD_EQUIPMENT_FAILURE
		target = candidates[_rng.randi_range(0, candidates.size() - 1)]
	var h := schedule_hazard(kind, day, target, -1, -1, has_observatory)
	cooldown_days = _severity_cooldown(severity) + _rng.randi_range(0, 3)
	_push_event(result, "forecast", h)
	result["reports"].append(
		"Hazard forecast (%s): %d day(s) warning. %s" % [
			kind.replace("_", " "),
			int(h["warning_remaining"]),
			str(h["mitigation"])
		]
	)


func _reactor_has_cooling(cell: Vector2i, buildings: Dictionary) -> bool:
	var reactor: Dictionary = buildings[cell]
	var net_id := int(reactor.get("service_network", -1))
	for other_cell: Vector2i in buildings:
		if other_cell == cell:
			continue
		var other: Dictionary = buildings[other_cell]
		var kind := str(other.get("kind", ""))
		if kind == "radiator" or kind == "oxygen" or kind == "ice":
			if (
				bool(other.get("active", false))
				and int(other.get("service_network", -2)) == net_id
				and net_id >= 0
			):
				return true
	return false


func _has_early_warning_facility(buildings: Dictionary) -> bool:
	for cell: Vector2i in buildings:
		var b: Dictionary = buildings[cell]
		var kind := str(b.get("kind", ""))
		if (kind == "lab" or kind == "observatory") and bool(b.get("active", false)):
			return true
	return false


func _has_hazard_for_cell(kind: String, cell: Vector2i) -> bool:
	for h: Dictionary in active_hazards:
		if str(h.get("kind", "")) == kind and _dict_cell(h) == cell:
			return true
	return false


func _damage_cell(
		result: Dictionary,
		cell: Vector2i,
		reason: String,
		hazard_id: int,
		kind: String
) -> void:
	for existing: Dictionary in result["damaged_cells"]:
		if existing["cell"] == cell:
			return
	result["damaged_cells"].append({
		"cell": cell,
		"reason": reason,
		"hazard_id": hazard_id,
		"kind": kind,
	})


func _push_event(result: Dictionary, event_type: String, hazard: Dictionary) -> void:
	result["events"].append({
		"type": event_type,
		"hazard_id": int(hazard.get("id", 0)),
		"kind": str(hazard.get("kind", "")),
		"phase": str(hazard.get("phase", "")),
		"warning_remaining": int(hazard.get("warning_remaining", 0)),
		"outcome": str(hazard.get("outcome", "")),
	})


func _record_history(hazard: Dictionary) -> void:
	hazard_history.append(hazard.duplicate(true))
	while hazard_history.size() > MAX_HISTORY:
		hazard_history.remove_at(0)


func _operational_cells(buildings: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell: Vector2i in _sorted_cells(buildings):
		var b: Dictionary = buildings[cell]
		if (
			float(b.get("build_progress", 1.0)) >= 1.0
			and str(b.get("condition", "operational")) == "operational"
			and not bool(b.get("isolated", false))
		):
			result.append(cell)
	return result


static func _sorted_cells(buildings: Dictionary) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for cell: Vector2i in buildings:
		cells.append(cell)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	return cells


static func _dict_cell(h: Dictionary) -> Vector2i:
	var raw: Array = h.get("target_cell", [])
	if raw.size() == 2:
		return Vector2i(int(raw[0]), int(raw[1]))
	return NO_TARGET_CELL


func _severity_cooldown(sev: String) -> int:
	match sev:
		SEVERITY_LOW:
			return 12
		SEVERITY_STANDARD:
			return 7
		SEVERITY_HIGH:
			return 4
	return 0


func _severity_multiplier() -> float:
	match severity:
		SEVERITY_LOW:
			return 0.65
		SEVERITY_HIGH:
			return 1.4
	return 1.0


func _max_concurrent_hazards() -> int:
	return 2 if severity == SEVERITY_HIGH else 1


func _default_warning_days(kind: String, has_observatory: bool) -> int:
	match kind:
		HAZARD_SOLAR_FLARE:
			return BASE_SOLAR_FLARE_WARNING + (OBSERVATORY_WARNING_BONUS if has_observatory else 0)
		HAZARD_METEOROID_IMPACT:
			return BASE_METEOROID_WARNING
		HAZARD_DUST_ABRASION:
			return BASE_DUST_WARNING
		HAZARD_EQUIPMENT_FAILURE:
			return BASE_EQUIPMENT_WARNING
		HAZARD_THERMAL_RUNAWAY:
			return 1
	return 2


func _default_duration_days(kind: String) -> int:
	match kind:
		HAZARD_SOLAR_FLARE:
			if severity == SEVERITY_LOW:
				return 1
			if severity == SEVERITY_HIGH:
				return 3
			return 2
		HAZARD_DUST_ABRASION:
			return 3
	return 1


static func _default_cause_text(kind: String) -> String:
	match kind:
		HAZARD_SOLAR_FLARE:
			return "Coronal mass ejection particle flux approaching lunar surface."
		HAZARD_METEOROID_IMPACT:
			return "Tracked micrometeoroid trajectory intersecting colony grid."
		HAZARD_DUST_ABRASION:
			return "Electrostatic regolith dust plume abrading exterior mechanisms."
		HAZARD_EQUIPMENT_FAILURE:
			return "Telemetry anomaly detected on unserviced module."
		HAZARD_THERMAL_RUNAWAY:
			return "Reactor cooling deficit elevating core temperature toward SCRAM limit."
	return "Lunar environmental hazard."


static func _default_mitigation_text(kind: String) -> String:
	match kind:
		HAZARD_SOLAR_FLARE:
			return "Keep habitats supplied or activate solar shelter."
		HAZARD_METEOROID_IMPACT:
			return "Reinforce or isolate target cell before impact."
		HAZARD_DUST_ABRASION:
			return "Service exterior solar/extractors to clear dust wear."
		HAZARD_EQUIPMENT_FAILURE:
			return "Run preventive maintenance on target module before fault."
		HAZARD_THERMAL_RUNAWAY:
			return "SCRAM reactor or restore service-corridor cooling."
	return "Prepare colony defenses."


func export_state() -> Dictionary:
	var reinforced_list: Array = []
	for cell: Vector2i in _sorted_cells(reinforced_cells):
		reinforced_list.append([cell.x, cell.y, int(reinforced_cells[cell])])
	var wear_list: Array = []
	for cell: Vector2i in _sorted_cells(dust_wear):
		wear_list.append([cell.x, cell.y, float(dust_wear[cell])])
	var temp_list: Array = []
	for cell: Vector2i in _sorted_cells(reactor_temp):
		temp_list.append([cell.x, cell.y, float(reactor_temp[cell])])
	return {
		"severity": severity,
		"destructive_enabled": destructive_enabled,
		"rng_seed": str(rng_seed),
		"rng_state": str(_rng.state),
		"next_hazard_id": next_hazard_id,
		"cooldown_days": cooldown_days,
		"solar_shelter_active": solar_shelter_active,
		"active_hazards": active_hazards.duplicate(true),
		"hazard_history": hazard_history.duplicate(true),
		"reinforced_cells": reinforced_list,
		"dust_wear": wear_list,
		"reactor_temp": temp_list,
	}


func import_state(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	var raw_sev := str(data.get("severity", SEVERITY_OFF))
	severity = raw_sev if raw_sev in VALID_SEVERITIES else SEVERITY_OFF
	destructive_enabled = bool(data.get("destructive_enabled", false))
	rng_seed = int(str(data.get("rng_seed", str(DEFAULT_SEED))))
	_rng = RandomNumberGenerator.new()
	_rng.seed = rng_seed
	if data.has("rng_state"):
		_rng.state = int(str(data["rng_state"]))
	next_hazard_id = maxi(1, int(data.get("next_hazard_id", 1)))
	cooldown_days = maxi(0, int(data.get("cooldown_days", _severity_cooldown(severity))))
	solar_shelter_active = bool(data.get("solar_shelter_active", false))

	active_hazards.clear()
	for raw_h in data.get("active_hazards", []):
		if raw_h is Dictionary:
			active_hazards.append(_normalize_hazard(raw_h as Dictionary))

	hazard_history.clear()
	for raw_h in data.get("hazard_history", []):
		if raw_h is Dictionary:
			hazard_history.append(_normalize_hazard(raw_h as Dictionary))

	reinforced_cells.clear()
	for entry in data.get("reinforced_cells", []):
		if entry is Array and entry.size() >= 3:
			reinforced_cells[Vector2i(int(entry[0]), int(entry[1]))] = maxi(1, int(entry[2]))

	dust_wear.clear()
	for entry in data.get("dust_wear", []):
		if entry is Array and entry.size() >= 3:
			dust_wear[Vector2i(int(entry[0]), int(entry[1]))] = clampf(float(entry[2]), 0.0, 1.0)

	reactor_temp.clear()
	for entry in data.get("reactor_temp", []):
		if entry is Array and entry.size() >= 3:
			reactor_temp[Vector2i(int(entry[0]), int(entry[1]))] = clampf(float(entry[2]), 0.0, 100.0)

	last_events.clear()
	return true


static func _normalize_hazard(raw_h: Dictionary) -> Dictionary:
	var target_out: Array = []
	var raw_target: Variant = raw_h.get("target_cell", [])
	if raw_target is Array and (raw_target as Array).size() == 2:
		var arr := raw_target as Array
		target_out = [int(arr[0]), int(arr[1])]
	return {
		"id": int(raw_h.get("id", 0)),
		"kind": str(raw_h.get("kind", "")),
		"phase": str(raw_h.get("phase", PHASE_FORECAST)),
		"created_day": int(raw_h.get("created_day", 1)),
		"warning_remaining": int(raw_h.get("warning_remaining", 0)),
		"duration_remaining": int(raw_h.get("duration_remaining", 0)),
		"target_cell": target_out,
		"cause": str(raw_h.get("cause", "")),
		"mitigation": str(raw_h.get("mitigation", "")),
		"outcome": str(raw_h.get("outcome", "")),
	}
