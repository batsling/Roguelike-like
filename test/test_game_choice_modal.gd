extends GutTest

const Page := preload("res://test/helpers/run_page.gd")

# GameChoiceModal — the popup a card opens (§4).
#
# Clicking an offered game used to commit to it on the spot, which meant every
# fact the decision needed had to be printed on the cover. Now the click ASKS:
# the popup shows the optimal path from that game drawn as the real route ladder,
# what is waiting there, what it costs, and the button that answers the card. It
# decides nothing itself — every answer comes straight back out to the overworld's
# public verbs, which is what these tests check.
#
# BASH AND TRANSMUTE ARE NO LONGER BUTTONS HERE. They were, on the same action
# row, and they are armed from the offering's own chips and aimed at a card now
# (see test_overworld2's arming tests). The `bashed` / `transmuted` signals and
# the `bash()` / `transmute()` verbs stay on this class — the overworld routes
# both through the same public entry points either way — so the two tests below
# that answer the modal directly still describe the wiring they always did.

const SCENE := preload("res://scenes/redesign2/Overworld2.tscn")

var _ui

func before_each() -> void:
	_ui = Page.build(self)
	# The start is the run's first game (Overworld2.choose_start), so the run
	# opens in the report step. This file is about the popup an OFFERED card opens,
	# which means playing that opening game out first: report it, skip the board's
	# playback, and walk off the haul screen, dropping its relic with it. Then the
	# event it raised, which the Optimal Path waits for (the owner, 19 Dec 2026).
	Page.play_opening(_ui)
	Page.dismiss_event(_ui)

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	SaveSystem.clear_all_saves()
	SaveSystem.cancel_pending_resume()

# --- opening ---------------------------------------------------------------

func test_opening_a_card_does_not_choose_it() -> void:
	var before: StringName = GameState.current_game_id
	var modal = _ui.open_choice(0)
	assert_not_null(modal, "the card opens a popup")
	assert_eq(_ui._phase, _ui.Phase.SELECT, "and the run is still choosing")
	assert_eq(GameState.current_game_id, before, "nothing has been travelled to")

func test_the_popup_names_the_game_and_its_enemy() -> void:
	var choice: Dictionary = _ui._choices[0]
	var modal = _ui.open_choice(0)
	var text: String = Page.text_of(modal)
	assert_true(text.contains(choice["game"].display_name),
		"the game is named: %s" % text)
	assert_true(text.contains(choice["enemy"].display_name),
		"and so is what's waiting there: %s" % text)

func test_only_one_popup_is_open_at_a_time() -> void:
	var first = _ui.open_choice(0)
	var second = _ui.open_choice(1)
	assert_eq(first, second, "a second card doesn't stack a second popup")

func test_a_card_that_is_not_on_the_table_opens_nothing() -> void:
	assert_null(_ui.open_choice(99), "out of range")
	assert_null(_ui.open_choice(-1), "and below it")

func test_nothing_opens_while_a_game_is_being_played() -> void:
	Page.pick_enemies(_ui, 0)
	assert_null(_ui.open_choice(0),
		"the offering is gone once you've committed, so there is nothing to open")

# --- the popup fits the window ---------------------------------------------
#
# The popup's content asks for an ENORMOUS minimum on its first frame: the labels
# have not wrapped and the route ladder has not been zoomed to fit yet. Godot
# grows a Control on a non-container parent to its content's minimum and never
# shrinks it back, so that one transient frame used to be permanent — the start
# picker's popup measured 1409x3832 inside a 1280x720 window, and being centred
# put its Back / Start buttons two thousand pixels below the bottom of the
# screen. Nothing on the screen could be clicked and the run could not be begun.
#
# ModalScaffold.centre now re-fits the panel to its minimum every time the shape
# changes, which is exactly when the transient lets go.

func _panel_of(modal: Node) -> PanelContainer:
	for child in modal.get_children():
		if child is PanelContainer:
			return child
	return null

func _assert_fits(modal: Node, what: String) -> void:
	var panel: PanelContainer = _panel_of(modal)
	assert_not_null(panel, "%s has a panel" % what)
	for i in range(4):
		await get_tree().process_frame
	var view: Vector2 = modal.get_viewport_rect().size
	var rect: Rect2 = panel.get_global_rect()
	assert_almost_eq(panel.size.y, minf(panel.size.y, view.y), 1.0,
		"%s is no taller than the window: %s in %s" % [what, panel.size, view])
	assert_almost_eq(panel.size.x, minf(panel.size.x, view.x), 1.0,
		"%s is no wider than the window: %s in %s" % [what, panel.size, view])
	assert_true(rect.position.y >= -1.0 and rect.end.y <= view.y + 1.0,
		"%s is on screen top to bottom: %s in %s" % [what, rect, view])

func test_the_popup_fits_the_window_it_opens_in() -> void:
	await _assert_fits(_ui.open_choice(0), "an offered card's popup")

