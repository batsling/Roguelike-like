class_name WeaponSystem
extends RefCounted

# WEAPONS (docs/loot-passives.md §12) — the eighth loot kind: a piece that sits in
# the pack like a trinket, is aimed at the board like a thrown potion, and charges
# off its own goal.
#
# THE PACK ENTRY is {type: "weapon", id, rarity, charges, uid, goal_game[, replays,
# stun_bonus, stun_game]}:
#   charges    how many it holds, 0..max_charges. A new weapon arrives EMPTY.
#   uid        tells two copies of one weapon apart — each has its own goal row on
#              the checklist, and each charges once per game.
#   goal_game  GameState.games_played when its goal last charged it, so the second
#              tick in the same game is refused whatever door it comes through.
#   replays    Lightning Ring's count: each one is another strike per swing. Grows
#              after every swing (`replay_gain`) and rides an evolution.
#   stun_bonus Stun the piece has GAINED for the rest of the run (an Upgrade —
#              LootUpgrade), on top of its sheet's Stun. Rides an evolution.
#   stun_game  the same for THIS game only (Warped Tongs); the report wipes it.
#
# HOW IT CHARGES. Ticking its goal while a game is in play is +1 Charge, at most
# once per game (the checklist row is `any time`, keyed by `goal_key`, and locks
# once confirmed). A lost game still pays it: the row resolves the moment it is
# confirmed, and nothing about the game ending afterwards takes it back.
# Everything that charges loot charges a weapon too (GameState.chargeable_things).
#
# HOW IT SWINGS. At full charge it can be used: the board lights the squares its
# `aim` allows, the player clicks one, and its `area` from there is what it hits.
# Every enemy covered takes the Stun ONCE, however many of its squares are covered
# (a 2x2 under a plus takes 1 Stun, not 4). The swing spends every charge.
#
# NO STATE LIVES HERE. It is all on the entry (saved with the pack) or on Data.

const WEAPON_COLOR := Color(0.92, 0.62, 0.36)


# --- what a piece is ------------------------------------------------------------

static func is_weapon(entry) -> bool:
	return entry is Dictionary and String(entry.get("type", "")) == "weapon"

static func def(entry) -> WeaponData:
	if not is_weapon(entry):
		return null
	return Data.get_weapon(StringName(entry.get("id", "")))

# A new pack entry for `w`, EMPTY — a weapon is loaded by playing, not found loaded.
#
# FOUND UNIDENTIFIED (docs/players-design.md §5): for a player with the
# `unidentified_equipment` mechanic, every weapon the run FINDS is rolled -2..+2 here
# — a drop, a chest, a shop shelf, an evolution's preview aside (`rolled` false).
# A weapon the run STARTS with is not (GameState.granting_start_kit).
static func new_entry(w: WeaponData, rolled: bool = true) -> Dictionary:
	if w == null:
		return {}
	var entry := {"type": "weapon", "id": w.id, "rarity": w.rarity, "charges": 0,
		"uid": _next_uid(), "goal_game": -1}
	if rolled:
		roll_new(entry)
	return entry

# ROLL A FOUND PIECE, if the run's player finds them unidentified: a weapon, or an
# ATTACK card (the owner, 15 Nov 2026: "make sure attack cards also have the
# unidentified weapon mechanic from retro bat"). What the run starts with is not
# rolled (GameState.granting_start_kit). Returns `entry`.
static func roll_new(entry: Dictionary) -> Dictionary:
	if is_rollable(entry) and GameState.has_mechanic(&"unidentified_equipment") \
			and not GameState.granting_start_kit:
		entry["roll"] = roll_modifier()
		entry["roll_known"] = false
	return entry

# --- unidentified equipment (docs/players-design.md §5) -------------------------
#
# A rolled weapon carries `roll` (-2..+2, added to its Stun) and `roll_known`. Until
# the first swing — or a Scroll of Identify — the roll is HIDDEN: the name reads
# "Hero Sword +?", the Stun on its card leaves it out, but a swing lays it. A
# negative roll, once known, is CURSED: the piece is pinned where it sits in the
# pack (no moving, dropping, selling or smelting) until a curse is lifted
# (`lift_curse` — Scroll of Remove Curse), which frees it and holds its Stun to at
# least 1. Before it is known it is an ordinary piece: nobody knows to be stuck.

# Each roll with its weight, the owner's split (13 Nov 2026): unchanged 40%,
# +1 / -1 20% each, +2 / -2 10% each.
const ROLL_WEIGHTS := [[0, 40], [1, 20], [-1, 20], [2, 10], [-2, 10]]

static func roll_modifier(rng: RandomNumberGenerator = null) -> int:
	var total: int = 0
	for pair in ROLL_WEIGHTS:
		total += int(pair[1])
	var r: int = (rng.randi() if rng != null else randi()) % total
	for pair in ROLL_WEIGHTS:
		r -= int(pair[1])
		if r < 0:
			return int(pair[0])
	return 0

# What can carry a roll: a weapon, or any card an Upgrade can grow (the owner,
# 17 Nov 2026 — every card with an `Upgrade Type`, not only attacks). The roll
# moves the same numbers an upgrade does (LootUpgrade.grown).
static func is_rollable(entry) -> bool:
	return is_weapon(entry) or LootUpgrade.is_upgradeable_card(entry)

static func has_roll(entry) -> bool:
	return is_rollable(entry) and (entry as Dictionary).has("roll")

static func roll_of(entry) -> int:
	return int((entry as Dictionary).get("roll", 0)) if has_roll(entry) else 0

# Whether the player knows this weapon's roll: always, for one with none.
static func roll_known(entry) -> bool:
	return not has_roll(entry) or bool((entry as Dictionary).get("roll_known", false))

# CURSED: a known minus whose curse has not been lifted.
static func is_cursed(entry) -> bool:
	return has_roll(entry) and roll_known(entry) and roll_of(entry) < 0 \
		and not bool((entry as Dictionary).get("uncursed", false))

