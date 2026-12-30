extends Control

const LateCovers := preload("res://scripts/ui/LateCovers.gd")

# RunMapModal — the "Map to the Amulet" overview, ported from the old web build
# (its map-render.js: showMapModal / generateMapView / drawMapArrows).
#
# The games-first overworld (Overworld2) only ever shows the games reachable from
# where you stand. This restores the old bird's-eye map: a left-to-right LAYERED
# GRAPH of the shortest-path DAG from the current game down to the Amulet, with
# green arrows along the routes, so the player can see the whole road ahead and
# how their immediate choices fit into it.
#
# It is a MOVABLE PANEL, not a modal: the overworld opens it over the ATLAS, so
# the same route is on screen twice at two altitudes — the corridor as a clean
# ladder of decisions here, and the same corridor drawn across the real sky
# behind it. Nothing is dimmed and nothing is blocked; drag the panel by its
# header to get it out of the way of the stars, roll it up to its title bar with
# the _ in its corner, and click any game on the ladder to fly the sky to it.
#
# Over a chart it has no Close of its own — the chart owns the screen and its
# Close takes the window with it. Opened WITHOUT a chart (the start picker) it is
# the only thing on screen, and there it keeps one.
#
# Nodes are colour-coded by role (current / amulet / reachable choice / visited /
# on-path), a journey trail lists where the player has been, and +/- zoom rebuilds
# the layout so a long run still fits. Built entirely in code on its own
# CanvasLayer (same pattern as ScrollReadModal) so it floats above whatever opened
# it, and every layout step is a plain method a headless test can call.

signal finished

# The map itself — the boxes, the arrows, the colours and the layout under them —
# lives in RouteLadder, because GameChoiceModal draws the same map for the game a
# card is offering.

var _current: StringName = &""
var _amulet: StringName = &""
var _choice_ids: Dictionary = {}        # reachable-now offering slots -> true
var _zoom: float = 1.0
# PREVIEW mode: the map is drawn from a game the player is only CONSIDERING, so
# the top node is "if you go here" rather than "you are here", and the journey
# trail is left off — it isn't this map's journey.
var _preview: bool = false
var _title: String = ""

# The star chart this panel is floating over, when it was opened onto one. The
# ladder and the sky are two views of ONE route, so they're wired together:
# clicking a game here flies the chart to it, and the panel can re-frame the
# whole corridor on it.
var _atlas: MapView = null

var _layer: CanvasLayer = null
var _panel: PanelContainer = null
var _canvas_holder: Control = null      # the GraphCanvas (rebuilt on zoom)
var _scroller: ScrollContainer = null   # what the ladder scrolls inside
var _rows: VBoxContainer = null         # the window's contents, ladder included
var _dist_label: Label = null
var _node_card: PanelContainer = null   # the open rung's card, if any
var _node_card_id: StringName = &""
var _node_card_body: VBoxContainer = null   # what the card is sized against
var _node_card_at: Rect2 = Rect2()   # the clicked box, on screen; empty = beside the window
# Rolled up to its title bar (see toggle_minimized). The window stays where it
# is and keeps its width; everything under the title bar is hidden.
var _minimized: bool = false
var _min_btn: Button = null
var _header_tools: Control = null           # the zoom / frame row, hidden when rolled up
var _restore_size: Vector2 = Vector2.ZERO   # the height to unroll back to
# Whether the opening zoom-to-fit has happened. Only the FIRST build does it —
# after that the zoom is whatever the player set with the −/+ buttons.
var _auto_zoomed: bool = false
# How many times the route may be re-fitted once the window has laid out (see
# _refit_after_layout). Bounded, so a route that will not fit stops and scrolls.
const REFIT_PASSES := 4
# Panel dragging, off the header bar.
var _dragging: bool = false

# Where the panel opens: left of centre, clear of the Atlas's own top-right info
# card, and clear of its header and legend bars.
#
# The window is sized for the ROUTE, and the route got longer: starts are rolled
# 4-7 games from the Amulet (RunGraph.MIN/MAX_PATH_LENGTH), so the opening map —
# the one every start card offers — is up to a seven-layer ladder that has to be
# read whole. A 760x560 window fitted that at a zoom where the names were gone.
# The window stays sized for the LONGEST route in the band, not the average, so a
# 4-hop start and a 7-hop start open the same panel at the same zoom. It is also
# still sized for the band's old ceiling of 8, since a custom run may set one.
# 1200 wide since the map runs left to right: a column per step of the road is
# what spends the width, and 940 left a route's boxes too narrow for their names.
const PANEL_SIZE := Vector2(1200, 680)
const PANEL_MARGIN := Vector2(44, 96)
# How much of the screen the window is NOT allowed to take, per axis: enough to
# see the sky is still there behind it, and no more.
const VIEW_MARGIN := Vector2(60, 72)
# Clear space kept between the ladder and the window's left and right edges.
const LADDER_PAD_X := 54.0
# How far the opening fit is allowed to shrink the ladder. Past this the covers
# and names stop being readable and scrolling a bigger ladder is the better deal —
# the owner asked for exactly that (13 Dec 2026: "allow scrolling so it can fit a
# larger thing"), so the floor came up from 0.40, where a big route was a page of
# postage stamps, to where a box is still a cover with a name under it. The map
# can be dragged as well as wheeled (RouteLadder.GraphCanvas).
const FIT_ZOOM_MIN := 0.80
const FIT_SLACK := 0.96

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# The panel is a window, not a modal: everything outside it belongs to
	# whatever is underneath (the star chart), which stays pannable and
	# zoomable while the ladder is up.
	mouse_filter = Control.MOUSE_FILTER_IGNORE

# Entry point. `choice_ids` is the list of games currently offered on the board
# (the reachable-now slots) so the map can flag them; pass [] if unknown.
#
# `options` turns it into a PREVIEW of a game not yet taken — what the road ahead
# would look like if you picked it:
#   preview      bool       top node reads "if you go here"; no journey trail
#   title        String     replaces the header title
#   atlas        MapView  the star chart underneath, wired to the ladder
#   layer        int        the CanvasLayer to mount on (default 130)
# False when the page that opened this has the chart switched off
# (Overworld2.RUN_ATLAS): the window then does not offer to raise one.
var _offer_chart: bool = true
# The run page's way to its full map (the owner, 20 Nov 2026): when set, the
# window opens with the Optimal / Full toggle on top and offers no star chart.
var _to_full: Callable = Callable()

# THE RANKED MAP (the owner, 14 Dec 2026, mockup C): while the offering is up, the
# Optimal Path shows ALL the offered games at once — ranked best first in a list
# beside the map, the best road drawn in full (every tied one, each in its own
# colour), and the others as stubs out of your token with how much longer they
# are. Clicking a row draws that game's road instead; the chosen row carries a
# Travel button. `options.choices` turns it on, one row per offered card, built by
# the run page (Overworld2._ranked_rows): {index, slot, steps, pace, shields,
# shield_color}. `options.travel` is Callable(index) — the page's own `pick`.
var _ranked: Array = []          # the rows, best first
# A DASH'S LIST IS SEARCHED AND SORTED (the owner, 30 Dec 2026). `options.filter` is
# the page's DashFilterBar: its bar stands over the list and the map, `_shown` is
# the list as it leaves it, and `_ranked` (the map's first column) the same games
# best first. `_all_rows` is every game on offer, which is what "best" is measured
# against whatever the search has left.
var _filter: DashFilterBar = null
var _all_rows: Array = []
var _shown: Array = []
var _row_of: Dictionary = {}     # slot -> its row
var _no_match: Label = null
var _search_timer: Timer = null
const SEARCH_DEBOUNCE := 0.18    # the Collection's
var _selected: Array = []        # the slots whose roads are drawn
var _travel: Callable = Callable()
var _hopping: bool = false       # the token is on its way: one Travel at a time
# How long the token takes to walk the road into the chosen game. Long enough to
# change your mind in (the owner, 15 Dec 2026, after Mewgenics): Esc or Stay
# turns back, and Tab or Inventory opens the full inventory with the hop held.
const HOP_TIME := 0.9
var _hop_tween: Tween = null
var _hop_undo: Callable = Callable()   # puts the token back where it stood
var _hop_bar: Control = null            # Stay / Inventory, in the bar while it hops
var _peek: Callable = Callable()        # options.inventory: opens the full inventory
var _peeking: Node = null               # …which is open now, the hop held under it
# A headless run has no frames to see a hop in, so travel is instant there; a
# test of the hop itself turns this on.
var animate_headless: bool = false
var _list_box: VBoxContainer = null
const LIST_W := 300.0

# THE OFFERING'S OWN WINDOW (the owner, 17 Dec 2026): while a game is being chosen
# the page opens this by itself with the offered games as rows, and hands it
# what a card used to do.
# options.open: Callable(index) — the page's `open_choice`, which is also where an
# armed Bash or Transmute is fired.
var _open_game: Callable = Callable()
# options.armed: Callable() -> StringName — the verb the page has armed, if any.
# While one is up, a click on any row is that verb's aim, not a selection.
var _armed: Callable = Callable()
# options.aim_colors: {verb: Color} — a row under an armed verb wears its colour,
# as the cards did, so a click that fires something looks like it will.
var _aim_colors: Dictionary = {}

