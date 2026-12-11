extends Node

# PillSystem (autoload) — the games-first (2.0) PILL brain
# (docs/games-first-redesign.md §4.3). Pills are the scroll's identification
# minigame (§4.1) held by a COLOUR instead of by a type, which changes three
# things and leaves everything else the same shape as ScrollSystem:
#
#   * THERE IS NO MYSTERY ART. A scroll hides behind one shared Unidentified.png;
#     a pill always shows its capsule, because the capsule is the thing being
#     learned. What an unidentified pill hides is its NAME and its Preference.
#   * THE ALPHABET IS DEALT PER RUN. 13 colours on disk, 10 pills, so every run
#     binds all ten and leaves three colours meaning nothing — which is what stops
#     the tenth pill from being deducible once the other nine are known.
#   * EVERY PILL IS TWO DOSES. A drop rolls HORSE_CHANCE to arrive oversized and
#     read the row's horse_effect instead. The roll belongs to the piece of loot,
#     not to the type, so one colour can be carried both ways at once — and
#     identification is the COLOUR's, so learning either dose learns both.
#
# Taking a pill identifies its colour (learn-by-use) and applies one dose's ops.
# Ops that mutate the run resolve here; ops that need overworld movement come back
# as `requests` for the calling UI to fulfil, exactly as ScrollSystem's do.
#
# Content lives in the `pills2.0` sheet of tools/Roguelikes.xlsx, generated into
# data/pills2.0/*.tres by tools/generate_pill2_tres.py.

const PILL_COLOR := Color(0.45, 0.78, 0.55)

# The 13 capsules in images2.0/pills/. A const list rather than a directory scan:
# the deal has to be reproducible from the save (pill_color_map stores names, not
# indices), and a colour going missing from disk should fail as one broken texture
# rather than as a silently smaller alphabet. test_pill_system.gd checks the list
# against the folder, so adding art without adding it here is caught.
const COLORS := [
	"BlackYellow", "BlueBlue", "BlueCyan", "OrangeOrange", "PinkRed",
	"RedSpecled", "SpottedWhiteWhite", "WhiteBlack", "WhiteBlue", "WhiteCyan",
	"WhiteWhite", "WhiteYellow", "YellowOrange",
]

# The chance a dropped pill arrives as the horse dose (§4.3).
const HORSE_CHANCE := 0.05

# GOLDEN PILLS (The Binding of Isaac: Repentance; the owner, 6 Dec 2026). A golden
# capsule is not one of the ten: every time it is taken it does a RANDOM pill's
# dose, good or bad, and it stays in the pack afterwards unless a 10% roll uses it
# up. A golden horse pill does the horse dose every time.
#
# ISAAC'S POOL WOULD BE EMPTY HERE. There a gold pill rolls only effects that are
# NOT in the run's pill pool; this game deals all ten pills a colour every run (the
# three spare colours mean nothing), so "the pills the run left out" is no pills.
# The owner's call: any of the ten.
#
# IT TEACHES NOTHING. The log says which pill it acted as this time, but no colour
# is identified by it — the capsule the player swallowed was gold, not the colour
# that pill wears this run.
#
# The odds are Isaac's own, per pill drop: 0.7% golden, 0.06% golden horse.
const GOLDEN_ID := &"golden_pill"
const GOLDEN_CHANCE := 0.007
const GOLDEN_HORSE_CHANCE := 0.0006
const GOLDEN_VANISH_CHANCE := 0.10
# Its own capsule art, beside the colours in images2.0/pills/ (and its horse twin,
# `GoldHorse.png`). Not in COLORS: the deal must never hand a pill the gold.
const GOLDEN_ART := "Gold"

# Is this pack entry a golden pill? The flag is what says so; the id is a
# sentinel no PillData answers to, so anything that looks a golden entry up in
# the catalog finds nothing rather than a pill it is not.
func is_golden(entry: Dictionary) -> bool:
	return bool(entry.get("golden", false))

func golden_entry(horse: bool = false) -> Dictionary:
	return {"type": "pill", "id": GOLDEN_ID, "horse": horse, "golden": true}

