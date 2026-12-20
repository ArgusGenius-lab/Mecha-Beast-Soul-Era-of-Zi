extends Node
## Chen 2026-12-20: ruin scene comparison -- 1 / 2H / 2V / 3H / 2x2
## clusters plus connected forest/mountain/water/marsh/lava checks.
func _ready() -> void:
	# single / pair / L3 / quad ruin + mountain + water/lava quads
	var rows := [
		"..............",
		".#..##..##....",
		".........#....",
		".##..mm.wwll.",
		".##..mm.wwll.",
		"..............",
		".f....~~......",
		".ff...~~......",
		"..............",
	]
	var st := BattleState.new()
	st.setup({"map": rows, "spawns": [], "enemies": []}, [])
	var view := BattleView.new()
	view.tile_size = 64.0
	view.set_state(st)
	view.position = Vector2(24, 24)
	add_child(view)
	await get_tree().create_timer(1.4).timeout
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(
		"/home/hatch/workspace/games/steel-beast-soul/cap_ruin_scene_compare.png")
	print("[capture-ruin-scene] saved")
	get_tree().quit()