func start(host: Node, current: StringName, amulet: StringName, choice_ids: Array = [],
		options: Dictionary = {}) -> void:
	_setup(current, amulet, choice_ids, options)
	UITheme.dress(self)     # a theme does not cross the CanvasLayer below
	_layer = CanvasLayer.new()
	# 130 unless the caller says otherwise, the same escape hatch GameChoiceModal
	# has. The start picker is a full screen of its own and sits ABOVE the run's
	# ordinary furniture, so the ladder it opens has to come up above IT rather
	# than behind it — a window mounted at 130 under a screen at 136 opens
	# perfectly and is never seen.
	_layer.layer = int(options.get("layer", UITheme.Layer.MAP))
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(_layer)
	_layer.add_child(self)
	_build()

# Where the window stands, and putting it back there: the page rebuilds the
# offering's window when the offering changes (a Bash, a Scramble), and a window
# the player dragged aside should not jump back over the checklist.
func place_at(at: Vector2) -> void:
	_move_panel(at)

# The model, and which game's road is drawn first.
func _setup(current: StringName, amulet: StringName, choice_ids: Array, options: Dictionary) -> void:
	_current = current
	_amulet = amulet
	_preview = bool(options.get("preview", false))
	_title = String(options.get("title", ""))
	_atlas = options.get("atlas")
	_offer_chart = bool(options.get("offer_chart", true))
	_to_full = options.get("to_full", Callable())
	_all_rows = rank_rows(options.get("choices", []))
	_ranked = _all_rows
	_shown = _all_rows
	_filter = options.get("filter")
	if _filter != null:
		_shown = _filter.rows(_all_rows)
		if not _shown.is_empty():
			_ranked = rank_rows(_shown)
	_travel = options.get("travel", Callable())
	_peek = options.get("inventory", Callable())
	_open_game = options.get("open", Callable())
	_armed = options.get("armed", Callable())
	_aim_colors = options.get("aim_colors", {})
	var best: Array = best_slots()
	_selected = [best[0]] if not best.is_empty() else []
	if _selected.is_empty() and _filter != null and not _ranked.is_empty():
		_selected = [StringName(_ranked[0]["slot"])]
	# Kept across a rebuild of the same offering (options.selected): the road the
	# player chose to look at stays drawn when the page repaints under it.
	var keep: StringName = StringName(options.get("selected", &""))
	if keep != &"" and not row_for(keep).is_empty():
		_selected = [keep]
	_choice_ids.clear()
	for id in choice_ids:
		_choice_ids[StringName(id)] = true

# --- graph model ----------------------------------------------------------

# The route this ladder draws, as {layers: Array[Array[StringName]],
# edges: [{from, to, from_depth, to_depth}]}. Empty layers mean no route (amulet
# unreachable / not set).
#
# The shortest-path DAG from the current game to the Amulet, over games still
# standing: a bashed game is not a way through (RunGraph.open_path_dag).
func map_data() -> Dictionary:
	if _current == &"" or _amulet == &"":
		return {"layers": [], "edges": []}
	if is_ranked():
		return ranked_data()
	return RunGraph.open_path_dag(_current, _amulet)

func shortest_distance() -> int:
	if is_ranked():
		var best: int = best_steps()
		return best + 1 if best >= 0 else 0
	var layers: Array = map_data().get("layers", [])
	return maxi(0, layers.size() - 1)

# --- the ranked map ---------------------------------------------------------

func is_ranked() -> bool:
	return not _ranked.is_empty()

# Best first: fewest steps to the Amulet, a card with no route last, and the
# offering's own order between equals.
static func rank_rows(rows: Array) -> Array:
	var out: Array = rows.duplicate()
	out.sort_custom(func(a, b):
		var sa: int = int(a.get("steps", -1))
		var sb: int = int(b.get("steps", -1))
		sa = 1 << 20 if sa < 0 else sa
		sb = 1 << 20 if sb < 0 else sb
		if sa != sb:
			return sa < sb
		return int(a.get("index", 0)) < int(b.get("index", 0)))
	return out

# The fewest steps any offered game leaves to the Amulet, or -1 when none reaches it.
func best_steps() -> int:
	var best: int = -1
	for row in _all_rows:
		var st: int = int(row.get("steps", -1))
		if st >= 0 and (best < 0 or st < best):
			best = st
	return best

# Every offered game that ties for best: the roads the map opens on.
func best_slots() -> Array:
	var best: int = best_steps()
	var out: Array = []
	if best < 0:
		return out
	for row in _ranked:
		if int(row.get("steps", -1)) == best:
			out.append(StringName(row["slot"]))
	return out

func row_for(slot: StringName) -> Dictionary:
	for row in _ranked:
		if StringName(row["slot"]) == slot:
			return row
	return {}

# How a row and its first-column box are marked: ember for the road on the map,
# dim for the rest. ONE colour, not one per card (the owner, 14 Dec 2026): blue is
# the rifts' and the map draws a single road at a time.
func road_color(slot: StringName) -> Color:
	return UITheme.ACCENT if _selected.has(slot) else UITheme.TEXT_DIM

# The drawn game's road as one DAG behind a first column of every offered game
# (best first). Written over `_selected` so it holds one road; it is one at a time
# because three on one map was too cluttered to read (the owner, 14 Dec 2026).
func ranked_data() -> Dictionary:
	var first: Array = []
	for row in _ranked:
		first.append(StringName(row["slot"]))
	var layers: Array = [first]
	var edges: Array = []
	var seen: Dictionary = {}
	for slot in _selected:
		var dag: Dictionary = RunGraph.open_path_dag(StringName(slot), _amulet)
		var dl: Array = dag.get("layers", [])
		for d in range(1, dl.size()):
			while layers.size() <= d:
				layers.append([])
			for id in dl[d]:
				if not (layers[d] as Array).has(id):
					(layers[d] as Array).append(id)
		for e in dag.get("edges", []):
			var k: String = RouteLadder.road_key(e)
			if not seen.has(k):
				seen[k] = true
				edges.append(e)
	return {"layers": layers, "edges": edges}

# Which offered game's frame is marked as drawn, and what the other games' stubs
# say. The road itself keeps the map's own colours, rifts included.
func _road_cfg() -> Dictionary:
	var frame_colors: Dictionary = {}
	var stubs: Dictionary = {}
	var best: int = best_steps()
	for row in _ranked:
		var slot := StringName(row["slot"])
		if _selected.has(slot):
			frame_colors[slot] = UITheme.ACCENT
			continue
		# Plain ink, so the one ember frame in the column is the road being drawn.
		frame_colors[slot] = RouteLadder.INK
		var st: int = int(row.get("steps", -1))
		# "+1 STEP", never a bare "+1": a gold number on a dark pill on a cover is
		# what a BUNDLE's count looks like, and the owner took a longer road's chip
		# for a bundle that would not flicker (17 Dec 2026).
		stubs[slot] = "no route" if st < 0 else \
			("+%s" % Plural.count(st - best, "step") if st > best else "")
	return {"frame_colors": frame_colors, "stubs": stubs}

# Draw this offered game's road, alone. Public: it is what a click on a row does.
func select_choice(slot: StringName) -> void:
	if not is_ranked() or row_for(slot).is_empty():
		return
	var before: Array = _selected
	_selected = [slot]
	close_node_card()
	_redraw_rows(before + _selected)
	# A NEW ROAD IS FITTED AND STRAIGHTENED AS IF IT HAD JUST OPENED (the owner,
	# 17 Dec 2026: a road drawn from another row "should also have been zoomed out
	# automatically since the arrows bent"). It used to keep the zoom the last
	# road was fitted to, so a wider road opened bent and scrolling.
	_auto_zoomed = false
	_set_zoom(1.0)

# Why a game that is not the best is longer, in words: most often its own best
# road runs back through the game you are standing on.
func longer_reason(slot: StringName) -> String:
	var st: int = int(row_for(slot).get("steps", -1))
	if st < 0:
		return "Nothing connects it to the Amulet any more."
	var best: int = best_steps()
	if st <= best:
		return ""
	var dl: Array = RunGraph.open_path_dag(slot, _amulet).get("layers", [])
	if dl.size() > 1 and (dl[1] as Array).has(_current):
		return "Its best road goes back through %s first." % node_name(_current)
	return "%s further than the best." % Plural.count(st - best, "step")

# --- UI construction ------------------------------------------------------

func _build() -> void:
	for c in get_children():
		c.queue_free()
	_panel = _build_floating_panel()

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	_rows = root
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 14)
	margin.add_child(root)
	_panel.add_child(margin)

	# Header: the drag handle, the title, the distance, zoom, close.
	root.add_child(_build_header())

	# What this map IS, when it isn't the run's own: the optimal road from a game
	# you're only thinking about.
	if _preview:
		var note := Label.new()
		var here: GameData = Data.get_game(_current)
		note.text = "The shortest route to the Amulet if you take %s — every step of it, destination included." % [
			here.display_name if here != null else String(_current)]
		note.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		note.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		root.add_child(note)

	# The scrollable graph area.
	var scroller := ScrollContainer.new()
	scroller.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroller.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _filter != null:
		root.add_child(_filter.build(apply_filter, _filter_soon))
	if is_ranked():
		var split := HBoxContainer.new()
		split.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
		split.size_flags_vertical = Control.SIZE_EXPAND_FILL
		split.add_child(_build_choice_list())
		split.add_child(scroller)
		root.add_child(split)
	else:
		root.add_child(scroller)
	_scroller = scroller
	_canvas_holder = _build_graph()
	scroller.add_child(_canvas_holder)

	_refresh_distance_label()
	# Deferred, and it has to be. A PanelContainer takes whatever its children
	# claim as they go in — sizing the window before Godot has run its layout
	# pass just gets overwritten by the ladder on the way through.
	_settle.call_deferred()

