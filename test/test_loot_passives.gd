extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# Tests for the pack's passives (docs/loot-passives.md): trinkets, passive cards,
# the neighbour rule Blueprint reads, the five new hooks, the coin-chain rule and
# the toast a firing leaves.
#
# Pieces are put into NAMED SLOTS with `take_loot_entry_at`, because where a piece
# sits is half of what this file is about: the 3x3 is
#   0 1 2
#   3 4 5
#   6 7 8
# and "to the right of 0" is 1, while nothing is to the right of 2.

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	Notifications.clear()

# The save round-trip below applies a save the way loading one does, which leaves a
# RESUME pending for the next overworld to boot into — and the next file to build
# one (test_obs_companion) would then open on that half-restored run instead of its
# own. Nothing here leaves state behind for the file after it.
func after_each() -> void:
	SaveSystem.cancel_pending_resume()
	GameState.reset_run()
	GameLoop2.reset()

# --- the roster ------------------------------------------------------------------

func test_every_trinket_loads_with_art_and_a_passive() -> void:
	var all: Array = Data.all_trinkets()
	assert_eq(all.size(), Fixtures.tres_count("res://data/trinkets2.0"),
		"every trinket the sheet generated loads")
	for t in all:
		var trinket: TrinketData = t
		assert_ne(trinket.description, "", "%s prints what it does" % trinket.id)
		assert_true(not trinket.triggers.is_empty() or not trinket.stat_bonuses.is_empty()
			or not trinket.status_bonuses.is_empty() or not trinket.weapon_stun.is_empty()
			or not trinket.weapon_retrigger.is_empty()
			or not trinket.harmless_statuses.is_empty(),
			"%s does something" % trinket.id)
		var shape: Vector2i = FOOD_SHAPES.get(trinket.id, Vector2i.ONE)
		assert_eq(trinket.size, shape, "%s is %d wide, %d tall" % [trinket.id, shape.x, shape.y])
		assert_not_null(LootPassives.load_trinket_art(trinket), "%s has art" % trinket.id)

# The five Backpack Battles foods, as the sheet shapes them (docs/loot-passives.md §10).
# The sheet writes "HxW", rows first, so Broccoli's "2x1" is one column by two
# rows — Vector2i(columns, rows) — the way its picture is painted.
const FOOD_SHAPES := {&"broccoli": Vector2i(1, 2), &"carrot": Vector2i(2, 1),
	&"cheese": Vector2i(2, 1), &"cupcake": Vector2i.ONE, &"garlic": Vector2i(1, 2),
	# Not foods: Gecko Gi (§17), and the two-wide structures (§21).
	&"gecko_gi": Vector2i(2, 2), &"brick_wall": Vector2i(2, 1), &"roof": Vector2i(2, 1),
	# Backpack Battles' armors, two wide and three tall as the game has them.
	&"leather_armor": Vector2i(2, 3), &"ice_armor": Vector2i(2, 3)}

func test_the_passive_cards_are_passive_and_the_rest_are_not() -> void:
	for id in [&"blueprint", &"chaos_the_clown", &"rocket", &"to_the_moon", &"trading_card",
			&"barricade", &"echo_form", &"credit_card"]:
		var c: CardData = Data.get_card(id)
		assert_true(c != null and c.is_passive(), "%s is a passive card" % id)
		assert_true(c != null and c.effect.is_empty(), "%s has nothing to play" % id)
	for id in [&"iv_the_emperor", &"vi_the_lovers", &"ancient_recall"]:
		var c: CardData = Data.get_card(id)
		assert_true(c != null and not c.is_passive(), "%s is played, not held" % id)

func test_a_trinket_is_part_of_the_kind_blind_drop() -> void:
	assert_true(GameState.LOOT_KINDS.has("trinket"))
	var e: Dictionary = GameState.roll_loot_entry("trinket")
	assert_eq(String(e.get("type", "")), "trinket")
	assert_not_null(Data.get_trinket(StringName(e.get("id", ""))))

# --- never spent -----------------------------------------------------------------

func test_a_passive_piece_cannot_be_used() -> void:
	var rocket: Dictionary = Fixtures.card(self, &"rocket", 0)
	var toe: Dictionary = Fixtures.trinket(self, &"lucky_toe", 1)
	LootSystem.use_loot(Fixtures.index_of(rocket))
	LootSystem.use_loot(Fixtures.index_of(toe))
	assert_eq(GameState.loot_items.size(), 2, "both are still in the pack")

func test_a_passive_piece_is_drawn_without_a_use_button() -> void:
	Fixtures.trinket(self, &"goat_hoof", 0)
	var grid := LootGrid.new()
	grid.show_use = true
	add_child_autofree(grid)
	grid.rebuild()
	var buttons: Array = grid.get_child(0).find_children("*", "Button", true, false)
	assert_eq(buttons.size(), 0, "a trinket's cell has no Use button")

# --- held up by the slot ---------------------------------------------------------

func test_lucky_toe_holds_luck_up_while_carried() -> void:
	var before: int = int(GameState.item_stat_bonus.get("luck", 0))
	var toe: Dictionary = Fixtures.trinket(self, &"lucky_toe", 4)
	assert_eq(int(GameState.item_stat_bonus.get("luck", 0)), before + 1)
	GameState.discard_loot_at(Fixtures.index_of(toe))
	assert_eq(int(GameState.item_stat_bonus.get("luck", 0)), before, "binned, it takes it back")

func test_goat_hoof_rents_speed_and_gives_back_only_its_own() -> void:
	GameState.apply_status(&"speed", 2)
	var hoof: Dictionary = Fixtures.trinket(self, &"goat_hoof", 0)
	assert_eq(GameState.status_stacks(&"speed"), 3)
	GameState.discard_loot_at(Fixtures.index_of(hoof))
	assert_eq(GameState.status_stacks(&"speed"), 2, "the Speed it did not grant stays")

