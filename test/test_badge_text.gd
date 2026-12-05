extends GutTest

# BADGETEXT (scripts/ui/BadgeText.gd): the board's ♥ ⚔ 🛡 ▲ ▼ ▸ ☠ badges draw their
# text from one shared cache of shaped lines instead of being Labels that each
# shape their own. It was swapped in for speed (a Label with a symbol cost ~1.5 ms
# to build), so what these hold is that NOTHING ELSE moved: it measures as the
# Label did at every size the board uses, reads the same overrides, wears the same
# icons — and that the board stops building symbol Labels at all.
#
# Its pixels were compared with the Label's under Xvfb when it went in (4 Dec
# 2026: 52 styles, plain and with icons worn, all identical); a headless run draws
# nothing, so these assert the layout that the pixels follow from.

const Page := preload("res://test/helpers/run_page.gd")

var _root: Control
var _saved_unlocked: Dictionary
var _saved_worn: Dictionary

func before_each() -> void:
	_saved_unlocked = Cosmetics._unlocked.duplicate()
	_saved_worn = Cosmetics._worn.duplicate()
	Cosmetics._unlocked = {}
	Cosmetics._worn = {}
	Cosmetics._rolled = {}
	_root = Control.new()
	_root.theme = UITheme.shared()
	add_child_autofree(_root)

func after_each() -> void:
	Cosmetics._unlocked = _saved_unlocked
	Cosmetics._worn = _saved_worn
	Cosmetics._rolled = {}
	Cosmetics._save()

# The two styles the board builds, applied to either kind of node.
func _stat(c: Control, text: String, fs: int) -> Control:
	c.set("text", text)
	c.add_theme_font_size_override("font_size", fs)
	c.add_theme_color_override("font_color", Color(1.0, 0.7, 0.7))
	c.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	c.add_theme_constant_override("outline_size", 2)
	var pill := UITheme.flat(Color(UITheme.WELL, 0.9), 4, 0, 1, Color.RED)
	pill.content_margin_left = 4
	pill.content_margin_right = 4
	c.add_theme_stylebox_override("normal", pill)
	_root.add_child(c)
	return c

func _corner(c: Control, text: String, fs: int) -> Control:
	c.set("text", text)
	c.add_theme_font_size_override("font_size", fs)
	c.add_theme_color_override("font_color", Color.WHITE)
	c.add_theme_constant_override("outline_size", 4)
	_root.add_child(c)
	return c

func test_it_measures_as_the_label_it_replaced_at_every_board_size() -> void:
	# FONT_SUB included: there the Rogue rule sets a Label in Px437 at 16, and a
	# line of Px437's own glyphs ("♥1") is shorter than the line a Label stands.
	for fs in [UITheme.FONT_TINY, UITheme.FONT_SMALL, UITheme.FONT_BODY,
			UITheme.FONT_LABEL, UITheme.FONT_LEAD, UITheme.FONT_SUB]:
		for t in ["♥1", "♥2/3", "⚔3×2", "🛡2"]:
			var l: Control = _stat(Label.new(), t, fs)
			var b: Control = _stat(BadgeText.new(), t, fs)
			await wait_process_frames(1)
			assert_eq(b.get_combined_minimum_size(), l.get_combined_minimum_size(),
				"%s at %d" % [t, fs])
	for t in ["▲", "▼", "▸", "×7"]:
		var l: Control = _corner(Label.new(), t, UITheme.FONT_BODY)
		var b: Control = _corner(BadgeText.new(), t, UITheme.FONT_BODY)
		await wait_process_frames(1)
		assert_eq(b.get_combined_minimum_size(), l.get_combined_minimum_size(), t)

func test_it_draws_in_the_face_a_label_would() -> void:
	var small: BadgeText = _stat(BadgeText.new(), "♥1", UITheme.FONT_BODY)
	assert_eq(small.draw_font(), UITheme.shared().get_font("font", &"Label"),
		"the theme's own Label font")
	assert_eq(small.draw_size(), UITheme.FONT_BODY)
	var big: BadgeText = _stat(BadgeText.new(), "♥1", UITheme.FONT_SUB)
	if UITheme.rogue_headings:
		assert_eq(big.draw_font(), UITheme.rogue_font(), "a heading-sized one in Rogue's font")
		assert_eq(big.draw_size(), UITheme.rogue_size(UITheme.FONT_SUB))
	else:
		pending("Rogue headings are switched off")

