class_name ScenarioSystem
extends RefCounted

## Authored scenario catalog, tutorial progression, configurable sandbox,
## objective/failure evaluation, and idempotent reward persistence (#13).

const STATUS_ACTIVE := "active"
const STATUS_WON := "won"
const STATUS_FAILED := "failed"
const STATUS_CONTINUED := "continued"

const VALID_STATUSES: Array[String] = [
	STATUS_ACTIVE, STATUS_WON, STATUS_FAILED, STATUS_CONTINUED
]

const VALID_CATEGORIES: Array[String] = [
	"charter", "tutorial", "campaign", "sandbox"
]

const VALID_DIFFICULTIES: Array[String] = [
	"relaxed", "standard", "challenging"
]

const VALID_RULE_KINDS: Array[String] = [
	"founding_charter",
	"min_buildings_total",
	"min_active_any_kind",
	"min_active_kind",
	"min_built_any_kind",
	"min_built_all_kinds",
	"night_safe_survived",
	"recovered_from_outage",
	"min_flags",
	"min_science",
	"min_exports",
	"min_safe_crew",
	"min_supplies",
	"combined_goal",
]

const SCENARIOS: Dictionary = {
	"founding_charter": {
		"id": "founding_charter",
		"name": "Founding Charter",
		"category": "charter",
		"summary": "Establish a self-sustaining starter lunar outpost by Day 30.",
		"initial": {
			"starting_credits": 1800.0,
			"site_seed": 1972,
			"survey_seed": 4242,
			"funding_multiplier": 1.0,
			"difficulty": "standard",
			"hazard_severity": HazardSystem.SEVERITY_OFF,
			"destructive_hazards": false,
		},
		"objectives": [
			{
				"id": "charter_complete",
				"title": "Complete Founding Charter",
				"description": "Reach Day 30 with >= 30 science, >= 40 exports, all crew safe, and morale >= 65.",
				"optional": false,
				"rule": {
					"kind": "founding_charter",
					"min_day": 30,
					"min_science": 30.0,
					"min_exports": 40.0,
					"min_morale": 65.0,
				},
				"reward_credits": 0.0,
				"reward_morale": 0.0,
			},
		],
		"failure_rules": {},
	},
	"tutorial": {
		"id": "tutorial",
		"name": "SELENE Onboarding Tutorial",
		"category": "tutorial",
		"summary": "Learn module placement, utility connectivity, lunar night preparation, and outage recovery without a forced build order.",
		"initial": {
			"starting_credits": 2200.0,
			"site_seed": 1972,
			"survey_seed": 4242,
			"funding_multiplier": 1.15,
			"difficulty": "relaxed",
			"hazard_severity": HazardSystem.SEVERITY_OFF,
			"destructive_hazards": false,
		},
		"objectives": [
			{
				"id": "tut_place_module",
				"title": "Expand the Outpost",
				"description": "Commission at least one additional module connected to your starter colony (any valid layout).",
				"optional": false,
				"rule": {"kind": "min_buildings_total", "count": 7},
				"reward_credits": 100.0,
				"reward_morale": 2.0,
			},
			{
				"id": "tut_crewed_ops",
				"title": "Bring Crewed Operations Online",
				"description": "Operate an active Science Lab or Regolith Refinery with power and service-corridor crew access.",
				"optional": false,
				"rule": {"kind": "min_active_any_kind", "kinds": ["lab", "mine"], "count": 1},
				"reward_credits": 120.0,
				"reward_morale": 2.0,
			},
			{
				"id": "tut_night_prep",
				"title": "Prepare for Lunar Night",
				"description": "Commission a Fission Reactor or Battery Bank so life support survives when solar drops.",
				"optional": false,
				"rule": {"kind": "min_built_any_kind", "kinds": ["reactor", "battery"], "count": 1},
				"reward_credits": 150.0,
				"reward_morale": 3.0,
			},
			{
				"id": "tut_survive_night",
				"title": "Survive Lunar Night",
				"description": "Keep all colony crew safely supplied during a Lunar Night day.",
				"optional": false,
				"rule": {"kind": "night_safe_survived"},
				"reward_credits": 200.0,
				"reward_morale": 5.0,
			},
			{
				"id": "tut_recovery",
				"title": "Outage Recovery Drill (Optional)",
				"description": "Recover cleanly from a life-support shortage back to 100% safe crew.",
				"optional": true,
				"rule": {"kind": "recovered_from_outage"},
				"reward_credits": 100.0,
				"reward_morale": 3.0,
			},
		],
		"failure_rules": {},
	},
	"research_settlement": {
		"id": "research_settlement",
		"name": "Research Settlement",
		"category": "campaign",
		"summary": "Build a science-first lunar observatory outpost driven by lab prospecting, survey flags, and high crew morale.",
		"initial": {
			"starting_credits": 2000.0,
			"site_seed": 2101,
			"survey_seed": 5101,
			"funding_multiplier": 1.1,
			"difficulty": "standard",
			"hazard_severity": HazardSystem.SEVERITY_LOW,
			"destructive_hazards": false,
		},
		"objectives": [
			{
				"id": "rs_labs",
				"title": "Dual Science Wing",
				"description": "Operate at least 2 active Science Labs simultaneously.",
				"optional": false,
				"rule": {"kind": "min_active_kind", "target_kind": "lab", "count": 2},
				"reward_credits": 150.0,
				"reward_morale": 3.0,
			},
			{
				"id": "rs_survey_flags",
				"title": "Selenographic Survey",
				"description": "Plant at least 3 active Survey Flags across explored terrain.",
				"optional": false,
				"rule": {"kind": "min_flags", "count": 3},
				"reward_credits": 120.0,
				"reward_morale": 2.0,
			},
			{
				"id": "rs_science_goal",
				"title": "Research Charter",
				"description": "Reach 60 Science with >= 16 safe crew and Morale >= 70.",
				"optional": false,
				"rule": {
					"kind": "combined_goal",
					"min_science": 60.0,
					"min_safe_crew": 16,
					"min_morale": 70.0,
					"require_crew_safe": true,
				},
				"reward_credits": 250.0,
				"reward_morale": 5.0,
			},
			{
				"id": "rs_night_buffer",
				"title": "Buffered Night Ops (Optional)",
				"description": "Commission a Battery Bank and survive Lunar Night with all crew safe.",
				"optional": true,
				"rule": {"kind": "min_built_any_kind", "kinds": ["battery"], "count": 1},
				"reward_credits": 180.0,
				"reward_morale": 2.0,
			},
		],
		"failure_rules": {
			"morale_collapse_threshold": 15.0,
			"morale_collapse_days": 5,
			"bankruptcy_threshold": -400.0,
			"bankruptcy_days": 5,
		},
	},
	"cislunar_fuel_depot": {
		"id": "cislunar_fuel_depot",
		"name": "Cislunar Fuel Depot",
		"category": "campaign",
		"summary": "Scale industrial exports and utility storage reserves on a tight 60-day orbital supply contract.",
		"initial": {
			"starting_credits": 2200.0,
			"site_seed": 2202,
			"survey_seed": 5202,
			"funding_multiplier": 1.0,
			"difficulty": "standard",
			"hazard_severity": HazardSystem.SEVERITY_LOW,
			"destructive_hazards": false,
		},
		"objectives": [
			{
				"id": "cfd_refineries",
				"title": "Industrial Refining",
				"description": "Operate at least 2 active Regolith Refineries simultaneously.",
				"optional": false,
				"rule": {"kind": "min_active_kind", "target_kind": "mine", "count": 2},
				"reward_credits": 150.0,
				"reward_morale": 2.0,
			},
			{
				"id": "cfd_reserves",
				"title": "Utility Reserve Tankage",
				"description": "Commission both a Water Tank Farm and an Oxygen Reserve.",
				"optional": false,
				"rule": {"kind": "min_built_all_kinds", "kinds": ["water_tank", "oxygen_tank"]},
				"reward_credits": 180.0,
				"reward_morale": 3.0,
			},
			{
				"id": "cfd_export_quota",
				"title": "Orbital Export Quota",
				"description": "Deliver 90 Exports before Day 60 with all crew safe and Morale >= 65.",
				"optional": false,
				"rule": {
					"kind": "combined_goal",
					"min_exports": 90.0,
					"min_morale": 65.0,
					"require_crew_safe": true,
				},
				"reward_credits": 300.0,
				"reward_morale": 5.0,
			},
			{
				"id": "cfd_radiator",
				"title": "Thermal Safety Margin (Optional)",
				"description": "Commission a Thermal Radiator to safeguard reactor cooling.",
				"optional": true,
				"rule": {"kind": "min_built_any_kind", "kinds": ["radiator"], "count": 1},
				"reward_credits": 150.0,
				"reward_morale": 2.0,
			},
		],
		"failure_rules": {
			"deadline_day": 60,
			"bankruptcy_threshold": -500.0,
			"bankruptcy_days": 5,
		},
	},
	"mars_support_outpost": {
		"id": "mars_support_outpost",
		"name": "Mars-Support Outpost",
		"category": "campaign",
		"summary": "Build a resilient deep-space staging colony integrating crew scale, science, exports, and thermal/power buffers under active hazards.",
		"initial": {
			"starting_credits": 2600.0,
			"site_seed": 2303,
			"survey_seed": 5303,
			"funding_multiplier": 1.0,
			"difficulty": "challenging",
			"hazard_severity": HazardSystem.SEVERITY_STANDARD,
			"destructive_hazards": false,
		},
		"objectives": [
			{
				"id": "mso_crew",
				"title": "Deep-Space Staging Crew",
				"description": "Maintain at least 24 safe crew across connected habitats.",
				"optional": false,
				"rule": {"kind": "min_safe_crew", "count": 24},
				"reward_credits": 200.0,
				"reward_morale": 3.0,
			},
			{
				"id": "mso_resilience",
				"title": "Grid & Thermal Resilience",
				"description": "Commission both a Battery Bank and a Thermal Radiator.",
				"optional": false,
				"rule": {"kind": "min_built_all_kinds", "kinds": ["battery", "radiator"]},
				"reward_credits": 200.0,
				"reward_morale": 3.0,
			},
			{
				"id": "mso_staging_readiness",
				"title": "Mars Transfer Readiness",
				"description": "Reach 75 Science and 100 Exports with all crew safe and Morale >= 70.",
				"optional": false,
				"rule": {
					"kind": "combined_goal",
					"min_science": 75.0,
					"min_exports": 100.0,
					"min_morale": 70.0,
					"require_crew_safe": true,
				},
				"reward_credits": 400.0,
				"reward_morale": 6.0,
			},
			{
				"id": "mso_supply_stockpile",
				"title": "Strategic Supply Stockpile (Optional)",
				"description": "Accumulate at least 12 t of colony supplies.",
				"optional": true,
				"rule": {"kind": "min_supplies", "amount": 12.0},
				"reward_credits": 250.0,
				"reward_morale": 3.0,
			},
		],
		"failure_rules": {
			"deadline_day": 75,
			"morale_collapse_threshold": 15.0,
			"morale_collapse_days": 5,
			"bankruptcy_threshold": -600.0,
			"bankruptcy_days": 5,
		},
	},
	"sandbox": {
		"id": "sandbox",
		"name": "Lunar Sandbox",
		"category": "sandbox",
		"summary": "Open-ended lunar colonization with custom seed, funding, difficulty, and hazard settings.",
		"initial": {
			"starting_credits": 3000.0,
			"site_seed": 1972,
			"survey_seed": 4242,
			"funding_multiplier": 1.0,
			"difficulty": "standard",
			"hazard_severity": HazardSystem.SEVERITY_OFF,
			"destructive_hazards": false,
		},
		"objectives": [
			{
				"id": "sb_first_night",
				"title": "First Lunar Night (Optional)",
				"description": "Keep all crew safely supplied through a Lunar Night.",
				"optional": true,
				"rule": {"kind": "night_safe_survived"},
				"reward_credits": 0.0,
				"reward_morale": 0.0,
			},
		],
		"failure_rules": {},
	},
}

