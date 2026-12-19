extends ScrollContainer
## ScrollContainer with finger/mouse drag scrolling.
##
## Godot's ScrollContainer only scrolls via wheel or its scrollbar; a touch
## drag that starts on a child Button is consumed by the button, so lists of
## buttons (forge recipe book, warehouse, codex, sortie) could not be
## scrolled by finger on phones. This container watches input in _input
## (before GUI), and once the pointer moves past a small threshold it takes
## over: it scrolls the content and temporarily makes descendant buttons
## ignore the pointer so the release at the end of the drag does not also
## activate the button under the finger. A plain tap (no drag) is untouched.
##
## Feel (Chen iPhone report: slow, heavy scrolling):
## - 1:1 tracking in viewport units. Event positions already arrive in
##   viewport coordinates (canvas_items stretch), so applying the raw delta
##   moves the content exactly as far on screen as the finger moved.
## - Float accumulation: the old code rounded every motion event's delta to
##   an int, so slow drags made of sub-pixel events lost most of their
##   distance (0.4px events rounded to 0). Now deltas accumulate as float
##   and only the applied scroll position is rounded.
## - Small 6px takeover threshold, and the threshold distance itself is
##   applied on takeover, so there is no dead zone.
## - Inertia: release velocity (sampled over the last ~100ms) keeps the
##   list gliding with exponential decay, like native iOS lists.

const DRAG_THRESHOLD := 6.0
const FLING_MIN_SPEED := 80.0
const FLING_MAX_SPEED := 4200.0
const FLING_DECAY := 3.4
const FLING_STOP_SPEED := 18.0
const VELOCITY_WINDOW_MS := 110

var _pressing := false
var _dragging := false
var _start_pos := Vector2.ZERO
var _last_pos := Vector2.ZERO
var _scroll_f := 0.0
var _velocity := 0.0
var _samples: Array = []
var _saved_filters: Dictionary = {}


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	follow_focus = false
	set_process(false)
	var bar := get_v_scroll_bar()
	bar.custom_minimum_size.x = 18.0
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Color(0.25, 0.75, 0.95, 0.85)
	grabber.set_corner_radius_all(6)
	grabber.content_margin_left = 3.0
	grabber.content_margin_right = 3.0
	var grabber_hi := grabber.duplicate() as StyleBoxFlat
	grabber_hi.bg_color = Color(0.45, 0.9, 1.0, 0.95)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.06)
	track.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("grabber", grabber)
	bar.add_theme_stylebox_override("grabber_highlight", grabber_hi)
	bar.add_theme_stylebox_override("grabber_pressed", grabber_hi)
	bar.add_theme_stylebox_override("scroll", track)


func _max_scroll() -> float:
	var bar := get_v_scroll_bar()
	return maxf(0.0, bar.max_value - bar.page)


func _apply_scroll() -> void:
	_scroll_f = clampf(_scroll_f, 0.0, _max_scroll())
	scroll_vertical = int(round(_scroll_f))


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if _point_inside(mb.position) and not _point_on_scrollbar(mb.position):
				_pressing = true
				_dragging = false
				_start_pos = mb.position
				_last_pos = mb.position
				_scroll_f = float(scroll_vertical)
				_velocity = 0.0
				_samples.clear()
				set_process(false)
		else:
			if _dragging:
				_restore_filters.call_deferred()
				_start_fling()
			_pressing = false
			_dragging = false
	elif event is InputEventMouseMotion and _pressing:
		var mm := event as InputEventMouseMotion
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			return
		if not _dragging and mm.position.distance_to(_start_pos) > DRAG_THRESHOLD:
			_dragging = true
			_cancel_buttons()
			_scroll_f -= (mm.position.y - _start_pos.y)
			_apply_scroll()
			_record_sample()
		elif _dragging:
			_scroll_f -= (mm.position.y - _last_pos.y)
			_apply_scroll()
			_record_sample()
		if _dragging:
			get_viewport().set_input_as_handled()
		_last_pos = mm.position


func _record_sample() -> void:
	var now := Time.get_ticks_msec()
	_samples.append([now, _scroll_f])
	while _samples.size() > 2 and now - int(_samples[0][0]) > VELOCITY_WINDOW_MS:
		_samples.pop_front()


func _start_fling() -> void:
	_velocity = 0.0
	if _samples.size() >= 2:
		var first: Array = _samples[0]
		var last: Array = _samples[_samples.size() - 1]
		var dt := float(int(last[0]) - int(first[0])) / 1000.0
		if dt > 0.001 and Time.get_ticks_msec() - int(last[0]) <= 60:
			_velocity = clampf((float(last[1]) - float(first[1])) / dt,
					-FLING_MAX_SPEED, FLING_MAX_SPEED)
	_samples.clear()
	if absf(_velocity) >= FLING_MIN_SPEED:
		set_process(true)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	var target := _scroll_f + _velocity * delta
	_scroll_f = target
	_apply_scroll()
	_velocity *= exp(-FLING_DECAY * delta)
	if target < 0.0 or target > _max_scroll() or absf(_velocity) < FLING_STOP_SPEED:
		_velocity = 0.0
		set_process(false)


func _point_inside(pos: Vector2) -> bool:
	return is_visible_in_tree() and get_global_rect().has_point(pos)


func _point_on_scrollbar(pos: Vector2) -> bool:
	var bar := get_v_scroll_bar()
	return bar.visible and bar.get_global_rect().has_point(pos)


func _cancel_buttons() -> void:
	_saved_filters.clear()
	for node: Node in find_children("*", "BaseButton", true, false):
		var b := node as BaseButton
		_saved_filters[b] = b.mouse_filter
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _restore_filters() -> void:
	for b: Variant in _saved_filters:
		if is_instance_valid(b):
			(b as BaseButton).mouse_filter = _saved_filters[b]
	_saved_filters.clear()
