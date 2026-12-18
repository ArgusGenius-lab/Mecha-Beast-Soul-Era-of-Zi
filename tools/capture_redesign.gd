extends Node
## One-off capture: redesigned triple ult cut-in + quad fusion page (Xvfb).

func _leaf(state: BattleState, id: String, pos: Vector2i) -> BattleUnit:
	var u := BattleUnit.build(id, "player")
	u.uid = state.next_uid
	state.next_uid += 1
	u.pos = pos
	return u

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("[capture-redesign] saved ", path, " size=", img.get_size())

func _ready() -> void:
	I18n.set_locale("zh_TW", false)
	var bg := ColorRect.new()
	bg.color = Color("0b1220")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var state := BattleState.new()
	var rows: Array = []
	for y in range(9):
		rows.append("...............")
	state.setup({"map": rows, "features": ["combo", "pair", "triple", "quad"], "spawns": [], "enemies": []}, [])
	# redesigned triple: tiger+wolf+eagle = Sabertooth Sky Tiger King
	var a := _leaf(state, "tiger", Vector2i(2, 3))
	var b := _leaf(state, "wolf", Vector2i(2, 4))
	var c := _leaf(state, "eagle", Vector2i(3, 4))
	var f3 := state.make_fused([a, b, c], a, false)
	f3.pos = Vector2i(2, 3)
	state.units.append(f3)
	# redesigned quad: tiger+wolf+eagle+rhino = Zi Four Symbols Paladin
	var d := _leaf(state, "tiger", Vector2i(10, 3))
	var e := _leaf(state, "wolf", Vector2i(10, 4))
	var g := _leaf(state, "eagle", Vector2i(11, 4))
	var h := _leaf(state, "rhino", Vector2i(11, 3))
	var f4 := state.make_fused([d, e, g, h], d, false)
	f4.pos = Vector2i(10, 3)
	state.units.append(f4)
	var enemy := BattleUnit.build("bear", "enemy")
	enemy.uid = state.next_uid
	state.next_uid += 1
	enemy.pos = Vector2i(6, 4)
	state.units.append(enemy)
	print("[capture-redesign] triple=", f3.display_name, " form=", f3.form, " tier=", f3.fusion_tier)
	print("[capture-redesign] quad=", f4.display_name, " form=", f4.form, " tier=", f4.fusion_tier)
	var view := BattleView.new()
	add_child(view)
	view.set_tile_size(80.0)
	view.set_state(state)
	view.position = Vector2(40, 60)
	for k in range(6):
		await get_tree().process_frame
	# 1) triple ultimate cut-in at impact phase (cracks + thick beam)
	view.on_event("skill", {"uid": f3.uid, "from": f3.pos, "to": enemy.pos,
		"element": f3.element, "skill_id": "skysoaring_rend",
		"name": GameData.skill_name("skysoaring_rend"), "unit_name": f3.display_name,
		"side": "player"})
	await get_tree().create_timer(1.25).timeout
	await _shot("/tmp/cap_redesign_triple_ult.png")
	await get_tree().create_timer(1.2).timeout
	# 2) quad fusion full-page cut-in at hold phase
	view.on_event("fuse", {"uid": f4.uid, "pos": f4.pos, "name": f4.display_name,
		"count": 4, "ids": ["tiger", "wolf", "eagle", "rhino"],
		"parts": [{"tex": "u_tiger", "pos": Vector2i(10, 3), "base_id": "tiger", "element": "fire"},
			{"tex": "u_wolf", "pos": Vector2i(10, 4), "base_id": "wolf", "element": "wind"},
			{"tex": "u_eagle", "pos": Vector2i(11, 4), "base_id": "eagle", "element": "thunder"},
			{"tex": "u_rhino", "pos": Vector2i(11, 3), "base_id": "rhino", "element": "earth"}],
		"enemy": false, "fusion_art": f4.fusion_art, "footprint": f4.footprint})
	await get_tree().create_timer(1.35).timeout
	await _shot("/tmp/cap_redesign_quad_fusion.png")
	get_tree().quit()
