extends Node

# THE TEST BOT: plays whole runs of the real game by itself, the way a player
# does, and writes down everything that goes wrong (scripts/dev/BotReport.gd).
# Started from the dev panel's Bot tab (`), or from the command line for a long
# unattended session:
#
#   godot --path . -- --bot runs=50 seed=1000 quit      (add --headless for no window)
#
# IT PLAYS THROUGH THE GAME'S OWN DOORS. A run is started the way the menu starts
# one (the character and player parked on GameState, then the run page loaded as
# the scene), every choice is made through the page's own API or by pressing a
# button on whatever screen is up, a camp leaves for the main menu as a camp does,
# and the run comes back through the menu's own Continue. So what it finds is
# what a player could meet — and the profile, the scenes and the save files all
# move as they do for a player.
#
# ON ITS OWN PROFILE. A session switches to a profile called "Test Bot" (emptied
# first), turns Unlock Everything on there so any player, character and Fracture
# can be rolled, and switches back and deletes it at the end: the player's saves,
# stats and unlocks are never touched. A session the game did not survive leaves
# a marker that DevTools reads at the next boot to switch back (BotReport
# .recover_crash).
#
# HOW IT PLAYS — the owner's answers of 5 Dec 2026, each where it is used:
#   who        every player × character in turn and every Fracture 0-10 in turn,
#              from where the seed puts it (_setup_for); the Bot tab or the command
#              line pins any of the three
#   where      the card nearest the Amulet nine times in ten, any card the tenth
#   each game  a Traditional game is almost never beaten but ticks more of its
#              goals; any other is beaten 50-95% of the time by where its Win %
#              (the games sheet) ranks (_game_odds). It logs 0-4 lost runs, ticks
#              K goals, sometimes the level-up, each weapon's goal (its charge)
#              and the status, bonus and event rows. One confirm in seven it
#              answers No first and ticks again (_think_again)
#   stuff      each run rolls a STYLE (_style): EVERYTHING uses every verb, bomb,
#              push, piece of loot, active item and shop buy whenever it may, to
#              hit rare interactions fast; SENSIBLE heals when low, buys only what
#              it can pay for in gold, keeps its bombs for bosses, eats when hungry
#              and reaches for a verb when no card gets it nearer the Amulet
# It makes camp and comes back 15% of the time. Everything a screen asks (hauls,
# chests, drops, curses, events, picks, aims) is answered; a screen it does not
# know gets a random button, forward-looking ones first.
#
# WHAT IT WATCHES FOR, besides every engine and script error (the report's logger):
#   stuck      the page stops moving, a screen will not close, an offering has no
#              cards, an armed piece has nowhere to land
#   invariant  a rule of the run broken: a counter below 0, Health above Max
#              Health, Gold below what a Credit Card allows, a run going on with
#              no Health and no Shields, two bodies with one id, a hole in the pack
#   slow       a frame that took over two seconds
#   hang       no frame at all for twenty seconds: a watchdog thread sees it, files
#              it with the last steps and keeps the run's save, since the main
#              thread that would is the one that is stuck
#   leak       the node count at the start of a run climbing over the session
#   left       the page left for the menu when the bot did not ask it to
#
# Each run plays seed + i, and the bot's own choices are drawn from the same seed,
# so a finding in a session's FIRST run replays from its seed. A later run also
# rolls off what the earlier ones left in the profile's lifetime stats (rift
# tallies, recent starts), so every serious finding keeps the run's save instead
# (BotReport.keep_save), which the Bot tab plays again.

signal finished(summary: Dictionary)

const OVERWORLD := "res://scenes/redesign2/Overworld2.tscn"
const MENU := "res://scenes/menu/MainMenu.tscn"
const REPORT_SCRIPT := "res://scripts/dev/BotReport.gd"
const LayoutCheck := preload("res://scripts/dev/LayoutCheck.gd")
# HOW THE SCREEN LOOKS (the owner, 10 Dec 2026: "make sure with all these tests that
# there aren't any visual issues and that things look clean"). A kind of screen the
# session has not shown before is given LOOK_SETTLE frames to finish opening, then
# photographed for the report (BotReport.save_screen) and measured (LayoutCheck);
# one already seen is measured as it stands, at most once every LOOK_EVERY frames
# while it stays up, since a screen's content changes under it (a pack fills up).
const LOOK_SETTLE := 8
const LOOK_EVERY := 120
const LOOK_RECHECK := 30
const PROFILE_NAME := "Test Bot"
const MAX_GAMES := 90
const MAX_SETTLE := 60
# A CURSE PLACED IS PROGRESS, NOT A STEP (10 Dec 2026). A curse is one modal each,
# and a run that copies a Calling Bell 127 times has 127 of them to place in a row:
# session AT (seed 553015) placed curses until the settle ran out and filed a page
# that "never went quiet" while every step had closed a modal. A curse answered
# gives its step back; this is the ceiling on that, so a curse that came back
# forever would still be filed.
const MAX_SETTLE_CURSES := 2000
const SLOW_FRAME_MS := 2000
const HANG_MS := 20000
# Unattended (`quit`), a game frozen this long is ended, so a night's session
# finishes rather than sitting on one freeze; the next boot writes it up.
const HANG_KILL_MS := 120000
const WATCH_DELAY := 0.35
const LEAK_NODES := 3000
const LEAK_ORPHANS := 1000
# The run's counters that can never be below 0.
const COUNTERS := ["bash", "push", "transmute", "scramble", "bombs", "keys",
	"dash_charges", "shields", "bonus_shields", "hunger"]
const BACK_WORDS := ["cancel", "back", "close", "✕", "×", "skip", "leave", "no"]
# Never pressed: what closes the game or leaves it. (Launching a real game or
# opening a page is refused by the game itself while the bot plays — GameData
# ._bot_playing — so a button this list misses still goes nowhere.) "Main menu"
# is the run-over screen's, met when a run ends in the middle of a use screen the
# bot is pressing through: it filed "the page left the run" against itself twice
# in one session (5 Dec 2026).
const NEVER_WORDS := ["quit", "desktop", "play the real game", "open source", "steam",
	"main menu"]
# The two ways a run spends its things; "" rolls one per run, half and half.
const STYLE_EVERYTHING := "everything"
const STYLE_SENSIBLE := "sensible"
const STYLES := [STYLE_EVERYTHING, STYLE_SENSIBLE]
# Where it goes: the card nearest the Amulet, but for one time in ten.
const AMULET_FIRST := 0.9
# A game's odds by its kind and its Win % (_game_odds, _beat_chance).
const EASIEST_BEAT := 0.95
const HARDEST_BEAT := 0.5
const TRADITIONAL_BEAT_CHANCE := 0.03
# SENSIBLE reaches for healing at or under this share of Max Health.
const LOW_HEALTH := 0.4
# EVERYTHING's caps on one game or one shop, so a pack of 40 pieces or a purse
# that never empties still lets the run move on.
const EVERYTHING_LOOT := 8
const EVERYTHING_ITEMS := 6
const EVERYTHING_BOMBS := 4
const EVERYTHING_BUYS := 10

var running: bool = false
var report = null                    # the session's BotReport
var last_summary: Dictionary = {}
var runs: int = 10
var seed0: int = 0
var watch: bool = false
var max_games: int = MAX_GAMES
# Pins from the Bot tab or the command line: empty (or -1) cycles / rolls.
var pin_player: StringName = &""
var pin_character: StringName = &""
var pin_fracture: int = -1
var pin_style: String = ""
# THE COLLAPSE, BROUGHT FORWARD (9 Dec 2026). Fracture 10's walk home with the
# Amulet (docs/fracture-design.md §7) only starts once the Amulet is beaten on
# Fracture 10, and the bot dies there within five games, so no session ever
# reached it. With `collapse` = N, a run that has played N games is turned round
# where it stands. It uses the dev panel's way in (Overworld2.begin_collapse_now),
# which raises the same screen, fractures the same road and points the same
# offering home. 0 leaves runs alone.
var collapse_after: int = 0

var _stop: bool = false
var _style: String = STYLE_SENSIBLE
var _win_ranks: Dictionary = {}      # game id -> where its Win % ranks (rank_win_rates)
var _host: Node = null               # a test mounts the page here instead of as the scene
var _isolate: bool = true
var _quit: bool = false
var _rng := RandomNumberGenerator.new()
var _ui = null
var _run_i: int = 0
var _game_i: int = 0
var _run_seed: int = 0
# Gold at the last invariant check: a debt past the Credit Card's allowance is
# only a finding when gold FELL there (see _check_invariants).
var _last_gold: int = 0
var _expect_leave: bool = false
var _camp_left: bool = false
var _changing: bool = false
var _last_tick: int = 0
var _baseline: Dictionary = {}
var _shopping: bool = false
var _prev_profile: String = ""
var _bot_profile: String = ""
var _prev_bypass: bool = false
var _first_nodes: int = -1
var _first_orphans: int = -1
var _leak_said: bool = false
var _watchdog: Thread = null
var _watching: bool = false
var _alive_msec: int = 0             # the last frame's end, written by the main thread
var _strip: CanvasLayer = null
var _strip_label: Label = null

# What the bot is doing, for every finding filed while it does it.
var _doing: String = "":
	set(v):
		_doing = v
		if report != null:
			report.ctx["doing"] = v

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

# --- starting and stopping -------------------------------------------------------

# Options: runs, seed (0 = a fresh one), watch (a beat between steps, to follow
# it), max_games (a run's cap), quit (exit when done, with code 1 if anything
# serious was found), isolate (false: stay on the active profile — tests), host (a
# node to mount the page under instead of changing scene — tests); and the pins,
# player / character (an id) / fracture (0-10) / style (everything, sensible),
# each left out to cycle or roll it; and collapse (turn each run round for home
# after that many games, see `collapse_after`).
func start(opts: Dictionary = {}) -> bool:
	if running:
		return false
	runs = maxi(1, int(opts.get("runs", 10)))
	seed0 = int(opts.get("seed", 0))
	if seed0 <= 0:
		seed0 = randi_range(1, 9_000) * 1000
	watch = bool(opts.get("watch", false)) and DisplayServer.get_name() != "headless"
	max_games = maxi(1, int(opts.get("max_games", MAX_GAMES)))
	_host = opts.get("host", null)
	_isolate = bool(opts.get("isolate", true))
	_quit = bool(opts.get("quit", false))
	pin_player = StringName(opts.get("player", ""))
	pin_character = StringName(opts.get("character", ""))
	pin_fracture = clampi(int(opts.get("fracture", -1)), -1, Fracture.MAX)
	pin_style = String(opts.get("style", ""))
	if not STYLES.has(pin_style):
		pin_style = ""
	collapse_after = maxi(0, int(opts.get("collapse", 0)))
	_stop = false
	running = true
	_session()
	return true

# Stop after the step under way; the session still closes properly.
func stop() -> void:
	_stop = true

