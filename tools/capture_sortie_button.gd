extends Node
## Simulate iPhone landscape standalone camp sortie tab: compact header,
## verify the sortie button sits above the squad chips and is fully visible.

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	UiKit.ui_scale_override = 1.15
	I18n.set_locale("zh_TW", false)
	var campaign := Campaign.new()
	campaign.new_game()
	var camp := CampScreen.new()
	camp.setup(campaign)
	camp.open_tab("出擊")
	add_child(camp)
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var go: Button = null
	var chip_top := 1e9
	for node: Node in camp.find_children("*", "Button", true, false):
		var b := node as Button
		if b.text == UiKit.T("出擊!"):
			go = b
		elif b.custom_minimum_size == Vector2(150, 64):
			chip_top = minf(chip_top, b.get_global_rect().position.y)
	if go != null:
		var r := go.get_global_rect()
		print("CAPTURE sortie rect=", r, " chip_top=", chip_top,
			" above_chips=", r.position.y + r.size.y <= chip_top,
			" fully_visible=", r.position.y >= 0.0 and r.position.y + r.size.y <= 720.0)
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/cap_sortie_button.png")
	print("CAPTURE saved /tmp/cap_sortie_button.png size=", img.get_size())
	get_tree().quit()
