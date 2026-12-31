extends GutTest

const Page := preload("res://test/helpers/run_page.gd")
const Fixtures := preload("res://test/helpers/fixtures.gd")

# Tests for the "Map to the Amulet" overview (RunMapModal) and the journey
# tracking that feeds it. The map is the ported old-web bird's-eye view: a
# layered shortest-path DAG from the current game down to the amulet. It must
# build headless, place the player at the top layer and the amulet at the
# bottom, and expose a step count that matches the DAG depth.

const MAP_MODAL := preload("res://scripts/redesign2/RunMapModal.gd")

var _ui

func before_each() -> void:
	_ui = Page.build(self)    # _ready -> rolls the amulet + the three start options
	# Take the first offered start. It is the run's FIRST GAME, so the run opens
	# in the report step — play it out, since the map is read from a run that is
	# standing at an offering. Walking off the haul screen is also what puts the
	# map's own page back in front. And the event the haul raised is closed: the
	# Optimal Path waits for the event to have its turn (the owner, 19 Dec 2026).
	Page.play_opening(_ui)
	Page.dismiss_event(_ui)

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

# start() reparents the modal onto its own CanvasLayer under the host, so the
# modal must NOT be pre-parented — give it a fresh autofreed host to live under.
func _open_map():
	return _open_map_to(GameState.amulet_game_id)

func _open_map_to(amulet: StringName):
	var host := Node.new()
	add_child_autofree(host)
	var modal = MAP_MODAL.new()
	modal.start(host, GameState.current_game_id, amulet, _choice_slots())
	return modal

func _choice_slots() -> Array:
	var out: Array = []
	for c in _ui._choices:
		out.append(c["slot"])
	return out

func test_open_map_builds_a_dag_from_current_to_amulet() -> void:
	var modal = _open_map()
	var data: Dictionary = modal.map_data()
	var layers: Array = data.get("layers", [])
	assert_gt(layers.size(), 1, "the map has a multi-layer route to the amulet")
	assert_true((layers[0] as Array).has(GameState.current_game_id),
		"the current game sits on the top layer")
	assert_true((layers[layers.size() - 1] as Array).has(GameState.amulet_game_id),
		"the amulet sits on the bottom layer")

func test_shortest_distance_matches_dag_depth() -> void:
	var modal = _open_map()
	var layers: Array = modal.map_data().get("layers", [])
	assert_eq(modal.shortest_distance(), layers.size() - 1,
		"shortest_distance is the number of hops (layers - 1)")
	# It also equals a raw BFS from the current game to the amulet.
	var dist: Dictionary = RunGraph.bfs_distances(GameState.current_game_id)
	assert_eq(modal.shortest_distance(), int(dist[GameState.amulet_game_id]),
		"map depth equals the BFS distance to the amulet")

func test_map_edges_only_step_forward_one_layer() -> void:
	var modal = _open_map()
	var data: Dictionary = modal.map_data()
	var layer_of: Dictionary = {}
	var layers: Array = data.get("layers", [])
	for i in range(layers.size()):
		for id in layers[i]:
			layer_of[StringName(id)] = i
	for e in data.get("edges", []):
		var a: StringName = StringName(e["from"])
		var b: StringName = StringName(e["to"])
		assert_eq(int(layer_of[b]) - int(layer_of[a]), 1,
			"every drawn edge advances exactly one layer toward the amulet")

func test_zoom_rebuilds_the_graph_without_changing_the_model() -> void:
	var modal = _open_map()
	var before: int = modal.map_data().get("layers", []).size()
	modal._set_zoom(1.6)
	modal._set_zoom(0.6)
	assert_eq(modal.map_data().get("layers", []).size(), before,
		"zoom is a view concern — the underlying DAG is unchanged")

func test_moving_records_the_journey_trail() -> void:
	# The map's journey trail reads GameState.visited_games; travelling should
	# append the game just left (mirrors the old gameState.visitedGames).
	var start_id: StringName = GameState.current_game_id
	assert_false(GameState.visited_games.has(start_id), "start not yet 'visited'")
	Page.pick_enemies(_ui, 0)
	assert_true(GameState.visited_games.has(start_id),
		"the game we left is recorded on the journey trail")

func test_unreachable_amulet_yields_an_empty_map() -> void:
	# Point the map at a bogus amulet id: no route, so no layers and zero steps.
	var modal = _open_map_to(&"__no_such_game__")
	assert_true(modal.map_data().get("layers", []).is_empty(),
		"an unreachable amulet produces no route")
	assert_eq(modal.shortest_distance(), 0, "no route means zero steps")

# ---------------------------------------------------------------------------
# Preview maps — the same corridor, for a game not taken yet
#
# Every offered card (and every choose-your-start card) opens one of these: the
# optimal path to the Amulet as it would stand if you picked that game.
# ---------------------------------------------------------------------------

func _open_preview_from(game_id: StringName):
	var host := Node.new()
	add_child_autofree(host)
	var modal = MAP_MODAL.new()
	modal.start(host, game_id, GameState.amulet_game_id, [], {
		"preview": true, "title": "🗺  If you take it",
	})
	return modal

func test_a_preview_maps_the_route_from_the_game_being_considered() -> void:
	var candidate: StringName = _ui._choices[0]["slot"]
	var modal = _open_preview_from(candidate)
	var layers: Array = modal.map_data().get("layers", [])
	assert_gt(layers.size(), 0, "a candidate has a road to the Amulet")
	assert_true((layers[0] as Array).has(candidate), "the road starts where you'd be standing")
	assert_true((layers[layers.size() - 1] as Array).has(GameState.amulet_game_id),
		"and ends on the Amulet")

func test_a_preview_names_every_stop() -> void:
	var modal = _open_preview_from(_ui._choices[0]["slot"])
	var amulet: GameData = Data.get_game(GameState.amulet_game_id)
	assert_eq(modal.node_name(GameState.amulet_game_id), amulet.display_name,
		"the Amulet is named on the ladder like every other rung")

# The map used to have a censored mode for the start picker — the destination
# drawn as "The Amulet — ???" with no card behind it. It is gone: there is one
# map, it names everything on it, and the rung that ends the run opens a card
# like any other.
func test_the_amulets_rung_opens_a_card_like_any_other() -> void:
	var modal = _open_preview_from(_ui._choices[0]["slot"])
	var depth: int = modal.shortest_distance()
	assert_not_null(modal.open_node_card(GameState.amulet_game_id, depth),
		"the Amulet's rung is a way in to the Amulet")

func test_a_preview_depth_is_that_games_own_distance() -> void:
	var candidate: StringName = _ui._choices[0]["slot"]
	var modal = _open_preview_from(candidate)
	var dist: Dictionary = RunGraph.bfs_distances(GameState.amulet_game_id)
	assert_eq(modal.shortest_distance(), int(dist[candidate]),
		"the preview is as deep as that game is far")


# --- the window fits what it is showing ------------------------------------
#
# The ladder is built inside a PanelContainer, and a PanelContainer takes
# whatever its children claim on the way in and never gives it back. A five-step
# route measures ~1090x668, and the window used to simply become that: 1787px
# tall, most of it below the bottom of the screen, with the legend and half the
# rungs unreachable and the route still clipped. _settle() puts it back after the
# layout pass and fits the route into what is left.

func _settled(modal) -> void:
	# _settle is deferred (it has to run after Godot's layout pass), and a first
	# fit re-enters it once more behind a rebuild.
	for _i in range(4):
		await get_tree().process_frame

func test_the_map_window_stays_inside_its_own_ceiling() -> void:
	var modal = _open_map()
	await _settled(modal)
	var ceiling: Vector2 = modal.view_ceiling()
	assert_lte(modal._panel.size.x, ceiling.x + 1.0,
		"the window is no wider than the box it is allowed")
	assert_lte(modal._panel.size.y, ceiling.y + 1.0,
		"and no taller — the ladder does not get to set the window's height")

func test_the_map_window_stays_on_screen() -> void:
	var modal = _open_map()
	await _settled(modal)
	var view: Vector2 = modal.get_viewport_rect().size
	var box: Rect2 = Rect2(modal._panel.position, modal._panel.size)
	assert_lte(box.end.y, view.y,
		"the whole window is on screen, legend included")
	assert_gte(box.position.y, 0.0)

