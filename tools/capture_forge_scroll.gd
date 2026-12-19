extends Node
func _shot(name_: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_%s.png" % name_)
func _ready() -> void:
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().process_frame
	main.call("start_new_campaign")
	main.call("show_camp", "合成爐")
	await get_tree().process_frame
	var s: Node = main.get("current_screen")
	await _shot("forge_scroll_top")
	# simulate a finger drag on the recipe book (right column)
	var scrolls := s.find_children("*", "ScrollContainer", true, false)
	var book: ScrollContainer = scrolls[scrolls.size() - 1]
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(1040, 500)
	book._input(press)
	for step in range(1, 21):
		var motion := InputEventMouseMotion.new()
		motion.position = Vector2(1040, 500 - step * 15)
		motion.relative = Vector2(0, -15)
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		book._input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(1040, 200)
	book._input(release)
	print("recipe book scroll_vertical after drag: ", book.scroll_vertical)
	await _shot("forge_scroll_dragged")
	get_tree().quit()
