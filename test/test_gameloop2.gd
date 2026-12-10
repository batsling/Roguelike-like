extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# Tests for the games-first loop resolver (GameLoop2) — the enemy-stack state
# machine, the spawn-and-walk timing (§7.2), shields-then-hp damage (§3), drops on
# defeat (§8), stun, bomb, old-goal fulfilment, enemy rolling, and win/lose.
# Pure logic, no scene: this is the headless core the overworld + OBS HUD ride on.

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 10
	GameState.hp = 10
	# A lost run's random body (§3.2) is not what this suite is about.
	GameLoop2.lost_run_spawn_ladder = [0.0]

# A synthetic goal-enemy with a known damage, so timing/damage assertions don't
# depend on authored content.
func _enemy(dmg: int, boss := false) -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.damage = dmg
	e.health = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	e.boss = boss
	return e

# A synthetic enemy of an arbitrary footprint: `mask` is one int per row, bit `c`
# set when column `c` of that row is solid (GoalEnemyData.shape_mask).
func _shaped(dmg: int, rows: int, cols: int, mask: Array = []) -> GoalEnemyData:
	var e := _enemy(dmg)
	e.shape_rows = rows
	e.shape_cols = cols
	var rowsmask: Array = mask.duplicate()
	if rowsmask.is_empty():
		# No mask given -> a solid rectangle: every column of every row.
		for r in range(rows):
			rowsmask.append((1 << cols) - 1)
	e.shape_mask = PackedInt32Array(rowsmask)
	return e

# The Skeletal Bastion's footprint — a 2x3 L turned a quarter turn
# counter-clockwise, so the top row is a gap except at its back corner:
#     . . #
#     # # #
func _bastion(dmg: int = 3) -> GoalEnemyData:
	return _shaped(dmg, 2, 3, [0b100, 0b111])

# A BODY THE WAY THE GAME BUILDS ONE, for the tests that stand bodies on the
# board by hand rather than through `spawn_to_stack`.
#
# The dozen fixtures that used to be written inline here set `instance`, `enemy`,
# `health`, `col` and `row` and stopped — which is a shape `_add_to_grid` has
# never produced. It went unnoticed for as long as it did because every read of a
# body is `entry.get(key, default)`, so the missing `max_health`, `shield` and
# `statuses` simply read as their defaults and the tests passed. They were
# nonetheless testing a body the game cannot make, and `GameLoop2._check_stack`
# says so out loud now — which GUT reports as an Unexpected Error, so a fixture
# that drifts from the real shape fails the test that uses it.
#
# Built here rather than fixed twelve times, so the next fixture is complete by
# construction. It mirrors `_add_to_grid`'s literal; if that gains a key, this is
# the one place the tests need it.
func _body(instance: int, enemy: GoalEnemyData, col: int, row: int,
		health: int = 1) -> Dictionary:
	return {"instance": instance, "enemy": enemy, "health": health,
		"max_health": maxi(1, health), "shield": 0,
		"col": col, "row": row, "statuses": {}}

# A stacked enemy's whole entry (health / stun / col / row), or {} if it's gone.
func _entry(instance: int) -> Dictionary:
	for e in GameLoop2.stack:
		if int(e["instance"]) == instance:
			return e
	return {}

# The grid row a stacked enemy's footprint starts on, or -1 if it's gone.
func _row_of(instance: int) -> int:
	for e in GameLoop2.stack:
		if int(e["instance"]) == instance:
			return int(e.get("row", -1))
	return -1

# How many stacked enemies start in grid column `col`.
func _count_in_col(col: int) -> int:
	var n: int = 0
	for e in GameLoop2.stack:
		if int(e.get("col", -1)) == col:
			n += 1
	return n

# ONE TURN of the board: the front line strikes and everything behind it closes a
# column. What a lost run buys the enemies (§3.2), and the clean way to march a
# stacked enemy forward in a test.
#
# NOT `beat_game` any more. Reporting a game hands the board nothing out in the
# wilds (§7.4) — the extra turns are the Amulet's, and every headless test starts
# with no amulet at all — so a test that ticked games to walk a body forward
# would now sit there watching it not move.
func _turn() -> void:
	GameLoop2.attempt_turn()

# Report a game with nothing ticked: the END of a game, which is the statuses'
# bill, the shields expiring, the ground ageing and the end-of-game spawn (none,
# this far out, once the tap is shut). Where a test is about the report rather than about the board moving.
func _report() -> void:
	Fixtures.shut_failure_tap()
	GameLoop2.beat_game(false)

# Take turns until `instance` is standing in the front column, stopping BEFORE it
# gets to strike (attacks resolve ahead of the advance). Written as a loop rather
# than a fixed number of turns so these tests describe the timing rule — "it
# strikes once it reaches the front" — instead of how wide the board happens to
# be.
func _march_to_front(instance: int) -> void:
	for _i in range(GameLoop2.grid_cols() + 2):
		if Fixtures.col_of(instance) <= 1:
			return
		_turn()

# --- choose / spawn -------------------------------------------------------

func test_choose_game_sets_current() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(1))
	assert_gt(inst, 0)
	assert_true(GameLoop2.has_arrivals())

# --- goal met -> defeat + drop -------------------------------------------

func test_goal_met_defeats_drops_and_deals_no_damage() -> void:
	Fixtures.choose_solo(_enemy(3))
	var res: Dictionary = GameLoop2.beat_game(true)
	assert_eq(GameLoop2.defeated_count, 1)
	# The drop is presented inline on the battlefield (the loot lands on the square
	# the body fell in), so we assert the drop tally the overworld consumes off the
	# resolve.
	assert_eq(int(res["drops"]), 1, "a defeated enemy drops one piece of loot")
	assert_eq(GameLoop2.stack_size(), 0)
	assert_eq(GameState.hp, 10, "a met goal deals no damage")
	assert_false(GameLoop2.has_arrivals())

# --- spawning onto the board, and the walk that follows (§7.2) -----------

# Choosing a game puts its enemy ON THE BOARD, at the back column, there and then.
# It used to wait off the field until its game was reported; the grace that gave
# it is now simply the distance it has to walk.
func test_choosing_a_game_stands_its_enemy_on_the_board() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(2))
	assert_eq(GameLoop2.stack_size(), 1, "it is a body on the board, not a body in waiting")
	assert_eq(Fixtures.col_of(inst), GameLoop2.spawn_col(), "standing on the back column")
	assert_eq(int(GameLoop2.arrival().get("instance", 0)), inst,
		"and it is the enemy of the game in play")

# Choosing a second game supersedes the first: the enemy nobody played for leaves
# the board rather than lingering on it (this is what a Scramble does).
func test_choosing_again_takes_the_superseded_enemy_off_the_board() -> void:
	Fixtures.choose_solo(_enemy(2))
	var second: int = Fixtures.choose_solo(_enemy(2))
	assert_eq(GameLoop2.stack_size(), 1, "one game, one enemy")
	assert_eq(int(GameLoop2.stack[0]["instance"]), second, "and it is the new one")

# --- the escort (§7.5) ----------------------------------------------------
#
# Committing to a game spawns a SECOND body beside the game's own enemy, rolled
# from the same pool. These are the tests that let it happen, so they call
# GameLoop2.choose_game directly rather than through Fixtures.choose_solo.

func test_choosing_a_game_spawns_an_escort_beside_its_enemy() -> void:
	var inst: int = GameLoop2.choose_game(_enemy(2))
	assert_eq(GameLoop2.stack_size(), 2, "the game's enemy AND an escort")
	assert_gt(GameLoop2.second_body_instance(), 0, "the escort is remembered by handle")
	assert_ne(GameLoop2.second_body_instance(), inst, "and it is a body of its own")
	assert_not_null(GameLoop2.second_body(), "which the screens can ask for by name")

# The escort is a body like any other from the moment it lands: it spawns at the
# back column, in a lane of its own.
func test_the_escort_spawns_on_the_board_like_any_other_body() -> void:
	GameLoop2.choose_game(_enemy(2))
	var entry: Dictionary = _entry(GameLoop2.second_body_instance())
	assert_false(entry.is_empty(), "it is on the stack")
	# `spawn_col_for` and not the bare `spawn_col`, because "the back column" means
	# a body's RIGHTMOST cell lands there (§7.3): a two-wide escort starts on
	# column 3 of a 4-wide board with its leading edge already one column in. The
	# escort is rolled at random, so asserting the bare column was only true while
	# the roll happened to come up 1x1 — most of the time, and not always.
	assert_eq(int(entry.get("col", -1)),
		GameLoop2.spawn_col_for(entry.get("enemy")), "at the back column")

# The game's goal answers for the game's OWN enemy. The escort keeps its goal, so
# a perfectly played game still leaves one body on the board — which is the whole
# point of it.
func test_beating_the_game_defeats_its_enemy_and_leaves_the_escort() -> void:
	GameLoop2.choose_game(_enemy(2))
	var escort: int = GameLoop2.second_body_instance()
	GameLoop2.beat_game(true)
	assert_eq(GameLoop2.defeated_count, 1, "one defeat — the game's own enemy")
	assert_eq(GameLoop2.stack_size(), 1, "and the escort is still standing")
	assert_eq(int(GameLoop2.stack[0]["instance"]), escort)
	assert_eq(GameLoop2.second_body_instance(), 0,
		"but it is an ordinary follower now, not this game's escort")

# A BOSS ROUND GETS AN ESCORT TOO, and an ordinary one. It used to stand alone —
# the tier change being the step up on its own — which made the run's biggest
# round its emptiest board: one body, where the game before it had two.
func test_a_boss_arrives_with_an_escort_like_any_other_game() -> void:
	var boss: int = GameLoop2.choose_game(_enemy(3, true))
	assert_eq(GameLoop2.stack_size(), 2, "the boss AND a body beside it")
	assert_gt(GameLoop2.second_body_instance(), 0, "which is a real escort")
	assert_ne(GameLoop2.second_body_instance(), boss, "and not the boss counted twice")
	var escort: GoalEnemyData = GameLoop2.second_body()
	assert_not_null(escort)
	if escort != null:
		assert_false(escort.is_boss(),
			"an ordinary enemy — the boss's own rules stay the boss's: %s" % escort.display_name)

# Superseding the game takes the PAIR off, not just the enemy. Otherwise every
# Scramble charge would be a way to buy a body.
func test_superseding_a_game_takes_its_escort_off_with_it() -> void:
	GameLoop2.choose_game(_enemy(2))
	var first_escort: int = GameLoop2.second_body_instance()
	GameLoop2.choose_game(_enemy(2))
	assert_eq(GameLoop2.stack_size(), 2, "still one game's worth of bodies")
	assert_true(_entry(first_escort).is_empty(), "the superseded escort left with its enemy")
	assert_ne(GameLoop2.second_body_instance(), first_escort, "a fresh one arrived with the new game")

func test_scramble_rerolls_the_escort_rather_than_stacking_them() -> void:
	GameState.scramble = 3
	GameLoop2.choose_game(_enemy(2))
	GameLoop2.scramble()
	GameLoop2.scramble()
	assert_eq(GameLoop2.stack_size(), 2,
		"three games' worth of scrambling still leaves one enemy and one escort")

# Once the game is REPORTED the escort is an ordinary follower, so the next game
# may not reach back and supersede it.
func test_a_reported_games_escort_survives_the_next_choice() -> void:
	GameLoop2.choose_game(_enemy(2))
	var escort: int = GameLoop2.second_body_instance()
	GameLoop2.beat_game(true)                 # its enemy dies, the escort stays
	GameLoop2.choose_game(_enemy(2))
	assert_false(_entry(escort).is_empty(), "the follower is still on the board")
	assert_eq(GameLoop2.stack_size(), 3, "old follower + the new game's pair")

# An escort bombed off before its game is reported must not leave a handle behind
# for the next supersede to chase.
func test_bombing_the_escort_clears_the_handle_it_was_held_by() -> void:
	GameState.bombs = 1
	var primary: int = GameLoop2.choose_game(_enemy(2))
	var escort: int = GameLoop2.second_body_instance()
	assert_gt(escort, 0, "the game brought one")
	# A ONE-HIT escort, whatever was rolled. The escort is random, and a few bodies
	# take more than a bomb: the Mysterious Tree stands on 3 Health, so it survived
	# the blast about one run in twenty-five and this failed on the handle it still
	# rightly held. What is under test is the handle, not the bomb's damage.
	var held: Dictionary = GameLoop2.entry_for(escort)
	held["health"] = 1
	held["max_health"] = 1
	held["shield"] = 0
	GameLoop2.bomb(escort)
	assert_eq(GameLoop2.second_body_instance(), 0, "nothing to reach back for")
	assert_true(_entry(escort).is_empty(), "and the body it named is off the board")
	# NOT the stack size. The escort is a RANDOM body off the roster
	# (GameLoop2.roll_second_body), and some of them leave something behind when they
	# are destroyed — bomb a Slime and you get two smaller Slimes, which is the
	# body doing its job. This asserted a board exactly one deep and so failed on
	# about one run in twenty, on nothing but which escort was rolled.
	assert_false(_entry(primary).is_empty(), "the game's own enemy is still standing")

# The pairing is what the save has to carry: a Scramble taken after a reload must
# still supersede both bodies.
#
# Played with a REAL enemy off the roster rather than the synthetic one the rest
# of this file uses: a save stores enemies by id and drops any the catalog does
# not know (_deserialize_entry), so a synthetic body does not survive the trip and
# there would be no game in play on the other side to scramble.
func test_the_escort_pairing_survives_a_save_round_trip() -> void:
	GameLoop2.choose_game(Data.all_goal_enemies()[0])
	var escort: int = GameLoop2.second_body_instance()
	var blob: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	GameLoop2.restore(blob)
	assert_eq(GameLoop2.second_body_instance(), escort, "the same body is still the escort")
	GameState.scramble = 1
	GameLoop2.scramble()
	assert_eq(GameLoop2.stack_size(), 2, "and scrambling still rerolls the pair")

# The escort is another enemy that could have been waiting THERE: same pool, same
# type + tier filter as the game's own roll.
func test_the_escort_is_rolled_from_the_games_own_pool() -> void:
	for _i in range(12):
		var escort: GoalEnemyData = GameLoop2.roll_second_body(&"action",
			GoalEnemyData.Difficulty.LOW)
		assert_not_null(escort)
		assert_eq(escort.game_type, &"action", "the game's type")
		assert_eq(escort.tier_index(), GoalEnemyData.Difficulty.LOW, "the run's tier")

# Two copies of one body would read as a duplicated row on the report checklist,
# so the roll prefers anything else in the bucket.
func test_the_escort_avoids_being_a_copy_of_the_games_own_enemy() -> void:
	var pool: Array = Data.all_goal_enemies()
	var mate: GoalEnemyData = null
	for e in pool:
		if e is GoalEnemyData and e.game_type == &"action" \
				and e.tier_index() == GoalEnemyData.Difficulty.LOW:
			mate = e
			break
	assert_not_null(mate, "the roster has an Action/Low enemy to test against")
	for _i in range(12):
		assert_ne(GameLoop2.roll_second_body(&"action", GoalEnemyData.Difficulty.LOW, mate),
			mate, "the escort is not a second copy of what it spawned beside")

func test_failed_enemy_does_not_attack_the_game_it_stacks() -> void:
	Fixtures.choose_solo(_enemy(2))
	GameLoop2.beat_game(false)
	assert_eq(GameState.hp, 10,
		"the enemy that spawned this game is still at the back — it cannot reach you yet")
	assert_eq(GameLoop2.stack_size(), 1)

# An enemy spawns at the back column and closes one column per TURN of the board
# — a lost run, or an extra turn near the Amulet (§7.4); only once it reaches the
# front (col 1) does it strike (§grid). Front attacks resolve BEFORE the advance,
# so a body that just stepped into the front holds fire that turn and strikes on
# the next.
func test_stacked_enemy_marches_forward_then_attacks() -> void:
	var a: int = Fixtures.choose_solo(_enemy(2))
	assert_eq(Fixtures.col_of(a), GameLoop2.spawn_col(), "spawns at the back")
	_report()                                        # its own game, handed in out in the wilds
	assert_eq(Fixtures.col_of(a), GameLoop2.spawn_col(),
		"and stands exactly where it spawned — a report moves nobody out here")
	_turn()                                          # one lost run: A closes a column
	assert_eq(Fixtures.col_of(a), GameLoop2.spawn_col() - 1,
		"it takes its first step on the first turn something buys them")
	assert_eq(GameState.hp, 10, "the back of the board can't strike")
	_turn()                                          # A closes another column
	assert_eq(Fixtures.col_of(a), GameLoop2.spawn_col() - 2)
	assert_eq(GameState.hp, 10)
	_march_to_front(a)                               # A -> col 1 (front), no strike yet
	assert_eq(Fixtures.col_of(a), 1)
	assert_eq(GameState.hp, 10, "reaches the front but strikes on the next turn")
	GameState.shields = 0
	GameState.bonus_shields = 0
	_turn()                                          # A strikes for 2
	assert_eq(GameState.hp, 8)

# --- grid: advance / stall / overflow (§grid) ----------------------------

func test_enemy_closes_one_column_per_game() -> void:
	var a: int = Fixtures.choose_solo(_enemy(1))
	assert_eq(Fixtures.col_of(a), GameLoop2.spawn_col(), "spawns at the back column")
	for step in range(1, GameLoop2.spawn_col()):
		_turn()
		assert_eq(Fixtures.col_of(a), GameLoop2.spawn_col() - step, "closes one column per game")
	assert_eq(Fixtures.col_of(a), 1, "reaches the front")
	_turn()
	assert_eq(Fixtures.col_of(a), 1, "cannot advance past the front")

# A 1x1 enemy spawns with its only cell on the back column; a WIDER one spawns
# far enough back that its RIGHTMOST cell lands there, which puts its leading
# edge closer to the player and shortens its march (§grid).
func test_wide_enemy_spawns_with_its_back_edge_on_the_last_column() -> void:
	var small: int = GameLoop2.spawn_to_stack(_enemy(1))
	assert_eq(Fixtures.col_of(small), GameLoop2.grid_cols(), "a 1x1 spawns on the back column")
	GameLoop2.reset()
	var wide: int = GameLoop2.spawn_to_stack(_shaped(1, 1, 3))
	assert_eq(Fixtures.col_of(wide), GameLoop2.grid_cols() - 2,
		"a 3-wide body starts two columns further in so its back edge touches the last column")

# The consequence of that: a long enemy reaches you in fewer games.
func test_a_longer_enemy_reaches_the_front_sooner() -> void:
	var wide: int = GameLoop2.spawn_to_stack(_shaped(2, 1, 3))
	var games: int = 0
	while Fixtures.col_of(wide) > 1 and games < 10:
		_turn()
		games += 1
	assert_eq(games, GameLoop2.grid_cols() - 3,
		"a 3-wide body only has to cross the columns its front edge hasn't reached")
	assert_eq(GameState.hp, 10, "and it still gets its one game of grace at the front")
	_turn()
	assert_eq(GameState.hp, 8, "then it strikes")

func test_enemies_spawn_on_a_random_row() -> void:
	# Spawning one enemy at a time onto an empty board should not always pick the
	# same lane. (Flakes with probability grid_rows()^-19 — 1 in ~2.7e11 at 4 rows.)
	var seen: Dictionary = {}
	for i in range(20):
		GameLoop2.reset()
		var inst: int = GameLoop2.spawn_to_stack(_enemy(0))
		seen[_row_of(inst)] = true
	assert_gt(seen.size(), 1, "spawn rows vary instead of always filling row 0")
	for row in seen:
		assert_between(int(row), 0, GameLoop2.grid_rows() - 1, "and stay on the board")

# A random row, but never a DEAD one: enemies never change lanes, so a row with a
# body parked in it is a row the new arrival could never strike from. Those rows
# are skipped while any clear lane is left.
func test_spawns_pick_a_row_with_a_clear_path_to_the_player() -> void:
	# Wall off every lane but one, at the front where nothing can get past.
	var blocked: Array = [0, 1, 3]
	for row in blocked:
		GameLoop2.stack.append(_body(900 + row, _enemy(0), 1, row))
	for i in range(12):
		var inst: int = GameLoop2.spawn_to_stack(_enemy(0))
		assert_eq(_row_of(inst), 2, "spawns into the one lane that still reaches the player")
		# Take it off again so the open lane doesn't fill up during the loop.
		GameLoop2.stack.remove_at(GameLoop2._index_of(inst))

func test_a_blocked_lane_is_still_used_when_no_lane_is_clear() -> void:
	# Every row walled at the front: there is no good answer, so the enemy still
	# takes the board rather than stalling off-grid forever.
	for row in range(GameLoop2.grid_rows()):
		GameLoop2.stack.append(_body(900 + row, _enemy(0), 1, row))
	var inst: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(GameLoop2.offgrid_count(), 0, "it still finds somewhere to stand")
	assert_between(_row_of(inst), 0, GameLoop2.grid_rows() - 1, "on the board")

# When NO lane is completely clear, take the emptiest one rather than treating
# every option as equally hopeless. This is the board from the Beholster report: a
# 2x2 whose only two standable rows are both obstructed, one by a single enemy and
# one by two.
func test_a_big_enemy_takes_the_lane_with_the_fewest_bodies_in_the_way() -> void:
	GameLoop2.stack = [
		# Row 0 column 3 — blocks a 2x2 from standing at row 0 at all.
		_body(951, _enemy(0), 3, 0),
		# Row 2 column 2 — in the way of a 2x2 entering at row 1 OR row 2.
		_body(952, _enemy(0), 2, 2),
		# Row 3 column 1 — only in the way of one entering at row 2.
		_body(953, _enemy(0), 1, 3),
	]
	var big: GoalEnemyData = _shaped(3, 2, 2)
	assert_eq(int(GameLoop2.path_blockers(big, 1, GameLoop2.grid_cols() - 1)["enemies"]), 1,
		"entering a row up, it only has to outlive one body")
	assert_eq(int(GameLoop2.path_blockers(big, 2, GameLoop2.grid_cols() - 1)["enemies"]), 2,
		"a row down, it is stuck behind two")
	for i in range(12):
		var inst: int = GameLoop2.spawn_to_stack(big)
		assert_eq(_row_of(inst), 1, "so it spawns one row up, in the emptier lane")
		GameLoop2.stack.remove_at(GameLoop2._index_of(inst))

