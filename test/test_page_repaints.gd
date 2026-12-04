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
