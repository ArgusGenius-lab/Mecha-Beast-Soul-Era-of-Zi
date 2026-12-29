class_name UiKit
extends RefCounted
## Shared look for the whole game: palette, styled panels/buttons/labels, texture cache.

const BG := Color("0b1220")
const PANEL := Color("121c30")
const PANEL_HI := Color("1a2842")
const BORDER := Color("2c4363")
const ORANGE := Color("ff7a1a")
const ORANGE_HI := Color("ffa04d")
const CYAN := Color("35d0ff")
const TEXT := Color("e8eef7")
const MUTED := Color("8fa3bf")
const DIM := Color("5b6f8c")
const GOOD := Color("5be38a")
const BAD := Color("ff5d6c")
const GOLD := Color("ffd24a")

static var _tex_cache: Dictionary = {}
static var _box_cache: Dictionary = {} # styleboxes are immutable once built; sharing cuts screen-rebuild cost on phones
static var _ui_scale_cache := -1.0
## Test/capture hook: >0 forces ui_scale (simulating a small phone viewport
## on desktop). Production code never sets it.
static var ui_scale_override := 0.0
static var _ui_scale_ms := -10000

## Small-height phones (iPhone Safari landscape with address/tab bars,
## ~240-400px visible height) shrink the 1280x720 canvas a lot, so UI
## text/buttons get tiny. Scale fonts and touch targets up a little when
## the browser viewport height is under 500px. Keep the bump modest
## (1.08/1.15, was 1.18/1.3): the layout is fixed 1280x720, so aggressive
## font scaling only crowds/clips long English strings (Chen 2026-12-19
## iPhone screenshot: header text looked squeezed). The canvas itself is
## never stretched; it stays 16:9 fitted to the visible height.
static func ui_scale() -> float:
	if ui_scale_override > 0.0:
		return ui_scale_override
	if _ui_scale_cache > 0.0 and Time.get_ticks_msec() - _ui_scale_ms < 1000:
		return _ui_scale_cache
	_ui_scale_ms = Time.get_ticks_msec()
	_ui_scale_cache = 1.0
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		var h := float(js.eval("(window.visualViewport ? window.visualViewport.height : window.innerHeight) || 720"))
		if h > 0.0 and h < 380.0:
			_ui_scale_cache = 1.15
		elif h > 0.0 and h < 500.0:
			_ui_scale_cache = 1.08
	return _ui_scale_cache

static func scaled_size(size: int) -> int:
	return int(round(float(size) * ui_scale()))

const TEX_CACHE_LIMIT := 48

static func tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		var hit: Texture2D = _tex_cache[path]
		# Refresh recency (Dictionary keeps insertion order).
		_tex_cache.erase(path)
		_tex_cache[path] = hit
		return hit
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_tex_cache[path] = t
	# Cap decoded textures held forever: browsing the codex loads every
	# 512px portrait, and an unbounded cache can OOM-kill iOS Safari
	# when the next battle loads (Chen s9 crash 2026-12-21). Visible
	# nodes keep their own references, so eviction only drops ours.
	while _tex_cache.size() > TEX_CACHE_LIMIT:
		_tex_cache.erase(_tex_cache.keys()[0])
	return t

static func fusion_tex(stem: String) -> Texture2D:
	# Enemy fusion portraits live with the enemy sprites in assets/units/
	# so player fusions (assets/) and enemy fusions can never be mixed up.
	if stem.begins_with("enemy_fusion_"):
		return tex("res://assets/units/%s.png" % stem)
	# Canonical portraits live in assets/; assets/ai/ only holds twinfang.
	# Prefer assets/ so stale duplicates in assets/ai/ can never shadow
	# the current uploaded set.
	var t := tex("res://assets/%s.png" % stem)
	if t == null:
		t = tex("res://assets/ai/%s.png" % stem)
	return t

static func sprite_tex(tex_name: String) -> Texture2D:
	var t := tex("res://assets/units/%s.png" % tex_name)
	if t == null and tex_name.begins_with("enemy_"):
		# Dedicated enemy art may not be uploaded yet: never show blank.
		var fallback := {"enemy_orbital_lancer": "e_hyena", "enemy_storm_raptor": "e_hyena", "enemy_defense_turret": "e_scorpion", "enemy_aegis_guard": "e_bear", "enemy_shadow_panther": "e_hyena", "enemy_boss_swordsman": "e_hyena"}
		t = tex("res://assets/units/%s.png" % str(fallback.get(tex_name, "e_hyena")))
	return t