var scenario_id: String = "founding_charter"
var status: String = STATUS_ACTIVE
var failure_reason: String = ""
var completed_objectives: Dictionary = {}
var rewards_granted: Dictionary = {}
var sandbox_config: Dictionary = {}
var funding_multiplier: float = 1.0
var difficulty: String = "standard"

var night_safe_survived: bool = false
var outage_seen: bool = false
var recovered_from_outage: bool = false
var low_morale_streak: int = 0
var bankruptcy_streak: int = 0


func _init() -> void:
	configure("founding_charter")


static func has_scenario(id: String) -> bool:
	return SCENARIOS.has(id)


static func list_scenarios() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in [
		"founding_charter",
		"tutorial",
		"research_settlement",
		"cislunar_fuel_depot",
		"mars_support_outpost",
		"sandbox",
	]:
		if SCENARIOS.has(id):
			result.append((SCENARIOS[id] as Dictionary).duplicate(true))
	return result


static func definition(id: String) -> Dictionary:
	if SCENARIOS.has(id):
		return (SCENARIOS[id] as Dictionary).duplicate(true)
	return (SCENARIOS["founding_charter"] as Dictionary).duplicate(true)


static func validate_definitions() -> Dictionary:
	var errors: Array[String] = []
	for key: Variant in SCENARIOS:
		var sid := str(key)
		var def: Dictionary = SCENARIOS[sid]
		if str(def.get("id", "")) != sid:
			errors.append("Scenario key '%s' mismatches internal id." % sid)
		if not (str(def.get("category", "")) in VALID_CATEGORIES):
			errors.append("Scenario '%s' has invalid category." % sid)
		var init_cfg: Dictionary = def.get("initial", {})
		if float(init_cfg.get("starting_credits", -1.0)) < 0.0:
			errors.append("Scenario '%s' has negative starting_credits." % sid)
		if not (str(init_cfg.get("hazard_severity", "")) in HazardSystem.VALID_SEVERITIES):
			errors.append("Scenario '%s' has invalid hazard_severity." % sid)
		var objs: Array = def.get("objectives", [])
		var seen_ids: Dictionary = {}
		var primary_count := 0
		for obj: Dictionary in objs:
			var oid := str(obj.get("id", ""))
			if oid.is_empty() or seen_ids.has(oid):
				errors.append("Scenario '%s' has missing or duplicate objective id '%s'." % [sid, oid])
			seen_ids[oid] = true
			if not bool(obj.get("optional", false)):
				primary_count += 1
			var rule: Dictionary = obj.get("rule", {})
			var rkind := str(rule.get("kind", ""))
			if not (rkind in VALID_RULE_KINDS):
				errors.append("Scenario '%s' objective '%s' has unknown rule kind '%s'." % [sid, oid, rkind])
			if float(obj.get("reward_credits", 0.0)) < 0.0:
				errors.append("Scenario '%s' objective '%s' has negative reward_credits." % [sid, oid])
		if str(def.get("category", "")) != "sandbox" and primary_count <= 0:
			errors.append("Non-sandbox scenario '%s' must define at least one primary objective." % sid)
	return {"ok": errors.is_empty(), "errors": errors}


