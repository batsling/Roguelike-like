extends RefCounted

# THE TEST BOT'S NOTEBOOK. scripts/dev/PlayBot.gd plays the game; this writes down
# what went wrong while it did, in one folder a session:
#
#   user://bot_reports/<date>_<time>/
#     report.md      what a person reads: every finding, most serious kind first
#                    and most frequent within it, each with the run and SEED it
#                    first happened on, what the bot was doing, the steps before
#                    it, and the script backtrace; then a table of the runs
#     findings.json  the same, for a script to read
#     actions.log    every step the bot took, written and flushed as it goes, so a
#                    session that takes the game down with it still says what it
#                    was doing last
#     shot_NN.png    the screen the first time a finding happened (not headless)
#     screen_NN.png  the first time each kind of screen came up in the session,
#                    once it had finished opening: the session's pictures to LOOK
#                    at, beside what LayoutCheck measured (not headless)
#     save_NN.json   the run as it was last saved before a serious finding first
#                    happened: the dev panel's Bot tab plays it again from there
#     slow_NN.json   the same for the first few SLOW frames, on a budget of their
#                    own so they never take a serious finding's place
#     last_save.json the same for a session that froze or never finished
#     CRASH.md       only for a session that never finished (recover_crash)
#
# FINDINGS ARE GROUPED BY WHERE THEY HAPPEN, not listed as they come: the same
# null access on the same line is one finding seen 40 times across 6 runs, not 40
# lines to read. The signature is the kind, the file and line, and the message
# with its numbers taken out ("instance 1234" and "instance 1240" are one bug).
#
# ENGINE ERRORS ARE CAUGHT THROUGH A LOGGER (Godot 4.5's Logger class), which sees
# everything that reaches the output — push_error, a script's runtime error, an
# engine ERR_FAIL — with the script backtrace at that moment. An error whose
# innermost script frame is the bot's own script is the BOT misusing the game, and
# is filed as `bot`: listed so it gets fixed, never counted against the game.

const ROOT := "user://bot_reports/"
const TRAIL := 14              # the steps kept with each finding
const KEEP := 30               # sessions kept on disk; the oldest go
const MAX_SHOTS := 12
# A visual finding's picture comes from a budget of its own, so a session with a
# dozen cut-off labels still has pictures left for a crash.
const MAX_VISUAL_SHOTS := 24
const MAX_SCREENS := 40
const MAX_SAVES := 12
# A slow frame keeps a save too, from a budget of its own (10 Dec 2026). Without
# one, a 2 s frame on run 25 of a session was a frame nobody could stand on again:
# the run is over and its autosave gone by the time the report is read.
const MAX_SLOW_SAVES := 6
const MAX_FINDINGS := 400
const BOT_FILES := ["PlayBot.gd", "BotReport.gd"]

# Most serious first; the report is ordered by this. `bot` is a fault in the bot.
const KINDS := ["crash", "hang", "error", "invariant", "stuck", "slow", "visual", "leak",
	"warning", "left", "bot"]
const SERIOUS := ["crash", "hang", "error", "invariant", "stuck"]
const KIND_WORDS := {
	"crash": "the game stopped", "hang": "the game froze", "error": "engine or script error",
	"invariant": "a rule of the run broken", "stuck": "stuck screen",
	"slow": "slow frame", "visual": "looks wrong on screen (LayoutCheck)",
	"leak": "growing node count", "warning": "warning",
	"left": "left the run", "bot": "in the bot itself",
}

class Catcher extends Logger:
	var report = null
	func _log_error(function: String, file: String, line: int, code: String,
			rationale: String, _editor_notify: bool, error_type: int,
			script_backtraces: Array[ScriptBacktrace]) -> void:
		if report != null:
			report.engine_error(function, file, line, code, rationale, error_type,
				script_backtraces)
	func _log_message(_message: String, _error: bool) -> void:
		pass

