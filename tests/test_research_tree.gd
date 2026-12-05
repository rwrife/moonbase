extends SceneTree

var failures := 0


func _init() -> void:
	test_graph_validation_and_fault_detection()
	test_validation_before_charge_and_field_trials()
	test_lab_progression_and_zero_progress_without_safe_crew()
	test_authoritative_effects_across_branches()
	test_save_load_round_trip_persistence()
	if failures == 0:
		print("PASS: research graph validation, cost accounting, field trials, authoritative effects and save/load")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _build_powered_lab_colony() -> Dictionary:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0
	# Hub is at (0, 0); reactor at (0, -1) powers the grid day/night, lab at (1, 0) mates to hub east port.
	sim.place("reactor", Vector2i(0, -1))
	var lab_cell := Vector2i(1, 0)
	var placed := sim.place("lab", lab_cell)
	sim.recalculate()
	return {"sim": sim, "lab_cell": lab_cell, "placed": placed}


func _unlock_tech_immediately(sim: ColonySimulation, tech_id: String) -> void:
	var state := sim.export_state()
	var unlocked: Array = state["research"]["unlocked"]
	if not (tech_id in unlocked):
		unlocked.append(tech_id)
	check(sim.import_state(state), "Helper should import state with unlocked tech '%s'" % tech_id)


func test_graph_validation_and_fault_detection() -> void:
	var res := ResearchTree.validate_graph(ResearchTree.TECHS)
	check(bool(res["ok"]), "Default research graph must validate cleanly: %s" % str(res["errors"]))
	check(ResearchTree.BRANCHES.size() >= 3, "Research tree must offer at least three distinct branches")

	# 1. Cycle detection (A -> B -> A)
	var cyclic_graph := {
		"tech_a": {
			"id": "tech_a",
			"name": "Tech A",
			"branch": ResearchTree.BRANCH_ENERGY,
			"cost": 5.0,
			"days": 2.0,
			"prerequisites": ["tech_b"],
			"effects": {"solar_power_mult": 0.1},
		},
		"tech_b": {
			"id": "tech_b",
			"name": "Tech B",
			"branch": ResearchTree.BRANCH_ENERGY,
			"cost": 5.0,
			"days": 2.0,
			"prerequisites": ["tech_a"],
			"effects": {"solar_power_mult": 0.1},
		},
	}
	var cyclic_res := ResearchTree.validate_graph(cyclic_graph)
	check(not bool(cyclic_res["ok"]), "Cycle in prerequisites must fail validation")

	# 2. Missing prerequisite ID
	var missing_prereq_graph := {
		"tech_a": {
			"id": "tech_a",
			"name": "Tech A",
			"branch": ResearchTree.BRANCH_INDUSTRY,
			"cost": 5.0,
			"days": 2.0,
			"prerequisites": ["does_not_exist"],
			"effects": {"mine_output_mult": 0.1},
		},
	}
	var missing_prereq_res := ResearchTree.validate_graph(missing_prereq_graph)
	check(not bool(missing_prereq_res["ok"]), "Missing prerequisite ID must fail validation")

	# 3. Unknown unlock effect ID
	var bad_effect_graph := {
		"tech_a": {
			"id": "tech_a",
			"name": "Tech A",
			"branch": ResearchTree.BRANCH_HABITATION,
			"cost": 5.0,
			"days": 2.0,
			"prerequisites": [],
			"effects": {"nonexistent_unlock_id": 0.5},
		},
	}
	var bad_effect_res := ResearchTree.validate_graph(bad_effect_graph)
	check(not bool(bad_effect_res["ok"]), "Unknown unlock effect ID must fail validation")

	# 4. Unknown field-trial building kind
	var bad_trial_graph := {
		"tech_a": {
			"id": "tech_a",
			"name": "Tech A",
			"branch": ResearchTree.BRANCH_ENERGY,
			"cost": 5.0,
			"days": 2.0,
			"prerequisites": [],
			"requires_active_kind": "warp_core",
			"effects": {"solar_power_mult": 0.1},
		},
	}
	var bad_trial_res := ResearchTree.validate_graph(bad_trial_graph)
	check(not bool(bad_trial_res["ok"]), "Unknown field-trial building kind must fail validation")


