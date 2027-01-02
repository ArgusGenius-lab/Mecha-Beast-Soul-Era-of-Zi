class_name MangaPage
extends Control
## Motion-comic page (Chen 2027-01-02): the whole segment is one manga
## page of slanted, staggered panels; the camera glides panel to panel,
## the focused panel lights up while the rest dim, art breaks out of its
## frame, and the dialogue lives INSIDE the page as a speech / thought /
## system bubble tied to the speaker's panel -- never a separate box
## under the art. Programmatic drawing + existing art, zero new images.

const PAGE := Rect2(30, 22, 1220, 676)
const PER_PAGE := 4
const PAPER := Color("ece5d3")
const INK := Color("14161c")
# Typewriter pacing (Chen 2027-01-02 "像打字一樣，字一打完就換下一格"):
# bubble text types out character by character, rests just long enough
# to read, then the page advances on its own -- no repeated tapping.
const TYPE_CJK_INTERVAL := 0.038 # zh / ja / ko, ~26 chars per second
const TYPE_LATIN_INTERVAL := 0.013 # en, ~77 chars per second
const TYPE_PAUSE_SENTENCE := 0.18 # 。！？.!? …
const TYPE_PAUSE_CLAUSE := 0.10 # ，、,;；：:

signal auto_advance

var _lines: Array = []
var _focus := 0
var _focus_f := 0.0
var _cam_center := Vector2(640, 360)
var _cam_scale := 0.97
var _time := 0.0
var _reduced := false
# Continuous motion (Chen 2027-01-02 "順一點"): every animated value
# eases toward its target with frame-rate-independent exponential
# smoothing in _process. A tap mid-glide only retargets -- velocity
# never resets, so rapid dialogue-style advancing stays one flowing
# camera move instead of stop-start tween restarts.
var _focus_t := 0.0
var _cam_t := Vector2(640, 360)
var _scale_t := 1.05
var _slide := 1.0 # page-turn slide progress; <1 while turning
var _slide_t := 1.0
var _pop_t := 1.0
var _bubble_pos := Vector2.ZERO
var _bubble_init := false
# Precomputed at setup so _draw never loads textures or runs polygon
# tests per frame (the old halftone loop was the frame-time spike).
var _tex_cache: Dictionary = {}
var _accent_cache: Dictionary = {}
var _dots_cache: Dictionary = {}
var _rect_cache: Dictionary = {}
var _prev_page := -1
var _bubble: PanelContainer
var _bubble_speaker: Label
var _bubble_body: Label
var _bubble_pop := 1.0
var _hint: Label
var _started := false
# Typewriter state for the focused bubble.
var _full_text := ""
var _char_times: Array = [] # cumulative reveal time per character
var _type_elapsed := 0.0
var _typing := false
var _hold_left := 0.0
var _auto_sent := false
var _speaker_key := ""
var _speaker_alert := false
var _shown_count := 0
var _tts_active := false # line is being read aloud; blips stand down

static func is_comic_segment(sequence: Array) -> bool:
	if sequence.size() < 3:
		return false
	var comic := 0
	for line_v: Variant in sequence:
		if line_v is Dictionary and bool((line_v as Dictionary).get("comic", false)):
			comic += 1
	return comic * 2 >= sequence.size()

static func page_count(total: int) -> int:
	return maxi(1, int(ceil(float(total) / float(PER_PAGE))))

static func _is_cjk(code: int) -> bool:
	return (code >= 0x2E80 and code <= 0x9FFF) or (code >= 0xAC00 and code <= 0xD7AF) \
		or (code >= 0xF900 and code <= 0xFAFF) or (code >= 0xFF00 and code <= 0xFF65)

## Action-note spans ({趴下} / （突然回頭…）) type at a multiple of
## the normal pace (Chen 2027-01-02): they are stage directions, not
## speech, so they flash in fast and never drag the rhythm.
const ACTION_TYPE_FACTOR := 0.12

static func _action_depths(text: String) -> Array:
	var depths: Array = []
	var depth := 0
	for i in range(text.length()):
		var ch := text[i]
		if "{｛（(［[".contains(ch):
			depth += 1
			depths.append(depth)
		elif "}｝）)］]".contains(ch):
			depths.append(maxi(depth, 1))
			depth = maxi(depth - 1, 0)
		else:
			depths.append(depth)
	return depths


