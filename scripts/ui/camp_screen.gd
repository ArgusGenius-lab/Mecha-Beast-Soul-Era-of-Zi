class_name CampScreen
extends Control
## Between battles: manage squad and equipment, craft in the forge, read the codex, pick a stage.

signal sortie(stage_index: int)
signal to_title
signal to_command_center

const DragScroll := preload("res://scripts/ui/drag_scroll_container.gd")

const TABS := ["編成", "合成爐", "圖鑑", "出擊"]

var campaign: Campaign
var tab := "編成"
var sel_unit := "tiger"
var sel_slot := "weapon"
var sel_stage := 0
var forge_a := ""
var forge_b := ""
var forge_msg := ""
var forge_msg_color := UiKit.MUTED
var codex_page := "機獸檔案"
var codex_series_filter := ""  # "" = all series; ids come from GameData.SERIES
var codex_detail_key := ""  # fusion key shown in codex detail; "" = list
var deploy_highlight_id := ""  # unit whose starting tile is highlighted

var _content: Control
var _tab_buttons: Dictionary = {}
var _res_box: HBoxContainer
var _header_title: Label
var _back_button: Button
var _language_button: Button
var _bgm_toggle: Button
var _sfx_toggle: Button
var _locale_refresh_pending := false
var _locale_dirty := false

func setup(c: Campaign) -> void:
	campaign = c
	sel_stage = mini(c.unlocked, GameData.stage_count() - 1)
	# Recruit scheduled before the selected stage joins as soon as camp
	# opens on that stage (e.g. fox right after clearing s8), without
	# needing to tap another stage first (Chen 2026-12-21).
	if c.ensure_recruit(sel_stage) != "":
		c.save()
	if not c.roster.has(sel_unit):
		sel_unit = str(c.roster.keys()[0])

func open_tab(name: String) -> void:
	if TABS.has(name):
		tab = name

## Tapping a different stage enters its sortie page with deployment
## reset to 0/limit (Chen 2026-12-22): re-pick from scratch so spawn
## numbers follow the new selection order instead of the last stage's
## squad. Tapping the already-selected stage keeps the current picks.
func _select_stage(i: int) -> void:
	if i == sel_stage:
		return
	sel_stage = i
	deploy_highlight_id = ""
	campaign.ensure_recruit(i)
	campaign.clear_squad()
	campaign.save()
	_refresh()

