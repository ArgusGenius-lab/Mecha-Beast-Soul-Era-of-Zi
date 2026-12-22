extends Node
## Capture the title screen in all five locales (Chen 2026-12-22 title size).

func _ready() -> void:
	for loc: String in ["zh_TW", "zh_CN", "en", "ja", "ko"]:
		I18n.set_locale(loc, false)
		var scr := TitleScreen.new()
		add_child(scr)
		for i in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png("/tmp/cap_title_%s.png" % loc)
		for node: Node in scr.find_children("*", "Label", true, false):
			var l := node as Label
			if l.text == I18n.t("鋼鐵獸魂：Zi紀元"):
				var f := l.get_theme_font("font")
				var sz := l.get_theme_font_size("font_size")
				print("TITLE ", loc, " size=", sz, " width=", f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x, " rect=", l.get_global_rect())
		scr.queue_free()
		await get_tree().process_frame
	I18n.set_locale("zh_TW", false)
	get_tree().quit()
