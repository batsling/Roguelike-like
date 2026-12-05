extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")
const Page := preload("res://test/helpers/run_page.gd")
const OWNED_PICK := "res://scripts/redesign2/OwnedPick.gd"
const USE_MODAL := "res://scripts/redesign2/LootUseModal.gd"

# CHOOSING HOW MANY OF ONE THING (the owner, 5 Dec 2026: "if the player is
# prompted to select multiple items at a time, I'd like the player to have a
# number selector of how many of a certain item they can select"). A CountStepper
# ("-  2  +") on whatever stands for several identical copies:
#   * a stack of relics on the strip, during a pick (OwnedPick.set_count);
#   * a row of a list picker: Remove Curse, an evolution's "Choose 2 to use", the
#     destroy grid a use draws when the pack cannot host the pick (LootUseModal's
#     `_tally`).
# What counts as identical is PackStrip.identical_key. The pack itself keeps one
# click per piece: there, two copies differ by where they sit.

var _picks: Array = []

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	Notifications.clear()

func after_each() -> void:
	for p in _picks:
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			p.free()
	_picks.clear()
	SaveSystem.cancel_pending_resume()
	GameState.reset_run()
	GameLoop2.reset()

# --- what counts as the same thing -----------------------------------------

func test_identical_curses_share_a_key_wherever_they_sit() -> void:
	GameState.take_loot_entry_at(GameState.curse_entry(&"injury"), 0)
	GameState.take_loot_entry_at(GameState.curse_entry(&"injury"), 4)
	var a: Dictionary = Fixtures.at(0)
	var b: Dictionary = Fixtures.at(4)
	assert_ne(PackStrip.identical_key(a), "")
	assert_eq(PackStrip.identical_key(a), PackStrip.identical_key(b),
		"the same card in another slot is the same answer")
	GameState.take_loot_entry_at(GameState.curse_entry(&"poor_sleep"), 2)
	assert_ne(PackStrip.identical_key(Fixtures.at(2)), PackStrip.identical_key(a))

func test_an_upgrade_or_a_weapon_is_never_the_same_as_another() -> void:
	var plain: Dictionary = {"type": "card", "id": &"cleave", "rarity": "Common"}
	var better: Dictionary = plain.duplicate()
	better["stun_bonus"] = 1
	assert_ne(PackStrip.identical_key(plain), PackStrip.identical_key(better),
		"Cleave +1 is not Cleave")
	var sword: Dictionary = WeaponSystem.new_entry(Data.get_weapon(&"wooden_sword"), false)
	assert_eq(PackStrip.identical_key(sword), "",
		"each weapon carries its own uid, charges and roll")
	assert_eq(PackStrip.identical_key(7), "", "an enemy on the board is its own row")

func test_a_relic_is_the_same_as_another_by_the_strips_own_rule() -> void:
	var a: ItemData = Fixtures.give(self, &"hollow_heart")
	var b: ItemData = Fixtures.give(self, &"hollow_heart")
	assert_eq(PackStrip.identical_key(a), PackStrip.identical_key(b))
	assert_eq(PackStrip.identical_key({"kind": "item", "item": a}), PackStrip.identical_key(a),
		"an evolution's candidate is what it wraps")
	var d6: ItemData = Fixtures.give(self, &"d6")
	assert_eq(PackStrip.identical_key(d6), "", "a charge bar is a copy's own")
	assert_eq(PackStrip.group_identical([a, d6, b]).map(func(g): return g.size()), [2, 1],
		"grouped in the order the first copy came")

# --- the pick counts a stack --------------------------------------------------

func _pick(cands: Array, need: int, exact: bool = true) -> Node:
	var p: Node = load(OWNED_PICK).new()
	add_child(p)
	p.setup({"candidates": cands, "count": need, "exact": exact})
	_picks.append(p)
	return p

