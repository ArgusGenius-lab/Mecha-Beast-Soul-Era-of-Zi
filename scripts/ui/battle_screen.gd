class_name BattleScreen
extends Control
const DragScroll := preload("res://scripts/ui/drag_scroll_container.gd")
## The battle HUD and input flow: select -> move -> choose an action -> pick a target.

signal finished(result: String, data: Dictionary)
signal quit_to_camp
signal quit_to_title

const T := GameData.TILE
const MAP_POS := Vector2(24, 80)
const MAP_AREA_SIZE := Vector2(780, 576)
# Range colors (Chen 2026-12-22): player move blue, player attack vivid
# magenta, enemy move orange, enemy attack red -- all clearly distinct.
const PLAYER_MOVE_FILL := Color(0.15, 0.65, 1.0, 0.48)
const PLAYER_MOVE_ANCHOR_FILL := Color(0.15, 0.65, 1.0, 0.72)
const PLAYER_MOVE_OUTLINE := Color(0.45, 0.85, 1.0, 0.95)
const PLAYER_ATTACK_FILL := Color(1.0, 0.10, 0.85, 0.42)
const PLAYER_ATTACK_SHAPE_FILL := Color(1.0, 0.05, 0.65, 0.62)
const PLAYER_ATTACK_OUTLINE := Color(1.0, 0.35, 1.0, 0.98)
const ENEMY_MOVE_FILL := Color(1.0, 0.55, 0.05, 0.38)
const ENEMY_MOVE_OUTLINE := Color(1.0, 0.65, 0.10, 0.70)
const ENEMY_ATTACK_FILL := Color(1.0, 0.12, 0.16, 0.32)
const ENEMY_ATTACK_OUTLINE := Color(1.0, 0.25, 0.28, 0.98)
const ENEMY_ATTACK_DEEP_OUTLINE := Color(0.55, 0.02, 0.05, 0.98)

var campaign: Campaign
var stage_index := 0
var state: BattleState
var view: BattleView
var selected: BattleUnit = null
var inspect: BattleUnit = null
var mode := "idle"   # idle, move, action, attack, skill_target, combo_target
var menu_page := "main"   # main, skill, combo, fuse
var pending: Dictionary = {}
var busy := false
var over := false
var log_lines: Array = []
var hover_tile := Vector2i(-1, -1)
var hover_point := Vector2(-999, -999) # precise tap/hover in tile coords
var inspect_tile := Vector2i(-1, -1)  # clicked empty tile (Chen 2026-12-21)

var _top: Control
var _turn_label: Label
var _goal_label: Label
var _res_label: Label
var _end_button: Button
var _speed_button: Button
var _enemy_step_attacked := false
var _panel_info: VBoxContainer
var _panel_actions: VBoxContainer
var _log_label: RichTextLabel
var _overlay: Control
var _banner_layer: Control
var _hud_group: Control
var _story_dialogue: StoryDialogue = null
var _story_enabled := true
var _battle_generation := 0
# Beginner strong guide (Chen 2026-12-29): stage 1, first attempt,
# hints on, tutorial not completed. Steps lock every other tile so a
# zero-experience player always experiences select -> move -> undo ->
# move -> attack/kill -> inspect enemy range -> end turn, then turn 2
# is free. Skip button and the pause toggle are always an exit.
var _tutorial_step := ""  # s1: select..end; s2 fusion: fuse_select, fuse_rules, fuse_menu, fuse_pick, fuse_move, fuse_note, fuse_explain
var _guide_bar: Control
var _guide_label: Label
var _guide_voice_step := ""
var _mid_events: Array = []
var _mid_fired: Dictionary = {}
var _mid_playing := false
var _initial_enemies := 0
var _initial_turrets := 0
var _end_flash_tween: Tween = null
var trial_context: Dictionary = {}

func setup(c: Campaign, index: int) -> void:
	campaign = c
	stage_index = index
	trial_context = {}

func setup_trial(c: Campaign, index: int, context: Dictionary) -> void:
	campaign = c
	stage_index = index
	trial_context = context.duplicate(true)

func _map_tile_size(stage: Dictionary) -> float:
	var width := maxi(1, GameData.stage_width(stage))
	var height := maxi(1, GameData.stage_height(stage))
	return minf(float(T), minf(MAP_AREA_SIZE.x / float(width), MAP_AREA_SIZE.y / float(height)))

func _ready() -> void:
	I18n.locale_changed.connect(_on_locale_changed)
	UiKit.full(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	_start()

# ---- construction -------------------------------------------------------------
func _on_locale_changed(_locale: String) -> void:
	# Unit display names are cached at build time; recompute them so a
	# mid-battle language switch updates every visible name.
	if state != null:
		for u: BattleUnit in state.units:
			if u.is_fused():
				u.display_name = GameData.fusion_name(u.leaf_ids(), u.side == "enemy")
				u.fusion_name = u.display_name
			else:
				u.display_name = GameData.unit_name(u.base_id)
	# Rebuild static HUD labels (stage title, goal, buttons) in the new locale.
	var selected_before := selected
	var inspect_before := inspect
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	_build()
	selected = selected_before
	inspect = inspect_before
	if _log_label != null:
		_log_label.text = "\n".join(PackedStringArray(log_lines))
	if view != null and state != null:
		view.set_state(state)
	_refresh_all()

func _build() -> void:
	if _end_flash_tween != null:
		_end_flash_tween.kill()
		_end_flash_tween = null
	var bg := TextureRect.new()
	bg.texture = UiKit.tex("res://assets/ui/bg_battle.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(bg)
	add_child(bg)
	if bg.texture == null:
		var solid := ColorRect.new()
		solid.color = UiKit.BG
		UiKit.full(solid)
		solid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(solid)
		move_child(solid, 0)
	_hud_group = Control.new()
	UiKit.full(_hud_group)
	_hud_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_group)
	# top bar
	var top := UiKit.header_panel(Color("0e1627"))
	UiKit.at(top, 0, 0, 1280, 64)
	_hud_group.add_child(top)
	_top = top
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	top.add_child(row)
	var title_box := VBoxContainer.new()
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.add_theme_constant_override("separation", 0)
	row.add_child(title_box)
	var stage := campaign.stage_for_battle(stage_index) if campaign != null else GameData.stage(stage_index)
	title_box.custom_minimum_size.x = 280
	var stage_label := UiKit.label(UiKit.T("ui.stage_title", {"i": stage_index + 1, "n": GameData.stage_name(stage)}), 20, UiKit.ORANGE_HI)
	stage_label.clip_text = true
	stage_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	title_box.add_child(stage_label)
	_turn_label = UiKit.label("", 14, UiKit.CYAN)
	title_box.add_child(_turn_label)
	var goal_box := VBoxContainer.new()
	goal_box.alignment = BoxContainer.ALIGNMENT_CENTER
	goal_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	goal_box.add_theme_constant_override("separation", 0)
	row.add_child(goal_box)
	goal_box.add_child(UiKit.label(UiKit.T("作戰目標"), 12, UiKit.DIM))
	_goal_label = UiKit.label(GameData.stage_goal(stage), 15, UiKit.TEXT)
	_goal_label.clip_text = true
	_goal_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	goal_box.add_child(_goal_label)
	_res_label = UiKit.label("", 15, UiKit.CYAN)
	row.add_child(_res_label)
	var compact := UiKit.ui_scale() > 1.0
	var help_btn := UiKit.button(UiKit.T("說明"), "normal", Vector2(92, 52) if compact else Vector2(72, 44))
	UiKit.touch_button(help_btn, 60.0)
	help_btn.pressed.connect(func() -> void:
		if not busy and not over and state.phase == "player":
			_show_briefing(false))
	row.add_child(help_btn)
	var menu_btn := UiKit.button(UiKit.T("暫停"), "normal", Vector2(92, 52) if compact else Vector2(72, 44))
	UiKit.touch_button(menu_btn, 60.0)
	menu_btn.pressed.connect(_open_pause)
	row.add_child(menu_btn)
	# 1x/2x presentation speed (Chen 2026-12-29), persisted in the
	# save; locked during the tutorial strong guide.
	_speed_button = UiKit.button("", "normal", Vector2(104, 52) if compact else Vector2(88, 44))
	UiKit.touch_button(_speed_button, 60.0)
	_speed_button.pressed.connect(func() -> void:
		if _tutorial_on():
			return
		SaveStore.set_battle_speed(1.0 if SaveStore.get_battle_speed() >= 1.5 else 2.0)
		_refresh_speed_button())
	row.add_child(_speed_button)
	_refresh_speed_button()
	_end_button = UiKit.button(UiKit.T("結束回合"), "primary", Vector2(156, 60) if compact else Vector2(130, 44), 17)
	UiKit.touch_button(_end_button, 60.0)
	_end_button.pressed.connect(_on_end_pressed)
	row.add_child(_end_button)
	# map
	var map_tile := _map_tile_size(stage)
	view = BattleView.new()
	_hud_group.add_child(view)
	view.set_tile_size(map_tile)
	var map_size := Vector2(GameData.stage_width(stage) * map_tile, GameData.stage_height(stage) * map_tile)
	var map_origin := MAP_POS + Vector2(0, maxf(0.0, (MAP_AREA_SIZE.y - map_size.y) * 0.5))
	view.position = map_origin
	var frame := Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.position = map_origin - Vector2(3, 3)
	frame.size = map_size + Vector2(6, 6)
	frame.draw.connect(func() -> void: frame.draw_rect(Rect2(Vector2.ZERO, frame.size), UiKit.BORDER, false, 3.0))
	_hud_group.add_child(frame)
	view.tile_clicked.connect(click_tile)
	view.tile_hovered.connect(_on_hover)
	view.cancelled.connect(cancel_action)
	# right panel
	var side := UiKit.panel(Color("0f192b"), UiKit.BORDER, 8)
	UiKit.at(side, 816, 80, 440, 576)
	_hud_group.add_child(side)
	var sv := VBoxContainer.new()
	sv.alignment = BoxContainer.ALIGNMENT_CENTER
	sv.add_theme_constant_override("separation", 8)
	side.add_child(sv)
	_panel_info = VBoxContainer.new()
	_panel_info.add_theme_constant_override("separation", 4)
	_panel_info.custom_minimum_size = Vector2(0, 214)
	sv.add_child(_panel_info)
	sv.add_child(HSeparator.new())
	var scroll := DragScroll.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sv.add_child(scroll)
	_panel_actions = VBoxContainer.new()
	_panel_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_actions.add_theme_constant_override("separation", 5)
	scroll.add_child(_panel_actions)
	# log
	var log_panel := UiKit.panel(Color("0e1627"), UiKit.BORDER, 6)
	UiKit.at(log_panel, 24, 662, 1232, 50)
	_hud_group.add_child(log_panel)
	_log_label = RichTextLabel.new()
	_log_label.bbcode_enabled = true
	_log_label.scroll_active = false
	_log_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_log_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_log_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_label.add_theme_font_size_override("normal_font_size", 14)
	_log_label.add_theme_color_override("default_color", UiKit.TEXT)
	_log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_panel.add_child(_log_label)
	_banner_layer = Control.new()
	UiKit.full(_banner_layer)
	_banner_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_banner_layer)
	_overlay = Control.new()
	UiKit.full(_overlay)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	# Guide bar over the map top; clicks pass through except Skip.
	_guide_bar = UiKit.panel(Color(0.03, 0.07, 0.14, 0.92), UiKit.GOLD, 8)
	UiKit.at(_guide_bar, 24, 78, 780, 82)
	_guide_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_guide_bar)
	var guide_row := HBoxContainer.new()
	guide_row.add_theme_constant_override("separation", 10)
	guide_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guide_bar.add_child(guide_row)
	_guide_label = UiKit.wrap_label("", 18, UiKit.TEXT)
	_guide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guide_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_guide_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guide_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide_row.add_child(_guide_label)
	var skip_btn := UiKit.button(UiKit.T("tutorial.skip"), "ghost", Vector2(132, 46), 15)
	skip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	skip_btn.pressed.connect(_skip_tutorial)
	guide_row.add_child(skip_btn)
	_guide_bar.visible = false
	_apply_hud_opacity()
	if not TuningStore.value_changed.is_connected(_on_tuning):
		TuningStore.value_changed.connect(_on_tuning)