func test_the_start_pickers_popup_fits_the_window_it_opens_in() -> void:
	# The worst case, and the one that was reported: the route from a start runs
	# the whole depth of the run, so the ladder it builds at zoom 1 is the tallest
	# thing any modal puts on screen.
	var picker = SCENE.instantiate()
	add_child_autofree(picker)
	var modal = picker.open_start_choice(0)
	assert_not_null(modal, "a start card opens its popup")
	await _assert_fits(modal, "the start picker's popup")

# The ✕ is centred on the popup's own top-right corner, so it covers no part of
# the route map — it used to sit over the map's corner, on the last column's
# "step N" head (the owner, 15 Dec 2026).
func test_the_close_button_sits_on_the_popups_corner_off_the_map() -> void:
	var modal = _ui.open_choice(0)
	for _i in range(4):
		await get_tree().process_frame
	var close: Control = modal.get_node_or_null("Close")
	assert_not_null(close, "the ✕ is the modal's own child")
	if close == null:
		return
	var panel: Control = close.get_parent().get_children().filter(
		func(c): return c is PanelContainer)[0]
	var corner: Vector2 = panel.get_global_rect().position + Vector2(panel.size.x, 0.0)
	assert_almost_eq(close.get_global_rect().get_center().x, corner.x, 1.0, "centred on the corner across")
	assert_almost_eq(close.get_global_rect().get_center().y, corner.y, 1.0, "and down")
	var map: Rect2 = modal._ladder_room.get_global_rect()
	assert_false(close.get_global_rect().intersects(map), "and off the map: %s over %s"
		% [close.get_global_rect(), map])

# --- the optimal path ------------------------------------------------------

func test_the_popup_draws_the_route_from_the_game_it_is_offering() -> void:
	var slot: StringName = _ui._choices[0]["slot"]
	var modal = _ui.open_choice(0)
	var cfg: Dictionary = modal._ladder_cfg()
	assert_eq(StringName(cfg["current"]), slot,
		"the ladder is routed from the offered game, not from where you stand")
	assert_eq(StringName(cfg["amulet"]), GameState.amulet_game_id,
		"and it ends on the Amulet")
	assert_true(bool(cfg["preview"]),
		"the top rung is where you WOULD be, so it's a preview")

func test_the_route_the_popup_draws_is_the_route_the_badge_claims() -> void:
	# The card's route badge and the map behind it are the same BFS; if they can
	# disagree, one of them is lying to the player.
	var slot: StringName = _ui._choices[0]["slot"]
	var modal = _ui.open_choice(0)
	assert_eq(modal.route_steps(), _ui.steps_to_amulet(slot),
		"the ladder's depth is the distance the offering quotes")

# A ROAD TOO WIDE FOR THE BOX SCROLLS, AND OPENS ON THE GAME THE CARD IS ABOUT. It
# opened at its top edge, with that game, the first step and the Amulet all off
# the bottom (the test bot, 29 Dec 2026).
func test_a_wide_road_opens_on_the_game_the_card_is_about() -> void:
	# The widest road on the map, whichever Amulet it takes: this run's own may have
	# none that overflows the box.
	var amulet: StringName = &""
	var widest: StringName = &""
	var most: int = 0
	var ends: Array = Data.all_games().map(func(g): return g.id).filter(func(id):
		return not RunGraph.is_off_map(id) and id != GameState.current_game_id)
	for i in range(0, ends.size(), maxi(1, ends.size() / 12)):
		for gid in ends:
			if gid == ends[i]:
				continue
			# As it is drawn, with the one-road games between two others bundled.
			var drawn: Dictionary = RouteLadder.tuck(
				RunGraph.open_path_dag(gid, ends[i]), RouteLadder.THROUGH_LIMIT)
			for layer in drawn.get("layers", []):
				if (layer as Array).size() > most:
					most = (layer as Array).size()
					widest = gid
					amulet = ends[i]
			if most >= 9:
				break
		if most >= 9:
			break
	GameState.amulet_game_id = amulet
	_ui._rebuild_amulet_distances()
	_ui.arrive_at_game(widest, "Teleported.")
	var modal = _ui._choice_modal
	for _i in range(12):
		await get_tree().process_frame
	var room: Rect2 = modal._ladder_room.get_global_rect()
	# Over twice the box, so the middle of the map is below its first screenful.
	if modal._ladder_holder.size.y <= room.size.y * 2.0:
		fail_test("a road %d games wide should be twice the box's height" % most)
		return
	var seen: Array = []
	for c in modal._ladder_holder.get_children():
		var key: String = String(c.get_meta("route_key", ""))
		if key == "0|%s" % widest or key.ends_with("|%s" % amulet):
			seen.append(key)
			assert_true(room.has_point((c as Control).get_global_rect().get_center()),
				"%s is in view: %s in %s" % [key, (c as Control).get_global_rect(), room])
	assert_eq(seen.size(), 2, "the game and the Amulet, both looked at: %s" % [seen])
	modal._close()