# --- Blueprint and the neighbour rule --------------------------------------------

func test_the_slot_to_the_right_does_not_wrap_a_row() -> void:
	assert_eq(LootPassives.neighbour_slot(0, "right"), 1)
	assert_eq(LootPassives.neighbour_slot(2, "right"), -1, "the end of a row has no right")
	assert_eq(LootPassives.neighbour_slot(5, "right"), -1)
	assert_eq(LootPassives.neighbour_slot(7, "right"), 8)

func test_blueprint_copies_the_piece_to_its_right() -> void:
	Fixtures.card(self, &"blueprint", 0)
	Fixtures.trinket(self, &"goat_hoof", 1)
	assert_eq(GameState.status_stacks(&"speed"), 2, "the hoof's Speed, and the copy's")
	assert_eq(LootPassives.copying_name(0), "Goat Hoof")

func test_moving_a_blueprint_away_takes_its_copy_back() -> void:
	Fixtures.card(self, &"blueprint", 0)
	Fixtures.trinket(self, &"goat_hoof", 1)
	GameState.move_loot(0, 2)          # right-hand column: nothing to its right
	assert_eq(GameState.status_stacks(&"speed"), 1, "only the hoof's own")
	assert_eq(LootPassives.copying_name(2), "")
	GameState.move_loot(2, 0)
	assert_eq(GameState.status_stacks(&"speed"), 2, "and back beside it, the copy returns")

func test_blueprint_chains_through_another_blueprint() -> void:
	Fixtures.card(self, &"blueprint", 3)
	Fixtures.card(self, &"blueprint", 4)
	Fixtures.trinket(self, &"lucky_toe", 5)
	var base: int = 0
	assert_eq(int(GameState.item_stat_bonus.get("luck", 0)), base + 3,
		"the toe, the Blueprint beside it, and the one beside that")

func test_blueprint_beside_nothing_does_nothing() -> void:
	Fixtures.card(self, &"blueprint", 0)
	assert_eq(LootPassives.copying_name(0), "")
	assert_eq(LootPassives.active().size(), 0)
	assert_true(LootPassives.usable_copy(GameState.loot_index_at_slot(0)).is_empty())

# --- Blueprint copies ANY loot (§2) ------------------------------------------------

func test_blueprint_beside_a_piece_you_use_becomes_one() -> void:
	var bp: Dictionary = Fixtures.card(self, &"blueprint", 0)
	var scroll: Dictionary = GameState.roll_loot_entry("scroll")
	GameState.take_loot_entry_at(scroll, 1)
	assert_eq(LootPassives.copying_name(0), LootSystem.display_name(scroll),
		"it names the scroll it copies")
	assert_eq(LootPassives.active().size(), 0, "a copied scroll is not a passive at work")
	assert_eq(String(LootPassives.usable_copy(Fixtures.index_of(bp)).get("id", "")),
		String(scroll.get("id", "")), "used, it is that scroll")
	assert_true(LootPassives.is_usable_at(Fixtures.index_of(bp)))

func test_using_a_blueprint_spends_it_as_the_piece_it_copies() -> void:
	var bp: Dictionary = Fixtures.card(self, &"blueprint", 0)
	Fixtures.card(self, &"v_the_hierophant", 1)
	var shields: int = GameState.bonus_shields
	LootSystem.use_loot(Fixtures.index_of(bp))
	assert_eq(GameState.bonus_shields, shields + 2, "the Hierophant's +2 Shields, once")
	assert_eq(GameState.loot_items.size(), 1, "the Blueprint is spent")
	assert_eq(String(Fixtures.at(1).get("id", "")), "v_the_hierophant", "the card it copied is not")

func test_a_blueprint_copying_a_usable_piece_wears_a_use_button() -> void:
	Fixtures.card(self, &"blueprint", 0)
	Fixtures.card(self, &"v_the_hierophant", 1)
	var grid := LootGrid.new()
	grid.show_use = true
	add_child_autofree(grid)
	grid.rebuild()
	var buttons: Array = grid.get_child(0).find_children("*", "Button", true, false)
	assert_eq(buttons.size(), 1, "the Blueprint's cell has a Use button")

func test_a_blueprint_copying_a_trigger_fires_it_as_itself() -> void:
	Fixtures.card(self, &"blueprint", 0)
	Fixtures.trinket(self, &"swallowed_penny", 1)
	var gold: int = GameState.gold
	GameState.change_hp(-1)
	assert_eq(GameState.gold, gold + 2, "the penny's coin, and the Blueprint's")

# --- pieces bigger than one cell (§10) --------------------------------------------

func test_a_flat_2x1_covers_two_cells_and_is_one_piece() -> void:
	Fixtures.trinket(self, &"carrot", 0)
	var i: int = GameState.loot_index_at_slot(0)
	assert_eq(GameState.loot_slots_of(i), [0, 1], "its cell and the one to its right")
	assert_eq(GameState.loot_index_at_slot(1), i)
	assert_eq(GameState.loot_space(), 7, "two of nine cells taken")
	assert_eq(LootPassives.active().size(), 1, "and it works once, not once per cell")

func test_a_2x1_does_not_run_off_the_end_of_a_row() -> void:
	var carrot: Dictionary = {"type": "trinket", "id": &"carrot", "rarity": "Common"}
	assert_false(GameState.piece_fits_at(carrot, 2, 0), "slot 2 has nothing to its right")
	assert_true(GameState.piece_fits_at(carrot, 2, 1), "turned, it stands in 2 and 5")

