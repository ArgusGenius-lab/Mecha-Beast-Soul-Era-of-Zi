extends Node
## Simulate Chen's iPhone Safari landscape command center (English):
## visible viewport ~852x340 CSS px, canvas fitted 16:9 by height
## (604x340, side bars), ui_scale forced to the small-height value.
## Saves /tmp/cap_iphone_cc_en.png and prints header fit measurements.

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(852, 340))
	UiKit.ui_scale_override = 1.15
	I18n.set_locale("en", false)
	var campaign := Campaign.new()
	campaign.new_game()
	var cc := CommandCenter.new()
	cc.setup(campaign, "home")
	add_child(cc)
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var title: Label = cc.get("_title")
	var resource: Label = cc.get("_resource_label")
	var sub: Label = cc.get("_sub_label")
	print("CAPTURE window=", DisplayServer.window_get_size(),
		" viewport=", get_viewport().get_visible_rect().size,
		" ui_scale=", UiKit.ui_scale())
	print("CAPTURE title text='", title.text, "' min_w=", title.get_minimum_size().x,
		" alloc_w=", title.size.x, " clip=", title.clip_text)
	print("CAPTURE resource text='", resource.text, "' min_w=", resource.get_minimum_size().x,
		" alloc_w=", resource.size.x, " clip=", resource.clip_text)
	print("CAPTURE subtitle visible=", sub.visible)
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/cap_iphone_cc_en.png")
	print("CAPTURE saved /tmp/cap_iphone_cc_en.png size=", img.get_size())
	get_tree().quit()
