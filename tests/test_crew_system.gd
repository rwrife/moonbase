extends SceneTree

var failures := 0


func _init() -> void:
	test_roles_and_staffing_shortages()
	test_shifts_workload_and_fatigue()
	test_tourists_cannot_replace_workers()
	test_comfort_privacy_and_shelter_tradeoffs()
	test_repair_priorities()
	test_health_injuries_and_recovery()
	test_zero_crew_and_determinism()
	test_crew_save_load_persistence()
	if failures == 0:
		print("PASS: crew roles, staffing shortages, shifts/fatigue, tourists, comfort/shelter tradeoffs, repair priorities, injury recovery, zero crew and persistence")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _productive_colony() -> ColonySimulation:
	var sim := ColonySimulation.new()
	check(sim.place("reactor", Vector2i(0, -1)), "Place reactor")
	check(sim.place("lab", Vector2i(1, 0)), "Place lab")
	check(sim.place("mine", Vector2i(2, 0)), "Place mine")
	return sim


func _has_cause(summary: Dictionary, cause_id: String) -> bool:
	for c: Dictionary in summary.get("morale_causes", []):
		if str(c.get("id", "")) == cause_id:
			return true
	return false


func _has_warning(summary: Dictionary, warning_id: String) -> bool:
	for w: Dictionary in summary.get("warnings", []):
		if str(w.get("id", "")) == warning_id:
			return true
	return false


func test_roles_and_staffing_shortages() -> void:
	var sim := _productive_colony()
	var base_roles := sim.crew_roles.duplicate(true)

	# Validation: invalid role, negative count, and over-capacity assignment must fail without mutation.
	check(not sim.set_crew_roles({"pilot": 2}), "Unknown crew role must be rejected")
	check(not sim.set_crew_roles({"engineer": -1}), "Negative role count must be rejected")
	check(not sim.set_crew_roles({"engineer": 5, "scientist": 5}), "Role total exceeding workers must be rejected")
	check(sim.crew_roles == base_roles, "Rejected role assignments must not mutate crew_roles")

	# Removing all scientists halts science output while refinery still produces at full rate.
	check(sim.set_crew_roles({"engineer": 3, "scientist": 0, "technician": 4, "medic": 1}),
		"Valid custom role split must succeed")
	var eval := sim.crew_summary()
	check(is_zero_approx(float(eval["lab_efficiency"])), "Zero scientists must drop lab efficiency to 0")
	check(is_equal_approx(float(eval["mine_efficiency"]), 1.0), "Full technicians/engineers must keep mine at 100%")
	check(_has_cause(eval, "staffing_shortage"), "Staffing shortage must appear in morale_causes")
	check(_has_warning(eval, "staffing_shortage"), "Staffing shortage must emit actionable warning")
	sim.tick()
	check(is_zero_approx(sim.science), "Zero scientists must produce 0 science")
	check(is_equal_approx(sim.exports, 2.0), "Staffed refinery must still produce 2 exports")

	# Restoring scientists restores full lab efficiency and removes staffing shortage.
	check(sim.set_crew_roles({"engineer": 3, "scientist": 2, "technician": 2, "medic": 1}),
		"Rebalancing roles must succeed")
	var balanced := sim.crew_summary()
	check(is_equal_approx(float(balanced["lab_efficiency"]), 1.0), "Restored scientists must restore lab efficiency")
	check(not _has_cause(balanced, "staffing_shortage"), "Balanced staffing must clear staffing_shortage cause")
	sim.tick()
	check(is_equal_approx(sim.science, 1.0), "Restored lab must produce 1.0 science/day")


