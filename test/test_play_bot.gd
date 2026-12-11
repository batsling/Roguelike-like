extends GutTest

# THE TEST BOT (scripts/dev/PlayBot.gd) and its notebook (scripts/dev/BotReport.gd):
# the in-game mode that plays whole runs by itself and writes down what went wrong.
#
# A short session is played here for real — mounted under the test rather than
# changing scene, and on the active profile, so the suite's runner and profile are
# left alone (both are options the panel never sets). Any engine error the game
# throws while it plays fails that test the way GUT fails any test, which is the
# bot doing its job inside the suite.

const BOT_SCRIPT := "res://scripts/dev/PlayBot.gd"
const REPORT_SCRIPT := "res://scripts/dev/BotReport.gd"

var _dirs: Array = []

func after_each() -> void:
	for d in _dirs:
		load(REPORT_SCRIPT)._rm_rf(String(d))
	_dirs.clear()
	if FileAccess.file_exists(DevTools.BOT_MARKER):
		DirAccess.remove_absolute(DevTools.BOT_MARKER)

func _report():
	var r = load(REPORT_SCRIPT).new()
	_dirs.append(r.begin({"runs": 1, "seed": 7}))
	return r

func test_a_short_session_plays_its_runs_and_writes_them_up() -> void:
	var host := Node.new()
	add_child_autofree(host)
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	watch_signals(bot)
	assert_true(bot.start({"runs": 2, "seed": 1000, "max_games": 3, "host": host,
		"isolate": false}), "a session starts")
	await wait_for_signal(bot.finished, 240.0, "the session finishes")
	assert_signal_emitted(bot, "finished")
	assert_false(bot.running, "and says it is no longer running")
	_dirs.append(bot.last_summary.get("dir", ""))
	var dir: String = String(bot.last_summary.get("dir", ""))
	assert_eq(int(bot.last_summary.get("runs", 0)), 2, "both runs were played")
	assert_gt(int(bot.last_summary.get("games", 0)), 0, "and games were played in them")
	assert_true(FileAccess.file_exists(dir + "report.md"), "the report is written")
	var data = JSON.parse_string(FileAccess.get_file_as_string(dir + "findings.json"))
	assert_true(data is Dictionary, "findings.json is JSON")
	if data is Dictionary:
		assert_eq((data["runs"] as Array).size(), 2, "with a row a run")
		assert_eq(int(data["runs"][0]["seed"]), 1000, "run 1 on the seed asked for")
		assert_eq(int(data["runs"][1]["seed"]), 1001, "run 2 on the next")
	var log_text: String = FileAccess.get_file_as_string(dir + "actions.log")
	assert_string_contains(log_text, "new run, seed 1000", "every step is logged")
	assert_false(FileAccess.file_exists(DevTools.BOT_MARKER), "a finished session leaves no marker")
	assert_eq(host.get_child_count(), 0, "and takes its page with it")
	if data is Dictionary:
		for r in data["runs"]:
			assert_true(bot.STYLES.has(String(r.get("style", ""))), "each run says how it played")
			assert_eq((r.get("played", []) as Array).size(), int(r.get("games", -1)),
				"and every game it played, with how it ended")
			assert_lte(int(r.get("beaten", 0)), int(r.get("games", 0)))
		assert_string_contains(FileAccess.get_file_as_string(dir + "report.md"), "## Games by Win %",
			"the report has the table of games by Win %")

# The other style, pinned, so a session of each is played whatever the seed rolls.
func test_a_session_that_uses_everything_plays_through() -> void:
	var host := Node.new()
	add_child_autofree(host)
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	assert_true(bot.start({"runs": 1, "seed": 2000, "max_games": 4, "host": host,
		"isolate": false, "style": "everything"}), "a session starts")
	await wait_for_signal(bot.finished, 240.0, "the session finishes")
	_dirs.append(bot.last_summary.get("dir", ""))
	var dir: String = String(bot.last_summary.get("dir", ""))
	var data = JSON.parse_string(FileAccess.get_file_as_string(dir + "findings.json"))
	assert_true(data is Dictionary, "findings.json is JSON")
	if data is Dictionary:
		assert_eq(String(data["runs"][0]["style"]), "everything", "the pinned style is played")
		var faults: Array = (data["findings"] as Array).filter(func(f) -> bool:
			return String(f.get("kind", "")) == "bot")
		assert_eq(faults.size(), 0, "and the bot never trips over itself doing it: %s" % [faults])

