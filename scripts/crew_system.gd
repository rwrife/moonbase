class_name CrewSystem
extends RefCounted

## Deterministic crew specialties, shift/workload capacity, fatigue, health,
## non-lethal injury/recovery policy, habitat comfort/privacy/shelter tradeoffs,
## tourist capacity separation, and explainable morale causes.
##
## Explicit Death & Injury Policy:
## - Consistent with the Selene Frontier design (recoverable challenges rather
##   than permanent death or hard game-over locks), crew never permanently die.
## - Severe health loss (prolonged life-support outages, unsheltered solar
##   flares, or chronic exhaustion) incapacitates workers as `injured_workers`.
## - Injured workers still occupy habitat bunks and count toward total `crew`,
##   but cannot staff production or repairs until they recover.
## - Restoring safe life support recovers `crew_health` (+4.0/day base plus
##   +2.5/day per available medic) and heals injured workers deterministically
##   so every failure state remains recoverable.
##
## Pure simulation state: no scene-tree or UI dependencies.

const ROLE_ENGINEER := "engineer"
const ROLE_SCIENTIST := "scientist"
const ROLE_TECHNICIAN := "technician"
const ROLE_MEDIC := "medic"
const VALID_ROLES: Array[String] = [
	ROLE_ENGINEER,
	ROLE_SCIENTIST,
	ROLE_TECHNICIAN,
	ROLE_MEDIC,
]

const SHIFT_STANDARD := "standard"
const SHIFT_OVERTIME := "overtime"
const SHIFT_REST := "rest"
const VALID_SHIFTS: Array[String] = [
	SHIFT_STANDARD,
	SHIFT_OVERTIME,
	SHIFT_REST,
]

const REPAIR_PRIORITY_BALANCED := "balanced"
const REPAIR_PRIORITY_EMERGENCY := "emergency"
const REPAIR_PRIORITY_PRODUCTION := "production"
const VALID_REPAIR_PRIORITIES: Array[String] = [
	REPAIR_PRIORITY_BALANCED,
	REPAIR_PRIORITY_EMERGENCY,
	REPAIR_PRIORITY_PRODUCTION,
]

const HABITAT_STANDARD := "standard"
const HABITAT_CROWDED := "crowded"
const HABITAT_PRIVATE := "private"
const VALID_HABITAT_MODES: Array[String] = [
	HABITAT_STANDARD,
	HABITAT_CROWDED,
	HABITAT_PRIVATE,
]

const RECREATION_STANDARD := "standard"
const RECREATION_ENHANCED := "enhanced"
const VALID_RECREATION_BUDGETS: Array[String] = [
	RECREATION_STANDARD,
	RECREATION_ENHANCED,
]

const BASE_HABITAT_BUNKS := 8
const CROWDED_HABITAT_BUNKS := 10
const PRIVATE_HABITAT_BUNKS := 6

const ENHANCED_RECREATION_UPKEEP_PER_HAB := 2.0
const TOURIST_DAILY_REVENUE := 4.0
const TOURIST_MIN_MORALE := 65.0
const TOURIST_MIN_HEALTH := 70.0

const FATIGUE_TIRED_THRESHOLD := 35.0
const FATIGUE_EXHAUSTED_THRESHOLD := 70.0
const HEALTH_POOR_THRESHOLD := 70.0
const HEALTH_INJURY_THRESHOLD := 55.0

var shift_policy: String = SHIFT_STANDARD
var repair_priority: String = REPAIR_PRIORITY_BALANCED
var habitat_mode: String = HABITAT_STANDARD
var recreation_budget: String = RECREATION_STANDARD
var tourists: int = 0
var fatigue: float = 0.0
var injured_workers: int = 0
var injury_recovery_progress: float = 0.0
var last_evaluation: Dictionary = {}


func _init() -> void:
	reset()


func reset() -> void:
	shift_policy = SHIFT_STANDARD
	repair_priority = REPAIR_PRIORITY_BALANCED
	habitat_mode = HABITAT_STANDARD
	recreation_budget = RECREATION_STANDARD
	tourists = 0
	fatigue = 0.0
	injured_workers = 0
	injury_recovery_progress = 0.0
	last_evaluation.clear()


