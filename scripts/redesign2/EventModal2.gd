class_name EventModal2
extends Control

# EventModal2 — the screen an event happens on (docs/event-sheet-authoring.md).
#
# Not to be confused with `scripts/events/EventModal.gd`, which is the combat-era
# one: it rolls a d20 against charisma / dexterity / intelligence, three stats the
# games-first cut deleted. This is its replacement, and it has no dice in it at
# all. What the player spends here is Health, Max Health, a verb charge, or a
# GOAL they take on for the next few games — things the run actually has.
#
# The modal is a small state machine over one EventData2, because an event is not
# always "pick one of three and leave":
#
#   * `Repeat: Again` keeps a choice on the table, and `{X}` in its effects
#     escalates on each press — X is how many times THAT choice has been taken,
#     so one authored row is Slay the Spire 2's whole 4/5/6 damage ladder.
#   * `Repeat: Stay` keeps the event open but takes the choice away, which is how
#     a two-stage event (Immerse, then Linger) fits in one row.
#   * `needs <Choice> <op> <n>` gates a choice on what's already been picked, so
#     the two exits of Abyssal Baths can be offered to different players.
#
# LAYOUT. Two columns whenever there is art AND prose: the picture on the left,
# the words and the buttons on the right. It started as one vertical stack and
# that was wrong for this content — a full-height event illustration plus the
# Abyssal Baths prompt plus four choices with a mechanical line each ran off the
# bottom of a 720p viewport before anything was even scrolling. Side by side, the
# art costs no vertical room at all.
#
# An event with a BLANK PROMPT stacks instead: the picture sits above the choices
# rather than beside them. Two columns exist to keep a page of prose off the
# bottom of the screen, and a wordless event (the Arcade Room, which is a room
# you walk into and a pair of buttons) has no page — side by side it is a picture
# next to two lonely buttons in a half-empty column. Stacked, the art is the
# event's only voice and sits where you read it first.
#
# UNLESS THE EVENT OPENS WITH A TABLE (`EventData2.opens_with` — the Potion Lab,
# §15). Then the body is the real drop screen embedded in this column: the pieces
# on the bench, the player's own 3x3 and its bin, the same drag as every other
# payout, with the event's `Leave` under it. A wordless event with a table is not
# a picture and two buttons after all, so the art goes back beside it — stacked,
# it would spend 190px of the height the 3x3 needs to stand up in one piece.
#
# The panel SIZES ITSELF TO ITS CONTENT (see _fit) and only starts scrolling once
# that would overflow the window. So a two-option event is a small card and a
# nine-option one is a full-height panel with a scrolling column beside the art,
# and neither is padded out to the other's shape.
#
# Everything mechanical routes through EventSystem; this file is the view.

# Emitted once when the event closes, with a play_game request or {}.
signal finished(play_request: Dictionary)

# The panel wants to be big — it is carrying an illustration and a page of prose
# — but never bigger than the window it opens in.
const PANEL_MAX := Vector2(880, 640)
# Kept off the window's sides. Its height is not a margin off the WINDOW any more
# but off the room under the run's header (_panel_size), which is the only room a
# modal has; the y here is unused.
const VIEW_MARGIN := Vector2(64, 64)
const ART_COLUMN := 280.0
# Below this the art column is dropped and the modal goes back to one column:
# on a narrow window the words matter more than the picture.
const TWO_COLUMN_MIN_WIDTH := 720.0
# Stacked art is bounded by HEIGHT, not width: it is spending the same vertical
# room the choices want, where the side column spent none. Kept well under the
# 460 the column allows so a portrait illustration cannot push the buttons off
# the bottom of a small panel.
const STACKED_ART_HEIGHT := 190.0
# How tall an embedded drop table is given inside an event (§15). The 3x3 is three
# rows of LootSlot plus its heading; below this the pack is cut off mid-grid, and
# a slot you cannot see is a slot you cannot drag a bottle into.
const LOOT_BODY_H := 400.0
# The Hide button's width, and the margin the title keeps either side of it.
const HIDE_W := 84.0

var _event: EventData2 = null
var _layer: CanvasLayer = null
var _done: bool = false
# choice id -> times taken in THIS run of the event. The X of every {expr} hole,
# and what the `needs <Choice>` gates read.
var _picks: Dictionary = {}
# The prose from the last choice taken, shown above the remaining options so a
# repeated dip reads as a sequence rather than a flicker.
var _last_result: String = ""
var _last_text: String = ""
var _play_request: Dictionary = {}

var _panel: PanelContainer = null
var _prose_box: VBoxContainer = null
var _choice_box: VBoxContainer = null
# The right column and the scroll region around it. The panel SIZES ITSELF TO
# THIS: a two-choice event should be a small card, not a half-empty 640px slab,
# and only an event with more to say than fits should start scrolling. See _fit.
var _right: VBoxContainer = null
var _scroll: ScrollContainer = null
# The row the art column and the scroll region share: everything in the panel
# that is NOT it is the chrome _fit_now measures.
var _body: HBoxContainer = null
# THE BUTTONS, PINNED UNDER THE SCROLL when the column cannot be fitted any other
# way (_pin_choices): the rule above them and the row they move to.
var _choice_rule: Control = null
var _footer: VBoxContainer = null
# HIDDEN state. An event fires the moment a game is beaten, which is also when
# the board is playing its resolve back and when a chest is being offered — three
# things arriving on one screen, two of them covering the third. So the event can
# be put away: the panel goes, a small chip stays in the corner, and the player
# brings it back when they have finished watching the board and taking the drop.
# Nothing about the event resolves while it is hidden; it is only out of the way.
var _hidden: bool = false
var _objects_box: HFlowContainer = null
# The table an event OPENS with (`EventData2.opens_with`, §15) — the Potion Lab's
# three bottles, drawn as the real drop screen embedded in the event's body. Its
# own answer is the drag; the event's `Leave` is what walks out on the rest.
var _loot_box: VBoxContainer = null
var _loot_section: LootDropModal = null
# The node the modal was opened over — the overworld. The embedded table's use
# modal and info card mount there rather than on this panel, the same way the
# post-combat screen hands its page down.
var _host: Node = null
# The machines that were already standing at this game when the event opened.
# Everything spawned after it is the event's own, and goes when the event does.
var _objects_before: Array = []
# The instances the object row is currently showing, so a rebuild happens when
# the set changes rather than when the count does.
var _objects_drawn: Array = []
var _chip: Button = null
# The epilogue's one button. Held because its label is live: it counts what is
# still on the event's loot table, which the player can be moving while it is up.
var _exit_button: Button = null
var _backdrop_nodes: Array = []
# THE DEAL ROOMS (DealRooms): the picture is the DOOR until you walk in, and then
# the statue that stands in the room — so the node is held to be repainted. And
# the room's items, laid out under the prose the way the Arcade's cabinets are.
var _art_rect: TextureRect = null
var _deal_box: HFlowContainer = null
# A CHOICE THAT ASKS "WHICH" is under way (_begin_pick): the Ominous Forge's
# Upgrade 1 Loot is answered in the pack, the Old Beggar's Offer Gold on the board,
# and both are under this panel. So the event steps aside — no resume chip, since
# the pick's own banner is what is on screen — and comes back when the pick is
# answered or backed out of. Nothing else on the event can be pressed meanwhile.
var _picking: bool = false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