# Every cursed weapon in the pack, by index — what Remove Curse offers.
static func cursed_indices() -> Array:
	var out: Array = []
	for i in range(GameState.loot_items.size()):
		if is_cursed(GameState.loot_items[i]):
			out.append(i)
	return out

# Learn the roll (the first swing, or Identify). Returns whether it was news.
static func reveal(entry) -> bool:
	if not has_roll(entry) or roll_known(entry):
		return false
	(entry as Dictionary)["roll_known"] = true
	var w: WeaponData = def(entry)
	var card: CardData = CardSystem.data_for(entry) if w == null else null
	var name: String = w.display_name if w != null else (
		card.display_name if card != null else "Weapon")
	var n: int = roll_of(entry)
	var msg: String
	var color: Color = WEAPON_COLOR
	# What the roll moves: Stun on a weapon, the card's own Upgrade Type on a card
	# (a Shrug it Off -1 gives a Shield less).
	var what: String = "Stun" if w != null else ", ".join(Array(
		LootUpgrade.types_of(entry)).map(func(t): return String(t).capitalize()))
	if n < 0:
		msg = "%s is CURSED: %d %s, and stuck where it sits until the curse is lifted." % [
			name, n, what]
		color = UITheme.DANGER
	elif n > 0:
		msg = "%s is +%d: +%d %s." % [name, n, n, what]
	else:
		msg = "%s is an ordinary %s." % [name, name]
	Notifications.notify(msg, color, LootPassives.load_weapon_art(w) if w != null
		else LootSystem.art_texture(entry, true))
	GameLog.add(msg, color)
	GameState.emit_signal("inventory_changed")
	return true

# Lift the curse on a cursed weapon: it can move and leave the pack again, and its
# Stun is held to at least 1 from now on. Returns whether there was one to lift.
static func lift_curse(entry) -> bool:
	if not is_cursed(entry):
		return false
	(entry as Dictionary)["uncursed"] = true
	var msg := "The curse on %s is lifted." % LootSystem.display_name(entry)
	Notifications.notify(msg, WEAPON_COLOR)
	GameLog.add(msg, WEAPON_COLOR)
	GameState.emit_signal("inventory_changed")
	return true

# A uid no carried weapon already has. Random rather than counted so an entry
# rolled for a shop shelf and one granted later cannot collide on a shared counter
# that a save would have to carry.
static func _next_uid() -> int:
	var used: Dictionary = {}
	for e in GameState.loot_items:
		if is_weapon(e):
			used[int(e.get("uid", 0))] = true
	var uid: int = randi() % 1000000000 + 1
	while used.has(uid):
		uid = randi() % 1000000000 + 1
	return uid

# The uid of an entry, given one on the spot if it came from somewhere that did not
# (an old save, a hand-built test entry). Written back, so it is stable from then on.
static func uid_of(entry: Dictionary) -> int:
	if int(entry.get("uid", 0)) <= 0:
		entry["uid"] = _next_uid()
	return int(entry["uid"])


# --- charges --------------------------------------------------------------------

static func max_charges(entry) -> int:
	var w: WeaponData = def(entry)
	return w.max_charges if w != null else 0

# How much it can hold: full, plus a whole swing's worth per Battery held
# (GameState.overcharge_uses) — so a 2-charge weapon holds 4 with one, and is still
# ready after it swings.
static func charge_cap(entry) -> int:
	return max_charges(entry) * (1 + GameState.overcharge_uses())

static func charges_of(entry) -> int:
	return clampi(int(entry.get("charges", 0)), 0, charge_cap(entry)) if is_weapon(entry) else 0

static func is_ready(entry) -> bool:
	return is_weapon(entry) and max_charges(entry) > 0 \
		and charges_of(entry) >= max_charges(entry)

# Room left in it.
static func room(entry) -> int:
	return maxi(0, charge_cap(entry) - charges_of(entry))

# What a swing leaves in it: one swing's worth off, so an overcharged weapon is
# still ready.
static func spend_swing(entry: Dictionary) -> void:
	entry["charges"] = maxi(0, charges_of(entry) - max_charges(entry))

# Add up to `amount` charges; returns how many landed. Full is full — a charge with
# nowhere to go is not banked.
static func add_charges(entry: Dictionary, amount: int) -> int:
	var landed: int = mini(maxi(0, amount), room(entry))
	if landed > 0:
		entry["charges"] = charges_of(entry) + landed
	return landed


# --- its goal -------------------------------------------------------------------

# The checklist row's key for this weapon at this game (GameLoop2.row_answered).
static func goal_key(entry: Dictionary) -> String:
	return "weapon:%d" % uid_of(entry)

# Whether its goal can still charge it at the game in play.
static func goal_open(entry: Dictionary) -> bool:
	return int(entry.get("goal_game", -1)) != GameState.games_played

# THE GOAL WAS DONE: +1 Charge, once per game. Returns how many landed (0 when the
# goal already paid this game, or the weapon is full). Called by the checklist row
# on its confirm, which also locks the row.
static func goal_done(entry: Dictionary) -> int:
	if not goal_open(entry):
		return 0
	entry["goal_game"] = GameState.games_played
	var landed: int = GameState.charge_loot_entry(entry, 1)
	GameState.emit_signal("inventory_changed")
	return landed

# Every weapon carried, as [{entry, index}], in pack order — the checklist's rows.
static func carried() -> Array:
	var out: Array = []
	var layout: Array = GameState.loot_layout()
	var seen: Dictionary = {}
	for slot in range(layout.size()):
		var index: int = int(layout[slot])
		if index < 0 or seen.has(index):
			continue
		seen[index] = true
		var entry = GameState.loot_items[index]
		if is_weapon(entry) and def(entry) != null:
			out.append({"entry": entry, "index": index})
	return out


# --- how hard it hits -----------------------------------------------------------

