class_name PackStrip
extends RefCounted

# The pack, as a STRIP of small tokens above the board rather than a list of
# named rows beside it. A run ends up carrying a dozen relics and a dozen named
# rows is a column taller than the battlefield; at 34px a whole pack is two rows
# of art. The name, the rarity, what it does and how to fire it all move into the
# tooltip, which is where they were being read from anyway.
#
# An ACTIVE (USABLE / CHARGED) token is the button: clicking it fires the item
# when it can fire, and it wears a gold ring to say so. Passive and triggered
# items are just art. Actives are locked while a game is being reported — the
# report step is mid-resolve, so firing an item there would land between "played
# the game" and "said what happened".
#
# Split out of Overworld2 (docs/performance-backlog.md §1). It owns the strip's
# CONTENTS and nothing else: the page still owns the container it fills, still
# decides when to rebuild, and still owns the reading card a token opens —
# ItemInfoCard is a page-level modal, not strip furniture. Everything a token
# does on click goes back through one of the page's public verbs (`use_item`,
# `open_item_card`), which is what keeps the existing tests working through the
# move.
#
# `_page` is the Overworld2 that owns this strip, typed loosely because
# Overworld2 names PackStrip and two class_names that name each other are a
# cyclic reference Godot resolves badly.
var _page: Node = null
var _box: Control = null

const ITEM_TOKEN := 34
# Height of the Use button / charge battery that sits above an active item's tile.
# 12, down from 14 (the owner, 18 Nov 2026: shorter, then "a tiny more" back), in the tight face (UITheme.tight_font).
const ITEM_USE_H := 12

func _init(page: Node, box: Control) -> void:
	_page = page
	_box = box

# Redraw the whole strip. `reporting` is passed in rather than read off the page
# because it is the page's phase to know — the strip only needs the one bit of it
# (an active item cannot be fired mid-report).
func rebuild(reporting: bool) -> void:
	if _box == null or not is_instance_valid(_box):
		return
	_page._clear(_box)
	# RELICS ONLY. Scrolls used to ride this strip beside them, which was right
	# while a scroll or two was all the loot in the game; pills and a per-game drop
	# made nine pieces ordinary (§4.3), and nine more tiles in a strip is a second
	# inventory wearing the first one's clothes. Loot has its own window now, opened
	# from the toggle at the end of this row.
	if GameState.inventory.is_empty() and GameState.smelted_loot.is_empty():
		# "No relics yet", not "nothing carried": this strip is relics only, and
		# the loot bar right under it says what it is.
		_box.add_child(_empty_note("no relics yet"))
		return
	# IDENTICAL RELICS SHARE A TILE (see `stacks`) — during a pick too. A pick for
	# one takes any copy with a click; a pick for several counts them on the tile
	# with a CountStepper (`_item_token`, OwnedPick.set_count). It used to split the
	# stack back into a tile per copy, which at 40 copies was 40 tiles to click.
	for group in stacks(GameState.inventory):
		_box.add_child(_item_token(group[0], reporting, group.size(), group))
	# …and the pieces a Smelter took out of the pack, which work like relics now
	# (docs/loot-passives.md §16). Shown here because this is where relics are;
	# they have nothing to press, so they are art and a hover.
	for entry in GameState.smelted_loot:
		_box.add_child(_smelted_token(entry))

# IDENTICAL RELICS SHARE ONE TILE, with a ×N on it (the owner, 5 Dec 2026: "stack
# identical ones with a ×N count"). Every copy is still its own item in the pack —
# each pays, counts and is destroyed on its own — so this is how the strip DRAWS
# them, and nothing else. It is what made a long Duplicator run readable, and
# cheap: 3,226 items were 3,226 tiles, half a second to build on every repaint.
#
# Only copies with nothing of their own to show are identical. An item stays its
# own tile when it has:
#   * a charge bar (CHARGED) — each copy charges on its own, and a stack would
#     hide every bar but one;
#   * a counter (incremental) — each copy counts on its own (ItemData.counter_value);
#   * an upgrade or a downgrade (upgrade_level) — it is a different item now.
# A Padding's "+3" worth is the same on every copy, so a stack of them wears one.
#
# A USABLE relic with NO charge stacks too (the owner, 11 Dec 2026: "yes we can
# stack those" — IV Bag, War Paint, Whetstone). Its Use button is always ready,
# so a stack's one button loses nothing: it fires the first copy, and a copy
# that runs out of uses leaves the stack one smaller. The uses LEFT are part of
# the key, so a War Paint with its use spent never shares a tile with a fresh one
# (none can today — a spent one-use relic is gone — but a 3-use one could).
static func stack_key(item: ItemData) -> String:
	if item.is_charged():
		return ""
	if item.upgrade_level != 0 or item.is_incremental():
		return ""
	if item.kind == ItemData.ItemKind.USABLE:
		return "%s|uses:%d" % [String(item.id), item.max_uses]
	return String(item.id)