static func unit_tex(id: String) -> Texture2D:
	var d: Dictionary = GameData.unit_def(id)
	return sprite_tex(str(d.get("tex", "")))

static func item_tex(id: String) -> Texture2D:
	match GameData.item_kind(id):
		"material":
			return tex("res://assets/icons/mat_%s.png" % id)
		"equip":
			var t := tex(GameData.armor_art_path(id)) if GameData.equip_locked(id) else null
			if t == null:
				t = tex("res://assets/icons/eq_%s.png" % id)
			if t != null:
				return t
			# New equipment without dedicated art falls back to a same-glyph icon.
			var glyph := str((GameData.EQUIP.get(id, {}) as Dictionary).get("glyph", ""))
			for other: String in GameData.EQUIP:
				if str((GameData.EQUIP[other] as Dictionary).get("glyph", "")) == glyph:
					t = tex("res://assets/icons/eq_%s.png" % other)
					if t != null:
						return t
			return null
		"soul":
			return tex("res://assets/icons/soul_%s.png" % id)
	return null

static func element_tex(id: String) -> Texture2D:
	return tex("res://assets/icons/el_%s.png" % id)

static func box(bg: Color, border: Color = BORDER, radius: int = 6, bw: int = 1) -> StyleBoxFlat:
	var key := "%s|%s|%d|%d" % [bg.to_html(), border.to_html(), radius, bw]
	if _box_cache.has(key):
		return _box_cache[key]
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.anti_aliasing = true
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	_box_cache[key] = s
	return s

static func panel(bg: Color = PANEL, border: Color = BORDER, radius: int = 8) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(bg, border, radius))
	return p

static func label(text: String, size: int = 16, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", scaled_size(size))
	l.add_theme_color_override("font_color", color)
	# Keep localized text centered inside the available container width.
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func wrap_label(text: String, size: int = 14, color: Color = MUTED) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

static func style_button(b: Button, kind: String = "normal", size: int = 16) -> void:
	var base := PANEL_HI
	var border := BORDER
	var hover := Color("24375a")
	var font_color := TEXT
	match kind:
		"primary":
			base = Color("c85a10")
			border = ORANGE_HI
			hover = ORANGE
		"danger":
			base = Color("5a1f2a")
			border = Color("a64453")
			hover = Color("7a2938")
		"good":
			base = Color("1f5a3a")
			border = Color("3fa86a")
			hover = Color("2a7a50")
		"tab":
			base = PANEL
			border = BORDER
		"ghost":
			base = Color(0.04, 0.08, 0.15, 0.72)
			border = BORDER
	b.add_theme_stylebox_override("normal", box(base, border, 6, 1))
	b.add_theme_stylebox_override("hover", box(hover, CYAN if kind != "primary" else Color.WHITE, 6, 1))
	b.add_theme_stylebox_override("pressed", box(hover.darkened(0.2), ORANGE, 6, 1))
	b.add_theme_stylebox_override("focus", box(Color(0, 0, 0, 0), CYAN, 6, 2))
	b.add_theme_stylebox_override("disabled", box(Color("0f1626"), Color("1d2a42"), 6, 1))
	b.add_theme_color_override("font_color", font_color)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color("4a5b78"))
	b.add_theme_font_size_override("font_size", scaled_size(size))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.autowrap_mode = TextServer.AUTOWRAP_OFF # word-smart CJK line breaking per button made screen rebuilds lag on phones
	b.clip_text = false
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

static func button(text: String, kind: String = "normal", min_size: Vector2 = Vector2(0, 36), size: int = 16) -> Button:
	var b := Button.new()
	b.text = text
	var ms := min_size
	if ui_scale() > 1.0:
		# 1280x720 is shown at roughly half size on a phone, so a 44px
		# viewport button is only ~21 CSS px under the finger. Header
		# controls need a much taller viewport target to feel responsive.
		ms.y = maxf(ms.y, 56.0) # compact sizes already account for phone scale
	b.custom_minimum_size = ms
	style_button(b, kind, size)
	return b

## Make a fixed header/top-corner button respond on touch-down instead of
## release. The default release action is cancelled when a fingertip rolls
## a few pixels off a small button, which Chen reported as the top-right
## language/fullscreen squares feeling unresponsive. Only use this outside
## drag-scroll lists, where press activation would break swipe scrolling.
static func touch_button(b: Button, min_height: float = 0.0) -> Button:
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	if ui_scale() > 1.0:
		b.custom_minimum_size.y = maxf(b.custom_minimum_size.y, min_height if min_height > 0.0 else 56.0)
	else:
		b.custom_minimum_size.y = maxf(b.custom_minimum_size.y, 44.0)
	return b

