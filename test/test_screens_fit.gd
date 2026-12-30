extends GutTest

# Every screen fits the canvas it is drawn on.
#
# `test_overworld2.gd::_assert_fits` has guarded the overworld's page height for a
# long time, and it was the suite's ONLY fit guard. It is also the wrong shape to
# reuse: it adds up the page's rows, which only means anything for a page built
# the way that one is. Everything else — the menu, the compendium, the manual, the
# star chart — was unguarded, and the star chart had been laying out ELEVEN PIXELS
# wider than the canvas for as long as its legend had carried two catalog-only
# chips. The header's own ✕ Close button was a pixel off the right edge of the
# screen and nothing said so.
#
# So this asks the general question instead, of every screen, the way a player
# would notice it: is any visible Control outside the box the canvas draws?
#
# THE BOX IS NOT ALWAYS 1280 WIDE. `Settings.request_canvas_width` lets a screen
# that genuinely needs more ask for it, and the stretch draws everything a little
# smaller instead of cropping it (the overworld does this at high board tiers).
# So each screen is measured against `Settings.canvas_width` as it stands for that
# screen, not against a number written down here — a screen that asks for room is
# fitting, not overflowing.
#
# AND NOT ALWAYS 720 TALL, for the same reason: the stretch keeps the window's
# aspect, so a canvas widened to 1306 is drawn 734 tall, and one widened to 1386 is
# 779 — and every full-screen screen lays itself out in that. Measured against a
# fixed 720, the Atlas over a run whose page asked for room (a long "▶ Play <game>"
# on the left) read 14px and 59px "over", which is exactly 734 - 720 and 779 - 720:
# a fit, reported as an overflow, and only on the starts with the longest game
# names. So the box is the canvas actually drawn: the viewport's visible rect.

func _canvas() -> Vector2:
	var drawn: Vector2 = get_viewport().get_visible_rect().size
	return Vector2(maxf(float(Settings.canvas_width), drawn.x),
		maxf(float(Settings.CANVAS_BASE.y), drawn.y))

# The furthest any visible Control in `root` runs outside the canvas, as
# (past the left/right edge, past the top/bottom edge). Zero or less is a fit.
#
# ScrollContainers are skipped WITH THEIR CONTENTS: a list longer than the window
# is what one is for, and its children are legitimately outside it. The
# ScrollContainer itself is measured on the way past, so a scroll region that is
# itself off the page is still caught.
#
# A cut title letter's PICTURE is skipped too (TitleLetters): the letter's own
# line is measured (the row and its `ink`), but what hangs off a letter — the
# Repentance knife, the crab's eye stalk — is allowed past the edge, and with the
# save list open it can be.
func _overhang(c: Control) -> bool:
	return c.get_parent() != null and c.get_parent().get_parent() is TitleLetters

func _overflow(root: Node) -> Vector2:
	var box := Rect2(Vector2.ZERO, _canvas())
	var worst := Vector2(-INF, -INF)
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control:
			var c: Control = n
			if not c.is_visible_in_tree() or _overhang(c):
				continue
			if c.size != Vector2.ZERO:
				var r: Rect2 = c.get_global_rect()
				worst.x = maxf(worst.x, maxf(r.end.x - box.end.x, box.position.x - r.position.x))
				worst.y = maxf(worst.y, maxf(r.end.y - box.end.y, box.position.y - r.position.y))
			if c is ScrollContainer:
				continue
		for child in n.get_children():
			stack.append(child)
	return worst if worst.x > -INF else Vector2.ZERO

# Name the worst offender, so a failure says WHICH control ran off rather than
# only by how much.
func _worst_control(root: Node) -> String:
	var box := Rect2(Vector2.ZERO, _canvas())
	var worst_by: float = -INF
	var worst: String = "(nothing)"
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control:
			var c: Control = n
			if not c.is_visible_in_tree() or _overhang(c):
				continue
			if c.size != Vector2.ZERO:
				var r: Rect2 = c.get_global_rect()
				var by: float = maxf(maxf(r.end.x - box.end.x, box.position.x - r.position.x),
					maxf(r.end.y - box.end.y, box.position.y - r.position.y))
				if by > worst_by:
					worst_by = by
					worst = "%s (%s) at %s size %s" % [c.name, c.get_class(), r.position, r.size]
			if c is ScrollContainer:
				continue
		for child in n.get_children():
			stack.append(child)
	return worst

func _assert_fits(what: String, screen: Node) -> void:
	var over := _overflow(screen)
	assert_lte(over.x, 1.0, "%s fits the canvas across (%.0fpx over — worst: %s)" % [
		what, over.x, _worst_control(screen)])
	assert_lte(over.y, 1.0, "%s fits the canvas down (%.0fpx over — worst: %s)" % [
		what, over.y, _worst_control(screen)])

# THE HARNESS DOES NOT RUN AT THE SHIPPING CANVAS. A headless GUT run gives the
# root window 1280x1280, not the 1280x720 project.godot ships — so every screen
# here laid itself out 560px taller than the player will ever see it, and the
# first run of this file "found" 560px of overflow on all fourteen of them. The
# one real finding (the star chart, 11px across) was sitting in the middle of that
# noise.
#
# So the window is pinned to the shipping canvas for this file and put back
# afterwards. Every screen sizes itself off the viewport — `_fit_to_viewport` and
# friends read it directly — so without this the measurements describe a layout
# that does not exist.
var _saved_window: Vector2i

func before_all() -> void:
	_saved_window = get_tree().root.size
	get_tree().root.size = Settings.CANVAS_BASE

func after_all() -> void:
	get_tree().root.size = _saved_window

func after_each() -> void:
	# A screen that widened the canvas must not leave the next one on it.
	Settings.reset_canvas_width()

# …and this is what says the pinning above actually took. Without it every other
# test in the file is measuring against a window the player never sees, and they
# would all fail together in a way that looks like fourteen broken screens rather
# than one broken harness — which is exactly what happened the first time.
func test_the_harness_runs_at_the_canvas_the_game_ships() -> void:
	var vp: Vector2 = get_tree().root.get_visible_rect().size
	assert_eq(vp, Vector2(float(Settings.CANVAS_BASE.x), float(Settings.CANVAS_BASE.y)),
		"the test viewport is the shipping canvas, so these measurements mean something")

# --- the menu and what it raises -------------------------------------------

func test_the_main_menu_fits() -> void:
	var menu = load("res://scenes/menu/MainMenu.tscn").instantiate()
	add_child_autofree(menu)
	await wait_frames(6)
	_assert_fits("the main menu", menu)