func habitat_bunk_capacity() -> int:
	match habitat_mode:
		HABITAT_CROWDED:
			return CROWDED_HABITAT_BUNKS
		HABITAT_PRIVATE:
			return PRIVATE_HABITAT_BUNKS
	return BASE_HABITAT_BUNKS


func set_shift_policy(policy: String) -> bool:
	if not (policy in VALID_SHIFTS):
		return false
	shift_policy = policy
	return true


func set_repair_priority(priority: String) -> bool:
	if not (priority in VALID_REPAIR_PRIORITIES):
		return false
	repair_priority = priority
	return true


func set_habitat_mode(mode: String) -> bool:
	if not (mode in VALID_HABITAT_MODES):
		return false
	habitat_mode = mode
	return true


func set_recreation_budget(budget: String) -> bool:
	if not (budget in VALID_RECREATION_BUDGETS):
		return false
	recreation_budget = budget
	return true


func set_tourists(count: int, max_capacity: int = -1) -> bool:
	if count < 0:
		return false
	if max_capacity >= 0 and count > max_capacity:
		return false
	tourists = count
	return true


static func shift_capacity_multiplier(policy: String) -> float:
	match policy:
		SHIFT_OVERTIME:
			return 1.25
		SHIFT_REST:
			return 0.75
	return 1.0


## Deterministic default specialty distribution for a given worker count.
## For 8 starter workers: 3 engineers, 2 scientists, 2 technicians, 1 medic.
static func default_role_distribution(worker_count: int) -> Dictionary:
	var n := maxi(0, worker_count)
	if n == 0:
		return {
			ROLE_ENGINEER: 0,
			ROLE_SCIENTIST: 0,
			ROLE_TECHNICIAN: 0,
			ROLE_MEDIC: 0,
		}
	var eng := int(floor(float(n) * 0.375))
	var sci := int(floor(float(n) * 0.25))
	var tech := int(floor(float(n) * 0.25))
	var med := int(floor(float(n) * 0.125))
	var rem := n - (eng + sci + tech + med)
	var order: Array[String] = [ROLE_ENGINEER, ROLE_SCIENTIST, ROLE_TECHNICIAN, ROLE_MEDIC]
	var counts := {
		ROLE_ENGINEER: eng,
		ROLE_SCIENTIST: sci,
		ROLE_TECHNICIAN: tech,
		ROLE_MEDIC: med,
	}
	var idx := 0
	while rem > 0:
		var role: String = order[idx % order.size()]
		counts[role] = int(counts[role]) + 1
		rem -= 1
		idx += 1
	return counts


## Resolves effective per-role worker counts without ever exceeding worker_count.
## Tourists are excluded before calling this, so tourists never count as workers.
static func effective_roles(worker_count: int, custom_roles: Dictionary) -> Dictionary:
	var n := maxi(0, worker_count)
	if n == 0:
		return default_role_distribution(0)
	if custom_roles.is_empty():
		return default_role_distribution(n)
	var counts := {
		ROLE_ENGINEER: 0,
		ROLE_SCIENTIST: 0,
		ROLE_TECHNICIAN: 0,
		ROLE_MEDIC: 0,
	}
	var total_requested := 0
	for role in VALID_ROLES:
		var c := maxi(0, int(custom_roles.get(role, 0)))
		counts[role] = c
		total_requested += c
	if total_requested == 0:
		return default_role_distribution(n)
	if total_requested <= n:
		return counts
	# Deterministically scale down requested roles so assigned <= worker_count.
	var scaled := {}
	var assigned := 0
	for role in VALID_ROLES:
		var s := int(floor(float(counts[role]) * float(n) / float(total_requested)))
		scaled[role] = s
		assigned += s
	var rem := n - assigned
	while rem > 0:
		var best_role := ""
		var best_gap := -1
		for role in VALID_ROLES:
			var gap := int(counts[role]) - int(scaled[role])
			if gap > best_gap:
				best_gap = gap
				best_role = role
		if best_role.is_empty() or best_gap <= 0:
			break
		scaled[best_role] = int(scaled[best_role]) + 1
		rem -= 1
	return scaled


