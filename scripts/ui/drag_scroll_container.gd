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

const DRAG_THRESHOLD := 12.0

var _pressing := false
var _dragging := false
var _start_pos := Vector2.ZERO
var _last_pos := Vector2.ZERO
var _saved_filters: Dictionary = {}


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	follow_focus = false
	# Wide, visible, draggable scrollbar for touch.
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


func _input(event: InputEvent) -> void:
	# Touch is emulated as mouse (project setting), so mouse events cover
	# finger drags on iOS/Android as well as desktop mouse drags.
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
		else:
			if _dragging:
				# Restore button input after this release has passed through
				# the GUI, so the drag-end release cannot click a button.
				_restore_filters.call_deferred()
			_pressing = false
			_dragging = false
	elif event is InputEventMouseMotion and _pressing:
		var mm := event as InputEventMouseMotion
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			return
		if not _dragging and mm.position.distance_to(_start_pos) > DRAG_THRESHOLD:
			_dragging = true
			_cancel_buttons()
		if _dragging:
			var scale_y := get_global_transform().get_scale().y
			if scale_y <= 0.0:
				scale_y = 1.0
			scroll_vertical -= int(round((mm.position.y - _last_pos.y) / scale_y))
			get_viewport().set_input_as_handled()
		_last_pos = mm.position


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