## Per-character reveal delays; action-note characters run fast.
static func char_delays(text: String) -> Array:
	var depths := _action_depths(text)
	var out: Array = []
	for i in range(text.length()):
		var delay := _char_delay(text, i)
		if int(depths[i]) > 0:
			delay *= ACTION_TYPE_FACTOR
		out.append(delay)
	return out


## Seconds to type the whole line out, punctuation pauses included.
static func type_seconds(text: String) -> float:
	var total := 0.0
	for delay_v: Variant in char_delays(text):
		total += float(delay_v)
	return total

static func _char_delay(text: String, i: int) -> float:
	var ch := text[i]
	var delay := TYPE_CJK_INTERVAL if _is_cjk(text.unicode_at(i)) else TYPE_LATIN_INTERVAL
	if "。！？.!?…".contains(ch):
		delay += TYPE_PAUSE_SENTENCE
	elif "，、,;；：:\n".contains(ch):
		delay += TYPE_PAUSE_CLAUSE
	return delay

## Rest after typing finishes, scaled by reading load (a latin character
## counts about half a CJK one), clamped so short lines do not flash by
## and long lines do not stall the page.
static func hold_seconds(text: String) -> float:
	var weighted := 0.0
	for i in range(text.length()):
		weighted += 1.0 if _is_cjk(text.unicode_at(i)) else 0.45
	return clampf(0.65 + weighted * 0.022, 0.9, 2.2)

## Slanted staggered panel rects (normalized to PAGE) per panel count and
## page variant, so consecutive pages do not share one grid.
static func panel_rects(count: int, variant: int) -> Array:
	var layouts := {
		1: [[0.06, 0.04, 0.88, 0.92]],
		2: [[0.0, 0.0, 0.56, 0.94], [0.50, 0.10, 0.50, 0.90]],
		3: [[0.0, 0.0, 0.54, 0.58], [0.56, 0.0, 0.44, 0.44], [0.08, 0.50, 0.92, 0.50]],
		4: [[0.0, 0.0, 0.52, 0.57], [0.545, 0.0, 0.455, 0.41], [0.0, 0.595, 0.42, 0.405], [0.445, 0.435, 0.555, 0.565]],
	}
	var base: Array = layouts.get(clampi(count, 1, 4), layouts[4])
	var out: Array = []
	for i in range(base.size()):
		var r: Array = base[i]
		var rect := Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
		if variant % 2 == 1:
			rect.position.x = 1.0 - rect.position.x - rect.size.x
		out.append(rect)
	return out

func setup(sequence: Array, reduced: bool) -> void:
	_lines = sequence.duplicate(true)
	_reduced = reduced
	# Warm every cache up front: texture decode, accents, panel rects
	# and halftone dot fields, so no frame during playback pays for it.
	for i in range(_lines.size()):
		_tex_cache[i] = UiKit.tex(_art_path(_line(i)))
		_accent_cache[i] = _accent(_line(i))
	for page in range(page_count(_lines.size())):
		var count := mini(PER_PAGE, _lines.size() - page * PER_PAGE)
		for slot in range(count):
			_rect_cache[page * 10 + slot] = _compute_panel_rect(page, slot)
			_dots_cache[page * 10 + slot] = _compute_dots(page, slot)

func _ready() -> void:
	UiKit.full(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble = PanelContainer.new()
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bubble)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_bubble.add_child(box)
	_bubble_speaker = UiKit.label("", 17, Color("8a4b00"))
	box.add_child(_bubble_speaker)
	_bubble_body = UiKit.wrap_label("", 20, INK)
	_bubble_body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(_bubble_body)
	_hint = UiKit.label("", 13, Color(1, 1, 1, 0.75))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	UiKit.at(_hint, 760, 682, 480, 30)
	add_child(_hint)
	set_focus(0)

func page_of(i: int) -> int:
	return i / PER_PAGE

