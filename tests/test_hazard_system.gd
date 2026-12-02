extends SceneTree

var failures := 0


func _init() -> void:
	test_sandbox_off_preserves_accounting()
	test_seeded_replay_and_save_load_no_reroll()
	test_warning_lead_time_and_defensive_mitigation()
	test_destructive_gating_flag()
	test_repair_validation_progression_and_emergency_recovery()
	test_reactor_thermal_runaway_scram_and_crater_containment()
	if failures == 0:
		print("PASS: hazard forecasting, seeded save/load, defensive mitigation, repairs and thermal runaway")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func test_sandbox_off_preserves_accounting() -> void:
	var sim := ColonySimulation.new()
	check(sim.hazards.severity == HazardSystem.SEVERITY_OFF, "Default hazard severity should be off")
	check(not sim.hazards.destructive_enabled, "Destructive hazards should default to disabled")
	var start_credits := sim.credits
	for _i in range(10):
		sim.tick()
	check(sim.hazards.active_hazards.is_empty(), "Off severity should never schedule hazards")
	check(sim.hazards.hazard_history.is_empty(), "Off severity should have empty hazard history")
	check(sim.credits != start_credits, "Normal upkeep/accounting still runs with hazards off")


func test_seeded_replay_and_save_load_no_reroll() -> void:
	var sim_a := ColonySimulation.new()
	var sim_b := ColonySimulation.new()
	sim_a.set_hazard_seed(424242)
	sim_b.set_hazard_seed(424242)
	sim_a.set_hazard_severity(HazardSystem.SEVERITY_HIGH)
	sim_b.set_hazard_severity(HazardSystem.SEVERITY_HIGH)
	sim_a.set_destructive_hazards_enabled(true)
	sim_b.set_destructive_hazards_enabled(true)

	# Advance 10 days, then round-trip sim_b through JSON export/import mid-run.
	for _i in range(10):
		sim_a.tick()
		sim_b.tick()

	var exported_json := JSON.stringify(sim_b.export_state())
	var parsed: Variant = JSON.parse_string(exported_json)
	check(parsed is Dictionary, "Exported state should serialize and parse as JSON Dictionary")
	var sim_restored := ColonySimulation.new()
	check(sim_restored.import_state(parsed as Dictionary), "Restored simulation should import cleanly")
	check(
		sim_restored.hazards.export_state() == sim_a.hazards.export_state(),
		"Restored hazard state must match pre-save state before continuing"
	)

	# Continue both for 15 more days and verify exact bit-for-bit replay with no RNG reroll.
	for _i in range(15):
		sim_a.tick()
		sim_restored.tick()

	check(
		sim_a.hazards.export_state() == sim_restored.hazards.export_state(),
		"Continuing after JSON save/load must produce identical hazard sequence and RNG state"
	)
	check(
		is_equal_approx(sim_a.credits, sim_restored.credits)
		and is_equal_approx(sim_a.morale, sim_restored.morale),
		"Continuing after save/load must preserve exact colony accounting"
	)
	check(
		not sim_a.hazards.active_hazards.is_empty() or not sim_a.hazards.hazard_history.is_empty(),
		"High severity over 25 days should generate at least one forecastable hazard"
	)