# The window itself: a free-floating panel, positioned rather than anchored, so
# it can be dragged anywhere over the chart underneath.
func _build_floating_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(UITheme.BG_DEEP, 0.97)
	sb.border_color = UITheme.GOLD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = 14
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var free: Rect2 = ModalScaffold.free_rect(self)
	var box: Vector2 = view_ceiling()
	panel.custom_minimum_size = box
	panel.size = box
	# Over a chart it sits off to the left; on its own it centres — in the room the
	# run's pinned header bar leaves, not on the whole screen, since that bar is
	# drawn over this window.
	panel.position = (free.position + PANEL_MARGIN) if _atlas != null \
		else (free.position + (free.size - box) * 0.5).floor()
	add_child(panel)
	return panel

# The header, in ONE row (the owner, 15 Dec 2026: the zoom buttons join the bar so
# the map gets their row's height): the TITLE BAR — which doubles as the window's
# grab handle, so pressing anywhere on it that isn't a button picks the panel up —
# holding the Optimal path / Full map switch, the title, the step count, the zoom
# tools and the window's own buttons.
# The title is what gives ground when the bar is narrow: it trims, the rest stay.
func _build_header() -> Control:
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", UITheme.GAP_SNUG)

	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.PANEL_HI.lerp(UITheme.BG, 0.35), 6, 6, 0))
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.mouse_default_cursor_shape = Control.CURSOR_MOVE
	bar.tooltip_text = "Drag to move the map out of the way of the chart."
	bar.gui_input.connect(_on_header_input)
	stack.add_child(bar)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	bar.add_child(title_row)

	var grip := Label.new()
	grip.text = "⣿"
	grip.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	grip.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
	title_row.add_child(grip)

	# The Optimal path / Full map switch, in the bar too (the owner, 15 Dec 2026),
	# at the size the full map's own strip draws it.
	if _to_full.is_valid():
		var go: Callable = _to_full
		title_row.add_child(MapView.map_mode_toggle(false, Callable(), func():
			_finish()
			go.call(), true))

	var title := Label.new()
	# THE WINDOW IS THE OPTIMAL PATH, so it says so. It used to be titled `Map to
	# the Amulet` while the star chart it opens over is also called the Map — and
	# the ladder is not a map of anything, it is the one shortest road drawn rung
	# by rung. `🗺 Map` now means the chart and nothing else.
	title.text = _title if _title != "" else "→  Optimal Path to the Amulet"
	# With the Optimal path / Full map switch in the bar, the lit switch is the
	# title (the owner, 15 Dec 2026: it said it twice); the label stays, empty, as
	# the bar's stretch. A window given a title of its own keeps it.
	if _to_full.is_valid() and _title == "":
		title.text = ""
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_font_size_override("font_size", UITheme.FONT_TITLE)
	title.add_theme_color_override("font_color", UITheme.GOLD)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title)

	# MINIMISE, not close. Over the star chart this window is the second view of a
	# route whose first view is the sky behind it, and what the player wants from
	# the button in its corner is almost always "get the ladder off the stars for a
	# moment", not "throw the map away" — the chart's own Close already takes both
	# down together. So the corner rolls the window up to its title bar and unrolls
	# it again, and the only Close is on the screen that owns the screen.
	_min_btn = Button.new()
	_min_btn.pressed.connect(toggle_minimized)
	title_row.add_child(_min_btn)
	_refresh_min_button()

	# Opened WITHOUT a chart under it — the start picker, or a project with no
	# baked atlas — this panel is the only thing on screen, and a window that can
	# only be rolled up is a window with no way out. There, and only there, it
	# keeps a Close of its own.
	if _atlas == null:
		var close := Button.new()
		close.text = "Close"
		close.tooltip_text = "Close the map."
		close.pressed.connect(_finish)
		title_row.add_child(close)

	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", UITheme.GAP)
	# In the bar, after the title and ahead of the window's own buttons.
	title_row.add_child(tools)
	title_row.move_child(tools, title.get_index() + 1)
	_header_tools = tools

	_dist_label = Label.new()
	_dist_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_dist_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dist_label.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	_dist_label.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	tools.add_child(_dist_label)

	tools.add_child(_zoom_button("−", func(): _set_zoom(_zoom / 1.25)))
	tools.add_child(_zoom_button("+", func(): _set_zoom(_zoom * 1.25)))
	tools.add_child(_zoom_button("Reset", func(): _set_zoom(1.0)))
	if _atlas != null:
		# Put the whole corridor back in frame on the chart behind — the window is
		# a second view of the same route, and it should be able to point at it.
		tools.add_child(_zoom_button("⌖ Frame route", _frame_route))
	elif _offer_chart and not _to_full.is_valid() and MapView.load_drawn_map() != null:
		# Opened without a chart under it: offer to raise one. The start picker gets
		# the offer too now — there is no longer a secret for the sky to give away.
		tools.add_child(_zoom_button("✦ Star chart", _open_atlas))
	return stack

# --- minimise --------------------------------------------------------------

# Roll the window up to its title bar, or unroll it. The panel keeps its position
# and its WIDTH — a title bar that also changed width would move under the cursor
# that just clicked it — and everything below the bar (the tools row, the ladder,
# the legend) is hidden, so the panel shrinks to the bar's own height.
#
# Public so a test, and the Esc key, can do it without a click.
func toggle_minimized() -> void:
	set_minimized(not _minimized)

func set_minimized(value: bool) -> void:
	if value == _minimized or _panel == null or _rows == null:
		return
	_minimized = value
	if _minimized:
		_restore_size = _panel.size
		# The rung card is parked against the window and is a piece of the map, not
		# of the title bar; it goes with the rest of it.
		close_node_card()
	for i in range(1, _rows.get_child_count()):
		var child = _rows.get_child(i)
		if child is Control:
			(child as Control).visible = not _minimized
	if _header_tools != null and is_instance_valid(_header_tools):
		_header_tools.visible = not _minimized
	_refresh_min_button()
	if _minimized:
		# Zero the floor first: a PanelContainer never gives back the size its
		# children once claimed, so the minimum has to be re-asked for with the
		# hidden rows out of the sum.
		_panel.custom_minimum_size = Vector2.ZERO
		var bar: float = _panel.get_combined_minimum_size().y
		_panel.custom_minimum_size = Vector2(_restore_size.x, bar)
		_panel.size = Vector2(_restore_size.x, bar)
	else:
		_panel.custom_minimum_size = Vector2.ZERO
		_panel.size = _restore_size
		_fit_panel()
	_move_panel(_panel.position)

func is_minimized() -> bool:
	return _minimized

func _refresh_min_button() -> void:
	if _min_btn == null or not is_instance_valid(_min_btn):
		return
	# AN UNDERSCORE, not the block glyph drawn for this (U+2581): none of the shipped
	# fonts has that one, so it came off the player's own fonts, or as an empty box
	# on a machine with none (the test bot, 29 Dec 2026).
	_min_btn.text = "▣" if _minimized else "_"
	_min_btn.tooltip_text = ("Unroll the map." if _minimized
		else "Roll the map up to its title bar — it stays where it is, and the chart behind it comes clear.")

func _on_header_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var was: bool = _dragging
		_dragging = (event as InputEventMouseButton).pressed
		# Dropped somewhere new: the chart's idea of which side of the sky is
		# free moves with the window.
		if was and not _dragging and _atlas != null and is_instance_valid(_atlas):
			_atlas.reserve_margins(_reserved_left(), _reserved_right())
	elif event is InputEventMouseMotion and _dragging and _panel != null:
		_move_panel(_panel.position + (event as InputEventMouseMotion).relative)

# How much of the chart this window is covering, per side. Only the side it's
# actually hugging is claimed — a window parked in the middle claims nothing and
# framing just centres as it always did.
func _reserved_left() -> float:
	if _panel == null or _atlas == null:
		return 0.0
	var view_w: float = get_viewport_rect().size.x
	if _panel.position.x + _panel.size.x * 0.5 >= view_w * 0.5:
		return 0.0
	return clampf(_panel.position.x + _panel.size.x + 16.0, 0.0, view_w * 0.65)

func _reserved_right() -> float:
	if _panel == null or _atlas == null:
		return 0.0
	var view_w: float = get_viewport_rect().size.x
	if _panel.position.x + _panel.size.x * 0.5 < view_w * 0.5:
		return 0.0
	return clampf(view_w - _panel.position.x + 16.0, 0.0, view_w * 0.65)

# Keep a dragged panel reachable: its header can never leave the viewport, so it
# can always be grabbed again.
func _move_panel(to: Vector2) -> void:
	if _panel == null:
		return
	var free: Rect2 = ModalScaffold.free_rect(self)
	# The title bar has to stay grabbable AND stay out from under the run's header
	# bar, which is opaque and drawn over this window: a window dragged up to y=0
	# lost the very handle it was dragged by.
	_panel.position = Vector2(
		clampf(to.x, 12.0 - _panel.size.x * 0.6, free.size.x - _panel.size.x * 0.4),
		clampf(to.y, free.position.y, maxf(free.position.y, free.end.y - 46.0)))
	# The card is parked against the window, so it travels with it.
	_place_node_card()

func panel_position() -> Vector2:
	return _panel.position if _panel != null else Vector2.ZERO

