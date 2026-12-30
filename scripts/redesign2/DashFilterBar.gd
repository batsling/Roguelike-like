class_name DashFilterBar
extends RefCounted

# THE DASH LIST'S SEARCH, SORT AND FILTERS (§4).
#
# An ordinary offering is three games and needs none of this. A Dash is a LIST — a
# hub has twenty connections and Slay the Spire has 177 — so the question stops
# being *which of these three* and becomes *is the game I have in mind in here*.
# The controls are the Collection's, orders and all (`GameSort`, which both read),
# plus the one order a Dash is for: closest to the Amulet.
#
# THE BAR STANDS IN THE OPTIMAL PATH WINDOW, over the list it narrows
# (RunMapModal `options.filter`). It used to be a row of the page behind it, from
# when the offering was cards, and the window covered it (the owner, 30 Dec 2026:
# "let's make sure there's a search bar").
#
# NARROWING IS NOT BASHING. What is filtered out is still connected and still
# there the moment the search is cleared: this decides which ROWS the window
# shows. The page's own offering never hears of it.
#
# The class owns the values and builds the widgets; the window owns the rows, and
# is told when a control moves. `_page` is the Overworld2, typed loosely because
# it names this class and two that name each other are a cyclic reference.

const GameSort := preload("res://scripts/ui/GameSort.gd")

var _page: Node = null

# ALL OF THEM ARE DASH-ONLY and go back to these when a Dash opens or is put down
# (`reset`): a search left standing would silently shorten the next list.
var search: String = ""
# &"distance" (fewest steps left to the Amulet first, as the window ranks any
# offering) or one of GameSort.SORTS.
var sort: StringName = &"distance"
var type_filter: int = -1          # a GameData.GameType, or -1 for every type
var status: String = "all"         # one of GameSort.STATUSES

# The widgets of the bar standing now, for the tests; freed with its window.
var search_box: LineEdit = null
var count_label: Label = null
var sort_buttons: Array = []

func _init(page: Node) -> void:
	_page = page

func reset() -> void:
	search = ""
	sort = &"distance"
	type_filter = -1
	status = "all"

# The rows left in, in the order chosen. `all` comes in best first, which is what
# "closest to the Amulet" is, so that order is left alone.
func rows(all: Array) -> Array:
	var term: String = search.strip_edges()
	var out: Array = all.filter(func(r):
		return GameSort.matches(game_of(r), term, type_filter, status))
	if sort != &"distance":
		GameSort.sort(out, sort, game_of)
	return out

# The game a row shows: a transmuted slot is the game painted over it.
static func game_of(row: Dictionary) -> GameData:
	return GameLoop2.game_at(StringName(row["slot"]))

# A row is numbered while the list is a ranking. "57. 20XX" in an A-Z list is not.
func numbered() -> bool:
	return sort == &"distance"

# The bar, built with the window. `changed` is called when a button or a menu
# moves and `typed` on every letter, which the window waits out before it redraws.
func build(changed: Callable, typed: Callable) -> Control:
	var bar := HFlowContainer.new()
	bar.name = "DashBar"
	bar.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
	bar.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)

	search_box = LineEdit.new()
	search_box.placeholder_text = "Search…"
	search_box.text = search
	search_box.clear_button_enabled = true
	search_box.custom_minimum_size = Vector2(200, 0)
	search_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_box.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	search_box.text_changed.connect(func(t: String):
		search = t
		typed.call())
	bar.add_child(search_box)

	sort_buttons = []
	bar.add_child(_sort_button("Closest to Amulet", &"distance",
		"Fewest games left between there and %s." % _page.amulet_name(), changed))
	for s in GameSort.SORTS:
		bar.add_child(_sort_button(s[1], s[0], "", changed))

	var types := _menu(["All Types"] + GameSort.TYPES, type_filter + 1)
	types.item_selected.connect(func(i: int):
		type_filter = i - 1
		changed.call())
	bar.add_child(types)
	var names: Array = GameSort.STATUSES.map(func(s): return s[0])
	var at: int = 0
	for i in GameSort.STATUSES.size():
		if GameSort.STATUSES[i][1] == status:
			at = i
	var statuses := _menu(names, at)
	statuses.item_selected.connect(func(i: int):
		status = GameSort.STATUSES[i][1]
		changed.call())
	bar.add_child(statuses)

	count_label = Label.new()
	count_label.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	count_label.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
	count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(count_label)

	var cancel := HoverButton.new()
	cancel.name = "CancelDash"
	cancel.text = "Cancel"
	cancel.tooltip_text = "Put the Dash away. Nothing is spent."
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	# Deferred: it takes down the window this button stands in.
	cancel.pressed.connect(func(): _page.cancel_dash.call_deferred())
	bar.add_child(cancel)
	return bar

func _menu(items: Array, at: int) -> OptionButton:
	var opt := OptionButton.new()
	for i in items.size():
		opt.add_item(String(items[i]), i)
	opt.select(at)
	opt.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	opt.focus_mode = Control.FOCUS_NONE
	return opt

# Pressed-looking when it is the one in force, so the row says which order the
# list is in.
func _sort_button(text: String, key: StringName, tip: String, changed: Callable) -> Button:
	var b := HoverButton.new()
	b.text = text
	b.tooltip_text = tip
	b.toggle_mode = true
	b.button_pressed = sort == key
	b.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	b.focus_mode = Control.FOCUS_NONE      # so typing stays in the search box
	b.pressed.connect(func():
		sort = key
		for other in sort_buttons:
			if is_instance_valid(other):
				other.button_pressed = other == b
		changed.call())
	sort_buttons.append(b)
	return b

# "7 of 20": what tells a list with nothing left in it from a dead end.
func show_count(shown: int, total: int) -> void:
	if count_label != null and is_instance_valid(count_label):
		count_label.text = (Plural.count(total, "game")
			if shown == total else "%d of %d" % [shown, total])
