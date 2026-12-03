class_name BattleView
extends Control
## Draws the 12x9 map, units, zones, highlights and combat effects. Input is reported through signals.

signal tile_clicked(tile: Vector2i)
signal tile_hovered(tile: Vector2i)
signal cancelled

const T := GameData.TILE
const ISO_HALF_W := T * 0.5
const ISO_HALF_H := T * 0.25
const ISO_ORIGIN := Vector2(GameData.ROWS * ISO_HALF_W + 20.0, 28.0)
const PLAYER_COLOR := Color("35d0ff")
const ENEMY_COLOR := Color("ff5d6c")

var state: BattleState
var fills: Dictionary = {}       # Vector2i -> Color
var outlines: Dictionary = {}    # Vector2i -> Color
var selected_uid := 0
var hover := Vector2i(-1, -1)
var vis: Dictionary = {}         # uid -> visual state
var fx: Array = []
var ghosts: Array = []
var _time := 0.0
var _shake := 0.0

func _ready() -> void:
	custom_minimum_size = Vector2(GameData.COLS * T, GameData.ROWS * T)
	custom_minimum_size = Vector2((GameData.COLS + GameData.ROWS) * ISO_HALF_W + 40.0, (GameData.COLS + GameData.ROWS) * ISO_HALF_H + 80.0)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

func speed() -> float:
	return clampf(float(TuningStore.get_value("ui.battle.animation_speed", 1.0)), 0.5, 2.0)

func reduced() -> bool:
	return bool(TuningStore.get_value("ui.reduced_motion", false))

func density() -> float:
	return clampf(float(TuningStore.get_value("environment.particles.density", 0.4)), 0.0, 2.0)

static func center_of(tile: Vector2i) -> Vector2:
	return ISO_ORIGIN + Vector2((tile.x - tile.y) * ISO_HALF_W, (tile.x + tile.y) * ISO_HALF_H)

static func diamond(tile: Vector2i, inset: float = 0.0) -> PackedVector2Array:
	var c := center_of(tile)
	var hw := maxf(2.0, ISO_HALF_W - inset)
	var hh := maxf(2.0, ISO_HALF_H - inset * 0.5)
	return PackedVector2Array([c + Vector2(0, -hh), c + Vector2(hw, 0), c + Vector2(0, hh), c + Vector2(-hw, 0)])

func set_state(s: BattleState) -> void:
	state = s
	vis.clear()
	fx.clear()
	ghosts.clear()
	for u: BattleUnit in state.units:
		_vis(u)

func _vis(u: BattleUnit) -> Dictionary:
	if not vis.has(u.uid):
		vis[u.uid] = {"p": center_of(u.pos), "lunge": Vector2.ZERO, "lunge_t": 0.0, "flash": 0.0, "shake": 0.0, "pop": 0.0, "moving": false}
	return vis[u.uid]

func clear_marks() -> void:
	fills.clear()
	outlines.clear()
	queue_redraw()

func is_animating() -> bool:
	for k: Variant in vis:
		var v: Dictionary = vis[k]
		if bool(v.moving) or float(v.lunge_t) > 0.0:
			return true
	for e: Dictionary in fx:
		if bool(e.get("block", false)):
			return true
	return false

