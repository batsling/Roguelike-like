class_name BadgeText
extends Control

# A ONE-LINE BADGE THAT DRAWS ITS TEXT FROM A SHARED CACHE, for the board's
# ♥ ⚔ 🛡 ☠ ▲ ▼ ▸ (BattlefieldView._stat_badge / _corner_badge).
#
# A Label shapes its own text from nothing every time one is made, and text that
# holds a symbol from the glyph subsets is the expensive kind: measured on 4 Dec
# 2026, a Label reading "♥3" cost ~1.5 ms to build against ~0.05 ms for one
# reading "3". The board builds two to four of them per body on every repaint,
# so a crowded board spent most of its repaint shaping the same few strings over
# and over. A BadgeText shapes each (text, font, size) ONCE, into a TextLine kept
# in `_lines`, and every badge reading "♥1" afterwards draws that one line.
#
# IT IS STYLED THE WAY A LABEL IS: font_size, font_color, font_outline_color,
# outline_size and the `normal` stylebox, read with Label as its type variation,
# so `add_theme_*_override` on it does what it did on the Label it replaced, and
# the theme's own Label font is the face it draws in. Two things a Label got from
# elsewhere it does itself:
#   * the Rogue rule (UITheme._on_node_added, Labels only): at FONT_SUB or more it
#     draws in Px437 at the snapped size, as a heading-sized Label would;
#   * a worn icon (Cosmetics.apply_glyph, Labels and Buttons only): the glyph is
#     swapped for room and the picture laid over it, by the same measure
#     (Cosmetics.worn_glyph). Its ⚔ counts as damage when it is marked
#     (Cosmetics.as_damage), exactly as a Label's does.
#
# `text` is the text as written, glyph and all — what a test reads, and what
# BattlefieldView.stat_row_width measured it by.

var text: String = "":
	set(v):
		if v == text:
			return
		text = v
		_changed()

var horizontal_alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT:
	set(v):
		horizontal_alignment = v
		_place_art()
		queue_redraw()

var vertical_alignment: VerticalAlignment = VERTICAL_ALIGNMENT_TOP:
	set(v):
		vertical_alignment = v
		_place_art()
		queue_redraw()

# The shaped lines, shared by every badge: "text|font|size" -> TextLine. A board
# says a few dozen different things ("♥1", "⚔2", "♥2/3", "▲"), so this stays
# small; the cap is a backstop, not a budget anything is expected to reach.
static var _lines: Dictionary = {}
const LINES_CAP := 512

# What this badge draws, worked out once per change rather than once per frame.
var _line: TextLine = null
var _art: Dictionary = {}       # Cosmetics.worn_glyph's answer, or {} when none

# THE LABEL TYPE AS ITS VARIATION, not passed to each get_theme_*: Godot reads a
# control's own overrides only when it is asked for its own type (or variation),
# so `get_theme_color("font_color", &"Label")` skipped every override set on it
# and drew a bare white badge with no pill.
func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme_type_variation = &"Label"

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_changed()
	elif what == NOTIFICATION_RESIZED:
		_place_art()

func _changed() -> void:
	_line = null
	update_minimum_size()
	queue_redraw()

# The face and size it draws in: the Rogue rule's, when a Label of this size would
# have been given it, else the Label theme's.
func draw_font() -> Font:
	if not has_theme_font_override("font") and _rogue():
		return UITheme.rogue_font()
	return get_theme_font("font")

func draw_size() -> int:
	var fs: int = get_theme_font_size("font_size")
	return UITheme.rogue_size(fs) if not has_theme_font_override("font") and _rogue() else fs

func _rogue() -> bool:
	return UITheme.rogue_headings and has_theme_font_size_override("font_size") \
		and get_theme_font_size("font_size") >= UITheme.FONT_SUB \
		and UITheme.rogue_font() != null

static func shaped(t: String, font: Font, fs: int) -> TextLine:
	var key: String = "%s|%d|%d" % [t, font.get_instance_id(), fs]
	var line: TextLine = _lines.get(key)
	if line == null:
		if _lines.size() >= LINES_CAP:
			_lines.clear()
		line = TextLine.new()
		line.add_string(t, font, fs)
		_lines[key] = line
	return line

func _ensure() -> void:
	if _line != null:
		return
	var font: Font = draw_font()
	var fs: int = draw_size()
	var shown: String = text
	_art = Cosmetics.worn_glyph(text, font, fs, self) if text != "" else {}
	if not _art.is_empty():
		var at: int = int(_art["at"])
		shown = text.substr(0, at) + String(_art["room"]) \
			+ text.substr(at + String(_art["glyph"]).length())
		_art["prefix"] = text.substr(0, at)
	_line = shaped(shown, font, fs)
	_sync_art_node()

# ONLY A STYLEBOX SET ON IT. A Label's own `normal` is the default theme's empty
# box, but asked through the Label variation the theme chain hands a bare
# Control a bordered one from further up — which drew a grey box round every ▲.
# Every badge that wants a pill (the stat badges) sets it.
func _style() -> StyleBox:
	return get_theme_stylebox("normal") if has_theme_stylebox_override("normal") else null

