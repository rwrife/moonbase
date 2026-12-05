class_name ResearchTree
extends RefCounted

## Data-driven branching research graph, validation, and state container.
## Pure simulation module (no scene nodes); all state is JSON-compatible.

const BRANCH_ENERGY := "energy"
const BRANCH_LIFE_SUPPORT := "life_support"
const BRANCH_INDUSTRY := "industry"
const BRANCH_HABITATION := "habitation"

const BRANCHES: Array[String] = [
	BRANCH_ENERGY,
	BRANCH_LIFE_SUPPORT,
	BRANCH_INDUSTRY,
	BRANCH_HABITATION,
]

const BRANCH_LABELS: Dictionary = {
	BRANCH_ENERGY: "Energy & Storage",
	BRANCH_LIFE_SUPPORT: "Life Support & Thermal",
	BRANCH_INDUSTRY: "Industry & Prospecting",
	BRANCH_HABITATION: "Habitation & Resilience",
}

const VALID_EFFECT_KEYS: Array[String] = [
	"solar_power_mult",
	"battery_capacity_mult",
	"battery_rate_mult",
	"reactor_power_mult",
	"reactor_heat_mult",
	"water_output_mult",
	"water_storage_mult",
	"oxygen_output_mult",
	"oxygen_storage_mult",
	"radiator_rejection_mult",
	"mine_output_mult",
	"build_cost_discount",
	"prospect_radius_bonus",
	"science_output_mult",
	"habitat_crew_bonus",
	"repair_cost_discount",
	"repair_speed_mult",
]

const TECH_ORDER: Array[String] = [
	"advanced_photovoltaics",
	"high_density_cells",
	"closed_loop_fission",
	"greywater_reclamation",
	"sabatier_recovery",
	"active_thermal_loops",
	"automated_refining",
	"modular_prefabrication",
	"deep_core_prospecting",
	"autonomous_survey_optics",
	"radiation_hardened_hulls",
	"preventive_diagnostics",
]