func _on_tuning(id: String, _r: Variant, _a: Variant) -> void:
	if id == "ui.hud.opacity":
		_apply_hud_opacity()

func _apply_hud_opacity() -> void:
	var a := float(TuningStore.get_value("ui.hud.opacity", 0.94))
	for n: Node in [_top]:
		(n as Control).modulate.a = a

func _start() -> void:
	_battle_generation += 1
	TuningStore.begin_run(false)
	TuningStore.apply_boundary("NEXT_STAGE")
	var stage := campaign.stage_for_battle(stage_index)
	# Story plays on each stage's first clear attempt; stage 10 plays
	# each seal chapter's story until that chapter is cleared.
	_story_enabled = trial_context.is_empty() and (not campaign.cleared.has(str(stage.id)) or (stage_index == 9 and not campaign.seal_done()))
	state = BattleState.new()
	# Trial battles use fixed strength: no campaign alert stacking, no
	# tutorial guides, full enemy probabilities (not first-clear eased).
	var alert_lv := 0 if not trial_context.is_empty() else campaign.alert_level(stage_index)
	var boss_cas_list: Array = []
	if alert_lv > 0:
		var cas_pool := ["cas_falcon_wing", "cas_twin_cannon", "cas_shadow_cloak", "cas_particle_cannon", "cas_titan_launcher", "cas_nano_matrix"]
		# Prefer CAS sets the player cannot obtain yet; fill from the pool
		# so Lv.4 always fields two distinct sets.
		for cid: String in cas_pool:
			if not campaign.is_armor_unlocked(cid) and boss_cas_list.size() < int(GameData.alert_rule(alert_lv).boss_cas):
				boss_cas_list.append(cid)
		for cid2: String in cas_pool:
			if boss_cas_list.size() >= int(GameData.alert_rule(alert_lv).boss_cas):
				break
			if not boss_cas_list.has(cid2):
				boss_cas_list.append(cid2)
	var boss_cas := str(boss_cas_list[0]) if not boss_cas_list.is_empty() else ""
	# Stage 1 + stage 2 guides (Chen 2026-12-30): each runs on a
	# first play until the player dismisses that stage's guide or
	# turns the tutorial toggle off; skipping/finishing stage 1
	# never disables the stage-2 fusion guide.
	var want_tutorial := trial_context.is_empty() and stage_index == 0 \
		and SaveStore.wants_tutorial_guide(stage_index, alert_lv, campaign.is_replay(stage_index))
	var want_fusion_tutorial := trial_context.is_empty() and stage_index == 1 \
		and SaveStore.wants_tutorial_guide(stage_index, alert_lv, campaign.is_replay(stage_index))
	var enemy_scale := campaign.enemy_scale_for(stage_index)
	if not trial_context.is_empty():
		# Replay-strength base, +10% per region; each disabled guardian
		# part really weakens the guardian battle by 8%.
		enemy_scale = float(stage.get("replay_enemy_scale", stage.get("enemy_scale", 1.0))) * (1.0 + 0.1 * int(trial_context.get("region", 0)))
		if bool(trial_context.get("guardian", false)):
			enemy_scale *= 1.0 - 0.08 * (trial_context.get("disabled_parts", []) as Array).size()
	var battle_options := {"blueprints": campaign.unlocked_blueprints(), "alert_level": alert_lv, "boss_cas": boss_cas, "boss_cas_list": boss_cas_list, "enemy_scale": enemy_scale, "first_clear": trial_context.is_empty() and not campaign.is_replay(stage_index), "tutorial": want_tutorial, "fusion_tutorial": want_fusion_tutorial, "trial_context": trial_context.duplicate(true)}
	state.setup(stage, campaign.battle_roster(stage_index), int(Time.get_ticks_msec()) % 100000, battle_options)
	if not trial_context.is_empty():
		var protocol_key := str(GameData.TRIAL_TOWER[int(trial_context.get("region", 0))].protocol_key)
		_push_log(UiKit.T("trial.battle_context", {"protocol": UiKit.T(protocol_key), "node": int(trial_context.get("node", 0)) + 1}))
		var disabled: Array = trial_context.get("disabled_parts", [])
		if not disabled.is_empty():
			_push_log(UiKit.T("trial.boss_weakened", {"count": disabled.size()}))
	_mid_events = StoryDialogue.load_mid_events(stage_index, _story_chapter()) if _story_enabled else []
	_mid_fired = {}
	_initial_enemies = state.side_units("enemy").size()
	_initial_turrets = 0
	for eu: BattleUnit in state.side_units("enemy"):
		if eu.base_id == "defense_turret":
			_initial_turrets += 1
	_tutorial_step = ("fuse_select" if state.tutorial_guided_uid != 0 else "fuse_explain") if state.tutorial_active and state.tutorial_kind == "s2fusion" else ("select" if state.tutorial_active else "")
	if alert_lv == 1:
		_push_log(UiKit.T("battle.alert_lv1_warn", {"name": GameData.item_name(boss_cas)}))
	elif alert_lv == 2:
		_push_log(UiKit.T("battle.alert_lv2_warn"))
	elif alert_lv == 3:
		_push_log(UiKit.T("battle.alert_lv3_warn"))
	elif alert_lv >= 4:
		_push_log(UiKit.T("battle.alert_lv4_warn"))
	for su: BattleUnit in state.units:
		if su.structure:
			_push_log(UiKit.T("battle.supply_hint"))
			break
	state.event.connect(_on_event)
	view.set_state(state)
	view.speed_cap = 1.0 if state.tutorial_active else 0.0
	view.call_deferred("warm_up")
	state.begin_turn("player")
	_refresh_all()
	_play_start_story()

func _exit_tree() -> void:
	if TuningStore.has_method("end_run"):
		TuningStore.end_run()

# ---- events -------------------------------------------------------------------
func _on_event(kind: String, data: Dictionary) -> void:
	if kind in ["attack", "skill", "combo", "fuse", "defeat", "supply_destroyed", "overdrive"]:
		_enemy_step_attacked = true
	if kind == "cas_detached" and str(data.get("side", "")) == "player":
		campaign.return_detached_cas(str(data.get("unit_id", "")), str(data.get("item_id", "")))
		campaign.save()
	if kind == "log":
		_push_log(str(data.text))
		return
	view.on_event(kind, data)
	if kind == "crystal" or kind == "infuse":
		_refresh_top()

func _push_log(text: String) -> void:
	log_lines.append(text)
	if log_lines.size() > 40:
		log_lines.pop_front()
	var n := log_lines.size()
	var lines: Array = []
	if n >= 2:
		lines.append("[color=#6f86a8]%s[/color]" % str(log_lines[n - 2]))
	lines.append(str(log_lines[n - 1]))
	_log_label.text = "\n".join(PackedStringArray(lines))

func _wait_anim() -> void:
	# Time-based failsafe, not a frame count: the apex fusion cut-in runs
	# 2.0s (4.0s at the slowest animation speed), which a 240-frame guard
	# would cut short on a high-refresh display and unlock input mid-page.
	var deadline := Time.get_ticks_msec() + 12000
	await get_tree().process_frame
	while view.is_animating() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame

func _sleep(seconds: float) -> void:
	await get_tree().create_timer(seconds / view.speed()).timeout

# ---- beginner guide -----------------------------------------------------------
func _tutorial_on() -> bool:
	return _tutorial_step != "" and state != null and state.tutorial_active

func _guided_unit() -> BattleUnit:
	return state.get_unit(state.tutorial_guided_uid) if state != null else null

func _tutorial_target() -> BattleUnit:
	return state.get_unit(state.tutorial_target_uid) if state != null else null

func _skip_tutorial() -> void:
	_finish_tutorial()
	_refresh_all()

func _finish_tutorial() -> void:
	_tutorial_step = ""
	_guide_voice_step = ""
	if view != null:
		view.speed_cap = 0.0
	_refresh_speed_button()
	if state != null and state.tutorial_kind == "s2fusion":
		SaveStore.set_fusion_tutorial_completed(true)
	else:
		SaveStore.set_tutorial_completed(true)

func _refresh_guide() -> void:
	if _guide_bar == null:
		return
	_guide_bar.visible = _tutorial_on() and not over
	if not _guide_bar.visible:
		return
	var guided := _guided_unit()
	var gname := guided.display_name if guided != null else ""
	match _tutorial_step:
		"select":
			_guide_label.text = UiKit.T("tutorial.basics") + "\n" + UiKit.T("tutorial.step_select", {"name": gname})
		"move":
			_guide_label.text = UiKit.T("tutorial.step_move")
		"undo":
			_guide_label.text = UiKit.T("tutorial.step_undo")
		"move_again":
			_guide_label.text = UiKit.T("tutorial.step_move_again")
		"attack":
			_guide_label.text = UiKit.T("tutorial.step_attack")
		"inspect":
			_guide_label.text = UiKit.T("tutorial.step_inspect")
		"end":
			_guide_label.text = UiKit.T("tutorial.step_end")
		"fuse_select":
			_guide_label.text = UiKit.T("tutorial.fuse_intro") + "\n" + UiKit.T("tutorial.step_select", {"name": gname})
		"fuse_rules":
			_guide_label.text = UiKit.T("tutorial.fuse_time_limit", {"duration": BattleState.fusion_duration(2), "cooldown": BattleState.fusion_cooldown_for(2)})
		"fuse_menu":
			_guide_label.text = UiKit.T("tutorial.fuse_unmoved") + "\n" + UiKit.T("tutorial.fuse_menu")
		"fuse_pick":
			_guide_label.text = UiKit.T("tutorial.fuse_pick")
		"fuse_move":
			var fused := selected
			_guide_label.text = UiKit.T("tutorial.fuse_can_move") + ("\n" + UiKit.T("ui.fusion_turns", {"turns": fused.fuse_turns}) if fused != null and fused.is_fused() else "")
		"fuse_note", "fuse_explain":
			_guide_label.text = UiKit.T("tutorial.fuse_moved_note")
	# Guide lines speak in the system mechanical voice when the step
	# changes (Chen 2027-01-02); refreshes of the same step stay silent.
	# No sustained BGM duck here: the guide rides along with gameplay.
	if _tutorial_step != _guide_voice_step:
		_guide_voice_step = _tutorial_step
		AudioDirector.play_story_line("系統", false, _guide_label.text.length())

