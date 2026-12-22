extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# FREEZE (the owner, 29 Nov 2026) — docs/games-first-redesign.md §13.1 (FREEZE, and the seventh mode).
#
#   On the player   "You must not freeze or lock anything, or take 3 Damage",
#                   lasting X games, like Burn and Bleed.
#   On an enemy     a row offered EVERY GAME it stands: ticked, the report gives
#                   it 1 Stun; and a body whose goal is beaten while it is ticked
#                   freezes where it stood instead of coming off the board.
#   Frozen Body     1 Health, blocks the lane, only enemies can damage it, and the
#                   player can push it once, free, in any direction.

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 20
	GameState.hp = 20
	GameState.shields = 0
	GameState.push = 0

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

# A synthetic 1-Health body with a goal, `rows` x `cols`, parked at `cell`.
func _body(cell: Vector2i, rows: int = 1, cols: int = 1) -> int:
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.goal = "Beat it"
	e.health = 1
	e.damage = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	if rows > 1 or cols > 1:
		e.shape_rows = rows
		e.shape_cols = cols
		var mask: Array = []
		for _r in range(rows):
			mask.append((1 << cols) - 1)
		e.shape_mask = PackedInt32Array(mask)
	var inst: int = GameLoop2.spawn_to_stack(e)
	Fixtures.park(inst, cell)
	return inst

# A body at `cell` wearing Freeze, its row ticked, then beaten: the ice it leaves.
func _frozen_at(cell: Vector2i, rows: int = 1, cols: int = 1) -> int:
	var inst: int = _body(cell, rows, cols)
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.arm_every_game(inst, &"freeze")
	assert_true(GameLoop2.fulfill(inst, true), "its goal ticked")
	return inst

# --- the content ---------------------------------------------------------------

func test_freeze_reads_as_the_owner_wrote_it() -> void:
	var f: StatusData = Data.get_status(&"freeze")
	assert_not_null(f, "Freeze is in the catalog")
	assert_true(f.is_demand(StatusData.PLAYER))
	assert_eq(f.objective_text(StatusData.PLAYER, 2),
		"You must not freeze or lock anything, or take 3 Damage")
	assert_true(f.is_every_game(StatusData.ENEMY))
	assert_true(f.freezes_when_beaten(StatusData.ENEMY))
	assert_eq(f.objective_text(StatusData.ENEMY, 1),
		"Tick if you didn't freeze or lock anything this game: it gains 1 Stun, and if it is beaten, it freezes")
	assert_eq(f.decrease, "Each Game", "lasts X games on you")
	assert_not_null(f.image, "it has its icon")

func test_the_frozen_body_unit_is_a_one_health_wall() -> void:
	var u: UnitData = Data.get_unit(&"frozen_body")
	assert_not_null(u)
	assert_eq(u.health, 1)
	assert_true(u.blocks, "it blocks the lane")

func test_the_payout_leaves_freeze_body_out() -> void:
	var f: StatusData = Data.get_status(&"freeze")
	var paid: Array = f.payable_reward_effects(StatusData.ENEMY, 1)
	assert_eq(paid.size(), 1, "the Stun alone")
	assert_eq(String(paid[0]["type"]), "apply_status")
	assert_eq(String(paid[0]["target"]), "enemy")

# --- on the player ---------------------------------------------------------------

func test_freeze_on_you_bills_3_damage_when_unanswered() -> void:
	GameState.apply_status(&"freeze", 2)
	Fixtures.choose_solo(_enemy_def())
	GameLoop2.beat_game(true)
	assert_eq(GameState.hp, 17, "3 Damage")
	assert_eq(GameState.status_stacks(&"freeze"), 1, "and a game off it")

func test_answering_freeze_on_you_costs_nothing() -> void:
	GameState.apply_status(&"freeze", 1)
	Fixtures.choose_solo(_enemy_def())
	GameLoop2.beat_game(true, [], {"status_goals": [&"freeze"]})
	assert_eq(GameState.hp, 20)

func _enemy_def() -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.goal = "Beat it"
	e.health = 1
	e.damage = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	return e

# --- the every-game row ------------------------------------------------------------

