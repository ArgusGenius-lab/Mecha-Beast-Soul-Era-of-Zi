extends Node
## Perf bench: stage 2 board, idle ambient animation. Prints avg draw
## calls / primitives / process time over sampled frames + screenshot.

func _leaf(state: BattleState, id: String, side: String, pos: Vector2i) -> BattleUnit:
	var u := BattleUnit.build(id, side)
	u.uid = state.next_uid
	state.next_uid += 1
	u.pos = pos
	state.units.append(u)
	return u

func _ready() -> void:
	I18n.set_locale("zh_TW", false)
	var bg := ColorRect.new()
	bg.color = Color("0b1220")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var stage: Dictionary = GameData.STAGES[1]
	var state := BattleState.new()
	state.setup(stage, [])
	_leaf(state, "tiger", "player", Vector2i(0, 3))
	_leaf(state, "wolf", "player", Vector2i(0, 5))
	_leaf(state, "eagle", "player", Vector2i(1, 4))
	_leaf(state, "hyena", "enemy", Vector2i(9, 2))
	_leaf(state, "scorpion", "enemy", Vector2i(10, 3))
	_leaf(state, "bear", "enemy", Vector2i(11, 4))
	_leaf(state, "hyena", "enemy", Vector2i(10, 6))
	var view := BattleView.new()
	add_child(view)
	view.set_tile_size(80.0)
	view.set_state(state)
	view.position = Vector2(40, 40)
	view.size = Vector2(960, 720)
	for k in range(30):
		await get_tree().process_frame
	var draws := 0.0
	var prims := 0.0
	var proc := 0.0
	var n := 120
	var t0 := Time.get_ticks_usec()
	for k in range(n):
		await RenderingServer.frame_post_draw
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		proc += Performance.get_monitor(Performance.TIME_PROCESS)
	var wall_ms := float(Time.get_ticks_usec() - t0) / 1000.0 / float(n)
	print("[perf] draw_calls/frame=", draws / n, " primitives/frame=", prims / n,
		" process_ms=", proc / n * 1000.0, " wall_ms/frame=", wall_ms)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/cap_perf_terrain.png")
	print("[perf] screenshot saved")
	get_tree().quit()
