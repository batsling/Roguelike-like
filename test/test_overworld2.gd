extends GutTest

const Page := preload("res://test/helpers/run_page.gd")
const Fixtures := preload("res://test/helpers/fixtures.gd")

# Drive tests for the Overworld2 panel — the click-to-choose games-first
# overworld. It must build headless, boot a real start/amulet graph, and drive a
# run through the same public methods its cards call (pick -> report), plus the
# board verbs (bash/transmute) and the difficulty-gate boss round.

const SCENE := preload("res://scenes/redesign2/Overworld2.tscn")
const OVERWORLD := preload("res://scripts/redesign2/Overworld2.gd")

var _ui

func before_each() -> void:
	_ui = Page.build(self)    # _ready -> builds UI + rolls the choose-your-start panel
	_drop_starting_loot()
	Page.open_at_first_offering(_ui)
	# A lost run's random body (§3.2) is not what this suite is about.
	GameLoop2.lost_run_spawn_ladder = [0.0]

# THE ROSTER'S FIRST CHARACTER CARRIES LOOT NOW: Antonio starts with a Whip (his
# Starting loadout). The suite boots him by default and is written against an
# empty pack — loot at index 0, a pack "1/9", a checklist with no weapon row — so
# his loadout is taken back off here. test_weapons covers the loadout itself.
func _drop_starting_loot() -> void:
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	if ch == null or ch.starting_loot.is_empty():
		return
	GameState.loot_items = GameState.loot_items.filter(
		func(e): return not WeaponSystem.is_weapon(e))
	GameState.emit_signal("inventory_changed")

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	# The log is RUN-scope, so it goes with the run. Left standing it accumulates
	# across every test in the file and eventually hits MAX_MESSAGES, at which
	# point `add` starts popping from the front — and a test that remembers "the
	# log was N long before this happened" is then reading the wrong end of it.
	GameLog.clear()
	SaveSystem.clear_all_saves()
	SaveSystem.cancel_pending_resume()
	# The tier list is a cross-run store backed by a real file, and set_rating
	# saves — so the rating tests below would otherwise outlive themselves.
	TierList._reset_defaults()

# Tick a checklist box the way a player does (§2.1): the click, and then the
# confirm it raises. A row only resolves once Yes is pressed — and once it has,
# it is locked, so this is also the only way a test can put one in that state.
func _tick(check, page = null) -> void:
	if check == null or not is_instance_valid(check) or check.disabled:
		return
	check.button_pressed = true
	_say_yes(page if page != null else _ui)

# Answer the confirm standing over `host`, if there is one.
func _say_yes(host) -> void:
	var panel = host.get_node_or_null("Confirm")
	if panel == null:
		return
	var ok = panel.find_child("OkBtn", true, false)
	if ok != null:
		ok.pressed.emit()

# …and the other answer, for a test that only wanted the box's own behaviour.
func _say_no(host) -> void:
	var panel = host.get_node_or_null("Confirm")
	if panel != null:
		panel.dismiss()

# How many RELIC drops are waiting. Loot payouts (a grant, a relic's pay) ride the
# same queue, so a raw _drop_queue.size() does not count what these tests are
# about.
func _item_drops() -> int:
	var n: int = 0
	for d in _ui._drop_queue:
		if not (d as Dictionary).has("loot"):
			n += 1
	return n

# Take every body off the board, the way DevTools' "clear the board" does.
func _clear_board() -> void:
	_clear_board_except(0)

# The same, but leaving one body standing — for a test that wants exactly one
# follower to reason about and does not want the escort that came with it.
func _clear_board_except(keep: int) -> void:
	for entry in GameLoop2.stack.duplicate():
		var inst: int = int(entry.get("instance", 0))
		if inst != keep:
			GameLoop2.despawn(inst)

# Travel to the offered game at `index` and take its ESCORT (§7.5) straight back
# off the board.
#
# Committing to a game stands TWO bodies on the board — the game's own enemy and
# a second one rolled from the same pool. The tests that are ABOUT that say so
# and use `_ui.pick` directly; every other test here is about a verb, a panel or
# a screen, and uses this so the followers it counts are the ones it put there.
func _pick_solo(index: int) -> void:
	_pick_enemies(index)
	if GameLoop2.second_body_instance() > 0:
		GameLoop2.despawn(GameLoop2.second_body_instance())
		# …and the checklist caught up with it. The pick painted this frame, so
		# the escort's despawn is owed to the frame's end (_on_loop_changed), and
		# until then its row is still on the list: a test reading
		# `_fulfil_checks[0]` could be handed the escort, no longer on the board.
		_ui._refresh()
	_disarm_board()

# Make the body `instance` die to ONE goal hit: 1 Health, no shield.
#
# A ticked goal deals one hit (GameLoop2.fulfill), and the offering rolls a RANDOM
# enemy — some are authored with more Health (a Mysterious Tree has 3), and one of
# those takes the hit, stays standing and drops nothing. That is the game working;
# a test that expects the kill has to stand a body the kill is true of. Found by a
# stress loop: 1 run in 60 rolled the Tree.
func _one_hit(instance: int) -> void:
	var entry: Dictionary = GameLoop2.entry_for(instance)
	if entry.is_empty():
		return
	entry["health"] = 1
	entry["shield"] = 0

# Strip the abilities (§7.6) off everything standing on the board.
#
# The offering rolls a RANDOM enemy, and an ability changes what a turn of the
# board does: a Carcass lays a body, an Obscura makes two, a Cultist spends its
# turn stacking Strength instead of swinging. A screen test that counted bodies or
# expected a hit was therefore only USUALLY true — passing on the forty-odd
# ordinary enemies and failing on the handful that have one, which reads exactly
# like a flake and is not one. This file is about the SCREEN; the abilities have
# their own file (test_enemy_abilities.gd) where they are the subject.
func _disarm_board() -> void:
	for entry in GameLoop2.stack:
		entry["abilities"] = []
		# …and one goal is one kill. Mysterious Tree is authored at Health 3, so
		# the one random offering in ~60 that stood it left a met goal's body
		# standing (stunned, §7.2) and a test counting bodies one over. Bosses keep
		# theirs: their phases are what a boss IS.
		var e: GoalEnemyData = entry.get("enemy")
		if e != null and not e.is_boss():
			entry["health"] = 1
			entry["max_health"] = 1
	_plain_goals()

# …and strip the two things the `goals` sheet now says about a goal (§7.7), for
# exactly the same reason as the abilities above.
#
# A goal is authored with a `Ticked` and a `Count`, and both change what ticking
# its row DOES. 14 of the 111 bodies are `game beaten` — their box arms instead of
# resolving, and nothing happens until the report — and 7 are counted, drawn as a
# `+` counter with no box to press at all. The offering rolls a RANDOM body, so a
# screen test that ticked `_fulfil_checks[0]` and expected a resolution was true
# on four bodies in five and false on the rest: the same only-usually-true
# assertion the abilities used to be, and it reads exactly like a flake.
#
# The resource is DUPLICATED rather than edited. `entry["enemy"]` is the shared
# GoalEnemyData that `Data` handed out, and writing to it would leave every later
# test in the run looking at a roster this one quietly rewrote.
#
# Tests that are ABOUT the two modes arrange them on purpose (`_make_front_body`),
# which is what this file's counted / game-beaten tests do.
func _plain_goals() -> void:
	var changed := false
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry.get("enemy")
		if e == null or (not e.settled_by_beating() and not e.is_counted()):
			continue
		var plain: GoalEnemyData = e.duplicate() as GoalEnemyData
		plain.ticked = GoalEnemyData.TICK_ANY_TIME
		plain.goal_count = 0
		entry["enemy"] = plain
		entry["progress"] = 0
		changed = true
	# The report step was built from the bodies as they were, so a mode stripped
	# after it went up has to be redrawn — otherwise the list still holds the
	# counter (or the armed box) this just took away.
	if changed and _ui != null and is_instance_valid(_ui) \
			and _ui._phase == OVERWORLD.Phase.PLAYING and not _ui._chosen.is_empty():
		_ui._populate_play_panel()

# Wait for the board's resolve playback to hand the screen back, however long it
# runs. NOT a fixed sleep: a playback is one beat per TURN, and a beat is
# FX_ATTACK_TIME + FX_SLIDE_TIME = 0.89s. A report is no turn any more (§7.4) but
# still plays back whatever moved — a lane its end-of-game spawn shoved, a
# Predatory Scent hunt — so the ceiling stays generous.
func _playback_done() -> void:
	await wait_until(func(): return not _ui._resolving, 5.0)

# Stand a harmless 1x1 body on every free cell of the BACK column, so the next
# spawn has to SHOVE a lane to land (§7.3) — which is what gives a report a
# playback to watch now that handing a game in moves nobody on its own.
func _pack_the_back_column() -> void:
	var cols: int = GameLoop2.grid_cols()
	var taken: Dictionary = GameLoop2.occupancy()
	for row in range(GameLoop2.grid_rows()):
		if taken.has(Vector2i(cols, row)):
			continue
		var e := GoalEnemyData.new()
		e.id = &"synthetic"
		e.display_name = "Synthetic"
		e.goal = "Beat it"
		e.health = 1
		e.damage = 0
		GameLoop2.summon(e, Vector2i(cols, row))

# Re-boot the run on a specific character and play out its opening, so a test that
# needs a particular level-up / loadout lands where before_each does.
func _reboot(character_id: StringName) -> void:
	_ui.start_run(character_id)
	Page.open_at_first_offering(_ui)

# Hold the ladder away from a band boundary, so the next few spawns cannot be
# the every-third-spawn capstone (§19.6).
#
# Tests that COUNT BODIES need this. A capstone is a real extra body standing on
# the board, so without it the count depends on how many games the test happened
# to play before the one it is about — which reads as a flake and is not one.
# Tests that are ABOUT the capstone arrange the opposite (`_force_boss_due`).
#
# Zero rather than some offset: it buys GAMES_PER_TIER - 1 quiet spawns, which is
# every counting test in this file, and it says plainly that the ladder is being
# parked rather than nudged.
func _quiet_ladder() -> void:
	GameState.spawn_events = 0

# USE THIS, NOT `Fixtures.shut_failure_tap()` + `report(false)`, whenever a test counts
# or follows bodies across a miss: eleven tests paired those two, and each failed
# about one run in fifty on the road's own spawn (§19.5).
#
# A SETUP REPORT THAT STANDS NOBODY UP AT ALL. Shutting the tap only waives the
# +1; near the Amulet the road still stands its own 1 or 2 up (§7.4), so a test
# that counts bodies across a report would read a count off where the random
# graph happened to put the run. The Amulet is parked for the length of the
# report — no route to it reads as the calmest band — and put back after.
func _quiet_report() -> void:
	Fixtures.shut_failure_tap()
	var amulet: StringName = GameState.amulet_game_id
	GameState.amulet_game_id = &""
	_ui.report(false)
	GameState.amulet_game_id = amulet

# Pick a card. It forced the node's KIND to Enemies first while §19 dealt kinds
# that stood fewer bodies; every game but the Amulet stands two since §19.10.
func _pick_enemies(idx: int = 0) -> void:
	_ui.pick(idx)

func test_boots_a_run_with_a_graph_and_choices() -> void:
	assert_false(GameLoop2.run_over, "a fresh run is live")
	assert_ne(String(GameState.current_game_id), "", "player placed on a start game")
	assert_ne(String(GameState.amulet_game_id), "", "an amulet was picked")
	assert_gt(_ui._choices.size(), 0, "the start's neighbours are offered as choices")

# --- what a game puts on the board (§19.10) ----------------------------------
#
# Every game stands two bodies, and the Amulet its boss alone. The node kinds that
# stood one or none (§19.1) are retired. Disarmed, because an ability can add a
# body on the board's own turn and the subject here is what the COMMIT stood up.

func _pick_as(idx: int = 0) -> GameData:
	var game: GameData = _ui._choices[idx]["game"]
	_ui.pick(idx)
	_disarm_board()
	return game


func test_booting_a_run_opens_no_shop_anywhere() -> void:
	assert_true(ShopSystem.shop_nodes().is_empty(),
		"a shop is opened by the player off the bar, never dealt (§19.10)")


func test_a_game_stands_two_bodies() -> void:
	_pick_as()
	assert_eq(GameLoop2.stack_size(), 2,
		"the game's own enemy and one beside it")


# THE AMULET STANDS ITS BOSS ALONE, and the card shows the boss that walks on.
# Arranged by making the first card's slot the Amulet, so the question does not
# wait on the run reaching it.
func test_the_amulet_stands_the_boss_its_card_shows_and_nothing_beside_it() -> void:
	var slot: StringName = StringName(_ui._choices[0]["slot"])
	GameState.amulet_game_id = slot
	_ui._slot_enemies.clear()
	_ui._build_choices()
	var idx := -1
	for i in range(_ui._choices.size()):
		if StringName(_ui._choices[i]["slot"]) == slot:
			idx = i
	assert_gte(idx, 0, "the card is still on the table")
	var shown: GoalEnemyData = _ui._choices[idx]["enemy"]
	if shown == null or not shown.is_boss():
		pending("no boss in the roster for this type/tier; the card falls back to an enemy")
		return
	_ui.pick(idx)
	_disarm_board()
	var landed: GoalEnemyData = GameLoop2.arrival().get("enemy")
	assert_eq(landed.id if landed != null else &"", shown.id,
		"the body on the board is the one the card showed")
	assert_eq(GameLoop2.arrivals.size(), 1, "and it walked on alone")


func test_a_game_is_still_a_game_you_go_and_play() -> void:
	var played_before: int = GameState.games_played
	var game: GameData = _pick_as()
	assert_true(GameLoop2.game_in_play, "the game is in play")
	assert_eq(GameState.current_game_id, game.id, "the run travelled to it")
	_ui.report(false)
	assert_eq(GameState.games_played, played_before + 1, "it counts as a game played")


# No game raises an event on ARRIVAL since the Event node went (§19.10); every game
# still rolls one at its report.
func test_nothing_is_raised_on_arrival() -> void:
	_pick_as()
	assert_null(_ui._event_modal, "an event waits for the game to be reported")


# --- difficulty is a consequence (§19.6) ------------------------------------
#
# The tier reads `spawn_events`, not `games_played`: one per arrival that landed
# bodies, one per failure spawn.

func test_an_arrival_is_one_spawn_event() -> void:
	var before: int = GameState.spawn_events
	_pick_as()
	assert_eq(GameState.spawn_events, before + 1, "one event, however many bodies walked on")


func test_a_scramble_does_not_buy_its_way_up_the_ladder() -> void:
	_pick_as()
	GameState.scramble = 1
	var before: int = GameState.spawn_events
	if GameLoop2.scramble() == null:
		pending("nothing else in the bucket to scramble into")
		return
	assert_eq(GameState.spawn_events, before,
		"a Scramble supersedes what arrived; it is not a fresh arrival")


# The board grows AT the spawn rather than waiting for the report, because the
# tier is what sized that spawn's arrivals — see GameLoop2.note_spawn_event.
func test_crossing_a_tier_on_arrival_grows_the_board_there_and_then() -> void:
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	GameLoop2.sync_grid_bounds()
	var cols_before: int = GameLoop2.grid_cols()
	_pick_as()
	assert_eq(GameState.spawn_events, RunDifficulty.GAMES_PER_TIER,
		"the arrival crossed the band")
	assert_eq(GameLoop2.grid_cols(), cols_before + 1,
		"and the column is there already, under the bodies that just walked on")

func test_each_choice_has_a_game_and_a_previewable_enemy() -> void:
	for c in _ui._choices:
		assert_true(c["game"] is GameData, "choice carries a real game")
		assert_true(c["enemy"] is GoalEnemyData, "choice pre-rolled an enemy for hover")

func test_pick_then_report_advances_the_loop() -> void:
	var target: StringName = _ui._choices[0]["game"].id
	_pick_enemies(0)
	# Disarmed: this counts BODIES, and since §7.6 a spawner ability can add one on
	# the board's own turn. "The enemy and its escort" is a claim about what the
	# loop leaves behind, not about what an ability did while it ran.
	_disarm_board()
	assert_true(GameLoop2.has_arrivals(), "picking spawns the enemy")
	assert_eq(GameState.current_game_id, target, "player travelled to the picked game")
	var gp_before: int = GameState.games_played
	_quiet_report()             # miss -> the enemy stacks and follows
	assert_eq(GameState.games_played, gp_before + 1, "the game counts as played")
	assert_eq(GameLoop2.stack_size(), 2,
		"a missed goal leaves the game's enemy AND the escort that spawned with it")
	assert_gt(_ui._choices.size(), 0, "a fresh offering is drawn from the new position")

# A game played perfectly still leaves the escort (§7.5): the goal answered for
# the game's OWN enemy, and the escort's goal is a debt for a later game.
func test_report_goal_met_defeats_and_drops() -> void:
	_pick_enemies(0)
	# Disarmed: the count is the subject, and a spawner adding a body — or a Split
	# leaving two where the defeated one stood — makes it 2 for a reason this test
	# is not about.
	_disarm_board()
	# A BOSS pays a chest of its own on top of the win's (GameLoop2.claim_chests),
	# and the random offering sometimes stands one: read which it is up front.
	# THE BAND RESTARTS, so the end-of-game spawn cannot be the every-third
	# CAPSTONE (§19.6): that boss lands on top of the road's bodies and is not
	# counted in `end_spawns`, so it read as one body too many.
	GameState.spawn_events = 0
	var landed: Dictionary = GameLoop2.arrival()
	var boss: bool = not landed.is_empty() and (landed["enemy"] as GoalEnemyData).is_boss()
	Page.report_beat(_ui)              # met -> defeat + a drop to be asked about
	# THE ROAD CAN STAND BODIES UP AT THE END OF ANY GAME (§19.5, `pressure()`),
	# kill or no kill — usually none this early, but it rides the random road. Both
	# of these used to be asserted as exactly 1 and failed about one run in ten.
	var spawned: int = int(GameLoop2.last_result.get("end_spawns", 0))
	assert_eq(GameLoop2.stack_size(), 1 + spawned,
		"a met goal still leaves the escort standing (plus what the road stood up)")
	# The drop is already ON the haul screen: the resolve lands instantly out in
	# the wilds now (§7.4), and landing is what hands the queue over.
	_ui._end_resolve()
	assert_not_null(_ui._post_screen, "the report ended on the haul screen")
	assert_eq(_ui._post_screen.chests_waiting(), 2 if boss else 1,
		"carrying the kill's chest on its table (and a boss's own, if it was one)")
	Page.leave_post_game(_ui)

# An enemy kill ASKS whether you want what fell off it (§8): the item at full
# size, Take or Leave, no tray to notice later. What changed is WHERE it asks —
# a chest is a section of the screen the game ends on (PostCombatScreen) rather
# than a popup of its own, so the relic, the loot and the numbers are read as the
# one haul they are. Taking it still adds the item and clears the drop.
func test_defeat_drop_is_asked_about_on_the_screen_the_game_ends_on() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	assert_null(_ui._drop_modal,
		"the kill does NOT open a modal of its own over the board")
	_ui._end_resolve()                           # the board finishes its playback
	var screen = _ui._post_screen
	assert_not_null(screen, "the report ends on the haul screen")
	if screen == null:
		return
	var chest = screen.chest()
	assert_not_null(chest, "with the kill's chest on it")
	if chest == null:
		return
	# No RewardScreen is opened for an enemy drop.
	var found: RewardScreen = null
	for c in _ui.get_children():
		if c is RewardScreen:
			found = c
			break
	assert_null(found, "enemy drops ask on the haul screen, not a RewardScreen")
	var inv_before: int = GameState.inventory.size()
	chest.take()                                 # click Take it
	# THIS chest, not "no chest": a relic can bank another one the moment it is
	# picked up (a level-up it pays for, say), and that lands on this same screen
	# (PostCombatScreen.add_chest) — so "nothing left to answer" was only usually
	# true, and failed on the relics that pay out.
	assert_true(not is_instance_valid(chest) or chest.answered_already(),
		"the chest was answered")
	assert_ne(screen.chest(), chest, "and it is not the one still asking")
	assert_eq(GameState.inventory.size(), inv_before + 1, "taking it adds the item")
	# A token per STACK: a chest can repeat a relic already carried, and identical
	# copies share a tile (PackStrip.stacks).
	assert_eq(_ui._items_box.get_child_count(), PackStrip.stacks(GameState.inventory).size(),
		"and the pack strip above the board holds a token for it")
	Page.leave_post_game(_ui)

# The drops used to be pumped onto the screen on the next idle frame, in the
# middle of the resolve animation — the one place the run's consequences are ever
# SHOWN — so the player answered "do you want this relic" over the top of the blow
# that had just taken Health off them. Nothing a report drops opens while the
# board is still moving.
#
# Asserted against the RULE rather than against the clock. How long a playback
# runs depends on what was on the board (an empty one animates nothing at all),
# so waiting a fixed number of frames and looking tests the tween's length, not
# the guard. `_resolving` is the whole condition `_pump_drops` spends, so the page
# is put in that state and asked to pump — both ways round.
func test_a_report_asks_nothing_while_the_board_is_still_moving() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()                           # land the playback, so the test owns the flag
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)
	_ui._resolving = true                        # as it is between a report and its playback
	_ui._drop_queue.append({"item": Data.reward_item2_pool_of(0)[0]})
	_ui._pump_drops()
	await wait_frames(2)
	assert_null(_ui._drop_modal,
		"nothing opens over the strike-and-advance a report is still playing")
	assert_eq(_ui._drop_queue.size(), 1, "the haul waits behind it")
	_ui._resolving = false
	_ui._pump_drops()
	await wait_frames(2)
	assert_not_null(_ui._drop_modal,
		"and the same queue pumps the moment the board is not moving")
	if _ui._drop_modal != null:
		_ui._drop_modal.leave()

# …and the whole queue goes to the haul screen when the playback does land, so
# nothing is left behind on the page to open afterwards.
func test_the_playback_landing_hands_the_whole_queue_to_the_haul_screen() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	# The playback can be instantaneous now — out in the wilds a report hands the
	# board no turns at all (§7.4), so there may be nothing to animate and
	# _end_resolve has already run. Either way the promise is the same: the queue
	# ends up on the screen and nothing is left on the page behind it.
	_ui._end_resolve()
	assert_not_null(_ui._post_screen, "the haul screen took it")
	assert_gt(_ui._post_screen.chests_waiting(), 0, "the report's drop is on it")
	assert_eq(_ui._drop_queue.size(), 0, "and the page's queue is empty behind it")
	assert_null(_ui._drop_modal, "with no modal left over to open on top of it")
	Page.leave_post_game(_ui)

# A payout that does NOT arrive with a report still asks for itself, immediately,
# on its own modal: GameState.offer_loot fires from EffectSystem, so an item, an
# event or a machine can hand loot over at any moment and there is no haul screen
# for it to be a section of.
func test_an_out_of_band_payout_still_opens_its_own_modal() -> void:
	_ui._drop_queue.clear()
	GameState.offer_loot("loot", 1)
	await wait_frames(2)
	assert_not_null(_ui._drop_modal, "the offer asked on the spot")
	if _ui._drop_modal != null:
		_ui._drop_modal.leave()

# …and it asks in the MIDDLE of the room it has. The modal is built with a width
# and no height so it can size to whatever the relic needs, and a panel centred
# while it was still empty put its TOP at the middle of the page: everything it
# then grew hung below that, so the card the player is being asked about opened
# against the bottom edge with its art off it.
#
# "The room it has" is the screen MINUS the run's pinned header bar
# (ModalScaffold.reserved_top): the bar is opaque and drawn over every modal, so a
# modal centred on the whole screen loses its top row to it.
func test_the_drop_asks_in_the_middle_of_the_screen() -> void:
	# An OUT-OF-BAND chest, since that is the one that is still a modal: a chest
	# that arrives with a report is a section of the haul screen and is centred by
	# that screen's layout rather than by ModalScaffold.
	var modal := ItemDropModal.open(_ui, Data.reward_item2_pool_of(0)[0])
	await wait_frames(4)
	assert_not_null(modal, "the chest asked about itself")
	if modal == null:
		return
	var panel: Control = null
	for child in modal.get_children():
		if child is PanelContainer:
			panel = child
			break
	assert_not_null(panel, "the question is on a panel")
	assert_gt(panel.size.y, 0.0, "which has grown to fit the relic")
	var screen: Vector2 = modal.get_viewport_rect().size
	var bar: float = ModalScaffold.reserved_top
	assert_gt(bar, 0.0, "the run's header bar is standing on the top of the screen")
	var centre: Vector2 = panel.get_global_rect().get_center()
	assert_almost_eq(centre.y, bar + (screen.y - bar) * 0.5, 2.0,
		"the panel's MIDDLE sits on the middle of the room under the header bar")
	assert_gt(panel.get_global_rect().position.y, bar - 1.0,
		"and its top edge clears the bar entirely")
	assert_almost_eq(centre.x, screen.x * 0.5, 2.0, "and across, too")
	modal.leave()

func test_leaving_a_drop_discards_it() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var chest = _ui._post_screen.chest()
	assert_not_null(chest)
	if chest == null:
		return
	var inv_before: int = GameState.inventory.size()
	chest.leave()                                # what walking off it does
	# THE CHEST LEFT is what was cleared — not necessarily every chest. The haul
	# screen shows all of a report's chests at once and `chest()` answers the first
	# one still open, so a report that ALSO paid a chest another way (a checklist
	# goal whose reward is "+1 Small Chest", which the random run sometimes rolls)
	# hands back that second one here. Asserting null made this fail about one full
	# run in several, for a screen that was behaving exactly as designed.
	assert_true(chest.answered_already(), "the drop was cleared")
	assert_false(_ui._post_screen._live_chests().has(chest), "and is no longer offered")
	assert_eq(GameState.inventory.size(), inv_before, "leaving it keeps the inventory unchanged")
	Page.leave_post_game(_ui)

# Two kills in one report ask twice, one after the other, rather than stacking
# two chests side by side: a chest is "which one of these", and two of those
# wearing one answer is not a question anybody can read. They queue INSIDE the
# haul screen now, with the loot and the numbers on it the whole time.
func test_drops_are_asked_about_one_at_a_time() -> void:
	_pick_enemies(0)
	# Queued before the report, which is when the whole queue is handed over — the
	# resolve can land instantly now (§7.4).
	_ui._drop_queue.append({"item": Data.reward_item2_pool_of(0)[0]})
	# A BOSS in the random offering pays a chest of its own (claim_chests), making
	# three where this counts two — read it up front rather than hope it is not.
	var landed: Dictionary = GameLoop2.arrival()
	var extra: int = 1 if not landed.is_empty() \
		and (landed["enemy"] as GoalEnemyData).is_boss() else 0
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen = _ui._post_screen
	assert_not_null(screen, "the haul screen took both")
	if screen == null:
		return
	var first = screen.chest()
	assert_not_null(first, "the first chest is the question in front of you")
	if first == null:
		return
	assert_eq(screen.chests_waiting(), 1 + extra, "the second is queued behind it")
	first.leave()
	assert_not_null(screen.chest(), "and comes up once the first is answered")
	assert_eq(screen.chests_waiting(), extra)
	Page.leave_post_game(_ui)

func test_fulfilling_a_follower_goal_defeats_and_drops_it() -> void:
	# Miss a goal so an enemy follows, then on the next game tick its fulfilment
	# checkbox: it should be defeated (and drop) before it can hit (§2).
	# The ladder is parked first: this counts bodies across two games, and the
	# third spawn event of a run lands a capstone boss on top of them (§19.6).
	_quiet_ladder()
	_pick_enemies(0)
	# DISARMED BEFORE THE MISS. This test counts bodies on the board across two
	# reports, and a report is the enemies' turn: a spawner ability (Carcass lays
	# one, Obscura makes two) puts a THIRD body on the stack and the counts below
	# are then wrong on the handful of enemies that have one — which reads exactly
	# like a flake and is not one. Abilities are test_enemy_abilities.gd's subject.
	_disarm_board()
	_quiet_report()
	# Two followers: the game's own enemy and its escort (§7.5). The escort is taken
	# off so this test is about ONE follower being fulfilled, which is what it is
	# checking — the escort's own rules are in test_gameloop2.gd.
	assert_eq(GameLoop2.stack_size(), 2, "a missed goal leaves a follower and its escort")
	_clear_board_except(int(GameLoop2.stack[0].get("instance", 0)))
	var hp_before: int = GameState.hp
	GameLoop2.drops.clear()
	_pick_enemies(0)                                  # play another game
	_disarm_board()
	# THREE rows: the old follower, and both bodies this game walked on. The
	# advertised one used to be missing from this list — it had the Goal box
	# instead — and it is an ordinary row now (GameLoop2.arrivals).
	assert_eq(_bodies_listed(), 3,
		"the old follower is offered for fulfilment, and so is this game's pair")
	# Ticked and CONFIRMED, so the follower is cleared on the spot (§2.1); the
	# report below is the miss on the game in play and nothing else.
	_one_hit(int(_ui._fulfil_checks[0]["instance"]))
	_tick(_ui._fulfil_checks[0]["check"])
	# The drop is LOOT now, and it lands on the board the moment the row resolves
	# (§8.2) rather than waiting for a report — which is the point of ticking early.
	assert_false(GameLoop2.drop_cells().is_empty(),
		"the fulfilled follower dropped its loot where it fell")
	Fixtures.shut_failure_tap()
	_quiet_report()                              # miss current, but fulfil the follower
	assert_eq(GameState.hp, hp_before, "fulfilling it before it hit means no damage")
	# The old follower is gone; what stands is this game's own pair.
	assert_eq(GameLoop2.stack_size(), 2, "old follower gone; this game's enemy and escort stacked")

# --- battlefield interaction (click-to-inspect + combat verbs) -------------
#
# The board is a BattlefieldView mounted by the overworld (_ui._board): clicks and
# the combat toolbar live there, while the inspect card it asks for is opened by
# the overworld, which owns the Push / Bomb charges.

# READING THE BOARD IS ALWAYS AVAILABLE. A click with nothing armed opens the
# body's card and does nothing else — it used to also SELECT, leaving a target the
# verbs would later aim at from a distance, which meant the board tracked the last
# thing clicked as if it were a decision.
func test_clicking_an_enemy_opens_its_card_and_selects_nothing() -> void:
	_pick_enemies(0)
	_ui.report(false)                              # an enemy now follows
	var entry: Dictionary = GameLoop2.stack[0]
	var inst: int = int(entry["instance"])
	_ui._board.click_enemy(inst, entry, int(entry["col"]))
	assert_eq(_ui._board.push_target, 0, "nothing is armed, so nothing is aimed")
	assert_not_null(_ui._info_popup, "its info card opened")
	_ui._close_enemy_info()
	assert_null(_ui._info_popup, "the card closes")

# THE BODY THAT ARRIVED WITH THIS GAME IS TARGETABLE LIKE EVERY OTHER.
#
# It used to be the one exemption on the board: the enemy of the game in play
# could be read but not selected, pushed or bombed, because it was that game's
# own and shoving it would have answered the game just committed to. Nothing is a
# game's own enemy now (GameLoop2.arrivals).
func test_the_body_that_just_arrived_is_targetable_like_any_other() -> void:
	_pick_enemies(0)
	var landed: Dictionary = GameLoop2.arrival()
	var inst: int = int(landed["instance"])
	_ui._board.click_enemy(inst, landed, GameLoop2.offgrid_col())
	assert_not_null(_ui._info_popup, "its card opens like any other body's")
	_ui._close_enemy_info()
	assert_true(_ui._board.armed_targets().is_empty(), "nothing armed, nothing lit")
	GameState.bombs = 1
	_ui._board.begin_bomb()
	assert_true(_ui._board.armed_targets().has(inst),
		"and an armed bomb lights it up with the rest")
	_ui._board.cancel_bomb()

# --- aiming at the ground (§17) ---------------------------------------------
#
# Two verbs are pointed at a SQUARE rather than at a body: the Bomb, which may be
# spent anywhere on the board, and a tile-aimed item (Red Candle), which may be
# spent inside the columns it authored. Both light their legal squares up, and the
# lit set IS the rule — the board accepts a click on exactly what it drew.

func test_an_armed_bomb_lights_up_every_square_of_the_board() -> void:
	GameState.bombs = 1
	_pick_enemies(0)
	_ui.report(false)
	assert_true(_ui._board.target_cells().is_empty(), "nothing armed, no ground lit")
	_ui._board.begin_bomb()
	assert_eq(_ui._board.target_cells().size(),
		GameLoop2.grid_cols() * GameLoop2.grid_rows(),
		"an armed bomb can be pointed at any square, not only at the bodies")
	_ui._board.cancel_bomb()

func test_a_bomb_can_be_spent_on_empty_ground() -> void:
	# The point of it: with Hot Bombs this is how fire is laid in front of the
	# stack, and the charge is spent on the square whether or not anybody is on it.
	_pick_enemies(0)
	_ui.report(false)
	GameState.bombs = 1
	var empty: Array = GameLoop2.empty_cells()
	assert_false(empty.is_empty(), "the board has bare ground on it")
	_ui._board.begin_bomb()
	_ui._board._click_cell(empty[0])
	assert_eq(GameState.bombs, 0, "the charge went")
	assert_false(_ui._board.bomb_mode, "and the verb disarmed itself")

func test_a_bomb_clicked_on_an_occupied_square_still_hits_that_body() -> void:
	# The two are one press to the player, so an occupied square routes through the
	# body-aimed path — which is the only one that carries the target into the
	# blast (a boss's immunity, Sticky Bombs' stun, the bomb_used trigger).
	_pick_enemies(0)
	_quiet_report()
	# NOT A BOSS. A boss shrugs a bomb off (the immunity above), so when the random
	# offering stood one — a Banshee, about one run in seven — the blast rightly did
	# nothing and this failed on a rule it is not about. The routing is the subject,
	# so a plain one-cell body stands here.
	if (GameLoop2.stack[0]["enemy"] as GoalEnemyData).is_boss():
		_make_front_body(&"monkey")
	var entry: Dictionary = GameLoop2.stack[0]
	# Stood on a known square rather than wherever the walk left it: a body out in
	# the overflow lane fills no cells, and this test is about the ones that do.
	entry["col"] = 2
	entry["row"] = 0
	var inst: int = int(entry["instance"])
	var cell: Vector2i = GameLoop2.entry_cells(entry)[0]
	GameState.bombs = 1
	var hp_before: int = int(entry.get("health", 0))
	_ui._board.begin_bomb()
	_ui._board._click_cell(cell)
	assert_eq(GameState.bombs, 0, "one charge, either way")
	var after: Dictionary = GameLoop2.entry_for(inst)
	assert_true(after.is_empty() or int(after.get("health", 0)) < hp_before,
		"and the body standing there took the blast")

func test_the_lit_squares_are_drawn_where_the_rule_says() -> void:
	# The highlight is BUILT, not just computed: it used to be drawn with flat
	# Buttons, which skip their stylebox entirely, so the picker was a set of
	# invisible squares that were legal to click and impossible to see.
	GameState.bombs = 1
	_pick_enemies(0)
	_ui.report(false)
	_ui._board.begin_bomb()
	_ui._board.refresh()
	var lit: int = 0
	for c in _ui._board._arrow_layer.get_children():
		if c is Button and not (c as Button).flat:
			lit += 1
	assert_eq(lit, _ui._board.target_cells().size(),
		"one visible button per legal square")
	_ui._board.cancel_bomb()

# Push is ARMED first and AIMED second, so the button gates on the charge alone —
# "select an enemy" is what the mode is for, not a precondition of entering it.
func test_toolbar_push_needs_a_charge_not_a_target() -> void:
	GameState.push = 1
	_pick_enemies(0)
	_ui.report(false)
	_ui._board.refresh_toolbar()
	assert_false(_ui._board.push_btn.disabled, "a charge and no target -> Push can be armed")
	assert_true(_ui._board.push_btn.visible, "and it is drawn under the portrait")
	GameState.push = 0
	_ui._board.refresh_toolbar()
	assert_true(_ui._board.push_btn.disabled, "no charge -> Push is unavailable")
	assert_false(_ui._board.push_btn.visible, "and a verb with nothing left is not drawn at all")

# The flow reads "press Push, then say who". Reading a card beforehand leaves
# nothing behind for the verb to find, so arming starts from a clean aim however
# much of the board the player has been clicking through.
func test_arming_push_starts_unaimed_and_disarms_on_cancel() -> void:
	GameState.push = 1
	_pick_enemies(0)
	_ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	_ui._board.click_enemy(int(entry["instance"]), entry, int(entry["col"]))
	_ui._close_enemy_info()
	_ui._board.begin_push()
	assert_true(_ui._board.push_mode, "the verb is armed")
	assert_eq(_ui._board.push_target, 0, "and nothing is aimed at yet")
	assert_true(_ui._board.push_face_text().contains("✕"),
		"the button becomes the way out: %s" % _ui._board.push_face_text())
	_ui._board.cancel_push()
	assert_false(_ui._board.push_mode, "cancel disarms it")
	assert_eq(GameState.push, 1, "and nothing was spent on arming or cancelling")

# Aiming draws one arrow per LEGAL direction and no others — a follower on the
# spawn column has nothing behind it, so it never gets a back arrow.
func test_aiming_a_push_draws_an_arrow_per_legal_direction() -> void:
	GameState.push = 1
	_pick_enemies(0)
	_ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	var inst: int = int(entry["instance"])
	# The end of the game stands bodies up at the back column (§19.5), and one can
	# land right in front of this one and block "forward". Only this body is the
	# subject, so the rest go.
	for other in GameLoop2.stack.duplicate():
		if int(other["instance"]) != inst:
			GameLoop2.despawn(int(other["instance"]))
	# It spawned on the back column and then walked a step during its own game
	# (§7.2); park it back against the edge, which is the case this test is about.
	entry["col"] = GameLoop2.spawn_col()
	assert_eq(int(entry["col"]), GameLoop2.spawn_col(), "it is against the back edge")
	_ui._board.refresh()
	_ui._board.begin_push()
	_ui._board.click_enemy(inst, entry, int(entry["col"]))
	assert_eq(_ui._board.push_target, inst, "the click aims rather than inspects")
	assert_null(_ui._info_popup, "so no info card covers the arrows")
	var dirs: Array = []
	for a in _ui._board._arrow_layer.get_children():
		if a.has_meta("push_dir"):
			dirs.append(a.get_meta("push_dir"))
	assert_eq(dirs.size(), GameLoop2.push_directions(inst).size(),
		"one arrow per direction the rules allow")
	assert_false(dirs.has(GameLoop2.PUSH_BACK),
		"and none for the back edge it is already against")
	assert_true(dirs.has(GameLoop2.PUSH_FORWARD), "forward is offered")

# Pressing an arrow is the only thing that spends the charge, and it moves the
# body the way the arrow points.
func test_the_arrow_spends_the_charge_and_moves_the_enemy() -> void:
	GameState.push = 1
	_pick_enemies(0)
	# Disarmed, as a screen test should be (CLAUDE.md): a body's own turn in the
	# report below can move bodies or add one in front of this one.
	_disarm_board()
	_ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	var inst: int = int(entry["instance"])
	var at := Vector2i(int(entry["col"]), int(entry["row"]))
	_ui._board.begin_push()
	_ui._board.click_enemy(inst, entry, at.x)
	# ANY ARROW THE RULES ALLOW, forward when it is one of them. This is about the
	# press — it spends the charge and moves the body the way it points — not about
	# which way happens to be open; it used to insist on forward, which failed once
	# in a full run with nothing to press. If no arrow is drawn at all, the message
	# says why, so the next one explains itself.
	var arrows: Dictionary = {}
	for a in _ui._board._arrow_layer.get_children():
		if a.has_meta("push_dir"):
			arrows[a.get_meta("push_dir")] = a
	assert_false(arrows.is_empty(), "an arrow is there to press (push_mode=%s charges=%d target=%d legal=%s)"
		% [_ui._board.push_mode, GameState.push, _ui._board.push_target,
			str(GameLoop2.push_directions(inst))])
	if arrows.is_empty():
		return
	var dir: Vector2i = GameLoop2.PUSH_FORWARD if arrows.has(GameLoop2.PUSH_FORWARD) \
		else arrows.keys()[0]
	(arrows[dir] as Button).pressed.emit()
	assert_eq(GameState.push, 0, "the charge is spent by the ARROW, not by arming")
	var moved: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(Vector2i(int(moved["col"]), int(moved["row"])), at + dir,
		"and it moved the way the arrow pointed")
	assert_false(_ui._board.push_mode, "one press of Push spends at most one charge")

# --- the bomb is armed and aimed too ---------------------------------------
#
# It used to fire the instant its button was pressed, at whatever body had last
# been clicked — routinely one clicked several turns earlier to read its card, so
# the charge went into an enemy the player was not looking at. Nothing is tracked
# between clicks now, so there is nothing left over to fire at.

func test_arming_the_bomb_starts_unaimed_and_spends_nothing() -> void:
	GameState.bombs = 1
	_pick_enemies(0)
	_ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	_ui._board.click_enemy(int(entry["instance"]), entry, int(entry["col"]))
	_ui._close_enemy_info()
	_ui._board.begin_bomb()
	assert_true(_ui._board.bomb_mode, "the verb is armed")
	assert_eq(_ui._board.push_target, 0,
		"and the body left over from reading a card is NOT the target")
	assert_eq(GameState.bombs, 1, "arming spends nothing")
	assert_true(_ui._board.bomb_btn.text.contains("✕"),
		"the button becomes the way out: %s" % _ui._board.bomb_btn.text)
	_ui._board.cancel_bomb()
	assert_false(_ui._board.bomb_mode, "cancel disarms it")
	assert_eq(GameState.bombs, 1, "and still spends nothing")

# The instruction is the BOARD, not a line of text: arming lights every body the
# verb could land on, and the toolbar stops telling you to click one.
func test_arming_lights_the_bodies_it_could_land_on() -> void:
	GameState.bombs = 1
	_pick_enemies(0)
	_ui.report(false)
	var inst: int = int(GameLoop2.stack[0]["instance"])
	assert_true(_ui._board.armed_targets().is_empty(), "nothing is lit while idle")
	_ui._board.begin_bomb()
	assert_true(_ui._board.armed_targets().has(inst), "the follower is a legal target")
	_ui._board.refresh_toolbar()
	assert_true(_ui._board._hint_label.visible,
		"armed, the strip names the verb — the one thing the lit cells cannot say")
	assert_true(_ui._board._hint_label.text.to_lower().contains("bomb"),
		"and names THIS verb: '%s'" % _ui._board._hint_label.text)
	_ui._board.cancel_bomb()
	_ui._board.refresh_toolbar()
	assert_false(_ui._board._hint_label.visible,
		"disarmed, it says nothing at all: '%s'" % _ui._board._hint_label.text)

# The CLICK is what spends it — one press of Bomb, one bomb.
func test_the_click_fires_the_bomb_and_disarms_it() -> void:
	GameState.bombs = 1
	_pick_enemies(0)
	_ui.report(false)
	# A NON-BOSS ONE HEALTH FROM DYING, not `stack[0]`. A bomb deals 1 and a boss
	# is immune to it (GameLoop2.bomb_follower), and the random roll puts a boss
	# at the head of the stack often enough (the capstone of a band, a Champion
	# opening) that this failed about one run in six — on a board the bomb was
	# behaving correctly on.
	var entry: Dictionary = {}
	for e in GameLoop2.stack:
		if not (e["enemy"] as GoalEnemyData).is_boss():
			entry = e
			break
	if entry.is_empty():
		pending("the board stood nothing but bosses")
		return
	entry["health"] = 1
	var inst: int = int(entry["instance"])
	var before: int = GameLoop2.stack.size()
	# Disarmed AFTER `before` is taken, because Split hangs off DEATH: bombing a
	# slime leaves two of it, and the count this asserts on then goes up rather
	# than down. The subject here is the click spending the charge.
	_disarm_board()
	_ui._board.begin_bomb()
	assert_eq(GameState.bombs, 1, "still nothing spent")
	_ui._board.click_enemy(inst, entry, int(entry.get("col", 1)))
	assert_eq(GameState.bombs, 0, "the click is what spends the charge")
	assert_lt(GameLoop2.stack.size(), before, "and it took the body off the board")
	assert_false(_ui._board.bomb_mode, "one press of Bomb spends at most one charge")
	assert_null(_ui._info_popup, "and the click bombed rather than opening a card")

# ONE REPAINT A BOMB (the test bot, 10 Dec 2026). The loop says `loop_changed`
# as the bomb's last act and the page repaints on it; `bomb_follower` then
# repainted again, and on the bot's 4,823-relic run (session AY) each repaint was
# ~250 ms and a bomb a 2 s frame. Counted on the relic strip, which every repaint
# builds afresh: one tile per stack of relics, per repaint.
func test_a_bomb_repaints_the_page_once() -> void:
	GameState.bombs = 1
	_pick_enemies(0)
	_ui.report(false)
	GameState.add_item(Data.get_item2(&"lunch"))
	_disarm_board()
	await wait_frames(2)
	var entry: Dictionary = GameLoop2.stack[0]
	entry["health"] = 50
	var tiles: int = _ui._items_box.get_child_count()
	assert_gt(tiles, 0, "the strip has a relic to draw")
	var built: Array = [0]
	var count := func(_n: Node) -> void: built[0] += 1
	_ui._items_box.child_entered_tree.connect(count)
	_ui.bomb_follower(int(entry["instance"]))
	_ui._items_box.child_entered_tree.disconnect(count)
	assert_eq(GameState.bombs, 0, "the bomb went off")
	assert_eq(built[0], tiles, "and the strip was built once for it, not twice")

# Arming one verb puts the other away — two armed verbs would make a click
# ambiguous, and the board can only light one set of targets.
func test_arming_one_verb_disarms_the_other() -> void:
	GameState.bombs = 1
	GameState.push = 1
	_pick_enemies(0)
	_ui.report(false)
	_ui._board.begin_push()
	_ui._board.begin_bomb()
	assert_false(_ui._board.push_mode, "arming the Bomb put the Push away")
	assert_true(_ui._board.bomb_mode)
	_ui._board.begin_push()
	assert_false(_ui._board.bomb_mode, "and the other way round")
	_ui._board.cancel_push()

# Nothing is drawn while the verb is idle — the arrows are a mode, not furniture.
func test_no_arrows_when_the_push_is_not_armed() -> void:
	GameState.push = 1
	_pick_enemies(0)
	_ui.report(false)
	var entry: Dictionary = GameLoop2.stack[0]
	_ui._board.click_enemy(int(entry["instance"]), entry, int(entry["col"]))
	assert_eq(_ui._board._arrow_layer.get_child_count(), 0,
		"an ordinary click on an enemy puts no arrows on the board")
	assert_not_null(_ui._info_popup, "it opens the info card, as it always did")
	_ui._close_enemy_info()

func test_toolbar_bomb_is_offered_against_a_boss() -> void:
	# A boss takes no bomb damage, but it IS a legal target — that is the only way
	# to land Sticky Bombs' stun — so the button stays live and the tooltip warns.
	GameState.bombs = 1
	var boss := GoalEnemyData.new()
	boss.id = &"synthetic_boss"
	boss.display_name = "Synthetic Boss"
	boss.boss = true
	boss.health = 1
	boss.damage = 5
	var inst: int = GameLoop2.spawn_to_stack(boss)
	assert_gt(inst, 0, "the boss is standing")
	_ui._board.refresh_toolbar()
	assert_false(_ui._board.bomb_btn.disabled, "a boss can be bombed")
	assert_true(str(_ui._board.hero_verb_hover(&"bomb").get("lines", [])).contains("boss"),
		"and the tooltip says the damage won't land")
	GameState.bombs = 0
	_ui._board.refresh_toolbar()
	assert_true(_ui._board.bomb_btn.disabled, "no charge -> no bomb")

# A push half-way through aiming at a body that then leaves the board must not go
# on pointing at it — the arrows would be drawn around a corpse.
func test_a_push_aim_clears_when_its_target_dies() -> void:
	GameState.bombs = 1
	GameState.push = 1
	_pick_solo(0)
	# A BODY ONE BOMB KILLS: a boss shrugs a bomb off and a sturdier body takes it
	# and stands, and either leaves the aim — correctly — on a body that is still
	# there. The random offering stood one about one run in seven.
	_make_front_body(&"monkey")
	_quiet_report()
	var entry: Dictionary = GameLoop2.stack[0]
	var inst: int = int(entry["instance"])
	_ui._board.begin_push()
	_ui._board.click_enemy(inst, entry, int(entry["col"]))
	assert_eq(_ui._board.push_target, inst, "the push is aimed at it")
	_ui.bomb_follower(inst)
	# THAT body, not the head count: the report can stand another one up.
	assert_true(GameLoop2.entry_for(inst).is_empty(), "the bomb removed it")
	assert_eq(_ui._board.push_target, 0, "and the aim comes off the dead body")

func test_report_accepts_an_explicit_fulfilment_list() -> void:
	_pick_enemies(0)
	_ui.report(false)
	# A BODY ONE GOAL CLEARS. The follower is whatever the offering stood, and a
	# boss or the Mysterious Tree (3 Health) is still standing after its goal is
	# ticked — correctly, and the assertion below then fails on a rule it is not
	# about.
	var inst: int = _make_front_body(&"monkey")
	if inst == 0:
		pending("the board had no follower to fulfil")
		return
	_pick_enemies(0)
	_ui.report(false, [inst])                    # explicit list bypasses the checkboxes
	for entry in GameLoop2.stack:
		assert_ne(int(entry["instance"]), inst, "the explicitly-fulfilled follower is gone")

func test_level_up_checkbox_grants_the_reward() -> void:
	# Rodney's level-up pays +1 Max Health (and a piece of loot). Ticking the
	# level-up box on report should apply the character's level_up_stats.
	_reboot(&"rodney")
	var max_before: int = GameState.max_hp
	var lvl_before: int = GameState.player_level
	_pick_enemies(0)
	assert_not_null(_ui._levelup_check, "Rodney has a level-up condition -> a checkbox")
	_tick(_ui._levelup_check)
	Page.report_beat(_ui)
	assert_eq(GameState.max_hp, max_before + 1, "level-up granted +1 Max Health")
	assert_eq(GameState.player_level, lvl_before + 1, "player level advanced")

func test_level_up_not_applied_when_unchecked() -> void:
	_reboot(&"rodney")
	var max_before: int = GameState.max_hp
	_pick_enemies(0)
	Page.report_beat(_ui)                              # box left unticked
	assert_eq(GameState.max_hp, max_before, "no level-up without the tick")

# A CHEST THE LEVEL-UP EARNS WAITS FOR THE HAUL SCREEN (§18). It used to throw a
# RewardScreen over the checklist the instant the box was ticked — on a list of
# five rows, four interruptions — so it is banked and handed over when the report
# opens the screen every other reward lands on.
#
# THE LEVEL-UP IS A WINNING-RUN ROW NOW (ReportChecklist's block of that name), so
# the banking happens at the REPORT rather than at the tick: the box arms and
# disarms freely while the game is on, and handing the game in is the moment it
# means anything.
#
# Both halves are asserted, because either one alone would pass while the feature
# was broken: banked-and-never-handed-over is a lost chest, and handed-over-without-
# being-banked is the interruption coming back.
func test_isaac_level_up_banks_a_chest_and_the_haul_screen_takes_it() -> void:
	_reboot(&"isaac")                       # reward_type item -> Small Chest
	var chests_before: int = GameState.pending_chests
	_pick_enemies(0)
	_tick(_ui._levelup_check)
	assert_eq(GameState.pending_chests, chests_before,
		"nothing is banked while the game is still on — the row is only armed")
	assert_null(_ui.get_node_or_null("RewardScreen"),
		"and nothing is thrown over the checklist for it")
	_ui.report(false)
	# The resolve's playback is what hands the queue over (see the drop test above).
	_ui._end_resolve()
	assert_not_null(_ui._post_screen, "the report ends on the haul screen")
	assert_eq(GameState.pending_chests, 0, "which took the whole queue")
	assert_gt(_ui._post_screen.chests_waiting(), 0,
		"and the level-up's chest is on it")
	Page.leave_post_game(_ui)

func test_poe_level_up_grants_a_size_rolled_chest() -> void:
	_reboot(&"poe_ratcho")                  # reward_type random_sized_chest
	_pick_enemies(0)
	_tick(_ui._levelup_check)
	# WATCHED RATHER THAN READ AFTERWARDS. The report takes the level, banks the
	# chest and — once the board's resolve playback lands, which is immediately in a
	# headless test — hands the whole queue to the haul screen. So `pending_chests`
	# is 0 again by the time the report returns, and the size roll has to be caught
	# at the moment it was banked.
	var rolled: Array = []
	TriggerBus.chest_granted.connect(func(_ctx):
		if not GameState.pending_chest_choices.is_empty():
			rolled.append(int(GameState.pending_chest_choices.back())))
	# A BEATEN report, because a missed one can end the run under the level-up: the
	# bodies swing, and `_apply_level_up` is skipped once GameLoop2.run_over.
	Page.report_beat(_ui)
	assert_false(GameLoop2.run_over, "the run is still on, so the level was takeable")
	assert_false(rolled.is_empty(), "Poe's level-up banks a chest")
	if rolled.is_empty():
		return
	assert_true([1, 2, 3, 5].has(rolled[0]),
		"chest SIZE is rolled: Small=1 / Medium=2 / Large=3 / Huge=5, got %d" % rolled[0])
	# …and it lands on the haul screen, which is where every reward this report
	# earned is answered for.
	_ui._end_resolve()
	assert_not_null(_ui._post_screen, "the report ends on the haul screen")
	assert_gt(_ui._post_screen.chests_waiting(), 0,
		"and the level-up's chest is on it")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# --- a completed goal sinks (§2.1) ------------------------------------------
#
# An answered row is a record, not a question. It drops under everything still
# open so the list reads top-down as "what is left", however much has been done.

# Where a row's text sits in the checklist, or -1. Matched on a prefix, since the
# rows carry the goal and the name after it.
func _row_index(prefix: String) -> int:
	var labels: Array = _labels_under(_ui._verify_box)
	for i in range(labels.size()):
		if String(labels[i]).begins_with(prefix):
			return i
	return -1

# THE WINNING-RUN ROWS DO NOT SINK, and that is the exception the sinking rule
# needs rather than an oversight. A row sinks once it is a RECORD — answered,
# locked, nothing left to decide. These two are never answered mid-game: they arm
# and disarm as many times as the player likes, and the report is what cashes
# them, so a ticked one is still a live question and belongs where it was.
func test_a_ticked_level_up_stays_where_it_is() -> void:
	_reboot(&"isaac")
	_pick_enemies(0)
	var head: int = _row_index(ReportChecklist.WINNING_RUN_HEAD)
	assert_gt(head, -1, "the winning-run header is on the list")
	var lu: int = _row_index("Leveled up")
	assert_gt(lu, head, "and the level-up nests under it")
	assert_gt(_body_row_index(), lu,
		"above the board, where the open goals are")
	_tick(_ui._levelup_check)
	_ui._populate_play_panel()
	assert_eq(_row_index("Leveled up"), lu,
		"and ticking it moves nothing — it is armed, not answered")
	assert_true(_ui._levelup_check.button_pressed, "the tick survived the rebuild")
	assert_false(_ui._levelup_check.disabled, "and can still be taken back")

func test_a_ticked_status_goal_stays_where_it_is() -> void:
	_reboot(&"isaac")
	GameState.apply_status(&"strength", 1)
	_pick_enemies(0)
	assert_false(_ui._status_goal_checks.is_empty(), "the status put a row on the list")
	var check: CheckBox = _ui._status_goal_checks[0]["check"]
	var row_text: String = check.text
	assert_false(row_text.contains(GameLoop2.BEATING_A_GAME),
		"the header says that once — the row carries its own sentence: %s" % row_text)
	var was: int = _row_index(row_text)
	assert_gt(_body_row_index(), was,
		"it starts above the board, with the other open goals")
	_tick(check)
	_ui._populate_play_panel()
	assert_eq(_row_index(row_text), was, "and ticking it moves nothing")
	assert_false(_ui._status_goal_checks.is_empty())
	assert_true((_ui._status_goal_checks[0]["check"] as CheckBox).button_pressed,
		"the tick survived the rebuild")

# --- a buff on a body, said twice: in red words, and in pictures -----------

func test_a_buffs_clause_is_its_own_red_row_under_the_goal() -> void:
	# The goal row carries the GOAL. What a status added to it hangs under it in
	# red, because the one question a player asks of a goal line is which half of
	# it a buff put there.
	_reboot(&"isaac")
	_pick_enemies(0)
	GameLoop2.apply_enemy_status(&"strength", 1, "current")
	_ui._populate_play_panel()
	var entry: Dictionary = GameLoop2.arrival()
	var clause: String = ""
	for addon in GameLoop2.goal_addons_for(entry):
		if String(addon["kind"]) == "clause":
			clause = "%s %s" % [addon["joiner"], addon["text"]]
	assert_ne(clause, "", "the Strength put a required clause on the goal")
	var goal_row: int = _row_index(GameLoop2.entry_goal(entry))
	assert_gt(goal_row, -1, "the goal row says the goal and the body's name")
	var clause_row: int = _row_index("•  %s" % clause)
	assert_gt(clause_row, goal_row, "and the clause is a row UNDER it")
	# …and the goal row does not also carry it. This is the half that was said
	# twice before the add-ons became rows.
	for label in _labels_under(_ui._verify_box):
		if String(label).begins_with(GameLoop2.entry_goal(entry)):
			assert_false(String(label).contains(String(clause).substr(4)),
				"the sentence form is not repeated on the row: %s" % label)

func test_a_required_clause_row_is_drawn_in_the_danger_colour() -> void:
	_reboot(&"isaac")
	_pick_enemies(0)
	GameLoop2.apply_enemy_status(&"strength", 1, "current")
	_ui._populate_play_panel()
	var want: Color = UITheme.addon_color(true)
	assert_eq(want, UITheme.DANGER, "required reads as a threat (§13)")
	var found: bool = false
	for label in _all_labels_under(_ui._verify_box):
		if not String((label as Label).text).begins_with("•  and"):
			continue
		found = true
		assert_eq((label as Label).get_theme_color("font_color"), want,
			"the clause row is red: %s" % (label as Label).text)
	assert_true(found, "a clause row was drawn at all")

func test_a_buffed_body_wears_its_statuses_under_its_checklist_portrait() -> void:
	# The board draws a body's statuses beneath it; so does its row here, so the
	# two halves of the screen say the same thing in the same way.
	_reboot(&"isaac")
	_pick_enemies(0)
	# AN UNBUFFED BOARD IS ARRANGED, not assumed. The picked game's bodies are
	# rolled, and about one deal in a hundred one arrives BURNING — it walked onto
	# Fire (a Flaming Fatty's Aftermath leaves some), measured at 3 of 300 — which
	# put a strip on its row before this test had buffed anything.
	_disarm_board()
	for entry in GameLoop2.stack:
		entry["statuses"] = {}
		entry.erase("timed_statuses")
	_ui._populate_play_panel()
	assert_eq(_strips_under(_ui._verify_box).size(), 0,
		"an unbuffed board puts no strip on any row")
	GameLoop2.apply_enemy_status(&"strength", 1, "current")
	_ui._populate_play_panel()
	var strips: Array = _strips_under(_ui._verify_box)
	assert_eq(strips.size(), 1, "the one buffed body grew one")
	assert_gt((strips[0] as Control).get_child_count(), 0, "carrying a chip")

func _all_labels_under(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child is Label:
			out.append(child)
		out.append_array(_all_labels_under(child))
	return out

func _strips_under(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child is Control and (child as Control).has_meta(&"buff_strip"):
			out.append(child)
		out.append_array(_strips_under(child))
	return out

func test_an_enemy_that_survived_its_goal_keeps_its_place() -> void:
	# The exception. A body with more Health than one goal completion can take is
	# ANSWERED without being FINISHED — it is still standing on the board beside
	# the list, so its row stays in board order rather than sinking.
	_reboot(&"isaac")
	_pick_enemies(0)
	if GameLoop2.stack.size() < 2:
		pending("the run did not reach this case (GameLoop2.stack.size() < 2)")
		return
	var entry: Dictionary = GameLoop2.stack[0]
	var inst: int = int(entry["instance"])
	entry["health"] = 3
	var was: int = _row_index(GameLoop2.entry_goal(entry))
	GameLoop2.fulfill(inst, true)
	_ui._populate_play_panel()
	assert_false(GameLoop2.entry_for(inst).is_empty(), "it is still on the board")
	assert_eq(_row_index(GameLoop2.entry_goal(entry)), was,
		"and its row has not moved out from under the board it belongs to")

func test_dash_offers_every_connected_game_and_spends_a_charge() -> void:
	GameState.dash_charges = 1
	_ui._build_choices()
	var capped: int = _ui._choices.size()
	# Every connected game a Dash can name: not bashed, and not a RIFT game
	# (docs/rifts-design.md §7, `_dash_list`). Path rifts sit on the start routes,
	# so counting a rift here failed whenever the start happened to touch one.
	var all_nbrs: int = 0
	for gid in RunGraph.neighbors(GameState.current_game_id):
		if not GameLoop2.is_bashed(gid) and not RunGraph.is_rift_game(StringName(gid)):
			all_nbrs += 1
	_ui.dash()
	assert_true(_ui._dash_mode, "dash mode is on")
	assert_eq(_ui._choices.size(), all_nbrs, "dash offers every connected game")
	if all_nbrs > _ui.offer_count():
		assert_gt(_ui._choices.size(), capped, "dash exceeds the normal cap")
	_pick_enemies(0)
	assert_eq(GameState.dash_charges, 0, "the dash pick spent the charge")
	assert_false(_ui._dash_mode, "dash mode cleared after the pick")

func test_cancel_dash_restores_the_limited_offering() -> void:
	GameState.dash_charges = 1
	_ui._build_choices()
	var capped: int = _ui._choices.size()
	_ui.dash()
	_ui.cancel_dash()
	assert_false(_ui._dash_mode)
	assert_eq(GameState.dash_charges, 1, "cancel didn't spend a charge")
	assert_eq(_ui._choices.size(), capped, "offering back to the capped set")

# The test bot's find (5 Dec 2026): at a rift game whose one neighbour it had
# bashed, a Dash opened an empty list and put the Rift Key card away behind it.
# With nothing left to list, a Dash does not open.
func test_a_dash_with_nothing_left_to_list_does_not_open() -> void:
	GameState.dash_charges = 1
	for gid in RunGraph.neighbors(GameState.current_game_id):
		if not GameLoop2.is_bashed(gid):
			GameLoop2.bashed.append(gid)
	assert_eq(_ui.dash_total(), 0, "every connected game is bashed")
	_ui.dash()
	assert_false(_ui._dash_mode, "so the Dash does not open")
	assert_eq(GameState.dash_charges, 1, "and keeps its charge")
	GameLoop2.bashed.clear()

# --- Bash and Transmute, armed and aimed (§4) ------------------------------
#
# Both verbs need a target, and for a long time that was the reason they had no
# button: the chips under the offering counted the charges and their tooltips
# pointed at a game card's popup. So the surface showing you had a Bash could not
# spend it. They arm from those chips now and the click on a card is the aim.

# The first card a Bash may be aimed at: not the Amulet, which refuses one (§7.1).
#
# And not a RIFT card either, for the reason `_first_bashable` gives: bashing one
# keeps its slot and brings another game through, which is not this verb.
func _first_bashable_index() -> int:
	for i in range(_ui._choices.size()):
		var c: Dictionary = _ui._choices[i]
		if bool(c.get("amulet", false)) or c.has("rift_key") or RunGraph.is_rift_game(c["slot"]):
			continue
		return i
	return -1

func test_arming_bash_spends_nothing_and_aiming_at_a_card_destroys_it() -> void:
	GameState.bash = 1
	_ui._build_choices()
	var idx: int = _first_bashable_index()
	if idx < 0 or _ui._choices.size() <= 1:
		pass_test("nothing on this offering can legally be bashed")
		return
	var game: GameData = _ui._choices[idx]["game"]
	_ui.arm_bash()
	assert_eq(_ui.armed_verb(), &"bash", "the chip armed the verb")
	assert_eq(GameState.bash, 1, "arming is free — the charge is spent by the aim")
	# THE CLICK ON A CARD IS THE AIM, not an inspection: no popup opens.
	assert_null(_ui.open_choice(idx), "an armed click fires the verb instead of opening the card")
	assert_eq(_ui.armed_verb(), &"", "and the verb comes down once it has fired")
	assert_eq(GameState.bash, 0, "the charge went with the aim")
	for c in _ui._choices:
		assert_ne(c["game"].id, game.id, "%s is off the table" % game.display_name)

func test_arming_transmute_and_aiming_swaps_the_slots_game() -> void:
	GameState.transmute = 1
	_ui._build_choices()
	var before: StringName = _ui._choices[0]["game"].id
	_ui.arm_transmute()
	assert_eq(_ui.armed_verb(), &"transmute")
	assert_null(_ui.open_choice(0), "the click aims rather than opening the card")
	assert_eq(GameState.transmute, 0, "the charge was spent")
	assert_ne(_ui._choices[0]["game"].id, before, "the slot plays a different game now")

func test_an_armed_verb_can_be_put_down_without_spending_it() -> void:
	GameState.bash = 1
	_ui.arm_bash()
	# Pressing the chip again is the obvious way out, and it is the one a player
	# tries before finding Cancel.
	_ui.arm_bash()
	assert_eq(_ui.armed_verb(), &"", "a second press lowers it")
	_ui.arm_bash()
	_ui.cancel_verb()
	assert_eq(_ui.armed_verb(), &"", "and so does Cancel")
	assert_eq(GameState.bash, 1, "neither way out costs anything")

func test_a_refused_aim_keeps_the_charge_and_stays_armed() -> void:
	# Bashing the Amulet would end the run's goal. It says so and refuses — and the
	# player aimed at the wrong card, not at the wrong verb, so the verb stays up.
	GameState.bash = 1
	_ui._build_choices()
	for i in range(_ui._choices.size()):
		if not bool(_ui._choices[i]["amulet"]):
			continue
		_ui.arm_bash()
		assert_null(_ui.open_choice(i), "the click is still an aim, not an inspection")
		assert_eq(GameState.bash, 1, "a refused aim spends nothing")
		assert_eq(_ui.armed_verb(), &"bash", "and leaves the verb up to be re-aimed")
		return
	pass_test("the Amulet isn't on this offering — nothing to check")

func test_an_aim_does_not_outlive_the_table_it_was_taken_on() -> void:
	GameState.bash = 1
	GameState.scramble = 1
	_ui.arm_bash()
	_ui.scramble()
	assert_eq(_ui.armed_verb(), &"",
		"a redrawn offering is a different table — the aim goes with the old one")
	assert_eq(GameState.bash, 1, "and nothing was spent")

func test_a_dash_and_an_armed_verb_are_never_both_up() -> void:
	GameState.dash_charges = 1
	GameState.bash = 1
	_ui._build_choices()
	var capped: int = _ui._choices.size()
	_ui.dash()
	_ui.arm_bash()
	assert_false(_ui._dash_mode, "arming a verb lowers the dash")
	assert_eq(_ui.armed_verb(), &"bash")
	# …and lowering it REDRAWS the offering, so the aim cannot land on a card the
	# dash's wider set put there.
	assert_eq(_ui._choices.size(), capped, "the ordinary offering is back")
	assert_eq(GameState.dash_charges, 1, "the dash was not spent")
	_ui.dash()
	assert_eq(_ui.armed_verb(), &"", "and a dash lowers the verb the other way round")

# --- offering size + scramble (§4/§7) --------------------------------------

# The offering is three cards (or every neighbour, when a node has fewer).
func test_offering_is_capped_at_three() -> void:
	assert_eq(_ui.BASE_OFFER_COUNT, 3, "the base offering is three games")
	assert_eq(_ui.offer_count(), 3, "with no bonus, three cards are visible")
	var nbrs: int = RunGraph.neighbors(GameState.current_game_id).size()
	assert_eq(_ui._choices.size(), mini(3, nbrs), "at most three games are offered")

# Items / level-ups widen the offering by granting the "game_choices" stat.
func test_game_choices_bonus_widens_the_offering() -> void:
	# Walk to a node with room to grow, so the cap is what's limiting the count.
	var attempts: int = 0
	while RunGraph.neighbors(GameState.current_game_id).size() <= 3 and attempts < 12:
		_pick_enemies(0)
		_ui.report(false)
		attempts += 1
	if RunGraph.neighbors(GameState.current_game_id).size() <= 3:
		# Thin graph run — nothing to widen into. Assert what still holds there (the
		# graph, not the cap, is the limit) so the test is never silent.
		assert_lte(_ui._choices.size(), _ui.offer_count(),
			"a thin node offers at most the cap")
		return
	var before: int = _ui._choices.size()
	GameState.grant_run_stat("game_choices", 2)
	assert_gte(GameState.game_choice_bonus, 2, "the bonus lands on GameState")
	assert_eq(_ui.offer_count(), 3 + GameState.game_choice_bonus, "the visible count grew with it")
	_ui._build_choices()
	assert_gt(_ui._choices.size(), before, "more games are offered")

# Scramble spends a charge and re-rolls the offering: fresh enemies always, and
# fresh games too wherever the node has more neighbours than the cap.
func test_scramble_rerolls_the_offering_and_spends_a_charge() -> void:
	GameState.scramble = 1
	var before_slots: Array = []
	var before_enemies: Array = []
	for c in _ui._choices:
		before_slots.append(c["slot"])
		before_enemies.append(c["enemy"])
	assert_true(_ui.scramble(), "a charge rerolls the offering")
	assert_eq(GameState.scramble, 0, "the charge is spent")
	assert_eq(_ui._choices.size(), before_slots.size(), "the same number of cards is offered")
	var slots_after: Array = []
	for c in _ui._choices:
		slots_after.append(c["slot"])
	# A redraw is random, so with one spare neighbour it can deal the same games
	# again (a 1-in-4 chance with 4 neighbours and 3 slots): scramble on until it
	# does not, rather than asserting a single draw differs.
	if RunGraph.neighbors(GameState.current_game_id).size() > _ui.offer_count():
		var tries: int = 0
		while slots_after == before_slots and tries < 8:
			GameState.scramble = 1
			_ui.scramble()
			slots_after.clear()
			for c in _ui._choices:
				slots_after.append(c["slot"])
			tries += 1
		assert_ne(slots_after, before_slots, "a spare neighbour means new games can be drawn")
	for c in _ui._choices:
		assert_true(c["enemy"] is GoalEnemyData, "every rerolled card has a fresh enemy")

func test_scramble_needs_a_charge_and_the_select_phase() -> void:
	GameState.scramble = 0
	assert_false(_ui.scramble(), "no charge -> no reroll")
	GameState.scramble = 1
	_pick_enemies(0)                                   # -> Phase.PLAYING
	assert_false(_ui.scramble(), "you can't reroll a game you're already playing")
	assert_eq(GameState.scramble, 1, "a refused scramble is not spent")

# THE OFFERING DEALS NO BOSSES ANY MORE (§19.6). The capstone is every third
# SPAWN EVENT and lands on the board on top of whatever else was spawning, so no
# card advertises one — not even on the band's last spawn, which is exactly the
# case that used to turn every card into a boss.
func test_the_offering_deals_no_bosses_even_on_the_bands_last_spawn() -> void:
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	_ui._build_choices()
	assert_true(_ui._boss_due_next(), "the next spawn closes the band")
	for c in _ui._choices:
		assert_false(bool(c["boss"]), "no card advertises a boss")
		# The AMULET's card is the one that does show a boss — the one it lands
		# (§19.10) — which is not the capstone this test is about.
		if bool(c.get("amulet", false)):
			continue
		var e: GoalEnemyData = c["enemy"]
		if e != null:
			assert_false(e.is_boss(),
				"%s is an ordinary enemy; the boss comes with the spawn" % e.display_name)

# THE WHOLE LADDER IN ONE TABLE, encounter by encounter. Two ordinary enemies at a
# tier and then the boss that closes the band, every band the same three games:
#     Low  Low  LOW BOSS | Med  Med  MED BOSS | High High HIGH BOSS | Insane…
#
# `games_played` is what has ALREADY been played, so the offering for encounter N
# reads N - 1. The boss used to sit on the tier CROSSING instead (gp % 3 == 0),
# which made the opening band four games long and put the first boss on encounter
# 4; every band is three now and the first boss is encounter 3.
#
# THE TWO HALVES NOW READ DIFFERENT COUNTERS (§19.6). The tier is off
# `spawn_events` — one per arrival that landed bodies — while the boss cadence is
# still off `games_played`, so this sets both and the table holds for a run where
# every node is a fight. It stops holding for a run that routes through events and
# shops, which is the entire point of the change: the ladder is steered now. The
# boss half goes when §19.7 retires `is_boss_game` for the every-third-SPAWN
# capstone, and then this table is one counter again.
func test_every_fourth_encounter_is_a_boss_at_its_own_tier() -> void:
	var T := RunDifficulty.Tier
	var want: Array = [
		T.LOW, T.LOW, T.LOW, T.LOW,               # encounters 1-4, the fourth a boss
		T.MEDIUM, T.MEDIUM, T.MEDIUM, T.MEDIUM,   # 5-8
		T.HIGH, T.HIGH, T.HIGH, T.HIGH,           # 9-12
		T.INSANE, T.INSANE, T.INSANE, T.INSANE,   # 13-16
		T.INSANE, T.INSANE, T.INSANE, T.INSANE,   # 17-20, the cap repeating
	]
	for i in range(want.size()):
		var encounter: int = i + 1
		GameState.games_played = i
		GameState.spawn_events = i
		assert_eq(_ui._current_tier(), int(want[i]),
			"encounter %d is %s" % [encounter, RunDifficulty.tier_name(int(want[i]))])
		# …and the capstone reads the SAME counter now. `_boss_due_next` asks about
		# the spawn ahead rather than the game behind, so it is true one step
		# earlier: standing at 2 spawns, the next one closes the band.
		assert_eq(_ui._boss_due_next(), (i + 1) % RunDifficulty.GAMES_PER_TIER == 0,
			"at %d spawns, the next %s the band" % [i,
				"closes" if (i + 1) % RunDifficulty.GAMES_PER_TIER == 0 else "does not close"])

# THE BOSS WARNING NAMES THE TIER IT STEPS UP TO, not the one being left. It is
# raised before the spawn that closes the band, so `_current_tier()` is still the
# old one — and the first warning of every run used to read "steps up to Low" on a
# run that was already Low. At the cap nothing steps, so it names no tier at all.
func test_the_boss_warning_names_the_tier_the_next_spawn_steps_up_to() -> void:
	var per: int = RunDifficulty.games_per_tier()
	GameState.spawn_events = per - 1
	assert_true(_ui._boss_due_next())
	assert_eq(_ui._boss_notice_tier(), "Medium", "Low -> Medium, named as Medium")
	GameState.spawn_events = per * 2 - 1
	assert_eq(_ui._boss_notice_tier(), "High")
	GameState.spawn_events = per * (RunDifficulty.MAX_TIER + 1) - 1
	assert_true(_ui._boss_due_next(), "the cap still lands a capstone every band")
	assert_eq(_ui._boss_notice_tier(), "", "…but at Insane there is no step to name")

# --- shields = the armour the game you selected granted (§3.2) -------------

func test_picking_a_game_grants_its_shields() -> void:
	assert_eq(GameState.shields, 0, "no shields before a game is selected")
	var game: GameData = _ui._choices[0]["game"]
	var expected: int = GameLoop2.shields_for_game(game)
	_pick_enemies(0)
	assert_eq(GameState.shields, expected,
		"%s granted its %d shields" % [game.display_name, expected])
	assert_eq(expected, 5 if game.type == GameData.GameType.TRADITIONAL else 3,
		"5 for a Traditional roguelike, 3 for anything else")

func test_anchor_adds_a_try_on_top_of_the_grant() -> void:
	GameState.add_item(Data.get_item2(&"anchor"))
	var game: GameData = _ui._choices[0]["game"]
	_pick_enemies(0)
	assert_eq(GameState.shields, GameLoop2.shields_for_game(game) + 1,
		"Anchor's shield lands on selection, before you go and play")

func test_shields_expire_when_the_game_is_reported() -> void:
	_pick_enemies(0)
	assert_gt(GameState.shields, 0)
	Page.report_beat(_ui)
	assert_eq(GameState.shields, 0, "the armour belonged to that game")

# --- the attempt tracker ---------------------------------------------------

func test_ticking_an_attempt_gives_the_board_a_turn_and_leaves_the_shields() -> void:
	_pick_enemies(0)
	# THE BOARD IS EMPTIED FIRST, and that is the whole point of the test rather
	# than a convenience. A tick gives the enemies a TURN (GameLoop2.log_attempt),
	# and a body that can reach you swings on its turn and breaks a shield doing it
	# (_take_hit) — so "the shields are untouched" was only ever true when the
	# random offering happened to roll bodies that could not reach, and it failed
	# on roughly one run in four with a 3 that had become a 2. What this test is
	# about is that the PRESS charges nothing; what a body does with the turn the
	# press buys is a question for the tests that stand one where it can swing
	# (`_front_line`), and they arrange the board for it rather than hoping.
	GameLoop2.stack.clear()
	var shields: int = GameState.shields
	assert_eq(_ui.log_attempt(), "turn")
	_ui._end_resolve()                     # land the playback the tick started
	assert_eq(GameState.shields, shields, "a lost run costs no shields at all")
	assert_true(_ui._attempt_count.text.contains("1"),
		"the strip counts the lost run: %s" % _ui._attempt_count.text)
	# What the press costs is written ON the button rather than in a sentence
	# beside it. The shields it does NOT cost are not on this strip at all any
	# more — the board draws them as armour over the hero — so what the strip owes
	# that rule is a line on the count the press does move.
	assert_true(_ui._attempt_btn.text.contains("Enemy Turn"),
		"the button says what a tick does: %s" % _ui._attempt_btn.text)
	assert_true(_ui._attempt_count.tooltip_text.contains("Losing a run doesn't cost Shields"),
		"and the count says a lost run leaves the shields alone: %s"
			% _ui._attempt_count.tooltip_text)
	assert_false(GameLoop2.last_attempt_turn.is_empty(),
		"and the turn it bought is left where the board can replay it")

# The undo has no BUTTON any more — it was grey half the time, because the
# snapshots it restores from are runtime-only and a reloaded run has none — but
# the loop's take-back is still there and still a restore rather than a refund.
func test_undoing_an_attempt_takes_the_turn_back() -> void:
	_pick_enemies(0)
	var shields: int = GameState.shields
	_ui.log_attempt()
	_ui._end_resolve()
	assert_eq(GameLoop2.undo_attempt(), "turn")
	_ui._refresh()
	assert_eq(GameState.shields, shields, "the shields were never in it")
	assert_eq(GameLoop2.attempts(), 0)
	assert_false(GameLoop2.can_undo_attempt(), "nothing left to take back")

func test_the_tracker_is_only_live_while_a_game_is_in_play() -> void:
	assert_true(_ui._attempt_btn.disabled, "no game selected -> nothing to lose runs of")
	_pick_enemies(0)
	assert_false(_ui._attempt_btn.disabled, "a game in play -> the tracker is live")
	Page.report_beat(_ui)
	assert_true(_ui._attempt_btn.disabled, "reported -> closed again")

# CLEARING THE BOARD IS NOT REPORTING THE GAME. A wand that takes the last body
# off the field used to close the tracker with it — the button greyed mid-game and
# said nothing about why — because the gate read the bodies that arrived rather
# than the run's own record of a game in play (GameLoop2.game_in_play).
func test_the_tracker_stays_live_on_a_board_the_player_has_cleared() -> void:
	_pick_enemies(0)
	assert_false(_ui._attempt_btn.disabled, "a game in play -> the tracker is live")
	for entry in GameLoop2.stack.duplicate():
		GameLoop2.despawn(int(entry["instance"]))
	_ui._refresh()
	assert_true(GameLoop2.stack.is_empty(), "nothing is standing")
	assert_false(_ui._attempt_btn.disabled,
		"but the game is still in play, so the button is still a button")
	_ui.log_attempt()
	_ui._end_resolve()
	assert_eq(GameLoop2.attempts(), 1, "and pressing it still ticks")

# The shields a game grants are part of the routing decision, so the hover line
# under the offering quotes them for whatever card you're pointing at.
func test_the_hover_line_previews_the_games_grant() -> void:
	_ui._show_preview(0)                          # hovering the first card
	var grant: int = GameLoop2.shields_for_game(_ui._choices[0]["game"])
	assert_true(_ui._preview.text.contains(GameState.temp_shields_text(grant)),
		"hovering previews what that game grants: %s" % _ui._preview.text)
	assert_true(_ui._preview.text.contains(_ui._choices[0]["enemy"].display_name),
		"and what it would put on the board: %s" % _ui._preview.text)
	_ui._clear_hover_grant()                      # mouse left the card
	assert_false(_ui._preview.text.to_lower().contains("shield"),
		"it can't advertise a game you're not pointing at: %s" % _ui._preview.text)

# …and it does NOT open by naming the game. The mouse is sitting on that game's
# cover with its title printed underneath — the line is one line wide, the goal is
# the half that gets cut off, and the name was being paid for out of it.
func test_the_hover_line_does_not_repeat_the_games_own_name() -> void:
	for i in _ui._choices.size():
		_ui._show_preview(i)
		var game: GameData = _ui._choices[i]["game"]
		assert_false(_ui._preview.text.contains("[b]%s[/b]" % game.display_name),
			"the hover leads with what is WAITING there, not with the cover's own name: %s"
			% _ui._preview.text)

# HOW FAR THE AMULET IS, on every offered game. It was on each card over the
# art; the offering is the Optimal Path's strip now (the owner, 17 Dec 2026), and
# each row leads with it.
func test_every_offered_game_says_how_far_the_amulet_is() -> void:
	_ui._render_choices()
	var path = _ui.offer_path()
	if path == null:
		pending("the opening left no offering to route")
		return
	for i in _ui._choices.size():
		var slot: StringName = StringName(_ui._choices[i].get("slot", &""))
		var hops: int = _ui.steps_to_amulet(slot)
		var text: String = Page.text_of(path.find_child("Choice_%s" % slot, true, false))
		if hops > 0:
			assert_string_contains(text, "step", "the row counts the road left: %s" % text)
		elif hops == 0:
			assert_string_contains(text, "The Amulet",
				"the run's last game says so instead of counting zero: %s" % text)
		else:
			assert_string_contains(text, "No route",
				"and a game nothing connects says that: %s" % text)

# The pack panel carries no heading. A bordered strip of relic and scroll tiles
# does not need to be told it is the inventory — the tokens are the label, and
# the row it was spending is worth more to the board under it.
func test_the_pack_has_no_heading() -> void:
	var text: String = Page.text_of(_ui._inv_wrap)
	assert_false(text.contains("Inventory"),
		"nothing calls the pack anything: %s" % text)

# --- nothing on the board belongs to a game ---------------------------------
#
# The enemy a card advertised used to be that game's own for the whole game: it
# could not be bombed or pushed, it had an emphasised "Goal —" box at the top of
# the report checklist, and beating the game was the act that cleared it. All of
# that is gone (GameLoop2.arrivals) — it walks on, and from that moment it is a
# follower like every other body.

func test_the_checklist_lists_the_arrivals_among_the_followers() -> void:
	_pick_enemies(0)
	_ui.report(false)                     # something is following now
	_pick_enemies(0)                           # …and this game walks more on
	assert_eq(_bodies_listed(), GameLoop2.stack.size(),
		"every body on the board is on a row, arrivals included")
	var landed: Dictionary = GameLoop2.arrival()
	if landed.is_empty():
		return
	var listed := false
	for f in _ui._fulfil_checks:
		if int(f["instance"]) == int(landed["instance"]) \
				or (f.get("group", []) as Array).has(int(landed["instance"])):
			listed = true
	assert_true(listed, "what walked on with this game is one of them")

# A D10 RE-ROLLS THE BOARD MID-GAME AND THE CHECKLIST FOLLOWS IT. The report step
# is built once, when the game is taken, and `_refresh` deliberately leaves it
# alone because it holds tick boxes — so the list went on asking about the bodies
# that were standing there when the game began. A player who spent a charge to
# escape a goal they could not do was still being asked to tick that goal.
# ONE BODY ON THE BOARD, and that is the fix for an intermittent that outlived
# three attempts to explain it.
#
# `reroll_enemies` rolls each body independently, so with TWO bodies up the two
# can swap enemies WITH EACH OTHER — a real re-roll, two swaps reported, and the
# board carrying the same pair it started with. The checklist GROUPS by when a
# goal settles (ReportChecklist._bodies_settled_at_the_end / _bodies_settled_now)
# rather than listing the stack in order, so the same two goals in the other
# order render byte for byte the same. Caught in the act:
#     2 swapped; ["Monkey", "Floating Eye"] -> ["Floating Eye", "Monkey"]
# The panel was doing its job; "the text changed" was only USUALLY true, about
# eleven runs in twelve.
#
# With one body the exclusion in `_pick_by_type_tier` guarantees the re-roll
# lands on a DIFFERENT enemy, so a reported swap has to change what the list
# says. That is the property this test was always about.
func test_the_checklist_follows_a_reroll_of_the_board() -> void:
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING)
	assert_false(GameLoop2.stack.is_empty(), "there is a body to re-roll")
	_clear_board_except(int(GameLoop2.stack[0].get("instance", 0)))
	_ui._populate_play_panel()
	var before: String = Page.text_of(_ui._verify_box)
	var names_before: Array = []
	for entry in GameLoop2.stack:
		names_before.append((entry["enemy"] as GoalEnemyData).display_name)
	var swapped: int = GameLoop2.reroll_enemies()
	if swapped <= 0:
		pending("nothing else in this body's bucket for it to become")
		return
	# The page follows the loop by the END of the frame: this one has painted
	# already, so the re-roll's repaint is owed to the frame's end.
	await wait_process_frames(1)
	var after: String = Page.text_of(_ui._verify_box)
	var names_after: Array = []
	for entry in GameLoop2.stack:
		names_after.append((entry["enemy"] as GoalEnemyData).display_name)
	assert_ne(after, before,
		"the checklist is not describing the old board (%d swapped; %s -> %s)" % [
			swapped, str(names_before), str(names_after)])
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry["enemy"]
		assert_string_contains(after, e.display_name,
			"%s is on the board, so it is on the list" % e.display_name)
	assert_eq(_bodies_listed(), GameLoop2.stack.size(),
		"every body is on a row, still")

# …and it does NOT rebuild for a board that merely moved. The panel holds tick
# boxes, so rebuilding it is not free — the guard is a signature of what the rows
# SAY, and a body advancing a column does not change a word of it. (This is why
# the play panel has a signature of its own rather than borrowing the standing
# list's, which counts `in_front`.)
func test_the_checklist_does_not_rebuild_when_the_board_only_moves() -> void:
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING)
	# DISARMED, because "the board only moves" is the premise and an ability is how
	# it does something else. A body with Infliction hands the player or another
	# body a status on its turn, and the play panel's signature counts each body's
	# alternatives and bonus objectives (_play_panel_sig) — so a Burn landing
	# mid-turn changes what the rows SAY, the guard correctly rebuilds them, and
	# this test fails having watched the feature work. It failed on roughly one run
	# in five on any tree for exactly that reason, since §7.6 shipped abilities.
	_disarm_board()
	# …AND NO STATUS ON A BODY, AND NO GROUND UNDER ONE. A status rides its row
	# (alternatives_for / bonus_objectives_for are in the signature), and the lost
	# turn can change one: Bleed wears a stack off when its body swings, and a body
	# standing on a fire tile takes Burn at the start of the turn. log_attempt calls
	# _refresh ITSELF, so the panel was rebuilt inside the lost run, the signature
	# came back current and the boxes were new: the guard working, read as a
	# failure, on the rare run whose board had either.
	for entry in GameLoop2.stack:
		entry["statuses"] = {}
		entry["timed_statuses"] = []
	GameLoop2.tiles.clear()
	_ui._populate_play_panel()
	# …AND NOTHING IS OWED FOR THE LOST RUN BELOW (§19.5). A failure at a game
	# where nothing has gone down stands new bodies on the board, and a new body
	# is a new ROW — correctly, and not what this test is about. The premise is a
	# board that only MOVED, so one body down buys the tap off and leaves the
	# board with exactly the bodies it had.
	GameLoop2.defeated_this_game = 1
	assert_false(_ui._checklist.play_panel_stale(), "freshly built, it is current")
	var boxes: Array = []
	for f in _ui._fulfil_checks:
		boxes.append(f["check"])
	var sig_before: String = _ui._checklist._play_panel_sig()
	_ui.log_attempt()                     # a lost run: the board advances
	# Asked of the SIGNATURE, not play_panel_stale: log_attempt refreshes the page
	# itself, so a change during the turn has already been rebuilt over and the
	# stale flag is clean again by now. This names what changed if one ever does.
	assert_eq(_ui._checklist._play_panel_sig(), sig_before,
		"a body walking a column nearer says nothing new about the goals")
	assert_false(_ui._checklist.play_panel_stale(),
		"and the panel is current")
	_ui._refresh()
	var same := true
	for i in range(mini(boxes.size(), _ui._fulfil_checks.size())):
		if _ui._fulfil_checks[i]["check"] != boxes[i]:
			same = false
	assert_true(same, "so the same boxes are still standing")

# A body CONJURED onto the stack mid-game is the same story from the other end —
# Scroll of Create Monster, and the list has to grow a row for it.
func test_the_checklist_grows_a_row_for_a_body_conjured_mid_game() -> void:
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING)
	# BODIES, not rows: a conjured body identical to one already standing joins
	# that body's row (ReportChecklist.group_bodies) rather than adding one.
	var rows_before: int = _bodies_listed()
	var conjured: GoalEnemyData = GameLoop2.roll_conjured_enemy()
	if conjured == null:
		pending("nothing to conjure")
		return
	GameLoop2.spawn_to_stack(conjured)
	_ui._refresh()
	assert_eq(_bodies_listed(), rows_before + 1,
		"what just walked on is something you can be asked about")
	assert_string_contains(Page.text_of(_ui._verify_box), conjured.display_name)

# --- the note is asked for by the tick, not by a button on the row ----------
#
# Every enemy row used to end in a "🗒 Notes" button — a second control on a line
# that is already a portrait, a symbol, a wrapped sentence and a box, pressed at
# the same moment as the box beside it. The confirm asks for both at once now.

func test_a_goal_row_carries_no_notes_button() -> void:
	_pick_enemies(0)
	# The rolled body's goal mode is stripped (`_plain_goals`): this test is
	# about a PLAIN goal row, and a `game beaten` or counted one is a
	# different control with different behaviour (§7.7).
	_disarm_board()
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var row: Control = _ui._fulfil_checks[0]["check"].get_parent()
	for btn in row.find_children("*", "Button", true, false):
		assert_false(String((btn as Button).text).contains("Notes"),
			"no Notes button on the row: %s" % (btn as Button).text)

func test_ticking_an_enemy_asks_for_the_note_in_the_same_breath() -> void:
	_pick_enemies(0)
	# The rolled body's goal mode is stripped (`_plain_goals`): this test is
	# about a PLAIN goal row, and a `game beaten` or counted one is a
	# different control with different behaviour (§7.7).
	_disarm_board()
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var game_id: StringName = _ui._chosen["game"].id
	var inst: int = int(_ui._fulfil_checks[0]["instance"])
	var enemy: GoalEnemyData = GameLoop2.entry_for(inst).get("enemy")
	assert_not_null(enemy, "the row is about a body")
	if enemy == null:
		return
	_ui._fulfil_checks[0]["check"].button_pressed = true
	var confirm: ConfirmPanel = _find_confirm(_ui)
	assert_not_null(confirm, "the tick asks first")
	if confirm == null:
		return
	var edits: Array = confirm.find_children("*", "TextEdit", true, false)
	assert_eq(edits.size(), 1, "and the question comes with somewhere to write it down")
	if edits.is_empty():
		return
	(edits[0] as TextEdit).text = "Killed it with the starting pistol."
	_say_yes(_ui)
	assert_eq(GameStats.enemy_note(game_id, enemy.id),
		"Killed it with the starting pistol.",
		"saying yes banks the note against the pair, where the Atlas reads it")

func test_saying_no_to_the_tick_throws_the_note_away_with_it() -> void:
	_pick_enemies(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var game_id: StringName = _ui._chosen["game"].id
	var inst: int = int(_ui._fulfil_checks[0]["instance"])
	var enemy: GoalEnemyData = GameLoop2.entry_for(inst).get("enemy")
	if enemy == null:
		pending("the roll put no body on the board to ask about")
		return
	# GameStats is a CROSS-RUN store backed by a real file, like the tier list — it
	# is not wiped by after_each, so the pair this test happens to roll may already
	# be carrying a note the test above banked against it. Cleared here, because
	# "the note is empty afterwards" is only evidence of a No if it was empty
	# before: without this the test passes or fails on whether the random offering
	# handed two tests in a row the same game and enemy.
	GameStats.clear_enemy_note(game_id, enemy.id)
	assert_eq(GameStats.enemy_note(game_id, enemy.id), "", "nothing written down yet")
	_ui._fulfil_checks[0]["check"].button_pressed = true
	var confirm: ConfirmPanel = _find_confirm(_ui)
	if confirm == null:
		return
	var edits: Array = confirm.find_children("*", "TextEdit", true, false)
	if edits.is_empty():
		return
	(edits[0] as TextEdit).text = "typed, then thought better of it"
	_say_no(_ui)
	assert_eq(GameStats.enemy_note(game_id, enemy.id), "",
		"a No is a No about the whole thing — the row and the note")

func test_there_is_no_emphasised_goal_row() -> void:
	_pick_enemies(0)
	var text: String = Page.text_of(_ui._verify_box)
	assert_false(text.contains("Goal —"),
		"no box claims to be the game's own goal: %s" % text)
	assert_false(text.contains("Also cleared"),
		"and nothing is 'also' — there is one list")

# Beating the game and clearing an enemy are two different claims now. Pressing
# "Completed Game" says you played it; the tick boxes say what you did to the
# bodies.
func test_beating_the_game_clears_nothing_by_itself() -> void:
	_pick_enemies(0)
	# Disarmed for the reason above: a spawner adds a body during the report, and
	# "none of them was ticked" is a claim about ticking, not about spawning.
	_disarm_board()
	# THE BAND RESTARTS, so the end-of-game spawn cannot be the every-third
	# CAPSTONE (§19.6): that boss lands on top of the road's bodies and is not
	# counted in `end_spawns`, so it read as one body too many.
	GameState.spawn_events = 0
	var before: int = GameLoop2.stack.size()
	assert_gt(before, 0, "something walked on")
	Fixtures.shut_failure_tap()
	_ui.report(true)                      # completed, ticked nothing
	# Less what the ROAD stood up as the game ended (§19.5, `end_spawns`): those
	# are new bodies, and this is a claim about the ones that were already there.
	var walked: int = int(GameLoop2.last_result.get("end_spawns", 0))
	assert_eq(GameLoop2.stack.size() - walked, before,
		"the bodies are all still there — none of them was ticked")
	assert_true(GameState.has_played_game(_last_played_id()),
		"but the GAME is recorded as beaten")

func test_ticking_an_arrival_is_what_clears_it() -> void:
	_pick_enemies(0)
	var landed: Dictionary = GameLoop2.arrival()
	if landed.is_empty():
		pending("the run did not reach this case (landed.is_empty())")
		return
	var inst: int = int(landed["instance"])
	# Disarmed: a ticked body that dies with Split leaves two behind, so the count
	# grows where this test is about the tick landing at all.
	_disarm_board()
	var hp_before: int = int(landed.get("health", 0))
	_ui.report(true, [inst])
	# THE TICKED BODY, not the board's head count. The count used to be asserted to
	# drop, which is only USUALLY true: a boss can take the goal hit and stand
	# (more Health than one hit), and the road can stand a new body up at the end
	# of any game (§19.5, `pressure()`) — either leaves the count where it was
	# while the tick landed exactly as it should.
	var after: Dictionary = GameLoop2.entry_for(inst)
	assert_true(after.is_empty() or int(after.get("health", 0)) < hp_before,
		"the ticked body took its hit")

# The game the run last played, for the record assertions above.
func _last_played_id() -> StringName:
	return _ui._last_played_game.id if _ui._last_played_game != null else &""

# --- the hover CARD ---------------------------------------------------------
#
# An enemy, a status, an item and the enemy-turns readout all open something when
# clicked, and all four used to spend their hover on Godot's plain grey tooltip.
# They carry a condensed version of that card now (HoverCard).

func test_a_body_on_the_board_carries_a_hover_card() -> void:
	_pick_enemies(0)
	_ui.report(false)
	var inst: int = int(GameLoop2.stack[0]["instance"])
	var node: Control = _ui._board._enemy_nodes.get(inst)
	assert_not_null(node, "the body has a node on the board")
	assert_true(node.has_meta(HoverCard.META), "and the node carries a card")
	var card: Dictionary = node.get_meta(HoverCard.META)
	var e: GoalEnemyData = GameLoop2.stack[0]["enemy"]
	assert_eq(String(card.get("title", "")), e.display_name, "named as itself")
	assert_eq(card.get("art"), e.image, "with its own art")
	var lines: String = "\n".join(PackedStringArray(card.get("lines", [])))
	assert_string_contains(lines, e.goal, "the goal you'd be playing for")
	# …and NOTHING about when it swings. That was a sentence counting the squares
	# between two things the player is looking straight at.
	assert_false(lines.to_lower().contains("walking"),
		"no distance narrated on the hover: %s" % lines)

# The statuses ride as PIPS rather than as three more lines of prose.
func test_a_bodys_statuses_ride_its_hover_card_as_pips() -> void:
	_pick_enemies(0)
	GameLoop2.apply_enemy_status(&"marked", 2, "current")
	_ui.report(false)
	_ui._board.refresh()
	var inst: int = int(GameLoop2.stack[0]["instance"])
	var node: Control = _ui._board._enemy_nodes.get(inst)
	if node == null:
		pending("the run did not reach this case (node == null)")
		return
	var card: Dictionary = node.get_meta(HoverCard.META, {})
	var pips: Array = card.get("pips", [])
	assert_false(pips.is_empty(), "what is riding on it is on the card")
	var names: String = ""
	for pip in pips:
		names += String(pip.get("text", "")) + " "
	assert_string_contains(names, "Marked", "by name and stack count: %s" % names)

func test_a_carried_item_carries_a_hover_card() -> void:
	var item := ItemData.new()
	item.id = &"__test_relic__"
	item.display_name = "Test Relic"
	item.description = "It does a testable thing."
	GameState.inventory.append(item)
	_ui._refresh_items()
	# The run opens carrying a relic of its own, so the strip is picked through by
	# name rather than by index.
	var card: Dictionary = {}
	for token in _ui._items_box.get_children():
		if token.has_meta(HoverCard.META) \
				and String(token.get_meta(HoverCard.META).get("title", "")) == "Test Relic":
			card = token.get_meta(HoverCard.META)
	assert_false(card.is_empty(), "the pack token carries a card")
	assert_string_contains("\n".join(PackedStringArray(card.get("lines", []))),
		"testable thing", "with what it does on it")
	GameState.inventory.erase(item)

func test_the_pressure_readout_carries_a_hover_card() -> void:
	_ui._board.refresh()
	var panel: Control = _ui._board._pressure_panel
	assert_true(panel.has_meta(HoverCard.META), "the pressure readout carries a card")
	var card: Dictionary = panel.get_meta(HoverCard.META)
	# The strip is DIFFICULTY since 23 Oct 2026: the tier names the card, and the
	# Amulet pressure — still its own ladder — is the line under the name.
	assert_string_contains(String(card.get("title", "")),
		"Difficulty: %s" % RunDifficulty.tier_name(RunDifficulty.current_tier()),
		"named for what it is")
	var lines: Array = card.get("lines", [])
	assert_eq(lines.size(), 3, "three short lines (the owner, 23 Oct)")
	assert_string_contains("\n".join(PackedStringArray(lines)),
		"Amulet", "and it says WHY the number is what it is")

# §19.8: the strip says what ENDING this game costs — the whole bill, the +1 for
# nothing down included — and how close the next difficulty-up is. Driven
# through the real price so the strip cannot drift off it.
func test_the_strip_carries_the_end_of_game_price_and_the_boss_count() -> void:
	var board: BattlefieldView = _ui._board
	var amulet: StringName = GameState.amulet_game_id
	GameLoop2.game_in_play = true
	GameLoop2.defeated_this_game = 0
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	board.refresh()
	var owed: int = int(GameLoop2.end_of_game_price()["bodies"])
	if owed > 0:
		assert_string_contains(board._spawn_price.text, "+%d" % owed,
			"the strip names the bodies ending this game stands up")
	else:
		assert_string_contains(board._spawn_price.text, "none",
			"the strip says ending here costs nothing")
	assert_true(board._spawn_price.visible, "with a game in play the price is shown")
	assert_string_contains(board._boss_count.text, "next spawn",
		"one spawn short of the band, the strip warns the boss is next")

	# Out in the wilds (no Amulet to be near) with a body down, nothing is owed —
	# and the strip says why.
	GameState.amulet_game_id = &""
	GameLoop2.defeated_this_game = 1
	GameState.spawn_events = 0
	board.refresh()
	assert_string_contains(board._spawn_price.text, "none",
		"one body down out in the wilds stands nobody up, and the strip says so")
	assert_string_contains(board._boss_count.text, "%d spawns" % RunDifficulty.GAMES_PER_TIER,
		"and a fresh band counts the whole way down")
	var card: Dictionary = board._pressure_panel.get_meta(HoverCard.META)
	var lines: String = "\n".join(PackedStringArray(card.get("lines", [])))
	assert_string_contains(lines, "went down", "the hover card gives the reason")
	assert_string_contains(lines, "Boss", "and the count")
	GameState.amulet_game_id = amulet
	GameLoop2.defeated_this_game = 0
	GameState.spawn_events = 0

# …and the PICTURE of it, beside the line. A player recognises a body by its art
# long before they read its name, and for a while the hover had no art at all.
# A body from the roster that HAS a picture — which most of them no longer do:
# 223 of the 279 goal-enemies ship without art (docs/goal-enemy-candidates.md),
# and a test about PORTRAITS that waits for the roll to hand it an arted body
# now skips four runs in five. These tests ARRANGE the picture instead: the
# offering's enemy is swapped for one that has art BEFORE the game is picked, so
# GameLoop2 is handed the same body the screen is asked about.
func _arted_enemy() -> GoalEnemyData:
	for e in Data.all_goal_enemies():
		var enemy: GoalEnemyData = e
		if enemy.image != null and not enemy.is_boss():
			return enemy
	return null

# Put an arted body on the first offering card, and answer whether there was one
# to put there at all.
func _stand_arted_offering() -> bool:
	var arted: GoalEnemyData = _arted_enemy()
	if arted == null or _ui._choices.is_empty():
		return false
	_ui._choices[0]["enemy"] = arted
	return true

func test_the_hover_shows_the_enemys_portrait() -> void:
	if not _stand_arted_offering():
		pending("no goal-enemy in the roster has art at all")
		return
	var enemy: GoalEnemyData = _ui._choices[0]["enemy"]
	_ui._show_preview(0)
	assert_true(_ui._preview_art.visible, "hovering a card shows what is waiting there")
	assert_eq(_ui._preview_art.texture, enemy.image, "and it is that card's own enemy")
	_ui._clear_hover_grant()
	assert_false(_ui._preview_art.visible,
		"the portrait goes with the hover — it can't show a game you left")

# The Runic Dome hides what is coming, and a portrait gives that away far more
# completely than a name does.
func test_the_hover_portrait_respects_the_dome() -> void:
	if not _stand_arted_offering():
		pending("no goal-enemy in the roster has art at all")
		return
	var dome := ItemData.new()
	dome.id = &"__test_dome__"
	dome.hide_spawns = true
	GameState.inventory.append(dome)
	_ui._show_preview(0)
	assert_false(_ui._preview_art.visible, "the Dome hides the picture as well as the name")
	GameState.inventory.erase(dome)

func test_the_popup_shows_the_shields_the_game_grants() -> void:
	# The shields a game hands you used to be printed on its card. The card is the
	# cover and the name now — this is one of the facts that moved into the popup.
	var modal = _ui.open_choice(0)
	var grant: int = GameLoop2.shields_for_game(_ui._choices[0]["game"])
	assert_true(Page.text_of(modal).contains(GameState.temp_shields_text(grant)),
		"the popup states the game's shield grant: %s" % Page.text_of(modal))

# --- the HUD carries the player, and only the player -----------------------
#
# Twelve numbers in one strip is a strip nobody reads, and a charge that is only
# ever spent on an offered card was being kept a page away from the offering. The
# verbs moved under the thing they act on; Health and Shields were the last two
# left, and the BOARD was already drawing both on the hero, so the strip went
# with them.

func test_the_players_own_state_is_drawn_on_the_board() -> void:
	GameState.hp = 4
	GameState.shields = 2
	GameState.bonus_shields = 1
	_ui._refresh()
	assert_true(_ui._board._hero_hp.text.contains("%d/%d" % [GameState.hp, GameState.max_hp]),
		"the hero carries the health: %s" % _ui._board._hero_hp.text)
	# One SHIELD SPRITE per shield, both pools, permanent first — and only the
	# temporary ones carry the clock that says they go with this game.
	var shields: Array = _ui._board.standing_shields()
	assert_eq(shields.size(), 3, "one sprite per shield, both pools")
	assert_eq(_timers_on(shields[0]), 0, "the permanent one wears no clock")
	assert_eq(_timers_on(shields[1]), 1, "the temporary ones do")
	assert_eq(_timers_on(shields[2]), 1, "both of them")

# The shields that STAY are the one pool readable with no board on screen, and
# they read as the same armour the board draws rather than as a glyph of their own.
func test_the_header_shows_the_lasting_shields_as_shields() -> void:
	GameState.bonus_shields = 0
	_ui._refresh_stats()
	assert_false(_ui._shield_chip_art.visible, "no chip while there are none")
	GameState.bonus_shields = 2
	_ui._refresh_stats()
	assert_true(_ui._shield_chip_art.visible, "the sprite comes up with the pool")
	assert_eq(_ui._shield_chip_art.texture, UITheme.SHIELD_ART,
		"and it is the board's own shield art")
	assert_eq(_ui._shield_chip.text, "2", "with the count beside it")
	assert_false(_ui._health_chip.text.contains("2"),
		"and Health is left saying only Health: %s" % _ui._health_chip.text)

# The character's LEVEL, against the token in the header. Everything a level pays
# is spread across the board, the pack and the verb chips — the level itself was
# the only thing that could say "you have grown" in one glance, and the run screen
# never wrote it down anywhere.
func test_the_header_says_what_level_the_character_is() -> void:
	GameState.player_level = 1
	_ui._refresh_stats()
	assert_eq(_ui._level_chip.text, "Lv. 1", "it starts at one")
	assert_true(_ui._level_chip.visible, "and it is up from the first screen")
	GameState.player_level = 4
	_ui._refresh_stats()
	assert_eq(_ui._level_chip.text, "Lv. 4", "and it follows the level up")
	# It rides the character chip, so it is beside the token rather than adrift in
	# the header — which is what makes it read as the CHARACTER's level.
	assert_true(_ui._character_wrap.is_ancestor_of(_ui._level_chip),
		"in the same chip as the token")
	assert_true(_ui._character_wrap.is_ancestor_of(_ui._character_chip))

# THE COUNTDOWN LIVES ON THE HOVER (§7.4), not over the body: a lost run is the
# only thing that moves the board, so it is counted in those — and said in words
# here for the player who would rather not count squares.
func test_the_enemy_hover_carries_the_lost_run_countdown() -> void:
	_pick_enemies(0)
	if GameLoop2.stack.is_empty():
		pending("nothing walked on to hover over")
		return
	var entry: Dictionary = GameLoop2.stack[0]
	var card: Dictionary = _ui._board.enemy_hover(entry, entry["enemy"])
	var said := false
	for line in card.get("lines", []):
		if line is Dictionary:
			continue                       # a section header, not a fact
		if String(line).to_lower().contains(GameLoop2.strike_countdown_text(entry)):
			said = true
	assert_true(said, "the hover says when it strikes, in lost runs")

# --- the enemy hover's two sections (§7.6) --------------------------------
#
# The card carries two kinds of fact — what you must go and DO, and what the body
# does to you meanwhile — and unlabelled they ran together as one stack of
# sentences with the ⚠ as the only thing telling them apart.

# The headers a card is carrying, in order, as plain words.
func _hover_headers(card: Dictionary) -> Array:
	var out: Array = []
	for line in card.get("lines", []):
		if line is Dictionary and String(line.get("header", "")) != "":
			out.append(String(line["header"]))
	return out

func test_the_enemy_hover_heads_its_goal_section() -> void:
	_pick_enemies(0)
	if GameLoop2.stack.is_empty():
		pending("nothing walked on to hover over")
		return
	var entry: Dictionary = GameLoop2.stack[0]
	var card: Dictionary = _ui._board.enemy_hover(entry, entry["enemy"])
	assert_has(_hover_headers(card), "Goals", "the goal half is labelled")
	# And the goal itself still follows it, rather than the header replacing it.
	var lines: String = "\n".join(PackedStringArray(card.get("lines", [])))
	assert_string_contains(lines, GameLoop2.entry_goal(entry),
		"the goal is still said under its header")

func test_a_body_with_abilities_heads_them_separately() -> void:
	# ARRANGED, not hoped for: the body carries an ability off the catalogue rather
	# than the test waiting for the run's random offering to roll one.
	var armed := GoalEnemyData.new()
	armed.id = &"synthetic"
	armed.display_name = "Synthetic"
	armed.goal = "Beat it"
	armed.health = 1
	armed.damage = 1
	armed.difficulty = GoalEnemyData.Difficulty.LOW
	var known: Array = Data.all_abilities()
	assert_gt(known.size(), 0, "the abilities catalogue is served")
	if known.is_empty():
		return
	armed.abilities = [{"id": String(known[0].id), "amount": 0, "arg": "", "text": ""}]
	var inst: int = GameLoop2.spawn_to_stack(armed)
	assert_gt(inst, 0, "the body stood up on the board")
	if inst <= 0:
		return
	var entry: Dictionary = GameLoop2.entry_for(inst)
	assert_false(GameLoop2.ability_lines(entry).is_empty(),
		"and it really is carrying an ability to head")
	var headers: Array = _hover_headers(_ui._board.enemy_hover(entry, armed))
	assert_eq(headers, ["Goals", "Abilities"],
		"both sections, in the order they are read: %s" % str(headers))

func test_a_body_with_no_abilities_grows_no_empty_section() -> void:
	# An empty section is worse than none — it promises something the card does
	# not have. Built from a synthetic body so it does not ride on what rolled.
	var bare := GoalEnemyData.new()
	bare.id = &"synthetic"
	bare.display_name = "Synthetic"
	bare.goal = "Beat it"
	bare.health = 1
	bare.damage = 1
	bare.difficulty = GoalEnemyData.Difficulty.LOW
	var inst: int = GameLoop2.spawn_to_stack(bare)
	if inst <= 0:
		pending("the board had no room for the synthetic body")
		return
	var card: Dictionary = _ui._board.enemy_hover(GameLoop2.entry_for(inst), bare)
	assert_eq(_hover_headers(card), ["Goals"],
		"no abilities, so no Abilities header")

func test_a_header_never_becomes_the_plain_tooltip() -> void:
	# The fallback string Godot needs before it will ask for a custom card is
	# "title + the first FACT". A header is a label for what follows, so
	# "Synthetic\nGoals" would be a worse tooltip than the goal itself.
	var probe := Control.new()
	add_child_autofree(probe)
	HoverCard.attach(probe, {
		"title": "Synthetic",
		"lines": [{"header": "Goals"}, "Beat it"],
	})
	assert_eq(probe.tooltip_text, "Synthetic\nBeat it",
		"the header is skipped in favour of the fact under it")

# The other half of the same rule: a status the run OWNS is drawn bare, and one
# it has only BORROWED (docs/potions-design.md §5.3) wears the clock — the same
# badge, in the same corner, as the shields that go with this game.
func test_a_borrowed_status_wears_the_clock_and_an_owned_one_does_not() -> void:
	GameState.apply_status(&"strength", 1)
	_ui._refresh()
	var pips: Array = _ui._board._hero_statuses.get_children()
	assert_eq(pips.size(), 1, "one pip on the player")
	if pips.is_empty():
		return
	assert_eq(_timers_on(pips[0]), 0, "nothing is going anywhere, so no clock")
	GameState.remove_status(&"strength", 1)
	GameState.apply_status(&"strength", 2, 1)
	_ui._refresh()
	pips = _ui._board._hero_statuses.get_children()
	assert_eq(pips.size(), 1, "still one pip")
	if pips.is_empty():
		return
	assert_eq(_timers_on(pips[0]), 1, "and it says it is on loan")

# How many clock badges are drawn inside `node` — the mark UITheme.timed_art puts
# on anything that expires.
func _timers_on(node: Node) -> int:
	var found: int = 0
	for tr in node.find_children("*", "TextureRect", true, false):
		if (tr as TextureRect).has_meta(UITheme.TIMER_META):
			found += 1
	return found

func test_the_choosing_verbs_sit_under_the_offering() -> void:
	GameState.bash = 2
	GameState.transmute = 1
	GameState.scramble = 3
	GameState.dash_charges = 1
	_ui._refresh_stats()
	var text: String = Page.text_of(_ui._select_stats)
	for want in ["Bash 2", "Dash 1", "Transmute 1", "Scramble 3"]:
		assert_true(text.contains(want), "%s is under the offering: %s" % [want, text])
	# And it is genuinely inside the offering panel, not merely built.
	assert_true(_ui._select_box.is_ancestor_of(_ui._select_stats),
		"the row lives in the choose-a-game box")

# The board's own verbs get no chip row, because the board already draws all
# three — and a second row saying the same numbers is exactly the duplication the
# HUD strip was cut for.
func test_the_board_draws_its_own_verbs_and_tier() -> void:
	GameState.push = 2
	GameState.bombs = 4
	_ui._refresh()
	assert_true(_ui._board.push_face_text().contains("2"),
		"the button under the portrait carries the Push count: %s" % _ui._board.push_face_text())
	assert_true(_ui._board.push_face_text().contains(BattlefieldView.PUSH_GLYPH),
		"beside the push icon: %s" % _ui._board.push_face_text())
	assert_true(_ui._board.bomb_btn.text.contains("4"),
		"and the Bomb count: %s" % _ui._board.bomb_btn.text)
	# The owner, 11 Nov 2026: no words, an icon and the number; the name is the
	# hover's to say.
	assert_false(_ui._board.push_face_text().contains("Push"), "no word on the button")
	assert_false(_ui._board.bomb_btn.text.contains("Bomb"), "nor on the bomb")
	assert_true(String(_ui._board.hero_verb_hover(&"push").get("title", "")).contains("Push"),
		"the hover names it")
	assert_eq(String(_ui._board.hero_verb_hover(&"bomb").get("subtitle", "")), "4 left",
		"and carries the number")
	assert_true(_ui._board._hero_verbs.get_index() > _ui._board._hero_hp.get_index(),
		"and both stand under the player's picture")
	assert_true(_ui._board._size_label.text.contains(
		RunDifficulty.tier_name(RunDifficulty.current_tier())),
		"and the pressure bar carries the tier: %s" % _ui._board._size_label.text)
	# Nothing in the overworld's own chip row repeats them.
	var chips: String = Page.text_of(_ui._select_stats)
	for dup in ["Push", "Bombs", "Tier"]:
		assert_false(chips.contains(dup), "%s isn't drawn twice: %s" % [dup, chips])

func test_a_spendable_charge_is_a_button_and_an_empty_one_is_not() -> void:
	# ALL FOUR VERB CHARGES, not just Scramble. Every chip in `_refresh_select_stats`
	# that carries a `fire` callable is a button when its count is above zero, and
	# since Bash and Transmute stopped being readouts that is four of them. Zeroing
	# Scramble alone left whatever the run had arrived here holding — the Dash that
	# beating the opening game pays, or the Bash the starting character came with —
	# so "no charges" was never actually set up, and the assertion held only while
	# the character and the opening happened to leave all of them empty.
	GameState.scramble = 0
	GameState.dash_charges = 0
	GameState.bash = 0
	GameState.transmute = 0
	_ui._refresh_stats()
	assert_eq(_buttons_in(_ui._select_stats).size(), 0,
		"no charges -> nothing to press")
	GameState.scramble = 1
	_ui._refresh_stats()
	var labels: Array = []
	for b in _buttons_in(_ui._select_stats):
		labels.append(String(b.text))
	assert_true("\n".join(labels).contains("Scramble 1"),
		"a charge that can be fired from here is a button: %s" % str(labels))

func test_a_verb_or_luck_at_zero_is_not_drawn_and_keys_always_are() -> void:
	# The owner, 5 Nov 2026: "only show stats like bash when the player has them" —
	# Bash, Dash, Transmute, Scramble and Luck; Keys kept drawn at zero.
	GameState.scramble = 0
	GameState.dash_charges = 0
	GameState.bash = 0
	GameState.transmute = 0
	GameState.keys = 0
	_ui._refresh_stats()
	var text: String = Page.text_of(_ui._select_stats)
	for gone in ["Bash", "Dash", "Transmute", "Scramble"]:
		assert_false(text.contains(gone), "%s at 0 is not drawn: %s" % [gone, text])
	assert_true(text.contains("Keys 0"), "Keys still show at 0: %s" % text)
	if Stats.get_value(&"luck") != 0:
		pending("the run arrived with Luck already moved")
		return
	assert_false(text.contains("Luck"), "Luck at 0 is not drawn: %s" % text)
	GameState.bash = 1
	GameState.add_item(Data.get_item2(&"clover"))     # +1 Luck
	_ui._refresh_stats()
	text = Page.text_of(_ui._select_stats)
	assert_true(text.contains("Bash 1"), "a charge brings its chip back: %s" % text)
	assert_true(text.contains("Luck %d" % Stats.get_value(&"luck")), "and Luck shows once moved: %s" % text)

func test_loot_lives_in_its_own_window_beside_the_pack() -> void:
	# Scrolls used to be tokens on the pack strip. Pills doubled the kinds and the
	# per-game drop made carrying nine ordinary (§4.3), so loot moved into a window
	# of its own — opened from a toggle at the end of the strip's row, which is
	# where the count of what you are carrying now lives.
	GameState.add_scroll_loot(&"scroll_of_teleportation")
	_ui._refresh_items()
	assert_true(_ui._inv_wrap.is_ancestor_of(_ui._items_box), "the relics are still a strip")
	assert_false(Page.text_of(_ui._items_box).contains("Read"),
		"and the strip is relics only — loot is not on it")
	var toggle: String = Page.text_of(_ui._loot_toggle_box)
	assert_true(toggle.contains("Loot"), "the toggle says what it opens: %s" % toggle)
	assert_true(toggle.contains("1/%d" % GameState.LOOT_CAPACITY),
		"and how full the pack is: %s" % toggle)
	assert_null(_ui._loot_panel, "the window starts closed")

func test_the_loot_window_opens_onto_a_full_3x3_over_the_left_column() -> void:
	GameState.add_scroll_loot(&"scroll_of_teleportation")
	GameState.add_pill_loot(&"luck_up")
	_ui._loot_window.open = true
	_ui._refresh_items()
	assert_not_null(_ui._loot_panel, "opening it mounts the panel")
	if _ui._loot_panel == null:
		return
	# On the PAGE, not inside the pack — opening it must not re-flow the column the
	# board is in.
	assert_true(_ui.is_ancestor_of(_ui._loot_panel), "it floats over the page")
	assert_false(_ui._inv_wrap.is_ancestor_of(_ui._loot_panel),
		"and not inside the pack panel")
	var grid: LootGrid = _find_grid(_ui._loot_panel)
	assert_not_null(grid, "the window is a grid")
	if grid == null:
		return
	assert_eq(grid.grid_columns(), 3, "three across")
	# ALWAYS nine. The empties are how the window says how much room is left, and
	# they are what keeps it a grid rather than a row that wraps.
	assert_eq(grid.get_child_count(), GameState.LOOT_CAPACITY,
		"nine slots whatever is in them")
	var text: String = Page.text_of(_ui._loot_panel)
	assert_true(text.contains("Use"), "each carried piece can be spent from here: %s" % text)
	assert_true(text.contains("Unidentified Pill"),
		"an unlearned colour says only what it looks like: %s" % text)

func test_the_loot_window_lands_on_the_board() -> void:
	# It drops out of its own button: the pack strip sits on top of the board, so
	# the window opens onto the board under it rather than across the page.
	GameState.add_pill_loot(&"luck_up")
	_ui._loot_window.open = true
	_ui._refresh_items()
	await wait_frames(2)
	assert_not_null(_ui._loot_panel)
	if _ui._loot_panel == null:
		return
	var panel: Rect2 = _ui._loot_panel.get_global_rect()
	var board: Rect2 = _ui._stage_panel.get_global_rect()
	assert_almost_eq(panel.get_center().x, board.get_center().x, 3.0,
		"centred across the board rather than pinned to a corner of it")
	assert_gt(panel.position.y, board.position.y - 1.0, "and starting at its top")
	assert_gt(panel.position.x, _ui._left_col.get_global_rect().end.x - 1.0,
		"which is the pack's side of the page, not the offering's")

func test_the_loot_window_stays_on_screen() -> void:
	GameState.add_pill_loot(&"luck_up")
	_ui._loot_window.open = true
	_ui._refresh_items()
	await wait_frames(2)
	if _ui._loot_panel == null:
		pending("the run did not reach this case (_ui._loot_panel == null)")
		return
	var panel: Rect2 = _ui._loot_panel.get_global_rect()
	var screen: Vector2 = _ui.get_viewport_rect().size
	assert_gt(panel.position.y, ModalScaffold.reserved_top - 1.0,
		"clear of the header bar, which is drawn over everything")
	assert_lt(panel.end.y, screen.y + 1.0, "and the whole of it fits the window")
	assert_lt(panel.end.x, screen.x + 1.0)

# The PACK's grid: a LootGrid, which is a Container rather than a GridContainer
# since the pack could have bags on it (docs/loot-passives.md §6).
func _find_grid(node: Node) -> LootGrid:
	if node is LootGrid:
		return node
	for c in node.get_children():
		var found: LootGrid = _find_grid(c)
		if found != null:
			return found
	return null

# --- The grid you can rearrange (§4.3) -------------------------------------
#
# The drag is driven through the same three virtuals Godot calls on a real one
# (`_get_drag_data` on the source, `_can_drop_data` / `_drop_data` on the target),
# because that is the whole of the contract — everything above them is the OS
# moving a mouse, and everything below them is GameState.

func _open_loot_grid() -> LootGrid:
	_ui._loot_window.open = true
	_ui._refresh_items()
	return _find_grid(_ui._loot_panel) as LootGrid

# What is in a slot, by id — the question every one of these tests is really
# asking. `GameState.loot_layout()` is what puts a slot back together with the
# array index the run addresses a piece by; the two stopped being the same number
# when the grid started allowing holes.
func _id_in_slot(slot: int) -> StringName:
	var index: int = GameState.loot_index_at_slot(slot)
	if index < 0:
		return &""
	return StringName(GameState.loot_items[index].get("id", ""))

func test_a_carried_piece_can_be_dragged_onto_another_and_they_swap() -> void:
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	GameState.add_pill_loot(&"luck_up")
	var grid: LootGrid = _open_loot_grid()
	assert_not_null(grid, "the window is a LootGrid")
	if grid == null:
		return
	var first: StringName = _id_in_slot(0)
	var second: StringName = _id_in_slot(1)
	var from: LootSlot = grid.get_child(0)
	var onto: LootSlot = grid.get_child(1)

	var payload = from._get_drag_data(Vector2.ZERO)
	assert_true(payload is Dictionary, "a filled slot hands over a payload")
	assert_eq(String((payload as Dictionary).get("kind", "")), "loot_move",
		"and it says it is a piece being rearranged")
	assert_true(onto._can_drop_data(Vector2.ZERO, payload), "another slot takes it")
	onto._drop_data(Vector2.ZERO, payload)

	assert_eq(_id_in_slot(0), second, "the two changed places")
	assert_eq(_id_in_slot(1), first)

func test_a_piece_can_be_dragged_into_any_empty_slot() -> void:
	# THE POINT OF THE GRID. A slot used to be a position in a dense array, so an
	# empty one past the end meant "the end" and a piece dragged into the far corner
	# slid back to third place. Where a piece sits is a fact about the piece now, so
	# the corner is a place it can be — and the slot it came from is allowed to stay
	# empty. See GameState.loot_layout.
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	GameState.add_pill_loot(&"luck_up")
	var held: int = GameState.loot_items.size()
	var moving: StringName = _id_in_slot(0)
	var grid: LootGrid = _open_loot_grid()
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	var payload = grid.get_child(0)._get_drag_data(Vector2.ZERO)
	var far: LootSlot = grid.get_child(GameState.LOOT_CAPACITY - 1)
	assert_true(far._can_drop_data(Vector2.ZERO, payload), "an empty slot takes it")
	far._drop_data(Vector2.ZERO, payload)
	assert_eq(GameState.loot_items.size(), held, "nothing was gained or lost")
	assert_eq(_id_in_slot(GameState.LOOT_CAPACITY - 1), moving,
		"the piece is in the corner it was dropped in")
	assert_eq(GameState.loot_index_at_slot(0), -1,
		"and the slot it left stays empty — a hole in the middle is an arrangement, "
		+ "not a bug to be tidied away")

func test_an_arrangement_survives_the_grid_being_redrawn() -> void:
	# The grid rebuilds from scratch on every change, so an arrangement the view was
	# merely remembering would be gone by the next redraw.
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	GameState.add_pill_loot(&"luck_up")
	var grid: LootGrid = _open_loot_grid()
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	var moving: StringName = _id_in_slot(0)
	var payload = grid.get_child(0)._get_drag_data(Vector2.ZERO)
	grid.get_child(7)._drop_data(Vector2.ZERO, payload)
	grid.rebuild()
	assert_eq(_id_in_slot(7), moving, "the run remembers where it was put")
	var cell: LootSlot = grid.get_child(7)
	assert_true(cell.is_filled(), "and the redrawn grid draws it there")
	assert_false((grid.get_child(0) as LootSlot).is_filled(),
		"with the slot it left still empty")

func test_a_piece_stays_where_it_was_put_when_another_is_spent() -> void:
	# The array closes up when a piece leaves it — that is what keeps `use_loot`
	# addressable — and the arrangement must not close up with it.
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	GameState.add_pill_loot(&"luck_up")
	GameState.add_pill_loot(&"health_up")
	var grid: LootGrid = _open_loot_grid()
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	# Put the third piece in the far corner, then destroy the first.
	var payload = grid.get_child(2)._get_drag_data(Vector2.ZERO)
	grid.get_child(8)._drop_data(Vector2.ZERO, payload)
	var parked: StringName = _id_in_slot(8)
	GameState.remove_loot_at(GameState.loot_index_at_slot(0))
	assert_eq(_id_in_slot(8), parked,
		"the piece in the corner is still in the corner — the array shifted, "
		+ "the grid did not")

func test_the_whole_cell_is_what_follows_the_cursor() -> void:
	# A drag used to be the bare capsule, which read as the art coming loose from
	# its tile and gave the player nothing to line up against the slot they were
	# aiming at. It is the cell now: same border, same art, same name.
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var grid: LootGrid = _open_loot_grid()
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	var cell: LootSlot = grid.get_child(0)
	var preview: Control = grid.drag_preview(cell)
	assert_not_null(preview, "a filled cell has a preview")
	if preview == null:
		return
	var body: Control = preview.get_child(0)
	assert_true(body is PanelContainer,
		"and it is a whole cell — a panel, not a loose texture")
	assert_eq(body.size.x, float(LootSlot.CELL_W),
		"at the size the slot draws one, so it covers the slot it is aimed at")
	assert_true(Page.text_of(preview).contains(LootSystem.display_name(GameState.loot_items[0])),
		"carrying the piece's name with it: %s" % Page.text_of(preview))
	# A real drag hands this to the viewport, which owns it from then on; built here
	# it belongs to nobody, so this test has to be the one to take it away.
	preview.free()

# THE PIECE IN YOUR HAND IS THE SIZE OF THE SLOT UNDER IT. A pack with bags on it
# is shrunk to fit its box, and a full-size cell held over it read as a piece that
# would not fit the slot it was aimed at.
func test_the_piece_in_hand_takes_the_size_of_the_pack_under_it() -> void:
	var grid := LootGrid.new()
	grid.allow_reorder = true
	add_child_autofree(grid)
	grid.rebuild()
	await wait_frames(2)
	grid._scale = 0.6
	var inside: Vector2 = grid.get_global_rect().get_center()
	assert_almost_eq(LootGrid.scale_under(inside), 0.6 * grid.get_global_transform().get_scale().x,
		0.001, "over the pack, the pack's own drawn scale")
	assert_eq(LootGrid.scale_under(grid.get_global_rect().end + Vector2(500, 500)), -1.0,
		"and off every pack, nothing to match")
	var holder := LootGrid.PiecePreview.new()
	add_child_autofree(holder)
	holder.home = 0.8
	LootGrid._fit_preview(holder, 0.6)
	assert_almost_eq(holder.scale.x, 0.6, 0.001, "the preview is drawn at the size it will land at")

# REARRANGING IS NOT LOCKED MID-REPORT (§4.3): the report step can be an hour of
# someone else's game, and it is when a player sorts their pack. Binning still is.
func test_the_pack_can_be_rearranged_mid_report_but_not_binned() -> void:
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	GameState.add_pill_loot(&"luck_up")
	_ui._loot_window.open = true
	_ui._loot_window.rebuild(true)
	var grid: LootGrid = _find_grid(_ui._loot_panel) as LootGrid
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	assert_false(grid.locked, "the pack is not held still")
	assert_true(grid.allow_reorder, "pieces can be moved and turned")
	assert_true(grid.can_drag_from(grid.get_child(0)), "a carried piece can be picked up")
	assert_false(grid.can_trash({"kind": "loot_move", "from": 0, "index": 0}),
		"but nothing leaves the pack until the game has been reported")

# A BAG SAYS WHAT IT DOES WHEN YOU HOVER IT, on its tab and its empty cells.
func test_an_attached_bag_has_a_hover_card() -> void:
	GameState.loot_items.clear()
	var bag_id: StringName = &""
	for b in Data.all_bags():
		if b is BagData:
			bag_id = b.id
			break
	if bag_id == &"" or not GameState.add_bag_loot(bag_id):
		pending("no bag could be attached")
		return
	var grid := LootGrid.new()
	grid.allow_reorder = true
	add_child_autofree(grid)
	grid.rebuild()
	var bag_def: BagData = Data.get_bag(bag_id)
	var slot: Control = grid.get_child(GameState.bag_slot_start(0))
	assert_true(slot.has_meta(HoverCard.META), "an empty bag cell carries a hover card")
	var cfg: Dictionary = slot.get_meta(HoverCard.META, {})
	assert_eq(cfg.get("title", ""), bag_def.display_name, "naming the bag")
	assert_true(str(cfg.get("lines", [])).contains("Adds %d slot" % bag_def.cell_count()),
		"and saying what it does: %s" % str(cfg.get("lines", [])))
	var handles: Array = grid.get_children(true).filter(func(c): return c is LootGrid.BagHandle)
	assert_eq(handles.size(), 1, "the bag has a tab")
	if not handles.is_empty():
		assert_true((handles[0] as Control).has_meta(HoverCard.META), "and so does its tab")

# …AND ITS TAB DOES NOT COVER A PIECE'S NAME (29 Dec 2026: "CH RECH GRIT…").
func test_a_name_in_a_bag_starts_past_the_bag_s_tab() -> void:
	GameState.loot_items.clear()
	if not GameState.add_bag_loot(&"leather_bag"):
		pending("no bag could be attached")
		return
	GameState.take_loot_entry_at({"type": "scroll", "id": &"scroll_of_teleportation"},
		GameState.bag_slot_start(0))
	var grid := LootGrid.new()
	grid.allow_reorder = true
	add_child_autofree(grid)
	grid.rebuild()
	await wait_process_frames(3)
	var tab: Control = grid.get_children(true).filter(
		func(c): return c is LootGrid.BagHandle)[0]
	var slot: LootSlot = grid.get_child(GameState.bag_slot_start(0))
	var label: Label = slot.find_child("PieceName", true, false)
	assert_not_null(label, "the piece is in the bag's first cell")
	if label == null:
		return
	label.text = "BLECH RECH GRIT BLOTO"
	grid._relayout()
	await wait_process_frames(1)
	assert_gte(label.get_global_rect().position.x, tab.get_global_rect().end.x,
		"a long name starts where the tab ends")
	label.text = "Fire"
	grid._relayout()
	await wait_process_frames(1)
	assert_almost_eq(label.get_global_rect().get_center().x, slot.get_global_rect().get_center().x,
		1.0, "a short one stays centred")
	# A piece wearing a +X: the name AND its number move past the tab together.
	GameState.loot_items.clear()
	GameState.take_loot_entry_at({"type": "card", "id": &"cleave", "rarity": "Common",
		"roll": 2, "roll_known": true}, GameState.bag_slot_start(0))
	grid.rebuild()
	await wait_process_frames(2)
	slot = grid.get_child(GameState.bag_slot_start(0))
	var row: Control = slot.find_child("NameRow", true, false)
	assert_not_null(row, "it wears its number")
	if row == null:
		return
	(row.get_child(0) as Label).text = "Curse of the Bellows"
	grid._relayout()
	await wait_process_frames(2)
	tab = grid.get_children(true).filter(func(c): return c is LootGrid.BagHandle)[0]
	assert_gte((row.get_child(0) as Control).get_global_rect().position.x,
		tab.get_global_rect().end.x, "the name starts where the tab ends")
	assert_lte((row.get_child(1) as Control).get_global_rect().end.x,
		slot.get_global_rect().end.x + 1.0, "and the number is still on the tile")

func test_loot_cannot_be_rearranged_mid_report() -> void:
	GameState.add_scroll_loot(&"scroll_of_fire")
	GameState.add_pill_loot(&"luck_up")
	var grid: LootGrid = _open_loot_grid()
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	grid.locked = true
	assert_null(grid.get_child(0)._get_drag_data(Vector2.ZERO),
		"a locked grid hands over nothing — loot cannot move between "
		+ "'played the game' and 'said what happened'")

func test_the_drop_modal_puts_the_piece_in_the_slot_it_was_dragged_to() -> void:
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	var offer := {"type": "pill", "id": &"luck_up", "horse": false}
	var modal := LootDropModal.open(_ui, offer)
	await wait_frames(2)
	var grid: LootGrid = _find_grid(modal) as LootGrid
	assert_not_null(grid, "the drop modal shows the pack as a grid")
	if grid == null:
		return
	assert_eq(grid.get_child_count(), GameState.LOOT_CAPACITY,
		"all nine of it, so a full pack says so by having nowhere to drop")
	# The MIDDLE of the grid, with nothing beside it — the slot a dense array could
	# never have put it in.
	var target: LootSlot = grid.get_child(4)
	var payload := {"kind": "loot_take", "entry": offer, "offer": 0}
	assert_true(target._can_drop_data(Vector2.ZERO, payload), "an empty slot takes the offer")
	target._drop_data(Vector2.ZERO, payload)
	# THE SCREEN PLACES ITS OWN TAKES: with several offers, and uses and bins between
	# them, the slot a piece was dropped into stops meaning anything the moment the
	# next one moves. So the piece is in the pack already, at the slot it was given.
	assert_eq(GameState.loot_items.size(), 2, "the piece is in the pack")
	var placed: int = GameState.loot_index_at_slot(4)
	assert_gt(placed, -1, "in the slot it was dragged to, not shuffled up to the end")
	if placed < 0:
		return
	assert_eq(String(GameState.loot_items[placed].get("type", "")), "pill")

func test_an_offer_cannot_be_dropped_onto_a_piece_already_carried() -> void:
	# "Put it here" onto an occupied slot has no answer that isn't a guess about
	# which of the two the player meant to move. The empty slots are the targets.
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	var offer := {"type": "pill", "id": &"luck_up", "horse": false}
	var modal := LootDropModal.open(_ui, offer)
	await wait_frames(2)
	var grid: LootGrid = _find_grid(modal) as LootGrid
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	var payload := {"kind": "loot_take", "entry": offer, "offer": 0}
	assert_false(grid.get_child(0)._can_drop_data(Vector2.ZERO, payload),
		"the slot holding the scroll refuses it")
	assert_true(grid.get_child(1)._can_drop_data(Vector2.ZERO, payload),
		"and there is always a free one to take it while the pack has room")
	modal.leave()

func test_a_full_pack_refuses_the_drop() -> void:
	GameState.loot_items.clear()
	for i in range(GameState.LOOT_CAPACITY):
		GameState.add_pill_loot(&"luck_up")
	var modal := LootDropModal.open(_ui, {"type": "scroll", "id": &"scroll_of_fire"})
	await wait_frames(2)
	var grid: LootGrid = _find_grid(modal) as LootGrid
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	assert_false(grid.get_child(0)._can_drop_data(Vector2.ZERO,
		{"kind": "loot_take", "entry": {"type": "scroll", "id": &"scroll_of_fire"}, "offer": 0}),
		"there is nowhere for a tenth piece to go, which is what makes "
		+ "'leave it' a real answer")
	modal.leave()

func test_the_page_logs_what_a_drop_screen_placed() -> void:
	# The pieces are already in the pack by the time the page hears about them, so
	# its job is the log and the redraw.
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	var before: int = GameLog.messages.size() if "messages" in GameLog else 0
	_ui._note_loot_taken([{"type": "pill", "id": &"luck_up", "horse": false}])
	assert_eq(GameState.loot_items.size(), 1,
		"it does NOT take them again — the screen already placed them")
	if "messages" in GameLog:
		assert_gt(GameLog.messages.size(), before, "and it writes down what was kept")

# --- Spending and binning from the drop screen (§4.3) ----------------------
#
# A full pack used to leave exactly two answers to a payout: leave it, or close
# the modal, go and spend something, and never get the payout back. Everything on
# that screen can be spent or binned from it now, the offered piece included.

# --- Saying what the piece did (§4.3) --------------------------------------
#
# A use USED TO END ON A SCREEN — the piece's art, its lines, and a Done button —
# and that screen is gone. It asked the player to acknowledge a thing they had
# just chosen to do, and it did so with a full-screen panel over the board the
# piece had only that moment changed: the fire it lit, the body it stunned and the
# square it teleported you to were all behind the report describing them.
#
# What replaces it is not silence. Every effect line was ALREADY going to the run
# log before the screen drew it a second time, so the log is unchanged; the few
# facts the log did not carry are written there now too, and the one fact a player
# might act on immediately — that an unidentified piece has just been learned —
# is a TOAST, which is on screen rather than in a panel on the far side of it.

# Everything written to the run log since `from`, as one string.
func _log_since(from: int) -> String:
	var out: Array = []
	for i in range(from, GameLog.messages.size()):
		out.append(String(GameLog.messages[i].get("text", "")))
	return "\n".join(PackedStringArray(out))

# Everything pushed to the toasts since `from`, as one string.
func _toasts_since(from: int) -> String:
	var out: Array = []
	for entry in Notifications.history.slice(from):
		out.append(String(entry.get("text", "")))
	return "\n".join(PackedStringArray(out))

# USING A PIECE SAYS WHAT IT DID. The modal used to close the instant the piece
# resolved, leaving the answer to "what did that do to me" as a log line under a
# board that had just changed — findable only by going and reading it.
func test_taking_a_pill_says_what_it_did_before_it_closes() -> void:
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"health_up")
	GameState.set_max_hp(20, false)
	GameState.set_hp(5)
	var log_from: int = GameLog.messages.size()
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._on_read()
	await wait_frames(2)
	assert_true(is_instance_valid(modal), "the outcome is on a screen, not only in the log")
	assert_string_contains(Page.text_of(modal).to_lower(), "health",
		"and it names what happened")
	assert_string_contains(_log_since(log_from), "Health",
		"which is the same thing the log got")

func test_learning_a_capsule_is_said_where_the_player_is_looking() -> void:
	# The one fact worth a TOAST rather than a log line: swallowing an unknown
	# capsule to find out what it was IS the minigame (§4.3), and the answer must
	# not land only in a panel the player has to go and read.
	PillSystem.unidentify(&"luck_up")
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var toast_from: int = Notifications.history.size()
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	var before: String = Page.text_of(modal)
	assert_true(before.contains("Unidentified"),
		"it goes in a gamble: %s" % before.substr(0, 80))
	modal._on_read()
	await wait_frames(2)
	assert_string_contains(_toasts_since(toast_from), "know",
		"and the lesson is toasted, not buried")
	assert_true(PillSystem.is_identified(&"luck_up"),
		"the capsule really is learned now")

func test_a_pill_already_known_teaches_nothing_and_says_nothing() -> void:
	# The other half: a toast that fires on every use would be noise, so it is
	# tied to the piece actually having been a gamble.
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"health_up")
	if not PillSystem.is_identified(&"health_up"):
		PillSystem.identify(&"health_up")
	var toast_from: int = Notifications.history.size()
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._on_read()
	await wait_frames(2)
	assert_false(_toasts_since(toast_from).contains("know"),
		"nothing was learned, so nothing is announced")

# --- the board off the board (the owner, 28 Oct 2026) ------------------------
#
# PROCESS frames, not wait_frames: the page's check rides SceneTree.process_frame,
# and wait_frames counts physics frames, several of which can pass in one.

# A covering screen stood up by hand: a CanvasLayer on the page at the haul
# screen's number, with a full-rect panel in it.
func _cover_board() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = UITheme.Layer.POST_COMBAT
	var panel := Panel.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(panel)
	_ui.add_child(layer)
	return layer

# NO COMBAT BUTTON: a screen over the board is put away by its own Hide. The
# peek itself still works, for an aim armed under a screen (the test below).
func test_a_covered_board_raises_no_combat_button() -> void:
	_pick_solo(0)
	var cover := _cover_board()
	await wait_process_frames(3)
	assert_null(_ui.find_child("CombatButton", true, false), "nothing called Combat is built")
	_ui.peek_board(false)
	assert_false(cover.visible, "the peek still takes a screen off the board")
	_ui._peek_back()
	assert_true(cover.visible, "and Back puts it back")
	cover.queue_free()

func test_an_aim_armed_under_a_screen_shows_the_board_and_gives_it_back() -> void:
	await wait_frames(3)
	var stood: Vector2 = _ui._board._field.global_position
	# Pommel Strike off the reward screen: the target was armed on a board nobody
	# could see. Now the board is shown for the aim, and the screen comes back when
	# the aim is done.
	_pick_solo(0)
	var cover := _cover_board()
	var stub := Node.new()
	var script := GDScript.new()
	script.source_code = "extends Node\nfunc throw_cancelled() -> void:\n\tpass\nfunc put_away() -> void:\n\tpass\n"
	script.reload()
	stub.set_script(script)
	add_child_autofree(stub)
	var entry: Dictionary = {"type": "potion", "id": Data.all_potions()[0].id}
	if not _ui.begin_loot_throw(stub, entry):
		cover.queue_free()
		pending("the board had no square to throw at")
		return
	assert_false(cover.visible, "the board is shown for the aim")
	assert_true(_ui._peek_for_aim)
	# ONE PROMPT, ONE CANCEL: the board's strip has both, so no bar over the pack.
	assert_null(_ui.find_child("BoardPeekBar", true, false), "no second way back")
	assert_true(_ui._board.aim_btn.visible, "the strip's Cancel is the way out")
	await wait_frames(3)
	assert_eq(_ui._board._field.global_position, stood, "and arming it does not move the board")
	assert_gt(_ui._board._badge_layer.get_index(), _ui._board._arrow_layer.get_index(),
		"the bodies' numbers stand over the lit squares")
	_ui._board.disarm()
	assert_gt(_ui._board._arrow_layer.get_index(), _ui._board._badge_layer.get_index(),
		"and under the push arrows once the aim is away")
	await wait_process_frames(3)
	assert_true(cover.visible, "and the screen it came from is back once the aim is put away")
	assert_false(_ui.is_peeking())
	cover.queue_free()

# THE PACK MOVES WHILE A THROW IS AIMED (found by the play bot, 4 Dec 2026). The
# use screen and the board each kept the SLOT the bottle was armed from, and a
# piece taken out ahead of it moved every index after it down one — so the click
# spent whatever slid into the slot (a Scroll of Identify) and the aimed bottle
# stayed in the pack. Both now keep the piece and ask where it is when it lands.
func _pack_for_a_throw() -> Dictionary:
	GameState.loot_items.clear()
	var throwable: PotionData = null
	for p in Data.all_potions():
		if _ui._board.begin_loot_throw({"type": "potion", "id": p.id}):
			_ui._board.disarm(false)
			throwable = p
			break
	if throwable == null:
		return {}
	var scrolls: Array = Data.all_scrolls()
	GameState.add_scroll_loot(scrolls[0].id)
	GameState.add_potion_loot(throwable.id)
	GameState.add_scroll_loot(scrolls[1].id)
	return GameState.loot_items[1]

func test_a_throw_spends_the_bottle_aimed_when_the_pack_shifts_under_it() -> void:
	_pick_solo(0)
	_disarm_board()
	var bottle: Dictionary = _pack_for_a_throw()
	if bottle.is_empty():
		pending("no potion had a square to land on")
		return
	var last: Dictionary = GameState.loot_items[2]
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 1, _ui)
	await wait_frames(2)
	modal._arm_throw()
	assert_true(_ui._board.is_aiming(), "the bottle is aimed")
	GameState.remove_loot_at(0)
	assert_true(_ui._board.is_aiming(), "a different piece leaving does not put the aim away")
	assert_eq(_ui._board._throw_index, 0, "and the aim follows the bottle down a slot")
	var cells: Array = _ui._board.aim_cells(_ui._board.throw_request())
	_ui._board._click_cell(cells[0])
	await wait_frames(2)
	assert_eq(GameState.loot_index_of(bottle), -1, "the bottle aimed is the piece spent")
	assert_ne(GameState.loot_index_of(last), -1, "and the scroll that slid into its slot is still carried")
	if is_instance_valid(modal):
		modal._finish()

func test_a_bottle_that_leaves_the_pack_mid_aim_takes_the_aim_with_it() -> void:
	_pick_solo(0)
	_disarm_board()
	var bottle: Dictionary = _pack_for_a_throw()
	if bottle.is_empty():
		pending("no potion had a square to land on")
		return
	var toast_from: int = Notifications.history.size()
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 1, _ui)
	await wait_frames(2)
	modal._arm_throw()
	GameState.remove_loot_at(1)
	await wait_frames(2)
	assert_false(_ui._board.is_aiming(), "nothing left in hand, nothing left aimed")
	assert_eq(GameState.loot_items.size(), 2, "and neither scroll was spent in its place")
	assert_true(_toasts_since(toast_from).contains("no longer in your pack"),
		"it says why: %s" % _toasts_since(toast_from))
	assert_false(is_instance_valid(modal) and modal.is_inside_tree() and modal.visible,
		"and the screen for it is gone, not waiting on a choice it can't offer")

# A SCREEN OPENED ON A PIECE THAT HAS SINCE LEFT THE PACK, armed anyway (found by
# the play bot, 10 Dec 2026: two use screens were open on one wand, the first zap
# used it up, and the second then armed its aim). The board put the aim away as it
# armed it, before the page had noted which screen was waiting, so the cancel
# reached nobody, and the screen hid itself to wait for a click that could never
# come. It has to say the piece is gone and close, with nothing left waiting.
func test_a_throw_armed_for_a_piece_already_gone_leaves_nothing_waiting() -> void:
	_pick_solo(0)
	_disarm_board()
	var bottle: Dictionary = _pack_for_a_throw()
	if bottle.is_empty():
		pending("no potion had a square to land on")
		return
	var toast_from: int = Notifications.history.size()
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 1, _ui)
	await wait_frames(2)
	GameState.remove_loot_at(1)
	modal._arm_throw()
	await wait_frames(2)
	assert_false(_ui._board.is_aiming(), "nothing is aimed")
	assert_null(_ui._throw_modal, "and no screen is left waiting on a throw")
	assert_eq(GameState.loot_items.size(), 2, "neither scroll was spent in its place")
	assert_true(_toasts_since(toast_from).contains("no longer in your pack"),
		"it says why: %s" % _toasts_since(toast_from))
	assert_false(is_instance_valid(modal) and modal.is_inside_tree() and modal.visible,
		"and the screen for it is gone")

func test_a_teleport_says_where_it_put_you() -> void:
	# THE PIECE THAT USED TO SAY NOTHING. A teleport is the one op on either
	# consumable that resolves nowhere near the system that owns it — read_scroll and
	# take_pill hand back a REQUEST and are finished — so it contributed no log line
	# at all and Telepills came out the far end of a use reporting "Nothing happens."
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"telepills")
	var was: StringName = GameState.current_game_id
	var log_from: int = GameLog.messages.size()
	var toast_from: int = Notifications.history.size()
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._on_read()
	await wait_frames(2)
	var said: String = _log_since(log_from) + "\n" + _toasts_since(toast_from)
	assert_false(said.contains("nothing happens"),
		"the piece that moves you is not a piece that did nothing: %s" % said)
	assert_true(said.contains("Teleported to") or said.contains("fizzles"),
		"it says where you ended up, or why you did not move: %s" % said)
	if GameState.current_game_id != was:
		assert_true(said.contains("from the Amulet"),
			"and how far out that is, which is the fact the op is about: %s" % said)

func test_the_teleport_screen_comes_up_before_the_move() -> void:
	# The owner, 28 Oct 2026: "have the teleport screen popup before the player gets
	# teleported, not after". The use screen says where you are going while the
	# run is still where it was, and Done is what moves it.
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"telepills")
	var was: StringName = GameState.current_game_id
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._on_read()
	await wait_frames(2)
	if not "\n".join(PackedStringArray(modal._outcome_logs)).contains("Teleported to"):
		modal._finish()
		pending("the teleport fizzled on this map, so there was no move to hold")
		return
	assert_eq(GameState.current_game_id, was, "the screen is up and the run has not moved")
	assert_true(_ui._choice_modal == null or not is_instance_valid(_ui._choice_modal),
		"and the next game's card has not opened over it")
	modal._finish()
	await wait_frames(2)
	assert_ne(GameState.current_game_id, was, "Done is what moves it")

func test_a_piece_that_does_nothing_at_all_still_says_so() -> void:
	# Silence after a click reads as a click that did not register. A piece whose
	# ops ALL no-opped writes nothing to the log, so that one case is toasted.
	#
	# ARRANGED at the report itself rather than by hunting for a piece that happens
	# to no-op: whether an Amnesia has anything to forget rides on what this run
	# has identified, so driving the modal was testing the run's luck as much as
	# the rule. `_outcome_logs` empty IS the empty case, by definition.
	#
	# IDENTIFIED on purpose. "Nothing happens" is the sentence for a piece the
	# player KNOWS did nothing; an unidentified one that no-ops says ??? instead,
	# because there the silence might be the piece and might be the mask (see
	# test_an_unknown_piece_with_no_visible_effect_stays_unknown).
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	ScrollSystem.identify(&"scroll_of_fire", false)
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._outcome_logs = []
	modal._requests = []
	modal._report_outcome()
	await wait_frames(2)
	assert_true(is_instance_valid(modal),
		"the report puts the outcome on a screen rather than closing on it")
	assert_string_contains(Page.text_of(modal).to_lower(), "nothing happens",
		"and the empty case is stated rather than passing in silence")
	modal._finish()

func test_a_piece_that_did_something_is_not_announced_as_doing_nothing() -> void:
	# The other side of the same rule: the toast is for silence, so a piece whose
	# lines reached the log must not also be reported as having done nothing.
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._outcome_logs = ["The front column catches."]
	modal._requests = []
	var toast_from: int = Notifications.history.size()
	modal._report_outcome()
	await wait_frames(2)
	assert_false(_toasts_since(toast_from).to_lower().contains("nothing happens"),
		"it did something, and the log already carries what")

func test_the_log_names_the_pieces_echo_chamber_replayed() -> void:
	# Echo Chamber's copies resolve into the SAME merged logs as the piece's own, so
	# without naming them the log is four pieces' worth of effects and no account
	# of where three of them came from.
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	GameState.add_pill_loot(&"health_up")
	LootSystem.use_loot(0)          # something for the relic to copy
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	if GameState.loot_echo_depth() <= 0:
		pending("no Echo Chamber in the catalog — nothing to assert")
		return
	var log_from: int = GameLog.messages.size()
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._on_read()
	await wait_frames(2)
	assert_string_contains(_log_since(log_from), "Echo Chamber also used",
		"the log says whose lines those are")

func test_backing_out_of_a_use_says_nothing_about_what_it_did() -> void:
	# Cancel is not a use. A piece that was never spent must report nothing.
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	var done := [false]
	modal.finished.connect(func(): done[0] = true)
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._finish()
	await wait_frames(2)
	assert_true(done[0], "cancelling closes it outright")
	assert_eq(GameState.loot_items.size(), 1, "and the piece is still in the pack")

# CHOOSING SOMETHING YOU OWN HAPPENS IN THE PACK (the owner, 18 Oct 2026): a use
# that asks "which of your pieces" puts its screen away, lights the pieces up where
# they sit, and a click on one is the answer — the Bomb's shape, not a popup.
func _use_modal_asking(req: Dictionary) -> Node:
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._requests = [req]
	modal._process_next_request()
	await wait_frames(2)
	return modal

func _pack_slot_for(entry: Dictionary) -> LootSlot:
	if _ui._loot_panel == null:
		return null
	for n in _ui._loot_panel.find_children("*", "LootSlot", true, false):
		var slot := n as LootSlot
		if slot.visible and slot.slot_index >= 0 and is_same(slot.entry, entry):
			return slot
	return null

func _click(control: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	control._gui_input(ev)

func test_destroying_loot_is_chosen_by_clicking_it_in_the_pack() -> void:
	GameState.loot_items.clear()
	for i in range(3):
		GameState.add_pill_loot(&"luck_up")
	var a: Dictionary = GameState.loot_items[1]
	var b: Dictionary = GameState.loot_items[2]
	var modal: Node = await _use_modal_asking({"kind": "destroy_loot", "count": 2,
		"candidates": [a, b]})
	assert_false(modal.visible, "the use screen gets out of the way, as it does for a throw")
	assert_not_null(_ui.owned_pick(), "and the pack is waiting for the answer")
	assert_true(_ui._loot_window.open, "with the pack open to click in")
	var slot: LootSlot = _pack_slot_for(a)
	assert_not_null(slot, "the candidate is a cell of the pack itself")
	if slot == null:
		return
	assert_false(slot.grid.can_drag_from(slot), "nothing moves while the pack is answering")
	_click(slot)
	await wait_frames(2)
	assert_eq(GameState.loot_items.size(), 3, "one of two chosen: nothing is destroyed yet")
	assert_true(_ui.owned_pick().is_selected(a), "but it is marked")
	_click(_pack_slot_for(b))
	await wait_frames(2)
	assert_eq(GameState.loot_items.size(), 1, "the click that met the count destroyed both")
	assert_false(GameState.loot_items.any(func(e): return is_same(e, a) or is_same(e, b)))
	assert_null(_ui.owned_pick(), "and the pick is over")
	assert_true(is_instance_valid(modal) and modal.visible,
		"the use screen comes back to say what happened")
	if is_instance_valid(modal):
		modal._finish()

func test_a_piece_that_is_not_a_candidate_cannot_be_chosen() -> void:
	GameState.loot_items.clear()
	for i in range(2):
		GameState.add_pill_loot(&"luck_up")
	var used: Dictionary = GameState.loot_items[0]
	var other: Dictionary = GameState.loot_items[1]
	var modal: Node = await _use_modal_asking({"kind": "destroy_loot", "count": 1,
		"candidates": [other]})
	var slot: LootSlot = _pack_slot_for(used)
	assert_not_null(slot)
	if slot == null:
		return
	assert_lt(slot.modulate.a, 1.0, "it is dimmed")
	_click(slot)
	await wait_frames(2)
	assert_eq(GameState.loot_items.size(), 2, "and clicking it does nothing")
	assert_not_null(_ui.owned_pick(), "the pick still waits for a real answer")
	_ui.owned_pick().finish()
	await wait_frames(2)
	if is_instance_valid(modal):
		modal._finish()

func test_charging_a_relic_is_chosen_on_the_relic_strip() -> void:
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var relic: ItemData = null
	for it in Data.all_items2():
		if it is ItemData and it.is_charged():
			relic = it
			break
	if relic == null:
		pending("no charged relic in the catalog to stand on the strip")
		return
	relic = GameState.add_item(relic)
	# Empty, so it has room: a full one is not offered (a charge on it would be lost).
	relic.current_charge = 0
	var modal: Node = await _use_modal_asking({"kind": "charge_loot", "amount": 1,
		"candidates": [relic]})
	assert_false(modal.visible)
	assert_true(_ui.owned_pick().candidate_for(relic) != null, "the relic is the candidate")
	_ui.owned_pick().choose(relic)
	await wait_frames(2)
	assert_null(_ui.owned_pick(), "one click answers a pick of one")
	assert_true(is_instance_valid(modal) and modal.visible)
	if is_instance_valid(modal):
		modal._finish()

# OFFERING / BLOODLETTING: ONE PICK PER CHARGE (the owner, 17 Nov 2026): the pick
# comes back for each charge, so two can go to two things — or both to one.
func test_each_charge_is_its_own_pick() -> void:
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var relic: ItemData = null
	for it in Data.all_items2():
		if it is ItemData and it.is_charged() and it.max_charge() >= 2:
			relic = it
			break
	if relic == null:
		pending("no relic with a bar of two or more to stand on the strip")
		return
	relic = GameState.add_item(relic)
	relic.current_charge = 0
	var modal: Node = await _use_modal_asking({"kind": "charge_loot", "amount": 2,
		"candidates": [relic]})
	_ui.owned_pick().choose(relic)
	await wait_frames(2)
	assert_not_null(_ui.owned_pick(), "the second charge is a second pick")
	assert_eq(relic.current_charge, 1, "the first landed already")
	_ui.owned_pick().choose(relic)
	await wait_frames(2)
	assert_null(_ui.owned_pick(), "two charges, two picks, done")
	assert_eq(relic.current_charge, 2)
	assert_true(is_instance_valid(modal) and modal.visible)
	if is_instance_valid(modal):
		modal._finish()

func test_identify_takes_any_copy_of_an_unknown_kind() -> void:
	PillSystem.unidentify(&"luck_up")
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"health_up")
	GameState.add_pill_loot(&"luck_up")
	GameState.add_pill_loot(&"luck_up")
	var first: Dictionary = GameState.loot_items[1]
	var copy: Dictionary = GameState.loot_items[2]
	var modal: Node = await _use_modal_asking({"kind": "identify_loot", "count": 1,
		"candidates": [first]})
	assert_not_null(_ui.owned_pick())
	_click(_pack_slot_for(copy))
	await wait_frames(2)
	assert_true(PillSystem.is_identified(&"luck_up"), "the copy stood for its kind")
	if is_instance_valid(modal):
		modal._finish()

# SCARE MONSTER'S PICK IS ON THE BOARD (the owner, 18 Oct 2026): the bodies light
# up as for a Bomb and a click on one is the choice.
func test_scare_monster_is_aimed_by_clicking_bodies_on_the_board() -> void:
	GameLoop2.stack.clear()
	var a: int = GameLoop2.summon(Data.get_goal_enemy_any(&"monkey"), Vector2i(3, 0))
	var b: int = GameLoop2.summon(Data.get_goal_enemy_any(&"monkey"), Vector2i(3, 1))
	_ui._board.refresh()
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var modal: Node = await _use_modal_asking({"kind": "stun_enemies", "count": 2})
	assert_false(modal.visible, "the use screen gets out of the way")
	assert_eq(_ui._board.body_pick, _ui.owned_pick(), "the board is the one being asked")
	var lit: Array = _ui._board.armed_targets()
	assert_true(lit.has(a) and lit.has(b), "every body is lit to be chosen")
	_ui._board.click_enemy(a, GameLoop2.entry_for(a), 3)
	await wait_frames(2)
	assert_false(GameLoop2.is_stunned(GameLoop2.entry_for(a)), "one of two: nothing yet")
	assert_null(_ui._info_popup, "and the click chose rather than opening its card")
	_ui._board.click_enemy(b, GameLoop2.entry_for(b), 3)
	await wait_frames(2)
	assert_true(GameLoop2.is_stunned(GameLoop2.entry_for(a)), "the second click stunned both")
	assert_true(GameLoop2.is_stunned(GameLoop2.entry_for(b)))
	assert_null(_ui._board.body_pick, "the board lets go")
	assert_true(is_instance_valid(modal) and modal.visible, "and the use screen says so")
	if is_instance_valid(modal):
		modal._finish()

# UNDER A DROP SCREEN THE PICK IS MADE IN THAT SCREEN'S PACK (the owner, 15 Nov
# 2026: Identify read on the "You are cursed" screen "had its own thing" rather
# than the pack's selection). The page's loot window is under the drop screen, so
# the drop screen's own 3x3 lights up and takes the click.
func _drop_slot_for(drop: Node, entry: Dictionary) -> LootSlot:
	for n in drop.find_children("*", "LootSlot", true, false):
		var slot := n as LootSlot
		if slot.visible and slot.slot_index >= 0 and is_same(slot.entry, entry):
			return slot
	return null

func test_under_the_drop_screen_the_pick_is_made_in_its_pack() -> void:
	GameState.loot_items.clear()
	for i in range(2):
		GameState.add_pill_loot(&"luck_up")
	var target: Dictionary = GameState.loot_items[1]
	var drop := LootDropModal.open(_ui, {"type": "scroll", "id": &"scroll_of_fire"})
	_ui._drop_modal = drop
	await wait_frames(2)
	var modal: Node = await _use_modal_asking({"kind": "destroy_loot", "count": 1,
		"candidates": [target]})
	assert_not_null(_ui.owned_pick(), "the pack is asked")
	assert_false(modal.visible, "the use screen gets out of the way")
	assert_eq(drop._grid.pick, _ui.owned_pick(), "in the drop screen's own pack")
	assert_gt(_ui.owned_pick().layer, UITheme.Layer.DROP, "its banner over the drop screen")
	var slot := _drop_slot_for(drop, target)
	assert_not_null(slot, "the candidate is a cell of that pack")
	if slot != null:
		_click(slot)
		await wait_frames(2)
		assert_false(GameState.loot_items.any(func(e): return is_same(e, target)),
			"the click chose it")
		assert_null(_ui.owned_pick(), "and the pick is over")
		assert_null(drop._grid.pick, "the drop screen's pack is its own again")
	if is_instance_valid(modal):
		modal._finish()
	_ui._drop_modal = null
	drop.queue_free()
	await wait_frames(2)

func test_identify_on_the_curse_screen_is_chosen_in_its_pack() -> void:
	PillSystem.unidentify(&"luck_up")
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var pill: Dictionary = GameState.loot_items[0]
	var curse: Dictionary = GameState.curse_entry(Data.all_curse_cards()[0].id)
	var drop := LootDropModal.open_curse(_ui, curse)
	_ui._drop_modal = drop
	await wait_frames(2)
	var modal: Node = await _use_modal_asking({"kind": "identify_loot", "count": 1,
		"candidates": [pill]})
	assert_not_null(_ui.owned_pick(), "Identify asks in the pack")
	assert_eq(drop._grid.pick, _ui.owned_pick(), "the curse screen's pack")
	var slot := _drop_slot_for(drop, pill)
	assert_not_null(slot)
	if slot != null:
		_click(slot)
		await wait_frames(2)
		assert_true(PillSystem.is_identified(&"luck_up"), "the click identified it")
	if is_instance_valid(modal):
		modal._finish()
	_ui._drop_modal = null
	drop.queue_free()
	await wait_frames(2)

# THE REWARDS SCREEN TOO (owner, 5 Nov 2026): a Scroll of Identify read there
# "doesn't show anything until you get back to the combat grid" — the pick went to
# the page's pack, which the post-game screen covers.
func test_under_the_rewards_screen_identify_asks_in_the_use_screen() -> void:
	PillSystem.unidentify(&"luck_up")
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var screen := PostCombatScreen.open(_ui,
		{"game": _ui._choices[0]["game"], "beaten": true, "escaped": false,
			"amulet": false, "res": {}}, [], false)
	_ui._post_screen = screen
	var modal: Node = await _use_modal_asking({"kind": "identify_loot", "count": 1,
		"candidates": [GameState.loot_items[0]]})
	assert_null(_ui.owned_pick(), "the hidden pack is not asked")
	assert_true(modal.visible, "the use screen asks in its own grid, on top")
	modal._finish()
	screen.dismiss()
	_ui._post_screen = null
	await wait_frames(2)

func _find_use_modal() -> Node:
	for c in _ui.get_children():
		if c is CanvasLayer and c.layer == LootDropModal.USE_LAYER:
			for k in c.get_children():
				if k.has_method("_on_read"):
					return k
	return null

func _full_pack() -> void:
	GameState.loot_items.clear()
	for i in range(GameState.LOOT_CAPACITY):
		GameState.add_pill_loot(&"luck_up")

func test_a_carried_piece_can_be_spent_from_the_drop_screen() -> void:
	_full_pack()
	var modal := LootDropModal.open(_ui, {"type": "scroll", "id": &"scroll_of_fire"})
	await wait_frames(2)
	assert_true(GameState.loot_is_full(), "the pack starts full")
	modal._use_carried(0)
	await wait_frames(2)
	var use_modal: Node = _find_use_modal()
	assert_not_null(use_modal, "the Use button opens the same modal the window does")
	if use_modal == null:
		return
	use_modal._on_read()
	await wait_frames(2)
	assert_eq(GameState.loot_items.size(), GameState.LOOT_CAPACITY - 1,
		"spending one from here frees the slot the offer needs")
	assert_false(GameState.loot_is_full())
	assert_false(modal._answered,
		"and the drop is still on the table — spending is not answering it")
	# The use modal now ENDS ON ITS OUTCOME: what the piece did is a screen, so
	# spending one from here leaves it standing until the player presses Done.
	assert_true(is_instance_valid(use_modal),
		"it stays up to say what the piece did")
	use_modal._finish()
	await wait_frames(2)
	modal.leave()

func test_the_offered_piece_can_be_used_without_ever_being_carried() -> void:
	# The answer every roguelike gives to a full bag: drink it where you stand.
	_full_pack()
	var held: int = GameState.loot_items.size()
	var modal := LootDropModal.open(_ui, {"type": "pill", "id": &"health_up", "horse": false})
	await wait_frames(2)
	# Tracked through the signal rather than off the modal: answering frees it, so
	# reading a field back off it afterwards is reading a freed object.
	var fired := [false]
	var taken_answer := [["unset"]]
	modal.answered.connect(func(taken: Array):
		fired[0] = true
		taken_answer[0] = taken)
	modal._use_offer(0)
	await wait_frames(2)
	var use_modal: Node = _find_use_modal()
	assert_not_null(use_modal, "the offer opens the same spend screen a carried piece does")
	if use_modal == null:
		return
	use_modal._on_read()
	await wait_frames(2)
	assert_eq(GameState.loot_items.size(), held,
		"it costs no slot — it never entered the pack")
	# The spend screen ends on its OUTCOME, so the drop resolves when the player
	# walks off that rather than on the press that spent the piece.
	assert_true(is_instance_valid(use_modal),
		"the spend screen stays up to say what the piece did")
	use_modal._finish()
	await wait_frames(2)
	assert_true(fired[0], "and leaving it resolves the drop with it")
	assert_eq(taken_answer[0], [],
		"and nothing is reported as kept: the page has nothing to collect")

func test_using_the_offer_identifies_it_like_any_other_use() -> void:
	# Spending it where you stand is spending it: the gamble pays the same lesson.
	PillSystem.ensure_colors()
	assert_false(PillSystem.is_identified(&"health_up"))
	var modal := LootDropModal.open(_ui, {"type": "pill", "id": &"health_up", "horse": false})
	await wait_frames(2)
	modal._use_offer(0)
	await wait_frames(2)
	var use_modal: Node = _find_use_modal()
	if use_modal == null:
		return
	use_modal._on_read()
	await wait_frames(2)
	assert_true(PillSystem.is_identified(&"health_up"),
		"a colour taken on the spot is a colour learned")

func test_binning_the_offer_is_leaving_it() -> void:
	var modal := LootDropModal.open(_ui, {"type": "scroll", "id": &"scroll_of_fire"})
	await wait_frames(2)
	var kept := [["unset"]]
	modal.answered.connect(func(taken: Array): kept[0] = taken)
	var grid: LootGrid = _find_grid(modal) as LootGrid
	assert_not_null(grid)
	if grid == null:
		return
	var payload := {"kind": "loot_take",
		"entry": {"type": "scroll", "id": &"scroll_of_fire"}, "offer": 0}
	assert_true(grid.can_trash(payload), "the bin takes the offer")
	grid.trash(payload)
	assert_eq(kept[0], [], "which is 'Leave it', said with the hands — nothing was kept")

func test_binning_a_carried_piece_asks_before_destroying_it() -> void:
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	GameState.add_pill_loot(&"luck_up")
	var grid: LootGrid = _open_loot_grid()
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	# The payload the grid's own cells hand over: the SLOT it is leaving and the
	# index of the piece, which are two different numbers now that a pack can have
	# holes in it — and the bin destroys a piece, so it reads the index.
	var bagged := {"kind": "loot_move", "from": 0, "index": 0}
	assert_true(grid.can_trash(bagged), "the bin takes a carried piece")
	grid.trash(bagged)
	await wait_frames(2)
	assert_eq(GameState.loot_items.size(), 2,
		"nothing is destroyed on the drop alone — the bin is the one gesture here "
		+ "that gives nothing back, so it asks")
	var confirm: ConfirmPanel = _find_confirm(_ui)
	assert_not_null(confirm, "and this is what asks")
	if confirm == null:
		return
	confirm._on_ok.call()
	assert_eq(GameState.loot_items.size(), 1, "saying yes destroys it")
	confirm.dismiss()

func test_nothing_can_be_binned_mid_report() -> void:
	GameState.add_pill_loot(&"luck_up")
	var grid: LootGrid = _open_loot_grid()
	if grid == null:
		pending("the page has no loot grid up to drag into")
		return
	grid.locked = true
	assert_false(grid.can_trash({"kind": "loot_move", "from": 0, "index": 0}),
		"loot cannot leave the pack between 'played the game' and 'said what happened'")

# --- A payout of several pieces at once (§4.3) -----------------------------
#
# Mom's Coin Purse is four pills, and Sacred Bark doubles what a grant pays. One
# offer per screen answered that by shovelling the rest into the pack and silently
# dropping whatever did not fit — which is the one thing the nine-piece cap exists
# to make into a decision.

func test_a_payout_of_several_pieces_asks_about_all_of_them_at_once() -> void:
	GameState.loot_items.clear()
	var offers: Array = []
	for i in range(4):
		offers.append({"type": "pill", "id": &"luck_up", "horse": false})
	var modal := LootDropModal.open(_ui, offers)
	await wait_frames(2)
	assert_eq(modal._offers.size(), 4, "all four are on the table")
	var text: String = Page.text_of(modal)
	assert_true(text.contains("4"), "and the screen says so: %s" % text.substr(0, 80))
	modal.leave()

func test_each_offer_is_taken_on_its_own_terms() -> void:
	GameState.loot_items.clear()
	var offers: Array = [
		{"type": "pill", "id": &"luck_up", "horse": false},
		{"type": "scroll", "id": &"scroll_of_fire"},
		{"type": "pill", "id": &"health_up", "horse": false},
	]
	var modal := LootDropModal.open(_ui, offers)
	await wait_frames(2)
	modal._take_offer(offers[1], 0, 1)
	assert_eq(modal._offers.size(), 2, "the one that was taken leaves the table")
	assert_eq(String(GameState.loot_items[0].get("id", "")), "scroll_of_fire",
		"and it is the one that was dragged, not the first on the table — "
		+ "four identical unidentified capsules cannot be told apart by entry")
	modal.leave()

func test_take_all_stops_at_the_cap_rather_than_dropping_the_rest() -> void:
	# The silent loss this whole path exists to prevent.
	GameState.loot_items.clear()
	for i in range(7):
		GameState.add_pill_loot(&"luck_up")
	var offers: Array = []
	for i in range(4):
		offers.append({"type": "scroll", "id": &"scroll_of_fire"})
	var modal := LootDropModal.open(_ui, offers)
	await wait_frames(2)
	var kept := [[]]
	modal.answered.connect(func(taken: Array): kept[0] = taken)
	modal.take()
	await wait_frames(2)
	assert_eq(GameState.loot_items.size(), GameState.LOOT_CAPACITY, "it fills the pack")
	# The screen stays open on the leftovers rather than throwing them away behind
	# the player's back — which is the whole reason a payout this size has to ask.
	assert_true(is_instance_valid(modal) and not modal._answered,
		"and it is still open, because two pieces are still on the table")
	if not is_instance_valid(modal):
		return
	assert_eq(modal._offers.size(), 2, "the two that did not fit")
	assert_eq(modal._taken.size(), 2, "and it is holding the two that did")
	# The report comes when the screen closes, not on every take.
	modal.leave()
	await wait_frames(2)
	assert_eq(kept[0].size(), 2, "which is what the page is told to log")

func test_the_reward_screen_carries_the_same_record_the_window_does() -> void:
	# "The only difference should be the loot reward on the left" — the fold at the
	# foot of the pack is part of the inventory, so it is on both.
	PillSystem.ensure_colors()
	PillSystem.identify(&"luck_up")
	var modal := LootDropModal.open(_ui, {"type": "scroll", "id": &"scroll_of_fire"})
	await wait_frames(2)
	var text: String = Page.text_of(modal)
	assert_true(text.contains("Known this run"),
		"the reward screen carries the record too: %s" % text.substr(0, 120))
	modal.leave()

func test_the_record_is_one_fold_shared_by_both_surfaces() -> void:
	# A fold shut in the window and open on the reward screen would be two answers
	# to one question.
	LootDiscoveries.open = false
	_ui._loot_window.discoveries_open = true
	assert_true(LootDiscoveries.open,
		"the window's own name for it writes through to the shared flag")
	var modal := LootDropModal.open(_ui, {"type": "scroll", "id": &"scroll_of_fire"})
	await wait_frames(2)
	assert_true(Page.text_of(modal).contains("▾"),
		"so the reward screen opens it unfolded too")
	modal.leave()
	LootDiscoveries.open = false

func test_the_record_never_names_an_unlearned_colour() -> void:
	# The rule the whole section exists under, checked on the class that owns it now.
	PillSystem.ensure_colors()
	PillSystem.identify(&"luck_up")
	var known: Array = LootDiscoveries.known_pills()
	var ids: Array = []
	for entry in known:
		ids.append(StringName(entry.get("id", "")))
	assert_true(ids.has(&"luck_up"), "what was learned is listed")
	assert_false(ids.has(&"bad_trip"),
		"and what was not is never named — nine known colours must not tell you "
		+ "what the tenth is")

func test_a_relic_granting_loot_asks_instead_of_filling_the_pack() -> void:
	# GameState.offer_loot rolls the pieces and hands them to whoever is listening;
	# the page queues them as one question.
	GameState.loot_items.clear()
	_ui._drop_queue.clear()
	GameState.offer_loot("pill", 4)
	assert_true(GameState.loot_items.is_empty(),
		"nothing is pushed into the pack behind the player's back")
	assert_eq(_ui._drop_queue.size(), 1, "it is one question, not four")
	var queued = _ui._drop_queue[0].get("loot")
	assert_true(queued is Array, "carrying all four offers")
	assert_eq((queued as Array).size(), 4)
	_ui._drop_queue.clear()

func test_a_loot_grant_still_lands_directly_when_nothing_is_listening() -> void:
	# Headless runs, PlaySession2 and the unit tests have no screen to ask on, and
	# offer_loot has to stay a pure state change there.
	GameState.loot_items.clear()
	GameState.loot_offered.disconnect(_ui._on_loot_offered)
	GameState.offer_loot("pill", 3)
	assert_eq(GameState.loot_items.size(), 3,
		"with nobody connected it grants directly, as add_loot always did")
	GameState.loot_offered.connect(_ui._on_loot_offered)

func _find_confirm(node: Node) -> ConfirmPanel:
	if node is ConfirmPanel:
		return node
	for c in node.get_children():
		var found: ConfirmPanel = _find_confirm(c)
		if found != null:
			return found
	return null

# A CARRIED PIECE IS READ FROM ITS HOVER, NOT FROM A CARD. Clicking one used to
# open a LootInfoCard, which said the same things the Use screen already leads
# with — so the read-only screen went and the hover is what carries the fast read.
func test_a_carried_piece_carries_its_hover_and_opens_no_card() -> void:
	GameState.add_pill_loot(&"luck_up")
	_ui._refresh_items()
	await wait_frames(2)
	assert_false(_ui.has_method("open_loot_card"),
		"the click-to-read card for loot is gone")
	var hover: Dictionary = LootSystem.hover_card(GameState.loot_items[0])
	assert_false(String(hover.get("title", "")).is_empty(),
		"and the hover is what reads it instead")

func test_the_loot_toggle_carries_the_count_and_says_when_it_is_full() -> void:
	GameState.loot_items.clear()
	for i in range(GameState.LOOT_CAPACITY):
		GameState.add_pill_loot(&"luck_up")
	_ui._refresh_items()
	var text: String = Page.text_of(_ui._loot_toggle_box)
	assert_true(text.contains("9/9"), "the toggle carries the count: %s" % text)
	var btn: Button = _ui._loot_toggle_box.get_node_or_null("MiniPackButton")
	assert_not_null(btn)
	if btn == null:
		return
	assert_true(btn.tooltip_text.contains("Full"),
		"and says the next payout has nowhere to go, before the drop asks")

# The owner, 11 Nov 2026: the pack panel is the item inventory and a SMALL loot
# inventory side by side, not a strip with a purple bar under it.
func test_the_pack_panel_is_split_into_items_and_a_mini_loot_pack() -> void:
	GameState.add_pill_loot(&"luck_up")
	_ui._refresh_items()
	assert_eq(_ui._loot_toggle_box.get_parent(), _ui._items_box.get_parent(),
		"the mini pack stands on the item strip's own row")
	assert_gt(_ui._loot_toggle_box.get_index(), _ui._items_box.get_index(),
		"to its right")
	var btn: Button = _ui._loot_toggle_box.get_node_or_null("MiniPackButton")
	assert_not_null(btn, "and it is a button")
	if btn == null:
		return
	assert_false(_ui._loot_window.open, "the window starts shut")
	btn.pressed.emit()
	assert_true(_ui._loot_window.open, "clicking the small pack opens the loot window")

func test_the_full_inventory_shows_items_loot_stats_and_resources() -> void:
	GameState.add_pill_loot(&"luck_up")
	GameState.bombs = 3
	_ui._refresh_items()
	var full: Button = _ui._loot_toggle_box.find_child("FullInventoryButton", true, false)
	assert_not_null(full, "the button for it stands beside the mini pack")
	if full == null:
		return
	full.pressed.emit()
	assert_not_null(_ui._full_inventory, "and opens the full inventory")
	var text: String = Page.text_of(_ui._full_inventory)
	for word in ["Items", "Loot", "Stats", "Resources", "Health", "Bombs  3", "Statuses", "Curses", "Level"]:
		assert_true(text.contains(word), "it shows %s: %s" % [word, text])
	_ui._full_inventory.close()
	assert_null(_ui._full_inventory, "and closing it lets go")

# The owner, 15 Nov 2026: clicking an item in the full inventory, then clicking
# away from its card, should leave you in the full inventory.
func test_an_items_card_opens_over_the_full_inventory_and_returns_to_it() -> void:
	var item: ItemData = Data.all_items2()[0]
	GameState.add_item(item)
	var full: Node = _ui.show_full_inventory()
	var row: Button = null
	for b in full.find_children("*", "HoverButton", true, false):
		if Page.text_of(b).contains(item.display_name):
			row = b
	assert_not_null(row, "the item has a row")
	if row == null:
		return
	row.pressed.emit()
	assert_not_null(_ui._item_card, "its card opens")
	assert_true(is_instance_valid(full) and _ui._full_inventory == full,
		"over the full inventory, which stays")
	_ui._item_card.close()
	await wait_frames(2)
	assert_true(is_instance_valid(full) and _ui._full_inventory == full,
		"closing the card lands back in it")
	full.close()

# The owner, 20 Nov 2026: using something in the full inventory keeps you there
# unless it sends you somewhere else.
func test_using_loot_in_the_full_inventory_keeps_it_open() -> void:
	GameState.add_pill_loot(&"luck_up")
	var full: Node = _ui.show_full_inventory()
	var grid: LootGrid = full.find_children("*", "LootGrid", true, false)[0]
	grid.use_requested.emit(0)
	await wait_frames(2)
	assert_true(is_instance_valid(full) and _ui.full_inventory_open(),
		"the use screen opens over the full inventory, which stays")
	full.close()

# The owner, 20 Nov 2026: the full inventory shows the loot on the floor, and it
# can be picked up and put down from there.
func test_the_full_inventory_lists_and_picks_up_the_floor() -> void:
	var entry: Dictionary = GameState.roll_loot_entry("pill")
	var cell: Vector2i = GameLoop2.random_free_cell()
	if cell == GameLoop2.OFF_FIELD:
		pending("no free square on this board")
		return
	GameLoop2.place_drop(cell, entry)
	var full: Node = _ui.show_full_inventory()
	assert_eq(full.floor_cells(), [cell], "the piece on the floor is listed")
	assert_true(Page.text_of(full).contains("On the floor  (1)"), Page.text_of(full))
	assert_eq(full.find_children("*", "FloorLoot", true, false).size(), 1, "as a token")
	var grid: LootGrid = full.find_children("*", "LootGrid", true, false)[0]
	assert_true(grid.allow_floor_take, "the pack takes pieces off the floor")
	var before: int = GameState.loot_items.size()
	grid.floor_take_requested.emit(GameLoop2.drop_at(cell)["loot"], 0, cell)
	assert_eq(GameState.loot_items.size(), before + 1, "picked up into the pack")
	assert_false(GameLoop2.has_drop(cell), "and gone from the floor")
	await wait_frames(2)
	assert_true(Page.text_of(full).contains("On the floor  (0)"), "the section redraws")
	# …and back down again.
	var zone = full.find_child("Floor", true, false)
	var data := {"kind": "loot_move", "from": 0, "index": GameState.loot_items.size() - 1}
	assert_true(zone._can_drop_data(Vector2.ZERO, data), "a pack piece can be put down here")
	zone._drop_data(Vector2.ZERO, data)
	assert_eq(GameState.loot_items.size(), before, "out of the pack")
	assert_eq(GameLoop2.drops.size(), 1, "onto the floor")
	full.close()

func test_tab_opens_and_shuts_the_loot_window() -> void:
	# The `backpack` action existed in project.godot with nothing on the overworld
	# listening for it.
	GameState.add_pill_loot(&"luck_up")
	assert_false(_ui._loot_window.open, "it starts shut")
	var ev := InputEventAction.new()
	ev.action = &"backpack"
	ev.pressed = true
	_ui._unhandled_input(ev)
	assert_true(_ui._loot_window.open, "Tab opens it")
	_ui._unhandled_input(ev)
	assert_false(_ui._loot_window.open, "and Tab shuts it again")

func test_tab_is_ignored_while_a_drop_is_being_decided() -> void:
	var modal := LootDropModal.open(_ui, {"type": "pill", "id": &"luck_up", "horse": false})
	_ui._drop_modal = modal
	await wait_frames(2)
	var ev := InputEventAction.new()
	ev.action = &"backpack"
	ev.pressed = true
	_ui._unhandled_input(ev)
	assert_false(_ui._loot_window.open,
		"the pack behind a drop modal is not what the key is about")
	modal.leave()
	_ui._drop_modal = null

func test_the_window_records_what_the_run_has_learned() -> void:
	# The identification minigame with a record of itself (§4.3): a colour learned
	# on game three has to be readable on game eleven.
	PillSystem.ensure_colors()
	PillSystem.identify(&"luck_up")
	_ui._loot_window.open = true
	_ui._loot_window.discoveries_open = true
	_ui._refresh_items()
	var text: String = Page.text_of(_ui._loot_panel)
	assert_true(text.contains("Known this run"), "the fold is there: %s" % text)
	var learned: PillData = Data.get_pill(&"luck_up")
	assert_true(text.contains(learned.display_name),
		"and it names the colour that was learned: %s" % text)

func test_the_window_counts_unlearned_colours_rather_than_naming_them() -> void:
	# Naming them would hand back exactly the deduction the three sitting-out
	# colours exist to prevent.
	PillSystem.ensure_colors()
	PillSystem.identify(&"luck_up")
	_ui._loot_window.open = true
	_ui._loot_window.discoveries_open = true
	_ui._refresh_items()
	var text: String = Page.text_of(_ui._loot_panel)
	var unknown: PillData = Data.get_pill(&"bad_trip")
	if unknown != null and not PillSystem.is_identified(&"bad_trip"):
		assert_false(text.contains(unknown.display_name),
			"an unlearned pill is never named: %s" % text)
	assert_true(text.contains("unlearned"), "it is counted instead: %s" % text)

# TWO BUTTONS, TWO DESTINATIONS, TWO NAMES. Both of these used to say `🗺 Map`
# and both called `open_map`, so the offering's button and the header's button
# raised the same 865-star chart — and the ladder that actually answers "where
# does this road go" arrived as a window on top of it. The chart is the Map and it
# is the header's; the ladder is the Optimal Path and it is the offering's.
func test_the_offering_opens_the_optimal_path_and_the_header_opens_the_map() -> void:
	# Anywhere in the offering's box: since 10 Dec 2026 it shares a line with the
	# title, laid over it (Overworld2._fit_select_head), rather than a row of its own.
	# Since 17 Dec the offering IS the Optimal Path and that button hides it; once
	# hidden, it is the button that brings it back.
	if _ui._offer_path_wanted():
		_ui.set_offer_path_hidden(true)
	var found: Button = null
	for b in _ui._select_box.find_children("*", "Button", true, false):
		if String((b as Button).text).contains("Optimal Path"):
			found = b
	assert_not_null(found, "the offering's own button opens the road it is choosing a step of")
	assert_false(String(found.text if found != null else "").contains("Map"),
		"and it does not also call itself the Map")
	assert_true(String(_ui._header_map_btn.text).contains("Map"),
		"while the header's button is the Map: %s" % _ui._header_map_btn.text)

# The Optimal Path is the LADDER ALONE — no star chart under it. The chart is one
# button away in the header, and raising 865 stars to answer "which of these three
# roads" is the thing that button is for, not this one.
func test_the_optimal_path_opens_the_ladder_without_the_chart() -> void:
	var modal = _ui.open_optimal_path()
	assert_not_null(modal, "the offering's button opens a ladder")
	if modal == null:
		return
	assert_null(modal._atlas, "and no star chart underneath it")
	assert_true(String(modal._title if modal._title != "" else "→  Optimal Path to the Amulet")
		.contains("Optimal Path"), "which says what it is")

# …AND FROM THE HEADER, which is the only one of the two that is up mid-game: the
# offering panel is put away the moment you commit, and "where does this game
# leave me" is worth asking hardest while you are standing on the board.
func test_the_map_opens_from_the_header_while_a_game_is_in_play() -> void:
	assert_not_null(_ui._header_map_btn, "the header carries a Map button")
	var kids: Array = _ui._header.get_children()
	var map_at: int = kids.find(_ui._header_map_btn)
	var menu_at: int = -1
	for i in range(kids.size()):
		if kids[i] is MenuButton:
			menu_at = i
	assert_gt(map_at, -1, "it is in the header row")
	assert_eq(map_at, menu_at - 1, "immediately left of the menu")
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "a game is in play")
	assert_true(_ui._header_map_btn.visible, "and the button is still there")
	var modal = _ui.open_map()
	assert_not_null(modal, "which opens the map from inside the game")
	Page.leave_post_game(_ui)

# The header's mid-game map must not star the last offering's cards: those three
# games are not on offer any more, and the map's whole job is where you go NEXT.
func test_the_mid_game_map_stars_nothing() -> void:
	_pick_enemies(0)
	var modal = _ui.open_map()
	assert_not_null(modal)
	if modal != null:
		assert_true((modal._choice_ids as Dictionary).is_empty(),
			"no card is flagged while there is no offering: %s" % str(modal._choice_ids))
	Page.leave_post_game(_ui)

# --- the run owns what it opens --------------------------------------------
#
# `_open_route_map` used to build the window, hand it to its caller and keep no
# reference to it, which made the map the one screen the overworld raised that it
# could not take back. That matters because the ladder is routed from where the
# run STANDS, and the run moves underneath it.

func test_the_run_keeps_a_handle_on_the_map_it_opens() -> void:
	var modal = _ui.open_map()
	assert_not_null(modal, "the map opens")
	assert_eq(_ui._route_map, modal, "and the run is holding it")
	_ui._dismiss_route_map()
	assert_null(_ui._route_map, "which means the run can close it again")
	# queue_free is deferred, so the window is still in the tree this frame.
	await wait_frames(2)
	assert_false(is_instance_valid(modal), "and the window really went")

# A map closed on its OWN terms — its Close, or the chart's — must not leave the
# run holding a freed window, or the next dismiss is closing something gone.
func test_a_map_that_closes_itself_is_let_go_of() -> void:
	var modal = _ui.open_map()
	assert_eq(_ui._route_map, modal)
	modal._finish()
	assert_null(_ui._route_map, "the run let go when the window did")

func test_only_one_map_is_ever_open() -> void:
	var first = _ui.open_map()
	var second = _ui.open_map()
	assert_ne(first, second, "the second press opens a new one")
	assert_eq(_ui._route_map, second, "which is the one the run is holding")
	await wait_frames(2)
	assert_false(is_instance_valid(first), "and the first is not stranded underneath it")

# THE MAP IS ROUTED FROM WHERE THE RUN STOOD, so the run moving takes it with it.
# The haul screen is the case that made this visible: it opens on a layer BELOW
# the map, so a map left standing sits on top of the chests and the payout.
func test_reporting_a_game_takes_the_map_down_with_it() -> void:
	_pick_enemies(0)
	assert_not_null(_ui.open_map(), "the map opens mid-game")
	assert_not_null(_ui._route_map)
	Page.report_beat(_ui)
	_ui._end_resolve()
	_ui._board.clear_fx()
	assert_null(_ui._route_map, "and the haul screen is not opened underneath it")
	Page.leave_post_game(_ui)

func test_travelling_takes_the_map_and_the_card_down_with_it() -> void:
	assert_not_null(_ui.open_choice(0), "a card is open")
	assert_not_null(_ui.open_map(), "and so is the map")
	_pick_enemies(0)
	assert_null(_ui._route_map, "travelling clears the map")
	assert_null(_ui._choice_modal, "and the card that described where you went")
	Page.leave_post_game(_ui)

# `New run` used to drop a fresh run behind whatever was standing over the old
# one — a card describing a game off an offering that no longer exists.
func test_a_new_run_clears_the_screens_that_described_the_old_one() -> void:
	assert_not_null(_ui.open_choice(0), "a card is open on the old run")
	assert_not_null(_ui.open_map(), "and a map of the old road")
	_ui.start_run()
	assert_null(_ui._choice_modal, "the card is gone")
	assert_null(_ui._route_map, "and so is the map")
	assert_eq(_ui._phase, OVERWORLD.Phase.START_SELECT, "on a fresh run")

func test_the_menu_holds_the_runs_admin() -> void:
	# Save / New run / Main menu were three buttons parked across the top for the
	# whole run. They are menu entries now, and the menu is the only header button.
	var mb: MenuButton = null
	var header: Node = _ui._header
	for c in header.get_children():
		if c is MenuButton:
			mb = c
	assert_not_null(mb, "the header carries one menu button")
	var labels: Array = []
	for i in range(mb.get_popup().item_count):
		labels.append(mb.get_popup().get_item_text(i))
	var joined: String = "\n".join(labels)
	for want in ["Save run", "New run", "Main menu", "Exit game"]:
		assert_true(joined.contains(want), "%s is in the menu: %s" % [want, joined])
	# And the entries do what they say.
	_ui.menu_action(_ui.MenuItem.NEW_RUN)
	assert_eq(_ui._phase, OVERWORLD.Phase.START_SELECT, "New run reopens the start picker")

# Exiting is the one menu entry with a run standing behind it, so it asks first —
# and it asks the question that is actually open (keep this run in the save list
# or not), rather than a bare "are you sure".
func test_exiting_asks_before_it_leaves() -> void:
	var dlg: ConfirmationDialog = _ui.prompt_quit()
	assert_not_null(dlg, "Exit game raises a confirmation rather than quitting on the spot")
	var labels: Array = [dlg.ok_button_text, dlg.get_cancel_button().text]
	# add_button() parks its button in the dialog's own button row, not on the
	# dialog, so this has to walk the whole subtree to find it.
	for b in dlg.find_children("*", "Button", true, false):
		labels.append((b as Button).text)
	var joined: String = "\n".join(labels)
	for want in ["Exit", "Cancel", "Save & exit"]:
		assert_true(joined.contains(want), "%s is one of the answers: %s" % [want, joined])
	dlg.queue_free()

# "Save & exit" is one press, but it is still two steps: the name prompt has to
# open, and the quit only happens once a save has actually been written.
func test_save_and_exit_asks_for_a_name_first() -> void:
	var quit_calls: Array = []
	_ui.prompt_save(func(): quit_calls.append(true))
	var prompt: AcceptDialog = null
	for c in _ui.get_children():
		if c is AcceptDialog and (c as AcceptDialog).title == "Save run":
			prompt = c
	assert_not_null(prompt, "the name prompt opens before anything is written")
	assert_true(quit_calls.is_empty(), "and nothing has quit yet")
	# A blank name is not a save, so it is not an exit either.
	var edit: LineEdit = null
	for node in prompt.find_children("*", "LineEdit", true, false):
		edit = node
	assert_not_null(edit, "the prompt takes a name")
	edit.text = ""
	prompt.confirmed.emit()
	assert_true(quit_calls.is_empty(), "a refused save does not take the player out of the game")

# --- the page fits the window it ships in ---------------------------------
#
# The overworld is meant to be read WHOLE: the offering and the board closing in
# on you are two halves of one decision, and a decision you have to scroll
# between is a decision made on half the facts. project.godot ships a 1280x720
# window, so that is the box, and it holds in every phase and at every board size
# the tiers can reach. The page still lives in a ScrollContainer — nothing is
# CLIPPED if a future row overruns — so this test is what notices.

func _page_height() -> float:
	var root: Control = _ui._scroll.get_child(0)
	var total: float = 0.0
	var shown: int = 0
	for c in root.get_children():
		if c is Control and (c as Control).visible:
			total += (c as Control).size.y
			shown += 1
	return total + root.get_theme_constant("separation") * maxi(0, shown - 1)

func _assert_fits(what: String) -> void:
	# Sized against the window the project ships, not against whatever the test
	# harness happens to give the viewport.
	#
	# The HEADER comes off the top of the room rather than out of the page: it is
	# pinned to the screen on its own layer now (Overworld2._mount_header), so it
	# is not one of the rows `_page_height` adds up — but the page still only gets
	# what is left under it.
	var bar: float = _ui._header_bar.get_combined_minimum_size().y
	var room: float = 720.0 - 32.0 - bar   # the scroll's top+bottom offsets
	assert_lte(_page_height(), room,
		"%s fits a 720p window (needs %.0f of %.0f)" % [what, _page_height(), room])

func test_the_offering_screen_fits_one_window() -> void:
	_ui._refresh()
	_assert_fits("the choosing screen")

func test_the_playing_screen_fits_one_window() -> void:
	_pick_enemies(0)
	_ui._refresh()
	_assert_fits("the report screen")

# The two verbs sit BESIDE the cover rather than stacked under it. Four
# full-width bands — art, line, Play, Lost a run — above a checklist that is the
# reason the panel exists is the checklist paying for the paperwork; beside the
# art the pair costs the panel nothing but the height the cover already had.
func test_the_play_verbs_sit_beside_the_cover() -> void:
	_pick_enemies(0)
	_ui._refresh()
	await get_tree().process_frame
	var cover: Control = _ui._now_playing_cover
	# PLAY IS BESIDE THE COVER (the owner, 18 Nov 2026), at the top of its column.
	assert_gt(_ui._launch_row.global_position.x, cover.get_global_rect().end.x - 1.0,
		"the Play row is to the right of the cover")
	assert_lt(_ui._launch_row.global_position.y, cover.get_global_rect().end.y,
		"and beside it rather than under it")
	# …and LOST A RUN BESIDE COMPLETED GAME, with Escape under the pair.
	assert_eq(_ui._attempt_wrap.get_parent(), _ui._done_btn.get_parent(),
		"Lost a run shares Completed Game's row")
	assert_gt(_ui._escape_btn.global_position.y, _ui._done_btn.get_global_rect().end.y - 1.0,
		"Escape is under them")
	# …and the timer strip is off the page for now.
	_ui._refresh_split_panel()
	assert_false(_ui._split_panel.visible, "no clock on the page")

func test_the_biggest_board_still_fits_one_window() -> void:
	# The board gains a column AND a row per difficulty step; the top of the
	# ladder is the case that used to run off the bottom of the window.
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER * RunDifficulty.MAX_TIER
	_ui._build_choices()
	_ui._refresh()
	assert_gt(GameLoop2.grid_rows(), GameLoop2.BASE_GRID_COLS, "the board really did grow")
	_assert_fits("the top-tier board")

func _buttons_in(node: Node) -> Array:
	var out: Array = []
	for c in node.get_children():
		if c is Button:
			out.append(c)
	return out

# --- the header never leaves the screen ------------------------------------
#
# Health, Gold, the road walked, the title and the menu are the run's readout,
# and every one of them used to be the first row INSIDE the scrolling page: they
# left the screen the moment the player looked at the bottom of a tall board, and
# they were behind every modal the run raises — which is exactly where Health is
# most worth reading, because an event asking you to gamble is a question about a
# health bar you could not see.

func test_the_header_is_not_part_of_the_scrolling_page() -> void:
	assert_not_null(_ui._header, "the header is built")
	assert_false(_ui._scroll.is_ancestor_of(_ui._header),
		"and it is not a row of the page that scrolls away under the board")
	assert_true(_ui._header_layer is CanvasLayer,
		"it floats on a layer of its own instead")

func test_the_header_floats_over_the_modals_a_run_raises() -> void:
	# Above everything the RUN puts on screen (the event modal is the tallest of
	# them at 123, the map at 130) and below the screens that REPLACE the run
	# rather than sit over it — the Atlas at 140 and the verdict at 150.
	assert_gt(_ui.HEADER_LAYER, 130, "over the run's own modals and its map")
	assert_lt(_ui.HEADER_LAYER, 140, "under the Atlas and the end-of-run verdict")

func test_the_page_starts_below_the_header_bar() -> void:
	# Floating over the page is only safe if the page is inset by exactly as much
	# as the bar covers — otherwise the top of the offering is under it.
	_ui._fit_page_under_header()
	var bar: float = maxf(_ui._header_bar.size.y, _ui._header_bar.get_combined_minimum_size().y)
	assert_gt(bar, 0.0, "the bar has a height")
	assert_gte(_ui._scroll.offset_top, bar,
		"and nothing on the page is hidden underneath it")

# The title and the menu are the right-hand end of the header in EVERY phase.
# They used to start on the left on the start picker and jump to the right the
# moment the first game was taken, because the road strip between them was
# HIDDEN until the run had a position — and a hidden Control takes no room, so
# there was nothing holding them out there.
func test_the_title_and_the_menu_keep_the_right_edge_before_a_game_is_picked() -> void:
	_ui.start_run()
	_ui._refresh()
	assert_eq(_ui._phase, OVERWORLD.Phase.START_SELECT, "back on the start picker")
	assert_true(_ui._route_strip.visible,
		"the road strip stays mounted even with no road to draw — it is the header's spacer too")
	assert_true(_ui._route_strip.size_flags_horizontal & Control.SIZE_EXPAND != 0,
		"and it is still the thing that eats the slack")

# --- the road walked, across the top of the header -------------------------
#
# GAMES PLAYED, and nothing else. The strip used to close on the AMULET with the
# gap not yet walked drawn dashed — so the header carried a cover for a game the
# player had never been to, sitting directly beside the ones they had, reading as
# the next stop on the road. The road ahead has two screens of its own.

func test_the_road_walked_carries_only_games_the_run_has_reached() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	_ui._refresh()
	var walked: Array = GameState.walked_path()
	var stops: Array = _ui.route_strip_stops()
	assert_gt(stops.size(), 0, "there is a road to draw")
	for id in stops:
		assert_true(walked.has(id),
			"%s is on the strip and the run has been to it" % id)

func test_the_amulet_is_not_drawn_on_the_road_behind_you() -> void:
	var amulet: StringName = GameState.amulet_game_id
	if amulet == &"" or GameState.walked_path().has(amulet):
		pending("the run did not reach this case (amulet == &'' or GameState.walked_path().has(amulet))")
		return    # standing on it is a legitimate stop; there is nothing to catch
	_ui._refresh()
	assert_false(_ui.route_strip_stops().has(amulet),
		"the game the run is a search for is ahead of it, not behind it")

# THE AMULET AT THE STRIP'S FAR END (the owner, 20 Nov 2026), its own gold tile
# past a gap that says how far it is — never one of the road's stops — and every
# cover on the strip hovers the game's profile.
func test_the_strip_ends_on_the_amulet_and_hovers_profiles() -> void:
	var amulet: StringName = GameState.goal_game_id()
	if amulet == &"" or amulet == GameState.current_game_id:
		pending("the run did not reach this case (no Amulet, or standing on it)")
		return
	_ui._refresh_route_strip()
	var tile: Control = _ui.route_strip_amulet()
	assert_not_null(tile, "the Amulet has a tile on the strip")
	if tile == null:
		return
	assert_eq(StringName(tile.get_meta("amulet")), amulet, "it is the Amulet")
	assert_eq(tile.get_index(), _ui._route_strip.get_child_count() - 1, "at the far right")
	assert_false(_ui.route_strip_stops().has(amulet), "and not a stop on the road")
	assert_not_null(_ui._route_strip.get_node_or_null("AmuletSteps"), "with how far it is")
	var card: Control = HoverCard.of(tile)
	assert_not_null(card, "its hover is the game's profile")
	if card != null:
		assert_true(Page.text_of(card).contains(Data.get_game(amulet).display_name))
		card.free()
	for c in _ui._route_strip.get_children():
		if c.has_meta("stop"):
			var stop_card: Control = HoverCard.of(c)
			assert_not_null(stop_card, "a stop hovers its profile too")
			if stop_card != null:
				stop_card.free()

func test_the_road_walked_keeps_the_doubling_back() -> void:
	# `visited_games` is a set, so a run that came back to a game drew one cover
	# for two stops. The strip reads the WALK now (GameState.walked_path).
	var start: StringName = GameState.current_game_id
	var away: StringName = _neighbour_of_here()
	if away == &"" or away == start:
		pending("the run did not reach this case (away == &'' or away == start)")
		return
	GameState.set_current_game(away)
	GameState.set_current_game(start)
	_ui._refresh_route_strip()
	var stops: Array = _ui.route_strip_stops()
	assert_eq(stops.size(), 3, "three stops on the road, not two: %s" % [stops])
	assert_eq(StringName(stops[0]), start, "out from here")
	assert_eq(StringName(stops[1]), away, "over to there")
	assert_eq(StringName(stops[2]), start, "and back again")

func test_only_the_last_stop_is_ringed_as_where_you_are() -> void:
	var start: StringName = GameState.current_game_id
	var away: StringName = _neighbour_of_here()
	if away == &"" or away == start:
		pending("the run did not reach this case (away == &'' or away == start)")
		return
	GameState.set_current_game(away)
	GameState.set_current_game(start)
	_ui._refresh_route_strip()
	var here_tips: Array = []
	for c in _ui._route_strip.get_children():
		if c is PanelContainer and c.has_meta("stop") \
				and String((c as PanelContainer).tooltip_text).contains("you are here"):
			here_tips.append(c)
	assert_eq(here_tips.size(), 1,
		"the run stood on this game twice; only the stop it is standing on now says so")

# --- the Dash offering ------------------------------------------------------

# A Dash is not a hand of three cards — off a hub it is twenty covers, and the
# question stops being "which of these" and becomes "is the game I want in here".
# The seeded shuffle that keeps a three-card offering from feeling like a menu is
# exactly wrong for a list you are searching.
func test_dashing_lists_the_connected_games_in_alphabetical_order() -> void:
	GameState.dash_charges = 1
	_ui.dash()
	assert_true(_ui._dash_mode, "the Dash panel is up")
	var names: Array = []
	for c in _ui._choices:
		names.append(String((c["game"] as GameData).display_name))
	var expected: Array = names.duplicate()
	expected.sort_custom(func(a, b): return String(a).naturalnocasecmp_to(String(b)) < 0)
	assert_eq(names, expected, "A-Z, so a game can be found by eye: %s" % [names])
	_ui.cancel_dash()

# --- the Dash list's search, sort and filters (§4) --------------------------
#
# A Dash is a LIST, not a hand of three — a hub has twenty connections — so the
# question is "is the game I have in mind in here". The controls stand in the
# Optimal Path window, over the rows they narrow, and are DASH-ONLY: an ordinary
# offering must never be narrowed by anything.

const GAME_SORT := preload("res://scripts/ui/GameSort.gd")

# Dash from a hub, and hand back the window it lists its games in.
func _hub_dash():
	for g in Data.all_games():
		if not RunGraph.is_off_map(g.id) and RunGraph.neighbors(g.id).size() >= 20 \
				and g.id != GameState.goal_game_id():
			GameState.set_current_game(g.id)
			break
	GameState.dash_charges = 1
	_ui._build_choices()
	_ui._refresh()
	_ui.dash()
	return _ui.offer_path()

# The rows a player can see, top to bottom, as the games they show.
func _dash_games(modal) -> Array:
	var out: Array = []
	for row in modal._list_box.get_children():
		if row.visible and String(row.name).begins_with("Choice_"):
			out.append(GameLoop2.game_at(StringName(String(row.name).trim_prefix("Choice_"))))
	return out

func test_the_dash_window_carries_a_search_bar_and_the_offering_does_not() -> void:
	assert_null(_ui.offer_path().find_child("DashBar", true, false),
		"no bar over an ordinary offering")
	var modal = _hub_dash()
	assert_not_null(modal.find_child("DashBar", true, false), "the Dash's window has one")
	assert_true(modal.is_ancestor_of(_ui._dash.search_box), "with a search box on it")
	assert_eq(_dash_games(modal).size(), _ui.dash_total(), "over every connected game")
	assert_eq(modal._selected, [modal._shown[0]["slot"]], "opening on the list's first, the closest")
	_ui.cancel_dash()
	assert_null(_ui.offer_path().find_child("DashBar", true, false), "and it goes with the Dash")

func test_the_dash_bar_offers_the_collections_orders_and_filters() -> void:
	var modal = _hub_dash()
	var labels: Array = _ui._dash.sort_buttons.map(func(b): return b.text)
	assert_eq(labels, ["Closest to Amulet"] + GAME_SORT.SORTS.map(func(s): return s[1]))
	var menus: Array = modal.find_child("DashBar", true, false).get_children().filter(
		func(c): return c is OptionButton)
	assert_eq(menus.map(func(m): return m.item_count), [5, GAME_SORT.STATUSES.size()],
		"every type, and every status")

func test_searching_narrows_the_dash_list_to_what_matches() -> void:
	var modal = _hub_dash()
	var all: Array = _dash_games(modal)
	var target: GameData = all[all.size() / 2]
	_ui._dash.search_box.text = target.display_name.to_upper()
	_ui._dash.search_box.text_changed.emit(_ui._dash.search_box.text)
	modal.apply_filter()
	var shown: Array = _dash_games(modal)
	assert_has(shown, target, "the game searched for is there, whatever case it was typed in")
	assert_lt(shown.size(), all.size(), "and the rest are not")
	for g in shown:
		assert_string_contains(g.display_name.to_lower(), target.display_name.to_lower())
	assert_has(shown, GameLoop2.game_at(modal._selected[0]), "the road drawn is one of theirs")
	assert_eq(modal.ranked_data()["layers"][0].size(), shown.size(), "the map's column is the list's games")
	assert_eq(_ui.offer_path(), modal, "in the same window")
	assert_true(is_instance_valid(_ui._dash.search_box) and _ui._dash.search_box.is_inside_tree(),
		"and the box being typed in still stands")

# The row picked out of a narrowed list travels to THAT game.
func test_a_game_found_by_searching_is_the_one_travelled_to() -> void:
	var modal = _hub_dash()
	var target: GameData = _dash_games(modal).back()
	_ui._dash.search = target.display_name
	modal.apply_filter()
	for row in modal._shown:
		if GameLoop2.game_at(row["slot"]) == target:
			modal.select_choice(row["slot"])
	var go = modal._row_of[modal._selected[0]].find_child("Travel", true, false)
	assert_not_null(go, "the drawn row carries Travel")
	go.pressed.emit()
	assert_eq(_ui._chosen["game"], target, "and it goes to the game searched for")

func test_a_search_that_matches_nothing_says_so_and_keeps_the_window() -> void:
	# An empty list reads exactly like a dead end, and the two are opposite facts.
	var modal = _hub_dash()
	var all: int = _dash_games(modal).size()
	_ui._dash.search = "zzzznosuchgamezzzz"
	modal.apply_filter()
	assert_eq(_dash_games(modal).size(), 0, "nothing matches")
	assert_true(modal._no_match.visible, "and the list says so")
	assert_eq(_ui._dash.count_label.text, "0 of %d" % all, "with how many are still there")
	_ui._refresh()
	assert_eq(_ui.offer_path(), modal, "the window stays up to clear it in")
	_ui._dash.search = ""
	modal.apply_filter()
	assert_eq(_dash_games(modal).size(), all, "and they come back")
	assert_false(modal._no_match.visible)

func test_every_order_sorts_the_dash_list() -> void:
	var modal = _hub_dash()
	assert_eq(_ui._dash.sort, &"distance", "it opens closest to the Amulet first")
	var steps: Array = modal._shown.map(func(r): return r["steps"] if r["steps"] >= 0 else 1 << 20)
	var sorted: Array = steps.duplicate()
	sorted.sort()
	assert_eq(steps, sorted, "fewest steps first, no route last")
	assert_string_starts_with(modal._row_of[modal._shown[1]["slot"]].find_child("Name", true, false).text, "2. ")
	for o in GAME_SORT.SORTS:
		for b in _ui._dash.sort_buttons:
			if b.text == o[1]:
				b.pressed.emit()
		var got: Array = _dash_games(modal)
		var want: Array = got.duplicate()
		want.shuffle()
		GAME_SORT.sort(want, o[0], func(g): return g)
		assert_eq(got.map(func(g): return g.id), want.map(func(g): return g.id), "in order: %s" % o[1])
		assert_eq(modal._row_of[modal._shown[1]["slot"]].find_child("Name", true, false).text,
			got[1].display_name, "with no rank on a list that is not a ranking")

func test_the_type_filter_leaves_only_that_type() -> void:
	var modal = _hub_dash()
	var want: int = int(_dash_games(modal)[0].type)
	_ui._dash.type_filter = want
	modal.apply_filter()
	assert_gt(_dash_games(modal).size(), 0, "the type that was there is still there")
	for g in _dash_games(modal):
		assert_eq(int(g.type), want, "only %s games are left" % RunGraph.type_label(want))

func test_a_filter_never_outlives_the_dash_that_set_it() -> void:
	# One left standing would silently shorten the NEXT list.
	var modal = _hub_dash()
	var full: int = _dash_games(modal).size()
	_ui._dash.search = "zzzznosuchgamezzzz"
	_ui._dash.type_filter = GameData.GameType.ACTION
	_ui._dash.status = "amulet"
	_ui._dash.sort = &"year"
	modal.apply_filter()
	_ui.cancel_dash()
	_ui.dash()
	assert_eq([_ui._dash.search, _ui._dash.type_filter, _ui._dash.status, _ui._dash.sort],
		["", -1, "all", &"distance"], "all of it is back where a Dash opens")
	assert_eq(_dash_games(_ui.offer_path()).size(), full, "so the second Dash lists what the first did")

func test_the_ordinary_offering_is_never_narrowed_by_a_dash_filter() -> void:
	var modal = _ui.offer_path()
	var was: int = _dash_games(modal).size()
	_ui._dash.search = "zzzznosuchgamezzzz"
	_ui._offer_path_sig = ""
	_ui._refresh()
	assert_eq(_dash_games(_ui.offer_path()).size(), was, "it does not read the Dash's search")
	_ui._dash.reset()

# EVERY GAME STAYS ON THE MAP of a big Dash, and the road of the picked one is in
# view beside your token, whichever it is (the owner, 30 Dec 2026). The column was
# spread down the whole map and the road with it, off the top or the bottom.
func test_the_picked_games_road_is_in_view_on_a_long_dash() -> void:
	var modal = _hub_dash()
	assert_gt(modal._ranked.size(), RouteLadder.LONG_COLUMN, "a hub's Dash is a long list")
	# …and of a list a search has cut to a handful, too.
	for case in [[modal._all_rows, 0], [modal._all_rows, -1], [modal._all_rows.slice(0, 6), 0],
			[modal._all_rows.slice(0, 6), -1]]:
		modal._ranked = case[0]
		var slot: StringName = case[0][case[1]]["slot"]
		modal.select_choice(slot)
		for _i in range(30):
			await get_tree().process_frame
		var view: Rect2 = modal._scroller.get_global_rect()
		var first: int = 0
		for c in modal._canvas_holder.get_children():
			var key: String = String(c.get_meta("route_key", ""))
			if key == "":
				continue
			if key.begins_with("0|"):
				first += 1
				if key != "0|%s" % slot:
					continue
			var y: float = (c as Control).get_global_rect().get_center().y
			assert_between(y, view.position.y, view.end.y, "%s is in view" % key)
		assert_eq(first, modal._ranked.size(), "with every game still in the column")

# …and the games a Dash passed over do not come along behind you: they stretched
# every later map of the run as tall as they were.
func test_a_long_dash_does_not_stretch_the_maps_after_it() -> void:
	var map_limit: int = _hub_dash().PAST_MOST
	_ui.pick(0)
	assert_gt((GameState.path_offers.back() as Array).size(), map_limit)
	var map = _ui.open_optimal_path()
	assert_eq(map.run_history().back()["options"], [GameState.current_game_id],
		"the stop shows the game it went to")

# The offering prints "⚡ +1 DASH" on a game the run has played, and the usual way
# back to one is to SPEND a Dash — the offering is three of a hub's twenty
# neighbours, so the game you want is rarely on the table. Spend one to travel
# and earn one for the clear and the counter reads what it read before: the card
# promised a charge and the player watched nothing happen.
func test_dashing_back_to_a_game_you_played_leaves_you_a_dash_up() -> void:
	GameState.dash_charges = 2
	_ui.dash()
	var target: GameData = _ui._choices[0]["game"]
	GameState.note_game_played(target.id)
	_ui._build_choices()
	var before: int = GameState.dash_charges
	_pick_enemies(0)
	assert_eq(GameState.dash_charges, before - 1, "the trip itself cost a charge")
	Page.report_beat(_ui)
	assert_eq(GameState.dash_charges, before + OVERWORLD.REPEAT_BEAT_DASH,
		"and the clear pays the +%d the card advertised, on top of the fare"
			% OVERWORLD.REPEAT_BEAT_DASH)

func test_walking_back_to_a_game_you_played_still_pays_exactly_one_dash() -> void:
	var target: GameData = _ui._choices[0]["game"]
	GameState.note_game_played(target.id)
	_ui._build_choices()
	var before: int = GameState.dash_charges
	_pick_enemies(0)
	assert_eq(GameState.dash_charges, before, "an ordinary pick costs nothing")
	Page.report_beat(_ui)
	assert_eq(GameState.dash_charges, before + OVERWORLD.REPEAT_BEAT_DASH,
		"so the clear is the only thing that moved the counter")

# --- curse cards (docs/loot-passives.md §18) --------------------------------
#
# A curse is a CARD in the pack since 14 Nov 2026, not a checklist row. Dealt on
# the page, it opens a loot modal of its own: no Skip, no bin for it, and it does
# not close until the curse is in a slot.

# Deal a curse on the page and stand its modal up now rather than on the deferred
# pump, so the test reads it in the same frame.
func _deal_curse(id: StringName) -> LootDropModal:
	GameState.pending_curses.clear()
	GameState.add_curse_card(id)
	_ui._drops.open_next()
	return _ui._drop_modal as LootDropModal

func _close_curse_modal() -> void:
	var m = _ui._drop_modal
	if m != null and is_instance_valid(m):
		m._close()
	_ui._drop_modal = null
	GameState.pending_curses.clear()

func test_a_curse_dealt_on_the_page_waits_to_be_placed() -> void:
	GameState.loot_items.clear()
	var modal := _deal_curse(&"injury")
	assert_not_null(modal, "the curse opened its own modal")
	if modal == null:
		return
	assert_true(modal.is_curse(), "a curse modal")
	assert_eq(GameState.curse_count(), 0, "it is not in the pack until it is placed")
	assert_eq(GameState.pending_curses.size(), 1, "it waits on the run, where a save keeps it")
	assert_false(Page.text_of(modal).contains("Skip"), "there is no Skip")
	modal.leave()
	assert_true(is_instance_valid(modal) and not modal._answered, "and leave() is refused")
	modal.take()
	assert_true(GameState.has_curse_card(&"injury"), "taking it puts it in the pack")
	assert_true(GameState.pending_curses.is_empty(), "and off the waiting list")
	assert_null(_ui._drop_modal, "and the modal is gone")
	_close_curse_modal()

func test_a_curse_on_the_table_cannot_be_binned() -> void:
	GameState.loot_items.clear()
	var modal := _deal_curse(&"poor_sleep")
	await wait_frames(2)
	var grid: LootGrid = _find_grid(modal) as LootGrid
	if grid == null:
		pending("the curse modal has no grid up")
		_close_curse_modal()
		return
	var offer: Dictionary = GameState.curse_entry(&"poor_sleep")
	assert_false(grid.can_trash({"kind": "loot_take", "entry": offer, "offer": 0}),
		"the bin refuses the curse on the table")
	modal._leave_offer(0)
	assert_eq(modal.remaining(), 1, "and it is still on the table")
	_close_curse_modal()

func test_a_full_pack_has_to_make_room_for_a_curse() -> void:
	GameState.loot_items.clear()
	for i in range(GameState.loot_capacity()):
		GameState.add_pill_loot(&"luck_up")
	var modal := _deal_curse(&"injury")
	assert_not_null(modal)
	if modal == null:
		return
	assert_false(modal.no_way_in(), "a pill can be binned to make room")
	assert_false(Page.text_of(modal).contains("Skip"), "so there is still no Skip")
	GameState.discard_loot_at(0)                     # "drop something to fit it"
	modal.take()
	assert_true(GameState.has_curse_card(&"injury"), "the curse took the freed slot")
	_close_curse_modal()

func test_a_pack_that_cannot_make_room_lets_the_curse_go() -> void:
	# Every cell holds a curse already: nothing can leave to make room, so the modal
	# must not hold the run hostage.
	GameState.loot_items.clear()
	for i in range(GameState.loot_capacity()):
		GameState.place_curse_headless(GameState.curse_entry(&"curse_of_the_bell"))
	var modal := _deal_curse(&"injury")
	assert_not_null(modal)
	if modal == null:
		return
	assert_true(modal.no_way_in(), "there is no way in")
	assert_true(Page.text_of(modal).contains("No room for it"), "and it says so")
	modal.leave()
	assert_true(GameState.pending_curses.is_empty(), "the curse is lost rather than stuck")
	_close_curse_modal()

# NORMALITY (docs/loot-passives.md §18) counts loot and active items, NOT the
# board verbs (the owner, 14 Nov 2026: "let's have verbs not count as actions").
func test_normality_leaves_the_board_verbs_alone() -> void:
	GameState.loot_items.clear()
	GameState.place_curse_headless(GameState.curse_entry(&"normality"))
	GameState.scramble = 1
	GameState.actions_this_game = 3
	assert_false(GameState.can_take_action(), "the limit is reached")
	assert_true(_ui.scramble(), "and a Scramble still goes through")
	assert_eq(GameState.actions_this_game, 3, "without counting as an action")
	GameState.loot_items.clear()
	GameState.actions_this_game = 0

func test_a_curse_is_not_a_checklist_row() -> void:
	GameState.loot_items.clear()
	GameState.place_curse_headless(GameState.curse_entry(&"poor_sleep"))
	_pick_enemies(0)
	assert_false(Page.text_of(_ui._play_panel).contains("Poor Sleep"),
		"the checklist has no curse on it")

# --- the board / checklist stage -------------------------------------------

# The stage keeps its shape in both phases — checklist left, board right — so the
# board is never hidden and the checklist never appears from nowhere. Only the
# checklist's contents and the report-only controls change.
func test_the_stage_keeps_its_shape_in_both_phases() -> void:
	assert_true(_ui._select_box.visible, "the offering is up while choosing")
	assert_true(_ui._board.visible, "the board is on screen with it")
	assert_true(_ui._play_panel.visible, "and so is the checklist")
	assert_eq(_ui._stage_panel.get_parent(), _ui._right_col, "board on the right")
	assert_false(_ui._done_btn.visible, "but there's no game to complete yet")
	assert_false(_ui._attempt_wrap.visible, "and no runs to be losing")
	assert_false(_ui._np_box.visible, "and nothing being played")
	_pick_enemies(0)
	assert_eq(_ui._stage_panel.get_parent(), _ui._right_col, "the board hasn't moved")
	assert_eq(_ui._inv_wrap.get_index(), 0, "still under the pack strip in that column")
	assert_true(_ui._play_panel.visible, "the checklist is now the report step")
	assert_true(_ui._done_btn.visible, "with something to complete")
	assert_true(_ui._attempt_wrap.visible, "and runs to lose")
	assert_false(_ui._select_box.visible, "the offering is out of the way")

func _labels_under(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child is Label:
			out.append(String((child as Label).text))
		elif child is BadgeText:
			out.append(String((child as BadgeText).text))
		elif child is CheckBox:
			out.append(String((child as CheckBox).text))
		out.append_array(_labels_under(child))
	return out

# Choosing a game, the checklist lists the goals already on you: the character's
# level-up challenge and every follower's outstanding goal.
func test_the_standing_checklist_lists_what_you_owe() -> void:
	_reboot(&"isaac")                       # Isaac has a level-up condition
	# Every Label under the panel, however deeply a row nests it — a boss row wraps
	# its text beside a portrait, so the depth is not fixed.
	var texts := func() -> String:
		return "\n".join(_labels_under(_ui._verify_box))
	var listed: String = texts.call()
	assert_true(listed.contains("Goals"), "the panel says what it is: %s" % listed)
	# READ OFF THE CHARACTER, not quoted. The goal wording is authored in the
	# workbook's `goals` sheet and pushed out to `characters` from there (§7.7), so
	# a pass over the goals rewrites it — this line used to quote "Use sorrow or
	# self-inflicted pain as a weapon" and broke when Isaac's became "Beat a game
	# while having used…". What the test is about is that the level-up is LISTED,
	# and that is true whatever it says.
	var isaac: CharacterData = Data.get_character2(&"isaac")
	assert_false(isaac.level_up_condition.is_empty(), "Isaac has one to list")
	assert_true(listed.contains(isaac.level_up_condition),
		"the level-up challenge is listed: %s" % listed)
	assert_true(listed.contains("Nothing is following you"), "and an empty stack says so: %s" % listed)
	# Miss a goal so an enemy follows: its goal joins the list.
	_pick_solo(0)
	_ui.report(false)
	var follower: GoalEnemyData = GameLoop2.stack[0]["enemy"]
	listed = texts.call()
	assert_true(listed.contains(follower.goal),
		"the follower's outstanding goal is listed: %s" % listed)
	assert_false(listed.contains("Nothing is following you"), "and the empty note is gone")

# EVERY body's portrait rides its row, in both checklists. The board beside this
# list draws each enemy as a picture; drawing them here as names alone made
# pairing a row with a body a name-matching exercise. The boss keeps what was
# actually its own — the orange frame and the "Boss" tooltip on it.
#
# The CHARACTER's own portrait rides the level-up row for exactly the same reason
# (it is the one row on either list that belongs to the player rather than to
# something on the board), and it is skipped here: these counts are about bodies.
# Its frame carries the `character_portrait` meta so it can be told apart without
# this walk having to know what art the run's character ships.
func _texture_rects_under(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		# Neither the player's own face nor a curse's picture nor a body's BUFF PIPS
		# are bodies on the board, and this walk is how "how many bodies are on this
		# list" is answered. Each marks itself; the strip marks the whole subtree,
		# since every chip in it is one of these.
		if child.has_meta(&"character_portrait") or child.has_meta(&"buff_strip") \
				or child.has_meta(&"curse_portrait") or child.has_meta(&"status_portrait"):
			continue
		if child is TextureRect and (child as TextureRect).texture != null:
			out.append(child)
		out.append_array(_texture_rects_under(child))
	return out

func test_a_boss_wears_its_portrait_on_both_checklists() -> void:
	# THE CAPSTONE is where a boss comes from off the Amulet (§19.6) — the
	# offering deals none, so the pick is made the spawn that closes the band.
	assert_eq(_texture_rects_under(_ui._verify_box).size(), 0,
		"nothing is following yet, so no portraits on the list")
	_force_boss_due()
	_ui.pick(0)
	var stood: GoalEnemyData = null
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry["enemy"]
		if e != null and e.is_boss():
			stood = e
	if stood == null:
		pending("no boss in the roster for this type/tier")
		return
	# DISARMED, because this test is about the SCREEN and not about abilities
	# (CLAUDE.md). `with_art` is counted before the report and asserted again
	# after it, and since §7.6 a body's turn can ADD a body to the board — a
	# spawner between the two assertions makes the second one count a portrait the
	# first could not have known about. Seen: 3 where 2 was counted.
	_disarm_board()
	# The body that STOOD, read off the board.
	var boss: GoalEnemyData = stood
	assert_true(boss.is_boss(), "the capstone stood a boss up")
	if boss.image == null:
		return                                # this boss ships without art
	# One portrait per body carrying art — a boss round stands its own escort
	# beside the boss now, so this is not "the boss and nothing else".
	var with_art: int = 0
	for entry in GameLoop2.stack:
		var body: GoalEnemyData = entry["enemy"]
		if body != null and body.image != null:
			with_art += 1
	assert_eq(_texture_rects_under(_ui._verify_box).size(), with_art,
		"the report step shows the boss beside the goal it is asking about")
	_quiet_report()                         # miss it: now it follows you
	# COUNTED AGAIN, off the board as it now stands: the report can stand another
	# body up (the road's end-of-game spawns, §19.5), and one with art is one more
	# portrait on the list — correctly. Reusing the count from before the report
	# failed about one run in fifty for exactly that.
	var with_art_now: int = 0
	for entry in GameLoop2.stack:
		var body: GoalEnemyData = entry["enemy"]
		if body != null and body.image != null:
			with_art_now += 1
	assert_eq(_texture_rects_under(_ui._verify_box).size(), with_art_now,
		"and it keeps its portrait on the standing list it moves to")

func test_an_ordinary_follower_wears_its_portrait_too() -> void:
	# The offering is given an arted, non-boss body BEFORE the pick, so this test
	# is about the portrait rather than about what the roll happened to produce.
	if not _stand_arted_offering():
		pending("no goal-enemy in the roster has art at all")
		return
	_pick_solo(0)
	# Disarmed for the reason its boss-side twin above is: the portrait count is
	# taken either side of a report, and a body's turn can put another body on the
	# board. This test is about the SCREEN.
	_disarm_board()
	# The escort left the board a moment ago (_pick_solo) and the panel is rebuilt
	# on a later frame, so it is rebuilt here rather than counted a body stale.
	_ui._populate_play_panel()
	assert_eq(_texture_rects_under(_ui._verify_box).size(), 1,
		"the report step shows the body beside the goal it is asking about")
	_quiet_report()                         # miss it: now it follows you
	assert_eq(GameLoop2.stack_size(), 1, "a missed goal leaves a follower")
	assert_eq(_texture_rects_under(_ui._verify_box).size(), 1,
		"and it keeps its portrait on the standing list it moves to")

# The frame around the portrait is what still separates a boss from anything else,
# and it is a TOOLTIP rather than a badge — the picture is already the loud part.
func test_only_a_boss_portrait_says_boss() -> void:
	if not _stand_arted_offering():
		pending("no goal-enemy in the roster has art at all")
		return
	_pick_solo(0)
	_ui._populate_play_panel()
	for rect in _texture_rects_under(_ui._verify_box):
		var frame: Control = (rect as Node).get_parent()
		assert_false(String(frame.tooltip_text).begins_with("Boss"),
			"an ordinary follower's portrait is labelled with its name, not Boss")

func test_the_standing_checklist_has_no_tick_boxes() -> void:
	# Nothing is reportable until a game is in play, so the standing list is rows.
	for row in _ui._verify_box.get_children():
		for child in row.get_children():
			assert_false(child is CheckBox, "the standing list is read-only")
	assert_eq(_ui._fulfil_checks.size(), 0, "and holds no fulfilment state")
	assert_null(_ui._levelup_check)

# The stage is two columns: what you tick on the left, what you look at on the
# right — the pack strip first, the board under it.
func test_the_checklist_sits_left_of_the_board_with_the_pack_above() -> void:
	_pick_enemies(0)
	assert_eq(_ui._left_col.get_parent(), _ui._right_col.get_parent(), "one row holds both columns")
	assert_lt(_ui._left_col.get_index(), _ui._right_col.get_index(),
		"the checklist column comes first — it's on the left")
	assert_true(_ui._left_col.is_ancestor_of(_ui._play_panel), "the checklist is in the left column")
	assert_true(_ui._right_col.is_ancestor_of(_ui._board), "the board is in the right column")
	assert_true(_ui._right_col.is_ancestor_of(_ui._inv_wrap), "and so is the pack strip")
	assert_lt(_ui._inv_wrap.get_index(), _ui._stage_panel.get_index(),
		"the pack sits above the board, not under it")
	# On screen, that has to actually be left-of / below — tree order alone would
	# still pass if the columns were stacked. Needs a frame for layout to run.
	await get_tree().process_frame
	await get_tree().process_frame
	assert_lt(_ui._play_panel.global_position.x, _ui._board.global_position.x,
		"the checklist is drawn to the left of the board")
	assert_lt(_ui._inv_wrap.global_position.y, _ui._board.global_position.y,
		"the pack is drawn above the board")

# The scrollbar is the one piece of chrome the player touches on every screen,
# and Godot's stock one is a light-grey capsule drawn for the editor: on these
# near-black pages it was the only control that looked like it came from another
# program. Both axes are dressed, and the modals dress themselves — a theme
# travels down Control parents, and every 2.0 modal hangs off a CanvasLayer,
# which is not one.
func test_the_scrollbars_are_dressed_in_the_projects_own_palette() -> void:
	var theme: Theme = UITheme.shared()
	for axis in ["VScrollBar", "HScrollBar"]:
		for part in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
			assert_true(theme.has_stylebox(part, axis), "%s/%s is themed" % [axis, part])
		var idle: StyleBoxFlat = theme.get_stylebox("grabber", axis)
		var hot: StyleBoxFlat = theme.get_stylebox("grabber_highlight", axis)
		assert_ne(idle.bg_color, hot.bg_color, "%s lights under the pointer" % axis)
		assert_gt(idle.corner_radius_top_left, 0, "%s's grabber is rounded" % axis)
	assert_eq(get_tree().root.theme, theme, "the window carries it as a floor")
	# …and every modal dresses ITSELF, because a theme travels down Control
	# parents and a modal hangs off a CanvasLayer, which is not one. Without this
	# the scrollbar inside an event, a shop or a map came up in the stock grey
	# however well the page behind it was dressed.
	var modal := ItemDropModal.open(_ui, Data.reward_item2_pool_of(0)[0])
	await wait_frames(4)
	assert_not_null(modal, "a modal to look at")
	if modal == null:
		return
	assert_eq(modal.theme, theme, "the modal root carries the shared theme")
	var bar := VScrollBar.new()
	modal.add_child(bar)
	assert_eq(bar.get_theme_stylebox("grabber", "VScrollBar"),
		theme.get_stylebox("grabber", "VScrollBar"),
		"so a scrollbar inside it is dressed like the rest of the project")
	bar.queue_free()
	modal.leave()

# …and the page never grows a horizontal one. The overworld is laid out to fit
# its width, so a bar under the whole page is never the answer to anything — it
# is a strip of chrome that turns up when a layout hiccups and then sits there
# for the rest of the run. The axis stays scrollable, it just never draws.
func test_the_page_never_shows_a_horizontal_scrollbar() -> void:
	assert_eq(_ui._scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_SHOW_NEVER,
		"the page's sideways bar is never drawn")
	assert_false(_ui._scroll.get_h_scroll_bar().visible, "so it is not on screen")
	_pick_enemies(0)
	_ui.report(false)
	assert_false(_ui._scroll.get_h_scroll_bar().visible,
		"nor after a game, when the checklist is at its longest")

# THE PAGE FITS, AND THE VERTICAL BAR IS LEFT TO SAY SO WHEN IT DOES NOT (the
# owner, 27 Nov 2026: "do the honest fix, not removing the scroll bar"). The board
# fitted its column with 2 px to spare, so a header a few px taller put a bar
# down the page; the board now gives up exactly what the column is over by.
func test_the_page_keeps_its_vertical_scrollbar_as_the_last_resort() -> void:
	assert_eq(_ui._scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_AUTO,
		"a page that runs over still says so")

#
# Driven by hand, no frames waited: the page is squeezed by moving its top down
# (what a taller header does, through _fit_page_under_header) and the fit is run
# the way its signals run it.
func test_the_board_gives_up_what_a_taller_header_takes() -> void:
	var top: float = _ui._scroll.offset_top
	var cell: int = _ui._board._cell
	# Leave the board's column 24 px short of room.
	_ui._scroll.offset_top = top + _ui._scroll.size.y \
		- _ui._right_col.get_combined_minimum_size().y + 24.0
	for i in range(3):
		_ui._fit_board_to_room()
	assert_lte(_ui._right_col.get_combined_minimum_size().y + Overworld2.BOARD_SLACK,
		_ui._scroll.size.y + 0.5, "the column fits, with its slack, in the room left")
	assert_lt(_ui._board._cell, cell, "because the board's cells gave the room up")
	_ui._scroll.offset_top = top
	_ui._fit_board_to_room()
	assert_eq(_ui._board._cell, cell, "and took it back when the room came back")
	assert_eq(BattlefieldView.height_cap(), -1, "with no cap left over")

# THE HERO'S PIPS ARE ONE SIZE (the owner, 27 Nov 2026): a shield and a status
# side by side read as equals, clocks included.
func test_the_heros_shields_and_statuses_are_one_size() -> void:
	assert_eq(BattlefieldView.SHIELD_PIP, BattlefieldView.STATUS_PIP_HERO)

# The report checklist is the one place the player ANSWERS something, and Godot's
# stock check glyphs are a hairline outline drawn for a light theme — against this
# palette they read as an empty gap. The theme draws its own.
func test_the_checklist_boxes_are_drawn_not_left_to_the_stock_theme() -> void:
	var theme: Theme = UITheme.shared()
	for name in ["checked", "unchecked", "checked_disabled", "unchecked_disabled"]:
		assert_true(theme.has_icon(name, "CheckBox"), "CheckBox/%s is themed" % name)
		var icon: Texture2D = theme.get_icon(name, "CheckBox")
		assert_eq(icon.get_width(), UITheme.CHECK_ICON,
			"%s is drawn at the chunky size, not the stock 16px" % name)
	# The two states have to differ in COLOUR, not only in contents — a tick alone
	# is what was already too faint to see.
	var on: Image = theme.get_icon("checked", "CheckBox").get_image()
	var off: Image = theme.get_icon("unchecked", "CheckBox").get_image()
	assert_ne(on.get_pixel(1, 1), off.get_pixel(1, 1), "the border changes with the state")
	assert_ne(on.get_pixel(12, 12), off.get_pixel(12, 12), "and so does the fill")

# A ticked row restyles itself, so a part-filled checklist is readable from the
# board beside it rather than box by box.
func test_ticking_a_checklist_row_restyles_the_whole_row() -> void:
	_pick_enemies(0)
	# The rolled body's goal mode is stripped (`_plain_goals`): this test is
	# about a PLAIN goal row, and a `game beaten` or counted one is a
	# different control with different behaviour (§7.7).
	_disarm_board()
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var check: CheckBox = _ui._fulfil_checks[0]["check"]
	var row: Control = check.get_parent().get_parent()
	var before: StyleBox = row.get_theme_stylebox("panel")
	check.button_pressed = true
	assert_ne(row.get_theme_stylebox("panel"), before, "the row answers with the box")
	# Answered NO, which is what a box unticks itself for: the confirm is the only
	# thing standing between the click and a goal that cannot be taken back (§2.1).
	_say_no(_ui)
	assert_eq(row.get_theme_stylebox("panel"), before, "and goes back when unticked")

# The offering moved out of the full-width band above the stage and into the LEFT
# column, above the checklist — so the cards being chosen between and the board
# they will be walked onto are on screen together, without a scroll.
func test_the_offering_sits_above_the_checklist_beside_the_board() -> void:
	assert_true(_ui._left_col.is_ancestor_of(_ui._select_box),
		"the offering is in the left column, not in a band of its own")
	var offering: Control = _ui._select_box.get_meta("wrap")
	assert_lt(offering.get_index(), _ui._report_panel.get_index(),
		"and above the checklist in it")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_lt(_ui._select_box.global_position.x, _ui._board.global_position.x,
		"which puts it left of the board")
	# ALONGSIDE, not above: the two have to share rows on the page, or the board is
	# still a scroll away from the cards. Whichever is taller, they overlap.
	var cards_top: float = _ui._select_box.global_position.y
	var cards_bottom: float = cards_top + _ui._select_box.size.y
	var board_top: float = _ui._board.global_position.y
	var board_bottom: float = board_top + _ui._board.size.y
	assert_lt(maxf(cards_top, board_top), minf(cards_bottom, board_bottom),
		"the offering and the board occupy the same band of the page")

# Nothing on the page may be wider than the page. The board grows a column per
# difficulty tier, so this is checked on the WIDEST board the run can reach.
func test_the_stage_fits_the_viewport_at_every_board_size() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var page: float = get_viewport().get_visible_rect().size.x - 32.0  # scroll margins
	assert_gt(page, 0.0)
	for growth in range(0, RunDifficulty.grid_growth_for(RunDifficulty.MAX_TIER) + 1):
		GameState.spawn_events = growth * RunDifficulty.GAMES_PER_TIER
		GameLoop2.sync_grid_bounds()
		_ui._refresh()
		await get_tree().process_frame
		var row: Control = _ui._left_col.get_parent()
		assert_lte(row.get_combined_minimum_size().x, page,
			"the %d-column board still fits the page (needs %.0f of %.0f)" % [
				GameLoop2.grid_cols(), row.get_combined_minimum_size().x, page])

# …which it manages by shrinking the cells rather than by running off the edge.
func test_the_cells_shrink_as_the_board_widens() -> void:
	var small: int = BattlefieldView.fitted_cell(GameLoop2.BASE_GRID_COLS)
	var big: int = BattlefieldView.fitted_cell(GameLoop2.BASE_GRID_COLS + 3)
	assert_eq(small, BattlefieldView.CELL_MAX, "a small board draws at full size")
	assert_lt(big, small, "a wide one draws tighter")
	assert_gte(big, BattlefieldView.CELL_MIN, "but never below the readable floor")
	# The budget holds for every board the run can actually reach, and the cell
	# never grows back as columns are added.
	var widest: int = GameLoop2.BASE_GRID_COLS \
		+ RunDifficulty.grid_growth_for(RunDifficulty.MAX_TIER)
	var last: int = BattlefieldView.CELL_MAX + 1
	for cols in range(2, widest + 1):
		var cell: int = BattlefieldView.fitted_cell(cols)
		var w: int = cols * cell + (cols - 1) * BattlefieldView.CELL_SEP
		assert_lte(w, BattlefieldView.FIELD_WIDTH_BUDGET,
			"%d columns stay within the width budget" % cols)
		assert_lte(cell, last, "%d columns don't draw bigger than %d" % [cols, cols - 1])
		last = cell
	# Past that — a board widened further by items — the floor wins over the
	# budget on purpose: cells that small stop being readable, and the page has
	# the room, since the offering column shrinks to meet it.
	assert_eq(BattlefieldView.fitted_cell(widest + 6), BattlefieldView.CELL_MIN,
		"an item-widened board bottoms out at the readable floor rather than vanishing")

# The pack is a strip of small tokens, not a column of named rows: a run carries
# a dozen relics and a dozen rows is taller than the battlefield they belong to.
func test_the_pack_is_one_small_token_per_item() -> void:
	var heart: ItemData = Data.get_item2(&"hollow_heart")
	assert_not_null(heart)
	GameState.add_item(heart)
	_ui._refresh_items()
	assert_eq(_ui._items_box.get_child_count(), PackStrip.stacks(GameState.inventory).size(),
		"one token per carried item (identical copies share one)")
	var token: Control = _ui._items_box.get_child(_ui._items_box.get_child_count() - 1)
	assert_lte(token.get_combined_minimum_size().x, 60.0,
		"and a token is small enough that a packful fits above the board")
	assert_true(String(token.tooltip_text).contains(heart.display_name),
		"the name it gave up is in the tooltip: %s" % token.tooltip_text)
	for other in _ui._items_box.get_children():
		assert_lte((other as Control).get_combined_minimum_size().x, 60.0,
			"every token is a token, not a row")

# IDENTICAL RELICS SHARE A TOKEN with a ×N on it (the owner, 5 Dec 2026) — during
# a pick too: a click on the token takes a copy the pick wants, and a pick for
# several counts them on it (test_count_picks.gd).
func _tokens_titled(title: String) -> Array:
	var out: Array = []
	for token in _ui._items_box.get_children():
		if token.has_meta(HoverCard.META) \
				and String(token.get_meta(HoverCard.META).get("title", "")) == title:
			out.append(token)
	return out

func test_identical_relics_stack_into_one_token_with_a_count() -> void:
	var heart: ItemData = Data.get_item2(&"hollow_heart")
	for _i in range(3):
		GameState.add_item(heart)
	_ui._refresh_items()
	var tokens: Array = _tokens_titled(heart.display_name)
	assert_eq(tokens.size(), 1, "three Hollow Hearts, one token")
	var pip: Control = (tokens[0] as Control).find_child("CountBadge", true, false)
	assert_not_null(pip, "wearing a count")
	if pip == null:
		return
	assert_eq((pip.find_children("*", "Label", true, false)[0] as Label).text, "×3")
	assert_string_contains(String(tokens[0].get_meta(HoverCard.META).get("subtitle", "")),
		"×3 held", "and the hover says it too")

func test_a_pick_that_wants_one_copy_takes_it_from_the_one_token() -> void:
	var heart: ItemData = Data.get_item2(&"hollow_heart")
	var copies: Array = []
	for _i in range(3):
		copies.append(GameState.add_item(heart))
	var answer: Array = []
	var started: bool = _ui.begin_owned_pick({"candidates": [copies[1]], "count": 1},
		func(chosen: Array): answer.append_array(chosen))
	assert_true(started, "the pick is asked in the strip")
	if not started:
		return
	var tokens: Array = _tokens_titled(heart.display_name)
	assert_eq(tokens.size(), 1, "the stack stays one token while the pick chooses from it")
	if tokens.is_empty():
		return
	assert_null((tokens[0] as Node).find_child("PickCount", true, false),
		"and wears no count: one is wanted")
	var tile: Control = (tokens[0] as Node).get_child((tokens[0] as Node).get_child_count() - 1)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	tile.gui_input.emit(ev)
	await wait_frames(2)
	assert_null(_ui.owned_pick(), "one click answered it")
	assert_eq(answer.size(), 1)
	assert_true(answer.size() == 1 and is_same(answer[0], copies[1]),
		"the copy the pick wanted, though the token is drawn as the first")

func test_the_pack_stays_in_the_right_column_in_both_phases() -> void:
	assert_true(_ui._right_col.is_ancestor_of(_ui._inv_wrap), "choosing: the pack is on the right")
	assert_true(_ui._inv_wrap.visible, "and the inventory never goes away")
	_pick_enemies(0)
	assert_true(_ui._right_col.is_ancestor_of(_ui._inv_wrap), "playing: it stays there")
	assert_true(_ui._inv_wrap.visible)

# WHAT IS FOLLOWING YOU IS THE STACK, and the board draws it. There is no summary
# line over the board any more — it said "2 closing in" above a picture of two
# bodies on two squares — so what these two guard is the count itself, which is
# what the line was ever quoting.
#
# A missed goal leaves two of them: the game's enemy and the escort that spawned
# with it (§7.5).
func test_a_missed_goal_leaves_both_bodies_following() -> void:
	_pick_enemies(0)
	# DISARMED, because this counts BODIES either side of a report and this test is
	# about the loop rather than about abilities (CLAUDE.md). Since §7.6 a body's
	# turn can add a body to the board — a spawner taking its turn during the
	# report makes the count 3 and reads exactly like the escort rule being wrong.
	_disarm_board()
	_quiet_report()                    # a missed goal leaves the pair following
	assert_eq(GameLoop2.stack.size(), 2, "the enemy and its escort are both out there")

# ...and while a game is being PLAYED, the enemy standing on the board for it is
# one body on that list, not two: it has stood in the stack with everything else
# since §7.2, so nothing gets to count it a second time.
func test_the_game_in_play_puts_one_body_on_the_board_not_two() -> void:
	_pick_solo(0)
	assert_eq(GameLoop2.stack.size(), 1, "the game in play put one body out there")

# --- rating is a button, never a pop-up -----------------------------------

func _rating_modal():
	for c in _ui.get_children():
		if c is RateGameModal:
			return c
	return null

func test_reporting_a_game_never_pops_the_rating_modal() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	assert_null(_rating_modal(), "finishing a game doesn't force the rating prompt")

func test_the_played_game_is_remembered_and_its_card_carries_the_rate_button() -> void:
	var played: GameData = _ui._choices[0]["game"]
	_pick_enemies(0)
	Page.report_beat(_ui)
	assert_eq(_ui._last_played_game, played, "the reported game is remembered for rating")
	# The offering's controls row no longer offers it: ★ Rate lives on the card a
	# game opens, for the game on that card.
	assert_false(Page.text_of(_ui._controls_row).contains("Rate"),
		"no Rate button over the offering: %s" % Page.text_of(_ui._controls_row))
	# Pressing the page's own prompt still opens the modal.
	_ui._prompt_rating(played)
	var modal: Control = _rating_modal()
	assert_not_null(modal, "the prompt opens the rating modal")
	# And it covers the screen, so the dim reads and clicks can't fall through to
	# the board behind it.
	assert_gt(modal.size.x, 0.0, "the modal fills the viewport")
	assert_gt(modal.size.y, 0.0, "the modal fills the viewport")

func test_a_game_card_offers_to_rate_the_game_on_it() -> void:
	var card: GameChoiceModal = _ui.open_choice(0)
	assert_not_null(card, "the card opens")
	if card == null:
		return
	var game: GameData = _ui._choices[0]["game"]
	var rate: Button = null
	for btn in card.find_children("*", "Button", true, false):
		if String((btn as Button).text).contains("Rate"):
			rate = btn
	assert_not_null(rate, "the card carries a ★ Rate button")
	if rate != null:
		assert_string_contains(rate.tooltip_text, game.display_name,
			"for the game on the card")
	var modal: Control = card.open_rating(game, rate)
	assert_not_null(modal, "and pressing it opens the rating modal over the card")
	assert_true(card.is_ancestor_of(modal), "parented to the card, so it is not behind it")
	_ui._dismiss_choice_modal()

# --- repeat beats pay a Dash (REPEAT_BEAT_DASH) ----------------------------

func test_first_clear_records_the_game_and_grants_no_dash() -> void:
	var played: GameData = _ui._choices[0]["game"]
	var dash_before: int = GameState.dash_charges
	var lifetime_before: int = GameStats.beaten_count(played.id)
	_pick_enemies(0)
	Page.report_beat(_ui)
	assert_true(GameState.has_beaten_game(played.id), "the clear is banked on the run")
	assert_eq(GameState.dash_charges, dash_before, "a first clear pays nothing extra")
	assert_eq(GameStats.beaten_count(played.id), lifetime_before + 1,
		"and the lifetime tally the Collection shows moved too")

func test_going_back_to_a_game_and_beating_it_grants_a_dash() -> void:
	# Stand where a game the run has already played is on offer (the run graph
	# lets you double back, so an offered game can be one you played earlier).
	var target: GameData = _ui._choices[0]["game"]
	GameState.note_game_played(target.id)
	_ui._build_choices()
	assert_eq(_ui._choices[0]["game"], target, "the offering is stable for the position")
	assert_true(bool(_ui._choices[0]["repeat"]), "the card is flagged as a return")
	var dash_before: int = GameState.dash_charges
	_pick_enemies(0)
	Page.report_beat(_ui)
	assert_eq(GameState.dash_charges, dash_before + _ui.REPEAT_BEAT_DASH,
		"going back and beating it granted a Dash")

func test_the_return_dash_asks_only_that_you_went_there_before() -> void:
	# PLAYED before, not beaten before. A game you failed and came back to is the
	# same journey back as one you cleared, and it is the journey the Dash pays
	# for — which is why the first trip is allowed to have gone badly.
	var target: GameData = _ui._choices[0]["game"]
	GameState.note_game_played(target.id)
	assert_false(GameState.has_beaten_game(target.id), "the first visit was a failure")
	_ui._build_choices()
	assert_true(bool(_ui._choices[0]["repeat"]), "and the card still flags the return")
	var dash_before: int = GameState.dash_charges
	_pick_enemies(0)
	Page.report_beat(_ui)
	assert_eq(GameState.dash_charges, dash_before + _ui.REPEAT_BEAT_DASH,
		"beating it this time pays, even though last time did not")

func test_a_game_played_but_not_beaten_pays_nothing_until_you_beat_it() -> void:
	# The goal is still what has to be earned on the return trip.
	var target: GameData = _ui._choices[0]["game"]
	GameState.note_game_played(target.id)
	_ui._build_choices()
	var dash_before: int = GameState.dash_charges
	_pick_enemies(0)
	_ui.report(false)
	assert_eq(GameState.dash_charges, dash_before,
		"a second visit that misses the goal again is not a return worth paying for")

# --- beaten means WON -------------------------------------------------------
#
# Reporting a MISSED goal used to bank the game exactly as a win did: the run's
# beaten list, the lifetime "⚔ Beaten N times" the Collection and tier list
# print, and the repeat-beat Dash all counted a visit. Every one of those reads
# as a claim about winning, so all of them require the goal to have been met.

func test_a_missed_goal_is_not_a_beat() -> void:
	var played: GameData = _ui._choices[0]["game"]
	var lifetime_before: int = GameStats.beaten_count(played.id)
	var run_before: int = GameState.total_games_beaten
	_pick_enemies(0)
	_ui.report(false)
	assert_false(GameState.has_beaten_game(played.id),
		"failing a game does not put it on the run's beaten list")
	assert_eq(GameState.total_games_beaten, run_before,
		"nor move the run's count")
	assert_eq(GameStats.beaten_count(played.id), lifetime_before,
		"nor the lifetime tally the Collection prints")

func test_a_missed_goal_still_advances_the_run() -> void:
	# The game was still played and the board still closed in — only the CREDIT is
	# withheld, which is what separates this from an escape.
	var gp_before: int = GameState.games_played
	_pick_solo(0)
	_quiet_report()
	assert_eq(GameState.games_played, gp_before + 1, "the game is behind you")
	assert_eq(GameLoop2.stack_size(), 1, "and its enemy followed you out")

func test_failing_a_game_you_beat_earlier_pays_no_dash() -> void:
	var target: GameData = _ui._choices[0]["game"]
	GameState.note_game_beaten(target.id)
	_ui._build_choices()
	var dash_before: int = GameState.dash_charges
	_pick_enemies(0)
	_ui.report(false)
	assert_eq(GameState.dash_charges, dash_before,
		"the repeat Dash is for beating it again, not for failing it again")

func test_only_a_won_amulet_records_the_win() -> void:
	var played: GameData = _ui._choices[0]["game"]
	var wins_before: int = GameStats.amulet_wins(played.id)
	_pick_enemies(0)
	_ui.report(false)
	assert_eq(GameStats.amulet_wins(played.id), wins_before,
		"a missed goal is not an amulet win either")

# Every label/button/rich-text string under a node, flattened — enough to assert
# what a screen actually says without reaching into its layout.
# Where the FIRST body on the board has its row. Keyed off the body's own goal
# because a goal row no longer opens with a fixed word — "Cleared:" came off the
# front of them (§7.7), since an unticked row had not cleared anything.
func _body_row_index() -> int:
	if GameLoop2.stack.is_empty():
		return -1
	return _row_index(GameLoop2.entry_goal(GameLoop2.stack[0]))

func test_the_popup_shows_the_dash_bonus_for_a_repeat() -> void:
	var target: GameData = _ui._choices[0]["game"]
	GameState.note_game_played(target.id)
	_ui._build_choices()
	_ui._render_choices()
	var bonus: String = "⚡ Gain +%d Dash" % _ui.REPEAT_BEAT_DASH
	assert_true(Page.text_of(_ui.open_choice(0)).contains(bonus),
		"the popup says what going back and beating it grants")
	_ui._choice_modal._close()
	# A game the run has not been to says nothing about it.
	GameState.played_games.clear()
	_ui._build_choices()
	_ui._render_choices()
	assert_false(Page.text_of(_ui.open_choice(0)).contains(bonus),
		"and nothing about it on a game you have never been to")

# --- revisiting a game offers a different draw -----------------------------

# The offering is drawn in a stable position-seeded order, but ARRIVING at a game
# again re-seeds it: doubling back is a fresh decision, not a rerun.
func test_revisiting_a_game_redraws_the_offering() -> void:
	# Find a hub with more neighbours than the offering can show — only there can
	# the games in the slots change at all.
	var hub: StringName = &""
	for g in Data.all_games():
		if RunGraph.neighbors(g.id).size() > _ui.offer_count() + 2:
			hub = g.id
			break
	if hub == &"":
		pass_test("no hub node in this run's graph")
		return
	GameState.set_current_game(hub)          # arrival #1
	_ui._build_choices()
	var first_draw: Array = _ui._choices.map(func(c): return c["slot"])
	# Re-building without moving must NOT reshuffle (bash / transmute rely on it).
	_ui._build_choices()
	assert_eq(_ui._choices.map(func(c): return c["slot"]), first_draw,
		"standing still keeps the same games in the slots")
	# Walk away and come back a few times: the draw has to change.
	var changed: bool = false
	for _i in range(4):
		GameState.set_current_game(&"__elsewhere__")
		GameState.set_current_game(hub)      # arrival #2, #3, …
		_ui._build_choices()
		if _ui._choices.map(func(c): return c["slot"]) != first_draw:
			changed = true
			break
	assert_true(changed, "revisiting %s drew a different set of games" % hub)

# --- a pickup's effects show on the HUD immediately ------------------------

func test_claimed_loot_updates_the_screen_immediately() -> void:
	var heart: ItemData = Data.get_item2(&"hollow_heart")   # +4 Max Health on acquire
	assert_not_null(heart)
	var max_before: int = GameState.max_hp
	var drop: Dictionary = {"item": heart}
	_ui._drop_queue.append(drop)
	_ui._collect_drop(drop)
	assert_eq(GameState.max_hp, max_before + 4, "the pickup's effect landed")
	# In the frame it lands in: a second Health change in one frame is painted at
	# the frame's end, before the frame is drawn (Overworld2._once_a_frame).
	await wait_process_frames(1)
	assert_true(_ui._board._hero_hp.text.contains("%d/%d" % [GameState.hp, GameState.max_hp]),
		"and the hero already shows it: %s" % _ui._board._hero_hp.text)

func test_the_verb_chips_follow_a_gain_without_a_loop_resolve() -> void:
	# Dash sits under the offering now rather than on the HUD, but it has to move
	# for the same reason the HUD's numbers do: an item off a drop or a chest can
	# hand you a charge between one frame and the next.
	var before: String = Page.text_of(_ui._select_stats)
	GameState.grant_run_stat("dash", 2)      # emits stats_changed, no loop tick
	await wait_process_frames(1)              # painted by the end of this frame
	var after: String = Page.text_of(_ui._select_stats)
	assert_ne(after, before, "the chips repaint off the stat change")
	assert_true(after.contains("Dash %d" % GameState.dash_charges),
		"showing the new Dash count: %s" % after)

func test_bash_removes_a_choice_from_the_pool() -> void:
	GameState.bash = 1
	_stand_where_a_bash_is_legal()
	var idx: int = _first_bashable()
	var bashed_id: StringName = _ui._choices[idx]["slot"]
	_ui.bash_choice(idx)
	assert_true(GameLoop2.is_bashed(bashed_id), "the game is destroyed out of the pool")
	assert_eq(GameState.bash, 0, "bash spent a charge")
	# The bashed game no longer appears in the offering (a limited offering may
	# backfill the freed slot from the reachable pool).
	for c in _ui._choices:
		assert_ne(c["slot"], bashed_id, "bashed game not re-offered")

# A BASH DOES NOT DODGE THE CAPSTONE, and it no longer could: the boss rides the
# SPAWN EVENT rather than the card (§19.6), so whichever game backfills the slot,
# the third spawn still closes the band. This used to be a claim about every
# remaining CHOICE carrying a boss; it is a claim about the board now.
func test_bashing_does_not_dodge_the_capstone() -> void:
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	GameState.bash = 1
	_stand_where_a_bash_is_legal()
	var idx: int = _first_bashable()
	var bashed_id: StringName = _ui._choices[idx]["slot"]
	_ui.bash_choice(idx)
	assert_eq(GameState.bash, 0, "bash is allowed with a capstone due")
	assert_true(GameLoop2.is_bashed(bashed_id), "the game was destroyed")
	assert_true(_ui._boss_due_next(), "and the band still closes on the next spawn")
	_pick_as()
	assert_true(_a_boss_is_standing(), "the capstone walked on anyway")


func test_transmuting_does_not_dodge_the_capstone() -> void:
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	GameState.transmute = 1
	_ui._build_choices()
	if _ui._choices.size() < 2:
		pending("graph too sparse for an off-map transmute target")
		return
	_ui.transmute_choice(0)
	assert_true(_ui._boss_due_next(), "a transmute does not move the counter")
	_pick_as()
	assert_true(_a_boss_is_standing(), "the capstone walked on anyway")


func _a_boss_is_standing() -> bool:
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry.get("enemy")
		if e != null and e.is_boss():
			return true
	return false

# --- helpers for the sections below ---------------------------------------

# The first offered card that bash is actually allowed to destroy — bashing the
# amulet is refused (it's the run's goal), and picking index 0 blindly makes any
# bash test flaky on the runs where the amulet lands in the offering.
# The first card an ORDINARY bash lands on: not the Amulet, and not a rift. A rift
# card's bash is a different verb — the rift stays open and another off-map game
# comes through it (GameLoop2.bash_rift), so the slot is never "bashed" and no new
# game takes it — and a Rift Key card bashes its game, not its slot. Both are
# test_rifts.gd's subject. Taking whichever card came first made the bash tests
# here fail whenever a run laid a rift beside the hub they stand at (CI, 17 Oct;
# confirmed by bashing six rift cards in a stress loop: every one kept its slot).
func _first_bashable() -> int:
	for i in range(_ui._choices.size()):
		var c: Dictionary = _ui._choices[i]
		if bool(c["amulet"]) or c.has("rift_key") or RunGraph.is_rift_game(c["slot"]):
			continue
		return i
	return 0

# THE RUN OPENS SOMEWHERE RANDOM, and once in a while that is a dead end: one
# card on the offering and nothing behind it to refill the slot, where a bash is
# REFUSED ("bashing would leave nowhere to go") — correctly, and silently as far
# as these tests could tell. Seen on `necroking`. So they stand at a hub first.
func _stand_where_a_bash_is_legal() -> void:
	var hub: StringName = _hub_with_spare_neighbours()
	if hub != &"":
		GameState.set_current_game(hub)
	_ui._build_choices()

# A game with more connections than the offering can show, so there is a spare
# neighbour for a bashed slot to be refilled from. &"" when the graph has none.
func _hub_with_spare_neighbours() -> StringName:
	for g in Data.all_games():
		if RunGraph.neighbors(g.id).size() > _ui.offer_count() + 1:
			return g.id
	return &""

# --- choose your start (the run's opening screen) --------------------------

func test_a_fresh_run_opens_on_the_start_picker() -> void:
	_ui.start_run()
	assert_eq(_ui._phase, OVERWORLD.Phase.START_SELECT, "a fresh run opens on the start picker")
	assert_eq(String(GameState.current_game_id), "", "no position on the graph until one is taken")
	assert_ne(String(GameState.amulet_game_id), "", "but the amulet is already rolled")
	assert_true(_ui._choices.is_empty(), "and there is no travel offering yet")

func test_the_start_picker_offers_a_card_per_genre_and_never_repeats_one() -> void:
	_ui.start_run()
	assert_eq(_ui._start_options.size(), RunGraph.NUM_START_OPTIONS,
		"the panel offers %d starts" % RunGraph.NUM_START_OPTIONS)
	var types: Dictionary = {}
	for opt in _ui._start_options:
		types[int(opt["type"])] = true
	assert_eq(types.size(), _ui._start_options.size(), "each offered start is a different game type")

func test_every_offered_start_sits_in_the_amulet_distance_band() -> void:
	_ui.start_run()
	for opt in _ui._start_options:
		var game: GameData = opt["game"]
		var dist: Dictionary = RunGraph.bfs_distances(game.id)
		var hops: int = int(dist.get(GameState.amulet_game_id, -1))
		assert_eq(hops, int(opt["path_len"]),
			"%s's card shows its real graph distance" % game.display_name)
		assert_true(hops >= RunGraph.MIN_PATH_LENGTH and hops <= RunGraph.MAX_PATH_LENGTH,
			"%s is %d games from the amulet, inside the %d-%d band" % [
				game.display_name, hops, RunGraph.MIN_PATH_LENGTH, RunGraph.MAX_PATH_LENGTH])

# The two cards are a choice of RUN LENGTH as well as genre: distance from the
# Amulet decides how many games the run gets in the calm band before the end of
# every game starts standing bodies up (RunDifficulty.pressure_for_hops). Two cards at the same
# distance would offer a genre and nothing else.
#
# It is a preference, not a promise — an Amulet can have every in-band start at a
# single distance (one does on the owned catalog at 4..7, and 16 did at 5..8) — so
# the assertion is that the panel took a spread WHERE ONE EXISTED, which is
# checked against the graph rather than assumed.
func test_the_starts_are_different_distances_when_the_graph_allows_it() -> void:
	for _attempt in range(12):
		_ui.start_run()
		var amulet: StringName = GameState.amulet_game_id
		if _ui._start_options.size() < 2:
			continue
		var lens: Dictionary = {}
		for opt in _ui._start_options:
			lens[int(opt["path_len"])] = true
		# AT LEAST TWO, not as many as possible (RunGraph.SPREAD_MIN_DISTANCES):
		# hunting for a third distance over-picked the few games that sit at one.
		var want: int = mini(RunGraph.SPREAD_MIN_DISTANCES,
			_best_spread(amulet, _ui._start_options.size()))
		assert_gte(lens.size(), want,
			"the panel shows at least %d distances when its genres can reach them" % want)


# The most distinct distances a panel of `want` cards could POSSIBLY show against
# this Amulet — which is the only honest thing to compare the panel against.
#
# It used to be compared against "how many distances exist at all", and that was
# wrong in two ways that only surfaced once the panel went to three cards. The
# spread takes ONE CARD PER GENRE, so a distance nothing of the right genre sits
# at is a distance the panel cannot use: §19.3.2 measured 33 owned Amulets that
# field their three genres at only two distances. And a start has to clear the
# route floor (§19.3) to be offered at all, which the old count ignored entirely.
#
# So this is a maximum matching of genres to distances, brute-forced over at most
# 4 genres — the same thing _spread_across_band maximises, stated independently
# rather than by calling it.
#
# AT THE FLOOR THE PANEL WAS HELD TO (Overworld2._start_floor). With rifts on, the
# generator tries the raised RIFT_FLOOR first, and a panel built there is drawn
# from fewer starts than one at ROUTE_SLACK_FLOOR — and with rifts on, a start one
# game short of the floor still qualifies when its route has room for the path
# rift that makes it up (docs/rifts-design.md §4). This oracle used to measure at
# the ordinary floor whatever the panel was built at, and failed intermittently
# with rifts on: "expected 2 to equal 3" was a raised-floor panel being held to
# the ordinary floor's spread.
func _best_spread(amulet: StringName, want: int) -> int:
	var band: Vector2i = RunConfig.path_band()
	var floor: int = _ui._start_floor
	var rifts_on: bool = RunGraph.rifts_available()
	var d_to: Dictionary = RunGraph.bfs_distances(amulet)
	var all: Array[GameData] = []
	for g in Data.all_games():
		if g is GameData and RunGraph.passes_filter(g):
			all.append(g)
	var by_genre: Dictionary = {}        # genre -> {distance: true}
	for g in RunGraph.eligible_starts_from(all):
		if g.id == amulet:
			continue
		var hops: int = int(d_to.get(g.id, -1))
		if hops < band.x or hops > band.y:
			continue
		var slack: int = RunGraph.route_slack(g.id, amulet)
		if slack < floor and not (rifts_on and slack == floor - 1
				and not RunGraph.rift_spots(g.id, amulet).is_empty()):
			continue
		if not by_genre.has(int(g.type)):
			by_genre[int(g.type)] = {}
		(by_genre[int(g.type)] as Dictionary)[hops] = true
	var genres: Array = by_genre.keys()
	return _match_spread(genres, by_genre, 0, {}, 0, mini(want, genres.size()))


# Pick `want` of the remaining genres and count the distinct distances they can
# cover between them; return the best any choice manages.
func _match_spread(genres: Array, by_genre: Dictionary, at: int, used: Dictionary,
		picked: int, want: int) -> int:
	if picked == want:
		return used.size()
	if at >= genres.size():
		return used.size()
	var best := 0
	# Take this genre, at each distance it could sit at…
	for hops in (by_genre[genres[at]] as Dictionary).keys():
		var next: Dictionary = used.duplicate()
		next[hops] = true
		best = maxi(best, _match_spread(genres, by_genre, at + 1, next, picked + 1, want))
	# …or skip it, when another genre spreads further.
	best = maxi(best, _match_spread(genres, by_genre, at + 1, used, picked, want))
	return best

func test_the_panel_keeps_both_cards_when_no_spread_is_possible() -> void:
	# The fallback is the point: an Amulet with nothing to spread across must
	# still get a full panel rather than a short one.
	for _attempt in range(12):
		_ui.start_run()
		assert_eq(_ui._start_options.size(), RunGraph.NUM_START_OPTIONS,
			"the panel is full whether or not the lengths could differ")

func test_the_longer_route_is_the_first_card() -> void:
	# Distance leads the display order, so the panel reads the same way every run
	# instead of reshuffling on branch score.
	for _attempt in range(8):
		_ui.start_run()
		var prev: int = 1 << 30
		for opt in _ui._start_options:
			assert_true(int(opt["path_len"]) <= prev,
				"cards run longest-first: %d after %d" % [int(opt["path_len"]), prev])
			prev = int(opt["path_len"])

func test_choosing_a_start_places_the_player_and_opens_the_run_on_it() -> void:
	_ui.start_run()
	var chosen: GameData = _ui._start_options[1]["game"]
	var waiting: GoalEnemyData = _ui._start_options[1]["enemy"]
	_ui.choose_start(1)
	assert_eq(GameState.current_game_id, chosen.id, "the player stands on the chosen start")
	assert_eq(GameState.start_game_id, chosen.id, "and the run records it as its start")
	assert_true(_ui._start_options.is_empty(), "the start panel is done with")
	assert_gt(_ui._choices.size(), 0, "the start's neighbours are already on the table")
	# The start is the run's FIRST GAME, not a doorstep: it spawns what was
	# advertised on its card and hands over the tries any game hands over.
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "the run opens in the report step")
	assert_true(GameLoop2.has_arrivals(), "with an enemy standing on the board")
	assert_eq(GameLoop2.arrival().get("enemy"), waiting,
		"and it is the one the card said was waiting there")
	assert_eq(_ui._chosen.get("game"), chosen, "the start is the game in play")
	assert_eq(GameState.shields, GameLoop2.shields_for_game(chosen),
		"and it granted its tries")

func test_a_start_card_opens_the_ordinary_choice_popup() -> void:
	_ui.start_run()
	var modal = _ui.open_start_choice(0)
	assert_not_null(modal, "the start card opens a popup like any other card")
	assert_eq(_ui._phase, OVERWORLD.Phase.START_SELECT, "opening it chooses nothing")
	var enemy: GoalEnemyData = _ui._start_options[0]["enemy"]
	var text: String = _modal_text(modal)
	assert_true(text.contains(_ui._start_options[0]["game"].display_name), "it names the game")
	if enemy != null:
		assert_true(text.contains(enemy.display_name), "and the enemy waiting there")
	modal.travel()
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "and its button starts the run on it")

func test_the_start_popup_withholds_bash_and_transmute() -> void:
	_ui.start_run()
	GameState.bash = 3
	GameState.transmute = 3
	var modal = _ui.open_start_choice(0)
	var text: String = _modal_text(modal)
	assert_false(text.contains("Bash"), "there is no offering to reshape yet")
	assert_false(text.contains("Transmute"), "nor a slot to paste over")
	modal._close()

# Every Label / Button / RichTextLabel in a built modal, flattened.
func _modal_text(node: Node) -> String:
	var out: String = ""
	if node is Label or node is Button:
		out += String(node.text) + "\n"
	elif node is RichTextLabel:
		out += node.get_parsed_text() + "\n"
	for child in node.get_children():
		out += _modal_text(child)
	return out

func test_the_start_picker_ignores_a_travel_pick() -> void:
	_ui.start_run()
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.START_SELECT, "travel is not a thing yet")
	assert_false(GameLoop2.has_arrivals(), "and nothing spawned")

# --- bash: destroy the game, refill the slot from the same pool -------------

func test_bash_refills_the_slot_from_a_connected_game() -> void:
	var hub: StringName = _hub_with_spare_neighbours()
	if hub == &"":
		pass_test("no node with a spare connection in this run's graph")
		return
	GameState.set_current_game(hub)
	_ui._build_choices()
	GameState.bash = 1
	var idx: int = _first_bashable()
	var bashed_id: StringName = _ui._choices[idx]["slot"]
	var before: Array = _ui._choices.map(func(c): return c["slot"])
	_ui.bash_choice(idx)
	var after: Array = _ui._choices.map(func(c): return c["slot"])
	assert_true(GameLoop2.is_bashed(bashed_id), "the bashed game is destroyed for the run")
	assert_eq(after.size(), before.size(), "the offering kept its size")
	assert_false(after.has(bashed_id), "the destroyed game is off the table")
	var fresh: Array = after.filter(func(s): return not before.has(s))
	assert_eq(fresh.size(), 1, "exactly one new game took the freed slot")
	assert_true(RunGraph.neighbors(hub).has(StringName(fresh[0])),
		"and the replacement is connected to where the player is standing")

func test_a_bashed_slot_never_offers_the_destroyed_game_again() -> void:
	var hub: StringName = _hub_with_spare_neighbours()
	if hub == &"":
		pass_test("no node with a spare connection in this run's graph")
		return
	GameState.set_current_game(hub)
	_ui._build_choices()
	GameState.bash = 1
	var bashed_id: StringName = _ui._choices[_first_bashable()]["slot"]
	_ui.bash_choice(_first_bashable())
	# Walk away and come back — a re-seeded draw must still skip the destroyed game.
	for _i in range(4):
		GameState.set_current_game(&"__elsewhere__")
		GameState.set_current_game(hub)
		_ui._build_choices()
		for c in _ui._choices:
			assert_ne(c["slot"], bashed_id, "the destroyed game stays out of the pool")

func test_bashing_one_card_leaves_the_other_cards_enemies_alone() -> void:
	var hub: StringName = _hub_with_spare_neighbours()
	if hub == &"":
		pass_test("no node with a spare connection in this run's graph")
		return
	GameState.set_current_game(hub)
	_ui._build_choices()
	GameState.bash = 1
	var idx: int = _first_bashable()
	var kept: Dictionary = {}
	for i in range(_ui._choices.size()):
		if i != idx:
			kept[_ui._choices[i]["slot"]] = (_ui._choices[i]["enemy"] as GoalEnemyData).id
	_ui.bash_choice(idx)
	for c in _ui._choices:
		if kept.has(c["slot"]):
			assert_eq((c["enemy"] as GoalEnemyData).id, kept[c["slot"]],
				"the untouched card kept the enemy it was showing")

func test_the_amulet_game_cannot_be_bashed() -> void:
	var amulet: StringName = GameState.amulet_game_id
	var nbrs: Array = RunGraph.neighbors(amulet)
	if nbrs.is_empty():
		pass_test("the amulet has no neighbour to stand on")
		return
	GameState.set_current_game(nbrs[0])
	_ui._build_choices()
	var idx: int = -1
	for i in range(_ui._choices.size()):
		if bool(_ui._choices[i]["amulet"]):
			idx = i
	assert_gt(idx, -1, "standing next to the amulet puts it in the offering")
	GameState.bash = 1
	_ui.bash_choice(idx)
	assert_eq(GameState.bash, 1, "the charge is not spent")
	assert_false(GameLoop2.is_bashed(amulet), "the run's goal survives")

func test_bash_is_refused_when_it_would_leave_nowhere_to_go() -> void:
	# A node with exactly one connection: destroying that one card would strand
	# the run, so the bash is refused rather than the slot left empty.
	var leaf: StringName = &""
	for g in Data.all_games():
		if RunGraph.neighbors(g.id).size() == 1:
			leaf = g.id
			break
	if leaf == &"":
		pass_test("no single-connection node in this run's graph")
		return
	GameState.set_current_game(leaf)
	_ui._build_choices()
	assert_eq(_ui._choices.size(), 1, "a leaf node offers exactly one game")
	GameState.bash = 1
	_ui.bash_choice(0)
	assert_eq(GameState.bash, 1, "the charge is kept")
	assert_eq(_ui._choices.size(), 1, "and the last card stays on the table")

# …AND A RIFT KEY'S CARDS DO NOT COUNT AS SOMEWHERE TO GO. They lead on along the
# ordinary roads, so shutting the last of those takes them too, and a dead end
# with a key in hand was left with no cards at all (the test bot, 29 Dec 2026).
func test_a_rift_key_does_not_let_the_last_road_be_bashed() -> void:
	GameState.keys = 1
	var keyed: bool = false
	for g in Data.all_games():
		if RunGraph.neighbors(g.id).size() != 1 or g.id == GameState.goal_game_id() \
				or RunGraph.neighbors(g.id).has(GameState.goal_game_id()):
			continue
		GameState.set_current_game(g.id)
		_ui._build_choices()
		if _ui._choices.any(func(c): return c.has("rift_key")):
			keyed = true
			break
	if not keyed:
		pending("no dead end in this run's graph is dealt a rift card")
		return
	GameState.bash = 1
	var road: int = -1
	for i in _ui._choices.size():
		if not _ui._choices[i].has("rift_key"):
			road = i
	assert_false(_ui.bash_choice(road), "the only real road out is not for bashing")
	assert_eq(GameState.bash, 1, "the charge is kept")
	assert_false(_ui._choices.is_empty(), "and there is still somewhere to go")

# NO TELEPORT LANDS WHERE EVERY WAY ON IS BASHED: once its game was played, the
# offering there was empty for good (the test bot, 29 Dec 2026).
func test_no_teleport_lands_on_a_game_the_bashes_have_cut_off() -> void:
	var here: StringName = GameState.current_game_id
	var amulet: StringName = GameState.goal_game_id()
	var wide := {"kind": "teleport", "dir": "same", "spread": 99}
	var shut: StringName = &""
	for gid in _ui.loot_teleport_pool(wide):
		var nbrs: Array = RunGraph.neighbors(gid)
		if nbrs.size() <= 3 and not nbrs.has(here) and not nbrs.has(amulet):
			shut = gid
			break
	if shut == &"":
		pending("no small game clear of both ends of this run")
		return
	assert_true(_ui._reachable(shut), "on the list while its roads stand")
	for nb in RunGraph.neighbors(shut):
		GameLoop2.bashed.append(nb)
	assert_false(_ui.loot_teleport_pool(wide).has(shut), "the scroll and the wand skip it")
	assert_false(_ui._reachable(shut), "and so do the cards")
	assert_false(_ui.loot_teleport_pool(wide).is_empty(), "with somewhere else to land")
	for gid in _ui.loot_teleport_pool(wide):
		assert_true(RunGraph.neighbors(gid).any(func(n): return not GameLoop2.is_bashed(n)),
			"%s has a way on" % gid)

# --- saving and resuming a run --------------------------------------------

func test_a_saved_run_round_trips_through_a_live_overworld() -> void:
	GameState.bash = 1
	var idx: int = _first_bashable()
	var destroyed: StringName = _ui._choices[idx]["slot"]
	_ui.bash_choice(idx)
	_pick_enemies(0)
	_ui.report(false)                       # a missed goal leaves an enemy following
	_pick_enemies(0)                             # and a game is now in play
	GameState.bombs = 2
	var expect_game: StringName = GameState.current_game_id
	var expect_hp: int = GameState.hp
	var expect_shields: int = GameState.shields
	var expect_stack: int = GameLoop2.stack_size()
	var expect_chosen: StringName = (_ui._chosen["game"] as GameData).id
	var expect_choices: int = _ui._choices.size()
	assert_true(SaveSystem.save_named("round trip"), "the run wrote to disk")

	# Wipe the run to nothing, then load it back into the still-mounted overworld.
	GameState.reset_run()
	GameLoop2.reset()
	GameState.set_overworld_context(_ui)    # reset_run clears the registration
	assert_true(SaveSystem.load_named("round trip"), "the save read back")

	assert_eq(GameState.current_game_id, expect_game, "the player is where they were")
	assert_eq(GameState.hp, expect_hp, "Health came back")
	assert_eq(GameState.shields, expect_shields, "the tries at the game in play came back")
	assert_eq(GameState.bombs, 2, "the board verbs came back")
	assert_eq(GameLoop2.stack_size(), expect_stack, "the followers came back")
	assert_true(GameLoop2.is_bashed(destroyed), "the destroyed game is still destroyed")
	assert_true(GameLoop2.has_arrivals(), "the game in play is still in play")
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "and the screen is back on the report step")
	assert_eq((_ui._chosen["game"] as GameData).id, expect_chosen, "reporting on the same game")
	assert_eq(_ui._choices.size(), expect_choices, "the offering came back with it")

func test_a_restored_follower_keeps_its_place_on_the_board() -> void:
	_pick_solo(0)
	_quiet_report()
	var entry: Dictionary = GameLoop2.stack[0]
	var expect: Dictionary = {
		"enemy": (entry["enemy"] as GoalEnemyData).id,
		"col": int(entry["col"]), "row": int(entry["row"]),
		"health": int(entry["health"]), "instance": int(entry["instance"]),
	}
	# AS MANY AS WERE SAVED, and the follower found BY INSTANCE: the miss above can
	# stand a second body up (the road's end-of-game spawns, §19.5), and asserting
	# exactly one failed on the runs where it did.
	var saved_count: int = GameLoop2.stack_size()
	assert_true(SaveSystem.save_named("board"))
	GameState.reset_run()
	GameLoop2.reset()
	GameState.set_overworld_context(_ui)
	assert_true(SaveSystem.load_named("board"))
	assert_eq(GameLoop2.stack_size(), saved_count, "the follower came back")
	var back: Dictionary = GameLoop2.entry_for(int(expect["instance"]))
	assert_false(back.is_empty(), "under the same instance handle")
	if back.is_empty():
		return
	assert_eq((back["enemy"] as GoalEnemyData).id, expect["enemy"], "the same enemy")
	assert_eq(int(back["col"]), int(expect["col"]), "standing in the same column")
	assert_eq(int(back["row"]), int(expect["row"]), "and the same row")
	assert_eq(int(back["health"]), int(expect["health"]), "with the same goals left on it")
	assert_eq(int(back["instance"]), int(expect["instance"]), "under the same instance handle")

func test_a_load_with_no_overworld_mounted_parks_the_view_for_the_next_one() -> void:
	_pick_enemies(0)
	assert_true(SaveSystem.save_named("parked"))
	GameState.clear_overworld_context(_ui)
	assert_true(SaveSystem.load_named("parked"))
	assert_true(SaveSystem.has_pending_resume(), "the view waits for an overworld to boot")
	var view: Dictionary = SaveSystem.take_pending_view_state()
	assert_false(SaveSystem.has_pending_resume(), "claiming it clears the handshake")
	assert_eq(int(view.get("phase", -1)), OVERWORLD.Phase.PLAYING,
		"and it carries the screen the run was on")
	GameState.set_overworld_context(_ui)

func test_carried_items_survive_a_save_load_without_compounding() -> void:
	var vajra: ItemData = Data.get_item2(&"vajra")          # +1 Bash on pickup
	var heart: ItemData = Data.get_item2(&"hollow_heart")   # +4 Max Health on pickup
	assert_not_null(vajra)
	assert_not_null(heart)
	GameState.add_item(vajra)
	GameState.add_item(heart)
	var expect_bash: int = GameState.bash
	var expect_max_hp: int = GameState.max_hp
	var expect_items: int = GameState.inventory.size()
	assert_true(SaveSystem.save_named("pack"))
	GameState.reset_run()
	GameLoop2.reset()
	GameState.set_overworld_context(_ui)
	assert_true(SaveSystem.load_named("pack"))
	assert_eq(GameState.inventory.size(), expect_items, "the pack came back")
	assert_eq(GameState.bash, expect_bash, "Bash is what it was — not doubled by the reload")
	assert_eq(GameState.max_hp, expect_max_hp, "and neither is Max Health")

# The run's SCROLL ALPHABET has to survive the same trip, for the reason the pill
# and potion colour maps do: a reload that redealt the titles would wipe out
# everything the player had worked out about them, which is the only thing an
# identification minigame is made of.
func test_a_reload_keeps_the_scroll_titles_the_run_dealt() -> void:
	ScrollSystem.ensure_names()
	var dealt: Dictionary = GameState.scroll_name_map.duplicate()
	assert_false(dealt.is_empty(), "the run dealt an alphabet to begin with")
	assert_true(SaveSystem.save_named("titles"))
	GameState.reset_run()
	GameLoop2.reset()
	GameState.set_overworld_context(_ui)
	assert_true(SaveSystem.load_named("titles"))
	ScrollSystem.ensure_names()          # must be a no-op, not a fresh deal
	assert_eq(GameState.scroll_name_map, dealt,
		"ZELGO MER is still ZELGO MER after the reload")

func test_reporting_a_game_keeps_the_run_recoverable() -> void:
	_pick_enemies(0)
	_ui.report(false)
	assert_true(SaveSystem.has_autosave(), "the run keeps a recovery point")
	var summaries: Array = SaveSystem.list_resumable()
	assert_gt(summaries.size(), 0, "and the Continue list can see it")
	assert_true(bool(summaries[0].get("autosave", false)), "the autosave leads the list")

# Walk everything on the board into striking range, so a lost run's turn (§3) has
# something to swing back with. The columns are set straight rather than marched
# by reporting games at the board: these tests are about what the TICK does, and
# getting there properly would resolve several games' worth of other rules first.
func _board_into_reach() -> void:
	for entry in GameLoop2.stack:
		entry["col"] = 1

func test_a_lost_run_clears_its_recovery_point() -> void:
	_pick_enemies(0)
	assert_true(SaveSystem.has_autosave(), "there is something to clear")
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.hp = 1
	_board_into_reach()
	_ui.log_attempt()                       # out of shields, the board takes its turn
	_ui._end_resolve()                      # and the playback of it lands
	assert_true(GameLoop2.run_over, "the run ended")
	assert_false(SaveSystem.has_autosave(), "Continue must not offer a finished run")

# ---------------------------------------------------------------------------
# Routing: what a card says about where it puts you
#
# Every offered game is a routing decision, and the card states it up front —
# the Amulet itself, a step along a shortest path, or ground given away.
# ---------------------------------------------------------------------------

# A game one step nearer the Amulet than where the player stands.
func _a_step_forward() -> StringName:
	var dag: Dictionary = RunGraph.shortest_path_dag(
		GameState.current_game_id, GameState.amulet_game_id)
	var layers: Array = dag.get("layers", [])
	if layers.size() < 2 or (layers[1] as Array).is_empty():
		return &""
	return StringName(layers[1][0])

func test_a_step_along_the_shortest_path_reads_as_optimal() -> void:
	var forward: StringName = _a_step_forward()
	assert_ne(String(forward), "", "there is a route to the Amulet from the start")
	if forward == &"":
		return
	var note: Dictionary = _ui.route_note({"slot": forward, "amulet": false})
	assert_true(String(note["text"]).contains("OPTIMAL"),
		"the card calls it out: %s" % note["text"])
	assert_eq(_ui.steps_to_amulet(forward), _ui.steps_to_amulet(GameState.current_game_id) - 1,
		"and it really is a step closer")

func test_the_amulet_card_says_it_is_the_amulet() -> void:
	var note: Dictionary = _ui.route_note({
		"slot": GameState.amulet_game_id, "amulet": true})
	assert_true(String(note["text"]).contains("AMULET"),
		"the run-ending card names itself: %s" % note["text"])
	assert_eq(note["color"], UITheme.GOLD, "in the Amulet's own colour")

func test_a_card_that_walks_away_reads_as_a_detour() -> void:
	# A game FURTHER from the Amulet than where the player stands: landing there
	# costs ground, and the card has to say so before it's clicked. (Bash and
	# Transmute can put any game on a card, so this isn't restricted to
	# neighbours — the label is judged on distance, not adjacency.)
	var here: int = _ui.steps_to_amulet(GameState.current_game_id)
	assert_gt(here, 0, "the run starts some distance out")
	var away: StringName = &""
	for gid in _ui._amulet_dist.keys():
		if int(_ui._amulet_dist[gid]) > here:
			away = gid
			break
	assert_ne(String(away), "", "the graph has ground to lose")
	var note: Dictionary = _ui.route_note({"slot": away, "amulet": false})
	assert_true(String(note["text"]).contains("Detour"),
		"a step backwards is labelled one: %s" % note["text"])
	# And a game the same distance out is neither progress nor loss.
	var level: StringName = &""
	for gid in _ui._amulet_dist.keys():
		if int(_ui._amulet_dist[gid]) == here and gid != GameState.current_game_id:
			level = gid
			break
	if level != &"":
		assert_true(String(_ui.route_note({"slot": level, "amulet": false})["text"]).contains("Sideways"),
			"and standing still is labelled that")

# A BASHED GAME IS NOT A WAY THROUGH (the owner, 11 Dec 2026). Session BH stood
# on Blood Dungeon with five of its six doors bashed and the badge read 3 steps
# through one of them, so the nearest card was a dead end. Every distance to the
# Amulet now counts only games still standing — the route badge, the Optimal
# Path, and the AMULET PRESSURE too ("It's not on the map so why would it count").
func test_a_road_through_a_bashed_game_is_counted_by_nothing() -> void:
	var here: StringName = GameState.current_game_id
	var amulet: StringName = GameState.goal_game_id()
	# A card clear of the Amulet with doors of its own to shut, other than the one
	# back to where the run stands.
	var slot: StringName = &""
	for c in _ui._choices:
		var gid: StringName = StringName(c.get("slot", &""))
		if bool(c.get("amulet", false)) or _ui._key_cards.has(gid) \
				or RunGraph.neighbors(gid).has(amulet) or _ui.steps_to_amulet(gid) < 1:
			continue
		if RunGraph.neighbors(gid).filter(func(n): return n != here).size() >= 1:
			slot = gid
			break
	if slot == &"":
		pending("no card on this offering has a door to shut")
		return
	assert_eq(GameLoop2.hops_to_amulet(), _ui.steps_to_amulet(here),
		"the pressure and the badge count one distance")
	var shut: Array = []
	for nb in RunGraph.neighbors(slot):
		if nb != here and not GameLoop2.is_bashed(nb):
			GameLoop2.bashed.append(nb)
			shut.append(nb)
	var back: int = _ui.steps_to_amulet(here)
	var after: int = _ui.steps_to_amulet(slot)
	assert_eq(after, back + 1 if back >= 0 else -1,
		"the only way on from the dead end is back the way the run came")
	var note: String = String(_ui.route_note({"slot": slot, "amulet": false})["text"])
	if back >= 0:
		assert_true(note.begins_with("↩ Detour +1"), "and the card says so: %s" % note)
	else:
		assert_true(note.begins_with("⛔ No route"), "and the card says so: %s" % note)
	# The Optimal Path from that card never steps through a game it shut.
	var dag: Dictionary = RunGraph.open_path_dag(slot, amulet)
	for layer in dag.get("layers", []):
		for gid in layer:
			assert_false(shut.has(gid), "%s is bashed and drawn on the road" % gid)
	if after >= 0:
		assert_eq((dag.get("layers", []) as Array).size() - 1, after,
			"the Optimal Path is as long as the badge says")
	# THE PRESSURE COUNTS THE SAME ROAD: where the run stands, and on the card.
	assert_eq(GameLoop2.hops_to_amulet(), back, "the pressure counts the open map")
	assert_eq(GameLoop2.pressure(), RunDifficulty.pressure_for_hops(back))
	var pace: Dictionary = _ui.turn_note({"slot": slot, "amulet": false})
	assert_eq(int(pace["bodies"]), RunDifficulty.pressure_for_hops(after),
		"the card's pace row quotes the dead end's real distance")

# The popup opens UNDER the run's header bar, not behind it. The bar is opaque
# and drawn over every modal the run raises; the popup grew past its nominal
# 700px on a tall route, was centred on the whole viewport, and had its title —
# the name of the game being decided about — sliced off by the bar.
func test_the_popup_opens_clear_of_the_header_bar() -> void:
	_ui._render_choices()
	var modal = _ui.open_choice(0)
	assert_not_null(modal, "the card opens")
	if modal == null:
		return
	await wait_frames(2)
	var panel: Control = null
	for child in modal.get_children():
		if child is PanelContainer:
			panel = child
			break
	assert_not_null(panel, "the popup is on a panel")
	if panel == null:
		return
	var bar: float = ModalScaffold.reserved_top
	assert_gt(bar, 0.0, "the run's header bar is standing on the top of the screen")
	assert_gte(panel.get_global_rect().position.y, bar - 1.0,
		"and the panel starts below it, title and all")
	_ui._choice_modal._close()

func test_the_popups_map_runs_the_full_column_with_the_close_on_it() -> void:
	# The route badge ("★ OPTIMAL — N steps left") and the sentence under it used to
	# head the map, and the title row ran across the whole popup over both. Both
	# went to give the map the column's whole height: the map's frame is the
	# column's only child. The popup's ✕ rode the map's corner until 15 Dec 2026,
	# when it moved onto the popup's own corner, off the map (it sat on the last
	# column's "step N" head).
	_ui._render_choices()
	for i in range(_ui._choices.size()):
		var modal = _ui.open_choice(i)
		var frame: Node = modal._ladder_room.get_parent().get_parent()
		var column: Node = frame.get_parent()
		assert_eq(column.get_child_count(), 1, "choice %d: nothing heads the map" % i)
		var close: Node = modal.find_child("Close", true, false)
		assert_not_null(close, "the popup has its ✕")
		if close != null:
			assert_false(frame.is_ancestor_of(close), "off the map")
			assert_eq(close.get_parent(), modal, "on the popup's corner, not in a title row")
		_ui._choice_modal._close()

# ---------------------------------------------------------------------------
# The per-card map: the optimal path a game WOULD open, before taking it
# ---------------------------------------------------------------------------

func test_every_offered_game_draws_its_route_in_the_popup() -> void:
	# The 🗺 button each card used to wear is gone: the map it opened is drawn
	# INSIDE the popup now, so the road and the button that takes it are one
	# screen rather than two.
	_ui._render_choices()
	for i in range(_ui._choices.size()):
		var modal = _ui.open_choice(i)
		assert_not_null(modal, "choice %d opens" % i)
		assert_eq(StringName(modal._ladder_cfg()["current"]), StringName(_ui._choices[i]["slot"]),
			"and its ladder is routed from that game")
		modal._close()

func test_the_card_map_is_the_optimal_path_from_that_game() -> void:
	var slot: StringName = _ui._choices[0]["slot"]
	var modal = _ui.preview_map(slot)
	assert_not_null(modal, "the button opens a map")
	if modal == null:
		return
	var layers: Array = modal.map_data().get("layers", [])
	assert_gt(layers.size(), 0, "the preview has a route to draw")
	assert_true((layers[0] as Array).has(slot), "it starts at the game you're considering")
	assert_true((layers[layers.size() - 1] as Array).has(GameState.amulet_game_id),
		"and ends at the Amulet")
	assert_eq(modal.shortest_distance(), _ui.steps_to_amulet(slot),
		"its depth is that game's own distance to the Amulet")

# ---------------------------------------------------------------------------
# The opening screen (StartPicker)
# ---------------------------------------------------------------------------
#
# The choice of road is a screen of its own now, raised over this page rather than
# drawn into its left column. The page still ROLLS the run — the reset that
# decides the seed has to happen before the map is drawn from it — so these check
# the seam between the two: the page hands over `_start_options`, the screen
# reports an index back, and `choose_start` is still the one way in.

func test_a_fresh_run_raises_the_start_screen_over_the_page() -> void:
	_ui.start_run()
	assert_eq(_ui._phase, OVERWORLD.Phase.START_SELECT, "the run is waiting on a road")
	assert_not_null(_ui._start_picker, "and the screen that asks for one is up")
	if _ui._start_picker == null:
		return
	assert_false(_ui._header_layer.visible,
		"the header stands down — it has no run to report yet")
	assert_eq(ModalScaffold.reserved_top, 0.0,
		"nothing is centring itself under a bar that is down")
	# The page BEHIND it is left alone. Hiding it broke the board — a BattlefieldView
	# inside a hidden scroll region settles at ~1703px of minimum height and, since a
	# hidden container does not re-sort, brought that layout back with it. The start
	# screen is opaque, so there is nothing to gain by hiding what it covers.
	assert_true(_ui._scroll.visible,
		"and the page under it is left laying itself out normally")

func test_taking_a_road_closes_the_screen_and_gives_the_page_back() -> void:
	_ui.start_run()
	var picker = _ui._start_picker
	assert_not_null(picker)
	if picker == null:
		return
	picker.chosen.emit(0)                 # what pressing Begin does
	assert_null(_ui._start_picker, "the screen is gone")
	assert_true(_ui._header_layer.visible, "and the header is back")
	assert_ne(_ui._phase, OVERWORLD.Phase.START_SELECT, "the run has started")

# Driving `choose_start` directly — which is what every other suite does — has to
# leave the page in the same state as pressing the button, or the tests are
# rehearsing a screen the player never gets.
func test_choosing_a_start_directly_also_tears_the_screen_down() -> void:
	_ui.start_run()
	assert_not_null(_ui._start_picker)
	_ui.choose_start(0)
	assert_null(_ui._start_picker, "the screen came down with it")
	assert_true(_ui._header_layer.visible, "and the header is back")

func test_the_start_screen_selects_a_road_before_it_commits_to_one() -> void:
	_ui.start_run()
	var picker = _ui._start_picker
	if picker == null:
		pending("no start options rolled for this run")
		return
	assert_eq(picker.selected_index(), 0, "one road is preselected, so Begin is never dead")
	assert_true(String(picker._confirm.tooltip_text).contains(
		_ui._start_options[0]["game"].display_name), "and Begin names it on hover")
	if _ui._start_options.size() > 1:
		picker.select(1)
		assert_eq(picker.selected_index(), 1, "clicking the other road selects it")
		assert_true(String(picker._confirm.tooltip_text).contains(
			_ui._start_options[1]["game"].display_name), "and Begin renames itself")
		assert_eq(_ui._phase, OVERWORLD.Phase.START_SELECT,
			"selecting is not choosing — nothing has been committed to")
	else:
		pending("this run rolled a single road, so there is nothing to switch to")

func test_the_start_screen_names_the_amulet_everywhere_it_appears() -> void:
	_ui.start_run()
	var picker = _ui._start_picker
	var amulet: GameData = Data.get_game(GameState.amulet_game_id)
	assert_not_null(amulet)
	if amulet == null or picker == null:
		return
	var text: String = _all_label_text(picker)
	# On the banner the whole screen is built around...
	assert_true(text.contains(amulet.display_name),
		"the screen names the Amulet: %s" % text.substr(0, 200))
	# ...and on the road cards' distance lines, which is the same sentence the
	# offering's cards wear later in the run (_start_distance_text).
	assert_true(text.contains(_ui._start_distance_text(int(_ui._start_options[0]["path_len"]))),
		"and each road says how far it stands from it")
	# ...and on the ladder a road opens.
	var modal = _ui.preview_map(_ui._start_options[0]["game"].id)
	assert_not_null(modal)
	if modal == null:
		return
	assert_eq(modal.node_name(GameState.amulet_game_id), amulet.display_name,
		"the destination is named, not drawn as a blank")

# The heading COUNTS the roads rather than asserting a number. It said "three
# genres" for as long as RunGraph.NUM_START_OPTIONS has been 2.
func test_the_start_screen_counts_the_roads_it_is_offering() -> void:
	_ui.start_run()
	if _ui._start_picker == null:
		pending("no start options rolled for this run")
		return
	# The heading is one line now ("Choose an Entrance"), so the count is the
	# CARDS: one per road on the table, whatever the number is.
	var text: String = _all_label_text(_ui._start_picker)
	assert_true(text.contains("Choose an Entrance"), "the heading: %s" % text.substr(0, 240))
	assert_eq(_ui._start_picker._cards.size(), _ui._start_options.size(),
		"one card per road offered")

# Anything a road opens has to come up ABOVE the screen that opened it — both used
# to mount below it and open perfectly out of sight.
func test_what_a_road_opens_lands_above_the_start_screen() -> void:
	_ui.start_run()
	if _ui._start_picker == null:
		pending("no start options rolled for this run")
		return
	var ladder = _ui.preview_map(_ui._start_options[0]["game"].id)
	assert_not_null(ladder)
	if ladder != null:
		assert_gt(ladder._layer.layer, StartPicker.LAYER,
			"the optimal path opens over the screen, not under it")
	var card = _ui.open_start_choice(0)
	assert_not_null(card)
	if card != null:
		assert_gt(card._layer.layer, StartPicker.LAYER,
			"and so does the road's own card")
		card._close()

# Every Label and Button caption under `root`, joined. The start screen is a
# nested layout and which child a given line is is layout, not behaviour.
func _all_label_text(root: Node) -> String:
	var out: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label:
			out.append((n as Label).text)
		elif n is Button:
			out.append((n as Button).text)
		for c in n.get_children():
			stack.append(c)
	return " | ".join(out)

# ---------------------------------------------------------------------------
# The board gets to finish
#
# The resolve animation is the only place the run's consequences are SHOWN, so
# the screen it plays on has to still be there when it plays.
# ---------------------------------------------------------------------------

# --- the swing count lives with the damage, not over the art -----------------
#
# "x2" printed across the middle of a body hid the enemy it belonged to, and it
# was answering the same question as the ⚔ badge anyway: how hard does this thing
# hit me next game. The two are one badge in the corner now.

func test_the_sword_badge_carries_the_swing_count() -> void:
	var e := GoalEnemyData.new()
	e.damage = 3
	# The badge is built from a board ENTRY rather than the enemy, because what it
	# hits for is the enemy's damage plus whatever statuses are riding the body.
	var entry := {"enemy": e, "statuses": {}}
	assert_eq(_ui._board._damage_badge_text(entry, 1), "⚔3",
		"one swing is the ordinary case and says nothing extra")
	assert_eq(_ui._board._damage_badge_text(entry, 0), "⚔3",
		"a body still walking in shows what it will hit for")
	assert_eq(_ui._board._damage_badge_text(entry, 2), "⚔3×2",
		"two swings are counted on the damage itself")
	assert_eq(_ui._board._damage_badge_text(entry, 3), "⚔3×3")
	# No space, and "×" not "x": on the 46px cells of a 7x7 board every character
	# of this badge is width the ♥ beside it doesn't get (see _add_enemy_badges).
	assert_false(_ui._board._damage_badge_text(entry, 3).contains(" "),
		"the multi-swing badge spends no width on a space")

# Recursive: the ♥ / ⚔ pair lives inside a row now (see the overlap test below),
# so a one-level walk would report a body wearing no badges at all.
func _badge_texts(instance: int) -> Array:
	var badges: Control = _ui._board._badges_for_instance(instance)
	return [] if badges == null else _labels_under(badges)

# --- the health badge is not buried by the damage badge --------------------
#
# Anchored to opposite bottom corners, each badge grew from its corner inwards —
# so the moment an enemy got a second swing, "⚔3×2" grew left and printed itself
# over the ♥ in the other corner. It bit exactly when it mattered: multi-swing
# means the Amulet is close, which means the board is at its widest and the cells
# at their smallest. One row can't overlap itself.
func test_the_two_stat_badges_share_one_row_so_they_cannot_overlap() -> void:
	_pick_enemies(0)
	_ui.report(false)
	var inst: int = int(GameLoop2.stack[0]["instance"])
	var badges: Control = _ui._board._badges_for_instance(inst)
	assert_not_null(badges, "the body has a badge holder")
	var hp: BadgeText = null
	var dmg: BadgeText = null
	for row in badges.get_children():
		if not (row is HBoxContainer):
			continue
		for c in row.get_children():
			if c is BadgeText and String((c as BadgeText).text).begins_with("♥"):
				hp = c
			elif c is BadgeText and String((c as BadgeText).text).begins_with("⚔"):
				dmg = c
	assert_not_null(hp, "the health badge is in a row")
	assert_not_null(dmg, "and so is the damage badge")
	if hp == null or dmg == null:
		return
	assert_eq(hp.get_parent(), dmg.get_parent(),
		"the SAME row — which is what makes overlapping impossible")
	assert_lt(hp.get_index(), dmg.get_index(),
		"health first, so it keeps the left edge it always had")

func test_nothing_prints_the_swing_count_over_the_body() -> void:
	_pick_solo(0)
	# FOLLOWED BY INSTANCE: this is about one body's badges, and the report below
	# can stand a second body up (the road's end-of-game spawns, §19.5) — the count
	# used to be asserted as exactly 1, which was only usually true.
	var inst: int = int(GameLoop2.stack[0]["instance"])
	_quiet_report()                         # miss, so the enemy stands on the board
	var body: Dictionary = GameLoop2.entry_for(inst)
	assert_false(body.is_empty(), "the body is still standing")
	if body.is_empty():
		return
	var texts: Array = _badge_texts(inst)
	assert_gt(texts.size(), 0, "the body wears badges")
	for t in texts:
		assert_false(String(t).begins_with("×"),
			"no swing count sitting on top of the art: %s" % t)
		if String(t).begins_with("⚔"):
			assert_eq(String(t), _ui._board._damage_badge_text(
				body, GameLoop2.attacks_in_turns(body)),
				"the ⚔ badge is where the count went")

func test_the_board_says_how_long_its_playback_runs() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	assert_eq(_ui._board.animate_resolve(before, {"attacks": []}), 0.0,
		"nothing to show, nothing to wait for")
	assert_gt(before.size(), 0, "the picked game put an enemy on the board")
	var inst: int = int(before.keys()[0])
	var secs: float = _ui._board.animate_resolve(before,
		{"attacks": [{"instance": inst, "damage": 3}]})
	# A STRIKE PLUS ITS TAIL. The number the host waits on is not the beat the
	# strike is scheduled over — a damage number's tween is sequential (rise, then
	# fade) and outlives that beat, and on the blow that ends a run there is no
	# slide afterwards to cover the difference — plus the breath the finished board
	# is held on, so the end screen does not cut on the same frame as the last
	# pixel of motion. See BattlefieldView.FX_NUMBER_TAIL / FX_END_BREATH.
	assert_almost_eq(secs, _ui._board.FX_ATTACK_TIME + _ui._board.FX_NUMBER_TAIL
		+ _ui._board.FX_END_BREATH, 0.001,
		"a strike, what its damage number outlives it by, and the breath after")

# THE BOARD PLAYS, THEN THE HAUL, and the offering waits behind both.
#
# The resolve is the one moment the board gets — the front line striking, the field
# closing a column — so nothing is dropped over it. What used to flash in that
# window was the OFFERING: the page went back to its between-games look the instant
# the report landed, dealing a fresh table of games in front of a player who had not
# been shown what the last one paid, and then the haul dropped on top of that. The
# cards are still BUILT at the report (a Scramble or a Dash taken off the haul needs
# a table to act on) and are only PUT ON THE PAGE once the haul is walked off, so
# the window the playback fills is the board and the checklist of the game just
# handed in — which is what the animation is about.
func test_the_board_plays_then_the_haul_and_the_offering_waits_for_both() -> void:
	# Play a game and MISS first, which is what puts a body on the board: the
	# chosen enemy lives in GameLoop2.arrival() while a game is being played and
	# only joins the stack when the goal is missed. On the very first game the
	# stack is still empty, so its resolve has nobody to strike and nobody to
	# slide — and _hold_for_resolve ends a zero-length playback synchronously,
	# which left _resolving false and failed this test on roughly one run in four.
	# The SECOND game is the one with a board to play back, which is what this
	# test is actually about.
	#
	# AND THE BACK COLUMN IS PACKED, because a report is no turn (§7.4): what it
	# plays back is what MOVED, and on a quiet board nothing does — _hold_for_resolve
	# ends synchronously and the haul drops straight away. That is correct
	# behaviour and it is not what this test is about. With every lane full at the
	# back, the body the end of the game stands up has to shove one forward, and
	# that slide is the playback.
	_pick_solo(0)
	_quiet_report()
	await _playback_done()                    # let the first playback finish
	Page.leave_post_game(_ui)                        # …and walk off its haul, as a player does
	Page.dismiss_event(_ui)
	assert_eq(GameLoop2.stack_size(), 1, "the miss left an enemy standing on the board")
	assert_false(_ui._resolving, "and its own playback is done before the real test")

	_pick_solo(0)
	_pack_the_back_column()
	GameLoop2.defeated_this_game = 0          # nothing down: the end stands one up
	_ui.report(false)
	assert_null(_ui._post_screen,
		"nothing is dropped over the playback — the haul waits for the board")
	assert_eq(_ui._phase, OVERWORLD.Phase.SELECT, "the next decision is already built")
	assert_gt(_ui._choices.size(), 0, "with cards a Dash or a Scramble could act on")
	assert_false(_ui._select_box.visible,
		"but it is not on the page yet — the haul has not been walked off")
	assert_true(_ui._resolving, "and the board is playing the resolve back")
	await _playback_done()
	assert_false(_ui._resolving, "which finishes on its own, with nothing to press")
	assert_not_null(_ui._post_screen, "and THEN the haul lands")
	assert_false(_ui._select_box.visible, "with the offering still behind it")
	Page.leave_post_game(_ui)
	assert_true(_ui._select_box.visible, "walking off the haul is what deals the table")

func test_the_end_of_run_screen_is_what_the_playback_still_holds_back() -> void:
	_pick_enemies(0)
	_ui._resolving = true                    # as it is between a report and its playback
	GameLoop2._finish_run(false)
	assert_null(_end_screen(), "the verdict doesn't land on top of the animation")
	_ui._end_resolve()                       # the board finishes its playback
	assert_not_null(_end_screen(), "and lands the moment it is done")

# ---------------------------------------------------------------------------
# The end of a run
# ---------------------------------------------------------------------------

# A death outside a report stops at the death card first (DeathCard.gd), and the
# verdict is what its Continue raises — so asking for the end screen presses it,
# the way a player would. test_the_death_card_* cover the card itself.
func _end_screen():
	if _ui._death_card != null and is_instance_valid(_ui._death_card):
		_ui._death_card.press_continue()
	for c in _ui.get_children():
		if c is CanvasLayer:
			for g in c.get_children():
				if g is RunOverScreen and not g.is_queued_for_deletion():
					return g
	return null

func test_a_lost_run_ends_on_a_verdict_screen() -> void:
	_pick_enemies(0)
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.hp = 1
	_board_into_reach()
	_ui.log_attempt()                        # the turn it bought takes the last Health
	_ui._end_resolve()                       # the screen waits for the blow to land
	assert_true(GameLoop2.run_over, "the run ended")
	var screen = _end_screen()
	assert_not_null(screen, "a finished run ends on a screen, not just a banner line")
	if screen == null:
		return
	assert_eq(screen.verdict(), "lost")
	assert_true(screen.headline().contains("ENDS HERE"), "it says so: %s" % screen.headline())
	assert_eq(int(screen.stats()["played"]), GameState.games_played,
		"and reads the run back: games played")
	assert_gt(screen.route_ids().size(), 0, "with the road actually walked")

# "The road you walked" drew from `visited_games`, which is a set — so a run that
# went back to a game three times showed it once, and the picture the screen calls
# the road walked was the road walked with the doubling-back edited out. Going
# back is a decision the player made and paid a Dash for; it stays in.
func test_the_verdict_screen_keeps_the_replays_on_the_road() -> void:
	var start: StringName = GameState.current_game_id
	var away: StringName = _neighbour_of_here()
	if away == &"" or away == start:
		pending("the run did not reach this case (away == &'' or away == start)")
		return
	GameState.set_current_game(away)
	GameState.set_current_game(start)
	GameLoop2._finish_run(false)
	var screen = _end_screen()
	assert_not_null(screen)
	if screen == null:
		return
	var route: Array = screen.route_ids()
	assert_eq(route.size(), 3, "three stops, not two: %s" % [route])
	assert_eq(StringName(route[0]), start)
	assert_eq(StringName(route[2]), start, "and the run really did come back")
	assert_string_contains(screen._route_summary(), "replay",
		"the heading says so, or twelve stops over nine games reads as a bug")

func test_a_won_run_ends_on_the_amulet_screen() -> void:
	GameLoop2._finish_run(true)
	var screen = _end_screen()
	assert_not_null(screen)
	if screen == null:
		return
	assert_eq(screen.verdict(), "won")
	assert_true(screen.headline().contains("AMULET"), "it names the prize: %s" % screen.headline())
	assert_eq(int(screen.stats()["steps_left"]), 0, "you were standing on it")

func test_the_verdict_waits_for_the_killing_blow_to_finish_playing() -> void:
	_pick_enemies(0)
	_ui._resolving = true                    # as it is between a report and its playback
	GameLoop2._finish_run(false)
	assert_null(_end_screen(), "the verdict doesn't land on top of the animation")
	assert_true(_ui._run_over_pending, "it's owed, though")
	_ui._end_resolve()                       # the board finishes
	assert_not_null(_end_screen(), "and lands the moment the board is done")

func test_only_one_verdict_screen_per_run() -> void:
	GameLoop2._finish_run(false)
	var first = _end_screen()
	_ui._queue_run_over(false)
	assert_eq(_end_screen(), first, "a second end signal doesn't stack a second screen")

func test_a_new_run_clears_the_last_ones_verdict() -> void:
	GameLoop2._finish_run(false)
	assert_not_null(_end_screen())
	_ui.start_run()
	assert_null(_end_screen(), "a fresh run starts on a clean page")
	assert_false(_ui._resolving, "and with nothing held over from the last one")

# The advance has to be MEASURABLE the instant the board repaints, or it never
# animates: the resolve compares where everyone stood with where they now stand,
# so the board has to be drawing the enemy at its new square by the time the
# playback asks where it is.
func test_an_enemy_that_walks_onto_the_grid_reads_as_having_moved() -> void:
	_pick_enemies(0)
	# DISARMED, because this test is about the SCREEN. Since §7.6 an ability can
	# spend a body's whole turn on something other than stepping — a Defensive
	# Stance, a Ritual, a spawner — and a body that legitimately stood still would
	# read here as the board failing to redraw it.
	_disarm_board()
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(GameLoop2.arrival()["instance"])
	assert_true(before.has(inst), "picking the game stood its enemy on the board")
	# A LOST RUN moves it: reporting the game hands the board nothing out here
	# (§7.4), so the tick is what there is to watch.
	_ui.log_attempt()
	_ui._end_resolve()
	var after: Dictionary = _ui._board.capture_positions()
	assert_true(after.has(inst), "and it is still on the grid, a column closer")
	var moved: float = (after[inst] as Rect2).position.distance_to((before[inst] as Rect2).position)
	assert_gt(moved, 2.0,
		"the advance is measurable straight away — a stale off-field token would say it never moved")

# ---------------------------------------------------------------------------
# Winning: clearing the Amulet game ends the run, in your favour
# ---------------------------------------------------------------------------

# Put the Amulet on the board next door and return the card offering it. The
# Amulet is always included in the offering when it's reachable, so this is the
# ordinary end of a run, reached early.
func _offer_the_amulet_next_door() -> int:
	var nb: StringName = RunGraph.neighbors(GameState.current_game_id)[0]
	GameState.amulet_game_id = nb
	_ui._build_choices()
	for i in range(_ui._choices.size()):
		if _ui._choices[i]["slot"] == nb:
			return i
	return -1

func test_beating_the_amulet_game_wins_the_run() -> void:
	var idx: int = _offer_the_amulet_next_door()
	assert_gt(idx, -1, "the Amulet is offered once it's reachable")
	assert_true(bool(_ui._choices[idx]["amulet"]), "and the card knows what it is")
	_pick_enemies(idx)
	Page.report_beat(_ui)                          # the goal is met — that's the run
	assert_true(GameLoop2.run_over, "clearing the Amulet game ends the run")
	assert_true(GameLoop2.won, "as a win")
	_ui._end_resolve()                        # the board finishes its playback
	var screen = _end_screen()
	assert_not_null(screen, "and it lands on a win screen")
	if screen == null:
		return
	assert_eq(screen.verdict(), "won")
	assert_true(screen.headline().contains("YOU WIN"), "which says so: %s" % screen.headline())
	assert_eq(int(screen.stats()["steps_left"]), 0, "nothing left between you and it")
	assert_eq(StringName(screen.route_ids()[screen.route_ids().size() - 1]),
		GameState.amulet_game_id, "the road ends on the Amulet game")

func test_the_win_is_banked_on_the_amulet_game() -> void:
	var idx: int = _offer_the_amulet_next_door()
	var amulet: StringName = GameState.amulet_game_id
	var wins_before: int = GameStats.amulet_wins(amulet)
	_pick_enemies(idx)
	Page.report_beat(_ui)
	assert_eq(GameStats.amulet_wins(amulet), wins_before + 1,
		"the game you won on carries the crown afterwards")

# This asserted the opposite — that missing the goal on the Amulet game left the
# run going. REACHING the Amulet game and playing it IS the run: the whole thing
# is a search for one game, so arriving and finishing it is the answer, and the
# goal-enemy's condition is a bonus on top rather than the lock on the door. A
# player who walked the entire road and beat the Amulet game, but hadn't happened
# to satisfy "destroy an enemy spawner" on the way through, used to watch the run
# carry on as though nothing had happened.
func test_finishing_the_amulet_game_wins_even_without_the_goal() -> void:
	var idx: int = _offer_the_amulet_next_door()
	_pick_enemies(idx)
	_ui.report(false)                         # played it; the goal box unticked
	assert_true(GameLoop2.run_over, "the Amulet game is the run, goal or no goal")
	assert_true(GameLoop2.won, "and it ends as a win")
	_ui._end_resolve()
	var screen = _end_screen()
	assert_not_null(screen, "the win screen lands")
	if screen != null:
		assert_eq(screen.verdict(), "won")

func test_the_win_is_banked_even_when_the_amulet_goal_was_missed() -> void:
	var idx: int = _offer_the_amulet_next_door()
	var amulet: StringName = GameState.amulet_game_id
	var wins_before: int = GameStats.amulet_wins(amulet)
	_pick_enemies(idx)
	_ui.report(false)
	assert_eq(GameStats.amulet_wins(amulet), wins_before + 1,
		"the game you won the run on carries the crown either way")

# The goal row still says what it is: a bonus, not the win condition. Worth
# pinning because the row is the one place a player would otherwise read the
# tick as the thing that ends the run.
func test_the_amulet_report_says_the_goal_is_a_bonus() -> void:
	var idx: int = _offer_the_amulet_next_door()
	_pick_enemies(idx)
	var said: String = Page.text_of(_ui._verify_box)
	assert_true(said.contains("bonus"),
		"the Amulet's goal row is marked a bonus: %s" % said)
	assert_true(said.contains("Completing this game wins the run"),
		"and the panel says what actually wins")

# ---------------------------------------------------------------------------
# The map: the ladder (the in-run star chart is off — Overworld2.RUN_ATLAS)
# ---------------------------------------------------------------------------

func _chart() -> MapView:
	for c in _ui.get_children():
		if c is MapView and not c.is_queued_for_deletion():
			return c
	return null

# THE RUN OPENS NO STAR CHART (Overworld2.RUN_ATLAS, the owner, 18 Nov 2026):
# the header's Map is the ladder alone, and the window does not offer to raise
# the chart. The tests of the chart-under-the-ladder are in git history from
# before that switch, for whenever it comes back.
func test_the_map_is_the_ladder_without_the_star_chart() -> void:
	assert_false(OVERWORLD.RUN_ATLAS, "the in-run star chart is switched off")
	var modal = _ui.open_map()
	assert_not_null(modal, "the Map button opens something")
	assert_null(_chart(), "and it is not the star chart")
	if modal == null:
		return
	assert_null(modal._atlas, "the ladder has no chart under it")
	assert_null(_star_chart_button(modal), "nor offers to raise one")
	var slot: StringName = _ui._choices[0]["slot"] if not _ui._choices.is_empty() else &""
	if slot != &"":
		var card = _ui.preview_map(slot)
		assert_null(_chart(), "a card's map raises no chart either")
		assert_null(_star_chart_button(card), "nor offers one")

func test_the_ladder_window_can_be_moved_but_not_lost() -> void:
	var modal = _ui.open_map()
	var before: Vector2 = modal.panel_position()
	modal._move_panel(before + Vector2(140, 70))
	assert_ne(modal.panel_position(), before, "it drags")
	modal._move_panel(Vector2(-9000, -9000))
	assert_gte(modal.panel_position().y, ModalScaffold.reserved_top,
		"and can't be dragged under the header bar that is drawn over it…")
	assert_gt(modal.panel_position().x + modal._panel.size.x, 0.0, "…or off the side")

func test_the_start_pickers_map_is_the_ladder_alone() -> void:
	# The picker's map raises NO star chart. It used to withhold the destination as
	# well, which is over — the ladder names it (below) — but the sky stays down:
	# the question on that panel is "which of these three roads", the ladder is the
	# answer to it, and 852 stars with nothing on them to orient by (the run has no
	# position yet) is not.
	_ui.start_run()
	var modal = _ui.preview_map(_ui._start_options[0]["game"].id)
	assert_null(_chart(), "no star chart from the start picker")
	var amulet: GameData = Data.get_game(GameState.amulet_game_id)
	assert_eq(modal.node_name(GameState.amulet_game_id), amulet.display_name,
		"but the ladder still names the destination")
	assert_null(_star_chart_button(modal),
		"and, with the in-run chart switched off, does not offer one")

# The map window's "✦ Star chart" button, wherever its tools row put it.
func _star_chart_button(node: Node) -> Button:
	for child in node.get_children():
		if child is Button and (child as Button).text.contains("Star chart"):
			return child
		var found: Button = _star_chart_button(child)
		if found != null:
			return found
	return null

# ---------------------------------------------------------------------------
# Amulet pressure on the offering: what a card costs in PACE (§7.4)
# ---------------------------------------------------------------------------
#
# The route badge says how much ground a card gives or takes. These say what that
# ground costs, because a player who can't see the pace change before clicking
# can't make the trade the mechanic exists to offer.

# A game at exactly `hops` from the Amulet, or &"" if the graph has none.
func _a_game_at_hops(hops: int) -> StringName:
	for gid in _ui._amulet_dist.keys():
		if int(_ui._amulet_dist[gid]) == hops:
			return gid
	return &""

func test_a_card_names_the_pace_it_would_put_you_on() -> void:
	for hops in [6, 4, 1]:
		var gid: StringName = _a_game_at_hops(hops)
		if gid == &"":
			continue
		var note: Dictionary = _ui.turn_note({"slot": gid, "amulet": false})
		assert_eq(int(note["bodies"]), RunDifficulty.pressure_for_hops(hops),
			"a card %d hops out reads the same rung the loop resolves on" % hops)
		# The bodies are what the card says out loud (§7.4) — but ONLY when there
		# are some. A rung that charges nothing draws no row at all: the pace line
		# is a warning, and a warning about nothing is a wasted line.
		if int(note["bodies"]) <= 0:
			assert_eq(String(note["text"]), "",
				"a card that stands nobody up says nothing: %s" % note["text"])
			continue
		var said: String = RunDifficulty.bodies_text(int(note["bodies"]))
		assert_true(String(note["text"]).contains(said),
			"and says the price out loud: %s" % note["text"])

func test_stepping_toward_the_amulet_warns_that_the_pressure_rises() -> void:
	# Stand in the far band and look at a card deep in the near one: the card has
	# to say the board fills faster BEFORE it's clicked.
	var here: StringName = _a_game_at_hops(6)
	var there: StringName = _a_game_at_hops(1)
	if here == &"" or there == &"":
		pending("the run did not reach this case (here == &'' or there == &'')")
		return
	GameState.set_current_game(here)
	var note: Dictionary = _ui.turn_note({"slot": there, "amulet": false})
	assert_eq(int(note["bodies"]), 2, "one hop from the Amulet is the doorstep")
	assert_true(String(note["text"]).contains("rises"),
		"the card warns before the click: %s" % note["text"])
	assert_eq(note["color"], RunDifficulty.band_color(RunDifficulty.SPAWN_NEAR),
		"in the band's own colour, same as the board's strip")

func test_backing_off_reads_as_the_relief_it_is() -> void:
	# Backing off from the doorstep to the middle band: still a price, and a
	# smaller one, so the card is allowed to say the pressure eases.
	var here: StringName = _a_game_at_hops(1)
	var there: StringName = _a_game_at_hops(3)
	if here == &"" or there == &"":
		pending("the run did not reach this case (here == &'' or there == &'')")
		return
	GameState.set_current_game(here)
	var note: Dictionary = _ui.turn_note({"slot": there, "amulet": false})
	assert_eq(int(note["bodies"]), RunDifficulty.SPAWN_MID)
	assert_true(String(note["text"]).contains("eases"),
		"walking away buys pace, and the card says so: %s" % note["text"])

func test_backing_off_all_the_way_to_nothing_says_nothing() -> void:
	# The other half of the same rule: relief down to ZERO is not a warning, so
	# the row goes rather than reading "eases — no enemies". A card that carries
	# no pace line is a card whose road stands nobody up, every time.
	var here: StringName = _a_game_at_hops(1)
	var there: StringName = _a_game_at_hops(6)
	if here == &"" or there == &"":
		pending("the run did not reach this case (here == &'' or there == &'')")
		return
	GameState.set_current_game(here)
	var note: Dictionary = _ui.turn_note({"slot": there, "amulet": false})
	assert_eq(int(note["bodies"]), 0, "the far band charges nothing")
	assert_eq(String(note["text"]), "", "so there is nothing to warn about")

func test_a_card_that_changes_nothing_says_so_quietly() -> void:
	# Same band either way AND that band charges something — the only case where
	# "Still" is worth a line. Read from the doorstep, where the price is real.
	var here: StringName = _a_game_at_hops(1)
	var there: StringName = _a_game_at_hops(0)
	if here == &"" or there == &"":
		pending("the run did not reach this case (here == &'' or there == &'')")
		return
	GameState.set_current_game(here)
	var note: Dictionary = _ui.turn_note({"slot": there, "amulet": false})
	assert_gt(int(note["bodies"]), 0, "the doorstep charges bodies")
	assert_true(String(note["text"]).contains("Still"),
		"same band either way: %s" % note["text"])
	assert_eq(note["color"], UITheme.TEXT_DIM, "and it doesn't shout about it")

func test_a_card_in_the_quiet_band_carries_no_pace_row_at_all() -> void:
	# Two games out in the wilds: nothing speeds up, nothing slows down, and the
	# card spends no line saying so.
	var here: StringName = _a_game_at_hops(6)
	var there: StringName = _a_game_at_hops(5)
	if here == &"" or there == &"":
		pending("the run did not reach this case (here == &'' or there == &'')")
		return
	GameState.set_current_game(here)
	var note: Dictionary = _ui.turn_note({"slot": there, "amulet": false})
	assert_eq(int(note["bodies"]), 0)
	assert_eq(String(note["text"]), "", "no price, no row: %s" % note["text"])

func test_the_amulet_card_makes_no_threat_about_afterwards() -> void:
	# Taking the Amulet ends the run on the spot; a "2 enemies per game" warning there
	# would be describing a game that never happens.
	var note: Dictionary = _ui.turn_note({
		"slot": GameState.amulet_game_id, "amulet": true})
	assert_eq(String(note["text"]), "", "the winning card carries no pace warning")

func test_the_popup_states_the_pace_the_game_puts_you_on() -> void:
	# BOTH BRANCHES ASSERT. A card with a price states it; a card with none — the
	# Amulet's, and any card whose road stands nobody up — carries
	# no pace row at all. This used to `continue` past the silent ones, which meant
	# a run standing out in the quiet band asserted nothing whatsoever and reported
	# green for it.
	_ui._render_choices()
	assert_gt(_ui._choices.size(), 0, "there are cards on the table to read")
	for i in range(_ui._choices.size()):
		var note: Dictionary = _ui.turn_note(_ui._choices[i])
		var said: String = String(note["text"])
		var text: String = Page.text_of(_ui.open_choice(i))
		if said == "":
			assert_false(text.contains("per game"),
				"choice %d costs nothing, so it carries no pace row: %s" % [i, text])
		else:
			assert_true(text.contains(said),
				"choice %d states the pace it puts you on: %s" % [i, text])
		_ui._choice_modal._close()

# ---------------------------------------------------------------------------
# The difficulty step widens the battlefield (§7.3)
# ---------------------------------------------------------------------------

func test_crossing_a_tier_grows_the_board_and_says_so() -> void:
	# Park the run one SPAWN EVENT short of a tier step, then play a game that
	# lands bodies: the board is a column and a row wider, and the run log carries
	# the news (the new cells light up on the board itself).
	#
	# The step now happens at the ARRIVAL rather than at the report (§19.6) — the
	# counter is spawn events, and committing a game that lands bodies is one — so
	# the growth is already done by the time the report runs. This walks both
	# halves anyway, because what the test is about is that it happened and was
	# said, not which beat it happened on.
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	_ui._build_choices()
	var cols_before: int = GameLoop2.grid_cols()
	var rows_before: int = GameLoop2.grid_rows()
	var log_before: int = GameLog.messages.size()
	_pick_enemies(0)
	_ui.report(false)
	assert_eq(GameLoop2.grid_cols(), cols_before + 1, "the step widened the board")
	assert_eq(GameLoop2.grid_rows(), rows_before + 1, "in both dimensions")
	var said: bool = false
	for i in range(log_before, GameLog.messages.size()):
		if String(GameLog.messages[i].get("text", "")).contains("battlefield grows"):
			said = true
	assert_true(said, "and the run log says the battlefield grew")

func test_an_ordinary_game_leaves_the_board_alone() -> void:
	GameState.games_played = 0
	_ui._build_choices()
	var cols_before: int = GameLoop2.grid_cols()
	_pick_enemies(0)
	_quiet_report()
	assert_eq(GameLoop2.grid_cols(), cols_before,
		"a game that crosses no gate changes nothing about the board")

func test_the_playback_runs_one_beat_per_turn() -> void:
	# Three turns of enemy action have to be SHOWN as three, not collapsed into a
	# single slide — watching the same beat land three times is how the amulet
	# ladder is felt rather than merely read (§7.4).
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	assert_gt(before.size(), 0, "the picked game put an enemy on the board")
	var inst: int = int(before.keys()[0])
	# Every frame holds the enemy on the square it is actually standing on, so the
	# playback is three STRIKES and no movement — this test is about the beats, and
	# a fabricated walk would add slide time to the number being compared.
	var entry: Dictionary = GameLoop2.entry_for(inst)
	var at := Vector2i(int(entry.get("col", 1)), int(entry.get("row", 0)))
	var one: float = _ui._board.animate_resolve(before, {
		"turns": 1, "turn_frames": [{inst: at}],
		"attacks": [{"instance": inst, "turn": 0, "damage": 3}]})
	var three: float = _ui._board.animate_resolve(before, {
		"turns": 3,
		"turn_frames": [{inst: at}, {inst: at}, {inst: at}],
		"attacks": [
			{"instance": inst, "turn": 0, "damage": 3},
			{"instance": inst, "turn": 1, "damage": 3},
			{"instance": inst, "turn": 2, "damage": 3}]})
	# ONE BEAT PER TURN, which is a statement about the DIFFERENCE and not about the
	# ratio: the tail (a damage number outliving its beat, plus the breath the board
	# is held on at the end) is paid once for the whole playback, not once per turn,
	# so three turns cost two extra strikes rather than three times everything.
	assert_almost_eq(three - one, _ui._board.FX_ATTACK_TIME * 2.0, 0.001,
		"the host holds the screen for every turn, not just the first")

# --- the Health comes down WITH the blows -----------------------------------
#
# The run's Health moves the instant a game is reported: by the time the first
# strike is drawn, every one of them has already landed. A Health line wired
# straight to GameState therefore shows the whole bill before the animation has
# shown a single hit. During a playback the board drives the number itself.

func test_health_starts_the_playback_where_it_was_before_the_blows() -> void:
	_pick_solo(0)
	_quiet_report()                        # miss, so the enemy stands on the board
	assert_eq(GameLoop2.stack_size(), 1)
	var entry: Dictionary = GameLoop2.stack[0]
	var inst: int = int(entry["instance"])
	var row: int = int(entry.get("row", 0))
	var col: int = int(entry.get("col", 1))
	var walk_from: int = 1 if col != 1 else 2
	var before: Dictionary = _ui._board.capture_positions()
	GameState.shields = 0
	var hp_before: int = GameState.hp
	GameState.change_hp(-5)                  # as beat_game already would have
	# Turn one is a WALK and turn two is the swing, so nothing has landed at the
	# moment the playback starts.
	_ui._board.animate_resolve(before, {
		"turns": 2,
		"turn_frames": [{inst: Vector2i(walk_from, row)}, {inst: Vector2i(col, row)}],
		"attacks": [{"instance": inst, "turn": 1, "damage": 5}]}, hp_before)
	assert_eq(_ui._board.shown_hp(), hp_before,
		"the board opens on the Health the player had before the resolve")
	assert_true(_ui._board._hero_hp.text.contains("%d/" % hp_before),
		"and says so: %s" % _ui._board._hero_hp.text)
	assert_ne(GameState.hp, hp_before, "the run itself already paid the bill")

func test_each_strike_takes_its_own_bite_out_of_the_shown_health() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	GameState.shields = 0
	var hp_before: int = GameState.hp
	var secs: float = _ui._board.animate_resolve(before, {
		"turns": 2,
		"turn_frames": [{inst: Vector2i(1, 0)}, {inst: Vector2i(1, 0)}],
		"attacks": [
			{"instance": inst, "turn": 0, "damage": 2},
			{"instance": inst, "turn": 1, "damage": 2}]}, hp_before)
	# The first turn's strike is thrown immediately and its cost lands with the
	# number (FX_IMPACT_TIME); the second waits for its turn.
	assert_eq(_ui._board.shown_hp(), hp_before, "nothing is charged before the number lands")
	await wait_seconds(BattlefieldView.FX_IMPACT_TIME + 0.05)
	assert_eq(_ui._board.shown_hp(), hp_before - 2,
		"one blow landed, one blow's worth of Health gone")
	assert_true(_ui._board._hero_hp.text.contains("%d/%d" % [hp_before - 2, GameState.max_hp]),
		"and the hero's line came down with it: %s" % _ui._board._hero_hp.text)
	await wait_seconds(secs + 0.2)
	assert_eq(_ui._board.shown_hp(), GameState.hp,
		"and when the playback ends the line is the run's own Health again")

func test_a_blow_a_shield_swallowed_moves_no_health() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	var hp_before: int = GameState.hp
	_ui._board.animate_resolve(before, {"attacks": [
		{"instance": inst, "turn": 0, "damage": 3, "blocked": 3}]}, hp_before)
	assert_eq(_ui._board.shown_hp(), hp_before,
		"the shield took it, so the Health line doesn't flinch")

# --- and the shields break WITH them ---------------------------------------
#
# Same disease as the Health line had: the run has already spent the shield by the
# time the first strike is drawn, so a row wired straight to GameState is empty
# before the blow that emptied it lands. The one thing a shield exists to do was
# the one thing never shown happening.

func test_the_shield_row_opens_on_the_armour_that_was_standing() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	GameState.shields = 2
	_ui._refresh()
	var held := Vector2i(GameState.shields, GameState.bonus_shields)
	GameState.shields = 0                    # as the resolve already would have
	_ui._board.animate_resolve(before, {"attacks": [
		{"instance": inst, "turn": 0, "damage": 3, "blocked": 3}]}, GameState.hp, held)
	assert_eq(_ui._board.standing_shields().size(), 2,
		"both stand until the blow's number reaches the hero")
	# One blocked blow lands at the impact beat, so one of the two is gone.
	await wait_seconds(BattlefieldView.FX_IMPACT_TIME + 0.05)
	assert_eq(_ui._board.standing_shields().size(), 1,
		"the playback opens on the two that were standing and breaks one on the blow")

func test_an_unblocked_blow_breaks_no_shield() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	GameState.shields = 2
	_ui._refresh()
	var held := Vector2i(GameState.shields, GameState.bonus_shields)
	_ui._board.animate_resolve(before, {"attacks": [
		{"instance": inst, "turn": 0, "damage": 3}]}, GameState.hp, held)
	assert_eq(_ui._board.standing_shields().size(), 2,
		"a blow nothing stopped costs no armour")

func test_the_temporary_shields_break_before_the_ones_that_stay() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	GameState.shields = 1
	GameState.bonus_shields = 1
	_ui._refresh()
	var held := Vector2i(GameState.shields, GameState.bonus_shields)
	_ui._board.animate_resolve(before, {"attacks": [
		{"instance": inst, "turn": 0, "damage": 2, "blocked": 2}]}, GameState.hp, held)
	await wait_seconds(BattlefieldView.FX_IMPACT_TIME + 0.05)
	var left: Array = _ui._board.standing_shields()
	assert_eq(left.size(), 1, "one of the two is gone")
	if left.is_empty():
		return
	assert_eq(_timers_on(left[0]), 0,
		"and it is the TEMPORARY one that broke — what is left wears no clock")

func test_the_playback_hands_the_shield_row_back_when_it_ends() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	GameState.shields = 3
	_ui._refresh()
	var held := Vector2i(GameState.shields, GameState.bonus_shields)
	GameState.shields = 0                    # the game was reported: they expired
	var secs: float = _ui._board.animate_resolve(before, {"attacks": [
		{"instance": inst, "turn": 0, "damage": 1, "blocked": 1}]}, GameState.hp, held)
	await wait_seconds(secs + 0.4)
	assert_eq(_ui._board.standing_shields().size(), 0,
		"the row is the run's own again — and the run has none")

func test_a_cut_short_playback_hands_the_shield_row_back() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	GameState.shields = 2
	_ui._refresh()
	_ui._board.animate_resolve(before, {"attacks": [
		{"instance": inst, "turn": 0, "damage": 1, "blocked": 1}]}, GameState.hp,
		Vector2i(4, 0))
	_ui._board.clear_fx()
	assert_eq(_ui._board.standing_shields().size(), 2,
		"a playback wiped mid-flight leaves no stale armour behind")

func test_a_cut_short_playback_hands_the_health_line_back() -> void:
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	_ui._board.animate_resolve(before,
		{"attacks": [{"instance": inst, "turn": 0, "damage": 2}]}, GameState.hp + 2)
	_ui._board.clear_fx()
	assert_eq(_ui._board.shown_hp(), GameState.hp,
		"a playback wiped mid-flight leaves no stale number behind")

func test_a_resolve_from_before_the_ladder_still_plays() -> void:
	# A result with no turn/turn_frames fields — a save restored from before the
	# ladder existed, or a test building one by hand — is one turn's worth of
	# playback rather than nothing at all.
	_pick_enemies(0)
	var before: Dictionary = _ui._board.capture_positions()
	var inst: int = int(before.keys()[0])
	assert_almost_eq(_ui._board.animate_resolve(before,
			{"attacks": [{"instance": inst, "damage": 1}]}),
		_ui._board.FX_ATTACK_TIME + _ui._board.FX_NUMBER_TAIL + _ui._board.FX_END_BREATH,
		0.001, "an untagged attack belongs to turn one")

# --- the hub rule (HUB_CONNECTIONS / ONWARD_CONNECTIONS) --------------------
#
# On a well-connected game the offering shows three of dozens of neighbours, and
# the seeded subset can come up all dead ends. Slay the Spire has 138 connections
# and 80 of them lead nowhere, so an unguarded draw strands the run there roughly
# one time in five.

# The busiest node in the run graph, or &"" if the catalog has none — every
# assertion below is written to skip rather than fail on a filtered catalog.
func _busiest_hub() -> StringName:
	var best: StringName = &""
	var best_deg: int = 0
	for g in Data.all_games():
		var d: int = RunGraph.degree(g.id)
		if d > best_deg:
			best_deg = d
			best = g.id
	return best if best_deg > OVERWORLD.HUB_CONNECTIONS else &""

# Stand the run on `hub` and re-roll its offering under a fresh seed.
func _offer_at(hub: StringName, salt: int) -> Array:
	GameState.current_game_id = hub
	_ui._scramble_salt = salt
	_ui._build_choices()
	return _ui._choices

func test_a_hub_always_offers_at_least_one_game_that_leads_onward() -> void:
	var hub: StringName = _busiest_hub()
	if hub == &"":
		pending("the run is standing nowhere")
		return
	# Many seeds, because the bug this guards is probabilistic: the unguarded
	# draw only strands you on the subsets that happen to be all dead ends.
	for salt in range(40):
		var choices: Array = _offer_at(hub, salt)
		assert_gt(choices.size(), 0, "a hub offers cards at all")
		var onward: int = 0
		for c in choices:
			if RunGraph.degree(c["game"].id) > OVERWORLD.ONWARD_CONNECTIONS:
				onward += 1
		assert_gt(onward, 0,
			"seed %d at %s offered only dead ends" % [salt, hub])

func test_the_hub_rule_never_drops_the_amulet() -> void:
	var hub: StringName = _busiest_hub()
	if hub == &"":
		pending("the run is standing nowhere")
		return
	# Park the amulet on a neighbour of the hub so it's reachable and therefore
	# pinned to the front of the offering; the onward swap takes the LAST slot
	# precisely so it can never be the card that goes.
	var nbrs: Array = RunGraph.neighbors(hub)
	if nbrs.is_empty():
		pending("the run did not reach this case (nbrs.is_empty())")
		return
	GameState.amulet_game_id = nbrs[0]
	for salt in range(20):
		var ids: Array = []
		for c in _offer_at(hub, salt):
			ids.append(c["game"].id)
		assert_true(ids.has(GameState.amulet_game_id),
			"seed %d dropped the reachable amulet" % salt)

func test_off_a_hub_the_offering_is_left_alone() -> void:
	# The guarantee is a hub rule on purpose: at a small node a thin offering is
	# the honest shape of the graph, and overriding it would invent a route.
	var small: StringName = &""
	for g in Data.all_games():
		var d: int = RunGraph.degree(g.id)
		if d > 0 and d <= OVERWORLD.HUB_CONNECTIONS:
			small = g.id
			break
	if small == &"":
		pending("the run did not reach this case (small == &'')")
		return
	GameState.current_game_id = small
	# Park the amulet on the node itself so it can't be among the neighbours — the
	# amulet pin reorders the slice for its own reasons, which isn't what's on
	# trial here.
	GameState.amulet_game_id = small
	var untouched: Array = _ui._sorted_neighbors().slice(0, _ui.offer_count())
	assert_eq(_ui._offered_ids(), untouched,
		"a non-hub offering is the plain seeded slice")

func test_the_rule_promises_a_card_that_exists_not_an_invented_one() -> void:
	# A hub whose every neighbour is a dead end gets the plain slice back rather
	# than a card from somewhere else on the map. Ids that aren't in the graph
	# have degree 0, which is exactly the all-dead-ends pool this guards.
	var hub: StringName = _busiest_hub()
	if hub == &"":
		pending("the run is standing nowhere")
		return
	GameState.current_game_id = hub          # so the hub rule is actually engaged
	var offered: Array = [&"a", &"b", &"c"]
	assert_eq(_ui._guarantee_onward(offered.duplicate(), offered), offered,
		"nothing onward in the pool leaves the offering as it was")

# --- escaping a game you can't beat (the gate is a HIT, §3.2) --------------

# Lose `n` runs of the game in play, with enough Health banked to survive doing
# it — each lost run hands the board a turn and whatever is in reach swings.
func _lose_runs(n: int) -> void:
	GameState.max_hp = 99
	GameState.hp = 99
	for i in n:
		_ui.log_attempt()
		# A tick that cost a turn is played back on the board like a report is, and
		# these tests are not waiting out animations — land it and carry on.
		_ui._end_resolve()

# Take a real HIT at the game in play: walk the board into reach, take the
# shields off, and lose one run so the turn it buys lands on Health. That is the
# escape gate, and these tests are about the door rather than about how many
# lost runs it takes to reach it — a swing a shield stops is not a hit.
func _bleed_at_the_game_in_play() -> void:
	GameState.max_hp = 99
	GameState.hp = 99
	GameState.shields = 0
	GameState.bonus_shields = 0
	_front_line()
	var before: int = GameState.hp
	_lose_runs(1)
	assert_lt(GameState.hp, before, "something on the board got through")

# Stand every body in the front column and disarm it, so one turn of the board is
# one swing from each of them. See _disarm_board for why the second half matters.
func _front_line() -> void:
	_disarm_board()
	for entry in GameLoop2.stack:
		entry["col"] = 1

# Mark the game in play as already beaten THIS RUN, the way a real clear does.
func _mark_beaten_this_run(game: GameData) -> void:
	GameState.note_game_beaten(game.id)

# A game this RUN has not already beaten — which is every game on a fresh run, so
# this only has to say so. The escape deliberately does NOT read the lifetime
# tally (a win last week is not a fact about this run), so nothing off disk can
# make these tests flap.
func _pick_an_unplayed_game() -> GameData:
	_pick_enemies(0)
	var game: GameData = _ui._chosen["game"]
	assert_false(GameState.has_beaten_game(game.id), "this run has not beaten it")
	return game

# The door opens after escape_after_lost_runs() lost runs of THIS game (three, one
# at a Traditional). Faked by filling the tracker's count rather than playing the
# turns, so the board and the Health a test is about are left exactly as it
# arranged them.
func _unlock_escape() -> void:
	while GameLoop2.attempts() < GameLoop2.escape_after_lost_runs():
		GameLoop2.attempt_costs.append("shield")
	_ui._refresh()

func test_escape_is_shut_until_its_runs_are_lost() -> void:
	# Escaping is for a game you have tried and cannot beat, not one you would
	# rather not try — so the door stays shut until you have lost at it. The game
	# is random, so the gate is read off it: three runs, or one at a Traditional.
	var game: GameData = _pick_an_unplayed_game()
	var gate: int = GameLoop2.escape_after_lost_runs(game)
	assert_eq(gate, 1 if game.type == GameData.GameType.TRADITIONAL else 3,
		"the gate is the one for %s's type" % game.display_name)
	assert_eq(GameLoop2.attempts(), 0, "not a single run has been lost")
	assert_false(_ui.can_escape(), "so the door is shut")
	_ui._refresh()
	assert_true(_ui._escape_btn.visible, "the button is still up, so the door is known about")
	assert_true(_ui._escape_btn.disabled, "but dark")
	assert_string_contains(_ui.escape_hint_text(), "in %d more" % gate,
		"and the line under it counts down: %s" % _ui.escape_hint_text())
	while GameLoop2.attempts() < gate - 1:
		GameLoop2.attempt_costs.append("shield")
	assert_false(_ui.can_escape(), "one short of the gate is still shut")
	assert_string_contains(_ui.escape_hint_text(), "in 1 more lost run", _ui.escape_hint_text())
	GameLoop2.attempt_costs.append("shield")
	assert_true(_ui.can_escape(), "the last one opens it")
	_ui._refresh()
	assert_false(_ui._escape_btn.disabled, "and lights the button")

func test_the_line_under_the_button_is_the_price_once_it_opens() -> void:
	_pick_an_unplayed_game()
	_unlock_escape()
	var owed: int = int(GameLoop2.end_of_game_price(true)["bodies"])
	var hint: String = _ui.escape_hint_text()
	assert_string_contains(hint, RunDifficulty.bodies_text(owed),
		"the line names the bodies walking out stands up: %s" % hint)
	assert_string_contains(hint, "no chest", "and what it does not pay: %s" % hint)
	assert_eq(_ui._escape_hint.text, hint, "which is what the line under the button says")
	assert_true(_ui._escape_hint.visible, "and it is up while a game is in play")
	var lines: String = "\n".join(_ui.escape_hover().get("lines", []))
	assert_string_contains(lines, "No chest", "the hover card says the same: %s" % lines)

func test_the_escape_hover_is_a_compact_card() -> void:
	_pick_an_unplayed_game()
	_ui._refresh()
	var tip: Object = _ui._escape_btn._make_custom_tooltip(_ui._escape_btn.tooltip_text)
	assert_not_null(tip, "the Escape button draws its own hover rather than the stock tooltip")
	if tip == null:
		return
	get_tree().root.add_child(tip)
	await get_tree().process_frame
	assert_lt((tip as Control).get_combined_minimum_size().x, 400.0,
		"a card a few hundred pixels wide, not a line across the screen")
	(tip as Node).queue_free()

func test_escaping_with_nothing_down_costs_one_more_than_handing_in() -> void:
	_pick_an_unplayed_game()
	GameLoop2.defeated_this_game = 0
	var hand_in: int = int(GameLoop2.end_of_game_price()["bodies"])
	var walk_out: int = int(GameLoop2.end_of_game_price(true)["bodies"])
	assert_eq(walk_out, maxi(hand_in, GameLoop2.ESCAPE_MIN_BODIES),
		"handing in already pays the +1 for nothing down; the door adds the floor of two")

func test_escaping_after_a_kill_costs_no_more_than_handing_in() -> void:
	_pick_an_unplayed_game()
	GameLoop2.defeated_this_game = 1
	var hand_in: int = int(GameLoop2.end_of_game_price()["bodies"])
	var walk_out: int = int(GameLoop2.end_of_game_price(true)["bodies"])
	assert_eq(walk_out, hand_in, "a body put down to its goal buys the extra bodies off")
	GameLoop2.defeated_this_game = 0

func test_escaping_moves_nobody_but_fills_the_board() -> void:
	# Walking away is ENDING a game (§19.5): no turn, and the end-of-game bodies
	# plus one walk on behind you.
	_pick_enemies(0)
	_front_line()
	GameState.max_hp = 40
	GameState.hp = 40
	GameState.shields = 0
	GameState.bonus_shields = 0
	var before: int = GameLoop2.stack_size()
	var owed: int = int(GameLoop2.end_of_game_price(true)["bodies"])
	assert_gt(owed, 0, "an escape always owes at least the one body")
	_unlock_escape()
	_ui.escape_game()
	_ui._end_resolve()
	assert_eq(GameState.hp, 40, "nobody swung on the way out — an escape is no turn")
	assert_gte(GameLoop2.stack_size(), before + owed,
		"and the bodies it owed walked on (a capstone boss may ride along)")

func test_beaten_this_run_is_false_with_no_game_in_hand() -> void:
	assert_false(_ui.beaten_this_run(), "nothing is in play, so nothing is escapable")
	assert_false(_ui.can_escape(), "and there is nothing to escape from")

func test_escaping_advances_the_run_and_the_enemy_follows() -> void:
	_pick_solo(0)
	var gp_before: int = GameState.games_played
	var wanted: GoalEnemyData = _ui._chosen["enemy"]
	_bleed_at_the_game_in_play()
	_unlock_escape()
	_ui.escape_game()
	assert_eq(GameState.games_played, gp_before + 1, "the game is behind you")
	# THE BOARD IS BIGGER THAN ONE NOW (§19.5), and counting it was the wrong
	# question anyway: an escape stands the end-of-game bodies up behind you. What
	# this test is about is the GOAL-ENEMY following you out.
	# BY ID, NOT BY OBJECT. `_disarm_board` (inside `_pick_solo` above) replaces a
	# body's enemy with a `duplicate()` when its goal is `game beaten` or counted
	# — 21 of the 111 bodies — so identity here failed on roughly one run in five,
	# on whichever runs happened to roll one of them. It read exactly like the
	# board losing the enemy and it was the test comparing the wrong thing.
	var followed := false
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry.get("enemy")
		if e != null and e.id == wanted.id:
			followed = true
	assert_true(followed,
		"its goal-enemy walked onto the board, as a missed goal always does")
	assert_eq(_ui._phase, OVERWORLD.Phase.SELECT, "and a fresh offering is up")

func test_escaping_does_not_defeat_the_goal_enemy() -> void:
	_pick_enemies(0)
	var game: GameData = _ui._chosen["game"]
	var enemy: GoalEnemyData = _ui._chosen["enemy"]
	# GameStats is a LIFETIME store that outlives the run and the test, so the
	# question is what this escape added, not what the tally reads.
	var before: int = GameStats.enemy_beaten_count(game.id, enemy.id)
	_bleed_at_the_game_in_play()
	_unlock_escape()
	_ui.escape_game()
	assert_eq(GameStats.enemy_beaten_count(game.id, enemy.id), before,
		"escaping is leaving, not killing")

# An escape earns none of a beat's credit. A missed REPORT still does — that's
# long-standing behaviour and deliberately untouched; walking away is the case
# that isn't allowed to count.
func test_escaping_does_not_count_the_game_as_beaten() -> void:
	_pick_enemies(0)
	var game: GameData = _ui._chosen["game"]
	var lifetime_before: int = GameStats.beaten_count(game.id)
	var run_before: int = GameState.total_games_beaten
	_bleed_at_the_game_in_play()
	_unlock_escape()
	_ui.escape_game()
	assert_false(GameState.has_beaten_game(game.id),
		"escaping is leaving, not clearing")
	assert_eq(GameState.total_games_beaten, run_before,
		"the run's beaten count doesn't move")
	assert_eq(GameStats.beaten_count(game.id), lifetime_before,
		"nor does the lifetime tally the Collection and the tier list read")

func test_escaping_pays_no_repeat_beat_dash() -> void:
	# Standing on a game already cleared this run, escaping it must not pay the
	# Dash a second clear would — there was no second clear.
	var target: GameData = _ui._choices[0]["game"]
	GameState.note_game_beaten(target.id)
	_ui._build_choices()
	_pick_enemies(0)
	var dash_before: int = GameState.dash_charges
	_bleed_at_the_game_in_play()
	_unlock_escape()
	_ui.escape_game()
	assert_eq(GameState.dash_charges, dash_before,
		"walking away from a game you'd beaten before earns nothing")

func test_escaping_still_advances_the_run_clock() -> void:
	# Withholding the CREDIT doesn't stall the run: the time was spent and the
	# board closed in, so the difficulty clock moves either way.
	_pick_enemies(0)
	var gp_before: int = GameState.games_played
	_bleed_at_the_game_in_play()
	_unlock_escape()
	_ui.escape_game()
	assert_eq(GameState.games_played, gp_before + 1,
		"games_played counts the game you walked away from")

# This used to assert the opposite — "a missed report keeps crediting the game
# exactly as it always has" — which is the behaviour BEATEN MEANS WON replaced.
# What separates an escape from a miss is no longer the beat (neither is one);
# it is the item trigger and the event, which a miss still earns.
func test_a_missed_report_is_not_a_beat_either() -> void:
	_pick_enemies(0)
	var game: GameData = _ui._chosen["game"]
	_ui.report(false)
	assert_false(GameState.has_beaten_game(game.id),
		"failing a game is not beating it, escape or no escape")

func test_every_game_starts_the_escape_count_again() -> void:
	# Per game: the next game's door is shut until runs are lost at IT.
	_pick_an_unplayed_game()
	_unlock_escape()
	_ui.escape_game()
	if GameLoop2.run_over or _ui._phase != OVERWORLD.Phase.SELECT:
		pending("the escape ended the run or the offering, so there is no next game")
		return
	_pick_enemies(0)
	assert_eq(GameLoop2.attempts(), 0, "the new game has no lost runs yet")
	assert_false(_ui.can_escape(), "so its door is shut again")

# --- rating flows into the tier list ---------------------------------------

func _open_rating_modal() -> Node:
	_ui._prompt_rating(Data.all_games()[0])
	for c in _ui.get_children():
		if c is RateGameModal:
			return c
	return null

# One level deeper than it used to look. The screens the run puts in front of
# itself are mounted on a CanvasLayer above the pinned header now, rather than
# level with the page and standing the header down — so the board is a grandchild
# of the overworld, not a child of it.
func _tier_list_screen() -> Node:
	for c in _ui.get_children():
		if c is TierListScreen:
			return c
		if c is CanvasLayer:
			for g in c.get_children():
				if g is TierListScreen:
					return g
	return null

# SCORING AND TIERING ARE TWO PRESSES. A plain Confirm records the score and
# leaves the player where they were; the board is what the modal's second button
# asks for. The modal is driven through its own buttons here rather than by
# emitting `submitted` by hand, because WHICH BUTTON was pressed is the whole
# thing under test — `wants_ranking()` is set by the press, not by the signal.
func test_confirming_a_score_leaves_the_player_where_they_were() -> void:
	var modal := _open_rating_modal()
	assert_not_null(modal, "the rate prompt opened")
	assert_null(_tier_list_screen(), "and nothing else is up yet")
	modal._on_score_pressed(7)
	modal._on_confirm()
	assert_null(_tier_list_screen(),
		"a plain Confirm doesn't hand the player a board they didn't ask for")

func test_the_rank_button_opens_the_tier_list_on_the_game_just_scored() -> void:
	var game: GameData = Data.all_games()[0]
	_ui._prompt_rating(game)
	var modal: Node = null
	for c in _ui.get_children():
		if c is RateGameModal:
			modal = c
	assert_not_null(modal, "the rate prompt opened")
	modal._on_score_pressed(7)
	modal._on_rank()
	var board: Node = _tier_list_screen()
	assert_not_null(board, "'★ Rank it' lands the player on the board")
	assert_eq(board.selected_game(), game.id,
		"and the board opens on the game that was just scored, not on nothing")

func test_the_score_is_recorded_whichever_way_out_was_taken() -> void:
	var game: GameData = Data.all_games()[0]
	_ui._prompt_rating(game)
	var modal: Node = null
	for c in _ui.get_children():
		if c is RateGameModal:
			modal = c
	modal.submitted.emit(9, "notes here")
	var rating: Dictionary = TierList.get_rating(game.id)
	assert_eq(int(rating.get("score", 0)), 9, "the score persisted")
	assert_eq(String(rating.get("notes", "")), "notes here", "and the notes with it")

func test_maybe_later_takes_you_nowhere() -> void:
	var modal := _open_rating_modal()
	modal.dismissed.emit()
	assert_null(_tier_list_screen(),
		"declining to rate shouldn't hand the player a screen they didn't ask for")

# --- the pack: reading vs spending ---------------------------------------
#
# Two gestures, deliberately separate: clicking a token READS the item (its
# card), and only the control above the token ever SPENDS a charge. Inspecting
# an item must never cost you one.

func test_clicking_an_item_token_opens_its_card() -> void:
	var heart: ItemData = GameState.add_item(Data.get_item2(&"hollow_heart"))
	_ui._refresh_items()
	_ui.open_item_card(heart)
	assert_not_null(_ui._item_card, "the card is mounted")
	assert_true(_ui.is_ancestor_of(_ui._item_card), "on the screen, over the page")
	_ui._close_item_card()
	assert_null(_ui._item_card, "and closes cleanly")

func test_an_active_item_grows_a_fire_control_above_its_tile() -> void:
	# The IV Bag is a plain Usable: its control is the Use button, and the token
	# below it is the art tile. (This was Ride the Bus until the bus became a card —
	# docs/cards-design.md §5.1 — and then the Wand of Wishing until the wand became
	# a WAND, docs/wands-design.md §5.2.)
	GameState.add_item(Data.get_item2(&"iv_bag"))
	_ui._refresh_items()
	var column: Control = _ui._items_box.get_child(_ui._items_box.get_child_count() - 1)
	assert_eq(column.get_child_count(), 2, "fire control over art tile")
	assert_true(column.get_child(0) is Button, "a Usable item's control is a button")
	assert_eq((column.get_child(0) as Button).text, "Use")

func test_a_passive_item_has_no_fire_control() -> void:
	GameState.add_item(Data.get_item2(&"hollow_heart"))
	_ui._refresh_items()
	var column: Control = _ui._items_box.get_child(_ui._items_box.get_child_count() - 1)
	assert_eq(column.get_child_count(), 1, "nothing to fire, so nothing above it")

func test_a_part_charged_item_shows_a_battery_and_a_full_one_shows_use() -> void:
	# The battery is one rectangle per charge — Isaac's active bar on its side —
	# and becomes the Use button at full, so the same strip answers "how long" and
	# "can I now".
	var d6: ItemData = GameState.add_item(Data.get_item2(&"d6"))
	d6.current_charge = 0
	_ui._refresh_items()
	var column: Control = _ui._items_box.get_child(_ui._items_box.get_child_count() - 1)
	var meter: Control = column.get_child(0)
	assert_false(meter is Button, "an empty charge is a meter, not a button")
	assert_eq(meter.get_child(0).get_child_count(), d6.max_charge(),
		"one segment per charge")

	d6.current_charge = d6.max_charge()
	_ui._refresh_items()
	column = _ui._items_box.get_child(_ui._items_box.get_child_count() - 1)
	assert_true(column.get_child(0) is Button, "full charge turns the meter into Use")
	assert_eq((column.get_child(0) as Button).text, "Use")

# --- dev mode grants 2.0 items, and only 2.0 items -------------------------
#
# The Add-item list used to append Data.all_items() — the 112 combat-era relics
# from the build this one replaced — on top of the 2.0 set. They are ItemData, so
# they listed and granted cleanly and then did nothing, because no games-first
# code honours them; and 112 of them buried the 21 that work.
func test_dev_mode_offers_only_the_2_0_item_set() -> void:
	var pool: Array = DevTools.item_pool()
	assert_eq(pool.size(), Data.all_items2().size(),
		"the pool is exactly the 2.0 set")
	var live: Dictionary = {}
	for it in Data.all_items2():
		live[it.id] = true
	for it in pool:
		assert_true(live.has(it.id),
			"%s is a 2.0 item the run can actually honour" % it.id)

# --- the board survives a repaint under the cursor -------------------------
#
# refresh() detaches every body on the board, and detaching the one the mouse is
# over makes Godot fire that body's mouse_exited from inside the removal loop.
# The handler's job is to restore the body's draw order, so it called move_child
# on a parent mid-removal: "Parent node is busy setting up children".
func test_a_hover_handler_does_not_reorder_the_board_mid_repaint() -> void:
	_pick_enemies(0)
	_ui.report(false)
	var board = _ui._board
	assert_gt(GameLoop2.stack_size(), 0, "there is a body on the board")
	var inst: int = int(GameLoop2.stack[0]["instance"])
	var node: Control = board._enemy_nodes[inst]
	var layer: Node = node.get_parent()
	var resting: int = node.get_index()
	# Hovering lifts it above its neighbours…
	node.mouse_entered.emit()
	assert_eq(node.get_index(), layer.get_child_count() - 1, "hover lifts the body")
	# …and while a repaint is in flight, the matching exit must NOT touch the tree.
	board._repainting = true
	node.mouse_exited.emit()
	assert_eq(node.get_index(), layer.get_child_count() - 1,
		"a repaint's own mouse_exited leaves the layer alone")
	# Off the repaint, it still does its ordinary job.
	board._repainting = false
	node.mouse_exited.emit()
	assert_eq(node.get_index(), resting, "and otherwise puts the body back")

func test_clicking_an_enemy_repaints_without_a_detached_reorder() -> void:
	# The real sequence from the crash report: a click repaints the board, which
	# frees the very node whose handler is about to run.
	_pick_enemies(0)
	_ui.report(false)
	var board = _ui._board
	var entry: Dictionary = GameLoop2.stack[0]
	var inst: int = int(entry["instance"])
	var node: Control = board._enemy_nodes[inst]
	node.mouse_entered.emit()
	board.click_enemy(inst, entry, int(entry["col"]))
	# The click rebuilt the board, so the hovered node is detached — and its
	# late-firing exit handler must be a no-op rather than a move_child on a
	# parent it no longer has.
	assert_false(is_instance_valid(node) and node.get_parent() == board._enemy_layer,
		"the repaint detached the node the mouse was over")
	if is_instance_valid(node):
		node.mouse_exited.emit()
	assert_not_null(board._enemy_nodes.get(inst), "and the board rebuilt it")
	_ui._close_enemy_info()

# --- escaping fires no "after game beaten" trigger --------------------------
#
# Everything that hangs off finishing a game — the item hook itself (Burning
# Blood's +1 Health and friends), the Harvesting gold payout, and the recharge
# tick that charged actives like the D6 live on — comes through
# TriggerBus.game_beaten. An escape must fire NONE of it: the player walked away,
# and a run that pays for walking away is a run with a free lever in it.

func _game_beaten_count() -> int:
	# A live listener, so this counts what actually reaches the bus rather than
	# any one of its consequences.
	return _beaten_signals

var _beaten_signals: int = 0

func _watch_game_beaten() -> void:
	_beaten_signals = 0
	if not TriggerBus.game_beaten.is_connected(_note_game_beaten):
		TriggerBus.game_beaten.connect(_note_game_beaten)

func _note_game_beaten(_ctx: Dictionary) -> void:
	_beaten_signals += 1

func test_escaping_fires_no_game_beaten_trigger() -> void:
	_pick_enemies(0)
	_mark_beaten_this_run(_ui._chosen["game"])   # so the escape is available at once
	_watch_game_beaten()
	_unlock_escape()
	_ui.escape_game()
	assert_eq(_game_beaten_count(), 0,
		"walking away is not finishing a game, so nothing hooked on it fires")
	TriggerBus.game_beaten.disconnect(_note_game_beaten)

func test_escaping_pays_no_harvesting_gold() -> void:
	GameState.harvesting = 5
	assert_eq(Stats.get_value(&"harvesting"), 5, "the payout stat is really set")
	_pick_enemies(0)
	_mark_beaten_this_run(_ui._chosen["game"])
	var gold_before: int = GameState.gold
	_unlock_escape()
	_ui.escape_game()
	assert_eq(GameState.gold, gold_before, "no Harvesting payout for leaving")

func test_escaping_does_not_recharge_a_charged_item() -> void:
	# Charged actives recharge one step per game finished; an escape isn't one.
	var charged: ItemData = null
	for it in Data.all_items2():
		if it is ItemData and (it as ItemData).is_charged():
			charged = it
			break
	if charged == null:
		pending("the run did not reach this case (charged == null)")
		return
	var inst: ItemData = GameState.add_item(charged)
	inst.current_charge = 0
	_pick_enemies(0)
	_mark_beaten_this_run(_ui._chosen["game"])
	_unlock_escape()
	_ui.escape_game()
	assert_eq(inst.current_charge, 0, "leaving does not tick the recharge")

# …and a report that FINISHES the game does fire it, win or lose. This is the
# pairing that makes the test above mean something: the guard is on escaping, not
# on the trigger existing.
func test_finishing_a_game_does_fire_the_trigger() -> void:
	_pick_enemies(0)
	_watch_game_beaten()
	_ui.report(false)
	assert_eq(_game_beaten_count(), 1,
		"a game played to a verdict fires it even when the goal was missed")
	TriggerBus.game_beaten.disconnect(_note_game_beaten)

# ---------------------------------------------------------------------------
# The checklist and the board point at each other
# ---------------------------------------------------------------------------
#
# A goal on the list and a body on the field are the same fact written twice.
# Hovering either end lights both, which is the only thing that answers "which of
# these four lines is that thing" without reading names.

func test_hovering_a_goal_row_lights_the_body_it_belongs_to() -> void:
	_pick_enemies(0)
	_ui.report(false)                      # the enemy is a follower now
	var inst: int = int(GameLoop2.stack[0]["instance"])
	assert_true(_ui._row_paints.has(inst),
		"the standing checklist wrote a row about that body")
	_ui._light_bodies([inst])
	assert_true(_ui._board._is_lit(inst), "and lighting the row lights the body")
	_ui._light_bodies([])
	assert_false(_ui._board._is_lit(inst), "leaving the row puts it out again")

# The hover has to be on the ROW, not on the sliver of it the checkbox left over.
# Godot hands mouse_entered to the one control under the cursor and not to its
# ancestors, so a row bound only on its frame lit up from a few pixels of padding
# and stayed dark everywhere a player actually points — which is the whole row.
func test_every_part_of_a_goal_row_lights_the_body_not_just_its_border() -> void:
	_pick_enemies(0)
	var inst: int = int(GameLoop2.arrival()["instance"])
	var enemy: GoalEnemyData = GameLoop2.arrival()["enemy"]
	var made: Dictionary = _ui._verify_row("Goal — %s" % GameLoop2.goal_text_for(GameLoop2.arrival()),
		UITheme.TEXT, false, enemy, null, inst)
	var row: Control = made["row"]
	var parts: Array = _ui._hover_targets(row)
	assert_gt(parts.size(), 2, "a row is a frame with a box and a button in it")
	var saw_box := false
	for part in parts:
		var ctl: Control = part
		saw_box = saw_box or ctl is CheckBox
		assert_gt(ctl.mouse_entered.get_connections().size(), 0,
			"the row's %s reports its hover" % ctl.get_class())
		_ui._light_bodies([])
		ctl.mouse_entered.emit()
		assert_true(_ui._lit_instances.has(inst),
			"hovering the row's %s lights the body" % ctl.get_class())
	assert_true(saw_box, "the checkbox — most of the row's width — is one of them")
	_ui._light_bodies([])
	row.queue_free()

# Leaving is POSITIONAL: the exit asks where the pointer actually is rather than
# trusting the signal, because crossing from the tick-box to the Notes button
# fires an exit and an enter in the same frame and the row was never left. Here
# the pointer is nowhere near it, which is the other half of that rule.
func test_leaving_a_row_altogether_puts_the_highlight_out() -> void:
	_pick_enemies(0)
	var inst: int = int(GameLoop2.arrival()["instance"])
	var made: Dictionary = _ui._verify_row("Goal — something", UITheme.TEXT, false,
		GameLoop2.arrival()["enemy"], null, inst)
	var row: Control = made["row"]
	add_child_autofree(row)          # the exit test is positional, so it needs a rect
	row.position = Vector2(10, 10)
	row.size = Vector2(400, 40)
	var box: CheckBox = made["check"]
	box.mouse_entered.emit()
	assert_true(_ui._lit_instances.has(inst), "the box lit it")
	# The pointer is nowhere near the row in a headless test, so leaving really is
	# leaving: the exit clears it.
	box.mouse_exited.emit()
	assert_false(_ui._lit_instances.has(inst),
		"and a pointer that is not on the row anywhere puts it out")

func test_hovering_a_body_lights_the_goal_row_it_is_written_on() -> void:
	_pick_enemies(0)
	_ui.report(false)
	var inst: int = int(GameLoop2.stack[0]["instance"])
	# What the board emits when the mouse crosses a body.
	_ui._on_enemy_hovered(inst, true)
	assert_true(_ui._lit_instances.has(inst), "the row for that body is lit")
	assert_true(_ui._board._is_lit(inst), "and so is the body")
	_ui._on_enemy_hovered(inst, false)
	assert_false(_ui._lit_instances.has(inst), "and both go out together")

func test_a_row_about_no_body_lights_nothing() -> void:
	# The level-up challenge, event goals and player statuses belong to no enemy,
	# so they bind nothing rather than lighting an arbitrary body.
	_pick_enemies(0)
	var bound: int = _ui._row_paints.size()
	assert_lte(bound, GameLoop2.stack.size(),
		"only the rows written about a body are bound: %d bound, %d bodies" % [
			bound, GameLoop2.stack.size()])

func test_the_lit_set_is_dropped_when_the_checklist_is_rebuilt() -> void:
	_pick_enemies(0)
	var inst: int = int(GameLoop2.arrival()["instance"])
	_ui._light_bodies([inst])
	assert_true(_ui._board._is_lit(inst))
	_ui.report(false)                      # rebuilds the checklist under it
	assert_true(_ui._lit_instances.is_empty(),
		"nothing stays lit by a list that no longer exists")

# ---------------------------------------------------------------------------
# The boss round is a popup, not a strip that shoves the page down
# ---------------------------------------------------------------------------

# Park the run one SPAWN EVENT short of the capstone, so the next thing that
# lands bodies closes the band (§19.6).
#
# It used to set `games_played` and assert `_boss_round`, back when the boss rode
# the offering as a card's own enemy. The capstone lands on the BOARD now and
# belongs to the spawn, so the warning asks about the next one rather than about
# the cards.
func _force_boss_due() -> void:
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	_ui._build_choices()
	assert_true(_ui._boss_due_next(), "the next spawn closes the tier band")

func test_a_coming_capstone_announces_itself_in_a_popup() -> void:
	_force_boss_due()
	_ui._maybe_announce_boss()
	assert_not_null(_ui._boss_notice, "the warning is a popup")
	_ui._boss_notice.close()
	assert_null(_ui._boss_notice, "and it closes on its own button")

# The popup names three bosses and used to say nothing else about them. Its
# portraits open the same card the battlefield opens, so "what does it want and
# what does it hit for" is answered where the question is asked.
func test_the_boss_warning_opens_a_card_on_the_boss_you_click() -> void:
	_force_boss_due()
	_ui._maybe_announce_boss()
	var notice = _ui._boss_notice
	assert_not_null(notice, "the warning is up")
	# ROLLED HERE rather than read off the cards. The offering deals no bosses any
	# more (§19.6) — the capstone lands on the board when the spawn closes the
	# band, so there is no advertised boss to pick out of `_choices`. What the
	# notice can still do is open a card on a boss, and that is what this is about.
	var boss: GoalEnemyData = GameLoop2.roll_boss(&"", 0)
	if boss == null:
		pending("no boss in the roster to read")
		return
	var card = notice.inspect_boss(boss)
	assert_not_null(card, "the portrait opens a card")
	assert_eq(card.get_parent(), notice,
		"over the warning rather than instead of it — the warning is still unanswered")
	assert_not_null(_ui._boss_notice, "and reading a boss does not dismiss it")
	notice.close()

# A boss on the notice has no body on the board yet, so the card must not offer
# the verbs that are aimed at one — Push and Bomb take an instance, and there
# isn't one until the game is picked.
func test_a_boss_read_off_the_warning_is_read_only() -> void:
	_force_boss_due()
	_ui._maybe_announce_boss()
	var notice = _ui._boss_notice
	var boss: GoalEnemyData = GameLoop2.roll_boss(&"", 0)
	if boss == null:
		pending("the run did not reach this case (boss == null)")
		return
	var card = notice.inspect_boss(boss)
	assert_not_null(card)
	for btn in _buttons_under(card):
		assert_false(btn.text.begins_with("Push") or btn.text.begins_with("Bomb"),
			"no verb is aimed at a body that does not exist: %s" % btn.text)
	notice.close()

func _buttons_under(node: Node) -> Array:
	var out: Array = []
	if node is Button:
		out.append(node)
	for child in node.get_children():
		out.append_array(_buttons_under(child))
	return out

func test_the_boss_warning_opens_once_for_the_band() -> void:
	_force_boss_due()
	_ui._maybe_announce_boss()
	var first = _ui._boss_notice
	first.close()
	# A scramble / bash redraws the offering; the warning must not come back with it.
	_ui._build_choices()
	_ui._maybe_announce_boss()
	assert_null(_ui._boss_notice, "the same band warns once")

# ---------------------------------------------------------------------------
# The screen a game ends on (PostCombatScreen)
#
# One screen instead of six surfaces. What has to stay true is the SHAPE of it:
# it opens when the board has stopped moving, it carries the whole haul, its way
# out is what opens the event, and the shelf it borrows goes back to the page.
# ---------------------------------------------------------------------------

func _haul() -> PostCombatScreen:
	return _ui._post_screen

# Which of the three reports this was — and it is not a win/lose. You can beat a
# game and clear nothing, miss the goal in one you finished, or walk away, and
# the screen has to say which of those happened.
func test_the_haul_screen_says_which_report_this_was() -> void:
	_pick_enemies(0)
	var played: GameData = _ui._chosen.get("game")
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	assert_eq(screen.verdict(), "beaten", "the goal was met and the game finished")
	assert_eq(screen.game(), played, "about the game that was just played")
	# Named on the game's rank bar, under the headline.
	var fill: RankFill = screen.find_child("RankFill", true, false)
	assert_not_null(fill, "the game's rank bar is on the header")
	if fill != null:
		assert_true(fill.label.trim_suffix("…") in played.display_name,
			"which names the game: %s" % fill.label)
	Page.leave_post_game(_ui)

func test_a_missed_goal_and_a_walk_away_read_differently() -> void:
	_pick_enemies(0)
	_ui.report(false)
	_ui._end_resolve()
	assert_eq(_haul().verdict(), "missed", "played it, goal unmet")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)
	_clear_board()
	_pick_enemies(0)
	_ui.report(false, [], true)                  # escaped
	_ui._end_resolve()
	assert_eq(_haul().verdict(), "escaped", "walked away from it")
	Page.leave_post_game(_ui)

# ==========================================================================
# Why the chest is the size it is (§8.2)
#
# The chest used to arrive as an assertion — a Large one over the words "what the
# evening earned", with nothing anywhere saying why it was Large. The screen shows
# the sum now: beating the game is a point, every body cleared is worth its own
# difficulty, and the total is spent up the size ladder.
# ==========================================================================

# The floor of it: a game beaten with nothing cleared is one point and one Small
# chest, and the sum says exactly that rather than leaving the term out.
func test_the_chest_sum_starts_with_the_point_the_win_is_worth() -> void:
	_clear_board()
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var terms: Array = screen.chest_terms()
	assert_false(terms.is_empty(), "a beaten game has a sum to show")
	assert_eq(String(terms[0].get("label", "")), "Beat the game",
		"and it opens with the point the win is worth on its own")
	assert_eq(int(terms[0].get("points", 0)), 1)
	assert_null(terms[0].get("enemy"), "which has no face behind it")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# Every body that paid appears, worth its own difficulty — and the terms ADD UP to
# the chest the player was actually handed. That is the whole point of showing the
# arithmetic: a breakdown that did not total the payout would be worse than none.
func test_the_chest_sum_adds_up_to_the_chest_it_explains() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var sum: int = 0
	for term in screen.chest_terms():
		var points: int = int(term.get("points", 0))
		assert_gt(points, 0, "every term is worth something")
		var enemy: GoalEnemyData = term.get("enemy")
		if enemy != null:
			assert_eq(points, GameLoop2.chest_points_for(enemy),
				"%s is worth its own difficulty" % enemy.display_name)
		sum += points
	assert_eq(sum, screen.chest_total(), "the terms are the total")
	assert_eq(screen.chest_result_text(), Data.chest_reward_text(sum),
		"and the total names the chest the same function actually spent it on")
	assert_string_contains(screen.chest_reason(), "=",
		"the line reads as a sum: %s" % screen.chest_reason())
	# And the row SAYS what it is totalling. A line of faces and numbers is
	# arithmetic without a subject until something names the quantity.
	assert_string_contains(Page.text_of(screen).to_upper(), "ITEM CHEST SIZE",
		"the sum is labelled")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# No chest, no explanation. A missed goal and a walk-away bank nothing from the
# bodies (§8.2), so there is no size to justify and the section is not drawn.
func test_a_report_that_earns_no_chest_explains_nothing() -> void:
	_pick_enemies(0)
	_ui.report(false)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	assert_true(screen.chest_terms().is_empty(), "a missed goal buys no chest")
	assert_eq(screen.chest_reason(), "", "so it has nothing to explain")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# ★ RATE MOVED HERE from the play panel's checklist, where it offered the score
# while the game was still in front of the player. It sits beside the cover now.
func test_the_haul_screen_carries_the_rate_button() -> void:
	_pick_enemies(0)
	var played: GameData = _ui._chosen.get("game")
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var rate: Button = null
	for btn in screen.find_children("*", "Button", true, false):
		if String((btn as Button).text).contains("Rate"):
			rate = btn
	assert_not_null(rate, "the haul screen offers the score")
	if rate != null and played != null:
		assert_string_contains(rate.tooltip_text, played.display_name,
			"for the game that just ended")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# …and the play panel does NOT, which is the other half of the move. Asserted
# while a game is in play and BEFORE any haul screen exists: the screen mounts its
# CanvasLayer under the page, so a search of the page's tree with the haul up
# would find the button this test is checking has gone.
func test_the_play_panel_no_longer_asks_for_a_score_mid_game() -> void:
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "a game is in play")
	assert_null(_ui._post_screen, "and no haul screen to borrow a button from")
	# ReportChecklist is a RefCounted that builds into containers the PAGE owns —
	# `_launch_row` is the strip the Play button and the old ★ Rate shared.
	assert_not_null(_ui._launch_row, "the play panel's launch strip is up")
	if _ui._launch_row == null:
		return
	for btn in _ui._launch_row.find_children("*", "Button", true, false):
		assert_false(String((btn as Button).text).contains("Rate"),
			"the checklist does not ask for a score while the game is still in "
			+ "front of you — found %s" % (btn as Button).text)

# The numbers out of beat_game's result, which used to be thrown away the moment
# the animation had played them: what it cost you, and what is still on your tail.
func test_the_haul_screen_carries_the_fight_in_numbers() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var keys: Array = []
	for row in screen.tally():
		keys.append(String(row[0]))
	for expected in ["Damage taken", "Health", "Goals cleared", "Still following", "Difficulty"]:
		assert_true(keys.has(expected), "the tally says %s: %s" % [expected, keys])
	Page.leave_post_game(_ui)

# THE WAY OUT IS THE EVENT. The event used to be dropped on the player the moment
# the board stopped; it is now behind a button, so leaving the haul is what opens
# it — and the button says which of the two things it is about to do.
func test_the_way_out_names_the_event_and_is_what_opens_it() -> void:
	# Built with the event pending rather than reported into, for the reason the
	# test below is: the resolve can land instantly (§7.4), so there is no moment
	# between report() and the screen opening in which to post one.
	var events: Array = Data.all_events2()
	if events.is_empty():
		pending("the run did not reach this case (events.is_empty())")
		return
	_pick_enemies(0)
	_ui._pending_event = events[0]
	var screen := PostCombatScreen.open(_ui,
		{"game": _ui._chosen["game"], "beaten": true, "escaped": false,
			"amulet": false, "res": {}}, [], true)
	_ui._post_screen = screen
	# The chain behind the screen is what OPENS the event, and it hangs off this
	# signal — which _open_post_game normally wires. Built by hand, so wired by hand.
	screen.finished.connect(func(): _ui._on_post_game_finished(screen))
	assert_true(screen.exit_text().contains("Go to Event"),
		"the button NAMES what is behind it: %s" % screen.exit_text())
	assert_null(_ui._event_modal, "which has NOT been dropped on the player yet")
	screen.dismiss()
	assert_not_null(_ui._event_modal, "and pressing it is what opens the event")
	_ui._post_screen = null
	Page.dismiss_event(_ui)

func test_the_way_out_says_travel_on_when_nothing_is_waiting() -> void:
	# Built with nothing pending rather than reported into: an event fires after
	# every game, and the resolve can now land instantly (§7.4), so there is no
	# moment between the two in which to take the event away.
	var screen := PostCombatScreen.open(_ui,
		{"game": _ui._choices[0]["game"], "beaten": true, "escaped": false,
			"amulet": false, "res": {}}, [], false)
	_ui._post_screen = screen
	assert_true(screen.exit_text().contains("Travel on"),
		"nothing is waiting, so the button says so: %s" % screen.exit_text())
	screen.dismiss()
	_ui._post_screen = null

# THE WAY OUT DOES NOT COUNT WHAT IS LEFT. It used to read "(leaving 3 behind)"
# beside "STILL FOLLOWING 2", and on a stream the 3 was read as enemies. The table
# shows what is left; the button only names where it goes.
func test_the_way_out_does_not_print_a_count_beside_the_follower_tally() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	assert_not_null(screen.chest(), "there is a chest on the table")
	assert_false(screen.exit_text().contains("leaving"),
		"and the way out names a place, not a number: %s" % screen.exit_text())
	Page.leave_post_game(_ui)

# A PLAYTESTER WALKED PAST ITEMS ON THIS SCREEN (the owner, 11 Nov 2026). What is
# unclaimed is said beside the way out, the way out asks ONCE before leaving it,
# and it only takes the keyboard when there is nothing left to take.
func test_the_way_out_asks_once_before_leaving_something_unclaimed() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	if screen.unclaimed_count() == 0:
		pending("this report left nothing on the table")
		Page.leave_post_game(_ui)
		return
	var note: Label = screen.find_child("UnclaimedNote", true, false)
	assert_not_null(note)
	assert_string_contains(note.text, "Not taken yet", "the footer says what is unclaimed")
	assert_string_contains(note.text, screen.unclaimed_text())
	var left := [false]
	screen.finished.connect(func(): left[0] = true)
	screen.press_exit()
	assert_false(left[0], "the first press does not leave")
	assert_string_contains(screen._exit_btn.text, "Leave it behind?", "it asks")
	assert_string_contains(screen._exit_btn.text, screen.exit_text(),
		"and still names where it goes")
	# Taking something un-asks the question, about what is left now.
	# LEFT rather than taken, and compared as chests-and-loot rather than a total:
	# a relic taken from a chest can pay a piece onto the table (Mom's Coin Purse),
	# which is one fewer and one more — this failed in CI on exactly that roll.
	var before: Dictionary = screen.unclaimed()
	if screen.chest() != null:
		screen.chest().leave()
	elif screen.payout() != null:
		screen.payout().leave()
	assert_ne(screen.unclaimed(), before, "the table changed")
	if screen.unclaimed_count() > 0:
		assert_false(screen._exit_btn.text.contains("Leave it behind?"),
			"a change on the table puts the question away")
		screen.press_exit()
		assert_false(left[0], "and the next press asks again")
	screen.press_exit()
	assert_true(left[0], "the second press — or the first with nothing left — leaves")
	_ui._post_screen = null

func test_the_way_out_leaves_at_once_when_nothing_is_unclaimed() -> void:
	var screen := PostCombatScreen.open(_ui, {}, [], false)
	assert_eq(screen.unclaimed_count(), 0)
	assert_eq(screen.unclaimed_text(), "")
	var left := [false]
	screen.finished.connect(func(): left[0] = true)
	screen.press_exit()
	assert_true(left[0])
	_ui._post_screen = null

# The payout is a column of the same screen rather than a modal after it, and it
# is the REAL one — the same live 3x3, the same bin, the same "use it where you
# stand" — so a piece taken here lands in the pack exactly as it does anywhere.
func test_the_payout_is_a_column_of_the_haul_screen() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var payout = screen.payout()
	assert_not_null(payout, "the game's own loot is on the table")
	if payout == null:
		return
	# A BAG on the table goes ONTO the pack rather than into a slot of it
	# (docs/loot-passives.md §6), so it is counted where it lands.
	var carried: int = GameState.loot_items.size() + GameState.pack_bags.size()
	# The table can hold more than the game's own piece now: every body defeated at
	# this game left one on the floor too, and the report sweeps them here (§8.2).
	var on_table: int = payout.remaining()
	assert_gt(on_table, 0, "there is something to take")
	payout.take()
	assert_eq(GameState.loot_items.size() + GameState.pack_bags.size(), carried + on_table,
		"taking it fills a slot per piece (or attaches a bag)")
	assert_eq(payout.remaining(), 0, "and clears the table")
	# …AND THE SECTION STAYS. As a modal, the last piece leaving the table is the
	# end of the question. Here it is the opposite: the piece has just gone into the
	# pack, and the pack is the reason to still be looking — the next thing a player
	# usually wants is to spend it, and the 3x3 beside the offer is where they do
	# that.
	assert_not_null(screen.payout(),
		"the payout column stays, with the pack it just filled still live on it")
	Page.leave_post_game(_ui)

# EVERY CHEST AT ONCE, which is the point of the screen. They were drained one at
# a time at first — a queue hides the thing a player most needs when several relics
# land together, which is what the OTHERS are, and whether there is an order worth
# taking them in.
func test_every_chest_the_report_dropped_is_on_the_screen_together() -> void:
	_pick_enemies(0)
	# Queued BEFORE the report: the resolve can land instantly now (§7.4), and
	# whenever it lands it takes the whole queue with it.
	_ui._drop_queue.append({"items": [Data.reward_item2_pool_of(0)[0]]})
	_ui._drop_queue.append({"items": [Data.reward_item2_pool_of(1)[0],
		Data.reward_item2_pool_of(2)[0]]})
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	# AT LEAST the two queued, not exactly three. The report can add chests of its
	# own — its goal chest, and on some random openings more besides — so an exact
	# count was only usually true (it failed about one run in five, on the base
	# code too). What the test is about is that every one of them is up at once.
	# CHESTS ARE LOOT ON THE TABLE now (ChestLoot): all of them lie there at once,
	# and opening one takes it off the table and leaves the rest.
	var mounted: int = screen.chests_waiting()
	assert_gte(mounted, 2, "both queued chests are on the table, with whatever the report added")
	var first = screen.chest()
	assert_not_null(first, "a chest opens")
	assert_eq(screen.chests_waiting(), mounted - 1, "the one opened is off the table")
	first.leave()
	assert_eq(screen.chests_waiting(), mounted - 1, "and the rest are untouched")
	Page.leave_post_game(_ui)

# A Reroll charge used to be spendable on the banked-chest screen alone, so the
# chests a won game pays could not be re-rolled at all.
func test_a_reroll_on_the_haul_rolls_every_open_chest_again() -> void:
	_pick_enemies(0)
	GameState.grant_chest(1, 3)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var chests: Array = screen.table_chests()
	assert_gt(chests.size(), 0, "there is a chest on the table")
	var kept: int = GameState.reroll_charges
	GameState.reroll_charges = 0
	var before: Array = chests.map(func(e): return (e["offer"] as Array).duplicate())
	screen.reroll_chests()
	assert_eq(chests.map(func(e): return e["offer"]), before, "with no charge nothing moves")
	GameState.reroll_charges = 1
	var sizes: Array = chests.map(func(e): return (e["offer"] as Array).size())
	screen.reroll_chests()
	assert_eq(GameState.reroll_charges, 0, "one charge for every chest on the table")
	assert_eq(screen.table_chests().size(), chests.size(), "the same chests are still there")
	assert_eq(screen.table_chests().map(func(e): return (e["offer"] as Array).size()), sizes,
		"each the size it was")
	GameState.reroll_charges = kept
	Page.leave_post_game(_ui)

# A relic is ALWAYS a picture. Both card layouts used to draw art only when
# `item.image` was non-null, so an unarted row would come up as a name over a gap
# on the screen where the player is deciding whether to take it.
func test_every_relic_on_offer_is_drawn_with_a_picture() -> void:
	_pick_enemies(0)
	# ARRANGED, not hoped for: whether the report pays a chest of its own depends on
	# the random offering, and in a full run of this file it sometimes paid none
	# ("there was a relic on offer to check" failed, PR #375). Queued before the
	# report, as the chest-table tests do, so there is always one to open.
	_ui._drop_queue.append({"items": [Data.reward_item2_pool_of(0)[0],
		Data.reward_item2_pool_of(1)[0]]})
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var cards: int = 0
	var opened = screen.chest()
	for section in ([opened] if opened != null else []):
		for card in section._cards:
			cards += 1
			var art: bool = false
			for tr in (card["node"] as Control).find_children("*", "TextureRect", true, false):
				if (tr as TextureRect).texture != null:
					art = true
			assert_true(art, "%s is drawn with its art" % card["item"].display_name)
	assert_gt(cards, 0, "there was a relic on offer to check")
	Page.leave_post_game(_ui)

# …and an item with NO art still draws something rather than a hole.
func test_an_unarted_relic_draws_a_stand_in_rather_than_a_gap() -> void:
	var blank := ItemData.new()
	blank.id = &"__artless__"
	blank.display_name = "Artless Relic"
	blank.description = "Nothing to look at."
	var modal := ItemDropModal.open(_ui, blank)
	await wait_frames(2)
	var drawn: bool = false
	for node in modal.find_children("*", "Control", true, false):
		if (node as Control).custom_minimum_size.x >= 72.0:
			drawn = true
	assert_true(drawn, "a relic with no image still gets a tile the size of one")
	modal.leave()

# A chest banked AFTER the screen opened lands ON it. RewardScreen mounts as an
# ordinary child of the page, BELOW this screen's CanvasLayer, so a level-up's
# reward was invisible until the player had already left.
func test_a_chest_banked_while_the_screen_is_up_lands_on_it() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var before: int = screen.chests_waiting()
	GameState.grant_chest(1)
	_ui._redeem_pending_chests()
	assert_eq(screen.chests_waiting(), before + 1,
		"the banked chest lies on the haul screen's table")
	assert_eq(GameState.pending_chests, 0, "and the bank is drained")
	var found: RewardScreen = null
	for c in _ui.get_children():
		if c is RewardScreen:
			found = c
	assert_null(found, "no RewardScreen opened underneath it")
	Page.leave_post_game(_ui)

# A test checking the shelf's item-card LAYER on the haul screen lived here. The
# shelf is not on that screen any more (see
# test_leaving_the_haul_screen_lands_the_shelf_under_the_board), so there is no
# card of its own to raise — and the test was not earning its place anyway: it set
# the hub up AFTER `Page.report_beat`, which already builds the screen in the same
# breath (§7.4), so `screen._shop` was null and its own guard returned early
# without asserting. Its subject is covered where the shelf actually lands now.

# Loot granted WHILE the screen is up lands on it. A relic taken from one of its
# own chests can pay out the instant it is picked up (Mom's Coin Purse is four
# pills), and the table it belongs on is beside the card that paid it — queueing it
# behind a screen nobody has left yet would hide the payout until after the
# decision that earned it.
func test_loot_granted_on_the_screen_lands_on_its_own_table() -> void:
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	var payout = screen.payout()
	assert_not_null(payout, "the game paid something of its own")
	if payout == null:
		return
	var before: int = payout.remaining()
	var queued: int = _ui._drop_queue.size()
	GameState.offer_loot("loot", 2)
	assert_eq(payout.remaining(), before + 2, "the grant is on the table already")
	assert_eq(_ui._drop_queue.size(), queued,
		"and nothing was queued behind the screen for later")
	Page.leave_post_game(_ui)

# A run saved with a payout still queued has to come back. The queue holds EITHER
# shape — one entry for a game's own payout, a whole handful for a relic's grant —
# and the save used to cast both to a Dictionary, which took the autosave down the
# moment a grant was in it.
func test_a_queued_payout_survives_a_save_in_either_shape() -> void:
	_ui._drop_queue.clear()
	_ui._drop_queue.append({"loot": {"type": "scroll", "id": &"scroll_of_fire"}})
	_ui._drop_queue.append({"loot": [
		{"type": "pill", "id": &"luck_up", "horse": false},
		{"type": "pill", "id": &"health_up", "horse": false}]})
	var view: Dictionary = _ui.capture_view_state()
	var saved: Array = view.get("drops", [])
	assert_eq(saved.size(), 2, "both queued payouts were written")
	if saved.size() < 2:
		return
	assert_true(saved[0]["loot"] is Dictionary, "the single piece stays a single piece")
	assert_true(saved[1]["loot"] is Array, "and the handful stays a handful")
	assert_eq((saved[1]["loot"] as Array).size(), 2, "with both pills in it")
	_ui._drop_queue.clear()
	_ui.restore_view_state(view)
	assert_eq(_ui._drop_queue.size(), 2, "and both come back")
	assert_true(_ui._drop_queue[1]["loot"] is Array, "in the shape they went in")
	_ui._drop_queue.clear()

# §14's decision still holds: a shop blocks nothing and stays for the whole visit.
# LEAVING THE HAUL SCREEN IS WHAT PUTS IT THERE, down the page's own chain — the
# screen names the shop on its way out and never touches the panel.
func test_leaving_the_haul_screen_lands_the_shelf_under_the_board() -> void:
	var node: StringName = _a_shop()
	if node == &"":
		pending("the run is standing nowhere")
		return
	# THE PAGE MAY ALREADY HAVE A SHOP ON IT. This bit when the shops stood at
	# the ten hubs: `choose_start(0)` takes the first of a RANDOM offering, once in
	# a while that was a node, and `Page.open_at_first_offering` then walked off its
	# haul screen, which is precisely the thing that mounts a shelf. (No shop stands
	# anywhere at a run's start now, §19.10, but the guard costs nothing.) The page arrives here with a
	# shop already on it and `assert_null` below fails, on a run that did nothing
	# wrong.
	#
	# It is the assertion that was only USUALLY true, not the behaviour: this test
	# is about what LEAVING THE HAUL mounts, so the page has to start with nothing
	# mounted whatever the opening rolled. Cleared through the page's own teardown
	# rather than by nulling the field, so the panel is actually closed.
	_ui._clear_shop()
	# Standing ON a game with a shop and its shelf owed — the state _open_post_game names a
	# shelf in. The screen is opened directly rather than reported into: a report
	# moves the run to the card it just played and builds the screen in the same
	# breath now that the resolve can land instantly (§7.4), so there is no moment
	# in between to be standing somewhere else.
	GameState.current_game_id = node
	_ui._pending_shop = node
	_ui._post_snapshot = {"game": Data.get_game(node), "beaten": true,
		"escaped": false, "amulet": false, "res": {}}
	_ui._open_post_game()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	assert_eq(screen.shop_id(), node, "the screen knows where its exit leads")
	assert_string_contains(screen.exit_text(), "Go to Shop",
		"and the way out NAMES it rather than saying 'see what's here'")
	assert_eq(_ui._pending_shop, node,
		"the shelf is still the PAGE's to mount — the screen never claimed it")
	assert_null(_ui._shop_modal, "and nothing is open while the haul is up")
	# `dismiss` emits `finished`, which the page wired to _on_post_game_finished —
	# so this is the real way out, not a nudge past it.
	screen.dismiss()
	_ui._post_screen = null
	assert_not_null(_ui._shop_modal, "'Go to Shop' opens the shop")
	if _ui._shop_modal != null:
		assert_eq(_ui._shop_modal.node_id(), node, "and it is this node's")
		_ui._shop_modal.close()
	assert_eq(_ui._shop_here, node, "and the button stays for the rest of the visit")
	assert_true(_ui._shop_btn.visible)
	Page.dismiss_event(_ui)

# The boss warning is a banner on this screen rather than a sixth popup — a boss
# round is announced between two games, and this screen is what stands between
# them. Marking the round announced here is what stops the popup saying it again.
func test_a_coming_capstone_warns_on_the_haul_screen_and_not_twice() -> void:
	# A REAL one, arranged rather than injected. Two spawn events short, so the
	# PICK below is what leaves the run one spawn from the capstone the haul
	# screen has to warn about — the counter moves on the arrival now (§19.6), not
	# on the report.
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 2
	_ui._build_choices()
	_pick_enemies(0)
	_ui._boss_notice_for = -1
	# The REPORT must not take a step of its own. The road's end-of-game spawn
	# (§19.5) is a spawn event too, so on a pick near the Amulet (or with nothing
	# defeated) it landed the capstone right here, before the screen that is
	# meant to warn about it: the test failed about one run in two. Shut both
	# taps, the way `_quiet_report` does.
	Fixtures.shut_failure_tap()
	var amulet: StringName = GameState.amulet_game_id
	GameState.amulet_game_id = &""
	Page.report_beat(_ui)
	GameState.amulet_game_id = amulet
	assert_true(_ui._boss_due_next(), "the run is one spawn from closing the band")
	_ui._end_resolve()
	var screen := _haul()
	assert_not_null(screen)
	if screen == null:
		return
	assert_eq(_ui._boss_notice_for, GameState.spawn_events,
		"the band is marked announced by the screen")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)
	_ui._maybe_announce_boss()
	assert_null(_ui._boss_notice, "so no popup arrives afterwards to repeat it")

# ---------------------------------------------------------------------------
# The shop is a pop-up behind a button by the offering (§14.4)
# ---------------------------------------------------------------------------

# A shop opened at the node the run is standing on, off a full bar (§19.10) — the
# only node a shop can be opened at, since the page opens the one underfoot.
func _a_shop() -> StringName:
	var here: StringName = GameState.current_game_id
	if here != &"":
		Fixtures.open_shop(here)
	return here

func test_a_shop_puts_a_button_up_and_opens_nothing_by_itself() -> void:
	var node: StringName = _a_shop()
	if node == &"":
		pending("the run is standing nowhere")
		return
	_ui._clear_shop()
	_ui._pending_shop = node
	_ui._open_pending_shop()
	assert_eq(_ui._shop_here, node, "the run is standing in that node's shop")
	assert_true(_ui._shop_btn.visible, "so its button is up")
	assert_true(_ui._shop_btn.is_visible_in_tree() or not _ui._select_box.is_visible_in_tree(),
		"on the offering's heading")
	assert_null(_ui._shop_modal, "and nothing opened by itself")

func test_the_button_opens_the_shop_as_a_pop_up_over_the_page() -> void:
	var node: StringName = _a_shop()
	if node == &"":
		pending("the run is standing nowhere")
		return
	_ui._set_shop_here(node)
	_ui._shop_btn.pressed.emit()
	var modal = _ui._shop_modal
	assert_not_null(modal, "pressing it opens the shop")
	if modal == null:
		return
	assert_eq(modal.node_id(), node, "that node's shop")
	assert_not_null(modal.shelf(), "with its shelf in it")
	assert_true(ShopSystem.has_seen(node), "and walking in is what makes the stock public")
	assert_eq(_ui.open_shop(), modal, "pressing again does not stack a second one")
	modal.close()
	assert_null(_ui._shop_modal, "closing it takes it away")
	assert_true(_ui._shop_btn.visible, "and the button stays for another look")

func test_walking_in_fires_once_an_arrival_however_often_the_door_opens() -> void:
	var node: StringName = _a_shop()
	if node == &"":
		pending("the run is standing nowhere")
		return
	var heard: Array = []
	var hear := func(_p): heard.append(true)
	TriggerBus.shop_entered.connect(hear)
	_ui._clear_shop()
	_ui._pending_shop = node
	_ui._open_pending_shop()
	_ui.open_shop().close()
	_ui.open_shop().close()
	TriggerBus.shop_entered.disconnect(hear)
	assert_eq(heard.size(), 1, "shop_entered is the moment of walking in")

func test_leaving_the_node_takes_the_button_and_the_pop_up_down() -> void:
	var node: StringName = _a_shop()
	if node == &"":
		pending("the run is standing nowhere")
		return
	_ui._set_shop_here(node)
	_ui.open_shop()
	_ui._clear_shop()
	assert_null(_ui._shop_modal, "the pop-up closes")
	assert_eq(_ui._shop_here, &"")
	assert_false(_ui._shop_btn.visible, "and the button goes")

func test_travelling_on_closes_the_shop_but_not_the_shelf() -> void:
	var node: StringName = _a_shop()
	if node == &"":
		pending("the run is standing nowhere")
		return
	ShopSystem.shop_for(node)
	_ui._set_shop_here(node)
	_pick_enemies(0)
	assert_eq(_ui._shop_here, &"", "picking the next game walks out of the shop")
	assert_false(ShopSystem.shop_for(node).is_empty(),
		"but the shelf is still there to come back to")

# ---------------------------------------------------------------------------
# The far side of a play_game detour (§10)
# ---------------------------------------------------------------------------

func _neighbour_of_here() -> StringName:
	var nbrs: Array = RunGraph.neighbors(GameState.current_game_id)
	return nbrs[0] if not nbrs.is_empty() else &""

func test_stay_or_return_is_asked_with_the_offering_not_a_dialog() -> void:
	var back: StringName = _neighbour_of_here()
	if back == &"":
		pending("the run did not reach this case (back == &'')")
		return
	_ui._ask_stay_or_return(back)
	assert_true(_ui._asking_return(), "the run is standing on the question")
	assert_eq(_ui._choices.size(), 2, "two destination cards, drawn like any offering")
	assert_true(bool(_ui._choices[0].get("stay", false)), "the first is where you are")
	assert_eq(StringName(_ui._choices[1]["slot"]), back, "the second is where you came from")
	for c in _ui._choices:
		assert_null(c["enemy"], "neither card rolls an enemy — nothing is being played")

func test_a_destination_card_opens_the_same_popup_with_a_different_verb() -> void:
	var back: StringName = _neighbour_of_here()
	if back == &"":
		pending("the run did not reach this case (back == &'')")
		return
	_ui._ask_stay_or_return(back)
	var modal: GameChoiceModal = _ui.open_choice(1)
	assert_not_null(modal, "the card opens")
	assert_gt(modal.route_steps(), -1, "with the route from there drawn on it")
	modal.travel()
	assert_false(_ui._asking_return(), "answering it ends the question")
	assert_eq(GameState.current_game_id, back, "and moves the run back")

func test_staying_keeps_the_run_where_the_detour_left_it() -> void:
	var back: StringName = _neighbour_of_here()
	if back == &"":
		pending("the run did not reach this case (back == &'')")
		return
	var here: StringName = GameState.current_game_id
	_ui._ask_stay_or_return(back)
	_pick_enemies(0)                            # the "stay here" card
	assert_false(_ui._asking_return())
	assert_eq(GameState.current_game_id, here, "the run carries on from the detour")
	assert_gt(_ui._choices.size(), 0, "with an ordinary offering back on the table")

func test_the_verbs_are_held_while_the_question_is_up() -> void:
	var back: StringName = _neighbour_of_here()
	if back == &"":
		pending("the run did not reach this case (back == &'')")
		return
	GameState.dash_charges = 2
	GameState.scramble = 2
	_ui._ask_stay_or_return(back)
	_ui.dash()
	assert_false(_ui._dash_mode, "Dash cannot redraw the two destinations")
	assert_false(_ui.scramble(), "and neither can Scramble")
	assert_eq(_ui._choices.size(), 2, "the question is still the question")

# The bug this pins: an event that posts the run off to another game (§10) used
# to have that game hand over an event of ITS own on the way back — so beating
# the mecha game Punch Off sends you to gave you the stay-or-return question AND
# a second event dropped on top of it. A detour's destination is somewhere the
# run was sent, not somewhere it routed to, and nothing is waiting there.

# Every game pays an event now, so this is any on-map game the run has not
# already taken one from.
func _node_carrying_an_event() -> StringName:
	for g in Data.all_games():
		if not (g is GameData) or RunGraph.is_off_map(g.id):
			continue
		if not GameState.event_nodes_fired.has(g.id):
			return g.id
	return &""

func test_a_detour_hands_over_no_event_of_its_own() -> void:
	var node: StringName = _node_carrying_an_event()
	if node == &"":
		pending("the run did not reach this case (node == &'')")
		return
	_pick_enemies(0)
	# The game being reported is a detour's destination, standing on a node that
	# does carry an event.
	_ui._chosen["slot"] = node
	_ui._play_return_to = _neighbour_of_here()
	_ui.report(false)
	assert_null(_ui._pending_event, "the detour's far side owes no event")
	assert_true(_ui._pending_detour, "it owes the stay-or-return question instead")

func test_an_ordinary_arrival_still_hands_over_its_event() -> void:
	# The pairing that makes the test above mean something: the guard is on the
	# detour, not on events firing at all.
	var node: StringName = _node_carrying_an_event()
	if node == &"":
		pending("the run did not reach this case (node == &'')")
		return
	_pick_enemies(0)
	_ui._chosen["slot"] = node
	_ui.report(false)
	assert_not_null(_ui._pending_event, "an event still fires where the run routed to")
	assert_false(_ui._pending_detour)

# A DETOUR RIDES THE SAVE (4 Dec 2026). The way back and the payout lived only on
# the page, so a run reloaded in the middle of one — a detour is a whole game, and
# closing the game during it is ordinary — lost both, and a detour to an off-map
# game left the run standing on a node with no edges: an offering with nothing in
# it, for good. The play bot found it.
func _through_a_save() -> void:
	var view = JSON.parse_string(JSON.stringify(_ui.capture_view_state()))
	_ui._play_return_to = &""
	_ui._play_payload = []
	_ui._play_payload_text = ""
	_ui._pending_detour = false
	_ui._detour_beaten = false
	_ui.restore_view_state(view as Dictionary)

func test_a_detour_in_flight_comes_back_from_a_save() -> void:
	var back: StringName = _neighbour_of_here()
	if back == &"":
		pending("the run did not reach this case (back == &'')")
		return
	_ui._play_return_to = back
	_ui._play_payload = [{"type": "gain_gold", "value": 5}]
	_ui._play_payload_text = "+5 Gold"
	_through_a_save()
	assert_eq(_ui._play_return_to, back, "the way back")
	assert_eq(_ui._play_payload.size(), 1, "the payout")
	assert_eq(_ui._play_payload_text, "+5 Gold")
	assert_false(_ui._pending_detour, "still in flight: nothing owed until it is reported")

func test_a_reload_owing_the_far_side_of_an_off_map_detour_walks_home() -> void:
	var back: StringName = GameState.current_game_id
	var off: Array = RunGraph.off_map_ids()
	if back == &"" or off.is_empty():
		pending("no off-map game in this catalogue")
		return
	# Played and reported at an off-map game; the reload lands before the far side.
	GameState.set_current_game(StringName(off[0]))
	_ui._play_return_to = back
	_ui._pending_detour = true
	_ui._detour_beaten = true
	_through_a_save()
	await wait_process_frames(2)
	assert_false(_ui._pending_detour, "the far side was settled after the reload")
	assert_eq(GameState.current_game_id, back, "and the run walked home from a game with no way on")
	assert_gt(_ui._choices.size(), 0, "to an offering with something in it")

# The STAY-OR-RETURN question comes back from a save still meaning what it says:
# its "stay" card lost its flag in the save, so both cards came back as "head back".
func test_the_stay_card_still_stays_after_a_reload() -> void:
	var back: StringName = _neighbour_of_here()
	if back == &"":
		pending("the run did not reach this case (back == &'')")
		return
	var here: StringName = GameState.current_game_id
	_ui._return_choice = back
	_ui._build_return_choices()
	_through_a_save()
	var stay := -1
	for i in _ui._choices.size():
		if bool(_ui._choices[i].get("stay", false)):
			stay = i
	assert_gt(stay, -1, "one card still says stay")
	if stay < 0:
		return
	assert_eq(StringName(_ui._choices[stay]["slot"]), here, "the card for where the run stands")
	_ui._take_return_choice(stay)
	assert_eq(GameState.current_game_id, here, "and taking it keeps the run where it was")

# --- starting an event from the dev panel -----------------------------------
#
# `open_event` is the panel's Events tab reaching into the run. It exists so a
# started event is wired up exactly as an earned one — the same modal, the same
# finished handler — rather than the panel building its own EventModal2 and
# quietly testing a path nothing else takes.

func test_the_panel_can_start_an_event_where_the_run_stands() -> void:
	var ev: EventData2 = Data.get_event2(&"scrap_ooze")
	assert_not_null(ev)
	# The DELTA, not the count. The opening game this file's before_each plays
	# deals an event of its own, and which one is a roll — when it lands on Scrap
	# Ooze the count is already 1 before this test touches anything, and asserting
	# "== 1" made an unrelated die decide whether the suite was green.
	var before: int = int(GameState.events_fired.get(&"scrap_ooze", 0))
	assert_true(_ui.open_event(ev), "an event opens on a live run")
	assert_not_null(_ui._event_modal, "and it is the real modal, not a bare panel")
	assert_eq(int(GameState.events_fired.get(&"scrap_ooze", 0)), before + 1,
		"starting one puts it in the bag, exactly as arriving at one does")
	assert_true(GameState.events_seen.has(&"scrap_ooze"),
		"…and it will not come round again until the rest of its rarity has")

func test_the_panel_will_not_start_a_second_event_over_the_first() -> void:
	var ev: EventData2 = Data.get_event2(&"scrap_ooze")
	_ui.open_event(ev)
	assert_false(_ui.open_event(Data.get_event2(&"punch_off")),
		"one modal at a time")

func test_the_panel_will_not_eat_an_event_the_run_already_earned() -> void:
	# A queued event is one the run is owed, waiting on a resolve that is still
	# playing. Starting one from the panel then would overwrite it and the player
	# would simply never get the event they walked to the dead end for.
	_ui._pending_event = Data.get_event2(&"punch_off")
	assert_false(_ui.open_event(Data.get_event2(&"scrap_ooze")))
	assert_eq(_ui._pending_event.id, &"punch_off", "the queued one is still queued")

func test_the_panel_starts_nothing_once_the_run_is_over() -> void:
	GameLoop2.run_over = true
	assert_false(_ui.open_event(Data.get_event2(&"scrap_ooze")))
	assert_false(_ui.open_event(null), "and null is not an event")

# --- dying in an event ------------------------------------------------------
#
# An event can take Health, so an event can KILL you — Scrap Ooze's reach on your
# last point, one dip too many in Abyssal Baths, the Blood Donation Machine's
# lever. The loop only ever checked for death at the two places it knew about (a
# try paid in Health, an enemy's hit), so every other Health cost left the player
# standing at 0 with the run carrying on around them.

func _lethal_choice_index(modal) -> int:
	for i in range(modal._event.choices.size()):
		if EventSystem.is_lethal(modal._event.choices[i], 0):
			return i
	return -1

func test_an_event_that_takes_your_last_health_ends_the_run() -> void:
	GameState.set_hp(1)
	assert_true(_ui.open_event(Data.get_event2(&"scrap_ooze")))
	var modal = _ui._event_modal
	var idx: int = _lethal_choice_index(modal)
	assert_gt(idx, -1, "on 1 Health, reaching into the ooze is fatal")
	modal.take(idx)
	await get_tree().process_frame
	assert_eq(GameState.hp, 0, "the press was paid")
	assert_true(GameLoop2.run_over, "and the run is over — not carrying on at 0 Health")
	assert_eq(_ui._phase, OVERWORLD.Phase.OVER, "the screen agrees")

func test_dying_in_an_event_raises_the_end_screen_over_it() -> void:
	GameState.set_hp(1)
	_ui.open_event(Data.get_event2(&"scrap_ooze"))
	var modal = _ui._event_modal
	modal.take(_lethal_choice_index(modal))
	await get_tree().process_frame
	# The death card first (the owner, 31 Oct 2026): the event stays where the
	# fatal press left it, and the verdict waits for Continue.
	assert_not_null(_ui._death_card, "a death outside a report shows the death card")
	assert_null(_ui._run_over_screen, "and the verdict waits for it")
	assert_not_null(_ui._event_modal, "with the event that did it still behind it")
	_ui._death_card.press_continue()
	await get_tree().process_frame
	assert_not_null(_ui._run_over_screen, "Continue: the verdict lands")
	assert_null(_ui._event_modal,
		"and the event it happened in steps aside rather than sitting under it")

func test_the_death_card_says_what_the_log_said() -> void:
	GameState.set_hp(1)
	GameLog.add("The cursed idol drains you.")
	GameState.change_hp(-1)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(GameLoop2.run_over, "the run is over")
	var card = _ui._death_card
	assert_not_null(card, "the death card is up")
	assert_true(card.lines.has("The cursed idol drains you."), "with the log's last lines on it")
	assert_null(_ui._run_over_screen, "the verdict waits")
	card.continue_button.pressed.emit()
	await get_tree().process_frame
	assert_not_null(_ui._run_over_screen, "until Continue is pressed")
	assert_null(_ui._death_card, "and the card is gone")

func test_a_fatal_use_from_the_pack_waits_for_its_own_screen() -> void:
	# The use screen IS the account of what the piece did, so the run waits for its
	# button rather than putting a second card over it.
	var modal = load("res://scripts/redesign2/LootUseModal.gd").new()
	add_child_autofree(modal)
	GameState.set_hp(1)
	GameState.change_hp(-1)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(GameLoop2.run_over, "the run is over")
	assert_true(modal._fatal, "the use screen is told it was fatal")
	assert_null(_ui._death_card, "no second card over it")
	assert_null(_ui._run_over_screen, "and the verdict waits")
	modal.finished.emit()
	await get_tree().process_frame
	assert_not_null(_ui._run_over_screen, "closing the use screen raises the verdict")

# A USE SCREEN LEFT OPEN GOES WITH ITS RUN (the test bot, 9 Dec 2026: a Cleave
# opened as the run died stayed on the page, and the next run started with it
# asking to be played). It goes quietly: nothing spent, and no `finished`, which
# on a lost run would raise the verdict a second time.
func test_a_use_screen_opened_as_the_run_died_goes_with_the_verdict() -> void:
	GameState.set_hp(1)
	GameState.change_hp(-1)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(GameLoop2.run_over, "the run is over")
	var card = _ui._death_card
	if card == null:
		pending("the death raised no card to continue from")
		return
	var modal = load("res://scripts/redesign2/LootUseModal.gd").new()
	add_child_autofree(modal)
	_ui._throw_modal = modal
	watch_signals(modal)
	card.continue_button.pressed.emit()
	# Asked before the frame ends: the screen is freed with it.
	assert_not_null(_ui._run_over_screen, "the verdict is up")
	assert_false(modal.is_in_group(&"loot_use_modal"), "and the use screen was put away")
	assert_true(modal.is_queued_for_deletion(), "taken down")
	assert_null(_ui._throw_modal, "with nothing waiting on a throw")
	assert_signal_not_emitted(modal, "finished", "quietly")
	await get_tree().process_frame

func test_a_new_run_starts_with_no_use_screen_from_the_last() -> void:
	var modal = load("res://scripts/redesign2/LootUseModal.gd").new()
	add_child_autofree(modal)
	_ui._throw_modal = modal
	_ui.start_run()
	assert_false(modal.is_in_group(&"loot_use_modal"), "the old run's use screen is gone")
	assert_null(_ui._throw_modal)

func test_a_health_cost_that_is_paid_back_in_the_same_breath_is_not_a_death() -> void:
	# The death check is deferred for this: effects are applied as a BATCH, and a
	# cell that spends Health and gives it back would otherwise read as fatal on
	# the frame between the two.
	GameState.set_hp(3)
	GameState.set_hp(0)
	GameState.set_hp(3)
	await get_tree().process_frame
	assert_false(GameLoop2.run_over,
		"where the batch LEAVES you is what counts, not the dip in the middle")

func test_a_fatal_press_is_painted_as_one() -> void:
	# Not disabled — Scrap Ooze is a push-your-luck event and taking the decision
	# away is worse than the death. The button carries the warning instead.
	GameState.set_hp(1)
	_ui.open_event(Data.get_event2(&"scrap_ooze"))
	var modal = _ui._event_modal
	var idx: int = _lethal_choice_index(modal)
	var fatal: Button = null
	var safe: Button = null
	for i in range(modal._choice_box.get_child_count()):
		for node in modal._choice_box.get_child(i).get_children():
			if node is Button:
				if i == idx:
					fatal = node
				else:
					safe = node
	assert_not_null(fatal, "the fatal choice has a button")
	assert_false(fatal.disabled, "which is still pressable")
	assert_eq(fatal.get_theme_stylebox("normal").border_color, UITheme.DANGER,
		"and wears the warning itself, not only the line under it")
	if safe != null:
		assert_ne(safe.get_theme_stylebox("normal").border_color, UITheme.DANGER,
			"while walking away looks nothing like it")

# --- the second press -------------------------------------------------------
#
# A press that can end the run asks again. The prose warning one press EARLY is
# gone (it fired on most of the costly buttons in the game and taught the player
# to scroll past it); what replaces it is a catch on the click itself, so death
# costs a deliberate second answer rather than a paragraph nobody read.

func _deadly_confirm(host: Node) -> ConfirmPanel:
	for node in host.find_children("*", "ConfirmPanel", true, false):
		return node
	return null

func test_a_fatal_press_asks_before_it_is_taken() -> void:
	GameState.set_hp(1)
	_ui.open_event(Data.get_event2(&"scrap_ooze"))
	var modal = _ui._event_modal
	var idx: int = _lethal_choice_index(modal)
	assert_gt(idx, -1, "on 1 Health, reaching into the ooze is fatal")
	modal._confirm_then_take(idx)
	await get_tree().process_frame
	assert_not_null(_deadly_confirm(modal), "the click raises an Are you sure?")
	assert_eq(GameState.hp, 1, "…and nothing has been spent while it stands")
	assert_false(GameLoop2.run_over, "the run is still going")

func test_saying_yes_takes_the_press() -> void:
	GameState.set_hp(1)
	_ui.open_event(Data.get_event2(&"scrap_ooze"))
	var modal = _ui._event_modal
	modal._confirm_then_take(_lethal_choice_index(modal))
	await get_tree().process_frame
	var panel: ConfirmPanel = _deadly_confirm(modal)
	assert_not_null(panel)
	(panel.find_child("OkBtn", true, false) as Button).pressed.emit()
	await get_tree().process_frame
	assert_eq(GameState.hp, 0, "the press went through")
	assert_true(GameLoop2.run_over, "which was the whole warning")

func test_a_survivable_press_is_never_asked_about() -> void:
	# The catch is for death and nothing else. A steep cost you can walk away from
	# goes straight through — an event that asked twice about every -3 would be the
	# old "you can die here" line wearing a button.
	GameState.set_hp(GameState.max_hp)
	_ui.open_event(Data.get_event2(&"scrap_ooze"))
	var modal = _ui._event_modal
	var before: int = GameState.hp
	for i in range(modal._event.choices.size()):
		if EventSystem.health_cost(modal._event.choices[i], 0) > 0:
			modal._confirm_then_take(i)
			await get_tree().process_frame
			assert_null(_deadly_confirm(modal), "nothing to ask about")
			assert_lt(GameState.hp, before, "the press simply happened")
			return

# --- where the illustration goes --------------------------------------------
#
# Two columns are for an event with a page of prose in it. A WORDLESS one — the
# sheet's Prompt cell left blank, which the Arcade Room does — stacks instead:
# the picture over the choices, not beside them.

# The one TextureRect the modal built for the event's own art. Objects spawn
# their own, so this is only asked before a choice has been taken.
func _event_art(modal) -> TextureRect:
	for node in modal._panel.find_children("*", "TextureRect", true, false):
		if (node as TextureRect).texture != null:
			return node
	return null

# Children a repaint left standing. `_render` clears with queue_free, which does
# not take the node out of the tree until the frame ends, so a plain
# get_child_count() after a re-render counts the last painting as well as this
# one.
func _live_children(box: Node) -> int:
	var n: int = 0
	for child in box.get_children():
		if not child.is_queued_for_deletion():
			n += 1
	return n

func test_an_event_with_a_prompt_puts_its_art_beside_the_words() -> void:
	assert_true(_ui.open_event(Data.get_event2(&"scrap_ooze")))
	var modal = _ui._event_modal
	var art: TextureRect = _event_art(modal)
	assert_not_null(art, "Scrap Ooze is illustrated")
	assert_false(modal._right.is_ancestor_of(art),
		"an event with prose keeps its picture in the side column")
	assert_eq(_live_children(modal._prose_box), 1, "and the prompt is the prose")

func test_a_wordless_event_stacks_its_art_over_the_choices() -> void:
	var ev: EventData2 = Data.get_event2(&"arcade_room")
	assert_eq(ev.prompt, "", "the Arcade Room speaks in pictures")
	assert_true(_ui.open_event(ev))
	var modal = _ui._event_modal
	var art: TextureRect = _event_art(modal)
	assert_not_null(art, "…and it is still illustrated")
	assert_true(modal._right.is_ancestor_of(art),
		"with no words to sit next to, the picture goes above the buttons")
	assert_true(art.get_index() < modal._prose_box.get_index(),
		"above, not below")
	assert_eq(_live_children(modal._prose_box), 0,
		"a blank prompt prints nothing — not an empty label holding a line of height")
	assert_eq(_live_children(modal._choice_box), 2, "Enter and Leave are still offered")

func test_a_wordless_event_that_speaks_later_keeps_the_layout_it_opened_in() -> void:
	# A result printed on the first press must not shunt the picture back into a
	# side column halfway through the event.
	var ev: EventData2 = Data.get_event2(&"arcade_room")
	assert_true(_ui.open_event(ev))
	var modal = _ui._event_modal
	var art: TextureRect = _event_art(modal)
	modal._last_result = "The room takes the coin."
	modal._render()
	assert_true(modal._right.is_ancestor_of(art), "the art has not moved")
	assert_eq(_live_children(modal._prose_box), 1,
		"the outcome prints on its own, with no rule above it separating it from nothing")

# --- the machines on the page -----------------------------------------------
#
# A machine's full card is 341px tall — two buttons, their cost lines, their ☠
# warnings. The overworld is built to fit a 720p canvas with about five pixels
# to spare and the board under it is already at its floor (CELL_MIN), so three
# full cards under the board ran the page to 1674px and put the whole overworld
# behind a scrollbar. The page keeps the RECOGNITION — art, name, state — and
# the card opens over it with every button intact.

func _machine_rows() -> Array:
	var out: Array = []
	if _ui._object_panel == null or not is_instance_valid(_ui._object_panel):
		return out
	for child in _ui._object_panel._row.get_children():
		if child is Button:
			out.append(child)
	return out

func test_the_page_still_fits_the_window_with_machines_standing_on_it() -> void:
	# The gap the existing fit tests left: they cover the offering, the report
	# step and the top-tier board, and none of them has anything mounted UNDER
	# the board. Three machines there ran the page to 1674px of a 688px window.
	# In the window the project ships: the offering's Optimal Path fills the room
	# the page has, and the harness's window is 1280 tall.
	_at_720p()
	for _i in range(3):
		await get_tree().process_frame
	_assert_fits("the page before any machine spawns")
	ObjectSystem.spawn_by_tag(&"arcade", 3, 3)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_not_null(_ui._object_panel, "three machines put a panel under the board")
	_ui._refresh()
	for _i in range(3):
		await get_tree().process_frame
	_assert_fits("the page with three machines under the board")
	ObjectSystem.clear()

# Give the page the window the project SHIPS. The headless harness hands it
# 1280x1280, and the checklist's ceiling is read off the live page (it is right
# for a taller window to get a taller checklist), so a test about the ceiling has
# to stand in the 1280x720 box `_assert_fits` measures against. Sized on this
# test's own page rather than on the harness window, so nothing outlives it.
func _at_720p() -> void:
	_ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_ui.position = Vector2.ZERO
	_ui.size = Vector2(1280, 720)

# Stand `n` more bodies on the board, rolled for the game in play, and rebuild the
# checklist around them. Past the board's own room they queue off the field, and
# still take a checklist row each — which is the growth under test.
# DISTINCT bodies: identical ones share one checklist row now
# (ReportChecklist.group_bodies), so a crowd of repeats is a SHORT list — and the
# tests that use this are about a long one. Ids already on the board count too.
func _crowd_board(n: int) -> void:
	var key: StringName = GameLoop2.game_type_key(Data.get_game(GameState.current_game_id))
	var seen: Dictionary = {}
	for entry in GameLoop2.stack:
		var have: GoalEnemyData = entry.get("enemy")
		if have != null:
			seen[have.id] = true
	var placed: int = 0
	var tries: int = 0
	while placed < n and tries < n * 40:
		tries += 1
		var e: GoalEnemyData = GameLoop2.roll_enemy(key, RunDifficulty.current_tier())
		if e == null or seen.has(e.id):
			continue
		seen[e.id] = true
		GameLoop2.spawn_to_stack(e)
		placed += 1
	# A genre's tier pool can hold fewer distinct bodies than asked for — then
	# the rest of the roster makes up the number, still one of each.
	for e in Data.all_goal_enemies():
		if placed >= n:
			break
		var g: GoalEnemyData = e
		if g == null or g.is_boss() or seen.has(g.id):
			continue
		seen[g.id] = true
		GameLoop2.spawn_to_stack(g)
		placed += 1
	_ui._populate_play_panel()

# THE CHECKLIST HAS A CEILING (docs/layout-review-backlog.md). A row per body and
# no upper bound on the bodies used to put the page past a 720p window at four;
# now the checklist scrolls inside whatever the left column has left.
func test_a_crowded_board_does_not_push_the_page_past_the_window() -> void:
	_at_720p()
	_pick_enemies(0)
	_crowd_board(10)
	_ui._refresh()
	for _i in range(4):
		await get_tree().process_frame
	_assert_fits("the report screen with %d bodies standing" % GameLoop2.stack.size())
	# IT SHRINKS TO FIT BEFORE IT SCROLLS (the owner, 11 Nov 2026: "make sure no
	# scrolling required on the combat screen"): a second column first, then a
	# smaller scale, so every row is on screen at once.
	for _i in range(8):
		await get_tree().process_frame
	_assert_fits("…and once the checklist has settled")
	var shown: float = _ui._verify_scroll.size.y
	var content: float = _ui._verify_box.get_combined_minimum_size().y \
		* _ui.checklist_scale()
	assert_gt(_ui._verify_box.columns, 1, "a long list flows into a second column")
	assert_gte(_ui.checklist_scale(), OVERWORLD.CHECKLIST_MIN_SCALE,
		"and is never drawn smaller than the floor")
	# Above the floor everything fits; AT the floor a very crowded board scrolls
	# rather than shrinking past legible (the owner, 15 Nov 2026).
	if _ui.checklist_scale() > OVERWORLD.CHECKLIST_MIN_SCALE + 0.001:
		assert_lte(content, shown + 1.0,
			"so nothing is left to scroll to (%.0f of content in %.0f)" % [content, shown])
	else:
		assert_ne(_ui._verify_scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED,
			"at the floor, the rest is a scroll away")
	# The box still spans the PANEL — the load-bearing half of the original fix.
	# Laid out at its minimum width instead (~130px), every goal wraps a word a
	# line. Scaled, it is laid out that much wider so that it spans it drawn.
	# Measured against the frame the box stands in, which is the panel less a
	# scrollbar when the floor leaves one showing.
	assert_almost_eq(_ui._verify_box.size.x * _ui.checklist_scale(),
		_ui._verify_fit.size.x, 1.5,
		"the rows are as wide as the panel they sit in")
	assert_gte(_ui._verify_fit.size.x, _ui._verify_scroll.size.x - 16.0,
		"and that frame is the panel, less at most a scrollbar")

# A list that fits is left exactly as it was: one column, full size.
func test_a_checklist_that_fits_is_not_split_or_shrunk() -> void:
	_at_720p()
	_pick_enemies(0)
	_ui._refresh()
	for _i in range(8):
		await get_tree().process_frame
	assert_eq(_ui._verify_box.columns, 1)
	assert_almost_eq(_ui.checklist_scale(), 1.0, 0.001)

# The checklist's scroll keeps the bar's lane, so the list's width never follows
# its height. On AUTO, two columns at the scale floor went back and forth with the
# bar (the test bot, 9 Dec 2026). test_checklist_flow.gd plays the loop itself.
func test_the_checklist_scroll_keeps_the_bars_lane() -> void:
	assert_eq(_ui._verify_scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_RESERVE)

func test_a_short_checklist_is_not_given_a_scrollbar() -> void:
	_pick_enemies(0)
	_ui._refresh()
	for _i in range(4):
		await get_tree().process_frame
	assert_almost_eq(_ui._verify_scroll.size.y,
		_ui._verify_box.get_combined_minimum_size().y, 1.0,
		"a checklist that fits is drawn at its full height")

func test_the_page_still_fits_the_window_with_a_shop_on_it() -> void:
	# The shop shares the machines' slot and had the same disease, worse: its
	# three cards ran the page to 1231px of a 688px window, and that predates
	# machines entirely.
	#
	# THE LONGEST NAME ON THE MAP, as well as where the run stands. This used to
	# walk all ten hubs, because the shop's name was a Label with no clip and a
	# long one ("Enter the Gungeon", 35px over) took the room out of the left
	# column until the checklist wrapped and grew the page — so the same bug passed
	# or failed on the seed. The header is the flat word "Shop" now, but the
	# panel still knows its game, and the longest name a shop can stand at is the
	# case that bit.
	_at_720p()
	var shops: Array = [_a_shop()]
	# A CROWDED BOARD, on purpose. This test used to clear the board first,
	# because every body standing added a checklist row the page had no room for
	# and the shop page fitted ZERO of them. The checklist is capped to the room
	# the window leaves now (Overworld2._fit_checklist), so the case that used to
	# be scoped out is the one worth standing here.
	_pick_enemies(0)
	_crowd_board(8)
	# The shop is looked up AFTER the pick, never before. While the node kinds
	# lasted, `_pick_enemies` turned the card it picked into an Enemies node, and
	# when that card was the map's longest-named Shop it stopped being a shop
	# under the test (an intermittent, roughly one deal in a few dozen).
	var longest: StringName = &""
	for gid in ShopSystem.shop_nodes():
		var g: GameData = Data.get_game(gid)
		if g != null and (longest == &"" or g.display_name.length()
				> Data.get_game(longest).display_name.length()):
			longest = gid
	if longest != &"" and longest != shops[0]:
		shops.append(longest)
	for node in shops:
		# The shop is a pop-up now (§14.4); what the PAGE carries is its button, on
		# the offering's heading, which is a width the left column pays for.
		_ui._set_shop_here(node)
		await get_tree().process_frame
		await get_tree().process_frame
		assert_true(_ui._shop_btn.visible, "the shop's button is up")
		_ui._refresh()
		await get_tree().process_frame
		var game: GameData = Data.get_game(node)
		_assert_fits("the page with %s's shop on it" % (
			game.display_name if game != null else String(node)))

func test_a_shelf_item_is_a_row_in_the_pop_up_and_a_card_when_you_open_it() -> void:
	var shop_node: StringName = _a_shop()
	if shop_node == &"":
		pending("the run is standing nowhere")
		return
	_ui._set_shop_here(shop_node)
	var modal = _ui.open_shop()
	assert_not_null(modal)
	if modal == null:
		return
	await get_tree().process_frame
	var panel: ShopPanel2 = modal.shelf()
	var shelf: Array = ShopSystem.stock(shop_node)
	assert_eq(panel._cards_row.get_child_count(), shelf.size(),
		"one row per thing on the shelf")
	if shelf.is_empty():
		pending("the shelf rolled empty")
		modal.close()
		return
	panel.open_card(0)
	await get_tree().process_frame
	assert_not_null(panel._card_layer, "clicking a row opens its card")
	assert_gt(panel._card_layer.layer, UITheme.Layer.EVENT, "over the pop-up, not under it")
	var buys: int = 0
	for node in panel._card_layer.find_children("*", "Button", true, false):
		if String((node as Button).text).begins_with("◉") or (node as Button).text == "Sold":
			buys += 1
	assert_gt(buys, 0, "with the Buy button on it — the card is where you buy")
	panel.close_card()
	assert_null(panel._card_layer, "and putting it back closes it")
	modal.close()

func test_a_machine_is_a_row_on_the_page_and_a_card_when_you_open_it() -> void:
	ObjectSystem.spawn_by_tag(&"arcade", 1, 1)
	await get_tree().process_frame
	var rows: Array = _machine_rows()
	assert_eq(rows.size(), 1, "one machine, one row")
	if not rows.is_empty():
		# A name the row cuts short ends in "…" rather than mid-word: the shop's
		# narrow column showed "Blood Donati" (test bot, 10 Dec 2026).
		assert_eq((rows[0] as Button).text_overrun_behavior, TextServer.OVERRUN_TRIM_ELLIPSIS,
			"a name cut short says so")
	assert_eq(_ui._object_panel._row.find_children("*", "ObjectCard", true, false).size(), 0,
		"the page carries no full card — that is the 341px that did not fit")

	_ui._object_panel.open_card(ObjectSystem.live[0])
	await get_tree().process_frame
	var cards: Array = _ui._object_panel._card_layer.find_children("*", "ObjectCard", true, false)
	assert_eq(cards.size(), 1, "opening the row opens the real card")
	var buttons: int = 0
	for node in (cards[0] as Control).find_children("*", "Button", true, false):
		buttons += 1
	assert_gt(buttons, 0, "with its buttons on it — nothing was cut, it moved")
	_ui._object_panel.close_card()
	ObjectSystem.clear()

func test_the_board_gives_up_height_while_it_is_sharing_its_column() -> void:
	# Measured in the FITTED CELL rather than in the board's pixel height: the
	# cell is the number the budget actually moves, and it is settled the moment
	# the budget changes — where a Control's size is whatever the last layout pass
	# made it, which on the frame a test asks is often nothing at all.
	var cols: int = GameLoop2.grid_cols()
	var full: int = BattlefieldView.fitted_cell(cols)
	ObjectSystem.spawn_by_tag(&"arcade", 1, 1)
	await get_tree().process_frame
	assert_not_null(_ui._object_panel, "a machine puts a panel under the board")
	# THE BUDGET IS WHAT MOVES; the cell is what the budget buys. This asserted
	# the cell alone and was only USUALLY true: `fitted_cell` takes the smaller of
	# the two budgets and clamps to CELL_MIN, so on a board of 8 columns or more
	# the width budget already has it at the floor and the height it just gave up
	# changes nothing — correct behaviour that read exactly like a board refusing
	# to share. Which board a run is on depends on its difficulty, so the failure
	# came and went.
	assert_lt(BattlefieldView._height_budget, BattlefieldView.FIELD_HEIGHT_BUDGET,
		"the board gives up height for the panel under it")
	assert_lte(BattlefieldView.fitted_cell(cols), full,
		"and its cells never grow for it")
	# …and on a board where HEIGHT is the binding budget, that is a smaller cell.
	# Five columns is such a board at both budgets (72 against 44), whatever this
	# run happens to be playing on.
	assert_lt(BattlefieldView.fitted_cell(5), 72,
		"where height is what binds, the cell is smaller for sharing")
	ObjectSystem.clear()
	await get_tree().process_frame
	assert_eq(BattlefieldView.fitted_cell(cols), full,
		"…and springs back when the machines go, which is when you travel on")

# --- the three card teleports (docs/cards-design.md §5.2) -------------------

# A game two roads off, to open a shop at so the Hermit has somewhere to go.
func _two_away() -> StringName:
	var dist: Dictionary = RunGraph.bfs_distances(GameState.current_game_id)
	var ids: Array = dist.keys()
	ids.sort()
	for gid in ids:
		if int(dist[gid]) == 2 and not RunGraph.is_rift_game(gid) \
				and not GameLoop2.is_bashed(gid) and gid != GameState.amulet_game_id:
			return StringName(gid)
	return &""

func test_the_hermit_fizzles_with_no_shop_open() -> void:
	assert_true(ShopSystem.shop_nodes().is_empty(), "a run opens with no shop")
	var landed: String = _ui.card_teleport({"dest": "shop"})
	assert_true(landed.begins_with("There is no"),
		"so the Hermit has nowhere to go: %s" % landed)

func test_the_hermit_lands_on_a_shop() -> void:
	var far: StringName = _two_away()
	if far == &"":
		pending("nothing on this map is two roads away")
		return
	Fixtures.open_shop(far)
	var landed: String = _ui.card_teleport({"dest": "shop"})
	assert_false(landed.begins_with("There is no"), "there is a shop to go to")
	assert_eq(GameState.current_game_id, far, "and it lands there: %s" % landed)
	_ui._end_resolve()
	_close_arrival_card()
	Page.leave_post_game(_ui)

func test_the_hermit_takes_the_nearest_shop_and_no_further() -> void:
	# "Nearest" is measured in ROADS. Asserted over the pool rather than over one
	# trip, because ties are drawn between and a single landing proves nothing.
	var far: StringName = _two_away()
	if far != &"":
		Fixtures.open_shop(far)
	var dist: Dictionary = RunGraph.bfs_distances(GameState.current_game_id)
	var pool: Array = _ui._shop_pool()
	if pool.is_empty():
		# An empty pool is only legal when there is genuinely no shop to reach —
		# asserted rather than returned on, so this test is never quietly about
		# nothing (see CLAUDE.md on tests that stop being reachable).
		for gid in ShopSystem.shop_nodes():
			assert_false(gid != GameState.current_game_id and dist.has(gid)
				and not GameLoop2.is_bashed(gid) and not RunGraph.is_off_map(gid),
				"an empty pool means no shop was reachable, and %s was" % gid)
		return
	var best: int = int(dist.get(pool[0], 0))
	for gid in pool:
		assert_true(ShopSystem.is_shop(gid), "%s has a shop" % gid)
		assert_eq(int(dist.get(gid, -1)), best, "every candidate is equally near")
	for gid in ShopSystem.shop_nodes():
		if gid == GameState.current_game_id or not dist.has(gid):
			continue
		assert_gte(int(dist[gid]), best, "and nothing reachable is nearer")


# A game nobody opened a shop at mounts none, whatever it is (§19.10).
func test_a_node_that_is_not_a_shop_mounts_no_shop() -> void:
	var here: StringName = GameState.current_game_id
	if here == &"":
		pending("the run is standing nowhere")
		return
	assert_false(ShopSystem.is_shop(here), "no shop was opened here")
	_ui._clear_shop()
	_ui._pending_shop = here
	_ui._open_pending_shop()
	assert_eq(_ui._shop_here, &"", "so no shop opens for business")
	assert_false(_ui._shop_btn.visible, "and no button goes up")

func test_the_fool_standing_on_the_start_says_so_rather_than_fizzling_vaguely() -> void:
	# A card spent on a journey of nought steps. "There is no Starting Game to
	# reach" would be a lie about a game you are standing on.
	GameState.start_game_id = GameState.current_game_id
	var said: String = _ui.card_teleport({"dest": "start"})
	assert_string_contains(said, "already standing where the run started")
	assert_eq(_ui._phase, OVERWORLD.Phase.SELECT, "and it moved nobody")

# --- a machine spawned by a CARD (docs/cards-design.md §5.3) ----------------
#
# The whole point of routing Temperance through ObjectSystem rather than through a
# popup of its own: the machine lands where a hub's shop lands, and everything the
# shop's place on the page already guarantees comes with it.

func test_a_card_stands_its_machine_under_the_board() -> void:
	GameState.add_card_loot(&"xiv_temperance")
	LootSystem.use_loot(0)
	await get_tree().process_frame
	assert_not_null(_ui._object_panel,
		"the machine mounts under the board, the way a shop does — not in a popup")
	assert_eq(_machine_rows().size(), 1)
	ObjectSystem.clear()
	await get_tree().process_frame

func test_a_card_can_stand_a_machine_up_with_a_game_in_play() -> void:
	# "It should work during combat as well." The right column is built once rather
	# than per phase, so the panel that mounts here survives the phase it mounted in
	# — but a card is spendable mid-game (spec §4.3), so this is the case that has
	# to hold rather than a fact about the column.
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "a game is in play")
	GameState.add_card_loot(&"xiv_temperance")
	LootSystem.use_loot(0)
	await get_tree().process_frame
	assert_not_null(_ui._object_panel, "the machine is on the page mid-game")
	assert_eq(_machine_rows().size(), 1, "and it is pressable rather than drawn dead")
	ObjectSystem.clear()
	Page.leave_post_game(_ui)

func test_the_cards_machine_is_left_behind_when_the_run_travels_on() -> void:
	GameState.add_card_loot(&"xiv_temperance")
	LootSystem.use_loot(0)
	await get_tree().process_frame
	assert_true(ObjectSystem.has_live())
	_ui._leave_node()
	await get_tree().process_frame
	assert_false(ObjectSystem.has_live(),
		"an object's lifetime is standing on this game")
	assert_null(_ui._object_panel, "and the panel goes with it")

func test_an_event_does_not_walk_off_with_a_machine_that_was_already_here() -> void:
	# The repair the card exposed. An event modal owns the screen while it is up, so
	# `objects_changed` firing during one takes the under-board panel DOWN — and the
	# modal's own cleanup is such a fire, with nothing emitting afterwards. The
	# machine kept living in ObjectSystem with no panel to press it on.
	GameState.add_card_loot(&"xiv_temperance")
	LootSystem.use_loot(0)
	await get_tree().process_frame
	assert_not_null(_ui._object_panel)
	assert_true(_ui.open_event(Data.get_event2(&"arcade_room")))
	var modal = _ui._event_modal
	modal._close()
	await get_tree().process_frame
	assert_true(ObjectSystem.has_live(), "the card's machine is still standing here")
	assert_not_null(_ui._object_panel,
		"…and it has a panel to be pressed on again")
	ObjectSystem.clear()
	await get_tree().process_frame

# --- the machines inside an event -------------------------------------------
#
# An event that spawns machines is a ROOM, and the two things a room has to get
# right are what happens to a machine that blows up while you are standing in it,
# and what happens to the machines when you walk out.

func _event_cards(modal) -> int:
	return _live_children(modal._objects_box)

func test_a_machine_that_blows_itself_up_leaves_the_room_it_was_in() -> void:
	assert_true(_ui.open_event(Data.get_event2(&"arcade_room")))
	var modal = _ui._event_modal
	ObjectSystem.spawn_by_tag(&"arcade", 2, 2)
	await get_tree().process_frame
	var before: int = _event_cards(modal)
	assert_gt(before, 1, "the room is stocked")
	# What bombing the Blood Donation Machine does, through the same call the
	# bomb's effect makes.
	ObjectSystem.destroy(ObjectSystem.live[0], false)
	# It breaks on screen first (the owner, 11 Nov 2026), then goes.
	await wait_seconds(ObjectCard.BREAK_SEC + 0.3)
	assert_eq(_event_cards(modal), before - 1,
		"the destroyed machine's card goes with it, rather than sitting there dead")
	modal._close()
	ObjectSystem.clear()

# AN EVENT DRAWS ITS OWN MACHINES AND NOBODY ELSE'S. The modal used to draw
# `ObjectSystem.live` outright, which was the same list for as long as an event was
# the only thing that could put a machine in front of you. A card's machine is
# still standing when that game's event opens, and Whispering Hollow — a hollow of
# dead trees — was drawing two Blood Donation Machines inside it.
func test_an_event_draws_only_the_machines_it_spawned_itself() -> void:
	# The card's machine, standing here first.
	GameState.add_card_loot(&"xiv_temperance")
	LootSystem.use_loot(GameState.loot_items.size() - 1)
	await get_tree().process_frame
	assert_eq(ObjectSystem.live.size(), 1, "one machine, from the card")

	# An event that spawns nothing must show nothing.
	var quiet: EventData2 = _event_that_spawns_nothing()
	assert_not_null(quiet, "the catalogue has an event with no spawn_object in it")
	if quiet != null and _ui.open_event(quiet):
		var modal = _ui._event_modal
		await get_tree().process_frame
		assert_eq(_event_cards(modal), 0,
			"an event that spawns no machines draws no machines")
		modal._close()
		await get_tree().process_frame

	# And the arcade shows its own cabinets, still not the card's.
	assert_eq(ObjectSystem.live.size(), 1, "the card's machine outlived the event")
	assert_true(_ui.open_event(Data.get_event2(&"arcade_room")))
	var arcade = _ui._event_modal
	ObjectSystem.spawn_by_tag(&"arcade", 2, 2)
	await get_tree().process_frame
	assert_eq(_event_cards(arcade), ObjectSystem.live.size() - 1,
		"the room draws what it spawned, and the card's machine is not in it")
	arcade._close()
	await get_tree().process_frame
	assert_eq(ObjectSystem.live.size(), 1,
		"walking out takes the cabinets and leaves what was standing here")
	assert_not_null(_ui._object_panel, "which has its under-board panel back")
	ObjectSystem.clear()
	await get_tree().process_frame

# The first event in the catalogue whose choices never spawn an object. Searched
# rather than named, so this stays true if the sheet renames one.
func _event_that_spawns_nothing() -> EventData2:
	for e in Data.all_events2():
		if not (e is EventData2) or String((e as EventData2).id) == "arcade_room":
			continue
		var spawns: bool = false
		for choice in (e as EventData2).choices:
			if str(choice).contains("spawn_object"):
				spawns = true
				break
		if not spawns:
			return e
	return null

func test_leaving_the_arcade_takes_the_cabinets_with_it() -> void:
	# A machine already standing at this game before the event opened.
	ObjectSystem.spawn(&"donation_machine", false)
	var standing: int = ObjectSystem.live.size()
	assert_true(_ui.open_event(Data.get_event2(&"arcade_room")))
	var modal = _ui._event_modal
	ObjectSystem.spawn_by_tag(&"arcade", 2, 2)
	await get_tree().process_frame
	assert_gt(ObjectSystem.live.size(), standing, "the room filled up")
	modal._close()
	await get_tree().process_frame
	assert_eq(ObjectSystem.live.size(), standing,
		"walking out of the arcade leaves its cabinets in the arcade")
	assert_eq(String(ObjectSystem.live[0].get("id", &"")), "donation_machine",
		"…and only its cabinets: what was standing here before is still standing here")
	ObjectSystem.clear()

func test_walking_out_of_a_room_does_not_ask_twice() -> void:
	# `Leave` costs nothing, pays nothing and says nothing, so its closing beat
	# was a blank panel with one button on it — the event still on screen after
	# the press that ended it.
	var ev: EventData2 = Data.get_event2(&"arcade_room")
	assert_true(_ui.open_event(ev))
	var modal = _ui._event_modal
	var leave: int = -1
	for i in range(ev.choices.size()):
		if String(ev.choices[i].get("id", "")) == "leave":
			leave = i
	assert_gte(leave, 0, "the room has a way out")
	modal.take(leave)
	assert_true(modal._done, "pressing Leave is the whole of leaving")
	_ui._event_modal = null
	ObjectSystem.clear()

# Report the game as completed AND tick the row for the body that walked on with
# it. This is what a bare `report(true)` used to do in one flag, back when that
# body was the game's own enemy and beating the game answered for it; it is spelled
# out now because the flag only records the GAME any more (GameLoop2.arrivals),
# and clearing an enemy is ticking its checklist row like any other.
# How many BODIES the report step's rows stand for. Identical bodies share one
# row (ReportChecklist.group_bodies), so a row count is not a body count — and a
# random offering can roll the same enemy twice.
func _bodies_listed() -> int:
	var n: int = 0
	for f in _ui._fulfil_checks:
		n += maxi(1, (f.get("group", []) as Array).size())
	return n


# ==========================================================================
# Repaint guards
#
# Three sections of the page skip their rebuild when they would only redraw the
# same thing (see the repaint-guard block in Overworld2). What has to stay true
# is the pair: the guard engages when nothing moved, and gets out of the way the
# moment anything does. A guard that never engages is only slow; one that engages
# when it shouldn't is a page showing a number that has changed.
# ==========================================================================

# --- the verb chips --------------------------------------------------------

func test_the_verb_chips_are_not_rebuilt_when_no_verb_moved() -> void:
	_ui._refresh_select_stats()
	var chips: Array = _ui._select_stats.get_children().duplicate()
	assert_gt(chips.size(), 0, "there are chips to keep")
	_ui._refresh_select_stats()
	assert_eq(_ui._select_stats.get_children(), chips,
		"the same Control objects are still standing — nothing was re-shaped")

func test_every_verb_the_chips_draw_moves_them() -> void:
	# One case per value in the signature, because the failure this guards against
	# is a value the rebuild reads and the signature forgot.
	for verb in ["bash", "dash", "transmute", "scramble"]:
		_ui._refresh_select_stats()
		var before: String = Page.text_of(_ui._select_stats)
		GameState.grant_run_stat(verb, 1)
		_ui._refresh_select_stats()
		assert_ne(Page.text_of(_ui._select_stats), before,
			"a +1 %s repaints the chips" % verb)

func test_luck_moves_the_chips_even_though_no_verb_did() -> void:
	# Luck is drawn from Stats rather than from a GameState field, and its own
	# chip quotes the odds it changes — so it is the value most easily left out.
	_ui._refresh_select_stats()
	var before: String = Page.text_of(_ui._select_stats)
	GameState.add_item(Data.get_item2(&"clover"))     # +1 Luck
	_ui._refresh_select_stats()
	var after: String = Page.text_of(_ui._select_stats)
	assert_ne(after, before, "a Clover repaints the chips")
	assert_true(after.contains("Luck %d" % Stats.get_value(&"luck")),
		"showing the new Luck: %s" % after)

func test_entering_dash_mode_repaints_the_chips() -> void:
	# _dash_mode decides whether Dash is a live button or a readout, and it moves
	# without any count moving with it.
	GameState.grant_run_stat("dash", 1)
	_ui._refresh_select_stats()
	var before: Array = _ui._select_stats.get_children().duplicate()
	_ui.dash()
	_ui._refresh_select_stats()
	assert_ne(_ui._select_stats.get_children(), before,
		"arming a Dash rebuilds the chips")
	_ui.cancel_dash()

# --- the standing checklist ------------------------------------------------

func test_the_standing_checklist_is_not_rebuilt_when_the_board_is_still() -> void:
	_ui._populate_standing_checklist()
	var rows: Array = _ui._verify_box.get_children().duplicate()
	assert_gt(rows.size(), 0, "there are rows to keep")
	_ui._populate_standing_checklist()
	assert_eq(_ui._verify_box.get_children(), rows, "the same rows are still standing")

func test_a_body_arriving_repaints_the_standing_checklist() -> void:
	_ui._populate_standing_checklist()
	var before: String = Page.text_of(_ui._verify_box)
	var e := GoalEnemyData.new()
	e.id = &"guard_probe"
	e.display_name = "Guard Probe"
	e.health = 1
	e.damage = 1
	GameLoop2.spawn_to_stack(e)
	_ui._populate_standing_checklist()
	var after: String = Page.text_of(_ui._verify_box)
	assert_ne(after, before, "the checklist noticed the arrival")
	assert_true(after.contains("Guard Probe"), "and lists it: %s" % after)

func test_a_body_leaving_repaints_the_standing_checklist() -> void:
	var e := GoalEnemyData.new()
	e.id = &"guard_probe"
	e.display_name = "Guard Probe"
	e.health = 1
	e.damage = 1
	var inst: int = GameLoop2.spawn_to_stack(e)
	_ui._populate_standing_checklist()
	assert_true(Page.text_of(_ui._verify_box).contains("Guard Probe"), "it is listed first")
	GameLoop2.despawn(inst)
	_ui._populate_standing_checklist()
	assert_false(Page.text_of(_ui._verify_box).contains("Guard Probe"),
		"and gone once it stops following")

func test_the_report_step_hands_the_checklist_back_intact() -> void:
	# The report step and the standing list share one box. Taking a game drops the
	# standing signature; without that, coming back to the offering would match a
	# signature describing rows the report step had already replaced, and leave the
	# tick boxes on screen with no game in play.
	_ui._populate_standing_checklist()
	var standing: String = Page.text_of(_ui._verify_box)
	assert_true(standing.contains("Goals"), "the standing list is up")
	_pick_enemies(0)
	var playing: String = Page.text_of(_ui._verify_box)
	assert_true(playing.contains("Tick what you did"),
		"the report step took the box over: %s" % playing)
	Page.report_beat(_ui)
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	assert_true(Page.text_of(_ui._verify_box).contains("Goals"),
		"and the standing list is back after the report")
	assert_false(Page.text_of(_ui._verify_box).contains("Tick what you did"),
		"with the report step's header gone")

# ---------------------------------------------------------------------------
# What can be spent WHILE a game is in play
# ---------------------------------------------------------------------------

# A FULL BAR MEANS READY, on every screen. Every active used to be held back until
# the game had been reported — right for a Usable consumable, which wants a combat
# or an event around it, and wrong for a CHARGED one in the way that shows: the
# strip said the thing was ready and then refused to fire it. D6, Staff of Flame
# and Mom's Bottle of Pills are all charged and all three do something wanted
# precisely while the board is live.
func test_a_charged_active_fires_while_a_game_is_in_play() -> void:
	for id in [&"d6", &"staff_of_flame", &"moms_bottle_of_pills"]:
		var template: ItemData = Data.get_item2(id)
		assert_not_null(template, "%s is authored" % id)
		if template == null:
			continue
		assert_true(template.is_charged(), "%s is a charged active" % id)
		assert_true(PackStrip.fires_while_reporting(template, true),
			"%s fires with a full bar mid-report" % id)

# AN OVERWORLD ACTIVE FIRES MID-GAME TOO, and for the same reason a charged one
# does. `overworld_usable` marks an item whose effect needs the MAP, and the map is
# mounted for the whole of a game being played. Holding such an item back meant the
# one thing that could get you off a game you cannot beat was refused for exactly as
# long as you were stuck on it.
#
# NO RELIC WEARS THE FLAG ANY MORE, and that is why this test is about the RULE
# rather than about a roster row. Ride the Bus was the flag's example until it
# became a card (docs/cards-design.md §5.1), and the Wand of Wishing until it became
# a wand (docs/wands-design.md §5.2). The rule did not move with either of them:
# loot has always been spendable whenever the player wants it (spec §4.3), which is
# what both of them are now, and the flag is still here and still right for the next
# relic that needs it.
func test_an_overworld_active_fires_while_a_game_is_in_play() -> void:
	var template := ItemData.new()
	template.id = &"test_overworld_active"
	template.display_name = "Test Overworld Active"
	template.kind = ItemData.ItemKind.USABLE
	template.overworld_usable = true
	template.max_uses = 1
	assert_true(PackStrip.fires_while_reporting(template, true),
		"an overworld active fires while a game is in play")
	template.overworld_usable = false
	assert_false(PackStrip.fires_while_reporting(template, true),
		"and a plain Usable still waits for the report")

func test_a_wand_in_the_pack_is_spendable_with_a_game_in_play() -> void:
	# What replaced the relic, as the player meets it: loot is spendable whenever
	# they want it, so the Zap button under a carried wand is live mid-game — which
	# is the rule the `overworld_usable` flag existed to reproduce for relics.
	GameState.add_wand_loot(&"wand_of_wishing")
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "a game is in play")
	assert_eq(GameState.loot_items.size(), 1, "the wand is in the pack")
	assert_false(LootSystem.is_wand(GameState.loot_items[0]) \
		and GameState.loot_items[0].get("charges", 0) == 0,
		"and it has something in it")
	Page.leave_post_game(_ui)

func test_a_usable_consumable_still_waits_for_the_report() -> void:
	var usable: ItemData = null
	for item in Data.all_items2():
		if item is ItemData and not item.is_charged() \
				and item.kind == ItemData.ItemKind.USABLE \
				and not item.overworld_usable:
			usable = item
			break
	if usable == null:
		# Nothing in the catalogue to check with — assert the rule directly instead
		# of returning without asserting.
		var stand_in := ItemData.new()
		stand_in.kind = ItemData.ItemKind.USABLE
		usable = stand_in
	assert_false(PackStrip.fires_while_reporting(usable, true),
		"a Usable consumable wants the game reported first")
	assert_true(PackStrip.fires_while_reporting(usable, false),
		"and fires on the offering like it always did")

# THE LOCK HOLDS THE PACK STILL, IT DOES NOT STOP A SPEND. Mid-report nothing is
# dragged, taken or binned — the gap between "played the game" and "said what
# happened" is not a moment for the inventory to move — but every piece of loot can
# be USED, scrolls included. Mid-game is exactly when the player knows what they
# want out of one: the body walking toward them is right there.
func test_the_mid_report_lock_stops_moving_but_never_spending() -> void:
	GameState.loot_items.clear()
	GameState.add_scroll_loot(&"scroll_of_fire")
	GameState.add_pill_loot(&"luck_up")
	var grid := LootGrid.new()
	grid.show_use = true
	grid.allow_reorder = true
	grid.allow_discard = true
	grid.locked = true
	add_child_autofree(grid)
	grid.rebuild()
	assert_false(grid.can_trash({"kind": "loot_move", "from": 0, "index": 0}),
		"the pack still cannot be binned from")
	assert_null(grid.get_child(0)._get_drag_data(Vector2.ZERO),
		"nor rearranged")
	var live: int = 0
	for slot in grid.get_children():
		for btn in (slot as Control).find_children("*", "Button", true, false):
			if (btn as Button).text == "Use" and not (btn as Button).disabled:
				live += 1
	assert_eq(live, GameState.loot_items.size(),
		"but every carried piece can still be spent, scroll and pill alike")

# …and the one op that needs the map ESCAPES the game rather than fizzling on it.
# Teleportation and Telepills come through the one function, so both walk the run
# out of the game in play and then move it — and the piece is identified either
# way, because both systems identify before they apply anything.
func test_a_teleport_mid_game_escapes_the_game_and_then_moves_the_run() -> void:
	PillSystem.ensure_colors()
	PillSystem.unidentify(&"telepills")
	ScrollSystem.unidentify(&"scroll_of_teleportation")
	_pick_enemies(0)                                  # a game is now in play
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING)
	# The game actually IN PLAY, read off _chosen — `pick` moves the run onto it, so
	# the id standing before the pick is the node it came from and not what this
	# teleport is walking out of.
	var played: GameData = _ui._chosen.get("game")
	assert_not_null(played, "a game is in play to walk out of")
	var here: StringName = GameState.current_game_id
	var line: String = _ui.loot_teleport({"kind": "teleport", "dir": "same", "spread": 2})
	assert_string_contains(line, "walk out of the game",
		"the line it reports says the expensive half out loud")
	assert_ne(GameState.current_game_id, here, "and the run actually moved")
	# It did NOT leave you standing at the new node picking again: a teleport lands
	# you IN the game it dropped you on (arrive_at_game).
	if not GameLoop2.run_over:
		assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING,
			"you are playing where you landed, not choosing again")
		var landed_on: GameData = _ui._chosen.get("game")
		assert_not_null(landed_on, "with a game committed to")
		if landed_on != null and played != null:
			assert_ne(landed_on.id, played.id, "and it is not the one you walked out of")
	# An escape is not a win, however it was bought.
	if played != null:
		assert_false(GameState.has_beaten_game(played.id),
			"walking out on the loot's ticket still banks no beat")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# …AND THE BOARD DOES NOT FILL BEHIND YOU. The escape a teleport forces is a real
# escape in every way but one: the game is still uncredited, the evening is still
# spent — but the end-of-game spawn (§19.5) is not charged, because being carried
# off a game by a scroll is not finishing it. An ordinary escape would stand at
# least one body up; this stands none.
func test_a_teleport_off_a_game_stands_nobody_up() -> void:
	_pick_enemies(0)
	_disarm_board()
	GameLoop2.defeated_this_game = 0
	var owed: int = int(GameLoop2.end_of_game_price(true)["bodies"])
	assert_gt(owed, 0, "an ordinary escape here would stand bodies up")

	_ui.loot_teleport({"kind": "teleport", "dir": "same", "spread": 2})

	var res: Dictionary = GameLoop2.last_result
	assert_eq(int(res.get("end_spawns", -1)), 0,
		"the teleport's report stands none of the %d bodies up" % owed)
	assert_eq(int(res.get("turns", -1)), 0, "and hands the board no turn either")
	_ui._end_resolve()
	_close_arrival_card()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# RIDE THE BUS DOES THE SAME. It moves the run and it used to do it by hand —
# `travel_to_game` set the phase back to SELECT and that was that — so a player
# halfway through a game could ride out of it for nothing at all: no goal-enemy
# following, no report, no game left uncredited. Every teleport pays the same
# fare now — and, since they are all teleports, every one of them is likewise
# free of the end-of-game spawn (the test above).
func test_riding_the_bus_mid_game_escapes_the_game_first() -> void:
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING)
	var played: GameData = _ui._chosen.get("game")
	assert_not_null(played)
	# The bus needs somewhere to go, or it says so and moves nobody — asserted
	# rather than skipped over, so this test is never quietly about nothing.
	var type_key: StringName = GameLoop2.game_type_key(played)
	var elsewhere: int = 0
	for g in Data.all_games():
		if g is GameData and g.id != GameState.current_game_id \
				and not GameLoop2.is_bashed(g.id) and GameLoop2.game_type_key(g) == type_key:
			elsewhere += 1
	assert_gt(elsewhere, 0, "there is another %s game to ride to" % type_key)
	var following: int = GameLoop2.stack.size()
	_ui.teleport_to_type(type_key)
	# Either it moved the run onto another game or the escape it paid for ended the
	# run; what it must not do is leave the game it walked out of standing in play.
	if not GameLoop2.run_over:
		assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING,
			"off the bus is ON the game it stops at")
		var landed_on: GameData = _ui._chosen.get("game")
		assert_not_null(landed_on)
		if landed_on != null:
			assert_ne(landed_on.id, played.id, "and it is a different game to the one left")
		assert_gte(GameLoop2.stack.size(), following,
			"and the old game's enemy came with you, the same as any other escape")
		assert_false(GameState.has_beaten_game(played.id), "an escape banks no beat")
		assert_false(RunGraph.is_off_map(GameState.current_game_id),
			"and the bus only stops at games that are ON the map")
	_ui._end_resolve()
	Page.leave_post_game(_ui)

# THE BUS RUNS ON THE ROADS. It used to draw from the whole 854-game catalogue,
# which is not what a bus is: everything off the run's connected component is a
# game this run cannot walk to, and landing there puts the player on a node with
# no edges — an empty offering whose only way on is another teleport. Transmute is
# the verb for reaching off-map games, and it reaches them from a slot that stays
# on the route.
func test_the_bus_only_stops_at_games_on_the_map() -> void:
	# Asserted over the whole catalogue rather than over one ride: the destination
	# is random, so a single trip proves nothing about the pool it came from.
	var off_map: Array = RunGraph.off_map_ids()
	assert_gt(off_map.size(), 0, "there are off-map games for it to have to skip")
	var type_key: StringName = &""
	for gid in off_map:
		var g: GameData = Data.get_game(gid)
		if g != null:
			type_key = GameLoop2.game_type_key(g)
			break
	assert_ne(type_key, &"", "and one of them has a type to ride to")
	# Ride to that type twenty times over. Every landing has to be on the map, and
	# the off-map game of the same type is never one of them.
	for _i in range(20):
		var before: StringName = GameState.current_game_id
		_ui.teleport_to_type(type_key)
		if GameLoop2.run_over:
			break
		assert_false(RunGraph.is_off_map(GameState.current_game_id),
			"the bus stopped on the map")
		if GameState.current_game_id != before:
			_ui._end_resolve()
			_close_arrival_card()
	Page.leave_post_game(_ui)

# Close the card an arrival raises, so the next thing a test does is not blocked
# behind it. Harmless when there is none.
func _close_arrival_card() -> void:
	if _ui._choice_modal != null and is_instance_valid(_ui._choice_modal):
		_ui._choice_modal._close()

# THE BRIEFING. A teleport commits you, so the one thing the player has lost is
# the screen they get when they choose a game for themselves — and being dropped
# straight onto a board with an enemy already on it, with no idea what game it
# even is, is the version of this that reads as a bug. So the card opens over it.
func test_an_arrival_opens_the_games_card_over_the_board() -> void:
	_pick_enemies(0)
	var played: GameData = _ui._chosen.get("game")
	var here: StringName = GameState.current_game_id
	_ui.loot_teleport({"kind": "teleport", "dir": "same", "spread": 2})
	# True however the teleport went, and asserted before the guard below so this
	# test always says something: the game walked out of is never credited.
	assert_false(GameState.has_beaten_game(played.id) if played != null else false,
		"the game left behind banks no beat")
	# The escape can end the run and the graph can have nowhere to put you; neither
	# is what this test is about, and both are covered elsewhere.
	if GameLoop2.run_over or GameState.current_game_id == here:
		return
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "committed to where you landed")
	var card: GameChoiceModal = _ui._choice_modal
	assert_not_null(card, "and the card is up over the board")
	if card == null:
		return
	var landed_on: GameData = _ui._chosen.get("game")
	assert_eq(card._choice.get("game"), landed_on, "showing the game you are now on")
	assert_true(bool(card._notes.get("arrival", false)),
		"in arrival mode — a briefing, not a question")
	assert_string_contains(String(card._notes.get("arrival_note", "")), "Teleported to",
		"and it says how you got here")
	# SAID ON THE SCREEN, not only in the notes: the banner is what distinguishes
	# this card from the one the offering opens, which is otherwise identical.
	var banner: String = ""
	for label in card.find_children("*", "Label", true, false):
		if String((label as Label).text).contains("teleported"):
			banner = String((label as Label).text)
	assert_string_contains(banner, "teleported here",
		"the card says outright that you were moved: %s" % banner)
	assert_string_contains(banner, "playing now",
		"and that this is the game you are now on")
	# Closing it is the whole of what it does. The commit already happened, so the
	# game is still in play on the other side of it.
	card._close()
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "closing the card changes nothing")
	assert_eq(_ui._chosen.get("game"), landed_on, "the same game is still in play")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# TWO TELEPORTS IN A ROW: a scroll can be read on the haul screen the first one
# leaves behind, with the first arrival's card still waiting under it. The card
# that is up is always the game the run is in (the test bot, 29 Dec 2026).
func test_a_second_teleport_replaces_the_first_ones_card() -> void:
	_pick_enemies(0)
	var places: Array = RunGraph.neighbors(GameState.current_game_id)
	places = places.filter(func(g): return StringName(g) != GameState.amulet_game_id)
	if places.is_empty():
		pending("nowhere but the Amulet next to this start")
		return
	var first := StringName(places[0])
	var second: StringName = GameState.current_game_id
	_ui.arrive_at_game(first, "Teleported to one place.")
	var old: GameChoiceModal = _ui._choice_modal
	assert_not_null(old, "the first arrival is announced")
	_ui.arrive_at_game(second, "Teleported to another.")
	assert_eq(GameState.current_game_id, second, "the run is at the second place")
	var card: GameChoiceModal = _ui._choice_modal
	assert_not_null(card, "and a card is up")
	assert_ne(card, old, "a new one")
	assert_eq((card._choice.get("game") as GameData).id, (_ui._chosen.get("game") as GameData).id,
		"for the game the run is now in")
	assert_eq(String(card._notes.get("arrival_note", "")), "Teleported to another.")
	await get_tree().process_frame
	assert_false(is_instance_valid(old), "the first card is gone from the screen")
	card._close()

# An arrival card has NO WAY BACK, because there is nowhere to go back to: the
# teleport already moved the run and already spawned what is waiting.
func test_the_arrival_card_offers_no_way_back() -> void:
	_pick_enemies(0)
	var here: StringName = GameState.current_game_id
	_ui.loot_teleport({"kind": "teleport", "dir": "same", "spread": 2})
	# Asserted before the guard so the test always says something (see above).
	assert_true(GameState.current_game_id != here or _ui._phase != OVERWORLD.Phase.PLAYING,
		"either the run moved or the game it was in was walked out of")
	if GameLoop2.run_over or GameState.current_game_id == here:
		return
	var card: GameChoiceModal = _ui._choice_modal
	assert_not_null(card)
	if card == null:
		return
	var labels: Array = []
	for btn in card.find_children("*", "Button", true, false):
		labels.append((btn as Button).text)
	assert_false(labels.has("Back"), "no Back button: %s" % str(labels))
	var plays: int = 0
	for label in labels:
		if String(label).begins_with("▶  Play "):
			plays += 1
	assert_eq(plays, 1, "one button, and it only takes the card down: %s" % str(labels))
	card._close()
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)
	Page.dismiss_event(_ui)

# The identification half, which the escape above does not change: both systems
# learn the piece before they ask the overworld for anything, so what the move
# does or doesn't do never decides whether the gamble paid off.
func test_a_teleport_piece_is_learned_before_the_overworld_is_asked() -> void:
	PillSystem.ensure_colors()
	PillSystem.unidentify(&"telepills")
	ScrollSystem.unidentify(&"scroll_of_teleportation")
	var pill: Dictionary = PillSystem.take_pill({"type": "pill", "id": &"telepills",
		"horse": false})
	assert_true(PillSystem.is_identified(&"telepills"), "the colour is learned")
	assert_false((pill.get("requests", []) as Array).is_empty(),
		"the move is ASKED for; it is the overworld that carries it out")

	var scroll: ScrollData = Data.get_scroll(&"scroll_of_teleportation")
	assert_not_null(scroll)
	if scroll != null:
		var read: Dictionary = ScrollSystem.read_scroll(scroll)
		assert_true(ScrollSystem.is_identified(&"scroll_of_teleportation"),
			"and so is the scroll, on exactly the same terms")
		assert_false((read.get("requests", []) as Array).is_empty(),
			"which asks for the same move through the same request")

# Every other scroll op lands mid-game where it stands, which is why the gate
# went: only a teleport needs the map, and it now buys its way onto one by
# escaping. If a new op is authored that cannot work here, it needs an answer of
# its own rather than the whole pack being locked again.
func test_only_a_teleport_among_the_scroll_ops_needs_the_map() -> void:
	var map_only := ["teleport"]
	var seen: Array = []
	for s in Data.all_scrolls():
		if not (s is ScrollData):
			continue
		for e in s.effect:
			if e is Dictionary:
				var op: String = String(e.get("op", ""))
				if not seen.has(op):
					seen.append(op)
	assert_gt(seen.size(), 1, "the roster uses several ops")
	for op in seen:
		if map_only.has(op):
			continue
		# identify_loot and remove_curse both land mid-game: both read the pack (a
		# curse is a card in it), and neither needs the map the way a teleport does.
		# enchant_weapon only reads the pack too.
		assert_true(op in ["apply_status", "apply_tile", "forget", "spawn_enemy",
			"identify_loot", "remove_curse", "stun_enemies", "enchant_weapon"],
			"%s is an op this rule has been thought about — a new one needs a "
			% op + "fizzle of its own if it cannot land mid-game")

# --- the controls row ------------------------------------------------------

func test_the_offering_offers_no_rate_button_after_a_report() -> void:
	# ★ Rate moved onto the card a game opens (GameChoiceModal); the controls row
	# over the offering is for the verbs that act on the offering.
	_pick_enemies(0)
	Page.report_beat(_ui)
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	_ui._render_controls()
	assert_false(Page.text_of(_ui._controls_row).contains("Rate"),
		"the offering row does not ask for a score")

func test_the_start_panel_empties_the_controls_row_for_good() -> void:
	# _refresh clears this row itself on the start panel rather than going through
	# _render_controls, so the guard is invalidated by hand there.
	_ui._render_controls()
	_ui._phase = _ui.Phase.START_SELECT
	_ui._refresh()
	assert_eq(_ui._controls_row.get_child_count(), 0, "nothing is offered to do yet")
	_ui._phase = _ui.Phase.SELECT
	_ui._render_controls()
	assert_true(true, "and the row can be filled again without a stale guard")

# --- loot on the floor (§8.2) ----------------------------------------------
#
# A body cleared while you are still playing leaves a piece of LOOT ON THE BOARD,
# on the square it fell in. What the page owes that is three things: draw it as
# itself, ask about it when it is clicked, and sweep whatever is left when the
# game is handed in. (The relics it used to leave are the reward screen's now —
# see the chest section below.)

func _floor_loot(cell: Vector2i, id: StringName = &"whatever") -> Vector2i:
	return GameLoop2.place_drop(cell, {"type": "scroll", "id": String(id), "rarity": "Common"})

# How many pieces of loot are waiting in the page's queue, across every batch.
func _loot_pieces() -> int:
	var n: int = 0
	for d in _ui._drop_queue:
		var loot = (d as Dictionary).get("loot")
		if loot is Array:
			n += (loot as Array).size()
		elif loot is Dictionary:
			n += 1
	return n

func test_loot_on_the_floor_is_drawn_as_a_draggable_token() -> void:
	_pick_solo(0)
	var at: Vector2i = _floor_loot(Vector2i(2, 1))
	_ui._board.refresh()
	var tokens: Array = _floor_tokens()
	assert_eq(tokens.size(), 1, "one piece on the floor, one thing to pick up")
	assert_true(GameLoop2.has_drop(at), "drawing it did not take it off the floor")
	var token: FloorLoot = tokens[0]
	assert_eq(token.cell, at, "and it knows which square it is lying on")
	assert_eq(token.mouse_default_cursor_shape, Control.CURSOR_DRAG,
		"the cursor says it is a thing you pick up")

# The tokens the board has drawn on the floor, in tree order.
func _floor_tokens() -> Array:
	var out: Array = []
	for c in _ui._board._ground_layer.get_children():
		if c is FloorLoot:
			out.append(c)
	return out

# The payload a floor token hands over when it is dragged, without an OS mouse to
# move: _get_drag_data is called directly, exactly as the pack's own drag tests do.
func _grab(token: FloorLoot) -> Dictionary:
	var data = token._get_drag_data(Vector2.ZERO)
	return data if data is Dictionary else {}

func test_the_token_wears_the_loot_s_own_art() -> void:
	# The whole point of the floor paying loot rather than a relic: a scroll can be
	# drawn as the picture it is, where a chest could only ever be a glyph standing
	# in for an offer the board was not allowed to show (§8.2).
	#
	# ROLLED, so it is whichever kind came up — and the assertion is against
	# `art_texture(entry, false)`, the FLOOR side, rather than against the pack's.
	# Those are the same picture for three of the four kinds and deliberately
	# different for a CARD, which lies there face down showing its deck's icon
	# (docs/cards-design.md §3). Asserting the pack's picture here made this test
	# fail on about one run in four, on the roll rather than on anything the board
	# did — and it is the FLOOR's draw this test is about.
	_pick_solo(0)
	var entry: Dictionary = GameState.roll_loot_entry("loot")
	if entry.is_empty() or LootSystem.art_texture(entry, false) == null:
		# No art shipped for what came up — the glyph fallback is the correct draw,
		# and the assertion below is what this test is really about either way.
		assert_true(true, "nothing to draw it with")
		return
	var at: Vector2i = GameLoop2.place_drop(Vector2i(2, 1), entry)
	_ui._board.refresh()
	var token: FloorLoot = null
	for c in _ui._board._ground_layer.get_children():
		if c is FloorLoot:
			token = c
	assert_not_null(token, "the piece is on the board")
	if token == null:
		return
	var art: TextureRect = null
	for c in token.get_children():
		if c is TextureRect:
			art = c
	assert_not_null(art, "the piece is drawn as itself")
	if art != null:
		assert_eq(art.texture, LootSystem.art_texture(GameLoop2.drop_at(at)["loot"], false),
			"with the picture the floor draws it with")

func test_a_card_on_the_floor_wears_its_deck_and_the_pack_wears_its_face() -> void:
	# The one kind whose floor picture is NOT its pack picture, asserted on the
	# board rather than in LootSystem (docs/cards-design.md §3): the token is where
	# the mask either happens or does not.
	_pick_solo(0)
	var entry := {"type": "card", "id": &"xiv_temperance", "rarity": "Common"}
	var at: Vector2i = GameLoop2.place_drop(Vector2i(2, 1), entry)
	_ui._board.refresh()
	var token: FloorLoot = null
	for c in _ui._board._ground_layer.get_children():
		if c is FloorLoot:
			token = c
	assert_not_null(token, "the card is on the board")
	if token == null:
		return
	var art: TextureRect = null
	for c in token.get_children():
		if c is TextureRect:
			art = c
	assert_not_null(art)
	if art == null:
		return
	assert_eq(art.texture, LootSystem.art_texture(entry, false), "the deck's icon")
	assert_ne(art.texture, LootSystem.art_texture(entry, true),
		"which is not the face the pack draws")
	# And the hover keeps the same secret the token does.
	var card: Dictionary = _ui._board.drop_hover(at)
	assert_eq(String(card.get("title", "")), "Major Arcana",
		"the floor names the deck, not the card")

# A SCROLL, deliberately named rather than rolled: three of the four kinds keep no
# secret on the floor, and this is the test for that half. The card's half is the
# test directly above.
# A HOVER CARD'S THUMBNAIL OBEYS THE SAME CRISP RULE AS EVERY OTHER SURFACE.
# `HoverCard` built its TextureRect by hand and skipped `UITheme.apply_crisp`, so
# it was the one place in the game where art drawn LARGER than its own pixels got
# linear filtering and turned to mush. Pills and potions were quietly wearing it;
# the card faces (14x18 in a 44px box, a 2.9x upscale) are where it became
# impossible to miss.
#
# Asserted over every kind, because the rule is not about cards — it is about any
# small art the hover blows up.
func test_a_hover_thumbnail_is_drawn_crisp_when_it_is_blown_up() -> void:
	var entries: Array = [
		{"type": "card", "id": &"xiv_temperance", "rarity": "Common"},
		PillSystem.roll_pill_loot(),
		PotionSystem.roll_potion_loot(),
		GameState.roll_loot_entry("scroll"),
	]
	var checked: int = 0
	for entry in entries:
		if not (entry is Dictionary) or (entry as Dictionary).is_empty():
			continue
		var art: Texture2D = LootSystem.art_texture(entry)
		if art == null:
			continue
		var box: Control = HoverCard.build(LootSystem.hover_card(entry))
		var tex: TextureRect = _first_texture_rect(box)
		assert_not_null(tex, "the hover draws the piece")
		if tex == null:
			box.free()
			continue
		var blown_up: bool = art.get_width() < int(HoverCard.ART) 			or art.get_height() < int(HoverCard.ART)
		if blown_up:
			assert_eq(tex.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST,
				"%s is %dx%d in a %d box — nearest, or it smears"
				% [entry.get("id", ""), art.get_width(), art.get_height(), int(HoverCard.ART)])
			checked += 1
		box.free()
	assert_gt(checked, 0, "at least one kind ships art small enough to be blown up")

func _first_texture_rect(node: Node) -> TextureRect:
	for child in node.get_children():
		if child is TextureRect:
			return child
		var found: TextureRect = _first_texture_rect(child)
		if found != null:
			return found
	return null

func test_the_floor_card_is_the_same_card_the_pack_shows() -> void:
	_pick_solo(0)
	var entry := {"type": "scroll", "id": "whatever", "rarity": "Common"}
	var at: Vector2i = GameLoop2.place_drop(Vector2i(2, 1), entry)
	var card: Dictionary = _ui._board.drop_hover(at)
	assert_eq(String(card.get("title", "")), LootSystem.display_name(entry),
		"a piece of loot has no secret the board has to keep")
	var lines: String = "\n".join(card.get("lines", []) as Array)
	assert_true(lines.contains("pick it up"), "it says what the click does")
	assert_true(lines.contains("haul screen"), "and what leaving it there costs")
	assert_true(String(card.get("subtitle", "")).contains("column"),
		"plus the one thing only a piece on a battlefield knows: where it is")
	assert_eq(_ui._board.drop_hover(Vector2i(4, 3)), {}, "bare ground says nothing")

# --- picking a piece up is a DRAG (§8.2) -----------------------------------
#
# No modal, no click: the token is a handle, the pack appears beside the board
# while a piece is in the air, and letting go is the whole of the answer.

func test_the_grab_carries_the_piece_and_the_square_it_came_off() -> void:
	_pick_solo(0)
	var at: Vector2i = _floor_loot(Vector2i(2, 1), &"grabbed")
	_ui._board.refresh()
	var data: Dictionary = _grab(_floor_tokens()[0])
	assert_eq(String(data.get("kind", "")), "loot_take",
		"the pack's own payload, so every rule about taking loot stays in one place")
	assert_eq(data.get("floor"), at, "plus the square, which only a floor take has")
	assert_eq(String((data.get("entry", {}) as Dictionary).get("id", "")), "grabbed")
	assert_true(GameLoop2.has_drop(at), "picking it up has not moved it yet")

func test_the_pack_appears_while_a_floor_piece_is_in_the_air() -> void:
	_pick_solo(0)
	_floor_loot(Vector2i(2, 1))
	assert_null(_ui._drag_pack, "nothing on screen while nothing is being carried")
	_ui._notification(Control.NOTIFICATION_DRAG_END)
	# The page reads the live payload off the viewport, which a test has no way to
	# put there — so the two halves are checked separately: the mount itself here,
	# and the payload gate in the test below.
	_ui._mount_drag_pack()
	assert_not_null(_ui._drag_pack, "the pack is beside the board")
	assert_not_null(_ui._drag_pack.grid, "with the same 3x3 every loot surface draws")
	assert_true(_ui._drag_pack.grid.allow_floor_take)
	assert_false(_ui._drag_pack.grid.show_use,
		"and no Use buttons, since nothing can be clicked with the mouse down")
	_ui._notification(Control.NOTIFICATION_DRAG_END)
	assert_null(_ui._drag_pack, "letting go takes it away again")

func test_the_pack_does_not_appear_for_a_drag_that_is_not_off_the_floor() -> void:
	# Rearranging inside the loot window already has a pack in front of it.
	_pick_solo(0)
	_ui._notification(Control.NOTIFICATION_DRAG_BEGIN)
	assert_null(_ui._drag_pack,
		"a drag with no floor square behind it summons nothing")

func test_the_pack_sits_to_the_left_of_the_board() -> void:
	_pick_solo(0)
	_floor_loot(Vector2i(2, 1))
	_ui._mount_drag_pack()
	await wait_frames(2)
	_ui._place_drag_pack()
	var pack: Rect2 = _ui._drag_pack.get_global_rect()
	var board: Rect2 = _ui._stage_panel.get_global_rect()
	assert_lte(pack.position.x + pack.size.x, board.position.x + 1.0,
		"it ends where the board begins, so it covers no square the drag needs")
	_ui._notification(Control.NOTIFICATION_DRAG_END)

# THE PIECE IN YOUR HAND IS DRAWN ON TOP OF THE PACK IT IS BEING CARRIED INTO.
# Godot parents the drag preview to the page and moves it to the front of the
# page's children — and then DRAG_BEGIN reaches the page, which hangs the pack off
# that same node, AFTER it. Child order is draw order, so the cell following the
# cursor disappeared under the panel it was aimed at. The preview outranks it by
# z_index instead, which no later sibling can undo.
func test_the_piece_being_dragged_draws_over_the_pack_that_arrives_for_it() -> void:
	_pick_solo(0)
	_floor_loot(Vector2i(2, 1))
	_ui._mount_drag_pack()
	var preview: Control = LootGrid.preview_cell({"type": "scroll", "id": &"scroll_of_teleportation"})
	assert_gt(preview.z_index, _ui._drag_pack.z_index,
		"the thing following the cursor is the thing on top")
	preview.free()
	_ui._notification(Control.NOTIFICATION_DRAG_END)

func test_dropping_a_piece_in_a_free_slot_takes_it() -> void:
	_pick_solo(0)
	GameState.loot_items.clear()
	var at: Vector2i = _floor_loot(Vector2i(2, 1), &"taken")
	var entry: Dictionary = _ui._floor_loot(GameLoop2.drop_at(at))
	_ui.take_floor_loot(entry, 0, at)
	assert_eq(GameState.loot_items.size(), 1, "it is in the pack")
	assert_eq(String(GameState.loot_items[0].get("id", "")), "taken")
	assert_eq(int(GameState.loot_items[0].get("pack_slot", -1)), 0,
		"in the slot it was dropped on, not at the end of the array")
	assert_false(GameLoop2.has_drop(at), "and off the board")

func test_dropping_a_piece_on_a_carried_one_trades_them() -> void:
	_pick_solo(0)
	GameState.loot_items.clear()
	GameState.take_loot_entry({"type": "scroll", "id": "carried", "rarity": "Common"})
	var at: Vector2i = _floor_loot(Vector2i(2, 1), &"incoming")
	var entry: Dictionary = _ui._floor_loot(GameLoop2.drop_at(at))
	var slot: int = int(GameState.loot_items[0].get("pack_slot", 0))
	_ui.take_floor_loot(entry, slot, at)
	assert_eq(GameState.loot_items.size(), 1, "the pack's count did not move")
	assert_eq(String(GameState.loot_items[0].get("id", "")), "incoming",
		"the new piece is carried")
	assert_true(GameLoop2.has_drop(at), "and the square is not left empty")
	assert_eq(String((GameLoop2.drop_at(at)["loot"] as Dictionary).get("id", "")),
		"carried", "the piece it displaced is lying where the new one came from")

func test_a_full_pack_is_a_trade_rather_than_a_wall() -> void:
	_pick_solo(0)
	GameState.loot_items.clear()
	for i in range(GameState.loot_capacity()):
		GameState.take_loot_entry({"type": "scroll", "id": "held%d" % i, "rarity": "Common"})
	assert_true(GameState.loot_is_full())
	var at: Vector2i = _floor_loot(Vector2i(2, 1), &"incoming")
	var entry: Dictionary = _ui._floor_loot(GameLoop2.drop_at(at))
	_ui.take_floor_loot(entry, 0, at)
	assert_eq(GameState.loot_items.size(), GameState.loot_capacity(),
		"still full, and no piece conjured or destroyed")
	assert_eq(String(GameState.loot_items[int(GameState.loot_layout()[0])].get("id", "")),
		"incoming", "the new piece took the slot it was dropped on")
	assert_true(GameLoop2.has_drop(at), "and what it evicted is on the board")

func test_a_grab_from_a_square_that_has_been_swept_takes_nothing() -> void:
	_pick_solo(0)
	GameState.loot_items.clear()
	var at: Vector2i = _floor_loot(Vector2i(2, 1), &"stale")
	var entry: Dictionary = _ui._floor_loot(GameLoop2.drop_at(at))
	GameLoop2.take_drop(at)
	_ui.take_floor_loot(entry, 0, at)
	assert_eq(GameState.loot_items.size(), 0,
		"a payload whose square went out from under it mints nothing")

func test_binning_a_floor_piece_asks_first() -> void:
	_pick_solo(0)
	var at: Vector2i = _floor_loot(Vector2i(2, 1), &"doomed")
	_ui.bin_floor_loot(at)
	await wait_frames(2)
	assert_true(GameLoop2.has_drop(at),
		"nothing is destroyed on the strength of a drag alone")
	var panel: ConfirmPanel = _find_confirm(_ui)
	assert_not_null(panel, "it asks — this is the one gesture that gives nothing back")
	if panel == null:
		return
	panel._on_ok.call()
	assert_false(GameLoop2.has_drop(at), "and on Yes the square is bare")
	panel.dismiss()

func test_reporting_the_game_puts_the_floor_on_the_rewards_table() -> void:
	# The owner, 12 Nov 2026: "make sure loot on the ground shows up on the table at
	# the rewards screen… and if the player doesn't take it there, it goes away".
	# (From 28 Oct until then the floor outlived the report and was only reachable
	# through the screen's Combat button.)
	_pick_solo(0)
	_ui._drop_queue.clear()
	_floor_loot(Vector2i(2, 1), &"one")
	_floor_loot(Vector2i(3, 0), &"two")
	Page.report_beat(_ui)
	_ui._end_resolve()
	if _ui._post_screen == null:
		pending("this report opened no rewards screen")
		return
	var ids: Array = []
	for entry in _ui._post_screen._loot:
		ids.append(String((entry as Dictionary).get("id", "")))
	assert_true(ids.has("one") and ids.has("two"),
		"what was on the ground is on the table: %s" % str(ids))
	assert_true(GameLoop2.drop_cells().is_empty(), "and no longer on the ground")
	var pieces: int = GameState.loot_items.size()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)
	assert_eq(GameState.loot_items.size(), pieces, "left on the table, it went nowhere")
	assert_true(GameLoop2.drop_cells().is_empty(), "not back onto the floor either")
	assert_true(_ui._drop_queue.is_empty(), "nor into a later screen")

func test_a_piece_put_down_is_off_the_player_and_not_destroyed() -> void:
	_pick_solo(0)
	GameState.loot_items.clear()
	var binned: int = GameState.destroyed_loot.size()
	GameState.take_loot_entry({"type": "scroll", "id": "set_down", "rarity": "Common"})
	var cell := Vector2i(GameLoop2.grid_cols(), 0)
	for row in GameLoop2.grid_rows():
		if BattlefieldView.is_free_floor(Vector2i(GameLoop2.grid_cols(), row)):
			cell = Vector2i(GameLoop2.grid_cols(), row)
			break
	if not BattlefieldView.is_free_floor(cell):
		pending("no free square on the back column to put a piece down on")
		return
	_ui.put_loot_down(0, cell)
	assert_eq(GameState.loot_items.size(), 0, "out of the pack, so nothing reads it as carried")
	assert_true(GameLoop2.has_drop(cell), "lying on the square it was let go on")
	assert_eq(String((GameLoop2.drop_at(cell)["loot"] as Dictionary).get("id", "")),
		"set_down")
	assert_false((GameLoop2.drop_at(cell)["loot"] as Dictionary).has("pack_slot"),
		"with no memory of where it sat in the pack")
	assert_eq(GameState.destroyed_loot.size(), binned,
		"and putting a piece down is not destroying it")
	_ui.take_floor_loot(_ui._floor_loot(GameLoop2.drop_at(cell)), 0, cell)
	assert_eq(GameState.loot_items.size(), 1, "it can be picked back up")

# LET GO ANYWHERE OUTSIDE THE PACK, IT GOES ON THE GROUND (the owner, 15 Nov 2026),
# the Action start's weapon included — a big piece, which is the case asked about.
func test_a_weapon_dragged_out_of_the_pack_and_let_go_lands_on_the_ground() -> void:
	_pick_solo(0)
	GameState.loot_items.clear()
	GameLoop2.drops.clear()
	var w: Dictionary = GameState.add_weapon_loot(Data.all_weapons()[0].id)
	var index: int = GameState.loot_items.find(w)
	assert_gt(index, -1, "the weapon is carried")
	# Let go off every pack and off the board's squares: the top-left of the screen.
	_ui.release_pack_drag({"kind": "loot_move", "index": index, "from": 0}, Vector2(2, 2))
	assert_false(GameState.loot_items.any(func(e): return is_same(e, w)), "out of the pack")
	var landed: bool = false
	for cell in GameLoop2.drop_cells():
		landed = landed or String((GameLoop2.drop_at(cell)["loot"] as Dictionary).get("id", "")) \
			== String(w["id"])
	assert_true(landed, "and lying on the ground")

func test_a_piece_let_go_over_the_pack_stays_in_it() -> void:
	_pick_solo(0)
	GameState.loot_items.clear()
	GameState.take_loot_entry({"type": "scroll", "id": "keep", "rarity": "Common"})
	_ui._loot_window.open = true
	_ui.refresh_loot_window()
	await wait_frames(2)
	var grid: Control = null
	for g in _ui.find_children("*", "LootGrid", true, false):
		if (g as Control).is_visible_in_tree():
			grid = g
	if grid == null:
		pending("no pack grid on screen")
		return
	_ui.release_pack_drag({"kind": "loot_move", "index": 0, "from": 0},
		grid.get_global_rect().get_center())
	assert_eq(GameState.loot_items.size(), 1, "a missed swap is not a throw-away")

func test_the_board_takes_only_a_pack_piece_on_bare_ground() -> void:
	_pick_solo(0)
	var board: BattlefieldView = _ui._board
	var free := Vector2i(-1, -1)
	for col in range(GameLoop2.grid_cols(), 0, -1):
		for row in GameLoop2.grid_rows():
			if BattlefieldView.is_free_floor(Vector2i(col, row)):
				free = Vector2i(col, row)
				break
		if free.x > 0:
			break
	if free.x < 0:
		pending("no bare square on this board")
		return
	var at: Vector2 = board._cell_pos(free.y, free.x) + Vector2(board._cell, board._cell) * 0.5
	assert_eq(board.cell_at(at), free, "the position maps back to its square")
	var move := {"kind": "loot_move", "index": 0, "from": 0}
	assert_true(board._can_put_down(at, move), "a pack piece may be put down there")
	assert_false(board._can_put_down(at, {"kind": "loot_take", "entry": {}, "floor": free}),
		"a piece off the floor is already on it")
	assert_false(board._can_put_down(at, {"kind": "bag_move", "bag": 0}),
		"and a bag is the pack's shape, not something in it")
	GameLoop2.place_drop(free, {"type": "scroll", "id": "here", "rarity": "Common"})
	assert_false(board._can_put_down(at, move), "nor on a square something already lies on")
	GameLoop2.take_drop(free)

func test_a_defeated_body_leaves_loot_where_it_fell() -> void:
	_pick_solo(0)
	_ui._drop_queue.clear()
	GameLoop2.drops.clear()
	var landed: Dictionary = GameLoop2.arrival()
	if landed.is_empty():
		pending("the run did not reach this case (landed.is_empty())")
		return
	var cell := Vector2i(int(landed.get("col", 2)), int(landed.get("row", 0)))
	_ui._on_enemy_defeated(landed.get("enemy"), cell)
	assert_eq(GameLoop2.drop_cells().size(), 1, "one body, one piece of loot")
	var held: Dictionary = GameLoop2.drop_at(GameLoop2.drop_cells()[0])
	assert_true((held.get("loot", {}) as Dictionary).has("type"),
		"and what it left is a piece of loot, not a chest of relics")

func test_a_body_that_fell_off_the_board_sends_its_loot_to_the_haul_screen() -> void:
	# Still true: a body with no square never put anything on the floor, so its
	# piece goes straight to the screen the game ends on.
	_pick_solo(0)
	_ui._drop_queue.clear()
	var landed: Dictionary = GameLoop2.arrival()
	if landed.is_empty():
		pending("the run did not reach this case (landed.is_empty())")
		return
	_ui._on_enemy_defeated(landed.get("enemy"), GameLoop2.OFF_FIELD)
	assert_eq(_loot_pieces(), 1, "nowhere to lay it, so it goes where unclaimed loot goes")

# --- the chest the report pays (§8.2) --------------------------------------
#
# The relics moved off the floor and onto the screen the game ends on, scaled by
# how much was killed and how hard it was — and paid only for a game you beat.

func test_beating_a_game_pays_a_chest_scaled_by_what_you_killed() -> void:
	_pick_solo(0)
	_ui._drop_queue.clear()
	# ON A PLAIN GAME. Path rifts are dealt onto the start routes, and a rift game
	# doubles the win's own point (claim_chests): 2 + 2 is a Huge chest of 5, the
	# rule working, on the one run in a few whose first game was a rift.
	if RunGraph.is_rift_game(GameState.current_game_id):
		GameState.current_game_id = &""
	GameLoop2.chest_points = 2      # one Medium body's worth
	GameLoop2.boss_chests.clear()
	_ui._queue_report_chests(true)
	assert_eq(_item_drops(), 1, "one chest, not one per body")
	var offer: Array = (_ui._drop_queue[0] as Dictionary).get("items", [])
	assert_eq(offer.size(), int(Data.CHEST_SIZE_CHOICES[Data.ChestSize.LARGE]),
		"1 for the win + 2 for the body is a Large chest")
	_ui._drop_queue.clear()

func test_a_heavy_evening_splits_into_a_second_chest() -> void:
	_pick_solo(0)
	_ui._drop_queue.clear()
	GameLoop2.chest_points = 9      # + 1 for the win = 10
	GameLoop2.boss_chests.clear()
	_ui._queue_report_chests(true)
	assert_eq(_item_drops(), 3, "two Huge chests and a Medium, rather than one off the ladder")
	_ui._drop_queue.clear()

func test_a_game_you_did_not_beat_pays_no_chest() -> void:
	_pick_solo(0)
	_ui._drop_queue.clear()
	GameLoop2.chest_points = 6
	GameLoop2.boss_chests.clear()
	_ui._queue_report_chests(false)
	assert_eq(_item_drops(), 0, "the kills keep their loot; the chest is what winning buys")
	assert_eq(GameLoop2.chest_points, 0, "and the pool does not carry into the next game")

func test_a_boss_chest_is_paid_either_way_and_stays_a_chest_of_its_own() -> void:
	_pick_solo(0)
	_ui._drop_queue.clear()
	GameLoop2.chest_points = 3
	GameLoop2.boss_chests = [1]
	_ui._queue_report_chests(false)
	assert_eq(_item_drops(), 1, "the boss's chest, and only it")
	var offer: Array = (_ui._drop_queue[0] as Dictionary).get("items", [])
	assert_eq(offer.size(), int(Data.CHEST_SIZE_CHOICES[Data.ChestSize.SMALL]),
		"worth its own point rather than the kill pool's")
	_ui._drop_queue.clear()

func test_the_report_s_chests_reach_the_haul_screen() -> void:
	_pick_solo(0)
	_ui._drop_queue.clear()
	Page.report_beat(_ui)
	_ui._end_resolve()
	assert_not_null(_ui._post_screen)
	if _ui._post_screen != null:
		assert_gt(_ui._post_screen.chests_waiting(), 0,
			"a beaten game arrives with at least the Small chest the win is worth")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# --- a tick is a confirm, and a confirm resolves NOW (§2.1) -----------------
#
# The report used to be the only moment anything on the checklist could happen.
# Every box asks once now, and Yes resolves it on the spot — mid-game, with the
# board still standing and the evening still going.

func _confirm_panel() -> Node:
	return _ui.get_node_or_null("Confirm")

func test_ticking_a_goal_asks_before_it_does_anything() -> void:
	_pick_solo(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var standing: int = GameLoop2.stack_size()
	var check: CheckBox = _ui._fulfil_checks[0]["check"]
	check.button_pressed = true
	assert_not_null(_confirm_panel(), "the click raises the question")
	assert_eq(GameLoop2.stack_size(), standing, "and nothing has happened yet")
	_say_no(_ui)
	assert_false(check.button_pressed, "No puts the box back")
	assert_false(check.disabled, "and leaves the row askable again")
	assert_eq(GameLoop2.stack_size(), standing, "with the board untouched")

func test_confirming_a_goal_kills_the_enemy_there_and_then() -> void:
	_pick_solo(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var inst: int = int(_ui._fulfil_checks[0]["instance"])
	var check: CheckBox = _ui._fulfil_checks[0]["check"]
	_one_hit(inst)
	_tick(check)
	assert_true(GameLoop2.entry_for(inst).is_empty(),
		"the body came off the board while the game is still being played")
	assert_true(GameLoop2.cleared_this_game.has(inst), "and the loop knows whose kill it was")
	assert_false(GameLoop2.drop_cells().is_empty(),
		"its loot is on the floor to go and pick up (§8.2)")

# THE CONFIRM SAYS WHOSE GOAL IT IS (the owner, 19 Dec 2026): under the title,
# the body's face, its name and the goal being claimed.
func test_the_goal_confirm_names_the_enemy_and_its_goal() -> void:
	_pick_solo(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var inst: int = int(_ui._fulfil_checks[0]["instance"])
	var entry: Dictionary = GameLoop2.entry_for(inst)
	var check: CheckBox = _ui._fulfil_checks[0]["check"]
	check.button_pressed = true
	var confirm: Node = _ui.get_node_or_null("Confirm")
	assert_not_null(confirm, "the tick asks")
	if confirm == null:
		return
	var subject: Node = confirm.find_child("ConfirmSubject", true, false)
	assert_not_null(subject, "and says what it is asking about")
	if subject == null:
		return
	assert_eq((subject.find_child("Who", true, false) as Label).text, GameLoop2.entry_name(entry))
	assert_eq((subject.find_child("Goal", true, false) as Label).text, GameLoop2.entry_goal(entry))
	assert_eq(subject.find_children("*", "TextureRect", true, false).size(), 1, "with its picture")
	_say_no(_ui)

# ASKED TWICE. A No takes the popup away with everything mounted in it; the face
# and the goal were built once with the row, so the second tick handed the popup a
# freed node and got a bare "Are you sure?" about nothing, and an engine error with
# it (29 Dec 2026, found behind the bot's orphan count).
func test_a_goal_can_be_asked_about_again_after_a_no() -> void:
	_pick_solo(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var check: CheckBox = _ui._fulfil_checks[0]["check"]
	for i in 3:
		check.button_pressed = true
		var confirm: Node = _confirm_panel()
		assert_not_null(confirm, "tick %d asks" % (i + 1))
		if confirm == null:
			return
		assert_not_null(confirm.find_child("ConfirmSubject", true, false),
			"and says what it is asking about, every time")
		_say_no(_ui)
		await wait_process_frames(2)
		assert_false(check.button_pressed, "No puts the box back")

# …and a row nobody ticks builds nothing for a popup nobody saw: every repaint of
# the checklist left one subject a row behind for good, ~3,000 nodes in a run.
func test_a_repaint_of_the_checklist_leaves_no_confirm_subjects_behind() -> void:
	_pick_solo(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var before: Array = Node.get_orphan_node_ids()
	for i in 3:
		_ui._populate_play_panel()
		await wait_process_frames(2)
	var left: Array = []
	for id in Node.get_orphan_node_ids():
		var node: Object = instance_from_id(id)
		if not before.has(id) and node is Node and String((node as Node).name) == "ConfirmSubject":
			left.append(id)
	assert_eq(left, [], "nothing is built until it is asked for")

func test_the_report_does_not_hit_a_body_twice_for_one_goal() -> void:
	_pick_solo(0)
	# THE BAND RESTARTS, so the end-of-game spawn cannot be the every-third
	# CAPSTONE (§19.6): that boss lands on top of the road's bodies and is not
	# counted in `end_spawns`, so it read as one body too many.
	GameState.spawn_events = 0
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	_tick(_ui._fulfil_checks[0]["check"])
	await wait_frames(2)
	assert_true(_ui._ticked_fulfilments().is_empty(),
		"a resolved row is not a claim the report can spend again")
	var standing: int = GameLoop2.stack_size()
	_ui.report(false)
	# Less what the ROAD stood up as the game ended (§19.5, `end_spawns`): a lost
	# game can walk bodies on, and those are not a body the report hit twice.
	var walked: int = int(GameLoop2.last_result.get("end_spawns", 0))
	assert_lte(GameLoop2.stack_size() - walked, standing,
		"and the report hit nothing that was already down")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

func test_a_goal_answered_mid_game_still_engages_the_body_that_survived_it() -> void:
	# An Alien-Baby-buffed body needs two clears, so one leaves it standing — and a
	# body whose goal you engaged holds its fire for the WHOLE game, whichever end
	# of the game you engaged it at.
	_pick_solo(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var inst: int = int(_ui._fulfil_checks[0]["instance"])
	var entry: Dictionary = GameLoop2.entry_for(inst)
	if entry.is_empty():
		pending("nothing arrived on the board this game")
		return
	entry["health"] = 2
	entry["col"] = 1                       # in reach, so a turn would be a swing
	_tick(_ui._fulfil_checks[0]["check"])
	assert_false(GameLoop2.entry_for(inst).is_empty(), "it took the hit and lived")
	GameState.max_hp = 40
	GameState.hp = 40
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameLoop2.attempt_turn()
	assert_eq(GameState.hp, 40, "and held its fire — its goal was engaged this game")

# --- the "Completed Game" confirm and its winning-run review -----------------
#
# Pressing the button raises a confirm carrying the winning-run rows again, with
# the box the player has been ticking all game and a notes field beside each. It
# is where those rows are last askable, which is the whole argument for it.

# The review's own checkboxes, in build order.
func _review_boxes(panel) -> Array:
	var out: Array = []
	if panel == null or not is_instance_valid(panel):
		return out
	for node in panel.find_children("*", "CheckBox", true, false):
		out.append(node)
	return out

func _review_notes_fields(panel) -> Array:
	var out: Array = []
	if panel == null or not is_instance_valid(panel):
		return out
	for node in panel.find_children("*", "TextEdit", true, false):
		out.append(node)
	return out

func test_completed_game_asks_before_it_reports() -> void:
	_reboot(&"zoe")
	_pick_enemies(0)
	var played: int = GameState.games_played
	_ui.confirm_completed_game()
	assert_not_null(_ui.get_node_or_null("Confirm"),
		"the button raises a question rather than reporting on the press")
	assert_eq(GameState.games_played, played, "and nothing has been reported yet")
	_say_no(_ui)
	assert_eq(GameState.games_played, played, "a No reports nothing at all")
	assert_eq(_ui._phase, _ui.Phase.PLAYING, "the game is still in play")

func test_the_confirm_carries_the_winning_run_rows_and_their_notes() -> void:
	_reboot(&"zoe")
	GameState.apply_status(&"strength", 1)
	_pick_enemies(0)
	_ui.confirm_completed_game()
	var panel = _ui.get_node_or_null("Confirm")
	assert_not_null(panel)
	if panel == null:
		return
	var boxes: Array = _review_boxes(panel)
	# One per winning-run row: the status goal and Zoe's level-up.
	assert_eq(boxes.size(), _ui._checklist.winning_rows.size(),
		"every winning-run row is on the panel and nothing else is")
	assert_gte(boxes.size(), 2, "the status goal and the level-up are both there")
	assert_eq(_review_notes_fields(panel).size(), boxes.size(),
		"and each one has a note beside it")
	_say_no(_ui)

# THE BOXES ARE MIRRORS. Ticking one on the panel ticks the row behind it, which
# is what the report actually reads — so what the player leaves ticked here is
# what goes in with the game.
func test_the_review_box_writes_through_to_the_checklist_row() -> void:
	_reboot(&"zoe")
	_pick_enemies(0)
	assert_not_null(_ui._levelup_check)
	if _ui._levelup_check == null:
		return
	assert_false(_ui._levelup_check.button_pressed, "it opens unticked")
	_ui.confirm_completed_game()
	var panel = _ui.get_node_or_null("Confirm")
	var boxes: Array = _review_boxes(panel)
	assert_false(boxes.is_empty())
	if boxes.is_empty():
		return
	(boxes[0] as CheckBox).button_pressed = true
	assert_true(_ui._levelup_check.button_pressed,
		"the row behind the panel is what was ticked")
	assert_true(GameLoop2.row_armed("levelup"), "and the loop is holding it")
	(boxes[0] as CheckBox).button_pressed = false
	assert_false(GameLoop2.row_armed("levelup"), "unticking it disarms it, both ways")
	_say_no(_ui)

# …and the row it opens with is the row as the player left it, so a box ticked on
# the checklist an hour ago is already ticked when the panel comes up.
func test_the_review_opens_showing_what_is_already_ticked() -> void:
	_reboot(&"zoe")
	_pick_enemies(0)
	_tick(_ui._levelup_check)
	_ui.confirm_completed_game()
	var boxes: Array = _review_boxes(_ui.get_node_or_null("Confirm"))
	assert_false(boxes.is_empty())
	if boxes.is_empty():
		return
	assert_true((boxes[0] as CheckBox).button_pressed,
		"the panel shows the tick the player already made")
	_say_no(_ui)

# THE NOTE IS SAVED ON YES AND THROWN AWAY ON NO, exactly as the enemy rows'
# note was when it rode their own confirm.
func test_the_review_note_is_written_on_yes() -> void:
	_reboot(&"zoe")
	_pick_enemies(0)
	var game: GameData = _ui._chosen.get("game")
	assert_not_null(game)
	if game == null:
		return
	GameStats.clear_level_up_note(game.id, GameState.character_id)
	_ui.confirm_completed_game()
	var fields: Array = _review_notes_fields(_ui.get_node_or_null("Confirm"))
	assert_false(fields.is_empty())
	if fields.is_empty():
		return
	(fields[0] as TextEdit).text = "beat it on the third try"
	_say_yes(_ui)
	assert_eq(GameStats.level_up_note(game.id, GameState.character_id),
		"beat it on the third try", "the note went in with the report")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

func test_the_review_note_is_dropped_on_no() -> void:
	_reboot(&"zoe")
	_pick_enemies(0)
	var game: GameData = _ui._chosen.get("game")
	if game == null:
		pending("the run did not reach a game to ask about")
		return
	# From a clean slate: GameStats outlives one test, and the Yes case above may
	# have written this very pair.
	GameStats.clear_level_up_note(game.id, GameState.character_id)
	_ui.confirm_completed_game()
	var fields: Array = _review_notes_fields(_ui.get_node_or_null("Confirm"))
	if fields.is_empty():
		pending("the run did not reach this case (fields.is_empty())")
		return
	(fields[0] as TextEdit).text = "typed and thought better of"
	_say_no(_ui)
	assert_eq(GameStats.level_up_note(game.id, GameState.character_id), "",
		"a No throws the note away with the panel")

# THE REVIEW LEADS EACH ROW WITH THE SAME PICTURE THE LIST BEHIND IT DOES: the
# status's own symbol for a standing status goal, the character's icon for the
# level-up. This is the last screen before the claim is irreversible, and it was
# the one place they were dropped — a row reading "Bloodlust ×3 — …" here looked
# like a different row from the one carrying the Bloodlust symbol behind it.
func test_the_review_rows_carry_the_pictures_their_checklist_rows_do() -> void:
	_reboot(&"isaac")                     # Isaac has a level-up condition
	GameState.apply_status(&"strength", 1)  # …and this is a standing status goal
	_pick_enemies(0)
	var review: Control = _ui._checklist.winning_run_review()
	assert_not_null(review, "there is something to review")
	if review == null:
		return
	# Every mirrored row leads with a picture, and both kinds are represented. The
	# character's icon and the status's symbol are counted separately because
	# `_texture_rects_under` skips both on purpose — neither is a body on the board.
	var rows: int = 0
	var faces: int = 0
	var symbols: int = 0
	var statuses: int = 0
	for line in review.get_children():
		if not (line is HBoxContainer):
			continue
		rows += 1
		# A status row wears the status's symbol; a goal authored `game beaten`
		# mirrors in with its body's portrait — the random offering sometimes
		# stands one, and it is a row like the others.
		statuses += _marked_under(line, &"status_portrait").size()
		symbols += _texture_rects_under(line).size()
		faces += _character_icons_under(line).size()
	assert_gt(rows, 1, "the level-up and the status goal are both mirrored")
	assert_eq(statuses + symbols + faces, rows, "and each row leads with exactly one picture")
	assert_eq(faces, 1, "the level-up row wears the character's own face")
	assert_gt(statuses, 0, "and a status goal wears its status's symbol")

func _marked_under(node: Node, meta: StringName) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child.has_meta(meta):
			out.append(child)
		else:
			out.append_array(_marked_under(child, meta))
	return out

func _character_icons_under(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child.has_meta(&"character_portrait"):
			out.append(child)
			continue
		out.append_array(_character_icons_under(child))
	return out

# A run with no status goals and a character with no level-up has nothing to
# review, and the confirm is then just the question.
func test_the_confirm_still_asks_when_there_is_nothing_to_review() -> void:
	_reboot(&"erratic_deck")
	_pick_enemies(0)
	_ui._checklist.winning_rows.clear()
	assert_null(_ui._checklist.winning_run_review(),
		"no rows, no review block")
	_ui.confirm_completed_game()
	assert_not_null(_ui.get_node_or_null("Confirm"), "the question is still asked")
	_say_no(_ui)

# --- what the level-up paid shows up on the haul screen ----------------------

# A level-up's stat gains used to land silently on the header bar: the chest it
# granted got a section on the haul screen and the +1 Dash got nothing, on the one
# screen that exists to say what the evening earned.
func test_the_haul_screen_says_what_the_level_up_paid() -> void:
	_reboot(&"rodney")                       # +1 Max Health (and a piece of loot)
	_pick_enemies(0)
	_tick(_ui._levelup_check)
	Page.report_beat(_ui)
	_ui._end_resolve()
	assert_not_null(_ui._post_screen)
	if _ui._post_screen == null:
		return
	var text: String = str(_labels_under(_ui._post_screen))
	assert_string_contains(text, "LEVELLED UP", "the haul screen says a level was taken")
	assert_string_contains(text, "+1 Max HP", "and what it actually paid")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# A LOOT reward goes onto the haul screen's own table rather than appearing in
# the pack with nothing said. Rodney's level pays "1 Loot", and `grant_level_up`
# OFFERS it (GameState.offer_loot) for exactly this — which also means a full pack
# is asked about instead of swallowing the surplus.
func test_a_loot_level_up_reward_lands_on_the_haul_screen() -> void:
	_reboot(&"rodney")
	_pick_enemies(0)
	if _ui._levelup_check == null:
		pending("the run did not put a level-up row on the report")
		return
	var carried: int = GameState.loot_items.size()
	_tick(_ui._levelup_check)
	Page.report_beat(_ui)
	assert_eq(GameState.loot_items.size(), carried,
		"it is not shovelled into the pack behind the player's back")
	_ui._end_resolve()
	assert_not_null(_ui._post_screen)
	if _ui._post_screen == null:
		return
	assert_true(_ui._post_screen.has_loot_section(),
		"it is on the table the haul screen offers")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

func test_a_report_with_no_level_up_says_nothing_about_one() -> void:
	_reboot(&"zoe")
	_pick_enemies(0)
	Page.report_beat(_ui)                        # box left unticked
	_ui._end_resolve()
	if _ui._post_screen == null:
		pending("the run did not reach this case (_ui._post_screen == null)")
		return
	assert_false(str(_labels_under(_ui._post_screen)).contains("LEVELLED UP"),
		"no level, no panel")
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# THE LEVEL-UP IS TAKEN AT THE REPORT, and only there. It asks about a run rather
# than about the hour just spent, so the box arms while the game is on and handing
# the game in is what cashes it. Unticking it before the report costs nothing,
# which is the other half of the same rule.
func test_the_level_up_is_taken_at_the_report_and_not_before() -> void:
	_reboot(&"rodney")
	var max_before: int = GameState.max_hp
	_pick_enemies(0)
	if _ui._levelup_check == null:
		pending("the run did not put a level-up row on the report")
		return
	_tick(_ui._levelup_check)
	assert_eq(GameState.max_hp, max_before,
		"nothing landed mid-game — the row is armed, not answered")
	assert_false(_ui._levelup_check.disabled, "and it can still be taken back")
	Page.report_beat(_ui)
	assert_eq(GameState.max_hp, max_before + 1, "the report is what takes it")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

func test_an_unticked_level_up_is_not_taken_at_the_report() -> void:
	# Minä, whose level-up pays a verb and nothing else (Zoe's did until 25 Nov
	# 2026, when it became a chest), so "not taken" is one number that did not move.
	_reboot(&"min")
	var transmute_before: int = GameState.transmute
	_pick_enemies(0)
	if _ui._levelup_check == null:
		pending("the run did not put a level-up row on the report")
		return
	_tick(_ui._levelup_check)
	_ui._levelup_check.button_pressed = false      # thought better of it
	Page.report_beat(_ui)
	assert_eq(GameState.transmute, transmute_before,
		"a row you took back is a row you did not claim")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# ZOE'S COURIER'S BOARD COUNTS ITSELF (the owner, 25 Nov 2026: "this is something
# that should be checked automatically"). There is no row to tick: a game reported
# beaten with no lost run logged on the visit fires `game_perfected`
# (GameLoop2.attempts() == 0), and the board's counter moves on its own.
func _couriers_board() -> ItemData:
	for it in GameState.inventory:
		if it is ItemData and (it as ItemData).id == &"couriers_board":
			return it
	return null

# Perfect games counted so far: two per Dash the board has paid, plus its count.
# (The opening game the run is stood past already counts, so the board can be
# part way — or roll over and pay — on the game a test reports.)
func _courier_progress(board: ItemData) -> int:
	return GameState.dash_charges * 2 + int(board.counter_value)

func test_the_couriers_board_counts_a_perfect_game_by_itself() -> void:
	_reboot(&"zoe")
	var board: ItemData = _couriers_board()
	assert_not_null(board, "Zoe opens with the Courier's Board")
	_pick_enemies(0)
	var before: int = _courier_progress(board)
	Page.report_beat(_ui)
	assert_eq(_courier_progress(board), before + 1,
		"a game won with no lost run is a perfect game, counted with nothing ticked")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

func test_the_couriers_board_does_not_count_a_game_with_a_lost_run() -> void:
	_reboot(&"zoe")
	var board: ItemData = _couriers_board()
	_pick_enemies(0)
	_ui.log_attempt()
	_ui._end_resolve()
	if GameLoop2.run_over:
		pending("the lost run ended the run before the report")
		return
	var before: int = _courier_progress(board)
	Page.report_beat(_ui)
	assert_eq(_courier_progress(board), before, "a lost run on the visit is not a perfect game")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

func test_an_armed_winning_run_row_survives_the_checklist_being_rebuilt() -> void:
	# The page rebuilds this list on every repaint. A tick the player made must not
	# be something a repaint can lose, which is why the LOOP and not the box is what
	# remembers it — `armed_rows` here, exactly as `answered_rows` holds the ticks
	# that have already resolved.
	_pick_solo(0)
	if _ui._levelup_check == null:
		pending("the run did not put a level-up row on the report")
		return
	_tick(_ui._levelup_check)
	assert_true(GameLoop2.row_armed("levelup"), "the loop is holding the tick")
	_ui._populate_play_panel()
	assert_not_null(_ui._levelup_check)
	assert_true(_ui._levelup_check.button_pressed, "the rebuilt row is still ticked")
	assert_false(_ui._levelup_check.disabled,
		"and still takeable back — an armed row has done nothing yet")
	_ui._levelup_check.button_pressed = false
	assert_false(GameLoop2.row_armed("levelup"), "unticking it disarms it")

func test_the_answered_rows_go_with_the_game() -> void:
	GameState.add_event_goal(&"", "you test the rows", 3, [], "")
	_pick_solo(0)
	var checks: Array = _ui._event_goal_checks
	if checks.is_empty():
		pending("the run did not reach this case (checks.is_empty())")
		return
	var key: String = "event:0:you test the rows"
	# An EVENT ROW ARMS rather than resolving on its tick, so what this asks about
	# is `armed_rows` — a tick is a claim about the game being handed in, and the
	# next game asks again.
	_tick(checks[0]["check"])
	assert_true(GameLoop2.row_armed(key))
	Page.report_beat(_ui)
	assert_false(GameLoop2.row_armed(key),
		"what this game was answered for is not true of the next one")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

func test_the_armed_rows_go_with_the_game_too() -> void:
	# The winning-run half of the same rule. A tick is a claim about the game just
	# handed in; the next game asks again.
	_pick_solo(0)
	if _ui._levelup_check == null:
		pending("the run did not put a level-up row on the report")
		return
	_tick(_ui._levelup_check)
	assert_true(GameLoop2.row_armed("levelup"))
	Page.report_beat(_ui)
	assert_false(GameLoop2.row_armed("levelup"),
		"the next game asks the question again")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

# --- the run's ledger of what is DONE ---------------------------------------
#
# The checklist is a list of what is still owed: an answered row locks, sinks,
# and goes entirely when the game is handed in. That leaves a run eight games
# deep with no record at all of the work behind it, which on an honour-system
# game is the one thing it ought to be able to show. So every confirm also
# writes a line into GameLoop2.completed_goals, and the ✓ button at the head of
# the checklist opens it.

# The ✓ button on whichever state of the checklist is up.
func _completed_button() -> Button:
	for node in _ui._verify_box.find_children("*", "Button", true, false):
		if (node as Button).has_meta(&"completed_button"):
			return node
	return null

func test_a_confirmed_goal_is_written_into_the_runs_ledger() -> void:
	_pick_solo(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	var inst: int = int(_ui._fulfil_checks[0]["instance"])
	var enemy: GoalEnemyData = GameLoop2.entry_for(inst).get("enemy")
	if enemy == null:
		pending("the roll put no body on the board to ask about")
		return
	var before: int = GameLoop2.completed_goals.size()
	_tick(_ui._fulfil_checks[0]["check"])
	assert_eq(GameLoop2.completed_goals.size(), before + 1, "the tick left a line")
	var row: Dictionary = GameLoop2.completed_goals.back()
	assert_string_contains(String(row["text"]), enemy.display_name,
		"which says whose goal it was")
	assert_eq(StringName(row["game"]), GameState.current_game_id,
		"and where it was done")

func test_the_ledger_outlives_the_game_the_goal_was_done_at() -> void:
	_pick_solo(0)
	if _ui._levelup_check == null:
		pending("the run did not put a level-up row on the report")
		return
	_tick(_ui._levelup_check)
	var before: int = GameLoop2.completed_goals.size()
	Page.report_beat(_ui)
	# A WINNING-RUN ROW IS BANKED AT THE REPORT, because that is where it resolves.
	assert_gt(GameLoop2.completed_goals.size(), before,
		"the level-up went onto the ledger when the game was handed in")
	assert_string_contains(String(GameLoop2.completed_goals.back()["text"]),
		"%s," % GameLoop2.BEATING_A_GAME, "in the wording the row asked it in")
	var done: int = GameLoop2.completed_goals.size()
	assert_false(GameLoop2.row_armed("levelup"),
		"the game's ticks go with the game")
	assert_eq(GameLoop2.completed_goals.size(), done,
		"…and the record of them does not — it is the RUN's")
	_ui._end_resolve()
	Page.leave_post_game(_ui)
	Page.dismiss_event(_ui)

func test_the_checklist_head_carries_the_count_and_opens_the_panel() -> void:
	var btn: Button = _completed_button()
	assert_not_null(btn, "the standing list has the button too — the record is the run's")
	if btn == null:
		return
	assert_string_contains(btn.text, "%d done" % GameLoop2.completed_goals.size(),
		"the count is on the button, since it is the reason to press it")
	btn.pressed.emit()
	var panel = _ui._completed_popup
	assert_not_null(panel, "pressing it opens the record")
	if panel != null:
		panel.close()

func test_the_panel_groups_what_was_done_under_the_game_it_was_done_at() -> void:
	_pick_solo(0)
	if _ui._fulfil_checks.is_empty():
		pending("the offering rolled a game with no goal rows on it")
		return
	_tick(_ui._fulfil_checks[0]["check"])
	var panel = _ui.show_completed_goals()
	assert_not_null(panel)
	if panel == null:
		return
	var groups: Array = panel.groups()
	assert_gt(groups.size(), 0, "there is something to show")
	assert_eq(StringName(groups[0]["game"]), GameState.current_game_id,
		"newest game first — which is the one being played")
	panel.close()

func test_nothing_ticked_is_an_empty_panel_rather_than_no_panel() -> void:
	# The button is there from the first screen of the run: a control that appears
	# out of nowhere on the second game is a control nobody finds.
	assert_eq(GameLoop2.completed_goals.size(), 0, "a fresh run has done nothing")
	var panel = _ui.show_completed_goals()
	assert_not_null(panel, "it still opens")
	if panel != null:
		assert_eq(panel.groups().size(), 0, "with nothing in it")
		panel.close()

# ---------------------------------------------------------------------------
# The checklist's status rows: nested under their body, and ARMED not claimed
# (docs/games-first-redesign.md §13)
# ---------------------------------------------------------------------------
#
# A bonus objective belongs to a BODY, and the body's own row is what says the
# body is finished with. Ticking a bonus used to pay it out on the spot, which
# meant a player could bank every optional reward on the board without ticking a
# single enemy — and it meant the two halves of one body resolved at two moments.

# One follower carrying a bonus-side status, with the board disarmed and the rest
# of the stack cleared away: these tests are about the ROWS, not about whichever
# enemy the offering rolled.
func _solo_with_bonus() -> int:
	_pick_enemies(0)
	_disarm_board()
	var inst: int = int(GameLoop2.stack[0]["instance"])
	_clear_board_except(inst)
	# A bonus pays WITH the body, so the body has to go down to its goal hit.
	_one_hit(inst)
	# Marked's enemy side is a `bonus` — the sheet's own optional objective.
	GameLoop2.apply_status_to(inst, &"marked", 1)
	_ui._populate_play_panel()
	return inst

func test_a_bonus_row_is_offered_under_the_body_it_belongs_to() -> void:
	var inst: int = _solo_with_bonus()
	assert_eq(_ui._bonus_checks.size(), 1, "the bonus has a row")
	assert_eq(int(_ui._bonus_checks[0]["instance"]), inst, "and it names its body")
	# INDENTED, which is the whole of what says whose it is: the row is wrapped in
	# a margin rather than sitting flush with the enemy rows above it.
	var row: Control = _ui._bonus_checks[0]["check"]
	var pad: Node = row
	while pad != null and not (pad is MarginContainer) and pad != _ui._verify_box:
		pad = pad.get_parent()
	assert_true(pad is MarginContainer, "a bonus row is nested under its enemy")
	assert_gt((pad as MarginContainer).get_theme_constant("margin_left"), 0,
		"and the nesting is a real indent")

func test_ticking_a_bonus_arms_it_and_pays_nothing_yet() -> void:
	var inst: int = _solo_with_bonus()
	var chests_before: int = GameState.pending_chests
	# NO CONFIRM: an armed row has done nothing, so there is nothing to be sure
	# about. `_tick` answers a confirm if one is up; this asserts none was.
	_ui._bonus_checks[0]["check"].button_pressed = true
	assert_null(_ui.get_node_or_null("Confirm"),
		"a row that can be unticked does not ask 'did you really?'")
	assert_true(GameLoop2.bonus_armed(inst, &"marked"), "it is armed")
	assert_eq(GameState.pending_chests, chests_before, "and nothing has been paid")

func test_unticking_a_bonus_disarms_it_at_no_cost() -> void:
	var inst: int = _solo_with_bonus()
	var cb: CheckBox = _ui._bonus_checks[0]["check"]
	cb.button_pressed = true
	assert_true(GameLoop2.bonus_armed(inst, &"marked"))
	cb.button_pressed = false
	assert_false(GameLoop2.bonus_armed(inst, &"marked"),
		"taking it back costs nothing, because it had done nothing")

func test_an_armed_bonus_pays_when_the_enemy_is_ticked() -> void:
	var inst: int = _solo_with_bonus()
	var chests_before: int = GameState.pending_chests
	_ui._bonus_checks[0]["check"].button_pressed = true
	assert_eq(GameState.pending_chests, chests_before, "still waiting")
	# The enemy's own row is the one that says the body is done — and the one that
	# still asks for a confirm, because clearing a body cannot be taken back.
	_tick(_ui._fulfil_checks[0]["check"])
	assert_gt(GameState.pending_chests, chests_before,
		"the bonus cashed with the body")
	assert_false(GameLoop2.bonus_armed(inst, &"marked"), "and is spent")

func test_a_bonus_never_armed_pays_nothing_when_the_enemy_is_ticked() -> void:
	_solo_with_bonus()
	var chests_before: int = GameState.pending_chests
	_tick(_ui._fulfil_checks[0]["check"])
	assert_eq(GameState.pending_chests, chests_before,
		"an untouched bonus is a bonus you did not claim")

func test_a_bonus_ticked_after_the_body_is_down_pays_at_once() -> void:
	# A ghost has no enemy row left to wait for (§2.1) — that row was ticked, and
	# this one is catching up.
	var inst: int = _solo_with_bonus()
	_tick(_ui._fulfil_checks[0]["check"])
	_ui._populate_play_panel()
	if _ui._bonus_checks.is_empty():
		# The body survived its goal hit, so its row is still open — not the case
		# this test is about.
		pending("the run did not reach this case (_ui._bonus_checks.is_empty())")
		return
	var chests_before: int = GameState.pending_chests
	_ui._bonus_checks[0]["check"].button_pressed = true
	assert_gt(GameState.pending_chests, chests_before,
		"nothing left to wait for, so it pays on the spot")
	assert_false(GameLoop2.bonus_armed(inst, &"marked"))

func test_an_armed_bonus_survives_a_repaint() -> void:
	var inst: int = _solo_with_bonus()
	_ui._bonus_checks[0]["check"].button_pressed = true
	_ui._populate_play_panel()
	assert_true(GameLoop2.bonus_armed(inst, &"marked"), "the loop remembers, not the box")
	assert_true(_ui._bonus_checks[0]["check"].button_pressed,
		"and the rebuilt row comes back ticked")

# --- the table an event opens with ------------------------------------------
#
# The Potion Lab (docs/event-sheet-authoring.md §15) is an event whose body IS a
# drop table: three bottles on the bench when it opens, drawn as the real
# LootDropModal section — the same pieces, the same live 3x3, the same drag — and
# a Leave button under it. Nothing about a potion is re-taught to the event modal.

func test_the_potion_lab_lays_its_bench_out_inside_the_event() -> void:
	GameState.loot_items.clear()
	assert_true(_ui.open_event(Data.get_event2(&"potion_lab")))
	var modal = _ui._event_modal
	await get_tree().process_frame
	assert_eq(EventSystem.opening_loot().size(), 3, "three bottles on the bench")
	assert_not_null(modal._loot_section,
		"and the real drop table is standing inside the event")
	assert_true(modal._loot_box.get_child_count() > 0, "with a panel in the column")
	assert_true(modal._loot_box.get_index() < modal._choice_box.get_index(),
		"the bench is above the buttons, the way the machines are")
	assert_eq(GameState.loot_potions().size(), 0,
		"and nothing is in the pack until the player puts it there")
	assert_eq(_live_children(modal._choice_box), 1, "Leave is the only choice")
	modal._close()
	await get_tree().process_frame

func test_taking_the_lab_bottles_puts_them_in_the_pack() -> void:
	GameState.loot_items.clear()
	assert_true(_ui.open_event(Data.get_event2(&"potion_lab")))
	var modal = _ui._event_modal
	await get_tree().process_frame
	# The section's own "Take 3" — the button the player presses when they want
	# all of it rather than dragging each bottle into a chosen slot.
	modal._loot_section._take_all()
	await get_tree().process_frame
	assert_eq(GameState.loot_potions().size(), 3, "all three, in the pack")
	modal._close()
	await get_tree().process_frame

# Walking out is walking out ON the rest: a bottle left on the bench is gone, the
# same way a machine left in the arcade is.
func test_leaving_the_lab_leaves_the_bottles_behind() -> void:
	GameState.loot_items.clear()
	assert_true(_ui.open_event(Data.get_event2(&"potion_lab")))
	var modal = _ui._event_modal
	await get_tree().process_frame
	modal.take(0)                    # Leave
	await get_tree().process_frame
	assert_eq(GameState.loot_potions().size(), 0, "nothing followed you out")
	assert_null(_ui._event_modal, "and the event closed on it")

# --- loot an event PAYS lands on the event ----------------------------------
#
# The Woman in Blue sells potions (§17). Buying three used to fire
# GameState.offer_loot, which the page answered with its own drop modal — so a
# purchase made inside a shop handed you a second window on top of the shop. The
# bottles belong where the decision was made: they go on the event's own table,
# the same embedded drop screen the Potion Lab opens with.

func _buy_from_the_woman(index: int):
	# Her Requirement is the whole shelf's price, so a purse that meets it can
	# press any of her buttons. Read off the event, not repeated here: this said
	# `6` and broke when a bottle went from 2 Gold to 3 (6 Nov 2026).
	var ev: EventData2 = Data.get_event2(&"the_woman_in_blue")
	GameState.gold = int(ev.requirement.get("value", 0))
	GameState.loot_items.clear()
	assert_true(_ui.open_event(ev))
	var modal = _ui._event_modal
	await get_tree().process_frame
	assert_null(modal._loot_section, "she opens with no table — you have not bought yet")
	modal.take(index)
	await get_tree().process_frame
	return modal

# A GAME'S SHIELDS ARE UP BEFORE ITS BODIES WALK ON (owner, 6 Nov 2026: bodies
# "pushed into the player" were "ignoring the shields"). On a packed board an
# arriving body crashes its lane into you (§7.3a); that crash used to land before
# the game had handed over its shields, so it went straight to Health.
func test_a_crash_on_arrival_meets_the_new_games_shields() -> void:
	Page.open_at_first_offering(_ui)
	var dummy := GoalEnemyData.new()
	dummy.id = &"packing_dummy"
	dummy.damage = 1
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			GameLoop2.summon(dummy, Vector2i(c, row))
	GameLoop2.take_crashes()
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.max_hp = 100
	GameState.hp = 100
	var hits: Array = []
	var note := func(dmg: int, blocked: int): hits.append([dmg, blocked])
	GameLoop2.player_hit.connect(note)
	_ui.pick(0)
	GameLoop2.player_hit.disconnect(note)
	if hits.is_empty():
		pending("nothing crashed on this arrival")
		return
	assert_gt(int(hits[0][1]), 0, "the first crash hit landed on a shield: %s" % str(hits))
	_ui._board.clear_fx()

# WHO A PRESS WOULD PUSH INTO YOU shows only while its button is hovered (owner,
# 6 Nov 2026): red outlines on the board and a line over the button.
func _playing_on_a_packed_board() -> void:
	Page.open_at_first_offering(_ui)
	_ui.pick(0)
	var dummy := GoalEnemyData.new()
	dummy.id = &"packing_dummy"
	dummy.damage = 1
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			if not GameLoop2.occupancy().has(Vector2i(c, row)):
				GameLoop2.summon(dummy, Vector2i(c, row))
	GameLoop2.take_crashes()
	_ui._refresh()
	_ui._board.clear_fx()

func test_the_push_preview_shows_only_while_completed_game_is_hovered() -> void:
	_playing_on_a_packed_board()
	if GameLoop2.pushes_due() <= 0:
		pending("this game ends with nobody to stand up")
		return
	assert_true(_ui._board.push_preview().is_empty(), "nothing is outlined until asked")
	_ui._done_btn.mouse_entered.emit()
	assert_eq(_ui._board.push_preview().size(), GameLoop2.push_targets().size(),
		"hovering outlines who the end of the game would push into you")
	var note: Label = _ui._done_btn.get_node("PushNote")
	assert_true(note.visible, "and says so over the button")
	assert_string_contains(note.text, "pushed into you")
	_ui._done_btn.mouse_exited.emit()
	assert_true(_ui._board.push_preview().is_empty(), "and it all goes when the mouse does")
	assert_false(note.visible)

func test_the_lost_run_button_previews_its_spawns_push() -> void:
	_playing_on_a_packed_board()
	var ladder: Array = GameLoop2.lost_run_spawn_ladder.duplicate()
	GameLoop2.lost_run_spawn_ladder = [0.25]       # the suite turns the spawn off
	_ui._attempt_btn.mouse_entered.emit()
	assert_false(_ui._board.push_preview().is_empty(), "a packed board: its spawn would push")
	var note: Label = _ui._attempt_btn.get_node("PushNote")
	assert_string_contains(note.text, "%", "a lost run only may spawn, so it quotes the chance")
	_ui._attempt_btn.mouse_exited.emit()
	assert_true(_ui._board.push_preview().is_empty())
	GameLoop2.lost_run_spawn_ladder = ladder

# A RELIC A PAYOUT HANDS OVER IS OFFERED, not slipped in: the Blood Donation
# Machine's bag comes up on the item modal (owner, 5 Nov 2026), and is the
# player's once they take it.
func test_a_payouts_relic_asks_on_the_item_modal() -> void:
	Page.open_at_first_offering(_ui)
	var bag: ItemData = Data.get_item2(&"blood_bag")
	assert_not_null(bag)
	GameState.offer_items([bag])
	await wait_frames(3)
	assert_not_null(_ui._drop_modal, "the bag is asked about")
	assert_false(GameState.has_item(&"blood_bag"), "and is not carried until it is taken")
	if _ui._drop_modal != null:
		_ui._drop_modal.take()
	await wait_frames(2)
	assert_true(GameState.has_item(&"blood_bag"), "taking it carries it")

func test_potions_bought_in_an_event_land_on_the_event() -> void:
	var modal = await _buy_from_the_woman(2)          # Buy 3 Potions
	assert_not_null(modal._loot_section, "the bottles are on her counter, inside the event")
	assert_eq(modal._loot_section.remaining(), 3, "all three of them")
	assert_null(_ui._drop_modal, "and no second window opened over the shop")
	assert_eq(_ui._drop_queue.size(), 0, "nor was one queued behind it")
	assert_eq(GameState.loot_potions().size(), 0,
		"nothing is in the pack until the player puts it there")
	modal._close()
	await get_tree().process_frame

func test_the_way_out_of_an_event_counts_what_is_left_on_its_table() -> void:
	var modal = await _buy_from_the_woman(1)          # Buy 2 Potions
	assert_string_contains(modal._exit_button.text, "leaving 2 behind",
		"walking out with the bottles still there is a decision, so it says so")
	modal._loot_section._take_all()
	await get_tree().process_frame
	assert_eq(GameState.loot_potions().size(), 2, "the take-all collects the purchase")
	assert_eq(modal._exit_button.text, "Onward",
		"and with nothing left the warning goes")
	modal._close()
	await get_tree().process_frame

func test_an_event_table_carries_a_take_all_button() -> void:
	# The post-combat screen's embedded table deliberately has no answer buttons;
	# an event's does, because its pieces are usually an order the player has just
	# placed and collecting a purchase should not cost three drags.
	var modal = await _buy_from_the_woman(2)
	# Searched under the event's own box: an embedded table's panel is a child of
	# the HOST's container, not of the LootDropModal controller, which draws
	# nothing itself.
	var takes: Array = []
	for node in modal._loot_box.find_children("*", "Button", true, false):
		if String((node as Button).text).begins_with("✓"):
			takes.append(node)
	assert_eq(takes.size(), 1, "one take-all under the table")
	(takes[0] as Button).pressed.emit()
	await get_tree().process_frame
	assert_eq(GameState.loot_potions().size(), 3, "pressing it takes the lot")
	modal._close()
	await get_tree().process_frame

func test_a_hidden_event_lets_the_page_answer_for_the_loot() -> void:
	# Put away, the event's table is a table nobody can see, which is worse than a
	# window. The page takes the payout back.
	GameState.gold = 3
	GameState.loot_items.clear()
	assert_true(_ui.open_event(Data.get_event2(&"the_woman_in_blue")))
	var modal = _ui._event_modal
	modal.hide_event()
	await get_tree().process_frame
	assert_false(modal.add_loot([GameState.roll_loot_entry("potion")]),
		"a hidden event refuses the loot")
	modal.show_event()
	modal._close()
	await get_tree().process_frame

# --- the run's own menu ------------------------------------------------------
#
# `☰ Menu` was four entries under one unlabelled rule: Save / New run, then Main
# menu / Exit. The three reference screens — the compendium, the tier board and
# the manual — were reachable only from the MAIN MENU, so answering "what does
# this item do", "have I met this enemy" or "how does this actually work" meant
# abandoning the run to go and look. All four screens open over the run now, in
# three named groups ordered by what they do to it: LOOK UP, THIS RUN, GAME.

func _menu_popup() -> PopupMenu:
	for c in _ui._header.get_children():
		if c is MenuButton:
			return (c as MenuButton).get_popup()
	return null

func test_the_menu_reaches_the_screens_that_used_to_need_quitting_the_run() -> void:
	var pop: PopupMenu = _menu_popup()
	assert_not_null(pop, "the header carries the menu")
	if pop == null:
		return
	var labels: Array = []
	for i in range(pop.item_count):
		labels.append(pop.get_item_text(i))
	var joined: String = " | ".join(labels)
	for wanted in ["Collection", "Tier List", "Save run",
			"New run", "Settings", "Main menu", "Exit game"]:
		assert_true(joined.contains(wanted), "%s is on the menu: %s" % [wanted, joined])

# The groups are the point — eight entries in one column is a wall. Each is a
# LABELLED separator rather than a bare rule, so the menu reads as three lists of
# three rather than one list of eight.
func test_the_menu_is_three_named_groups_in_run_order() -> void:
	var pop: PopupMenu = _menu_popup()
	if pop == null:
		return
	var headings: Array = []
	for i in range(pop.item_count):
		if pop.is_item_separator(i):
			headings.append(pop.get_item_text(i))
	assert_eq(headings, ["Information", "This run", "Game"],
		"three groups, nearest-first: what changes nothing, then the run, then the way out")

# Each of the four opens ABOVE the run's pinned header. The bar floats over
# everything on the page — including a full-screen screen's own Close button,
# which is the only way off it — so a screen mounted level with the page opens
# with no reachable way out. The tier board used to answer that by standing the
# bar DOWN; they all go on a layer over it now, which is what the Atlas and the
# end-of-run verdict have always done.
func test_every_screen_the_menu_opens_lands_over_the_header() -> void:
	for entry in [
			[_ui.MenuItem.COLLECTION, "the Collection"],
			[_ui.MenuItem.TIER_LIST, "the tier list"],
			[_ui.MenuItem.SETTINGS, "the settings panel"]]:
		_ui.menu_action(int(entry[0]))
		await wait_frames(2)
		var layer: CanvasLayer = _top_canvas_layer(_ui)
		assert_not_null(layer, "%s opened on a layer of its own" % entry[1])
		if layer != null:
			assert_gt(layer.layer, _ui.HEADER_LAYER,
				"%s is over the header, not under it" % entry[1])
			layer.free()
		await wait_frames(1)

# The highest CanvasLayer mounted directly on the page, or null.
func _top_canvas_layer(root: Node) -> CanvasLayer:
	var best: CanvasLayer = null
	for c in root.get_children():
		if c is CanvasLayer and (best == null or (c as CanvasLayer).layer > best.layer):
			best = c
	return best

# A screen closing on its own terms must take its layer with it, or the page
# collects an empty CanvasLayer per visit.
func test_a_screen_closing_itself_takes_its_layer_with_it() -> void:
	# COUNTED AFTER THE PENDING FREES HAVE LANDED. `before_each` walks the run
	# through its opening game, which raises and dismisses several layers on the
	# way (the haul screen, the event); `queue_free` is deferred, so counting
	# straight away counts nodes that are already on their way out and the number
	# drops by three under the test's feet.
	await wait_frames(3)
	var before: int = _canvas_layers(_ui)
	var screen = _ui.open_collection()
	await wait_frames(2)
	assert_eq(_canvas_layers(_ui), before + 1, "the Collection brought a layer")
	screen.queue_free()
	await wait_frames(3)
	assert_eq(_canvas_layers(_ui), before, "and took it with it on the way out")

func _canvas_layers(root: Node) -> int:
	var n: int = 0
	for c in root.get_children():
		if c is CanvasLayer:
			n += 1
	return n

# THE BAR IS STATE, NOT DECORATION. It carried "Roguelike-like" in 20px gold
# between the road walked and the buttons — ~180px of the one row that never
# leaves the screen, spent naming the game you already have open. The road strip
# is the thing that wanted that width: it is clipped, and past STRIP_MAX_STOPS it
# drops its oldest stops behind an ellipsis.
func test_the_header_spends_its_width_on_the_run_rather_than_the_title() -> void:
	for c in _ui._header.get_children():
		if c is Label:
			assert_false(String((c as Label).text).contains("Roguelike-like"),
				"the game's name is not taking room on the run's own bar")
	assert_eq(_ui._route_strip.size_flags_horizontal, Control.SIZE_EXPAND_FILL,
		"and the road walked is what expands into it")

# --- and the way back to the run --------------------------------------------
#
# Each of the four is a full-screen page over the run, so the run has to still be
# there when it closes — same phase, same offering, same board, header back on
# top. The page underneath is deliberately never hidden (see
# `_set_run_page_visible`), so "closing" is just the screen and its layer going
# away; this is what says that stayed true.

# The way OFF a full-screen menu screen. Not `_close_button` above — that one
# hunts the Atlas's "Back to the run", a different word on a different screen.
#
# BREADTH-FIRST, and it prefers the word "Close" over a bare ✕. Both matter: the
# Collection and the tier list each carry a SECOND ✕, on their detail pane, and a
# depth-first walk found that one — so this pressed the pane's close, the screen
# stayed up, and the failure read as "closing the Collection does not close it".
# The screen's own close sits nearer the root than the pane's, so the shallower
# match is the right one.
func _way_out_button(root: Node) -> Button:
	var queue: Array = [root]
	var bare: Button = null
	while not queue.is_empty():
		var n: Node = queue.pop_front()
		if n is Button:
			var t: String = String((n as Button).text)
			if t.contains("Close"):
				return n
			if bare == null and t.strip_edges() == "✕":
				bare = n
		for c in n.get_children():
			queue.append(c)
	return bare

func test_each_menu_screen_has_a_way_back_to_the_run() -> void:
	# Let before_each's own pending frees land before counting anything — it walks
	# the run through its opening game, which raises and dismisses several layers.
	await wait_frames(3)
	for entry in [
			[_ui.MenuItem.COLLECTION, "the Collection"],
			[_ui.MenuItem.TIER_LIST, "the tier list"],
			[_ui.MenuItem.SETTINGS, "the settings panel"]]:
		var phase_before = _ui._phase
		var layers_before: int = _canvas_layers(_ui)
		_ui.menu_action(int(entry[0]))
		await wait_frames(3)
		assert_eq(_canvas_layers(_ui), layers_before + 1, "%s opened" % entry[1])
		var screen: Node = _top_canvas_layer(_ui).get_child(0)
		var close: Button = _way_out_button(screen)
		assert_not_null(close, "%s carries a way out" % entry[1])
		if close == null:
			continue
		close.pressed.emit()
		# TWO frees deep: the screen queue_frees itself, and its `tree_exiting`
		# is what queue_frees the layer under it — so the layer is one frame
		# behind the screen and three frames is not always enough.
		await wait_frames(6)
		# The screen went, and took its layer with it...
		assert_eq(_canvas_layers(_ui), layers_before,
			"closing %s puts the run back on screen" % entry[1])
		# ...and the run is exactly where it was left.
		assert_eq(_ui._phase, phase_before, "the run is in the same phase it was")
		assert_true(_ui._scroll.visible, "its page is up")
		assert_true(_ui._header_layer.visible, "and its header is back on top")

# --- the start picker's road cards -----------------------------------------

# THE BODY WAITING ON A ROAD IS A PICTURE, NOT A SENTENCE. It was written out —
# "☠ Carcass — Defeat 10+ spiders" — three wrapped lines under a card already
# carrying a cover, a name and a distance, times three cards, at the moment the
# player is trying to compare them. The words are on the hover instead, which is
# how every other enemy on a card is drawn.
func test_a_start_card_shows_its_enemy_as_art_with_the_words_on_the_hover() -> void:
	_ui.start_run()
	var picker = _ui._start_picker
	assert_not_null(picker, "the run opens on the picker")
	if picker == null:
		return
	var opt: Dictionary = _ui._start_options[0]
	var enemy: GoalEnemyData = opt.get("enemy")
	if enemy == null:
		pending("this road rolled no enemy, so there is no portrait to draw")
		return
	var row: Control = picker._waiting_row(enemy)
	assert_eq(row.get_child_count(), 1, "one thing stands for the body")
	var shown: Control = row.get_child(0)
	assert_true(shown.tooltip_text.contains(enemy.display_name),
		"the hover names it: '%s'" % shown.tooltip_text)
	if enemy.goal != "":
		assert_true(shown.tooltip_text.contains(enemy.goal),
			"and carries its goal: '%s'" % shown.tooltip_text)
	if enemy.image != null:
		assert_true(shown is HoverPanel, "a body with art wears the board's hover card")
		var art: TextureRect = _first_texture_rect(shown)
		assert_not_null(art, "a body with art is drawn as art")
		if art != null:
			assert_eq(art.texture, enemy.image, "its own portrait")
	else:
		# No portrait authored — the NAME, not a gap. An empty row under one of three
		# cards reads as that road having no enemy at all.
		assert_true(shown is Label, "a body with no art falls back to its name")
		assert_true((shown as Label).text.contains(enemy.display_name))

func test_a_road_with_no_enemy_says_so_in_words() -> void:
	_ui.start_run()
	var picker = _ui._start_picker
	if picker == null:
		return
	var row: Control = picker._waiting_row(null)
	assert_eq(row.get_child_count(), 1)
	assert_true((row.get_child(0) as Label).text.to_lower().contains("no enemy"),
		"a free game is the one case that still needs a sentence")

# --- the split timer and its pause -----------------------------------------

# The strip on the page is ONE ROW on purpose: the column it sits in is as tall as
# the cover beside it, and the page fits 720p by about thirty pixels. A split LIST
# here measured 832 of the 625 a window leaves, so the list is a popup and the
# strip is its top line.
func test_the_split_strip_is_one_row_and_the_list_is_a_popup() -> void:
	_pick_enemies(0)
	_ui.timer_on_page = true
	_ui._refresh_split_panel()
	assert_true(_ui._split_panel.visible, "a run in play has a clock to show")
	assert_true(_ui._split_panel is HBoxContainer, "the strip is a single row")
	assert_true(_ui._split_total.text.contains("RUN"), "carrying the run's total")
	assert_null(_ui._splits_popup, "and the list is not on the page")
	var popup = _ui.show_splits()
	assert_not_null(popup, "⏱ opens it")
	assert_eq(_ui.show_splits(), popup, "and a second press does not stack another")
	_ui._dismiss_splits()
	assert_null(_ui._splits_popup, "Close puts it away")

# EVERY TRY AT A GAME IS ITS OWN SPLIT. A lost run banks one (RunTimer), so a game
# the player died in three times reads as three tries under it — which is the
# number a speedrunner actually wants off that game.
func test_the_splits_list_carries_a_row_per_game_and_per_try() -> void:
	_pick_enemies(0)
	_ui.log_attempt()
	_ui._end_resolve()
	_ui.log_attempt()
	_ui._end_resolve()
	assert_eq(RunTimer.attempt_splits.size(), 2, "two tries banked at this game")
	_ui.show_splits()
	var lines: Array = []
	for row in _ui._split_rows.get_children():
		lines.append((row.get_child(0) as Label).text)
	# Only the tries under the GAME IN PLAY — the opening game of the run is in
	# this list too, with its own try under it.
	var tries: int = 0
	var counting: bool = false
	for l in lines:
		if l.begins_with("▸"):
			counting = true
		elif counting and l.contains("try"):
			tries += 1
	assert_eq(tries, 3,
		"two banked tries and the one still being played: %s" % [lines])
	_ui._dismiss_splits()

# The clock counts real time for as long as the app is open, so answering the door
# should not cost the run twelve minutes. Nothing else about the run pauses.
func test_the_pause_button_stops_both_clocks_and_nothing_else() -> void:
	_ui.timer_on_page = true
	_pick_enemies(0)
	_ui._refresh_split_panel()
	assert_false(RunTimer.paused, "a run starts running")
	var run_before: float = RunTimer.run_seconds
	var game_before: float = RunTimer.game_seconds
	_ui.toggle_timer_pause()
	assert_true(RunTimer.paused, "the button stops it")
	RunTimer._process(5.0)
	assert_eq(RunTimer.run_seconds, run_before, "and the run clock does not move")
	assert_eq(RunTimer.game_seconds, game_before, "nor the game's")
	assert_true(GameLoop2.can_log_attempt(),
		"but the run itself is not paused — the tracker still works")
	_ui.toggle_timer_pause()
	assert_false(RunTimer.paused, "pressing it again starts it")
	RunTimer._process(5.0)
	assert_gt(RunTimer.run_seconds, run_before, "and the clock moves again")

func test_a_paused_clock_rides_the_save() -> void:
	_pick_enemies(0)
	_ui.toggle_timer_pause()
	RunTimer.restore(RunTimer.serialize())
	assert_true(RunTimer.paused,
		"a run paused and quit comes back paused rather than quietly resuming")

func test_a_fresh_run_starts_the_clock_whatever_the_last_one_was_left_on() -> void:
	RunTimer.set_paused(true)
	_ui.start_run()
	assert_false(RunTimer.paused, "a new run is not inheriting the last one's pause")

# --- the outcome screen never identifies a piece the use did not ------------

# THE MASK IS THE GAMBLE, and this screen is not a way around it. An unidentified
# piece whose effect gave nothing away comes back ??? — saying "Bad Trip: −1
# Health" there would hand the player an identification they did not earn.
func test_an_unknown_piece_with_no_visible_effect_stays_unknown() -> void:
	PillSystem.unidentify(&"luck_up")
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._outcome_logs = []                     # the piece wrote nothing observable
	modal._newly_learned = false
	PillSystem.unidentify(&"luck_up")            # …and it stayed a mystery
	modal._show_outcome()
	await wait_frames(2)
	var text: String = Page.text_of(modal)
	assert_string_contains(text, "???", "the screen says it could not tell: %s" % text)
	assert_false(text.to_lower().contains("luck"),
		"and never names the piece it failed to identify: %s" % text)
	modal._finish()

# An IDENTIFIED piece that genuinely no-opped is a different fact, and gets the
# sentence that says so rather than a mystery it isn't.
func test_a_known_piece_that_does_nothing_says_nothing_happens() -> void:
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"health_up")
	PillSystem.identify(&"health_up")
	var modal = preload("res://scripts/redesign2/LootUseModal.gd").new()
	modal.start(_ui, 0, _ui)
	await wait_frames(2)
	modal._outcome_logs = []
	modal._show_outcome()
	await wait_frames(2)
	var text: String = Page.text_of(modal)
	assert_string_contains(text.to_lower(), "nothing happens",
		"a known piece that no-ops says so plainly: %s" % text)
	assert_false(text.contains("???"), "it is not a mystery: %s" % text)
	modal._finish()

# --- the run's own history --------------------------------------------------

# THE RECORD EXISTED AND COULD NOT BE READ. Every game, enemy, event, item, piece
# of loot, shop purchase and lost run already went to GameLog; its only reader was
# a one-line readout showing the LAST thing that happened.
func test_the_header_carries_a_history_button_next_to_the_map() -> void:
	assert_not_null(_ui._header_history_btn, "the header carries it")
	assert_true(_ui._header_history_btn.text.to_lower().contains("history"))
	var idx_hist: int = _ui._header_history_btn.get_index()
	var idx_map: int = _ui._header_map_btn.get_index()
	assert_eq(idx_map, idx_hist + 1, "and it sits next to the Map")

func test_the_history_screen_opens_once_and_closes() -> void:
	var screen = _ui.open_history()
	assert_not_null(screen, "the button opens it")
	assert_eq(_ui.open_history(), screen, "a second press does not stack another")
	screen.close()
	await wait_frames(2)
	assert_null(_ui._history_screen, "Close puts it away")

# GROUPED BY THE GAME THE RUN WAS STANDING ON, newest first — a flat list of three
# hundred lines is a wall, the same lines under the cover of the game they
# happened at is a run you can scan.

# The owner, 11 Nov 2026: "after using a weapon, just flash the area that was
# attacked, don't keep the highlighted boxes there".
func test_a_swing_flashes_the_squares_it_hit_and_leaves_nothing_behind() -> void:
	GameLoop2.set_last_strike("Wooden Sword", [{"cells": [Vector2i(1, 0)], "instances": []}])
	_ui._board.refresh()
	assert_eq(_ui._board._strike_layer.get_child_count(), 0,
		"nothing is painted to stay under the bodies")
	assert_gt(_ui._board._flash_layer.get_child_count(), 0, "the square it hit lights")
	_ui._board.refresh()
	assert_gt(_ui._board._flash_layer.get_child_count(), 0,
		"and a repaint in the middle does not cut the flash off")
	await wait_seconds(BattlefieldView.STRIKE_FLASH_SEC + 0.25)
	assert_eq(_ui._board._flash_layer.get_child_count(), 0, "then it is gone")
	_ui._board.refresh()
	assert_eq(_ui._board._flash_layer.get_child_count(), 0,
		"and the same swing does not flash a second time")
	GameLoop2.last_strike = {}

# The owner, 11 Nov 2026: "when a blood donation machine is used up and gives the
# item, it should be destroyed and go away".
func test_a_blood_machine_that_pays_its_item_breaks_and_goes() -> void:
	var inst: Dictionary = ObjectSystem.spawn(&"blood_donation_machine")
	var other: Dictionary = ObjectSystem.spawn(&"blood_donation_machine")
	assert_not_null(_ui._object_panel, "the machines stand on the page")
	if _ui._object_panel == null:
		ObjectSystem.live.clear()
		return
	_ui._object_panel.open_card(inst)
	var card: ObjectCard = _ui._object_panel._card_layer.find_children("*", "ObjectCard", true, false)[0]
	# The burst is a 6.7% roll; make it certain.
	card._data = card._data.duplicate(true)
	(card._data.choices[0]["chance"] as Dictionary)["percent"] = 100.0
	GameState.hp = GameState.max_hp
	card.take(0)
	assert_eq(ObjectSystem.live.find(inst), -1, "the machine that paid is off the run")
	assert_true(ObjectSystem.live.has(other), "and its neighbour is not")
	assert_true(card.broken, "the card knows its machine burst")
	assert_eq(Page.text_of(card._choice_box), "", "and offers nothing more to press")
	await wait_seconds(ObjectCard.BREAK_SEC + 0.3)
	assert_null(_ui._object_panel._card_layer, "then the card goes, with a machine still standing beside it")
	assert_eq(_ui._object_panel._row.get_child_count(), 1, "and only the survivor is on the page")
	ObjectSystem.live.clear()
	ObjectSystem.objects_changed.emit()

# The owner, 18 Nov 2026: Completed Game and LOST A RUN side by side (it was
# Escape, 11 Nov), with Escape on a row of its own under them.
func test_completed_game_and_lost_a_run_share_one_row() -> void:
	assert_eq(_ui._done_btn.get_parent(), _ui._attempt_wrap.get_parent(), "one row")
	assert_true(_ui._done_btn.get_parent() is HBoxContainer, "side by side")
	assert_eq(_ui._done_btn.size_flags_stretch_ratio, _ui._attempt_wrap.size_flags_stretch_ratio,
		"in equal halves")
	assert_ne(_ui._escape_btn.get_parent(), _ui._done_btn.get_parent(), "Escape has its own row")
	assert_true(_ui._done_btn.text.contains("Completed Game"), "same label")
	assert_true(_ui._escape_btn.text.contains("Escape this game"), "and the same on the other")

# The owner, 11 Nov 2026: a chest bought on the location screen (Dark Room, The
# Chest) pops up ABOVE that screen, not under it and not after the game.
func test_a_chest_bought_on_the_location_screen_opens_above_it() -> void:
	# The suite runs with the location roster empty (test/pre_run_hook.gd); the
	# real one is kept on Data's meta for the tests that are about locations.
	var all: Dictionary = Data.get_meta("all_locations", {})
	var dark: LocationData = all.get(&"dark_room")
	assert_not_null(dark)
	if dark == null:
		return
	Data._locations[dark.id] = dark
	GameLoop2.location_tier = dark.tier
	GameLoop2.enter_location(dark)
	GameState.max_hp = 20
	GameState.hp = 20
	var popup = _ui.show_location(false)
	assert_not_null(popup)
	assert_true(popup.use_action(0), "the trade is taken")
	await wait_frames(3)
	var layer: CanvasLayer = _ui.get_node_or_null("LocationChestLayer")
	assert_not_null(layer, "the chest opens at once, game in play or not")
	if layer == null:
		popup.close()
		Data._locations.clear()
		GameLoop2.location_id = &""
		return
	assert_gt(layer.layer, popup.get_parent().layer, "on a layer above the location screen")
	assert_true(is_instance_valid(popup) and popup.is_inside_tree(),
		"which is still there underneath")
	assert_eq(GameState.pending_chests, 0, "and the chest is the one on screen")
	# A CHEST IS LOOT (ChestLoot): it is offered on the loot screen, as a chest.
	var modal = layer.get_child(0)
	assert_true(modal is LootDropModal, "offered on the loot screen")
	assert_true(ChestLoot.is_chest(modal._offers[0]) if modal is LootDropModal else false,
		"as a chest")
	modal.leave()
	await wait_frames(2)
	assert_null(_ui.get_node_or_null("LocationChestLayer"), "closing it takes the layer away")
	assert_true(is_instance_valid(popup), "and lands back on the location")
	popup.close()
	Data._locations.clear()
	GameLoop2.location_id = &""
	GameLoop2.location_unseen = false

# The owner, 11 Nov 2026: the Fallen is a tab in the History, not a button over
# the grid.
func test_the_fallen_is_a_tab_of_the_history_not_a_button_over_the_grid() -> void:
	var slime: GoalEnemyData = Data.all_goal_enemies()[0]
	GameLoop2.graveyard.append({"enemy": slime, "game": &""})
	_ui._board.refresh_toolbar()
	assert_false(Page.text_of(_ui._board).contains("Fallen"),
		"nothing over the grid says Fallen")
	var screen = _ui.open_history()
	assert_true(Page.text_of(screen).contains("Fallen (%d)" % GameLoop2.graveyard.size()),
		"the History carries the tab: %s" % Page.text_of(screen))
	assert_eq(screen.tab, &"log", "it opens on what happened")
	screen.show_tab(&"fallen")
	assert_true(Page.text_of(screen).contains(slime.display_name),
		"and the tab lists what fell: %s" % Page.text_of(screen))
	screen.close()

func test_the_history_groups_the_run_by_the_game_it_was_standing_on() -> void:
	var here: StringName = GameState.current_game_id
	GameLog.add("a thing that happened here")
	var stops: Array = GameLog.by_stop()
	assert_gt(stops.size(), 0, "the run has at least one stop")
	assert_eq(StringName(stops[0]["game"]), here,
		"and the newest stop is where the run is standing")
	var texts: Array = []
	for e in (stops[0]["lines"] as Array):
		texts.append(String(e["text"]))
	assert_true(texts.has("a thing that happened here"), "carrying its lines: %s" % [texts])

# Going back to a game is a decision the player made and paid a Dash for, so the
# second visit is its own group rather than being folded into the first.
func test_a_second_visit_to_a_game_is_its_own_stop() -> void:
	var a: StringName = GameState.current_game_id
	var away: StringName = _neighbour_of_here()
	if away == &"" or away == a:
		pending("the run did not reach this case (no neighbour to step to)")
		return
	GameLog.add("first visit")
	GameState.set_current_game(away)
	GameLog.add("the trip away")
	GameState.set_current_game(a)
	GameLog.add("second visit")
	var stops: Array = GameLog.by_stop()
	var at_a: int = 0
	for stop in stops:
		if StringName(stop["game"]) == a:
			at_a += 1
	assert_eq(at_a, 2, "two separate stops at the same game, not one folded pair")

# What committing to a game writes — the shields it grants, the bodies that walk
# on, the Twitch reminder — belongs to THAT game's stop. `pick` commits the game
# before it moves the run there, so those lines used to be filed under the game
# just left, and the History screen showed "Switch your Twitch category to X"
# under the game before X.
func test_what_arriving_at_a_game_writes_is_filed_under_that_game() -> void:
	if _ui._phase != OVERWORLD.Phase.SELECT or _ui.offer_count() == 0:
		pending("the run did not reach an offering")
		return
	var left: StringName = GameState.current_game_id
	var slot: StringName = _ui._choices[0]["slot"]
	if slot == left:
		pending("the first card is the game the run stands on")
		return
	_ui.pick(0)
	assert_eq(GameState.current_game_id, slot, "the run moved where it was sent")
	var stops: Array = GameLog.by_stop()
	assert_eq(StringName(stops[0]["game"]), slot, "the newest stop is the arrival")
	var shields_at_arrival: bool = false
	for e in (stops[0]["lines"] as Array):
		if String(e["text"]).contains("one hit stopped each"):
			shields_at_arrival = true
	assert_true(shields_at_arrival, "and it carries the shields committing granted")
	# The reminder is matched WHOLE (it is the line, `Overworld2` writes nothing
	# after the name). `contains` matched a prefix: leaving Cataclysm: Dark Days
	# Ahead for Cataclysm found "→ Cataclysm" inside the left game's own, correct
	# "→ Cataclysm: Dark Days Ahead", one run in ten or so.
	var reminder: String = "📺  Twitch category → %s" % Data.get_game(slot).display_name
	for stop in stops.slice(1):
		if StringName(stop["game"]) != left:
			continue
		for e in (stop["lines"] as Array):
			assert_ne(String(e["text"]).strip_edges(), reminder.strip_edges(),
				"the arrival's reminder is not filed under the game left")
	assert_eq(GameLog.arriving_at, &"", "and the log is back to stamping where the run stands")

# THE BIN STAYS ON SCREEN WHEN A TABLE IS SQUEEZED. The Potion Lab's bench is
# taller than the event has room for, so the event shrinks the table and the
# table scrolls — and the bin, at the foot of the pack INSIDE that scroll, was cut
# in half below the fold. It is pinned under the scroll now.
func test_the_potion_labs_bin_is_not_inside_the_tables_scroll() -> void:
	_ui.open_event(Data.get_event2(&"potion_lab"))
	await wait_frames(30)
	var modal = _ui._event_modal
	if modal == null or modal._loot_section == null:
		pending("the lab did not open with a table")
		return
	var scroll: ScrollContainer = modal._loot_section._body_scroll
	var bins: Array = modal.find_children("*", "LootTrash", true, false)
	assert_eq(bins.size(), 1, "the table has its bin")
	assert_false(scroll.is_ancestor_of(bins[0]), "and it is not inside the scroll")
	var r: Rect2 = (bins[0] as Control).get_global_rect()
	assert_true(_ui.get_viewport().get_visible_rect().encloses(r),
		"it is whole and on screen: %s" % r)

func test_a_new_run_takes_the_old_ones_toasts_off_the_page() -> void:
	var note := "a notice about the old run"
	_ui._toasts._on_notified(note, Color.WHITE)
	assert_true(_toast_texts().has(note), "the toast is up")
	_ui.start_run()
	await wait_frames(2)
	assert_false(_toast_texts().has(note), "and the old run's toast went with it")

func _toast_texts() -> Array:
	var out: Array = []
	for t in _ui._toasts._stack.get_children():
		for l in (t as Node).find_children("*", "Label", true, false):
			out.append((l as Label).text)
	return out

func test_a_new_run_takes_the_old_ones_history_off_the_page() -> void:
	_ui.open_history()
	assert_not_null(_ui._history_screen)
	_ui.start_run()
	await wait_frames(2)
	assert_null(_ui._history_screen,
		"a record of a run that no longer exists does not stay on screen")

# --- the Twitch category reminder ------------------------------------------
#
# The run's whole loop is leaving the program to go and play a REAL game, so
# committing to one is the moment the stream's category stops naming what is on
# screen — and it is a mistake with no symptom on this side of it. These pin the
# reminder to the COMMIT, which is the only moment it is worth saying.

func _twitch_lines() -> Array:
	var out: Array = []
	for n in Notifications.history:
		var text: String = String(n.get("text", ""))
		if text.contains("Twitch category"):
			out.append(text)
	return out

func test_picking_a_game_reminds_you_to_change_the_twitch_category() -> void:
	Settings.twitch_reminder = true
	Notifications.clear()
	var target: GameData = _ui._choices[0]["game"]
	_pick_enemies(0)
	var lines: Array = _twitch_lines()
	assert_eq(lines.size(), 1, "exactly one reminder for one game: %s" % [lines])
	# THE GAME'S NAME IS THE CATEGORY. A reminder that does not say what to switch
	# TO leaves the streamer to go and look it up, which is most of the chore.
	assert_true(String(lines[0]).contains(target.display_name),
		"the reminder names the game being played: %s" % [lines])

func test_the_reminder_is_off_when_the_setting_is() -> void:
	Settings.twitch_reminder = false
	Notifications.clear()
	_pick_enemies(0)
	Settings.twitch_reminder = true
	assert_eq(_twitch_lines(), [], "a player who does not stream is not nagged")

# The reminder rides the same transient channel the escort does, so it must not
# be the thing that stops a run: picking still commits, whatever the setting is.
func test_the_reminder_does_not_change_what_picking_does() -> void:
	Settings.twitch_reminder = false
	var target: StringName = _ui._choices[0]["game"].id
	_pick_enemies(0)
	Settings.twitch_reminder = true
	assert_eq(GameState.current_game_id, target, "the pick still travelled")
	assert_true(GameLoop2.has_arrivals(), "and still spawned the game's enemy")

# ===========================================================================
# WHEN A GOAL CAN BE ANSWERED, AND HOW MANY TIMES (§7.7)
#
# The `goals` sheet is the source for every goal in the game now, and it
# authors two things the checklist used to decide for itself:
#
#   Ticked   `any time` (99 goals) or `game beaten` (35). A restriction like
#            "Beat a game without using magic" is not true until the game is
#            beaten, so its box arms and disarms freely and the report is what
#            cashes it — the same shape the status and level-up rows have.
#   Count    blank, or 2+. A counted goal is a `+` counter rather than a tick
#            box, and only the press that reaches the target resolves anything.
#
# These tests ARRANGE the body rather than hoping the offering rolls one: the
# roster has 14 `game beaten` bodies and 7 counted ones out of 111, so a test
# that waited for one would be a test that almost never ran.
# ===========================================================================

# Put `enemy_id`'s resource onto the first body standing on the board, and return
# that body's instance. The board is otherwise left exactly as the pick made it,
# so what is under test is the GOAL and not a hand-built board.
func _make_front_body(enemy_id: StringName) -> int:
	if GameLoop2.stack.is_empty():
		return 0
	var e: GoalEnemyData = Data.get_goal_enemy_any(enemy_id)
	if e == null:
		return 0
	# A FRESH BODY of that enemy, not the old body wearing it. The random offering
	# stands a boss about one run in seven, and a body can arrive shielded, with
	# revives, a phase or an ability's fields; keeping those under a new enemy made
	# "a 1-Health body" take more than its goal to clear, now and then, in a full
	# run. Only where it stands and who it is survive the swap.
	var body: Dictionary = GameLoop2.stack[0]
	for k in body.keys():
		if not k in ["instance", "col", "row"]:
			body.erase(k)
	body["enemy"] = e
	body["health"] = maxi(1, e.health)
	body["max_health"] = maxi(1, e.health)
	body["shield"] = 0
	body["statuses"] = {}
	body["progress"] = 0
	_ui._populate_play_panel()
	return int(GameLoop2.stack[0]["instance"])

# The checklist row bound to `instance`, as {check, counter buttons} — or {} when
# no row is about that body.
func _row_check(instance: int):
	for f in _ui._fulfil_checks:
		if int(f["instance"]) == instance:
			return f["check"]
	return null

# Every Button under the checklist whose label is `glyph`.
func _count_buttons(glyph: String) -> Array:
	var out: Array = []
	var stack: Array = [_ui._verify_box]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and (n as Button).text == glyph:
			out.append(n)
		for c in n.get_children():
			stack.append(c)
	return out

func test_a_counted_goal_draws_a_counter_instead_of_a_tick_box() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"attack_fly")     # "Defeat 3 bugs", Count 3
	if inst == 0:
		pending("the board had no body to make a counted one of")
		return
	assert_eq(GameLoop2.goal_target(inst), 3, "the sheet's Count reached the body")
	assert_true(GameLoop2.goal_is_counted(inst), "…and it reads as counted")
	var cb = _row_check(inst)
	assert_not_null(cb, "the body still has a row")
	assert_false(cb.visible,
		"a counted row's box is state, not a control — the counter is the control")
	assert_string_contains(Page.text_of(_ui._verify_box), "0 / 3",
		"the row opens at zero of three")
	assert_eq(_count_buttons("+").size(), 1, "one + to press")
	assert_eq(_count_buttons("−").size(), 1,
		"the − is there from the start, holding its place")
	assert_true(_count_buttons("−")[0].disabled,
		"…but darkened, with nothing to take back at zero")

func test_pressing_plus_short_of_the_target_asks_nothing_and_spends_nothing() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"attack_fly")
	if inst == 0:
		pending("the board had no body to make a counted one of")
		return
	var standing: int = GameLoop2.stack.size()
	_count_buttons("+")[0].pressed.emit()
	assert_null(_ui.get_node_or_null("Confirm"),
		"the first of three presses has nothing irreversible to ask about")
	assert_eq(GameLoop2.goal_progress(inst), 1, "the tally moved")
	assert_eq(GameLoop2.stack.size(), standing, "and the body took no hit")
	# The row is rebuilt DEFERRED (`_rebuild_soon`), and a test never reaches the
	# frame that would flush it — so the repaint is asked for by hand here, the
	# same way `_make_front_body` does.
	_ui._populate_play_panel()
	assert_string_contains(Page.text_of(_ui._verify_box), "1 / 3",
		"the row says so")

func test_the_press_that_reaches_the_target_confirms_and_resolves() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"attack_fly")
	if inst == 0:
		pending("the board had no body to make a counted one of")
		return
	_count_buttons("+")[0].pressed.emit()
	_count_buttons("+")[0].pressed.emit()
	assert_null(_ui.get_node_or_null("Confirm"), "two presses, no question yet")
	assert_eq(GameLoop2.goal_progress(inst), 2)
	_count_buttons("+")[0].pressed.emit()
	assert_not_null(_ui.get_node_or_null("Confirm"),
		"the third press is the irreversible one, so it asks")
	_say_yes(_ui)
	assert_true(GameLoop2.entry_for(inst).is_empty(),
		"a 1-Health body answered three times is off the board")

# …and saying No leaves the tally where it was, exactly as No leaves a tick box
# unticked. The counter is the one thing on this list that has not spent
# anything yet, so a declined confirm must not bank the press.
func test_declining_the_last_press_leaves_the_tally_short() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"attack_fly")
	if inst == 0:
		pending("the board had no body to make a counted one of")
		return
	_count_buttons("+")[0].pressed.emit()
	_count_buttons("+")[0].pressed.emit()
	_count_buttons("+")[0].pressed.emit()
	_say_no(_ui)
	assert_eq(GameLoop2.goal_progress(inst), 2,
		"the press that was declined was not banked")
	assert_false(GameLoop2.entry_for(inst).is_empty(), "and the body is standing")

func test_minus_takes_a_press_back_while_the_goal_is_unfinished() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"attack_fly")
	if inst == 0:
		pending("the board had no body to make a counted one of")
		return
	_count_buttons("+")[0].pressed.emit()
	_ui._populate_play_panel()
	assert_false(_count_buttons("−")[0].disabled, "now there is something to undo")
	_count_buttons("−")[0].pressed.emit()
	assert_eq(GameLoop2.goal_progress(inst), 0, "the misclick came back")
	_ui._populate_play_panel()
	assert_true(_count_buttons("−")[0].disabled, "and there is nothing left to undo")

# ONE REBUILD A PRESS (the test bot, 10 Dec 2026). The page's repaint rebuilds
# the list when the tally it shows is behind; the list then rebuilt itself again,
# and with 100 bodies on the board each rebuild was ~200 ms. A press the page has
# already repainted owes nothing more; one it could not repaint at once (a second
# press in the same frame) still catches up.
func test_a_press_of_plus_rebuilds_the_list_once() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"attack_fly")
	if inst == 0:
		pending("the board had no body to make a counted one of")
		return
	await get_tree().process_frame
	_count_buttons("+")[0].pressed.emit()
	assert_eq(GameLoop2.goal_progress(inst), 1)
	assert_string_contains(Page.text_of(_ui._verify_box), "1 / 3",
		"the page's repaint rebuilt the row at once")
	assert_false(_ui._checklist._rebuild_owed, "so no second rebuild is owed")
	_count_buttons("+")[0].pressed.emit()
	assert_eq(GameLoop2.goal_progress(inst), 2, "a second press in the same frame")
	assert_true(_ui._checklist._rebuild_owed or _ui._loop_refresh_owed,
		"the page could not repaint it at once, so a rebuild is owed")
	await get_tree().process_frame
	assert_string_contains(Page.text_of(_ui._verify_box), "2 / 3", "and it caught up")
	await get_tree().process_frame
	_count_buttons("−")[0].pressed.emit()
	assert_eq(GameLoop2.goal_progress(inst), 1)
	assert_string_contains(Page.text_of(_ui._verify_box), "1 / 3",
		"a press of − is one rebuild too")
	assert_false(_ui._checklist._rebuild_owed)

# A COUNTED TALLY SURVIVES THE WALK TO THE NEXT GAME. A goal can be answered in
# any later game (§2), so three bugs need not all be in one — and a counter that
# reset every time the player moved on would be a counter nobody could finish.
func test_a_counted_tally_persists_into_the_next_game() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"attack_fly")
	if inst == 0:
		pending("the board had no body to make a counted one of")
		return
	_count_buttons("+")[0].pressed.emit()
	assert_eq(GameLoop2.goal_progress(inst), 1)
	_ui.report(false)                 # walked away without beating it
	_ui._end_resolve()
	assert_eq(GameLoop2.goal_progress(inst), 1,
		"the bug you already killed is still killed")

# …and it survives a save/load, for the same reason: the tally is something the
# player built up, not something that can be read back off the sheet.
func test_a_counted_tally_survives_a_reload() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"attack_fly")
	if inst == 0:
		pending("the board had no body to make a counted one of")
		return
	_count_buttons("+")[0].pressed.emit()
	_count_buttons("+")[0].pressed.emit()
	var saved: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	GameLoop2.restore(saved)
	assert_eq(GameLoop2.goal_progress(inst), 2,
		"two of the three came back with the save")

# --- `Ticked: game beaten` -------------------------------------------------

func test_a_game_beaten_goal_does_not_resolve_when_it_is_ticked() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"chosen")   # "Beat a game without using magic"
	if inst == 0:
		pending("the board had no body to make a game-beaten one of")
		return
	var e: GoalEnemyData = GameLoop2.entry_for(inst)["enemy"]
	assert_true(e.settled_by_beating(), "the sheet's Ticked reached the body")
	var cb = _row_check(inst)
	assert_not_null(cb, "it still has a row")
	cb.button_pressed = true
	assert_null(_ui.get_node_or_null("Confirm"),
		"nothing is being resolved, so nothing is asked")
	assert_false(GameLoop2.entry_for(inst).is_empty(),
		"the body is still standing — the game has not been beaten yet")
	assert_true(GameLoop2.row_armed("goal:%d" % inst),
		"the tick is held, the way a winning-run row's is")

# …and unticking it costs nothing, which is the whole point of arming.
func test_a_game_beaten_goal_unticks_freely() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"chosen")
	if inst == 0:
		pending("the board had no body to make a game-beaten one of")
		return
	var cb = _row_check(inst)
	cb.button_pressed = true
	cb.button_pressed = false
	assert_false(GameLoop2.row_armed("goal:%d" % inst), "taken straight back")

# THE REPORT IS WHAT CASHES IT — and only a report that beat the game.
func test_beating_the_game_cashes_a_ticked_game_beaten_goal() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"chosen")
	if inst == 0:
		pending("the board had no body to make a game-beaten one of")
		return
	_row_check(inst).button_pressed = true
	_ui.report(true)
	_ui._end_resolve()
	assert_true(GameLoop2.entry_for(inst).is_empty(),
		"the game was beaten, so the goal was met and the body went down")

func test_losing_the_game_does_not_cash_a_ticked_game_beaten_goal() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"chosen")
	if inst == 0:
		pending("the board had no body to make a game-beaten one of")
		return
	_row_check(inst).button_pressed = true
	_ui.report(false)                 # did not beat it
	_ui._end_resolve()
	assert_false(GameLoop2.entry_for(inst).is_empty(),
		"'Beat a game without using magic' is not answered by a game you did not beat")

# The row is mirrored into the review inside the Completed Game confirm, which is
# where these rows are last askable — the same treatment the status goals and the
# level-up get, because they settle at the same moment.
func test_a_game_beaten_goal_is_in_the_completed_game_review() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"chosen")
	if inst == 0:
		pending("the board had no body to make a game-beaten one of")
		return
	var review: Control = _ui._checklist.winning_run_review()
	assert_not_null(review, "there is a review to show")
	var e: GoalEnemyData = GameLoop2.entry_for(inst)["enemy"]
	assert_string_contains(Page.text_of(review), e.display_name,
		"the body whose goal the win settles is in the review")
	# …AND IT LEADS WITH THE BODY'S PORTRAIT, like every other row in there leads
	# with the picture its checklist row leads with. Without this the mirrored row
	# is the one line in the review with nothing in front of it, which is exactly
	# what `test_the_review_rows_carry_the_pictures_their_checklist_rows_do`
	# exists to stop.
	var pictured := false
	for line in review.get_children():
		if line is HBoxContainer and not _texture_rects_under(line).is_empty() \
				and Page.text_of(line).contains(e.display_name):
			pictured = true
	assert_true(pictured, "the mirrored row wears %s's own portrait" % e.display_name)

# An ANY-TIME goal is untouched by all of this: it still resolves the second it
# is confirmed, mid-game, with no wait for a win.
func test_an_any_time_goal_still_resolves_on_the_spot() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"stalker")   # "Become undetectable", any time
	if inst == 0:
		pending("the board had no body to make an any-time one of")
		return
	var e: GoalEnemyData = GameLoop2.entry_for(inst)["enemy"]
	assert_false(e.settled_by_beating(), "this one is any time")
	_tick(_row_check(inst))
	assert_true(GameLoop2.entry_for(inst).is_empty(),
		"confirmed mid-game, resolved mid-game")


# THE HEADER AND THE RECORD NAME THE SAME MOMENT, so they must use the same
# words. The checklist's section header and the two ledger lines (a status
# objective's and the level-up's) are three separate literals ON PURPOSE — the
# loop does not get to depend on the checklist, and the checklist must not reach
# into the loop for a word — so nothing but this stops them drifting into three
# different descriptions of one thing.
#
# They used to say "On a winning run". They say "When beating a game" now,
# because "run" was doing two jobs: the run you WIN (this one) and the run you
# happen to be playing when you tick an `any time` goal, which can be any run at
# all and is what an enemy-side status clause talks about.
func test_the_winning_run_header_and_the_ledger_use_the_same_words() -> void:
	assert_eq(ReportChecklist.WINNING_RUN_HEAD,
		"%s:" % GameLoop2.BEATING_A_GAME,
		("the checklist header and the run ledger describe the same moment — "
		+ "change both or neither"))

# ===========================================================================
# THE TWO SECTIONS ARE THE SHEET'S TWO `Ticked` VALUES (§7.7)
#
# The checklist splits by WHEN a row settles, not by what owns it. That used to
# be the same thing — every body resolved on the spot, so "Enemies" and
# "settled at the end" picked out the same rows — and stopped being the same
# thing when `Ticked: game beaten` made 14 of the 111 bodies arm instead. Those
# rows now sit under the header that names the moment they are answered, and the
# other head is named for the sheet's other value.
# ===========================================================================

func test_a_game_beaten_body_sits_under_the_winning_run_header() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"chosen")
	if inst == 0:
		pending("the board had no body to make a game-beaten one of")
		return
	var head: int = _row_index(ReportChecklist.WINNING_RUN_HEAD)
	var any_time: int = _row_index(ReportChecklist.ANY_TIME_HEAD)
	var goal: int = _row_index(GameLoop2.entry_goal(GameLoop2.entry_for(inst)))
	assert_gt(head, -1, "the winning-run header is on the list")
	assert_gt(goal, head, "and the body's goal is under it")
	if any_time > -1:
		assert_lt(goal, any_time,
			"…above the any-time header, not below it with the rows that resolve now")

func test_an_any_time_body_sits_under_the_any_time_header() -> void:
	_pick_solo(0)
	var inst: int = _make_front_body(&"stalker")     # "Become undetectable"
	if inst == 0:
		pending("the board had no body to make an any-time one of")
		return
	var any_time: int = _row_index(ReportChecklist.ANY_TIME_HEAD)
	var goal: int = _row_index(GameLoop2.entry_goal(GameLoop2.entry_for(inst)))
	assert_gt(any_time, -1, "the any-time header is on the list")
	assert_gt(goal, any_time, "and a goal you can answer now is under it")

# THE ROWS THAT ARM WEAR A DIFFERENT BOX FROM THE ROWS THAT RESOLVE. Every box
# on this list looked the same while one of them killed an enemy on the spot and
# the other only held a claim — so the arming ones carry the round icon
# (UITheme.check_icon's `armed` shape) as an override on the row itself.
func test_an_arming_row_wears_the_round_box_and_a_resolving_one_does_not() -> void:
	_pick_solo(0)
	var armed: int = _make_front_body(&"chosen")
	if armed == 0:
		pending("the board had no body to make a game-beaten one of")
		return
	var armed_box: CheckBox = _row_check(armed)
	assert_not_null(armed_box, "the game-beaten row has a box")
	assert_true(armed_box.has_theme_icon_override("unchecked"),
		"a row that only arms says so with its own box")
	# …and the same body made any-time keeps the shared square one.
	var now: int = _make_front_body(&"stalker")
	var now_box: CheckBox = _row_check(now)
	assert_not_null(now_box, "the any-time row has a box")
	assert_false(now_box.has_theme_icon_override("unchecked"),
		"a row that resolves on the spot wears the theme's own box")

# --- the boss warning above the grid (§3.2, §19.6) ------------------------------

func test_the_board_warns_when_a_lost_run_could_bring_the_boss() -> void:
	_pick_enemies(0)
	assert_eq(_ui._phase, OVERWORLD.Phase.PLAYING, "a game is in play")
	GameState.spawn_events = RunDifficulty.GAMES_PER_TIER - 1
	GameLoop2.lost_run_spawn_ladder = GameLoop2.LOST_RUN_SPAWN_CHANCES.duplicate()
	GameLoop2.lost_run_spawn_step = 1
	_ui._board.refresh()
	assert_true(_ui._board._boss_warning.visible, "the warning is up")
	assert_true(_ui._board._boss_warning.text.contains("50%"),
		"and it names the chance: %s" % _ui._board._boss_warning.text)
	assert_false(_ui._board._pressure_small.visible,
		"in the small print's row, so the page is no taller for it")
	GameState.spawn_events = 0
	_ui._board.refresh()
	assert_false(_ui._board._boss_warning.visible, "and it is gone when the boss is further off")
	Page.leave_post_game(_ui)

# ==========================================================================
# The stream-clarity pass
# ==========================================================================

# Stand `n` copies of one plain, one-cell, abilities-free body on an otherwise
# cleared board, on the report step, and return their instances.
func _stand_identical(n: int) -> Array:
	_pick_solo(0)
	_clear_board()
	# NOTHING THAT SPLITS A GROUP. A body carrying a status, or a clause the
	# player's own statuses hang on every goal, is never folded into a group
	# (ReportChecklist.groupable) — and the opening game's event is random, so the
	# one run in many that handed the player a clause status left these bodies a
	# row each (CI, 6 Nov 2026). Arranged rather than hoped for.
	GameState.player_statuses.clear()
	GameState.timed_statuses.clear()
	var monkey: GoalEnemyData = Data.get_goal_enemy_any(&"monkey")
	var out: Array = []
	for i in range(n):
		var inst: int = GameLoop2.spawn_to_stack(monkey)
		if inst > 0:
			out.append(inst)
	for entry in GameLoop2.stack:
		entry["statuses"] = {}
	_disarm_board()
	_ui._populate_play_panel()
	return out

func test_identical_bodies_share_one_checklist_row() -> void:
	var bodies: Array = _stand_identical(3)
	if bodies.size() < 3:
		pending("the board did not take three bodies")
		return
	assert_eq(_ui._fulfil_checks.size(), 3, "one box per body")
	var holders: Dictionary = {}
	var listed: Array = []
	for f in _ui._fulfil_checks:
		holders[(f["check"] as Control).get_parent()] = true
		listed.append(int(f["instance"]))
	assert_eq(holders.size(), 1,
		"three of the same body with the same goal are ONE row, not three")
	assert_eq(_ui._checklist.goal_launchers.size(), 1, "…with one box a player ticks")
	for inst in bodies:
		assert_true(listed.has(int(inst)), "…and each body keeps its own box behind it")

# THE GROUP'S ROW LIGHTS EVERY BODY IT STANDS FOR: it is one row for all of them.
func test_a_group_row_lights_every_body_it_stands_for() -> void:
	var bodies: Array = _stand_identical(3)
	if bodies.size() < 3:
		pending("the board did not take three bodies")
		return
	assert_eq(_ui._checklist.goal_launchers.size(), 1, "one group row")
	var launcher: CheckBox = _ui._checklist.goal_launchers[0]["check"]
	launcher.mouse_entered.emit()
	var lit: Array = _ui._board._highlighted.keys()
	lit.sort()
	var want: Array = bodies.duplicate()
	want.sort()
	assert_eq(lit, want, "hovering the row lights all three on the board")
	_ui._checklist.light_bodies([])

# A TICK ON A GROUP ASKS WHICH BODY, ON THE BOARD (the owner, 11 Dec 2026): the
# Old Beggar's pick, the group's bodies its candidates, and the one clicked is the
# one whose goal resolves.
func test_ticking_a_group_row_asks_which_body_on_the_board() -> void:
	var bodies: Array = _stand_identical(3)
	if bodies.size() < 3:
		pending("the board did not take three bodies")
		return
	var launcher: CheckBox = _ui._checklist.goal_launchers[0]["check"]
	launcher.button_pressed = true
	var pick = _ui.owned_pick()
	assert_not_null(pick, "the tick opens a pick")
	if pick == null:
		return
	var cands: Array = pick.candidates.duplicate()
	cands.sort()
	var want: Array = bodies.duplicate()
	want.sort()
	assert_eq(cands, want, "…of the group's bodies")
	assert_eq(_ui._board.aim_use(), &"pick", "…on the board")
	assert_string_contains(Page.text_of(pick), "on the board", "and the banner says where")
	var chosen: int = int(bodies[1])
	pick.choose(chosen)
	_say_yes(_ui)
	await wait_frames(3)
	for inst in bodies:
		assert_eq(ReportChecklist.body_done(int(inst)), int(inst) == chosen,
			"only the body clicked is cleared (%d)" % int(inst))
	assert_eq(_ui._checklist.goal_launchers.size(), 1, "the other two are still one row")
	assert_eq((_ui._checklist.goal_launchers[0]["group"] as Array).size(), 2)

# BACKING OUT OF THE PICK TICKS NOTHING, and the row's box goes back.
func test_backing_out_of_a_group_pick_ticks_nothing() -> void:
	var bodies: Array = _stand_identical(2)
	if bodies.size() < 2:
		pending("the board did not take two bodies")
		return
	var launcher: CheckBox = _ui._checklist.goal_launchers[0]["check"]
	launcher.button_pressed = true
	var pick = _ui.owned_pick()
	assert_not_null(pick, "the tick opens a pick")
	if pick == null:
		return
	pick.cancel()
	await wait_frames(2)
	assert_null(_ui.owned_pick(), "the pick is gone")
	assert_false(launcher.button_pressed, "the row's box is unticked again")
	for inst in bodies:
		assert_false(ReportChecklist.body_done(int(inst)), "and no body was cleared")

# Stand three plain monkeys carrying `statuses`, and a fourth whose statuses
# differ (`odd`), rebuilt into the checklist. Returns [the three, the fourth].
func _stand_statused(statuses: Dictionary, odd: Dictionary) -> Array:
	var bodies: Array = _stand_identical(4)
	if bodies.size() < 4:
		return []
	for entry in GameLoop2.stack:
		entry["statuses"] = (odd if int(entry["instance"]) == int(bodies[3]) else statuses).duplicate()
	_ui._populate_play_panel()
	return [bodies.slice(0, 3), int(bodies[3])]

# BODIES WITH THE SAME STATUSES SHARE A ROW (the owner, 11 Dec 2026). They kept a
# row each, which on the test bot's Batsaac run was 961 rows for 382 bodies. The
# same statuses at the same stacks are the same rows word for word; a different
# stack is not.
func test_bodies_with_the_same_statuses_share_a_row_and_different_ones_do_not() -> void:
	var got: Array = _stand_statused({&"burn": 1, &"bleed": 1}, {&"burn": 2, &"bleed": 1})
	if got.is_empty():
		pending("the board did not take four bodies")
		return
	var three: Array = got[0]
	var odd: int = got[1]
	var cl = _ui._checklist
	assert_eq(cl.goal_launchers.size(), 1, "the three alike are one row")
	var grouped: Array = (cl.goal_launchers[0]["group"] as Array).duplicate()
	grouped.sort()
	var want: Array = three.duplicate()
	want.sort()
	assert_eq(grouped, want, "…and the odd one is not in it")
	var visible_goal: int = 0
	for f in _ui._fulfil_checks:
		if (f["check"] as Control).is_visible_in_tree():
			visible_goal += 1
			assert_eq(int(f["instance"]), odd, "the odd one has a row of its own")
	assert_eq(visible_goal, 1)
	# The group's way out (Burn) and bonus (Bleed) are drawn ONCE, as launchers.
	assert_eq(cl.row_launchers.size(), 2, "one way-out row and one bonus row for the group")
	assert_eq(cl.instead_checks.size(), 4, "every body still has its own way-out box")
	assert_eq(cl.bonus_checks.size(), 4, "…and its own bonus box")
	# THE BOARD SAYS WHICH ARE CHOICES: the group's goal row opens a pick of the
	# three, which are ringed over their art, and the odd one is dimmed.
	(cl.goal_launchers[0]["check"] as CheckBox).button_pressed = true
	assert_not_null(_ui.owned_pick(), "the tick opens a pick")
	var shown := func(inst: int, ring_name: String) -> bool:
		var node: Control = _ui._board._enemy_nodes.get(inst)
		if node == null:
			return false
		var badges: Control = node.get_meta("badges")
		return badges.find_children(ring_name + "*", "", false, false).any(
			func(r): return (r as Control).visible)
	for inst in three:
		if _ui._board._enemy_nodes.has(int(inst)):
			assert_true(shown.call(int(inst), "CandidateRing"), "a choice is ringed (%d)" % int(inst))
			assert_false(shown.call(int(inst), "PickVeil"), "…and not dimmed")
	assert_true(_ui._board._enemy_nodes.has(odd), "the odd body is drawn on the board")
	assert_true(shown.call(odd, "PickVeil"), "the body that is not a choice is dimmed")
	assert_false(shown.call(odd, "CandidateRing"), "…and not ringed")
	_ui.owned_pick().cancel()

# A GROUP'S BONUS ROW ARMS THE BODY PICKED, and only it: that body's rows are not
# its twins' any more, so it moves onto rows of its own, ticked, where it can be
# seen and taken back.
func test_a_groups_bonus_row_arms_the_body_picked_and_splits_it_off() -> void:
	var got: Array = _stand_statused({&"bleed": 1}, {&"bleed": 1})
	if got.is_empty():
		pending("the board did not take four bodies")
		return
	var four: Array = (got[0] as Array) + [got[1]]
	var cl = _ui._checklist
	assert_eq(cl.row_launchers.size(), 1, "the four share one bonus row")
	var launcher: CheckBox = cl.row_launchers[0]["check"]
	launcher.button_pressed = true
	var pick = _ui.owned_pick()
	assert_not_null(pick, "the tick asks which body")
	if pick == null:
		return
	var chosen: int = int(four[2])
	pick.choose(chosen)
	await wait_frames(3)
	for inst in four:
		assert_eq(GameLoop2.bonus_armed(int(inst), &"bleed"), int(inst) == chosen,
			"the bonus is armed on the body clicked only (%d)" % int(inst))
	cl = _ui._checklist
	assert_eq(cl.goal_launchers.size(), 1, "the other three are still a group")
	assert_eq((cl.goal_launchers[0]["group"] as Array).size(), 3)
	var own: CheckBox = null
	for b in cl.bonus_checks:
		if int(b["instance"]) == chosen and (b["check"] as Control).is_visible_in_tree():
			own = b["check"]
	assert_not_null(own, "the armed body has a bonus row of its own")
	if own != null:
		assert_true(own.button_pressed, "…shown ticked")

func test_one_tick_on_a_group_answers_exactly_one_body() -> void:
	var bodies: Array = _stand_identical(3)
	if bodies.size() < 3:
		pending("the board did not take three bodies")
		return
	var standing: int = GameLoop2.stack.size()
	_tick(_ui._fulfil_checks[0]["check"])
	await wait_frames(3)
	var answered: int = 0
	for inst in bodies:
		if ReportChecklist.body_done(int(inst)):
			answered += 1
	assert_eq(answered, 1, "one deed, one body — the tick answers for ONE of the three")
	assert_eq(GameLoop2.stack.size(), standing - 1, "and a one-hit body comes off the board")
	assert_eq(_ui._fulfil_checks.size(), 2, "the other two keep a box each")
	for f in _ui._fulfil_checks:
		assert_false(f["check"].disabled, "and both are still open")

func test_a_standing_group_shows_its_count() -> void:
	var bodies: Array = _stand_identical(2)
	if bodies.size() < 2:
		pending("the board did not take two bodies")
		return
	var launcher: CheckBox = _ui._checklist.goal_launchers[0]["check"]
	var row: Control = launcher.get_parent()
	assert_string_contains(Page.text_of(row), "×2", "the grouped row says how many")
	var shown: Array = row.find_children("*", "CheckBox", true, false).filter(
		func(c): return (c as Control).is_visible_in_tree())
	assert_eq(shown, [launcher], "…with ONE box on it, not a box per body")
	var held: Control = (_ui._fulfil_checks[0]["check"] as Control).get_parent()
	assert_eq(String(held.name), "GroupBodies", "each body's own box is kept, hidden")
	assert_eq(held.get_child_count(), 2)
	assert_false(held.is_inside_tree(), "…off the scene tree, where it costs nothing to draw")

func test_a_potion_offered_alone_is_quaffed_not_read() -> void:
	var modal := LootDropModal.open(_ui, {"type": "potion", "id": &"block_potion"})
	await wait_frames(2)
	var labels: Array = []
	for b in modal.find_children("*", "Button", true, false):
		labels.append(String((b as Button).text))
	assert_false(labels.has("Read it now"), "a potion is not read: %s" % str(labels))
	assert_true(labels.has("%s now" % LootSystem.use_verb({"type": "potion"})),
		"it is offered with its own verb: %s" % str(labels))
	modal.queue_free()

func test_the_stat_badges_grow_with_the_board_cells() -> void:
	var big: int = BattlefieldView.stat_badge_font(BattlefieldView.CELL_MAX)
	var small: int = BattlefieldView.stat_badge_font(46)
	assert_gt(big, small, "a roomy board draws its numbers bigger than a crowded one")
	assert_gte(small, UITheme.FONT_BODY,
		"and even the 7x7's are no smaller than body text — they are read off a stream")

# A PLAIN NOTICE GOES TO HISTORY ONLY; an announcement pops up too.
func test_a_plain_notice_pops_nothing_up() -> void:
	# SETTLED FIRST: the setup's unlocks are drawn and announced at the end of its
	# frame (Radio / TitleUnlocks / Cosmetics refresh once a frame), and on a fresh
	# profile that is a burst of toasts that would otherwise land inside the wait.
	await wait_process_frames(2)
	var toasts: NotificationToasts = _ui._toasts
	var from: int = Notifications.history.size()
	Notifications.notify("Spider walked on.", Color.GOLD)
	await wait_frames(2)
	# BY ITS TEXT, not a count of toasts: a toast from the setup can expire inside
	# the wait, which moved the count the other way.
	assert_false(Page.text_of(toasts._stack).contains("Spider walked on."),
		"no toast for an ordinary line")
	assert_eq(Notifications.history.size(), from + 1, "but History has it")

func test_a_toast_burst_never_stands_more_than_the_cap() -> void:
	var toasts: NotificationToasts = _ui._toasts
	for i in range(NotificationToasts.MAX_VISIBLE + 3):
		Notifications.announce("burst %d" % i, Color.GOLD)
	await wait_frames(2)
	var live: int = 0
	for t in toasts._stack.get_children():
		if not bool(t.get_meta(&"retiring", false)):
			live += 1
	assert_eq(live, NotificationToasts.MAX_VISIBLE,
		"the column holds its height: older toasts retire as new ones land")

func test_every_toast_is_the_same_width() -> void:
	var toasts: NotificationToasts = _ui._toasts
	Notifications.announce("Short", Color.GOLD)
	Notifications.announce("A much longer notice that has to wrap onto a second line of the toast", Color.TOMATO)
	await wait_frames(3)
	var widths: Array = []
	for t in toasts._stack.get_children():
		if not bool(t.get_meta(&"retiring", false)):
			widths.append(int(round((t as Control).size.x)))
	assert_gte(widths.size(), 2)
	if widths.size() >= 2:
		assert_eq(widths[-1], widths[-2], "one column, one width: %s" % str(widths))

# DEAD CENTRE AT THE FOOT (the owner, 19 Dec 2026): the lane under the board stood
# over things that mattered, so the page hands the stack no lane any more.
func test_toasts_stand_dead_centre_at_the_foot_of_the_screen() -> void:
	var toasts: NotificationToasts = _ui._toasts
	Notifications.announce("A toast to place", Color.GOLD)
	await wait_frames(3)
	var page: Rect2 = _ui.get_global_rect()
	var r: Rect2 = toasts._stack.get_global_rect()
	assert_almost_eq(r.get_center().x, page.get_center().x, 2.0,
		"centred across the page: %s on %s" % [r, page])
	assert_almost_eq(r.end.y, page.end.y - NotificationToasts.BOTTOM_MARGIN, 2.0,
		"standing on its foot: %s on %s" % [r, page])

# A BODY THAT LIVES THROUGH ITS TICK IS STILL DONE FOR THIS GAME. A body goal is
# recorded on the body (`fulfill` -> cleared_this_game), not as an answered row,
# so a group that asked only `row_answered` would aim its box straight back at
# the stunned survivor — one deed, ticked twice.
func test_a_group_moves_on_from_a_body_that_survived_its_tick() -> void:
	var bodies: Array = _stand_identical(2)
	if bodies.size() < 2:
		pending("the board did not take two bodies")
		return
	for entry in GameLoop2.stack:
		entry["health"] = 2
	_ui._populate_play_panel()
	var first: int = int(_ui._fulfil_checks[0]["instance"])
	_tick(_ui._fulfil_checks[0]["check"])
	await wait_frames(3)
	assert_eq(GameLoop2.stack.size(), 2, "both bodies are still standing")
	assert_true(ReportChecklist.body_done(first), "the ticked one is done for this game")
	# The survivor is STUNNED now, and a body carrying a status keeps a row of its
	# own — so the pair splits, and what matters is that the other body's box is
	# the one still open.
	var other: int = int(bodies[0]) if int(bodies[0]) != first else int(bodies[1])
	var open_other := false
	var survivor_open := false
	for f in _ui._fulfil_checks:
		var stands_for: Array = f.get("group", [int(f["instance"])])
		if stands_for.has(other) and int(f["instance"]) == other and not f["check"].disabled:
			open_other = true
		if int(f["instance"]) == first and not f["check"].disabled:
			survivor_open = true
	assert_true(open_other, "the other body can still be ticked")
	assert_false(survivor_open, "the survivor cannot be ticked a second time")


# ==========================================================================
# Game ranks (docs/games-first-redesign.md §20)
# ==========================================================================

func test_a_game_won_without_a_lost_run_is_perfected() -> void:
	var game: GameData = _pick_as()
	var before: int = GameStats.perfect_count(game.id)
	Page.report_beat(_ui)
	assert_eq(GameStats.perfect_count(game.id), before + 1,
		"no lost run on this visit, and won: perfected")

func test_a_lost_run_on_the_visit_costs_the_perfect() -> void:
	var game: GameData = _pick_as()
	var before: int = GameStats.perfect_count(game.id)
	_lose_runs(1)
	if GameLoop2.run_over:
		pending("the lost run's turn ended the run")
		return
	Page.report_beat(_ui)
	assert_eq(GameStats.perfect_count(game.id), before, "won, but not perfectly")

func test_the_haul_screen_fills_the_rank_from_where_the_game_was_picked() -> void:
	var game: GameData = _pick_as()
	var start: int = GameRanks.xp(game.id)
	assert_eq(int(GameLoop2.rank_start.get("xp", -1)), start, "snapshotted on the pick")
	Page.report_beat(_ui)
	_ui._end_resolve()
	if GameLoop2.run_over or _ui._post_screen == null:
		pending("the report ended the run before the haul screen")
		return
	var fill: RankFill = _ui._post_screen.find_child("RankFill", true, false)
	assert_not_null(fill, "the haul screen shows the rank")
	if fill == null:
		return
	assert_eq(fill.from_xp, start)
	assert_eq(fill.to_xp, GameRanks.xp(game.id), "to everything this game earned")
	assert_true(fill.gained() >= GameRanks.XP_REPEAT_WIN, "a win is at least 50")

# A WAITING BODY STANDS BESIDE ITS LANE (the owner, Oct 2026): the off-field token
# is level with the lane the body will walk into, and hovering it lights the
# squares it wants.
func test_a_queued_body_waits_level_with_its_lane_and_shows_where_it_goes() -> void:
	GameLoop2.stack.clear()
	var monkey: GoalEnemyData = Data.get_goal_enemy_any(&"monkey")
	for row in range(GameLoop2.grid_rows()):
		for c in range(1, GameLoop2.grid_cols() + 1):
			GameLoop2.summon(monkey, Vector2i(c, row))
	GameState.hp = GameState.max_hp
	var fresh: int = GameLoop2.spawn_to_stack(monkey)
	GameLoop2.take_crashes()
	var board = _ui._board
	board.refresh()
	await wait_frames(2)
	var lane: int = int(GameLoop2.entry_for(fresh)["row"])
	var token: Control = null
	for tok in board._offgrid_box.get_children():
		if tok.has_meta("instance") and int(tok.get_meta("instance")) == fresh:
			token = tok
	assert_not_null(token, "the waiting body has a token")
	if token == null:
		return
	var lane_y: float = board._cell_pos(lane, 1).y
	assert_almost_eq(token.position.y + token.size.y * 0.5, lane_y + board._cell * 0.5, 1.0,
		"level with the lane it waits by")
	token.mouse_entered.emit()
	assert_eq(board.queue_target_shown(), 1, "hovering lights the square it wants")
	token.mouse_exited.emit()
	assert_eq(board.queue_target_shown(), 0, "and lets go")

# THE OWNER, 15 Nov 2026: "i clicked the + on the bony and the checklist kept
# shrinking way too small". Each + repaints the rows, and the first measure after
# a repaint caught them before they had their width — four times their height —
# so one press sent the list to its floor scale. Pressing + must not shrink it.
func test_pressing_plus_does_not_shrink_the_checklist() -> void:
	_at_720p()
	_pick_enemies(0)
	_crowd_board(6)
	var inst: int = _make_front_body(&"bony")
	if inst == 0:
		pending("the board had no body to make a Bony of")
		return
	_ui._refresh()
	for _i in range(12):
		await get_tree().process_frame
	var before: float = _ui.checklist_scale()
	for press in range(4):
		_count_buttons("+")[0].pressed.emit()
		for _i in range(12):
			await get_tree().process_frame
		assert_gte(_ui.checklist_scale(), before - 0.01,
			"press %d left the checklist at %.2f (was %.2f)" % [press + 1,
				_ui.checklist_scale(), before])

# A LIT BODY'S PICTURE IS OVER ITS NEIGHBOURS' NUMBERS (the owner, 17 Dec 2026:
# "when you hover over an enemy the enemy above's health and attack are layered
# on top of the enemy you're highlighting" — "make sure that the image of the
# enemy you're highlighting is above the icons"). The ♥/⚔ row of the body above
# hangs over this one's top edge, on the badge layer over every body; a lit body's
# picture and its own badges go up to the lift layer over that, and back down
# when it is let go. Nothing is hidden.
func test_a_lit_body_is_drawn_over_the_numbers_of_the_body_above() -> void:
	GameLoop2.stack.clear()
	var upper: int = Fixtures.body(Vector2i(2, 0))
	var lower: int = Fixtures.body(Vector2i(2, 1))
	var board = _ui._board
	board.refresh()
	await get_tree().process_frame
	var row: Control = board._enemy_nodes[upper].get_meta("badges").find_child("StatRow", true, false)
	var art: Control = board._enemy_nodes[lower].get_meta("holder")
	assert_not_null(row, "the body above has its ♥/⚔ row")
	board.highlight([lower])
	assert_true(board.is_lifted(lower), "the lit body is lifted")
	assert_true(_drawn_after(art, row), "its picture draws after the row of the body above")
	var own: Control = board._enemy_nodes[lower].get_meta("badges").find_child("StatRow", true, false)
	assert_true(_drawn_after(own, art), "and its own numbers after its own picture")
	assert_true(row.is_visible_in_tree() and row.modulate.a == 1.0, "the row above is not hidden")
	board.highlight([])
	assert_false(board.is_lifted(lower), "let go, it goes back down")
	assert_false(_drawn_after(art, row), "under the row above again, as it rests")
	assert_true(board._enemy_nodes[lower].is_ancestor_of(art), "with its picture back in its own node")

# Whether `a` draws after `b`: their order in the tree, since the board layers by
# tree order alone.
func _drawn_after(a: Node, b: Node) -> bool:
	return b.is_greater_than(a) == false and a != b and a.is_greater_than(b)

# THE HEADER'S AND THE VERBS' HOVERS ARE CARDS (the owner, 24 Dec 2026): each chip
# carries a HoverCard model with its keywords on, not a bare tooltip string.
func test_the_header_and_verb_chips_hover_as_cards() -> void:
	GameState.bash = 1
	GameState.keys = 1
	GameState.bonus_shields = 2
	_ui._refresh_stats()
	var carded: Array = []
	for node in [_ui._health_wrap, _ui._gold_chip.get_parent(), _ui._shop_bar_chip]:
		assert_true(node.has_meta(HoverCard.META), "%s carries a card" % node.name)
		carded.append(node)
	for c in _ui._select_stats.get_children():
		if c is Control and (c as Control).tooltip_text != "":
			assert_true(c.has_meta(HoverCard.META), "the chip %s carries a card" % Page.text_of(c))
	var health: Dictionary = _ui._health_wrap.get_meta(HoverCard.META)
	assert_true(bool(health.get("keywords", false)), "keywords come up after a rest")
	assert_true(" ".join(health.get("lines", [])).contains("2 Shields"),
		"the run's Shields are a line of the Health card: %s" % [health.get("lines")])
	assert_false(String(health.get("title", "")).contains("♥"),
		"and the title goes without the glyph a worn icon would replace")
