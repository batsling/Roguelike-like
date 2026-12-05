extends GutTest

# ChecklistFlow: the checklist's rows in one column or several
# (scripts/redesign2/ChecklistFlow.gd).

# A row that answers with its height from its width, the way a wrapped goal does,
# except the wrong way round: SHORTER when narrower. That is what makes a list
# that cannot settle, and it is not as odd as it sounds — split into columns, a
# narrower list can come out shorter, because the split falls somewhere else.
class Contrary extends Control:
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			update_minimum_size()

	func _get_minimum_size() -> Vector2:
		return Vector2(0, 20.0 if size.x < 150.0 else 60.0)

func _flow(rows: int) -> ChecklistFlow:
	var flow := ChecklistFlow.new()
	add_child_autofree(flow)
	flow.size = Vector2(200, 0)
	for _i in range(rows):
		flow.add_child(Contrary.new())
	return flow

# Standing in for the scroll the list sits in: a list taller than the room gets
# narrower (the scrollbar comes up and takes its width), one that fits gets its
# width back (the bar goes). Answered DEFERRED, the way a container answers a
# child's new minimum size. With rows like the ones above, the two never agree.
func _scroll_around(flow: ChecklistFlow, room: float) -> void:
	var answer := func() -> void:
		if not is_instance_valid(flow):
			return
		var tall: bool = flow.get_combined_minimum_size().y > room
		flow.size = Vector2(140.0 if tall else 200.0, flow.size.y)
	flow.minimum_size_changed.connect(func() -> void: answer.call_deferred())

# THE CRASH THE TEST BOT FOUND (5 Dec 2026). Every answer above is a deferred call,
# and Godot runs the deferred calls queued while it flushes in that same flush, so
# before the cap this frame never ended: the queue grew until Godot ran out of room
# for it and the game crashed inside ChecklistFlow._layout. Now the frame ends, the
# rest waits for the next one, and it is reported once.
func test_a_layout_that_cannot_settle_waits_for_the_next_frame() -> void:
	var flow := _flow(3)
	_scroll_around(flow, 100.0)
	await wait_frames(4)
	assert_push_error("without settling", "the list says it could not settle")
	assert_push_error_count(1, "once, not once a frame")
	assert_lte(flow._layouts, ChecklistFlow.LAYOUTS_PER_FRAME + 1,
		"and no frame lays it out more than the cap allows")

# The cap is a backstop, not a budget: a list that settles is laid out a handful
# of times and never comes near it, and says nothing.
func test_a_list_that_settles_is_not_held() -> void:
	var flow := ChecklistFlow.new()
	add_child_autofree(flow)
	flow.size = Vector2(300, 0)
	for i in range(12):
		var row := Label.new()
		row.text = "Goal %d: beat the game without taking a hit from anything" % i
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		flow.add_child(row)
	flow.columns = 2
	await wait_frames(3)
	flow.size = Vector2(220, 0)
	await wait_frames(3)
	assert_push_error_count(0, "nothing to report")
	assert_false(flow._held, "and nothing is waiting")
	assert_gt(flow.get_combined_minimum_size().y, 0.0, "the rows were laid out")
