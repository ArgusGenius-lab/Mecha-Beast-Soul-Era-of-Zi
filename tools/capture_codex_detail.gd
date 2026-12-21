extends Node
func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	UiKit.ui_scale_override = 1.15
	I18n.set_locale("zh_TW", false)
	var campaign := Campaign.new()
	campaign.new_game()
	campaign.cleared["s1"] = {"rank": "S", "turns": 5}
	var camp := CampScreen.new()
	camp.setup(campaign)
	camp.open_tab("圖鑑")
	camp.codex_detail_key = "tiger+wolf"
	add_child(camp)
	await _frames()
	await _shot("/tmp/cap_codex_detail.png")
	camp.codex_detail_key = "tiger+wolf+eagle+rhino"
	camp._refresh()
	await _frames()
	await _shot("/tmp/cap_codex_locked.png")
	I18n.set_locale("en", false)
	camp.codex_detail_key = "wolf+turtle"
	camp._refresh()
	await _frames()
	await _shot("/tmp/cap_codex_detail_en.png")
	get_tree().quit()
func _frames() -> void:
	for i in 8:
		await get_tree().process_frame
func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("CAPTURE ", path)
