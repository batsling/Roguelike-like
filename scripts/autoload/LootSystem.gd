extends Node

# LootSystem (autoload) — the one place a piece of carried loot is SPENT
# (docs/games-first-redesign.md §4.3).
#
# Scrolls and pills are two content systems with two grammars, and each owns its
# own resolution (ScrollSystem.read_scroll / PillSystem.take_pill). What they
# share is everything that happens AROUND a use: consuming the entry, the run's
# memory of what was used, and Echo Chamber replaying it. That belongs to neither
# of them — an echo of a scroll can be a pill and vice versa — so it lives here,
# and both callers get the same answer shape back:
#
#   { "logs": Array[String], "requests": Array[Dictionary] }
#
# `requests` are the follow-ups a caller has to fulfil (a teleport, a chooser).
# Echoed copies contribute theirs too, so a doubled Telepills asks the overworld
# to move you twice rather than silently dropping one.
#
# FIVE KINDS SHARE THE PACK NOW, and four of them behave identically here: they are
# resolved, remembered, echoed and removed. The WAND is the one that does not, and
# every exception it needs is in this file rather than in WandSystem — spending a
# charge instead of a slot, and standing outside Echo Chamber in both directions —
# because both are facts about what USING a piece means rather than about what a
# wand does. See `use_loot` and `use_entry`.

const LOOT_COLOR := Color(0.72, 0.62, 0.86)

# WHAT AN UNIDENTIFIED PIECE SAYS ABOUT ITSELF, everywhere it is described: three
# question marks, and nothing else.
#
# Every kind used to write its own sentence here — "Unidentified — reading it is a
# gamble. Its Preference could be Positive, Negative, or Neutral", and a longer one
# for a wand — which spent three lines saying two things the screen has already
# said. The piece is drawn under a mask and the name over it reads "Unidentified
# Pill"; that the Preference is unknown is what the missing Preference chip means,
# and that spending it is how you find out is what the Use button is. A blank the
# player can recognise says the same thing in one glyph, and it says it identically
# for a scroll, a pill, a bottle and a stick.
const UNKNOWN_TEXT := "???"

# The pack slot the piece being spent was in, set by `use_loot` and handed to the
# `loot_used` hook as `slot` — -1 for a piece used where it stands (no slot).
var _spent_slot: int = -1

# What Echo Chamber remembers is RUN state, not item state (GameState.loot_used_
# memory): the relic READS the memory, it does not carry it. Two Echo Chambers
# therefore see the same three uses rather than two separate histories, and the
# memory resets with the run and survives a save like everything else the run
# knows. This accessor is here because every reader of it is in this file.
func used_memory() -> Array:
	return GameState.loot_used_memory

# ===========================================================================
# Spending one
# ===========================================================================

# Spend the loot entry at `index`: resolve it, ECHO it, remember it, and remove it
# from the pack. Returns the merged result of the use and every echo it fired.
#
# THE ORDER IS ISAAC'S. The echoes fire off the memory as it stood BEFORE this
# use, and only then does this use enter it — so nothing echoes itself, and an
# echoed copy never enters the memory either. Without that a single pill with two
# Echo Chambers' worth of history would compound into a run-ending cascade rather
# than into three extra doses.
func use_loot(index: int, ctx: Dictionary = {}) -> Dictionary:
	if index < 0 or index >= GameState.loot_items.size():
		return {"logs": [], "requests": []}
	# NORMALITY (docs/loot-passives.md §18): no more usable actions this game. The
	# screens ask first and say so; this is the backstop for any other door, and it
	# refuses before anything is spent.
	if not GameState.can_take_action():
		return {"logs": [GameState.action_limit_text()], "requests": []}
	var entry = GameState.loot_items[index]
	if not (entry is Dictionary):
		return {"logs": [], "requests": []}
	# A PASSIVE PIECE IS NEVER SPENT (docs/loot-passives.md §1). The pack draws it
	# no Use button; this is the backstop for any other door, and it refuses before
	# the slot is emptied — a Trinket "used" would be a Trinket thrown away.
	#
	# EXCEPT A BLUEPRINT POINTED AT A PIECE YOU USE (§2). It copies that piece's
	# text, so it is used as that piece and goes the way that piece would: the
	# Blueprint leaves the pack, and what resolves is a copy of its neighbour. The
	# neighbour is untouched. A copied wand zaps once and the Blueprint is spent
	# with it — it has no charges of its own to keep.
	#
	# AND A PASSIVE CARD WITH ONE USE (Seeking Edge, CardData.use_once): pressed
	# once, it plays its `effect` and STAYS where it is, marked `used_once` so the
	# button does not come back. Outside the copies, like a weapon's swing: an
	# Echo Form or an Echo Chamber replaying it would be the once twice.
	if has_once_use(entry):
		(entry as Dictionary)["used_once"] = true
		GameState.emit_signal("inventory_changed")
		GameState.note_action()
		GameStats.note_loot_use()
		var octx: Dictionary = ctx.duplicate()
		octx["once_use"] = true
		octx["card_slot"] = GameState.loot_slot_of(index)
		return CardSystem.play_card((entry as Dictionary).duplicate(true), octx)
	if LootPassives.is_passive(entry):
		var copied: Dictionary = LootPassives.usable_copy(index)
		if copied.is_empty():
			return {"logs": [], "requests": []}
		_spent_slot = GameState.loot_slot_of(index)
		GameState.remove_loot_at(index)
		var out: Dictionary = _spend(copied, ctx)
		out.erase("charges_left")
		return out
	# A WEAPON IS SWUNG FROM ITS SLOT (docs/loot-passives.md §12): it spends every
	# charge and stays where it is. It needs to be FULL, and the Stun it lays is read
	# off the pack now — before anything moves — since its neighbours are half of it.
	#
	# IT STANDS OUTSIDE THE COPIES, where a wand's zap does not (§9). A zap is one
	# charge of six; a swing is three games of goals, and an Echo Form doubling it or
	# an Echo Chamber replaying it would be those games for free. Nor does it reach
	# `loot_used`: Endless Nameless dropping a duplicate WEAPON on the board would be
	# a second one that never had to be charged.
	if is_weapon(entry):
		if not WeaponSystem.is_ready(entry):
			return {"logs": [], "requests": []}
		var wctx: Dictionary = ctx.duplicate()
		wctx["weapon_stun"] = WeaponSystem.stun_for(index)
		# THE FIRST SWING IDENTIFIES IT (docs/players-design.md §5): the roll was in
		# the Stun just read, and from now on it is in the name — a minus, cursed.
		WeaponSystem.reveal(entry)
		wctx["weapon_slot"] = GameState.loot_slot_of(index)
		# Duplicator: how many extra times the whole swing fires, read off the pack
		# now for the same reason the Stun is.
		wctx["weapon_triggers"] = WeaponSystem.retriggers_for(index)
		# One swing's worth off — all of it, without a Battery (§12).
		WeaponSystem.spend_swing(entry)
		GameState.emit_signal("inventory_changed")
		# A swing is a usable action (Normality); it does not pass through _spend.
		# It is a use of a piece of loot as well (Ancient Recall's count).
		GameState.note_action()
		GameStats.note_loot_use()
		return WeaponSystem.swing(entry, wctx)
	# PLAYING AN UNIDENTIFIED ATTACK IDENTIFIES IT (Retro Bat, docs/players-design.md
	# §5), the way a weapon's first swing does — on the pack's own entry, before the
	# copy that resolves is taken, so the roll it lays is the one just learned.
	if WeaponSystem.has_roll(entry):
		WeaponSystem.reveal(entry)
	entry = (entry as Dictionary).duplicate(true)
	# A CARD PINS THE PACK FIRST. A piece with no slot of its own takes the lowest
	# free one (GameState.loot_layout), so emptying this slot would slide the pieces
	# after it up — and a card about its own row (Fiend Fire, Second Wind) would
	# then read a row that was not the one it was played from.
	if String(entry.get("type", "")) == "card":
		GameState._freeze_loot_layout(GameState.loot_layout())
	# Where it was, for the hook: a bag's passive asks whether the piece was spent
	# from one of its own cells (Potion Belt, docs/loot-passives.md §6). Read now,
	# before the slot is emptied below.
	_spent_slot = GameState.loot_slot_of(index)
	# A WAND SPENDS A CHARGE RATHER THAN A SLOT, until the charge it spends is its
	# last (docs/wands-design.md §4.1). That is the whole of what the kind changes
	# about using loot, and it is one branch: everything below — resolving, the
	# memory, the logs — is identical whichever way this went.
	#
	# THE SLOT IS SETTLED BEFORE THE EFFECT RESOLVES, exactly as every other kind's
	# is, and for the same reason: an effect that grants loot (or one that ends the
	# run) must not find the pack in a state that is about to change. So a wand's
	# charge comes off and its slot is written back or emptied here, and only then
	# does anything happen — the "3 / 6" the outcome screen reads is what is left,
	# never what there was.
	if is_wand(entry):
		if WandSystem.spend_charge(entry) > 0:
			# Written back so the slot keeps the same index and the same position — a
			# wand does not move because it was fired.
			GameState.loot_items[index] = entry.duplicate(true)
			GameState.emit_signal("inventory_changed")
		else:
			GameState.remove_loot_at(index)
		return _spend(entry, ctx)
	# A GOLDEN PILL STAYS, unless its 10% comes up (PillSystem.GOLDEN_VANISH_CHANCE,
	# Isaac's odds). Settled before the dose resolves for the wand's reason above,
	# and said in the log after it, so the outcome reads "what it did, then whether
	# it is still there".
	if String(entry.get("type", "")) == "pill" and PillSystem.is_golden(entry):
		var vanished: bool = PillSystem.golden_vanishes(ctx.get("rng"))
		if vanished:
			GameState.remove_loot_at(index)
		var gout: Dictionary = _spend(entry, ctx)
		(gout["logs"] as Array).append("The golden pill crumbles away." if vanished
			else "The golden pill is still in your pack.")
		return gout
	# Consumed FIRST: an effect that grants loot (or one that ends the run) must not
	# find the spent piece still sitting in the pack, and the nine-piece cap means a
	# pill that pays out would otherwise be refused space it is about to free.
	GameState.remove_loot_at(index)
	return _spend(entry, ctx)

