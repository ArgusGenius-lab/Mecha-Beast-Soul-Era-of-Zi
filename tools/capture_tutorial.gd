extends Node
## Beginner guide capture (Chen 2026-12-29): stage 1 strong guide,
## select step with the basics line. Locale from user arg (zh_TW/en).
## Saves /tmp/cap_tutorial_<locale>.png.

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var args := OS.get_cmdline_user_args()
	var locale := str(args[0]) if not args.is_empty() else "zh_TW"
	SaveStore.set_tutorial_hints_enabled(true)
	SaveStore.set_tutorial_completed(false)
	I18n.set_locale(locale, false)
	var campaign := Campaign.new()
	campaign.new_game()
	var battle := BattleScreen.new()
	battle.setup(campaign, 0)
	add_child(battle)
	for i in 8:
		await get_tree().process_frame
	if battle._story_dialogue != null:
		battle._story_dialogue.queue_free()
		battle._story_dialogue = null
	battle.busy = false
	battle._close_overlay()
	battle._refresh_all()
	for u in battle.state.units:
		print("UNIT ", u.base_id, " ", u.side, " ", u.pos, " hp=", u.hp)
	print("DEST ", battle.state.tutorial_dest, " REACH ", battle.state.reachable(battle.state.get_unit(battle.state.tutorial_guided_uid)).keys())
	print("TUTORIAL STEP ", battle._tutorial_step, " GUIDE ", battle._guide_label.text)
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_tutorial_%s.png" % locale)
	print("TUTORIAL CAPTURE DONE")
	get_tree().quit()
