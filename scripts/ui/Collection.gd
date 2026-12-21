class_name Collection
extends Control

# Compendium / collection viewer. A self-contained full-screen modal (dim +
# centered panel) opened from the main menu. Built entirely in code so it has no
# scene-file dependencies, and runs PROCESS_MODE_ALWAYS so it works while paused.
#
# The compendium mirrors the games-first (2.0) content that actually ships in the
# run now — the 2.0 item/character/enemy/scroll sets, not the archived combat
# sheets. Tabs:
#   Games      — the roguelike catalog (influence graph) + lifetime stats.
#   Items      — every 2.0 ItemData (data/items2.0), grid + detail panel.
#   Curses     — every curse (data/curses2.0), a tab of its OWN rather than a
#                Loot sub-tab (the owner, 15 Nov 2026: "some curses in the future
#                won't be loot"). Today's are all cards in the pack.
#   Players    — every PlayerData (data/players): the first pick of a run, its
#                mechanics and its Fracture ladder. All shown; a locked one says
#                what unlocks it.
#   Characters — every 2.0 CharacterData (data/characters2.0), grid + detail.
#   Enemies    — the normal goal-enemies (data/enemies2.0), grid + detail.
#   Bosses     — the boss roster (data/bosses2.0), grid + detail.
#   Loot       — the consumables (§4.3), under one tab with a sub-tab each:
#                Scrolls (data/scrolls2.0) and Pills (data/pills2.0), both as the
#                revealed reference. They are one tab because they are one thing
#                to the run — one 50/50 payout, one nine-piece pack, one window —
#                and two top-level tabs said the opposite.
#   Objects    — every 2.0 object (data/objects2.0), grid + detail: the machines
#                and what each of their buttons costs.
#   Events     — every 2.0 event (data/events2.0), grid + detail: what it asks,
#                what each answer does, and where on the map it can appear.
#   Locations  — every location (data/locations), all shown — a location is dealt,
#                not found, so there is nothing to discover: art, what it does on
#                arrival / while there / on its card, its tag lean, and the
#                enemies and loot that lean favours.
#
# A character's detail is a fixed header (portrait, name, game, rank) over three
# sub-pages — Overview, Progress, Games — each section in its own card.

# LOCATIONS and PLAYERS are last in the enum (indexes nothing else moves for), not
# in the bar: Players sits right before Characters there (the owner, 15 Nov 2026).
enum Tab { GAMES, ITEMS, CHARACTERS, ENEMIES, BOSSES, LOOT, EVENTS, OBJECTS, SHOPKEEPERS, LOCATIONS, PLAYERS, CURSES }

# Which half of the Loot tab is showing. A sub-tab rather than a filter chip
# because the two sets share nothing but the pack they end up in: a scroll has a
# reference and one effect, a pill has two doses and no art of its own.
const LOOT_SCROLLS := "scrolls"
const LOOT_PILLS := "pills"
const LOOT_POTIONS := "potions"
const LOOT_CARDS := "cards"
const LOOT_WANDS := "wands"
# The pack's other pieces (docs/loot-passives.md): trinkets (§1), bags (§6) and
# weapons (§12), plus the evolutions that turn one weapon into another (§13).
const LOOT_TRINKETS := "trinkets"
const LOOT_BAGS := "bags"
const LOOT_WEAPONS := "weapons"
const LOOT_EVOLUTIONS := "evolutions"

const GAME_TYPE_NAMES := ["Action", "Strategy", "Deckbuilder", "Traditional"]
const GAME_STATUS_OPTIONS := [
	["All", "all"], ["Completed", "completed"],
	["Not Completed", "uncompleted"], ["Amulet Won", "amulet"],
]
const ITEM_KIND_NAMES := ["Passive", "Triggered", "Usable", "Weapon", "Scaling", "Pickup", "Charged"]

const ACCENT := UITheme.ACCENT
const PANEL_BG := Color(UITheme.BG_DEEP, 0.62)
const CELL_BG := Color(UITheme.BG, 0.95)

const ENEMY_TIER_NAMES := ["Low", "Medium", "High", "Insane"]

# Artwork sizes in the right-hand DETAIL panel. Deliberately larger than the grid
# cells' thumbnails — the detail pane is where you actually look at the art, and
# the pane is sized to carry the biggest of them (DETAIL_PANEL_W, whose content
# width is 248px).
const DETAIL_ITEM_SIZE := 132
# The Games tab's cover in the detail pane, and it is HALF what it was (240). A
# box-art at 240 wide is 320 tall, which was the whole first screen of the pane —
# so every fact about a game, the year included, opened below the fold. At 120 it
# is still a cover you can recognise across a room, and it stands beside the name
# rather than over it, which is where the rest of the height came back from.
#
# Every OTHER tab's art is untouched (DETAIL_ITEM_SIZE and the two below): they
# are 132-176px square, they were never what pushed a page down, and an item you
# opened the pane to look at is the one thing that should not shrink.
const GAME_DETAIL_COVER := 120
# The least room the game's logo (LogoProgress) asks for beside the cover; it
# takes the rest of the row.
const GAME_DETAIL_LOGO_MIN := Vector2(140, 60)
# The name beside that cover. Down from 18 because the column it sits in is now
# about 120px wide, and 18px of a long title in 120px is five wrapped lines.
const GAME_DETAIL_NAME_FONT := UITheme.FONT_SUB
const DETAIL_PORTRAIT_SIZE := 152
const DETAIL_ENEMY_SIZE := 176

# --- grid thumbnail sizes ---------------------------------------------------
#
# HALF what they were (games 190, items 100, characters 120, enemies 116), and
# the cells with them. The compendium's job is to let you SCAN a set — 833 games,
# 45 enemies — and a grid that fits four covers across is a scrolling exercise,
# not a wall you can read. At half size a row holds two to three times as many
# and the whole set is in far fewer screens. The DETAIL panel is untouched: that
# is where you actually look at one piece of art, and it is the reason the grid
# doesn't have to.
#
# Cells are art + CELL_PAD (the stylebox's content margin both sides, plus its
# border and a little slack), so a thumbnail is never squeezed by its own cell.
const CELL_PAD := 26
const GRID_COVER_W := 95           # game box art, drawn 3:4 (so 95x127)
const OWNED_BADGE := 20            # the owned tick, over the cover's top-left
const GRID_ITEM_SIZE := 72
const GRID_PORTRAIT_SIZE := 80
const GRID_ENEMY_SIZE := 80
const GRID_EVENT_SIZE := 80
# Names get a smaller face to match: a 13px title in a 95px cell wraps to three
# lines and hands back the height the smaller art just saved.
const GRID_NAME_FONT := 11
const GRID_META_FONT := UITheme.FONT_MICRO

# The slack a non-game cell carries BEYOND its artwork and `CELL_PAD`, so a name
# has somewhere to wrap to rather than setting the cell's width on its own.
#
# It was 34, and the art grew INTO it rather than the cells growing: a cell is
# still about as wide as it was, so the grid still fits the same number across,
# but the picture now owns most of that width instead of two-fifths of it. The
# compendium is a wall of artwork with captions, and it had drifted into being a
# wall of captions with thumbnails — an item was 50px of art in a 110px box.
const CELL_TEXT_SLACK := 10

# The gap between a cell's artwork and its caption lines. Tight on purpose: the
# caption is two short lines under a picture, and at the old 4 the block of text
# read as a paragraph sitting beside the art rather than as a label on it.
const CELL_SEP := 2

var _tab: int = Tab.GAMES

var _search := {"items": "", "characters": "", "enemies": "", "scrolls": "", "pills": "",
	"potions": "", "cards": "", "curses": "", "wands": "", "trinkets": "", "bags": "", "weapons": "",
	"evolutions": "", "games": "", "events": "", "objects": "", "shopkeepers": "",
	"locations": ""}
# Which sub-tab the Loot tab is on: one of the LOOT_* constants.
var _loot_sub: String = LOOT_SCROLLS
var _games_sort: String = "name"
var _games_type: int = -1
var _games_status: String = "all"
var _items_sort: String = "name"
var _items_type: int = -1
var _char_sort: String = "name"
var _enemies_sort: String = "name"
var _enemies_type: String = "all"
var _events_sort: String = "name"
var _objects_sort: String = "name"
var _locations_sort: String = "tier"
# HIDE UNSEEN: every tab's grid leaves out what has not been seen yet. One switch
# for the whole Collection, kept across tabs, since it is a way of looking at all
# of it ("what have I actually found?").
var _hide_unseen: bool = false
# Which page of a character's detail is showing (CHAR_PAGES). Kept across
# characters, so stepping ◀ ▶ through the roster compares like with like.
var _char_page: String = "overview"

var _content: VBoxContainer
var _grid: Container = null
# The grid's scroll region, and the game cells that are standing empty in it.
#
# THE GAMES TAB IS 857 CELLS, AND A CELL IS EIGHT NODES. Building them all was
# 6,896 Controls entering the tree, which measured 3.29 s to open the tab with no
# rendering in the way at all. The cost is ENTERING THE TREE, not the flow
# container sorting them: the same 857 cells added to a Control outside the tree
# is 2.3 ms, added to a bare mounted one 1,091 ms, and added to the real flow
# 1,097 ms — so filling the grid detached and re-attaching it, the usual trick,
# buys nothing. The only fix is not to make them.
#
# It used to be the PICTURES that were streamed and the cells that were all
# built. Now the cell is streamed too, and the picture comes with it. A cell goes
# up as an empty panel of exactly the size it will be filled at, and its contents
# — cover, owned tick, name, the two stat lines — are built when it comes near
# the viewport and freed again when it leaves (see _stream_cells). The flow still
# holds all 857, so the scrollbar, the scroll position and the layout are the
# ones the full catalog would give; only the seven nodes inside each cell come
# and go.
#
# That the cell can be sized before it is filled is what the fixed NAME_LINES
# below buys, and it is why that clamp is load-bearing rather than cosmetic.
var _grid_scroll: ScrollContainer = null
# The "more below" band under the grid. See `_new_grid` / `_update_grid_fade`.
var _grid_fade: TextureRect = null
# Every game cell in the grid, as {cell, box, game, filled}. Ordered as the grid
# is, so the window is a contiguous range of it.
var _cell_slots: Array = []
# The slots currently filled, as indices into `_cell_slots`, so a pass only has
# to visit what changed rather than all 857.
var _filled_from: int = 0
var _filled_to: int = -1
# Whether the flow has actually placed its cells yet. Until it has, every cell
# reports a position of (0, 0) while already carrying its full size — so "is this
# one on screen" answers YES for all 857 of them, which fills the whole grid and
# is precisely the thing being avoided. The flow says when it has sorted.
var _grid_laid_out: bool = false
var _detail_box: VBoxContainer = null
var _count_lbl: Label = null
var _tab_buttons := {}
# The owned mark on each visible game cell, as {game id: Label}. Held so ticking
# a game in the detail panel can repaint its cell in place — rebuilding the grid
# would lose the scroll position, which on 849 games means losing your place
# every single tick, exactly while working down a list of them.
var _owned_marks := {}
# Which game the detail panel is currently showing, so a tick made on the grid
# can rebuild that page when it is the same game — the two say the same thing and
# must never disagree on screen. null whenever the panel is showing anything else.
var _detail_game: GameData = null

# ------------------------------------------------------------------
# Lifecycle / open
# ------------------------------------------------------------------

static func open(parent: Node) -> Collection:
	var c := Collection.new()
	parent.add_child(c)
	return c

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	top_level = true
	theme = UITheme.shared()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_fit_to_viewport()
	get_viewport().size_changed.connect(_fit_to_viewport)
	_build_shell()
	_refresh()

func _fit_to_viewport() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _input(event: InputEvent) -> void:
	# AN OPEN ENTRY IS THE FIRST THING ESCAPE CLOSES, and the arrows walk it.
	var popup_up: bool = _detail_overlay != null and is_instance_valid(_detail_overlay) \
		and _detail_overlay.visible
	if popup_up:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_close_detail()
			return
		if event.is_action_pressed("ui_left"):
			get_viewport().set_input_as_handled()
			_step_detail(-1)
			return
		if event.is_action_pressed("ui_right"):
			get_viewport().set_input_as_handled()
			_step_detail(1)
			return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("backpack"):
		get_viewport().set_input_as_handled()
		close()

func close() -> void:
	queue_free()

# ------------------------------------------------------------------
# Shell
# ------------------------------------------------------------------

func _build_shell() -> void:
	# A LIGHT DIM, not a black-out. The Collection opens over the main menu, and
	# the menu's falling art is the one thing on that screen worth keeping in view
	# around the edges; at 0.72 it was a smear. The panel itself is opaque, so the
	# art stays OUTSIDE the part being read and never behind a line of text.
	var dim := UITheme.bat_backdrop()
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat(PANEL_BG, ACCENT, 1))
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 36
	panel.offset_top = 28
	panel.offset_right = -36
	panel.offset_bottom = -28
	add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	margin.add_child(root)
	panel.add_child(margin)

	# ONE ROW FOR THE TITLE, THE TABS AND CLOSE (the owner, 24 Oct 2026: "the tabs
	# and sub-tabs take up less space by a significant margin"). The title over a
	# row of full-size tabs cost the grid about 90px of a 720 canvas before a
	# single card was drawn; on one line, with the tabs compact, it costs 30.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	root.add_child(header)
	var title := Label.new()
	title.text = "Collection"
	title.add_theme_font_size_override("font_size", UITheme.FONT_TITLE)
	title.add_theme_color_override("font_color", Color(1, 0.85, 0.45))
	header.add_child(title)
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", UITheme.GAP_TIGHT)
	tabs.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(tabs)
	_add_tab_button(tabs, Tab.GAMES, "Games (%d)" % Data.game_count())
	_add_tab_button(tabs, Tab.ITEMS, "Items (%d)" % Data.all_items2().size())
	_add_tab_button(tabs, Tab.PLAYERS, "Players (%d)" % Data.all_players().size())
	_add_tab_button(tabs, Tab.CHARACTERS, "Characters (%d)" % Data.all_characters2().size())
	_add_tab_button(tabs, Tab.ENEMIES, "Enemies (%d)" % Data.all_goal_enemies().size())
	_add_tab_button(tabs, Tab.BOSSES, "Bosses (%d)" % Data.all_bosses().size())
	_add_tab_button(tabs, Tab.LOOT, "Loot (%d)" % loot_total())
	_add_tab_button(tabs, Tab.CURSES, "Curses (%d)" % Data.all_curse_cards().size())
	_add_tab_button(tabs, Tab.EVENTS, "Events (%d)" % Data.all_events2().size())
	_add_tab_button(tabs, Tab.LOCATIONS, "Locations (%d)" % Data.all_locations().size())
	_add_tab_button(tabs, Tab.OBJECTS, "Objects (%d)" % Data.all_objects2().size())
	_add_tab_button(tabs, Tab.SHOPKEEPERS, "Shopkeepers (%d)" % Data.all_shopkeepers().size())
	var close_btn := HoverButton.new()
	close_btn.text = "✕ Close"
	close_btn.pressed.connect(close)
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_compact(close_btn)
	header.add_child(close_btn)

	root.add_child(HSeparator.new())

	_content = VBoxContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(_content)

func _add_tab_button(bar: Container, tab: int, label: String) -> void:
	var b := HoverButton.new()
	b.text = label
	b.pressed.connect(func(): _set_tab(tab))
	_compact(b)
	bar.add_child(b)
	_tab_buttons[tab] = b

# A TAB'S SIZE: the body font and a few pixels round it, rather than a full
# button's padding. Both the tabs and the Loot sub-tabs wear it.
func _compact(b: Button) -> void:
	b.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		# From the game's theme, not off the button: it is not in the tree yet, so
		# asking it would answer with Godot's stock box.
		var box: StyleBox = UITheme.shared().get_stylebox(state, "Button")
		if box == null:
			continue
		box = box.duplicate()
		box.content_margin_left = UITheme.GAP
		box.content_margin_right = UITheme.GAP
		box.content_margin_top = UITheme.GAP_HAIR
		box.content_margin_bottom = UITheme.GAP_HAIR
		b.add_theme_stylebox_override(state, box)

func _set_tab(tab: int) -> void:
	_tab = tab
	_refresh()

func _refresh() -> void:
	for tab in _tab_buttons:
		var b: Button = _tab_buttons[tab]
		b.modulate = ACCENT if tab == _tab else Color(0.8, 0.8, 0.8)
	_clear_children(_content)
	_free_detail_overlay()
	_nav.clear()
	_nav_index = -1
	_grid = null
	# Freed with the content above; cleared here so `_update_grid_fade` cannot be
	# left holding a dangling band from the tab that just went away.
	_grid_scroll = null
	_grid_fade = null
	_detail_box = null
	_count_lbl = null
	match _tab:
		Tab.GAMES:
			_build_games()
		Tab.ITEMS:
			_build_items()
		Tab.CHARACTERS:
			_build_characters()
		Tab.PLAYERS:
			_build_players()
		Tab.CURSES:
			_build_curses()
		Tab.ENEMIES, Tab.BOSSES:
			_build_enemies()
		Tab.LOOT:
			_build_loot()
		Tab.EVENTS:
			_build_events()
		Tab.OBJECTS:
			_build_objects()
		Tab.SHOPKEEPERS:
			_build_shopkeepers()
		Tab.LOCATIONS:
			_build_locations()

# ------------------------------------------------------------------
# Shared building blocks
# ------------------------------------------------------------------

# Styleboxes are SHARED, not minted per cell. The Games tab is 845 cells and the
# whole catalog uses five border colours between them, so building a fresh
# StyleBoxFlat for each was 845 resources allocated to describe five looks.
# Keyed by exactly the three things this builds one from.
var _flat_cache: Dictionary = {}

func _flat(bg: Color, border: Color = Color(0, 0, 0, 0), border_w: int = 0) -> StyleBoxFlat:
	var key: String = "%s|%s|%d" % [bg, border, border_w]
	var cached = _flat_cache.get(key)
	if cached is StyleBoxFlat:
		return cached
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	if border_w > 0:
		sb.set_border_width_all(border_w)
		sb.border_color = border
	_flat_cache[key] = sb
	return sb

# How long a keystroke waits before the tab under it is rebuilt.
#
# `text_changed` used to run `_populate()` directly, which on the Games tab is the
# whole catalog torn down and built again: typing "bala" cost 688 ms across its
# four keystrokes, and clearing the box back to 857 games cost 1,347 ms in
# `_populate` alone. Every one of those rebuilds but the last was thrown away by
# the next letter.
#
# Long enough to swallow a typing burst, short enough that the grid still feels
# like it is answering the keyboard. The wait is restarted by each keystroke, so
# a steady typist pays for one rebuild rather than one per letter.
const SEARCH_DEBOUNCE := 0.18

var _search_timer: Timer = null

func _search_box(key: String) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = "Search…"
	le.text = _search[key]
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 120, not 180: it EXPANDS into whatever the row leaves, so the minimum only
	# matters on the Games row, which has to fit four sorts, two filters, the
	# star chart, Hide unseen and the count inside the 1280 canvas.
	le.custom_minimum_size = Vector2(120, 0)
	le.text_changed.connect(func(t):
		_search[key] = t
		_populate_soon())
	return le

# Rebuild the tab once the typing stops. One timer for all eight tabs, since only
# one search box is ever on screen at a time.
#
# The TEXT is stored on the keystroke (above) and only the REBUILD is deferred, so
# anything that reads `_search` in between — a sort button, a filter, a test —
# sees what has actually been typed.
func _populate_soon() -> void:
	if _search_timer == null or not is_instance_valid(_search_timer):
		_search_timer = Timer.new()
		_search_timer.one_shot = true
		# The Collection runs while the tree is paused (PROCESS_MODE_ALWAYS), and a
		# timer that stops with the tree would leave the last keystroke unbuilt.
		_search_timer.process_mode = Node.PROCESS_MODE_ALWAYS
		_search_timer.timeout.connect(_populate)
		add_child(_search_timer)
	_search_timer.start(SEARCH_DEBOUNCE)

func _sort_button(label: String, active: bool, on_press: Callable) -> Button:
	var b := HoverButton.new()
	b.text = label
	b.toggle_mode = true
	b.button_pressed = active
	b.pressed.connect(on_press)
	return b

func _cell(border: Color, on_click: Callable) -> Dictionary:
	# A HoverPanel, so a cell's hover is a HoverCard (or its tip in the card's
	# wrapped box) rather than Godot's stock tooltip.
	var panel := HoverPanel.new()
	var normal := _flat(CELL_BG, border, 2)
	panel.add_theme_stylebox_override("panel", normal)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.mouse_entered.connect(func(): panel.modulate = Color(1.18, 1.18, 1.18))
	panel.mouse_exited.connect(func(): panel.modulate = Color.WHITE)
	if on_click.is_valid():
		# Every clickable cell joins the ◀ ▶ order, in the order the grid lays
		# them out — which is the order the player is reading them in.
		var index: int = _nav.size()
		_nav.append({"panel": panel, "open": on_click, "border": border})
		panel.gui_input.connect(func(e):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_select(index))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", CELL_SEP)
	panel.add_child(vb)
	return {"panel": panel, "vbox": vb}

# Game covers are box art, not icons: drawing them in a square box wastes a third
# of the space to letterboxing, so they get a 3:4 frame `w` wide instead — the
# shape the art actually ships in (528x704 / 300x450).
# THE GRID'S GUTTERS ARE A FRAME NOW, NOT A GAP. Every cover is letterboxed into
# the same 3:4 box (`STRETCH_KEEP_ASPECT_CENTERED`), but the 865 covers are 4:3,
# square and tall in roughly equal measure — so what filled the leftover was the
# cell's own background, and the grid read as ragged: each cover a different shape
# floating in a different amount of nothing.
#
# A plate behind the art turns that leftover into a deliberate surround. It is
# slightly lighter than the cell so the box reads as a frame the art sits in,
# every cell now has the same visible rectangle whatever shape its cover is, and
# no cover is cropped — which matters when the art is 865 pieces of real box art
# and some of them carry their title at the edge.
const COVER_PLATE := UITheme.PANEL

# `game_id` is only ever the tier badge's business (UITheme.attach_tier_badge) —
# the plate itself does not care which game it is drawing. Optional so the two
# callers that draw a cover for something other than a game row stay as they are.
# HOW A GAME YOU HAVE NOT SEEN SHOWS IN THE GRID (the owner, 18 Nov 2026: "let
# me see a dimmed or pixelated version"). 1,007 black plates said nothing about
# what was behind them; these let the catalogue look like a catalogue while the
# name stays "???".
#   "dark"  — the old black silhouette
#   "dim"   — the real cover, darkened and greyed
#   "pixel" — the real cover in big blocks, like a Gamedle cover before a guess
const UNSEEN_COVER := "pixel"
const UNSEEN_PIXEL_CELLS := 7.0
const PIXELATE_SHADER := preload("res://shaders/pixelate.gdshader")

func _unseen_cover_plate(g: GameData) -> Control:
	var plate: Control = _cover_plate(g.cover_image, g.id)
	var tr := plate.find_child("Cover", true, false) as TextureRect
	if tr == null:
		return plate
	if UNSEEN_COVER == "pixel":
		var mat := ShaderMaterial.new()
		mat.shader = PIXELATE_SHADER
		mat.set_shader_parameter("cells", UNSEEN_PIXEL_CELLS)
		tr.material = mat
	else:
		tr.self_modulate = Color(0.32, 0.30, 0.30)
	return plate

func _cover_plate(tex: Texture2D, game_id = &"") -> Control:
	var plate := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COVER_PLATE
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(0)
	plate.add_theme_stylebox_override("panel", sb)
	plate.custom_minimum_size = Vector2(GRID_COVER_W, roundi(GRID_COVER_W * 4.0 / 3.0))
	plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Clicks belong to the cell underneath — clicking a cover opens the game.
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# So a square cover's corners cannot poke past the plate's rounded ones.
	plate.clip_contents = true
	var tr := TextureRect.new()
	tr.name = "Cover"
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(tr)
	if TierList.tier_of(game_id) < 0:
		# The game's rank, with its star and trophy either side, hanging half
		# below the plate (§20.5) — outside it, so its clipping cannot cut them.
		return RankBadge.wrap(plate, game_id, true)
	# THE BADGE NEEDS A PARENT THAT NEITHER LAYS OUT NOR CLIPS, and the plate is
	# both: it is a PanelContainer, so a badge handed to it is stretched to fill
	# the tile rather than pinned to a corner, and it clips (which is what keeps a
	# square cover's corners inside its rounded ones) so a badge centred on the
	# corner would come back cut into quarters.
	#
	# So a ranked game's cover gets one extra node: a plain Control the size of the
	# plate, with the plate filling it and the badge hanging off the corner on top.
	# Only a ranked game pays for it — most covers return above untouched.
	var wrap := Control.new()
	wrap.custom_minimum_size = plate.custom_minimum_size
	wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(plate)
	UITheme.attach_tier_badge(wrap, game_id)
	return RankBadge.wrap(wrap, game_id, true)