func test_validation_before_charge_and_field_trials() -> void:
	var sim := ColonySimulation.new()
	sim.science = 3.0

	# Insufficient science must fail without mutating science or active research.
	check(not sim.start_research("advanced_photovoltaics"), "Should reject research with insufficient science")
	check(is_equal_approx(sim.science, 3.0), "Failed start_research must not deduct science")
	check(sim.research_active.is_empty(), "Failed start_research must not set active research")

	# Missing prerequisite must fail even with plenty of science.
	sim.science = 100.0
	check(not sim.start_research("modular_prefabrication"), "Should reject Tier-2 tech when prerequisite is locked")
	check(is_equal_approx(sim.science, 100.0), "Prerequisite failure must not deduct science")

	# Valid Tier-1 start deducts exact cost.
	var cost := float(ResearchTree.definition("advanced_photovoltaics")["cost"])
	check(sim.start_research("advanced_photovoltaics"), "Valid Tier-1 research should start")
	check(is_equal_approx(sim.science, 100.0 - cost), "Starting research should deduct exact science cost")
	check(sim.research_active == "advanced_photovoltaics", "Active research mirror should match started tech")

	# Starting a second research concurrently must fail without deducting science.
	var sci_after_first := sim.science
	check(not sim.start_research("automated_refining"), "Concurrent research should be rejected")
	check(is_equal_approx(sim.science, sci_after_first), "Concurrent research failure must not deduct science")

	# Cancelling at 0 progress refunds full science cost so there is no balance trap.
	check(sim.cancel_research(), "Should allow cancelling active research")
	check(is_equal_approx(sim.science, 100.0), "Cancelling at 0 progress should refund full science cost")
	check(sim.research_active.is_empty(), "Cancelled research should clear active_id")

	# Field trial gating: high_density_cells requires prerequisite + active battery.
	_unlock_tech_immediately(sim, "advanced_photovoltaics")
	sim.science = 50.0
	check(not sim.start_research("high_density_cells"), "Field-trial tech should fail without an active battery")
	check(is_equal_approx(sim.science, 50.0), "Field-trial failure must not deduct science")

	# Place an active battery connected to the starter hub east port and retry.
	sim.credits = 2000.0
	var bat_placed := sim.place("battery", Vector2i(1, 0))
	check(bat_placed, "Should place battery bank for field trial")
	check(sim.start_research("high_density_cells"), "Field-trial tech should start once battery is online")


func test_lab_progression_and_zero_progress_without_safe_crew() -> void:
	var setup := _build_powered_lab_colony()
	var sim: ColonySimulation = setup["sim"]
	var lab_cell: Vector2i = setup["lab_cell"]
	check(bool(setup["placed"]), "Should place a Science Lab connected to starter hub")
	check(bool(sim.buildings[lab_cell]["active"]), "Science Lab should be active with starter crew and power")

	sim.science = 20.0
	check(sim.start_research("advanced_photovoltaics"), "Should start 3-day research")
	# Day 1: 1 active lab -> +1.0 progress
	sim.tick()
	check(is_equal_approx(sim.research_progress, 1.0), "One active lab should advance research by 1.0 day")
	check(not sim.has_research("advanced_photovoltaics"), "3-day tech should not complete on day 1")

	# Isolate habitat so crew_safe becomes false -> research must pause without losing progress.
	var hab_cell := Vector2i.ZERO
	for c: Vector2i in sim.buildings:
		if str(sim.buildings[c]["kind"]) == "habitat":
			hab_cell = c
			break
	check(sim.set_building_isolated(hab_cell, true), "Should isolate habitat to simulate unsafe/zero crew")
	sim.tick()
	check(is_equal_approx(sim.research_progress, 1.0), "Research must not advance without safe crew")

	# Restore habitat and finish remaining 2 days.
	check(sim.set_building_isolated(hab_cell, false), "Should restore habitat")
	sim.tick()
	sim.tick()
	check(sim.has_research("advanced_photovoltaics"), "Research should complete after 3 active lab-days")
	check(sim.research_active.is_empty(), "Active research should clear on completion")
	check(is_equal_approx(sim.research_progress, 0.0), "Research progress should reset on completion")