## Every controllable player unit has acted (protected ally excluded).
func _all_player_acted() -> bool:
	if state == null or state.phase != "player" or over:
		return false
	var any := false
	for u: BattleUnit in state.side_units("player"):
		if u.protected_ally:
			continue
		any = true
		if not u.acted or u.bonus_move_left > 0:
			return false
	return any

## End-turn foolproofing (Chen 2026-12-29): with hints on, the button
## flashes gold once everyone has acted (static highlight under
## reduced motion) and the turn waits for the player to press it;
## with hints off the old auto end-turn applies instead.
func _refresh_end_highlight() -> void:
	if _end_button == null:
		return
	var highlight := SaveStore.is_tutorial_hints_enabled() and not busy \
		and (_all_player_acted() or (_tutorial_on() and _tutorial_step == "end"))
	if highlight:
		if bool(TuningStore.get_value("ui.reduced_motion", false)):
			if _end_flash_tween != null:
				_end_flash_tween.kill()
				_end_flash_tween = null
			_end_button.modulate = Color(1.45, 1.18, 0.55)
		elif _end_flash_tween == null or not _end_flash_tween.is_running():
			_end_flash_tween = create_tween().set_loops()
			_end_flash_tween.tween_property(_end_button, "modulate", Color(1.45, 1.18, 0.55), 0.38)
			_end_flash_tween.tween_property(_end_button, "modulate", Color.WHITE, 0.38)
	else:
		if _end_flash_tween != null:
			_end_flash_tween.kill()
			_end_flash_tween = null
		_end_button.modulate = Color.WHITE

# ---- refresh ------------------------------------------------------------------
func _refresh_all() -> void:
	_refresh_top()
	_refresh_marks()
	_refresh_panel()
	_refresh_guide()

func _refresh_speed_button() -> void:
	if _speed_button == null:
		return
	var sp := int(SaveStore.get_battle_speed())
	_speed_button.text = UiKit.T("ui.battle_speed", {"speed": sp})
	_speed_button.disabled = _tutorial_on()

func _refresh_top() -> void:
	_refresh_speed_button()
	var limit := int(GameData.stage(stage_index).get("turn_limit", 0))
	var turn_text := UiKit.T("ui.turn", {"turn": state.turn})
	if limit > 0:
		turn_text += UiKit.T("ui.turn_limit", {"limit": limit})
	turn_text += "　" + (UiKit.T("我方行動") if state.phase == "player" else UiKit.T("敵方行動"))
	_turn_label.text = turn_text
	var parts: Array = []
	if state.has_feature("terrain"):
		parts.append(UiKit.T("ui.crystals", {"count": state.crystals}))
	if state.goal == "occupy":
		parts.append(UiKit.T("ui.occupy", {"count": state.hold_turns}))
	_res_label.text = "　".join(PackedStringArray(parts))
	_end_button.disabled = busy or state.phase != "player" or over \
		or (_tutorial_on() and _tutorial_step != "end")
	_refresh_end_highlight()

func _mark_unit_outline(u: BattleUnit, color: Color) -> void:
	for cell: Vector2i in state.occupied_cells(u):
		view.outlines[cell] = color

func _range_tiles(u: BattleUnit, radius: int) -> Array:
	var seen: Dictionary = {}
	var own := state.occupied_cells(u)
	var out: Array = []
	for cell: Vector2i in own:
		for q: Vector2i in state.tiles_within(cell, radius):
			if not seen.has(q) and not own.has(q):
				seen[q] = true
				out.append(q)
	return out

## Enemy whose ranges are previewed: the clicked (inspect) enemy stays
## pinned; hovering another enemy previews it temporarily. Targeting
## modes never preview, so player attack/skill aiming is undisturbed.
func _preview_enemy() -> BattleUnit:
	if state == null or busy or over or mode not in ["idle", "move", "action"]:
		return null
	var hu := state.unit_at(hover_tile) if state.in_bounds(hover_tile) else null
	if hu != null and hu.side == "enemy":
		return hu
	if inspect != null and inspect.alive and inspect.side == "enemy":
		return inspect
	return null

func _apply_enemy_range_preview() -> void:
	var enemy := _preview_enemy()
	if enemy == null:
		return
	var preview := state.enemy_range_preview(enemy)
	var attack: Dictionary = preview.attack
	var move: Dictionary = preview.move
	for p2: Vector2i in move:
		if not attack.has(p2):
			view.underlay_fills[p2] = ENEMY_MOVE_FILL
			view.underlay_outlines[p2] = ENEMY_MOVE_OUTLINE
	for p: Vector2i in attack:
		view.underlay_fills[p] = ENEMY_ATTACK_FILL
		# Deep-red frame around the attack region (Chen 2026-12-22):
		# boundary cells only, so the red zone reads as one framed
		# danger area, clearly distinct from the orange move cells.
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not attack.has(p + d):
				view.underlay_outlines[p] = ENEMY_ATTACK_DEEP_OUTLINE
				break
	for cell: Vector2i in state.occupied_cells(enemy):
		view.underlay_outlines[cell] = ENEMY_ATTACK_OUTLINE

## Localize aim-preview labels from BattleState (reaction names and the
## terrain-resonance text are existing five-language strings; the pct
## comes from the real RESONANCE_ATK_MULT, never a hardcoded guess).
func _set_preview_label(tile: Vector2i, size: Vector2i, labels: Array, color: Color) -> void:
	if labels.is_empty():
		return
	var lines: Array = []
	for entry: Dictionary in labels:
		if str(entry.get("kind", "")) == "reaction":
			lines.append(GameData.reaction_name(str(entry.key)))
		elif str(entry.get("kind", "")) == "resonance":
			lines.append(UiKit.T("fx.terrain_resonance") + " +%d%%" % int(entry.pct))
	if not lines.is_empty():
		view.preview_labels.append({"tile": tile, "size": size, "lines": lines, "color": color})

func _refresh_marks() -> void:
	view.clear_marks()
	view.selected_uid = selected.uid if selected != null else 0
	if state == null:
		return
	_apply_enemy_range_preview()
	match mode:
		"move":
			if selected != null:
				var reach := state.reachable(selected)
				if state.can_move(selected):
					# Blue = union of every reachable footprint, drawn
					# uniformly (Chen 2026-12-22: no stronger top-left
					# anchor cell -- a 2x2 body moves as one 2x2 block).
					# Each reachable destination is outlined as a full
					# footprint-sized block; tapping near a block's
					# center lands exactly on that block
					# (move_anchor_for_point), and hovering fills +
					# thick-outlines the exact block that would land.
					for p: Vector2i in reach:
						for cell: Vector2i in state.occupied_cells(selected, p):
							view.fills[cell] = PLAYER_MOVE_FILL
					var big := selected.footprint.x * selected.footprint.y > 1
					for p: Vector2i in reach:
						if big:
							if p != selected.pos:
								view.block_outlines.append({"anchor": p, "size": selected.footprint,
									"color": Color(PLAYER_MOVE_OUTLINE, 0.55), "width": 2.0})
						else:
							view.outlines[p] = PLAYER_MOVE_OUTLINE
					if state.in_bounds(hover_tile):
						var anchor := state.move_anchor_for_point(selected, hover_point) \
							if hover_point.x > -100.0 else state.move_anchor_for_cell(selected, hover_tile)
						if anchor.x >= 0 and anchor != selected.pos:
							for cell2: Vector2i in state.occupied_cells(selected, anchor):
								view.fills[cell2] = PLAYER_MOVE_ANCHOR_FILL
							if big:
								view.block_outlines.append({"anchor": anchor, "size": selected.footprint,
										"color": Color(1, 1, 1, 0.95), "width": 4.0})
							else:
								view.outlines[anchor] = Color(1, 1, 1, 0.95)
							_set_preview_label(anchor, selected.footprint,
								state.move_resonance_preview(selected, anchor),
								GameData.element_color(selected.element))
				# attackable enemies from current position
				for t: BattleUnit in state.targets_in_range(selected, selected.pos, state.eff_rng(selected)):
					_mark_unit_outline(t, PLAYER_ATTACK_OUTLINE)
		"attack":
			if selected != null:
				for p: Vector2i in _range_tiles(selected, state.eff_rng(selected)):
					view.fills[p] = PLAYER_ATTACK_FILL
				for t: BattleUnit in state.targets_in_range(selected, selected.pos, state.eff_rng(selected)):
					_mark_unit_outline(t, PLAYER_ATTACK_OUTLINE)
		"skill_target":
			if selected != null:
				# Two ranges, two shades (Chen 2026-12-22): cast range
				# (where the skill can be aimed) in magenta, hit range
				# (cells actually struck) in deeper magenta for the
				# aimed target, or the hovered valid target before
				# aiming. First tap aims, second tap confirms.
				var sid := str(pending.get("skill", ""))
				for p: Vector2i in state.skill_cast_tiles(selected, sid):
					view.fills[p] = PLAYER_ATTACK_FILL
				var aim := _skill_aim_unit()
				if aim == null and state.in_bounds(hover_tile):
					var hu2 := state.unit_at(hover_tile)
					if hu2 != null and state.skill_targets(selected, sid).has(hu2):
						aim = hu2
					elif hu2 == null:
						aim = _skill_cell_aim_target(hover_tile)
				if aim != null:
					for p2: Vector2i in state.skill_hit_tiles(selected, sid, aim):
						view.fills[p2] = PLAYER_ATTACK_SHAPE_FILL
						view.outlines[p2] = PLAYER_ATTACK_OUTLINE
					_set_preview_label(aim.pos, aim.footprint,
						state.skill_preview_labels(selected, sid, aim),
						GameData.element_color(str(state.skill_info(selected, sid).get("element", selected.element))))
				for t: BattleUnit in state.skill_targets(selected, sid):
					_mark_unit_outline(t, PLAYER_ATTACK_OUTLINE)
		"combo_target":
			if selected != null:
				for p: Vector2i in _range_tiles(selected, state.eff_rng(selected)):
					view.fills[p] = PLAYER_ATTACK_FILL
				for t: BattleUnit in state.targets_in_range(selected, selected.pos, state.eff_rng(selected)):
					_mark_unit_outline(t, PLAYER_ATTACK_OUTLINE)
				var partner: BattleUnit = pending.get("partner")
				if partner != null:
					_mark_unit_outline(partner, Color(0.4, 1.0, 0.6, 0.95))
				if partner != null and state.in_bounds(hover_tile):
					var ct := state.unit_at(hover_tile)
					if ct != null and state.targets_in_range(selected, selected.pos, state.eff_rng(selected)).has(ct):
						_set_preview_label(ct.pos, ct.footprint,
							state.combo_preview_labels(selected, partner, ct), UiKit.GOLD)
		"action", "idle":
			pass
	# Beginner guide glow: exactly one thing shines at a time.
	if _tutorial_on():
		var glow := Color(1.0, 0.82, 0.15, 0.55)
		match _tutorial_step:
			"select":
				var g := _guided_unit()
				if g != null:
					view.fills[g.pos] = glow
					view.outlines[g.pos] = Color.WHITE
			"move", "move_again":
				view.fills[state.tutorial_dest] = glow
				view.outlines[state.tutorial_dest] = Color.WHITE
			"attack":
				var t := _tutorial_target()
				if t != null and t.alive:
					view.fills[t.pos] = glow
					view.outlines[t.pos] = Color.WHITE
			"inspect":
				for eu: BattleUnit in state.side_units("enemy"):
					view.outlines[eu.pos] = Color(1.0, 0.82, 0.15, 0.95)
			"fuse_select", "fuse_rules", "fuse_menu", "fuse_pick":
				var g2 := _guided_unit()
				var p2 := _tutorial_target()
				if g2 != null:
					view.fills[g2.pos] = glow
					view.outlines[g2.pos] = Color.WHITE
				if p2 != null:
					view.outlines[p2.pos] = Color(1.0, 0.82, 0.15, 0.95)
			"fuse_move":
				view.fills[state.tutorial_dest] = glow
				view.outlines[state.tutorial_dest] = Color.WHITE
	view.queue_redraw()