func test_the_route_fits_the_window_it_opens_in() -> void:
	# The opening zoom-to-fit: the player should see their whole route, not a
	# quarter of it and a scrollbar.
	var modal = _open_map()
	await _settled(modal)
	for _i in range(20):    # the unbend steps a frame at a time
		await get_tree().process_frame
	var ladder: Vector2 = modal._canvas_holder.custom_minimum_size
	var room: Vector2 = modal._scroller.size
	# UNDER THE FLOOR ONLY TO STRAIGHTEN ARROWS (the owner, 17 Dec 2026: a route
	# with bent arrows "should also have been zoomed out automatically"): the
	# opening zoom then steps on down while that unbends them, to UNBEND_ZOOM_MIN.
	if modal._zoom < modal.FIT_ZOOM_MIN - 0.001:
		assert_gte(modal._zoom, modal.UNBEND_ZOOM_MIN - 0.001, "never past the unbend floor")
		var opened: int = modal.bent_arrow_count()
		modal._set_zoom(modal.FIT_ZOOM_MIN)
		await get_tree().process_frame
		assert_lt(opened, modal.bent_arrow_count(),
			"it went under the legibility floor only because that straightened arrows")
		return
	if modal._zoom <= modal.FIT_ZOOM_MIN + 0.001:
		# A route too big to fit LEGIBLY. Scrolling is the right answer there, and
		# the thing worth pinning is that the fit went all the way to the floor and
		# stopped rather than shrinking the rungs into a smudge — so this branch
		# asserts that, instead of asserting nothing and reporting itself risky.
		assert_almost_eq(modal._zoom, modal.FIT_ZOOM_MIN, 0.001,
			"a route this big bottoms out at the legibility floor and scrolls")
		# EITHER axis. `fit_zoom` fits both, so the floor is reached by whichever
		# one binds first — and a deep, single-file route is the common shape that
		# bottoms out on HEIGHT while fitting comfortably across. Asserting width
		# alone made the branch fail on exactly the routes it is describing.
		#
		# And what the floor branch means is "the fit RAN OUT OF ROOM", not "the
		# ladder overflows". Those are not the same thing, because `fit_zoom` aims
		# at FIT_SLACK of the room rather than all of it: a route whose true fit
		# lands just under the floor is clamped back up to it and then still fits,
		# inside that 4% margin. Asserting outright overflow therefore failed on
		# real, correct floor cases — rare while routes were 5..8 deep, common once
		# the band came down to 4..7 and near-floor fits became the normal shape.
		# So the assertion is that the ladder FILLS the room to within the slack,
		# which is true both of a route that overflows and of one that lands on the
		# floor exactly.
		var fill: float = modal.FIT_SLACK - 0.01
		assert_true(ladder.x > room.x * fill or ladder.y > room.y * fill,
			"which is only the right call because the fit ran out of room: ladder %s in %s"
			% [ladder, room])
		return
	assert_lte(ladder.x, room.x + 1.0, "the whole route is visible across")
	assert_lte(ladder.y, room.y + 1.0, "and all the way down")

# The road behind you is drawn on the map (its own columns), so the window no
# longer spells it out in a line of names above the map as well.
func test_there_is_no_journey_line_over_the_map() -> void:
	GameState.visited_games.clear()
	GameState.visited_games.append((Data.all_games()[0] as GameData).id)
	var modal = _open_map()
	await _settled(modal)
	for c in modal._scroller.get_parent().get_children():
		if c is Label:
			assert_false((c as Label).text.begins_with("Journey:"), "no Journey line")
	assert_true(true)

func test_a_short_route_is_never_blown_up() -> void:
	# Fit only ever shrinks. A two-rung ladder in a 760px window should stay at
	# its natural size rather than being stretched to fill it.
	var modal = _open_map_to(GameState.current_game_id)
	await _settled(modal)
	assert_almost_eq(modal._zoom, 1.0, 0.001, "nothing to shrink, so no zoom")

# ONE SIZE, WHATEVER IS IN IT (the owner, 17 Dec 2026: "make sure the module has
# a fixed size, shrinking the map view changes the size of the popup"). It used
# to shrink to a short route, and so to every zoom-out.
func test_the_window_is_one_size_whatever_the_route() -> void:
	var short = _open_map_to(GameState.current_game_id)
	await _settled(short)
	var long = _open_map()
	await _settled(long)
	assert_almost_eq(short._panel.size, long._panel.size, Vector2(1, 1),
		"a one-column route gets the same window as a long one")

func test_zooming_out_leaves_the_window_its_size() -> void:
	var modal = _open_map()
	await _settled(modal)
	var before: Vector2 = modal._panel.size
	modal._set_zoom(modal._zoom * 0.6)
	await _settled(modal)
	assert_almost_eq(modal._panel.size, before, Vector2(1, 1),
		"the − button shrinks the map, not the window")

# The map OPENS at a zoom with no more bent arrows than a bigger one would have
# (the owner, 17 Dec 2026: "defaulted to a zoom size that doesn't make any
# bending arrows"). A bend no zoom can straighten is not paid for by shrinking.
func test_the_opening_zoom_bends_no_more_arrows_than_a_bigger_one() -> void:
	var modal = _open_map()
	for _i in range(20):
		await get_tree().process_frame
	var opened: int = modal.bent_arrow_count()
	modal._set_zoom(modal._zoom / modal.UNBEND_STEP)
	await get_tree().process_frame
	assert_lte(opened, modal.bent_arrow_count(), "zooming in never straightens an arrow it opened bent")


# ---------------------------------------------------------------------------
# Clickable rungs
#
# A rung is 150x48 with a clipped name in it — enough to follow a route, nowhere
# near enough to decide anything on. Clicking one opens a card on that game.
# ---------------------------------------------------------------------------

func test_clicking_a_rung_opens_a_card_on_that_game() -> void:
	var modal = _open_map()
	var card = modal.open_node_card(GameState.current_game_id, 0)
	assert_not_null(card, "a rung opens a card")
	assert_true(Page.text_of(card).contains(Data.get_game(GameState.current_game_id).display_name),
		"and the card is about the game that was clicked")

func test_the_card_says_which_rung_it_is_without_a_step_count() -> void:
	# "On this route: step 3 of 9" went: the map the card was opened from shows
	# the step, and the role line says the rest.
	var modal = _open_map()
	var total: int = modal.shortest_distance()
	var card = modal.open_node_card(GameState.amulet_game_id, total)
	var text: String = Page.text_of(card)
	assert_true(text.contains("The Amulet"), "the Amulet's card says what it is")
	assert_false(text.contains("On this route"), "and no longer counts the steps")
	assert_false(text.contains("On the road to the Amulet"), "nor says it is on the road")

func test_the_card_stays_below_the_header_bar() -> void:
	var modal = _open_map()
	var card = modal.open_node_card(GameState.amulet_game_id, modal.shortest_distance())
	await wait_frames(2)
	assert_gte(card.position.y, ModalScaffold.free_rect(modal).position.y,
		"the card's title is not under the run's header")

func test_the_cover_carries_the_times_beaten_and_the_shop() -> void:
	var here: StringName = GameState.current_game_id
	Fixtures.open_shop(here)
	var modal = _open_map()
	var card = modal.open_node_card(here, 0)
	var badge: Control = card.find_child("BeatenBadge", true, false)
	assert_not_null(badge, "⚔ and the count sit on the cover")
	if badge != null:
		assert_eq((badge.find_child("Text", true, false) as Label).text,
			"⚔ %d" % GameStats.beaten_count(here))
	assert_not_null(card.find_child("ShopMarker", true, false), "and the 🛒 of a shop opened there")

func test_goals_beaten_opens_the_record_as_pictures() -> void:
	var modal = _open_map()
	var here: StringName = GameState.current_game_id
	var enemy: GoalEnemyData = Data.all_goal_enemies()[0]
	# The record lives on disk with the profile, so it is put back as it was.
	var saved: Dictionary = GameStats.enemy_log.duplicate(true)
	GameStats.enemy_log[String(here)] = {String(enemy.id): {"beaten": 2, "note": ""}}
	var card = modal.open_node_card(here, 0)
	var text: String = Page.text_of(card)
	var btn: Button = card.find_child("GoalsBeaten", true, false)
	var view: Control = null
	if btn != null:
		btn.pressed.emit()
		view = modal.find_child("GoalsBeatenView", true, false)
	var tiles: Array = [] if view == null else view.find_children("*", "", true, false) \
		.filter(func(n): return n.has_meta(&"goal_key"))
	GameStats.enemy_log = saved
	assert_not_null(btn, "a game with goals done has the button")
	assert_false(text.contains("Enemies you have beaten here"), "and no longer lists them as text")
	assert_not_null(view, "the button opens the record")
	assert_true(tiles.any(func(t): return String(t.get_meta(&"goal_key")) == String(enemy.id)),
		"with a picture for the enemy beaten there")
	if view != null:
		view.queue_free()

func test_only_one_card_is_open_at_a_time() -> void:
	var modal = _open_map()
	modal.open_node_card(GameState.current_game_id, 0)
	var second = modal.open_node_card(GameState.amulet_game_id, modal.shortest_distance())
	assert_eq(modal._node_card, second, "opening a second rung replaces the first")
	modal.close_node_card()
	assert_null(modal._node_card, "and Close puts it away")

# The map used to censor itself on the start picker — the Amulet drawn unnamed
# and its rung refusing to open a card. It doesn't any more: there is one map and
# it names everything on it, the destination included.
func test_the_amulets_rung_opens_a_card_on_a_start_map_too() -> void:
	var here: StringName = GameState.current_game_id
	GameState.current_game_id = &""             # the run has no position yet
	var modal = _open_preview_from(here)
	assert_not_null(modal.open_node_card(GameState.amulet_game_id, modal.shortest_distance()),
		"the Amulet's rung is a way in to the Amulet, on every map that draws it")
	GameState.current_game_id = here

# ---------------------------------------------------------------------------
# The route is always the shortest one
#
# A game could once be PINNED so the route bent through it; that was removed.
# What is left to hold: the ladder draws the shortest road, every edge on it is
# one step, its length is the one RunGraph quotes, and nothing offers a pin.
# ---------------------------------------------------------------------------

func test_every_edge_of_the_route_advances_one_layer() -> void:
	var modal = _open_map()
	for e in modal.map_data().get("edges", []):
		assert_eq(int(e["to_depth"]) - int(e["from_depth"]), 1,
			"every drawn edge is one step of the route")

