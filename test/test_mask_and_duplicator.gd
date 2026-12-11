extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# The three items of the 12 Oct 2026 upload:
#   Ceremonial Dagger — every defeat stuns a random body still standing
#   Ultra Duplicator  — every ITEM obtained arrives with an extra copy
#   Mysterious Mask   — a popup of three characters; the one picked adds their
#                       Level Up beside the hero's, paying THEIR reward (§3.1)

const OVERWORLD := preload("res://scenes/redesign2/Overworld2.tscn")

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameLoop2.lost_run_spawn_ladder = [0.0]

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func _body(id: StringName) -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = id
	e.display_name = String(id)
	e.goal = "Beat it"
	e.health = 1
	e.damage = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	return e

# --- Ceremonial Dagger -----------------------------------------------------

func test_the_dagger_hangs_a_random_stun_on_a_defeat() -> void:
	var dagger: ItemData = Data.get_item2(&"ceremonial_dagger")
	assert_not_null(dagger)
	assert_eq(String(dagger.triggers[0].get("on", "")), "enemy_killed")
	var fx: Dictionary = dagger.triggers[0]["effects"][0]
	assert_eq(String(fx.get("type", "")), "apply_status")
	assert_eq(String(fx.get("status", "")), "stun")
	assert_eq(String(fx.get("target", "")), "random")

func test_a_defeat_stuns_the_body_left_standing() -> void:
	Fixtures.give(self, &"ceremonial_dagger")
	var first: int = GameLoop2.choose_game(_body(&"first"))
	var second: int = GameLoop2.second_body_instance()
	if second <= 0:
		pending("the game stood no second body to stun")
		return
	assert_true(GameLoop2.fulfill(first, true), "the first body is cleared")
	var survivor: Dictionary = GameLoop2.entry_for(second)
	if survivor.is_empty():
		pending("the second body left the board with the first")
		return
	assert_eq(GameLoop2.stun_stacks(survivor), 1, "the one left standing is stunned")

func test_a_defeat_on_an_empty_board_stuns_nothing() -> void:
	Fixtures.give(self, &"ceremonial_dagger")
	TriggerBus.enemy_killed.emit({"enemy": null})
	assert_eq(GameLoop2.stack.size(), 0, "nothing stood up to be stunned")

# --- Ultra Duplicator ------------------------------------------------------

func test_the_duplicator_copies_the_next_item() -> void:
	Fixtures.give(self, &"ultra_duplicator")
	Fixtures.give(self, &"anchor")
	assert_eq(GameState._count_items(&"anchor"), 2, "one obtained, one copy")

func test_the_duplicator_does_not_copy_itself() -> void:
	Fixtures.give(self, &"ultra_duplicator")
	assert_eq(GameState._count_items(&"ultra_duplicator"), 1)

func test_a_copy_pays_its_pickup_again() -> void:
	Fixtures.give(self, &"ultra_duplicator")
	var before: int = GameState.max_hp
	Fixtures.give(self, &"lunch")
	assert_eq(GameState.max_hp, before + 4, "two Lunches, +2 Max Health each")

func test_two_duplicators_make_two_copies_and_no_more() -> void:
	Fixtures.give(self, &"ultra_duplicator")
	Fixtures.give(self, &"ultra_duplicator")  # the second is itself copied by the first
	var held: int = GameState._count_items(&"ultra_duplicator")
	Fixtures.give(self, &"anchor")
	assert_eq(GameState._count_items(&"anchor"), 1 + held,
		"one copy per Duplicator held; the copies do not copy each other")

