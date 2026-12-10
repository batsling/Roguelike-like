class_name LootPassives
extends RefCounted

# THE PACK'S PASSIVES (docs/loot-passives.md) — which pieces of carried loot are
# working from their slot right now, and what each one does.
#
# Two kinds carry a passive: every TRINKET, and the CARDS whose line opens
# "Passive:". Neither is spent. Each sits in a cell of the 3x3 and answers hooks
# from there, the way a relic answers them from the shelf — and that likeness is
# the whole implementation. A passive piece is handed to the relic runner
# (`GameState.fire_run_item_triggers`, `_recompute_item_bonuses`) as a
# RELIC-SHAPED SOURCE: an ItemData built once per definition, carrying the
# piece's triggers, stat grants and status grants. So `gold_gained: 25% chance
# gain_hp 1` on a Bloody Penny is resolved by the same lines that resolve Dragon
# Fruit, Luck steers its roll the same way, and nothing about hooks, gates or
# effects had to be written twice.
#
# WHAT A RELIC DOES NOT HAVE, AND LOOT DOES, IS A PLACE. The pack is a grid you
# arrange, and a piece can read its neighbours (§2): Blueprint does whatever the
# piece to its RIGHT does. Adjacency is asked of `neighbour_slot`, in pack SLOTS
# (what the player sees), never array indices (pickup order) — see
# GameState.loot_layout for why those are two different numbers.
#
# WHAT RIDES ON THE PACK ENTRY, not on the shared definition:
#   counter        — Rocket's growing payout (`bump`, `gain_gold plus=counter`).
#                    Read off the SOURCE piece, so a Blueprint copying a Rocket
#                    pays what that Rocket pays; bumped only by the source itself,
#                    so the copy never grows it twice.
#   once_game      — {hook: game serial} for `once_per_game` triggers, kept on the
#                    FIRING piece, so a Blueprint copying Trading Card has its own
#                    once-a-game and does not spend the original's.
# An entry is a Dictionary saved as-is with the pack, so both survive a save.

# Which way a copier looks. Only "right" is authored (Blueprint).
const DIRECTIONS := {"right": Vector2i(1, 0), "left": Vector2i(-1, 0),
	"up": Vector2i(0, -1), "down": Vector2i(0, 1)}
# The four directions a quarter turn CLOCKWISE apart — how a turned piece's
# authored direction becomes the one it faces (docs/loot-passives.md §2).
const TURNS := ["right", "down", "left", "up"]

# EVERY PIECE CAN BE TURNED, as bags can, and a turn is saved on the piece as
# `rot` (quarter turns clockwise). For most pieces it is only the picture; for a
# piece that reads a neighbour it is WHICH neighbour: a Blueprint turned once
# copies the piece below it, as a directional item does in Backpack Battles.
static func turned(dir: String, rot: int) -> String:
	var at: int = TURNS.find(dir)
	if at < 0:
		return dir
	return String(TURNS[posmod(at + rot, 4)])

# THE DIRECTION A PIECE ACTS IN, if it acts on a neighbour at all — the first of
# `directions`, for the callers that only ever meant a copier's one arrow.
static func direction(entry) -> String:
	var all: Array = directions(entry)
	return String(all[0]) if not all.is_empty() else ""

# THE DIRECTIONS A PIECE ACTS IN, turned the way it is carried — the one question
# every surface asks to draw a piece's ARROWS (LootGrid.DirArrow), so a new piece
# that reads a neighbour gets its arrows by answering here. Two rules today: a
# copier's `copy_neighbour` (Blueprint), and the `dirs` of a weapon aura
# (`weapon_stun`: Whetstone, the Hero swords; `weapon_retrigger`: Duplicator).
# It only ever said Blueprint's, so every other directional piece went unmarked.
static func directions(entry) -> Array:
	var def: Resource = def_for(entry)
	var out: Array = []
	if def == null:
		return out
	var copy: String = facing(entry, def)
	if copy != "":
		out.append(copy)
	var rot: int = int(entry.get("rot", 0)) if entry is Dictionary else 0
	for aura_key in ["weapon_stun", "weapon_retrigger"]:
		var aura = def.get(aura_key)
		if not (aura is Dictionary):
			continue
		for d in (aura as Dictionary).get("dirs", []):
			var dir: String = turned(String(d), rot)
			if DIRECTIONS.has(dir) and not out.has(dir):
				out.append(dir)
	# Roof: the structures it counts are BELOW it, turned with it (§21).
	if structure_counts_of(def).has("structures_below"):
		var below: String = turned("down", rot)
		if not out.has(below):
			out.append(below)
	return out

# The direction the piece in `entry` copies, turned the way it is carried, or ""
# for a piece that copies nothing.
static func facing(entry, def: Resource) -> String:
	var dir: String = copies(def)
	if dir == "" or not (entry is Dictionary):
		return dir
	return turned(dir, int(entry.get("rot", 0)))