# ---- events -----------------------------------------------------------------
func on_event(kind: String, data: Dictionary) -> void:
	var sp := speed()
	match kind:
		"move":
			var u := state.get_unit(int(data.uid))
			if u != null:
				var v := _vis(u)
				v.moving = true
		"attack", "skill", "combo":
			var u2 := state.get_unit(int(data.uid))
			if u2 != null:
				var v2 := _vis(u2)
				var dir := (center_of(data.to) - center_of(data.from)).normalized()
				v2.lunge = dir * 16.0
				v2.lunge_t = 0.28 / sp
			if kind == "combo":
				var p := state.get_unit(int(data.partner))
				if p != null:
					var v3 := _vis(p)
					v3.lunge = (center_of(data.to) - center_of(p.pos)).normalized() * 16.0
					v3.lunge_t = 0.28 / sp
			if kind == "skill":
				var col := GameData.element_color(str(data.element))
				_add_fx({"kind": "beam", "a": center_of(data.from), "b": center_of(data.to), "color": col, "dur": 0.3 / sp, "block": true})
				_add_fx({"kind": "text", "pos": center_of(data.from) + Vector2(0, -40), "text": str(data.name), "color": col, "dur": 0.9 / sp, "size": 18})
			elif kind == "combo":
				_add_fx({"kind": "text", "pos": center_of(data.from) + Vector2(0, -44), "text": "連攜・%s" % str(data.name), "color": UiKit.GOLD, "dur": 1.0 / sp, "size": 18})
				_add_fx({"kind": "beam", "a": center_of(data.from), "b": center_of(data.to), "color": UiKit.GOLD, "dur": 0.3 / sp, "block": true})
			else:
				_add_fx({"kind": "beam", "a": center_of(data.from), "b": center_of(data.to), "color": Color.WHITE, "dur": 0.16 / sp, "block": true, "width": 3.0})
		"damage":
			var tgt := state.get_unit(int(data.uid))
			var pos: Vector2 = center_of(data.pos)
			_add_fx({"kind": "text", "pos": pos + Vector2(randf_range(-8, 8), -26), "text": str(int(data.amount)), "color": Color("ffd0d0") if str(data.side) == "player" else Color.WHITE, "dur": 0.8 / sp, "size": 22})
			_add_fx({"kind": "burst", "pos": pos, "color": Color("ffb36b"), "dur": 0.3 / sp, "count": int(round(8.0 * density() + 3.0))})
			if tgt != null:
				var vt := _vis(tgt)
				vt.flash = 0.25
				if not reduced():
					_shake = 0.2
		"heal":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -26), "text": "+%d" % int(data.amount), "color": UiKit.GOOD, "dur": 0.9 / sp, "size": 20})
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.GOOD, "radius": 34.0, "dur": 0.5 / sp})
		"defeat":
			var ghost := {"tex": str(data.tex), "pos": center_of(data.pos), "scale": float(data.scale), "t": 0.0, "dur": 0.55 / sp, "tint": data.get("tint", Color.WHITE), "parts": data.get("parts", [])}
			ghosts.append(ghost)
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": Color("ffb36b"), "radius": 56.0, "dur": 0.5 / sp, "block": true})
			_add_fx({"kind": "burst", "pos": center_of(data.pos), "color": Color("ffd24a"), "dur": 0.5 / sp, "count": int(round(14.0 * density() + 4.0))})
			vis.erase(int(data.uid))
		"reaction":
			var c: Color = data.color
			_add_fx({"kind": "ring", "pos": center_of(data.center), "color": c, "radius": 64.0 + 56.0 * float(data.radius), "dur": 0.6 / sp, "block": true})
			_add_fx({"kind": "burst", "pos": center_of(data.center), "color": c, "dur": 0.5 / sp, "count": int(round(18.0 * density() + 6.0))})
			_add_fx({"kind": "text", "pos": center_of(data.center) + Vector2(0, -52), "text": str(data.name), "color": c, "dur": 1.3 / sp, "size": 24})
		"status":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -34), "text": str(GameData.STATUS_NAMES.get(data.name, data.name)), "color": Color("c9a0ff"), "dur": 0.9 / sp, "size": 16})
		"resist":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -34), "text": "抵抗", "color": UiKit.MUTED, "dur": 0.8 / sp, "size": 16})
		"fuse":
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.ORANGE_HI, "radius": 90.0, "dur": 0.7 / sp, "block": true})
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.CYAN, "radius": 60.0, "dur": 0.5 / sp})
			_add_fx({"kind": "burst", "pos": center_of(data.pos), "color": UiKit.ORANGE_HI, "dur": 0.6 / sp, "count": int(round(22.0 * density() + 6.0))})
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -56), "text": str(data.name), "color": UiKit.ORANGE_HI, "dur": 1.5 / sp, "size": 24})
			var fu := state.get_unit(int(data.uid))
			if fu != null:
				var vf := _vis(fu)
				vf.pop = 0.4
		"split":
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.CYAN, "radius": 70.0, "dur": 0.5 / sp, "block": true})
			for u: BattleUnit in state.units:
				_vis(u)
		"awaken":
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.GOLD, "radius": 80.0, "dur": 0.7 / sp, "block": true})
			_add_fx({"kind": "burst", "pos": center_of(data.pos), "color": UiKit.GOLD, "dur": 0.6 / sp, "count": int(round(18.0 * density() + 6.0))})
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -44), "text": "魂石解放!", "color": UiKit.GOLD, "dur": 1.2 / sp, "size": 22})
		"resonance":
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": GameData.element_color(str(data.element)), "radius": 44.0, "dur": 0.5 / sp})
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -36), "text": "地形共鳴", "color": GameData.element_color(str(data.element)), "dur": 1.0 / sp, "size": 16})
		"crystal":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -30), "text": "能量晶 +1", "color": UiKit.CYAN, "dur": 1.0 / sp, "size": 16})
			_add_fx({"kind": "burst", "pos": center_of(data.pos), "color": UiKit.CYAN, "dur": 0.4 / sp, "count": 8})
		"infuse":
			_add_fx({"kind": "ring", "pos": center_of(data.pos), "color": UiKit.CYAN, "radius": 60.0, "dur": 0.6 / sp, "block": true})
		"zone":
			_add_fx({"kind": "ring", "pos": center_of(data.center), "color": GameData.element_color(str(data.element)), "radius": 40.0, "dur": 0.4 / sp})
		"fusing":
			_add_fx({"kind": "text", "pos": center_of(data.a) + Vector2(0, -44), "text": "合體中!", "color": UiKit.BAD, "dur": 1.4 / sp, "size": 20})
		"fuse_interrupted":
			_add_fx({"kind": "text", "pos": center_of(data.pos) + Vector2(0, -44), "text": "合體被打斷!", "color": UiKit.GOOD, "dur": 1.4 / sp, "size": 20})
	queue_redraw()