func test_the_ladder_is_as_long_as_the_route_length() -> void:
	var modal = _open_map()
	assert_eq(modal.shortest_distance(),
		RunGraph.route_length(GameState.current_game_id, GameState.amulet_game_id),
		"the ladder and RunGraph agree on how far the Amulet is")

func test_a_game_with_no_road_has_no_route_length() -> void:
	assert_eq(RunGraph.route_length(&"__no_such_game__", GameState.amulet_game_id), -1)

func test_no_rung_card_offers_to_route_through_it() -> void:
	var modal = _open_map()
	var layers: Array = modal.map_data().get("layers", [])
	if layers.size() < 3:
		pending("this run's route has no middle rung to open")
		return
	var mid: StringName = StringName((layers[1] as Array)[0])
	modal.open_node_card(mid, 1)
	assert_false(Page.text_of(modal._node_card).contains("Route through"),
		"pinning is gone, so no card offers it")

# --- the DAG memo -----------------------------------------------------------
#
# shortest_path_dag hands back a SHARED Dictionary now, cached
# on the same terms bfs_distances already was: nothing they depend on moves
# during a run. These are the two ways that could go wrong — a stale answer, and
# a caller writing into everyone else's copy.

func test_the_route_dag_is_the_same_answer_cached_or_not() -> void:
	var here: StringName = GameState.current_game_id
	var amulet: StringName = GameState.amulet_game_id
	var cold: Dictionary = RunGraph.shortest_path_dag(here, amulet)
	var warm: Dictionary = RunGraph.shortest_path_dag(here, amulet)
	assert_eq(warm.get("layers", []), cold.get("layers", []), "same layers")
	assert_eq(warm.get("edges", []).size(), cold.get("edges", []).size(), "same edges")
	# And the same again after the memo is emptied, which is what a filter change
	# does to it.
	var built: Array = cold.get("layers", []).duplicate(true)
	RunGraph.invalidate_cache()
	assert_eq(RunGraph.shortest_path_dag(here, amulet).get("layers", []), built,
		"rebuilt from scratch, it says the same thing")

func test_the_memo_is_bounded() -> void:
	# It is emptied wholesale over the cap rather than evicted one at a time, so
	# the only property worth asserting is that it cannot grow without limit.
	RunGraph.invalidate_cache()
	var amulet: StringName = GameState.amulet_game_id
	var asked: int = 0
	for g in Data.all_games():
		if asked >= RunGraph.DAG_CACHE_MAX + 5:
			break
		RunGraph.shortest_path_dag(g.id, amulet)
		asked += 1
	assert_lte(RunGraph._dag_cache.size(), RunGraph.DAG_CACHE_MAX,
		"the DAG memo never exceeds its cap")

# --- minimise --------------------------------------------------------------
#
# The window rolls up to its title bar instead of closing. Over the star chart
# that is the ONLY button in its corner: the chart owns the screen and its own
# Close takes the window down with it, so a second Close there was a button that
# threw away the thing the player had just opened.

func test_the_window_rolls_up_to_its_title_bar_and_back() -> void:
	var modal = _open_map()
	var full: Vector2 = modal._panel.size
	assert_false(modal.is_minimized(), "it opens unrolled")
	modal.toggle_minimized()
	assert_true(modal.is_minimized())
	assert_lt(modal._panel.size.y, full.y, "rolled up, it is shorter than it was")
	assert_eq(modal._panel.size.x, full.x,
		"and exactly as wide, so the title bar doesn't move under the cursor")
	# Everything under the title bar is gone, the bar itself is not.
	assert_false(modal._header_tools.visible, "the zoom row goes with it")
	for i in range(1, modal._rows.get_child_count()):
		var child = modal._rows.get_child(i)
		if child is Control:
			assert_false((child as Control).visible,
				"row %d is hidden while the window is rolled up" % i)
	modal.toggle_minimized()
	assert_false(modal.is_minimized(), "and it unrolls")
	assert_true(modal._header_tools.visible, "with its tools back")

func test_a_map_with_no_chart_under_it_still_has_a_way_out() -> void:
	# Opened standalone, this panel is the only thing on screen — minimise alone
	# would leave nothing that closes it.
	var modal = _open_map()
	assert_true(Page.text_of(modal._panel).contains("Close"),
		"a chartless map keeps a Close of its own")

# --- what a rung says, and what it opens ------------------------------------

func _text_in(node: Node) -> String:
	var out: String = ""
	if node is Label:
		out += String((node as Label).text) + "\n"
	if node is Button:
		out += String((node as Button).text) + "\n"
	for c in node.get_children():
		out += _text_in(c)
	return out

func test_a_box_wears_how_many_ways_there_are_on_from_it() -> void:
	# The pool the next offering is drawn from is the number the route is being
	# read FOR, and it was the one thing the old ladder did not say. Every box
	# says it on hover; a box wide enough for it wears it as a ⛓ badge too.
	var modal = _open_map()
	var here: StringName = GameState.current_game_id
	var links: int = RunGraph.open_degree(here)
	assert_gt(links, 0, "the game you are standing on connects to something")
	var box: Panel = null
	for child in modal._canvas_holder.get_children():
		if child is Panel and String((child as Panel).tooltip_text).begins_with(
				RouteLadder.node_name(here)):
			box = child
			break
	assert_not_null(box, "the game you stand on has a box")
	if box == null:
		return
	assert_string_contains(box.tooltip_text, "%d connection" % links,
		"its hover carries its connection count")
	if box.size.x >= RouteLadder.WIDE_W:
		assert_true(_text_in(box).contains("⛓%d" % links), "and so does its badge")

func test_the_ladder_and_the_card_agree_about_the_connections() -> void:
	var modal = _open_map()
	var here: StringName = GameState.current_game_id
	modal.open_node_card(here, 0)
	var card: String = _text_in(modal._node_card)
	assert_true(card.contains("Connections"), "the card spells the badge out")
	assert_true(card.contains("%d game" % RunGraph.open_degree(here)),
		"with the same number on it")

func test_a_bashed_neighbour_is_not_a_way_on() -> void:
	var here: StringName = GameState.current_game_id
	var before: int = RunGraph.open_degree(here)
	var neighbours: Array = RunGraph.neighbors(here)
	assert_false(neighbours.is_empty(), "there is somewhere to go")
	GameState.bash += 1
	assert_true(GameLoop2.bash_game(neighbours[0]), "and Bash can take it out")
	assert_eq(RunGraph.open_degree(here), before - 1,
		"a door Bash destroyed is not a door")
	assert_eq(RunGraph.degree(here), before,
		"…though the graph itself is unchanged — that is the difference between them")

# --- no arrow through a box (the owner, 15 Nov 2026) ---------------------------
# "there's a connection from crawl to diablo to angband, but a key can bring me
# from crawl to angband and that arrow goes through diablo."

const LADDER := preload("res://scripts/redesign2/RouteLadder.gd")

func test_a_clear_line_is_left_straight() -> void:
	var rects := {"0|a": Rect2(0, 0, 50, 50), "1|b": Rect2(200, 0, 50, 50)}
	var pts: PackedVector2Array = LADDER.route_around(Vector2(50, 25), Vector2(200, 25), rects)
	assert_eq(pts.size(), 2, "nothing in the way: straight")

func test_a_line_through_a_box_bends_round_it() -> void:
	# Crawl at depth 0, Diablo between at depth 1, Angband at depth 2, all level.
	var rects := {"0|crawl": Rect2(0, 100, 60, 60), "1|diablo": Rect2(150, 100, 60, 60),
		"2|angband": Rect2(300, 100, 60, 60)}
	var a := Vector2(60, 145)
	var b := Vector2(300, 145)
	var pts: PackedVector2Array = LADDER.route_around(a, b, rects)
	assert_gt(pts.size(), 2, "it bends")
	assert_eq(pts[0], a)
	assert_eq(pts[pts.size() - 1], b)
	var diablo: Rect2 = rects["1|diablo"]
	for i in range(pts.size() - 1):
		assert_false(LADDER._segment_hits_rect(pts[i], pts[i + 1], diablo),
			"no stretch of it touches Diablo (%s → %s)" % [pts[i], pts[i + 1]])

func test_a_bend_takes_the_gap_between_two_boxes() -> void:
	var rects := {"0|s": Rect2(0, 100, 60, 60), "1|top": Rect2(150, 0, 60, 90),
		"1|mid": Rect2(150, 120, 60, 60), "1|low": Rect2(150, 210, 60, 90),
		"2|e": Rect2(300, 130, 60, 60)}
	var pts: PackedVector2Array = LADDER.route_around(Vector2(60, 140), Vector2(300, 160), rects)
	for i in range(pts.size() - 1):
		for k in ["1|top", "1|mid", "1|low"]:
			assert_false(LADDER._segment_hits_rect(pts[i], pts[i + 1], rects[k]),
				"clear of %s" % k)

# --- the paper map (the owner, 13 Dec 2026) -------------------------------------
# "a cleaner version of the optimal map … allow scrolling so it can fit a larger
# thing": covers on ruled paper, a step count over each column, your token ahead
# of a preview, and a route bigger than its window dragged rather than shrunk.