func _session() -> void:
	report = load(REPORT_SCRIPT).new()
	report.begin({"runs": runs, "seed": seed0, "watch": watch, "max_games": max_games,
		"player": String(pin_player), "character": String(pin_character),
		"fracture": pin_fracture, "style": pin_style, "collapse": collapse_after})
	_last_tick = Time.get_ticks_msec()
	_build_strip()
	_prev_bypass = Achievements.bypass
	Achievements.bypass = true
	if _isolate:
		await _enter_profile()
	report.save_path = SaveSystem.slot_path(SaveSystem.AUTOSAVE_SLOT)
	report.write_marker({"prev_profile": _prev_profile, "bot_profile": _bot_profile,
		"save_path": report.save_path})
	_start_watchdog()
	# The page compiles its on-demand screens in the background once it is up — but
	# not headless (Overworld2._warm_screens), where the first of each was then
	# compiled mid-click and filed as a slow frame. Compiled here instead, so a slow
	# frame is the game being slow.
	_changing = true
	for path in load("res://scripts/redesign2/Overworld2.gd").WARM_SCREENS:
		load(path)
	_changing = false
	_alive_msec = Time.get_ticks_msec()
	_last_tick = _alive_msec
	_first_nodes = -1
	_first_orphans = -1
	_leak_said = false
	for i in range(runs):
		if _stop:
			break
		_run_i = i + 1
		var row: Dictionary = await _play_run(seed0 + i)
		report.end_run(row)
	_doing = "closing the session"
	_stop_watchdog()
	await _close_page()
	RunConfig.reset()
	SaveSystem.cancel_pending_resume()
	for meta in ["pending_character2", "pending_player2"]:
		if GameState.has_meta(meta):
			GameState.remove_meta(meta)
	if _isolate:
		_leave_profile()
	Achievements.bypass = _prev_bypass
	report.finish("stopped" if _stop else "finished")
	last_summary = report.summary()
	running = false
	_free_strip()
	print("TEST BOT: %d runs, %d games, %s — %s" % [int(last_summary["runs"]),
		int(last_summary["games"]), last_summary["headline"],
		ProjectSettings.globalize_path(String(last_summary["dir"]) + "report.md")])
	if DisplayServer.get_name() != "headless":
		Notifications.notify("Test bot: %s, %s. Report in the dev panel's Bot tab." % [
			Plural.count(int(last_summary["runs"]), "run"), last_summary["headline"]],
			UITheme.SUCCESS if int(last_summary["serious"]) == 0 else UITheme.DANGER)
	finished.emit(last_summary)
	if _quit:
		get_tree().quit(1 if int(last_summary["serious"]) > 0 else 0)

# --- the profile -----------------------------------------------------------------

func _enter_profile() -> void:
	_prev_profile = Profiles.active_id
	report.write_marker({"prev_profile": _prev_profile})
	# Off the run page first, so a run the player is in is put away under THEIR
	# profile as it stands (the page saves as the run moves).
	if _host == null:
		var cur: Node = get_tree().current_scene
		if cur == null or cur.scene_file_path != MENU:
			await _change_scene(MENU)
	_bot_profile = ""
	for p in Profiles.list():
		if String(p.get("name", "")) == PROFILE_NAME and String(p.get("id", "")) != _prev_profile:
			_bot_profile = String(p["id"])
	if _bot_profile == "":
		_bot_profile = Profiles.create(PROFILE_NAME)
	Profiles.wipe(_bot_profile)
	Profiles.switch_to(_bot_profile)
	# Per profile: any player, character and Fracture can be rolled on this one.
	Settings.set_unlock_everything(true)

func _leave_profile() -> void:
	if _prev_profile != "" and Profiles.has_profile(_prev_profile):
		Profiles.switch_to(_prev_profile)
	if _bot_profile != "" and _bot_profile != _prev_profile \
			and Profiles.active_id != _bot_profile:
		Profiles.delete(_bot_profile)
	_bot_profile = ""

# --- the page --------------------------------------------------------------------

func _change_scene(path: String) -> Node:
	var old: Node = get_tree().current_scene
	var old_id: int = old.get_instance_id() if old != null else 0
	get_tree().change_scene_to_file(path)
	return await _wait_for_scene(path, old_id)

# The new scene once it is up and ready, or null after ten seconds of waiting.
func _wait_for_scene(path: String, old_id: int) -> Node:
	_changing = true
	var found: Node = null
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 10000:
		await get_tree().process_frame
		var cur: Node = get_tree().current_scene
		if cur != null and is_instance_valid(cur) and cur.get_instance_id() != old_id \
				and cur.scene_file_path == path and cur.is_node_ready():
			found = cur
			break
	await get_tree().process_frame
	_changing = false
	_last_tick = Time.get_ticks_msec()
	return found

# A new run, the way the menu starts one: the picks parked, the page loaded.
func _open_page(character_id: StringName, player_id: StringName) -> void:
	GameState.set_meta("pending_character2", character_id)
	GameState.set_meta("pending_player2", player_id)
	if _host != null:
		_unmount()
		await _frames(1)
		_mount()
	else:
		_ui = await _change_scene(OVERWORLD)
	_camp_left = false
	await _frames(2)
	if not _left():
		_mark_baseline()

# Continue, the way the menu does it.
func _resume_page() -> void:
	if _host != null:
		_unmount()
		await _frames(2)
		if not SaveSystem.load_autosave():
			_ui = null
			return
		_mount()
	else:
		var menu: Node = null
		for _i in range(120):
			menu = get_tree().current_scene
			if menu != null and is_instance_valid(menu) and menu.scene_file_path == MENU \
					and menu.is_node_ready():
				break
			menu = null
			await get_tree().process_frame
		if menu == null:
			menu = await _change_scene(MENU)
		if menu == null:
			_ui = null
			return
		var old_id: int = menu.get_instance_id()
		if menu.has_method("_resume_save"):
			menu._resume_save({"autosave": true})
		elif SaveSystem.load_autosave():
			get_tree().change_scene_to_file(OVERWORLD)
		_ui = await _wait_for_scene(OVERWORLD, old_id)
	_camp_left = false
	await _frames(2)
	if not _left():
		_mark_baseline()

func _close_page() -> void:
	if _host != null:
		_unmount()
		await _frames(2)
		return
	var cur: Node = get_tree().current_scene
	if cur == null or cur.scene_file_path != MENU:
		await _change_scene(MENU)
	_ui = null

func _mount() -> void:
	_ui = load(OVERWORLD).instantiate()
	# Mounted under a test's node, a made camp must not take the test's scene down.
	_ui.camp_exit = func() -> void: _camp_left = true
	_host.add_child(_ui)

func _unmount() -> void:
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
	_ui = null

# The page is gone: freed, replaced as the scene, or (mounted) left by a camp.
func _left() -> bool:
	if _ui == null or not is_instance_valid(_ui) or _ui.is_queued_for_deletion() \
			or not _ui.is_inside_tree():
		return true
	if _host != null:
		return _camp_left
	return get_tree().current_scene != _ui

# The run is over (or the page is gone): nothing more is used, pressed or aimed.
# A run can end in the middle of a game (a teleport out of the Amulet game won
# one until 10 Dec 2026), and the bot used to carry on using its loot: the use
# screen's driver found the run-over screen on top and pressed "⟳ Another run",
# then Cancel on the picker, and the page left for the menu.
func _run_ended() -> bool:
	return _left() or GameLoop2.run_over or _ui._phase == _ui.Phase.OVER

# --- one run ---------------------------------------------------------------------

func _play_run(run_seed: int) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	_run_seed = run_seed
	_rng.seed = run_seed
	seed(run_seed)
	_game_i = 0
	_last_gold = 0
	_sync_ctx("")
	var setup: Dictionary = _setup_for(run_seed)
	var player = setup["player"]
	var ch = setup["character"]
	var fracture: int = int(setup["fracture"])
	_style = pin_style if pin_style != "" else STYLES[_rng.randi_range(0, STYLES.size() - 1)]
	var row: Dictionary = {"run": _run_i, "seed": run_seed, "character": String(ch.id),
		"player": String(player.id), "fracture": fracture, "style": _style, "amulet": "",
		"result": "cap", "games": 0, "camps": 0, "reloads": 0, "max_tier": 0, "won": false,
		"kills": 0, "lost_runs": 0, "escapes": 0, "events_seen": 0, "shops_used": 0,
		"items_used": 0, "loot_used": 0, "bombs_used": 0, "peak_board": 0, "beaten": 0,
		"played": [], "collapsed": false}
	await _act("new run, seed %d: %s as %s, Fracture %d, %s" % [run_seed, player.id, ch.id,
		fracture, _style])
	GameStats.set_player_fracture_pick(player.id, fracture)
	RunConfig.reset()
	RunConfig.apply({"seed": run_seed})
	SaveSystem.cancel_pending_resume()
	await _open_page(ch.id, player.id)
	if _left():
		report.record("stuck", "the run page did not open")
		row["result"] = "no page"
		return _end_row(row, t0)
	row["fracture"] = GameState.fracture
	row["amulet"] = String(GameState.amulet_game_id)
	_check_growth()
	if _ui._start_options.is_empty():
		report.record("stuck", "a new run offered no starts")
	else:
		var s: int = _rng.randi_range(0, _ui._start_options.size() - 1)
		await _act("choose start %d of %d" % [s + 1, _ui._start_options.size()])
		_ui.choose_start(s)
	await _settle(row)
	var last_sig: String = ""
	var same: int = 0
	while _game_i < max_games:
		if _stop:
			row["result"] = "stopped"
			break
		if _left():
			if not await _come_back(row):
				break
			continue
		if GameLoop2.run_over or _ui._phase == _ui.Phase.OVER:
			break
		_check_invariants()
		var sig: String = "%s|%s|%d|%d" % [_ui._phase, GameState.current_game_id,
			GameLoop2.stack.size(), _game_i]
		if sig == last_sig:
			same += 1
			if same > 4:
				report.record("stuck", "the page stopped moving", "", "",
					"phase %s, open: %s" % [_ui._phase, _open_screens()])
				row["result"] = "stuck"
				break
		else:
			same = 0
		last_sig = sig
		if _collapse_due(row):
			await _turn_round(row)
			await _settle(row)
			continue
		match _ui._phase:
			_ui.Phase.SELECT:
				await _choose_next(row)
			_ui.Phase.PLAYING:
				await _play_game(row)
			_ui.Phase.START_SELECT:
				await _act("choose the first start")
				_ui.choose_start(0)
		await _settle(row)
		# Make camp now and then, and come back to the run from its save, the way a
		# session ends and the next one starts.
		if not _left() and not _stop and _ui._phase == _ui.Phase.SELECT \
				and not GameLoop2.run_over and _rng.randf() < 0.15:
			await _camp(row)
	if not _left() and (GameLoop2.run_over or _ui._phase == _ui.Phase.OVER):
		row["won"] = GameLoop2.won
		row["result"] = "won" if GameLoop2.won else "died"
		if bool(row["collapsed"]):
			row["result"] = "home" if GameLoop2.won else "died going home"
	await _act("run over: %s after %d games" % [row["result"], _game_i])
	return _end_row(row, t0)