var dir: String = ""                 # this session's folder, with its slash
var options: Dictionary = {}
var findings: Dictionary = {}        # signature -> finding
var order: Array = []                # signatures, first seen first
var runs: Array = []                 # one row a finished run
var trail: Array = []                # the last TRAIL steps
# Where the bot is: read into every finding as it is filed.
var ctx: Dictionary = {"run": 0, "seed": 0, "game": 0, "game_id": "", "doing": "setup"}
var shots_wanted: Array = []         # signatures still waiting for their picture
var shots_taken: int = 0
var visual_shots_taken: int = 0
var screens: Array = []              # {"file", "screen", "run", "game", "doing"}, first seen first
# The run's autosave, copied beside a serious finding the first time it happens.
var save_path: String = ""
var saves_kept: int = 0
var slow_saves_kept: int = 0
var ended: String = ""               # "", "finished", "stopped"

var _started_msec: int = 0
var _started_unix: float = 0.0
var _mutex := Mutex.new()
var _log: FileAccess = null
var _catcher: Catcher = null
var _inside: bool = false            # a write that errors must not file itself
var _digits := RegEx.create_from_string("\\d+")

# --- the session ---------------------------------------------------------------

func begin(opts: Dictionary) -> String:
	options = opts.duplicate()
	_started_msec = Time.get_ticks_msec()
	_started_unix = Time.get_unix_time_from_system()
	var stamp: String = Time.get_datetime_string_from_system(false, true) \
		.replace(":", "-").replace(" ", "_")
	dir = ROOT + stamp + "/"
	var n: int = 2
	while DirAccess.dir_exists_absolute(dir):
		dir = ROOT + "%s_%d/" % [stamp, n]
		n += 1
	DirAccess.make_dir_recursive_absolute(dir)
	_log = FileAccess.open(dir + "actions.log", FileAccess.WRITE)
	_catcher = Catcher.new()
	_catcher.report = self
	OS.add_logger(_catcher)
	_prune_old()
	write()
	return dir

# The marker that says a session is under way. Left behind, it is the only sign a
# session ended with the game rather than with the bot (recover_crash).
func write_marker(extra: Dictionary) -> void:
	var info: Dictionary = extra.duplicate()
	info["dir"] = dir
	info["started"] = _started_unix
	var f := FileAccess.open(DevTools.BOT_MARKER, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(info))
		f.close()

func finish(how: String) -> void:
	ended = how
	if _catcher != null:
		OS.remove_logger(_catcher)
		_catcher.report = null
		_catcher = null
	write()
	_mutex.lock()
	if _log != null:
		_log.close()
		_log = null
	_mutex.unlock()
	if FileAccess.file_exists(DevTools.BOT_MARKER):
		DirAccess.remove_absolute(DevTools.BOT_MARKER)

func end_run(row: Dictionary) -> void:
	runs.append(row)
	write()

func elapsed_sec() -> int:
	return (Time.get_ticks_msec() - _started_msec) / 1000

# --- what happened ---------------------------------------------------------------

# One step the bot took. Kept as the trail every finding carries, and written to
# actions.log at once — the log is what a crash leaves.
func act(text: String) -> void:
	var line: String = "[run %d · game %d] %s" % [int(ctx.get("run", 0)), int(ctx.get("game", 0)), text]
	_mutex.lock()
	trail.append(line)
	if trail.size() > TRAIL:
		trail.pop_front()
	_mutex.unlock()
	_write_line(line)

# Anything that reached the output while the session ran. Can be called from any
# thread, and from inside the engine's own error path: no nodes, no awaits.
func engine_error(function: String, file: String, line: int, code: String,
		rationale: String, error_type: int, traces: Array) -> void:
	if _inside:
		return
	var text: String = rationale if rationale != "" else code
	var bt: String = ""
	var top_file: String = ""
	for b in traces:
		if b == null or b.get_frame_count() == 0:
			continue
		if top_file == "":
			top_file = b.get_frame_file(0)
		bt += b.format(0, 2)
	var kind: String = "warning" if error_type == Logger.ERROR_TYPE_WARNING else "error"
	if _is_bot_file(file) or _is_bot_file(top_file):
		kind = "bot"
	record(kind, text, "%s:%d %s" % [file.get_file(), line, function], bt)