static func fatigue_efficiency_factor(fatigue_val: float) -> float:
	var f := clampf(fatigue_val, 0.0, 100.0)
	if f <= FATIGUE_TIRED_THRESHOLD:
		return 1.0
	if f <= FATIGUE_EXHAUSTED_THRESHOLD:
		var t := (f - FATIGUE_TIRED_THRESHOLD) / (FATIGUE_EXHAUSTED_THRESHOLD - FATIGUE_TIRED_THRESHOLD)
		return lerpf(1.0, 0.75, t)
	var t2 := (f - FATIGUE_EXHAUSTED_THRESHOLD) / (100.0 - FATIGUE_EXHAUSTED_THRESHOLD)
	return lerpf(0.75, 0.45, t2)


static func health_efficiency_factor(health_val: float) -> float:
	var h := clampf(health_val, 0.0, 100.0)
	if h >= HEALTH_POOR_THRESHOLD:
		return 1.0
	return clampf(0.45 + 0.55 * (h / HEALTH_POOR_THRESHOLD), 0.45, 1.0)


## Computes staffing demand by role from active/operational buildings and active repairs.
static func compute_staff_demand(buildings: Dictionary, catalog: Dictionary) -> Dictionary:
	var demand := {
		ROLE_ENGINEER: 0,
		ROLE_SCIENTIST: 0,
		ROLE_TECHNICIAN: 0,
		ROLE_MEDIC: 0,
	}
	var active_repairs := 0
	var active_habitats := 0
	var operational_habitats := 0
	var cells: Array[Vector2i] = []
	for cell: Vector2i in buildings:
		cells.append(cell)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	for cell in cells:
		var b: Dictionary = buildings[cell]
		var kind := str(b.get("kind", ""))
		var cond := str(b.get("condition", "operational"))
		var built := float(b.get("build_progress", 1.0)) >= 1.0
		var isolated := bool(b.get("isolated", false))
		var operational := built and cond == "operational" and not isolated
		var active := bool(b.get("active", false))
		if cond == "repairing" and bool(b.get("repair_active", false)):
			active_repairs += 1
		if kind == "habitat" and operational:
			operational_habitats += 1
			if active:
				active_habitats += 1
		if not operational or not active:
			continue
		var data: Dictionary = catalog.get(kind, {})
		var staff_role := str(data.get("staff_role", ""))
		var staff_count := int(data.get("staff_count", 0))
		if staff_count > 0 and staff_role in VALID_ROLES:
			demand[staff_role] = int(demand[staff_role]) + staff_count
	return {
		"demand": demand,
		"active_repairs": active_repairs,
		"active_habitats": active_habitats,
		"operational_habitats": operational_habitats,
	}