func _ready() -> void:
	UiKit.full(self)
	var bg := TextureRect.new()
	bg.texture = UiKit.tex("res://assets/ui/bg_camp.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(bg)
	add_child(bg)
	if bg.texture == null:
		var solid := ColorRect.new()
		solid.color = UiKit.BG
		solid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UiKit.full(solid)
		add_child(solid)
	# header
	var compact := UiKit.ui_scale() > 1.0
	var head := UiKit.header_panel(Color("0e1627"))
	UiKit.at(head, 0, 0, 1280, 92 if compact else 64)
	add_child(head)
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", UiKit.header_separation())
	head.add_child(hr)
	var title_text := UiKit.T("戰役準備・格納庫")
	# Long locales (EN "CAMPAIGN PREP · HANGAR") must not clip: shrink the
	# font and reserve the full text width instead of a fixed 260px slot.
	var title_size := 18 if compact else (19 if title_text.length() > 14 else 24)
	_header_title = UiKit.label(title_text, title_size, UiKit.ORANGE_HI)
	_header_title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_header_title.clip_text = false
	_header_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_header_title.custom_minimum_size.x = 300 if compact else 285
	hr.add_child(_header_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hr.add_child(sp)
	_res_box = HBoxContainer.new()
	_res_box.add_theme_constant_override("separation", 8)
	hr.add_child(_res_box)
	# Shared header slots: fullscreen (reserved) / back / language in the
	# far top-right corner, identical to command center and title.
	# Fullscreen slot stays empty here; the expand spacer above keeps
	# back/language in their shared slots regardless.
	_back_button = UiKit.header_button(UiKit.T("返回指揮中心"), "back")
	UiKit.touch_button(_back_button)
	UiKit.connect_header(_back_button, "back", func() -> void:
		campaign.save()
		to_command_center.emit())
	hr.add_child(_back_button)
	_language_button = UiKit.header_button(I18n.locale_label(), "language")
	UiKit.touch_button(_language_button)
	UiKit.connect_header(_language_button, "language", func() -> void:
		I18n.cycle_locale())
	hr.add_child(_language_button)
	# tabs
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	UiKit.at(tabs, 16, 100 if compact else 68, 800, 56 if compact else 40)
	add_child(tabs)
	for t: String in TABS:
		var b := UiKit.button(UiKit.T(t), "tab", Vector2(150, 56) if compact else Vector2(130, 44), 18)
		UiKit.touch_button(b)
		b.pressed.connect(func() -> void: _switch(t))
		tabs.add_child(b)
		_tab_buttons[t] = b
	# Global audio switches on every page (Chen 2026-12-22): right of
	# the tabs, ending at the same 1248 safe line as the language box.
	var toggle_y := 100.0 if compact else 68.0
	var toggle_h := 56.0 if compact else 40.0
	_bgm_toggle = UiKit.audio_toggle_button("bgm", Vector2(168, toggle_h))
	UiKit.at(_bgm_toggle, 832, toggle_y, 168, toggle_h)
	add_child(_bgm_toggle)
	_sfx_toggle = UiKit.audio_toggle_button("attack_sfx", Vector2(240, toggle_h))
	UiKit.at(_sfx_toggle, 1008, toggle_y, 240, toggle_h)
	add_child(_sfx_toggle)
	I18n.locale_changed.connect(_on_locale_changed)
	_content = Control.new()
	UiKit.at(_content, 16, 164 if compact else 114, 1248, 544 if compact else 594)
	add_child(_content)
	_switch(tab)

func _sync_header_locale() -> void:
	if is_instance_valid(_header_title):
		_header_title.text = UiKit.T("戰役準備・格納庫")
		var compact := UiKit.ui_scale() > 1.0
		_header_title.add_theme_font_size_override("font_size", UiKit.scaled_size(18 if compact else (19 if _header_title.text.length() > 14 else 24)))
	if is_instance_valid(_back_button):
		_back_button.text = UiKit.T("返回指揮中心")
	if is_instance_valid(_language_button):
		_language_button.text = I18n.locale_label()
	if is_instance_valid(_bgm_toggle):
		_bgm_toggle.text = UiKit.bgm_toggle_label()
	if is_instance_valid(_sfx_toggle):
		_sfx_toggle.text = UiKit.attack_sfx_toggle_label()
	for key: String in _tab_buttons:
		if is_instance_valid(_tab_buttons[key]):
			_tab_buttons[key].text = UiKit.T(key)

func _on_locale_changed(_locale: String) -> void:
	# Header (incl. language label) syncs immediately, before the heavy
	# content rebuild, so the corner button never shows the old locale
	# while the page is already in the new one (Chen 2026-12-22).
	_sync_header_locale()
	_locale_dirty = true
	if not is_inside_tree():
		# Cached screen hidden behind another: rebuilding its whole
		# content on every cycle doubled the switch lag. Defer to
		# re-entry (_switch refreshes).
		return
	if _locale_refresh_pending:
		return
	_locale_refresh_pending = true
	_refresh_locale_content.call_deferred()

func _refresh_locale_content() -> void:
	_locale_refresh_pending = false
	if is_inside_tree() and _locale_dirty:
		_refresh()

func _switch(t: String) -> void:
	tab = t
	# Stage-select tab plays the mecha OP pick; other camp tabs return
	# to the general choir theme (Chen 2027-01-02).
	AudioDirector.play_music("music.stage_select" if t == "出擊" else "music.title", 0.8)
	_sync_header_locale()
	for k: String in _tab_buttons:
		UiKit.set_selected(_tab_buttons[k], k == t, "tab")
	_refresh()

func _refresh() -> void:
	_locale_dirty = false
	_refresh_resources()
	# Preserve scroll positions across rebuilds (e.g. picking a forge item
	# should not jump the recipe list back to the top).
	var saved_scrolls: Array[int] = []
	for node: Node in _content.find_children("*", "ScrollContainer", true, false):
		saved_scrolls.append((node as ScrollContainer).scroll_vertical)
	UiKit.clear(_content)
	match tab:
		"編成":
			_build_squad()
		"合成爐":
			_build_forge()
		"圖鑑":
			_build_codex()
		"出擊":
			_build_sortie()
	if not saved_scrolls.is_empty():
		var restore := func() -> void:
			var scrolls := _content.find_children("*", "ScrollContainer", true, false)
			for i: int in mini(scrolls.size(), saved_scrolls.size()):
				(scrolls[i] as ScrollContainer).scroll_vertical = saved_scrolls[i]
		restore.call_deferred()

func _refresh_resources() -> void:
	UiKit.clear(_res_box)
	for id: String in GameData.MATERIALS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.tooltip_text = "%s:%s" % [GameData.item_name(id), GameData.item_desc(id)]
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(UiKit.icon_rect(UiKit.item_tex(id), Vector2(20, 20)))
		var res_label := UiKit.label("%s %d" % [GameData.item_name(id), campaign.count(id)], 10 if UiKit.ui_scale() > 1.0 else 13, UiKit.TEXT)
		res_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		res_label.clip_text = true
		res_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		res_label.custom_minimum_size.x = 104 if UiKit.ui_scale() > 1.0 else 104
		UiKit.fit_label_width(res_label, 10 if UiKit.ui_scale() > 1.0 else 13, 104)
		row.add_child(res_label)
		_res_box.add_child(row)

func _frame(x: float, y: float, w: float, h: float) -> VBoxContainer:
	var p := UiKit.panel(Color(0.07, 0.11, 0.19, 0.92), UiKit.BORDER, 8)
	# 手機緊湊版內容區較矮（544），框架不可超出內容區，否則底部主按鈕被切掉。
	if _content != null and _content.size.y > 0.0:
		h = minf(h, _content.size.y - y)
	UiKit.at(p, x, y, w, h)
	_content.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	return v

func _scroll_in(parent: Control) -> VBoxContainer:
	# DragScrollContainer: finger drag scrolls even when the drag starts on
	# a button row (plain ScrollContainer cannot, see drag_scroll_container.gd).
	var sc := DragScroll.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(sc)
	# Right margin so the wide touch scrollbar does not cover row text.
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", 22)
	sc.add_child(margin)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	margin.add_child(v)
	return v

# ======================================================================================
# Squad tab
# ======================================================================================
func _build_squad() -> void:
	var limit := campaign.deploy_limit(sel_stage)
	# roster
	var left := _frame(0, 0, 300, 594)
	left.add_child(UiKit.label(UiKit.T("機體一覽"), 18, UiKit.CYAN))
	left.add_child(UiKit.label(UiKit.T("ui.deploy_count", {"count": campaign.deployment_for(sel_stage).size(), "limit": limit}), 14, UiKit.ORANGE_HI))
	var list := _scroll_in(left)
	for id: String in GameData.PLAYER_ORDER:
		if not campaign.roster.has(id):
			continue
		var d := GameData.unit_def(id)
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 66)
		UiKit.style_button(b, "normal")
		UiKit.set_selected(b, id == sel_unit)
		b.pressed.connect(func() -> void:
			sel_unit = id
			_refresh())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		UiKit.full(row)
		row.offset_left = 6
		row.offset_top = 4
		row.offset_bottom = -4
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		row.add_child(UiKit.unit_icon(UiKit.unit_tex(id), Vector2(54, 54)))
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(col)
		col.add_child(UiKit.label(GameData.unit_name(id), 18, UiKit.TEXT))
		col.add_child(UiKit.label("%s・%s" % [GameData.element_name(str(d.element)), GameData.unit_role(id)], 12, GameData.element_color(str(d.element))))
		if campaign.squad.has(id):
			var tag := UiKit.label(UiKit.T("出擊"), 13, UiKit.ORANGE_HI)
			row.add_child(tag)
		list.add_child(b)
	# detail
	var mid := _frame(310, 0, 420, 594)
	_unit_detail(_scroll_in(mid))
	# chooser
	var right := _frame(740, 0, 508, 594)
	_item_chooser(right)

func _preview_unit(id: String) -> BattleUnit:
	var entry: Dictionary = campaign.roster[id]
	return BattleUnit.build(id, "player", entry.equip, str(entry.soul))

func _unit_detail(box: VBoxContainer) -> void:
	var id := sel_unit
	var d := GameData.unit_def(id)
	var u := _preview_unit(id)
	var base := BattleUnit.build(id, "player")
	box.add_child(UiKit.label(GameData.unit_name(id), 26, UiKit.ORANGE_HI))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	box.add_child(top)
	var port := Control.new()
	port.custom_minimum_size = Vector2(190, 190)
	port.draw.connect(func() -> void:
		port.draw_rect(Rect2(Vector2.ZERO, port.size), Color("08101e"))
		port.draw_rect(Rect2(Vector2.ZERO, port.size), UiKit.BORDER, false, 1.0)
		var t := UiKit.unit_tex(id)
		if t != null:
			port.draw_texture_rect(t, Rect2(Vector2(5, 5), Vector2(180, 180)), false)
			var bt := ArgusEmblem.tex()
			if bt != null:
				port.draw_circle(Vector2(164, 164), 22.0, Color(0.02, 0.03, 0.07, 0.82))
				port.draw_arc(Vector2(164, 164), 21.0, 0, TAU, 32, Color(UiKit.ORANGE_HI, 0.9), 1.5)
				port.draw_texture_rect(bt, Rect2(Vector2(148, 148), Vector2(32, 32)), false))
	top.add_child(port)
	var stats := VBoxContainer.new()
	stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.add_theme_constant_override("separation", 3)
	top.add_child(stats)
	var el := HBoxContainer.new()
	el.add_theme_constant_override("separation", 6)
	stats.add_child(el)
	el.add_child(UiKit.icon_rect(UiKit.element_tex(str(d.element)), Vector2(22, 22)))
	el.add_child(UiKit.label("%s・%s" % [GameData.element_name(str(d.element)), GameData.unit_role(id)], 14, GameData.element_color(str(d.element))))
	for row: Array in [["耐久", base.max_hp, u.max_hp], ["攻擊", base.atk, u.atk], ["防禦", base.def, u.def], ["移動", base.mov, u.mov], ["射程", base.rng, u.rng], ["能量", base.max_en, u.max_en]]:
		var line := HBoxContainer.new()
		stats.add_child(line)
		var l1 := UiKit.label(UiKit.T(str(row[0])), 14, UiKit.MUTED)
		l1.custom_minimum_size = Vector2(52, 0)
		line.add_child(l1)
		var diff := int(row[2]) - int(row[1])
		line.add_child(UiKit.label(str(row[2]), 16, UiKit.GOOD if diff > 0 else UiKit.TEXT))
		if diff > 0:
			line.add_child(UiKit.label(" (+%d)" % diff, 12, UiKit.GOOD))
	box.add_child(UiKit.wrap_label(GameData.unit_desc(id), 13, UiKit.MUTED))
	var sk: Array = []
	for sid: String in d.skills:
		sk.append(GameData.skill_name(sid))
	box.add_child(UiKit.wrap_label(UiKit.T("技能:") + "、".join(PackedStringArray(sk)), 13, UiKit.TEXT))
	var set_id := campaign.set_bonus_of(id)
	if set_id != "":
		box.add_child(UiKit.wrap_label("◆ " + GameData.set_bonus(set_id), 13, UiKit.GOLD))
	else:
		box.add_child(UiKit.wrap_label(UiKit.T("同系列 3 件裝備(武裝、裝甲、模組)可啟動全裝合體加成。"), 12, UiKit.DIM))
	box.add_child(HSeparator.new())
	box.add_child(UiKit.label(UiKit.T("裝備欄"), 15, UiKit.CYAN))
	var entry: Dictionary = campaign.roster[id]
	var all_slots: Array = GameData.SLOTS.duplicate()
	all_slots.append("soul")
	for slot: String in all_slots:
		var item_id := ""
		if slot == "soul":
			item_id = str(entry.soul)
		else:
			item_id = str((entry.equip as Dictionary).get(slot, ""))
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 46)
		UiKit.style_button(b, "normal")
		UiKit.set_selected(b, slot == sel_slot)
		b.pressed.connect(func() -> void:
			sel_slot = slot
			_refresh())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		UiKit.full(row)
		row.offset_left = 6
		row.offset_right = -6
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		row.add_child(UiKit.icon_rect(UiKit.item_tex(item_id) if item_id != "" else null, Vector2(38, 38)))
		var slot_name := UiKit.T("魂石") if slot == "soul" else GameData.slot_name(slot)
		var lab := UiKit.label("%s:%s" % [slot_name, GameData.item_name(item_id) if item_id != "" else UiKit.T("(空)")], 15, UiKit.TEXT if item_id != "" else UiKit.DIM)
		row.add_child(lab)
		box.add_child(b)
	var in_squad := campaign.squad.has(id)
	var tg := UiKit.button(UiKit.T("移出出擊編成") if in_squad else UiKit.T("加入出擊編成"), "danger" if in_squad else "good", Vector2(0, 40))
	tg.pressed.connect(func() -> void:
		campaign.toggle_squad(id, sel_stage)
		campaign.save()
		_refresh())
	box.add_child(tg)

