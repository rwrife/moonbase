extends SceneTree

var failures := 0


func _init() -> void:
	test_placement()
	test_connections()
	test_standardized_connectors_and_power_lines()
	test_night_cascade()
	test_economy_and_charter()
	test_no_crew_production()
	test_determinism()
	test_grading_and_landmarks()
	test_landing_pad_deliveries()
	test_structure_states_and_serialization()
	test_thermal_radiator_rejection()
	test_storage_structures()
	if failures == 0:
		print("PASS: placement, standardized connectors, power lines, topology, cascades, economy, charter, determinism, grading, deliveries, states and storage")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func test_placement() -> void:
	var sim := ColonySimulation.new()
	var initial := sim.buildings.duplicate(true)
	var messages: Array[String] = []
	sim.notification.connect(func(message: String): messages.append(message))
	for entry in [
		["habitat", Vector2i(0, 0)],
		["solar", Vector2i(11, 0)],
		["ice", Vector2i(2, 2)],
		["unknown", Vector2i(2, 2)]
	]:
		check(not sim.place(entry[0], entry[1]), "Invalid placement must fail")
		check(sim.buildings == initial, "Rejected placement mutated buildings")
		check(sim.credits == 1800, "Rejected placement charged credits")
	check(messages.size() == 4, "Rejections must notify the player")
	sim.credits = 19
	check(not sim.place("tunnel", Vector2i(1, 0)), "Unaffordable placement must fail")
	check(sim.credits == 19, "Unaffordable placement mutated credits")
	sim.credits = 1800
	check(sim.place("ice", Vector2i(-3, 1)), "Surveyed starter ice deposit should allow extraction")
	check(sim.credits == 1600, "Construction must charge exactly once")
	check(sim.demolish(Vector2i(-3, 1)), "Demolition should succeed")
	check(sim.credits == 1650, "Demolition must refund 25 percent")


func test_connections() -> void:
	var sim := ColonySimulation.new()
	var base_networks := sim.networks.size()
	check(sim.safe_crew == 8, "Starter outpost must be supplied")
	check(sim.place("habitat", Vector2i(2, 0), 1), "Place isolated habitat oriented E-W")
	check(sim.networks.size() == base_networks + 1, "Separated cells must form distinct components")
	check(not sim.buildings[Vector2i(2, 0)]["active"], "Remote supply must not serve isolated habitat")
	check(sim.place("tunnel", Vector2i(1, 0)), "Bridge isolated habitat with connection tunnel")
	check(sim.networks.size() == base_networks and sim.safe_crew == 16,
		"Connection tunnel must merge service networks and restore service")
	check(sim.demolish(Vector2i(1, 0)), "Remove connection tunnel")
	check(sim.networks.size() == base_networks + 1 and sim.safe_crew == 8,
		"Removing bridge must split networks")
	check(sim.place("solar", Vector2i(3, 1)), "Place diagonal generator")
	check(sim.networks.size() == base_networks + 2, "Diagonal neighbors must not connect")
	var local: Dictionary = sim.networks[sim.buildings[Vector2i(2, 0)]["network"]]
	check(local["supply"]["power"] == 0, "Isolated component cannot borrow global surplus")
	check("Power" in local["shortages"], "Inspection must identify local shortage")