func configure(new_scenario_id: String, options: Dictionary = {}) -> Dictionary:
	if not has_scenario(new_scenario_id):
		return {"ok": false, "error": "Unknown scenario: %s." % new_scenario_id}
	var def := definition(new_scenario_id)
	var init_cfg: Dictionary = (def["initial"] as Dictionary).duplicate(true)

	# Allow explicit sandbox overrides (or safe difficulty/seed overrides when requested).
	var cfg_credits := float(init_cfg["starting_credits"])
	var cfg_seed := int(init_cfg["site_seed"])
	var cfg_survey_seed := int(init_cfg["survey_seed"])
	var cfg_funding := float(init_cfg["funding_multiplier"])
	var cfg_diff := str(init_cfg["difficulty"])
	var cfg_hazard := str(init_cfg["hazard_severity"])
	var cfg_destructive := bool(init_cfg["destructive_hazards"])

	if options.has("starting_credits"):
		var raw_c := float(options["starting_credits"])
		if is_nan(raw_c) or is_inf(raw_c) or raw_c < 200.0 or raw_c > 100000.0:
			return {"ok": false, "error": "Sandbox starting_credits must be between 200 and 100000."}
		cfg_credits = raw_c
	if options.has("site_seed"):
		cfg_seed = int(options["site_seed"])
	if options.has("survey_seed"):
		cfg_survey_seed = int(options["survey_seed"])
	if options.has("funding_multiplier"):
		var raw_f := float(options["funding_multiplier"])
		if is_nan(raw_f) or is_inf(raw_f) or raw_f < 0.25 or raw_f > 3.0:
			return {"ok": false, "error": "Sandbox funding_multiplier must be between 0.25 and 3.0."}
		cfg_funding = raw_f
	if options.has("difficulty"):
		var raw_d := str(options["difficulty"])
		if not (raw_d in VALID_DIFFICULTIES):
			return {"ok": false, "error": "Invalid difficulty: %s." % raw_d}
		cfg_diff = raw_d
	if options.has("hazard_severity"):
		var raw_h := str(options["hazard_severity"])
		if not (raw_h in HazardSystem.VALID_SEVERITIES):
			return {"ok": false, "error": "Invalid hazard_severity: %s." % raw_h}
		cfg_hazard = raw_h
	if options.has("destructive_hazards"):
		cfg_destructive = bool(options["destructive_hazards"])

	scenario_id = new_scenario_id
	status = STATUS_ACTIVE
	failure_reason = ""
	completed_objectives = {}
	rewards_granted = {}
	funding_multiplier = cfg_funding
	difficulty = cfg_diff
	night_safe_survived = false
	outage_seen = false
	recovered_from_outage = false
	low_morale_streak = 0
	bankruptcy_streak = 0
	sandbox_config = {
		"starting_credits": cfg_credits,
		"site_seed": cfg_seed,
		"survey_seed": cfg_survey_seed,
		"funding_multiplier": cfg_funding,
		"difficulty": cfg_diff,
		"hazard_severity": cfg_hazard,
		"destructive_hazards": cfg_destructive,
	}
	return {"ok": true, "error": "", "config": sandbox_config.duplicate(true)}


