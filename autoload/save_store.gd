extends Node
## Local save file: campaign progress and tutorial flag. Offline single player.

const SAVE_PATH := "user://fusetactics_save.json"
const TEMP_PATH := "user://fusetactics_save.tmp"
const BACKUP_PATH := "user://fusetactics_save.bak"
const SAVE_VERSION := 1
const TUTORIAL_VERSION := 1

var _data: Dictionary = {}

func _ready() -> void:
	_load()

func _default_data() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"tutorial_version": 0,
		"tutorial_hints_enabled": true,
		"fusion_tutorial_completed": false,
		"campaign": {},
		"language_preference": "",
		"audio_settings": {"music_enabled": true, "attack_sfx_enabled": true},
		"battle_speed": 1.0,
	}

func _read_save_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return {}
	var candidate: Dictionary = parsed
	# Version migration: older versions are read field-by-field by
	# Campaign.from_dict; a newer version is still read best-effort
	# rather than silently wiping progress.
	if int(candidate.get("version", 0)) < 1:
		return {}
	return candidate

func _load() -> void:
	_data = _default_data()
	var candidate := _read_save_file(SAVE_PATH)
	if candidate.is_empty():
		# Interrupted write recovery: a complete temp file wins.
		candidate = _read_save_file(TEMP_PATH)
	if candidate.is_empty():
		# Corrupt main save: keep a backup copy before anything can
		# overwrite it, and try the backup from a previous incident.
		if FileAccess.file_exists(SAVE_PATH):
			var src := FileAccess.open(SAVE_PATH, FileAccess.READ)
			if src != null:
				var bytes := src.get_buffer(src.get_length())
				src.close()
				var bak := FileAccess.open(BACKUP_PATH, FileAccess.WRITE)
				if bak != null:
					bak.store_buffer(bytes)
					bak.close()
		candidate = _read_save_file(BACKUP_PATH)
		if candidate.is_empty():
			return
	_data.tutorial_version = clampi(int(candidate.get("tutorial_version", 0)) if candidate.get("tutorial_version", 0) is int or candidate.get("tutorial_version", 0) is float else 0, 0, TUTORIAL_VERSION)
	var camp: Variant = candidate.get("campaign", {})
	_data.campaign = camp if camp is Dictionary else {}
	# Beginner hints (Chen 2026-12-30): a first-time player always
	# starts with the guide on; veterans turn it off themselves on
	# the title screen or in the battle pause menu. A save that
	# never recorded a choice defaults on, even with cleared stages
	# (cleared stages never re-trigger the locked guide, and the
	# skip button stays visible). An explicitly saved choice is
	# always respected, so a veteran who turned it off is never
	# forced back on.
	_data.tutorial_hints_enabled = derive_tutorial_hints_enabled(candidate)
	# Stage-2 fusion guide (Chen 2026-12-29): old saves that already
	# cleared stage 2 count as done, so veterans are never locked.
	if candidate.get("fusion_tutorial_completed", null) is bool:
		_data.fusion_tutorial_completed = bool(candidate.fusion_tutorial_completed)
	else:
		var cleared2: Variant = (_data.campaign as Dictionary).get("cleared", {})
		_data.fusion_tutorial_completed = cleared2 is Dictionary and (cleared2 as Dictionary).has("s2")
	_data.language_preference = str(candidate.get("language_preference", ""))
	# Audio toggles live outside the campaign so restarting a campaign does
	# not reset the player's sound choices; old saves default to both on.
	var audio: Variant = candidate.get("audio_settings", {})
	if audio is Dictionary:
		_data.audio_settings = {
			"music_enabled": bool(audio.get("music_enabled", true)) if audio.get("music_enabled", true) is bool else true,
			"attack_sfx_enabled": bool(audio.get("attack_sfx_enabled", true)) if audio.get("attack_sfx_enabled", true) is bool else true,
		}

	# Battle presentation speed (Chen 2026-12-29): 1x / 2x toggle in the
	# battle HUD, persisted outside the campaign; old saves default 1x.
	var speed_v: Variant = candidate.get("battle_speed", 1.0)
	_data.battle_speed = 2.0 if (speed_v is int or speed_v is float) and float(speed_v) >= 1.5 else 1.0

