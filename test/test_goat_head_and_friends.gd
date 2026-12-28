extends GutTest

# Goat Head, Bundle of Fireworks, Permafrost and Stone Calendar (the owner, 27 Dec
# 2026), and what they needed of the undo and the save.

const Fixtures := preload("res://test/helpers/fixtures.gd")

var _rng: RandomNumberGenerator

func before_each() -> void:
	_start()
	_rng = Fixtures.rng(7)

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func _start(player: StringName = &"") -> void:
	GameState.reset_run()
	GameLoop2.reset()
	if player != &"":
		GameState.player_id = player
	GameState.games_played = 3

func _enemy(id: StringName) -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = id
	e.display_name = String(id)
	e.health = 1
	return e

func _bodies(n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(GameLoop2.spawn_to_stack(_enemy(StringName("dummy_%d" % i))))
	return out

func _stun(inst: int) -> int:
	return GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"stun")

func _total_stun(bodies: Array) -> int:
	return bodies.reduce(func(sum, inst): return sum + _stun(inst), 0)

# --- the sheet ---------------------------------------------------------------

func test_the_four_are_what_the_owner_asked_for() -> void:
	var want := {
		&"goat_head": [ItemData.Rarity.RARE, ["goat"]],
		&"bundle_of_fireworks": [ItemData.Rarity.COMMON, []],
		&"permafrost": [ItemData.Rarity.COMMON, ["snow"]],
		&"stone_calendar": [ItemData.Rarity.RARE, ["stone"]],
	}
	for id in want:
		var it: ItemData = Data.get_item2(id)
		assert_not_null(it, String(id))
		if it == null:
			continue
		assert_eq(int(it.rarity), int(want[id][0]), "%s's rarity" % id)
		assert_eq(Array(it.tags), want[id][1], "%s's tags" % id)
		assert_not_null(it.image, "%s has its art" % id)
	assert_true(Data.get_item2(&"goat_head").in_pool(DealRooms.DEVIL))
	assert_true(Data.get_item2(&"stone_calendar").is_incremental())

# --- Goat Head ---------------------------------------------------------------

func test_goat_head_opens_a_door_after_every_difficulty_up() -> void:
	Fixtures.give(self, &"goat_head")
	assert_true(DealRooms.chip_active(), "the odds are shown")
	assert_false(DealRooms.roll_after_game(_rng, 3), "no difficulty up yet")
	for floor_n in 4:
		DealRooms.note_new_floor()
		assert_eq(DealRooms.chip_chance(), 100.0)
		assert_true(DealRooms.roll_after_game(_rng, 3), "difficulty up %d" % (floor_n + 1))
		DealRooms.open_door(_rng)
		DealRooms.close_room()
		assert_false(DealRooms.roll_after_game(_rng, 3), "once each")

func test_goat_head_opens_batsaacs_door_even_when_hurt() -> void:
	_start(&"batsaac")
	assert_true(DealRooms.active(), "the player with the deal mechanic")
	Fixtures.give(self, &"goat_head")
	for floor_n in 4:
		DealRooms.note_new_floor()
		GameState.change_hp(-1, GameState.HEALTH_SOURCE_ENEMY_ATTACK)
		assert_false(DealRooms.clean_game())
		assert_true(DealRooms.roll_after_game(_rng, 3), "difficulty up %d" % (floor_n + 1))
		DealRooms.open_door(_rng)
		DealRooms.close_room()
		assert_false(DealRooms.roll_after_game(_rng, 3), "and none in the floor's other games")

func test_goat_head_taken_mid_floor_waits_for_the_next_difficulty_up() -> void:
	for player in [&"", &"batsaac"]:
		_start(player)
		DealRooms.note_new_floor()
		GameState.change_hp(-1, GameState.HEALTH_SOURCE_ENEMY_ATTACK)
		assert_false(DealRooms.roll_after_game(_rng, 3), "without it, hurt: none")
		Fixtures.give(self, &"goat_head")
		assert_false(DealRooms.roll_after_game(_rng, 3), "this floor's report has been and gone")
		DealRooms.note_new_floor()
		assert_true(DealRooms.roll_after_game(_rng, 3))