func test_standardized_connectors_and_power_lines() -> void:
	var sim := ColonySimulation.new()
	# Starter outpost: Ice(-3,0) <-> O2(-2,0) <-> Habitat(-1,0) <-> SupportHub(0,0) <-> Solar(0,1).
	var hub: Dictionary = sim.buildings[Vector2i(0, 0)]
	check(hub["kind"] == "support_hub", "Starter center cell must hold 4-Way adapter")
	check(int(hub["service_mask"]) == (BuildingCatalog.BIT_W | BuildingCatalog.BIT_S),
		"Starter 4-Way adapter must mate West (Habitat) and South (Solar) only")

	# 2-port linear chaining: power with reactor on North port, then lab(1,0) and mine(2,0) chain East.
	check(sim.place("reactor", Vector2i(0, -1)), "Place reactor on North port of 4-Way adapter")
	check(sim.place("lab", Vector2i(1, 0)), "Place lab east of 4-Way adapter")
	check(sim.buildings[Vector2i(1, 0)]["active"], "Chained lab must receive power and crew access")
	check(int(sim.buildings[Vector2i(0, 0)]["service_mask"])
		== (BuildingCatalog.BIT_N | BuildingCatalog.BIT_W | BuildingCatalog.BIT_S | BuildingCatalog.BIT_E),
		"4-Way adapter must dynamically update mask when all 4 cardinal modules connect")
	check(sim.place("mine", Vector2i(2, 0)), "Chain refinery onto 2-port lab")
	check(sim.buildings[Vector2i(2, 0)]["active"], "2-port chained refinery must connect through lab")

	# Flank-to-flank unmated Service sides must NOT share Service (water/O2/heat) without tunnel/adapter.
	var flank_sim := ColonySimulation.new()
	check(flank_sim.place("habitat", Vector2i(-1, 1), 1), "Place E-W habitat south of E-W starter habitat")
	check(not flank_sim.service_connected(Vector2i(-1, 0), Vector2i(-1, 1)),
		"Unmated flanks of 2-port modules must not form a service corridor")
	check(not flank_sim.buildings[Vector2i(-1, 1)]["active"],
		"Flank-only habitat must lack water/oxygen/heat service corridor")
	flank_sim.demolish(Vector2i(-1, 1))
	check(flank_sim.place("support_hub", Vector2i(1, 0)), "Place 4-Way adapter east of starter hub")
	check(flank_sim.place("habitat", Vector2i(1, 1)), "Auto-orient habitat south of new 4-Way adapter")
	check(flank_sim.buildings[Vector2i(1, 1)]["active"],
		"Habitat branching off 4-Way adapter must auto-orient and receive full service")

	# Dedicated Power Line: carries Power ONLY to remote crater reactor without sharing Service/Crew.
	var psim := ColonySimulation.new()
	psim.day = ColonySimulation.DAYLIGHT_DAYS + 1
	psim.recalculate()
	check(psim.safe_crew == 0, "Night must drop solar power")
	check(psim.place("reactor", Vector2i(4, 0), 3), "Place remote reactor separated by 3 empty tiles")
	check(psim.safe_crew == 0, "Unwired remote reactor must not power starter outpost")
	var path := psim.compute_line_path("power_line", Vector2i(1, 0), Vector2i(3, 0))
	check(path.size() == 3, "L-path across 3 tiles must have length 3")
	var placed_count := psim.place_line_path("power_line", path)
	check(placed_count == 3, "Drag-path placement must lay all 3 power line tiles")
	check(psim.safe_crew == 8, "Power line must carry reactor electricity back to starter outpost")
	check(psim.buildings[Vector2i(4, 0)]["service_network"] != psim.buildings[Vector2i(-1, 0)]["service_network"],
		"Power line must NOT merge service networks")
	# Remote lab powered via power line only (no service corridor to safe crew) stays offline for crew access.
	check(psim.place("lab", Vector2i(4, 1), 2), "Place lab next to remote reactor")
	check(psim.buildings[Vector2i(4, 1)]["powered"], "Remote lab must be powered by reactor")
	check(not psim.buildings[Vector2i(4, 1)]["active"], "Remote lab without service corridor to crew must not operate")
	var remote_snet: Dictionary = psim.service_networks[psim.buildings[Vector2i(4, 1)]["service_network"]]
	check("Crew access" in remote_snet["shortages"], "Inspector must diagnose missing Crew access")

	# Power line crossing over a Connection Tunnel coexists cleanly and demolishes top-down.
	var cross_cell := Vector2i(2, 2)
	check(psim.place("tunnel", cross_cell), "Place connection tunnel")
	check(psim.place("power_line", cross_cell), "Power line must cross cleanly over existing tunnel")
	check(psim.buildings.has(cross_cell) and psim.power_lines.has(cross_cell),
		"Tunnel and overhead power line must coexist on crossing cell")
	check(psim.demolish(cross_cell), "First demolish must remove overhead power line")
	check(psim.buildings.has(cross_cell) and not psim.power_lines.has(cross_cell),
		"Tunnel must remain intact after removing crossing power line")
	check(psim.demolish(cross_cell), "Second demolish must remove tunnel")
	check(not psim.buildings.has(cross_cell), "Tunnel must be removed on second demolish")

	# Atomic unaffordable drag path must not charge or mutate state.
	psim.credits = 10.0
	var lines_before := psim.power_lines.size()
	check(psim.place_line_path("power_line", [Vector2i(1, 3), Vector2i(2, 3), Vector2i(3, 3)]) == 0,
		"Unaffordable drag path must fail atomically")
	check(psim.credits == 10.0 and psim.power_lines.size() == lines_before,
		"Failed drag path must not charge credits or lay partial lines")

	# Isolated auto-oriented module snaps when a 4-Way adapter is placed next to it.
	var snap_sim := ColonySimulation.new()
	check(snap_sim.place("ice", Vector2i(-3, 2)), "Place isolated ice extractor (default South)")
	check(int(snap_sim.buildings[Vector2i(-3, 2)]["facing"]) == 0, "Isolated module defaults to South (+Z)")
	check(snap_sim.place("support_hub", Vector2i(-2, 2)), "Place 4-Way adapter east of isolated module")
	check(int(snap_sim.buildings[Vector2i(-3, 2)]["facing"]) == 1,
		"Isolated auto-oriented module must turn East to dock with newly placed 4-Way adapter")
	check(snap_sim.service_connected(Vector2i(-3, 2), Vector2i(-2, 2)),
		"Snapped module must be service-connected to new 4-Way adapter")

	# Manual rotation locks orientation against auto-snapping.
	check(snap_sim.place("ice", Vector2i(-3, -2), 2), "Place manually rotated North ice extractor")
	check(not bool(snap_sim.buildings[Vector2i(-3, -2)]["auto_orient"]), "Manual placement must lock auto_orient off")
	check(snap_sim.place("support_hub", Vector2i(-2, -2)), "Place hub east of manually rotated module")
	check(int(snap_sim.buildings[Vector2i(-3, -2)]["facing"]) == 2,
		"Manually rotated module must keep its chosen orientation")