func test_warning_lead_time_and_defensive_mitigation() -> void:
	# 1. Solar flare warning lead time extended by operational Science Lab.
	var sim := ColonySimulation.new()
	sim.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sim.set_destructive_hazards_enabled(true)
	var base_flare := sim.hazards.schedule_hazard(
		HazardSystem.HAZARD_SOLAR_FLARE, sim.day, HazardSystem.NO_TARGET_CELL, -1, -1, false
	)
	var obs_flare := sim.hazards.schedule_hazard(
		HazardSystem.HAZARD_SOLAR_FLARE, sim.day, HazardSystem.NO_TARGET_CELL, -1, -1, true
	)
	check(
		int(obs_flare["warning_remaining"]) > int(base_flare["warning_remaining"]),
		"Observatory/Lab should extend solar flare warning lead time"
	)

	# 2. Solar flare mitigation: sheltered crew avoids solar morale penalty vs unsheltered crew.
	var sim_sheltered := ColonySimulation.new()
	sim_sheltered.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sim_sheltered.set_solar_shelter(true)
	sim_sheltered.hazards.schedule_hazard(
		HazardSystem.HAZARD_SOLAR_FLARE, sim_sheltered.day, HazardSystem.NO_TARGET_CELL, 1, 1, false
	)
	var sim_exposed := ColonySimulation.new()
	sim_exposed.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	# Damage solar so habitat loses life support and crew is unsheltered.
	sim_exposed.set_building_condition(Vector2i(0, 1), ColonySimulation.CONDITION_DAMAGED)
	sim_exposed.hazards.schedule_hazard(
		HazardSystem.HAZARD_SOLAR_FLARE, sim_exposed.day, HazardSystem.NO_TARGET_CELL, 1, 1, false
	)
	sim_sheltered.tick()
	sim_exposed.tick()
	check(
		sim_sheltered.morale > sim_exposed.morale,
		"Sheltered crew should suffer less morale loss during solar flare than unsheltered crew"
	)

	# 3. Meteoroid impact: reinforcing target during warning window prevents damage.
	var target_cell := Vector2i(0, 1) # starter solar array
	var sim_unshielded := ColonySimulation.new()
	sim_unshielded.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sim_unshielded.set_destructive_hazards_enabled(true)
	sim_unshielded.hazards.cooldown_days = 99
	sim_unshielded.hazards.schedule_hazard(
		HazardSystem.HAZARD_METEOROID_IMPACT, sim_unshielded.day, target_cell, 2, 1, false
	)

	var sim_reinforced := ColonySimulation.new()
	sim_reinforced.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sim_reinforced.set_destructive_hazards_enabled(true)
	sim_reinforced.hazards.cooldown_days = 99
	sim_reinforced.hazards.schedule_hazard(
		HazardSystem.HAZARD_METEOROID_IMPACT, sim_reinforced.day, target_cell, 2, 1, false
	)
	var credits_before_reinforce := sim_reinforced.credits
	check(sim_reinforced.reinforce_building(target_cell, 4), "Reinforcing operational module should succeed")
	check(
		is_equal_approx(sim_reinforced.credits, credits_before_reinforce - HazardSystem.REINFORCE_COST),
		"Reinforcing should charge exact reinforce cost"
	)

	sim_unshielded.tick()
	sim_reinforced.tick()
	check(
		sim_unshielded.buildings[target_cell]["condition"] == ColonySimulation.CONDITION_OPERATIONAL,
		"Meteoroid should still be in warning phase on day 1"
	)
	sim_unshielded.tick()
	sim_reinforced.tick()
	check(
		sim_unshielded.buildings[target_cell]["condition"] == ColonySimulation.CONDITION_DAMAGED,
		"Unshielded module should be damaged when meteoroid strikes"
	)
	check(
		sim_reinforced.buildings[target_cell]["condition"] == ColonySimulation.CONDITION_OPERATIONAL,
		"Reinforced module should deflect meteoroid impact"
	)

	# 4. Equipment failure forecast averted by preventive maintenance.
	var sim_maint := ColonySimulation.new()
	sim_maint.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sim_maint.set_destructive_hazards_enabled(true)
	sim_maint.hazards.cooldown_days = 99
	sim_maint.hazards.schedule_hazard(
		HazardSystem.HAZARD_EQUIPMENT_FAILURE, sim_maint.day, target_cell, 1, 1, false
	)
	check(sim_maint.service_building(target_cell), "Preventive servicing should succeed on operational module")
	sim_maint.tick()
	check(
		sim_maint.buildings[target_cell]["condition"] == ColonySimulation.CONDITION_OPERATIONAL,
		"Preventive maintenance should avert forecasted equipment failure"
	)


func test_destructive_gating_flag() -> void:
	var sim := ColonySimulation.new()
	sim.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sim.set_destructive_hazards_enabled(false)
	sim.hazards.cooldown_days = 99
	var target := Vector2i(0, 1)
	sim.hazards.schedule_hazard(HazardSystem.HAZARD_METEOROID_IMPACT, sim.day, target, 1, 1, false)
	sim.tick()
	check(
		sim.buildings[target]["condition"] == ColonySimulation.CONDITION_OPERATIONAL,
		"Destructive impacts must not damage buildings when destructive_enabled is false"
	)


