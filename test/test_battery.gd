extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# THE BATTERY (docs/loot-passives.md §23; The Binding of Isaac: Rebirth, the owner,
# 6 Dec 2026). Everything that runs on Charge can be charged past full, holding one
# extra USE's worth per Battery: a relic's whole bar, a wand's one charge, a
# weapon's whole swing. A use takes one use's worth off, and a Battery that leaves
# takes what it was holding.
#
# Pack slots, as test_weapons lays them out:
#   0 1 2
#   3 4 5
#   6 7 8

const D6 := &"d6"                    # a relic whose bar is 2
const WAND := &"wand_of_death"        # a wand dealt with 1 charge
const SWORD := &"wooden_sword"        # a weapon that swings at 3

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	Notifications.clear()

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func _battery() -> ItemData:
	return GameState.add_item(Data.get_item2(&"the_battery"))

func _d6() -> ItemData:
	var d6: ItemData = GameState.add_item(Data.get_item2(D6))
	assert_eq(d6.max_charge(), 2, "the D6's bar is two")
	return d6

func _wand() -> Dictionary:
	GameState.add_wand_loot(WAND)
	return GameState.loot_items[-1]

func _sword(charges: int) -> Dictionary:
	var entry: Dictionary = WeaponSystem.new_entry(Data.get_weapon(SWORD))
	entry["charges"] = charges
	assert_true(GameState.take_loot_entry_at(entry, 0), "the sword fits at 0")
	return Fixtures.at(0)

func _drop_battery(b: ItemData) -> void:
	GameState.remove_item_at(GameState.inventory.find(b))

# --- the content -----------------------------------------------------------------

func test_the_battery_is_an_uncommon_relic_tagged_battery() -> void:
	var b: ItemData = Data.get_item2(&"the_battery")
	assert_not_null(b, "The Battery is in the catalogue")
	assert_eq(b.rarity, ItemData.Rarity.UNCOMMON, "Uncommon")
	assert_true(b.tags.has("battery"), "tagged battery")
	assert_eq(b.overcharge, 1, "one extra use's worth")
	assert_eq(b.source_game, "The Binding of Isaac: Rebirth")
	assert_not_null(b.image, "with its picture")

func test_batteries_stack() -> void:
	assert_eq(GameState.overcharge_uses(), 0, "none held, no overcharge")
	_battery()
	assert_eq(GameState.overcharge_uses(), 1)
	_battery()
	assert_eq(GameState.overcharge_uses(), 2, "each Battery adds one more")

# --- a relic ---------------------------------------------------------------------

func test_without_a_battery_a_relic_stops_at_full_and_empties_on_use() -> void:
	var d6: ItemData = _d6()
	GameState.charge_all_items(5)
	assert_eq(d6.current_charge, 2, "full is full")
	assert_true(GameState.use_item(d6))
	assert_eq(d6.current_charge, 0, "and a use empties it, as it always did")

func test_a_battery_holds_a_second_use_of_a_relic() -> void:
	_battery()
	var d6: ItemData = _d6()
	GameState.charge_all_items(5)
	assert_eq(d6.current_charge, 4, "full plus one bar's worth")
	assert_true(GameState.use_item(d6))
	assert_eq(d6.current_charge, 2, "a use takes ONE use's worth off")
	assert_true(GameState.can_fire_item(d6), "so it is still ready")
	assert_true(GameState.use_item(d6))
	assert_eq(d6.current_charge, 0)
	assert_false(GameState.can_fire_item(d6), "and the second use empties it")

func test_two_batteries_hold_two_more_uses() -> void:
	_battery()
	_battery()
	var d6: ItemData = _d6()
	GameState.charge_all_items(10)
	assert_eq(d6.current_charge, 6, "three uses' worth")
	assert_eq(GameState.charge_thing_room(d6), 0, "and no room past that")

# --- a wand ----------------------------------------------------------------------