func test_the_row_is_offered_on_a_body_wearing_freeze() -> void:
	var inst: int = _body(Vector2i(3, 0))
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(GameLoop2.every_game_objectives_for(entry).size(), 0, "nothing without it")
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	assert_eq(GameLoop2.every_game_objectives_for(entry).size(), 1, "a row to tick")
	var kinds: Array = GameLoop2.goal_addons_for(entry).map(func(a): return String(a["kind"]))
	assert_true(kinds.has("every_game"), "and it is one of the goal's add-ons")

func test_a_ticked_row_stuns_the_body_when_the_game_is_handed_in() -> void:
	var inst: int = _body(Vector2i(3, 0))
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.arm_every_game(inst, &"freeze")
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"stun"), 0,
		"nothing paid while the game is on")
	Fixtures.shut_failure_tap()
	var res: Dictionary = GameLoop2.beat_game(false)
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"stun"), 1, "1 Stun")
	assert_eq((res["every_game_paid"] as Array).size(), 1, "and the report says so")
	assert_false(GameLoop2.every_game_armed(inst, &"freeze"), "the tick is spent with the game")

func test_an_unticked_row_pays_nothing() -> void:
	var inst: int = _body(Vector2i(3, 0))
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.arm_every_game(inst, &"freeze")
	GameLoop2.disarm_every_game(inst, &"freeze")
	Fixtures.shut_failure_tap()
	GameLoop2.beat_game(false)
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"stun"), 0)

func test_the_row_comes_back_every_game() -> void:
	var inst: int = _body(Vector2i(3, 0))
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	Fixtures.shut_failure_tap()
	GameLoop2.beat_game(false)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_false(entry.is_empty(), "still standing")
	assert_eq(GameLoop2.entry_status_stacks(entry, &"freeze"), 1,
		"an enemy's Freeze does not wear off by the game")
	assert_eq(GameLoop2.every_game_objectives_for(entry).size(), 1, "so the row is there again")

# --- freezing ------------------------------------------------------------------

func test_beaten_with_the_row_ticked_it_freezes_where_it_stood() -> void:
	var cell := Vector2i(3, 0)
	var defeated_before: int = GameLoop2.defeated_count
	var inst: int = _frozen_at(cell)
	assert_true(GameLoop2.entry_for(inst).is_empty(), "the body is off the board")
	assert_true(GameLoop2.is_frozen_at(cell), "and its ice is where it stood")
	assert_eq(GameLoop2.frozen_group_at(cell), inst)
	assert_eq(GameLoop2.frozen_pushes_left(cell), 1, "with its one push")
	assert_eq(int(GameLoop2.units[cell]["health"]), 1, "and 1 Health")
	assert_eq(GameLoop2.defeated_count, defeated_before + 1, "the kill counts as a kill")
	assert_true(GameLoop2.blocks_at(cell), "it blocks the lane")

func test_beaten_without_the_row_it_does_not_freeze() -> void:
	var cell := Vector2i(3, 0)
	var inst: int = _body(cell)
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.fulfill(inst, true)
	assert_false(GameLoop2.is_frozen_at(cell))

func test_ticking_the_row_after_the_goal_freezes_it_from_its_ghost() -> void:
	var cell := Vector2i(3, 1)
	var inst: int = _body(cell)
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.fulfill(inst, true)
	assert_false(GameLoop2.is_frozen_at(cell), "not yet")
	GameLoop2.arm_every_game(inst, &"freeze")
	assert_true(GameLoop2.is_frozen_at(cell), "frozen once the row is ticked")

func test_unticking_the_row_thaws_what_it_froze_this_game() -> void:
	var cell := Vector2i(3, 0)
	var inst: int = _frozen_at(cell)
	GameLoop2.disarm_every_game(inst, &"freeze")
	assert_false(GameLoop2.is_frozen_at(cell), "taken back with the tick")
	GameLoop2.arm_every_game(inst, &"freeze")
	assert_true(GameLoop2.is_frozen_at(cell), "and ticked again, frozen again")

func test_a_goal_beaten_at_the_report_freezes_too() -> void:
	var cell := Vector2i(3, 0)
	var inst: int = _body(cell)
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.arm_every_game(inst, &"freeze")
	GameLoop2.beat_game(false, [inst])
	assert_true(GameLoop2.is_frozen_at(cell), "frozen by the report's own goal hit")
	assert_true(GameLoop2.is_frozen_at(cell), "and the ice outlasts the game")

