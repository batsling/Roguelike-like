class_name LootDropModal
extends Control

# LootDropModal — "the game paid out, where do you want it?" (§4.3).
#
# Beating a game pays one random piece of loot, a straight 50/50 between a scroll
# and a pill. It ARRIVES THE WAY A KILL DROP DOES rather than as a toast, and the
# reason is the nine-piece cap: a pack that is already full turns the payout into
# a decision, and a decision needs a question.
#
# IT ASKS ABOUT A HANDFUL, not only about one. A game's own payout is a single
# piece, but Mom's Coin Purse is four pills at once and Sacred Bark doubles what a
# grant pays — and a screen built around exactly one offer answered that by
# shovelling the rest straight into the pack and silently dropping whatever did not
# fit. So the offer is a LIST: one cell per piece, each one taken, used or binned
# on its own terms, and the screen closes when there is nothing left on the table.
#
# THE PACK IT SHOWS IS THE INVENTORY, not a picture of it. The 3x3 on the right is
# the same LootGrid the loot window draws, with the same everything: pieces drag
# between slots, each carries the button that spends it, clicking one opens its
# card, and the bin under it takes anything. The only thing this screen has that
# the loot window does not is the offer on the left.
#
# What that buys is the answer to a full pack. It used to leave exactly two: leave
# the payout, or close the modal, go and spend something, and never get the payout
# back. Now:
#
#   * spending a carried piece frees the slot the offer needs, in front of the
#     offer, which is where the decision is being made. The drop stays on the table
#     while you do it — spending is not answering.
#   * an offered piece can be used WHERE IT STANDS, without ever being carried
#     (LootSystem.use_entry). A Full Health that will not fit is not loot anyone
#     should have to throw away, and it costs no slot.
#   * anything can go in the bin, offers included — which is "Leave it" said with
#     the hands.
#
# WHY THIS SCREEN COMMITS ITS OWN TAKES. Every other drop reports an answer and
# lets the page act on it. This one cannot: with several offers, and uses and bins
# interleaved between them, the slot the player chose is only meaningful at the
# instant they choose it — one use later every index behind it has moved. So each
# offer is placed as it is resolved, and `answered` reports the finished list for
# the page to log.
#
# What it shows is what the player is allowed to know. An unidentified piece is
# its art, "Unidentified Pill", and nothing else — the whole point of taking one is
# finding out — while a colour the run has already learned says what it is and what
# it does, because by then it is a decision rather than a gamble.
#
# The queue behind it is the kill drops' own (Overworld2._drop_queue). Built in
# code on its own CanvasLayer, like every other 2.0 modal.
#
# IT ALSO EMBEDS (`embed`). A payout that arrives with a REPORT is now a column of
# the post-combat screen (`PostCombatScreen`) rather than a popup over an
# animating board — the relics, the loot and the numbers are one haul and are read
# as one. Embedded it builds the same offer, the same live 3x3 and the same bin
# into somebody else's container; what it skips is the backdrop, the centring and
# the layer. The standalone modal stays for every payout that does NOT arrive with
# a report — `GameState.offer_loot` fires from EffectSystem, so an item, an event
# or a machine can hand loot over at any moment — and the two share every pixel.

# Emitted exactly once, when the screen closes. `taken` is the entries that ended
# up in the pack, in the order they were placed — the page logs them and refreshes.
signal answered(taken: Array)

# Emitted every time the table changes while the section is still open — a piece
# dragged into the pack, one left, one spent where it stands, one binned. It is
# what `answered` is NOT: that fires once, on the way out, which is too late for
# anything that has to describe the table WHILE the player is working it.
#
# The post-combat screen's way out is exactly that: its button counts what is
# still on the ground ("Go to Event   (leaving 2 behind)"), and with only
# `answered` to listen to it drew that count once, when the screen was built, and
# then never again. Taking every piece on the table left the button still warning
# about pieces that were already in the pack — the one number on the screen whose
# whole job is to be current.
signal changed

# The pieces still on the table. Resolving one takes it out of here; empty closes
# the screen.
var _offers: Array = []
# What was actually placed in the pack, for the page's log.
var _taken: Array = []
var _layer: CanvasLayer = null
var _answered: bool = false
var _grid: LootGrid = null
var _panel: PanelContainer = null
var _body_scroll: ScrollContainer = null
# What the scroll holds, kept to measure it again once laid out (_refit_body).
var _fit_box: Control = null
var _refit_queued: bool = false
# The two halves of the row, held so shrink_body can measure each on its own.
var _offer_col: Control = null
var _pack_col: Control = null
# A SINGLE OFFER DRAWN WITHOUT ITS DESCRIPTION, because the host shrank the body
# below the column's own height (shrink_body). The pack gives way by drawing its
# cells smaller; the offer cannot, and it was being cut off mid-sentence with its
# Play button under the fold of a scroll whose bar stood at the far side of the
# pack (A Note For Yourself, test bot, 10 Dec 2026). The piece's hover card says
# everything the line did. Kept across rebuilds, like _pack_fit_h.
var _compact_offer: bool = false
# Whether loot can be spent from this screen at all. True in every real drop — by
# the time the modal opens the report has resolved and the phase is SELECT (see
# Overworld2._open_next_drop, which is deferred for exactly that reason) — but the
# page passes its own answer rather than this screen assuming one, so the rule
# about when loot can be spent lives in one place.
var _spendable: bool = true
# PICK ONE (Zagreus's "Choose 1 of 3 Random Weapons", 25 Nov 2026): the table is a
# choice, not a haul. The first offer TAKEN — or spent where it stands — answers
# it, and the rest are left behind. Binning one is not a choice: the others stay.
var _pick_one: bool = false
var _picked: bool = false
# EMBEDDED MODE. `_slot` is the container this payout is a section of, `_body` is
# what it put there (rebuilt in place, taken down on the answer), and `_page_node`
# is the overworld the use modal and the info card mount over — as a modal that is
# reachable through `_layer.get_parent()`, and embedded there is no layer to ask.
var _slot: Container = null
var _body: Control = null
var _page_node: Node = null

