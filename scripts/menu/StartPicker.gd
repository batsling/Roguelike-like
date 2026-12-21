class_name StartPicker
extends Control

# THE OPENING SCREEN OF A RUN: what the Amulet is, and which road you open on.
#
# This used to be drawn into the overworld's own left column as `Phase.START_SELECT`
# — the ordinary two-column stage, with the offering panel swapped for a row of
# start cards. Three things were wrong with that, and they were all the same thing:
# the page is built for a run that has started, and at this moment none has.
#
#   * THE RIGHT-HAND HALF WAS DEAD. The board drew an empty 4x4 grid, a hero with
#     no run behind them, `AMULET PRESSURE 0`, `no route to the Amulet` and a Push /
#     Bomb toolbar that cannot be pressed — roughly 600x560 of furniture, at the
#     moment of the run's first decision, none of which could be read or used.
#   * THE HALF THAT MATTERED DID NOT FIT. The left column carried a four-line
#     wrapped heading, the cards, the hover line, the verb chips and the standing
#     checklist, and measured 647-675px of the 630 a 720p window leaves — so the
#     first screen of every run opened with a scrollbar and its last line sliced in
#     half. It was also the ONE phase with no fit test on it: every guard in
#     `test_overworld2.gd` runs after `choose_start`, on the phase with 58px spare.
#   * THE AMULET WAS A CLAUSE. The run's destination — the thing both roads end on
#     and the whole reason one road differs from another — was the opening phrase
#     of a wrapped sentence above two covers.
#
# So it is its own screen: the Amulet gets the top of it, with its art and its
# name at the size a destination deserves, and the roads are laid out under it as
# a choice between two named journeys rather than two covers in a strip.
#
# HOW IT IS SELECTED. Click a road to select it, Confirm to take it — the same
# preview-then-commit shape as `CharacterPicker`, and for the same reason: this is
# a screen whose job is to inform, and a card that commits on the first click
# cannot be read before it is answered. A road's own card (the enemy standing
# there, the shields it grants, its record) is still one click away on `⚙ Details`,
# which opens the ordinary `GameChoiceModal` every other game in the run opens.

# Confirm pressed; carries the INDEX into the host's start options.
signal chosen(index: int)
# The way out with no run taken — the host decides what that means.
signal cancelled

# The layer this screen mounts on. Above the run's pinned header (135), which is
# reporting a Health pool, a purse and a road walked that no run has yet — the
# screen stands the bar down while it is up, and this is the belt to that braces.
const LAYER := UITheme.Layer.START
# …and what it opens on top of ITSELF. The ladder window is 130 and the game-card
# popup is 124 by default, both of which are under this screen: without lifting
# them, `⚙ Details` (and the route ladder it can raise) opens perfectly and is
# never seen.
const MODAL_LAYER := UITheme.Layer.START_MODAL

# The Amulet's banner art, and a road card's cover. Both are deliberately smaller
# than the covers the offering draws: this screen has to hold a banner, two road
# cards and a footer inside 720p, and the art is the part that gives most room
# back per pixel. See `test_screens_fit.gd`.
const AMULET_ART := Vector2(104, 104)
const ROAD_ART := Vector2(184, 138)
const ROAD_WIDTH := 300
# The body waiting on a road, as art. Big enough to tell two enemies apart at a
# glance across three cards, small enough that the row it sits in costs less than
# the three wrapped lines of text it replaced.
const ENEMY_ART := Vector2(52, 52)

var _page: Node = null              # the Overworld2 this is choosing a start for
var _options: Array = []            # its `_start_options`, verbatim
var _selected: int = -1
var _cards: Array = []              # [{panel: PanelContainer, accent: Color}]
var _confirm: Button = null
var _layer: CanvasLayer = null

# `page` is the Overworld2: this screen reads its rolled start options and calls
# back into it for the two popups a road can open. It never chooses anything
# itself — `chosen` is the whole of what it reports.
static func open(page: Node) -> StartPicker:
	var picker := StartPicker.new()
	picker._page = page
	picker._options = page._start_options.duplicate()
	picker._layer = CanvasLayer.new()
	picker._layer.layer = LAYER
	picker._layer.process_mode = Node.PROCESS_MODE_ALWAYS
	page.add_child(picker._layer)
	picker._layer.add_child(picker)
	return picker

func _ready() -> void:
	# `set_anchors_and_offsets_preset`, not `set_anchors_preset` — see the note in
	# CharacterPicker._ready. This node is mounted at 0x0, so preserving its
	# current rect would anchor a 0x0 box to the layer and stay that size forever.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.shared()
	UITheme.dress(self)     # a theme does not cross the CanvasLayer above
	_build()

