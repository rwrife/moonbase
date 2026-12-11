class_name HabitationLaborSystem
extends RefCounted

## Deterministic simulation backend for Phase 2 tiered habitation, lunar tourism
## hotels, and escalating morale-driven labor unrest & strike negotiations (#34).

const STAGE_CALM := "calm"
const STAGE_DISCONTENT := "discontent"
const STAGE_MINER_FIGHTS := "miner_fights"
const STAGE_SLOWDOWN := "slowdown"
const STAGE_STRIKE := "strike"

const VALID_STAGES: Array[String] = [
	STAGE_CALM, STAGE_DISCONTENT, STAGE_MINER_FIGHTS, STAGE_SLOWDOWN, STAGE_STRIKE
]

const NEGOTIATION_CONCESSION := "concession"
const NEGOTIATION_BUILD_COMMITMENT := "build_commitment"
const NEGOTIATION_SHIFT_ADJUSTMENT := "shift_adjustment"

const VALID_NEGOTIATIONS: Array[String] = [
	NEGOTIATION_CONCESSION, NEGOTIATION_BUILD_COMMITMENT, NEGOTIATION_SHIFT_ADJUSTMENT
]

## Morale thresholds for unrest escalation and recovery.
const MORALE_DISCONTENT_THRESHOLD := 55.0
const MORALE_FIGHTS_THRESHOLD := 42.0
const MORALE_SLOWDOWN_THRESHOLD := 30.0
const MORALE_STRIKE_THRESHOLD := 20.0
const MORALE_CALM_RECOVERY_THRESHOLD := 60.0
const MORALE_STRIKE_AUTO_RECOVERY_THRESHOLD := 65.0
const ESCALATION_HOLD_DAYS := 3
const STRIKE_RECOVERY_HOLD_DAYS := 3

## Production multipliers by labor unrest stage.
const STAGE_PRODUCTION_MULTIPLIERS: Dictionary = {
	STAGE_CALM: 1.0,
	STAGE_DISCONTENT: 0.95,
	STAGE_MINER_FIGHTS: 0.85,
	STAGE_SLOWDOWN: 0.65,
	STAGE_STRIKE: 0.0,
}

## Negotiation parameters.
const CONCESSION_MIN_COST := 80.0
const CONCESSION_COST_PER_CREW := 6.0
const CONCESSION_MORALE_BOOST := 14.0
const CONCESSION_TRUCE_DAYS := 6

const COMMITMENT_DURATION_DAYS := 10
const COMMITMENT_INITIAL_MORALE_BOOST := 8.0
const COMMITMENT_FULFILLED_MORALE_BOOST := 6.0
const COMMITMENT_BREACH_MORALE_PENALTY := -12.0
const COMMITMENT_TRUCE_DAYS := 6

const SHIFT_ADJUSTMENT_DAYS := 5
const SHIFT_ADJUSTMENT_MULTIPLIER := 0.75
const SHIFT_ADJUSTMENT_INITIAL_MORALE_BOOST := 10.0
const SHIFT_ADJUSTMENT_DAILY_MORALE := 1.5
const SHIFT_ADJUSTMENT_TRUCE_DAYS := 5

## Hotel proximity rules (Euclidean radius in grid cells).
const HOTEL_SCENIC_RADIUS := 4.0
const HOTEL_HAZARD_RADIUS := 4.0
const HOTEL_FLAG_BONUS := 0.25
const HOTEL_LANDMARK_BONUS := 0.10
const HOTEL_MAX_UNFLAGGED_LANDMARK_BONUS := 0.30
const HOTEL_MAX_SCENIC_BONUS := 1.0
const HOTEL_MINE_PENALTY := 0.25
const HOTEL_REACTOR_PENALTY := 0.35
const HOTEL_MIN_APPEAL := 0.15
const HOTEL_DEFAULT_BASE_RATE := 2.5

var stage: String = STAGE_CALM
var days_in_stage: int = 0
var strike_recovery_days: int = 0
var truce_days: int = 0
var shift_adjustment_days: int = 0
var commitment: Dictionary = {}
var last_habitation: Dictionary = {}
var last_tourism: Dictionary = {}
var last_unrest: Dictionary = {}


