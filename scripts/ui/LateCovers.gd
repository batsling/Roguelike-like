extends RefCounted

# LateCovers — a long list's covers, decoded off the main thread.
#
# A DASH LISTS EVERY GAME CONNECTED TO WHERE THE RUN STANDS, and Slay the Spire is
# connected to 176. Reading each cover as its row is built decodes a PNG on the
# spot at ~8-12 ms, so opening that Dash froze the page for two seconds. The test
# bot found it on the offering's cards (9 Dec 2026), and again on the Optimal Path
# that replaced them (29 Dec 2026), which is why this is one script both use.
#
# Up to SYNC covers a screen reads `cover_image` as ever. Past that, a cover
# already decoded goes straight in and any other is asked of a loader thread, with
# a LoadingTile in its frame until it lands (`Collection._game_cover_plate` does
# the same). Headless, everything loads on the spot: there is no screen to keep
# smooth, and the headless renderer is not safe across threads.
#
# The owner holds the instance; let go of it and whatever was still on its way
# stays with Godot's loader until ExitCleanup collects it.

const ExitCleanup := preload("res://scripts/runtime/ExitCleanup.gd")
const SYNC := 12

var _waiting: Array = []            # [{rect, game, done}]
var _tree: SceneTree = null

static func wanted(count: int) -> bool:
	return count > SYNC and DisplayServer.get_name() != "headless"

# Whether `game` has art to wait for at all.
static func has_art(game: GameData) -> bool:
	return game != null and (game.cached_cover() != null
		or (game.cover_path != "" and ResourceLoader.exists(game.cover_path)))

# Put `game`'s cover in `rect` when it lands. `done`, when given, is handed the
# texture and sets it itself (a map box cuts its cover to shape first).
func ask(rect: TextureRect, game: GameData, tree: SceneTree, done: Callable = Callable(),
		tile: bool = true) -> void:
	if tile:
		LoadingTile.cover(rect)
	if ResourceLoader.load_threaded_get_status(game.cover_path) \
			== ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(game.cover_path)
		ExitCleanup.requested(game.cover_path)   # collected if the game closes first
	_waiting.append({"rect": rect, "game": game, "done": done})
	if tree != null and not tree.process_frame.is_connected(_poll):
		tree.process_frame.connect(_poll)
		_tree = tree

func waiting() -> int:
	return _waiting.size()

func _poll() -> void:
	var still: Array = []
	for w in _waiting:
		var rect = w["rect"]
		if not is_instance_valid(rect):
			continue                       # its row was redrawn before it arrived
		var game: GameData = w["game"]
		var have: Texture2D = game.cached_cover()
		if have == null:
			var st: int = ResourceLoader.load_threaded_get_status(game.cover_path)
			if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				still.append(w)
				continue
			if st == ResourceLoader.THREAD_LOAD_LOADED:
				have = ResourceLoader.load_threaded_get(game.cover_path) as Texture2D
				game.adopt_cover(have)
			else:
				have = game.cover_image    # the thread lost it: read it here
		var done: Callable = w["done"]
		if done.is_valid():
			done.call(have)
		else:
			(rect as TextureRect).texture = have
		LoadingTile.clear_from(rect)
	_waiting = still
	if still.is_empty() and _tree != null and _tree.process_frame.is_connected(_poll):
		_tree.process_frame.disconnect(_poll)
		_tree = null