func _panel_rect(page: int, slot: int) -> Rect2:
	var key := page * 10 + slot
	if _rect_cache.has(key):
		return _rect_cache[key]
	return _compute_panel_rect(page, slot)

func _compute_panel_rect(page: int, slot: int) -> Rect2:
	var start := page * PER_PAGE
	var count := mini(PER_PAGE, _lines.size() - start)
	var rects := panel_rects(count, page)
	var n: Rect2 = rects[clampi(slot, 0, rects.size() - 1)]
	return Rect2(PAGE.position + n.position * PAGE.size, n.size * PAGE.size)

func _cam_target(i: int) -> Vector2:
	var c := _panel_rect(page_of(i), i % PER_PAGE).get_center()
	return Vector2(clampf(c.x, 585.0, 695.0), clampf(c.y, 325.0, 400.0))

func set_focus(i: int, instant: bool = false) -> void:
	if _started and i == _focus and not instant:
		return
	var first := not _started
	_started = true
	var old_page := page_of(_focus)
	_focus = clampi(i, 0, maxi(0, _lines.size() - 1))
	var new_page := page_of(_focus)
	_update_bubble_text()
	_focus_t = float(_focus)
	_cam_t = _cam_target(_focus)
	_scale_t = 1.05
	_pop_t = 1.0
	if _reduced or instant:
		_focus_f = _focus_t
		_cam_center = _cam_t
		_cam_scale = _scale_t
		_slide = 1.0
		_slide_t = 1.0
		_prev_page = -1
		_bubble_pop = 1.0
		_bubble_init = false
		queue_redraw()
		_place_bubble()
		return
	if first:
		# Open slightly wide and glide in, like the page settling.
		_focus_f = _focus_t
		_cam_center = Vector2(640, 360)
		_cam_scale = 0.94
		_bubble_pop = 0.55
		_bubble_init = false
		return
	if new_page != old_page:
		_prev_page = old_page
		_slide = 0.0
		_slide_t = 1.0
	# Bubble never vanishes on advance: it dips a little and re-pops
	# while the camera is already moving (no delay, no waiting).
	_bubble_pop = minf(_bubble_pop, 0.72)

func is_typing() -> bool:
	return _typing

## Tap while typing: finish the line instantly, then the normal read
## rest runs before auto-advancing (a second tap skips the rest).
func complete_typing() -> void:
	if not _typing:
		return
	_typing = false
	_bubble_body.visible_characters = -1
	_hold_left = hold_seconds(_full_text)

## Segment skipped or finished: never auto-advance behind the next scene.
func stop_auto() -> void:
	_auto_sent = true
	_typing = false
	_hold_left = 0.0

func _advance_typewriter(delta: float) -> void:
	if _auto_sent or _lines.is_empty():
		return
	if _typing:
		_type_elapsed += delta
		var shown := 0
		while shown < _char_times.size() and float(_char_times[shown]) <= _type_elapsed:
			shown += 1
		_bubble_body.visible_characters = shown
		# Mechanical story voice (Chen 2027-01-02): light typewriter
		# tick under a per-speaker blip, both throttled in AudioDirector
		# to the language's pace; switches silence them globally.
		if shown > _shown_count:
			if shown % 2 == 0:
				AudioDirector.play_story_tick()
			if shown % 3 == 0 and not _tts_active:
				AudioDirector.play_story_blip(_speaker_key, _speaker_alert)
			_shown_count = shown
		if shown >= _full_text.length():
			_typing = false
			_bubble_body.visible_characters = -1
			_hold_left = hold_seconds(_full_text)
	elif _hold_left > 0.0:
		_hold_left -= delta
		if _hold_left <= 0.0:
			_auto_sent = true
			auto_advance.emit()