# Relic-shaped stand-ins, one per definition. Keyed by "<type>/<id>". The triggers
# they carry are read-only at runtime (all per-piece state is on the entry), so one
# shared proxy per definition is safe.
static var _proxies: Dictionary = {}


# --- what a piece is ------------------------------------------------------------

# The definition behind a carried piece if it is a PASSIVE one, or null.
static func def_for(entry) -> Resource:
	if not (entry is Dictionary):
		return null
	var id := StringName(entry.get("id", ""))
	match String(entry.get("type", "")):
		"trinket":
			return Data.get_trinket(id)
		"card":
			var c: CardData = Data.get_card(id)
			return c if c != null and c.is_passive() else null
		"weapon":
			# A WEAPON WITH A PASSIVE works from its slot as well as being swung
			# (docs/loot-passives.md §12): the Hero swords' aura, King Bomber's gold.
			var w: WeaponData = Data.get_weapon(id)
			return w if w != null and w.is_passive() else null
	return null

# Whether the piece is one that is NEVER USED — it only works from its slot. A
# weapon is never that, passive or not: it has a swing.
static func is_passive(entry) -> bool:
	var def: Resource = def_for(entry)
	return def != null and not (def is WeaponData)

# Does this piece work by copying a neighbour rather than on its own?
static func copies(def: Resource) -> String:
	if def == null:
		return ""
	return String(def.get("copy_neighbour"))


# --- where it is ----------------------------------------------------------------

# The slot `dir` of `slot`, or -1 when the pack has no cell there. Asked of the
# CELLS the player sees (GameState.pack_cells), not of slot arithmetic: a bag
# attached to the right of the 3x3 puts real cells to the right of its last column,
# and a Blueprint there copies across into the bag (docs/loot-passives.md §6) —
# adjacency is a fact about the grid, as it is in Backpack Battles, whichever bag a
# cell belongs to. Nothing wraps: past the edge of the pack there is nothing.
static func neighbour_slot(slot: int, dir: String) -> int:
	var step: Vector2i = DIRECTIONS.get(dir, Vector2i.ZERO)
	if step == Vector2i.ZERO or slot < 0 or slot >= GameState.loot_capacity():
		return -1
	return GameState.pack_slot_at(GameState.pack_cell_of(slot) + step)

# LINK CABLE (docs/loot-passives.md §15): with one owned, every piece in the pack
# counts as touching every other, in EVERY direction — the directional rules
# included. So a Whetstone (up and down) reaches every weapon, a food is beside
# every other food, Stankus' Toothpick counts every food in the pack, and a
# Blueprint copies every passive (`copied`). Each rule that reads a neighbour asks
# this first and, when it answers true, stops asking the grid: `adjacent_pieces`,
# `copied`, `_works_on` here and `WeaponSystem.aura_targets`. `neighbour_slot`
# itself stays the grid's answer, because the grid is still the grid — a dragged
# piece lands where it is dropped, and a Blueprint is still USED as the piece it
# actually faces (`usable_copy`).
static func linked() -> bool:
	return GameState.links_loot()

# Every piece in the pack (indices), each once, in slot order.
static func carried() -> Array:
	var out: Array = []
	for index in GameState.loot_layout():
		if int(index) >= 0 and int(index) < GameState.loot_items.size() and not out.has(int(index)):
			out.append(int(index))
	return out


# --- what is working right now --------------------------------------------------

# Every passive at work in the pack, in slot order (a piece covering several cells
# is read once, at its anchor):
#   {item: ItemData proxy, entry: the piece doing the firing (live pack row),
#    source: the piece whose passive it is (live row; == entry unless copying),
#    copy: bool, slot: int}
#
# A COPIER RESOLVES THROUGH A CHAIN, as Balatro's Blueprint does: a Blueprint
# whose right neighbour is another Blueprint copies whatever THAT one copies. The
# walk stops at the first piece with a passive of its own, at the edge, at a piece
# with no passive (nothing to copy — the copier does nothing), or on a cycle.
#
# KEPT UNTIL THE PACK CHANGES (the test bot, 10 Dec 2026). The stat recompute, the
# pack's statuses and the ready-food check each ask this on every change to the
# pack, and the recompute asks it on every relic taken too: ~1.3 ms on a pack of
# 167 pieces in 45 bags, and a Calling Bell taken with 127 Ultra Duplicators asked
# it about 1,300 times (10 s of a frozen game, with the rest). The answer is a
# function of the pieces (contents and order), the bags, the smelted pieces and
# the Link Cable, so it is kept against their hash — AND against the pieces
# themselves, by identity: a row points at its live pack entry, and a load swaps
# every entry for an equal one that hashes the same. The array handed out is a
# copy; the rows in it are shared, and nothing writes to a row (a write goes to
# its `entry`, which is the live piece).
static var _active_rows: Array = []
static var _active_key: int = 0
static var _active_held: Array = []

