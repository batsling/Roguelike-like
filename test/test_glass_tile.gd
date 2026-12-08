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
# flip per swing, never two. A flip that lands is 1 Stun, never damage (the owner,
# 6 Dec 2026: "let's have it not kill, but stun 1").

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

func _stun_of(inst: int) -> int:
	return GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"stun")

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
	var swung: int = 0
	for i in range(12):
		var stunned: bool = _stun_of(inst) > 0
		var hp: int = GameState.hp
		GameLoop2.attempt_turn()
		assert_eq(_health_of(inst), 99, "Bleed never hurts it (turn %d)" % i)
		assert_eq(_bleed_of(inst), 1,
			"the swing wore one and the glass gave one back, or it never swung (turn %d)" % i)
		if stunned:
			assert_eq(GameState.hp, hp, "a body its Bleed stunned sits a turn out (turn %d)" % i)
			assert_eq(_stun_of(inst), 0, "and the Stun is spent on it (turn %d)" % i)
		else:
			swung += 1
			assert_lte(_stun_of(inst), 1,
				"one stack carried into the swing is one roll for 1 Stun (turn %d)" % i)
	assert_gt(swung, 0, "it fought from the glass")

func test_a_body_standing_on_glass_without_swinging_is_not_cut() -> void:
	_glass([Vector2i(2, 3)])
	_sturdy(Vector2i(1, 3))           # in its way, so it neither steps nor swings
	var inst: int = _sturdy(Vector2i(2, 3))
	GameLoop2.attempt_turn()
	assert_eq(Fixtures.col_of(inst), 2, "it could not step")
	assert_eq(_bleed_of(inst), 0, "standing on glass costs nothing; swinging does")

func test_a_body_its_own_bleed_stuns_is_still_cut_for_the_swing() -> void:
	_glass([Vector2i(1, 1)])
	var inst: int = Fixtures.body(Vector2i(1, 1))
	GameLoop2.entry_for(inst)["health"] = 1
	# Thirty coin flips: the chance none of them bites is 2^-30.
	GameLoop2.apply_status_to(inst, &"bleed", 30)
	GameLoop2.attempt_turn()
	assert_eq(_health_of(inst), 1, "Bleed stuns and never kills (the owner, 6 Dec 2026)")
	assert_gt(_stun_of(inst), 0, "its own swing stunned it")
	assert_eq(_bleed_of(inst), 30, "the swing wore one, and the glass it swung from cut it")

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

# --- a full board shoving a lane into you (§7.3a) ----------------------------------
#
# The owner, 6 Dec 2026: "pushes should also count as attacks, so when it's clogged
# and the enemy pushes the other to attack those should make bleed". The body shoved
# into you swings, and that swing costs it what any swing does.

func _pack_to_the_front() -> void:
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			var e := GoalEnemyData.new()
			e.id = &"synthetic"
			e.display_name = "Synthetic"
			e.health = 99
			e.damage = 1
			e.difficulty = GoalEnemyData.Difficulty.LOW
			GameLoop2.summon(e, Vector2i(c, row))
	GameLoop2.take_crashes()

func _newcomer() -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = &"newcomer"
	e.display_name = "Newcomer"
	e.health = 3
	e.damage = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	return e

func _front_line_glassed() -> void:
	for row in range(GameLoop2.grid_rows()):
		_glass([Vector2i(1, row)])

# Each body's Bleed now, to measure the shove against: glass laid under a body
# already standing there has cut it once on the spot.
func _bleeds() -> Dictionary:
	var out: Dictionary = {}
	for entry in GameLoop2.stack:
		out[int(entry["instance"])] = _bleed_of(int(entry["instance"]))
	return out

func test_a_body_shoved_into_you_from_glass_gains_a_bleed() -> void:
	_pack_to_the_front()
	_front_line_glassed()
	# Glass laid under a body already standing there cut it on the spot; wipe that,
	# so what is left to see is the shove's alone.
	for entry in GameLoop2.stack:
		(entry["statuses"] as Dictionary).erase(&"bleed")
	var hp: int = GameState.hp
	GameLoop2.spawn_to_stack(_newcomer())
	var crashes: Array = GameLoop2.take_crashes()
	assert_eq(crashes.size(), 1, "the newcomer shoved a lane into you")
	var hitter: int = int(crashes[0]["hits"][0]["instance"])
	assert_lt(GameState.hp, hp, "the front body swung")
	assert_eq(_bleed_of(hitter), 1, "and the glass it swung from cut it")
	for entry in GameLoop2.stack:
		var inst: int = int(entry["instance"])
		if inst != hitter:
			assert_eq(_bleed_of(inst), 0, "only the body that swung (%d)" % inst)