func _add_fx(e: Dictionary) -> void:
	e["t"] = 0.0
	fx.append(e)

# ---- update -----------------------------------------------------------------
func _process(delta: float) -> void:
	_time += delta
	if state == null:
		return
	var sp := speed()
	var live: Dictionary = {}
	for u0: BattleUnit in state.units:
		live[u0.uid] = true
	for k: Variant in vis.keys():
		if not live.has(k):
			vis.erase(k)
	for u: BattleUnit in state.units:
		var v := _vis(u)
		var target := center_of(u.pos)
		var p: Vector2 = v.p
		if p.distance_to(target) > 0.5:
			p = p.move_toward(target, 560.0 * sp * delta)
			v.p = p
			v.moving = p.distance_to(target) > 0.5
		else:
			v.p = target
			v.moving = false
		if float(v.lunge_t) > 0.0:
			v.lunge_t = maxf(0.0, float(v.lunge_t) - delta)
		v.flash = maxf(0.0, float(v.flash) - delta)
		v.pop = maxf(0.0, float(v.pop) - delta)
	for e: Dictionary in fx:
		e.t = float(e.t) + delta
	fx = fx.filter(func(e: Dictionary) -> bool: return float(e.t) < float(e.dur))
	for g: Dictionary in ghosts:
		g.t = float(g.t) + delta
	ghosts = ghosts.filter(func(g: Dictionary) -> bool: return float(g.t) < float(g.dur))
	_shake = maxf(0.0, _shake - delta)
	queue_redraw()

# ---- input ------------------------------------------------------------------
func tile_at(pos: Vector2) -> Vector2i:
	var q := pos - ISO_ORIGIN
	var fx := q.x / ISO_HALF_W
	var fy := q.y / ISO_HALF_H
	return Vector2i(roundi((fx + fy) * 0.5), roundi((fy - fx) * 0.5))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var t := tile_at((event as InputEventMouseMotion).position)
		if t != hover:
			hover = t
			tile_hovered.emit(t)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var tile := tile_at(mb.position)
		if mb.button_index == MOUSE_BUTTON_LEFT:
			tile_clicked.emit(tile)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			cancelled.emit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		hover = Vector2i(-1, -1)
		tile_hovered.emit(hover)

