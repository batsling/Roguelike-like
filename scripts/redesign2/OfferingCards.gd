class_name OfferingCards
extends RefCounted

# The offering — the cards you choose your next game from, and the hover line
# under them (docs/games-first-redesign.md §4).
#
# ONE set of cards, and there used to be two. This also drew the
# choose-your-start panel (`render_start`) — one card per offered start, each a
# different genre — because the opening choice was `Phase.START_SELECT` on this
# same page and reused this same strip. It is `StartPicker` now, its own screen
# with its own layout, so this class is the run's offering and nothing else:
# the games reachable from where the run is standing, as covers with their names
# under them.
#
# Split out of Overworld2 (docs/performance-backlog.md §1). The page owns the
# three containers this fills — `_choices_row`, `_preview` and `_preview_art`,
# built in Overworld2._build_ui — and everything a card does on click goes back
# through one of the page's public verbs (`open_choice`, `open_start_choice`,
# `preview_map`), so the offering decides what the cards LOOK like and the page
# still decides what they DO.
#
# `_page` is the Overworld2 that owns this offering, typed loosely because
# Overworld2 names OfferingCards and two class_names that name each other are a
# cyclic reference Godot resolves badly.
var _page: Node = null
var _row: HFlowContainer = null      # the page's _choices_row
var _line: RichTextLabel = null      # the page's _preview
var _art: TextureRect = null         # the page's _preview_art

# Tries the hovered card would grant, or -1 with nothing hovered. Owned here
# because only the hover line reads it; the page resets it when it commits to a
# game (reset_hover_grant).
var _hover_grant: int = -1

func _init(page: Node, row: HFlowContainer, line: RichTextLabel, art: TextureRect) -> void:
	_page = page
	_row = row
	_line = line
	_art = art

# Committing to a game drops the hover without repainting the line: the page is
# about to redraw the whole panel anyway, and the bare reset is what the two call
# sites did inline before this class existed. clear_hover_grant is the other one —
# the mouse leaving a card, which DOES repaint.
func reset_hover_grant() -> void:
	_hover_grant = -1

func render() -> void:
	_page._clear(_row)
	# The cards are rebuilt, so nothing is hovered any more.
	_hover_grant = -1
	if _page._choices.is_empty():
		var l := Label.new()
		# A DEAD END AND A SEARCH THAT MATCHED NOTHING LOOK IDENTICAL — an empty
		# strip — and they are opposite facts: one says the run is out of road, the
		# other says the road is there and the box is hiding it. The Dash panel's
		# filters can produce the second, so it has to say which one this is.
		if _page._dash_mode and _page.dash_total_count() > 0:
			l.text = "No game here matches that — clear the search to see all %d." \
				% _page.dash_total_count()
			l.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
		else:
			l.text = "No reachable games — dead end."
		_row.add_child(l)
		return
	_lazy = _page._choices.size() > SYNC_COVERS and DisplayServer.get_name() != "headless"
	_fit_row(_page._choices)
	for i in range(_page._choices.size()):
		_row.add_child(_make_choice_card(i, _page._choices[i]))
	_line.text = _preview_idle_text()
	_show_hover_art({})

# The offered cover art, back at the size it deserves. It was halved when the
# offering moved into the left column beside the board (COVER_SIZE was 105x140),
# because seven rows of badges were stacked around every cover and three of those
# columns had to fit side by side. The badges have gone into GameChoiceModal, so
# the art gets the room back.
const COVER_SIZE := Vector2(150, 200)
# How far a rift card's cover is inset over its swirl (see _make_choice_card).
const RIFT_RING := 7.0

# THE ROW IS AS TALL AS ITS TALLEST COVER, not as tall as a portrait box.
#
# A game's "cover" is often a SCREENSHOT — landscape, and in a 150x200 portrait
# box it was letterboxed into a 150x110 strip with 45px of nothing above and
# below it, on every card. With the name box always reserving three lines, an
# offering of three screenshots spent ~140px of the column's height on empty
# frame, and that height comes straight out of the checklist under it
# (Overworld2._fit_checklist), which then scrolled after a row and a half.
#
# So the box follows the art: each cover asks for the height its own aspect wants
# at COVER_SIZE.x, the row takes the tallest of them so the covers still line up,
# and nothing goes below COVER_MIN_H. A row of box art is exactly as tall as
# before; a row of screenshots gives the checklist back what it was wasting.
# The name box does the same with the lines the longest name actually wraps to.
const COVER_MIN_H := 112.0

