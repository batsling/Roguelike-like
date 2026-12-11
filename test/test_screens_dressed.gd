extends GutTest

# EVERY SCREEN THE RUN PAGE OPENS WEARS THE GAME'S THEME (10 Dec 2026).
#
# A theme travels down Control parents and stops at a CanvasLayer, and nearly
# every screen past the page mounts on a layer of its own — so each one has to be
# given UITheme itself (UITheme.dress), and the ones that were not came up in
# Godot's own look: the XP card, the board's "Choose a target" bar, every relic's
# reading card, the "Click a piece in your pack" banner and the body of every
# ConfirmPanel raised on a bare layer, all found by the test bot's LayoutCheck.
# Settings now makes the game's font the one such a screen falls to
# (UITheme.floor_engine_font), but not its buttons, colours or scrollbars.
#
# This opens what the page opens on demand and finds any text whose screen has no
# theme above it, the way Godot looks a theme up: up through Control and Window
# parents until something that is neither.

var _ui
var _saved_window: Vector2i

# At the shipping canvas, and put back after: a headless run's window is
# 1280x1280, and test_tier_list (which runs later in the same shard) measures its
# fit against whatever this leaves behind.
func before_all() -> void:
	_saved_window = get_tree().root.size
	get_tree().root.size = Settings.CANVAS_BASE

func after_all() -> void:
	get_tree().root.size = _saved_window
	Settings.reset_canvas_width()

# One line per undressed screen: its layer and the script at its top.
static func undressed(root: Node) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for n in root.find_children("*", "Control", true, false):
		var c: Control = n
		if not (c is Label or c is Button or c is RichTextLabel) or not c.is_visible_in_tree():
			continue
		var text: String = String(c.get("text"))
		if text.strip_edges() == "":
			continue
		var p: Node = c
		var top: Node = c
		var themed: bool = false
		while p != null:
			if (p is Control or p is Window) and p.get("theme") != null:
				themed = true
				break
			var up: Node = p.get_parent()
			if not (up is Control or up is Window):
				top = p
				break
			p = up
		if themed:
			continue
		var who: String = top.get_script().resource_path.get_file() if top.get_script() != null \
			else top.get_class()
		if seen.has(who):
			continue
		seen[who] = true
		out.append("%s (\"%s\")" % [who, text.substr(0, 40)])
	return out

func _assert_dressed(what: String) -> void:
	await wait_frames(6)
	assert_eq(undressed(get_tree().root), [], "%s wears the game's theme" % what)

func _close_new(before: Array) -> void:
	for c in _ui.get_children():
		if not before.has(c):
			c.queue_free()
	await wait_frames(3)

func test_every_screen_the_run_page_opens_wears_the_game_theme() -> void:
	_ui = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	add_child_autofree(_ui)
	await wait_frames(6)
	await _assert_dressed("the start panel")
	_ui.choose_start(0)
	await wait_frames(6)
	await _assert_dressed("the page")
	var screens: Array = [
		["the tier list", func(): _ui.open_tier_list()],
		["the collection", func(): _ui.open_collection()],
		["the manual", func(): _ui.open_manual()],
		["settings", func(): _ui.open_settings()],
		["the run map", func(): _ui.open_map()],
		["the optimal path", func(): _ui.open_optimal_path()],
		["the full map", func(): _ui.open_full_map()],
		["the splits", func(): _ui.show_splits()],
		["the graveyard", func(): _ui.show_graveyard()],
		["the full inventory", func(): _ui.show_full_inventory()],
		["the completed goals", func(): _ui.show_completed_goals()],
		["the location", func(): _ui.show_location()],
		["a relic's reading card", func(): _ui.open_item_card(Data.all_items2()[0])],
		["the radio", func(): _ui.open_radio()],
		["the run history", func(): _ui.open_history()],
		["a game's card", func(): _ui.open_choice(0)],
		["a destroy confirmation", func(): LootTrash.confirm(_ui, "Thing", func(): pass)],
		["the camp", func(): _ui.open_camp()],
	]
	for s in screens:
		var before: Array = _ui.get_children()
		s[1].call()
		await _assert_dressed(s[0])
		await _close_new(before)

# The check itself sees an undressed screen: a label on a bare layer.
func test_a_screen_nobody_dressed_is_found() -> void:
	var layer := CanvasLayer.new()
	add_child_autofree(layer)
	var l := Label.new()
	l.text = "Click 1 card in your pack to store."
	layer.add_child(l)
	await wait_frames(1)
	assert_eq(undressed(layer).size(), 1)
	UITheme.dress(l)
	assert_eq(undressed(layer), [])