const TECHS: Dictionary = {
	"advanced_photovoltaics": {
		"id": "advanced_photovoltaics",
		"name": "Advanced Photovoltaics",
		"branch": BRANCH_ENERGY,
		"tier": 1,
		"cost": 8.0,
		"days": 3.0,
		"prerequisites": [],
		"requires_active_kind": "",
		"effects": {
			"solar_power_mult": 0.25,
		},
		"summary": "Multi-junction solar panels boost Solar Array output by +25%.",
	},
	"high_density_cells": {
		"id": "high_density_cells",
		"name": "High-Density Storage Cells",
		"branch": BRANCH_ENERGY,
		"tier": 2,
		"cost": 14.0,
		"days": 4.0,
		"prerequisites": ["advanced_photovoltaics"],
		"requires_active_kind": "battery",
		"effects": {
			"battery_capacity_mult": 0.35,
			"battery_rate_mult": 0.25,
		},
		"summary": "Field-tested solid-state cells increase Battery Bank capacity by +35% and charge/discharge rate by +25%.",
	},
	"closed_loop_fission": {
		"id": "closed_loop_fission",
		"name": "Closed-Loop Fission",
		"branch": BRANCH_ENERGY,
		"tier": 2,
		"cost": 18.0,
		"days": 5.0,
		"prerequisites": ["advanced_photovoltaics"],
		"requires_active_kind": "reactor",
		"effects": {
			"reactor_power_mult": 0.20,
			"reactor_heat_mult": 0.20,
		},
		"summary": "Optimized Brayton conversion increases Fission Reactor power and heat output by +20%.",
	},
	"greywater_reclamation": {
		"id": "greywater_reclamation",
		"name": "Greywater Reclamation",
		"branch": BRANCH_LIFE_SUPPORT,
		"tier": 1,
		"cost": 8.0,
		"days": 3.0,
		"prerequisites": [],
		"requires_active_kind": "",
		"effects": {
			"water_output_mult": 0.25,
			"water_storage_mult": 0.25,
		},
		"summary": "Closed-cycle condensation boosts Ice Extractor yield and Water Tank capacity by +25%.",
	},
	"sabatier_recovery": {
		"id": "sabatier_recovery",
		"name": "Sabatier O2 Recovery",
		"branch": BRANCH_LIFE_SUPPORT,
		"tier": 2,
		"cost": 14.0,
		"days": 4.0,
		"prerequisites": ["greywater_reclamation"],
		"requires_active_kind": "oxygen",
		"effects": {
			"oxygen_output_mult": 0.25,
			"oxygen_storage_mult": 0.25,
		},
		"summary": "Catalytic CO2 recovery boosts Life Support oxygen output and Oxygen Reserve capacity by +25%.",
	},
	"active_thermal_loops": {
		"id": "active_thermal_loops",
		"name": "Active Thermal Loops",
		"branch": BRANCH_LIFE_SUPPORT,
		"tier": 2,
		"cost": 14.0,
		"days": 4.0,
		"prerequisites": ["greywater_reclamation"],
		"requires_active_kind": "radiator",
		"effects": {
			"radiator_rejection_mult": 0.30,
		},
		"summary": "Pumped two-phase ammonia loops boost Thermal Radiator heat rejection by +30%.",
	},
	"automated_refining": {
		"id": "automated_refining",
		"name": "Automated Regolith Refining",
		"branch": BRANCH_INDUSTRY,
		"tier": 1,
		"cost": 8.0,
		"days": 3.0,
		"prerequisites": [],
		"requires_active_kind": "",
		"effects": {
			"mine_output_mult": 0.25,
		},
		"summary": "Autonomous beneficiation increases Regolith Mine exports and export revenue by +25%.",
	},
	"modular_prefabrication": {
		"id": "modular_prefabrication",
		"name": "Modular Prefabrication",
		"branch": BRANCH_INDUSTRY,
		"tier": 2,
		"cost": 15.0,
		"days": 4.0,
		"prerequisites": ["automated_refining"],
		"requires_active_kind": "",
		"effects": {
			"build_cost_discount": 0.15,
		},
		"summary": "Standardized sintered bulkheads reduce all new construction costs by 15%.",
	},
	"deep_core_prospecting": {
		"id": "deep_core_prospecting",
		"name": "Deep-Core Prospecting",
		"branch": BRANCH_INDUSTRY,
		"tier": 2,
		"cost": 12.0,
		"days": 4.0,
		"prerequisites": ["automated_refining"],
		"requires_active_kind": "lab",
		"effects": {
			"prospect_radius_bonus": 1.0,
		},
		"summary": "Long-baseline seismic arrays extend Science Lab prospecting radius by +1 tile.",
	},
	"autonomous_survey_optics": {
		"id": "autonomous_survey_optics",
		"name": "Autonomous Survey Optics",
		"branch": BRANCH_HABITATION,
		"tier": 1,
		"cost": 8.0,
		"days": 3.0,
		"prerequisites": [],
		"requires_active_kind": "",
		"effects": {
			"science_output_mult": 0.25,
		},
		"summary": "Automated spectroscopy boosts Science Lab daily science output by +25%.",
	},
	"radiation_hardened_hulls": {
		"id": "radiation_hardened_hulls",
		"name": "Radiation-Hardened Hulls",
		"branch": BRANCH_HABITATION,
		"tier": 2,
		"cost": 14.0,
		"days": 4.0,
		"prerequisites": ["autonomous_survey_optics"],
		"requires_active_kind": "",
		"effects": {
			"habitat_crew_bonus": 2.0,
		},
		"summary": "Regolith-jacketed pressure decks expand each Habitat's safe crew capacity by +2.",
	},
	"preventive_diagnostics": {
		"id": "preventive_diagnostics",
		"name": "Preventive Diagnostics",
		"branch": BRANCH_HABITATION,
		"tier": 2,
		"cost": 12.0,
		"days": 4.0,
		"prerequisites": ["autonomous_survey_optics"],
		"requires_active_kind": "",
		"effects": {
			"repair_cost_discount": 0.25,
			"repair_speed_mult": 0.25,
		},
		"summary": "Telemetry-guided field kits cut repair costs by 25% and boost repair speed by +25%.",
	},
}

var unlocked: Array[String] = []
var active_id := ""
var progress_days := 0.0
var _cached_effects: Dictionary = {}


func _init() -> void:
	reset()


func reset() -> void:
	unlocked.clear()
	active_id = ""
	progress_days = 0.0
	_rebuild_effect_cache()


static func has_tech(tech_id: String, graph: Dictionary = TECHS) -> bool:
	return graph.has(tech_id)


static func definition(tech_id: String, graph: Dictionary = TECHS) -> Dictionary:
	return graph.get(tech_id, {})