# A PLAYER WITH SAVES has a Continue button the first launch does not, and the
# list it opens sits in the middle of the column. Both used to push Settings and
# the list's own rows off the bottom of the canvas (the owner, 1440p, 24 Oct).
func test_the_main_menu_fits_with_saves_and_the_list_open() -> void:
	var menu = load("res://scenes/menu/MainMenu.tscn").instantiate()
	add_child_autofree(menu)
	await wait_frames(2)
	(menu.get_node("%ContinueBtn") as Control).visible = true
	_assert_fits("the main menu with Continue", menu)
	menu._show_save_list(true)
	var list: Control = menu.get_node("%SaveList")
	for i in 8:
		list.add_child(menu._save_row({"name": "Save %d" % i, "hp": 10, "max_hp": 20,
			"games_beaten": 3}))
	menu._fit_save_list()
	await wait_frames(6)
	_assert_fits("the main menu with eight saves listed", menu)

func test_the_character_picker_fits() -> void:
	var menu = load("res://scenes/menu/MainMenu.tscn").instantiate()
	add_child_autofree(menu)
	await wait_frames(4)
	var picker: Control = CharacterPicker.open(menu)
	await wait_frames(6)
	_assert_fits("the character picker", picker)

func test_the_custom_run_screen_fits() -> void:
	var menu = load("res://scenes/menu/MainMenu.tscn").instantiate()
	add_child_autofree(menu)
	await wait_frames(4)
	var screen = CustomRunScreen.open(menu)
	await wait_frames(6)
	_assert_fits("the custom run screen", screen)

func test_the_tier_list_screen_fits() -> void:
	var screen = load("res://scripts/ui/TierListScreen.gd").new()
	add_child_autofree(screen)
	await wait_frames(6)
	_assert_fits("the tier list", screen)

func test_the_run_history_screen_fits() -> void:
	var screen = load("res://scripts/ui/RunHistoryScreen.gd").new()
	add_child_autofree(screen)
	await wait_frames(6)
	_assert_fits("the run history", screen)

func test_the_settings_modal_fits() -> void:
	var screen = load("res://scripts/ui/SettingsModal.gd").new()
	add_child_autofree(screen)
	await wait_frames(6)
	_assert_fits("the settings modal", screen)

# --- the opening screen of a run --------------------------------------------
#
# THIS IS THE ONE THE SUITE COULD NOT SEE. The choice of road used to be
# `Phase.START_SELECT` drawn into the overworld's own left column, and that page
# lives inside a ScrollContainer — which `_overflow` skips with its contents,
# because a list longer than the window is what one is FOR. So the general guard
# here could not measure it, and the overworld's own row-sum guard
# (`test_overworld2.gd::_assert_fits`) never ran on that phase: every call it
# makes happens after `choose_start`. Between the two of them the first screen of
# every run went unmeasured, and it overflowed a 720p window by 17-45px depending
# on how the run's names happened to wrap — a scrollbar and a half-sliced line, on
# the opening screen, every time.
#
# It is `StartPicker` now, its own screen and not inside anyone's scroll region,
# so the ordinary measurement reaches it.

func _run_at_the_start_screen() -> Node:
	var ow = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(ow)
	await wait_frames(8)
	return ow

func test_the_start_screen_fits() -> void:
	var ow = await _run_at_the_start_screen()
	if ow._start_picker == null:
		pending("no start options rolled — an empty or heavily filtered catalog")
		return
	await wait_frames(8)
	_assert_fits("the start screen", ow._start_picker)

# The screen's height rides on content the run ROLLS: two game names that wrap
# differently, a goal sentence per road that can be a clause or three lines. One
# measurement of one seed says very little, so this re-rolls the run and measures
# again — the same reason `test_overworld2` re-measures the page with a shop and
# with machines on it rather than trusting the empty case.
func test_the_start_screen_fits_whatever_the_run_rolls() -> void:
	var ow = await _run_at_the_start_screen()
	for i in range(6):
		ow.start_run()
		await wait_frames(6)
		if ow._start_picker == null:
			continue
		_assert_fits("the start screen on roll %d" % i, ow._start_picker)

# And the two things a road opens, which are full-screen in their own right.
func test_what_the_start_screen_opens_fits() -> void:
	var ow = await _run_at_the_start_screen()
	if ow._start_picker == null:
		pending("no start options rolled — an empty or heavily filtered catalog")
		return
	var ladder = ow.preview_map(ow._start_options[0]["game"].id)
	await wait_frames(8)
	assert_not_null(ladder, "a road opens its optimal path")
	if ladder != null:
		_assert_fits("the optimal path over the start screen", ladder)
	var card = ow.open_start_choice(0)
	await wait_frames(8)
	assert_not_null(card, "and its own card")
	if card != null:
		_assert_fits("a road's card over the start screen", card)
		card._close()

# --- the compendium, every tab ---------------------------------------------

func test_every_collection_tab_fits() -> void:
	var col := Collection.new()
	add_child_autofree(col)
	await wait_frames(6)
	for tab_name in ["GAMES", "ITEMS", "CHARACTERS", "ENEMIES", "BOSSES",
			"LOOT", "EVENTS", "OBJECTS"]:
		col._set_tab(Collection.Tab[tab_name])
		await wait_frames(4)
		_assert_fits("the Collection's %s tab" % tab_name.capitalize(), col)

# AND EVERY SUB-TAB OF THE LOOT TAB, not just the one it opens on. The tab loop
# above measured Loot on `LOOT_SCROLLS` and nothing else, which is exactly where
# the bug hid: each sub-tab writes its own one-line note into the sub-tab row, the
# note did not wrap, and a Label that does not wrap reports the whole line as its
# MINIMUM width. Four of the five notes are half as long again as the scrolls one,
# so picking Pills, Potions, Cards or Wands pushed the compendium's minimum width
# past the canvas — and a PanelContainer that cannot fit grows instead of
# shrinking, so the whole modal widened and took its ✕ Close button off the right
# edge of the screen with it.
func test_every_loot_sub_tab_fits() -> void:
	var col := Collection.new()
	add_child_autofree(col)
	await wait_frames(6)
	col._set_tab(Collection.Tab.LOOT)
	await wait_frames(4)
	for sub in [Collection.LOOT_SCROLLS, Collection.LOOT_PILLS, Collection.LOOT_POTIONS,
			Collection.LOOT_CARDS, Collection.LOOT_WANDS]:
		col._loot_sub = sub
		col._refresh()
		await wait_frames(4)
		_assert_fits("the Collection's Loot/%s sub-tab" % sub, col)

