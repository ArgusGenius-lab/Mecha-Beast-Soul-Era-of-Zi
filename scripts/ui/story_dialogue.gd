class_name StoryDialogue
extends Control
## Lightweight story dialogue overlay for pre-battle and post-battle transmissions.

signal finished

const STORY_PATH := "res://data/story_dialogues.json"
const MangaPageScript := preload("res://scripts/ui/manga_page.gd")

var lines: Array = []
var index := 0
var _panel: PanelContainer
var _speaker: Label
var _body: Label
var _hint: Label
var _avatar: TextureRect
var _alert := false
var _intro_mode := false
var _typewriter: Tween = null
var _typewriter_active := false
var _skip_mode := "story"  # story = skip whole segment / dialogue = skip dialogue only (tutorial stages)
var _finished := false
var _manga: Control
var _comic_mode := false
var _ducking := false

static func _root() -> Dictionary:
	if not ResourceLoader.exists(STORY_PATH):
		return {}
	var file := FileAccess.open(STORY_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}

static func load_lines(stage_index: int, phase: String, chapter: int = 1) -> Array:
	var root := _root()
	if root.is_empty():
		return []
	var out: Array = []
	if stage_index == 0 and phase == "start":
		var prologue: Variant = root.get("prologue", [])
		if prologue is Array:
			out.append_array(prologue)
	var stages: Variant = root.get("stages", {})
	if stages is Dictionary:
		var stage_data: Variant = (stages as Dictionary).get(str(stage_index), {})
		if stage_data is Dictionary:
			var node: Dictionary = stage_data
			if chapter > 1:
				var chapters: Variant = node.get("chapters", {})
				if chapters is Dictionary and (chapters as Dictionary).get(str(chapter), {}) is Dictionary:
					node = (chapters as Dictionary)[str(chapter)]
			var lines_v: Variant = node.get(phase, [])
			if lines_v is Array:
				out.append_array(lines_v)
	return out

## Mid-battle story events (Chen 2027-01-02): data-driven triggers in
## story_dialogues.json; BattleScreen evaluates them once per battle.
static func load_mid_events(stage_index: int, chapter: int = 1) -> Array:
	var root := _root()
	var stages: Variant = root.get("stages", {})
	if not stages is Dictionary:
		return []
	var node: Variant = (stages as Dictionary).get(str(stage_index), {})
	if not node is Dictionary:
		return []
	var data: Dictionary = node
	if chapter > 1:
		var chapters: Variant = data.get("chapters", {})
		if chapters is Dictionary and (chapters as Dictionary).get(str(chapter), {}) is Dictionary:
			data = (chapters as Dictionary)[str(chapter)]
	var events: Variant = data.get("mid_events", [])
	return (events as Array).duplicate(true) if events is Array else []

func setup(sequence: Array, intro_mode: bool = false, skip_mode: String = "story") -> void:
	lines = sequence.duplicate(true)
	_intro_mode = intro_mode
	_skip_mode = skip_mode
	# Climax segments (prologue / stage 5 / 9 / 10, flagged comic in data)
	# play as a manga page with the dialogue bubble inside the panels;
	# ordinary dialogue keeps the battlefield dialogue box.
	_comic_mode = MangaPageScript.is_comic_segment(lines)

func _emit_finished() -> void:
	if _finished:
		return
	_finished = true
	if _manga != null:
		_manga.stop_auto()
	# Story over: stop the voice phrase and let the BGM ease back up.
	AudioDirector.stop_story_voice()
	if _comic_mode:
		AudioDirector.end_story_climax_music()
	if _ducking:
		_ducking = false
		AudioDirector.end_story_duck()
	finished.emit()


func _exit_tree() -> void:
	if _ducking:
		_ducking = false
		AudioDirector.end_story_duck()