# Ties are still random — "emptiest lane" must not collapse into "always row 0".
func test_equally_clear_lanes_are_still_chosen_at_random() -> void:
	var seen: Dictionary = {}
	for i in range(20):
		GameLoop2.reset()
		seen[_row_of(GameLoop2.spawn_to_stack(_shaped(0, 2, 2)))] = true
	assert_gt(seen.size(), 1, "an empty board offers several equally good rows")

# The path check is footprint-aware: a body only needs the lanes its own cells
# will pass through.
func test_path_check_uses_the_whole_footprint() -> void:
	# A 1x1 sitting at the front of row 1.
	GameLoop2.stack = [_body(901, _enemy(0), 1, 1)]
	var tall: GoalEnemyData = _shaped(0, 2, 1)      # two rows tall, one column wide
	assert_false(GameLoop2.has_clear_path(tall, 0, GameLoop2.grid_cols()),
		"a 2-tall body starting at row 0 would drag its lower half into the blocked lane")
	assert_true(GameLoop2.has_clear_path(tall, 2, GameLoop2.grid_cols()),
		"but rows 2-3 are clear all the way in")

# Fill every cell of the board with a 1x1 body, so nothing can be shoved.
func _pack_board() -> void:
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			GameLoop2.summon(_enemy(0), Vector2i(c, row))

# Through `summon`, the ability-spawn path. A full back column SHOVES a lane
# forward (§7.3); only a board packed to the front leaves a body waiting off-grid,
# and every spawn path does the same (spawn_to_stack included).
func test_spawn_column_overflows_to_off_grid_when_full() -> void:
	for i in range(GameLoop2.grid_rows()):
		GameLoop2.summon(_enemy(0))
	assert_eq(GameLoop2.offgrid_count(), 0, "the spawn column holds grid_rows() enemies")
	GameLoop2.summon(_enemy(0))
	assert_eq(GameLoop2.offgrid_count(), 0, "the next one shoves a lane rather than waiting")
	GameLoop2.reset()
	_pack_board()
	GameLoop2.summon(_enemy(0))
	assert_eq(GameLoop2.offgrid_count(), 1, "a board packed to the front makes it wait off-grid")

func test_full_front_column_stalls_the_queue() -> void:
	# Six enemies converging on a grid_rows()-wide front column.
	for i in range(6):
		GameLoop2.summon(_enemy(0))
	assert_eq(GameLoop2.offgrid_count(), 0, "the two past the spawn column shove their way on")
	# March forward; the front column caps attackers at grid_rows() and the rest jam.
	for i in range(12):
		_turn()
	var front: int = 0
	for e in GameLoop2.stack:
		if int(e["col"]) == 1:
			front += 1
	assert_eq(front, GameLoop2.grid_rows(), "no more than grid_rows() enemies pack the front")
	assert_eq(GameLoop2.stack_size(), 6, "the jammed enemies are still on the field")
	assert_eq(GameLoop2.offgrid_count(), 0, "the off-grid queue has slid onto the grid")

# --- footprints: a big body is a wall (§grid) -----------------------------

# A multi-cell enemy occupies every cell of its footprint, so a smaller one can't
# walk through it — it stalls in the column behind and waits.
func test_a_wide_enemy_blocks_a_smaller_one_behind_it() -> void:
	# A 1x2 body parked at the front of row 0, and a 1x1 directly behind it.
	var wall := _body(91, _shaped(0, 1, 2), 1, 0)
	var runt := _body(92, _enemy(0), 3, 0)
	GameLoop2.stack = [wall, runt]
	_turn()
	assert_eq(Fixtures.col_of(92), 3, "column 2 is the wall's back half — the runt can't enter it")
	assert_eq(Fixtures.col_of(91), 1, "and the wall is already as far forward as it goes")

# The L's notch is a real gap: a 1x1 fits into the empty corner of its bounding
# box, but not into any cell the L actually fills.
func test_the_l_shape_blocks_its_solid_cells_but_not_its_notch() -> void:
	var bastion := _body(81, _bastion(3), 1, 0)
	GameLoop2.stack = [bastion]
	var runt: GoalEnemyData = _enemy(0)
	# Row 0 columns 1-2 are the notch above the L's base; column 3 of row 0 is solid.
	assert_true(GameLoop2.fits_at(runt, 0, 1), "the notch is standable")
	assert_true(GameLoop2.fits_at(runt, 0, 2), "so is the rest of the notch")
	assert_false(GameLoop2.fits_at(runt, 0, 3), "the L's raised back corner is solid")
	assert_false(GameLoop2.fits_at(runt, 1, 1), "and its whole base row is solid")
	assert_false(GameLoop2.fits_at(runt, 1, 2))
	assert_false(GameLoop2.fits_at(runt, 1, 3))

# An enemy only steps forward when its ENTIRE footprint clears, so the L cannot
# slide over a body tucked into the lane its base needs.
func test_a_shaped_enemy_needs_its_whole_footprint_clear_to_advance() -> void:
	var bastion := _body(81, _bastion(0), 2, 0)
	# A 1x1 sitting in row 1 column 1 — dead ahead of the L's base row.
	var blocker := _body(82, _enemy(0), 1, 1)
	GameLoop2.stack = [bastion, blocker]
	_turn()
	assert_eq(Fixtures.col_of(81), 2, "the L is held up by the body in front of its base")
	# Clear the blocker and it walks on.
	GameLoop2.stack = [bastion]
	_turn()
	assert_eq(Fixtures.col_of(81), 1, "with the lane clear it closes as normal")

# An enemy strikes as soon as ANY of its cells is in the front column — the
# reason a long body hurts sooner than a compact one.
func test_any_cell_in_the_front_column_counts_as_the_front_line() -> void:
	var wide := _body(71, _shaped(4, 1, 3), 1, 0)
	GameLoop2.stack = [wide]
	assert_eq(GameLoop2.front_count(), 1, "its leading cell is in column 1")
	assert_eq(GameLoop2.damage_per_lost_run(), 4)
	_turn()
	assert_eq(GameState.hp, 6, "so it strikes even though most of it is further back")

# --- shields absorb before hp, then expire with the game (§3.2) -----------
#
# Temporary Shields belong to the game in play, so these set them just before the resolve
# that takes the hit — exactly where a selection grant would have put them.

func test_a_shield_blocks_the_front_lines_swing_outright() -> void:
	var a: int = Fixtures.choose_solo(_enemy(2)) ; _report()   # released as a follower
	_march_to_front(a)
	Fixtures.choose_solo(_enemy(0))                            # a game in play to report at the end
	GameState.shields = 3
	GameState.bonus_shields = 0
	var turn: Dictionary = GameLoop2.attempt_turn()    # 2 dmg -> one shield
	assert_eq(GameState.hp, 10, "the shield ate the hit")
	assert_eq(int(turn.get("blocked", 0)), 2, "the turn reports what it stopped")
	assert_eq(GameState.shields, 2, "one shield for one instance, whatever its size")
	_report()
	assert_eq(GameState.shields, 0, "and whatever survived expired with the game")
	assert_eq(int(GameLoop2.last_result["shields_expired"]), 2,
		"the two the swing never touched are the leftover")

func test_a_swing_with_no_shield_left_lands_whole() -> void:
	var a: int = Fixtures.choose_solo(_enemy(3)) ; _report()   # released as a follower
	_march_to_front(a)
	GameState.shields = 1
	GameState.bonus_shields = 0
	_turn()                          # 3 dmg: the one shield stops all of it
	assert_eq(GameState.shields, 0)
	assert_eq(GameState.hp, 10, "one shield, one instance — the size never mattered")
	_turn()                          # and with none left the whole 3 lands
	assert_eq(GameState.hp, 7)

func test_unspent_shields_do_not_carry_into_the_next_game() -> void:
	Fixtures.choose_solo(_enemy(1))
	GameState.shields = 4
	GameLoop2.beat_game(true)          # nothing on the stack yet -> nothing to absorb
	assert_eq(GameState.shields, 0, "the game they belonged to is over")
	assert_eq(int(GameLoop2.last_result["shields_expired"]), 4)

# --- shields granted on selection (§3.2) ----------------------------------

func _game_of_type(t: int) -> GameData:
	var g := GameData.new()
	g.id = &"synthetic_game"
	g.display_name = "Synthetic Game"
	g.type = t
	return g

func test_selection_grants_three_shields_and_five_for_traditional() -> void:
	assert_eq(GameLoop2.shields_for_game(_game_of_type(GameData.GameType.ACTION)), 3)
	assert_eq(GameLoop2.shields_for_game(_game_of_type(GameData.GameType.STRATEGY)), 3)
	assert_eq(GameLoop2.shields_for_game(_game_of_type(GameData.GameType.DECKBUILDER)), 3)
	assert_eq(GameLoop2.shields_for_game(_game_of_type(GameData.GameType.TRADITIONAL)), 5,
		"a Traditional roguelike is the long haul")

func test_escape_opens_after_one_lost_run_of_a_traditional_and_three_elsewhere() -> void:
	# A lost run of NetHack can be an evening; a lost run of Spelunky is minutes.
	for t in [GameData.GameType.ACTION, GameData.GameType.STRATEGY,
			GameData.GameType.DECKBUILDER]:
		assert_eq(GameLoop2.escape_after_lost_runs(_game_of_type(t)), 3)
	assert_eq(GameLoop2.escape_after_lost_runs(_game_of_type(GameData.GameType.TRADITIONAL)), 1,
		"a Traditional roguelike opens the door after one")

func test_grant_selection_shields_adds_and_announces() -> void:
	watch_signals(TriggerBus)
	assert_eq(GameState.shields, 0)
	var n: int = GameLoop2.grant_selection_shields(_game_of_type(GameData.GameType.TRADITIONAL))
	assert_eq(n, 5, "the grant is reported back")
	assert_eq(GameState.shields, 5)
	assert_signal_emitted(TriggerBus, "game_selected",
		"items hooked on selection (Anchor) get their chance")

# --- the attempt tracker (§3.2) -------------------------------------------

# A body standing in the FRONT COLUMN with a fresh game in play behind it — the
# state a lost run is ticked in when there is something in reach to swing back.
# Returns the front-liner's instance.
func _front_liner_with_a_game_in_play() -> int:
	var a: int = Fixtures.choose_solo(_enemy(2))
	# Reported first, which is what RELEASES it: a body still counted as an arrival
	# is taken off the board by the next choose_game (§7.5).
	_report()
	_march_to_front(a)
	Fixtures.choose_solo(_enemy(1))
	GameState.shields = 0
	GameState.bonus_shields = 0
	return a

func test_every_lost_run_gives_the_board_a_turn_and_leaves_the_shields_alone() -> void:
	var a: int = Fixtures.choose_solo(_enemy(1))
	GameState.shields = 2
	GameState.bonus_shields = 1
	var col: int = Fixtures.col_of(a)
	assert_eq(GameLoop2.log_attempt(), "turn", "the first lost run already costs a turn")
	assert_eq(Fixtures.col_of(a), col - 1, "and the board took it — everything closes a column")
	assert_eq(GameState.shields, 2, "the shields are armour, not tries: nothing was spent")
	assert_eq(GameState.bonus_shields, 1, "and neither pool is touched by a tick")
	assert_eq(GameLoop2.log_attempt(), "turn", "the second costs the same")
	assert_eq(GameState.shields, 2)
	assert_eq(GameLoop2.attempts(), 2, "every lost run is counted")

func test_a_lost_runs_turn_lands_the_front_lines_hits() -> void:
	var a: int = _front_liner_with_a_game_in_play()   # no shields, so the swing lands
	assert_eq(GameLoop2.log_attempt(), "turn")
	assert_eq(GameState.hp, 8, "the front-liner swung for its damage")
	var res: Dictionary = GameLoop2.last_attempt_turn
	assert_eq(int(res.get("damage_taken", 0)), 2, "and the turn reports what it cost")
	assert_eq((res.get("attacks", []) as Array).size(), 1, "one swing, from the one body in reach")
	assert_eq(int((res["attacks"][0] as Dictionary).get("instance", 0)), a)
	assert_eq((res.get("turn_frames", []) as Array).size(), GameLoop2.ATTEMPT_TURNS,
		"with a frame per turn for the board to replay it from")

func test_a_lost_run_costs_nothing_on_a_board_with_nobody_in_reach() -> void:
	Fixtures.choose_solo(_enemy(3))
	GameState.shields = 0
	GameState.bonus_shields = 0
	assert_eq(GameLoop2.log_attempt(), "turn")
	assert_eq(GameState.hp, 10,
		"a body that spawned at the back has nothing to swing at yet — it walks")

func test_a_lost_runs_turn_can_kill_the_run() -> void:
	_front_liner_with_a_game_in_play()
	GameState.hp = 2
	watch_signals(GameLoop2)
	GameLoop2.log_attempt()
	assert_eq(GameState.hp, 0)
	assert_true(GameLoop2.run_over, "the swing a lost run bought ends the run like any other")
	assert_signal_emitted(GameLoop2, "run_lost")
	assert_eq(GameLoop2.log_attempt(), "", "and no further tries are logged")

func test_undo_attempt_puts_the_whole_turn_back() -> void:
	var a: int = _front_liner_with_a_game_in_play()
	# The body the game in play walked on with, still back at the spawn column: the
	# front-liner has nowhere left to walk, so this is what shows that the turn
	# MOVED the board as well as swinging.
	var b: int = int(GameLoop2.arrivals[0])
	var col: int = Fixtures.col_of(b)
	GameLoop2.log_attempt()
	assert_eq(GameState.hp, 8)
	assert_eq(Fixtures.col_of(b), col - 1)
	assert_eq(GameLoop2.undo_attempt(), "turn")
	assert_eq(GameState.hp, 10, "the Health the swing took comes back")
	assert_eq(Fixtures.col_of(b), col, "and the body walks back to where it stood")
	assert_eq(Fixtures.col_of(a), 1, "with the front-liner where it swung from")
	assert_eq(GameLoop2.attempts(), 0, "the tick came off the tracker with it")
	assert_eq(GameLoop2.undo_attempt(), "", "nothing left to take back")

func test_two_turns_can_be_taken_back_one_at_a_time() -> void:
	var a: int = _front_liner_with_a_game_in_play()
	var col: int = Fixtures.col_of(a)
	GameLoop2.log_attempt()
	GameLoop2.log_attempt()
	assert_eq(GameState.hp, 6, "two turns, two swings")
	GameLoop2.undo_attempt()
	assert_eq(GameState.hp, 8, "the second one comes off")
	assert_true(GameLoop2.can_undo_attempt(), "and the first is still undoable")
	GameLoop2.undo_attempt()
	assert_eq(GameState.hp, 10)
	assert_eq(Fixtures.col_of(a), col, "with the body that swung still standing where it was")

func test_a_turn_cannot_be_taken_back_after_the_run_was_reloaded() -> void:
	_front_liner_with_a_game_in_play()
	GameLoop2.log_attempt()
	assert_true(GameLoop2.can_undo_attempt())
	# What a save/load does to the loop: the run comes back, its undo history
	# does not (GameLoop2._attempt_snapshots is runtime-only).
	GameLoop2.restore(GameLoop2.serialize())
	assert_eq(GameLoop2.attempts(), 1, "the tick itself survives the reload")
	assert_false(GameLoop2.can_undo_attempt(), "but the turn behind it cannot be replayed backwards")
	assert_eq(GameLoop2.undo_attempt(), "", "so it refuses rather than half-undoing")

func test_a_lost_run_needs_a_game_in_play_to_be_lost_at() -> void:
	assert_false(GameLoop2.can_log_attempt(), "nothing is in play")
	assert_eq(GameLoop2.log_attempt(), "", "so there is nothing to tick")
	Fixtures.choose_solo(_enemy(1))
	assert_true(GameLoop2.can_log_attempt())
	assert_eq(GameLoop2.log_attempt(), "turn",
		"and the one thing a tick ever costs is a turn")

# A GAME IS IN PLAY UNTIL IT IS REPORTED, not until its bodies are dead. Clearing
# the board is a thing the player is actively encouraged to do — one Magic Missile
# takes the advertised enemy and its escort — and `arrivals` empties when they go.
# can_log_attempt() used to read that list, so a cleared board meant "no game in
# play": "Lost a run" went dead mid-game with nothing said, on the one board where
# the player had just done well. The tick on an empty board is explicitly legal
# (log_attempt: a stack with nothing on it simply has nothing to charge).
func test_clearing_the_board_does_not_end_the_game_in_play() -> void:
	var a: int = GameLoop2.choose_game(_enemy(1))
	var escort: int = GameLoop2.second_body_instance()
	assert_true(GameLoop2.game_in_play, "a game was chosen")
	GameLoop2.despawn(a)
	if escort > 0:
		GameLoop2.despawn(escort)
	assert_true(GameLoop2.stack.is_empty(), "the board is clear")
	assert_false(GameLoop2.has_arrivals(), "and nothing that arrived is still standing")
	assert_true(GameLoop2.game_in_play, "but the game has not been handed in")
	assert_true(GameLoop2.can_log_attempt(), "so a run can still be lost at it")
	assert_eq(GameLoop2.log_attempt(), "turn",
		"and the tick still costs the turn it always did — an empty board just has nothing to charge")
	assert_eq(GameLoop2.attempts(), 1, "the tracker counted it")

# THE SURVIVOR IS WHAT MAKES THE REFUSAL VISIBLE. A tick and a report are the ONLY
# two things that ever move a body (_resolve_enemy_turn has exactly those two
# callers), so a tracker that refuses is a board that is frozen — and with the
# bodies the game arrived with wanded off, what the player is left looking at is
# whatever is still following them, standing in the same square press after press.
# That is the second half of the same bug: not just a dead button, a dead board.
func test_a_survivor_still_closes_in_after_the_arrivals_are_wanded_off() -> void:
	# One body from an earlier game, marched partway down the board and released by
	# its report, so it is an ordinary follower rather than an arrival.
	var follower: int = Fixtures.choose_solo(_enemy(1))
	_report()
	_turn()
	var col_before: int = Fixtures.col_of(follower)
	assert_gt(col_before, 1, "it is somewhere behind the front line")

	# A new game, and the player clears everything that walked on with it.
	var fresh: int = GameLoop2.choose_game(_enemy(1))
	var escort: int = GameLoop2.second_body_instance()
	# MEASURED AFTER THE ARRIVALS LAND, not before: a body walking on in the
	# follower's lane shoves it along (§7.3a), which is the arrival moving it, not
	# the follower. Taken before choose_game, this failed the odd run that dealt
	# the fresh body into the same lane.
	var col_settled: int = Fixtures.col_of(follower)
	GameLoop2.despawn(fresh)
	if escort > 0:
		GameLoop2.despawn(escort)
	assert_false(GameLoop2.has_arrivals(), "nothing that arrived is left standing")
	assert_eq(Fixtures.col_of(follower), col_settled, "and the follower has not moved on its own")

	assert_eq(GameLoop2.log_attempt(), "turn", "the tick lands")
	assert_lt(Fixtures.col_of(follower), col_settled,
		"and the board it bought actually closes the follower in — a press that resolves nothing is what 'it just stands there' looks like")

func test_reporting_a_game_is_what_takes_it_out_of_play() -> void:
	Fixtures.choose_solo(_enemy(1))
	assert_true(GameLoop2.game_in_play)
	_report()
	assert_false(GameLoop2.game_in_play, "handing it in is what ends it")
	assert_false(GameLoop2.can_log_attempt(), "and there is nothing left to lose runs at")
	assert_eq(GameLoop2.log_attempt(), "", "so the tick is refused")

func test_the_game_in_play_survives_a_save_and_a_load_on_a_cleared_board() -> void:
	var a: int = GameLoop2.choose_game(_enemy(1))
	var escort: int = GameLoop2.second_body_instance()
	GameLoop2.despawn(a)
	if escort > 0:
		GameLoop2.despawn(escort)
	GameLoop2.restore(GameLoop2.serialize())
	assert_true(GameLoop2.game_in_play,
		"a save taken on a cleared board comes back with the game still owed a report")
	assert_true(GameLoop2.can_log_attempt())

# An OLDER save has no `game_in_play` key, so the loader falls back to the reading
# that build was already making. It is right for every save but the one taken on a
# cleared board, and nothing in an old save tells those two apart.
func test_an_older_save_without_the_flag_falls_back_to_what_arrived() -> void:
	# A REAL enemy off the roster, not a synthetic one: a body only survives the
	# round-trip if `Data` can still resolve its id, and this test is about what
	# the loader reads off a restored board.
	GameLoop2.choose_game(Data.all_goal_enemies()[0])
	var data: Dictionary = GameLoop2.serialize()
	data.erase("game_in_play")
	GameLoop2.restore(data)
	assert_true(GameLoop2.game_in_play, "a body still standing reads as a game in play")
	GameLoop2.reset()
	var empty: Dictionary = GameLoop2.serialize()
	empty.erase("game_in_play")
	GameLoop2.restore(empty)
	assert_false(GameLoop2.game_in_play, "and nothing standing reads as nothing in play")

func test_a_shield_stops_one_whole_instance_of_damage() -> void:
	# The rule in one assertion: a 3-damage swing breaks ONE shield and lands for
	# nothing. It used to take three points off the pool and leave it empty.
	var a: int = Fixtures.choose_solo(_enemy(3))
	_report()
	_march_to_front(a)
	Fixtures.choose_solo(_enemy(0))
	GameState.shields = 2
	GameState.bonus_shields = 0
	GameLoop2.log_attempt()
	assert_eq(GameState.hp, 10, "the shield ate the whole swing")
	assert_eq(GameState.shields, 1, "and cost exactly one shield doing it")
	assert_eq(int(GameLoop2.last_attempt_turn.get("blocked", 0)), 3,
		"the turn reports the whole 3 as blocked")
	assert_eq(int(GameLoop2.last_attempt_turn.get("damage_taken", 0)), 0)

