extends Node
## Aim preview tag capture (Chen 2026-12-26): tiger aims flame_claw at a
## hyena standing in a water zone -> the steam reaction tag must show
## above the target. Saves /tmp/cap_preview_label.png.

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	I18n.set_locale("zh_TW", false)
	var campaign := Campaign.new()
	campaign.new_game()
	var battle := BattleScreen.new()
	battle.setup(campaign, 1)
	add_child(battle)
	for i in 8:
		await get_tree().process_frame
	var tiger: BattleUnit = null
	var hyena: BattleUnit = null
	for u: BattleUnit in battle.state.units:
		if u.base_id == "tiger":
			tiger = u
		if u.side == "enemy" and hyena == null:
			hyena = u
	hyena.pos = tiger.pos + Vector2i(1, 0)
	battle.state.place_zone(hyena.pos, "water", 0, 2, tiger)
	tiger.status["resonance"] = 3
	battle.selected = tiger
	battle.mode = "skill_target"
	battle.pending = {"skill": "flame_claw", "aim_uid": hyena.uid}
	battle.hover_tile = hyena.pos
	battle._refresh_marks()
	print("PREVIEW LABELS ", battle.view.preview_labels)
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_preview_label.png")
	print("PREVIEW CAPTURE DONE")
	get_tree().quit()
