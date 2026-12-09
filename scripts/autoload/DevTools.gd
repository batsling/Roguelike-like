extends Node

# THE DEVELOPER PANEL'S DOOR. Press ` (backtick) with Settings.dev_mode on and the
# panel (scripts/dev/DevPanel.gd) opens over whatever scene is running.
#
# A STUB, ON PURPOSE (27 Nov 2026). The panel is a thousand lines, and as an
# autoload it was compiled on every boot — ~170 ms of every launch and every test
# run — for a tool a normal session never opens. This keeps the key and loads the
# panel BY PATH the first time it is wanted, so nothing names it at boot.
#
# The handful of members the tests reach for are forwarded to the panel, which
# is built on the first of them to be asked for.
#
# THE TEST BOT lives behind this door too (scripts/dev/PlayBot.gd, the panel's Bot
# tab): loaded by path the same way, started from the panel or from the command
# line (`godot --path . -- --bot runs=50 seed=1000 quit`), and recovered here at
# boot when a session ended with the game rather than with the bot.

const PANEL_SCRIPT := "res://scripts/dev/DevPanel.gd"
const TOGGLE_KEY := KEY_QUOTELEFT     # the ` / ~ key

# THE TEST BOT (scripts/dev/PlayBot.gd), loaded by path the same way. Its marker
# lives here so boot can look for it without loading the bot: one file_exists.
const BOT_SCRIPT := "res://scripts/dev/PlayBot.gd"
const BOT_REPORT_SCRIPT := "res://scripts/dev/BotReport.gd"
const BOT_MARKER := "user://bot_reports/running.json"

var _panel: Node = null
var _bot: Node = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# A bot session the game did not survive: put the player's profile back and
	# write down where it stopped.
	if FileAccess.file_exists(BOT_MARKER):
		_recover_bot.call_deferred()
	# `godot --path . -- --bot runs=50 seed=1000 quit`: a session from the command
	# line, started once the menu is up.
	# Any of player=, character=, fracture=, style= pins that part (PlayBot.start).
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.has("--bot"):
		_start_bot_from_args.call_deferred(args)

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == TOGGLE_KEY and Settings.dev_mode:
		panel()._toggle()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE and _is_open():
		_close()
		get_viewport().set_input_as_handled()

# The panel, built the first time anything asks for it.
func panel() -> Node:
	if _panel == null or not is_instance_valid(_panel):
		_panel = load(PANEL_SCRIPT).new()
		_panel.name = "DevPanel"
		add_child(_panel)
	return _panel

func is_loaded() -> bool:
	return _panel != null and is_instance_valid(_panel)

# --- the test bot ----------------------------------------------------------------

func bot() -> Node:
	if _bot == null or not is_instance_valid(_bot):
		_bot = load(BOT_SCRIPT).new()
		_bot.name = "PlayBot"
		add_child(_bot)
	return _bot

func bot_running() -> bool:
	return _bot != null and is_instance_valid(_bot) and _bot.running

func start_bot(opts: Dictionary) -> bool:
	return bot().start(opts)

# runs=N seed=S max_games=G watch quit, and the pins: player=<id>
# character=<id> fracture=0-10 style=everything|sensible
func _start_bot_from_args(args: PackedStringArray) -> void:
	var opts: Dictionary = {"runs": 10, "quit": false}
	for a in args:
		if a.begins_with("runs="):
			opts["runs"] = int(a.get_slice("=", 1))
		elif a.begins_with("seed="):
			opts["seed"] = int(a.get_slice("=", 1))
		elif a.begins_with("max_games="):
			opts["max_games"] = int(a.get_slice("=", 1))
		elif a.begins_with("fracture="):
			opts["fracture"] = int(a.get_slice("=", 1))
		elif a.begins_with("collapse="):
			opts["collapse"] = int(a.get_slice("=", 1))
		elif a.begins_with("player=") or a.begins_with("character=") or a.begins_with("style="):
			opts[a.get_slice("=", 0)] = a.get_slice("=", 1)
		elif a == "watch":
			opts["watch"] = true
		elif a == "quit":
			opts["quit"] = true
	# The menu first: the bot leaves from it the way a player does.
	await get_tree().process_frame
	await get_tree().process_frame
	start_bot(opts)

func _recover_bot() -> void:
	var info: Dictionary = load(BOT_REPORT_SCRIPT).recover_crash()
	if info.is_empty():
		return
	var prev: String = String(info.get("prev_profile", ""))
	var bot_id: String = String(info.get("bot_profile", ""))
	if prev != "" and Profiles.has_profile(prev) and Profiles.active_id != prev:
		Profiles.switch_to(prev)
	if bot_id != "" and bot_id != prev and Profiles.has_profile(bot_id) \
			and Profiles.active_id != bot_id:
		Profiles.delete(bot_id)
	Notifications.notify("The test bot's last session did not finish. Its report says where it stopped (dev panel → Bot).",
		UITheme.DANGER)

# --- forwarded to the panel ------------------------------------------------------

func _is_open() -> bool:
	return is_loaded() and _panel._is_open()

func _toggle() -> void:
	panel()._toggle()

func _close() -> void:
	if is_loaded():
		_panel._close()

func _rebuild() -> void:
	panel()._rebuild()

func item_pool() -> Array:
	return panel().item_pool()

var TABS: Array:
	get: return panel().TABS
var GRANT_KINDS: Array:
	get: return panel().GRANT_KINDS
var _body: VBoxContainer:
	get: return panel()._body
var _tab: String:
	get: return panel()._tab
	set(v): panel()._tab = v
var _grant_kind: String:
	get: return panel()._grant_kind
	set(v): panel()._grant_kind = v
var _grant_horse: bool:
	get: return panel()._grant_horse
	set(v): panel()._grant_horse = v
