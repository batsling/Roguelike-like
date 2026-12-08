extends Node

# Developer panel: press ` (backtick) to open. Gated on Settings.dev_mode, built
# entirely in code, and living under the DevTools autoload so it floats above
# whatever scene is running and survives scene changes.
#
# NOT AN AUTOLOAD ITSELF (27 Nov 2026). It was, and its thousand lines were
# compiled on every boot — ~170 ms of every launch and test run — for a panel a
# normal session never opens. `scripts/autoload/DevTools.gd` is now a stub that
# owns the key and loads this by path the first time it is pressed.
#
# Five tabs, in the order you reach for them:
#
#   GRANT   put content into the run — items, scrolls, pills, and statuses (§13)
#           with a target picker, since a status can land on the player or on any
#           body on the board.
#   RUN     move the run's numbers — Health / Max Health, every board verb, gold,
#           banked chests, level, and the difficulty tier.
#   BOARD   spawn a goal-enemy or a boss, and act on what is already standing:
#           stun / push / bomb / defeat / remove, or hang a status on one.
#   FLOW    move the run itself — jump to any game, reveal the amulet, force the
#           win or the loss.
#   EVENTS  start any authored event where you stand, and — the half that is
#           really the point — say why each one is or is not turning up on its
#           own. See _build_events_tab.
#   BOT     the test bot (scripts/dev/PlayBot.gd): plays whole runs by itself on a
#           profile of its own and writes down every error, stuck screen and
#           broken rule it meets. Start / Stop, and the reports it wrote.
#
# Everything here goes through the SAME public API the game does (GameState.
# apply_status, GameLoop2.spawn_to_stack, Overworld2.travel_to_game …) so a thing
# that works in the panel works in the game, and the panel can't drift into
# testing a path nothing else takes.

const MAX_RESULTS := 120

const TABS := ["grant", "run", "board", "flow", "events", "bot"]
const TAB_LABELS := {"grant": "Grant", "run": "Run", "board": "Board",
	"flow": "Flow", "events": "Events", "bot": "Bot"}
# What the Grant tab is granting.
const GRANT_KINDS := ["items", "scrolls", "pills", "potions", "cards", "wands",
	"trinkets", "weapons", "bags", "statuses"]
const GRANT_LABELS := {"items": "Items", "scrolls": "Scrolls", "pills": "Pills",
	"potions": "Potions", "cards": "Cards", "wands": "Wands",
	"trinkets": "Trinkets", "weapons": "Weapons", "bags": "Bags", "statuses": "Statuses"}
# Where a granted status lands (GameLoop2's own target words, plus the player).
const STATUS_TARGETS := ["player", "current", "all", "random"]

var _layer: CanvasLayer = null
var _search: LineEdit = null
var _body: VBoxContainer = null       # the active tab's contents
var _hint: Label = null
var _search_row: Control = null

var _tab: String = "grant"
var _grant_kind: String = "items"
var _status_target: String = "player"
var _stacks: int = 1
# Board tab: what a spawn rolls, and the amount a Run-tab nudge moves.
var _spawn_boss: bool = false
var _step: int = 1
# Bot tab: the session the Start button begins.
var _bot_runs: int = 10
var _bot_seed: String = ""
var _bot_watch: bool = false
# Pins: "" / -1 lets the bot cycle (player, character, Fracture) or roll (style).
var _bot_player: String = ""
var _bot_character: String = ""
var _bot_fracture: int = -1
var _bot_style: String = ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _is_open() -> bool:
	return _layer != null and _layer.visible

func _toggle() -> void:
	if _layer == null:
		_build()
		# _build leaves the layer HIDDEN. A CanvasLayer is visible by default, so
		# building it here and then flipping `visible` would turn the panel off on
		# the very first press — the first ` did nothing and the second opened it.
		_layer.visible = false
	_layer.visible = not _layer.visible
	if _layer.visible:
		_rebuild()
		_search.grab_focus()

func _close() -> void:
	if _layer != null:
		_layer.visible = false

# ---------------------------------------------------------------------------
# Shell
# ---------------------------------------------------------------------------

func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 200
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -340
	panel.offset_top = -340
	panel.offset_right = 340
	panel.offset_bottom = 340
	# Its own opaque ground. Without this the panel takes the theme's default
	# (transparent here) and the whole overworld reads straight through the tool
	# you are trying to use.
	panel.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.BG_DEEP, 0.99), 0, 0, 2, UITheme.ACCENT))
	_layer.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", UITheme.GAP)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "Dev Tools"
	title.add_theme_font_size_override("font_size", UITheme.FONT_TITLE_LG)
	vbox.add_child(title)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	vbox.add_child(tabs)
	var group := ButtonGroup.new()
	for t in TABS:
		var b := Button.new()
		b.text = TAB_LABELS[t]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = t == _tab
		var key: String = t
		b.pressed.connect(func() -> void:
			_tab = key
			_rebuild())
		tabs.add_child(b)

	_search = LineEdit.new()
	_search.placeholder_text = "Search a name…"
	_search.text_changed.connect(func(_t: String) -> void: _rebuild_body())
	_search_row = _search
	vbox.add_child(_search)

	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	_hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.78))
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_hint)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(640, 430)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	scroll.add_child(_body)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", UITheme.GAP)
	vbox.add_child(bar)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	var close_btn := Button.new()
	close_btn.text = "Close (`)"
	close_btn.pressed.connect(_close)
	bar.add_child(close_btn)

# Repaint everything: the hint, whether the search box applies, and the body.
func _rebuild() -> void:
	if _body == null:
		return
	_hint.text = _hint_text()
	# RUN and BOT have nothing to search — every control is on screen at once.
	_search_row.visible = _tab != "run" and _tab != "bot"
	_rebuild_body()