# Does the golden pill just taken stay in the pack? 90%, Isaac's odds. Luck leans
# AWAY from the 10% (Favour.LOW: success is the bad outcome).
func golden_vanishes(rng: RandomNumberGenerator = null) -> bool:
	return Stats.roll_chance(rng if rng != null else Stats.run_rng(),
		GOLDEN_VANISH_CHANCE * 100.0, Stats.Favour.LOW)

# ===========================================================================
# The run's alphabet: which colour means which pill
# ===========================================================================

# Deal every pill a distinct colour, once per run. There are more colours than
# pills, so the leftovers are exactly the "sitting out" set — nothing has to
# choose them, they are what is left when all ten are bound.
#
# Idempotent: a run reloaded from a save already has its map and must keep it, or
# the alphabet the player spent the run learning would be redealt underneath them.
func ensure_colors() -> void:
	if not GameState.pill_color_map.is_empty():
		return
	var pills: Array = Data.all_pills()
	if pills.is_empty():
		return
	# Every capsule is its own colour word, so the deal is the shuffled bag
	# (LootSystem.deal_looks, the one deal every alphabet shares).
	GameState.pill_color_map.merge(LootSystem.deal_looks(pills, COLORS,
		func(c): return c, "PillSystem"))

# The art base a pill wears this run ("BlueCyan"), or "" if it was never dealt one.
func color_for(id: StringName) -> String:
	ensure_colors()
	return String(GameState.pill_color_map.get(String(id), ""))

# The pill a colour means this run, or null. The reverse lookup the loot window's
# tooltip uses when it wants to say what a known capsule is without holding one.
func pill_for_color(color: String) -> PillData:
	ensure_colors()
	var id: StringName = LootSystem.look_owner(GameState.pill_color_map, color)
	return Data.get_pill(id) if id != &"" else null

# The colours this run dealt to nothing. Not used by the game — a pill can only
# drop as one of the ten — but it is the fact the design rests on, so a test can
# assert it rather than trusting the arithmetic.
func unused_colors() -> Array:
	ensure_colors()
	return LootSystem.unused_looks(GameState.pill_color_map, COLORS)

# ===========================================================================
# Identification (the colour's, not the dose's)
# ===========================================================================

func is_identified(id: StringName) -> bool:
	# A golden pill is always known for what it is: a random pill every time.
	return id == GOLDEN_ID or GameState.identified_pill_types.has(id)

# Reveals a pill's colour for the rest of the run. Returns true if this call newly
# identified it, so callers can show a one-time toast. Both doses are covered:
# a horse pill is the same capsule at a bigger size, and learning one and not the
# other would mean the player who took the rare dose knows less than the one who
# took the common one.
# `announce` is FALSE when the caller does not yet know whether the use will land
# (see the spend paths): the type goes on the identified list straight away, so the
# effect itself can see it — Amnesia's whole trick is forgetting the name it has
# just taught — and the toast waits until the use is known to have done something.
# A use that turns out to have done nothing calls `unidentify` and no toast was
# ever shown.
func identify(id: StringName, announce: bool = true) -> bool:
	# The golden pill's sentinel is not a type to learn (it hides nothing).
	if id == &"" or id == GOLDEN_ID or GameState.identified_pill_types.has(id):
		return false
	GameState.identified_pill_types.append(id)
	if announce:
		announce_identified(id)
	return true

# The toast on its own, so a spend path can record the type now and say so
# later — see the `announce` argument above.
func announce_identified(id: StringName) -> void:
	# Named on screen now, so the Collection may show it (GameStats.seen).
	GameStats.mark_seen("pill", id)
	var p: PillData = Data.get_pill(id)
	var nm: String = p.display_name if p != null else String(id)
	Notifications.notify("Identified: %s!" % nm, PILL_COLOR)

func unidentify(id: StringName) -> void:
	GameState.identified_pill_types.erase(id)

# ===========================================================================
# Display: names, art
# ===========================================================================

