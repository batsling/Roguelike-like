extends GutTest

# THE BOT'S EYES (scripts/dev/LayoutCheck.gd): each of the things it looks for,
# shown on a screen broken on purpose, and the look-alikes it must leave alone.
# Without these a check that never fires reads exactly like a game that never
# breaks.

const LC := preload("res://scripts/dev/LayoutCheck.gd")
const BOX := Rect2(0, 0, 1280, 720)

var _layer: CanvasLayer

# Under the game's own theme, as every screen is (Settings puts it on the root):
# GUT's runner wears a theme of its own, whose font has no glyph fallbacks.
var _holder: Control

func before_each() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 120
	add_child_autofree(_layer)
	_holder = Control.new()
	_holder.theme = UITheme.shared()
	_layer.add_child(_holder)

func _label(text: String, pos: Vector2, size: Vector2 = Vector2.ZERO, parent: Node = null) -> Label:
	var l := Label.new()
	l.text = text
	(parent if parent != null else _holder).add_child(l)
	l.position = pos
	if size != Vector2.ZERO:
		l.size = size
	return l

func _titles() -> Array:
	var out: Array = []
	for p in LC.scan(_layer, BOX):
		out.append(String(p["title"]))
	return out

func test_a_clean_screen_has_nothing_to_say() -> void:
	_label("Choose a Game", Vector2(20, 20))
	_label("Goals", Vector2(20, 60))
	await wait_process_frames(2)
	assert_eq(_titles(), [])

func test_text_past_the_edge_of_the_window_is_found() -> void:
	_label("A name too long for where it was put", Vector2(1200, 20))
	await wait_process_frames(2)
	assert_has(_titles(), "runs off the window")

func test_a_list_in_a_scroll_region_is_not_off_the_window() -> void:
	var scroll := ScrollContainer.new()
	_holder.add_child(scroll)
	scroll.position = Vector2(20, 20)
	scroll.size = Vector2(300, 200)
	var col := VBoxContainer.new()
	scroll.add_child(col)
	for i in 80:
		var l := Label.new()
		l.text = "Row %d" % i
		col.add_child(l)
	await wait_process_frames(2)
	assert_eq(_titles(), [], "rows past the window are what a scroll region is for")

func test_an_ancestor_off_the_window_is_reported_once_not_for_each_child() -> void:
	var panel := PanelContainer.new()
	_holder.add_child(panel)
	panel.position = Vector2(1100, 600)
	var col := VBoxContainer.new()
	panel.add_child(col)
	for i in 5:
		var l := Label.new()
		l.text = "A row that is long enough to run past the edge %d" % i
		col.add_child(l)
	await wait_process_frames(2)
	assert_eq(_titles().count("runs off the window"), 1)

func test_two_texts_on_top_of_each_other_are_found() -> void:
	_label("Health 12 / 20", Vector2(100, 100))
	_label("Gold 340", Vector2(104, 102))
	await wait_process_frames(2)
	assert_has(_titles(), "text drawn over other text")

func test_text_side_by_side_in_wide_boxes_is_not_an_overlap() -> void:
	# Two full-width rows, each with a short word at its own end: the BOXES cross,
	# the words do not.
	var a := _label("Left", Vector2(0, 100), Vector2(600, 30))
	var b := _label("Right", Vector2(0, 100), Vector2(600, 30))
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	await wait_process_frames(2)
	assert_eq(_titles(), [])

func test_a_popup_panel_hides_the_text_under_it() -> void:
	_label("Text on the page underneath", Vector2(100, 100))
	var panel := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.1, 0.1, 1.0)
	panel.add_theme_stylebox_override("panel", sb)
	_holder.add_child(panel)
	panel.position = Vector2(80, 80)
	panel.size = Vector2(400, 100)
	_label("The popup's own words", Vector2(100, 100), Vector2.ZERO, panel)
	await wait_process_frames(2)
	assert_eq(_titles(), [], "the page's text is behind the popup, not under its words")

func test_a_drop_shadow_is_not_an_overlap() -> void:
	_label("TITLE", Vector2(100, 100))
	_label("TITLE", Vector2(102, 102))
	await wait_process_frames(2)
	assert_eq(_titles(), [])

func test_faded_text_is_not_read() -> void:
	_label("Health 12 / 20", Vector2(100, 100))
	var ghost := _label("Gold 340", Vector2(104, 102))
	ghost.modulate.a = 0.0
	await wait_process_frames(2)
	assert_eq(_titles(), [])

