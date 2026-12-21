class_name Keywords
extends RefCounted

# KEYWORDS — the Slay-the-Spire-style dropdown that hangs off a piece of text
# (docs/games-first-redesign.md §17).
#
# An item or a scroll describes what it does in the player's own vocabulary:
# "Gain +3 Burn", "Bombs Apply the Fire Tile", "Apply the Landmine Unit to a
# random empty Tile". Every capitalised noun in those sentences is a MECHANIC with
# rules of its own, and the sentence has no room to carry them. So the card names
# the thing and the keyword strip underneath says what the thing is.
#
# ONE REGISTRY for all four kinds — statuses, tile effects, units and the plain
# rules of the `keywords` sheet (docs/text-pass.md §0) — because
# from the reader's side they are one question ("what is that?"), and four
# registries would be four places for the answer to go stale. Each kind already
# owns its own words (`StatusData.tooltip_for`, `TileEffectData.tooltip_for`,
# `UnitData.tooltip_for`, `KeywordData.text`), so this file finds the mentions
# and hands the writing back to the content.
#
# Usage — one call, after the description label is in the tree:
#
#     Keywords.attach(text_column, item.description)
#
# It adds nothing at all when the text names no keyword, so it is safe to call on
# every card rather than only the ones that were expected to need it.

# One keyword found in a piece of text.
#   id      the content id
#   kind    &"status" | &"tile" | &"unit" | &"rule"
#   name    what it is called, as the chip reads
#   text    the hover body, built by the content itself
#   icon    art, when the content has some

# --- finding them ----------------------------------------------------------

# Every keyword `text` mentions, in the order the CATALOG lists them rather than
# the order the sentence does — so two cards naming the same pair of keywords show
# them in the same order, and the strip is somewhere the eye can learn.
#
# Matching is on the display name, case-insensitively, at WORD BOUNDARIES: "Fire"
# must not light up inside "Fireball", and "Burn" must not light up inside
# "Burning Blood" (which is a relic, and a real one). A name that is a substring
# of a longer keyword's name loses to it, so "Fire Tile" wins over "Fire" where
# both would match the same span.
static func found_in(text: String) -> Array:
	var out: Array = []
	if text.strip_edges() == "":
		return out
	var haystack: String = text.to_lower()
	var catalog: Array = _catalog()
	# Every (alias, entry) pair, longest alias first. Each match CLAIMS its span,
	# and a later, shorter alias only matches text no longer alias has claimed —
	# so "Gain +1 Temporary Shield" is a Temporary Shield and not also a Shield,
	# while "a Temporary Shield and a Shield" is both.
	var pairs: Array = []
	for i in catalog.size():
		for alias in catalog[i]["aliases"]:
			if String(alias) != "":
				pairs.append([String(alias).to_lower(), i])
	pairs.sort_custom(func(a, b) -> bool: return a[0].length() > b[0].length())
	var claimed: PackedByteArray = PackedByteArray()
	claimed.resize(haystack.length())
	var hit: Dictionary = {}
	for pair in pairs:
		if _claim(haystack, pair[0], claimed):
			hit[pair[1]] = true
	for i in catalog.size():
		if hit.has(i):
			out.append(catalog[i])
	return out

# Does `haystack` (already lowercased) contain `needle` as a whole word? Godot's
# String has no word-boundary search, so this walks the finds and checks what sits
# either side of each — the alternative is a RegEx compiled per lookup, which is a
# lot of machinery for "is the next character a letter".
static func _mentions(haystack: String, needle: String) -> bool:
	var none: PackedByteArray = PackedByteArray()
	none.resize(haystack.length())
	return _claim(haystack, needle.to_lower(), none)

# `_mentions`, counting only finds that overlap nothing in `claimed`, and marking
# each find it counts as claimed. True when there was at least one.
static func _claim(haystack: String, low: String, claimed: PackedByteArray) -> bool:
	if low == "":
		return false
	var any: bool = false
	var at: int = haystack.find(low)
	while at >= 0:
		var after: int = at + low.length()
		var before_ok: bool = at == 0 or not _is_word_char(haystack[at - 1])
		var after_ok: bool = after >= haystack.length() or not _is_word_char(haystack[after])
		if before_ok and after_ok and not _overlaps(claimed, at, after):
			for k in range(at, after):
				claimed[k] = 1
			any = true
		at = haystack.find(low, at + 1)
	return any

static func _overlaps(claimed: PackedByteArray, from: int, to: int) -> bool:
	for k in range(from, to):
		if claimed[k] != 0:
			return true
	return false