func test_shifts_workload_and_fatigue() -> void:
	var sim := _productive_colony()
	# Add extra lab + mine so 1 habitat (8 workers) is overworked (demand = 11 > 8).
	sim.credits = 2000.0
	check(sim.place("lab", Vector2i(3, 0)), "Place second lab")
	check(sim.place("mine", Vector2i(4, 0)), "Place second mine")
	var eval := sim.crew_summary()
	check(bool(eval["overworked"]), "11 staff demand on 8 workers must be marked overworked")
	check(float(eval["workload_ratio"]) > 1.2, "Workload ratio must exceed 1.0 when understaffed")

	# Overtime increases shift capacity but builds fatigue and incurs overtime morale penalty.
	check(not sim.set_shift_policy("invalid_shift"), "Invalid shift policy must fail")
	check(sim.set_shift_policy(CrewSystem.SHIFT_OVERTIME), "Overtime shift must succeed")
	var ot_eval := sim.crew_summary()
	check(float(ot_eval["effective_shift_capacity"]) > float(eval["effective_shift_capacity"]),
		"Overtime must increase effective shift capacity")
	check(_has_cause(ot_eval, "shift_overtime"), "Overtime must be listed in morale causes")

	# Run several days to accumulate heavy fatigue / exhaustion.
	for i in range(10):
		sim.tick()
	check(sim.crew_ops.fatigue >= CrewSystem.FATIGUE_EXHAUSTED_THRESHOLD,
		"Sustained overworked overtime must drive crew into exhaustion")
	var exh_eval := sim.crew_summary()
	check(float(exh_eval["fatigue_factor"]) <= 0.75, "Exhaustion must reduce fatigue efficiency factor")
	check(_has_cause(exh_eval, "exhaustion"), "Exhaustion must appear in morale causes")
	check(_has_warning(exh_eval, "exhaustion"), "Exhaustion must emit warning")

	# Add a second habitat and switch to Rest shift to recover fatigue and morale.
	check(sim.place("habitat", Vector2i(5, 0)), "Place second habitat to relieve workload")
	check(sim.set_shift_policy(CrewSystem.SHIFT_REST), "Switch to Rest shift")
	var fatigue_before := sim.crew_ops.fatigue
	for i in range(6):
		sim.tick()
	check(sim.crew_ops.fatigue < fatigue_before - 40.0, "Rest shift with sufficient crew must rapidly reduce fatigue")
	check(_has_cause(sim.crew_summary(), "shift_rest"), "Rest shift must appear as positive morale cause")


func test_tourists_cannot_replace_workers() -> void:
	var sim := _productive_colony()
	check(not sim.set_tourists(-1), "Negative tourist count must be rejected")
	check(not sim.set_tourists(9), "Tourists exceeding habitat capacity must be rejected")
	check(sim.crew_ops.tourists == 0, "Rejected tourist changes must not mutate state")

	# Filling all 8 bunks with tourists leaves 0 workers -> zero production.
	check(sim.set_tourists(8), "Filling all bunks with tourists must be allowed")
	var full_t := sim.crew_summary()
	check(int(full_t["worker_capacity"]) == 0 and int(full_t["available_workers"]) == 0,
		"Tourists occupying all bunks must leave 0 available workers")
	check(is_zero_approx(float(full_t["lab_efficiency"])) and is_zero_approx(float(full_t["mine_efficiency"])),
		"Tourists must never silently replace required workers")
	check(_has_warning(full_t, "no_workers_tourists"), "All-tourist colony must warn about zero workers")
	sim.tick()
	check(is_zero_approx(sim.science) and is_zero_approx(sim.exports),
		"Zero workers (all tourists) must produce 0 science and 0 exports")

	# Partial tourists (4/8) compete for comfort; upgrading recreation clears crowding and earns revenue.
	check(sim.set_tourists(4), "Reduce tourists to 4/8 bunks")
	var crowded_t := sim.crew_summary()
	check(_has_cause(crowded_t, "tourist_crowding"), "High tourist ratio without comfort upgrades must cause crowding")
	check(sim.set_recreation_budget(CrewSystem.RECREATION_ENHANCED), "Enable enhanced recreation")
	var comfy_t := sim.crew_summary()
	check(not _has_cause(comfy_t, "tourist_crowding"), "Enhanced recreation must relieve tourist crowding")
	check(bool(comfy_t["tourists_comfortable"]), "Safe, high-morale colony with enhanced recreation must satisfy tourists")
	check(is_equal_approx(float(comfy_t["tourism_revenue"]), 4.0 * CrewSystem.TOURIST_DAILY_REVENUE),
		"Comfortable tourists must generate tourism revenue")

	# Uncomfortable/low-morale colony earns 0 tourism revenue.
	sim.morale = 40.0
	sim.recalculate()
	check(is_zero_approx(float(sim.crew_summary()["tourism_revenue"])),
		"Low morale must halt tourism revenue")


func test_comfort_privacy_and_shelter_tradeoffs() -> void:
	var sim := _productive_colony()
	check(not sim.set_habitat_mode("luxury_palace"), "Unknown habitat mode must fail")
	check(sim.set_habitat_mode(CrewSystem.HABITAT_CROWDED), "Crowded mode must succeed")
	check(sim.crew == CrewSystem.CROWDED_HABITAT_BUNKS, "Crowded mode must increase bunks per habitat to 10")
	check(_has_cause(sim.crew_summary(), "habitat_crowded"), "Crowded mode must incur privacy morale penalty")

	check(sim.set_habitat_mode(CrewSystem.HABITAT_PRIVATE), "Private mode must succeed")
	check(sim.crew == CrewSystem.PRIVATE_HABITAT_BUNKS, "Private mode must reduce bunks per habitat to 6")
	check(_has_cause(sim.crew_summary(), "habitat_private"), "Private mode must grant comfort morale bonus")
	check(float(sim.crew_summary()["privacy_score"]) >= 90.0, "Private mode must raise privacy score")

	# Solar shelter tradeoff: reduces production by 25% and adds cramped shelter morale penalty.
	check(sim.set_habitat_mode(CrewSystem.HABITAT_STANDARD), "Return to standard mode")
	var open_lab := float(sim.crew_summary()["lab_efficiency"])
	sim.set_solar_shelter(true)
	var sheltered := sim.crew_summary()
	check(is_equal_approx(float(sheltered["lab_efficiency"]), open_lab * 0.75),
		"Solar shelter must trade 25% production efficiency for protection")
	check(_has_cause(sheltered, "radiation_shelter"), "Solar shelter must surface cramped shelter morale cause")