func test_wrapping_text_in_a_column_a_few_letters_wide_is_found() -> void:
	var l := _label("Destroy a piece in your pack and gain its value", Vector2(20, 20))
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	# Sized once the theme has dressed it: a font change re-fits a label's width.
	await wait_process_frames(2)
	l.size = Vector2(20, 300)
	await wait_process_frames(1)
	assert_has(_titles(), "text squeezed into a narrow column")

func test_text_clipped_through_its_letters_is_found() -> void:
	var l := _label("The Binding of Isaac: Rebirth", Vector2(20, 20))
	l.clip_text = true
	await wait_process_frames(2)
	l.size = Vector2(60, 24)
	await wait_process_frames(1)
	assert_has(_titles(), "text cut off")

func test_lines_stopped_with_no_ellipsis_are_found() -> void:
	var l := _label("Lightning Ring — Defeat an enemy with a weapon you swung twice", Vector2(20, 20))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.max_lines_visible = 2
	await wait_process_frames(2)
	l.size = Vector2(84, 40)
	await wait_process_frames(1)
	assert_has(_titles(), "text cut off")

func test_a_name_trimmed_with_an_ellipsis_is_left_alone() -> void:
	# A tile's one clipped line, designed so (LootGrid._fit_name_row).
	var l := _label("The Binding of Isaac: Rebirth", Vector2(20, 20))
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.clip_text = true
	await wait_process_frames(2)
	l.size = Vector2(60, 24)
	await wait_process_frames(1)
	assert_eq(_titles(), [])

func test_symbols_on_symbols_are_a_picture_not_an_overlap() -> void:
	_label("★★★", Vector2(100, 100))
	_label("🎁", Vector2(104, 104))
	await wait_process_frames(2)
	assert_eq(_titles(), [])

func test_the_toast_stack_floats_over_the_page_by_design() -> void:
	_label("Health 12 / 20", Vector2(100, 100))
	var toasts := Control.new()
	toasts.set_script(load("res://scripts/ui/NotificationToasts.gd"))
	_holder.add_child(toasts)
	_label("New in the Collection: Spider", Vector2(104, 102), Vector2.ZERO, toasts)
	await wait_process_frames(2)
	assert_eq(_titles(), [])

func test_what_the_caller_skips_is_not_looked_at() -> void:
	var strip := _label("TEST BOT run 1/3", Vector2(1200, 20))
	await wait_process_frames(2)
	assert_eq(LC.scan(_layer, BOX, [strip]), [])

func test_text_that_fits_its_clip_is_not_cut() -> void:
	var l := _label("Isaac", Vector2(20, 20))
	l.clip_text = true
	l.size = Vector2(200, 24)
	await wait_process_frames(2)
	assert_eq(_titles(), [])

func test_a_character_no_font_can_draw_is_found() -> void:
	# A private-use code point: in no font the game ships, nor in any system font.
	_label("Score ", Vector2(20, 20))
	await wait_process_frames(2)
	assert_has(_titles(), "a character the font cannot draw")

func test_the_symbols_the_ui_ships_fonts_for_are_drawable() -> void:
	_label("⚔ ☠ ⚡ 🏆 ♥ ◉ 🛡 🗝", Vector2(20, 20))
	await wait_process_frames(2)
	assert_eq(_titles(), [], "the glyph fonts in fonts/ carry them")

func test_where_is_the_same_whatever_numbers_godot_gave_the_nodes() -> void:
	var a := _label("A name too long for where it was put", Vector2(1200, 20))
	await wait_process_frames(2)
	var first: String = String(LC.scan(_layer, BOX)[0]["where"])
	a.queue_free()
	await wait_process_frames(1)
	_label("A name too long for where it was put", Vector2(1200, 20))
	await wait_process_frames(2)
	assert_eq(String(LC.scan(_layer, BOX)[0]["where"]), first)

const STOCK := "Godot's stock look, not the game's"

# A screen on a CanvasLayer nobody gave the theme drew in Godot's own sans: the
# XP card did, and its font had no 🛞 (session VC, 10 Dec 2026). Settings now
# makes the game's font the one such a screen falls to, so the sans only comes
# back by an override; the check still has to see it.
func test_text_in_the_engines_own_font_is_found_once_a_screen() -> void:
	var bare := Control.new()
	_layer.add_child(bare)
	for i in 3:
		var l := _label("+120 XP", Vector2(20, 20 + i * 30), Vector2.ZERO, bare)
		l.add_theme_font_override("font", UITheme.engine_font)
	await wait_process_frames(2)
	var titles: Array = _titles()
	assert_has(titles, STOCK)
	assert_eq(titles.count(STOCK), 1, "once for the screen, not once a label")

