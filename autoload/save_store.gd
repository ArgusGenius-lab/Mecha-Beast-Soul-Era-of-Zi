extends Node
## Local save file: campaign progress and tutorial flag. Offline single player.

const SAVE_PATH := "user://fusetactics_save.json"
const TEMP_PATH := "user://fusetactics_save.tmp"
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
	}

func _load() -> void:
	_data = _default_data()
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return
	var candidate: Dictionary = parsed
	if int(candidate.get("version", 0)) != SAVE_VERSION:
		return
	_data.tutorial_version = clampi(int(candidate.get("tutorial_version", 0)), 0, TUTORIAL_VERSION)
	var camp: Variant = candidate.get("campaign", {})
	_data.campaign = camp if camp is Dictionary else {}
	_data.language_preference = str(candidate.get("language_preference", ""))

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
