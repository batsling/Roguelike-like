extends GutTest

const Page := preload("res://test/helpers/run_page.gd")
const Fixtures := preload("res://test/helpers/fixtures.gd")

# Tests for Statuses 2.0 (docs/games-first-redesign.md §13) — the goal-rewriting
# balance lever locations, items and scrolls reach the run through.
#
# Three layers, in the order a status passes through them:
#   1. the CONTENT — statuses2.0 loads, and its {expr} holes resolve to the
#      numbers the sheet's prose promises;
#   2. the RULES — each side's authored MODE (goal / clause / bonus) rewrites
#      goals the way §13 says, and decay only where the sheet asks for it;
#   3. the WIRING — the apply_status effect verb, and save/load round-trips for
#      both the player's statuses and the ones riding bodies on the board.

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 20
	GameState.hp = 20

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	Data._statuses.erase(CLAUSE_ID)
	# THE GLOBAL SEED IS PROCESS-WIDE, and the Burn-burns-a-scroll tests below pin
	# it with `seed()` to drive a 25% coin deterministically. Left pinned, every
	# later test in the whole suite — in this script and in the ones that run after
	# it — draws the same "random" enemies, escorts and swings, which is how a
	# seeded test three hundred lines up turns into four failures somewhere else.
	# Unpinned here rather than at the end of each of those tests, so a test that
	# fails part-way through still hands the run back its randomness.
	randomize()

# A synthetic goal-enemy with a known goal, so the clause assertions don't move
# when the enemies2.0 sheet does.
func _enemy(goal: String = "Beat it") -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.goal = goal
	e.damage = 1
	e.health = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	return e

# A synthetic status, so the rule tests don't depend on the authored roster.
# `player` / `enemy` are side blocks in the shape the generator emits.
func _status(id: StringName, player: Dictionary = {}, enemy: Dictionary = {}) -> StatusData:
	var s := StatusData.new()
	s.id = id
	s.display_name = String(id).capitalize()
	s.on_player = player
	s.on_enemy = enemy
	return s

func _sideblock(mode: String, condition: String, reward: Array = [],
		reward_text: String = "", decay: bool = false) -> Dictionary:
	return {"mode": mode, "condition": condition, "reward": reward,
		"reward_text": reward_text, "decay": decay}

# A synthetic status carrying a PLAYER-SIDE CLAUSE, registered in the catalog for
# the length of one test and taken out again in after_each.
#
# The authored roster has no such status any more: Marked's player side was
# rebuilt in Burn's shape and is a `demand` now (§13), and every other status's
# player side is a `goal`. A clause on the player is a RULE rather than a piece of
# content, though — it is what `status_clauses` and `_tick_player_clauses` are —
# so these tests own their own subject instead of borrowing whichever shipped
# status happens to be shaped that way this month. That is also what stops them
# breaking the next time one is rebalanced.
const CLAUSE_ID := &"synth_player_clause"

func _register_player_clause(decay: bool = true) -> StatusData:
	# The wording is the one Marked used to carry, so the goal-line assertions
	# below read exactly as they always did.
	var s: StatusData = _status(CLAUSE_ID,
		_sideblock("clause", "you must get {X} [achievement|achievements]",
			[], "", decay))
	s.display_name = "Trial"
	s.decrease = "On Completion" if decay else "N/A"
	Data._statuses[CLAUSE_ID] = s
	return s

# ---------------------------------------------------------------------------
# 1. The content
# ---------------------------------------------------------------------------

func test_the_statuses_sheet_loaded() -> void:
	assert_gt(Data.all_statuses().size(), 0, "data/statuses2.0 loaded at least one status")
	for id in [&"strength", &"speed", &"dexterity", &"marked", &"burn"]:
		assert_not_null(Data.get_status(id), "%s is in the catalog" % id)

func test_each_side_carries_its_own_authored_mode() -> void:
	# The two halves are authored independently: Strength taxes the enemy and pays
	# the player, Marked charges the player and pays out on the enemy.
	var strength: StatusData = Data.get_status(&"strength")
	assert_eq(strength.mode_for(StatusData.PLAYER), &"goal")
	assert_eq(strength.mode_for(StatusData.ENEMY), &"clause")
	# Marked's player side is a DEMAND now, rebuilt in Burn's shape: an obligation
	# with a price for missing it rather than a clause ANDed onto goals you were
	# doing anyway. Its enemy side is untouched, so the status keeps what made it
	# interesting — a cost on your side, a reason to engage on theirs.
	var marked: StatusData = Data.get_status(&"marked")
	assert_eq(marked.mode_for(StatusData.PLAYER), &"demand")
	assert_eq(marked.mode_for(StatusData.ENEMY), &"bonus")
	assert_eq(marked.penalty_effects(StatusData.PLAYER, 2).size(), 1,
		"and an obligation with no price would be a goal that forgot its reward")
	# Burn's two halves are the two modes it brought with it: an obligation of the
	# player's own, and a way out of an enemy's goal.
	var burn: StatusData = Data.get_status(&"burn")
	assert_eq(burn.mode_for(StatusData.PLAYER), &"demand")
	assert_eq(burn.mode_for(StatusData.ENEMY), &"instead")

func test_buff_and_debuff_are_flavour_not_mechanics() -> void:
	# Kept for the HUD tint and the collection filter; nothing dispatches on it.
	assert_true(Data.get_status(&"strength").is_buff())
	assert_true(Data.get_status(&"marked").is_debuff())

func test_decay_is_authored_per_side() -> void:
	# Strength's standing goal keeps paying — it IS the reward. Marked LASTS X
	# GAMES now (the owner, 22 Nov 2026): answering it sheds nothing, the game does.
	assert_false(Data.get_status(&"strength").decays(StatusData.PLAYER), "Strength persists")
	var marked: StatusData = Data.get_status(&"marked")
	assert_false(marked.decays(StatusData.PLAYER), "answering Marked sheds nothing")
	assert_false(marked.decays(StatusData.ENEMY), "nor does claiming its bonus")
	assert_true(marked.wears_per_game(), "a stack goes each game instead")

func test_the_decrease_column_is_what_says_a_status_depletes() -> void:
	# One column, two readers: the sentence the player is shown and the rule the
	# engine runs. A status that never sheds says so in the same place.
	var burn: StatusData = Data.get_status(&"burn")
	assert_eq(burn.decrease, "Each Game", "Burn lasts X games (the owner, 22 Nov 2026)")
	assert_false(burn.decays(StatusData.PLAYER), "answering it sheds nothing")
	assert_false(burn.wears_on_attack() or burn.wears_per_turn(),
		"and nothing on the board wears it from an enemy")
	assert_true(burn.wears_per_game(), "the game does, on the player")
	assert_eq(burn.decrease_note(StatusData.PLAYER),
		"Loses a stack at the end of every game.", "and says so in one line")
	var strength: StatusData = Data.get_status(&"strength")
	assert_eq(strength.decrease, "N/A", "Strength never does")
	assert_eq(strength.decrease_note(StatusData.PLAYER), "", "so it says nothing")

# THE CONDITIONS ARE FIXED NOW (the owner, 22 Nov 2026): X is how long a debuff
# lasts and how big a buff's chest is, never a number in the condition itself.
func test_a_condition_reads_the_same_at_any_stack() -> void:
	var marked: StatusData = Data.get_status(&"marked")
	assert_eq(marked.condition_text(StatusData.ENEMY, 1), "you get 2 achievements in one run")
	assert_eq(marked.condition_text(StatusData.ENEMY, 3), "you get 2 achievements in one run")

func test_speed_is_under_an_hour_at_any_stack() -> void:
	# 1 + (1/2)^(X-2) hours, halving toward a floor of one hour. These are the
	# numbers the sheet's formula promises, and the reason the {expr} holes exist
	# at all — the ONLY status behaviour that isn't a straight multiple of X.
	# This curve was Dexterity's before the combat side landed (§13.2); it kept
	# the goal and took the name that describes it.
	# The curve is gone (the owner, 22 Nov 2026: "under an hour", one number to
	# remember), and so is the chest: it pays the Dash.
	var speed: StatusData = Data.get_status(&"speed")
	for x in [1, 2, 5]:
		assert_eq(speed.condition_text(StatusData.PLAYER, x), "beaten in under an hour")

# --- a side worded per `Ticked` (§7.7) ---------------------------------------
#
# An enemy-side clause or bonus rides whatever body it lands on. On a body whose
# goal is answered ANY TIME, mid-game, "the game must be beaten in 3 hours" and
# "you didn't intentionally heal" asked for a promise — so those (and Dexterity) carry a
# second wording that is true the moment the body is cleared.

func test_speed_on_an_any_time_body_times_the_goal_not_the_game() -> void:
	var speed: StatusData = Data.get_status(&"speed")
	assert_eq(speed.clause_text(StatusData.ENEMY, 1),
		"the game must be beaten in under an hour", "the end-of-game wording")
	assert_eq(speed.clause_text(StatusData.ENEMY, 1, true),
		"you must do it within an hour of starting the game", "the any-time wording")

func test_bleed_on_an_any_time_body_asks_only_up_to_the_clear() -> void:
	var bleed: StatusData = Data.get_status(&"bleed")
	assert_string_contains(bleed.objective_text(StatusData.ENEMY, 1),
		"and if you didn't intentionally heal,")
	assert_string_contains(bleed.objective_text(StatusData.ENEMY, 1, true),
		"and if you didn't intentionally heal before clearing it,")

func test_dexterity_on_an_any_time_body_is_about_the_run() -> void:
	# The owner, 28 Oct 2026: "you must beat 2 bosses without getting hit" made no
	# sense on a body cleared mid-game. It is about the run that goal is met in.
	var dex: StatusData = Data.get_status(&"dexterity")
	assert_eq(dex.clause_text(StatusData.ENEMY, 2),
		"you must beat a boss without getting hit", "the end-of-game wording")
	assert_eq(dex.clause_text(StatusData.ENEMY, 2, true),
		"in a run where you beat a boss without getting hit", "the any-time wording")

func test_a_status_with_one_wording_reads_the_same_on_both() -> void:
	for id in [&"strength", &"marked", &"burn"]:
		var sd: StatusData = Data.get_status(id)
		assert_false(sd.has_any_time_wording(StatusData.ENEMY), "%s has one wording" % id)
		assert_eq(sd.condition_text(StatusData.ENEMY, 2, true),
			sd.condition_text(StatusData.ENEMY, 2), "%s reads the same" % id)

func test_a_body_picks_the_wording_by_its_own_ticked() -> void:
	var quick: GoalEnemyData = _enemy("Defeat 3 bugs")
	var slow: GoalEnemyData = _enemy("Beat a game without using magic")
	slow.ticked = GoalEnemyData.TICK_GAME_BEATEN
	for pair in [[quick, "you must do it within an hour of starting the game"],
			[slow, "the game must be beaten in under an hour"]]:
		GameLoop2.reset()
		var inst: int = Fixtures.choose_solo(pair[0])
		GameLoop2.apply_status_to(inst, &"speed", 1)
		var entry: Dictionary = GameLoop2.entry_for(inst)
		assert_string_contains(GameLoop2.goal_text_for(entry), String(pair[1]),
			"%s reads its own wording" % (pair[0] as GoalEnemyData).goal)

func test_a_fractional_window_reads_as_hours_and_minutes() -> void:
	# A time window is held against a clock, so "1.5 hours" would be arithmetic the
	# player has to do themselves mid-run.
	assert_eq(StatusData.format_hours(3.0), "3 hours")
	assert_eq(StatusData.format_hours(1.0), "1 hour")
	assert_eq(StatusData.format_hours(1.5), "1 hour 30 minutes")
	assert_eq(StatusData.format_hours(1.25), "1 hour 15 minutes")
	assert_eq(StatusData.format_hours(1.125), "1 hour 8 minutes", "67.5 min, to the minute")
	assert_eq(StatusData.format_hours(0.75), "45 minutes", "no hours part when there is none")
	assert_eq(StatusData.format_hours(2.0 / 60.0), "2 minutes")
	assert_eq(StatusData.format_hours(1.0 / 60.0), "1 minute", "singular")

func test_whole_numbers_lose_their_decimal_tail() -> void:
	# A plain count, with no :hours format on its hole.
	assert_eq(StatusData.format_number(2.0), "2")
	assert_eq(StatusData.format_number(1.5), "1.5")
	assert_eq(StatusData.format_number(1.125), "1.125")

func test_rewards_scale_with_the_stack() -> void:
	# Dexterity's chest is what grows with the stack.
	var dex: StatusData = Data.get_status(&"dexterity")
	var effects: Array = dex.reward_effects(StatusData.PLAYER, 3)
	assert_eq(String(effects[0].get("type", "")), "chest_reward")
	assert_eq(int(effects[0].get("value", 0)), 3, "the chest reward scales to X")
	assert_false(effects[0].has("scaled"), "the {expr} hole is resolved, not passed through")
	# Strength pays a flat Bash and nothing else (the owner, 22 Nov 2026: no chest).
	var strength: Array = Data.get_status(&"strength").reward_effects(StatusData.PLAYER, 3)
	assert_eq(strength.size(), 1, "Strength pays only its Bash")
	assert_eq(String(strength[0].get("type", "")), "gain_stat")
	assert_eq(int(strength[0].get("value", 0)), 1, "a flat Bash at any stack")

func test_a_clause_side_pays_nothing() -> void:
	# A `clause` is a requirement, not a payout — the generator rejects a reward on
	# one, so there is nothing to hand out here.
	assert_eq(Data.get_status(&"strength").reward_effects(StatusData.ENEMY, 3).size(), 0)
	assert_eq(Data.get_status(&"marked").reward_effects(StatusData.PLAYER, 3).size(), 0)

