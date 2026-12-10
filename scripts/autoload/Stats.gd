extends Node

# Stat dispatcher (post games-first cut, §11). The simulated-combat surface of
# this autoload (damage/status resolution, addons, vorpal, bleed, crit, per-mode
# combat knobs) is gone with the combat scenes. What remains is the run-stat
# machinery the surviving layers still read:
#   * StatDefinition loading + get_value (base + item bonuses + mirror/floor/
#     multiplier folding) for the HUD / Collection / RewardScreen display.
#   * LUCK — every random decision in the run rolls through one of the four
#     functions in the Luck section below. See the comment there; it is the one
#     stat that touches everything else.
#   * note_max_hp_change (Constitution auto-gain) + the harvesting gold payout.
# docs/archive/stat-dispatcher.md is the combat-era design it began as.

var _stat_defs: Dictionary = {}     # StringName -> StatDefinition

func _ready() -> void:
	_load_stat_defs()
	# Harvesting payout: beating a game grants gold equal to the stat.
	TriggerBus.game_beaten.connect(_on_game_beaten)

func _on_game_beaten(_ctx: Dictionary) -> void:
	var harvest: int = get_value(&"harvesting")
	if harvest <= 0:
		return
	GameState.change_gold(harvest)
	GameLog.add("Harvesting: +%d gold." % harvest, Color(1.0, 0.85, 0.3))

func _load_stat_defs() -> void:
	var dir := DirAccess.open("res://data/stats/")
	if dir == null:
		return
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and (fname.ends_with(".tres") or fname.ends_with(".res")):
			var res: Resource = load("res://data/stats/" + fname)
			if res is StatDefinition and res.id != &"":
				_stat_defs[res.id] = res
		fname = dir.get_next()
	print("[Stats] Loaded %d stat definitions" % _stat_defs.size())

# ---------------------------------------------------------------------------
# Universal lookups
# ---------------------------------------------------------------------------

func get_value(stat_id: StringName) -> int:
	# The fully-resolved stat: base + flats + mirror + floor, then any
	# Cricket's-Head multiplier folded in last so it scales every other source.
	var total: int = value_premultiplier(stat_id)
	if GameState.stat_multiplier_active:
		var mult: float = float(GameState.stat_multiplier.get(String(stat_id), 1.0))
		if mult != 1.0:
			total = int(floor(total * mult))
	return total

# Everything get_value resolves EXCEPT the final stat_multiplier step. Exposed so
# the backpack can show the flat breakdown and the multiplier as separate parts.
func value_premultiplier(stat_id: StringName) -> int:
	var total: int = _natural_stat_value(stat_id)
	if GameState.stat_mirror_active:
		for peer in GameState.stat_mirror_pool(stat_id):
			total = maxi(total, _natural_stat_value(peer))
	if GameState.stat_floor_active:
		var field := String(stat_id)
		if GameState.stat_floor_stats.has(field):
			var hw: int = int(GameState.stat_high_water.get(field, total))
			if total > hw:
				hw = total
			GameState.stat_high_water[field] = hw
			total = hw
	return total

# A stat's stored value: its GameState field + flat item bonus + temporary buff.
func _natural_stat_value(stat_id: StringName) -> int:
	var field := String(stat_id)
	var raw = GameState.get(field)
	var base: int = int(raw) if raw != null else 0
	var bonus: int = int(GameState.item_stat_bonus.get(field, 0))
	var temp: int = int(GameState.temp_stat_bonus.get(field, 0))
	return base + bonus + temp

# ---------------------------------------------------------------------------
# Luck-weighted rolls (EffectSystem chance procs, event dice)
# ---------------------------------------------------------------------------