func test_the_ladder_is_drawn_with_arrows_between_the_rungs() -> void:
	var modal = _ui.open_choice(0)
	var canvas = modal._ladder_holder
	assert_true(canvas is RouteLadder.GraphCanvas, "the ladder is the arrow canvas")
	if modal.route_steps() > 0:
		assert_gt(canvas.segments.size(), 0, "a route of any length has arrows on it")
		assert_gt(canvas.get_child_count(), 1, "and more than one rung")

func test_the_amulets_own_card_is_a_one_rung_route() -> void:
	var idx: int = -1
	for i in range(_ui._choices.size()):
		if bool(_ui._choices[i]["amulet"]):
			idx = i
			break
	if idx < 0:
		pass_test("the Amulet isn't on this offering — nothing to check")
		return
	var modal = _ui.open_choice(idx)
	assert_eq(modal.route_steps(), 0, "you'd already be standing on it")

# --- answering it ----------------------------------------------------------

func test_travel_picks_the_game_and_closes_the_popup() -> void:
	var slot: StringName = _ui._choices[0]["slot"]
	var modal = _ui.open_choice(0)
	modal.travel()
	assert_eq(_ui._phase, _ui.Phase.PLAYING, "travelling commits to the game")
	assert_eq(GameState.current_game_id, slot, "and moves the run there")
	assert_null(_ui._choice_modal, "the popup is gone")

func test_back_chooses_nothing() -> void:
	var before: StringName = GameState.current_game_id
	var modal = _ui.open_choice(0)
	modal._close()
	assert_eq(_ui._phase, _ui.Phase.SELECT, "still choosing")
	assert_eq(GameState.current_game_id, before, "and still standing where you were")
	assert_null(_ui._choice_modal, "the popup is gone")

func test_bash_from_the_popup_destroys_the_game() -> void:
	GameState.bash = 1
	var idx: int = _first_bashable()
	if idx < 0:
		pass_test("nothing on this offering can legally be bashed")
		return
	var game: GameData = _ui._choices[idx]["game"]
	var modal = _ui.open_choice(idx)
	modal.bash()
	assert_eq(GameState.bash, 0, "the charge was spent")
	var still_offered: bool = false
	for c in _ui._choices:
		if c["game"].id == game.id:
			still_offered = true
	assert_false(still_offered, "%s is off the table" % game.display_name)

func test_transmute_from_the_popup_swaps_the_game() -> void:
	GameState.transmute = 1
	var before: StringName = _ui._choices[0]["game"].id
	var modal = _ui.open_choice(0)
	modal.transmute()
	assert_eq(GameState.transmute, 0, "the charge was spent")
	assert_ne(_ui._choices[0]["game"].id, before, "the slot plays a different game now")

# THE POPUP CARRIES NO VERB BUTTONS, with a charge or without one. This screen is
# opened dozens of times a run to answer "do I go here", and two destructive
# buttons beside the Travel one made that a three-way every single time — while
# the chips that COUNT the charges could not spend them, and pointed here instead.
# They arm from those chips now (test_overworld2).
func test_the_popup_offers_no_verbs_even_with_charges_in_hand() -> void:
	GameState.bash = 3
	GameState.transmute = 3
	var idx: int = _first_bashable()
	if idx < 0:
		idx = 0
	var text: String = Page.text_of(_ui.open_choice(idx))
	assert_false(text.contains("⛏  Bash"),
		"no Bash button on the card, charge or no charge: %s" % text)
	assert_false(text.contains("⚗  Transmute"),
		"and none for Transmute either: %s" % text)
	assert_true(text.contains("Travel") or text.contains("Stay") or text.contains("Head back"),
		"the one thing the card still answers is the way in: %s" % text)

func test_the_amulet_cannot_be_bashed_however_it_is_asked() -> void:
	# Destroying the game the run is a search for would end it, so the verb refuses
	# — and refusing keeps the charge, since nothing was spent.
	GameState.bash = 3
	for i in range(_ui._choices.size()):
		if not bool(_ui._choices[i]["amulet"]):
			continue
		assert_false(_ui.bash_choice(i), "the Amulet's slot refuses the bash")
		assert_eq(GameState.bash, 3, "and the charge stays in hand")
		var still_offered: bool = false
		for c in _ui._choices:
			if bool(c["amulet"]):
				still_offered = true
		assert_true(still_offered, "the Amulet is still on the table")
		return
	pass_test("the Amulet isn't on this offering — nothing to check")

# --- the card it opened from ----------------------------------------------

# The offering is the Optimal Path's strip now (the owner, 17 Dec 2026), and a row
# is what the card was: the game's name, and the Amulet's flag when it is the one.
func _row_text(i: int) -> String:
	var path = _ui.offer_path()
	if path == null:
		return ""
	return Page.text_of(path.find_child("Choice_%s" % String(_ui._choices[i]["slot"]), true, false))

