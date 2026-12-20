extends ScrollContainer
## ScrollContainer with native-feel swipe scrolling for phones.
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
## Swipe feel (Chen iPhone 15 Pro reports, rounds 1-3):
## - Raw touch first: InputEventScreenTouch/Drag are handled directly
##   instead of relying on emulate_mouse_from_touch, which adds a frame of
##   latency and coalesces motion on iOS Safari. Emulated mouse events are
##   ignored by this container while a touch is active (buttons still get
##   them, so taps keep working). Desktop mouse drag still works.
## - Speed-sensitive gain ("感應加速"): the game viewport is 1280x720 but
##   an iPhone in landscape shows it ~700x390 CSS px, so a strict 1:1 drag
##   moves the list only ~390px per full-screen swipe and feels slow.
##   Slow precise drags use 1.2x, fast swipes ramp up to 2.1x.
## - Float accumulation: sub-pixel motion events are not rounded away.
## - 4px takeover threshold, threshold distance applied on takeover.
## - iOS-like inertia: release velocity sampled over the last ~90ms,
##   exponential decay lambda 2.0 (iOS lists ~2.0; the old 3.4 stopped
##   almost immediately), max fling 6500 viewport px/s.
## - Rubber band: dragging past either end resists at 0.35x and springs
##   back on release; a fling into the edge bounces softly instead of
##   stopping dead.
## - touch-action: none is set on body/canvas in web/loading.html and
##   site/index.html, so Safari does not intercept the swipe for page
##   scroll/zoom; events reach the canvas unimpeded.

const DRAG_THRESHOLD := 4.0
const GAIN_SLOW := 1.2
const GAIN_FAST := 2.1
const GAIN_RAMP_SPEED := 2600.0  # viewport px/s where gain reaches GAIN_FAST
const FLING_MIN_SPEED := 50.0
const FLING_MAX_SPEED := 6500.0
const FLING_DECAY := 2.0
const FLING_STOP_SPEED := 14.0
const VELOCITY_WINDOW_MS := 90
const RUBBER_RESISTANCE := 0.35
const RUBBER_MAX := 140.0
const SPRING_RATE := 14.0

var _pressing := false
var _dragging := false
var _touch_active := false
var _start_pos := Vector2.ZERO
var _last_pos := Vector2.ZERO
var _last_event_ms := 0
var _scroll_f := 0.0
var _velocity := 0.0
var _samples: Array = []
var _saved_filters: Dictionary = {}
var _scroll_dirty := false
var _apply_count := 0  # test hook: applies must coalesce to <=1/frame
var _button_cache: Array = []
var _button_cache_count := -1


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	follow_focus = false
	set_process(false)
	child_entered_tree.connect(_on_child_entered_tree)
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


func _on_child_entered_tree(node: Node) -> void:
	# Content is usually added after _ready; watch it so a rebuild/shrink
	# cannot leave _scroll_f (and the manual content offset) past the new
	# bottom while the scrollbar shows the clamped position.
	if get_child_count() == 0 or node != get_child(0):
		return
	var content := node as Control
	if content != null and not content.resized.is_connected(_on_content_resized):
		content.resized.connect(_on_content_resized)


func _on_content_resized() -> void:
	if _pressing or _velocity != 0.0:
		_scroll_f = clampf(_scroll_f, -RUBBER_MAX, _max_scroll() + RUBBER_MAX)
		_scroll_dirty = true
		set_process(true)
	else:
		# Idle: the engine owns scroll_vertical (wheel/scrollbar/restore and
		# its own clamping on shrink); resync the float state to it.
		_scroll_f = clampf(float(scroll_vertical), 0.0, _max_scroll())
		_apply_scroll()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_inside_tree():
		_on_content_resized.call_deferred()


func _apply_scroll() -> void:
	_apply_count += 1
	_scroll_dirty = false
	var clamped := clampf(_scroll_f, 0.0, _max_scroll())
	scroll_vertical = int(round(clamped))
	# Content offset must be the FULL scroll position, not just the
	# rubber-band excess: ScrollContainer positions its child at
	# -scroll_vertical, so writing only -excess here snapped the content
	# back to the top rows while the scrollbar stayed at the bottom
	# (Chen iPhone screenshot, recipe book scrolled to the end).
	# -_scroll_f covers both: clamped part + resisted overscroll.
	if get_child_count() > 0:
		var content := get_child(0) as Control
		if content != null:
			content.position.y = -_scroll_f


func _gain_for(dy: float, dt_ms: int) -> float:
	var speed := absf(dy) / maxf(float(dt_ms), 4.0) * 1000.0
	var t := clampf(speed / GAIN_RAMP_SPEED, 0.0, 1.0)
	return lerpf(GAIN_SLOW, GAIN_FAST, t)


