extends GutTest

# LUCK — every 2 points a sure reroll, an odd point a 50% chance at one more, keep
# the better result (the owner, 1 Dec 2026).
#
# Before this it was a GUARANTEED reroll per point, and before that a
# 10%-per-point chance of ADVANTAGE, which at a single point did nothing at all
# nine times in ten. These tests pin what makes the current one right — that
# each point is a coin, that the direction is declared rather than assumed, and
# that the number quoted to the player is the number that gets rolled.

var _luck: int
var _rng: RandomNumberGenerator


func before_each() -> void:
	_luck = GameState.luck
	_rng = RandomNumberGenerator.new()
	_rng.seed = 424242


func after_each() -> void:
	GameState.luck = _luck


# --- the model ---------------------------------------------------------------

func test_no_luck_is_one_roll() -> void:
	GameState.luck = 0
	assert_eq(Stats.luck_points(), 0, "no coins to flip")
	assert_eq(Stats.luck_rerolls(_rng), 0, "so no extra rolls")
	assert_almost_eq(Stats.effective_chance(25.0, Stats.Favour.HIGH), 25.0, 0.01,
		"and the odds are the authored odds")


func test_two_points_are_a_sure_reroll_and_an_odd_one_a_coin() -> void:
	# The owner, 1 Dec 2026: every 2 Luck is a reroll for sure; a point left over
	# is a 50% chance at one more.
	GameState.luck = 2
	for _i in range(200):
		assert_eq(Stats.luck_rerolls(_rng), 1, "2 Luck is always one reroll")
	GameState.luck = 3
	var seen: Dictionary = {}
	var total: int = 0
	for _i in range(4000):
		var n: int = Stats.luck_rerolls(_rng)
		assert_between(n, 1, 2, "3 Luck is one sure reroll and a coin for a second")
		seen[n] = true
		total += n
	assert_eq(seen.size(), 2, "both happen")
	assert_almost_eq(float(total) / 4000.0, 1.5, 0.08, "still half a reroll per point on average")
	GameState.luck = 1
	var some: int = 0
	for _i in range(4000):
		some += Stats.luck_rerolls(_rng)
	assert_almost_eq(float(some) / 4000.0, 0.5, 0.05, "1 Luck is a 50% chance at a reroll")


func test_luck_compounds_rather_than_adding() -> void:
	# 1 - (1-p)^(1+S) * (1-p/2 for an odd point). At 1 Luck a 25% is 34.375%, not
	# 37.5%; at 2, 1 - 0.75^2; at 3, 1 - 0.75^2 * 0.875.
	GameState.luck = 1
	assert_almost_eq(Stats.effective_chance(25.0, Stats.Favour.HIGH), 34.375, 0.01)
	GameState.luck = 2
	assert_almost_eq(Stats.effective_chance(25.0, Stats.Favour.HIGH), 43.75, 0.01)
	GameState.luck = 3
	assert_almost_eq(Stats.effective_chance(25.0, Stats.Favour.HIGH), 50.781, 0.01)


func test_negative_luck_takes_the_worse_result() -> void:
	GameState.luck = -2
	# One sure reroll, keep the worse: p^2 = 0.25^2.
	assert_almost_eq(Stats.effective_chance(25.0, Stats.Favour.HIGH), 6.25, 0.01)


func test_the_quoted_odds_are_the_rolled_odds() -> void:
	# The closed form averages over the coins; this is the coins.
	GameState.luck = 2
	var hits: int = _hits(20000, 25.0, Stats.Favour.HIGH)
	assert_almost_eq(float(hits) / 200.0, Stats.effective_chance(25.0, Stats.Favour.HIGH),
		1.5, "what the button says is what 20000 rolls land at")


func test_a_roll_with_no_better_side_is_left_alone() -> void:
	# Favour.NONE: which of the twelve Commons you drew, which bag burst out of
	# the machine. Luck deciding those would be Luck deciding what you need.
	GameState.luck = 5
	assert_almost_eq(Stats.effective_chance(50.0, Stats.Favour.NONE), 50.0, 0.01)


func test_an_unwanted_outcome_is_rolled_away_from() -> void:
	# Favour.LOW — the Donation Machine's jam. Luck steers you AWAY, so the
	# chance of it landing falls rather than rises.
	GameState.luck = 2
	var jam: float = Stats.effective_chance(10.0, Stats.Favour.LOW)
	assert_lt(jam, 10.0, "Luck should make a jam less likely, not more")
	assert_almost_eq(jam, 1.0, 0.01, "0.10^2: the jam has to land twice")