func _ready() -> void:
	UiKit.full(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	if lines.is_empty():
		_emit_finished()
		return
	# All story (comic and dialogue box alike) ducks the BGM while it
	# plays (Chen 2027-01-02).
	_ducking = true
	AudioDirector.begin_story_duck()
	if _comic_mode:
		# Climax comic segments ride their own prog-rock track
		# (ducked under the voices like every story segment).
		AudioDirector.begin_story_climax_music()
	_show_line()

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.01, 0.92) if _intro_mode else Color(0.01, 0.03, 0.08, 0.64)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiKit.full(dim)
	add_child(dim)
	if _intro_mode:
		var particles := CPUParticles2D.new()
		particles.amount = 28
		particles.lifetime = 2.8
		particles.preprocess = 1.2
		particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		particles.emission_rect_extents = Vector2(640, 8)
		particles.position = Vector2(640, -8)
		particles.direction = Vector2(0, 1)
		particles.spread = 14.0
		particles.gravity = Vector2(0, 18)
		particles.initial_velocity_min = 28.0
		particles.initial_velocity_max = 64.0
		particles.scale_amount_min = 0.7
		particles.scale_amount_max = 1.8
		particles.color = Color("35d0ff")
		add_child(particles)
	if _comic_mode:
		_manga = MangaPageScript.new()
		_manga.setup(lines, bool(TuningStore.get_value("ui.reduced_motion", false)))
		add_child(_manga)
		# Typewriter flow (Chen 2027-01-02): the bubble types out, rests
		# to be read, then the page turns itself; the last line hands
		# straight to battle / settlement via finished.
		_manga.auto_advance.connect(_on_manga_auto)
	# Skip button, always visible (Chen 2027-01-02): stages 1-2 during
	# the tutorial only skip the dialogue segment, never the guide.
	if _skip_mode != "none":
		var skip := UiKit.button(UiKit.T("跳過對話" if _skip_mode == "dialogue" else "跳過劇情"), "ghost", Vector2(168, 52), 16)
		UiKit.at(skip, 1080, 20, 168, 52)
		UiKit.touch_button(skip, 56.0)
		skip.pressed.connect(_emit_finished)
		add_child(skip)
	_panel = UiKit.panel(Color(0.035, 0.075, 0.14, 0.97), UiKit.BORDER, 10)
	UiKit.at(_panel, 54, 500, 1172, 168)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	_panel.add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	box.add_child(top)
	_speaker = UiKit.label("", 22, UiKit.CYAN)
	_speaker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_speaker)
	_hint = UiKit.label(UiKit.T("點擊或按空白鍵繼續"), 13, UiKit.MUTED)
	top.add_child(_hint)
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	box.add_child(content)
	_avatar = TextureRect.new()
	_avatar.custom_minimum_size = Vector2(64, 64)
	_avatar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_avatar)
	_body = UiKit.wrap_label("", 19, UiKit.TEXT)
	_body.custom_minimum_size = Vector2(0, 86)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_body)
	if _comic_mode:
		_panel.visible = false

