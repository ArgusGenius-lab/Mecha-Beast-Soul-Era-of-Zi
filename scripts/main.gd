extends Control
## Router between title, camp, battle and result screens.

const OpenSourceLicenses := preload("res://scripts/manus/open_source_licenses.gd")

var screen_name := ""
var current_screen: Node = null
var campaign: Campaign = null
var stage_index := 0

func _ready() -> void:
	UiKit.full(self)
	var base := ColorRect.new()
	base.color = UiKit.BG
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(base)
	add_child(base)
	show_title()

func _swap(name_: String, node: Node) -> void:
	if current_screen != null:
		remove_child(current_screen)
		current_screen.queue_free()
	current_screen = node
	screen_name = name_
	add_child(node)

func show_title() -> void:
	var s := TitleScreen.new()
	s.new_campaign.connect(start_new_campaign)
	s.continue_campaign.connect(continue_campaign)
	s.open_licenses.connect(func() -> void: OpenSourceLicenses.open(self))
	_swap("title", s)

func start_new_campaign() -> void:
	campaign = Campaign.new()
	campaign.new_game()
	campaign.save()
	show_camp()

func continue_campaign() -> void:
	campaign = Campaign.load_saved()
	show_camp()

func show_camp() -> void:
	if campaign == null:
		campaign = Campaign.load_saved()
	var s := CampScreen.new()
	s.setup(campaign)
	s.sortie.connect(start_battle)
	s.to_title.connect(show_title)
	_swap("camp", s)

func start_battle(index: int) -> void:
	if campaign == null:
		campaign = Campaign.load_saved()
	stage_index = clampi(index, 0, GameData.stage_count() - 1)
	var s := BattleScreen.new()
	s.setup(campaign, stage_index)
	s.finished.connect(_on_battle_finished)
	s.quit_to_camp.connect(show_camp)
	s.quit_to_title.connect(show_title)
	_swap("battle", s)

func _on_battle_finished(result: String, data: Dictionary) -> void:
	var s := ResultScreen.new()
	s.setup(campaign, stage_index, result, data)
	s.to_camp.connect(show_camp)
	s.retry.connect(func() -> void: start_battle(stage_index))
	s.next_stage.connect(func() -> void: start_battle(stage_index + 1))
	_swap("result", s)