func _init() -> void:
	reset()


func reset() -> void:
	stage = STAGE_CALM
	days_in_stage = 0
	strike_recovery_days = 0
	truce_days = 0
	shift_adjustment_days = 0
	commitment = {}
	last_habitation = _empty_habitation_summary()
	last_tourism = _empty_tourism_summary()
	last_unrest = _build_unrest_summary()


func _empty_habitation_summary() -> Dictionary:
	return {
		"tier_counts": {1: 0, 2: 0, 3: 0},
		"total_capacity": 0,
		"safe_capacity": 0,
		"weighted_comfort": 1.0,
		"has_common_areas": false,
		"comfort_morale_bonus": 0.0,
	}


func _empty_tourism_summary() -> Dictionary:
	return {
		"hotel_count": 0,
		"active_hotels": 0,
		"tourist_capacity": 0,
		"tourists": 0,
		"daily_revenue": 0.0,
		"hotels": [],
	}


func current_production_multiplier() -> float:
	var base := float(STAGE_PRODUCTION_MULTIPLIERS.get(stage, 1.0))
	if shift_adjustment_days > 0 and stage != STAGE_STRIKE:
		return minf(base, SHIFT_ADJUSTMENT_MULTIPLIER)
	return base


func can_negotiate() -> bool:
	return stage == STAGE_SLOWDOWN or stage == STAGE_STRIKE


func concession_cost(crew_count: int) -> float:
	return maxf(CONCESSION_MIN_COST, float(maxi(0, crew_count)) * CONCESSION_COST_PER_CREW)


func _is_operational(building: Dictionary) -> bool:
	return (
		float(building.get("build_progress", 1.0)) >= 1.0
		and str(building.get("condition", "operational")) == "operational"
		and not bool(building.get("isolated", false))
	)


func _sorted_cells(dict: Dictionary) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for key: Variant in dict.keys():
		if key is Vector2i:
			cells.append(key as Vector2i)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y
	)
	return cells


func evaluate_habitation(buildings: Dictionary, catalog: Dictionary = BuildingCatalog.DATA) -> Dictionary:
	var tier_counts: Dictionary = {1: 0, 2: 0, 3: 0}
	var total_cap := 0
	var safe_cap := 0
	var comfort_weight_sum := 0.0
	var bonus_weight_sum := 0.0
	var has_common_areas := false

	for cell in _sorted_cells(buildings):
		var b: Dictionary = buildings[cell]
		if not _is_operational(b):
			continue
		var kind := BuildingCatalog.canonical_kind(str(b.get("kind", "")))
		if not catalog.has(kind):
			continue
		var data: Dictionary = catalog[kind]
		var cap := int(data.get("crew_capacity", 0))
		if cap <= 0:
			continue
		var tier := int(data.get("hab_tier", 1))
		tier_counts[tier] = int(tier_counts.get(tier, 0)) + 1
		total_cap += cap
		if bool(b.get("active", false)):
			safe_cap += cap
			var comfort := float(data.get("comfort_rating", 1.0))
			var bonus := float(data.get("comfort_morale_bonus", 0.0))
			comfort_weight_sum += comfort * float(cap)
			bonus_weight_sum += bonus * float(cap)
			if bool(data.get("has_common_areas", false)):
				has_common_areas = true

	var weighted_comfort := 1.0
	var comfort_bonus := 0.0
	if safe_cap > 0:
		weighted_comfort = comfort_weight_sum / float(safe_cap)
		comfort_bonus = bonus_weight_sum / float(safe_cap)

	var summary := {
		"tier_counts": tier_counts,
		"total_capacity": total_cap,
		"safe_capacity": safe_cap,
		"weighted_comfort": weighted_comfort,
		"has_common_areas": has_common_areas,
		"comfort_morale_bonus": comfort_bonus,
	}
	last_habitation = summary
	return summary