# What a carried pill is called. An unknown capsule says only what it looks like;
# a known one says what it is, and the horse dose says so out loud because the
# oversized art is the one thing the player can always read off the tile.
#
# BAD TRIP NAMES ITSELF FROM YOUR HEALTH (§4.3): a dose that would take the last
# Health heals to full instead, so an identified Bad Trip reads "Full Health"
# while you are in death range and "Bad Trip" the rest of the time. The label
# follows what the pill would DO right now, which is why two colours can both
# claim to be Full Health — and why this cannot be a stored name.
func display_name(entry: Dictionary) -> String:
	var horse: bool = bool(entry.get("horse", false))
	if is_golden(entry):
		return "Golden Horse Pill" if horse else "Golden Pill"
	var pill: PillData = Data.get_pill(StringName(entry.get("id", "")))
	if pill == null:
		return "Horse Pill" if horse else "Pill"
	if not is_identified(pill.id):
		return "Unidentified Horse Pill" if horse else "Unidentified Pill"
	var nm: String = pill.display_name
	if would_save_you(pill, horse):
		var swap: PillData = Data.get_pill(&"full_health")
		if swap != null:
			nm = swap.display_name
	return "Horse %s" % nm if horse else nm

# The line an identified pill's card shows for the dose being held, with the same
# health-dependent swap the name gets — a card promising −4 Health beside a name
# that says Full Health would be describing a different pill.
func description(entry: Dictionary) -> String:
	var horse: bool = bool(entry.get("horse", false))
	if is_golden(entry):
		return golden_text(horse)
	var pill: PillData = Data.get_pill(StringName(entry.get("id", "")))
	if pill == null:
		return ""
	if not is_identified(pill.id):
		return LootSystem.UNKNOWN_TEXT
	if would_save_you(pill, horse):
		return "It would kill you, so it does the opposite: heal to full health."
	return pill.line(horse)

# The Preference, or "" while the colour is unknown — the gamble is only a gamble
# because this is hidden, exactly as it is for a scroll.
func preference(entry: Dictionary) -> String:
	# A golden pill is a gamble every time it is taken, and the gamble is the whole
	# of what there is to know about it.
	if is_golden(entry):
		return "Neutral"
	var pill: PillData = Data.get_pill(StringName(entry.get("id", "")))
	if pill == null or not is_identified(pill.id):
		return ""
	return pill.preference

# Would this dose, taken right now, kill the player — and therefore heal them to
# full instead? Reads the dose's own `lethal=` op (Bad Trip's, and only its), so
# the horse dose's bigger number moves the threshold with it.
func would_save_you(pill: PillData, horse: bool) -> bool:
	if pill == null:
		return false
	for op in pill.ops(horse):
		if not (op is Dictionary):
			continue
		if String(op.get("op", "")) != "lose_hp":
			continue
		if String(op.get("lethal", "")) != "heal_full":
			continue
		# Against the Health AND the Shields a bill falls through to (GameState.
		# change_hp): with Shields behind it the dose is no longer the one that kills.
		if GameState.health_and_shields() <= _scaled_value(op, "value", 1):
			return true
	return false

# The capsule. Always the colour's own art, identified or not — the whole point of
# a pill is that you can see it and not know it. Falls back to the normal dose's
# art when a horse file is missing, and to null when the colour is unknown, which
# only a pill that was never dealt one can be.
func art_texture(entry: Dictionary) -> Texture2D:
	var color: String = _art_base(entry)
	if color == "":
		return null
	if bool(entry.get("horse", false)):
		var horse_tex: Texture2D = _load_color("%sHorse" % color)
		if horse_tex != null:
			return horse_tex
	return _load_color(color)

# Which capsule a pack entry wears: the gold for a golden pill, else its pill's
# colour this run.
func _art_base(entry: Dictionary) -> String:
	if is_golden(entry):
		return GOLDEN_ART
	return color_for(StringName(entry.get("id", "")))

# What a golden pill's card says it does — the same words whether or not anything
# about the run is known, since there is nothing hidden in it.
func golden_text(horse: bool = false) -> String:
	return ("Each time you take it, it does the %s of a random pill — any of the "
		+ "ten, good or bad. It stays in your pack, with a %d%% chance to be used up "
		+ "each time. Taking it teaches you no colour.") % [
		"horse dose" if horse else "effect", int(round(GOLDEN_VANISH_CHANCE * 100.0))]