func test_only_a_badge_that_asks_for_a_pill_gets_one() -> void:
	var stat: BadgeText = _stat(BadgeText.new(), "♥1", UITheme.FONT_BODY)
	var corner: BadgeText = _corner(BadgeText.new(), "▲", UITheme.FONT_BODY)
	assert_not_null(stat._style(), "the stat badge draws its pill")
	assert_null(corner._style(),
		"a corner mark draws none — the theme chain offers a Control a bordered box")

func test_badges_reading_the_same_share_one_shaped_line() -> void:
	var a: BadgeText = _stat(BadgeText.new(), "♥1", UITheme.FONT_BODY)
	var b: BadgeText = _stat(BadgeText.new(), "♥1", UITheme.FONT_BODY)
	a.get_combined_minimum_size()
	b.get_combined_minimum_size()
	assert_same(a._line, b._line, "shaped once for the whole board")
	b.text = "♥2"
	b.get_combined_minimum_size()
	assert_ne(b._line, a._line, "and a new number is a new line")

# PER BODY: the badges a repaint builds once for every enemy. The hero's own
# "♥ 7/7" and the header's note are one Label a board, and stay Labels.
func test_no_body_on_the_board_wears_a_label_carrying_a_symbol() -> void:
	var ui = Page.build(self)
	Page.open_at_first_offering(ui)
	Page.pick_enemies(ui, 0)
	var first: int = int(GameLoop2.stack[0]["instance"]) if not GameLoop2.stack.is_empty() else 0
	if first > 0:
		GameLoop2.apply_status_to(first, &"marked", 1)
	ui._board.refresh()
	assert_gt(GameLoop2.stack.size(), 0, "a body stands on the board")
	var badges: int = 0
	for inst in ui._board._enemy_nodes:
		var node: Control = ui._board._enemy_nodes[inst]
		if not is_instance_valid(node) or not node.has_meta("badges"):
			continue
		var holder: Control = node.get_meta("badges")
		for l in holder.find_children("*", "Label", true, false):
			var t: String = (l as Label).text
			for g in ["♥", "⚔", "🛡", "▲", "▼", "▸", "☠"]:
				assert_false(t.contains(g), "a Label shaping %s on a body: %s" % [g, t])
		badges += holder.find_children("*", "BadgeText", true, false).size()
	assert_gt(badges, 0, "the badges are BadgeTexts")

func test_a_worn_health_icon_takes_the_heart_and_leaves_the_number() -> void:
	Cosmetics._unlocked["health/health_wildfrost"] = "game:wildfrost"
	Cosmetics.set_icon("health", "health/health_wildfrost")
	var b: BadgeText = _stat(BadgeText.new(), "♥2/3", UITheme.FONT_BODY)
	var l: Label = _stat(Label.new(), "♥2/3", UITheme.FONT_BODY)
	Cosmetics.apply_glyph(l)
	await wait_process_frames(2)
	assert_eq(b.text, "♥2/3", "the text is kept as written")
	var art: TextureRect = b.get_node_or_null(Cosmetics.GLYPH_NODE)
	assert_not_null(art, "the picture is laid over the room")
	if art == null:
		return
	assert_string_contains(String(art.get_meta(&"source")), "Health_Wildfrost")
	var label_art: TextureRect = l.get_node(Cosmetics.GLYPH_NODE)
	assert_eq(b.get_combined_minimum_size(), l.get_combined_minimum_size(),
		"as wide as the Label made room for")
	assert_eq(art.position, label_art.position, "and the picture where the Label put it")
	assert_eq(art.size, label_art.size)
	Cosmetics.set_icon("health", "")
	b.text = "♥3"
	b.get_combined_minimum_size()
	assert_null(b.get_node_or_null(Cosmetics.GLYPH_NODE), "taken off, the glyph is back")

func test_its_swords_are_swapped_only_when_they_mean_damage() -> void:
	Cosmetics._unlocked["damage/damage_wildfrost"] = "game:wildfrost"
	Cosmetics.set_icon("damage", "damage/damage_wildfrost")
	var plain: BadgeText = _corner(BadgeText.new(), "⚔3", UITheme.FONT_BODY)
	var dmg := BadgeText.new()
	Cosmetics.as_damage(dmg)
	_stat(dmg, "⚔3", UITheme.FONT_BODY)
	plain.get_combined_minimum_size()
	dmg.get_combined_minimum_size()
	assert_null(plain.get_node_or_null(Cosmetics.GLYPH_NODE), "unmarked swords stay swords")
	assert_not_null(dmg.get_node_or_null(Cosmetics.GLYPH_NODE), "a damage badge's are swapped")
