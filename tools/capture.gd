extends Node
## Native capture helper (run with a real renderer): saves screenshots to /tmp/cap_*.png

func _shot(name_: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/cap_%s.png" % name_)

func _ready() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	var main: Node = packed.instantiate()
	add_child(main)
	await get_tree().process_frame
	await _shot("1_title")
	main.call("start_new_campaign")
	var camp: Variant = main.get("campaign")
	camp.add_item("shard", 2)
	camp.add_item("cell", 2)
	camp.add_item("claw", 1)
	camp.add_item("plate", 1)
	camp.add_item("dragon_soul", 1)
	await get_tree().process_frame
	var s: Node = main.get("current_screen")
	await _shot("2_camp_squad")
	s.call("_switch", "合成爐")
	s.set("forge_a", "alloy")
	s.set("forge_b", "crystal")
	s.call("_refresh")
	await _shot("3_forge")
	s.call("_switch", "圖鑑")
	await _shot("4_codex")
	s.call("_switch", "出擊")
	await _shot("5_sortie")
	main.call("start_battle", 0)
	await get_tree().create_timer(1.0).timeout
	var bs: Node = main.get("current_screen")
	await _shot("6_battle_brief")
	var st: Variant = bs.get("state")
	for u: Variant in st.units:
		if u.side == "player":
			bs.call("select_unit", u)
			break
	await get_tree().create_timer(0.5).timeout
	await _shot("7_battle_select")
	get_tree().quit()