static func active() -> Array:
	var key: int = [GameState.loot_items, GameState.pack_bags, GameState.smelted_loot,
		linked()].hash()
	if key != _active_key or not _same_pieces(_active_held):
		_active_rows = _build_active()
		_active_key = key
		_active_held = [GameState.loot_items.duplicate(), GameState.pack_bags.duplicate(),
			GameState.smelted_loot.duplicate()]
	return _active_rows.duplicate()

# Whether `held` ([loot_items, pack_bags, smelted_loot], shallow copies) still holds
# exactly the pack's pieces, in order and by identity.
static func _same_pieces(held: Array) -> bool:
	if held.size() != 3:
		return false
	var now: Array = [GameState.loot_items, GameState.pack_bags, GameState.smelted_loot]
	for k in range(3):
		var a: Array = held[k]
		var b: Array = now[k]
		if a.size() != b.size():
			return false
		for i in range(a.size()):
			if not is_same(a[i], b[i]):
				return false
	return true

static func _build_active() -> Array:
	var out: Array = []
	var layout: Array = GameState.loot_layout()
	for slot in range(layout.size()):
		out.append_array(_rows_at(slot, layout))
	# THE BAGS THAT DO SOMETHING (docs/loot-passives.md §6), after the pieces. A
	# bag is not in a slot — it is slots — so `slot` is -1 and `bag` is its index in
	# `pack_bags`, which is what the `if_in_bag` gate compares a spent piece's slot
	# against. Its row in `pack_bags` is the entry, so a once-a-game claim or an
	# every-N count rides it and is saved with it. Nothing copies a bag.
	for i in range(GameState.pack_bags.size()):
		var bag = GameState.pack_bags[i]
		var bdef: BagData = GameState.bag_def(bag)
		if bdef == null or not bdef.is_passive():
			continue
		out.append({"item": proxy(bdef), "def": bdef, "entry": bag, "source": bag,
			"copy": false, "slot": -1, "copier": bdef, "bag": i})
	# THE SMELTED PIECES (Smelter, docs/loot-passives.md §16), last. Off the grid,
	# so `slot` is -1 like a bag's, and nothing copies one. Its entry still rides
	# its counts and claims, so a smelted food keeps counting where it left off.
	for e in GameState.smelted_loot:
		var sdef: Resource = def_for(e)
		if sdef == null:
			continue
		out.append({"item": proxy(sdef), "def": sdef, "entry": e, "source": e,
			"copy": false, "slot": -1, "copier": sdef, "smelted": true})
	return out

# The rows `active()` has for the piece anchored on `slot` (none for a slot that
# is empty or is not a piece's anchor). One piece's share of the whole pack's
# answer, for a question about that piece alone (`kill_progress`).
static func _rows_at(slot: int, layout: Array) -> Array:
	var out: Array = []
	var index: int = int(layout[slot]) if slot >= 0 and slot < layout.size() else -1
	if index < 0 or index >= GameState.loot_items.size():
		return out
	if layout.find(index) != slot:
		return out
	var entry = GameState.loot_items[index]
	var def: Resource = def_for(entry)
	if def == null:
		return out
	# A copier under Link Cable runs EVERY passive in the pack, one row each,
	# and each row is `linked` so its counts and once-a-game claims are kept
	# apart (`count_key`): two copied foods are two counts, not one.
	var is_linked: bool = copies(def) != "" and linked()
	for src in copied(slot, layout):
		out.append({"item": proxy(src["def"]), "def": src["def"],
			"entry": entry, "source": src["entry"],
			# is_same, not ==: Dictionaries compare by VALUE, and two Goat Hoofs picked
			# up the same way are equal rows that are still two pieces.
			"copy": not is_same(src["entry"], entry), "slot": slot, "copier": def,
			"linked": is_linked})
	return out

# What the piece in `slot` actually does: {def, entry} of the passive it runs, or
# {} when it runs nothing. A plain passive answers with itself; a copier walks.
#
# BLUEPRINT COPIES ANY LOOT, not only passives (docs/loot-passives.md §2): it copies
# the TEXT of the piece it points at. So a walk that ends on a piece you USE — a
# scroll, a pill, a potion, a card, a wand — answers {usable: that entry}, and the
# Blueprint is then a piece with a Use button that does what that piece does and
# is spent doing it (`usable_copy`, LootSystem.use_loot).
static func resolve(slot: int, layout: Array = []) -> Dictionary:
	var lay: Array = layout if not layout.is_empty() else GameState.loot_layout()
	var seen: Dictionary = {}
	var at: int = slot
	while at >= 0 and at < lay.size() and not seen.has(at):
		seen[at] = true
		var index: int = int(lay[at])
		if index < 0 or index >= GameState.loot_items.size():
			return {}
		var entry = GameState.loot_items[index]
		var def: Resource = def_for(entry)
		if def == null:
			# Nothing passive here. Reached THROUGH a copier it is the thing copied; the
			# walk's own start never answers this way (it is asked only of copiers).
			# A WEAPON IS NOT COPIED AS A SWING: it is aimed and charged, and a
			# Blueprint has neither. A weapon with a passive is copied as that passive
			# (the branch below); one with none gives a copier nothing.
			if at != slot and entry is Dictionary and not LootSystem.is_bag(entry) \
					and String(entry.get("type", "")) != "weapon":
				return {"usable": entry}
			return {}
		var dir: String = facing(entry, def)
		if dir == "":
			return {"def": def, "entry": entry}
		at = neighbour_slot(at, dir)
	return {}