# THE BUTTON YOU LEAVE BY IS THE ONE THAT MUST NOT MOVE. `_assert_fits` measures
# the worst control on the screen, which says a sub-tab overflowed but not that the
# way out went with it — and "the close button is off the screen" is the whole
# symptom a player reports. So this names it: on every sub-tab, the header's ✕
# Close is wholly inside the canvas and still where the scrolls tab had it.
func test_the_close_button_stays_put_across_the_loot_sub_tabs() -> void:
	var col := Collection.new()
	add_child_autofree(col)
	await wait_frames(6)
	col._set_tab(Collection.Tab.LOOT)
	await wait_frames(4)
	var canvas := _canvas()
	var home: Rect2 = _close_button(col).get_global_rect()
	for sub in [Collection.LOOT_PILLS, Collection.LOOT_POTIONS, Collection.LOOT_CARDS,
			Collection.LOOT_WANDS]:
		col._loot_sub = sub
		col._refresh()
		await wait_frames(4)
		var r: Rect2 = _close_button(col).get_global_rect()
		assert_lte(r.end.x, canvas.x + 1.0,
			"✕ Close is still on screen on the %s sub-tab (right edge at %.0f of %.0f)"
				% [sub, r.end.x, canvas.x])
		assert_almost_eq(r.position, home.position, Vector2(1.0, 1.0),
			"and has not moved from where the scrolls tab had it (%s)" % sub)

# The compendium's header button, found by its text rather than by a path — the
# shell is built in code and the header is three levels down from the panel.
func _close_button(root: Node) -> Button:
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and String((n as Button).text).ends_with("Close"):
			return n
		for child in n.get_children():
			stack.append(child)
	return null

# --- the star chart ---------------------------------------------------------
#
# THIS IS THE ONE THAT WAS BROKEN. The catalog view draws two chips the run view
# does not (⚔ Beaten, 👑 Amulet won), and the legend was a plain HBoxContainer
# whose minimum width is the sum of its children — so the key set the whole page's
# width and the page went to 1291. Both views are checked, because it was the
# difference between them that hid it: opened from a run the same screen measured
# exactly 1280 and fitted.

func test_the_map_fits_opened_from_the_menu() -> void:
	if MapView.load_drawn_map() == null:
		pending("no drawn map in this checkout — run tools/bake_drawio_map.py")
		return
	var atlas := MapView.open(self)
	await wait_frames(8)
	_assert_fits("the map from Extras", atlas)
	atlas.free()

func test_the_atlas_fits_when_a_run_opens_it() -> void:
	if MapView.load_drawn_map() == null:
		pending("no drawn map in this checkout — run tools/bake_drawio_map.py")
		return
	var ow = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(ow)
	await wait_frames(6)
	ow.choose_start(0)
	await wait_frames(6)
	var atlas := MapView.open(ow)
	await wait_frames(8)
	_assert_fits("the Atlas over a run", atlas)
	atlas.free()

# …and on a canvas the run's page widened. A start whose game has a long name
# ("▶ Play Shiren the Wanderer 2: Shiren's Castle and the Oni Invasion") asks for
# 1386px, which the stretch draws 779 tall; the Atlas over it fills that, and is
# measured against it (`_canvas`). This is the case CI met by chance on 29 Nov 2026.
func test_the_atlas_fits_a_canvas_the_page_widened() -> void:
	if MapView.load_drawn_map() == null:
		pending("no drawn map in this checkout — run tools/bake_drawio_map.py")
		return
	var ow = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(ow)
	await wait_frames(6)
	ow.choose_start(0)
	await wait_frames(6)
	Settings.request_canvas_width(1386)
	await wait_frames(4)
	assert_gt(get_viewport().get_visible_rect().size.y, float(Settings.CANVAS_BASE.y),
		"a wider canvas is drawn taller as well")
	var atlas := MapView.open(ow)
	await wait_frames(8)
	_assert_fits("the Atlas over a widened run", atlas)
	atlas.free()

# The legend is the other row that can grow with what is on the sky — it gains a
# chip per run mark — so it gets the same guarantee before it becomes the next one.
func test_the_atlas_legend_wraps_rather_than_widening_the_page() -> void:
	if MapView.load_drawn_map() == null:
		pending("no drawn map in this checkout — run tools/bake_drawio_map.py")
		return
	var atlas := MapView.open(self)
	await wait_frames(8)
	var row: Control = atlas._legend_bar.get_child(0)
	assert_true(row is HFlowContainer,
		"the legend is a flow, so a long key costs a second line and not the page's width")
	assert_lte(row.get_combined_minimum_size().x, float(Settings.CANVAS_BASE.x),
		"and its minimum width is inside the canvas")
	atlas.free()

# --- the detail pane earns its width ----------------------------------------
#
# Both the Collection and the tier list used to mount their detail pane OPEN and
# EMPTY, holding a third of the widest screen in the game for a label reading
# "Select an entry to view details" — against a click that had not happened yet.
# On the Games tab that is the difference between five columns and eight while
# you scan 865 covers, which is the tab's whole job.

func test_the_collection_opens_with_its_detail_pane_closed() -> void:
	var col := Collection.new()
	add_child_autofree(col)
	await wait_frames(6)
	assert_not_null(col._detail_panel, "the pane exists")
	assert_false(col._detail_panel.visible, "and it is not on screen with nothing in it")
	_assert_fits("the Collection with no entry open", col)

# AN ENTRY OPENS IN A POPUP OVER THE GRID, and the grid does not move. It used to
# be a side pane the grid gave two columns up for, which reflowed every cover
# under the mouse on every click.
func test_opening_an_entry_pops_it_up_without_moving_the_grid() -> void:
	var col := Collection.new()
	add_child_autofree(col)
	await wait_frames(6)
	var games: Array = Data.all_games()
	if games.is_empty():
		pending("no games in this checkout")
		return
	var width: float = col._grid.size.x
	col._select(0)
	await wait_frames(6)
	assert_true(col._detail_panel.visible, "picking an entry opens the popup")
	assert_true(col._detail_overlay.visible, "…over the grid")
	assert_almost_eq(col._grid.size.x, width, 1.0, "and the grid keeps every column")
	_assert_fits("the Collection with an entry open", col)
	_assert_fits("the entry popup", col._detail_panel)
	col._close_detail()
	await wait_frames(6)
	assert_false(col._detail_panel.visible, "closing it puts the popup away")
	assert_almost_eq(col._grid.size.x, width, 1.0, "and the grid never moved")

func test_the_tier_list_opens_with_its_detail_pane_closed() -> void:
	var screen := TierListScreen.new()
	add_child_autofree(screen)
	await wait_frames(6)
	assert_not_null(screen._detail_panel, "the pane exists")
	assert_false(screen._detail_panel.visible,
		"and an unrated board is six empty lanes, not six empty lanes and an empty pane")
	_assert_fits("the tier list with no game open", screen)