func test_night_cascade() -> void:
	var sim := ColonySimulation.new()
	sim.day = ColonySimulation.DAYLIGHT_DAYS
	sim.recalculate()
	check(not sim.is_night() and sim.safe_crew == 8, "Day 24 should be lit (80% daylight)")
	sim.day_accumulator = 0.25
	check(is_equal_approx(sim.daylight_factor(), 0.5), "Dusk midpoint must be halfway dimmed")
	sim.day_accumulator = 0.0
	var morale := sim.morale
	sim.tick()
	check(sim.day == ColonySimulation.DAYLIGHT_DAYS + 1 and sim.is_night(), "Night begins on day 25")
	check(is_equal_approx(sim.daylight_factor(), 0.0), "Night onset must reach zero daylight")
	check(sim.safe_crew == 0 and sim.morale == morale - 3, "Night shortage must affect habitat and morale")
	for utility in ["power", "water", "oxygen", "heat"]:
		check(sim.totals(utility).x == 0, "Power loss must cascade to " + utility)
	check(sim.place("reactor", Vector2i(0, -1)), "Build reliable generation on north hub port")
	check(sim.safe_crew == 8, "Reactor must restore nighttime life support")
	sim.day = ColonySimulation.CYCLE_DAYS
	sim.day_accumulator = 0.25
	check(is_equal_approx(sim.daylight_factor(), 0.5), "Dawn midpoint must be halfway brightened")
	sim.day_accumulator = 0.0
	sim.tick()
	check(sim.day == ColonySimulation.CYCLE_DAYS + 1 and not sim.is_night(), "Sunlight resumes on day 31")
	check(is_equal_approx(sim.daylight_factor(), 1.0), "Sunrise must return to full daylight")
	check(sim.safe_crew == 8, "Services must remain supplied after transition")


func productive_colony() -> ColonySimulation:
	var sim := ColonySimulation.new()
	check(sim.place("reactor", Vector2i(0, -1)), "Place charter reactor on hub North port")
	check(sim.place("lab", Vector2i(1, 0)), "Place charter lab on hub East port")
	check(sim.place("mine", Vector2i(2, 0)), "Chain charter refinery onto lab East port")
	return sim