# Between games, once the run has played `collapse_after` of them, and once.
func _collapse_due(row: Dictionary) -> bool:
	return collapse_after > 0 and not bool(row["collapsed"]) and _game_i >= collapse_after \
		and _ui._phase == _ui.Phase.SELECT and not GameState.carrying_amulet \
		and not GameLoop2.run_over

# The Collapse on demand: the road walked fractures, the start becomes the goal,
# and the screen that says so goes up (the settle after this answers it).
func _turn_round(row: Dictionary) -> void:
	row["collapsed"] = true
	await _act("turn the run round for home (the Collapse, after %d games)" % _game_i)
	_ui.begin_collapse_now()
	if not GameState.carrying_amulet:
		_broken("the Collapse did not put the Amulet in hand")
	elif GameState.goal_game_id() != GameState.start_game_id:
		_broken("the Collapse did not make the start the goal")

# WHO PLAYS, IN TURN (the owner, 5 Dec 2026): every player × character pair in
# order, and the Fractures 0-10 in order, so a session covers them rather than
# leaving it to the dice. The run's seed is its place in both, so runs step through
# them, a session on another seed starts somewhere else, and a seed always plays
# the same setup. The player changes every run and the character every
# players-th run, so even a short session sees every player (with the character
# changing slowest, a 12-run session was 12 runs of one player). With 3 players and
# 12 characters the cycles are 36 and 11 long, so every pair meets every Fracture
# within 396 runs. A pin holds its part still; a pin that names nothing is said
# and left out.
func _setup_for(run_seed: int) -> Dictionary:
	var players: Array = _pinned(Data.all_players(), pin_player, "player")
	var chars: Array = Data.all_characters2()
	chars.sort_custom(func(a, b) -> bool: return String(a.id) < String(b.id))
	chars = _pinned(chars, pin_character, "character")
	var k: int = posmod(run_seed, players.size() * chars.size())
	@warning_ignore("integer_division")
	var c: int = k / players.size()
	return {"player": players[k % players.size()], "character": chars[c],
		"fracture": pin_fracture if pin_fracture >= 0 else posmod(run_seed, Fracture.MAX + 1)}

func _pinned(all: Array, pin: StringName, what: String) -> Array:
	if pin == &"":
		return all
	var hit: Array = all.filter(func(x) -> bool: return x.id == pin)
	if hit.is_empty():
		print("TEST BOT: no %s called %s, so every %s takes a turn" % [what, pin, what])
		return all
	return hit

func _end_row(row: Dictionary, t0: int) -> Dictionary:
	row["games"] = _game_i
	row["end_hp"] = GameState.hp
	row["end_gold"] = GameState.gold
	row["nodes"] = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	row["orphans"] = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	row["mem_mb"] = int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0)
	row["secs"] = (Time.get_ticks_msec() - t0) / 1000
	return row

# The page went: a camp was made (a camp is the last thing a session does, and
# leaves for the menu), or something pressed a way out. A player comes back with
# Continue, and so does the bot.
func _come_back(row: Dictionary) -> bool:
	var expected: bool = _expect_leave
	_expect_leave = false
	if not expected:
		report.record("left", "the page left the run without being asked", "", "",
			"after: %s" % _doing)
	if GameLoop2.run_over or not SaveSystem.has_autosave():
		row["result"] = "left"
		return false
	await _act("continue the run from its save")
	await _resume_page()
	if _left():
		report.record("stuck", "Continue did not bring the run back")
		row["result"] = "lost on reload"
		return false
	row["reloads"] = int(row["reloads"]) + 1
	if _ui._phase == _ui.Phase.START_SELECT:
		_broken("a continued run came back on the start screen")
	return true

func _camp(row: Dictionary) -> void:
	_doing = "camp"
	var screen = _ui.open_camp()
	if screen == null:
		return
	await _frames(2)
	var deal: Array = screen.options() if screen.has_method("options") else []
	_expect_leave = true
	if deal.is_empty():
		await _press_random_button(screen, true)
	else:
		var opt: Dictionary = deal[_rng.randi_range(0, deal.size() - 1)]
		await _act("make camp: %s" % opt.get("id", "?"))
		# Through the Camp's own pick, as a click is: it closes the Camp and then
		# answers the page. Calling the page's camp_choose straight left the Camp
		# up over a Tinker's "Click 1 relic…" pick, a screen no player can reach
		# (VF's screenshot 32, 10 Dec 2026).
		if screen.has_method("pick"):
			screen.pick(opt)
		else:
			_ui.camp_choose(opt)
	await _settle(row)
	if _left():
		row["camps"] = int(row["camps"]) + 1
	else:
		_expect_leave = false

# --- what must always hold ---------------------------------------------------------

func _broken(title: String, detail: String = "") -> void:
	report.record("invariant", title, "", "", detail)

# Checked between steps, when the page has settled.
func _check_invariants() -> void:
	for f in COUNTERS:
		if int(GameState.get(f)) < 0:
			_broken("%s went below 0" % f, "%s = %d" % [f, int(GameState.get(f))])
	if GameState.hp > GameState.max_hp:
		_broken("Health is above Max Health", "Health %d, Max Health %d" % [GameState.hp, GameState.max_hp])
	if GameState.hp < 0 or GameState.max_hp < 0:
		_broken("Health or Max Health is below 0", "Health %d, Max Health %d" % [GameState.hp, GameState.max_hp])
	# A DEBT MAY STAND past the allowance, but never FALL past it. The Credit Card
	# can leave the pack while you owe (A Note For Yourself, a bin, a transmute), and
	# the debt stays until gold pays it down (GameState.set_gold). This compared
	# gold with the allowance alone, so it filed a standing debt as a broken rule
	# (session AN, 10 Dec 2026: -6 Gold owed, then the card left for a note).
	var allowed: int = -GameState.gold_debt_limit()
	if GameState.gold < allowed and GameState.gold < _last_gold:
		_broken("Gold went below what a Credit Card allows",
			"Gold %d (was %d), debt allowed %d" % [GameState.gold, _last_gold,
				GameState.gold_debt_limit()])
	_last_gold = GameState.gold
	if GameState.out_of_health() and not GameLoop2.run_over:
		_broken("the run goes on with no Health and no Shields",
			"Health %d/%d, permanent Shields %d" % [GameState.hp, GameState.max_hp, GameState.bonus_shields])
	var seen: Dictionary = {}
	for e in GameLoop2.stack:
		var inst: int = int(e.get("instance", 0))
		if inst <= 0:
			_broken("a body on the board has no instance id")
		elif seen.has(inst):
			_broken("two bodies on the board share an instance id", "instance %d" % inst)
		seen[inst] = true
		if e.get("enemy") == null:
			_broken("a body on the board has no enemy", "instance %d" % inst)
	for entry in GameState.loot_items:
		if not (entry is Dictionary):
			_broken("the pack holds something that is not a piece", str(entry).left(80))
	for item in GameState.inventory:
		if item == null:
			_broken("the inventory holds a null item")
	# A use screen waiting on a throw while nothing is armed on the board waits for
	# good: the click that would bring it back can never come.
	if not _left() and _ui._throw_modal != null and is_instance_valid(_ui._throw_modal) \
			and _ui._board != null and is_instance_valid(_ui._board) and not _ui._board.is_aiming():
		_broken("a use screen waits on a throw with nothing armed",
			"modal %s, visible %s" % [_ui._throw_modal.name, _ui._throw_modal.visible])

# The page is built fresh at the start of every run, so its size there should not
# climb across a session.
func _check_growth() -> void:
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if _first_nodes < 0:
		_first_nodes = nodes
		_first_orphans = orphans
		return
	if _leak_said:
		return
	if nodes - _first_nodes > LEAK_NODES or orphans - _first_orphans > LEAK_ORPHANS:
		_leak_said = true
		report.record("leak", "the node count keeps growing from run to run", "", "",
			"%d nodes (%d orphans) at the start of run 1, %d (%d) at the start of run %d" % [
				_first_nodes, _first_orphans, nodes, orphans, _run_i])

# --- the offering --------------------------------------------------------------

func _choose_next(row: Dictionary) -> void:
	_doing = "offering"
	await _look()
	if _left():
		return
	# A shop here, or a full shop bar to open one with: EVERYTHING always walks in,
	# SENSIBLE most of the time.
	var here: StringName = GameState.current_game_id
	if (_ui._shop_here != &"" or ShopSystem.can_open_at(here)) \
			and (_style == STYLE_EVERYTHING or _rng.randf() < 0.7):
		await _shop(row)
		if _left():
			return
	if _ui._asking_return():
		await _act("answer the way back")
		_ui.pick(_rng.randi_range(0, _ui._choices.size() - 1))
		return
	if _style == STYLE_EVERYTHING:
		await _every_verb(row)
	else:
		await _sensible_verb(row)
	if _left() or _ui._phase != _ui.Phase.SELECT:
		return
	if _ui._choices.is_empty():
		report.record("stuck", "an offering with no cards", "", "",
			"at %s, neighbours %s, keys %d, dash %s" % [here, RunGraph.neighbors(here),
				GameState.keys, _ui._dash_mode])
		# An empty Dash list has a Cancel, and a player would press it.
		if _ui._dash_mode:
			_ui.cancel_dash()
		return
	# HEAD FOR THE AMULET (the owner, 5 Dec 2026), like a player with a map, and
	# wander one time in ten.
	var idx: int = _rng.randi_range(0, _ui._choices.size() - 1)
	if _rng.randf() < AMULET_FIRST and _nearest_card() >= 0:
		idx = _nearest_card()
	var slot: String = String(_ui._choices[idx].get("slot", ""))
	if _rng.randf() < 0.5:
		await _act("open the card for %s and travel" % slot)
		var modal = _ui.open_choice(idx)
		await _frames(1)
		if modal != null and is_instance_valid(modal):
			await _beat()
			modal.travel()
		elif not _left():
			_ui.pick(idx)
	else:
		await _act("pick %s" % slot)
		_ui.pick(idx)
	await _frames(1)

# The card nearest the Amulet (the Amulet's own card first), or -1 when no card's
# road to it is known.
func _nearest_card() -> int:
	var idx: int = -1
	var best: int = 1 << 30
	for i in range(_ui._choices.size()):
		var steps: int = _card_steps(_ui._choices[i])
		if steps >= 0 and steps < best:
			best = steps
			idx = i
	return idx

# Hops from a card to the Amulet: 0 on the Amulet's own card, -1 when unknown.
#
# THE PAGE'S OWN ROUTE BADGE (Overworld2.steps_to_amulet), which counts only
# games still standing since the owner chose that on 11 Dec 2026. The bot used to
# keep its own copy of that count: session BH (10 Dec 2026) stood on Blood
# Dungeon with five of its six doors bashed, the badge read 3 hops through the
# bashed Spelunky Classic, and the bot walked into the dead end and back out of
# it for 27 games. The badge now says what the bot was working out for itself.
func _card_steps(c: Dictionary) -> int:
	if bool(c.get("amulet", false)):
		return 0
	return _open_steps(StringName(c.get("slot", &"")))

func _open_steps(game_id: StringName) -> int:
	return _ui.steps_to_amulet(game_id)