# A small route of real games: one start, a fork of two, one end.
func _fork_cfg(preview: bool, origin: StringName = &"") -> Dictionary:
	var g: Array = Data.all_games().slice(0, 5).map(func(x): return (x as GameData).id)
	return {"data": {"layers": [[g[0]], [g[1], g[2]], [g[3]]], "edges": [
		{"from": g[0], "to": g[1], "from_depth": 0, "to_depth": 1},
		{"from": g[0], "to": g[2], "from_depth": 0, "to_depth": 1},
		{"from": g[1], "to": g[3], "from_depth": 1, "to_depth": 2},
		{"from": g[2], "to": g[3], "from_depth": 1, "to_depth": 2}]},
		"current": g[0], "amulet": g[3], "preview": preview, "origin": origin}

func _heads(canvas: Node) -> Array:
	return canvas.get_children().filter(func(c): return String(c.name).begins_with("StepHead"))

func test_a_preview_starts_from_your_token() -> void:
	var here: StringName = (Data.all_games()[4] as GameData).id
	var plain = autofree(LADDER.build(_fork_cfg(true)))
	var from_you = autofree(LADDER.build(_fork_cfg(true, here)))
	assert_null(plain.get_node_or_null("Origin"), "no origin given, no token")
	assert_not_null(from_you.get_node_or_null("Origin"), "your token stands ahead of the considered game")
	assert_eq(from_you.segments.size(), plain.segments.size() + 1,
		"with one road from you into the game being considered")
	assert_eq(_heads(from_you).size(), 3, "and the steps count from you: three columns after yours")
	assert_eq(_heads(plain).size(), 2)

func test_the_game_you_stand_on_is_your_token_and_is_not_a_step() -> void:
	var canvas = autofree(LADDER.build(_fork_cfg(false)))
	assert_eq(_heads(canvas).size(), 2, "steps 1 and 2: the column you stand on has no step")
	var labels: Array = _heads(canvas).map(func(h): return (h as Label).text)
	assert_eq(labels, ["step 1", "step 2"])
	var yours: Panel = null
	for c in canvas.get_children():
		if c is Panel and c.get_node_or_null("PlayerMark") != null:
			yours = c
	assert_not_null(yours, "you stand on your game")
	if yours != null:
		assert_not_null(yours.get_node_or_null("Cover"), "drawn as its cover, not a circle")
		assert_null(yours.get_node_or_null("Ring"))

func test_a_columns_covers_line_up() -> void:
	# A sideways nudge let a steep arrow clip its own column's neighbour and be
	# bent out round the whole column (route_around), along the paper's edge.
	var canvas = autofree(LADDER.build(_fork_cfg(false)))
	var xs: Dictionary = {}
	for c in canvas.get_children():
		if c is Panel and c.tooltip_text != "" and not String(c.name).begins_with("StepHead"):
			xs[int(round((c as Panel).position.x))] = true
	assert_eq(xs.size(), 3, "three columns, three left edges: %s" % str(xs.keys()))
	for seg in canvas.segments:
		assert_lte((seg as Array).size(), 4, "and no road needed bending round a box")

func test_the_paper_can_be_dragged_when_the_route_is_bigger_than_its_window() -> void:
	var scroll := ScrollContainer.new()
	scroll.size = Vector2(200, 150)
	add_child_autofree(scroll)
	var canvas = LADDER.build(_fork_cfg(false))
	canvas.custom_minimum_size = Vector2(900, 600)
	scroll.add_child(canvas)
	await wait_frames(2)
	assert_true(canvas.can_pan(), "a map bigger than its window can be dragged")
	canvas.pan(Vector2(-120, -40))
	await wait_frames(1)
	assert_eq(scroll.scroll_horizontal, 120, "dragging left moves the view right")
	assert_eq(scroll.scroll_vertical, 40, "and up moves it down")

# --- the ranked view: the Optimal Path while the offering is up ---------------

func _ranked():
	var modal = _ui.open_optimal_path()
	if not modal.is_ranked():
		pending("the opening left fewer than two cards on offer")
	return modal

func test_the_optimal_path_ranks_the_offered_games_while_the_offering_is_up() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	var rows: Array = modal._ranked
	assert_eq(rows.size(), _ui._choices.size(), "one row per offered game")
	var last: int = -1
	for row in rows:
		var st: int = int(row["steps"])
		var key: int = 1 << 20 if st < 0 else st
		assert_true(key >= last, "the rows run best first")
		last = key
	var first: Array = modal.map_data()["layers"][0]
	for c in _ui._choices:
		assert_true(first.has(c["slot"]), "every offered game stands in the first column")
	assert_eq(modal.shortest_distance(), modal.best_steps() + 1,
		"the window counts the best road from where you stand")
	assert_not_null(modal.find_child("Origin", true, false),
		"where you stand is the token ahead of the offering")

func test_the_map_opens_on_one_road_the_best() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	assert_eq(modal._selected, [modal.best_slots()[0]], "one road is drawn: the best")
	for row in modal._ranked:
		var slot: StringName = row["slot"]
		var panel: Node = modal.find_child("Choice_%s" % slot, true, false)
		assert_not_null(panel, "%s has a row" % slot)
		assert_eq(panel.find_child("Travel", true, false) != null, modal._selected.has(slot),
			"only the drawn road's row offers Travel")

func test_a_game_tied_for_best_is_drawn_on_its_own_too() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	var other: StringName = modal._ranked[modal._ranked.size() - 1]["slot"]
	modal.select_choice(other)
	assert_eq(modal._selected, [other], "a click draws that game's road and no other")
	var first: Array = modal.map_data()["layers"][0]
	assert_eq(first.size(), modal._ranked.size(), "the offering still stands in the first column")

func test_clicking_a_longer_row_draws_that_road_alone() -> void:
	# The rows are the page's own, with the last one made LONGER when this run's
	# offering happens to tie: which game is longer is the case under test, not luck.
	var rows: Array = _ui._ranked_rows()
	var best: int = 1 << 20
	for row in rows:
		if int(row["steps"]) >= 0:
			best = mini(best, int(row["steps"]))
	var longer: StringName = rows[rows.size() - 1]["slot"]
	var made_longer: bool = int(rows[rows.size() - 1]["steps"]) <= best
	if made_longer:
		rows[rows.size() - 1]["steps"] = best + 2
	var host := Node.new()
	add_child_autofree(host)
	var modal = MAP_MODAL.new()
	modal.start(host, GameState.current_game_id, GameState.goal_game_id(), _choice_slots(),
		{"choices": rows})
	assert_false(modal._selected.has(longer), "the longer game is not drawn at first")
	modal.select_choice(longer)
	assert_eq(modal._selected, [longer], "a longer game is drawn on its own")
	var dag: Array = RunGraph.open_path_dag(longer, GameState.goal_game_id())["layers"]
	var layers: Array = modal.map_data()["layers"]
	assert_eq(layers.size(), dag.size(), "the map is as deep as that game's road")
	assert_true((layers[layers.size() - 1] as Array).has(GameState.goal_game_id()),
		"and still ends at the Amulet")
	# A road only made longer for the test has no real reason to give.
	if not made_longer:
		assert_ne(modal.longer_reason(longer), "", "the row says why it is longer")

# THE INSPIRATION AND ITS PROOF ON EVERY ROW (the owner, 19 Dec 2026). Arranged on
# a pair with a proof on file, rather than hoped for off a random offering:
# 20 Minutes Till Dawn inspired Blood Dungeon, and the screenshot says so.
func test_a_row_says_who_inspired_whom_and_shows_the_proof() -> void:
	var modal = MAP_MODAL.new()
	autofree(modal)
	modal._current = &"20_minutes_till_dawn"
	if GameChoiceModal.proof_texture(&"20_minutes_till_dawn", &"blood_dungeon") == null:
		pending("the proof this test stands on is no longer on file")
		return
	var block: Control = modal.inspiration_block(&"blood_dungeon")
	assert_not_null(block, "the row has an inspiration")
	if block == null:
		return
	add_child_autofree(block)
	var claim: Label = block.find_child("Claim", true, false)
	assert_string_contains(claim.text, "20 Minutes Till Dawn inspired Blood Dungeon")
	assert_not_null(block.find_child("ProofFrame", true, false), "and the proof under it")
	# …the same claim whichever end the run stands on: the sheet's direction.
	modal._current = &"blood_dungeon"
	var back: Control = modal.inspiration_block(&"20_minutes_till_dawn")
	autofree(back)
	assert_string_contains((back.find_child("Claim", true, false) as Label).text,
		"20 Minutes Till Dawn inspired Blood Dungeon")
	# A game the run stands on has no connection to itself.
	assert_null(modal.inspiration_block(&"blood_dungeon"))

# THE ROW IS THE GAME, ITS STEPS AND ITS SHIELDS (the owner, 19 Dec 2026); the
# inspiration and its proof come up BESIDE the row on hover, over the map.
func test_hovering_a_row_shows_its_inspiration_beside_it() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	await get_tree().process_frame
	var list: Rect2 = (modal._list_box.get_parent() as Control).get_global_rect()
	for row in modal._ranked:
		var slot := StringName(row["slot"])
		var panel: Control = modal.find_child("Choice_%s" % slot, true, false)
		assert_not_null(panel, "%s has a row" % slot)
		assert_null(panel.find_child("Inspiration", true, false), "the row itself carries none")
		assert_false(Page.text_of(panel).contains("Pressure"), "nor the pressure line")
		var walks: bool = not GameData.describe_influence(Data.get_game(GameState.current_game_id),
			Data.get_game(slot)).is_empty()
		var card: Control = modal.show_inspiration(slot)
		assert_eq(card != null, walks,
			"%s shows an inspiration on hover exactly when its road is one" % slot)
		if card == null:
			continue
		await get_tree().process_frame
		var r: Rect2 = card.get_global_rect()
		assert_gte(r.position.x, list.end.x - 1.0, "to the right of the list: %s" % r)
		assert_not_null(card.find_child("Claim", true, false), "naming who inspired whom")
		modal.hide_inspiration()
		assert_null(modal.hover_card(), "and it goes again")

