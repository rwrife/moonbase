extends SceneTree

var failures := 0


func _init() -> void:
	test_seeded_subsurface_map_and_starter_zone()
	test_geological_fog_of_war_and_extractor_gating()
	test_lab_range_validation_and_forward_expansion()
	test_prospect_job_progression_pause_and_auto_flag()
	test_survey_flag_lifecycle_non_blocking_and_stowing()
	test_serialization_roundtrip_and_legacy_compatibility()
	if failures == 0:
		print("PASS: seeded subsurface survey, fog-of-war gating, Science Lab prospecting range, job pause/resume, survey flags and serialization")
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func test_seeded_subsurface_map_and_starter_zone() -> void:
	var map_a := SiteSurvey.generate_subsurface_map(ColonySimulation.MAP_RADIUS, 19690720)
	var map_b := SiteSurvey.generate_subsurface_map(ColonySimulation.MAP_RADIUS, 19690720)
	var map_c := SiteSurvey.generate_subsurface_map(ColonySimulation.MAP_RADIUS, 20310412)
	check(map_a == map_b, "Same survey seed must generate identical subsurface maps")
	check(map_a != map_c, "Different survey seeds must generate distinct subsurface maps")

	var sim := ColonySimulation.new()
	check(sim.is_surveyed(Vector2i(0, 0)), "Origin must be pre-surveyed")
	check(sim.is_surveyed(Vector2i(-3, 0)), "Starter ice extractor tile must be pre-surveyed")
	check(sim.is_surveyed(Vector2i(3, 3)), "Corner of R=3 starter zone must be pre-surveyed")
	check(not sim.is_surveyed(Vector2i(-4, 0)), "Tile outside R=3 starter zone must start unsurveyed")
	check(not sim.is_surveyed(Vector2i(4, 0)), "Tile east of R=3 starter zone must start unsurveyed")

	var starter_info := sim.subsurface_at(Vector2i(-3, 1))
	check(bool(starter_info.get("surveyed", false)) and bool(starter_info.get("ice", false)),
		"Surveyed starter ice tile must expose water ice deposit")
	var hidden_info := sim.subsurface_at(Vector2i(-4, 0))
	check(not bool(hidden_info.get("surveyed", true)) and not hidden_info.has("ice"),
		"Unsurveyed tile must stay behind geological fog-of-war")


func test_geological_fog_of_war_and_extractor_gating() -> void:
	var sim := ColonySimulation.new()
	var credits_before := sim.credits
	var buildings_before := sim.buildings.duplicate(true)
	check(sim.has_ice(Vector2i(-4, 0)), "Western strip at (-4, 0) has underlying ice deposit")
	check(not sim.is_surveyed(Vector2i(-4, 0)), "(-4, 0) must begin unsurveyed")
	var err := sim.placement_error("ice", Vector2i(-4, 0))
	check("Unsurveyed" in err, "Placing ice extractor on unsurveyed tile must explain fog-of-war requirement")
	check(not sim.place("ice", Vector2i(-4, 0)), "Ice extractor on unsurveyed tile must be rejected")
	check(sim.credits == credits_before and sim.buildings == buildings_before,
		"Rejected unsurveyed extractor placement must not mutate credits or buildings")

	# Non-extractor modules (e.g. tunnel, solar) may still be built on unsurveyed tiles.
	check(sim.place("tunnel", Vector2i(4, 0)), "Non-extractor modules must not be blocked by geological fog-of-war")