func _offering_gone() -> bool:
	return _left() or _ui._phase != _ui.Phase.SELECT

# EVERYTHING: each verb it holds, once on every offering.
func _every_verb(row: Dictionary) -> void:
	if GameState.transmute > 0 and not _ui._choices.is_empty():
		await _act("transmute")
		_ui.transmute_choice(_rng.randi_range(0, _ui._choices.size() - 1))
		await _settle(row)
	if _offering_gone():
		return
	if GameState.bash > 0 and not _ui._choices.is_empty():
		await _act("bash")
		_ui.bash_choice(_rng.randi_range(0, _ui._choices.size() - 1))
		await _settle(row)
	if _offering_gone():
		return
	if GameState.scramble > 0:
		await _act("scramble")
		_ui.scramble()
		await _settle(row)
	if _offering_gone():
		return
	# Last: a Dash puts an armed verb down (Overworld2.dash).
	if GameState.dash_charges > 0:
		await _act("dash")
		_ui.dash()
		await _use_dash_bar()
		await _settle(row)

# The Dash's own controls: a letter typed, another order, then the search cleared,
# as a player looking for a game would.
func _use_dash_bar() -> void:
	var window = _ui.offer_path()
	if not _ui._dash_mode or window == null or _ui._dash.search_box == null:
		return
	var letter: String = "aeiostrz"[_rng.randi_range(0, 7)]
	await _act("dash search \"%s\"" % letter)
	_ui._dash.search = letter
	window.apply_filter()
	await get_tree().process_frame
	var orders: Array = _ui._dash.sort_buttons
	(orders[_rng.randi_range(0, orders.size() - 1)] as Button).pressed.emit()
	await get_tree().process_frame
	_ui._dash.search = ""
	window.apply_filter()

# SENSIBLE: a scramble, or failing that a Dash, when no card on offer gets it
# nearer the Amulet than where it stands; a bash or a transmute now and then.
func _sensible_verb(row: Dictionary) -> void:
	var here_steps: int = _open_steps(GameState.current_game_id)
	var near: int = _nearest_card()
	var best: int = _card_steps(_ui._choices[near]) if near >= 0 else -1
	var no_help: bool = here_steps > 0 and (best < 0 or best >= here_steps)
	var roll: float = _rng.randf()
	if no_help and GameState.scramble > 0:
		await _act("scramble: no card gets nearer the Amulet")
		_ui.scramble()
	elif no_help and GameState.dash_charges > 0:
		await _act("dash: no card gets nearer the Amulet")
		_ui.dash()
		await _use_dash_bar()
	elif roll < 0.05 and GameState.bash > 0 and not _ui._choices.is_empty():
		await _act("bash")
		_ui.bash_choice(_rng.randi_range(0, _ui._choices.size() - 1))
	elif roll < 0.10 and GameState.transmute > 0 and not _ui._choices.is_empty():
		await _act("transmute")
		_ui.transmute_choice(_rng.randi_range(0, _ui._choices.size() - 1))
	await _settle(row)

func _shop(row: Dictionary) -> void:
	await _act("open the shop")
	var modal = _ui.press_shop_bar()
	await _frames(2)
	if modal == null or not is_instance_valid(modal):
		return
	row["shops_used"] = int(row["shops_used"]) + 1
	_shopping = true
	var shelf = modal.shelf()
	var id: StringName = modal.node_id()
	if shelf != null:
		if _style == STYLE_EVERYTHING:
			await _buy_everything(shelf, id, row)
		else:
			await _buy_sensibly(shelf, id, row)
	# A bomb on the shop: EVERYTHING half the times it may; SENSIBLE keeps its bombs
	# for bosses.
	if _style == STYLE_EVERYTHING and is_instance_valid(modal) and not _left() \
			and ShopSystem.can_bomb(id) and _rng.randf() < 0.5:
		await _act("bomb the shop")
		modal.bomb()
		await _settle(row)
	_shopping = false
	if is_instance_valid(modal):
		await _act("leave the shop")
		modal.close()
	await _settle(row)

# EVERYTHING: buy whatever it can pay for (a Credit Card's debt and Health
# prices included), items and loot, and reroll when nothing is left it can buy.
func _buy_everything(shelf, id: StringName, row: Dictionary) -> void:
	var rerolls: int = 0
	for _t in range(EVERYTHING_BUYS):
		if not is_instance_valid(shelf) or _left():
			return
		var i: int = _shop_pick(ShopSystem.stock(id), false)
		if i >= 0:
			await _act("buy item %d" % (i + 1))
			shelf.buy(i)
			await _settle(row)
			continue
		var j: int = _shop_pick(ShopSystem.loot_stock(id), false)
		if j >= 0:
			await _act("buy loot %d" % (j + 1))
			shelf.buy_loot(j)
			await _settle(row)
			continue
		if rerolls >= 2:
			return
		rerolls += 1
		await _act("reroll the shop")
		if not shelf.reroll():
			return
		await _settle(row)

# SENSIBLE: one item and one piece of loot at most, paid out of its own gold (no
# debt, and Health only with plenty to spare), healing first when Health is low;
# a reroll now and then.
func _buy_sensibly(shelf, id: StringName, row: Dictionary) -> void:
	var low: bool = _health_low()
	var i: int = _shop_pick(ShopSystem.stock(id), true, low)
	if i >= 0 and (low or _rng.randf() < 0.6):
		await _act("buy item %d" % (i + 1))
		shelf.buy(i)
		await _settle(row)
	if not is_instance_valid(shelf) or _left():
		return
	var j: int = _shop_pick(ShopSystem.loot_stock(id), true, low)
	if j >= 0 and (low or _rng.randf() < 0.5):
		await _act("buy loot %d" % (j + 1))
		shelf.buy_loot(j)
		await _settle(row)
	if is_instance_valid(shelf) and not _left() and _rng.randf() < 0.1:
		await _act("reroll the shop")
		shelf.reroll()
		await _settle(row)

# A random unsold slot of a shop row the bot can pay for, or -1. `own_way`: out of
# its own gold, or in Health with over 60% left after; `heal_first`: a slot that
# heals, when there is one.
func _shop_pick(rows: Array, own_way: bool, heal_first: bool = false) -> int:
	var ok: Array = []
	var heals: Array = []
	for k in range(rows.size()):
		var r: Dictionary = rows[k]
		if bool(r.get("sold", false)) or not ShopSystem.can_afford(r):
			continue
		if own_way:
			var price: int = ShopSystem.price_of(r)
			if ShopSystem.pays_in_health(r):
				if GameState.hp - price <= int(GameState.max_hp * 0.6):
					continue
			elif GameState.gold < price:
				continue
		ok.append(k)
		var def: Resource = Data.get_item2(StringName(r["item"])) if r.has("item") \
			else Achievements.loot_def(r.get("entry", {}))
		if _heals(def):
			heals.append(k)
	if heal_first and not heals.is_empty():
		return heals[_rng.randi_range(0, heals.size() - 1)]
	return ok[_rng.randi_range(0, ok.size() - 1)] if not ok.is_empty() else -1

func _health_low() -> bool:
	return GameState.hp <= int(GameState.max_hp * LOW_HEALTH)

# Whether using a piece of loot, or firing an active item, gives Health back.
static func _heals(def) -> bool:
	if def == null:
		return false
	if def is ItemData:
		for t in def.triggers:
			if t is Dictionary and String(t.get("on", "")) == "item_used" \
					and _has_heal(t.get("effects", [])):
				return true
		return false
	for field in ["effect", "quaff"]:
		var eff = def.get(field)
		if eff is Array and _has_heal(eff):
			return true
	return false

static func _has_heal(effects) -> bool:
	if not (effects is Array):
		return false
	for e in effects:
		if e is Dictionary and String(e.get("op", e.get("type", ""))) in ["gain_hp", "heal_full"]:
			return true
	return false

# --- one game ------------------------------------------------------------------

# HOW A GAME GOES, BY ITS KIND (the owner, 5 Dec 2026: "traditional games should
# usually almost never win, but are usually easier to do goals in"). A Traditional
# game is beaten 3% of the time, its goals are ticked from up to six coin flips
# at 85%, and the level-up and status rows are ticked more often; any other game is
# beaten as often as its difficulty says (_beat_chance), with up to four flips at
# n / (n + 2) for n bodies on the board. A Traditional game's escape opens after
# one lost run (GameLoop2.escape_after_lost_runs), so one it does not beat costs it
# about one.
func _game_odds(game: GameData, n: int) -> Dictionary:
	if game != null and game.type == GameData.GameType.TRADITIONAL:
		return {"beat": TRADITIONAL_BEAT_CHANCE, "flips": mini(6, n), "p": 0.85,
			"levelup": 0.6, "rows": 0.45, "weapon": 0.6}
	return {"beat": _beat_chance(game), "flips": mini(4, n), "p": float(n) / float(n + 2),
		"levelup": 0.35, "rows": 0.25, "weapon": 0.5}

# BY HOW HARD THE GAME IS (the owner, 5 Dec 2026: the research behind the games
# sheet's `Win %`, tools/win_rate_research.py). A game's Win % is the share of its
# Steam owners who have EVER won it, which counts people who barely played, so it
# is read as a RANK, not a chance: of the non-Traditional games with a figure, the
# easiest is beaten 95% of the time, the hardest 50%, and each other by where its
# figure falls between them. A game with no figure plays like the middle one.
func _beat_chance(game: GameData) -> float:
	if _win_ranks.is_empty():
		_win_ranks = rank_win_rates(Data.all_games())
	var r: float = float(_win_ranks.get(game.id, 0.5)) if game != null else 0.5
	return lerpf(HARDEST_BEAT, EASIEST_BEAT, r)

# {game id: 0 (the lowest Win %) .. 1 (the highest)} over the non-Traditional
# games with a figure; tied figures share the middle of their places.
static func rank_win_rates(games: Array) -> Dictionary:
	var rated: Array = games.filter(func(g) -> bool:
		return g != null and g.has_win_rate() and g.type != GameData.GameType.TRADITIONAL)
	var out: Dictionary = {&"": 0.5}    # never empty, so it is built once a session
	var n: int = rated.size()
	if n == 0:
		return out
	rated.sort_custom(func(a, b) -> bool: return a.win_rate < b.win_rate)
	var i: int = 0
	while i < n:
		var j: int = i
		while j + 1 < n and is_equal_approx(rated[j + 1].win_rate, rated[i].win_rate):
			j += 1
		var place: float = (float(i + j) / 2.0) / float(n - 1) if n > 1 else 0.5
		for k in range(i, j + 1):
			out[rated[k].id] = place
		i = j + 1
	return out

func _kill_count(odds: Dictionary) -> int:
	var k: int = 0
	for _i in range(int(odds["flips"])):
		if _rng.randf() < float(odds["p"]):
			k += 1
	return k

func _lost_runs() -> int:
	var r: float = _rng.randf()
	if r < 0.45:
		return 0
	if r < 0.70:
		return 1
	if r < 0.85:
		return 2
	if r < 0.95:
		return 3
	return 4

