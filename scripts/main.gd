extends Control
## Router between title, camp, battle and result screens.

const OpenSourceLicenses := preload("res://scripts/manus/open_source_licenses.gd")

var screen_name := ""
var current_screen: Node = null
var campaign: Campaign = null
var stage_index := 0
var _screen_cache: Dictionary = {} # reuse hub screens: rebuilding CJK labels is the phone screen-switch lag
var _transitioning := false
var _fade: ColorRect = null
var _fade_line: ColorRect = null
var _fade_tween: Tween = null
# Mech gate transition (Chen 2026-12-29: longer, with a real
# open/close feel): metal doors close over the old screen, hold with
# a signal glitch, then open on the new screen. 0.28 + 0.10 + 0.28.
const GATE_CLOSE := 0.28
const GATE_HOLD := 0.10
const GATE_OPEN := 0.28
var _gate: Control = null
var _gate_left: ColorRect = null
var _gate_right: ColorRect = null
var _gate_seam: ColorRect = null
var _gate_busy := false
var _pending_name := ""
var _pending_node: Node = null
var _seen_screens: Dictionary = {}

static func gate_transition_seconds() -> float:
	return GATE_CLOSE + GATE_HOLD + GATE_OPEN

func _ready() -> void:
	UiKit.full(self)
	var base := ColorRect.new()
	base.color = UiKit.BG
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(base)
	add_child(base)
	# Screen transition gate (Chen 2026-12-29): a short black fade with
	# a cyan scan line on every swap. The overlay eats input while
	# opaque, so a tap can never fall through to the next screen's
	# same-slot button; it is click-through again once faded.
	_fade = ColorRect.new()
	_fade.color = Color(0.01, 0.02, 0.05, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(_fade)
	add_child(_fade)
	_fade_line = ColorRect.new()
	_fade_line.color = Color(UiKit.CYAN, 0)
	_fade_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_line.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_fade_line.position = Vector2(-640, 356)
	_fade_line.size = Vector2(1280, 3)
	_fade.add_child(_fade_line)
	_build_gate()
	show_title()

func _build_gate() -> void:
	_gate = Control.new()
	_gate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(_gate)
	add_child(_gate)
	_gate_left = _gate_door(true)
	_gate_right = _gate_door(false)
	_gate.add_child(_gate_left)
	_gate.add_child(_gate_right)
	_gate_seam = ColorRect.new()
	_gate_seam.color = Color(UiKit.CYAN, 0)
	_gate_seam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gate_seam.position = Vector2(638, 0)
	_gate_seam.size = Vector2(4, 720)
	_gate.add_child(_gate_seam)

func _gate_rect(parent: Control, pos: Vector2, size_: Vector2, color: Color) -> void:
	var r := ColorRect.new()
	r.color = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.position = pos
	r.size = size_
	parent.add_child(r)

## One super-alloy door (Chen 2026-12-29: the whole leaf must read as
## a solid alloy plate, not just the centre strip): full-height plate
## with a 2x3 grid of bevelled armor panels, brushed-metal lines,
## rivets and panel seams, all program-drawn (no new art). The
## original centre strip is kept: orange inner edge, gold hazard
## ticks and the cyan seam (added in _build_gate).
func _gate_door(left: bool) -> ColorRect:
	var door := ColorRect.new()
	door.color = Color("26344c")
	door.mouse_filter = Control.MOUSE_FILTER_IGNORE
	door.position = Vector2(-648 if left else 1280, 0)
	door.size = Vector2(648, 720)
	# Brushed-metal grain: fine horizontal lines across the whole leaf.
	for i in 36:
		var tone := Color(1, 1, 1, 0.045) if i % 2 == 0 else Color(0, 0, 0, 0.10)
		_gate_rect(door, Vector2(0, i * 20), Vector2(648, 2), tone)
	# Armor panel grid: 2 columns x 3 rows, each panel bevelled
	# (light top/left, dark bottom/right) so the plate has thickness.
	for col in 2:
		for row in 3:
			var px := 18.0 + col * 312.0
			var py := 18.0 + row * 232.0
			var pw := 300.0
			var ph := 220.0
			_gate_rect(door, Vector2(px, py), Vector2(pw, ph), Color("31435f"))
			_gate_rect(door, Vector2(px, py), Vector2(pw, 4), Color(1, 1, 1, 0.28))
			_gate_rect(door, Vector2(px, py), Vector2(4, ph), Color(1, 1, 1, 0.18))
			_gate_rect(door, Vector2(px, py + ph - 4), Vector2(pw, 4), Color(0, 0, 0, 0.45))
			_gate_rect(door, Vector2(px + pw - 4, py), Vector2(4, ph), Color(0, 0, 0, 0.35))
			# Inner recessed field + centre spine for cast-metal depth.
			_gate_rect(door, Vector2(px + 16, py + 16), Vector2(pw - 32, ph - 32), Color("2a3a56"))
			_gate_rect(door, Vector2(px + 16, py + ph * 0.5 - 3), Vector2(pw - 32, 6), Color(0, 0, 0, 0.28))
			_gate_rect(door, Vector2(px + 16, py + ph * 0.5 + 3), Vector2(pw - 32, 2), Color(1, 1, 1, 0.12))
			# Rivets at panel corners.
			for rx in [px + 10, px + pw - 18]:
				for ry in [py + 10, py + ph - 18]:
					_gate_rect(door, Vector2(rx, ry), Vector2(8, 8), Color("8fa6c4"))
					_gate_rect(door, Vector2(rx + 2, ry + 2), Vector2(3, 3), Color(1, 1, 1, 0.55))
	# Panel seams between the grid cells.
	_gate_rect(door, Vector2(324, 0), Vector2(4, 720), Color(0, 0, 0, 0.5))
	_gate_rect(door, Vector2(0, 244), Vector2(648, 4), Color(0, 0, 0, 0.5))
	_gate_rect(door, Vector2(0, 476), Vector2(648, 4), Color(0, 0, 0, 0.5))
	# Outer frame shadow so the leaf edge reads against the screen.
	_gate_rect(door, Vector2(0 if left else 640, 0), Vector2(8, 720), Color(0, 0, 0, 0.4))
	# Original centre strip, kept as Chen asked: orange inner edge
	# plus gold hazard ticks (cyan seam is added in _build_gate).
	_gate_rect(door, Vector2(640 if left else 0, 0), Vector2(8, 720), UiKit.ORANGE)
	for i in 9:
		_gate_rect(door, Vector2(612 if left else 16, 36 + i * 80),
			Vector2(20, 8), Color(UiKit.GOLD, 0.85))
	return door

## Capture/test hook: pose the doors fully closed.
func debug_pose_gate_closed() -> void:
	move_child(_gate, get_child_count() - 1)
	_gate_left.position.x = -8
	_gate_right.position.x = 640
	_gate_seam.color.a = 0.9
	_gate.mouse_filter = Control.MOUSE_FILTER_STOP

## Capture/test hook: pose the doors half open (alloy leaves sliding).
func debug_pose_gate_half() -> void:
	move_child(_gate, get_child_count() - 1)
	_gate_left.position.x = -328
	_gate_right.position.x = 960
	_gate_seam.color.a = 0.45
	_gate.mouse_filter = Control.MOUSE_FILTER_STOP


func _input(event: InputEvent) -> void:
	# Browsers only allow audio after a real gesture; first tap/click/key
	# unlocks BGM (the pending title track then starts immediately).
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey:
		if event.is_pressed():
			AudioDirector.unlock_audio()


func _swap(name_: String, node: Node) -> void:
	var first := screen_name == ""
	var same := screen_name == name_ and _pending_node == null
	var reduced := bool(TuningStore.get_value("ui.reduced_motion", false))
	if first or same or reduced or _gate == null:
		_perform_swap(name_, node, first, same, reduced)
		return
	# Gate path: doors close over the CURRENT screen first, the swap
	# happens behind closed doors, then they open on the new screen.
	# A newer request replaces the pending one (latest wins), so fast
	# repeated switching can never stack or soft-lock.
	if _pending_node != null and _pending_node != node \
			and not _screen_cache.values().has(_pending_node):
		_pending_node.queue_free()
	_pending_name = name_
	_pending_node = node
	if _gate_busy:
		return
	_gate_busy = true
	_run_gate()

func _run_gate() -> void:
	move_child(_gate, get_child_count() - 1)
	_gate.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_gate_left, "position:x", -8.0, GATE_CLOSE) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_gate_right, "position:x", 640.0, GATE_CLOSE) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_gate_seam, "color:a", 0.9, GATE_CLOSE)
	tw.set_parallel(false)
	# Behind closed doors: swap screens, brief glitch hold.
	tw.tween_callback(func() -> void:
		if _pending_node != null:
			_perform_swap(_pending_name, _pending_node, false, false, false)
			_pending_name = ""
			_pending_node = null
		move_child(_gate, get_child_count() - 1))
	for jitter: float in [3.0, -3.0, 2.0, 0.0]:
		tw.tween_property(_gate, "position:x", jitter, GATE_HOLD / 4.0)
	tw.set_parallel(true)
	tw.tween_property(_gate_left, "position:x", -648.0, GATE_OPEN) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_gate_right, "position:x", 1280.0, GATE_OPEN) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_gate_seam, "color:a", 0.0, GATE_OPEN)
	tw.set_parallel(false)
	tw.tween_callback(func() -> void:
		_gate.position.x = 0
		_gate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_gate_busy = false
		if _pending_node != null:
			_gate_busy = true
			_run_gate())