func _begin(pos: Vector2) -> void:
	if _scroll_dirty:
		_apply_scroll()  # settle pending position before grabbing
	_pressing = true
	_dragging = false
	_start_pos = pos
	_last_pos = pos
	_last_event_ms = Time.get_ticks_msec()
	# Grabbing mid-fling/spring keeps the float position; otherwise resync
	# to the engine value (wheel, scrollbar drag, restored scroll, or a
	# content shrink that clamped scroll_vertical while _scroll_f was
	# stale past the new bottom).
	var actively_moving := is_processing() and (_velocity != 0.0 or _out_of_bounds())
	if not actively_moving:
		_scroll_f = clampf(float(scroll_vertical), 0.0, _max_scroll())
	else:
		_scroll_f = clampf(_scroll_f, -RUBBER_MAX, _max_scroll() + RUBBER_MAX)
	_velocity = 0.0
	_samples.clear()
	set_process(false)


func _move(pos: Vector2) -> void:
	var now := Time.get_ticks_msec()
	var dt_ms := now - _last_event_ms
	if not _dragging and pos.distance_to(_start_pos) > DRAG_THRESHOLD:
		_dragging = true
		_cancel_buttons()
		_apply_delta(pos.y - _start_pos.y, dt_ms)
		_record_sample()
	elif _dragging:
		_apply_delta(pos.y - _last_pos.y, dt_ms)
		_record_sample()
	if _dragging:
		get_viewport().set_input_as_handled()
	_last_pos = pos
	_last_event_ms = now


func _apply_delta(dy: float, dt_ms: int) -> void:
	var delta := -dy * _gain_for(dy, dt_ms)
	# Resist when already past an edge (rubber band).
	if (_scroll_f < 0.0 and delta < 0.0) or \
			(_scroll_f > _max_scroll() and delta > 0.0):
		delta *= RUBBER_RESISTANCE
	_scroll_f = clampf(_scroll_f + delta, -RUBBER_MAX, _max_scroll() + RUBBER_MAX)
	_scroll_dirty = true
	set_process(true)  # applied once in _process, coalescing event bursts


func _end() -> void:
	if _scroll_dirty:
		_apply_scroll()
	if _dragging:
		_restore_filters.call_deferred()
		_start_fling()
	elif _out_of_bounds():
		# Grabbed the list mid-spring and released without dragging:
		# resume the spring instead of leaving content stuck overscrolled.
		set_process(true)
	_pressing = false
	_dragging = false


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.index != 0:
			return
		if st.pressed:
			if _point_inside(st.position) and not _point_on_scrollbar(st.position):
				_touch_active = true
				_begin(st.position)
		else:
			if _touch_active:
				_touch_active = false
				_end()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == 0 and _pressing and _touch_active:
			_move(sd.position)
	elif event is InputEventMouseButton:
		if _touch_active:
			return  # emulated from the touch we already handle
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if _point_inside(mb.position) and not _point_on_scrollbar(mb.position):
				_begin(mb.position)
		elif _pressing:
			_end()
	elif event is InputEventMouseMotion and _pressing and not _touch_active:
		var mm := event as InputEventMouseMotion
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			return
		_move(mm.position)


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
	if absf(_velocity) >= FLING_MIN_SPEED or _out_of_bounds():
		set_process(true)


func _out_of_bounds() -> bool:
	return _scroll_f < 0.0 or _scroll_f > _max_scroll()


func _process(delta: float) -> void:
	if _scroll_dirty:
		_apply_scroll()
	if delta <= 0.0 or _pressing:
		if not _pressing and _velocity == 0.0 and not _out_of_bounds():
			set_process(false)
		return
	if _out_of_bounds():
		# Spring back to the edge.
		var target := clampf(_scroll_f, 0.0, _max_scroll())
		_scroll_f = lerpf(_scroll_f, target, 1.0 - exp(-SPRING_RATE * delta))
		if absf(_scroll_f - target) < 0.5:
			_scroll_f = target
			_velocity = 0.0
			set_process(false)
		_apply_scroll()
		return
	_scroll_f += _velocity * delta
	_velocity *= exp(-FLING_DECAY * delta)
	if _out_of_bounds():
		# Soft bounce: keep a little overscroll, kill most velocity;
		# the spring above pulls it back next frames.
		_scroll_f = clampf(_scroll_f, -RUBBER_MAX * 0.5,
				_max_scroll() + RUBBER_MAX * 0.5)
		_velocity *= 0.2
	elif absf(_velocity) < FLING_STOP_SPEED:
		_velocity = 0.0
		set_process(false)
	_apply_scroll()


func _point_inside(pos: Vector2) -> bool:
	return is_visible_in_tree() and get_global_rect().has_point(pos)


func _point_on_scrollbar(pos: Vector2) -> bool:
	var bar := get_v_scroll_bar()
	return bar.visible and bar.get_global_rect().has_point(pos)


func _cancel_buttons() -> void:
	_saved_filters.clear()
	# Always rescan: panels rebuild buttons in place, and a count-only
	# cache can point at freed buttons while new ones stay clickable.
	_button_cache = find_children("*", "BaseButton", true, false)
	_button_cache_count = _button_cache.size()
	for node: Node in _button_cache:
		if not is_instance_valid(node):
			continue
		var b := node as BaseButton
		_saved_filters[b] = b.mouse_filter
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _restore_filters() -> void:
	for b: Variant in _saved_filters:
		if is_instance_valid(b):
			(b as BaseButton).mouse_filter = _saved_filters[b]
	_saved_filters.clear()