func test_a_body_shoved_into_you_rolls_and_wears_its_bleed() -> void:
	_pack_to_the_front()
	for entry in GameLoop2.stack:
		if int(entry.get("col", 0)) == 1:
			entry["health"] = 1
			GameLoop2.apply_status_to(int(entry["instance"]), &"bleed", 30)
	GameLoop2.spawn_to_stack(_newcomer())
	var hitter: int = int(GameLoop2.take_crashes()[0]["hits"][0]["instance"])
	assert_eq(_health_of(hitter), 1, "Bleed never kills")
	assert_gt(_stun_of(hitter), 0,
		"thirty coin flips on its swing: it stunned itself, as on its own turn")
	assert_eq(_bleed_of(hitter), 29, "and the swing wore one")

func test_a_stunned_body_shoved_into_you_is_not_cut() -> void:
	_pack_to_the_front()
	_front_line_glassed()
	for entry in GameLoop2.stack:
		if int(entry.get("col", 0)) == 1:
			GameLoop2.stun(int(entry["instance"]))
	var before: Dictionary = _bleeds()
	GameLoop2.spawn_to_stack(_newcomer())
	var hit: Dictionary = GameLoop2.take_crashes()[0]["hits"][0]
	assert_true(bool(hit.get("stunned", false)), "it was shoved without swinging")
	assert_eq(_bleed_of(int(hit["instance"])), int(before[int(hit["instance"])]),
		"so it did not attack: nothing worn, and not cut")

# --- on top of Fire and Ice --------------------------------------------------------
#
# The owner, 6 Dec 2026: "it should work on top of both ice and fire". Glass lies
# on the TOP layer (GameLoop2.tiles_top) and leaves the ground under it.

func test_glass_lies_on_the_top_layer() -> void:
	assert_true(Data.get_tile(GLASS).is_top(), "Glass is a top tile")
	for id in [&"fire", &"ice", &"web"]:
		assert_false(Data.get_tile(id).is_top(), "%s is ground" % id)

func test_glass_laid_on_fire_leaves_the_fire() -> void:
	var cell := Vector2i(2, 1)
	assert_true(GameLoop2.apply_tile(cell, &"fire"))
	_glass([cell])
	assert_eq(GameLoop2.tile_at(cell).id, &"fire", "the fire is still the ground")
	assert_eq(GameLoop2.top_tile_at(cell).id, GLASS, "with glass on top")
	assert_eq(GameLoop2.tiles_on(cell).map(func(t): return t.id), [&"fire", GLASS],
		"ground first, then the top")

func test_fire_laid_on_glass_goes_under_it() -> void:
	var cell := Vector2i(2, 1)
	_glass([cell])
	assert_true(GameLoop2.apply_tile(cell, &"fire"))
	assert_eq(GameLoop2.tile_at(cell).id, &"fire")
	assert_eq(GameLoop2.top_tile_at(cell).id, GLASS, "the glass stays where it was")

func test_a_body_walking_into_fire_under_glass_burns_and_bleeds() -> void:
	var cell := Vector2i(2, 0)
	GameLoop2.apply_tile(cell, &"fire")
	_glass([cell])
	var inst: int = _sturdy(Vector2i(3, 0))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 2)
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"burn"), 1, "the fire")
	assert_eq(_bleed_of(inst), 1, "and the glass on it")

func test_a_body_sliding_over_glass_covered_ice_is_cut_on_every_square() -> void:
	for c in [Vector2i(3, 2), Vector2i(2, 2)]:
		assert_true(GameLoop2.apply_tile(c, &"ice"))
		_glass([c])
	var inst: int = _sturdy(Vector2i(4, 2))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 1, "onto the ice at 3, slid on over 2 to the front")
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"freeze"), 2,
		"a Freeze for each square of ice")
	assert_eq(_bleed_of(inst), 2, "and a Bleed for each square of glass on it")