func test_the_offering_row_carries_the_name() -> void:
	if _ui.offer_path() == null:
		pending("the opening left no offering to route")
		return
	var choice: Dictionary = _ui._choices[0]
	var text: String = _row_text(0)
	assert_true(text.contains(choice["game"].display_name), "the name stays: %s" % text)

func test_the_amulet_is_flagged_on_its_row_without_opening_anything() -> void:
	for i in range(_ui._choices.size()):
		if not bool(_ui._choices[i]["amulet"]):
			continue
		assert_true(_row_text(i).contains("The Amulet"),
			"the run's destination is legible from the offering itself")
		return
	pass_test("the Amulet isn't on this offering — nothing to check")

# --- what the card opens onto ----------------------------------------------

func test_the_popup_counts_the_connections_the_game_opens_onto() -> void:
	var slot: StringName = StringName(_ui._choices[0]["slot"])
	var counts: Dictionary = GameChoiceModal.connection_counts(slot)
	var modal = _ui.open_choice(0)
	var text: String = Page.text_of(modal)
	assert_eq(int(counts["total"]), RunGraph.neighbors(slot).filter(
		func(n): return not GameLoop2.is_bashed(n)).size(),
		"the total is the graph's own, minus anything destroyed")
	if int(counts["total"]) > 0:
		assert_true(text.contains("%d connection" % int(counts["total"])),
			"and the popup prints it")
	else:
		assert_true(text.contains("dead end"), "a game with no way on says so")
	modal._close()

func test_the_connection_line_breaks_out_events_and_shops() -> void:
	# A neighbour with a shop the player opened (§19.10) is counted under 🛒, and
	# still under ✦ while it owes its event: the shop no longer stands in for one.
	for i in range(_ui._choices.size()):
		var slot: StringName = StringName(_ui._choices[i]["slot"])
		var counts: Dictionary = GameChoiceModal.connection_counts(slot)
		var events: int = 0
		var shops: int = 0
		for n in RunGraph.neighbors(slot):
			if GameLoop2.is_bashed(n):
				continue
			if ShopSystem.is_shop(n):
				shops += 1
			if not GameState.event_nodes_fired.has(n):
				events += 1
		assert_eq(int(counts["events"]), events, "events counted off the same rule")
		assert_eq(int(counts["shops"]), shops, "shops counted off the same shelves")
		var line: String = GameChoiceModal.nearby_text(counts)
		if shops > 0:
			assert_true(line.contains("%d nearby shop" % shops),
				"the line under the count names the nearby shops: %s" % line)
		else:
			assert_false(line.contains("shop"), "and says nothing of shops with none: %s" % line)

func test_a_bashed_neighbour_stops_counting_as_a_connection() -> void:
	var slot: StringName = StringName(_ui._choices[0]["slot"])
	var neighbours: Array = RunGraph.neighbors(slot)
	if neighbours.is_empty():
		pass_test("this start has no neighbours to destroy")
		return
	var before: int = int(GameChoiceModal.connection_counts(slot)["total"])
	GameState.bash += 1                       # Bash is a charge, and it is spent here
	assert_true(GameLoop2.bash_game(StringName(neighbours[0])), "the neighbour is destroyed")
	assert_eq(int(GameChoiceModal.connection_counts(slot)["total"]), before - 1,
		"a destroyed game is a door that no longer opens")

# --- the source behind the connection --------------------------------------
#
# The map is a claim, and the evidence for it was only ever readable in the
# Atlas. The card carries it now, for the ONE edge the choice would walk.

func test_the_popup_names_who_inspired_whom() -> void:
	var here: GameData = Data.get_game(GameState.current_game_id)
	var slot: StringName = StringName(_ui._choices[0]["slot"])
	var there: GameData = Data.get_game(slot)
	var found: Dictionary = GameData.describe_influence(here, there)
	var modal = _ui.open_choice(0)
	var text: String = Page.text_of(modal)
	if found.is_empty():
		# An offered card is a neighbour, so this is all but unreachable — and if it
		# ever is reached, the section says nothing rather than inventing a claim.
		assert_false(text.contains("SOURCE"),
			"no edge, no source section: %s" % text)
		modal._close()
		return
	assert_true(text.contains("SOURCE"), "the section is on the card: %s" % text)
	assert_true(text.contains("%s inspired %s" % [
		(found["from"] as GameData).display_name,
		(found["to"] as GameData).display_name]),
		"and it says which way the influence ran: %s" % text)
	modal._close()

