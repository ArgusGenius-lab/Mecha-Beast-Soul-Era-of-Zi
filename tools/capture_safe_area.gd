extends Node
## Safe-area verification (Chen 2026-12-26): render title / command
## center / camp / battle / result at desktop and phone window sizes and
## report every top-bar button's right-edge margin inside the 1280x720
## canvas, so the top-right language box can never sit clipped at the
## window edge. Screenshots land in /tmp/cap_safe_{size}_{screen}.png.

const SIZES: Array[Vector2i] = [
	Vector2i(1920, 1080), Vector2i(1366, 768), Vector2i(1280, 720),
	Vector2i(1024, 600), Vector2i(852, 393),
]

func _ready() -> void:
	I18n.set_locale("en", false) # longest labels: worst case for the corner
	var campaign := Campaign.new()
	campaign.new_game()
	for size: Vector2i in SIZES:
		DisplayServer.window_set_size(size)
		await _frames()
		var screens: Array = []
		var title := TitleScreen.new()
		screens.append(["title", title])
		var cc := CommandCenter.new()
		cc.setup(campaign, "home")
		screens.append(["command", cc])
		var camp := CampScreen.new()
		camp.setup(campaign)
		screens.append(["camp", camp])
		var battle := BattleScreen.new()
		battle.setup(campaign, 0)
		screens.append(["battle", battle])
		var result := ResultScreen.new()
		result.setup(campaign, 0, "victory", {"turns": 6, "stats": {}, "reward": {}})
		screens.append(["result", result])
		for entry: Array in screens:
			add_child(entry[1])
			await _frames()
			_report(size, str(entry[0]), entry[1])
			await _shot("/tmp/cap_safe_%dx%d_%s.png" % [size.x, size.y, str(entry[0])])
			entry[1].queue_free()
			await _frames()
	print("SAFE-AREA CAPTURE DONE")
	get_tree().quit()

func _frames() -> void:
	for i in 6:
		await get_tree().process_frame

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)

func _report(size: Vector2i, name: String, root: Node) -> void:
	var worst := 99999.0
	var count := 0
	for node: Node in root.find_children("*", "Button", true, false):
		var b := node as Button
		var r := b.get_global_rect()
		if b.visible and r.position.y < 100.0 and r.size.x > 0.0:
			count += 1
			worst = minf(worst, 1280.0 - r.end.x)
			print("SAFE ", size, " ", name, " '", b.text, "' rect=", r,
				" right_margin=", 1280.0 - r.end.x)
	print("SAFE-SUMMARY ", size, " ", name, " top_buttons=", count,
		" min_right_margin=", worst)
