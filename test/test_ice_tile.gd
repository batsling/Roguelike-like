extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# THE ICE TILE (the owner, 30 Nov 2026) — docs/games-first-redesign.md §17 and
# §13.1 (Freeze). A second way to freeze: an enemy that ENTERS ice — walking, a
# push, a shove — gains 1 Freeze and slides on the way it came until something
# blocks it or it is off the ice. A frozen body pushed onto ice slides too.
# Drawn as Crypt of the NecroDancer draws its floors: the whole square, under the
# body.

const ICE := &"ice"

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 20
	GameState.hp = 20
	GameState.push = 0

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func _ice(cells: Array) -> void:
	for c in cells:
		assert_true(GameLoop2.apply_tile(c, ICE), "ice on %s" % c)

func _freeze_of(inst: int) -> int:
	return GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"freeze")

# --- the content -----------------------------------------------------------------

func test_the_ice_tile_reads_as_authored() -> void:
	var t: TileEffectData = Data.get_tile(ICE)
	assert_not_null(t, "Ice is in the catalog")
	assert_true(t.is_floor(), "drawn as the floor, under the body")
	assert_true(t.slides(), "it slides what enters it")
	assert_eq(t.decay_games, 0, "no clock: it stays until something removes it")
	assert_false(t.decay_on_trigger, "and catching something does not spend it")
	assert_not_null(t.image)
	assert_eq(t.image.get_width(), 24, "NecroDancer's ice at its native 24 px")
	assert_false(Data.get_tile(&"fire").is_floor(), "fire is still a strip over the body")

# --- a body walking onto it --------------------------------------------------------

func test_a_body_stepping_onto_ice_gains_freeze_and_slides_on() -> void:
	_ice([Vector2i(2, 0)])
	var inst: int = Fixtures.body(Vector2i(3, 0))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 1, "onto the ice at 2, and slid on to 1")
	assert_eq(_freeze_of(inst), 1, "+1 Freeze for the ice it entered")

func test_each_square_of_ice_it_slides_onto_adds_freeze() -> void:
	_ice([Vector2i(2, 1), Vector2i(1, 1)])
	var inst: int = Fixtures.body(Vector2i(3, 1))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 1, "to the front, where the board ends")
	assert_eq(_freeze_of(inst), 2, "two squares of ice entered, two Freeze")

func test_the_slide_stops_at_a_body() -> void:
	_ice([Vector2i(2, 2)])
	var blocker: int = Fixtures.body(Vector2i(1, 2))
	GameLoop2.entry_for(blocker)["abilities"] = []
	var inst: int = Fixtures.body(Vector2i(3, 2))
	# Only the walker moves: park the blocker where nothing walks it.
	GameLoop2.stun(blocker, 5, false)
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 2, "it slid nowhere: the square ahead is taken")
	assert_eq(_freeze_of(inst), 1, "but it still entered the ice")

func test_the_slide_stops_at_a_blocking_unit() -> void:
	_ice([Vector2i(2, 3)])
	GameLoop2.apply_unit(Vector2i(1, 3), &"poop")
	var inst: int = Fixtures.body(Vector2i(3, 3))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 2, "a poop ahead stops the slide")

# --- pushed onto it ----------------------------------------------------------------

func test_a_body_pushed_onto_ice_slides_the_way_it_was_pushed() -> void:
	_ice([Vector2i(2, 1)])
	var inst: int = Fixtures.body(Vector2i(2, 0))
	GameState.push = 1
	assert_true(GameLoop2.push(inst, GameLoop2.PUSH_DOWN), "pushed down onto the ice")
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(int(entry["row"]), 2, "and slid on down a lane, off the ice")
	assert_eq(_freeze_of(inst), 1)