# `items` as [[item, …], …]: each identical set together, in the order its first
# copy was taken; everything with an empty `stack_key` alone.
static func stacks(items: Array) -> Array:
	var out: Array = []
	var at: Dictionary = {}
	for it in items:
		if not (it is ItemData):
			continue
		var key: String = stack_key(it)
		if key == "":
			out.append([it])
		elif at.has(key):
			(out[at[key]] as Array).append(it)
		else:
			at[key] = out.size()
			out.append([it])
	return out

# WHICH THINGS A PICKER MAY COUNT AS ONE (CountStepper; the owner, 5 Dec 2026): a
# key two things share only when nothing tells them apart, so taking either is
# the same answer. "" for a thing that is never grouped. Here beside `stack_key`
# because it is the same idea widened, and so "identical" means one thing on the
# strip and in LootUseModal's lists:
#   * a relic: `stack_key` — no charge bar, counter or upgrade, since each of
#     those is a copy's own (a usable relic with no charge counts by uses left);
#   * a piece of pack loot: every field but WHERE it sits, and never a weapon (each
#     carries its own uid, charges and roll). Two Injury cards share a key; a
#     Cleave and a Cleave +1 do not;
#   * an evolution's candidate ({kind, item} or {kind, entry}): what it wraps.
# Anything else (an enemy on the board) is its own row.
const PLACE_KEYS := ["pack_slot", "rot", "pack_cells"]

static func identical_key(thing) -> String:
	if thing is ItemData:
		var key: String = stack_key(thing)
		return "" if key == "" else "item:" + key
	if not (thing is Dictionary):
		return ""
	var d: Dictionary = thing
	if d.has("kind") and (d.has("item") or d.has("entry")):
		return identical_key(d.get("item") if d.has("item") else d.get("entry"))
	if d.is_empty() or d.has("uid") or LootSystem.is_weapon(d):
		return ""
	var keys: Array = d.keys().filter(func(k): return not PLACE_KEYS.has(String(k)))
	keys.sort_custom(func(a, b): return String(a) < String(b))
	var parts := PackedStringArray()
	for k in keys:
		parts.append("%s=%s" % [k, d[k]])
	return "loot:" + ";".join(parts)

# `things` as [[thing, …], …] by `identical_key`, each set in the order its first
# one came; a thing with no key alone. `stacks`, for anything a picker lists.
static func group_identical(things: Array) -> Array:
	var out: Array = []
	var at: Dictionary = {}
	for t in things:
		var key: String = identical_key(t)
		if key == "":
			out.append([t])
		elif at.has(key):
			(out[at[key]] as Array).append(t)
		else:
			at[key] = out.size()
			out.append([t])
	return out

