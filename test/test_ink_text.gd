extends GutTest

# InkText (scripts/ui/InkText.gd): text laid out by the shape it draws, so a
# symbol and a digit stand in the middle of a button rather than wherever their
# fonts' line boxes put them. Written for the Push button (the owner, 16 Dec 2026:
# "make sure it's properly centered in the button").

const InkText := preload("res://scripts/ui/InkText.gd")

func _ink(text: String, font: Font, size: int) -> Control:
	var t: Control = InkText.new()
	t.text = text
	t.add_theme_font_override("font", font)
	t.add_theme_font_size_override("font_size", size)
	add_child_autofree(t)
	return t

func test_it_measures_the_shape_not_the_line() -> void:
	var t := _ink("3", UITheme.rogue_font(), UITheme.ROGUE_PX)
	var r: Rect2 = t.ink()
	assert_gt(r.size.y, 0.0, "a digit has ink")
	assert_lt(r.size.y, float(UITheme.rogue_font().get_height(UITheme.ROGUE_PX)),
		"and it is shorter than the font's line, which is what a Label centres")
	assert_eq(t.get_combined_minimum_size(), Vector2(ceil(r.size.x), ceil(r.size.y)),
		"its minimum size is the ink and nothing else")

func test_the_overrides_on_the_node_are_the_ones_it_draws_with() -> void:
	# Godot only reads a node's overrides for a lookup with no type, so an InkText
	# asking under Label alone drew everything in the Label default.
	var small := _ink("➠", UITheme.glyph_font(), UITheme.FONT_BODY)
	var big := _ink("➠", UITheme.glyph_font(), UITheme.FONT_TITLE)
	assert_gt(big.ink().size.x, small.ink().size.x, "the size override is honoured")

func test_the_ink_is_drawn_in_the_middle_of_its_rect() -> void:
	var t := _ink("➠", UITheme.glyph_font(), UITheme.FONT_TITLE)
	t.position = Vector2(10, 10)
	t.size = Vector2(40, 33)
	var r: Rect2 = t.ink()
	var mid: Vector2 = t.origin() + r.position + r.size * 0.5
	assert_almost_eq(mid.x, 20.0, 0.5, "centred across, to a pixel")
	assert_almost_eq(mid.y, 16.5, 0.5, "and up and down")

func test_the_push_button_wears_the_push_icon_centred() -> void:
	var board := BattlefieldView.new()
	add_child_autofree(board)
	GameState.push = 2
	board.refresh()
	assert_eq(board._push_glyph.text, BattlefieldView.PUSH_GLYPH)
	assert_eq(board.push_btn.text, "", "the face is drawn by the InkTexts, not the button's text")
	assert_eq(board.push_face_text(), "%s 2" % BattlefieldView.PUSH_GLYPH)
	assert_eq(BattlefieldView.FROZEN_PUSH_GLYPH, BattlefieldView.PUSH_GLYPH,
		"one push icon, on the frozen body's pill too")
	GameState.push = 0
