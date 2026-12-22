extends Control
## Router between title, camp, battle and result screens.

const OpenSourceLicenses := preload("res://scripts/manus/open_source_licenses.gd")

var screen_name := ""
var current_screen: Node = null
var campaign: Campaign = null
var stage_index := 0
var _screen_cache: Dictionary = {} # reuse hub screens: rebuilding CJK labels is the phone screen-switch lag
var _transitioning := false

func _ready() -> void:
	UiKit.full(self)
	var base := ColorRect.new()
	base.color = UiKit.BG
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(base)
	add_child(base)
	show_title()

func _input(event: InputEvent) -> void:
	# Browsers only allow audio after a real gesture; first tap/click/key
	# unlocks BGM (the pending title track then starts immediately).
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey:
		if event.is_pressed():
			AudioDirector.unlock_audio()


func _swap(name_: String, node: Node) -> void:
	if current_screen != null and current_screen != node:
		remove_child(current_screen)
		if not _screen_cache.values().has(current_screen):
			current_screen.queue_free()
	current_screen = node
	screen_name = name_
	add_child(node)
	# Title / command center / camp / result share the lighter hot-blooded
	# theme; battle switches to the electronic-rock arrangement.
	AudioDirector.play_music("music.gameplay" if name_ == "battle" else "music.title", 0.8)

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
		s.open_ai_challenge.connect(func() -> void: show_command_center("ai"))
		s.open_pvp.connect(func() -> void: show_command_center("pvp"))
		s.to_title.connect(show_title)
	_swap("command_center", s)
	if cached:
		s._on_locale_changed("") # refresh header + content in place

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
	if _transitioning:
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
	var finished_stage := stage_index
	var s := ResultScreen.new()
	s.setup(campaign, finished_stage, result, data)
	s.to_camp.connect(show_command_center)
	s.retry.connect(func() -> void: start_battle(finished_stage))
	s.next_stage.connect(func() -> void: start_battle(finished_stage + 1))
	s.language_changed.connect(func() -> void: _on_battle_finished(result, data))
	_swap("result", s)