func continue_after_win() -> bool:
	if status != STATUS_WON:
		return false
	status = STATUS_CONTINUED
	return true


func _is_operational(b: Dictionary) -> bool:
	return (
		float(b.get("build_progress", 1.0)) >= 1.0
		and str(b.get("condition", "operational")) == "operational"
		and not bool(b.get("isolated", false))
	)


func _evaluate_rule(rule: Dictionary, ctx: Dictionary) -> bool:
	var kind := str(rule.get("kind", ""))
	var buildings: Dictionary = ctx.get("buildings", {})
	var day := int(ctx.get("day", 1))
	var science := float(ctx.get("science", 0.0))
	var exports := float(ctx.get("exports", 0.0))
	var supplies := float(ctx.get("supplies", 0.0))
	var morale := float(ctx.get("morale", 0.0))
	var safe_crew := int(ctx.get("safe_crew", 0))
	var crew_safe := bool(ctx.get("crew_safe", false))
	var active_flags := int(ctx.get("active_flags", 0))

	match kind:
		"founding_charter":
			return (
				day >= int(rule.get("min_day", 30))
				and science >= float(rule.get("min_science", 30.0))
				and exports >= float(rule.get("min_exports", 40.0))
				and crew_safe
				and morale >= float(rule.get("min_morale", 65.0))
			)
		"min_buildings_total":
			var op_count := 0
			for cell: Variant in buildings:
				if _is_operational(buildings[cell]):
					op_count += 1
			return op_count >= int(rule.get("count", 1))
		"min_active_any_kind":
			var allowed: Array = rule.get("kinds", [])
			var active_count := 0
			for cell: Variant in buildings:
				var b: Dictionary = buildings[cell]
				if _is_operational(b) and bool(b.get("active", false)) and (str(b.get("kind", "")) in allowed):
					active_count += 1
			return active_count >= int(rule.get("count", 1))
		"min_active_kind":
			var target := str(rule.get("target_kind", ""))
			var active_count := 0
			for cell: Variant in buildings:
				var b: Dictionary = buildings[cell]
				if _is_operational(b) and bool(b.get("active", false)) and str(b.get("kind", "")) == target:
					active_count += 1
			return active_count >= int(rule.get("count", 1))
		"min_built_any_kind":
			var allowed: Array = rule.get("kinds", [])
			var built_count := 0
			for cell: Variant in buildings:
				var b: Dictionary = buildings[cell]
				if _is_operational(b) and (str(b.get("kind", "")) in allowed):
					built_count += 1
			return built_count >= int(rule.get("count", 1))
		"min_built_all_kinds":
			var req_kinds: Array = rule.get("kinds", [])
			for rk: Variant in req_kinds:
				var found := false
				for cell: Variant in buildings:
					var b: Dictionary = buildings[cell]
					if _is_operational(b) and str(b.get("kind", "")) == str(rk):
						found = true
						break
				if not found:
					return false
			return true
		"night_safe_survived":
			return night_safe_survived
		"recovered_from_outage":
			return recovered_from_outage
		"min_flags":
			return active_flags >= int(rule.get("count", 1))
		"min_science":
			return science >= float(rule.get("amount", 0.0))
		"min_exports":
			return exports >= float(rule.get("amount", 0.0))
		"min_safe_crew":
			return safe_crew >= int(rule.get("count", 1))
		"min_supplies":
			return supplies >= float(rule.get("amount", 0.0))
		"combined_goal":
			if bool(rule.get("require_crew_safe", false)) and not crew_safe:
				return false
			if rule.has("min_science") and science < float(rule["min_science"]):
				return false
			if rule.has("min_exports") and exports < float(rule["min_exports"]):
				return false
			if rule.has("min_safe_crew") and safe_crew < int(rule["min_safe_crew"]):
				return false
			if rule.has("min_morale") and morale < float(rule["min_morale"]):
				return false
			if rule.has("min_supplies") and supplies < float(rule["min_supplies"]):
				return false
			return true
	return false