# THE PASSIVES THE PIECE IN `slot` RUNS, as [{def, entry, index}] — one for a
# plain passive (itself) or a copier on the grid (what its chain ends on), none
# when it runs nothing. UNDER LINK CABLE a copier runs every passive in the pack
# that is not itself a copier: every piece is to its right, so it is beside every
# one of them, and another Blueprint adds nothing a Blueprint does not already
# copy (it would only be the same list again).
static func copied(slot: int, layout: Array = []) -> Array:
	var lay: Array = layout if not layout.is_empty() else GameState.loot_layout()
	if slot < 0 or slot >= lay.size():
		return []
	var me: int = int(lay[slot])
	if me < 0 or me >= GameState.loot_items.size():
		return []
	var mine = GameState.loot_items[me]
	if copies(def_for(mine)) != "" and linked():
		var out: Array = []
		for index in carried():
			if index == me:
				continue
			var entry = GameState.loot_items[index]
			var def: Resource = def_for(entry)
			if def != null and copies(def) == "":
				out.append({"def": def, "entry": entry, "index": index})
		return out
	var src: Dictionary = resolve(slot, lay)
	if not src.has("def"):
		return []
	var at: int = me
	if not is_same(src["entry"], mine):
		var found: int = GameState.loot_index_of(src["entry"])
		if found >= 0:
			at = found
	return [{"def": src["def"], "entry": src["entry"], "index": at}]

# Where an `every=N` count or a once-a-game claim is kept on the firing piece. A
# row a Link Cable copier runs is one of SEVERAL on the same Blueprint, so its key
# names the passive it runs; every other row keeps the plain key it always had,
# which is what keeps an old save's counts where they were.
static func count_key(base: String, row: Dictionary) -> String:
	if not bool(row.get("linked", false)) or row.get("def") == null:
		return base
	return "%s@%s" % [base, String(row["def"].get("id"))]

# The piece a copier in `slot` is copying, as a display name, or "" for nothing.
# What the pack's hover card says under a Blueprint. Under Link Cable it is every
# passive it runs, and the piece it faces when that is one you use.
static func copying_name(slot: int) -> String:
	var src: Dictionary = resolve(slot)
	var names: Array = []
	var lay: Array = GameState.loot_layout()
	var me: int = int(lay[slot]) if slot >= 0 and slot < lay.size() else -1
	if me >= 0 and me < GameState.loot_items.size() \
			and copies(def_for(GameState.loot_items[me])) != "" and linked():
		for c in copied(slot):
			names.append(String(c["def"].get("display_name")))
	elif src.has("def"):
		names.append(String(src["def"].get("display_name")))
	if src.has("usable"):
		names.append(LootSystem.display_name(src["usable"]))
	return ", ".join(PackedStringArray(names))

# THE PIECE A COPIER AT `index` WOULD BE USED AS — a copy of the usable piece it
# points at, stripped of where that one sits — or {} when the piece at `index` is
# not a copier, or copies a passive (which it runs from its slot) or nothing.
static func usable_copy(index: int) -> Dictionary:
	if index < 0 or index >= GameState.loot_items.size():
		return {}
	var entry = GameState.loot_items[index]
	if copies(def_for(entry)) == "":
		return {}
	var slot: int = GameState.loot_slot_of(index)
	if slot < 0:
		return {}
	var src: Dictionary = resolve(slot)
	if not src.has("usable"):
		return {}
	var out: Dictionary = (src["usable"] as Dictionary).duplicate(true)
	out.erase("pack_slot")
	out.erase("pack_cells")
	out.erase("rot")
	return out

# Is the piece at `index` one the player USES rather than one that works from its
# slot? Every non-passive piece, and a Blueprint copying one.
static func is_usable_at(index: int) -> bool:
	if index < 0 or index >= GameState.loot_items.size():
		return false
	var entry = GameState.loot_items[index]
	if not (entry is Dictionary) or LootSystem.is_bag(entry):
		return false
	return not is_passive(entry) or not usable_copy(index).is_empty()