func _show_line() -> void:
	if index >= lines.size():
		_emit_finished()
		return
	if _typewriter != null:
		_typewriter.kill()
		_typewriter = null
	_typewriter_active = false
	var line: Dictionary = lines[index] if lines[index] is Dictionary else {"speaker": "系統", "text": str(lines[index])}
	if _comic_mode and _manga != null:
		# Comic mode types each bubble out and auto-advances after a
		# read rest (Chen 2027-01-02); taps only hurry it along. The
		# hidden box is not rebuilt per line, and the last line hands
		# straight to the next scene via finished, nothing in between.
		_manga.set_focus(index)
		return
	var speaker_key := str(line.get("speaker", "系統"))
	var speaker := UiKit.T(speaker_key)
	_alert = bool(line.get("alert", false)) or speaker_key == "不明AI" or speaker_key == "神秘存在"
	var accent := UiKit.BAD if _alert else UiKit.CYAN if speaker_key != "系統" else UiKit.GOLD
	var border := UiKit.BAD if _alert else UiKit.BORDER
	_panel.add_theme_stylebox_override("panel", UiKit.box(Color(0.035, 0.075, 0.14, 0.97), border, 10, 2 if _alert else 1))
	_speaker.text = "%s 　[%d/%d]" % [speaker, index + 1, lines.size()]
	_speaker.add_theme_color_override("font_color", accent)
	_avatar.texture = UiKit.tex(avatar_path(speaker_key, _alert))
	var full_text := UiKit.T(str(line.get("text", "")))
	# The line is read aloud in the current language (Chen 2027-01-02);
	# no voice for that language falls back to the mechanical phrase.
	var subtitle_secs := maxf(0.7, full_text.length() * 0.035) + 0.9 if _intro_mode else 0.0
	if not AudioDirector.speak_story_text(speaker_key, _alert, full_text, subtitle_secs):
		AudioDirector.play_story_line(speaker_key, _alert, full_text.length())
	_body.text = full_text
	_body.add_theme_color_override("font_color", UiKit.TEXT if not _alert else Color("ffe8ed"))
	_hint.text = UiKit.T("story.hint_reveal") if _intro_mode else (UiKit.T("點擊或按空白鍵繼續") if index + 1 < lines.size() else UiKit.T("點擊或按空白鍵開始"))
	_hint.add_theme_color_override("font_color", UiKit.BAD if _alert else UiKit.MUTED)
	if _intro_mode and not _comic_mode:
		_body.visible_characters = 0
		_typewriter_active = true
		_typewriter = create_tween()
		_typewriter.tween_property(_body, "visible_characters", full_text.length(), maxf(0.7, full_text.length() * 0.035))
		_typewriter.finished.connect(func() -> void:
			_typewriter_active = false
			_hint.text = UiKit.T("點擊或按空白鍵繼續") if index + 1 < lines.size() else UiKit.T("點擊或按空白鍵開始"))
	else:
		_body.visible_characters = -1

static func avatar_path(speaker: String, alert: bool) -> String:
	var base := speaker.split("（")[0]
	var unit_art := {"烈虎": "u_tiger", "疾風狼": "u_wolf", "蒼雷鷹": "u_eagle", "玄龜": "u_turtle", "鐵犀": "u_rhino", "幻狐": "u_fox", "鋼牙鱷王": "e_croc", "暴君熊皇": "e_bear", "雙刀劍豪機神": "enemy_boss_swordsman", "守層領主": "enemy_boss_swordsman"}
	if unit_art.has(base):
		return "res://assets/units/%s.png" % str(unit_art[base])
	if speaker == "指揮官":
		return "res://assets/ai/avatar_commander.png"
	if speaker == "副官":
		return "res://assets/ai/avatar_adjutant.png"
	if speaker == "不明AI" or speaker == "神秘存在" or alert:
		return "res://assets/ai/avatar_unknown_ai.png"
	return "res://assets/ai/avatar_adjutant.png"

func _on_manga_auto() -> void:
	if _finished:
		return
	index += 1
	_show_line()

func _advance() -> void:
	if _comic_mode and _manga != null and _manga.is_typing():
		# Tap while typing finishes the line; tap during the read rest
		# (below) moves to the next panel immediately.
		_manga.complete_typing()
		return
	if _typewriter_active:
		if _typewriter != null:
			_typewriter.kill()
		_typewriter = null
		_body.visible_characters = -1
		_typewriter_active = false
		_hint.text = UiKit.T("點擊或按空白鍵繼續") if index + 1 < lines.size() else UiKit.T("點擊或按空白鍵開始")
		return
	index += 1
	_show_line()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_advance()
			accept_event()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key := (event as InputEventKey).keycode
		if key == KEY_SPACE or key == KEY_ENTER:
			_advance()
			get_viewport().set_input_as_handled()