func _perform_swap(name_: String, node: Node, first: bool, same: bool, reduced: bool) -> void:
	if current_screen != null and current_screen != node:
		remove_child(current_screen)
		if not _screen_cache.values().has(current_screen):
			current_screen.queue_free()
	current_screen = node
	screen_name = name_
	var returning: bool = _seen_screens.has(node.get_instance_id())
	add_child(node)
	_seen_screens[node.get_instance_id()] = true
	if returning and node.has_method("_refresh_locale_content"):
		# Cached hub screens refresh after the gate lets them back in;
		# their pre-swap refresh ran off-tree and only marked dirty.
		node.call("_refresh_locale_content")
	if not first and _fade != null and (same or reduced):
		# Same-screen rebuilds (language switch) and reduced motion
		# keep the short fade; full gate only for real screen changes.
		move_child(_fade, get_child_count() - 1)
		if _fade_tween != null and _fade_tween.is_valid():
			_fade_tween.kill()
		var dur := 0.08 if reduced else 0.12
		_fade.color.a = 0.4 if reduced else 0.88
		_fade_line.color.a = 0.0 if reduced else 0.75
		_fade.mouse_filter = Control.MOUSE_FILTER_STOP
		_fade_tween = create_tween()
		_fade_tween.tween_property(_fade, "color:a", 0.0, dur)
		_fade_tween.parallel().tween_property(_fade_line, "color:a", 0.0, dur)
		_fade_tween.tween_callback(func() -> void: _fade.mouse_filter = Control.MOUSE_FILTER_IGNORE)
	# Chen BGM picks: epic-light choir general, orchestral march battle,
	# mecha OP on the camp sortie (stage select) tab, flamenco duel for
	# boss stages, mystery ambience in the trial tower, choir/oboe
	# one-shots on the result screen.
	var cue := "music.title"
	if name_ == "battle":
		cue = _battle_music_cue()
	elif name_ == "trial_tower":
		cue = "music.trial"
	elif name_ == "result":
		cue = "music.victory" if str(current_screen.get("result")) == "victory" else "music.defeat"
	elif name_ == "camp" and current_screen != null and str(current_screen.get("tab")) == "出擊":
		cue = "music.stage_select"
	AudioDirector.play_music(cue, 0.8)
	if name_ == "result":
		AudioDirector.speak_result(str(current_screen.get("result")) == "victory")


