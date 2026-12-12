extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# FLYING (the owner, 12 Dec 2026) — an ability on enemies and bosses: tiles and
# units tagged `ground` do nothing to a body that flies. Ice, Web and Glass are
# ground, and so is the Landmine; Fire is not, and still burns it. A flyer is
# still blocked by a poop or a frozen body like anything else.

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 20
	GameState.hp = 20

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func _flyer(cell: Vector2i) -> int:
	var inst: int = Fixtures.body(cell)
	assert_true(GameLoop2.grant_ability(inst, &"flying"), "it flies")
	return inst

func _stacks(inst: int, status: StringName) -> int:
	return GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), status)

# --- the content -----------------------------------------------------------------

func test_flying_is_an_ability_with_the_flying_op() -> void:
	var a: AbilityData = Data.get_ability(&"flying")
	assert_not_null(a, "Flying is in the abilities sheet")
	if a == null:
		return
	assert_true(a.has_op(&"flying"), "and declares the `flying` op")

func test_ice_web_and_glass_are_ground_and_fire_is_not() -> void:
	for id in [&"ice", &"web", &"glass"]:
		assert_true(Data.get_tile(id).is_ground(), "%s is ground" % id)
	assert_false(Data.get_tile(&"fire").is_ground(), "fire is not")
	assert_true(Data.get_unit(&"landmine").has_tag(&"ground"), "a Landmine is ground")
	assert_false(Data.get_unit(&"poop").has_tag(&"ground"), "a poop is not")

func test_the_sheet_gives_some_enemies_flying() -> void:
	var fliers: Array = []
	for e in Data.all_goal_enemies():
		for row in (e as GoalEnemyData).abilities:
			if StringName(row.get("id", &"")) == &"flying":
				fliers.append(e.id)
	assert_true(fliers.has(&"bullat"), "the Bullat flies (got %s)" % [fliers])

# --- the ground passes it by ----------------------------------------------------

func test_a_flyer_crosses_ice_without_freezing_or_sliding() -> void:
	assert_true(GameLoop2.apply_tile(Vector2i(2, 0), &"ice"))
	var inst: int = _flyer(Vector2i(3, 0))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 2, "one step onto the ice, and no slide on")
	assert_eq(_stacks(inst, &"freeze"), 0, "no Freeze")

func test_a_flyer_is_not_caught_by_a_web_and_the_web_stays() -> void:
	assert_true(GameLoop2.apply_tile(Vector2i(2, 1), &"web"))
	var inst: int = _flyer(Vector2i(3, 1))
	GameLoop2._advance_stack()
	assert_eq(_stacks(inst, &"stun"), 0, "no Stun")
	assert_true(GameLoop2.tiles.has(Vector2i(2, 1)), "the web is still there")

func test_a_flyer_is_not_cut_by_glass() -> void:
	assert_true(GameLoop2.apply_tile(Vector2i(2, 2), &"glass"))
	var inst: int = _flyer(Vector2i(3, 2))
	GameLoop2._advance_stack()
	assert_eq(_stacks(inst, &"bleed"), 0, "no Bleed")

func test_a_flyer_does_not_set_off_a_landmine() -> void:
	assert_true(GameLoop2.apply_unit(Vector2i(2, 3), &"landmine"))
	var inst: int = _flyer(Vector2i(3, 3))
	GameLoop2._advance_stack()
	assert_true(GameLoop2.units.has(Vector2i(2, 3)), "the mine is still armed")
	assert_true(GameLoop2._index_of(inst) >= 0, "and the flyer is alive")

func test_ground_laid_under_a_flyer_does_nothing_to_it() -> void:
	var inst: int = _flyer(Vector2i(2, 0))
	assert_true(GameLoop2.apply_tile(Vector2i(2, 0), &"web"))
	assert_eq(_stacks(inst, &"stun"), 0, "a web laid under it catches nothing")

func test_fire_still_burns_a_flyer() -> void:
	assert_true(GameLoop2.apply_tile(Vector2i(2, 1), &"fire"))
	var inst: int = _flyer(Vector2i(3, 1))
	GameLoop2._advance_stack()
	assert_eq(_stacks(inst, &"burn"), 1, "fire is not ground: +1 Burn")

func test_a_walker_still_freezes_on_the_same_ice() -> void:
	assert_true(GameLoop2.apply_tile(Vector2i(2, 2), &"ice"))
	var inst: int = Fixtures.body(Vector2i(3, 2))
	GameLoop2._advance_stack()
	assert_eq(_stacks(inst, &"freeze"), 1, "without Flying the ice bites")

func test_a_poop_still_blocks_a_flyer() -> void:
	assert_true(GameLoop2.apply_unit(Vector2i(2, 3), &"poop"))
	var inst: int = _flyer(Vector2i(3, 3))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 3, "it does not fly over a blocking unit")
