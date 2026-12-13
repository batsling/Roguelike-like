extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# FREEZE ON THE BOARD (the owner, 12 Dec 2026): "a luck based 10% chance to not
# take their turn which increases by another 10% for each stack". The statuses
# sheet's Enemy Combat Effect is `skip_chance +{10*X}`; GameLoop2 rolls it once
# per turn through Stats.roll_chance (Favour.HIGH) and a hit spends the body's
# turn the way a Stun does — without laying any Stun.

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 40
	GameState.hp = 40
	GameState.shields = 0
	GameState.bonus_shields = 0

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func _freeze(inst: int, stacks: int) -> void:
	GameLoop2.apply_status_to(inst, &"freeze", stacks)

func test_freeze_is_ten_percent_a_stack() -> void:
	var f: StatusData = Data.get_status(&"freeze")
	assert_eq(f.combat_bonus(&"skip_chance", 1), 10)
	assert_eq(f.combat_bonus(&"skip_chance", 3), 30)
	assert_false(f.skips_turn(), "a chance, not a sure skip like Stun")
	assert_string_contains(f.combat_line(2), "20% chance to lose its turn")

func test_the_chance_reads_off_the_body_and_caps_at_100() -> void:
	var inst: int = Fixtures.body(Vector2i(3, 0))
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(GameLoop2.skip_chance(entry), 0, "nothing without Freeze")
	_freeze(inst, 4)
	assert_eq(GameLoop2.skip_chance(entry), 40)
	_freeze(inst, 10)
	assert_eq(GameLoop2.skip_chance(entry), 100, "capped at a sure thing")

func test_a_body_frozen_solid_loses_its_turn() -> void:
	var inst: int = Fixtures.body(Vector2i(1, 0))
	_freeze(inst, 10)
	var res: Dictionary = GameLoop2.attempt_turn()
	assert_eq(GameState.hp, 40, "it did not swing")
	var mine: Array = (res["attacks"] as Array).filter(
		func(a): return int(a.get("instance", 0)) == inst)
	assert_eq(mine.size(), 1)
	assert_true(bool(mine[0].get("frozen", false)), "logged as frozen")
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"stun"), 0,
		"and no Stun was laid")

func test_a_body_frozen_solid_does_not_step() -> void:
	var inst: int = Fixtures.body(Vector2i(3, 1))
	_freeze(inst, 10)
	GameLoop2.attempt_turn()
	assert_eq(Fixtures.col_of(inst), 3, "it held its square")

func test_an_unfrozen_body_acts() -> void:
	var inst: int = Fixtures.body(Vector2i(1, 2))
	GameLoop2.attempt_turn()
	assert_lt(GameState.hp, 40, "it swung")
	assert_true(GameLoop2._index_of(inst) >= 0)

func test_one_stack_skips_about_one_turn_in_ten() -> void:
	# 2,000 rolls at 10%, Luck 0: well inside 6%..14% unless the roll is broken.
	var inst: int = Fixtures.body(Vector2i(3, 0))
	_freeze(inst, 1)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	var hits: int = 0
	for _i in range(2000):
		if GameLoop2._frozen_out(entry):
			hits += 1
	assert_between(hits, 120, 280, "got %d of 2000" % hits)