static func _is_word_char(c: String) -> bool:
	var low: String = c.to_lower()
	return (low >= "a" and low <= "z") or (c >= "0" and c <= "9") or c == "_"

# The registry itself: every status, tile effect and unit in the catalog, with the
# names a sentence might call it by.
#
# A tile effect answers to "Fire" and to "Fire Tile", and a unit to "Landmine" and
# "Landmine Unit", because the sheet's prose uses both — "Bombs Apply the Fire
# Tile" and "the fire will go away" are the same thing named two ways, and a strip
# that only recognised one of them would be a strip that worked on half the cards.
static func _catalog() -> Array:
	var out: Array = []
	for status in Data.all_statuses():
		out.append({
			"id": status.id, "kind": &"status", "name": status.display_name,
			"aliases": [status.display_name],
			"icon": Cosmetics.status_art(status),
		})
	for tile in Data.all_tiles():
		out.append({
			"id": tile.id, "kind": &"tile", "name": "%s Tile" % tile.display_name,
			"aliases": ["%s tile" % tile.display_name, tile.display_name],
			"icon": tile.image,
		})
	for unit in Data.all_units():
		out.append({
			"id": unit.id, "kind": &"unit", "name": "%s Unit" % unit.display_name,
			"aliases": ["%s unit" % unit.display_name, unit.display_name],
			"icon": unit.image,
		})
	# The plain RULES (the `keywords` sheet, docs/text-pass.md §0): Shield,
	# Charge, Unmovable... rules with no content row of their own to explain them.
	for keyword in Data.all_keywords():
		var aliases: Array = [keyword.display_name]
		aliases.append_array(Array(keyword.aliases))
		out.append({
			"id": keyword.id, "kind": &"rule", "name": keyword.display_name,
			"aliases": aliases, "icon": keyword.icon,
		})
	return out

# The hover body for one entry, asked of the content rather than assembled here.
# Stacks are quoted at 1, since a card describes the mechanic rather than a
# particular application of it.
#
# A status is described from BOTH SIDES. It used to quote the player's, on the
# reasoning that the player-side reading is the one they can act on — but a status
# is authored independently per side and the two are routinely opposites (§13.1).
# Staff of Flame reads "Apply +3 Burn to a target enemy", and the strip under it
# was explaining the obligation Burn puts on YOU: not a short version of the
# answer, the wrong half of it. `tooltip_both` prints one side when the other is
# inert and labels them when both do something.
static func describe(entry: Dictionary) -> String:
	match StringName(entry.get("kind", &"")):
		&"status":
			var status: StatusData = Data.get_status(entry["id"])
			return status.tooltip_both(1) if status != null else ""
		&"tile":
			var tile: TileEffectData = Data.get_tile(entry["id"])
			return tile.tooltip_for() if tile != null else ""
		&"unit":
			var unit: UnitData = Data.get_unit(entry["id"])
			return unit.tooltip_for() if unit != null else ""
		&"rule":
			var keyword: KeywordData = Data.get_keyword(entry["id"])
			return keyword.text() if keyword != null else ""
	return ""

# --- drawing them ----------------------------------------------------------

# The strip's own colour. Deliberately the dim text colour rather than a hue of
# its own: a keyword chip is a footnote, and a card that already carries a rarity
# tint, a charge bar and a tag line does not need a fifth colour competing for the
# eye. The hover is where the information is.
const CHIP_TEXT := Color(0.72, 0.74, 0.80)

# Add the keyword strip for `text` to `host`, and return how many chips it added
# (0 when the text names nothing, in which case `host` is untouched). Safe to call
# on any card, which is the point — a description that grows a keyword later grows
# the strip with it, without the card having to be edited.
static func attach(host: Control, text: String, centered: bool = false) -> int:
	var found: Array = found_in(LiveNumbers.plain(text))
	if host == null or found.is_empty():
		return 0
	var strip := HFlowContainer.new()
	strip.name = "KeywordStrip"
	# Under a centred description (a card on the loot table) the chips centre too.
	if centered:
		strip.alignment = FlowContainer.ALIGNMENT_CENTER
	strip.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
	strip.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)
	for entry in found:
		strip.add_child(chip(entry))
	host.add_child(strip)
	return found.size()

# The text to scan for a piece of loot: what it does, plus a curse card's
# KEYWORDS (docs/loot-passives.md §18), which its sheet keeps in their own column
# rather than in the sentence.
static func loot_text(entry: Dictionary) -> String:
	var text: String = LootSystem.description(entry, true, true)
	var curse: CardData = GameState.curse_def(entry)
	if curse != null:
		text += "\n" + " ".join(curse.keywords)
	var tagged: Array = of_tags(LootPassives.def_for(entry))
	if not tagged.is_empty():
		text += "\n" + " ".join(tagged)
	return text