# One item in the pack: the art tile, with its FIRING control above it when the
# item has one. Reading and spending are deliberately separate gestures — clicking
# the tile opens the item's card (§ItemInfoCard), and only the control above it
# ever spends a charge, so inspecting an item can't cost you one. `held` is how
# many identical copies the tile stands for, and `group` those copies (`stacks`).
#
# A USABLE item gets a plain Use button. A CHARGED item gets a battery: one
# rectangle per charge, filling as it recharges, and at full it becomes the same
# Use button — so the bar answers "how long until I can" and "can I now" in the
# same strip of pixels.
#
# DURING A PICK FOR SEVERAL, a stack the pick can take wears a CountStepper where
# a Use button would sit ("-  2  +"), and its tile is chosen when any of it is.
# A click on the tile adds one copy, or puts them all back once no more fit
# (OwnedPick.click_group) — a single relic's toggle, for a stack.
func _item_token(item: ItemData, reporting: bool, held: int = 1, group: Array = []) -> Control:
	var copies: Array = group if not group.is_empty() else [item]
	var tint: Color = UITheme.item_color(item)
	var active: bool = item.kind == ItemData.ItemKind.USABLE or item.is_charged()
	var ready: bool = active and GameState.can_fire_item(item) and fires_while_reporting(item, reporting)

	# Bottom-aligned so every art tile sits on one baseline whether or not the item
	# above it grew a Use button — a ragged row of tiles reads as a bug.
	var col := HoverBox.new()
	col.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	col.size_flags_vertical = Control.SIZE_SHRINK_END
	# The whole column answers the hover, not only the art tile — the Use button
	# and the battery override it with their own, so every pixel of an item says
	# something rather than the gap above the tile saying nothing.
	var card: Dictionary = item_hover(item, active, ready, reporting)
	if held > 1:
		card["subtitle"] = "%s  ·  ×%d held" % [card.get("subtitle", ""), held]
	HoverCard.attach(col, card)
	# A PICK UNDER WAY (OwnedPick.gd) makes the strip part of the answer: a relic it
	# can take is ringed in its colour and chosen by a click, the rest dim, and
	# nothing fires until it is answered.
	var pick = _page.owned_pick() if _page.has_method("owned_pick") else null
	if active and pick == null:
		col.add_child(_item_fire_control(item, ready, reporting, held))

	var tile := HoverPanel.new()
	var border: Color = UITheme.GOLD if ready else tint.lerp(UITheme.BG, 0.45)
	var fill: Color = tint.lerp(UITheme.BG, 0.86)
	var border_w: int = 2 if ready else 1
	var pickable: bool = pick != null and copies.any(func(it): return pick.candidate_for(it) != null)
	if pickable and pick.need > 1 and pick.group_candidates(copies).size() > 1:
		var stepper := CountStepper.make(pick.count_in(copies), pick.room_in(copies),
			pick.accent, ITEM_USE_H)
		stepper.name = "PickCount"
		stepper.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var chosen_copies: Array = copies
		# Deferred: the answer redraws the strip this stepper is part of.
		stepper.changed.connect(func(n: int): pick.set_count.call_deferred(chosen_copies, n))
		col.add_child(stepper)
	if pickable:
		var chosen: bool = pick.count_in(copies) > 0
		border = pick.accent
		border_w = 3 if chosen else 2
		if chosen:
			fill = pick.accent.lerp(UITheme.BG, 0.45)
	elif pick != null:
		col.modulate = Color(1, 1, 1, 0.35)
	tile.add_theme_stylebox_override("panel",
		UITheme.flat(fill, 5, 3, border_w, border))
	HoverCard.attach(tile, card)
	tile.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	col.add_child(tile)

	var stack := Control.new()
	stack.custom_minimum_size = Vector2(ITEM_TOKEN, ITEM_TOKEN)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(stack)
	var art := UITheme.crisp_tex(item.image, ITEM_TOKEN)
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(art)
	var badge: Control = _counter_badge(item)
	if badge == null:
		badge = scaling_badge(item)
	if badge != null:
		stack.add_child(badge)
	if held > 1:
		stack.add_child(count_badge(held))

	var target_item: ItemData = item
	var target_copies: Array = copies
	tile.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			if pickable:
				# Deferred: the choice redraws the strip this tile is part of.
				pick.click_group.call_deferred(target_copies)
			elif pick == null:
				_page.open_item_card(target_item))
	return col

