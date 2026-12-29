extends Node
## Stage-2 fusion guide + enemy codex detail capture (Chen 2026-12-29).
## Locale from user arg (zh_TW/en). Saves /tmp/cap_fusion_<locale>.png
## and /tmp/cap_enemy_detail_<locale>.png.

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var args := OS.get_cmdline_user_args()
	var locale := str(args[0]) if not args.is_empty() else "zh_TW"
	SaveStore.set_tutorial_hints_enabled(true)
	SaveStore.set_fusion_tutorial_completed(false)
	I18n.set_locale(locale, false)
	var campaign := Campaign.new()
	campaign.new_game()
	campaign.cleared["s1"] = {"turns": 5, "rank": "A", "score": 70}
	var battle := BattleScreen.new()
	battle.setup(campaign, 1)
	add_child(battle)
	for i in 8:
		await get_tree().process_frame
	if battle._story_dialogue != null:
		battle._story_dialogue.queue_free()
		battle._story_dialogue = null
	battle.busy = false
	battle._close_overlay()
	# Advance to the fuse-rules confirm step (time limit + moved/unmoved).
	var guided: BattleUnit = battle.state.get_unit(battle.state.tutorial_guided_uid)
	battle.click_tile(guided.pos)
	battle._refresh_all()
	print("FUSION STEP ", battle._tutorial_step, " GUIDE ", battle._guide_label.text)
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_fusion_%s.png" % locale)
	battle.queue_free()
	for i in 4:
		await get_tree().process_frame
	# Enemy codex: boss detail page.
	campaign.codex_enemies["boss_swordsman"] = true
	campaign.codex_enemies["hyena+scorpion"] = true
	var camp := CampScreen.new()
	camp.setup(campaign)
	add_child(camp)
	for i in 8:
		await get_tree().process_frame
	camp.tab = "圖鑑"
	camp.codex_page = "敵軍檔案"
	camp.codex_detail_key = "enemy:boss_swordsman"
	camp._refresh()
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_enemy_detail_%s.png" % locale)
	print("FUSION CAPTURE DONE")
	get_tree().quit()