func _hint_text() -> String:
	match _tab:
		"run":
			return "Nudge the run's numbers. The step size applies to every ± below."
		"board":
			return "Spawn a body, or act on one already standing. Instance ids are the handles the loop uses."
		"flow":
			return "Move the run itself. Jumping does not resolve a game or touch the board."
		"events":
			return "Click an event to start it where you stand. Greyed rows say why one is not turning up on its own."
		"bot":
			return "Plays whole runs by itself and writes down every error, stuck screen and broken rule it meets."
		_:
			match _grant_kind:
				"scrolls":
					return "Click a scroll to add it (unidentified) to your loot."
				"pills":
					return "Click a pill to add it (unidentified) to your loot. The Horse toggle grants the oversized dose — the 5%% roll, on demand (§4.3)."
				"weapons":
					return "Click a weapon to add it to your loot. Full hands it over ready to swing; Empty is how a run pays one out (§12)."
				"statuses":
					return "Click a status to apply it. 'Player' is your own side; the rest land on bodies (§13)."
				_:
					return "Click an item to add it to your inventory."

func _rebuild_body() -> void:
	if _body == null:
		return
	for child in _body.get_children():
		child.queue_free()
	match _tab:
		"run":
			_build_run_tab()
		"board":
			_build_board_tab()
		"flow":
			_build_flow_tab()
		"events":
			_build_events_tab()
		"bot":
			_build_bot_tab()
		_:
			_build_grant_tab()

func _query() -> String:
	return _search.text.strip_edges().to_lower() if _search != null else ""

# ---------------------------------------------------------------------------
# Shared widgets
# ---------------------------------------------------------------------------