# A GRID COVER, LOADED OFF THE MAIN THREAD. Reading `cover_image` decodes the PNG
# right there, and scrolling the Games tab brought a row of them into view at
# once: that was the stutter. A cover already decoded goes straight in; any other
# is asked of a thread, with a LoadingTile in its frame until it lands
# (`_poll_event_art` delivers it, and hands it to the game's own cover cache).
func _game_cover_plate(g: GameData) -> Control:
	var have: Texture2D = g.cached_cover()
	if have != null:
		return _cover_plate(have, g.id)
	var plate: Control = _cover_plate(null, g.id)
	var rect: TextureRect = plate.find_child("Cover", true, false) as TextureRect
	if rect == null or not ResourceLoader.exists(g.cover_path):
		return plate
	if not _art_threads():
		rect.texture = g.cover_image
		return plate
	LoadingTile.cover(rect)
	if ResourceLoader.load_threaded_get_status(g.cover_path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(g.cover_path)
	_event_art_waiting.append({"path": g.cover_path, "rect": rect, "game": g})
	if not get_tree().process_frame.is_connected(_poll_event_art):
		get_tree().process_frame.connect(_poll_event_art)
	return plate

# ROOM FOR A TROPHY ON THE CORNER. The 🏆 is centred on the art's top-right
# corner (RankBadge), so half of it stands above and to the right of the art. In a
# grid cell the cell's padding holds that half; at the top of a detail page the
# scroll area would cut it off, so the page's art gets the room itself.
func _trophy_room(art: Control, has_trophy: bool) -> Control:
	if not has_trophy:
		return art
	var half: int = ceili(RankBadge.TROPHY_MAX * 0.5)
	var room := MarginContainer.new()
	room.name = "TrophyRoom"
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room.size_flags_horizontal = art.size_flags_horizontal
	room.add_theme_constant_override("margin_top", half)
	room.add_theme_constant_override("margin_right", half)
	room.add_child(art)
	return room

func _cover_rect(tex: Texture2D, w: int, game_id = &"") -> Control:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.custom_minimum_size = Vector2(w, roundi(w * 4.0 / 3.0))
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	UITheme.attach_tier_badge(tr, game_id)
	return UITheme.tier_badge_room(RankBadge.wrap(tr, game_id, true), game_id)

const IMAGE_BG := UITheme.PANEL
# The frame's inset. `size` is the ART, so the pad is paid on top of it twice over
# — at 8 an item's plate was 66px around 50px of picture, a fifth of the cell's
# width spent on a margin inside a margin inside a margin. The detail panel, where
# the art is the subject and has the room, keeps the roomier inset.
const IMAGE_PAD := 4
const DETAIL_IMAGE_PAD := 8
func _image_with_bg(tex: Texture2D, size: int, border: Color, crisp: bool = false,
		pad: int = IMAGE_PAD) -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = IMAGE_BG.lerp(border, 0.12)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(pad)
	sb.set_border_width_all(1)
	sb.border_color = Color(border.r, border.g, border.b, 0.45)
	panel.add_theme_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Let clicks fall through to the enclosing cell so clicking the artwork opens
	# the detail panel (games/characters already work; this wrapper was eating it).
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tr := UITheme.crisp_tex(tex, size, crisp)
	panel.add_child(tr)
	return panel

# --- battlefield footprint diagram ---------------------------------------
# "Grid size" is a shape, not a number, so the DETAIL PANEL draws it: the 2.0
# battlefield (GameLoop2.grid_cols() x grid_rows()) as empty cells with the enemy's
# OWN ARTWORK laid over the cells its footprint fills — the same reading as the
# board in a live run, where a wide body spawns with its rightmost cell on the
# back column. A non-rectangular shape (Skeletal Bastion's 2x3 L) tints only its
# solid cells, so the gap other enemies can stand in is visible. The grid cells
# on the left stay artwork-only; they just note the size as text.

const BOARD_GAP := 3
const BOARD_CELL_EMPTY := Color(UITheme.BG, 0.9)

func _footprint_board(e: GoalEnemyData, accent: Color, cell: int) -> Control:
	var rows: int = GameLoop2.grid_rows()
	var cols: int = GameLoop2.grid_cols()
	var step: int = cell + BOARD_GAP
	var board := Control.new()
	board.custom_minimum_size = Vector2(cols * step - BOARD_GAP, rows * step - BOARD_GAP)
	board.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for r in range(rows):
		for c in range(cols):
			board.add_child(_board_tile(Vector2(c * step, r * step), cell,
				BOARD_CELL_EMPTY, Color(1, 1, 1, 0.06)))
	# Anchor the body the way it spawns: rightmost cell on the back column, top row.
	var fr: int = mini(e.footprint_rows(), rows)
	var fc: int = mini(e.footprint_cols(), cols)
	var col0: int = cols - fc
	for off in e.footprint_cells():
		if int(off.x) >= fc or int(off.y) >= fr:
			continue
		board.add_child(_board_tile(Vector2((col0 + int(off.x)) * step, int(off.y) * step),
			cell, accent.lerp(UITheme.WELL, 0.55), accent))
	if e.image != null:
		var art := TextureRect.new()
		art.texture = e.image
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.position = Vector2(col0 * step, 0)
		art.size = Vector2(fc * step - BOARD_GAP, fr * step - BOARD_GAP)
		if UITheme.is_pixel_art(e.image, Vector2.ONE * (cell * mini(fr, fc))) \
				or UITheme.is_small_art(e.image):
			art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		board.add_child(art)
	return board

func _board_tile(pos: Vector2, cell: int, bg: Color, border: Color) -> Control:
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(3)
	sb.set_border_width_all(1)
	sb.border_color = border
	p.add_theme_stylebox_override("panel", sb)
	p.position = pos
	p.size = Vector2(cell, cell)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

# "2 x 3" plus, for a shaped body, how many cells it really fills.
func _footprint_text(e: GoalEnemyData) -> String:
	var box: String = "%d x %d" % [e.footprint_rows(), e.footprint_cols()]
	var cells: int = e.footprint_cells().size()
	if cells == e.footprint_rows() * e.footprint_cols():
		return "%s  •  %s of the board" % [box, Plural.count(cells, "cell")]
	return "%s  •  %d cells, the rest is a gap" % [box, cells]

func _label(text: String, color: Color, size: int = 12, bold_center: bool = false, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	if bold_center:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	return l

# THE GRID SAYS WHEN THERE IS MORE BELOW. The second row of covers is cut flat
# at the panel's edge, and the only thing that said so was the scrollbar — a
# slim stripe against a dark trough that you have to go looking for, on the
# second-most-used screen in the game. A band of the panel's own colour under
# the last visible row reads as "this carries on" the way a hard edge reads as
# "this is the end".
#
# It is a SIBLING of the ScrollContainer, not a child: a child scrolls with the
# content, so it would slide away the moment it was needed. The two are stacked
# in a plain Control by anchors — the scroll filling it, the band pinned to the
# bottom — rather than in a container, which would lay them side by side.
const GRID_FADE_H := 26.0

func _new_grid() -> Control:
	var wrap := Control.new()
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.clip_contents = true

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", UITheme.GAP_WIDE)
	flow.add_theme_constant_override("v_separation", UITheme.GAP_WIDE)
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(flow)
	_grid = flow
	_grid_scroll = scroll
	_reset_cell_window()
	_grid_laid_out = false
	# Scrolling and resizing are the two things that change WHICH cells are on
	# screen, and each is a cue to fill the ones that just became worth filling.
	# `sort_children` is the third and the one that starts it all: it fires once
	# the flow has placed its cells, which is the first moment the question can be
	# answered at all.
	scroll.get_v_scroll_bar().value_changed.connect(func(_v):
		_stream_cells()
		_update_grid_fade())
	scroll.resized.connect(func():
		_stream_cells()
		_update_grid_fade())
	flow.sort_children.connect(func():
		_grid_laid_out = true
		_stream_cells.call_deferred()
		_update_grid_fade.call_deferred())
	wrap.add_child(scroll)

	_grid_fade = TextureRect.new()
	_grid_fade.texture = _fade_texture()
	_grid_fade.stretch_mode = TextureRect.STRETCH_SCALE
	_grid_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid_fade.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_grid_fade.offset_top = -GRID_FADE_H
	_grid_fade.visible = false
	wrap.add_child(_grid_fade)
	return wrap

# Transparent at the top, the panel's own colour at the bottom, so the band reads
# as the page continuing under the panel edge rather than as a grey bar laid over
# it. Built from PANEL_BG so it stays right if that colour is ever retuned.
func _fade_texture() -> GradientTexture2D:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(PANEL_BG.r, PANEL_BG.g, PANEL_BG.b, 0.0))
	ramp.set_color(1, Color(PANEL_BG.r, PANEL_BG.g, PANEL_BG.b, PANEL_BG.a))
	var tex := GradientTexture2D.new()
	tex.gradient = ramp
	tex.width = 4
	tex.height = 64
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(0.0, 1.0)
	return tex

# Up only while there IS more below: at the bottom of the list, or when the whole
# grid fits, a fade would be claiming something that is not true.
func _update_grid_fade() -> void:
	if _grid_fade == null or not is_instance_valid(_grid_fade):
		return
	if _grid_scroll == null or not is_instance_valid(_grid_scroll):
		return
	var bar: VScrollBar = _grid_scroll.get_v_scroll_bar()
	var remaining: float = bar.max_value - bar.page - bar.value
	_grid_fade.visible = bar.page > 0.0 and remaining > 1.0

func _reset_cell_window() -> void:
	_cell_slots.clear()
	_filled_from = 0
	_filled_to = -1

# How far past the viewport a cell is still worth keeping filled, as a multiple of
# the visible height. A screenful either side, so an ordinary scroll lands on
# cells that are already drawn rather than on empty frames filling in behind the
# cursor — and so a small scroll back and forth over one row's worth doesn't tear
# the same cells down and build them again.
const CELL_WINDOW_SCREENS := 1.0

# Fill the cells on screen, or nearly, and empty the ones that have left.
#
# The grid's cells are all the same height (see NAME_LINES), so "which of these is
# on screen" is a contiguous RANGE rather than a scattered set. Finding that range
# is still a linear scan — cheap, two float compares a slot, and it stops at the
# first cell past the bottom — but knowing it is a range is what keeps the
# BUILDING and FREEING to the slots at the two edges of the window, which is the
# part that costs anything.
func _stream_cells() -> void:
	if not _grid_laid_out or _cell_slots.is_empty():
		return
	if _grid_scroll == null or not is_instance_valid(_grid_scroll):
		return
	var margin: float = _grid_scroll.size.y * CELL_WINDOW_SCREENS
	var top: float = _grid_scroll.scroll_vertical - margin
	var bottom: float = _grid_scroll.scroll_vertical + _grid_scroll.size.y + margin
	var want_from: int = -1
	var want_to: int = -1
	for i in _cell_slots.size():
		if not is_instance_valid((_cell_slots[i] as Dictionary)["cell"]):
			continue
		var cell: Control = (_cell_slots[i] as Dictionary)["cell"]
		# Before the flow has placed it, a cell is at y=0 while already carrying its
		# full size, so every one of them reads as on screen. A zero-height cell is
		# one that has not been placed yet.
		if cell.size.y <= 0.0:
			continue
		if cell.position.y > bottom:
			break
		if cell.position.y + cell.size.y < top:
			continue
		if want_from < 0:
			want_from = i
		want_to = i
	if want_from < 0:
		_empty_range(_filled_from, _filled_to)
		_filled_from = 0
		_filled_to = -1
		return
	# Empty whatever has dropped off either end, then fill whatever has come on.
	if _filled_to >= _filled_from:
		_empty_range(_filled_from, mini(_filled_to, want_from - 1))
		_empty_range(maxi(_filled_from, want_to + 1), _filled_to)
	_fill_range(want_from, want_to)
	_filled_from = want_from
	_filled_to = want_to

func _fill_range(from: int, to: int) -> void:
	for i in range(maxi(0, from), mini(to, _cell_slots.size() - 1) + 1):
		_fill_cell(i)

func _empty_range(from: int, to: int) -> void:
	for i in range(maxi(0, from), mini(to, _cell_slots.size() - 1) + 1):
		_empty_cell(i)

# Build one cell's contents: the cover, the owned tick over it, the name and the
# two stat lines. Everything here is thrown away again by _empty_cell, so nothing
# in it may be state the rest of the screen needs — the tick registers itself in
# `_owned_marks` and unregisters on the way out.
func _fill_cell(index: int) -> void:
	var slot: Dictionary = _cell_slots[index]
	if bool(slot.get("filled", false)):
		return
	if not is_instance_valid(slot["box"]):
		return
	var box: VBoxContainer = slot["box"]
	var g: GameData = slot["game"]
	var tc := _game_type_color(int(g.type))
	var unseen: bool = not GameStats.is_seen("game", g.id)
	var hinted: bool = unseen and UNSEEN_COVER != "dark" and g.cover_path != ""
	if hinted:
		box.add_child(_unseen_cover_plate(g))
	elif unseen:
		# A silhouette needs no picture: the plate alone, blacked out below.
		box.add_child(_cover_plate(null, g.id))
	elif g.cover_path != "":
		box.add_child(_game_cover_plate(g))
	else:
		# No art authored: a spacer of the cover's exact size, so a game with no
		# picture doesn't leave a short hole in the row.
		var spacer := Control.new()
		spacer.custom_minimum_size = Vector2(GRID_COVER_W, roundi(GRID_COVER_W * 4.0 / 3.0))
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spacer.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		# Still ranked: the badge sits where the cover's bottom edge would be.
		box.add_child(RankBadge.wrap(spacer, g.id, true))
	box.add_child(_game_name_label(g.display_name, tc))
	var type_name: String = GAME_TYPE_NAMES[clampi(int(g.type), 0, 3)]
	var meta: String = ("%d  •  %s" % [g.year, type_name]) if g.year > 0 else type_name
	box.add_child(_label(meta, Color(0.7, 0.7, 0.75), GRID_META_FONT, true))
	var beaten: int = GameStats.beaten_count(g.id)
	var amulets: int = GameStats.amulet_wins(g.id)
	var stat_line: String = "⚔ %d" % beaten
	if amulets > 0:
		stat_line += "    👑 %d" % amulets
	var played := beaten > 0 or amulets > 0
	# THE TICK SITS UNDER THE ART NOW, on the stat line rather than over the cover's
	# top-left corner. It is still the same Button doing the same job — click it and
	# the game is marked without opening its page — so what changed is only that the
	# one thing identifying a game is no longer covered by the one piece of state it
	# carries. The ticks still line up in a readable column down the grid, because
	# every cell is the same width and the row is centred.
	var stat_row := HBoxContainer.new()
	stat_row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	stat_row.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_row.add_child(_owned_badge(g))
	stat_row.add_child(_label(stat_line,
		Color(0.95, 0.8, 0.4) if played else Color(0.5, 0.5, 0.55), GRID_META_FONT, false))
	box.add_child(stat_row)
	if unseen:
		_veil_box(box, hinted)
	slot["filled"] = true

func _empty_cell(index: int) -> void:
	var slot: Dictionary = _cell_slots[index]
	if not bool(slot.get("filled", false)):
		return
	slot["filled"] = false
	# The tick goes with the cell, so the id must stop pointing at a freed Button —
	# `_paint_owned_mark` is called for games that are nowhere on screen and answers
	# by finding nothing, which is exactly right once this id is gone.
	_owned_marks.erase((slot["game"] as GameData).id)
	if not is_instance_valid(slot["box"]):
		return
	var box: VBoxContainer = slot["box"]
	# Queued, for `_clear_children`'s reason: the cell holds the owned tick, and
	# nothing may free a Button that could be the one whose signal is running.
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()

# The name, clamped to NAME_LINES.
#
# The clamp is what makes every cell the same height, which is what lets a cell be
# sized before it is filled — the whole of the streaming above rests on it. It
# costs the tail of the catalog's longest titles: the median game name is 13
# characters and fits one line, but about one in twenty runs past two, and those
# now end in an ellipsis. The cell carries the full name as its tooltip (see
# _game_cell) so nothing is actually lost, and the grid gains even rows in
# exchange for a ragged flow that never lined up.
const NAME_LINES := 2

func _game_name_label(text: String, color: Color) -> Label:
	var l := _label(text, color, GRID_NAME_FONT, true, true)
	l.max_lines_visible = NAME_LINES
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.custom_minimum_size = Vector2(0, _name_block_height())
	return l

# The height of NAME_LINES lines of the grid's name font, measured off the theme
# rather than guessed, so a theme or font change carries the cell with it. Cached
# for the same reason _game_cell_height is.
var _name_height_cache: float = 0.0

func _name_block_height() -> float:
	if _name_height_cache > 0.0:
		return _name_height_cache
	var font: Font = get_theme_font("font", "Label")
	_name_height_cache = float(GRID_NAME_FONT + 4) * NAME_LINES if font == null \
		else font.get_height(GRID_NAME_FONT) * NAME_LINES
	return _name_height_cache

# THE ENTRY OPENS IN A POPUP, over the grid rather than beside it.
#
# It used to be a pane down the right-hand side that the grid made room for: the
# HFlowContainer gave up two columns when an entry opened and took them back when
# it closed, so every click reflowed the whole wall of covers under the mouse and
# the cell you had just clicked jumped somewhere else. Over the top, the grid never
# moves — the cell you picked stays exactly where it was, lit (see `_select`), and
# ◀ ▶ step through its neighbours without closing anything.
#
# The card is as narrow as its widest picture plus a little: the enemy portrait
# (DETAIL_ENEMY_SIZE) is the biggest thing in it, and a longer measure than this
# makes the one-sentence facts in it read worse rather than better.
# Every entry is as wide as a game's page now (the owner, 8 Nov 2026: "widen all
# of the information screens ... so it can fit more things").
const DETAIL_PANEL_W := 520
# What the detail's scrollbar is given on the right of the content it scrolls.
const DETAIL_SCROLLBAR_ROOM := 14
# A GAME's page is wider than the rest. It is the one entry whose content is
# LISTS — the games it influenced and was influenced by, every goal done there —
# and they are drawn as grids of pictures, which want a row of five or six rather
# than three. Enemies, bosses and events take the same width (the owner asked for
# them as wide as a game's page: their goals and outcomes read in fewer, longer
# lines). Every other tab keeps DETAIL_PANEL_W: its card is one big picture and a
# column of facts, for which the narrow measure is right.
const GAME_DETAIL_PANEL_W := 520
# The pictures in those grids: a game's cover (3:4) and a goal's art (square).
const DETAIL_TILE_COVER := 70
const DETAIL_TILE_GOAL := GoalsBeatenView.TILE
# How many covers not yet in memory an influence grid decodes per frame. A game
# like Hades influenced sixty-odd others, and decoding all of them before the
# page could draw was a visible stall; a few a frame fills the grid in a blink.
const COVERS_PER_FRAME := 6
# How much of the window's height the card may take before it scrolls.
const DETAIL_MAX_H_FRACTION := 0.84
# The ◀ ▶ buttons either side of the card.
const DETAIL_NAV_BTN := Vector2(44, 88)

# The card itself — named `_detail_panel` because every tab's code and the tests
# ask it whether an entry is open. The overlay around it (dim, arrows) is
# `_detail_overlay`, and the two are shown and hidden as one.
var _detail_panel: PanelContainer = null
var _detail_overlay: Control = null
var _nav_prev: Button = null
var _nav_next: Button = null
var _detail_scroll: ScrollContainer = null
# Stepping with ◀ ▶ slides the next card in sideways rather than popping it.
const DETAIL_SLIDE_PX := 36.0
const DETAIL_SLIDE_SEC := 0.12
var _slide_dir: int = 0
var _reveal_dir: int = 0
var _reveal_tween: Tween = null
var _fit_gen: int = 0

# Every clickable cell in the grid, in layout order, as {panel, open, border}.
# Rebuilt with the grid, so it always describes what is on screen.
var _nav: Array = []
# Which of them is open in the popup, or -1 (nothing open, or an entry opened by
# code rather than by a cell — a test, the Events tab).
var _nav_index: int = -1

func _set_detail_open(on: bool) -> void:
	if _detail_box != null and is_instance_valid(_detail_box) and _detail_box.has_meta(&"unseen"):
		_detail_box.remove_meta(&"unseen")
	# Every entry opens at the narrow width; a game's page widens itself after.
	_set_detail_width(DETAIL_PANEL_W)
	if _detail_panel != null and is_instance_valid(_detail_panel):
		_detail_panel.visible = on
	if _detail_overlay != null and is_instance_valid(_detail_overlay):
		var stepping: bool = on and _detail_overlay.visible
		_detail_overlay.visible = on
		if on:
			# HIDDEN UNTIL FITTED. The card is measured a couple of frames after it
			# is filled, and shown before that it grew to the cap and shrank back —
			# on a centred card that read as the next entry dropping in from above.
			if _detail_panel != null and is_instance_valid(_detail_panel):
				_detail_panel.modulate.a = 0.0
			_reveal_dir = _slide_dir if stepping else 0
			# Deferred: every `_show_*_detail` opens the popup FIRST and fills it
			# after, so the contents are only there to be measured a beat later.
			_fit_detail_height.call_deferred()
			_paint_nav_buttons()
			if _detail_scroll != null and is_instance_valid(_detail_scroll):
				_detail_scroll.scroll_vertical = 0

func _set_detail_width(w: int) -> void:
	if _detail_panel != null and is_instance_valid(_detail_panel):
		_detail_panel.custom_minimum_size = Vector2(w, 0)
		# Drop any width the last entry left behind, so a narrow one shrinks back.
		_detail_panel.size = Vector2(w, _detail_panel.size.y)
	if _detail_box != null and is_instance_valid(_detail_box):
		_detail_box.custom_minimum_size = Vector2(w - 52, 0)

func _free_detail_overlay() -> void:
	if _detail_overlay != null and is_instance_valid(_detail_overlay):
		_detail_overlay.queue_free()
	_detail_overlay = null
	_detail_panel = null
	_nav_prev = null
	_nav_next = null
	_detail_scroll = null

func _new_detail_panel() -> Control:
	_free_detail_overlay()
	# The overlay covers the Collection, not the page behind it — it is a child of
	# this screen, drawn over its panel, and freed with the tab (`_refresh`).
	var overlay := Control.new()
	overlay.name = "DetailPopup"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false
	# A click on the backdrop closes the entry, the same as ✕.
	overlay.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_close_detail())
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Light enough that the lit cell underneath still shows through: the grid is
	# where the player's place is kept, and a black-out would hide it.
	dim.color = Color(0, 0, 0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(row)

	_nav_prev = _nav_button("◀", "The previous entry (←).", -1)
	row.add_child(_nav_prev)

	var p := PanelContainer.new()
	# The theme's own raised surface, rimmed in the accent so the card reads as
	# lifted off the grid rather than as another cell of it.
	p.add_theme_stylebox_override("panel", _flat(UITheme.PANEL, ACCENT, 2))
	p.custom_minimum_size = Vector2(DETAIL_PANEL_W, 0)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.visible = false
	row.add_child(p)
	_detail_panel = p

	_nav_next = _nav_button("▶", "The next entry (→).", 1)
	row.add_child(_nav_next)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	p.add_child(col)
	var close_row := HBoxContainer.new()
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_row.add_child(spacer)
	var close := HoverButton.new()
	close.text = "✕"
	close.flat = true
	close.tooltip_text = "Close this entry (Esc)."
	close.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	close.pressed.connect(func(): _close_detail())
	close_row.add_child(close)
	col.add_child(close_row)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_detail_scroll = scroll
	_detail_box = VBoxContainer.new()
	_detail_box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Panel width minus the stylebox margins (10 a side) and the vertical
	# scrollbar, so right-aligned values (Tier / Damage / Health) aren't clipped.
	_detail_box.custom_minimum_size = Vector2(DETAIL_PANEL_W - 52, 0)
	# …and an inset the scrollbar's width on the right, because the minimum alone
	# did not do it: a ScrollContainer stretches its child to its own full width
	# and draws the bar OVER it, so the game page's right-aligned "8 / 10 · Tier S"
	# ran under the bar and lost its last letter (the run map's node card had
	# already met this, RunMapModal.open_node_card).
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_right", DETAIL_SCROLLBAR_ROOM)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_child(_detail_box)
	scroll.add_child(inset)

	add_child(overlay)
	_detail_overlay = overlay
	# Nothing for the tab's layout to hold: the popup lives on the overlay. The
	# caller still gets a node to add, so `_grid_and_detail` stays one shape.
	var stub := Control.new()
	stub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return stub

func _nav_button(glyph: String, tip: String, step: int) -> Button:
	var b := HoverButton.new()
	b.text = glyph
	b.tooltip_text = tip
	b.custom_minimum_size = DETAIL_NAV_BTN
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
	b.add_theme_stylebox_override("normal", _flat(UITheme.PANEL, ACCENT.lerp(UITheme.BORDER, 0.5), 1))
	b.add_theme_stylebox_override("hover", _flat(UITheme.PANEL.lerp(ACCENT, 0.18), ACCENT, 1))
	b.add_theme_stylebox_override("pressed", _flat(UITheme.PANEL.lerp(ACCENT, 0.28), ACCENT, 1))
	b.add_theme_stylebox_override("disabled", _flat(UITheme.PANEL.lerp(UITheme.BG, 0.5), UITheme.BORDER, 1))
	b.pressed.connect(func(): _step_detail(step))
	return b

# The card is as tall as its contents, up to most of the window, and scrolls past
# that. A ScrollContainer claims no height of its own, so it is handed one.
func _fit_detail_height() -> void:
	if _detail_scroll == null or not is_instance_valid(_detail_scroll) \
			or _detail_box == null or not is_instance_valid(_detail_box):
		return
	var cap: float = get_viewport_rect().size.y * DETAIL_MAX_H_FRACTION - 60.0
	# Opened at the cap, then fitted once it has been laid out at its real width:
	# a wrapping Label reports its height at whatever width it last had, and
	# before its first layout that is a column one word wide.
	_fit_gen += 1
	var gen: int = _fit_gen
	_detail_scroll.custom_minimum_size = Vector2(0, maxf(120.0, cap))
	# Two frames on, through connections this screen owns rather than `await`s:
	# an awaiting fit resumed after the Collection had been closed and Godot
	# reported "class instance is gone" (_after_frames).
	_after_frames(2, _fit_detail_measured.bind(gen, cap))

func _fit_detail_measured(gen: int, cap: float) -> void:
	# A newer entry has been opened since: that call does the fitting.
	if gen != _fit_gen or _detail_scroll == null or not is_instance_valid(_detail_scroll) \
			or _detail_box == null or not is_instance_valid(_detail_box):
		return
	var want: float = _detail_box.size.y
	_detail_scroll.custom_minimum_size = Vector2(0, clampf(want, 120.0, maxf(120.0, cap)))
	# One more frame for the row to re-centre the card at its fitted size, so the
	# slide starts from where it will rest.
	_after_frames(1, _fit_detail_reveal.bind(gen))

func _fit_detail_reveal(gen: int) -> void:
	if gen != _fit_gen:
		return
	_reveal_detail()

# Call `then` `frames` frames from now. Each job waits in `_frame_jobs`, served by
# ONE connection to this node's own method: if the screen is freed first, the
# connection goes with it and nothing runs. (One connection, not one per job:
# Godot counts a method as already connected whatever is bound to it.)
var _frame_jobs: Array = []

func _after_frames(frames: int, then: Callable) -> void:
	if frames <= 0:
		then.call()
		return
	if not is_inside_tree():
		return
	_frame_jobs.append([frames, then])
	if not get_tree().process_frame.is_connected(_run_frame_jobs):
		get_tree().process_frame.connect(_run_frame_jobs)

func _run_frame_jobs() -> void:
	var due: Array = []
	var waiting: Array = []
	for job in _frame_jobs:
		job[0] = int(job[0]) - 1
		(due if int(job[0]) <= 0 else waiting).append(job)
	_frame_jobs = waiting
	if _frame_jobs.is_empty() and get_tree().process_frame.is_connected(_run_frame_jobs):
		get_tree().process_frame.disconnect(_run_frame_jobs)
	for job in due:
		(job[1] as Callable).call()

# Show the fitted card: a short slide in from the side of the arrow pressed (the
# next entry comes from the right), or a plain fade when it was opened from the grid.
func _reveal_detail() -> void:
	if _detail_panel == null or not is_instance_valid(_detail_panel):
		return
	if _reveal_tween != null and _reveal_tween.is_valid():
		_reveal_tween.kill()
	var rest_x: float = _detail_panel.position.x
	_detail_panel.position.x = rest_x + DETAIL_SLIDE_PX * _reveal_dir
	# Bound to the card, so a tab switch that frees it takes the tween with it.
	_reveal_tween = _detail_panel.create_tween().set_parallel(true) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_reveal_tween.tween_property(_detail_panel, "modulate:a", 1.0, DETAIL_SLIDE_SEC)
	if _reveal_dir != 0:
		_reveal_tween.tween_property(_detail_panel, "position:x", rest_x, DETAIL_SLIDE_SEC)

func _paint_nav_buttons() -> void:
	var has: bool = _nav_index >= 0 and _nav_index < _nav.size()
	if _nav_prev != null and is_instance_valid(_nav_prev):
		_nav_prev.disabled = not has or _nav_index <= 0
	if _nav_next != null and is_instance_valid(_nav_next):
		_nav_next.disabled = not has or _nav_index >= _nav.size() - 1

# Open the cell at `index` and light it. The light is what says which cell the
# popup is about — the popup covers the middle of the grid, and ◀ ▶ can walk the
# selection off to somewhere the player was not looking.
func _select(index: int) -> void:
	if index < 0 or index >= _nav.size():
		return
	_paint_selected(_nav_index, false)
	_nav_index = index
	_paint_selected(index, true)
	var entry: Dictionary = _nav[index]
	var open: Callable = entry["open"]
	if open.is_valid():
		open.call()
	_paint_nav_buttons()
	var panel: Control = entry["panel"]
	if _grid_scroll != null and is_instance_valid(_grid_scroll) and is_instance_valid(panel):
		_grid_scroll.ensure_control_visible(panel)

func _step_detail(step: int) -> void:
	if _nav.is_empty():
		return
	var at: int = _nav_index if _nav_index >= 0 else (-1 if step > 0 else _nav.size())
	var to: int = clampi(at + step, 0, _nav.size() - 1)
	if to == _nav_index:
		return
	_slide_dir = signi(step)
	_select(to)
	_slide_dir = 0

# THE SELECTED CELL: a thick bright rim in its own colour, a wash of it behind the
# art, and a gold outer edge — so it reads from across the grid, through the
# popup's dim, whatever colour its neighbours are.
func _paint_selected(index: int, on: bool) -> void:
	if index < 0 or index >= _nav.size():
		return
	var entry: Dictionary = _nav[index]
	if not is_instance_valid(entry["panel"]):
		return
	var panel: PanelContainer = entry["panel"]
	var border: Color = entry["border"]
	if on:
		var sb := StyleBoxFlat.new()
		sb.bg_color = CELL_BG.lerp(border, 0.28)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(10)
		sb.set_border_width_all(4)
		sb.border_color = border.lerp(Color.WHITE, 0.55)
		sb.shadow_color = Color(1.0, 0.85, 0.45, 0.85)
		sb.shadow_size = 6
		panel.add_theme_stylebox_override("panel", sb)
	else:
		panel.add_theme_stylebox_override("panel", _flat(CELL_BG, border, 2))

# Empty the popup and put it away, and let go of the lit cell with it.
# "♪ 2 / 5": the game's songs on Roguelike Radio, unlocked of all; pressed, the
# radio opens on this game's songs alone (RadioScreen.game_filter). None for a
# game with no songs on the sheet.
func _songs_button(g: GameData) -> Button:
	var all: Array = Radio.game_songs(g.id)
	if all.is_empty():
		return null
	var got: int = all.filter(func(s) -> bool: return Radio.is_unlocked(s)).size()
	var b := Button.new()
	b.name = "SongsButton"
	b.flat = true
	b.text = "♪ %d / %d" % [got, all.size()]
	b.tooltip_text = "%s's songs on Roguelike Radio: %d of %d unlocked" % [g.display_name, got, all.size()]
	b.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	b.add_theme_color_override("font_color", UITheme.GOLD if got > 0 else Color(0.6, 0.6, 0.65))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(func() -> void: RadioScreen.open(self, g.id))
	return b

func _close_detail() -> void:
	if _detail_box != null and is_instance_valid(_detail_box):
		_clear_children(_detail_box)
	_detail_game = null
	_paint_selected(_nav_index, false)
	_nav_index = -1
	_set_detail_open(false)

func _controls_row() -> HBoxContainer:
	var bg := PanelContainer.new()
	bg.add_theme_stylebox_override("panel", _flat(Color(0, 0, 0, 0.35)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bg.add_child(row)
	_content.add_child(bg)
	return row

func _grid_and_detail() -> void:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(body)
	body.add_child(_new_grid())
	body.add_child(_new_detail_panel())

func _add_count_label(row: HBoxContainer) -> void:
	# Every tab's row ends here, so the Hide unseen switch rides with the count.
	# Not offered while Unlock everything is on: nothing is hidden to leave out.
	if not Settings.unlock_everything:
		var hide := _sort_button("Hide unseen", _hide_unseen, func():
			_hide_unseen = not _hide_unseen
			_refresh())
		hide.name = "HideUnseen"
		hide.tooltip_text = "Leave out everything you have not seen in a run yet."
		row.add_child(hide)
	# WRAPS, so its minimum is a word and not the whole "1004 / 1004 · 6 seen":
	# the Games row is the one that has to fit the 1280 canvas (test_screens_fit).
	_count_lbl = _label("", Color(0.6, 0.6, 0.65), 11, false, true)
	# Wide enough for "1004/1004" whole, so the wrap only ever breaks before "seen".
	_count_lbl.custom_minimum_size = Vector2(60, 0)
	_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_count_lbl)

func _set_count(shown: int, total: int) -> void:
	if _count_lbl != null:
		_count_lbl.text = "%d/%d" % [shown, total]
		var roster: Array = _tab_roster()
		if not roster.is_empty():
			var note: String = _seen_note(roster[0], roster[1])
			if note != "":
				# Its own line, so the counter wraps as two tidy lines rather than
				# wherever the row's width happens to break it.
				_count_lbl.text += "\n" + note

# The kind the open tab lists, and all of it: [kind, Array], or [] (Games is
# counted too, but over a thousand rows it is still one dictionary lookup each).
func _tab_roster() -> Array:
	match _tab:
		Tab.GAMES: return ["game", Data.all_games()]
		Tab.ITEMS: return ["item", Data.all_items2()]
		Tab.CHARACTERS: return ["character", Data.all_characters2()]
		Tab.ENEMIES: return ["enemy", Data.all_goal_enemies()]
		Tab.BOSSES: return ["boss", Data.all_bosses()]
		Tab.EVENTS: return ["event", Data.all_events2()]
		Tab.OBJECTS: return ["object", Data.all_objects2()]
		Tab.SHOPKEEPERS: return ["shopkeeper", Data.all_shopkeepers()]
		Tab.LOCATIONS: return ["location", Data.all_locations()]
		Tab.CURSES: return ["card", Data.all_curse_cards()]
		Tab.LOOT:
			match _loot_sub:
				LOOT_SCROLLS: return ["scroll", Data.all_scrolls()]
				LOOT_PILLS: return ["pill", Data.all_pills()]
				LOOT_POTIONS: return ["potion", Data.all_potions()]
				LOOT_CARDS: return ["card", Data.all_cards()]
				LOOT_WANDS: return ["wand", Data.all_wands()]
				LOOT_TRINKETS: return ["trinket", Data.all_trinkets()]
				LOOT_BAGS: return ["bag", Data.all_bags()]
				LOOT_WEAPONS: return ["weapon", Data.all_weapons()]
				LOOT_EVOLUTIONS: return ["evolution", Data.all_evolutions()]
	return []

func _clear_children(node: Node) -> void:
	# Emptying the grid retires the window with it: the slots point at cells that
	# are about to be freed, and a filter change registers fresh ones for whatever
	# survives it.
	if node == _grid:
		_reset_cell_window()
		_grid_laid_out = false
		_nav.clear()
		_nav_index = -1
	# DETACHED NOW, FREED AT THE END OF THE FRAME — never `free()`d on the spot.
	# Every sort button, sub-tab and type filter rebuilds the tab from inside its
	# own `pressed` / `item_selected`, and the tab it rebuilds is the one the
	# button sits in: freeing it there destroyed the object mid-emit ("freed or
	# unreferenced while a signal is being emitted from it"), which crashed the
	# game. Removing it still empties the node at once, so everything after this
	# line (counts, the window, the tests) sees exactly what it did before.
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

func _populate() -> void:
	match _tab:
		Tab.GAMES:
			_populate_games()
		Tab.ITEMS:
			_populate_items()
		Tab.CHARACTERS:
			_populate_characters()
		Tab.ENEMIES, Tab.BOSSES:
			_populate_enemies()
		Tab.LOOT:
			_populate_loot()
		Tab.EVENTS:
			_populate_events()
		Tab.OBJECTS:
			_populate_objects()
		Tab.SHOPKEEPERS:
			_populate_shopkeepers()
		Tab.LOCATIONS:
			_populate_locations()
		Tab.PLAYERS:
			_populate_players()
		Tab.CURSES:
			_populate_curses()

# ------------------------------------------------------------------
# Games tab
# ------------------------------------------------------------------

func _build_games() -> void:
	var row := _controls_row()
	row.add_child(_search_box("games"))
	row.add_child(VSeparator.new())
	row.add_child(_label("Sort:", Color(0.7, 0.7, 0.75), 12))
	row.add_child(_sort_button("A-Z", _games_sort == "name", func(): _games_sort = "name"; _refresh()))
	row.add_child(_sort_button("Year", _games_sort == "year", func(): _games_sort = "year"; _refresh()))
	row.add_child(_sort_button("Beaten", _games_sort == "beaten", func(): _games_sort = "beaten"; _refresh()))
	row.add_child(_sort_button("Rank", _games_sort == "rank", func(): _games_sort = "rank"; _refresh()))
	row.add_child(VSeparator.new())
	var type_opt := OptionButton.new()
	type_opt.add_item("All Types", -1)
	for i in GAME_TYPE_NAMES.size():
		type_opt.add_item(GAME_TYPE_NAMES[i], i)
	_select_option(type_opt, _games_type)
	type_opt.item_selected.connect(func(idx):
		_games_type = type_opt.get_item_id(idx)
		_refresh())
	row.add_child(type_opt)
	var status_opt := OptionButton.new()
	for i in GAME_STATUS_OPTIONS.size():
		status_opt.add_item(GAME_STATUS_OPTIONS[i][0], i)
		if GAME_STATUS_OPTIONS[i][1] == _games_status:
			status_opt.select(i)
	status_opt.item_selected.connect(func(idx):
		_games_status = GAME_STATUS_OPTIONS[status_opt.get_item_id(idx)][1]
		_refresh())
	row.add_child(status_opt)
	row.add_child(VSeparator.new())
	_add_count_label(row)
	_grid_and_detail()
	_populate_games()

# Whether the drawn map has `g` (a game the drawio has no box for has nowhere to
# be shown).
func _on_map(g: GameData) -> bool:
	var lay: MapLayout = MapView.load_drawn_map()
	return g != null and lay != null and lay.index_of(g.id) >= 0

# The map over the Collection, on `g`: zoomed to its box with its card up, its
# lines lit. With the Owned switch on, an unowned game would not be drawn, so the
# switch goes to All for it. Returns the map. Public for the tests.
func show_on_map(g: GameData) -> MapView:
	if not _on_map(g):
		return null
	var view := MapView.open(get_parent() if get_parent() != null else self)
	var i: int = view.layout.index_of(g.id)
	if view.hidden(i):
		view.set_owned_only(false)
	# A frame on, once the view has measured the screen it fits (`_fit_to_viewport`
	# sizes it deferred): focusing before that frames a 0x0 canvas.
	view.focus_game.call_deferred(g.id)
	return view

func _populate_games() -> void:
	_clear_children(_grid)
	_owned_marks.clear()
	var term: String = _search["games"].to_lower()
	var list: Array = []
	for g in Data.all_games():
		if g == null:
			continue
		if _games_type >= 0 and int(g.type) != _games_type:
			continue
		match _games_status:
			"completed":
				if GameStats.beaten_count(g.id) <= 0:
					continue
			"uncompleted":
				if GameStats.beaten_count(g.id) > 0:
					continue
			"amulet":
				if GameStats.amulet_wins(g.id) <= 0:
					continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("game", g.id):
			continue
		if term != "" and not term in g.display_name.to_lower():
			continue
		list.append(g)
	match _games_sort:
		"year":
			list.sort_custom(func(a, b): return a.year > b.year if a.year != b.year else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		"beaten":
			list.sort_custom(func(a, b):
				var ab: int = GameStats.beaten_count(a.id)
				var bb: int = GameStats.beaten_count(b.id)
				return ab > bb if ab != bb else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		"rank":
			# Highest rank first, then the most XP inside it: the XP is read once a
			# game, not once a comparison, over a thousand rows.
			var xp: Dictionary = {}
			for g in list:
				xp[g.id] = GameRanks.xp(g.id)
			list.sort_custom(func(a, b):
				return xp[a.id] > xp[b.id] if xp[a.id] != xp[b.id] \
					else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		_:
			list.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	for g in list:
		_grid.add_child(_game_cell(g))
	if list.is_empty():
		_grid.add_child(_label("No games match.", Color(0.55, 0.55, 0.6), 13))
	_set_count(list.size(), Data.game_count())
	# The first rows, filled straight away rather than waiting for a frame.
	#
	# `_stream_cells` cannot answer anything until the flow has placed the cells,
	# which is a frame away — and a populate always leaves the grid scrolled to the
	# top, so the cells at the top of the list are the ones that will be on screen
	# when it gets there. Filling them here means the tab is never drawn empty, and
	# it means the owned ticks are registered for anything that asks before the
	# first frame (which the tests do).
	_fill_range(0, PREFILL_CELLS - 1)
	_filled_from = 0
	_filled_to = mini(PREFILL_CELLS, _cell_slots.size()) - 1
	# Deferred: the cells have no position until the flow has laid them out, and
	# "which of these is on screen" is a question about positions. This is what
	# corrects the guess above once there are real positions to read.
	_stream_cells.call_deferred()

# How many cells are filled before the grid has been laid out even once. A little
# over two rows at the widths the panel can take, so the top of the list is drawn
# on the frame it appears rather than one after.
const PREFILL_CELLS := 24

func _game_type_color(t: int) -> Color:
	match t:
		0: return Color(0.9, 0.4, 0.3)
		1: return Color(0.45, 0.7, 0.95)
		2: return Color(0.7, 0.45, 1.0)
		3: return Color(0.55, 0.8, 0.5)
		_: return Color(0.6, 0.6, 0.65)

# An EMPTY cell of exactly the size the filled one will be. `_fill_cell` puts the
# contents in when it comes near the viewport and `_empty_cell` takes them out
# again; this is what stays in the flow either way, so the grid's height and the
# scrollbar are the full catalog's whichever cells happen to be drawn.
func _game_cell(g: GameData) -> Control:
	var tc := _game_type_color(int(g.type))
	# An unseen game's frame is a plain hairline: its genre is something you learn
	# by meeting it, and 1,007 bright rims were the loudest thing on the screen.
	var rim: Color = tc if GameStats.is_seen("game", g.id) else UITheme.BORDER
	var cell := _cell(rim, func(): _show_game_detail(g))
	var panel: PanelContainer = cell.panel
	panel.custom_minimum_size = Vector2(GRID_COVER_W + CELL_PAD, _game_cell_height())
	# The full name, since the label inside is clamped to NAME_LINES and the long
	# ones end in an ellipsis. On the panel rather than the label so it answers
	# anywhere on the cell, and so it is there while the cell is empty too.
	panel.tooltip_text = g.display_name
	HoverCard.attach(panel, _game_card(g))
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	_cell_slots.append({"cell": panel, "box": vb, "game": g, "filled": false})
	return _veil(panel, "game", g.id)

# The height every game cell is pinned to: the cover, the clamped name, the two
# stat lines, the separations between them and the panel's own padding.
#
# Measured off the same font the contents are drawn in rather than written down as
# a number, so it cannot drift away from what _fill_cell actually puts in — but
# measured ONCE. Asking the theme per cell is three font lookups 857 times over,
# for an answer that is the same every time.
var _cell_height_cache: float = 0.0

func _game_cell_height() -> float:
	if _cell_height_cache > 0.0:
		return _cell_height_cache
	var sep: float = float(CELL_SEP)                      # _cell's vbox separation
	# The stat line is a ROW now, with the owned tick beside the counts (see
	# `_fill_cell`), so it is as tall as the taller of the two rather than one line
	# of text. Counted here or the cell clips its own last row.
	_cell_height_cache = roundi(GRID_COVER_W * 4.0 / 3.0) \
		+ RankBadge.overhang_for(GRID_COVER_W) \
		+ _name_block_height() \
		+ _line_height(GRID_META_FONT) \
		+ maxf(_line_height(GRID_META_FONT), float(OWNED_BADGE)) \
		+ sep * 3.0 \
		+ CELL_PAD
	return _cell_height_cache

func _line_height(size: int) -> float:
	var font: Font = get_theme_font("font", "Label")
	return font.get_height(size) if font != null else float(size + 4)

# The tick UNDER a game's cover: what you own, readable straight off the grid, and
# on the player's own list the fastest way to say so — click it and the game is
# marked without opening its page at all.
#
# It used to sit ON the art, inset into the cover's top-left. That put the one
# piece of state a cell carries over the one thing that identifies the game, on
# 865 cells. It is on the stat line now, which keeps the click and frees the art;
# the ticks still read as a column, because every cell is the same width.
#
# On the catalog's list it is a read-only mark. It goes further than disabling:
# the badge stops taking mouse input entirely, so a click there falls through to
# the cell underneath and opens the game, which is what a click on a picture
# should do when the tick isn't yours to change.
func _owned_badge(g: GameData) -> Control:
	var badge := HoverButton.new()
	badge.custom_minimum_size = Vector2(OWNED_BADGE, OWNED_BADGE)
	# An ordinary child of the stat row, not an overlay pinned into the cover's
	# corner — so no anchors, no position, and the row lays it out.
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.focus_mode = Control.FOCUS_NONE
	badge.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	if Ownership.is_editable():
		badge.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		badge.pressed.connect(func() -> void:
			Ownership.toggle_manual(g.id)
			_paint_owned_mark(g.id)
			# The open page, if it is this game's, has a toggle saying the same
			# thing — rebuild it so the two can't disagree.
			if _detail_game != null and _detail_game.id == g.id:
				_show_game_detail(g))
	else:
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_owned_marks[g.id] = badge
	_paint_owned_mark(g.id)
	return badge

# Repaint one cell's tick from the live answer. Safe to call for a game that
# isn't on screen — the grid is rebuilt by search and filter, so most ids have no
# cell most of the time.
func _paint_owned_mark(id: StringName) -> void:
	var badge: Button = _owned_marks.get(id)
	if badge == null or not is_instance_valid(badge):
		return
	var owns: bool = Ownership.owns_id(id)
	badge.text = "✔" if owns else ""
	# Owned reads as a filled green tick; unowned as an empty box, which is what
	# makes "not yet marked" legible rather than just absent — on the player's own
	# list that empty box IS the thing to click.
	var fill := Color(0.16, 0.42, 0.26, 0.95) if owns else Color(UITheme.WELL, 0.78)
	var edge := Color(0.55, 0.85, 0.65) if owns else Color(0.72, 0.72, 0.78, 0.9)
	for state in ["normal", "hover", "pressed", "disabled"]:
		badge.add_theme_stylebox_override(state, _badge_style(fill, edge))
	badge.add_theme_color_override("font_color", Color(0.75, 1.0, 0.85))
	badge.add_theme_color_override("font_hover_color", Color(0.85, 1.0, 0.9))
	badge.tooltip_text = _badge_tooltip(owns)

# The tick's own stylebox. NOT `_flat`: that one carries a 10px content margin
# for panels, which on a 20px badge pushes the glyph clean outside the box — the
# tick renders as an empty circle no matter what it is set to.
#
# Cached like `_flat` is, and for the same reason at ten times the scale: a badge
# takes four styleboxes (one per button state) and the grid builds 849 of them,
# so building them fresh meant ~3,400 objects every time the games tab populated
# — which search, sort and every filter change does again.
static var _badge_styles: Dictionary = {}

func _badge_style(fill: Color, edge: Color) -> StyleBoxFlat:
	var key: String = "%s|%s" % [fill, edge]
	var cached = _badge_styles.get(key)
	if cached is StyleBoxFlat:
		return cached
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(0)
	sb.set_border_width_all(1)
	sb.border_color = edge
	_badge_styles[key] = sb
	return sb

func _badge_tooltip(owns: bool) -> String:
	if not Ownership.is_editable():
		return "Owned — from the catalog's list." if owns \
			else "Not owned, per the catalog's list."
	return "You own this — click to unmark." if owns else "Click to mark as owned."

# THE GAME'S PAGE, and the one entry in the compendium that was mostly below the
# fold. A game carries more than anything else here — identity, ownership, two
# ways to launch it, a lifetime record, your ranking, both influence lists, every
# enemy beaten there and every level-up taken there — and it opened with 320px of
# cover art, so the pane's first screen was a picture and the first line of a
# name. Everything that is actually a FACT about the game started below the
# scroll line.
#
# Three changes, one intent — get the facts onto the first screen:
#
#   * THE COVER IS HALF THE SIZE and stands BESIDE the identity block rather than
#     above it (GAME_DETAIL_COVER). That is the 320px line reclaimed twice over:
#     once by halving it, again by putting the name, the year, the type, the tags
#     and the record in the space beside it instead of under it.
#   * THE RECORD IS A LINE, not a section. "📊 Tracked Stats" over "Beaten … 3"
#     over "Amulet wins … 1" is three rows and a heading to say two numbers that
#     fit in eleven characters, and the glyphs already say which is which — they
#     are the same two the tier list's tiles wear.
#   * PLAY AND STEAM SHARE A ROW. They are two answers to one question ("open the
#     real thing"), so they read better as a pair than as a stack, and the pair
#     costs one row instead of two.
#
# The owned toggle stays a DIRECT child of `_detail_box` — test_collection's
# `_owned_toggle_of` looks for it among the box's own children and does not
# recurse, so tucking it into a row here would quietly lose it.
func _show_game_detail(g: GameData) -> void:
	# Opened from a link as well as from its cell, so it checks for itself.
	if not GameStats.is_seen("game", g.id):
		_show_unseen_detail("game", g.cover_image)
		return
	_set_detail_open(true)
	_set_detail_width(GAME_DETAIL_PANEL_W)
	_clear_children(_detail_box)
	_detail_game = g
	var tc := _game_type_color(int(g.type))

	# THE COVER WITH THE GAME'S STATS UNDER IT, ITS LOGO BESIDE (the owner, 1 Nov
	# 2026). The name is the page's heading; the logo (LogoProgress, filled in
	# as its title letters are earned) takes the room beside the cover as large
	# as it fits. A game with no logo cut (most of them) keeps the same shape,
	# its name standing large in that room instead.
	var logo := LogoProgress.make(g.id, GAME_DETAIL_LOGO_MIN)
	if logo != null:
		_detail_box.add_child(_label(g.display_name, tc, GAME_DETAIL_NAME_FONT, false, true))

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var ident := VBoxContainer.new()
	ident.name = "UnderCover"
	ident.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	ident.custom_minimum_size = Vector2(GAME_DETAIL_COVER, 0)
	ident.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if g.cover_image != null:
		var tr := _cover_rect(g.cover_image, GAME_DETAIL_COVER, g.id)
		tr.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		ident.add_child(_trophy_room(tr, GameStats.amulet_wins(g.id) > 0))
	# LEFT-ALIGNED, all of it: a column of short lines read down its left edge.
	var meta_parts: Array = []
	if g.year > 0:
		meta_parts.append(str(g.year))
	meta_parts.append(GAME_TYPE_NAMES[clampi(int(g.type), 0, 3)])
	ident.add_child(_label("  •  ".join(meta_parts), tc, 12))
	# The lifetime record, in the two glyphs it is drawn in everywhere else, and
	# the game's songs on the radio beside it: unlocked of all, the note opening
	# the radio on this game's songs alone.
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	var beaten: int = GameStats.beaten_count(g.id)
	var amulets: int = GameStats.amulet_wins(g.id)
	var record := _label("⚔ %d    👑 %d" % [beaten, amulets],
		UITheme.GOLD if beaten > 0 or amulets > 0 else Color(0.6, 0.6, 0.65), 13)
	record.tooltip_text = "Beaten %s  ·  %s" % [
		Plural.count(beaten, "time"), Plural.count(amulets, "Amulet win")]
	stats.add_child(record)
	var songs := _songs_button(g)
	if songs != null:
		stats.add_child(songs)
	ident.add_child(stats)
	# The tags, editable: through GameTags, so what is added here counts at
	# once and rides out to the sheet on the next Export.
	ident.add_child(TagEditor.make(g))
	head.add_child(ident)
	if logo != null:
		head.add_child(logo)
	else:
		# The name wraps rather than clips: it is the one string on the page
		# that has to be readable in full.
		var name_l := _label(g.display_name, tc, UITheme.FONT_DISPLAY, false, true)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(name_l)
	_detail_box.add_child(head)

	_detail_box.add_child(HSeparator.new())
	_detail_box.add_child(_owned_toggle(g))

	# The two ways into the real thing, side by side. `launch()` prefers the local
	# install, so for an owned game the store page has no other way in — and for
	# the rest of the catalog it is the only thing behind the entry at all.
	var launch_row := HBoxContainer.new()
	launch_row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	launch_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if g.has_launch_target():
		var play_btn := HoverButton.new()
		# "▶ Play" rather than "▶ Play <the whole name>": the name is two inches
		# up the pane and the button is now sharing its row.
		play_btn.text = "▶  Play"
		play_btn.tooltip_text = "Open %s." % g.display_name
		play_btn.custom_minimum_size = Vector2(0, 32)
		play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		play_btn.add_theme_stylebox_override("normal", _flat(Color(UITheme.GO_FILL, 0.9), UITheme.GO_RIM, 1))
		play_btn.add_theme_color_override("font_color", Color(0.6, 1.0, 0.8))
		play_btn.pressed.connect(func(): g.launch())
		launch_row.add_child(play_btn)
	if g.has_steam_page():
		var steam_btn := HoverButton.new()
		steam_btn.text = "🎮  Steam page"
		steam_btn.tooltip_text = "Open %s on Steam." % g.display_name
		steam_btn.custom_minimum_size = Vector2(0, 32)
		steam_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		steam_btn.add_theme_stylebox_override("normal", _flat(Color(0.10, 0.16, 0.26, 0.9), Color(0.42, 0.68, 0.95), 1))
		steam_btn.add_theme_color_override("font_color", Color(0.68, 0.86, 1.0))
		steam_btn.pressed.connect(func(): g.open_steam_page())
		launch_row.add_child(steam_btn)
	# WHERE IT SITS ON THE MAP (the owner, 28 Nov 2026): the drawn map, opened over
	# the Collection and zoomed to this game with its card up. Only for a game the
	# drawing has.
	if _on_map(g):
		var map_btn := HoverButton.new()
		map_btn.name = "ShowOnMap"
		map_btn.text = "🗺  Show on map"
		map_btn.tooltip_text = "Open the map at %s, with who inspired it and whom it inspired." % g.display_name
		map_btn.custom_minimum_size = Vector2(0, 32)
		map_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		map_btn.pressed.connect(show_on_map.bind(g))
		launch_row.add_child(map_btn)
	if launch_row.get_child_count() > 0:
		_detail_box.add_child(launch_row)

	if TierList.has_rating(g.id):
		var r := TierList.get_rating(g.id)
		# Score and tier on one line under one heading — they are two halves of the
		# same verdict and neither is a sentence.
		var ti := TierList.tier_of(g.id)
		var verdict: String = "%d / 10" % int(r.get("score", 0))
		if ti >= 0 and ti < TierList.tier_names.size():
			verdict += "   ·   Tier %s" % TierList.tier_names[ti]
		_detail_box.add_child(_kv("Your ranking", verdict))
		var notes := String(r.get("notes", ""))
		if notes != "":
			_detail_box.add_child(_label(notes, Color(0.82, 0.82, 0.85), 11, false, true))

	# THE INFLUENCE CHART, AS COVERS. It was a paragraph of names, which is the
	# one shape a list of games cannot be scanned in; the covers are what the rest
	# of the Collection is drawn in, the name rides the hover, and a click opens
	# that game's page.
	if g.games_influenced.size() > 0:
		_detail_box.add_child(_detail_section("Influenced (%d)" % g.games_influenced.size()))
		_detail_box.add_child(_game_cover_flow(g.games_influenced))
	var influenced_by := _influenced_by(g.id)
	if influenced_by.size() > 0:
		_detail_box.add_child(_detail_section("Influenced By (%d)" % influenced_by.size()))
		_detail_box.add_child(_game_cover_flow(influenced_by))

	_add_goals_section(g)

# EVERY GOAL COMPLETED AT THIS GAME, under one header per kind, in
# GameStats.GOAL_KINDS order: Character, Enemies, Bosses, Weapons, Statuses,
# Bonuses, Curses. It was two lists — the enemies beaten here and the
# level-ups taken here — and the other kinds of goal were done here and
# written down nowhere. The enemy and level-up rows keep their notes; the rest
# say what the goal was and how many times it was done.
func _add_goals_section(g: GameData) -> void:
	var all: Dictionary = GameStats.goals_at(g.id)
	var counted: int = GameStats.distinct_goals_count(g.id)
	_detail_box.add_child(HSeparator.new())
	_detail_box.add_child(_detail_section("Goals completed here (%d)" % counted))
	if all.is_empty():
		_detail_box.add_child(_label("No goals completed here yet.",
			Color(0.55, 0.55, 0.6), 12, false, true))
		return
	# The tiles are GoalsBeatenView's: the route map's game card opens the same
	# record off the same builder, and two views of one record must not drift.
	GoalsBeatenView.add_kinds(_detail_box, self, g, func(): _show_game_detail(g))

func _tile_flow() -> HFlowContainer:
	return GoalsBeatenView.tile_flow()

# One game of an influence list: its cover, its name on the hover, its page on a
# click. Sorted by name, so the grid reads in the order the paragraph did.
#
# `counts` ({id: n}) puts a number in a tile's corner, the way a goal tile
# does — the character page's times beaten, or levels taken.
func _game_cover_flow(ids, counts: Dictionary = {}) -> HFlowContainer:
	var games: Array = []
	for id in ids:
		var other: GameData = Data.get_game(StringName(id))
		if other != null:
			games.append(other)
	games.sort_custom(func(a, b): return a.display_name < b.display_name)
	var flow := _tile_flow()
	var pending: Array = []
	for other in games:
		# The cover arrives a few frames later (_fill_covers); the frame, the
		# hover and the click are all there from the first one.
		var tile := _picture_tile(null,
			Vector2(DETAIL_TILE_COVER, roundi(DETAIL_TILE_COVER * 4.0 / 3.0)),
			"%s%s%s" % [other.display_name, (" (%d)" % other.year) if other.year > 0 else "",
				("  ×%d" % int(counts[String(other.id)])) if counts.has(String(other.id)) else ""],
			int(counts.get(String(other.id), 0)),
			_game_type_color(int(other.type)), false, "",
			_game_card(other, ("×%d here" % int(counts[String(other.id)]))
				if counts.has(String(other.id)) else ""))
		tile.set_meta(&"game_id", other.id)
		var target: GameData = other
		tile.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed \
					and ev.button_index == MOUSE_BUTTON_LEFT:
				accept_event()
				# Deferred: the page this tile sits on is torn down to draw the
				# next one, and freeing it inside its own click is an engine error.
				_show_game_detail.call_deferred(target))
		flow.add_child(tile)
		pending.append([tile, other])
	_fill_covers(pending)
	return flow

# Put each tile's cover in, COVERS_PER_FRAME decodes a frame. A cover already
# in memory (the grid behind this card drew it) costs nothing and is not
# counted. Stops if the page is torn down under it — a click to another game,
# or ◀ ▶ — since its tiles are freed with it.
func _fill_covers(pending: Array) -> void:
	var decoded: int = 0
	for pair in pending:
		# Checked BEFORE the typed assignment: putting a freed instance in a
		# `Control` variable is itself a script error, so the check below it never
		# got the chance to run when ◀ ▶ tore a page down mid-fill.
		if not is_instance_valid(pair[0]):
			return
		var tile: Control = pair[0]
		var game: GameData = pair[1]
		var cached: bool = game.cover_path == "" or ResourceLoader.has_cached(game.cover_path)
		var art: TextureRect = tile.get_meta(&"art")
		art.texture = game.cover_image
		if cached:
			continue
		decoded += 1
		if decoded % COVERS_PER_FRAME == 0:
			await get_tree().process_frame
			if not is_inside_tree():
				return

# A picture in a frame, with its tooltip, an optional count in the top-right
# corner, and the NAME written in when there is no picture to show — a goal
# whose art is missing is still a goal on the record.
func _picture_tile(tex: Texture2D, size: Vector2, tip: String, count: int,
		border: Color, crisp: bool, fallback: String = "", card: Dictionary = {}) -> Control:
	return GoalsBeatenView.picture_tile(tex, size, tip, count, border, crisp, fallback, card)

# A game's hover card: its cover (loaded only when the card shows — covers load
# lazily), its name in its type's colour, and the record. `extra` is a line the
# caller has to say about it (a count on a character's page).
func _game_card(g: GameData, extra: String = "") -> Dictionary:
	var beaten: int = GameStats.beaten_count(g.id)
	var amulets: int = GameStats.amulet_wins(g.id)
	var lines: Array = []
	if extra != "":
		lines.append(extra)
	lines.append("⚔ beaten %d    👑 %s" % [beaten, Plural.count(amulets, "Amulet win")]
		if beaten > 0 or amulets > 0 else "Not beaten yet")
	return {"title": g.display_name, "accent": _game_type_color(int(g.type)),
		"art_path": g.cover_path,
		"subtitle": str(g.year) if g.year > 0 else "",
		"lines": lines, "note": "Click to open its page."}

# "I own this" — the per-game half of the ownership setting. Live only while the
# player's own list is the source; under the catalog's list it shows what the
# catalog says and explains where to change that, rather than offering a tick
# that would go nowhere.
func _owned_toggle(g: GameData) -> Control:
	var chk := CheckButton.new()
	var owns: bool = Ownership.is_owned(g)
	chk.button_pressed = owns
	if Ownership.is_editable():
		chk.text = "I own this"
		chk.tooltip_text = "Counts %s as owned for the \"owned games only\" filters." % g.display_name
		chk.toggled.connect(func(on: bool) -> void:
			Ownership.set_manual_owned(g.id, on)
			_paint_owned_mark(g.id))
		return chk
	# On the catalog's list the state is shown and nothing more. `disabled` is
	# what makes it unclickable, but the default theme greys a disabled control
	# to near-unreadable — and the whole point of leaving it on screen is that it
	# can still be READ — so the label says whose answer it is and the colour
	# carries the state rather than the washed-out switch.
	chk.disabled = true
	chk.text = "Owned — the catalog's list" if owns else "Not owned — the catalog's list"
	chk.add_theme_color_override("font_disabled_color",
		Color(0.55, 0.85, 0.65) if owns else Color(0.62, 0.62, 0.68))
	chk.tooltip_text = "Ownership is coming from the catalog's own list, so this is read-only. Switch to your own list in Settings to tick games off yourself."
	return chk

func _influenced_by(id) -> Array:
	var out: Array = []
	for g in Data.all_games():
		if g is GameData and g.games_influenced.has(StringName(id)):
			out.append(g.id)
	return out

# ------------------------------------------------------------------
# Items tab
# ------------------------------------------------------------------

func _build_items() -> void:
	var row := _controls_row()
	row.add_child(_search_box("items"))
	row.add_child(VSeparator.new())
	row.add_child(_label("Sort:", Color(0.7, 0.7, 0.75), 12))
	row.add_child(_sort_button("A-Z", _items_sort == "name", func(): _items_sort = "name"; _refresh()))
	row.add_child(_sort_button("Rarity", _items_sort == "rarity", func(): _items_sort = "rarity"; _refresh()))
	row.add_child(_sort_button("Type", _items_sort == "kind", func(): _items_sort = "kind"; _refresh()))
	row.add_child(VSeparator.new())
	var type_opt := OptionButton.new()
	type_opt.add_item("All Types", -1)
	for i in ITEM_KIND_NAMES.size():
		type_opt.add_item(ITEM_KIND_NAMES[i], i)
	_select_option(type_opt, _items_type)
	type_opt.item_selected.connect(func(idx):
		_items_type = type_opt.get_item_id(idx)
		_refresh())
	row.add_child(type_opt)
	_add_count_label(row)
	_grid_and_detail()
	_populate_items()

func _populate_items() -> void:
	_clear_children(_grid)
	var term: String = _search["items"].to_lower()
	var list: Array = []
	for it in Data.all_items2():
		if it == null:
			continue
		if _items_type >= 0 and int(it.kind) != _items_type:
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("item", it.id):
			continue
		if term != "" and not (term in it.display_name.to_lower() \
				or term in it.description.to_lower() \
				or term in it.source_game.to_lower()):
			continue
		list.append(it)
	match _items_sort:
		"rarity":
			# By CLASS, not by the raw rung: a Boss relic carries no meaningful
			# rarity index, so sorting on `rarity` scattered the three off-ladder
			# classes through the Commons instead of grouping them.
			list.sort_custom(func(a, b): return a.item_class() > b.item_class() if a.item_class() != b.item_class() else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		"kind":
			list.sort_custom(func(a, b): return int(a.kind) < int(b.kind) if int(a.kind) != int(b.kind) else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		_:
			list.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	for it in list:
		_grid.add_child(_item_cell(it))
	if list.is_empty():
		_grid.add_child(_label("No items match.", Color(0.55, 0.55, 0.6), 13))
	_set_count(list.size(), Data.all_items2().size())

# Starter / Boss / Event are classes rather than rungs (ItemData.ItemClass), and
# the tab used to know that about Starter alone. It now asks the item, so the
# three read the same way here as they do on the drop modal and in the pack.
func _item_accent(it: ItemData) -> Color:
	return UITheme.item_color(it)

func _item_rarity_label(it: ItemData) -> String:
	return it.class_label()

func _item_cell(it: ItemData) -> Control:
	var rc := _item_accent(it)
	var cell := _cell(rc, func(): _show_item_detail(it))
	cell.panel.custom_minimum_size = Vector2(GRID_ITEM_SIZE + CELL_PAD + CELL_TEXT_SLACK, 0)
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	if it.image != null:
		vb.add_child(_image_with_bg(it.image, GRID_ITEM_SIZE, rc))
	var nm := _label(it.display_name, rc, GRID_NAME_FONT, true, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(nm)
	vb.add_child(_label(_item_rarity_label(it).to_upper(), rc, GRID_META_FONT, true))
	return _veil(cell.panel, "item", it.id)

func _show_item_detail(it: ItemData) -> void:
	# Opened from a link as well as from its cell, so it checks for itself.
	if not GameStats.is_seen("item", it.id):
		_show_unseen_detail("item", it.image, it.id)
		return
	_set_detail_open(true)
	_clear_children(_detail_box)
	_detail_game = null
	var rc := _item_accent(it)
	if it.image != null:
		var img := _image_with_bg(it.image, DETAIL_ITEM_SIZE, rc, false, DETAIL_IMAGE_PAD)
		img.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_detail_box.add_child(img)
	_detail_box.add_child(_label(it.display_name, rc, 18, true))
	var kind: String = ITEM_KIND_NAMES[clampi(int(it.kind), 0, ITEM_KIND_NAMES.size() - 1)]
	var rar: String = _item_rarity_label(it)
	_detail_box.add_child(_detail_meta("%s  •  %s" % [rar, kind], rc))
	if it.source_game != "":
		_detail_box.add_child(_label("From: %s" % it.source_game, Color(0.65, 0.7, 0.8), 11, false, true))
	_detail_box.add_child(HSeparator.new())
	_detail_box.add_child(_label(it.description, Color(0.85, 0.85, 0.87), 13, false, true))
	# The KEYWORD STRIP (§17): the mechanics this item's sentence names, each with
	# the content's own words on hover. The collection is where a player goes to
	# read rather than to decide, so it is the surface that most wants them.
	Keywords.attach(_detail_box, it.description)
	if not it.stat_bonuses.is_empty():
		_detail_box.add_child(_detail_section("Stat Bonuses"))
		for stat in it.stat_bonuses.keys():
			_detail_box.add_child(_label("%s %+d" % [String(stat).capitalize(), int(it.stat_bonuses[stat])], Color(0.7, 0.85, 0.95), 11))
	# The status half of a passive grant reads exactly like the stat half — the
	# player is looking at "what does holding this give me", and a section that
	# listed one and not the other would make Bionic Face Plating look inert.
	if not it.status_bonuses.is_empty():
		_detail_box.add_child(_detail_section("Status Bonuses"))
		for sid in it.status_bonuses.keys():
			var sd: StatusData = Data.get_status(StringName(sid))
			var sname: String = sd.display_name if sd != null else String(sid).capitalize()
			_detail_box.add_child(_label("%s %+d" % [sname, int(it.status_bonuses[sid])],
				Color(0.7, 0.85, 0.95), 11))
	if it.tags.size() > 0:
		_detail_box.add_child(_detail_section("Tags"))
		_detail_box.add_child(_label(", ".join(it.tags), Color(0.73, 0.55, 0.78), 11, false, true))

# ------------------------------------------------------------------
# Players tab
# ------------------------------------------------------------------
#
# A player has no "seen": there are two of them and the picker lists both from
# the first launch, so nothing here is veiled. A LOCKED player is drawn dark, the
# way the picker draws one, and its page says what unlocks it.

const PLAYER_COLOR := Color(0.55, 0.75, 0.95)

func _build_players() -> void:
	var row := _controls_row()
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	_count_lbl = _label("", Color(0.6, 0.6, 0.65), 11)
	row.add_child(_count_lbl)
	_grid_and_detail()
	_populate_players()

func _populate_players() -> void:
	_clear_children(_grid)
	var list: Array = []
	for pl in Data.all_players():
		if pl is PlayerData:
			list.append(pl)
	list.sort_custom(func(a, b): return a.order < b.order)
	for pl in list:
		_grid.add_child(_player_cell(pl))
	_count_lbl.text = "%d" % list.size()

func _player_cell(pl: PlayerData) -> Control:
	var locked: bool = Achievements.player_locked(pl.id)
	var cell := _cell(PLAYER_COLOR, func(): _show_player_detail(pl))
	cell.panel.custom_minimum_size = Vector2(GRID_PORTRAIT_SIZE + CELL_PAD + CELL_TEXT_SLACK, 0)
	cell.panel.set_meta(&"entry", "player:%s" % String(pl.id))
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(PlayerPicker.picture(pl, GRID_PORTRAIT_SIZE, locked))
	if pl.portrait != null:
		vb.add_child(_label(pl.display_name, PLAYER_COLOR, GRID_NAME_FONT, true, true))
	if locked:
		vb.add_child(_label("LOCKED", UITheme.TEXT_FAINT, GRID_META_FONT, true, true))
	return cell.panel

func _show_player_detail(pl: PlayerData) -> void:
	_set_detail_open(true)
	_clear_children(_detail_box)
	_detail_game = null
	var locked: bool = Achievements.player_locked(pl.id)
	var pic := PlayerPicker.picture(pl, CHAR_HEADER_PORTRAIT, locked)
	pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_detail_box.add_child(pic)
	_detail_box.add_child(_label(pl.display_name, PLAYER_COLOR, 18, true, true))
	if locked:
		var a: AchievementData = Achievements.for_player(pl.id)
		var lock := _section_card("Locked", UITheme.ACCENT)
		if a != null:
			lock.add_child(_prose(a.description))
			lock.add_child(_label(("Best in one run: %d of %d" if a.is_run_scope()
				else "So far: %d of %d") % [Achievements.progress(a), a.goal],
				Achievements.RUN_COLOR if a.is_run_scope() else Achievements.LIFETIME_COLOR,
				UITheme.FONT_BODY, false, true))
		_detail_box.add_child(lock.get_meta(&"card"))
	var mech := _section_card("Mechanics", PLAYER_COLOR)
	if pl.mechanics.is_empty():
		mech.add_child(_prose("No extra mechanics: the game as it is.", UITheme.TEXT_DIM))
	for m in pl.mechanics:
		mech.add_child(_label(PlayerData.mechanic_name(m), UITheme.ACCENT.lerp(UITheme.TEXT, 0.2),
			UITheme.FONT_LABEL))
		mech.add_child(_prose(PlayerData.mechanic_line(m)))
	_detail_box.add_child(mech.get_meta(&"card"))
	var frac := _section_card("%s Fracture" % Fracture.GLYPH, Fracture.COLOR)
	var best: int = GameStats.player_fracture_best(pl.id)
	frac.add_child(_prose("Highest won: %d" % best if best >= 0 else "No run won yet."))
	frac.add_child(_prose("Unlocked up to: %d" % GameStats.player_fracture_unlocked(pl.id),
		UITheme.TEXT_DIM))
	_detail_box.add_child(frac.get_meta(&"card"))

# ------------------------------------------------------------------
# Characters tab
# ------------------------------------------------------------------

func _build_characters() -> void:
	var row := _controls_row()
	row.add_child(_search_box("characters"))
	row.add_child(VSeparator.new())
	row.add_child(_label("Sort:", Color(0.7, 0.7, 0.75), 12))
	row.add_child(_sort_button("A-Z", _char_sort == "name", func(): _char_sort = "name"; _refresh()))
	row.add_child(_sort_button("Rank", _char_sort == "rank", func(): _char_sort = "rank"; _refresh()))
	_add_count_label(row)
	_grid_and_detail()
	_populate_characters()

func _populate_characters() -> void:
	_clear_children(_grid)
	var term: String = _search["characters"].to_lower()
	var list: Array = []
	for ch in Data.all_characters2():
		if ch == null:
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("character", ch.id):
			continue
		if term != "" and not term in ch.display_name.to_lower():
			continue
		list.append(ch)
	if _char_sort == "rank":
		var xp: Dictionary = {}
		for ch in list:
			xp[ch.id] = GameRanks.character_xp(ch.id)
		list.sort_custom(func(a, b):
			return xp[a.id] > xp[b.id] if xp[a.id] != xp[b.id] \
				else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	else:
		list.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	for ch in list:
		_grid.add_child(_character_cell(ch))
	if list.is_empty():
		_grid.add_child(_label("No characters yet.", Color(0.55, 0.55, 0.6), 13))
	_set_count(list.size(), Data.all_characters2().size())

func _character_cell(ch: CharacterData) -> Control:
	var green := Color(0.4, 0.78, 0.4)
	var cell := _cell(green, func(): _show_character_detail(ch))
	cell.panel.custom_minimum_size = Vector2(GRID_PORTRAIT_SIZE + CELL_PAD + CELL_TEXT_SLACK, 0)
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	if ch.shown_portrait() != null:
		var tr := UITheme.crisp_tex(ch.shown_portrait(), GRID_PORTRAIT_SIZE)
		tr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		# The character's rank, the same badge a game's cover wears (§20.9).
		vb.add_child(RankBadge.wrap_character(tr, ch.id, true))
	# The NAME AND NOTHING ELSE. Health was the one stat on the tile, and a single
	# number is the worst thing a grid can carry: it is not enough to compare
	# characters by and it is a second line of text under every portrait, on the one
	# tab whose art is a person's face. It is still the first row of the detail
	# panel's Base Stats, which is where a number is worth reading.
	vb.add_child(_label(ch.display_name, green, GRID_NAME_FONT, true, true))
	return _veil(cell.panel, "character", ch.id)

# THE CHARACTER PAGE IS A HEADER AND THREE PAGES (the owner, 8 Nov 2026: "the
# text kinda jumbles together and is hard to read"). It used to be one column of
# fourteen kinds of thing — description, stats, loadout, level up, fractures, the
# whole goal roster and two cover walls — each a gold line over 11px text, all at
# the same 6px gap, so nothing said where one part stopped and the next began.
#
# Now the face, the name, the game and the rank stay put at the top, and the rest
# is split by the question it answers: OVERVIEW (who they are and what they start
# with), PROGRESS (fractures and goals beaten as them) and GAMES (where they won
# and levelled). Each section on a page is its own card. All three pages are
# BUILT and only one is shown, so a hover card or a test that walks the panel for
# a tile still finds every one of them.
const CHAR_PAGES := [["overview", "Overview"], ["progress", "Progress"], ["games", "Games"]]
const CHAR_GREEN := Color(0.45, 0.82, 0.45)
const CHAR_HEADER_PORTRAIT := 136

func _show_character_detail(ch: CharacterData) -> void:
	# Opened from a link as well as from its cell, so it checks for itself.
	if not GameStats.is_seen("character", ch.id):
		_show_unseen_detail("character", ch.shown_portrait(), ch.id)
		return
	_set_detail_open(true)
	_clear_children(_detail_box)
	_detail_game = null
	_detail_box.add_child(_character_header(ch))

	var pages: Dictionary = {
		"overview": _character_overview(ch),
		"progress": _character_progress(ch),
		"games": _character_games(ch),
	}
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	var buttons: Dictionary = {}
	for pair in CHAR_PAGES:
		var key: String = pair[0]
		var b := HoverButton.new()
		b.text = pair[1]
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_compact(b)
		buttons[key] = b
		bar.add_child(b)
	_detail_box.add_child(bar)
	for key in pages:
		var page: Control = pages[key]
		page.set_meta(&"char_page", key)
		_detail_box.add_child(page)
	var show := func(key: String) -> void:
		_char_page = key
		for k in pages:
			(pages[k] as Control).visible = k == key
			(buttons[k] as Button).set_pressed_no_signal(k == key)
	for key in buttons:
		(buttons[key] as Button).pressed.connect(func():
			show.call(key)
			_fit_detail_height())
	show.call(_char_page if pages.has(_char_page) else "overview")

# THE HEADER (the owner, 8 Nov 2026): a bigger portrait beside a bigger name and
# game, the character's own line under them in quotes (it was an "About" card),
# and the rank as a BAR — "Rank N" beside it and "X/Y xp" under it — rather than
# a sentence about songs. What the next rank unlocks is the bar's hover.
func _character_header(ch: CharacterData) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	if ch.shown_portrait() != null:
		var tr := UITheme.crisp_tex(ch.shown_portrait(), CHAR_HEADER_PORTRAIT)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var art: Control = _trophy_room(RankBadge.wrap_character(tr, ch.id, true),
			GameStats.fracture_best(ch.id) >= 0)
		art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(art)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_child(_label(ch.display_name, CHAR_GREEN, UITheme.FONT_TITLE_LG, false, true))
	if ch.source_game != "":
		col.add_child(_label(ch.source_game, UITheme.TEXT_DIM, UITheme.FONT_LEAD, false, true))
	if ch.description != "":
		var quote := _prose("\u201c%s\u201d" % ch.description.strip_edges())
		quote.name = "Quote"
		col.add_child(quote)
	col.add_child(_character_rank_bar(ch))
	row.add_child(col)
	return row

const CHAR_RANK_BAR_H := 8

func _character_rank_bar(ch: CharacterData) -> Control:
	var p: Dictionary = GameRanks.character_progress(ch.id)
	var box := VBoxContainer.new()
	box.name = "RankBar"
	box.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UITheme.GAP)
	var rank := _label("Rank %d" % int(p["rank"]), UITheme.GOLD, UITheme.FONT_LABEL)
	rank.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(rank)
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = GameRanks.XP_PER_RANK
	bar.value = int(p["into"])
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, CHAR_RANK_BAR_H)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# The badge's own colours: a black well and a gold fill.
	var back := StyleBoxFlat.new()
	back.bg_color = RankBadge.BAR_BACK
	back.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UITheme.GOLD
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", back)
	bar.add_theme_stylebox_override("fill", fill)
	# What the next rank brings, said on the hover rather than on the panel.
	var said: String = Radio.character_rank_line(ch.id)
	bar.tooltip_text = said.get_slice(" · ", 1) if said.contains(" · ") else said
	line.add_child(bar)
	box.add_child(line)
	var xp := _label("%d/%d xp" % [int(p["into"]), GameRanks.XP_PER_RANK], UITheme.TEXT_DIM,
		UITheme.FONT_SMALL)
	xp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(xp)
	return box

func _character_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", UITheme.GAP)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return page

# OVERVIEW (the owner, 8 Nov 2026): the Level Up goal first, then the stats with
# the starting loadout BESIDE them — the loadout as pictures, each with its card
# on the hover and its own Collection page on a click.
func _character_overview(ch: CharacterData) -> Control:
	var page := _character_page()
	if ch.level_up_condition != "":
		var lv := _section_card("Level Up", CHAR_GREEN)
		lv.add_child(_label("Goal", UITheme.GOLD, UITheme.FONT_SMALL))
		lv.add_child(_prose(ch.level_up_condition))
		if ch.level_up_reward != "" and ch.level_up_reward.to_upper() != "N/A":
			lv.add_child(_label("Reward", UITheme.GOLD, UITheme.FONT_SMALL))
			lv.add_child(_prose(ch.level_up_reward))
		page.add_child(lv.get_meta(&"card"))

	var row := HBoxContainer.new()
	row.name = "StatsAndLoadout"
	row.add_theme_constant_override("separation", UITheme.GAP)
	# THE STATS AS A GRID OF TILES: Health and Gold, a big number over a small
	# name. A character gives no verbs any more (docs/players-design.md §3).
	var stats := _section_card("Base Stats", CHAR_GREEN)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", UITheme.GAP_TIGHT)
	grid.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)
	grid.add_child(_stat_tile("Health", str(ch.base_max_hp), Color(0.95, 0.45, 0.45)))
	grid.add_child(_stat_tile("Gold", str(ch.start_gold), UITheme.GOLD))
	stats.add_child(grid)
	var stats_card: Control = stats.get_meta(&"card")
	stats_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_card.size_flags_stretch_ratio = 3.0
	row.add_child(stats_card)

	var pieces: Array = _loadout_pieces(ch)
	if not pieces.is_empty():
		var kit := _section_card("Starting Loadout", CHAR_GREEN)
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", UITheme.GAP_TIGHT)
		flow.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)
		for piece in pieces:
			flow.add_child(_loadout_tile(piece))
		kit.add_child(flow)
		var kit_card: Control = kit.get_meta(&"card")
		kit_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kit_card.size_flags_stretch_ratio = 2.0
		row.add_child(kit_card)
	page.add_child(row)
	return page

const LOADOUT_TILE := 48

# What a character starts with, as [{kind, id, name, tex, text}]: the relics,
# then the loot. A random piece ("2 random fire trinkets") has no id and no page.
func _loadout_pieces(ch: CharacterData) -> Array:
	var out: Array = []
	for id in ch.starting_items:
		var it: ItemData = Data.get_item2(StringName(id))
		if it != null:
			out.append({"kind": "item", "id": it.id, "name": it.display_name,
				"tex": it.image, "text": it.description})
	for spec in ch.starting_loot:
		if not (spec is Dictionary):
			continue
		var kind: String = String(spec.get("type", ""))
		if spec.has("id"):
			var entry := {"type": kind, "id": StringName(spec["id"])}
			out.append({"kind": kind, "id": StringName(spec["id"]),
				"name": LootSystem.display_name(entry), "tex": LootSystem.art_texture(entry),
				"text": LootSystem.description(entry)})
		else:
			var n: int = int(spec.get("count", 1))
			var tag: String = String(spec.get("tag", "")).replace("_", " ")
			out.append({"kind": kind, "id": &"", "tex": null, "text": "",
				"name": "%d random %s%s" % [n, (tag + " ") if tag != "" else "",
					Plural.word(n, kind)]})
	return out

# One piece of the loadout: its picture, its card on the hover, its page on a
# click. Unseen, it is the silhouette and "???" the rest of the Collection shows.
func _loadout_tile(piece: Dictionary) -> Control:
	var kind: String = piece["kind"]
	var id: StringName = piece["id"]
	var seen: bool = id == &"" or GameStats.is_seen(kind, id)
	var name: String = String(piece["name"]) if seen else UNSEEN_NAME
	var card := {"title": name, "accent": UITheme.GOLD if seen else UNSEEN_TEXT,
		"art": piece["tex"],
		"subtitle": String(SEEN_KIND_NAMES.get(kind, kind.capitalize())),
		"lines": [String(piece["text"])] if seen and String(piece["text"]) != "" \
			else ([] if seen else ["Not seen yet."])}
	if id != &"":
		card["note"] = "Click to open its page."
	var tile: Control = GoalsBeatenView.picture_tile(piece["tex"],
		Vector2(LOADOUT_TILE, LOADOUT_TILE), name, 0, UITheme.BORDER, true,
		"?" if id == &"" else name, card)
	tile.name = "Loadout_%s_%s" % [kind, String(id)]
	tile.set_meta(&"loadout", "%s:%s" % [kind, String(id)])
	if not seen:
		_silhouette(tile)
	if id != &"":
		tile.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tile.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed \
					and ev.button_index == MOUSE_BUTTON_LEFT:
				tile.accept_event()
				_open_entry.call_deferred(kind, id))
	return tile

const LOOT_SUB_OF := {"scroll": LOOT_SCROLLS, "pill": LOOT_PILLS, "potion": LOOT_POTIONS,
	"card": LOOT_CARDS, "wand": LOOT_WANDS, "trinket": LOOT_TRINKETS, "bag": LOOT_BAGS,
	"weapon": LOOT_WEAPONS, "evolution": LOOT_EVOLUTIONS}

# OPEN ANOTHER ENTRY'S PAGE from a link: switch to its tab (and Loot sub-tab),
# clear that tab's search so the entry is in the grid, and select its cell, so
# ◀ ▶ carry on from there. Every cell is tagged with its entry (`_veil`). An
# entry the grid leaves out (Hide unseen) opens as the "???" page.
func _open_entry(kind: String, id) -> void:
	var tab: int = -1
	var search_key: String = ""
	match kind:
		"game": tab = Tab.GAMES; search_key = "games"
		"item": tab = Tab.ITEMS; search_key = "items"
		"character": tab = Tab.CHARACTERS; search_key = "characters"
		"enemy": tab = Tab.ENEMIES; search_key = "enemies"
		"boss": tab = Tab.BOSSES; search_key = "enemies"
		"event": tab = Tab.EVENTS; search_key = "events"
		"object": tab = Tab.OBJECTS; search_key = "objects"
		"shopkeeper": tab = Tab.SHOPKEEPERS; search_key = "shopkeepers"
		"location": tab = Tab.LOCATIONS; search_key = "locations"
		_:
			if LOOT_SUB_OF.has(kind):
				tab = Tab.LOOT
				_loot_sub = LOOT_SUB_OF[kind]
				search_key = _loot_sub
	if tab < 0:
		return
	if search_key != "":
		_search[search_key] = ""
	_set_tab(tab)
	var want: String = "%s:%s" % [kind, String(id)]
	for i in _nav.size():
		var panel = _nav[i]["panel"]
		if is_instance_valid(panel) and String(panel.get_meta(&"entry", "")) == want:
			_select(i)
			return
	_show_unseen_detail(kind, null)

func _character_progress(ch: CharacterData) -> Control:
	var page := _character_page()
	# No Fractures card: the 🏆 on the portrait carries the highest Fracture won
	# at, written on the cup (RankBadge), and that is the record the owner wanted.
	# The character's own record, drawn the way a game's is (GoalsBeatenView):
	# every goal beaten as this character, as pictures by kind with the card on
	# the hover — and the whole enemy and boss roster, the ones not yet beaten
	# dimmed.
	var goals := _section_card("Goals beaten as %s" % ch.display_name, CHAR_GREEN)
	GoalsBeatenView.add_character_kinds(goals, ch, true)
	page.add_child(goals.get_meta(&"card"))
	return page

# THE GAMES, AS COVERS — the same tiles an influence list draws: the name on the
# hover, the game's page on a click, how many times in the corner. Both lists are
# about games played AS this character: a level-up taken through a Mysterious Mask
# is on the game's page, not here (GameStats.games_for_character). The level-up
# notes live on the game's page too, under its character goals.
func _character_games(ch: CharacterData) -> Control:
	var page := _character_page()
	var beaten: Array = GameStats.games_beaten_by(ch.id)
	var won := _section_card("Games beaten (%d)" % beaten.size(), CHAR_GREEN)
	if beaten.is_empty():
		won.add_child(_prose("%s has not beaten a game yet." % ch.display_name, UITheme.TEXT_DIM))
	else:
		won.add_child(_game_cover_flow(_log_ids(beaten), _log_counts(beaten, "beaten")))
	page.add_child(won.get_meta(&"card"))

	var levelled_at: Array = GameStats.games_for_character(ch.id)
	var lv := _section_card("Levelled up at (%d)" % levelled_at.size(), CHAR_GREEN)
	if levelled_at.is_empty():
		lv.add_child(_prose("No level-ups yet.", UITheme.TEXT_DIM))
	else:
		lv.add_child(_game_cover_flow(_log_ids(levelled_at), _log_counts(levelled_at, "levels")))
	page.add_child(lv.get_meta(&"card"))
	return page

# One stat as a tile: the number big, its name small under it.
func _stat_tile(name: String, value: String, color: Color) -> Control:
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", _tight_box(Color(color.r, color.g, color.b, 0.35)))
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", UITheme.GAP_NONE)
	vb.add_child(_label(value, color, UITheme.FONT_SUB, true))
	vb.add_child(_label(name, UITheme.TEXT_DIM, UITheme.FONT_TINY, true))
	tile.add_child(vb)
	return tile

# The ids, and {id: count}, out of a GameStats log list.
func _log_ids(rows: Array) -> Array:
	return rows.map(func(r): return r["id"])

func _log_counts(rows: Array, key: String) -> Dictionary:
	var out: Dictionary = {}
	for r in rows:
		out[r["id"]] = int(r.get(key, 0))
	return out

# ------------------------------------------------------------------
# Enemies tab (2.0 goal-enemies + bosses)
# ------------------------------------------------------------------

# The roster the Enemies/Bosses tab draws from — normal goal-enemies on the
# Enemies tab, the boss roster on the Bosses tab (they are separate tabs now).
func _enemy_source() -> Array:
	return Data.all_bosses() if _tab == Tab.BOSSES else Data.all_goal_enemies()

func _enemy_game_type_index(e: GoalEnemyData) -> int:
	# Map the enemy's lowercased game_type onto the GAME_TYPE_NAMES ordering
	# (Action, Strategy, Deckbuilder, Traditional).
	match String(e.game_type).to_lower():
		"action": return 0
		"strategy": return 1
		"deckbuilder": return 2
		"traditional": return 3
		_: return -1

func _build_enemies() -> void:
	var row := _controls_row()
	row.add_child(_search_box("enemies"))
	row.add_child(VSeparator.new())
	row.add_child(_label("Sort:", Color(0.7, 0.7, 0.75), 12))
	row.add_child(_sort_button("A-Z", _enemies_sort == "name", func(): _enemies_sort = "name"; _refresh()))
	row.add_child(_sort_button("Tier", _enemies_sort == "tier", func(): _enemies_sort = "tier"; _refresh()))
	row.add_child(_sort_button("Damage", _enemies_sort == "damage", func(): _enemies_sort = "damage"; _refresh()))
	row.add_child(_sort_button("Ability", _enemies_sort == "ability", func(): _enemies_sort = "ability"; _refresh()))
	row.add_child(VSeparator.new())
	var type_opt := OptionButton.new()
	type_opt.add_item("All Types")
	for n in GAME_TYPE_NAMES:
		type_opt.add_item(n)
	for i in type_opt.item_count:
		if (i == 0 and _enemies_type == "all") or type_opt.get_item_text(i).to_lower() == _enemies_type:
			type_opt.select(i)
			break
	type_opt.item_selected.connect(func(idx):
		_enemies_type = "all" if idx == 0 else type_opt.get_item_text(idx).to_lower()
		_refresh())
	row.add_child(type_opt)
	_add_count_label(row)
	_grid_and_detail()
	_populate_enemies()

func _populate_enemies() -> void:
	_clear_children(_grid)
	var term: String = _search["enemies"].to_lower()
	var source: Array = _enemy_source()
	var total: int = source.size()
	var list: Array = []
	for e in source:
		if e == null:
			continue
		if _enemies_type != "all" and String(e.game_type).to_lower() != _enemies_type:
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen(_enemy_kind(), e.id):
			continue
		if term != "" and not (term in e.display_name.to_lower() \
				or term in e.goal.to_lower() \
				or term in e.source_game.to_lower()):
			continue
		list.append(e)
	match _enemies_sort:
		"tier":
			list.sort_custom(func(a, b): return a.tier_index() < b.tier_index() if a.tier_index() != b.tier_index() else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		"damage":
			list.sort_custom(func(a, b): return a.damage > b.damage if a.damage != b.damage else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		"ability":
			# EVERYTHING THAT DOES SOMETHING, FIRST. An ability is the one thing about
			# a body that isn't a number — "which of these has a trick" is the question
			# the roster is browsed with, and it was the one cut of it the tab couldn't
			# make. Bodies carrying MORE of them sort above bodies carrying one, and
			# the plain ones fall to the bottom in A-Z as they always were.
			list.sort_custom(func(a, b):
				var ca: int = a.abilities.size()
				var cb: int = b.abilities.size()
				if ca != cb:
					return ca > cb
				return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		_:
			list.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	for e in list:
		_grid.add_child(_enemy_cell(e))
	if list.is_empty():
		var noun: String = "bosses" if _tab == Tab.BOSSES else "enemies"
		_grid.add_child(_label("No %s match." % noun, Color(0.55, 0.55, 0.6), 13))
	_set_count(list.size(), total)

# By GAME TYPE, bosses included. Bosses used to be one flat orange, which made
# the Bosses tab the one grid whose colours said nothing; the ☠ on the name is
# what marks a boss, and the colour means the same thing on both tabs.
func _enemy_accent(e: GoalEnemyData) -> Color:
	var ti := _enemy_game_type_index(e)
	return _game_type_color(ti) if ti >= 0 else Color(0.85, 0.4, 0.4)

func _enemy_cell(e: GoalEnemyData) -> Control:
	var ac := _enemy_accent(e)
	var cell := _cell(ac, func(): _show_enemy_detail(e))
	cell.panel.custom_minimum_size = Vector2(GRID_ENEMY_SIZE + CELL_PAD + CELL_TEXT_SLACK, 0)
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	if e.image != null:
		vb.add_child(_image_with_bg(e.image, GRID_ENEMY_SIZE, ac))
	var name_text: String = ("☠ " if e.is_boss() else "") + e.display_name
	var nm := _label(name_text, ac, GRID_NAME_FONT, true, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(nm)
	# NAME, THEN TYPE AND TIER — and that is the whole caption. Damage and the
	# footprint used to follow it, and between them they could make a tile four
	# lines of text under a 58px picture: the art was the smallest thing in its own
	# box. Both are still in the detail panel, where the footprint is a drawn board
	# rather than "▦ 2 x 2" — which is the reading that was worth having anyway.
	var tier: String = ENEMY_TIER_NAMES[clampi(e.tier_index(), 0, 3)]
	var kind: String = "BOSS" if e.is_boss() else String(e.game_type).capitalize()
	vb.add_child(_label("%s  •  %s" % [kind, tier], Color(0.7, 0.7, 0.75), GRID_META_FONT, true))
	return _veil(cell.panel, _enemy_kind(), e.id)

# One game this enemy has been beaten at: its cover, how many times it fell
# there, and the note — matching the Atlas's beaten-enemies rows, since it is the
# same record seen from the enemy's side. Editable here too.
func _enemy_game_row(enemy: GoalEnemyData, entry: Dictionary) -> Control:
	var game: GameData = Data.get_game(StringName(entry["id"]))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		UITheme.flat(CELL_BG, 6, 9, 1, UITheme.BORDER))
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", UITheme.GAP)
	panel.add_child(body)

	if game != null and game.cover_image != null:
		var art := TextureRect.new()
		art.texture = game.cover_image
		art.custom_minimum_size = Vector2(54, 40)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		body.add_child(art)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", UITheme.GAP)
	col.add_child(top)
	var name_label := Label.new()
	name_label.text = game.display_name if game != null else String(entry["id"])
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	name_label.add_theme_color_override("font_color", UITheme.TEXT)
	top.add_child(name_label)
	var times := Label.new()
	times.text = "beaten ×%d" % int(entry["beaten"])
	times.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	times.add_theme_color_override("font_color", UITheme.SUCCESS)
	top.add_child(times)

	var note_text: String = String(entry["note"]).strip_edges()
	var note := Label.new()
	note.text = note_text if note_text != "" else "No note written for this one."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	note.add_theme_color_override("font_color",
		UITheme.GOLD if note_text != "" else Color(0.55, 0.55, 0.6))
	col.add_child(note)

	if game != null:
		var edit := HoverButton.new()
		edit.text = "✎ Edit note" if note_text != "" else "✎ Add note"
		edit.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		edit.pressed.connect(func():
			EnemyNoteModal.open(self, game, enemy, func(): _show_enemy_detail(enemy)))
		col.add_child(edit)
	return panel

func _show_enemy_detail(e: GoalEnemyData) -> void:
	# Opened from a link as well as from its cell, so it checks for itself.
	if not GameStats.is_seen(("boss" if e.is_boss() else "enemy"), e.id):
		_show_unseen_detail(("boss" if e.is_boss() else "enemy"), e.image)
		return
	_set_detail_open(true)
	_set_detail_width(GAME_DETAIL_PANEL_W)
	_clear_children(_detail_box)
	var ac := _enemy_accent(e)
	if e.image != null:
		var img := _image_with_bg(e.image, DETAIL_ENEMY_SIZE, ac, false, DETAIL_IMAGE_PAD)
		img.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_detail_box.add_child(img)
	_detail_box.add_child(_label(("☠ " if e.is_boss() else "") + e.display_name, ac, 18, true))
	var genre: String = String(e.game_type).capitalize()
	_detail_box.add_child(_detail_meta(("Boss  •  %s" % genre) if e.is_boss() else genre, ac))
	if e.source_game != "":
		_detail_box.add_child(_label("From: %s" % e.source_game, Color(0.65, 0.7, 0.8), 11, false, true))
	_detail_box.add_child(HSeparator.new())
	var goal_head := _detail_section("Goal")
	goal_head.tooltip_text = "%s goal" % String(e.goal_type).capitalize()
	goal_head.mouse_filter = Control.MOUSE_FILTER_PASS
	_detail_box.add_child(goal_head)
	_detail_box.add_child(_label(e.goal, Color(0.9, 0.85, 0.55), 13, false, true))
	_detail_box.add_child(_detail_section("Threat"))
	_detail_box.add_child(_kv("Tier", ENEMY_TIER_NAMES[clampi(e.tier_index(), 0, 3)]))
	_detail_box.add_child(_kv("Damage / game", str(e.damage)))
	_detail_box.add_child(_kv("Health", str(e.health)))
	# Grid size, drawn: the battlefield with this enemy's art on the cells it fills.
	_detail_box.add_child(_detail_section("▦ Grid Size"))
	_detail_box.add_child(_footprint_board(e, ac, 30))
	var fp := _label(_footprint_text(e), Color(0.7, 0.72, 0.78), 11, true, true)
	_detail_box.add_child(fp)
	if e.is_boss():
		_detail_box.add_child(_label("Bombs can't remove a boss — only its goal does.", Color(0.9, 0.6, 0.45), 11, false, true))
	if String(e.tag) != "":
		_detail_box.add_child(_detail_section("Synergy Tag"))
		_detail_box.add_child(_label(String(e.tag), Color(0.73, 0.55, 0.78), 11, false, true))
	# ABILITIES (§7.6) — the second half of what this enemy is, and the half a
	# player looking it up in the encyclopedia is most likely to be looking it up
	# FOR. Straight off the resource here, not off a board entry: this screen is
	# about the roster and there is no body standing anywhere.
	if not e.abilities.is_empty():
		_detail_box.add_child(_detail_section("⚠ Abilities"))
		for row in e.abilities:
			var ad: AbilityData = Data.get_ability(StringName(row.get("id", &"")))
			if ad == null:
				continue
			_detail_box.add_child(_label("%s  (%s)" % [
				ad.display_name, String(ad.kind).capitalize()],
				Color(1.0, 0.78, 0.28), 12, true, true))
			_detail_box.add_child(_label(
				ad.describe(int(row.get("amount", 0)), String(row.get("text", ""))),
				Color(0.72, 0.74, 0.8), 11, false, true))
	# PHASES (§7.6) — a boss several bodies deep asks for something different each
	# time Undying brings it back, so the goal above is only the first of them.
	if e.phase_count() > 1:
		_detail_box.add_child(_detail_section("↻ Phases (%d)" % e.phase_count()))
		for i in range(e.phase_count()):
			# A phase that is somebody else (the Coven's second body is the
			# Tormentor) is named, and one with abilities of its own lists them —
			# the Abilities section above is only the FIRST body's then.
			var who: String = e.name_at(i)
			_detail_box.add_child(_label("%d. %s%s  (%s)" % [
				i + 1, "" if who == e.display_name else who + " — ", e.goal_at(i),
				String(e.goal_type_at(i)).capitalize()],
				Color(0.86, 0.66, 1.0), 11, false, true))
			if e.has_phase_abilities() and e.ability_text_at(i) != "":
				_detail_box.add_child(_label("    ⚠ " + e.ability_text_at(i),
					Color(0.72, 0.74, 0.8), 11, false, true))

# ------------------------------------------------------------------
# Scrolls tab (2.0 catalog — revealed reference)
# ------------------------------------------------------------------

	# Where this enemy has actually been fought, and what the player wrote about
	# it — the same record the Atlas shows on a game, read from the other side.
	var fought: Array = GameStats.games_for_enemy(e.id)
	var possible: int = GameLoop2.possible_games_for(e)
	_detail_box.add_child(HSeparator.new())
	_detail_box.add_child(_detail_section("Games beaten in (%d / %d)"
		% [fought.size(), maxi(possible, fought.size())]))
	if fought.is_empty():
		_detail_box.add_child(_label("Not beaten anywhere yet.",
			Color(0.55, 0.55, 0.6), 12, false, true))
	for entry in fought:
		_detail_box.add_child(_enemy_game_row(e, entry))

# The Loot tab: one sub-tab row over one grid. Both halves are the same shape — a
# search box, a count and a flow of cards — so the switch changes what is in the
# grid and nothing about the furniture around it.
# Every piece the Loot tab lists, across all its sub-tabs — the number on the tab.
# Evolutions are recipes rather than pieces (each one's result is a weapon already
# counted), so they are not in it.
static func loot_total() -> int:
	return Data.all_scrolls().size() + Data.all_pills().size() \
		+ Data.all_potions().size() + Data.all_cards().size() + Data.all_wands().size() \
		+ Data.all_trinkets().size() + Data.all_bags().size() + Data.all_weapons().size()

func _build_loot() -> void:
	# NINE SUB-TABS DO NOT FIT ONE ROW AT 1280, so the row FLOWS: the buttons wrap
	# onto a second line rather than setting a minimum width the modal would have to
	# grow past the canvas to honour (see the note below).
	var bg := PanelContainer.new()
	bg.add_theme_stylebox_override("panel", _flat(Color(0, 0, 0, 0.35)))
	var subs := HFlowContainer.new()
	subs.add_theme_constant_override("h_separation", UITheme.GAP_TIGHT)
	subs.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)
	subs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bg.add_child(subs)
	_content.add_child(bg)
	subs.add_child(_loot_sub_button("📜  Scrolls (%d)" % Data.all_scrolls().size(), LOOT_SCROLLS))
	subs.add_child(_loot_sub_button("💊  Pills (%d)" % Data.all_pills().size(), LOOT_PILLS))
	subs.add_child(_loot_sub_button("🧪  Potions (%d)" % Data.all_potions().size(),
		LOOT_POTIONS))
	subs.add_child(_loot_sub_button("🃏  Cards (%d)" % Data.all_cards().size(), LOOT_CARDS))
	subs.add_child(_loot_sub_button("🪄  Wands (%d)" % Data.all_wands().size(), LOOT_WANDS))
	subs.add_child(_loot_sub_button("◆  Trinkets (%d)" % Data.all_trinkets().size(),
		LOOT_TRINKETS))
	subs.add_child(_loot_sub_button("🎒  Bags (%d)" % Data.all_bags().size(), LOOT_BAGS))
	subs.add_child(_loot_sub_button("⚔  Weapons (%d)" % Data.all_weapons().size(),
		LOOT_WEAPONS))
	subs.add_child(_loot_sub_button("⟳  Evolutions (%d)" % Data.all_evolutions().size(),
		LOOT_EVOLUTIONS))

	var row := _controls_row()
	row.add_child(_search_box(_loot_sub))
	# WHAT THE TAB IS, said once, where the difference between the halves actually
	# matters: a scroll hides behind a shared Unidentified art, a pill hides behind
	# a colour, and a potion hides behind a bottle it does NOT own — so a potion's
	# own art can be shown here where a pill's capsule cannot.
	#
	# IT WRAPS, and it has to. A Label with `autowrap_mode` OFF reports its whole
	# line as its MINIMUM width, so this note was not sharing its row — it was
	# setting the row's width, and through it the compendium's. Picking a sub-tab
	# with a long note once took the modal's minimum width past the 1280 canvas
	# (1405 at the worst) — and a PanelContainer that cannot fit GROWS rather than
	# shrinking, so the whole panel widened and carried its ✕ Close button off the
	# right edge of the screen. Wrapping, the note's minimum is its longest WORD,
	# and it takes whatever the search box and the count leave.
	# THE NOTE IS THE SUB-TAB'S TOOLTIP now (`_loot_sub_button`), not a line here.
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.size_flags_stretch_ratio = 2.0
	row.add_child(gap)
	_add_count_label(row)
	_grid_and_detail()
	_populate_loot()

# The line under the sub-tabs, per half. A POTION'S IDENTIFIED ART IS NOT A
# PER-RUN SECRET the way a pill's capsule is: the bottle it wears is dealt fresh
# every run, but what it looks like once you know it is a fact about the potion,
# so the catalog draws it (docs/potions-design.md §9.2). Six of the fifteen have
# no art of their own and keep wearing a vial forever, which is the design (§6.3).
func _loot_note(sub: String = "") -> String:
	match sub if sub != "" else _loot_sub:
		LOOT_PILLS:
			return ("Revealed reference. Every run deals these a random colour out of "
				+ "13, so the capsule here is a stand-in, not the one you'll be holding.")
		LOOT_POTIONS:
			return ("Revealed reference — including both verbs. Every run deals these "
				+ "a bottle out of 37, so the colour you'll be holding is not this one.")
		LOOT_CARDS:
			# THE ONE HALF OF THIS TAB THAT SPOILS NOTHING (docs/cards-design.md §2).
			# The other three are a catalog of things a run hides from you; a card is
			# readable the moment it is in the pack, so this page is a reference to
			# what you will actually be shown rather than a peek behind anything. What
			# a run does hide is which card is lying face down on a square, and the
			# deck icon each cell wears is exactly what the board shows you of it.
			return ("Revealed reference — and a card hides nothing in a run either. "
				+ "Face down on the floor it shows only its deck, which is the icon here.")
		LOOT_WANDS:
			return ("Revealed reference — including the charges. Every run deals these "
				+ "a material out of 28, so the stick you'll be holding is not this one.")
		LOOT_TRINKETS:
			return ("Nothing hidden: a trinket works from wherever it sits in the pack, "
				+ "and some care what is next to it.")
		LOOT_BAGS:
			return "Nothing hidden: a bag is more pack, and what is inside it rides along."
		LOOT_WEAPONS:
			return ("Nothing hidden: a weapon charges from its own goal, once a game, "
				+ "won or lost — then you aim the swing at the board.")
		LOOT_EVOLUTIONS:
			return ("A weapon grows into another when the run holds what it asks for. "
				+ "Where those things sit does not matter.")
		_:
			return "Revealed reference — a run hides all of this until you identify it."

func _loot_sub_button(label: String, sub: String) -> Button:
	# A full _refresh rather than a repopulate: the sub-tabs carry their own search
	# term and their own note, and both live outside the grid.
	var b := _sort_button(label, _loot_sub == sub, func():
		_loot_sub = sub
		_refresh())
	b.tooltip_text = _loot_note(sub)
	_compact(b)
	return b

func _populate_loot() -> void:
	match _loot_sub:
		LOOT_PILLS:
			_populate_pills()
		LOOT_POTIONS:
			_populate_potions()
		LOOT_CARDS:
			_populate_cards()
		LOOT_WANDS:
			_populate_wands()
		LOOT_TRINKETS:
			_populate_trinkets()
		LOOT_BAGS:
			_populate_bags()
		LOOT_WEAPONS:
			_populate_weapons()
		LOOT_EVOLUTIONS:
			_populate_evolutions()
		_:
			_populate_scrolls()

# --- loot cells, drawn the way items are --------------------------------------
#
# EVERY LOOT KIND IS A GRID OF PICTURES NOW, with the words in the popup, the way
# the Items tab has always been. The sub-tabs used to be walls of 300px text
# cards: a dozen pieces to a screen, and nothing to scan by. A cell is the art,
# the name and one caption line; a click opens everything the old card said.
#
# A PIECE WITH NO ART OF ITS OWN LOOPS THROUGH ITS DISGUISES. A pill, a wand and
# six of the potions have no identified picture — in a run they wear whatever
# capsule, stick or vial the run dealt them. So the cell cycles through that
# whole alphabet at random rather than standing one in: it shows what the piece
# actually looks like in a run (any of these) without pinning it to one colour,
# which would teach an association the game randomises on purpose.

# How long one disguise stays up. Each cell starts on its own random frame and
# runs a slightly different clock, so a grid of them does not flip in unison.
const LOOT_CYCLE_SEC := 0.9
const LOOT_CYCLE_JITTER := 0.35

# Its OWN generator, never the global stream: the Collection can be opened
# mid-run, and reading a page must not move a seeded run's dice.
var _cycle_rng: RandomNumberGenerator = null

func _cycle_dice() -> RandomNumberGenerator:
	if _cycle_rng == null:
		_cycle_rng = RandomNumberGenerator.new()
		_cycle_rng.randomize()
	return _cycle_rng

# Every texture that loads out of `folder` for `bases`, in order.
func _textures(folder: String, bases: Array) -> Array:
	var out: Array = []
	for base in bases:
		var path := "res://images2.0/%s/%s.png" % [folder, base]
		if ResourceLoader.exists(path):
			var tex: Texture2D = load(path)
			if tex != null:
				out.append(tex)
	return out

# The framed picture for a loot piece. One texture is drawn as it is; several are
# looped through at random (see above). Null when there is nothing to draw.
func _loot_art(art: Array, size: int, border: Color, pad: int = IMAGE_PAD) -> Control:
	if art.is_empty():
		return null
	var dice := _cycle_dice()
	var frame := _image_with_bg(art[dice.randi_range(0, art.size() - 1)], size, border,
		false, pad)
	if art.size() > 1:
		var tr: TextureRect = frame.get_child(0)
		var timer := Timer.new()
		timer.wait_time = LOOT_CYCLE_SEC + dice.randf_range(0.0, LOOT_CYCLE_JITTER)
		timer.autostart = true
		timer.timeout.connect(func():
			var tex: Texture2D = art[dice.randi_range(0, art.size() - 1)]
			if tex == tr.texture:
				tex = art[(art.find(tex) + 1) % art.size()]
			tr.texture = tex
			UITheme.apply_crisp(tr, tex))
		frame.add_child(timer)
	return frame

# A loot cell: art, name, one caption line — `_item_cell`'s shape. `body` fills
# the popup below the heading, and is only run when the cell is opened.
func _loot_cell(art: Array, name_text: String, col: Color, caption: String,
		meta: String, body: Callable) -> Control:
	var cell := _cell(col, func(): _show_loot_detail(art, name_text, col, meta, body))
	cell.panel.custom_minimum_size = Vector2(GRID_ITEM_SIZE + CELL_PAD + CELL_TEXT_SLACK, 0)
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	var pic := _loot_art(art, GRID_ITEM_SIZE, col)
	if pic != null:
		vb.add_child(pic)
	var nm := _label(name_text, col, GRID_NAME_FONT, true, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(nm)
	if caption != "":
		vb.add_child(_label(caption.to_upper(), col, GRID_META_FONT, true, true))
	return cell.panel

func _show_loot_detail(art: Array, name_text: String, col: Color, meta: String,
		body: Callable) -> void:
	_set_detail_open(true)
	_clear_children(_detail_box)
	_detail_game = null
	var pic := _loot_art(art, DETAIL_ITEM_SIZE, col, DETAIL_IMAGE_PAD)
	if pic != null:
		pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_detail_box.add_child(pic)
	_detail_box.add_child(_label(name_text, col, 18, true, true))
	if meta != "":
		_detail_box.add_child(_detail_meta(meta, col))
	_detail_box.add_child(HSeparator.new())
	body.call(_detail_box)

func _body_text(vb: VBoxContainer, text: String) -> void:
	vb.add_child(_label(text if text.strip_edges() != "" else "—",
		Color(0.85, 0.85, 0.88), 13, false, true))

func _source_line(vb: VBoxContainer, source: String) -> void:
	if source != "":
		vb.add_child(_label("From: %s" % source, Color(0.65, 0.7, 0.8), 11, false, true))

func _populate_scrolls() -> void:
	_clear_children(_grid)
	var term: String = _search["scrolls"].to_lower()
	var scrolls: Array = Data.all_scrolls()
	scrolls.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
	var shown: int = 0
	for s in scrolls:
		if not (s is ScrollData):
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("scroll", s.id):
			continue
		if term != "" and not (term in s.display_name.to_lower()):
			continue
		_grid.add_child(_scroll_cell(s))
		shown += 1
	_set_count(shown, Data.all_scrolls().size())

# A scroll: its revealed art where it has one, the shared Unidentified sheet where
# it does not — a scroll's disguise is one picture for all of them, so there is
# nothing to loop through.
func _scroll_cell(s: ScrollData) -> Control:
	var pcol := _preference_color(s.preference)
	var art: Array = _textures("scrolls", [s.art_file()]) if s.art_file() != "" else []
	if art.is_empty():
		art = _textures("scrolls", ["Unidentified"])
	return _veil(_loot_cell(art, s.display_name, pcol, s.preference,
		"%s Preference" % s.preference, func(vb: VBoxContainer):
			_body_text(vb, _scroll_effect_text(s))
			_source_line(vb, s.reference)), "scroll", s.id)

func _preference_color(pref: String) -> Color:
	match pref.to_lower():
		"positive": return Color(0.3, 0.8, 0.44)
		"negative": return Color(0.9, 0.35, 0.3)
		_: return Color(0.55, 0.66, 0.85)

# Plain-language summary of a 2.0 scroll: the sheet's authored Description where
# there is one, the assembled ops where there is not. The catalog used to keep its
# own copy of that assembly, one wording adrift from the pack's — it is
# ScrollSystem.scroll_text for both surfaces now.
func _scroll_effect_text(s: ScrollData) -> String:
	return ScrollSystem.scroll_text(s)

func _populate_pills() -> void:
	_clear_children(_grid)
	var term: String = _search["pills"].to_lower()
	var pills: Array = Data.all_pills()
	pills.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
	var shown: int = 0
	var capsules: Array = _textures("pills", PillSystem.COLORS)
	for p in pills:
		if not (p is PillData):
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("pill", p.id):
			continue
		if term != "" and not (term in p.display_name.to_lower()):
			continue
		_grid.add_child(_pill_cell(p, capsules))
		shown += 1
	_set_count(shown, Data.all_pills().size())

# A pill: the run's capsules, looped, then BOTH DOSES in the popup. A pill is one
# resource with two effects — the 5% horse roll is the same colour and the same
# identification, so a page that showed only the normal dose would be describing
# half of what taking one can do (§4.3).
func _pill_cell(p: PillData, capsules: Array) -> Control:
	var pcol := _preference_color(p.preference)
	return _veil(_loot_cell(capsules, p.display_name, pcol, p.preference,
		"%s Preference" % p.preference, func(vb: VBoxContainer):
			vb.add_child(_pill_dose("Normal dose", p.line(false), Color(0.85, 0.85, 0.88)))
			vb.add_child(_pill_dose("Horse dose (5%)", p.line(true), Color(0.95, 0.82, 0.55)))), "pill", p.id)

func _populate_potions() -> void:
	_clear_children(_grid)
	var term: String = _search["potions"].to_lower()
	var potions: Array = Data.all_potions()
	potions.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
	var shown: int = 0
	var vials: Array = _textures("potions_unidentified", PotionSystem.COLORS)
	for p in potions:
		if not (p is PotionData):
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("potion", p.id):
			continue
		if term != "" and not (term in p.display_name.to_lower()):
			continue
		_grid.add_child(_potion_cell(p, vials))
		shown += 1
	_set_count(shown, Data.all_potions().size())

# A potion: its identified bottle where there is one — that is a fact about the
# potion, not a per-run secret (docs/potions-design.md §9.2) — and the run's vials,
# looped, for the rows that have none and wear a vial forever (§6.3). Then BOTH
# VERBS: the choice between them is what the kind is for (§6.5).
func _potion_cell(p: PotionData, vials: Array) -> Control:
	var pcol := _preference_color(p.preference)
	var art: Array = _textures("potions_identified", [p.art_file()]) \
		if p.art_file() != "" else []
	if art.is_empty():
		art = vials
	return _veil(_loot_cell(art, p.display_name, pcol, p.rarity,
		"%s  ·  %s Preference" % [p.rarity, p.preference], func(vb: VBoxContainer):
			vb.add_child(_pill_dose("Quaff", p.quaff_text, Color(0.85, 0.85, 0.88)))
			vb.add_child(_pill_dose("Throw", p.throw_text if p.has_throw()
				else "Nothing — this one cannot be thrown.", Color(0.78, 0.72, 0.95)))
			_source_line(vb, p.reference)), "potion", p.id)

func _populate_cards() -> void:
	_clear_children(_grid)
	var term: String = _search["cards"].to_lower()
	var cards: Array = Data.all_cards()
	cards.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
	var shown: int = 0
	for c in cards:
		if not (c is CardData):
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("card", c.id):
			continue
		if term != "" and not (term in c.display_name.to_lower()):
			continue
		_grid.add_child(_card_cell(c))
		shown += 1
	_set_count(shown, Data.all_cards().size())

# A card: its face in the grid, and BOTH SIDES in the popup. The face is what the
# pack draws and the deck icon is what the board draws while it lies face down,
# and the whole of what the kind withholds is the difference between them.
#
# No Preference, because a card has none (docs/cards-design.md §2). The deck and
# the source game take that line instead: they are what the icon means.
func _card_cell(c: CardData) -> Control:
	var ccol := Color(0.86, 0.72, 0.44)
	var face: Texture2D = _card_art("cards", c.art_file())
	var back: Texture2D = _card_art("cards_icons", c.icon_file())
	var art: Array = [face] if face != null else ([back] if back != null else [])
	var deck: String = c.set_name if c.set_name != "" else "Card"
	return _veil(_loot_cell(art, c.display_name, ccol, c.rarity, "%s  ·  %s" % [c.rarity, deck],
		func(vb: VBoxContainer):
			if back != null:
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", UITheme.GAP)
				var icon: Control = UITheme.crisp_tex(back, 28)
				icon.modulate = Color(1, 1, 1, 0.75)
				row.add_child(icon)
				var said := _label("Face down on the floor, it shows only this.",
					Color(0.7, 0.7, 0.75), 11, false, true)
				said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				said.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				row.add_child(said)
				vb.add_child(row)
			_body_text(vb, c.description)
			_source_line(vb, c.source_game)), "card", c.id)

# THE CURSES TAB: a search box, the count, and the grid. A curse today IS a card
# in the pack (`type: card`), so it is seen under "card" (GameStats.see_loot) and
# drawn on the loot cells; a curse that is not loot gets its own cell here when
# there is one.
func _build_curses() -> void:
	var row := _controls_row()
	row.add_child(_search_box("curses"))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.size_flags_stretch_ratio = 2.0
	row.add_child(gap)
	_add_count_label(row)
	_grid_and_detail()
	_populate_curses()

func _populate_curses() -> void:
	_clear_children(_grid)
	var term: String = _search["curses"].to_lower()
	var curses: Array = Data.all_curse_cards()
	curses.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
	var shown: int = 0
	for c in curses:
		if not (c is CardData):
			continue
		if (term != "" or _hide_unseen) and not GameStats.is_seen("card", c.id):
			continue
		if term != "" and not (term in c.display_name.to_lower()):
			continue
		_grid.add_child(_curse_cell(c))
		shown += 1
	_set_count(shown, Data.all_curse_cards().size())

const CURSE_COLOR := Color(0.85, 0.55, 0.9)

# A curse: its picture, its keywords as the caption, and what it does.
func _curse_cell(c: CardData) -> Control:
	var face: Texture2D = _card_art(c.art_folder, c.art_file())
	var art: Array = [face] if face != null else []
	var words: String = ", ".join(Array(c.keywords)) if not c.keywords.is_empty() else "Curse"
	return _veil(_loot_cell(art, c.display_name, CURSE_COLOR, words, "Curse  ·  %s" % words,
		func(vb: VBoxContainer):
			_body_text(vb, c.description)
			_source_line(vb, c.source_game)), "card", c.id)

func _populate_wands() -> void:
	_clear_children(_grid)
	var term: String = _search["wands"].to_lower()
	var wands: Array = Data.all_wands()
	wands.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
	var shown: int = 0
	var sticks: Array = _textures("wands_unidentified", WandSystem.MATERIALS)
	for w in wands:
		if not (w is WandData):
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("wand", w.id):
			continue
		if term != "" and not (term in w.display_name.to_lower()):
			continue
		_grid.add_child(_wand_cell(w, sticks))
		shown += 1
	_set_count(shown, Data.all_wands().size())

# A wand: the potion's page plus the two facts only a wand has — how many CHARGES
# it ships with, and what it wants pointed at it. No wand has a picture of its own
# (docs/wands-design.md §6.3), so every one loops the run's sticks.
func _wand_cell(w: WandData, sticks: Array) -> Control:
	var wcol := _preference_color(w.preference)
	return _veil(_loot_cell(sticks, w.display_name, wcol, w.rarity,
		"%s  ·  %s Preference" % [w.rarity, w.preference], func(vb: VBoxContainer):
			vb.add_child(_label("%s  ·  %s" % [
				Plural.count(w.starting_charges(), "charge"), _wand_aim_words(w)],
				Color(0.55, 0.74, 0.86), 12, false, true))
			_body_text(vb, w.description)
			_source_line(vb, w.reference)), "wand", w.id)

# The Aim column in the words a player meets rather than the sheet's — the
# weapons' words, since a wand is aimed in them (WeaponSystem.aim_phrase).
func _wand_aim_words(w: WandData) -> String:
	if w.aim == "none":
		return "fires where you stand"
	return "aimed " + WeaponSystem.aim_phrase(w.aim, w.aim_column, w.bounce)

# --- the pack's other pieces (docs/loot-passives.md) ------------------------
#
# Nothing on these four sub-tabs is hidden in a run: a trinket, a bag or a weapon
# is readable the moment it is in the pack, so the cells are a straight reference.
# Each one draws its own art (LootPassives' loaders, the ones the pack uses) and is
# coloured by RARITY, since none of them has a Preference.

# Search matches the name, the description and the source game — the three things
# a piece is remembered by.
func _loot_piece_matches(term: String, piece, kind: String) -> bool:
	if (term != "" or _hide_unseen) and not GameStats.is_seen(kind, piece.id):
		return false
	if term == "":
		return true
	var hay: String = ("%s %s %s" % [piece.display_name, piece.description,
		piece.source_game]).to_lower()
	return term in hay

func _sorted_by_name(list: Array) -> Array:
	var out: Array = list.duplicate()
	out.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
	return out

func _populate_trinkets() -> void:
	_clear_children(_grid)
	var term: String = _search["trinkets"].to_lower()
	var shown: int = 0
	for t in _sorted_by_name(Data.all_trinkets()):
		if t is TrinketData and _loot_piece_matches(term, t, "trinket"):
			_grid.add_child(_trinket_cell(t))
			shown += 1
	_set_count(shown, Data.all_trinkets().size())

func _populate_bags() -> void:
	_clear_children(_grid)
	var term: String = _search["bags"].to_lower()
	var shown: int = 0
	for b in _sorted_by_name(Data.all_bags()):
		if b is BagData and _loot_piece_matches(term, b, "bag"):
			_grid.add_child(_bag_cell(b))
			shown += 1
	_set_count(shown, Data.all_bags().size())

func _populate_weapons() -> void:
	_clear_children(_grid)
	var term: String = _search["weapons"].to_lower()
	var shown: int = 0
	for w in _sorted_by_name(Data.all_weapons()):
		if w is WeaponData and _loot_piece_matches(term, w, "weapon"):
			_grid.add_child(_weapon_cell(w))
			shown += 1
	_set_count(shown, Data.all_weapons().size())

# Evolutions are listed by the weapon they start from, then by what it becomes,
# and found by either name.
func _populate_evolutions() -> void:
	_clear_children(_grid)
	var term: String = _search["evolutions"].to_lower()
	var evos: Array = Data.all_evolutions().filter(func(e): return e is EvolutionData)
	evos.sort_custom(func(a, b):
		var ka: String = "%s %s" % [WeaponSystem.base_words(a), WeaponSystem.result_name(a)]
		var kb: String = "%s %s" % [WeaponSystem.base_words(b), WeaponSystem.result_name(b)]
		return ka.to_lower() < kb.to_lower())
	var shown: int = 0
	for evo in evos:
		var hay: String = "%s %s %s" % [WeaponSystem.base_words(evo), WeaponSystem.result_name(evo),
			WeaponSystem.need_words(evo)]
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("evolution", evo.id):
			continue
		if term != "" and not (term in hay.to_lower()):
			continue
		_grid.add_child(_evolution_cell(evo))
		shown += 1
	_set_count(shown, evos.size())

func _one(tex: Texture2D) -> Array:
	return [tex] if tex != null else []

# How many pack cells a piece takes, said only when it is more than one.
func _footprint_words(size: Vector2i) -> String:
	if size.x * size.y <= 1:
		return ""
	return "%d×%d" % [size.x, size.y]

func _facts(parts: Array) -> String:
	return "  ·  ".join(parts.filter(func(p): return String(p) != ""))

# A trinket: its Type (a Charged one counts charges toward its payout, §11), its
# shape, and its line.
func _trinket_cell(t: TrinketData) -> Control:
	var col: Color = RarityStyle.color(t.rarity_index())
	return _veil(_loot_cell(_one(LootPassives.load_trinket_art(t)), t.display_name, col, t.rarity,
		_facts([t.rarity, t.loot_type, _footprint_words(t.size),
			"food" if t.is_food() else ""]), func(vb: VBoxContainer):
			_body_text(vb, t.description)
			_evolution_lines(vb, "trinket", t.id)
			_source_line(vb, t.source_game)), "trinket", t.id)

# A bag: the room it adds, then its own rule — the line the pack prints.
func _bag_cell(b: BagData) -> Control:
	var col: Color = RarityStyle.color(b.rarity_index())
	return _veil(_loot_cell(_one(LootPassives.load_bag_art(b)), b.display_name, col, b.rarity,
		_facts([b.rarity, _footprint_words(b.size)]), func(vb: VBoxContainer):
			_body_text(vb, LootSystem.bag_description(b))
			_source_line(vb, b.source_game)), "bag", b.id)

# A weapon: the swing, what charges it and its passive — the pack's own words —
# then where it sits in the evolution chart, both ways.
func _weapon_cell(w: WeaponData) -> Control:
	var col: Color = RarityStyle.color(w.rarity_index())
	return _veil(_loot_cell(_one(LootPassives.load_weapon_art(w)), w.display_name, col, w.rarity,
		_facts([w.rarity, w.weapon_type.capitalize(), _footprint_words(w.size),
			Plural.count(w.max_charges, "charge") + " to swing"]), func(vb: VBoxContainer):
			# A bare entry rather than WeaponSystem.new_entry: that one rolls a uid
			# off the global random stream, and the Collection can be opened mid-run
			# — reading a page must not move a seeded run's dice.
			_body_text(vb, LootSystem.weapon_description({"type": "weapon", "id": w.id}))
			_evolution_lines(vb, "weapon", w.id)
			_source_line(vb, w.source_game)), "weapon", w.id)

# Where a weapon or trinket sits in the evolution chart, both ways: what it is made
# from, and what it can become.
func _evolution_lines(vb: VBoxContainer, type: String, id: StringName) -> void:
	for evo in Data.all_evolutions():
		if evo is EvolutionData and evo.result == id and evo.result_type == type:
			vb.add_child(_label("Evolves from %s" % WeaponSystem.base_words(evo),
				Color(0.95, 0.82, 0.55), 12, false, true))
	for evo in WeaponSystem.evolutions_of({"type": type, "id": id}):
		vb.add_child(_label("⟳ Evolves into %s" % WeaponSystem.result_name(evo),
			Color(0.95, 0.82, 0.55), 12, false, true))

# An evolution: what it makes in the grid; the weapon it starts from, the one it
# makes and what it asks for in the popup.
func _evolution_cell(evo: EvolutionData) -> Control:
	var into: Resource = WeaponSystem.result_def(evo)
	var col: Color = RarityStyle.color(int(into.call("rarity_index")) if into != null else 0)
	var title := "%s  →  %s" % [WeaponSystem.base_words(evo), WeaponSystem.result_name(evo)]
	return _veil(_loot_cell(_one(WeaponSystem.result_art(evo)), title, col, "",
		"Evolution", func(vb: VBoxContainer):
			var pics := HBoxContainer.new()
			pics.add_theme_constant_override("separation", UITheme.GAP)
			pics.alignment = BoxContainer.ALIGNMENT_CENTER
			vb.add_child(pics)
			var a: Texture2D = WeaponSystem.base_art(evo)
			if a != null:
				pics.add_child(UITheme.crisp_tex(a, 48))
			var arrow := _label("→", Color(0.95, 0.82, 0.55), 18)
			arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pics.add_child(arrow)
			var b: Texture2D = WeaponSystem.result_art(evo)
			if b != null:
				pics.add_child(UITheme.crisp_tex(b, 48))
			vb.add_child(_pill_dose("Needs", WeaponSystem.need_words(evo),
				Color(0.85, 0.85, 0.88)))
			vb.add_child(_label("Uses them up." if evo.consumes else "Keeps them.",
				Color(0.7, 0.7, 0.75), 11))), "evolution", evo.id)

func _card_art(folder: String, base: String) -> Texture2D:
	if base == "":
		return null
	var path := "res://images2.0/%s/%s.png" % [folder, base]
	return load(path) if ResourceLoader.exists(path) else null

func _pill_dose(heading: String, text: String, color: Color) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UITheme.GAP_NONE)
	box.add_child(_label(heading, Color(0.55, 0.6, 0.7), 10))
	box.add_child(_label(text if text.strip_edges() != "" else "—", color, 12, false, true))
	return box

# ------------------------------------------------------------------
# Detail helpers
# ------------------------------------------------------------------

func _detail_meta(text: String, color: Color) -> Label:
	return _label(text, color, 12, true)

func _detail_section(title: String) -> Control:
	return _label(title, Color(1.0, 0.85, 0.5), 13)

func _kv(key: String, value: String) -> Control:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var k := _label(key, Color(0.7, 0.72, 0.78), 11)
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(k)
	var v := _label(value, Color(0.95, 0.95, 0.95), 11)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	return row

# A SECTION AS ITS OWN CARD: a framed box with its heading inside it, so one
# part of a detail page reads as finished before the next begins. Returns the
# card's BODY to add to; the card itself is its meta `card`, which is what goes
# into the page.
func _section_card(title: String, accent: Color) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _flat(CELL_BG,
		Color(accent.r, accent.g, accent.b, 0.35), 1))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	body.add_child(_label(title, Color(1.0, 0.85, 0.5), UITheme.FONT_LABEL))
	card.add_child(body)
	body.set_meta(&"card", card)
	return body

# Prose meant to be READ: the reading size, wrapped, a little line spacing.
func _prose(text: String, color: Color = Color(0.86, 0.86, 0.89)) -> Label:
	var l := _label(text, color, UITheme.FONT_BODY, false, true)
	l.add_theme_constant_override("line_spacing", UITheme.GAP_HAIR)
	return l

func _bullet(text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	var dot := _label("•", UITheme.TEXT_DIM, UITheme.FONT_BODY)
	dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(dot)
	var t := _prose(text)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(t)
	return row

# A short name in a small framed pill.
func _chip(text: String, color: Color) -> Control:
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", _tight_box(Color(color.r, color.g, color.b, 0.45)))
	chip.add_child(_label(text, Color(0.88, 0.88, 0.9), UITheme.FONT_SMALL))
	return chip

# `_flat`'s look with the margins of something small (a chip, a stat tile).
var _tight_cache: Dictionary = {}

func _tight_box(border: Color) -> StyleBoxFlat:
	var key: String = str(border)
	if _tight_cache.has(key):
		return _tight_cache[key]
	var sb: StyleBoxFlat = _flat(CELL_BG, border, 1).duplicate()
	sb.set_corner_radius_all(6)
	sb.content_margin_left = UITheme.GAP_SNUG
	sb.content_margin_right = UITheme.GAP_SNUG
	sb.content_margin_top = UITheme.GAP_HAIR
	sb.content_margin_bottom = UITheme.GAP_HAIR
	_tight_cache[key] = sb
	return sb

# ------------------------------------------------------------------
# Not seen yet (GameStats.seen; the owner, 8 Nov 2026)
# ------------------------------------------------------------------
#
# Everything in the Collection is a dark silhouette named "???" until the player
# has seen it in a run, and Settings -> Unlock everything shows the lot. A cell is
# built as normal and then VEILED, rather than every builder knowing two looks:
# the first picture goes black, the first line reads "???", the rest is hidden,
# the hover goes, and a click opens the "???" panel instead of the entry.

const UNSEEN_NAME := "???"
const UNSEEN_ART := Color(0, 0, 0, 1)
const UNSEEN_TEXT := Color(0.55, 0.55, 0.6)
const SEEN_KIND_NAMES := {"game": "Game", "item": "Item", "character": "Character",
	"enemy": "Enemy", "boss": "Boss", "scroll": "Scroll", "pill": "Pill",
	"potion": "Potion", "card": "Card", "wand": "Wand", "trinket": "Trinket",
	"bag": "Bag", "weapon": "Weapon", "evolution": "Evolution", "event": "Event",
	"object": "Object", "shopkeeper": "Shopkeeper", "location": "Location"}

# Which kind the Enemies / Bosses tab is listing.
func _enemy_kind() -> String:
	return "boss" if _tab == Tab.BOSSES else "enemy"

func _veil(panel: Control, kind: String, id) -> Control:
	# Every cell says which entry it is, so a link can find it (`_open_entry`).
	panel.set_meta(&"entry", "%s:%s" % [kind, String(id)])
	if GameStats.is_seen(kind, id):
		return panel
	panel.set_meta(&"unseen", true)
	panel.tooltip_text = ""
	if panel.has_meta(HoverCard.META):
		panel.remove_meta(HoverCard.META)
	var vb: Node = panel.get_child(0) if panel.get_child_count() > 0 else null
	if vb != null:
		_veil_box(vb)
	var art: Texture2D = _first_texture(panel)
	# LOCKED AS WELL AS UNSEEN (the owner, 29 Nov 2026): a lock on the silhouette,
	# so "you have not met it" and "you cannot meet it yet" read apart.
	if _entry_locked(kind, id):
		panel.set_meta(&"locked", true)
		var pic: TextureRect = _first_picture(panel)
		if pic != null:
			UITheme.lock_silhouette(pic, UNSEEN_ART)
	for entry in _nav:
		if entry["panel"] == panel:
			entry["open"] = func(): _show_unseen_detail(kind, art, id)
	return panel

# Whether an achievement still locks this entry: a character (CharacterPicker's
# lock) or a piece of loot (Achievements.loot_locked). Nothing else is lockable.
func _entry_locked(kind: String, id) -> bool:
	if kind == "character":
		return Achievements.character_locked(id)
	if kind in ["item", "card", "trinket", "potion", "scroll", "wand", "weapon", "bag"]:
		return Achievements.loot_locked(Achievements.loot_key(kind, id))
	return false

# The achievement that locks this entry, or null.
func _entry_lock(kind: String, id) -> AchievementData:
	if not _entry_locked(kind, id):
		return null
	if kind == "character":
		return Achievements.for_character(id)
	return Achievements.for_loot(Achievements.loot_key(kind, id))

# The first TextureRect with a picture — the one `_silhouette` blacked out.
func _first_picture(node: Node) -> TextureRect:
	if node is TextureRect and (node as TextureRect).texture != null \
			and (node as Control).visible:
		return node as TextureRect
	for c in node.get_children():
		if c is CanvasItem and not (c as CanvasItem).visible:
			continue
		var t: TextureRect = _first_picture(c)
		if t != null:
			return t
	return null

# The first picture black, the first line "???", everything else hidden. Also
# what a streamed game cell does to itself once it is filled (`_fill_cell`).
# `keep_art`: the picture was already drawn veiled (UNSEEN_COVER), so it is left
# as it is rather than blacked out.
func _veil_box(vb: Node, keep_art: bool = false) -> void:
	var named: bool = false
	var drawn: bool = false
	for c in vb.get_children():
		if c is Label:
			if not named:
				(c as Label).text = UNSEEN_NAME
				(c as Label).add_theme_color_override("font_color", UNSEEN_TEXT)
				named = true
			else:
				(c as Control).visible = false
		elif c is Control:
			if not drawn and not named:
				if not keep_art:
					_silhouette(c as Control)
				drawn = true
			else:
				(c as Control).visible = false

# A SILHOUETTE, not a black box: where the art is a picture in a frame (an enemy,
# an item), only the picture goes black and the frame stays, so the shape reads.
# Art that has no picture yet (a scene still loading, a hidden game's cover)
# blacks out whole.
func _silhouette(art: Control) -> void:
	var pics: Array = art.find_children("*", "TextureRect", true, false).filter(
		func(t): return (t as TextureRect).texture != null)
	if art is TextureRect and (art as TextureRect).texture != null:
		pics = [art]
	if pics.is_empty():
		art.modulate = UNSEEN_ART
		return
	for t in pics:
		(t as Control).modulate = UNSEEN_ART

func _first_texture(node: Node) -> Texture2D:
	if node is TextureRect and (node as TextureRect).texture != null:
		return (node as TextureRect).texture
	for c in node.get_children():
		var t: Texture2D = _first_texture(c)
		if t != null:
			return t
	return null

func _show_unseen_detail(kind: String, art: Texture2D = null, id = null) -> void:
	var lock: AchievementData = _entry_lock(kind, id) if id != null else null
	_set_detail_open(true)
	_clear_children(_detail_box)
	_detail_game = null
	if art != null:
		var tr := TextureRect.new()
		tr.texture = art
		tr.custom_minimum_size = Vector2(DETAIL_ITEM_SIZE, DETAIL_ITEM_SIZE)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		tr.modulate = UNSEEN_ART
		UITheme.apply_crisp(tr, art)
		if lock != null:
			UITheme.lock_silhouette(tr, UNSEEN_ART, true)
		_detail_box.add_child(tr)
	_detail_box.add_child(_label(UNSEEN_NAME, UNSEEN_TEXT, UITheme.FONT_HEAD, true))
	_detail_box.add_child(_detail_meta(String(SEEN_KIND_NAMES.get(kind, kind.capitalize())),
		UNSEEN_TEXT))
	var card := _section_card("Not seen yet", UNSEEN_TEXT)
	card.add_child(_prose("It shows here once you meet it in a run.", UITheme.TEXT_DIM))
	_detail_box.add_child(card.get_meta(&"card"))
	# A locked one says what opens it, in the Achievements screen's words.
	if lock != null:
		var lcard := _section_card("%s Locked" % UITheme.LOCK_GLYPH, UITheme.GOLD)
		lcard.add_child(_prose(lock.description, UITheme.TEXT))
		lcard.add_child(_prose(("Best in one run: %d of %d" if lock.is_run_scope()
			else "So far: %d of %d") % [Achievements.progress(lock), lock.goal],
			Achievements.RUN_COLOR if lock.is_run_scope() else Achievements.LIFETIME_COLOR))
		_detail_box.add_child(lcard.get_meta(&"card"))
	_detail_box.set_meta(&"unseen", true)

# "3 of 8 seen", for the count label, or "" when everything is.
func _seen_note(kind: String, all: Array) -> String:
	var n: int = 0
	for x in all:
		if x != null and GameStats.is_seen(kind, x.id):
			n += 1
	return "" if n == all.size() else "%d seen" % n

func _select_option(opt: OptionButton, id: int) -> void:
	for i in opt.item_count:
		if opt.get_item_id(i) == id:
			opt.select(i)
			return
	opt.select(0)

# ------------------------------------------------------------------
# Events tab (2.0 — docs/event-sheet-authoring.md)
# ------------------------------------------------------------------
#
# Events were the one 2.0 set the compendium didn't carry, and they are the set
# it helps most: an event fires once, mid-run, inside a modal you answer under
# pressure, and then it is gone. Reading what the other three options would have
# done is exactly the thing you cannot do at the moment it matters — so this is
# where the whole sheet is legible, choices and all.
#
# Grid + detail like the enemies tab. The grid says what it is and where it can
# turn up; the detail says what it ASKS and what every answer costs.

const EVENT_ART_DIR := "res://images2.0/events/"

# Where an event can appear, in the words the map uses rather than the sheet's.
# Blank is the ordinary case: an event fires after every game, so "anywhere" is
# the truth rather than a fallback.
const EVENT_WHERE_NAMES := {
	"": "After any game", "dead_end": "Dead ends", "any": "Anywhere",
	"game": "Its own game",
}

# Events, objects and shopkeepers name their rarity as a STRING on the sheet
# ("Common"), where items carry it as an index. Both read off the one ladder and
# the one palette (UITheme.RARITY), so an event and an item of the same rarity are
# the same colour — Rare is purple everywhere (the owner, 4 Dec 2026). This page
# had its own copy with a blue Rare until then.
func _rarity_index_by_name(name: String) -> int:
	return RarityStyle.index_of(name)

func _rarity_color_by_name(name: String) -> Color:
	return UITheme.rarity_color(_rarity_index_by_name(name))

func _event_accent(ev: EventData2) -> Color:
	return _rarity_color_by_name(ev.rarity)

# EVENT ART IS SHRUNK ONCE AND KEPT, AND THE FIRST LOAD IS OFF THE MAIN THREAD
# (docs/performance-backlog.md §6). Opening the tab measured 909 ms, and 225 ms of
# every 254 in the cells was this line: the art ships at up to 1616x1616, the
# tab draws it at 80 (132 in the detail pane), and every rebuild re-decoded all
# of it, because freeing the previous tab's cells released the textures and the
# resource cache let them go.
#
# So each picture is decoded ONCE a session, shrunk to EVENT_ART_MAX (twice the
# detail pane, so a 2x canvas on a 1440p screen is still sharp) and kept in a
# static cache — sixteen of them is ~4 MB where the originals would be tens. Art
# smaller than that (Arcade Room is 49x36 pixel art) is kept as it is, so it
# still reads as pixel art and gets nearest-neighbour.
#
# The first visit asks for the originals on a THREAD rather than decoding them on
# the frame the tab opens: the cells go up at once with an empty frame of the
# right size, and each picture lands in it as it arrives (_poll_event_art).
const EVENT_ART_MAX := 264
static var _event_art_cache: Dictionary = {}     # path -> Texture2D, shrunk
var _event_art_waiting: Array = []               # [{path, rect}]

func _event_art_path(ev: EventData2) -> String:
	return EVENT_ART_DIR + ev.art_file() + ".png"

# The art if it is ready, or null — whether because there is none, or because it
# is still loading. `_event_art_into` is how a cell asks for the second case.
func _event_art(ev: EventData2) -> Texture2D:
	return _event_art_cache.get(_event_art_path(ev), null)

func _has_event_art(ev: EventData2) -> bool:
	var path: String = _event_art_path(ev)
	return _event_art_cache.has(path) or ResourceLoader.exists(path)

# Fill `rect` with the event's art — now if it is cached, else when the thread
# delivers it.
func _event_art_into(rect: TextureRect, ev: EventData2) -> void:
	_art_into(rect, _event_art_path(ev))

# The same, for any picture by path: shrunk to `longest` on its first load. The
# Locations tab rides this too — its art is 1920x1200, eight of it.
func _art_into(rect: TextureRect, path: String, longest: int = EVENT_ART_MAX) -> void:
	if _event_art_cache.has(path):
		_set_event_art(rect, _event_art_cache[path])
		return
	if not ResourceLoader.exists(path):
		return
	if not _art_threads():
		_event_art_cache[path] = _shrink_event_art(load(path) as Texture2D, longest)
		_set_event_art(rect, _event_art_cache[path])
		return
	LoadingTile.cover(rect)
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(path)
	_event_art_waiting.append({"path": path, "rect": rect, "max": longest})
	if not get_tree().process_frame.is_connected(_poll_event_art):
		get_tree().process_frame.connect(_poll_event_art)

# NOT IN A HEADLESS RUN, for TitleLetters.request's reason: the headless
# renderer's texture storage is not safe across threads, and a loader thread
# making a texture while the main thread made one (`_shrink_event_art`'s copy)
# left one of them null — "Parameter "t" is null", and the 600px original drawn
# because the shrink had no image to read (test_collection, once in a full
# parallel run, 4 Dec 2026). There is no screen to keep smooth there, so the
# picture loads where it is asked for.
static func _art_threads() -> bool:
	return DisplayServer.get_name() != "headless"

func _poll_event_art() -> void:
	var still: Array = []
	for w in _event_art_waiting:
		var path: String = w["path"]
		var rect = w["rect"]
		if not is_instance_valid(rect):
			continue                       # its cell was rebuilt before it arrived
		if w.has("game"):
			# A cover: it goes to the game's own cache, not the shrunk-art one.
			var g: GameData = w["game"]
			var have: Texture2D = g.cached_cover()
			if have == null:
				var st: int = ResourceLoader.load_threaded_get_status(path)
				if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					still.append(w)
					continue
				if st == ResourceLoader.THREAD_LOAD_LOADED:
					have = ResourceLoader.load_threaded_get(path) as Texture2D
					g.adopt_cover(have)
				else:
					have = g.cover_image          # the thread lost it: read it here
			(rect as TextureRect).texture = have
			LoadingTile.clear_from(rect)
			continue
		if not _event_art_cache.has(path):
			var status: int = ResourceLoader.load_threaded_get_status(path)
			if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				still.append(w)
				continue
			if status != ResourceLoader.THREAD_LOAD_LOADED:
				continue                   # failed: the frame simply stays empty
			_event_art_cache[path] = _shrink_event_art(
				ResourceLoader.load_threaded_get(path) as Texture2D,
				int(w.get("max", EVENT_ART_MAX)))
		_set_event_art(rect, _event_art_cache[path])
	_event_art_waiting = still
	if still.is_empty() and get_tree().process_frame.is_connected(_poll_event_art):
		get_tree().process_frame.disconnect(_poll_event_art)

func _exit_tree() -> void:
	if get_tree() != null and get_tree().process_frame.is_connected(_poll_event_art):
		get_tree().process_frame.disconnect(_poll_event_art)

static func _shrink_event_art(tex: Texture2D, cap: int = EVENT_ART_MAX) -> Texture2D:
	if tex == null:
		return null
	var longest: int = maxi(tex.get_width(), tex.get_height())
	if longest <= cap:
		return tex
	var img: Image = tex.get_image()
	if img == null:
		return tex
	if img.is_compressed():
		img.decompress()
	# HALVE, THEN FINISH BILINEAR — not one Lanczos pass. Measured over the
	# sixteen: Lanczos straight down from 1616 was 571 ms, which landed as one
	# frozen frame the moment the thread delivered; halving (a box filter, which
	# is what makes a clean downscale) until within 2x and a bilinear finish is
	# 51 ms for all of them and reads the same at 80 and 132px.
	while maxi(img.get_width(), img.get_height()) >= cap * 2:
		img.shrink_x2()
	var k: float = float(cap) / float(maxi(img.get_width(), img.get_height()))
	if k < 1.0:
		img.resize(maxi(1, int(img.get_width() * k)), maxi(1, int(img.get_height() * k)),
			Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)

# The texture lands after the frame was built, so the pixel-art call the frame
# would have made at build time is made here, against the real texture.
func _set_event_art(rect: TextureRect, tex: Texture2D) -> void:
	rect.texture = tex
	LoadingTile.clear_from(rect)
	UITheme.apply_crisp(rect, tex)

func _build_events() -> void:
	var row := _controls_row()
	row.add_child(_search_box("events"))
	row.add_child(VSeparator.new())
	row.add_child(_label("Sort:", Color(0.7, 0.7, 0.75), 12))
	row.add_child(_sort_button("A-Z", _events_sort == "name",
		func(): _events_sort = "name"; _refresh()))
	row.add_child(_sort_button("Rarity", _events_sort == "rarity",
		func(): _events_sort = "rarity"; _refresh()))
	row.add_child(_sort_button("Where", _events_sort == "where",
		func(): _events_sort = "where"; _refresh()))
	_add_count_label(row)
	_grid_and_detail()
	_populate_events()

func _populate_events() -> void:
	_clear_children(_grid)
	var term: String = _search["events"].to_lower()
	var total: int = Data.all_events2().size()
	var list: Array = []
	for ev in Data.all_events2():
		if not (ev is EventData2):
			continue
		# Searching an event means searching what it SAYS as well as its name —
		# the prompt and the option labels are how anyone actually remembers one.
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("event", ev.id):
			continue
		if term != "" and not (term in ev.display_name.to_lower()
				or term in ev.prompt.to_lower()
				or term in ev.source_game.to_lower()
				or term in _event_choice_blob(ev)):
			continue
		list.append(ev)
	match _events_sort:
		"rarity":
			list.sort_custom(func(a, b):
				var ra: int = _rarity_index_by_name(a.rarity)
				var rb: int = _rarity_index_by_name(b.rarity)
				return ra < rb if ra != rb \
					else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		"where":
			list.sort_custom(func(a, b):
				return a.where < b.where if a.where != b.where \
					else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		_:
			list.sort_custom(func(a, b):
				return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	for ev in list:
		_grid.add_child(_event_cell(ev))
	if list.is_empty():
		_grid.add_child(_label("No events match.", Color(0.55, 0.55, 0.6), 13))
	_set_count(list.size(), total)

# Every option's label and its plain-language effect, lowercased, so the search
# box reaches the thing an event is actually remembered by.
func _event_choice_blob(ev: EventData2) -> String:
	var out: String = ""
	for c in ev.choices:
		if c is Dictionary:
			out += String(c.get("text", "")) + " " + String(c.get("effects_text", "")) + " "
	return out.to_lower()

func _event_cell(ev: EventData2) -> Control:
	var ac := _event_accent(ev)
	var cell := _cell(ac, func(): _show_event_detail(ev))
	cell.panel.custom_minimum_size = Vector2(GRID_EVENT_SIZE + CELL_PAD + CELL_TEXT_SLACK, 0)
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	if _has_event_art(ev):
		var art := _image_with_bg(null, GRID_EVENT_SIZE, ac)
		vb.add_child(art)
		_event_art_into(art.get_child(0) as TextureRect, ev)
	var nm := _label("✦ " + ev.display_name, ac, GRID_NAME_FONT, true, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(nm)
	# The rarity and no more. "3 choices" was a count of something you cannot read
	# from the outside — every event has two or three, so it separated nothing and
	# cost the tile a line. The choices themselves are in the detail panel, in full.
	vb.add_child(_label(ev.rarity.to_upper(), ac, GRID_META_FONT, true))
	return _veil(cell.panel, "event", ev.id)

func _show_event_detail(ev: EventData2) -> void:
	# Opened from a link as well as from its cell, so it checks for itself.
	if not GameStats.is_seen("event", ev.id):
		_show_unseen_detail("event", _event_art(ev))
		return
	_set_detail_open(true)
	_set_detail_width(GAME_DETAIL_PANEL_W)
	_clear_children(_detail_box)
	var ac := _event_accent(ev)
	if _has_event_art(ev):
		var img := _image_with_bg(null, DETAIL_ITEM_SIZE, ac, false, DETAIL_IMAGE_PAD)
		img.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_detail_box.add_child(img)
		_event_art_into(img.get_child(0) as TextureRect, ev)
	_detail_box.add_child(_label("✦ " + ev.display_name, ac, 18, true))
	# Always "after", regardless of the sheet's Trigger column: `Before` parses and
	# is stored on EventData2, and nothing in Overworld2 reads it — every event is
	# queued from _end_resolve once the game is beaten. Saying "fires on arrival"
	# because a cell said so was describing an intention rather than the build
	# (docs/event-sheet-authoring.md §19).
	_detail_box.add_child(_detail_meta("%s  •  fires after the game" % ev.rarity, ac))
	if ev.source_game != "":
		_detail_box.add_child(_label("From: %s" % ev.source_game,
			Color(0.65, 0.7, 0.8), 11, false, true))

	_detail_box.add_child(HSeparator.new())
	if ev.prompt != "":
		_detail_box.add_child(_label(ev.prompt, Color(0.88, 0.88, 0.9), 13, false, true))

	# Where and when it can turn up at all — the three gates the roller checks.
	_detail_box.add_child(_detail_section("Where it turns up"))
	_detail_box.add_child(_kv("Nodes", String(EVENT_WHERE_NAMES.get(ev.where, ev.where))))
	_detail_box.add_child(_kv("Tiers", "Every tier" if ev.tier_tags.is_empty()
		else ", ".join(Array(ev.tier_tags)).capitalize()))
	if not ev.requirement.is_empty():
		_detail_box.add_child(_kv("Needs", _event_requirement_text(ev.requirement)))

	# The choices — the reason this tab exists. Each is its own bordered block,
	# because in the run you only ever get to take one and this is the only place
	# the others are readable.
	if not ev.choices.is_empty():
		_detail_box.add_child(_detail_section("Choices"))
		for c in ev.choices:
			if c is Dictionary:
				_detail_box.add_child(_event_choice_block(c, ac))

	if ev.goal_met != "" or ev.goal_missed != "":
		_detail_box.add_child(_detail_section("If it hands you a goal"))
		if ev.goal_met != "":
			_detail_box.add_child(_label("Met: %s" % ev.goal_met,
				Color(0.6, 0.85, 0.6), 11, false, true))
		if ev.goal_missed != "":
			_detail_box.add_child(_label("Missed: %s" % ev.goal_missed,
				Color(0.9, 0.6, 0.55), 11, false, true))

func _event_choice_block(c: Dictionary, ac: Color) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		UITheme.flat(CELL_BG, 6, 9, 1, UITheme.BORDER))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	panel.add_child(vb)
	# Through the name holes on the way out. There is no run here and so no pack
	# to fill them from, which is exactly what their unfilled forms are for: the
	# catalogue reads "Give a potion" and "Trade a relic for a relic" rather than
	# showing the reader the angle brackets.
	vb.add_child(_label("▸ " + EventSystem.fill_name_holes(String(c.get("text", "…")), c),
		ac, 12, false, true))
	var effects: String = EventSystem.fill_name_holes(String(c.get("effects_text", "")), c)
	if effects != "":
		vb.add_child(_label(effects, Color(0.75, 0.88, 0.95), 11, false, true))
	var goal: Dictionary = c.get("goal", {}) if c.get("goal") is Dictionary else {}
	if not goal.is_empty():
		var games: int = int(goal.get("games", 0))
		vb.add_child(_label("Goal: %s%s" % [String(goal.get("condition", "")),
			"" if games <= 0 else " (%s)" % [Plural.count(games, "game")]],
			Color(0.95, 0.85, 0.5), 11, false, true))
	var curse: Dictionary = c.get("curse", {}) if c.get("curse") is Dictionary else {}
	if not curse.is_empty():
		var cd: CardData = Data.get_curse_card(StringName(curse.get("curse", &"")))
		# `add_curse random` names no row (EventSystem rolls it when it fires), so
		# its name here is "Random" — it used to print a bare "Curse:".
		var curse_name: String = cd.display_name if cd != null else String(curse.get("curse", ""))
		if bool(curse.get("random", false)) or curse_name == "":
			curse_name = "Random"
		vb.add_child(_label("Curse card: %s" % curse_name, Color(0.85, 0.55, 0.9), 11, false, true))
	# "again" / "stay" options loop the modal; that changes how the event plays,
	# so it belongs next to the option it is a property of.
	var repeat: String = String(c.get("repeat", "end"))
	if repeat != "end":
		var cap: int = int(c.get("repeat_max", 0))
		vb.add_child(_label("Repeatable%s" % ("" if cap <= 0 else " ×%d" % cap),
			Color(0.65, 0.65, 0.7), 10, false, true))
	for gate in c.get("gates", []):
		if gate is Dictionary:
			vb.add_child(_label("Locked: %s" % _event_gate_text(gate),
				Color(0.7, 0.65, 0.6), 10, false, true))
	var result: String = String(c.get("result", ""))
	if result != "":
		vb.add_child(_label(result, Color(0.65, 0.65, 0.7), 10, false, true))
	return panel

func _event_gate_text(gate: Dictionary) -> String:
	match ObjectData.gate_kind(gate):
		"choice":
			return "%s taken %s %s" % [String(gate.get("choice", "")),
				String(gate.get("op", ">")), str(gate.get("value", 0))]
		"flag":
			# A gate on the MACHINE — only objects carry these.
			return OBJECT_FLAG_NAMES.get(String(gate.get("flag", "")),
				String(gate.get("flag", "")))
		_:
			# EventSystem's names, the ones the in-run button prints — "1 bomb",
			# "2 bombs" — so the reference and the game cannot word it two ways.
			var amount: int = int(gate.get("value", 1))
			return "needs %d %s" % [amount, EventSystem.gate_stat_name(
				String(gate.get("resource", "")), amount).to_lower()]

const OBJECT_FLAG_NAMES := {
	"not_jammed": "the machine is not jammed",
	"bank_space": "the machine has room",
}

func _event_requirement_text(req: Dictionary) -> String:
	# EventSystem owns this wording — the dev panel prints the same phrase when it
	# explains why an event is not turning up, and two spellings of "hp <= 70%"
	# would be two things to keep in step.
	return EventSystem.requirement_text(req)


# ------------------------------------------------------------------
# Objects tab (2.0 — docs/object-sheet-authoring.md)
# ------------------------------------------------------------------
#
# The same argument the Events tab makes, one step further along. An event at
# least prints its options in front of you; a machine's buttons are gated on
# things that change while you stand at it — the purse, the bombs, the jam, the
# bank — so half of what a Donation Machine can do may never be visible in a run
# where you could not pay for it. This is where the whole machine is legible.
#
# Reuses the event tab's choice blocks verbatim. An object's choices ARE event
# choices (same dictionaries, same DSL, resolved by the same EventSystem calls),
# and rendering them through a second implementation here would be the one place
# the two could quietly start to disagree.

const OBJECT_ART_DIR := "res://images2.0/objects/"

func _object_accent(obj: ObjectData) -> Color:
	return _rarity_color_by_name(obj.rarity)

func _object_art(obj: ObjectData) -> Texture2D:
	var path: String = OBJECT_ART_DIR + obj.art_file() + ".png"
	return load(path) if ResourceLoader.exists(path) else null

func _build_objects() -> void:
	var row := _controls_row()
	row.add_child(_search_box("objects"))
	row.add_child(VSeparator.new())
	row.add_child(_label("Sort:", Color(0.7, 0.7, 0.75), 12))
	row.add_child(_sort_button("A-Z", _objects_sort == "name",
		func(): _objects_sort = "name"; _refresh()))
	row.add_child(_sort_button("Rarity", _objects_sort == "rarity",
		func(): _objects_sort = "rarity"; _refresh()))
	row.add_child(_sort_button("Tag", _objects_sort == "tag",
		func(): _objects_sort = "tag"; _refresh()))
	_add_count_label(row)
	_grid_and_detail()
	_populate_objects()

func _populate_objects() -> void:
	_clear_children(_grid)
	var term: String = _search["objects"].to_lower()
	var total: int = Data.all_objects2().size()
	var list: Array = []
	for obj in Data.all_objects2():
		if not (obj is ObjectData):
			continue
		# Searching a machine means searching its TAGS too — "arcade" is how you
		# find the things an Arcade Room can contain, and it is the only name the
		# spawn that puts them there knows them by.
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("object", obj.id):
			continue
		if term != "" and not (term in obj.display_name.to_lower()
				or term in obj.prompt.to_lower()
				or term in obj.source_game.to_lower()
				or term in " ".join(obj.tags).to_lower()
				or term in _object_choice_blob(obj)):
			continue
		list.append(obj)
	match _objects_sort:
		"rarity":
			list.sort_custom(func(a, b):
				var ra: int = _rarity_index_by_name(a.rarity)
				var rb: int = _rarity_index_by_name(b.rarity)
				return ra < rb if ra != rb \
					else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		"tag":
			list.sort_custom(func(a, b):
				var ta: String = " ".join(a.tags)
				var tb: String = " ".join(b.tags)
				return ta < tb if ta != tb \
					else a.display_name.naturalnocasecmp_to(b.display_name) < 0)
		_:
			list.sort_custom(func(a, b):
				return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	for obj in list:
		_grid.add_child(_object_cell(obj))
	if list.is_empty():
		_grid.add_child(_label("No objects match.", Color(0.55, 0.55, 0.6), 13))
	_set_count(list.size(), total)

# ------------------------------------------------------------------
# Shopkeepers — who can stand behind a shop's counter (§14.6)
# ------------------------------------------------------------------
#
# The roster a run deals its shops from. A keeper is a plain shop with a name and
# a face until a column of the `shopkeepers` sheet says otherwise, so the detail is
# mostly those columns put into words (`shopkeeper_rules`).

func _build_shopkeepers() -> void:
	var row := _controls_row()
	row.add_child(_search_box("shopkeepers"))
	_add_count_label(row)
	_grid_and_detail()
	_populate_shopkeepers()

func _populate_shopkeepers() -> void:
	_clear_children(_grid)
	var term: String = _search["shopkeepers"].to_lower()
	var all: Array = Data.all_shopkeepers()
	var list: Array = []
	for k in all:
		if not (k is ShopkeeperData):
			continue
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("shopkeeper", k.id):
			continue
		if term != "" and not (term in k.display_name.to_lower()
				or term in _shopkeeper_game(k).to_lower()
				or term in " ".join(shopkeeper_rules(k)).to_lower()):
			continue
		list.append(k)
	list.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	for k in list:
		_grid.add_child(_shopkeeper_cell(k))
	if list.is_empty():
		_grid.add_child(_label("No shopkeepers match.", Color(0.55, 0.55, 0.6), 13))
	_set_count(list.size(), all.size())

func _shopkeeper_game(k: ShopkeeperData) -> String:
	var g: GameData = Data.get_game(k.game_id) if k.game_id != &"" else null
	return g.display_name if g != null else ""

func _shopkeeper_cell(k: ShopkeeperData) -> Control:
	var ac := _rarity_color_by_name(k.rarity)
	var cell := _cell(ac, func(): _show_shopkeeper_detail(k))
	cell.panel.custom_minimum_size = Vector2(GRID_EVENT_SIZE + CELL_PAD + CELL_TEXT_SLACK, 0)
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	var tex: Texture2D = k.portrait()
	if tex != null:
		vb.add_child(_image_with_bg(tex, GRID_EVENT_SIZE, ac))
	var nm := _label(k.display_name, ac, GRID_NAME_FONT, true, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(nm)
	var game: String = _shopkeeper_game(k)
	if game != "":
		vb.add_child(_label(game, Color(0.65, 0.7, 0.8), GRID_META_FONT, true, true))
	return _veil(cell.panel, "shopkeeper", k.id)

func _show_shopkeeper_detail(k: ShopkeeperData) -> void:
	# Opened from a link as well as from its cell, so it checks for itself.
	if not GameStats.is_seen("shopkeeper", k.id):
		_show_unseen_detail("shopkeeper", k.portrait())
		return
	_set_detail_open(true)
	_clear_children(_detail_box)
	var ac := _rarity_color_by_name(k.rarity)
	var tex: Texture2D = k.portrait()
	if tex != null:
		var img := _image_with_bg(tex, DETAIL_ITEM_SIZE, ac, false, DETAIL_IMAGE_PAD)
		img.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_detail_box.add_child(img)
	_detail_box.add_child(_label(k.display_name, ac, 18, true))
	_detail_box.add_child(_detail_meta(k.rarity, ac))
	var game: String = _shopkeeper_game(k)
	if game != "":
		_detail_box.add_child(_label("From: %s" % game, Color(0.65, 0.7, 0.8), 11, false, true))
	if k.description != "":
		_detail_box.add_child(HSeparator.new())
		_detail_box.add_child(_label(k.description, Color(0.88, 0.88, 0.9), 13, false, true))
	_detail_box.add_child(_detail_section("Their shop"))
	for line in shopkeeper_rules(k):
		_detail_box.add_child(_label("•  " + line, Color(0.85, 0.85, 0.88), 12, false, true))

# A keeper's columns, one plain sentence each, in the order a player meets them:
# what is on the shelf, what it costs, and what else the room does.
static func shopkeeper_rules(k: ShopkeeperData) -> Array:
	var out: Array = []
	var shelf: Array = []
	if k.item_slots > 0:
		shelf.append(Plural.count(k.item_slots, "item"))
	if k.loot_slots > 0:
		shelf.append("%d %s" % [k.loot_slots, "piece" if k.loot_slots == 1 else "pieces"]
			+ (" of %s" % ", ".join(k.loot_kinds) if not k.loot_kinds.is_empty() else " of loot"))
	if k.pack_slots > 0:
		shelf.append(Plural.count(k.pack_slots, "card pack")
			+ " (%d gold, open to a pick of 1 of 3)" % ShopSystem.PACK_PRICE)
	out.append("Shelf: " + (", ".join(shelf) if not shelf.is_empty() else "nothing"))
	if not k.pools.is_empty():
		out.append("Items drawn from: %s" % ", ".join(k.pools))
	if k.loot_tag != "":
		out.append("Every piece of loot on the shelf is a %s." % k.loot_tag)
	if k.pays_in_health():
		out.append("Prices are paid in Health (never your last point).")
	for clause in k.sale:
		out.append(_sale_words(String(clause)))
	var boss: GoalEnemyData = Data.get_boss(k.boss) if k.boss != &"" else null
	var boss_name: String = boss.display_name if boss != null else "their boss"
	for token in k.effect:
		var parts: PackedStringArray = String(token).split(" ", false)
		var n: String = parts[1] if parts.size() > 1 else ""
		match parts[0] if not parts.is_empty() else "":
			"steal":
				out.append("Steals %s gold from you once, and puts %s on the board." % [n, boss_name])
			"beaten_sale":
				out.append("Beat %s and every price is %s%% off for the rest of the run." % [boss_name, n])
			"bombable":
				out.append("Can be bombed: nothing, 1–5 gold, a spider, or a Steam Sale.")
			"donation_shelf":
				out.append("A Donation Machine stands in the room; the shelf grows with its best bank.")
			"gold_reroll":
				out.append("Rerolls the shelf for %d gold, +1 each time." % ShopSystem.GOLD_REROLL_BASE)
			_:
				out.append(String(token))
	return out

# "10% half all" -> "10% chance per slot: half price on everything".
static func _sale_words(clause: String) -> String:
	var parts: PackedStringArray = clause.split(" ", false)
	var chance: String = ""
	if not parts.is_empty() and parts[0].ends_with("%"):
		chance = parts[0]
		parts = parts.slice(1)
	var amount: String = parts[0] if parts.size() > 0 else ""
	var target: String = " ".join(parts.slice(1)) if parts.size() > 1 else "all"
	var what: String = "everything" if target == "all" else target
	var deal: String
	match amount:
		"half":
			deal = "half price on %s" % what
		"free":
			deal = "%s free" % what
		_:
			deal = "%s gold on %s" % [amount, what]
	if chance != "":
		return "Sale: a %s chance per slot of %s." % [chance, deal]
	return "Sale: %s." % deal

func _object_choice_blob(obj: ObjectData) -> String:
	var out: String = ""
	for c in obj.choices:
		if c is Dictionary:
			out += String(c.get("text", "")) + " " + String(c.get("effects_text", "")) + " "
	return out.to_lower()

func _object_cell(obj: ObjectData) -> Control:
	var ac := _object_accent(obj)
	var cell := _cell(ac, func(): _show_object_detail(obj))
	cell.panel.custom_minimum_size = Vector2(GRID_EVENT_SIZE + CELL_PAD + CELL_TEXT_SLACK, 0)
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	var tex: Texture2D = _object_art(obj)
	if tex != null:
		vb.add_child(_image_with_bg(tex, GRID_EVENT_SIZE, ac))
	var nm := _label("✦ " + obj.display_name, ac, GRID_NAME_FONT, true, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(nm)
	# Objects are events' neighbours on this screen and read the same way: name,
	# rarity, done. The tag list went with the event tile's choice count — it is a
	# comma-joined string of unbounded length under a picture, so a machine with
	# three tags wrapped to two more lines than one with one.
	vb.add_child(_label(obj.rarity.to_upper(), ac, GRID_META_FONT, true))
	return _veil(cell.panel, "object", obj.id)

func _show_object_detail(obj: ObjectData) -> void:
	# Opened from a link as well as from its cell, so it checks for itself.
	if not GameStats.is_seen("object", obj.id):
		_show_unseen_detail("object", _object_art(obj))
		return
	_set_detail_open(true)
	_clear_children(_detail_box)
	var ac := _object_accent(obj)
	var tex: Texture2D = _object_art(obj)
	if tex != null:
		var img := _image_with_bg(tex, DETAIL_ITEM_SIZE, ac, false, DETAIL_IMAGE_PAD)
		img.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_detail_box.add_child(img)
	_detail_box.add_child(_label("✦ " + obj.display_name, ac, 18, true))
	_detail_box.add_child(_detail_meta("%s  •  %s" % [obj.rarity,
		"one at a time" if obj.unique else "several may stand together"], ac))
	if obj.source_game != "":
		_detail_box.add_child(_label("From: %s" % obj.source_game,
			Color(0.65, 0.7, 0.8), 11, false, true))

	_detail_box.add_child(HSeparator.new())
	if obj.prompt != "":
		_detail_box.add_child(_label(obj.prompt, Color(0.88, 0.88, 0.9), 13, false, true))

	_detail_box.add_child(_detail_section("Where it turns up"))
	# The tag is the whole of the answer today: an object is spawned by something
	# ASKING for its tag, so the tag is the door it comes through.
	_detail_box.add_child(_kv("Spawned as", ", ".join(obj.tags)))
	if obj.run_limit > 0:
		_detail_box.add_child(_kv("Per run", "at most %d" % obj.run_limit))
	_detail_box.add_child(_label(
		"Stands in front of you while the run is on that game, and ends when you "
		+ "travel on.", Color(0.65, 0.65, 0.7), 11, false, true))

	if not obj.choices.is_empty():
		_detail_box.add_child(_detail_section("Buttons"))
		for c in obj.choices:
			if c is Dictionary:
				_detail_box.add_child(_event_choice_block(c, ac))

	if obj.chance_won != "" or obj.chance_lost != "":
		_detail_box.add_child(_detail_section("If a roll lands"))
		if obj.chance_won != "":
			# {ITEM} is filled in a run with the relic actually rolled; the
			# reference has no roll, so it says what kind of thing appears.
			_detail_box.add_child(_label("Won: %s" % obj.chance_won.replace(
				EventSystem.ITEM_HOLE, "a random item"),
				Color(0.6, 0.85, 0.6), 11, false, true))
		if obj.chance_lost != "":
			_detail_box.add_child(_label("Lost: %s" % obj.chance_lost,
				Color(0.9, 0.6, 0.55), 11, false, true))

# ------------------------------------------------------------------
# Locations tab (docs/locations-design.md)
# ------------------------------------------------------------------
#
# Every location in the roster, all of them shown: a location is dealt rather than
# found, so there is nothing to discover and no tally to keep. A tile is its art
# (16:10, the shape it ships in) with its name and tier; the detail is the art at
# the panel's width, the owner's description, what it does sorted into WHEN it
# does it, its tag lean, and the actual enemies and loot that lean favours.

const GRID_LOCATION_W := 150
const GRID_LOCATION_H := 94          # 150 at 16:10
# Twice the detail pane's width, so the 1920x1200 originals are decoded once and
# kept at a size that is still sharp on a 2x canvas.
const LOCATION_ART_MAX := 640
# By tier, Low to Insane: the same climb the difficulty strip reads as.
const LOCATION_TIER_COLORS := [
	Color(0.50, 0.80, 0.50),
	Color(0.95, 0.80, 0.40),
	Color(0.95, 0.55, 0.30),
	Color(0.90, 0.35, 0.40),
]

func _location_accent(loc: LocationData) -> Color:
	return LOCATION_TIER_COLORS[clampi(loc.tier, 0, LOCATION_TIER_COLORS.size() - 1)]

func _build_locations() -> void:
	var row := _controls_row()
	row.add_child(_search_box("locations"))
	row.add_child(VSeparator.new())
	row.add_child(_label("Sort:", Color(0.7, 0.7, 0.75), UITheme.FONT_BODY))
	row.add_child(_sort_button("Tier", _locations_sort == "tier",
		func(): _locations_sort = "tier"; _refresh()))
	row.add_child(_sort_button("A-Z", _locations_sort == "name",
		func(): _locations_sort = "name"; _refresh()))
	row.add_child(_sort_button("Game", _locations_sort == "game",
		func(): _locations_sort = "game"; _refresh()))
	_add_count_label(row)
	_grid_and_detail()
	_populate_locations()

func _populate_locations() -> void:
	_clear_children(_grid)
	var term: String = _search["locations"].to_lower()
	var all: Array = Data.all_locations()
	var list: Array = []
	for loc in all:
		if not (loc is LocationData):
			continue
		# A tag is a fair thing to search by: "fire" finds the floor that leans fire.
		# A hidden entry is not found by what it hides, nor listed under Hide unseen.
		if (term != "" or _hide_unseen) and not GameStats.is_seen("location", loc.id):
			continue
		if term != "" and not (term in loc.display_name.to_lower()
				or term in loc.game.to_lower()
				or term in loc.description.to_lower()
				or term in " ".join(loc.tag_types).to_lower()
				or term in Locations.tier_name(loc).to_lower()):
			continue
		list.append(loc)
	var by_name := func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0
	match _locations_sort:
		"name":
			list.sort_custom(by_name)
		"game":
			list.sort_custom(func(a, b):
				return a.game.naturalnocasecmp_to(b.game) < 0 if a.game != b.game \
					else by_name.call(a, b))
		_:
			list.sort_custom(func(a, b):
				return a.tier < b.tier if a.tier != b.tier else by_name.call(a, b))
	for loc in list:
		_grid.add_child(_location_cell(loc))
	if list.is_empty():
		_grid.add_child(_label("No locations match." if not all.is_empty() else "No locations yet.",
			Color(0.55, 0.55, 0.6), UITheme.FONT_TEXT))
	_set_count(list.size(), all.size())

# The art in a fixed 16:10 frame, cropped to fill it — a location is a scene,
# not an icon, and letterboxing a landscape would waste the frame on nothing.
func _location_art(loc: LocationData, size: Vector2) -> TextureRect:
	var art := TextureRect.new()
	art.custom_minimum_size = size
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.clip_contents = true
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if loc.image_path != "":
		_art_into(art, loc.image_path, LOCATION_ART_MAX)
	return art

func _location_cell(loc: LocationData) -> Control:
	var ac := _location_accent(loc)
	var cell := _cell(ac, func(): _show_location_detail(loc))
	cell.panel.custom_minimum_size = Vector2(GRID_LOCATION_W + CELL_PAD, 0)
	cell.panel.set_meta(&"location_id", loc.id)
	var vb: VBoxContainer = cell.vbox
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(_location_art(loc, Vector2(GRID_LOCATION_W, GRID_LOCATION_H)))
	var nm := _label(loc.display_name, ac, GRID_NAME_FONT, true, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(nm)
	vb.add_child(_label(Locations.tier_name(loc).to_upper(), ac, GRID_META_FONT, true))
	return _veil(cell.panel, "location", loc.id)

func _show_location_detail(loc: LocationData) -> void:
	# Opened from a link as well as from its cell, so it checks for itself.
	if not GameStats.is_seen("location", loc.id):
		_show_unseen_detail("location", null)
		return
	_set_detail_open(true)
	_clear_children(_detail_box)
	_detail_game = null
	var ac := _location_accent(loc)
	var w: float = DETAIL_PANEL_W - 52
	_detail_box.add_child(_location_art(loc, Vector2(w, roundf(w * 0.625))))
	_detail_box.add_child(_label(loc.display_name, ac, UITheme.FONT_HEAD, true, true))
	_detail_box.add_child(_detail_meta("%s tier" % Locations.tier_name(loc), ac))
	if loc.game != "":
		_detail_box.add_child(_label("From: %s" % loc.game, UITheme.TEXT_DIM,
			UITheme.FONT_SMALL, true, true))

	if loc.description != "":
		var about := _section_card("About", ac)
		# Its good parts green and its bad parts red (LocationData.rich_description).
		var said: Control = LiveNumbers.body(loc.rich_description(),
			Color(0.86, 0.86, 0.89), UITheme.FONT_BODY)
		said.add_theme_constant_override("line_spacing", UITheme.GAP_HAIR)
		about.add_child(said)
		_detail_box.add_child(about.get_meta(&"card"))

	var effects := _section_card("What it does", ac)
	var said: bool = false
	for pair in [["When you arrive", loc.arrive.map(_arrive_words)],
			["While you are here", loc.standing.map(_standing_words)],
			["On its card", loc.actions.map(_action_words)]]:
		var lines: Array = pair[1].filter(func(t): return String(t) != "")
		if lines.is_empty():
			continue
		said = true
		effects.add_child(_label(String(pair[0]), UITheme.GOLD, UITheme.FONT_SMALL))
		for t in lines:
			effects.add_child(_bullet(String(t)))
	if not said:
		effects.add_child(_prose("Nothing beyond its lean.", UITheme.TEXT_DIM))
	_detail_box.add_child(effects.get_meta(&"card"))

	var lean: String = Locations.lean_text(loc)
	if lean != "":
		var tags := _section_card("Tag lean", ac)
		tags.add_child(_prose(lean))
		tags.add_child(_prose("While you are here, anything carrying one of these tags is "
			+ "%d%% more likely in every roll it is part of." % roundi(loc.tag_up * 100.0),
			UITheme.TEXT_DIM))
		_detail_box.add_child(tags.get_meta(&"card"))
		var favoured: Array = location_favours(loc)
		var fav := _section_card("Favoured here", ac)
		if favoured.is_empty():
			fav.add_child(_prose("Nothing in the roster carries these tags yet.", UITheme.TEXT_DIM))
		for group in favoured:
			fav.add_child(_label("%s (%d)" % [group["kind"], group["names"].size()],
				UITheme.GOLD, UITheme.FONT_SMALL))
			var flow := HFlowContainer.new()
			flow.add_theme_constant_override("h_separation", UITheme.GAP_TIGHT)
			flow.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)
			for n in group["names"]:
				flow.add_child(_chip(String(n), ac))
			fav.add_child(flow)
		_detail_box.add_child(fav.get_meta(&"card"))

# What a location's tags favour, grouped by kind: [{kind, names}], each list
# sorted, kinds with nothing left out. Public so a test can hold the panel to it.
static func location_favours(loc: LocationData) -> Array:
	var out: Array = []
	if loc == null or loc.tag_types.is_empty():
		return out
	var kinds: Array = [
		["Enemies", Data.all_goal_enemies(), "enemy"], ["Bosses", Data.all_bosses(), "boss"],
		["Items", Data.all_items2(), "item"], ["Scrolls", Data.all_scrolls(), "scroll"],
		["Potions", Data.all_potions(), "potion"], ["Cards", Data.all_cards(), "card"],
		["Wands", Data.all_wands(), "wand"], ["Trinkets", Data.all_trinkets(), "trinket"],
		["Weapons", Data.all_weapons(), "weapon"], ["Units", Data.all_units(), ""],
	]
	for k in kinds:
		var names: Array = []
		for thing in k[1]:
			if thing == null:
				continue
			for t in Locations.tags_of(thing):
				if loc.tag_types.has(t):
					# Named only once seen, like its own cell (GameStats.seen). Units
					# have no Collection tab, so nothing of theirs is hidden.
					if k[2] != "" and not GameStats.is_seen(k[2], thing.get("id")):
						names.append(UNSEEN_NAME)
						break
					var n = thing.get("display_name") if "display_name" in thing else null
					names.append(String(n) if n != null and String(n) != "" else String(thing.get("id")))
					break
		if names.is_empty():
			continue
		# The ones seen first, A-Z; the ??? after them.
		names.sort_custom(func(a, b):
			if (a == UNSEEN_NAME) != (b == UNSEEN_NAME):
				return b == UNSEEN_NAME
			return a.naturalnocasecmp_to(b) < 0)
		out.append({"kind": k[0], "names": names})
	return out

func _arrive_words(rule) -> String:
	if not (rule is Dictionary):
		return ""
	var n: int = int(rule.get("count", 1))
	match String(rule.get("op", "")):
		"spawn_enemy":
			return "%d random %s-tagged %s %s on" % [n, String(rule.get("tag", "")),
				Plural.word(n, "enemy", "enemies"), Plural.word(n, "walks", "walk")]
		"place_tile":
			return "%d %s %s on random squares" % [n, String(rule.get("tile", "")),
				Plural.word(n, "tile")]
		"place_unit":
			var s: String = "%d random %s-tagged %s on random squares" % [n,
				String(rule.get("tag", "")), Plural.word(n, "object")]
			if String(rule.get("favour", "")) != "":
				s += " (%d%% chance each is %s)" % [int(rule.get("favour_pct", 0)),
					String(rule.get("favour", "")).capitalize()]
			return s
	return String(rule.get("op", "")).capitalize()

func _standing_words(rule) -> String:
	if not (rule is Dictionary):
		return ""
	var v: float = float(rule.get("value", 0))
	match String(rule.get("op", "")):
		"damage_taken_mult":
			return "Damage you take is ×%s" % String.num(v, 2).trim_suffix(".0")
		"offering_rift":
			return "%d game in every offering is a free rift" % int(v)
		"push_mult":
			return "Every push goes %d× as far" % int(v)
	return "%s: %s" % [String(rule.get("op", "")).capitalize(), str(v)]

func _action_words(action) -> String:
	if not (action is Dictionary):
		return ""
	# The button's own words, with "(4 left)" said as the limit it is.
	var t: String = Locations.action_text(action, 0)
	var cut: int = t.rfind(" (")
	if cut > 0:
		t = t.substr(0, cut)
	return "%s — up to %s" % [t, Plural.count(int(action.get("limit", 1)), "time")]
