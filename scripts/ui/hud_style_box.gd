extends StyleBox
## Hard sci-fi HUD plate (Chen 2026-12-29): chamfered corners, faint
## scanlines and a metal sheen band, drawn procedurally so every
## button/panel shares the look with zero new art. Content margins are
## set by UiKit.box() exactly as the old StyleBoxFlat did, so text
## centering, wrapping and the 32px header safe zone are unchanged.

var bg := Color("121c30")
var border := Color("2c4363")
var cut := 8.0
var bw := 1.0

func _draw(canvas_item: RID, rect: Rect2) -> void:
	var c := minf(cut, minf(rect.size.x, rect.size.y) * 0.32)
	var x0 := rect.position.x
	var y0 := rect.position.y
	var x1 := rect.end.x
	var y1 := rect.end.y
	var pts := PackedVector2Array([
		Vector2(x0 + c, y0), Vector2(x1, y0), Vector2(x1, y1 - c),
		Vector2(x1 - c, y1), Vector2(x0, y1), Vector2(x0, y0 + c),
	])
	if bg.a > 0.003:
		RenderingServer.canvas_item_add_polygon(canvas_item, pts, PackedColorArray([bg]))
		# Metal sheen: lighter band across the top third.
		var sheen := PackedVector2Array([
			Vector2(x0 + c, y0), Vector2(x1, y0),
			Vector2(x1, y0 + rect.size.y * 0.34), Vector2(x0, y0 + rect.size.y * 0.34),
			Vector2(x0, y0 + c),
		])
		RenderingServer.canvas_item_add_polygon(canvas_item, sheen,
			PackedColorArray([Color(1, 1, 1, 0.055 * bg.a)]))
		# Scanlines, inset so they never cross the chamfers.
		var inset := c * 0.55 + 2.0
		var line_col := Color(0, 0, 0, 0.06 * bg.a)
		var y := y0 + 4.0
		while y < y1 - 2.0:
			RenderingServer.canvas_item_add_line(canvas_item,
				Vector2(x0 + inset, y), Vector2(x1 - inset, y), line_col, 1.0)
			y += 5.0
	# Border along the chamfered outline.
	for i in range(pts.size()):
		RenderingServer.canvas_item_add_line(canvas_item, pts[i],
			pts[(i + 1) % pts.size()], border, bw, true)
	# Accent tick on the top-left chamfer.
	if c >= 4.0 and bg.a > 0.003:
		RenderingServer.canvas_item_add_line(canvas_item,
			Vector2(x0 + 1.0, y0 + c), Vector2(x0 + c, y0 + 1.0),
			Color("ffa04d", 0.85), maxf(bw, 1.6), true)