# --- it actually fires -------------------------------------------------------

func test_luck_really_raises_the_hit_rate() -> void:
	# The model above is arithmetic; this is the roll. 2000 trials at a 20%
	# chance: ~400 without Luck, ~720 with 2 (1 - 0.8^2).
	GameState.luck = 0
	var plain: int = _hits(2000, 20.0, Stats.Favour.HIGH)
	GameState.luck = 2
	var lucky: int = _hits(2000, 20.0, Stats.Favour.HIGH)
	assert_gt(lucky, plain + 150,
		"a reroll has to be visible in 2000 rolls")


func test_luck_really_lowers_an_unwanted_hit_rate() -> void:
	GameState.luck = 0
	var plain: int = _hits(2000, 50.0, Stats.Favour.LOW)
	GameState.luck = 2
	var lucky: int = _hits(2000, 50.0, Stats.Favour.LOW)
	assert_lt(lucky, plain - 150, "Luck rolls away from the bad side")


func _hits(trials: int, percent: float, favour: int) -> int:
	var n: int = 0
	for _i in range(trials):
		if Stats.roll_chance(_rng, percent, favour):
			n += 1
	return n


func test_a_range_rolls_high_with_luck() -> void:
	GameState.luck = 0
	var plain: int = _range_total(400, 2, 5)
	GameState.luck = 3
	var lucky: int = _range_total(400, 2, 5)
	assert_gt(lucky, plain, "more pickups, more gold out of the bank")


func _range_total(trials: int, lo: int, hi: int) -> int:
	var total: int = 0
	for _i in range(trials):
		total += Stats.roll_range(_rng, lo, hi, Stats.Favour.HIGH)
	return total


# --- it reaches the ladder ---------------------------------------------------

func test_luck_reaches_every_rarity_roll_through_the_ladder() -> void:
	# The point of putting Luck on Data.roll_item_rarity rather than at the call
	# sites: item rewards, chest sizes, scrolls, shop stock and the object pools
	# all walk this one function, so all of them inherit the reroll.
	GameState.luck = 0
	var plain: int = _rarity_total(600)
	GameState.luck = 4
	var lucky: int = _rarity_total(600)
	assert_gt(lucky, plain, "a lucky run rolls rarer things")


func _rarity_total(trials: int) -> int:
	var total: int = 0
	for _i in range(trials):
		total += Data.roll_item_rarity(_rng)
	return total


# --- a great deal of it ------------------------------------------------------
#
# Past Stats.MAX_LOOPED_REROLLS the best of the rerolls is drawn in one go from
# its exact odds (the test bot, 10 Dec 2026: 8,388,608 Luck from a Luck Up pill
# under 22 Sacred Barks, and one rarity roll took 8.4 s). Each one-go draw is
# held to the odds the loop gives.

func test_millions_of_luck_roll_at_once_and_roll_the_best() -> void:
	GameState.luck = 8_388_608
	var t0 := Time.get_ticks_msec()
	for _i in range(200):
		assert_eq(Data.roll_item_rarity(_rng), ItemData.Rarity.LEGENDARY)
		assert_true(Stats.roll_chance(_rng, 1.0, Stats.Favour.HIGH), "a 1% hit, sure")
		assert_eq(Stats.roll_range(_rng, 2, 5, Stats.Favour.HIGH), 5)
	assert_lt(Time.get_ticks_msec() - t0, 500, "600 rolls, not 2.5 billion")
	GameState.luck = -8_388_608
	assert_eq(Data.roll_item_rarity(_rng), ItemData.Rarity.COMMON, "and the worst, unlucky")
	assert_false(Stats.roll_chance(_rng, 99.0, Stats.Favour.HIGH))
	assert_eq(Stats.roll_range(_rng, 2, 5, Stats.Favour.HIGH), 2)

func test_past_the_loop_a_chance_rolls_at_the_looped_odds() -> void:
	GameState.luck = 600  # 300 sure rerolls, past MAX_LOOPED_REROLLS
	assert_gt(Stats.luck_rerolls(_rng), Stats.MAX_LOOPED_REROLLS)
	# 301 rolls at 0.5%: any hits with 1 - 0.995^301 = 0.7787.
	assert_almost_eq(_hits(4000, 0.5, Stats.Favour.HIGH), 3115, 130)
	# 301 rolls at 99% where a hit is bad: all hit with 0.99^301 = 0.0486.
	assert_almost_eq(_hits(4000, 99.0, Stats.Favour.LOW), 194, 70)