func test_the_per_game_pool_blocks_before_the_bonus_pool() -> void:
	var a: int = Fixtures.choose_solo(_enemy(2))
	_report()
	_march_to_front(a)
	Fixtures.choose_solo(_enemy(0))
	GameState.shields = 1
	GameState.bonus_shields = 1
	GameLoop2.log_attempt()
	assert_eq(GameState.shields, 0, "this game's shield goes first — it expires anyway")
	assert_eq(GameState.bonus_shields, 1, "the pool that survives the game is spent last")
	GameLoop2.log_attempt()
	assert_eq(GameState.bonus_shields, 0, "and only then")
	assert_eq(GameState.hp, 10, "neither hit reached Health")
	GameLoop2.log_attempt()
	assert_eq(GameState.hp, 8, "with nothing left, the third swing lands whole")

func test_attempts_are_per_game() -> void:
	Fixtures.choose_solo(_enemy(1))
	GameState.shields = 3
	GameLoop2.log_attempt()
	assert_eq(GameLoop2.attempts(), 1)
	var res: Dictionary = GameLoop2.beat_game(true)
	assert_eq(int(res["attempts"]), 1, "the resolve reports what the game took")
	assert_eq(GameLoop2.attempts(), 0, "and the tracker closes with the game")
	Fixtures.choose_solo(_enemy(1))
	assert_eq(GameLoop2.attempts(), 0, "a new game starts on a clean tracker")

func test_attempts_need_a_game_in_play() -> void:
	GameState.shields = 3
	assert_eq(GameLoop2.log_attempt(), "", "there is nothing to be losing runs of")
	assert_eq(GameState.shields, 3)

# --- old-goal fulfilment (§2) --------------------------------------------

func test_fulfilling_old_goal_defeats_and_prevents_its_attack() -> void:
	var a: int = Fixtures.choose_solo(_enemy(2)) ; GameLoop2.beat_game(false)
	# Next game: fulfil A's old goal while beating this game.
	Fixtures.choose_solo(_enemy(0))
	var res: Dictionary = GameLoop2.beat_game(false, [a])
	assert_eq(GameState.hp, 10, "a fulfilled enemy never lands its hit")
	assert_eq(int(res["drops"]), 1, "fulfilment drops its loot (inline)")
	assert_eq(GameLoop2.defeated_count, 1)
	# Only the current (failed) enemy remains on the stack.
	assert_eq(GameLoop2.stack_size(), 1)

# --- the goal hit a body survives: GOAL_HIT_STUN turns of Stun (§7.2) --------

# A two-Health body survives the goal hit — and a survivor is STUNNED for
# GOAL_HIT_STUN turns, which is the whole of this section. It replaced Staggered
# (the rest of the game), so there is one way of sitting a turn out, not two.
func _tough(dmg: int = 3) -> GoalEnemyData:
	var e: GoalEnemyData = _enemy(dmg)
	e.health = 2
	return e

func test_a_goal_met_mid_game_stuns_the_survivor() -> void:
	var inst: int = Fixtures.choose_solo(_tough()) ; _report()
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), 0, "nothing has been ticked yet")
	GameLoop2.fulfill(inst, true)
	assert_eq(int(_entry(inst).get("health", -1)), 1, "it took the hit and lived")
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), GameLoop2.GOAL_HIT_STUN,
		"so it is stunned for the goal hit's turns")

func test_a_goal_that_kills_stuns_nobody() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(3)) ; _report()
	GameLoop2.fulfill(inst, true)
	assert_true(_entry(inst).is_empty(), "one Health, one hit, off the board")

func test_a_goal_hit_survivor_holds_its_ground_for_the_stun_and_then_walks() -> void:
	var inst: int = Fixtures.choose_solo(_tough()) ; _report()
	var before: int = Fixtures.col_of(inst)
	assert_gt(before, 1, "it starts behind the front column, with room to walk")
	GameLoop2.fulfill(inst, true)
	for _i in range(GameLoop2.GOAL_HIT_STUN):
		_turn()
	assert_eq(Fixtures.col_of(inst), before, "stunned, it stays exactly where it was")
	assert_false(GameLoop2.is_stunned(_entry(inst)), "and the stun has worn off")
	_turn()
	assert_lt(Fixtures.col_of(inst), before, "so the next lost run walks it again")

func test_a_goal_hit_survivor_in_the_front_column_does_not_swing() -> void:
	var inst: int = Fixtures.choose_solo(_tough()) ; _report()
	_march_to_front(inst)
	GameLoop2.fulfill(inst, true)
	GameState.hp = 10
	GameState.shields = 0
	GameState.bonus_shields = 0
	_turn()
	assert_eq(GameState.hp, 10, "it is stunned, so it holds its fire")

func test_a_goal_hit_stun_carries_into_the_next_game() -> void:
	# The rest of a game was Staggered's clock; Stun's is turns, and a game handed
	# in spends none of them (§7.4) — so the stacks are still owed afterwards.
	var inst: int = Fixtures.choose_solo(_tough()) ; _report()
	GameLoop2.fulfill(inst, true)
	_report()
	Fixtures.choose_solo(_enemy(1))
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), GameLoop2.GOAL_HIT_STUN,
		"a new game does not lift it")

# STUN HAS NO GOAL SIDES (§13.2): it makes a body skip turns and nothing else, so
# however it got there — a goal hit, a scroll — it hangs no row off the body.
func test_a_stunned_body_hangs_no_stun_row() -> void:
	var inst: int = Fixtures.choose_solo(_tough()) ; _report()
	GameLoop2.fulfill(inst, true)
	GameLoop2.stun(inst)          # Scroll of Scare Monster, say
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), GameLoop2.GOAL_HIT_STUN + 1,
		"both stuns landed")
	for row in GameLoop2.goal_addons_for(_entry(inst)):
		assert_ne((row["status"] as StatusData).id, &"stun",
			"and neither put anything on the checklist")
	assert_false(GameLoop2.claim_enemy_bonus(inst, &"stun"), "so there is nothing to claim")

func test_a_scroll_fired_goal_hit_does_not_stun() -> void:
	# `record` false is the scroll/effect path: it deals the hit and changes nothing
	# about the game the player is in the middle of — including this.
	var inst: int = Fixtures.choose_solo(_tough()) ; _report()
	GameLoop2.fulfill(inst, false)
	assert_eq(int(_entry(inst).get("health", -1)), 1, "the hit still landed")
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), 0, "but nothing was reported, so nothing is held")

func test_a_goal_hit_stun_survives_a_save() -> void:
	var real: GoalEnemyData = _catalog_enemy()
	if real == null:
		pending("the run did not reach this case (real == null)")
		return
	var inst: int = Fixtures.choose_solo(real)
	GameLoop2.stun(inst, GameLoop2.GOAL_HIT_STUN)
	GameLoop2.stun(inst)
	GameLoop2.restore(GameLoop2.serialize())
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), GameLoop2.GOAL_HIT_STUN + 1)

# A save written while Stun still split its stacks into paid and quiet ones carries
# a `quiet_stun` field. It is not read back — and so is not a stray body key either.
func test_an_old_saves_quiet_stun_field_is_dropped() -> void:
	var real: GoalEnemyData = _catalog_enemy()
	if real == null:
		pending("the run did not reach this case (real == null)")
		return
	var inst: int = Fixtures.choose_solo(real)
	GameLoop2.stun(inst, GameLoop2.GOAL_HIT_STUN)
	var blob: Dictionary = GameLoop2.serialize()
	for body in blob.get("stack", []):
		body["quiet_stun"] = GameLoop2.GOAL_HIT_STUN
	GameLoop2.restore(blob)
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), GameLoop2.GOAL_HIT_STUN, "the stun loads")
	assert_false(_entry(inst).has("quiet_stun"), "and the old field does not")

func test_a_save_from_the_staggered_era_loads_its_survivors_stunned() -> void:
	var real: GoalEnemyData = _catalog_enemy()
	if real == null:
		pending("the run did not reach this case (real == null)")
		return
	var inst: int = Fixtures.choose_solo(real)
	var blob: Dictionary = GameLoop2.serialize()
	blob["staggered_this_game"] = [inst]
	GameLoop2.restore(blob)
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), GameLoop2.GOAL_HIT_STUN,
		"a body the old build held for the game loads held")

# --- stun (§4.1 / §7.2) ---------------------------------------------------

func test_stun_skips_the_next_attack_only() -> void:
	var a: int = Fixtures.choose_solo(_enemy(2)) ; GameLoop2.beat_game(false)  # spawn col
	_march_to_front(a)
	assert_eq(Fixtures.col_of(a), 1)
	GameLoop2.stun(a)                                         # freeze its first strike
	_turn()                                                  # A stunned, holds fire
	assert_eq(GameState.hp, 10, "stun skips A's first strike")
	_turn()                                                  # A strikes now
	assert_eq(GameState.hp, 8)

# --- push (Manager's verb, §7.2) ------------------------------------------

func test_push_shoves_the_enemy_back_a_column_and_spends_a_charge() -> void:
	GameState.push = 1
	var a: int = Fixtures.choose_solo(_enemy(2)) ; GameLoop2.beat_game(false)  # spawn col
	_march_to_front(a)
	assert_eq(Fixtures.col_of(a), 1)
	assert_true(GameLoop2.push(a), "push a front-line enemy back a column")
	assert_eq(GameState.push, 0, "push is spent")
	assert_eq(Fixtures.col_of(a), 2, "shoved from the front back to column 2")
	_turn()                                                  # A closes back to col 1, no strike
	assert_eq(GameState.hp, 10, "the pushed enemy is out of melee this game")
	_turn()                                                  # A strikes now
	assert_eq(GameState.hp, 8)

func test_push_needs_a_free_cell_behind_the_target() -> void:
	GameState.push = 3
	# Walk one enemy to the front, THEN pack the column behind it.
	var a: int = GameLoop2.spawn_to_stack(_enemy(0))
	_march_to_front(a)
	assert_eq(Fixtures.col_of(a), 1, "A is at the front")
	for i in range(GameLoop2.grid_rows()):
		GameLoop2.spawn_to_stack(_enemy(0))
	# Walk the fresh spawns up until they fill the column right behind A.
	while _count_in_col(2) < GameLoop2.grid_rows():
		_turn()
	assert_false(GameLoop2.can_push(a), "column 2 is packed — nowhere to shove A")
	assert_false(GameLoop2.push(a), "a blocked push fails")
	assert_eq(GameState.push, 3, "a blocked push spends nothing")
	assert_eq(Fixtures.col_of(a), 1, "A hasn't moved")

func test_push_fails_at_the_back_column() -> void:
	GameState.push = 1
	var a: int = GameLoop2.spawn_to_stack(_enemy(1))
	assert_eq(Fixtures.col_of(a), GameLoop2.spawn_col())
	assert_false(GameLoop2.can_push(a), "already as far back as the grid goes")
	assert_false(GameLoop2.push(a))
	assert_eq(GameState.push, 1, "the charge is kept")

# --- push: the other three directions --------------------------------------
#
# A push moves one body one cell in any cardinal direction. BACK is the default
# (and what every pre-existing caller means); UP / DOWN are the only lane change
# on the board, since enemies never change lanes on their own; FORWARD is legal
# and the player's own business.

func test_push_can_move_an_enemy_across_a_lane() -> void:
	GameState.push = 2
	var a: int = GameLoop2.spawn_to_stack(_enemy(1))
	var row: int = _row_of(a)
	# Whichever way there is board to move in — a spawn can land in row 0.
	var dir: Vector2i = GameLoop2.PUSH_DOWN if row + 1 < GameLoop2.grid_rows() else GameLoop2.PUSH_UP
	var col: int = Fixtures.col_of(a)
	assert_true(GameLoop2.can_push(a, dir), "there is a free lane beside it")
	assert_true(GameLoop2.push(a, dir), "the shove lands")
	assert_eq(_row_of(a), row + dir.y, "it changed lane")
	assert_eq(Fixtures.col_of(a), col, "and kept its distance")
	assert_eq(GameState.push, 1, "one charge per shove, whatever the direction")

func test_push_can_shove_an_enemy_forward() -> void:
	GameState.push = 1
	var a: int = GameLoop2.spawn_to_stack(_enemy(1))
	var col: int = Fixtures.col_of(a)
	assert_true(GameLoop2.can_push(a, GameLoop2.PUSH_FORWARD),
		"nothing stands between a lone spawn and the player")
	assert_true(GameLoop2.push(a, GameLoop2.PUSH_FORWARD))
	assert_eq(Fixtures.col_of(a), col - 1, "a forward shove hands it a free step toward you")

func test_a_push_off_the_edge_of_the_board_is_refused() -> void:
	GameState.push = 1
	var a: int = GameLoop2.spawn_to_stack(_enemy(1))
	# Walk it to the top lane, then try to keep going.
	while _row_of(a) > 0:
		assert_true(GameLoop2.push(a, GameLoop2.PUSH_UP), "room while there are lanes left")
		GameState.push = 1
	assert_eq(_row_of(a), 0, "it is in the top lane")
	assert_false(GameLoop2.can_push(a, GameLoop2.PUSH_UP), "there is no lane above row 0")
	assert_false(GameLoop2.push(a, GameLoop2.PUSH_UP), "and the shove is refused")
	assert_eq(GameState.push, 1, "a refused shove spends nothing")

func test_push_directions_lists_exactly_what_is_legal() -> void:
	GameState.push = 1
	var a: int = GameLoop2.spawn_to_stack(_enemy(1))
	var dirs: Array = GameLoop2.push_directions(a)
	assert_false(dirs.has(GameLoop2.PUSH_BACK),
		"a body on the spawn column has nothing behind it")
	assert_true(dirs.has(GameLoop2.PUSH_FORWARD), "but it can be shoved closer")
	for dir in dirs:
		assert_true(GameLoop2.can_push(a, dir),
			"every offered direction is one can_push agrees to (%s)" % str(dir))
	for dir in GameLoop2.PUSH_DIRECTIONS:
		if not dirs.has(dir):
			assert_false(GameLoop2.can_push(a, dir),
				"and every direction left off is one it refuses (%s)" % str(dir))

func test_an_unknown_direction_is_not_a_push() -> void:
	GameState.push = 1
	var a: int = GameLoop2.spawn_to_stack(_enemy(1))
	assert_false(GameLoop2.can_push(a, Vector2i(1, 1)), "diagonals are not cardinal")
	assert_false(GameLoop2.push(a, Vector2i(2, 0)), "and neither is a two-cell shove")
	assert_eq(GameState.push, 1, "nothing is spent on a direction that isn't one")

func test_push_defaults_to_back_for_the_callers_that_predate_directions() -> void:
	GameState.push = 1
	var a: int = Fixtures.choose_solo(_enemy(2)) ; GameLoop2.beat_game(false)
	_march_to_front(a)
	var col: int = Fixtures.col_of(a)
	var row: int = _row_of(a)
	assert_true(GameLoop2.push(a), "no direction given")
	assert_eq(Fixtures.col_of(a), col + 1, "means back, as it always did")
	assert_eq(_row_of(a), row, "and stays in its lane")

func test_push_requires_a_charge() -> void:
	GameState.push = 0
	var a: int = Fixtures.choose_solo(_enemy(2)) ; GameLoop2.beat_game(false)  # spawn col
	_march_to_front(a)
	assert_false(GameLoop2.push(a), "no push without a charge")
	assert_eq(Fixtures.col_of(a), 1, "an un-pushed enemy holds its ground")
	_turn()                                                  # A strikes on schedule
	assert_eq(GameState.hp, 8, "an un-pushed enemy strikes on schedule")

# --- the chest the report owes (§8.2) --------------------------------------
#
# A body pays LOOT where it fell and banks CHEST POINTS for the report. These are
# about the second half: what a kill is worth in relics, and the gate the payout
# sits behind.

# A synthetic enemy of a named difficulty, since what a body is worth is its own
# authored tier rather than the one the run has climbed to.
func _tiered(tier: int, boss := false) -> GoalEnemyData:
	var e: GoalEnemyData = _enemy(1, boss)
	e.difficulty = tier
	return e

func test_a_body_is_worth_its_own_difficulty_in_chest_points() -> void:
	assert_eq(GameLoop2.chest_points_for(_tiered(GoalEnemyData.Difficulty.LOW)), 1)
	assert_eq(GameLoop2.chest_points_for(_tiered(GoalEnemyData.Difficulty.MEDIUM)), 2)
	assert_eq(GameLoop2.chest_points_for(_tiered(GoalEnemyData.Difficulty.HIGH)), 3)
	assert_eq(GameLoop2.chest_points_for(_tiered(GoalEnemyData.Difficulty.INSANE)), 4)
	assert_eq(GameLoop2.chest_points_for(_tiered(GoalEnemyData.Difficulty.INSANE, true)), 0,
		"a boss banks a chest of its own instead of feeding this pool")
	assert_eq(GameLoop2.chest_points_for(null), 0)

func test_defeating_a_body_banks_its_points() -> void:
	var inst: int = Fixtures.choose_solo(_tiered(GoalEnemyData.Difficulty.HIGH))
	GameLoop2.beat_game(false, [inst])
	assert_eq(GameLoop2.chest_points, 3, "a High body is three points")

func test_a_beaten_game_is_worth_one_point_on_its_own() -> void:
	var chests: Array = GameLoop2.claim_chests(true)
	assert_eq(chests.size(), 1, "beating a game pays a chest even with nothing killed")
	assert_eq(int((chests[0] as Dictionary)["points"]), 1, "one point — a Small chest")
	var sizes: Array = Data.chest_reward_sizes(1)
	assert_eq(sizes.size(), 1)
	assert_eq(int(sizes[0]), int(Data.ChestSize.SMALL))

func test_the_kills_make_that_one_chest_bigger() -> void:
	var inst: int = Fixtures.choose_solo(_tiered(GoalEnemyData.Difficulty.MEDIUM))
	GameLoop2.beat_game(false, [inst])
	var chests: Array = GameLoop2.claim_chests(true)
	assert_eq(chests.size(), 1, "still one chest")
	assert_eq(int((chests[0] as Dictionary)["points"]), 3, "1 for the win + 2 for a Medium body")
	var sizes: Array = Data.chest_reward_sizes(3)
	assert_eq(sizes.size(), 1, "one chest, not three")
	assert_eq(int(sizes[0]), int(Data.ChestSize.LARGE),
		"which is a Large one rather than three Smalls")

func test_points_past_a_huge_split_into_a_second_chest() -> void:
	# The ladder is the same one every scaling payout in the game walks, so this is
	# the rule that keeps a heavy evening paying instead of running off the end.
	var five: Array = Data.chest_reward_sizes(5)
	assert_eq(five.size(), 2, "five points is a Huge and a Small")
	assert_eq(int(five[0]), int(Data.ChestSize.HUGE))
	assert_eq(int(five[1]), int(Data.ChestSize.SMALL))
	var ten: Array = Data.chest_reward_sizes(10)
	assert_eq(ten.size(), 3, "and ten is two Huges and a Medium")
	assert_eq(int(ten[2]), int(Data.ChestSize.MEDIUM))

func test_a_game_you_did_not_beat_pays_no_chest() -> void:
	var inst: int = Fixtures.choose_solo(_tiered(GoalEnemyData.Difficulty.INSANE))
	GameLoop2.beat_game(false, [inst])
	assert_eq(GameLoop2.chest_points, 4, "the kill banked its points")
	assert_true(GameLoop2.claim_chests(false).is_empty(),
		"but a report that missed the goal buys no chest with them")
	assert_eq(GameLoop2.chest_points, 0, "and the pool is spent either way")

func test_a_boss_banks_a_chest_of_its_own() -> void:
	var inst: int = Fixtures.choose_solo(_tiered(GoalEnemyData.Difficulty.LOW, true))
	GameLoop2.beat_game(false, [inst])
	assert_eq(GameLoop2.chest_points, 0, "nothing in the kill pool")
	assert_eq(GameLoop2.boss_chests.size(), 1, "a chest of its own instead")
	var chests: Array = GameLoop2.claim_chests(false)
	assert_eq(chests.size(), 1, "and it is paid even for a game you did not beat")
	assert_true(bool((chests[0] as Dictionary)["boss"]), "rolled from the boss pool")
	assert_eq(int((chests[0] as Dictionary)["points"]), 1, "worth a Small chest, before There's Options")

func test_two_bosses_are_two_chests_rather_than_one_bigger_one() -> void:
	GameLoop2.boss_chests = [1, 1]
	var chests: Array = GameLoop2.claim_chests(false)
	assert_eq(chests.size(), 2, "two Small chests stay two Small chests")

func test_the_banked_chest_survives_a_save() -> void:
	GameLoop2.chest_points = 6
	GameLoop2.boss_chests = [2]
	var saved: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	assert_eq(GameLoop2.chest_points, 0, "reset cleared the pool")
	GameLoop2.restore(saved)
	assert_eq(GameLoop2.chest_points, 6, "and the save put back what the report still owes")
	assert_eq(GameLoop2.boss_chests.size(), 1)
	assert_eq(int(GameLoop2.boss_chests[0]), 2)

func test_taking_back_a_lost_run_un_banks_what_the_turn_earned() -> void:
	Fixtures.choose_solo(_tiered(GoalEnemyData.Difficulty.HIGH))
	GameLoop2.chest_points = 3
	GameLoop2.log_attempt()
	# Whatever the turn banked — here, stood in for, since what a lost run's turn
	# can kill is board-dependent — the undo has to put the pool back as it was.
	GameLoop2.chest_points += 99
	assert_eq(GameLoop2.undo_attempt(), "turn", "the tick is taken back")
	assert_eq(GameLoop2.chest_points, 3,
		"an undone turn cannot mint chest points out of a fight that no longer happened")

# --- bomb (§4 / §7.1) -----------------------------------------------------

func test_bomb_removes_normal_enemy_without_drop() -> void:
	var points_before: int = GameLoop2.chest_points
	GameState.bombs = 1
	var a: int = Fixtures.choose_solo(_enemy(2)) ; GameLoop2.beat_game(false)
	assert_true(GameLoop2.bomb(a))
	assert_eq(GameLoop2.stack_size(), 0)
	assert_eq(GameState.bombs, 0, "bomb is spent")
	assert_eq(GameLoop2.chest_points, points_before,
		"bombing drops nothing, and banks no chest points either")

