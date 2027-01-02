extends Node
## Manga-page captures (Chen 2027-01-02): prologue page mid-glide and
## settled, page turn, stage-10 climax. Arg: locale.
## Saves /tmp/cap_manga_<scene>_<locale>.png.

func _shot(name: String, locale: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/cap_manga_%s_%s.png" % [name, locale])
	print("CAP ", name, " ", locale)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _ready() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var args := OS.get_cmdline_user_args()
	var locale := str(args[0]) if not args.is_empty() else "zh_TW"
	I18n.set_locale(locale, false)
	var dlg := StoryDialogue.new()
	dlg.setup(StoryDialogue.load_lines(0, "start").slice(0, 7), true, "story")
	add_child(dlg)
	await _wait(0.35)
	await _shot("prologue_glide", locale)
	await _wait(0.8)
	await _shot("prologue_p1", locale)
	dlg._advance()
	await _wait(0.35)
	await _shot("prologue_focus2", locale)
	await _wait(0.6)
	dlg._advance()
	dlg._advance()
	await _wait(0.9)
	await _shot("prologue_p1_last", locale)
	dlg._advance() # page turn to panels 5-7
	await _wait(0.3)
	await _shot("prologue_turn", locale)
	await _wait(0.8)
	await _shot("prologue_p2", locale)
	dlg.queue_free()
	await get_tree().process_frame
	# Stage 10 start climax (fox capture) + stage 5 end throne.
	var dlg2 := StoryDialogue.new()
	dlg2.setup(StoryDialogue.load_lines(9, "start"), false, "story")
	add_child(dlg2)
	await _wait(1.1)
	dlg2._advance()
	dlg2._advance()
	await _wait(0.9)
	await _shot("s10_start", locale)
	dlg2.queue_free()
	await get_tree().process_frame
	var dlg3 := StoryDialogue.new()
	dlg3.setup(StoryDialogue.load_lines(4, "end"), false, "story")
	add_child(dlg3)
	await _wait(1.1)
	await _shot("s5_end", locale)
	print("MANGA CAPTURE DONE")
	get_tree().quit()