func test_a_big_body_freezes_across_its_whole_footprint() -> void:
	var inst: int = _frozen_at(Vector2i(2, 0), 2, 2)
	var cells: Array = GameLoop2.frozen_cells(inst)
	assert_eq(cells.size(), 4, "a 2x2 is four cells of ice")
	assert_true(GameLoop2.damage_unit(cells[3], 1), "one blow on any of them")
	assert_true(GameLoop2.frozen_cells(inst).is_empty(), "shatters all four")

# --- the ice -------------------------------------------------------------------

func test_an_enemy_walking_into_the_ice_breaks_it() -> void:
	var ice := Vector2i(2, 0)
	_frozen_at(ice)
	var walker: int = Fixtures.body(Vector2i(3, 0))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(walker), 3, "it could not step into the ice")
	assert_false(GameLoop2.units.has(ice), "and its blow broke it")

func test_the_players_blows_pass_the_ice_by() -> void:
	var ice := Vector2i(2, 0)
	_frozen_at(ice)
	assert_eq(GameLoop2.damage_ground([ice], 5), 0, "a bomb's or a potion's damage")
	assert_true(GameLoop2.is_frozen_at(ice), "leaves it standing")
	GameState.bombs = 1
	GameLoop2.bomb_cell(ice)
	assert_true(GameLoop2.is_frozen_at(ice), "a bomb on its square too")

func test_the_ice_can_be_pushed_once_for_free() -> void:
	var ice := Vector2i(2, 1)
	_frozen_at(ice)
	assert_eq(GameState.push, 0, "no Push charge to spend")
	assert_true(GameLoop2.frozen_push_directions(ice).size() > 0, "and still it has somewhere to go")
	assert_eq(GameLoop2.push_frozen(ice, GameLoop2.PUSH_UP), 1, "pushed up, as far as the top edge")
	var moved := ice + GameLoop2.PUSH_UP
	assert_true(GameLoop2.is_frozen_at(moved), "it moved")
	assert_false(GameLoop2.units.has(ice), "and left its square")
	assert_eq(GameLoop2.frozen_pushes_left(moved), 0, "its push is spent")
	assert_eq(GameLoop2.push_frozen(moved, GameLoop2.PUSH_DOWN), 0, "so a second is refused")
	assert_eq(GameState.push, 0)

func test_the_ice_cannot_be_pushed_into_a_body_or_off_the_board() -> void:
	var ice := Vector2i(2, 0)
	_frozen_at(ice)
	assert_false(GameLoop2.can_push_frozen(ice, GameLoop2.PUSH_UP), "row 0 is the top edge")
	Fixtures.body(Vector2i(3, 0))
	assert_false(GameLoop2.can_push_frozen(ice, GameLoop2.PUSH_BACK), "a body stands there")

func test_a_big_block_pushes_as_one() -> void:
	var inst: int = _frozen_at(Vector2i(2, 0), 2, 2)
	assert_eq(GameLoop2.push_frozen(Vector2i(2, 0), GameLoop2.PUSH_BACK), 1,
		"one column back, to the board's edge")
	var cells: Array = GameLoop2.frozen_cells(inst)
	assert_eq(cells.size(), 4)
	assert_eq(cells[0], Vector2i(3, 0), "all four moved together")

# --- its push slides as far as it can (the owner, 20 Dec 2026) ------------------

func test_one_push_slides_the_ice_as_far_as_it_can() -> void:
	var ice := Vector2i(1, 0)
	_frozen_at(ice)
	# Columns run 1..grid_cols() (GameLoop2._on_board), so the last IS grid_cols().
	var last: int = GameLoop2.grid_cols()
	assert_gte(last, 4, "a board wide enough to slide past three")
	assert_eq(GameLoop2.frozen_push_reach(ice, GameLoop2.PUSH_BACK), last - 1,
		"its arrow promises the whole way")
	assert_eq(GameLoop2.push_frozen(ice, GameLoop2.PUSH_BACK), last - 1,
		"and it slides the whole way, not three")
	assert_true(GameLoop2.is_frozen_at(Vector2i(last, 0)), "to the board's edge")
	assert_eq(GameLoop2.units.size(), 1, "one square of ice, not a trail of it")