# Put the whole corridor back in frame on the chart, in the part of the sky this
# window isn't sitting on.
func _frame_route() -> void:
	if _atlas == null or not is_instance_valid(_atlas):
		return
	_atlas.reserve_margins(_reserved_left(), _reserved_right())
	_atlas.frame_trail()

func _refresh_distance_label() -> void:
	var d: int = shortest_distance()
	if map_data().get("layers", []).is_empty():
		_dist_label.text = "No route from here"
	else:
		# SHORT, because it sits in the title bar beside the title and the zoom
		# buttons, and it is never trimmed: "Optimal path from there" spent its
		# room saying what the window's own title says.
		_dist_label.text = "%s: %s" % [
			"From there" if _preview else "Shortest path",
			Plural.count(d, "step")]

# Build (or rebuild, on zoom) the graph canvas. The drawing is RouteLadder's —
# this only says WHICH route, at what zoom, and what a rung's click means here.
func _build_graph() -> Control:
	_built_room = spread_room()
	return RouteLadder.build(_ladder_cfg())

# A DASH FROM A HUB lists up to 177 games: their covers come in off a loader thread
# (LateCovers) rather than holding the click for two seconds.
var _late := LateCovers.new()

func _late_covers() -> bool:
	return is_inside_tree() and LateCovers.wanted(_all_rows.size())

# This window's model, in the shape RouteLadder reads.
func _ladder_cfg() -> Dictionary:
	if is_ranked():
		# The first column is the offering, so where you stand is the ORIGIN token
		# ahead of it, and no first-column box is "you".
		var cfg: Dictionary = {
			"data": map_data(),
			"current": &"",
			"amulet": _amulet,
			"choice_ids": _choice_ids,
			"zoom": _zoom,
			"preview": false,
			"origin": _current,
			"on_node": func(id: StringName, depth: int): open_node_card(id, depth),
			"room": spread_room(),
			"history": run_history(),
		}
		if _late_covers():
			cfg["ask_cover"] = func(art: TextureRect, game: GameData, done: Callable):
				_late.ask(art, game, get_tree(), done, false)
		cfg.merge(_road_cfg())
		if not _selected.is_empty():
			cfg["focus"] = _selected[0]
		return cfg
	return {
		"data": map_data(),
		"current": _current,
		"amulet": _amulet,
		"choice_ids": _choice_ids,
		"zoom": _zoom,
		"preview": _preview,
		# A preview's road starts from your token (RouteLadder `origin`).
		"origin": GameState.current_game_id if _preview else &"",
		"on_node": func(id: StringName, depth: int): open_node_card(id, depth),
		"room": spread_room(),
		"history": [] if _preview else run_history(),
	}

# THE ROAD BEHIND YOU, for RouteLadder `history`: one {options, chosen} per stop
# of the run's walk (GameState.path_taken / path_offers), the last the game you
# stand on. None when this map is not drawn from where you stand.
const PAST_MOST := 8               # more games than any offering deals

func run_history() -> Array:
	if _current != GameState.current_game_id:
		return []
	var out: Array = []
	for k in range(GameState.path_taken.size()):
		var offered: Array = GameState.path_offers[k] if k < GameState.path_offers.size() else []
		# A stop reached by a big Dash was picked from everything connected to it: 177
		# covers in a column behind you, on every map after it, with the road ahead
		# spread as tall as they are. It shows the game you went to.
		if offered.size() > PAST_MOST:
			offered = [GameState.path_taken[k]]
		out.append({"options": offered.duplicate(), "chosen": GameState.path_taken[k]})
	return out

# The room the map is SIZED TO (RouteLadder `room`): everything the window may
# give it, when the window is on its own. Over the star chart it is none — every
# pixel the window takes there is sky the route is framed in, so the map is drawn
# at its natural size and the window shrinks to it.
func spread_room() -> Vector2:
	if not is_inside_tree() or _panel == null or (_atlas != null and is_instance_valid(_atlas)):
		return Vector2.ZERO
	var c: Vector2 = view_ceiling()
	return Vector2(c.x - LADDER_PAD_X - _list_room(), c.y - _chrome().y)

# The width the ranked list takes beside the map, gap included; none without it.
func _list_room() -> float:
	return LIST_W + UITheme.GAP_LOOSE if is_ranked() else 0.0

# Fly the chart behind to one game on the ladder. Public so a test can ask for
# the same thing a click asks for.
func show_on_chart(id: StringName) -> bool:
	if _atlas == null or not is_instance_valid(_atlas):
		return false
	return _atlas.focus_game(id)

# --- the ranked list -----------------------------------------------------------