# Free the layer as well as the screen. Mounted the way `open` mounts it, freeing
# only the Control leaves an empty CanvasLayer on the page for every run started.
func close() -> void:
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	else:
		queue_free()

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _build() -> void:
	# OPAQUE, not a dim. Every other full-screen overlay in the project dims the
	# thing behind it because that thing is still the subject — the menu behind the
	# character picker, the run behind the map. Here what is behind is the empty
	# board and the un-started page, and letting it show through is the whole of
	# what was wrong with drawing this into the page in the first place.
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UITheme.BG_DEEP
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(1000, 0)
	panel.add_theme_stylebox_override("panel",
		UITheme.panel_box(UITheme.BG, UITheme.ACCENT.lerp(UITheme.BORDER, 0.4), 12, 20, 2))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	panel.add_child(vbox)

	vbox.add_child(_amulet_banner())
	vbox.add_child(_roads_heading())
	vbox.add_child(_roads_row())
	vbox.add_child(_footer())

	# Preselect the first road, so the screen is never showing a live Confirm with
	# nothing chosen and never showing a dead one either.
	if not _options.is_empty():
		select(0)

# THE AMULET, at the top and at the size of the thing the whole run is about. It
# is named here and on every card and every ladder rung (see `Overworld2.amulet_name`)
# — the run's destination stopped being a secret when the picker started quoting
# distances TO it, and a `???` you are asked to route towards is a worse question
# than a name.
func _amulet_banner() -> Control:
	var wrap := PanelContainer.new()
	wrap.add_theme_stylebox_override("panel",
		UITheme.accent_box(UITheme.GOLD, UITheme.PANEL, 14))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SECTION)
	wrap.add_child(row)

	var amulet: GameData = Data.get_game(GameState.amulet_game_id)
	if amulet != null and amulet.cover_image != null:
		var art := TextureRect.new()
		art.custom_minimum_size = AMULET_ART
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.texture = amulet.cover_image
		row.add_child(art)

	var facts := VBoxContainer.new()
	facts.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	facts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(facts)

	var eyebrow := Label.new()
	eyebrow.text = "🏆  Amulet Game"
	eyebrow.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	eyebrow.add_theme_color_override("font_color", UITheme.GOLD.lerp(UITheme.TEXT_DIM, 0.4))
	facts.add_child(eyebrow)

	var name_lbl := Label.new()
	name_lbl.text = _page.amulet_name()
	name_lbl.add_theme_font_size_override("font_size", UITheme.FONT_HERO)
	name_lbl.add_theme_color_override("font_color", UITheme.GOLD)
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	facts.add_child(name_lbl)

	if amulet != null:
		var meta := Label.new()
		var bits: Array = [RunGraph.type_label(amulet.type)]
		if amulet.year > 0:
			bits.append(str(amulet.year))
		meta.text = "  ·  ".join(bits)
		meta.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
		meta.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		facts.add_child(meta)

	var where: Control = _location_preview()
	if where != null:
		row.add_child(where)

	return wrap

# WHERE THE RUN STARTS (the owner, 22 Nov 2026: "have the starting location
# previewed somewhere in the starting screen instead of popping up"). The run's
# first location is dealt before this screen opens (GameLoop2.start_run) and it
# already leans the enemies waiting on the entrances below, so it is read HERE,
# while the entrance is being chosen, and nothing pops up after Begin. It sits on
# the Amulet banner's right, which was empty, so the screen grows no taller.
const LOCATION_ART := Vector2(120, 75)
const LOCATION_TEXT_W := 270.0

func _location_preview() -> Control:
	var loc: LocationData = Locations.current()
	if loc == null:
		return null
	var box := HBoxContainer.new()
	box.name = "StartLocation"
	box.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if loc.image != null:
		var art := TextureRect.new()
		art.texture = loc.image
		art.custom_minimum_size = LOCATION_ART
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.clip_contents = true
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(art)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_NONE)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(col)
	col.add_child(_line("Starting location  ·  %s" % Locations.tier_name(loc),
		UITheme.GOLD.lerp(UITheme.TEXT_DIM, 0.4), UITheme.FONT_SMALL))
	col.add_child(_line(loc.display_name, UITheme.GOLD, UITheme.FONT_SUB))
	# Its good parts green and its bad parts red (LocationData.rich_description).
	var said: Control = LiveNumbers.body(loc.rich_description(), UITheme.TEXT, UITheme.FONT_SMALL)
	said.custom_minimum_size = Vector2(LOCATION_TEXT_W, 0)
	col.add_child(said)
	Keywords.attach(col, loc.description)
	var lean: String = Locations.lean_text(loc)
	if lean != "":
		col.add_child(_line(lean, UITheme.TEXT_DIM, UITheme.FONT_SMALL))
	return box