func evaluate_day(context: Dictionary) -> Dictionary:
	var day := int(context.get("day", 1))
	var is_night := bool(context.get("is_night", false))
	var crew := int(context.get("crew", 0))
	var crew_safe := bool(context.get("crew_safe", false))
	var morale := float(context.get("morale", 0.0))
	var credits := float(context.get("credits", 0.0))

	if is_night and crew_safe:
		night_safe_survived = true
	if crew > 0 and not crew_safe:
		outage_seen = true
	elif outage_seen and crew_safe:
		recovered_from_outage = true

	var def := definition(scenario_id)
	var objectives: Array = def.get("objectives", [])
	var newly_completed: Array[String] = []
	var credit_reward_total := 0.0
	var morale_reward_total := 0.0
	var reports: Array[String] = []

	var primary_total := 0
	var primary_done := 0

	for obj: Dictionary in objectives:
		var oid := str(obj["id"])
		var is_optional := bool(obj.get("optional", false))
		if not is_optional:
			primary_total += 1
		var already_done := completed_objectives.has(oid)
		if not already_done and status != STATUS_FAILED:
			if _evaluate_rule(obj.get("rule", {}), context):
				completed_objectives[oid] = day
				already_done = true
				newly_completed.append(oid)
				# Idempotent reward granting: never fires twice even after reload/replay.
				if not rewards_granted.has(oid):
					rewards_granted[oid] = true
					var cr := float(obj.get("reward_credits", 0.0))
					var mr := float(obj.get("reward_morale", 0.0))
					credit_reward_total += cr
					morale_reward_total += mr
					if cr > 0.0:
						reports.append("Objective complete: %s (+%.0f cr)." % [str(obj["title"]), cr])
					elif scenario_id != "founding_charter":
						reports.append("Objective complete: %s." % str(obj["title"]))
		if already_done and not is_optional:
			primary_done += 1

	var newly_won := false
	var newly_failed := false

	if status == STATUS_ACTIVE:
		if primary_total > 0 and primary_done == primary_total:
			status = STATUS_WON
			newly_won = true
			if scenario_id == "founding_charter":
				reports.append("Founding charter complete! Continue expanding or restart.")
			else:
				reports.append("Scenario complete: %s! Continue expanding or start a new mission." % str(def["name"]))
		else:
			var fail_rules: Dictionary = def.get("failure_rules", {})
			if fail_rules.has("morale_collapse_threshold"):
				if morale <= float(fail_rules["morale_collapse_threshold"]):
					low_morale_streak += 1
				else:
					low_morale_streak = 0
				if low_morale_streak >= int(fail_rules.get("morale_collapse_days", 5)):
					status = STATUS_FAILED
					failure_reason = "Colony morale collapsed below %.0f for %d consecutive days." % [
						float(fail_rules["morale_collapse_threshold"]),
						int(fail_rules.get("morale_collapse_days", 5)),
					]
					newly_failed = true
			if status == STATUS_ACTIVE and fail_rules.has("bankruptcy_threshold"):
				if credits < float(fail_rules["bankruptcy_threshold"]):
					bankruptcy_streak += 1
				else:
					bankruptcy_streak = 0
				if bankruptcy_streak >= int(fail_rules.get("bankruptcy_days", 5)):
					status = STATUS_FAILED
					failure_reason = "Colony remained insolvent below %.0f credits for %d consecutive days." % [
						float(fail_rules["bankruptcy_threshold"]),
						int(fail_rules.get("bankruptcy_days", 5)),
					]
					newly_failed = true
			if status == STATUS_ACTIVE and fail_rules.has("deadline_day"):
				if day > int(fail_rules["deadline_day"]):
					status = STATUS_FAILED
					failure_reason = "Mission deadline (Day %d) expired before primary objectives were completed." % int(fail_rules["deadline_day"])
					newly_failed = true
			if newly_failed:
				reports.append("Scenario failed: %s" % failure_reason)

	return {
		"status": status,
		"newly_completed": newly_completed,
		"newly_won": newly_won,
		"newly_failed": newly_failed,
		"failure_reason": failure_reason,
		"credit_reward": credit_reward_total,
		"morale_reward": morale_reward_total,
		"reports": reports,
	}