# AN EMPTY TIER IS A SHORT LANE (the owner, 11 Dec 2026). Every row kept a whole
# tile line, so two games on the board were seven full-height rows, and fitting
# them to 720p drew the two covers at 56%. Empty rows are short lanes now and the
# covers come out at 90%.
func test_a_two_game_tier_list_draws_its_covers_near_full_size() -> void:
	TierList._reset_defaults()
	var games: Array = Data.all_games()
	TierList.ensure_present(games[0].id)
	TierList.place(games[0].id, 0)
	TierList.ensure_present(games[1].id)
	var screen := TierListScreen.new()
	add_child_autofree(screen)
	await wait_frames(6)
	screen._refresh()
	await wait_frames(3)
	assert_gte(screen._scale, 0.85, "two games are drawn near full size, not at 56%%: %.2f" % screen._scale)
	var rows: Array = screen._rows_box.get_children()
	var full: float = (rows[0] as Control).size.y
	var empty: float = (rows[1] as Control).size.y
	assert_lt(empty, full * 0.7, "an empty tier is a short lane: %.0f beside %.0f" % [empty, full])
	assert_lte(empty, screen._empty_row_h(screen._scale) + 0.5,
		"and no taller than the fit counted it")
	assert_lte(screen._rows_box.size.y, screen._scroll.size.y + 1.0, "the board still fits its space")
	_assert_fits("the tier list with two games", screen)
	TierList._reset_defaults()

# THE XP CARD FOLLOWS THE CANVAS (10 Dec 2026). It slides up into the bottom-right
# corner, and the canvas can change size while it is up: a game with a long name
# widens the page, and when the game ends the page gives the width back. The card
# was placed once, for the canvas it opened on, and the test bot (LayoutCheck)
# found it left 90 px past the right edge and 43 past the bottom of a 1280x720
# window, where a 1386x779 one had put it.
func test_the_xp_card_stays_in_the_corner_when_the_canvas_changes_under_it() -> void:
	var layer := CanvasLayer.new()
	add_child_autofree(layer)
	var game: GameData = Data.all_games()[0]
	var pop: Control = load("res://scripts/redesign2/XpPopup.gd").open(self, layer, game, 0, 40,
		null, 0, 0)
	Settings.request_canvas_width(1386)
	await wait_process_frames(2)
	await wait_seconds(0.5)     # slid up (XpPopup.SLIDE), and holding for seconds yet
	var box: Rect2 = get_viewport().get_visible_rect()
	# …and in the game's font: a CanvasLayer passes no theme down, and the card
	# was drawn in Godot's own sans until it was dressed (session VC).
	var engine_font: Font = UITheme.engine_font
	for l in pop.find_children("*", "Label", true, false):
		assert_ne((l as Label).get_theme_font("font"), engine_font,
			"\"%s\" is in the game's font" % (l as Label).text)
	assert_gt(box.size.x, 1300.0, "the canvas widened, as a long game name widens it")
	assert_true(box.encloses(pop._card.get_global_rect()),
		"in the corner of the wide canvas: %s in %s" % [pop._card.get_global_rect(), box])
	Settings.reset_canvas_width()
	await wait_process_frames(2)
	box = get_viewport().get_visible_rect()
	assert_eq(box.size, Vector2(1280, 720), "and the width given back")
	assert_true(box.encloses(pop._card.get_global_rect()),
		"still in the corner once the game gives the width back: %s in %s" % [
			pop._card.get_global_rect(), box])
	pop.queue_free()

