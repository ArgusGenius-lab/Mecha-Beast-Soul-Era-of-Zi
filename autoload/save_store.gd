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
		"campaign": {},
		"language_preference": "",
		"audio_settings": {"music_enabled": true, "attack_sfx_enabled": true},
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
	_data.language_preference = str(candidate.get("language_preference", ""))
	# Audio toggles live outside the campaign so restarting a campaign does
	# not reset the player's sound choices; old saves default to both on.
	var audio: Variant = candidate.get("audio_settings", {})
	if audio is Dictionary:
		_data.audio_settings = {
			"music_enabled": bool(audio.get("music_enabled", true)) if audio.get("music_enabled", true) is bool else true,
			"attack_sfx_enabled": bool(audio.get("attack_sfx_enabled", true)) if audio.get("attack_sfx_enabled", true) is bool else true,
		}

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
