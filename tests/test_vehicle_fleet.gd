extends SceneTree

var failures := 0


func _init() -> void:
	test_home_garage_and_demolition_protection()
	test_deferred_bulldoze_build_and_haul_jobs()
	test_pathing_around_obstacles_and_road_preference()
	test_permanent_tracks_deepen_and_never_fade()
	test_vehicle_fleet_save_round_trip()
	if failures == 0:
		print("PASS: home garage, vehicle fleet dispatch, A* road pathing, deferred jobs and permanent regolith tracks")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func test_home_garage_and_demolition_protection() -> void:
	var sim := ColonySimulation.new()
	var gcell := Vector2i(1, -2)
	var res := sim.enable_home_garage(gcell, true)
	check(bool(res["ok"]), "Home Garage must initialize cleanly")
	check(sim.buildings.has(gcell) and str(sim.buildings[gcell]["kind"]) == "garage",
		"Home Garage module must be placed at garage_cell")
	check(sim.graded.has(gcell), "Home Garage cell must be graded")
	var summary := sim.get_fleet_summary()
	check((summary["vehicles"] as Array).size() == 3,
		"Home Garage must spawn bulldozer, construction rover and mining hauler")
	for v: Dictionary in summary["vehicles"]:
		check((v["cell"] as Vector2i) == gcell and str(v["state"]) == VehicleFleetSystem.STATE_IDLE,
			"Starter vehicles must begin parked and idle at Home Garage")

	# Protected Home Garage cannot be demolished.
	var credits_before := sim.credits
	check(not sim.demolish(gcell), "Demolishing protected Home Garage must be rejected")
	check(sim.buildings.has(gcell) and is_equal_approx(sim.credits, credits_before),
		"Rejected Home Garage demolition must not remove building or grant refund")


func test_deferred_bulldoze_build_and_haul_jobs() -> void:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0
	var gcell := Vector2i(1, -2)
	sim.enable_home_garage(gcell, true)

	# 1. Queue bulldoze job: credits charged immediately, pad graded only after bulldozer arrives & works.
	var target_pad := Vector2i(4, -2)
	var cr_before := sim.credits
	var bjob := sim.queue_bulldoze_job(target_pad)
	check(bool(bjob["ok"]), "Bulldoze job must queue cleanly")
	check(is_equal_approx(sim.credits, cr_before - ColonySimulation.BULLDOZE_COST),
		"Bulldoze cost must be charged when queued")
	check(not sim.graded.has(target_pad),
		"Target tile must NOT be graded immediately before bulldozer arrives")

	# Duplicate job on same tile must be rejected without charging credits.
	var dup := sim.queue_bulldoze_job(target_pad)
	check(not bool(dup["ok"]) and is_equal_approx(sim.credits, cr_before - ColonySimulation.BULLDOZE_COST),
		"Duplicate vehicle job on same cell must fail without charging credits")

	# Advance simulation until bulldozer completes job and returns to garage.
	for _i in range(6):
		sim.advance(0.5)
	check(sim.graded.has(target_pad), "Bulldozer must grade target pad upon job completion")

	# 2. Queue deferred construction job: credits charged upfront, building commissioned upon completion.
	var build_cell := Vector2i(1, 0)
	var cr_pre_build := sim.credits
	var lab_cost := float(BuildingCatalog.definition("lab")["cost"])
	var cjob := sim.queue_build_job("lab", build_cell, 1)
	check(bool(cjob["ok"]), "Construction job must queue cleanly")
	check(is_equal_approx(sim.credits, cr_pre_build - lab_cost),
		"Construction cost must be charged when queued")
	check(not sim.buildings.has(build_cell),
		"Building must NOT exist immediately before construction rover finishes")

	for _i in range(8):
		sim.advance(0.5)
	check(sim.buildings.has(build_cell) and str(sim.buildings[build_cell]["kind"]) == "lab",
		"Construction rover must commission Science Lab upon completing job")

	# 3. Queue mining hauler job to refinery/extractor.
	var exp_before := sim.exports
	var hjob := sim.queue_haul_job(Vector2i(-3, 0))
	check(bool(hjob["ok"]), "Mining hauler job must queue cleanly")
	for _i in range(10):
		sim.advance(0.5)
	check(sim.exports > exp_before, "Mining hauler must deliver regolith payload on completion")


