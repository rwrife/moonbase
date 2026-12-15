extends SceneTree

var failures := 0


func _init() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func run() -> void:
	test_mission_control_alerts_classification_and_accessibility()
	test_procedural_audio_cue_generation()
	await test_strategic_minimap_and_comms_banner_integration()
	if failures == 0:
		print("PASS: strategic overview minimap lenses, survey/lab overlays, and subtitled mission-control voice alerts")
	quit(1 if failures else 0)


func test_mission_control_alerts_classification_and_accessibility() -> void:
	var alerts := MissionControlAlerts.new()
	check(not alerts.audio_unlocked and not alerts.can_play_audio(),
		"Audio must stay locked until a real user gesture unlocks Web Audio")
	check(alerts.captions_enabled and not alerts.muted,
		"Captions must default enabled and audio unmuted")

	# Before user gesture, critical alert must still emit subtitle while suppressing audio.
	var pre_gesture := alerts.process_report("Reactor core critical at (0, -1): SCRAM immediately.", 5)
	check(str(pre_gesture.get("kind", "")) == MissionControlAlerts.ALERT_THERMAL_RUNAWAY,
		"Thermal runaway report must classify as thermal_runaway")
	check(not bool(pre_gesture.get("audio_played", true)),
		"Audio must not play before user gesture unlock")
	check("[KLAXON] CAPCOM:" in str(pre_gesture.get("subtitle", "")),
		"Thermal runaway alert must emit accessible klaxon caption even before audio unlock")

	# Unlock audio via user gesture, then test all critical event categories.
	alerts.unlock_audio_from_user_gesture()
	check(alerts.can_play_audio(), "User gesture must unlock audio playback")

	var flare := alerts.process_report("Solar flare forecast: arrival in 3 days.", 6)
	check(str(flare.get("kind", "")) == MissionControlAlerts.ALERT_SOLAR_FLARE and bool(flare.get("audio_played", false)),
		"Solar flare forecast must trigger warning alert with audio after unlock")

	var prospect := alerts.process_report("Survey complete: discovered water-ice deposit.", 7)
	check(str(prospect.get("kind", "")) == MissionControlAlerts.ALERT_PROSPECTING_DISCOVERY,
		"Prospecting discovery must classify correctly")

	var unrest := alerts.process_report("Labor warning: miner fights reported in work shifts.", 8)
	check(str(unrest.get("kind", "")) == MissionControlAlerts.ALERT_LABOR_UNREST,
		"Labor unrest report must classify correctly")

	var lander := alerts.process_report("Supply lander delivered +4 t supplies.", 9)
	check(str(lander.get("kind", "")) == MissionControlAlerts.ALERT_LANDER_TOUCHDOWN,
		"Lander delivery report must classify as lander_touchdown")

	# Deduplication on identical message same day.
	var dup := alerts.process_report("Supply lander delivered +4 t supplies.", 9)
	check(dup.is_empty(), "Identical alert on same day must be deduplicated")

	# Muted accessibility mode: audio suppressed, subtitles still emitted!
	alerts.set_muted(true)
	check(not alerts.can_play_audio(), "Muted mode must suppress audio playback")
	var muted_alert := alerts.process_report("Life-support alert: 0/8 crew supplied.", 10)
	check(str(muted_alert.get("kind", "")) == MissionControlAlerts.ALERT_LIFE_SUPPORT
		and not bool(muted_alert.get("audio_played", true))
		and "[KLAXON] EECOM:" in str(muted_alert.get("subtitle", "")),
		"Muted mode must keep subtitled captions active while suppressing audio")


func test_procedural_audio_cue_generation() -> void:
	for cue in [
		MissionControlAlerts.CUE_KLAXON,
		MissionControlAlerts.CUE_CHIME,
		MissionControlAlerts.CUE_PING,
		MissionControlAlerts.CUE_CHIRP,
	]:
		var samples := MissionControlAlerts.build_cue_samples(cue, 8000)
		check(samples.size() > 100, "Cue '%s' must synthesize non-empty PCM samples" % cue)
		var peak := 0.0
		for s in samples:
			peak = maxf(peak, absf(s))
		check(peak > 0.05 and peak <= 1.0, "Cue '%s' PCM samples must be audible and normalized (peak=%.3f)" % [cue, peak])


func test_strategic_minimap_and_comms_banner_integration() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	var game: ColonyGame = packed.instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game.configure_save_store(ColonySaveStore.new(SaveStorageBackend.MemoryBackend.new()))

	# 1. All 7 strategic overview minimap lenses must exist and switch cleanly.
	var omap := game.hud.overhead_map
	for lens_id in ["all", "power", "life", "heat", "prospect", "radiation", "staffing"]:
		check(omap.lens_buttons.has(lens_id), "Strategic overview map must expose '%s' lens button" % lens_id)
		omap.set_lens(lens_id)
		check(omap.current_lens == lens_id and omap.radar_canvas.lens == lens_id,
			"Switching strategic overview lens to '%s' must synchronize canvas" % lens_id)

	# 2. Place a Science Lab and Survey Flag and redraw prospect lens without errors.
	game.simulation.place("reactor", Vector2i(0, -1))
	game.simulation.place("lab", Vector2i(1, 0))
	game.simulation.place_flag(Vector2i(2, 2), SiteSurvey.FLAG_HELIUM3, "He3 Pocket")
	omap.set_lens("prospect")
	omap.update_map(game.simulation, Vector2i(1, 0), false)
	await process_frame

	# 3. CommsBanner subtitle strip, MUTE/CC controls, and user-gesture Web Audio unlock.
	var banner := game.hud.comms_banner
	check(banner.mute_button != null and banner.captions_button != null and banner.subtitle_label != null,
		"CommsBanner must expose MUTE, CC and subtitle accessibility controls")
	check(not banner.alerts.audio_unlocked, "Audio must start locked before user input")

	var key_ev := InputEventKey.new()
	key_ev.physical_keycode = KEY_M
	key_ev.pressed = true
	game._unhandled_input(key_ev)
	check(banner.alerts.audio_unlocked, "First user keyboard gesture must unlock Web Audio")
	check(omap.collapsed, "Pressing M must toggle the Strategic Overview Map")
	game._unhandled_input(key_ev)
	check(not omap.collapsed, "Pressing M again must expand the Strategic Overview Map")

	banner.set_muted(true)
	banner.set_report("Solar flare forecast: arrival in 3 days.", game.simulation, false)
	check(banner.subtitle_label.visible and "[ALERT] FLIGHT:" in banner.subtitle_label.text,
		"CommsBanner must display subtitled Mission Control caption even when muted")
	banner.set_captions_enabled(false)
	check(not banner.subtitle_label.visible, "Disabling CC must hide subtitle strip")
	banner.set_captions_enabled(true)
	check(banner.subtitle_label.visible, "Re-enabling CC must restore subtitle strip")

	game.queue_free()
	await process_frame