func test_a_body_walking_onto_the_board_onto_ice_slides_forward() -> void:
	# The owner, 30 Nov 2026: walking onto the board into ice still moves it.
	var back: int = GameLoop2.grid_cols()
	for r in range(GameLoop2.grid_rows()):
		_ice([Vector2i(back, r)])
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.health = 3
	var inst: int = GameLoop2.spawn_to_stack(e)
	assert_eq(Fixtures.col_of(inst), back - 1, "onto the ice at the back, and slid on one")
	assert_eq(_freeze_of(inst), 1)

func test_a_body_put_down_on_ice_does_not_slide() -> void:
	# A teleport has no way it came.
	var inst: int = Fixtures.body(Vector2i(3, 1))
	_ice([Vector2i(1, 3)])
	var entry: Dictionary = GameLoop2.entry_for(inst)
	GameLoop2._move_entry(entry, 3, 1)
	assert_eq(Vector2i(int(entry["col"]), int(entry["row"])), Vector2i(1, 3), "it stays where it was put")
	assert_eq(_freeze_of(inst), 1, "frozen, all the same")

func test_ice_outlasts_any_number_of_games() -> void:
	_ice([Vector2i(2, 2)])
	for _i in range(6):
		Fixtures.shut_failure_tap()
		GameLoop2.beat_game(false)
	assert_true(GameLoop2.tiles.has(Vector2i(2, 2)), "still there six games on")
	assert_true(String(Data.get_tile(ICE).hover_card(0)["pips"][0]["text"]).contains("until something clears it"))

# --- a frozen body pushed onto it --------------------------------------------------

func test_a_frozen_body_slides_across_ice_to_the_edge() -> void:
	# A longer board, so there is room past three.
	for _i in range(3):
		var stretch := ItemData.new()
		stretch.grid_length_grow = true
		GameState.inventory.append(stretch)
	assert_gte(GameLoop2.grid_cols(), 7, "seven columns")
	var b: int = Fixtures.body(Vector2i(1, 0))
	GameLoop2.entry_for(b)["health"] = 1
	GameLoop2.apply_status_to(b, &"freeze", 1)
	GameLoop2.arm_every_game(b, &"freeze")
	GameLoop2.fulfill(b, true)
	assert_true(GameLoop2.is_frozen_at(Vector2i(1, 0)), "frozen at column 1")
	_ice([Vector2i(4, 0), Vector2i(5, 0)])
	# Columns run 1..grid_cols() (GameLoop2._on_board), so the last IS grid_cols().
	var last: int = GameLoop2.grid_cols()
	assert_eq(GameLoop2.frozen_push_reach(Vector2i(1, 0), GameLoop2.PUSH_BACK), last - 1,
		"across the plain squares and the ice, to the board's edge")
	assert_eq(GameLoop2.push_frozen(Vector2i(1, 0), GameLoop2.PUSH_BACK), last - 1)
	assert_true(GameLoop2.is_frozen_at(Vector2i(last, 0)), "the last column")

# --- the board ---------------------------------------------------------------------

func test_ice_is_drawn_under_the_body_standing_on_it() -> void:
	_ice([Vector2i(2, 0), Vector2i(3, 3)])
	var inst: int = Fixtures.body(Vector2i(2, 0))
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.refresh()
	var floors: int = 0
	for c in board._ground_layer.get_children():
		if c.has_meta("floor_tile"):
			floors += 1
	assert_eq(floors, 2, "both squares of ice in the ground, under everything")
	var strips: int = board._tile_layer.get_child_count()
	assert_eq(strips, 0, "and no strip laid over the bodies")
	var node: Control = board._enemy_nodes[inst]
	var own: Node = node.find_child("Floor", false, false)
	assert_not_null(own, "the body draws the ice it stands on, over its panel")
	var art: TextureRect = own.get_child(0)
	assert_eq(art.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "as pixel art")
	assert_eq(art.stretch_mode, TextureRect.STRETCH_TILE, "one pattern, tiled")
	assert_eq(art.scale.x, roundf(art.scale.x), "at a whole multiple of its 24 px")