func test_authoritative_effects_across_branches() -> void:
	# 1. Energy branch: solar output +25%, battery capacity +35%
	var sim_energy := ColonySimulation.new()
	sim_energy.credits = 3000.0
	var base_power := sim_energy.totals("power").x
	_unlock_tech_immediately(sim_energy, "advanced_photovoltaics")
	var boosted_power := sim_energy.totals("power").x
	check(
		is_equal_approx(boosted_power, base_power * 1.25),
		"Advanced Photovoltaics should increase solar power supply by +25%% (got %.2f vs %.2f)" % [
			boosted_power, base_power * 1.25
		]
	)
	_unlock_tech_immediately(sim_energy, "high_density_cells")
	var expected_bat_cap := 60.0 * 1.35
	check(
		is_equal_approx(sim_energy.effective_storage_capacity("battery", "power"), expected_bat_cap),
		"High-Density Storage Cells should expand battery capacity by +35%%"
	)

	# 2. Life Support branch: water output +25%, water storage +25%
	var sim_life := ColonySimulation.new()
	var base_water := sim_life.totals("water").x
	_unlock_tech_immediately(sim_life, "greywater_reclamation")
	var boosted_water := sim_life.totals("water").x
	check(
		is_equal_approx(boosted_water, base_water * 1.25),
		"Greywater Reclamation should increase ice extractor water output by +25%%"
	)
	check(
		is_equal_approx(sim_life.effective_storage_capacity("water_tank", "water"), 50.0 * 1.25),
		"Greywater Reclamation should expand water tank storage by +25%%"
	)

	# 3. Industry branch: mine output +25%, build cost -15%, lab prospect radius +1
	var setup_ind := _build_powered_lab_colony()
	var sim_ind: ColonySimulation = setup_ind["sim"]
	var lab_cell: Vector2i = setup_ind["lab_cell"]
	var base_radius := sim_ind.effective_lab_prospect_radius(lab_cell)
	var base_hab_cost := sim_ind.building_cost("habitat")
	_unlock_tech_immediately(sim_ind, "automated_refining")
	_unlock_tech_immediately(sim_ind, "modular_prefabrication")
	_unlock_tech_immediately(sim_ind, "deep_core_prospecting")
	check(
		sim_ind.effective_lab_prospect_radius(lab_cell) == base_radius + 1,
		"Deep-Core Prospecting should increase active lab prospect radius by +1"
	)
	check(
		is_equal_approx(sim_ind.building_cost("habitat"), roundf(base_hab_cost * 0.85)),
		"Modular Prefabrication should reduce construction costs by 15%%"
	)
	# Verify mine export output multiplier (+25%: 2.0 -> 2.5 exports/day)
	var mine_cell := Vector2i(2, 0)
	check(sim_ind.place("mine", mine_cell), "Should place regolith mine chained to Science Lab")
	check(bool(sim_ind.buildings[mine_cell]["active"]), "Connected regolith mine should be active")
	var exports_before := sim_ind.exports
	sim_ind.tick()
	check(
		is_equal_approx(sim_ind.exports - exports_before, 2.5),
		"Automated Regolith Refining should boost mine exports from 2.0 to 2.5/day"
	)

	# 4. Habitation branch: science output +25%, habitat crew +2, repair cost -25%
	var setup_hab := _build_powered_lab_colony()
	var sim_hab: ColonySimulation = setup_hab["sim"]
	var base_crew := sim_hab.crew
	var hab_cell := Vector2i.ZERO
	for c: Vector2i in sim_hab.buildings:
		if str(sim_hab.buildings[c]["kind"]) == "habitat":
			hab_cell = c
			break
	var base_repair_cost := float(sim_hab.repair_cost(hab_cell)["credits"])
	_unlock_tech_immediately(sim_hab, "autonomous_survey_optics")
	_unlock_tech_immediately(sim_hab, "radiation_hardened_hulls")
	_unlock_tech_immediately(sim_hab, "preventive_diagnostics")
	check(sim_hab.crew == base_crew + 2, "Radiation-Hardened Hulls should add +2 crew capacity per habitat")
	var disc_repair_cost := float(sim_hab.repair_cost(hab_cell)["credits"])
	check(
		is_equal_approx(disc_repair_cost, roundf(base_repair_cost * 0.75)),
		"Preventive Diagnostics should reduce repair credit cost by 25%%"
	)
	var sci_before := sim_hab.science
	sim_hab.tick()
	check(
		is_equal_approx(sim_hab.science - sci_before, 1.25),
		"Autonomous Survey Optics should boost Science Lab output from 1.0 to 1.25/day"
	)


func test_save_load_round_trip_persistence() -> void:
	var setup := _build_powered_lab_colony()
	var sim: ColonySimulation = setup["sim"]
	_unlock_tech_immediately(sim, "advanced_photovoltaics")
	sim.science = 30.0
	check(sim.start_research("automated_refining"), "Should start research before save")
	sim.tick()
	check(is_equal_approx(sim.research_progress, 1.0), "Should record 1.0 day progress before save")

	var json_text := JSON.stringify(sim.export_state())
	var parsed: Variant = JSON.parse_string(json_text)
	check(parsed is Dictionary, "Exported state with research must parse as JSON Dictionary")

	var restored := ColonySimulation.new()
	check(restored.import_state(parsed as Dictionary), "Restored simulation should import research cleanly")
	check(restored.has_research("advanced_photovoltaics"), "Unlocked tech must survive save/load")
	check(restored.research_active == "automated_refining", "Active research ID must survive save/load")
	check(is_equal_approx(restored.research_progress, 1.0), "Active research progress must survive save/load")
	check(
		is_equal_approx(restored.totals("power").x, sim.totals("power").x),
		"Unlocked research utility multipliers must be active immediately after load"
	)

	# Complete the remaining 2 days after load.
	restored.tick()
	restored.tick()
	check(restored.has_research("automated_refining"), "Restored active research should complete on schedule")
