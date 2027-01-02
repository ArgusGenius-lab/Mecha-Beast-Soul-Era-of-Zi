extends Node
## Manga-page captures (Chen 2027-01-02): typewriter mid-typing, auto
## advance after the read rest (no tap), tap-to-complete, page turn,
## stage-10 climax. Arg: locale.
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
	await _wait(0.55)
	print("IDX typing ", dlg.index, " visible ", dlg._manga._bubble_body.visible_characters, "/", dlg._manga._full_text.length())
	await _shot("prologue_typing", locale)
	# No taps: typing finishes, read rest expires, page auto-advances.
	await _wait(3.2)
	print("IDX after auto ", dlg.index)
	await _shot("prologue_auto_next", locale)
	dlg._advance() # tap while typing: complete the line
	await _wait(0.25)
	print("IDX tap complete ", dlg.index, " typing ", dlg._manga.is_typing())
	await _shot("prologue_tap_complete", locale)
	dlg._advance() # tap during rest: next panel now
	dlg._advance() # complete that line
	dlg._advance() # next panel (last of page 1)
	dlg._advance() # complete
	await _wait(0.7)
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
