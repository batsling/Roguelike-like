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
	assert_eq(r.findings[r.order[1]]["save"], "", "a slow frame is not worth one")
	assert_eq(r.saves_kept, 1, "and a finding seen again keeps no second copy")
	var listed: Array = load(REPORT_SCRIPT).saves_of(r.dir)
	assert_eq(listed.size(), 1, "the Bot tab lists it to play again")
	assert_string_contains(FileAccess.get_file_as_string(r.dir + "report.md"), "save_01.json")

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
