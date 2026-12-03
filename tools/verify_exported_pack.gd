extends SceneTree

var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_verify")

func _verify() -> void:
	_check(ProjectSettings.get_setting("application/config/name") == "鋼鐵獸魂：Zi紀元", "exported identity")
	for path: String in [
		"share/favicon.png", "share/loading_logo.png",
		"ui/bg_title.png", "ui/bg_camp.png", "ui/bg_battle.png", "ui/bg_result.png", "ui/emblem_fuse.png",
		"fonts/NotoSansTC-VF.subset.woff2", "fonts/noto_sans_tc_regular.tres",
		"units/u_wolf.png", "units/u_tiger.png", "units/u_eagle.png",
		"icons/eq_reactor.png", "icons/mat_alloy.png", "tiles/t_base.png",
	]:
		_check(ResourceLoader.exists("res://assets/" + path), "pack resource: " + path)
	_check(ResourceLoader.exists("res://localization/zh-TW.json"), "exported locale: zh-TW")
	_check(not ResourceLoader.exists("res://test/test_suite.tscn"), "test scene excluded")
	_check(not ResourceLoader.exists("res://tools/capture_native.gd"), "native capture tool excluded")
	_check(not ResourceLoader.exists("res://tools/verify_exported_pack.gd"), "pack verifier excluded")
	_check(not ResourceLoader.exists("res://assets/template/ui/loading-background.png"), "template loading art excluded")
	_check(not ResourceLoader.exists("res://assets/ai/title_background.png"), "raw AI masters excluded")
	for developer_file: String in ["asset-provenance.json", "template-provenance.json", "assets.lock.json", "template.json", "game-verification.json"]:
		_check(not ResourceLoader.exists("res://" + developer_file), "developer metadata excluded: " + developer_file)
	var font := load("res://assets/fonts/noto_sans_tc_regular.tres") as Font
	_check(font != null, "exported Traditional Chinese font")
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://localization/zh-TW.json"))
	for value: String in catalog.values():
		for index: int in value.length():
			var codepoint := value.unicode_at(index)
			if codepoint >= 32:
				_check(font != null and font.has_char(codepoint), "exported glyph: %d" % codepoint)
	var packed := load("res://scenes/main.tscn") as PackedScene
	_check(packed != null, "exported main scene")
	if packed != null:
		var main := packed.instantiate()
		root.add_child(main)
		await process_frame
		await process_frame
		_check(main.get("screen_name") == "title", "pack boots to title")
		_check(main.get("current_screen") != null, "title screen instantiated")
		_check(not main.has_method("_maybe_capture"), "capture routing removed from runtime")
		_check(not main.has_method("_open_tuning"), "release tuning entry point excluded")
		main.queue_free()
		await process_frame
	if _failures.is_empty():
		print("[exported-pack] PASS: identity, game assets, Traditional Chinese font, exclusions, title boot")
		quit(0)
	else:
		for failure: String in _failures:
			push_error("[exported-pack] " + failure)
		quit(1)

func _check(condition: bool, context: String) -> void:
	if not condition and context not in _failures:
		_failures.append(context)