func test_a_big_piece_needs_its_shape_free_not_just_a_cell() -> void:
	# A checkerboard of 1x1 pieces leaves four free cells and no two side by side.
	for slot in [0, 2, 4, 6, 8]:
		Fixtures.trinket(self, &"goat_hoof", slot)
	assert_eq(GameState.loot_space(), 4)
	var carrot: Dictionary = {"type": "trinket", "id": &"carrot", "rarity": "Common"}
	assert_false(GameState.loot_fits(carrot), "no two free cells touch")
	assert_false(GameState.take_loot_entry(carrot))

func test_a_big_piece_turns_only_where_it_has_room() -> void:
	var carrot: Dictionary = Fixtures.trinket(self, &"carrot", 0)
	assert_true(GameState.turn_loot(Fixtures.index_of(carrot), 1), "0 and 3 are free")
	assert_eq(GameState.loot_slots_of(Fixtures.index_of(carrot)), [0, 3])
	Fixtures.trinket(self, &"goat_hoof", 1)
	assert_false(GameState.turn_loot(Fixtures.index_of(carrot), 0), "the hoof is in 1")

func test_a_big_piece_moves_and_swaps_with_the_one_piece_in_its_way() -> void:
	var carrot: Dictionary = Fixtures.trinket(self, &"carrot", 0)
	var hoof: Dictionary = Fixtures.trinket(self, &"goat_hoof", 4)
	assert_true(GameState.move_loot(4, 1), "the hoof onto the garlic's second cell")
	assert_eq(GameState.loot_slot_of(Fixtures.index_of(hoof)), 1)
	assert_eq(GameState.loot_slots_of(Fixtures.index_of(carrot)), [4, 5],
		"and the carrot goes where the hoof came from")

func test_a_big_piece_rides_its_bag_and_turns_with_it() -> void:
	assert_true(GameState.place_bag({"type": "bag", "id": &"leather_bag", "rarity": "Common"},
		Vector2i(3, 0)))
	var carrot: Dictionary = Fixtures.trinket(self, &"carrot", 9)
	var i: int = Fixtures.index_of(carrot)
	assert_eq(GameState.loot_slots_of(i), [9, 10], "the bag's top row")
	assert_true(GameState.move_bag(0, Vector2i(3, 0), 1))
	assert_eq(GameState.loot_slots_of(i), [9, 10], "the same two cells of the bag")
	assert_eq(int(carrot.get("rot", 0)), 1, "and it turned with them")
	var a: Vector2i = GameState.pack_cell_of(9)
	var b: Vector2i = GameState.pack_cell_of(10)
	assert_eq(absi(a.x - b.x) + absi(a.y - b.y), 1, "still side by side on screen")

# A BIG PIECE CAN SIT ACROSS OWNERS (23 Oct): half in the 3x3, half in a bag, or
# across two bags — and it is then in each bag.
func _bag(id: StringName, at: Vector2i) -> void:
	assert_true(GameState.place_bag({"type": "bag", "id": id, "rarity": "Common"}, at),
		"%s attaches at %s" % [id, at])

func test_a_big_piece_can_lie_across_the_3x3_and_a_bag() -> void:
	_bag(&"leather_bag", Vector2i(3, 0))            # slots 9-12, drawn at (3..4, 0..1)
	var hoof: Dictionary = Fixtures.trinket(self, &"goat_hoof", 2)
	var carrot: Dictionary = {"type": "trinket", "id": &"carrot", "rarity": "Common"}
	assert_true(GameState.piece_fits_at(carrot, 1, 0) == false, "1 and 2: the hoof is in 2")
	GameState.remove_loot_at(Fixtures.index_of(hoof))
	assert_true(GameState.piece_fits_at(carrot, 2, 0), "2 in the 3x3 and 9 in the bag")
	assert_true(GameState.take_loot_entry_at(carrot, 2))
	var i: int = GameState.loot_index_at_slot(2)
	assert_eq(GameState.loot_slots_of(i), [2, 9], "one piece on both owners' cells")
	assert_eq(GameState.bags_of_slot(2), [0], "and it is in the bag")
	assert_eq(GameState.loot_slots_of(i), [2, 9], "a second read lands it in the same place")

func test_a_bag_under_a_piece_across_it_stays_put() -> void:
	_bag(&"leather_bag", Vector2i(3, 0))
	assert_true(GameState.take_loot_entry_at(
		{"type": "trinket", "id": &"carrot", "rarity": "Common"}, 2))
	assert_true(GameState.bag_is_straddled(0))
	assert_false(GameState.move_bag(0, Vector2i(3, 1), 0),
		"moving it would pull the carrot in two")
	var i: int = GameState.loot_index_at_slot(2)
	assert_true(GameState.move_loot(2, 9), "moved wholly into the bag")
	assert_eq(GameState.loot_slots_of(i), [9, 10])
	assert_false(GameState.bag_is_straddled(0))
	assert_true(GameState.move_bag(0, Vector2i(3, 1), 0), "and now the bag moves, carrot and all")

func test_a_piece_across_two_bags_is_in_both() -> void:
	_bag(&"fanny_pack", Vector2i(3, 0))             # 1 tall, 2 wide: slots 9-10 at (3..4, 0)
	_bag(&"fanny_pack", Vector2i(3, 1))             # slots 11-12 at (3..4, 1)
	var broccoli: Dictionary = {"type": "trinket", "id": &"broccoli", "rarity": "Common"}
	assert_true(GameState.take_loot_entry_at(broccoli, 9), "2 tall: one cell in each bag")
	var i: int = GameState.loot_index_at_slot(9)
	assert_eq(GameState.loot_slots_of(i), [9, 11])
	assert_eq(GameState.bags_of_slot(9), [0, 1], "it is in both Fanny Packs")
	assert_eq(GameState.bags_of_slot(11), [0, 1], "asked from either of its cells")

