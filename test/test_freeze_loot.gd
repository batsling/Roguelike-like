extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# THE FREEZE LOOT (the owner, 1 Dec 2026), out of research:
#   Ice Cube (Isaac)              trinket — a game chosen: 20% a random enemy +1 Freeze
#   Ring of Frost (Mewgenics)     trinket — an enemy hits you: 25% it gains +1 Freeze
#   Ice Cubes (Mewgenics)         weapon  — an enemy in the front 3 columns: Stun 1, Freeze 1
#   Potion of Frost (Pixel Dungeon), Rare — drunk +5 Freeze to you; thrown +5 Freeze to
#                                 the enemy there, THEN the Ice tile on that square
# Both chances roll through Luck (Stats.roll_chance), so a run piled high with Luck (400)
# is all but certain to hit and one piled low all but certain to miss — which is how
# these tests take the coin out of it.

var _luck: int

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 30
	GameState.hp = 30
	GameState.shields = 0
	_luck = GameState.luck

func after_each() -> void:
	GameState.luck = _luck
	GameState.reset_run()
	GameLoop2.reset()

func _freeze_of(inst: int) -> int:
	return GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"freeze")

func _enemy() -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.goal = "Beat it"
	e.health = 3
	e.damage = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	return e

# --- the content -----------------------------------------------------------------

func test_the_four_pieces_are_in_the_catalog() -> void:
	assert_not_null(Data.get_trinket(&"ice_cube"), "Ice Cube")
	assert_not_null(Data.get_trinket(&"ring_of_frost"), "Ring of Frost")
	var w: WeaponData = Data.get_weapon(&"ice_cubes")
	assert_not_null(w, "Ice Cubes")
	assert_eq(w.goal, "Use an ice cube", "its goal is the owner's")
	assert_eq(w.stun, 1)
	assert_eq(int(w.statuses.get("freeze", 0)), 1, "Stun 1 and Freeze 1")
	var p: PotionData = Data.get_potion(&"potion_of_frost")
	assert_not_null(p, "Potion of Frost")
	assert_eq(p.rarity, "Rare")

# --- Ice Cube --------------------------------------------------------------------

func test_ice_cube_freezes_a_random_enemy_when_a_game_starts() -> void:
	Fixtures.trinket(self, &"ice_cube", 0)
	GameState.luck = 400         # 200 sure rerolls: at 40, a 20% roll still missed 1 time in 100
	var inst: int = Fixtures.choose_solo(_enemy())
	GameState.fire_run_item_triggers("game_started", {})
	assert_eq(_freeze_of(inst), 1, "the one body on the board gained +1 Freeze")

const OVERWORLD := preload("res://scenes/redesign2/Overworld2.tscn")

func test_ice_cube_reaches_the_bodies_the_picked_game_brought() -> void:
	# `game_started` fires once the board is set (Overworld2._begin_game), so the
	# bodies this game brought are there to be picked — `game_selected` fires
	# before them.
	var ui = OVERWORLD.instantiate()
	add_child_autofree(ui)
	Fixtures.trinket(self, &"ice_cube", 0)
	GameState.luck = 400
	ui.choose_start(0)
	var frozen: int = 0
	for e in GameLoop2.stack:
		frozen += GameLoop2.entry_status_stacks(e, &"freeze")
	assert_eq(frozen, 1, "one body of the opening game froze")

func test_ice_cube_misses_when_its_luck_is_out() -> void:
	Fixtures.trinket(self, &"ice_cube", 0)
	GameState.luck = -40         # twenty sure rerolls to the WORSE side
	var inst: int = Fixtures.choose_solo(_enemy())
	GameState.fire_run_item_triggers("game_started", {})
	assert_eq(_freeze_of(inst), 0)

# --- Ring of Frost ----------------------------------------------------------------