func test_clicking_a_rows_proof_opens_it_full_size() -> void:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child_autofree(host)
	var tex: Texture2D = GameChoiceModal.proof_texture(&"20_minutes_till_dawn", &"blood_dungeon")
	if tex == null:
		pending("the proof this test stands on is no longer on file")
		return
	var modal = MAP_MODAL.new()
	modal.start(host, &"20_minutes_till_dawn", GameState.goal_game_id(), [])
	var view: Control = modal.open_proof(tex)
	assert_not_null(view)
	assert_eq(view.name, "ProofView")
	modal.close_proof()
	assert_null(modal._proof_view, "and it goes away again")

func test_travel_on_a_row_picks_that_game() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	var row: Dictionary = modal._ranked[0]
	var panel: Node = modal.find_child("Choice_%s" % row["slot"], true, false)
	var go: Button = panel.find_child("Travel", true, false)
	go.pressed.emit()
	assert_eq(GameState.current_game_id, StringName(row["slot"]), "Travel took the run there")
	assert_null(_ui._route_map, "and the map closed behind it")

# THE HOP CAN BE STOPPED (the owner, 15 Dec 2026, after Mewgenics): Stay turns
# back and picks nothing; Inventory holds the hop under the full inventory and
# lets it carry on when that closes. A headless run hops instantly, so these
# turn the animation on.
func _hop_on_first_row():
	var modal = _ranked()
	if not modal.is_ranked():
		return null
	await _settled(modal)
	modal.animate_headless = true
	var row: Dictionary = modal._ranked[0]
	modal.travel_to(int(row["index"]), StringName(row["slot"]))
	return modal

func test_stay_turns_the_hop_back_and_picks_nothing() -> void:
	var before: StringName = GameState.current_game_id
	var modal = await _hop_on_first_row()
	if modal == null:
		return
	assert_true(modal.is_hopping(), "the token is on its way")
	var stay: Button = modal.find_child("Stay", true, false)
	assert_not_null(stay, "with a Stay button in the bar while it is")
	var mark: Control = modal._canvas_holder.get_node("Origin").get_node("PlayerMark")
	var from: Vector2 = mark.position
	await get_tree().create_timer(modal.HOP_TIME * 0.4).timeout
	stay.pressed.emit()
	assert_false(modal.is_hopping(), "Stay ends the hop")
	assert_eq(mark.position, from, "the token is back on your game")
	await get_tree().create_timer(modal.HOP_TIME + 0.3).timeout
	assert_eq(GameState.current_game_id, before, "and nothing was picked")
	assert_null(modal.find_child("Stay", true, false), "the bar is the bar again")

func test_the_inventory_holds_the_hop_until_it_closes() -> void:
	var modal = await _hop_on_first_row()
	if modal == null:
		return
	var slot: StringName = StringName(modal._ranked[0]["slot"])
	var inv = modal.peek_inventory()
	assert_not_null(inv, "the inventory opens mid-hop")
	assert_true(modal.hop_is_held(), "and the hop holds under it")
	assert_gt((inv.get_parent() as CanvasLayer).layer, UITheme.Layer.MAP,
		"over the map, not behind it")
	await get_tree().create_timer(modal.HOP_TIME + 0.3).timeout
	assert_true(modal.is_hopping(), "a held hop does not land")
	assert_ne(GameState.current_game_id, slot, "nor pick")
	inv.close()
	assert_false(modal.hop_is_held(), "closing the inventory lets it carry on")
	await get_tree().create_timer(modal.HOP_TIME + 0.3).timeout
	assert_eq(GameState.current_game_id, slot, "and land where it was going")

# A redraw mid-hop (another row clicked, a zoom, a refit) rebuilds the map and
# frees the token the hop is moving. It turns the hop back rather than leaving
# a tween driving a freed node and then picking a game you clicked away from.
func test_choosing_another_row_mid_hop_turns_the_hop_back() -> void:
	var before: StringName = GameState.current_game_id
	var modal = await _hop_on_first_row()
	if modal == null:
		return
	var other: StringName = StringName(modal._ranked[1]["slot"])
	await get_tree().create_timer(modal.HOP_TIME * 0.3).timeout
	modal.select_choice(other)
	assert_false(modal.is_hopping(), "the hop is turned back")
	await get_tree().create_timer(modal.HOP_TIME + 0.3).timeout
	assert_eq(GameState.current_game_id, before, "and nothing was picked")
	assert_eq(modal._selected, [other], "the road you clicked is drawn")

func _key(action: StringName) -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	return ev

func test_esc_and_tab_are_the_hops_keys() -> void:
	var modal = await _hop_on_first_row()
	if modal == null:
		return
	modal._unhandled_input(_key(&"backpack"))
	assert_true(modal.hop_is_held(), "Tab holds the hop under the inventory")
	var inv = modal._peeking
	assert_not_null(inv, "and opens it")
	modal._unhandled_input(_key(&"ui_cancel"))
	assert_true(modal.is_hopping(), "Esc with the inventory open is the inventory's, not the hop's")
	inv.close()
	modal._unhandled_input(_key(&"ui_cancel"))
	assert_false(modal.is_hopping(), "Esc turns the hop back once it is closed")

func test_closing_the_map_mid_hop_picks_nothing() -> void:
	var before: StringName = GameState.current_game_id
	var modal = await _hop_on_first_row()
	if modal == null:
		return
	var wait: float = modal.HOP_TIME + 0.3
	modal._finish()
	await get_tree().create_timer(wait).timeout
	assert_eq(GameState.current_game_id, before, "a map closed mid-hop picks nothing")

func test_closing_the_map_with_the_inventory_open_leaves_no_dangling_hop() -> void:
	var before: StringName = GameState.current_game_id
	var modal = await _hop_on_first_row()
	if modal == null:
		return
	var inv = modal.peek_inventory()
	var wait: float = modal.HOP_TIME + 0.3
	modal._finish()
	await get_tree().process_frame
	inv.close()
	await get_tree().create_timer(wait).timeout
	assert_eq(GameState.current_game_id, before, "nothing picked, and no error from the freed map")

func test_the_header_map_mid_game_is_not_ranked() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	_ui.pick(0)
	var later = _ui.open_optimal_path()
	assert_false(later.is_ranked(), "with no offering up, the map is the plain route")

# --- the tuck: a crowded crossing folded into bundles ---------------------------

# A → B0..Bn → C, plus whatever `extra` edges ([from, from_depth, to]) are given.
func _fan(n: int, extra: Array = []) -> Dictionary:
	var mids: Array = []
	var edges: Array = []
	for i in range(n):
		var b := StringName("b%d" % i)
		mids.append(b)
		edges.append({"from": &"a", "to": b, "from_depth": 0, "to_depth": 1})
		edges.append({"from": b, "to": &"c", "from_depth": 1, "to_depth": 2})
	var last: Array = [&"c"]
	for e in extra:
		edges.append({"from": e[0], "to": e[2], "from_depth": e[1], "to_depth": e[1] + 1})
		if int(e[1]) == 1 and not last.has(e[2]):
			last.append(e[2])
	return {"layers": [[&"a"], mids, last], "edges": edges}

func test_six_ways_through_are_left_alone() -> void:
	var data: Dictionary = _fan(6)
	var out: Dictionary = RouteLadder.tuck(data, 6)
	assert_false(out.has("tucked"), "six games between the same two is not too many")
	assert_eq((out["layers"][1] as Array).size(), 6)

func test_the_seventh_way_through_goes_into_a_bundle() -> void:
	var out: Dictionary = RouteLadder.tuck(_fan(9), 6)
	var mid: Array = out["layers"][1]
	assert_eq(mid.size(), 7, "six games stay, and one bundle holds the rest")
	var more: StringName = _bundle_in(mid)
	assert_ne(more, &"", "the bundle stands in the column")
	assert_eq(out["tucked"][more]["from"], &"a", "it is the road from a…")
	assert_eq(out["tucked"][more]["to"], &"c", "…to c")
	assert_eq((out["tucked"][more]["games"] as Array).size(), 3, "three games are in it")
	var into: bool = false
	var out_of: bool = false
	for e in out["edges"]:
		into = into or (e["from"] == &"a" and e["to"] == more)
		out_of = out_of or (e["from"] == more and e["to"] == &"c")
	assert_true(into and out_of, "the road through the folded games runs through the box")