func test_removing_an_earlier_bag_keeps_a_straddler_on_its_cells() -> void:
	_bag(&"protective_purse", Vector2i(0, 3))       # slot 9, below the 3x3
	_bag(&"leather_bag", Vector2i(3, 0))            # slots 10-13
	assert_true(GameState.take_loot_entry_at(
		{"type": "trinket", "id": &"carrot", "rarity": "Common"}, 2))
	var i: int = GameState.loot_index_at_slot(2)
	assert_eq(GameState.loot_slots_of(i), [2, 10])
	assert_false(GameState.remove_bag(0).is_empty(), "the empty purse comes off")
	assert_eq(GameState.loot_slots_of(GameState.loot_index_at_slot(2)), [2, 9],
		"the bag's cell renumbered down, the carrot still on it")

func test_the_grid_draws_a_big_piece_once_across_its_cells() -> void:
	Fixtures.trinket(self, &"carrot", 0)
	var grid := LootGrid.new()
	add_child_autofree(grid)
	grid.rebuild()
	grid.size = grid.get_combined_minimum_size()
	grid.notification(Container.NOTIFICATION_SORT_CHILDREN)
	var anchor: LootSlot = grid.get_child(0)
	var covered: LootSlot = grid.get_child(1)
	assert_true(anchor.visible and not covered.visible, "one picture, not two")
	assert_true(covered.is_filled(), "the covered cell is still taken")
	assert_gt(anchor.size.x, grid.cell_size().x * 1.5, "stretched over both cells")

# --- food and the enemy-defeat triggers (§11) -------------------------------------

func _kill(n: int = 1) -> void:
	for _i in range(n):
		TriggerBus.enemy_killed.emit({"enemy": null, "boss": false})

func test_garlic_pays_every_fourth_enemy_defeated() -> void:
	Fixtures.trinket(self, &"garlic", 0)
	var shields: int = GameState.shields
	_kill(3)
	assert_eq(GameState.shields, shields, "three is not four")
	assert_eq(int(LootPassives.kill_progress(GameState.loot_index_at_slot(0))["have"]), 3,
		"and the piece says how far along it is")
	_kill()
	assert_eq(GameState.shields, shields + 3, "the fourth pays +3 Temporary Shields")
	assert_eq(int(LootPassives.kill_progress(GameState.loot_index_at_slot(0))["have"]), 0)

func test_the_count_carries_from_game_to_game() -> void:
	Fixtures.trinket(self, &"garlic", 0)
	_kill(2)
	GameState.games_played += 1
	GameState.loot_uses_this_game = 0
	assert_eq(int(LootPassives.kill_progress(GameState.loot_index_at_slot(0))["have"]), 2)

func test_each_different_food_beside_a_food_makes_it_come_sooner() -> void:
	Fixtures.trinket(self, &"garlic", 4)            # stands in 4 and 7
	var garlic: int = GameState.loot_index_at_slot(4)
	assert_eq(int(LootPassives.kill_progress(garlic)["need"]), 4)
	Fixtures.trinket(self, &"cupcake", 5)
	assert_eq(int(LootPassives.kill_progress(garlic)["need"]), 3, "one food beside it")
	Fixtures.trinket(self, &"goat_hoof", 3)
	assert_eq(int(LootPassives.kill_progress(garlic)["need"]), 3, "a hoof is not food")
	Fixtures.trinket(self, &"cheese", 0)            # lies in 0 and 1, touching 4 from above
	assert_eq(int(LootPassives.kill_progress(GameState.loot_index_at_slot(4))["need"]), 2,
		"two different foods: 4 - 2")

func test_the_same_food_twice_is_not_a_different_food() -> void:
	Fixtures.trinket(self, &"garlic", 0)
	Fixtures.trinket(self, &"garlic", 3)
	assert_eq(int(LootPassives.kill_progress(GameState.loot_index_at_slot(0))["need"]), 4)

func test_food_never_counts_below_one() -> void:
	Fixtures.trinket(self, &"carrot", 4)            # lies in 4 and 5
	Fixtures.trinket(self, &"garlic", 0)            # stands in 0 and 3
	Fixtures.trinket(self, &"cheese", 7)            # lies in 7 and 8
	Fixtures.trinket(self, &"cupcake", 1)
	var carrot: int = GameState.loot_index_at_slot(4)
	assert_eq(LootPassives.adjacent_foods(carrot).size(), 3)
	assert_eq(int(LootPassives.kill_progress(carrot)["need"]), 1, "3 - 3, floored at 1")
	GameState.apply_status(&"bleed", 2)
	_kill()
	assert_eq(GameState.status_stacks(&"bleed"), 1, "every enemy now takes a stack off")

# Asked about every piece at once (GameState._note_ready_foods, on every change to
# the pack), the pack's passives and layout are handed in rather than worked out
# per piece — the per-piece version froze a 52-piece pack for 17 s. The answers
# are the same either way.
func test_the_progress_of_every_piece_is_the_same_asked_at_once() -> void:
	Fixtures.card(self, &"blueprint", 0)
	Fixtures.trinket(self, &"cupcake", 1)
	Fixtures.trinket(self, &"garlic", 3)
	Fixtures.trinket(self, &"goat_hoof", 5)
	_kill(2)
	var rows: Array = LootPassives.active()
	var layout: Array = GameState.loot_layout()
	var answered: int = 0
	for i in range(GameState.loot_items.size()):
		var alone: Dictionary = LootPassives.kill_progress(i)
		assert_eq(LootPassives.kill_progress(i, rows, layout), alone, "piece %d" % i)
		if not alone.is_empty():
			answered += 1
	assert_eq(answered, 3, "the Blueprint-cupcake, the cupcake and the garlic count charges")

