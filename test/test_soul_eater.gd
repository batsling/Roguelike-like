extends GutTest

# GARLIC AND SOUL EATER (the owner, 29 Nov 2026): Vampire Survivors' Garlic is a
# weapon, ANY garlic — either game's — evolves into Soul Eater beside anything with
# "heart", the heart kept, and the first Soul Eater unlocks Poe Ratcho, who starts
# with a Garlic. Also the double-name rule the two Garlics brought in, and the
# Whip taking Antonio's goal. docs/loot-passives.md §13, docs/achievements.md.
#
# Pack slots, as test_loot_passives lays them out:
#   0 1 2
#   3 4 5
#   6 7 8

const Fixtures := preload("res://test/helpers/fixtures.gd")

var _saved_achievements: Dictionary
var _saved_evolutions: Dictionary

func before_each() -> void:
	_saved_achievements = GameStats.achievements.duplicate(true)
	_saved_evolutions = GameStats.evolutions.duplicate(true)
	GameState.reset_run()
	GameLoop2.reset()
	Notifications.clear()

func after_each() -> void:
	Achievements.bypass = true
	GameState.reset_run()
	GameLoop2.reset()
	GameStats.achievements = _saved_achievements
	GameStats.evolutions = _saved_evolutions
	GameStats.save_data()

func _weapon(id: StringName, slot: int) -> Dictionary:
	var entry: Dictionary = WeaponSystem.new_entry(Data.get_weapon(id), false)
	assert_true(GameState.take_loot_entry_at(entry, slot), "%s fits at %d" % [id, slot])
	return Fixtures.at(slot)

func _is_garlic_weapon(e) -> bool:
	return String(e.get("type", "")) == "weapon" and String(e.get("id", "")) == "garlic"

func _heals_on_hit(t) -> bool:
	if t.get("on") != "weapon_hit":
		return false
	for e in t.get("effects", []):
		if e.get("type") == "gain_hp":
			return true
	return false

func _soul_eater_ready(entry: Dictionary) -> Array:
	return WeaponSystem.evolutions_ready(entry).filter(
		func(r): return (r["evo"] as EvolutionData).result == &"soul_eater")

# --- the data ---------------------------------------------------------------------

func test_garlic_is_a_common_1x1_that_stuns_the_front_column() -> void:
	var g: WeaponData = Data.get_weapon(&"garlic")
	assert_not_null(g)
	assert_eq(g.display_name, "Garlic (Vampire Survivors)")
	assert_eq([g.rarity, g.size, g.aim, g.area, g.stun], ["Common", Vector2i(1, 1), "none",
		"1 column", 1])
	assert_true(g.tags.has("garlic"))
	assert_eq(g.goal, Data.get_character2(&"poe_ratcho").level_up_condition, "Poe's goal")
	assert_not_null(LootPassives.load_weapon_art(g), "its picture")

func test_soul_eater_stuns_the_front_two_columns_and_heals_per_enemy_hit() -> void:
	var s: WeaponData = Data.get_weapon(&"soul_eater")
	assert_not_null(s)
	assert_eq([s.rarity, s.size, s.aim, s.area, s.stun], ["Rare", Vector2i(1, 1), "none",
		"2 columns", 2])
	assert_eq(s.goal, Data.get_weapon(&"garlic").goal, "it keeps Garlic's goal")
	assert_true(s.triggers.any(_heals_on_hit), "+1 Health for each enemy hit")
	assert_false(s.tags.has("garlic"), "not garlic itself, or it would evolve into itself")
	assert_not_null(LootPassives.load_weapon_art(s))

func test_the_areas_are_whole_columns() -> void:
	var rows: int = GameLoop2.grid_rows()
	var front: Array = WeaponSystem.hit_cells({"type": "weapon", "id": &"garlic"},
		WeaponSystem.fixed_cell())
	assert_eq(front.size(), rows, "every square of the front column")
	assert_true(front.all(func(c): return (c as Vector2i).x == 1))
	var two: Array = WeaponSystem.hit_cells({"type": "weapon", "id": &"soul_eater"},
		WeaponSystem.fixed_cell())
	assert_eq(two.size(), rows * mini(2, GameLoop2.grid_cols()), "the front two columns")
	assert_true(two.all(func(c): return (c as Vector2i).x in [1, 2]))
	assert_eq(WeaponSystem.area_words("2 columns"), "2 columns")

func test_the_whip_and_bloody_tear_take_antonios_goal() -> void:
	var goal: String = Data.get_character2(&"antonio_belpaese").level_up_condition
	assert_eq(Data.get_weapon(&"whip").goal, goal)
	assert_eq(Data.get_weapon(&"bloody_tear").goal, goal, "an evolution keeps its base's goal")

func test_poe_starts_with_garlic_not_pummarola() -> void:
	var poe: CharacterData = Data.get_character2(&"poe_ratcho")
	assert_false(poe.starting_items.has(&"pummarola"))
	assert_true(poe.starting_loot.any(_is_garlic_weapon))