# A smelted piece: its pack art on a relic tile, in the Smelter's colour, with a
# hover saying what it is and what it does.
func _smelted_token(entry: Dictionary) -> Control:
	var accent := Color(1.0, 0.7, 0.35)
	var tile := HoverPanel.new()
	tile.size_flags_vertical = Control.SIZE_SHRINK_END
	tile.add_theme_stylebox_override("panel",
		UITheme.flat(accent.lerp(UITheme.BG, 0.86), 5, 3, 1, accent.lerp(UITheme.BG, 0.45)))
	HoverCard.attach(tile, {
		"title": LootSystem.display_name(entry),
		"subtitle": "Smelted  ·  works like an item",
		"accent": accent,
		"art": LootPassives.art_for(LootPassives.def_for(entry)),
		"lines": [LootSystem.description(entry, true, true)],
		"keywords": true,
	})
	var art := UITheme.crisp_tex(LootPassives.art_for(LootPassives.def_for(entry)), ITEM_TOKEN)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(art)
	return tile

# An INCREMENTAL relic's counter, drawn in the bottom-right corner of its own art
# — Slay the Spire's relic counters, in the same corner and for the same reason:
# the number belongs to the picture of the thing, so a row of relics can be read
# in one glance without any of them growing a caption.
#
# Just the number it is ON, not "2/3". The threshold is what the item's text says
# and does not change; the count is the only part that moves, and a fraction
# doubles the pixels to say the same thing. Returns null for everything that is
# not incremental, which is almost every item.
#
# A ROUND PIP THAT HANGS OFF THE CORNER, not a plate sitting on the picture. It
# was a rounded rectangle of 10px text inside a 3px content margin and a 1px
# border — about 20px tall on a 34px tile, so the badge covered better than half
# the height of the thing it was a footnote to, and the digit sat high in its own
# plate because a Label's line box is taller than its glyph.
#
# Three changes, one intent — let the art be the art:
#   * a CIRCLE (COUNTER_PIP across, radius half of it) rather than a rectangle,
#     which is the shape a count wants and the same shape the tier badge over a
#     cover uses, so the two read as one language;
#   * SMALLER — the padding is gone and the pip is sized outright, so it is the
#     glyph plus a hairline rather than the glyph plus 8px of plate;
#   * LOWER AND FURTHER RIGHT — pushed COUNTER_HANG past the art's corner so it
#     overhangs into the tile's own padding instead of standing on the picture.
#     The tile does not clip, and the hang is smaller than the tile's margin, so
#     nothing lands outside the panel or on the neighbouring item.
#
# The digit is centred in both axes rather than left to the Label's baseline,
# which is what "the number sits too high" was.
#
# Public in spirit — the drop modal and the shop shelf draw the same tiles — but
# they show TEMPLATES, whose counter is always 0, so only the pack calls it.
const COUNTER_PIP := 14
const COUNTER_HANG := 3

func _counter_badge(item: ItemData) -> Control:
	var spec: Dictionary = item.incremental_spec()
	if spec.is_empty():
		return null
	var count: int = maxi(0, item.counter_value)
	var wrap := PanelContainer.new()
	wrap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	wrap.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	wrap.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# The overhang. PRESET_BOTTOM_RIGHT pins both offsets to the parent's corner;
	# moving them positive walks the pip down and right, out past the art.
	wrap.offset_right = COUNTER_HANG
	wrap.offset_bottom = COUNTER_HANG
	# A pip is round whatever is in it, so it is square until a two-digit count
	# needs the width — then it grows sideways into a capsule of the same height
	# rather than getting taller.
	wrap.custom_minimum_size = Vector2(COUNTER_PIP, COUNTER_PIP)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Its own dark plate rather than bare text on the art: item art is 852 games'
	# worth of colours and a naked glyph is illegible over half of them.
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.WELL, 0.92), COUNTER_PIP / 2, 0, 1, UITheme.GOLD))
	var label := Label.new()
	label.text = str(count)
	label.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	label.add_theme_color_override("font_color", UITheme.GOLD)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(label)
	return wrap