const ACCENT := Color(0.72, 0.62, 0.86)
# The pack column is a 3x3 of LootSlot plus the panel's own padding.
const PACK_W := 300
const ROW_GAP := 18
const MARGIN := 18
# The rich single-offer column: art at full size with room for its description.
const SINGLE_W := 232
# How many rows of offers stand beside the pack before the rest scroll.
const OFFER_ROWS := 3
# THE MOST CELLS THE TABLE DRAWS (the test bot, 10 Dec 2026). Every offer on it
# was a cell of its own, and a Caffeine Pill taken with 4,095 Ultra Duplicators
# put 4,096 pills on the haul's table at once: two rebuilds of about 200,000
# controls each in one frame, and the engine's message queue ran out of room and
# the game crashed (session AU, Fracture 6, seed 565019). The table still holds
# every piece, takes them all, and counts them all on the way out; it draws the
# first MAX_OFFER_CELLS and says how many more are waiting, and those move up as
# the drawn ones are taken. Sixteen rows of three is more than any table shows
# without a pile of Duplicators or Sacred Barks behind it.
const MAX_OFFER_CELLS := 48
# The "Known this run" fold gets a shorter slice here than in the loot window: this
# panel carries the offer beside the pack as well, and an unfolded record must not
# push the answer buttons off a 720p screen.
const DISCOVERIES_H := 76
# What the panel leaves clear of the top and bottom of the screen before its body
# starts scrolling instead of growing.
const SCREEN_MARGIN := 16.0
# What the panel spends outside the scrolling body — its own margins, the
# scaffold's padding, and the pinned answer buttons. Subtracted from the room a
# modal is allowed so the cap applies to the panel and not just to the part that
# scrolls.
const CHROME_H := 92.0
# How wide a column this wants when embedded: the single offer, the gutter, the
# pack, and the panel's own margins either side. Anything narrower puts the pack
# under the offer instead of beside it, and the drag between them — which is what
# this screen is FOR — stops reading as a direction.
const EMBED_W := SINGLE_W + ROW_GAP + PACK_W + MARGIN * 2
# The least room the offer and the pack are ever squeezed into when embedded. The
# host's column decides the rest (see _fit_body); this is only the floor that
# stops a short column from collapsing the scroll to nothing and hiding the
# question entirely.
const EMBED_BODY_MIN_H := 200.0
# …and what THIS embed was given instead, when the host can afford more. The
# post-combat screen's column is one of three on a full screen, so 200 and a
# scrollbar is the right floor there; an event modal whose whole body is the
# table can hand over enough room for the 3x3 to stand up in one piece, and a
# pack cut off at two rows is a pack the player cannot drop a bottle into.
var _body_min_h: float = EMBED_BODY_MIN_H
# THE PACK'S HEIGHT CAP when a host has shrunk this table (shrink_body), or 0 for
# none. The pack gives way by drawing its cells SMALLER, not by scrolling: an
# event's 3x3 cut off below the second row was a table you had to scroll to drop
# a bottle into (owner, 5 Nov 2026: "i don't want to have to scroll"). Kept across
# rebuilds — every take and every rearrange builds a new grid.
var _pack_fit_h: float = 0.0
# The widest this section may grow when embedded (0: no more than it needs). The
# pack takes whatever the offer does not, so a pack with bags on it is drawn as
# big as the host can afford rather than squeezed into the 3x3's box.
var _width_budget: float = 0.0
# Whether an EMBEDDED table carries the take-all button. Off for the post-combat
# screen, where the haul is something you sort; on for an event, where the pieces
# are usually an order you just placed. See _build.
var _take_all_button: bool = false
# The use modal opens on TOP of this one, so it needs a layer above this layer.
const LAYER := UITheme.Layer.DROP
const USE_LAYER := UITheme.Layer.MAP

# A CURSE CARD BEING PLACED (docs/loot-passives.md §18), `open_curse`. The same
# offer and the same live pack, with the one answer this screen otherwise always
# has taken away: there is no Skip, and the curse cannot go in the bin. The way out
# is to put it in a slot — and if the pack is full, to spend or bin something
# first ("the player needs to drop something to fit it"). It stands on its own
# layer, over an event and over the haul screen, because a curse can be dealt
# while either is up and neither can take one onto its own table.
var _curse: bool = false
var _use_layer: int = USE_LAYER

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

# Entry point: mount over `host` and ask about one rolled entry, or about a whole
# handful. A bare Dictionary is accepted so the single-payout call site — which is
# nine drops in ten — reads the way it always has.
static func open(host: Node, offer, spendable: bool = true,
		pick_one: bool = false) -> LootDropModal:
	var modal := LootDropModal.new()
	modal._spendable = spendable
	modal._pick_one = pick_one
	modal._start(host, offer)
	return modal

# A CURSE CARD to be placed (see `_curse`). One curse per modal: each one dealt is
# its own question, asked in the order they landed.
static func open_curse(host: Node, entry: Dictionary) -> LootDropModal:
	var modal := LootDropModal.new()
	modal._curse = true
	modal._use_layer = UITheme.Layer.CURSE_USE
	modal._start(host, entry, UITheme.Layer.CURSE)
	return modal

func _start(host: Node, offer, layer: int = LAYER) -> void:
	for entry in (offer if offer is Array else [offer]):
		if entry is Dictionary and not (entry as Dictionary).is_empty():
			_offers.append((entry as Dictionary).duplicate(true))
			GameStats.see_loot(entry)
	_layer = CanvasLayer.new()
	_layer.layer = layer
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(_layer)
	_layer.add_child(self)
	if _offers.is_empty():
		_close()
		return
	_build()

# Entry point for the post-combat screen: put this payout INSIDE `slot` rather
# than over the page. `page` is the overworld — the use modal, the info card and
# the pack-strip refresh all still go to it — and `host` is the node the
# controller parks on, drawing nothing and taking no room.
static func embed(page: Node, host: Node, slot: Container, offer, spendable: bool = true,
		body_min_h: float = EMBED_BODY_MIN_H, take_all_button: bool = false,
		width_budget: float = 0.0) -> LootDropModal:
	var modal := LootDropModal.new()
	modal._width_budget = width_budget
	modal._spendable = spendable
	modal._body_min_h = maxf(EMBED_BODY_MIN_H, body_min_h)
	modal._take_all_button = take_all_button
	modal._slot = slot
	modal._page_node = page
	modal.set_anchors_preset(Control.PRESET_TOP_LEFT)
	modal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for entry in (offer if offer is Array else [offer]):
		if entry is Dictionary and not (entry as Dictionary).is_empty():
			modal._offers.append((entry as Dictionary).duplicate(true))
	host.add_child(modal)
	if modal._offers.is_empty():
		modal._close()
		return modal
	modal._build()
	return modal