# File a finding, or count one more of a finding already filed.
func record(kind: String, title: String, where: String = "", bt: String = "",
		detail: String = "") -> void:
	if _inside:
		return
	_inside = true
	_mutex.lock()
	var sig: String = "%s|%s|%s" % [kind, where, _shape(title)]
	var f: Dictionary = findings.get(sig, {})
	var fresh: bool = f.is_empty()
	if fresh and findings.size() < MAX_FINDINGS:
		f = {"kind": kind, "title": title.strip_edges().left(400), "where": where,
			"count": 0, "backtrace": bt.left(4000), "detail": detail.left(1200),
			"first": _context(), "runs": [], "shot": "", "save": ""}
		findings[sig] = f
		order.append(sig)
		if kind != "bot" and kind != "warning" and kind != "left":
			shots_wanted.append(sig)
		if kind in SERIOUS and saves_kept < MAX_SAVES:
			var file: String = "save_%02d.json" % (saves_kept + 1)
			if keep_save(file):
				saves_kept += 1
				f["save"] = file
		elif kind == "slow" and slow_saves_kept < MAX_SLOW_SAVES:
			var slow_file: String = "slow_%02d.json" % (slow_saves_kept + 1)
			if keep_save(slow_file):
				slow_saves_kept += 1
				f["save"] = slow_file
	if not f.is_empty():
		f["count"] = int(f["count"]) + 1
		var r: int = int(ctx.get("run", 0))
		if not (f["runs"] as Array).has(r) and (f["runs"] as Array).size() < 60:
			(f["runs"] as Array).append(r)
	_mutex.unlock()
	if fresh:
		_write_line("  !! %s: %s %s" % [kind, title.strip_edges().left(200), where])
	_inside = false

func _context() -> Dictionary:
	return {"run": int(ctx.get("run", 0)), "seed": int(ctx.get("seed", 0)),
		"game": int(ctx.get("game", 0)), "game_id": String(ctx.get("game_id", "")),
		"doing": String(ctx.get("doing", "")), "trail": trail.duplicate(),
		"at_sec": elapsed_sec()}

func _shape(text: String) -> String:
	return _digits.sub(text.strip_edges().left(160), "#", true)

# The run's autosave as it stands, copied into the session's folder.
func keep_save(file: String) -> bool:
	if save_path == "" or dir == "" or not FileAccess.file_exists(save_path):
		return false
	return DirAccess.copy_absolute(save_path, dir + file) == OK

static func _is_bot_file(path: String) -> bool:
	return path.get_file() in BOT_FILES

func _write_line(line: String) -> void:
	_mutex.lock()
	if _log != null:
		_log.store_line(line)
		_log.flush()
	_mutex.unlock()

# A picture for the next finding still waiting for one: called by the bot on the
# main thread, which is the only place the screen can be read.
func save_shot(img: Image) -> void:
	if shots_wanted.is_empty() or img == null:
		return
	_mutex.lock()
	var sig: String = shots_wanted.pop_front()
	shots_wanted.clear()          # one picture a frame covers whatever else is waiting
	var visual: bool = findings.has(sig) and String(findings[sig]["kind"]) == "visual"
	var ok: bool = findings.has(sig) and (visual_shots_taken < MAX_VISUAL_SHOTS if visual
		else shots_taken < MAX_SHOTS)
	var n: int = 0
	if ok and visual:
		visual_shots_taken += 1
		n = visual_shots_taken
	elif ok:
		shots_taken += 1
		n = shots_taken
	_mutex.unlock()
	if not ok:
		return
	var file: String = ("look_%02d.png" if visual else "shot_%02d.png") % n
	if img.save_png(dir + file) == OK:
		_mutex.lock()
		findings[sig]["shot"] = file
		_mutex.unlock()