# A ROAD WHOSE GAME HAS CHANGED keeps its old proof, and says whose it is: a
# transmute (or Fracture 10's Collapse) paints a new game onto the slot, and the
# connection being walked is still the original pair's.
func test_a_transmuted_road_names_its_former_connection() -> void:
	var here: GameData = Data.get_game(GameState.current_game_id)
	var slot: StringName = StringName(_ui._choices[0]["slot"])
	var there: GameData = Data.get_game(slot)
	var found: Dictionary = GameData.describe_influence(here, there)
	if found.is_empty():
		pending("the first card is not an influence edge to describe")
		return
	var off: Array = RunGraph.off_map_ids()
	GameLoop2.transmuted[slot] = off[0]
	var modal = _ui.open_choice(0)
	var text: String = Page.text_of(modal)
	assert_true(text.contains("FORMER CONNECTION"), "the section says it is a former one: %s" % text)
	assert_true(text.contains("Previously a connection between %s and %s" % [
		here.display_name, there.display_name]), "between the original pair: %s" % text)
	assert_true(text.contains("%s is now %s" % [there.display_name,
		Data.get_game(StringName(off[0])).display_name]), "and what it became: %s" % text)
	modal._close()

func test_an_untouched_road_is_not_called_former() -> void:
	var modal = _ui.open_choice(0)
	assert_false(Page.text_of(modal).contains("FORMER CONNECTION"))
	modal._close()

func test_the_popup_shows_the_evidence_the_sheet_records() -> void:
	var here: GameData = Data.get_game(GameState.current_game_id)
	var slot: StringName = StringName(_ui._choices[0]["slot"])
	var found: Dictionary = GameData.describe_influence(here, Data.get_game(slot))
	if found.is_empty():
		pass_test("nothing connects these two — covered by the test above")
		return
	var modal = _ui.open_choice(0)
	var text: String = Page.text_of(modal)
	var source: String = String(found.get("source", "")).strip_edges()
	if source == "":
		assert_true(text.contains("No source recorded"),
			"an edge with no evidence says so plainly: %s" % text)
	elif GameData.is_openable_source(source):
		# The URL under the button, so the address itself is readable without
		# opening a browser — the same pair the Atlas's connection card draws.
		assert_true(text.contains("Open source"), "a link gets a button: %s" % text)
		# The address under it, SHORTENED — this column is 200-odd pixels wide and a
		# deep permalink printed in full wraps to four lines. The whole of it is on
		# the hover and behind the button.
		assert_true(text.contains(GameChoiceModal.short_source(source)),
			"with the address under it: %s" % text)
		assert_lt(GameChoiceModal.short_source(source).length(),
			GameChoiceModal.SOURCE_CHARS + 1, "and it is short enough to read")
	elif GameChoiceModal.proof_texture(found["from"].id, found["to"].id) != null:
		# The note pointed at the screenshot now shown above it.
		assert_false(text.contains(source),
			"a note whose evidence is on screen is not printed: %s" % text)
	else:
		assert_true(text.contains(source),
			"a note like 'game credits' is shown as written: %s" % text)
	modal._close()

# --- the proof screenshot ---------------------------------------------------
#
# The developer's own sentence, captured off the Source page. Looked up by the
# edge's two ids, so these tests stand the run on an edge that HAS one rather
# than hoping the random offering lands on it.

# A proof file read back as the connections it proves, [from, to] each:
# "slay_the_spire---tic_tactic.png" is one, "balatro-inscryption---black_jacket.ogv"
# two. [] for a file of another kind; [null] for a name that isn't ids of real
# games in the proof format (a typo the owner made by hand).
func _pairs_of(file: String, ext: String = GameChoiceModal.PROOF_EXT) -> Array:
	if not file.ends_with(ext):
		return []
	var pairs: Array = GameChoiceModal.proof_pairs(file.trim_suffix(ext))
	if pairs.is_empty():
		return [null]
	for pair in pairs:
		if Data.get_game(pair[0]) == null or Data.get_game(pair[1]) == null:
			return [null]
	return pairs

# A screenshot's first connection as [from, to]; [] and [null] as above.
func _edge_of(file: String) -> Array:
	var pairs: Array = _pairs_of(file)
	return pairs[0] if not pairs.is_empty() and pairs[0] != null else pairs

func test_a_proof_name_can_stand_for_several_connections() -> void:
	assert_eq(GameChoiceModal.proof_pairs("slay_the_spire---tic_tactic"),
		[[&"slay_the_spire", &"tic_tactic"]], "one influencer, one connection")
	assert_eq(GameChoiceModal.proof_pairs("balatro-inscryption---black_jacket"),
		[[&"balatro", &"black_jacket"], [&"inscryption", &"black_jacket"]],
		"each influencer before the three hyphens is a connection into the game after them")
	for bad in ["balatro", "balatro--black_jacket", "balatro----black_jacket",
			"-balatro---black_jacket", "balatro--inscryption---black_jacket",
			"balatro---black_jacket---hades", "Balatro---black_jacket", "balatro---black jacket"]:
		assert_eq(GameChoiceModal.proof_pairs(bad), [], "%s is not a proof's name" % bad)

func _a_captured_edge() -> Array:
	var dir := DirAccess.open(GameChoiceModal.PROOF_DIR)
	if dir == null:
		return []
	for file in dir.get_files():
		var edge: Array = _edge_of(file)
		if edge.size() == 2:
			return edge
	return []