func test_bomb_cannot_kill_a_boss() -> void:
	# A boss IS a legal target (that's how Sticky Bombs reaches one) — it just
	# takes none of the damage, so the charge goes and the boss stays.
	GameState.bombs = 1
	var b: int = Fixtures.choose_solo(_enemy(3, true)) ; GameLoop2.beat_game(false)
	assert_true(GameLoop2.bomb(b), "a boss can be bombed")
	assert_eq(GameLoop2.stack_size(), 1, "the boss shrugs off the blast")
	assert_eq(GameState.bombs, 0, "the charge is spent either way")

func test_bomb_only_deals_one_damage() -> void:
	# Normal enemies have Health 1, so one bomb clears one — but an Alien-Baby
	# buffed two-Health enemy survives its first (docs §4: bombs deal 1 damage).
	GameState.bombs = 2
	var e: GoalEnemyData = _enemy(2)
	e.health = 2
	var a: int = Fixtures.choose_solo(e) ; GameLoop2.beat_game(false)
	assert_true(GameLoop2.bomb(a))
	assert_eq(GameLoop2.stack_size(), 1, "a two-Health enemy survives one bomb")
	assert_true(GameLoop2.bomb(a))
	assert_eq(GameLoop2.stack_size(), 0, "the second bomb finishes it")

func test_bomb_requires_a_charge() -> void:
	GameState.bombs = 0
	var a: int = Fixtures.choose_solo(_enemy(2)) ; GameLoop2.beat_game(false)
	assert_false(GameLoop2.bomb(a))
	assert_eq(GameLoop2.stack_size(), 1)

func test_bomb_fires_the_bomb_used_trigger_once() -> void:
	# Blood Bombs hangs +1 Health here, so the hook must fire once per BOMB, not
	# once per body the blast touched.
	watch_signals(TriggerBus)
	GameState.bombs = 1
	var a: int = Fixtures.choose_solo(_enemy(2)) ; GameLoop2.beat_game(false)
	assert_true(GameLoop2.bomb(a))
	assert_signal_emit_count(TriggerBus, "bomb_used", 1)

# --- bomb-modifying items (§8) --------------------------------------------

# STICKY BOMBS STUNS THROUGH THE GROUND NOW (§13.2, §17). It used to set the
# ad-hoc `bomb_stun` flag; its card says "Bombs Apply the Web Tile", and Web is
# what applies Stun. The outcome the player sees is unchanged — a boss that
# survives the blast loses its turn — and the route is the tile layer, which is
# how every other piece of content reaches a status.
func test_sticky_bombs_stun_what_the_blast_cannot_kill() -> void:
	GameState.add_item(Data.get_item2(&"sticky_bombs"))
	GameState.bombs = 1
	var b: int = Fixtures.choose_solo(_enemy(3, true)) ; GameLoop2.beat_game(false)
	assert_true(GameLoop2.bomb(b))
	var entry: Dictionary = _entry(b)
	assert_eq(GameLoop2.entry_status_stacks(entry, &"stun"), 1,
		"the boss survives the blast and the Web under it stuns it")
	assert_true(GameLoop2.is_stunned(entry), "which is a turn it does not get")

# Park a 1x1 enemy on an exact cell, so a blast-shape assertion doesn't depend on
# where the random spawn rows happened to put things.
func _park(row: int, col: int) -> int:
	var inst: int = GameLoop2.spawn_to_stack(_enemy(1))
	var entry: Dictionary = _entry(inst)
	entry["row"] = row
	entry["col"] = col
	return inst

# BRIMSTONE'S RAYS STUN (§4): the target takes the bomb's point as ever, and every
# body down its row and column takes 1 Stun instead of the damage.
func test_brimstone_bombs_stun_the_row_and_column() -> void:
	GameState.add_item(Data.get_item2(&"brimstone_bombs"))
	GameState.bombs = 1
	var a: int = _park(0, 1)          # the target
	var same_row: int = _park(0, 3)
	var same_col: int = _park(2, 1)
	var neither: int = _park(2, 3)
	assert_true(GameLoop2.bomb(a))
	assert_eq(Fixtures.col_of(a), -1, "the target still dies")
	assert_eq(Fixtures.col_of(same_row), 3, "a body down its row is not damaged…")
	assert_eq(GameLoop2.stun_stacks(_entry(same_row)), 1, "…it is stunned")
	assert_eq(GameLoop2.stun_stacks(_entry(same_col)), 1, "and so is one down its column")
	assert_eq(GameLoop2.stun_stacks(_entry(neither)), 0, "a body off both lines is untouched")
	assert_eq(GameState.bombs, 0, "still just the one charge")
	assert_false(GameLoop2.last_strike.is_empty(), "and the board is told where it went")

func test_brimstone_stuns_a_boss_its_rays_cross() -> void:
	GameState.add_item(Data.get_item2(&"brimstone_bombs"))
	GameState.bombs = 1
	var a: int = _park(0, 1)
	var boss: int = GameLoop2.spawn_to_stack(_enemy(3, true))
	_entry(boss)["row"] = 0
	_entry(boss)["col"] = 3
	assert_true(GameLoop2.bomb(a))
	assert_eq(GameLoop2.stun_stacks(_entry(boss)), 1,
		"a boss shrugs off a bomb's damage, not Brimstone's stun")

func test_a_plain_bomb_only_hits_its_target() -> void:
	GameState.bombs = 1
	var a: int = _park(0, 1)
	var same_row: int = _park(0, 3)
	assert_true(GameLoop2.bomb(a))
	assert_eq(Fixtures.col_of(a), -1)
	assert_eq(Fixtures.col_of(same_row), 3, "without Brimstone the blast is one body")

# BARRICADE IS A PASSIVE CARD NOW (docs/loot-passives.md §8): it banks every game's
# leftovers for as long as it sits in the pack, read through the same
# `banks_shields()` this always went through.
func test_barricade_banks_unspent_shields() -> void:
	GameState.shields = 4
	var _a: int = Fixtures.choose_solo(_enemy(1))
	GameLoop2.beat_game(true)
	assert_eq(GameState.shields, 0, "shields normally expire with the game")
	assert_eq(GameState.bonus_shields, 0, "and bank into nothing")
	GameLoop2.reset()
	GameState.add_card_loot(&"barricade")
	GameState.shields = 4
	var _b: int = Fixtures.choose_solo(_enemy(1))
	GameLoop2.beat_game(true)
	# Banked, not kept (§4.3): the per-game pool still empties, and what was in it
	# lands in the pool that does not expire — which is also the pool spent LAST,
	# so a banked shield outlives the game after next as well.
	assert_eq(GameState.shields, 0, "the game's own tries still end with it")
	assert_eq(GameState.bonus_shields, 4, "Barricade banks them into the pool that stays")

func test_a_held_barricade_banks_every_game_until_it_leaves_the_pack() -> void:
	GameState.add_card_loot(&"barricade")
	GameState.shields = 3
	var _a: int = Fixtures.choose_solo(_enemy(1))
	GameLoop2.beat_game(true)
	assert_eq(GameState.bonus_shields, 3, "the first game's leftovers bank")
	GameLoop2.reset()
	GameState.shields = 2
	var _b: int = Fixtures.choose_solo(_enemy(1))
	GameLoop2.beat_game(true)
	assert_eq(GameState.bonus_shields, 5, "and so do the next game's — it is held, not spent")
	GameState.discard_loot_at(0)
	GameLoop2.reset()
	GameState.shields = 4
	var _c: int = Fixtures.choose_solo(_enemy(1))
	GameLoop2.beat_game(true)
	assert_eq(GameState.bonus_shields, 5, "binned, the next game banks nothing")

# --- Mine-r Construction: the board grows (§7.3) --------------------------

func _minor() -> ItemData:
	return Data.get_item2(&"mine_r_construction")

func test_the_board_is_four_by_four_until_something_grows_it() -> void:
	assert_eq(GameLoop2.grid_cols(), 4)
	assert_eq(GameLoop2.grid_rows(), 4)
	assert_eq(GameLoop2.spawn_col(), 4, "the back column is the last one")
	assert_eq(GameLoop2.offgrid_col(), 5, "and the queue waits one past it")

func test_mine_r_construction_adds_a_column_and_a_row() -> void:
	GameState.add_item(_minor())
	assert_eq(GameLoop2.grid_cols(), 5, "one more column of distance to cross")
	assert_eq(GameLoop2.grid_rows(), 5, "and one more lane to stand in")
	assert_eq(GameLoop2.offgrid_col(), 6, "the queue moves out with the edge")

func test_copies_of_mine_r_construction_stack() -> void:
	GameState.add_item(_minor())
	GameState.add_item(_minor())
	assert_eq(GameLoop2.grid_cols(), 6)
	assert_eq(GameLoop2.grid_rows(), 6)

func test_losing_mine_r_construction_takes_the_column_back() -> void:
	var inst: ItemData = GameState.add_item(_minor())
	GameState.remove_item(inst)
	assert_eq(GameLoop2.grid_cols(), 4)
	assert_eq(GameLoop2.grid_rows(), 4)

# The board's size is asked per cell, so its item counts are kept under the
# inventory's hash (GameState._grid_item_counts). Whatever changes the inventory,
# through GameState or straight onto the array, has to still move the board.
func test_the_board_follows_every_change_to_the_inventory() -> void:
	assert_eq(GameLoop2.grid_cols(), 4, "asked once, so the counts are kept")
	GameState.inventory.append(_minor())
	assert_eq(GameLoop2.grid_cols(), 5, "an append straight onto the array")
	var stretch := ItemData.new()
	stretch.grid_length_grow = true
	GameState.inventory.clear()
	GameState.inventory.append(stretch)
	assert_eq(GameLoop2.grid_cols(), 5, "the same count of a different item: a length, not a square")
	assert_eq(GameLoop2.grid_rows(), 4, "so no lane")
	GameState.inventory = [_minor(), _minor()]
	assert_eq(GameLoop2.grid_rows(), 6, "a reassigned inventory")
	GameState.inventory.remove_at(0)
	assert_eq(GameLoop2.grid_rows(), 5, "a removal")
	GameState.inventory.clear()
	assert_eq(GameLoop2.grid_cols(), 4)
	assert_eq(GameLoop2.grid_rows(), 4, "and back to the base board")

# A grower taken out, freed, and replaced in its slot by a plain piece: the new
# piece can come back at the freed one's address, which is all an array's hash
# sees of an object. The counts are kept with the pack they came from held, so
# the old piece is not freed while they stand (GameState._pack_memo).
func test_the_board_shrinks_when_a_grower_is_replaced_in_its_slot() -> void:
	for i in 10:
		GameState.inventory.append(_minor().duplicate())
		assert_eq(GameLoop2.grid_cols(), 5, "round %d: grown" % i)
		GameState.inventory.remove_at(GameState.inventory.size() - 1)
		GameState.inventory.append(ItemData.new())
		assert_eq(GameLoop2.grid_cols(), 4, "round %d: the plain piece in its place" % i)
		GameState.inventory.clear()

# FIRE LAID ACROSS A CROWDED BOARD READS THE BOARD'S SIZE ONCE A SQUARE, not once
# per body per square (the test bot, 10 Dec 2026). One body shoved onto a mine
# froze a run of 13,015 relics and 33 bodies for 15 s: the mine's Brimstone blast
# laid fire down its whole row and column, every mine that fire caught laid more,
# and each square asked all 33 bodies where they stood. The size comes from the
# pack, and reading it hashes the whole inventory, so here the pack is padded to
# 50,000 entries of one plain piece. A read per body per square made this 4.6 s;
# once a square it is about a tenth of a second.
func test_fire_laid_across_a_crowded_board_reads_its_size_once_a_square() -> void:
	for i in 10:
		GameState.inventory.append(_minor())
	var plain := ItemData.new()
	for i in 50000:
		GameState.inventory.append(plain)
	assert_eq(GameLoop2.grid_cols(), 14, "ten growers: a 14x14 board")
	for i in 30:
		GameLoop2.summon(_enemy(0), Vector2i(1 + i % 14, int(i / 14.0)))
	assert_eq(GameLoop2.stack.size(), 30)
	var open: Array = []
	for row in range(3, GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			open.append(Vector2i(c, row))
	var t0 := Time.get_ticks_msec()
	for cell in open:
		GameLoop2.apply_tile(cell, &"fire")
	var ms: int = Time.get_ticks_msec() - t0
	assert_eq(GameLoop2.tiles.size(), open.size(), "every open square burns")
	assert_lt(ms, 1500, "154 squares of fire past 30 bodies took %d ms" % ms)

# Loot dropped "anywhere" scans the whole board for a free square, and the scan
# read the board's height once a COLUMN, each a walk of the relics held (the test
# bot, 10 Dec 2026: one Pain dropped 196 pieces on a 111-column board). Read once a
# scan, and every piece still lands on a free square. A 104x104 board: 273 ms, and
# 2,352 ms reading it once a column.
func test_loot_dropped_anywhere_reads_the_board_size_once_a_scan() -> void:
	for i in 100:
		GameState.inventory.append(_minor())
	var plain := ItemData.new()
	for i in 50000:
		GameState.inventory.append(plain)
	for i in 30:
		GameLoop2.summon(_enemy(0), Vector2i(1 + i % 14, int(i / 14.0)))
	var taken: Dictionary = GameLoop2.occupancy()
	var t0 := Time.get_ticks_msec()
	for i in 100:
		var at: Vector2i = GameLoop2.drop_loot_anywhere({"type": "scroll", "rarity": "Common"})
		assert_ne(at, GameLoop2.OFF_FIELD, "there is room for piece %d" % i)
		assert_false(taken.has(at), "no piece lands under a body")
	var ms: int = Time.get_ticks_msec() - t0
	assert_eq(GameLoop2.drops.size(), 100, "a hundred pieces, a hundred squares")
	assert_true(GameLoop2.floor_has_room(), "the board still has room")
	assert_lt(ms, 1500, "100 drops on a crowded board took %d ms" % ms)

# Fire laid UNDER a body still burns it, with the size read once a square: the
# shortcut above must not stop a body being found where it stands.
func test_fire_laid_under_bodies_still_burns_each_one() -> void:
	GameState.add_item(_minor())
	var a: int = GameLoop2.summon(_enemy(0), Vector2i(1, 0))
	var b: int = GameLoop2.summon(_enemy(0), Vector2i(5, 4))
	GameLoop2.apply_tile(Vector2i(1, 0), &"fire")
	GameLoop2.apply_tile(Vector2i(5, 4), &"fire")
	GameLoop2.apply_tile(Vector2i(3, 2), &"fire")
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(a), &"burn"), 1)
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(b), &"burn"), 1,
		"the back corner of a grown board is still on it")

func test_a_grown_board_spawns_enemies_a_column_further_out() -> void:
	GameState.add_item(_minor())
	var a: int = Fixtures.choose_solo(_enemy(1))
	assert_eq(Fixtures.col_of(a), 5, "the new back column is where it walks on")

func test_growing_the_board_buys_a_game_of_distance() -> void:
	# The enemy already standing on the board keeps its column — the board grew
	# behind it, it did not get pushed back — so the gain is for what spawns next.
	var a: int = Fixtures.choose_solo(_enemy(1))
	assert_eq(Fixtures.col_of(a), 4)
	_report()                       # a is an ordinary follower now…
	_turn()                         # …and one lost run walks it a column in
	assert_eq(Fixtures.col_of(a), 3)
	GameState.add_item(_minor())
	assert_eq(Fixtures.col_of(a), 3, "the bodies on the board stay where they stand")
	var b: int = Fixtures.choose_solo(_enemy(1))
	assert_eq(Fixtures.col_of(b), 5, "the newcomer starts a column further out")

func test_the_queue_walks_onto_the_room_the_growth_made() -> void:
	# Pack the whole board, then one more: it has nowhere to stand and nothing it
	# can shove, so it waits off-grid.
	_pack_board()
	var waiting: int = GameLoop2.summon(_enemy(1))
	assert_eq(Fixtures.col_of(waiting), GameLoop2.offgrid_col(), "no lane left for it")
	assert_eq(GameLoop2.offgrid_count(), 1)
	GameState.add_item(_minor())
	assert_eq(GameLoop2.offgrid_count(), 0,
		"the new lane is somewhere to stand, so it walks straight on")
	assert_lte(Fixtures.col_of(waiting), GameLoop2.grid_cols(), "and it is on the board")

func test_shrinking_the_board_re_seats_a_body_it_no_longer_holds() -> void:
	var item: ItemData = GameState.add_item(_minor())
	var a: int = GameLoop2.spawn_to_stack(_enemy(1))
	assert_eq(Fixtures.col_of(a), 5, "standing on the column the item added")
	GameState.remove_item(item)
	assert_lte(Fixtures.col_of(a), GameLoop2.grid_cols(),
		"losing the item cannot leave it standing off the edge of the board")

# --- loss / run-over ------------------------------------------------------

func test_lethal_hit_ends_the_run() -> void:
	watch_signals(GameLoop2)
	GameState.hp = 2
	var a: int = Fixtures.choose_solo(_enemy(3)) ; GameLoop2.beat_game(false)  # spawn col
	_march_to_front(a)
	_turn()                                                       # 3 dmg -> dead
	assert_eq(GameState.hp, 0)
	assert_true(GameLoop2.run_over)
	assert_false(GameLoop2.won)
	assert_signal_emitted(GameLoop2, "run_lost")

func test_no_resolution_after_run_over() -> void:
	GameState.hp = 1
	var a: int = Fixtures.choose_solo(_enemy(5)) ; GameLoop2.beat_game(false)  # spawn col
	_march_to_front(a)
	_turn()                                                       # lethal
	assert_true(GameLoop2.run_over)
	var beaten_before: int = GameLoop2.games_beaten
	Fixtures.choose_solo(_enemy(5)) ; GameLoop2.beat_game(false)
	assert_eq(GameLoop2.games_beaten, beaten_before, "beat_game is a no-op after loss")

# --- win ------------------------------------------------------------------

func test_clear_amulet_wins() -> void:
	watch_signals(GameLoop2)
	Fixtures.choose_solo(_enemy(1))
	GameLoop2.clear_amulet()
	assert_true(GameLoop2.won)
	assert_true(GameLoop2.run_over)
	assert_false(GameLoop2.has_arrivals())
	# It takes NOTHING off the board. Winning at the Amulet used to defeat the body
	# standing there, back when that body was the game's own; whatever is standing
	# there now was already dealt with by the report that got us here, ticked or
	# not, exactly like every other enemy (GameLoop2.arrivals).
	assert_eq(GameLoop2.defeated_count, 0, "winning defeats nothing by itself")
	assert_eq(GameLoop2.stack_size(), 1, "the body stays where it was standing")
	assert_signal_emitted(GameLoop2, "run_won")

# --- spawn_to_stack (Scroll of Create Monster, §4.1) ----------------------

func test_spawn_to_stack_adds_a_following_enemy() -> void:
	var inst: int = GameLoop2.spawn_to_stack(_enemy(2))
	assert_gt(inst, 0)
	assert_eq(GameLoop2.stack_size(), 1)
	assert_eq(Fixtures.col_of(inst), GameLoop2.spawn_col(), "conjured at the back column")
	# Like any spawn, it closes in and only strikes once it reaches the front.
	_march_to_front(inst)
	assert_eq(Fixtures.col_of(inst), 1)
	assert_eq(GameState.hp, 10, "closing in costs nothing")
	_turn()                             # strikes for 2
	assert_eq(GameState.hp, 8, "the conjured enemy hits for 2 once at the front")

# EVERY SPAWN STARTS AT THE BACK (docs/wands-design.md §5.4). A conjured body,
# an end-of-game spawn and the capstone boss all land through `spawn_to_stack`,
# and a full spawn column is SHOVED to make room at the back rather than the body
# being dropped into whatever square is nearest — which could be the front line.
func test_a_spawn_with_its_column_full_still_lands_on_the_back_column() -> void:
	for _i in range(GameLoop2.grid_rows()):
		GameLoop2.summon(_enemy(0))
	assert_eq(GameLoop2.offgrid_count(), 0, "the spawn column is full and nobody is waiting")
	var spawned: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_gt(spawned, 0)
	assert_eq(Fixtures.col_of(spawned), GameLoop2.spawn_col(),
		"it shoves a lane and stands on the back column, never further forward")
	assert_eq(GameLoop2.offgrid_count(), 0)

# …and with room at the back it takes the back column, whatever else is free.
func test_a_spawn_takes_the_back_column_when_there_is_room() -> void:
	var spawned: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(Fixtures.col_of(spawned), GameLoop2.spawn_col(), "the back of the board")

# --- Strength on the board (Aggravate Monsters, §4.1 / §13.4) -------------

func test_strength_raises_a_bodys_damage_for_good() -> void:
	# The buff Aggravate Monsters hands out is a STATUS now, so it rides the body
	# and — unlike the run-wide bonus it replaced — never expires.
	var a: int = Fixtures.choose_solo(_enemy(1)) ; GameLoop2.beat_game(false)  # A(1) spawn col
	_march_to_front(a)
	GameLoop2.apply_status_to(a, &"strength", 2)                    # +2 on every hit
	assert_eq(GameLoop2.damage_per_lost_run(), 3, "1 base + 2 Strength at the front")
	_turn()                                                        # A hits 1+2=3
	assert_eq(GameState.hp, 7)
	_turn()                                                        # and again, for 3
	assert_eq(GameState.hp, 4, "the stack is still on it a game later")

# --- stacked-damage preview (HUD) -----------------------------------------

# Only the front column threatens damage next game; enemies still closing in do
# not count toward the "front line" preview.
func test_damage_per_lost_run_sums_the_front_column() -> void:
	var a: int = Fixtures.choose_solo(_enemy(2)) ; _report()
	var b: int = Fixtures.choose_solo(_enemy(3)) ; _report()
	# Placed by hand: a turn moves the WHOLE board, so there is no marching one
	# body to the front and leaving the other a column back.
	_entry(a)["col"] = 1
	_entry(b)["col"] = 2
	assert_eq(GameLoop2.damage_per_lost_run(), 2, "only A is at the front")
	_entry(b)["col"] = 1
	assert_eq(GameLoop2.damage_per_lost_run(), 5, "A and B both at the front")

