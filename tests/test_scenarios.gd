extends SceneTree

var failures := 0


func _init() -> void:
	test_scenario_catalog_validation()
	test_tutorial_flexible_progression_and_continued_play()
	test_campaign_research_settlement_playthrough()
	test_campaign_cislunar_fuel_depot_and_deadline_failure()
	test_campaign_mars_support_outpost_and_morale_failure()
	test_configurable_sandbox_and_validation()
	test_save_load_idempotent_rewards()
	if failures == 0:
		print("PASS: tutorial campaign, 3 campaign scenarios, configurable sandbox, failure rules and idempotent save rewards")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func test_scenario_catalog_validation() -> void:
	var val := ScenarioSystem.validate_definitions()
	check(bool(val["ok"]), "All scenario definitions must validate cleanly: %s" % str(val.get("errors", [])))
	var listing := ScenarioSystem.list_scenarios()
	check(listing.size() == 6, "Catalog must expose founding charter, tutorial, 3 campaigns, and sandbox (got %d)" % listing.size())
	for req_id in [
		"founding_charter",
		"tutorial",
		"research_settlement",
		"cislunar_fuel_depot",
		"mars_support_outpost",
		"sandbox",
	]:
		check(ScenarioSystem.has_scenario(req_id), "Scenario '%s' must exist in catalog" % req_id)


func test_tutorial_flexible_progression_and_continued_play() -> void:
	var sim := ColonySimulation.new()
	var start := sim.start_scenario("tutorial")
	check(bool(start["ok"]) and sim.scenario_id == "tutorial", "Tutorial scenario must start cleanly")
	check(is_equal_approx(sim.credits, 2200.0), "Tutorial must apply its starting credits")

	# Use a Refinery (not forced to build Lab) and Reactor (not forced to build Battery) -> still completes all steps!
	check(sim.place("mine", Vector2i(1, 0), 1), "Place refinery on hub East port")
	check(sim.place("reactor", Vector2i(0, -1), 0), "Place reactor for lunar night prep")
	sim.tick()
	var sum := sim.get_scenario_summary()
	var comp: Dictionary = sim.scenarios.completed_objectives
	check(comp.has("tut_place_module") and comp.has("tut_crewed_ops") and comp.has("tut_night_prep"),
		"Tutorial must accept flexible valid solutions for placement, crewed ops and night prep")
	check(not comp.has("tut_survive_night"), "Night survival must wait for an actual lunar night tick")

	# Trigger a brief upstream life-support outage (isolate O2 at (-2, 0)) then restore for recovery drill.
	sim.set_building_isolated(Vector2i(-2, 0), true)
	sim.tick()
	sim.set_building_isolated(Vector2i(-2, 0), false)
	sim.tick()
	check(sim.scenarios.completed_objectives.has("tut_recovery"),
		"Recovering from a utility outage must complete optional recovery drill")

	# Advance into lunar night with reactor running -> completes tutorial!
	sim.day = ColonySimulation.DAYLIGHT_DAYS
	sim.tick()
	check(sim.is_night() and sim.scenarios.status == ScenarioSystem.STATUS_WON,
		"Surviving lunar night must complete tutorial scenario (status=%s)" % sim.scenarios.status)
	check(sim.charter_complete, "Winning scenario must set charter_complete")

	# Verify optional continued play after victory.
	check(sim.continue_after_victory(), "Player must be able to continue playing after victory")
	check(sim.scenarios.status == ScenarioSystem.STATUS_CONTINUED, "Status must transition to continued")
	check(not sim.continue_after_victory(), "Calling continue_after_victory twice must be a no-op")


func test_campaign_research_settlement_playthrough() -> void:
	var sim := ColonySimulation.new()
	check(bool(sim.start_scenario("research_settlement")["ok"]), "Start Research Settlement campaign")
	check(sim.hazards.severity == HazardSystem.SEVERITY_LOW, "Research Settlement must enable low hazards")

	# Build reliable reactor, 2nd habitat (16 crew), 2 active labs, and 3 survey flags.
	check(sim.place("reactor", Vector2i(0, -1), 0), "Place reactor")
	check(sim.place("tunnel", Vector2i(1, 0), 0), "Extend corridor")
	check(sim.place("support_hub", Vector2i(2, 0), 0), "Place 2nd hub")
	check(sim.place("habitat", Vector2i(2, -1), 0), "Place 2nd habitat for 16 crew")
	check(sim.place("lab", Vector2i(2, 1), 2), "Place Lab 1")
	check(sim.place("lab", Vector2i(3, 0), 1), "Place Lab 2")
	# Plant 3 survey flags on surveyed starter cells.
	sim.place_flag(Vector2i(-3, 1), SiteSurvey.FLAG_NOTE, "Site Alpha")
	sim.place_flag(Vector2i(-2, 1), SiteSurvey.FLAG_NOTE, "Site Beta")
	sim.place_flag(Vector2i(-1, 1), SiteSurvey.FLAG_NOTE, "Site Gamma")

	# Run ticks until 60 science is reached (2 labs = 2 science/day -> ~30 days).
	for _i in range(32):
		sim.tick()
		if sim.scenarios.status == ScenarioSystem.STATUS_WON:
			break
	check(sim.scenarios.status == ScenarioSystem.STATUS_WON,
		"Research Settlement must be achievable with 2 labs, 16 crew and 3 survey flags (science=%.1f, status=%s)" % [
			sim.science, sim.scenarios.status
		])