## Shared top-right header slots (Chen 2026-12-21): every screen keeps
## fullscreen / back / language in the same order, size and position,
## with LANGUAGE in the far top-right corner. Camp used to put its back
## button in the corner where command center keeps language, so a tap
## returning from camp could land on language and switch zh_TW -> zh_CN.
static func header_separation() -> int:
	return 8 if ui_scale() > 1.0 else 10

static func header_slot_size(kind: String) -> Vector2:
	var compact := ui_scale() > 1.0
	match kind:
		"language":
			return Vector2(100, 56) if compact else Vector2(100, 44)
		"back":
			return Vector2(168, 56) if compact else Vector2(160, 44)
		_: # fullscreen
			return Vector2(152, 56) if compact else Vector2(160, 44)

static func header_slot_rect(kind: String) -> Rect2:
	var compact := ui_scale() > 1.0
	var gap := float(header_separation())
	var lang := header_slot_size("language")
	var back := header_slot_size("back")
	var fs := header_slot_size("fullscreen")
	var right := 1248.0 # 1280 canvas minus 32px header margin: Chen still saw the desktop corner box clipped at 16px, so keep a full safe margin inside the canvas (2026-12-22)
	var y := 6.0
	var h := 80.0 if compact else 52.0
	match kind:
		"language":
			return Rect2(right - lang.x, y, lang.x, h)
		"back":
			return Rect2(right - lang.x - gap - back.x, y, back.x, h)
		_:
			return Rect2(right - lang.x - gap - back.x - gap - fs.x, y, fs.x, h)

static func header_panel(bg: Color) -> PanelContainer:
	# Header bars carry a wider side margin than content panels so the
	# far-right language box sits 32px inside the canvas, matching
	# header_slot_rect(); at the old 10px it read as clipped on desktop.
	var p := PanelContainer.new()
	var style := box(bg, BORDER, 0).duplicate() as StyleBoxFlat
	style.content_margin_left = 32
	style.content_margin_right = 32
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", style)
	return p

static func header_button(text: String, kind: String) -> Button:
	var b := button(text, "ghost", header_slot_size(kind), 13 if ui_scale() > 1.0 else 14)
	# Long labels (e.g. English "Return to Command Center") must wrap
	# inside the fixed slot instead of widening it and pushing the
	# language button out of its corner.
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.clip_text = true
	return touch_button(b)

## One physical tap, one header action (Chen 2026-12-21): header buttons
## activate on press, and a touch also produces an emulated mouse press.
## The first event swaps the screen synchronously, so the duplicate landed
## on the same slot of the NEXT screen -- camp "back" fell through to
## command center "back" and returned straight to title, and language
## cycled twice. Guard per slot: a second activation of the same slot
## within the window is the same tap, not a new one.
static var _header_last_msec: Dictionary = {}

static func header_press_allowed(kind: String) -> bool:
	var now := Time.get_ticks_msec()
	var last := int(_header_last_msec.get(kind, -10000))
	if now - last < 400:
		return false
	_header_last_msec[kind] = now
	return true

static func connect_header(b: Button, kind: String, action: Callable) -> void:
	b.pressed.connect(func() -> void:
		if header_press_allowed(kind):
			action.call())

static func header_spacer(kind: String) -> Control:
	var c := Control.new()
	c.custom_minimum_size = header_slot_size(kind)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func set_selected(b: Button, selected: bool, kind: String = "normal") -> void:
	if selected:
		b.add_theme_stylebox_override("normal", box(Color("203455"), ORANGE, 6, 2))
	else:
		style_button(b, kind, int(round(float(b.get_theme_font_size("font_size")) / ui_scale())))

static func bar(value: float, max_value: float, color: Color, size: Vector2 = Vector2(120, 10)) -> Control:
	var c := Control.new()
	c.custom_minimum_size = size
	c.set_meta("v", value)
	c.set_meta("m", max_value)
	c.set_meta("c", color)
	c.draw.connect(func() -> void:
		var r := Rect2(Vector2.ZERO, c.size)
		c.draw_rect(r, Color("070b14"))
		var frac := clampf(float(c.get_meta("v")) / maxf(1.0, float(c.get_meta("m"))), 0.0, 1.0)
		c.draw_rect(Rect2(r.position + Vector2.ONE, Vector2((r.size.x - 2) * frac, r.size.y - 2)), c.get_meta("c"))
		c.draw_rect(r, BORDER, false, 1.0))
	return c