# --- board verbs: Bash / Transmute (§4) ----------------------------------

func _find_game_with_type(type_val: GameData.GameType) -> GameData:
	for g in Data.all_games():
		if g is GameData and g.type == type_val:
			return g
	return null

func test_game_type_key_maps_type() -> void:
	var db: GameData = _find_game_with_type(GameData.GameType.DECKBUILDER)
	assert_not_null(db)
	assert_eq(String(GameLoop2.game_type_key(db)), "deckbuilder")
	var trad: GameData = _find_game_with_type(GameData.GameType.TRADITIONAL)
	assert_not_null(trad)
	assert_eq(String(GameLoop2.game_type_key(trad)), "traditional")

func test_bash_removes_game_and_spends_charge() -> void:
	GameState.bash = 1
	var g: GameData = Data.all_games()[0]
	assert_true(GameLoop2.bash_game(g.id))
	assert_true(GameLoop2.is_bashed(g.id))
	assert_eq(GameState.bash, 0)
	assert_false(GameLoop2.bash_game(g.id), "already bashed / no charge")

func test_bash_requires_charge() -> void:
	GameState.bash = 0
	var g: GameData = Data.all_games()[0]
	assert_false(GameLoop2.bash_game(g.id))
	assert_false(GameLoop2.is_bashed(g.id))

func test_transmute_returns_an_offgraph_game() -> void:
	GameState.transmute = 1
	var db: GameData = _find_game_with_type(GameData.GameType.DECKBUILDER)
	var repl: GameData = GameLoop2.transmute_game(db.id, [db.id])
	assert_not_null(repl, "an off-graph game exists")
	assert_ne(String(repl.id), String(db.id), "not the source game")
	assert_true(String(repl.id) in RunGraph.off_map_ids().map(func(i): return String(i)),
		"%s is off the map" % repl.display_name)
	assert_eq(GameState.transmute, 0, "a transmute charge is spent")

func test_transmute_excludes_connected_and_bashed() -> void:
	GameState.transmute = 5
	var db: GameData = _find_game_with_type(GameData.GameType.DECKBUILDER)
	var repl: GameData = GameLoop2.transmute_game(db.id, [db.id])
	# Feed the first result back as connected + bash it; a second transmute must
	# avoid both.
	GameLoop2.bashed.append(repl.id)
	var repl2: GameData = GameLoop2.transmute_game(db.id, [db.id, repl.id])
	assert_not_null(repl2)
	assert_ne(String(repl2.id), String(repl.id), "excludes the connected/bashed game")

func test_transmute_requires_charge() -> void:
	GameState.transmute = 0
	var g: GameData = Data.all_games()[0]
	assert_null(GameLoop2.transmute_game(g.id, []))

# --- a transmute crosses types ----------------------------------------------
#
# The type is not kept (docs/fracture-design.md §7.4): the off-map pool is small
# and lopsided by type, so a same-type roll repeated itself almost at once.

func test_transmute_reaches_more_than_one_type() -> void:
	# Flat across the off-map catalog, so over enough rolls a Deckbuilder (the
	# thinnest type off the map) must land on at least two different types.
	GameState.transmute = 40
	var db: GameData = _find_game_with_type(GameData.GameType.DECKBUILDER)
	var seen := {}
	for _i in range(40):
		var repl: GameData = GameLoop2.transmute_game(db.id, [db.id])
		if repl != null:
			seen[String(GameLoop2.game_type_key(repl))] = true
		GameLoop2.transmuted.clear()
	assert_gt(seen.size(), 1, "the roll spreads across types, got %s" % [seen.keys()])

# --- run start (loadout) --------------------------------------------------

func test_start_run_applies_isaac_loadout() -> void:
	GameLoop2.start_run(Data.get_character2(&"isaac"))
	assert_eq(GameState.max_hp, 6, "Isaac Health 6")
	assert_eq(GameState.hp, 6)
	assert_eq(GameState.bombs, 0, "a character starts with no verbs (docs/players-design.md §3)")
	assert_eq(GameState.shields, 0)
	assert_false(GameLoop2.run_over)
	assert_eq(GameLoop2.stack_size(), 0)
	var has_d6: bool = false
	for it in GameState.inventory:
		if it is ItemData and String(it.id) == "d6":
			has_d6 = true
	assert_true(has_d6, "Isaac starts holding the D6")

func test_start_run_applies_minas_health_and_no_verbs() -> void:
	# OFF THE RESOURCE, NOT OFF A LITERAL. What this test is about is that
	# `start_run` carries the character's OWN numbers onto the run — the health it
	# happens to be authored at is the sheet's business, and pinning it here made
	# the test fail on a balance pass that had nothing to do with start_run.
	# check_data_sync.py is what guards the sheet against data/.
	var mina: CharacterData = Data.get_character2(&"min")
	GameLoop2.start_run(mina)
	assert_eq(GameState.max_hp, mina.base_max_hp, "Minä's Health reaches the run")
	assert_eq(GameState.transmute, 0, "no starting verbs any more (docs/players-design.md §3)")

# --- scramble (§4) --------------------------------------------------------

func test_scramble_rerolls_current_and_spends_charge() -> void:
	GameState.scramble = 1
	var slime: GoalEnemyData = Data.get_goal_enemy(&"spike_slime_l")  # deckbuilder/low
	Fixtures.choose_solo(slime)
	var fresh: GoalEnemyData = GameLoop2.scramble()
	assert_not_null(fresh, "scramble returns a new enemy")
	assert_eq(String(fresh.game_type), "deckbuilder", "rerolled within the same type")
	assert_eq(fresh.tier_index(), slime.tier_index(), "and the same tier")
	assert_eq(GameState.scramble, 0, "a scramble charge is spent")
	assert_true(GameLoop2.has_arrivals())

func test_scramble_requires_current_and_charge() -> void:
	GameState.scramble = 0
	Fixtures.choose_solo(_enemy(2))
	assert_null(GameLoop2.scramble(), "no charge -> no reroll")
	GameState.scramble = 1
	GameLoop2.arrivals.clear()
	assert_null(GameLoop2.scramble(), "nothing arrived -> nothing to reroll")
	assert_eq(GameState.scramble, 1, "a failed scramble is not spent")

func test_choose_game_of_type_rolls_and_sets_current() -> void:
	var e: GoalEnemyData = GameLoop2.choose_game_of_type(&"action", GoalEnemyData.Difficulty.LOW)
	assert_not_null(e, "a roll returns an enemy")
	assert_eq(String(e.game_type), "action", "rolled an action-type enemy")
	assert_eq(e.tier_index(), 0, "rolled at the Low tier")
	assert_false(e.is_boss(), "a normal roll is not a boss")
	assert_true(GameLoop2.has_arrivals())

# --- enemy roll by type + tier (§7) --------------------------------------

func test_roll_enemy_matches_type_and_tier() -> void:
	var e: GoalEnemyData = GameLoop2.roll_enemy(&"deckbuilder", GoalEnemyData.Difficulty.LOW)
	assert_not_null(e)
	assert_eq(String(e.game_type), "deckbuilder")
	assert_eq(e.tier_index(), 0)

func test_roll_enemy_action_low_matches_type_and_tier() -> void:
	var e: GoalEnemyData = GameLoop2.roll_enemy(&"action", GoalEnemyData.Difficulty.LOW)
	assert_not_null(e)
	assert_eq(String(e.game_type), "action")
	assert_eq(e.tier_index(), 0)

func test_roll_enemy_traditional_matches_type_and_tier() -> void:
	# Traditional is the fourth type (the NetHack/Rogue roster); it used to have
	# no enemies at all and relied on the widened filter.
	var e: GoalEnemyData = GameLoop2.roll_enemy(&"traditional", GoalEnemyData.Difficulty.LOW)
	assert_not_null(e)
	assert_eq(String(e.game_type), "traditional")
	assert_eq(e.tier_index(), 0)

func test_roll_enemy_widens_when_the_tier_is_empty() -> void:
	# Nothing is authored at Traditional/Insane — the roll must still return an
	# enemy rather than null (widened filter).
	var e: GoalEnemyData = GameLoop2.roll_enemy(&"traditional", GoalEnemyData.Difficulty.INSANE)
	assert_not_null(e)
	assert_eq(String(e.game_type), "traditional", "widens on tier before type")

# --- the roll reflects the run's difficulty ---------------------------------
#
# The filter used to fall from "type + tier" straight to "type, ANY tier", which
# made the ladder decorative: a run at High drew Low bodies as readily as High
# ones the moment its type+tier bucket was thin. It steps DOWN the tiers now.

func test_a_high_run_draws_high_enemies_of_every_type() -> void:
	for typ in ["action", "deckbuilder", "strategy", "traditional"]:
		# Every type has something authored at High today; this is what says so, and
		# what says the roll actually reaches it.
		var stocked: bool = false
		for e in Data.all_goal_enemies():
			if e is GoalEnemyData and String(e.game_type) == typ \
					and e.tier_index() == GoalEnemyData.Difficulty.HIGH:
				stocked = true
				break
		assert_true(stocked, "%s has a High-tier body authored" % typ)
		for _i in range(25):
			var got: GoalEnemyData = GameLoop2.roll_enemy(
				StringName(typ), GoalEnemyData.Difficulty.HIGH)
			assert_eq(got.tier_index(), GoalEnemyData.Difficulty.HIGH,
				"a High run met %s at tier %d on a %s game" % [
					got.id, got.tier_index(), typ])

func test_an_insane_run_falls_to_high_not_to_low() -> void:
	# Nothing at all is authored at Insane in the goal-enemy pool, and the overworld
	# passes the run's own tier straight through — so Insane is the tier that used to
	# dump the roll into the type's whole roster.
	for _i in range(30):
		var e: GoalEnemyData = GameLoop2.roll_enemy(&"action", GoalEnemyData.Difficulty.INSANE)
		assert_eq(String(e.game_type), "action")
		assert_eq(e.tier_index(), GoalEnemyData.Difficulty.HIGH,
			"the nearest rung below Insane that has anything on it")

func test_the_roll_never_climbs_above_the_tier_it_was_asked_for() -> void:
	for _i in range(30):
		var e: GoalEnemyData = GameLoop2.roll_enemy(&"action", GoalEnemyData.Difficulty.LOW)
		assert_eq(e.tier_index(), GoalEnemyData.Difficulty.LOW,
			"a Low run is not handed something heavier than it asked for")

func test_the_escort_comes_out_of_the_tier_the_game_did() -> void:
	# §7.5: the escort is another body that could have been waiting at that game —
	# so it answers to the run's difficulty exactly as the game's own body does.
	for _i in range(25):
		var e: GoalEnemyData = GameLoop2.roll_second_body(&"action", GoalEnemyData.Difficulty.HIGH)
		assert_eq(e.tier_index(), GoalEnemyData.Difficulty.HIGH)

func test_roll_enemy_never_returns_a_boss() -> void:
	# The normal-enemy pool must exclude bosses (they roll from a separate pool).
	for i in range(20):
		var e: GoalEnemyData = GameLoop2.roll_enemy(&"", i % 3)
		assert_false(e.is_boss(), "%s is a boss and should not roll as a normal enemy" % e.id)

# --- bosses (§7.1) --------------------------------------------------------

func test_bosses_load_and_flag() -> void:
	assert_eq(Data.all_bosses().size(), Fixtures.tres_count("res://data/bosses2.0/"), "every bosses2.0 .tres loads")
	for b in Data.all_bosses():
		assert_true(b.is_boss(), "%s should be flagged boss" % b.id)

func test_time_eater_boss_fields() -> void:
	var b: GoalEnemyData = Data.get_boss(&"time_eater")
	assert_not_null(b)
	assert_true(b.is_boss())
	assert_eq(String(b.game_type), "deckbuilder")
	assert_eq(int(b.difficulty), int(GoalEnemyData.Difficulty.HIGH))
	assert_eq(b.damage, 7, "bosses hit above the 1-3 band")
	assert_eq(String(b.goal_type), "restriction")

func test_the_creator_is_insane_tier() -> void:
	var b: GoalEnemyData = Data.get_boss(&"the_creator")
	assert_eq(int(b.difficulty), int(GoalEnemyData.Difficulty.INSANE))
	assert_eq(b.tier_index(), 3)
	assert_eq(b.damage, 9)

func test_roll_boss_returns_a_boss() -> void:
	var b: GoalEnemyData = GameLoop2.roll_boss(&"", GoalEnemyData.Difficulty.HIGH)
	assert_not_null(b)
	assert_true(b.is_boss())
	assert_eq(b.tier_index(), 2)

func test_roll_boss_reaches_insane_tier() -> void:
	var b: GoalEnemyData = GameLoop2.roll_boss(&"strategy", GoalEnemyData.Difficulty.INSANE)
	assert_not_null(b)
	assert_eq(b.tier_index(), 3, "The Creator is the Insane-tier Strategy boss")

func test_real_boss_takes_no_bomb_damage() -> void:
	GameState.bombs = 3
	var b: GoalEnemyData = GameLoop2.roll_boss(&"", GoalEnemyData.Difficulty.HIGH)
	var inst: int = Fixtures.choose_solo(b)
	GameLoop2.beat_game(false)   # boss stacks
	assert_true(GameLoop2.bomb(inst), "a real boss is a legal bomb target")
	assert_eq(GameState.bombs, 2, "the charge is spent")
	assert_eq(GameLoop2.stack_size(), 1, "but the boss takes no damage from it")

# ---------------------------------------------------------------------------
# Amulet pressure: the end of a game stands up MORE BODIES the closer the run
# gets (§7.4) — and hands the board no turns at all
# ---------------------------------------------------------------------------

# Stand the run `hops` games from the Amulet over the real catalog, so
# pressure() resolves at a known rung of the ladder. Slay the Spire is the
# graph's biggest hub, so every distance 0..6 exists off it. Returns false if the
# catalog somehow can't supply that distance, so a thin graph fails as a skip
# rather than as a mystery.
func _stand_at_hops(hops: int) -> bool:
	var amulet: StringName = &"slay_the_spire"
	var dist: Dictionary = RunGraph.bfs_distances(amulet)
	if dist.is_empty():
		return false
	for gid in dist.keys():
		if int(dist[gid]) == hops:
			GameState.amulet_game_id = amulet
			GameState.current_game_id = gid
			return true
	return false

# Stand one follower straight on the front column and return its instance —
# summoned there rather than walked, because a setup report stood near the
# Amulet would stand the road's own bodies up beside it (§19.5).
func _stacked_at_front(dmg: int) -> int:
	return GameLoop2.summon(_enemy(dmg), Vector2i(1, 0))

func test_no_amulet_means_no_pressure_at_all() -> void:
	# Every headless setup starts with no amulet picked, and that has to read as
	# the calmest band.
	assert_eq(String(GameState.amulet_game_id), "", "no amulet in a bare run")
	assert_eq(GameLoop2.hops_to_amulet(), -1, "so there is no distance to it")
	assert_eq(GameLoop2.pressure(), 0, "and the road stands nobody up")

func test_the_ladder_reads_off_the_distance_to_the_amulet() -> void:
	for pair in [[6, 0], [5, 0], [4, 1], [3, 1], [2, 2], [1, 2], [0, 2]]:
		var hops: int = int(pair[0])
		if not _stand_at_hops(hops):
			continue
		assert_eq(GameLoop2.hops_to_amulet(), hops, "standing %d hops out" % hops)
		assert_eq(GameLoop2.pressure(), int(pair[1]),
			"%d hops from the Amulet stands up %d bodies a game" % [hops, int(pair[1])])

func test_the_ladder_is_pure_maths_without_a_graph() -> void:
	# The thresholds themselves, independent of any catalog: 5+ stands nobody up,
	# 3-4 one body, 2-0 two. Nothing between the rungs is left undefined.
	assert_eq(RunDifficulty.pressure_for_hops(99), 0)
	assert_eq(RunDifficulty.pressure_for_hops(5), 0)
	assert_eq(RunDifficulty.pressure_for_hops(4), 1, "4 hops is inside the middle band")
	assert_eq(RunDifficulty.pressure_for_hops(3), 1)
	assert_eq(RunDifficulty.pressure_for_hops(2), 2)
	assert_eq(RunDifficulty.pressure_for_hops(0), 2, "standing on it is the doorstep")
	assert_eq(RunDifficulty.pressure_for_hops(-1), 0, "unreachable reads as distant")
	assert_eq(RunDifficulty.MAX_PRESSURE, RunDifficulty.SPAWN_NEAR,
		"and the gauge draws a rung for every body the ladder can stand up")

func test_reporting_a_game_moves_nobody_out_in_the_wilds() -> void:
	var a: int = Fixtures.choose_solo(_enemy(2))
	GameLoop2.beat_game(false)                    # released as a follower
	Fixtures.choose_solo(_enemy(0))
	# Where `a` stands is read AFTER the pick, not before: the pick can roll a
	# second body that lands in `a`'s lane and shoves it on before choose_solo
	# takes that body off again (CI, 9 Nov 2026: `a` "walked" 4 -> 2 at the pick,
	# about one run in 200, and the report below was blamed for it). The report is
	# what this test is about.
	var col: int = Fixtures.col_of(a)
	# NOTHING OWED AT THE END OF THIS GAME (§19.5). A game where nothing went down
	# stands +1 body up as it ends, and where that body lands can SHOVE the lane
	# `a` is standing in — so "nobody walked" was only usually true, failing on the
	# runs whose spawn landed in front of it. One body down buys the tap off, the
	# same arrangement the screen tests use; out in the wilds that leaves nothing.
	GameLoop2.defeated_this_game = 1
	if int(GameLoop2.end_of_game_price()["bodies"]) > 0:
		pending("the run stands inside the Amulet's pressure, so a body is owed regardless")
		return
	var before: int = GameState.hp
	var res: Dictionary = GameLoop2.beat_game(false)
	assert_eq(int(res.get("turns", 0)), 0, "the end of the game gave them nothing")
	assert_eq(Fixtures.col_of(a), col, "so nobody walked")
	assert_eq(GameState.hp, before, "and nobody swung")

# THE EXTRA TURNS ARE RETIRED. The doorstep used to hand the board two free
# turns for every game reported there; it stands bodies up instead, and a front-
# liner that is already in your face does not swing for a game handed in.
func test_on_the_doorstep_a_report_still_moves_nobody() -> void:
	if not _stand_at_hops(1):
		pending("this run could not be stood the required distance from the Amulet")
		return
	var inst: int = _stacked_at_front(1)
	assert_eq(GameLoop2.pressure(), 2, "the doorstep is the top of the ladder")
	GameState.hp = 10
	GameState.shields = 0
	GameState.bonus_shields = 0
	var res: Dictionary = GameLoop2.beat_game(false)
	assert_eq(int(res.get("turns", -1)), 0, "a report is no turn, wherever you stand")
	assert_eq(GameState.hp, 10, "so the front line never swings for it")
	assert_eq(Fixtures.col_of(inst), 1, "and nobody moves")


func test_the_board_is_snapshotted_once_per_turn() -> void:
	# A lost run's turn, seen from the frame the view replays: the enemy stands on
	# the back column the moment its game is chosen and walks one column per tick.
	var inst: int = Fixtures.choose_solo(_enemy(1))
	var col: int = Fixtures.col_of(inst)
	GameLoop2.log_attempt()
	var frames: Array = GameLoop2.last_attempt_turn.get("turn_frames", [])
	assert_eq(frames.size(), 1, "one frame per turn, so the view can replay it")
	assert_eq(int((frames[0] as Dictionary)[inst].x), col - 1, "and it is one step on")

# --- stun and goal-fulfilment under the new pace ---------------------------

func test_a_stun_costs_one_lost_run_even_on_the_doorstep() -> void:
	# Nothing but a lost run moves the board now, so a stun is worth one of them
	# wherever on the road you stand.
	if not _stand_at_hops(1):
		pending("this run could not be stood the required distance from the Amulet")
		return
	var inst: int = _stacked_at_front(1)
	GameLoop2.stun(inst)
	GameState.hp = 10
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameLoop2.beat_game(false)
	assert_eq(GameState.hp, 10, "a report is no turn, so the stun is not even touched")
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), 1, "and it is still waiting")
	_turn()
	assert_eq(GameState.hp, 10, "the lost run's turn is the one it eats")
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), 0, "and it ticks off with that turn")

func test_a_stun_still_costs_a_whole_lost_run_out_in_the_wilds() -> void:
	if not _stand_at_hops(6):
		pending("this run could not be stood the required distance from the Amulet")
		return
	var inst: int = _stacked_at_front(3)
	GameLoop2.stun(inst)
	GameState.hp = 10
	GameState.shields = 0
	GameState.bonus_shields = 0
	_turn()
	assert_eq(GameState.hp, 10, "one turn per lost run means one stun is the whole tick")
	_turn()
	assert_eq(GameState.hp, 7, "and the next one lands")

func test_fulfilling_a_goal_holds_its_fire_for_every_turn() -> void:
	if not _stand_at_hops(1):
		pending("this run could not be stood the required distance from the Amulet")
		return
	# A two-Health enemy survives the fulfilment hit, so it is still standing to
	# (not) attack — the only case where "one turn or all of them" is visible.
	var tough: GoalEnemyData = _enemy(3)
	tough.health = 2
	var inst: int = Fixtures.choose_solo(tough)
	_report()
	_march_to_front(inst)
	GameState.hp = 10
	var res: Dictionary = GameLoop2.beat_game(false, [inst])
	assert_eq(int(_entry(inst).get("health", -1)), 1, "the fulfilment took one Health")
	assert_eq(GameState.hp, 10, "and it was engaged all game, so it never swings")
	for a in res["attacks"]:
		if int((a as Dictionary).get("instance", 0)) == inst:
			assert_true((a as Dictionary).get("stunned", false),
				"every turn is logged as held, not as a hit")
	# …and it is stunned for the goal hit it lived through (§7.2), so the next
	# game's first lost runs are held too. Asked of the body rather than of your
	# Health: this close to the Amulet the report stands new bodies up (§19.5).
	assert_eq(GameLoop2.stun_stacks(_entry(inst)), GameLoop2.GOAL_HIT_STUN,
		"the goal hit's stun is still owed")