func test_economy_and_charter() -> void:
	var sim := productive_colony()
	check(sim.credits == 620, "Starting build budget should leave 620 credits")
	sim.tick()
	check(sim.science == 1 and sim.exports == 2, "Production must accrue once per day")
	check(sim.credits == 624, "24 export income minus 20 upkeep must net 4")
	for i in range(28):
		sim.tick()
	check(sim.day == 30 and sim.science == 29, "Advance to exact pre-charter boundary")
	check(not sim.charter_complete, "Charter must not complete below science threshold")
	sim.tick()
	check(sim.charter_complete, "An affordable charter solution must complete")
	check(sim.credits == 1100, "Funding at day 31 must include science grant exactly once")
	check(sim.safe_crew == 8 and sim.morale == 100, "Charter solution must survive night")
	var threshold := ColonySimulation.new()
	threshold.day = 29
	threshold.science = 30
	threshold.exports = 40
	threshold.morale = 64.4
	threshold.tick()
	check(not threshold.charter_complete, "Morale below 65 must block charter")
	threshold.morale = 64.5
	threshold.tick()
	check(threshold.charter_complete, "Exact morale threshold must permit charter")
	sim.reset()
	check(sim.day == 1 and sim.science == 0 and sim.exports == 0 and sim.supplies == 0.0,
		"Restart must clear progress and supplies")
	check(not sim.charter_complete and sim.buildings.size() == 6,
		"Restart must restore starter colony including 4-Way adapter and landing pad")


func test_no_crew_production() -> void:
	var sim := productive_colony()
	sim.demolish(Vector2i(-1, 0))
	sim.tick()
	check(sim.crew == 0 and sim.science == 0 and sim.exports == 0, "No crew must mean no production")
	var unsafe := productive_colony()
	unsafe.place("habitat", Vector2i(7, 7))
	unsafe.tick()
	check(unsafe.science == 0 and unsafe.exports == 0, "Unsafe crew must halt production")


func test_determinism() -> void:
	var a := productive_colony()
	var b := productive_colony()
	for i in range(90):
		a.tick()
		b.tick()
	check(a.buildings == b.buildings and a.networks == b.networks and a.power_networks == b.power_networks,
		"Repeated commands must produce identical networks")
	check(a.credits == b.credits and a.science == b.science and a.morale == b.morale,
		"Repeated ticks must produce identical economy and morale")
	check(a.supplies == b.supplies and a.deliveries == b.deliveries,
		"Repeated ticks must produce identical supply deliveries")


func test_grading_and_landmarks() -> void:
	var sim := ColonySimulation.new()
	for cell in [
		Vector2i(-3, 0), Vector2i(-2, 0), Vector2i(-1, 0), Vector2i(0, 0), Vector2i(0, 1),
		ColonySimulation.STARTER_LANDING_PAD_CELL
	]:
		check(sim.graded.has(cell), "Starter outpost and landing pad must sit on graded pads")
		check(not sim.blocked.has(cell), "Starter outpost and landing pad must not be blocked")
	check(not sim.blocked.is_empty(), "Survey must contain immovable landmarks")
	for cell in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(7, 7), Vector2i(-4, 0)]:
		check(not sim.blocked.has(cell), "Landmarks must not cover core starter/test cells")
	var blocked: Vector2i = sim.blocked.keys()[0]
	var credits := sim.credits
	check(not sim.place("tunnel", blocked), "Construction must be rejected on immovable features")
	check(not sim.place("power_line", blocked), "Power line must be rejected on immovable features")
	check(not sim.bulldoze(blocked) and sim.credits == credits, "Bulldozing immovable features must fail for free")
	check(sim.bulldoze(Vector2i(5, 5)), "Rough regolith must be bulldozable")
	check(sim.credits == credits - ColonySimulation.BULLDOZE_COST, "Bulldozing must charge its fee")
	check(not sim.bulldoze(Vector2i(5, 5)) and sim.credits == credits - ColonySimulation.BULLDOZE_COST,
		"Re-grading a pad must fail without charging")
	check(sim.place("tunnel", Vector2i(6, 5)) and sim.graded.has(Vector2i(6, 5)),
		"Construction must grade its own pad")
	check(not sim.bulldoze(Vector2i(11, 0)), "Bulldozing outside the site must fail")
	sim.demolish(Vector2i(6, 5))
	check(sim.graded.has(Vector2i(6, 5)), "Demolition must leave the graded scar")
	sim.reset()
	check(not sim.graded.has(Vector2i(5, 5)) and sim.graded.size() == 6,
		"Reset must restore untouched regolith and starter pads")