# THE STUN A SWING FROM THE PIECE AT `index` LAYS, broken down so the hover can say
# where each point came from: [{from: name, amount}], its own Effect first.
#   * the weapon's own `stun N`;
#   * +N from every piece whose `weapon_stun` points at it (Whetstone above and
#     below, a Hero sword on any side) — each such piece once;
#   * Stankus' Toothpick: +N for every `per` FOOD pieces touching it.
static func stun_parts(index: int) -> Array:
	if index < 0 or index >= GameState.loot_items.size():
		return []
	var entry = GameState.loot_items[index]
	var w: WeaponData = def(entry)
	if w == null:
		return []
	var parts: Array = [{"from": w.display_name, "amount": w.stun}]
	# UPGRADES (LootUpgrade): the run's, then this game's (Warped Tongs).
	if stun_bonus_of(entry) > 0:
		parts.append({"from": "Upgraded", "amount": stun_bonus_of(entry)})
	if LootUpgrade.game_bonus(entry) > 0:
		parts.append({"from": "Upgraded this game", "amount": LootUpgrade.game_bonus(entry)})
	# A KNOWN roll is part of the breakdown; a hidden one is not shown (stun_for
	# still lays it).
	if has_roll(entry) and roll_known(entry) and roll_of(entry) != 0:
		parts.append({"from": "Upgraded" if roll_of(entry) > 0 else "Downgraded",
			"amount": roll_of(entry)})
	for row in LootPassives.active():
		var aura: Dictionary = row["def"].get("weapon_stun") \
			if row["def"].get("weapon_stun") is Dictionary else {}
		if aura.is_empty() or int(row.get("slot", -1)) < 0:
			continue
		var src: int = GameState.loot_index_at_slot(int(row["slot"]))
		if src == index:
			continue
		if aura_targets(src, aura, int((row["entry"] as Dictionary).get("rot", 0))).has(index):
			parts.append({"from": String(row["def"].get("display_name")),
				"amount": int(aura.get("amount", 0))})
	var per_food: Dictionary = w.stun_per_food
	if not per_food.is_empty():
		var foods: int = adjacent_food_pieces(index).size()
		@warning_ignore("integer_division")
		var bonus: int = int(per_food.get("amount", 0)) * (foods / maxi(1, int(per_food.get("per", 1))))
		if bonus > 0:
			parts.append({"from": "%d food beside it" % foods, "amount": bonus})
	return parts

static func stun_for(index: int) -> int:
	var n: int = 0
	for p in stun_parts(index):
		n += int(p["amount"])
	if index < 0 or index >= GameState.loot_items.size():
		return n
	var entry = GameState.loot_items[index]
	# The hidden roll counts whether or not the player knows it.
	if has_roll(entry) and not roll_known(entry):
		n += roll_of(entry)
	# A minus cannot take a swing's Stun below 0, and a weapon whose curse was lifted
	# keeps at least 1 (docs/players-design.md §5).
	if has_roll(entry) and bool((entry as Dictionary).get("uncursed", false)):
		return maxi(1, n)
	return maxi(0, n)

# THE STUN A WEAPON'S TEXT SHOWS (LiveNumbers): `stun_for` without the part the
# player has not learned — a hidden roll still lays, but a description that moved
# by it would be the identification for free. In the pack it counts the auras
# beside it (stun_parts); anywhere else (the floor, a reward) the piece alone.
# Strength on you is the caller's to add (GameLoop2.player_stun), as the swing does.
static func shown_stun(entry) -> int:
	var w: WeaponData = def(entry)
	if w == null:
		return 0
	var n: int = 0
	var index: int = GameState.loot_index_of(entry)
	if index >= 0:
		for p in stun_parts(index):
			n += int(p["amount"])
	else:
		n = w.stun + stun_bonus_of(entry) + LootUpgrade.game_bonus(entry)
		if has_roll(entry) and roll_known(entry):
			n += roll_of(entry)
	if has_roll(entry) and bool((entry as Dictionary).get("uncursed", false)):
		return maxi(1, n)
	return maxi(0, n)

# HOW MANY EXTRA TIMES the piece at `index` fires its whole swing: +N from every
# piece whose `weapon_retrigger` points at it (Duplicator, on any side) — each
# such piece once, turned with the piece, as weapon_stun is read.
static func retriggers_for(index: int) -> int:
	if index < 0 or index >= GameState.loot_items.size() \
			or not is_weapon(GameState.loot_items[index]):
		return 0
	var n: int = 0
	for row in LootPassives.active():
		var aura: Dictionary = row["def"].get("weapon_retrigger") \
			if row["def"].get("weapon_retrigger") is Dictionary else {}
		if aura.is_empty() or int(row.get("slot", -1)) < 0:
			continue
		var src: int = GameState.loot_index_at_slot(int(row["slot"]))
		if src == index:
			continue
		if aura_targets(src, aura, int((row["entry"] as Dictionary).get("rot", 0))).has(index):
			n += int(aura.get("amount", 0))
	return n

# The Stun a weapon has gained for the run (an Upgrade: the Ominous Forge, Scroll of
# Enchant Weapon — docs/loot-passives.md §19), 0 for none.
static func stun_bonus_of(entry) -> int:
	return maxi(0, int((entry as Dictionary).get("stun_bonus", 0))) if is_weapon(entry) else 0

# THE +X AN UPGRADED WEAPON WEARS (the owner, 11 Nov 2026: "when a weapon gets
# upgraded through the scroll or any other means, it should get a +X on it"). X is
# every point of Stun the PIECE ITSELF has gained for the run, which today is
# `stun_bonus`; a new way to upgrade a weapon adds to that key, or is summed in
# here, and the name and the tile's chip follow. A neighbour's aura (Whetstone) is
# not an upgrade: it leaves when the neighbour does.
#
# AN UNIDENTIFIED WEAPON'S ROLL is part of it too (docs/players-design.md §5) once
# it is known — and can be negative: "Hero Sword -2". While it is hidden the name
# says " +?" and this leaves the roll out.
static func plus_of(entry) -> int:
	return LootUpgrade.bonus_of(entry) + (roll_of(entry) if roll_known(entry) else 0)