## Currently aimed skill target (first tap), or null before aiming.
func _skill_aim_unit() -> BattleUnit:
	if mode != "skill_target" or selected == null:
		return null
	var uid := int(pending.get("aim_uid", -1))
	if uid < 0:
		return null
	var u := state.get_unit(uid)
	if u == null or not u.alive or not state.skill_targets(selected, str(pending.get("skill", ""))).has(u):
		return null
	return u

## Valid target a shaped skill would strike when aimed at an EMPTY
## cast-range cell (Chen 2026-12-22 stage 10: the magenta cast range
## looked tappable but empty cells only inspected terrain, so the
## charge seemed unusable). Tapping such a cell aims the covered
## target; tapping again confirms, same two-step flow as tapping
## the target itself.
func _skill_cell_aim_target(tile: Vector2i) -> BattleUnit:
	if mode != "skill_target" or selected == null or not state.in_bounds(tile):
		return null
	var sid := str(pending.get("skill", ""))
	if str(state.skill_info(selected, sid).get("shape", "")) in ["", "radius"]:
		return null
	if not state.skill_cast_tiles(selected, sid).has(tile):
		return null
	var valid := state.skill_targets(selected, sid)
	var best: BattleUnit = null
	var best_score := 1_000_000
	for t: BattleUnit in state.skill_shape_targets(selected, sid, tile):
		if not valid.has(t):
			continue
		var score := state.unit_dist(selected, t)
		if score < best_score:
			best_score = score
			best = t
	return best

func _on_hover(tile: Vector2i, point: Vector2 = Vector2(-999, -999)) -> void:
	hover_tile = tile
	hover_point = point
	_refresh_marks()
	_refresh_info()

# ---- info panel ---------------------------------------------------------------
func _refresh_panel() -> void:
	_refresh_info()
	_refresh_actions()

func _focus_unit() -> BattleUnit:
	if state.in_bounds(hover_tile):
		var h := state.unit_at(hover_tile)
		if h != null:
			return h
	# A clicked enemy (inspect) wins over the current selection so its
	# range legend is visible; selecting a player unit clears inspect.
	if inspect != null:
		return inspect
	return selected

func _refresh_info() -> void:
	UiKit.clear(_panel_info)
	# Clicked empty tile wins over the selected unit so its terrain
	# effect can be read without losing the selection; hovering a
	# unit still shows that unit.
	var hovered := state.unit_at(hover_tile) if state.in_bounds(hover_tile) else null
	if hovered == null and state.in_bounds(inspect_tile) and state.unit_at(inspect_tile) == null:
		_info_tile(inspect_tile)
		return
	var u := _focus_unit()
	if u == null:
		if state.in_bounds(hover_tile):
			_info_tile(hover_tile)
		else:
			_panel_info.add_child(UiKit.wrap_label(UiKit.T("點選我方機體開始行動。將游標移到機體或地形上可以查看詳細資訊。"), 14, UiKit.MUTED))
		return
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_panel_info.add_child(head)
	var portrait := Control.new()
	portrait.custom_minimum_size = Vector2(84, 84)
	head.add_child(portrait)
	portrait.draw.connect(func() -> void:
		portrait.draw_rect(Rect2(Vector2.ZERO, portrait.size), Color("08101e"))
		portrait.draw_rect(Rect2(Vector2.ZERO, portrait.size), UiKit.BORDER, false, 1.0)
		var tx := u.tex
		var t := UiKit.sprite_tex(tx)
		if u.fusion_art != "":
			t = UiKit.fusion_tex(u.fusion_art)
		if t != null:
			portrait.draw_texture_rect(t, Rect2(Vector2(2, 2), Vector2(80, 80)), false, u.tint if u.boss else Color.WHITE)
			var bt := ArgusEmblem.tex()
			if bt != null:
				portrait.draw_circle(Vector2(70, 70), 12.0, Color(0.02, 0.03, 0.07, 0.82))
				portrait.draw_arc(Vector2(70, 70), 11.5, 0, TAU, 24, Color(UiKit.ORANGE_HI, 0.9), 1.2)
				portrait.draw_texture_rect(bt, Rect2(Vector2(61, 61), Vector2(18, 18)), false))
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 1)
	head.add_child(names)
	var side_col := UiKit.CYAN if u.side == "player" else UiKit.BAD
	names.add_child(UiKit.label(u.display_name, 20, side_col))
	var el_row := HBoxContainer.new()
	el_row.add_theme_constant_override("separation", 6)
	names.add_child(el_row)
	var et := UiKit.element_tex(u.element)
	if et != null:
		el_row.add_child(UiKit.icon_rect(et, Vector2(20, 20)))
	var role := GameData.unit_role(u.base_id)
	if u.is_fused():
		role = GameData.fusion_role(u.leaf_ids())
		if role == "":
			role = UiKit.T("ui.fusion_role", {"n": u.part_count()})
	el_row.add_child(UiKit.label("%s　%s" % [GameData.element_name(u.element), role], 14, UiKit.MUTED))
	names.add_child(UiKit.label(UiKit.T("耐久 %d / %d") % [u.hp, u.max_hp], 14, UiKit.TEXT))
	var hp_bar := UiKit.bar(u.hp, u.max_hp, UiKit.GOOD if u.hp_ratio() > 0.5 else UiKit.GOLD if u.hp_ratio() > 0.25 else UiKit.BAD, Vector2(0, 10))
	names.add_child(hp_bar)
	if u.max_en > 0:
		names.add_child(UiKit.label(UiKit.T("ui.energy", {"value": "●".repeat(u.en) + "○".repeat(maxi(0, u.max_en - u.en))}), 13, UiKit.CYAN))
	_panel_info.add_child(UiKit.label(UiKit.stat_line(u), 14, UiKit.TEXT))
	if u.side == "enemy" and mode in ["idle", "move", "action"]:
		for legend: Array in [[ENEMY_MOVE_FILL, "ui.enemy_range_move"], [ENEMY_ATTACK_FILL, "ui.enemy_range_attack"]]:
			var legend_row := HBoxContainer.new()
			legend_row.add_theme_constant_override("separation", 8)
			var swatch := ColorRect.new()
			swatch.color = legend[0]
			swatch.custom_minimum_size = Vector2(20, 14)
			swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			legend_row.add_child(swatch)
			legend_row.add_child(UiKit.wrap_label(UiKit.T(str(legend[1])), 13, UiKit.TEXT))
			_panel_info.add_child(legend_row)
		_panel_info.add_child(UiKit.wrap_label(UiKit.T("ui.enemy_range_note"), 11, UiKit.MUTED))
	if u.is_fused() and u.side == "player":
		_panel_info.add_child(UiKit.label(UiKit.T("ui.fusion_turns", {"turns": u.fuse_turns}), 13, UiKit.ORANGE_HI))
		var split_warn := state.fusion_split_warning(u)
		if split_warn != "":
			_panel_info.add_child(UiKit.wrap_label(split_warn, 13, UiKit.BAD if state.fusion_split_danger(u) else UiKit.ORANGE_HI))
		if not u.cas_loadout.is_empty():
			var cas_names: Array = []
			for item_id: Variant in u.cas_items():
				cas_names.append(GameData.item_name(str(item_id)))
			_panel_info.add_child(UiKit.wrap_label(UiKit.T("battle.cas_inherited_label",
				{"items": " + ".join(PackedStringArray(cas_names))}), 12, UiKit.CYAN))
		var cas_reason := state.cas_equip_block_reason(u)
		if cas_reason != "":
			_panel_info.add_child(UiKit.wrap_label(cas_reason, 12, UiKit.ORANGE_HI))
	if not u.status.is_empty():
		var chips: Array = []
		for k: String in u.status:
			chips.append("%s%d" % [GameData.status_name(k), int(u.status[k])])
		_panel_info.add_child(UiKit.wrap_label(UiKit.T("狀態:") + "、".join(PackedStringArray(chips)), 13, Color("c9a0ff")))
	if u.set_id != "":
		_panel_info.add_child(UiKit.wrap_label(GameData.set_bonus(u.set_id), 12, UiKit.GOLD))
	if u.soul != "" and not u.is_fused():
		_panel_info.add_child(UiKit.label(UiKit.T("ui.soul", {"name": GameData.item_name(u.soul)}), 13, UiKit.GOLD))
	# damage preview
	if selected != null and u.side == "enemy" and mode in ["attack", "move", "skill_target", "combo_target"]:
		var dmg := 0
		var label_text := ""
		if mode == "skill_target":
			var sid := str(pending.get("skill", ""))
			var s := state.skill_info(selected, sid)
			if float(s.get("pow", 0.0)) > 0.0:
				dmg = state.calc_damage(selected, u, float(s.pow), str(s.element), true, float(s.get("def_ignore", 0.0))) * int(s.get("hits", 1))
				label_text = UiKit.T("ui.predicted_damage", {"damage": dmg})
			var eff := GameData.skill_effect_text(sid, s)
			if eff != "":
				label_text += ("\n" if label_text != "" else "") + eff
		elif state.targets_in_range(selected, selected.pos, state.eff_rng(selected)).has(u):
			dmg = state.calc_damage(selected, u, 1.0, selected.element)
			label_text = UiKit.T("ui.predicted_damage", {"damage": dmg})
		if label_text != "":
			var mult := GameData.element_mult(str(state.skill_info(selected, str(pending.get("skill", ""))).get("element", selected.element)) if mode == "skill_target" else selected.element, u.element)
			if mult > 1.0:
				label_text += UiKit.T("ui.element_advantage")
			elif mult < 1.0:
				label_text += UiKit.T("ui.element_disadvantage")
			_panel_info.add_child(UiKit.label(label_text, 14, UiKit.ORANGE_HI))