# The relic-shaped stand-in for a definition, built once.
static func proxy(def: Resource) -> ItemData:
	var key: String = "%s/%s" % [def.get_script().get_global_name(), def.get("id")]
	var cached = _proxies.get(key)
	if cached is ItemData:
		return cached
	var it := ItemData.new()
	it.id = StringName("loot_%s" % def.get("id"))
	it.display_name = String(def.get("display_name"))
	it.kind = ItemData.ItemKind.PASSIVE
	it.triggers = (def.get("triggers") as Array).duplicate(true)
	it.stat_bonuses = (def.get("stat_bonuses") as Dictionary).duplicate(true)
	it.status_bonuses = (def.get("status_bonuses") as Dictionary).duplicate(true)
	it.image = art_for(def)
	_proxies[key] = it
	return it

# The picture a passive shows when it fires (the toast) — its face in the pack.
static func art_for(def: Resource) -> Texture2D:
	if def is TrinketData:
		return load_trinket_art(def)
	if def is BagData:
		return load_bag_art(def)
	if def is CardData:
		return CardSystem.art_texture({"type": "card", "id": def.id}, true)
	if def is WeaponData:
		return load_weapon_art(def)
	return null

static func load_weapon_art(w: WeaponData) -> Texture2D:
	if w == null:
		return null
	var path: String = "res://images2.0/weapons/%s.png" % w.art_file()
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D

static func load_bag_art(b: BagData) -> Texture2D:
	if b == null:
		return null
	var path: String = "res://images2.0/bags/%s.png" % b.art_file()
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D

static func load_trinket_art(t: TrinketData) -> Texture2D:
	if t == null:
		return null
	var path: String = "res://images2.0/trinkets/%s.png" % t.art_file()
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


# --- the rules read by total ------------------------------------------------------
#
# Two passives are not an answer to a hook but a RULE the run consults at one
# moment: Barricade (`bank_shields`, asked as a game resolves) and Echo Form
# (`echo_first_loot`, asked as a piece is spent). Each is read off every working
# piece, so a Blueprint beside one counts as another.

# The pieces at work whose passive carries `field`, as active() rows.
static func holders(field: String) -> Array:
	return active().filter(func(p): return _rule(p["def"], field) != 0)

# `field` summed over every working piece (a bool counts as 1).
static func total(field: String) -> int:
	var n: int = 0
	for p in active():
		n += _rule(p["def"], field)
	return n

# One piece's value for a rule, 0 when its kind has no such field. NOT every kind
# declares every rule: `gold_debt` is a card's alone (the trinket generator refuses
# it), so a trinket, weapon or bag answers `get("gold_debt")` with null — and
# `int(null)` is an error that ended the whole sum at 0. That is how a Credit Card
# stopped working the moment a trinket went into the pack beside it, and why every
# shop repaint logged the same error (found by the play bot, 4 Dec 2026).
static func _rule(def: Resource, field: String) -> int:
	var v = def.get(field) if def != null else null
	if v == null:
		return 0
	return int(v)

# The working piece that makes `status_id`'s missed bill deal no damage (Gecko Gi's
# `harmless_statuses`, §17), as an active() row — {} when nothing does. Asked by
# GameLoop2 as the bill lands, and by the checklist so the row can say so first.
static func warding(status_id: StringName) -> Dictionary:
	for p in active():
		var list = p["def"].get("harmless_statuses")
		if list is PackedStringArray and (list as PackedStringArray).has(String(status_id)):
			return p
	return {}

# Toast a held rule that just did something, as the piece that did it — a
# Blueprint copying the rule fires as itself, like every other copy.
static func announce(row: Dictionary, line: String) -> void:
	var def: Resource = row["copier"] if bool(row.get("copy", false)) else row["def"]
	var who: ItemData = proxy(def)
	var label: String = who.display_name
	if bool(row.get("copy", false)):
		label = "%s (%s)" % [who.display_name, String(row["def"].get("display_name"))]
	Notifications.notify("%s: %s" % [label, line], Color(0.85, 0.9, 0.7), who.image, label)


# --- food: triggers that come round sooner beside other food (§11) --------------
#
# A piece tagged `food` in its sheet row (Backpack Battles' "triggers faster for
# each different food beside it") has the ENEMY-DEFEAT requirement of each of its
# `enemy_killed every=N` triggers lowered by one for every DIFFERENT food touching
# it, never below 1. "Touching" is any cell of its footprint sharing a side with
# any cell of the other's, so a 2x1 has six neighbours. "Different" is by id, and
# a piece's own kind does not count: a Garlic beside a Garlic is not a second food.
# A Blueprint copying a food is that food, for itself and for its neighbours.

# The food a piece is (its passive's id, a copier's copied one), or &"" for none.
static func food_id_at(index: int) -> StringName:
	var ids: Array = food_ids_at(index)
	return ids[0] if not ids.is_empty() else &""

# Every food a piece is: one for a food or a Blueprint copying one, several for a
# Blueprint under Link Cable copying several, none for anything else.
# `layout` is GameState.loot_layout(), handed in by a caller asking about many
# pieces (`adjacent_foods`) so the pack is laid out once for all of them.
static func food_ids_at(index: int, layout: Array = []) -> Array:
	var lay: Array = layout if not layout.is_empty() else GameState.loot_layout()
	var slot: int = lay.find(index)
	if slot < 0:
		return []
	var out: Array = []
	for c in copied(slot, lay):
		var def = c["def"]
		if def is TrinketData and (def as TrinketData).is_food() and not out.has(def.id):
			out.append((def as TrinketData).id)
	return out