func test_a_game_with_more_connections_stays_on_the_map() -> void:
	# b8 also leads to d, and it alone does: folding it would strand d.
	# b7 also leads to e beside b6, so it has more roads than a one-path game.
	var out: Dictionary = RouteLadder.tuck(_fan(9, [[&"b8", 1, &"d"], [&"b7", 1, &"e"], [&"b6", 1, &"e"]]), 6)
	var mid: Array = out["layers"][1]
	for keep in [&"b6", &"b7", &"b8"]:
		assert_true(mid.has(keep), "%s has more than one road, so it stays" % keep)
	var folded: Array = _folded(out)
	for id in folded:
		assert_false([&"b6", &"b7", &"b8"].has(id), "only one-path games are folded")

func test_a_game_with_two_roads_is_never_folded_even_past_the_limit() -> void:
	# Nine ways through, and only two of them (b0, b1) have one road each: the
	# other seven all also lead to e, so they stay and the column keeps nine-ish.
	var extra: Array = []
	for i in range(2, 9):
		extra.append([StringName("b%d" % i), 1, &"e"])
	var out: Dictionary = RouteLadder.tuck(_fan(9, extra), 6)
	var folded: Array = _folded(out)
	folded.sort_custom(func(x, y): return String(x) < String(y))
	assert_eq(folded, [&"b0", &"b1"], "only the one-road games are folded")

func test_each_pair_gets_its_own_bundle() -> void:
	# a → c through nine games, and a → f through nine more: two bundles, one each.
	var data: Dictionary = _fan(9)
	for i in range(9):
		var b := StringName("g%d" % i)
		(data["layers"][1] as Array).append(b)
		data["edges"].append({"from": &"a", "to": b, "from_depth": 0, "to_depth": 1})
		data["edges"].append({"from": b, "to": &"f", "from_depth": 1, "to_depth": 2})
	(data["layers"][2] as Array).append(&"f")
	var out: Dictionary = RouteLadder.tuck(data, 6)
	assert_eq(out["tucked"].size(), 2, "one bundle per pair of games")
	var ends: Array = []
	for k in out["tucked"]:
		ends.append("%s>%s" % [out["tucked"][k]["from"], out["tucked"][k]["to"]])
	ends.sort()
	assert_eq(ends, ["a>c", "a>f"])

func test_the_map_draws_a_bundle_named_x_to_y() -> void:
	var canvas: Control = RouteLadder.build({"data": _fan(9), "current": &"a", "amulet": &"c"})
	add_child_autofree(canvas)
	var box = canvas.find_child("Bundle", true, false)
	assert_not_null(box, "the folded games have their bundle")
	assert_eq((box.bundle["games"] as Array).size(), 9,
		"every one-road game between the two is bundled")
	assert_eq(box.title(box.bundle), "a to c", "named for the two games it runs between")

func test_a_games_cover_is_its_name() -> void:
	# The owner, 15 Dec 2026: with the cover whole, no name chip under it; the box
	# is all cover and the name is the hover.
	var cfg: Dictionary = _fork_cfg(false)
	cfg["through_limit"] = 6    # the fork's two middle games, not a bundle of them
	var canvas: Control = LADDER.build(cfg)
	add_child_autofree(canvas)
	var g1: GameData = GameLoop2.game_at(cfg["data"]["layers"][1][0])
	var box: Control = null
	for c in canvas.get_children():
		if c is Panel and c.tooltip_text.contains(g1.display_name):
			box = c
	assert_not_null(box, "the game is on the map, named in its hover")
	if box == null:
		return
	assert_null(box.find_child("Caption", true, false), "with no name chip under its cover")
	var cover: Control = box.find_child("Frame", false, false)
	assert_almost_eq(cover.size.y, minf(box.size.y - 2.0, box.size.x / RouteLadder.COVER_ASPECT) * RouteLadder.COVER_SCALE, 0.5,
		"the cover is as big as its box allows, with no room kept for a name")
	var amulet: Control = null
	for c in canvas.get_children():
		if c is Panel and c.find_child("AmuletMark", false, false) != null:
			amulet = c
	assert_not_null(amulet, "the Amulet keeps its 🏆, on its cover")

func test_a_box_is_its_covers_shape_in_any_room() -> void:
	# The owner, 15 Dec 2026: no paper above and below a cover in a tall window;
	# the box takes the cover's 3:4 and a tall room draws wider covers.
	for room in [Vector2(900, 700), Vector2(900, 300), Vector2(400, 700), Vector2.ZERO]:
		var cfg: Dictionary = _fork_cfg(false)
		cfg["through_limit"] = 6
		if room != Vector2.ZERO:
			cfg["room"] = room
		var canvas: Control = autofree(LADDER.build(cfg))
		for c in canvas.get_children():
			var frame: Control = c.get_node_or_null("Frame") if c is Panel else null
			if frame == null:
				continue
			var k: float = RouteLadder.COVER_SCALE
			assert_almost_eq(frame.size.y, ((c as Control).size.y - 2.0) * k, 1.0,
				"in a %s room the cover is its box's height, less the air round it" % str(room))
			assert_almost_eq(frame.size.x, (c as Control).size.x * k, 1.0, "and its width")

func _history_cfg() -> Dictionary:
	# Three stops behind the fork's first game: a start with no offering, then two
	# picks from offerings of three, each from a different spot.
	var cfg: Dictionary = _fork_cfg(false)
	var g: Array = Data.all_games().slice(5, 12).map(func(x): return (x as GameData).id)
	var here: StringName = cfg["current"]
	cfg["history"] = [
		{"options": [], "chosen": g[0]},
		{"options": [g[1], g[2], g[3]], "chosen": g[3]},
		{"options": [g[4], here, g[5]], "chosen": here},
	]
	return cfg

func test_the_road_behind_you_is_drawn_to_the_left_in_the_spots_you_picked_from() -> void:
	var cfg: Dictionary = _history_cfg()
	var canvas: Control = autofree(LADDER.build(cfg))
	var plain: Control = autofree(LADDER.build(_fork_cfg(false)))
	var past: Array = canvas.get_children().filter(func(c): return c.has_meta("past_step"))
	# game 1 (alone), game 2 (three), and your own game's two rivals.
	assert_eq(past.size(), 1 + 3 + 2, "every stop behind you, with what it was picked over")
	var you: Control = null
	for c in canvas.get_children():
		if c is Panel and c.get_node_or_null("PlayerMark") != null:
			you = c
	var g2: Array = past.filter(func(c): return int(c.get_meta("past_step")) == 2)
	g2.sort_custom(func(a, b): return a.position.y < b.position.y)
	assert_true(String(g2[2].name).ends_with(String(cfg["history"][1]["chosen"])),
		"game 2 was picked from the bottom, and stands at the bottom")
	for c in past:
		assert_lt(c.position.x, you.position.x + 1.0, "behind you: to the left (or beside your game)")
	var mine: Array = past.filter(func(c): return int(c.get_meta("past_step")) == 3)
	var ys: Array = mine.map(func(c): return c.position.y)
	ys.append(you.position.y)
	ys.sort()
	assert_almost_eq(float(ys[1]), you.position.y, 0.5, "your game in the middle, where you picked it")
	assert_eq(canvas.segments.size(), plain.segments.size() + 2, "and the two roads you walked")
	assert_almost_eq(canvas.ahead_size().x, plain.custom_minimum_size.x, 1.0,
		"the window is fitted to the road ahead; the road behind is scrolled back to")

func test_set_current_game_keeps_what_each_stop_was_picked_from() -> void:
	GameState.reset_run()
	GameState.current_game_id = &""
	GameState.set_current_game(&"hades")
	GameState.set_current_game(&"balatro", [&"noita", &"balatro", &"ftl"])
	assert_eq(GameState.path_offers.size(), GameState.path_taken.size(), "one per stop")
	assert_eq(GameState.path_offers[0], [], "the start was not picked from an offering")
	assert_eq(GameState.path_offers[1], [&"noita", &"balatro", &"ftl"])
	# …and a save carries it back.
	var saved: Dictionary = JSON.parse_string(JSON.stringify(SaveSystem._build_payload()))
	GameState.path_offers.clear()
	SaveSystem._apply_save_data(saved)
	assert_eq(GameState.path_offers.size(), 2, "the save keeps every stop's offering")
	assert_eq(GameState.path_offers[1], [&"noita", &"balatro", &"ftl"])
	GameState.reset_run()

func test_marks_stand_off_the_covers_so_the_covers_show() -> void:
	# The owner, 15 Dec 2026: the Amulet's 🏆 and a bundle's +N centred on the
	# cover's top-right corner, the character at its bottom-left, each half off it.
	var canvas: Control = RouteLadder.build({"data": _fan(9), "current": &"a", "amulet": &"c"})
	add_child_autofree(canvas)
	var bundle: Control = canvas.find_child("Bundle", true, false)
	var count: Control = bundle.find_child("Count", true, false)
	var top: Control = bundle.find_child("Frame", true, false)
	assert_almost_eq(count.position + count.size * 0.5,
		Vector2(top.position.x + top.size.x, top.position.y), Vector2(1, 1),
		"the count is centred on the top card's top-right corner")
	for c in canvas.get_children():
		var cup: Control = c.get_node_or_null("AmuletMark") if c is Panel else null
		if cup != null:
			var f: Control = c.get_node("Frame")
			assert_almost_eq(cup.position + cup.size * 0.5,
				Vector2(f.position.x + f.size.x, f.position.y), Vector2(1, 1),
				"the 🏆 is centred on the Amulet's top-right corner")
		var mark: Control = c.get_node_or_null("PlayerMark") if c is Panel else null
		if mark != null:
			var f: Control = c.get_node("Frame")
			assert_lt(mark.position.x, f.position.x, "the character stands out past the cover's left")
			assert_gt(mark.position.y + mark.size.y, f.position.y + f.size.y * 0.9,
				"at its foot")