## Evaluates current crew staffing, workload, comfort, efficiencies, morale causes,
## and actionable warnings deterministically without mutating simulation state.
func evaluate(context: Dictionary) -> Dictionary:
	var buildings: Dictionary = context.get("buildings", {})
	var catalog: Dictionary = context.get("catalog", {})
	var custom_roles: Dictionary = context.get("crew_roles", {})
	var health := clampf(float(context.get("crew_health", 100.0)), 0.0, 100.0)
	var morale := clampf(float(context.get("morale", 85.0)), 0.0, 100.0)
	var solar_shelter := bool(context.get("solar_shelter_active", false))

	var demand_info := compute_staff_demand(buildings, catalog)
	var demand: Dictionary = demand_info["demand"]
	var active_repairs := int(demand_info["active_repairs"])
	var active_habitats := int(demand_info["active_habitats"])
	var operational_habitats := int(demand_info["operational_habitats"])

	var bunks_per_hab := habitat_bunk_capacity()
	var total_capacity := int(context.get("crew", operational_habitats * bunks_per_hab))
	var safe_capacity := int(context.get("safe_crew", active_habitats * bunks_per_hab))

	var eff_tourists := clampi(tourists, 0, total_capacity)
	var worker_capacity := maxi(0, total_capacity - eff_tourists)
	var crew_safe := total_capacity > 0 and safe_capacity == total_capacity

	# Safe workers cannot exceed safe habitat capacity minus tourists housed in safe bunks.
	var safe_tourists := mini(eff_tourists, safe_capacity)
	var safe_workers := maxi(0, safe_capacity - safe_tourists)
	var eff_injured := clampi(injured_workers, 0, worker_capacity)
	var healthy_workers := maxi(0, worker_capacity - eff_injured)
	var available_workers := mini(healthy_workers, safe_workers) if crew_safe else 0

	var roles_assigned := effective_roles(worker_capacity, custom_roles)
	var roles_available := effective_roles(available_workers, custom_roles)

	var shift_mult := shift_capacity_multiplier(shift_policy)
	var repair_engineer_demand := active_repairs
	var base_eng_demand := int(demand[ROLE_ENGINEER])
	var sci_demand := int(demand[ROLE_SCIENTIST])
	var tech_demand := int(demand[ROLE_TECHNICIAN])
	var med_demand := int(demand[ROLE_MEDIC])

	var total_demand := base_eng_demand + sci_demand + tech_demand + med_demand + repair_engineer_demand
	var effective_worker_capacity := float(available_workers) * shift_mult
	var workload_ratio := 0.0
	if total_demand > 0:
		if effective_worker_capacity > 0.001:
			workload_ratio = float(total_demand) / effective_worker_capacity
		else:
			workload_ratio = 2.0
	var overworked := workload_ratio > 1.001 and available_workers > 0

	var avail_eng := float(roles_available[ROLE_ENGINEER]) * shift_mult
	var avail_sci := float(roles_available[ROLE_SCIENTIST]) * shift_mult
	var avail_tech := float(roles_available[ROLE_TECHNICIAN]) * shift_mult
	var avail_med := float(roles_available[ROLE_MEDIC]) * shift_mult

	# Apply repair priority allocation between emergency repairs and production.
	var eng_for_repairs := 0.0
	var repair_bonus := 1.0
	var prod_diversion := 1.0
	if active_repairs > 0 and available_workers > 0:
		match repair_priority:
			REPAIR_PRIORITY_EMERGENCY:
				eng_for_repairs = minf(float(repair_engineer_demand), avail_eng + float(available_workers) * 0.25)
				repair_bonus = 1.5
				if workload_ratio > 1.0:
					prod_diversion = 0.75
			REPAIR_PRIORITY_PRODUCTION:
				eng_for_repairs = minf(float(repair_engineer_demand), maxf(0.0, avail_eng - float(base_eng_demand)))
				repair_bonus = 0.65
			_:
				eng_for_repairs = minf(float(repair_engineer_demand), avail_eng)
				repair_bonus = 1.0

	var eng_coverage := 1.0 if base_eng_demand == 0 else clampf(avail_eng / float(base_eng_demand), 0.0, 1.0)
	var sci_coverage := 1.0 if sci_demand == 0 else clampf(avail_sci / float(sci_demand), 0.0, 1.0)
	var tech_coverage := 1.0 if tech_demand == 0 else clampf(avail_tech / float(tech_demand), 0.0, 1.0)
	var repair_coverage := 1.0 if repair_engineer_demand == 0 else clampf(eng_for_repairs / float(repair_engineer_demand), 0.0, 1.0)
	var overall_coverage := 1.0 if total_demand == 0 else clampf(effective_worker_capacity / float(total_demand), 0.0, 1.0)

	var f_factor := fatigue_efficiency_factor(fatigue)
	var h_factor := health_efficiency_factor(health)
	var shelter_factor := 0.75 if solar_shelter else 1.0
	var ops_multiplier := f_factor * h_factor * shelter_factor * prod_diversion

	# Production efficiency: requires safe available workers; scales with role coverage,
	# fatigue, health, and shelter posture. Tourists never contribute.
	var lab_efficiency := 0.0
	var mine_efficiency := 0.0
	if crew_safe and available_workers > 0:
		var eng_support := 0.5 + 0.5 * eng_coverage
		lab_efficiency = clampf(sci_coverage * eng_support * ops_multiplier, 0.0, 1.0)
		mine_efficiency = clampf(tech_coverage * eng_support * ops_multiplier, 0.0, 1.0)

	# Repair speed multiplier:
	# - Emergency fallback of 0.5x when unsafe or zero workers so recovery is always possible.
	# - With safe available workers, scales by priority, engineer coverage, fatigue, and health.
	var repair_speed := 0.5
	if total_capacity == 0:
		repair_speed = 1.0
	elif crew_safe and available_workers > 0:
		var base_repair := 0.5 + 0.5 * repair_coverage
		repair_speed = clampf(base_repair * repair_bonus * f_factor * h_factor, 0.5, 1.5)

	# Comfort, privacy, and safety scores (0..100) for HUD/overlays.
	var privacy_score := 75.0
	if habitat_mode == HABITAT_PRIVATE:
		privacy_score = 95.0
	elif habitat_mode == HABITAT_CROWDED:
		privacy_score = 45.0
	var tourist_ratio := (float(eff_tourists) / float(total_capacity)) if total_capacity > 0 else 0.0
	if tourist_ratio > 0.25 and habitat_mode != HABITAT_PRIVATE:
		privacy_score = maxf(20.0, privacy_score - (tourist_ratio - 0.25) * 40.0)

	var comfort_score := 75.0
	if recreation_budget == RECREATION_ENHANCED:
		comfort_score += 18.0
	if habitat_mode == HABITAT_PRIVATE:
		comfort_score += 10.0
	elif habitat_mode == HABITAT_CROWDED:
		comfort_score -= 18.0
	if solar_shelter:
		comfort_score -= 15.0
	comfort_score = clampf(comfort_score - fatigue * 0.25, 0.0, 100.0)

	var safety_score := 100.0 if crew_safe else (float(safe_capacity) / float(maxi(1, total_capacity))) * 100.0
	if health < 100.0:
		safety_score = minf(safety_score, health)
	safety_score = clampf(safety_score, 0.0, 100.0)

	# Economy hooks: recreation upkeep & comfort-gated tourism revenue.
	var recreation_upkeep := (
		ENHANCED_RECREATION_UPKEEP_PER_HAB * float(active_habitats)
		if recreation_budget == RECREATION_ENHANCED else 0.0
	)
	var tourists_comfortable := (
		crew_safe
		and morale >= TOURIST_MIN_MORALE
		and health >= TOURIST_MIN_HEALTH
		and comfort_score >= 60.0
	)
	var tourism_revenue := (
		float(safe_tourists) * TOURIST_DAILY_REVENUE if tourists_comfortable else 0.0
	)

	# Explainable morale causes & actionable warnings.
	var morale_causes: Array[Dictionary] = []
	var warnings: Array[Dictionary] = []

	if crew_safe:
		morale_causes.append({
			"id": "life_support_nominal",
			"label": "Life support nominal",
			"delta": 0.5,
			"severity": "positive",
			"action": "",
		})
	else:
		morale_causes.append({
			"id": "life_support_shortage",
			"label": "Life-support shortage (%d/%d crew supplied)" % [safe_capacity, total_capacity],
			"delta": -3.0,
			"severity": "critical",
			"action": "Restore power, water, oxygen, and heat to habitats.",
		})
		warnings.append({
			"id": "life_support_shortage",
			"severity": "critical",
			"label": "Life-support shortage: %d/%d crew supplied." % [safe_capacity, total_capacity],
			"action": "Inspect upstream power, water, oxygen, and heat networks.",
		})

	if fatigue >= FATIGUE_EXHAUSTED_THRESHOLD:
		morale_causes.append({
			"id": "exhaustion",
			"label": "Crew exhausted (%.0f%% fatigue)" % fatigue,
			"delta": -1.5,
			"severity": "critical",
			"action": "Switch to Rest shift or add habitats to lower workload.",
		})
		warnings.append({
			"id": "exhaustion",
			"severity": "warning",
			"label": "Crew exhausted (%.0f%% fatigue): production degraded." % fatigue,
			"action": "Switch shift policy to Rest or build additional habitats.",
		})
	elif fatigue >= 50.0:
		morale_causes.append({
			"id": "fatigue_strain",
			"label": "Elevated crew fatigue (%.0f%%)" % fatigue,
			"delta": -0.6,
			"severity": "warning",
			"action": "Reduce shift intensity or expand crew capacity.",
		})

	if health < HEALTH_POOR_THRESHOLD or eff_injured > 0:
		var h_delta := -1.5 if (health < HEALTH_INJURY_THRESHOLD or eff_injured > 0) else -0.6
		morale_causes.append({
			"id": "poor_health",
			"label": "Crew health degraded (%.0f%% health, %d injured)" % [health, eff_injured],
			"delta": h_delta,
			"severity": "critical" if eff_injured > 0 else "warning",
			"action": "Maintain life support and assign medics for recovery.",
		})
		warnings.append({
			"id": "poor_health",
			"severity": "critical" if eff_injured > 0 else "warning",
			"label": "Crew health at %.0f%% (%d injured)." % [health, eff_injured],
			"action": "Ensure habitats stay supplied and assign medics.",
		})

	if shift_policy == SHIFT_OVERTIME and total_demand > 0:
		morale_causes.append({
			"id": "shift_overtime",
			"label": "Overtime shifts straining crew",
			"delta": -1.0,
			"severity": "warning",
			"action": "Return to Standard shifts when staffing stabilizes.",
		})
	elif shift_policy == SHIFT_REST and crew_safe:
		morale_causes.append({
			"id": "shift_rest",
			"label": "Rest shift boosting recovery",
			"delta": 1.0,
			"severity": "positive",
			"action": "",
		})

	if habitat_mode == HABITAT_CROWDED and total_capacity > 0:
		morale_causes.append({
			"id": "habitat_crowded",
			"label": "Crowded habitats reducing privacy",
			"delta": -1.2,
			"severity": "warning",
			"action": "Build more habitats and switch to Standard or Private quarters.",
		})
	elif habitat_mode == HABITAT_PRIVATE and crew_safe:
		morale_causes.append({
			"id": "habitat_private",
			"label": "Private quarters improving comfort",
			"delta": 0.8,
			"severity": "positive",
			"action": "",
		})

	if recreation_budget == RECREATION_ENHANCED and active_habitats > 0:
		morale_causes.append({
			"id": "recreation_enhanced",
			"label": "Enhanced recreation program active",
			"delta": 1.0,
			"severity": "positive",
			"action": "",
		})

	if eff_tourists > 0 and tourist_ratio > 0.25 and recreation_budget != RECREATION_ENHANCED and habitat_mode != HABITAT_PRIVATE:
		morale_causes.append({
			"id": "tourist_crowding",
			"label": "Tourists competing for habitat comfort (%d/%d bunks)" % [eff_tourists, total_capacity],
			"delta": -0.8,
			"severity": "warning",
			"action": "Enable enhanced recreation, private quarters, or reduce tourist count.",
		})
		warnings.append({
			"id": "tourist_crowding",
			"severity": "warning",
			"label": "Tourists occupy %d/%d bunks without comfort upgrades." % [eff_tourists, total_capacity],
			"action": "Upgrade recreation or habitat quarters, or reduce tourists.",
		})

	if solar_shelter and crew_safe:
		morale_causes.append({
			"id": "radiation_shelter",
			"label": "Cramped radiation shelter posture",
			"delta": -0.5,
			"severity": "warning",
			"action": "Stand down shelter once solar flare passes.",
		})

	if total_demand > 0 and crew_safe:
		if available_workers == 0 and eff_tourists > 0:
			warnings.append({
				"id": "no_workers_tourists",
				"severity": "critical",
				"label": "All habitat bunks are occupied by tourists; no workers available for operations.",
				"action": "Reduce tourists or add habitats to house essential workers.",
			})
		elif overall_coverage < 0.999 or sci_coverage < 0.999 or tech_coverage < 0.999 or eng_coverage < 0.999:
			morale_causes.append({
				"id": "staffing_shortage",
				"label": "Staffing shortage across active facilities (%.0f%% staffed)" % (overall_coverage * 100.0),
				"delta": -0.6,
				"severity": "warning",
				"action": "Add habitats, rebalance crew roles, or use Overtime temporarily.",
			})
			warnings.append({
				"id": "staffing_shortage",
				"severity": "warning",
				"label": "Staffing shortage (%.0f%% coverage): production reduced." % (overall_coverage * 100.0),
				"action": "Build habitats or rebalance engineer/scientist/technician roles.",
			})

	var morale_delta := 0.0
	for cause in morale_causes:
		morale_delta += float(cause["delta"])

	var result := {
		"total_capacity": total_capacity,
		"safe_capacity": safe_capacity,
		"crew_safe": crew_safe,
		"tourists": eff_tourists,
		"safe_tourists": safe_tourists,
		"tourists_comfortable": tourists_comfortable,
		"worker_capacity": worker_capacity,
		"safe_workers": safe_workers,
		"injured_workers": eff_injured,
		"healthy_workers": healthy_workers,
		"available_workers": available_workers,
		"roles_assigned": roles_assigned,
		"roles_available": roles_available,
		"demand_by_role": demand,
		"active_repairs": active_repairs,
		"total_staff_required": total_demand,
		"effective_shift_capacity": effective_worker_capacity,
		"workload_ratio": workload_ratio,
		"overworked": overworked,
		"shift_policy": shift_policy,
		"repair_priority": repair_priority,
		"habitat_mode": habitat_mode,
		"recreation_budget": recreation_budget,
		"fatigue": fatigue,
		"fatigue_factor": f_factor,
		"health": health,
		"health_factor": h_factor,
		"staffing_coverage": {
			"overall": overall_coverage,
			ROLE_ENGINEER: eng_coverage,
			ROLE_SCIENTIST: sci_coverage,
			ROLE_TECHNICIAN: tech_coverage,
			"repair": repair_coverage,
		},
		"lab_efficiency": lab_efficiency,
		"mine_efficiency": mine_efficiency,
		"repair_speed_multiplier": repair_speed,
		"comfort_score": comfort_score,
		"privacy_score": privacy_score,
		"safety_score": safety_score,
		"recreation_upkeep": recreation_upkeep,
		"tourism_revenue": tourism_revenue,
		"morale_causes": morale_causes,
		"morale_delta": morale_delta,
		"warnings": warnings,
		"medics_available": int(roles_available[ROLE_MEDIC]),
	}
	last_evaluation = result
	return result