# ---- drawing ----------------------------------------------------------------
func _draw() -> void:
	if state == null:
		return
	var font := get_theme_default_font()
	var off := Vector2.ZERO
	if _shake > 0.0:
		off = Vector2(sin(_time * 90.0), cos(_time * 77.0)) * 3.0 * (_shake / 0.2)
	draw_set_transform(off, 0.0, Vector2.ONE)
	_draw_terrain()
	_draw_zones(font)
	_draw_marks()
	_draw_units(font)
	_draw_ghosts()
	_draw_fx(font)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_terrain() -> void:
	for y in range(GameData.ROWS):
		for x in range(GameData.COLS):
			var tile := Vector2i(x, y)
			var terr := state.terrain(tile)
			var r := Rect2(center_of(tile) - Vector2(T, T) * 0.5, Vector2(T, T))
			var t := UiKit.tex("res://assets/tiles/t_%s.png" % str(terr.id))
			if t != null:
				draw_texture_rect(t, r, false)
			else:
				draw_colored_polygon(diamond(tile), terr.color)
			if str(terr.id) == "crystal" and state.picked.has(tile):
				draw_colored_polygon(diamond(tile, 2.0), Color(0.02, 0.04, 0.08, 0.6))
			draw_polyline(diamond(tile, 1.0), Color(0, 0, 0, 0.35), 1.0, true)

func _draw_zones(font: Font) -> void:
	for p: Vector2i in state.zones:
		var z: Dictionary = state.zones[p]
		var info: Dictionary = GameData.ZONES.get(str(z.type), {})
		var c: Color = info.get("color", Color.WHITE)
		var r := Rect2(center_of(p) - Vector2(T, T) * 0.5, Vector2(T, T))
		var pulse := 0.28 + 0.1 * sin(_time * 3.0 + float(p.x + p.y))
		draw_colored_polygon(diamond(p, 2.0), Color(c, pulse))
		draw_polyline(diamond(p, 2.0), Color(c, 0.9), 2.0, true)
		draw_string(font, r.position + Vector2(4, 14), str(info.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.95))
		draw_string(font, r.position + Vector2(T - 16, T - 4), str(int(z.turns)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.8))

func _draw_marks() -> void:
	for p: Vector2i in fills:
		var c: Color = fills[p]
		draw_colored_polygon(diamond(p, 1.0), c)
	for p: Vector2i in outlines:
		var c2: Color = outlines[p]
		draw_polyline(diamond(p, 2.0), c2, 3.0, true)
	if state.in_bounds(hover):
		draw_polyline(diamond(hover, 1.0), Color(1, 1, 1, 0.8), 2.0, true)

func _unit_order(a: BattleUnit, b: BattleUnit) -> bool:
	return a.pos.y < b.pos.y

func _draw_units(font: Font) -> void:
	var list: Array = state.units.duplicate()
	list.sort_custom(_unit_order)
	for u: BattleUnit in list:
		if u.alive:
			_draw_unit(u, font)

func _unit_pos(u: BattleUnit) -> Vector2:
	var v := _vis(u)
	var p: Vector2 = v.p
	if float(v.lunge_t) > 0.0:
		var k := sin(PI * (1.0 - float(v.lunge_t) / (0.28 / speed())))
		p += (v.lunge as Vector2) * k
	return p

func _draw_sprite(id_tex: String, c: Vector2, size: float, mod: Color) -> void:
	var t := UiKit.tex("res://assets/units/%s.png" % id_tex)
	if t != null:
		draw_texture_rect(t, Rect2(c - Vector2(size, size) * 0.5, Vector2(size, size)), false, mod)