func test_landing_pad_deliveries() -> void:
	var sim := ColonySimulation.new()
	var pad_cell := ColonySimulation.STARTER_LANDING_PAD_CELL
	check(sim.buildings.has(pad_cell) and sim.buildings[pad_cell]["kind"] == "landing_pad",
		"New game must start with a default landing pad")
	check(sim.buildings[pad_cell]["active"], "Starter landing pad must be operational")
	var starter_delivery := sim.delivery_for_cell(pad_cell)
	check(not starter_delivery.is_empty() and starter_delivery["phase"] == "approaching",
		"Starter landing pad must begin with a visible approaching supply ship")
	check(sim.supplies == 0.0 and not starter_delivery["cargo_credited"],
		"Supply credit must not be applied before landing completes")
	var starter_id: int = int(starter_delivery["building_id"])
	var expected_first := (
		ColonySimulation.DELIVERY_VISIT_DURATION
		- ColonySimulation.DELIVERY_DEPART_DURATION
		- ColonySimulation.STARTER_INITIAL_APPROACH_OFFSET
	)
	check(is_equal_approx(sim.time_to_next_delivery(starter_id), expected_first),
		"Starter landing pad must have a predictable first-delivery schedule")

	sim.advance(expected_first - 0.1)
	check(sim.delivery_for_cell(pad_cell)["phase"] == "delivering",
		"Ship must reach delivering phase before cargo is credited")
	check(sim.supplies == 0.0, "No supply may be credited before delivery finishes")

	sim.advance(0.15)
	check(is_equal_approx(sim.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Completed landing must credit one supply shipment")
	check(sim.deliveries_completed == 1 and sim.delivery_for_cell(pad_cell)["phase"] == "departing",
		"Lander must enter departing phase after crediting cargo")
	sim.advance(0.2)
	check(is_equal_approx(sim.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Departure frames must never double-credit supplies")

	# Less frequent randomized interval: 6 days is no longer enough for another delivery.
	var next_wait := sim.time_to_next_delivery(starter_id)
	check(next_wait >= ColonySimulation.SUPPLY_DELIVERY_INTERVAL_MIN - ColonySimulation.DELIVERY_DEPART_DURATION
		and next_wait <= ColonySimulation.SUPPLY_DELIVERY_INTERVAL_MAX + ColonySimulation.DELIVERY_DEPART_DURATION,
		"Next delivery wait must stay within the slower randomized interval bounds")
	sim.advance(6.0)
	check(is_equal_approx(sim.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Supply ships must arrive less often than every 6 days")
	sim.advance(next_wait - 6.0 + 0.05)
	check(is_equal_approx(sim.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT * 2.0),
		"Second delivery must credit when its randomized schedule completes")
	var visit2_interval: float = float(sim.delivery_for_cell(pad_cell)["interval"])
	check(visit2_interval >= ColonySimulation.SUPPLY_DELIVERY_INTERVAL_MIN
		and visit2_interval <= ColonySimulation.SUPPLY_DELIVERY_INTERVAL_MAX,
		"Rolled visit interval must stay within configured bounds")

	# Multiple landing pads have independent randomized schedules and scale supplies.
	var one_pad := ColonySimulation.new()
	var multi_pad := ColonySimulation.new()
	var pad2_cell := Vector2i(3, -2)
	var pad3_cell := Vector2i(5, -2)
	check(multi_pad.place("landing_pad", pad2_cell), "Player must be able to build additional landing pads")
	check(multi_pad.place("landing_pad", pad3_cell), "Player must be able to build a third landing pad")
	var t2 := multi_pad.time_to_next_delivery(int(multi_pad.buildings[pad2_cell]["id"]))
	var t3 := multi_pad.time_to_next_delivery(int(multi_pad.buildings[pad3_cell]["id"]))
	check(not is_equal_approx(t2, t3),
		"Multiple landing pads placed together must have randomized, staggered arrival times")
	var pad_intervals: Dictionary = {}
	for cell in [pad_cell, pad2_cell, pad3_cell]:
		pad_intervals[float(multi_pad.delivery_for_cell(cell)["interval"])] = true
	check(pad_intervals.size() >= 2,
		"Multiple landing pads must not share identical fixed intervals")
	one_pad.advance(120.0)
	multi_pad.advance(120.0)
	check(multi_pad.supplies > one_pad.supplies * 2.0,
		"Additional operational pads must deliver substantially more supplies over time")

	var abort_sim := ColonySimulation.new()
	abort_sim.advance(expected_first - 0.2)
	check(abort_sim.supplies == 0.0, "Supply must still be zero before offload finishes")
	check(abort_sim.demolish(pad_cell), "Demolishing pad during descent must succeed")
	check(abort_sim.deliveries.is_empty(), "Demolishing pad must remove its delivery schedule")
	abort_sim.advance(30.0)
	check(abort_sim.supplies == 0.0, "Removed pad must not leave stranded deliveries")

	var post_sim := ColonySimulation.new()
	post_sim.advance(expected_first + 0.05)
	check(is_equal_approx(post_sim.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Credited supply must exist during departure")
	post_sim.demolish(pad_cell)
	post_sim.advance(30.0)
	check(is_equal_approx(post_sim.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Demolishing pad during departure must preserve credited cargo without further deliveries")

	multi_pad.reset()
	check(multi_pad.supplies == 0.0 and multi_pad.deliveries.size() == 1,
		"Restart must reset supplies and restore single starter delivery")
	check(multi_pad.delivery_for_cell(pad_cell)["phase"] == "approaching",
		"Restart must restore starter approaching supply ship")


func test_structure_states_and_serialization() -> void:
	var sim := ColonySimulation.new()
	var solar_cell := Vector2i(0, 1)
	var pad_cell := ColonySimulation.STARTER_LANDING_PAD_CELL

	check(sim.set_building_build_progress(solar_cell, 0.5), "Should set partial build progress")
	check(not sim.buildings[solar_cell]["active"] and sim.safe_crew == 0,
		"Under-construction generator must not supply power")
	check(sim.set_building_build_progress(solar_cell, 1.0), "Completing construction must succeed")
	check(sim.buildings[solar_cell]["active"] and sim.safe_crew == 8,
		"Completed generator must restore colony power")

	check(sim.set_building_condition(solar_cell, ColonySimulation.CONDITION_DAMAGED),
		"Should mark structure damaged")
	check(not sim.buildings[solar_cell]["active"] and sim.safe_crew == 0,
		"Damaged generator must go offline")
	check(sim.set_building_condition(solar_cell, ColonySimulation.CONDITION_REPAIRING, 0.6),
		"Should mark structure repairing")
	check(not sim.buildings[solar_cell]["active"], "Repairing structure must stay offline until restored")
	check(sim.set_building_condition(solar_cell, ColonySimulation.CONDITION_OPERATIONAL),
		"Repaired structure must return to operational")
	check(sim.buildings[solar_cell]["active"] and sim.safe_crew == 8,
		"Restored structure must resume service")

	sim.set_building_condition(pad_cell, ColonySimulation.CONDITION_DAMAGED)
	check(sim.delivery_for_cell(pad_cell)["phase"] == "waiting",
		"Damaged landing pad must abort unlanded approach")
	sim.advance(8.0)
	check(sim.supplies == 0.0, "Damaged landing pad must not credit deliveries")

	# Save/load round-trip preserves structure states, facings, power_lines, and mid-visit deliveries.
	var save_src := ColonySimulation.new()
	save_src.place("lab", Vector2i(1, 0), 3)
	save_src.place("power_line", Vector2i(2, 0))
	save_src.set_building_build_progress(Vector2i(-3, 0), 0.5)
	save_src.set_building_condition(Vector2i(-2, 0), ColonySimulation.CONDITION_DAMAGED)
	save_src.set_building_condition(Vector2i(-1, 0), ColonySimulation.CONDITION_REPAIRING, 0.4)
	var first_t := (
		ColonySimulation.DELIVERY_VISIT_DURATION
		- ColonySimulation.DELIVERY_DEPART_DURATION
		- ColonySimulation.STARTER_INITIAL_APPROACH_OFFSET
	)
	save_src.advance(first_t - 0.5)
	var snap_before := save_src.export_state()
	var restored_before := ColonySimulation.new()
	check(restored_before.import_state(snap_before), "Import state must succeed")
	check(int(restored_before.buildings[Vector2i(1, 0)]["facing"]) == 3
		and not bool(restored_before.buildings[Vector2i(1, 0)]["auto_orient"]),
		"Save/load must preserve manual facing and auto_orient flag")
	check(restored_before.power_lines.has(Vector2i(2, 0)),
		"Save/load must preserve power_lines")
	check(is_equal_approx(restored_before.buildings[Vector2i(-3, 0)]["build_progress"], 0.5),
		"Save/load must restore build_progress")
	check(restored_before.buildings[Vector2i(-2, 0)]["condition"] == ColonySimulation.CONDITION_DAMAGED,
		"Save/load must restore damaged condition")
	check(restored_before.buildings[Vector2i(-1, 0)]["condition"] == ColonySimulation.CONDITION_REPAIRING
		and is_equal_approx(restored_before.buildings[Vector2i(-1, 0)]["repair_progress"], 0.4),
		"Save/load must restore repairing condition and progress")
	restored_before.advance(0.6)
	check(is_equal_approx(restored_before.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Restored in-flight descent must credit cargo once on completion")

	var snap_after := restored_before.export_state()
	var restored_after := ColonySimulation.new()
	check(restored_after.import_state(snap_after), "Import mid-departure state must succeed")
	var pad_id: int = int(restored_after.buildings[pad_cell]["id"])
	var next_t := restored_after.time_to_next_delivery(pad_id)
	restored_after.advance(1.0)
	check(is_equal_approx(restored_after.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT),
		"Restored departing visit must not duplicate already-credited cargo")
	restored_after.advance(next_t - 1.0 + 0.05)
	check(is_equal_approx(restored_after.supplies, ColonySimulation.SUPPLY_DELIVERY_AMOUNT * 2.0),
		"Restored departing visit must resume recurring deliveries on schedule")

	# Legacy v1 save compatibility ("link" migrates cleanly to "tunnel").
	var legacy_v1 := {
		"version": 1,
		"day": 5,
		"credits": 900.0,
		"buildings": [
			{"cell": [0, 0], "id": 1, "kind": "link"}
		],
		"graded": [[0, 0]],
	}
	var migrated := ColonySimulation.new()
	check(migrated.import_state(legacy_v1), "Legacy v1 save must import cleanly")
	check(migrated.buildings[Vector2i(0, 0)]["kind"] == "tunnel",
		"Legacy 'link' must migrate to 'tunnel'")


func test_thermal_radiator_rejection() -> void:
	var sim := ColonySimulation.new()
	# Starter outpost has Life Support (+4 heat) and Habitat (-2 heat) -> 2 excess heat.
	check(sim.place("radiator", Vector2i(1, 0)), "Place thermal radiator on East port of 4-Way adapter")
	var rad: Dictionary = sim.buildings[Vector2i(1, 0)]
	check(rad["active"], "Powered radiator on starter outpost must be active")
	check(is_equal_approx(float(rad["heat_rejected"]), 2.0),
		"Single radiator must reject 2 excess heat from starter outpost")
	var low_load := float(rad["heat_load"])
	check(is_equal_approx(low_load, 2.0 / 12.0),
		"Low-heat loop must produce proportional partial heat_load")

	# Adding a Fission Reactor (+12 heat) raises excess heat to 14 -> saturates 12-cap radiator at 100%.
	check(sim.place("reactor", Vector2i(0, -1)), "Place reactor on North hub port")
	rad = sim.buildings[Vector2i(1, 0)]
	check(is_equal_approx(float(rad["heat_rejected"]), 12.0) and is_equal_approx(float(rad["heat_load"]), 1.0),
		"Reactor excess heat must drive single radiator to full load")

	# Chaining a second radiator shares the 14 excess heat evenly across 24 capacity (7 each).
	check(sim.place("radiator", Vector2i(2, 0)), "Chain second radiator on East port")
	var rad_a: Dictionary = sim.buildings[Vector2i(1, 0)]
	var rad_b: Dictionary = sim.buildings[Vector2i(2, 0)]
	check(is_equal_approx(float(rad_a["heat_rejected"]), 7.0) and is_equal_approx(float(rad_b["heat_rejected"]), 7.0),
		"Two active radiators must split 14 excess heat evenly")
	check(float(rad_a["heat_load"]) > low_load and float(rad_a["heat_load"]) < 1.0,
		"Shared load must sit strictly between low and saturated loads")

	# Offline radiator (damaged or unpowered at night without reactor) must reject 0 heat.
	sim.set_building_condition(Vector2i(2, 0), ColonySimulation.CONDITION_DAMAGED)
	check(is_equal_approx(float(sim.buildings[Vector2i(2, 0)]["heat_load"]), 0.0),
		"Damaged radiator must report zero heat_load")
	check(is_equal_approx(float(sim.buildings[Vector2i(1, 0)]["heat_load"]), 1.0),
		"Remaining operational radiator must absorb full capacity when sibling is damaged")


func test_storage_structures() -> void:
	var sim := ColonySimulation.new()
	# Place battery (on power port), water_tank and oxygen_tank (chained on service corridor).
	var batt_cell := Vector2i(1, 1)
	var water_cell := Vector2i(1, 0)
	var o2_cell := Vector2i(2, 0)
	check(sim.place("battery", batt_cell), "Battery bank must be buildable adjacent to solar")
	check(sim.place("water_tank", water_cell), "Water tank farm must be buildable on service corridor")
	check(sim.place("oxygen_tank", o2_cell), "Oxygen reserve must chain behind water tank")

	# Starter colony has surplus power (+3), water (+6), and oxygen (+10) in daylight -> all three charge.
	check(int(sim.buildings[batt_cell]["storage_flow"]) == 1,
		"Battery bank must report charging (+1) during daylight power surplus")
	check(int(sim.buildings[water_cell]["storage_flow"]) == 1,
		"Water tank farm must report charging (+1) during water surplus")
	check(int(sim.buildings[o2_cell]["storage_flow"]) == 1,
		"Oxygen reserve must report charging (+1) during oxygen surplus")

	# Advance 2 days so reserves accumulate.
	sim.tick()
	sim.tick()
	var batt_stored := float(sim.buildings[batt_cell]["stored"].get("power", 0.0))
	var water_stored := float(sim.buildings[water_cell]["stored"].get("water", 0.0))
	var o2_stored := float(sim.buildings[o2_cell]["stored"].get("oxygen", 0.0))
	check(batt_stored > 0.0 and water_stored > 0.0 and o2_stored > 0.0,
		"Storage structures must accumulate reserves during surplus ticks")
	check(is_equal_approx(float(sim.buildings[batt_cell]["storage_fill"]), batt_stored / 60.0),
		"Battery storage_fill must match authoritative stored / capacity")

	# Switch to lunar night (solar offline -> battery discharges to sustain starter habitats).
	sim.day = ColonySimulation.DAYLIGHT_DAYS + 1
	sim.set_building_stored(batt_cell, "power", 30.0)
	check(int(sim.buildings[batt_cell]["storage_flow"]) == -1,
		"Battery bank must report discharging (-1) during lunar night")
	check(sim.safe_crew == 8,
		"Charged battery bank must sustain starter crew through lunar night")

	# Full storage with no demand shortage must report idle (0).
	sim.day = 1
	sim.set_building_stored(batt_cell, "power", 60.0)
	check(is_equal_approx(float(sim.buildings[batt_cell]["storage_fill"]), 1.0)
		and int(sim.buildings[batt_cell]["storage_flow"]) == 0,
		"Full battery bank must report fill=1.0 and idle flow (0)")

	# Isolated or damaged storage must stop flow (0).
	sim.set_building_stored(batt_cell, "power", 20.0)
	sim.set_building_condition(batt_cell, ColonySimulation.CONDITION_DAMAGED)
	check(int(sim.buildings[batt_cell]["storage_flow"]) == 0 and not bool(sim.buildings[batt_cell]["active"]),
		"Damaged storage structure must report offline and zero flow")
	sim.set_building_condition(batt_cell, ColonySimulation.CONDITION_OPERATIONAL)

	# Save/load round-trip preserves stored quantities and recomputes fill/flow.
	var snap := sim.export_state()
	var restored := ColonySimulation.new()
	check(restored.import_state(snap), "Storage state export/import must succeed")
	check(is_equal_approx(float(restored.buildings[batt_cell]["stored"].get("power", 0.0)), 20.0),
		"Save/load must preserve battery stored quantity")
	check(is_equal_approx(float(restored.buildings[batt_cell]["storage_fill"]), 20.0 / 60.0),
		"Save/load must restore storage_fill ratio")