func test_every_proof_is_named_for_a_real_connection() -> void:
	# A file named for a pair the sheet does not connect is a proof no card can
	# ever show — a renamed game, or a connection taken out of the sheet.
	var dir := DirAccess.open(GameChoiceModal.PROOF_DIR)
	if dir == null:
		pending("no proof folder yet")
		return
	var orphans: Array = []
	var seen: int = 0
	for file in dir.get_files():
		for ext in [GameChoiceModal.PROOF_EXT, GameChoiceModal.PROOF_VIDEO_EXT]:
			var pairs: Array = _pairs_of(file, ext)
			if pairs.is_empty():
				continue
			seen += 1
			for pair in pairs:
				if pair == null or not Data.get_game(pair[0]).games_influenced.has(pair[1]):
					orphans.append(file)
					break
	if seen == 0:
		pending("the proof folder is empty")
		return
	assert_eq(orphans, [], "every proof belongs to a connection on the sheet")

func test_the_card_shows_the_proof_for_the_edge_it_walks() -> void:
	var edge: Array = _a_captured_edge()
	if edge.is_empty():
		pending("no proof captured yet")
		return
	# Stand on the influencer and offer the influenced game as card 0.
	GameState.current_game_id = edge[0]
	var modal := GameChoiceModal.open(_ui, 0, {"game": Data.get_game(edge[1]), "slot": edge[1]})
	var proof: TextureRect = modal.find_child("Proof", true, false)
	assert_not_null(proof, "the source block carries the screenshot")
	assert_eq(proof.texture, GameChoiceModal.proof_texture(edge[0], edge[1]),
		"and it is this edge's, not another's")
	var frame: Control = modal.find_child("ProofFrame", true, false)
	for i in range(4):
		await get_tree().process_frame
	assert_lte(frame.custom_minimum_size.y, GameChoiceModal.PROOF_THUMB_H + 0.5,
		"a tall one is cut to a thumbnail")
	assert_lte(proof.size.x, frame.size.x + 0.5,
		"scaled to the column's width, so none of it is cut off at the side")
	assert_gte(proof.size.x / float(proof.texture.get_width()),
		minf(1.0, frame.size.x / float(proof.texture.get_width())) - 0.01,
		"and shrunk no further than that width needs")
	var source: String = String(Data.get_game(edge[0]).influence_evidence(edge[1]).get("source", ""))
	if GameData.is_openable_source(source.strip_edges()):
		assert_true(Page.text_of(modal).contains("Open source"), "with the link still under it")
	modal._close()

func test_the_proof_is_looked_up_the_way_the_sheet_runs() -> void:
	var edge: Array = _a_captured_edge()
	if edge.is_empty():
		pending("no proof captured yet")
		return
	# Standing on the INFLUENCED game and looking back at its influencer is the
	# same edge, so it shows the same proof.
	GameState.current_game_id = edge[1]
	var modal := GameChoiceModal.open(_ui, 0, {"game": Data.get_game(edge[0]), "slot": edge[0]})
	var proof: TextureRect = modal.find_child("Proof", true, false)
	assert_not_null(proof, "the edge is the same whichever end you stand on")
	modal._close()

func test_a_check_folder_note_gives_way_to_the_screenshot_it_meant() -> void:
	# The owner's own screenshots are the folder "check folder" points at, so on
	# a card that shows one the note would only read as an instruction.
	var edge: Array = []
	var note: String = ""
	var dir := DirAccess.open(GameChoiceModal.PROOF_DIR)
	if dir != null:
		for file in dir.get_files():
			var found: Array = _edge_of(file)
			if found.size() != 2:
				continue
			var from_game: GameData = Data.get_game(found[0])
			var source: String = String(from_game.influence_evidence(found[1]).get("source", "")).strip_edges()
			if source != "" and not GameData.is_openable_source(source):
				edge = found
				note = source
				break
	if edge.is_empty():
		pending("no screenshot stands on a connection sourced by a note")
		return
	GameState.current_game_id = edge[0]
	var modal := GameChoiceModal.open(_ui, 0, {"game": Data.get_game(edge[1]), "slot": edge[1]})
	assert_not_null(modal.find_child("Proof", true, false), "the screenshot is shown")
	assert_false(Page.text_of(modal).contains(note), "and the note that pointed at it is not")
	modal._close()

func test_a_connection_with_no_capture_shows_the_link_alone() -> void:
	assert_null(GameChoiceModal.proof_texture(&"no_such_game", &"nor_this_one"),
		"no file, no picture")