func test_repair_priorities() -> void:
	var sim_em := _productive_colony()
	var sim_pr := _productive_colony()
	check(sim_em.set_repair_priority(CrewSystem.REPAIR_PRIORITY_EMERGENCY), "Set emergency repair priority")
	check(sim_pr.set_repair_priority(CrewSystem.REPAIR_PRIORITY_PRODUCTION), "Set production repair priority")
	check(not sim_em.set_repair_priority("invalid"), "Invalid repair priority must fail")

	var target := Vector2i(2, 0) # mine
	sim_em.set_building_condition(target, ColonySimulation.CONDITION_DAMAGED)
	sim_pr.set_building_condition(target, ColonySimulation.CONDITION_DAMAGED)
	sim_em.buildings[target]["repair_days_total"] = 4
	sim_pr.buildings[target]["repair_days_total"] = 4
	check(sim_em.start_repair(target), "Start emergency repair")
	check(sim_pr.start_repair(target), "Start production-priority repair")
	sim_em.buildings[target]["repair_days_total"] = 4
	sim_pr.buildings[target]["repair_days_total"] = 4

	sim_em.tick()
	sim_pr.tick()
	check(float(sim_em.buildings[target]["repair_progress"]) > float(sim_pr.buildings[target]["repair_progress"]),
		"Emergency repair priority must advance repairs faster than production priority")


func test_health_injuries_and_recovery() -> void:
	var sim := ColonySimulation.new()
	# Cut solar to simulate prolonged life-support outage.
	sim.set_building_condition(Vector2i(0, 1), ColonySimulation.CONDITION_DAMAGED)
	for i in range(10):
		sim.tick()
	check(sim.crew_health < CrewSystem.HEALTH_INJURY_THRESHOLD,
		"Prolonged life-support outage must degrade crew health below injury threshold")
	check(sim.crew_ops.injured_workers > 0,
		"Severe health loss during outage must cause non-lethal worker injuries")
	check(sim.crew == 8, "Non-lethal injury policy must not permanently kill/remove crew capacity")
	check(_has_cause(sim.crew_summary(), "poor_health"), "Injuries/poor health must appear in morale causes")

	# Restore solar power and verify full health and injury recovery.
	sim.set_building_condition(Vector2i(0, 1), ColonySimulation.CONDITION_OPERATIONAL)
	for i in range(25):
		sim.tick()
	check(is_equal_approx(sim.crew_health, 100.0), "Restoring life support must recover crew health to 100")
	check(sim.crew_ops.injured_workers == 0, "Safe colony with medics must heal all injured workers")

	# Unsheltered solar flare causes health loss + injury, whereas sheltered crew avoids both.
	var exposed := ColonySimulation.new()
	exposed.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	exposed.set_building_condition(Vector2i(0, 1), ColonySimulation.CONDITION_DAMAGED)
	exposed.hazards.schedule_hazard(
		HazardSystem.HAZARD_SOLAR_FLARE, exposed.day, HazardSystem.NO_TARGET_CELL, 1, 1, false
	)
	exposed.tick()
	check(exposed.crew_ops.injured_workers >= 1 and exposed.crew_health < 90.0,
		"Unsheltered solar flare must injure crew and reduce health")

	var sheltered := ColonySimulation.new()
	sheltered.set_hazard_severity(HazardSystem.SEVERITY_STANDARD)
	sheltered.set_solar_shelter(true)
	sheltered.hazards.schedule_hazard(
		HazardSystem.HAZARD_SOLAR_FLARE, sheltered.day, HazardSystem.NO_TARGET_CELL, 1, 1, false
	)
	sheltered.tick()
	check(sheltered.crew_ops.injured_workers == 0 and is_equal_approx(sheltered.crew_health, 100.0),
		"Sheltered crew must avoid solar flare injuries and health loss")


