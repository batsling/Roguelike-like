extends GutTest
# NODES NOTHING FREES. A node built and never added to the tree, or taken out of
# it and never freed, is an orphan: Godot keeps it until the process ends. The
# play bot (4 Dec 2026) watched the count climb to 556 over 31 games — a pack
# cell built for every redraw left one behind — and these are the places it came
# from. Each test builds the thing and counts the orphans it leaves.

func _orphans() -> Array:
	return Node.get_orphan_node_ids()

func _new_since(before: Array) -> Array:
	return _orphans().filter(func(i): return not before.has(i))

# A CHEST in the pack wears its badge, not a picture — and the picture (in the box
# that turns it) was built anyway, then dropped, once per chest per redraw.
func test_a_chest_cell_builds_no_picture_it_does_not_show() -> void:
	var chest: Dictionary = ChestLoot.make([])
	var before: Array = _orphans()
	var body: Control = LootGrid._cell_body(chest, Callable(), false)
	assert_not_null(body.find_child("ChestBadge", true, false), "the chest wears its badge")
	body.free()
	assert_eq(_new_since(before), [], "and nothing built for it is left behind")

# The DROP MODAL'S single offer draws the picture at the whole cell's size — and
# the pack-sized one it replaced was built first and never freed.
func test_a_loose_offer_builds_one_picture_not_two() -> void:
	var scroll: Dictionary = {"type": "scroll", "id": Data.all_scrolls()[0].id}
	var before: Array = _orphans()
	var body: Control = LootGrid._cell_body(scroll, Callable(), false, false)
	assert_eq(body.find_children("Art", "TextureRect", true, false).size(), 1, "one picture")
	body.free()
	assert_eq(_new_since(before), [], "and no second one left behind")

# THE BOARD'S "off field" LABEL used to be taken out of the tree while nothing
# waits, and a node out of the tree is an orphan however it is held: freeing the
# board did not free it (one left behind by every board ever built, a page built
# at the start of a run and again at every reload). It stays in its box, hidden.
func test_the_board_s_off_field_label_is_hidden_not_taken_out() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	var before: Array = _orphans()
	var board := BattlefieldView.new()
	add_child(board)
	await wait_process_frames(1)
	var label: Label = board._offgrid_label
	assert_not_null(label)
	assert_true(label.is_inside_tree(), "nothing waits, and the label is still in the tree")
	assert_false(label.visible, "only hidden")
	board.free()
	assert_false(is_instance_valid(label), "it went with the board")
	assert_eq(_new_since(before), [], "and the board left nothing behind")

# THE BOSS NOTICE'S portrait row is built, then dropped when no boss on the table
# has art — and nothing else held it.
func test_a_boss_notice_with_no_art_leaves_no_row_behind() -> void:
	var boss := GoalEnemyData.new()
	boss.id = &"artless"
	boss.display_name = "Artless"
	var notice := BossNoticeModal.new()
	notice._bosses = [boss]
	var before: Array = _orphans().filter(func(i): return i != notice.get_instance_id())
	assert_null(notice._portrait_row(), "no art, no row")
	notice.free()
	assert_eq(_new_since(before), [], "and the row it built went")

# A LOCKED COUNTED GOAL ("Defeat 3 bugs", answered) has no + and − to stack, and
# the column built for them was dropped unfreed: one empty box per locked counter
# row, every time the checklist repainted (the bot's empty VBoxContainers).
func test_a_locked_counter_leaves_no_empty_column() -> void:
	var checklist := ReportChecklist.new(null, null, null)
	var before: Array = _orphans()
	var line: Control = checklist._counter_controls({"at": 3, "target": 3}, Color.WHITE, true)
	assert_eq(line.find_children("*", "VBoxContainer", true, false), [], "no button column")
	line.free()
	assert_eq(_new_since(before), [], "and none left behind")

func test_an_open_counter_keeps_its_buttons() -> void:
	var checklist := ReportChecklist.new(null, null, null)
	var line: Control = checklist._counter_controls({"at": 1, "target": 3}, Color.WHITE, false)
	var cols: Array = line.find_children("*", "VBoxContainer", true, false)
	assert_eq(cols.size(), 1, "the + and − stack")
	assert_eq((cols[0] as Node).get_child_count(), 2)
	line.free()