# LUCK — EVERY 2 POINTS ARE A SURE REROLL, an odd point a 50% chance at one more,
# and you keep the better result (the owner, 1 Dec 2026).
#
# Every random decision in the run goes through one of the rolls below, and every
# one of them works the same way: make the roll, then reroll once for every two
# points of `Luck`, and once more on a coin if a point is left over — and keep the
# best of them. So 1 Luck is a 50% chance at a reroll, 2 Luck one reroll for sure,
# 3 Luck one sure and a coin for a second. On a 25% chance that is 34.4% at 1 Luck,
# 43.8% at 2 and 50.8% at 3. Negative Luck is the same machine pointed the other
# way — the same rerolls, keep the WORST.
#
# It has been two other things. First a 10%-per-point chance of ADVANTAGE (roll
# twice, sometimes), which did nothing at all nine times in ten at a single point,
# so Luck was a stat you could hold and never see. Then a GUARANTEED reroll per
# point, which was visible but compounded hard: three Luck was four rolls at every
# chest, shop and machine. Then a coin per point, which halved that on average but
# let 2 Luck land on no reroll at all a quarter of the time. Now the average is the
# same and the luck is steadier: a pair of points always pays.
#
# --- which way is "better" -------------------------------------------------
#
# The reroll is only meaningful when the roll has a side the player wants, and
# most do not say so on their own. So every call site DECLARES its direction and
# the ones with no honest answer opt out:
#
#   Favour.HIGH  a bigger number / a success is what the player wants. The
#                rarity ladder, a chest gamble, the Donation Machine's 5% Luck
#                payout, how many pickups a bombed machine scatters.
#   Favour.LOW   success is the bad outcome. The Donation Machine's jam, Curse
#                of Decay's item downgrade.
#   Favour.NONE  there is no better side, so Luck stays out of it. Which of the
#                twelve Commons you drew; whether the Blood Donation Machine
#                burst a Blood Bag or an IV Bag; heads or tails on a pickup.
#
# The one that reads backwards is worth spelling out: the Blood Donation
# Machine's 6.7% explosion is Favour.HIGH. Bursting pays an Event relic and one
# gold does not, so Luck makes the machine MORE likely to blow up in your face,
# which is the outcome you were feeding it for.
enum Favour { HIGH, LOW, NONE }

# Two points of Luck buy one SURE extra roll; a point left over buys one more with
# this chance.
const LUCK_POINTS_PER_REROLL := 2
const LUCK_REROLL_CHANCE := 0.5

# PAST THIS MANY REROLLS THE BEST OF THEM IS DRAWN IN ONE GO (the test bot,
# 10 Dec 2026). A Luck Up pill replayed by Echo Chamber under 22 Sacred Barks
# gave 8,388,608 Luck, and every roll then looped four million times: one rarity
# roll took 8.4 s and the next haul froze. The best of n rolls has a closed form
# for each roll Luck touches (roll_chance, roll_range, the rarity ladder), so a
# roll past this many is sampled from exactly the odds the loop would have given.
# Below it the loop runs as it always has, so an ordinary run rolls exactly as
# before, seeds and all. No cap: a million Luck is still a million Luck.
const MAX_LOOPED_REROLLS := 256

# How many coins Luck flips — the most extra rolls it can buy — and which way
# they point. Split out so a caller can quote the real odds on a button
# (EventSystem.chance_percent) with the same numbers the roll will use.
func luck_points() -> int:
	return absi(get_value(&"luck"))

func luck_keeps_high() -> bool:
	return get_value(&"luck") >= 0

# How many extra rolls Luck buys THIS time: one for every two points, and one
# more for a point left over with LUCK_REROLL_CHANCE. Rolled on the caller's rng
# so a seeded roll stays seeded.
func luck_rerolls(rng: RandomNumberGenerator) -> int:
	var points: int = luck_points()
	@warning_ignore("integer_division")
	var n: int = points / LUCK_POINTS_PER_REROLL
	if points % LUCK_POINTS_PER_REROLL != 0 and rng.randf() < LUCK_REROLL_CHANCE:
		n += 1
	return n