func test_a_second_goat_head_changes_nothing() -> void:
	Fixtures.give(self, &"goat_head")
	Fixtures.give(self, &"goat_head")
	DealRooms.note_new_floor()
	assert_eq(DealRooms.chip_chance(), 100.0)
	assert_true(DealRooms.roll_after_game(_rng, 3))
	assert_false(DealRooms.roll_after_game(_rng, 3), "one door, not two")

# --- Bundle of Fireworks -----------------------------------------------------

func test_a_chest_opened_stuns_one_enemy_a_copy() -> void:
	var bodies: Array = _bodies(3)
	Fixtures.give(self, &"bundle_of_fireworks")
	ChestLoot.open(null, ChestLoot.make([]), 0)
	assert_eq(_total_stun(bodies), 1)
	Fixtures.give(self, &"bundle_of_fireworks")
	ChestLoot.open(null, ChestLoot.make([]), 0)
	assert_eq(_total_stun(bodies), 3, "two copies, two more")

func test_two_fireworks_roll_their_targets_separately() -> void:
	Fixtures.give(self, &"bundle_of_fireworks")
	Fixtures.give(self, &"bundle_of_fireworks")
	var bodies: Array = _bodies(2)
	seed(11)
	var split := 0
	var same := 0
	for i in 60:
		var before: int = _stun(bodies[0])
		TriggerBus.chest_opened.emit({"chest": {}})
		if _stun(bodies[0]) - before == 1:
			split += 1
		else:
			same += 1
	assert_gt(split, 0, "sometimes one each")
	assert_gt(same, 0, "sometimes both on one")

func test_fireworks_over_an_empty_board_do_nothing() -> void:
	Fixtures.give(self, &"bundle_of_fireworks")
	ChestLoot.open(null, ChestLoot.make([]), 0)
	assert_true(GameLoop2.stack.is_empty())

# --- Permafrost --------------------------------------------------------------

func test_permafrost_pays_for_the_first_defeat_of_each_game() -> void:
	Fixtures.give(self, &"permafrost")
	GameState.shields = 0
	TriggerBus.enemy_killed.emit({})
	TriggerBus.enemy_killed.emit({})
	assert_eq(GameState.shields, 1, "the first only")
	GameState.games_played += 1
	TriggerBus.enemy_killed.emit({})
	assert_eq(GameState.shields, 2, "and again at the next game")

func test_a_reload_does_not_let_permafrost_pay_twice() -> void:
	Fixtures.give(self, &"permafrost")
	TriggerBus.enemy_killed.emit({})
	var saved = JSON.parse_string(JSON.stringify(
		SaveSystem._serialize_inventory(GameState.inventory)))
	GameState.inventory = SaveSystem._resolve_inventory(saved)
	GameState.shields = 0
	TriggerBus.enemy_killed.emit({})
	assert_eq(GameState.shields, 0)

func test_an_undone_defeat_gives_permafrost_back() -> void:
	Fixtures.give(self, &"permafrost")
	GameState.shields = 0
	var snap: Dictionary = GameState.snapshot_run_resources()
	TriggerBus.enemy_killed.emit({})
	GameState.restore_run_resources(snap)
	assert_eq(GameState.shields, 0)
	TriggerBus.enemy_killed.emit({})
	assert_eq(GameState.shields, 1, "the defeat was taken back, so it can still pay")

# --- Stone Calendar ----------------------------------------------------------

func test_stone_calendar_counts_seven_lost_runs_across_games() -> void:
	var cal: ItemData = Fixtures.give(self, &"stone_calendar")
	var bodies: Array = _bodies(3)
	for i in 6:
		if i == 3:
			GameState.games_played += 1
		TriggerBus.run_lost.emit({"goals_met": 0})
	assert_eq(_total_stun(bodies), 0, "six is not seven")
	assert_eq(cal.counter_value, 6, "counted from game to game")
	TriggerBus.run_lost.emit({"goals_met": 0})
	assert_eq(bodies.map(_stun), [2, 2, 2])
	assert_eq(cal.counter_value, 0, "and it starts again")

func test_an_undone_lost_run_is_not_counted() -> void:
	var cal: ItemData = Fixtures.give(self, &"stone_calendar")
	Fixtures.choose_solo(_enemy(&"dummy"))
	GameState.max_hp = 50
	GameState.hp = 50
	GameLoop2.log_attempt()
	assert_eq(cal.counter_value, 1)
	GameLoop2.undo_attempt()
	assert_eq(cal.counter_value, 0)