func save() -> bool:
	var file := FileAccess.open(TEMP_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_data, "  "))
	file.close()
	var temporary := ProjectSettings.globalize_path(TEMP_PATH)
	var destination := ProjectSettings.globalize_path(SAVE_PATH)
	if FileAccess.file_exists(SAVE_PATH):
		var remove_error := DirAccess.remove_absolute(destination)
		if remove_error != OK:
			return false
	return DirAccess.rename_absolute(temporary, destination) == OK

func is_tutorial_completed(version: int = TUTORIAL_VERSION) -> bool:
	return int(_data.get("tutorial_version", 0)) >= version

func set_tutorial_completed(completed: bool, version: int = TUTORIAL_VERSION) -> void:
	_data.tutorial_version = clampi(version, 0, TUTORIAL_VERSION) if completed else 0
	save()

func is_fusion_tutorial_completed() -> bool:
	return bool(_data.get("fusion_tutorial_completed", false))

func set_fusion_tutorial_completed(completed: bool) -> void:
	_data.fusion_tutorial_completed = completed
	save()

## Pure rule behind the load-time default, kept static so tests can
## pin every save shape: explicit choice wins, no choice means on.
static func derive_tutorial_hints_enabled(candidate: Dictionary) -> bool:
	if candidate.get("tutorial_hints_enabled", null) is bool:
		return bool(candidate.tutorial_hints_enabled)
	return true

## Whether a stage's locked guide should run (Chen 2026-12-30):
## stage 1 and stage 2 each guide on a first play until the player
## dismisses that stage's guide (skip or finish) or turns the
## tutorial toggle off. Finishing/skipping stage 1 never disables
## the stage-2 fusion guide; the toggle off disables both.
func wants_tutorial_guide(stage_index: int, alert_level: int, is_replay: bool) -> bool:
	if not is_tutorial_hints_enabled() or alert_level > 0 or is_replay:
		return false
	match stage_index:
		0:
			return not is_tutorial_completed()
		1:
			return not is_fusion_tutorial_completed()
	return false

func is_tutorial_hints_enabled() -> bool:
	return bool(_data.get("tutorial_hints_enabled", true))

func set_tutorial_hints_enabled(enabled: bool) -> bool:
	_data.tutorial_hints_enabled = enabled
	return save()

func has_campaign() -> bool:
	return not (_data.get("campaign", {}) as Dictionary).is_empty()

func get_campaign() -> Dictionary:
	return (_data.get("campaign", {}) as Dictionary).duplicate(true)

func set_campaign(campaign: Dictionary) -> bool:
	_data.campaign = campaign.duplicate(true)
	return save()

func clear_campaign() -> void:
	_data.campaign = {}
	save()

func get_language_preference() -> String:
	return str(_data.get("language_preference", ""))

func set_language_preference(locale: String) -> bool:
	_data.language_preference = locale
	return save()

func get_audio_settings() -> Dictionary:
	var audio: Variant = _data.get("audio_settings", {})
	if audio is Dictionary:
		return {
			"music_enabled": bool(audio.get("music_enabled", true)) if audio.get("music_enabled", true) is bool else true,
			"attack_sfx_enabled": bool(audio.get("attack_sfx_enabled", true)) if audio.get("attack_sfx_enabled", true) is bool else true,
		}
	return {"music_enabled": true, "attack_sfx_enabled": true}

func set_audio_settings(music_enabled: bool, attack_sfx_enabled: bool) -> bool:
	_data.audio_settings = {
		"music_enabled": music_enabled,
		"attack_sfx_enabled": attack_sfx_enabled,
	}
	return save()

func get_battle_speed() -> float:
	return 2.0 if float(_data.get("battle_speed", 1.0)) >= 1.5 else 1.0

func set_battle_speed(speed_value: float) -> bool:
	_data.battle_speed = 2.0 if speed_value >= 1.5 else 1.0
	return save()