func test_fire_melting_ice_under_glass_leaves_the_glass() -> void:
	var cell := Vector2i(3, 3)
	GameLoop2.apply_tile(cell, &"ice")
	_glass([cell])
	assert_false(GameLoop2.apply_tile(cell, &"fire"), "fire and ice cancel")
	assert_null(GameLoop2.tile_at(cell), "the ground is bare")
	assert_eq(GameLoop2.top_tile_at(cell).id, GLASS, "and the glass is still lying there")

func test_a_burning_body_melts_the_ice_and_is_still_cut() -> void:
	var cell := Vector2i(2, 3)
	GameLoop2.apply_tile(cell, &"ice")
	_glass([cell])
	var inst: int = _sturdy(Vector2i(3, 3))
	GameLoop2.apply_status_to(inst, &"burn", 2)
	GameLoop2._advance_stack()
	assert_null(GameLoop2.tile_at(cell), "the burning body melted the ice")
	assert_eq(GameLoop2.top_tile_at(cell).id, GLASS, "not the glass")
	assert_eq(_bleed_of(inst), 1, "which cut it")

func test_each_layer_keeps_its_own_clock() -> void:
	var cell := Vector2i(1, 1)
	GameLoop2.apply_tile(cell, &"fire")
	GameLoop2._decay_tiles()
	_glass([cell])
	assert_eq([GameLoop2.tile_games_left(cell), GameLoop2.tile_games_left(cell, true)], [2, 3])
	GameLoop2._decay_tiles()
	GameLoop2._decay_tiles()
	assert_null(GameLoop2.tile_at(cell), "the fire burned out")
	assert_eq(GameLoop2.tile_games_left(cell, true), 1, "the glass laid a game later has one left")

func test_the_top_layer_survives_a_save_and_an_undo() -> void:
	var cell := Vector2i(2, 2)
	GameLoop2.apply_tile(cell, &"fire")
	_glass([cell])
	var saved: Dictionary = JSON.parse_string(JSON.stringify(GameLoop2.serialize()))
	var snap: Dictionary = GameLoop2._run_snapshot()
	GameLoop2.tiles_top.clear()
	GameLoop2._restore_snapshot(snap)
	assert_eq(GameLoop2.top_tile_at(cell).id, GLASS, "an undo puts it back")
	GameLoop2.reset()
	assert_true(GameLoop2.tiles_top.is_empty(), "a reset clears it")
	GameLoop2.restore(saved)
	assert_eq(GameLoop2.tile_at(cell).id, &"fire")
	assert_eq(GameLoop2.top_tile_at(cell).id, GLASS, "and so does loading the save")

func test_a_square_with_glass_on_fire_is_one_card_naming_both() -> void:
	var cell := Vector2i(3, 0)
	GameLoop2.apply_tile(cell, &"fire")
	_glass([cell])
	var board := BattlefieldView.new()
	add_child_autofree(board)
	board.refresh()
	var card: Dictionary = board.ground_hover(cell)
	assert_eq(card.get("title"), "Fire", "the ground heads it")
	assert_true((card["lines"] as Array).has("Glass on top."), "and the glass is named")
	var pips: String = str(card["pips"])
	assert_string_contains(pips, "Glass ⏱", "with its own clock, said whose")
	assert_eq(board._tile_layer.get_child_count(), 2, "both drawn")
	assert_false(GameLoop2.empty_cells().has(cell), "and the square is not empty")

# --- Bag o' Glass (Mewgenics; the owner, 6 Dec 2026) -------------------------------
#
# "Add the bag o glass from mewgenics as a weapon with the goal 'collect 10 shards'.
# It inflicts 1 stun and puts a glass tile to an adjacent square." Mewgenics' own
# spawns Glass on a tile next to the user, and the squares next to you are the
# front column: Stun 1 on the square aimed at, and Glass laid on it (`tile glass`).

