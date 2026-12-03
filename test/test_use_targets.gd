extends GutTest

# WHETSTONE AND WAR PAINT, and WHAT A USE WOULD LAND ON (the owner, 29 Nov 2026):
# Slay the Spire's two one-use relics upgrade 2 random attacks (attack cards and
# weapons) or skill cards, and hovering any Use button that acts on pack pieces
# lights its targets green — or wears a red ✕ when there are none (UseTargets).
#
# Pack slots, as test_loot_passives lays them out:
#   0 1 2
#   3 4 5
#   6 7 8

const Fixtures := preload("res://test/helpers/fixtures.gd")

var _stand_in: Node = null

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	Notifications.clear()
	# A relic's Use fires where a map is mounted (GameState.can_fire_item).
	_stand_in = Node.new()
	add_child_autofree(_stand_in)
	GameState.overworld_scene = _stand_in

func after_each() -> void:
	GameState.overworld_scene = null
	GameState.reset_run()
	GameLoop2.reset()

func _weapon(id: StringName, slot: int) -> Dictionary:
	var entry: Dictionary = WeaponSystem.new_entry(Data.get_weapon(id), false)
	assert_true(GameState.take_loot_entry_at(entry, slot), "%s fits at %d" % [id, slot])
	return Fixtures.at(slot)

func _has(list: Array, entry) -> bool:
	return list.any(func(e): return is_same(e, entry))

# --- the data ---------------------------------------------------------------------

func test_whetstone_and_war_paint_are_common_one_use_relics() -> void:
	var w: ItemData = Data.get_item2(&"whetstone")
	var p: ItemData = Data.get_item2(&"war_paint")
	assert_not_null(w)
	assert_not_null(p)
	assert_eq(w.display_name, "Whetstone (Slay the Spire)")
	assert_eq([w.max_uses, p.max_uses], [1, 1], "one use each")
	assert_eq([int(w.rarity), int(p.rarity)], [int(ItemData.Rarity.COMMON),
		int(ItemData.Rarity.COMMON)])
	assert_true(w.tags.has("whetstone"), "counts for the Hero swords' evolutions")
	assert_not_null(w.image)
	assert_not_null(p.image)
	assert_eq(Data.get_trinket(&"whetstone").display_name, "Whetstone (Backpack Battles)",
		"the double-name rule")

func test_the_slay_the_spire_skills_are_tagged_skill() -> void:
	for id in [&"shrug_it_off", &"bloodletting", &"prepared", &"stack", &"bulwark"]:
		assert_true(Data.get_card(id).tags.has("skill"), "%s is a skill" % id)
	for id in [&"cleave", &"echo_form", &"after_image"]:
		assert_false(Data.get_card(id).tags.has("skill"), "%s is not" % id)

func test_poes_goal_is_in_the_past() -> void:
	var goal := "Beat a game while having been stinky"
	assert_eq(Data.get_character2(&"poe_ratcho").level_up_condition, goal)
	assert_eq(Data.get_weapon(&"garlic").goal, goal)
	assert_eq(Data.get_weapon(&"soul_eater").goal, goal)

# --- what they do -------------------------------------------------------------------

func test_whetstone_upgrades_two_different_attacks_and_is_gone() -> void:
	var cleave: Dictionary = Fixtures.card(self, &"cleave", 0)
	var sword: Dictionary = _weapon(&"wooden_sword", 1)
	var shrug: Dictionary = Fixtures.card(self, &"shrug_it_off", 2)
	var w: ItemData = Fixtures.give(self, &"whetstone")
	assert_true(GameState.use_item(w), "it fires")
	assert_eq(LootUpgrade.run_bonus(cleave), 1, "the attack card")
	assert_eq(LootUpgrade.run_bonus(sword), 1, "the weapon: attacks include weapons")
	assert_eq(LootUpgrade.run_bonus(shrug), 0, "not the skill")
	assert_false(GameState.inventory.has(w), "one use, then gone")

func test_war_paint_upgrades_skills_only_and_never_the_same_twice() -> void:
	var shrug: Dictionary = Fixtures.card(self, &"shrug_it_off", 0)
	var cleave: Dictionary = Fixtures.card(self, &"cleave", 1)
	var p: ItemData = Fixtures.give(self, &"war_paint")
	assert_true(GameState.use_item(p))
	assert_eq(LootUpgrade.run_bonus(shrug), 1, "the one skill, once — not twice")
	assert_eq(LootUpgrade.run_bonus(cleave), 0)

func test_the_slay_the_spire_whetstone_counts_for_the_hero_sword() -> void:
	var sword: Dictionary = _weapon(&"wooden_sword", 0)
	Fixtures.give(self, &"whetstone")
	var ready: Array = WeaponSystem.evolutions_ready(sword).filter(
		func(r): return (r["evo"] as EvolutionData).result == &"hero_sword")
	assert_eq(ready.size(), 1, "a whetstone relic is a whetstone")

# --- the targets --------------------------------------------------------------------

func test_a_relics_targets_are_what_it_would_upgrade() -> void:
	var cleave: Dictionary = Fixtures.card(self, &"cleave", 0)
	var shrug: Dictionary = Fixtures.card(self, &"shrug_it_off", 1)
	var w: Dictionary = UseTargets.for_item(Data.get_item2(&"whetstone"))
	assert_true(w["applies"])
	assert_true(_has(w["targets"], cleave) and not _has(w["targets"], shrug))
	var p: Dictionary = UseTargets.for_item(Data.get_item2(&"war_paint"))
	assert_true(_has(p["targets"], shrug) and not _has(p["targets"], cleave))
	assert_false(UseTargets.for_item(Data.get_item2(&"iv_bag"))["applies"],
		"a relic that acts on nothing in the pack says nothing")