func test_reward_text_reads_at_the_live_stack() -> void:
	# The `[chest reward]` the sheet's prose writes, resolved to the chests it
	# actually buys at this stack count (§8.2).
	assert_eq(Data.get_status(&"dexterity").reward_at(StatusData.PLAYER, 2),
		"+1 Medium Chest")
	assert_eq(Data.get_status(&"dexterity").reward_at(StatusData.PLAYER, 5),
		"+1 Huge Chest and 1 Small Chest")
	# Strength and Speed pay no chest (the owner, 22 Nov 2026: "dash and bash are
	# fine enough"), at any stack.
	assert_eq(Data.get_status(&"strength").reward_at(StatusData.PLAYER, 5), "+1 Bash")
	assert_eq(Data.get_status(&"speed").reward_at(StatusData.PLAYER, 5), "+1 Dash")
	assert_eq(Data.get_status(&"marked").reward_at(StatusData.ENEMY, 1), "+1 Small Chest")

func test_every_status_has_art_and_does_something() -> void:
	for s in Data.all_statuses():
		var sd: StatusData = s
		# A goal side on either end, or the board: Stun is combat-only (§13.2).
		assert_true(sd.has_side(StatusData.PLAYER) or sd.has_side(StatusData.ENEMY)
			or sd.has_combat(), "%s acts on at least one side" % sd.id)
		assert_not_null(sd.image, "%s resolved its art" % sd.id)

# ---------------------------------------------------------------------------
# 2. The rules — the four quadrants
# ---------------------------------------------------------------------------

func test_a_goal_on_the_player_side_is_an_extra_objective_not_a_clause() -> void:
	GameState.apply_status(&"strength", 2)
	Fixtures.choose_solo(_enemy("Beat it"))
	# It pays the player; it does not tighten anything the enemy asked for.
	assert_eq(GameLoop2.goal_text_for(GameLoop2.arrival()), "Beat it",
		"a player-side goal leaves enemy goals alone")
	var objectives: Array = GameState.status_objectives()
	assert_eq(objectives.size(), 1, "it shows up as a standing objective")
	assert_eq((objectives[0]["status"] as StatusData).objective_text(StatusData.PLAYER, 2),
		"If beaten on a harder difficulty than normal, gain +1 Bash")

func test_a_clause_on_an_enemy_tightens_that_enemys_goal() -> void:
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"strength", 2, "current")
	assert_eq(GameLoop2.goal_text_for(GameLoop2.arrival()),
		"Beat it and you must be playing on a harder difficulty than normal")

func test_a_clause_on_the_player_tightens_every_enemys_goal() -> void:
	_register_player_clause()
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(false)          # it walks onto the board
	Fixtures.choose_solo(_enemy("Beat another"))
	GameState.apply_status(CLAUSE_ID, 3)
	assert_eq(GameLoop2.goal_text_for(GameLoop2.arrival()),
		"Beat another and you must get 3 achievements", "the current enemy")
	assert_eq(GameLoop2.goal_text_for(GameLoop2.stack[0]),
		"Beat it and you must get 3 achievements", "and the follower too")

func test_a_bonus_on_an_enemy_is_claimable_not_required() -> void:
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	assert_eq(GameLoop2.goal_text_for(GameLoop2.arrival()), "Beat it",
		"the goal itself is untouched")
	var bonuses: Array = GameLoop2.bonus_objectives_for(GameLoop2.arrival())
	assert_eq(bonuses.size(), 1, "it hangs a bonus objective off the enemy")
	assert_eq((bonuses[0]["status"] as StatusData).objective_text(StatusData.ENEMY, 2),
		"and if you get 2 achievements in one run, gain +1 Medium Chest")

func test_clauses_stack_enemy_first_then_player() -> void:
	_register_player_clause()
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"strength", 1, "current")
	GameState.apply_status(CLAUSE_ID, 2)
	assert_eq(GameLoop2.goal_text_for(GameLoop2.arrival()),
		"Beat it and you must be playing on a harder difficulty than normal"
		+ " and you must get 2 achievements",
		"the enemy's own clause reads before the one every enemy carries")

# --- targeting ------------------------------------------------------------

func test_target_all_covers_the_board_and_the_current_enemy() -> void:
	Fixtures.choose_solo(_enemy("A"))
	GameLoop2.beat_game(false)
	Fixtures.choose_solo(_enemy("B"))
	assert_eq(GameLoop2.apply_enemy_status(&"marked", 1, "all"), 2, "both bodies")
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.arrival()).size(), 1)
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.stack[0]).size(), 1)

func test_target_current_leaves_the_followers_alone() -> void:
	Fixtures.choose_solo(_enemy("A"))
	GameLoop2.beat_game(false)
	Fixtures.choose_solo(_enemy("B"))
	assert_eq(GameLoop2.apply_enemy_status(&"marked", 1, "current"), 1)
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.stack[0]).size(), 0,
		"the follower is untouched")

func test_target_random_lands_on_exactly_one_body() -> void:
	Fixtures.choose_solo(_enemy("A"))
	GameLoop2.beat_game(false)
	Fixtures.choose_solo(_enemy("B"))
	assert_eq(GameLoop2.apply_enemy_status(&"marked", 1, "random"), 1)
	var total: int = GameLoop2.enemy_statuses(GameLoop2.arrival()).size() \
		+ GameLoop2.enemy_statuses(GameLoop2.stack[0]).size()
	assert_eq(total, 1, "one body, whichever it was")

func test_applying_a_status_twice_raises_intensity() -> void:
	# Stackable: Intensity — a second Marked is one Marked at 2, not two Markeds.
	GameState.apply_status(&"marked", 1)
	assert_eq(GameState.apply_status(&"marked", 2), 3)
	assert_eq(GameState.status_list().size(), 1, "still one status")

func test_an_unknown_status_id_is_refused_rather_than_stored() -> void:
	assert_eq(GameState.apply_status(&"not_a_status", 2), 0)
	assert_false(GameState.has_status(&"not_a_status"))
	assert_eq(GameLoop2.apply_enemy_status(&"not_a_status", 2, "all"), 0)

# --- the enemy's statuses ride the body -----------------------------------

func test_a_status_on_the_current_enemy_survives_it_walking_onto_the_board() -> void:
	# The one place this could silently break: the current enemy is not on the
	# stack, and joining it rebuilds the entry.
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	GameLoop2.beat_game(false)
	assert_eq(GameLoop2.stack.size(), 1)
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.stack[0]).size(), 1,
		"Marked came with it")
	# Marked's ENEMY side is a `bonus`, not a clause on the goal. The mode, not just
	# the status, has to survive the move.
	assert_eq(GameLoop2.goal_text_for(GameLoop2.stack[0]), "Beat it")
	assert_eq(GameLoop2.bonus_objectives_for(GameLoop2.stack[0]).size(), 1,
		"and it is still a bonus over there")

func test_an_enemy_clause_survives_it_walking_onto_the_board() -> void:
	# The same move for the other mode: a clause has to still be welded onto the
	# goal once the enemy is a follower.
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"strength", 2, "current")
	GameLoop2.beat_game(false)
	assert_eq(GameLoop2.goal_text_for(GameLoop2.stack[0]),
		"Beat it and you must be playing on a harder difficulty than normal")

# ---------------------------------------------------------------------------
# 2b. Decay and payout
# ---------------------------------------------------------------------------

func test_a_player_clause_ticks_once_for_a_game_whose_goal_was_met() -> void:
	_register_player_clause()
	GameState.apply_status(CLAUSE_ID, 3)
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(true)
	assert_eq(GameState.status_stacks(CLAUSE_ID), 2, "one stack for the completion")

func test_a_player_clause_does_not_tick_on_a_missed_goal() -> void:
	_register_player_clause()
	GameState.apply_status(CLAUSE_ID, 3)
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(false)
	assert_eq(GameState.status_stacks(CLAUSE_ID), 3, "nothing was completed")

func test_a_player_clause_does_not_tick_on_a_free_game() -> void:
	# A game with no enemy reports goal_met = true (the checklist auto-clears), but
	# a goal nobody set can't have carried the clause.
	_register_player_clause()
	GameState.apply_status(CLAUSE_ID, 2)
	GameLoop2.beat_game(true)
	assert_eq(GameState.status_stacks(CLAUSE_ID), 2)

func test_a_player_clause_ticks_once_per_game_not_once_per_goal() -> void:
	# Clearing four followers in one game must not wipe a 4-stack status whole:
	# the sheet's "decrease stack by 1 when completed" is a per-game count.
	_register_player_clause()
	GameState.apply_status(CLAUSE_ID, 4)
	var instances: Array = []
	for i in range(3):
		instances.append(Fixtures.choose_solo(_enemy("Goal %d" % i)))
		GameLoop2.beat_game(false)
	Fixtures.choose_solo(_enemy("Current"))
	GameLoop2.beat_game(true, instances)
	assert_eq(GameState.status_stacks(CLAUSE_ID), 3, "one tick for the whole game")

func test_a_player_clause_falls_off_at_zero() -> void:
	_register_player_clause()
	GameState.apply_status(CLAUSE_ID, 1)
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(true)
	assert_false(GameState.has_status(CLAUSE_ID), "spent")
	assert_eq(GameState.status_list().size(), 0, "and pruned, not left at zero")

func test_a_player_objective_pays_out_and_stays() -> void:
	GameState.apply_status(&"strength", 2)
	GameState.bash = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(true, [], {"status_goals": [&"strength"]})
	assert_eq(GameState.bash, 1, "a flat +1 Bash, whatever the stack")
	assert_eq(GameState.pending_chests, 0, "and no chest (the owner, 22 Nov 2026)")
	assert_eq(GameState.status_stacks(&"strength"), 2,
		"the status persists — its side does not decay")

func test_a_player_objective_pays_nothing_when_it_is_not_ticked() -> void:
	GameState.apply_status(&"strength", 2)
	GameState.bash = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(true)
	assert_eq(GameState.bash, 0, "an unticked standing goal is simply not claimed")

func test_claiming_an_enemy_bonus_pays_and_ticks_that_enemy() -> void:
	var inst: int = Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	var res: Dictionary = GameLoop2.beat_game(false, [],
		{"bonuses": [{"instance": inst, "status": &"marked"}]})
	assert_eq(int(res.get("status_rewards", 0)), 1, "the claim resolved")
	assert_eq(GameState.pending_chests, 1, "[chest reward] 2 is one Medium chest")
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.stack[0])[0]["stacks"], 2,
		"and the claim spends no stack (Each Game, the owner, 22 Nov 2026)")

func test_an_enemy_bonus_can_be_claimed_on_the_game_that_kills_it() -> void:
	# The claim is resolved BEFORE the board is, so beating an enemy and claiming
	# its bonus in the same game pays both rather than swallowing the bonus.
	var inst: int = Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"marked", 1, "current")
	var res: Dictionary = GameLoop2.beat_game(true, [],
		{"bonuses": [{"instance": inst, "status": &"marked"}]})
	assert_eq(int(res.get("status_rewards", 0)), 1, "the bonus still paid")
	assert_eq(GameLoop2.stack.size(), 0, "and the enemy still died")

func test_a_clause_side_cannot_be_claimed_as_an_enemy_bonus() -> void:
	# The modes are not interchangeable: Strength's enemy side is a tax, and there
	# is nothing to claim on it.
	var inst: int = Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"strength", 2, "current")
	assert_false(GameLoop2.claim_enemy_bonus(inst, &"strength"))
	assert_eq(GameState.pending_chests, 0)

func test_a_clause_side_cannot_be_claimed_as_a_player_objective() -> void:
	_register_player_clause()
	GameState.apply_status(CLAUSE_ID, 2)
	assert_false(GameLoop2.claim_player_objective(CLAUSE_ID))
	assert_eq(GameState.status_stacks(CLAUSE_ID), 2, "and nothing ticked")

# ---------------------------------------------------------------------------
# 2b. BURN — the demand and the way out (§13)
#
# Burn is the status that broke the mould twice over. Its player side is a
# `demand`: an obligation that pays nothing for being met and CHARGES for being
# missed, billed at the end of the game after the enemies have swung. Its enemy
# side is an `instead`: a second way to clear a body, which the run must not
# record as a beat, because the enemy's own condition was never set.
#
# It was the first status with a ceiling (`Max: 3`), dropped 22 Nov 2026: it lasts
# X games now, and the cap only shortened that.
# ---------------------------------------------------------------------------

# A boss, for the one place the way out is refused.
func _boss(goal: String = "Beat the boss") -> GoalEnemyData:
	var e: GoalEnemyData = _enemy(goal)
	e.id = &"synthetic_boss"
	e.display_name = "Synthetic Boss"
	e.boss = true
	return e

func test_burn_asks_for_three_on_either_side() -> void:
	# The owner, 22 Nov 2026: "skip 3 or take 3". The curves (X on you, 4-X on a
	# body) are gone; a stack is a game it lasts.
	var burn: StatusData = Data.get_status(&"burn")
	for x in [1, 3]:
		assert_eq(burn.condition_text(StatusData.PLAYER, x), "beat the run while skipping or trashing 3 items/upgrades")
		assert_eq(burn.condition_text(StatusData.ENEMY, x), "beat the run while skipping or trashing 3 items/upgrades")

func test_a_demand_reads_as_an_obligation_with_a_price() -> void:
	# Not "If you do this, gain": there is no version of the game where a demand
	# goes unanswered — the answer is either the thing or the price.
	var burn: StatusData = Data.get_status(&"burn")
	assert_eq(burn.objective_text(StatusData.PLAYER, 2),
		"You must beat the run while skipping or trashing 3 items/upgrades, or take 3 Damage")
	assert_eq(burn.penalty_at(StatusData.PLAYER, 2), "take 3 Damage",
		"and the price is flat")
	assert_eq(burn.reward_at(StatusData.PLAYER, 1), "", "a demand pays nothing")

func test_a_demand_is_a_row_the_player_answers() -> void:
	GameState.apply_status(&"burn", 1)
	var rows: Array = GameState.status_objectives()
	assert_eq(rows.size(), 1, "it stands on the checklist like a standing goal")
	assert_eq((rows[0]["status"] as StatusData).id, &"burn")