# `game_id` is the node the event was rolled for. Opening spends it, so that game
# pays no second event this run — passed in rather than read off GameState so the
# dev panel can raise an event without spending the node the run happens to be
# standing on.
static func open(host: Node, event: EventData2, game_id: StringName = &"") -> EventModal2:
	var modal := EventModal2.new()
	if event != null:
		GameStats.mark_seen("event", event.id)
	modal._start(host, event, game_id)
	return modal


func _start(host: Node, event: EventData2, game_id: StringName = &"") -> void:
	_event = event
	_host = host
	_layer = CanvasLayer.new()
	_layer.layer = UITheme.Layer.EVENT
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(_layer)
	_layer.add_child(self)
	if _event == null:
		_close()
		return
	# What was already standing here before this event opened. Everything that
	# appears from now on belongs to the event, and leaves with it (_close).
	_objects_before = ObjectSystem.live.duplicate()
	# A machine can destroy itself mid-event — the Blood Donation Machine bursts,
	# and bombing one is a button on it — and when it does its card has to go with
	# it. The cards repaint themselves off this signal; nothing was watching it for
	# the SET changing, so a blown-up machine stayed on screen until the next
	# choice was pressed.
	if not ObjectSystem.objects_changed.is_connected(_on_objects_changed):
		ObjectSystem.objects_changed.connect(_on_objects_changed)
	EventSystem.mark_fired(_event, game_id)
	# A deal room opened by anything but its door (the dev panel, a test) still
	# needs a room to stand in.
	if DealRooms.is_deal_event(_event):
		DealRooms.ensure_room(_event.id)
	# Roll whatever this event's content depends on the RUN for — the Relic
	# Trader's three offers are built from the player's own pack. Once, here,
	# rather than per repaint, so a button cannot rename itself under the cursor.
	EventSystem.begin_event(_event)
	GameLog.add("Event: %s" % _event.display_name, UITheme.ACCENT)
	_build()


# The most room the panel may take: what is left of the window UNDER THE RUN'S
# HEADER (ModalScaffold.free_rect), less a gap at either end. It used to be the
# whole window less 64, and the header takes 63 of a 720p window — so an event
# carrying a table (A Note For Yourself, after Take and Give) stood 654px tall in
# the 657 under the header, touching the header at the top and the window's
# bottom edge at the other end (the test bot's screen, 10 Dec 2026).
func _panel_size() -> Vector2:
	var free: Vector2 = ModalScaffold.free_rect(self).size
	return Vector2(
		minf(PANEL_MAX.x, maxf(420.0, free.x - VIEW_MARGIN.x)),
		minf(PANEL_MAX.y, maxf(360.0, free.y - 2.0 * UITheme.GAP)))


func _build() -> void:
	# No click-outside-to-close. An event is a decision with a price on both
	# sides, and a stray click is not an answer to it.
	#
	# The panel is given a WIDTH and no height: a PanelContainer sizes to its
	# content, and _fit then caps that against the viewport. A fixed height would
	# make every event as tall as the tallest one.
	_panel = ModalScaffold.build_panel(self, UITheme.ACCENT, Callable(),
		Vector2(_panel_size().x, 0))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	# The scaffold's dim + click-blocker are the two children it added before the
	# panel. Hiding has to take them with it, or an invisible modal keeps eating
	# every click meant for the board underneath.
	for child in get_children():
		if child != _panel:
			_backdrop_nodes.append(child)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	_panel.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	margin.add_child(root)
	root.add_child(_header())

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", UITheme.GAP_SECTION)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	_body = body

	var art: Texture2D = _art()
	# Decided once, from the PROMPT, and never revisited: a result printed later
	# must not make the picture jump out of the stack and into a side column
	# mid-event. A wordless event that goes on to say something keeps the layout
	# it opened in.
	# An event with no prose and no table is a picture and two buttons, and the
	# picture goes above them. An event that opens with a TABLE has a body after
	# all — the table is the body — so the art stands beside it in the column,
	# exactly as it does beside prose. Stacking it there would spend 190px of the
	# height the 3x3 needs to stand up in one piece.
	var stacked: bool = _event.prompt == "" and _event.opens_with.is_empty()
	if art != null and not stacked and _panel_size().x >= TWO_COLUMN_MIN_WIDTH:
		body.add_child(_art_column(art))

	# ONE scroll region around the words and the buttons together. Two separate
	# ones (prose scrolls, choices scroll) split the height evenly whatever the
	# content was, which left a short prompt floating in a tall empty box. Sharing
	# one region means a long prompt and a long list of options compete for the
	# same space honestly, and a short event simply takes less of it.
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_scroll)

	_right = VBoxContainer.new()
	_right.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_right)
	# FITTED AGAIN WHENEVER THE COLUMN'S HEIGHT MOVES, not only when the table says
	# it changed. Prose rewraps when the panel's width settles, and a table that
	# went compact (LootDropModal.shrink_body) rebuilds without a word — either one
	# left the column taller than the fit it was given, with the way out half under
	# the fold. _fit lands once a frame however often this fires, and it settles: a
	# fit only ever shrinks the table toward its floor.
	_right.minimum_size_changed.connect(_fit)

	# Inside the scroll region rather than above it, so the art is part of what
	# _fit measures and what gives way when the panel runs out of window. Outside
	# it, a 190px banner would be added to an already-capped column and push the
	# panel past the viewport.
	if art != null and stacked:
		_right.add_child(_art_banner(art))

	_prose_box = VBoxContainer.new()
	_prose_box.add_theme_constant_override("separation", UITheme.GAP)
	_prose_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_child(_prose_box)
	# Machines the event put in front of you (docs/object-sheet-authoring.md),
	# BETWEEN the prose and the buttons. The Arcade Room is a room you are
	# standing in and the cabinets are in it with you, so they are laid out inside
	# the event rather than under the board — and the event's own `Leave`, below
	# them, is what takes you out of the room and the machines with it.
	_objects_box = HFlowContainer.new()
	_objects_box.add_theme_constant_override("h_separation", UITheme.GAP)
	_objects_box.add_theme_constant_override("v_separation", UITheme.GAP)
	_objects_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_objects_drawn = []
	_right.add_child(_objects_box)
	# A deal room's items, in the same place in the column as the machines.
	_deal_box = HFlowContainer.new()
	_deal_box.add_theme_constant_override("h_separation", UITheme.GAP)
	_deal_box.add_theme_constant_override("v_separation", UITheme.GAP)
	_deal_box.alignment = FlowContainer.ALIGNMENT_CENTER
	_deal_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_child(_deal_box)
	# The table the event opened with, under the machines and above the buttons —
	# the same place in the column, for the same reason: it is a thing standing in
	# the room with you, and the choices below it are what you do about the room.
	_loot_box = VBoxContainer.new()
	_loot_box.add_theme_constant_override("separation", UITheme.GAP)
	_loot_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_child(_loot_box)
	_mount_opening_loot()
	_choice_rule = _rule()
	_right.add_child(_choice_rule)
	_choice_box = VBoxContainer.new()
	_choice_box.add_theme_constant_override("separation", UITheme.GAP)
	_choice_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_child(_choice_box)
	# Empty and hidden until _pin_choices needs it, so it costs the panel nothing.
	_footer = VBoxContainer.new()
	_footer.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	_footer.visible = false
	root.add_child(_footer)

	_render()


