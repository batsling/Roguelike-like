extends GutTest
# ONE REPAINT A FRAME, HOWEVER OFTEN THE RUN SAYS IT CHANGED. The game page
# repaints itself whenever the loop or the pack changes, and both can change
# dozens of times inside one action: the play bot (4 Dec 2026) caught a single
# bomb repainting the whole page 40 times in a frame — 30,000 nodes, each one
# queueing a deferred call — and a pack reshuffle doing it ~250 times. Either
# filled Godot's message queue and crashed the game. Now the first change in a
# frame repaints at once and the rest are owed to ONE repaint at the frame's end
# (Overworld2._on_loop_changed, _on_inventory_changed; a status change goes
# through the loop's gate).

const Page := preload("res://test/helpers/run_page.gd")
const Fixtures := preload("res://test/helpers/fixtures.gd")

var _ui

func before_each() -> void:
	_ui = Page.build(self)
	Page.open_at_first_offering(_ui)
	# A frame of its own, so nothing the setup painted counts against the test's.
	await wait_process_frames(1)

# How many nodes `action` adds to the tree.
func _added_during(action: Callable) -> int:
	var added: Array = [0]
	var count := func(_node: Node) -> void: added[0] += 1
	get_tree().node_added.connect(count)
	action.call()
	get_tree().node_added.disconnect(count)
	return added[0]

func test_a_burst_of_loop_changes_repaints_the_page_once_in_the_frame() -> void:
	var one: int = _added_during(func() -> void: GameLoop2.loop_changed.emit())
	assert_gt(one, 0, "a change repaints the page")
	await wait_process_frames(1)
	var forty: int = _added_during(func() -> void:
		for i in 40:
			GameLoop2.loop_changed.emit())
	assert_lt(forty, one * 2, "forty changes in a frame build what one does (%d vs %d)" % [forty, one])
	assert_true(_ui._loop_refresh_owed, "the rest are owed to the frame's end")
	await wait_process_frames(1)
	assert_false(_ui._loop_refresh_owed, "which repaints once and pays them")

func test_an_action_s_own_repaint_settles_what_the_burst_owed() -> void:
	GameLoop2.loop_changed.emit()
	GameLoop2.loop_changed.emit()
	assert_true(_ui._loop_refresh_owed)
	_ui._refresh()
	assert_false(_ui._loop_refresh_owed,
		"every action on the page ends in its own repaint, which is the one owed")

func test_a_burst_of_pack_changes_repaints_the_pack_once_in_the_frame() -> void:
	var one: int = _added_during(func() -> void: GameState.inventory_changed.emit())
	assert_gt(one, 0, "a pack change repaints the pack")
	await wait_process_frames(1)
	var forty: int = _added_during(func() -> void:
		for i in 40:
			GameState.inventory_changed.emit())
	assert_lt(forty, one * 2, "forty pack changes in a frame build what one does (%d vs %d)" % [forty, one])
	assert_true(_ui._pack_repaint_owed, "the rest are owed to the frame's end")
	await wait_process_frames(1)
	assert_false(_ui._pack_repaint_owed, "which repaints once and pays them")

# A STATUS repaints the page as well (it changes what the checklist asks), and
# one is set for every change of Health, so it goes through the same gate.
func test_a_burst_of_status_changes_repaints_the_page_once_in_the_frame() -> void:
	var one: int = _added_during(func() -> void: GameState.player_statuses_changed.emit())
	assert_gt(one, 0, "a status change repaints the page")
	await wait_process_frames(1)
	var forty: int = _added_during(func() -> void:
		for i in 40:
			GameState.player_statuses_changed.emit())
	assert_lt(forty, one * 2, "forty status changes in a frame build what one does (%d vs %d)" % [forty, one])
	await wait_process_frames(1)
	assert_false(_ui._loop_refresh_owed, "and the frame's end repaints what was owed")