# The pieces (indices) sharing a side with any cell of the piece at `index` — or,
# under Link Cable, every other piece in the pack.
static func adjacent_pieces(index: int) -> Array:
	if linked():
		var all: Array = carried()
		if not all.has(index):
			return []
		all.erase(index)
		return all
	var layout: Array = GameState.loot_layout()
	var out: Array = []
	for slot in range(layout.size()):
		if int(layout[slot]) != index:
			continue
		for dir in DIRECTIONS.keys():
			var n: int = neighbour_slot(slot, dir)
			if n < 0:
				continue
			var other: int = int(layout[n])
			if other >= 0 and other != index and not out.has(other):
				out.append(other)
	return out

# The different foods beside the piece at `index`, as ids — each once, its own
# kind never. `mine` is the food asking, when the piece is several (a Blueprint
# under Link Cable copying a Garlic and a Carrot asks once as each).
#
# EVERY PIECE'S FOODS ARE WORKED OUT ONCE A PACK (the test bot, 10 Dec 2026). Under
# Link Cable every piece is beside every other, so this asked each of them what
# food it is — a copier walk apiece, ~1 ms on a pack of 167 — and the pack asks
# this twice for every food each time it changes (`_note_ready_foods`). The
# answer is a function of the pieces, the bags and the Link Cable, so it is kept
# against their hash: food ids by index, which no reassigned entry can leave stale.
static var _foods_key: int = 0
static var _foods_known: bool = false
static var _foods_of: Dictionary = {}

static func adjacent_foods(index: int, mine: StringName = &"") -> Array:
	var foods: Dictionary = _pack_foods()
	if mine == &"":
		var own: Array = foods.get(index, [])
		mine = own[0] if not own.is_empty() else &""
	var out: Array = []
	for other in adjacent_pieces(index):
		for f in foods.get(other, []):
			if f != mine and not out.has(f):
				out.append(f)
	return out

# index -> food_ids_at(index), for every piece in the pack (see above).
static func _pack_foods() -> Dictionary:
	var key: int = [GameState.loot_items, GameState.pack_bags, linked()].hash()
	if not _foods_known or key != _foods_key:
		var layout: Array = GameState.loot_layout()
		_foods_of = {}
		for i in range(GameState.loot_items.size()):
			_foods_of[i] = food_ids_at(i, layout)
		_foods_key = key
		_foods_known = true
	return _foods_of

# THE N A TRIGGER ACTUALLY COUNTS TO, for the active() row `row` firing it: the
# authored `every`, less one per different adjacent food when the passive is a
# food and the hook is a defeated enemy. Floors at 1.
static func every_for(trig: Dictionary, row: Dictionary) -> int:
	var n: int = int(trig.get("every", 0))
	if n <= 1 or row.is_empty() or String(trig.get("on", "")) != "enemy_killed":
		return n
	var def = row.get("def")
	if not (def is TrinketData and (def as TrinketData).is_food()):
		return n
	var index: int = GameState.loot_index_at_slot(int(row.get("slot", -1)))
	return maxi(1, n - adjacent_foods(index, (def as TrinketData).id).size())

# WHERE A PIECE IS TOWARD ITS NEXT ENEMY-DEFEAT TRIGGER, for the number drawn on
# it: {have, need, foods} — `need` already lowered by the food beside it — or {}
# for a piece with no such trigger. The first such trigger answers.
# THE COUNTED HOOKS A SQUARE SHOWS, and what one tick of each is called. A
# defeated enemy is a CHARGE (food, Guilty); a finished game is a GAME (ETHEREAL,
# docs/loot-passives.md §18 — Clumsy leaves after 3).
const COUNTED_HOOKS := {"enemy_killed": "charge", "game_beaten": "game", "game_won": "game"}