func _header() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_NONE)
	var title := Label.new()
	title.text = "✦  %s" % _event.display_name
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UITheme.FONT_TITLE_LG)
	title.add_theme_color_override("font_color", UITheme.ACCENT)
	# Put-it-away, top right of the panel. Not a close: a closed event is resolved
	# and gone, and this one has not been answered yet.
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	bar.alignment = BoxContainer.ALIGNMENT_END
	bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hide_btn := Button.new()
	hide_btn.text = "⌄  Hide"
	hide_btn.tooltip_text = "Put the event away and come back to it — nothing is decided."
	hide_btn.custom_minimum_size = Vector2(HIDE_W, 26)
	hide_btn.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	hide_btn.pressed.connect(_hide_event)
	bar.add_child(hide_btn)

	col.add_child(title)
	if _event.source_game != "":
		var from := Label.new()
		from.text = "From: %s" % _event.source_game
		from.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		from.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		from.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
		col.add_child(from)
	# THE BUTTON SITS ON THE TITLE'S LINE, not on a line of its own above it. That
	# row was ~45px of nothing but a button at its right end, on a panel whose
	# height is what an event carrying a table runs out of first. The title keeps
	# a margin as wide as the button on BOTH sides, so it stays centred on the panel
	# and can never run underneath it.
	var titles := MarginContainer.new()
	titles.add_theme_constant_override("margin_left", int(HIDE_W) + UITheme.GAP)
	titles.add_theme_constant_override("margin_right", int(HIDE_W) + UITheme.GAP)
	titles.add_child(col)
	var head := MarginContainer.new()
	head.add_child(titles)
	head.add_child(bar)
	return head


# The art column. Fixed width, height from the image's own aspect, so a portrait
# illustration and a square one both fill their column instead of one of them
# being letterboxed into the other's box.
func _art_column(tex: Texture2D) -> Control:
	var rect := TextureRect.new()
	rect.texture = tex
	var aspect: float = float(tex.get_height()) / maxf(1.0, float(tex.get_width()))
	rect.custom_minimum_size = Vector2(ART_COLUMN, minf(ART_COLUMN * aspect, 460.0))
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# Top-aligned, not centred: the illustration and the first line of the prompt
	# should start on the same line. Centred, a short event left a gap above the
	# picture that read as a layout bug.
	rect.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITheme.apply_crisp(rect, tex)
	_art_rect = rect
	return rect


# The stacked banner: the same illustration, sized to a height the choices can
# live under and centred over them. Width comes from the image's own aspect and
# is capped at the panel's inner width, height recomputed from whichever bound
# bit — a wide image stays wide and short instead of being letterboxed into a
# 190px-tall box it never fills.
func _art_banner(tex: Texture2D) -> Control:
	var rect := TextureRect.new()
	rect.texture = tex
	var aspect: float = float(tex.get_width()) / maxf(1.0, float(tex.get_height()))
	var height: float = STACKED_ART_HEIGHT
	var width: float = minf(height * aspect, _panel_size().x - 56.0)
	rect.custom_minimum_size = Vector2(width, minf(height, width / maxf(0.01, aspect)))
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rect.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITheme.apply_crisp(rect, tex)
	_art_rect = rect
	return rect


func _render() -> void:
	for child in _prose_box.get_children():
		child.queue_free()
	for child in _choice_box.get_children():
		child.queue_free()
	_render_objects()
	_render_deals()

	# The prompt stays up the whole event; on a repeat the last outcome sits
	# under it, so "you surface changed" reads as the thing that just happened
	# rather than replacing the room you are standing in. Skipped when the sheet
	# left it blank — an empty Label still claims a line of height, which read as
	# a stray gap over the choices.
	if _event.prompt != "":
		_prose_box.add_child(_prose(_event.prompt, UITheme.TEXT, 14))
	if _last_result != "":
		# The rule separates the outcome from the prompt above it. With no prompt
		# there is nothing above it to separate, and a line across the top of an
		# empty box is just a line.
		if _prose_box.get_child_count() > 0:
			_prose_box.add_child(_rule())
		_prose_box.add_child(_prose(_last_result, UITheme.TEXT_DIM, 13))
	# A deal room's "Walk in" is what the statue replacing the door already says.
	if _last_text != "" and not DealRooms.is_deal_event(_event):
		_prose_box.add_child(_did_line(_last_text, 12))

	var offered: int = 0
	for i in range(_event.choices.size()):
		var choice: Dictionary = _event.choices[i]
		if not EventSystem.choice_available(choice, _picks):
			# …unless it wants a relic you do not carry: then it stays, LOCKED
			# (EventSystem.choice_locked) — "Requires: Golden Idol".
			var locked: String = EventSystem.choice_locked(choice, _picks)
			if locked != "":
				_choice_box.add_child(_locked_button(choice, locked))
			continue
		_choice_box.add_child(_choice_button(i, choice))
		offered += 1

	if offered == 0:
		# Every remaining choice is gated or spent. Rather than trap the player in
		# a modal with no answer, offer the way out — an event that can't be left
		# is a bug the generator warns about, but the screen should not hang on it.
		var out := Button.new()
		out.text = "Leave"
		out.custom_minimum_size = Vector2(0, 40)
		out.pressed.connect(_close)
		_choice_box.add_child(out)

	# The content just changed shape, so the panel has to be re-measured. Deferred
	# because the labels have not wrapped yet this frame and a Label that has not
	# wrapped reports the wrong height.
	_fit.call_deferred()


