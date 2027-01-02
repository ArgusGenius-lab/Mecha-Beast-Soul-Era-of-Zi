extends Node
## Seal-chapter captures (Chen 2027-01-02): prologue comic, stage-1
## dialogue-skip routing, stage-10 camp chapter, chapter-4 result.
## Arg: locale. Saves /tmp/cap_seal_<scene>_<locale>.png.

func _shot(name: String, locale: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_seal_%s_%s.png" % [name, locale])
	print("CAP ", name, " ", locale)

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var args := OS.get_cmdline_user_args()
	var locale := str(args[0]) if not args.is_empty() else "zh_TW"
	I18n.set_locale(locale, false)
	SaveStore.set_tutorial_hints_enabled(true)
	SaveStore.set_tutorial_completed(false)
	var campaign := Campaign.new()
	campaign.new_game()
	# Prologue comic panel.
	var dlg := StoryDialogue.new()
	dlg.setup(StoryDialogue.load_lines(0, "start").slice(0, 7), true, "story")
	add_child(dlg)
	for i in 90:
		await get_tree().process_frame
	await _shot("prologue", locale)
	dlg.queue_free()
	await get_tree().process_frame
	# Stage 1 battle: tutorial on -> skip-dialogue routing.
	var battle := BattleScreen.new()
	battle.setup(campaign, 0)
	add_child(battle)
	await _shot("s1_skip", locale)
	print("S1 SKIP MODE ", battle._skip_mode())
	battle.queue_free()
	await get_tree().process_frame
	# Camp stage 10 chapter 2.
	for id: String in GameData.PLAYER_ORDER:
		if not campaign.roster.has(id):
			campaign.roster[id] = {"equip": {}, "soul": ""}
	campaign.unlocked = 9
	campaign.seal_chapter = 1
	var camp := CampScreen.new()
	camp.setup(campaign)
	camp.open_tab("出擊")
	add_child(camp)
	await _shot("camp_s10", locale)
	camp.queue_free()
	await get_tree().process_frame
	# Chapter 4 result with seal complete + CAS.
	var data := {"turns": 9, "stats": {"kills": 6, "losses": 0, "fusions": 2, "combos": 1, "reactions": 1},
		"reward": {"rank": "S", "first": false, "gained": [["cas_falcon_wing", 1], ["cas_twin_cannon", 1], ["cas_shadow_cloak", 1]],
			"seal": {"chapter_cleared": 4, "progress": 3, "done": true, "cas_unlocked": GameData.SEAL_CAS_UNLOCKS},
			"eval": {"score": 92, "speed": 30, "survival": 30, "technique": 20, "objective": 12, "par": 12}}}
	var result := ResultScreen.new()
	result.setup(campaign, 9, "victory", data)
	add_child(result)
	await _shot("result_ch4", locale)
	print("SEAL CAPTURE DONE")
	get_tree().quit()