func test_the_slide_stops_at_a_body() -> void:
	var ice := Vector2i(1, 1)
	_frozen_at(ice)
	Fixtures.body(Vector2i(4, 1))
	assert_eq(GameLoop2.frozen_push_reach(ice, GameLoop2.PUSH_BACK), 2)
	assert_eq(GameLoop2.push_frozen(ice, GameLoop2.PUSH_BACK), 2, "two, and the body stops it")
	assert_true(GameLoop2.is_frozen_at(Vector2i(3, 1)))

func test_the_slide_stops_in_fire_and_melts() -> void:
	var ice := Vector2i(1, 2)
	_frozen_at(ice)
	GameLoop2.apply_tile(Vector2i(2, 2), &"fire")
	assert_eq(GameLoop2.push_frozen(ice, GameLoop2.PUSH_BACK), 1, "one square, into the fire")
	assert_true(GameLoop2.units.is_empty(), "where it melted, going no further")

func test_the_push_button_says_push() -> void:
	_frozen_at(Vector2i(2, 1))
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.refresh()
	var word: Control = board._badge_layer.find_child("Word", true, false)
	assert_eq(word.text, "Push", "no distance: it slides as far as it can")

func test_the_ice_survives_a_save_and_load() -> void:
	var ice := Vector2i(2, 1)
	var inst: int = _frozen_at(ice)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(GameLoop2.serialize()))
	GameLoop2.reset()
	GameLoop2.restore(saved)
	assert_true(GameLoop2.is_frozen_at(ice))
	assert_eq(GameLoop2.frozen_group_at(ice), inst, "the same group")
	assert_eq(GameLoop2.frozen_pushes_left(ice), 1, "its push still to come")
	assert_true(GameLoop2.every_game_armed(inst, &"freeze"), "and the tick still on")

# --- Burn and Freeze cancel (the owner, 29 Nov 2026) -------------------------------

func test_burn_on_a_frozen_enemy_cancels_both() -> void:
	var inst: int = _body(Vector2i(3, 0))
	GameLoop2.apply_status_to(inst, &"freeze", 2)
	GameLoop2.arm_every_game(inst, &"freeze")
	GameLoop2.apply_status_to(inst, &"burn", 1)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(GameLoop2.entry_status_stacks(entry, &"freeze"), 0, "Freeze goes away")
	assert_eq(GameLoop2.entry_status_stacks(entry, &"burn"), 0, "and the Burn with it")
	assert_false(GameLoop2.every_game_armed(inst, &"freeze"), "its tick is untied")
	GameLoop2.fulfill(inst, true)
	assert_false(GameLoop2.is_frozen_at(Vector2i(3, 0)), "so beating it freezes nothing")

func test_freeze_on_a_burning_enemy_cancels_both() -> void:
	var inst: int = _body(Vector2i(3, 0))
	GameLoop2.apply_status_to(inst, &"burn", 1)
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(GameLoop2.entry_status_stacks(entry, &"burn"), 0)
	assert_eq(GameLoop2.entry_status_stacks(entry, &"freeze"), 0)

func test_a_borrowed_freeze_cancels_too() -> void:
	var inst: int = _body(Vector2i(3, 0))
	GameLoop2.apply_status_to(inst, &"freeze", 1, 2)
	GameLoop2.apply_status_to(inst, &"burn", 1)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(GameLoop2.entry_status_stacks(entry, &"freeze"), 0, "a timed Freeze goes the same way")
	assert_eq(GameLoop2.entry_status_stacks(entry, &"burn"), 0)

func test_the_pairing_is_in_the_sheet_both_ways() -> void:
	assert_true(Data.get_status(&"freeze").cancels_status(&"burn"))
	assert_true(Data.get_status(&"burn").cancels_status(&"freeze"))

func test_fire_on_the_ice_thaws_it_off_the_grid() -> void:
	var inst: int = _frozen_at(Vector2i(2, 0), 2, 2)
	assert_eq(GameLoop2.frozen_cells(inst).size(), 4)
	GameLoop2.apply_tile(Vector2i(3, 1), &"fire")
	assert_true(GameLoop2.frozen_cells(inst).is_empty(), "fire on one square melts the whole block")
	assert_true(GameLoop2.tiles.has(Vector2i(3, 1)), "and the fire is still burning")