## Validates a research graph for structural integrity:
## - required fields, positive cost/days, valid branches
## - all prerequisite IDs exist
## - all effect unlock keys exist in VALID_EFFECT_KEYS
## - optional field-trial building kinds exist in BuildingCatalog
## - acyclic dependency graph (3-color DFS)
static func validate_graph(graph: Dictionary = TECHS) -> Dictionary:
	var errors: Array[String] = []
	if graph.is_empty():
		errors.append("Research graph must not be empty.")
		return {"ok": false, "errors": errors}

	var sorted_ids: Array[String] = []
	for key: Variant in graph.keys():
		sorted_ids.append(str(key))
	sorted_ids.sort()

	for tech_id in sorted_ids:
		var node_raw: Variant = graph[tech_id]
		if not (node_raw is Dictionary):
			errors.append("Tech '%s' must be a Dictionary." % tech_id)
			continue
		var node: Dictionary = node_raw
		if str(node.get("id", "")) != tech_id:
			errors.append("Tech '%s' has mismatched id '%s'." % [tech_id, str(node.get("id", ""))])
		if str(node.get("name", "")).strip_edges().is_empty():
			errors.append("Tech '%s' is missing a display name." % tech_id)
		var branch := str(node.get("branch", ""))
		if not (branch in BRANCHES):
			errors.append("Tech '%s' has unknown branch '%s'." % [tech_id, branch])
		var cost := float(node.get("cost", -1.0))
		if cost <= 0.0 or is_nan(cost) or is_inf(cost):
			errors.append("Tech '%s' must have a positive science cost." % tech_id)
		var days := float(node.get("days", -1.0))
		if days <= 0.0 or is_nan(days) or is_inf(days):
			errors.append("Tech '%s' must have a positive research duration." % tech_id)
		var prereqs_raw: Variant = node.get("prerequisites", [])
		if not (prereqs_raw is Array):
			errors.append("Tech '%s' prerequisites must be an Array." % tech_id)
		else:
			for p: Variant in prereqs_raw:
				var pid := str(p)
				if pid == tech_id:
					errors.append("Tech '%s' cannot depend on itself." % tech_id)
				elif not graph.has(pid):
					errors.append("Tech '%s' references missing prerequisite '%s'." % [tech_id, pid])
		var trial_kind := str(node.get("requires_active_kind", ""))
		if not trial_kind.is_empty() and not BuildingCatalog.has_kind(trial_kind):
			errors.append("Tech '%s' references unknown field-trial building kind '%s'." % [tech_id, trial_kind])
		var effects_raw: Variant = node.get("effects", {})
		if not (effects_raw is Dictionary) or (effects_raw as Dictionary).is_empty():
			errors.append("Tech '%s' must define at least one unlock effect." % tech_id)
		else:
			var effects: Dictionary = effects_raw
			for ek: Variant in effects.keys():
				var effect_key := str(ek)
				if not (effect_key in VALID_EFFECT_KEYS):
					errors.append("Tech '%s' references unknown unlock effect '%s'." % [tech_id, effect_key])
				else:
					var val: Variant = effects[ek]
					if not (val is int or val is float) or is_nan(float(val)) or is_inf(float(val)):
						errors.append("Tech '%s' effect '%s' must be a finite number." % [tech_id, effect_key])

	# Cycle detection via deterministic 3-color DFS (0=unvisited, 1=visiting, 2=visited).
	var color: Dictionary = {}
	for tech_id in sorted_ids:
		color[tech_id] = 0
	for tech_id in sorted_ids:
		if int(color[tech_id]) == 0:
			var stack: Array[String] = []
			_dfs_detect_cycle(tech_id, graph, color, stack, errors)

	return {"ok": errors.is_empty(), "errors": errors}


static func _dfs_detect_cycle(
		tech_id: String,
		graph: Dictionary,
		color: Dictionary,
		stack: Array[String],
		errors: Array[String]
) -> void:
	color[tech_id] = 1
	stack.append(tech_id)
	var node: Dictionary = graph.get(tech_id, {})
	var prereqs: Array = node.get("prerequisites", []) if node.get("prerequisites", []) is Array else []
	for p: Variant in prereqs:
		var pid := str(p)
		if not graph.has(pid):
			continue
		var state := int(color.get(pid, 0))
		if state == 1:
			var idx := stack.find(pid)
			var cycle_path := stack.slice(idx) if idx >= 0 else [pid]
			cycle_path.append(pid)
			errors.append("Prerequisite cycle detected: %s" % " -> ".join(cycle_path))
		elif state == 0:
			_dfs_detect_cycle(pid, graph, color, stack, errors)
	stack.pop_back()
	color[tech_id] = 2


func is_unlocked(tech_id: String) -> bool:
	return tech_id in unlocked


func prerequisites_met(tech_id: String) -> bool:
	if not TECHS.has(tech_id):
		return false
	var prereqs: Array = TECHS[tech_id].get("prerequisites", [])
	for p: Variant in prereqs:
		if not (str(p) in unlocked):
			return false
	return true


func effect_value(effect_key: String, default_value: float = 0.0) -> float:
	return float(_cached_effects.get(effect_key, default_value))


func active_definition() -> Dictionary:
	if active_id.is_empty() or not TECHS.has(active_id):
		return {}
	return TECHS[active_id]