# Redrawn in place whenever anything on it changes — an offer resolved, a carried
# piece spent, a slot emptied. Rebuilding the whole panel rather than patching it
# is the call the loot window makes for the same reason: nine cells is cheap, and a
# view kept in sync by hand is a view that eventually disagrees with the array.
# --- a pick of pieces you own, in THIS pack (OwnedPick.gd) --------------------
#
# The owner, 15 Nov 2026: a Scroll of Identify read from the "You are cursed"
# screen "didn't do the proper selection screen of the loot inventory, it had its
# own thing". The page's pick runs in the loot window, which is under this screen,
# so it used to refuse and the use modal drew a grid of its own. Now the page
# hands the pick here (Overworld2.begin_owned_pick) and this screen's pack is the
# one that lights up and takes the click. Standalone only: embedded, the
# post-combat screen owns the page.
var _pick = null

func can_host_pick() -> bool:
	return _slot == null and not _answered and is_instance_valid(_layer)

func host_pick(pick) -> void:
	_pick = pick
	_rebuild()

func end_pick() -> void:
	if _pick == null:
		return
	_pick = null
	_rebuild()

# The layer a hosted pick's banner goes on: just over this screen and the use
# modal it opens, so its words and its Done button are on top.
func pick_layer() -> int:
	return (_layer.layer if is_instance_valid(_layer) else LAYER) + 2

# A new width for an embedded payout (the haul screen's _payout_budget), when the
# canvas under it changes. Redrawn only on a real change: the pack's scale and
# the table's columns both come out of it.
func set_width_budget(width: float) -> void:
	if _width_budget <= 0.0 or absf(width - _width_budget) < 1.0:
		return
	_width_budget = width
	_rebuild()

func _rebuild() -> void:
	if _answered:
		return
	# AN EMPTY TABLE IS NOT AN ANSWER WHEN EMBEDDED. As a modal, the last piece
	# leaving the table is the end of the question and the screen closes on it.
	# On the post-combat screen it is the opposite: the piece has just gone INTO
	# the pack, and the pack is the reason to still be looking — the next thing the
	# player usually wants is to spend it. So the section stays, with its 3x3 and
	# its bin live, until they leave the screen.
	if _offers.is_empty() and _slot == null:
		_close()
		return
	# Embedded, what has to go is the section in the HOST's container — the rest of
	# that column belongs to somebody else. As a modal it is everything under self.
	# Unparented BEFORE it is freed, the way the modal path below does it: a
	# `queue_free` alone leaves the old panel in the column for a frame, and the
	# replacement built two lines later would sit under a ghost of itself.
	_drop_body()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()