func test_ice_pushed_into_fire_thaws() -> void:
	var ice := Vector2i(2, 1)
	_frozen_at(ice)
	GameLoop2.apply_tile(ice + GameLoop2.PUSH_DOWN, &"fire")
	assert_eq(GameLoop2.push_frozen(ice, GameLoop2.PUSH_DOWN), 1)
	assert_false(GameLoop2.units.has(ice + GameLoop2.PUSH_DOWN), "it melted where it landed")

func test_a_body_beaten_in_fire_thaws_at_once() -> void:
	var cell := Vector2i(3, 1)
	GameLoop2.apply_tile(cell, &"fire")
	var inst: int = _body(cell)
	# The fire under it Burned it, which would cancel a Freeze — so the Freeze
	# goes on after, the way a Freeze applied to a body standing in fire would.
	var entry: Dictionary = GameLoop2.entry_for(inst)
	entry["statuses"] = {}
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.arm_every_game(inst, &"freeze")
	GameLoop2.fulfill(inst, true)
	assert_false(GameLoop2.units.has(cell), "ice laid on fire melts on the spot")

# --- the board -------------------------------------------------------------------

func test_the_board_draws_a_frozen_body_once_as_the_enemy_it_was() -> void:
	var real: GoalEnemyData = null
	for e in Data.all_goal_enemies():
		if (e as GoalEnemyData).footprint_cells().size() == 4 and (e as GoalEnemyData).footprint_rows() == 2 \
				and (e as GoalEnemyData).footprint_cols() == 2:
			real = e
			break
	if real == null:
		pending("no 2x2 enemy on the roster")
		return
	var inst: int = GameLoop2.spawn_to_stack(real)
	Fixtures.park(inst, Vector2i(2, 0))
	# Its abilities off: a Split's brood lands on the square it died on, which is
	# the ice's to skip but not this test's subject.
	GameLoop2.entry_for(inst)["abilities"] = []
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.arm_every_game(inst, &"freeze")
	GameLoop2.fulfill(inst, true)
	assert_eq(GameLoop2.frozen_cells(inst).size(), 4, "frozen across its footprint")
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.refresh()
	var drawn: int = 0
	for c in board._ground_layer.get_children():
		if c.has_meta("frozen_group"):
			drawn += 1
	assert_eq(drawn, 1, "one picture for the whole block")
	var node: Node = null
	for c in board._ground_layer.get_children():
		if c.has_meta("frozen_group"):
			node = c
	# A PUSH BUTTON on the bottom of the ice (the owner, 29 Nov 2026), above the
	# ground's hover boxes so it takes its own press.
	var push: Button = board._badge_layer.find_child("FrozenPush", true, false)
	assert_not_null(push, "it has a Push button")
	var glyph: Control = push.find_child("Glyph", true, false)
	var word: Control = push.find_child("Word", true, false)
	assert_eq(glyph.text, BattlefieldView.PUSH_GLYPH, "it carries the push icon, since it is a push")
	assert_eq(word.text, "Push", "and says Push")
	assert_eq(word.get_theme_font("font"), UITheme.tight_font(),
		"in the face for a small button over a picture, as a pack cell's Use is")
	assert_eq(push.size.y, float(LootSlot.USE_H), "at a pack button's height")
	var bg: StyleBoxFlat = push.get_theme_stylebox("normal")
	assert_true(bg.border_color.b > bg.border_color.r, "and blue, to match the ice")
	# Centred on the bottom line of the ice.
	var rim_y: float = node.position.y + node.size.y \
		- (BattlefieldView.FROZEN_ICE.MARGIN + BattlefieldView.FROZEN_ICE.RIM * 0.5) * board._cell
	assert_almost_eq(push.position.y + push.size.y * 0.5, rim_y, 0.6, "straddling the bottom rim")
	assert_almost_eq(push.position.x + push.size.x * 0.5, node.position.x + node.size.x * 0.5, 0.6,
		"in the middle of it")
	var hp: Label = node.get_node_or_null("UnitHealth")
	assert_not_null(hp, "it wears its Health, as a poop does")
	assert_eq(hp.text, "♥1")
	# THE WHOLE ENEMY INSIDE THE CUBE (the owner, 29 Nov 2026): its picture's box
	# sits within the cube's front face, nothing poking out.
	var inside: TextureRect = node.find_child("FrozenEnemy", true, false)
	assert_not_null(inside, "the enemy is drawn in the ice")
	var face: Rect2 = BattlefieldView.frozen_face(node.size, board._cell)
	# Centred on the face, and no bigger than the face plus the outline that
	# covers its edges (the owner: "it's fine if the black line covers a little").
	var pic := Rect2(inside.position, inside.size)
	assert_almost_eq(pic.get_center().x, face.get_center().x, 0.5, "centred across")
	assert_almost_eq(pic.get_center().y, face.get_center().y, 0.5, "and down")
	assert_true(face.grow(BattlefieldView.FROZEN_OVERLAP * board._cell + 0.5).encloses(pic),
		"%s within the face %s and its outline" % [pic, face])
	var card: Dictionary = board.ground_hover(Vector2i(2, 0))
	assert_eq(String(card["title"]), "Frozen %s" % real.display_name)
	push.pressed.emit()
	var arrows: int = 0
	for c in board._arrow_layer.get_children():
		if c.has_meta("frozen_group"):
			arrows += 1
	assert_true(arrows > 0, "a click brings up its push arrows")