# A picture of a kind of screen the session had not shown before (PlayBot._look):
# the pictures a person looks through, since a measure only finds what it was
# written to look for. False once the budget is spent.
func save_screen(img: Image, screen: String) -> bool:
	if img == null or dir == "" or screens.size() >= MAX_SCREENS:
		return false
	var file: String = "screen_%02d.png" % (screens.size() + 1)
	if img.save_png(dir + file) != OK:
		return false
	_mutex.lock()
	screens.append({"file": file, "screen": screen, "run": int(ctx.get("run", 0)),
		"game": int(ctx.get("game", 0)), "doing": String(ctx.get("doing", ""))})
	_mutex.unlock()
	return true

# --- reading it back -------------------------------------------------------------

func counts() -> Dictionary:
	var out: Dictionary = {}
	for sig in order:
		var k: String = findings[sig]["kind"]
		out[k] = int(out.get(k, 0)) + 1
	return out

# The findings worth a person's attention: everything but warnings, notes and the
# bot's own faults.
func serious() -> int:
	var n: int = 0
	for sig in order:
		if String(findings[sig]["kind"]) in SERIOUS:
			n += 1
	return n

func headline() -> String:
	var c: Dictionary = counts()
	if order.is_empty():
		return "nothing found"
	var parts: PackedStringArray = []
	for k in KINDS:
		if c.has(k):
			parts.append("%d %s" % [c[k], k])
	return ", ".join(parts)

func summary() -> Dictionary:
	var games: int = 0
	for r in runs:
		games += int(r.get("games", 0))
	return {"dir": dir, "runs": runs.size(), "games": games, "findings": order.size(),
		"serious": serious(), "counts": counts(), "headline": headline(),
		"ended": ended, "seconds": elapsed_sec()}

func sorted_findings() -> Array:
	var out: Array = []
	for sig in order:
		out.append(findings[sig])
	out.sort_custom(func(a, b):
		var ka: int = KINDS.find(a["kind"])
		var kb: int = KINDS.find(b["kind"])
		if ka != kb:
			return ka < kb
		return int(a["count"]) > int(b["count"]))
	return out

# --- writing it out --------------------------------------------------------------

func write() -> void:
	if dir == "":
		return
	# Under the lock throughout: the logger can file a finding from another thread
	# while these are being read.
	_mutex.lock()
	var list: Array = sorted_findings()
	var sum: Dictionary = summary()
	var data: Dictionary = {"session": {"options": options, "started": _started_unix,
		"ended": ended, "summary": sum}, "findings": list, "runs": runs, "screens": screens}
	_store(dir + "findings.json", JSON.stringify(data, " "))
	_store(dir + "report.md", _markdown(list, sum))
	_mutex.unlock()