func test_neighbouring_squares_of_ice_join_over_the_gap() -> void:
	# The owner, 30 Nov 2026: "make sure the ice is together".
	_ice([Vector2i(1, 0), Vector2i(2, 0), Vector2i(4, 0)])
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.refresh()
	var widths: Dictionary = {}
	for c in board._ground_layer.get_children():
		if c.has_meta("floor_tile"):
			widths[int(round(c.position.x / board._cell_step)) + 1] = c.size.x
	assert_eq(widths[1], float(board._cell + BattlefieldView.CELL_SEP),
		"column 1 reaches over the gap to the ice beside it")
	assert_eq(widths[2], float(board._cell), "column 2 has no ice to its right")
	assert_eq(widths[4], float(board._cell), "and column 4 stands alone")
	# One pattern: each patch shows its own part of it, counted from the board's corner.
	var art: TextureRect = null
	for c in board._ground_layer.get_children():
		if c.has_meta("floor_tile") and is_equal_approx(c.position.x, float(board._cell_step)):
			art = c.get_child(0)
	assert_almost_eq(art.position.x, -float(board._cell_step), 0.01,
		"column 2's pattern starts where the board's does")

# --- burning bodies, and fire (the owner, 30 Nov 2026) --------------------------

func test_a_burning_body_entering_ice_loses_one_burn_and_melts_it() -> void:
	_ice([Vector2i(2, 0), Vector2i(1, 0)])
	var inst: int = Fixtures.body(Vector2i(3, 0))
	GameLoop2.apply_status_to(inst, &"burn", 2)
	GameLoop2._advance_stack()
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(GameLoop2.entry_status_stacks(entry, &"burn"), 0,
		"two squares of ice, one Burn each")
	assert_eq(_freeze_of(inst), 0, "and no Freeze: the ice spent itself on the Burn")
	assert_false(GameLoop2.tiles.has(Vector2i(2, 0)), "the first square melted")
	assert_false(GameLoop2.tiles.has(Vector2i(1, 0)), "and the second")
	assert_eq(Fixtures.col_of(inst), 1, "it still slid on across them")

func test_once_its_burn_is_spent_the_next_ice_freezes_it() -> void:
	_ice([Vector2i(2, 1), Vector2i(1, 1)])
	var inst: int = Fixtures.body(Vector2i(3, 1))
	GameLoop2.apply_status_to(inst, &"burn", 1)
	GameLoop2._advance_stack()
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"burn"), 0)
	assert_eq(_freeze_of(inst), 1, "the second square of ice found no Burn left")
	assert_false(GameLoop2.tiles.has(Vector2i(2, 1)), "the first melted")
	assert_true(GameLoop2.tiles.has(Vector2i(1, 1)), "the second is still ice")

func test_fire_laid_on_ice_leaves_nothing() -> void:
	_ice([Vector2i(2, 2)])
	assert_false(GameLoop2.apply_tile(Vector2i(2, 2), &"fire"), "fire is not laid")
	assert_false(GameLoop2.tiles.has(Vector2i(2, 2)), "and the ice is gone: a bare square")

func test_ice_laid_on_fire_leaves_nothing() -> void:
	GameLoop2.apply_tile(Vector2i(3, 2), &"fire")
	assert_false(GameLoop2.apply_tile(Vector2i(3, 2), ICE))
	assert_false(GameLoop2.tiles.has(Vector2i(3, 2)))

func test_a_frozen_body_walking_into_fire_puts_it_out() -> void:
	# The same rule the other way round: the fire's Burn meets a Freeze.
	GameLoop2.apply_tile(Vector2i(2, 3), &"fire")
	var inst: int = Fixtures.body(Vector2i(3, 3))
	GameLoop2.apply_status_to(inst, &"freeze", 2)
	GameLoop2._advance_stack()
	assert_eq(_freeze_of(inst), 1, "one Freeze spent on the fire")
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"burn"), 0)
	assert_false(GameLoop2.tiles.has(Vector2i(2, 3)), "and the fire is out")