func _build() -> void:
	var multi: bool = _offers.size() > 1
	var offer_w: int = _offer_columns() * (LootSlot.CELL_W + 6) if multi else SINGLE_W
	var width: float = float(offer_w + ROW_GAP + PACK_W + MARGIN * 2)

	if _slot != null:
		# A section of the host's page: bordered like the panels around it, as wide
		# as the column it stands in, and with no backdrop of its own — the screen
		# under it is already the host's.
		_panel = PanelContainer.new()
		_panel.add_theme_stylebox_override("panel",
			UITheme.panel_box(UITheme.PANEL, ACCENT.lerp(UITheme.BORDER, 0.45), 10, 0, 1))
		_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Takes the column's height as well as its width, so the body below can be
		# handed the leftover rather than guessing at a number (see _fit_body).
		_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_slot.add_child(_panel)
		_body = _panel
	else:
		# No click-outside-to-close: leaving loot on the ground is a decision, and it
		# should be made on a button rather than by a stray click.
		_panel = ModalScaffold.build_panel(self, ACCENT, Callable(), Vector2(width, 0))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", MARGIN)
	margin.add_theme_constant_override("margin_right", MARGIN)
	# Tighter top and bottom when embedded. As a modal this panel owns the screen
	# and can spend the air; on the post-combat screen it is one column of five
	# sections, and every row it gives back is a row the BIN gets to stay above the
	# fold in — which matters, because the bin is one of the three answers.
	var pad: int = 8 if _slot != null else 14
	margin.add_theme_constant_override("margin_top", pad)
	margin.add_theme_constant_override("margin_bottom", pad)
	_panel.add_child(margin)
	# THE BODY SCROLLS IF IT HAS TO. Eight offers beside a pack with the "Known this
	# run" fold open is 700px of content in a 720px canvas, and a modal whose answer
	# buttons are off the bottom of the screen is a modal that cannot be answered.
	# It is only clamped when it actually overflows (see `_clamp_height`), so every
	# ordinary payout still sizes itself to its contents and shows no scrollbar.
	# THE ANSWERS STAY OUT OF THE SCROLL. Only what the player is deciding ABOUT
	# scrolls; "Leave the rest" and "Take" are pinned under it, because a modal whose
	# answer buttons are somewhere below the fold is a modal that looks unanswerable.
	var shell := VBoxContainer.new()
	shell.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	margin.add_child(shell)
	_body_scroll = ScrollContainer.new()
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shell.add_child(_body_scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.add_child(box)

	# "The game paid out" — said once, by whoever owns the screen. Embedded, the
	# host has already put a verdict and a game's name across the top of the page
	# and this column is plainly the payout on it; a second announcement costs a row
	# the pack needs and tells the reader nothing they are not looking at.
	if _slot == null and _curse:
		box.add_child(_line("☠  You are cursed", UITheme.CURSE, 18))
	elif _slot == null and _pick_one:
		box.add_child(_line("✦  Choose 1 of %d — the rest are left behind" % _offers.size(),
			UITheme.TEXT_DIM, 15))
	elif _slot == null:
		box.add_child(_line("✦  The game paid out" if not multi
			else "✦  The game paid out %d pieces" % _offers.size(), UITheme.TEXT_DIM, 15))

	# The pack, built FIRST because every offer cell hangs its drag rules off it.
	# EVERYTHING THE LOOT WINDOW'S GRID DOES, because it is the same grid: rearrange,
	# inspect, spend, bin — plus taking what is on the table.
	_grid = LootGrid.new()
	# A PICK HOSTED HERE (`host_pick`) turns this pack into the answer, as it does
	# the loot window's: the pieces it can take light up, a click chooses, and
	# nothing moves, spends, is taken or binned until it is answered.
	_grid.pick = _pick
	_grid.allow_take = _pick == null
	_grid.allow_reorder = _pick == null
	_grid.show_use = _spendable and _pick == null
	_grid.allow_discard = _pick == null
	_grid.take_requested.connect(_take_offer)
	_grid.use_requested.connect(_use_carried)
	_grid.discard_requested.connect(_discard_carried)
	_grid.moved.connect(func(from: int, to: int, rot: int):
		if GameState.move_loot(from, to, rot):
			_rebuild())
	_grid.offer_discarded.connect(_leave_offer)
	# BAGS (docs/loot-passives.md §6): one off the table goes on the pack's edge,
	# and one already on it comes off in the bin, empty.
	_grid.bag_take_requested.connect(_take_bag_offer)
	_grid.bag_discard_requested.connect(_discard_bag)
	if _width_budget > 0.0:
		# The section's own chrome: the panel's border and the margins either side,
		# then the offer column and the gutter. What is left is the pack's.
		_grid.fit_width = _width_budget - float(offer_w + ROW_GAP + MARGIN * 2) - 4.0
	_apply_pack_fit()
	_grid.rebuild()

	# The offer on the left, the pack on the right, and the drag goes between them
	# in the direction you read.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", ROW_GAP)
	# TOP-ALIGNED WHEN EMBEDDED. Centred, the offer column floats down the panel
	# to sit level with the middle of the nine slots beside it — so the piece's
	# name and description started lower than the pack did and read as having
	# slipped underneath it. They are two halves of one row and they start on the
	# same line. As a modal the panel is sized to its contents and centring is what
	# keeps a short offer from hanging off the top of a tall pack.
	row.alignment = BoxContainer.ALIGNMENT_BEGIN if _slot != null \
		else BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	var offer_col: Control = _offer_column(multi)
	row.add_child(offer_col)
	var pack_col: Control = _pack_column()
	row.add_child(pack_col)
	_offer_col = offer_col
	_pack_col = pack_col
	# THE FOLD CHANGES SIDES WHEN EMBEDDED. "Known this run" is not a fact about the
	# pack — it is what the RUN has learned — and under the pack it was the row that
	# pushed the bin off the bottom of the post-combat screen's column. The offer
	# side is the short one there (one piece against nine slots), so the fold goes
	# where the space already is. As a modal it stays under the pack, which is where
	# it has always been and where there is room for it.
	if _slot != null and offer_col is VBoxContainer:
		# At the offer's width, which the pack's share of the budget was worked
		# out against (offer_w above): not the three cells it takes under a pack.
		(offer_col as VBoxContainer).add_child(
			LootDiscoveries.build(_rebuild, DISCOVERIES_H, float(offer_w)))

	# NO "YOUR PACK IS FULL" SENTENCE. It used to sit under the two columns, and
	# the owner (28 Oct 2026) did not want it: the nine full slots beside the
	# table already say it, and the pack's own count says it in numbers.

	# THE ANSWER BUTTONS BELONG TO THE MODAL. "Take" and "Leave the rest" are how
	# it ends itself, and an embedded section does not end — the host's own way out
	# is the answer to the whole haul. On the post-combat screen everything they
	# did is already on the panel and reads better done with the hands: a piece
	# goes into the slot you drag it to, and the bin under the pack is "leave it"
	# said the same way. What is left when the player walks off is counted on the
	# way out (PostCombatScreen.exit_text), so nothing goes quietly.
	#
	# AN EVENT'S TABLE ASKS FOR THE TAKE-ALL BACK (`take_all_button`). Three
	# potions bought in one press is a purchase already decided on, and three drags
	# to collect it is friction the post-combat screen never has — its pieces are
	# a haul you are sorting, not an order you placed. So the host says whether the
	# button belongs: never "Leave the rest", which would be a second way out of a
	# screen that already has one, and never anything that ends the section.
	shell.add_child(_bin_row(pack_col))
	if _slot == null:
		shell.add_child(_buttons(multi))
	elif _take_all_button:
		shell.add_child(_take_all_row(multi))
	_fit_body(box)

# How wide the offer grid runs. Two abreast is the shape of a four-pill payout;
# three only once there are more than four, so a handful never becomes a wall.
func _offer_columns() -> int:
	# A PACK WITH BAGS IS WIDE, and on the haul screen every column the table gives
	# up is width the pack is drawn bigger with. There is height to spare there, so
	# the table stays two across and grows down (it scrolls past OFFER_ROWS).
	if _width_budget > 0.0 and not GameState.pack_bags.is_empty():
		return 2
	return 2 if _offers.size() <= 4 else 3

# ---------------------------------------------------------------------------
# The offer side
# ---------------------------------------------------------------------------

func _offer_column(multi: bool) -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	col.alignment = BoxContainer.ALIGNMENT_BEGIN if _slot != null \
		else BoxContainer.ALIGNMENT_CENTER
	# The heading the pack has, so the two columns start on the same line rather
	# than one of them beginning wherever its contents happened to land. Only when
	# embedded: the modal centres its offer instead (see the row's alignment).
	if _slot != null:
		col.add_child(_line("On the table", UITheme.TEXT_DIM, 12))
	# THE TABLE, CLEARED. Only reachable embedded — the modal closes on its last
	# piece — and it is the ordinary end of the section rather than an error state:
	# what was paid out is in the pack now, and the pack beside this space is the
	# thing still worth looking at.
	# An empty table is just empty — no sentence about it (the owner, 28 Oct 2026).
	if _offers.is_empty():
		col.custom_minimum_size = Vector2(SINGLE_W, 0)
		return col
	if multi:
		if _slot == null:
			col.add_child(_line("On the table — %d" % _offers.size(), UITheme.TEXT_DIM, 12))
		var offers := _offer_grid()
		offers.tooltip_text = "Drag each one into a slot, or use it where it stands."
		col.add_child(offers)
		var waiting: int = _offers.size() - MAX_OFFER_CELLS
		if waiting > 0:
			col.add_child(_line("+%d more on the table: they move up as these are taken" % waiting,
				UITheme.TEXT_DIM, 12))
		return col
	_build_single(col)
	return col

# SEVERAL OFFERS, as the same cells they would be in the pack — art, name,
# preference badge, hover card and the button that spends them. There is no room
# for four descriptions side by side and no need for them: the cell IS the
# description at this size, and the hover carries the rest.
func _offer_grid() -> Control:
	var grid := GridContainer.new()
	grid.columns = _offer_columns()
	grid.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
	grid.add_theme_constant_override("v_separation", UITheme.GAP_SNUG)
	for i in range(mini(_offers.size(), MAX_OFFER_CELLS)):
		var idx: int = i
		var bag: bool = GameState.is_bag_entry(_offers[i])
		grid.add_child(LootGrid.loose_piece(_offers[i], _can_take(_offers[i]),
			_grid, true, idx,
			(func(): _use_offer(idx)) if _spendable and not bag else Callable()))
	# Three rows fit beside the pack without the panel outgrowing a 720p canvas,
	# which covers everything the game can currently pay at once — Mom's Coin Purse
	# is four and Sacred Bark doubles it to eight. Anything bigger scrolls rather
	# than pushing the buttons off the bottom of the screen: a payout that cannot be
	# answered is worse than one you have to scroll.
	if _offers.size() <= _offer_columns() * OFFER_ROWS:
		return grid
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(
		_offer_columns() * (LootSlot.CELL_W + 6),
		LootSlot.CELL * OFFER_ROWS + 6 * (OFFER_ROWS - 1))
	scroll.add_child(grid)
	return scroll

# ONE offer, at full size — nine payouts in ten, and the layout this screen has
# always had: the piece, what it is, what it does, and the two ways to spend it.
func _build_single(col: VBoxContainer) -> void:
	var entry: Dictionary = _offers[0]
	var holder := CenterContainer.new()
	holder.add_child(LootGrid.loose_piece(
		entry, _can_take(entry), _grid, false, 0))
	col.add_child(holder)

	# Its +X coloured beside its name, as on its tile (LootGrid.name_row): the piece
	# above is drawn without a name, so this line is the only place it shows.
	var title: Label = _line(LootSystem.display_name(entry), ACCENT, 18)
	var plus: Dictionary = LootGrid.name_plus(entry)
	if plus.is_empty():
		col.add_child(title)
	else:
		title.autowrap_mode = TextServer.AUTOWRAP_OFF
		col.add_child(LootGrid.name_row(title, plus))
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	chips.alignment = BoxContainer.ALIGNMENT_CENTER
	chips.add_child(UITheme.chip(LootSystem.kind_name(entry), LootSystem.LOOT_COLOR))
	var pref: String = LootSystem.preference(entry)
	if LootSystem.is_identified(entry) and pref != "":
		chips.add_child(UITheme.chip(pref, UITheme.preference_color(pref)))
	elif not LootSystem.is_identified(entry):
		chips.add_child(UITheme.chip("Unidentified", UITheme.TEXT_DIM))
	elif GameState.is_curse_entry(entry):
		# A CURSE CARD wears its KEYWORDS as chips (docs/loot-passives.md §18), so
		# "Unmovable" is read before it is placed — where it goes is for good.
		var curse: CardData = GameState.curse_def(entry)
		for k in curse.keywords:
			chips.add_child(UITheme.chip(k, UITheme.CURSE))
		if curse.keywords.is_empty():
			chips.add_child(UITheme.chip("Curse", UITheme.CURSE))
	elif LootPassives.is_passive(entry):
		# A KNOWN PIECE WITH NO PREFERENCE IS NOT UNKNOWN. A trinket or a passive
		# card has nothing to gamble on, so it has no Preference to show — and this
		# used to read that absence as "Unidentified", on a Whetstone whose line was
		# printed right underneath.
		chips.add_child(UITheme.chip("Passive", UITheme.TEXT_DIM))
	col.add_child(chips)

	if not _compact_offer:
		var desc: Control = LiveNumbers.body(LootSystem.description(entry, true, true),
			UITheme.TEXT, 13, HORIZONTAL_ALIGNMENT_CENTER)
		desc.custom_minimum_size = Vector2(SINGLE_W - 16, 0)
		col.add_child(desc)
		Keywords.attach(col, Keywords.loot_text(entry), true)

	# USE IT WHERE YOU STAND. The offer is not in the pack and does not need to be.
	# Offered whether the pack is full or not — spending a piece you were not going
	# to carry is a real choice even with eight slots free, and an unidentified one
	# is still the gamble it always was.
	if _spendable and _spent_from_the_table(entry):
		# The piece's own verb (LootSystem.use_verb) rather than a pill/scroll pair:
		# "Read it now" on a potion is how this button used to read for every kind
		# that was neither.
		var use_now := UITheme.confirm_button(
			"%s now" % LootSystem.use_verb(entry), Vector2(0, 30), 12)
		use_now.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		use_now.tooltip_text = "Spend it on the spot, without carrying it.\n" \
			+ "It never enters your pack, so it costs you no room."
		use_now.pressed.connect(func(): _use_offer(0))
		col.add_child(use_now)

# WHETHER THE ONE OFFER ON THE TABLE GETS A "… now" BUTTON. Only the pieces that
# are spent at all: a bag is not, a passive piece (a trinket, a passive card) works
# from the pack and has nothing to spend, and a weapon off the table has no charge
# to swing with. Each of those used to be offered one anyway — a Whetstone came
# with "Read Scroll now", the fallback verb for a kind `use_verb` does not name.
static func _spent_from_the_table(entry: Dictionary) -> bool:
	return not GameState.is_bag_entry(entry) and not LootPassives.is_passive(entry) \
		and not LootSystem.is_weapon(entry)

# ---------------------------------------------------------------------------
# The pack side
# ---------------------------------------------------------------------------

func _pack_column() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	col.custom_minimum_size = Vector2(PACK_W, 0)
	col.add_child(_line("Pack  %d/%d" % [
		GameState.loot_items.size(), GameState.loot_capacity()], UITheme.TEXT_DIM, 12))
	# A PACK STILL WIDER THAN ITS ROOM AT ITS SMALLEST SCROLLS ACROSS, inside the
	# width the host gave it (the haul screen's _payout_budget). Every cell shrinks
	# alike down to LootGrid.MIN_SCALE and no further, so past that a pack of bags
	# could only grow the section — and the haul's frame went off the right edge
	# with the pack and the way out (test bot, 10 Dec 2026). Only then: a pack that
	# fits is drawn exactly as before, with nothing round it.
	if _grid.fit_width > 0.0 and _grid.get_combined_minimum_size().x > _grid.fit_width + 1.0:
		var across := ScrollContainer.new()
		across.name = "PackAcross"
		across.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		across.custom_minimum_size = Vector2(_grid.fit_width, 0)
		across.add_child(_grid)
		col.add_child(across)
	else:
		col.add_child(_grid)
	# The instruction line goes when the panel is embedded, and the bin it was
	# explaining is what it goes FOR: on the post-combat screen this column shares
	# a 720p page with four other sections, and a caption under a labelled bin was
	# the cheapest row to spend to keep the bin itself above the fold. The full-pack
	# warning is kept in both — that one says something the picture doesn't.
	if _slot == null and _curse:
		col.add_child(_line("A curse can't be left behind. Drag it into a slot."
			if not GameState.loot_is_full()
			else "No room — use or bin something to make room for it.",
			UITheme.CURSE if GameState.loot_is_full() else UITheme.TEXT_FAINT, 10))
	elif _slot == null:
		col.add_child(_line("Drag to place or bin."
			if not GameState.loot_is_full() else "No room — make some, or use them now.",
			UITheme.TEXT_FAINT, 10))
	elif GameState.loot_is_full():
		col.add_child(_line("No room — make some, or use them now.", UITheme.DANGER, 10))
	# WHAT THE RUN HAS LEARNED, the same fold the loot window carries and sharing its
	# state (LootDiscoveries.open) — the pack this screen shows is the inventory, so
	# it answers "what does green do again" in the same place. Given a shorter slice
	# than the window gets: this panel already has the offer beside it, and the fold
	# must not push the answer buttons off a 720p screen.
	#
	# Embedded it is added to the OFFER column instead (see _build), which is the
	# short side there — this column has the bin to keep above the fold.
	if _slot == null:
		col.add_child(LootDiscoveries.build(_rebuild, DISCOVERIES_H))
	return col

# THE BIN IS PINNED UNDER THE SCROLL, not at the foot of the pack inside it. It is
# one of the answers — "leave it" said with the hands — and when a host shrinks
# this table to fit its window (EventModal2._fit -> shrink_body) the scroll gives
# way from the bottom, so a bin inside it was the first thing pushed below the
# fold: the Potion Lab showed "Drag here to throw away" cut in half under its
# three bottles. Out here it is always on screen, and the pack above it scrolls.
#
# It still stands UNDER THE PACK: a lead spacer follows the pack column's left
# edge, because how far in that is depends on how wide the offer side is.
func _bin_row(pack_col: Control) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_NONE)
	var lead := Control.new()
	lead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lead)
	var bin := LootTrash.new()
	bin.grid = _grid
	row.add_child(bin)
	# A BOUND METHOD, NOT A LAMBDA. The lambda this was captured `lead` and `row`
	# and never touched `self`, so its connection to `pack_col` had no owner to go
	# with: when the modal was freed, the row could go first and `pack_col`'s last
	# resize called a lambda whose captures were already gone ("Lambda capture at
	# index 0 was freed", on every haul screen closed). A method on the modal is
	# disconnected with it, and freed arguments only fail `is_instance_valid`.
	var follow := _follow_pack.bind(lead, pack_col, row)
	pack_col.item_rect_changed.connect(follow)
	row.item_rect_changed.connect(follow)
	return row