func evaluate_tourism(
		buildings: Dictionary,
		blocked: Dictionary,
		surveyed: Dictionary,
		subsurface: Dictionary,
		flags: Dictionary,
		morale: float,
		crew_safe: bool,
		catalog: Dictionary = BuildingCatalog.DATA
) -> Dictionary:
	var hotel_count := 0
	var active_hotels := 0
	var total_capacity := 0
	var total_tourists := 0
	var total_revenue := 0.0
	var hotel_entries: Array[Dictionary] = []

	var flag_cells: Dictionary = {}
	for fid: Variant in flags:
		var f: Dictionary = flags[fid]
		if bool(f.get("stowed", false)):
			continue
		var fcell: Variant = f.get("cell", null)
		if fcell is Vector2i:
			flag_cells[fcell as Vector2i] = true

	var strike_halted := (stage == STAGE_STRIKE)

	for cell in _sorted_cells(buildings):
		var b: Dictionary = buildings[cell]
		var kind := BuildingCatalog.canonical_kind(str(b.get("kind", "")))
		if not catalog.has(kind):
			continue
		var data: Dictionary = catalog[kind]
		var cap := int(data.get("tourist_capacity", 0))
		if cap <= 0:
			continue
		hotel_count += 1
		var operational := _is_operational(b)
		var is_active := operational and bool(b.get("active", false))
		if operational:
			total_capacity += cap

		var nearby_flags := 0
		var nearby_landmarks := 0
		var nearby_deposits := 0
		var nearby_mines := 0
		var nearby_reactors := 0

		for fcell: Vector2i in flag_cells:
			if Vector2(fcell - cell).length() <= HOTEL_SCENIC_RADIUS:
				nearby_flags += 1

		for bcell: Vector2i in blocked:
			if Vector2(bcell - cell).length() <= HOTEL_SCENIC_RADIUS:
				nearby_landmarks += 1

		for scell: Vector2i in surveyed:
			if not bool(surveyed[scell]):
				continue
			if Vector2(scell - cell).length() <= HOTEL_SCENIC_RADIUS:
				var dep: Dictionary = subsurface.get(scell, {})
				if not flag_cells.has(scell) and not str(dep.get("scenic_landmark", "")).is_empty():
					nearby_landmarks += 1

		for ocell: Vector2i in buildings:
			if ocell == cell:
				continue
			var ob: Dictionary = buildings[ocell]
			if not _is_operational(ob):
				continue
			if Vector2(ocell - cell).length() <= HOTEL_HAZARD_RADIUS:
				var okind := BuildingCatalog.canonical_kind(str(ob.get("kind", "")))
				if okind == "mine":
					nearby_mines += 1
				elif okind == "reactor":
					nearby_reactors += 1

		var unflagged_bonus := minf(
			HOTEL_MAX_UNFLAGGED_LANDMARK_BONUS,
			float(nearby_landmarks) * HOTEL_LANDMARK_BONUS
		)
		var scenic_bonus := minf(
			HOTEL_MAX_SCENIC_BONUS,
			float(nearby_flags) * HOTEL_FLAG_BONUS + unflagged_bonus
		)
		var industrial_penalty := (
			float(nearby_mines) * HOTEL_MINE_PENALTY
			+ float(nearby_reactors) * HOTEL_REACTOR_PENALTY
		)
		var appeal := maxf(HOTEL_MIN_APPEAL, 1.0 + scenic_bonus - industrial_penalty)
		var base_rate := float(data.get("tourism_base_rate", HOTEL_DEFAULT_BASE_RATE))

		var occupied := 0
		var revenue := 0.0
		if is_active and crew_safe and not strike_halted:
			active_hotels += 1
			var morale_factor := clampf((morale - 25.0) / 65.0, 0.2, 1.0)
			var demand_ratio := clampf(morale_factor * minf(1.25, appeal), 0.1, 1.0)
			occupied = clampi(int(round(float(cap) * demand_ratio)), 0, cap)
			revenue = float(occupied) * base_rate * appeal

		total_tourists += occupied
		total_revenue += revenue
		hotel_entries.append({
			"cell": cell,
			"capacity": cap,
			"tourists": occupied,
			"active": is_active,
			"scenic_bonus": scenic_bonus,
			"industrial_penalty": industrial_penalty,
			"appeal": appeal,
			"daily_revenue": revenue,
			"nearby_flags": nearby_flags,
			"nearby_landmarks": nearby_landmarks,
			"nearby_deposits": nearby_deposits,
			"nearby_mines": nearby_mines,
			"nearby_reactors": nearby_reactors,
		})

	var summary := {
		"hotel_count": hotel_count,
		"active_hotels": active_hotels,
		"tourist_capacity": total_capacity,
		"tourists": total_tourists,
		"daily_revenue": total_revenue,
		"hotels": hotel_entries,
	}
	last_tourism = summary
	return summary