# --- the pack's answers, kept until the pack moves (10 Dec 2026) ----------------
#
# The pack's passives (`active`), each piece's food and the pack's share of the
# statuses are kept against the pack's state, so a relic taken (384 of them, for
# a Calling Bell under 127 Ultra Duplicators) does not ask them all again. These
# hold the keeping to the answers it replaced.

func _ready_notes() -> int:
	return Notifications.history.filter(func(n): return String(n["text"]).contains("is ready")).size()

func test_a_food_made_ready_by_a_move_says_so_once_and_a_relic_is_not_news() -> void:
	Fixtures.trinket(self, &"garlic", 4)            # stands in 4 and 7; needs 4
	_kill(3)
	Notifications.clear()
	Fixtures.trinket(self, &"cupcake", 5)           # a food beside it: 4 - 1, and it holds 3
	assert_true(bool(LootPassives.kill_progress(GameState.loot_index_at_slot(4))["ready"]))
	assert_eq(_ready_notes(), 1, "the move that made it ready says so")
	GameState.add_item(Data.get_item2(&"lucky_hat"))
	assert_eq(_ready_notes(), 1, "a relic taken moves no food, so it is not news again")
	_kill()
	assert_false(bool(LootPassives.kill_progress(GameState.loot_index_at_slot(4))["ready"]),
		"it paid on the next charge and counts again")

func test_the_pack_holds_its_status_up_again_on_a_new_run_with_the_same_pack() -> void:
	Fixtures.trinket(self, &"goat_hoof", 0)
	assert_eq(GameState.status_stacks(&"speed"), 1)
	GameState.reset_run()
	assert_eq(GameState.status_stacks(&"speed"), 0)
	# The same piece in the same slot: the pack hashes as it did before the reset,
	# and the new run's fresh record of what is held up is what says "ask again".
	Fixtures.trinket(self, &"goat_hoof", 0)
	assert_eq(GameState.status_stacks(&"speed"), 1, "the new run's hoof holds its Speed up")

func test_a_pack_swapped_for_an_equal_one_is_answered_with_its_own_pieces() -> void:
	Fixtures.trinket(self, &"garlic", 0)
	assert_eq(LootPassives.active().size(), 1)
	# A load hands back every piece as an equal new one: the pack hashes the same,
	# and a kept row pointing at the old piece would count charges onto nothing.
	GameState.loot_items = GameState.loot_items.duplicate(true)
	var rows: Array = LootPassives.active()
	assert_eq(rows.size(), 1)
	assert_true(is_same(rows[0]["entry"], GameState.loot_items[0]), "the live piece, not the old one")
	_kill(2)
	assert_eq(int(LootPassives.kill_progress(0)["have"]), 2, "its charges land on the piece carried")

func test_a_kept_answer_is_a_copy_the_asker_may_change() -> void:
	Fixtures.trinket(self, &"garlic", 0)
	Fixtures.trinket(self, &"goat_hoof", 5)
	var rows: Array = LootPassives.active()
	rows.clear()
	assert_eq(LootPassives.active().size(), 2)

func test_a_food_moved_away_stops_counting_at_once() -> void:
	Fixtures.trinket(self, &"garlic", 4)            # stands in 4 and 7
	Fixtures.trinket(self, &"cupcake", 5)
	var garlic: int = GameState.loot_index_at_slot(4)
	assert_eq(int(LootPassives.kill_progress(garlic)["need"]), 3)
	assert_true(GameState.move_loot(5, 2), "the cupcake moves to the corner")
	assert_eq(int(LootPassives.kill_progress(GameState.loot_index_at_slot(4))["need"]), 4,
		"nothing beside it now")

func test_a_blueprint_copying_a_food_is_that_food() -> void:
	Fixtures.card(self, &"blueprint", 0)
	Fixtures.trinket(self, &"cupcake", 1)
	Fixtures.trinket(self, &"garlic", 3)            # stands in 3 and 6, under the Blueprint
	var bp: int = GameState.loot_index_at_slot(0)
	assert_eq(LootPassives.food_id_at(bp), &"cupcake")
	assert_eq(int(LootPassives.kill_progress(bp)["need"]), 5, "cupcake's 6, less the garlic")
	assert_eq(LootPassives.adjacent_foods(GameState.loot_index_at_slot(3)), [&"cupcake"],
		"for the garlic, a Blueprint-cupcake and a cupcake are one food")

# --- the hooks -------------------------------------------------------------------

func test_swallowed_penny_pays_on_any_health_lost() -> void:
	Fixtures.trinket(self, &"swallowed_penny", 0)
	var gold: int = GameState.gold
	GameState.change_hp(-1)
	assert_eq(GameState.gold, gold + 1)

func test_counterfeit_penny_answers_gold_the_run_paid() -> void:
	Fixtures.trinket(self, &"counterfeit_penny", 0)
	var gold: int = GameState.gold
	for _i in range(40):
		GameState.change_gold(1)
	assert_gt(GameState.gold, gold + 40, "half the time, one more")

func test_gold_a_passive_paid_does_not_roll_the_pennies() -> void:
	# THE COIN-CHAIN RULE: Swallowed Penny's coin is gold a trigger paid, so the
	# Counterfeit beside it never answers it — every hit is exactly one coin.
	Fixtures.trinket(self, &"swallowed_penny", 0)
	Fixtures.trinket(self, &"counterfeit_penny", 1)
	GameState.max_hp = 200
	GameState.hp = 200
	var gold: int = GameState.gold
	for _i in range(30):
		GameState.change_hp(-1)
	assert_eq(GameState.gold, gold + 30)

