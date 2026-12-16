extends SceneTree

var failures := 0


func _init() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func run() -> void:
	test_accessibility_settings_and_audio_gate()
	test_input_map_rebinding_and_conflict_rejection()
	test_settings_persistence_round_trip()
	await test_hud_scaling_reduced_motion_and_focus_isolation()
	if failures == 0:
		print("PASS: accessibility settings, HUD scaling, reduced motion, InputMap rebinding, audio gesture gate and focus isolation")
	quit(1 if failures else 0)


func test_accessibility_settings_and_audio_gate() -> void:
	var s := AccessibilitySettings.new()
	check(is_equal_approx(s.ui_scale, 1.0) and not s.reduced_motion and s.colorblind_labels,
		"Default accessibility settings must be initialized cleanly")

	# UI scale clamps safely to [0.85, 1.50].
	check(is_equal_approx(s.set_ui_scale(0.4), AccessibilitySettings.MIN_UI_SCALE),
		"UI scale below minimum must clamp to 0.85")
	check(is_equal_approx(s.set_ui_scale(2.5), AccessibilitySettings.MAX_UI_SCALE),
		"UI scale above maximum must clamp to 1.50")
	check(is_equal_approx(s.set_ui_scale(1.25), 1.25), "Valid UI scale must apply")

	# Web Audio user-gesture gate and volume channels.
	check(not s.audio_unlocked and is_zero_approx(s.effective_volume("sfx")),
		"Audio must stay locked (0.0 effective volume) before first user gesture")
	check("first user click" in s.audio_status_text().to_lower(),
		"Audio status must explicitly describe Web Audio gesture requirement")

	s.unlock_audio_from_user_gesture()
	s.set_volume("master", 0.5)
	s.set_volume("sfx", 0.8)
	s.set_volume("ambience", 0.4)
	check(is_equal_approx(s.effective_volume("sfx"), 0.4),
		"Effective SFX volume must multiply master * sfx after unlock")
	check(is_equal_approx(s.effective_volume("ambience"), 0.2),
		"Effective ambience volume must multiply master * ambience after unlock")

	s.set_muted(true)
	check(is_zero_approx(s.effective_volume("sfx")) and "muted" in s.audio_status_text().to_lower(),
		"Muted mode must zero effective volume and report visual/text alerts active")

	# Colorblind non-color status badges and localization template formatting.
	check(AccessibilitySettings.format_status_badge("ok") == "[OK]"
		and AccessibilitySettings.format_status_badge("warn") == "[WARN]"
		and AccessibilitySettings.format_status_badge("critical") == "[CRIT]"
		and AccessibilitySettings.format_status_badge("offline") == "[OFFLINE]",
		"Status badges must communicate state beyond color alone")
	var localized := AccessibilitySettings.tr_text("upstream_hint", {"cause": "Reactor offline"})
	check("Reactor offline" in localized, "Localization template helper must substitute parameters")


func test_input_map_rebinding_and_conflict_rejection() -> void:
	var s := AccessibilitySettings.new()

	# Reject non-rebindable action and Escape key without mutating bindings.
	check(not bool(s.rebind_action("nonexistent_action", KEY_F)["ok"]),
		"Unknown action must be rejected")
	check(not bool(s.rebind_action("pause", KEY_ESCAPE)["ok"]),
		"Escape key must be reserved and rejected for rebinding")

	# Reject conflicting keybinding (KEY_R is already bound to rotate_cw) without mutating InputMap.
	var conflict := s.rebind_action("pause", KEY_R)
	check(not bool(conflict["ok"]) and s.get_action_keycode("pause") == KEY_SPACE,
		"Conflicting keybinding must be rejected without mutating existing binding")

	# Valid rebind updates InputMap cleanly.
	var ok_rebind := s.rebind_action("rotate_cw", KEY_T)
	check(bool(ok_rebind["ok"]) and s.get_action_keycode("rotate_cw") == KEY_T,
		"Valid rebind must update action keycode")
	var events := InputMap.action_get_events("rotate_cw")
	check(not events.is_empty() and (events[0] as InputEventKey).physical_keycode == KEY_T,
		"Rebinding must apply directly to Godot InputMap")

	# Reset restores defaults including secondary arrow keys on pan_*.
	s.reset_keybindings()
	check(s.get_action_keycode("rotate_cw") == KEY_R, "Reset must restore rotate_cw to KEY_R")
	var pan_events := InputMap.action_get_events("pan_left")
	check(pan_events.size() == 2 and (pan_events[1] as InputEventKey).physical_keycode == KEY_LEFT,
		"Reset must preserve secondary arrow keys on camera pan actions")