# WHO PLAYS (the owner, 5 Dec 2026): every pair and every Fracture in turn.
func test_runs_take_every_player_and_character_and_fracture_in_turn() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	var players: int = Data.all_players().size()
	var chars: int = Data.all_characters2().size()
	assert_gt(players * chars, 1, "there is more than one pair to cycle")
	var pairs: Dictionary = {}
	var fractures: Dictionary = {}
	for s in range(5000, 5000 + players * chars):
		var setup: Dictionary = bot._setup_for(s)
		pairs["%s/%s" % [setup["player"].id, setup["character"].id]] = true
		fractures[int(setup["fracture"])] = true
	assert_eq(pairs.size(), players * chars, "as many runs as pairs play every pair once")
	assert_eq(fractures.size(), mini(players * chars, Fracture.MAX + 1),
		"and step through the Fractures")
	assert_eq(bot._setup_for(5003)["character"], bot._setup_for(5003)["character"],
		"a seed always plays the same setup")
	var first: Dictionary = {}
	for s in range(5000, 5000 + players):
		first[bot._setup_for(s)["player"].id] = true
	assert_eq(first.size(), players, "and a session as short as the players sees each of them")

func test_a_pin_holds_its_part_still() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	var p: StringName = Data.all_players()[-1].id
	bot.pin_player = p
	bot.pin_fracture = 4
	var chars: Dictionary = {}
	for s in range(100, 112):
		var setup: Dictionary = bot._setup_for(s)
		assert_eq(setup["player"].id, p, "the pinned player plays every run")
		assert_eq(int(setup["fracture"]), 4, "at the pinned Fracture")
		chars[setup["character"].id] = true
	assert_eq(chars.size(), mini(12, Data.all_characters2().size()),
		"while the characters still take turns")
	bot.pin_player = &"no_such_player"
	assert_ne(bot._setup_for(100)["player"], null, "a pin that names nothing is left out")

# "Traditional games should usually almost never win, but are usually easier to do
# goals in" (the owner, 5 Dec 2026).
func test_a_traditional_game_is_rarely_beaten_but_ticks_more_goals() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	var trad := GameData.new()
	trad.type = GameData.GameType.TRADITIONAL
	var action := GameData.new()
	action.type = GameData.GameType.ACTION
	var t: Dictionary = bot._game_odds(trad, 5)
	var a: Dictionary = bot._game_odds(action, 5)
	assert_lt(float(t["beat"]), 0.1, "a Traditional game is almost never beaten")
	assert_gt(float(a["beat"]), 0.5, "any other usually is")
	trad.win_rate = 90.0
	assert_lt(float(bot._game_odds(trad, 5)["beat"]), 0.1,
		"and a Traditional game stays almost never beaten whatever its Win %")
	assert_gt(float(t["flips"]) * float(t["p"]), float(a["flips"]) * float(a["p"]),
		"and a Traditional game ticks more of its goals")

# The games sheet's Win % (tools/win_rate_research.py) read as a rank: the game
# more of its players have won is beaten more often, from 50% to 95%.
func test_a_game_more_players_have_won_is_beaten_more_often() -> void:
	var games: Array = []
	for rate in [2.0, 20.0, 20.0, 45.0, 71.4]:
		var g := GameData.new()
		g.id = StringName("g%d" % games.size())
		g.type = GameData.GameType.ACTION
		g.win_rate = rate
		games.append(g)
	var unknown := GameData.new()
	unknown.id = &"unknown"
	unknown.type = GameData.GameType.ACTION
	var trad := GameData.new()
	trad.id = &"trad"
	trad.type = GameData.GameType.TRADITIONAL
	trad.win_rate = 99.0
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot._win_ranks = bot.rank_win_rates(games + [unknown, trad])
	assert_almost_eq(bot._beat_chance(games[0]), bot.HARDEST_BEAT, 0.001, "the hardest is beaten least")
	assert_almost_eq(bot._beat_chance(games[4]), bot.EASIEST_BEAT, 0.001, "the easiest most")
	assert_eq(bot._beat_chance(games[1]), bot._beat_chance(games[2]), "a tie is a tie")
	assert_lt(bot._beat_chance(games[2]), bot._beat_chance(games[3]), "and the order is kept")
	assert_almost_eq(bot._beat_chance(unknown), lerpf(bot.HARDEST_BEAT, bot.EASIEST_BEAT, 0.5), 0.001,
		"a game with no figure plays like the middle one")
	assert_false(bot._win_ranks.has(&"trad"), "a Traditional game is not ranked: it has its own rule")