func _item_chooser(box: VBoxContainer) -> void:
	var id := sel_unit
	var entry: Dictionary = campaign.roster[id]
	var slot_name := UiKit.T("魂石") if sel_slot == "soul" else GameData.slot_name(sel_slot)
	box.add_child(UiKit.label("%s:%s" % [UiKit.T("選擇"), slot_name], 18, UiKit.CYAN))
	if sel_slot == "armor_set":
		box.add_child(UiKit.wrap_label(UiKit.T("battle.cas_single_only"), 12, UiKit.ORANGE_HI))
	var current := str(entry.soul) if sel_slot == "soul" else str((entry.equip as Dictionary).get(sel_slot, ""))
	if current != "":
		var rm := UiKit.button("%s:%s" % [UiKit.T("卸下"), GameData.item_name(current)], "danger", Vector2(0, 38))
		rm.pressed.connect(func() -> void:
			if sel_slot == "soul":
				campaign.detach_soul(id)
			else:
				campaign.unequip(id, sel_slot)
			campaign.save()
			_refresh())
		box.add_child(rm)
	var list := _scroll_in(box)
	var ids: Array = []
	if sel_slot == "soul":
		ids = campaign.items_of_kind("soul")
	else:
		for item_id: String in campaign.items_of_kind("equip"):
			if str((GameData.EQUIP[item_id] as Dictionary).slot) == sel_slot:
				ids.append(item_id)
	if ids.is_empty():
		list.add_child(UiKit.wrap_label(UiKit.T("目前沒有可用的道具。通關可獲得素材與魂石,到【合成爐】製作裝備吧!"), 14, UiKit.MUTED))
	for item_id: String in ids:
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 62)
		UiKit.style_button(b, "normal")
		b.pressed.connect(func() -> void:
			if sel_slot == "soul":
				campaign.attach_soul(id, item_id)
			else:
				campaign.equip(id, item_id)
			campaign.save()
			_refresh())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		UiKit.full(row)
		row.offset_left = 6
		row.offset_right = -6
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		row.add_child(UiKit.icon_rect(UiKit.item_tex(item_id), Vector2(48, 48)))
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(col)
		var tier_text := ""
		var desc := ""
		var name_color := UiKit.TEXT
		if GameData.EQUIP.has(item_id):
			var e: Dictionary = GameData.EQUIP[item_id]
			tier_text = "★".repeat(int(e.tier))
			desc = GameData.item_desc(item_id)
			var sid := GameData.equip_series_id(item_id)
			desc += UiKit.T("　[{n}系列]", {"n": GameData.series_name(sid)})
			name_color = GameData.series_color(sid)
		else:
			desc = GameData.item_desc(item_id)
		col.add_child(UiKit.label("%s %s　x%d" % [GameData.item_name(item_id), tier_text, campaign.count(item_id)], 16, name_color))
		var dl := UiKit.label(desc, 12, UiKit.MUTED)
		dl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		dl.custom_minimum_size = Vector2(340, 0)
		col.add_child(dl)
		list.add_child(b)

# ======================================================================================
# Forge tab
# ======================================================================================
func _build_forge() -> void:
	var inv := _frame(0, 0, 440, 594)
	inv.add_child(UiKit.label(UiKit.T("倉庫"), 18, UiKit.CYAN))
	inv.add_child(UiKit.wrap_label(UiKit.T("點選兩個道具放進合成爐。素材、裝備、魂石都可以合成。"), 12, UiKit.MUTED))
	var sc := DragScroll.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inv.add_child(sc)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", 22)
	sc.add_child(margin)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	margin.add_child(grid)
	var all: Array = []
	for kind: String in ["material", "equip", "soul"]:
		all.append_array(campaign.items_of_kind(kind))
	if all.is_empty():
		grid.add_child(UiKit.label(UiKit.T("倉庫是空的。"), 14, UiKit.MUTED))
	for item_id: String in all:
		var avail := campaign.count(item_id) - (1 if forge_a == item_id else 0) - (1 if forge_b == item_id else 0)
		var b := Button.new()
		b.custom_minimum_size = Vector2(94, 88)
		UiKit.style_button(b, "normal")
		b.disabled = avail <= 0
		b.tooltip_text = _item_tip(item_id)
		b.pressed.connect(func() -> void: _forge_pick(item_id))
		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		UiKit.full(col)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override("separation", 0)
		b.add_child(col)
		var ic := UiKit.icon_rect(UiKit.item_tex(item_id), Vector2(48, 48))
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(ic)
		var nm := UiKit.label(GameData.item_name(item_id), 12, UiKit.TEXT)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(nm)
		var ct := UiKit.label("x%d" % maxi(0, avail), 12, UiKit.GOLD)
		ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(ct)
		grid.add_child(b)
	# furnace
	var mid := _frame(450, 0, 380, 594)
	mid.add_child(UiKit.label(UiKit.T("合成爐"), 22, UiKit.ORANGE_HI))
	var slots := HBoxContainer.new()
	slots.alignment = BoxContainer.ALIGNMENT_CENTER
	slots.add_theme_constant_override("separation", 14)
	mid.add_child(slots)
	slots.add_child(_forge_slot(forge_a, "a"))
	slots.add_child(UiKit.label("+", 30, UiKit.MUTED))
	slots.add_child(_forge_slot(forge_b, "b"))
	var arrow := UiKit.label("▼", 28, UiKit.ORANGE)
	arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(arrow)
	var res := HBoxContainer.new()
	res.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_child(res)
	var recipe := GameData.find_recipe(forge_a, forge_b) if forge_a != "" and forge_b != "" else {}
	var out_box := Control.new()
	out_box.custom_minimum_size = Vector2(120, 120)
	res.add_child(out_box)
	var out_panel := UiKit.panel(Color("08101e"), UiKit.ORANGE if not recipe.is_empty() else UiKit.BORDER, 10)
	UiKit.at(out_panel, 0, 0, 120, 120)
	out_box.add_child(out_panel)
	if not recipe.is_empty():
		var known := campaign.recipe_visible(recipe)
		var ic2 := UiKit.icon_rect(UiKit.item_tex(str(recipe.out)) if known else null, Vector2(84, 84))
		ic2.position = Vector2(18, 18)
		out_box.add_child(ic2)
		if not known:
			var q := UiKit.label("?", 56, UiKit.MUTED)
			q.position = Vector2(46, 28)
			out_box.add_child(q)
	var nm_text := UiKit.T("放入兩個道具")
	if not recipe.is_empty():
		var kn := campaign.recipe_visible(recipe)
		nm_text = GameData.item_name(str(recipe.out)) if kn else UiKit.T("???(未知的配方)")
	elif forge_a != "" and forge_b != "":
		nm_text = UiKit.T("這個組合無法合成")
	var rl := UiKit.label(nm_text, 18, UiKit.TEXT)
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(rl)
	if not recipe.is_empty() and GameData.EQUIP.has(str(recipe.out)) and (campaign.recipe_visible(recipe)):
		var dd := UiKit.wrap_label(GameData.item_desc(str(recipe.out)), 13, UiKit.MUTED)
		dd.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mid.add_child(dd)
	var can := not recipe.is_empty() and campaign.can_afford(forge_a, forge_b)
	var go := UiKit.button(UiKit.T("合成!"), "primary", Vector2(0, 50), 22)
	go.disabled = not can
	go.pressed.connect(_forge_craft)
	mid.add_child(go)
	var clear_btn := UiKit.button(UiKit.T("清空"), "ghost", Vector2(0, 34))
	clear_btn.pressed.connect(func() -> void:
		forge_a = ""
		forge_b = ""
		_refresh())
	mid.add_child(clear_btn)
	# CAS fragment enhancement (warehouse): unlocked owned CAS sets only;
	# locked sets stay hidden here too.
	var cas_ids: Array = []
	for cid: String in GameData.EQUIP:
		if GameData.is_cas_item(cid) and campaign.is_armor_unlocked(cid) and campaign.cas_owned(cid):
			cas_ids.append(cid)
	if not cas_ids.is_empty():
		mid.add_child(HSeparator.new())
		mid.add_child(UiKit.label(UiKit.T("ui.cas_enhance"), 16, UiKit.CYAN))
		for cid2: String in cas_ids:
			var lv := campaign.cas_level(cid2)
			var cost := GameData.cas_enhance_cost(cid2, lv)
			var cost_parts: Array = []
			for mid2: String in cost:
				cost_parts.append("%s x%d" % [GameData.item_name(mid2), int(cost[mid2])])
			var label_text := UiKit.T("ui.cas_enhance_max", {"name": GameData.item_name(cid2), "lv": lv}) if cost.is_empty() else UiKit.T("ui.cas_enhance_next", {"name": GameData.item_name(cid2), "lv": lv, "next": lv + 1, "cost": "、".join(PackedStringArray(cost_parts))})
			var eb := UiKit.button(label_text, "good", Vector2(0, 40), 13)
			eb.disabled = not campaign.can_enhance_cas(cid2)
			var target_id := cid2
			eb.pressed.connect(func() -> void:
				if campaign.enhance_cas(target_id):
					forge_msg = UiKit.T("ui.cas_enhance_done", {"name": GameData.item_name(target_id), "lv": campaign.cas_level(target_id)})
					forge_msg_color = UiKit.GOOD
					campaign.save()
				_refresh())
			mid.add_child(eb)
	var msg := UiKit.wrap_label(forge_msg, 15, forge_msg_color)
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.add_child(msg)
	# recipe book
	var book := _frame(840, 0, 408, 594)
	book.add_child(UiKit.label(UiKit.T("配方集"), 18, UiKit.CYAN))
	book.add_child(UiKit.wrap_label(UiKit.T("隱藏配方需要自行嘗試組合才會解鎖。"), 12, UiKit.MUTED))
	var lst := _scroll_in(book)
	for r: Dictionary in GameData.RECIPES:
		var shown := campaign.recipe_visible(r)
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 54)
		UiKit.style_button(b, "normal")
		b.disabled = not shown
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		UiKit.full(row)
		row.offset_left = 6
		row.offset_right = -6
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		if shown:
			row.add_child(UiKit.icon_rect(UiKit.item_tex(str(r.a)), Vector2(34, 34)))
			row.add_child(UiKit.label("+", 14, UiKit.MUTED))
			row.add_child(UiKit.icon_rect(UiKit.item_tex(str(r.b)), Vector2(34, 34)))
			row.add_child(UiKit.label("→", 16, UiKit.ORANGE))
			row.add_child(UiKit.icon_rect(UiKit.item_tex(str(r.out)), Vector2(34, 34)))
			var nl := UiKit.label(GameData.item_name(str(r.out)), 14, UiKit.TEXT if campaign.can_afford(str(r.a), str(r.b)) else UiKit.DIM)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(nl)
			b.pressed.connect(func() -> void:
				forge_a = str(r.a)
				forge_b = str(r.b)
				forge_msg = ""
				_refresh())
		else:
			row.add_child(UiKit.label("???  +  ???  →  ???", 16, UiKit.DIM))
		lst.add_child(b)