func test_rocket_pays_on_a_won_game_and_grows_on_a_boss() -> void:
	var rocket: Dictionary = Fixtures.card(self, &"rocket", 0)
	var gold: int = GameState.gold
	TriggerBus.game_won.emit({"game_id": &""})
	assert_eq(GameState.gold, gold + 1)
	TriggerBus.enemy_killed.emit({"enemy": null, "boss": true})
	assert_eq(int(rocket.get("counter", 0)), 2)
	TriggerBus.enemy_killed.emit({"enemy": null, "boss": false})
	assert_eq(int(rocket.get("counter", 0)), 2, "an ordinary body does not grow it")
	gold = GameState.gold
	TriggerBus.game_won.emit({"game_id": &""})
	assert_eq(GameState.gold, gold + 3)

func test_a_lost_game_pays_no_rocket() -> void:
	Fixtures.card(self, &"rocket", 0)
	var gold: int = GameState.gold
	TriggerBus.game_beaten.emit({"game_id": &""})
	assert_eq(GameState.gold, gold, "game_beaten is every game; Rocket wants a win")

func test_a_blueprinted_rocket_pays_its_payout_and_never_grows_it() -> void:
	Fixtures.card(self, &"blueprint", 0)
	var rocket: Dictionary = Fixtures.card(self, &"rocket", 1)
	TriggerBus.enemy_killed.emit({"enemy": null, "boss": true})
	assert_eq(int(rocket.get("counter", 0)), 2, "one boss is one step, copy or not")
	var gold: int = GameState.gold
	TriggerBus.game_won.emit({"game_id": &""})
	assert_eq(GameState.gold, gold + 6, "3 from the Rocket and 3 from its copy")

func test_to_the_moon_pays_one_per_five_gold() -> void:
	# Balatro's rate (the owner, 17 Nov 2026): 1 interest for every 5 Gold.
	Fixtures.card(self, &"to_the_moon", 0)
	GameState.set_gold(14)
	TriggerBus.game_won.emit({"game_id": &""})
	assert_eq(GameState.gold, 16, "two whole fives in 14, the stray four pays nothing")

func test_to_the_moon_pays_nothing_on_a_debt() -> void:
	Fixtures.card(self, &"to_the_moon", 0)
	GameState.set_gold(-10, true)
	TriggerBus.game_won.emit({"game_id": &""})
	assert_eq(GameState.gold, -10, "no interest on what you owe")

# --- Credit Card (Balatro, the owner 17 Nov 2026): down to -20 in a shop ----------

func _shop_with_one_relic_at(price: int) -> StringName:
	var gid: StringName = &"credit_card_shop"
	GameState.shop_bar = ShopSystem.bar_target()
	ShopSystem.open_at(gid)
	var shelf: Array = ShopSystem.shop_for(gid).get("stock", [])
	assert_false(shelf.is_empty(), "the shop has a shelf")
	shelf[0]["price"] = price
	shelf[0]["sold"] = false
	shelf[0].erase("currency")
	return gid

func test_credit_card_is_an_uncommon_balatro_joker() -> void:
	var c: CardData = Data.get_card(&"credit_card")
	assert_not_null(c)
	assert_true(c.is_passive())
	assert_eq(c.rarity, "Uncommon")
	assert_eq(c.gold_debt, 20)
	assert_true(c.tags.has("joker"))
	assert_true(ResourceLoader.exists("res://images2.0/cards/%s.png" % c.art_file()))

func test_without_a_credit_card_the_shop_wants_the_gold() -> void:
	var gid: StringName = _shop_with_one_relic_at(15)
	GameState.set_gold(5)
	assert_false(ShopSystem.can_afford(ShopSystem.stock(gid)[0]))
	assert_null(ShopSystem.buy(gid, 0))
	assert_eq(GameState.gold, 5)

func test_a_credit_card_buys_into_debt() -> void:
	Fixtures.card(self, &"credit_card", 0)
	assert_eq(GameState.gold_debt_limit(), 20)
	var gid: StringName = _shop_with_one_relic_at(15)
	GameState.set_gold(5)
	var price: int = ShopSystem.price_of(ShopSystem.stock(gid)[0])
	assert_not_null(ShopSystem.buy(gid, 0), "5 Gold buys a %d-Gold relic on credit" % price)
	assert_eq(GameState.gold, 5 - price)

# The rule is a card's alone, so the other kinds have no `gold_debt` at all. The
# sum used to read that missing field as an error, which ended it at 0: carrying
# any trinket, weapon or bag beside the card took its credit away.
func test_a_credit_card_still_works_beside_a_trinket() -> void:
	Fixtures.card(self, &"credit_card", 0)
	Fixtures.trinket(self, Data.all_trinkets()[0].id, 1)
	assert_eq(LootPassives.active().size(), 2, "both pieces are at work")
	assert_eq(GameState.gold_debt_limit(), 20, "the trinket adds nothing and takes nothing away")
	var gid: StringName = _shop_with_one_relic_at(15)
	GameState.set_gold(5)
	assert_true(ShopSystem.can_afford(ShopSystem.stock(gid)[0]), "still buys on credit")

func test_a_rule_no_piece_declares_totals_zero() -> void:
	Fixtures.trinket(self, Data.all_trinkets()[0].id, 0)
	assert_eq(LootPassives.total("gold_debt"), 0)
	assert_eq(LootPassives.total("no_such_rule"), 0)
	assert_true(LootPassives.holders("gold_debt").is_empty())

func test_the_debt_stops_at_minus_twenty() -> void:
	Fixtures.card(self, &"credit_card", 0)
	var gid: StringName = _shop_with_one_relic_at(30)
	GameState.set_gold(5)
	var price: int = ShopSystem.price_of(ShopSystem.stock(gid)[0])
	assert_eq(ShopSystem.can_afford(ShopSystem.stock(gid)[0]), 5 - price >= -20)
	GameState.set_gold(price - 20)
	assert_true(ShopSystem.can_afford(ShopSystem.stock(gid)[0]), "exactly -20 is allowed")
	GameState.set_gold(price - 21)
	assert_false(ShopSystem.can_afford(ShopSystem.stock(gid)[0]), "-21 is not")