# THE HAUL FOLLOWS THE CANVAS TOO (10 Dec 2026). Its payout may grow as wide as
# the frame leaves it (PostCombatScreen._payout_budget), and that budget was
# worked out once, off the canvas the screen opened on. The page behind it
# repopulates while it is up, a narrower offering gives the widened canvas back,
# and the haul kept the old budget: the test bot (session VE) found its frame
# 1319px wide in a 1280 window, the pack and the way out past the right edge.
# THE OFFERING'S TITLE IS NEVER SQUEEZED BY ITS BUTTON (10 Dec 2026). A pad as
# wide as Optimal Path stood on its left to centre it, so on a page whose board
# left the column at its minimum the pad and the button had the whole line and the
# bot photographed "Choose a Game" 1px wide, a letter a line (session VF). The
# line is stood at a narrow and a wide width here, off the page.
func test_the_offerings_title_keeps_its_words_beside_its_button() -> void:
	var ow = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(ow)
	await wait_frames(6)
	ow.choose_start(0)
	await wait_frames(6)
	var title: Label = ow._select_head
	var line: Control = title.get_parent()
	while not line.find_children("*", "Button", true, false).size() > 0:
		line = line.get_parent()
	var btn: Control = line.find_children("*", "Button", true, false)[0]
	var host := VBoxContainer.new()
	UITheme.dress(host)
	add_child_autofree(host)
	line.get_parent().remove_child(line)
	host.add_child(line)
	var font: Font = title.get_theme_font("font")
	var fs: int = title.get_theme_font_size("font_size")
	var word: float = 0.0
	for w in title.text.split(" ", false):
		word = maxf(word, font.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	var whole: float = font.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	for width in [1.0, 600.0]:
		host.size = Vector2(width, 0)
		await wait_frames(4)
		var room: float = title.size.x
		assert_gte(room, word - 0.5,
			"at %dpx the title has its longest word's room: %.0f of %.0f" % [width, room, word])
		# The text is centred on the label; where it ends must be clear of the button.
		var shown: float = minf(whole, room)
		var text_end: float = title.global_position.x + (room + shown) * 0.5
		assert_lte(text_end, btn.global_position.x + 0.5,
			"at %dpx the title ends before the button: %.0f vs %.0f" % [width, text_end, btn.global_position.x])
	# And with room, it is centred on the whole line, not on what the button leaves.
	assert_almost_eq(title.global_position.x + title.size.x * 0.5,
		line.global_position.x + line.size.x * 0.5, 1.0, "centred on the panel when there is room")

# A BOARD THE WIDEST CANVAS CANNOT HOLD GIVES UP THE DIFFERENCE (10 Dec 2026).
# Every relic that grows the ground adds a column and copies stack: the test bot
# (session VH) carried 23 Mine-R Constructions, a board of ~37 columns, and the
# page ran off the right of a canvas already at its widest. The board's cells go
# under CELL_MIN then, and only then; the cap lifts when the board shrinks back.
func test_a_board_wider_than_the_widest_canvas_shrinks_to_fit_it() -> void:
	var ow = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(ow)
	await wait_frames(6)
	ow.choose_start(0)
	await wait_frames(6)
	var mine: ItemData = Data.get_item2(&"mine_r_construction")
	for i in 30:
		GameState.add_item(mine)
	ow._refresh()
	await wait_frames(12)
	var page: Control = ow._scroll.get_child(0)
	assert_lte(page.get_combined_minimum_size().x + 32.0, float(Settings.CANVAS_MAX_WIDTH) + 1.0,
		"a %d-column board fits the widest canvas" % GameLoop2.grid_cols())
	assert_lt(ow._board.cell_edge(), BattlefieldView.CELL_MIN, "by drawing its cells smaller")
	assert_gte(ow._board.cell_edge(), BattlefieldView.CELL_FLOOR, "though never under the floor")
	for it in GameState.inventory.duplicate():
		if it is ItemData and (it as ItemData).id == mine.id:
			GameState.remove_item(it)
	ow._refresh()
	await wait_frames(12)
	assert_eq(BattlefieldView.width_cap(), -1, "and the cap is lifted once the board shrinks back")
	assert_gte(ow._board.cell_edge(), BattlefieldView.CELL_MIN, "at the usual cell again")
	BattlefieldView.set_width_cap(-1)

# THE HEADER FITS THE WIDEST CANVAS (10 Dec 2026). Its stat chips grow with their
# numbers, and the road strip clips what it draws but still asked for every
# cover's width, so the test bot's session VG (level 106, 1418/1478 Health, 227
# Shields, twelve stops) had a header 1,859px wide on a canvas that stops at
# 1,760 and the Menu button off the right edge. The strip drops its oldest stops
# until the header fits, and takes them back when there is room again.
func test_the_header_drops_road_stops_rather_than_its_menu() -> void:
	var ow = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(ow)
	await wait_frames(6)
	ow.choose_start(0)
	await wait_frames(6)
	var was := {"path": GameState.path_taken.duplicate(), "beaten": GameState.path_beaten.duplicate(),
		"hp": GameState.hp, "max_hp": GameState.max_hp, "gold": GameState.gold,
		"shields": GameState.bonus_shields, "level": GameState.player_level}
	var road: Array[StringName] = []
	var beaten: Array[bool] = []
	for g in Data.all_games().slice(0, 14):
		road.append(g.id)
		beaten.append(true)
	road.append(GameState.current_game_id)
	beaten.append(false)
	GameState.path_taken = road
	GameState.path_beaten = beaten
	GameState.max_hp = 99999999999
	GameState.hp = 99999999999
	GameState.gold = 999999999
	GameState.bonus_shields = 99999999999
	GameState.player_level = 999999
	ow._refresh()
	await wait_frames(12)
	var header: Control = ow._header_bar
	assert_lte(header.get_combined_minimum_size().x + 32.0, float(Settings.CANVAS_MAX_WIDTH) + 1.0,
		"the header fits the widest canvas")
	var stops: int = ow.route_strip_stops().size()
	assert_lt(stops, ow.STRIP_MAX_STOPS, "by showing fewer stops (%d)" % stops)
	assert_gte(stops, 1, "though never none")
	GameState.max_hp = int(was["max_hp"])
	GameState.hp = int(was["hp"])
	GameState.gold = int(was["gold"])
	GameState.bonus_shields = int(was["shields"])
	GameState.player_level = int(was["level"])
	ow._refresh()
	await wait_frames(30)
	assert_eq(ow.route_strip_stops().size(), ow.STRIP_MAX_STOPS, "and back to them all with the room back")
	GameState.path_taken.assign(was["path"])
	GameState.path_beaten.assign(was["beaten"])

func test_the_haul_narrows_with_the_canvas_under_it() -> void:
	var ow = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(ow)
	await wait_frames(6)
	ow.choose_start(0)
	await wait_frames(6)
	GameState.loot_items.clear()
	GameState.pack_bags.clear()
	for id in [&"holdall", &"leather_bag", &"potion_belt", &"fanny_pack"]:
		GameState.add_bag_loot(id)
	# "Known this run" open under the offer, as it stays once a player opens it:
	# held to three cells it widened the payout past its budget by 40px (the
	# suite found it, in a shard where an earlier test had left it open).
	var fold_was: bool = LootDiscoveries.open
	LootDiscoveries.open = true
	Settings.request_canvas_width(1386)
	await wait_frames(4)
	var screen := PostCombatScreen.open(ow,
		{"game": Data.all_games()[0], "beaten": true, "escaped": false,
			"amulet": false, "res": {}},
		[{"loot": {"type": "scroll", "id": &"scroll_of_fire"}}], false)
	await wait_frames(8)
	if screen.summary() != null:
		screen.summary().queue_free()
	Settings.reset_canvas_width()
	await wait_frames(8)
	assert_eq(get_viewport().get_visible_rect().size, Vector2(1280, 720), "the width given back")
	_assert_fits("the haul once the canvas narrowed under it", screen)
	screen.queue_free()
	GameState.pack_bags.clear()
	LootDiscoveries.open = fold_was

# THE HAUL'S LEFT COLUMN SCROLLS (10 Dec 2026). A game before a boss puts the
# BOSS INCOMING notice over the inventory, and the column then outgrew the frame:
# the test bot (session VD, replayed) photographed it 887px tall in a 720 window,
# with the Resources, the curses and the way out below the bottom edge.
# EVERY CHARACTER FITS THE HAUL'S COLUMN (10 Dec 2026). The name sat on one line
# beside the portrait, so the longest on the roster widened the 220px column by
# 28px and the haul's frame by as much: only a run as that character showed it.
func test_every_character_fits_the_hauls_character_column() -> void:
	var host := Control.new()
	UITheme.dress(host)
	add_child_autofree(host)
	var inv = load("res://scripts/redesign2/FullInventory.gd").new()
	var was: StringName = GameState.character_id
	var over: Array = []
	for ch in Data.all_characters2():
		GameState.character_id = ch.id
		var col: Control = inv._character_column(PostCombatScreen.INV_CHAR_W)
		host.add_child(col)
		await wait_process_frames(1)
		var w: float = col.get_combined_minimum_size().x
		if w > PostCombatScreen.INV_CHAR_W + 0.5:
			over.append("%s %dpx" % [ch.display_name, int(w)])
		col.free()
	GameState.character_id = was
	inv.free()
	assert_eq(over, [], "every character's column is %dpx at most" % int(PostCombatScreen.INV_CHAR_W))

func test_the_haul_fits_with_a_boss_on_the_way() -> void:
	var ow = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(ow)
	await wait_frames(6)
	ow.choose_start(0)
	await wait_frames(6)
	for item in Data.all_items2().slice(0, 6):
		GameState.add_item(item)
	var screen := PostCombatScreen.open(ow,
		{"game": Data.all_games()[0], "beaten": true, "escaped": false,
			"amulet": false, "res": {}},
		[{"loot": {"type": "scroll", "id": &"scroll_of_fire"}}], false, &"", "Medium")
	await wait_frames(8)
	if screen.summary() != null:
		screen.summary().proceed()
	await wait_frames(8)
	_assert_fits("the haul with a boss on the way", screen)
	var exit_btn: Control = screen._exit_btn
	assert_true(get_viewport().get_visible_rect().encloses(exit_btn.get_global_rect()),
		"and its way out on the screen: %s" % exit_btn.get_global_rect())
	screen.queue_free()
	GameState.inventory.clear()

# THE DROP MODAL IS FITTED TO WHAT IT HOLDS ONCE THAT IS LAID OUT (10 Dec 2026).
# It measured its body once, while building, when a wrapping label has no width
# and reports a line per word: the curse modal the test bot photographed kept a
# 533px body for 434px of content, a band of nothing above its bin, and ended
# 6px below a 720p window. It also allowed a fixed 92px for what sits outside the
# scroll, and a curse pins a bin over its button.
func test_the_curse_modal_is_fitted_to_its_contents_and_inside_the_window() -> void:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child_autofree(host)
	GameState.loot_items.clear()
	var curse: Dictionary = GameState.curse_entry(Data.all_curse_cards()[0].id)
	var drop: LootDropModal = LootDropModal.open_curse(host, curse)
	await wait_process_frames(6)
	var box: Rect2 = get_viewport().get_visible_rect()
	assert_true(box.encloses(drop._panel.get_global_rect()),
		"the panel is inside the window: %s in %s" % [drop._panel.get_global_rect(), box])
	var content: float = (drop._body_scroll.get_child(0) as Control).get_combined_minimum_size().y
	assert_almost_eq(drop._body_scroll.size.y, content, 1.0,
		"the body is as tall as what it holds, with no band of nothing under it")
	drop.queue_free()
	await wait_process_frames(2)

# THE RATING WINDOW SITS BELOW THE RUN'S HEADER (10 Dec 2026). It was 668px tall
# and centred on the whole window, so on a 720 one it started at 26px, under the
# ~62px header that is drawn over every gameplay window: no top edge, its title
# pressed against the bar. It is centred in the room under the header now
# (ModalScaffold.free_rect), giving up notes space and then cover to fit.
func test_the_rating_window_sits_below_the_runs_header() -> void:
	var game: GameData = null
	for g in Data.all_games():
		if (g as GameData).cover_path != "":
			game = g
			break
	assert_not_null(game, "a game with a cover")
	if game == null:
		return
	var box: Rect2 = get_viewport().get_visible_rect()
	for top in [0.0, 62.0]:
		ModalScaffold.reserved_top = top
		var layer := CanvasLayer.new()
		add_child_autofree(layer)
		var modal = load("res://scripts/ui/RateGameModal.gd").new()
		modal.setup(game.id, game)
		layer.add_child(modal)
		await wait_process_frames(3)
		var at: Rect2 = modal._panel.get_global_rect()
		assert_gte(at.position.y, top, "with %dpx reserved, the panel starts below it: %s" % [top, at])
		assert_true(box.encloses(at), "and it is inside the window: %s in %s" % [at, box])
		assert_gte(at.size.y, modal._panel.get_combined_minimum_size().y - 0.5,
			"nothing in it is squeezed past its minimum")
		if top == 0.0:
			assert_eq(at.size.y, modal.PANEL_SIZE.y, "with nothing reserved, its full height")
		layer.queue_free()
		await wait_process_frames(1)
	ModalScaffold.reserved_top = 0.0

# AN EVENT CARRYING A TABLE STANDS UNDER THE RUN'S HEADER WITH ITS WAY OUT IN VIEW
# (10 Dec 2026). A Note For Yourself, after Take and Give, is prose, a result line,
# the card on a table and "Onward (leaving 1 behind)". The test bot's picture had
# it 654px tall in the 657 under the header — touching the header and the window's
# bottom edge — with Onward half under the fold. The panel is sized against the
# room under the header now, the table gives way first, and past the table's floor
# the buttons are pinned under the scroll. The third text is longer than any event
# has, to be sure of reaching the pin.
func _note_epilogue(extra: String) -> EventModal2:
	var ev: EventData2 = Data.get_event2(&"a_note_for_yourself")
	var modal: EventModal2 = EventModal2.open(add_child_autofree(Control.new()), ev)
	modal._last_result = "You spot a loose brick within a pillar that catches your eye. " \
		+ "You find a folded note and a card inside. It reads, \"The Heart awaits\" " \
		+ "This is your handwriting." + extra
	modal._last_text = "+Poisoned Stab, store 1 Card, Took Iron Wave from the note, " \
		+ "left Poisoned Stab for next time"
	modal.add_loot([{"type": "card", "id": &"iron_wave", "rarity": "Common",
		"roll": 0, "roll_known": true}])
	modal._show_epilogue()
	return modal

func test_an_event_with_a_table_keeps_its_way_out_in_view() -> void:
	assert_not_null(Data.get_event2(&"a_note_for_yourself"), "regenerate the events")
	if Data.get_event2(&"a_note_for_yourself") == null:
		return
	GameState.reset_run()
	ModalScaffold.reserved_top = 62.0
	var longer: String = " The brick is loose enough to pull out with two fingers, and " \
		+ "behind it there is room for one more card, which is what the note asks you to leave."
	for extra in ["", longer, longer + longer + longer]:
		var modal: EventModal2 = _note_epilogue(extra)
		await wait_process_frames(12)
		var panel: Rect2 = modal._panel.get_global_rect()
		var free: Rect2 = ModalScaffold.free_rect(modal)
		assert_true(free.encloses(panel), "the panel is in the room under the header: %s in %s" % [panel, free])
		# Half a gap at least: the bot's panel had 1.5px at the bottom and 1.5 at the top.
		assert_gt(panel.position.y, free.position.y + UITheme.GAP * 0.5, "clear of the header")
		assert_lt(panel.end.y, free.end.y - UITheme.GAP * 0.5, "clear of the window's bottom edge")
		var exit: Rect2 = modal._exit_button.get_global_rect()
		assert_true(panel.encloses(exit), "Onward is on the panel: %s" % exit)
		var pinned: bool = modal._choice_box.get_parent() == modal._footer
		if not pinned:
			assert_true(modal._scroll.get_global_rect().encloses(exit),
				"and in the scroll's view, not under its fold: %s in %s" % [exit, modal._scroll.get_global_rect()])
		if extra.length() > longer.length():
			assert_true(pinned, "prose no event has pins the buttons under the scroll")
			assert_true(modal._exit_button.has_focus(), "and Onward keeps the focus it was given")
		modal.dismiss()
		await wait_process_frames(1)
	ModalScaffold.reserved_top = 0.0
	GameState.reset_run()

# …and the event's Hide button is on the TITLE'S line, not on a row of its own
# above it: that row was ~45px of nothing on a panel that runs out of height.
func test_an_events_hide_button_shares_the_titles_line() -> void:
	var ev: EventData2 = Data.get_event2(&"a_note_for_yourself")
	assert_not_null(ev)
	if ev == null:
		return
	var modal: EventModal2 = EventModal2.open(add_child_autofree(Control.new()), ev)
	await wait_process_frames(3)
	var hide: Button = null
	for b in modal.find_children("*", "Button", true, false):
		if (b as Button).text.contains("Hide"):
			hide = b
	var title: Label = null
	for l in modal.find_children("*", "Label", true, false):
		if (l as Label).text.contains(ev.display_name):
			title = l
	assert_not_null(hide)
	assert_not_null(title)
	if hide == null or title == null:
		return
	var h: Rect2 = hide.get_global_rect()
	var t: Rect2 = title.get_global_rect()
	assert_true(h.position.y < t.end.y and h.end.y > t.position.y,
		"Hide stands on the title's line: %s beside %s" % [h, t])
	assert_false(h.intersects(t), "and never over the title")
	modal.dismiss()
	await wait_process_frames(1)

# A SINGLE OFFER SHRUNK BELOW ITS OWN HEIGHT GOES COMPACT (10 Dec 2026). The pack
# gives way by drawing its cells smaller; the offer beside it cannot, and was cut
# off mid-sentence with its Play button under a fold. Its description is dropped
# (the hover card has it) and the Play button stays.
func test_a_single_offer_squeezed_by_its_host_drops_its_description() -> void:
	GameState.reset_run()
	var host := VBoxContainer.new()
	add_child_autofree(host)
	var entry: Dictionary = {"type": "card", "id": &"iron_wave", "rarity": "Common",
		"roll": 0, "roll_known": true}
	var section: LootDropModal = LootDropModal.embed(host, host, host, [entry], true, 400.0, true)
	await wait_process_frames(3)
	var said: String = LootSystem.description(entry, true, true)
	var _has_line := func() -> bool:
		for n in section._offer_col.find_children("*", "", true, false):
			if n.get("text") is String and String(n.get("text")).contains(said.substr(0, 12)):
				return true
		return false
	assert_true(_has_line.call(), "at its full height the offer says what it does")
	assert_true(section.shrink_body(1000.0), "the host takes the body down to its floor")
	await wait_process_frames(3)
	assert_true(section._compact_offer)
	assert_false(_has_line.call(), "squeezed, the line goes")
	var play: bool = false
	for b in section._offer_col.find_children("*", "Button", true, false):
		play = play or (b as Button).text.ends_with("now")
	assert_true(play, "and the button that spends it stays")
	GameState.reset_run()

# A TOAST FOLLOWS ITS LANE (10 Dec 2026). Each line's width was fixed to the lane
# it was posted in, so a toast posted while a long game name had widened the
# canvas stood past the right edge of the window once the width was given back.
func test_a_standing_toast_narrows_with_its_lane() -> void:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.theme = UITheme.shared()
	add_child_autofree(host)
	var toasts := NotificationToasts.new()
	host.add_child(toasts)
	await wait_process_frames(2)
	toasts.set_lane(700, 680)
	toasts._on_notified("New in the Collection: Leather Bag", UITheme.TEXT)
	toasts._on_carded("Rank up", "Hades — Rank 2", UITheme.GOLD)
	await wait_process_frames(3)
	toasts.set_lane(690, 573)
	await wait_process_frames(3)
	for t in toasts._stack.get_children():
		var r: Rect2 = (t as Control).get_global_rect()
		assert_lte(r.end.x, 690.0 + 573.0 + 1.0,
			"the toast ends where its lane does: %s" % r)

# A CARD TOAST SAYS ITS WHOLE LINE (29 Dec 2026): "You enter The Hive. The
# battlefield grows to 6×5." was cut at "gro…", which is the half that is news.
func test_a_card_toast_shows_every_arrival_whole() -> void:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.theme = UITheme.shared()
	add_child_autofree(host)
	var toasts := NotificationToasts.new()
	host.add_child(toasts)
	await wait_process_frames(2)
	# Off the files: the suite empties the roster (test/pre_run_hook.gd).
	for file in DirAccess.get_files_at("res://data/locations"):
		if not file.ends_with(".tres"):
			continue
		var loc: LocationData = load("res://data/locations/" + file)
		for line in ["You enter %s. The battlefield grows to 10×10." % loc.display_name,
				"You enter %s. Click it on the strip to see what changed." % loc.display_name]:
			toasts._on_carded("Difficulty up — Medium", line, UITheme.GOLD, loc.image)
			await wait_process_frames(2)
			var toast: Control = toasts._stack.get_child(-1)
			var said: Label = toast.find_child("Line", true, false)
			assert_eq(said.get_visible_line_count(), said.get_line_count(),
				"all of it shows: %s" % line)
			assert_gte(said.size.y, float(said.get_line_height() * said.get_line_count()),
				"at its full height")
			assert_lte(toast.size.y, NotificationToasts.CARD_ART.y + NotificationToasts.PAD_Y * 2 + 1.0,
				"and the toast is no taller than its picture")
			toast.free()

# "off field" STANDS CLEAR OF THE STRIP ABOVE THE BOARD, whichever lane waits.
func test_the_off_field_label_stands_by_the_body_that_waits() -> void:
	var board := BattlefieldView.new()
	add_child_autofree(board)
	await wait_process_frames(1)
	for lanes in [[0], [0, 1], [2]]:
		for c in board._offgrid_box.get_children():
			if c != board._offgrid_label:
				c.free()
		for lane in lanes:
			var tok := Control.new()
			tok.size = Vector2(BattlefieldView.OFFGRID_TOKEN, BattlefieldView.OFFGRID_TOKEN)
			tok.position.y = board._cell_pos(lane, 1).y
			board._offgrid_box.add_child(tok)
		var y: float = board._offgrid_label_y()
		assert_gte(y, 0.0, "inside the board with lanes %s waiting" % str(lanes))
		for c in board._offgrid_box.get_children():
			if c != board._offgrid_label:
				assert_false(Rect2(0, y, 10, BattlefieldView.OFFGRID_LABEL_H - 0.5).intersects(
					Rect2(0, c.position.y, 10, BattlefieldView.OFFGRID_TOKEN - 0.5)),
					"and not over a waiting body")

# --- the critical look (30 Dec 2026): faults found by eye, held by number ------

# A TIER LIST OPENED BY A RATING stands on the haul's layer, under the run's
# header, and its title and Close were behind the bar.
func test_the_tier_list_clears_a_header_drawn_over_it() -> void:
	var was: float = ModalScaffold.reserved_top
	ModalScaffold.reserved_top = 62.0
	var tops: Dictionary = {}
	for layer_no in [UITheme.Layer.POST_COMBAT, UITheme.Layer.FULL_SCREEN]:
		var layer := CanvasLayer.new()
		layer.layer = layer_no
		add_child_autofree(layer)
		var s := TierListScreen.open(layer)
		await wait_process_frames(2)
		for c in s.get_children():
			if c is PanelContainer:
				tops[layer_no] = (c as Control).get_global_rect().position.y
	ModalScaffold.reserved_top = was
	assert_gte(float(tops[UITheme.Layer.POST_COMBAT]), 62.0, "below the bar it is drawn under")
	assert_eq(float(tops[UITheme.Layer.FULL_SCREEN]), 32.0, "and at the top when it covers the bar")

# THE TOASTS RISE ONLY OVER WHAT THEY STAND ON. The XP card is in the corner and
# the toasts are in the middle, so lifting them for it put them on Lost a run.
func test_the_toasts_rise_only_for_what_stands_in_their_column() -> void:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child_autofree(host)
	var toasts := NotificationToasts.new()
	host.add_child(toasts)
	await wait_process_frames(2)
	assert_false(toasts.reaches(Rect2(884, 580, 380, 124)), "the XP card at 1280 is beside them")
	assert_true(toasts.reaches(Rect2(700, 580, 380, 124)), "a card over their column is not")
	var rest: float = toasts._stack.offset_bottom
	toasts.claim_foot(&"xp", 130.0)
	toasts.claim_foot(&"pick", 70.0)
	assert_eq(toasts._stack.offset_bottom, rest - 130.0, "they clear the taller of two")
	toasts.claim_foot(&"xp", 0.0)
	assert_eq(toasts._stack.offset_bottom, rest - 70.0, "then the one still standing")
	toasts.claim_foot(&"pick", 0.0)
	assert_eq(toasts._stack.offset_bottom, rest, "then come back down")

func test_a_picks_banner_lifts_the_toasts_while_it_stands() -> void:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child_autofree(host)
	var toasts := NotificationToasts.new()
	host.add_child(toasts)
	var pick: Node = load("res://scripts/redesign2/OwnedPick.gd").new()
	pick.setup({"candidates": [1, 2], "verb": "remove", "noun": "enemy", "where": "on the board"})
	host.add_child(pick)
	await wait_process_frames(3)
	var banner: Control = pick.find_child("PickBanner", true, false)
	assert_not_null(banner)
	assert_lt(toasts._stack.get_global_rect().end.y, banner.get_global_rect().position.y,
		"the toasts stand above the banner")
	pick.free()
	assert_eq(toasts._bottom_inset, 0.0, "and come down when it goes")

# EVERY BODY'S NUMBERS FIT ITS OWN SQUARE on the smallest board cell.
func test_a_bodys_numbers_fit_the_smallest_cell() -> void:
	for texts in [["♥1", "⚔4"], ["♥2", "⚔9"]]:
		var font: int = BattlefieldView.fit_stat_font(texts, BattlefieldView.CELL_MIN,
			BattlefieldView.stat_badge_font(BattlefieldView.CELL_MIN))
		assert_lte(BattlefieldView.stat_row_width(texts, font), float(BattlefieldView.CELL_MIN),
			"%s at %dpx" % [texts, font])

# NOTHING TO SCROLL, NO SCROLL BAR: Settings asked for 18px more than it was given
# at 720p, with room to spare round the panel.
func test_settings_shows_its_whole_page_at_720p() -> void:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.theme = UITheme.shared()
	add_child_autofree(host)
	var m = load("res://scripts/ui/SettingsModal.gd").open(host)
	await wait_process_frames(6)
	var scroll: ScrollContainer = null
	for sc in m.find_children("*", "ScrollContainer", true, false):
		scroll = sc
		break
	assert_false(scroll.get_v_scroll_bar().visible, "the page is %d tall in a scroll of %d" % [
		scroll.get_child(0).get_combined_minimum_size().y, scroll.size.y])
	_assert_fits("Settings", m)
	m.queue_free()

# ONE WORD, ONE LINE: "Unranked" broke as "Unranke / d" at 720p.
func test_the_unranked_label_fits_its_cell() -> void:
	var layer := CanvasLayer.new()
	add_child_autofree(layer)
	var s := TierListScreen.open(layer)
	await wait_process_frames(3)
	var seen: int = 0
	for l in s.find_children("*", "Label", true, false):
		if (l as Label).text != "Unranked":
			continue
		seen += 1
		assert_eq((l as Label).get_line_count(), 1)
		assert_gte((l as Label).get_theme_font_size("font_size"), 9, "and big enough to read")
		assert_lte((l as Control).get_parent_control().size.x,
			s._label_w(s._scale) + 1.0, "in a cell as wide as the others")
	assert_eq(seen, 1)

func test_the_death_card_leaves_out_the_twitch_reminder() -> void:
	var was: Array = GameLog.messages.duplicate(true)
	GameLog.messages.clear()
	for t in ["one", "two", "three", "four", "📺  Twitch category → Hades"]:
		GameLog.add(t)
	assert_eq(load("res://scripts/redesign2/DeathCard.gd").recent_lines(),
		["one", "two", "three", "four"], "the last four things that happened")
	GameLog.messages.assign(was)

# EVERY SCREEN SAYS WHAT IT IS AND CLOSES THE SAME WAY (the owner, 30 Dec 2026: "Make
# them all match"): the big gold title top left, "✕  Close" top right, on the glass.
func test_every_screen_has_the_same_title_and_close() -> void:
	var paths: Array = ["res://scripts/ui/SettingsModal.gd", "res://scripts/ui/RadioScreen.gd",
		"res://scripts/ui/AchievementsScreen.gd", "res://scripts/ui/TierListScreen.gd",
		"res://scripts/ui/Collection.gd", "res://scripts/menu/CustomizeScreen.gd",
		"res://scripts/menu/ProfilePicker.gd", "res://scripts/redesign2/RunLogScreen.gd"]
	for path in paths:
		var host := Control.new()
		host.size = Vector2(1280, 720)
		add_child_autofree(host)
		var screen: Node = load(path).open(host)
		await wait_process_frames(4)
		var title := screen.find_child("ScreenTitle", true, false) as Label
		var close := screen.find_child("CloseBtn", true, false) as Button
		assert_not_null(title, "%s has a title" % path)
		assert_not_null(close, "%s has a way out" % path)
		if title == null or close == null:
			continue
		# 32, not FONT_HERO's 28: the rogue rule draws a heading in Px437's own size.
		assert_eq(title.get_theme_font_size("font_size"), 32, path)
		assert_eq(title.get_theme_color("font_color"), UITheme.GOLD, path)
		assert_eq(close.text, UITheme.CLOSE_TEXT, path)
		var t: Rect2 = title.get_global_rect()
		var c: Rect2 = close.get_global_rect()
		assert_true(t.position.x < c.position.x and t.intersects(Rect2(t.position.x, c.position.y,
			t.size.x, c.size.y)), "%s: both on one line, the title first" % path)
		assert_true(c.end.x <= 1280.0 and c.position.y >= 0.0, "%s: Close is on the glass: %s" % [path, c])
		if is_instance_valid(screen):
			screen.queue_free()