func _item_tip(id: String) -> String:
	if GameData.EQUIP.has(id):
		return "%s\n%s" % [GameData.item_name(id), GameData.item_desc(id)]
	if GameData.SOULS.has(id):
		return "%s\n%s" % [GameData.item_name(id), GameData.item_desc(id)]
	return "%s\n%s" % [GameData.item_name(id), GameData.item_desc(id)]

func _forge_slot(item_id: String, which: String) -> Control:
	var b := Button.new()
	b.custom_minimum_size = Vector2(100, 100)
	UiKit.style_button(b, "ghost")
	b.tooltip_text = UiKit.T("點擊取出")
	b.pressed.connect(func() -> void:
		if which == "a":
			forge_a = ""
		else:
			forge_b = ""
		_refresh())
	if item_id != "":
		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		UiKit.full(col)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override("separation", 0)
		b.add_child(col)
		var ic := UiKit.icon_rect(UiKit.item_tex(item_id), Vector2(56, 56))
		col.add_child(ic)
		var nm := UiKit.label(GameData.item_name(item_id), 13, UiKit.TEXT)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(nm)
	return b

func _forge_pick(item_id: String) -> void:
	forge_msg = ""
	if forge_a == "":
		forge_a = item_id
	elif forge_b == "":
		forge_b = item_id
	else:
		forge_b = item_id
	_refresh()

func _forge_craft() -> void:
	var res := campaign.craft(forge_a, forge_b)
	if bool(res.ok):
		forge_msg = UiKit.T("獲得【{n}】!", {"n": GameData.item_name(str(res.out))})
		if bool(res.get("new", false)):
			forge_msg += UiKit.T("(新配方已記錄)")
		forge_msg_color = UiKit.GOOD
		forge_a = ""
		forge_b = ""
		campaign.save()
	else:
		forge_msg = UiKit.T("合成失敗。")
		forge_msg_color = UiKit.BAD
	_refresh()

# ======================================================================================
# Codex tab
# ======================================================================================
func _build_codex() -> void:
	var nav := _frame(0, 0, 220, 594)
	nav.add_child(UiKit.label(UiKit.T("圖鑑"), 18, UiKit.CYAN))
	for page: String in ["機獸檔案", "敵軍檔案", "元素反應", "屬性與地形", "裝備系列"]:
		var b := UiKit.button(UiKit.T(page), "normal", Vector2(0, 42), 16)
		UiKit.set_selected(b, page == codex_page)
		b.pressed.connect(func() -> void:
			codex_page = page
			codex_detail_key = ""
			_refresh())
		nav.add_child(b)
	var found_f := campaign.codex_fusions.size()
	var found_r := campaign.codex_reactions.size()
	nav.add_child(UiKit.wrap_label(UiKit.T("合體發現 {a} / {b}\n元素反應 {c} / {d}", {"a": found_f, "b": _fusion_total(), "c": found_r, "d": GameData.REACTIONS.size()}), 13, UiKit.MUTED))
	nav.add_child(UiKit.wrap_label(UiKit.T("ui.codex_enemy.count", {"a": campaign.codex_enemies.size(), "b": GameData.enemy_codex_entries().size()}), 13, UiKit.MUTED))
	var body := _frame(230, 0, 1018, 594)
	var lst := _scroll_in(body)
	match codex_page:
		"機獸檔案":
			if codex_detail_key != "":
				_codex_fusion_detail(lst, codex_detail_key)
			else:
				_codex_fusions(lst)
		"敵軍檔案":
			if codex_detail_key.begins_with("enemy:"):
				_codex_enemy_detail(lst, codex_detail_key.trim_prefix("enemy:"))
			else:
				_codex_enemies(lst)
		"元素反應":
			_codex_reactions(lst)
		"屬性與地形":
			_codex_elements(lst)
		_:
			_codex_sets(lst)

func _fusion_total() -> int:
	return GameData.FUSIONS.size()

func _codex_row(lst: VBoxContainer, title: String, sub: String, color: Color, known: bool, ids: Array = [], art_path: String = "", show_sub: bool = false, detail_key: String = "") -> void:
	var p: Control
	if detail_key != "":
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 72)
		UiKit.style_button(btn, "normal")
		btn.pressed.connect(func() -> void:
			codex_detail_key = detail_key
			_refresh())
		p = btn
	else:
		p = UiKit.panel(Color("0c1424"), UiKit.BORDER if not known else color.darkened(0.3), 6)
	lst.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if p is Button:
		UiKit.full(row)
		row.offset_left = 8
		row.offset_right = -8
	p.add_child(row)
	var portrait: Texture2D = UiKit.tex(art_path) if art_path != "" else null
	if portrait != null and known:
		row.add_child(UiKit.unit_icon(portrait, Vector2(56, 56)))
	elif portrait != null:
		# Unrecorded enemy: black silhouette + ???, no name/stats leak.
		var sil := UiKit.icon_rect(portrait, Vector2(56, 56))
		sil.modulate = Color(0, 0, 0, 0.9)
		row.add_child(sil)
	else:
		for id: Variant in ids:
			row.add_child(UiKit.unit_icon(UiKit.unit_tex(str(id)) if known else null, Vector2(40, 40)))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	col.add_child(UiKit.label(title if known else "???", 17, color if known else UiKit.DIM))
	col.add_child(UiKit.wrap_label(sub if known or show_sub else UiKit.T("尚未發現。在戰鬥中嘗試看看!"), 12, UiKit.MUTED))

func _codex_fusions(lst: VBoxContainer) -> void:
	for pair: Array in [[GameData.PAIR_NAMES, UiKit.T("雙機合體・猛獸進化")], [GameData.TRIPLE_NAMES, UiKit.T("三機合體・史前巨獸")], [GameData.QUAD_NAMES, UiKit.T("四機合體・人型騎士")]]:
		lst.add_child(UiKit.label(str(pair[1]), 16, UiKit.CYAN))
		var table: Dictionary = pair[0]
		for key: String in table:
			var ids: Array = key.split("+")
			var names: Array = []
			for id: Variant in ids:
				names.append(GameData.unit_name(str(id)))
			var blueprint := campaign.blueprint_unlocked(key)
			var known := blueprint
			var advanced_locked := not blueprint
			var spec: Dictionary = GameData.FUSIONS.get(key, {})
			var sub := "+".join(PackedStringArray(names))
			if not spec.is_empty():
				var skill_id := str((spec.get("skills", [""]) as Array)[0])
				sub += "　" + GameData.fusion_role(ids) + "　" + GameData.skill_name(skill_id)
			var locked_sub := UiKit.T("ui.blueprint_locked")
			if advanced_locked:
				var need := GameData.blueprint_unlock_stage(key)
				locked_sub += "　" + (UiKit.T("ui.blueprint_future_preview" if ids.size() == 3 else "ui.blueprint_quad_preview") if need == 0 else UiKit.T("ui.blueprint_unlock_stage", {"n": need}))
			_codex_row(lst, GameData.fusion_name(ids), locked_sub if advanced_locked else sub + "　" + UiKit.T("ui.codex_detail.hint"), spec.get("color", UiKit.ORANGE_HI), known, ids, str(spec.get("art_path", "")), advanced_locked, key)
	lst.add_child(UiKit.wrap_label(UiKit.T("提示:任意三機以上的組合也能合體,沒有專屬名稱的三機顯示為「史前巨獸」、四機顯示為「究極騎士」。"), 12, UiKit.DIM))

