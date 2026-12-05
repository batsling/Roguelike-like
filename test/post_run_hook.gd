extends GutHookScript

# Runs once after the suite (.gutconfig.json `post_run_script`).
#
# AN ERROR OUTSIDE A TEST FAILS NOTHING, unless this says so. GUT fails a test
# for an engine error or a push_error raised WHILE it runs (failure_error_types),
# but its window opens after before_each and closes before after_each: an error
# in a teardown, in a deferred call that lands between two tests, or in a signal
# a freed screen still answers is filed under "no test" and the totals stay
# green. One shipped that way (5 Dec 2026): a closed map still on the window's
# size_changed called get_viewport() on null whenever a later test reset the
# canvas, 4,005 passing all the while. So every such error is printed here, one
# line each with where it was raised, under a marker tools/gut.sh looks for —
# AND IT FAILS THE RUN (the owner, 5 Dec 2026): CI goes red until it is fixed.
const MARK := "ERROR OUTSIDE A TEST"

# An error outside a test that is KNOWN AND HARMLESS, by a piece of its text, with
# the reason it is let through. Empty: there were none when this was written. Add
# here rather than turning the check off, the way check_doc_paths.py keeps its
# deliberate exceptions.
const IGNORED := {
	# "piece of the message": "why it is not a bug",
}

func run() -> void:
	var outside: Array = []
	var tracker = GutUtils.get_error_tracker()
	for err in tracker.errors.items.get(GutUtils.NO_TEST, []):
		# Warnings are not errors; push_warning comes through the same logger.
		if err.is_push_warning() or err.error_type == Logger.ERROR_TYPE_WARNING:
			continue
		if _ignored(String(err.code)):
			continue
		outside.append(err)
	print("%s count: %d" % [MARK, outside.size()])
	for err in outside:
		print("%s: %s (%s)" % [MARK, String(err.code).strip_edges(), _where(err)])
	# GUT takes a hook's exit code IN PLACE OF its own, so it is set only to fail:
	# left alone, a run with failing tests still exits 1 on its own account.
	if not outside.is_empty():
		set_exit_code(1)

static func _ignored(code: String) -> bool:
	for piece in IGNORED.keys():
		if code.contains(String(piece)):
			return true
	return false

# The script lines that raised it, innermost first, up to FRAMES of them. A
# push_error's own file and line are the engine's (variant_utility.cpp), so the
# backtrace's script frames are used. More than one, because the line that raised
# an error outside a test is usually a helper (a size read, a get_viewport) and
# what matters is who called it after the test had gone — the first time this
# fired in CI, one frame said where and nothing said why.
const FRAMES := 4

static func _where(err) -> String:
	for bt in err.backtrace:
		if bt is ScriptBacktrace and (bt as ScriptBacktrace).get_frame_count() > 0:
			var b: ScriptBacktrace = bt
			var parts := PackedStringArray()
			for i in range(mini(FRAMES, b.get_frame_count())):
				parts.append("%s:%d in %s" % [b.get_frame_file(i), b.get_frame_line(i),
					b.get_frame_function(i)])
			return " <- ".join(parts)
	return "%s:%d in %s" % [String(err.file), int(err.line), String(err.function)]