func test_burn_has_no_cap() -> void:
	# The owner, 22 Nov 2026: "no burn limit".
	assert_eq(Data.get_status(&"burn").max_stacks, 0, "the sheet authors no Max")
	GameState.apply_status(&"burn", 5)
	assert_eq(GameState.status_stacks(&"burn"), 5)

func test_an_authored_cap_stops_the_climb() -> void:
	# The RULE, which stays for any status that authors a `Max: N`: no status does
	# today, so this lends Burn one for the length of the test.
	var burn: StatusData = Data.get_status(&"burn")
	burn.max_stacks = 3
	GameState.apply_status(&"burn", 5)
	assert_eq(GameState.status_stacks(&"burn"), 3, "on the player")
	var inst: int = Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_status_to(inst, &"burn", 9)
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.stack[0])[0]["stacks"], 3,
		"and on a body")
	burn.max_stacks = 0

# --- Burn eats the paper you are carrying (§13.1) ---------------------------
#
# One in four every time Burn LANDS on the player, a random carried scroll goes
# up with it. These drive the coin through `seed()` rather than asserting on a
# quarter of a sample: GameState rolls on an rng seeded off the global one
# (Stats.run_rng), so a seeded run is deterministic and the test is about the
# RULE rather than about the odds. The roll is Luck's (Favour.LOW: Luck keeps the
# scroll safe, test_luck), so the seeds are found through the same call.

func _pack_scrolls(n: int) -> void:
	for _i in range(n):
		GameState.add_scroll_loot(&"scroll_of_teleportation")

# The first seed in each pair burns, the second does not — found by running the
# loop below, and asserted so a change to the roll order fails here loudly rather
# than turning one of these tests into a tautology.
func _burns_at(s: int) -> bool:
	seed(s)
	return Stats.roll_chance(Stats.run_rng(), GameState.BURN_SCROLL_CHANCE * 100.0, Stats.Favour.LOW)

func _seed_that_burns() -> int:
	for s in range(1, 400):
		if _burns_at(s):
			return s
	return -1

func _seed_that_spares() -> int:
	for s in range(1, 400):
		if not _burns_at(s):
			return s
	return -1

# LUCK KEEPS THE SCROLL SAFE (the owner, 3 Dec 2026): at 4 Luck a scroll burns only
# if all three rolls say so, about 1.6% where no Luck is 25%.
func test_luck_keeps_a_carried_scroll_out_of_the_fire() -> void:
	seed(20261203)
	var plain: int = _scrolls_burnt(0, 200)
	var lucky: int = _scrolls_burnt(4, 200)
	assert_between(plain, 30, 75, "about one in four with no Luck")
	assert_lt(lucky, 12, "almost never at 4 Luck")

func _scrolls_burnt(luck: int, trials: int) -> int:
	GameState.luck = luck
	var burnt: int = 0
	for _i in range(trials):
		if GameState.loot_scrolls().is_empty():
			_pack_scrolls(1)
		var before: int = GameState.loot_scrolls().size()
		GameState.apply_status(&"burn", 1)
		if GameState.loot_scrolls().size() < before:
			burnt += 1
	GameState.luck = 0
	return burnt

func test_a_burn_that_lands_can_take_a_carried_scroll_with_it() -> void:
	_pack_scrolls(3)
	seed(_seed_that_burns())
	GameState.apply_status(&"burn", 1)
	assert_eq(GameState.loot_scrolls().size(), 2,
		"one scroll in the pack went up with the fire")

func test_a_burn_usually_leaves_the_pack_alone() -> void:
	_pack_scrolls(3)
	seed(_seed_that_spares())
	GameState.apply_status(&"burn", 1)
	assert_eq(GameState.loot_scrolls().size(), 3, "three in four, nothing burns")

func test_only_scrolls_burn() -> void:
	# Paper burns; a capsule and a bottle do not. This is the first thing that
	# tells the three alphabets apart while they are still in the pack.
	GameState.add_pill_loot(&"health_up")
	_pack_scrolls(1)
	seed(_seed_that_burns())
	GameState.apply_status(&"burn", 3)
	assert_eq(GameState.loot_scrolls().size(), 0, "the scroll went")
	assert_eq(GameState.loot_pills().size(), 1, "the pill did not")

func test_a_burn_that_a_cap_eats_sets_nothing_alight() -> void:
	# A stack that never lands is not a fire. No status is capped since Burn lost
	# its Max (22 Nov 2026), so the cap is lent for the test.
	var burn: StatusData = Data.get_status(&"burn")
	burn.max_stacks = 3
	GameState.apply_status(&"burn", 3)
	_pack_scrolls(2)
	seed(_seed_that_burns())
	GameState.apply_status(&"burn", 1)
	burn.max_stacks = 0
	assert_eq(GameState.loot_scrolls().size(), 2, "nothing was applied, so nothing burns")

func test_burn_ticking_down_burns_nothing() -> void:
	# A decay is `apply_status(id, -1)`, and losing a stack must not cost a scroll.
	GameState.apply_status(&"burn", 2)
	_pack_scrolls(2)
	seed(_seed_that_burns())
	GameState.remove_status(&"burn", 1)
	assert_eq(GameState.loot_scrolls().size(), 2)

func test_only_burn_burns_scrolls() -> void:
	_pack_scrolls(2)
	seed(_seed_that_burns())
	GameState.apply_status(&"strength", 1)
	assert_eq(GameState.loot_scrolls().size(), 2, "Strength is not on fire")

func test_an_empty_pack_survives_a_burn() -> void:
	seed(_seed_that_burns())
	GameState.apply_status(&"burn", 1)
	assert_eq(GameState.status_stacks(&"burn"), 1, "the Burn still lands")

func test_a_timed_burn_burns_a_scroll_too() -> void:
	# A borrowed stack is still a fire — the timed layer takes the same clause.
	_pack_scrolls(2)
	seed(_seed_that_burns())
	GameState.apply_status(&"burn", 1, 2)
	assert_eq(GameState.loot_scrolls().size(), 1)

func test_an_uncapped_status_still_climbs_forever() -> void:
	assert_eq(Data.get_status(&"strength").max_stacks, 0, "no ceiling authored")
	GameState.apply_status(&"strength", 7)
	assert_eq(GameState.status_stacks(&"strength"), 7)

func test_a_capped_status_still_ticks_down_from_over_the_cap() -> void:
	# A save written before the cap — or a cap the sheet lowered — leaves stacks
	# above it. They come off one at a time rather than being frozen there.
	GameState.player_statuses[&"burn"] = 5
	GameState.remove_status(&"burn", 1)
	assert_eq(GameState.status_stacks(&"burn"), 4, "down, not clamped up to 3")

func test_an_instead_side_offers_a_second_way_through_the_goal() -> void:
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	assert_eq(GameLoop2.goal_text_for(GameLoop2.arrival()),
		"Beat it or instead beat the run while skipping or trashing 3 items/upgrades")
	assert_eq(GameLoop2.alternatives_for(GameLoop2.arrival()).size(), 1)
	assert_eq(GameLoop2.required_clauses_for(GameLoop2.arrival()).size(), 0,
		"it is an alternative to the goal, not another string on it")

func test_the_way_out_comes_after_every_clause_it_is_an_alternative_to() -> void:
	# It replaces the goal AND its clauses, so it reads last — "or instead" hanging
	# off the middle of the line would say it replaced only the tail of it.
	_register_player_clause()
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	GameState.apply_status(CLAUSE_ID, 2)
	assert_eq(GameLoop2.goal_text_for(GameLoop2.arrival()),
		"Beat it and you must get 2 achievements"
		+ " or instead beat the run while skipping or trashing 3 items/upgrades")

func test_a_boss_is_never_offered_the_way_out() -> void:
	# A boss's goal is the whole of what the boss is (§7.1). A way around it would
	# be a way around the run's own gates.
	var inst: int = Fixtures.choose_solo(_boss("Beat the boss"))
	GameLoop2.apply_enemy_status(&"burn", 2, "current")
	assert_eq(GameLoop2.alternatives_for(GameLoop2.arrival()).size(), 0,
		"no row is offered")
	assert_eq(GameLoop2.goal_text_for(GameLoop2.arrival()), "Beat the boss",
		"and the goal line is the goal")
	assert_false(GameLoop2.claim_enemy_alternative(inst, &"burn"),
		"nor can one be claimed anyway")

# …BUT IT SAYS SO. Refusing the way out and drawing nothing at all are the same
# picture from the player's side: a Burn pip on a boss, and no row, no line and no
# tick anywhere. That reads as the burn having failed to apply, not as a rule about
# bosses — so the alternatives a boss is carrying and ignoring are their own list.
func test_a_boss_says_which_ways_out_it_is_nullifying() -> void:
	var inst: int = Fixtures.choose_solo(_boss("Beat the boss"))
	GameLoop2.apply_enemy_status(&"burn", 2, "current")
	var entry: Dictionary = GameLoop2.arrival()
	assert_eq(GameLoop2.alternatives_for(entry).size(), 0, "still not on offer")
	var dead: Array = GameLoop2.nullified_alternatives_for(entry)
	assert_eq(dead.size(), 1, "but the boss is visibly carrying one")
	if dead.is_empty():
		return
	assert_eq((dead[0]["status"] as StatusData).id, &"burn", "and it is the Burn")
	assert_false(GameLoop2.claim_enemy_alternative(inst, &"burn"),
		"naming it changes nothing about what it buys")

func test_an_ordinary_body_nullifies_nothing() -> void:
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	var entry: Dictionary = GameLoop2.arrival()
	assert_eq(GameLoop2.alternatives_for(entry).size(), 1, "the way out is real here")
	assert_eq(GameLoop2.nullified_alternatives_for(entry).size(), 0,
		"so there is nothing to warn about")

# The pip's own words follow. A nullified way-out must not read as the good news an
# `instead` normally is — the colour is the fastest thing on a card.
func test_a_nullified_status_card_stops_promising_a_way_out() -> void:
	var burn: StatusData = Data.get_status(&"burn")
	assert_not_null(burn)
	if burn == null:
		return
	var live: Dictionary = burn.hover_card(StatusData.ENEMY, 2, false)
	var dead: Dictionary = burn.hover_card(StatusData.ENEMY, 2, true)
	assert_true(String(live["lines"][0]).contains("can be met instead"),
		"an ordinary body offers it: %s" % live["lines"][0])
	assert_true(String(dead["lines"][0]).contains("goal alone"),
		"a boss says the way out is void: %s" % dead["lines"][0])
	assert_ne(dead["accent"], live["accent"], "and it stops reading gold")
	assert_true(burn.tooltip_for(StatusData.ENEMY, 2, true).contains("Nullified"),
		"the plain-text fallback says it too")

# A STATUS IS AUTHORED PER SIDE, and the two are routinely opposites: Burn on YOU
# is an obligation that bites for 3, Burn on an ENEMY is a second way through its
# goal. A reader on neither side — an item's keyword strip, which describes the
# mechanic rather than one application of it — has to be given both, or it prints
# the wrong half. Staff of Flame says "Apply +3 Burn to a target enemy", and the
# footnote under it used to explain what Burn does to the player.
func test_a_two_sided_status_describes_both_sides_for_an_outside_reader() -> void:
	var burn: StatusData = Data.get_status(&"burn")
	assert_not_null(burn)
	if burn == null:
		return
	assert_true(burn.has_side(StatusData.PLAYER) and burn.has_side(StatusData.ENEMY),
		"Burn is authored on both sides")
	var both: String = burn.tooltip_both(1)
	assert_true(both.contains("On an enemy"), "the enemy side is labelled: %s" % both)
	assert_true(both.contains("On you"), "and so is the player's")
	assert_true(both.contains("instead"), "the enemy reading is in there")
	assert_true(both.contains("Damage") or both.contains("damage"),
		"and so is what it costs you")

# …and a ONE-SIDED status grows no heading it doesn't need. Built here rather than
# hunted for in the roster: every status that ships today is authored on both
# sides, so a loop over the catalogue asserts nothing at all — and the branch is
# about the shape of the data, not about which rows happen to exist this week.
func test_a_one_sided_status_says_its_one_side_without_a_heading() -> void:
	var enemy_only := StatusData.new()
	enemy_only.display_name = "Enemy Only"
	enemy_only.on_enemy = {"mode": "bonus", "condition": "do the thing",
		"reward": [], "reward_text": "a prize", "decay": false}
	var only_theirs: String = enemy_only.tooltip_both(1)
	assert_false(only_theirs.contains("On an enemy —"),
		"one side needs no label to tell it from the other: %s" % only_theirs)
	assert_true(only_theirs.contains("Bonus"), "and it is the side that does something")

	var player_only := StatusData.new()
	player_only.display_name = "Player Only"
	player_only.on_player = {"mode": "goal", "condition": "do the other thing",
		"reward": [], "reward_text": "a prize", "decay": false}
	var only_mine: String = player_only.tooltip_both(1)
	assert_false(only_mine.contains("On you —"), "the same from the other end")
	assert_true(only_mine.contains("Standing goal"), "and it is the player's side")

func test_clearing_a_goal_the_other_way_hits_the_body_like_a_goal_does() -> void:
	var inst: int = Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	var res: Dictionary = GameLoop2.beat_game(false, [],
		{"instead": [{"instance": inst, "status": &"burn"}]})
	assert_eq(res.get("instead_cleared", []), [inst], "reported as its own list")
	assert_eq(GameLoop2.stack.size(), 0, "and the body is off the board")
	assert_eq(int(res.get("drops", 0)), 1, "a full defeat: it dropped its item")