func get_summary() -> Dictionary:
	var def := definition(scenario_id)
	var obj_views: Array[Dictionary] = []
	for obj: Dictionary in def.get("objectives", []):
		var oid := str(obj["id"])
		obj_views.append({
			"id": oid,
			"title": str(obj["title"]),
			"description": str(obj["description"]),
			"optional": bool(obj.get("optional", false)),
			"completed": completed_objectives.has(oid),
			"completed_day": int(completed_objectives.get(oid, 0)),
			"reward_credits": float(obj.get("reward_credits", 0.0)),
			"reward_granted": bool(rewards_granted.get(oid, false)),
		})
	return {
		"id": scenario_id,
		"name": str(def["name"]),
		"category": str(def["category"]),
		"summary": str(def["summary"]),
		"status": status,
		"failure_reason": failure_reason,
		"funding_multiplier": funding_multiplier,
		"difficulty": difficulty,
		"sandbox_config": sandbox_config.duplicate(true),
		"objectives": obj_views,
		"night_safe_survived": night_safe_survived,
		"recovered_from_outage": recovered_from_outage,
	}


func export_state() -> Dictionary:
	return {
		"scenario_id": scenario_id,
		"status": status,
		"failure_reason": failure_reason,
		"completed_objectives": completed_objectives.duplicate(true),
		"rewards_granted": rewards_granted.duplicate(true),
		"sandbox_config": sandbox_config.duplicate(true),
		"funding_multiplier": funding_multiplier,
		"difficulty": difficulty,
		"night_safe_survived": night_safe_survived,
		"outage_seen": outage_seen,
		"recovered_from_outage": recovered_from_outage,
		"low_morale_streak": low_morale_streak,
		"bankruptcy_streak": bankruptcy_streak,
	}