# Spend a piece that is NOT IN THE PACK — the one a game has just paid out, taken
# on the spot rather than carried (§4.3). Same resolution, same echoes, same
# memory; the only difference is that there was no slot to empty, which is exactly
# what makes it worth having: a full pack used to turn a payout into "leave it",
# and a piece you can drink where you stand is an answer that costs you nothing
# you were already carrying.
#
# `use_loot` is this with a slot emptied first, so the two can never drift on what
# using a piece MEANS.
func use_entry(entry: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	# A loose weapon has no charges to swing with — it arrives empty — so there is
	# nothing to use where you stand.
	if LootPassives.is_passive(entry) or is_weapon(entry):
		return {"logs": [], "requests": []}
	if not GameState.can_take_action():
		return {"logs": [GameState.action_limit_text()], "requests": []}
	# A LOOSE WAND SPENDS A CHARGE TOO. There is no slot to settle, but the charge
	# is a fact about the piece rather than about the pack, and skipping it here
	# would let a wand taken on the spot fire for free — and would have the outcome
	# screen report a count that never moved. `entry` is mutated in place (a
	# Dictionary is a reference), so the caller's copy is what the screen reads.
	if is_wand(entry):
		WandSystem.spend_charge(entry)
	# Not from any slot (a card off the floor has no row).
	_spent_slot = -1
	return _spend(entry, ctx)

# Resolve one piece that has already had its slot and its charge settled: the
# effect, Echo Chamber's copies, and the memory this use joins. Both public spend
# paths end here, which is what keeps "what using a piece MEANS" in one place while
# the two of them differ about the pack.
func _spend(entry: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var out := {"logs": [], "requests": []}
	if entry.is_empty():
		return out
	var spent: Dictionary = entry.duplicate(true)
	# WHERE IT WAS SPENT FROM, for a card about its own pack row (Fiend Fire,
	# Second Wind: CardSystem._destroy_row). -1 for a piece used off the floor.
	if not ctx.has("card_slot"):
		ctx = ctx.duplicate()
		ctx["card_slot"] = _spent_slot
	# ECHO FORM'S COPIES ARE OWED BY WHAT YOU HELD WHEN YOU USED THE PIECE, so they
	# are counted BEFORE it resolves (see below for what they copy). Counted after,
	# a piece that hands over an Echo Form copied ITSELF: Shrug it Off's random card
	# came up Echo Form about one use in fifty and the Shrug ran twice (the suite
	# caught it, 5 Dec 2026: 6 Shields for 3). On the page that could not happen —
	# a card handed over waits on the drop screen until the use is over — but with
	# no screen listening (`GameState.offer_loot`) it lands mid-use, and the two
	# must agree. The holders are taken now too, so the toast names the Echo Form
	# even when the piece itself destroyed it (Fiend Fire).
	var extra: int = GameState.extra_loot_copies()
	var echoers: Array = LootPassives.holders("echo_first_loot") if extra > 0 else []
	_merge(out, _resolve(spent, ctx))
	# A WAND'S ZAP IS COPIED LIKE ANY OTHER USE (docs/loot-passives.md §9). It used
	# to stand outside every copy in both directions, on the argument that a copied
	# zap was a second effect for one charge. That is the POINT of a copy — Echo
	# Form's extra pill is a second effect for one pill — and the charge is still
	# only spent once, by `use_loot`, before any of this runs. So a zap is echoed,
	# is remembered for Echo Chamber, counts as Echo Form's first use, and reaches
	# Endless Nameless, exactly as a scroll does.
	#
	# ECHO FORM FIRST, and it copies something different from what follows. The
	# card promises an additional copy of the FIRST loot you use each game
	# (docs/loot-passives.md §8), so what it repeats is THIS piece — the one in your
	# hand — while Echo Chamber below repeats the last three you spent. The card is
	# strongest on the best piece you are holding, the relic on the best three you
	# have already had.
	#
	# Before the relic's copies rather than after, so a use reads in the order it
	# happens: the piece, the piece again, then the history. A copy of an AIMED
	# piece (a thrown potion, a ray) lands where the original was aimed: it rides
	# the same `ctx.target`.
	#
	# THE COUNT WAS READ (above, before the piece), THEN THIS USE IS COUNTED, then
	# the copies resolve — so the copies are this game's first use, and nothing they
	# set off can claim the first-use copy a second time.
	GameState.loot_uses_this_game += 1
	# ONE USABLE ACTION (Normality, docs/loot-passives.md §18) for the piece in hand
	# — its echoes and copies below are not actions the player took. Nor are they
	# uses of loot: Ancient Recall counts the piece in hand once (docs/achievements.md).
	GameState.note_action()
	GameStats.note_loot_use()
	if extra > 0:
		if not echoers.is_empty():
			LootPassives.announce(echoers[0], "%s again" % display_name(spent)
				if extra == 1 else "%s ×%d more" % [display_name(spent), extra])
	for _extra in range(extra):
		var again: Dictionary = _resolve(spent.duplicate(true), ctx)
		if not again.is_empty():
			_merge(out, again)
	for echo in _echo_queue():
		var copy: Dictionary = _resolve(echo, _echo_ctx(echo, ctx))
		if not copy.is_empty():
			_merge(out, copy)
	_remember(spent, ctx)
	# WHAT IS LEFT IN IT, on the result rather than left for the caller to work out.
	# The screen that reports a use holds its own copy of the entry, and for the
	# PACK path that copy is the one made before the charge came off — so a modal
	# reading its own `_entry` would print the count as it stood a moment ago.
	# Absent for every other kind, which has nothing to count.
	if is_wand(spent):
		out["charges_left"] = WandSystem.charges_of(spent)
	# THE PIECE WAS SPENT, said once, after everything it did (Endless Nameless,
	# docs/loot-passives.md §3). Here and not in `use_loot`, so a piece used on the
	# spot counts as well; after the echoes, and never FOR them, so a copy of a copy
	# cannot breed.
	var slot: int = _spent_slot
	_spent_slot = -1
	TriggerBus.loot_used.emit({"entry": spent, "slot": slot})
	return out

# The context a REMEMBERED piece is replayed in. The use in hand's own aim wins
# when it has one — the player is pointing at something now — and a remembered
# aimed piece (a ray, a throw) falls back to the square it was aimed at when it was
# spent, so an Echo Chamber replay of last game's Wand of Fire, fired off the back
# of a pill that aims at nothing, still has somewhere to land.
func _echo_ctx(echo: Dictionary, ctx: Dictionary) -> Dictionary:
	if ctx.get("target") is Vector2i or not echo.has("echo_target"):
		return ctx
	var at: Array = echo["echo_target"]
	var out: Dictionary = ctx.duplicate()
	out["target"] = Vector2i(int(at[0]), int(at[1]))
	return out

# Whether `entry` is a passive card whose one use is still unspent (Seeking Edge).
func has_once_use(entry) -> bool:
	if not (entry is Dictionary) or String(entry.get("type", "")) != "card" \
			or bool(entry.get("used_once", false)):
		return false
	var card: CardData = Data.get_card(StringName(entry.get("id", "")))
	return card != null and card.use_once and not card.effect.is_empty()

# Is this piece the one kind that spends charges rather than slots? One reading of
# the type, here rather than at each call site, so the exceptions a wand needs can
# never be spelled two ways.
# A bag is more pack rather than a piece in it (docs/loot-passives.md §6).
func is_bag(entry: Dictionary) -> bool:
	return String(entry.get("type", "")) == "bag"

# What a bag says about itself: how much room it adds, then its own line if it has
# one. Leather Bag's sheet line is N/A, and "adds 4 slots" is the whole of it.
func bag_description(b: BagData) -> String:
	if b == null:
		return ""
	var room: String = "Adds %s to your pack." % Plural.count(b.cell_count(), "slot")
	return room if b.description == "" else "%s\n%s" % [room, b.description]

func is_wand(entry: Dictionary) -> bool:
	return String(entry.get("type", "")) == "wand"

func is_weapon(entry: Dictionary) -> bool:
	return WeaponSystem.is_weapon(entry)

# Resolve ONE entry through whichever system owns it. No consuming, no echoing —
# which is exactly why an echoed copy can come back through here without costing
# the player a second piece of loot.
func _resolve(entry: Dictionary, ctx: Dictionary) -> Dictionary:
	match String(entry.get("type", "")):
		"scroll":
			var scroll: ScrollData = Data.get_scroll(StringName(entry.get("id", "")))
			if scroll == null:
				return {}
			return ScrollSystem.read_scroll(scroll, ctx)
		"pill":
			return PillSystem.take_pill(entry, ctx)
		"potion":
			# THE ONLY KIND WITH TWO VERBS (potions-design §4). Which one the player
			# bought rides in `ctx.verb`, and the square a throw was aimed at in
			# `ctx.target` — both set once, by the caller that armed the picker, so an
			# ECHOED copy coming back through here re-throws at the same cell the
			# original was aimed at (§4.2).
			if is_throw(ctx):
				return PotionSystem.throw_potion(entry, ctx)
			return PotionSystem.quaff_potion(entry, ctx)
		"card":
			# The one kind with nothing to learn (docs/cards-design.md §2) — no
			# identify step on the way in, because there was never anything hidden
			# from a card in the pack.
			return CardSystem.play_card(entry, ctx)
		"weapon":
			# Only an echo of nothing reaches here — use_loot swings a weapon itself.
			return WeaponSystem.swing(entry, ctx)
		"wand":
			# THE OTHER KIND WITH A CELL IN `ctx.target`, and it arrives the same way
			# a thrown potion's does (docs/wands-design.md §4.2) — set once, by the
			# caller that armed the picker. A wand with nothing to aim ignores it.
			return WandSystem.zap_wand(entry, ctx)
		# A trinket has nothing to resolve: it works from the slot, never from a use.
	return {}

# The copies Echo Chamber fires this use: the last N remembered, newest first, so
# the thing you used a moment ago lands before the thing you used three games ago.
func _echo_queue() -> Array:
	var depth: int = GameState.loot_echo_depth()
	var memory: Array = used_memory()
	if depth <= 0 or memory.is_empty():
		return []
	var out: Array = []
	var start: int = maxi(0, memory.size() - depth)
	for i in range(memory.size() - 1, start - 1, -1):
		out.append((memory[i] as Dictionary).duplicate(true))
	return out

# Push a used entry onto the memory. Kept trimmed to the deepest echo the pack has
# ever had rather than to the current one, so taking Echo Chamber off and putting
# it back on doesn't quietly erase the history it would have read.
#
# WHERE IT WAS AIMED rides along (`echo_target`, as [x, y] so the memory stays
# JSON-safe in a save), for the replay's sake — see `_echo_ctx`.
func _remember(entry: Dictionary, ctx: Dictionary = {}) -> void:
	var memory: Array = used_memory()
	var kept: Dictionary = entry.duplicate(true)
	kept.erase("pack_slot")
	kept.erase("pack_cells")
	var at = ctx.get("target")
	if at is Vector2i:
		kept["echo_target"] = [at.x, at.y]
	memory.append(kept)
	var cap: int = maxi(3, GameState.loot_echo_depth())
	while memory.size() > cap:
		memory.pop_front()

func _merge(into: Dictionary, from: Dictionary) -> void:
	for line in from.get("logs", []):
		(into["logs"] as Array).append(line)
	for req in from.get("requests", []):
		(into["requests"] as Array).append(req)

# ===========================================================================
# Describing one (the loot window, the drop modal)
# ===========================================================================

# The name a carried entry shows. Delegates, because what a scroll is called and
# what a pill is called are two different rules — a scroll masks its name behind
# one shared art, a pill's name follows the capsule and (for Bad Trip) the
# player's own Health.
# `face_up` is the CARD axis and is ignored by every other kind (see art_texture
# below for what it means and why it lives on this signature rather than in the
# entry).
func display_name(entry: Dictionary, face_up: bool = true) -> String:
	match String(entry.get("type", "")):
		"scroll":
			return ScrollSystem.display_name(Data.get_scroll(StringName(entry.get("id", ""))))
		"pill":
			return PillSystem.display_name(entry)
		"potion":
			return PotionSystem.display_name(entry)
		"card":
			# AN UPGRADED CARD wears its +X the way an upgraded weapon does
			# (LootUpgrade). Only face up: a card on the floor is its deck's back.
			return CardSystem.display_name(entry, face_up) \
				+ (LootUpgrade.plus_suffix(entry) if face_up else "")
		"wand":
			return WandSystem.display_name(entry)
		"trinket":
			var t: TrinketData = Data.get_trinket(StringName(entry.get("id", "")))
			return t.display_name if t != null else "Trinket"
		"bag":
			var b: BagData = Data.get_bag(StringName(entry.get("id", "")))
			return b.display_name if b != null else "Bag"
		"weapon":
			# AN UPGRADED WEAPON WEARS ITS +X IN ITS NAME (the owner, 11 Nov 2026), so
			# every surface that names it — the tile, the hover, the swing modal, the
			# log — says it without being taught to.
			var w: WeaponData = WeaponSystem.def(entry)
			return (w.display_name if w != null else "Weapon") + WeaponSystem.plus_suffix(entry)
		"chest":
			return ChestLoot.display_name(entry)
	return "Loot"

# THE ONE PLACE A PIECE OF LOOT BECOMES A PICTURE, and the one place the CARD's
# two sides are told apart (docs/cards-design.md §3).
#
# `face_up` is FALSE on the floor and true everywhere else. A card lying on a
# battlefield square shows its deck's icon and nothing more; in the pack it shows
# its own face. Every other kind ignores the flag, because no other kind has a
# second side — a scroll on the ground is the same parchment it is in the pack.
#
# IT IS A PARAMETER RATHER THAN A FIELD ON THE ENTRY, deliberately. "Face down" is
# not a fact about the card, it is a fact about WHERE THE CARD IS, and an entry
# carrying it would have to be flipped by whoever moved it — which is every drag,
# every eviction, every swap, and one missed site is a card that stays face down
# in the pack forever.
func art_texture(entry: Dictionary, face_up: bool = true) -> Texture2D:
	match String(entry.get("type", "")):
		"scroll":
			return ScrollSystem.art_texture(Data.get_scroll(StringName(entry.get("id", ""))))
		"pill":
			return PillSystem.art_texture(entry)
		"potion":
			return PotionSystem.art_texture(entry)
		"card":
			return CardSystem.art_texture(entry, face_up)
		"wand":
			return WandSystem.art_texture(entry)
		"trinket":
			return LootPassives.load_trinket_art(Data.get_trinket(StringName(entry.get("id", ""))))
		"bag":
			return LootPassives.load_bag_art(Data.get_bag(StringName(entry.get("id", ""))))
		"weapon":
			return LootPassives.load_weapon_art(WeaponSystem.def(entry))
		"chest":
			return ChestLoot.art_texture(entry)
	return null

# The box this piece's art should be drawn in, given the size everything else on
# the surface is drawn at. A HORSE DOSE COMES BACK BIGGER (§4.3) — see
# PillSystem.art_scale for why this exists at all. Every surface that draws loot
# goes through here rather than passing a constant to crisp_tex, so the tell is
# either on everywhere or off everywhere.
func art_box(entry: Dictionary, base: int) -> int:
	if String(entry.get("type", "")) != "pill":
		return base
	return int(round(float(base) * PillSystem.art_scale(entry)))

# The art, sized to this piece's own dose. The one call the UI actually wants.
func art_tex(entry: Dictionary, base: int, face_up: bool = true) -> TextureRect:
	return UITheme.crisp_tex(art_texture(entry, face_up), art_box(entry, base))

# The glyph a kind wears in the log and on its tile.
func glyph(entry: Dictionary) -> String:
	match String(entry.get("type", "")):
		"pill":
			return "💊"
		"potion":
			return "🧪"
		"card":
			return "🃏"
		"wand":
			return "🪄"
		"trinket":
			return "✦"
		"bag":
			return "🎒"
		"weapon":
			return "⚔"
		"chest":
			return "🎁"
	return "📜"

# ===========================================================================
# Knowledge — what the run has learned, across every alphabet at once
# ===========================================================================

# THE RUN'S ALPHABETS ARE DEALT ONE WAY. A pill's colour, a potion's vial and a
# wand's material are each a look dealt to one type per run, and the three systems
# used to carry three copies of the deal. They share it here, so a fix to how a
# look is dealt lands on every alphabet at once (scrolls assemble their labels
# instead, ScrollSystem.ensure_names, and are not dealt).
#
# Shuffle `looks` on the run's seeded RNG, then hand them to `defs` in order,
# skipping a look whose NAME (`name_of`) is already dealt: two types answering to
# one word ("Golden Potion") would leave the player a mystery they cannot track.
# A kind whose looks all have distinct names passes the look itself, and the deal is the
# shuffled bag. Returns {def id (String): look}; with fewer distinct looks than
# defs it binds what it can and warns, rather than leaving some colourless.
static func deal_looks(defs: Array, looks: Array, name_of: Callable, kind: String) -> Dictionary:
	var bag: Array = looks.duplicate()
	bag.shuffle()
	var taken: Dictionary = {}
	var deal: Array = []
	for look in bag:
		var nm: String = String(name_of.call(look))
		if taken.has(nm):
			continue
		taken[nm] = true
		deal.append(look)
		if deal.size() >= defs.size():
			break
	if deal.size() < defs.size():
		push_warning("%s: %d types but only %d distinct looks" % [kind, defs.size(), deal.size()])
	var out: Dictionary = {}
	for i in range(mini(defs.size(), deal.size())):
		out[String(defs[i].id)] = deal[i]
	return out

# The type id a look was dealt to this run, or &"" if nothing wears it.
static func look_owner(dealt: Dictionary, look: String) -> StringName:
	for id in dealt.keys():
		if String(dealt[id]) == look:
			return StringName(id)
	return &""

# The looks this run dealt to nothing, in `looks` order.
static func unused_looks(dealt: Dictionary, looks: Array) -> Array:
	var used: Array = dealt.values()
	return looks.filter(func(l): return not used.has(l))

# The identified type ids of one kind, or of every kind when `kind` is "loot".
# Returned as a fresh Array, since the callers forget from what they are iterating.
#
# FOUR ARMS, ONE PER ALPHABET. Every kind-blind verb — `forget loot`,
# `identify_loot` — reads through the functions in this section rather than through
# GameState's per-kind lists, which is what made widening them to potions, and then
# to wands, a line in each of these and nothing at any call site. Cards are the
# fifth kind and appear in none of them, because there is nothing to learn about
# one (docs/cards-design.md §2).
func identified_types(kind: String = "loot") -> Array:
	var out: Array = []
	if kind == "scroll" or kind == "loot":
		out.append_array(GameState.identified_scroll_types)
	if kind == "pill" or kind == "loot":
		out.append_array(GameState.identified_pill_types)
	if kind == "potion" or kind == "loot":
		out.append_array(GameState.identified_potion_types)
	if kind == "wand" or kind == "loot":
		out.append_array(GameState.identified_wand_types)
	return out

# Unidentify one type id, whichever alphabet it belongs to. A pill and a scroll
# cannot share an id, so the id alone says which system owns it — which is what
# lets Amnesia forget a mixed handful without being told what it drew.
func unidentify(id: StringName) -> void:
	if GameState.identified_scroll_types.has(id):
		ScrollSystem.unidentify(id)
	if GameState.identified_pill_types.has(id):
		PillSystem.unidentify(id)
	if GameState.identified_potion_types.has(id):
		PotionSystem.unidentify(id)
	if GameState.identified_wand_types.has(id):
		WandSystem.unidentify(id)

# Forget `count` (-1 = all) random identified types of `kind`; returns how many.
#
# BOTH AMNESIAS COME THROUGH HERE. The pill's horse dose has authored
# `forget loot all` since it shipped and the scroll's cell now says `forget loot 1`
# (§10), so the two verbs mean the same thing and there is one implementation of
# it. What each caller keeps is its own sentence about what just happened.
#
# `spare` is one id the caller is keeping back — the normal Amnesia's own name,
# which the dose that teaches you the colour must not take away again (see
# PillSystem._forget). Nothing else passes one, and &"" spares nothing, so the
# horse dose and the scroll are unchanged: they still forget everything they can
# reach, themselves included.
#
# The targets are snapshotted first, because forgetting is what removes them.
func forget_identified(kind: String, count: int, rng: RandomNumberGenerator,
		spare: StringName = &"") -> int:
	var pool: Array = identified_types(kind)
	if spare != &"":
		pool = pool.filter(func(id): return StringName(id) != spare)
	var n: int = pool.size() if count < 0 else mini(count, pool.size())
	for _i in range(n):
		if pool.is_empty():
			break
		var idx: int = rng.randi_range(0, pool.size() - 1)
		unidentify(pool[idx])
		pool.remove_at(idx)
	return n

# Is this piece of loot known? An unidentified piece is the gamble; a known one is
# a decision. The window draws the two differently, and the drop modal has to say
# which it is offering.
func is_identified(entry: Dictionary) -> bool:
	var id := StringName(entry.get("id", ""))
	match String(entry.get("type", "")):
		"scroll":
			return ScrollSystem.is_identified(id)
		"pill":
			return PillSystem.is_identified(id)
		"potion":
			return PotionSystem.is_identified(id)
		"wand":
			return WandSystem.is_identified(id)
		"card":
			# A CARD IS ALWAYS KNOWN (docs/cards-design.md §2). Not "identified" —
			# there is no such state for it and no way to reach one — but this is the
			# question every kind-blind surface asks, and the honest answer is yes:
			# nothing about a card in the pack is hidden. It is what keeps a card out
			# of `carried_unidentified`, so Scroll of Identify never offers to tell
			# you something you can already read. AN ATTACK found by Retro Bat is
			# the exception: its Stun roll is hidden until it is played or
			# identified (docs/players-design.md §5).
			return WeaponSystem.roll_known(entry)
		"weapon":
			# Known unless it was found UNIDENTIFIED and has not been swung
			# (docs/players-design.md §5). Per piece, not per kind: two Hero Swords
			# can carry different rolls.
			return WeaponSystem.roll_known(entry)
		"trinket", "bag", "chest":
			# Nothing hidden about one either: its line is on it from the moment it
			# is found (docs/loot-passives.md §1, §6). A CHEST says its size and
			# its count; what is in it is the surprise, not what it is.
			return true
	return false

# Learn what a carried piece is, whichever alphabet it belongs to — Identify's
# half of the pair above. Returns whether this was news.
func identify(entry: Dictionary) -> bool:
	var id := StringName(entry.get("id", ""))
	match String(entry.get("type", "")):
		"scroll":
			return ScrollSystem.identify(id)
		"pill":
			return PillSystem.identify(id)
		"potion":
			return PotionSystem.identify(id)
		"wand":
			return WandSystem.identify(id)
		"weapon":
			return WeaponSystem.reveal(entry)
		"card":
			# Nothing to learn but an attack's roll (Retro Bat), so nothing else is
			# news. Identify spending a count on a plain card is prevented upstream,
			# by is_identified above.
			return WeaponSystem.reveal(entry)
	return false

# One representative carried entry per unidentified TYPE in the pack — the
# candidate list every "choose something to identify" verb offers (§10).
#
# PER TYPE, NOT PER SLOT, because identification is of the type: two capsules of
# the same unknown colour are one thing to learn, and offering both would let a
# player spend a Rare scroll's whole count on one fact. The first entry of each
# type is the representative, since what the picker draws off it — its art, its
# masked name — is a property of the type rather than of the slot.
func carried_unidentified() -> Array:
	var seen: Dictionary = {}
	var out: Array = []
	for entry in GameState.loot_items:
		if not (entry is Dictionary) or is_identified(entry):
			continue
		var key: String = "%s/%s" % [entry.get("type", ""), entry.get("id", "")]
		# A weapon's roll is the PIECE's, not its kind's: each one is its own fact.
		if WeaponSystem.has_roll(entry):
			key += "/%d" % WeaponSystem.uid_of(entry)
		if seen.has(key):
			continue
		seen[key] = true
		out.append(entry)
	return out

# How a candidate reads in an identify picker, where the player is choosing
# between things they have not learned yet.
#
# IT IS THE MASK, ALWAYS, FOR EVERY KIND. This function used to hand back the
# scroll's REAL name — `s.display_name`, straight off the resource — and that made
# Scroll of Identify self-defeating: the picker it opened listed "Scroll of Fire,
# Scroll of Amnesia, Scroll of Remove Curse" and the player had their answer
# before they had chosen anything. Identifying one of them afterwards was a
# formality.
#
# The reason it did that was real at the time: every unidentified scroll wore the
# same parchment and the same words, so a picker that masked them was a list of
# identical rows, which is not a choice either. Both halves of that are fixed by
# the run dealing each scroll a title of its own (ScrollSystem.ensure_names) —
# "ZELGO MER" and "AH BLOTO FESTR" are as distinguishable as two names get and
# say nothing whatever about what is written underneath.
#
# So every kind now masks the same way, and `display_name` is already the mask
# for all three: a scroll's dealt title, a potion's colour, a pill's silence
# beside the capsule its row already draws (spec §4.3 — the "Known this run" fold
# never writes a colour down, and naming one here would hand back the deduction
# the three spare capsules exist to prevent).
func pick_label(entry: Dictionary) -> String:
	return display_name(entry)

# What the piece does, in one line, or the "you don't know yet" line when it is
# unidentified. The loot window's hover and the drop modal both quote this.
#
# ITS STUN AND SHIELD NUMBERS ARE LIVE (LiveNumbers): what an upgrade, a downgrade,
# Strength or Dexterity makes of them now. `rich` colours the ones that moved —
# green up, red down — for a surface that can draw it (HoverCard, LiveNumbers.body).
func description(entry: Dictionary, face_up: bool = true, rich: bool = false) -> String:
	var said: String = _description(entry, face_up, rich)
	match String(entry.get("type", "")):
		"weapon", "card":
			return said    # their own numbers are done inside (see _description)
	return live_text(entry, said, rich)

# The sheet's numbers in `text` as `entry` lays them now (see `description`).
# Upgrades and downgrades move only the kinds a piece grows (LootUpgrade.types_of),
# and only by what the player KNOWS of its roll; Strength and Dexterity on you
# move every piece's.
func live_text(entry: Dictionary, text: String, rich: bool = false) -> String:
	var stun := func(base: int) -> int:
		return GameLoop2.player_stun(&"stun", LootUpgrade.grow_number(entry, "stun", base, true))
	var shield := func(base: int) -> int:
		return shield_gain_now(LootUpgrade.grow_number(entry, "shield", base, true))
	return LiveNumbers.rewrite(text, stun, shield, rich, chance_favours(_rolling_def(entry)))

# The same for a RELIC's text (ItemData): no upgrades, so only Strength and
# Dexterity move it — and Luck its chances.
func item_text(item: ItemData, rich: bool = false) -> String:
	if item == null:
		return ""
	return LiveNumbers.rewrite(String(item.description),
		func(base: int) -> int: return GameLoop2.player_stun(&"stun", base),
		shield_gain_now, rich, chance_favours(item))

# The resource whose rolls a piece's text quotes, for `chance_favours`.
func _rolling_def(entry: Dictionary) -> Resource:
	var id := StringName(entry.get("id", ""))
	match String(entry.get("type", "")):
		"trinket":
			return Data.get_trinket(id)
		"bag":
			return Data.get_bag(id)
		"card":
			return Data.get_card(id)
	return null

# THE PERCENTS A PIECE ROLLS, and which way Luck steers each (LiveNumbers'
# CHANCE): {16.0: Favour.HIGH}. Read off what the piece really does, never its
# prose — every `chance` in its triggers, favoured as EffectSystem rolls it
# (`favour_of` its inner effect), plus the two rolls that live in a field of
# their own: the Crown's bonus level and a bag's extra Charge (both HIGH, as
# Overworld2 and GameState roll them).
static func chance_favours(def: Resource) -> Dictionary:
	var out: Dictionary = {}
	if def == null:
		return out
	if "triggers" in def:
		for trig in def.get("triggers"):
			if trig is Dictionary:
				_find_chances(trig.get("effects", []), out)
	for field in ["bonus_level_up_chance", "charge_bonus_chance"]:
		if field in def and float(def.get(field)) > 0.0:
			out[snappedf(float(def.get(field)) * 100.0, 0.1)] = Stats.Favour.HIGH
	return out

static func _find_chances(node, out: Dictionary) -> void:
	if node is Array:
		for n in node:
			_find_chances(n, out)
	elif node is Dictionary:
		if String(node.get("type", "")) == "chance" and node.get("effect") is Dictionary:
			out[float(node.get("percent", 0.0))] = EffectSystem.favour_of(node["effect"])
		for k in ["effect", "effects"]:
			if node.has(k):
				_find_chances(node[k], out)

# `text` with only Strength and Dexterity on you applied — for prose that belongs
# to no upgradeable piece (a relic, a weapon's passive line).
func bare_live(text: String, rich: bool = false) -> String:
	return LiveNumbers.rewrite(text,
		func(base: int) -> int: return GameLoop2.player_stun(&"stun", base),
		shield_gain_now, rich)

# A Shield gain of `n` as Dexterity on you lands it — only a gain grows, as in
# GameState.grant_run_stat; a downgraded card that takes Shield away does not.
static func shield_gain_now(n: int) -> int:
	return n + GameState.shield_gain_bonus() if n > 0 else n

func _description(entry: Dictionary, face_up: bool, rich: bool) -> String:
	match String(entry.get("type", "")):
		"scroll":
			var s: ScrollData = Data.get_scroll(StringName(entry.get("id", "")))
			if s == null:
				return ""
			if not ScrollSystem.is_identified(s.id):
				return UNKNOWN_TEXT
			# This file used to assemble the scroll's ops into words itself,
			# alongside a second copy in the collection's catalog. Both go through
			# ScrollSystem.scroll_text now, which prefers the sheet's authored
			# Description and assembles only as a fallback.
			return ScrollSystem.scroll_text(s)
		"pill":
			return PillSystem.description(entry)
		"potion":
			return PotionSystem.description(entry)
		"card":
			var said: String = CardSystem.description(entry, face_up)
			if not face_up:
				return said
			# The live numbers are the card's own sentence's; the upgrade line under
			# it says WHY they moved, and its "+1" is not one of them.
			said = live_text(entry, said, rich)
			var upgraded: String = LootUpgrade.card_line(entry)
			return said if upgraded == "" else "%s\n%s" % [said, upgraded]
		"wand":
			return WandSystem.description(entry)
		"trinket":
			var t: TrinketData = Data.get_trinket(StringName(entry.get("id", "")))
			return t.description if t != null else ""
		"bag":
			return bag_description(Data.get_bag(StringName(entry.get("id", ""))))
		"weapon":
			return weapon_description(entry, rich)
		"chest":
			return ChestLoot.description(entry)
	return ""

# "a", "a and b", "a, b and c".
static func _and_list(parts: Array) -> String:
	if parts.size() <= 1:
		return "" if parts.is_empty() else String(parts[0])
	return "%s and %s" % [", ".join(PackedStringArray(parts.slice(0, parts.size() - 1))),
		parts[-1]]

# What a weapon says about itself: the swing, what charges it, then its passive.
#
# The swing's Stun is the LIVE number (WeaponSystem.shown_stun): upgrades, a known
# roll, the auras beside it and Strength on you. `rich` colours it when it moved.
func weapon_description(entry: Dictionary, rich: bool = false) -> String:
	var w: WeaponData = WeaponSystem.def(entry)
	if w == null:
		return ""
	var now: int = GameLoop2.player_stun(&"stun", WeaponSystem.shown_stun(entry))
	var stun: String = str(now)
	if rich and now != w.stun:
		stun = LiveNumbers.colored(stun, now > w.stun)
	# The swing's statuses (Rusty Razor's Poison and Bleed) ride beside its Stun,
	# live too: Empty Syringe's +1 is in them (GameLoop2.player_stun).
	var parts: Array = ["%s Stun" % stun]
	for sid in w.statuses.keys():
		var base: int = int(w.statuses[sid])
		var lands: int = GameLoop2.player_stun(StringName(sid), base)
		var n: String = str(lands)
		if rich and lands != base:
			n = LiveNumbers.colored(n, lands > base)
		var sd: StatusData = Data.get_status(StringName(sid))
		parts.append("%s %s" % [n, sd.display_name if sd != null else String(sid).capitalize()])
	var laid: String = parts[0] if parts.size() == 1 \
		else "%s and %s" % [", ".join(parts.slice(0, parts.size() - 1)), parts[-1]]
	var swing: String = "Swing: %s to every enemy in a %s, aimed %s." % [
		laid, WeaponSystem.area_words(WeaponSystem.area_of(entry)), WeaponSystem.aim_words(w)]
	# A SWING THAT AIMS ITSELF AT WHOLE COLUMNS (Garlic, Soul Eater) is laid from
	# the front, so "in the front 2 columns" says it — not "in a 2 columns, aimed at
	# a fixed spot".
	var area_now: String = WeaponSystem.area_of(entry).to_lower()
	if w.aim == "none" and (area_now in ["col", "column"] \
			or RegEx.create_from_string("^\\d+ columns?$").search(area_now) != null):
		var cols: String = "column" if area_now in ["col", "column"] \
			else WeaponSystem.area_words(area_now)
		swing = "Swing: %s to every enemy in the front %s." % [laid, cols]
	if w.aim == "ray":
		# A ray's area is laid where the line strikes, not where it was aimed.
		var reach: String = "it" if w.area == "cell" \
			else "a %s round each" % WeaponSystem.area_words(w.area)
		swing = "Swing: fires %s, toward any square. %s to every enemy it hits%s." % [
			RayAim.words(w.bounce), laid,
			"" if w.area == "cell" else " and to every enemy in %s" % reach]
		if w.stun_on_hit and w.area != "cell":
			# Glacier: the Stun on what the ball hits, the statuses over the area.
			swing = "Swing: fires %s, toward any square. %s Stun to every enemy it hits, " \
				% [RayAim.words(w.bounce), stun] + "and %s to every enemy in %s." % [
				_and_list(parts.slice(1)), reach]
	elif w.stun_on_hit:
		swing = "Swing, aimed %s: %s Stun to the enemy there, and %s to every " \
			% [WeaponSystem.aim_words(w), stun, _and_list(parts.slice(1))] \
			+ "enemy in a %s." % WeaponSystem.area_words(WeaponSystem.area_of(entry))
	# THE TILE IT LAYS (Bag o' Glass), on the squares it covered, before any push.
	if w.tile != &"":
		var tile: TileEffectData = Data.get_tile(w.tile)
		var tname: String = tile.display_name if tile != null else String(w.tile).capitalize()
		var one: bool = w.aim != "ray" and WeaponSystem.area_of(entry).to_lower() in ["cell", "1x1"]
		swing += " Then lays %s on %s." % [tname,
			"that square" if one else "every square it covers"]
	if w.push > 0:
		swing += " Then pushes them %s %s." % [Plural.count(w.push, "square"),
			{"right": "back", "left": "forward", "up": "up", "down": "down"}.get(w.push_dir, "back")]
	# UPGRADES (LootUpgrade): for the run, and for this game only (Warped Tongs).
	if LootUpgrade.run_bonus(entry) > 0:
		swing += " Upgraded: +%d Stun." % LootUpgrade.run_bonus(entry)
	if LootUpgrade.game_bonus(entry) > 0:
		swing += " This game: +%d Stun more." % LootUpgrade.game_bonus(entry)
	# FOUND UNIDENTIFIED (docs/players-design.md §5): the roll, or that it is not
	# known yet.
	if not WeaponSystem.roll_known(entry):
		swing += " Unidentified: -2 to +2 Stun, learned on its first swing."
	elif WeaponSystem.roll_of(entry) > 0:
		swing += " Upgraded: +%d Stun." % WeaponSystem.roll_of(entry)
	elif WeaponSystem.roll_of(entry) < 0:
		swing += (" Cursed: %d Stun, and stuck where it sits until the curse is lifted."
			if WeaponSystem.is_cursed(entry) else " Downgraded: %d Stun (at least 1).") \
			% WeaponSystem.roll_of(entry)
	var replays: int = WeaponSystem.replays_of(entry)
	if replays > 0:
		swing += " Strikes %d times (%s)." % [1 + replays, Plural.count(replays, "Replay")]
	var lines: Array = [swing,
		"Charges when you complete its goal: %s (once per game, won or lost)." % w.goal]
	if w.description != "":
		lines.append(bare_live(w.description, rich))
	return "\n".join(lines)

# The Preference, or "" while the piece is unknown — hidden for both kinds, since
# it is the whole reason an unidentified consumable is a gamble (§4.1/§4.3).
func preference(entry: Dictionary) -> String:
	match String(entry.get("type", "")):
		"scroll":
			var s: ScrollData = Data.get_scroll(StringName(entry.get("id", "")))
			return s.preference if s != null and ScrollSystem.is_identified(s.id) else ""
		"pill":
			return PillSystem.preference(entry)
		"potion":
			return PotionSystem.preference(entry)
		"wand":
			return WandSystem.preference(entry)
		"card":
			# A card has no Preference and never will (docs/cards-design.md §2).
			# Preference is the label a GAMBLE wears so an unknown piece can hint at
			# its own risk; printing one over a line that already says "Gain +2
			# Health" would be the same fact twice, in a vaguer word.
			return ""
	return ""

# ===========================================================================
# The second verb (potions-design.md §4.2, §4.5)
# ===========================================================================

# Does this piece offer a THROW as well as a use? One kind answers yes, and only
# one — a scroll is read and a pill is swallowed, and neither has ever had a
# second thing you could do with it.
#
# AN UNKNOWN BOTTLE ALWAYS DOES, even the one that turns out to be Raise Level and
# fizzles on impact (§4.5). The button is hidden only for a KNOWN potion with
# nothing on its tile side, because there is nothing to aim; hiding it for
# unknowns would leak which bottles have no throw, which is exactly the fact the
# identification gamble is selling.
func can_throw(entry: Dictionary) -> bool:
	if String(entry.get("type", "")) != "potion":
		return false
	var p: PotionData = Data.get_potion(StringName(entry.get("id", "")))
	if p == null:
		return false
	return p.has_throw() or not PotionSystem.is_identified(p.id)

# ===========================================================================
# Aiming, and the charges behind it (docs/wands-design.md §4.2)
# ===========================================================================

# Must this piece be pointed at a square before it can resolve? Two kinds reach the
# board and they reach it differently, which is why this is not `can_throw`:
#
#   A POTION MAY BE AIMED. Throw is one of its two verbs and the player chooses;
#   quaffing it is the other answer and needs no cell at all.
#   A WAND MUST BE AIMED, or must not be, and the wand decides. There is no second
#   verb to fall back on — a ray with no square is a charge spent on nothing.
#
# So the potion arm is a capability and the wand arm is a requirement, and the
# modal reads them at different moments: one to decide whether to offer a button,
# this one to decide whether to open the picker before the button does anything.
func must_aim(entry: Dictionary) -> bool:
	if is_weapon(entry):
		return WeaponSystem.needs_aim(entry)
	# A CARD THAT HITS AN ENEMY IS POINTED AT ONE first (CardData.aim) — Pommel
	# Strike at a body, Cleave at a lane.
	if String(entry.get("type", "")) == "card":
		return CardSystem.needs_target(entry)
	if not is_wand(entry):
		return false
	return WandSystem.needs_target(entry)

# How many uses are left in this piece, and how many it can hold. `[0, 0]` for the
# four kinds that have no such number — a scroll is one use in the sense that it is
# gone afterwards, not in the sense that it is counting.
#
# This is the MECHANICAL count and every caller gets it, identified or not — what
# the pack is holding does not depend on what the player has worked out. Whether to
# SHOW it is `charges_known` below, and no screen should read one for the other.
func charges(entry: Dictionary) -> Array:
	if is_weapon(entry):
		return [WeaponSystem.charges_of(entry), WeaponSystem.max_charges(entry)]
	if not is_wand(entry):
		return [0, 0]
	return [WandSystem.charges_of(entry), WandSystem.max_charges(entry)]

# MAY THE PLAYER SEE THE COUNT? Only once the stick's type is identified (§6.2).
# The count used to be shown either way, on the argument that how many zaps are
# left is not part of the gamble. It is: an unknown wand you can count is a wand
# you can decide about on arithmetic instead of on the risk, and "one charge" is
# also the tell that separates the two Legendaries from everything else on the
# rarity ladder (§5). One zap answers both questions at once, which is what a zap
# is for.
#
# Every surface that draws the number goes through this, so the pack tile, the
# hover subtitle and the gamble line cannot come to different conclusions about
# the same stick.
func charges_known(entry: Dictionary) -> bool:
	return (is_wand(entry) and is_identified(entry)) or is_weapon(entry)

# Is this use context a throw? One reading of `ctx.verb`, here rather than at each
# call site, so "throw" can never be spelled two ways.
func is_throw(ctx: Dictionary) -> bool:
	return String(ctx.get("verb", "quaff")).to_lower() == "throw"

# What the button on a piece says. A potion's quaff is a QUAFF and not a "use":
# the whole point of the pair is that the player is choosing between two named
# things, and one of them being called by the generic word would make the choice
# read as "do it" versus "throw it".
func use_verb(entry: Dictionary) -> String:
	match String(entry.get("type", "")):
		"pill":
			return "Take Pill"
		"potion":
			return "Quaff"
		"card":
			return "Play Card"
		"weapon":
			return "Swing"
		"chest":
			return "Open"
		"wand":
			# NOT "Use". A wand is ZAPPED, and the word is doing work: it is the one
			# verb in the pack that does not mean the piece is gone afterwards.
			return "Zap"
	return "Read Scroll"

# What KIND of thing this is, in the words the player sees: Scroll, Pill, or the
# dose that announces itself.
func kind_name(entry: Dictionary) -> String:
	if String(entry.get("type", "")) == "pill" and PillSystem.is_golden(entry):
		return "Golden Horse Pill" if bool(entry.get("horse", false)) else "Golden Pill"
	if bool(entry.get("horse", false)):
		return "Horse Pill"
	match String(entry.get("type", "")):
		"pill":
			return "Pill"
		"potion":
			return "Potion"
		"card":
			# A CURSE CARD says so wherever its kind is named (docs/loot-passives.md §18).
			return "Curse Card" if GameState.is_curse_entry(entry) else "Card"
		"wand":
			return "Wand"
		"trinket":
			return "Trinket"
		"bag":
			return "Bag"
		"weapon":
			return "Weapon"
		"chest":
			return "Chest"
	return "Scroll"

# The hover model for a piece of loot, in the shape every other hover on the page
# uses (HoverCard). It lives here rather than on the loot window because four
# surfaces describe the same piece — the window's slots, the drop modal's offer,
# the drop modal's grid and the info card — and a description that differed
# between them would be four chances to say something slightly untrue.
func hover_card(entry: Dictionary, face_up: bool = true) -> Dictionary:
	var known: bool = is_identified(entry)
	var sub: String = kind_name(entry)
	if known and preference(entry) != "":
		sub += "  ·  %s" % preference(entry)
	# A WAND'S CHARGES, ONCE THE STICK IS KNOWN (docs/wands-design.md §6.2). It
	# rides the subtitle rather than the body, beside the Preference, because it is
	# the same sort of fact — what this piece IS, rather than what it does — and it
	# is hidden for the same reason the Preference beside it is.
	if charges_known(entry):
		var bar: Array = charges(entry)
		sub += "  ·  %d / %d %s" % [int(bar[0]), int(bar[1]),
			Plural.word(int(bar[1]), "charge")]
	# A FACE-DOWN CARD'S HOVER SAYS ITS DECK AND STOPS (docs/cards-design.md §3).
	# The token on the square already draws the deck's icon, so the hover naming it
	# is the picture in words — and the note is the one thing the player can act on:
	# the way to read a card is to pick it up, which costs a slot and is the whole
	# decision the floor is asking.
	#
	# It is the only masked hover in the project that a KNOWN piece gets, which is
	# why it cannot ride on `known` — a card is known and face-down at the same time,
	# and those are two different facts about it.
	if not face_up and String(entry.get("type", "")) == "card":
		return {
			"title": display_name(entry, false),
			"subtitle": "Card  ·  face down",
			"accent": LOOT_COLOR,
			"art": art_texture(entry, false),
			"lines": [description(entry, false)],
			"note": "▸ Pick it up to turn it over.",
		}
	var lines: Array = [description(entry, true, true)]
	var note: String = ""
	# A BAG SAYS HOW TO PLACE IT (docs/loot-passives.md §6): it is the one piece
	# that goes onto the EDGE of the pack rather than into it, and turns.
	if is_bag(entry):
		var b: BagData = Data.get_bag(StringName(entry.get("id", "")))
		if b != null:
			sub += "  ·  %dx%d" % [b.size.x, b.size.y]
		note = "▸ Drag it onto the edge of your pack. R or right-click turns it."
	# A PASSIVE PIECE SAYS SO, and says what it is doing from where it sits
	# (docs/loot-passives.md §2): a Blueprint names what it is copying right now,
	# which is the one thing about it that changes when the pack is rearranged.
	if LootPassives.is_passive(entry):
		# THE SHEET'S TYPE, not a fixed word (the `Type` column): a food says Charged.
		var def: Resource = LootPassives.def_for(entry)
		sub += "  ·  %s" % type_label(entry)
		# WHAT IT IS, as plain words (the owner, 21 Dec 2026): Harvest's "each
		# different Food touching it" and Brick's "per adjacent Structure" need the
		# player to see which pieces count. A tag, not a keyword: no hover card.
		if def is TrinketData:
			for tag in PLAIN_TAGS:
				if (def as TrinketData).tags.has(tag):
					sub += "  ·  %s" % String(tag).capitalize()
		note = "▸ Works while it is in your pack — never spent."
		# A CURSE CARD names its KEYWORDS beside its type (docs/loot-passives.md
		# §18): "Curse Card · Curse · Eternal". Its line says what each one means.
		var curse: CardData = GameState.curse_def(entry)
		if curse != null:
			for k in curse.keywords:
				sub += "  ·  %s" % k
			note = "▸ A curse: it stays in your pack and can't be thrown away."
		var dir: String = LootPassives.facing(entry, def)
		if dir != "":
			var where: String = {"right": "to its right", "down": "below it",
				"left": "to its left", "up": "above it"}.get(dir, "to its right")
			var slot: int = _carried_slot(entry)
			if slot >= 0:
				var copying: String = LootPassives.copying_name(slot)
				lines.append("Copying: %s" % copying if copying != ""
					else "Copying nothing — put a piece of loot %s." % where)
				# Copying a piece you USE makes it one (§2): it goes when it is used.
				if not LootPassives.usable_copy(GameState.loot_index_at_slot(slot)).is_empty():
					sub = sub.replace("  ·  Passive", "")
					note = "▸ Use it as the piece it copies — it is spent doing it."
			lines.append("Copies the piece %s. Turn it (R while dragging) to aim it." % where)
		var grown: int = int(entry.get("counter", 0))
		if grown != 0:
			lines.append("Grown by %+d so far." % grown)
		# HOW FAR ALONG an enemy-defeat trigger is, and what food is speeding it (§11).
		var at: int = _carried_slot(entry)
		var progress: Dictionary = LootPassives.kill_progress(GameState.loot_index_at_slot(at)) \
			if at >= 0 else LootPassives.entry_progress(entry)
		if not progress.is_empty():
			# CHARGES, not a kill count (docs/loot-passives.md §11): a defeated enemy
			# is one charge and anything that charges loot is another.
			if bool(progress.get("ready", false)):
				lines.append("READY — it pays on its next charge (%d / %d)." % [
					int(progress["need"]), int(progress["need"])])
			else:
				lines.append("%d / %d %s toward the next one." % [
					int(progress["have"]), int(progress["need"]),
					Plural.word(int(progress["need"]),
						String(progress.get("unit", "charge")))])
			var foods: Array = progress.get("foods", [])
			if not foods.is_empty():
				var names: Array = foods.map(func(f): return Data.get_trinket(f).display_name)
				lines.append("Needs %d fewer for the food beside it: %s." % [
					foods.size(), ", ".join(names)])
		# THE ONE PART OF THE FOOD RULE THE HARVEST KEYWORD LEAVES OUT (§11): a
		# food moved beside another can already hold enough, and waits for a charge.
		if def is TrinketData and (def as TrinketData).is_food() and not progress.is_empty():
			lines.append(FOOD_RULE)
	# A WAND SAYS HOW IT AIMS, known or not (the owner, Oct 2026): the Aim is
	# public, so the choice of where to zap a mystery stick is an informed one.
	# What it does stays behind identification (WandSystem.needs_target).
	if is_wand(entry):
		var wd: WandData = WandSystem.data_for(entry)
		if wd != null:
			lines.append(WandSystem.aim_text(wd))
	if is_weapon(entry):
		lines.append_array(_weapon_lines(entry))
		note = "▸ Complete its goal in a game for +1 Charge. Full: Swing it at the board."
	var cells: Vector2i = GameState.piece_size(entry)
	if cells != Vector2i.ONE:
		sub += "  ·  %dx%d" % [cells.x, cells.y]
	# A USABLE CARD SAYS SO TOO, in the same place (the sheet's `Type`).
	if String(entry.get("type", "")) == "card" and not LootPassives.is_passive(entry):
		sub += "  ·  %s" % type_label(entry)
	return {
		"title": display_name(entry),
		"subtitle": sub,
		"accent": LOOT_COLOR,
		"art": art_texture(entry),
		"lines": lines,
		# NO NOTE ON AN UNKNOWN PIECE. It used to carry "Using it is how you learn
		# what it is", which is the same advice the ??? above it already gives and the
		# Use button under it already offers.
		"note": note,
		# Rest on it and its keywords are explained below it (docs/text-pass.md §0).
		"keywords": true,
	}

# THE FOOD RULE, as the game says it wherever a food is described.
# The rest (each different Food touching it needs 1 fewer) is the Harvest keyword's.
const FOOD_RULE := "If a move leaves it with enough Charges, it pays on its next one."

# The sheet tags a card shows by name on its type line ("· Food", "· Structure").
const PLAIN_TAGS := ["food", "structure"]

# The sheet's `Type` for a card or a trinket ("Usable", "Passive", "Charged") —
# the chip the Description no longer has to say. "" for every other kind.
func type_label(entry: Dictionary) -> String:
	var id := StringName(entry.get("id", ""))
	match String(entry.get("type", "")):
		"trinket":
			var t: TrinketData = Data.get_trinket(id)
			return t.loot_type if t != null else "Passive"
		"card":
			var c: CardData = Data.get_card(id)
			return c.loot_type if c != null else ""
	return ""

# What a carried weapon's hover adds under its description: how hard it hits right
# now and where that comes from, and how far it is from a swing.
func _weapon_lines(entry: Dictionary) -> Array:
	var out: Array = []
	var slot: int = _carried_slot(entry)
	if slot >= 0:
		var index: int = GameState.loot_index_at_slot(slot)
		var parts: Array = WeaponSystem.stun_parts(index)
		if parts.size() > 1:
			var bits: Array = []
			for i in range(1, parts.size()):
				bits.append("+%d %s" % [int(parts[i]["amount"]), String(parts[i]["from"])])
			out.append("Stun now: %d (%s)." % [WeaponSystem.stun_for(index), ", ".join(bits)])
	if WeaponSystem.is_ready(entry):
		out.append("READY to swing.")
	else:
		out.append("Needs %s to swing." % Plural.count(WeaponSystem.room(entry), "more charge"))
	if slot >= 0 and not WeaponSystem.goal_open(entry):
		out.append("Its goal already charged it this game.")
	return out

# The pack slot of a carried entry — found by IDENTITY, since two copies of one
# piece are equal Dictionaries — or -1 when it is not in the pack (an offer, a floor
# piece).
func _carried_slot(entry: Dictionary) -> int:
	var at: int = GameState.loot_index_of(entry)
	return GameState.loot_slot_of(at) if at >= 0 else -1