# A radio row: [{label, value}], calling `on_pick` with the chosen value.
func _radio_row(title: String, options: Array, current: String, on_pick: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	if title != "":
		var l := Label.new()
		l.text = title
		l.add_theme_color_override("font_color", Color(0.7, 0.7, 0.78))
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
	var group := ButtonGroup.new()
	for opt in options:
		var b := Button.new()
		b.text = String(opt["label"])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = String(opt["value"]) == current
		var v: String = String(opt["value"])
		b.pressed.connect(func() -> void: on_pick.call(v))
		row.add_child(b)
	return row

# A label and a drop-down of `options` ({label, value}), for a choice with too
# many answers for a row of buttons.
func _choice_row(title: String, options: Array, current: String, on_pick: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(90, 0)
	l.add_theme_color_override("font_color", Color(0.7, 0.7, 0.78))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var pick := OptionButton.new()
	for i in range(options.size()):
		pick.add_item(String(options[i]["label"]), i)
		if String(options[i]["value"]) == current:
			pick.select(i)
	pick.item_selected.connect(func(i: int) -> void: on_pick.call(String(options[i]["value"])))
	row.add_child(pick)
	return row

# A labelled number with − / + buttons. `get_value` is read every repaint so the
# row always shows the live figure rather than a snapshot.
func _stepper(label: String, get_value: Callable, apply: Callable,
		suffix: String = "") -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	var name_lbl := Label.new()
	name_lbl.text = label
	name_lbl.custom_minimum_size = Vector2(150, 0)
	name_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(name_lbl)
	var value := Label.new()
	value.text = "%s%s" % [str(get_value.call()), suffix]
	value.custom_minimum_size = Vector2(70, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(value)
	for spec in [{"t": "−", "d": -1}, {"t": "+", "d": 1}]:
		var b := Button.new()
		b.text = String(spec["t"])
		b.custom_minimum_size = Vector2(34, 0)
		var dir: int = int(spec["d"])
		b.pressed.connect(func() -> void:
			apply.call(dir * _step)
			_rebuild_body())
		row.add_child(b)
	return row

# One clickable result line with an optional right-hand detail column.
func _row_button(label: String, detail: String, on_press: Callable) -> Control:
	var btn := Button.new()
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.text = label if detail == "" else "%s      %s" % [label, detail]
	# A long row (an engine error's text, in the Bot tab) is cut to the panel with
	# an ellipsis and read in full on hover: as wide as its text, it pushed the
	# whole body into a sideways scroll and cut every paragraph above it.
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.tooltip_text = btn.text
	btn.pressed.connect(on_press)
	return btn

func _section(title: String) -> Control:
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
	l.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	return l

func _note(text: String) -> Control:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	l.add_theme_color_override("font_color", Color(0.65, 0.65, 0.72))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _say(text: String, color: Color = Color(0.8, 1.0, 0.8)) -> void:
	Notifications.notify(text, color)
	GameLog.add("[dev] %s" % text, color)

# ---------------------------------------------------------------------------
# GRANT
# ---------------------------------------------------------------------------

func _build_grant_tab() -> void:
	var kinds: Array = []
	for k in GRANT_KINDS:
		kinds.append({"label": GRANT_LABELS[k], "value": k})
	_body.add_child(_radio_row("", kinds, _grant_kind, func(v: String) -> void:
		_grant_kind = v
		_rebuild()))

	# Statuses need to know WHERE they land and HOW MANY stacks before the list is
	# any use, so those controls sit above it rather than per row.
	if _grant_kind == "statuses":
		var targets: Array = []
		for t in STATUS_TARGETS:
			targets.append({"label": t.capitalize(), "value": t})
		_body.add_child(_radio_row("Target:", targets, _status_target,
			func(v: String) -> void:
				_status_target = v
				_rebuild_body()))
		_body.add_child(_stepper("Stacks to apply", func(): return _stacks,
			func(d: int) -> void: _stacks = maxi(1, _stacks + d)))

	# A pill has two doses and the 5% roll is not something a dev panel should have
	# to re-roll for, so which one a grant hands over is a switch above the list —
	# the same shape the status target picker takes for the same reason.
	if _grant_kind == "pills":
		_body.add_child(_radio_row("Dose:", [
			{"label": "Normal", "value": "normal"},
			{"label": "Horse", "value": "horse"},
		], "horse" if _grant_horse else "normal", func(v: String) -> void:
			_grant_horse = v == "horse"
			_rebuild_body()))
	# A weapon arrives EMPTY in a real run and is charged by its own goal (§12), so
	# testing a swing would otherwise mean playing a game first. Full is the switch
	# for that; Empty is the grant the run itself makes.
	if _grant_kind == "weapons":
		_body.add_child(_radio_row("Charges:", [
			{"label": "Empty", "value": "empty"},
			{"label": "Full", "value": "full"},
		], "full" if _grant_charged else "empty", func(v: String) -> void:
			_grant_charged = v == "full"
			_rebuild_body()))

	match _grant_kind:
		"scrolls":
			_list_scrolls()
		"pills":
			_list_pills()
		"potions":
			_list_potions()
		"cards":
			_list_cards()
		"wands":
			_list_wands()
		"trinkets":
			_list_trinkets()
		"weapons":
			_list_weapons()
		"bags":
			_list_bags()
		"statuses":
			_list_statuses()
		_:
			_list_items()

# What the Add-item list may offer: the 2.0 set, and nothing else.
#
# It used to be this WITH Data.all_items() appended — the 112 combat-era items
# from data/items, the deckbuilder's relics from the build this one replaced.
# They are ItemData too, so they listed and granted cleanly and then sat in the
# pack doing nothing, because the games-first run has no code that honours them;
# and 112 of them buried the 21 that work. Everything else this panel grants
# (scrolls, statuses, enemies) was already 2.0-only. This was the list that
# wasn't, which is why dev mode looked like it was full of the old game.
#
# Its own function so a test can check the pool without building the panel.
func item_pool() -> Array:
	return Data.all_items2()

func _list_items() -> void:
	var query: String = _query()
	var pool: Array = item_pool()
	var rows: Array = []
	for it in pool:
		if not (it is ItemData):
			continue
		var label: String = String(it.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var item: ItemData = it
		rows.append({"label": label,
			"detail": "%s · %s" % [UITheme.item_class_name(it), it.source_game],
			"press": func() -> void:
				GameState.add_item(item)
				_say("Added item: %s" % item.display_name)})
	_emit_rows(rows)

func _list_scrolls() -> void:
	var query: String = _query()
	var rows: Array = []
	for s in Data.all_scrolls():
		if not (s is ScrollData):
			continue
		var label: String = String(s.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var scroll: ScrollData = s
		rows.append({"label": label, "detail": String(s.rarity),
			"press": func() -> void:
				GameState.add_scroll_loot(scroll.id)
				_say("Added scroll: %s" % scroll.display_name, Color(0.61, 0.35, 0.71))})
	_emit_rows(rows)

# Every pill, at whichever dose the toggle is on, with the COLOUR this run dealt
# it in the detail column — which is the one thing a dev panel can say that the
# game deliberately will not (§4.3). Granting one does NOT identify it: the point
# of a pill is finding out, and a debug grant that gave the answer away could not
# be used to test the finding out.
var _grant_horse: bool = false
# Whether a weapon grant arrives charged (see `_list_weapons`).
var _grant_charged: bool = true

func _list_pills() -> void:
	var query: String = _query()
	var rows: Array = []
	# The golden pill heads the list: it is not one of the ten, and at 0.76% a drop
	# it is not something to wait for while testing it. The Dose switch above picks
	# the golden horse pill.
	if query == "" or "golden".contains(query):
		rows.append({"label": "Golden Pill", "detail": "random pill every use · 10% to vanish",
			"press": func() -> void:
				GameState.loot_items.append(PillSystem.golden_entry(_grant_horse))
				GameState.emit_signal("inventory_changed")
				_say("Added %s" % ("Golden Horse Pill" if _grant_horse else "Golden Pill"),
					Color(0.95, 0.8, 0.3))})
	for p in Data.all_pills():
		if not (p is PillData):
			continue
		var label: String = String(p.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var pill: PillData = p
		var color: String = PillSystem.color_for(pill.id)
		var known: String = "known" if PillSystem.is_identified(pill.id) else "unknown"
		rows.append({"label": label, "detail": "%s · %s · %s" % [pill.preference, color, known],
			"press": func() -> void:
				GameState.add_pill_loot(pill.id, _grant_horse)
				_say("Added %spill: %s (%s)" % [
					"horse " if _grant_horse else "", pill.display_name, color],
					Color(0.45, 0.78, 0.55))})
	_emit_rows(rows)

# Every potion, with the VIAL this run dealt it in the detail column — the same
# thing the pill list says and the same reason the game will not (§6). Granting one
# does not identify it: the point of a potion is finding out, and a debug grant
# that gave the answer away could not be used to test the finding out.
func _list_potions() -> void:
	var query: String = _query()
	var rows: Array = []
	for p in Data.all_potions():
		if not (p is PotionData):
			continue
		var label: String = String(p.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var potion: PotionData = p
		var vial: String = PotionSystem.color_name(PotionSystem.color_for(potion.id))
		var known: String = "known" if PotionSystem.is_identified(potion.id) else "unknown"
		rows.append({"label": label, "detail": "%s · %s · %s · %s" % [
			potion.rarity, potion.preference, vial, known],
			"press": func() -> void:
				GameState.add_potion_loot(potion.id)
				_say("Added potion: %s (%s)" % [potion.display_name, vial],
					Color(0.62, 0.55, 0.86))})
	_emit_rows(rows)

# Every card, with what it does in the detail column — where the other three lists
# withhold that on purpose. There is nothing here for a grant to give away: a card
# is readable in the pack the moment it lands, so a list that hid its effect would
# be hiding it from the developer alone.
func _list_cards() -> void:
	var query: String = _query()
	var rows: Array = []
	# The curse cards are listed too, so one can be handed to the run to test.
	for c in Data.all_cards() + Data.all_curse_cards():
		if not (c is CardData):
			continue
		var label: String = String(c.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var card: CardData = c
		rows.append({"label": label, "detail": "%s · %s · %s" % [
			card.rarity, card.set_name if card.set_name != "" else "Card",
			card.description],
			"press": func() -> void:
				# A curse goes through the curse path, so it is PLACED like a real one.
				if card.is_curse():
					GameState.add_curse_card(card.id)
				else:
					GameState.add_card_loot(card.id)
				_say("Added card: %s" % card.display_name, CardSystem.CARD_COLOR)})
	_emit_rows(rows)

# Every wand, with its charge count and what it does. It gives away what a run
# withholds, exactly as the cards list does and for a blunter reason: a grant panel
# that made the developer zap six charges to find out which stick they had just
# handed themselves would be a debug tool with a minigame in it.
func _list_wands() -> void:
	var query: String = _query()
	var rows: Array = []
	for w in Data.all_wands():
		if not (w is WandData):
			continue
		var label: String = String(w.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var wand: WandData = w
		rows.append({"label": label, "detail": "%s · %s · %s" % [
			wand.rarity, Plural.count(wand.starting_charges(), "charge"), wand.description],
			"press": func() -> void:
				GameState.add_wand_loot(wand.id)
				_say("Added wand: %s" % wand.display_name, WandSystem.WAND_COLOR)})
	_emit_rows(rows)

# Every trinket, with what it does — like the cards list, there is nothing a
# trinket withholds for a grant to give away (docs/loot-passives.md).
func _list_trinkets() -> void:
	var query: String = _query()
	var rows: Array = []
	for t in Data.all_trinkets():
		if not (t is TrinketData):
			continue
		var label: String = String(t.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var trinket: TrinketData = t
		rows.append({"label": label, "detail": "%s · %s" % [trinket.rarity, trinket.description],
			"press": func() -> void:
				GameState.add_trinket_loot(trinket.id)
				_say("Added trinket: %s" % trinket.display_name, LootSystem.LOOT_COLOR)})
	_emit_rows(rows)

# Every weapon (docs/loot-passives.md §12), empty or full per the switch above.
func _list_weapons() -> void:
	var query: String = _query()
	var rows: Array = []
	for w in Data.all_weapons():
		if not (w is WeaponData):
			continue
		var label: String = String(w.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var weapon: WeaponData = w
		rows.append({"label": label, "detail": "%s · %dx%d · %s" % [weapon.rarity,
				weapon.size.x, weapon.size.y, weapon.description],
			"press": func() -> void:
				var charges: int = weapon.max_charges if _grant_charged else 0
				if GameState.add_weapon_loot(weapon.id, charges).is_empty():
					_say("Could not add %s" % weapon.display_name, UITheme.DANGER)
				else:
					_say("Added weapon: %s" % weapon.display_name, WeaponSystem.WEAPON_COLOR)})
	_emit_rows(rows)

# Every bag, attached wherever it fits best (docs/loot-passives.md §6) — to place
# one by hand, drag it into position in the loot window afterwards.
func _list_bags() -> void:
	var query: String = _query()
	var rows: Array = []
	for b in Data.all_bags():
		if not (b is BagData):
			continue
		var label: String = String(b.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var bag: BagData = b
		rows.append({"label": label, "detail": "%s · %dx%d · %s" % [bag.rarity,
				bag.size.x, bag.size.y, LootSystem.bag_description(bag)],
			"press": func() -> void:
				if GameState.add_bag_loot(bag.id):
					_say("Added bag: %s" % bag.display_name, LootSystem.LOOT_COLOR)
				else:
					_say("No room for %s" % bag.display_name, UITheme.DANGER)})
	_emit_rows(rows)

func _list_statuses() -> void:
	var query: String = _query()
	var rows: Array = []
	for s in Data.all_statuses():
		if not (s is StatusData):
			continue
		var label: String = String(s.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var status: StatusData = s
		# What it will DO once applied, on the side it is about to land on — the
		# panel names the consequence rather than making you remember the sheet.
		var which: StringName = StatusData.PLAYER if _status_target == "player" \
			else StatusData.ENEMY
		rows.append({"label": label,
			"detail": "%s · %s" % [String(status.mode_for(which)).capitalize(),
				String(status.kind).capitalize()],
			"press": _grant_status.bind(status)})
	_emit_rows(rows)

func _grant_status(status: StatusData) -> void:
	if _status_target == "player":
		GameState.apply_status(status.id, _stacks)
		_say("%s %d on the player." % [status.display_name, _stacks], Color(0.9, 0.8, 1.0))
		return
	var hit: int = GameLoop2.apply_enemy_status(status.id, _stacks, _status_target)
	if hit == 0:
		_say("No body to put %s on (target: %s)." % [status.display_name, _status_target],
			Color(1.0, 0.7, 0.5))
	else:
		_say("%s %d on %d enem%s." % [status.display_name, _stacks, hit,
			"y" if hit == 1 else "ies"], Color(0.9, 0.8, 1.0))

func _emit_rows(rows: Array) -> void:
	rows.sort_custom(func(a, b): return String(a["label"]) < String(b["label"]))
	var shown: int = 0
	for r in rows:
		if shown >= MAX_RESULTS:
			break
		_body.add_child(_row_button(String(r["label"]), String(r.get("detail", "")),
			r["press"]))
		shown += 1
	if rows.is_empty():
		_body.add_child(_note("Nothing matches."))
	elif rows.size() > shown:
		_body.add_child(_note("…and %d more — refine the search." % (rows.size() - shown)))

# ---------------------------------------------------------------------------
# RUN
# ---------------------------------------------------------------------------

func _build_run_tab() -> void:
	var steps: Array = []
	for n in [1, 5, 10]:
		steps.append({"label": "±%d" % n, "value": str(n)})
	_body.add_child(_radio_row("Step:", steps, str(_step), func(v: String) -> void:
		_step = int(v)
		_rebuild_body()))

	_body.add_child(_section("Vitals"))
	_body.add_child(_stepper("Health", func(): return GameState.hp,
		func(d: int) -> void: GameState.change_hp(d)))
	_body.add_child(_stepper("Max Health", func(): return GameState.max_hp,
		func(d: int) -> void: GameState.set_max_hp(maxi(0, GameState.max_hp + d), false)))
	_body.add_child(_stepper("Gold", func(): return GameState.gold,
		func(d: int) -> void: GameState.change_gold(d)))

	_body.add_child(_section("Board verbs"))
	# Routed through grant_run_stat, the same call an item's gain_stat makes, so a
	# verb nudged here goes through every amplifier a real grant would.
	for spec in [{"label": "Temporary Shields", "stat": "shields"},
			{"label": "Shields", "stat": "bonus_shields"},
			{"label": "Bash", "stat": "bash"},
			{"label": "Dash", "stat": "dash"}, {"label": "Push", "stat": "push"},
			{"label": "Transmute", "stat": "transmute"}, {"label": "Scramble", "stat": "scramble"},
			{"label": "Bombs", "stat": "bombs"}, {"label": "Keys", "stat": "keys"}]:
		var stat: String = String(spec["stat"])
		_body.add_child(_stepper(String(spec["label"]),
			func(): return GameState.verb_value(stat),
			func(d: int) -> void: GameState.grant_run_stat(stat, d)))

	_body.add_child(_section("Progress"))
	_body.add_child(_stepper("Player level", func(): return GameState.player_level,
		func(d: int) -> void: GameState.player_level = maxi(1, GameState.player_level + d)))
	_body.add_child(_stepper("Banked chests", func(): return GameState.pending_chests,
		func(d: int) -> void:
			if d > 0:
				GameState.grant_chest(d)
			else:
				for i in range(-d):
					GameState.take_pending_chest()))
	# The tier is DERIVED from games_played (RunDifficulty.tier_for), so the panel
	# moves the count rather than pretending the tier is a field.
	_body.add_child(_stepper("Games played", func(): return GameState.games_played,
		func(d: int) -> void:
			GameState.games_played = maxi(0, GameState.games_played + d)
			GameLoop2.loop_changed.emit()))
	_body.add_child(_note("Difficulty tier is derived from games played — currently %s."
		% RunDifficulty.tier_name(RunDifficulty.current_tier())))

	# FRACTURES (docs/fracture-design.md §9): the run's level, set live so any rung
	# can be tried without climbing to it, and the PLAYER's unlocks opened so
	# the picker can be tried the same way. Neither is a win: nothing is recorded.
	_body.add_child(_section("%s Fracture" % Fracture.GLYPH))
	_body.add_child(_stepper("Fracture", func(): return GameState.fracture,
		func(d: int) -> void:
			GameState.fracture = clampi(GameState.fracture + signi(d), 0, Fracture.MAX)
			GameLoop2.sync_grid_bounds()
			GameLoop2.loop_changed.emit()))
	_body.add_child(_row_button("Unlock every Fracture for this player", "",
		func() -> void:
			if GameState.player_id != &"":
				GameStats.player_fracture_log[String(GameState.player_id)] = \
					GameStats.player_fracture_log.get(String(GameState.player_id), {})
				GameStats.player_fracture_log[String(GameState.player_id)]["best"] = Fracture.MAX - 1
				GameStats.save_data()
			_rebuild_body()))
	_body.add_child(_row_button("Collapse now: carry the Amulet home from here", "",
		func() -> void:
			var scene = GameState.overworld_scene
			if scene != null and scene.has_method("begin_collapse_now"):
				scene.begin_collapse_now()
			_rebuild_body()))
	_body.add_child(_note(Fracture.ladder_text(Fracture.level())))

# ---------------------------------------------------------------------------
# BOARD
# ---------------------------------------------------------------------------

func _build_board_tab() -> void:
	_body.add_child(_section("Standing on the board"))
	# The current game's enemy is on the stack with everything else (§7.2), so the
	# list is simply the board.
	var bodies: Array = GameLoop2.stack.duplicate()
	if bodies.is_empty():
		_body.add_child(_note("Nothing on the board."))
	for entry in bodies:
		_body.add_child(_board_row(entry))

	_body.add_child(_section("Spawn"))
	var kinds: Array = [{"label": "Goal-enemy", "value": "enemy"},
		{"label": "Boss", "value": "boss"}]
	_body.add_child(_radio_row("Pool:", kinds, "boss" if _spawn_boss else "enemy",
		func(v: String) -> void:
			_spawn_boss = v == "boss"
			_rebuild_body()))
	var query: String = _query()
	var rows: Array = []
	for e in (Data.all_bosses() if _spawn_boss else Data.all_goal_enemies()):
		if not (e is GoalEnemyData):
			continue
		var label: String = String(e.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var enemy: GoalEnemyData = e
		rows.append({"label": label,
			"detail": "%s · %s · dmg %d" % [String(e.game_type).capitalize(),
				RunDifficulty.tier_name(e.tier_index()), e.damage],
			"press": func() -> void:
				GameLoop2.spawn_to_stack(enemy)
				_say("Spawned %s." % enemy.display_name, Color(1.0, 0.7, 0.6))
				_rebuild_body()})
	_emit_rows(rows)

# One body on the board: who it is, where it stands, and every action aimed at it.
func _board_row(entry: Dictionary) -> Control:
	var e: GoalEnemyData = entry.get("enemy")
	var inst: int = int(entry.get("instance", 0))

	var wrap := PanelContainer.new()
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.BG, 0.85), 6, 5, 1, UITheme.BORDER))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	wrap.add_child(col)

	var head := Label.new()
	var where: String = "col %d, row %d" % [int(entry.get("col", 0)),
		int(entry.get("row", 0))]
	head.text = "#%d  %s   (%s, ♥%d, ⚔%d)" % [inst, e.display_name, where,
		int(entry.get("health", e.health)), e.damage]
	head.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	col.add_child(head)
	var statuses: Array = GameLoop2.enemy_statuses(entry)
	if not statuses.is_empty():
		var names: Array = []
		for row in statuses:
			names.append("%s %d" % [(row["status"] as StatusData).display_name,
				int(row["stacks"])])
		col.add_child(_note("statuses: %s" % ", ".join(names)))

	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	col.add_child(acts)
	# Every body gets every verb. There used to be an exemption for the enemy of
	# the game in play, mirroring the board's refusal to aim at it; nothing is that
	# body any more (GameLoop2.arrivals).
	acts.add_child(_mini("Stun", func() -> void:
		GameLoop2.stun(inst)
		_rebuild_body()))
	acts.add_child(_mini("Push", func() -> void:
		GameLoop2.push(inst)
		_rebuild_body()))
	acts.add_child(_mini("Bomb", func() -> void:
		GameState.bombs += 1     # the panel pays for its own charge
		GameLoop2.bomb(inst)
		_rebuild_body()))
	acts.add_child(_mini("Defeat (drops)", func() -> void:
		GameLoop2.fulfill(inst)
		_rebuild_body()))
	acts.add_child(_mini("Remove", func() -> void:
		GameLoop2.despawn(inst)
		_rebuild_body()))
	# Hanging a status on THIS body, whatever the Grant tab's target says — the
	# common case here is "that one", and picking it by instance beats switching
	# tabs to aim at it.
	for s in Data.all_statuses():
		var status: StatusData = s
		acts.add_child(_mini("+%s" % status.display_name, func() -> void:
			GameLoop2.apply_status_to(inst, status.id, _stacks)
			_say("%s %d on #%d." % [status.display_name, _stacks, inst],
				Color(0.9, 0.8, 1.0))
			_rebuild_body()))
	return wrap

func _mini(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	b.pressed.connect(on_press)
	return b

# ---------------------------------------------------------------------------
# FLOW
# ---------------------------------------------------------------------------

func _build_flow_tab() -> void:
	_body.add_child(_section("Run state"))
	var here: GameData = Data.get_game(GameState.current_game_id)
	var amulet: GameData = Data.get_game(GameState.amulet_game_id)
	_body.add_child(_note("Standing on: %s\nAmulet: %s\nHops to amulet: %d\nBoard: %dx%d, tier %s" % [
		here.display_name if here != null else "(nowhere)",
		amulet.display_name if amulet != null else "(unrolled)",
		GameLoop2.hops_to_amulet(),
		GameLoop2.grid_cols(), GameLoop2.grid_rows(),
		RunDifficulty.tier_name(RunDifficulty.current_tier())]))

	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	_body.add_child(acts)
	acts.add_child(_mini("Heal to full", func() -> void:
		GameState.change_hp(GameState.max_hp - GameState.hp)
		_say("Healed to full.")))
	acts.add_child(_mini("Win the run", func() -> void:
		GameLoop2.clear_amulet()
		_say("Forced the win.", Color(0.7, 1.0, 0.7))
		_close()))
	acts.add_child(_mini("Lose the run", func() -> void:
		GameState.change_hp(-GameState.hp)
		_say("Forced the loss.", Color(1.0, 0.6, 0.6))
		_close()))
	acts.add_child(_mini("Clear the board", func() -> void:
		for entry in GameLoop2.stack.duplicate():
			GameLoop2.despawn(int(entry.get("instance", 0)))
		_say("Cleared the board.")))

	_body.add_child(_section("Jump to a game"))
	var scene = GameState.overworld_scene
	if scene == null or not scene.has_method("travel_to_game"):
		_body.add_child(_note("No overworld mounted — start a run first."))
		return
	var query: String = _query()
	if query == "":
		_body.add_child(_note("Type a game's name to list jump targets."))
		return
	var rows: Array = []
	for g in Data.all_games():
		if not (g is GameData) or g.id == GameState.current_game_id:
			continue
		var label: String = String(g.display_name)
		if not label.to_lower().contains(query):
			continue
		var gid: StringName = g.id
		rows.append({"label": label, "detail": String(GameLoop2.game_type_key(g)),
			"press": func() -> void:
				scene.travel_to_game(gid)
				_say("Jumped to %s." % label, Color(0.5, 0.85, 1.0))
				_close()})
	_emit_rows(rows)

# ---------------------------------------------------------------------------
# EVENTS
# ---------------------------------------------------------------------------

# The authoring tab (docs/event-sheet-authoring.md, docs/content-authoring.md "Authoring an event").
#
# Starting an event is the obvious half. The half that actually saves the time is
# the SECOND column: a new event you cannot get to give you nothing to go on — it
# might be gated on tier, or on Health, or still sitting in the bag behind five
# others. Every row carries the reason, straight from EventSystem.blockers_for,
# which is the same call the roller makes.
#
# Starting one goes through Overworld2.open_event, so a started event is wired up
# exactly as an earned one: same finished handler, same refresh and autosave, and
# `play_game` really does post the run off to a tagged game.
#
# The tab also spawns OBJECTS (docs/object-sheet-authoring.md). Objects are only
# spawned by events today, so without a button here the under-board panel — the
# whole non-event half of how a machine reaches the screen — would have nothing
# that could reach it.
func _build_events_tab() -> void:
	var scene = GameState.overworld_scene
	if scene == null or not scene.has_method("open_event"):
		_body.add_child(_note("No overworld mounted — start a run first."))
		return

	var here: StringName = GameState.current_game_id
	var game: GameData = Data.get_game(here)
	# An event is rolled on arrival now, so there is no "what is placed here" to
	# report — what there is instead is the state of the BAG, which is the thing
	# that actually decides what comes up next.
	var seen: int = GameState.events_seen.size()
	var total: int = Data.all_events2().size()
	# The reason roll_for_arrival gives back nothing: a node owes one event, once.
	var why_none: String = ""
	if GameState.event_nodes_fired.has(here):
		why_none = "\nThis game has already paid its event."
	_body.add_child(_note("Standing on: %s (%d connection%s)\nBag: %d/%d seen · last was %s%s" % [
		game.display_name if game != null else "(nowhere)",
		Plural.count(RunGraph.degree(here), "connection"),
		seen, total,
		String(GameState.last_event_id) if GameState.last_event_id != &"" else "nothing",
		why_none]))

	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	_body.add_child(acts)
	# Emptying the bag is the single most useful button on this tab while you are
	# iterating on an event's text: it puts everything back in the draw.
	acts.add_child(_mini("Empty the bag", func() -> void:
		GameState.events_seen.clear()
		GameState.events_fired.clear()
		GameState.last_event_id = &""
		_say("Every event is unseen again.")
		_rebuild_body()))
	acts.add_child(_mini("Un-spend this node", func() -> void:
		GameState.event_nodes_fired.erase(here)
		_say("This game owes an event again.")
		_rebuild_body()))

	_body.add_child(_section("Start an event here"))
	var query: String = _query()
	var rows: Array = []
	for ev in Data.all_events2():
		if not (ev is EventData2):
			continue
		var label: String = String(ev.display_name)
		if query != "" and not label.to_lower().contains(query):
			continue
		var why: PackedStringArray = EventSystem.blockers_for(ev, here)
		# Every row starts — that is what the tab is for. The blockers are printed
		# as the reason it would not turn up by itself, NOT as a refusal: an event
		# you cannot yet reach is exactly the one you need to look at.
		var detail: String = "✓ eligible here" if why.is_empty() \
			else "✗ " + ", ".join(why)
		var e: EventData2 = ev
		var nm: String = label
		rows.append({"label": "%s   (%s)" % [label, Plural.count(ev.choices.size(), "choice")],
			"detail": detail,
			"press": func() -> void:
				if scene.open_event(e):
					_say("Started %s." % nm, Color(1.0, 0.75, 0.4))
					_close()
				else:
					_say("Can't start one right now — an event is already open, "
						+ "one is queued, or the run is over.", Color(1.0, 0.6, 0.6))})
	_emit_rows(rows)

	_body.add_child(_note("Starting an event puts it in the bag, exactly as a real "
		+ "one does — empty the bag above to draw it again."))

	# --- objects ---------------------------------------------------------
	_body.add_child(_section("Put a machine here"))
	var obj_rows: Array = []
	for obj in Data.all_objects2():
		if not (obj is ObjectData):
			continue
		var oname: String = String(obj.display_name)
		if query != "" and not oname.to_lower().contains(query):
			continue
		var o: ObjectData = obj
		var state: Array = []
		if ObjectSystem.destroyed_for_run.has(obj.id):
			state.append("✗ blown up this run")
		if ObjectSystem.jammed.has(obj.id):
			state.append("jammed")
		if obj.unique:
			state.append("unique — one at a time")
		state.append("tags: %s" % ", ".join(obj.tags))
		obj_rows.append({
			"label": "%s   (%s)" % [oname, obj.rarity],
			"detail": " · ".join(PackedStringArray(state)),
			"press": func() -> void:
				if ObjectSystem.spawn(o.id).is_empty():
					_say("%s can't stand here right now." % oname, Color(1.0, 0.6, 0.6))
				else:
					_say("%s is here." % oname, Color(1.0, 0.75, 0.4))
					_close()})
	_emit_rows(obj_rows)

	var obj_acts := HBoxContainer.new()
	obj_acts.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	_body.add_child(obj_acts)
	obj_acts.add_child(_mini("Clear the machines", func() -> void:
		ObjectSystem.clear()
		_say("Nothing standing here.")
		_rebuild_body()))
	obj_acts.add_child(_mini("Un-jam / un-destroy", func() -> void:
		ObjectSystem.jammed.clear()
		ObjectSystem.destroyed_for_run.clear()
		ObjectSystem.spawned.clear()
		_say("Every machine is on the table again.")
		_rebuild_body()))
	_body.add_child(_note("A machine spawned here stands under the board, which is "
		+ "where one spawned by anything other than an event lives. The Donation "
		+ "Machine's bank holds %d gold and does NOT reset with the run."
		% ObjectSystem.bank()))

# ---------------------------------------------------------------------------
# BOT
# ---------------------------------------------------------------------------

const BOT_RUN_COUNTS := [1, 5, 10, 25, 100]
const BOT_SESSIONS_SHOWN := 8

func _build_bot_tab() -> void:
	var bot: Node = DevTools.bot()
	_body.add_child(_section("Test bot"))
	_body.add_child(_note("It plays the real game — picks, games, shops, events, " +
		"chests, camps, coming back through Continue — and files every engine or script " +
		"error, stuck screen, broken rule of the run and slow frame, with the seed and " +
		"the steps that led to it. It plays on a profile of its own (\"%s\", emptied " % bot.PROFILE_NAME +
		"first and removed afterwards), so your saves, stats and unlocks are not touched. " +
		"A run you are in is left as its last autosave has it: Continue picks it up."))
	if bot.running:
		_body.add_child(_note("Running: run %d of %d. The strip along the bottom of the " % [
			bot._run_i, bot.runs] + "screen has its own Stop."))
		_body.add_child(_mini("Stop the bot", func() -> void:
			bot.stop()
			_rebuild_body()))
		return
	var counts: Array = []
	for n in BOT_RUN_COUNTS:
		counts.append({"label": str(n), "value": str(n)})
	_body.add_child(_radio_row("Runs", counts, str(_bot_runs), func(v: String) -> void:
		_bot_runs = int(v)))
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	var seed_lbl := Label.new()
	seed_lbl.text = "Seed"
	seed_lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.78))
	seed_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seed_row.add_child(seed_lbl)
	var seed_edit := LineEdit.new()
	seed_edit.placeholder_text = "random"
	seed_edit.text = _bot_seed
	seed_edit.custom_minimum_size = Vector2(160, 0)
	seed_edit.text_changed.connect(func(t: String) -> void: _bot_seed = t.strip_edges())
	seed_row.add_child(seed_edit)
	_body.add_child(seed_row)
	_body.add_child(_note("Run i plays seed + i. To look at a finding again, play its kept save below."))
	_body.add_child(_radio_row("Speed", [{"label": "Fast", "value": "fast"},
		{"label": "Watch", "value": "watch"}], "watch" if _bot_watch else "fast",
		func(v: String) -> void: _bot_watch = v == "watch"))
	# WHO PLAYS: each run takes the next player × character and the next Fracture
	# unless one is pinned here; the style is rolled per run unless pinned.
	var players: Array = [{"label": "Each in turn", "value": ""}]
	for p in Data.all_players():
		players.append({"label": p.display_name, "value": String(p.id)})
	_body.add_child(_choice_row("Player", players, _bot_player,
		func(v: String) -> void: _bot_player = v))
	var chars: Array = Data.all_characters2()
	chars.sort_custom(func(a, b) -> bool: return String(a.id) < String(b.id))
	var char_opts: Array = [{"label": "Each in turn", "value": ""}]
	for c in chars:
		char_opts.append({"label": c.display_name, "value": String(c.id)})
	_body.add_child(_choice_row("Character", char_opts, _bot_character,
		func(v: String) -> void: _bot_character = v))
	var fractures: Array = [{"label": "Each in turn", "value": "-1"}]
	for f in range(Fracture.MAX + 1):
		fractures.append({"label": str(f), "value": str(f)})
	_body.add_child(_choice_row("Fracture", fractures, str(_bot_fracture),
		func(v: String) -> void: _bot_fracture = int(v)))
	_body.add_child(_choice_row("Style", [{"label": "Half and half", "value": ""},
		{"label": "Use everything", "value": "everything"},
		{"label": "Sensible", "value": "sensible"}], _bot_style,
		func(v: String) -> void: _bot_style = v))
	_body.add_child(_note("Use everything: every verb, bomb, piece of loot, item and " +
		"buy it may. Sensible: heals when low, buys with its own gold, bombs bosses only."))
	var start := Button.new()
	start.text = "Start the bot"
	start.pressed.connect(func() -> void:
		_close()
		DevTools.start_bot({"runs": _bot_runs, "seed": int(_bot_seed) if _bot_seed.is_valid_int() else 0,
			"watch": _bot_watch, "player": _bot_player, "character": _bot_character,
			"fracture": _bot_fracture, "style": _bot_style}))
	_body.add_child(start)

	var report_script = load(DevTools.BOT_REPORT_SCRIPT)
	var sessions: Array = report_script.sessions()
	_body.add_child(_section("Reports"))
	if not bot.last_summary.is_empty():
		var s: Dictionary = bot.last_summary
		_body.add_child(_note("Last session: %s, %s, %s." % [Plural.count(int(s["runs"]), "run"),
			Plural.count(int(s["games"]), "game"), s["headline"]]))
	if sessions.is_empty():
		_body.add_child(_note("None yet. Each session writes report.md (findings, most " +
			"serious first, each with its seed and the steps before it), findings.json " +
			"and actions.log into a folder of its own."))
	for d in sessions.slice(0, BOT_SESSIONS_SHOWN):
		var path: String = String(d)
		_body.add_child(_row_button(path.trim_suffix("/").get_file(), report_script.headline_of(path),
			func() -> void: OS.shell_open(ProjectSettings.globalize_path(path + "report.md"))))
	_body.add_child(_mini("Open the reports folder", func() -> void:
		DirAccess.make_dir_recursive_absolute(report_script.ROOT)
		OS.shell_open(ProjectSettings.globalize_path(report_script.ROOT))))
	# The run as it was last saved before each serious finding, from the latest
	# sessions that kept any: loaded as the current run, the way Continue loads one.
	var shown: int = 0
	for d in sessions.slice(0, 3):
		var saves: Array = report_script.saves_of(String(d))
		if saves.is_empty():
			continue
		if shown == 0:
			_body.add_child(_section("Play a finding again"))
			_body.add_child(_note("Loads the run as it was last saved before the finding, " +
				"as your current run (it replaces your own autosave once it moves)."))
		for sv in saves:
			var path: String = String(sv["path"])
			_body.add_child(_row_button("▶ %s" % sv["label"], String(d).trim_suffix("/").get_file(),
				func() -> void: _play_bot_save(path)))
			shown += 1

func _play_bot_save(path: String) -> void:
	var data: Dictionary = SaveSystem._read_path(path)
	if data.is_empty():
		_say("That save could not be read.", UITheme.DANGER)
		return
	_close()
	SaveSystem._apply_save_data(data)
	get_tree().change_scene_to_file("res://scenes/redesign2/Overworld2.tscn")
