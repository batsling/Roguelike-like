class_name ArtCache
extends RefCounted
# ONE BUDGET FOR THE PICTURES THE GAME KEEPS AFTER SHOWING THEM (the owner, 4 Dec
# 2026: "make sure memory climbing doesn't become an issue").
#
# Content art loads on first read (an enemy's, an item's, a card's, an event's, a
# character's, a location's — docs/performance-backlog.md §8), and every one of
# those used to be held by its resource from then on, for the rest of the
# session. So did three caches of pictures made FROM them: the smoothed /
# enlarged / shrunk copies (UITheme), the costume art (CosmeticCatalog) and the
# hats composed onto portraits (HatArt). Each was right on its own — a picture
# drawn once is drawn again — and together they had no ceiling but the whole art
# folder: ~3.8 GB decoded, the art being imported lossless. The play bot watched a
# session climb 12–18 MB a game with no sign of levelling off, and one Customization
# screen alone could pin ~550 MB of costumes.
#
# Everything they kept is kept HERE now, under one byte budget, coldest first.
# Over the budget, the coldest picture is DROPPED, not destroyed: a screen still
# showing it holds its own reference, so nothing on screen changes, and the next
# read loads it again (from Godot's own resource cache if anything still holds it,
# else from disk — a few milliseconds, once). The game covers keep their own,
# older budget (GameData.COVER_BUDGET), which counts covers rather than bytes.
#
# Keys are strings: a content picture is its PATH, a made picture is the path it
# was made from plus what was done to it ("res://…/X.png|smooth"), so a picture
# loaded again after being dropped finds the copies made from it.

# Decoded bytes the cache may hold. A run shows well under this (a board's worth
# of enemies, a pack, a few events), so within a run nothing is dropped; it is a
# long session across many runs — and the Customization and Collection screens —
# that reach it. A static var, not a const, so a test can make it small.
static var budget: int = 256 * 1048576

static var _held: Dictionary = {}      # key -> Texture2D, coldest first (insertion order)
static var _bytes: Dictionary = {}     # key -> int
static var _total: int = 0
static var _absent: Dictionary = {}    # path -> true: no picture there, asked once

# A content picture by path, or null when there is none. What every lazily
# loaded art field reads through (GoalEnemyData.load_art and its callers).
static func load_art(path: String) -> Texture2D:
	if path == "" or _absent.has(path):
		return null
	var held: Texture2D = fetch(path)
	if held != null:
		return held
	if not ResourceLoader.exists(path):
		_absent[path] = true
		return null
	var tex: Texture2D = load(path) as Texture2D
	if tex == null:
		_absent[path] = true
		return null
	return keep(path, tex)

# What is kept under `key`, made the warmest — or null.
static func fetch(key: String) -> Texture2D:
	var tex = _held.get(key)
	if tex == null:
		return null
	# Insertion order is the age: taking it out and putting it back makes it new.
	_held.erase(key)
	_held[key] = tex
	return tex

# Keep `tex` under `key` (replacing what was there), then drop the coldest until
# the budget holds. Returns `tex`, so a caller can keep and return in one line.
static func keep(key: String, tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	if _held.has(key):
		_total -= int(_bytes.get(key, 0))
		_held.erase(key)
	var size: int = bytes_of(tex)
	_held[key] = tex
	_bytes[key] = size
	_total += size
	_trim(key)
	return tex

# Note that `path` holds no picture, so it is not asked again.
static func note_absent(path: String) -> void:
	_absent[path] = true

static func is_absent(path: String) -> bool:
	return _absent.has(path)

# Drop the coldest pictures until the budget holds — never the one just kept,
# however big it is on its own.
static func _trim(keep_key: String) -> void:
	while _total > budget and _held.size() > 1:
		var cold: String = ""
		for k in _held:
			cold = k
			break
		if cold == keep_key:
			return
		_total -= int(_bytes.get(cold, 0))
		_bytes.erase(cold)
		_held.erase(cold)

# Decoded size of a picture: RGBA8, a third again for mipmaps. Estimated from the
# size rather than read off the image, which would copy it out of the renderer.
static func bytes_of(tex: Texture2D) -> int:
	if tex == null:
		return 0
	var px: int = tex.get_width() * tex.get_height() * 4
	return px + px / 3

# For the tests and the play bot.
static func held_bytes() -> int:
	return _total

static func count(prefix: String = "") -> int:
	if prefix == "":
		return _held.size()
	var n: int = 0
	for k in _held:
		if String(k).begins_with(prefix):
			n += 1
	return n

# Drop everything kept under keys starting `prefix`.
static func forget(prefix: String) -> void:
	for k in _held.keys():
		if String(k).begins_with(prefix):
			_total -= int(_bytes.get(k, 0))
			_bytes.erase(k)
			_held.erase(k)

static func clear() -> void:
	_held.clear()
	_bytes.clear()
	_total = 0
	_absent.clear()