func _process(delta: float) -> void:
	_advance_typewriter(delta)
	if _reduced:
		return
	_time += delta
	# Frame-rate-independent smoothing; redraw every frame so the page
	# and the bubble move in lockstep at display rate (the old 30fps
	# redraw throttle against a 60fps bubble read as judder).
	var k_cam := 1.0 - exp(-7.0 * delta)
	var k_focus := 1.0 - exp(-8.5 * delta)
	var k_slide := 1.0 - exp(-6.0 * delta)
	var k_pop := 1.0 - exp(-13.0 * delta)
	_cam_center = _cam_center.lerp(_cam_t, k_cam)
	_cam_scale = lerpf(_cam_scale, _scale_t, k_cam)
	_focus_f = lerpf(_focus_f, _focus_t, k_focus)
	_slide = lerpf(_slide, _slide_t, k_slide)
	if _slide > 0.995:
		_slide = 1.0
		_prev_page = -1
	_bubble_pop = lerpf(_bubble_pop, _pop_t, k_pop)
	queue_redraw()
	_place_bubble()

func _to_screen(p: Vector2, slide_off: float = 0.0) -> Vector2:
	var drift := Vector2(sin(_time * 0.55), cos(_time * 0.42)) * 4.0 if not _reduced else Vector2.ZERO
	return (p - _cam_center) * _cam_scale + Vector2(640, 360) + drift + Vector2(slide_off, 0)

func _line(i: int) -> Dictionary:
	return _lines[i] if i >= 0 and i < _lines.size() and _lines[i] is Dictionary else {}

func _art_path(line: Dictionary) -> String:
	var art := str(line.get("art", ""))
	if art != "":
		return art
	return StoryDialogue.avatar_path(str(line.get("speaker", "系統")), bool(line.get("alert", false)))

func _accent(line: Dictionary) -> Color:
	var speaker := str(line.get("speaker", ""))
	if bool(line.get("alert", false)) or speaker == "不明AI" or speaker == "神秘存在":
		return UiKit.BAD
	if speaker.contains("共鳴"):
		return Color("ff9a2e")
	if speaker.begins_with("系統") or speaker.begins_with("旁白"):
		return Color("b8860b")
	return Color("0e7ea8")

func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color("0a0d14"))
	if _prev_page >= 0 and _slide < 1.0:
		_draw_page(_prev_page, -1280.0 * _ease(_slide))
		_draw_page(page_of(_focus), 1280.0 * (1.0 - _ease(_slide)))
	else:
		_draw_page(page_of(_focus), 0.0)
	# Page dots, bottom-left of the page.
	var pages := page_count(_lines.size())
	for p in range(pages):
		var c := Vector2(52 + p * 22, 700)
		draw_circle(c, 6.0 if p == page_of(_focus) else 4.0, UiKit.GOLD if p == page_of(_focus) else Color(1, 1, 1, 0.35))

func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

func _draw_page(page: int, slide_off: float) -> void:
	# Paper sheet with ink border, transformed by the camera.
	var corners := PackedVector2Array()
	for c: Vector2 in [PAGE.position, PAGE.position + Vector2(PAGE.size.x, 0), PAGE.position + PAGE.size, PAGE.position + Vector2(0, PAGE.size.y)]:
		corners.append(_to_screen(c, slide_off))
	draw_colored_polygon(corners, PAPER)
	var start := page * PER_PAGE
	var count := mini(PER_PAGE, _lines.size() - start)
	# Panels first, focused art breaks out over the frames afterwards.
	for slot in range(count):
		_draw_panel(start + slot, page, slot, slide_off, false)
	for slot in range(count):
		if start + slot == _focus:
			_draw_panel(start + slot, page, slot, slide_off, true)
	# Bubble tail from the focused panel toward the bubble.
	if page == page_of(_focus) and _bubble != null and str(_line(_focus).get("speaker", "")).contains("共鳴"):
		# Thought-bubble dots drifting from the beast toward the bubble.
		var rect := _panel_rect(page, _focus % PER_PAGE)
		var from := _to_screen(rect.get_center() + Vector2(0, -rect.size.y * 0.28), slide_off)
		var to := _bubble.position + _bubble.size * Vector2(0.5, 1.0)
		for k in range(3):
			var c := from.lerp(to, 0.3 + 0.22 * float(k))
			var r := 4.0 + 3.0 * float(k)
			draw_circle(c, r, Color("fff4e0"))
			draw_arc(c, r, 0, TAU, 18, INK, 2.0)

