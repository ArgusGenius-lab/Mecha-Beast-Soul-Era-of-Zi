class_name CommandCenter
extends Control
## Campaign hub: routes the player to existing systems and reserves future modes.

signal open_campaign
signal open_loadout
signal open_forge
signal open_ai_challenge
signal open_pvp
signal to_title
signal language_changed

var campaign: Campaign
var panel_mode := "home"
var _content: Control
var _title: Label
var _resource_label: Label
var _language_button: Button
var _fullscreen_button: Button
var _fullscreen_notice: Label
var _sub_label: Label
var _back_button: Button
var _locale_refresh_pending := false
var _locale_dirty := false

func setup(c: Campaign, mode: String = "home") -> void:
	campaign = c
	panel_mode = mode

func _ready() -> void:
	UiKit.full(self)
	var bg := TextureRect.new()
	bg.texture = UiKit.tex("res://assets/ui/bg_camp.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(bg)
	add_child(bg)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.04, 0.08, 0.42)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(shade)
	add_child(shade)

	var compact_head := UiKit.ui_scale() > 1.0
	var head := UiKit.header_panel(Color("0b1424"))
	UiKit.at(head, 0, 0, 1280, 92 if compact_head else 64)
	add_child(head)
	# Compact header on small-height phones (ui_scale > 1): the fixed
	# 1280-wide header cannot fit title + subtitle + long English resource
	# line + 3 buttons at enlarged fonts, which squeezed/clipped text in
	# Chen's iPhone screenshot. Drop the subtitle, shrink title/resource
	# fonts and button widths so nothing is compressed or cut off.
	var compact := UiKit.ui_scale() > 1.0
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", UiKit.header_separation())
	head.add_child(hr)
	_title = UiKit.label(UiKit.T("指揮中心 - Zi基地"), 18 if compact else 25, UiKit.ORANGE_HI)
	_title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_title.clip_text = true
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.custom_minimum_size.x = 280 if compact else 240
	hr.add_child(_title)
	_sub_label = UiKit.label(UiKit.T("鋼鐵獸魂：Zi紀元"), 13, UiKit.MUTED)
	_sub_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_sub_label.clip_text = true
	_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_sub_label.custom_minimum_size.x = 120
	_sub_label.visible = not compact
	hr.add_child(_sub_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hr.add_child(spacer)
	_resource_label = UiKit.label(_resource_line(), 11 if compact else 14, UiKit.TEXT)
	_resource_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_resource_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_resource_label.clip_text = true
	_resource_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_resource_label.custom_minimum_size.x = 340 if compact else 320
	hr.add_child(_resource_label)
	_fullscreen_button = UiKit.header_button(UiKit.fullscreen_label(), "fullscreen")
	UiKit.touch_button(_fullscreen_button)
	if UiKit.is_standalone():
		# Keep the slot reserved so back/language never shift position.
		_fullscreen_button.modulate.a = 0.0
		_fullscreen_button.disabled = true
		_fullscreen_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.connect_header(_fullscreen_button, "fullscreen", _toggle_fullscreen)
	hr.add_child(_fullscreen_button)
	_back_button = UiKit.header_button(UiKit.T("返回標題"), "back")
	UiKit.touch_button(_back_button)
	UiKit.connect_header(_back_button, "back", func() -> void:
		campaign.save()
		to_title.emit())
	hr.add_child(_back_button)
	_language_button = UiKit.header_button(I18n.locale_label(), "language")
	UiKit.touch_button(_language_button)
	UiKit.connect_header(_language_button, "language", func() -> void:
		I18n.cycle_locale())
	I18n.locale_changed.connect(_on_locale_changed)
	hr.add_child(_language_button)

	_content = Control.new()
	# 32px safe margin both sides, aligned with the header language box
	# right edge (1248) so nothing reads clipped on desktop (2026-12-26).
	UiKit.at(_content, 32, 104 if compact else 84, 1216, 592 if compact else 612)
	add_child(_content)
	_fullscreen_notice = UiKit.wrap_label(UiKit.T(UiKit.fullscreen_notice_key()), 15, UiKit.ORANGE_HI)
	UiKit.at(_fullscreen_notice, 640, 92 if compact else 68, 616, 60)
	_fullscreen_notice.visible = false
	add_child(_fullscreen_notice)
	_refresh()

func _toggle_fullscreen() -> void:
	var want := not UiKit.is_fullscreen()
	if want and not UiKit.fullscreen_supported():
		_fullscreen_notice.text = UiKit.T(UiKit.fullscreen_notice_key())
		_fullscreen_notice.visible = true
		return
	UiKit.set_fullscreen(want)
	_fullscreen_notice.visible = false
	await get_tree().create_timer(0.5).timeout
	if want and not UiKit.is_fullscreen() and is_instance_valid(_fullscreen_notice):
		_fullscreen_notice.text = UiKit.T(UiKit.fullscreen_notice_key())
		_fullscreen_notice.visible = true

func _process(_delta: float) -> void:
	if is_instance_valid(_fullscreen_button):
		var label := UiKit.fullscreen_label()
		if _fullscreen_button.text != label:
			_fullscreen_button.text = label

func _on_locale_changed(_locale: String) -> void:
	if is_instance_valid(_language_button):
		_language_button.text = I18n.locale_label()
	if is_instance_valid(_resource_label):
		_resource_label.text = _resource_line()
	if is_instance_valid(_sub_label):
		_sub_label.text = UiKit.T("鋼鐵獸魂：Zi紀元")
	if is_instance_valid(_back_button):
		_back_button.text = UiKit.T("返回標題")
	if is_instance_valid(_fullscreen_button):
		_fullscreen_button.text = UiKit.fullscreen_label()
	_fit_header()
	_locale_dirty = true
	if not is_inside_tree():
		return
	if _locale_refresh_pending:
		return
	_locale_refresh_pending = true
	_refresh_locale_content.call_deferred()

func _refresh_locale_content() -> void:
	_locale_refresh_pending = false
	if is_inside_tree() and _locale_dirty:
		_refresh()

func _resource_line() -> String:
	var parts: Array[String] = []
	for id: String in ["alloy", "crystal", "cell", "shard"]:
		parts.append("%s %d" % [GameData.item_name(id), campaign.count(id)])
	return UiKit.T("ui.resources", {"items": "　".join(PackedStringArray(parts))})

## Long localizations (English title/subtitle/resource line, Japanese
## resource line) overflowed their fixed header slots and clipped.
## Shrink each header label to fit its slot instead of cutting text off.
func _fit_header() -> void:
	var compact := UiKit.ui_scale() > 1.0
	if is_instance_valid(_title):
		UiKit.fit_label_width(_title, 18 if compact else 25, _title.custom_minimum_size.x)
	if is_instance_valid(_sub_label):
		UiKit.fit_label_width(_sub_label, 13, _sub_label.custom_minimum_size.x)
	if is_instance_valid(_resource_label):
		UiKit.fit_label_width(_resource_label, 11 if compact else 14, _resource_label.custom_minimum_size.x)

func _refresh() -> void:
	_locale_dirty = false
	UiKit.clear(_content)
	if panel_mode == "home":
		_title.text = UiKit.T("指揮中心 - Zi基地")
		_build_home()
	elif panel_mode == "ai":
		_title.text = UiKit.T("指揮中心 - AI 試煉塔")
		if campaign.trial_tower_open():
			_build_reserved(UiKit.T("AI 試煉塔"), UiKit.T("trial.title"), UiKit.T("trial.matrix_help"), UiKit.GOLD)
		else:
			_build_reserved(UiKit.T("AI 試煉塔"), UiKit.T("ui.trial_tower_locked"), UiKit.T("ui.trial_tower_locked"), UiKit.CYAN)
	else:
		_title.text = UiKit.T("指揮中心 - 線上 PVP")
		_build_reserved(UiKit.T("線上 PVP 對戰"), UiKit.T("房間、配對與賽季系統預留入口"), UiKit.T("線上連線功能尚未開放。目前遊戲仍是單機本地存檔，不會在此假裝建立連線或配對。未來可接入房間、配對、重播與賽季服務。"), UiKit.ORANGE_HI)
	_fit_header()

func _card(title: String, desc: String, style: String, icon_text: String, callback: Callable) -> Control:
	var b := Button.new()
	# GridContainer needs a real horizontal minimum; without it, a zero-width
	# button can collapse to its content and make the mode cards unreadable.
	b.custom_minimum_size = Vector2(380, 118)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	UiKit.style_button(b, style)
	b.pressed.connect(callback)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 5)
	UiKit.full(col)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(col)
	var icon := UiKit.label(icon_text, 30, UiKit.GOLD)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(icon)
	var lab := UiKit.label(title, 22, UiKit.TEXT)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(lab)
	var detail := UiKit.wrap_label(desc, 13, UiKit.MUTED)
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(detail)
	return b

