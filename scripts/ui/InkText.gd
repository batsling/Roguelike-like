extends Control

# A LINE OF TEXT CENTRED ON ITS INK (the owner, 16 Dec 2026: the Push arrow
# "properly centered in the button").
#
# A Label centres its LINE BOX, and the line box is not where the shape is: it
# holds the font's ascent and descent, so a digit stands high in it (there is a
# descender's room under it and none is used), and a symbol from a fallback font
# sits wherever that font put it on its em. On the Push button that read as the
# arrow 1.5 px low and the count 2 px high in a 33 px plate.
#
# This measures the shapes themselves — the outline of every glyph the line
# shapes to, through whichever font of the fallback chain drew it — and draws the
# text so that box sits in the middle of its own rect. Its minimum size is the
# ink and nothing else, so a container lays it out by what is actually drawn.
#
# Font, size and colour are THEME items, as a Label's are: `font`, `font_size`
# and `font_color`, looked up under `theme_type` (Label by default), and an
# override on the node wins as it always does. It is neither a Label nor a Button,
# so UITheme's rogue rule never sets it in Px437: text that should wear a button's
# face is given UITheme.rogue_font() at UITheme.rogue_size() by whoever builds it.

var text: String = "":
	set(v):
		if v == text:
			return
		text = v
		_dirty = true
		update_minimum_size()
		queue_redraw()

# Whose theme entries to read when nothing is overridden on this node.
var theme_type: StringName = &"Label":
	set(v):
		theme_type = v
		_dirty = true
		update_minimum_size()
		queue_redraw()

var _ink: Rect2 = Rect2()
var _dirty: bool = true

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_dirty = true
		update_minimum_size()
		queue_redraw()

# AN OVERRIDE FIRST, BY HAND: Godot reads a node's own overrides only when the
# lookup names no type (or the node's own class), so asking under `theme_type`
# alone would skip them and every InkText would draw in the Label default.
func _font() -> Font:
	if has_theme_font_override(&"font"):
		return get_theme_font(&"font")
	return get_theme_font(&"font", theme_type)

func _size() -> int:
	if has_theme_font_size_override(&"font_size"):
		return get_theme_font_size(&"font_size")
	return get_theme_font_size(&"font_size", theme_type)

func _colour() -> Color:
	if has_theme_color_override(&"font_color"):
		return get_theme_color(&"font_color")
	return get_theme_color(&"font_color", theme_type)

# The ink box of `text`, from the pen's start on the baseline (y grows downward,
# so a shape above the baseline has a negative top).
func ink() -> Rect2:
	if _dirty:
		_ink = measure(text, _font(), _size())
		_dirty = false
	return _ink

static func measure(s: String, font: Font, size: int) -> Rect2:
	if s.is_empty() or font == null:
		return Rect2()
	var ts := TextServerManager.get_primary_interface()
	var line := TextLine.new()
	line.add_string(s, font, size)
	var pen: float = 0.0
	var out := Rect2()
	var any: bool = false
	for g: Dictionary in ts.shaped_text_get_glyphs(line.get_rid()):
		var at := Vector2(pen, 0.0) + (g.get("offset", Vector2.ZERO) as Vector2)
		var outline: Dictionary = ts.font_get_glyph_contours(g["font_rid"], size, int(g["index"]))
		for p: Vector3 in outline.get("points", PackedVector3Array()):
			var v := at + Vector2(p.x, p.y)
			if not any:
				out = Rect2(v, Vector2.ZERO)
				any = true
			else:
				out = out.expand(v)
		pen += float(g.get("advance", 0.0))
	return out

func _get_minimum_size() -> Vector2:
	var r: Rect2 = ink()
	return Vector2(ceil(r.size.x), ceil(r.size.y))

# Where the baseline starts, in local coordinates: the point that puts the ink's
# middle on the rect's middle — on a whole SCREEN pixel, so a pixel font stays
# crisp: a container centring this can stand it on a half pixel, and rounding the
# local offset alone would keep it there.
func origin() -> Vector2:
	var r: Rect2 = ink()
	var here: Vector2 = get_global_transform().origin
	return (here + size * 0.5 - (r.position + r.size * 0.5)).round() - here

func _draw() -> void:
	if text.is_empty():
		return
	draw_string(_font(), origin(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, _size(),
		_colour())