# A DASH LIST'S COVERS LOAD OFF THE MAIN THREAD (the test bot, 9 Dec 2026). A
# Dash lists every game connected to where the run stands, and Slay the Spire is
# connected to 176. Each card read its cover, a PNG decoded on the spot at ~8 ms,
# so opening that Dash froze the page for 1.5 s (4 s under the bot's load). The
# cover cache holds 256, so after other screens have pushed them out, every Dash
# from a hub paid it again. Above SYNC_COVERS cards, a cover already decoded goes
# straight in, and any other is asked of a loader thread with a LoadingTile in
# its frame until it lands, as the Collection's Games tab does
# (`Collection._game_cover_plate`). A cover still on its way counts as the
# tallest box when the row is fitted: a list that long holds a portrait cover
# anyway. The ordinary offering is three to five cards and is drawn exactly as it
# was. Headless, everything loads on the spot: there is no screen to keep smooth,
# and the headless renderer is not safe across threads
# (`Collection._art_threads`).
const SYNC_COVERS := 12
var _lazy: bool = false
var _covers_waiting: Array = []
var _poll_tree: SceneTree = null

func _ask_cover(rect: TextureRect, game: GameData) -> void:
	LoadingTile.cover(rect)
	if ResourceLoader.load_threaded_get_status(game.cover_path) \
			== ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(game.cover_path)
	_covers_waiting.append({"rect": rect, "game": game})
	var tree: SceneTree = _page.get_tree() if _page != null and _page.is_inside_tree() else null
	if tree != null and not tree.process_frame.is_connected(_poll_covers):
		tree.process_frame.connect(_poll_covers)
		_poll_tree = tree

func _poll_covers() -> void:
	var still: Array = []
	for w in _covers_waiting:
		var rect = w["rect"]
		if not is_instance_valid(rect):
			continue                       # its card was redrawn before it arrived
		var game: GameData = w["game"]
		var have: Texture2D = game.cached_cover()
		if have == null:
			var st: int = ResourceLoader.load_threaded_get_status(game.cover_path)
			if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				still.append(w)
				continue
			if st == ResourceLoader.THREAD_LOAD_LOADED:
				have = ResourceLoader.load_threaded_get(game.cover_path) as Texture2D
				game.adopt_cover(have)
			else:
				have = game.cover_image    # the thread lost it: read it here
		(rect as TextureRect).texture = have
		LoadingTile.clear_from(rect)
	_covers_waiting = still
	if still.is_empty() and _poll_tree != null and _poll_tree.process_frame.is_connected(_poll_covers):
		_poll_tree.process_frame.disconnect(_poll_covers)
		_poll_tree = null
const NAME_LINE_H := 17
var _cover_h: float = COVER_SIZE.y
var _name_h: int = NAME_BOX_H

func _fit_row(choices: Array) -> void:
	_cover_h = COVER_MIN_H
	var lines: int = 1
	var font: Font = _row.get_theme_default_font() if _row != null else null
	for choice in choices:
		var game: GameData = choice.get("game")
		if game == null:
			continue
		# A cover still on its way counts as the tallest box (see SYNC_COVERS).
		var tex: Texture2D = game.cached_cover() if _lazy else game.cover_image
		if tex == null or tex.get_width() <= 0:
			_cover_h = COVER_SIZE.y
		else:
			_cover_h = maxf(_cover_h, minf(COVER_SIZE.y,
				COVER_SIZE.x * float(tex.get_height()) / float(tex.get_width())))
		if font != null:
			var w: float = font.get_string_size("☠ " + game.display_name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT).x
			lines = maxi(lines, mini(3, int(ceil(w / (COVER_SIZE.x - 8.0)))))
		else:
			lines = 3
	_cover_h = ceilf(_cover_h)
	_name_h = lines * NAME_LINE_H

# The width of the enemy portrait on the hover line under the offering. Its
# HEIGHT is the line's, whatever that turns out to be — and that is the whole
# trick, because it is what makes the portrait FREE.
#
# The overworld is fitted to a 720p window with single-digit pixels to spare
# (test_overworld2's _assert_fits), and the page's worst case — three arcade
# machines under the board — sits within about four of them. A hover row that
# reserved even 30px of height for art blew that budget on its own. So the art
# fills the line instead of setting its height: same page, one more thing on it.
#
# That makes it small, which is the right size anyway. This is an IDENTIFIER for
# a body the player already knows. The exhibit is in the popup the card opens,
# where the enemy has the checklist's own row.
const HOVER_ART := 30.0