func _info_tile(p: Vector2i) -> void:
	var terr := state.terrain(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_panel_info.add_child(row)
	var tt := UiKit.tex("res://assets/tiles/t_%s.png" % str(terr.get("art", terr.id)))
	if tt != null:
		row.add_child(UiKit.icon_rect(tt, Vector2(64, 64)))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	col.add_child(UiKit.label(GameData.terrain_name(terr), 20, UiKit.TEXT))
	var cost_text := UiKit.T("不可通行") if bool(terr.block) else UiKit.T("移動消耗 {cost}", {"cost": int(terr.cost)})
	col.add_child(UiKit.label(cost_text, 14, UiKit.MUTED))
	var pass_key := "ui.tile_pass_forbidden" if bool(terr.block) else ("ui.tile_pass_water" if str(terr.id) == "water" else "ui.tile_pass_all")
	col.add_child(UiKit.wrap_label(UiKit.T(pass_key), 12, UiKit.BAD if bool(terr.block) else UiKit.CYAN))
	if str(terr.element) != "":
		col.add_child(UiKit.label(UiKit.T("屬性：{name}（同屬性機體停留可獲得地形共鳴）", {"name": GameData.element_name(str(terr.element))}), 12, GameData.element_color(str(terr.element))))
	if terr.has("hazard"):
		col.add_child(UiKit.label(UiKit.T("ui.terrain_hazard", {"damage": int(terr.hazard)}), 12, UiKit.BAD))
	if str(terr.id) not in ["ruin", "water", "shallow_water"] and I18n.has_key("terrain." + str(terr.id) + ".desc"):
		col.add_child(UiKit.wrap_label(UiKit.T("terrain." + str(terr.id) + ".desc"), 12, UiKit.CYAN))
	for z: Dictionary in state.zones_at(p):
		var zi: Dictionary = GameData.ZONES.get(str(z.type), {})
		_panel_info.add_child(UiKit.label(UiKit.T("元素格：{name}（剩餘 {turns} 回合）", {"name": GameData.zone_name(str(z.type)), "turns": int(z.turns)}), 14, zi.get("color", UiKit.TEXT)))
		var zone_side := str(z.get("side", "player"))
		_panel_info.add_child(UiKit.wrap_label(UiKit.T("ui.tile_zone_owner_player" if zone_side == "player" else "ui.tile_zone_owner_enemy"), 12, UiKit.CYAN if zone_side == "player" else UiKit.BAD))
		if int(zi.get("dmg", 0)) > 0:
			_panel_info.add_child(UiKit.wrap_label(UiKit.T("ui.tile_zone_damage", {"damage": int(zi.dmg)}), 12, UiKit.BAD))
		if str(zi.get("status", "")) != "":
			_panel_info.add_child(UiKit.wrap_label(UiKit.T("ui.tile_zone_status", {"name": GameData.status_name(str(zi.status))}), 12, Color("c9a0ff")))

# ---- action panel -------------------------------------------------------------
func _add_action(text: String, kind: String, cb: Callable, enabled: bool = true, tip: String = "") -> Button:
	var b := UiKit.button(text, kind, Vector2(0, 36))
	b.disabled = not enabled
	b.pressed.connect(cb)
	if tip != "":
		b.tooltip_text = tip
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_actions.add_child(b)
	return b

func _refresh_actions() -> void:
	UiKit.clear(_panel_actions)
	if over:
		return
	if busy or state.phase != "player":
		_panel_actions.add_child(UiKit.label(UiKit.T("敵方行動中…") if state.phase == "enemy" else "…", 16, UiKit.MUTED))
		return
	if _tutorial_on():
		# Locked panel: only the guided action is offered, so the
		# beginner cannot wander into skills/combo/wait mid-lesson.
		match _tutorial_step:
			"undo":
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.step_undo"), 14, UiKit.GOLD))
				if selected != null and state.can_undo(selected):
					_add_action(UiKit.T("取消移動"), "primary", func() -> void: _do_undo())
			"attack":
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.step_attack"), 14, UiKit.GOLD))
				_add_action(UiKit.T("攻擊"), "primary", func() -> void: _set_mode("attack"))
			"inspect":
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.step_inspect"), 14, UiKit.GOLD))
			"end":
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.step_end"), 14, UiKit.GOLD))
			"fuse_rules":
				# Key rules BEFORE fusing, confirmed with a button so
				# they cannot flash past (Chen 2026-12-29 missed the
				# old post-fusion small-print contrast note).
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_time_limit", {"duration": BattleState.fusion_duration(2), "cooldown": BattleState.fusion_cooldown_for(2)}), 16, UiKit.GOLD))
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_moved_note"), 16, UiKit.GOLD))
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_unmoved"), 16, UiKit.GOLD))
				_add_action(UiKit.T("tutorial.fuse_rules_ok"), "primary", func() -> void:
					_tutorial_step = "fuse_menu"
					_refresh_all())
			"fuse_menu":
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_time_limit", {"duration": BattleState.fusion_duration(2), "cooldown": BattleState.fusion_cooldown_for(2)}), 15, UiKit.GOLD))
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_unmoved"), 15, UiKit.GOLD))
				_add_action(UiKit.T("合體"), "good", func() -> void:
					_tutorial_step = "fuse_pick"
					_refresh_all())
			"fuse_pick":
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_pick"), 14, UiKit.GOLD))
				var guided := _guided_unit()
				var partner := _tutorial_target()
				if guided != null and partner != null:
					for opt: Dictionary in state.fusion_options(guided):
						if int(opt.total) == 2 and (opt.partners as Array).has(partner):
							var o := opt
							_add_action("【%s】　%s" % [str(o.name), partner.display_name], "good", func() -> void: _tutorial_do_fuse(o))
			"fuse_move":
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_can_move"), 14, UiKit.GOLD))
			"fuse_note", "fuse_explain":
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_moved_note"), 16, UiKit.GOLD))
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.fuse_time_limit", {"duration": BattleState.fusion_duration(2), "cooldown": BattleState.fusion_cooldown_for(2)}), 16, UiKit.GOLD))
				_add_action(UiKit.T("tutorial.fuse_done"), "primary", func() -> void:
					_finish_tutorial()
					_refresh_all())
			_:
				_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.basics"), 14, UiKit.GOLD))
		return
	if SaveStore.is_tutorial_hints_enabled() and _all_player_acted():
		_panel_actions.add_child(UiKit.wrap_label(UiKit.T("tutorial.all_acted"), 15, UiKit.GOLD))
		return
	if selected != null and selected.bonus_move_left > 0:
		_panel_actions.add_child(UiKit.wrap_label(UiKit.T("ui.bonus_move_hint", {"n": selected.bonus_move_left}), 14, UiKit.GOLD))
		return
	if selected == null or not state.can_act(selected):
		var hint := UiKit.T("選擇一台尚未行動的我方機體。")
		if selected != null and selected.acted:
			hint = UiKit.T("這台機體已行動完畢。")
		_panel_actions.add_child(UiKit.wrap_label(hint, 14, UiKit.MUTED))
		_panel_actions.add_child(UiKit.wrap_label(UiKit.T("操作:左鍵選取/確認,右鍵或 Esc 取消。藍色格可移動,紅框為可攻擊目標。"), 12, UiKit.DIM))
		return
	var u := selected
	if mode == "skill_target":
		_actions_skill_target(u)
		return
	match menu_page:
		"skill":
			_actions_skill(u)
		"combo":
			_actions_combo(u)
		"fuse":
			_actions_fuse(u)
		_:
			_actions_main(u)

func _actions_main(u: BattleUnit) -> void:
	if not u.moved:
		var move_hint := UiKit.T("ui.move_block_hint") if u.footprint.x * u.footprint.y > 1 \
			else UiKit.T("點擊藍色格子移動,或直接選擇指令。")
		_panel_actions.add_child(UiKit.wrap_label(move_hint, 12, UiKit.DIM))
	var targets := state.targets_in_range(u, u.pos, state.eff_rng(u))
	_add_action(UiKit.T("攻擊"), "primary", func() -> void: _set_mode("attack"), not targets.is_empty())
	if not u.skills.is_empty():
		_add_action(UiKit.T("技能"), "normal", func() -> void:
			menu_page = "skill"
			_refresh_actions(), true, UiKit.T("消耗能量的特殊攻擊與輔助。") if not state.silenced(u) else UiKit.T("battle.skill_silenced"))
	if state.has_feature("combo"):
		var partners := state.combo_partners(u)
		_add_action(UiKit.T("連攜"), "normal", func() -> void:
			menu_page = "combo"
			_refresh_actions(), not partners.is_empty(), UiKit.T("與相鄰友軍同時出擊並引發元素反應。"))
	if state.has_feature("pair"):
		if state.fusion_cooldown > 0:
			_add_action(UiKit.T("ui.fusion_cooldown", {"turns": state.fusion_cooldown}), "good", func() -> void: pass, false, UiKit.T("ui.fusion_cooldown.desc", {"turns": state.fusion_cooldown}))
		else:
			var opts := state.fusion_options(u)
			var limit_reason := state.fusion_limit_reason(u)
			var fuse_hint := UiKit.T("與相鄰的友軍合為一體(可連鎖到最多 4 機)。")
			if opts.is_empty() and limit_reason != "":
				fuse_hint = limit_reason
			_add_action(UiKit.T("合體"), "good", func() -> void:
				menu_page = "fuse"
				_refresh_actions(), not opts.is_empty(), fuse_hint)
	if u.is_fused():
		_add_action(UiKit.T("分離"), "normal", func() -> void: _do_split())
	if state.has_feature("awaken") and u.soul != "":
		_add_action(UiKit.T("魂石解放(能量 2)"), "normal", func() -> void: _do_awaken(), state.can_awaken(u))
	if state.has_feature("terrain"):
		_add_action(UiKit.T("能量晶注入(晶 2)"), "normal", func() -> void: _do_infuse(), state.can_infuse(u), UiKit.T("消耗 2 顆能量晶:攻擊力上升並回復耐久。"))
	_add_action(UiKit.T("待機"), "normal", func() -> void: _do_wait())
	if state.can_undo(u):
		_add_action(UiKit.T("取消移動"), "ghost", func() -> void: _do_undo())

func _actions_skill(u: BattleUnit) -> void:
	_panel_actions.add_child(UiKit.label(UiKit.T("選擇技能"), 15, UiKit.ORANGE_HI))
	for sid: String in state.skill_list(u):
		var s := state.skill_info(u, sid)
		var ok := state.can_use_skill(u, sid)
		var targets := state.skill_targets(u, sid)
		var b := _add_action(UiKit.T("ui.skill_button", {"name": GameData.skill_name(sid), "cost": int(s.cost), "range": state.skill_range(u, sid)}), "normal", func() -> void:
			pending = {"skill": sid, "aim_uid": -1}
			_set_mode("skill_target"), ok and not targets.is_empty())
		var reason := state.skill_block_reason(u, sid)
		b.tooltip_text = GameData.skill_desc(sid, s) if reason == "" else reason
		_panel_actions.add_child(UiKit.wrap_label(GameData.skill_desc(sid, s), 12, UiKit.MUTED))
		if reason != "":
			_panel_actions.add_child(UiKit.wrap_label(reason, 12, UiKit.ORANGE_HI))
	_add_action(UiKit.T("返回"), "ghost", func() -> void:
		menu_page = "main"
		_refresh_actions())


## Skill aiming panel: cast/hit range legend, confirm hint that
## changes once a target is aimed, and an explicit cancel button
## (mobile has no right-click/Esc).
func _actions_skill_target(u: BattleUnit) -> void:
	var sid := str(pending.get("skill", ""))
	_panel_actions.add_child(UiKit.label(GameData.skill_name(sid), 16, UiKit.ORANGE_HI))
	for legend: Array in [[PLAYER_ATTACK_FILL, "ui.skill_cast_range"], [PLAYER_ATTACK_SHAPE_FILL, "ui.skill_hit_range"]]:
		var legend_row := HBoxContainer.new()
		legend_row.add_theme_constant_override("separation", 8)
		var swatch := ColorRect.new()
		swatch.color = legend[0]
		swatch.custom_minimum_size = Vector2(20, 14)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		legend_row.add_child(swatch)
		legend_row.add_child(UiKit.wrap_label(UiKit.T(str(legend[1])), 13, UiKit.TEXT))
		_panel_actions.add_child(legend_row)
	var aim := _skill_aim_unit()
	_panel_actions.add_child(UiKit.wrap_label(UiKit.T("ui.skill_confirm_hint") if aim != null else UiKit.T("ui.skill_aim_hint"), 13, UiKit.CYAN))
	_add_action(UiKit.T("取消"), "ghost", func() -> void: cancel_action())

func _actions_combo(u: BattleUnit) -> void:
	_panel_actions.add_child(UiKit.label(UiKit.T("選擇連攜夥伴"), 15, UiKit.ORANGE_HI))
	for p: BattleUnit in state.combo_partners(u):
		var info := state.combo_preview(u, p)
		_add_action(UiKit.T("ui.combo_with", {"name": p.display_name, "combo": str(info.name)}), "normal", func() -> void:
			pending = {"partner": p}
			_set_mode("combo_target"))
		_panel_actions.add_child(UiKit.wrap_label(str(info.desc), 12, UiKit.MUTED))
	_add_action(UiKit.T("返回"), "ghost", func() -> void:
		menu_page = "main"
		_refresh_actions())

func _actions_fuse(u: BattleUnit) -> void:
	if state.fusion_cooldown > 0:
		_panel_actions.add_child(UiKit.wrap_label(UiKit.T("ui.fusion_cooldown.desc", {"turns": state.fusion_cooldown}), 15, UiKit.ORANGE_HI))
		_add_action(UiKit.T("返回"), "ghost", func() -> void:
			menu_page = "main"
			_refresh_actions())
		return
	_panel_actions.add_child(UiKit.label(UiKit.T("選擇合體組合"), 15, UiKit.ORANGE_HI))
	_panel_actions.add_child(UiKit.wrap_label(UiKit.T("ui.fusion_limit", {"active": state.active_player_fusions().size(), "limit": state.player_fusion_limit()}), 12, UiKit.CYAN))
	var colossus_reason := state.fusion_limit_reason(u)
	if colossus_reason != "":
		_panel_actions.add_child(UiKit.wrap_label(colossus_reason, 12, UiKit.ORANGE_HI))
	_panel_actions.add_child(UiKit.wrap_label(UiKit.T("battle.cas_tier_rule"), 12, UiKit.ORANGE_HI))
	for opt: Dictionary in state.fusion_options(u):
		var names: Array = []
		for p: BattleUnit in opt.partners:
			names.append(p.display_name)
		var b := _add_action("【%s】　%s" % [str(opt.name), "+".join(PackedStringArray(names))], "good", func() -> void: _do_fuse(opt))
		b.mouse_entered.connect(func() -> void:
			view.outlines.clear()
			for p: BattleUnit in opt.partners:
				view.outlines[p.pos] = Color(0.4, 1.0, 0.6, 0.95)
			view.queue_redraw())
		b.mouse_exited.connect(_refresh_marks)
		_panel_actions.add_child(UiKit.wrap_label(UiKit.T("ui.fusion_rule", {"count": int(opt.total), "duration": int(opt.get("duration", 0)), "cooldown": int(opt.get("cooldown", 0))}), 12, UiKit.MUTED))
		var cas_hint := ""
		if not (opt.get("cas_inherit", []) as Array).is_empty():
			cas_hint = UiKit.T("battle.cas_inherit_hint", {"items": _cas_names(opt.cas_inherit)})
		elif not (opt.get("cas_detach", []) as Array).is_empty():
			cas_hint = UiKit.T("battle.cas_detach_hint", {"items": _cas_names(opt.cas_detach)})
		if cas_hint != "":
			_panel_actions.add_child(UiKit.wrap_label(cas_hint, 12, UiKit.CYAN))
	_add_action(UiKit.T("返回"), "ghost", func() -> void:
		menu_page = "main"
		_refresh_actions())

func _cas_names(items: Array) -> String:
	var names: Array = []
	for item_id: Variant in items:
		names.append(GameData.item_name(str(item_id)))
	return " + ".join(PackedStringArray(names))

# ---- input flow ---------------------------------------------------------------
func _set_mode(m: String) -> void:
	mode = m
	if m == "action" or m == "idle" or m == "move":
		menu_page = "main"
	_refresh_all()

func select_unit(u: BattleUnit) -> void:
	if busy or over or u == null:
		return
	if u.side == "enemy":
		inspect = u
		selected = null
		mode = "idle"
		_refresh_all()
		return
	selected = u
	inspect = null
	inspect_tile = Vector2i(-1, -1)
	pending = {}
	menu_page = "main"
	mode = "move" if not u.moved else "action"
	if u.acted:
		mode = "move" if u.bonus_move_left > 0 else "idle"
	_refresh_all()

func deselect() -> void:
	selected = null
	inspect = null
	inspect_tile = Vector2i(-1, -1)
	pending = {}
	mode = "idle"
	menu_page = "main"
	_refresh_all()

func cancel_action() -> void:
	if busy or over:
		return
	# Right-click / Esc (Chen 2026-12-29): before attacking, one press
	# undoes the move back to the origin tile. Skill aiming still
	# cancels the aim first (below), and the tutorial only allows it
	# on its own undo step.
	if mode in ["action", "move"] and menu_page == "main" and selected != null \
			and state != null and state.can_undo(selected) \
			and (not _tutorial_on() or _tutorial_step == "undo"):
		_do_undo()
		return
	if _tutorial_on() and mode != "attack":
		return  # guided steps cannot be cancelled into a soft-lock
	if mode in ["attack", "skill_target", "combo_target"]:
		pending = {}
		menu_page = "main"
		_set_mode("action" if selected != null and selected.moved else "move")
		return
	if menu_page != "main":
		menu_page = "main"
		_refresh_actions()
		return
	match mode:
		"attack", "skill_target", "combo_target":
			pending = {}
			_set_mode("action" if selected != null and selected.moved else "move")
		"action", "move":
			deselect()
		_:
			deselect()

func click_tile(tile: Vector2i, point: Vector2 = Vector2(-999, -999)) -> void:
	if over or not state.in_bounds(tile):
		return
	var u := state.unit_at(tile)
	if _tutorial_on() and not busy and state.phase == "player":
		# Local lock: only the glowing unit / tile / enemy responds.
		match _tutorial_step:
			"select":
				if u != null and u == _guided_unit():
					select_unit(u)
					_tutorial_step = "move"
					_refresh_all()
			"move", "move_again":
				if tile == state.tutorial_dest and selected == _guided_unit():
					_tutorial_step = "undo" if _tutorial_step == "move" else "attack"
					_do_move(tile)
			"attack":
				if u != null and u == _tutorial_target() and selected == _guided_unit():
					_tutorial_step = "inspect"
					_do_attack(u)
			"inspect":
				if u != null and u.side == "enemy":
					select_unit(u)
					_tutorial_step = "end"
					_refresh_all()
			"fuse_select":
				if u != null and u == _guided_unit():
					select_unit(u)
					_tutorial_step = "fuse_rules"
					_refresh_all()
			"fuse_move":
				if tile == state.tutorial_dest and selected != null and selected.is_fused():
					_tutorial_step = "fuse_note"
					_do_move(tile)
			_:
				pass
		return
	# Resolved move destination for this click: the outlined 2x2 block
	# whose center is nearest the precise tap point (Chen 2026-12-22),
	# so tapping the block directly lands the body on that block --
	# no hunting the top-left anchor cell. Tile-only clicks (tests)
	# fall back to the covered-cell resolver.
	var move_anchor := Vector2i(-1, -1)
	if mode == "move" and selected != null and state.can_move(selected):
		move_anchor = state.move_anchor_for_point(selected, point) \
			if point.x > -100.0 else state.move_anchor_for_cell(selected, tile)
	# Skill confirm: once aimed, tapping any hit-range cell (empty or
	# the target itself) casts; handled in the skill_target branch.
	var skill_confirm_cell := false
	var skill_cell_aim: BattleUnit = null
	if mode == "skill_target" and selected != null:
		var aim0 := _skill_aim_unit()
		if aim0 != null and state.skill_hit_tiles(selected, str(pending.get("skill", "")), aim0).has(tile):
			skill_confirm_cell = true
		if u == null:
			skill_cell_aim = _skill_cell_aim_target(tile)
	# Empty tile: show its terrain effect, keep selection/mode/targeting
	# untouched (Chen 2026-12-21). A reachable blue tile still moves,
	# and a skill hit-range cell still confirms the cast.
	if u == null and not (move_anchor.x >= 0 and move_anchor != selected.pos) and not skill_confirm_cell and skill_cell_aim == null:
		# Touch equivalent of right-click undo (Chen 2026-12-29): the
		# first tap on an empty tile inspects its terrain as before;
		# tapping the SAME empty tile again while a move can still be
		# undone returns the unit to its origin. Different tile =
		# inspect that tile instead, so terrain reading never breaks.
		if inspect_tile == tile and mode == "action" and selected != null \
				and not busy and state.phase == "player" and state.can_undo(selected) \
				and not _tutorial_on():
			inspect_tile = Vector2i(-1, -1)
			_do_undo()
			return
		inspect_tile = tile
		hover_tile = tile
		_refresh_info()
		_refresh_marks()
		return
	if busy or state.phase != "player":
		return
	match mode:
		"idle":
			if u != null:
				select_unit(u)
		"move", "action":
			# A 2x2 fusion's reachable anchors overlap its own footprint:
			# tapping that blue anchor must move, not read as tapping itself
			# (Chen 2026-12-21: fused unit would not move). Check the move
			# destination before the tap-self branch.
			if mode == "move" and selected != null and move_anchor.x >= 0 \
					and move_anchor != selected.pos \
					and (u == null or u == selected):
				_do_move(move_anchor)
			elif u != null and u == selected:
				# Tap self toggles move <-> action while unmoved, so opening
				# the command menu never strands the move (post-fusion too).
				_set_mode("move" if mode == "action" and not selected.moved else "action")
			elif u != null and u.side == "player":
				select_unit(u)
			elif u != null and u.side == "enemy":
				if selected != null and state.can_act(selected) and state.targets_in_range(selected, selected.pos, state.eff_rng(selected)).has(u):
					_do_attack(u)
				else:
					inspect = u
					_refresh_all()
			elif selected != null and mode == "move" and move_anchor.x >= 0 and move_anchor != selected.pos:
				_do_move(move_anchor)
			else:
				deselect()
		"attack":
			if u != null and u.side == "enemy" and state.targets_in_range(selected, selected.pos, state.eff_rng(selected)).has(u):
				_do_attack(u)
			else:
				cancel_action()
		"skill_target":
			# Two-step confirm (Chen 2026-12-22): first tap on a valid
			# target aims it (hit range + predicted damage shown),
			# tapping the same target or any hit-range cell casts,
			# tapping another valid target re-aims. Cancel via the
			# panel button, right-click or Esc; empty non-hit cells
			# keep inspecting terrain without dropping the aim.
			var aim := _skill_aim_unit()
			if aim != null and (u == aim or skill_confirm_cell or skill_cell_aim == aim):
				_do_skill(aim)
			elif u != null and state.skill_targets(selected, str(pending.skill)).has(u):
				pending["aim_uid"] = u.uid
				hover_tile = tile
				inspect_tile = Vector2i(-1, -1)
				_refresh_all()
			elif skill_cell_aim != null:
				pending["aim_uid"] = skill_cell_aim.uid
				hover_tile = tile
				inspect_tile = Vector2i(-1, -1)
				_refresh_all()
			else:
				# Tapping an invalid unit keeps aiming instead of
				# silently cancelling the skill (cancel button /
				# right-click / Esc still cancel).
				hover_tile = tile
				inspect_tile = Vector2i(-1, -1)
				_refresh_all()
		"combo_target":
			if u != null and u.side == "enemy" and state.targets_in_range(selected, selected.pos, state.eff_rng(selected)).has(u):
				_do_combo(u)
			else:
				cancel_action()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			if _overlay.get_child_count() > 0:
				return
			if mode != "idle" or menu_page != "main":
				cancel_action()
			else:
				_open_pause()
			get_viewport().set_input_as_handled()

# ---- actions ------------------------------------------------------------------
func _after_action(next_mode: String = "idle") -> void:
	busy = true
	_refresh_all()
	await _wait_anim()
	busy = false
	if state.outcome != "":
		_on_outcome()
		return
	if selected != null and selected.alive and selected.bonus_move_left > 0 and state.units.has(selected):
		mode = "move"  # seiryu hit-and-run: stay selected for bonus move
	elif selected != null and (not selected.alive or selected.acted or not state.units.has(selected)):
		selected = null
		mode = "idle"
	else:
		mode = next_mode if selected != null else "idle"
	pending = {}
	menu_page = "main"
	_refresh_all()
	await _check_mid_events()
	_check_auto_end()

func _check_auto_end() -> void:
	if over or busy or state.phase != "player" or state.outcome != "":
		return
	if SaveStore.is_tutorial_hints_enabled():
		# Hints on: never auto-end. The flashing END TURN button is
		# the lesson; the player presses it themselves.
		_refresh_top()
		_refresh_actions()
		return
	for u: BattleUnit in state.side_units("player"):
		if not u.protected_ally and (not u.acted or u.bonus_move_left > 0):
			return
	var generation := _battle_generation
	await _sleep(0.5)
	if generation != _battle_generation or busy or over or state.phase != "player" or state.outcome != "":
		return
	for u2: BattleUnit in state.side_units("player"):
		if not u2.protected_ally and (not u2.acted or u2.bonus_move_left > 0):
			return
	_on_end_pressed()

func _do_move(tile: Vector2i) -> void:
	if state.act_move(selected, tile):
		mode = "action"
		await _after_action("action")

func _do_attack(target: BattleUnit) -> void:
	if state.act_attack(selected, target):
		await _after_action()

func _do_skill(target: BattleUnit) -> void:
	if state.act_skill(selected, str(pending.skill), target):
		await _after_action()

func _do_combo(target: BattleUnit) -> void:
	if state.act_combo(selected, pending.partner, target):
		await _after_action()

## Stage-2 guide fusion: fuse the guided pair, then mark a glowing
## destination so the player moves the fusion and sees an unmoved
## pair's fusion can still move. Falls back to the contrast note if
## no destination is reachable (never soft-locks).
func _tutorial_do_fuse(opt: Dictionary) -> void:
	selected = _guided_unit()
	await _do_fuse(opt)
	if selected == null or not selected.is_fused():
		_tutorial_step = "fuse_note"
		_refresh_all()
		return
	var best := Vector2i(-1, -1)
	for dest: Vector2i in state.reachable(selected).keys():
		if dest == selected.pos:
			continue
		if best.x < 0 or dest.x > best.x or (dest.x == best.x and absi(dest.y - selected.pos.y) < absi(best.y - selected.pos.y)):
			best = dest
	if best.x < 0:
		_tutorial_step = "fuse_note"
	else:
		state.tutorial_dest = best
		_tutorial_step = "fuse_move"
	_refresh_all()

func _do_fuse(opt: Dictionary) -> void:
	var u := selected
	var before_uids: Dictionary = {}
	for x: BattleUnit in state.units:
		before_uids[x.uid] = true
	if state.act_fuse(u, opt.partners):
		var fused: BattleUnit = null
		for x: BattleUnit in state.units:
			if x.is_fused() and not before_uids.has(x.uid):
				fused = x
		selected = fused
		# Unmoved sources -> the fusion can still move (blue tiles);
		# any source already moved -> straight to action commands.
		var next_mode := "move" if fused != null and not fused.moved else "action"
		mode = next_mode
		await _after_action(next_mode)

func _do_split() -> void:
	if state.act_split(selected):
		selected = null
		await _after_action()

func _do_awaken() -> void:
	if state.act_awaken(selected):
		await _after_action("action")

func _do_infuse() -> void:
	if state.act_infuse(selected):
		await _after_action()

func _do_wait() -> void:
	if state.act_wait(selected):
		await _after_action()

func _do_undo() -> void:
	if state.act_undo_move(selected):
		mode = "move"
		if _tutorial_on() and _tutorial_step == "undo":
			_tutorial_step = "move_again"
		await _after_action("move")

# ---- turn flow ----------------------------------------------------------------
func _on_end_pressed() -> void:
	if busy or over or state.phase != "player":
		return
	if _tutorial_on() and _tutorial_step != "end":
		return
	if _tutorial_on():
		_finish_tutorial()
	selected = null
	inspect = null
	mode = "idle"
	busy = true
	_refresh_all()
	state.end_player_phase()
	if state.outcome != "":
		await _wait_anim()
		busy = false
		_on_outcome()
		return
	busy = false
	await _check_mid_events()
	busy = true
	await _banner(UiKit.T("敵方回合"), UiKit.BAD)
	_refresh_all()
	var guard := 0
	# Enemy phase compression (Chen 2026-12-29): logic still runs one
	# unit at a time in the original order (identical decisions, RNG
	# and results), but consecutive move-only enemies are batched so
	# their walks play simultaneously. Any attack/skill/fusion event
	# flushes the batch and plays sequentially as before.
	var batch := 0
	while state.phase == "enemy" and state.outcome == "" and guard < 500:
		guard += 1
		_enemy_step_attacked = false
		var more := state.enemy_step()
		_refresh_top()
		batch += 1
		if _enemy_step_attacked or not more or batch >= 4 or state.outcome != "":
			await _wait_anim()
			await _sleep(0.3)
			batch = 0
		if not more:
			break
	if state.phase == "enemy" and state.outcome == "":
		# Guard exhausted (should not happen): force the phase to end
		# instead of soft-locking in the enemy phase.
		push_error("[battle] enemy phase guard exhausted, forcing finish")
		while state.phase == "enemy" and state.outcome == "":
			state.enemy_step()
	await _wait_anim()
	if state.outcome != "":
		busy = false
		_on_outcome()
		return
	_refresh_all()
	await _banner(UiKit.T("第 {n} 回合・我方行動", {"n": state.turn}), UiKit.CYAN)
	busy = false
	await _check_mid_events()
	_refresh_all()
	_check_auto_end()

func _banner(text: String, color: Color) -> void:
	var strip := ColorRect.new()
	strip.color = Color(0.02, 0.04, 0.09, 0.82)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.position = Vector2(0, 300)
	strip.size = Vector2(1280, 90)
	var lab := UiKit.label(text, 40, color)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.position = Vector2.ZERO
	lab.size = strip.size
	strip.add_child(lab)
	var line := ColorRect.new()
	line.color = color
	line.size = Vector2(1280, 3)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(line)
	_banner_layer.add_child(strip)
	strip.modulate.a = 0.0
	var sp := view.speed()
	var tw := create_tween()
	tw.tween_property(strip, "modulate:a", 1.0, 0.18 / sp)
	tw.tween_interval(0.55 / sp)
	tw.tween_property(strip, "modulate:a", 0.0, 0.22 / sp)
	await tw.finished
	strip.queue_free()

# ---- overlays -----------------------------------------------------------------
func _modal(width: float, height: float) -> VBoxContainer:
	UiKit.clear(_overlay)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.03, 0.08, 0.72)
	UiKit.full(dim)
	_overlay.add_child(dim)
	var panel := UiKit.panel(Color("0f192b"), UiKit.ORANGE, 10)
	UiKit.at(panel, (1280.0 - width) / 2.0, (720.0 - height) / 2.0, width, height)
	_overlay.add_child(panel)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	return box

