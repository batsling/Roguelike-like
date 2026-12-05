extends GutTest

# BACKPACK BATTLES' ICE ARMOR RECIPE (the owner, 1 Dec 2026):
#   Snowball (Backpack Battles)  Uncommon 1x1 — start of combat: a random enemy +2 Freeze
#   Leather Armor                Uncommon 3x2 — start of combat: +3 Temporary Shield
#   Ice Armor                    Rare 3x2     — start of combat: +4 Temporary Shield and
#                                               a random enemy +3 Freeze
# Leather Armor + anything with "snowball" — that Snowball, or Brotato's, which now
# carries the tag too — evolves into Ice Armor, both used up. The first evolution
# whose base and result are TRINKETS (docs/loot-passives.md §13).
#
# Pack slots:
#   0 1 2
#   3 4 5
#   6 7 8

const Fixtures := preload("res://test/helpers/fixtures.gd")

var _saved_evolutions: Dictionary

func before_each() -> void:
	_saved_evolutions = GameStats.evolutions.duplicate(true)
	GameState.reset_run()
	GameLoop2.reset()
	GameState.shields = 0
	Notifications.clear()

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameStats.evolutions = _saved_evolutions
	GameStats.save_data()

func _enemy() -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.goal = "Beat it"
	e.health = 3
	e.damage = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	return e

func _freeze_of(inst: int) -> int:
	return GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"freeze")

func _ice_armor_ready(entry: Dictionary) -> Array:
	return WeaponSystem.evolutions_ready(entry).filter(
		func(r): return (r["evo"] as EvolutionData).result == &"ice_armor")

func _held(type: String, id: StringName) -> Array:
	return GameState.loot_items.filter(func(e): return e is Dictionary \
		and String(e.get("type", "")) == type and StringName(e.get("id", "")) == id)

# --- the data ---------------------------------------------------------------------

func test_the_three_trinkets_are_backpack_battles_own_shapes() -> void:
	var s: TrinketData = Data.get_trinket(&"snowball")
	var l: TrinketData = Data.get_trinket(&"leather_armor")
	var i: TrinketData = Data.get_trinket(&"ice_armor")
	assert_eq([s.display_name, s.rarity, s.size], ["Snowball (Backpack Battles)", "Uncommon",
		Vector2i(1, 1)])
	assert_eq([l.rarity, l.size], ["Uncommon", Vector2i(2, 3)], "two wide, three tall")
	assert_eq([i.rarity, i.size], ["Rare", Vector2i(2, 3)], "the same shape as Leather Armor")
	assert_true(Locations.tags_of(s).has("snowball"))

func test_brotatos_snowball_carries_its_game_and_the_snowball_tag() -> void:
	var it: ItemData = Data.get_item2(&"snowball")
	assert_eq(it.display_name, "Snowball (Brotato)", "two games share the name")
	assert_true(Locations.tags_of(it).has("snowball"))

func test_the_evolution_is_a_trinket_into_a_trinket() -> void:
	var evo: EvolutionData = Data.all_evolutions().filter(
		func(e): return e.id == &"ice_armor")[0]
	assert_eq([evo.base_type, evo.base, evo.result_type, evo.need_tag, evo.consumes],
		["trinket", &"leather_armor", "trinket", "snowball", true])
	assert_eq(WeaponSystem.result_name(evo), "Ice Armor")
	assert_eq(WeaponSystem.base_words(evo), "Leather Armor")
	assert_not_null(WeaponSystem.result_art(evo), "the result's picture is found")
	assert_not_null(WeaponSystem.base_art(evo), "and the base's")

# --- start of combat ---------------------------------------------------------------

func test_snowball_freezes_a_random_enemy_by_two() -> void:
	Fixtures.trinket(self, &"snowball", 0)
	var inst: int = Fixtures.choose_solo(_enemy())
	GameState.fire_run_item_triggers("game_started", {})
	assert_eq(_freeze_of(inst), 2)

func test_leather_armor_gives_three_temporary_shield() -> void:
	Fixtures.trinket(self, &"leather_armor", 0)
	GameState.fire_run_item_triggers("game_selected", {})
	assert_eq(GameState.shields, 3)

func test_ice_armor_gives_four_shield_and_freezes_an_enemy_by_three() -> void:
	Fixtures.trinket(self, &"ice_armor", 0)
	var inst: int = Fixtures.choose_solo(_enemy())
	GameState.fire_run_item_triggers("game_started", {})
	assert_eq(GameState.shields, 4)
	assert_eq(_freeze_of(inst), 3)

# --- the evolution -----------------------------------------------------------------

func test_leather_armor_and_the_snowball_trinket_make_ice_armor() -> void:
	var armor: Dictionary = Fixtures.trinket(self, &"leather_armor", 0)
	Fixtures.trinket(self, &"snowball", 2)
	var ready: Array = _ice_armor_ready(armor)
	assert_eq(ready.size(), 1, "Leather Armor can evolve")
	var grown: Dictionary = WeaponSystem.evolve(Fixtures.index_of(armor), ready[0]["evo"],
		ready[0]["candidates"])
	assert_eq([String(grown.get("type")), grown.get("id")], ["trinket", &"ice_armor"])
	assert_eq(_held("trinket", &"leather_armor").size(), 0, "the armor turned")
	assert_eq(_held("trinket", &"snowball").size(), 0, "the Snowball is used up")
	assert_eq(_held("trinket", &"ice_armor").size(), 1)
	assert_eq(int(grown.get("pack_slot", -1)), 0, "it stands where the Leather Armor stood")
	assert_eq(GameStats.evolution_count(&"ice_armor"), int(_saved_evolutions.get("ice_armor", 0)) + 1)

func test_brotatos_snowball_on_the_shelf_counts_too() -> void:
	var armor: Dictionary = Fixtures.trinket(self, &"leather_armor", 0)
	var held: ItemData = GameState.add_item(Data.get_item2(&"snowball"))
	var ready: Array = _ice_armor_ready(armor)
	assert_eq(ready.size(), 1, "the relic answers the snowball tag")
	assert_eq(String(ready[0]["candidates"][0]["kind"]), "item")
	WeaponSystem.evolve(Fixtures.index_of(armor), ready[0]["evo"], ready[0]["candidates"])
	assert_eq(_held("trinket", &"ice_armor").size(), 1)
	assert_false(GameState.inventory.has(held), "and is used up")

func test_leather_armor_alone_cannot_evolve() -> void:
	var armor: Dictionary = Fixtures.trinket(self, &"leather_armor", 0)
	assert_eq(_ice_armor_ready(armor).size(), 0)

func test_a_snowball_is_not_a_base() -> void:
	Fixtures.trinket(self, &"leather_armor", 0)
	var ball: Dictionary = Fixtures.trinket(self, &"snowball", 2)
	assert_eq(_ice_armor_ready(ball).size(), 0, "only the armor turns")
