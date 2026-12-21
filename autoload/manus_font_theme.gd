extends Node
## Bind the imported Traditional Chinese UI composites at runtime, after the editor's first import pass.
const GameFonts = preload("res://scripts/manus/game_fonts.gd")
var _regular: Font
var _theme: Theme

func _enter_tree() -> void:
	_regular = load("res://assets/fonts/noto_sans_tc_regular.tres") as Font
	assert(_regular != null, "Bundled UI font failed to import")
	# Perf (Chen 2026-12-21): prefer the glyph-subset CJK font (~0.8MB)
	# over the full 19.5MB TTC when it has been uploaded; the TTC stays
	# as fallback so ja/ko/zh_CN never lose glyphs before the upload.
	var cjk: Font = null
	if ResourceLoader.exists("res://assets/fonts/NotoSansCJK-subset.woff2"):
		cjk = load("res://assets/fonts/NotoSansCJK-subset.woff2") as Font
	if cjk == null:
		cjk = load("res://assets/fonts/NotoSansCJK-Regular.ttc") as Font
	var medium := load("res://assets/fonts/noto_sans_tc_medium.tres") as Font
	var bold := load("res://assets/fonts/noto_sans_tc_bold.tres") as Font
	for font: Font in [_regular, medium, bold]:
		if cjk != null and font != null and not font.fallbacks.has(cjk):
			font.fallbacks.append(cjk)
	_theme = GameFonts.create_theme(_regular, medium, bold)
	get_tree().node_added.connect(_bind_node)
	_bind_tree(get_tree().root)

func _bind_tree(node: Node) -> void:
	_bind_node(node)
	for child in node.get_children():
		_bind_tree(child)

func _bind_node(node: Node) -> void:
	if node is Control:
		if node.theme != null:
			if node.theme.default_font == null:
				node.theme = node.theme.duplicate()
				node.theme.default_font = _regular
		elif node.get_parent_control() == null:
			node.theme = _theme
	elif node is Label3D and node.font == null:
		GameFonts.apply_world_label(node, _regular)