func test_the_sheet_carries_win_rates_into_the_games() -> void:
	var rated: Array = Data.all_games().filter(func(g) -> bool: return g.has_win_rate())
	assert_gt(rated.size(), 100, "the games sheet's Win % reached the games")
	for g in rated:
		assert_between(g.win_rate, 0.0, 100.0, "%s's Win %% is a percentage" % g.id)
		assert_string_starts_with(g.win_proof, "https://steamcommunity.com/stats/",
			"%s's proof is its achievements page" % g.id)
	# The Win Note says what a figure that is not a plain win is: the easiest win
	# when there is none (Slay the Spire's Ironclad), the researched one when the
	# achievements name only the last boss (Dead Cells' Hand of the King).
	var noted: Array = rated.filter(func(g) -> bool: return g.win_note != "")
	assert_gt(noted.size(), 100, "the games sheet's Win Note reached the games")
	var spire: GameData = Data.get_game(&"slay_the_spire")
	var cells: GameData = Data.get_game(&"dead_cells")
	if spire == null or cells == null:
		pending("Slay the Spire or Dead Cells is not on the sheet")
		return
	assert_string_contains(spire.win_note, "Ironclad", false)
	assert_string_contains(cells.win_note, "final boss", false)
	for g in Data.all_games():
		if not g.has_win_rate():
			assert_eq(g.win_note, "", "%s has a note but no figure" % g.id)

# The report's table of games by Win %: each game the bot played lands in its band,
# with how it ended and the chance it was given; a band nobody played is left out.
func test_the_report_counts_games_beaten_by_win_rate() -> void:
	var runs: Array = [
		{"played": [
			{"id": "a", "win_rate": 70.0, "traditional": false, "chance": 0.9, "end": "beaten"},
			{"id": "b", "win_rate": 71.0, "traditional": false, "chance": 0.9, "end": "escaped"},
			{"id": "c", "win_rate": 2.0, "traditional": false, "chance": 0.5, "end": "run over"}]},
		{"played": [
			{"id": "d", "win_rate": -1.0, "traditional": true, "chance": 0.03, "end": "escaped"},
			{"id": "e", "win_rate": -1.0, "traditional": false, "chance": 0.7, "end": "beaten"}]},
		{}]
	var bands: Array = load(REPORT_SCRIPT).games_by_win_rate(runs)
	var by: Dictionary = {}
	for b in bands:
		by[b["band"]] = b
	assert_eq(by.keys(), ["Traditional", "no figure", "under 5", "50 and up", "all"],
		"the bands in order, the empty ones left out, the total last")
	assert_eq(int(by["50 and up"]["played"]), 2)
	assert_eq(int(by["50 and up"]["beaten"]), 1)
	assert_eq(int(by["50 and up"]["escaped"]), 1)
	assert_almost_eq(float(by["50 and up"]["chance"]), 0.9, 0.001, "the chance is the band's mean")
	assert_eq(int(by["under 5"]["run over"]), 1, "a game the run ended inside is counted apart")
	assert_eq(int(by["Traditional"]["escaped"]), 1, "a Traditional game is its own band, whatever its figure")
	assert_eq(int(by["all"]["played"]), 5)
	assert_eq(int(by["all"]["beaten"]), 2)

func test_healing_is_told_apart() -> void:
	var potion := PotionData.new()
	potion.quaff = [{"op": "gain_hp", "value": 5}]
	var card := CardData.new()
	card.effect = [{"op": "stun", "value": 1}]
	var item := ItemData.new()
	item.triggers = [{"on": "item_used", "effects": [{"type": "heal_full"}]}]
	var passive := ItemData.new()
	passive.triggers = [{"on": "gold_gained", "effects": [{"type": "gain_hp", "value": 1}]}]
	var bot = load(BOT_SCRIPT)
	assert_true(bot._heals(potion), "a potion that gives Health back heals")
	assert_false(bot._heals(card), "a card that stuns does not")
	assert_true(bot._heals(item), "an active item that heals when used heals")
	assert_false(bot._heals(passive), "one that heals on its own, not when used, does not")
	assert_false(bot._heals(null), "and nothing is not healing")

func test_an_error_is_filed_with_the_seed_and_the_steps_before_it() -> void:
	var r = _report()
	r.ctx = {"run": 3, "seed": 1003, "game": 5, "game_id": "balatro", "doing": "use loot"}
	r.act("step one")
	r.act("step two")
	push_error("boom on instance 12")
	push_error("boom on instance 13")
	assert_push_error_count(2, "the two errors were pushed")
	r.finish("finished")
	assert_eq(r.order.size(), 1, "the same error with another number is one finding")
	var f: Dictionary = r.findings[r.order[0]]
	assert_eq(f["kind"], "error")
	assert_eq(int(f["count"]), 2, "seen twice")
	assert_eq(int(f["first"]["seed"]), 1003, "with the seed it first happened on")
	assert_eq(f["first"]["doing"], "use loot", "what the bot was doing")
	assert_string_contains(str(f["first"]["trail"]), "step two", "and the steps before it")
	assert_string_contains(String(f["backtrace"]), "test_play_bot.gd", "and where it was raised")
	assert_eq(r.serious(), 1)
	var md: String = FileAccess.get_file_as_string(r.dir + "report.md")
	assert_string_contains(md, "seed **1003**", "the report names the seed to replay")
	assert_string_contains(md, "boom on instance 12")