# THE COPIES ARE MINTED IN ONE PASS (GameState._add_copies). Each used to go
# through add_item on its own — the whole pack's bonuses added up twice per copy,
# a toast, an overlay note and an achievement check per copy — which froze a run
# holding 255 Duplicators. The result is what it was; the work is once.
func test_every_copy_pays_its_pickup() -> void:
	Fixtures.give(self, &"ultra_duplicator")
	Fixtures.give(self, &"ultra_duplicator")
	var held: int = GameState._count_items(&"ultra_duplicator")
	var before: int = GameState.max_hp
	Fixtures.give(self, &"lunch")
	assert_eq(GameState._count_items(&"lunch"), 1 + held)
	assert_eq(GameState.max_hp, before + 2 * (1 + held), "+2 Max Health from every Lunch")

func test_the_copies_arrive_as_one_change_to_the_pack() -> void:
	Fixtures.give(self, &"ultra_duplicator")
	Fixtures.give(self, &"ultra_duplicator")
	var held: int = GameState._count_items(&"ultra_duplicator")
	assert_gt(held, 1, "more than one Duplicator, so more than one copy")
	watch_signals(GameState)
	watch_signals(TriggerBus)
	Fixtures.give(self, &"anchor")
	assert_signal_emit_count(GameState, "inventory_changed", 2,
		"once for the item, once for all its copies")
	assert_signal_emit_count(TriggerBus, "item_acquired", 2)
	var ctx: Dictionary = get_signal_parameters(TriggerBus, "item_acquired")[0]
	assert_eq(int(ctx.get("copies", 0)), held, "the second carries how many copies")

func test_the_copies_are_said_once() -> void:
	Fixtures.give(self, &"ultra_duplicator")
	Fixtures.give(self, &"ultra_duplicator")
	Notifications.clear()
	Fixtures.give(self, &"anchor")
	var acquired: int = 0
	var duplicated: int = 0
	for n in Notifications.history:
		var t: String = String(n.get("text", ""))
		if t.begins_with("Acquired"):
			acquired += 1
		if t.begins_with("Ultra Duplicator"):
			duplicated += 1
	assert_eq(acquired, 1, "the item is announced, its copies are not one by one")
	assert_eq(duplicated, 1, "one line for all the copies")

# THE COPIES' LOOT IS OFFERED IN ONE GO (the test bot, 9 Dec 2026): a Cauldron
# taken off the haul screen with 63 Duplicators held offered its potions 64 times,
# the table redrew itself whole for each, and the drawn game crashed. The item's
# own offer is one, all its copies' together are the other, and every potion is
# still there.
func test_the_copies_loot_is_offered_in_one_go() -> void:
	Fixtures.give(self, &"ultra_duplicator")
	Fixtures.give(self, &"ultra_duplicator")
	var held: int = GameState._count_items(&"ultra_duplicator")
	assert_gt(held, 1, "more than one Duplicator, so more than one copy")
	var offers: Array = []
	var listen := func(entries: Array) -> void:
		offers.append(entries.size())
	GameState.loot_offered.connect(listen)
	Fixtures.give(self, &"cauldron")
	GameState.loot_offered.disconnect(listen)
	assert_eq(offers.size(), 2, "one offer for the Cauldron, one for all its copies")
	var total: int = 0
	for n in offers:
		total += int(n)
	assert_eq(total, 5 * (1 + held), "5 potions from every Cauldron, none lost")
	assert_true(GameState._offers_held.is_empty(), "nothing left waiting")

# The pack's standing answers are kept until the pack changes
# (GameState._pack_memo): a Salt Shaker held adds to every copy's Max Health, and
# a Shaker taken afterwards counts from its first gain.
func test_a_salt_shaker_adds_to_every_copy() -> void:
	Fixtures.give(self, &"salt_shaker")
	Fixtures.give(self, &"ultra_duplicator")
	Fixtures.give(self, &"ultra_duplicator")
	var held: int = GameState._count_items(&"ultra_duplicator")
	var shakers: int = GameState._count_items(&"salt_shaker")
	var before: int = GameState.max_hp
	Fixtures.give(self, &"lunch")
	assert_eq(GameState.max_hp, before + (2 + shakers) * (1 + held),
		"+2 and the Shakers' +%d from every Lunch" % shakers)
	var gain: int = GameState.max_hp_gain(2)
	Fixtures.give(self, &"salt_shaker")
	assert_gt(GameState.max_hp_gain(2), gain, "a Shaker taken afterwards counts at once")