func _hearts(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(Fixtures.give(self, &"hollow_heart"))
	return out

func test_a_stack_is_chosen_by_count_and_the_count_that_meets_the_need_answers() -> void:
	var hearts: Array = _hearts(4)
	var anchor: ItemData = Fixtures.give(self, &"anchor")
	var p: Node = _pick(hearts + [anchor], 3)
	var answer: Array = []
	p.on_done = func(chosen: Array): answer.append_array(chosen)
	p.set_count(hearts, 2)
	assert_eq(p.count_in(hearts), 2)
	assert_false(p.is_finished(), "two of three: still asking")
	assert_eq(p.room_in(hearts), 3, "the stack could still take the third")
	p.choose(anchor)
	assert_true(p.is_finished())
	assert_eq(answer.size(), 3)
	assert_true(is_same(answer[0], hearts[0]) and is_same(answer[1], hearts[1]),
		"the first copies, the things themselves — what the opener always heard")
	assert_true(is_same(answer[2], anchor))

func test_the_room_on_a_stack_is_what_the_rest_of_the_pick_leaves() -> void:
	var hearts: Array = _hearts(4)
	var anchor: ItemData = Fixtures.give(self, &"anchor")
	var p: Node = _pick(hearts + [anchor], 2)
	assert_eq(p.room_in(hearts), 2, "never more than the pick wants")
	p.choose(anchor)
	assert_eq(p.room_in(hearts), 1)
	p.set_count(hearts, 5)
	assert_true(p.is_finished(), "asked for five, given the one that fit — and that met it")
	assert_eq(p.selected.size(), 2)

func test_fewer_puts_back_the_last_copies_chosen() -> void:
	var hearts: Array = _hearts(4)
	var p: Node = _pick(hearts, 4, false)
	p.set_count(hearts, 3)
	p.set_count(hearts, 1)
	assert_eq(p.selected.size(), 1)
	assert_true(is_same(p.selected[0], hearts[0]))

func test_a_click_on_a_stack_adds_one_until_it_is_full_then_puts_them_back() -> void:
	var hearts: Array = _hearts(2)
	var anchor: ItemData = Fixtures.give(self, &"anchor")
	var p: Node = _pick(hearts + [anchor], 3)
	p.click_group(hearts)
	p.click_group(hearts)
	assert_eq(p.count_in(hearts), 2)
	p.click_group(hearts)
	assert_eq(p.count_in(hearts), 0, "both taken and none left: the click clears it")
	p.click_group([anchor])
	assert_eq(p.count_in([anchor]), 1, "a relic of one is still a toggle")
	p.click_group([anchor])
	assert_eq(p.count_in([anchor]), 0)

func test_only_the_copies_that_are_candidates_count() -> void:
	var hearts: Array = _hearts(4)
	var p: Node = _pick([hearts[0], hearts[1]], 2, false)
	assert_eq(p.room_in(hearts), 2, "two of the four were offered")
	assert_eq(p.group_candidates(hearts).size(), 2)

# --- on the strip ---------------------------------------------------------------

func _strip_page() -> Node:
	var ui: Node = Page.build(self)
	ui.choose_start(0)
	await wait_frames(6)
	GameState.inventory.clear()
	return ui

func _strip_nodes(ui: Node, node_name: String) -> Array:
	return ui._items_box.find_children(node_name, "", true, false)

func test_a_pick_for_several_keeps_a_stack_one_tile_with_a_count_on_it() -> void:
	var ui: Node = await _strip_page()
	var hearts: Array = _hearts(4)
	var anchor: ItemData = Fixtures.give(self, &"anchor")
	var answer: Array = []
	assert_true(ui.begin_owned_pick({"candidates": hearts + [anchor], "count": 3, "exact": true},
		func(chosen: Array): answer.append_array(chosen)), "the strip can host it")
	ui._refresh_items()
	await wait_frames(3)
	assert_eq(_strip_nodes(ui, "CountBadge").size(), 1,
		"the four hearts are one tile, as they are outside a pick")
	var steppers: Array = _strip_nodes(ui, "PickCount")
	assert_eq(steppers.size(), 1, "the stack has a count; the lone anchor does not")
	if steppers.is_empty():
		return
	for i in range(2):
		var more: Button = _strip_nodes(ui, "PickCount")[0].get_node("More")
		more.pressed.emit()
		await wait_frames(3)
	assert_eq(ui.owned_pick().count_in(hearts), 2, "two presses of + chose two")
	assert_eq(answer.size(), 0, "two of three: still asking")
	(_strip_nodes(ui, "PickCount")[0].get_node("More") as Button).pressed.emit()
	await wait_frames(3)
	assert_null(ui.owned_pick(), "the + that met the count answered it")
	assert_eq(answer.size(), 3)
	assert_true(answer.all(func(h): return hearts.any(func(x): return is_same(x, h))),
		"three different hearts")

func test_a_pick_for_one_takes_any_copy_from_the_one_tile() -> void:
	var ui: Node = await _strip_page()
	var hearts: Array = _hearts(3)
	var answer: Array = []
	assert_true(ui.begin_owned_pick({"candidates": hearts, "count": 1, "exact": true},
		func(chosen: Array): answer.append_array(chosen)))
	ui._refresh_items()
	await wait_frames(3)
	var badges: Array = _strip_nodes(ui, "CountBadge")
	assert_eq(badges.size(), 1, "one tile, not one per copy")
	assert_eq(_strip_nodes(ui, "PickCount").size(), 0, "nothing to count when one is wanted")
	if badges.is_empty():
		return
	var tile: Control = (badges[0] as Control).get_parent().get_parent()
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	tile.gui_input.emit(ev)
	await wait_frames(3)
	assert_null(ui.owned_pick(), "one click answered it")
	assert_eq(answer.size(), 1)
	assert_true(is_same(answer[0], hearts[0]))

# --- in the use screen's lists --------------------------------------------------

func _use_modal_asking(req: Dictionary) -> Node:
	var host := Control.new()
	add_child_autofree(host)
	var modal: Node = load(USE_MODAL).new()
	modal._mount(host)
	modal._requests = [req]
	modal._process_next_request()
	await wait_frames(2)
	return modal

func _button(root: Node, text: String) -> Button:
	for b in root.find_children("*", "Button", true, false):
		if (b as Button).text == text:
			return b
	return null

func _count_of(id: StringName) -> int:
	return GameState.loot_items.filter(func(e): return StringName(e.get("id", "")) == id).size()

func test_identical_curses_are_one_row_with_how_many_to_lift() -> void:
	for slot in [0, 1, 2]:
		GameState.take_loot_entry_at(GameState.curse_entry(&"injury"), slot)
	GameState.take_loot_entry_at(GameState.curse_entry(&"poor_sleep"), 4)
	assert_eq(ScrollSystem.removable_curses().size(), 4, "all four can be lifted")
	var modal: Node = await _use_modal_asking({"kind": "remove_curse", "count": 2})
	var counts: Array = modal.find_children("Count", "CountStepper", true, false)
	assert_eq(counts.size(), 1, "the three Injuries share a row; Poor Sleep is alone")
	if counts.is_empty():
		return
	var stepper: CountStepper = counts[0]
	assert_eq(stepper.hi, 2, "no more than the scroll lifts")
	(stepper.get_node("More") as Button).pressed.emit()
	(stepper.get_node("More") as Button).pressed.emit()
	assert_eq(stepper.value, 2)
	assert_true((stepper.get_node("More") as Button).disabled, "and the + stops there")
	var sleep: Button = null
	for b in modal.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("Poor Sleep"):
			sleep = b
	assert_not_null(sleep)
	if sleep != null:
		sleep.button_pressed = true
		assert_false(sleep.button_pressed, "the two the scroll lifts are already chosen")
	_button(modal, "Lift Selected").pressed.emit()
	assert_eq(_count_of(&"injury"), 1, "two of the three Injuries lifted")
	assert_eq(_count_of(&"poor_sleep"), 1)

func test_the_destroy_grid_counts_identical_pieces_in_one_cell() -> void:
	GameState.loot_items.clear()
	for i in range(3):
		GameState.add_pill_loot(&"luck_up")
	GameState.add_pill_loot(&"health_up")
	var modal: Node = await _use_modal_asking({"kind": "destroy_loot", "count": 2,
		"candidates": GameState.loot_items.duplicate()})
	var counts: Array = modal.find_children("Count", "CountStepper", true, false)
	assert_eq(counts.size(), 1, "three of a pill are one cell with a count")
	assert_eq(modal.find_children("CountBadge", "", true, false).size(), 1, "wearing ×3")
	var confirm: Button = _button(modal, "Destroy Selected")
	assert_true(confirm.disabled, "destroy 2 is the price, not a ceiling")
	if counts.is_empty():
		return
	var more: Button = (counts[0] as Node).get_node("More")
	more.pressed.emit()
	assert_true(confirm.disabled)
	more.pressed.emit()
	assert_false(confirm.disabled, "two chosen")
	confirm.pressed.emit()
	assert_eq(_count_of(&"luck_up"), 1)
	assert_eq(_count_of(&"health_up"), 1)

func test_an_evolution_counts_how_many_identical_things_to_use() -> void:
	GameState.loot_items.clear()
	assert_true(GameState.take_loot_entry_at(
		WeaponSystem.new_entry(Data.get_weapon(&"hero_sword"), false), 0))
	for slot in [2, 5, 8]:
		Fixtures.trinket(self, &"whetstone", slot)
	var sword_at: int = Fixtures.index_of(Fixtures.at(0))
	var host := Control.new()
	add_child_autofree(host)
	var modal: Node = load(USE_MODAL).new()
	modal.start(host, sword_at, null)
	modal.show_evolve()
	await wait_frames(2)
	var counts: Array = modal.find_children("Count", "CountStepper", true, false)
	assert_eq(counts.size(), 1, "three Whetstones, one button, how many to use beside it")
	var go: Button = _button(modal, "Evolve into Hero Longsword")
	assert_not_null(go)
	if counts.is_empty() or go == null:
		return
	assert_true(go.disabled)
	var more: Button = (counts[0] as Node).get_node("More")
	more.pressed.emit()
	more.pressed.emit()
	assert_false(go.disabled, "the two it needs")
	go.pressed.emit()
	assert_eq(StringName(Fixtures.at(0).get("id", "")), &"hero_longsword")
	assert_eq(_count_of(&"whetstone"), 1, "two used up, one kept")