# A modal opened over a screen on the same layer (the ★ Rate modal over the game
# card) swallows every click behind it, so the bot presses only what is on the
# modal. It used to press the card's ★ Rate through the dim, stack a second modal,
# and file "a screen would not close" (5 Dec 2026).
func test_the_bot_presses_only_what_a_modal_leaves_clickable() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child_autofree(layer)
	var under := Button.new()
	under.text = "Under"
	layer.add_child(under)
	var modal := Control.new()
	layer.add_child(modal)
	modal.top_level = true
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var over := Button.new()
	over.text = "Over"
	modal.add_child(over)
	var pressed: Array = []
	under.pressed.connect(func(): pressed.append("under"))
	over.pressed.connect(func(): pressed.append("over"))
	for _i in range(12):
		await bot._press_random_button(layer, true)
	assert_eq(pressed.size(), 12, "a button was pressed each time")
	assert_false(pressed.has("under"), "and never the one under the modal")
	modal.hide()
	await bot._press_random_button(layer, true)
	assert_eq(pressed.back(), "under", "with the modal gone, the screen is clickable again")

# Every ModalScaffold modal puts a blank full-screen Button behind its panel to
# catch clicks, wired to nothing when the modal has no dismiss. The bot took it for
# a forward button and pressed it 47 times on an empty weapon's screen before it
# tried Cancel (9 Dec 2026). Pressed now only when it is all there is, so a screen
# with no way out is still filed as one that would not close.
func test_a_button_nothing_answers_is_pressed_only_when_it_is_all_there_is() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child_autofree(layer)
	var blocker := Button.new()
	layer.add_child(blocker)
	var cancel := Button.new()
	cancel.text = "Cancel"
	layer.add_child(cancel)
	var pressed: Array = []
	cancel.pressed.connect(func(): pressed.append("cancel"))
	assert_true(bot._does_nothing(blocker), "a blank button wired to nothing does nothing")
	assert_false(bot._does_nothing(cancel), "a wired one does something")
	var toggle := Button.new()
	toggle.toggle_mode = true
	autofree(toggle)
	assert_false(bot._does_nothing(toggle), "a toggle answers by being toggled")
	for _i in range(8):
		await bot._press_random_button(layer, true)
	assert_eq(pressed.size(), 8, "the way out was pressed every time, not the blank")
	cancel.hide()
	await bot._press_random_button(layer, true)
	assert_string_contains(str(bot.report.trail.back()), String(blocker.name),
		"with nothing else there, the blank one is pressed")

# The Radio's song-list export and Settings' tag export write into `tools/` when
# the game runs from the project, and the bot runs from the project. One pressed
# by a bot left a `tools/radio_import.json` in the checkout (10 Dec 2026); a
# `tools/tag_edits.json` would read as the owner's own tagging. Both screens are
# built for real here, so a rename of either button fails this test.
func test_the_buttons_that_write_into_the_project_are_never_pressed() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	var radio := RadioScreen.open(self)
	var settings := SettingsModal.new()
	add_child_autofree(settings)
	await get_tree().process_frame
	for screen in [radio, settings]:
		var names: Array = []
		var out: Array = []
		bot._buttons(screen, out)
		for b in out:
			names.append(String(b.name))
		assert_gt(out.size(), 0, "%s has buttons the bot may press" % screen.get_class())
		for never in bot.NEVER_PRESS:
			assert_false(names.has(String(never)), "%s is never pressed" % never)
	assert_not_null(radio.find_child("ExportSongsBtn", true, false), "the Radio still has its export")
	assert_not_null(settings.find_child("ExportTagsBtn", true, false), "and Settings its own")
	radio.close()
	await get_tree().process_frame

# A click on a toggle sends `toggled` and then `pressed`. The rating modal's 1-10
# answer only `pressed`, and the bot, sending only `toggled`, never picked a score
# and filed the modal as one that would not close (9 Dec 2026).
func test_a_toggle_is_clicked_the_way_a_mouse_clicks_it() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child_autofree(layer)
	var score := Button.new()
	score.text = "7"
	score.toggle_mode = true
	layer.add_child(score)
	var heard: Array = []
	score.toggled.connect(func(on: bool): heard.append("toggled %s" % on))
	score.pressed.connect(func(): heard.append("pressed"))
	await bot._press_random_button(layer, true)
	assert_eq(heard, ["toggled true", "pressed"], "both, in the order a click sends them")
	assert_true(score.button_pressed, "and it is down")