func _bag(slot: int = 0) -> int:
	var w: WeaponData = Data.get_weapon(&"bag_o_glass")
	assert_not_null(w, "Bag o' Glass is in the catalog")
	var entry: Dictionary = WeaponSystem.new_entry(w)
	entry["charges"] = w.max_charges
	assert_true(GameState.take_loot_entry_at(entry, slot), "it fits")
	return GameState.loot_index_at_slot(slot)

func _stun_on(inst: int) -> int:
	return GameLoop2.stun_stacks(GameLoop2.entry_for(inst))

func test_bag_o_glass_reads_as_authored() -> void:
	var w: WeaponData = Data.get_weapon(&"bag_o_glass")
	assert_not_null(w)
	assert_eq(w.display_name, "Bag o' Glass")
	assert_eq(w.goal, "Collect 10 shards")
	assert_eq(w.rarity, "Uncommon", "the wiki's rarity")
	assert_eq(w.size, Vector2i.ONE, "1x1")
	assert_eq(w.aim, "front", "a square next to you")
	assert_eq(w.area, "1x1", "one square of it")
	assert_eq(w.stun, 1)
	assert_eq(w.tile, GLASS, "and it lays Glass")
	assert_true(w.statuses.is_empty(), "no status of its own: the glass brings the Bleed")
	assert_true(w.tags.has("glass"))
	assert_eq(w.source_game, "Mewgenics")
	assert_not_null(LootPassives.load_weapon_art(w), "with the wiki's bag")

func test_bag_o_glass_aims_only_at_the_squares_next_to_you() -> void:
	var cells: Array = WeaponSystem.cells_for_aim(Data.get_weapon(&"bag_o_glass").aim)
	assert_eq(cells.size(), GameLoop2.grid_rows(), "the whole front column")
	for c in cells:
		assert_eq((c as Vector2i).x, 1, "and nothing further away (%s)" % c)

func test_bag_o_glass_stuns_and_lays_glass_under_the_body() -> void:
	var bag: int = _bag()
	var inst: int = _sturdy(Vector2i(1, 0))
	LootSystem.use_loot(bag, {"target": Vector2i(1, 0)})
	assert_eq(_stun_on(inst), 1, "1 Stun")
	assert_eq(GameLoop2.top_tile_at(Vector2i(1, 0)).id, GLASS, "Glass on its square")
	assert_eq(_bleed_of(inst), 1, "which cuts it where it stands")
	assert_null(GameLoop2.top_tile_at(Vector2i(1, 1)), "on that square only")

func test_bag_o_glass_on_an_empty_square_still_lays_glass_to_walk_into() -> void:
	var bag: int = _bag()
	LootSystem.use_loot(bag, {"target": Vector2i(1, 2)})
	assert_eq(GameLoop2.top_tile_at(Vector2i(1, 2)).id, GLASS,
		"nobody there to stun, and the glass is laid all the same")
	var inst: int = _sturdy(Vector2i(2, 2))
	GameLoop2._advance_stack()
	assert_eq(Fixtures.col_of(inst), 1, "onto the glass")
	assert_eq(_bleed_of(inst), 1, "+1 Bleed for walking into it")

func test_bag_o_glass_lies_on_top_of_fire() -> void:
	var bag: int = _bag()
	assert_true(GameLoop2.apply_tile(Vector2i(1, 1), &"fire"))
	LootSystem.use_loot(bag, {"target": Vector2i(1, 1)})
	assert_eq(GameLoop2.tile_at(Vector2i(1, 1)).id, &"fire", "the fire stays")
	assert_eq(GameLoop2.top_tile_at(Vector2i(1, 1)).id, GLASS, "with glass on it")

func test_bag_o_glass_spends_its_charges_and_keeps_its_slot() -> void:
	var bag: int = _bag()
	LootSystem.use_loot(bag, {"target": Vector2i(1, 0)})
	var entry: Dictionary = Fixtures.at(0)
	assert_eq(String(entry.get("id", "")), "bag_o_glass", "still in the pack")
	assert_eq(WeaponSystem.charges_of(entry), 0, "a swing spends every charge")

func test_the_swing_says_it_lays_glass() -> void:
	_bag()
	assert_string_contains(LootSystem.description(Fixtures.at(0)),
		"Swing: 1 Stun to every enemy in a single square, aimed at the front column. "
		+ "Then lays Glass on that square.")