# A machine appeared or went. The cards look after their own state off the same
# signal, so this only has to notice the SET changing.
func _on_objects_changed() -> void:
	if _done or not is_inside_tree():
		return
	_render_objects()


# THE MACHINES THIS EVENT SPAWNED, and only those — `live` minus whatever was
# already standing at the game when the modal opened.
#
# This used to draw `ObjectSystem.live` outright, and the filter existed only on
# the way OUT (`clear_spawned_since`). That was correct for as long as an event was
# the one thing that could put a machine in front of you: `_objects_before` was
# always empty, so "everything live" and "everything this event spawned" were the
# same list. The Temperance card makes them different — a Blood Donation Machine
# spawned during a game is still standing when the game's event opens — and the
# room then drew a cabinet nobody put in it. Whispering Hollow is a hollow of dead
# trees; it does not come with two blood machines in it.
#
# The exclusion is by REFERENCE (is_same), the same test `clear_spawned_since`
# uses and for the same reason: two untouched copies of one cabinet are equal
# dictionaries and are still two cabinets.
func _event_objects() -> Array:
	if _objects_before.is_empty():
		return ObjectSystem.live
	var out: Array = []
	for inst in ObjectSystem.live:
		var was_here: bool = false
		for old in _objects_before:
			if is_same(old, inst):
				was_here = true
				break
		if not was_here:
			out.append(inst)
	return out


# Draw them. Rebuilt only when the SET changed — each card repaints itself off
# objects_changed, and tearing them down every render would throw away the one the
# player is mid-click on.
#
# The set is compared by the INSTANCES drawn, not by how many cards are up: a
# machine that bursts in the same beat another spawns leaves the count untouched
# and the room completely different.
func _render_objects() -> void:
	if _objects_box == null:
		return
	var mine: Array = _event_objects()
	if _same_objects(_objects_drawn, mine):
		return
	_objects_drawn = mine.duplicate()
	for child in _objects_box.get_children():
		# A MACHINE THAT JUST BURST STAYS UNTIL IT HAS FINISHED BREAKING (the owner,
		# 11 Nov 2026) — its card shows it go, then says `broke`.
		if child is ObjectCard and (child as ObjectCard).is_gone() and is_inside_tree():
			var gone: ObjectCard = child
			if not gone.broke.is_connected(_on_card_broke):
				gone.broke.connect(_on_card_broke.bind(gone))
			continue
		_objects_box.remove_child(child)
		child.queue_free()
	for inst in _objects_drawn:
		_objects_box.add_child(ObjectCard.make(inst))
	_fit.call_deferred()


func _on_card_broke(card: ObjectCard) -> void:
	if is_instance_valid(card):
		if card.get_parent() != null:
			card.get_parent().remove_child(card)
		card.queue_free()
	_fit.call_deferred()


# --- the deal room (DealRooms) ---------------------------------------------

# The room's items, once you are inside: one card each, with its price and a Take.
# Rebuilt on every render — a room holds four at most, and taking one changes what
# every other card says (an Angel's vanish; a Devil's price can drop to "all you
# have" once the Max Health is down).
func _render_deals() -> void:
	if _deal_box == null:
		return
	for child in _deal_box.get_children():
		child.queue_free()
	if not DealRooms.is_deal_event(_event) or not DealRooms.is_entered():
		return
	if _art_rect != null and is_instance_valid(_art_rect):
		var statue: Texture2D = DealRooms.statue_art(_event.id)
		if statue != null and _art_rect.texture != statue:
			_art_rect.texture = statue
			UITheme.apply_crisp(_art_rect, statue)
			# SHORTER INSIDE: the items need the height the door had to itself, and
			# at the door's size the room's Leave went below the fold of a 720p
			# window. Only the stacked banner — a side column costs no height.
			if _art_rect.get_parent() == _right:
				var aspect: float = float(statue.get_width()) / maxf(1.0, float(statue.get_height()))
				_art_rect.custom_minimum_size = Vector2(ROOM_ART_HEIGHT * aspect, ROOM_ART_HEIGHT)
	var list: Array = DealRooms.items()
	if list.is_empty():
		var empty := _prose("The room is bare.", UITheme.TEXT_DIM, 13)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_deal_box.add_child(empty)
		return
	for i in range(list.size()):
		_deal_box.add_child(_deal_card(i))


const DEAL_CARD_W := 150.0
const ROOM_ART_HEIGHT := 110.0

func _deal_card(i: int) -> Control:
	var item: ItemData = DealRooms.item_at(i)
	var kind: StringName = DealRooms.room_kind()
	var tint: Color = DealRooms.ANGEL_COLOR if kind == DealRooms.ANGEL else DealRooms.DEVIL_COLOR
	var gone: bool = DealRooms.is_gone(i)
	var panel := PanelContainer.new()
	panel.name = "Deal%d" % i
	panel.custom_minimum_size = Vector2(DEAL_CARD_W, 0)
	panel.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.BG, 6, 8, 1, tint if not gone else UITheme.BORDER))
	panel.modulate = Color(1, 1, 1, 0.45) if gone else Color.WHITE
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	panel.add_child(col)
	if item == null:
		return panel
	panel.tooltip_text = "%s\n%s" % [item.display_name, item.description]
	if item.image != null:
		var pic := TextureRect.new()
		pic.texture = item.image
		pic.custom_minimum_size = Vector2(0, 56)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UITheme.apply_crisp(pic, item.image)
		col.add_child(pic)
	var name_lbl := Label.new()
	name_lbl.text = item.display_name
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	name_lbl.add_theme_color_override("font_color", UITheme.rarity_color(int(item.rarity)))
	col.add_child(name_lbl)
	var desc := Label.new()
	desc.text = item.description
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	desc.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	col.add_child(desc)
	var deadly: bool = not gone and DealRooms.is_deadly(i)
	var cost := Label.new()
	cost.text = ("Taken" if DealRooms.is_taken(i) else "Gone") if gone else DealRooms.cost_text(i)
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	cost.add_theme_color_override("font_color", UITheme.DANGER if deadly else tint)
	col.add_child(cost)
	var btn := Button.new()
	btn.name = "Take"
	btn.text = "Take"
	btn.disabled = not DealRooms.can_take(i)
	btn.custom_minimum_size = Vector2(0, 30)
	btn.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	if deadly:
		btn.add_theme_stylebox_override("normal", UITheme.lethal_box())
		btn.add_theme_stylebox_override("hover", UITheme.lethal_box(true))
		btn.add_theme_color_override("font_color", UITheme.DANGER)
	btn.pressed.connect(func(): _confirm_then_take_deal(i))
	col.add_child(btn)
	if deadly:
		var warn := Label.new()
		warn.text = "☠  This will kill you."
		warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warn.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		warn.add_theme_color_override("font_color", UITheme.DANGER)
		col.add_child(warn)
	return panel