# The badge rows on a card: the name, plus two fixed-height flag lines above the
# cover — the Amulet / event flag, and the repeat game's +1 Dash. Everything else
# a card used to carry (the route, the pace, the Temporary Shields, the map, your record
# there, the Bash/Transmute verbs) lives in the popup the card opens.
const BADGE_FONT := 11
const BADGE_LINE := 15               # one line of BADGE_FONT, in px
# The distance line is a point smaller than the badges above it, and for a
# measured reason rather than a stylistic one — see _make_choice_card: at
# BADGE_FONT its longest sentence is 172px against a 160px card and wraps to a
# second line the page has no room for. At 10 it is 156px and stays on one.
const DIST_FONT := 10
# The game's NAME keeps a readable size, in its own fixed box, so a card whose
# title wraps to three lines doesn't sit a line taller than its neighbours.
const NAME_FONT := 13
const NAME_BOX_H := 51               # three lines of NAME_FONT — "Shotgun King:
                                     # The Final Checkmate" needs all three

# One choice = the game's cover art, its name, and — when it is the game the whole
# run is a search for — the Amulet's flag above it. Nothing else: clicking the
# card opens GameChoiceModal, which is where the route, the enemy, the shields and
# the verbs all get said properly, and where the game is actually chosen.
#
# Hover still updates the shared enemy preview under the row, so the offering can
# be read at a glance without opening anything.
# The shop flag's hover: the headline, plus the shelf itself once the player has
# actually been in there. Both come from ShopSystem so this and the popup's shop
# block cannot end up describing the same shelf differently.
func _shop_card_tooltip(node_id: StringName) -> String:
	var lines: Array = [ShopSystem.headline(node_id),
		"You opened a shop here off the shop bar; it stays for the rest of the run."]
	var stock: Array = ShopSystem.stock_lines(node_id)
	if not stock.is_empty():
		lines.append("")
		lines.append_array(stock)
	return "\n".join(lines)