# --- what the HUD promises matches what lands ------------------------------

func test_attacks_in_turns_counts_walking_and_stun_against_the_turns() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(2)) ; _report()
	_march_to_front(inst)
	var entry: Dictionary = _entry(inst)
	# The default is ONE turn: what a lost run buys (§3.2), which is what the
	# board's badges are read against now.
	assert_eq(GameLoop2.attacks_in_turns(entry), 1, "on the front line it swings")
	GameLoop2.apply_status_to(inst, &"stun", 1)
	assert_eq(GameLoop2.attacks_in_turns(entry), 0, "a stun spends the turn")
	GameLoop2.remove_enemy_status(inst, &"stun", 1)
	entry["col"] = 3
	assert_eq(GameLoop2.attacks_in_turns(entry), 0, "two columns back, the turn is walking")
	# Across MORE turns the same maths keeps counting: the walking comes off first.
	assert_eq(GameLoop2.attacks_in_turns(entry, 3), 1,
		"three turns is two of walking and one swing")
	assert_eq(GameLoop2.attacks_in_turns(entry, 2), 0, "two is walking and nothing else")

func test_the_damage_promised_is_the_damage_taken() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(2)) ; _report()
	_march_to_front(inst)
	var promised: int = GameLoop2.damage_per_lost_run()
	assert_eq(promised, 2, "one turn of a 2-damage enemy")
	# Room to take all of it: set_hp clamps to max_hp, so a headroom-less pool
	# would swallow hits and make the comparison meaningless.
	GameState.max_hp = 20
	GameState.hp = 20
	GameState.shields = 0
	GameState.bonus_shields = 0
	_turn()
	assert_eq(20 - GameState.hp, promised,
		"the board's number for the next lost run is what actually lands")

func test_lost_runs_until_strike_counts_the_walking() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(1))
	_report()                                  # stacks at the back column
	var entry: Dictionary = _entry(inst)
	entry["col"] = 4                           # three columns of walking to do
	assert_eq(GameLoop2.lost_runs_until_strike(entry), 3,
		"three columns is three lost runs of walking")
	assert_eq(GameLoop2.attacks_in_turns(entry), 0, "and no swing in the next one")
	entry["col"] = 1
	assert_eq(GameLoop2.lost_runs_until_strike(entry), 0, "at the front it is already on you")
	assert_eq(GameLoop2.attacks_in_turns(entry), 1)
	GameLoop2.apply_status_to(inst, &"stun", 2)
	assert_eq(GameLoop2.lost_runs_until_strike(entry), 2, "a stun is walking by another name")

# ---------------------------------------------------------------------------
# The battlefield grows with the difficulty tier (§7.3)
# ---------------------------------------------------------------------------

func test_the_board_gains_a_column_and_a_row_per_tier() -> void:
	for tier in range(4):
		GameState.spawn_events = tier * RunDifficulty.GAMES_PER_TIER
		assert_eq(RunDifficulty.current_tier(), tier, "tier %d" % tier)
		assert_eq(GameLoop2.grid_cols(), GameLoop2.BASE_GRID_COLS + tier,
			"%s widens the board to %d columns" % [RunDifficulty.tier_name(tier),
				GameLoop2.BASE_GRID_COLS + tier])
		assert_eq(GameLoop2.grid_rows(), GameLoop2.BASE_GRID_ROWS + tier,
			"and to %d rows — both dimensions, not just the distance" % [
				GameLoop2.BASE_GRID_ROWS + tier])

func test_the_board_stops_growing_with_the_tier_ladder() -> void:
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER * 40
	assert_eq(RunDifficulty.current_tier(), RunDifficulty.MAX_TIER, "Insane is the top")
	assert_eq(GameLoop2.grid_cols(), GameLoop2.BASE_GRID_COLS + RunDifficulty.MAX_TIER,
		"a very long run doesn't run off the edge of the screen")
	assert_eq(GameLoop2.grid_rows(), GameLoop2.BASE_GRID_ROWS + RunDifficulty.MAX_TIER)

func test_a_wider_board_spawns_enemies_further_out() -> void:
	# The counterweight: the tier that makes the enemies heavier also gives you
	# more ground to lose before they arrive.
	GameState.spawn_events = 0
	GameLoop2.reset()
	var near: int = GameLoop2.spawn_col_for(_enemy(1))
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER * RunDifficulty.MAX_TIER
	GameLoop2.reset()
	assert_eq(GameLoop2.spawn_col_for(_enemy(1)), near + RunDifficulty.MAX_TIER,
		"Insane spawns them %d columns further back than Low" % RunDifficulty.MAX_TIER)

func test_growing_the_board_walks_the_overflow_queue_on() -> void:
	# Enough bodies to jam a Low board, then a tier step: the new column is
	# somewhere for the queue to finally stand.
	GameState.spawn_events = 0
	GameLoop2.reset()
	for _i in range(GameLoop2.grid_rows() + 2):
		GameLoop2.spawn_to_stack(_shaped(1, GameLoop2.grid_rows(), 1))
	var waiting: int = GameLoop2.offgrid_count()
	assert_gt(waiting, 0, "the board is jammed and some are waiting off it")
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER
	GameLoop2.sync_grid_bounds()
	assert_lt(GameLoop2.offgrid_count(), waiting,
		"the tier's new column takes some of the queue")

# THE BOARD'S SIZE AND WHO STANDS WHERE, WORKED OUT ONCE A QUESTION (10 Dec 2026).
# 128 Mine-r Constructions grew a board to 151x137 and scoring the lanes for three
# waiting bodies took 3 s, because every cell asked the relics how big the board
# was. `_spawn_rows` and `_queue_lane` now hand one occupancy to every lane they
# score; a lane scored that way scores exactly as one asked fresh.
func test_a_lane_scored_with_the_stack_worked_out_once_scores_as_asked_fresh() -> void:
	GameState.add_item(_minor())
	GameState.add_item(_minor())                    # a 6x6 board
	GameLoop2.stack = [_body(901, _bastion(), 2, 1), _body(902, _shaped(1, 1, 1), 4, 4),
		_body(903, _shaped(1, 2, 2), 5, 0)]
	var probe: GoalEnemyData = _bastion()
	var differ: Array = []
	for exclude in [0, 901, 903]:
		var taken: Dictionary = GameLoop2.occupancy(exclude)
		for row in range(GameLoop2.grid_rows()):
			for col in range(1, GameLoop2.grid_cols() + 1):
				if GameLoop2.fits_at(probe, row, col, exclude, taken) \
						!= GameLoop2.fits_at(probe, row, col, exclude):
					differ.append(["fits", exclude, row, col])
				if GameLoop2.path_blockers(probe, row, col, exclude, taken) \
						!= GameLoop2.path_blockers(probe, row, col, exclude):
					differ.append(["path", exclude, row, col])
	assert_eq(differ, [], "every spot answers the same either way")
	assert_eq(GameLoop2.occupancy(0).size(), 4 + 1 + 4, "the L's four cells, the one, the 2x2")
	assert_eq(GameLoop2.footprint_at(probe, 5, 4), [], "a footprint off the bottom edge is no footprint")
	assert_eq(GameLoop2.footprint_at(null, 0, 1), [Vector2i(1, 0)], "no enemy is one cell")
	assert_eq(GameLoop2.footprint_at(null, 0, 7), [], "…and off the board, none")

func test_a_body_waiting_off_a_board_grown_by_many_copies_walks_on() -> void:
	GameLoop2.stack = [_body(901, _enemy(0), GameLoop2.offgrid_col(), 0)]
	GameState._duplicating = true                   # forty copies at once, as a Duplicator hands them over
	for _i in range(40):
		GameState._mint_item(_minor())
	GameState._duplicating = false
	GameState._recompute_item_bonuses()
	GameState.emit_signal("inventory_changed")
	assert_eq(GameLoop2.grid_cols(), 44)
	assert_eq(int(_entry(901).get("col", -1)), GameLoop2.grid_cols(),
		"it walked onto the new back column")

# --- the current enemy is a body on the board, not a body beside it -------
#
# `current` and its stack entry are the same Dictionary (§7.2), so everything
# below is really one property: there is exactly one record of that enemy.

func test_the_current_enemy_and_its_body_are_one_record() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(1))
	GameLoop2.apply_status_to(inst, _any_status(), 1)
	assert_eq(int(GameLoop2.arrival().get("instance", 0)), inst)
	assert_eq(GameLoop2.enemy_statuses(GameLoop2.stack[0]).size(),
		GameLoop2.enemy_statuses(GameLoop2.arrival()).size(),
		"a status put on the current enemy is on the body standing there")

func test_beating_its_goal_takes_the_body_off_the_board() -> void:
	Fixtures.choose_solo(_enemy(1))
	GameLoop2.beat_game(true)
	assert_eq(GameLoop2.stack_size(), 0, "the defeated enemy leaves the field")
	assert_false(GameLoop2.has_arrivals(), "and the game is no longer in play")

func test_removing_the_body_clears_the_game_in_play() -> void:
	# Every removal goes through one door, because `current` points at one of these
	# entries: a body bombed or despawned out from under the report step would
	# otherwise leave has_current() answering for an enemy that is not there.
	var inst: int = Fixtures.choose_solo(_enemy(1))
	assert_true(GameLoop2.despawn(inst), "the body comes off the board")
	assert_false(GameLoop2.has_arrivals(),
		"and the game in play goes with it rather than pointing at nothing")

func test_the_game_in_play_survives_a_save_round_trip_once() -> void:
	# A REAL enemy: a save stores ids, and a synthetic one is not in the catalog to
	# be found again on the way back in.
	var real: GoalEnemyData = _catalog_enemy()
	if real == null:
		pending("the run did not reach this case (real == null)")
		return
	var inst: int = Fixtures.choose_solo(real)
	var blob: Dictionary = GameLoop2.serialize()
	GameLoop2.restore(blob)
	assert_eq(GameLoop2.stack_size(), 1, "one body, not two copies of it")
	assert_eq(int(GameLoop2.arrival().get("instance", 0)), inst,
		"and the restored run still knows which one it is playing against")
	assert_eq(int(GameLoop2.arrival().get("col", 0)), int(GameLoop2.stack[0]["col"]),
		"reading the same square from both ends")

func test_a_save_from_before_the_enemy_stood_on_the_board_still_loads() -> void:
	# Old saves wrote the current enemy as a whole entry with no handle, because it
	# was not on the stack. It walks onto the board on the way in — which is where
	# the old build would have put it on the next report anyway.
	var real: GoalEnemyData = _catalog_enemy()
	if real == null:
		pending("the run did not reach this case (real == null)")
		return
	Fixtures.choose_solo(real)
	var blob: Dictionary = GameLoop2.serialize()
	# A save from that build has NONE of the handles a current one writes — not
	# `arrivals`, and not the `current_instance` that preceded it. All it carries
	# is the whole entry under "current".
	blob.erase("arrivals")
	blob.erase("current_instance")
	blob.erase("current_escort")
	blob["stack"] = []
	GameLoop2.restore(blob)
	assert_eq(GameLoop2.stack_size(), 1, "the legacy entry is a body on the board")
	assert_true(GameLoop2.has_arrivals(), "and it is still the game in play")

# A status aimed at "all" must not land on the current enemy twice now that it is
# on the stack.
func test_a_status_aimed_at_everything_lands_once_per_body() -> void:
	var sid: StringName = _any_status()
	if sid == &"":
		pending("the run did not reach this case (sid == &'')")
		return
	var inst: int = Fixtures.choose_solo(_enemy(1))
	var n: int = GameLoop2.apply_enemy_status(sid, 1, "all")
	assert_eq(n, 1, "one body on the board, one application")
	assert_eq(int((GameLoop2.arrival().get("statuses", {}) as Dictionary).get(sid, 0)), 1,
		"one stack, not two")

# The first goal-enemy the catalog actually holds — what a save can name and find
# again, unlike the synthetic bodies most of these tests build.
func _catalog_enemy() -> GoalEnemyData:
	for e in Data.all_goal_enemies():
		if e is GoalEnemyData:
			return e
	return null

func _any_status() -> StringName:
	var all: Array = Data.all_statuses()
	return (all[0] as StatusData).id if not all.is_empty() else &""

# --- the floor: loot lying where its body fell (§8.2) -----------------------

# A loot entry of the shape `GameState.roll_loot_entry` deals in — what a defeated
# body now leaves on its square. Stored whole rather than by id, so no catalogue
# lookup stands between it and the save.
func _floor_loot(id: StringName = &"scroll_test") -> Dictionary:
	return {"type": "scroll", "id": String(id), "rarity": "Common"}

func test_loot_lies_on_the_square_it_was_dropped_on() -> void:
	var at := Vector2i(2, 1)
	assert_eq(GameLoop2.place_drop(at, _floor_loot()), at, "it went down where it was put")
	assert_true(GameLoop2.has_drop(at), "and the square is holding it")
	var held: Dictionary = GameLoop2.drop_at(at)
	assert_eq(String((held.get("loot", {}) as Dictionary).get("id", "")), "scroll_test",
		"the piece itself, not an id to look up")
	assert_false(bool(held.get("boss", false)), "nothing said a boss left it")

func test_picking_loot_up_takes_it_off_the_floor() -> void:
	var at := Vector2i(2, 1)
	GameLoop2.place_drop(at, _floor_loot())
	var held: Dictionary = GameLoop2.take_drop(at)
	assert_eq(String((held.get("loot", {}) as Dictionary).get("type", "")), "scroll",
		"the payload came back")
	assert_false(GameLoop2.has_drop(at), "and the square is bare again")
	assert_eq(GameLoop2.take_drop(at), {}, "taking from bare ground gets nothing")

func test_two_pieces_of_loot_never_share_a_square() -> void:
	var at := Vector2i(2, 1)
	GameLoop2.place_drop(at, _floor_loot(&"one"))
	var second: Vector2i = GameLoop2.place_drop(at, _floor_loot(&"two"))
	assert_ne(second, at, "the second one went looking for room of its own")
	assert_ne(second, GameLoop2.OFF_FIELD, "an empty board has plenty")
	assert_eq(GameLoop2.drop_cells().size(), 2, "two pieces, two squares")

# Loot can be dragged from one square of the board to another (owner, 5 Nov 2026)
# — onto bare ground only.
func test_floor_loot_moves_to_another_bare_square() -> void:
	var at := Vector2i(2, 1)
	GameLoop2.place_drop(at, _floor_loot(&"one"))
	assert_true(GameLoop2.move_drop(at, Vector2i(3, 0)), "a bare square takes it")
	assert_false(GameLoop2.has_drop(at), "it left the first square")
	assert_eq(String((GameLoop2.drop_at(Vector2i(3, 0)).get("loot", {}) as Dictionary).get("id", "")),
		"one", "and the same piece lies on the second")

func test_floor_loot_cannot_move_onto_another_piece_or_off_the_board() -> void:
	GameLoop2.place_drop(Vector2i(2, 1), _floor_loot(&"one"))
	var other: Vector2i = GameLoop2.place_drop(Vector2i(3, 1), _floor_loot(&"two"))
	assert_false(GameLoop2.move_drop(Vector2i(2, 1), other), "not onto another piece")
	assert_false(GameLoop2.move_drop(Vector2i(2, 1), Vector2i(99, 0)), "nor off the board")
	assert_false(GameLoop2.move_drop(Vector2i(2, 1), Vector2i(2, 1)), "nor onto itself")
	assert_true(GameLoop2.has_drop(Vector2i(2, 1)), "and a refused move leaves it where it was")

# Only a curse the sheet tags `random` is ever dealt at random — the Hexer's
# spread as well as an event's `add_curse random`.
func test_a_random_curse_deal_only_draws_curses_tagged_random() -> void:
	var allowed: Array = []
	for c in Data.all_curse_cards():
		if (c as CardData).is_random_curse():
			allowed.append((c as CardData).id)
	assert_false(allowed.has(&"curse_of_the_bell"), "the Bell is not tagged random")
	assert_gt(allowed.size(), 0, "and some curses are")
	var kept: Array = GameState.loot_items.duplicate(true)
	for _i in range(10):
		# A curse is a CARD in the pack (docs/loot-passives.md §18).
		GameState.loot_items.clear()
		GameLoop2._deal_curses(5)
		assert_gt(GameState.curse_count(), 0, "the deal put curse cards in the pack")
		for g in GameState.loot_items:
			assert_true(allowed.has(StringName(String(g.get("id", "")))),
				"%s was dealt at random" % str(g))
		assert_true(allowed.has(EventSystem.roll_random_curse()),
			"an event's random curse comes from the same list")
	GameState.loot_items = kept

func test_an_empty_entry_never_reaches_the_floor() -> void:
	assert_eq(GameLoop2.place_drop(Vector2i(2, 1), {}), GameLoop2.OFF_FIELD,
		"a roll that came back with nothing is not a drop")
	assert_true(GameLoop2.drop_cells().is_empty())

func test_a_body_walking_onto_loot_shoves_it_aside() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(1))
	var col: int = Fixtures.col_of(inst)
	var row: int = int(_entry(inst).get("row", 0))
	# Directly in its path: the square it steps into on its next turn.
	var ahead := Vector2i(col - 1, row)
	assert_eq(GameLoop2.place_drop(ahead, _floor_loot()), ahead)
	_turn()
	assert_false(GameLoop2.has_drop(ahead), "the body is standing there now")
	assert_eq(GameLoop2.drop_cells().size(), 1, "and the piece is still on the board")
	var moved: Vector2i = GameLoop2.drop_cells()[0]
	assert_eq(String((GameLoop2.drop_at(moved).get("loot", {}) as Dictionary).get("id", "")),
		"scroll_test", "and it is the same piece it was")

func test_shoved_loot_drifts_away_from_the_player() -> void:
	# Column 2, mid-board: the free squares one step away are column 1 (toward the
	# player) and column 3 (away). The tie breaks away.
	var at := Vector2i(2, 1)
	GameLoop2.place_drop(at, _floor_loot())
	var to: Vector2i = GameLoop2._displace_drop(at)
	assert_eq(to.y, at.y, "it slid along the row it was on")
	assert_gt(to.x, at.x, "and backward, toward the wilds rather than into your lap")

func test_loot_with_nowhere_to_go_leaves_the_field() -> void:
	# Fill every square on the board, then shove one more piece.
	for col in range(1, GameLoop2.grid_cols() + 1):
		for row in range(GameLoop2.grid_rows()):
			GameLoop2.drops[Vector2i(col, row)] = {"loot": _floor_loot(), "boss": false}
	var full: int = GameLoop2.drop_cells().size()
	assert_eq(GameLoop2._displace_drop(Vector2i(1, 0)), GameLoop2.OFF_FIELD,
		"no room left anywhere")
	assert_eq(GameLoop2.drop_cells().size(), full - 1,
		"and the one that was shoved is gone from the board")

func test_reporting_the_game_sweeps_the_floor() -> void:
	GameLoop2.place_drop(Vector2i(2, 1), _floor_loot(&"one"))
	GameLoop2.place_drop(Vector2i(3, 0), _floor_loot(&"two"))
	var swept: Array = GameLoop2.sweep_drops()
	assert_eq(swept.size(), 2, "both pieces came off the floor together")
	assert_true(GameLoop2.drop_cells().is_empty(), "and the floor is bare")
	assert_true(GameLoop2.sweep_drops().is_empty(), "sweeping a bare floor finds nothing")

func test_the_floor_survives_a_save() -> void:
	var at := Vector2i(2, 1)
	GameLoop2.place_drop(at, _floor_loot(), true)
	var saved: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	assert_true(GameLoop2.drop_cells().is_empty(), "reset cleared it")
	GameLoop2.restore(saved)
	assert_true(GameLoop2.has_drop(at), "and the save put it back where it lay")
	var held: Dictionary = GameLoop2.drop_at(at)
	assert_eq(String((held.get("loot", {}) as Dictionary).get("id", "")), "scroll_test",
		"with the same piece on it")
	assert_true(bool(held.get("boss", false)), "and still marked as a boss's")

func test_a_save_written_when_the_floor_held_relics_restores_a_bare_floor() -> void:
	# The shape the floor used to be saved in (§8.2): chests, by item id. Those are
	# the reward screen's now, and no square means the same thing any more.
	GameLoop2.restore({"drops": [{"col": 2, "row": 1, "items": ["anchor"], "boss": false}]})
	assert_true(GameLoop2.drop_cells().is_empty(),
		"an old chest on the floor is read as nothing rather than as a broken drop")

func test_a_defeat_says_which_square_the_body_fell_in() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(1))
	var entry: Dictionary = _entry(inst)
	var where := Vector2i(int(entry.get("col", 0)), int(entry.get("row", 0)))
	var fell: Array = []
	GameLoop2.enemy_defeated.connect(func(_e, cell): fell.append(cell))
	GameLoop2.beat_game(false, [inst])
	assert_eq(fell.size(), 1, "one body cleared, one defeat announced")
	assert_eq(fell[0], where, "and it says the square the body was standing in")

func test_a_body_waiting_off_the_board_has_no_square_to_fall_in() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(1))
	# Park it in the off-grid queue, which is where a body with nowhere to stand
	# waits — nothing there is on a square, so nothing can be laid on one.
	for entry in GameLoop2.stack:
		if int(entry.get("instance", -1)) == inst:
			entry["col"] = GameLoop2.offgrid_col()
	var fell: Array = []
	GameLoop2.enemy_defeated.connect(func(_e, cell): fell.append(cell))
	GameLoop2.beat_game(false, [inst])
	assert_eq(fell.size(), 1)
	assert_eq(fell[0], GameLoop2.OFF_FIELD, "its loot has nowhere on the board to land")