#
# THE PACK IS READ ONCE A CALL, NOT ONCE A ROW (5 Dec 2026). It used to ask
# `loot_index_at_slot` for every passive row, and that lays the whole pack out each
# time — 18 ms a piece in a pack of 52 pieces in 20 bags, and GameState asks about
# EVERY piece on every change to the pack (`_note_ready_foods`), so a 48 Hour Energy
# that changed it 18 times froze the game for 17 s. A caller asking about every
# piece hands in `rows` (active()) and `layout` (GameState.loot_layout()) so they
# are worked out once for the lot; empty means "work them out".
#
# ASKED ABOUT ONE PIECE, IT READS THAT PIECE'S ROWS ONLY (9 Dec 2026). `active()`
# is every passive in the pack, ~4 ms for 103 pieces in 32 bags, and the pack
# grid asks this for every cell it draws and the hover card for every piece it
# describes: 1.7 s of an 8 s haul screen. Only the rows on the piece's own anchor
# can match it, so those are the ones worked out.
static func kill_progress(index: int, rows: Array = [], layout: Array = []) -> Dictionary:
	if layout.is_empty():
		layout = GameState.loot_layout()
	if rows.is_empty():
		rows = _rows_at(layout.find(index), layout)
	for row in rows:
		var slot: int = int(row.get("slot", -1))
		if slot < 0 or slot >= layout.size() or int(layout[slot]) != index:
			continue
		var it: ItemData = row["item"]
		for i in range(it.triggers.size()):
			var trig: Dictionary = it.triggers[i]
			var on: String = String(trig.get("on", ""))
			if not COUNTED_HOOKS.has(on) or int(trig.get("every", 0)) <= 1:
				continue
			var counts: Dictionary = (row["entry"] as Dictionary).get("every_count", {})
			var need: int = every_for(trig, row)
			var have: int = int(counts.get(count_key("%s#%d" % [on, i], row), 0))
			# READY: a move beside more food has lowered the target to at or below
			# what it already holds. It does not pay on the spot — the count only moves
			# on a charge — so it pays on the NEXT one, and the piece says so.
			return {"have": mini(have, need), "need": need, "ready": have >= need,
				"unit": COUNTED_HOOKS[on],
				"foods": adjacent_foods(index, StringName(row["def"].get("id")))
					if need < int(trig["every"]) else []}
	return {}


# THE SAME NUMBER FOR A PIECE THAT IS NOT IN THE PACK — an offer on a drop modal,
# a piece in a chest. There is no slot, so no neighbour can have lowered the
# target: {have, need, ready: false, foods: []} off the piece's own trigger and its
# own saved count, or {} when it has no charged trigger.
static func entry_progress(entry: Dictionary) -> Dictionary:
	var def = def_for(entry)
	if def == null or not ("triggers" in def):
		return {}
	var triggers: Array = def.triggers
	for i in range(triggers.size()):
		var trig: Dictionary = triggers[i]
		var on: String = String(trig.get("on", ""))
		if not COUNTED_HOOKS.has(on) or int(trig.get("every", 0)) <= 1:
			continue
		var counts: Dictionary = entry.get("every_count", {})
		var need: int = int(trig["every"])
		var have: int = int(counts.get("%s#%d" % [on, i], 0))
		return {"have": mini(have, need), "need": need, "ready": false, "foods": [],
			"unit": COUNTED_HOOKS[on]}
	return {}

# --- structures: pieces that count the structures around them (§21) --------------
#
# Backpack Hero's STRUCTURES. A piece is a structure when its sheet row is tagged
# `structure` (Brick, Brick Wall, Roof) — or it is a copier running one, the way a
# Blueprint copying a food is that food. Three counts read the pack around the
# piece FIRING (a Blueprint copying a Brick counts from where the Blueprint sits),
# each answered as `gain_stat ... per=1 of=<count>`:
#   structures_beside  the four sides of any cell of its footprint (Brick);
#   structures_around  the sides and the diagonals (Brick Wall);
#   structures_below   anywhere in the columns under it, touching or not, "under"
#                      turned the way the piece is (Roof).
# Each structure counts ONCE, however many cells it touches on, and the piece never
# counts itself. Under Link Cable every piece touches every other (§15), the
# directional count included: every other structure in the pack.