func _get_minimum_size() -> Vector2:
	_ensure()
	var ms: Vector2 = _line_size()
	var style: StyleBox = _style()
	if style != null:
		ms += style.get_minimum_size()
	return ms.ceil()

# A line is never shorter than the font's own height, as a Label's is not: in
# Px437 a "▲" or "♥1" is all Px437's own glyphs, and its shaped line is 16px
# where the Label stood the whole chain's 23.
func _line_size() -> Vector2:
	var s: Vector2 = _line.get_size()
	return Vector2(s.x, maxf(s.y, draw_font().get_height(draw_size())))

# Where the line's top-left lands inside the badge, by the same arithmetic a
# Label uses (whole pixels for a centred line, as Label's integer division gives).
func _text_origin() -> Vector2:
	var style: StyleBox = _style()
	var ofs: Vector2 = style.get_offset() if style != null else Vector2.ZERO
	var inner: Vector2 = size - (style.get_minimum_size() if style != null else Vector2.ZERO)
	var line: Vector2 = _line_size()
	var x: float = ofs.x
	if horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		x += floorf((inner.x - line.x) / 2.0)
	elif horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		x += inner.x - line.x
	var y: float = ofs.y
	if vertical_alignment == VERTICAL_ALIGNMENT_CENTER:
		y += floorf((inner.y - line.y) / 2.0)
	elif vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM:
		y += inner.y - line.y
	return Vector2(x, y)

# A line shorter than the font's height (set entirely in one face: Px437's own
# "♥1", or the spaces and digit left once a worn icon has taken the glyph) is
# CENTRED in that height, as a Label centres it. Drawn from the top it rode a few
# pixels high; hung from the chain's ascent, a Px437 line sat 3px low.
func _baseline_drop() -> float:
	return maxf(0.0, (draw_font().get_height(draw_size()) - _line.get_size().y) / 2.0)

func _draw() -> void:
	_ensure()
	var style: StyleBox = _style()
	if style != null:
		draw_style_box(style, Rect2(Vector2.ZERO, size))
	var at: Vector2 = _text_origin() + Vector2(0.0, _baseline_drop())
	var outline: int = get_theme_constant("outline_size")
	var outline_color: Color = get_theme_color("font_outline_color")
	if outline > 0 and outline_color.a > 0.0:
		_line.draw_outline(get_canvas_item(), at, outline, outline_color)
	_line.draw(get_canvas_item(), at, get_theme_color("font_color"))

# A Label's constant as a Label would find it. The variation reaches the game's
# own theme but not Godot's default one, which is where a Label's line_spacing
# (3) comes from.
func _label_constant(item: StringName) -> int:
	if has_theme_constant_override(item):
		return get_theme_constant(item)
	var t: Theme = UITheme.shared()
	if t != null and t.has_constant(item, &"Label"):
		return t.get_constant(item, &"Label")
	return ThemeDB.get_default_theme().get_constant(item, &"Label")

# --- a worn icon over the glyph ------------------------------------------------

func _sync_art_node() -> void:
	var holder: TextureRect = get_node_or_null(Cosmetics.GLYPH_NODE)
	if _art.is_empty():
		if holder != null:
			remove_child(holder)
			holder.queue_free()
		return
	if holder == null:
		holder = TextureRect.new()
		holder.name = Cosmetics.GLYPH_NODE
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		add_child(holder, false, Node.INTERNAL_MODE_BACK)
	var font: Font = draw_font()
	var side: float = font.get_height(draw_size()) * Cosmetics.ICON_SCALE
	UITheme.fit_art(holder, _art["texture"], side)
	_place_art()

# The picture over the room left for it, as Cosmetics._place_glyph places one.
func _place_art() -> void:
	var holder: TextureRect = get_node_or_null(Cosmetics.GLYPH_NODE)
	if holder == null or _art.is_empty() or _line == null:
		return
	var font: Font = draw_font()
	var fs: int = draw_size()
	var side: float = font.get_height(fs) * Cosmetics.ICON_SCALE
	var prefix_w: float = shaped(String(_art["prefix"]), font, fs).get_size().x \
		if String(_art["prefix"]) != "" else 0.0
	var room_w: float = shaped(String(_art["room"]), font, fs).get_size().x
	var at: Vector2 = _text_origin()
	# Down the side the way Cosmetics._place_glyph measures a Label: the line
	# counted WITH the theme's line spacing, and a top-aligned line starting at the
	# top margin — which sits the picture 1.5px lower than a plain centre would.
	var style: StyleBox = _style()
	var mt: float = style.get_margin(SIDE_TOP) if style != null else 0.0
	var mb: float = style.get_margin(SIDE_BOTTOM) if style != null else 0.0
	var inner_h: float = size.y - mt - mb
	var lh: float = _line_size().y + float(_label_constant(&"line_spacing"))
	var y0: float = mt + (inner_h - lh) * 0.5
	if vertical_alignment == VERTICAL_ALIGNMENT_TOP:
		y0 = mt
	elif vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM:
		y0 = mt + inner_h - lh
	holder.size = Vector2(side, side)
	holder.position = Vector2(at.x + prefix_w + (room_w - side) * 0.5, y0 + (lh - side) * 0.5)