# Public so a test can take a deal without a click.
func take_deal(i: int) -> void:
	if _done or not DealRooms.can_take(i):
		return
	DealRooms.take(i)
	_render()


# A deal that would end the run asks first, like every other red button.
func _confirm_then_take_deal(i: int) -> void:
	if _done or not DealRooms.can_take(i):
		return
	if DealRooms.is_deadly(i) and is_inside_tree():
		var item: ItemData = DealRooms.item_at(i)
		var layer := CanvasLayer.new()
		layer.layer = EventSystem.CONFIRM_LAYER
		layer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(layer)
		var body: String = "%s costs %s, and you have no Shield to live on after it. Taking it ends the run." % [
			item.display_name if item != null else "This", DealRooms.cost_text(i).trim_prefix("-")]
		var panel := ConfirmPanel.ask(layer, "Are you sure?", body, "Do it anyway",
			func(): take_deal(i))
		panel.tree_exited.connect(func():
			if is_instance_valid(layer):
				layer.queue_free())
		return
	take_deal(i)


# The event's own drop table (`EventData2.opens_with`, §15). The REAL one —
# `LootDropModal.embed`, the same section the post-combat screen carries — so the
# pieces, the player's live 3x3, the drag between them, the bin and "use it where
# you stand" all behave here exactly as they do everywhere else. Nothing about a
# potion had to be re-taught to this file.
#
# The pieces are EventSystem's, rolled when the event opened, so a repaint cannot
# deal a different three.
func _mount_opening_loot() -> void:
	_mount_loot(EventSystem.opening_loot())


# LOOT AN EVENT PAYS GOES ON THE EVENT, not on a screen over it. A choice that
# grants loot (`gain_potion 3` — the Woman in Blue's shelf) used to fire
# GameState.offer_loot, which the page answered by queueing its own drop modal;
# the player then bought three potions and was handed a second window on top of
# the shop they were standing in. The bottles belong where the decision was made,
# so the page hands them here instead (Overworld2._on_loot_offered) and they land
# on the same embedded table the Potion Lab opens with.
#
# Returns false when this modal cannot take them — it is closing, or it is put
# away, where a table nobody can see is worse than a window — and the page then
# falls back to its own queue.
func add_loot(entries: Array) -> bool:
	if _done or _hidden or entries.is_empty() or _loot_box == null:
		return false
	if _loot_section != null and is_instance_valid(_loot_section):
		_loot_section.add_offers(entries)
		_refresh_exit()
		_fit.call_deferred()
		return true
	_mount_loot(entries)
	return _loot_section != null


func _mount_loot(offer: Array) -> void:
	if _loot_box == null or _loot_section != null or offer.is_empty():
		return
	# A floor tall enough for the pack to stand up in one piece: the whole body of
	# this event is the table, where the post-combat screen's is one column of
	# three, so the section is given room rather than a scrollbar. And the take-all
	# button, which that screen does without: an event's pieces are usually an
	# order the player just placed, and collecting a purchase should not cost three
	# drags.
	_loot_section = LootDropModal.embed(_page(), self, _loot_box, offer, true,
		LOOT_BODY_H, true)
	# The table changing changes how tall the panel wants to be — a piece taken is
	# a cell gone from the offer grid — and the panel is sized to its content. It
	# also changes what the way out has to warn about.
	_loot_section.changed.connect(func():
		_refresh_exit()
		_fit.call_deferred())
	_loot_section.answered.connect(func(_taken: Array):
		_loot_section = null
		_refresh_exit()
		_fit.call_deferred())


# The screen the embedded table's own modals mount over: the overworld, not this
# panel. `_host` is what `open` was given; outside a run (the dev panel, a test
# that builds the modal on a bare node) it is whatever opened it, which is the
# same fallback LootDropModal makes for itself.
func _page() -> Node:
	return _host if _host != null and is_instance_valid(_host) else self


