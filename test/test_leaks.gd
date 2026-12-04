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

# THE BOARD'S "off field" LABEL is held out of the tree while nothing waits, so
# freeing the board did not free it: one left behind by every board ever built
# (a page built at the start of a run and again at every reload).
func test_a_freed_board_takes_its_off_field_label_with_it() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	var board := BattlefieldView.new()
	add_child(board)
	await wait_process_frames(1)
	var label: Label = board._offgrid_label
	assert_not_null(label)
	assert_null(label.get_parent(), "nothing waits, so the label is out of the tree")
	board.free()
	assert_false(is_instance_valid(label), "and it went with the board")