# Each button gets its turn before any gets a second. On the rating modal the
# bot drew from ten scores and a Confirm at random, pressed scores 40 times and
# filed the modal as one that would not close (9 Dec 2026, session U).
func test_the_bot_tries_every_button_before_pressing_one_again() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child_autofree(layer)
	var pressed: Array = []
	for t in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "Confirm"]:
		var b := Button.new()
		b.text = t
		b.toggle_mode = t != "Confirm"
		layer.add_child(b)
		b.pressed.connect(func(): pressed.append(t))
	for _i in range(11):
		await bot._press_random_button(layer, true)
	assert_true(pressed.has("Confirm"), "Confirm comes up within eleven presses")
	var once: Dictionary = {}
	for t in pressed:
		once[t] = true
	assert_eq(once.size(), 11, "no button twice before every button once")
	await bot._press_random_button(layer, true)
	assert_eq(pressed.size(), 12, "and once each has had a turn, any may go again")

# Late in a settle the bot looks for the way out. With forward-or-random only, it
# spent a whole settle in a tier list full of row buttons and filed the screen
# under it as one that would not close (9 Dec 2026).
func test_late_in_a_settle_the_bot_takes_the_way_out() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child_autofree(layer)
	var pressed: Array = []
	for t in ["S", "A", "B", "C", "D", "F", "Unranked", "✕  Close"]:
		var b := Button.new()
		b.text = t
		layer.add_child(b)
		b.pressed.connect(func(): pressed.append(t))
	for _i in range(6):
		await bot._press_random_button(layer, false, true)
	assert_eq(pressed, ["✕  Close", "✕  Close", "✕  Close", "✕  Close", "✕  Close", "✕  Close"],
		"only the way out")

# An empty weapon's screen offers a disabled Swing and Cancel, so the bot opens a
# weapon only when it can swing or evolve.
func test_an_empty_weapon_is_not_opened() -> void:
	# One nothing evolves, so only its charge decides.
	var entry: Dictionary = {}
	for w in Data.all_weapons():
		var e: Dictionary = WeaponSystem.new_entry(w, false)
		if (w as WeaponData).max_charges > 0 and WeaponSystem.evolutions_of(e).is_empty():
			entry = e
			break
	assert_false(entry.is_empty(), "a weapon nothing evolves")
	var bot = load(BOT_SCRIPT)
	assert_false(bot._usable(entry), "empty, it is not used")
	entry["charges"] = WeaponSystem.max_charges(entry)
	assert_true(bot._usable(entry), "full, it is")

# A weapon charges only off its goal row, and the bot ticked none until 9 Dec 2026,
# so in twenty runs no weapon it carried was ever swung.
func test_the_bot_charges_a_carried_weapon_off_its_goal_row() -> void:
	var Page = load("res://test/helpers/run_page.gd")
	var ui = Page.build(self)
	Page.open_at_first_offering(ui)
	Page.pick_enemies(ui, 0)
	if ui._phase != ui.Phase.PLAYING:
		pending("the first card did not put a game on")
		return
	GameState.add_weapon_loot(Data.all_weapons()[0].id)
	GameState.add_weapon_loot(Data.all_weapons()[1].id)
	ui._refresh()
	await get_tree().process_frame
	# The run may already carry one (an opening haul), which has its own row.
	var rows: int = WeaponSystem.carried().size()
	assert_gt(rows, 0, "a weapon is carried")
	assert_eq(ui._checklist.weapon_checks.size(), rows, "each weapon's goal has a row")
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	bot._ui = ui
	bot._host = self      # the page is mounted under the test, not the scene
	await bot._tick_extras({"levelup": 0.0, "rows": 0.0, "weapon": 1.0})
	for c in WeaponSystem.carried():
		assert_eq(WeaponSystem.charges_of(c["entry"]), 1,
			"ticking %s's row put a charge in, though the row before it rebuilt the list"
			% c["entry"]["id"])

# A Calling Bell copied by many Ultra Duplicators hands over one curse modal each,
# and the bot's session AT placed curses until its 60-step settle ran out, then
# filed a page that "never went quiet" (10 Dec 2026). A curse placed is progress.
func test_more_curses_than_a_settle_has_steps_are_placed_without_a_stuck_finding() -> void:
	var Page = load("res://test/helpers/run_page.gd")
	var ui = Page.build(self)
	Page.open_at_first_offering(ui)
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	bot._ui = ui
	bot._host = self
	bot._mark_baseline()    # the page's own layers, as a run's start marks them
	var n: int = bot.MAX_SETTLE + 10
	for _i in range(n):
		GameState.add_curse_card(&"curse_of_the_bell")
	await get_tree().process_frame
	await bot._settle({"loot_used": 0, "items_used": 0, "bombs_used": 0})
	assert_eq(GameState.pending_curses.size(), 0, "every curse was answered")
	var stuck: Array = bot.report.findings.values().filter(
		func(f): return String(f.get("kind", "")) == "stuck")
	assert_eq(stuck, [], "and none of it was filed as a stuck page")