func _follow_pack(lead: Variant, pack_col: Variant, row: Variant) -> void:
	if is_instance_valid(lead) and is_instance_valid(pack_col) and is_instance_valid(row):
		(lead as Control).custom_minimum_size.x = maxf(0.0,
			(pack_col as Control).get_global_rect().position.x - (row as Control).get_global_rect().position.x)

# Just the take-all, for an embedded table whose host asked for one. Deliberately
# NOT `_buttons` minus a button: this row cannot close anything, and its label
# counts what will actually fit rather than what is on the table.
func _take_all_row(multi: bool) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var room: int = GameState.loot_space() \
		+ _offers.filter(func(e): return GameState.is_bag_entry(e)).size()
	var take := UITheme.confirm_button(
		"✓  Take",
		Vector2(190, 34), 15)
	take.disabled = room <= 0
	take.tooltip_text = "No room — use or bin something first, or use these where you stand." \
		if room <= 0 else "Put them in the first free slots. Or drag each into the one you want."
	take.pressed.connect(_take_all)
	row.add_child(take)
	return row


func _buttons(multi: bool) -> Control:
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	# NO SKIP FOR A CURSE — unless there is truly no way in: no free cell, and
	# nothing in the pack that could be spent or binned to free one (every piece is
	# itself a curse, or pinned). Then the curse is lost rather than the run stuck.
	if not _curse or no_way_in():
		var leave := UITheme.quiet_button(
			"Skip the rest" if multi else "Skip", Vector2(160, 38))
		leave.tooltip_text = "Walk away from what is still on the table."
		if _curse:
			leave.text = "No room for it"
			leave.tooltip_text = "Your pack is full of pieces that can't make room."
		leave.pressed.connect(_close)
		buttons.add_child(leave)

	var room: int = GameState.loot_space()
	var take := UITheme.confirm_button(
		"✓  Take",
		Vector2(190, 38), 16)
	take.disabled = room <= 0
	take.tooltip_text = "No room — use or bin something first, or use these where you stand." \
		if room <= 0 else "Put them in the first free slots. Or drag each into the one you want."
	if _curse:
		take.text = "✓  Put it in my pack"
		take.tooltip_text = "No room — use or bin something first." if room <= 0 \
			else "Put it in the first free slot. Or drag it into the one you want."
	take.pressed.connect(_take_all)
	buttons.add_child(take)
	# DEFERRED: this row is built before it is parented, and `grab_focus` on a
	# Control that is not yet in the tree fails outright. GUARDED at the other end
	# too, now that this panel can be a section of somebody else's screen: that
	# screen can be opened and left inside one frame (every headless test of it
	# does), and the deferred call would then land on a button that is gone.
	if room > 0:
		# A method, not a lambda, on the deferred queue: see
		# PostCombatScreen._refresh_exit for the crash a freed lambda causes.
		_focus_take.call_deferred(take)
	return buttons