func test_past_the_loop_a_range_rolls_at_the_looped_odds() -> void:
	GameState.luck = 600
	# The best of 301 rolls of 1..1000 is 991 or more with 1 - 0.99^301 = 0.9514.
	var high: int = 0
	for _i in range(4000):
		if Stats.roll_range(_rng, 1, 1000, Stats.Favour.HIGH) >= 991:
			high += 1
	assert_almost_eq(high, 3806, 70)
	GameState.luck = -600
	var low: int = 0
	for _i in range(4000):
		if Stats.roll_range(_rng, 1, 1000, Stats.Favour.HIGH) <= 10:
			low += 1
	assert_almost_eq(low, 3806, 70, "the worst, as far down")

func test_the_one_go_rarity_draw_matches_rolling_them_all() -> void:
	# Best of 3 on 75/20/4/1: Common 0.75^3, up to Uncommon 0.95^3, up to Rare 0.99^3.
	var best := _rungs(func(): return Stats._best_rarity_step_of(_rng, 3, true), 20000)
	assert_almost_eq(best[0], 0.4219, 0.012, "Common")
	assert_almost_eq(best[1], 0.8574 - 0.4219, 0.012, "Uncommon")
	assert_almost_eq(best[2], 0.9703 - 0.8574, 0.012, "Rare")
	assert_almost_eq(best[3], 1.0 - 0.9703, 0.006, "Legendary")
	# Worst of 3: Uncommon or better 0.25^3, Rare or better 0.05^3.
	var worst := _rungs(func(): return Stats._best_rarity_step_of(_rng, 3, false), 20000)
	assert_almost_eq(worst[0], 1.0 - 0.015625, 0.006, "Common")
	assert_almost_eq(worst[1], 0.015625 - 0.000125, 0.004, "Uncommon")

func _rungs(draw: Callable, trials: int) -> Array:
	var seen: Array = [0.0, 0.0, 0.0, 0.0]
	for _i in range(trials):
		seen[int(draw.call())] += 1.0 / trials
	return seen

func test_a_caller_supplying_its_own_roll_is_not_second_guessed() -> void:
	# roll01 means "I have already decided the draw" — a Luck reroll on top would
	# be applying it twice.
	GameState.luck = 5
	assert_eq(Data.roll_item_rarity(_rng, 0.0), int(Data.RarityStep.COMMON),
		"an explicit low roll stays a Common")


# --- the clover --------------------------------------------------------------

func test_the_clover_grants_luck_and_takes_it_away_again() -> void:
	var clover: ItemData = Data.get_item2(&"clover")
	assert_not_null(clover, "items2.0 carries the Clover")
	assert_eq(int(clover.stat_bonuses.get("luck", 0)), 1,
		"a passive bonus, so the Luck goes with the item")
	var before: int = Stats.get_value(&"luck")
	var inst: ItemData = GameState.add_item(clover)
	assert_eq(Stats.get_value(&"luck"), before + 1, "held: +1 Luck")
	GameState.remove_item(inst)
	assert_eq(Stats.get_value(&"luck"), before, "lost: the Luck goes with it")


func test_the_clover_is_uncommon() -> void:
	# Every roll reaches for a reroll per point, and that compounds — so it does
	# not belong on the bottom rung of the ladder.
	assert_eq(int(Data.get_item2(&"clover").rarity), int(ItemData.Rarity.UNCOMMON))


# --- what the player is told -------------------------------------------------

# The Luck chip and the full inventory quote Stats.luck_summary, built from the
# constants the roll uses. Both used to describe the coin-per-point model after
# the roll had moved on; these pin the words to the manual's ("Every 2 points of
# Luck are one more roll for sure, and a point left over is a 50% chance at one
# more").
func test_the_luck_sentence_matches_the_roll() -> void:
	assert_eq(Stats.luck_summary(1),
		"Every roll in the run gets a 50% chance at one more roll, and the better result is kept.")
	assert_eq(Stats.luck_summary(2),
		"Every roll in the run gets 1 more roll for sure, and the better result is kept.")
	assert_eq(Stats.luck_summary(3),
		"Every roll in the run gets 1 more roll for sure and a 50% chance at another, and the better result is kept.")
	assert_eq(Stats.luck_summary(4),
		"Every roll in the run gets 2 more rolls for sure, and the better result is kept.")
	assert_eq(Stats.luck_summary(-2),
		"Every roll in the run gets 1 more roll for sure, and the worse result is kept.")
	assert_string_contains(Stats.luck_summary(0), "Every 2 points of Luck are one more roll for sure")
	assert_false(Stats.luck_summary(5).contains("coin"), "no trace of the replaced model")