func _make_choice_card(index: int, choice: Dictionary) -> Control:
	var game: GameData = choice["game"]
	# Offered is seen, for the Collection (GameStats.seen).
	if game != null:
		GameStats.mark_seen("game", game.id)
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	card.custom_minimum_size = Vector2(COVER_SIZE.x + 10, 0)

	var amulet: bool = bool(choice["amulet"])
	# A RIFT GAME (docs/rifts-design.md §9) is on the map through a rift, not an
	# influence, and its card says so three ways without adding a row: the flag,
	# the frame, and the swirl behind the cover. Read off the SLOT, so a rift that
	# Transmute has refilled is still drawn as a rift.
	# A RIFT KEY card (§8) is a rift not opened yet, and is drawn as one.
	var keyed: bool = choice.has("rift_key")
	var rift: bool = keyed or RunGraph.is_rift_game(slot_of(choice))
	var accent: Color = UITheme.DANGER if choice["boss"] else (UITheme.GOLD if amulet
		else (UITheme.RIFT if rift else UITheme.type_color(int(game.type))))

	# THE ONE THING that has to be legible without opening anything: this is the
	# game the run ends on. The row is mounted on every card, blank off the Amulet,
	# so the flagged card's cover stays in line with the rest of the offering.
	#
	# There WAS an `✦ EVENT` badge in this row. It marked the handful of dead ends
	# carrying an event, back when placement was hashed onto specific nodes and
	# routing towards one was a decision. An event now fires after every game
	# played, so a badge on every card would say nothing — and the hash it
	# depended on is gone with it, which means there is no longer an honest answer
	# to "which event is at that node" before the run gets there.
	#
	# The SHOP badge (§14) is the row's other tenant. Its colour is deliberately
	# not a gold — see UITheme.SHOP_GREEN — because a gold badge sitting in the
	# Amulet's own slot is the one confusion this row cannot afford.
	#
	# IT SHARES ITS LINE WITH THE ⚡ DASH BADGE below. They were two stacked rows of
	# BADGE_LINE, both blank on most cards, and the page cannot afford a third: the
	# overworld fits a 720p canvas with about two spare pixels on its worst page
	# (a shop under the board — test_overworld2's `_assert_fits`), so the
	# distance line under them had to be paid for out of the badges' own space.
	# Side by side they are 139px of the card's 160 at their widest
	# (`🏆 THE AMULET` + `⚡ +1 DASH`), which is the case that decided this.
	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	badge_row.alignment = BoxContainer.ALIGNMENT_CENTER
	badge_row.custom_minimum_size = Vector2(COVER_SIZE.x, BADGE_LINE)
	card.add_child(badge_row)

	var flag := Label.new()
	if amulet and GameState.carrying_amulet:
		# The Collapse's goal (docs/fracture-design.md §7): arriving is the win.
		flag.text = "🏠 HOME"
		flag.tooltip_text = "Carry the Amulet here and you win the run — you do not play it again."
		flag.add_theme_color_override("font_color", UITheme.GOLD)
	elif amulet:
		flag.text = "🏆 THE AMULET"
		flag.tooltip_text = "Beat this game's goal and you win the run."
		flag.add_theme_color_override("font_color", UITheme.GOLD)
	elif ShopSystem.is_shop(slot_of(choice)):
		# A shop the player opened here (§19.10), and what is left on its shelf
		# once they have stood in it.
		flag.text = "🛒 SHOP"
		flag.tooltip_text = _shop_card_tooltip(slot_of(choice))
		flag.add_theme_color_override("font_color", UITheme.SHOP_GREEN)
	elif keyed:
		var dest: GameData = Data.get_game(StringName(choice["rift_key"]))
		var free: bool = bool(choice.get("free_rift", false))
		flag.text = "🌀 RIFT" if free else "🗝 RIFT"
		flag.tooltip_text = (("%s opens a rift onto %s — no key needed. It leads one way, on to %s."
			% [Locations.current().display_name if Locations.current() != null else "This place",
				game.display_name, dest.display_name if dest != null else String(choice["rift_key"])])
			if free else ("Spend a Rift Key to open a rift onto %s. It leads one way, on to %s."
			% [game.display_name, dest.display_name if dest != null else String(choice["rift_key"])]))
		flag.add_theme_color_override("font_color", UITheme.RIFT)
	elif rift:
		# A rift is never the Amulet nor a shop (both rules of the generator), so
		# the flag's slot is free for it.
		flag.text = "🌀 RIFT"
		flag.tooltip_text = ("%s has no known influence on this map — it came through a rift. "
			% game.display_name) + "A rift never shortens a route; it only widens one."
		flag.add_theme_color_override("font_color", UITheme.RIFT)
	else:
		flag.text = ""
		flag.add_theme_color_override("font_color", UITheme.GOLD)
	flag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	flag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	flag.custom_minimum_size = Vector2(0, BADGE_LINE)
	flag.add_theme_font_size_override("font_size", BADGE_FONT)
	badge_row.add_child(flag)

	# THE SECOND THING that has to be legible without opening anything: a game you
	# have already played this run pays a Dash for going back and beating it
	# (_page.REPEAT_BEAT_DASH). It is the offering's only recurring free charge, and it
	# was only ever stated inside the popup — so the one card on the table that is
	# worth revisiting looked exactly like the ones that aren't. It rides ABOVE the
	# cover, ON the Amulet's flag's own line, because it is a reason to open a card
	# and reasons to open a card belong where the card is being scanned.
	#
	# Like the flag, it is mounted on EVERY card and left blank off a repeat, so one
	# +1 in the offering doesn't knock the other covers out of line.
	var dash_flag := Label.new()
	if bool(choice.get("repeat", false)):
		dash_flag.text = "⚡ +%d DASH" % _page.REPEAT_BEAT_DASH
		dash_flag.tooltip_text = ("You have played %s already this run — go back and beat it and it pays %s."
			% [game.display_name, Plural.count(_page.REPEAT_BEAT_DASH, "Dash charge")])
	else:
		dash_flag.text = ""
	dash_flag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dash_flag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dash_flag.custom_minimum_size = Vector2(0, BADGE_LINE)
	dash_flag.add_theme_font_size_override("font_size", BADGE_FONT)
	dash_flag.add_theme_color_override("font_color", _page.DASH_BLUE)
	badge_row.add_child(dash_flag)

	# 🗝N — HOW MANY PLACES ON THIS CARD'S OPTIMAL ROUTE A RIFT KEY WOULD OPEN A
	# ROAD (owner, 6 Nov 2026: "make sure it's simple"). Only while a key is held,
	# and never on a key card itself; the roads are drawn in the card's popup.
	var key_n: int = 0 if keyed or amulet else key_road_count(slot_of(choice))
	if key_n > 0:
		var key_flag := Label.new()
		key_flag.text = "🗝%d" % key_n
		key_flag.tooltip_text = ("A Rift Key would open a road at %s on this game's route to the Amulet — open the card to see where."
			% [Plural.count(key_n, "place")])
		key_flag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		key_flag.custom_minimum_size = Vector2(0, BADGE_LINE)
		key_flag.add_theme_font_size_override("font_size", BADGE_FONT)
		key_flag.add_theme_color_override("font_color", UITheme.GOLD)
		key_flag.mouse_filter = Control.MOUSE_FILTER_PASS
		badge_row.add_child(key_flag)

	# HOW FAR THAT GAME IS FROM THE AMULET — under the badges, over the art.
	#
	# The start cards have always carried the distance; the cards after them
	# carried only the DIRECTION, and only inside the popup they open
	# (Overworld2.route_note), so the number the whole run is counting down was the
	# one thing the offering never showed. It rides here because it is read while
	# the row of covers is being SCANNED, not after one has been opened.
	#
	# ONE LINE, at DIST_FONT rather than BADGE_FONT: the sentence is 156px at its
	# longest ("20 games away from the Amulet") against a card 160 wide, and at
	# BADGE_FONT it wraps to two — which is 16 more pixels than the page's worst
	# case has to give (see the badge row above). Blank on the Amulet's own card,
	# where the flag a line up has already said it.
	var dist := Label.new()
	dist.text = _page.amulet_distance_text(_page.steps_to_amulet(StringName(choice.get("slot", &""))))
	dist.tooltip_text = "%s is where this run ends." % _page.amulet_name()
	dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dist.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dist.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dist.custom_minimum_size = Vector2(0, BADGE_LINE)
	dist.add_theme_font_size_override("font_size", DIST_FONT)
	dist.add_theme_color_override("font_color", UITheme.GOLD.lerp(UITheme.TEXT, 0.35))
	if keyed:
		# WHERE THE RIFT LEADS, on the same one line: the distance first so a trim
		# eats the end of the destination's name and never the number. Whole in
		# the tooltip and in the popup.
		var dest: GameData = Data.get_game(StringName(choice["rift_key"]))
		var dest_name: String = dest.display_name if dest != null else String(choice["rift_key"])
		var hops: int = _page.steps_to_amulet(slot_of(choice))
		dist.text = ("%d away → %s" % [hops, dest_name]) if hops > 0 else "→ %s" % dest_name
		dist.autowrap_mode = TextServer.AUTOWRAP_OFF
		dist.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		dist.clip_text = true
		dist.custom_minimum_size = Vector2(COVER_SIZE.x, BADGE_LINE)
		dist.tooltip_text = "The rift leads one way, to %s — %s." % [dest_name,
			_page.amulet_distance_text(hops - 1) if hops > 1 else "the Amulet"]
		dist.add_theme_color_override("font_color", UITheme.RIFT)
	card.add_child(dist)

	# NO TOOLTIP. The offering is the one place on the page that does NOT get a
	# hover card: the enemy's portrait and its goal are already written on the
	# hover line under the cards (see show_preview), which is the same read the
	# card would be, and a popup over the covers while the mouse crosses three of
	# them is the noisiest possible way to say it. The cards are for scanning.
	var btn := HoverButton.new()
	btn.custom_minimum_size = Vector2(COVER_SIZE.x, _cover_h)
	# A CARD UNDER AN ARMED VERB IS A TARGET, and it is drawn as one. Bash and
	# Transmute are aimed from the chips below the offering (Overworld2._armed_verb),
	# and while one is up a click on this cover fires it instead of opening the card
	# — so the cards cannot look the way they do when a click means "tell me about
	# this". They wear the verb's own colour at rest, not only on hover.
	#
	# The Amulet is the exception under a Bash, because bashing it is refused (it
	# would destroy the run's goal): it keeps its gold frame and says why on the
	# hover, rather than lighting up as a target that then argues back.
	# Never on the stay-or-return pair (§10): those two cards MOVE the run rather
	# than offering it a game, there is no slot to reshape, and `open_choice` refuses
	# an armed click there — so lighting them as targets would be a promise the click
	# does not keep.
	var armed: StringName = &"" if _page._asking_return() else _page.armed_verb()
	var aimable: bool = armed != &"" and not (armed == &"bash" and amulet)
	# The verb's OWN colour, the one its chip and its prompt are already wearing
	# (Overworld2.BASH_ORANGE / UITheme.ACCENT) — three near-matches would read as
	# three mechanics rather than as one verb pointing at these cards.
	var aim_tint: Color = _page.BASH_ORANGE if armed == &"bash" else UITheme.ACCENT
	var rest_border: Color = UITheme.GOLD if amulet else (UITheme.RIFT if rift else UITheme.BORDER)
	if aimable:
		rest_border = aim_tint
	var frame_n := UITheme.flat(
		aim_tint.lerp(UITheme.BG, 0.82) if aimable else UITheme.BG,
		8, 4, 2 if aimable else 1, rest_border)
	var frame_h := UITheme.flat(UITheme.PANEL_HI, 8, 4, 2, aim_tint if aimable else accent)
	btn.add_theme_stylebox_override("normal", frame_n)
	btn.add_theme_stylebox_override("hover", frame_h)
	btn.add_theme_stylebox_override("pressed", frame_h)
	btn.add_theme_stylebox_override("focus", frame_h)
	# The one place the offering carries a tooltip (see the note above about why it
	# normally does not): while a verb is armed the click means something other than
	# it usually does, and that is worth saying on the thing being clicked.
	if armed == &"bash":
		btn.tooltip_text = ("%s holds the Amulet — it cannot be bashed." % game.display_name
			) if amulet else ("⛏ Bash %s — it leaves the pool for the rest of the run."
			% game.display_name)
	elif armed == &"transmute":
		btn.tooltip_text = "⚗ Transmute %s — this spot plays a different game instead." % game.display_name
	btn.pressed.connect(func(): _page.open_choice(index))
	btn.mouse_entered.connect(func(): show_preview(index))
	btn.mouse_exited.connect(clear_hover_grant)
	# The swirl goes in FIRST so it draws under the cover, and the cover is inset
	# over it by RIFT_RING so it shows as a ring even round art that fills the
	# whole frame (most covers do, so a letterbox alone would hide it).
	if rift:
		btn.add_child(UITheme.rift_backdrop(float(index) * 3.7))
	var cover: Texture2D = game.cached_cover() if _lazy else game.cover_image
	if cover != null or (_lazy and game.cover_path != "" and ResourceLoader.exists(game.cover_path)):
		var art := TextureRect.new()
		art.set_anchors_preset(Control.PRESET_FULL_RECT)
		if rift:
			art.offset_left = RIFT_RING
			art.offset_top = RIFT_RING
			art.offset_right = -RIFT_RING
			art.offset_bottom = -RIFT_RING
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.texture = cover
		if cover == null:
			_ask_cover(art, game)
		UITheme.attach_tier_badge(art, game.id)
		if keyed and not bool(choice.get("free_rift", false)):
			UITheme.attach_key_badge(art)
		btn.add_child(art)
	else:
		btn.text = game.display_name
		btn.add_theme_color_override("font_color", accent)
		if keyed and not bool(choice.get("free_rift", false)):
			UITheme.attach_key_badge(btn)
	card.add_child(btn)

	var name_lbl := Label.new()
	name_lbl.text = ("☠ " if choice["boss"] else (("🏠 " if GameState.carrying_amulet else "🏆 ")
		if amulet else "")) + game.display_name
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.custom_minimum_size = Vector2(COVER_SIZE.x, _name_h)
	name_lbl.add_theme_font_size_override("font_size", NAME_FONT)
	name_lbl.add_theme_color_override("font_color", accent if (choice["boss"] or amulet) else UITheme.TEXT)
	card.add_child(name_lbl)
	return card