# The keywords a piece IS by its sheet row's tags, whether its sentence says them
# or not: a trinket tagged `food` is Food (Bag Lunch, the owner 21 Dec 2026), one
# tagged `structure` a Structure. Any tag that names a keyword counts.
static func of_tags(def: Resource) -> Array:
	var out: Array = []
	if def == null or not ("tags" in def):
		return out
	for tag in def.get("tags"):
		var keyword: KeywordData = Data.get_keyword(StringName(String(tag)))
		if keyword != null and not out.has(keyword.display_name):
			out.append(keyword.display_name)
	return out

# One keyword chip: its art, its name, and the content's own words on hover.
static func chip(entry: Dictionary) -> Control:
	var wrap := PanelContainer.new()
	# PASS, not STOP: the chip still shows its hover, and a click on it still
	# reaches what it sits on (a smelter or loot-table card is a Button).
	wrap.mouse_filter = Control.MOUSE_FILTER_PASS
	wrap.tooltip_text = describe(entry)
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.PANEL, 6, 5, 1, UITheme.BORDER))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(row)
	var icon: Texture2D = entry.get("icon")
	if icon != null:
		row.add_child(UITheme.crisp_tex(icon, 16))
	var label := Label.new()
	label.text = String(entry.get("name", ""))
	label.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	label.add_theme_color_override("font_color", CHIP_TEXT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	return wrap

# --- inside a hover card ---------------------------------------------------
#
# A HOVER CARD closes the moment the mouse moves, so a chip inside one can never
# be hovered. The owner (20 Dec 2026): when the player rests on a hover card for
# REVEAL_DELAY seconds, smaller cards explaining its keywords appear below it.
# The quick read on the way past stays short, and the explanation is there for
# whoever stops to read.

const REVEAL_DELAY := 3.0
# A keyword card's text width: a little narrower than the hover card above it
# (HoverCard.WRAP), so the stack reads as footnotes hanging off it.
const CARD_WRAP := 230.0

# `card` with the keyword cards for `text` hidden beneath it, shown REVEAL_DELAY
# seconds after it enters the tree. Returns `card` itself, untouched, when the
# text names no keyword — so it is safe on any hover.
static func with_delayed_cards(card: Control, text: String) -> Control:
	var found: Array = found_in(LiveNumbers.plain(text))
	if card == null or found.is_empty():
		return card
	var root := VBoxContainer.new()
	root.name = "KeywordHover"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	root.add_child(card)
	var box := VBoxContainer.new()
	box.name = "KeywordCards"
	box.visible = false
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	for entry in found:
		box.add_child(small_card(entry))
	root.add_child(box)
	# A Timer NODE, a child of the hover, so it goes when the hover goes. A tree
	# timer outlives a hover closed before the delay, and fires into a freed node.
	var timer := Timer.new()
	timer.name = "KeywordDelay"
	timer.one_shot = true
	timer.autostart = true
	timer.wait_time = REVEAL_DELAY
	timer.timeout.connect(reveal.bind(root))
	root.add_child(timer)
	return root

# Show the keyword cards under a hover built by `with_delayed_cards`, and grow
# the tooltip's window to fit them: Godot sizes a tooltip once, when it opens.
static func reveal(root: Control) -> void:
	if root == null or not is_instance_valid(root):
		return
	var box: Control = root.get_node_or_null("KeywordCards")
	if box == null or box.visible:
		return
	box.visible = true
	var window: Window = root.get_window() if root.is_inside_tree() else null
	if window != null and window != root.get_tree().root:
		window.reset_size()

# One keyword as a small card: its art and name, then what it means.
static func small_card(entry: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.BG_DEEP, 0.985), 6, 8, 1, UITheme.BORDER))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_NONE)
	panel.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	col.add_child(head)
	var icon: Texture2D = entry.get("icon")
	if icon != null:
		head.add_child(UITheme.crisp_tex(icon, 16))
	var title := Label.new()
	title.text = String(entry.get("name", ""))
	title.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	title.add_theme_color_override("font_color", UITheme.TEXT)
	head.add_child(title)
	var body := Label.new()
	body.text = describe(entry)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(CARD_WRAP, 0)
	body.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	body.add_theme_color_override("font_color", CHIP_TEXT)
	col.add_child(body)
	return panel