func _load_color(base: String) -> Texture2D:
	var path := "res://images2.0/pills/%s.png" % base
	if not ResourceLoader.exists(path):
		return null
	return load(path)

# HOW MUCH BIGGER THIS DOSE DRAWS THAN A NORMAL ONE (§4.3).
#
# "Because the art is visibly oversized, the player always knows a horse pill is a
# horse pill" — which was not true of anything on screen. Every surface drew loot
# through UITheme.crisp_tex, which fits the art to a FIXED box (34 in the window,
# 72 on the drop, 96 on the use), and a box that does not care how big the source
# is renders a 19px capsule and a 25px one at exactly the same size. The one tell
# the design promises was being scaled away by the thing drawing it.
#
# So the box takes its size from the art instead: the horse dose's own file is
# ~1.3x the normal dose's, and this returns that ratio for the caller to scale by.
# MEASURED rather than hardcoded, so redrawing the horse art bigger makes it draw
# bigger — the alternative is a constant that silently stops matching the pictures.
# Falls back to 1.0 for anything that isn't a horse dose, or whose pair can't be
# measured (a colour with no horse file already falls back to the normal art).
func art_scale(entry: Dictionary) -> float:
	if not bool(entry.get("horse", false)):
		return 1.0
	var color: String = _art_base(entry)
	if color == "":
		return 1.0
	var horse: Texture2D = _load_color("%sHorse" % color)
	var normal: Texture2D = _load_color(color)
	if horse == null or normal == null or normal.get_height() <= 0:
		return 1.0
	return maxf(1.0, float(horse.get_height()) / float(normal.get_height()))

# ===========================================================================
# Rolling one as loot
# ===========================================================================

# A dropped pill: a flat pick over the catalog, then the 5% horse roll. Flat
# because a pill has no rarity (§4.3) — it is one of the ten the run dealt, and
# weighting them would mean a colour the player never sees is a colour they can
# never learn. Returns {} when no pills are loaded.
func roll_pill_loot(rng: RandomNumberGenerator = null) -> Dictionary:
	var pills: Array = Data.all_pills()
	if pills.is_empty():
		return {}
	var r: RandomNumberGenerator = rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.randomize()
	ensure_colors()
	var pill: PillData = pills[r.randi_range(0, pills.size() - 1)]
	var horse: bool = r.randf() < HORSE_CHANCE
	# THE GOLDEN ROLL comes AFTER the ordinary two, so a seeded draw still picks the
	# pill and the dose it always did and only the rare gold replaces it. Luck is for
	# it (Favour.HIGH): a capsule that keeps giving is the better drop. Which of the
	# two golds it is splits Isaac's 0.7% : 0.06% with Luck out of it.
	var golden_total: float = GOLDEN_CHANCE + GOLDEN_HORSE_CHANCE
	if Stats.roll_chance(r, golden_total * 100.0, Stats.Favour.HIGH):
		return golden_entry(r.randf() < GOLDEN_HORSE_CHANCE / golden_total)
	return {"type": "pill", "id": pill.id, "horse": horse}

# ===========================================================================
# Taking one
# ===========================================================================