func _play_game(row: Dictionary) -> void:
	_game_i += 1
	var game: GameData = _ui._chosen.get("game")
	var gid: String = String(game.id) if game != null else "?"
	_sync_ctx(gid)
	if game == null:
		_broken("a game is being played with no game chosen")
	var n: int = GameLoop2.stack.size()
	row["peak_board"] = maxi(int(row["peak_board"]), n)
	row["max_tier"] = maxi(int(row["max_tier"]), int(_ui._current_tier()))
	var odds: Dictionary = _game_odds(game, n)
	var k: int = _kill_count(odds)
	var lost: int = _lost_runs()
	var beat: bool = _rng.randf() < float(odds["beat"])
	# For the report's table of games by Win % (BotReport.games_by_win_rate): the
	# chance this game was given and how it ended. "run over" until it is beaten or
	# escaped, since a run can end inside a game.
	var note: Dictionary = {"id": gid, "win_rate": game.win_rate if game != null else -1.0,
		"traditional": game != null and game.type == GameData.GameType.TRADITIONAL,
		"chance": float(odds["beat"]), "end": "run over"}
	(row["played"] as Array).append(note)
	await _act("play %s: %d on the board, %d to kill, %d lost runs, %s" % [gid, n, k, lost,
		"beat it" if beat else "escape"])
	await _look()
	if _left():
		return
	# Kills spread through the evening: some before the lost runs, some after.
	var early: int = _rng.randi_range(0, k)
	await _kill(early, row)
	_eat_if_hungry()
	for _i in range(lost):
		if GameLoop2.run_over or _left():
			return
		await _act("log a lost run")
		if _ui.log_attempt() != "":
			row["lost_runs"] = int(row["lost_runs"]) + 1
		await _settle(row)
	if _moved_on(game, note):
		return
	await _kill(k - early, row)
	if _moved_on(game, note):
		return
	# The level-up, the weapons' goals and the status rows: ticked when the bot
	# "did" them, and before it spends things, so a weapon the tick fills is
	# swung in the same game.
	await _tick_extras(odds)
	if _moved_on(game, note):
		return
	await _use_things(row)
	if _moved_on(game, note):
		return
	_eat_if_hungry()
	if beat:
		if _rng.randf() < 0.5 and _ui.has_method("confirm_completed_game"):
			await _act("confirm %s completed" % gid)
			_ui.confirm_completed_game()
			await _frames(1)
			_press_confirm()
		else:
			await _act("report %s beaten" % gid)
			_ui.report(true)
		note["end"] = "beaten"
		row["beaten"] = int(row["beaten"]) + 1
	else:
		var guard: int = 0
		while not _left() and not _ui.can_escape() and not GameLoop2.run_over and guard < 8:
			guard += 1
			await _act("log a lost run to earn the escape")
			if _ui.log_attempt() != "":
				row["lost_runs"] = int(row["lost_runs"]) + 1
			await _settle(row)
		if _left() or GameLoop2.run_over:
			return
		if _ui.can_escape():
			await _act("escape %s" % gid)
			_ui.escape_game()
			note["end"] = "escaped"
			row["escapes"] = int(row["escapes"]) + 1
		else:
			report.record("stuck", "the escape never opened", "", "",
				"%s after %d lost runs" % [gid, guard])
			_ui.report(true)
	await _settle(row)

# Tick `count` goal rows on the checklist, the way a player does (box, then Yes).
# This game is over for the bot: the run ended, the page went, or the game in play
# is no longer this one. A Scroll of Teleportation read mid-game walks you out of it
# and the haul and the next game's card follow at once; the bot used to go on
# reporting the game it had left, against the one the teleport put in play.
func _moved_on(game: GameData, note: Dictionary) -> bool:
	if GameLoop2.run_over or _left():
		return true
	if _ui._phase != _ui.Phase.PLAYING or _ui._chosen.get("game") != game:
		if note.get("end", "") == "run over" and not GameLoop2.run_over:
			note["end"] = "left"
		return true
	return false

func _kill(count: int, row: Dictionary) -> void:
	for _i in range(count):
		if _left() or _ui._checklist == null:
			return
		var open: Array = []
		for entry in _ui._fulfil_checks:
			var cb: CheckBox = entry.get("check")
			var inst: int = int(entry.get("instance", 0))
			if GameLoop2.entry_for(inst).is_empty():
				continue
			if GameLoop2.row_answered("goal:%d" % inst):
				continue
			if cb != null and is_instance_valid(cb) and cb.disabled:
				continue
			# A GROUPED body's own box is hidden: its row's box (below) is what a
			# player ticks, then the body on the board.
			if cb != null and is_instance_valid(cb) and not cb.is_visible_in_tree():
				continue
			open.append(entry)
		for launch in _ui._checklist.goal_launchers:
			if _tickable(launch.get("check")):
				var group: Array = launch.get("group", [])
				open.append({"check": launch["check"],
					"instance": int(group[0]) if not group.is_empty() else 0, "group": group})
		if open.is_empty():
			return
		var pick: Dictionary = open[_rng.randi_range(0, open.size() - 1)]
		var inst: int = int(pick.get("instance", 0))
		var enemy = GameLoop2.entry_for(inst).get("enemy")
		await _act("tick the goal of %s%s" % [String(enemy.id) if enemy != null else str(inst),
			" (one of %d alike, picked on the board)" % (pick["group"] as Array).size()
				if pick.has("group") else ""])
		var target: int = GameLoop2.goal_target(inst)
		if pick.has("group"):
			await _tick(pick["check"])
		elif target > 1:
			for _j in range(target - GameLoop2.goal_progress(inst)):
				if _left():
					return
				_ui._checklist._count_up(inst, enemy)
				await _frames(1)
				_press_confirm()
		else:
			var cb: CheckBox = pick.get("check")
			if cb == null or not is_instance_valid(cb):
				continue
			cb.button_pressed = true
			await _frames(1)
			_press_confirm()
		row["kills"] = int(row["kills"]) + 1
		await _settle(row)

func _tick_extras(odds: Dictionary) -> void:
	if _ui._levelup_check != null and is_instance_valid(_ui._levelup_check) \
			and not _ui._levelup_check.disabled and _rng.randf() < float(odds["levelup"]):
		report.act("tick the level-up")
		_ui._levelup_check.button_pressed = true
		_press_confirm()
	# A Mysterious Mask's worn characters level up off rows of their own.
	await _tick_rows(["mask_levelup_checks"], float(odds["levelup"]),
		"tick a worn character's level-up")
	# A carried weapon's goal is its only charge (docs/loot-passives.md §12). The
	# bot ticked none of these until 9 Dec 2026, so no weapon of the 20 runs
	# before then ever filled, and none was ever swung.
	await _tick_rows(["weapon_checks"], float(odds["weapon"]), "tick a weapon's goal")
	# Statuses' rows (buff goals and demands, bonuses, "or instead", Poison's
	# any-time rows, Freeze's every-game rows) and an event's goal.
	# A group's rows tick through their own box and a body picked on the board
	# (`row_launchers`); each body's hidden box in the lists before it is skipped.
	await _tick_rows(["status_goal_checks", "bonus_checks", "instead_checks",
		"trigger_checks", "every_game_checks", "event_goal_checks", "row_launchers"],
		float(odds["rows"]), "tick a status, bonus or event row")

# Tick the rows of the checklist's lists `names`, each with chance `p`. The lists
# are read again after every tick, because a tick that resolves on the spot (a
# weapon's charge, a status paid) rebuilds the checklist and every box in it: the
# boxes of a list read before it are gone. Each row is rolled for once, known by
# what it is about rather than by its box.
func _tick_rows(names: Array, p: float, what: String) -> void:
	var rolled: Dictionary = {}
	for _guard in range(64):
		var cl = _ui._checklist if _ui != null else null
		if cl == null or not is_instance_valid(cl) or _left() \
				or _ui._phase != _ui.Phase.PLAYING or GameLoop2.run_over:
			return
		var next: CheckBox = null
		for n in names:
			var rows = cl.get(n)
			var entries: Array = []
			if rows is Dictionary:
				for k in rows.keys():
					entries.append({"check": rows[k], "key": str(k)})
			else:
				entries = rows
			for entry in entries:
				var cb = entry.get("check")
				if not _tickable(cb):
					continue
				var id: String = "%s|%s|%s|%s|%s" % [n, entry.get("key", ""),
					entry.get("instance", ""), entry.get("status", ""), entry.get("index", "")]
				if rolled.has(id):
					continue
				rolled[id] = true
				if _rng.randf() < p:
					next = cb
					break
			if next != null:
				break
		if next == null:
			return
		report.act(what)
		await _tick(next)

# What a player could tick: on screen, open, not ticked. A grouped body's own box
# is hidden (ReportChecklist._group_boxes), so it is never one of these.
static func _tickable(cb) -> bool:
	return cb is CheckBox and is_instance_valid(cb) and not (cb as CheckBox).disabled \
		and not (cb as CheckBox).button_pressed and (cb as CheckBox).is_visible_in_tree()

# A tick can rebuild the list, so a frame passes before the next one: the rows it
# freed are gone by then, not ticked on their way out. A GROUP's row asks which
# body on the board (ReportChecklist._arm_launcher), and the bot clicks one.
func _tick(cb: CheckBox) -> void:
	cb.button_pressed = true
	var pick = _ui.owned_pick() if _ui != null else null
	if pick != null and not pick.candidates.is_empty():
		report.act("pick which of %d on the board to %s" % [pick.candidates.size(), pick.verb])
		pick.choose(pick.candidates[_rng.randi_range(0, pick.candidates.size() - 1)])
	elif _rng.randf() < SAY_NO_CHANCE:
		await _think_again(cb)
	_press_confirm()
	await _frames(1)

# SAY NO, THEN TICK IT AGAIN, as a player who clicked the wrong row does. The bot
# only ever said Yes, and a confirm that came back empty the second time shipped for
# ten days (29 Dec 2026). The question has to ask the same thing both times, and a
# No has to put the box back.
const SAY_NO_CHANCE := 0.15

func _think_again(cb: CheckBox) -> void:
	var asked: String = _confirm_text()
	var panel = _ui.find_child("Confirm", true, false) if not _left() else null
	if panel == null:
		return
	report.act("say no, and tick it again")
	(panel as ConfirmPanel).dismiss()
	await _frames(2)
	if _left() or not is_instance_valid(cb):
		return
	if cb.button_pressed:
		report.record("invariant", "a No left the box ticked", asked)
		return
	cb.button_pressed = true
	if _confirm_text() != asked:
		report.record("invariant", "a confirm asks something else the second time", "", "",
			"first: %s\nthen: %s" % [asked, _confirm_text()])

# Every word on the open confirm, or "" when none is up.
func _confirm_text() -> String:
	var panel = _ui.find_child("Confirm", true, false) if not _left() else null
	if panel == null:
		return ""
	var words: PackedStringArray = []
	for l in panel.find_children("*", "Label", true, false):
		words.append((l as Label).text)
	return " | ".join(words)

