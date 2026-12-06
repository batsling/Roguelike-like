extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# THE GLASS TILE (Mewgenics; the owner, 6 Dec 2026) — docs/games-first-redesign.md
# §17. "Enemies that walk through or attack on it should get 1 bleed": +1 Bleed for
# a body that ENTERS the square, and +1 for a body that SWINGS while standing on it
# (the `enemy_attacks` trigger, new with it). Drawn as Fire is, a strip OVER the
# body, standing on the square's bottom edge.
#
# The attack's stack lands AFTER the swing has rolled and worn its own Bleed, so a
# body fighting from glass carries exactly one stack into each swing: one coin
# flip per swing, never two.

const GLASS := &"glass"

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 40
	GameState.hp = 40
	GameState.push = 0

func after_each() -> void:
	randomize()
	GameState.reset_run()
	GameLoop2.reset()

func _glass(cells: Array) -> void:
	for c in cells:
		assert_true(GameLoop2.apply_tile(c, GLASS), "glass on %s" % c)

func _bleed_of(inst: int) -> int:
	return GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"bleed")

# A body with Health to spare, so its own Bleed never takes it off the board
# mid-test.
func _sturdy(cell: Vector2i) -> int:
	var inst: int = Fixtures.body(cell)
	GameLoop2.entry_for(inst)["health"] = 99
	GameLoop2.entry_for(inst)["max_health"] = 99
	return inst

func _health_of(inst: int) -> int:
	return int(GameLoop2.entry_for(inst).get("health", 0))

# --- the content -----------------------------------------------------------------

func test_glass_reads_as_authored() -> void:
	var t: TileEffectData = Data.get_tile(GLASS)
	assert_not_null(t, "Glass is in the catalog")
	assert_false(t.is_floor(), "a strip over the body, as Fire is drawn")
	for trigger in [GameLoop2.ON_ENTER, GameLoop2.ON_ATTACK]:
		var effects: Array = t.effects_for(trigger)
		assert_eq(effects.size(), 1, "one effect on %s" % trigger)
		assert_eq(String(effects[0].get("status", "")), "bleed", "a Bleed on %s" % trigger)
		assert_eq(int(effects[0].get("value", 0)), 1, "one stack on %s" % trigger)
	assert_false(t.has_trigger(GameLoop2.ON_TURN_START),
		"standing still on it is free: Bleed only matters to a body that swings")
	assert_eq(t.decay_games, 3, "three games, as Fire")
	assert_not_null(t.image, "with Mewgenics' glass")

# --- walking onto it ---------------------------------------------------------------

func test_a_body_stepping_onto_glass_gains_a_bleed() -> void:
	_glass([Vector2i(2, 0)])
	var inst: int = _sturdy(Vector2i(3, 0))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 2, "onto the glass")
	assert_eq(_bleed_of(inst), 1, "+1 Bleed for the square it entered")

func test_walking_through_two_squares_of_glass_is_two_bleed() -> void:
	_glass([Vector2i(3, 1), Vector2i(2, 1)])
	var inst: int = _sturdy(Vector2i(4, 1))
	GameLoop2._advance_stack()
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 2)
	assert_eq(_bleed_of(inst), 2, "a stack per square entered, kept until it swings")

func test_glass_laid_under_a_body_cuts_it_on_the_spot() -> void:
	var inst: int = _sturdy(Vector2i(2, 1))
	_glass([Vector2i(2, 1)])
	assert_eq(_bleed_of(inst), 1, "the ground arriving under it counts as entering")

# --- fighting from it ----------------------------------------------------------------

func test_a_body_that_swings_from_glass_gains_a_bleed() -> void:
	_glass([Vector2i(1, 0)])
	var inst: int = _sturdy(Vector2i(1, 0))
	assert_eq(_bleed_of(inst), 0, "parked there, not walked in")
	var hp: int = GameState.hp
	GameLoop2.attempt_turn()
	assert_lt(GameState.hp, hp, "it swung")
	assert_eq(_bleed_of(inst), 1, "and the glass cut it for swinging")

func test_a_body_fighting_from_glass_holds_one_stack_and_rolls_once_a_swing() -> void:
	_glass([Vector2i(1, 2)])
	var inst: int = _sturdy(Vector2i(1, 2))
	GameLoop2.apply_status_to(inst, &"bleed", 1)
	for i in range(12):
		var before: int = _health_of(inst)
		GameLoop2.attempt_turn()
		assert_lte(before - _health_of(inst), 1,
			"one stack carried into the swing is one roll for 1 (turn %d)" % i)
		assert_eq(_bleed_of(inst), 1,
			"the swing wore one and the glass gave one back (turn %d)" % i)

func test_a_body_standing_on_glass_without_swinging_is_not_cut() -> void:
	_glass([Vector2i(2, 3)])
	_sturdy(Vector2i(1, 3))           # in its way, so it neither steps nor swings
	var inst: int = _sturdy(Vector2i(2, 3))
	GameLoop2.attempt_turn()
	assert_eq(Fixtures.col_of(inst), 2, "it could not step")
	assert_eq(_bleed_of(inst), 0, "standing on glass costs nothing; swinging does")

func test_a_body_its_own_bleed_kills_is_not_cut_afterwards() -> void:
	_glass([Vector2i(1, 1)])
	var inst: int = Fixtures.body(Vector2i(1, 1))
	GameLoop2.entry_for(inst)["health"] = 1
	# Thirty coin flips: the chance none of them bites is 2^-30.
	GameLoop2.apply_status_to(inst, &"bleed", 30)
	GameLoop2.attempt_turn()
	assert_eq(GameLoop2.entry_for(inst), {}, "it bled out on its own swing")

# --- the board ---------------------------------------------------------------------

func test_glass_is_drawn_over_the_body_on_the_bottom_of_the_square() -> void:
	_glass([Vector2i(2, 0)])
	Fixtures.body(Vector2i(2, 0))
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.refresh()
	assert_eq(board._tile_layer.get_child_count(), 1, "a strip, in the layer over the bodies")
	var holder: Control = board._tile_layer.get_child(0)
	var cell_bottom: float = board._cell_pos(0, 2).y + board._cell
	assert_eq(holder.position.y + holder.size.y, cell_bottom,
		"the strip ends on the square's bottom edge")
	var art: TextureRect = holder.get_child(0)
	assert_eq(art.position.y + art.size.y, holder.size.y,
		"and the glass stands on it rather than floating in the middle")
	assert_almost_eq(art.position.x + art.size.x / 2.0, holder.size.x / 2.0, 1.0,
		"centred across")

func test_art_wider_than_the_strip_still_stands_on_the_bottom() -> void:
	# A 6:1 picture in a 2:1 strip fits by its width and comes out shorter than the
	# strip — the case KEEP_ASPECT_CENTERED used to float in the middle.
	var r: Rect2 = BattlefieldView.strip_art_rect(Vector2(300, 50), 94, 47)
	assert_eq(r.size, Vector2(94, 16), "as big as fits, uncropped")
	assert_eq(r.position.y + r.size.y, 47.0, "its bottom edge on the strip's")
	var tall: Rect2 = BattlefieldView.strip_art_rect(Vector2(100, 100), 94, 47)
	assert_eq(tall.size, Vector2(47, 47), "a square picture fits by height")
	assert_eq(tall.position, Vector2(24, 0), "centred across, filling the strip")