# …and its buttons come up in the engine's grey, which the font floor does not
# reach: ConfirmPanel's Cancel did on a bare layer (session VE, 10 Dec 2026).
func test_a_button_in_godots_stock_grey_is_found() -> void:
	var bare := Control.new()
	_layer.add_child(bare)
	var b := Button.new()
	b.text = "Cancel"
	bare.add_child(b)
	b.position = Vector2(20, 20)
	await wait_process_frames(2)
	assert_has(_titles(), STOCK)

func test_a_button_under_the_game_theme_is_not() -> void:
	var b := Button.new()
	b.text = "Cancel"
	_holder.add_child(b)
	b.position = Vector2(20, 20)
	await wait_process_frames(2)
	assert_eq(_titles(), [])

# THE FLOOR ITSELF (UITheme.floor_engine_font): a label on a layer nobody dressed
# is drawn in the game's font, not Open Sans. Settings' fallback_font alone left
# it in Open Sans: the lookup stops at Godot's default theme, which has a font.
func test_a_label_on_a_bare_layer_falls_to_the_games_font() -> void:
	var bare := CanvasLayer.new()
	add_child_autofree(bare)
	var l := Label.new()
	l.text = "⚔ Choose a target"
	bare.add_child(l)
	await wait_process_frames(1)
	assert_not_null(UITheme.engine_font, "Settings recorded the engine's own font")
	assert_ne(l.get_theme_font(&"font"), UITheme.engine_font)
	assert_eq(l.get_theme_font(&"font"), UITheme.glyph_font())

# …and on the SAME layer, a full-window cover drawn later hides what was drawn
# before it: the haul's summary page lies over the haul on the haul's own layer,
# and session VD filed the haul's frame under it (10 Dec 2026).
func test_a_cover_drawn_later_on_the_same_layer_hides_what_is_under_it() -> void:
	_label("A name too long for where it was put", Vector2(1200, 20))
	var page := ColorRect.new()
	page.color = Color(0, 0, 0, 1)
	_holder.add_child(page)
	page.position = Vector2.ZERO
	page.size = Vector2(1280, 720)
	await wait_process_frames(2)
	assert_eq(_titles(), [], "under the summary, nobody sees the frame")

func test_a_cover_inside_what_runs_off_does_not_hide_it() -> void:
	var wide := Control.new()
	_holder.add_child(wide)
	wide.position = Vector2(-40, 0)
	wide.size = Vector2(1400, 720)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 1)
	wide.add_child(bg)
	bg.size = Vector2(1400, 720)
	_label("Continue", Vector2(1300, 600), Vector2.ZERO, wide)
	await wait_process_frames(2)
	assert_has(_titles(), "runs off the window")

# Under a full-window panel that is opaque, nothing can be seen, so nothing there
# is a problem: the page under the haul screen's scrim was filed as running off
# the window (session VC) while no player could see it.
func test_what_a_full_window_cover_hides_is_not_looked_at() -> void:
	var under := CanvasLayer.new()
	under.layer = 100
	_layer.add_child(under)
	var page := Control.new()
	page.theme = UITheme.shared()
	under.add_child(page)
	_label("A name too long for where it was put", Vector2(1200, 20), Vector2.ZERO, page)
	var scrim := ColorRect.new()
	scrim.color = Color(0, 0, 0, 0.92)
	_holder.add_child(scrim)
	scrim.position = Vector2.ZERO
	scrim.size = BOX.size
	await wait_process_frames(2)
	assert_does_not_have(_titles(), "runs off the window", "the scrim hides the page")
	scrim.color = Color(0, 0, 0, 0.5)
	await wait_process_frames(1)
	assert_has(_titles(), "runs off the window", "a see-through dim does not")

# A live number's colour put in a plain Label prints its markup: the shop's sold
# "Shrug it Off" read "Gain [color=#4dc76b]+2[/color] Temporary Shield" (session
# VB's screen gallery, 10 Dec 2026). The same text in a RichTextLabel is colour.
func test_markup_printed_by_a_plain_label_is_found() -> void:
	_label("Gain [color=#4dc76b]+2[/color] Temporary Shield", Vector2(20, 20))
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.text = "Gain [color=#4dc76b]+2[/color] Temporary Shield"
	_holder.add_child(r)
	r.position = Vector2(20, 200)
	r.size = Vector2(400, 30)
	await wait_process_frames(2)
	var found: Array = LC.scan(_layer, BOX).filter(
		func(p): return p["title"] == "formatting code shown as text")
	assert_eq(found.size(), 1, "the Label, and not the RichTextLabel")