## Halftone dot field in page coordinates, baked once at setup into a
## single triangle mesh (one quad per dot) so each frame draws the
## whole field in ONE draw call instead of ~500 draw_circle calls per
## panel -- that per-dot loop was the manga frame-time spike on phones
## (Chen 2027-01-02 "畫面有一點點卡").
func _compute_dots(page: int, slot: int) -> ArrayMesh:
	var rect := _compute_panel_rect(page, slot).grow(-7)
	var skew := 26.0 if slot % 2 == 0 else -20.0
	var poly := PackedVector2Array([
		rect.position + Vector2(skew * 0.4, 0),
		rect.position + Vector2(rect.size.x, skew * 0.25),
		rect.position + rect.size + Vector2(-skew * 0.4, 0),
		rect.position + Vector2(0, rect.size.y - skew * 0.25),
	])
	var verts := PackedVector2Array()
	var gx := rect.position.x + 12.0
	while gx < rect.position.x + rect.size.x - 8.0:
		var gy := rect.position.y + 12.0
		while gy < rect.position.y + rect.size.y - 8.0:
			var pt := Vector2(gx, gy)
			if Geometry2D.is_point_in_polygon(pt, poly):
				var r := 1.6
				verts.append_array(PackedVector2Array([
					pt + Vector2(-r, -r), pt + Vector2(r, -r), pt + Vector2(r, r),
					pt + Vector2(-r, -r), pt + Vector2(r, r), pt + Vector2(-r, r)]))
			gy += 17.0
		gx += 17.0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	if not verts.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _panel_poly(rect: Rect2, slot: int, slide_off: float) -> PackedVector2Array:
	var skew := 26.0 if slot % 2 == 0 else -20.0
	var pts := [
		rect.position + Vector2(skew * 0.4, 0),
		rect.position + Vector2(rect.size.x, skew * 0.25),
		rect.position + rect.size + Vector2(-skew * 0.4, 0),
		rect.position + Vector2(0, rect.size.y - skew * 0.25),
	]
	var out := PackedVector2Array()
	for p: Vector2 in pts:
		out.append(_to_screen(p, slide_off))
	return out