func refresh_snapshots(context: Dictionary) -> void:
	var buildings: Dictionary = context.get("buildings", {})
	var catalog: Dictionary = context.get("catalog", BuildingCatalog.DATA)
	var blocked: Dictionary = context.get("blocked", {})
	var surveyed: Dictionary = context.get("surveyed", {})
	var subsurface: Dictionary = context.get("subsurface", {})
	var flags: Dictionary = context.get("flags", {})
	var morale := float(context.get("morale", 85.0))
	var crew_safe := bool(context.get("crew_safe", false))
	evaluate_habitation(buildings, catalog)
	evaluate_tourism(buildings, blocked, surveyed, subsurface, flags, morale, crew_safe, catalog)
	last_unrest = _build_unrest_summary()


func step_day(context: Dictionary) -> Dictionary:
	var day := int(context.get("day", 1))
	var buildings: Dictionary = context.get("buildings", {})
	var catalog: Dictionary = context.get("catalog", BuildingCatalog.DATA)
	var blocked: Dictionary = context.get("blocked", {})
	var surveyed: Dictionary = context.get("surveyed", {})
	var subsurface: Dictionary = context.get("subsurface", {})
	var flags: Dictionary = context.get("flags", {})
	var crew := int(context.get("crew", 0))
	var safe_crew := int(context.get("safe_crew", 0))
	var crew_safe := crew > 0 and safe_crew == crew
	var morale := float(context.get("morale", 85.0))

	var reports: Array[String] = []
	var hab := evaluate_habitation(buildings, catalog)
	var comfort_morale_delta := float(hab["comfort_morale_bonus"]) if crew_safe else 0.0
	var labor_morale_delta := 0.0

	# Check active habitation build commitment.
	if not commitment.is_empty():
		var target_upgraded := int(commitment.get("target_upgraded_habs", 1))
		var target_safe_cap := int(commitment.get("target_safe_capacity", 0))
		var upgraded_now := int(hab["tier_counts"].get(2, 0)) + int(hab["tier_counts"].get(3, 0))
		var safe_now := int(hab["safe_capacity"])
		var deadline_day := int(commitment.get("deadline_day", day))
		if (upgraded_now >= target_upgraded and safe_now >= target_safe_cap) or (safe_now >= target_safe_cap and target_upgraded <= 0):
			commitment = {}
			truce_days = maxi(truce_days, COMMITMENT_TRUCE_DAYS)
			labor_morale_delta += COMMITMENT_FULFILLED_MORALE_BOOST
			reports.append("Habitation commitment fulfilled! Crew morale rises (+%.0f)." % COMMITMENT_FULFILLED_MORALE_BOOST)
		elif day > deadline_day:
			commitment = {}
			truce_days = 0
			labor_morale_delta += COMMITMENT_BREACH_MORALE_PENALTY
			_set_stage(STAGE_STRIKE, reports, "Broken habitation commitment! Workers call an immediate strike.")

	# Advance reduced-shift schedule if active.
	if shift_adjustment_days > 0:
		shift_adjustment_days -= 1
		labor_morale_delta += SHIFT_ADJUSTMENT_DAILY_MORALE
		if shift_adjustment_days == 0:
			reports.append("Reduced shift schedule concluded; normal shifts resumed.")

	if truce_days > 0:
		truce_days -= 1

	var effective_morale := clampf(morale + comfort_morale_delta + labor_morale_delta, 0.0, 100.0)
	var prev_stage := stage

	if crew <= 0:
		if stage != STAGE_CALM:
			stage = STAGE_CALM
			days_in_stage = 0
			strike_recovery_days = 0
	elif truce_days > 0:
		# Truce holds unrest at calm while active (unless a commitment breach forced strike above).
		if stage != STAGE_CALM and stage != STAGE_STRIKE:
			stage = STAGE_CALM
			days_in_stage = 0
	else:
		_advance_unrest_state(effective_morale, reports)

	if stage == STAGE_MINER_FIGHTS and prev_stage == STAGE_MINER_FIGHTS:
		# Ongoing fights create mild friction.
		labor_morale_delta -= 0.5

	var tourism := evaluate_tourism(
		buildings, blocked, surveyed, subsurface, flags, effective_morale, crew_safe, catalog
	)
	var tourism_revenue := float(tourism["daily_revenue"])

	last_unrest = _build_unrest_summary()
	return {
		"comfort_morale_delta": comfort_morale_delta,
		"labor_morale_delta": labor_morale_delta,
		"tourism_revenue": tourism_revenue,
		"production_multiplier": current_production_multiplier(),
		"stage": stage,
		"stage_changed": stage != prev_stage,
		"reports": reports,
		"habitation": hab,
		"tourism": tourism,
		"unrest": last_unrest,
	}