func _build_choice_list() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "ChoiceList"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# The bar keeps its lane: a row's proof thumbnail is as tall as it is wide
	# (ProofView.thumb), and under AUTO that loops the layout until it crashes.
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.custom_minimum_size = Vector2(LIST_W, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	scroll.add_child(_list_box)
	_fill_choice_list()
	return scroll

func _fill_choice_list() -> void:
	if _list_box == null or not is_instance_valid(_list_box):
		return
	hide_inspiration()
	for c in _list_box.get_children():
		_list_box.remove_child(c)
		c.queue_free()
	_row_of.clear()
	for row in _all_rows:
		var slot := StringName(row["slot"])
		_row_of[slot] = _choice_row(row)
		_list_box.add_child(_row_of[slot])
	_no_match = null
	if _filter != null:
		_no_match = Label.new()
		_no_match.name = "NoMatch"
		_no_match.text = "No game here matches that."
		_no_match.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
		_list_box.add_child(_no_match)
	_order_rows()

# The rows put in the list's order, the ones it leaves out hidden. The rows
# themselves stand: 177 built again for every letter typed is a second a letter.
func _order_rows() -> void:
	for slot in _row_of:
		(_row_of[slot] as Control).visible = false
	for i in _shown.size():
		var slot := StringName(_shown[i]["slot"])
		var row: Control = _row_of[slot]
		row.visible = true
		_list_box.move_child(row, i)
		(row.find_child("Name", true, false) as Button).text = _row_name(slot)
	if _filter != null:
		_no_match.visible = _shown.is_empty()
		_filter.show_count(_shown.size(), _all_rows.size())

func _row_name(slot: StringName) -> String:
	if _filter != null and not _filter.numbered():
		return node_name(slot)
	for i in _shown.size():
		if StringName(_shown[i]["slot"]) == slot:
			return "%d. %s" % [i + 1, node_name(slot)]
	return node_name(slot)

# A control on the Dash's bar moved: the list, and the map's first column with it.
# The road drawn stays drawn while its game is still on the list, else the list's
# first game's is drawn. A search nothing matches leaves the map as it was.
# Public: the tests set the filter by hand and call it.
func apply_filter() -> void:
	if _filter == null or _list_box == null or not is_instance_valid(_list_box):
		return
	if _search_timer != null:
		_search_timer.stop()
	hide_inspiration()
	_shown = _filter.rows(_all_rows)
	_order_rows()
	(_list_box.get_parent() as ScrollContainer).scroll_vertical = 0
	if _shown.is_empty():
		return
	var was: Array = _ranked
	_ranked = rank_rows(_shown)
	var slots: Array = _ranked.map(func(r): return StringName(r["slot"]))
	if _selected.is_empty() or not slots.has(StringName(_selected[0])):
		select_choice(StringName(_shown[0]["slot"]))
	elif was != _ranked:
		close_node_card()
		_auto_zoomed = false
		_set_zoom(1.0)

# Once the typing stops, as the Collection's search waits.
func _filter_soon() -> void:
	if _search_timer == null:
		_search_timer = Timer.new()
		_search_timer.one_shot = true
		_search_timer.timeout.connect(apply_filter)
		add_child(_search_timer)
	_search_timer.start(SEARCH_DEBOUNCE)

# The rows of `slots` alone, drawn again where they stand: a click changes only the
# row it puts down and the row it picks up, and a Dash can list 170 of them.
func _redraw_rows(slots: Array) -> void:
	if _list_box == null or not is_instance_valid(_list_box):
		return
	hide_inspiration()
	for row in _all_rows:
		var slot := StringName(row["slot"])
		if not slots.has(slot) or not _row_of.has(slot):
			continue
		var old: Control = _row_of[slot]
		var at: int = old.get_index()
		var fresh: Control = _choice_row(row)
		fresh.visible = old.visible
		_list_box.remove_child(old)
		old.queue_free()
		_list_box.add_child(fresh)
		_list_box.move_child(fresh, at)
		_row_of[slot] = fresh

# One offered game: its cover and name (each opens its card, as a box on the map
# does), how far it leaves you, why a longer one is longer, its Shields and its
# pace. The row itself draws that game's road; the drawn one carries Travel.
func _choice_row(row: Dictionary) -> Control:
	var slot := StringName(row["slot"])
	var drawn: bool = _selected.has(slot)
	var color: Color = road_color(slot)
	var steps: int = int(row.get("steps", -1))
	var best: int = best_steps()
	var verb: StringName = StringName(_armed.call()) if _armed.is_valid() else &""
	if verb != &"" and _aim_colors.has(verb) and not (verb == &"bash" and bool(row.get("amulet", false))):
		color = _aim_colors[verb]
	var panel := PanelContainer.new()
	panel.name = "Choice_%s" % slot
	panel.add_theme_stylebox_override("panel", UITheme.flat(
		UITheme.PANEL if drawn else UITheme.BG, 7, 8,
		3 if drawn or verb != &"" else 1, color))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.tooltip_text = _row_tip(slot, drawn)
	panel.gui_input.connect(func(event):
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			click_row(slot))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	panel.add_child(line)

	var game: GameData = GameLoop2.game_at(slot)
	var cover := TextureRect.new()
	cover.name = "Cover"
	# The WHOLE cover (the owner, 15 Dec 2026), at its own 3:4.
	cover.custom_minimum_size = Vector2(60, 80)
	cover.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cover.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if not _late_covers():
		cover.texture = game.cover_image if game != null else null
	elif LateCovers.has_art(game):
		cover.texture = game.cached_cover()
		if cover.texture == null:
			_late.ask(cover, game, get_tree())
	cover.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	cover.tooltip_text = _row_tip(slot, drawn)
	cover.gui_input.connect(func(event):
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			cover.accept_event()
			click_row(slot))
	line.add_child(cover)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	line.add_child(col)
	var name_btn := Button.new()
	name_btn.name = "Name"
	name_btn.text = _row_name(slot)
	name_btn.flat = true
	name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	# The WHOLE name (the owner, 15 Dec 2026): wrapped, never trimmed.
	name_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_btn.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	name_btn.add_theme_color_override("font_color", UITheme.TEXT)
	name_btn.tooltip_text = _row_tip(slot, drawn)
	name_btn.pressed.connect(func(): click_row(slot))
	col.add_child(name_btn)
	# What the card's badges used to say at a glance (the Amulet, a shop, a
	# rift, a repeat's Dash, a Rift Key's roads): one line, from the page.
	var flag: String = String(row.get("flag", ""))
	if flag != "":
		col.add_child(_row_line(flag, row.get("flag_color", UITheme.GOLD),
			String(row.get("flag_tip", "")) if String(row.get("flag_tip", "")) != "" else flag))

	var dist := Label.new()
	dist.name = "Steps"
	if bool(row.get("amulet", false)):
		dist.text = ("🏠 Home — the run ends here" if GameState.carrying_amulet
			else "🏆 The Amulet — the run ends here")
		dist.add_theme_color_override("font_color", UITheme.GOLD)
	elif steps < 0:
		dist.text = "⛔ No route home" if GameState.carrying_amulet else "⛔ No route to the Amulet"
		dist.add_theme_color_override("font_color", UITheme.DANGER)
	elif steps == best:
		dist.text = "★ %s" % Plural.count(steps + 1, "step")
		dist.add_theme_color_override("font_color", UITheme.GOLD)
	else:
		dist.text = "%s · +%d" % [Plural.count(steps + 1, "step"), steps - best]
		dist.add_theme_color_override("font_color", UITheme.TEXT)
	dist.tooltip_text = "Steps from where you stand to the Amulet, this game included."
	dist.mouse_filter = Control.MOUSE_FILTER_PASS
	dist.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
	col.add_child(dist)

	# THE ROW IS THE GAME AND WHAT IT COSTS (the owner, 19 Dec 2026): its name,
	# its badge, its steps, its Shields and Travel. The pressure line and the
	# longer road's reason are gone from it, and the inspiration and its proof
	# come up beside the row on hover (`show_inspiration`).
	var shields: int = int(row.get("shields", 0))
	if shields > 0:
		col.add_child(_row_line("🛡 Gain +%s" % GameState.temp_shields_text(shields),
			row.get("shield_color", UITheme.TEXT), "Selecting it grants %s." % GameState.temp_shields_text(shields)))
	if drawn and _travel.is_valid():
		var go := Button.new()
		go.name = "Travel"
		go.text = "▶ Travel to %s" % node_name(slot)
		go.tooltip_text = "Travel to %s." % node_name(slot)
		go.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		go.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		var idx: int = int(row["index"])
		go.pressed.connect(func(): travel_to(idx, slot))
		col.add_child(go)
	return panel

# WHO INSPIRED WHOM, ON EVERY ROW (the owner, 19 Dec 2026: "put the inspirations
# back in the game choice, that was a big part of the original choice selector,
# where they see the inspiration and then also the proof"). The connection this
# choice would walk — from where the run stands to the row's game — in the
# direction the sheet authored it, and its proof under it, which a click opens
# full size over the map (ProofView, the same thumbnail and view the game card
# and the full map's connection card use). The game card still carries the
# citation; a row carries the claim and the evidence.
#
# THE MAP'S GAMES, as on the card: a transmute paints one game over another's
# spot and leaves the road alone, so the connection is still the original
# pair's, and a row says "Previously" rather than crediting the newcomer.
# Null when there is nothing to say: no edge (a rift, a teleport), or no origin.
const PROOF_ROW_H := 96.0

func inspiration_block(slot: StringName) -> Control:
	var here: GameData = Data.get_game(_current)
	var there: GameData = Data.get_game(slot)
	if here == null or there == null or here.id == there.id:
		return null
	var found: Dictionary = GameData.describe_influence(here, there)
	if found.is_empty():
		return null
	var influencer: GameData = found["from"]
	var influenced: GameData = found["to"]
	var now_here: GameData = GameLoop2.game_at(here.id)
	var now_there: GameData = GameLoop2.game_at(there.id)
	var former: bool = (now_here != null and now_here.id != here.id) \
		or (now_there != null and now_there.id != there.id)
	var box := VBoxContainer.new()
	box.name = "Inspiration"
	box.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	var claim := Label.new()
	claim.name = "Claim"
	claim.text = "🔗 %s%s inspired %s" % ["Previously: " if former else "",
		influencer.display_name, influenced.display_name]
	claim.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	claim.mouse_filter = Control.MOUSE_FILTER_PASS
	claim.tooltip_text = "The connection this choice walks, and who says so."
	claim.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	claim.add_theme_color_override("font_color", Fracture.COLOR if former else UITheme.TEXT_DIM)
	box.add_child(claim)
	if String(found.get("relation", "")).strip_edges() != "":
		var chip := Label.new()
		chip.text = "SEQUEL / SAME DEVELOPERS"
		chip.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
		chip.add_theme_color_override("font_color", UITheme.GOLD)
		box.add_child(chip)
	var proof: Control = ProofView.thumb(influencer.id, influenced.id, PROOF_ROW_H,
		func(tex: Texture2D, video: VideoStream): open_proof(tex, video))
	if proof != null:
		box.add_child(proof)
	return box

# THE HOVER CARD: the row's inspiration in a box of its own, level with the row
# and against the list's right edge, over the map. It stays up while the mouse
# is on the row OR in the box, so the proof in it can be reached and clicked; it
# goes once the mouse has left both. A row with no influence on record shows none.
const HOVER_CARD_W := 320.0
const HOVER_GRACE := 0.15
var _hover_card: Control = null
var _hover_slot: StringName = &""
# When the box goes if the mouse stays off both, in msec; -1 while it is on one.
var _leave_at: int = -1

func hover_card() -> Control:
	return _hover_card if _hover_card != null and is_instance_valid(_hover_card) else null

# Public: what hovering a row does, for the tests.
func show_inspiration(slot: StringName) -> Control:
	# Asked every frame the mouse rests on a row (`_process`): answered once, a
	# row with no influence included, whose answer is no box.
	if _hover_slot == slot:
		return hover_card()
	hide_inspiration()
	_hover_slot = slot
	var block: Control = inspiration_block(slot)
	var row: Control = _list_box.find_child("Choice_%s" % slot, false, false) \
		if _list_box != null and is_instance_valid(_list_box) else null
	if block == null or row == null:
		if block != null:
			block.free()
		return null
	var card := PanelContainer.new()
	card.name = "InspirationCard"
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override("panel", UITheme.flat(UITheme.BG_DEEP, 7, 10, 2, road_color(slot)))
	card.custom_minimum_size = Vector2(HOVER_CARD_W, 0)
	card.add_child(block)
	add_child(card)
	_hover_card = card
	_hover_slot = slot
	_place_hover_card.call_deferred(row)
	return card

func _place_hover_card(row: Control) -> void:
	var card: Control = hover_card()
	if card == null or row == null or not is_instance_valid(row):
		return
	card.size = card.get_combined_minimum_size()
	var list: Control = _list_box.get_parent() as Control
	var r: Rect2 = row.get_global_rect()
	var x: float = (list.get_global_rect().end.x if list != null else r.end.x) + UITheme.GAP
	var view: Rect2 = get_viewport_rect()
	var y: float = clampf(r.position.y, view.position.y + UITheme.GAP,
		maxf(view.position.y + UITheme.GAP, view.end.y - card.size.y - UITheme.GAP))
	card.global_position = Vector2(minf(x, view.end.x - card.size.x - UITheme.GAP), y)

func hide_inspiration() -> void:
	if hover_card() != null:
		_hover_card.queue_free()
	_hover_card = null
	_hover_slot = &""
	_leave_at = -1

# WHAT THE MOUSE IS ON, asked of the viewport every frame rather than heard from
# `mouse_entered`: a row's name button and the box's proof stop the mouse, and a
# Control whose child stops it never hears it arrive. On a row: that row's box.
# In the box: it stays. Off both for HOVER_GRACE: it goes — the gap between the
# row and the box is crossed in that moment.
func _process(_delta: float) -> void:
	if _list_box == null or not is_instance_valid(_list_box) or not is_visible_in_tree():
		return
	var slot: StringName = &""
	var in_card: bool = false
	var n: Node = get_viewport().gui_get_hovered_control()
	while n != null and n != self:
		if n == _hover_card:
			in_card = true
			break
		if n.get_parent() == _list_box and String(n.name).begins_with("Choice_"):
			slot = StringName(String(n.name).trim_prefix("Choice_"))
			break
		n = n.get_parent()
	if slot != &"":
		_leave_at = -1
		show_inspiration(slot)
	elif in_card:
		_leave_at = -1
	elif hover_card() != null:
		if _leave_at < 0:
			_leave_at = Time.get_ticks_msec() + int(HOVER_GRACE * 1000.0)
		elif Time.get_ticks_msec() >= _leave_at:
			hide_inspiration()

# The proof full size over the map. Any click, or Escape, puts it away.
var _proof_view: Control = null

func open_proof(tex: Texture2D, video: VideoStream = null) -> Control:
	close_proof()
	hide_inspiration()
	_proof_view = ProofView.overlay(self, null if video != null else tex, video,
		tex.get_size(), GameChoiceModal.VIEW_MARGIN, close_proof)
	return _proof_view

func close_proof() -> void:
	if _proof_view != null and is_instance_valid(_proof_view):
		_proof_view.queue_free()
	_proof_view = null

# A CLICK ON A ROW, anywhere on it (the owner, 17 Dec 2026: "if the player clicks
# on the game on the left that isn't already selected, it should show the other
# paths. right now it opens the game thing"):
#   • a verb armed (Bash, Transmute)  -> that row is its aim (the page fires it);
#   • a row whose road is not drawn   -> draw its road, nothing else;
#   • the row whose road IS drawn     -> open this map's own card on that game,
#     beside its box (the page's full card would open on a layer under this one).
# Public: it is what a click does, for the tests.
func click_row(slot: StringName) -> void:
	var row: Dictionary = row_for(slot)
	if row.is_empty():
		return
	var idx: int = int(row.get("index", -1))
	if _armed.is_valid() and StringName(_armed.call()) != &"" and _open_game.is_valid():
		_open_game.call(idx)
		return
	if not _selected.has(slot):
		select_choice(slot)
		return
	open_node_card(slot, 0)

func _row_tip(slot: StringName, drawn: bool) -> String:
	if _armed.is_valid() and StringName(_armed.call()) == &"bash":
		return "⛏ Bash %s." % node_name(slot)
	if _armed.is_valid() and StringName(_armed.call()) == &"transmute":
		return "⚗ Transmute %s." % node_name(slot)
	return ("%s — click for the details." % node_name(slot)) if drawn \
		else ("Draw %s's road on the map." % node_name(slot))

func _row_line(text: String, color: Color, tip: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	l.add_theme_color_override("font_color", color)
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	Cosmetics.apply_glyph(l)
	return l

# What a node is called on this map. Every rung is named as itself, the Amulet
# included — the start picker used to draw the destination unnamed and no longer
# does.
func node_name(id: StringName) -> String:
	return RouteLadder.node_name(id)

# ---------------------------------------------------------------------------
# The node card
#
# A box is a cover and a clipped name, which is all a map should be and nowhere
# near enough to decide anything on. Clicking one opens this: the game's cover,
# where it sits on this route, what you have already done there, and the one
# thing only a map can do about it — find it on the chart. It floats beside the
# window and follows it when the window is dragged.
# ---------------------------------------------------------------------------

# RouteLadder owns the width: facts beside a cover need it on every map.
const CARD_W := RouteLadder.NODE_CARD_W
const CARD_GAP := 12.0

# Open the card on one box. `depth` is which column it is in, which is what its
# role line ("You are here.") is read from.
# Public so a test can ask for exactly what a click asks for.
func open_node_card(id: StringName, depth: int = 0) -> Control:
	close_node_card()

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.BG_DEEP, 0.98), 8, 12, 2, UITheme.GOLD))
	card.custom_minimum_size = Vector2(CARD_W, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	_node_card = card
	_node_card_id = id
	_node_card_at = _box_rect(id, depth)
	add_child(card)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_child(scroll)
	# A ScrollContainer hands its child the full width and draws the scrollbar over
	# it, so right-aligned values need the bar's width kept clear of them.
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_right", 14)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inset)
	# The facts and the picture are RouteLadder's — the popup a game card opens
	# draws the same card off the same builder, and two views of one game must not
	# write their own copy of it. What belongs to THIS window is the route it is a
	# window on (which rung, how far to go) and the two things only a map can do.
	var facts: Array = []
	var left: int = RunGraph.route_length(id, _amulet)
	if left >= 0:
		facts.append(["From here to the Amulet", Plural.count(left, "step")])

	var actions: Array = []
	# An offered game's card can take you there, as its row can.
	if is_ranked() and _travel.is_valid() and not row_for(id).is_empty() and depth == 0:
		var idx: int = int(row_for(id)["index"])
		actions.append({"text": "▶  Travel to %s" % node_name(id),
			"action": func(): travel_to(idx, id)})
	if _atlas != null and is_instance_valid(_atlas):
		actions.append({"text": "✦  Find it on the star chart",
			"action": func(): show_on_chart(id)})

	var box := RouteLadder.node_card_body({
		"id": id,
		"name": node_name(id),
		"role": _node_role_text(id, depth),
		"facts": facts,
		"actions": actions,
		"on_close": Callable(self, "close_node_card"),
	})
	box.custom_minimum_size = Vector2(CARD_W - 54.0, 0)
	inset.add_child(box)
	_node_card_body = box

	_place_node_card()
	# And again once Godot has laid the contents out. Until it has, the card's
	# ScrollContainer reports almost no height of its own, and a card sized from
	# that opened as a 250px sliver with its facts and its buttons scrolled out of
	# sight below the fold.
	_place_node_card.call_deferred()
	return card

# Where the clicked box is on screen, so its card opens BESIDE IT (the owner,
# 17 Dec 2026: "make sure the popup appears next to it and not randomly to the
# side"). A game inside a bundle's page answers with the bundle's box; anything
# with no box of its own (your token, a stop behind you) gives an empty rect, and
# the card is parked beside the window as before.
func _box_rect(id: StringName, depth: int) -> Rect2:
	if _canvas_holder == null or not is_instance_valid(_canvas_holder):
		return Rect2()
	var want: String = RouteLadder.node_key(depth, id)
	for c in _canvas_holder.get_children():
		if not (c is Control):
			continue
		if String(c.get_meta("route_key", "")) == want:
			return (c as Control).get_global_rect()
		if c.has_method("games"):
			var list: Array = c.games()
			if list.has(String(id)) or list.has(id):
				return (c as Control).get_global_rect()
	return Rect2()

func close_node_card() -> void:
	if _node_card != null and is_instance_valid(_node_card):
		_node_card.queue_free()
	_node_card = null
	_node_card_id = &""
	_node_card_body = null
	_node_card_at = Rect2()

# Which rung this is, in words.
func _node_role_text(id: StringName, depth: int) -> String:
	# A stop on the road behind you (RouteLadder.past_box: depth -N is game N).
	if depth < 0:
		return "Game %d of this run." % -depth
	if id == _current and depth == 0:
		return "Where you'd be standing." if _preview else "You are here."
	if id == _amulet:
		return ("Home — arriving here with the Amulet wins the run."
			if GameState.carrying_amulet else "The Amulet — the end of the run.")
	if is_ranked() and id == _current:
		return "Where you are standing: this road comes back through it."
	if _choice_ids.has(id):
		return "Offered right now — you can take this one next."
	if not _preview and GameState.visited_games.has(id):
		return "You have already been here this run."
	# An ordinary rung needs no line: the map it was clicked on already says it is
	# on the road.
	return ""

# Park the card beside the window: to its right if the viewport has room there,
# otherwise to its left, and always fully on screen.
func _place_node_card() -> void:
	if _node_card == null or not is_instance_valid(_node_card) or _panel == null:
		return
	# The room below the run's header bar, which is drawn over this card too.
	var free: Rect2 = ModalScaffold.free_rect(self)
	# Sized against the CONTENTS, not against the panel: the ScrollContainer
	# between them reports no height of its own, and asking the panel gives the
	# sliver instead of the card.
	var want: float = 320.0
	if _node_card_body != null and is_instance_valid(_node_card_body):
		want = _node_card_body.get_combined_minimum_size().y + 34.0
	var h: float = clampf(want, 240.0, maxf(240.0, free.size.y - 40.0))
	_node_card.size = Vector2(CARD_W, h)
	if _node_card_at.has_area():
		# BESIDE THE BOX: to its right if the screen has room, else to its left;
		# level with its top, kept on screen and under the header bar.
		var box: Rect2 = _node_card_at
		var gx: float = box.end.x + CARD_GAP
		if gx + CARD_W > free.end.x - 8.0:
			gx = box.position.x - CARD_W - CARD_GAP
		gx = clampf(gx, free.position.x + 8.0, maxf(free.position.x + 8.0, free.end.x - CARD_W - 8.0))
		var gy: float = clampf(box.position.y, free.position.y + 8.0,
			maxf(free.position.y + 8.0, free.end.y - h - 8.0))
		var origin: Vector2 = Vector2.ZERO
		var parent := _node_card.get_parent() as CanvasItem
		if parent is Control:
			origin = (parent as Control).get_global_rect().position
		_node_card.position = Vector2(gx, gy) - origin
		return
	var right: float = _panel.position.x + _panel.size.x + CARD_GAP
	var x: float = right if right + CARD_W <= free.size.x - 8.0 \
		else _panel.position.x - CARD_W - CARD_GAP
	var top: float = free.position.y + 8.0
	_node_card.position = Vector2(
		clampf(x, 8.0, maxf(8.0, free.size.x - CARD_W - 8.0)),
		clampf(_panel.position.y + 24.0, top, maxf(top, free.end.y - h - 8.0)))

# The card's own furniture — facts, headings, buttons — lives on RouteLadder
# beside the card builder that uses it (RouteLadder.card_fact and friends).

func _zoom_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	b.pressed.connect(cb)
	return b

# Open the Atlas framed on this run's route. The corridor modal stays open
# underneath, so closing the star chart drops the player straight back here.
func _open_atlas() -> void:
	if _layer == null:
		return
	var atlas := MapView.open(_layer)
	atlas.frame_trail.call_deferred()

func _set_zoom(z: float) -> void:
	_zoom = clampf(z, 0.4, 2.5)
	# A REDRAW TURNS A HOP BACK. Rebuilding frees the token the hop is moving,
	# and a hop that went on would pick a game the player has just clicked away
	# from (another row) or simply resized past.
	cancel_hop()
	if _canvas_holder != null:
		var scroller := _canvas_holder.get_parent()
		_canvas_holder.queue_free()
		_canvas_holder = _build_graph()
		scroller.add_child(_canvas_holder)
		# Same story as the first build: the new ladder inflates the window on the
		# way in, and only a pass after the layout puts it back.
		_settle.call_deferred()

# Everything that can only be done once the window has been laid out: put it back
# to the size it is supposed to be, fit the route into it the first time, and
# point the chart underneath at the same route.
func _settle() -> void:
	if _panel == null or not is_inside_tree():
		return
	_fit_panel()
	# Opening on a route too big for the window: shrink the ladder until the whole
	# thing is visible, rather than handing the player a scrollbar and a quarter
	# of their route. Only on the way in — after that the zoom is theirs.
	if not _auto_zoomed:
		_auto_zoomed = true
		# Alone, the map is sized to the window's room, which is only known now:
		# build it once more at the zoom it has. Over the chart it is drawn at its
		# natural size, so shrink it until the whole route fits.
		# (Already built to that room, there is nothing to build again.)
		if spread_room() != Vector2.ZERO:
			var stale: bool = not spread_room().is_equal_approx(_built_room)
			if stale:
				_set_zoom(_zoom)
			_refit_after_layout()
			if not stale:
				_show_origin()
			return
		var fit: float = _fit_zoom()
		if fit < 0.995:
			_set_zoom(fit)          # rebuilds, and settles again behind it
			_refit_after_layout()
			return
		_unbend()
	if _atlas != null and is_instance_valid(_atlas):
		_frame_route()
	_show_origin()

# A ranked map tall enough to scroll opens on YOUR TOKEN, not on its top edge: it
# stands halfway down a stage as tall as the widest step, which on a route with a
# dozen games in one step is below the window.
func _show_origin() -> void:
	_next_frame(_show_origin_now)

func _show_origin_now() -> void:
	if not is_inside_tree() or _canvas_holder == null or not is_instance_valid(_canvas_holder):
		return
	RouteLadder.scroll_to_you(_canvas_holder.get_parent() as ScrollContainer, _canvas_holder)

# THE ROUTE IS FITTED BEFORE THE WINDOW HAS FINISHED LAYING OUT. The room it is
# fitted to is the window's ceiling less its furniture (_chrome), and furniture
# that wraps (the preview's note, the ranked list's rows) is measured at the
# width the window has THEN, which is the inflated one this whole dance exists
# to undo; once the window is put back to size, it can wrap onto more rows and
# take height the route had already been given. (The old Journey line, every
# game behind you by name, did exactly that until it was taken out on 15 Dec
# 2026 — the road behind you is drawn on the map itself now.)
#
# So once the window HAS laid out, look again: alone, build the route once more to
# the room there really is; over the chart, or if the room still cannot take it,
# shrink. Each pass a frame later, so it measures a laid-out window.
func _refit_after_layout() -> void:
	_refit_pass = 0
	_next_frame(_refit_step)

# One frame apart, a pass at a time, each through _next_frame rather than an
# await: the page can take this map down between two frames, and a coroutine
# waiting on the tree would wake inside a freed object. A callable bound to a
# freed node is simply dropped.
var _refit_pass: int = 0
# The room the map on screen was sized to (`spread_room` when it was built).
var _built_room: Vector2 = Vector2.ZERO

func _next_frame(cb: Callable) -> void:
	if is_inside_tree() and not get_tree().process_frame.is_connected(cb):
		get_tree().process_frame.connect(cb, CONNECT_ONE_SHOT)

func _refit_step() -> void:
	if is_hopping():
		return              # a redraw would turn the hop back; the zoom is settled enough
	if _refit_pass >= REFIT_PASSES or not _refit_once(_refit_pass):
		_unbend()
		return
	_refit_pass += 1
	_next_frame(_refit_step)

# One refit pass; false when there is nothing left to do.
func _refit_once(i: int) -> bool:
	if not is_inside_tree() or _canvas_holder == null or _scroller == null or _minimized:
		return false
	var ladder: Vector2 = _ahead(_canvas_holder)
	var room: Vector2 = _scroller.size
	if ladder.x <= room.x + 1.0 and ladder.y <= room.y + 1.0:
		return false
	if i == 0 and spread_room() != Vector2.ZERO \
			and not spread_room().is_equal_approx(_built_room):
		_set_zoom(_zoom)        # the room is measured afresh in the rebuild
		return true
	if _zoom <= FIT_ZOOM_MIN + 0.001:
		return false
	var fit: float = RouteLadder.fit_zoom(ladder, room, _zoom, FIT_ZOOM_MIN, FIT_SLACK)
	_set_zoom(maxf(FIT_ZOOM_MIN, minf(fit, _zoom - 0.02)))
	return true

# NO BENT ARROWS AT THE ZOOM IT OPENS ON (the owner, 17 Dec 2026). An arrow that
# would cross a box it does not start or end at is bent round it
# (RouteLadder.route_around), and at a large zoom the boxes fill their columns
# and leave the straight lines nowhere to go. So the opening zoom keeps stepping
# down while any arrow is bent, to UNBEND_ZOOM_MIN at most — past that the boxes
# are too small to read and a bend is the better deal. Only on the way in; the
# − / + after that are the player's.
const UNBEND_ZOOM_MIN := 0.45
const UNBEND_STEP := 0.88

func has_bent_arrows() -> bool:
	return bent_arrow_count() > 0

func bent_arrow_count() -> int:
	if _canvas_holder == null or not is_instance_valid(_canvas_holder):
		return 0
	return _bends_in(_canvas_holder)

static func _bends_in(canvas: Control) -> int:
	var segs = canvas.get("segments")
	if not (segs is Array):
		return 0
	var n: int = 0
	for seg in segs:
		if seg is Array and (seg as Array).size() > 4 and seg[4] is PackedVector2Array \
				and (seg[4] as PackedVector2Array).size() > 2:
			n += 1
	return n

# Steps down while that straightens arrows, and settles on the LARGEST zoom with
# the fewest bends: a bend no zoom can straighten (a stub out of your token past a
# game in the same column) is not worth shrinking the whole map for.
#
# TRIED ON PAPER (RouteLadder `measure`), then drawn once at the zoom that won.
# Each step used to be the whole map built again, a frame apart: the map was seen
# shrinking, and a Dash from a hub took four seconds over it (the test bot,
# 29 Dec 2026).
func _unbend() -> void:
	if not is_inside_tree() or _minimized or _canvas_holder == null or is_hopping():
		return
	var best_n: int = bent_arrow_count()
	if best_n == 0:
		return
	var best: float = _zoom
	var z: float = _zoom
	var cfg: Dictionary = _ladder_cfg()
	cfg["measure"] = true
	while best_n > 0 and z > UNBEND_ZOOM_MIN + 0.001:
		z = maxf(UNBEND_ZOOM_MIN, z * UNBEND_STEP)
		cfg["zoom"] = z
		var canvas: Control = RouteLadder.build(cfg)
		var n: int = _bends_in(canvas)
		canvas.free()
		if n < best_n:
			best_n = n
			best = z
	if not is_equal_approx(_zoom, best):
		_set_zoom(best)

# Size the window to what is inside it — and, more to the point, size it OURSELVES.
#
# A PanelContainer grows to whatever its children claim while they are being
# added, and it never gives that back. The five-step ladder below measures
# 1090x668, and a panel that simply accepted those numbers came out 1787px tall:
# most of it off the bottom of the screen, its legend and half its rungs
# unreachable, and the route still clipped. So the window takes the sensible box
# (PANEL_SIZE, or what the viewport allows), gives the ladder whatever is left
# after the header, the note and the legend, and lets the ScrollContainer handle
# the remainder.
#
# It still SHRINKS to a small ladder: a single-file route down one column doesn't
# need 760px of chart hidden behind it, and over the star chart every pixel this
# window doesn't take is sky the route can be framed in.
#
# ONE SIZE, WHATEVER IS IN IT (the owner, 17 Dec 2026: "make sure the module has a
# fixed size, shrinking the map view changes the size of the popup"). It used to
# shrink to a small ladder, so a − press, a narrower road or another row clicked
# resized the window under the mouse. Alone it is now always its ceiling; over
# the star chart (which frames the route in what the window leaves) it still
# fits the route, since there the window's size is sky.
func _fit_panel() -> void:
	if _panel == null or _canvas_holder == null or _rows == null:
		return
	# Rolled up, the window IS its title bar; sizing it to a ladder nobody can see
	# would unroll it behind the player's back.
	if _minimized:
		return
	var ceiling: Vector2 = view_ceiling()
	var want: Vector2 = ceiling
	if _atlas != null and is_instance_valid(_atlas):
		var chrome: Vector2 = _chrome()
		var ladder: Vector2 = _ahead(_canvas_holder)
		# Height stacks (the rows sit under each other); width overlays (the widest
		# row wins, and the ladder needs its margins on top of its own width).
		want = Vector2(
			clampf(maxf(chrome.x, ladder.x + LADDER_PAD_X + _list_room()), 380.0, ceiling.x),
			clampf(chrome.y + ladder.y, 280.0, ceiling.y))
	want = want.ceil()             # whole pixels, so the border doesn't blur
	_panel.custom_minimum_size = want
	_panel.size = want
	# Resizing can leave the window hanging off the screen; the header must stay
	# grabbable.
	_move_panel(_panel.position)

# The biggest box the window is allowed to be: PANEL_SIZE, or whatever the
# viewport leaves once VIEW_MARGIN is kept clear of it — and never so small that
# the ladder has nowhere to go. Public, because it is also what the fit-zoom
# measures the route against and what a test checks the window against.
func view_ceiling() -> Vector2:
	var free: Vector2 = ModalScaffold.free_rect(self).size
	return Vector2(
		minf(PANEL_SIZE.x, maxf(360.0, free.x - VIEW_MARGIN.x)),
		minf(PANEL_SIZE.y, maxf(280.0, free.y - VIEW_MARGIN.y)))

# The window minus the ladder: header, note, journey, legend, and every margin,
# separator and border around them. Measured rather than tallied by hand — the
# ScrollContainer reports no minimum of its own, so zeroing the panel's floor and
# asking it what it needs gives exactly the non-ladder part.
func _chrome() -> Vector2:
	var was: Vector2 = _panel.custom_minimum_size
	_panel.custom_minimum_size = Vector2.ZERO
	var chrome: Vector2 = _panel.get_combined_minimum_size()
	_panel.custom_minimum_size = was
	return chrome

# The zoom at which the whole route fits the window, capped at 1.0 (never blow a
# short route up) and floored at FIT_ZOOM_MIN (never shrink it past legible).
#
# Measured against the room the window is ALLOWED to give the ladder rather than
# against the scroll area's current size — the scroll area is whatever the last
# layout pass made it, which on the first build is the inflated one this whole
# dance exists to undo.
# The map's size less the road behind you, which is scrolled back to rather than
# fitted (RouteLadder.GraphCanvas.ahead_size).
static func _ahead(canvas: Control) -> Vector2:
	if canvas != null and canvas.has_method("ahead_size"):
		return canvas.ahead_size()
	return canvas.custom_minimum_size if canvas != null else Vector2.ZERO

func _fit_zoom() -> float:
	if _canvas_holder == null:
		return 1.0
	var ceiling: Vector2 = view_ceiling()
	var room := Vector2(ceiling.x - LADDER_PAD_X - _list_room(), ceiling.y - _chrome().y)
	# `ladder` is measured at the CURRENT zoom, so RouteLadder scales it from there.
	return RouteLadder.fit_zoom(_ahead(_canvas_holder), room, _zoom,
		FIT_ZOOM_MIN, FIT_SLACK)

# TRAVEL, SEEN (the owner, 15 Dec 2026): your token walks the road from where you
# stand into the chosen game's cover, and only then is the game picked — the pick
# itself is the page's own `pick`, unchanged and undelayed in what it does, so the
# turn order (docs/turn-order.md) is untouched. Instant with no window to see it
# in (a headless run: the suite, the bot), or when the map has no token or box.
func travel_to(idx: int, slot: StringName) -> void:
	if _hopping or not _travel.is_valid():
		return
	var mark: Control = null
	var target: Control = null
	if _canvas_holder != null and is_instance_valid(_canvas_holder):
		var origin: Node = _canvas_holder.get_node_or_null("Origin")
		if origin != null:
			mark = origin.get_node_or_null("PlayerMark") as Control
		for c in _canvas_holder.get_children():
			if c is Control and String(c.get_meta("route_key", "")) == RouteLadder.node_key(0, slot):
				target = c
	if mark == null or target == null or not is_inside_tree() \
			or (DisplayServer.get_name() == "headless" and not animate_headless):
		_travel.call(idx)
		return
	_hopping = true
	var origin_node: Control = mark.get_parent() as Control
	var cover: Control = target.get_node_or_null("Frame") as Control
	var aim: Rect2 = Rect2(target.position, target.size)
	if cover != null:
		aim = Rect2(target.position + cover.position, cover.size)
	# The token's own coordinates are its holder's; the cover's are the canvas's.
	# The character lands where it stands on yours: the same spot on the new cover.
	var own: Control = origin_node.get_node_or_null("Frame") as Control
	var rel: Vector2 = (mark.position - own.position) if own != null else (aim.size - mark.size) * 0.5
	var to: Vector2 = aim.position + rel - origin_node.position
	var from: Vector2 = mark.position
	var z: int = mark.z_index
	mark.z_index = 10
	mark.pivot_offset = mark.size * 0.5
	_hop_undo = func() -> void:
		if is_instance_valid(mark):
			mark.position = from
			mark.scale = Vector2.ONE
			mark.z_index = z
	_show_hop_bar(true)
	var tw := create_tween()
	_hop_tween = tw
	# A hop: along the road with a lift in the middle, landing a touch large.
	tw.tween_method(func(t: float):
		if not is_instance_valid(mark):
			return
		mark.position = from.lerp(to, t) + Vector2(0.0, -28.0 * sin(PI * t))
		mark.scale = Vector2.ONE * (1.0 + 0.18 * sin(PI * t)),
		0.0, 1.0, HOP_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(0.12)
	tw.tween_callback(func():
		_hopping = false
		_hop_tween = null
		_show_hop_bar(false)
		_travel.call(idx))

func is_hopping() -> bool:
	return _hopping

# TURN BACK: the hop stops, the token is put back on your game, and nothing is
# picked — the pick is the hop's last step, so a hop that never lands has
# changed nothing.
func cancel_hop() -> void:
	if not _hopping:
		return
	if _hop_tween != null and _hop_tween.is_valid():
		_hop_tween.kill()
	_hop_tween = null
	_hopping = false
	if _hop_undo.is_valid():
		_hop_undo.call()
	_hop_undo = Callable()
	if _peeking != null and is_instance_valid(_peeking) and _peeking.has_method("close"):
		_peeking.close()
	_peeking = null
	_show_hop_bar(false)

# A LOOK AT THE INVENTORY MID-HOP: the hop holds where it is while the full
# inventory is open and carries on when it closes. Nothing to look at without
# a page that can open one (options.inventory).
func peek_inventory() -> Node:
	if not _hopping or not _peek.is_valid():
		return null
	if _peeking != null and is_instance_valid(_peeking):
		return _peeking
	var inv: Node = _peek.call()
	if inv == null:
		return null
	_peeking = inv
	if _hop_tween != null and _hop_tween.is_valid():
		_hop_tween.pause()
	if inv.has_signal("closed"):
		inv.closed.connect(func():
			_peeking = null
			if _hop_tween != null and _hop_tween.is_valid():
				_hop_tween.play())
	return inv

func hop_is_held() -> bool:
	return _hop_tween != null and _hop_tween.is_valid() and not _hop_tween.is_running()

# Stay and Inventory, in the bar for as long as the hop runs, in place of the
# zoom buttons (a zoom would rebuild the map under the moving token).
func _show_hop_bar(on: bool) -> void:
	if _hop_bar != null and is_instance_valid(_hop_bar):
		_hop_bar.queue_free()
	_hop_bar = null
	if _header_tools == null or not is_instance_valid(_header_tools):
		return
	for c in _header_tools.get_children():
		if c != _dist_label:
			(c as CanvasItem).visible = not on
	if not on:
		return
	var bar := HBoxContainer.new()
	bar.name = "HopBar"
	bar.add_theme_constant_override("separation", UITheme.GAP)
	var stay := Button.new()
	stay.name = "Stay"
	stay.text = "Stay  (Esc)"
	stay.tooltip_text = "Turn back — nothing is picked."
	stay.pressed.connect(cancel_hop)
	bar.add_child(stay)
	if _peek.is_valid():
		var look := Button.new()
		look.name = "Inventory"
		look.text = "Inventory  (Tab)"
		look.tooltip_text = "Hold the hop and look at your inventory; it carries on when you close it."
		look.pressed.connect(func(): peek_inventory())
		bar.add_child(look)
	_header_tools.add_child(bar)
	_hop_bar = bar

func _unhandled_input(event: InputEvent) -> void:
	if _proof_view != null and is_instance_valid(_proof_view) and event.is_action_pressed("ui_cancel"):
		close_proof()
		get_viewport().set_input_as_handled()
		return
	if not _hopping or (_peeking != null and is_instance_valid(_peeking)):
		return
	if event.is_action_pressed("ui_cancel"):
		cancel_hop()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("backpack"):
		if peek_inventory() != null:
			get_viewport().set_input_as_handled()

func _finish() -> void:
	close_node_card()
	finished.emit()
	# Only this window goes: whatever it was floating over (the star chart) is a
	# screen in its own right and closes on its own terms.
	queue_free()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
