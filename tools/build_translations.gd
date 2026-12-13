extends SceneTree

const LOCALES := ["zh_TW", "zh_CN", "en", "ja", "ko"]

func _init() -> void:
	var file := FileAccess.open("res://data/translations.csv", FileAccess.READ)
	if file == null:
		printerr("Cannot open translations.csv")
		quit(1)
		return
	var header := file.get_csv_line()
	if header.size() < 6 or header[0] != "keys":
		printerr("Invalid translation CSV header")
		quit(1)
		return
	var tables: Dictionary = {}
	for locale in LOCALES:
		tables[locale] = Translation.new()
		(tables[locale] as Translation).locale = locale
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() < 6 or row[0].is_empty():
			continue
		for i in LOCALES.size():
			(tables[LOCALES[i]] as Translation).add_message(row[0], row[i + 1])
	file.close()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://data/translations"))
	for locale in LOCALES:
		var err := ResourceSaver.save(tables[locale], "res://data/translations/%s.translation" % locale)
		if err != OK:
			printerr("Failed to save %s: %s" % [locale, err])
			quit(1)
			return
	print("Generated %d translation resources" % LOCALES.size())
	quit()