func _draw_panel(i: int, page: int, slot: int, slide_off: float, breakout: bool) -> void:
	var line := _line(i)
	var rect := _panel_rect(page, slot).grow(-7)
	var poly := _panel_poly(rect, slot, slide_off)
	var dist := absf(_focus_f - float(i))
	var lit := clampf(1.0 - dist, 0.0, 1.0)
	var accent: Color = _accent_cache.get(i, _accent(line))
	if not breakout:
		# Panel ground: tinted paper, halftone dots, speed lines.
		draw_colored_polygon(poly, PAPER.lerp(accent, 0.10 + 0.10 * lit))
		var center := _to_screen(rect.get_center(), slide_off)
		var speed_pts := PackedVector2Array()
		for k in range(14):
			var a := TAU * float(k) / 14.0 + float(slot) * 0.35
			var dir := Vector2(cos(a), sin(a))
			speed_pts.append(center + dir * rect.size.x * 0.16 * _cam_scale)
			speed_pts.append(center + dir * rect.size.x * 0.46 * _cam_scale)
		draw_multiline(speed_pts, Color(accent, 0.10 + 0.16 * lit), 2.0)
		var dots: ArrayMesh = _dots_cache.get(page * 10 + slot, null)
		if dots != null:
			# Page-space mesh under the camera transform: one draw call.
			var drift := Vector2(sin(_time * 0.55), cos(_time * 0.42)) * 4.0 if not _reduced else Vector2.ZERO
			var xform := Transform2D(0.0, Vector2.ONE * _cam_scale, 0.0,
				Vector2(640, 360) + drift + Vector2(slide_off, 0) - _cam_center * _cam_scale)
			RenderingServer.canvas_item_add_mesh(get_canvas_item(), dots.get_rid(), xform, Color(0, 0, 0, 0.10))
	# Art, bottom-anchored; focused art grows past the frame (breakout).
	var tex: Texture2D = _tex_cache.get(i, null)
	if tex != null and (breakout or i != _focus):
		var grow := 1.0 + 0.16 * lit if breakout else 0.94
		var bob := sin(_time * 2.1 + float(i) * 1.7) * 4.0 * lit if not _reduced else 0.0
		var avail := rect.size * Vector2(0.84, 0.88) * grow
		var ts := tex.get_size()
		var s := minf(avail.x / maxf(ts.x, 1.0), avail.y / maxf(ts.y, 1.0))
		var draw_size := ts * s
		var side := (rect.size.x * 0.16 if slot % 2 == 0 else -rect.size.x * 0.16) * lit if breakout else 0.0
		var origin := Vector2(rect.get_center().x - draw_size.x * 0.5 + side, rect.position.y + rect.size.y - draw_size.y + bob - (14.0 * lit if breakout else 0.0) + (44.0 * lit if breakout and rect.get_center().y > 470.0 else 0.0))
		var tl := _to_screen(origin, slide_off)
		var br := _to_screen(origin + draw_size, slide_off)
		var shade := 0.45 + 0.55 * lit
		if breakout:
			draw_circle(Vector2((tl.x + br.x) * 0.5, br.y - 6), draw_size.x * 0.30 * _cam_scale, Color(0, 0, 0, 0.18))
		if _art_path(line).contains("background"):
			var pr := Rect2(_to_screen(rect.position, slide_off), rect.size * _cam_scale)
			var cover := maxf(pr.size.x / maxf(ts.x, 1.0), pr.size.y / maxf(ts.y, 1.0))
			var src_size := pr.size / cover
			draw_texture_rect_region(tex, pr, Rect2((ts - src_size) * 0.5, src_size), Color(shade, shade, shade, 1.0))
		else:
			draw_texture_rect(tex, Rect2(tl, br - tl), false, Color(shade, shade, shade, 1.0))
		if breakout:
			# Argus emblem on the hero art, bottom-right.
			var em := ArgusEmblem.tex()
			if em != null:
				var es := 44.0 * _cam_scale
				var em_c := _to_screen(rect.position + Vector2(30, rect.size.y - 30), slide_off)
				draw_circle(em_c, es * 0.52, Color(0.02, 0.03, 0.07, 0.85))
				draw_texture_rect(em, Rect2(em_c - Vector2(es, es) * 0.5, Vector2(es, es)), false, Color(1, 1, 1, 0.95))
	if not breakout:
		# Dim unfocused panels, thick ink frame; focused frame glows.
		if lit < 0.98:
			draw_colored_polygon(poly, Color(0.04, 0.05, 0.10, 0.52 * (1.0 - lit)))
		var frame_col := INK.lerp(accent, lit * 0.85)
		for k in range(poly.size()):
			draw_line(poly[k], poly[(k + 1) % poly.size()], frame_col, 3.0 + 4.0 * lit)
		if lit > 0.55:
			_draw_burst(poly[0] + Vector2(40, 36), 28.0 * lit, accent)

func _draw_burst(c: Vector2, r: float, accent: Color) -> void:
	var pts := PackedVector2Array()
	for k in range(16):
		var a := TAU * float(k) / 16.0
		var rr := r if k % 2 == 0 else r * 0.55
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, Color("ffd24a"))
	draw_polyline(pts + PackedVector2Array([pts[0]]), INK, 2.5)
	draw_string(get_theme_default_font(), c + Vector2(-11, 9), "!!", HORIZONTAL_ALIGNMENT_CENTER, 22, 26, INK)