# Marks are scaled with the cover they sit on (the owner, 15 Dec 2026: "size
# them properly on zooms"), within a floor and a ceiling, and still centred on
# the corner they straddle.
func test_marks_scale_with_the_zoom() -> void:
	var seen: Array = []
	for z in [0.5, 1.0, 1.5]:
		var canvas: Control = RouteLadder.build({"data": _fan(9), "current": &"a", "amulet": &"c",
			"zoom": z})
		add_child_autofree(canvas)
		var count: Control = canvas.find_child("Bundle", true, false).find_child("Count", true, false)
		seen.append(count.scale.x)
		assert_almost_eq(count.pivot_offset, count.size * 0.5, Vector2(0.01, 0.01),
			"scaled about its centre, so it stays on the corner")
	assert_lt(seen[0], seen[1], "smaller zoomed out")
	assert_gt(seen[2], seen[1], "bigger zoomed in")
	assert_gte(seen[0], RouteLadder.MARK_SCALE_MIN, "never below the floor")
	assert_lte(seen[2], RouteLadder.MARK_SCALE_MAX + 0.001, "nor past the ceiling")

# FRACTURE 10's way home: the goal is the start, marked 🏠, and the token you
# stand on carries the Amulet (docs/fracture-design.md §7.5).
func test_the_way_home_marks_home_and_carries_the_amulet() -> void:
	var was: bool = GameState.carrying_amulet
	GameState.carrying_amulet = true
	var canvas: Control = RouteLadder.build({"data": _fan(2), "current": &"a", "amulet": &"c",
		"origin": &"z", "preview": true})
	add_child_autofree(canvas)
	GameState.carrying_amulet = was
	var cup: Label = canvas.find_child("AmuletMark", true, false)
	assert_not_null(cup, "the goal is marked")
	if cup != null:
		assert_eq(cup.text, "🏠", "as home")
	var origin: Node = canvas.get_node_or_null("Origin")
	assert_not_null(origin, "you stand ahead of the road")
	if origin != null:
		var held: Control = origin.find_child("CarriedAmulet", true, false)
		assert_not_null(held, "with the Amulet in hand")
		var cover: Control = origin.get_node_or_null("Frame")
		var who: Control = origin.find_child("Character", true, false)
		if held != null and cover != null:
			var mid: Vector2 = held.get_global_rect().get_center()
			var corner: Vector2 = cover.get_global_rect().position + Vector2(cover.size.x, 0.0)
			assert_almost_eq(mid, corner, Vector2(1, 1), "centred on the cover's top-right corner")
			if who != null:
				assert_false(who.get_global_rect().has_point(mid), "not on the character")

# …and a game you walked before the turnaround is not dimmed on the way home:
# it has been transmuted into one you have not played.
func test_the_way_home_does_not_dim_what_the_collapse_transmuted() -> void:
	var games: Array = Data.all_games().slice(0, 4)
	var a: StringName = games[0].id
	var mid: StringName = games[1].id
	var c: StringName = games[2].id
	var other: StringName = games[3].id
	var data := {"layers": [[a], [mid], [c]], "edges": [
		{"from": a, "to": mid, "from_depth": 0, "to_depth": 1},
		{"from": mid, "to": c, "from_depth": 1, "to_depth": 2}]}
	var was: bool = GameState.carrying_amulet
	var seen: Array = GameState.visited_games.duplicate()
	var t: Dictionary = GameLoop2.transmuted.duplicate()
	GameState.visited_games.append(mid)
	var dims := func(at: StringName = mid, depth: int = 1) -> bool:
		var canvas: Control = RouteLadder.build({"data": data, "current": a, "amulet": c})
		add_child_autofree(canvas)
		for box in canvas.get_children():
			if box is Panel and String(box.get_meta("route_key", "")) == RouteLadder.node_key(depth, at):
				for k in box.get_children():
					if k is TextureRect:
						return (k as CanvasItem).modulate.a < 0.9
		return false
	var before_turn: bool = dims.call()
	GameLoop2.transmuted[mid] = other
	GameState.carrying_amulet = true
	var on_way_home: bool = dims.call()
	GameState.visited_games.append(c)
	var home_dim: bool = dims.call(c, 2)
	GameState.carrying_amulet = was
	GameState.visited_games = seen
	GameLoop2.transmuted = t
	assert_true(before_turn, "a game you have been to is dimmed")
	assert_false(on_way_home, "but not once the Collapse has turned it into one you haven't played")
	assert_false(home_dim, "and home, where you started, is the goal and never dimmed")

func test_a_bundle_flickers_through_its_games() -> void:
	var canvas: Control = RouteLadder.build({"data": _fan(9), "current": &"a", "amulet": &"c"})
	add_child_autofree(canvas)
	var box = canvas.find_child("Bundle", true, false)
	var first: int = box.shown_index()
	box._process(RouteLadder.BUNDLE_FLICKER + 0.01)
	assert_eq(box.shown_index(), (first + 1) % box.games().size(), "the next game's cover shows")

# EVERY BUNDLE ON THE MAP FLICKERS, wherever it stands (the owner, 17 Dec 2026),
# on the real clock rather than a hand-driven _process: two crossings, two bundles.
func test_every_bundle_on_a_map_flickers_on_its_own() -> void:
	var layers: Array = [[&"a"], [], [&"c"], [], [&"e"]]
	var edges: Array = []
	for i in range(3):
		var b := StringName("b%d" % i)
		var d := StringName("d%d" % i)
		layers[1].append(b)
		layers[3].append(d)
		edges.append({"from": &"a", "to": b, "from_depth": 0, "to_depth": 1})
		edges.append({"from": b, "to": &"c", "from_depth": 1, "to_depth": 2})
		edges.append({"from": &"c", "to": d, "from_depth": 2, "to_depth": 3})
		edges.append({"from": d, "to": &"e", "from_depth": 3, "to_depth": 4})
	var canvas: Control = RouteLadder.build({"data": {"layers": layers, "edges": edges},
		"current": &"a", "amulet": &"e"})
	add_child_autofree(canvas)
	# By what it is, not by name: two siblings cannot both be called "Bundle".
	var boxes: Array = canvas.find_children("*", "Panel", true, false).filter(
		func(n): return n.has_method("shown_index"))
	assert_eq(boxes.size(), 2, "one bundle at each crossing")
	var first: Array = boxes.map(func(b): return b.shown_index())
	await get_tree().create_timer(RouteLadder.BUNDLE_FLICKER * 1.5).timeout
	for i in range(boxes.size()):
		assert_ne(boxes[i].shown_index(), first[i], "bundle %d has moved on to its next game" % i)

# A LONGER ROAD'S CHIP SAYS "+N STEP(S)", never a bare "+N": a number on a pill
# on a cover is what a bundle's count looks like, and the owner took one for a
# bundle that would not flicker.
func test_a_longer_roads_chip_does_not_read_as_a_bundle_count() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	# Draw the best row, and make the last one longer, so a chip is there to read.
	modal.select_choice(StringName(modal._ranked[0]["slot"]))
	var last: Dictionary = modal._ranked[modal._ranked.size() - 1]
	last["steps"] = modal.best_steps() + 1
	var text: String = String(modal._road_cfg().get("stubs", {}).get(StringName(last["slot"]), ""))
	assert_eq(text, "+1 step", "the chip says what the number counts")

func test_clicking_a_bundle_opens_a_page_of_its_games_that_open_their_cards() -> void:
	var clicked: Array = []
	var canvas: Control = RouteLadder.build({"data": _fan(9), "current": &"a", "amulet": &"c",
		"on_node": func(id: StringName, depth: int): clicked.append([id, depth])})
	add_child_autofree(canvas)
	var box = canvas.find_child("Bundle", true, false)
	var page: Window = box.open_page()
	assert_true(page.visible, "the page opens")
	for id in box.games():
		assert_not_null(page.find_child("Game_%s" % id, true, false), "%s is on it" % id)
	var pick: StringName = box.games()[0]
	(page.find_child("Game_%s" % pick, true, false) as Button).pressed.emit()
	assert_eq(clicked, [[pick, 1]], "a game on the page opens its card")

func test_a_bundle_draws_no_title_and_is_named_in_its_hover() -> void:
	# The owner, 15 Dec 2026: the "X to Y" under the stack took room and read badly
	# zoomed out; the bundle is a box like any game's, named in its hover.
	var canvas: Control = RouteLadder.build({"data": _fan(9), "current": &"a", "amulet": &"c",
		"room": Vector2(500, 400)})
	add_child_autofree(canvas)
	var box: Control = canvas.find_child("Bundle", true, false)
	assert_null(box.find_child("Caption", true, false), "no title chip under the stack")
	assert_true(box.tooltip_text.begins_with("a to c"), "its name is the hover")
	var game_box: Control = null
	for c in canvas.get_children():
		if c is Panel and c != box and c.get_node_or_null("Frame") != null:
			game_box = c
	assert_almost_eq(box.size.y, game_box.size.y, 0.5, "and it is no taller than a game's box")

func _bundle_in(layer: Array) -> StringName:
	for id in layer:
		if RouteLadder.is_more(id):
			return id
	return &""

