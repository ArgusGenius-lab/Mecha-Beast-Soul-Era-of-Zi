extends Node
## Five-locale translation facade. CSV is the primary catalog; the legacy JSON
## remains a safe fallback for keys that have not yet been migrated.

signal locale_changed(locale: String)

const SUPPORTED_LOCALES: Array[String] = ["zh_TW", "zh_CN", "en", "ja", "ko"]
const LOCALE_LABEL_KEYS := {
	"zh_TW": "lang.zh_TW",
	"zh_CN": "lang.zh_CN",
	"en": "lang.en",
	"ja": "lang.ja",
	"ko": "lang.ko",
}
const LEGACY_CATALOG_PATH := "res://localization/zh-TW.json"

var _catalog: Dictionary = {}
var _csv_catalog: Dictionary = {}
var _locale := "en"
var _text_cache: Dictionary = {}
var _has_cache: Dictionary = {}

func _ready() -> void:
	_catalog = _load_catalog(LEGACY_CATALOG_PATH)
	_csv_catalog = _load_csv_catalog("res://data/translations.csv")
	var saved := str(SaveStore.get_language_preference()) if SaveStore.has_method("get_language_preference") else ""
	_set_locale_internal(saved if saved in SUPPORTED_LOCALES else _detect_locale(), false)

func _load_catalog(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}

func _load_csv_catalog(path: String) -> Dictionary:
	var result: Dictionary = {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return result
	var header := file.get_csv_line()
	if header.size() < 6:
		file.close()
		return result
	for locale in SUPPORTED_LOCALES:
		result[locale] = {}
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() < 6 or row[0].is_empty():
			continue
		for i in SUPPORTED_LOCALES.size():
			(result[SUPPORTED_LOCALES[i]] as Dictionary)[row[0]] = row[i + 1]
	file.close()
	return result

func _detect_locale() -> String:
	var raw := ""
	if OS.has_feature("web"):
		# JavaScriptBridge is available only in Web exports; keep the fallback
		# outside this branch so headless/native tests do not need a browser.
		raw = str(JavaScriptBridge.eval("navigator.language || ''"))
	if raw.is_empty():
		raw = OS.get_locale()
	raw = raw.replace("_", "-").to_lower()
	if raw.begins_with("zh-tw") or raw.begins_with("zh-hk") or raw.begins_with("zh-hant"):
		return "zh_TW"
	if raw.begins_with("zh"):
		return "zh_CN"
	if raw.begins_with("ja"):
		return "ja"
	if raw.begins_with("ko"):
		return "ko"
	return "en"

func _set_locale_internal(locale: String, persist: bool) -> void:
	var next := locale if locale in SUPPORTED_LOCALES else "en"
	_locale = next
	_text_cache.clear()
	_has_cache.clear()
	TranslationServer.set_locale(next)
	if persist and SaveStore.has_method("set_language_preference"):
		SaveStore.set_language_preference(next)
	locale_changed.emit(_locale)

func set_locale(locale: String, persist: bool = true) -> void:
	_set_locale_internal(locale, persist)

func cycle_locale() -> String:
	var index := SUPPORTED_LOCALES.find(_locale)
	_set_locale_internal(SUPPORTED_LOCALES[(index + 1) % SUPPORTED_LOCALES.size()], true)
	return _locale

func current_locale() -> String:
	return _locale

func get_locale() -> String:
	return _locale

func locale_label() -> String:
	return t(str(LOCALE_LABEL_KEYS.get(_locale, "lang.en")))

func text(key: String, replacements: Dictionary = {}) -> String:
	var result: String
	if replacements.is_empty() and _text_cache.has(key):
		result = str(_text_cache[key])
	else:
		result = TranslationServer.translate(key)
		if result.is_empty() or result == key:
			var current: Dictionary = _csv_catalog.get(_locale, {})
			result = str(current.get(key, _catalog.get(key, key)))
		if replacements.is_empty():
			_text_cache[key] = result
	for token: Variant in replacements:
		result = result.replace("{%s}" % str(token), str(replacements[token]))
	return result

func t(key: String, replacements: Dictionary = {}) -> String:
	return text(key, replacements)

func has_key(key: String) -> bool:
	# CSV is the canonical runtime catalog.  Include it here so data helpers
	# (unit/item/stage/set names) do not mistake a CSV key for a missing key and
	# silently fall back to the Traditional Chinese design-data value.
	if _has_cache.has(key):
		return bool(_has_cache[key])
	var csv_locale: Dictionary = _csv_catalog.get(_locale, {})
	var found := TranslationServer.translate(key) != key or _catalog.has(key) or csv_locale.has(key)
	_has_cache[key] = found
	return found

func catalog_keys() -> Array:
	return _catalog.keys()
