extends GutTest

# THE NUMBERS IN A PIECE'S TEXT ARE THE ONES IT LANDS (LiveNumbers): upgrades,
# downgrades, Strength and Dexterity on you, green above the sheet's number and red
# below it. And the rule that makes a `for each` number exact: Strength and
# Dexterity grow each UNIT, not the total.

const Fixtures := preload("res://test/helpers/fixtures.gd")

var GREEN: String = UITheme.SUCCESS.to_html(false)
var RED: String = UITheme.DANGER.to_html(false)

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func _card(id: StringName) -> Dictionary:
	var c: CardData = Data.get_card(id)
	assert_not_null(c, "card '%s' is in the catalog" % id)
	return {"type": "card", "id": id, "rarity": c.rarity if c != null else "Common"}

# --- the rewrite itself ------------------------------------------------------

func test_nothing_moved_is_the_sheets_text_untouched() -> void:
	var said: String = Data.get_card(&"iron_wave").description
	assert_eq(LootSystem.description(_card(&"iron_wave"), true, true), said,
		"no markup on a piece nothing has moved — rich or not")
	assert_eq(LootSystem.description(_card(&"iron_wave")), said)

func test_strength_and_dexterity_show_in_a_cards_own_sentence() -> void:
	GameState.apply_status(&"strength", 1)
	GameState.apply_status(&"dexterity", 2)
	assert_eq(LootSystem.description(_card(&"iron_wave")),
		"Gain +3 Temporary Shield and Apply Stun 2 to an Enemy", "the plain text is exact")
	var rich: String = LootSystem.description(_card(&"iron_wave"), true, true)
	assert_string_contains(rich, "[color=#%s]+3[/color]" % GREEN, "a Shield above the sheet's")
	assert_string_contains(rich, "[color=#%s]2[/color]" % GREEN, "a Stun above the sheet's")

func test_both_stun_wordings_are_read() -> void:
	GameState.apply_status(&"strength", 2)
	assert_eq(LootSystem.description(_card(&"reaper")).split("\n")[0],
		"Apply 3 Stun to all enemies. Gain +1 Health for each enemy hit", "\"Apply N Stun\"")
	assert_eq(LootSystem.description(_card(&"bullseye")),
		"Apply Stun 3 and 1 Marked to an enemy", "\"Apply Stun N\" — and Marked is not Stun")

func test_an_upgrade_is_green_and_a_downgrade_is_red() -> void:
	var up: Dictionary = _card(&"shrug_it_off")
	LootUpgrade.upgrade(up, 1)
	assert_string_contains(LootSystem.description(up, true, true),
		"[color=#%s]+2[/color] Temporary Shield" % GREEN)
	var down: Dictionary = _card(&"cleave")
	down["roll"] = -1
	down["roll_known"] = true
	assert_string_contains(LootSystem.description(down, true, true),
		"Apply Stun [color=#%s]0[/color]" % RED, "a known downgrade, floored at 0")

func test_a_hidden_roll_does_not_show() -> void:
	# A description that moved by it would be the identification for free.
	var card: Dictionary = _card(&"cleave")
	card["roll"] = 2
	assert_eq(LootSystem.description(card).split("\n")[0], "Apply Stun 1 to every enemy in a row")

func test_strength_does_not_raise_a_downgrade_from_nothing() -> void:
	# Stun 0 is a stun that does not happen, so Strength has nothing to add to.
	GameState.apply_status(&"strength", 2)
	var card: Dictionary = _card(&"cleave")
	card["roll"] = -1
	card["roll_known"] = true
	assert_string_contains(LootSystem.description(card), "Apply Stun 0")

func test_an_aura_on_a_weapon_is_not_a_stun_dealt() -> void:
	GameState.apply_status(&"strength", 2)
	var whet: TrinketData = Data.get_trinket(&"whetstone")
	var entry := {"type": "trinket", "id": &"whetstone"}
	assert_eq(LootSystem.description(entry), whet.description,
		"\"Weapons above and below Gain +1 Stun\" grows a weapon, not your stun")

func test_a_relics_shield_shows_dexterity() -> void:
	GameState.apply_status(&"dexterity", 2)
	var anchor: ItemData = Data.get_item2(&"anchor")
	assert_eq(LootSystem.item_text(anchor), "Start of game: Gain +3 Temporary Shield")
	assert_string_contains(LootSystem.item_text(anchor, true), "[color=#%s]+3[/color]" % GREEN)

func test_a_weapons_swing_shows_strength() -> void:
	GameState.apply_status(&"strength", 1)
	var sword: Dictionary = WeaponSystem.new_entry(Data.get_weapon(&"wooden_sword"), false)
	var base: int = WeaponSystem.def(sword).stun
	assert_string_contains(LootSystem.description(sword),
		"Swing: %d Stun" % (base + 1))
	assert_string_contains(LootSystem.description(sword, true, true),
		"[color=#%s]%d[/color] Stun" % [GREEN, base + 1])

func test_the_hover_card_draws_a_coloured_line_as_rich_text() -> void:
	GameState.apply_status(&"strength", 1)
	var card: Control = HoverCard.build(LootSystem.hover_card(_card(&"cleave")))
	add_child_autofree(card)
	assert_gt(card.find_children("*", "RichTextLabel", true, false).size(), 0)
	var plain: Control = HoverCard.build({"title": "x", "lines": ["Apply Stun 1"]})
	add_child_autofree(plain)
	assert_eq(plain.find_children("*", "RichTextLabel", true, false).size(), 0,
		"a line with nothing moved stays a Label")

