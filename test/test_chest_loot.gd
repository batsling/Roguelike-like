extends GutTest

# CHESTS ARE LOOT (ChestLoot, the owner 18 Nov 2026), and the reward screen opens
# on a summary of the game and its XP (ReportSummary).

const Page := preload("res://test/helpers/run_page.gd")
const Fixtures := preload("res://test/helpers/fixtures.gd")

var _ui: Node = null

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	_ui = Page.build(self)

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func _relics(n: int) -> Array:
	return Data.reward_item2_pool_of(0).slice(0, n)

func test_a_chest_is_a_piece_of_loot_with_a_size() -> void:
	var entry: Dictionary = ChestLoot.make(_relics(2))
	assert_true(ChestLoot.is_chest(entry))
	assert_eq(LootSystem.display_name(entry), "Medium Chest", "two relics is a Medium")
	assert_eq(LootSystem.kind_name(entry), "Chest")
	assert_eq(LootSystem.use_verb(entry), "Open")
	assert_not_null(LootSystem.art_texture(entry), "it is drawn as a chest")
	assert_eq(ChestLoot.stars(entry), "★★", "and wears its size in stars")
	assert_eq(ChestLoot.items(entry).size(), 2, "it holds what it was rolled with")
	assert_eq(LootSystem.display_name(ChestLoot.make(_relics(1), true)), "Boss Chest")

func test_a_chest_carried_in_the_pack_opens_where_you_stand() -> void:
	Page.play_opening(_ui)
	var chest: Dictionary = ChestLoot.make(_relics(2))
	assert_true(GameState.take_loot_entry(chest), "it goes into the pack like any loot")
	var idx: int = GameState.loot_items.find(chest)
	assert_gt(idx, -1)
	var gold: int = GameState.gold
	var relics: int = GameState.inventory.size()
	var modal = _ui.open_carried_chest(idx)
	assert_not_null(modal, "Open asks which relic to take")
	assert_eq(GameState.gold, gold + ChestLoot.gold(chest), "its gold is paid as it opens")
	assert_eq(GameState.loot_items.find(chest), -1, "and it has left the pack")
	if modal != null:
		modal.take()
	assert_eq(GameState.inventory.size(), relics + 1, "taking one grants the relic")

# LUCK COUNTS WHEN A CHEST OPENS (the owner, 17 Dec 2026). A chest rolled at
# random rolls its relics again on Open, keeping its size, so what you hold THEN
# decides them. The Sacred Orb stands in for Luck here because it is certain: a
# chest earned holding only Commons, opened once the Orb is held, offers none.
func test_a_rolled_chest_rolls_its_relics_when_it_opens() -> void:
	Page.play_opening(_ui)
	var chest: Dictionary = ChestLoot.make(_relics(2), false, "", true)
	assert_true(ChestLoot.rolls_on_open(chest))
	Fixtures.give(self, &"sacred_orb")
	var commons := 0
	for i in range(8):
		var modal = ChestLoot.open(_ui, chest.duplicate(true), 0)
		assert_not_null(modal)
		if modal == null:
			return
		assert_eq(modal.offer().size(), 2, "it keeps the size it was earned at")
		for it in modal.offer():
			if int((it as ItemData).rarity) == ItemData.Rarity.COMMON:
				commons += 1
		modal.leave()
	assert_eq(commons, 0, "the Orb held at Open rerolled every Common the drop had")

func test_a_chest_of_named_relics_opens_as_it_was_made() -> void:
	Page.play_opening(_ui)
	var made: Array = _relics(2)
	var chest: Dictionary = ChestLoot.make(made)
	assert_false(ChestLoot.rolls_on_open(chest), "named relics are not a roll")
	var modal = ChestLoot.open(_ui, chest, 0)
	assert_not_null(modal)
	if modal == null:
		return
	assert_eq(modal.offer().map(func(it): return it.id), made.map(func(it): return it.id))
	modal.leave()