func test_ring_of_frost_freezes_the_enemy_that_hits_you() -> void:
	Fixtures.trinket(self, &"ring_of_frost", 0)
	GameState.luck = 400
	var inst: int = Fixtures.choose_solo(_enemy())
	GameLoop2.entry_for(inst)["abilities"] = []
	Fixtures.park(inst, Vector2i(1, 0))
	var hp: int = GameState.hp
	GameLoop2.attempt_turn()
	assert_lt(GameState.hp, hp, "it swung at you")
	assert_eq(_freeze_of(inst), 1, "and the ring froze it")

func test_ring_of_frost_leaves_a_body_that_did_not_swing() -> void:
	Fixtures.trinket(self, &"ring_of_frost", 0)
	GameState.luck = 400
	var inst: int = Fixtures.choose_solo(_enemy())
	GameLoop2.entry_for(inst)["abilities"] = []
	Fixtures.park(inst, Vector2i(4, 0))      # too far back to reach you
	GameLoop2.attempt_turn()
	assert_eq(_freeze_of(inst), 0)

# --- Ice Cubes ---------------------------------------------------------------------

func test_ice_cubes_aims_at_enemies_in_the_front_three_columns() -> void:
	var near: int = Fixtures.body(Vector2i(3, 0))
	var far: int = Fixtures.body(Vector2i(4, 1))
	var entry: Dictionary = WeaponSystem.new_entry(Data.get_weapon(&"ice_cubes"))
	var cells: Array = WeaponSystem.aim_cells(entry)
	assert_true(cells.has(Vector2i(3, 0)), "column 3 is in reach")
	assert_false(cells.has(Vector2i(4, 1)), "column 4 is not")
	assert_false(cells.has(Vector2i(2, 2)), "and an empty square is not a target")
	assert_string_contains(WeaponSystem.aim_words(Data.get_weapon(&"ice_cubes")),
		"front 3 columns")
	WeaponSystem.swing(entry, {"target": Vector2i(3, 0)})
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(near)), 1, "Stun 1")
	assert_eq(_freeze_of(near), 1, "and Freeze 1")
	assert_eq(_freeze_of(far), 0)

# --- Potion of Frost ----------------------------------------------------------------

func test_drinking_potion_of_frost_freezes_you() -> void:
	PotionSystem.quaff_potion({"type": "potion", "id": &"potion_of_frost"})
	assert_eq(GameState.status_stacks(&"freeze"), 5, "+5 Freeze on you")

func test_throwing_it_freezes_the_enemy_then_lays_ice() -> void:
	var inst: int = Fixtures.body(Vector2i(2, 1))
	PotionSystem.throw_potion({"type": "potion", "id": &"potion_of_frost"},
		{"target": Vector2i(2, 1)})
	assert_true(GameLoop2.tiles.has(Vector2i(2, 1)), "ice on the square")
	assert_eq(GameLoop2.tile_at(Vector2i(2, 1)).id, &"ice")
	assert_eq(_freeze_of(inst), 6, "+5 from the bottle, then +1 from the ice laid under it")

func test_thrown_at_a_burning_enemy_the_freeze_is_spent_first_and_the_ice_stays() -> void:
	# The owner: "in that order, so it gets rid of a lot of the freeze before
	# attempting to put down a tile". The 5 Freeze cancels the Burn — both go, as
	# any Freeze given to a burning body does — and the ice then lands on a body
	# that is no longer burning, so it stays and adds its own +1.
	var inst: int = Fixtures.body(Vector2i(3, 2))
	GameLoop2.apply_status_to(inst, &"burn", 2)
	PotionSystem.throw_potion({"type": "potion", "id": &"potion_of_frost"},
		{"target": Vector2i(3, 2)})
	assert_eq(GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"burn"), 0, "the Burn is gone")
	assert_true(GameLoop2.tiles.has(Vector2i(3, 2)), "so the ice stays")
	assert_eq(_freeze_of(inst), 1, "and only the ice's own Freeze is left")