func _draw_unit(u: BattleUnit, font: Font) -> void:
	var v := _vis(u)
	var c := _unit_pos(u)
	var side_col := PLAYER_COLOR if u.side == "player" else ENEMY_COLOR
	var dim := u.side == "player" and u.acted and state.phase == "player"
	var mod := Color(0.55, 0.55, 0.6, 1.0) if dim else Color.WHITE
	mod = mod * u.tint if u.boss else mod
	if float(v.flash) > 0.0:
		mod = mod.lerp(Color(2, 2, 2, 1), 0.7)
	var pop := 1.0 + 0.25 * float(v.pop) / 0.4
	var fused := u.is_fused()
	var footprint_scale := float(maxi(u.footprint.x, u.footprint.y))
	# platform
	var base_r := 27.0 * footprint_scale + (6.0 * (u.scale - 1.0))
	draw_circle(Vector2(c.x, c.y + 18), base_r * 0.95, Color(0, 0, 0, 0.35))
	draw_arc(Vector2(c.x, c.y + 14), base_r, 0, TAU, 40, Color(side_col, 0.9), 3.0)
	if fused:
		var pulse := 0.5 + 0.5 * sin(_time * 4.0)
		draw_circle(c, 40.0 + 6.0 * pulse, Color(UiKit.ORANGE, 0.16))
		draw_arc(c, 38.0 + 4.0 * pulse, 0, TAU, 48, Color(UiKit.ORANGE_HI, 0.85), 2.0)
	if u.has_status("awake"):
		draw_circle(c, 44.0, Color(UiKit.GOLD, 0.2 + 0.1 * sin(_time * 5.0)))
	if u.uid == selected_uid:
		var s := 0.5 + 0.5 * sin(_time * 6.0)
		for cell: Vector2i in state.occupied_cells(u):
			draw_polyline(diamond(cell, 1.0), Color(UiKit.ORANGE_HI, 0.55 + 0.4 * s), 3.0, true)
	# sprites
	if fused:
		var n := u.parts.size()
		var size := 40.0 * pop
		var offsets: Array = []
		match n:
			2:
				offsets = [Vector2(-10, 2), Vector2(10, -2)]
			3:
				offsets = [Vector2(-13, 6), Vector2(13, 6), Vector2(0, -10)]
			_:
				offsets = [Vector2(-14, -8), Vector2(14, -8), Vector2(-14, 12), Vector2(14, 12)]
		size = (46.0 if n == 2 else 40.0 if n == 3 else 36.0) * pop
		for i in range(n):
			var part: BattleUnit = u.parts[i]
			_draw_sprite(part.tex, c + (offsets[i] as Vector2), size, mod)
	else:
		var sz := 58.0 * u.scale * footprint_scale * pop
		_draw_sprite(u.tex, c + Vector2(0, -2), sz, mod)
	# hp bar
	var bw := 52.0
	var bp := Vector2(c.x - bw / 2.0, c.y - 34.0 - (6.0 * (u.scale - 1.0)))
	draw_rect(Rect2(bp, Vector2(bw, 7)), Color(0.02, 0.04, 0.08, 0.9))
	var frac := u.hp_ratio()
	var hc := UiKit.GOOD if frac > 0.5 else UiKit.GOLD if frac > 0.25 else UiKit.BAD
	draw_rect(Rect2(bp + Vector2(1, 1), Vector2((bw - 2) * frac, 5)), hc)
	draw_rect(Rect2(bp, Vector2(bw, 7)), Color(0, 0, 0, 0.9), false, 1.0)
	# element badge
	var et := UiKit.element_tex(u.element)
	if et != null:
		draw_texture_rect(et, Rect2(Vector2(u.pos.x * T + 2, u.pos.y * T + T - 18), Vector2(16, 16)), false)
	# fusion timer
	if fused and u.side == "player":
		var br := Rect2(Vector2(u.pos.x * T + T - 22, u.pos.y * T + 2), Vector2(20, 16))
		draw_rect(br, Color(UiKit.ORANGE, 0.95))
		draw_string(font, br.position + Vector2(0, 13), "合%d" % u.fuse_turns, HORIZONTAL_ALIGNMENT_CENTER, br.size.x, 11, Color.WHITE)
	# status chips
	var sx := u.pos.x * T + T - 12.0
	var sy := u.pos.y * T + T - 14.0
	for k: String in u.status:
		var good := GameData.STATUS_GOOD.has(k)
		var rc := Rect2(Vector2(sx, sy), Vector2(11, 12))
		draw_rect(rc, Color(0.1, 0.4, 0.2, 0.95) if good else Color(0.45, 0.1, 0.25, 0.95))
		draw_string(font, rc.position + Vector2(0, 10), str(GameData.STATUS_SHORT.get(k, "?")), HORIZONTAL_ALIGNMENT_CENTER, 11, 10, Color.WHITE)
		sx -= 12.0
	if u.fusing_with != 0:
		var a := 0.6 + 0.4 * sin(_time * 8.0)
		draw_string(font, Vector2(u.pos.x * T - 8, u.pos.y * T - 4), "合體中!", HORIZONTAL_ALIGNMENT_CENTER, T + 16, 13, Color(1.0, 0.4, 0.45, a))
		var partner := state.get_unit(u.fusing_with)
		if partner != null:
			draw_line(c, center_of(partner.pos), Color(1.0, 0.4, 0.45, a), 3.0)
	if u.boss:
		draw_string(font, Vector2(u.pos.x * T - 8, u.pos.y * T + 4), "首領", HORIZONTAL_ALIGNMENT_CENTER, T + 16, 12, Color(1, 0.85, 0.3))