func _set_stage(new_stage: String, reports: Array[String], message: String = "") -> void:
	if stage != new_stage:
		stage = new_stage
		days_in_stage = 0
		strike_recovery_days = 0
		if not message.is_empty():
			reports.append(message)


func _advance_unrest_state(effective_morale: float, reports: Array[String]) -> void:
	days_in_stage += 1
	match stage:
		STAGE_CALM:
			if effective_morale < MORALE_STRIKE_THRESHOLD:
				_set_stage(STAGE_STRIKE, reports, "Labor alert: severe morale collapse triggered a formal colony strike!")
			elif effective_morale < MORALE_SLOWDOWN_THRESHOLD:
				_set_stage(STAGE_SLOWDOWN, reports, "Labor alert: crew work slowdown in effect (65% production).")
			elif effective_morale < MORALE_FIGHTS_THRESHOLD:
				_set_stage(STAGE_MINER_FIGHTS, reports, "Labor warning: miner fights reported in work shifts (85% production).")
			elif effective_morale < MORALE_DISCONTENT_THRESHOLD:
				_set_stage(STAGE_DISCONTENT, reports, "Labor notice: crew discontent rising (95% production).")
		STAGE_DISCONTENT:
			if effective_morale >= MORALE_CALM_RECOVERY_THRESHOLD:
				_set_stage(STAGE_CALM, reports, "Labor notice: crew morale stabilized; discontent subsided.")
			elif effective_morale < MORALE_FIGHTS_THRESHOLD or days_in_stage >= ESCALATION_HOLD_DAYS:
				_set_stage(STAGE_MINER_FIGHTS, reports, "Labor warning: discontent escalated to miner fights (85% production).")
		STAGE_MINER_FIGHTS:
			if effective_morale >= MORALE_CALM_RECOVERY_THRESHOLD:
				_set_stage(STAGE_CALM, reports, "Labor notice: workplace tensions eased; operations back to normal.")
			elif effective_morale < MORALE_SLOWDOWN_THRESHOLD or days_in_stage >= ESCALATION_HOLD_DAYS:
				_set_stage(STAGE_SLOWDOWN, reports, "Labor alert: crews initiated a work slowdown (65% production). Negotiation open.")
		STAGE_SLOWDOWN:
			if effective_morale >= MORALE_CALM_RECOVERY_THRESHOLD:
				_set_stage(STAGE_CALM, reports, "Labor notice: work slowdown ended as morale recovered.")
			elif effective_morale < MORALE_STRIKE_THRESHOLD or days_in_stage >= ESCALATION_HOLD_DAYS:
				_set_stage(STAGE_STRIKE, reports, "Labor crisis: formal strike declared! Production halted until negotiated.")
		STAGE_STRIKE:
			if effective_morale >= MORALE_STRIKE_AUTO_RECOVERY_THRESHOLD:
				strike_recovery_days += 1
				if strike_recovery_days >= STRIKE_RECOVERY_HOLD_DAYS:
					_set_stage(STAGE_CALM, reports, "Labor notice: strike ended after sustained morale recovery.")
			else:
				strike_recovery_days = 0