func _close_overlay() -> void:
	UiKit.clear(_overlay)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _show_briefing(first: bool) -> void:
	var stage := GameData.stage(stage_index)
	var box := _modal(760, 616)
	box.add_child(UiKit.label(UiKit.T("作戰簡報"), 14, UiKit.CYAN))
	box.add_child(UiKit.label(UiKit.T("ui.stage_title", {"i": stage_index + 1, "n": GameData.stage_name(stage)}), 30, UiKit.ORANGE_HI))
	box.add_child(UiKit.wrap_label(GameData.stage_summary(stage), 15, UiKit.TEXT))
	box.add_child(UiKit.label(UiKit.T("ui.objective", {"value": GameData.stage_goal(stage)}), 16, UiKit.GOLD))
	box.add_child(HSeparator.new())
	box.add_child(UiKit.label(UiKit.T("提示"), 15, UiKit.CYAN))
	for tip_index: int in range((stage.tips as Array).size()):
		box.add_child(UiKit.wrap_label("・" + GameData.stage_tip(str(stage.id), tip_index, str(stage.tips[tip_index])), 14, UiKit.TEXT))
	box.add_child(HSeparator.new())
	box.add_child(UiKit.label(UiKit.T("基本操作"), 15, UiKit.CYAN))
	box.add_child(UiKit.wrap_label(UiKit.T("tutorial.basics"), 15, UiKit.GOLD))
	for line: String in [
		"1. 左鍵點選我方機體,藍色格為可移動範圍,點擊即可移動。",
		"2. 移動後在右側選擇指令:攻擊、技能、連攜、合體、待機。",
		"tutorial.briefing_undo",
		"tutorial.briefing_range",
		"tutorial.briefing_end",
	]:
		box.add_child(UiKit.wrap_label(UiKit.T(line), 14, UiKit.MUTED))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var b := UiKit.button(UiKit.T("開始作戰") if first else UiKit.T("關閉"), "primary", Vector2(0, 46), 18)
	b.pressed.connect(func() -> void:
		_close_overlay()
		if first:
			_banner_start())
	box.add_child(b)

