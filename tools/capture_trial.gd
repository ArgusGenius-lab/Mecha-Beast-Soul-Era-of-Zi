extends Node
## Trial Tower captures: region 1 matrix (line complete) per locale.
func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var args := OS.get_cmdline_user_args()
	var locale := str(args[0]) if not args.is_empty() else "zh_TW"
	I18n.set_locale(locale, false)
	var campaign := Campaign.new()
	campaign.new_game()
	campaign.seal_chapter = 4
	campaign.complete_trial_node(0, 0)
	campaign.complete_trial_node(0, 1)
	campaign.complete_trial_node(0, 2)
	var screen := TrialTowerScreen.new()
	screen.setup(campaign, 0)
	add_child(screen)
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_trial_%s.png" % locale)
	print("CAP trial ", locale)
	get_tree().quit()