func test_zero_crew_and_determinism() -> void:
	var zero := _productive_colony()
	check(zero.demolish(Vector2i(-1, 0)), "Demolish sole habitat")
	zero.tick()
	var z_eval := zero.crew_summary()
	check(zero.crew == 0 and int(z_eval["available_workers"]) == 0, "Zero habitats must mean 0 crew/workers")
	check(is_zero_approx(zero.science) and is_zero_approx(zero.exports), "Zero crew must produce 0 output")
	check(zero.crew_ops.injured_workers == 0 and zero.crew_ops.tourists == 0, "Zero crew must clear tourists/injuries")

	# Determinism: identical policies and commands produce identical outcomes.
	var a := _productive_colony()
	var b := _productive_colony()
	for s: ColonySimulation in [a, b]:
		s.set_tourists(2)
		s.set_crew_roles({"engineer": 2, "scientist": 2, "technician": 1, "medic": 1})
		s.set_shift_policy(CrewSystem.SHIFT_OVERTIME)
		s.set_recreation_budget(CrewSystem.RECREATION_ENHANCED)
	for i in range(15):
		a.tick()
		b.tick()
	check(is_equal_approx(a.morale, b.morale) and is_equal_approx(a.crew_health, b.crew_health),
		"Deterministic ticks must yield identical morale and health")
	check(is_equal_approx(a.crew_ops.fatigue, b.crew_ops.fatigue)
		and a.crew_ops.injured_workers == b.crew_ops.injured_workers,
		"Deterministic ticks must yield identical fatigue and injuries")
	check(is_equal_approx(a.science, b.science) and is_equal_approx(a.exports, b.exports)
		and is_equal_approx(a.credits, b.credits),
		"Deterministic ticks must yield identical production and credits")


func test_crew_save_load_persistence() -> void:
	var store := ColonySaveStore.new(SaveStorageBackend.MemoryBackend.new())
	var sim := _productive_colony()
	check(sim.set_habitat_mode(CrewSystem.HABITAT_CROWDED), "Set crowded habitat mode")
	check(sim.set_tourists(2), "Set 2 tourists")
	check(sim.set_crew_roles({"engineer": 3, "scientist": 2, "technician": 2, "medic": 1}), "Set custom roles")
	check(sim.set_shift_policy(CrewSystem.SHIFT_OVERTIME), "Set overtime shift")
	check(sim.set_repair_priority(CrewSystem.REPAIR_PRIORITY_EMERGENCY), "Set emergency repair priority")
	check(sim.set_recreation_budget(CrewSystem.RECREATION_ENHANCED), "Set enhanced recreation")
	sim.crew_ops.fatigue = 42.5
	sim.crew_ops.injured_workers = 1
	sim.crew_ops.injury_recovery_progress = 0.45
	sim.crew_health = 78.0
	sim.recalculate()

	var save_res := store.save_simulation(ColonySaveStore.SLOT_MANUAL, sim)
	check(save_res["ok"], "Saving crew state must succeed: " + str(save_res.get("error", "")))

	var loaded := ColonySimulation.new()
	var load_res := store.load_into_simulation(ColonySaveStore.SLOT_MANUAL, loaded)
	check(load_res["ok"], "Loading crew state must succeed: " + str(load_res.get("error", "")))
	check(loaded.crew_roles == sim.crew_roles, "Custom crew_roles must persist")
	check(is_equal_approx(loaded.crew_health, 78.0), "crew_health must persist")
	check(loaded.crew_ops.shift_policy == CrewSystem.SHIFT_OVERTIME, "shift_policy must persist")
	check(loaded.crew_ops.repair_priority == CrewSystem.REPAIR_PRIORITY_EMERGENCY, "repair_priority must persist")
	check(loaded.crew_ops.habitat_mode == CrewSystem.HABITAT_CROWDED, "habitat_mode must persist")
	check(loaded.crew_ops.recreation_budget == CrewSystem.RECREATION_ENHANCED, "recreation_budget must persist")
	check(loaded.crew_ops.tourists == 2, "tourists count must persist")
	check(is_equal_approx(loaded.crew_ops.fatigue, 42.5), "fatigue must persist")
	check(loaded.crew_ops.injured_workers == 1, "injured_workers must persist")
	check(is_equal_approx(loaded.crew_ops.injury_recovery_progress, 0.45), "injury_recovery_progress must persist")

	# Subsequent ticks must stay identical between live and restored simulations.
	for i in range(6):
		sim.tick()
		loaded.tick()
	check(is_equal_approx(sim.morale, loaded.morale) and is_equal_approx(sim.crew_health, loaded.crew_health)
		and is_equal_approx(sim.crew_ops.fatigue, loaded.crew_ops.fatigue)
		and sim.crew_ops.injured_workers == loaded.crew_ops.injured_workers
		and is_equal_approx(sim.science, loaded.science) and is_equal_approx(sim.credits, loaded.credits),
		"Loaded simulation must evolve identically to unsaved simulation")