func test_lab_range_validation_and_forward_expansion() -> void:
	var sim := ColonySimulation.new()
	# No Science Lab yet: prospecting anywhere outside starter zone must be rejected.
	check(sim.operational_labs().is_empty(), "Starter outpost must begin with no operational Science Labs")
	check(not sim.start_prospect(Vector2i(4, 0)), "Scan without an operational Science Lab must be rejected")
	check(sim.prospect_jobs.is_empty(), "Rejected scan must not create a job")

	# Unpowered or uncrewed Science Lab does NOT project range.
	check(sim.place("lab", Vector2i(4, 0)), "Place isolated unpowered Science Lab")
	check(not sim.buildings[Vector2i(4, 0)]["active"], "Isolated Science Lab must be inactive")
	check(sim.effective_lab_prospect_radius(Vector2i(4, 0)) == 0,
		"Inactive Science Lab must project zero prospecting range")
	check(not sim.start_prospect(Vector2i(6, 0)), "Inactive Science Lab must not unlock prospecting")
	sim.demolish(Vector2i(4, 0))

	# Power + crew a Science Lab at (1, 0): R=5 covers up to (6, 0) but NOT (7, 0).
	check(sim.place("reactor", Vector2i(0, -1)), "Place reactor on hub north port")
	check(sim.place("lab", Vector2i(1, 0)), "Place operational Science Lab at (1, 0)")
	check(sim.buildings[Vector2i(1, 0)]["active"], "Connected Science Lab must be active")
	check(sim.effective_lab_prospect_radius(Vector2i(1, 0)) == 5,
		"Operational Science Lab must project base R=5 prospecting radius")
	check(sim.is_cell_in_lab_range(Vector2i(6, 0)), "Cell at distance 5 from lab must be in range")
	check(not sim.is_cell_in_lab_range(Vector2i(7, 0)), "Cell at distance 6 from lab must be out of range")
	check(not sim.start_prospect(Vector2i(7, 0)), "Scan outside lab range must be explicitly rejected")
	check(sim.start_prospect(Vector2i(6, 0)), "Scan inside lab range must succeed")

	# Research upgrade hook expands radius cleanly.
	sim.prospect_radius_bonus = 1
	check(sim.effective_lab_prospect_radius(Vector2i(1, 0)) == 6,
		"prospect_radius_bonus must expand lab prospecting radius")
	check(sim.is_cell_in_lab_range(Vector2i(7, 0)), "Expanded lab radius must reach distance 6")
	sim.prospect_radius_bonus = 0

	# Forward field lab at (3, 0) chained through tunnel (2, 0) unlocks scanning at (7, 0) and (8, 0).
	check(sim.place("tunnel", Vector2i(2, 0)), "Chain tunnel east from Science Lab")
	check(sim.place("lab", Vector2i(3, 0)), "Place forward Science Lab at (3, 0)")
	check(sim.buildings[Vector2i(3, 0)]["active"], "Forward Science Lab must be powered and crewed")
	check(sim.is_cell_in_lab_range(Vector2i(8, 0)), "Forward Science Lab must unlock scanning up to (8, 0)")
	check(sim.start_prospect(Vector2i(8, 0)), "Scan within forward lab range must succeed")