func test_taking_burns_way_out_spends_no_stack() -> void:
	# Each Game (the owner, 22 Nov 2026): on an enemy, Burn never wears away by
	# itself, and taking the way out costs it nothing — the body leaves with it.
	var e: GoalEnemyData = _enemy("Beat it")
	e.health = 2                       # survives the hit, so its stacks can be read
	var inst: int = Fixtures.choose_solo(e)
	GameLoop2.apply_enemy_status(&"burn", 2, "current")
	GameLoop2.beat_game(false, [], {"instead": [{"instance": inst, "status": &"burn"}]})
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.stack[0])[0]["stacks"], 2,
		"the way out spends nothing")

func test_the_way_out_does_not_satisfy_a_player_clause() -> void:
	# A player clause rides every enemy's GOAL. A goal cleared without its condition
	# ever being set carried nothing to satisfy, so the clause does not tick.
	var inst: int = Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	GameState.apply_status(&"marked", 2)
	var res: Dictionary = GameLoop2.beat_game(false, [],
		{"instead": [{"instance": inst, "status": &"burn"}]})
	assert_eq(res.get("statuses_ticked", []), [], "nothing ticked off")
	assert_eq(GameState.status_stacks(&"marked"), 1, "only the game's own wear touched it")

func test_a_way_out_cannot_be_claimed_off_a_body_that_is_not_burned() -> void:
	var inst: int = Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"marked", 1, "current")
	assert_false(GameLoop2.claim_enemy_alternative(inst, &"burn"), "no Burn on it")
	assert_false(GameLoop2.claim_enemy_alternative(inst, &"marked"),
		"and a bonus side is not an alternative")
	var res: Dictionary = GameLoop2.beat_game(false, [],
		{"instead": [{"instance": inst, "status": &"burn"}]})
	assert_eq(res.get("instead_cleared", []), [], "so the claim clears nothing")
	assert_eq(GameLoop2.stack.size(), 1, "and the body is still standing")

# --- what a missed demand costs -------------------------------------------

func test_a_missed_demand_bites_at_the_end_of_the_game() -> void:
	GameState.apply_status(&"burn", 1)
	GameState.shields = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	var before: int = GameState.hp
	var res: Dictionary = GameLoop2.beat_game(true)
	assert_eq(before - GameState.hp, 3, "3 Damage, as the sheet says")
	assert_eq(int(res.get("damage_taken", 0)), 3, "billed to the game's own summary")
	var bites: Array = res.get("status_penalties", [])
	assert_eq(bites.size(), 1, "and reported, so the run can say what happened")
	assert_eq((bites[0] as Dictionary)["status"], &"burn")

# Gecko Gi (docs/loot-passives.md §17): the bill is read, and costs nothing.
func test_gecko_gi_takes_the_damage_of_a_missed_burn() -> void:
	Fixtures.trinket(self, &"gecko_gi", 0)
	GameState.apply_status(&"burn", 1)
	GameState.shields = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	var before: int = GameState.hp
	var res: Dictionary = GameLoop2.beat_game(true)
	assert_eq(GameState.hp, before, "no Health lost")
	assert_eq(int(res.get("damage_taken", 0)), 0, "and none billed")
	var bites: Array = res.get("status_penalties", [])
	assert_eq(bites.size(), 1, "still reported, so the run can say why")
	assert_eq(String((bites[0] as Dictionary).get("warded_by", "")), "Gecko Gi")
	assert_eq(GameState.status_stacks(&"burn"), 0, "and the game still wears it away")

func test_gecko_gi_out_of_the_pack_wards_nothing() -> void:
	Fixtures.trinket(self, &"gecko_gi", 0)
	GameState.destroy_loot_at(0)
	GameState.apply_status(&"burn", 1)
	GameState.shields = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	var before: int = GameState.hp
	GameLoop2.beat_game(true)
	assert_eq(before - GameState.hp, 3, "the bill bites as ever")

func test_answering_a_demand_costs_nothing_and_sheds_a_stack() -> void:
	GameState.apply_status(&"burn", 2)
	GameState.shields = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	var before: int = GameState.hp
	var res: Dictionary = GameLoop2.beat_game(true, [], {"status_goals": [&"burn"]})
	assert_eq(GameState.hp, before, "nothing to pay")
	assert_eq(res.get("status_penalties", []), [], "nothing bit")
	assert_eq(GameState.status_stacks(&"burn"), 1, "and it shed a stack")

func test_the_last_stack_of_an_answered_demand_takes_the_status_with_it() -> void:
	GameState.apply_status(&"burn", 1)
	GameState.shields = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	var before: int = GameState.hp
	GameLoop2.beat_game(true, [], {"status_goals": [&"burn"]})
	assert_false(GameState.has_status(&"burn"), "paid off and gone")
	assert_eq(GameState.hp, before, "without a parting bite")

func test_a_burn_bites_every_game_it_lasts_and_then_goes() -> void:
	# LASTS X GAMES (the owner, 22 Nov 2026): two stacks are two games, each one
	# missed bites, and then it is gone whether or not it was ever answered.
	GameState.apply_status(&"burn", 2)
	GameState.shields = 0
	var before: int = GameState.hp
	for i in range(3):
		Fixtures.choose_solo(_enemy("Beat it"))
		GameLoop2.beat_game(true)
	assert_eq(before - GameState.hp, 6, "two games, two bites, and none on the third")
	assert_eq(GameState.status_stacks(&"burn"), 0, "and it has worn off")

func test_answering_a_burn_does_not_end_it_early() -> void:
	GameState.apply_status(&"burn", 2)
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(true, [], {"status_goals": [&"burn"]})
	assert_eq(GameState.status_stacks(&"burn"), 1, "one game worn, the answer sheds nothing more")

# MARKED's price (the owner, 22 Nov 2026): miss it and a random enemy on the board
# gains 3 Strength.
func test_a_missed_marked_strengthens_a_random_enemy() -> void:
	GameState.apply_status(&"marked", 1)
	var e: GoalEnemyData = _enemy("Beat it")
	e.health = 3                       # stays on the board, so its statuses can be read
	Fixtures.choose_solo(e)
	var hp_before: int = GameState.hp
	GameLoop2.beat_game(false)
	var strength: int = 0
	for body in GameLoop2.stack:
		for row in GameLoop2.enemy_statuses(body):
			if (row["status"] as StatusData).id == &"strength":
				strength += int(row["stacks"])
	assert_eq(strength, 3, "3 Strength on an enemy")
	assert_eq(GameState.hp, hp_before, "and no damage to you")

func test_the_shields_are_still_standing_when_a_burn_bites() -> void:
	# It lands at the end of the game but BEFORE the shields go with it (§3), so
	# one of them stops it — the whole 3, for one shield, like any other instance.
	GameState.apply_status(&"burn", 1)
	GameState.shields = 5
	GameState.bonus_shields = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	var before: int = GameState.hp
	var res: Dictionary = GameLoop2.beat_game(true)
	assert_eq(GameState.hp, before, "a shield took it")
	assert_eq(int(res.get("blocked", 0)), 3, "all three points of it, for one shield")
	assert_eq(int(res.get("shields_expired", 0)), 4, "and the other four expired after")

func test_a_burn_does_not_bite_a_run_the_enemies_already_ended() -> void:
	# The bill comes after the swings, and there is no after for a run the swings
	# ended. The swings have to be BOUGHT here: a reported game hands the board
	# only the Amulet's extra turns (§7.4), and a headless run has none.
	GameState.apply_status(&"burn", 1)
	GameState.shields = 0
	GameState.bonus_shields = 0
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(false)                 # its enemy walks onto the board
	Fixtures.choose_solo(_enemy("Beat another"))
	for entry in GameLoop2.stack:
		entry["col"] = 1                       # everything is in the front column
	GameState.hp = 1
	GameLoop2.attempt_turn()                   # a lost run's turn: the front line swings
	assert_true(GameLoop2.run_over, "the swings ended it")
	var res: Dictionary = GameLoop2.beat_game(false)
	assert_eq(res.get("status_penalties", []), [], "the burn never got its turn")

func test_a_lethal_burn_ends_the_run() -> void:
	GameState.apply_status(&"burn", 1)
	GameState.shields = 0
	GameState.hp = 2
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(true)
	assert_eq(GameState.hp, 0, "it took the last of it")
	assert_true(GameLoop2.run_over, "and the run went with it")

func test_the_take_damage_verb_resolves_on_the_battlefield() -> void:
	# Which is the whole difference between it and `lose_hp`: a shield stops it,
	# because "take 3 Damage" has to mean in a status what it means in combat —
	# one instance of damage, and one shield is enough to eat the whole of it.
	GameState.shields = 2
	GameState.bonus_shields = 0
	var before: int = GameState.hp
	EffectSystem.apply({"type": "take_damage", "value": 3}, {})
	assert_eq(GameState.shields, 1, "one shield stopped it, whatever its size")
	assert_eq(before - GameState.hp, 0, "so nothing reached Health")
	EffectSystem.apply({"type": "take_damage", "value": 3}, {})
	EffectSystem.apply({"type": "take_damage", "value": 3}, {})
	assert_eq(GameState.shields, 0)
	assert_eq(before - GameState.hp, 3, "the third one had nothing in front of it")

func test_burn_halves_what_a_body_hits_for() -> void:
	# Rounded the way every other hit is: a 2-damage body comes down to 1, and a
	# 1-damage body is already as small as a hit gets.
	var e: GoalEnemyData = _enemy("Beat it")
	e.damage = 2
	Fixtures.choose_solo(e)
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	assert_eq(GameLoop2.enemy_damage(GameLoop2.arrival()), 1, "halved")
	GameLoop2.apply_enemy_status(&"burn", 2, "current")
	assert_eq(GameLoop2.enemy_damage(GameLoop2.arrival()), 1,
		"and flat: the stacks move the condition, not the halving")

func test_burns_halving_is_felt_by_enemies_only() -> void:
	# There is no player attack for a halving to sit on, so Burn's Player Combat
	# cell is blank — the cell decides it, not the word "debuff".
	var burn: StatusData = Data.get_status(&"burn")
	assert_true(burn.is_debuff())
	assert_true(burn.combat_applies(StatusData.ENEMY))
	assert_false(burn.combat_applies(StatusData.PLAYER))

# ---------------------------------------------------------------------------
# 3. The wiring
# ---------------------------------------------------------------------------

func test_the_apply_status_effect_reaches_the_player() -> void:
	EffectSystem.apply({"type": "apply_status", "status": "marked", "value": 2}, {})
	assert_eq(GameState.status_stacks(&"marked"), 2, "target defaults to the player")

func test_the_apply_status_effect_reaches_the_board() -> void:
	Fixtures.choose_solo(_enemy("Beat it"))
	EffectSystem.apply({"type": "apply_status", "status": "strength", "value": 1,
		"target": "current"}, {})
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.arrival()).size(), 1)
	assert_eq(GameState.status_stacks(&"strength"), 0, "and not the player")

func test_player_statuses_round_trip_through_a_save() -> void:
	GameState.apply_status(&"marked", 3)
	GameState.apply_status(&"strength", 1)
	var blob: Dictionary = GameState.serialize_statuses()
	GameState.reset_run()
	assert_eq(GameState.status_list().size(), 0, "cleared by the run reset")
	GameState.restore_statuses(blob)
	assert_eq(GameState.status_stacks(&"marked"), 3)
	assert_eq(GameState.status_stacks(&"strength"), 1)

func test_a_status_id_the_catalog_lost_is_dropped_on_load() -> void:
	GameState.restore_statuses({"marked": 2, "deleted_status": 5})
	assert_eq(GameState.status_stacks(&"marked"), 2)
	assert_false(GameState.has_status(&"deleted_status"),
		"a status with no resource would render as a blank clause")

func test_enemy_statuses_round_trip_through_a_save() -> void:
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	GameLoop2.beat_game(false)
	var blob: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	assert_eq(GameLoop2.stack.size(), 0)
	GameLoop2.restore(blob)
	# The synthetic enemy isn't in the catalog, so the entry itself won't rehydrate
	# — assert on the serialized shape instead, which is what SaveSystem writes.
	var saved: Array = blob.get("stack", [])
	assert_eq(saved.size(), 1)
	assert_eq(int((saved[0]["statuses"] as Dictionary).get("marked", 0)), 2,
		"the body's statuses are in the save blob")

func test_a_real_enemy_keeps_its_statuses_across_a_save() -> void:
	var real: GoalEnemyData = Data.all_goal_enemies()[0]
	Fixtures.choose_solo(real)
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	GameLoop2.beat_game(false)
	var blob: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	GameLoop2.restore(blob)
	assert_eq(GameLoop2.stack.size(), 1, "the body came back")
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.stack[0])[0]["stacks"], 2,
		"and so did its Marked")

# --- the display contract -------------------------------------------------

func test_goal_text_of_an_empty_entry_is_empty_not_a_crash() -> void:
	assert_eq(GameLoop2.goal_text_for({}), "", "no current game, no goal line")

func test_a_side_with_no_reward_still_renders_its_wording() -> void:
	# A payout-free objective is legal — nothing in the schema requires a reward.
	var s: StatusData = _status(&"synthetic",
		_sideblock("goal", "you do the thing"),
		_sideblock("bonus", "you do the thing"))
	assert_eq(s.objective_text(StatusData.PLAYER, 1), "If you do the thing",
		"no reward, no trailing comma")
	assert_eq(s.objective_text(StatusData.ENEMY, 1), "and if you do the thing")

func test_a_side_left_blank_is_inert() -> void:
	# A status is allowed to act on only one side; the other reads as doing nothing
	# rather than as an empty clause welded onto every goal.
	var s: StatusData = _status(&"synthetic", _sideblock("goal", "you do the thing"))
	assert_true(s.has_side(StatusData.PLAYER))
	assert_false(s.has_side(StatusData.ENEMY))
	assert_eq(s.mode_for(StatusData.ENEMY), &"")
	assert_false(s.is_claimable(StatusData.ENEMY))

# ---------------------------------------------------------------------------
# 4. The views — where a status is actually READ
#
# The board is the primary surface: the player's own statuses under the hero's
# portrait, an enemy's under its box. Both go through the same pip and the same
# tooltip, so a status cannot say one thing in one place and something else in
# another.
# ---------------------------------------------------------------------------