# Spend things: bombs, pushes, loot and active items, by the run's style.
func _use_things(row: Dictionary) -> void:
	if _style == STYLE_EVERYTHING:
		await _use_everything(row)
	else:
		await _use_sensibly(row)

# EVERYTHING: every bomb and push on a body, every piece of loot used, every active
# item fired, up to the caps.
func _use_everything(row: Dictionary) -> void:
	for _i in range(EVERYTHING_BOMBS):
		if _left() or GameState.bombs <= 0 or GameLoop2.stack.is_empty():
			break
		await _bomb(_random_body(), row)
	for _i in range(EVERYTHING_BOMBS):
		if _left() or GameState.push <= 0 or GameLoop2.stack.is_empty():
			break
		await _push(_random_body(), row)
	# Each piece once: the pack shifts as pieces are used, so each is found again.
	var pieces: Array = GameState.loot_items.filter(func(p) -> bool: return _usable(p))
	for p in pieces.slice(0, EVERYTHING_LOOT):
		if _left():
			return
		var idx: int = GameState.loot_index_of(p)
		if idx >= 0:
			await _use_loot_at(idx, row)
	var fired: int = 0
	for item in GameState.inventory.duplicate():
		if _left() or fired >= EVERYTHING_ITEMS:
			return
		if item is ItemData and GameState.can_fire_item(item):
			fired += 1
			await _fire(item, row)

# SENSIBLE: heal when Health is low; a bomb only on a boss; a push, a piece of
# loot or an active item now and then.
func _use_sensibly(row: Dictionary) -> void:
	if _health_low():
		await _heal(row)
	if _left():
		return
	var bosses: Array = GameLoop2.stack.filter(func(e) -> bool:
		return e.get("enemy") != null and bool(e["enemy"].get("boss")))
	if GameState.bombs > 0 and not bosses.is_empty():
		await _bomb(bosses[_rng.randi_range(0, bosses.size() - 1)], row)
	if _left():
		return
	if GameState.push > 0 and not GameLoop2.stack.is_empty() and _rng.randf() < 0.15:
		await _push(_random_body(), row)
	if _left():
		return
	var usable: Array = []
	for i in range(GameState.loot_items.size()):
		var p = GameState.loot_items[i]
		if _usable(p) and not _heals(Achievements.loot_def(p)):
			usable.append(i)
	if not usable.is_empty() and _rng.randf() < 0.25:
		await _use_loot_at(usable[_rng.randi_range(0, usable.size() - 1)], row)
	if _left():
		return
	for item in GameState.inventory.duplicate():
		if item is ItemData and GameState.can_fire_item(item) and not _heals(item) \
				and _rng.randf() < 0.3:
			await _fire(item, row)
			break

# The first thing that gives Health back: a piece of loot, else an active item.
func _heal(row: Dictionary) -> void:
	for i in range(GameState.loot_items.size()):
		var p = GameState.loot_items[i]
		if _usable(p) and _heals(Achievements.loot_def(p)):
			await _use_loot_at(i, row)
			return
	for item in GameState.inventory.duplicate():
		if item is ItemData and GameState.can_fire_item(item) and _heals(item):
			await _fire(item, row)
			return

# A piece that is used rather than only carried: not a passive, a bag or a curse —
# and a weapon only once it is full or can evolve. An empty one's screen offers a
# disabled Swing and Cancel and nothing else, so opening it spent one of
# EVERYTHING's eight uses a game on a Cancel (9 Dec 2026).
static func _usable(entry) -> bool:
	if not (entry is Dictionary) or LootPassives.is_passive(entry) \
			or GameState.is_bag_entry(entry) or GameState.is_curse(entry):
		return false
	return not LootSystem.is_weapon(entry) or WeaponSystem.is_ready(entry) \
		or not WeaponSystem.evolutions_ready(entry).is_empty()

func _random_body() -> Dictionary:
	return GameLoop2.stack[_rng.randi_range(0, GameLoop2.stack.size() - 1)]

func _bomb(e: Dictionary, row: Dictionary) -> void:
	if _run_ended():
		return
	await _act("bomb %s" % _body_name(e))
	_ui.bomb_follower(int(e.get("instance", 0)))
	row["bombs_used"] = int(row["bombs_used"]) + 1
	await _settle(row)

func _push(e: Dictionary, row: Dictionary) -> void:
	if _run_ended():
		return
	await _act("push %s" % _body_name(e))
	_ui.push_follower(int(e.get("instance", 0)))
	await _settle(row)

func _use_loot_at(idx: int, row: Dictionary) -> void:
	if _run_ended():
		return
	var entry = GameState.loot_items[idx]
	await _act("use loot %s/%s" % [entry.get("type", "?"), entry.get("id", "?")])
	var modal = _ui.use_loot(idx)
	await _frames(1)
	if modal != null and is_instance_valid(modal):
		row["loot_used"] = int(row["loot_used"]) + 1
		await _drive_generic(modal, 6)
	await _settle(row)

func _fire(item: ItemData, row: Dictionary) -> void:
	if _run_ended():
		return
	await _act("use item %s" % item.id)
	_ui.use_item(item)
	row["items_used"] = int(row["items_used"]) + 1
	await _settle(row)

# EAT WHEN HUNGRY, as a player would (Retro Bat's Hunger): loot food first, and a
# food RELIC only once the stomach is empty, since eating one throws its effect
# away. Off for players without Hunger.
func _eat_if_hungry() -> void:
	if not HungerSystem.active():
		return
	var guard: int = 0
	while GameState.hunger <= 1 and HungerSystem.can_eat() and guard < 4:
		guard += 1
		var food: Array = HungerSystem.edible()
		var loot: Array = food.filter(func(t): return t is Dictionary)
		var pick = null
		if not loot.is_empty():
			pick = loot[0]
		elif GameState.hunger == 0 and not food.is_empty():
			pick = food[0]
		if pick == null:
			return
		report.act("eat")
		if not HungerSystem.eat(pick):
			return

static func _body_name(e: Dictionary) -> String:
	var enemy = e.get("enemy")
	return String(enemy.id) if enemy != null else "a body"

# --- whatever the page put up -----------------------------------------------------

func _open_screens() -> Array:
	var out: Array = []
	if _left():
		return out
	for n in ["_post_screen", "_event_modal", "_shop_modal", "_run_over_screen",
			"_choice_modal", "_camp_screen", "_throw_modal", "_smelt_modal", "_drop_modal"]:
		var v = _ui.get(n)
		if v != null and is_instance_valid(v):
			out.append(n.trim_prefix("_"))
	if _ui.owned_pick() != null:
		out.append("owned_pick")
	if _ui._resolving:
		out.append("resolving")
	return out

func _press_confirm() -> bool:
	if _left():
		return false
	var panel = _ui.find_child("Confirm", true, false)
	if panel == null:
		return false
	var ok = panel.find_child("OkBtn", true, false)
	if ok != null and ok is Button and not ok.disabled:
		ok.pressed.emit()
		return true
	return false

# Answer whatever the page has put up until it is quiet again.
func _settle(row: Dictionary) -> void:
	_pressed.clear()
	var step: int = -1
	var curses: int = 0
	while step + 1 < MAX_SETTLE:
		step += 1
		await _frames(1)
		if _left():
			return
		await _look()
		if _left():
			return
		if _ui._resolving:
			# Watched, the resolve plays for a beat before it is skipped.
			await _beat()
			if not _left() and _ui._resolving:
				_ui._end_resolve()
			continue
		if _press_confirm():
			report.act("confirm")
			continue
		var pick = _ui.owned_pick()
		if pick != null:
			var cands: Array = pick.candidates
			if cands.is_empty():
				await _act("cancel an empty pick")
				pick.cancel()
			else:
				# The verb names WHICH pick it was ("destroy", "copy its effect", "eat"):
				# BI's 20 s freeze (10 Dec 2026) was filed as a pick of 42 and nothing
				# more, after a long chain of uses that could each have opened one.
				await _act("pick in the pack to %s (%d candidates, %d asked)" % [
					pick.verb, cands.size(), pick.need])
				pick.choose(cands[_rng.randi_range(0, cands.size() - 1)])
				if not pick.is_finished() and _rng.randf() < 0.5:
					pick.finish()
			continue
		if _ui._run_over_screen != null and is_instance_valid(_ui._run_over_screen):
			return
		# A window over the haul, a drop or an event ("over") falls through to the
		# layer branch at the bottom, which presses on the topmost layer and files
		# one that never closes.
		var top: Dictionary = _on_top()
		if top.get("kind", "") == "haul":
			await _answer_haul()
			continue
		if top.get("kind", "") == "drop":
			var drop = top["node"]
			var a_curse: bool = drop.has_method("is_curse") and drop.is_curse()
			await _answer_drop(drop)
			if a_curse and curses < MAX_SETTLE_CURSES:
				curses += 1
				step -= 1
			continue
		if top.get("kind", "") == "event":
			await _answer_event(row)
			continue
		if _ui._camp_screen != null and is_instance_valid(_ui._camp_screen):
			await _press_random_button(_ui._camp_screen, true)
			continue
		# Anything armed on the board (a thrown bottle, a zapped wand, an aimed item):
		# click one of the squares it lights.
		if _ui._board != null and is_instance_valid(_ui._board) and _ui._board.aim_use() != &"":
			var aimed: StringName = _ui._board.aim_use()
			var cells: Array = _ui._board.target_cells()
			# An item aimed at a BODY lights no square: a body is clicked, as a
			# player clicks one (BattlefieldView.click_enemy).
			if aimed == &"item" and cells.is_empty() and not GameLoop2.stack.is_empty():
				var e: Dictionary = GameLoop2.stack[_rng.randi_range(0, GameLoop2.stack.size() - 1)]
				await _act("aim the item at %s" % _body_name(e))
				_ui._board.click_enemy(int(e.get("instance", 0)), e, int(e.get("col", 0)))
				continue
			if cells.is_empty():
				report.record("stuck", "an armed piece had no square to land on", "", "",
					String(aimed))
				_ui._board.disarm()
			else:
				await _act("aim %s" % aimed)
				_ui._board._click_cell(cells[_rng.randi_range(0, cells.size() - 1)])
			continue
		if _ui._smelt_modal != null and is_instance_valid(_ui._smelt_modal):
			await _press_random_button(_ui._smelt_modal, true)
			continue
		# Anything else on a layer over the page: press something on it.
		var layer = _top_layer()
		if layer != null:
			if step > MAX_SETTLE - 10:
				var scripts: Array = []
				_scripts_in(layer, scripts)
				report.record("stuck", "a screen would not close", "", "",
					"%s (buttons: %s) scripts %s" % [layer.name, _buttons_text(layer), scripts])
				layer.queue_free()
			else:
				# Forward first, to see what a screen does; then the way out. With
				# only forward and random, the bot spent a whole settle inside a tier
				# list opened off a rating, pressing its rows, and filed the game card
				# under it as a screen that would not close (9 Dec 2026).
				await _press_random_button(layer, step < MAX_SETTLE - 30,
					step >= MAX_SETTLE - 30)
			continue
		return
	report.record("stuck", "the page never went quiet", "", "",
		"open after %d steps and %d curses placed: %s" % [MAX_SETTLE, curses, _open_screens()])