# The NODE a choice sits on — its map slot, which a transmuted card keeps while
# it plays a different game — or &"" for the stay-or-return pair, which is not
# an arrival. Everything that belongs to the node rather than the game (its
# shop, whether it is a rift) is read through this.
func slot_of(choice: Dictionary) -> StringName:
	if choice.is_empty() or choice.has("stay"):
		return &""
	var slot := StringName(choice.get("slot", &""))
	if slot == &"":
		var game: GameData = choice.get("game")
		slot = game.id if game != null else &""
	return slot

func show_preview(index: int) -> void:
	if index < 0 or index >= _page._choices.size():
		return
	# A destination card grants no shields — it isn't a game being started (§10).
	_hover_grant = -1 if _page._asking_return() else GameLoop2.shields_for_game(_page._choices[index]["game"])
	_line.text = _hover_line(_page._choices[index])
	_show_hover_art(_page._choices[index])

# The portrait beside the hover line: the body this card would put on the board.
#
# Blank for the stay-or-return pair (they spawn nothing), for a free game with no
# enemy, and under the Runic Dome — the relic hides WHAT is waiting, and a picture
# gives that away far more completely than a name would.
func _show_hover_art(choice: Dictionary) -> void:
	if _art == null or not is_instance_valid(_art):
		return
	var tex: Texture2D = null
	if not choice.is_empty() and not choice.has("stay") and not enemy_hidden(choice):
		tex = _enemy_texture(choice)
	_art.texture = tex
	_art.visible = tex != null