func _folded(out: Dictionary) -> Array:
	var ids: Array = []
	for k in out.get("tucked", {}):
		ids.append_array(out["tucked"][k]["games"])
	return ids

func test_every_shared_connection_is_bundled_by_default() -> void:
	assert_eq(RouteLadder.THROUGH_LIMIT, 0, "the owner chose to bundle every shared connection")
	var canvas: Control = RouteLadder.build({"data": _fan(2), "current": &"a", "amulet": &"c"})
	add_child_autofree(canvas)
	var box = canvas.find_child("Bundle", true, false)
	assert_not_null(box, "two games between the same pair are already a bundle")
	var count: Label = box.find_child("Count", true, false)
	assert_eq(count.text, "+2")
	assert_eq(count.get_theme_font_size("font_size"), UITheme.FONT_LEAD, "the count reads at a glance")

func test_a_limit_of_zero_bundles_every_one_road_game() -> void:
	# Two ways through: under the usual limit they stay; at 0 both are bundled.
	assert_false(RouteLadder.tuck(_fan(2), 3).has("tucked"))
	var out: Dictionary = RouteLadder.tuck(_fan(2), 0)
	assert_eq(_folded(out).size(), 2, "both one-road games go into the bundle")
	assert_false(RouteLadder.tuck(_fan(1), 0).has("tucked"), "a bundle of one is never made")


# --- clicking a row, and the card beside its box --------------------------------

# PICKING ANOTHER ROW FITS AND STRAIGHTENS ITS ROAD as if it had just opened (the
# owner, 17 Dec 2026): the zoom the last road was fitted to is not kept.
func test_another_rows_road_opens_with_no_more_bends_than_a_bigger_zoom() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	var other: StringName = StringName(modal._ranked[modal._ranked.size() - 1]["slot"])
	modal._set_zoom(2.0)          # a zoom the player chose, on the last road
	modal.select_choice(other)
	for _i in range(30):
		await get_tree().process_frame
	assert_lt(modal._zoom, 2.0, "the new road is fitted afresh")
	var opened: int = modal.bent_arrow_count()
	modal._set_zoom(modal._zoom / modal.UNBEND_STEP)
	await get_tree().process_frame
	assert_lte(opened, modal.bent_arrow_count(), "at a zoom with no more bent arrows than a bigger one")

# The zoom that straightens the arrows is found ON PAPER (RouteLadder `measure`),
# so what is measured has to be what is drawn.
func test_a_measured_map_bends_the_arrows_the_drawn_one_does() -> void:
	var modal = _ranked()
	for z in [1.0, 0.7, 0.45]:
		modal._set_zoom(z)
		var cfg: Dictionary = modal._ladder_cfg()
		cfg["measure"] = true
		var paper: Control = LADDER.build(cfg)
		assert_eq(paper.get_child_count(), 0, "nothing is built to measure")
		assert_eq(modal._bends_in(paper), modal.bent_arrow_count(), "the same bends at %.2f" % z)
		assert_eq(paper.get("segments"), modal._canvas_holder.get("segments"), "the same arrows")
		paper.free()

# A click draws two rows again, the one put down and the one picked up, and leaves
# the rest standing: a Dash from a hub lists 177 (the test bot, 29 Dec 2026).
func test_picking_a_row_redraws_only_the_two_it_changes() -> void:
	# Stood on a hub, so there are always rows it does not change.
	for g in Data.all_games():
		if not RunGraph.is_off_map(g.id) and RunGraph.neighbors(g.id).size() >= 6 \
				and g.id != GameState.goal_game_id():
			GameState.set_current_game(g.id)
			break
	_ui._build_choices()
	_ui._refresh()
	var modal = _ranked()
	assert_gte(modal._ranked.size(), 3, "a hub fills the offering")
	var was: Array = modal._list_box.get_children()
	modal.select_choice(StringName(modal._ranked[1]["slot"]))
	var now: Array = modal._list_box.get_children()
	assert_eq(now.size(), modal._ranked.size(), "a row for every game still")
	for i in now.size():
		assert_eq(String(now[i].name), "Choice_%s" % modal._ranked[i]["slot"], "in the same order")
		assert_eq(now[i].find_child("Travel", true, false) != null, i == 1 and modal._travel.is_valid(),
			"Travel on the picked row alone")
		if i > 1:
			assert_eq(now[i], was[i], "row %d was left alone" % (i + 1))

# A row not drawn yet draws its road and opens nothing (the owner, 17 Dec 2026:
# "if the player clicks on the game on the left that isn't already selected, it
# should show the other paths. right now it opens the game thing"). A second
# click, on the drawn one, opens it.
func test_a_click_on_an_undrawn_row_draws_its_road_and_opens_nothing() -> void:
	var modal = _ranked()
	if not modal.is_ranked():
		return
	var other: StringName = &""
	for row in modal._ranked:
		if not modal._selected.has(StringName(row["slot"])):
			other = StringName(row["slot"])
			break
	if other == &"":
		pending("every row was already drawn")
		return
	modal.click_row(other)
	assert_true(modal._selected.has(other), "the click draws that game's road")
	assert_null(modal._node_card, "and opens no card")

# The card on a clicked box stands BESIDE that box (the owner, 17 Dec 2026: "when
# i click on a game make sure the popup appears next to it and not randomly to
# the side").
func test_a_box_card_stands_beside_its_box() -> void:
	var modal = _open_map()
	await _settled(modal)
	var id: StringName = GameState.amulet_game_id
	var depth: int = modal.shortest_distance()
	var box: Rect2 = modal._box_rect(id, depth)
	if not box.has_area():
		pending("the Amulet's box is folded into a bundle on this map")
		return
	var card = modal.open_node_card(id, depth)
	await get_tree().process_frame
	var at: Rect2 = card.get_global_rect()
	assert_true(at.position.x >= box.end.x - 1.0 or at.end.x <= box.position.x + 1.0,
		"the card is to the box's right or left, not over it")
	var gap: float = maxf(at.position.x - box.end.x, box.position.x - at.end.x)
	assert_lt(gap, 60.0, "and right next to it")


# --- on the run page, in place of the three cards ----------------------------

# A WINDOW OVER THE PAGE, with the checklist behind it as it always was (the
# owner, 17 Dec 2026: "The optimal path should still be a popup, behind it should
# still be the checklist as if that section didn't change").
func test_the_offering_opens_the_optimal_path_over_the_checklist() -> void:
	if not _ui._offer_path_wanted():
		pending("the opening left no offering to route")
		return
	var path = _ui.offer_path()
	assert_not_null(path, "the offering opens the Optimal Path by itself")
	assert_not_null(path.get("_layer"), "as a window on a layer of its own, not in the page")
	assert_true(path.is_ranked(), "ranking the games on offer")
	assert_false(_ui._choices_row.visible, "the three cards are gone")
	assert_true(_ui._report_panel.visible, "and the checklist is there behind it")

# REWARDS FIRST, THEN THE EVENT, THEN THE NEXT GAME (the owner, 19 Dec 2026: the
# Optimal Path "flickers before showing the reward screen"). From the report to
# the end of what it owes, neither the window nor the cards are on the page.
func test_the_optimal_path_waits_for_the_rewards_and_the_event() -> void:
	if not _ui._offer_path_wanted():
		pending("the opening left no offering to route")
		return
	Page.pick_enemies(_ui, 0)
	if _ui._phase != _ui.Phase.PLAYING:
		pending("the pick did not put a game in play")
		return
	Page.report_beat(_ui)
	assert_null(_ui.offer_path(), "not while the board plays the report back")
	_ui._end_resolve()
	_ui._board.clear_fx()
	assert_null(_ui.offer_path(), "nor once the playback is over")
	assert_false(_ui._choices_row.visible, "and no cards in its place")
	if _ui._post_screen != null:
		assert_null(_ui.offer_path(), "not under the reward screen")
	Page.leave_post_game(_ui)
	if _ui._event_modal != null:
		assert_null(_ui.offer_path(), "not under the event")
		Page.dismiss_event(_ui)
	if GameLoop2.run_over or not _ui._offer_path_wanted():
		pending("the game handed in left no offering to route")
		return
	assert_not_null(_ui.offer_path(), "and then it is time to choose the next game")

func test_closing_the_window_hides_it_until_the_button_brings_it_back() -> void:
	var path = _ui.offer_path()
	if path == null:
		pending("the opening left no offering to route")
		return
	path._finish()
	await get_tree().process_frame
	assert_null(_ui.offer_path(), "its Close puts it away")
	assert_false(_ui.offer_path_shown())
	_ui._refresh()
	assert_null(_ui.offer_path(), "and it stays away while the page redraws")
	assert_true(_ui._report_panel.visible, "the checklist is still there")
	_ui._on_select_head_btn()
	assert_not_null(_ui.offer_path(), "→ Optimal Path brings it back")

func test_travel_from_the_offering_window_travels() -> void:
	var path = _ui.offer_path()
	if path == null or _ui._choices.is_empty():
		pending("the opening left no offering to route")
		return
	var slot: StringName = StringName(_ui._choices[0]["slot"])
	path._travel.call(int(path.row_for(slot)["index"]))
	assert_eq(GameState.current_game_id, slot, "Travel on a row is the page's pick")
	assert_null(_ui.offer_path(), "and the window goes with the offering")