# A fresh generator for one Luck-aware roll, seeded off the run's global stream.
# A roll that moves from a bare `randf()` onto `roll_chance` needs an rng to
# reroll with; seeding one with a single `randi()` costs the global stream the same
# one draw the `randf()` did, so every roll after it in a seeded run lands where it
# always did, and a test that calls `seed()` still gets one answer.
func run_rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = randi()
	return rng

# What `luck` does to every roll, as the sentence a tooltip quotes. Built from the
# two constants `luck_rerolls` rolls with, so the words cannot drift from the roll
# again — they did once: when the coin-per-point model gave way to a sure reroll
# per two points (1 Dec 2026), the Luck chip and the full inventory went on
# describing the coin. At 0 it states the rule, for a line drawn whatever the Luck.
func luck_summary(luck: int) -> String:
	var chance: int = roundi(LUCK_REROLL_CHANCE * 100.0)
	if luck == 0:
		return ("Every %d points of Luck are one more roll for sure, and a point left "
			+ "over is a %d%% chance at one more.") % [LUCK_POINTS_PER_REROLL, chance]
	var points: int = absi(luck)
	@warning_ignore("integer_division")
	var sure: int = points / LUCK_POINTS_PER_REROLL
	var coin: bool = points % LUCK_POINTS_PER_REROLL != 0
	var gets: String = Plural.count(sure, "more roll") + " for sure" if sure > 0 else ""
	if coin:
		gets += (" and a %d%% chance at another" if sure > 0 else "a %d%% chance at one more roll") % chance
	return "Every roll in the run gets %s, and the %s result is kept." % [
		gets, "better" if luck > 0 else "worse"]

# A percentage roll. `percent` is a float because odds are the one quantity in
# this build that may be fractional — one-in-fifteen is 6.7%, and an int would
# make the number on the button not the number the machine rolls.
func roll_chance(rng: RandomNumberGenerator, percent: float, favour: int = Favour.HIGH) -> bool:
	var hit: bool = rng.randf() * 100.0 < percent
	if favour == Favour.NONE:
		return hit
	# Keeping the best of N booleans is "any of them hit" when hitting is good,
	# and "all of them hit" when hitting is bad — the second is what makes Luck
	# steer you AWAY from a jam rather than into it.
	var wants_hit: bool = (favour == Favour.HIGH) == luck_keeps_high()
	var n: int = luck_rerolls(rng)
	if n > MAX_LOOPED_REROLLS:
		# n more rolls at once: any of them hits with 1 - (1-p)^n, all of them with p^n.
		var p: float = clampf(percent / 100.0, 0.0, 1.0)
		if wants_hit:
			return hit or rng.randf() < 1.0 - pow(1.0 - p, n)
		return hit and rng.randf() < pow(p, n)
	for _i in range(n):
		var again: bool = rng.randf() * 100.0 < percent
		hit = (hit or again) if wants_hit else (hit and again)
	return hit

# The odds `roll_chance` will actually apply, as a percentage — what a button
# quotes so the number the player reads is the number that gets rolled.
#
# With S = L / 2 sure rerolls and, for odd L, one more half the time, averaging
# over that coin has a closed form. Each sure reroll multiplies the chance of
# "every roll missed" by (1-p); the coin multiplies it by (1 + (1-p)) / 2 = 1 - p/2:
#   any of them hit  = 1 - (1-p)^(1+S) * (1 - p/2 if L is odd)
#   all of them hit  = p^(1+S) * ((1 + p) / 2 if L is odd)
func effective_chance(percent: float, favour: int = Favour.HIGH) -> float:
	if favour == Favour.NONE:
		return clampf(percent, 0.0, 100.0)
	var p: float = clampf(percent, 0.0, 100.0) / 100.0
	var points: int = luck_points()
	@warning_ignore("integer_division")
	var sure: int = points / LUCK_POINTS_PER_REROLL
	var odd: bool = points % LUCK_POINTS_PER_REROLL != 0
	var c: float = LUCK_REROLL_CHANCE
	var wants_hit: bool = (favour == Favour.HIGH) == luck_keeps_high()
	var out: float
	if wants_hit:
		out = 1.0 - pow(1.0 - p, 1 + sure) * ((1.0 - c * p) if odd else 1.0)
	else:
		out = pow(p, 1 + sure) * ((1.0 - c + c * p) if odd else 1.0)
	return clampf(out * 100.0, 0.0, 100.0)

