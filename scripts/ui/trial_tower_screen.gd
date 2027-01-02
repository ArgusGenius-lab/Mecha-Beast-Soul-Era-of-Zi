class_name TrialTowerScreen
extends Control
## Strategic layer for "AI Firewall Breach": three 3x3 tactical matrices.
## Battles continue to use the existing BattleScreen/BattleState pipeline.

signal sortie(region: int, node_index: int)
signal to_command_center

var campaign: Campaign
var region := 0
var _content: Control
var _region_buttons: Array[Button] = []
var _node_buttons: Array[Button] = []
var _title: Label
var _status: Label
var _protocol: Label
var _language_button: Button
var _back_button: Button
var _locale_refresh_pending := false
var _locale_dirty := false

func setup(c: Campaign, region_index: int = 0) -> void:
	campaign = c
	region = clampi(region_index, 0, GameData.TRIAL_TOWER.size() - 1)

func _ready() -> void:
	UiKit.full(self)
	I18n.locale_changed.connect(_on_locale_changed)
	var bg := TextureRect.new()
	bg.texture = UiKit.tex("res://assets/ui/bg_camp.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(bg)
	add_child(bg)
	var shade := ColorRect.new()
	shade.color = Color(0.01, 0.04, 0.09, 0.5)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(shade)
	add_child(shade)
	_build_header()
	_content = Control.new()
	UiKit.at(_content, 32, 84, 1216, 612)
	add_child(_content)
	_refresh()

func _build_header() -> void:
	var head := UiKit.header_panel(Color("0b1424"))
	UiKit.at(head, 0, 0, 1280, 64)
	add_child(head)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiKit.header_separation())
	head.add_child(row)
	_title = UiKit.label(UiKit.T("trial.title"), 24, UiKit.ORANGE_HI)
	_title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title.custom_minimum_size.x = 360
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.add_child(_title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_back_button = UiKit.header_button(UiKit.T("ui.back_command_center"), "back")
	UiKit.connect_header(_back_button, "back", func() -> void:
		campaign.save()
		to_command_center.emit())
	row.add_child(_back_button)
	_language_button = UiKit.header_button(I18n.locale_label(), "language")
	UiKit.connect_header(_language_button, "language", func() -> void: I18n.cycle_locale())
	row.add_child(_language_button)

func _on_locale_changed(_locale: String) -> void:
	_locale_dirty = true
	if is_inside_tree() and not _locale_refresh_pending:
		_locale_refresh_pending = true
		_refresh_locale_content.call_deferred()

func _refresh_locale_content() -> void:
	_locale_refresh_pending = false
	if not _locale_dirty:
		return
	_locale_dirty = false
	if is_instance_valid(_title):
		_title.text = UiKit.T("trial.title")
	if is_instance_valid(_back_button):
		_back_button.text = UiKit.T("ui.back_command_center")
	if is_instance_valid(_language_button):
		_language_button.text = I18n.locale_label()
	_refresh()

func _refresh() -> void:
	if not is_instance_valid(_content):
		return
	UiKit.clear(_content)
	_node_buttons.clear()
	_region_buttons.clear()
	var data: Dictionary = GameData.TRIAL_TOWER[region]
	var top := UiKit.panel(Color(0.04, 0.08, 0.15, 0.95), UiKit.CYAN, 10)
	UiKit.at(top, 0, 0, 1216, 92)
	_content.add_child(top)
	var top_row := VBoxContainer.new()
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(top_row)
	_status = UiKit.wrap_label(_status_text(), 15, UiKit.TEXT)
	top_row.add_child(_status)
	_protocol = UiKit.wrap_label(_protocol_text(), 13, UiKit.GOLD)
	top_row.add_child(_protocol)
	var region_row := HBoxContainer.new()
	region_row.add_theme_constant_override("separation", 10)
	UiKit.at(region_row, 0, 104, 1216, 48)
	_content.add_child(region_row)
	for r in range(GameData.TRIAL_TOWER.size()):
		var region_open := campaign.trial_region_unlocked(r)
		var rb := UiKit.button(UiKit.T("trial.region", {"n": r + 1}) if region_open else UiKit.T("trial.region", {"n": r + 1}) + " " + UiKit.T("trial.node_locked"), "primary" if r == region else "tab", Vector2(260, 44), 16)
		rb.disabled = not region_open
		rb.pressed.connect(func() -> void:
			region = r
			_refresh())
		region_row.add_child(rb)
		_region_buttons.append(rb)
	var board := UiKit.panel(Color(0.03, 0.06, 0.12, 0.97), UiKit.BORDER, 10)
	UiKit.at(board, 0, 164, 720, 420)
	_content.add_child(board)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	UiKit.at(grid, 30, 28, 660, 364)
	board.add_child(grid)
	for i in range(9):
		var node: Dictionary = data.nodes[i]
		var unlocked := campaign.trial_node_available(region, i)
		var cleared := campaign.trial_node_cleared(region, i)
		var adjacent := campaign.trial_node_adjacent(region, i)
		var label := _node_text(node, i, cleared, unlocked)
		var b := UiKit.button(label, "good" if cleared else ("primary" if unlocked and adjacent else "normal"), Vector2(206, 112), 14)
		b.disabled = not unlocked
		b.pressed.connect(func() -> void: _select_node(i))
		grid.add_child(b)
		_node_buttons.append(b)
	var side := UiKit.panel(Color(0.04, 0.08, 0.15, 0.96), UiKit.GOLD, 10)
	UiKit.at(side, 744, 164, 472, 420)
	_content.add_child(side)
	var sv := VBoxContainer.new()
	sv.alignment = BoxContainer.ALIGNMENT_CENTER
	sv.add_theme_constant_override("separation", 10)
	side.add_child(sv)
	sv.add_child(UiKit.label(UiKit.T(str(data.title_key)), 24, UiKit.GOLD))
	sv.add_child(UiKit.wrap_label(UiKit.T("trial.matrix_help"), 15, UiKit.TEXT))
	var line := UiKit.wrap_label(UiKit.T("trial.line_progress", {"count": campaign.trial_line_count(region)}), 15, UiKit.CYAN)
	sv.add_child(line)
	var support := UiKit.wrap_label(_support_text(), 14, UiKit.MUTED)
	sv.add_child(support)
	var boss := UiKit.panel(Color(0.12, 0.05, 0.08, 0.95), UiKit.BAD, 8)
	sv.add_child(boss)
	var bv := VBoxContainer.new()
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	boss.add_child(bv)
	bv.add_child(UiKit.label(UiKit.T("trial.guardian_title", {"n": (region + 1) * 10}), 21, UiKit.BAD))
	bv.add_child(UiKit.wrap_label(_boss_text(), 13, UiKit.TEXT))
	var fight := UiKit.button(UiKit.T("trial.challenge_guardian"), "primary", Vector2(0, 50), 16)
	fight.disabled = not campaign.trial_guardian_available(region)
	fight.pressed.connect(func() -> void: sortie.emit(region, 9))
	bv.add_child(fight)
	var footer := UiKit.wrap_label(UiKit.T("trial.ai_counter_hint"), 13, UiKit.DIM)
	UiKit.at(footer, 0, 592, 1216, 40)
	_content.add_child(footer)

func _select_node(index: int) -> void:
	if not campaign.trial_node_available(region, index):
		return
	if not campaign.trial_node_adjacent(region, index) and not campaign.trial_node_cleared(region, index):
		return
	sortie.emit(region, index)

func _node_text(node: Dictionary, index: int, cleared: bool, unlocked: bool) -> String:
	var state := UiKit.T("trial.node_cleared") if cleared else (UiKit.T("trial.node_ready") if unlocked else UiKit.T("trial.node_locked"))
	return "%s\n%s\n%s" % [UiKit.T("trial.node", {"n": index + 1}), UiKit.T(str(node.type_key)), state]

func _status_text() -> String:
	return UiKit.T("trial.status", {"region": region + 1, "cleared": campaign.trial_cleared_count(region), "disabled": campaign.trial_disabled_count(region)})

func _protocol_text() -> String:
	var data: Dictionary = GameData.TRIAL_TOWER[region]
	return UiKit.T("trial.protocol", {"name": UiKit.T(str(data.protocol_key)), "reverse": UiKit.T("trial.reverse_ready") if campaign.trial_terminal_ready(region) else UiKit.T("trial.reverse_pending")})

func _support_text() -> String:
	var supports: Array = campaign.trial_supports(region)
	if supports.is_empty():
		return UiKit.T("trial.support_none")
	var labels: Array[String] = []
	for key: String in supports:
		labels.append(UiKit.T(key))
	return UiKit.T("trial.supports", {"items": ", ".join(PackedStringArray(labels))})

func _boss_text() -> String:
	var data: Dictionary = GameData.TRIAL_TOWER[region]
	var remaining := []
	for part: Dictionary in data.boss_parts:
		if not campaign.trial_disabled_parts(region).has(str(part.id)):
			remaining.append(UiKit.T(str(part.name_key)))
	if remaining.is_empty():
		return UiKit.T(str(data.boss_name_key))
	return UiKit.T("trial.guardian_status", {"name": UiKit.T(str(data.boss_name_key)), "parts": ", ".join(PackedStringArray(remaining))})