func get_negotiation_options(crew_count: int, credits: float, hab_summary: Dictionary = {}) -> Array[Dictionary]:
	var active_hab := hab_summary if not hab_summary.is_empty() else last_habitation
	var cost := concession_cost(crew_count)
	var current_upgraded := (
		int(active_hab.get("tier_counts", {}).get(2, 0))
		+ int(active_hab.get("tier_counts", {}).get(3, 0))
	)
	var current_safe := int(active_hab.get("safe_capacity", 0))
	var available := can_negotiate()
	return [
		{
			"id": NEGOTIATION_CONCESSION,
			"title": "Hazard & wage concession",
			"description": "Pay %.0f credits to settle immediately (+%.0f morale, %d-day truce)." % [
				cost, CONCESSION_MORALE_BOOST, CONCESSION_TRUCE_DAYS
			],
			"cost": cost,
			"available": available and credits >= cost,
			"reason": "" if not available else ("" if credits >= cost else "Insufficient credits."),
			"morale_delta": CONCESSION_MORALE_BOOST,
			"truce_days": CONCESSION_TRUCE_DAYS,
		},
		{
			"id": NEGOTIATION_BUILD_COMMITMENT,
			"title": "Habitation upgrade commitment",
			"description": "Commit to bring an upgraded habitat online within %d days (+%.0f morale now; +%.0f on completion, %.0f if broken)." % [
				COMMITMENT_DURATION_DAYS,
				COMMITMENT_INITIAL_MORALE_BOOST,
				COMMITMENT_FULFILLED_MORALE_BOOST,
				COMMITMENT_BREACH_MORALE_PENALTY,
			],
			"cost": 0.0,
			"available": available and commitment.is_empty(),
			"reason": "" if not available else ("" if commitment.is_empty() else "A habitation commitment is already active."),
			"morale_delta": COMMITMENT_INITIAL_MORALE_BOOST,
			"deadline_days": COMMITMENT_DURATION_DAYS,
			"target_upgraded_habs": current_upgraded + 1,
			"target_safe_capacity": current_safe + 16,
		},
		{
			"id": NEGOTIATION_SHIFT_ADJUSTMENT,
			"title": "Reduced shift schedule",
			"description": "Cap production at %.0f%% for %d days to relieve fatigue (+%.0f morale now, +%.1f/day)." % [
				SHIFT_ADJUSTMENT_MULTIPLIER * 100.0,
				SHIFT_ADJUSTMENT_DAYS,
				SHIFT_ADJUSTMENT_INITIAL_MORALE_BOOST,
				SHIFT_ADJUSTMENT_DAILY_MORALE,
			],
			"cost": 0.0,
			"available": available,
			"reason": "",
			"morale_delta": SHIFT_ADJUSTMENT_INITIAL_MORALE_BOOST,
			"duration_days": SHIFT_ADJUSTMENT_DAYS,
			"production_multiplier": SHIFT_ADJUSTMENT_MULTIPLIER,
		},
	]