func test_nothing_to_act_on_is_a_red_x_and_something_lights_the_pack() -> void:
	var grid := LootGrid.new()
	add_child_autofree(grid)
	grid.rebuild()
	var button := Button.new()
	add_child_autofree(button)
	UseTargets.show(button, UseTargets.for_item(Data.get_item2(&"whetstone")), grid)
	var x := button.get_node_or_null(^"NoTarget") as Label
	assert_not_null(x, "an empty pack: the red ✕")
	if x != null:
		assert_eq(x.text, UseTargets.NO_TARGET)
	UseTargets.hide(button, grid)
	await wait_frames(1)
	assert_null(button.get_node_or_null(^"NoTarget"), "gone when the mouse leaves")
	Fixtures.card(self, &"cleave", 0)
	grid.rebuild()
	UseTargets.show(button, UseTargets.for_item(Data.get_item2(&"whetstone")), grid)
	assert_null(button.get_node_or_null(^"NoTarget"))
	assert_eq(grid.find_children("TargetGlow", "", true, false).size(), 1, "the attack lit")

func test_a_scroll_lights_its_targets_only_once_it_is_known() -> void:
	var sword: Dictionary = _weapon(&"wooden_sword", 0)
	assert_true(GameState.take_loot_entry_at({"type": "scroll",
		"id": &"scroll_of_enchant_weapon"}, 1))
	var scroll_i: int = GameState.loot_index_at_slot(1)
	LootSystem.unidentify(&"scroll_of_enchant_weapon")
	assert_false(UseTargets.for_index(scroll_i)["applies"], "unknown: it gives nothing away")
	LootSystem.identify(GameState.loot_items[scroll_i])
	var known: Dictionary = UseTargets.for_index(scroll_i)
	assert_true(known["applies"])
	assert_true(_has(known["targets"], sword), "Enchant Weapon lights the weapon")

func test_cards_light_what_they_would_charge_or_destroy() -> void:
	var prepared: Dictionary = Fixtures.card(self, &"prepared", 0)
	var other: Dictionary = Fixtures.card(self, &"cleave", 1)
	var prep: Dictionary = UseTargets.for_index(Fixtures.index_of(prepared))
	assert_true(_has(prep["targets"], other), "Prepared could destroy the other piece")
	assert_false(_has(prep["targets"], prepared), "never itself")
	var blood: Dictionary = Fixtures.card(self, &"bloodletting", 2)
	assert_true(UseTargets.for_index(Fixtures.index_of(blood))["targets"].is_empty(),
		"nothing with room for a charge: the ✕")
	var sword: Dictionary = _weapon(&"wooden_sword", 3)
	assert_true(_has(UseTargets.for_index(Fixtures.index_of(blood))["targets"], sword))

func test_fiend_fire_lights_its_own_row() -> void:
	var fire: Dictionary = Fixtures.card(self, &"fiend_fire", 0)
	var beside: Dictionary = Fixtures.card(self, &"cleave", 1)
	var below: Dictionary = Fixtures.card(self, &"shrug_it_off", 3)
	var t: Array = UseTargets.for_index(Fixtures.index_of(fire))["targets"]
	assert_true(_has(t, beside), "the piece in its row")
	assert_false(_has(t, below), "not the row below")
	assert_false(_has(t, fire))

func test_evolve_lights_what_it_would_use() -> void:
	var sword: Dictionary = _weapon(&"wooden_sword", 0)
	var stone: Dictionary = Fixtures.trinket(self, &"whetstone", 1)
	var t: Array = UseTargets.for_evolve(sword)["targets"]
	assert_true(_has(t, stone), "the whetstone it would use")

# THE ✕ NEVER STOPS THE PRESS (the owner, 29 Nov 2026: "make sure the player can
# still use the item if there's an X"). It is a warning, not a lock: the button
# stays enabled and the mark takes no mouse, so a click lands on the button. (A
# pushed click does not reach a button under headless GUT at all, ✕ or not, so the
# click itself was checked on screen, under Xvfb.)
func test_the_red_x_leaves_the_button_pressable() -> void:
	var button := Button.new()
	button.text = "Use"
	add_child_autofree(button)
	var presses: Array = [0]
	button.pressed.connect(func(): presses[0] += 1)
	UseTargets.show(button, {"applies": true, "targets": []}, null)
	var x := button.get_node_or_null(^"NoTarget") as Control
	assert_not_null(x, "the ✕ is up")
	assert_eq(x.mouse_filter, Control.MOUSE_FILTER_IGNORE, "it takes no mouse")
	assert_false(button.disabled, "the button stays live")
	assert_eq(button.mouse_filter, Control.MOUSE_FILTER_STOP, "and still catches the click")
	button.pressed.emit()
	assert_eq(presses[0], 1)

func test_a_relic_with_nothing_to_upgrade_can_still_be_used() -> void:
	var w: ItemData = Fixtures.give(self, &"whetstone")
	assert_true(UseTargets.for_item(w)["targets"].is_empty(), "the ✕ case")
	assert_true(GameState.can_fire_item(w), "and it can still fire")
	assert_true(GameState.use_item(w), "using it works — it just upgrades nothing")
	assert_false(GameState.inventory.has(w), "its use is spent")