# The mouse left a card: the line stays as a reference, but the grant number and
# the portrait go with the hover, so neither can advertise a game you're not
# pointing at.
func clear_hover_grant() -> void:
	_show_hover_art({})
	if _hover_grant < 0:
		return
	_hover_grant = -1
	_line.text = _preview_idle_text()

# What the hover line says with nothing hovered — which is a different sentence
# when the two cards on the table are the ends of a detour rather than games to
# go and play (§10).
func _preview_idle_text() -> String:
	if _page._asking_return():
		return "[i]The detour is over. Open either game to see the road from it, then take the one you want to carry on from.[/i]"
	# Nothing, with nothing hovered: the title over the cards already says what to
	# do, and a sentence explaining the hover was two lines of the page's tightest
	# column spent on instructions.
	return ""

# The enemy's art (§10.1) for a choice, or null when there's no enemy.
func _enemy_texture(choice: Dictionary) -> Texture2D:
	var e: GoalEnemyData = choice.get("enemy")
	return e.image if e != null else null

# Runic Dome (§7.1): whether this card's enemy is hidden. Only ever true for a
# game being OFFERED — the relic buys a column of board with the routing decision,
# not with the game you are standing on, so the moment a game is committed to its
# enemy is on the board and describes itself like any other.
# The same enemy BY ID (CLAUDE.md: two enemy objects can share one id — a body
# can carry a duplicate() of Data's resource — so `==` on the objects is only
# usually right). Two nulls are not the same enemy.
static func same_enemy(a: Variant, b: Variant) -> bool:
	return a is Resource and b is Resource and StringName(a.get("id")) == StringName(b.get("id"))