# THE SHIELD ROW HAS A CEILING (4 Dec 2026). It drew one sprite per shield, and a
# run that stacked Shields reached a count where one repaint built hundreds of
# thousands of sprites in a frame and crashed the game. Past SHIELD_PIPS_MAX each
# pool is one sprite and its count.
func test_a_huge_shield_count_draws_a_short_row() -> void:
	GameState.shields = 5000
	GameState.bonus_shields = 7000
	var built: int = _added_during(func() -> void: _ui._refresh_stats())
	var row: Array = _ui._board.standing_shields()
	assert_eq(row.size(), 2, "one sprite a pool")
	assert_lt(built, 200, "and a repaint builds a page's worth, not a shield's (%d)" % built)
	var counts: Array = []
	for c in _ui._board._hero_shields.get_children():
		if c.has_meta(&"shield_count"):
			counts.append((c as BadgeText).text)
	assert_eq(counts, ["×7000", "×5000"], "the ones that stay first, then the timed ones")

func test_a_few_shields_are_still_one_sprite_each() -> void:
	GameState.shields = 3
	GameState.bonus_shields = 2
	_ui._refresh_stats()
	assert_eq(_ui._board.standing_shields().size(), 5)

# The hero is repainted on every stat and Health signal, several to a frame, and a
# row that has not changed is not built again.
func test_a_repaint_that_changes_no_shield_builds_no_shield() -> void:
	GameState.shields = 4
	_ui._refresh_stats()
	var before: Array = _ui._board.standing_shields()
	var built: int = _added_during(func() -> void: _ui._board._fill_shields())
	assert_eq(built, 0, "nothing new")
	assert_eq(_ui._board.standing_shields(), before, "the same sprites")

# A counted row loses a number when a blow breaks a shield, not a sprite.
func test_a_counted_row_breaks_by_counting_down() -> void:
	GameState.shields = 20
	_ui._refresh_stats()
	_ui._board._shields_shown = Vector2i(20, 0)
	_ui._board._break_one_shield()
	var counts: Array = []
	for c in _ui._board._hero_shields.get_children():
		if c.has_meta(&"shield_count"):
			counts.append((c as BadgeText).text)
	assert_eq(counts, ["×19"])
	_ui._board._shields_shown = Vector2i(-1, -1)

# EVERY DEFEATED BODY REPAINTS THE BOARD (its drop lands on the square it died
# in), and one blast can defeat dozens in a frame: forty defeats built forty
# boards, which on a crowded board is the pile that overflowed the message queue.
func test_a_burst_of_defeats_repaints_the_board_once_in_the_frame() -> void:
	var e: GoalEnemyData = Data.all_goal_enemies()[0]
	var one: int = _added_during(func() -> void: GameLoop2.enemy_defeated.emit(e, Vector2i(1, 1)))
	assert_gt(one, 0, "a defeat repaints the board")
	await wait_process_frames(1)
	var forty: int = _added_during(func() -> void:
		for i in 40:
			GameLoop2.enemy_defeated.emit(e, Vector2i(1, 1)))
	# Each defeat still rolls and lays its own drop; only the board is not redrawn.
	assert_lt(forty, one * 4, "forty defeats in a frame build about what one does (%d vs %d)" % [forty, one])
	assert_true(_ui._board_refresh_owed, "the rest are owed to the frame's end")
	await wait_process_frames(1)
	assert_false(_ui._board_refresh_owed, "which repaints once and pays them")

# HEALTH, MAX HEALTH AND THE STATS each have a signal, and a coin payout with
# several Dragon Fruit owned fires them hundreds of times in a frame — the play bot
# saw 1,000 of each and 100,000 new nodes (4 Dec 2026). The first one repaints at
# once; the rest are owed to one repaint at the frame's end (`_once_a_frame`).
func test_a_burst_of_health_changes_repaints_the_stats_once_in_the_frame() -> void:
	# A repaint that changes nothing builds nothing, so each signal here comes with
	# a new Bash count: an ungated repaint would rebuild the verb row every time.
	GameState.bash = 1
	var one: int = _added_during(func() -> void:
		GameState.bash += 1
		GameState.hp_changed.emit(GameState.hp, GameState.max_hp))
	assert_gt(one, 0, "a change the row shows rebuilds it")
	await wait_process_frames(1)
	var forty: int = _added_during(func() -> void:
		for i in 40:
			GameState.bash += 1
			GameState.hp_changed.emit(GameState.hp, GameState.max_hp)
			GameState.stats_changed.emit())
	assert_lt(forty, one * 2, "eighty signals in a frame build what one does (%d vs %d)" % [forty, one])
	assert_true(_ui._gate_owed.has(&"stats"), "the rest are owed to the frame's end")
	await wait_process_frames(1)
	assert_false(_ui._gate_owed.has(&"stats"), "which repaints once and pays them")