func _build_home() -> void:
	var intro := UiKit.panel(Color(0.05, 0.09, 0.16, 0.94), UiKit.GOLD, 10)
	UiKit.at(intro, 0, 0, 840, 124)
	_content.add_child(intro)
	var iv := VBoxContainer.new()
	iv.alignment = BoxContainer.ALIGNMENT_CENTER
	iv.add_theme_constant_override("separation", 4)
	intro.add_child(iv)
	var compact_intro := UiKit.ui_scale() > 1.0
	iv.add_child(UiKit.label(UiKit.T("歡迎回到 Zi 基地，指揮官。"), 20 if compact_intro else 25, UiKit.GOLD))
	iv.add_child(UiKit.wrap_label(UiKit.T("在這裡管理獸魂機體、準備戰役，並探索未來的對戰模式。所有入口都會保留清楚的功能邊界，現階段的線上內容不會被誤標為已完成。"), 12 if compact_intro else 15, UiKit.TEXT))
	if not compact_intro:
		iv.add_child(UiKit.label(UiKit.T("ui.campaign_progress", {"unlocked": campaign.unlocked + 1, "total": GameData.stage_count(), "cleared": campaign.cleared.size(), "roster": campaign.roster.size()}), 14, UiKit.CYAN))

	var bgm_toggle := UiKit.audio_toggle_button("bgm", Vector2(368, 44))
	UiKit.at(bgm_toggle, 848, 0, 368, 44)
	_content.add_child(bgm_toggle)
	var sfx_toggle := UiKit.audio_toggle_button("attack_sfx", Vector2(368, 44))
	UiKit.at(sfx_toggle, 848, 52, 368, 44)
	_content.add_child(sfx_toggle)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	UiKit.at(grid, 0, 132, 1216, 362)
	_content.add_child(grid)
	grid.add_child(_card(UiKit.T("戰役出擊"), UiKit.T("進入既有的關卡選擇、編成與戰鬥流程。"), "primary", UiKit.T("ui.card_icon.campaign"), func() -> void: open_campaign.emit()))
	grid.add_child(_card(UiKit.T("編制 / 倉庫"), UiKit.T("調整出擊機體、裝備與魂石，查看目前資源。"), "normal", UiKit.T("ui.card_icon.loadout"), func() -> void: open_loadout.emit()))
	grid.add_child(_card(UiKit.T("合成爐"), UiKit.T("把素材、裝備與魂石合成更高階的戰力。"), "normal", UiKit.T("ui.card_icon.forge"), func() -> void: open_forge.emit()))
	grid.add_child(_card(UiKit.T("AI 試煉塔") if campaign.trial_tower_open() else UiKit.T("AI 試煉塔 (預留)"), UiKit.T("trial.matrix_help") if campaign.trial_tower_open() else UiKit.T("ui.trial_tower_locked"), "primary" if campaign.trial_tower_open() else "normal", "AI", func() -> void: open_ai_challenge.emit()))
	grid.add_child(_card(UiKit.T("線上 PVP (尚未開放)"), UiKit.T("房間、配對與賽季功能尚未開放。"), "ghost", "PVP", func() -> void: open_pvp.emit()))
	grid.add_child(_card(UiKit.T("圖鑑與合體研究"), UiKit.T("在戰役準備中查看合體、反應與地形知識。"), "normal", UiKit.T("ui.card_icon.research"), func() -> void: open_campaign.emit()))

	var note := UiKit.panel(Color(0.04, 0.07, 0.12, 0.92), UiKit.BORDER, 8)
	UiKit.at(note, 0, 506, 1216, 92)
	_content.add_child(note)
	var nv := VBoxContainer.new()
	nv.alignment = BoxContainer.ALIGNMENT_CENTER
	nv.add_theme_constant_override("separation", 4)
	note.add_child(nv)
	nv.add_child(UiKit.label(UiKit.T("指揮中心藍圖"), 17, UiKit.CYAN))
	nv.add_child(UiKit.wrap_label(UiKit.T("目前可用：戰役、編成、合成爐、圖鑑與關卡獎勵。未來可擴充：AI 試煉塔、每日 / 特殊關卡、道具商店、PVP 房間與賽季；這些入口目前只呈現規劃狀態，不會建立虛假的網路連線。"), 14, UiKit.MUTED))

func _build_reserved(name: String, subtitle: String, desc: String, accent: Color) -> void:
	var bgm_toggle := UiKit.audio_toggle_button("bgm", Vector2(156, 52))
	UiKit.at(bgm_toggle, 0, 0, 156, 52)
	_content.add_child(bgm_toggle)
	var sfx_toggle := UiKit.audio_toggle_button("attack_sfx", Vector2(156, 52))
	UiKit.at(sfx_toggle, 0, 60, 156, 52)
	_content.add_child(sfx_toggle)
	var p := UiKit.panel(Color(0.05, 0.09, 0.16, 0.96), accent, 12)
	UiKit.at(p, 180, 70, 872, 400)
	_content.add_child(p)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var mark := UiKit.label(UiKit.T("尚未開放"), 34, accent)
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(mark)
	var h := UiKit.label(name, 28, UiKit.TEXT)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	var st := UiKit.label(subtitle, 17, UiKit.CYAN)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(st)
	var body := UiKit.wrap_label(desc, 16, UiKit.MUTED)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(body)
	var back := UiKit.button(UiKit.T("返回指揮中心"), "primary", Vector2(0, 52), 20)
	back.pressed.connect(func() -> void:
		panel_mode = "home"
		_refresh())
	v.add_child(back)