func import_state(raw: Variant, fallback_scenario_id: String = "founding_charter",
		fallback_charter_complete: bool = false) -> void:
	var target_id := fallback_scenario_id if has_scenario(fallback_scenario_id) else "founding_charter"
	configure(target_id)
	if not (raw is Dictionary):
		if fallback_charter_complete and target_id == "founding_charter":
			status = STATUS_WON
			completed_objectives["charter_complete"] = 30
			rewards_granted["charter_complete"] = true
		return
	var data: Dictionary = raw
	var raw_id := str(data.get("scenario_id", target_id))
	if has_scenario(raw_id):
		configure(raw_id)
	var raw_status := str(data.get("status", STATUS_ACTIVE))
	status = raw_status if raw_status in VALID_STATUSES else STATUS_ACTIVE
	failure_reason = str(data.get("failure_reason", ""))
	completed_objectives = {}
	var raw_comp: Variant = data.get("completed_objectives", {})
	if raw_comp is Dictionary:
		for k: Variant in raw_comp:
			completed_objectives[str(k)] = maxi(1, int((raw_comp as Dictionary)[k]))
	rewards_granted = {}
	var raw_rew: Variant = data.get("rewards_granted", {})
	if raw_rew is Dictionary:
		for k: Variant in raw_rew:
			if bool((raw_rew as Dictionary)[k]):
				rewards_granted[str(k)] = true
	var raw_sb: Variant = data.get("sandbox_config", {})
	if raw_sb is Dictionary and not (raw_sb as Dictionary).is_empty():
		sandbox_config = (raw_sb as Dictionary).duplicate(true)
	funding_multiplier = clampf(float(data.get("funding_multiplier", funding_multiplier)), 0.25, 3.0)
	var raw_diff := str(data.get("difficulty", difficulty))
	difficulty = raw_diff if raw_diff in VALID_DIFFICULTIES else "standard"
	night_safe_survived = bool(data.get("night_safe_survived", false))
	outage_seen = bool(data.get("outage_seen", false))
	recovered_from_outage = bool(data.get("recovered_from_outage", false))
	low_morale_streak = maxi(0, int(data.get("low_morale_streak", 0)))
	bankruptcy_streak = maxi(0, int(data.get("bankruptcy_streak", 0)))