func test_campaign_cislunar_fuel_depot_and_deadline_failure() -> void:
	# 1. Winning playthrough before Day 60.
	var sim := ColonySimulation.new()
	check(bool(sim.start_scenario("cislunar_fuel_depot")["ok"]), "Start Cislunar Fuel Depot campaign")
	check(sim.place("reactor", Vector2i(0, -1), 0), "Place reactor")
	check(sim.place("tunnel", Vector2i(1, 0), 0), "Extend corridor")
	check(sim.place("support_hub", Vector2i(2, 0), 0), "Place hub")
	check(sim.place("mine", Vector2i(2, -1), 0), "Place Refinery 1")
	check(sim.place("mine", Vector2i(2, 1), 2), "Place Refinery 2")
	check(sim.place("water_tank", Vector2i(3, 0), 1), "Place Water Tank Farm")
	check(sim.place("oxygen_tank", Vector2i(4, 0), 1), "Place Oxygen Reserve")
	for _i in range(30):
		sim.tick()
		if sim.scenarios.status == ScenarioSystem.STATUS_WON:
			break
	check(sim.scenarios.status == ScenarioSystem.STATUS_WON and sim.day <= 60,
		"Cislunar Fuel Depot must be achievable well before Day 60 (day=%d, exports=%.1f, status=%s)" % [
			sim.day, sim.exports, sim.scenarios.status
		])

	# 2. Deadline failure path when Day 60 expires without completing primary objectives.
	var late := ColonySimulation.new()
	late.start_scenario("cislunar_fuel_depot")
	late.day = 60
	late.tick()
	check(late.scenarios.status == ScenarioSystem.STATUS_FAILED and "deadline" in late.scenarios.failure_reason.to_lower(),
		"Exceeding Day 60 without completing Cislunar Fuel Depot must trigger deadline failure")


func test_campaign_mars_support_outpost_and_morale_failure() -> void:
	# 1. Winning playthrough integrating 24 crew, battery + radiator, science + exports.
	var sim := ColonySimulation.new()
	check(bool(sim.start_scenario("mars_support_outpost")["ok"]), "Start Mars-Support Outpost campaign")
	check(sim.hazards.severity == HazardSystem.SEVERITY_STANDARD, "Mars-Support Outpost must set standard hazards")
	# Build power, water/O2/heat, 3 total habitats (24 crew), 2 labs, 2 mines, battery + radiator.
	sim.credits = 6000.0
	check(sim.place("reactor", Vector2i(0, -1), 0), "Place Reactor 1")
	check(sim.place("tunnel", Vector2i(1, 0), 0), "Extend spine")
	check(sim.place("support_hub", Vector2i(2, 0), 0), "Hub 2")
	check(sim.place("habitat", Vector2i(2, -1), 0), "Habitat 2")
	check(sim.place("habitat", Vector2i(2, 1), 2), "Habitat 3 (24 total crew)")
	check(sim.place("tunnel", Vector2i(3, 0), 0), "Extend spine")
	check(sim.place("support_hub", Vector2i(4, 0), 0), "Hub 3")
	check(sim.place("reactor", Vector2i(4, -1), 0), "Place Reactor 2")
	check(sim.place("radiator", Vector2i(4, 1), 2), "Place Thermal Radiator")
	check(sim.place("battery", Vector2i(5, 0), 1), "Place Battery Bank")
	check(sim.place("lab", Vector2i(1, -1), 0), "Place Lab 1")
	check(sim.place("lab", Vector2i(1, 1), 2), "Place Lab 2")
	check(sim.place("mine", Vector2i(3, -1), 0), "Place Mine 1")
	check(sim.place("mine", Vector2i(3, 1), 2), "Place Mine 2")
	for _i in range(45):
		sim.tick()
		if sim.scenarios.status == ScenarioSystem.STATUS_WON:
			break
	check(sim.scenarios.status == ScenarioSystem.STATUS_WON,
		"Mars-Support Outpost must be achievable within deadline (day=%d, sci=%.1f, exp=%.1f, crew=%d, status=%s)" % [
			sim.day, sim.science, sim.exports, sim.safe_crew, sim.scenarios.status
		])

	# 2. Morale collapse failure rule: morale <= 15 for 5 consecutive days.
	var fail_sim := ColonySimulation.new()
	fail_sim.start_scenario("mars_support_outpost")
	for _i in range(5):
		fail_sim.morale = 10.0
		fail_sim.tick()
	check(fail_sim.scenarios.status == ScenarioSystem.STATUS_FAILED and "morale" in fail_sim.scenarios.failure_reason.to_lower(),
		"Sustained morale <= 15 for 5 days must fail Mars-Support Outpost")