func test_the_proof_opens_full_size_and_any_click_puts_it_away() -> void:
	var edge: Array = _a_captured_edge()
	if edge.is_empty():
		pending("no proof captured yet")
		return
	GameState.current_game_id = edge[0]
	var modal := GameChoiceModal.open(_ui, 0, {"game": Data.get_game(edge[1]), "slot": edge[1]})
	var view: Control = modal.open_proof(GameChoiceModal.proof_texture(edge[0], edge[1]))
	assert_true(is_instance_valid(view), "the screenshot opens over the popup")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	view.gui_input.emit(click)
	assert_null(modal._proof_view, "a click anywhere closes it")
	assert_true(is_instance_valid(modal), "and only it: the popup is still open")
	modal._close()

# A PROOF SITS IN A SCROLL THAT KEEPS ITS BAR'S LANE (the test bot, 4 Dec 2026).
# The picture's height follows its width, and under SCROLL_MODE_AUTO the game
# card's column could not settle: a few pixels too tall, it grew its scrollbar,
# which (the column's minimum width counting the bar) changed its width in the
# row, which changed the picture's height, which took the bar away again — round
# and round inside ONE layout pass, until Godot's message queue ran out and the
# game crashed, on Teamfight Tactics' card at 720p. It needs a column's height to
# land within a few pixels of the limit, which is why this pins the setting that
# prevents it rather than building the coincidence; the crash was replayed from
# the run the bot kept, and is gone with RESERVE.
func test_the_columns_a_proof_sits_in_keep_the_scrollbar_lane() -> void:
	var edge: Array = _a_captured_edge()
	if edge.is_empty():
		pending("no proof captured yet")
		return
	GameState.current_game_id = edge[0]
	var modal := GameChoiceModal.open(_ui, 0, {"game": Data.get_game(edge[1]), "slot": edge[1]})
	var at: Node = modal.find_child("ProofFrame", true, false)
	while at != null and not (at is ScrollContainer):
		at = at.get_parent()
	assert_not_null(at, "the card's proof sits in a scrolling column")
	if at != null:
		assert_eq((at as ScrollContainer).vertical_scroll_mode, ScrollContainer.SCROLL_MODE_RESERVE,
			"which keeps the bar's lane")
	modal._close()
	var view = load("res://scripts/ui/MapView.gd").new()
	var card: Control = view._build_card()
	assert_eq(view._card_scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_RESERVE,
		"and so does the map's game card")
	card.free()
	view.free()

# --- proofs that are clips (tools/convert_proof_videos.py) ---------------------

# Every clip loads, has the poster the proof slot shows, and is found from EVERY
# connection its name lists: a clip named for five influences is the proof of
# all five, and a lookup that missed one would be a proof slot showing nothing.
func test_every_proof_clip_plays_for_each_connection_it_names() -> void:
	var clips: Array = []
	for f in DirAccess.get_files_at(GameChoiceModal.PROOF_DIR):
		if f.ends_with(GameChoiceModal.PROOF_VIDEO_EXT):
			clips.append(f)
	if clips.is_empty():
		pending("no proof clips yet")
		return
	for f in clips:
		var pairs: Array = GameChoiceModal.proof_pairs(f.trim_suffix(GameChoiceModal.PROOF_VIDEO_EXT))
		assert_false(pairs.is_empty(), "%s is named <id>[-<id>...]---<id>" % f)
		for pair in pairs:
			assert_eq(GameChoiceModal.proof_video_path(pair[0], pair[1]), GameChoiceModal.PROOF_DIR + f,
				"%s -> %s is proved by %s" % [pair[0], pair[1], f])
			assert_not_null(GameChoiceModal.proof_video(pair[0], pair[1]), "%s loads" % f)
			assert_not_null(GameChoiceModal.proof_poster(pair[0], pair[1]),
				"%s has its poster (tools/convert_proof_videos.py)" % f)

# A clip in the proof slot is its poster with a ▶ over it, and a click plays it
# over the popup; a click outside it puts it away.
func test_a_proof_clip_shows_a_poster_and_plays_when_clicked() -> void:
	# The LAST connection of a clip that proves several, when there is one: the
	# lookup that reaches it is the one a name built from one pair would miss.
	var edge: Array = []
	for f in DirAccess.get_files_at(GameChoiceModal.PROOF_DIR):
		var pairs: Array = _pairs_of(f, GameChoiceModal.PROOF_VIDEO_EXT)
		if not pairs.is_empty() and pairs[0] != null:
			edge = pairs.back()
			if pairs.size() > 1:
				break
	if edge.is_empty():
		pending("no proof clips yet")
		return
	var modal := GameChoiceModal.new()
	add_child_autofree(modal)
	var thumb: Control = modal._proof_thumb(edge[0], edge[1])
	assert_not_null(thumb, "a clip fills the proof slot")
	if thumb == null:
		return
	autofree(thumb)
	assert_not_null(thumb.find_child("PlayMark", true, false), "with a play mark on it")
	var art: TextureRect = thumb.find_child("Proof", true, false)
	assert_eq(art.texture, GameChoiceModal.proof_poster(edge[0], edge[1]), "showing the poster")
	var frame: Control = thumb.find_child("ProofFrame", true, false)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	frame.gui_input.emit(click)
	var view: Control = modal._proof_view
	assert_true(view != null and is_instance_valid(view), "a click opens the clip")
	if view == null:
		return
	var player: VideoStreamPlayer = view.find_child("ProofVideo", true, false)
	assert_not_null(player)
	assert_true(player.is_playing(), "playing")
	view.gui_input.emit(click)
	assert_null(modal._proof_view, "and a click outside it puts it away")