func _update_bubble_text() -> void:
	var line := _line(_focus)
	var speaker_key := str(line.get("speaker", "系統"))
	_bubble_speaker.text = "%s  [%d/%d]" % [UiKit.T(speaker_key), _focus + 1, _lines.size()]
	var accent := _accent(line)
	_bubble_speaker.add_theme_color_override("font_color", accent.darkened(0.25))
	var text := UiKit.T(str(line.get("text", "")))
	_bubble_body.text = text
	# Typewriter: reveal character by character, rest, auto-advance.
	# Reduced motion shows the full line at once with the same rest.
	_full_text = text
	_auto_sent = false
	_type_elapsed = 0.0
	_shown_count = 0
	_speaker_key = speaker_key
	_speaker_alert = bool(line.get("alert", false))
	_char_times.clear()
	# The line is read aloud as it types (Chen 2027-01-02); pacing stays
	# with the typewriter + read rest, and the next line cancels any
	# speech still running, so voice and page never wait on each other.
	# No voice for the language -> mechanical blips as before.
	_tts_active = AudioDirector.speak_story_text(_speaker_key, _speaker_alert, text,
		type_seconds(text) + hold_seconds(text))
	if _reduced:
		_typing = false
		_bubble_body.visible_characters = -1
		_hold_left = hold_seconds(text)
		# Full text at once: one voice prompt instead of typing sounds.
		if not _tts_active:
			AudioDirector.play_story_blip(_speaker_key, _speaker_alert)
	else:
		var acc := 0.0
		for delay_v: Variant in char_delays(text):
			acc += float(delay_v)
			_char_times.append(acc)
		_typing = not text.is_empty()
		_bubble_body.visible_characters = 0
		_hold_left = hold_seconds(text) if text.is_empty() else 0.0
	# Bubble flavour by speaker: resonance = thought bubble (soft, dashed
	# feel via pale fill), system/narration = mechanical caption plate,
	# everyone else = white speech bubble with ink border.
	var fill := Color.WHITE
	var radius := 26
	var bw := 3
	if speaker_key.contains("共鳴"):
		_bubble_body.add_theme_color_override("font_color", INK)
		fill = Color("fff4e0")
		radius = 34
	elif speaker_key.begins_with("系統") or speaker_key.begins_with("旁白"):
		fill = Color("101826")
		radius = 4
		bw = 2
		_bubble_body.add_theme_color_override("font_color", Color("d7f3ff"))
		_bubble_speaker.add_theme_color_override("font_color", UiKit.GOLD)
	else:
		_bubble_body.add_theme_color_override("font_color", INK)
	_bubble.add_theme_stylebox_override("panel", UiKit.box(fill, INK if radius > 10 else accent, radius, bw))
	# Font size by length so five languages stay readable, never clipped.
	var fs := 20
	if text.length() > 90:
		fs = 16
	elif text.length() > 55:
		fs = 18
	_bubble_body.add_theme_font_size_override("font_size", UiKit.scaled_size(fs))
	_hint.text = UiKit.T("點擊或按空白鍵繼續") if _focus + 1 < _lines.size() else UiKit.T("點擊或按空白鍵開始")

func _place_bubble() -> void:
	if _bubble == null or _lines.is_empty():
		return
	var rect := _panel_rect(page_of(_focus), _focus % PER_PAGE)
	var tl := _to_screen(rect.position)
	var br := _to_screen(rect.position + rect.size)
	var w := clampf((br.x - tl.x) * 0.78, 360.0, 470.0)
	var text_len := _bubble_body.text.length()
	var h := 102.0 if text_len <= 55 else 124.0 if text_len <= 90 else 148.0
	# Bubble sits inside the lower part of the focused panel (upper part
	# when the panel hugs the bottom), so text and art read as one frame.
	var bx := tl.x + 14.0 if (_focus % PER_PAGE) % 2 == 0 else br.x - w - 14.0
	var x := clampf(bx, 36.0, 1280.0 - w - 36.0)
	var y := br.y - h - 16.0
	if rect.get_center().y > 470.0:
		y = tl.y + 14.0
	y = clampf(y, 30.0, 720.0 - h - 34.0)
	# Keep clear of the skip button (top-right).
	if y < 96.0 and x + w > 1050.0:
		x = 1050.0 - w
	var pop := clampf(_bubble_pop, 0.0, 1.0)
	# The bubble glides to its panel instead of teleporting on advance.
	var target := Vector2(x, y + (1.0 - pop) * 18.0)
	if not _bubble_init or _reduced:
		_bubble_pos = target
		_bubble_init = true
	else:
		_bubble_pos = _bubble_pos.lerp(target, 1.0 - exp(-11.0 * get_process_delta_time()))
	_bubble.position = _bubble_pos
	_bubble.size = Vector2(w, h)
	_bubble.modulate = Color(1, 1, 1, pop)
	_bubble.pivot_offset = Vector2(w, h) * 0.5
	_bubble.scale = Vector2.ONE * (0.92 + 0.08 * pop)
