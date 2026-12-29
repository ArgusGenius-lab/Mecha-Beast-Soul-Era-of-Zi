class_name TitleScreen
extends Control
## Title menu: new campaign / continue / open-source licenses.

signal new_campaign
signal continue_campaign
signal open_licenses
signal language_changed
const TITLE_SPARK_SEED: Array[int] = [225, 100, 137, 21, 231, 189, 91, 145, 191, 63, 227, 238, 92]

var has_save := false
var _confirm: Control = null
var _fullscreen_button: Button = null
var _fullscreen_notice: Label = null

func _ready() -> void:
	UiKit.full(self)
	has_save = SaveStore.has_campaign()
	var bg := TextureRect.new()
	bg.texture = UiKit.tex("res://assets/ui/bg_title.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(bg)
	add_child(bg)
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.06, 0.12, 0.45)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(shade)
	add_child(shade)
	var compact := UiKit.ui_scale() > 1.0
	# Audio switches at the top-left (Chen 2026-12-22), clear of the
	# shared fullscreen/back/language slots on the right.
	var audio_h := 80.0 if compact else 52.0
	var bgm_toggle := UiKit.audio_toggle_button("bgm", Vector2(168, audio_h))
	UiKit.at(bgm_toggle, 16, 6, 168, audio_h)
	add_child(bgm_toggle)
	var sfx_toggle := UiKit.audio_toggle_button("attack_sfx", Vector2(204, audio_h))
	UiKit.at(sfx_toggle, 192, 6, 204, audio_h)
	add_child(sfx_toggle)
	var tutorial_toggle := UiKit.tutorial_toggle_button(Vector2(204, audio_h))
	UiKit.at(tutorial_toggle, 404, 6, 204, audio_h)
	add_child(tutorial_toggle)
	var language := UiKit.header_button(I18n.locale_label(), "language")
	UiKit.touch_button(language)
	var lang_rect := UiKit.header_slot_rect("language")
	UiKit.at(language, lang_rect.position.x, lang_rect.position.y, lang_rect.size.x, lang_rect.size.y)
	UiKit.connect_header(language, "language", func() -> void:
		I18n.cycle_locale()
		language.text = I18n.locale_label()
		language_changed.emit())
	add_child(language)
	_fullscreen_button = UiKit.header_button(UiKit.fullscreen_label(), "fullscreen")
	UiKit.touch_button(_fullscreen_button)
	if UiKit.is_standalone():
		_fullscreen_button.modulate.a = 0.0
		_fullscreen_button.disabled = true
		_fullscreen_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fs_rect := UiKit.header_slot_rect("fullscreen")
	UiKit.at(_fullscreen_button, fs_rect.position.x, fs_rect.position.y, fs_rect.size.x, fs_rect.size.y)
	UiKit.connect_header(_fullscreen_button, "fullscreen", _toggle_fullscreen)
	add_child(_fullscreen_button)
	_fullscreen_notice = UiKit.wrap_label(UiKit.T(UiKit.fullscreen_notice_key()), 15, UiKit.ORANGE_HI)
	UiKit.at(_fullscreen_notice, 640, 92 if compact else 68, 616, 60)
	_fullscreen_notice.visible = false
	add_child(_fullscreen_notice)
	var emblem := UiKit.icon_rect(UiKit.tex("res://assets/ui/emblem_fuse.png"), Vector2(112, 112))
	UiKit.at(emblem, 584, 96, 112, 112)
	add_child(emblem)
	# All locales start at the zh_TW title size (88); long titles shrink
	# only as far as needed to stay inside the 1200px centered box, so
	# English/Korean read as large as Traditional Chinese (Chen
	# 2026-12-22) without ever overflowing the screen, even when the
	# small-phone ui_scale bump is active.
	var title_text := UiKit.T("鋼鐵獸魂：Zi紀元")
	var title := UiKit.label(title_text, 88, Color.WHITE)
	var title_font := title.get_theme_font("font")
	var title_size := 88
	while title_size > 40 and title_font.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.scaled_size(title_size)).x > 1140.0:
		title_size -= 2
	title.add_theme_font_size_override("font_size", UiKit.scaled_size(title_size))
	title.clip_text = false
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.add_theme_color_override("font_outline_color", Color("c85a10"))
	title.add_theme_constant_override("outline_size", 14)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiKit.at(title, 40, 200, 1200, 130)
	add_child(title)
	var sub := UiKit.label(UiKit.T("獸型機甲 - 合成 - 合體 戰棋"), 24, UiKit.CYAN)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.at(sub, 240, 330, 800, 36)
	add_child(sub)
	var menu := VBoxContainer.new()
	menu.alignment = BoxContainer.ALIGNMENT_CENTER
	menu.add_theme_constant_override("separation", 12)
	UiKit.at(menu, 500, 400, 280, 260)
	add_child(menu)
	if has_save:
		var cont := UiKit.button(UiKit.T("繼續戰役"), "primary", Vector2(0, 54), 24)
		cont.pressed.connect(func() -> void: continue_campaign.emit())
		menu.add_child(cont)
		var fresh := UiKit.button(UiKit.T("重新開始"), "normal", Vector2(0, 46), 20)
		fresh.pressed.connect(_ask_new)
		menu.add_child(fresh)
	else:
		var start := UiKit.button(UiKit.T("開始戰役"), "primary", Vector2(0, 54), 24)
		start.pressed.connect(func() -> void: new_campaign.emit())
		menu.add_child(start)
	var lic := UiKit.button(UiKit.T("開放原始碼授權"), "ghost", Vector2(0, 38), 16)
	lic.pressed.connect(func() -> void: open_licenses.emit())
	menu.add_child(lic)
	var copyright := UiKit.label(UiKit.T("ui.copyright") + "  v" + str(ProjectSettings.get_setting("application/config/version", "1.0.0")), 12, UiKit.DIM)
	copyright.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.at(copyright, 140, 648, 1000, 22)
	add_child(copyright)
	var hint := UiKit.label(UiKit.T("單機遊戲 - 滑鼠操作 - 進度自動儲存於本機"), 14, UiKit.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.at(hint, 240, 680, 800, 24)
	add_child(hint)

func _process(_delta: float) -> void:
	# Keep the toggle in sync when the player exits fullscreen with Esc.
	if is_instance_valid(_fullscreen_button):
		var label := UiKit.fullscreen_label()
		if _fullscreen_button.text != label:
			_fullscreen_button.text = label

func _toggle_fullscreen() -> void:
	var want := not UiKit.is_fullscreen()
	if want and not UiKit.fullscreen_supported():
		# e.g. iPhone Safari: explain immediately instead of doing nothing.
		_fullscreen_notice.text = UiKit.T(UiKit.fullscreen_notice_key())
		_fullscreen_notice.visible = true
		return
	UiKit.set_fullscreen(want)
	_fullscreen_notice.visible = false
	await get_tree().create_timer(0.5).timeout
	if is_instance_valid(_fullscreen_button):
		_fullscreen_button.text = UiKit.fullscreen_label()
	if want and not UiKit.is_fullscreen() and is_instance_valid(_fullscreen_notice):
		_fullscreen_notice.visible = true

func _ask_new() -> void:
	if _confirm != null:
		return
	_confirm = Control.new()
	UiKit.full(_confirm)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	UiKit.full(dim)
	_confirm.add_child(dim)
	var p := UiKit.panel(UiKit.PANEL, UiKit.ORANGE, 10)
	UiKit.at(p, 440, 240, 400, 220)
	_confirm.add_child(p)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	v.add_child(UiKit.label(UiKit.T("重新開始?"), 24, UiKit.ORANGE_HI))
	v.add_child(UiKit.wrap_label(UiKit.T("目前的戰役進度、機體與裝備都會被清除，無法復原。"), 15, UiKit.TEXT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var no := UiKit.button(UiKit.T("取消"), "ghost", Vector2(150, 42))
	no.pressed.connect(_close_confirm)
	row.add_child(no)
	var yes := UiKit.button(UiKit.T("確定重來"), "danger", Vector2(150, 42))
	yes.pressed.connect(func() -> void:
		_close_confirm()
		new_campaign.emit())
	row.add_child(yes)
	add_child(_confirm)

func _close_confirm() -> void:
	if _confirm != null:
		_confirm.queue_free()
		_confirm = null

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and event.is_action("ui_cancel") and _confirm != null:
		_close_confirm()
		get_viewport().set_input_as_handled()