# A SCALING relic's worth right now, in the same corner pip as a counter: Padding
# at 25 Gold reads "+3", in Health's red, because what it gives moves with the
# purse and the player should not have to do the sum (the owner, 20 Nov 2026).
# Its hover says it in words (`scaling_line`). null for anything that does not
# scale, or scales to nothing — a +0 pip on every relic would be noise.
static func scaling_badge(item: ItemData) -> Control:
	var now: Dictionary = GameState.scaling_now(item)
	if now.is_empty():
		return null
	var stat: String = String(now.keys()[0])
	var amount: int = int(now[stat])
	if amount == 0:
		return null
	var accent: Color = UITheme.DANGER if stat == "max_hp" else UITheme.GOLD
	var wrap := PanelContainer.new()
	wrap.name = "ScalingBadge"
	wrap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	wrap.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	wrap.grow_vertical = Control.GROW_DIRECTION_BEGIN
	wrap.offset_right = COUNTER_HANG
	wrap.offset_bottom = COUNTER_HANG
	wrap.custom_minimum_size = Vector2(COUNTER_PIP, COUNTER_PIP)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.WELL, 0.92), COUNTER_PIP / 2, 0, 1, accent))
	var label := Label.new()
	label.text = "%+d" % amount
	label.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	label.add_theme_color_override("font_color", accent)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(label)
	return wrap