# A window opened OVER the haul (a piece's use window off its pack, an info card off
# one of its tiles) is answered before the haul, as a player's click has to be. The
# haul's own code works under it, so the bot walked VG's haul, its event and the
# next offering with a Bulwark's use window open over all three (10 Dec 2026).
func test_a_window_over_the_haul_is_answered_before_the_haul() -> void:
	var Page = load("res://test/helpers/run_page.gd")
	var ui = Page.build(self)
	Page.open_at_first_offering(ui)
	Page.pick_enemies(ui)
	await get_tree().process_frame
	Page.report_beat(ui)
	# Landing the resolve is what opens the haul; it does not always land by itself
	# within a few frames (test_overworld2 lands it the same way).
	if ui._resolving:
		ui._end_resolve()
	for _i in range(5):
		await get_tree().process_frame
	if ui._post_screen == null or not is_instance_valid(ui._post_screen):
		pending("the report raised no haul")
		return
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	bot._ui = ui
	bot._host = self
	bot._mark_baseline()
	assert_eq(bot._on_top().get("kind", ""), "haul", "the haul alone is the haul")
	# On the page, where the page's own windows are mounted and the bot looks.
	var below := CanvasLayer.new()
	below.layer = UITheme.Layer.DROP
	ui.add_child(below)
	below.add_child(Button.new())
	assert_eq(bot._on_top().get("kind", ""), "haul", "a layer under it changes nothing")
	below.queue_free()
	var over := CanvasLayer.new()
	over.layer = UITheme.Layer.POST_COMBAT_CARD
	ui.add_child(over)
	var cancel := Button.new()
	cancel.text = "Cancel"
	over.add_child(cancel)
	var closed: Array = []
	cancel.pressed.connect(func():
		closed.append(true)
		over.queue_free())
	await get_tree().process_frame
	var top: Dictionary = bot._on_top()
	assert_eq(top.get("kind", ""), "over", "a window over it is answered first")
	assert_eq(top.get("node"), over, "and it is that window")
	var row: Dictionary = {"events_seen": 0, "shops_used": 0, "items_used": 0,
		"loot_used": 0, "bombs_used": 0}
	await bot._settle(row)
	assert_eq(closed, [true], "the settle pressed the window's own button first")

# A run can end in the middle of a game (a teleport out of the Amulet game won one
# until 10 Dec 2026). The bot went on using its loot, its use-screen driver found
# the run-over screen on top and pressed "⟳ Another run", then Cancel on the picker,
# and filed the page leaving for the menu. Once the run is over it presses nothing.
func test_once_the_run_is_over_the_bot_uses_and_presses_nothing() -> void:
	var Page = load("res://test/helpers/run_page.gd")
	var ui = Page.build(self)
	Page.open_at_first_offering(ui)
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	bot._ui = ui
	bot._host = self
	assert_false(bot._run_ended(), "a run in play has not ended")
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child_autofree(layer)
	var pressed: Array = []
	var again := Button.new()
	again.text = "⟳  Another run"
	layer.add_child(again)
	again.pressed.connect(func(): pressed.append(again.text))
	var was = ui._phase
	ui._phase = ui.Phase.OVER
	assert_true(bot._run_ended(), "the run-over phase is the end")
	await bot._drive_generic(layer, 6)
	assert_eq(pressed, [], "the run-over screen's buttons are left alone")
	GameState.add_weapon_loot(Data.all_weapons()[0].id)
	var held: int = GameState.loot_items.size()
	var row: Dictionary = {"loot_used": 0, "items_used": 0, "bombs_used": 0}
	await bot._use_loot_at(held - 1, row)
	assert_eq(int(row["loot_used"]), 0, "and nothing more is used")
	assert_eq(GameState.loot_items.size(), held, "the pack is as it was")
	ui._phase = was

# `collapse` = N turns a run round for home after N games, once, between games:
# the Amulet in hand, the start the goal, and the offering pointing there.
func test_the_bot_turns_a_run_round_for_home_when_asked() -> void:
	var Page = load("res://test/helpers/run_page.gd")
	var ui = Page.build(self)
	Page.open_at_first_offering(ui)
	if ui._phase != ui.Phase.SELECT:
		pending("the opening did not leave an offering up")
		return
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	bot._ui = ui
	bot._host = self
	var row: Dictionary = {"collapsed": false}
	bot._game_i = 2
	assert_false(bot._collapse_due(row), "not asked, not done")
	bot.collapse_after = 3
	assert_false(bot._collapse_due(row), "not before the games asked for")
	bot._game_i = 3
	assert_true(bot._collapse_due(row), "due once they are played")
	await bot._turn_round(row)
	assert_true(GameState.carrying_amulet, "the Amulet is in hand")
	assert_eq(GameState.goal_game_id(), GameState.start_game_id, "and home is the goal")
	assert_eq(bot.report.serious(), 0, "which the bot checked")
	assert_false(bot._collapse_due(row), "and once is all")
	if not ui._choices.is_empty():
		var near: int = bot._nearest_card()
		assert_gte(near, 0, "the bot finds the card nearest home")
	for c in ui.get_children():
		if c is CanvasLayer:
			for cc in c.get_children():
				if cc is CollapseScreen:
					cc.finish_animation()
					cc.close()