func test_configurable_sandbox_and_validation() -> void:
	var sim := ColonySimulation.new()
	var prev_id := sim.scenario_id
	var prev_credits := sim.credits

	# Invalid scenario id and invalid sandbox option must fail cleanly without mutating state.
	var bad_id := sim.start_scenario("nonexistent_mission")
	check(not bool(bad_id["ok"]) and sim.scenario_id == prev_id and is_equal_approx(sim.credits, prev_credits),
		"Unknown scenario id must fail without mutating live simulation")
	var bad_opt := sim.start_scenario("sandbox", {"funding_multiplier": 9.9})
	check(not bool(bad_opt["ok"]) and sim.scenario_id == prev_id,
		"Out-of-range sandbox funding_multiplier must fail without mutating live simulation")

	# Valid custom sandbox configuration.
	var ok_sb := sim.start_scenario("sandbox", {
		"site_seed": 9001,
		"survey_seed": 7777,
		"starting_credits": 4500.0,
		"funding_multiplier": 1.5,
		"difficulty": "challenging",
		"hazard_severity": HazardSystem.SEVERITY_HIGH,
		"destructive_hazards": true,
	})
	check(bool(ok_sb["ok"]), "Valid sandbox configuration must succeed")
	check(sim.scenario_id == "sandbox" and sim.site_seed == 9001 and sim.survey_seed == 7777,
		"Sandbox seeds must be applied authoritatively")
	check(is_equal_approx(sim.credits, 4500.0) and is_equal_approx(sim.scenarios.funding_multiplier, 1.5),
		"Sandbox starting credits and funding multiplier must be applied")
	check(sim.hazards.severity == HazardSystem.SEVERITY_HIGH and sim.hazards.destructive_enabled,
		"Sandbox hazard severity and destructive flag must be applied")

	# Verify funding_multiplier scales cycle funding grant (day 31 -> base 300 * 1.5 = 450).
	sim.day = ColonySimulation.CYCLE_DAYS
	var cr_before := sim.credits
	sim.tick()
	check(sim.credits > cr_before + 420.0,
		"Sandbox 1.5x funding multiplier must scale cycle grant to ~450 cr (delta=%.1f)" % (sim.credits - cr_before))


func test_save_load_idempotent_rewards() -> void:
	var sim := ColonySimulation.new()
	sim.start_scenario("tutorial")
	sim.place("mine", Vector2i(1, 0), 1)
	sim.tick()
	check(sim.scenarios.completed_objectives.has("tut_place_module")
		and sim.scenarios.rewards_granted.has("tut_place_module"),
		"Objective completion must record idempotent reward grant")

	# Save and load into a fresh ColonySimulation, then advance another day.
	var saved := sim.export_state()
	var restored := ColonySimulation.new()
	var res := restored.import_state_detailed(saved)
	check(bool(res["ok"]), "Scenario state save must load cleanly: %s" % str(res.get("error", "")))
	check(restored.scenario_id == "tutorial"
		and restored.scenarios.completed_objectives == sim.scenarios.completed_objectives
		and restored.scenarios.rewards_granted == sim.scenarios.rewards_granted,
		"Completed objectives and granted rewards must round-trip exactly")

	# Even if completed_objectives were somehow cleared, rewards_granted must prevent duplicate payouts.
	var cr_before := restored.credits
	var step := restored.scenarios.evaluate_day({
		"day": restored.day,
		"is_night": restored.is_night(),
		"buildings": restored.buildings,
		"science": restored.science,
		"exports": restored.exports,
		"supplies": restored.supplies,
		"morale": restored.morale,
		"crew": restored.crew,
		"safe_crew": restored.safe_crew,
		"crew_safe": restored.crew > 0 and restored.safe_crew == restored.crew,
		"credits": restored.credits,
		"active_flags": 0,
	})
	check(is_zero_approx(float(step["credit_reward"])) and is_equal_approx(restored.credits, cr_before),
		"Re-evaluating or reloading after objective completion must never fire duplicate rewards")