func test_a_name_two_games_share_carries_its_game_and_keeps_its_id() -> void:
	assert_eq(Data.get_trinket(&"garlic").display_name, "Garlic (Backpack Battles)")
	assert_eq(Data.get_item2(&"fanny_pack").display_name,
		"Fanny Pack (The Binding of Isaac: Rebirth)")
	assert_eq(Data.get_bag(&"fanny_pack").display_name, "Fanny Pack (Backpack Battles)")

# --- evolving -----------------------------------------------------------------------

func test_garlic_and_a_heart_relic_make_soul_eater_and_the_heart_stays() -> void:
	var g: Dictionary = _weapon(&"garlic", 0)
	assert_true(_soul_eater_ready(g).is_empty(), "nothing with heart yet")
	var heart: ItemData = Fixtures.give(self, &"hollow_heart")
	var ready: Array = _soul_eater_ready(g)
	assert_eq(ready.size(), 1, "Hollow Heart is a heart")
	g["charges"] = 2
	var grown: Dictionary = WeaponSystem.evolve(Fixtures.index_of(g), ready[0]["evo"],
		ready[0]["candidates"])
	assert_eq(String(grown.get("id", "")), "soul_eater")
	assert_eq(WeaponSystem.charges_of(grown), 2, "a weapon keeps its charges")
	assert_true(GameState.inventory.has(heart), "Consume None: the heart is kept")
	assert_false(GameState.loot_items.any(_is_garlic_weapon), "the Garlic is gone")

func test_the_backpack_battles_garlic_evolves_too() -> void:
	var t: Dictionary = Fixtures.trinket(self, &"garlic", 0)
	Fixtures.give(self, &"pummarola")
	var ready: Array = _soul_eater_ready(t)
	assert_eq(ready.size(), 1, "a garlic TRINKET is a Soul Eater's base as well")
	var grown: Dictionary = WeaponSystem.evolve(Fixtures.index_of(t), ready[0]["evo"],
		ready[0]["candidates"])
	assert_eq(String(grown.get("type", "")), "weapon")
	assert_eq(String(grown.get("id", "")), "soul_eater")
	assert_eq(WeaponSystem.charges_of(grown), 0, "a trinket had no charge to bring")
	assert_false(GameState.loot_items.any(func(e): return String(e.get("type", "")) == "trinket"),
		"the trinket became the weapon")

func test_a_heart_in_the_pack_counts_as_well_as_a_relic() -> void:
	# "any heart tagged item or loot": every kind of pack loot is searched for the
	# tag now, not only trinkets. With no heart loot in the content yet, the tag is
	# looked for on a weapon that has it: the Garlic itself, for a garlic need.
	var g: Dictionary = _weapon(&"garlic", 0)
	var found: Array = WeaponSystem.tagged_things("garlic")
	var hit: bool = false
	for c in found:
		if c.get("kind") == "loot" and is_same(c["entry"], g):
			hit = true
	assert_true(hit, "a garlic WEAPON in the pack carries the tag")
	assert_true(WeaponSystem.tagged_things("garlic", g).is_empty(),
		"and the piece that is evolving is never its own requirement")

func test_soul_eater_is_not_a_base_for_itself() -> void:
	var s: Dictionary = _weapon(&"soul_eater", 0)
	Fixtures.give(self, &"hollow_heart")
	assert_true(_soul_eater_ready(s).is_empty())

func test_the_pack_says_evolve_on_a_trinket_that_can() -> void:
	var t: Dictionary = Fixtures.trinket(self, &"garlic", 0)
	assert_false(LootGrid._can_evolve(t), "no heart yet")
	Fixtures.give(self, &"hollow_heart")
	assert_true(LootGrid._can_evolve(t))
	assert_false(LootGrid._can_evolve(_weapon(&"garlic", 2)),
		"a weapon says it on its own button")

func test_the_hero_sword_takes_either_garlic_for_stankus_toothpick() -> void:
	var sword: Dictionary = _weapon(&"hero_sword", 0)
	_weapon(&"garlic", 3)
	assert_true(WeaponSystem.evolutions_ready(sword).any(
		func(r): return (r["evo"] as EvolutionData).result == &"stankus_toothpick"),
		"the Vampire Survivors Garlic is garlic too")

# --- Poe ---------------------------------------------------------------------------

func test_the_first_soul_eater_unlocks_poe() -> void:
	Achievements.bypass = false
	GameStats.achievements = {}
	GameStats.evolutions = {}
	var a: AchievementData = Achievements.for_character(&"poe_ratcho")
	assert_not_null(a, "an achievement locks Poe")
	assert_eq([a.metric, a.tag, a.goal], ["evolved", "soul_eater", 1])
	assert_true(Achievements.character_locked(&"poe_ratcho"))
	var g: Dictionary = _weapon(&"garlic", 0)
	Fixtures.give(self, &"hollow_heart")
	var ready: Array = _soul_eater_ready(g)
	WeaponSystem.evolve(Fixtures.index_of(g), ready[0]["evo"], ready[0]["candidates"])
	assert_eq(GameStats.evolution_count(&"soul_eater"), 1, "on record for the profile")
	await wait_frames(2)
	assert_false(Achievements.character_locked(&"poe_ratcho"), "Poe is unlocked")
