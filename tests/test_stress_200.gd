extends SceneTree

const TARGET_MODULES := 200
const BENCHMARK_TICKS := 30
const MAX_AVG_TICK_MS := 250.0

var failures := 0


func _init() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _populate_200_modules(sim: ColonySimulation) -> int:
	sim.credits = 500000.0
	var roster: Array[String] = [
		"tunnel", "support_hub", "reactor", "radiator", "battery",
		"oxygen", "water_tank", "oxygen_tank", "habitat", "lab", "mine", "solar",
	]
	var r := ColonySimulation.MAP_RADIUS
	var idx := 0
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			if sim.buildings.size() >= TARGET_MODULES:
				return sim.buildings.size()
			var cell := Vector2i(x, y)
			if sim.buildings.has(cell) or sim.blocked.has(cell):
				continue
			var kind := roster[idx % roster.size()]
			idx += 1
			if not sim.place(kind, cell, 0):
				sim.place("tunnel", cell, 0)
	return sim.buildings.size()


func run() -> void:
	# 1. Headless 200-module simulation stress & 30-day cycle benchmark.
	var sim_a := ColonySimulation.new()
	var placed := _populate_200_modules(sim_a)
	check(placed == TARGET_MODULES, "Stress colony must reach %d modules (got %d)" % [TARGET_MODULES, placed])

	var total_us := 0
	var max_us := 0
	for _t in range(BENCHMARK_TICKS):
		var t0 := Time.get_ticks_usec()
		sim_a.tick()
		var dt := Time.get_ticks_usec() - t0
		total_us += dt
		max_us = maxi(max_us, dt)

	var avg_ms := float(total_us) / float(BENCHMARK_TICKS) / 1000.0
	var max_ms := float(max_us) / 1000.0
	check(avg_ms < MAX_AVG_TICK_MS,
		"200-module average simulation tick must stay under %.1f ms (got %.2f ms)" % [MAX_AVG_TICK_MS, avg_ms])

	# 2. Deterministic replay verification under 200-module load.
	var sim_b := ColonySimulation.new()
	_populate_200_modules(sim_b)
	for _t in range(BENCHMARK_TICKS):
		sim_b.tick()
	check(sim_a.day == sim_b.day
		and is_equal_approx(sim_a.credits, sim_b.credits)
		and is_equal_approx(sim_a.science, sim_b.science)
		and is_equal_approx(sim_a.exports, sim_b.exports)
		and is_equal_approx(sim_a.morale, sim_b.morale)
		and sim_a.crew == sim_b.crew
		and sim_a.safe_crew == sim_b.safe_crew,
		"Identical 200-module stress colonies must replay deterministically across 30 days")

	# 3. Negative-path mutation safety under 200-module load.
	var cr_snap := sim_a.credits
	var b_count_snap := sim_a.buildings.size()
	var blocked_cell: Vector2i = sim_a.blocked.keys()[0]
	check(not sim_a.place("reactor", blocked_cell, 0), "Placement on blocked landmark must fail")
	check(not sim_a.place("reactor", Vector2i(0, 0), 0), "Placement on occupied cell must fail")
	check(not sim_a.place("reactor", Vector2i(99, 99), 0), "Out-of-bounds placement must fail")
	check(is_equal_approx(sim_a.credits, cr_snap) and sim_a.buildings.size() == b_count_snap,
		"Rejected placements under 200-module load must never mutate credits or buildings")

	# 4. Full scene instantiation, 200-module visual sync, pause invariance, and clean teardown.
	var packed: PackedScene = load("res://scenes/main.tscn")
	var game: ColonyGame = packed.instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game.configure_save_store(ColonySaveStore.new(SaveStorageBackend.MemoryBackend.new()))

	var sync_t0 := Time.get_ticks_usec()
	_populate_200_modules(game.simulation)
	game.refresh()
	await process_frame
	var sync_ms := float(Time.get_ticks_usec() - sync_t0) / 1000.0

	check(game.site.models.size() == TARGET_MODULES,
		"LunarSite must synchronize all %d 3D module visuals (got %d)" % [TARGET_MODULES, game.site.models.size()])

	var step_t0 := Time.get_ticks_usec()
	game.advance(0.1)
	var step_ms := float(Time.get_ticks_usec() - step_t0) / 1000.0

	# Verify pause freezes mechanisms across the 200-module scene.
	game.toggle_pause()
	var sample_cell := Vector2i(-3, 0)
	var sample_model: LunarModule = game.site.models[sample_cell]
	var rot_paused: float = sample_model.mechanism.rotation.y
	game.advance(0.25)
	check(is_equal_approx(sample_model.mechanism.rotation.y, rot_paused),
		"Pause must freeze module animations under 200-module stress load")
	game.toggle_pause()

	var mem_mib := float(OS.get_static_memory_usage()) / (1024.0 * 1024.0)

	# Verify clean restart teardown releases all 194 non-starter module visuals.
	game.restart()
	await process_frame
	check(game.site.models.size() == 6 and game.simulation.buildings.size() == 6,
		"Restart must cleanly tear down 200-module stress scene back to 6 starter modules")

	game.queue_free()
	await process_frame

	print("STRESS_200_METRICS: modules=%d avg_tick_ms=%.2f max_tick_ms=%.2f scene_build_sync_ms=%.2f frame_step_ms=%.2f static_mem_mib=%.1f" % [
		TARGET_MODULES, avg_ms, max_ms, sync_ms, step_ms, mem_mib
	])
	if failures == 0:
		print("PASS: 200-module stress benchmark, determinism, mutation safety, scene sync and teardown")
	quit(1 if failures else 0)
