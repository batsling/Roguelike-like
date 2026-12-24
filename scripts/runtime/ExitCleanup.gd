extends RefCounted

# EMPTY THE STATIC CACHES AS THE GAME CLOSES, so quitting prints no leaks.
#
# A `static var` lives as long as its script, and Godot frees scripts AFTER it
# checks for leaked objects. So every font, picture and texture a static cache
# still held at exit was reported — "Leaked instance: FontFile", "RID
# allocations of type Texture were leaked", "resources still in use" — on every
# quit, harmless but noisy (the owner, 24 Dec 2026: make them go away).
# It runs LAST: `install()` hangs an instance on the root window as a meta, and
# the root frees its metas only after every node under it is gone. Earlier, with
# labels still alive, unhooking their font crashed the quit.
#
# A NEW STATIC CACHE OF RESOURCES BELONGS HERE. One holding plain values (ints,
# StringNames, bools) does not: only objects are counted at exit.

static func install(root: Window) -> void:
	root.set_meta(&"exit_cleanup", new())

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		release()

# EVERY BACKGROUND LOAD IS COLLECTED. A `load_threaded_request` nobody collects
# with `load_threaded_get` is held by Godot's loader to the end, and was counted
# as leaked: the run page the menu warms, the screens the run page warms, the
# title letters, a cover still loading as the game closed. Each request site
# says `ExitCleanup.requested(path)`; `release()` collects what is left.
static var _requested: Dictionary = {}

static func requested(path: String) -> void:
	_requested[path] = true

static func _collect_requests() -> void:
	for path in _requested.keys():
		if ResourceLoader.load_threaded_get_status(path) \
				!= ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_get(path)
	_requested.clear()

static func release() -> void:
	_collect_requests()
	# Fonts and the shared theme. Godot's own default theme and fallback font
	# were pointed at the glyph chain (UITheme.floor_engine_font): hand each back.
	# (The window that wore the shared theme is being freed as this runs.)
	var engine: Theme = ThemeDB.get_default_theme()
	if engine != null:
		engine.default_font = UITheme.engine_font   # null: Godot's own had none
	ThemeDB.fallback_font = null
	UITheme._shared = null
	# THE CHAIN HOLDS ITSELF. Its last link is a SystemFont with no name, there so
	# a glyph none of the fonts has can still come from the host. A SystemFont that
	# names nothing is filled with the DEFAULT THEME's font — which is the chain
	# (UITheme.floor_engine_font) — so the chain sits inside its own last link and
	# no reference count ever reaches zero. Take that link out of the chain: freed,
	# it lets go of the chain in turn. (Making it look again finds the chain again,
	# and the two pass the change back and forth until the stack runs out.)
	_cut_host(UITheme._glyph_font)
	UITheme.engine_font = null
	UITheme._glyph_font = null
	UITheme._tight_font = null
	UITheme._rogue_font = null
	UITheme._check_icons.clear()
	UITheme._finish_flags.clear()
	# Every other static cache that holds objects, emptied by the script's PATH,
	# and only if that script was ever loaded: naming the classes here would
	# compile the screens a run only opens on demand into the boot
	# (test_page_load.gd), and closing the game should not load anything.
	for entry in STATIC_CACHES:
		var path: String = entry[0]
		if not ResourceLoader.has_cached(path):
			continue
		var script: Script = load(path)
		for name in entry[1]:
			var value = script.get(name)
			if value is Dictionary or value is Array:
				value.clear()
			elif value is Callable:
				script.set(name, Callable())
			elif value is Object:
				script.set(name, null)

# Script path -> its static vars that hold objects (pictures, textures, styles,
# callables, nodes). Plain values — counts, flags, StringNames — need no entry.
const STATIC_CACHES := [
	["res://scripts/runtime/ArtCache.gd", ["_held", "_bytes"]],
	["res://scripts/resources/GameData.gd", ["_cover_lru"]],
	["res://scripts/ui/LoadingTile.gd", ["_bat"]],
	["res://scripts/ui/RewardWheel.gd", ["_disc"]],
	["res://scripts/ui/MapView.gd", ["_grain"]],
	["res://scripts/redesign2/LootGrid.gd", ["_fade_tex", "_live"]],
	["res://scripts/ui/Collection.gd", ["_badge_styles", "_event_art_cache"]],
	["res://scripts/menu/TitleLetters.gd", ["_tex_cache", "_tex_requested", "_pool_cache"]],
	["res://scripts/redesign2/GameChoiceModal.gd", ["_proof_shots", "_proof_clips"]],
	["res://scripts/ui/BadgeText.gd", ["_lines"]],
	["res://scripts/runtime/CosmeticCatalog.gd", ["_cache"]],
	["res://scripts/runtime/RankRewardQueue.gd", ["_hold", "_held"]],
	["res://scripts/runtime/RankRewards.gd", ["_memo"]],
	["res://scripts/runtime/LootPassives.gd", ["_proxies", "_active_rows", "_active_held", "_foods_of"]],
	["res://scripts/runtime/RunGraph.gd", ["_dag_cache", "_open_cache", "_rifts", "_rift_games"]],
]

static func _cut_host(font: Font) -> void:
	if font == null:
		return
	var kept: Array[Font] = []
	for part in font.fallbacks:
		if not part is SystemFont:
			kept.append(part)
	if kept.size() != font.fallbacks.size():
		font.fallbacks = kept