# WHAT IS DRAWN ON TOP IS ANSWERED FIRST, as a player's click has to be: the
# topmost of the screens _settle answers through their own code (the haul, a drop,
# an event), or, when a layer is drawn over all of them, that layer — a piece's use
# window opened off the haul's pack, an info card off one of its tiles — whose
# backdrop takes every click meant for the screen under it. Answered in a fixed
# order (haul, drop, event), the bot walked VG's haul, its event and the next
# offering with a Bulwark's use window still open over all three, and an item's
# info card over the next three (10 Dec 2026): the haul's code works under a
# window a player would have had to close first. A curse being placed over the
# haul (CURSE, 132, over POST_COMBAT, 128) is answered before the haul now too.
# Empty when none of the three is open.
func _on_top() -> Dictionary:
	var best: Dictionary = {}
	var best_layer: int = -1
	# `_drop_screen()`: the queue's drop screen or one the page opened itself (the
	# chests' screen, the Camp's draft), which the bot used to press at random.
	var open: Array = [["haul", _ui._post_screen], ["drop", _ui._drop_screen()],
		["event", _ui._event_modal]]
	for pair in open:
		var node = pair[1]
		if node == null or not is_instance_valid(node):
			continue
		var at: int = _layer_of(node)
		if at > best_layer:
			best_layer = at
			best = {"kind": pair[0], "node": node}
	if best.is_empty():
		return best
	var over: CanvasLayer = _top_layer()
	if over != null and over.layer > best_layer:
		return {"kind": "over", "node": over}
	return best

func _layer_of(node: Node) -> int:
	if node is CanvasLayer:
		return (node as CanvasLayer).layer
	if node is CanvasItem:
		var layer: CanvasLayer = (node as CanvasItem).get_canvas_layer_node()
		if layer != null:
			return layer.layer
	return 0

func _answer_haul() -> void:
	_doing = "haul"
	var screen = _ui._post_screen
	# PAST THE SUMMARY FIRST, as a player goes: the haul is answered through the
	# screen's own API, which works under the summary page as well, so the bot used
	# to take, leave and walk off without the haul ever being on screen to look at.
	if is_instance_valid(screen) and screen.has_method("summary") and screen.summary() != null:
		await _act("continue past the summary")
		screen.summary().proceed()
		await _frames(2)
		await _look()
	var guard: int = 0
	while guard < 8 and is_instance_valid(screen) and not _left():
		guard += 1
		var chest = screen.chest()
		if chest == null:
			break
		await _frames(1)
		if chest.has_method("finish_opening"):
			chest.finish_opening()
		var offer: Array = chest.offer()
		if not offer.is_empty() and _takes(0.9):
			await _act("take from a chest (%d offered)" % offer.size())
			chest.select(offer[_rng.randi_range(0, offer.size() - 1)])
			chest.take()
		else:
			await _act("leave a chest")
			chest.leave()
		await _frames(1)
		await _settle_inner()
	var payout = screen.payout() if is_instance_valid(screen) else null
	if payout != null and is_instance_valid(payout) and payout.remaining() > 0 \
			and _takes(0.85):
		await _act("take the payout")
		payout.take()
		await _frames(1)
	if is_instance_valid(screen) and not _left():
		await _act("leave the haul")
		screen.press_exit()
		await _frames(1)
		if is_instance_valid(screen) and not _left() and _ui._post_screen == screen:
			screen.press_exit()
	await _frames(1)

# Whether to take what a chest, a payout or a drop holds: always, playing
# EVERYTHING; otherwise most of the time.
func _takes(p: float) -> bool:
	return _style == STYLE_EVERYTHING or _rng.randf() < p

# Answer the little things a haul can raise (a confirm, a pick) without recursing
# into another haul.
func _settle_inner() -> void:
	for _i in range(6):
		await _frames(1)
		if _left():
			return
		if _press_confirm():
			continue
		var pick = _ui.owned_pick()
		if pick != null:
			if pick.candidates.is_empty():
				pick.cancel()
			else:
				pick.choose(pick.candidates[0])
			continue
		return

func _answer_drop(drop) -> void:
	_doing = "drop"
	# A CURSE must go into the pack (no Skip). With no room, bin a piece that may
	# leave, as a player has to, and try again.
	if drop.has_method("is_curse") and drop.is_curse():
		await _act("place a curse")
		drop.take()
		var guard: int = 0
		while is_instance_valid(drop) and drop.remaining() > 0 and not drop.no_way_in() and guard < 12:
			guard += 1
			var can: Array = []
			for i in range(GameState.loot_items.size()):
				if GameState.can_leave_pack(GameState.loot_items[i]):
					can.append(i)
			if can.is_empty():
				break
			await _act("bin a piece to make room for the curse")
			drop._discard_carried(can[_rng.randi_range(0, can.size() - 1)])
			_press_confirm()
			if is_instance_valid(drop):
				drop.take()
		# With no cell it fits and nothing that may leave, the modal closes with the
		# curse unplaced (LootDropModal.no_way_in): the rule, not a stuck screen. It
		# was filed as one 82 times in a session (9 Dec 2026).
		if is_instance_valid(drop) and drop.remaining() > 0:
			if not drop.no_way_in():
				report.record("stuck", "a curse could not be placed", "", "",
					"pack %d" % GameState.loot_items.size())
			drop.leave()
		return
	if drop.has_method("offer") and drop.has_method("select"):
		var offer: Array = drop.offer()
		if not offer.is_empty() and _takes(0.9):
			await _act("take a drop (%d offered)" % offer.size())
			drop.select(offer[_rng.randi_range(0, offer.size() - 1)])
			drop.take()
			return
		await _act("leave a drop")
		drop.leave()
		return
	if drop.has_method("take") and _takes(0.85):
		await _act("take a drop")
		drop.take()
	if is_instance_valid(drop) and drop.has_method("leave"):
		drop.leave()

func _answer_event(row: Dictionary) -> void:
	var modal = _ui._event_modal
	var ev: EventData2 = modal._event
	_doing = "event %s" % (String(ev.id) if ev != null else "?")
	row["events_seen"] = int(row["events_seen"]) + 1
	if modal.is_picking():
		await _frames(1)
		return
	if ev == null or ev.choices.is_empty():
		await _act("dismiss an event")
		modal.dismiss()
		return
	var open: Array = []
	for i in range(ev.choices.size()):
		if EventSystem.choice_available(ev.choices[i], modal._picks):
			open.append(i)
	var before: int = modal.get_instance_id()
	if open.is_empty():
		await _press_random_button(modal, false)
		if is_instance_valid(modal) and not _left() and _ui._event_modal == modal:
			modal.dismiss()
		return
	var choice: int = open[_rng.randi_range(0, open.size() - 1)]
	await _act("event %s: choice %d" % [ev.id, choice + 1])
	modal.take(choice)
	await _frames(1)
	# An event that stays up after a choice is showing its result: leave it.
	if is_instance_valid(modal) and not _left() and _ui._event_modal == modal \
			and not modal.is_picking() and modal.get_instance_id() == before:
		await _press_random_button(modal, false)
		if is_instance_valid(modal) and not _left() and _ui._event_modal == modal \
				and not modal.is_picking():
			modal.dismiss()

# The layers the page stands up for itself (the header, the route strip): never
# pressed, never counted as a screen in the way.
func _mark_baseline() -> void:
	_baseline.clear()
	for c in _ui.get_children() + get_tree().root.get_children():
		if c is CanvasLayer:
			_baseline[c.get_instance_id()] = true

func _top_layer() -> CanvasLayer:
	var best: CanvasLayer = null
	for c in _ui.get_children() + get_tree().root.get_children():
		if _baseline.has(c.get_instance_id()):
			continue
		# The shop the bot is standing in is not a screen to clear.
		if _shopping and _ui._shop_modal != null and is_instance_valid(_ui._shop_modal) \
				and (c == _ui._shop_modal or c.is_ancestor_of(_ui._shop_modal)):
			continue
		if c is CanvasLayer and c.visible and c.layer >= 100 and _has_button(c):
			if best == null or c.layer > best.layer:
				best = c
	return best

# Buttons that write into the PROJECT when the game runs from it (`res://tools/`):
# the Radio's song list and Settings' tag export, each a file an owner's upload
# means something by (`tools/tag_edits.json` is applied to the sheet as the
# owner's own tagging). A bot that pressed one left a `tools/radio_import.json`
# in the checkout (10 Dec 2026). Never pressed, by name, whatever screen holds them.
const NEVER_PRESS := [&"ExportSongsBtn", &"ExportTagsBtn"]

func _pressable(node: Node) -> bool:
	return node is BaseButton and node.is_visible_in_tree() and not node.disabled \
		and not NEVER_PRESS.has(node.name)

func _has_button(node: Node) -> bool:
	if _pressable(node):
		return true
	for c in node.get_children():
		if _has_button(c):
			return true
	return false

func _buttons(node: Node, out: Array) -> void:
	if _pressable(node):
		out.append(node)
	for c in node.get_children():
		_buttons(c, out)

func _buttons_text(node: Node) -> String:
	var out: Array = []
	_buttons(node, out)
	return ", ".join(out.map(func(b): return (b.text if "text" in b else b.name).strip_edges()))

func _scripts_in(node: Node, out: Array) -> void:
	var sc = node.get_script()
	if sc != null and out.size() < 8:
		var path: String = String(sc.resource_path).get_file()
		if path != "" and not out.has(path):
			out.append(path)
	for c in node.get_children():
		_scripts_in(c, out)

# The part of `node` a person could click: the topmost visible `top_level` Control
# that swallows clicks and holds a button — a modal opened OVER a screen on the
# same layer, as the ★ Rate modal opens over the game card — or `node` itself
# when nothing covers it. Without it the bot pressed buttons under the modal's
# backdrop: it pressed ★ Rate twice through the first rating modal (5 Dec 2026),
# stacked a second one on it, and filed "a screen would not close" against a game
# that cannot get into that state, since nobody can click through the dim.
func _clickable_root(node: Node) -> Node:
	var found: Array = [node]
	_covers(node, found)
	return found[found.size() - 1]

# Depth first, in tree order, which is draw order within one layer: the last
# cover found is the one on top.
func _covers(node: Node, found: Array) -> void:
	for c in node.get_children():
		if c is Control and (c as Control).top_level and (c as Control).is_visible_in_tree() \
				and (c as Control).mouse_filter == Control.MOUSE_FILTER_STOP and _has_button(c):
			found.append(c)
		_covers(c, found)

# The buttons pressed since the page last went quiet (instance ids), cleared by
# each `_settle` and `_drive_generic`.
var _pressed: Dictionary = {}