func test_pathing_around_obstacles_and_road_preference() -> void:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0
	var gcell := Vector2i(1, -2)
	sim.enable_home_garage(gcell, true)

	# 1. Verify A* routes around immovable blocked cells and occupied buildings.
	var blocked_sample: Vector2i = sim.blocked.keys()[0]
	var goal := Vector2i(5, -2)
	# Place an obstacle building directly in the straight line between (1,-2) and (5,-2).
	sim.place("solar", Vector2i(3, -2), 0)
	var path := sim.fleet.find_path(gcell, goal, ColonySimulation.MAP_RADIUS, sim.blocked, sim.buildings, sim.graded)
	check(not path.is_empty() and path[0] == gcell and path[path.size() - 1] == goal,
		"A* must find valid route around intermediate building")
	for i in range(1, path.size() - 1):
		var c := path[i]
		check(not sim.blocked.has(c) and not sim.buildings.has(c),
			"Vehicle path must never pass through blocked landmark or intermediate building at %s" % str(c))
	check(not (blocked_sample in path), "Path must avoid immovable landmark")

	# 2. Verify road preference: create a worn track corridor on y=-3 from x=1..5, then path (1,-2)->(5,-2)
	#    with (3,-2) open vs worn track corridor on y=-1.
	var road_sim := ColonySimulation.new()
	road_sim.enable_home_garage(Vector2i(2, -4), true)
	# Two symmetric 2-bend routes from (2,-4) to (4,-2): via (4,-4)->(4,-3) vs via (2,-3)->(2,-2)->(3,-2).
	# Stamp worn tracks along the north/east road (3,-4), (4,-4), (4,-3).
	for road_cell in [Vector2i(3, -4), Vector2i(4, -4), Vector2i(4, -3)]:
		for _p in range(4):
			road_sim.fleet._stamp_track(road_cell, Vector2i.RIGHT)
	var road_path := road_sim.fleet.find_path(
		Vector2i(2, -4), Vector2i(4, -2), ColonySimulation.MAP_RADIUS, road_sim.blocked, road_sim.buildings, road_sim.graded
	)
	check(Vector2i(3, -4) in road_path and Vector2i(4, -4) in road_path,
		"A* must prefer existing worn regolith track corridor over virgin regolith (path=%s)" % str(road_path))

	# 3. Completely walled-off target must be rejected cleanly without charging credits.
	var wall_sim := ColonySimulation.new()
	wall_sim.credits = 5000.0
	wall_sim.enable_home_garage(Vector2i(1, -2), true)
	var enclosed := Vector2i(4, -4)
	for dir in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		wall_sim.place("solar", enclosed + dir, 0)
	var cr_wall := wall_sim.credits
	var unreachable := wall_sim.queue_bulldoze_job(enclosed)
	check(not bool(unreachable["ok"]) and is_equal_approx(wall_sim.credits, cr_wall),
		"Unreachable walled-off target must be rejected without charging credits")


func test_permanent_tracks_deepen_and_never_fade() -> void:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0
	var gcell := Vector2i(1, -2)
	sim.enable_home_garage(gcell, true)

	# Drive bulldozer out to (4, -2) and back to (1, -2) -> intermediate cells get 2 passes (out + back).
	sim.queue_bulldoze_job(Vector2i(4, -2))
	for _i in range(10):
		sim.advance(0.5)
	var mid_cell := Vector2i(2, -2)
	var t_after_first := sim.fleet.track_at(mid_cell)
	check(int(t_after_first["passes"]) >= 2 and float(t_after_first["depth"]) > 0.0
		and float(t_after_first["disturbance"]) > 0.0,
		"Driven path must leave permanent regolith tracks with height depth and disturbance")

	# Drive a second job along the same corridor to (5, -2) -> repeated passes deepen & widen into worn path!
	sim.queue_bulldoze_job(Vector2i(5, -2))
	for _i in range(12):
		sim.advance(0.5)
	var t_after_second := sim.fleet.track_at(mid_cell)
	check(int(t_after_second["passes"]) > int(t_after_first["passes"])
		and float(t_after_second["depth"]) > float(t_after_first["depth"])
		and bool(t_after_second["worn"]),
		"Repeated vehicle passes must deepen ruts and form a worn path")

	# Advance 35 in-game days: tracks on the Moon must NEVER fade!
	for _d in range(35):
		sim.tick()
	var t_after_month := sim.fleet.track_at(mid_cell)
	check(int(t_after_month["passes"]) == int(t_after_second["passes"])
		and is_equal_approx(float(t_after_month["depth"]), float(t_after_second["depth"]))
		and is_equal_approx(float(t_after_month["disturbance"]), float(t_after_second["disturbance"])),
		"Permanent lunar tracks must never fade after many in-game days")


func test_vehicle_fleet_save_round_trip() -> void:
	var sim := ColonySimulation.new()
	sim.credits = 5000.0
	sim.enable_home_garage(Vector2i(1, -2), true)
	sim.queue_bulldoze_job(Vector2i(4, -2))
	sim.advance(0.6) # Mid-drive with active job and fresh tracks!
	var exported := sim.export_state()

	var restored := ColonySimulation.new()
	var res := restored.import_state_detailed(exported)
	check(bool(res["ok"]), "Save with vehicle fleet, active job and tracks must import cleanly: %s" % str(res.get("error", "")))
	check(restored.fleet.enabled and restored.fleet.garage_cell == Vector2i(1, -2)
		and restored.fleet.protected_garage,
		"Garage state and demolition protection must round-trip")
	check(restored.fleet.jobs.size() == sim.fleet.jobs.size()
		and restored.fleet.tracks.size() == sim.fleet.tracks.size(),
		"Queued vehicle jobs and permanent track cells must round-trip exactly")

	# Advancing the restored simulation must finish the in-progress job cleanly!
	for _i in range(10):
		restored.advance(0.5)
	check(restored.graded.has(Vector2i(4, -2)),
		"Restored in-progress bulldoze job must complete after loading save")