# " +2" for an upgraded weapon, " -1" for a downgraded one, " +?" for one whose
# roll is not known yet, and "" for any other piece. An UNKNOWN roll on a piece
# that has been upgraded reads " +1?" (the owner, 17 Nov 2026): the upgrade is
# known, the question mark is the roll still hidden on top of it.
static func plus_suffix(entry) -> String:
	if not roll_known(entry):
		return hidden_plus(entry)
	var n: int = plus_of(entry)
	if n > 0:
		return " +%d" % n
	if n < 0:
		return " -%d" % absi(n)
	return ""

# " +?" for a hidden roll, " +1?" once the piece has been upgraded on top of it.
static func hidden_plus(entry) -> String:
	var known: int = LootUpgrade.bonus_of(entry)
	return " +%d?" % known if known > 0 else " +?"

# Lightning Ring's Replays — how many strikes past the first each swing makes.
static func replays_of(entry) -> int:
	return maxi(0, int((entry as Dictionary).get("replays", 0))) if is_weapon(entry) else 0

# Strikes one swing makes: the first, and one per Replay.
static func strikes_of(entry) -> int:
	return 1 + replays_of(entry)

# The WEAPONS (indices) a piece at `src` with `aura` reaches: the pieces sharing a
# side with its footprint in each of the aura's directions, turned with the piece.
# Under Link Cable every piece is beside it in every direction, so it reaches every
# weapon in the pack (docs/loot-passives.md §15).
static func aura_targets(src: int, aura: Dictionary, rot: int = 0) -> Array:
	var out: Array = []
	if LootPassives.linked():
		if (aura.get("dirs", []) as Array).is_empty() or GameState.loot_slot_of(src) < 0:
			return out
		for other in LootPassives.carried():
			if other != src and is_weapon(GameState.loot_items[other]):
				out.append(other)
		return out
	for slot in GameState.loot_slots_of(src):
		for dir in aura.get("dirs", []):
			var n: int = LootPassives.neighbour_slot(slot, LootPassives.turned(String(dir), rot))
			if n < 0:
				continue
			var other: int = GameState.loot_index_at_slot(n)
			if other >= 0 and other != src and not out.has(other) \
					and is_weapon(GameState.loot_items[other]):
				out.append(other)
	return out

# The food PIECES touching the piece at `index` — every piece, not every kind: two
# Garlics beside Stankus' Toothpick are two food.
static func adjacent_food_pieces(index: int) -> Array:
	return LootPassives.adjacent_pieces(index).filter(
		func(i): return LootPassives.food_id_at(i) != &"")


# --- aiming ---------------------------------------------------------------------

# THE SQUARES A SWING MAY BE AIMED AT (the sheet's `Aim`), on the board as it
# stands. What the board lights up and what it accepts a click on.
#   any        every square
#   front      column 1, next to you        back   the spawn column
#   column N   that column (none if the board is narrower)
#   enemy      every square an enemy is standing on — within the front N columns
#              when it carries a reach (`enemy N`, aim_column = N: Ice Cubes)
#   none       nothing to click — see `fixed_cell`
#   random     nothing to click — each strike picks a random enemy (`random_cell`)
#   ray        every square: the click is a DIRECTION, and the line from you
#              through it decides what is hit (RayAim, `hit_cells`)
static func aim_cells(entry) -> Array:
	var w: WeaponData = def(entry)
	if w == null:
		return []
	return cells_for_aim(w.aim, w.aim_column)

# The same list for an Aim word, whoever carries it — a wand's Aim is written in
# these words too (WandSystem.aim_cells).
static func cells_for_aim(aim: String, column: int = 0) -> Array:
	match aim:
		"front":
			return GameLoop2.column_cells(1)
		"back":
			return GameLoop2.column_cells(GameLoop2.grid_cols())
		"column":
			return GameLoop2.column_cells(column)
		"enemy":
			var cells: Array = GameLoop2.occupancy().keys()
			if column > 0:
				cells = cells.filter(func(c: Vector2i) -> bool: return c.x <= column)
			return cells
		"none", "random":
			return []
	return GameLoop2.target_cells("all")

# Whether it fires as a ray (RayAim) rather than landing on the square clicked.
static func is_ray(entry) -> bool:
	var w: WeaponData = def(entry)
	return w != null and w.aim == "ray"

# Whether it needs a click at all.
static func needs_aim(entry) -> bool:
	var w: WeaponData = def(entry)
	return w != null and w.aim != "none" and w.aim != "random"

# Where an `aim: none` swing is laid: the front column's middle row, so a drawn
# shape reads from the square in front of you.
static func fixed_cell() -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(1, (GameLoop2.grid_rows() - 1) / 2)

# WHERE IT AIMS, in the words the hover prints.
static func aim_words(w: WeaponData) -> String:
	return aim_phrase(w.aim, w.aim_column, w.bounce)

# The same words for an Aim, whoever carries it (a wand's card says them too).
static func aim_phrase(aim: String, column: int = 0, bounce: int = 0) -> String:
	match aim:
		"front":
			return "at the front column"
		"back":
			return "at the back column"
		"column":
			return "at column %d" % column
		"enemy":
			return "at an enemy in the front %d columns" % column if column > 0 else "at an enemy"
		"none":
			return "at a fixed spot"
		"random":
			return "at a random enemy"
		"ray":
			return RayAim.words(bounce)
	return "anywhere"

# WHAT SHAPE IT HITS, in the same words.
static func area_words(area: String) -> String:
	var low: String = area.to_lower()
	match low:
		# The owner writes one square as 1x1 since 25 Nov 2026; `cell` still reads.
		"cell", "1x1":
			return "single square"
		"row", "col", "column", "cross":
			return low
		"3x3", "5x5":
			return "%s square" % low
		"board", "all":
			return "whole board"
		"plus":
			return "plus"
		"diagonals":
			return "diagonal cross"
	var m := RegEx.create_from_string("^(\\d+)x(\\d+)$").search(low)
	if m != null:
		return "%s-row by %s-column block" % [m.get_string(1), m.get_string(2)]
	var cols := RegEx.create_from_string("^(\\d+) columns?$").search(low)
	if cols != null:
		return "column" if int(cols.get_string(1)) == 1 else "%s columns" % cols.get_string(1)
	return "drawn shape"