# Same machines, in the same order. By reference (is_same), because two untouched
# copies of one cabinet are equal dictionaries and are still two cabinets.
func _same_objects(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		if not is_same(a[i], b[i]):
			return false
	return true


# Size the panel to what is actually in it, capped at the viewport. Under the cap
# the modal is a card the size of its content; over it, the right column scrolls
# and the art stays put beside it. This is what makes a two-option event and a
# ten-option event both look deliberate.
#
# A FRAME LATER, BY A ONE-SHOT CONNECTION THIS MODAL OWNS, not an `await`. An
# awaiting _fit resumed after the modal had been closed in that frame (an event
# that ends the run) and Godot reported "class instance is gone"; a connection to
# a method of this node goes with the node. Several calls in one frame fit once.
func _fit() -> void:
	if _panel == null or not is_instance_valid(_panel) or _right == null or not is_inside_tree():
		return
	if not get_tree().process_frame.is_connected(_fit_now):
		get_tree().process_frame.connect(_fit_now, CONNECT_ONE_SHOT)

# OUT OF THE TREE BY THE TIME IT LANDS, it does nothing: there is no window to
# fit against, and asking for one is an engine error. It happened in the suite
# (5 Dec 2026, raised outside any test): a test resumed on the same process_frame
# this fit was waiting for, closed the event and ended, GUT took the test node out
# of the tree, and the fit — next in line on that one signal — ran on a modal that
# was queued for deletion but not yet gone. A player closing an event on the frame
# its fit was due is the same case.
func _fit_now() -> void:
	if _panel == null or not is_instance_valid(_panel) or not is_inside_tree() \
			or is_queued_for_deletion():
		return
	var wanted: float = _right.get_combined_minimum_size().y
	# The cap is the room less the CHROME — the header, the margins, the panel's
	# own border — MEASURED, not guessed. A constant (110) stood for it and the real
	# figure was 124, so the panel came out 14px taller than its own cap.
	var chrome: float = _panel.get_combined_minimum_size().y \
		- _body.get_combined_minimum_size().y
	var cap: float = _panel_size().y - chrome
	# THE TABLE GIVES WAY BEFORE THE BUTTONS DO. A drop table asks for enough room
	# to stand the 3x3 up in one piece (LOOT_BODY_H), and on an event that also
	# carries prose and an outcome line that is more than the window has — which
	# put "Onward   (leaving 3 behind)" below the fold of a scroll region, so the
	# way out of the event was something you had to go looking for. The table
	# scrolls perfectly well; the way out has to be on the screen.
	if wanted > cap and _loot_section != null and is_instance_valid(_loot_section):
		if _loot_section.shrink_body(wanted - cap):
			wanted = _right.get_combined_minimum_size().y
		elif _pin_choices():
			# Moved out of the column: the next fit (the column's height just
			# changed) measures the chrome with the buttons in it.
			return
	_scroll.custom_minimum_size.y = clampf(wanted, 90.0, cap)
	_panel.size = _panel.get_combined_minimum_size()
	_recentre()


# THE WAY OUT IS PINNED WHEN NOTHING ELSE GIVES. An event carrying a table first
# shrinks the table (above); at the table's floor, a long enough page of prose
# still put the last button under the fold — 8px of a 42px "Onward" on a 720p
# window. So the buttons and the rule over them move out of the scroll to sit under
# it, where they are always on screen and the prose scrolls alone. ONE scroll for
# words and buttons stays the rule everywhere else (see _build): this is only the
# case where that rule would hide the answer. Returns whether anything moved.
func _pin_choices() -> bool:
	if _footer == null or _choice_box == null or _choice_box.get_parent() != _right:
		return false
	# Leaving the tree drops focus, and the epilogue's Onward HOLDS it on purpose
	# (Enter walks on), so it is handed back once the move is done.
	var focused: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	for node: Control in [_choice_rule, _choice_box]:
		if node != null and is_instance_valid(node):
			_right.remove_child(node)
			_footer.add_child(node)
	_footer.visible = true
	if focused != null and is_instance_valid(focused) and focused.is_inside_tree():
		focused.grab_focus()
	return true


# Centre the panel by writing its OFFSETS, not its position.
#
# `position` on a centre-anchored Control is stored as an offset from
# anchor × parent_size, and this modal's parent is a Control inside a
# CanvasLayer that has not been given its size yet when _fit first runs. With a
# zero-size parent, `position = -size * 0.5` writes offsets measured from the
# top-left corner, and the panel renders half off the screen — which is exactly
# what it did. Offsets are absolute, so they land the same however the parent is
# sized at the time.
func _recentre() -> void:
	var half: Vector2 = _panel.size * 0.5
	_panel.anchor_left = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -half.x
	_panel.offset_top = -half.y
	_panel.offset_right = half.x
	_panel.offset_bottom = half.y


# One choice: its label, and under it the mechanical line resolved for THIS
# press. The escalation is a pure function of how often the choice has been
# taken, so the button can say "-5 Health" instead of making the player work out
# what {4+X} means. Slay the Spire 2 has to warn you the baths will kill you;
# here the button just says the number.
func _choice_button(index: int, choice: Dictionary) -> Control:
	var taken: int = int(_picks.get(choice.get("id", ""), 0))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_NONE)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var btn := Button.new()
	# The label goes through the same name holes the prose does, so a sheet can
	# write `Trade <give>` as a button as readily as it writes it as a result.
	btn.text = EventSystem.fill_name_holes(String(choice.get("text", "…")), choice)
	btn.custom_minimum_size = Vector2(0, 36)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
	# A press that would end the run wears the warning ITSELF, not only the line
	# under it. An event can kill you — Scrap Ooze's reach on your last point of
	# Health, Abyssal Baths' last dip — and the red text alone sat under a button
	# that looked exactly like the safe one above it.
	if EventSystem.is_deadly(choice, taken):
		btn.add_theme_stylebox_override("normal", UITheme.lethal_box())
		btn.add_theme_stylebox_override("hover", UITheme.lethal_box(true))
		btn.add_theme_color_override("font_color", UITheme.DANGER)
		btn.add_theme_color_override("font_hover_color", UITheme.TEXT)
	else:
		btn.add_theme_stylebox_override("normal",
			UITheme.flat(UITheme.BG, 6, 6, 1, UITheme.BORDER))
		btn.add_theme_stylebox_override("hover",
			UITheme.flat(UITheme.PANEL_HI, 6, 6, 2, UITheme.ACCENT))
	# A RED BUTTON ASKS AGAIN. The press goes through `_confirm_then_take` rather
	# than straight to `_take`, so a click on the one option that can end the run
	# gets a "Are you sure?" in front of it. `take()` — the public entry the tests
	# and any scripted press use — still goes directly: the catch is for a mouse,
	# not for the loop.
	btn.pressed.connect(func(): _confirm_then_take(index))
	col.add_child(btn)

	var line: String = EventSystem.describe_choice(choice, taken)
	if line != "":
		var lbl := Label.new()
		lbl.text = line
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		# Reddens as the press gets closer to lethal — Abyssal Baths' Linger
		# climbs until it can kill, and the number on the button should look like
		# what it is before the prose gets round to saying so.
		lbl.add_theme_color_override("font_color",
			EventSystem.danger_color(choice, taken))
		col.add_child(lbl)

	var warning: String = EventSystem.lethal_warning(choice, taken)
	if warning != "":
		var warn := Label.new()
		warn.text = warning
		warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		warn.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		warn.add_theme_color_override("font_color", UITheme.DANGER)
		col.add_child(warn)
	return col


# A choice that wants a relic you do not carry: its label, disabled, and under it
# what it requires. Not counted as an offer, so an event whose every other button
# is spent still gets its way out.
func _locked_button(choice: Dictionary, why: String) -> Control:
	var col := VBoxContainer.new()
	col.name = "Locked"
	col.add_theme_constant_override("separation", UITheme.GAP_NONE)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var btn := Button.new()
	btn.text = EventSystem.fill_name_holes(String(choice.get("text", "…")), choice)
	btn.disabled = true
	btn.custom_minimum_size = Vector2(0, 36)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
	btn.add_theme_stylebox_override("disabled",
		UITheme.flat(UITheme.BG, 6, 6, 1, UITheme.BORDER))
	btn.add_theme_color_override("font_disabled_color", UITheme.TEXT_DIM)
	col.add_child(btn)
	var lbl := Label.new()
	lbl.text = "Locked · %s" % why
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	lbl.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	col.add_child(lbl)
	return col