func _focus_take(btn: Button) -> void:
	if is_instance_valid(btn) and btn.is_inside_tree():
		btn.grab_focus()

# ---------------------------------------------------------------------------
# Resolving an offer
# ---------------------------------------------------------------------------

# Dropped into a slot of the 3x3. `offer` says which of the pieces on the table it
# was — with four identical unidentified capsules the entry alone cannot say.
func _take_offer(entry: Dictionary, slot: int, offer: int) -> void:
	if _answered:
		return
	if not GameState.take_loot_entry_at(entry, slot):
		return
	_taken.append(entry.duplicate(true))
	_forget_offer(offer, entry)
	_picked = true
	_after_change()

func _take_all() -> void:
	if _answered:
		return
	# The FIRST FREE SLOT, which is what the button's own tooltip promises — the
	# per-piece answer is the drag, and this is the one for "just take them". A bag
	# takes no slot, so a full pack does not stop one: it is attached wherever it
	# fits best, and the pieces after it may then have room.
	var i: int = 0
	while i < _offers.size():
		var entry: Dictionary = _offers[i]
		if _can_take(entry) and GameState.take_loot_entry(entry):
			_taken.append(entry.duplicate(true))
			_offers.remove_at(i)
			if _pick_one:
				_picked = true
				break
			i = 0 if GameState.is_bag_entry(entry) else i
			continue
		i += 1
	_after_change()

# Whether an offer can go into the pack right now. A bag always can — it is more
# pack rather than a piece in it (docs/loot-passives.md §6).
func _can_take(entry: Dictionary) -> bool:
	return GameState.loot_fits(entry)