## Advances crew fatigue, health, and non-lethal injury/recovery state by one day.
func step_day(context: Dictionary) -> Dictionary:
	var eval := evaluate(context)
	var crew_safe := bool(eval["crew_safe"])
	var total_capacity := int(eval["total_capacity"])
	var worker_capacity := int(eval["worker_capacity"])
	var workload_ratio := float(eval["workload_ratio"])
	var medics := int(eval["medics_available"])
	var health := clampf(float(context.get("crew_health", 100.0)), 0.0, 100.0)
	var solar_flare_exposed := bool(context.get("solar_flare_exposed", false))
	var reports: Array[String] = []

	# Keep tourists and injured clamped to current habitat capacity.
	tourists = clampi(tourists, 0, total_capacity)
	injured_workers = clampi(injured_workers, 0, worker_capacity)

	# 1. Fatigue update
	var fatigue_delta := 0.0
	if total_capacity == 0:
		fatigue_delta = -fatigue
	else:
		if workload_ratio > 1.0:
			fatigue_delta += (workload_ratio - 1.0) * 14.0
		elif shift_policy != SHIFT_OVERTIME:
			fatigue_delta -= 6.0
		if shift_policy == SHIFT_OVERTIME and int(eval["total_staff_required"]) > 0:
			fatigue_delta += 6.0
		elif shift_policy == SHIFT_REST:
			fatigue_delta -= 8.0
		if habitat_mode == HABITAT_CROWDED:
			fatigue_delta += 2.0
		elif habitat_mode == HABITAT_PRIVATE:
			fatigue_delta -= 2.0
		if recreation_budget == RECREATION_ENHANCED:
			fatigue_delta -= 3.0
		if not crew_safe:
			fatigue_delta += 5.0
	fatigue = clampf(fatigue + fatigue_delta, 0.0, 100.0)

	# 2. Health update (non-lethal, recoverable)
	var health_delta := 0.0
	if total_capacity > 0:
		if not crew_safe:
			health_delta -= 6.0
		else:
			health_delta += 4.0 + float(medics) * 2.5
			if recreation_budget == RECREATION_ENHANCED:
				health_delta += 1.0
		if solar_flare_exposed:
			health_delta -= 8.0
		if fatigue >= FATIGUE_EXHAUSTED_THRESHOLD:
			health_delta -= 2.0
		if habitat_mode == HABITAT_CROWDED:
			health_delta -= 0.5
	else:
		health_delta = 100.0 - health
	health = clampf(health + health_delta, 0.0, 100.0)

	# 3. Non-lethal injury & recovery progression
	if worker_capacity == 0:
		injured_workers = 0
		injury_recovery_progress = 0.0
	else:
		var new_injuries := 0
		if solar_flare_exposed and injured_workers < worker_capacity:
			new_injuries += 1
		if (not crew_safe and health < HEALTH_INJURY_THRESHOLD) and injured_workers + new_injuries < worker_capacity:
			new_injuries += 1
		if new_injuries > 0:
			injured_workers = mini(worker_capacity, injured_workers + new_injuries)
			injury_recovery_progress = 0.0
			reports.append("Medical alert: %d worker(s) incapacitated and assigned to sickbay (%d injured total)." % [
				new_injuries, injured_workers
			])
		elif injured_workers > 0 and crew_safe and health >= 40.0:
			var heal_rate := 0.35 + float(medics) * 0.25
			injury_recovery_progress += heal_rate
			var healed := 0
			while injury_recovery_progress >= 1.0 - 0.00001 and injured_workers > 0:
				injury_recovery_progress = maxf(0.0, injury_recovery_progress - 1.0)
				injured_workers -= 1
				healed += 1
			if healed > 0:
				reports.append("Medical update: %d injured worker(s) recovered and returned to duty." % healed)
			if injured_workers == 0:
				injury_recovery_progress = 0.0

	var out := eval.duplicate(true)
	out["health"] = health
	out["fatigue"] = fatigue
	out["injured_workers"] = injured_workers
	out["reports"] = reports
	return out