func _banner_start() -> void:
	await _banner(UiKit.T("第 {n} 回合・我方行動", {"n": 1}), UiKit.CYAN)

func _story_chapter() -> int:
	return campaign.seal_chapter_current() if stage_index == 9 else 1

## Skip routing (Chen 2027-01-02): stages 1-2 with the tutorial guide
## still pending only skip the dialogue segment; the guide steps must
## be walked or the toggle turned off. Everywhere else one tap skips
## the whole story segment.
func _skip_mode() -> String:
	if stage_index in [0, 1] and SaveStore.wants_tutorial_guide(stage_index, state.alert_level if state != null else 0, campaign.is_replay(stage_index)):
		return "dialogue"
	return "story"

## Mid-battle story events: evaluated at action/phase boundaries, each
## fires once per battle, dialogue pauses input and resumes cleanly.
## Skipping only skips lines; event effects already applied in logic.
func _mid_trigger_met(trigger: Dictionary) -> bool:
	match str(trigger.get("type", "")):
		"turn_start":
			return state.turn >= int(trigger.get("turn", 99)) and state.phase == "player"
		"first_fusion":
			for u: BattleUnit in state.side_units("player"):
				if u.is_fused():
					return true
			return int(state.stats.get("fusions", 0)) > 0
		"occupy_hold":
			return state.hold_turns >= int(trigger.get("count", 1))
		"boss_hp_below":
			for u2: BattleUnit in state.side_units("enemy"):
				if u2.boss and u2.alive and u2.hp_ratio() < float(trigger.get("ratio", 0.5)):
					return true
			return false
		"boss_down":
			return state.seal_phase >= 2
		"dark_reinforce":
			return state.seal_reinforced
		"enemy_half":
			var alive := 0
			for u3: BattleUnit in state.side_units("enemy"):
				if not u3.structure:
					alive += 1
			return _initial_enemies > 0 and alive * 2 <= _initial_enemies and alive > 0
		"turrets_destroyed":
			var left := 0
			for u4: BattleUnit in state.side_units("enemy"):
				if u4.base_id == "defense_turret" and u4.alive:
					left += 1
			return _initial_turrets - left >= int(trigger.get("count", 2))
	return false