func test_prospect_job_progression_pause_and_auto_flag() -> void:
	var sim := ColonySimulation.new()
	check(sim.place("reactor", Vector2i(0, -1)), "Place reactor for steady power")
	check(sim.place("lab", Vector2i(1, 0)), "Place Science Lab at (1, 0)")
	# (-4, 0) is at distance 5 from (1, 0) and sits on the western water-ice strip.
	var ice_target := Vector2i(-4, 0)
	check(sim.is_cell_in_lab_range(ice_target), "(-4, 0) must be within R=5 of lab at (1, 0)")
	check(sim.start_prospect(ice_target), "Queue prospecting scan on (-4, 0)")

	# Advance halfway (1.0 day of 2.0 day scan).
	sim.advance(1.0)
	check(sim.prospect_jobs.has(ice_target), "Scan must still be in progress at halfway point")
	check(is_equal_approx(float(sim.prospect_jobs[ice_target]["progress"]), 0.5),
		"Halfway scan progress must be 0.5")
	check(not bool(sim.prospect_jobs[ice_target]["paused"]), "Scan must not be paused while lab is active")

	# Cut lab power/crew by isolating it: job must pause cleanly without losing progress.
	check(sim.set_building_isolated(Vector2i(1, 0), true), "Isolate Science Lab")
	check(bool(sim.prospect_jobs[ice_target]["paused"]), "Job must immediately report paused when lab goes offline")
	sim.advance(3.0)
	check(sim.prospect_jobs.has(ice_target), "Paused job must not complete while lab is offline")
	check(is_equal_approx(float(sim.prospect_jobs[ice_target]["progress"]), 0.5),
		"Paused job must preserve progress without advancing or resetting")
	check(not sim.is_surveyed(ice_target), "Paused job must not reveal target early")

	# Reconnect lab: job must resume and complete in the remaining 1.0 day.
	check(sim.set_building_isolated(Vector2i(1, 0), false), "Restore Science Lab")
	check(not bool(sim.prospect_jobs[ice_target]["paused"]), "Restoring lab must unpause job")
	sim.advance(1.05)
	check(not sim.prospect_jobs.has(ice_target), "Completed scan job must be cleared")
	check(sim.is_surveyed(ice_target), "Completed scan must mark tile surveyed")
	check(sim.has_surveyed_ice(ice_target), "Completed scan on (-4, 0) must reveal water ice")

	# Auto-flagging enabled by default should plant an ice survey flag on the discovered ice tile.
	var auto_flag := sim.flag_at(ice_target)
	check(not auto_flag.is_empty() and str(auto_flag["kind"]) == SiteSurvey.FLAG_ICE
		and bool(auto_flag["auto_placed"]),
		"Auto-flag toggle must plant an ice survey flag on discovered ice deposit")

	# Now ice extractor placement on (-4, 0) must succeed and auto-stow the flag!
	check(sim.place("ice", ice_target), "Surveyed ice tile must allow ice extractor placement")
	check(sim.flag_at(ice_target).is_empty(), "Building on a flagged tile must auto-stow its active flag")
	var stowed_flag := sim.flag_at(ice_target, true)
	check(not stowed_flag.is_empty() and bool(stowed_flag["stowed"]),
		"Auto-stowed flag record must remain preserved as stowed")

	# Verify disabling auto_flag_discoveries suppresses automatic flags.
	sim.auto_flag_discoveries = false
	var ice_target_2 := Vector2i(-4, 1)
	check(sim.is_cell_in_lab_range(ice_target_2) or sim.place("lab", Vector2i(-2, 1)),
		"Ensure lab coverage for second ice target")
	# Place a forward lab near (-4, 1) if needed — (-4, 1) is distance sqrt(26)=5.1 from (1, 0).
	sim.prospect_radius_bonus = 1
	check(sim.start_prospect(ice_target_2), "Queue scan on (-4, 1)")
	sim.advance(2.1)
	check(sim.is_surveyed(ice_target_2), "Second scan must complete")
	check(sim.flag_at(ice_target_2, true).is_empty(),
		"Disabling auto_flag_discoveries must prevent auto-planting flags")


func test_survey_flag_lifecycle_non_blocking_and_stowing() -> void:
	var sim := ColonySimulation.new()
	var cell := Vector2i(5, 5)
	var fid := sim.place_flag(cell, SiteSurvey.FLAG_HELIUM3, "He-3 Ridge")
	check(fid > 0, "Manual survey flag placement must succeed")
	check(sim.active_flags().size() == 1, "Active flags list must include planted flag")
	check(str(sim.flag_at(cell)["label"]) == "He-3 Ridge", "Custom flag label must be stored")

	# Duplicate active flag on same tile is rejected; unknown kind is rejected.
	check(sim.place_flag(cell, SiteSurvey.FLAG_NOTE) == -1, "Duplicate active flag on same tile must fail")
	check(sim.place_flag(Vector2i(5, 6), "invalid_kind") == -1, "Invalid flag kind must fail")

	# Flags must NEVER block bulldozing or building!
	check(sim.bulldoze(cell), "Bulldozing a flagged tile must succeed")
	check(not sim.flag_at(cell).is_empty(), "Bulldozing must keep survey flag intact")
	check(sim.place("tunnel", cell), "Building a structure on a flagged tile must succeed")
	check(sim.flag_at(cell).is_empty(), "Building on a flagged tile must auto-stow the flag")
	check(sim.active_flags().is_empty(), "Auto-stowed flag must not appear in active_flags()")
	check(bool(sim.flags[fid]["stowed"]), "Flag record must be marked stowed")

	# Line-path routing must also auto-stow flags cleanly without blocking.
	var path_cell := Vector2i(2, 2)
	var fid2 := sim.place_flag(path_cell, SiteSurvey.FLAG_NOTE, "Corridor marker")
	check(fid2 > 0, "Plant flag along planned power line path")
	var placed := sim.place_line_path("power_line", [Vector2i(1, 2), path_cell, Vector2i(3, 2)])
	check(placed == 3, "Power line routing must not be blocked by survey flag")
	check(bool(sim.flags[fid2]["stowed"]), "Line-path construction must auto-stow flags on covered tiles")

	# Manual removal works cleanly.
	var fid3 := sim.place_flag(Vector2i(4, 4), SiteSurvey.FLAG_LANDMARK, "Crater Rim")
	check(sim.remove_flag(fid3), "Removing flag by id must succeed")
	check(not sim.flags.has(fid3), "Removed flag must be deleted")


