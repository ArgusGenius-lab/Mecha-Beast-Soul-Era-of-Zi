extends Node
## Single-language catalog (Traditional Chinese). No selector, no auto-detection.

signal locale_changed(locale: String)

const LOCALE := "zh-TW"
const CATALOG_PATH := "res://localization/zh-TW.json"

var _catalog: Dictionary = {}

func _ready() -> void:
	_catalog = _load_catalog(CATALOG_PATH)

func _load_catalog(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("I18n: missing catalog " + path)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		push_error("I18n: invalid catalog " + path)
		return {}
	return parsed

func text(key: String, replacements: Dictionary = {}) -> String:
	var result := str(_catalog.get(key, key))
	for token: Variant in replacements:
		result = result.replace("{%s}" % str(token), str(replacements[token]))
	return result

func t(key: String, replacements: Dictionary = {}) -> String:
	return text(key, replacements)

func has_key(key: String) -> bool:
	return _catalog.has(key)

func get_locale() -> String:
	return LOCALE

func catalog_keys() -> Array:
	return _catalog.keys()