const OVERWORLD := preload("res://scenes/redesign2/Overworld2.tscn")

# A mounted overworld with a run under way, for the view tests.
func _booted():
	var ui = OVERWORLD.instantiate()
	add_child_autofree(ui)
	ui.choose_start(0)
	# The opening game stands an ESCORT beside its enemy (§7.5). Everything below
	# is about what a status does to ONE body, so it comes straight back off —
	# same reason as Fixtures.choose_solo.
	if GameLoop2.second_body_instance() > 0:
		GameLoop2.despawn(GameLoop2.second_body_instance())
	return ui

# Strip the abilities (§7.6) off everything on the board.
#
# The offering rolls a RANDOM enemy, and an ability can spend a body's whole turn
# on something other than you — a Cultist's Ritual, a Revola's Defensive Stance, a
# Carcass laying a fly. A test that assumed a turn of the board was a swing was
# therefore only USUALLY true: it passed on the forty-odd ordinary enemies and
# failed on the handful with a first-turn intent, which reads exactly like a flake
# and is not one. These tests are about STATUSES; the abilities have their own
# file (test_enemy_abilities.gd).
func _disarm_board() -> void:
	for entry in GameLoop2.stack:
		entry["abilities"] = []

func test_the_hero_strip_shows_the_players_statuses() -> void:
	var ui = _booted()
	assert_false(ui._board._hero_statuses.visible, "hidden while nothing is on you")
	GameState.apply_status(&"marked", 2)
	GameState.apply_status(&"strength", 1)
	ui._board.refresh()
	assert_true(ui._board._hero_statuses.visible, "and shown once something is")
	assert_eq(ui._board._hero_statuses.get_child_count(), 2, "one pip per status")

func test_the_hero_strip_sits_between_the_portrait_and_the_health() -> void:
	# The order is the whole point of where it was put: tries / who you are / what
	# is riding you / what is left of you.
	var ui = _booted()
	GameState.apply_status(&"marked", 1)
	ui._board.refresh()
	var column: Node = ui._board._hero_statuses.get_parent()
	var portrait: Node = ui._board._hero_icon.get_parent()   # the framed portrait
	assert_gt(ui._board._hero_statuses.get_index(), portrait.get_index(),
		"statuses come after the portrait")
	assert_lt(ui._board._hero_statuses.get_index(), ui._board._hero_hp.get_index(),
		"and before the health")
	assert_eq(column, ui._board._hero_hp.get_parent(), "all in the one hero column")

# A pip's hover is a CARD now (HoverCard), not a wall of plain text — so what it
# says is asserted off the model the card is built from rather than off
# `tooltip_text`, which is only the fallback string.
func test_a_status_pip_carries_the_full_hover_card() -> void:
	var ui = _booted()
	GameState.apply_status(&"speed", 3)
	ui._board.refresh()
	var pip: Control = ui._board._hero_statuses.get_child(0)
	assert_true(pip.has_meta(HoverCard.META), "the pip carries a hover card")
	var card: Dictionary = pip.get_meta(HoverCard.META)
	assert_eq(String(card.get("title", "")), "Speed", "the name heads it")
	assert_string_contains(String(card.get("subtitle", "")), "3 stacks",
		"with the live stack count under it")
	assert_string_contains("\n".join(PackedStringArray(card.get("lines", []))),
		"under an hour", "and the line at that stack")
	# The fallback text Godot needs before it will ask for a custom tooltip at all.
	assert_string_contains(pip.tooltip_text, "Speed", "and the plain fallback still names it")

# The card is drawable, and what it draws is what the model said.
func test_a_hover_card_draws_its_model() -> void:
	var speed: StatusData = Data.get_status(&"speed")
	var card: Control = HoverCard.build(speed.hover_card(StatusData.PLAYER, 3))
	assert_not_null(card, "the model builds a card")
	assert_string_contains(Page.labels_text(card), "Speed", "with the name on it")
	assert_string_contains(Page.labels_text(card), "3 stacks", "and the stack count")
	card.queue_free()

func test_the_tooltip_names_what_each_side_does() -> void:
	var marked: StatusData = Data.get_status(&"marked")
	# The player side is an obligation with a price now, so it opens the way every
	# demand does — "Every game", and the cost of a game where it went unanswered.
	assert_string_contains(marked.tooltip_for(StatusData.PLAYER, 2),
		"Every game", "the player side is an obligation, not an offer")
	assert_string_contains(marked.tooltip_for(StatusData.PLAYER, 2),
		"a random enemy gains 3 Strength", "and it names what missing it costs")
	assert_string_contains(marked.tooltip_for(StatusData.ENEMY, 2),
		"Bonus", "the enemy side pays out")
	assert_string_contains(marked.tooltip_for(StatusData.PLAYER, 2),
		"Loses a stack at the end of every game", "and it says how long it lasts")

func test_the_tooltip_says_what_a_burn_is_on_each_side() -> void:
	var burn: StatusData = Data.get_status(&"burn")
	var on_me: String = burn.tooltip_for(StatusData.PLAYER, 1)
	assert_string_contains(on_me, "Every game", "an obligation, not an offer")
	assert_string_contains(on_me, "or take 3 Damage", "with its price on the line")
	assert_false(on_me.contains("Burn 1/"), "no ceiling beside the count any more")
	assert_string_contains(on_me, "Loses a stack at the end of every game", "it lasts X games")
	assert_string_contains(burn.tooltip_for(StatusData.ENEMY, 1),
		"can be met instead by", "the enemy side is a way out")

func test_the_report_offers_the_way_out_as_a_row_of_its_own() -> void:
	# Two rows for one body: the goal, and the alternative to it. They are separate
	# because the run records them differently — see the test below.
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	ui._populate_play_panel()
	assert_eq(ui._instead_checks.size(), 1, "one way-out row, for the burned body")
	assert_eq(int(ui._instead_checks[0]["instance"]),
		int(GameLoop2.arrival()["instance"]), "bound to that body")
	assert_string_contains(String(ui._instead_checks[0]["check"].text),
		"or instead: beat the run while skipping or trashing 3 items/upgrades", "and it says what to do")

func test_clearing_a_goal_the_other_way_banks_no_record_of_the_beat() -> void:
	# The whole reason the two are separate lists: the enemy's condition was never
	# set, so nothing about it goes on the record it would have gone on.
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	var game: GameData = ui._chosen["game"]
	var enemy: GoalEnemyData = GameLoop2.arrival()["enemy"]
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	ui._populate_play_panel()
	# GameStats is a LIFETIME store that outlives the run, so the question is what
	# this report added rather than what the tally reads.
	var before: int = GameStats.enemy_beaten_count(game.id, enemy.id)
	Page.tick(ui._instead_checks[0]["check"], ui)
	ui.report(true)
	assert_eq(GameStats.enemy_beaten_count(game.id, enemy.id), before,
		"no 'beaten in <game>' — its goal was never met")

# --- Staff of Flame: armed in the pack, aimed on the board -----------------

func test_the_staff_arms_the_board_rather_than_firing_where_it_stands() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	ui.report(false)                       # a body walks onto the board
	var staff: ItemData = GameState.add_item(Data.get_item2(&"staff_of_flame"))
	ui.use_item(staff)
	assert_eq(ui._board.aiming_item, staff, "the board is holding it, waiting")
	assert_eq(staff.current_charge, staff.max_charge(),
		"and nothing has been spent by the press")

func test_putting_the_staff_away_costs_nothing() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	ui.report(false)
	var staff: ItemData = GameState.add_item(Data.get_item2(&"staff_of_flame"))
	ui.use_item(staff)
	ui._board.cancel_item_aim()
	assert_null(ui._board.aiming_item, "put away")
	assert_eq(staff.current_charge, staff.max_charge(), "with the bar still full")

func test_clicking_a_body_with_the_staff_armed_sets_it_alight() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	ui.report(false)
	var staff: ItemData = GameState.add_item(Data.get_item2(&"staff_of_flame"))
	ui.use_item(staff)
	var entry: Dictionary = GameLoop2.stack[0]
	var inst: int = int(entry["instance"])
	ui._board.click_enemy(inst, entry, int(entry.get("col", 1)))
	assert_eq(int((GameLoop2.entry_for(inst)["statuses"] as Dictionary).get(&"burn", 0)), 3,
		"the body the player pointed at is burning")
	assert_eq(staff.current_charge, 0, "and THAT is what spent the charge")
	assert_null(ui._board.aiming_item, "one press, one firing")

# --- one use at a time (Overworld2.put_away_pending_use) ---------------------

# Using a second item while the first still waits for its target puts the first
# back — an instant item used to fire over an armed Staff and leave it armed.
func test_a_second_item_puts_the_armed_staff_back() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	ui.report(false)
	var staff: ItemData = GameState.add_item(Data.get_item2(&"staff_of_flame"))
	var bag: ItemData = GameState.add_item(Data.get_item2(&"iv_bag"))
	ui.use_item(staff)
	assert_eq(ui._board.aiming_item, staff, "armed")
	var gold: int = GameState.gold
	ui.use_item(bag)
	assert_null(ui._board.aiming_item, "the staff is put back, not left armed")
	assert_eq(staff.current_charge, staff.max_charge(), "with nothing spent")
	assert_gt(GameState.gold, gold, "and the second item fired")

# A throw being aimed is put back the same way, and its use screen goes rather
# than coming back up over the board.
func test_a_second_use_puts_an_armed_throw_back_and_closes_its_screen() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	ui.report(false)
	var stub := Node.new()
	var calls: Array = []
	var script := GDScript.new()
	script.source_code = "extends Node\nfunc put_away() -> void:\n\tget_meta(\"calls\").append(\"put_away\")\nfunc throw_cancelled() -> void:\n\tget_meta(\"calls\").append(\"back\")\n"
	script.reload()
	stub.set_script(script)
	stub.set_meta("calls", calls)
	add_child_autofree(stub)
	var entry: Dictionary = {"type": "potion", "id": Data.all_potions()[0].id}
	if not ui.begin_loot_throw(stub, entry):
		pending("the board had no square to throw at")
		return
	assert_true(ui._board.is_aiming(), "the bottle is in hand")
	assert_true(ui.put_away_pending_use(), "nothing spent, so it can go back")
	assert_false(ui._board.is_aiming(), "and it has")
	assert_eq(calls, ["put_away"], "its screen is closed, not brought back")

# A pick a SPENT scroll is waiting on cannot be undone, so it is finished first.
func test_a_pick_a_spent_scroll_waits_on_is_finished_first() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	ui.report(false)
	var bodies: Array = GameLoop2.stack.map(func(e): return int(e["instance"]))
	assert_true(ui.begin_board_pick({"candidates": bodies, "count": 1, "exact": false,
		"verb": "stun"}, func(_c): pass), "a Scare Monster pick on the board")
	var bag: ItemData = GameState.add_item(Data.get_item2(&"iv_bag"))
	var gold: int = GameState.gold
	ui.use_item(bag)
	assert_eq(GameState.gold, gold, "the second use is refused")
	assert_not_null(ui.owned_pick(), "and the pick is still waiting")

func test_the_staff_will_not_arm_over_an_empty_board() -> void:
	# The one thing the pack cannot see from where its button is: whether there is
	# anything out there to point at.
	var ui = _booted()
	var staff: ItemData = GameState.add_item(Data.get_item2(&"staff_of_flame"))
	for entry in GameLoop2.stack.duplicate():
		GameLoop2.despawn(int(entry["instance"]))
	ui.use_item(staff)
	assert_null(ui._board.aiming_item, "nothing to aim at, so nothing is armed")
	assert_eq(staff.current_charge, staff.max_charge(), "and nothing spent")

func test_the_way_out_row_offers_no_notes_button() -> void:
	# A note is how you beat this enemy AT this game, and there is nothing to write
	# about a goal you didn't do. `_verify_row` grows the button only when it is
	# handed the enemy, so this row is built without one.
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	ui._populate_play_panel()
	var row: Node = ui._instead_checks[0]["check"].get_parent()
	var buttons: int = 0
	for child in row.get_children():
		if child is Button and not (child is CheckBox):
			buttons += 1
	assert_eq(buttons, 0, "no Notes button on the way out")

func test_an_enemys_statuses_draw_in_its_top_right_corner() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	Fixtures.shut_failure_tap()
	ui.report(false)                      # it walks onto the board carrying Marked
	ui._board.refresh()
	assert_eq(GameLoop2.stack.size(), 1)
	var inst: int = int(GameLoop2.stack[0]["instance"])
	var node: Control = ui._board._enemy_nodes.get(inst)
	assert_not_null(node, "the body has a node on the board")
	var badges: Control = node.get_meta("badges")
	# BY NAME, and it lives in the corner row, beside the ▸ mark.
	var strip: Control = badges.find_child(BattlefieldView.STATUS_STRIP_NAME, true, false)
	assert_not_null(strip, "a status strip was added")
	# The owner, 11 Nov 2026: an arrow, not a pip per status — the hover names them.
	assert_eq(strip.get_child_count(), 1, "one arrow for the one status")
	var marked: StatusData = Data.get_status(&"marked")
	assert_eq(String(strip.get_child(0).name),
		"StatusDown" if marked.kind == &"debuff" else "StatusUp", "pointing the way it leans")
	# The owner, 15 Nov 2026: Stun is the one status drawn by its own icon, beside
	# the arrows for the rest.
	GameLoop2.apply_status_to(inst, &"stun", 2)
	ui._board.refresh()
	node = ui._board._enemy_nodes.get(inst)
	badges = node.get_meta("badges")
	strip = badges.find_child(BattlefieldView.STATUS_STRIP_NAME, true, false)
	var names: Array = strip.get_children().map(func(c): return String(c.name))
	assert_true(names.has("StatusStun"), "Stun is drawn as itself")
	assert_eq(names.size(), 2, "and Marked is still an arrow beside it, not a pip: %s" % str(names))
	assert_string_contains(Page.text_of(strip.find_child("StatusStun", true, false)), "2",
		"Stun wears its stacks")
	var hover: Dictionary = ui._board.enemy_hover(GameLoop2.stack[0], GameLoop2.stack[0]["enemy"])
	assert_true(str(hover.get("pips", [])).contains(marked.display_name),
		"and the hover names the status")
	assert_gt(int(hover.get("art_size", 0)), int(HoverCard.ART), "with a bigger picture of the body")
	assert_false(Page.text_of(badges).contains("!"), "and no ! for an ability")
	# The owner, 28 Oct 2026: on the top right, so it cuts off less. Asserted on
	# the row's anchors rather than on pixels, because a Control's offsets are not
	# settled until it has been laid out and this test never renders a frame.
	var corner: Control = strip.get_parent()
	assert_eq(String(corner.name), "CornerMarks", "in the corner row")
	assert_eq(corner.anchor_top, 0.0, "anchored to the top edge")
	assert_eq(corner.anchor_right, 1.0, "and the right one")
	assert_lt(BattlefieldView.STATUS_PIP_ENEMY, 14, "a little smaller than it was")