# Session BH (10 Dec 2026): five of Blood Dungeon's six doors bashed, the route
# badge still reading 3 hops through one of them, and a bot that took the nearest
# card walking in and out of the dead end for 27 games. The bot counted only the
# games still standing for itself; since 11 Dec 2026 the badge does too (the
# owner chose it), and the bot reads the badge.
func test_the_bot_reads_the_route_badge_and_it_skips_a_bashed_game() -> void:
	var Page = load("res://test/helpers/run_page.gd")
	var ui = Page.build(self)
	Page.open_at_first_offering(ui)
	if ui._phase != ui.Phase.SELECT:
		pending("the opening did not leave an offering up")
		return
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	bot._ui = ui
	bot._host = self
	var here: StringName = GameState.current_game_id
	var amulet: StringName = GameState.goal_game_id()
	# A card on the map, not the Amulet's and not next to it, to turn into a dead end.
	var pick: Dictionary = {}
	for c in ui._choices:
		var slot: StringName = StringName(c.get("slot", &""))
		if bool(c.get("amulet", false)) or ui._key_cards.has(slot) \
				or RunGraph.neighbors(slot).has(amulet) or ui.steps_to_amulet(slot) < 1:
			continue
		pick = c
		break
	if pick.is_empty():
		pending("no card on this offering stands clear of the Amulet")
		return
	var slot: StringName = StringName(pick["slot"])
	assert_eq(bot._card_steps(pick), ui.steps_to_amulet(slot), "the bot reads the badge's count")
	# Every door out of it but the one the run would come back through.
	for nb in RunGraph.neighbors(slot):
		if nb != here and not GameLoop2.bashed.has(nb):
			GameLoop2.bashed.append(nb)
	var back: int = ui.steps_to_amulet(here)
	assert_eq(bot._card_steps(pick), back + 1 if back >= 0 else -1,
		"the bot counts the dead end as the way back plus one")
	assert_eq(bot._card_steps(pick), ui.steps_to_amulet(slot), "…as the badge does now")
	var open: Dictionary = RunGraph.open_distances(amulet, here)
	var through: Array = []
	for g in GameLoop2.bashed:
		if g != here and open.has(g):
			through.append(g)
	assert_eq(through, [], "and never steps through a bashed game")

func test_an_error_in_the_bot_itself_is_not_counted_against_the_game() -> void:
	var r = _report()
	r.engine_error("_settle", "res://scripts/dev/PlayBot.gd", 10, "", "bot fault", 0, [])
	r.engine_error("get_node", "scene/main/node.cpp", 10, "", "Node not found", 0, [])
	r.finish("finished")
	var kinds: Array = []
	for sig in r.order:
		kinds.append(r.findings[sig]["kind"])
	assert_has(kinds, "bot", "the bot's own script is the bot's fault")
	assert_has(kinds, "error", "an engine error with no script frame is the game's")
	assert_eq(r.serious(), 1, "only the game's counts")

func test_the_rules_of_the_run_are_checked() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	var saved: Array = [GameState.bash, GameState.hp, GameState.max_hp]
	GameState.bash = -1
	GameState.max_hp = 5
	GameState.hp = 9
	bot._check_invariants()
	GameState.bash = saved[0]
	GameState.max_hp = saved[2]
	GameState.hp = saved[1]
	bot._check_invariants()
	bot.report.finish("finished")
	var titles: Array = []
	for sig in bot.report.order:
		titles.append(bot.report.findings[sig]["title"])
	assert_has(titles, "bash went below 0")
	assert_has(titles, "Health is above Max Health")
	assert_eq(titles.size(), 2, "and a sound run breaks none")

# A Credit Card can leave the pack while you owe, and the debt stands until gold
# pays it down. Session AN filed that as a broken rule (10 Dec 2026). Gold FALLING
# past what a card allows is still one.
func test_a_debt_left_standing_is_not_filed_but_one_that_falls_is() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	var saved: int = GameState.gold
	GameState.set_gold(-6, true)
	bot._last_gold = -6           # owed under a card, at the last check
	bot._check_invariants()       # the card has gone: none allows a debt now
	assert_eq(bot.report.findings.size(), 0, "a debt left standing is no broken rule")
	GameState.set_gold(-9, true)
	bot._check_invariants()
	var titles: Array = []
	for sig in bot.report.order:
		titles.append(bot.report.findings[sig]["title"])
	assert_eq(titles, ["Gold went below what a Credit Card allows"],
		"gold falling deeper with nothing to allow it is")
	GameState.set_gold(saved, true)