# WHERE A RANDOM STRIKE LANDS: the leading square (the one nearest you) of a
# random enemy standing on the board, or OFF_FIELD when nobody is — a whiff. Off-
# grid bodies in the queue are not on the board to be struck.
static func random_cell() -> Vector2i:
	var bodies: Array = []
	for entry in GameLoop2.stack:
		if not GameLoop2.entry_cells(entry).is_empty():
			bodies.append(entry)
	if bodies.is_empty():
		return GameLoop2.OFF_FIELD
	var cells: Array = GameLoop2.entry_cells(bodies[randi() % bodies.size()])
	var best: Vector2i = cells[0]
	for c in cells:
		if c.x < best.x or (c.x == best.x and c.y < best.y):
			best = c
	return best

# The direction a weapon's `push_dir` shoves toward, on the board's axes.
static func push_vector(w: WeaponData) -> Vector2i:
	match w.push_dir:
		"left":
			return GameLoop2.PUSH_FORWARD
		"up":
			return GameLoop2.PUSH_UP
		"down":
			return GameLoop2.PUSH_DOWN
	return GameLoop2.PUSH_BACK

# The AREA this piece swings with right now: its own, unless a held rule names it
# (Seeking Edge's `weapon_area sovereign_blade row`, CardData.weapon_area). Read off
# every working passive, so a Blueprint copying Seeking Edge does it too.
static func area_of(entry) -> String:
	var w: WeaponData = def(entry)
	if w == null:
		return "cell"
	for row in LootPassives.active():
		var wa = row["def"].get("weapon_area")
		if wa is Dictionary and (wa as Dictionary).has(String(w.id)):
			return String(wa[String(w.id)])
	return w.area

# The squares a swing aimed at `cell` hits (its `area` from there, clipped).
#
# A RAY's area is laid at EVERY enemy the line strikes rather than at the square
# clicked (RayAim.impacts) — Earthquake's 3x3 shakes the ground round each body
# its rock hits, bounce included — and at the square it stopped on when it struck
# nobody. One list, no square twice, so a body under two of the areas is still
# covered once.
static func hit_cells(entry, cell: Vector2i) -> Array:
	var w: WeaponData = def(entry)
	if w == null:
		return []
	if w.aim != "ray":
		return GameLoop2.area_cells(cell, area_of(entry))
	return ray_hit_cells(w, RayAim.trace(cell, w.bounce))

static func ray_hit_cells(w: WeaponData, path: Dictionary) -> Array:
	var out: Array = []
	for impact in RayAim.impacts(path):
		for c in GameLoop2.area_cells(impact["cell"], w.area):
			if not out.has(c):
				out.append(c)
	return out


# --- the swing ------------------------------------------------------------------

# SWING the weapon `entry` (already off its charges, see LootSystem.use_loot) at
# `ctx.target`, laying `ctx.weapon_stun` Stun on every enemy its area covers, once
# each per strike. `ctx.weapon_slot` is where it sat, for the hooks.
#
# A SWING IS FIRED `1 + ctx.weapon_triggers` TIMES (Duplicator), and each firing
# makes `strikes_of` strikes (Lightning Ring's Replays). An aimed strike lands on
# the square the player clicked every time — a second firing stacks its Stun on
# the same bodies — and a `random` strike picks its body afresh each time.
#
# Every body a strike covers fires `weapon_hit` (Bloody Tear's heal), stunned or
# not; every one it stuns fires `weapon_stunned` (King Bomber's gold), then takes
# the weapon's own `statuses` (Rusty Razor's Poison and Bleed). A `tile` is laid
# on every square the strike covered (Bag o' Glass's glass). A `push`
# shoves the covered bodies after the Stun lands, farthest-first so the front of a
# line does not block the back of it. And the board is told what was hit
# (GameLoop2.last_strike), so it can show the player where a swing they did not
# aim actually went.
static func swing(entry: Dictionary, ctx: Dictionary) -> Dictionary:
	var out := {"logs": [], "requests": []}
	var w: WeaponData = def(entry)
	if w == null:
		return out
	var at = ctx.get("target")
	var stun: int = int(ctx.get("weapon_stun", w.stun))
	var slot: int = int(ctx.get("weapon_slot", -1))
	var firings: int = 1 + maxi(0, int(ctx.get("weapon_triggers", 0)))
	var strikes: Array = []
	var bodies: Dictionary = {}
	var tiles_laid: int = 0
	for _f in range(firings):
		for _s in range(strikes_of(entry)):
			var cell: Vector2i
			if w.aim == "random":
				cell = random_cell()
			else:
				cell = at if at is Vector2i else fixed_cell()
			var path: Dictionary = {}
			var cells: Array = []
			if cell != GameLoop2.OFF_FIELD:
				if w.aim == "ray":
					path = RayAim.trace(cell, w.bounce)
					cells = ray_hit_cells(w, path)
				else:
					cells = hit_cells(entry, cell)
			var hit: Array = GameLoop2.area_instances(cells)
			# STUN ON HIT (Glacier): only the bodies the strike STRUCK are stunned —
			# the ray's impacts, or the body on the aimed square — and the rest of
			# the area takes the statuses alone.
			var struck: Array = struck_instances(path, cell) if w.stun_on_hit else hit
			for inst in hit:
				if GameLoop2.entry_for(int(inst)).is_empty():
					continue
				bodies[int(inst)] = true
				TriggerBus.weapon_hit.emit({"slot": slot, "instance": int(inst), "weapon": w.id})
				if stun > 0 and struck.has(int(inst)) and GameLoop2.stun(int(inst), stun):
					TriggerBus.weapon_stunned.emit({"slot": slot,
						"instance": int(inst), "weapon": w.id})
					TriggerBus.enemy_stunned.emit({"instance": int(inst),
						"target": int(inst), "source": "weapon"})
				# THE SWING'S OWN STATUSES (Rusty Razor's Poison and Bleed), after
				# the Stun and its hooks, each as the player lays it.
				for sid in w.statuses.keys():
					if GameLoop2.entry_for(int(inst)).is_empty():
						break
					GameLoop2.apply_status_to(int(inst), StringName(sid),
						GameLoop2.player_stun(StringName(sid), int(w.statuses[sid])))
			# THE SWING'S TILE (Bag o' Glass), on every square it covered, a body
			# there or not — after the Stun and the statuses, before the push, so
			# glass laid under a body cuts it where it stands.
			if w.tile != &"":
				for c in cells:
					if GameLoop2.apply_tile(c, w.tile):
						tiles_laid += 1
			if w.push > 0:
				_push_all(hit, push_vector(w), w.push)
			var strike := {"cells": cells, "instances": hit.duplicate()}
			if not path.is_empty():
				# The line itself, for the board to draw over the squares it lit.
				strike["ray"] = (path["points"] as Array).duplicate()
			strikes.append(strike)
	# THE REPLAY IT EARNED, after the swing it was earned on.
	var gain: Dictionary = w.replay_gain
	if not gain.is_empty():
		var cap: int = int(gain.get("max", 0))
		var grown: int = replays_of(entry) + int(gain.get("amount", 0))
		entry["replays"] = mini(grown, cap) if cap > 0 else grown
		GameState.emit_signal("inventory_changed")
	GameLoop2.set_last_strike(w.display_name, strikes)
	if bodies.is_empty():
		(out["logs"] as Array).append("%s hits nothing." % w.display_name)
	else:
		(out["logs"] as Array).append("%s stuns %d %s (+%d Stun%s)." % [w.display_name,
			bodies.size(), "enemy" if bodies.size() == 1 else "enemies", stun,
			"" if strikes.size() == 1 else ", %d strikes" % strikes.size()])
	if tiles_laid > 0:
		var laid: TileEffectData = Data.get_tile(w.tile)
		(out["logs"] as Array).append("%s lays %s." % [w.display_name,
			laid.display_name if laid != null else String(w.tile).capitalize()])
	GameLoop2.loop_changed.emit()
	return out