func test_the_first_health_change_in_a_frame_still_shows_at_once() -> void:
	GameState.max_hp += 3
	GameState.hp_changed.emit(GameState.hp, GameState.max_hp)
	assert_false(_ui._gate_owed.has(&"stats"), "one change owes nothing")
	assert_eq(_ui._gate_frame.get(&"stats"), Engine.get_process_frames(),
		"it painted in this frame, not the next")

# A relic that scales off Gold (Padding) relists the relic strip on every coin.
func test_a_burst_of_gold_relists_the_relics_once_in_the_frame() -> void:
	Fixtures.give(self, &"padding")
	assert_true(GameState.scales_with("gold"))
	await wait_process_frames(1)
	var one: int = _added_during(func() -> void: GameState.change_gold(1))
	await wait_process_frames(1)
	var forty: int = _added_during(func() -> void:
		for i in 40:
			GameState.change_gold(1))
	assert_lt(forty, one * 3 + 10, "forty coins in a frame build about what one does (%d vs %d)" % [forty, one])
	assert_true(_ui._gate_owed.has(&"items_for_gold"), "the rest are owed to the frame's end")
	await wait_process_frames(1)
	assert_false(_ui._gate_owed.has(&"items_for_gold"))

# EVERY CHEST WAITING GOES ON THE REWARD TABLE IN ONE GO. The table is rebuilt
# whole on each add, so ten chests added one at a time built it ten times, each
# bigger than the last — 25,000 objects in one frame on the play bot's run.
func test_the_chests_waiting_go_on_the_table_together() -> void:
	_ui.pick(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen = _ui._post_screen
	if screen == null:
		pending("the win opened no reward screen")
		return
	var summary = screen.summary()
	if summary != null:
		summary.proceed()
	await wait_frames(2)
	var before: int = screen.chests_waiting()
	GameState.grant_chest(1)
	var one: int = _added_during(func() -> void: _ui._hand_chests_to_post_game())
	assert_eq(screen.chests_waiting(), before + 1)
	GameState.grant_chest(10)
	var ten: int = _added_during(func() -> void: _ui._hand_chests_to_post_game())
	assert_eq(screen.chests_waiting(), before + 11, "all ten are on the table")
	assert_eq(GameState.pending_chests, 0, "and the bank is drained")
	# One table of 11 more chests, not ten tables of 2, 3 … 11 more.
	assert_lt(ten, one * 4, "ten chests build one table (%d vs %d for one)" % [ten, one])
	Page.leave_post_game(_ui)

# A tick reaches the checklist's rebuild from several places at once (the row,
# the goal it completes, the body it defeats); it is built once at the frame's end.
func test_the_checklist_is_rebuilt_once_however_many_ask() -> void:
	var list = _ui._checklist
	if list == null:
		pending("the page has no checklist")
		return
	for i in 5:
		list._rebuild_soon()
	assert_true(list._rebuild_owed, "one rebuild is owed")
	await wait_process_frames(1)
	assert_false(list._rebuild_owed, "and it ran")

func test_a_page_repaint_settles_what_the_board_was_owed() -> void:
	_ui.refresh_board()
	_ui.refresh_board()
	assert_true(_ui._board_refresh_owed)
	_ui._refresh()
	assert_false(_ui._board_refresh_owed, "the page's own repaint redraws the board")
