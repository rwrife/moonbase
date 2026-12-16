class_name AccessibilitySettings
extends RefCounted

## Colony UX, accessibility, InputMap rebinding, HUD scaling, reduced-motion,
## localization helpers, and Web-safe audio volume/gesture controller (#12).

const MIN_UI_SCALE := 0.85
const MAX_UI_SCALE := 1.50

const REBINDABLE_ACTIONS: Array[String] = [
	"pan_left", "pan_right", "pan_up", "pan_down",
	"rotate_left", "rotate_right", "pause",
	"speed_one", "speed_two", "speed_four", "rotate_cw",
]

const DEFAULT_KEYCODES: Dictionary = {
	"pan_left": KEY_A,
	"pan_right": KEY_D,
	"pan_up": KEY_W,
	"pan_down": KEY_S,
	"rotate_left": KEY_Q,
	"rotate_right": KEY_E,
	"pause": KEY_SPACE,
	"speed_one": KEY_1,
	"speed_two": KEY_2,
	"speed_four": KEY_3,
	"rotate_cw": KEY_R,
}

const SECONDARY_ARROW_KEYCODES: Dictionary = {
	"pan_left": KEY_LEFT,
	"pan_right": KEY_RIGHT,
	"pan_up": KEY_UP,
	"pan_down": KEY_DOWN,
}

const STRINGS: Dictionary = {
	"status_ok": "[OK] Nominal",
	"status_warn": "[WARN] Caution",
	"status_crit": "[CRIT] Critical Alert",
	"status_offline": "[OFFLINE] Unsupplied",
	"audio_locked": "Audio waiting for first user click or key press.",
	"audio_muted": "Audio muted (visual & text alerts active).",
	"audio_active": "Audio active (Master {master}%, SFX {sfx}%, Ambience {ambience}%).",
	"upstream_hint": "Inspect upstream utility links: {cause}",
}

var ui_scale: float = 1.0
var reduced_motion: bool = false
var colorblind_labels: bool = true
var master_volume: float = 0.8
var sfx_volume: float = 0.85
var ambience_volume: float = 0.55
var muted: bool = false
var audio_unlocked: bool = false
var keybindings: Dictionary = {}


func _init() -> void:
	reset()


func reset() -> void:
	ui_scale = 1.0
	reduced_motion = false
	colorblind_labels = true
	master_volume = 0.8
	sfx_volume = 0.85
	ambience_volume = 0.55
	muted = false
	audio_unlocked = false
	keybindings = DEFAULT_KEYCODES.duplicate(true)


func set_ui_scale(value: float) -> float:
	if is_nan(value) or is_inf(value):
		return ui_scale
	ui_scale = snappedf(clampf(value, MIN_UI_SCALE, MAX_UI_SCALE), 0.05)
	return ui_scale


func set_reduced_motion(value: bool) -> void:
	reduced_motion = value


func set_colorblind_labels(value: bool) -> void:
	colorblind_labels = value


func set_volume(channel: String, value: float) -> float:
	var clamped := snappedf(clampf(value, 0.0, 1.0), 0.01)
	match channel:
		"master":
			master_volume = clamped
			return master_volume
		"sfx":
			sfx_volume = clamped
			return sfx_volume
		"ambience":
			ambience_volume = clamped
			return ambience_volume
	return 0.0


func set_muted(value: bool) -> void:
	muted = value


func unlock_audio_from_user_gesture() -> bool:
	audio_unlocked = true
	return audio_unlocked


func effective_volume(channel: String = "sfx") -> float:
	if muted or not audio_unlocked:
		return 0.0
	match channel:
		"master":
			return master_volume
		"sfx":
			return master_volume * sfx_volume
		"ambience":
			return master_volume * ambience_volume
	return 0.0


func audio_status_text() -> String:
	if muted:
		return tr_text("audio_muted")
	if not audio_unlocked:
		return tr_text("audio_locked")
	return tr_text("audio_active", {
		"master": int(round(master_volume * 100.0)),
		"sfx": int(round(sfx_volume * 100.0)),
		"ambience": int(round(ambience_volume * 100.0)),
	})


static func format_status_badge(level: String) -> String:
	match level:
		"ok", "nominal", "good":
			return "[OK]"
		"warn", "caution":
			return "[WARN]"
		"crit", "critical", "alert":
			return "[CRIT]"
		"offline":
			return "[OFFLINE]"
	return "[INFO]"


static func tr_text(key: String, params: Dictionary = {}) -> String:
	var template := str(STRINGS.get(key, key))
	for k: Variant in params:
		template = template.replace("{%s}" % str(k), str(params[k]))
	return template


func get_action_keycode(action: String) -> int:
	return int(keybindings.get(action, DEFAULT_KEYCODES.get(action, 0)))


func rebind_action(action: String, physical_keycode: int) -> Dictionary:
	if not (action in REBINDABLE_ACTIONS):
		return {"ok": false, "error": "Action '%s' is not rebindable." % action}
	if physical_keycode <= 0 or physical_keycode == KEY_ESCAPE:
		return {"ok": false, "error": "Key cannot be empty or Escape."}
	for other_action: String in REBINDABLE_ACTIONS:
		if other_action == action:
			continue
		if get_action_keycode(other_action) == physical_keycode:
			return {
				"ok": false,
				"error": "Key is already bound to '%s'." % other_action,
			}
	keybindings[action] = physical_keycode
	_apply_action_to_input_map(action, physical_keycode)
	return {"ok": true, "error": "", "action": action, "keycode": physical_keycode}


func reset_keybindings() -> void:
	keybindings = DEFAULT_KEYCODES.duplicate(true)
	for action: String in REBINDABLE_ACTIONS:
		_apply_action_to_input_map(action, int(DEFAULT_KEYCODES[action]))


func _apply_action_to_input_map(action: String, primary_keycode: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	var primary := InputEventKey.new()
	primary.physical_keycode = primary_keycode as Key
	InputMap.action_add_event(action, primary)
	if SECONDARY_ARROW_KEYCODES.has(action):
		var secondary := InputEventKey.new()
		secondary.physical_keycode = int(SECONDARY_ARROW_KEYCODES[action]) as Key
		InputMap.action_add_event(action, secondary)


func export_settings() -> Dictionary:
	return {
		"ui_scale": ui_scale,
		"reduced_motion": reduced_motion,
		"colorblind_labels": colorblind_labels,
		"master_volume": master_volume,
		"sfx_volume": sfx_volume,
		"ambience_volume": ambience_volume,
		"muted": muted,
		"keybindings": keybindings.duplicate(true),
	}


func import_settings(raw: Variant) -> bool:
	if not (raw is Dictionary):
		return false
	var data: Dictionary = raw
	set_ui_scale(float(data.get("ui_scale", 1.0)))
	set_reduced_motion(bool(data.get("reduced_motion", false)))
	set_colorblind_labels(bool(data.get("colorblind_labels", true)))
	set_volume("master", float(data.get("master_volume", 0.8)))
	set_volume("sfx", float(data.get("sfx_volume", 0.85)))
	set_volume("ambience", float(data.get("ambience_volume", 0.55)))
	set_muted(bool(data.get("muted", false)))
	var raw_keys: Variant = data.get("keybindings", {})
	if raw_keys is Dictionary:
		reset_keybindings()
		for action: String in REBINDABLE_ACTIONS:
			if (raw_keys as Dictionary).has(action):
				var code := int((raw_keys as Dictionary)[action])
				if code > 0 and code != KEY_ESCAPE:
					rebind_action(action, code)
	return true