func test_a_piece_added_straight_onto_the_pack_is_seen() -> void:
	var gain: int = GameState.max_hp_gain(2)
	GameState.inventory.append(Data.get_item2(&"salt_shaker").duplicate(true))
	assert_eq(GameState.max_hp_gain(2), gain + 1, "a new piece in the pack is seen")

# A piece SWAPPED for another leaves the pack the same size, and the memo still
# sees it: the key is the pack's hash, not its length.
func test_a_piece_swapped_for_another_is_seen_at_once() -> void:
	Fixtures.give(self, &"anchor")
	var gain: int = GameState.stat_gain_bonus_for("max_hp")
	var at: int = GameState.inventory.size() - 1
	GameState.inventory[at] = Data.get_item2(&"salt_shaker").duplicate(true)
	assert_eq(GameState.stat_gain_bonus_for("max_hp"), gain + 1, "the Shaker in the Anchor's slot")

# AN OBJECT HASHES BY ITS ADDRESS. A piece that is taken out and freed, then
# replaced by a new one in the same slot, comes back at the same address nearly
# every time, and the pack hashes exactly as it did. The memo holds the pack it
# answered from, so the old piece cannot be freed while its answers stand. Each
# piece here is a fresh copy nothing else holds, which is what lets it be freed.
func test_a_piece_replaced_where_a_freed_one_stood_is_seen() -> void:
	for i in 20:
		GameState.inventory.append(Data.get_item2(&"anchor").duplicate(true))
		var gain: int = GameState.stat_gain_bonus_for("max_hp")
		GameState.inventory.remove_at(GameState.inventory.size() - 1)
		GameState.inventory.append(Data.get_item2(&"salt_shaker").duplicate(true))
		assert_eq(GameState.stat_gain_bonus_for("max_hp"), gain + 1,
			"round %d: the Shaker that took the Anchor's place" % i)
		GameState.inventory.remove_at(GameState.inventory.size() - 1)

func test_the_copies_raise_no_error() -> void:
	Fixtures.give(self, &"salt_shaker")
	Fixtures.give(self, &"ultra_duplicator")
	Fixtures.give(self, &"lunch")
	assert_push_error_count(0)

func test_without_the_duplicator_one_is_one() -> void:
	Fixtures.give(self, &"anchor")
	assert_eq(GameState._count_items(&"anchor"), 1)

# --- Mysterious Mask -------------------------------------------------------

func test_the_mask_banks_a_choice() -> void:
	Fixtures.give(self, &"mysterious_mask")
	assert_eq(GameState.pending_masks, 1)

func test_the_offer_is_three_characters_who_are_not_the_hero() -> void:
	GameState.character_id = &"rodney"
	var offer: Array = GameState.mask_offer()
	assert_eq(offer.size(), 3)
	var ids: Array = offer.map(func(c): return c.id)
	assert_does_not_have(ids, &"rodney", "never the hero")
	for ch in offer:
		assert_ne(ch.level_up_condition, "", "%s has a condition to give" % ch.id)
	var seen: Dictionary = {}
	for id in ids:
		seen[id] = true
	assert_eq(seen.size(), ids.size(), "three different characters")

func test_wearing_a_mask_adds_that_condition() -> void:
	GameState.character_id = &"rodney"
	GameState.grant_mask()
	GameState.wear_mask(&"zoe")
	assert_eq(GameState.pending_masks, 0, "the choice is spent")
	assert_eq(GameState.masked_characters, [&"zoe"] as Array[StringName])
	assert_does_not_have(GameState.mask_offer(20).map(func(c): return c.id), &"zoe",
		"a character worn is not offered again")