func test_settings_persistence_round_trip() -> void:
	var s := AccessibilitySettings.new()
	s.set_ui_scale(1.2)
	s.set_reduced_motion(true)
	s.set_colorblind_labels(false)
	s.set_volume("master", 0.65)
	s.set_volume("sfx", 0.5)
	s.set_volume("ambience", 0.3)
	s.set_muted(true)
	s.rebind_action("rotate_cw", KEY_T)
	var exported := s.export_settings()

	var restored := AccessibilitySettings.new()
	check(restored.import_settings(exported), "Exported accessibility settings must import cleanly")
	check(is_equal_approx(restored.ui_scale, 1.2)
		and restored.reduced_motion
		and not restored.colorblind_labels
		and restored.muted
		and is_equal_approx(restored.master_volume, 0.65)
		and restored.get_action_keycode("rotate_cw") == KEY_T,
		"All accessibility, volume and keybinding settings must round-trip")
	restored.reset_keybindings()


func test_hud_scaling_reduced_motion_and_focus_isolation() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	var game: ColonyGame = packed.instantiate()
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game.configure_save_store(ColonySaveStore.new(SaveStorageBackend.MemoryBackend.new()))

	# 1. HUD scaling propagates to hud_root.
	game.hud.set_ui_scale(1.15)
	check(is_equal_approx(game.hud.hud_root.scale.x, 1.15)
		and is_equal_approx(game.hud.hud_root.scale.y, 1.15),
		"HUD scale setting must scale hud_root uniformly")
	game.hud.set_ui_scale(1.0)

	# 2. Reduced motion freezes CommsBanner critical pulse and OverheadMap radar animation.
	game.hud.comms_banner.severity = "critical"
	game.hud.set_reduced_motion(true)
	var prev_radar_anim := game.hud.overhead_map.radar_canvas.anim_time
	game.hud.comms_banner._process(0.5)
	game.hud.overhead_map.radar_canvas._process(0.5)
	check(is_zero_approx(game.hud.comms_banner.pulse_time)
		and game.hud.comms_banner.signal_bars.paused
		and is_equal_approx(game.hud.overhead_map.radar_canvas.anim_time, prev_radar_anim),
		"Reduced motion must freeze critical pulse, signal bars and radar animation")

	# 3. Real user key gesture unlocks Web Audio in ColonyGame._unhandled_input.
	check(not game.hud.settings.audio_unlocked, "Audio must start locked before first user gesture")
	var key_ev := InputEventKey.new()
	key_ev.physical_keycode = KEY_R
	key_ev.pressed = true
	game._unhandled_input(key_ev)
	check(game.hud.settings.audio_unlocked, "User gesture in ColonyGame must unlock Web Audio")

	# 4. Focused text input blocks world shortcuts (e.g., Space must not toggle pause while typing).
	var edit := LineEdit.new()
	game.hud.hud_root.add_child(edit)
	edit.grab_focus()
	await process_frame
	check(game.hud.has_focused_ui_control(), "Focused LineEdit must be detected by HUD focus guard")
	var paused_before := game.paused
	var space_ev := InputEventKey.new()
	space_ev.physical_keycode = KEY_SPACE
	space_ev.pressed = true
	game._unhandled_input(space_ev)
	check(game.paused == paused_before,
		"Focused text control must prevent gameplay pause shortcut conflicts")
	edit.queue_free()

	game.queue_free()
	await process_frame