# The bodies a strike STRUCK, as against the ones its area covers: every enemy a
# ray's line hit, or the body standing on the aimed square.
static func struck_instances(path: Dictionary, cell: Vector2i) -> Array:
	var out: Array = []
	if not path.is_empty():
		for impact in RayAim.impacts(path):
			if int(impact.get("instance", 0)) > 0 and not out.has(int(impact["instance"])):
				out.append(int(impact["instance"]))
		return out
	if cell == GameLoop2.OFF_FIELD:
		return out
	return GameLoop2.area_instances([cell])

# Shove every body in `instances` `squares` toward `dir`, the one farthest along
# `dir` first, so a body is never held back by one about to move out of its way.
static func _push_all(instances: Array, dir: Vector2i, squares: int) -> void:
	var order: Array = instances.filter(func(i): return not GameLoop2.entry_for(int(i)).is_empty())
	order.sort_custom(func(a, b):
		var ea: Dictionary = GameLoop2.entry_for(int(a))
		var eb: Dictionary = GameLoop2.entry_for(int(b))
		var pa: int = int(ea.get("col", 0)) * dir.x + int(ea.get("row", 0)) * dir.y
		var pb: int = int(eb.get("col", 0)) * dir.x + int(eb.get("row", 0)) * dir.y
		return pa > pb)
	for inst in order:
		GameLoop2.shove(int(inst), dir, squares)


# --- evolving (docs/loot-passives.md §13) ----------------------------------------
#
# A WEAPON EVOLVES WHEN THE RUN HOLDS WHAT IT ASKS FOR: the `evolutions` sheet names
# the weapon (Requirement 1) and N things carrying a tag (Requirement 2) — a relic
# on the shelf (Crown) or a trinket in the pack (Garlic, Whetstone), WHEREVER they
# are. The weapon's card grows an Evolve button; pressing it turns the weapon into
# the result, and uses up the tagged things when the Outcome says `Consume All`
# (`Consume None` keeps them — King Bomber keeps its Crown). With more eligible
# things than it needs, the player picks which.
#
# A CANDIDATE is {kind: "item", item: ItemData} for a relic, or {kind: "loot",
# entry: Dictionary} for a trinket in the pack — by reference, so the one picked is
# the one removed.

# Every relic and every piece of pack loot carrying `tag`, relics first — a
# trinket, a weapon, a card or a bag (the owner, 29 Nov 2026: "any heart tagged
# item or loot"). `except` is a pack entry left out: the piece that is evolving
# cannot also be what it needs.
static func tagged_things(tag: String, except = null) -> Array:
	var out: Array = []
	for it in GameState.inventory:
		if it is ItemData and Locations.tags_of(it).has(tag):
			out.append({"kind": "item", "item": it})
	for e in GameState.loot_items:
		if not (e is Dictionary) or (except != null and is_same(e, except)):
			continue
		var d: Resource = Achievements.loot_def(e)
		if d != null and not GameState.is_curse_entry(e) and Locations.tags_of(d).has(tag):
			out.append({"kind": "loot", "entry": e})
	return out

# Every relic and pack piece that answers `evo`'s Requirement 2: those carrying
# its tag, or — for a named requirement (Thunder Loop's Duplicator) — those that
# ARE that item or trinket. `except` as in `tagged_things`.
static func need_candidates(evo: EvolutionData, except = null) -> Array:
	if evo.need_id == &"":
		return tagged_things(evo.need_tag, except)
	var out: Array = []
	for it in GameState.inventory:
		if it is ItemData and (it as ItemData).id == evo.need_id:
			out.append({"kind": "item", "item": it})
	for e in GameState.loot_items:
		if e is Dictionary and String(e.get("type", "")) == "trinket" \
				and StringName(e.get("id", "")) == evo.need_id \
				and not (except != null and is_same(e, except)):
			out.append({"kind": "loot", "entry": e})
	return out