func test_a_masked_level_pays_the_masked_characters_reward() -> void:
	GameState.character_id = &"rodney"
	# The Manager's level pays +1 Gold; Rodney's would pay Max Health and loot.
	var manager: CharacterData = Data.get_character2(&"manager")
	var gold: int = GameState.gold
	var max_hp: int = GameState.max_hp
	var stats: Array = GameState.grant_level_up(null, manager)
	assert_gt(GameState.gold, gold, "the Manager's +1 Gold, not Rodney's payout")
	assert_eq(GameState.max_hp, max_hp, "and not Rodney's Max Health")
	assert_gt(stats.size(), 0)

func test_masks_go_with_the_run() -> void:
	GameState.grant_mask()
	GameState.wear_mask(&"zoe")
	GameState.reset_run()
	assert_eq(GameState.masked_characters.size(), 0)
	assert_eq(GameState.pending_masks, 0)

func test_the_popup_shows_the_three_and_a_pick_wears_one() -> void:
	GameState.character_id = &"rodney"
	GameState.grant_mask()
	var offer: Array = GameState.mask_offer()
	var modal := MaskChoiceModal.open(self, offer)
	await get_tree().process_frame
	# Three cards, each with the character's face and condition on it.
	for ch in offer:
		assert_not_null(_find_label(modal, ch.level_up_condition),
			"%s's Level Up is written under them" % ch.display_name)
	assert_eq(_texture_count(modal), offer.size(), "one portrait per character")
	modal.pick(offer[1].id)
	assert_eq(GameState.masked_characters, [offer[1].id] as Array[StringName])

func _find_label(root: Node, text: String) -> Label:
	if root is Label and (root as Label).text == text:
		return root
	for c in root.get_children():
		var hit: Label = _find_label(c, text)
		if hit != null:
			return hit
	return null

func _texture_count(root: Node) -> int:
	var n: int = 1 if root is TextureRect else 0
	for c in root.get_children():
		n += _texture_count(c)
	return n

# Driven through the real overworld: a mask taken while a game is on asks AT
# ONCE (the owner, 11 Nov 2026 — it used to wait for the haul to be done), and
# the masked row on the next report pays the masked character.
func test_the_overworld_opens_the_mask_and_the_report_pays_it() -> void:
	var ui = OVERWORLD.instantiate()
	add_child_autofree(ui)
	ui.choose_start(0)
	await get_tree().process_frame
	Fixtures.give(self, &"mysterious_mask")
	await get_tree().process_frame
	await get_tree().process_frame
	var modal: MaskChoiceModal = _find_modal(get_tree().root)
	assert_not_null(modal, "the mask asks the moment it is used, game in play or not")
	if modal == null:
		return
	var pick: CharacterData = modal.offer()[0]
	modal.pick(pick.id)
	await get_tree().process_frame
	assert_has(GameState.masked_characters, pick.id)
	assert_eq(GameState.pending_masks, 0)
	ui.pick(0)
	if ui._chosen.is_empty():
		pending("nothing was chosen — the offering did not reach this case")
		return
	var check: CheckBox = ui._checklist.mask_levelup_checks.get(pick.id)
	assert_not_null(check, "the report carries a row for the masked character")
	if check == null:
		return
	check.button_pressed = true
	var panel = ui.get_node_or_null("Confirm")
	if panel != null:
		var ok = panel.find_child("OkBtn", true, false)
		if ok != null:
			ok.pressed.emit()
	var level: int = GameState.player_level
	ui.report(false, [])
	assert_eq(GameState.player_level, level + 1, "the masked condition paid a level")
	var masked: Array = ui._post_snapshot.get("mask_level_ups", [])
	assert_eq(masked.size(), 1, "and the haul screen says so")

func _find_modal(root: Node) -> MaskChoiceModal:
	if root is MaskChoiceModal:
		return root
	for c in root.get_children():
		var hit: MaskChoiceModal = _find_modal(c)
		if hit != null:
			return hit
	return null