# --- the checklist ---------------------------------------------------------------

const OVERWORLD := preload("res://scenes/redesign2/Overworld2.tscn")

func test_the_checklist_offers_the_row_and_its_tick_arms_it() -> void:
	var ui = OVERWORLD.instantiate()
	add_child_autofree(ui)
	ui.choose_start(0)
	if GameLoop2.second_body_instance() > 0:
		GameLoop2.despawn(GameLoop2.second_body_instance())
	var inst: int = int(GameLoop2.arrival().get("instance", 0))
	if inst <= 0:
		pending("the opening game stood no body")
		return
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	ui._refresh()
	var rows: Array = ui._checklist.every_game_checks.filter(
		func(r): return int(r["instance"]) == inst)
	assert_eq(rows.size(), 1, "one Freeze row under the body")
	var cb: CheckBox = rows[0]["check"]
	cb.button_pressed = true
	assert_true(GameLoop2.every_game_armed(inst, &"freeze"), "ticking it arms it")
	cb.button_pressed = false
	assert_false(GameLoop2.every_game_armed(inst, &"freeze"), "and unticking disarms it")

func test_an_l_shaped_body_freezes_into_an_l_of_ice() -> void:
	# The owner, 29 Nov 2026: "L shape should have an l shape ice cube". The ice
	# is drawn over the cells the body filled, not its whole box, so the notch a
	# body could still walk into is not drawn as ice.
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.health = 1
	e.shape_rows = 2
	e.shape_cols = 2
	e.shape_mask = PackedInt32Array([1, 3])       # (0,0), then (0,1) and (1,1)
	var inst: int = GameLoop2.spawn_to_stack(e)
	Fixtures.park(inst, Vector2i(2, 0))
	GameLoop2.apply_status_to(inst, &"freeze", 1)
	GameLoop2.arm_every_game(inst, &"freeze")
	GameLoop2.fulfill(inst, true)
	assert_eq(GameLoop2.frozen_cells(inst).size(), 3, "three cells of ice")
	assert_false(GameLoop2.is_frozen_at(Vector2i(3, 0)), "the notch is bare floor")
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.refresh()
	var ice: Control = null
	for c in board._ground_layer.get_children():
		if c.has_meta("frozen_group"):
			ice = c.get_node_or_null("FrozenMask")
	assert_not_null(ice, "the ice is drawn")
	var shape: PackedVector2Array = ice.outline()
	var step: float = board._cell + BattlefieldView.CELL_SEP
	var centre := func(col: int, row: int) -> Vector2:
		return Vector2(col * step + board._cell * 0.5, row * step + board._cell * 0.5)
	for filled in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		assert_true(Geometry2D.is_point_in_polygon(centre.call(filled.x, filled.y), shape),
			"cell %s is ice" % filled)
	assert_false(Geometry2D.is_point_in_polygon(centre.call(1, 0), shape),
		"and the notch is not")
	assert_eq(ice.clip_children, CanvasItem.CLIP_CHILDREN_ONLY,
		"and the enemy's picture is clipped to that shape")
	# Its Push button on the bottom row's ice, not over the notch's bare floor.
	var push: Button = board._badge_layer.find_child("FrozenPush", true, false)
	var holder: Control = ice.get_parent()
	var mid: Vector2 = push.position + push.size * 0.5 - holder.position
	assert_true(Geometry2D.is_point_in_polygon(mid, shape), "the Push button sits on the ice")