# Whether the piece in `entry` is what `evo` evolves: THE weapon it names, or —
# for a tag requirement (`Any Item or Loot with "garlic"`) — any piece carrying
# the tag that is not already what it would become.
static func is_base_of(entry, evo: EvolutionData) -> bool:
	if not (entry is Dictionary) or evo == null:
		return false
	if evo.base_tag == "":
		if evo.base_type == "trinket":
			# A trinket base (Leather Armor): that trinket, whatever else it carries.
			return String(entry.get("type", "")) == "trinket" \
				and StringName(entry.get("id", "")) == evo.base
		var w: WeaponData = def(entry)
		return w != null and w.id == evo.base
	if String(entry.get("type", "")) == evo.result_type \
			and StringName(entry.get("id", "")) == evo.result:
		return false
	var d: Resource = Achievements.loot_def(entry)
	return d != null and not GameState.is_curse_entry(entry) \
		and Locations.tags_of(d).has(evo.base_tag)

# Every evolution the piece in `entry` is the base of, ready or not, in id order.
static func evolutions_of(entry) -> Array:
	var out: Array = []
	for evo in Data.all_evolutions():
		if is_base_of(entry, evo as EvolutionData):
			out.append(evo)
	out.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return out

# The evolutions the piece in `entry` can take RIGHT NOW: [{evo, candidates}] for
# every row it is the base of whose tagged things the run holds enough of — a
# weapon usually, and any tagged piece for a tag base (a Garlic trinket). Empty
# for anything else.
static func evolutions_ready(entry) -> Array:
	var out: Array = []
	for evo in evolutions_of(entry):
		var cands: Array = need_candidates(evo as EvolutionData, entry)
		if cands.size() >= (evo as EvolutionData).need_count \
				and result_def(evo as EvolutionData) != null:
			out.append({"evo": evo, "candidates": cands})
	return out

# The words for what evolves: the weapon's (or trinket's) name, or — for a tag
# base — what any piece of it must carry ("anything with \"garlic\"").
static func base_words(evo: EvolutionData) -> String:
	if evo.base_tag != "":
		return "anything with \"%s\"" % evo.base_tag
	if evo.base_type == "trinket":
		var t: TrinketData = Data.get_trinket(evo.base)
		return t.display_name if t != null else String(evo.base)
	var w: WeaponData = Data.get_weapon(evo.base)
	return w.display_name if w != null else String(evo.base)

# WHAT AN EVOLUTION MAKES, whichever kind it is: the WeaponData, or — for a
# trinket result (Ice Armor; the owner, 1 Dec 2026) — the TrinketData. Null when
# the sheet names something the catalog lacks.
static func result_def(evo: EvolutionData) -> Resource:
	if evo == null:
		return null
	if evo.result_type == "trinket":
		return Data.get_trinket(evo.result)
	return Data.get_weapon(evo.result)

static func result_name(evo: EvolutionData) -> String:
	var d: Resource = result_def(evo)
	if d != null:
		return String(d.get("display_name"))
	return String(evo.result) if evo != null else ""

static func result_art(evo: EvolutionData) -> Texture2D:
	var d: Resource = result_def(evo)
	if d is TrinketData:
		return LootPassives.load_trinket_art(d)
	return LootPassives.load_weapon_art(d as WeaponData)

# Its line as the pack prints it: a weapon's swing, a trinket's description.
static func result_description(evo: EvolutionData) -> String:
	var d: Resource = result_def(evo)
	if d is TrinketData:
		return (d as TrinketData).description
	if d is WeaponData:
		return LootSystem.weapon_description(new_entry(d, false))
	return ""

# The picture of what evolves: the weapon or trinket it names, or the first weapon
# carrying a tag base's tag.
static func base_art(evo: EvolutionData) -> Texture2D:
	if evo != null and evo.base_tag == "" and evo.base_type == "trinket":
		return LootPassives.load_trinket_art(Data.get_trinket(evo.base))
	return LootPassives.load_weapon_art(base_example(evo))

# A weapon to picture as the base: the one it names, or the first weapon carrying
# a tag base's tag (Garlic for Soul Eater). Null when there is none.
static func base_example(evo: EvolutionData) -> WeaponData:
	if evo.base_tag == "":
		return Data.get_weapon(evo.base)
	var found: Array = Data.all_weapons().filter(func(w): return w.id != evo.result \
		and Locations.tags_of(w).has(evo.base_tag))
	found.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return found[0] if not found.is_empty() else null

# The words for a candidate, for the picker.
static func candidate_name(c: Dictionary) -> String:
	if String(c.get("kind", "")) == "item":
		return (c["item"] as ItemData).display_name
	return LootSystem.display_name(c.get("entry", {}))

# The words for what an evolution needs.
static func need_words(evo: EvolutionData) -> String:
	if evo.need_id != &"":
		var item: ItemData = Data.get_item2(evo.need_id)
		var t: TrinketData = Data.get_trinket(evo.need_id)
		return item.display_name if item != null else (t.display_name if t != null
			else String(evo.need_id))
	# "an item or loot", not a bare "item or loot" — the count reads as a word. Any
	# kind of pack loot carrying the tag counts (`tagged_things`), not only trinkets.
	return "%s with \"%s\"" % ["an item or loot" if evo.need_count == 1
		else "%d items or loot" % evo.need_count, evo.need_tag]