func _draw_ghosts() -> void:
	for g: Dictionary in ghosts:
		var k := float(g.t) / float(g.dur)
		var a := 1.0 - k
		var sz := 58.0 * float(g.scale) * (1.0 + 0.3 * k)
		var mod := Color(1, 1, 1, a)
		var tint: Color = g.tint
		mod = Color(mod.r * tint.r, mod.g * tint.g, mod.b * tint.b, a)
		_draw_sprite(str(g.tex), g.pos, sz, mod)

func _draw_fx(font: Font) -> void:
	for e: Dictionary in fx:
		var k: float = clampf(float(e.t) / float(e.dur), 0.0, 1.0)
		match str(e.kind):
			"ring":
				var col: Color = e.color
				var r: float = float(e.radius) * (0.2 + 0.8 * k)
				draw_arc(e.pos, r, 0, TAU, 48, Color(col, 1.0 - k), 4.0 * (1.0 - k) + 1.0)
				draw_circle(e.pos, r * 0.6, Color(col, 0.18 * (1.0 - k)))
			"burst":
				var col2: Color = e.color
				var n := int(e.count)
				for i in range(n):
					var ang := TAU * float(i) / float(maxi(1, n)) + float(i) * 0.7
					var d := 10.0 + 42.0 * k * (0.6 + 0.4 * sin(float(i) * 2.3))
					var p1: Vector2 = e.pos + Vector2(cos(ang), sin(ang)) * d
					var p2: Vector2 = e.pos + Vector2(cos(ang), sin(ang)) * (d + 8.0 * (1.0 - k))
					draw_line(p1, p2, Color(col2, 1.0 - k), 2.5)
			"beam":
				var col3: Color = e.color
				var w: float = float(e.get("width", 6.0))
				var head: Vector2 = (e.a as Vector2).lerp(e.b, minf(1.0, k * 2.0))
				var tail: Vector2 = (e.a as Vector2).lerp(e.b, maxf(0.0, k * 2.0 - 0.5))
				draw_line(tail, head, Color(col3, 0.35 * (1.0 - k)), w * 2.5)
				draw_line(tail, head, Color(col3, 1.0 - k * 0.5), w)
				draw_circle(head, w * 1.3, Color(1, 1, 1, 1.0 - k))
			"text":
				var pos: Vector2 = e.pos + Vector2(0, -26.0 * k)
				var col4: Color = e.color
				var fs := int(e.size)
				var txt := str(e.text)
				var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var origin := Vector2(clampf(pos.x - tw / 2.0, 4.0, size.x - tw - 4.0), clampf(pos.y, 20.0, size.y - 6.0))
				var alpha := 1.0 if k < 0.7 else 1.0 - (k - 0.7) / 0.3
				draw_string_outline(font, origin, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, alpha * 0.9))
				draw_string(font, origin, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col4, alpha))