func enemy_hidden(choice: Dictionary) -> bool:
	if not GameState.hides_upcoming_enemies():
		return false
	if choice.get("enemy") == null:
		return false
	var landed: Dictionary = GameLoop2.arrival()
	return landed.is_empty() or not same_enemy(landed.get("enemy"), choice.get("enemy"))

# What a hidden card says instead. Named rather than inlined because three
# screens say it (the hover line, the now-playing panel, GameChoiceModal) and
# they must not each invent their own wording for the same blank.
const HIDDEN_ENEMY_TEXT := "something you can't see"

# WHAT THE NODE STANDS UP, said before it exists (§19.1, §19.4).
#
# The bodies are rolled on ARRIVAL, so a card cannot name them — but it must not
# stay quiet either: "how many bodies does this put on the board" is half of what
# the routing decision is about, and a card that showed one enemy and delivered
# two would be lying by omission. So the card promises the COUNT and withholds
# the names.
#
# It used to be THE ESCORT WARNING, and said "one more enemy spawns with it". The
# escort is retired (§19.4): there is no companion, and the count is a property
# of the node rather than of the enemy that happened to be advertised — so
# the line says how many walk on rather than how many come along.
const BODIES_TWO := "⚠ Two bodies walk on — the second is rolled on arrival."
const BODIES_ONE_BOSS := "⚠ A boss of this tier walks on, alone."
const BODIES_NONE := ""
const BODIES_TWO_SHORT := "⚠ 2 bodies"
const BODIES_ONE_SHORT := "⚠ boss"

# How many bodies committing to `choice` stands up: 2 at every game, and the
# Amulet's boss alone (§19.10). The Event and Shop node kinds, which stood none,
# are retired.
#
# -1 means "nothing to say": the stay-or-return card moves the run rather than
# committing it, and a card with no enemy at all is a free game.
func bodies_expected(choice: Dictionary) -> int:
	if choice.is_empty() or choice.has("stay"):
		return -1
	if Data.all_goal_enemies().is_empty():
		return -1
	if slot_of(choice) == &"":
		return -1
	# The Amulet stands its boss alone; every other game stands two (§19.10).
	if slot_of(choice) == GameState.amulet_game_id:
		return 1
	return 2 if choice.get("enemy") != null else -1

# The line for a card: a WARNING while the game is still an offer, and the second
# body's NAME once the game has been committed to and the roll has happened. One
# function, because the offering, the popup and the now-playing panel all have to
# say the same thing about it.
func bodies_note(choice: Dictionary) -> String:
	var landed: Dictionary = GameLoop2.arrival()
	if not landed.is_empty() and same_enemy(landed.get("enemy"), choice.get("enemy")):
		var second: GoalEnemyData = GameLoop2.second_body()
		return "" if second == null else "⚠ %s walked on beside it." % second.display_name
	match bodies_expected(choice):
		2: return BODIES_TWO
		1: return BODIES_ONE_BOSS
		0: return BODIES_NONE
	return ""