func negotiate(option_id: String, context: Dictionary) -> Dictionary:
	if not (option_id in VALID_NEGOTIATIONS):
		return {"ok": false, "error": "Unknown negotiation option: %s." % option_id}
	if not can_negotiate():
		return {"ok": false, "error": "Negotiation is only available during a work slowdown or strike."}

	var day := int(context.get("day", 1))
	var crew := int(context.get("crew", 0))
	var credits := float(context.get("credits", 0.0))
	var hab: Dictionary = context.get("habitation", last_habitation)

	match option_id:
		NEGOTIATION_CONCESSION:
			var cost := concession_cost(crew)
			if credits < cost:
				return {
					"ok": false,
					"error": "Need %.0f credits for wage concession (have %.0f)." % [cost, credits],
				}
			stage = STAGE_CALM
			days_in_stage = 0
			strike_recovery_days = 0
			truce_days = maxi(truce_days, CONCESSION_TRUCE_DAYS)
			last_unrest = _build_unrest_summary()
			return {
				"ok": true,
				"error": "",
				"option": option_id,
				"credit_cost": cost,
				"morale_delta": CONCESSION_MORALE_BOOST,
				"stage": stage,
				"report": "Labor concession settled for %.0f credits (+%.0f morale, %d-day truce)." % [
					cost, CONCESSION_MORALE_BOOST, CONCESSION_TRUCE_DAYS
				],
			}
		NEGOTIATION_BUILD_COMMITMENT:
			if not commitment.is_empty():
				return {"ok": false, "error": "A habitation upgrade commitment is already active."}
			var upgraded_now := (
				int(hab.get("tier_counts", {}).get(2, 0))
				+ int(hab.get("tier_counts", {}).get(3, 0))
			)
			var safe_now := int(hab.get("safe_capacity", 0))
			commitment = {
				"kind": "habitation_upgrade",
				"created_day": day,
				"deadline_day": day + COMMITMENT_DURATION_DAYS,
				"target_upgraded_habs": upgraded_now + 1,
				"target_safe_capacity": safe_now + 16,
			}
			stage = STAGE_CALM
			days_in_stage = 0
			strike_recovery_days = 0
			truce_days = maxi(truce_days, COMMITMENT_DURATION_DAYS)
			last_unrest = _build_unrest_summary()
			return {
				"ok": true,
				"error": "",
				"option": option_id,
				"credit_cost": 0.0,
				"morale_delta": COMMITMENT_INITIAL_MORALE_BOOST,
				"stage": stage,
				"commitment": commitment.duplicate(true),
				"report": "Labor agreement signed: bring an upgraded habitat online by Day %d." % int(commitment["deadline_day"]),
			}
		NEGOTIATION_SHIFT_ADJUSTMENT:
			stage = STAGE_CALM
			days_in_stage = 0
			strike_recovery_days = 0
			shift_adjustment_days = maxi(shift_adjustment_days, SHIFT_ADJUSTMENT_DAYS)
			truce_days = maxi(truce_days, SHIFT_ADJUSTMENT_TRUCE_DAYS)
			last_unrest = _build_unrest_summary()
			return {
				"ok": true,
				"error": "",
				"option": option_id,
				"credit_cost": 0.0,
				"morale_delta": SHIFT_ADJUSTMENT_INITIAL_MORALE_BOOST,
				"stage": stage,
				"report": "Shift adjustment enacted: 75%% output for %d days while morale recovers." % SHIFT_ADJUSTMENT_DAYS,
			}
	return {"ok": false, "error": "Unhandled negotiation option."}


func _build_unrest_summary() -> Dictionary:
	return {
		"stage": stage,
		"days_in_stage": days_in_stage,
		"strike_recovery_days": strike_recovery_days,
		"truce_days": truce_days,
		"shift_adjustment_days": shift_adjustment_days,
		"production_multiplier": current_production_multiplier(),
		"can_negotiate": can_negotiate(),
		"commitment": commitment.duplicate(true),
	}


func export_state() -> Dictionary:
	return {
		"stage": stage,
		"days_in_stage": days_in_stage,
		"strike_recovery_days": strike_recovery_days,
		"truce_days": truce_days,
		"shift_adjustment_days": shift_adjustment_days,
		"commitment": commitment.duplicate(true),
	}


func import_state(raw: Variant) -> void:
	reset()
	if not (raw is Dictionary):
		return
	var data: Dictionary = raw
	var raw_stage := str(data.get("stage", STAGE_CALM))
	stage = raw_stage if raw_stage in VALID_STAGES else STAGE_CALM
	days_in_stage = maxi(0, int(data.get("days_in_stage", 0)))
	strike_recovery_days = maxi(0, int(data.get("strike_recovery_days", 0)))
	truce_days = maxi(0, int(data.get("truce_days", 0)))
	shift_adjustment_days = maxi(0, int(data.get("shift_adjustment_days", 0)))
	var raw_commit: Variant = data.get("commitment", {})
	if raw_commit is Dictionary and not (raw_commit as Dictionary).is_empty():
		var c: Dictionary = raw_commit
		commitment = {
			"kind": str(c.get("kind", "habitation_upgrade")),
			"created_day": maxi(1, int(c.get("created_day", 1))),
			"deadline_day": maxi(1, int(c.get("deadline_day", 1))),
			"target_upgraded_habs": maxi(0, int(c.get("target_upgraded_habs", 1))),
			"target_safe_capacity": maxi(0, int(c.get("target_safe_capacity", 0))),
		}
	else:
		commitment = {}
	last_unrest = _build_unrest_summary()