const STRUCTURE_COUNTS := ["structures_beside", "structures_around", "structures_below"]
const _DIAGONALS := [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

# Is the piece at `index` a structure?
static func is_structure(index: int) -> bool:
	var slot: int = GameState.loot_slot_of(index)
	if slot < 0:
		return false
	for c in copied(slot):
		var tags = c["def"].get("tags")
		if tags is PackedStringArray and (tags as PackedStringArray).has("structure"):
			return true
	return false

# The structures (indices) `count` sees from the piece `entry` (a live pack row).
static func structures_counted(entry, count: String) -> Array:
	var me: int = GameState.loot_index_of(entry)
	if me < 0 or not STRUCTURE_COUNTS.has(count):
		return []
	var out: Array = []
	if linked():
		for other in carried():
			if other != me and is_structure(other):
				out.append(other)
		return out
	var mine: Array = []
	for s in GameState.loot_slots_of(me):
		mine.append(GameState.pack_cell_of(int(s)))
	var candidates: Array = []
	if count == "structures_below":
		var down: Vector2i = DIRECTIONS[turned("down", int((entry as Dictionary).get("rot", 0)))]
		for other in carried():
			if other == me:
				continue
			for s in GameState.loot_slots_of(other):
				if _in_line(mine, GameState.pack_cell_of(int(s)), down):
					candidates.append(other)
					break
	else:
		var steps: Array = DIRECTIONS.values()
		if count == "structures_around":
			steps = steps + _DIAGONALS
		for c in mine:
			for step in steps:
				var n: int = GameState.pack_slot_at(c + step)
				var other: int = GameState.loot_index_at_slot(n) if n >= 0 else -1
				if other >= 0 and other != me and not candidates.has(other):
					candidates.append(other)
	for other in candidates:
		if not out.has(other) and is_structure(other):
			out.append(other)
	return out

# Is `cell` somewhere past one of `cells` in direction `dir` (same column for down)?
static func _in_line(cells: Array, cell: Vector2i, dir: Vector2i) -> bool:
	for c in cells:
		var d: Vector2i = cell - c
		if dir.x == 0 and d.x == 0 and d.y * dir.y > 0:
			return true
		if dir.y == 0 and d.y == 0 and d.x * dir.x > 0:
			return true
	return false

# The structure counts a definition's triggers read, e.g. ["structures_below"].
static func structure_counts_of(def: Resource) -> Array:
	var out: Array = []
	if def == null or not ("triggers" in def):
		return out
	for trig in def.triggers:
		for eff in (trig as Dictionary).get("effects", []):
			var of: String = String((eff as Dictionary).get("of", "")) if eff is Dictionary else ""
			if STRUCTURE_COUNTS.has(of) and not out.has(of):
				out.append(of)
	return out


# --- who is working on whom (the hover glow) -------------------------------------
#
# WHEN A PIECE IS HOVERED, THE PIECES IT WORKS ON LIGHT UP, and so do the pieces
# working on it (docs/loot-passives.md §2). Every rule in the pack that reads a
# NEIGHBOUR answers here, so the glow and the rules cannot disagree:
#   * a copier (Blueprint) works on the piece it points at;
#   * a `weapon_stun` piece (Whetstone, a Hero sword) works on the weapons it reaches;
#   * a food works on every DIFFERENT food touching it (it lowers their target);
#   * Stankus' Toothpick is worked on by the food touching it.
# Returns {affects: [indices], affected_by: [indices]}, each index once.
static func influence(index: int) -> Dictionary:
	var affects: Array = []
	var affected_by: Array = []
	if index < 0 or index >= GameState.loot_items.size():
		return {"affects": affects, "affected_by": affected_by}
	for other in range(GameState.loot_items.size()):
		if other == index:
			continue
		if _works_on(index, other) and not affects.has(other):
			affects.append(other)
		if _works_on(other, index) and not affected_by.has(other):
			affected_by.append(other)
	return {"affects": affects, "affected_by": affected_by}

# Does the piece at `a` work on the piece at `b` through where they sit?
static func _works_on(a: int, b: int) -> bool:
	var slot: int = GameState.loot_slot_of(a)
	if slot < 0 or GameState.loot_slot_of(b) < 0:
		return false
	var entry = GameState.loot_items[a]
	var def: Resource = def_for(entry)
	# A copier, at the piece it points at — and under Link Cable at every passive
	# it copies.
	var dir: String = facing(entry, def)
	if dir != "":
		for s in GameState.loot_slots_of(a):
			var n: int = neighbour_slot(s, dir)
			if n >= 0 and GameState.loot_index_at_slot(n) == b:
				return true
		if linked() and copied(slot).any(func(c): return int(c["index"]) == b):
			return true
	# What the piece RUNS (its own passive, or the ones a copier runs).
	for c in copied(slot):
		var run = c["def"]
		for aura_key in ["weapon_stun", "weapon_retrigger"]:
			if run.get(aura_key) is Dictionary \
					and not (run.get(aura_key) as Dictionary).is_empty():
				if WeaponSystem.aura_targets(a, run.get(aura_key),
						int((entry as Dictionary).get("rot", 0))).has(b):
					return true
		# A structure count (Brick, Brick Wall, Roof) works on what it counts (§21).
		for of in structure_counts_of(run):
			if structures_counted(entry, of).has(b):
				return true
	var fa: Array = food_ids_at(a)
	if not fa.is_empty() and adjacent_pieces(b).has(a):
		# A food lowers a DIFFERENT food's target, and feeds a weapon that counts food.
		for fb in food_ids_at(b):
			if fa.any(func(f): return f != fb):
				return true
		var w: WeaponData = WeaponSystem.def(GameState.loot_items[b])
		if w != null and not w.stun_per_food.is_empty():
			return true
	return false


# --- the status half, held up by the slot ---------------------------------------

# The status stacks every working passive is holding up right now, summed. A
# Blueprint beside a Goat Hoof holds up a second point of Speed, and moving it away
# takes that point back down — so this is recomputed from the arrangement rather
# than put up and taken down per piece (GameState._sync_pack_statuses).
static func desired_statuses() -> Dictionary:
	var out: Dictionary = {}
	for p in active():
		var it: ItemData = p["item"]
		for k in it.status_bonuses.keys():
			out[String(k)] = int(out.get(String(k), 0)) + int(it.status_bonuses[k])
	return out