# HOW MANY COPIES a stacked tile stands for (`stacks`): "×3" in the same round pip
# as a counter, but in the TOP-right corner and in plain text colour. The bottom-
# right belongs to the item's own number (a counter, a scaling worth), which a
# stack of Paddings still wears; the top-right is free on a stacked tile, since
# nothing with a Use button or a charge bar ever stacks.
static func count_badge(held: int) -> Control:
	var wrap := PanelContainer.new()
	wrap.name = "CountBadge"
	wrap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	wrap.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	wrap.offset_right = COUNTER_HANG
	wrap.offset_top = -COUNTER_HANG
	wrap.custom_minimum_size = Vector2(COUNTER_PIP, COUNTER_PIP)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Room at the sides, unlike the counter's: "×3" is two glyphs, and with none the
	# × ran into the rim of the round end.
	var plate: StyleBoxFlat = UITheme.flat(Color(UITheme.WELL, 0.92), COUNTER_PIP / 2, 0, 1,
		UITheme.TEXT_DIM)
	plate.content_margin_left = UITheme.GAP_TIGHT
	plate.content_margin_right = UITheme.GAP_TIGHT
	wrap.add_theme_stylebox_override("panel", plate)
	var label := Label.new()
	label.text = "×%d" % held
	label.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	label.add_theme_color_override("font_color", UITheme.TEXT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(label)
	return wrap

# The same in words, for the hover: "Giving +3 Max Health right now." "" for a
# relic that does not scale.
const SCALED_STAT_NAMES := {"max_hp": "Max Health"}

static func scaling_line(item: ItemData) -> String:
	# Only the relic you OWN gives anything: the shop shelf and the drop modal
	# draw templates through the same hover, and those are giving nothing yet.
	if not GameState.inventory.has(item):
		return ""
	var now: Dictionary = GameState.scaling_now(item)
	var parts: Array = []
	for stat in now.keys():
		parts.append("%+d %s" % [int(now[stat]),
			String(SCALED_STAT_NAMES.get(stat, String(stat).capitalize()))])
	return "" if parts.is_empty() else "Giving %s right now." % ", ".join(parts)

# CAN THIS ITEM FIRE WHILE A GAME IS IN PLAY? Every active used to be held back
# until the game had been reported, which is right for a USABLE consumable — those
# want a combat or an event around them (GameState.can_use_items) and there is
# neither while the player is off playing the real thing.
#
# It was wrong for a CHARGED active, and wrong in the way that shows: a full bar
# is the game telling you the thing is ready, and the strip then refused to fire
# it and offered "finish reporting this game first" as the reason. D6, Staff of
# Flame and Mom's Bottle of Pills are all charged, and all three do something the
# player wants precisely WHILE the board is live — a Scramble before the next
# offering, a Burn on the body walking toward them, a pill in hand for the run
# ahead. A charge that cannot be spent when it is full is a charge that is
# permanently one game behind.
#
# So a full bar means ready, on every screen. Nothing about the charge economy
# changes: it still empties on firing and refills on the same hooks.
#
# AND IT WAS WRONG FOR AN OVERWORLD ACTIVE for the same reason. `overworld_usable`
# marks an item whose effect needs the MAP — Ride the Bus moves the run, the Wand
# of Wishing hands you any item in the game — and the map is mounted throughout a
# game being played. Holding those back until the game was reported meant the one
# item in the pack that can get you OFF a game you cannot beat was refused for
# exactly as long as you were stuck on it, with "finish reporting this game first"
# as the reason. A teleport out of a game in play is a real move now
# (Overworld2.arrive_at_game escapes the game and lands you in the next one), and
# the Wand is most wanted while the board is closing, so both fire from here.
static func fires_while_reporting(item: ItemData, reporting: bool) -> bool:
	return item.is_charged() or item.overworld_usable or not reporting

# The control above an active item's tile. Full charge (or a Usable item, which
# has none) reads "Use" and fires; a partial charge is the battery, showing how
# many beats are left before it does.
# `copies`: how many identical relics the tile stands for (a stack of usable
# relics with no charge, `stack_key`) — the button fires ONE of them.
func _item_fire_control(item: ItemData, ready: bool, reporting: bool, copies: int = 1) -> Control:
	if ready:
		var btn := Button.new()
		# OVERCHARGED (the Battery, docs/loot-passives.md §23): a bar holding two
		# uses' worth says so on the button, since the meter only ever shows below
		# full and this is the one place a held second use could be seen.
		var held: int = item.current_charge / item.max_charge() if item.is_charged() else 1
		btn.text = "Use ×%d" % held if held > 1 else "Use"
		btn.custom_minimum_size = Vector2(ITEM_TOKEN + 6, ITEM_USE_H)
		btn.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
		btn.add_theme_font_override("font", UITheme.tight_font())
		btn.add_theme_stylebox_override("normal",
			UITheme.flat(Color(UITheme.GO_FILL, 0.95), 4, 0, 1, UITheme.GO_RIM))
		btn.add_theme_stylebox_override("hover",
			UITheme.flat(UITheme.GO_FILL_HI, 4, 0, 1, UITheme.GO_RIM_HI))
		for state in ["pressed", "focus", "disabled"]:
			btn.add_theme_stylebox_override(state,
				UITheme.flat(UITheme.GO_FILL_HI, 4, 0, 1, UITheme.GO_RIM_HI))
		btn.add_theme_color_override("font_color", Color(0.6, 1.0, 0.8))
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.tooltip_text = "Use %s" % item.display_name + (
			" — overcharged, %d uses held" % held if held > 1 else "") + (
			" — one of the %d held" % copies if copies > 1 else "")
		var target_item: ItemData = item
		btn.pressed.connect(func(): _page.use_item(target_item))
		# Hovered, it lights what it would act on in the pack, or wears a red ✕
		# when there is nothing (UseTargets: Whetstone, War Paint, Smelter).
		UseTargets.attach(btn, func(): return UseTargets.for_item(target_item), null)
		return btn
	if item.is_charged():
		# `reporting` no longer holds a full bar back (see fires_while_reporting), so
		# the battery here is only ever a PARTIAL charge and says nothing about the
		# report step.
		return _charge_battery(item, false)
	# A Usable item that can't fire right now (mid-report) — the slot stays, greyed,
	# so the row doesn't reflow the moment a game is picked up.
	var idle := Button.new()
	idle.text = "Use"
	idle.disabled = true
	idle.custom_minimum_size = Vector2(ITEM_TOKEN + 6, ITEM_USE_H)
	idle.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	idle.add_theme_font_override("font", UITheme.tight_font())
	# Its own plates with no padding, like the live one's: the theme's padded plate
	# stood a dark Use 25px tall over the art.
	for state in ["normal", "disabled", "hover", "pressed", "focus"]:
		idle.add_theme_stylebox_override(state,
			UITheme.flat(UITheme.PANEL, 4, 0, 1, UITheme.BORDER))
	idle.tooltip_text = "Finish reporting this game first."
	return idle

# A charged item's meter: one rectangle per charge, filled left to right. Isaac's
# active-item bar turned on its side — the shape answers "how many beats left"
# without reading a number, and it sits where the Use button will be so the swap
# at full charge is the same strip changing state rather than a new control.
func _charge_battery(item: ItemData, reporting: bool) -> Control:
	var maxc: int = maxi(1, item.max_charge())
	var have: int = clampi(item.current_charge, 0, maxc)
	var wrap: Control = battery(have, maxc, Vector2(ITEM_TOKEN + 6, ITEM_USE_H))
	wrap.tooltip_text = "%s — %d/%d charged%s" % [item.display_name, have, maxc,
		"; finish reporting this game to use it" if reporting else ""]
	return wrap

# The meter on its own, so a WEAPON in the pack (LootGrid._weapon_button) wears the
# same battery an item does rather than a "2/3" chip of its own.
static func battery(have: int, maxc: int, box: Vector2) -> PanelContainer:
	maxc = maxi(1, maxc)
	have = clampi(have, 0, maxc)
	var wrap := PanelContainer.new()
	wrap.name = "Battery"
	wrap.custom_minimum_size = box
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.BG, 0.9), 2, 2, 1, UITheme.BORDER))
	var cells := HBoxContainer.new()
	cells.add_theme_constant_override("separation", UITheme.GAP_NONE)
	cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(cells)
	for i in range(maxc):
		var seg := PanelContainer.new()
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.custom_minimum_size = Vector2(3, box.y - 6)
		var filled: bool = i < have
		seg.add_theme_stylebox_override("panel", UITheme.flat(
			UITheme.GOLD.lerp(UITheme.BG, 0.15) if filled else Color(UITheme.PANEL_HI, 0.9),
			1, 0, 0))
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cells.add_child(seg)
	return wrap