func test_a_battery_lets_a_wand_take_one_more_charge() -> void:
	var wand: Dictionary = _wand()
	assert_eq(WandSystem.charges_of(wand), 1, "dealt at its own count")
	assert_false(GameState.chargeable_wands().has(wand), "full, without a Battery")
	_battery()
	assert_true(GameState.chargeable_wands().has(wand), "room for one more with one")
	GameState.charge_loot_entry(wand, 5)
	assert_eq(WandSystem.charges_of(wand), 2, "one zap's worth past full, no more")

# --- a weapon --------------------------------------------------------------------

func test_a_battery_holds_a_second_swing() -> void:
	_battery()
	var sword: Dictionary = _sword(3)
	assert_eq(WeaponSystem.room(sword), 3, "room for a whole swing more")
	GameState.charge_loot_entry(sword, 3)
	assert_eq(WeaponSystem.charges_of(Fixtures.at(0)), 6, "two swings held")
	var inst: int = Fixtures.body(Vector2i(1, 1))
	LootSystem.use_loot(GameState.loot_index_at_slot(0), {"target": Vector2i(1, 1)})
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), 1, "it swung")
	assert_eq(WeaponSystem.charges_of(Fixtures.at(0)), 3, "one swing's worth came off")
	assert_true(WeaponSystem.is_ready(Fixtures.at(0)), "and it is still ready")

func test_without_a_battery_a_swing_still_spends_every_charge() -> void:
	_sword(3)
	Fixtures.body(Vector2i(1, 1))
	LootSystem.use_loot(GameState.loot_index_at_slot(0), {"target": Vector2i(1, 1)})
	assert_eq(WeaponSystem.charges_of(Fixtures.at(0)), 0)

func test_the_swing_button_says_how_many_swings_are_held() -> void:
	_battery()
	var sword: Dictionary = _sword(6)
	var btn: Button = LootGrid._weapon_button(sword, func() -> void: pass, false)
	assert_eq(btn.text, "Swing ×2", "the meter only shows below full, so the button says it")
	btn.free()
	sword["charges"] = 3
	btn = LootGrid._weapon_button(sword, func() -> void: pass, false)
	assert_eq(btn.text, "Swing", "one swing held is the ordinary button")
	btn.free()

# --- a Battery that leaves -------------------------------------------------------

func test_a_battery_that_leaves_takes_what_it_was_holding() -> void:
	var b: ItemData = _battery()
	var d6: ItemData = _d6()
	# The sword first: it is put at slot 0, and a wand granted before it would be
	# standing there.
	var sword: Dictionary = _sword(6)
	var wand: Dictionary = _wand()
	GameState.charge_all_items(5)
	GameState.charge_loot_entry(wand, 1)
	assert_eq([d6.current_charge, WandSystem.charges_of(wand), WeaponSystem.charges_of(sword)],
		[4, 2, 6], "all three overcharged")
	_drop_battery(b)
	assert_eq(d6.current_charge, 2, "the relic back to full")
	assert_eq(WandSystem.charges_of(wand), 1, "the wand back to its count")
	assert_eq(int(Fixtures.at(0).get("charges", -1)), 3, "the weapon back to one swing")

func test_one_of_two_batteries_leaving_trims_only_its_share() -> void:
	var b: ItemData = _battery()
	_battery()
	var d6: ItemData = _d6()
	GameState.charge_all_items(10)
	assert_eq(d6.current_charge, 6)
	_drop_battery(b)
	assert_eq(d6.current_charge, 4, "the other Battery still holds its use")

func test_an_overcharged_bar_survives_a_save() -> void:
	_battery()
	var d6: ItemData = _d6()
	GameState.charge_all_items(5)
	assert_eq(d6.current_charge, 4)
	# The inventory's own round trip, the part of a save a relic's bar rides in.
	var back: Array = SaveSystem._resolve_inventory(
		SaveSystem._serialize_inventory(GameState.inventory))
	var dice: Array = back.filter(func(it): return it is ItemData and it.id == D6)
	assert_eq(dice.size(), 1)
	assert_eq((dice[0] as ItemData).current_charge, 4, "both uses came back")