func test_taking_back_a_lost_run_puts_the_floor_back_too() -> void:
	var inst: int = Fixtures.choose_solo(_enemy(1))
	var col: int = Fixtures.col_of(inst)
	var row: int = int(_entry(inst).get("row", 0))
	var ahead := Vector2i(col - 1, row)
	GameLoop2.place_drop(ahead, _floor_loot())
	GameLoop2.log_attempt()
	assert_false(GameLoop2.has_drop(ahead), "the turn walked a body over it")
	assert_eq(GameLoop2.undo_attempt(), "turn", "and the tick is taken back")
	assert_true(GameLoop2.has_drop(ahead),
		"so the piece is lying where it lay before the turn happened")
	assert_eq(GameLoop2.drop_cells().size(), 1, "and only there")

# ---------------------------------------------------------------------------
# …and the end of a game FILLS the board (§19.5)
# ---------------------------------------------------------------------------
#
# Every game that ends stands bodies up: the pressure's 0 / 1 / 2, +1 when
# nothing was defeated there — on an escape too, where it is also never under
# ESCAPE_MIN_BODIES. An escape after a kill costs what handing the game in does. It replaced both the extra
# turns and the bodies a lost run used to stand up.

# Put the run at `hops` from the Amulet, with a real game under it so the roll
# has a type to ask for.
func _stand_for_end(hops: int) -> bool:
	if not _stand_at_hops(hops):
		return false
	GameLoop2.game_in_play = true
	GameLoop2.defeated_this_game = 0
	return true

func _roster_can_roll() -> bool:
	return GameLoop2.roll_enemy(GameLoop2.game_type_key(
		Data.get_game(GameState.current_game_id)), RunDifficulty.current_tier()) != null


func test_the_price_is_the_pressure_plus_one_for_nothing_down() -> void:
	for pair in [[6, 0], [4, 1], [1, 2]]:
		if not _stand_for_end(int(pair[0])):
			continue
		var p: int = int(pair[1])
		assert_eq(int(GameLoop2.end_of_game_price()["bodies"]), p + 1,
			"%d hops out, nothing down: the ladder's %d and one more" % [int(pair[0]), p])
		GameLoop2.defeated_this_game = 1
		assert_eq(int(GameLoop2.end_of_game_price()["bodies"]), p,
			"%d hops out, a body down: the ladder's %d and nothing more" % [int(pair[0]), p])


func test_an_escape_with_nothing_down_never_costs_less_than_two() -> void:
	for hops in [6, 4, 1]:
		if not _stand_for_end(hops):
			continue
		GameLoop2.defeated_this_game = 0
		assert_eq(int(GameLoop2.end_of_game_price(true)["bodies"]),
			maxi(GameLoop2.pressure() + 1, GameLoop2.ESCAPE_MIN_BODIES),
			"%d hops out: the ladder + 1, and never under two" % hops)


func test_an_escape_after_a_kill_costs_what_handing_in_does() -> void:
	# The door is gated behind lost runs (Overworld2.can_escape); a player who
	# has also put a body down to its goal has answered the board, and walking
	# out adds nothing on top of what finishing would have cost.
	if not _stand_for_end(2):
		pending("the catalog could not stand the run 2 hops out")
		return
	GameLoop2.defeated_this_game = 3
	assert_eq(int(GameLoop2.end_of_game_price(true)["bodies"]),
		int(GameLoop2.end_of_game_price()["bodies"]),
		"a kill buys the escape's extra bodies off")
	assert_eq(int(GameLoop2.end_of_game_price(true)["bodies"]), GameLoop2.pressure(),
		"which is the ladder's count and nothing more")


func test_the_price_is_read_off_hops_and_not_off_the_tier() -> void:
	# The anti-spiral rule. Spawns RAISE the tier, so a price that scaled with the
	# tier would make each game's spawn bigger than the last.
	if not _stand_for_end(2):
		pending("the catalog could not stand the run 2 hops out")
		return
	var at_low: int = int(GameLoop2.end_of_game_price()["bodies"])
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER * RunDifficulty.MAX_TIER
	assert_eq(RunDifficulty.current_tier(), RunDifficulty.MAX_TIER, "the ladder is at the top")
	assert_eq(int(GameLoop2.end_of_game_price()["bodies"]), at_low,
		"the same game charges the same whatever the tier has climbed to")


func test_the_amulet_owes_nothing() -> void:
	if not _stand_for_end(2):
		pending("the catalog could not stand the run 2 hops out")
		return
	GameState.amulet_game_id = GameState.current_game_id
	var price: Dictionary = GameLoop2.end_of_game_price()
	assert_eq(int(price["bodies"]), 0, "there is no next game for anything to walk into")
	assert_string_contains(String(price["why"]), "Amulet", "and says so")


func test_between_games_there_is_no_price() -> void:
	if not _stand_for_end(2):
		pending("the catalog could not stand the run 2 hops out")
		return
	GameLoop2.game_in_play = false
	var price: Dictionary = GameLoop2.end_of_game_price()
	assert_eq(int(price["bodies"]), 0, "between games there is nothing to end")
	assert_eq(String(price["why"]), "", "and nothing to explain")


func test_a_zero_price_names_its_reason() -> void:
	if not _stand_for_end(6):
		pending("the catalog could not stand the run 6 hops out")
		return
	GameLoop2.defeated_this_game = 1
	var price: Dictionary = GameLoop2.end_of_game_price()
	assert_eq(int(price["bodies"]), 0, "out in the wilds with a body down, nobody walks on")
	assert_string_contains(String(price["why"]), "went down", "and the strip says why")


func test_the_count_to_the_next_boss_lands_on_the_capstone() -> void:
	# `spawns_to_boss` is what the strip prints; it has to hit 1 exactly when the
	# next spawn event is the one `is_boss_spawn` will answer true for.
	for events in range(0, RunDifficulty.GAMES_PER_TIER * 4):
		var to_boss: int = RunDifficulty.spawns_to_boss(events)
		assert_between(to_boss, 1, RunDifficulty.GAMES_PER_TIER,
			"%d events in: a count inside one band" % events)
		assert_true(RunDifficulty.is_boss_spawn(events + to_boss),
			"%d events in: the spawn it counts down to lands a boss" % events)
		for step in range(1, to_boss):
			assert_false(RunDifficulty.is_boss_spawn(events + step),
				"%d events in: and none before it" % events)
	assert_eq(RunDifficulty.spawns_to_boss(-3), RunDifficulty.GAMES_PER_TIER,
		"a negative counter reads as a fresh run")


func test_the_difficulty_up_is_every_fourth_spawn() -> void:
	# The tier step, the grown board and the capstone boss are ONE moment.
	assert_eq(RunDifficulty.GAMES_PER_TIER, 4)
	assert_eq(RunDifficulty.tier_for(3), RunDifficulty.Tier.LOW, "three spawns in: still Low")
	assert_eq(RunDifficulty.tier_for(4), RunDifficulty.Tier.MEDIUM, "the fourth steps it")
	assert_false(RunDifficulty.is_boss_spawn(3))
	assert_true(RunDifficulty.is_boss_spawn(4), "and lands the boss on the same spawn")


func test_a_game_handed_in_stands_up_what_the_strip_quoted() -> void:
	if not _stand_for_end(2):
		pending("the catalog could not stand the run 2 hops out")
		return
	if not _roster_can_roll():
		pending("the goal-enemy roster could not supply a body for this type/tier")
		return
	var want: int = int(GameLoop2.end_of_game_price()["bodies"])
	assert_eq(want, 3, "the doorstep with nothing down is 2 + 1")
	var before: int = GameLoop2.stack_size()
	var res: Dictionary = GameLoop2.beat_game(false, [])
	assert_eq(int(res.get("end_spawns", 0)), want, "the report charges what the strip quoted")
	assert_gte(GameLoop2.stack_size(), before + want, "and they are on the board")


func test_a_hand_in_that_defeated_something_pays_only_the_ladder() -> void:
	if not _stand_for_end(5):
		pending("the catalog could not stand the run 5 hops out")
		return
	var inst: int = GameLoop2.summon(_enemy(0))
	var res: Dictionary = GameLoop2.beat_game(false, [inst])
	assert_eq(GameLoop2.defeated_this_game, 0, "the game record is wiped at the end")
	assert_eq(int(res.get("end_spawns", -1)), 0,
		"out in the wilds, the goal the report cleared bought the extra body off")


func test_an_escape_after_a_kill_out_in_the_wilds_stands_nobody_up() -> void:
	if not _stand_for_end(5):
		pending("the catalog could not stand the run 5 hops out")
		return
	GameLoop2.defeated_this_game = 1
	var res: Dictionary = GameLoop2.beat_game(false, [], {}, true, true)
	assert_eq(int(res.get("end_spawns", -1)), 0,
		"out in the wilds, a kill makes walking out cost what finishing does: nothing")


func test_an_escape_with_nothing_down_stands_up_the_floor() -> void:
	if not _stand_for_end(5):
		pending("the catalog could not stand the run 5 hops out")
		return
	if not _roster_can_roll():
		pending("the goal-enemy roster could not supply a body for this type/tier")
		return
	GameLoop2.defeated_this_game = 0
	var res: Dictionary = GameLoop2.beat_game(false, [], {}, true, true)
	assert_eq(int(res.get("end_spawns", -1)), GameLoop2.ESCAPE_MIN_BODIES,
		"out in the wilds, walking out with nothing down costs the floor: two bodies")


func test_a_teleport_stands_nobody_up() -> void:
	# `road_spawns: false` is the whole of the waiver: a teleport is not ending a
	# game, and the loot already paid for the door.
	if not _stand_for_end(1):
		pending("the catalog could not stand the run 1 hop out")
		return
	var res: Dictionary = GameLoop2.beat_game(false, [], {}, false, true)
	assert_eq(int(res.get("end_spawns", -1)), 0, "the pull stands nobody up")


func test_a_lost_run_stands_nobody_up() -> void:
	# Losing a run MOVES the board; it no longer fills it. Nothing spawns mid-game.
	if not _stand_for_end(1):
		pending("the catalog could not stand the run 1 hop out")
		return
	var before: int = GameLoop2.stack_size()
	var events: int = GameState.spawn_events
	assert_eq(GameLoop2.log_attempt(), "turn", "the tick is logged")
	assert_eq(GameLoop2.stack_size(), before, "and nobody walked on")
	assert_eq(GameState.spawn_events, events, "so it is no spawn event either")


func test_an_end_of_game_spawn_is_not_an_arrival() -> void:
	# They did not come with a game, so a Scramble must not be able to scrub them.
	if not _stand_for_end(2):
		pending("the catalog could not stand the run 2 hops out")
		return
	GameLoop2.arrivals = []
	if GameLoop2._land_end_of_game_bodies(2) == 0:
		pending("the goal-enemy roster could not supply a body for this type/tier")
		return
	assert_eq(GameLoop2.arrivals.size(), 0,
		"nothing the end of a game stood up belongs to the game that was chosen")


func test_an_end_of_game_spawn_is_one_step_up_the_ladder_however_many_bodies() -> void:
	if not _stand_for_end(2):
		pending("the catalog could not stand the run 2 hops out")
		return
	var before: int = GameState.spawn_events
	var landed: int = GameLoop2._land_end_of_game_bodies(3)
	if landed == 0:
		pending("the goal-enemy roster could not supply a body for this type/tier")
		return
	assert_gt(landed, 1, "the doorstep lands more than one body")
	assert_eq(GameState.spawn_events, before + 1,
		"…and they are one spawn EVENT between them (§19.6)")


# A SPAWN THAT GROWS THE BOARD LANDS ON THE NEW BACK COLUMN. The spawn event is
# what grows it (§19.6), so it is counted before anything is placed.
func test_a_tier_crossing_spawn_lands_on_the_grown_boards_back_column() -> void:
	if not _stand_for_end(5):
		pending("the catalog could not stand the run 5 hops out")
		return
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	GameLoop2.sync_grid_bounds()
	var cols_before: int = GameLoop2.grid_cols()
	if GameLoop2._land_end_of_game_bodies(1) == 0:
		pending("the goal-enemy roster could not supply a body for this type/tier")
		return
	assert_eq(GameLoop2.grid_cols(), cols_before + 1, "the spawn crossed a tier and grew the board")
	var checked := 0
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry.get("enemy")
		if e == null or e.is_boss():
			continue
		checked += 1
		assert_eq(int(entry["col"]), GameLoop2.spawn_col_for(e),
			"%s stands on the back column of the board it walked onto" % e.display_name)
	assert_gt(checked, 0)

# ---------------------------------------------------------------------------
# The spawn SHOVE (§7.3): a full back column is pushed forward, not queued behind
# ---------------------------------------------------------------------------

# Fill every lane's back cell with a 1x1 synthetic body and return their
# instances, lane by lane.
func _pack_back_column() -> Array:
	var out: Array = []
	for row in range(GameLoop2.grid_rows()):
		var inst: int = GameLoop2.summon(_enemy(0), Vector2i(GameLoop2.grid_cols(), row))
		out.append(inst)
	return out

func test_a_spawn_onto_a_full_back_column_shoves_a_lane_forward() -> void:
	var packed: Array = _pack_back_column()
	for inst in packed:
		assert_eq(Fixtures.col_of(int(inst)), GameLoop2.grid_cols(), "the back column is full")
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(Fixtures.col_of(fresh), GameLoop2.grid_cols(), "the newcomer is ON the board, at the back")
	var shoved := 0
	for inst in packed:
		if Fixtures.col_of(int(inst)) == GameLoop2.grid_cols() - 1:
			shoved += 1
			assert_eq(_row_of(int(inst)), _row_of(fresh), "the shoved body was in its lane")
	assert_eq(shoved, 1, "exactly one lane was pushed, by one column")