# Take `entry` ({type, id, horse}): identify its colour, then apply the dose.
# Returns { "logs": Array[String], "requests": Array[Dictionary] } — the same
# contract ScrollSystem.read_scroll answers with, so one caller can spend either.
#   ctx (optional): { "rng": RandomNumberGenerator }
func take_pill(entry: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var out := {"logs": [], "requests": []}
	var horse: bool = bool(entry.get("horse", false))
	var rng: RandomNumberGenerator = ctx.get("rng")
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	if is_golden(entry):
		return _take_golden(horse, rng, out)
	var pill: PillData = Data.get_pill(StringName(entry.get("id", "")))
	if pill == null:
		return out

	# LEARN-BY-USE, AND LEARN THE TRUTH — but only when the dose DID something.
	#
	# RECORDED FIRST AND ROLLED BACK IF IT DID NOT (see ScrollSystem.read_scroll for
	# the same shape and the same reason): the horse Amnesia forgets every
	# identified piece of loot INCLUDING the name it has just taught, so the ops
	# have to run against a run that already knows this colour. The toast is what
	# waits until the dose is known to have landed.
	#
	# What is recorded is the pill that was actually in the capsule: Lucky Foot
	# changes the outcome, never the fact (§4.3), and a version that identified what
	# you GOT would start lying to the player the moment the relic left the pack.
	var newly: bool = identify(pill.id, false)

	var ops: Array = pill.ops(horse)
	if GameState.pills_reroll_positive() and pill.is_negative():
		var lucky: PillData = _reroll_positive(pill, rng)
		if lucky != null:
			# The horse dose rerolls into the OTHER pill's horse dose: the size of
			# the capsule is what you were handed, and the Foot is not holding a
			# smaller one.
			ops = lucky.ops(horse)
			out["logs"].append("Lucky Foot turns it into %s%s." % [
				"Horse " if horse else "", lucky.display_name])
	elif would_save_you(pill, horse):
		ops = [{"op": "heal_full"}]

	# WHAT THIS DOSE MAY NOT MAKE THE RUN FORGET. The horse dose spares nothing —
	# "every identified piece of loot" has always included the lesson taking it
	# just taught. The NORMAL dose spares itself, which is the rule the file has
	# stated since Amnesia shipped ("its colour is learned from the NORMAL dose,
	# which forgets a curse's worth of other things and not this") and which only
	# became reachable when the sheet gave the normal dose a `forget loot 1` of its
	# own. Without it, a normal Amnesia taken when nothing else is known forgets
	# the only thing there was to forget — itself — and the pill becomes one the
	# run can never hold on to.
	var spare: StringName = &"" if horse else pill.id
	var landed: bool = false
	for op in ops:
		if op is Dictionary:
			landed = _apply_one(op, out, rng, spare) or landed
	# Nothing happened means nothing was learned: a capsule whose every op no-opped
	# — a 48 Hour Energy taken with nothing chargeable in the pack, an Amnesia with
	# nothing known to forget — showed the player nothing about what the colour
	# means, so the colour goes back to being unlearned.
	if not landed:
		if newly:
			unidentify(pill.id)
	elif newly and is_identified(pill.id):
		# …and not when the dose forgot it again on purpose: the horse Amnesia takes
		# its own name with it, and a toast for a name the run no longer holds would
		# be the capsule lying about what it did.
		announce_identified(pill.id)
	return out

# A GOLDEN PILL, TAKEN: one random pill's dose (its horse dose for a golden horse
# pill), with everything a pill is subject to applied to it the same way — Lucky
# Foot turns a negative roll positive, Sacred Bark doubles it, and a Bad Trip that
# would kill you heals you to full. Whether the capsule stays in the pack is the
# spend path's call (LootSystem.use_loot), made before this runs.
#
# Nothing is identified and nothing is spared: the gold is not any colour, so the
# rolled pill's colour stays as unknown as it was (the owner's call), and a normal
# Amnesia rolled here has no lesson of its own to keep.
func _take_golden(horse: bool, rng: RandomNumberGenerator, out: Dictionary) -> Dictionary:
	var pills: Array = Data.all_pills()
	if pills.is_empty():
		return out
	var pill: PillData = pills[rng.randi_range(0, pills.size() - 1)]
	var ops: Array = pill.ops(horse)
	var acted_as: String = pill.display_name
	if GameState.pills_reroll_positive() and pill.is_negative():
		var lucky: PillData = _reroll_positive(pill, rng)
		if lucky != null:
			ops = lucky.ops(horse)
			# Said AFTER the roll (the push_front below): it rolled the bad one, and
			# the Foot is what changed it — the same two facts a coloured pill reports.
			out["logs"].append("Lucky Foot turns it into %s%s." % [
				"Horse " if horse else "", lucky.display_name])
	elif would_save_you(pill, horse):
		ops = [{"op": "heal_full"}]
		var swap: PillData = Data.get_pill(&"full_health")
		if swap != null:
			acted_as = swap.display_name
	out["logs"].push_front("The golden pill acts as %s%s." % [
		"Horse " if horse else "", acted_as])
	out["golden_as"] = pill.id
	for op in ops:
		if op is Dictionary:
			_apply_one(op, out, rng)
	return out

# Lucky Foot's pool: every Positive pill, INCLUDING the ones whose colours are
# sitting out this run. It rolls over pills rather than over what dropped, so the
# Foot can hand you a pill no capsule in this run means — which is the only reading
# that doesn't make the relic weaker in a run that happened to bench the good ones.
func _reroll_positive(_from: PillData, rng: RandomNumberGenerator) -> PillData:
	var pool: Array = Data.pills_with_preference("Positive")
	if pool.is_empty():
		return null
	return pool[rng.randi_range(0, pool.size() - 1)]

# ===========================================================================
# The ops
# ===========================================================================

# Which of an op's numbers Sacred Bark's "double the effect" actually doubles
# (§8), named per op exactly as ScrollSystem's table is. A teleport's `spread` is
# absent for the same reason it is there: doubling how far a landing may VARY is
# not twice the pill, it is a worse one. `add_curse` scales its count, so a
# doubled Amnesia is two curses rather than one bigger nothing.
const LOOT_SCALED_FIELDS := {
	"gain_stat": ["value"],
	"lose_stat": ["value"],
	"gain_hp": ["value"],
	"gain_max_hp": ["value"],
	"lose_max_hp": ["value"],
	"lose_hp": ["value"],
	"charge": ["count"],
	"forget": ["count"],
	"add_curse": ["count"],
}

# One field of an op as it resolves for THIS player, Sacred Bark folded in.
func _scaled_value(op: Dictionary, field: String, fallback: int) -> int:
	return LootOps.scaled_value(op, field, fallback, LOOT_SCALED_FIELDS)

# One dose clause. Returns whether it actually DID anything — a dose whose every
# clause no-opped is what leaves a capsule unidentified (see take_pill).
# `spare` is the one loot id this dose must not un-identify — the pill being
# swallowed, on a normal dose. Only `forget` reads it; every other op ignores it.
func _apply_one(op: Dictionary, out: Dictionary, rng: RandomNumberGenerator,
		spare: StringName = &"") -> bool:
	var verb := String(op.get("op", ""))
	match verb:
		"gain_stat", "lose_stat":
			return _apply_stat(op, verb == "lose_stat", out)
		"gain_hp":
			return LootOps.gain_hp(_scaled_value(op, "value", 1), out)
		"gain_max_hp":
			return LootOps.gain_max_hp(_scaled_value(op, "value", 1), out)
		"lose_max_hp":
			# The deliberate NON-mirror (§3): the room goes, the Health stays, and
			# only moves when it no longer fits.
			var down: int = _scaled_value(op, "value", 1)
			GameState.set_max_hp(maxi(0, GameState.max_hp - down), false)
			out["logs"].append("You lose %d Max Health." % down)
			return true
		"lose_hp":
			var dmg: int = _scaled_value(op, "value", 1)
			GameState.change_hp(-dmg)
			out["logs"].append("You lose %d Health." % dmg)
			return true
		"heal_full":
			GameState.set_hp(GameState.max_hp)
			out["logs"].append("You are healed to full.")
			return true
		"add_curse":
			return _add_curses(op, out, rng)
		"forget":
			return _forget(op, out, rng, spare)
		"charge":
			return _charge(op, out, rng)
		"teleport":
			# Telepills — movement belongs to the overworld, so it comes back as a
			# request the way a scroll's does rather than reaching into the map here.
			out["requests"].append(LootOps.teleport_request(op))
			# A REQUEST IS SOMETHING HAPPENING. The move is fulfilled by the overworld
			# a moment later rather than here, and a Telepill that identified nothing
			# because this file had not moved the player yet would be the one dose you
			# could take all run without learning it.
			return true
		_:
			push_warning("PillSystem: unknown effect op '%s'" % verb)
			return false

# --- gain_stat / lose_stat --------------------------------------------------
# Both directions of the same verb, so Luck Up and Luck Down cannot drift apart.
# `bonus_shields` is the one stat here that is not an ordinary run stat: it is the
# pool that does not expire (§4.3), and it is granted through the same path so a
# pill has no privileged way to reach it that an item wouldn't have.
func _apply_stat(op: Dictionary, negative: bool, out: Dictionary) -> bool:
	var stat: String = String(op.get("stat", ""))
	if stat == "":
		return false
	var amount: int = _scaled_value(op, "value", 1)
	if amount == 0:
		return false
	var got: int = GameState.grant_run_stat(stat, -amount if negative else amount)
	if not negative:
		amount = got   # what landed, Dexterity on a Shield included
	# The sign belongs to the NUMBER, not to the verb. Splitting the format three
	# ways put a space between them — "You gain + 1 Luck." — which nobody caught
	# while these lines only ever went to the run log, and which is the first thing
	# you read on the screen that now says what a pill did.
	out["logs"].append("You %s %s." % [
		"lose %d" % amount if negative else "gain +%d" % amount, _pretty(stat)])
	return true

func _pretty(stat: String) -> String:
	return stat.capitalize()

# --- add_curse (Amnesia) ----------------------------------------------------
# A CURSE CARD (docs/loot-passives.md §18), placed in the pack on the loot modal.
# `random` picks from the whole authored set each time rather than once and
# repeated, so a doubled Amnesia is two DIFFERENT curses where it can be.
func _add_curses(op: Dictionary, out: Dictionary, rng: RandomNumberGenerator) -> bool:
	# NO MORE CURSES THAN THE PACK HAS CELLS. A curse never leaves the pack, so
	# past one per cell none can land: each further one is a placement screen that
	# closes with it unplaced. Sacred Bark multiplies its copies together, and a
	# test bot run with 14 of them (x16,384) echoed an Amnesia into 16,384 of those
	# screens, freezing the game for 145 s on "Take Pill" (9 Dec 2026).
	var count: int = clampi(_scaled_value(op, "count", 1), 1,
		maxi(1, GameState.loot_capacity()))
	var named := StringName(String(op.get("curse", "random")))
	var taken: Array = []
	for _i in range(count):
		var id: StringName = named
		if named == &"random":
			var pool: Array = Data.all_curse_cards().filter(
				func(c): return c != null and not taken.has(c.id))
			if pool.is_empty():
				pool = Data.all_curse_cards()
			if pool.is_empty():
				break
			id = pool[rng.randi_range(0, pool.size() - 1)].id
		if GameState.add_curse_card(id):
			taken.append(id)
	if taken.is_empty():
		out["logs"].append("Nothing sticks.")
		return false
	var names: Array = []
	for id in taken:
		var cd: CardData = Data.get_curse_card(id)
		names.append(cd.display_name if cd != null else String(id))
	out["logs"].append("You are cursed: %s." % ", ".join(PackedStringArray(names)))
	return true

# --- forget (horse Amnesia) -------------------------------------------------
# Forgetting is per-KIND so the sheet can say "scroll", "pill" or — the horse
# dose's word — "loot", which is both. A count of -1 is everything.
#
# WHAT IT DOES NOT DO IS REDEAL THE COLOURS. The capsule still means what it
# meant; you have merely stopped knowing it, and taking one is how you find out
# again. Redealing would make the pill unlearnable rather than forgotten.
#
# THE PILL BEING SWALLOWED IS NOT SPARED BY THE HORSE DOSE. Amnesia's horse dose
# wipes every identified piece of loot, and "every" includes the lesson taking it
# just taught: the dose that erases the run's knowledge erases its own name with
# it. So the horse dose can never leave itself known — its colour is learned from
# the NORMAL dose, which forgets a curse's worth of other things and not this.
#
# THE NORMAL DOSE THEREFORE SPARES ITSELF, through `spare`. That sentence above
# was a description of a rule nothing enforced for as long as the normal dose
# forgot nothing at all; the sheet giving it `forget loot 1` is what made the
# difference load-bearing. Un-spared, a normal Amnesia drawn when it is the only
# thing the run has identified forgets ITSELF, every time — and the one dose that
# is supposed to teach you the colour becomes the one that can never leave you
# knowing it.
#
# THE FORGETTING ITSELF IS LootSystem's, shared with the scroll Amnesia, which now
# asks for the same `forget loot` this dose always did (§10). One difference the
# move corrects: a `loot` forget used to run the count against EACH alphabet in
# turn, so "forget 1" forgot one scroll AND one pill. It forgets one thing now,
# drawn from everything known — which is what the sheet's "1 random Identified
# Loot" says, and what a horse `all` meant either way.
func _forget(op: Dictionary, out: Dictionary, rng: RandomNumberGenerator,
		spare: StringName = &"") -> bool:
	var kind: String = String(op.get("kind", "loot")).to_lower()
	var count: int = int(op.get("count", 1))
	if count > 0:
		count = _scaled_value(op, "count", 1)
	var forgot: int = LootSystem.forget_identified(kind, count, rng, spare)
	if forgot <= 0:
		out["logs"].append("You have no loot knowledge to forget.")
		return false
	out["logs"].append("You forget what %d %s do%s." % [
		forgot, "thing" if forgot == 1 else "things", "es" if forgot == 1 else ""])
	return true

# --- charge (48 Hour Energy) ------------------------------------------------
# Three SEPARATE charges, each landing on a random chargeable thing — so two can
# land on the same one, and a run holding a single D6 gets its bar filled rather
# than two of the three charges evaporating. The horse dose instead picks `count`
# DISTINCT things and tops each all the way up, which is why `full` walks a
# without-replacement list.
#
# A "CHARGEABLE THING" IS A RELIC OR A WAND (docs/wands-design.md §7). A wand runs
# on charges in exactly the sense a D6 does — a bar that empties as you spend it
# and can be filled back up — so the op that fills bars fills those too, and the
# pill's own card says "Items and Wands" rather than leaving the player to discover
# it. The pool comes from GameState.chargeable_things so the two kinds are picked
# between at the same odds, and each one is topped up through `charge_thing`, which
# is the single place that knows a relic's bar lives on the relic and a wand's
# lives on the pack entry.
#
# A pack with nothing chargeable in it says so. Reading it into an empty pack is a
# wasted pill, and the log is the only place the player finds that out — the same
# rule ScrollSystem follows for Aggravate Monsters in an empty room.
func _charge(op: Dictionary, out: Dictionary, rng: RandomNumberGenerator) -> bool:
	var pool: Array = GameState.chargeable_things()
	if pool.is_empty():
		out["logs"].append("Nothing in the pack takes a charge.")
		return false
	var count: int = maxi(1, _scaled_value(op, "count", 1))
	var full: bool = bool(op.get("full", false))
	var touched: Array = []
	if full:
		var bag: Array = pool.duplicate()
		for _i in range(mini(count, bag.size())):
			var idx: int = rng.randi_range(0, bag.size() - 1)
			var thing = bag[idx]
			bag.remove_at(idx)
			var room: int = GameState.charge_thing_room(thing)
			var nm: String = GameState.charge_thing_name(thing)
			if GameState.charge_thing(thing, maxi(1, room)) and not touched.has(nm):
				touched.append(nm)
	else:
		# ONCE EVERYTHING HAS REFUSED A CHARGE, THE REST LAND NOWHERE (the test bot,
		# 10 Dec 2026). 22 Sacred Barks made a 48 Hour Energy 12.6 million single
		# charges, each one picking a thing, naming it and trying it: the pill never
		# came back. A relic, a wand or a weapon that refuses is full, and nothing
		# in a charge empties it again, so a refused thing is passed over (the pick
		# is still rolled, so the draws are the ones they always were), and when
		# every thing in the pool has refused the loop is done. A food never
		# refuses (every charge counts toward its payout), so a pool with one in
		# it runs every charge as before.
		var refused: Dictionary = {}
		for _i in range(count):
			var idx: int = rng.randi_range(0, pool.size() - 1)
			if refused.has(idx):
				continue
			var thing = pool[idx]
			var nm: String = GameState.charge_thing_name(thing)
			if GameState.charge_thing(thing, 1):
				if not touched.has(nm):
					touched.append(nm)
			else:
				refused[idx] = true
				if refused.size() == pool.size():
					break
	if touched.is_empty():
		out["logs"].append("Everything in the pack is already charged.")
		return false
	# One effect, however many things it charged (Hairpin's count).
	GameStats.note_effect_charge()
	out["logs"].append("%s %s charged." % [
		", ".join(PackedStringArray(touched)), "is" if touched.size() == 1 else "are"])
	return true