func _store(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()

func _markdown(list: Array, sum: Dictionary) -> String:
	var md: PackedStringArray = []
	md.append("# Test bot — %s" % Time.get_datetime_string_from_unix_time(int(_started_unix), true))
	md.append("")
	var state: String = {"finished": "finished", "stopped": "stopped by hand"}.get(ended, "still running")
	md.append("%s from seed %d · %s · %s · %d games · %s" % [Plural.count(runs.size(), "run"),
		int(options.get("seed", 0)),
		"watch" if bool(options.get("watch", false)) else "fast",
		_duration(int(sum["seconds"])), int(sum["games"]), state])
	var pins: PackedStringArray = []
	for k in ["player", "character", "style"]:
		if String(options.get(k, "")) != "":
			pins.append("%s %s" % [k, options[k]])
	if int(options.get("fracture", -1)) >= 0:
		pins.append("Fracture %d" % int(options["fracture"]))
	if int(options.get("collapse", 0)) > 0:
		pins.append("each run turned round for home after %d games (the Collapse)" % int(options["collapse"]))
	if not pins.is_empty():
		md.append("")
		md.append("Pinned: %s." % ", ".join(pins))
	md.append("")
	var bot_faults: int = int((sum["counts"] as Dictionary).get("bot", 0))
	if int(sum["serious"]) == 0:
		md.append("**No problems found.**" if list.is_empty() or list.size() == bot_faults \
			else "**No serious problems found** — see the notes below.")
	else:
		md.append("**%s found** (%s)." % [Plural.count(int(sum["serious"]), "problem"),
			sum["headline"]])
	md.append("")
	md.append("To look at a finding again: Dev panel (`) → Bot → *Play a finding again* loads " +
		"the run as it was saved when it happened. A seed replays a session's first run; " +
		"later runs also roll off what the earlier ones left in the profile's stats.")
	md.append("")
	if not list.is_empty():
		md.append("## Findings")
		md.append("")
		var i: int = 0
		for f in list:
			i += 1
			var first: Dictionary = f["first"]
			md.append("### %d. %s ×%d — %s" % [i, f["kind"], int(f["count"]),
				String(f["title"]).replace("\n", " ")])
			md.append("")
			var where: String = ("`%s` · " % f["where"]) if String(f["where"]) != "" else ""
			md.append("%s%s · runs %s · first on run %d (seed **%d**), game %d%s, %d s in, while: %s" % [
				where, KIND_WORDS.get(f["kind"], f["kind"]),
				", ".join((f["runs"] as Array).map(func(r): return str(r))),
				int(first["run"]), int(first["seed"]), int(first["game"]),
				(" (%s)" % first["game_id"]) if String(first["game_id"]) != "" else "",
				int(first["at_sec"]), first["doing"]])
			md.append("")
			if String(f["detail"]) != "":
				md.append(String(f["detail"]))
				md.append("")
			if String(f["shot"]) != "":
				md.append("![the screen when it first happened](%s)" % f["shot"])
				md.append("")
			if String(f.get("save", "")) != "":
				md.append("The run as it was last saved before this: `%s` — dev panel → Bot → " % f["save"] +
					"play it again from there.")
				md.append("")
			if not (first["trail"] as Array).is_empty():
				md.append("The steps before it:")
				md.append("")
				md.append("```")
				for line in first["trail"]:
					md.append(String(line))
				md.append("```")
				md.append("")
			if String(f["backtrace"]) != "":
				md.append("Backtrace:")
				md.append("")
				md.append("```")
				md.append(String(f["backtrace"]).strip_edges())
				md.append("```")
				md.append("")
	if not screens.is_empty():
		md.append("## Screens seen")
		md.append("")
		md.append("Each kind of screen the first time it came up, once it had finished " +
			"opening: to look through, since a measure only finds what it was written to " +
			"look for.")
		md.append("")
		for sc in screens:
			md.append("**%s** — run %d, game %d, while: %s" % [sc["screen"], int(sc["run"]),
				int(sc["game"]), sc["doing"]])
			md.append("")
			md.append("![%s](%s)" % [sc["screen"], sc["file"]])
			md.append("")
	if not runs.is_empty():
		md.append("## Runs")
		md.append("")
		md.append("| run | seed | player | character | F | style | result | games | beaten | tier | kills | camps | nodes | MB | time |")
		md.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
		for r in runs:
			md.append("| %d | %d | %s | %s | %d | %s | %s | %d | %d | %d | %d | %d | %d | %d | %s |" % [
				int(r.get("run", 0)), int(r.get("seed", 0)), r.get("player", ""),
				r.get("character", ""), int(r.get("fracture", 0)), r.get("style", ""),
				r.get("result", ""),
				int(r.get("games", 0)), int(r.get("beaten", 0)), int(r.get("max_tier", 0)), int(r.get("kills", 0)),
				int(r.get("camps", 0)), int(r.get("nodes", 0)), int(r.get("mem_mb", 0)),
				_duration(int(r.get("secs", 0)))])
		md.append("")
	var bands: Array = games_by_win_rate(runs)
	if not bands.is_empty():
		md.append("## Games by Win %")
		md.append("")
		md.append("How often the bot beat a game, by the games sheet's `Win %` (PlayBot._beat_chance " +
			"turns it into a chance by rank). *Chance* is what it meant to do, *beaten* what " +
			"happened, out of the games that ended in a beat or an escape rather than the run ending.")
		md.append("")
		md.append("| Win % | played | beaten | escaped | run ended | beaten of finished | chance |")
		md.append("|---|---|---|---|---|---|---|")
		for b in bands:
			var done: int = int(b["beaten"]) + int(b["escaped"])
			md.append("| %s | %d | %d | %d | %d | %s | %d%% |" % [b["band"], int(b["played"]),
				int(b["beaten"]), int(b["escaped"]), int(b["run over"]),
				("%d%%" % roundi(100.0 * int(b["beaten"]) / done)) if done > 0 else "—",
				roundi(100.0 * float(b["chance"]))])
		md.append("")
	return "\n".join(md)

# THE GAMES THE BOT PLAYED, by Win % band: [{band, played, beaten, escaped,
# "run over", chance (the mean the bot was given)}], the bands in order, a band
# nobody played left out, the total last. From each run's `played` (PlayBot._play_game).
const WIN_BANDS := [["Traditional", -2.0, -1.0], ["no figure", -1.0, 0.0], ["under 5", 0.0, 5.0],
	["5–15", 5.0, 15.0], ["15–30", 15.0, 30.0], ["30–50", 30.0, 50.0], ["50 and up", 50.0, 101.0]]

static func games_by_win_rate(run_rows: Array) -> Array:
	var rows: Array = []
	for b in WIN_BANDS:
		rows.append({"band": b[0], "played": 0, "beaten": 0, "escaped": 0, "run over": 0, "chance": 0.0})
	var total: Dictionary = {"band": "all", "played": 0, "beaten": 0, "escaped": 0, "run over": 0,
		"chance": 0.0}
	for r in run_rows:
		for g in r.get("played", []):
			var rate: float = float(g.get("win_rate", -1.0))
			var i: int = 0 if bool(g.get("traditional", false)) else 1 if rate < 0.0 else -1
			if i < 0:
				for j in range(2, WIN_BANDS.size()):
					if rate >= WIN_BANDS[j][1] and rate < WIN_BANDS[j][2]:
						i = j
						break
			for row in [rows[maxi(i, 0)], total]:
				row["played"] += 1
				row["chance"] += float(g.get("chance", 0.0))
				var end: String = String(g.get("end", "run over"))
				row[end if end in ["beaten", "escaped"] else "run over"] += 1
	var out: Array = []
	for row in rows + [total]:
		if int(row["played"]) > 0:
			row["chance"] = float(row["chance"]) / int(row["played"])
			out.append(row)
	return out

static func _duration(s: int) -> String:
	if s < 60:
		return "%d s" % s
	if s < 3600:
		return "%d min %d s" % [s / 60, s % 60]
	return "%d h %d min" % [s / 3600, (s % 3600) / 60]

# The oldest sessions go once there are more than KEEP.
func _prune_old() -> void:
	var all: Array = sessions()
	for i in range(KEEP, all.size()):
		_rm_rf(String(all[i]))

# Every session folder, newest first.
static func sessions() -> Array:
	var out: Array = []
	var d := DirAccess.open(ROOT)
	if d == null:
		return out
	for name in d.get_directories():
		out.append(ROOT + name + "/")
	out.sort()
	out.reverse()
	return out

# The saves a session kept, newest session's first: [{path, label}].
static func saves_of(session_dir: String) -> Array:
	var out: Array = []
	var text: String = FileAccess.get_file_as_string(session_dir + "findings.json")
	var data = JSON.parse_string(text) if text != "" else null
	if data is Dictionary:
		for f in (data as Dictionary).get("findings", []):
			if String(f.get("save", "")) != "":
				out.append({"path": session_dir + String(f["save"]),
					"label": "%s: %s" % [f.get("kind", ""), String(f.get("title", "")).left(60)]})
	if FileAccess.file_exists(session_dir + "last_save.json"):
		out.append({"path": session_dir + "last_save.json", "label": "where it froze or stopped"})
	return out

# A session's one-line summary, read back from its findings.json.
static func headline_of(session_dir: String) -> String:
	var text: String = FileAccess.get_file_as_string(session_dir + "findings.json")
	var data = JSON.parse_string(text) if text != "" else null
	if not (data is Dictionary):
		return "no report"
	var s: Dictionary = (data as Dictionary).get("session", {})
	var sum: Dictionary = s.get("summary", {})
	var crashed: bool = FileAccess.file_exists(session_dir + "CRASH.md")
	return "%s · %s%s" % [Plural.count(int(sum.get("runs", 0)), "run"), String(sum.get("headline", "?")),
		" · DID NOT FINISH" if crashed else ""]

static func _rm_rf(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm_rf(path + sub + "/")
	DirAccess.remove_absolute(path)

# --- a session that never finished ------------------------------------------------

# Called at boot when the marker is still there: the game went down (or was shut)
# while the bot was playing. Writes CRASH.md into that session's folder — the last
# steps from actions.log and the tail of the engine's own log of that session — and
# returns what the marker held, so the caller can put the player's profile back.
static func recover_crash() -> Dictionary:
	if not FileAccess.file_exists(DevTools.BOT_MARKER):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DevTools.BOT_MARKER))
	DirAccess.remove_absolute(DevTools.BOT_MARKER)
	if not (parsed is Dictionary):
		return {}
	var info: Dictionary = parsed
	var d: String = String(info.get("dir", ""))
	if d == "" or not DirAccess.dir_exists_absolute(d):
		return info
	var kept: String = String(info.get("save_path", ""))
	if kept != "" and FileAccess.file_exists(kept):
		DirAccess.copy_absolute(kept, d + "last_save.json")
	var md: PackedStringArray = []
	md.append("# This session did not finish")
	md.append("")
	md.append("The bot was still playing when the game closed: it crashed, froze and was " +
		"killed, or was shut by hand. `report.md` holds what had been found up to then" +
		(", and `last_save.json` the run as it was last saved (dev panel → Bot plays it again)."
			if FileAccess.file_exists(d + "last_save.json") else "."))
	md.append("")
	md.append("## The bot's last steps")
	md.append("")
	md.append("```")
	md.append_array(_tail(d + "actions.log", 30))
	md.append("```")
	var engine_log: String = _previous_engine_log()
	if engine_log != "":
		md.append("")
		md.append("## The end of the engine's log of that session (`%s`)" % engine_log.get_file())
		md.append("")
		md.append("```")
		md.append_array(_tail(engine_log, 60))
		md.append("```")
	var f := FileAccess.open(d + "CRASH.md", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(md) + "\n")
		f.close()
	# The report says so at the top, where it is read first.
	var report_text: String = FileAccess.get_file_as_string(d + "report.md")
	if report_text != "":
		var lines: PackedStringArray = report_text.split("\n")
		lines.insert(mini(2, lines.size()), "**The game stopped during this session — see CRASH.md.**\n")
		var r := FileAccess.open(d + "report.md", FileAccess.WRITE)
		if r != null:
			r.store_string("\n".join(lines))
			r.close()
	return info

static func _tail(path: String, n: int) -> PackedStringArray:
	var text: String = FileAccess.get_file_as_string(path)
	if text == "":
		return PackedStringArray(["(empty)"])
	var lines: PackedStringArray = text.strip_edges().split("\n")
	return lines.slice(maxi(0, lines.size() - n))

# Godot rotates its log at start-up: the session before this one is the newest
# file in the log folder that is not the live log.
static func _previous_engine_log() -> String:
	var live: String = String(ProjectSettings.get_setting("debug/file_logging/log_path",
		"user://logs/godot.log"))
	var folder: String = live.get_base_dir()
	var d := DirAccess.open(folder)
	if d == null:
		return ""
	var best: String = ""
	var best_t: int = -1
	for name in d.get_files():
		if not name.ends_with(".log") or name == live.get_file():
			continue
		var t: int = FileAccess.get_modified_time(folder + "/" + name)
		if t > best_t:
			best_t = t
			best = folder + "/" + name
	return best