## Fusion codex detail: skills, stats and special traits without entering
## battle. Locked blueprints show only ??? plus the unlock condition.
func _codex_fusion_detail(lst: VBoxContainer, key: String) -> void:
	var ids: Array = key.split("+")
	var back := UiKit.button(UiKit.T("返回"), "normal", Vector2(160, 44), 16)
	UiKit.touch_button(back)
	back.pressed.connect(func() -> void:
		codex_detail_key = ""
		_refresh())
	lst.add_child(back)
	if not campaign.blueprint_unlocked(key):
		lst.add_child(UiKit.label("???", 28, UiKit.DIM))
		var need := GameData.blueprint_unlock_stage(key)
		var locked_sub := UiKit.T("ui.blueprint_locked") + "　" + (UiKit.T("ui.blueprint_future_preview" if ids.size() == 3 else "ui.blueprint_quad_preview") if need == 0 else UiKit.T("ui.blueprint_unlock_stage", {"n": need}))
		lst.add_child(UiKit.wrap_label(locked_sub, 16, UiKit.MUTED))
		return
	var spec := GameData.fusion_spec(ids)
	var color: Color = spec.get("color", UiKit.ORANGE_HI)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	lst.add_child(head)
	head.add_child(UiKit.unit_icon(UiKit.tex(str(spec.get("art_path", ""))), Vector2(180, 180)))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	head.add_child(col)
	var title := UiKit.label(GameData.fusion_name(ids), 30, color)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(title)
	var names: Array = []
	for id: Variant in ids:
		names.append(GameData.unit_name(str(id)))
	for line: String in [
		UiKit.T("ui.codex_detail.sources", {"names": " + ".join(PackedStringArray(names))}),
		UiKit.T("ui.codex_detail.element_role", {"element": GameData.element_name(str(spec.get("element", ""))), "role": GameData.fusion_role(ids)}),
		UiKit.T("ui.codex_detail.stats", {"hp": int(round(float(spec.get("hp_mult", 1.0)) * 100.0)), "atk": int(round(float(spec.get("atk_mult", 1.0)) * 100.0)), "def": int(round(float(spec.get("def_mult", 1.0)) * 100.0)), "mov": int(spec.get("mov", 0)), "rng": int(spec.get("rng", 0))}),
		UiKit.T("ui.codex_detail.unlock_done"),
	]:
		var l := UiKit.wrap_label(line, 15, UiKit.TEXT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		col.add_child(l)
	# Special traits, data-driven from the same spec battle executes.
	lst.add_child(UiKit.label(UiKit.T("ui.codex_detail.special"), 18, UiKit.CYAN))
	var traits: Array[String] = []
	var fp: Array = spec.get("footprint", [1, 1])
	traits.append(UiKit.T("ui.codex_detail.footprint", {"w": int(fp[0]), "h": int(fp[1])}))
	if bool(spec.get("flying", false)):
		traits.append(UiKit.T("ui.codex_detail.flying"))
	elif (spec.get("terrain_access", []) as Array).has("water"):
		traits.append(UiKit.T("ui.codex_detail.water_access"))
	if int(spec.get("aoe", 0)) > 0:
		traits.append(UiKit.T("ui.codex_detail.aoe"))
	var n := ids.size()
	traits.append(UiKit.T("ui.codex_detail.duration", {"duration": BattleState.fusion_duration(n), "cooldown": BattleState.fusion_cooldown_for(n)}))
	traits.append(UiKit.T("ui.codex_detail.cas_inherit" if n == 2 else "ui.codex_detail.cas_detach"))
	if n >= 4:
		traits.append(UiKit.T("ui.codex_detail.overdrive"))
	for t: String in traits:
		var tl := UiKit.wrap_label("・" + t, 14, UiKit.TEXT)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		lst.add_child(tl)
	# Skills with numeric effect lines (same generator as battle preview).
	lst.add_child(UiKit.label(UiKit.T("技能"), 18, UiKit.CYAN))
	for sid_v: Variant in spec.get("skills", []):
		var sid := str(sid_v)
		var info: Dictionary
		if sid == "fusion_strike":
			info = {"element": str(spec.get("element", "")), "cost": 2, "rng": int(spec.get("rng", 1)), "pow": 1.5 if n == 2 else 1.4, "splash_pow": 0.9 if n >= 3 else 0.0, "splash_radius": 1 if n == 3 else 2}
		else:
			info = GameData.skill_def(sid).duplicate()
		var card := UiKit.panel(Color("0c1424"), color.darkened(0.3), 6)
		lst.add_child(card)
		var scol := VBoxContainer.new()
		scol.add_theme_constant_override("separation", 2)
		card.add_child(scol)
		var sname := UiKit.label(UiKit.T("ui.skill_button", {"name": GameData.skill_name(sid), "cost": int(info.get("cost", 0)), "range": int(info.get("rng", 0))}) + "　" + GameData.element_name(str(info.get("element", spec.get("element", "")))), 17, color)
		sname.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		scol.add_child(sname)
		var sdesc := UiKit.wrap_label(GameData.skill_desc(sid, info), 14, UiKit.TEXT)
		sdesc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		scol.add_child(sdesc)


## Enemy files (Chen 2026-12-22): recorded by defeating the enemy and
## clearing the stage; unrecorded entries are black silhouettes + ???.
## Independent collection -- never gates blueprints or other unlocks.
func _codex_enemies(lst: VBoxContainer) -> void:
	lst.add_child(UiKit.wrap_label(UiKit.T("ui.codex_enemy.hint"), 13, UiKit.CYAN))
	lst.add_child(UiKit.wrap_label(UiKit.T("ui.codex_enemy.scale_note"), 12, UiKit.MUTED))
	var last_kind := ""
	for e: Dictionary in GameData.enemy_codex_entries():
		if str(e.kind) != last_kind:
			last_kind = str(e.kind)
			var section_key := "ui.codex_enemy.base" if last_kind == "base" else ("ui.codex_enemy.boss_section" if last_kind == "boss" else "ui.codex_enemy.fusion")
			lst.add_child(UiKit.label(UiKit.T(section_key), 16, UiKit.CYAN))
		var known := campaign.codex_enemies.has(str(e.key))
		var ids: Array = e.ids
		var title: String
		var role: String
		if last_kind != "fusion":
			title = GameData.unit_name(str(ids[0]))
			role = GameData.unit_role(str(ids[0]))
		else:
			title = GameData.fusion_name(ids, true)
			var names: Array = []
			for id: Variant in ids:
				names.append(GameData.unit_name(str(id)))
			role = UiKit.T("ui.codex_detail.sources", {"names": " + ".join(PackedStringArray(names))})
		var sub := UiKit.T("ui.codex_detail.element_role", {"element": GameData.element_name(str(e.element)), "role": role})
		sub += "\n" + UiKit.T("ui.codex_enemy.stats", {"hp": int(e.hp), "atk": int(e.atk), "def": int(e.def), "mov": int(e.mov), "rng": int(e.rng)})
		var traits: Array[String] = []
		var fp: Array = e.footprint
		if int(fp[0]) > 1 or int(fp[1]) > 1:
			traits.append(UiKit.T("ui.codex_detail.footprint", {"w": int(fp[0]), "h": int(fp[1])}))
		if bool(e.boss):
			traits.append(UiKit.T("ui.codex_enemy.boss"))
		if bool(e.flying):
			traits.append(UiKit.T("ui.codex_detail.flying"))
		elif bool(e.water):
			traits.append(UiKit.T("ui.codex_detail.water_access"))
		if int(e.aoe) > 0:
			traits.append(UiKit.T("ui.codex_detail.aoe"))
		if float(e.evade) > 0.0:
			traits.append(UiKit.T("ui.codex_enemy.evade", {"pct": int(round(float(e.evade) * 100.0))}))
		if int(e.chase) > 1:
			traits.append(UiKit.T("ui.codex_enemy.chase"))
		if not traits.is_empty():
			sub += "\n" + "・".join(PackedStringArray(traits))
		# Enemy skills (Chen 2026-12-22): name / EN / range / numeric effect,
		# so replay team-building can plan around them. Recorded entries only.
		sub += "\n" + UiKit.T("技能") + "："
		var eskills: Array = e.get("skills", [])
		if eskills.is_empty():
			sub += UiKit.T("ui.codex_enemy.no_skill")
		else:
			for sk: Dictionary in eskills:
				var sinfo: Dictionary = sk.info
				sub += "\n・" + UiKit.T("ui.skill_button", {"name": GameData.skill_name(str(sk.id)), "cost": int(sinfo.get("cost", 0)), "range": int(sinfo.get("rng", 0))}) + "　" + GameData.element_name(str(sinfo.get("element", e.element)))
				var seff := GameData.skill_effect_text(str(sk.id), sinfo)
				if seff != "":
					sub += "\n　" + seff
		_codex_row(lst, title, (sub + "\n" + UiKit.T("ui.codex_detail.hint_enemy")) if known else UiKit.T("ui.codex_enemy.unknown_sub"), Color("ff6a6a"), known, [], str(e.art_path), not known, "enemy:" + str(e.key) if known else "")

## Enemy detail (Chen 2026-12-29): same tap-in detail experience as
## the beast files for general, boss and fusion enemies alike.
## Unrecorded entries never reach here (rows are not clickable) and
## the guard below keeps ??? unrevealed even if reached directly.
func _codex_enemy_detail(lst: VBoxContainer, key: String) -> void:
	var back := UiKit.button(UiKit.T("返回"), "normal", Vector2(160, 44), 16)
	UiKit.touch_button(back)
	back.pressed.connect(func() -> void:
		codex_detail_key = ""
		_refresh())
	lst.add_child(back)
	var entry: Dictionary = {}
	for e: Dictionary in GameData.enemy_codex_entries():
		if str(e.key) == key:
			entry = e
			break
	if entry.is_empty() or not campaign.codex_enemies.has(key):
		lst.add_child(UiKit.label("???", 28, UiKit.DIM))
		lst.add_child(UiKit.wrap_label(UiKit.T("ui.codex_enemy.unknown_sub"), 16, UiKit.MUTED))
		return
	var ids: Array = entry.ids
	var kind := str(entry.kind)
	var title_text: String
	var role: String
	if kind == "fusion":
		title_text = GameData.fusion_name(ids, true)
		var names: Array = []
		for id: Variant in ids:
			names.append(GameData.unit_name(str(id)))
		role = UiKit.T("ui.codex_detail.sources", {"names": " + ".join(PackedStringArray(names))})
	else:
		title_text = GameData.unit_name(str(ids[0]))
		role = GameData.unit_role(str(ids[0]))
	var color := Color("ff6a6a")
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	lst.add_child(head)
	head.add_child(UiKit.unit_icon(UiKit.tex(str(entry.art_path)), Vector2(180, 180)))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	head.add_child(col)
	var title := UiKit.label(title_text, 30, color)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(title)
	var stage_nums: Array = []
	for n: Variant in entry.get("stages", []):
		stage_nums.append(str(int(n)))
	var lines: Array[String] = [
		UiKit.T("ui.codex_enemy.boss_section" if kind == "boss" else ("ui.codex_enemy.fusion" if kind == "fusion" else "ui.codex_enemy.base")),
		UiKit.T("ui.codex_detail.element_role", {"element": GameData.element_name(str(entry.element)), "role": role}),
		UiKit.T("ui.codex_enemy.stats", {"hp": int(entry.hp), "atk": int(entry.atk), "def": int(entry.def), "mov": int(entry.mov), "rng": int(entry.rng)}),
		UiKit.T("ui.codex_enemy.recorded"),
	]
	if not stage_nums.is_empty():
		lines.append(UiKit.T("ui.codex_enemy.fusion_stages" if kind == "fusion" else "ui.codex_enemy.stages", {"stages": ", ".join(PackedStringArray(stage_nums))}))
	for line: String in lines:
		var l := UiKit.wrap_label(line, 15, UiKit.TEXT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		col.add_child(l)
	lst.add_child(UiKit.wrap_label(UiKit.T("ui.codex_enemy.scale_note"), 12, UiKit.MUTED))
	lst.add_child(UiKit.label(UiKit.T("ui.codex_detail.special"), 18, UiKit.CYAN))
	var traits: Array[String] = []
	var fp: Array = entry.footprint
	traits.append(UiKit.T("ui.codex_detail.footprint", {"w": int(fp[0]), "h": int(fp[1])}))
	if bool(entry.boss):
		traits.append(UiKit.T("ui.codex_enemy.boss"))
	if bool(entry.flying):
		traits.append(UiKit.T("ui.codex_detail.flying"))
	elif bool(entry.water):
		traits.append(UiKit.T("ui.codex_detail.water_access"))
	if int(entry.aoe) > 0:
		traits.append(UiKit.T("ui.codex_detail.aoe"))
	if float(entry.evade) > 0.0:
		traits.append(UiKit.T("ui.codex_enemy.evade", {"pct": int(round(float(entry.evade) * 100.0))}))
	if int(entry.chase) > 1:
		traits.append(UiKit.T("ui.codex_enemy.chase"))
	if kind == "fusion":
		traits.append(UiKit.T("ui.codex_detail.duration", {"duration": BattleState.fusion_duration(ids.size()), "cooldown": BattleState.fusion_cooldown_for(ids.size())}))
	for t: String in traits:
		var tl := UiKit.wrap_label("・" + t, 14, UiKit.TEXT)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		lst.add_child(tl)
	lst.add_child(UiKit.label(UiKit.T("技能"), 18, UiKit.CYAN))
	var eskills: Array = entry.get("skills", [])
	if eskills.is_empty():
		lst.add_child(UiKit.wrap_label(UiKit.T("ui.codex_enemy.no_skill"), 14, UiKit.MUTED))
	for sk: Dictionary in eskills:
		var sinfo: Dictionary = sk.info
		var card := UiKit.panel(Color("0c1424"), color.darkened(0.3), 6)
		lst.add_child(card)
		var scol := VBoxContainer.new()
		scol.add_theme_constant_override("separation", 2)
		card.add_child(scol)
		var sname := UiKit.label(UiKit.T("ui.skill_button", {"name": GameData.skill_name(str(sk.id)), "cost": int(sinfo.get("cost", 0)), "range": int(sinfo.get("rng", 0))}) + "　" + GameData.element_name(str(sinfo.get("element", entry.element))), 17, color)
		sname.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		scol.add_child(sname)
		var seff := GameData.skill_effect_text(str(sk.id), sinfo)
		if seff != "":
			var sdesc := UiKit.wrap_label(seff, 14, UiKit.TEXT)
			sdesc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			scol.add_child(sdesc)

func _codex_reactions(lst: VBoxContainer) -> void:
	lst.add_child(UiKit.wrap_label(UiKit.T("ui.codex_zone_side"), 13, UiKit.CYAN))
	for key: String in GameData.REACTIONS:
		var r: Dictionary = GameData.REACTIONS[key]
		var parts: Array = key.split("+")
		var sub := "%s + %s:%s" % [GameData.element_name(str(parts[0])), GameData.element_name(str(parts[1])), GameData.reaction_desc(key)]
		_codex_row(lst, GameData.reaction_name(key), sub, r.color, campaign.codex_reactions.has(key))

func _codex_elements(lst: VBoxContainer) -> void:
	lst.add_child(UiKit.label(UiKit.T("屬性相剋"), 16, UiKit.CYAN))
	lst.add_child(UiKit.wrap_label(UiKit.T("火 > 風 > 地 > 雷 > 水 > 火。攻擊剋制屬性的對手傷害 ×1.25,被剋制時 ×0.8。光屬性不受相剋影響,但與任何屬性連攜都有特殊效果。"), 14, UiKit.TEXT))
	lst.add_child(UiKit.label(UiKit.T("地形"), 16, UiKit.CYAN))
	for g: String in GameData.TERRAIN:
		var t: Dictionary = GameData.TERRAIN[g]
		var info := UiKit.T("移動消耗 {cost}", {"cost": int(t.cost)}) if not bool(t.block) else UiKit.T("不可通行")
		if str(t.element) != "":
			info += UiKit.T("・{name}屬性（同屬機體停留可獲得【地形共鳴】攻擊 +25%）", {"name": GameData.element_name(str(t.element))})
		if t.has("hazard"):
			info += "・" + UiKit.T("ui.terrain_hazard", {"damage": int(t.hazard)})
		if I18n.has_key("terrain." + str(t.id) + ".desc"):
			info += "・" + UiKit.T("terrain." + str(t.id) + ".desc")
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		lst.add_child(row)
		row.add_child(UiKit.icon_rect(UiKit.tex("res://assets/tiles/t_%s.png" % str(t.get("art", t.id))), Vector2(44, 44)))
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)
		row.add_child(col)
		col.add_child(UiKit.label(GameData.terrain_name(t), 15, UiKit.TEXT))
		col.add_child(UiKit.wrap_label(info, 12, UiKit.MUTED))
	lst.add_child(UiKit.label(UiKit.T("狀態異常"), 16, UiKit.CYAN))
	lst.add_child(UiKit.wrap_label(UiKit.T("暈眩:無法行動。減速:移動 -2。弱化:攻擊 ×0.7。視障:射程 -1。封技:無法使用技能。灼燒:每回合受 6 點傷害。強化:攻擊 ×1.3。"), 13, UiKit.TEXT))

## Series whose every item is still locked (sacred-beast sets before
## stage 11 / tower) stay completely hidden, tab included.
func _visible_series() -> Array:
	var out: Array = []
	for sid: String in GameData.series_list():
		var any_visible := false
		for id: String in GameData.EQUIP:
			if GameData.equip_series_id(id) == sid and not (GameData.equip_locked(id) and not campaign.is_armor_unlocked(id)):
				any_visible = true
				break
		if any_visible:
			out.append(sid)
	return out

func _codex_sets(lst: VBoxContainer) -> void:
	# Filter tabs are generated from the series data table: adding a series
	# entry in GameData.SERIES automatically adds its tab here.
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 8)
	lst.add_child(filters)
	var all_btn := UiKit.button(UiKit.T("ui.series_all"), "normal", Vector2(110, 38), 14)
	UiKit.set_selected(all_btn, codex_series_filter == "")
	all_btn.pressed.connect(func() -> void:
		codex_series_filter = ""
		_refresh())
	filters.add_child(all_btn)
	for sid: String in _visible_series():
		var b := UiKit.button(UiKit.T("{n}系列", {"n": GameData.series_name(sid)}), "normal", Vector2(150, 38), 14)
		UiKit.set_selected(b, codex_series_filter == sid)
		b.pressed.connect(func() -> void:
			codex_series_filter = sid
			_refresh())
		filters.add_child(b)
	for sid: String in _visible_series():
		if codex_series_filter != "" and codex_series_filter != sid:
			continue
		var s: Dictionary = GameData.series_def(sid)
		lst.add_child(UiKit.label(UiKit.T("{n}系列", {"n": GameData.series_name(sid)}), 18, s.color))
		lst.add_child(UiKit.wrap_label(GameData.series_desc(sid), 13, UiKit.TEXT))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		lst.add_child(row)
		for id: String in GameData.EQUIP:
			if GameData.equip_series_id(id) == sid:
				var col := VBoxContainer.new()
				col.add_theme_constant_override("separation", 0)
				row.add_child(col)
				var locked := GameData.equip_locked(id) and not campaign.is_armor_unlocked(id)
				col.add_child(UiKit.icon_rect(null if locked else UiKit.item_tex(id), Vector2(56, 56)))
				var nm := UiKit.label(UiKit.T("ui.armor_locked") if locked else GameData.item_name(id), 12, UiKit.DIM if locked else UiKit.TEXT)
				if locked and GameData.is_cas_item(id):
					nm.tooltip_text = UiKit.T("ui.cas_future")
				nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				col.add_child(nm)
				var style := "" if locked else GameData.item_style(id)
				if style != "":
					var sl := UiKit.label(style, 11, GameData.series_color(sid))
					sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
					col.add_child(sl)
		if sid == "cas":
			lst.add_child(UiKit.wrap_label(UiKit.T("ui.cas_future"), 13, UiKit.ORANGE_HI))
		lst.add_child(HSeparator.new())