# The hover, on ONE line: the enemy this card would put on the board, the goal you
# would be playing for, and the TEMPORARY SHIELDS it hands you. They used to be a slot on
# the HUD that previewed on hover; the HUD has gone, and this is the line that was
# already answering "what is that card" — so the number rides here instead of
# being the last thing keeping a panel alive.
#
# IT DOES NOT REPEAT THE GAME'S NAME. It used to open "Spelunky  →  …", which is
# the one thing on the line the player already has: their mouse is on that game's
# cover, with its title printed under it. The line is one line wide and the goal
# is the half that gets truncated, so the name was being paid for out of the only
# fact here that isn't already on screen. The stay-or-return pair is the exception
# below — there the game IS the answer, so those two keep their names.
func _hover_line(choice: Dictionary) -> String:
	var game: GameData = choice["game"]
	var e: GoalEnemyData = choice.get("enemy")
	if choice.has("stay"):
		return "[b]%s[/b]  ·  [i]%s[/i]" % [game.display_name,
			"stay here and carry on from this game"
			if bool(choice["stay"]) else "head back and carry on from there"]
	var tries: String = "  ·  [color=#%s]🛡 %s[/color]" % [
		_page.SHIELD_BLUE.to_html(false),
		GameState.temp_shields_text(_hover_grant)] if _hover_grant >= 0 else ""
	if e == null:
		return "[i]no enemy — free game[/i]%s" % tries
	# The body count rides even the hidden line: the Dome hides WHAT is waiting, and how
	# many bodies arrive is not part of what it was bought to hide.
	var count: int = bodies_expected(choice)
	var short: String = BODIES_TWO_SHORT if count == 2 else (BODIES_ONE_SHORT if count == 1 else "")
	var bodies_chip: String = "  ·  [color=#%s]%s[/color]" % [
		UITheme.DANGER.to_html(false), short] if short != "" else ""
	# Under the Runic Dome there is no enemy line to give: the goal is the enemy's,
	# so hiding the name and quoting the goal would give the whole thing away.
	if enemy_hidden(choice):
		return "[i]%s[/i]%s%s" % [HIDDEN_ENEMY_TEXT, bodies_chip, tries]
	var kind: String = "[color=#e0b020]☠ [/color]" if choice["boss"] else ""
	return "%s[b]%s[/b]  ·  %s%s%s" % [
		kind, e.display_name, _goal_line(_preview_entry(choice)), bodies_chip, tries]

# The goal with its ADD-ONS COLOURED IN PLACE (§13) — red for a condition a status
# added to it, green for one offered (a way out, a bonus).
#
# The other two screens that draw these give each add-on an indented row of its own
# (UITheme.addon_row); this one cannot, because it is one line under a cover and
# the goal is already the half of it that gets truncated. So it keeps the sentence
# `goal_text_for` writes and tints the clauses inside it, which is the same
# distinction in the room there is to draw it: the words that make the goal harder
# are red wherever the player meets them.
func _goal_line(entry: Dictionary) -> String:
	var line: String = GameLoop2.entry_goal(entry)
	for addon in GameLoop2.goal_addons_for(entry):
		# The bonus stays off this line, as it always has — `goal_text_for` never
		# carried it, because it is not part of what the goal asks.
		if String(addon["kind"]) == "bonus":
			continue
		line += "  [color=#%s]%s %s[/color]" % [
			UITheme.addon_color(bool(addon["required"])).to_html(false),
			addon["joiner"], addon["text"]]
	return line

# The board entry to read a `choice`'s goal line off (§13). Once the card has been
# taken, that is the live body it put on the board, statuses and all. For an
# OFFERED card there is no body yet — but the player's own clauses tax every
# enemy's goal, so the preview is built against a bare stand-in rather than
# falling back to the unmodified stem: what a card will actually cost you is part
# of the routing decision, not a surprise waiting on the report step.
func _preview_entry(choice: Dictionary) -> Dictionary:
	var landed: Dictionary = GameLoop2.arrival()
	if not landed.is_empty() and same_enemy(landed.get("enemy"), choice.get("enemy")):
		return landed
	return {"enemy": choice.get("enemy"), "statuses": {}}


# How many games on `slot`'s optimal route would deal a Rift Key card
# (GameChoiceModal.key_roads), for the card's 🗝 count. 0 without a key.
func key_road_count(slot: StringName) -> int:
	if GameState.keys <= 0 or slot == &"":
		return 0
	var amulet: StringName = GameState.goal_game_id()
	if amulet == &"":
		return 0
	var data: Dictionary = RunGraph.shortest_path_dag(slot, amulet)
	return GameChoiceModal.key_roads(data, int(_page.offer_count())).size()