func test_the_reward_screen_opens_on_the_summary() -> void:
	Page.play_opening(_ui)
	_ui.pick(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen = _ui._post_screen
	assert_not_null(screen)
	if screen == null:
		return
	var summary = screen.summary()
	assert_not_null(summary, "the game and its XP come first")
	if summary != null:
		# Continue, or Skip beside the rank-up wheel's button when a rank paid.
		assert_true(summary.find_child("Continue", true, false) != null \
			or summary.find_child("Skip", true, false) != null, "with a way on")
		summary.proceed()
	await wait_frames(2)
	assert_null(screen.summary(), "Continue leaves the haul underneath")
	assert_gt(screen.chests_waiting(), 0, "with the win's chest on its table")
	Page.leave_post_game(_ui)

func test_the_xp_sources_are_the_parts_that_grew() -> void:
	var before := {"wins": {"label": "Beat the game", "xp": 100}}
	var after := {"wins": {"label": "Beat the game", "xp": 150},
		"goal:enemy:spider": {"label": "Spider", "xp": 20}}
	var got: Array = GameRanks.gained(before, after)
	assert_eq(got.size(), 2)
	assert_eq(got[0], {"label": "Beat the game", "xp": 50}, "a second win pays its growth")
	assert_eq(got[1], {"label": "Spider", "xp": 20})
	assert_eq(load("res://scripts/redesign2/ReportSummary.gd").source_text(got), "+50 Beat the game  ·  +20 Spider")

# A chest banked BETWEEN games (a potion's level-up, an event) is offered as loot
# too, on the ordinary loot screen, not on a chest screen of its own.
func test_a_chest_banked_between_games_is_offered_as_loot() -> void:
	Page.open_at_first_offering(_ui)
	GameState.grant_chest(1, 2)
	_ui._redeem_pending_chests()
	await wait_frames(2)
	var modal: LootDropModal = null
	for layer in _ui.get_children():
		for c in layer.get_children():
			if c is LootDropModal:
				modal = c
	assert_not_null(modal, "the loot screen asks about it")
	if modal == null:
		return
	assert_eq(modal._offers.size(), 1)
	assert_true(ChestLoot.is_chest(modal._offers[0]), "as a chest")
	assert_eq(int(modal._offers[0]["choices"]), 2, "the size it was banked at")
	assert_eq(GameState.pending_chests, 0, "and the bank is drained")
	modal.leave()

# A pick asked while the chests' screen is up (a Scroll of Identify read from its
# pack) is asked in THAT screen's pack, over it, as on the drop queue's own
# screens. It went to the page's pack, under the screen's backdrop, where it could
# be neither seen nor clicked (the test bot, session VH, 10 Dec 2026).
func test_a_pick_asked_over_the_chests_screen_is_asked_in_its_pack() -> void:
	Page.open_at_first_offering(_ui)
	GameState.grant_chest(1, 2)
	_ui._redeem_pending_chests()
	await wait_frames(2)
	var modal = _ui._drop_screen()
	assert_true(modal is LootDropModal, "the chests' screen is the drop screen up")
	if not modal is LootDropModal:
		pending("no chests' screen opened")
		return
	_ui._loot_window.open = false
	GameState.add_weapon_loot(Data.all_weapons()[0].id)
	var entry: Dictionary = GameState.loot_items[GameState.loot_items.size() - 1]
	var started: bool = _ui.begin_owned_pick({"candidates": [entry], "count": 1},
		func(_chosen: Array): pass)
	assert_true(started, "the pick is asked")
	var pick = _ui.owned_pick()
	assert_not_null(pick)
	if pick == null:
		return
	assert_eq(modal._pick, pick, "in the chests' screen's own pack")
	assert_gt(pick.layer, modal._layer.layer, "its banner over that screen")
	assert_false(_ui._loot_window.open, "and the page's pack, under the screen, stays shut")
	_ui.cancel_owned_pick()
	assert_null(modal._pick, "a cancelled pick lets go of that pack")
	modal.leave()
	await wait_frames(1)
	assert_null(_ui._drop_screen(), "and an answered screen is no longer the one up")

# A FLOOD OF BANKED CHESTS IS ROLLED A BATCH AT A TIME (the test bot, 9 Dec
# 2026: 12,289 chests in one report under 12 Sacred Barks, 42 s and 1.6 GB before
# anything opened). Each answer opens the next batch, so every chest is paid.
func _open_loot_modal() -> LootDropModal:
	for layer in _ui.get_children():
		for c in layer.get_children():
			if c is LootDropModal and not c.is_queued_for_deletion():
				return c
	return null

func test_a_flood_of_banked_chests_is_offered_a_batch_at_a_time() -> void:
	Page.open_at_first_offering(_ui)
	var batch: int = _ui.CHEST_BATCH
	GameState.grant_chest(batch + 3, 2)
	_ui._redeem_pending_chests()
	await wait_frames(2)
	var modal: LootDropModal = _open_loot_modal()
	assert_not_null(modal, "the loot screen asks about them")
	if modal == null:
		return
	assert_eq(modal._offers.size(), batch, "one batch on the table")
	assert_eq(GameState.pending_chests, 3, "the rest still banked")
	modal.leave()
	await wait_frames(2)
	var next: LootDropModal = _open_loot_modal()
	assert_true(next != null and next != modal, "answering opens the next batch")
	if next == null:
		return
	assert_eq(next._offers.size(), 3, "the three left over")
	assert_eq(GameState.pending_chests, 0, "and the bank is drained")
	next.leave()

func test_the_haul_takes_a_batch_and_the_rest_open_after_it() -> void:
	Page.open_at_first_offering(_ui)
	_ui.pick(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen = _ui._post_screen
	if screen == null:
		pending("the win opened no reward screen")
		return
	var before: int = screen.chests_waiting()
	var batch: int = _ui.CHEST_BATCH
	GameState.grant_chest(batch + 4)
	_ui._hand_chests_to_post_game()
	assert_eq(screen.chests_waiting(), before + batch, "one batch on the haul's table")
	assert_eq(GameState.pending_chests, 4, "the rest still banked")
	screen.dismiss()
	await wait_frames(3)
	var modal: LootDropModal = _open_loot_modal()
	assert_not_null(modal, "the rest open once the haul closes")
	if modal == null:
		return
	assert_eq(modal._offers.size(), 4)
	assert_eq(GameState.pending_chests, 0)
	modal.leave()

# XP AS IT LANDS: a goal ticked mid-game slides the rank bars up from the corner
# (XpPopup), and a climb across a rank says so.
# A Caffeine Pill taken with 4,095 Ultra Duplicators put 4,096 pills on the haul's
# table, a cell each, and the controls that made overflowed the engine's message
# queue and crashed the game (the test bot's session AU, 10 Dec 2026). The table
# draws MAX_OFFER_CELLS and says how many more wait; nothing on it is lost. (Four
# screenfuls here: drawn whole, 192 pills were 2,170 nodes; drawn capped, 587.)
func test_a_table_of_thousands_draws_a_screenful_and_keeps_the_rest() -> void:
	var host := Control.new()
	add_child_autofree(host)
	GameState.loot_items.clear()
	var many: int = LootDropModal.MAX_OFFER_CELLS * 4
	var offers: Array = []
	for i in range(many):
		offers.append({"type": "pill", "id": &"luck_up", "horse": false})
	var nodes_before: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var modal := LootDropModal.open(host, offers)
	var cells: Array = modal.find_children("*", "LootSlot", true, false).filter(
		func(c): return (c as LootSlot).slot_index < 0)
	assert_eq(cells.size(), LootDropModal.MAX_OFFER_CELLS, "a screenful of cells is drawn")
	var made: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes_before
	assert_lt(made, 1500, "not a cell for each of %d pieces (%d nodes)" % [many, made])
	assert_eq(modal.remaining(), many, "and every piece is still on the table")
	var text: String = ""
	for l in modal.find_children("*", "Label", true, false):
		text += (l as Label).text + "\n"
	assert_string_contains(text, "+%d more on the table" % (many - LootDropModal.MAX_OFFER_CELLS))
	# The last drawn cell is the 48th piece; taking the first brings the 49th up.
	var last: LootSlot = cells.back()
	assert_eq(last.offer_index, LootDropModal.MAX_OFFER_CELLS - 1)
	modal._take_offer(offers[0], 0, 0)
	assert_eq(GameState.loot_items.size(), 1, "a drawn piece is taken as ever")
	assert_eq(modal.remaining(), many - 1)
	text = ""
	for l in modal.find_children("*", "Label", true, false):
		text += (l as Label).text + "\n"
	assert_string_contains(text, "+%d more on the table" % (many - 1 - LootDropModal.MAX_OFFER_CELLS),
		"and one more of those waiting is drawn in its place")
	modal._take_all()
	assert_eq(GameState.loot_items.size(), GameState.loot_capacity(),
		"Take fills the pack from every piece on the table, drawn or not")
	modal.leave()

func test_xp_landing_mid_game_slides_the_bars_up() -> void:
	Page.open_at_first_offering(_ui)
	_ui.pick(0)
	var gid: StringName = GameState.current_game_id
	var g: int = GameRanks.xp(gid)
	GameLoop2.rank_start = {"game": String(gid), "xp": g - 20,
		"character": String(GameState.character_id),
		"character_xp": GameRanks.character_xp(GameState.character_id)}
	_ui._xp_shown = {}
	_ui._check_xp_gain()
	var pop = _ui._xp_popup
	assert_not_null(pop, "a gain since the pick puts the card up")
	if pop == null:
		return
	assert_eq(int(pop.game_from), g - 20, "filling from where the game stood")
	assert_eq(int(pop.game_to), g)
	_ui._check_xp_gain()
	assert_eq(_ui._xp_popup, pop, "and nothing new is shown when nothing moved")

# The card and the toast stack both come up from the foot. The test bot
# (LayoutCheck) found the card drawn over two toasts, both cut off (10 Dec 2026),
# and lifting them whenever it was up put them on the Lost a run button once they
# had moved to the foot's middle (30 Dec 2026). So they never overlap, and the
# stack rises only when the card stands in its column.
func test_the_toasts_and_the_xp_card_never_overlap() -> void:
	Page.open_at_first_offering(_ui)
	_ui.pick(0)
	_ui._toasts.clear()
	Notifications.announce("one line")
	Notifications.announce("and another")
	var pop = _ui.show_xp_gain(10, 40, 10, 40)
	await wait_seconds(0.5)       # slid up (XpPopup.SLIDE), and holding for seconds yet
	var card: Rect2 = pop._card.get_global_rect()
	assert_true(card.has_area(), "the card is up")
	assert_false(card.intersects(_ui._toasts._stack.get_global_rect()),
		"card %s, toasts %s" % [card, _ui._toasts._stack.get_global_rect()])
	assert_eq(_ui._toasts._bottom_inset, 0.0, "beside the card, so they stay at the foot")
	# …and with the card in their column they stand on its top edge.
	_ui._toasts.set_lane(card.position.x, card.size.x)
	await wait_process_frames(2)
	var foot: float = pop.get_viewport_rect().end.y - card.position.y
	_ui._on_xp_foot(foot)
	assert_almost_eq(_ui._toasts._bottom_inset, foot, 1.0, "the stack stands on the card's top edge")
	pop.queue_free()
	await wait_process_frames(2)
	assert_eq(_ui._toasts._bottom_inset, 0.0, "and goes back down when the card goes")

# Its climb is the summary's first page: the card goes as the summary opens,
# rather than standing over the summary's own buttons (the test bot, 10 Dec 2026).
func test_the_xp_card_goes_when_the_summary_opens() -> void:
	Page.open_at_first_offering(_ui)
	_ui.pick(0)
	var pop = _ui.show_xp_gain(240, 260, 10, 20)
	await wait_seconds(0.5)
	Page.report_beat(_ui)
	for i in 40:
		if _ui._post_screen != null and is_instance_valid(_ui._post_screen):
			break
		if _ui._resolving:
			_ui._end_resolve()
		await wait_process_frames(1)
	if _ui._post_screen == null or not is_instance_valid(_ui._post_screen):
		pending("the report did not reach its summary")
		return
	await wait_seconds(0.6)
	assert_false(is_instance_valid(pop), "the card is gone once the summary is up")
	assert_true(pop == null or not is_instance_valid(pop) or pop._banners_shown,
		"and the rank it crossed still had its banner")

func test_a_climb_across_a_rank_is_a_rank_up() -> void:
	Page.open_at_first_offering(_ui)
	_ui.pick(0)
	var pop = _ui.show_xp_gain(240, 260, 10, 20)
	assert_eq(pop.rank_ups().size(), 1, "the game crossed 250, the character did not")
	var again = _ui.show_xp_gain(260, 600, 20, 30)
	assert_false(is_instance_valid(pop) and not pop.is_queued_for_deletion(),
		"a second gain replaces the card")
	assert_eq(int(again.game_from), 240, "filling on from where the first started")