# ======================================================================================
# Sortie tab
# ======================================================================================
func _build_sortie() -> void:
	campaign.ensure_recruit(sel_stage)
	var left := _frame(0, 0, 360, 594)
	left.add_child(UiKit.label(UiKit.T("作戰地圖"), 18, UiKit.CYAN))
	var stage_list := _scroll_in(left)
	stage_list.add_theme_constant_override("separation", 4)
	for i in range(GameData.stage_count()):
		var st := GameData.stage(i)
		var locked := i > campaign.unlocked
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 48)
		UiKit.style_button(b, "normal")
		UiKit.set_selected(b, i == sel_stage)
		b.disabled = locked
		b.pressed.connect(func() -> void: _select_stage(i))
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		UiKit.full(col)
		col.offset_left = 10
		col.offset_top = 6
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(col)
		col.add_child(UiKit.label(UiKit.T("ui.stage_title", {"i": i + 1, "n": GameData.stage_name(st) if not locked else UiKit.T("???")}), 16, UiKit.TEXT if not locked else UiKit.DIM))
		var status := UiKit.T("尚未開放")
		var sc := UiKit.DIM
		if not locked:
			if campaign.cleared.has(str(st.id)):
				status = UiKit.T("已通關・評價 {r}・{n} 回合", {"r": (campaign.cleared[str(st.id)] as Dictionary).rank, "n": (campaign.cleared[str(st.id)] as Dictionary).turns})
				var alv := campaign.alert_level(i)
				if alv > 0:
					status += "　" + UiKit.T("ui.alert_level", {"lv": alv})
					sc = UiKit.ORANGE_HI if alv == 1 else (UiKit.BAD if alv == 2 else (Color("c44aff") if alv == 3 else UiKit.GOLD))
				else:
					sc = UiKit.GOOD
				if campaign.has_badge(i):
					status += "　★"
				if campaign.has_overlord_badge(i):
					status += "　◆"
				if campaign.replay_capped(i):
					status += "　" + UiKit.T("ui.replay_capped_short")
					sc = UiKit.MUTED
			else:
				status = UiKit.T("未攻略")
				sc = UiKit.ORANGE_HI
		col.add_child(UiKit.label(status, 11, sc))
		stage_list.add_child(b)
	# Deployment preview (Chen): minimap marks each unit's starting
	# tile with a number; tapping a name highlights that tile.
	var deployed := campaign.deployment_for(sel_stage)
	var positions := campaign.deployment_positions(sel_stage)
	if deploy_highlight_id == "" or not positions.has(deploy_highlight_id):
		deploy_highlight_id = str(deployed[0]) if not deployed.is_empty() else ""
	# Chen layout: left column is only the stage 1-10 list; preview
	# sits bottom-right, integrated with the squad (see below).
	var preview_row := VBoxContainer.new()
	preview_row.add_theme_constant_override("separation", 4)
	preview_row.custom_minimum_size = Vector2(428, 0)
	var preview_left := VBoxContainer.new()
	preview_left.add_theme_constant_override("separation", 2)
	preview_row.add_child(preview_left)
	preview_left.add_child(UiKit.label(UiKit.T("ui.deploy_preview"), 15, UiKit.CYAN))
	var minimap := Control.new()
	minimap.custom_minimum_size = Vector2(428, 142)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_left.add_child(minimap)
	var stage_data := GameData.stage(sel_stage)
	var rows: Array = stage_data.get("map", [])
	var cols := GameData.map_width(rows)
	var highlight_id := deploy_highlight_id
	minimap.draw.connect(func() -> void:
		var cell := minf(minimap.size.x / float(maxi(cols, 1)), minimap.size.y / float(maxi(rows.size(), 1)))
		var origin := (minimap.size - Vector2(cell * cols, cell * rows.size())) * 0.5
		for y in range(rows.size()):
			for x in range(cols):
				var terr := GameData.terrain_at(rows, x, y)
				var rect := Rect2(origin + Vector2(x, y) * cell, Vector2(cell - 1.0, cell - 1.0))
				minimap.draw_rect(rect, Color(terr.get("color", Color.DARK_GRAY)))
		for e: Array in stage_data.get("enemies", []):
			var ep := origin + (Vector2(float(e[1]), float(e[2])) + Vector2(0.5, 0.5)) * cell
			minimap.draw_circle(ep, cell * 0.18, Color("ff4d4d"))
		for a: Array in stage_data.get("allies", []):
			var ap := origin + (Vector2(float(a[1]), float(a[2])) + Vector2(0.5, 0.5)) * cell
			minimap.draw_circle(ap, cell * 0.24, UiKit.GOLD)
		var font := minimap.get_theme_default_font()
		for i in range(deployed.size()):
			var uid := str(deployed[i])
			if not positions.has(uid):
				continue
			var pos: Vector2i = positions[uid]
			var center := origin + (Vector2(pos) + Vector2(0.5, 0.5)) * cell
			var selected := uid == highlight_id
			if selected:
				minimap.draw_rect(Rect2(origin + Vector2(pos) * cell, Vector2(cell, cell)), UiKit.ORANGE_HI, false, 3.0)
				minimap.draw_circle(center, cell * 0.48, Color(1.0, 0.63, 0.3, 0.35))
			minimap.draw_circle(center, cell * (0.42 if selected else 0.34), UiKit.CYAN if not selected else UiKit.ORANGE_HI)
			minimap.draw_string(font, center + Vector2(-cell * 0.5, cell * 0.22), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, cell, maxi(10, int(cell * 0.62)), Color("08101e")))
	var legend := VBoxContainer.new()
	legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.add_theme_constant_override("separation", 3)
	preview_row.add_child(legend)
	legend.add_child(UiKit.wrap_label(UiKit.T("ui.deploy_preview_hint"), 11, UiKit.MUTED))
	var legend_grid := GridContainer.new()
	legend_grid.columns = 3
	legend_grid.add_theme_constant_override("h_separation", 6)
	legend_grid.add_theme_constant_override("v_separation", 4)
	legend.add_child(legend_grid)
	for i in range(deployed.size()):
		var uid2 := str(deployed[i])
		var pos2: Vector2i = positions.get(uid2, Vector2i.ZERO)
		var lb := UiKit.button(UiKit.T("ui.deploy_position", {"n": i + 1, "name": GameData.unit_name(uid2), "x": pos2.x + 1, "y": pos2.y + 1}), "normal", Vector2(0, 26), 11)
		UiKit.set_selected(lb, uid2 == deploy_highlight_id, "normal")
		lb.pressed.connect(func() -> void:
			deploy_highlight_id = uid2
			_refresh())
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.custom_minimum_size = Vector2(0, 32)
		lb.clip_text = true
		legend_grid.add_child(lb)
	var right := _frame(370, 0, 878, 594)
	right.add_theme_constant_override("separation", 3)
	var st := campaign.stage_for_battle(sel_stage)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(0, 0)
	info.add_theme_constant_override("separation", 2)
	right.add_child(info)
	info.add_child(UiKit.wrap_label(UiKit.T("ui.stage_title", {"i": sel_stage + 1, "n": GameData.stage_name(st)}), 22, UiKit.ORANGE_HI))
	info.add_child(UiKit.wrap_label(GameData.stage_summary(st), 13, UiKit.TEXT))
	info.add_child(UiKit.wrap_label(UiKit.T("ui.goal", {"value": GameData.stage_goal(st)}), 14, UiKit.GOLD))
	var rw: Array = []
	for id: String in (st.reward as Dictionary):
		rw.append("%s x%d" % [GameData.item_name(id), int((st.reward as Dictionary)[id])])
	info.add_child(UiKit.wrap_label(UiKit.T("ui.first_clear_reward", {"items": "、".join(PackedStringArray(rw))}), 11, UiKit.MUTED))
	# Rank rewards B/A/S (rarity ladder, S rarest): reaching a rank pays
	# its tier whenever achieved; improving pays the difference.
	var rr_parts: Array = []
	for rnk: String in GameData.RANK_ORDER:
		var tier: Dictionary = GameData.rank_reward_tier(sel_stage, rnk)
		var items: Array = []
		for id2: String in tier:
			items.append("%s x%d" % [GameData.item_name(id2), int(tier[id2])])
		var mark := "✓" if GameData.RANK_ORDER.find(campaign.rank_reward_claimed(sel_stage)) >= GameData.RANK_ORDER.find(rnk) else ""
		rr_parts.append("%s%s %s" % [mark, rnk, "+".join(PackedStringArray(items))])
	info.add_child(UiKit.wrap_label(UiKit.T("ui.rank_rewards", {"items": "　".join(PackedStringArray(rr_parts))}), 11, UiKit.GOLD))
	if sel_stage == 9:
		var chapter_names := ["第一章・救援幻狐", "第二章・封印錨點", "第三章・劍豪決鬥", "第四章・三錨點共鳴"]
		var dots := ""
		for di in range(3):
			dots += "●" if di < campaign.seal_progress() else "○"
		info.add_child(UiKit.wrap_label(UiKit.T("中層封印 {n}/3", {"n": campaign.seal_progress()}) + " " + dots + "　" + UiKit.T(chapter_names[campaign.seal_chapter_current() - 1]), 13, UiKit.GOLD))
		if campaign.seal_done():
			var mode_row := HBoxContainer.new()
			mode_row.add_theme_constant_override("separation", 6)
			info.add_child(mode_row)
			mode_row.add_child(UiKit.label(UiKit.T("自由重刷：自選模式"), 11, UiKit.CYAN))
			for mi in range(1, 5):
				var mb := UiKit.button(UiKit.T(["救援模式", "錨點佔領模式", "劍豪決鬥模式", "三錨點共鳴模式"][mi - 1]), "normal", Vector2(0, 30), 11)
				UiKit.set_selected(mb, campaign.s10_free_mode == mi, "normal")
				mb.pressed.connect(func() -> void:
					campaign.s10_free_mode = mi
					campaign.save()
					_refresh())
				mode_row.add_child(mb)
	if campaign.replay_limit(sel_stage) >= 0 and campaign.is_replay(sel_stage) and not (sel_stage == 9 and campaign.seal_done()):
		if campaign.replay_capped(sel_stage):
			info.add_child(UiKit.wrap_label(UiKit.T("ui.replay_capped", {"n": campaign.replay_limit(sel_stage)}), 12, UiKit.ORANGE_HI))
		else:
			info.add_child(UiKit.wrap_label(UiKit.T("ui.replay_remaining", {"n": campaign.replays_remaining(sel_stage)}), 11, UiKit.MUTED))
	if str(st.get("codex_reward", "")) != "":
		info.add_child(UiKit.wrap_label(UiKit.T("ui.codex_reward"), 12, UiKit.GOLD))
	if not campaign.cleared.has(str(st.id)):
		var hints: Array = []
		for h: Dictionary in GameData.first_clear_unlock_preview(sel_stage):
			hints.append(UiKit.T(str(h.key), h.params))
		if not hints.is_empty():
			info.add_child(UiKit.wrap_label(UiKit.T("ui.unlock_preview", {"items": "、".join(PackedStringArray(hints))}), 11, UiKit.CYAN))
	if str(st.get("recruit_before", "")) != "" and not campaign.roster.has(str(st.recruit_before)):
		info.add_child(UiKit.wrap_label(UiKit.T("ui.recruit_before", {"name": GameData.unit_name(str(st.recruit_before))}), 12, UiKit.CYAN))
	var alv2 := campaign.alert_level(sel_stage)
	var alert_color := UiKit.GOOD
	if alv2 == 1 or campaign.is_replay(sel_stage):
		alert_color = UiKit.ORANGE_HI
	if alv2 == 2:
		alert_color = UiKit.BAD
	elif alv2 == 3:
		alert_color = Color("c44aff")
	elif alv2 >= 4:
		alert_color = UiKit.GOLD
	info.add_child(UiKit.wrap_label(UiKit.T("ui.alert_clears", {"n": campaign.replay_count(sel_stage)}) + "　" + (UiKit.T("ui.alert_level", {"lv": alv2}) if alv2 > 0 else UiKit.T("ui.alert_none")) + ("　★ " + UiKit.T("ui.conqueror_badge") if campaign.has_badge(sel_stage) else "") + ("　◆ " + UiKit.T("ui.zi_overlord_badge") if campaign.has_overlord_badge(sel_stage) else "") + "　" + UiKit.T("ui.difficulty_replay" if campaign.is_replay(sel_stage) else "ui.difficulty_first"), 11, alert_color))
	if sel_stage < 9:
		info.add_child(UiKit.wrap_label(UiKit.T("ui.alert_rule_" + str(maxi(1, alv2))), 11, alert_color))
	var feats: Array = []
	var feat_names := {"combo": "feature.combo", "pair": "feature.pair", "triple": "feature.triple", "quad": "feature.quad", "zones": "feature.zones", "terrain": "feature.terrain", "awaken": "feature.awaken", "enemy_fusion": "feature.enemy_fusion"}
	for f: String in st.features:
		feats.append(UiKit.T(str(feat_names.get(f, f))))
	info.add_child(UiKit.wrap_label(UiKit.T("ui.stage_system", {"items": "、".join(PackedStringArray(feats))}), 11, UiKit.MUTED))
	right.add_child(HSeparator.new())
	# Bottom-right integration (Chen): left half enlarged deployment
	# preview + coordinate buttons, right half squad avatar cards +
	# orange sortie button.
	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 10)
	bottom_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(bottom_row)
	var preview_panel := UiKit.panel(Color(0.05, 0.09, 0.16, 0.9), UiKit.BORDER, 8)
	preview_panel.custom_minimum_size = Vector2(444, 0)
	preview_panel.add_child(preview_row)
	bottom_row.add_child(preview_panel)
	var squad_col := VBoxContainer.new()
	squad_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	squad_col.add_theme_constant_override("separation", 4)
	bottom_row.add_child(squad_col)
	var limit := campaign.deploy_limit(sel_stage)
	squad_col.add_child(UiKit.label(UiKit.T("ui.deploy_count", {"count": campaign.deployment_for(sel_stage).size(), "limit": limit}), 14, UiKit.CYAN))
	var formation_id := campaign.formation_for_stage(sel_stage)
	if formation_id != "":
		squad_col.add_child(UiKit.wrap_label(UiKit.T("ui.formation_active", {"name": GameData.formation_name(formation_id), "desc": GameData.formation_desc(formation_id)}), 12, UiKit.GOLD))
	else:
		squad_col.add_child(UiKit.wrap_label(UiKit.T("ui.formation_none"), 12, UiKit.DIM))
	var captured_id := campaign.captured_unit(sel_stage)
	if captured_id != "":
		squad_col.add_child(UiKit.wrap_label(UiKit.T("ui.captured_notice", {"name": GameData.unit_name(captured_id)}), 12, UiKit.BAD))
	# Chen 版面：右下右半編成頭像卡＋橙色出擊按鈕（按鈕在卡片下方）。
	var go := UiKit.button(UiKit.T("出擊!"), "primary", Vector2(0, 52), 24)
	# Chen 2026-12-22: squad may be cleared to 0/limit, but sortie
	# requires at least 1 deployed unit — disable + explain in 5 langs.
	go.disabled = not campaign.can_sortie(sel_stage)
	go.pressed.connect(func() -> void:
		campaign.save()
		sortie.emit(sel_stage))
	# 編成頭像卡：右半寬度一排 3 張、往下排，格寬平均分配不溢出；
	# 未來機體變多時上下滑動。
	var chips_scroll := DragScroll.new()
	chips_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	squad_col.add_child(chips_scroll)
	var chips_margin := MarginContainer.new()
	chips_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chips_margin.add_theme_constant_override("margin_right", 22)
	chips_scroll.add_child(chips_margin)
	var chips := GridContainer.new()
	chips.columns = 3
	chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chips.add_theme_constant_override("h_separation", 8)
	chips.add_theme_constant_override("v_separation", 8)
	chips_margin.add_child(chips)
	var chip_count := 0
	for id: String in GameData.PLAYER_ORDER:
		if not campaign.roster.has(id):
			continue
		var b := Button.new()
		# 等寬自適應：不寫死格寬，5 欄平均分容器寬，任何尺寸不溢出。
		b.custom_minimum_size = Vector2(0, 50)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiKit.style_button(b, "normal")
		UiKit.set_selected(b, campaign.squad.has(id), "normal")
		if id == captured_id:
			b.disabled = true
		b.pressed.connect(func() -> void:
			deploy_highlight_id = id
			campaign.toggle_squad(id, sel_stage)
			campaign.save()
			_refresh())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		UiKit.full(row)
		row.offset_left = 6
		row.offset_right = -6
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		row.add_child(UiKit.unit_icon(UiKit.unit_tex(id), Vector2(32, 32)))
		var spawn_no := deployed.find(id)
		var name_lbl := UiKit.label(GameData.unit_name(id) + (("　#" + str(spawn_no + 1)) if spawn_no >= 0 else "") + ("　" + UiKit.T("ui.captured_tag") if id == captured_id else ""), 11, UiKit.BAD if id == captured_id else UiKit.TEXT)
		name_lbl.clip_text = true
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(name_lbl)
		chips.add_child(b)
		chip_count += 1
	# 補隱形佔位到 3 的倍數：機體不足一排時格子仍各佔 1/3 平均寬，
	# 不會被拉寬；整排寬 = 容器寬，任何尺寸不溢出。
	while chip_count % 3 != 0:
		var spacer := Control.new()
		spacer.custom_minimum_size = Vector2(0, 50)
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chips.add_child(spacer)
		chip_count += 1
	if deployed.is_empty():
		var empty_hint := UiKit.wrap_label(UiKit.T("ui.deploy_empty"), 13, UiKit.BAD)
		empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		squad_col.add_child(empty_hint)
	squad_col.add_child(go)