# A bag off the table, dropped on the pack's edge at `origin`, turned `rot`.
func _take_bag_offer(entry: Dictionary, origin: Vector2i, rot: int, offer: int) -> void:
	if _answered or not GameState.place_bag(entry, origin, rot):
		return
	_taken.append(entry.duplicate(true))
	_forget_offer(offer, entry)
	_picked = true
	_after_change()

# An attached bag dragged onto the bin. It asks first, like a piece does.
func _discard_bag(bag: int) -> void:
	if _answered or not GameState.can_remove_bag(bag):
		return
	var bag_name: String = LootSystem.display_name(
		{"type": "bag", "id": GameState.pack_bags[bag].get("id", "")})
	LootTrash.confirm(_page(), bag_name, func():
		if GameState.remove_bag(bag).is_empty():
			return
		GameLog.add("Destroyed %s." % bag_name, UITheme.DANGER)
		_after_change())

func _leave_offer(offer: int) -> void:
	if _answered:
		return
	# A curse is never left on the table (LootGrid.can_trash refuses it first).
	if offer >= 0 and offer < _offers.size() and GameState.is_curse_entry(_offers[offer]):
		return
	_forget_offer(offer, {})
	_after_change()

# Spend one of the offers where it stands. It never enters the pack, so it is off
# the table either way once the use resolves; backing out of the use modal leaves
# it exactly where it was.
func _use_offer(offer: int) -> void:
	if _answered or not _spendable or offer < 0 or offer >= _offers.size():
		return
	var entry: Dictionary = _offers[offer]
	# A CHEST OPENS (ChestLoot): off the table at once, its gold paid, its relics
	# asked about above this screen.
	if ChestLoot.is_chest(entry):
		_forget_offer(offer, entry)
		_after_change()
		ChestLoot.open(_page(), entry, _use_layer, _after_change)
		return
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.layer_index = _use_layer
	var spent := [false]
	modal.used.connect(func(): spent[0] = true)
	modal.finished.connect(func():
		if spent[0]:
			_forget_offer(offer, entry)
			_picked = true
		_after_change())
	modal.start_entry(_page(), entry, _page())

# Take an offer off the table BY INDEX, falling back to the first matching entry
# when the index is missing — a payload from an older drag, or the single-offer
# path, can arrive without one.
func _forget_offer(offer: int, entry: Dictionary) -> void:
	if offer >= 0 and offer < _offers.size():
		_offers.remove_at(offer)
		return
	if entry.is_empty():
		return
	for i in range(_offers.size()):
		if _offers[i] == entry:
			_offers.remove_at(i)
			return

# ---------------------------------------------------------------------------
# Spending and binning from the pack, without leaving the screen
# ---------------------------------------------------------------------------

# The use modal opens ABOVE this one (see USE_LAYER — a CanvasLayer's order is
# global, so a modal opened from on top of another has to be told to clear it), and
# when it closes the pack has changed: a slot is free, which is what turns a dead
# Take button live.
func _use_carried(index: int) -> void:
	if _answered or not _spendable:
		return
	if index >= 0 and index < GameState.loot_items.size() \
			and ChestLoot.is_chest(GameState.loot_items[index]):
		var chest: Dictionary = GameState.loot_items[index]
		GameState.remove_loot_at(index)
		_after_change()
		ChestLoot.open(_page(), chest, _use_layer, _after_change)
		return
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.layer_index = _use_layer
	modal.finished.connect(_after_change)
	modal.start(_page(), index, _page())

# Bin a piece already in the pack, once the player has said so twice — see
# LootTrash.confirm. The OFFERS are the exception (LootGrid.can_trash lets them
# through unasked): binning one of those is "Leave it", already a one-click answer.
func _discard_carried(index: int) -> void:
	if _answered or index < 0 or index >= GameState.loot_items.size():
		return
	# A curse card or a pinned piece never reaches the bin (docs/loot-passives.md §18).
	if not GameState.can_leave_pack(GameState.loot_items[index]):
		return
	var piece_name: String = LootSystem.display_name(GameState.loot_items[index])
	LootTrash.confirm(_page(), piece_name, func():
		GameState.discard_loot_at(index)
		GameLog.add("Destroyed %s." % piece_name, UITheme.DANGER)
		_after_change())

# One place for "something on this screen changed": redraw it, let the page redraw
# the strip and window behind it, and close if the table is empty.
func _after_change() -> void:
	if _answered:
		return
	# A pick-one table is answered by its first take: the rest go (see `_pick_one`).
	if _pick_one and _picked and not _offers.is_empty():
		var left: Array = []
		for e in _offers:
			left.append(LootSystem.display_name(e))
		GameLog.add("Left %s behind." % ", ".join(left), Color(0.8, 0.8, 0.8))
		_offers.clear()
	var page: Node = _page()
	if page != null and page.has_method("_refresh_items"):
		page._refresh_items()
	# Before the rebuild, not after: `_rebuild` can close an emptied section
	# outright, and a listener told about the change only afterwards would be
	# reading a section that has already emitted `answered` and gone.
	changed.emit()
	_rebuild()

# Size the scrolling body to its own contents, and cap it at what the screen has
# room for. A ScrollContainer has no natural height of its own — left alone it
# collapses to nothing and takes the panel with it — so it is always told how tall
# to be; the only question is whether the contents or the screen decides.
#
# The cap is what stops eight offers beside a full pack with the "Known this run"
# fold open (about 700px of content in a 720px canvas) from putting the answer
# buttons off the bottom of the screen. A modal that cannot be answered is worse
# than one you have to scroll. Everything smaller sizes to its contents exactly and
# never shows a scrollbar.
func _fit_body(box: Control) -> void:
	if _body_scroll == null or not is_instance_valid(_body_scroll):
		return
	# EMBEDDED, THE COLUMN DECIDES. The host has a header and a footer of its own
	# on this screen, so the viewport is not this panel's to measure — it takes the
	# height left over in the column instead, and the floor is only there so a
	# short column cannot collapse the scroll to nothing and hide the question.
	if _slot != null:
		_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_body_scroll.custom_minimum_size.y = _body_min_h
		return
	_fit_box = box
	_refit_body()
	# MEASURED AGAIN ONCE IT IS LAID OUT, and whenever what it holds changes height.
	# Built, a wrapping label has no width yet and reports a line per word, so the
	# first measure is far too tall: the bot's curse modal (10 Dec 2026) kept a
	# 533px body for 434px of content, a band of nothing above the bin, and ended
	# 6px below the window. The label settling fires minimum_size_changed, which
	# is when the real height is known.
	if not box.minimum_size_changed.is_connected(_queue_refit):
		box.minimum_size_changed.connect(_queue_refit)
	_queue_refit()