# EVOLVE the weapon at pack index `index` by `evo`, using `chosen` (need_count of
# the candidates evolutions_ready listed). Returns the new entry, or {} when it
# could not happen. The new weapon takes the old one's place, charges and
# once-a-game goal claim — it is the same weapon, grown — and is re-seated wherever
# it fits if the bigger shape no longer does where the old one stood.
static func evolve(index: int, evo: EvolutionData, chosen: Array) -> Dictionary:
	if evo == null or index < 0 or index >= GameState.loot_items.size():
		return {}
	var old = GameState.loot_items[index]
	if evo.result_type == "trinket":
		return _evolve_to_trinket(index, evo, chosen)
	var result: WeaponData = Data.get_weapon(evo.result)
	if result == null or not is_base_of(old, evo) or chosen.size() != evo.need_count:
		return {}
	# What it was called, for the line: a weapon's name, or a trinket's.
	var was: String = LootSystem.display_name(old)
	var valid: Array = need_candidates(evo, old)
	for c in chosen:
		if not valid.any(func(v): return _same_candidate(v, c)):
			return {}
	# What rides across: the charge (clamped to the new weapon's), the claim, the uid.
	var grown: Dictionary = new_entry(result)
	grown["uid"] = uid_of(old)
	grown["goal_game"] = int(old.get("goal_game", -1))
	# A piece that was not a weapon (a Garlic trinket) has no charge to carry: the
	# weapon it becomes starts empty, as every weapon found does.
	# …to the new weapon's CEILING, Batteries included, so an overcharged weapon
	# does not lose its banked swing by growing.
	grown["charges"] = mini(charges_of(old),
		result.max_charges * (1 + GameState.overcharge_uses())) if is_weapon(old) else 0
	grown["pack_slot"] = int(old.get("pack_slot", -1))
	grown["rot"] = int(old.get("rot", 0))
	# A weapon across two bags keeps that seat when the new one is the same shape
	# (GameState._cells_of ignores a list that is the wrong size for it).
	if old.get("pack_cells", null) is Array:
		grown["pack_cells"] = (old["pack_cells"] as Array).duplicate()
	# WHAT IT HAS GROWN rides across too: Lightning Ring's Replays are Thunder Loop's.
	if replays_of(old) > 0:
		grown["replays"] = replays_of(old)
	if stun_bonus_of(old) > 0:
		grown["stun_bonus"] = stun_bonus_of(old)
	if LootUpgrade.game_bonus(old) > 0:
		grown[LootUpgrade.GAME_KEY] = LootUpgrade.game_bonus(old)
	# …and so does an unidentified weapon's roll, known or not, curse and all: an
	# evolution is the same weapon grown, not a new find (docs/players-design.md §5).
	grown.erase("roll")
	grown.erase("roll_known")
	for key in ["roll", "roll_known", "uncursed"]:
		if (old as Dictionary).has(key):
			grown[key] = old[key]
	return _replace_evolved(old, grown, evo, chosen, was, result.display_name,
		LootPassives.load_weapon_art(result), result.id)

# A TRINKET RESULT (Ice Armor): the base — a trinket, or a tagged piece — becomes
# the trinket in its place. Nothing a weapon carries rides across, as a trinket
# has none of it; the seat and the turn do.
static func _evolve_to_trinket(index: int, evo: EvolutionData, chosen: Array) -> Dictionary:
	var old = GameState.loot_items[index]
	var result: TrinketData = Data.get_trinket(evo.result)
	if result == null or not is_base_of(old, evo) or chosen.size() != evo.need_count:
		return {}
	var was: String = LootSystem.display_name(old)
	var valid: Array = need_candidates(evo, old)
	for c in chosen:
		if not valid.any(func(v): return _same_candidate(v, c)):
			return {}
	var grown: Dictionary = {"type": "trinket", "id": result.id, "rarity": result.rarity}
	grown["pack_slot"] = int(old.get("pack_slot", -1))
	grown["rot"] = int(old.get("rot", 0))
	if old.get("pack_cells", null) is Array:
		grown["pack_cells"] = (old["pack_cells"] as Array).duplicate()
	return _replace_evolved(old, grown, evo, chosen, was, result.display_name,
		LootPassives.load_trinket_art(result), result.id)

# The half every evolution shares: use up what it needs (Consume All), take the
# old piece out, seat the new one where the old stood if its shape fits there —
# otherwise the first place it fits (GameState.loot_layout re-seats a piece whose
# slot will not hold it) — and say so.
static func _replace_evolved(old: Dictionary, grown: Dictionary, evo: EvolutionData,
		chosen: Array, was: String, into: String, art: Texture2D, result_id) -> Dictionary:
	if evo.consumes:
		for c in chosen:
			if String(c.get("kind", "")) == "item":
				GameState.remove_item(c["item"])
			else:
				var gone: int = GameState.loot_index_of(c["entry"])
				if gone >= 0:
					GameState.loot_items.remove_at(gone)
	var old_at: int = GameState.loot_index_of(old)
	if old_at >= 0:
		GameState.loot_items.remove_at(old_at)
	var anchor: int = int(grown["pack_slot"])
	var cells: Array = GameState._cells_of(grown, anchor) if anchor >= 0 else []
	if cells.is_empty() or not GameState._all_free(GameState.loot_layout(), cells):
		grown.erase("pack_slot")
		grown.erase("pack_cells")
		grown["rot"] = 0
		grown = GameState._seated(grown)
	GameState.loot_items.append(grown)
	GameState.emit_signal("inventory_changed")
	GameLog.add("%s evolves into %s!" % [was, into], WEAPON_COLOR)
	Notifications.notify("%s evolved into %s!" % [was, into], WEAPON_COLOR, art)
	# On record for the profile: an achievement can ask for it (Poe Ratcho
	# unlocks on a Soul Eater; docs/achievements.md).
	GameStats.record_evolution(result_id)
	return grown

static func _same_candidate(a: Dictionary, b: Dictionary) -> bool:
	if String(a.get("kind", "")) != String(b.get("kind", "")):
		return false
	if String(a["kind"]) == "item":
		return a.get("item") == b.get("item")
	return is_same(a.get("entry"), b.get("entry"))