func _press_random_button(node: Node, prefer_forward: bool, prefer_back: bool = false) -> void:
	var all: Array = []
	_buttons(_clickable_root(node), all)
	all = all.filter(func(b):
		var t: String = (b.text if "text" in b else "").to_lower()
		for w in NEVER_WORDS:
			if t.contains(w):
				return false
		return true)
	if all.is_empty():
		return
	# A button nothing answers is pressed only when it is all there is (which is
	# how a screen with no way out still gets filed as one that would not close).
	# Every ModalScaffold modal puts a blank full-screen Button behind its panel to
	# catch clicks, wired to nothing when the modal has no dismiss: it counted as a
	# forward button, so on an empty weapon's screen (Cancel and a disabled Swing)
	# the bot pressed it 47 times before trying Cancel (9 Dec 2026).
	var live: Array = all.filter(func(b): return not _does_nothing(b))
	if not live.is_empty():
		all = live
	var forward: Array = all.filter(func(b):
		var t: String = (b.text if "text" in b else String(b.name)).to_lower().strip_edges()
		for w in BACK_WORDS:
			if t == w or t.begins_with(w + " "):
				return false
		return true)
	var back: Array = all.filter(func(b): return not forward.has(b))
	var pool: Array = all
	if prefer_forward and not forward.is_empty():
		pool = forward
	elif prefer_back and not back.is_empty():
		pool = back
	# A BUTTON NOT YET TRIED goes before one already pressed, until each has had its
	# turn. The rating modal's ten scores and its Confirm are eleven forward
	# buttons: drawing at random, the bot pressed scores 40 times, missed Confirm
	# every time and filed a screen that would not close, and before that it
	# left by "Maybe later" twice and reopened the same modal with "Edit score and
	# notes" (9 Dec 2026). A screen that wants one button pressed again (a reroll)
	# still gets it, once nothing on it is new.
	var fresh: Array = pool.filter(func(x): return not _pressed.has(x.get_instance_id()))
	if not fresh.is_empty():
		pool = fresh
	var b: BaseButton = pool[_rng.randi_range(0, pool.size() - 1)]
	_pressed[b.get_instance_id()] = true
	var said: String = ((b.text if "text" in b else "") as String).strip_edges()
	await _act("press \"%s\" [%s] on %s" % [said.left(40), b.name, node.name])
	if not is_instance_valid(b):
		return
	# A TOGGLE answers `toggled`, which `pressed.emit()` never fires: the "choose N"
	# grids (Destroy, Identify) are toggle cells whose confirm stays off until the
	# count is met, and the bot once pressed one 40 times without selecting anything.
	# A click on one sends `pressed` as well, after `toggled`, and some toggles
	# answer only that: the rating modal's 1-10 are toggles wired to `pressed`, so
	# the bot never picked a score, Confirm stayed off, and after 50 numbers it
	# filed "a screen would not close" (9 Dec 2026).
	if b is CheckBox or b is CheckButton or b.toggle_mode:
		b.button_pressed = not b.button_pressed
		if is_instance_valid(b):
			b.pressed.emit()
	else:
		b.pressed.emit()
	await _frames(1)

# Pressing it would do nothing: a plain button (no script of its own, not a toggle)
# with nothing connected to it.
static func _does_nothing(b: BaseButton) -> bool:
	if b.get_script() != null or b is CheckBox or b is CheckButton or b.toggle_mode:
		return false
	for sig in [b.pressed, b.button_down, b.button_up, b.gui_input]:
		if not (sig as Signal).get_connections().is_empty():
			return false
	return true

func _drive_generic(node: Node, steps: int) -> void:
	_pressed.clear()
	for _i in range(steps):
		if node == null or not is_instance_valid(node) or _run_ended():
			return
		if _press_confirm():
			await _frames(1)
			continue
		# Stand back only while a throw is really armed: a use screen left waiting
		# on one with nothing armed is filed by _check_invariants, not waited on.
		if _ui._throw_modal != null and is_instance_valid(_ui._throw_modal) \
				and _ui._board != null and _ui._board.is_aiming():
			return
		if _ui.owned_pick() != null:
			return
		var layer = node if node is CanvasLayer else _top_layer()
		if layer == null:
			return
		await _press_random_button(layer, true)

# --- pacing, the trail, the strip ---------------------------------------------------

func _frames(n: int = 1) -> void:
	for _i in range(n):
		await get_tree().process_frame

# A step worth writing down: on the trail every finding carries, in actions.log,
# on the strip — and, watched, a beat before it happens.
func _act(text: String) -> void:
	_doing = text
	report.act(text)
	_paint_strip()
	await _beat()

# --- how the screen looks --------------------------------------------------------

var _seen_screens: Dictionary = {}
var _look_sig: String = ""
var _look_frame: int = -100000

func _look() -> void:
	if report == null or _ui == null or not is_instance_valid(_ui) \
			or DisplayServer.get_name() == "headless":
		return
	var sig: String = _screen_sig()
	var frame: int = Engine.get_process_frames()
	if sig == _look_sig and frame - _look_frame < LOOK_EVERY:
		return
	if not _seen_screens.has(sig):
		_seen_screens[sig] = true
		await _frames(LOOK_SETTLE)
		if _left() or _screen_sig() != sig:
			return
		report.save_screen(get_viewport().get_texture().get_image(), sig)
	_look_sig = sig
	_look_frame = Engine.get_process_frames()
	var skip: Array = [_strip] if _strip != null else []
	var problems: Array = LayoutCheck.scan(get_tree().root, get_viewport().get_visible_rect(), skip)
	# ONLY WHAT IS STILL THERE HALF A SECOND LATER. A card sliding away is off the
	# window on its way out, and a panel rebuilt this frame has its labels one
	# pixel wide until its containers sort (both filed by session VC, 10 Dec 2026).
	# Neither is something a player sees as broken, so a problem has to survive
	# LOOK_RECHECK frames on the same screen to count.
	if not problems.is_empty():
		await _frames(LOOK_RECHECK)
		if _left() or _screen_sig() != sig:
			return
		var again: Dictionary = {}
		for p in LayoutCheck.scan(get_tree().root, get_viewport().get_visible_rect(), skip):
			again["%s|%s" % [p["title"], p["where"]]] = true
		problems = problems.filter(func(p): return again.has("%s|%s" % [p["title"], p["where"]]))
	for p in problems:
		report.record("visual", String(p["title"]), String(p["where"]), "",
			"%s — on %s" % [p["detail"], sig])
	# The picture of the screen as it was measured, not as the next step left it.
	if not report.shots_wanted.is_empty():
		report.save_shot(get_viewport().get_texture().get_image())

# What kind of screen is up: the phase, the pack window, and every layer over the
# page by its script. Two pickers of different loot are one kind; a picker and the
# pack window over it are another.
func _screen_sig() -> String:
	var parts: PackedStringArray = []
	for c in _ui.get_children() + get_tree().root.get_children():
		if c is CanvasLayer and c.visible and c.layer >= 1 and not _baseline.has(c.get_instance_id()):
			var named: String = LayoutCheck._script_name(c, "")
			if named == "":
				for k in c.get_children():
					named = LayoutCheck._script_name(k, "")
					if named != "":
						break
			if named != "" and not parts.has(named):
				parts.append(named)
	parts.sort()
	# The haul's first page (ReportSummary) is laid over it on the same layer, so
	# without this the haul read as one screen before and after Continue, and was
	# not looked at again for LOOK_EVERY frames once its summary had gone.
	var post = _ui.get("_post_screen")
	if post != null and is_instance_valid(post) and post.has_method("summary") \
			and post.summary() != null:
		parts.append("summary")
	var phase: String = ["choose", "play", "over", "start"][clampi(int(_ui._phase), 0, 3)]
	var pack: String = " + pack" if _ui._loot_window != null and _ui._loot_window.open else ""
	return "%s%s%s" % [phase, pack, (" + " + " + ".join(parts)) if not parts.is_empty() else ""]

func _beat() -> void:
	if watch:
		await get_tree().create_timer(WATCH_DELAY, true).timeout

func _sync_ctx(game_id: String) -> void:
	report.ctx["run"] = _run_i
	report.ctx["seed"] = _run_seed
	report.ctx["game"] = _game_i
	report.ctx["game_id"] = game_id

func _process(_delta: float) -> void:
	if not running or report == null:
		return
	var now: int = Time.get_ticks_msec()
	_alive_msec = now
	if not _changing and _last_tick > 0 and now - _last_tick > SLOW_FRAME_MS:
		var parts: PackedStringArray = _doing.split(" ")
		report.record("slow", "a frame took over %d s" % (SLOW_FRAME_MS / 1000),
			" ".join(parts.slice(0, 2)), "", "%d ms, while: %s" % [now - _last_tick, _doing])
	_last_tick = now
	# The screen the first time a finding happened: read here, on the main thread,
	# the frame after it was filed.
	if not report.shots_wanted.is_empty() and DisplayServer.get_name() != "headless":
		report.save_shot(get_viewport().get_texture().get_image())

# THE WATCHDOG. A frame that never ends cannot be seen from the main thread, so a
# thread of its own watches the clock the main thread stamps every frame. It only
# reads that stamp and files through the report (which locks), never touching a
# node.
func _start_watchdog() -> void:
	_alive_msec = Time.get_ticks_msec()
	_watching = true
	_watchdog = Thread.new()
	_watchdog.start(_watch)

func _stop_watchdog() -> void:
	_watching = false
	if _watchdog != null:
		_watchdog.wait_to_finish()
	_watchdog = null

func _watch() -> void:
	var said: bool = false
	while _watching:
		OS.delay_msec(250)
		var stalled: int = Time.get_ticks_msec() - _alive_msec
		if stalled < HANG_MS:
			said = false
			continue
		if not said:
			said = true
			report.record("hang", "the game froze", "", "",
				"no frame for %d s, while: %s" % [stalled / 1000, _doing])
			report.keep_save("last_save.json")
			report.write()
		if _quit and stalled > HANG_KILL_MS:
			report.record("hang", "the game froze", "", "",
				"ended after %d s frozen (--bot quit)" % (stalled / 1000))
			report.write()
			OS.kill(OS.get_process_id())
			return

# A line along the bottom of the screen while it plays, with its own Stop. Under
# this node, not the page or the root, so the bot never presses it itself.
func _build_strip() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_strip = CanvasLayer.new()
	_strip.layer = 190
	add_child(_strip)
	var panel := PanelContainer.new()
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 8
	panel.offset_top = -46
	panel.offset_bottom = -8
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.BG_DEEP, 0.92), 6, 6, 1, UITheme.ACCENT))
	_strip.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP)
	panel.add_child(row)
	_strip_label = Label.new()
	_strip_label.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_strip_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_strip_label)
	var stop_btn := Button.new()
	stop_btn.text = "Stop"
	stop_btn.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	stop_btn.pressed.connect(func() -> void:
		stop()
		stop_btn.disabled = true
		stop_btn.text = "Stopping…")
	row.add_child(stop_btn)
	_paint_strip()

func _paint_strip() -> void:
	if _strip_label == null or report == null:
		return
	_strip_label.text = "TEST BOT  run %d/%d (seed %d) · game %d · %d found" % [
		_run_i, runs, _run_seed, _game_i, report.serious()]

func _free_strip() -> void:
	if _strip != null and is_instance_valid(_strip):
		_strip.queue_free()
	_strip = null
	_strip_label = null