# ---------------------------------------------------------------------------
# 5. The COMBAT side (§13.4)
#
# The half of the mechanic that moves a number instead of a goal. Four numbers,
# one aggregator, and one rule about who feels them — so these tests are mostly
# about the seams: that both holders read the same totals, that a hit on an enemy
# and a hit on the player go through the same arithmetic, and that a shield is a
# pool that gets spent rather than a reading of a stack count.
# ---------------------------------------------------------------------------

# A synthetic status with only a combat side, so the rules can be tested without
# the authored roster's goals coming along for the ride.
func _combat_status(id: StringName, combat: Dictionary,
		player_combat: Dictionary = {}) -> StatusData:
	var s: StatusData = _status(id)
	s.combat = combat
	s.player_combat = player_combat
	return s

# --- what the sheet authored ----------------------------------------------

func test_the_roster_authored_the_combat_sides_the_sheet_promises() -> void:
	assert_eq(Data.get_status(&"strength").combat_bonus(&"damage_dealt", 3), 3,
		"Strength: +X damage dealt")
	assert_eq(Data.get_status(&"speed").combat_bonus(&"tile_move", 2), 2,
		"Speed: +X tiles per turn")
	assert_eq(Data.get_status(&"dexterity").combat_bonus(&"shield", 4), 4,
		"Dexterity: +X shields")
	assert_eq(Data.get_status(&"marked").combat_mult(&"damage_taken"), 2.0,
		"Marked: double damage taken")
	assert_true(Data.get_status(&"marked").pierces_shields(), "and through shields")

func test_each_holder_reads_its_own_combat_cell() -> void:
	# `Player Combat Effect` replaced EnemyOnly: each holder's side is written out
	# on its own, like the goal sides, so a buff can do the PLAYER's version of
	# its job rather than nothing.
	for id in [&"speed", &"burn", &"bleed", &"stun"]:
		var sd: StatusData = Data.get_status(id)
		assert_true(sd.combat_applies(StatusData.ENEMY), "%s acts on an enemy" % id)
		assert_false(sd.combat_applies(StatusData.PLAYER), "%s does not on the player" % id)
	var strength: StatusData = Data.get_status(&"strength")
	assert_eq(strength.combat_bonus(&"stun_dealt", 3, StatusData.PLAYER), 3,
		"Strength on you: +X Stun dealt")
	assert_eq(strength.combat_bonus(&"damage_dealt", 3, StatusData.PLAYER), 0,
		"and not the enemy's +X damage — the player never swings")
	assert_eq(strength.combat_bonus(&"stun_dealt", 3), 0, "nor the other way round")
	var dex: StatusData = Data.get_status(&"dexterity")
	assert_eq(dex.combat_bonus(&"shields_gained", 2, StatusData.PLAYER), 2,
		"Dexterity on you: +X to each Shield gain")
	assert_eq(dex.combat_bonus(&"shield", 2, StatusData.PLAYER), 0,
		"and no Shield handed out when it lands")
	var marked: StatusData = Data.get_status(&"marked")
	assert_true(marked.combat_applies(StatusData.ENEMY))
	assert_eq(marked.combat_mult(&"damage_taken", StatusData.PLAYER), 2.0,
		"Marked is felt both ways")
	assert_true(marked.pierces_shields(StatusData.PLAYER))

# --- Strength and Dexterity on the PLAYER (§13.4) ----------------------------

func test_strength_on_you_adds_to_every_stun_you_cause() -> void:
	var inst: int = Fixtures.body(Vector2i(2, 1))
	GameState.apply_status(&"strength", 2)
	assert_eq(GameState.stun_dealt_bonus(), 2)
	GameLoop2.stun(inst)                 # a weapon's, a scroll's, a bomb's
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), 3, "1 + 2")

func test_strength_does_not_add_to_the_goal_hits_stun() -> void:
	# The player aimed a goal, not this; +X on it would be +X every game on every
	# body still standing.
	var inst: int = Fixtures.body(Vector2i(2, 1))
	GameState.apply_status(&"strength", 2)
	GameLoop2._stun_survivor(inst)
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), GameLoop2.GOAL_HIT_STUN)

func test_strength_adds_to_an_items_stun_and_to_nothing_else() -> void:
	var inst: int = Fixtures.body(Vector2i(2, 1))
	GameState.apply_status(&"strength", 2)
	# The Necronomicon's clause.
	EffectSystem.apply({"type": "apply_status", "status": "stun", "value": 1,
		"target": "all"}, {})
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), 3, "1 + 2")
	EffectSystem.apply({"type": "apply_status", "status": "burn", "value": 1,
		"target": "all"}, {})
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"burn"), 1,
		"Strength is Stun's, not every status's")

func test_strength_on_an_enemy_does_not_reach_the_players_stun() -> void:
	var inst: int = Fixtures.body(Vector2i(2, 1))
	GameLoop2.apply_status_to(inst, &"strength", 3)
	GameLoop2.stun(inst)
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), 1)

func test_dexterity_on_you_adds_to_every_shield_gain_from_loot() -> void:
	GameState.apply_status(&"dexterity", 2)
	GameState.shields = 0
	GameState.bonus_shields = 0
	assert_eq(GameState.grant_run_stat("shields", 1), 3, "it says what landed")
	assert_eq(GameState.shields, 3, "a Temporary Shield: 1 + 2")
	GameState.grant_run_stat("bonus_shields", 1)
	assert_eq(GameState.bonus_shields, 3, "a Shield that stays: 1 + 2")
	GameState.grant_run_stat("block", 1)
	assert_eq(GameState.shields, 6, "the old `block` spelling is the same pool")
	GameState.grant_run_stat("shields", -1)
	assert_eq(GameState.shields, 5, "a loss is not a gain")
	var bombs: int = GameState.bombs
	GameState.grant_run_stat("bombs", 1)
	assert_eq(GameState.bombs, bombs + 1, "nor is a Bomb a Shield")

func test_dexterity_does_not_add_to_the_grant_for_selecting_a_game() -> void:
	GameState.apply_status(&"dexterity", 2)
	GameState.shields = 0
	var n: int = GameLoop2.grant_selection_shields(null)
	assert_eq(GameState.shields, n, "the selection grant is not loot")

func test_a_strength_potion_borrows_the_stun_too() -> void:
	# A timed stack is a stack (potions-design §5.4): the combat side reads the
	# same effective statuses the goal side does.
	var inst: int = Fixtures.body(Vector2i(2, 1))
	GameState.apply_status(&"strength", 1, 1)
	GameLoop2.stun(inst)
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), 2)

func test_a_multiplier_is_flat_while_a_bonus_scales() -> void:
	# A doubling that compounded per stack would turn a 1-damage board into a
	# 16-damage one off a status the player never chose to stack.
	var marked: StatusData = Data.get_status(&"marked")
	for stacks in [1, 3, 7]:
		assert_eq(marked.combat_mult(&"damage_taken"), 2.0,
			"still x2 at %d stacks" % stacks)
	var strength: StatusData = Data.get_status(&"strength")
	assert_eq(strength.combat_bonus(&"damage_dealt", 1), 1)
	assert_eq(strength.combat_bonus(&"damage_dealt", 4), 4, "the bonus does scale")

# --- the aggregator -------------------------------------------------------

func test_bonuses_sum_multipliers_multiply_and_flags_or() -> void:
	# Two synthetic statuses, so this asserts the ARITHMETIC rather than whatever
	# the roster happens to author today. They are put in and taken back out of the
	# catalog around the one call, because combat_totals resolves ids through Data.
	Data._statuses[&"synth_a"] = _combat_status(
		&"synth_a", {"damage_dealt": "X", "damage_taken_mult": 2.0})
	Data._statuses[&"synth_b"] = _combat_status(
		&"synth_b", {"damage_dealt": "X", "damage_taken_mult": 3.0, "pierce_shields": true})
	var totals: Dictionary = StatusData.combat_totals(
		{&"synth_a": 2, &"synth_b": 3}, StatusData.ENEMY)
	Data._statuses.erase(&"synth_a")
	Data._statuses.erase(&"synth_b")
	assert_eq(int(totals["damage_dealt"]), 5, "2 + 3")
	assert_eq(float(totals["damage_taken_mult"]), 6.0, "2 x 3")
	assert_true(bool(totals["pierce_shields"]), "one piercer is enough")

func test_a_status_the_catalog_lost_contributes_nothing_to_the_totals() -> void:
	# The same rule the goal side keeps: an id nothing can describe is skipped
	# rather than being read as a zero-stack anything.
	var totals: Dictionary = StatusData.combat_totals({&"no_such_status": 4},
		StatusData.ENEMY)
	assert_eq(int(totals["damage_dealt"]), 0)
	assert_eq(float(totals["damage_taken_mult"]), 1.0)

func test_an_empty_holder_totals_to_no_change() -> void:
	var totals: Dictionary = StatusData.combat_totals({}, StatusData.ENEMY)
	assert_eq(int(totals["damage_dealt"]), 0)
	assert_eq(float(totals["damage_taken_mult"]), 1.0, "a multiplier of one, not zero")
	assert_false(bool(totals["pierce_shields"]))

func test_the_bonus_lands_before_the_multiplier() -> void:
	assert_eq(StatusData.apply_damage_mods(1, 1, 2.0), 4, "(1 + 1) x 2")
	assert_eq(StatusData.apply_damage_mods(3, 0, 1.0), 3, "no mods, no change")
	assert_eq(StatusData.apply_damage_mods(1, -5, 2.0), 0, "and never below zero")

# --- Strength: what a hit lands for ---------------------------------------

func test_strength_raises_what_an_enemy_hits_for() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	var base: int = int(GameLoop2.arrival()["enemy"].damage)
	assert_eq(GameLoop2.enemy_damage(GameLoop2.arrival()), base, "unbuffed, it is the stat")
	GameLoop2.apply_enemy_status(&"strength", 2, "current")
	assert_eq(GameLoop2.enemy_damage(GameLoop2.arrival()), base + 2, "+1 per stack")

func test_a_strength_stack_is_felt_on_the_players_health() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	Fixtures.shut_failure_tap()
	ui.report(false)                       # it walks onto the board and starts closing
	GameState.shields = 0                  # no tries left, so every point lands on Health
	GameLoop2.apply_enemy_status(&"strength", 3, "all")
	# Walk it into the front column so it actually swings this game — and DISARM it
	# while doing so. Since §7.6 an ability can spend a body's whole turn on
	# something other than you (a Ritual, a Defensive Stance, a spawner), and a body
	# that legitimately did something else reads here as Strength not having landed.
	for entry in GameLoop2.stack:
		entry["col"] = 1
		entry["abilities"] = []
	var before: int = GameState.hp
	# EVERY body that will swing, not just the first: the report may have walked an
	# escort on beside the goal-enemy (§7.5), and they are all standing in the front
	# column now.
	var enemy_dmg: int = 0
	for entry in GameLoop2.stack:
		enemy_dmg += GameLoop2.enemy_damage(entry)
	# One turn, bought outright: what a report hands the board is the Amulet's
	# ladder (§7.4) and a random graph puts this run anywhere on it.
	GameLoop2.attempt_turn()
	assert_eq(before - GameState.hp, enemy_dmg,
		"the swing landed for the buffed number")

func test_the_damage_badge_quotes_the_buffed_number() -> void:
	# A badge reading the base stat would be telling the player the board is safer
	# than it is.
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	GameLoop2.apply_enemy_status(&"strength", 2, "all")
	assert_true(ui._board._damage_badge_text(entry, 1).contains(
		str(GameLoop2.enemy_damage(entry))), "the badge says what it will hit for")

# --- Dexterity: a shield is a pool, spent once ----------------------------

func test_dexterity_grants_shield_points_when_it_lands() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	assert_eq(GameLoop2.enemy_shield(GameLoop2.arrival()), 0)
	GameLoop2.apply_enemy_status(&"dexterity", 2, "current")
	assert_eq(GameLoop2.enemy_shield(GameLoop2.arrival()), 2, "one point per stack")

func test_a_shield_absorbs_a_hit_instead_of_the_body_taking_it() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	var inst: int = int(GameLoop2.arrival()["instance"])
	GameLoop2.apply_enemy_status(&"dexterity", 2, "current")
	var health: int = int(GameLoop2.arrival()["health"])
	GameLoop2.beat_game(true)              # goal met — one point of damage
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_false(entry.is_empty(), "it survived: the shield ate the hit")
	assert_eq(GameLoop2.enemy_shield(entry), 1, "and spent one point doing it")
	assert_eq(int(entry["health"]), health, "Health is untouched")