func test_the_shove_is_a_chain() -> void:
	# A lane packed three deep moves as one line when a fourth arrives behind it.
	var cols: int = GameLoop2.grid_cols()
	var lane: Array = []
	for c in [cols, cols - 1, cols - 2]:
		lane.append(GameLoop2.summon(_enemy(0), Vector2i(c, 0)))
	# Every other lane is packed deeper, so lane 0 needs the least pushing.
	for row in range(1, GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			GameLoop2.summon(_enemy(0), Vector2i(c, row))
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(_row_of(fresh), 0, "the only lane with room to shove")
	assert_eq(Fixtures.col_of(fresh), cols, "the newcomer stands at the back")
	assert_eq([Fixtures.col_of(int(lane[0])), Fixtures.col_of(int(lane[1])), Fixtures.col_of(int(lane[2]))],
		[cols - 1, cols - 2, cols - 3], "and the whole line stepped one column closer")

func test_the_shove_picks_the_lane_that_needs_the_least_pushing() -> void:
	var cols: int = GameLoop2.grid_cols()
	# Lane 0: three deep. Lane 1: one deep. Every other lane: packed full.
	for c in [cols, cols - 1, cols - 2]:
		GameLoop2.summon(_enemy(0), Vector2i(c, 0))
	var lone: int = GameLoop2.summon(_enemy(0), Vector2i(cols, 1))
	for row in range(2, GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			GameLoop2.summon(_enemy(0), Vector2i(c, row))
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(_row_of(fresh), 1, "one body to shove beats three")
	assert_eq(Fixtures.col_of(lone), cols - 1, "and that one moved")

func test_a_wide_newcomer_shoves_as_far_as_it_needs() -> void:
	var cols: int = GameLoop2.grid_cols()
	var packed: Array = _pack_back_column()
	var wide: GoalEnemyData = _shaped(0, 1, 2)
	var fresh: int = GameLoop2.spawn_to_stack(wide)
	assert_eq(Fixtures.col_of(fresh), cols - 1, "a two-wide body stands with its back on the back column")
	var moved := 0
	for inst in packed:
		if _row_of(int(inst)) == _row_of(fresh):
			assert_eq(Fixtures.col_of(int(inst)), cols - 2, "the body in its lane was shoved two columns")
			moved += 1
	assert_eq(moved, 1)

func test_a_tall_body_in_the_way_is_shoved_as_one_piece() -> void:
	# A 2x1 body spans lanes 0 and 1; shoving it pushes both lanes, so whatever
	# stood in front of it in EITHER lane goes too.
	var cols: int = GameLoop2.grid_cols()
	var tall: int = GameLoop2.summon(_shaped(0, 2, 1), Vector2i(cols, 0))
	var ahead: int = GameLoop2.summon(_enemy(0), Vector2i(cols - 1, 1))
	for row in range(2, GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			GameLoop2.summon(_enemy(0), Vector2i(c, row))
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(Fixtures.col_of(fresh), cols, "the newcomer landed at the back")
	assert_eq(Fixtures.col_of(tall), cols - 1, "the tall body moved as one piece")
	assert_eq(Fixtures.col_of(ahead), cols - 2, "and pushed the body ahead of its lower half")

func test_a_spawner_that_never_attacks_is_not_shoved() -> void:
	# Lane 0 holds a Nested Spawner at the back; every other lane is packed full.
	# The spawner holds its ground, so there is no lane to shove and the newcomer
	# waits off the board.
	var cols: int = GameLoop2.grid_cols()
	var spawner: GoalEnemyData = _enemy(0)
	spawner.abilities = [{"id": &"nested_spawner", "amount": 1, "arg": &"", "text": ""}]
	var anchor: int = GameLoop2.summon(spawner, Vector2i(cols, 0))
	for row in range(1, GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			GameLoop2.summon(_enemy(0), Vector2i(c, row))
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(Fixtures.col_of(anchor), cols, "the spawner was not pushed")
	assert_eq(Fixtures.col_of(fresh), GameLoop2.offgrid_col(), "so the newcomer queued")

# THE SIDEWAYS SHOVE (§7.3). A two-wide newcomer on a board packed to the front,
# with two free cells arranged so no lane can go forward but one body can step a
# lane up or down out of its way:
#     lane 1: . . [free] X      lane 2: . . Z [free]
# X can step down into lane 2's free back cell, or Z up into lane 1's free cell;
# either clears a two-wide landing, and nothing moves a column.
func test_with_no_lane_to_push_forward_a_blocker_steps_sideways() -> void:
	var cols: int = GameLoop2.grid_cols()
	var holes: Array = [Vector2i(cols - 1, 1), Vector2i(cols, 2)]
	var cols_before: Dictionary = {}
	var x: int = 0
	var z: int = 0
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			var cell := Vector2i(c, row)
			if holes.has(cell):
				continue
			var inst: int = GameLoop2.summon(_enemy(0), cell)
			cols_before[inst] = c
			if cell == Vector2i(cols, 1):
				x = inst
			elif cell == Vector2i(cols - 1, 2):
				z = inst
	var wide: int = GameLoop2.spawn_to_stack(_shaped(0, 1, 2))
	assert_eq(Fixtures.col_of(wide), cols - 1,
		"the two-wide newcomer landed with its back on the back column")
	for inst in cols_before:
		assert_eq(Fixtures.col_of(int(inst)), int(cols_before[inst]), "nobody was shoved a column forward")
	var stepped: int = int(_row_of(x) == 2) + int(_row_of(z) == 1)
	assert_eq(stepped, 1, "exactly one body stepped a lane sideways to make room")

func test_an_immobile_body_is_still_shoved() -> void:
	# Immobile means it cannot move BY ITSELF; a spawn shoving it is not that.
	var cols: int = GameLoop2.grid_cols()
	var turret: GoalEnemyData = _enemy(0)
	turret.abilities = [{"id": &"immobile", "amount": 0, "arg": &"", "text": ""}]
	var fixed: int = GameLoop2.summon(turret, Vector2i(cols, 0))
	for row in range(1, GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			GameLoop2.summon(_enemy(0), Vector2i(c, row))
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(Fixtures.col_of(fixed), cols - 1, "the Immobile body was pushed a column")
	assert_eq(Fixtures.col_of(fresh), cols, "and the newcomer took its place")

func test_a_spawner_that_never_attacks_can_still_step_sideways() -> void:
	# Not forward — but a sideways step moves it no closer, so that is allowed.
	#     lane 0: . . [free] S      lane 1: . . X [free]
	# A two-wide newcomer in lane 0 needs S to step down into lane 1's free back
	# cell; in lane 1 it needs X to step up into lane 0's free cell. Either works.
	var cols: int = GameLoop2.grid_cols()
	var holes: Array = [Vector2i(cols - 1, 0), Vector2i(cols, 1)]
	var spawner: GoalEnemyData = _enemy(0)
	spawner.abilities = [{"id": &"nested_spawner", "amount": 1, "arg": &"", "text": ""}]
	var s_inst: int = 0
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			var cell := Vector2i(c, row)
			if holes.has(cell):
				continue
			var inst: int = GameLoop2.summon(spawner if cell == Vector2i(cols, 0) else _enemy(0), cell)
			if cell == Vector2i(cols, 0):
				s_inst = inst
	var wide: int = GameLoop2.spawn_to_stack(_shaped(0, 1, 2))
	assert_eq(Fixtures.col_of(wide), cols - 1, "the newcomer landed")
	assert_eq(Fixtures.col_of(s_inst), cols, "the spawner never moved a column forward")

func test_only_a_goal_the_player_answers_counts_as_a_defeat() -> void:
	# The +1 for defeating nothing is waived by BEATING A GOAL — a row the player
	# ticked. A goal-hit fired off an effect still kills and drops, and does not.
	var a: int = GameLoop2.summon(_enemy(0))
	var b: int = GameLoop2.summon(_enemy(0))
	GameLoop2.defeated_this_game = 0
	assert_true(GameLoop2.fulfill(a, false), "the effect's hit landed")
	assert_eq(GameLoop2.defeated_this_game, 0, "and did not count")
	assert_true(GameLoop2.fulfill(b, true), "the player's tick landed")
	assert_eq(GameLoop2.defeated_this_game, 1, "and counted")

func test_a_board_packed_to_the_front_still_queues() -> void:
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			GameLoop2.summon(_enemy(0), Vector2i(c, row))
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(Fixtures.col_of(fresh), GameLoop2.offgrid_col(),
		"nothing can be shoved off the front edge, so it waits off the board")

# THE SHOVE THAT HITS YOU (§7.3a). A board packed to the front still queues the
# newcomer, but the lane it leans on is driven into the player: the body at the
# FRONT of that chain — the one shoved into you — strikes once, nobody moves, and
# the crash is recorded for the board.
func _pack_to_the_front(dmg: int) -> Dictionary:
	var at: Dictionary = {}
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			at[GameLoop2.summon(_enemy(dmg), Vector2i(c, row))] = Vector2i(c, row)
	GameLoop2.take_crashes()
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.max_hp = 100
	GameState.hp = 100
	return at

func test_a_packed_board_shoves_a_lane_into_you() -> void:
	var at: Dictionary = _pack_to_the_front(2)
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(Fixtures.col_of(fresh), GameLoop2.offgrid_col(), "the newcomer still queues")
	assert_eq(GameState.hp, 98, "only the body shoved into you hit, for its 2")
	for inst in at:
		assert_eq(Vector2i(Fixtures.col_of(int(inst)), _row_of(int(inst))), at[inst], "and nobody moved")
	var crashes: Array = GameLoop2.take_crashes()
	assert_eq(crashes.size(), 1, "the crash is recorded for the board to play")
	var row: int = int(crashes[0]["row"])
	var chain: Array = crashes[0]["chain"]
	assert_eq(chain.size(), GameLoop2.grid_cols(), "the push ran through the whole lane")
	assert_eq(Fixtures.col_of(int(chain[0])), GameLoop2.grid_cols(), "listed back to front, the way it runs")
	var hits: Array = crashes[0]["hits"]
	assert_eq(hits.size(), 1, "one hit")
	assert_eq(Fixtures.col_of(int(hits[0]["instance"])), 1, "from the front line")
	assert_eq(_row_of(int(hits[0]["instance"])), row, "of the lane it leaned on")
	assert_eq(_row_of(fresh), row, "and the newcomer waits beside that lane")
	assert_true(GameLoop2.take_crashes().is_empty(), "each crash is handed over once")

func test_the_crash_takes_the_shortest_chain() -> void:
	# Every lane is full, and lane 1 is made of one wide body per pair of columns
	# — the fewest bodies to push.
	var cols: int = GameLoop2.grid_cols()
	if cols % 2 != 0:
		pending("the wide-body lane needs an even number of columns")
		return
	for row in range(GameLoop2.grid_rows()):
		if row == 1:
			for c in range(2, cols + 1, 2):
				GameLoop2.summon(_shaped(3, 1, 2), Vector2i(c - 1, row))
			continue
		for c in range(1, cols + 1):
			GameLoop2.summon(_enemy(1), Vector2i(c, row))
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.max_hp = 100
	GameState.hp = 100
	GameLoop2.take_crashes()
	GameLoop2.spawn_to_stack(_enemy(0))
	var crashes: Array = GameLoop2.take_crashes()
	assert_eq(crashes.size(), 1)
	assert_eq(int(crashes[0]["row"]), 1, "the lane with the fewest bodies to push")
	assert_eq(GameState.hp, 97, "and its front body, a wide one, hit for 3")

func test_a_stunned_front_body_is_shoved_without_swinging() -> void:
	_pack_to_the_front(3)
	for entry in GameLoop2.stack:
		if int(entry["col"]) == 1:
			GameLoop2.stun(int(entry["instance"]))
	GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(GameState.hp, 100, "the front body was stunned, so nothing landed")
	var hits: Array = GameLoop2.take_crashes()[0]["hits"]
	assert_true(bool(hits[0].get("stunned", false)))

# The lost run's case (the owner, 18 Oct 2026): the turn wears a one-stack stun off
# as it is sat out, and the run's spawn lands AFTER that turn. The body the player
# watched sit the turn out must not then be shoved into them and swing.
func test_a_body_that_sat_the_turn_out_stunned_does_not_swing_when_shoved() -> void:
	_pack_to_the_front(3)
	for entry in GameLoop2.stack:
		if int(entry["col"]) == 1:
			GameLoop2.stun(int(entry["instance"]), 1)
	GameLoop2.attempt_turn()
	for entry in GameLoop2.stack:
		if int(entry["col"]) == 1:
			assert_false(GameLoop2.is_stunned(entry), "the turn wore the one stack off")
	assert_eq(GameState.hp, 100, "nobody in reach swung on the turn")
	GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(GameState.hp, 100, "and the body shoved into you had lost this action already")
	var hits: Array = GameLoop2.take_crashes()[0]["hits"]
	assert_true(bool(hits[0].get("stunned", false)))
	GameLoop2._sat_out_stunned.clear()

# THE GAME'S LEFTOVER SHIELDS STOP THE END-OF-GAME PUSHES (owner, 6 Nov 2026).
# The bodies a report stands up land on a packed board and shove their lanes into
# you; the shields this game left used to have expired already, so those hits
# went straight to Health. They expire after the push now.
func _game_on_a_packed_board() -> void:
	GameState.current_game_id = &""
	for g in Data.all_games():
		if (g as GameData).id != GameState.amulet_game_id:
			GameState.current_game_id = (g as GameData).id
			break
	Fixtures.choose_solo(_enemy(0))
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			if not GameLoop2.occupancy().has(Vector2i(c, row)):
				GameLoop2.summon(_enemy(1), Vector2i(c, row))
	GameLoop2.take_crashes()
	GameState.bonus_shields = 0
	GameState.max_hp = 100
	GameState.hp = 100

func test_leftover_shields_stop_the_end_of_game_push() -> void:
	_game_on_a_packed_board()
	assert_gt(GameLoop2.pushes_due(), 0, "a packed board says the end of the game will push")
	GameState.shields = 3
	var res: Dictionary = GameLoop2.beat_game(false)
	var crashes: Array = GameLoop2.take_crashes()
	if crashes.is_empty():
		pending("the end of this game stood nobody up")
		return
	var blocked := 0
	for c in crashes:
		for h in c["hits"]:
			blocked += int(h.get("blocked", 0))
	assert_gt(blocked, 0, "the push landed on a shield the game left")
	assert_eq(GameState.shields, 0, "and what was left expired after it")
	assert_true(res.has("shields_expired"))

# The bodies a push would drive into you are the FRONT of the shortest lanes —
# what the board outlines in red and the info card warns about.
func test_push_targets_are_the_front_line_a_push_would_reach() -> void:
	_game_on_a_packed_board()
	var targets: Array = GameLoop2.push_targets()
	assert_gt(targets.size(), 0, "a packed board has someone to push into you")
	for inst in targets:
		assert_eq(Fixtures.col_of(int(inst)), 1, "each one stands on the front line")
	GameLoop2.stun(int(targets[0]), 1)
	assert_false(GameLoop2.push_targets().has(int(targets[0])),
		"a stunned body sits the push out, so it is not marked")

func test_pushes_due_is_zero_on_a_board_with_room() -> void:
	GameState.current_game_id = &""
	for g in Data.all_games():
		if (g as GameData).id != GameState.amulet_game_id:
			GameState.current_game_id = (g as GameData).id
			break
	Fixtures.choose_solo(_enemy(0))
	assert_eq(GameLoop2.pushes_due(), 0, "an emptyish board has room for the end-of-game bodies")
	assert_true(GameLoop2.push_targets().is_empty(), "so nobody is marked")

func test_shields_stop_a_crash_hit_like_any_other() -> void:
	_pack_to_the_front(4)
	GameState.shields = 1
	GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(GameState.hp, 100, "the hit landed on the shield")
	assert_eq(GameState.shields, 0)

# A WAITING BODY WAITS BESIDE ITS LANE, and walks into that lane when it frees.
func test_a_queued_body_walks_into_the_lane_it_waited_by() -> void:
	var at: Dictionary = _pack_to_the_front(1)
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	var lane: int = _row_of(fresh)
	var want: Array = GameLoop2.queue_target_cells(GameLoop2.entry_for(fresh))
	assert_eq(want, [Vector2i(GameLoop2.grid_cols(), lane)], "it wants the back square of its lane")
	# Free the back square of EVERY lane; it still takes its own.
	for inst in at:
		if (at[inst] as Vector2i).x == GameLoop2.grid_cols():
			GameLoop2.stack.remove_at(GameLoop2._index_of(int(inst)))
	GameLoop2._admit_offgrid()
	assert_eq(Vector2i(Fixtures.col_of(fresh), _row_of(fresh)), Vector2i(GameLoop2.grid_cols(), lane),
		"it walked on where it was waiting")
	assert_true(GameLoop2.queue_target_cells(GameLoop2.entry_for(fresh)).is_empty(),
		"and on the board it wants nothing")

func test_a_body_queued_without_a_crash_still_has_a_lane() -> void:
	# A spawner holds every lane, so nothing crashes; the body still waits by one.
	var cols: int = GameLoop2.grid_cols()
	var spawner: GoalEnemyData = _enemy(0)
	spawner.abilities = [{"id": &"nested_spawner", "amount": 1, "arg": &"", "text": ""}]
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			GameLoop2.summon(spawner if c == cols else _enemy(0), Vector2i(c, row))
	GameLoop2.take_crashes()
	var fresh: int = GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(Fixtures.col_of(fresh), GameLoop2.offgrid_col())
	assert_true(GameLoop2.take_crashes().is_empty(), "no lane reaches you past a spawner")
	assert_between(_row_of(fresh), 0, GameLoop2.grid_rows() - 1, "and it waits by a real lane")
	assert_false(GameLoop2.queue_target_cells(GameLoop2.entry_for(fresh)).is_empty())

func test_a_spawner_holds_its_lane_against_the_crash() -> void:
	# Every lane but one is a lane of summoners that never attack; the crash goes
	# down the one lane it can lean through.
	var cols: int = GameLoop2.grid_cols()
	var spawner: GoalEnemyData = _enemy(5)
	spawner.abilities = [{"id": &"nested_spawner", "amount": 1, "arg": &"", "text": ""}]
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			GameLoop2.summon(spawner if (row != 2 and c == cols) else _enemy(1), Vector2i(c, row))
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.max_hp = 100
	GameState.hp = 100
	GameLoop2.take_crashes()
	GameLoop2.spawn_to_stack(_enemy(0))
	var crashes: Array = GameLoop2.take_crashes()
	assert_eq(crashes.size(), 1)
	assert_eq(int(crashes[0]["row"]), 2, "the only lane without a summoner at its back")

func test_being_shoved_is_not_a_turn() -> void:
	# A body shoved into the front column does not swing for it.
	var cols: int = GameLoop2.grid_cols()
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, cols + 1):
			if row == 0 and c == 1:
				continue
			GameLoop2.summon(_enemy(3), Vector2i(c, row))
	GameState.hp = 10
	GameLoop2.spawn_to_stack(_enemy(0))
	assert_eq(GameState.hp, 10, "the lane stepped up to your face, and nobody swung")

# ---------------------------------------------------------------------------
# The every-fourth-spawn capstone (§19.6)
# ---------------------------------------------------------------------------
#
# A boss on top of whatever else was spawning, replacing the every-third-GAME
# boss round. The composition is the part worth pinning: it does not absorb the
# spawn that triggered it, and it does not cancel itself on a Champion.

func test_the_fourth_spawn_event_lands_a_boss_on_top() -> void:
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	GameLoop2.game_in_play = true
	var before: int = GameLoop2.stack_size()
	GameLoop2.note_spawn_event(&"action", 0)
	assert_true(RunDifficulty.is_boss_spawn(GameState.spawn_events),
		"that spawn closed the band")
	if GameLoop2.stack_size() == before:
		pending("no boss in the roster for this type/tier")
		return
	var found := false
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry.get("enemy")
		if e != null and e.is_boss():
			found = true
	assert_true(found, "and a boss is standing on the board because of it")


# The capstone belongs to the event that triggered it rather than being one of
# its own — counting it would make every third event count double and the ladder
# run away from the rule that describes it.
func test_the_capstone_is_not_a_spawn_event_of_its_own() -> void:
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	GameLoop2.game_in_play = true
	GameLoop2.note_spawn_event(&"action", 0)
	assert_eq(GameState.spawn_events, RunDifficulty.GAMES_PER_TIER,
		"one event happened, whatever it put on the board")


func test_an_ordinary_spawn_lands_no_boss() -> void:
	GameState.spawn_events = 0
	GameLoop2.game_in_play = true
	GameLoop2.note_spawn_event(&"action", 0)
	assert_false(RunDifficulty.is_boss_spawn(GameState.spawn_events),
		"the first spawn does not close a band")
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry.get("enemy")
		assert_false(e != null and e.is_boss(),
			"nothing put a boss up on an ordinary spawn")


# AN END-OF-GAME SPAWN CAN BE THE FOURTH ONE, so a boss walks on with the bodies
# a game's end stood up.
func test_an_end_of_game_spawn_can_be_the_one_that_closes_the_band() -> void:
	if not _stand_for_end(2):
		pending("the catalog could not stand the run 2 hops out")
		return
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	if GameLoop2._land_end_of_game_bodies(3) == 0:
		pending("the goal-enemy roster could not supply a body for this type/tier")
		return
	assert_true(RunDifficulty.is_boss_spawn(GameState.spawn_events),
		"the end of the game closed the band")
	var bosses := 0
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry.get("enemy")
		if e != null and e.is_boss():
			bosses += 1
	if bosses == 0:
		pending("no boss in the roster for this type/tier")
		return
	assert_eq(bosses, 1, "a boss walked on, on top of the game's own bodies")

# --- the lost-run spawn (§3.2) ------------------------------------------------

func test_the_lost_run_spawn_climbs_25_50_75_100() -> void:
	GameLoop2.lost_run_spawn_ladder = GameLoop2.LOST_RUN_SPAWN_CHANCES.duplicate()
	var seen: Array = []
	for step in range(5):
		GameLoop2.lost_run_spawn_step = step
		seen.append(GameLoop2.lost_run_spawn_chance())
	assert_eq(seen, [0.25, 0.5, 0.75, 1.0, 1.0], "the first is not free, and it holds at certain")

# LUCK LEANS ON IT the way it leans on every bad roll (Favour.LOW): each point is a
# coin, each heads another roll, and the body walks on only if every roll hits. The
# number quoted is the closed form of that, so the button reads what gets rolled.
func test_luck_lowers_the_lost_run_spawn_chance() -> void:
	GameLoop2.lost_run_spawn_ladder = GameLoop2.LOST_RUN_SPAWN_CHANCES.duplicate()
	GameLoop2.lost_run_spawn_step = 1
	GameState.luck = 0
	assert_almost_eq(GameLoop2.lost_run_spawn_chance(), 0.5, 0.0001, "0 Luck is the ladder")
	GameState.luck = 2
	assert_almost_eq(GameLoop2.lost_run_spawn_chance(), 0.25, 0.0001,
		"2 Luck is one sure reroll, keep the better: 0.5^2")
	GameState.luck = -2
	assert_almost_eq(GameLoop2.lost_run_spawn_chance(), 0.75, 0.0001,
		"negative Luck pushes it the other way: 1 - 0.5^2")
	GameState.luck = 2
	GameLoop2.lost_run_spawn_step = 0
	assert_almost_eq(GameLoop2.lost_run_spawn_chance(), 0.0625, 0.0001,
		"the first lost run is not free, but Luck shaves it: 0.25^2")
	GameState.luck = 5
	GameLoop2.lost_run_spawn_step = 3
	assert_almost_eq(GameLoop2.lost_run_spawn_chance(), 1.0, 0.0001,
		"and the last rung is still certain — Luck shortens the streak, not the ceiling")

func test_the_lost_run_spawn_roll_obeys_luck() -> void:
	GameState.current_game_id = &"slay_the_spire"
	GameLoop2.lost_run_spawn_ladder = [0.5]
	# 40 Luck makes a 50% rung about 0.0005% — thirty rolls that never land.
	GameState.luck = 40
	var spawned: int = 0
	for _i in range(30):
		if GameLoop2._roll_lost_run_spawn() > 0:
			spawned += 1
	assert_eq(spawned, 0, "Luck kept every one of them off the board")

func test_a_certain_lost_run_spawn_stands_a_body_up_and_starts_over() -> void:
	var _a: int = Fixtures.choose_solo(_enemy(1))
	GameState.current_game_id = &"slay_the_spire"
	GameLoop2.lost_run_spawn_ladder = GameLoop2.LOST_RUN_SPAWN_CHANCES.duplicate()
	GameLoop2.lost_run_spawn_step = 3
	var before: int = GameLoop2.stack.size()
	GameLoop2.log_attempt()
	assert_eq(GameLoop2.stack.size(), before + 1, "100%: a body walked on")
	assert_gt(int(GameLoop2.last_attempt_turn.get("lost_run_spawn", 0)), 0,
		"and the turn's result names it")
	assert_eq(GameLoop2.lost_run_spawn_step, 0, "the chance drops back to the first rung")

func test_a_reset_puts_the_ladder_back() -> void:
	GameLoop2.reset()
	assert_eq(GameLoop2.lost_run_spawn_ladder, GameLoop2.LOST_RUN_SPAWN_CHANCES,
		"a suite's disarm never outlives the run it was made in")

func test_a_new_game_resets_the_lost_run_spawn() -> void:
	var _a: int = Fixtures.choose_solo(_enemy(1))
	GameLoop2.lost_run_spawn_step = 2
	GameLoop2.beat_game(true)
	assert_eq(GameLoop2.lost_run_spawn_step, 0, "it is a fact about the game in play")

func test_undoing_a_lost_run_puts_the_spawn_chance_back() -> void:
	var _a: int = Fixtures.choose_solo(_enemy(1))
	GameState.current_game_id = &"slay_the_spire"
	GameLoop2.lost_run_spawn_ladder = GameLoop2.LOST_RUN_SPAWN_CHANCES.duplicate()
	GameLoop2.lost_run_spawn_step = 3
	var before: int = GameLoop2.stack.size()
	GameLoop2.log_attempt()
	var events: int = GameState.spawn_events
	GameLoop2.undo_attempt()
	assert_eq(GameLoop2.lost_run_spawn_step, 3, "the rung comes back with the turn")
	assert_eq(GameState.spawn_events, events - 1, "and so does the spawn event")
	assert_eq(GameLoop2.stack.size(), before, "and the body that walked on goes")

# THE FIRST LOST RUN IS NOT FREE (§3.2) — a free one was the lost run Luck could
# do nothing about. A miss still climbs a rung.
func test_the_first_lost_run_of_a_game_can_spawn_and_a_miss_climbs() -> void:
	var _a: int = Fixtures.choose_solo(_enemy(1))
	GameState.current_game_id = &"slay_the_spire"
	GameLoop2.lost_run_spawn_ladder = GameLoop2.LOST_RUN_SPAWN_CHANCES.duplicate()
	assert_eq(GameLoop2.lost_run_spawn_step, 0, "a fresh game stands on the first rung")
	assert_almost_eq(GameLoop2.lost_run_spawn_chance(), 0.25, 0.0001, "which is 25%, not 0%")
	# A rung of 0% is a certain miss, so the climb itself is deterministic.
	GameLoop2.lost_run_spawn_ladder = [0.0, 0.5]
	var before: int = GameLoop2.stack.size()
	GameLoop2.log_attempt()
	assert_eq(GameLoop2.stack.size(), before, "a miss stands nothing up")
	assert_eq(GameLoop2.lost_run_spawn_step, 1, "and the next lost run is a rung higher")

func test_a_lost_run_spawn_is_a_spawn_event() -> void:
	var _a: int = Fixtures.choose_solo(_enemy(1))
	GameState.current_game_id = &"slay_the_spire"
	GameLoop2.lost_run_spawn_ladder = [1.0]
	var events: int = GameState.spawn_events
	GameLoop2.log_attempt()
	assert_eq(GameState.spawn_events, events + 1, "it ticks the ladder like every spawn")

func test_a_lost_run_can_bring_the_boss_and_grow_the_board_outward() -> void:
	var front: int = Fixtures.choose_solo(_enemy(1))
	GameState.current_game_id = &"slay_the_spire"
	_entry(front)["col"] = 2
	_entry(front)["row"] = 0
	# One short of the difficulty up, so this spawn is the fourth.
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	var cols: int = GameLoop2.grid_cols()
	GameLoop2.lost_run_spawn_ladder = [1.0]
	assert_true(GameLoop2.lost_run_may_bring_boss(), "the board can warn about it")
	GameLoop2.log_attempt()
	assert_gt(GameLoop2.grid_cols(), cols, "the tier stepped and the board grew")
	assert_true(GameLoop2.stack.any(func(e): return (e["enemy"] as GoalEnemyData).is_boss()),
		"and a boss walked on, mid-game")
	var e: Dictionary = _entry(front)
	assert_eq([int(e.get("col", 0)), int(e.get("row", -1))], [1, 0],
		"the body already standing only made the step its turn gave it — growth is outward")

# THE CHANCE NEVER CARRIES INTO THE NEXT GAME, whatever way this one ended — so
# there is nothing to gain by losing on purpose to bank a rung for later.
func test_a_lost_or_escaped_game_resets_the_lost_run_spawn_too() -> void:
	var _a: int = Fixtures.choose_solo(_enemy(1))
	GameLoop2.lost_run_spawn_step = 3
	GameLoop2.beat_game(false)
	assert_eq(GameLoop2.lost_run_spawn_step, 0, "a game handed in unbeaten starts the next at 0%")

func test_choosing_a_game_resets_the_lost_run_spawn() -> void:
	GameLoop2.lost_run_spawn_step = 3
	var _a: int = Fixtures.choose_solo(_enemy(1))
	assert_eq(GameLoop2.lost_run_spawn_step, 0, "a new game always opens on the free rung")

# THE BOARD'S REWARD STRIP reads what the report would pay, never spends it.
func test_the_reward_preview_is_what_a_win_would_claim() -> void:
	GameLoop2.chest_points = 3
	var preview: Dictionary = GameLoop2.reward_preview()
	assert_eq(GameLoop2.chest_points, 3, "a preview spends nothing")
	var claimed: Array = GameLoop2.claim_chests(true)
	assert_eq((preview["chests"] as Array).size(), 1)
	assert_eq(preview["chests"], Data.chest_reward_sizes(int(claimed[0]["points"])),
		"the strip shows the chest the win then pays")