static func icon_rect(t: Texture2D, size: Vector2) -> TextureRect:
	var r := TextureRect.new()
	r.texture = t
	r.custom_minimum_size = size
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

## Argus creator emblem badge overlaid on unit art (Chen 2026-12-20):
## runtime overlay only, original portraits and hidden marks untouched.
static func emblem_badge(size: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(size, size)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func() -> void:
		var ctr := c.size * 0.5
		c.draw_circle(ctr, size * 0.5, Color(0.02, 0.03, 0.07, 0.82))
		c.draw_arc(ctr, size * 0.48, 0, TAU, 32, Color(ORANGE_HI, 0.9), 1.5)
		var t := ArgusEmblem.tex()
		if t != null:
			c.draw_texture_rect(t, Rect2(ctr - Vector2.ONE * size * 0.36, Vector2.ONE * size * 0.72), false))
	return c

static func unit_icon(t: Texture2D, size: Vector2) -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = size
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var r := icon_rect(t, size)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(r)
	if t != null:
		var bs := clampf(size.x * 0.34, 14.0, 30.0)
		var badge := emblem_badge(bs)
		badge.position = Vector2(size.x - bs, size.y - bs)
		wrap.add_child(badge)
	return wrap

static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

static func full(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0

static func at(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.position = Vector2(x, y)
	c.size = Vector2(w, h)
	c.custom_minimum_size = Vector2(w, h)

static func rich(text: String, size: int = 14) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	r.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_font_size_override("normal_font_size", scaled_size(size))
	r.add_theme_font_size_override("bold_font_size", scaled_size(size))
	r.add_theme_color_override("default_color", TEXT)
	r.text = text
	return r

static func hex(c: Color) -> String:
	return c.to_html(false)

## Route every visible string through the catalog (the Chinese text is its own key).
static func T(key: String, repl: Dictionary = {}) -> String:
	return I18n.t(key, repl)

## Fullscreen toggle (mobile / itch web play). On web this must run from a
## user gesture (button press); the itch embed also needs its fullscreen
## button enabled so the iframe carries allowfullscreen.
# JavaScriptBridge.eval is a JS round-trip; title/command screens poll the
# fullscreen label every frame, which caused visible lag on phones. Cache
# capability/state queries briefly (state can only change via user action).
static var _fs_cache_ms := -10000
static var _fs_cache := false
static var _fs_supported_cache := -1
static var _ios_cache := -1
static var _standalone_cache := -1
static var standalone_override := -1 # test hook: 0/1 forces is_standalone()

static func is_fullscreen() -> bool:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var now := Time.get_ticks_msec()
		if now - _fs_cache_ms < 500:
			return _fs_cache
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		# Also true when launched from the home screen as a PWA
		# (display-mode fullscreen/standalone, no browser chrome).
		_fs_cache = bool(js.eval("!!(document.fullscreenElement||document.webkitFullscreenElement||window.matchMedia('(display-mode: fullscreen)').matches||window.matchMedia('(display-mode: standalone)').matches||navigator.standalone)"))
		_fs_cache_ms = now
		return _fs_cache
	var mode := DisplayServer.window_get_mode()
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN

## iPhone Safari has no element fullscreen API at all (only <video>), and
## no orientation.lock either; iPad Safari has the webkit-prefixed variant.
## Detect capability up front so the button never pretends to work.
static func fullscreen_supported() -> bool:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		if _fs_supported_cache >= 0:
			return _fs_supported_cache == 1
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		_fs_supported_cache = 1 if bool(js.eval("!!(document.documentElement.requestFullscreen||document.documentElement.webkitRequestFullscreen)")) else 0
		return _fs_supported_cache == 1
	return true

## Launched from home screen (PWA standalone/fullscreen display mode):
## already chromeless, so fullscreen buttons are hidden (Chen 2026-12-19).
static func is_standalone() -> bool:
	if standalone_override >= 0:
		return standalone_override == 1
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		if _standalone_cache >= 0:
			return _standalone_cache == 1
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		# Exclude element fullscreen: display-mode: fullscreen also matches
		# during requestFullscreen in some browsers, and the shell's
		# first-gesture auto-fullscreen can fire before the title screen
		# first asks. A home-screen launch has no fullscreenElement, so
		# this keeps the toggle visible (and exitable) in a browser tab.
		_standalone_cache = 1 if bool(js.eval("!!((window.matchMedia('(display-mode: fullscreen)').matches||window.matchMedia('(display-mode: standalone)').matches||navigator.standalone)&&!document.fullscreenElement&&!document.webkitFullscreenElement)")) else 0
		return _standalone_cache == 1
	return false

static func is_ios_web() -> bool:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		if _ios_cache >= 0:
			return _ios_cache == 1
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		_ios_cache = 1 if bool(js.eval("(/iPhone|iPad|iPod/.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1))")) else 0
		return _ios_cache == 1
	return false

## Notice shown when fullscreen cannot open: iPhone gets the add-to-home
## -screen workaround, other browsers get the itch button hint.
static func fullscreen_notice_key() -> String:
	if is_ios_web() and not fullscreen_supported():
		return "iPhone Safari 不支援網頁全螢幕。請將手機打橫遊玩，或點分享按鈕「加入主畫面」，再從主畫面圖示開啟，畫面會接近全螢幕。加入主畫面即可從桌面開啟遊戲。"
	return "此瀏覽器無法開啟全螢幕，請使用 itch 頁面的全螢幕按鈕。"

static func set_fullscreen(on: bool) -> void:
	_fs_cache_ms = -10000  # force re-read after toggling
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var js: Object = Engine.get_singleton("JavaScriptBridge")
		if on:
			# Enter fullscreen (standard + webkit prefix for iPad Safari),
			# then try to lock landscape on phones. Orientation lock is
			# best-effort: unsupported browsers just keep the rotate hint.
			js.eval("(function(){var el=document.documentElement;var lock=function(){try{if(screen.orientation&&screen.orientation.lock){var q=screen.orientation.lock('landscape');if(q&&q.catch)q.catch(function(){});}}catch(e){}};var req=el.requestFullscreen||el.webkitRequestFullscreen;if(!req)return;var p;try{p=req.call(el);}catch(e){return;}if(p&&p.then){p.then(lock).catch(function(){});}else{lock();}})()")
		else:
			js.eval("(function(){try{if(screen.orientation&&screen.orientation.unlock)screen.orientation.unlock();}catch(e){} if(document.exitFullscreen)document.exitFullscreen();else if(document.webkitExitFullscreen)document.webkitExitFullscreen();})()")
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)

static func fullscreen_label() -> String:
	if is_fullscreen():
		return T("全螢幕：開")
	return T("全螢幕：關") if fullscreen_supported() else T("全螢幕：不支援")

static func bgm_toggle_label() -> String:
	return T("ui.audio.bgm_on" if AudioDirector.is_music_enabled() else "ui.audio.bgm_off")

static func attack_sfx_toggle_label() -> String:
	return T("ui.audio.attack_sfx_on" if AudioDirector.is_attack_sfx_enabled() else "ui.audio.attack_sfx_off")

## Shared BGM / attack-SFX switches (Chen 2026-12-22): title top bar and
## battle pause use the same buttons, labels and persisted state.
static func audio_toggle_button(kind: String, min_size: Vector2 = Vector2(0, 46)) -> Button:
	var is_bgm := kind == "bgm"
	var b := button(bgm_toggle_label() if is_bgm else attack_sfx_toggle_label(), "ghost", min_size, 15)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.clip_text = true
	touch_button(b)
	connect_header(b, "audio_" + kind, func() -> void:
		AudioDirector.unlock_audio()
		if is_bgm:
			AudioDirector.set_music_enabled(not AudioDirector.is_music_enabled())
			b.text = bgm_toggle_label()
		else:
			AudioDirector.set_attack_sfx_enabled(not AudioDirector.is_attack_sfx_enabled())
			b.text = attack_sfx_toggle_label())
	return b

static func tutorial_toggle_label() -> String:
	return T("tutorial.toggle_on" if SaveStore.is_tutorial_hints_enabled() else "tutorial.toggle_off")

## Beginner-hints switch (Chen 2026-12-29): veterans turn the strong
## guide and reminders off and play directly. Shared by the title
## screen and the battle pause menu; persisted in SaveStore.
static func tutorial_toggle_button(min_size: Vector2 = Vector2(0, 46), on_toggled: Callable = Callable()) -> Button:
	var b := button(tutorial_toggle_label(), "ghost", min_size, 15)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.clip_text = true
	touch_button(b)
	b.pressed.connect(func() -> void:
		SaveStore.set_tutorial_hints_enabled(not SaveStore.is_tutorial_hints_enabled())
		b.text = tutorial_toggle_label()
		if on_toggled.is_valid():
			on_toggled.call())
	return b

static func stat_line(u: BattleUnit) -> String:
	return T("攻 {a}  防 {d}  移 {m}  射 {r}", {"a": u.atk, "d": u.def, "m": u.mov, "r": u.rng})