func test_a_spent_shield_does_not_come_back_with_the_stacks() -> void:
	# The shield is what Dexterity GAVE the body, not a reading of how much
	# Dexterity it has — so soaking a hit costs a point that stays gone.
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	_disarm_board()        # a Defensive Stance would add a shield of its own
	var inst: int = int(GameLoop2.arrival()["instance"])
	GameLoop2.apply_enemy_status(&"dexterity", 2, "current")
	GameLoop2.beat_game(true)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(GameLoop2.enemy_statuses(entry)[0]["stacks"], 2, "both stacks still on it")
	assert_eq(GameLoop2.enemy_shield(entry), 1, "but only one shield left")

func test_a_second_application_tops_the_shield_up() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	GameLoop2.apply_enemy_status(&"dexterity", 1, "current")
	GameLoop2.apply_enemy_status(&"dexterity", 2, "current")
	assert_eq(GameLoop2.enemy_shield(GameLoop2.arrival()), 3,
		"the difference between the old X and the new one")

func test_a_shielded_body_dies_once_the_shield_is_gone() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	# ARRANGED, not hoped for: the offering rolls a random enemy, and one that
	# spends its turn on an ability (a Revola's Defensive Stance shields itself
	# again) or carries more than one Health survives the hit this test is about.
	# It failed one full-suite run in a few that way (docs/test-flakes.md).
	_disarm_board()
	var inst: int = int(GameLoop2.arrival()["instance"])
	GameLoop2.entry_for(inst)["health"] = 1
	GameLoop2.apply_enemy_status(&"dexterity", 1, "current")
	GameLoop2.beat_game(true)              # shield 1 -> 0
	assert_false(GameLoop2.entry_for(inst).is_empty(), "still standing")
	assert_true(GameLoop2.fulfill(inst), "the next hit is fulfilled")
	assert_true(GameLoop2.entry_for(inst).is_empty(), "and this one killed it")

func test_a_shield_survives_a_save() -> void:
	# Recomputing it from the stacks on load would hand back the point the body
	# already spent, which is why it is saved beside Health.
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	GameLoop2.apply_enemy_status(&"dexterity", 3, "current")
	GameLoop2.beat_game(true)
	var inst: int = int(GameLoop2.stack[0]["instance"])
	var left: int = GameLoop2.enemy_shield(GameLoop2.entry_for(inst))
	var blob: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	GameLoop2.restore(blob)
	assert_eq(GameLoop2.enemy_shield(GameLoop2.stack[0]), left, "the pool came back as it was")

# --- Marked: double damage, straight through shields ----------------------

func test_marked_doubles_the_damage_an_enemy_takes() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	_disarm_board()
	var inst: int = int(GameLoop2.arrival()["instance"])
	# Alien Baby makes a body take two goals to put down; Marked puts it down in
	# one, which is the whole point of the status.
	GameLoop2.arrival()["health"] = 2
	GameLoop2.apply_enemy_status(&"marked", 1, "current")
	GameLoop2.beat_game(true)
	assert_true(GameLoop2.entry_for(inst).is_empty(), "one goal was worth two damage")

func test_marked_ignores_a_shield_rather_than_spending_it() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	_disarm_board()
	var inst: int = int(GameLoop2.arrival()["instance"])
	# Two Health, as above, so the one goal has to land as two damage — and a boss
	# the offering stood (one run in seven) has no more than an ordinary body.
	GameLoop2.arrival()["health"] = 2
	GameLoop2.apply_enemy_status(&"dexterity", 5, "current")
	GameLoop2.apply_enemy_status(&"marked", 1, "current")
	GameLoop2.beat_game(true)
	assert_true(GameLoop2.entry_for(inst).is_empty(),
		"five shields stopped none of it")

func test_marked_on_the_player_doubles_what_lands_and_skips_the_tries() -> void:
	# Marked's Player Combat cell is its enemy one, written out: a debuff felt by
	# whoever is carrying it, Shields included.
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	Fixtures.shut_failure_tap()
	ui.report(false)
	for entry in GameLoop2.stack:
		entry["col"] = 1
	GameState.shields = 10                 # plenty of tries to absorb it, in theory
	GameState.apply_status(&"marked", 1)
	# Topped up first: Marked doubles the swing AND bills its own demand at the end
	# of the same game, and a player who runs out of Health part-way through that
	# would have the sum cut short at 0 — which reads exactly like the doubling
	# having failed to land. The starting characters have single-digit Health, so
	# this needs a bigger pool than a top-up would give it.
	GameState.max_hp = 40
	GameState.hp = 40
	# An ability can spend a body's whole turn on something other than you (§7.6)
	# and the offering rolls a RANDOM enemy, so "two turns is two swings" was only
	# usually true. This test is about MARKED.
	_disarm_board()
	var swing: int = GameLoop2.enemy_damage(GameLoop2.stack[0])
	# Two turns of the board, bought outright: reporting a game hands out only the
	# Amulet's extra turns (§7.4) and this run's distance is whatever the random
	# graph made it, so the count would otherwise be a coin toss.
	var turns: int = 2
	var before: int = GameState.hp
	var res: Dictionary = _turns_then_report(turns)
	# The SWINGS, read off the attack log rather than off the Health delta. Marked's
	# player side is also a demand now (§13), and an unanswered one bills at the end
	# of the same game — so the delta is the swings plus that bill, and measuring
	# the pair as one number would make this test quietly about both. Answering the
	# demand instead is no good either: a completed side sheds a stack, and the
	# stack shed here is the very Marked whose doubling is the thing being measured.
	var landed: int = 0
	for hit in res["attacks"]:
		landed += int(hit.get("damage", 0))
	assert_eq(landed, swing * 2 * turns, "every swing landed doubled")
	var billed: int = 0
	for penalty in res["status_penalties"]:
		billed += int(penalty.get("damage", 0))
	assert_eq(before - GameState.hp, landed + billed, "and all of it on Health")
	# `blocked` rather than the shield count: shields are the tries at ONE game and
	# expire when it resolves (§3), so reading them afterwards would say 0 whether
	# they were spent or merely lost.
	assert_eq(int(res["blocked"]), 0, "the tries absorbed nothing")

func test_an_unmarked_player_still_blocks_with_shields_first() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	ui.report(false)
	for entry in GameLoop2.stack:
		entry["col"] = 1
	_disarm_board()
	GameState.shields = 10
	GameState.bonus_shields = 0
	var before: int = GameState.hp
	var res: Dictionary = GameLoop2.attempt_turn()
	assert_eq(GameState.hp, before, "the shields took it, as they always have")
	assert_gt(int(res["blocked"]), 0, "and were spent doing so")

# One turn of the board per `turns`, then the report — the shape a test needs
# when it is about what SWINGS rather than about what the road charges: the
# report's own turn count is the Amulet ladder (§7.4) and a headless run's
# distance is whatever the random graph made it.
func _turns_then_report(turns: int) -> Dictionary:
	var out: Dictionary = {"attacks": [], "status_penalties": [], "blocked": 0}
	for _i in range(turns):
		var t: Dictionary = GameLoop2.attempt_turn()
		(out["attacks"] as Array).append_array(t.get("attacks", []))
		out["blocked"] = int(out["blocked"]) + int(t.get("blocked", 0))
	var res: Dictionary = GameLoop2.beat_game(false)
	(out["attacks"] as Array).append_array(res.get("attacks", []))
	(out["status_penalties"] as Array).append_array(res.get("status_penalties", []))
	out["blocked"] = int(out["blocked"]) + int(res.get("blocked", 0))
	return out

# --- Speed: extra tiles per turn ------------------------------------------

func test_speed_closes_extra_columns_per_turn() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	_disarm_board()
	ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	entry["col"] = GameLoop2.grid_cols()
	var start: int = int(entry["col"])
	GameLoop2.apply_status_to(int(entry["instance"]), &"speed", 1)
	GameLoop2._advance_stack()
	assert_eq(int(entry["col"]), start - 2, "one step of its own, plus one from Speed")

func test_speed_stops_at_the_front_column_rather_than_overshooting() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	_disarm_board()
	ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	entry["col"] = 2
	GameLoop2.apply_status_to(int(entry["instance"]), &"speed", 5)
	GameLoop2._advance_stack()
	assert_eq(int(entry["col"]), 1, "melee is as far as anything walks")

func test_a_stunned_body_does_not_move_however_fast_it_is() -> void:
	var ui = _booted()
	Page.pick_enemies(ui, 0)
	_disarm_board()
	ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	entry["col"] = GameLoop2.grid_cols()
	GameLoop2.apply_status_to(int(entry["instance"]), &"stun", 1)
	var start: int = int(entry["col"])
	GameLoop2.apply_status_to(int(entry["instance"]), &"speed", 3)
	GameLoop2._advance_stack()
	assert_eq(int(entry["col"]), start, "a stun beats Speed")

# --- the tooltip ----------------------------------------------------------

func test_the_tooltip_carries_the_combat_line_at_the_live_stack() -> void:
	var tip: String = Data.get_status(&"strength").tooltip_for(StatusData.ENEMY, 3)
	assert_true(tip.contains("+3 damage"), "the number in force, not the sheet's X")

func test_the_tooltip_says_when_a_buff_is_enemies_only() -> void:
	# Otherwise a player holding Speed has a pip that looks like it does
	# something and a tooltip that never mentions it doesn't.
	var tip: String = Data.get_status(&"speed").tooltip_for(StatusData.PLAYER, 2)
	assert_true(tip.contains("Only affects enemies."))

func test_the_players_tooltip_quotes_the_players_combat_side() -> void:
	var strength: String = Data.get_status(&"strength").tooltip_for(StatusData.PLAYER, 2)
	assert_string_contains(strength, "every Stun you deal lands +2 more")
	assert_false(strength.contains("damage"), "not the enemy's swing")
	var dex: String = Data.get_status(&"dexterity").tooltip_for(StatusData.PLAYER, 3)
	assert_string_contains(dex, "+3 to every Shield gain from loot")

# --- a goal's ADD-ONS, as rows rather than as a sentence (§13) ---------------
#
# The goal line used to run every clause together in one colour, which says
# nothing about which half of it makes the goal harder. The parts are available
# as rows now, each carrying the one bit the screens colour on.

func test_the_addons_split_the_goal_line_into_its_parts() -> void:
	_register_player_clause()
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	GameState.apply_status(CLAUSE_ID, 2)
	var addons: Array = GameLoop2.goal_addons_for(GameLoop2.arrival())
	assert_eq(addons.size(), 2, "the player's clause and the way out")
	assert_eq(String(addons[0]["kind"]), "clause", "clauses first")
	assert_eq(String(addons[1]["kind"]), "instead",
		"and the way out last — it replaces the goal AND its clauses")

func test_a_required_addon_is_red_and_an_offered_one_is_green() -> void:
	# The whole point of the split: a clause is a condition ADDED to the goal, an
	# `instead` or a `bonus` is something OFFERED.
	_register_player_clause()
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	GameState.apply_status(CLAUSE_ID, 2)
	var kinds: Dictionary = {}
	for addon in GameLoop2.goal_addons_for(GameLoop2.arrival()):
		kinds[String(addon["kind"])] = bool(addon["required"])
	assert_true(bool(kinds.get("clause", false)), "a clause is required of you")
	assert_false(bool(kinds.get("instead", true)), "a way out is offered")
	assert_false(bool(kinds.get("bonus", true)), "and so is a bonus")
	assert_eq(UITheme.addon_color(true), UITheme.DANGER, "required reads as a threat")
	assert_eq(UITheme.addon_color(false), UITheme.SUCCESS, "offered reads as a gift")

func test_the_goal_sentence_is_still_written_from_the_same_parts() -> void:
	# The sentence form is `goal_addons_for` joined up, so a screen drawing rows
	# and a screen drawing the line cannot word the same add-on differently — and
	# the bonus stays off the sentence, because it is not part of what is asked.
	_register_player_clause()
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	GameState.apply_status(CLAUSE_ID, 2)
	var entry: Dictionary = GameLoop2.arrival()
	assert_eq(GameLoop2.goal_text_for(entry),
		"Beat it and you must get 2 achievements"
		+ " or instead beat the run while skipping or trashing 3 items/upgrades")
	for addon in GameLoop2.goal_addons_for(entry):
		if String(addon["kind"]) == "bonus":
			assert_false(GameLoop2.goal_text_for(entry).contains(String(addon["text"])),
				"a bonus is optional, so it is not in the sentence of what is asked")

func test_an_addon_row_leads_with_its_status_symbol() -> void:
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.apply_enemy_status(&"burn", 1, "current")
	var addons: Array = GameLoop2.goal_addons_for(GameLoop2.arrival())
	assert_eq(addons.size(), 1)
	var row: Control = UITheme.addon_row(addons[0])
	add_child_autofree(row)
	var art: Array = row.find_children("*", "TextureRect", true, false)
	var burn: StatusData = Data.get_status(&"burn")
	if burn != null and burn.image != null:
		assert_gt(art.size(), 0, "the status's own symbol leads the row")
	var text: String = ""
	for node in row.find_children("*", "Label", true, false):
		text += (node as Label).text
	assert_string_contains(text, "or instead",
		"and the joiner says how the row hangs off the goal")

# ---------------------------------------------------------------------------
# Bleed and Stun — the two statuses whose clock is the BOARD (§13.2)
# ---------------------------------------------------------------------------
#
# Every status before these two depleted by having a SIDE completed, if it
# depleted at all. Bleed and Stun deplete by the board doing something — a swing,
# a turn — which is what the `On Trigger` and `Each Turn` values of the Decrease
# column mean, and what `StatusData.wear` carries.
#
# ON THE PLAYER BOTH MEAN PER GAME, because the player neither swings nor takes
# turns. That is one column carrying a rule for each end of the board, and it is
# the thing most worth pinning down here: the two ends measure time differently,
# and a status that "lasts three" has to mean three of whatever the holder counts.