func _queue_refit() -> void:
	if _refit_queued:
		return
	_refit_queued = true
	_refit_deferred.call_deferred()

func _refit_deferred() -> void:
	_refit_queued = false
	if _fit_box != null and is_instance_valid(_fit_box) and _fit_box.is_inside_tree():
		_refit_body()

func _refit_body() -> void:
	if _body_scroll == null or not is_instance_valid(_body_scroll):
		return
	var content: float = _fit_box.get_combined_minimum_size().y
	# WHAT THE PANEL SPENDS OUTSIDE THE SCROLL, measured rather than assumed: the
	# curse modal pins a bin over its button, which the fixed CHROME_H never
	# counted. The panel's own height less the scroll's is exactly that.
	var chrome: float = CHROME_H
	if _panel != null and is_instance_valid(_panel):
		chrome = maxf(CHROME_H,
			_panel.get_combined_minimum_size().y - _body_scroll.custom_minimum_size.y)
	# Against the room a modal is actually ALLOWED (ModalScaffold.free_rect), not
	# against the screen: the run's header bar is opaque and drawn over every modal,
	# so the top of the screen is not this panel's to use. Measuring against the
	# whole 720 left the panel ending 19px below the window.
	var room: float = ModalScaffold.free_rect(self).size.y - SCREEN_MARGIN * 2.0 - chrome
	var want: float = minf(content, maxf(240.0, room))
	if not is_equal_approx(_body_scroll.custom_minimum_size.y, want):
		_body_scroll.custom_minimum_size.y = want

# The overworld: what the use modal, the info card and the pack-strip refresh are
# mounted on and asked of. Handed in when embedded, and reached through the layer
# this modal mounted itself on otherwise.
func _page() -> Node:
	if _page_node != null and is_instance_valid(_page_node):
		return _page_node
	return _layer.get_parent() if _layer != null and is_instance_valid(_layer) else null

func _line(text: String, color: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

# Take this payout's section out of the host's column and free it. Unparented
# first so the column is genuinely empty the moment this returns — the rebuild
# adds its replacement immediately, and `queue_free` alone would leave the two
# stacked for a frame.
func _drop_body() -> void:
	if _body == null or not is_instance_valid(_body):
		_body = null
		return
	if _body.get_parent() != null:
		_body.get_parent().remove_child(_body)
	_body.queue_free()
	_body = null

# More pieces onto the table, after the panel is already up. A relic taken from a
# chest BESIDE this one can pay loot the instant it is picked up (Mom's Coin Purse
# is four pills, Sacred Bark doubles a grant), and on the post-combat screen that
# lands while the player is looking straight at the table it belongs on — so it
# goes there rather than queueing behind a screen that has not been left yet.
func add_offers(entries: Array) -> void:
	if _answered:
		return
	var added: bool = false
	for entry in entries:
		if entry is Dictionary and not (entry as Dictionary).is_empty():
			_offers.append((entry as Dictionary).duplicate(true))
			GameStats.see_loot(entry)
			added = true
	if added:
		_rebuild()

# Give back some of the height this section was floored at, down to the ordinary
# embedded floor. The host asks when its own column has run out of window: the
# table scrolls, and a table that scrolls is a great deal better than a way out
# that is off the bottom of the screen. Returns whether anything moved.
func shrink_body(by: float) -> bool:
	if _slot == null or _body_scroll == null or not is_instance_valid(_body_scroll):
		return false
	var want: float = maxf(EMBED_BODY_MIN_H, _body_min_h - maxf(0.0, by))
	if is_equal_approx(want, _body_min_h):
		return false
	_body_min_h = want
	_body_scroll.custom_minimum_size.y = want
	# …and the pack shrinks into it, so what was cut off under the scroll is drawn
	# smaller instead. How far: everything the PACK'S column holds over what the
	# body now shows. The pack's own column, not the row: when the offer beside it
	# is the taller of the two, the row's overflow is the offer's, and the pack was
	# shrunk by height it never had.
	var pack: Control = _pack_col if _pack_col != null and is_instance_valid(_pack_col) else null
	if pack != null and _grid != null and is_instance_valid(_grid):
		var over: float = pack.get_combined_minimum_size().y - want
		if over > 0.0:
			_pack_fit_h = maxf(1.0, _grid.get_combined_minimum_size().y - over)
			_apply_pack_fit()
	# …and a single offer taller than the body goes compact (_compact_offer). A
	# rebuild, since the description is a node of its own; the body's height and the
	# pack's cap are kept across it.
	if not _compact_offer and _offers.size() == 1 and _offer_col != null \
			and is_instance_valid(_offer_col) \
			and _offer_col.get_combined_minimum_size().y > want:
		_compact_offer = true
		_rebuild()
	return true

# Hand the pack its height cap (see _pack_fit_h). The width stays the grid's own
# default box, so only the height decides how far it shrinks.
func _apply_pack_fit() -> void:
	if _grid == null or _pack_fit_h <= 0.0:
		return
	_grid.max_fit = Vector2.ZERO
	var box_w: float = _grid._fit_box().x
	_grid.max_fit = Vector2(box_w, _pack_fit_h)
	_grid._relayout()


# Redraw against a pack that changed under this panel — a relic taken from a chest
# beside it granting loot, say. Public because the host owns the other sections and
# is the only thing that knows one of them moved.
func redraw() -> void:
	if not _answered:
		_rebuild()

# How many pieces are still on the table. The post-combat screen reads it to say
# what its way out is about to bin, so leaving a Legendary on the ground stays a
# decision rather than a side effect of pressing Continue.
func remaining() -> int:
	return _offers.size()

# Public so a test can answer without a click, the way the relic drop's do.
func take() -> void:
	_take_all()

# A curse modal refuses to be left while there is a way to make room for it.
func leave() -> void:
	if _curse and not no_way_in():
		return
	_close()

# Whether this is a curse being placed (`open_curse`).
func is_curse() -> bool:
	return _curse

# A CURSE WITH NO WAY IN: no cell it fits, and not one carried piece that may leave
# the pack to make one. Only then may a curse modal be closed with it unplaced.
func no_way_in() -> bool:
	for entry in _offers:
		if GameState.loot_fits(entry):
			return false
	for e in GameState.loot_items:
		if GameState.can_leave_pack(e):
			return false
	return true

func _close() -> void:
	if _answered:
		return
	_answered = true
	answered.emit(_taken.duplicate(true))
	# Its own layer as a modal; embedded, only its section of the host's column —
	# the rest of that column is somebody else's and outlives the answer.
	_drop_body()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	else:
		queue_free()