# Everything the old named row said, in the tooltip the token carries.
# The hover model for a carried item: the condensed version of the card its click
# opens (ItemInfoCard). Its art, its name in its class colour, what it does, and
# — for an active item — whether it can be fired right now, which is the one fact
# about a relic that changes what you do in the next second.
#
# Static, and named for the thing rather than for the tooltip, because the shop's
# shelf and the drop modal describe the same items and should come through here
# without needing a strip to ask. Overworld2.item_hover forwards to it.
static func item_hover(item: ItemData, active: bool, ready: bool, reporting: bool) -> Dictionary:
	var sub: String = UITheme.item_class_name(item)
	if item.is_charged():
		sub += "  ·  %d/%d charged" % [item.current_charge, item.max_charge()]
	var counter: Dictionary = item.incremental_spec()
	if not counter.is_empty():
		sub += "  ·  %d/%d" % [item.counter_value, int(counter["every"])]
	var note: String = ""
	if active:
		if ready:
			note = "▸ Click the tile above to use it."
		elif item.is_charged():
			note = "▸ Charging."
		elif reporting and not fires_while_reporting(item, reporting):
			# Only when the REPORT is what is holding it. An overworld active fires
			# mid-game now, so a Ride the Bus that cannot press is being refused for
			# some other reason and must not blame the game in play for it.
			note = "▸ Report this game first."
	var lines: Array = [LootSystem.item_text(item, true)]
	# ECHO CHAMBER NAMES WHAT IT IS HOLDING (§4.3). Its description says "the last
	# 3 Loot you used" and the hover is where "which three" belongs — a relic that
	# changes what spending loot MEANS is unreadable while the three are invisible.
	# The card its click opens draws them with art; this is the fast version.
	if int(item.echo_loot) > 0:
		lines.append(_echo_line(item))
	var scaled: String = scaling_line(item)
	if scaled != "":
		lines.append(scaled)
	return {
		"title": item.display_name,
		"subtitle": sub,
		"accent": UITheme.item_color(item),
		"art": item.image,
		"lines": lines,
		"note": note,
		"keywords": true,
	}

# The remembered loot, newest first — the order the echoes fire in.
static func _echo_line(item: ItemData) -> String:
	var memory: Array = LootSystem.used_memory()
	if memory.is_empty():
		return "Holding: nothing used yet."
	var names: Array = []
	for i in range(memory.size() - 1, maxi(0, memory.size() - maxi(1, int(item.echo_loot))) - 1, -1):
		names.append(LootSystem.display_name(memory[i]))
	return "Holding: %s." % ", ".join(PackedStringArray(names))

# The dim "there's nothing here" line the strip shows when the pack is empty.
func _empty_note(text: String) -> Label:
	var l := Label.new()
	l.text = "  (%s)" % text
	l.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	l.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
	return l
