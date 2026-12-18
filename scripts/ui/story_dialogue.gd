class_name StoryDialogue
extends Control
## Lightweight story dialogue overlay for pre-battle and post-battle transmissions.

signal finished

const STORY_PATH := "res://data/story_dialogues.json"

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

static func load_lines(stage_index: int, phase: String) -> Array:
	if not ResourceLoader.exists(STORY_PATH):
		return []
	var file := FileAccess.open(STORY_PATH, FileAccess.READ)
	if file == null:
		return []
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		return []
	var root: Dictionary = parsed
	var out: Array = []
	if stage_index == 0 and phase == "start":
		var prologue: Variant = root.get("prologue", [])
		if prologue is Array:
			out.append_array(prologue)
	var stages: Variant = root.get("stages", {})
	if stages is Dictionary:
		var stage_data: Variant = (stages as Dictionary).get(str(stage_index), {})
		if stage_data is Dictionary:
			var chapter: Variant = (stage_data as Dictionary).get(phase, [])
			if chapter is Array:
				out.append_array(chapter)
	return out

func setup(sequence: Array, intro_mode: bool = false) -> void:
	lines = sequence.duplicate(true)
	_intro_mode = intro_mode

func _ready() -> void:
	UiKit.full(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	if lines.is_empty():
		finished.emit()
		return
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

func _show_line() -> void:
	if index >= lines.size():
		finished.emit()
		return
	if _typewriter != null:
		_typewriter.kill()
		_typewriter = null
	_typewriter_active = false
	var line: Dictionary = lines[index] if lines[index] is Dictionary else {"speaker": "系統", "text": str(lines[index])}
	var speaker_key := str(line.get("speaker", "系統"))
	var speaker := UiKit.T(speaker_key)
	_alert = bool(line.get("alert", false)) or speaker_key == "不明AI" or speaker_key == "神秘存在"
	var accent := UiKit.BAD if _alert else UiKit.CYAN if speaker_key != "系統" else UiKit.GOLD
	var border := UiKit.BAD if _alert else UiKit.BORDER
	_panel.add_theme_stylebox_override("panel", UiKit.box(Color(0.035, 0.075, 0.14, 0.97), border, 10, 2 if _alert else 1))
	_speaker.text = "%s 　[%d/%d]" % [speaker, index + 1, lines.size()]
	_speaker.add_theme_color_override("font_color", accent)
	_avatar.texture = UiKit.tex(_avatar_path(speaker_key, _alert))
	var full_text := UiKit.T(str(line.get("text", "")))
	_body.text = full_text
	_body.add_theme_color_override("font_color", UiKit.TEXT if not _alert else Color("ffe8ed"))
	_hint.text = UiKit.T("story.hint_reveal") if _intro_mode else (UiKit.T("點擊或按空白鍵繼續") if index + 1 < lines.size() else UiKit.T("點擊或按空白鍵開始"))
	_hint.add_theme_color_override("font_color", UiKit.BAD if _alert else UiKit.MUTED)
	if _intro_mode:
		_body.visible_characters = 0
		_typewriter_active = true
		_typewriter = create_tween()
		_typewriter.tween_property(_body, "visible_characters", full_text.length(), maxf(0.7, full_text.length() * 0.035))
		_typewriter.finished.connect(func() -> void:
			_typewriter_active = false
			_hint.text = UiKit.T("點擊或按空白鍵繼續") if index + 1 < lines.size() else UiKit.T("點擊或按空白鍵開始"))
	else:
		_body.visible_characters = -1

func _avatar_path(speaker: String, alert: bool) -> String:
	if speaker == "指揮官":
		return "res://assets/ai/avatar_commander.png"
	if speaker == "副官":
		return "res://assets/ai/avatar_adjutant.png"
	if speaker == "不明AI" or speaker == "神秘存在" or alert:
		return "res://assets/ai/avatar_unknown_ai.png"
	return "res://assets/ai/avatar_adjutant.png"

func _advance() -> void:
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