func export_state() -> Dictionary:
	return {
		"shift_policy": shift_policy,
		"repair_priority": repair_priority,
		"habitat_mode": habitat_mode,
		"recreation_budget": recreation_budget,
		"tourists": tourists,
		"fatigue": fatigue,
		"injured_workers": injured_workers,
		"injury_recovery_progress": injury_recovery_progress,
	}


func import_state(data: Dictionary) -> void:
	reset()
	var sp := str(data.get("shift_policy", SHIFT_STANDARD))
	shift_policy = sp if sp in VALID_SHIFTS else SHIFT_STANDARD
	var rp := str(data.get("repair_priority", REPAIR_PRIORITY_BALANCED))
	repair_priority = rp if rp in VALID_REPAIR_PRIORITIES else REPAIR_PRIORITY_BALANCED
	var hm := str(data.get("habitat_mode", HABITAT_STANDARD))
	habitat_mode = hm if hm in VALID_HABITAT_MODES else HABITAT_STANDARD
	var rb := str(data.get("recreation_budget", RECREATION_STANDARD))
	recreation_budget = rb if rb in VALID_RECREATION_BUDGETS else RECREATION_STANDARD
	tourists = maxi(0, int(data.get("tourists", 0)))
	fatigue = clampf(float(data.get("fatigue", 0.0)), 0.0, 100.0)
	injured_workers = maxi(0, int(data.get("injured_workers", 0)))
	injury_recovery_progress = clampf(float(data.get("injury_recovery_progress", 0.0)), 0.0, 1.0)