func _check_mid_events() -> void:
	if _mid_playing or over or state == null or state.outcome != "" or _tutorial_on():
		return
	for ev: Dictionary in _mid_events:
		var eid := str(ev.get("id", ""))
		if _mid_fired.has(eid):
			continue
		if not _mid_trigger_met(ev.get("trigger", {})):
			continue
		_mid_fired[eid] = true
		_mid_playing = true
		var was_busy := busy
		busy = true
		_refresh_all()
		_story_dialogue = StoryDialogue.new()
		_story_dialogue.setup(ev.get("lines", []), false, _skip_mode())
		add_child(_story_dialogue)
		await _story_dialogue.finished
		if _story_dialogue != null:
			_story_dialogue.queue_free()
			_story_dialogue = null
		busy = was_busy
		_mid_playing = false
		_refresh_all()
		await _check_mid_events()
		return

func _play_start_story() -> void:
	var sequence: Array = []
	if state.alert_level == 1:
		sequence.append({"speaker": "系統", "text": "系統警告：AI已適應你的戰術，敵軍全體強化，首領更穿戴了未解封的CAS外掛！", "alert": true})
	elif state.alert_level == 2:
		sequence.append({"speaker": "系統", "text": "紅色警報：失控核心覺醒！敵軍精英可能發動黑暗合體，務必速戰速決！", "alert": true})
	elif state.alert_level == 3:
		sequence.append({"speaker": "系統", "text": "紫色警報：AI已完成戰術進化，普通敵軍升階為光學迷彩機械豹與重裝盾衛，務必逐台擊破！", "alert": true})
	elif state.alert_level >= 4:
		sequence.append({"speaker": "系統", "text": "黑金警報：最高警戒！首領穿戴雙CAS外掛，敵軍合體上限提升至三組——證明你是Zi紀元的霸主！", "alert": true})
	if not _story_enabled and sequence.is_empty():
		_show_briefing(true)
		return
	if _story_enabled:
		sequence.append_array(StoryDialogue.load_lines(stage_index, "start", _story_chapter()))
	if sequence.is_empty():
		_show_briefing(true)
		return
	if stage_index == 3:
		await _boss_intro_fx()
	busy = true
	_refresh_all()
	_story_dialogue = StoryDialogue.new()
	_story_dialogue.setup(sequence, stage_index == 0, _skip_mode())
	_story_dialogue.finished.connect(_on_start_story_finished)
	add_child(_story_dialogue)

func _boss_intro_fx() -> void:
	var flash := ColorRect.new()
	flash.color = Color(1.0, 0.05, 0.1, 0.0)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(flash)
	add_child(flash)
	move_child(flash, get_child_count() - 1)
	var original := position
	var tw := create_tween()
	for i in range(8):
		var amp := 7.0 * (1.0 - float(i) / 9.0)
		tw.tween_property(self, "position", original + Vector2((-1.0 if i % 2 == 0 else 1.0) * amp, (1.0 if i % 3 == 0 else -1.0) * amp * 0.55), 0.04)
		tw.parallel().tween_property(flash, "color:a", 0.22 if i % 2 == 0 else 0.06, 0.04)
	tw.tween_property(self, "position", original, 0.08)
	tw.parallel().tween_property(flash, "color:a", 0.0, 0.08)
	await tw.finished
	position = original
	flash.queue_free()

func _on_start_story_finished() -> void:
	if _story_dialogue != null:
		_story_dialogue.queue_free()
		_story_dialogue = null
	busy = true
	_refresh_all()
	await _banner_start()
	busy = false
	_refresh_all()

func _play_end_story(result: String, data: Dictionary) -> void:
	if not _story_enabled:
		if result == "victory" and stage_index == 9 and campaign.seal_done():
			_show_thanks_dialog(result, data)
		else:
			finished.emit(result, data)
		return
	# Victory plays the stage "end" story; defeat plays its own retreat
	# story (Chen, 2026-12-22: defeat must not reuse the victory lines).
	# _story_enabled is only true before the first clear, so replay
	# defeats go straight to results with no story and no advice,
	# matching the first-failure advice rule.
	var sequence := StoryDialogue.load_lines(stage_index, "end" if result == "victory" else "defeat", _story_chapter())
	if result != "victory" and campaign.is_first_attempt(stage_index):
		for tip_key: String in Campaign.defeat_story_tips(stage_index, state.stats):
			sequence.append({"speaker": "副官", "text": tip_key})
	if sequence.is_empty():
		finished.emit(result, data)
		return
	busy = true
	_refresh_all()
	_story_dialogue = StoryDialogue.new()
	_story_dialogue.setup(sequence, false, _skip_mode())
	_story_dialogue.finished.connect(func() -> void: _on_end_story_finished(result, data))
	add_child(_story_dialogue)

func _on_end_story_finished(result: String, data: Dictionary) -> void:
	if _story_dialogue != null:
		_story_dialogue.queue_free()
		_story_dialogue = null
	if result == "victory" and (stage_index == 4 or (stage_index == 9 and campaign.seal_done())):
		_show_thanks_dialog(result, data)
		return
	busy = false
	finished.emit(result, data)

func _show_thanks_dialog(result: String, data: Dictionary) -> void:
	busy = true
	var box := _modal(640, 300)
	var arc_prefix := "result.arc2_" if stage_index == 9 else "result.arc_"
	box.add_child(UiKit.label(UiKit.T(arc_prefix + "complete"), 28, UiKit.ORANGE_HI))
	box.add_child(UiKit.wrap_label(UiKit.T(arc_prefix + "thanks"), 18, UiKit.TEXT))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var button := UiKit.button(UiKit.T("result.view_results"), "primary", Vector2(0, 48), 18)
	button.pressed.connect(func() -> void:
		_close_overlay()
		busy = false
		finished.emit(result, data))
	box.add_child(button)

func _open_pause() -> void:
	if busy or over:
		return
	var box := _modal(420, 624)
	box.add_child(UiKit.label(UiKit.T("暫停"), 28, UiKit.ORANGE_HI))
	var items := [
		[UiKit.T("繼續作戰"), "primary", func() -> void: _close_overlay()],
		[UiKit.T("作戰簡報"), "normal", func() -> void: _show_briefing(false)],
		[UiKit.T("重新開始本關"), "normal", func() -> void:
			_close_overlay()
			_restart()],
		[UiKit.T("放棄作戰,返回營地"), "danger", func() -> void:
			_close_overlay()
			quit_to_camp.emit()],
		[UiKit.T("返回標題畫面"), "danger", func() -> void:
			_close_overlay()
			quit_to_title.emit()],
	]
	for it: Array in items:
		var b := UiKit.button(str(it[0]), str(it[1]), Vector2(0, 46), 17)
		b.pressed.connect(it[2])
		box.add_child(b)
	box.add_child(UiKit.audio_toggle_button("bgm", Vector2(0, 46)))
	box.add_child(UiKit.audio_toggle_button("attack_sfx", Vector2(0, 46)))
	box.add_child(UiKit.tutorial_toggle_button(Vector2(0, 46), func() -> void:
		if not SaveStore.is_tutorial_hints_enabled() and _tutorial_on():
			_skip_tutorial()
		_refresh_all()))
	var language := UiKit.button(I18n.locale_label(), "ghost", Vector2(0, 46), 17)
	language.pressed.connect(func() -> void:
		# _on_locale_changed already rebuilds HUD + panel; only the
		# pause overlay (cleared by the rebuild) needs reopening.
		I18n.cycle_locale()
		_open_pause())
	box.add_child(language)

func _restart() -> void:
	selected = null
	inspect = null
	pending = {}
	mode = "idle"
	over = false
	busy = false
	log_lines.clear()
	_log_label.text = ""
	_start()

func _on_outcome() -> void:
	if over:
		return
	over = true
	var result := state.outcome
	campaign.note_discoveries(state.discovered)
	var data: Dictionary = {"stats": state.stats, "turns": state.turn}
	if not trial_context.is_empty():
		data["trial_context"] = trial_context.duplicate(true)
	if result == "victory":
		data["reward"] = campaign.apply_trial_victory(trial_context, state.discovered) if not trial_context.is_empty() else campaign.apply_victory(stage_index, state.turn, state.discovered, state.stats)
	campaign.save()
	_refresh_all()
	await _banner(UiKit.T("作戰成功!") if result == "victory" else UiKit.T("作戰失敗…"), UiKit.GOLD if result == "victory" else UiKit.BAD)
	if result == "victory" and stage_index in [0, 2]:
		await view.play_core_capture(state.side_units("player"))
	if result == "victory" and stage_index == 4:
		await view.play_victory_beams(state.side_units("player"))
		await view.play_sky_tower()
	_play_end_story(result, data)
