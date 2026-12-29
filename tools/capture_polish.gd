extends Node
## Capture for the 2026-12-29 polish batch: HUD chamfer, ambience,
## dashed ranges, speed button, supply stations, CAS icons.

func _shot(name_: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_polish_%s.png" % name_)

func _ready() -> void:
	SaveStore.set_tutorial_hints_enabled(false)
	var packed := load("res://scenes/main.tscn") as PackedScene
	var main: Node = packed.instantiate()
	add_child(main)
	await get_tree().process_frame
	I18n.set_locale("zh_TW", false)
	main.call("show_title")
	await _shot("1_title_zh")
	main.call("start_new_campaign")
	await _shot("2_command_zh")
	I18n.set_locale("en", false)
	main.call("show_command_center")
	await _shot("3_command_en")
	I18n.set_locale("zh_TW", false)
	var camp: Variant = main.get("campaign")
	for i in range(10):
		camp.cleared["s%d" % (i + 1)] = {"rank": "A", "score": 70}
		camp.clear_counts["s%d" % (i + 1)] = 1
	camp.clear_counts["s8"] = 11  # first + 10 replays = alert Lv.4
	camp.unlocked = 9
	for ri in range(10):
		camp.ensure_recruit(ri)
	camp.squad = ["tiger", "wolf", "eagle", "turtle", "rhino", "fox"]
	main.call("start_battle", 7)
	await get_tree().create_timer(1.2).timeout
	var bs: Node = main.get("current_screen")
	var dlg: Variant = bs.get("_story_dialogue")
	if dlg != null:
		dlg.hide()
	bs.call("_close_overlay")
	bs.set("busy", false)
	await get_tree().create_timer(0.4).timeout
	await _shot("4_battle_s8_alert4")
	var st: Variant = bs.get("state")
	for u: Variant in st.units:
		if u.side == "player":
			bs.call("select_unit", u)
			break
	await get_tree().create_timer(0.4).timeout
	await _shot("5_battle_move_range")
	for u2: Variant in st.units:
		if u2.side == "enemy" and not u2.structure:
			bs.call("select_unit", u2)
			break
	await get_tree().create_timer(0.4).timeout
	await _shot("6_battle_enemy_range")
	# CAS icon sheet
	var sheet := PanelContainer.new()
	sheet.add_theme_stylebox_override("panel", UiKit.box(UiKit.PANEL, UiKit.BORDER, 8))
	sheet.position = Vector2(240, 180)
	sheet.size = Vector2(800, 360)
	var row := HBoxContainer.new()
	sheet.add_child(row)
	for cid: String in ["cas_falcon_wing", "cas_twin_cannon", "cas_shadow_cloak", "cas_particle_cannon", "cas_titan_launcher", "cas_nano_matrix"]:
		var col := VBoxContainer.new()
		col.add_child(UiKit.icon_rect(UiKit.cas_icon_tex(cid), Vector2(120, 120)))
		col.add_child(UiKit.label(GameData.item_name(cid), 13))
		row.add_child(col)
	main.add_child(sheet)
	await _shot("7_cas_icons")
	get_tree().quit()