## Battle track by context: trial battles keep the tower ambience
## (guardians get the boss duel), boss stages get the flamenco duel,
## everything else the orchestral march.
func _battle_music_cue() -> String:
	var trial: Dictionary = current_screen.get("trial_context") if current_screen != null else {}
	if not trial.is_empty():
		return "music.boss" if bool(trial.get("guardian", false)) else "music.trial"
	var stage: Dictionary = campaign.stage_for_battle(stage_index) if campaign != null else GameData.stage(stage_index)
	for enemy: Array in stage.get("enemies", []):
		if not enemy.is_empty() and bool(GameData.unit_def(str(enemy[0])).get("boss", false)):
			return "music.boss"
	return "music.gameplay"

func show_title() -> void:
	var s := TitleScreen.new()
	s.new_campaign.connect(start_new_campaign)
	s.continue_campaign.connect(continue_campaign)
	s.open_licenses.connect(func() -> void: OpenSourceLicenses.open(self))
	s.language_changed.connect(show_title)
	_swap("title", s)

func start_new_campaign() -> void:
	campaign = Campaign.new()
	campaign.new_game()
	campaign.save()
	show_command_center()

func continue_campaign() -> void:
	campaign = Campaign.load_saved()
	show_command_center()

func show_command_center(mode: String = "home") -> void:
	if campaign == null:
		campaign = Campaign.load_saved()
	var cached: bool = _screen_cache.has("command_center")
	var s: CommandCenter = _screen_cache.get("command_center", CommandCenter.new())
	_screen_cache["command_center"] = s
	s.setup(campaign, mode)
	if not cached:
		s.open_campaign.connect(func() -> void: show_camp("出擊"))
		s.open_loadout.connect(func() -> void: show_camp("編成"))
		s.open_forge.connect(func() -> void: show_camp("合成爐"))
		s.open_ai_challenge.connect(show_trial_tower)
		s.open_pvp.connect(func() -> void: show_command_center("pvp"))
		s.to_title.connect(show_title)
	_swap("command_center", s)
	if cached:
		s._on_locale_changed("") # refresh header + content in place