# The Amulet refuses a Bash (§7.1); any other card takes one.
func _first_bashable() -> int:
	for i in range(_ui._choices.size()):
		if not bool(_ui._choices[i]["amulet"]):
			return i
	return -1

# --- the route ladder's rungs ----------------------------------------------
#
# The ladder is half of what this popup is for, and a rung is a clipped name in a
# 150px box. "Which of these is worth walking to" cannot be answered off a name,
# so a rung opens the same card the map window opens — minus the one thing a
# preview cannot do: there is no chart on this screen to fly to.

func test_a_rung_opens_the_game_it_names() -> void:
	var modal = _ui.open_choice(0)
	var slot: StringName = _ui._choices[0]["slot"]
	assert_null(modal._node_card, "nothing is open to begin with")
	modal.open_node_card(slot, 0)
	assert_not_null(modal._node_card, "clicking a rung opens its card")
	var text: String = Page.text_of(modal._node_card)
	var game: GameData = Data.get_game(slot)
	assert_true(text.contains(game.display_name), "the card names the game")
	assert_true(text.contains("Connections"), "and says how many ways there are on")
	assert_not_null(modal._node_card.find_child("BeatenBadge", true, false),
		"and, on its cover, how often you have beaten it")

func test_a_previewed_rung_offers_nothing_only_a_map_could_do() -> void:
	var modal = _ui.open_choice(0)
	modal.open_node_card(_ui._choices[0]["slot"], 0)
	var text: String = Page.text_of(modal._node_card)
	assert_false(text.contains("star chart"),
		"there is no chart on this screen to find it on")
	assert_true(text.contains("Close"), "the card can be put away")
	assert_false(text.contains("On the road to the Amulet"),
		"and it no longer says a rung is on the road it was clicked on")
	modal.close_node_card()
	assert_null(modal._node_card, "and closing it closes only it")

# THE GAME'S STATS UNDER THE COVER, ITS LOGO BESIDE (the owner, 1 Nov 2026).
func test_the_card_puts_the_stats_under_the_cover_and_the_logo_beside() -> void:
	var modal := GameChoiceModal.open(_ui, 0, {"game": Data.get_game(&"hades"), "slot": &"hades"})
	var under: Control = modal.find_child("UnderCover", true, false)
	assert_not_null(under)
	var text := ""
	for l in under.find_children("*", "Label", true, false):
		text += (l as Label).text + "\n"
	assert_string_contains(text, "2018" if Data.get_game(&"hades").year == 2018 else str(Data.get_game(&"hades").year),
		"the year under the cover")
	assert_string_contains(text, "connection", "and its connections")
	var logos := under.get_parent().get_children().filter(func(c): return c is LogoProgress)
	assert_eq(logos.size(), 1, "the logo beside it")
	await get_tree().process_frame
	await get_tree().process_frame
	var logo: LogoProgress = logos[0]
	assert_gt(logo.size.x, float(GameChoiceModal.COVER.x), "and given the rest of the row")


# --- possible Rift Key roads on the route (owner, 5–6 Nov 2026) ------------

# Only while a key is held: without one there is no road to draw.
func test_key_roads_are_drawn_only_while_a_key_is_held() -> void:
	GameState.keys = 0
	for i in range(_ui._choices.size()):
		var modal = _ui.open_choice(i)
		assert_true((modal._ladder_cfg()["key_rifts"] as Dictionary).is_empty(),
			"no key, no key roads on card %d" % i)
		modal._close()
		await wait_frames(2)
	# ARRANGED, NOT HOPED FOR: about one random run in eight deals an opening with
	# no route past a game with an empty slot, and this test used to go Pending on
	# it. A run without one is dealt again until one has it.
	var saved_rifts: bool = Settings.rifts_enabled
	Settings.rifts_enabled = true
	GameState.keys = 1
	var found := false
	for attempt in range(25):
		for i in range(_ui._choices.size()):
			var modal = _ui.open_choice(i)
			var roads: Dictionary = modal._ladder_cfg()["key_rifts"]
			for from_id in roads:
				found = true
				for dest in roads[from_id]:
					assert_true(RunGraph.rift_key_destinations(from_id).has(dest),
						"%s is two hops from %s" % [dest, from_id])
			modal._close()
			await wait_frames(2)
		if found:
			break
		_ui = Page.build(self)
		Page.play_opening(_ui)
		GameState.keys = 1
	GameState.keys = 0
	Settings.rifts_enabled = saved_rifts
	assert_true(found, "a run with a key road was dealt within 25 tries")