func test_an_l_whose_first_two_cells_do_not_touch_is_still_one_piece() -> void:
	# Skeletal Bastion's L lists (2,0) before (0,1): merged in that order, the
	# union of two squares that don't touch dropped one of them.
	var ice: Control = BattlefieldView.FROZEN_ICE.new()
	ice.cells = [Vector2i(2, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)]
	ice.cell = 60.0
	var shape: PackedVector2Array = ice.outline()
	for c in ice.cells:
		assert_true(Geometry2D.is_point_in_polygon(Vector2(c.x * 60 + 30, c.y * 60 + 30), shape),
			"%s is in the ice" % c)
	assert_false(Geometry2D.is_point_in_polygon(Vector2(30, 30), shape), "the notch is not")
	ice.free()

func test_the_push_button_goes_once_the_push_is_spent() -> void:
	var ice := Vector2i(2, 1)
	_frozen_at(ice)
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.refresh()
	assert_not_null(board._badge_layer.find_child("FrozenPush", true, false))
	GameLoop2.push_frozen(ice, GameLoop2.PUSH_UP)
	board.refresh()
	assert_null(board._badge_layer.find_child("FrozenPush", true, false),
		"pushed once, the button is gone")

# --- a Push charge spent on the ice (the owner, 22 Dec 2026) ---------------------

func test_a_push_charge_slides_the_ice_as_far_as_it_can_once_its_own_push_is_spent() -> void:
	var ice := Vector2i(1, 2)
	_frozen_at(ice)
	GameState.push = 2
	assert_eq(GameLoop2.push_frozen(ice, GameLoop2.PUSH_UP), 2, "its free push, to the top edge")
	assert_eq(GameState.push, 2, "the free push spent no charge")
	var top := Vector2i(1, 0)
	assert_true(GameLoop2.frozen_pushable(top), "a Push charge can still move it")
	var last: int = GameLoop2.grid_cols()
	assert_eq(GameLoop2.frozen_push_reach(top, GameLoop2.PUSH_BACK), last - 1,
		"and its arrow promises the whole way")
	assert_eq(GameLoop2.push_frozen(top, GameLoop2.PUSH_BACK), last - 1,
		"a Push slides it until the edge stops it, not one cell")
	assert_eq(GameState.push, 1, "one charge spent")

func test_with_no_charge_the_spent_ice_stays_put() -> void:
	var ice := Vector2i(2, 1)
	_frozen_at(ice)
	GameLoop2.push_frozen(ice, GameLoop2.PUSH_UP)
	var moved := ice + GameLoop2.PUSH_UP
	assert_false(GameLoop2.frozen_pushable(moved), "no free push, no charge")
	assert_eq(GameLoop2.push_frozen(moved, GameLoop2.PUSH_DOWN), 0)

func test_the_board_offers_the_spent_ice_arrows_for_a_push_charge() -> void:
	var ice := Vector2i(2, 1)
	_frozen_at(ice)
	GameLoop2.push_frozen(ice, GameLoop2.PUSH_UP)
	GameState.push = 1
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.toggle_frozen_target(GameLoop2.frozen_group_at(ice + GameLoop2.PUSH_UP))
	var arrows: Array = []
	for c in board._arrow_layer.get_children():
		if c is Button and c.has_meta("frozen_group"):
			arrows.append(c)
	assert_gt(arrows.size(), 0, "arrows come up for the charge")
	assert_true((arrows[0] as Button).tooltip_text.contains("Costs 1 Push"),
		"and say what it costs: %s" % (arrows[0] as Button).tooltip_text)