func test_prose_brackets_are_not_read_as_markup() -> void:
	var out: String = LiveNumbers.rewrite("[x] Apply Stun 1",
		func(b: int) -> int: return b + 1, func(b: int) -> int: return b, true)
	assert_string_contains(out, "[lb]x]")

# --- a `for each` number is exact: Strength and Dexterity grow each unit ------

func test_dexterity_grows_each_unit_of_a_for_each_shield() -> void:
	GameState.apply_status(&"dexterity", 2)
	GameState.shields = 0
	GameState.bombs = 3
	EffectSystem.apply({"type": "gain_stat", "stat": "shields", "value": 1,
		"per": 1, "of": "bombs"}, {})
	assert_eq(GameState.shields, 9, "(1 + 2) for each of 3")

func test_strength_grows_each_unit_of_a_for_each_stun() -> void:
	GameState.apply_status(&"strength", 2)
	GameState.cards_used_this_game = 2
	var inst: int = Fixtures.body(Vector2i(2, 1))
	var out: Dictionary = CardSystem.play_card(_card(&"finisher"),
		{"rng": Fixtures.rng(), "target": Vector2i(2, 1)})
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), 6,
		"(1 + 2) for each of 2 — what \"Apply Stun 3 ... for each\" says")
	assert_string_contains(LootSystem.description(_card(&"finisher")), "Apply Stun 3",
		"and the text says so")
	assert_false((out.get("logs", []) as Array).is_empty())

func test_a_for_each_with_none_gives_nothing() -> void:
	GameState.apply_status(&"dexterity", 2)
	GameState.shields = 0
	GameState.bombs = 0
	EffectSystem.apply({"type": "gain_stat", "stat": "shields", "value": 1,
		"per": 1, "of": "bombs"}, {})
	assert_eq(GameState.shields, 0, "no Dexterity on a gain that never happened")

# A plain Label that must trim with "…" gets the text with the colour taken out
# and the live number kept (the shop's two-line loot tile, 10 Dec 2026).
func test_plain_takes_the_colour_out_and_keeps_the_number() -> void:
	var rich: String = "Gain %s Temporary Shield [lb]and more]" % LiveNumbers.colored("+2", true)
	assert_true(LiveNumbers.is_rich(rich))
	assert_eq(LiveNumbers.plain(rich), "Gain +2 Temporary Shield [and more]")
	assert_eq(LiveNumbers.plain("Gain +1 Temporary Shield"), "Gain +1 Temporary Shield",
		"text with no markup comes back as it was")

# --- chances: what Luck makes of them (the owner, 21 Dec 2026) -------------------

func _trinket(id: StringName) -> Dictionary:
	return {"type": "trinket", "id": id, "rarity": "Common"}

func test_no_luck_leaves_a_chance_as_the_sheet_says() -> void:
	GameState.luck = 0
	var t: TrinketData = Data.get_trinket(&"charged_penny")
	assert_eq(LootSystem.description(_trinket(&"charged_penny"), true, true), t.description,
		"16% stays 16%, and no markup")

func test_luck_raises_a_good_chance_in_green() -> void:
	GameState.luck = 2
	var now: String = LiveNumbers._pct(Stats.effective_chance(16.0, Stats.Favour.HIGH))
	assert_eq(now, "29.4", "two Luck is one sure reroll: 1 - 0.84^2")
	var rich: String = LootSystem.description(_trinket(&"charged_penny"), true, true)
	assert_string_contains(rich, "[color=#%s]%s[/color]%%" % [GREEN, now])
	assert_string_contains(LootSystem.description(_trinket(&"charged_penny")),
		"When you gain Gold: %s%% chance" % now, "the plain text quotes it too")

func test_bad_luck_lowers_it_in_red() -> void:
	GameState.luck = -2
	var rich: String = LootSystem.description(_trinket(&"charged_penny"), true, true)
	var now: String = LiveNumbers._pct(Stats.effective_chance(16.0, Stats.Favour.HIGH))
	assert_string_contains(rich, "[color=#%s]%s[/color]%%" % [RED, now])

func test_luck_brings_a_bad_chance_down_and_that_is_green() -> void:
	GameState.luck = 2
	var rich: String = LootSystem.item_text(Data.get_item2(&"candy_bag"), true)
	var now: String = LiveNumbers._pct(Stats.effective_chance(10.0, Stats.Favour.LOW))
	assert_true(float(now) < 10.0, "a 10% Boss is less likely with Luck")
	assert_string_contains(rich, "[color=#%s]%s[/color]%%" % [GREEN, now])

func test_a_percent_that_is_not_a_roll_never_moves() -> void:
	GameState.luck = 4
	for id in [&"steam_sale", &"meat_on_the_bone"]:
		var item: ItemData = Data.get_item2(id)
		assert_eq(LootSystem.item_text(item, true), item.description,
			"%s: a discount or a Health line is not Luck's" % id)

func test_the_crowns_and_a_bags_own_rolls_count() -> void:
	assert_eq(LootSystem.chance_favours(Data.get_item2(&"crown")), {50.0: Stats.Favour.HIGH})
	var bag: BagData = null
	for b in Data.all_bags():
		if (b as BagData).charge_bonus_chance > 0.0:
			bag = b
	assert_not_null(bag, "a bag with an extra-Charge roll")
	if bag != null:
		assert_eq(LootSystem.chance_favours(bag), {snappedf(bag.charge_bonus_chance * 100.0, 0.1): Stats.Favour.HIGH})