func _line(text: String, color: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(LOCATION_TEXT_W, 0)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

# One line. The screen used to explain itself here in two (how many genres, that
# the start is a real game rather than a free move); the cards already say it.
func _roads_heading() -> Control:
	var head := Label.new()
	head.text = "Choose an Entrance"
	head.add_theme_font_size_override("font_size", UITheme.FONT_TITLE)
	head.add_theme_color_override("font_color", UITheme.ACCENT)
	return head

func _roads_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SECTION)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _options.is_empty():
		var l := Label.new()
		l.text = "No start could be rolled — check the game filter in Settings."
		l.add_theme_color_override("font_color", UITheme.DANGER)
		row.add_child(l)
		return row
	for i in range(_options.size()):
		row.add_child(_road_card(i, _options[i]))
	return row

# One road: its genre, its cover, its name, how far it stands from the Amulet, and
# what is waiting on it. The enemy is on the FACE of the card rather than behind a
# hover, because on this screen there are two cards and all the room in the world
# — the offering's cards hide it because there are three of them in a 150px strip.
func _road_card(index: int, opt: Dictionary) -> Control:
	var game: GameData = opt["game"]
	if game != null:
		GameStats.mark_seen("game", game.id)
	var accent: Color = RunGraph.type_color(int(opt["type"]))

	var wrap := PanelContainer.new()
	wrap.custom_minimum_size = Vector2(ROAD_WIDTH, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	wrap.add_child(box)

	var genre := Label.new()
	genre.text = RunGraph.type_label(int(opt["type"])).to_upper()
	genre.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	genre.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	genre.add_theme_color_override("font_color", accent)
	box.add_child(genre)

	# What the genre hands over (GameState.START_GEAR). Under the genre because it
	# IS the genre's: three cards are three genres, so this is three kits to choose
	# between, and a kit picked blind would not be a choice.
	var gear := Label.new()
	gear.name = "Gear"
	gear.text = GameState.start_gear_text(int(opt["type"]))
	gear.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gear.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gear.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	gear.add_theme_color_override("font_color", UITheme.TEXT)
	box.add_child(gear)

	# The cover is the button: clicking anywhere on the art selects the road.
	var btn := HoverButton.new()
	btn.custom_minimum_size = ROAD_ART
	btn.flat = true
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(func(): select(index))
	if game.cover_image != null:
		var art := TextureRect.new()
		art.set_anchors_preset(Control.PRESET_FULL_RECT)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.texture = game.cover_image
		btn.add_child(art)
	else:
		btn.text = game.display_name
	box.add_child(btn)

	var name_lbl := Label.new()
	name_lbl.text = game.display_name
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	name_lbl.add_theme_color_override("font_color", UITheme.TEXT)
	box.add_child(name_lbl)

	var dist := Label.new()
	dist.text = _page._start_distance_text(int(opt["path_len"]))
	dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dist.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dist.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	dist.add_theme_color_override("font_color", UITheme.GOLD)
	box.add_child(dist)

	box.add_child(_waiting_row(opt.get("enemy"), _extra_bodies(index)))

	# ONE BUTTON. There used to be an `→ Optimal Path` beside it, and it was a
	# second door into a picture `⚙ Details` already draws: the card it opens
	# carries the same route ladder (GameChoiceModal's optimal path), so the two
	# buttons led to the same road.
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	box.add_child(tools)
	var card_btn := HoverButton.new()
	card_btn.text = "⚙  Details"
	card_btn.tooltip_text = "The full card: the enemy, its goal, the shields this game grants, your record in it, and the optimal path to %s." % _page.amulet_name()
	card_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_btn.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	card_btn.pressed.connect(func(): _page.open_start_choice(index))
	tools.add_child(card_btn)

	_cards.append({"panel": wrap, "accent": accent})
	return wrap

# WHAT IS WAITING ON THAT ROAD, as a PICTURE. It was a written line — "☠ Carcass —
# Defeat 10+ spiders" — which is two facts in a sentence long enough to wrap onto
# three lines under a card that is already carrying a cover, a name and a
# distance. Three roads' worth of that is a wall of text at the exact moment the
# player is trying to compare three pictures.
#
# So the body is its portrait and the words are on the hover, which is how every
# other enemy on a card is drawn (OfferingCards._beatable_pip). The goal is not
# lost: it is one hover away here and spelled out in full on ⚙ Details, which is
# the screen for reading rather than comparing.
#
# A body with no portrait authored falls back to its NAME rather than to a gap —
# an empty row under one of three cards reads as that road having no enemy, which
# is a different and much better thing than "we have no picture of it".
# How many MORE bodies than the pictured one walk on with this start: every
# game stands up two (§19.10) and the second is rolled on arrival, so the
# card can promise it without naming it. Asked of the page's own offering logic so
# the picker and the popup behind ⚙ Details cannot disagree about the count.
func _extra_bodies(index: int) -> int:
	if _page == null or not _page.has_method("_start_choice") or _page._offering == null:
		return 0
	return maxi(_page._offering.bodies_expected(_page._start_choice(index)) - 1, 0)

func _waiting_row(enemy: GoalEnemyData, extra: int = 0) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	row.custom_minimum_size = Vector2(0, ENEMY_ART.y)
	if enemy == null:
		var free := Label.new()
		free.text = "No enemy — a free game."
		free.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		free.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		row.add_child(free)
		return row
	var tip: String = enemy.display_name
	if enemy.goal != "":
		tip += "\n%s" % enemy.goal
	tip += "\n\nIt walks on with the game and follows you until its goal is cleared."
	if enemy.image != null:
		# THE BOARD'S HOVER CARD, not a stock tooltip: the same art, name, goal and
		# abilities a body on the board shows, so the enemy reads the same before
		# the run starts as it will once it is standing there.
		var hot := HoverPanel.new()
		hot.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		hot.mouse_filter = Control.MOUSE_FILTER_STOP
		var art := UITheme.crisp_tex(enemy.image, int(ENEMY_ART.x))
		art.custom_minimum_size = ENEMY_ART
		UITheme.apply_crisp(art, enemy.image)
		hot.add_child(art)
		HoverCard.attach(hot, BattlefieldView.offered_enemy_hover(enemy,
			"It walks on with the game and follows you until its goal is cleared."))
		row.add_child(hot)
	else:
		var named := Label.new()
		named.text = "☠  %s" % enemy.display_name
		named.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		named.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		named.tooltip_text = tip
		named.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(named)
	# "+ ?" for each body still to be rolled: the picture is the one you know, the
	# question mark the one you'll meet when you arrive.
	if extra > 0:
		var more := Label.new()
		more.name = "MoreBodies"
		more.text = "+ ?" if extra == 1 else "+ %d ?" % extra
		more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		more.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
		more.add_theme_color_override("font_color", UITheme.DANGER)
		more.tooltip_text = ("%s more enem%s walk%s on with it — rolled when you arrive, "
			+ "so nobody knows which yet.") % [
			"One" if extra == 1 else str(extra), "y" if extra == 1 else "ies",
			"s" if extra == 1 else ""]
		more.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(more)
	return row

func _footer() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	var cancel := HoverButton.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(150, 42)
	cancel.tooltip_text = "Back to the main menu — no run is started."
	cancel.pressed.connect(func(): cancelled.emit())
	row.add_child(cancel)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_confirm = HoverButton.new()
	_confirm.text = "Begin"
	_confirm.disabled = true
	_confirm.custom_minimum_size = Vector2(200, 42)
	_confirm.add_theme_stylebox_override("normal", UITheme.accent_box(UITheme.ACCENT, UITheme.PANEL_HI, 8))
	_confirm.add_theme_color_override("font_color", UITheme.GOLD)
	_confirm.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	_confirm.pressed.connect(func():
		if _selected >= 0:
			chosen.emit(_selected))
	row.add_child(_confirm)
	return row

# ---------------------------------------------------------------------------
# Selection
# ---------------------------------------------------------------------------

# Public so a test can drive the same path a click takes, and so the host can
# preselect one. Out-of-range is a no-op rather than an error: the roads come from
# a random graph and a caller should not have to bounds-check the roster.
func select(index: int) -> void:
	if index < 0 or index >= _cards.size():
		return
	_selected = index
	for i in range(_cards.size()):
		var accent: Color = _cards[i]["accent"]
		var on: bool = i == index
		_cards[i]["panel"].add_theme_stylebox_override("panel", UITheme.panel_box(
			UITheme.PANEL_HI if on else UITheme.PANEL,
			accent if on else UITheme.BORDER, 10, 10, 2 if on else 1))
	if _confirm != null:
		_confirm.disabled = false
		var game: GameData = _options[index]["game"]
		# The lit card already names the game; Begin says it on hover.
		_confirm.text = "Begin"
		_confirm.tooltip_text = "Begin with %s" % game.display_name

# Which road is selected, or -1. Read by the tests and by nothing else.
func selected_index() -> int:
	return _selected
