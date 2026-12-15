class_name MissionControlAlerts
extends RefCounted

## Subtitled Mission Control voice & klaxon alert controller with muted/caption
## accessibility and Web Audio user-gesture compliance (#36).

const ALERT_THERMAL_RUNAWAY := "thermal_runaway"
const ALERT_SOLAR_FLARE := "solar_flare_forecast"
const ALERT_PROSPECTING_DISCOVERY := "prospecting_discovery"
const ALERT_LABOR_UNREST := "labor_unrest"
const ALERT_LANDER_TOUCHDOWN := "lander_touchdown"
const ALERT_LIFE_SUPPORT := "life_support_alert"

const CUE_KLAXON := "klaxon"
const CUE_CHIME := "chime"
const CUE_PING := "ping"
const CUE_CHIRP := "chirp"

const MAX_RECENT := 12

const DEFINITIONS: Dictionary = {
	ALERT_THERMAL_RUNAWAY: {
		"severity": "critical",
		"callsign": "CAPCOM",
		"cue": CUE_KLAXON,
		"prefix": "[KLAXON] CAPCOM:",
		"default_text": "Reactor thermal runaway imminent — SCRAM or restore radiator cooling.",
	},
	ALERT_SOLAR_FLARE: {
		"severity": "warning",
		"callsign": "FLIGHT",
		"cue": CUE_CHIME,
		"prefix": "[ALERT] FLIGHT:",
		"default_text": "Solar flare forecast inbound — prepare crew radiation shelter.",
	},
	ALERT_PROSPECTING_DISCOVERY: {
		"severity": "info",
		"callsign": "SCIENCE",
		"cue": CUE_PING,
		"prefix": "[PING] SCIENCE:",
		"default_text": "Subsurface resource discovery confirmed and flagged.",
	},
	ALERT_LABOR_UNREST: {
		"severity": "warning",
		"callsign": "OPS",
		"cue": CUE_CHIME,
		"prefix": "[ALERT] OPS:",
		"default_text": "Crew labor unrest reported — review morale and habitats.",
	},
	ALERT_LANDER_TOUCHDOWN: {
		"severity": "info",
		"callsign": "PAD CONTROL",
		"cue": CUE_CHIRP,
		"prefix": "[COMMS] PAD CONTROL:",
		"default_text": "Supply lander touchdown confirmed — offloading cargo.",
	},
	ALERT_LIFE_SUPPORT: {
		"severity": "critical",
		"callsign": "EECOM",
		"cue": CUE_KLAXON,
		"prefix": "[KLAXON] EECOM:",
		"default_text": "Habitat life-support outage — inspect upstream utilities.",
	},
}

var muted: bool = false
var captions_enabled: bool = true
var audio_unlocked: bool = false
var last_alert: Dictionary = {}
var recent_alerts: Array[Dictionary] = []
var _last_dedupe_key: String = ""


func reset() -> void:
	last_alert = {}
	recent_alerts.clear()
	_last_dedupe_key = ""


func set_muted(value: bool) -> void:
	muted = value


func set_captions_enabled(value: bool) -> void:
	captions_enabled = value


## Must be called from a real user pointer/keyboard gesture to satisfy browser
## Web Audio autoplay restrictions before any klaxon/chime synthesis plays.
func unlock_audio_from_user_gesture() -> bool:
	audio_unlocked = true
	return audio_unlocked


func can_play_audio() -> bool:
	return audio_unlocked and not muted


static func classify_message(message: String) -> String:
	var lower := message.to_lower()
	if "thermal runaway" in lower or "core critical" in lower or "meltdown" in lower:
		return ALERT_THERMAL_RUNAWAY
	if "solar flare" in lower:
		return ALERT_SOLAR_FLARE
	if "prospect" in lower or "survey complete" in lower or "discovered" in lower or "flag planted" in lower:
		return ALERT_PROSPECTING_DISCOVERY
	if "unrest" in lower or "strike" in lower or "slowdown" in lower or "miner fights" in lower:
		return ALERT_LABOR_UNREST
	if "delivered" in lower or "touchdown" in lower or "offload" in lower or "supply lander" in lower:
		return ALERT_LANDER_TOUCHDOWN
	if "life-support alert" in lower or "habitat" in lower and "outage" in lower:
		return ALERT_LIFE_SUPPORT
	return ""


func trigger_alert(kind: String, detail: String = "", day: int = 1) -> Dictionary:
	if not DEFINITIONS.has(kind):
		return {}
	var dedupe_key := "%s:%d:%s" % [kind, day, detail]
	if dedupe_key == _last_dedupe_key:
		return {}
	_last_dedupe_key = dedupe_key

	var def: Dictionary = DEFINITIONS[kind]
	var body := detail.strip_edges()
	if body.is_empty():
		body = str(def["default_text"])
	var subtitle := "%s %s" % [str(def["prefix"]), body]
	var will_play_audio := can_play_audio()
	var entry := {
		"kind": kind,
		"severity": str(def["severity"]),
		"callsign": str(def["callsign"]),
		"cue": str(def["cue"]),
		"subtitle": subtitle,
		"day": day,
		"audio_played": will_play_audio,
		"caption_visible": captions_enabled,
	}
	last_alert = entry
	recent_alerts.push_front(entry.duplicate(true))
	if recent_alerts.size() > MAX_RECENT:
		recent_alerts.resize(MAX_RECENT)
	return entry


func process_report(message: String, day: int = 1) -> Dictionary:
	var kind := classify_message(message)
	if kind.is_empty():
		return {}
	return trigger_alert(kind, message, day)


## Generates deterministic short PCM mono samples for procedural Web-safe cues
## without requiring external audio asset files.
static func build_cue_samples(cue: String, sample_rate: int = 22050) -> PackedFloat32Array:
	var duration := 0.28 if cue == CUE_KLAXON else 0.16
	var count := maxi(1, int(round(duration * float(sample_rate))))
	var out := PackedFloat32Array()
	out.resize(count)
	for i in range(count):
		var t := float(i) / float(sample_rate)
		var env := minf(1.0, t / 0.01) * minf(1.0, (duration - t) / 0.02)
		var s := 0.0
		match cue:
			CUE_KLAXON:
				var f := 640.0 if int(t * 14.0) % 2 == 0 else 480.0
				s = sin(TAU * f * t) * 0.35 + sin(TAU * f * 2.0 * t) * 0.12
			CUE_CHIME:
				s = sin(TAU * 523.25 * t) * 0.30 + sin(TAU * 659.25 * t) * 0.18
			CUE_PING:
				s = sin(TAU * 880.0 * t) * 0.28 * exp(-t * 9.0)
			_:
				s = sin(TAU * 740.0 * t) * 0.24
		out[i] = clampf(s * env, -1.0, 1.0)
	return out