func test_bleed_loaded_with_both_sides_and_a_combat_side() -> void:
	var sd: StatusData = Data.get_status(&"bleed")
	assert_not_null(sd, "bleed is in the catalog")
	if sd == null:
		return
	assert_true(sd.is_debuff(), "bleed is a debuff")
	assert_true(sd.is_demand(StatusData.PLAYER), "it bills the player for a missed row")
	assert_true(sd.is_bonus(StatusData.ENEMY), "it pays out on a body rather than taxing one")
	assert_true(sd.has_combat(), "and does something on the board")

# STUN HAS NO IN-GAME EFFECT (§13.2) — no goal side on either end. It is a board
# status and nothing else: the body skips its turn.
func test_stun_is_a_board_status_and_nothing_else() -> void:
	var sd: StatusData = Data.get_status(&"stun")
	assert_not_null(sd, "stun is in the catalog")
	if sd == null:
		return
	assert_false(sd.has_side(StatusData.PLAYER), "nothing on the player's checklist")
	assert_false(sd.has_side(StatusData.ENEMY), "and nothing hung off a body")
	assert_true(sd.skips_turn(), "the lost turn is the whole of it")

func test_the_new_decrease_modes_read_off_the_column() -> void:
	var bleed: StatusData = Data.get_status(&"bleed")
	assert_eq(bleed.decrease, "On Trigger")
	assert_true(bleed.wears_on_attack(), "a stack goes when the body swings")
	assert_false(bleed.wears_per_turn())
	var stun: StatusData = Data.get_status(&"stun")
	assert_eq(stun.decrease, "Each Turn")
	assert_true(stun.wears_per_turn())
	assert_false(stun.wears_on_attack())
	# And BOTH are per-game at the player's end, which is the whole point of the
	# column carrying one word for two clocks.
	assert_true(bleed.wears_per_game() and stun.wears_per_game())

func test_neither_new_status_sheds_by_completing_a_side() -> void:
	# The older mode and the new ones are alternatives, not a stack: a cell that
	# asked for both would be two clocks on one status.
	for id in [&"bleed", &"stun"]:
		var sd: StatusData = Data.get_status(id)
		assert_false(sd.decays(StatusData.PLAYER), "%s: not On Completion" % id)
		assert_false(sd.decays(StatusData.ENEMY), "%s: not On Completion" % id)

# --- Bleed's recoil ---------------------------------------------------------

func test_bleed_is_rolled_once_per_stack_rather_than_once_for_x() -> void:
	var bleed: StatusData = Data.get_status(&"bleed")
	# The owner, 6 Dec 2026: "let's have it not kill, but stun 1".
	assert_eq(bleed.recoil_stun(), 1, "one Stun per roll, flat")
	assert_eq(bleed.recoil_damage(), 0, "and no damage: Bleed does not kill")
	assert_eq(bleed.recoil_chance(), 50)
	assert_eq(bleed.recoil_rolls(3), 3,
		"three stacks is three coin flips for 1, not one flip for 3")
	assert_eq(bleed.recoil_rolls(0), 0)

func test_a_status_with_no_recoil_rolls_nothing() -> void:
	var burn: StatusData = Data.get_status(&"burn")
	assert_eq(burn.recoil_damage(), 0)
	assert_eq(burn.recoil_rolls(5), 0, "no rolls at any stack count")

func test_a_bleeding_body_stuns_itself_when_it_swings_and_never_dies_of_it() -> void:
	# Thirty rolls at even odds: the chance none bites is 2^-30.
	var enemy: GoalEnemyData = _enemy()
	enemy.health = 1
	var inst: int = Fixtures.choose_solo(enemy)
	GameLoop2.apply_status_to(inst, &"bleed", 30)
	# Walk it to the front line so the turn below is a swing rather than a step.
	var entry: Dictionary = GameLoop2.entry_for(inst)
	entry["col"] = 1
	var hp: int = GameState.hp
	GameLoop2.attempt_turn()
	assert_lt(GameState.hp, hp, "it swung first")
	assert_false(GameLoop2.entry_for(inst).is_empty(), "a 1-Health body is still standing")
	assert_eq(int(entry.get("health", 0)), 1, "untouched: Bleed does no damage")
	var stun: int = GameLoop2.entry_status_stacks(entry, &"stun")
	assert_gt(stun, 0, "it stunned itself")
	assert_lte(stun, 30, "a Stun per roll that bit, no more")
	hp = GameState.hp
	GameLoop2.attempt_turn()
	assert_eq(GameState.hp, hp, "and lost its next turn to it")
	assert_eq(GameLoop2.entry_status_stacks(entry, &"stun"), stun - 1,
		"the turn it lost wore one stack off")

func test_a_stun_laid_after_a_body_acted_costs_its_next_turn() -> void:
	# A web walked into on the body's own turn: the stun used to be worn off by
	# that same turn, which the body had already taken, and cost it nothing.
	GameLoop2.apply_tile(Vector2i(2, 0), &"web")
	var inst: int = Fixtures.body(Vector2i(3, 0))
	var entry: Dictionary = GameLoop2.entry_for(inst)
	GameLoop2.attempt_turn()
	assert_eq(Fixtures.col_of(inst), 2, "it stepped into the web")
	assert_eq(GameLoop2.entry_status_stacks(entry, &"stun"), 1, "and kept the Stun")
	GameLoop2.attempt_turn()
	assert_eq(Fixtures.col_of(inst), 2, "which cost it this turn")
	assert_eq(GameLoop2.entry_status_stacks(entry, &"stun"), 0, "and was worn by it")
	GameLoop2.attempt_turn()
	assert_eq(Fixtures.col_of(inst), 1, "then it walks on")

func test_a_turn_measured_status_that_does_not_stun_still_wears_every_turn() -> void:
	# Poison wears per turn as well; only a STUN waits for the turn it costs.
	var inst: int = Fixtures.body(Vector2i(3, 1))
	var entry: Dictionary = GameLoop2.entry_for(inst)
	GameLoop2.apply_status_to(inst, &"poison", 3)
	var before: int = GameLoop2.entry_status_stacks(entry, &"poison")
	GameLoop2.attempt_turn()
	assert_eq(GameLoop2.entry_status_stacks(entry, &"poison"), before - 1)

func test_swinging_wears_a_bleed_stack_whether_or_not_the_roll_bit() -> void:
	var enemy: GoalEnemyData = _enemy()
	enemy.health = 20
	var inst: int = Fixtures.choose_solo(enemy)
	GameLoop2.apply_status_to(inst, &"bleed", 3)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	entry["col"] = 1
	GameLoop2.attempt_turn()
	assert_eq(GameLoop2.entry_status_stacks(entry, &"bleed"), 2,
		"swinging is the trigger — a Bleed that only wore off on a hit would last "
		+ "twice as long as its card reads")

func test_a_body_that_does_not_swing_keeps_its_bleed() -> void:
	var enemy: GoalEnemyData = _enemy()
	enemy.health = 20
	var inst: int = Fixtures.choose_solo(enemy)
	GameLoop2.apply_status_to(inst, &"bleed", 3)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	# Parked out of reach: it steps this turn rather than striking.
	entry["col"] = GameLoop2.grid_cols()
	GameLoop2.attempt_turn()
	assert_eq(GameLoop2.entry_status_stacks(entry, &"bleed"), 3,
		"a turn spent walking is not a trigger")

# --- the player's end of both clocks ---------------------------------------

func test_a_players_bleed_wears_off_a_stack_per_game() -> void:
	GameState.apply_status(&"bleed", 3)
	assert_eq(GameState.status_stacks(&"bleed"), 3)
	Fixtures.choose_solo(_enemy())
	GameLoop2.beat_game()
	assert_eq(GameState.status_stacks(&"bleed"), 2,
		"the game is the unit the player counts in")

func test_a_players_stun_wears_off_even_on_a_game_they_lost() -> void:
	# Unconditional where a `clause` is not: a duration sheds by ELAPSING, and a
	# game you failed still happened.
	GameState.apply_status(&"stun", 2)
	Fixtures.choose_solo(_enemy())
	# Resolved with NOTHING fulfilled, which is what a game you did not beat is:
	# no goal met, so `_tick_player_clauses` sheds nothing, and the duration sheds
	# anyway.
	var res: Dictionary = GameLoop2.beat_game(false, [])
	assert_eq(res.get("statuses_ticked", []), [],
		"no goal was completed, so nothing ticked the old way")
	assert_eq(GameState.status_stacks(&"stun"), 1,
		"a missed game is still a game")

func test_a_status_with_no_wear_survives_the_game() -> void:
	GameState.apply_status(&"strength", 2)
	Fixtures.choose_solo(_enemy())
	GameLoop2.beat_game()
	assert_eq(GameState.status_stacks(&"strength"), 2,
		"Strength's Decrease is N/A — nothing wears it away")

# --- what the two say in words ---------------------------------------------

func test_the_combat_line_says_the_rolls_rather_than_an_average() -> void:
	var line: String = Data.get_status(&"bleed").combat_line(3)
	assert_string_contains(line, "rolled 3 times")
	assert_string_contains(line, "50%")
	assert_string_contains(line, "Stunned 1")
	assert_false(Data.get_status(&"bleed").combat_line(1).contains("rolled"),
		"one roll is just the chance (the owner, 20 Dec 2026: no \"1 chance of\")")
	assert_false(line.contains("damage"), "Bleed no longer deals any")

func test_stuns_combat_line_says_it_loses_its_turn() -> void:
	assert_string_contains(Data.get_status(&"stun").combat_line(1), "loses its turn")

# --- Poison (the owner, 22 Nov 2026) ------------------------------------------
#
# On you: defeat an enemy using a status effect, or take damage equal to the
# stacks; a stack goes each game. On an enemy: a row the player may tick ANY TIME
# ("tick when you defeat an enemy using a status effect: it deals X less damage"),
# which switches its weakening on for that body, down to 0; a stack goes each turn.

func test_poison_on_you_bills_its_stacks_and_wears_per_game() -> void:
	GameState.apply_status(&"poison", 3)
	GameState.shields = 0
	var before: int = GameState.hp
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(true)
	assert_eq(before - GameState.hp, 3, "damage equal to the stacks")
	assert_eq(GameState.status_stacks(&"poison"), 2, "and one stack gone with the game")

func test_answering_poison_costs_nothing() -> void:
	GameState.apply_status(&"poison", 2)
	var before: int = GameState.hp
	Fixtures.choose_solo(_enemy("Beat it"))
	GameLoop2.beat_game(true, [], {"status_goals": [&"poison"]})
	assert_eq(GameState.hp, before, "met, so no bill")

func test_poison_on_an_enemy_weakens_it_only_once_ticked() -> void:
	var e: GoalEnemyData = _enemy("Beat it")
	e.damage = 3
	var inst: int = Fixtures.choose_solo(e)
	GameLoop2.apply_enemy_status(&"poison", 2, "current")
	var entry: Dictionary = GameLoop2.entry_for(inst)
	var base: int = GameLoop2.enemy_damage(entry)
	assert_eq(GameLoop2.trigger_objectives_for(entry).size(), 1, "a row to tick")
	assert_true(GameLoop2.set_triggered(inst, &"poison", true), "ticked, the body still standing")
	assert_eq(GameLoop2.enemy_damage(GameLoop2.entry_for(inst)), base - 2, "it deals 2 less")
	GameLoop2.set_triggered(inst, &"poison", false)
	assert_eq(GameLoop2.enemy_damage(GameLoop2.entry_for(inst)), base, "untick, and it is back")

func test_poison_can_take_an_attack_to_zero() -> void:
	var e: GoalEnemyData = _enemy("Beat it")
	e.damage = 1
	var inst: int = Fixtures.choose_solo(e)
	GameLoop2.apply_enemy_status(&"poison", 5, "current")
	GameLoop2.set_triggered(inst, &"poison", true)
	assert_eq(GameLoop2.enemy_damage(GameLoop2.entry_for(inst)), 0, "down to 0, never below")

func test_poisons_rows_read_as_the_owner_wrote_them() -> void:
	var p: StatusData = Data.get_status(&"poison")
	assert_eq(p.objective_text(StatusData.PLAYER, 2),
		"You must defeat an enemy using a status effect, or take 2 Damage")
	assert_eq(p.objective_text(StatusData.ENEMY, 2),
		"Tick when you defeat an enemy using a status effect: it deals 2 less damage")
	assert_eq(p.decrease, "Each Turn", "a turn on an enemy, a game on you")
	assert_true(p.wears_per_turn() and p.wears_per_game())

func test_a_status_carries_no_game_credit() -> void:
	# The owner, 22 Nov 2026: a status is an icon now, and its games are the icons
	# you can earn for it.
	for st in Data.all_statuses():
		var sd: StatusData = st
		assert_eq(sd.source_game, "", "%s names no game" % sd.id)
		assert_false(String(sd.hover_card(StatusData.ENEMY, 1)["subtitle"]).contains("Slay the Spire"))

# --- Stun says what it does (the owner, 20 Dec 2026) --------------------------

func test_stuns_keyword_says_what_it_does_on_both_sides() -> void:
	var tip: String = Data.get_status(&"stun").tooltip_both(1)
	assert_string_contains(tip, StatusData.STUN_TEXT)
	assert_string_contains(tip, StatusData.STUN_ON_YOU)
	assert_false(tip.contains("Does nothing on this side"))

func test_stun_on_a_body_says_it_once() -> void:
	var tip: String = Data.get_status(&"stun").tooltip_for(StatusData.ENEMY, 2)
	assert_string_contains(tip, StatusData.STUN_ON_ENEMY)
	assert_false(tip.contains("On the board"), "not loses-its-turn a second time")

func test_no_status_hover_says_combat() -> void:
	for status in Data.all_statuses():
		for which in [StatusData.PLAYER, StatusData.ENEMY]:
			var tip: String = status.tooltip_for(which, 2)
			assert_false(tip.to_lower().contains("combat"),
				"%s says board, not combat: %s" % [status.display_name, tip])