# Public so a test can answer without a click.
func take(index: int) -> void:
	_take(index)

# The click path: ask first when the press can kill, then take it. Hung off the
# modal's own CanvasLayer's parent — this Control — so the question goes away with
# the event if the event goes away underneath it.
func _confirm_then_take(index: int) -> void:
	if _done or index < 0 or index >= _event.choices.size():
		return
	var choice: Dictionary = _event.choices[index]
	var taken: int = int(_picks.get(String(choice.get("id", "")), 0))
	if EventSystem.confirm_deadly(self, choice, taken, func(): _take(index)):
		return
	_take(index)


func _take(index: int) -> void:
	if _done or _picking or index < 0 or index >= _event.choices.size():
		return
	var choice: Dictionary = _event.choices[index]
	if not EventSystem.choice_available(choice, _picks):
		return
	if _begin_pick(index, choice):
		return
	_resolve(index, {})


# A CHOICE THAT ASKS "WHICH", answered by a click where the things are rather than
# in this panel: the Ominous Forge's `upgrade_loot` picks a piece in the PACK
# (Overworld2.begin_owned_pick), the Old Beggar's `remove_enemy` a body on the
# BOARD (begin_board_pick). The event steps aside while it is answered. False when
# there is no pick to make here — no page that can run one (a test, the panel
# opened bare) — and the choice then resolves at once, its handler rolling instead.
# Backing out of the pick is backing out of the press: the event comes back with
# the choice unspent and nothing paid.
const PICKS := {
	"upgrade_loot": {"opener": "begin_owned_pick", "answer": "upgrade_chosen",
		"cfg": {"verb": "upgrade"}},
	"remove_enemy": {"opener": "begin_board_pick", "answer": "remove_chosen",
		"cfg": {"verb": "remove", "noun": "enemy", "nouns": "enemies",
			"where": "on the board"}},
	# A Note For Yourself: the card to leave for the next run, in the pack.
	"note_for_yourself": {"opener": "begin_owned_pick", "answer": "note_chosen",
		"cfg": {"verb": "store", "noun": "card", "nouns": "cards"}},
}

# What each pick lights up.
static func _pick_candidates(kind: String) -> Array:
	match kind:
		"upgrade_loot": return LootUpgrade.upgradeable()
		"note_for_yourself": return EffectSystem.note_candidates()
		_: return GameLoop2.non_boss_instances()

func _begin_pick(index: int, choice: Dictionary) -> bool:
	var kind: String = ""
	var count: int = 0
	for eff in choice.get("effects", []):
		var type: String = String((eff as Dictionary).get("type", "")) if eff is Dictionary else ""
		if PICKS.has(type) and String(eff.get("mode", "pick")) == "pick":
			kind = type
			count += maxi(1, int(eff.get("value", 1)))
	if kind == "":
		return false
	var spec: Dictionary = PICKS[kind]
	if _host == null or not _host.has_method(String(spec["opener"])):
		return false
	var candidates: Array = _pick_candidates(kind)
	if candidates.is_empty():
		return false
	var cfg: Dictionary = (spec["cfg"] as Dictionary).duplicate()
	cfg["candidates"] = candidates
	cfg["count"] = count
	cfg["exact"] = true
	cfg["on_cancel"] = func(): _step_aside(false)
	_step_aside(true)
	var began: bool = _host.call(String(spec["opener"]), cfg, func(chosen: Array):
		_step_aside(false)
		_resolve(index, {String(spec["answer"]): chosen}))
	if not began:
		_step_aside(false)
	return began


# The WHOLE layer goes, not just the panel: the board treats a visible layer over
# it as covering it (Overworld2._covering_layers) and would hide the event behind a
# peek bar of its own.
func _step_aside(away: bool) -> void:
	if _done or _picking == away:
		return
	_picking = away
	if _layer != null and is_instance_valid(_layer):
		_layer.visible = not away


# Public so a test can answer the pick without a click.
func is_picking() -> bool:
	return _picking


func _resolve(index: int, ctx: Dictionary) -> void:
	if _done:
		return
	var choice: Dictionary = _event.choices[index]
	var cid: String = String(choice.get("id", ""))
	var taken: int = int(_picks.get(cid, 0))

	var out: Dictionary = EventSystem.resolve_choice(_event, choice, taken, ctx)
	_picks[cid] = taken + 1
	_last_result = String(out.get("result", ""))
	_last_text = String(out.get("text", ""))
	if _last_text != "":
		GameLog.add("%s — %s: %s" % [_event.display_name, choice.get("text", ""), _last_text],
			UITheme.ACCENT)

	var play: Dictionary = out.get("play", {})
	if not play.is_empty():
		_play_request = play

	if bool(out.get("close", true)) or not _play_request.is_empty():
		# The result of the LAST choice would otherwise never be read, since the
		# modal closes on it. Show it on its own with a dismiss button — unless
		# there is nothing to read.
		#
		# WALKING OUT IS THE CASE. The Arcade Room's `Leave` costs nothing and pays
		# nothing, so its epilogue was an all-but-blank panel with one button on
		# it — the word "Nothing", which is what the sheet writes for a no-op, and
		# an Onward. You pressed Leave and the event was still there, wanting
		# another click before it would go. An epilogue with nothing in it is not
		# a closing beat, it is a second press, so the event simply ends.
		# A CHOICE THAT PAYS LOOT never reaches this: it does something, so it gets
		# its epilogue, and the table it just put on the event is standing on that
		# screen with the way out counting it. What does reach it is a `nothing`
		# choice with a table already up — the Potion Lab's Leave — and that is
		# exactly the press that means "I am done with the bench", so it closes on
		# the one click it always has.
		if _last_result == "" and _play_request.is_empty() \
				and EventSystem.does_nothing(choice):
			_close()
			return
		_show_epilogue()
		return
	_render()