func test_nothing_but_a_shop_goes_below_zero() -> void:
	Fixtures.card(self, &"credit_card", 0)
	GameState.set_gold(3)
	GameState.change_gold(-10)
	assert_eq(GameState.gold, 0, "a loss outside the shop stops at 0, card or not")

func test_a_debt_is_paid_down_and_not_deepened_or_wiped() -> void:
	GameState.set_gold(-12, true)
	GameState.change_gold(-5)
	assert_eq(GameState.gold, -12, "a loss cannot deepen a debt")
	EffectSystem.apply({"type": "lose_gold", "all": true}, {})
	assert_eq(GameState.gold, -12, "losing all your gold does not wipe what you owe")
	GameState.change_gold(5)
	assert_eq(GameState.gold, -7, "a gain pays it down")

func test_a_debt_outlasts_the_card() -> void:
	Fixtures.card(self, &"credit_card", 0)
	var gid: StringName = _shop_with_one_relic_at(15)
	GameState.set_gold(0)
	ShopSystem.buy(gid, 0)
	assert_lt(GameState.gold, 0)
	GameState.loot_items.clear()
	GameState.emit_signal("inventory_changed")
	assert_eq(GameState.gold_debt_limit(), 0)
	assert_lt(GameState.gold, 0, "the debt stays, as in Balatro")

func test_trading_card_pays_once_a_game() -> void:
	Fixtures.card(self, &"trading_card", 0)
	var gold: int = GameState.gold
	for _i in range(2):
		GameState.take_loot_entry(GameState.roll_loot_entry("card"))
		var binned: Dictionary = GameState.loot_items[-1]
		GameState.discard_loot_at(Fixtures.index_of(binned))
	assert_eq(GameState.gold, gold + 2, "two cards binned, one payout")
	GameState.games_played += 1
	GameState.take_loot_entry(GameState.roll_loot_entry("card"))
	GameState.discard_loot_at(GameState.loot_items.size() - 1)
	assert_eq(GameState.gold, gold + 4, "the next game pays again")

func test_binning_anything_else_is_not_trashing_a_card() -> void:
	Fixtures.card(self, &"trading_card", 0)
	var gold: int = GameState.gold
	GameState.take_loot_entry(GameState.roll_loot_entry("scroll"))
	GameState.discard_loot_at(GameState.loot_items.size() - 1)
	assert_eq(GameState.gold, gold)

func test_chaos_the_clown_pays_a_scramble_on_entering_a_shop() -> void:
	Fixtures.card(self, &"chaos_the_clown", 0)
	var before: int = GameState.scramble
	TriggerBus.shop_entered.emit({"game_id": &""})
	assert_eq(GameState.scramble, before + 1)

func test_isaacs_fork_rolls_only_on_a_win() -> void:
	Fixtures.trinket(self, &"isaacs_fork", 0)
	GameState.max_hp = 500
	GameState.hp = 1
	for _i in range(60):
		TriggerBus.game_beaten.emit({"game_id": &""})
	assert_eq(GameState.hp, 1, "a game merely finished pays nothing")
	for _i in range(60):
		TriggerBus.game_won.emit({"game_id": &""})
	assert_gt(GameState.hp, 1, "a quarter of sixty wins")

func test_hairpin_fills_a_relic_when_a_boss_arrives() -> void:
	var d6: ItemData = GameState.add_item(Data.get_item2(&"d6"))
	d6.current_charge = 0
	Fixtures.trinket(self, &"hairpin", 0)
	TriggerBus.boss_spawned.emit({"enemy": null, "instance": 0})
	assert_eq(d6.current_charge, d6.max_charge())

func test_wooden_cross_shields_the_start_of_a_game() -> void:
	Fixtures.trinket(self, &"wooden_cross", 0)
	var before: int = GameState.shields
	TriggerBus.game_selected.emit({"game_id": &"", "shields": 0})
	assert_eq(GameState.shields, before + 1)

func test_endless_nameless_drops_copies_of_what_you_use() -> void:
	Fixtures.trinket(self, &"endless_nameless", 0)
	if GameLoop2.grid_cols() <= 0:
		pending("no board to drop onto")
		return
	var dropped: int = 0
	for _i in range(40):
		GameState.take_loot_entry(GameState.roll_loot_entry("scroll"))
		var before: int = GameLoop2.drops.size()
		LootSystem.use_loot(GameState.loot_items.size() - 1)
		dropped += GameLoop2.drops.size() - before
		GameLoop2.drops.clear()
	assert_gt(dropped, 0, "a quarter of forty uses")

# --- the toast -------------------------------------------------------------------

func _last_note() -> Dictionary:
	return Notifications.history[-1] if not Notifications.history.is_empty() else {}

func test_a_firing_leaves_a_toast_with_its_art() -> void:
	Fixtures.trinket(self, &"swallowed_penny", 0)
	GameState.change_hp(-1)
	var note: Dictionary = _last_note()
	assert_eq(String(note.get("text", "")), "Swallowed Penny: +1 Gold")
	assert_not_null(note.get("icon"), "and the penny's picture")

func test_a_relic_firing_leaves_one_too() -> void:
	GameState.add_item(Data.get_item2(&"burning_blood"))
	GameState.hp = 1
	TriggerBus.game_beaten.emit({"game_id": &""})
	var found: bool = false
	for n in Notifications.history:
		if String(n.get("text", "")).begins_with("Burning Blood: ") and n.get("icon") != null:
			found = true
	assert_true(found)