func show_trial_tower(region_index: int = 0) -> void:
	if campaign == null:
		campaign = Campaign.load_saved()
	if not campaign.trial_tower_open():
		show_command_center("ai")
		return
	var cached: bool = _screen_cache.has("trial_tower")
	var s: TrialTowerScreen = _screen_cache.get("trial_tower", TrialTowerScreen.new())
	_screen_cache["trial_tower"] = s
	s.setup(campaign, region_index)
	if not cached:
		s.sortie.connect(start_trial_battle)
		s.to_command_center.connect(show_command_center)
	_swap("trial_tower", s)
	if cached and s.has_method("_refresh_locale_content"):
		s._on_locale_changed("")

func start_trial_battle(region_index: int, node_index: int) -> void:
	if _transitioning or _gate_busy or campaign == null:
		return
	var stage_for_trial := 9 if node_index >= 9 else clampi(region_index * 3 + (node_index % 3), 0, GameData.stage_count() - 1)
	if campaign.deployment_for(stage_for_trial).is_empty():
		# Tower entry has no deployment screen: field the full roster
		# instead of silently refusing to start on an empty squad.
		campaign.squad = campaign.roster.keys()
	if campaign.deployment_for(stage_for_trial).is_empty():
		return
	_transitioning = true
	stage_index = stage_for_trial
	var s := BattleScreen.new()
	s.setup_trial(campaign, stage_index, {"region": region_index, "node": node_index, "guardian": node_index >= 9, "disabled_parts": campaign.trial_disabled_parts(region_index), "supports": campaign.trial_supports(region_index), "terminal": campaign.trial_terminal_ready(region_index)})
	s.finished.connect(_on_battle_finished)
	s.quit_to_camp.connect(func(_tab: String = "") -> void: show_trial_tower(region_index))
	s.quit_to_title.connect(show_title)
	_swap("battle", s)
	_transitioning = false

func show_camp(initial_tab: String = "編成") -> void:
	if campaign == null:
		campaign = Campaign.load_saved()
	var cached: bool = _screen_cache.has("camp")
	var s: CampScreen = _screen_cache.get("camp", CampScreen.new())
	_screen_cache["camp"] = s
	s.setup(campaign)
	s.open_tab(initial_tab)
	if not cached:
		s.sortie.connect(start_battle)
		s.to_command_center.connect(show_command_center)
	_swap("camp", s)
	if cached:
		s._switch(s.tab)

func start_battle(index: int) -> void:
	if _transitioning or _gate_busy:
		return
	if campaign == null:
		campaign = Campaign.load_saved()
	# At least 1 deployed unit is required (Chen 2026-12-22); this also
	# guards result-screen retry / next-stage against an empty squad.
	if not campaign.can_sortie(index):
		return
	_transitioning = true
	stage_index = index
	var s := BattleScreen.new()
	s.setup(campaign, stage_index)
	s.finished.connect(_on_battle_finished)
	s.quit_to_camp.connect(show_camp)
	s.quit_to_title.connect(show_title)
	_swap("battle", s)
	_transitioning = false

func _on_battle_finished(result: String, data: Dictionary) -> void:
	var trial_context: Dictionary = data.get("trial_context", {})
	var finished_stage := stage_index
	var s := ResultScreen.new()
	s.setup(campaign, finished_stage, result, data)
	if trial_context.is_empty():
		s.to_camp.connect(show_command_center)
	else:
		s.to_camp.connect(func(_tab: String = "") -> void: show_trial_tower(int(trial_context.get("region", 0))))
	if trial_context.is_empty():
		s.retry.connect(func() -> void: start_battle(finished_stage))
	else:
		s.retry.connect(func() -> void: start_trial_battle(int(trial_context.get("region", 0)), int(trial_context.get("node", 0))))
	s.next_stage.connect(func() -> void: start_battle(finished_stage + 1))
	s.language_changed.connect(func() -> void: _on_battle_finished(result, data))
	_swap("result", s)