func start_error(tech_id: String, available_science: float, active_kinds: Dictionary = {}) -> String:
	if not TECHS.has(tech_id):
		return "Unknown technology '%s'." % tech_id
	if is_unlocked(tech_id):
		return "%s is already researched." % str(TECHS[tech_id]["name"])
	if not active_id.is_empty():
		var active_name := str(TECHS.get(active_id, {}).get("name", active_id))
		return "Research already in progress (%s). Complete or cancel it first." % active_name
	var def: Dictionary = TECHS[tech_id]
	var prereqs: Array = def.get("prerequisites", [])
	for p: Variant in prereqs:
		var pid := str(p)
		if not (pid in unlocked):
			var pname := str(TECHS.get(pid, {}).get("name", pid))
			return "Requires prerequisite: %s." % pname
	var trial_kind := str(def.get("requires_active_kind", ""))
	if not trial_kind.is_empty() and not bool(active_kinds.get(trial_kind, false)):
		var bname := str(BuildingCatalog.definition(trial_kind).get("name", trial_kind))
		return "Field trial required: operate an online %s first." % bname
	var cost := float(def["cost"])
	if available_science + 0.000001 < cost:
		return "Insufficient science: need %.0f science." % cost
	return ""


func begin_research(tech_id: String) -> float:
	active_id = tech_id
	progress_days = 0.0
	return float(TECHS[tech_id]["cost"])


## Cancels active research and returns the proportional science refund (never negative).
func cancel_active() -> Dictionary:
	if active_id.is_empty() or not TECHS.has(active_id):
		return {"cancelled": false, "tech_id": "", "refund": 0.0}
	var def: Dictionary = TECHS[active_id]
	var cost := float(def["cost"])
	var duration := maxf(0.001, float(def["days"]))
	var remaining_ratio := clampf(1.0 - (progress_days / duration), 0.0, 1.0)
	var refund := snappedf(cost * remaining_ratio, 0.1)
	var cancelled_id := active_id
	active_id = ""
	progress_days = 0.0
	return {"cancelled": true, "tech_id": cancelled_id, "refund": refund}


## Advances active research by lab_days (> 0 only when safe crew and active labs exist).
## Returns {"completed": bool, "tech_id": String, "name": String}.
func step_day(lab_days: float) -> Dictionary:
	if active_id.is_empty() or not TECHS.has(active_id) or lab_days <= 0.0:
		return {"completed": false, "tech_id": "", "name": ""}
	var def: Dictionary = TECHS[active_id]
	var duration := maxf(0.001, float(def["days"]))
	progress_days = minf(duration, progress_days + lab_days)
	if progress_days + 0.000001 >= duration:
		var finished_id := active_id
		if not (finished_id in unlocked):
			unlocked.append(finished_id)
		active_id = ""
		progress_days = 0.0
		_rebuild_effect_cache()
		return {
			"completed": true,
			"tech_id": finished_id,
			"name": str(def["name"]),
		}
	return {"completed": false, "tech_id": active_id, "name": str(def["name"])}


func available_tech_ids(available_science: float, active_kinds: Dictionary = {}) -> Array[String]:
	var result: Array[String] = []
	for tech_id in TECH_ORDER:
		if start_error(tech_id, available_science, active_kinds).is_empty():
			result.append(tech_id)
	return result


func summary(available_science: float = 0.0, active_kinds: Dictionary = {}) -> Dictionary:
	var active_def := active_definition()
	var duration := float(active_def.get("days", 0.0))
	var ratio := clampf(progress_days / duration, 0.0, 1.0) if duration > 0.0 else 0.0
	return {
		"unlocked": unlocked.duplicate(),
		"unlocked_count": unlocked.size(),
		"total_count": TECH_ORDER.size(),
		"active_id": active_id,
		"active_name": str(active_def.get("name", "")),
		"progress_days": progress_days,
		"duration_days": duration,
		"progress_ratio": ratio,
		"available_ids": available_tech_ids(available_science, active_kinds),
		"effects": _cached_effects.duplicate(),
	}


func export_state() -> Dictionary:
	return {
		"unlocked": unlocked.duplicate(),
		"active": active_id,
		"progress": progress_days,
	}


func import_state(state: Dictionary) -> void:
	unlocked.clear()
	var seen: Dictionary = {}
	for item: Variant in state.get("unlocked", []):
		var tid := str(item)
		if not tid.is_empty() and not seen.has(tid):
			seen[tid] = true
			unlocked.append(tid)
	active_id = str(state.get("active", ""))
	if active_id in unlocked:
		active_id = ""
	progress_days = maxf(0.0, float(state.get("progress", 0.0)))
	if active_id.is_empty():
		progress_days = 0.0
	_rebuild_effect_cache()


func _rebuild_effect_cache() -> void:
	_cached_effects.clear()
	for tech_id in unlocked:
		if not TECHS.has(tech_id):
			continue
		var effects: Dictionary = TECHS[tech_id].get("effects", {})
		for effect_key: Variant in effects.keys():
			var k := str(effect_key)
			_cached_effects[k] = float(_cached_effects.get(k, 0.0)) + float(effects[effect_key])