func test_a_nested_firing_does_not_claim_what_fired_inside_it() -> void:
	# Swallowed Penny's coin sets off Dragon Fruit. The fruit's toast says its Max
	# Health; the penny's says only its own coin.
	GameState.add_item(Data.get_item2(&"dragon_fruit"))
	Fixtures.trinket(self, &"swallowed_penny", 0)
	GameState.change_hp(-1)
	var texts: Array = Notifications.history.map(func(n): return String(n.get("text", "")))
	assert_has(texts, "Swallowed Penny: +1 Gold")

func test_a_blueprint_fires_as_itself() -> void:
	Fixtures.card(self, &"blueprint", 0)
	Fixtures.trinket(self, &"swallowed_penny", 1)
	GameState.change_hp(-1)
	var texts: Array = Notifications.history.map(func(n): return String(n.get("text", "")))
	assert_has(texts, "Blueprint (Swallowed Penny): +1 Gold")

func test_a_miss_leaves_no_toast() -> void:
	# game_beaten posts its own "Beat …!" line, so the check is for the FORK's.
	Fixtures.trinket(self, &"isaacs_fork", 0)
	TriggerBus.game_beaten.emit({"game_id": &""})
	var forks: Array = Notifications.history.filter(
		func(n): return String(n.get("text", "")).begins_with("Isaac's Fork"))
	assert_eq(forks.size(), 0)

# --- the other two cards ----------------------------------------------------------

func test_the_emperor_summons_a_boss() -> void:
	var bosses_before: int = GameLoop2.stack.filter(
		func(e): return e.get("enemy") != null and e.get("enemy").is_boss()).size()
	var res: Dictionary = CardSystem.play_card({"type": "card", "id": &"iv_the_emperor"})
	var bosses_after: int = GameLoop2.stack.filter(
		func(e): return e.get("enemy") != null and e.get("enemy").is_boss()).size()
	assert_eq(bosses_after, bosses_before + 1, str(res.get("logs", [])))

func test_deck_of_cards_deals_a_card() -> void:
	var deck: ItemData = Data.get_item2(&"deck_of_cards")
	assert_not_null(deck)
	var before: int = GameState.loot_cards().size()
	for trig in deck.triggers:
		for e in trig.get("effects", []):
			EffectSystem.apply(e, {})
	assert_eq(GameState.loot_cards().size(), before + 1)

# --- a save --------------------------------------------------------------------------

func test_a_save_round_trip_does_not_double_a_rented_status() -> void:
	Fixtures.trinket(self, &"goat_hoof", 0)
	var rocket: Dictionary = Fixtures.card(self, &"rocket", 1)
	rocket["counter"] = 4
	assert_eq(GameState.status_stacks(&"speed"), 1)
	var data: Dictionary = SaveSystem._build_payload()
	SaveSystem._apply_save_data(data.duplicate(true))
	assert_eq(GameState.status_stacks(&"speed"), 1, "adopted, not granted twice")
	assert_eq(int(Fixtures.at(1).get("counter", 0)), 4, "the Rocket kept its payout")
	GameState.discard_loot_at(GameState.loot_index_at_slot(0))
	assert_eq(GameState.status_stacks(&"speed"), 0, "and still gives it back")

# --- Barricade and Echo Form, held (§8) ------------------------------------------

func test_echo_form_doubles_the_first_piece_and_says_so() -> void:
	Fixtures.card(self, &"echo_form", 0)
	GameState.add_pill_loot(&"luck_up")
	GameState.add_pill_loot(&"luck_up")
	GameState.luck = 0
	LootSystem.use_loot(GameState.loot_items.size() - 1)
	assert_eq(GameState.luck, 2, "the first pill, and its copy")
	LootSystem.use_loot(GameState.loot_items.size() - 1)
	assert_eq(GameState.luck, 3, "the second pill of the game is just itself")
	var texts: Array = Notifications.history.map(func(n): return String(n.get("text", "")))
	assert_true(texts.any(func(t): return String(t).begins_with("Echo Form: ")),
		"the copy leaves a toast")

func test_a_mid_game_save_keeps_the_first_copy_spent() -> void:
	Fixtures.card(self, &"echo_form", 0)
	GameState.add_pill_loot(&"luck_up")
	LootSystem.use_loot(GameState.loot_items.size() - 1)
	var data: Dictionary = SaveSystem._build_payload()
	SaveSystem._apply_save_data(data.duplicate(true))
	assert_eq(GameState.loot_uses_this_game, 1)
	assert_eq(GameState.extra_loot_copies(), 0, "a reload does not hand it out twice")

# --- a zap is a use, for every copy ability (§9) ----------------------------------

func test_endless_nameless_duplicates_a_wand_with_at_least_one_charge() -> void:
	Fixtures.trinket(self, &"endless_nameless", 0)
	if GameLoop2.grid_cols() <= 0:
		pending("no board to drop onto")
		return
	var found: Dictionary = {}
	for _i in range(60):
		GameState.add_wand_loot(&"wand_of_nothing")
		var entry: Dictionary = GameState.loot_items[-1]
		entry["charges"] = 1                       # this zap is its last
		LootSystem.use_loot(GameState.loot_items.size() - 1)
		for cell in GameLoop2.drops.keys():
			var d = GameLoop2.drops[cell]
			var loot = d.get("loot", d) if d is Dictionary else null
			if loot is Dictionary and String(loot.get("type", "")) == "wand":
				found = loot
		GameLoop2.drops.clear()
		if not found.is_empty():
			break
	assert_false(found.is_empty(), "a quarter of sixty zaps leave a copy")
	if not found.is_empty():
		assert_eq(int(found.get("charges", 0)), 1, "never an empty stick")
