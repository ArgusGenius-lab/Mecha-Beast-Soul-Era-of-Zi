extends Node
## Tier size comparison capture: Tier1 single / Tier2 pair / Tier3 triple /
## Tier4 quad on one board (run with a real renderer under Xvfb).

func _leaf(state: BattleState, id: String, pos: Vector2i) -> BattleUnit:
	var u := BattleUnit.build(id, "player")
	u.uid = state.next_uid
	state.next_uid += 1
	u.pos = pos
	return u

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
	# Tier1 single
	state.units.append(_leaf(state, "tiger", Vector2i(1, 4)))
	# Tier2 pair fusion (twinfang)
	var a := _leaf(state, "tiger", Vector2i(4, 4))
	var b := _leaf(state, "wolf", Vector2i(4, 5))
	var f2 := state.make_fused([a, b], a, false)
	f2.pos = Vector2i(4, 4)
	state.units.append(f2)
	# Tier3 new apex triple (primordial tyrant)
	var c := _leaf(state, "tiger", Vector2i(7, 3))
	var d := _leaf(state, "rhino", Vector2i(7, 4))
	var e := _leaf(state, "fox", Vector2i(8, 4))
	var f3 := state.make_fused([c, d, e], c, false)
	f3.pos = Vector2i(7, 3)
	state.units.append(f3)
	# Tier4 new apex quad (genesis paladin)
	var g := _leaf(state, "tiger", Vector2i(11, 3))
	var h := _leaf(state, "eagle", Vector2i(11, 4))
	var i := _leaf(state, "rhino", Vector2i(12, 4))
	var j := _leaf(state, "fox", Vector2i(12, 3))
	var f4 := state.make_fused([g, h, i, j], g, false)
	f4.pos = Vector2i(11, 3)
	state.units.append(f4)
	var enemy := BattleUnit.build("bear", "enemy")
	enemy.uid = state.next_uid
	state.next_uid += 1
	enemy.pos = Vector2i(13, 4)
	state.units.append(enemy)
	f4.overdrive_unlocked = true
	var view := BattleView.new()
	add_child(view)
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.set_tile_size(72.0)
	view.set_state(state)
	view.position = Vector2(30, 40)
	for k in range(4):
		await get_tree().process_frame
	# Battlefield shape fx: tyrant beam + genesis holyblade box + ice radius
	view._add_fx({"kind": "shape_fx", "style": "beam", "color": Color("ff2a1a"), "tiles": state.skill_shape_tiles(f3, "primordial_tyrant_cannon", Vector2i(13, 3)), "from": view.center_of(f3.pos), "to": view.center_of(Vector2i(13, 3)), "dur": 10.0})
	view._add_fx({"kind": "shape_fx", "style": "holyblade", "color": Color("ffeeb0"), "tiles": state.skill_shape_tiles(f4, "genesis_paladin_blade", Vector2i(13, 4)), "from": view.center_of(f4.pos), "to": view.center_of(Vector2i(13, 4)), "dur": 10.0})
	for fx_e in view.fx:
		fx_e.t = 5.0
	view.queue_redraw()
	for k in range(4):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_apex_shape.png")
	# Tier4 cut-in at impact frame
	view.fx.clear()
	view._add_fx({"kind": "ult_banner", "text": GameData.skill_name("genesis_final"), "unit": f4.display_name, "color": Color("ffeeb0"), "enemy": false, "attacker": view._portrait_of(f4), "defender": view._portrait_of(enemy), "style": "holyblade", "tier": 4, "dur": 10.0, "block": true})
	for fx_e in view.fx:
		fx_e.t = 6.02
	view.queue_redraw()
	for k in range(4):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_apex_cutin.png")
	print("[capture-apex] saved")
	get_tree().quit()