func test_repair_validation_progression_and_emergency_recovery() -> void:
	var sim := ColonySimulation.new()
	var solar_cell := Vector2i(0, 1)

	# Operational building cannot be repaired and does not charge credits.
	var cr0 := sim.credits
	check(not sim.start_repair(solar_cell), "Cannot start repair on operational module")
	check(is_equal_approx(sim.credits, cr0), "Failed repair must not deduct credits")

	# Damage solar array -> cuts power -> habitat loses life support (safe_crew == 0).
	sim.set_building_condition(solar_cell, ColonySimulation.CONDITION_DAMAGED)
	check(sim.safe_crew == 0, "Damaging sole solar array should knock out life support")

	# Insufficient credits must fail without mutating state.
	var estimate := sim.repair_cost(solar_cell)
	var repair_credits := float(estimate["credits"])
	check(repair_credits >= HazardSystem.MIN_REPAIR_COST, "Repair estimate should be positive")
	sim.credits = repair_credits - 1.0
	check(not sim.start_repair(solar_cell), "Repair must reject insufficient credits")
	check(
		sim.buildings[solar_cell]["condition"] == ColonySimulation.CONDITION_DAMAGED,
		"Rejected repair must leave module damaged"
	)
	check(is_equal_approx(sim.credits, repair_credits - 1.0), "Rejected repair must not charge credits")

	# Fund and start repair: even with safe_crew == 0, emergency half-speed repairs must complete.
	sim.credits = 500.0
	check(sim.start_repair(solar_cell), "Valid repair should start")
	check(
		is_equal_approx(sim.credits, 500.0 - repair_credits),
		"Starting repair should deduct exact repair cost"
	)
	check(
		sim.buildings[solar_cell]["condition"] == ColonySimulation.CONDITION_REPAIRING,
		"Module should transition to repairing state"
	)
	check(not sim.start_repair(solar_cell), "Duplicate repair start must be rejected")

	# Advance enough days for emergency half-speed repair to finish and restore life support.
	for _i in range(6):
		sim.tick()
	check(
		sim.buildings[solar_cell]["condition"] == ColonySimulation.CONDITION_OPERATIONAL,
		"Emergency repair must complete and restore module to operational"
	)
	check(sim.safe_crew == sim.crew and sim.crew > 0, "Restoring solar should restore safe crew")


func test_reactor_thermal_runaway_scram_and_crater_containment() -> void:
	var sim := ColonySimulation.new()
	sim.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sim.set_destructive_hazards_enabled(true)
	sim.hazards.cooldown_days = 99
	# Place an uncooled standalone fission reactor away from service corridors.
	var reactor_cell := Vector2i(3, 3)
	check(sim.place("reactor", reactor_cell, 0), "Placing standalone reactor should succeed")
	check(
		sim.hazards.get_reactor_stage(reactor_cell) == HazardSystem.THERMAL_NOMINAL,
		"Fresh reactor should start at nominal core temperature"
	)

	# Run until elevated/critical stage, then execute SCRAM before meltdown.
	for _i in range(3):
		sim.tick()
	var temp_before_scram := sim.hazards.get_reactor_temp(reactor_cell)
	check(temp_before_scram >= 70.0, "Uncooled active reactor should heat into critical SCRAM window")
	check(
		sim.hazards.get_reactor_stage(reactor_cell) == HazardSystem.THERMAL_CRITICAL,
		"Reactor should enter critical stage before meltdown"
	)
	check(sim.scram_reactor(reactor_cell), "SCRAM command should succeed on reactor")
	check(bool(sim.buildings[reactor_cell]["isolated"]), "SCRAM should isolate reactor")
	check(
		sim.hazards.get_reactor_temp(reactor_cell) < temp_before_scram,
		"SCRAM should rapidly cool reactor core"
	)
	sim.tick()
	check(
		sim.buildings[reactor_cell]["condition"] == ColonySimulation.CONDITION_OPERATIONAL,
		"SCRAMmed reactor should avoid meltdown damage"
	)

	# Verify crater-sited containment helper.
	var fake_blocked := {Vector2i(4, 3): "crater"}
	check(
		HazardSystem.is_crater_sited(Vector2i(3, 3), fake_blocked),
		"Cell adjacent to crater landmark should register as crater-sited"
	)
	check(
		not HazardSystem.is_crater_sited(Vector2i(0, 0), fake_blocked),
		"Cell far from crater landmark should not register as crater-sited"
	)

	# Verify unmitigated reactor meltdown damages reactor when destructive_enabled is true.
	var sim_melt := ColonySimulation.new()
	sim_melt.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sim_melt.set_destructive_hazards_enabled(true)
	sim_melt.hazards.cooldown_days = 99
	check(sim_melt.place("reactor", reactor_cell, 0), "Placing meltdown test reactor should succeed")
	for _i in range(6):
		sim_melt.tick()
	check(
		sim_melt.buildings[reactor_cell]["condition"] == ColonySimulation.CONDITION_DAMAGED,
		"Unmitigated thermal runaway must damage reactor when destructive hazards are enabled"
	)