func test_serialization_roundtrip_and_legacy_compatibility() -> void:
	var src := ColonySimulation.new()
	src.reset(424242)
	src.auto_flag_discoveries = false
	src.prospect_radius_bonus = 2
	check(src.place("reactor", Vector2i(0, -1)), "Place reactor")
	check(src.place("lab", Vector2i(1, 0)), "Place Science Lab")
	check(src.start_prospect(Vector2i(6, 0)), "Start scan job")
	src.advance(0.8)
	var fid_active := src.place_flag(Vector2i(5, 4), SiteSurvey.FLAG_ILMENITE, "Rich TiO2")
	var fid_stowed := src.place_flag(Vector2i(2, 0), SiteSurvey.FLAG_NOTE, "Hub site")
	check(src.place("tunnel", Vector2i(2, 0)), "Build tunnel to stow second flag")
	check(fid_active > 0 and fid_stowed > 0, "Both flags created")

	var saved := src.export_state()
	var dst := ColonySimulation.new()
	check(dst.import_state(saved), "Importing serialized state must succeed")
	check(dst.survey_seed == 424242, "Save/load must preserve survey_seed")
	check(dst.subsurface == src.subsurface, "Save/load must deterministically regenerate identical subsurface map")
	check(dst.surveyed == src.surveyed, "Save/load must preserve surveyed tiles")
	check(dst.auto_flag_discoveries == false and dst.prospect_radius_bonus == 2,
		"Save/load must preserve auto_flag_discoveries and prospect_radius_bonus")
	check(dst.prospect_jobs.has(Vector2i(6, 0)), "Save/load must preserve active prospect_jobs")
	check(is_equal_approx(float(dst.prospect_jobs[Vector2i(6, 0)]["progress"]), 0.4),
		"Save/load must preserve exact prospect job progress")
	check(dst.flags.size() == 2, "Save/load must preserve both active and stowed flags")
	check(not bool(dst.flags[fid_active]["stowed"]) and str(dst.flags[fid_active]["label"]) == "Rich TiO2",
		"Save/load must preserve active flag metadata")
	check(bool(dst.flags[fid_stowed]["stowed"]), "Save/load must preserve stowed flag state")

	# Resuming restored scan job completes on schedule.
	dst.advance(1.25)
	check(dst.is_surveyed(Vector2i(6, 0)) and not dst.prospect_jobs.has(Vector2i(6, 0)),
		"Restored prospect job must finish on schedule")

	# Legacy save without survey fields must default cleanly to starter zone and default seed.
	var legacy := {
		"version": 2,
		"day": 4,
		"credits": 1200.0,
		"buildings": [
			{"cell": [0, 0], "id": 1, "kind": "support_hub"}
		],
		"graded": [[0, 0]],
	}
	var loaded_legacy := ColonySimulation.new()
	check(loaded_legacy.import_state(legacy), "Legacy save without survey fields must import cleanly")
	check(loaded_legacy.survey_seed == SiteSurvey.DEFAULT_SURVEY_SEED,
		"Legacy save must default to DEFAULT_SURVEY_SEED")
	check(loaded_legacy.is_surveyed(Vector2i(0, 0)) and not loaded_legacy.is_surveyed(Vector2i(5, 0)),
		"Legacy save must initialize starter R=3 surveyed zone")