# A save to keep: the run's autosave as a file the report can copy.
func _fake_save(r) -> void:
	r.save_path = r.dir + "autosave_under_test.json"
	var f := FileAccess.open(r.save_path, FileAccess.WRITE)
	f.store_string("{\"save_version\": 4}")
	f.close()

func test_a_serious_finding_keeps_the_run_as_it_was_last_saved() -> void:
	var r = _report()
	_fake_save(r)
	r.record("stuck", "a screen would not close")
	r.record("stuck", "a screen would not close")
	r.record("slow", "a frame took over 2 s")
	r.finish("finished")
	var stuck: Dictionary = r.findings[r.order[0]]
	assert_eq(stuck["save"], "save_01.json", "the first time it happened, the save is kept")
	assert_true(FileAccess.file_exists(r.dir + "save_01.json"))
	assert_eq(r.saves_kept, 1, "and a finding seen again keeps no second copy")
	var slow: Dictionary = r.findings[r.order[1]]
	assert_eq(slow["save"], "slow_01.json", "a slow frame keeps one from its own budget")
	assert_eq(r.slow_saves_kept, 1)
	var listed: Array = load(REPORT_SCRIPT).saves_of(r.dir)
	assert_eq(listed.size(), 2, "the Bot tab lists both to play again")
	assert_string_contains(FileAccess.get_file_as_string(r.dir + "report.md"), "save_01.json")

# Slow frames are common and serious findings are not, so the slow ones have a
# budget of their own: a session of slow frames cannot spend the saves a crash
# needs.
func test_slow_frames_keep_saves_without_spending_the_serious_ones() -> void:
	var r = _report()
	_fake_save(r)
	for i in r.MAX_SLOW_SAVES + 3:
		r.record("slow", "a frame took over 2 s, while: step %s" % char(97 + i))
	assert_eq(r.slow_saves_kept, r.MAX_SLOW_SAVES, "no more than the budget")
	assert_eq(r.saves_kept, 0, "and none of the serious budget")
	r.record("hang", "no frame for 20 s")
	assert_eq(r.saves_kept, 1, "a freeze still keeps its save")
	var last: Dictionary = r.findings[r.order[r.order.size() - 2]]
	assert_eq(last["save"], "", "a slow frame past the budget keeps none")

func test_a_frame_that_never_ends_is_filed_by_the_watchdog() -> void:
	var bot: Node = load(BOT_SCRIPT).new()
	add_child_autofree(bot)
	bot.report = _report()
	_fake_save(bot.report)
	bot._start_watchdog()
	# The main thread's last stamp, long ago: what a frozen game looks like to it.
	bot._alive_msec = Time.get_ticks_msec() - bot.HANG_MS - 1000
	await wait_seconds(0.6)
	bot._stop_watchdog()
	bot.report.finish("finished")
	assert_eq(bot.report.order.size(), 1, "one finding")
	if bot.report.order.size() == 1:
		assert_eq(bot.report.findings[bot.report.order[0]]["kind"], "hang", "a hang")
	assert_true(FileAccess.file_exists(bot.report.dir + "last_save.json"),
		"with the run as it was last saved")

func test_a_session_the_game_did_not_survive_is_written_up_at_the_next_boot() -> void:
	var before: String = Profiles.active_id
	var bot_id: String = Profiles.create("Test Bot")
	Profiles.switch_to(bot_id)
	var r = _report()
	_fake_save(r)
	r.write_marker({"prev_profile": before, "bot_profile": bot_id, "save_path": r.save_path})
	r.act("the last step it took")
	# The game goes down here: nothing closes the session.
	OS.remove_logger(r._catcher)
	r._catcher = null
	r._log.close()
	r._log = null
	assert_true(FileAccess.file_exists(DevTools.BOT_MARKER), "the marker outlives it")
	DevTools._recover_bot()
	assert_false(FileAccess.file_exists(DevTools.BOT_MARKER), "the next boot clears it")
	assert_eq(Profiles.active_id, before, "puts the player's profile back")
	assert_false(Profiles.has_profile(bot_id), "and removes the bot's")
	var crash: String = FileAccess.get_file_as_string(r.dir + "CRASH.md")
	assert_string_contains(crash, "the last step it took", "CRASH.md says what it was doing")
	assert_string_contains(FileAccess.get_file_as_string(r.dir + "report.md"),
		"The game stopped during this session", "and the report says so at the top")
	assert_true(FileAccess.file_exists(r.dir + "last_save.json"),
		"keeping the run as it was last saved, before the bot's profile goes")
