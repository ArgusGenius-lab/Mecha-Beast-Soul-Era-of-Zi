extends Node
## Capture title / command center / camp headers to verify the shared
## top-right button slots (fullscreen / language / back) line up across
## screens, so returning from camp cannot land a tap on the language
## button. Saves /tmp/cap_header_{title,command,camp}.png and prints rects.

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	UiKit.ui_scale_override = 1.15
	I18n.set_locale("zh_TW", false)
	var campaign := Campaign.new()
	campaign.new_game()
	var title := TitleScreen.new()
	add_child(title)
	await _frames()
	_report("title", title)
	await _shot("/tmp/cap_header_title.png")
	title.queue_free()
	await _frames()
	var cc := CommandCenter.new()
	cc.setup(campaign, "home")
	add_child(cc)
	await _frames()
	_report("command", cc)
	await _shot("/tmp/cap_header_command.png")
	cc.queue_free()
	await _frames()
	var camp := CampScreen.new()
	camp.setup(campaign)
	camp.open_tab("出擊")
	add_child(camp)
	await _frames()
	_report("camp", camp)
	await _shot("/tmp/cap_header_camp.png")
	get_tree().quit()

func _frames() -> void:
	for i in 6:
		await get_tree().process_frame

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("CAPTURE saved ", path, " size=", img.get_size())

func _report(name: String, root: Node) -> void:
	for node: Node in root.find_children("*", "Button", true, false):
		var b := node as Button
		if b.get_global_rect().position.y < 100.0:
			print("HEADER ", name, " '", b.text, "' rect=", b.get_global_rect(), " visible=", b.visible)