# An integer in [lo, hi] — how many pickups a burst machine scatters, how much
# gold comes back out of a bombed bank.
func roll_range(rng: RandomNumberGenerator, lo: int, hi: int, favour: int = Favour.HIGH) -> int:
	if hi < lo:
		var swap: int = lo
		lo = hi
		hi = swap
	var best: int = rng.randi_range(lo, hi)
	if favour == Favour.NONE or lo == hi:
		return best
	var keep_high: bool = (favour == Favour.HIGH) == luck_keeps_high()
	var n: int = luck_rerolls(rng)
	if n > MAX_LOOPED_REROLLS:
		# The best of n more rolls at once. Of m values, the highest of n rolls is
		# at most the j-th with chance (j/m)^n, so j = ceil(m * u^(1/n)); the lowest
		# is the same distance down from the top.
		var m: int = hi - lo + 1
		var j: int = clampi(ceili(m * pow(rng.randf(), 1.0 / n)), 1, m)
		return maxi(best, lo + j - 1) if keep_high else mini(best, hi - j + 1)
	for _i in range(n):
		var again: int = rng.randi_range(lo, hi)
		best = (maxi(best, again) if keep_high else mini(best, again))
	return best

# A step on the 75/20/4/1 rarity ladder. Always Favour.HIGH — a rarer thing is the
# better thing, everywhere this is asked. This is the roll that carries Luck to
# most of the build: item rewards, chest sizes, scrolls, shop stock and the
# object pools all walk this ladder, so they all inherit the reroll without
# knowing Luck exists.
func roll_rarity_step_with_luck(rng: RandomNumberGenerator) -> int:
	var best: int = Data.roll_rarity_step(rng)
	var n: int = luck_rerolls(rng)
	if n > MAX_LOOPED_REROLLS:
		var again: int = _best_rarity_step_of(rng, n, luck_keeps_high())
		return maxi(best, again) if luck_keeps_high() else mini(best, again)
	for _i in range(n):
		var again: int = Data.roll_rarity_step(rng)
		best = (maxi(best, again) if luck_keeps_high() else mini(best, again))
	return best

# The best (or worst) of `n` rungs rolled on the ladder, drawn in one go. With
# v = u^(1/n), P(v <= s) = s^n, which is exactly the chance that all n rolls land
# within a share s of the ladder. The highest of n is the lowest rung whose
# cumulative weight reaches v; the lowest of n is the highest rung whose share
# from it upwards still reaches v.
func _best_rarity_step_of(rng: RandomNumberGenerator, n: int, high: bool) -> int:
	var steps: Array = Data.RarityStep.values()
	var total: float = 0.0
	for step in steps:
		total += float(Data.RARITY_WEIGHTS[step])
	var v: float = pow(rng.randf(), 1.0 / n)
	if high:
		var below: float = 0.0
		for step in steps:
			below += float(Data.RARITY_WEIGHTS[step]) / total
			if below >= v:
				return step
		return steps[-1]
	var above: float = 1.0
	var found: int = steps[0]
	for step in steps:
		if above >= v:
			found = step
		above -= float(Data.RARITY_WEIGHTS[step]) / total
	return found

# ---------------------------------------------------------------------------
# Constitution auto-gain — call when max_hp grows mid-run
# ---------------------------------------------------------------------------

func note_max_hp_change(new_max: int, old_max: int) -> void:
	var delta: int = new_max - old_max
	if delta <= 0:
		return
	@warning_ignore("integer_division")
	var gained: int = delta / 5
	if gained > 0:
		GameState.constitution += gained
		GameState.emit_signal("stats_changed")