# The closing beat: the prose of the choice that ended it, and one button. Keeps
# the art and the two-column frame — the event should not visibly change shape on
# its last screen.
func _show_epilogue() -> void:
	for child in _prose_box.get_children():
		child.queue_free()
	for child in _choice_box.get_children():
		child.queue_free()

	if _last_result != "":
		_prose_box.add_child(_prose(_last_result, UITheme.TEXT, 14))
	elif _event.prompt != "":
		_prose_box.add_child(_prose(_event.prompt, UITheme.TEXT_DIM, 13))
	if _last_text != "":
		_prose_box.add_child(_did_line(_last_text, 13))

	if not _play_request.is_empty():
		var note := Label.new()
		note.text = "You head off to a %s game…" % String(_play_request.get("tag", ""))
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		note.add_theme_color_override("font_color", UITheme.ACCENT)
		_prose_box.add_child(note)
	_fit.call_deferred()

	var done := Button.new()
	done.custom_minimum_size = Vector2(0, 42)
	done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	done.add_theme_stylebox_override("normal",
		UITheme.flat(UITheme.ACCENT.lerp(UITheme.BG, 0.6), 8, 8, 2, UITheme.ACCENT))
	done.add_theme_stylebox_override("hover",
		UITheme.flat(UITheme.ACCENT.lerp(UITheme.BG, 0.42), 8, 8, 2, UITheme.ACCENT))
	done.pressed.connect(_close)
	_choice_box.add_child(done)
	_exit_button = done
	_refresh_exit()
	done.grab_focus()


# THE WAY OUT COUNTS WHAT IS STILL ON THE TABLE. The event's last button is also
# the table's way out — press it with two bottles still on the bench and they are
# left there — so it says so, exactly as the post-combat screen's does
# (`PostCombatScreen.exit_text`). A Legendary left on the ground should be a
# decision, not a side effect of pressing Onward.
#
# Live rather than drawn once: the section fires `changed` on every take, leave,
# use and bin, and a button still warning about a bottle already in the pack is
# the one number on the screen whose whole job is to be current.
func _refresh_exit() -> void:
	if _exit_button == null or not is_instance_valid(_exit_button):
		return
	var left: int = 0
	if _loot_section != null and is_instance_valid(_loot_section):
		left = _loot_section.remaining()
	_exit_button.text = "Onward" if left <= 0 \
		else "Onward   (leaving %d behind)" % left


func _did_line(text: String, size: int) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", UITheme.GOLD)
	return lbl


# Art is loaded HERE rather than exported on EventData2, and that is deliberate:
# these illustrations are 1-1.3 MB each and `Data` loads every event at startup.
# An ExtResource would resolve eagerly and decode all of them on every boot and
# every headless test run — the same trap `GameData.cover_image` already sidesteps.
func _art() -> Texture2D:
	# Inside a deal room the statue stands where the door was.
	if DealRooms.is_deal_event(_event) and DealRooms.is_entered():
		var statue: Texture2D = DealRooms.statue_art(_event.id)
		if statue != null:
			return statue
	var file: String = _event.art_file()
	if file == "":
		return null
	var path: String = "res://images2.0/events/%s.png" % file
	return load(path) if ResourceLoader.exists(path) else null


func _prose(text: String, colour: Color, size: int) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", colour)
	return lbl


func _rule() -> Control:
	var line := ColorRect.new()
	line.color = UITheme.BORDER
	line.custom_minimum_size = Vector2(0, 1)
	return line


# --- hide / show ------------------------------------------------------------

func _hide_event() -> void:
	if _done or _hidden or _picking:
		return
	_hidden = true
	_panel.visible = false
	for n in _backdrop_nodes:
		if is_instance_valid(n):
			(n as CanvasItem).visible = false
	# The chip is the whole of the hidden state: without something on screen
	# saying an event is waiting, putting it away would look like losing it.
	_chip = Button.new()
	_chip.text = "✦  %s — resume" % _event.display_name
	_chip.tooltip_text = "Bring the event back."
	# BOTTOM right. Top right is where the Menu button and the notification toasts
	# already live, and a resume chip that covers the menu trades one obstruction
	# for another. The bottom corner is empty on every phase of this screen.
	_chip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_chip.offset_left = -320
	_chip.offset_top = -58
	_chip.offset_right = -16
	_chip.offset_bottom = -16
	_chip.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	_chip.add_theme_color_override("font_color", UITheme.ACCENT)
	_chip.add_theme_stylebox_override("normal",
		UITheme.flat(UITheme.BG, 8, 8, 2, UITheme.ACCENT))
	_chip.add_theme_stylebox_override("hover",
		UITheme.flat(UITheme.PANEL_HI, 8, 8, 2, UITheme.ACCENT))
	_chip.pressed.connect(_show_event)
	add_child(_chip)
	# Stop swallowing input for the screen behind while put away.
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _show_event() -> void:
	if _done or not _hidden or _picking:
		return
	_hidden = false
	if _chip != null and is_instance_valid(_chip):
		_chip.queue_free()
	_chip = null
	_panel.visible = true
	for n in _backdrop_nodes:
		if is_instance_valid(n):
			(n as CanvasItem).visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_fit.call_deferred()


# Public so a test can drive the toggle without a click.
func hide_event() -> void:
	_hide_event()


func show_event() -> void:
	_show_event()


func is_hidden() -> bool:
	return _hidden


func _close() -> void:
	if _done:
		return
	_done = true
	_end_objects()
	finished.emit(_play_request)
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	else:
		queue_free()


# The room closes and what was in it goes. See ObjectSystem.clear_spawned_since:
# machines the event spawned are the event's, and leaving the Arcade Room is
# leaving the arcade — the cabinets do not follow you out to the board.
func _end_objects() -> void:
	# A deal room closes with its event — and walking away from the first devil
	# door without going in is remembered (DealRooms.close_room).
	if DealRooms.is_deal_event(_event):
		DealRooms.close_room()
	if ObjectSystem.objects_changed.is_connected(_on_objects_changed):
		ObjectSystem.objects_changed.disconnect(_on_objects_changed)
	ObjectSystem.clear_spawned_since(_objects_before)


# Take the event off the screen WITHOUT answering it. `finished` is the chain
# that runs when an event is over — refresh, autosave, open the shop the node
# owes, start the game a `play_game` sent you to — and none of that should
# happen when what ended the event was the run ending under it. The player died
# on a press in here; there is no shop to walk into afterwards and no save to
# write.
func dismiss() -> void:
	if _done:
		return
	_done = true
	_end_objects()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	else:
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	# Escape does not dismiss an open event — it has a price on both sides and a
	# stray key is not an answer. It PUTS IT AWAY instead, which is the thing the
	# player actually wants when the board is still animating behind it. While
	# hidden, Escape is none of this modal's business.
	if _hidden or _picking:
		return
	accept_event()
	_hide_event()
