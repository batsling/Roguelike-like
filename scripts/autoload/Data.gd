extends Node

# Loads all .tres data files at startup and exposes lookups by id.
# Post games-first cut (docs/games-first-redesign.md §11), the simulated-combat
# content (cards, combat enemies, potions, action tunables) is gone; what remains
# is the games themselves plus the 2.0 games-first content (characters2.0,
# items2.0, enemies2.0, bosses2.0, scrolls2.0 and the rest).
# Scrolls are 2.0-only now, so get_scroll/all_scrolls resolve the scrolls2.0 set
# directly.
#
# THE PRE-2.0 EVENT AND ENCOUNTER SETS ARE GONE. `data/events` was four ported
# HTML-era events superseded by `data/events2.0` (docs/event-sheet-authoring.md),
# and `data/encounters` was a seven-row scaffold for an overworld encounter node
# that never landed — both loaded on every boot and were read by nothing. Deleted
# with their schemas, their generator and their tests rather than left as content
# the next reader has to work out is dead.
#
# SO ARE THE PRE-2.0 ITEMS, CHARACTERS AND CURSES (25 Oct 2026). `data/items`
# (112 combat-era relics), `data/characters` (Ironclad and Silent) and
# `data/curses` were loaded on every boot; nothing read the curses, and the items
# and characters were only a fallback for saves that `SAVE_VERSION` 4 no longer
# resumes. Gone with their generators and art.

var _games: Dictionary = {}             # StringName -> GameData
var _scrolls: Dictionary = {}           # StringName -> ScrollData (2.0)
var _pills: Dictionary = {}             # StringName -> PillData (2.0, §4.3)
var _potions: Dictionary = {}           # StringName -> PotionData (2.0, potions-design)
var _cards: Dictionary = {}             # StringName -> CardData (2.0, docs/cards-design.md)
var _wands: Dictionary = {}             # StringName -> WandData (2.0, docs/wands-design.md)
var _trinkets: Dictionary = {}          # StringName -> TrinketData (docs/loot-passives.md)
var _bags: Dictionary = {}              # StringName -> BagData (docs/loot-passives.md §6)
var _weapons: Dictionary = {}           # StringName -> WeaponData (docs/loot-passives.md §12)
var _evolutions: Dictionary = {}        # StringName -> EvolutionData (docs/loot-passives.md §13)

# === Games-first redesign (2.0) content ===
var _characters2: Dictionary = {}       # StringName -> CharacterData (2.0 roster)
var _items2: Dictionary = {}            # StringName -> ItemData (2.0)
var _goal_enemies: Dictionary = {}      # StringName -> GoalEnemyData (normal)
var _bosses: Dictionary = {}            # StringName -> GoalEnemyData (boss=true)
var _statuses: Dictionary = {}          # StringName -> StatusData (§13)
var _tiles: Dictionary = {}             # StringName -> TileEffectData (§17)
var _units: Dictionary = {}             # StringName -> UnitData (§17)
var _abilities: Dictionary = {}         # StringName -> AbilityData (§7.6)
var _events2: Dictionary = {}           # StringName -> EventData2 (docs/event-sheet-authoring.md)
var _objects2: Dictionary = {}          # StringName -> ObjectData (docs/object-sheet-authoring.md)
var _curses2: Dictionary = {}           # StringName -> CardData, the CURSE CARDS (docs/loot-passives.md §18)
var _songs: Dictionary = {}             # StringName -> SongData (Roguelike Radio, docs/roguelike-radio.md)
var _shopkeepers: Dictionary = {}       # StringName -> ShopkeeperData (§14.6)
var _locations: Dictionary = {}         # StringName -> LocationData (docs/locations-design.md)
var _achievements: Dictionary = {}      # StringName -> AchievementData (docs/achievements.md)
var _players: Dictionary = {}           # StringName -> PlayerData (docs/players-design.md)
var _mechanics: Dictionary = {}         # StringName -> MechanicData (the `mechanics` sheet)
var _keywords: Dictionary = {}          # StringName -> KeywordData (the `keywords` sheet, docs/text-pass.md §0)

func _ready() -> void:
	_load_dir("res://data/games/", _games)
	# Games-first redesign (2.0) content.
	_load_dir("res://data/characters2.0/", _characters2)
	_load_dir("res://data/items2.0/", _items2)
	_load_dir("res://data/enemies2.0/", _goal_enemies)
	_load_dir("res://data/bosses2.0/", _bosses)
	_load_dir("res://data/scrolls2.0/", _scrolls)
	_load_dir("res://data/pills2.0/", _pills)
	_load_dir("res://data/potions2.0/", _potions)
	_load_dir("res://data/cards2.0/", _cards)
	_load_dir("res://data/wands2.0/", _wands)
	_load_dir("res://data/trinkets2.0/", _trinkets)
	_load_dir("res://data/bags2.0/", _bags)
	_load_dir("res://data/weapons2.0/", _weapons)
	_load_dir("res://data/evolutions2.0/", _evolutions)
	_load_dir("res://data/statuses2.0/", _statuses)
	_load_dir("res://data/tiles2.0/", _tiles)
	_load_dir("res://data/units2.0/", _units)
	_load_dir("res://data/abilities2.0/", _abilities)
	_load_dir("res://data/events2.0/", _events2)
	_load_dir("res://data/objects2.0/", _objects2)
	# The CURSE CARDS (docs/loot-passives.md §18). Kept apart from `_cards`, which
	# is the loot drop's pool and the `cards` sheet's catalogue; `get_card` reaches
	# both, so a carried curse is a `type: card` entry like any other.
	_load_dir("res://data/curses2.0/", _curses2)
	_load_songs(SONGS_PATH)
	_load_dir("res://data/shopkeepers/", _shopkeepers)
	_load_dir("res://data/locations/", _locations)
	_load_dir("res://data/achievements/", _achievements)
	_load_dir("res://data/players/", _players)
	_load_dir("res://data/mechanics/", _mechanics)
	_load_dir("res://data/keywords/", _keywords)
	print("[Data] Loaded %d games" % _games.size())
	print("[Data] Loaded 2.0: %d characters, %d items, %d goal-enemies, %d bosses, %d scrolls, %d pills, %d cards, %d wands, %d trinkets, %d bags, %d weapons, %d evolutions, %d statuses, %d tiles, %d units, %d abilities, %d events, %d curses, %d objects" % [
		_characters2.size(), _items2.size(), _goal_enemies.size(), _bosses.size(),
		_scrolls.size(), _pills.size(), _cards.size(), _wands.size(),
		_trinkets.size(), _bags.size(), _weapons.size(), _evolutions.size(), _statuses.size(), _tiles.size(), _units.size(),
		_abilities.size(), _events2.size(), _curses2.size(), _objects2.size()
	])

# EVERY WAY THIS CAN GO WRONG NOW SAYS SO. It used to have three silent failure
# modes, and they share a shape: the folder loads as fewer rows than it holds,
# nothing complains, and the missing content surfaces hundreds of tests away as
# "no such id" somewhere that has nothing to do with the cause. The project has
# already been bitten by the first of them — a `class_name` shadowing a native
# Godot class is a parse error that takes down every `.tres` naming that script,
# and CLAUDE.md documents the resulting hunt.
#
#   * A MISSING FOLDER returned quietly, so a renamed directory read as an empty
#     catalog rather than as a broken path.
#   * A RESOURCE THAT WOULD NOT LOAD, or that carried no `id`, was skipped one at
#     a time — which is how a single unparseable script silently empties a folder.
#   * A DUPLICATE ID overwrote whatever was already under it, last file in
#     directory order winning. Directory order is not sorted, so which of the two
#     rows survived was not even stable. With 1,291 generated `.tres` coming out
#     of one spreadsheet, a duplicated id is an ordinary authoring slip, and its
#     symptom was one row of content quietly not existing.
#
# None of these are made FATAL — a boot that refuses to start is worse than a
# boot missing one relic, and the tests want to run against a half-broken catalog
# to say what broke. They are made LOUD, which is the whole difference between a
# five-minute fix and an afternoon.
func _load_dir(path: String, target: Dictionary) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		push_error("[Data] no such content folder: '%s' — everything it holds will read as missing" % path)
		return
	# SORTED, AND THAT IS A FIX RATHER THAN A TIDY-UP. Insertion order here is the
	# order `all_items2()`, `all_characters2()` and every other `.values()` comes
	# back in, and it used to be whatever order the filesystem handed back — which
	# is arbitrary, differs between machines and filesystems, and is nobody's
	# decision. Real things rode on it: `Overworld2.start_run` falls back to
	# `roster[0]` for a run with no character chosen, so the game's default
	# character was a property of the disk (it was Isaac on one container and
	# Antonio Belpaese, the sheet's own first row, once this sort landed).
	#
	# SEEDED RUNS MAKE IT LOAD-BEARING. A seed is a promise that the same number
	# deals the same run; a catalog whose order varies by machine breaks that
	# promise across exactly the boundary seed-sharing exists to cross. Sorted, the
	# order is the same everywhere and matches the sheet's.
	#
	# It also means a duplicate id reports the same pair of files on every machine,
	# and that the winner is at least deterministic when one slips through.
	var names: Array = []
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and (fname.ends_with(".tres") or fname.ends_with(".res")):
			names.append(fname)
		fname = dir.get_next()
	names.sort()
	var from_file: Dictionary = {}      # id -> the file that claimed it
	for fn in names:
		var res: Resource = load(path + fn)
		if res == null:
			push_error("[Data] '%s%s' would not load — check that the script it names parses" % [path, fn])
			continue
		if res.get("id") == null:
			push_error("[Data] '%s%s' has no `id` property — wrong resource type for this folder?" % [path, fn])
			continue
		var id: StringName = res.id
		if id == &"":
			push_error("[Data] '%s%s' has an empty `id` and cannot be looked up" % [path, fn])
			continue
		if from_file.has(id):
			push_error("[Data] duplicate id '%s' in %s: '%s' is overwritten by '%s'" % [
				id, path, from_file[id], fn])
		from_file[id] = fn
		target[id] = res

# THE SONGS ARE ONE FILE (tools/generate_song_tres.py), not a folder: 3,112
# separate .tres were the biggest single cost of the boot. And COLUMNS IN JSON,
# one array per field (row i of each is song i), not a .tres of 3,112 SongData
# sub-resources: that took ~190 ms to parse at every boot, this ~20 ms to parse
# and build the same SongData (27 Nov 2026). The same checks as `_load_dir`, so a
# slip in the sheet is as loud as it was.
const SONGS_PATH := "res://data/songs.json"
const SONG_COLUMNS := ["id", "title", "artist", "album", "year", "game_id", "file", "tags"]

func _load_songs(path: String) -> void:
	var lib = JSON.parse_string(FileAccess.get_file_as_string(path)) \
		if FileAccess.file_exists(path) else null
	if not (lib is Dictionary):
		push_error("[Data] '%s' would not load as the song columns — the radio will have no songs" % path)
		return
	var count: int = int(lib.get("count", -1))
	for col in SONG_COLUMNS:
		if not (lib.get(col) is Array) or (lib[col] as Array).size() != count:
			push_error("[Data] '%s' has no %s column of %d songs — the radio will have no songs"
				% [path, col, count])
			return
	var ids: Array = lib["id"]
	var titles: Array = lib["title"]
	var artists: Array = lib["artist"]
	var albums: Array = lib["album"]
	var years: Array = lib["year"]
	var games: Array = lib["game_id"]
	var files: Array = lib["file"]
	var tags: Array = lib["tags"]
	for i in range(count):
		var id := StringName(String(ids[i]))
		if id == &"":
			push_error("[Data] '%s' holds a song with no id" % path)
			continue
		if _songs.has(id):
			push_error("[Data] duplicate song id '%s' in %s" % [id, path])
		var song := SongData.new()
		song.id = id
		song.title = String(titles[i])
		song.artist = String(artists[i])
		song.album = String(albums[i])
		song.year = int(years[i])
		song.game_id = StringName(String(games[i]))
		song.file = String(files[i])
		song.tags = PackedStringArray(tags[i])
		_songs[id] = song

# --- Scrolls (2.0) ---------------------------------------------------------
func get_scroll(id: StringName) -> ScrollData:
	return _scrolls.get(id)

func all_scrolls() -> Array:
	return _scrolls.values()

# Aliases kept for the 2.0-named call sites (tests, generators).
func get_scroll2(id: StringName) -> ScrollData:
	return _scrolls.get(id)

func all_scrolls2() -> Array:
	return _scrolls.values()

# --- Pills (2.0, §4.3) -----------------------------------------------------
# No rarity ladder here, unlike every other pool in this file: a pill is not
# rolled off the 75/20/4/1 rungs, it is one of the ten this run dealt colours to.
# Which ten that is belongs to PillSystem, so a flat pick over the catalog is
# what "a random pill" means and the colour deal is what narrows it.
func get_pill(id: StringName) -> PillData:
	return _pills.get(id)

func all_pills() -> Array:
	return _pills.values()

# --- Potions (2.0, docs/potions-design.md) ---------------------------------
func get_potion(id: StringName) -> PotionData:
	return _potions.get(id)

func all_potions() -> Array:
	return _potions.values()

# --- Cards (2.0, docs/cards-design.md) -------------------------------------
# `get_card` answers for a CURSE CARD too (docs/loot-passives.md §18), so a carried
# curse goes through CardSystem like any card. `all_cards` is the `cards` sheet's
# catalogue and leaves them out; `all_curse_cards` is theirs.
func get_card(id: StringName) -> CardData:
	var card: CardData = _cards.get(id)
	return card if card != null else _curses2.get(id)

func all_cards() -> Array:
	return _cards.values()

# The pills a given PREFERENCE covers — Lucky Foot's reroll pool (§4.3) is every
# Positive pill, including the ones whose colours are sitting out this run. It
# rolls over PILLS, not over what dropped, so a Foot's reroll can hand you a pill
# no colour in this run means.
func pills_with_preference(preference: String) -> Array:
	var want: String = preference.to_lower()
	return _pills.values().filter(func(p): return p is PillData and p.preference.to_lower() == want)

# --- the one rarity ladder -------------------------------------------------

# Every random draw in the game — item rewards, enemy drops, scrolls, chest sizes,
# shop stock, events, objects — rolls rarity the same way, off these four weights:
# 75% Common, 20% Uncommon, 4% Rare, 1% Legendary. THIS IS THE ONE PLACE TO TUNE
# THEM; they are relative weights, so they need not add to 100. (It used to be
# 75/20/5 with a 10% chance of a Rare upgrading — 4.5% Rare, 0.5% Legendary.)
enum RarityStep { COMMON, UNCOMMON, RARE, LEGENDARY }
const RARITY_WEIGHTS := {
	RarityStep.COMMON: 75.0, RarityStep.UNCOMMON: 20.0,
	RarityStep.RARE: 4.0, RarityStep.LEGENDARY: 1.0,
}

# One rarity roll on the ladder above. `roll01` lets a caller supply its own [0,1)
# roll instead of drawing from `rng`. ScrollData.rarity_index() uses this 0-3
# ordering directly.
func roll_rarity_step(rng: RandomNumberGenerator, roll01: float = -1.0) -> int:
	var total: float = 0.0
	for step in RarityStep.values():
		total += float(RARITY_WEIGHTS[step])
	var roll: float = (rng.randf() if roll01 < 0.0 else roll01) * total
	for step in RarityStep.values():
		roll -= float(RARITY_WEIGHTS[step])
		if roll < 0.0:
			return step
	return RarityStep.LEGENDARY

# The same roll as an ItemData.Rarity value — which is the identity, because the
# two enums are now the same four rungs in the same order. It used to need a
# translation: ItemData carried an EPIC rung at 3 that nothing rolled and nothing
# was authored at, pushing its Legendary to 4 while this ladder's sat at 3. Epic
# is gone, so the ladders agree and this is a straight pass-through. Kept as a
# named function rather than inlined at the call sites, since "roll a rarity for
# an item" is the thing callers mean and the two enums could diverge again.
#
# Luck rides HERE rather than at the call sites, which is what makes "Luck
# affects every roll" true without thirty places having to remember it: item
# rewards, chest sizes, scrolls, shop stock and the object pools all come through
# this one function. A caller supplying its own `roll01` is asking for a
# specific draw and gets it unmodified.
func roll_item_rarity(rng: RandomNumberGenerator, roll01: float = -1.0) -> int:
	if roll01 >= 0.0:
		return roll_rarity_step(rng, roll01)
	return Stats.roll_rarity_step_with_luck(rng)

# Chest SIZES (docs/games-first-redesign.md §8.2) — what a "Random Sized Chest"
# reward (the Vampire Survivors characters) draws from. A bigger chest offers more
# items to choose from, so the size ladder is one step wider at each rung: Small =
# choose 1 of 1, Medium = 1 of 2, Large = 1 of 3, Huge = 1 of 5. The four sizes sit
# one-to-one on the rarity ladder above (SMALL..HUGE share its 0-3 ordering), so a
# size roll is that same 75/20/4/1 roll — the wording is about the
# chest's size, not the rarity of the items inside it.
enum ChestSize { SMALL, MEDIUM, LARGE, HUGE }
const CHEST_SIZE_CHOICES := {
	ChestSize.SMALL: 1, ChestSize.MEDIUM: 2, ChestSize.LARGE: 3, ChestSize.HUGE: 5,
}

# One size roll, as a ChestSize. Luck-rerolled through roll_item_rarity, because
# a bigger chest is the better chest and the ladder is the same ladder.
func roll_chest_size(rng: RandomNumberGenerator, roll01: float = -1.0) -> int:
	return roll_item_rarity(rng, roll01)

# That size as the number of items the chest offers.
func roll_chest_size_choices(rng: RandomNumberGenerator, roll01: float = -1.0) -> int:
	return CHEST_SIZE_CHOICES[roll_chest_size(rng, roll01)]

# --- [chest reward]: one scaling payout instead of a pile of Small ones ----
#
# A CHEST REWARD is a number of chest POINTS, spent on the size ladder above.
# Every scaling payout in the game used to read "+X Small Chests", which grew
# into X separate one-item screens that were each worth less than the last; a
# chest reward spends the same X on a BIGGER chest instead, and only starts
# handing out second chests once it has run out of ladder:
#
#   1  Small          5  Huge + Small        9  2 Huge + Small
#   2  Medium         6  Huge + Medium      10  2 Huge + Medium
#   3  Large          7  Huge + Large        …
#   4  Huge           8  2 Huge
#
# So a size costs its own 1-based rung (Small 1 … Huge 4), the points are spent
# greedily on Huge chests, and whatever is left over buys the one chest that fits
# it exactly. Returns the SIZES, largest first, ready for GameState.grant_chests —
# and [] at zero or below, since a reward of nothing must not mint a chest of
# nothing.
const CHEST_REWARD_POINTS := {
	ChestSize.SMALL: 1, ChestSize.MEDIUM: 2, ChestSize.LARGE: 3, ChestSize.HUGE: 4,
}

func chest_reward_sizes(points: int) -> Array[int]:
	var out: Array[int] = []
	if points <= 0:
		return out
	var huge: int = int(CHEST_REWARD_POINTS[ChestSize.HUGE])
	# (points - 1) / huge rather than points / huge, so an exact multiple spends
	# its last four points as a Huge chest rather than as a remainder of zero.
	var wholes: int = (points - 1) / huge
	for _i in range(wholes):
		out.append(ChestSize.HUGE)
	out.append(_size_for_points(points - wholes * huge))
	return out

# The one size worth exactly `points` (1..4). Only ever called with a remainder
# chest_reward_sizes already reduced into range.
func _size_for_points(points: int) -> int:
	for size in [ChestSize.HUGE, ChestSize.LARGE, ChestSize.MEDIUM, ChestSize.SMALL]:
		if points >= int(CHEST_REWARD_POINTS[size]):
			return size
	return ChestSize.SMALL

# GOLD IN THE CHEST (23 Oct): +1 per rung — Small 1, Medium 2, Large 3, Huge 4,
# the same rungs CHEST_REWARD_POINTS costs them at. Paid when the chest OPENS,
# whatever is taken out of it, so a skipped chest is still worth its gold. Asked
# by choice count because that is what a banked chest carries: 0 is the reward
# screen's own default (BASE_ITEM_CHOICES, 2 — a Medium), and a count between two
# rungs (a 4-item choice) is paid at the rung below it.
func chest_gold(choices: int) -> int:
	if choices <= 0:
		return int(CHEST_REWARD_POINTS[ChestSize.MEDIUM])
	var rank: int = 0
	for size in [ChestSize.SMALL, ChestSize.MEDIUM, ChestSize.LARGE, ChestSize.HUGE]:
		if choices >= int(CHEST_SIZE_CHOICES[size]):
			rank = int(CHEST_REWARD_POINTS[size])
	return rank

const CHEST_SIZE_NAMES := {
	ChestSize.SMALL: "Small", ChestSize.MEDIUM: "Medium",
	ChestSize.LARGE: "Large", ChestSize.HUGE: "Huge",
}

# A chest reward in words — "1 Large Chest", "2 Huge Chests and 1 Small Chest".
# Every place that advertises one (a status's checklist row, the collection, the
# reward screen's heading) reads it from here, so the promise and the payout
# cannot describe the same number differently.
func chest_reward_text(points: int) -> String:
	return chest_sizes_text(chest_reward_sizes(points))

# The same words from the SIZES themselves, for the payout end: GameState.grant_chests
# is handed a list of chests and has to announce them, and re-deriving the point
# count it came from to get a sentence would be the long way round.
func chest_sizes_text(sizes: Array) -> String:
	if sizes.is_empty():
		return "nothing"
	# Sizes come out largest first and repeat, so counting runs of the same size
	# is what turns [HUGE, HUGE, SMALL] into "2 Huge Chests and 1 Small Chest".
	var parts: PackedStringArray = []
	var i: int = 0
	while i < sizes.size():
		var j: int = i
		while j < sizes.size() and sizes[j] == sizes[i]:
			j += 1
		var n: int = j - i
		parts.append("%d %s %s" % [n, CHEST_SIZE_NAMES[sizes[i]],
			"Chest" if n == 1 else "Chests"])
		i = j
	if parts.size() == 1:
		return parts[0]
	return "%s and %s" % [", ".join(parts.slice(0, parts.size() - 1)),
		parts[parts.size() - 1]]

# THE SHARED RARITY DRAW every loot kind's `roll_*` makes: roll a rung on the one
# ladder (roll_item_rarity, so Luck rides every kind for free), take the pool's
# pieces at that rung, and fall back to the whole pool when the rung is empty —
# a Legendary roll on a kind with no Legendaries still hands something back.
# Every piece here answers `rarity_index()`. Empty only when `pool` is.
func _rarity_bucket(pool: Array, rng: RandomNumberGenerator) -> Array:
	if pool.is_empty():
		return pool
	var target: int = roll_item_rarity(rng)
	var bucket: Array = pool.filter(func(x): return x.rarity_index() == target)
	return pool if bucket.is_empty() else bucket

# One piece of `pool`, rarity-weighted and then uniform within its rung; null
# for an empty pool.
func _roll_by_rarity(pool: Array, rng: RandomNumberGenerator) -> Variant:
	var r: RandomNumberGenerator = _rng_or_new(rng)
	var bucket: Array = _rarity_bucket(pool, r)
	# Within the rung, leaned by the location (docs/locations-design.md §4).
	return null if bucket.is_empty() else Locations.pick(bucket, r)

func _rng_or_new(rng: RandomNumberGenerator) -> RandomNumberGenerator:
	if rng != null:
		return rng
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r

# One random scroll template, rarity-weighted. Falls back to the full pool when
# the rolled bucket is empty; null only if no scrolls are loaded.
func roll_scroll(rng: RandomNumberGenerator = null) -> ScrollData:
	var r: RandomNumberGenerator = _rng_or_new(rng)
	var bucket: Array = _rarity_bucket(_scrolls.values(), r)
	return null if bucket.is_empty() else _pick_by_find_weight(bucket, r)

# One of `bucket`, drawn by find_weight (potions-design §10, decision #20).
#
# THE BUCKET IS ALREADY CHOSEN when this runs, which is the whole point: a find
# rate decides which Common you met, never whether you met a Common. Every scroll
# at 1.0 gives exactly the uniform pick this replaced.
#
# A WEIGHT OF 0 MEANS NEVER, and is load-bearing rather than degenerate: Identify
# authors one because it does not arrive this way at all any more — it is a flat
# tenth of every drop, taken off the top by GameState.roll_loot_entry, and leaving
# it in the Common bucket as well would make that tenth an eighth.
func _pick_by_find_weight(bucket: Array, rng: RandomNumberGenerator) -> ScrollData:
	# A location's lean MULTIPLIES the find rate (docs/locations-design.md §4), so a
	# weight of 0 still means never.
	if Locations.is_leaning():
		var weights: Array = []
		for s: ScrollData in bucket:
			weights.append(maxf(0.0, s.find_weight) * Locations.weight_of(s))
		return Locations.pick_weighted(bucket, weights, rng)
	var total: float = 0.0
	for s: ScrollData in bucket:
		total += maxf(0.0, s.find_weight)
	if total <= 0.0:
		# Every candidate authored a weight of 0 — a sheet mistake rather than a
		# roster with nothing in it, so fall back to the uniform draw.
		return bucket[rng.randi_range(0, bucket.size() - 1)]
	var roll: float = rng.randf() * total
	var last: ScrollData = null
	for s: ScrollData in bucket:
		if s.find_weight <= 0.0:
			continue
		last = s
		roll -= s.find_weight
		if roll < 0.0:
			return s
	# Float error only — the running total cannot fall short of `total` by more than
	# a rounding step. The last WEIGHTED candidate rather than the last one in the
	# array, so a zero-weight scroll sitting at the end of the bucket can't be handed
	# back by the one path that doesn't consult its weight.
	return last

# One random potion, weighted by rarity — roll_scroll's twin (potions-design §8).
#
# It goes through roll_item_rarity like everything else, which is what makes LUCK
# ride a potion drop for free (§16) without this function mentioning Luck at all.
# The roster is 9 Common / 3 Uncommon / 3 Rare, so every rung of the shared ladder
# has something in it and the empty-bucket fallback is only reached by a Legendary
# roll — nothing is authored at that rung, and a bottle from the whole pool is a
# better answer there than nothing.
#
# NO find_weight HERE, unlike roll_scroll: `potions2.0` has no Notes column to
# author one in, and a field nothing can write is exactly the mistake `rarity` was
# making until step 2 caught it. It belongs here the day the sheet grows a place
# to say it.
func roll_potion(rng: RandomNumberGenerator = null, unknown_only: bool = false) -> PotionData:
	var pool: Array = _potions.values()
	# Alchemize's "gain a potion, then identify it" (the owner, 21 Dec 2026): a
	# bottle the run already knows would teach nothing, so it rolls among the
	# unknown ones — and among them all once every potion is known.
	if unknown_only:
		var unknown: Array = pool.filter(
			func(p): return not PotionSystem.is_identified((p as PotionData).id))
		if not unknown.is_empty():
			pool = unknown
	return _roll_by_rarity(pool, rng)

# One random card, weighted by rarity — roll_potion's twin (docs/cards-design.md §4).
#
# The same shared ladder, so Luck rides a card drop for free without this function
# mentioning it, and no find_weight for the same reason potions have none: the
# `cards` sheet has no column to author one in.
#
# THE ROSTER IS TOP-HEAVY — 3 Common, 4 Uncommon, 6 Rare — which is the opposite
# shape to the other three kinds and is not an accident of authoring. A card is
# one use and a known quantity, so the interesting ones can afford to be the good
# ones; what stops that from being free is the ladder, which reaches the Rare rung
# on about one card drop in twenty.
func roll_card(rng: RandomNumberGenerator = null, tag: String = "") -> CardData:
	# Never a curse: `_cards` holds none. A curse card arrives only when something
	# hands one out by name or at random (`add_curse`), not as loot (the owner,
	# 14 Nov 2026).
	var pool: Array = unlocked_only(_cards.values())
	# A tagged draw (a starting loadout's "random joker card") picks from that
	# family alone, on the same rarity ladder.
	if tag != "":
		pool = pool.filter(func(c): return c is CardData and (c as CardData).tags.has(tag))
	return _roll_by_rarity(pool, rng)

# --- Trinkets (docs/loot-passives.md) --------------------------------------
func get_trinket(id: StringName) -> TrinketData:
	return _trinkets.get(id)

func all_trinkets() -> Array:
	return _trinkets.values()

# One random trinket, weighted by rarity — roll_card's twin, on the same shared
# ladder, so Luck rides a trinket drop exactly as it rides every other kind.
func roll_trinket(rng: RandomNumberGenerator = null) -> TrinketData:
	return _roll_by_rarity(unlocked_only(_trinkets.values()), rng)

# --- Bags (docs/loot-passives.md §6) ---------------------------------------
func get_bag(id: StringName) -> BagData:
	return _bags.get(id)

func all_bags() -> Array:
	return _bags.values()

# One random bag, weighted by rarity on the shared ladder — roll_trinket's twin.
func roll_bag(rng: RandomNumberGenerator = null) -> BagData:
	return _roll_by_rarity(_bags.values(), rng)

# --- Weapons (docs/loot-passives.md §12) -----------------------------------
func get_weapon(id: StringName) -> WeaponData:
	return _weapons.get(id)

func all_weapons() -> Array:
	return _weapons.values()

# One random weapon, weighted by rarity on the shared ladder — roll_trinket's twin.
# Never a weapon whose rarity is N/A (WeaponData.is_findable): Sovereign Blade is
# made by the Regent's start and by Forge, and by nothing that rolls.
func roll_weapon(rng: RandomNumberGenerator = null) -> WeaponData:
	return _roll_by_rarity(_weapons.values().filter(func(w): return w.is_findable()), rng)

# One of `pool` (any content resources with a `rarity`), rarity-weighted and leaned
# by the location like every other roll — GameState.roll_tagged_loot_entry's.
func roll_from_pool(pool: Array, rng: RandomNumberGenerator = null) -> Variant:
	return _roll_by_rarity(pool, rng)

# --- Evolutions (docs/loot-passives.md §13) ---------------------------------
func all_evolutions() -> Array:
	return _evolutions.values()

# The evolutions a weapon can take, in id order so a picker lists them stably.
func evolutions_from(base: StringName) -> Array:
	var out: Array = _evolutions.values().filter(
		func(e): return e is EvolutionData and e.base == base)
	out.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return out

# --- Wands (2.0, docs/wands-design.md) -------------------------------------
func get_wand(id: StringName) -> WandData:
	return _wands.get(id)

func all_wands() -> Array:
	return _wands.values()

# One random wand, weighted by rarity — roll_card's twin (docs/wands-design.md §4).
#
# The same shared ladder, so Luck rides a wand drop for free without this function
# mentioning it, and no find_weight for the reason potions and cards have none: the
# `wands` sheet has no column to author one in.
#
# THE ROSTER IS ONE OF EACH RUNG — 1 Common, 1 Uncommon, 1 Rare, 1 Legendary —
# which makes the shared ladder do all the work. At its 75/20/4/1,
# that is Wand of Nothing on three drops in four, Create Monster on one in five,
# Fire on one in twenty-five and Wishing on one in a hundred —
# and none of that spread is authored anywhere but in the four rarity words.
func roll_wand(rng: RandomNumberGenerator = null) -> WandData:
	return _roll_by_rarity(_wands.values(), rng)

func get_game(id: StringName) -> GameData:
	return _games.get(id)

# === Games-first redesign (2.0) lookups ===
func get_character2(id: StringName) -> CharacterData:
	return _characters2.get(id)

func get_item2(id: StringName) -> ItemData:
	return _items2.get(id)

# The display names of a list of item ids, resolved through `get_item2` and
# falling back to the raw id for one the catalogue no longer carries — a starting
# loadout that names a retired relic prints the id rather than a gap in the list,
# which is the difference between a visible content bug and an invisible one.
#
# Both character screens print a `starting_items` list this way and both used to
# do the lookup and the fallback by hand.
func item_names(ids: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for iid in ids:
		var it: ItemData = get_item2(StringName(iid))
		out.append(it.display_name if it != null else String(iid))
	return out

# A character's whole Starting loadout in words — its relics, then its loot, a
# rolled piece said as what it is ("1 random joker card") — for the two character
# screens. Empty when it brings nothing.
func loadout_names(ch: CharacterData) -> PackedStringArray:
	var out: PackedStringArray = item_names(ch.starting_items)
	for spec in ch.starting_loot:
		if not (spec is Dictionary):
			continue
		var kind: String = String(spec.get("type", ""))
		if spec.has("id"):
			var id := StringName(spec["id"])
			var res: Resource = null
			match kind:
				"weapon": res = get_weapon(id)
				"trinket": res = get_trinket(id)
				"card": res = get_card(id)
				"wand": res = get_wand(id)
				"bag": res = get_bag(id)
			out.append(String(res.get("display_name")) if res != null else String(id))
		else:
			var n: int = int(spec.get("count", 1))
			var tag: String = String(spec.get("tag", "")).replace("_", " ")
			out.append("%d random %s%s" % [n, (tag + " ") if tag != "" else "",
				Plural.word(n, kind)])
	return out

func get_goal_enemy(id: StringName) -> GoalEnemyData:
	return _goal_enemies.get(id)

func get_boss(id: StringName) -> GoalEnemyData:
	return _bosses.get(id)

# Resolve a goal-enemy id against BOTH pools, normal first then bosses. An id on
# its own doesn't say which catalog it came from, which is exactly the position a
# save load is in when it rehydrates the enemy stack.
func get_goal_enemy_any(id: StringName) -> GoalEnemyData:
	var e: GoalEnemyData = _goal_enemies.get(id)
	return e if e != null else _bosses.get(id)

func all_characters2() -> Array:
	return _characters2.values()

func all_items2() -> Array:
	return _items2.values()

func all_goal_enemies() -> Array:
	return _goal_enemies.values()

func all_bosses() -> Array:
	return _bosses.values()

# Statuses (§13). Looked up constantly — every goal line asks whether anything is
# hanging off it — so an unknown id returns null rather than warning, and callers
# skip it.
# --- Events & curses (2.0) -------------------------------------------------
# The only event set there is. The combat-era `data/events` and its `get_event` /
# `all_events` pair are gone — see the header.
func get_event2(id: StringName) -> EventData2:
	return _events2.get(id)

func all_events2() -> Array:
	return _events2.values()

# --- Objects (2.0) ---------------------------------------------------------
# docs/object-sheet-authoring.md. Machines you stand in front of, spawned rather
# than placed, several at a time.
func get_object2(id: StringName) -> ObjectData:
	return _objects2.get(id)

func all_objects2() -> Array:
	return _objects2.values()

# Every object carrying `tag`, in a STABLE order. Sorted by id rather than left
# in dictionary order because a spawn draws from this and a run has to be able to
# replay: `_load_dir` walks the filesystem, and the order it hands back is not a
# promise.
func objects_with_tag(tag: StringName) -> Array:
	var out: Array = []
	for obj in _objects2.values():
		if obj is ObjectData and obj.has_tag(tag):
			out.append(obj)
	out.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return out

# One object carrying `tag`, drawn the way everything else in this build is
# drawn: roll the rarity ladder, then pick from that rung's bucket.
#
# `rarity_bucket_of` is what makes the fall-back honest. Today every object is
# Common, so a roll landing on Rare has an empty bucket to draw from — and the
# answer is to walk DOWN to the nearest stocked rung rather than to reroll,
# because rerolling silently redistributes the ladder: it would turn the 5% Rare
# into extra weight on Common only for as long as no Rare exists, and then
# quietly stop when one is authored. Falling down is the same shape the scroll
# roll and the reward buckets already have.
func roll_object_by_tag(tag: StringName, rng: RandomNumberGenerator,
		exclude: Array = []) -> ObjectData:
	var pool: Array = objects_with_tag(tag)
	if not exclude.is_empty():
		pool = pool.filter(func(o): return not exclude.has(o.id))
	if pool.is_empty():
		return null
	var bucket: Array = rarity_bucket_of(pool, roll_item_rarity(rng))
	# Which of the bucket is a Favour.NONE decision — one Common object is not a
	# better draw than another — so Luck has no say past the rung. A location's
	# lean still has one (docs/locations-design.md §4).
	return Locations.pick(bucket, rng)

# The rung of `pool` at `target`, falling DOWN the ladder to the nearest stocked
# one and then up if there is nothing below. Shared so the object roll and any
# future tag-drawn pool agree on what an empty bucket means.
func rarity_bucket_of(pool: Array, target: int) -> Array:
	for rung in range(target, -1, -1):
		var bucket: Array = pool.filter(func(o): return rarity_index_of(o) == rung)
		if not bucket.is_empty():
			return bucket
	for rung in range(target + 1, int(RarityStep.LEGENDARY) + 1):
		var bucket: Array = pool.filter(func(o): return rarity_index_of(o) == rung)
		if not bucket.is_empty():
			return bucket
	return pool

# The rarity of anything: the loot kinds, events and objects name it as a STRING
# (read by RarityStyle.index_of, which makes an unknown word Common), where items
# carry the enum.
func rarity_index_of(res: Resource) -> int:
	if res == null:
		return int(RarityStep.COMMON)
	var named = res.get("rarity")
	if named is String:
		return RarityStyle.index_of(named)
	return int(named) if named != null else int(RarityStep.COMMON)

# The CURSE CARDS (docs/loot-passives.md §18). They are in `_cards` as well, so
# `get_card` answers for one; these are for the code that wants curses only.
func get_curse_card(id: StringName) -> CardData:
	return _curses2.get(id)

func all_curse_cards() -> Array:
	return _curses2.values()

# Every card a pack can hold, curses included — what "seen as a card" covers
# (a curse in the pack is a `type: card` entry, GameStats.see_loot).
func all_cards_and_curses() -> Array:
	return all_cards() + all_curse_cards()

# ROGUELIKE RADIO's songs (docs/roguelike-radio.md), in id order.
func get_song(id: StringName) -> SongData:
	return _songs.get(id)

func all_songs() -> Array:
	return _songs.values()

# THE SHOPKEEPERS (§14.6), in id order. Empty until the owner authors a row, and
# every shop is then the plain one.
func get_shopkeeper(id: StringName) -> ShopkeeperData:
	return _shopkeepers.get(SHOPKEEPER_RENAMES.get(id, id))

# Ids a keeper USED to have, for a shelf saved under one. A shelf pins its keeper by
# id (ShopSystem.keeper_at), and the id is the slug of the sheet's Name, so renaming
# a keeper on the sheet would leave every saved shelf with nobody behind it.
const SHOPKEEPER_RENAMES := {
	&"shopkeeper": &"shopkeeper_isaac",
	&"furcifer": &"shopkeeper_furcifer",
}

func all_shopkeepers() -> Array:
	return _shopkeepers.values()

func get_status(id: StringName) -> StatusData:
	return _statuses.get(id)

func all_statuses() -> Array:
	return _statuses.values()

# --- tile effects and units (§17) ------------------------------------------
# The two board-furniture kinds: a tile effect is something done to one CELL, a
# unit is a body of the player's standing on one. They are separate sheets and
# separate lookups because they layer — a unit stands on a tile effect — and a
# single "board thing" table would have had to carry a kind flag to say which
# half of that any given row was.

func get_tile(id: StringName) -> TileEffectData:
	return _tiles.get(id)

func all_tiles() -> Array:
	return _tiles.values()

func get_unit(id: StringName) -> UnitData:
	return _units.get(id)

func all_units() -> Array:
	return _units.values()

# --- Achievements (docs/achievements.md) -----------------------------------
func get_achievement(id: StringName) -> AchievementData:
	return _achievements.get(id)

# Every achievement, in the order the screen lists them.
func all_achievements() -> Array:
	var out: Array = _achievements.values()
	out.sort_custom(func(a, b) -> bool:
		return a.order < b.order if a.order != b.order else String(a.id) < String(b.id))
	return out

# --- Players (docs/players-design.md) --------------------------------------
# The first pick of a run: the mechanics, and the Fracture ladder.
const BASIC_PLAYER := &"basic"

func get_player(id: StringName) -> PlayerData:
	return _players.get(id)

# A mechanic a player can carry: its name and what it says (the `mechanics` sheet).
func get_mechanic(id: StringName) -> MechanicData:
	return _mechanics.get(id)

func all_mechanics() -> Array:
	var out: Array = _mechanics.values()
	out.sort_custom(func(a, b) -> bool: return a.order < b.order)
	return out

# A rule keyword: a rule several cards name, explained once (the `keywords`
# sheet; scripts/ui/Keywords.gd shows them).
func get_keyword(id: StringName) -> KeywordData:
	return _keywords.get(id)

func all_keywords() -> Array:
	var out: Array = _keywords.values()
	out.sort_custom(func(a, b) -> bool: return a.order < b.order)
	return out

# In the sheet's order, so the basic player comes first.
func all_players() -> Array:
	var out: Array = _players.values()
	out.sort_custom(func(a, b) -> bool:
		return a.order < b.order if a.order != b.order else String(a.id) < String(b.id))
	return out

# --- Locations (docs/locations-design.md) ----------------------------------
func get_location(id: StringName) -> LocationData:
	return _locations.get(id)

func all_locations() -> Array:
	return _locations.values()

# The locations dealt at `tier`, sorted by id so a seeded deal is the same deal.
func locations_at(tier: int) -> Array:
	var out: Array = _locations.values().filter(
		func(l): return l is LocationData and (l as LocationData).tier == tier)
	out.sort_custom(func(a, b): return String(a.id) < String(b.id))
	return out

# --- enemy abilities (§7.6) ------------------------------------------------
#
# The CATALOGUE only: an ability's name, its type, how many arguments it takes and
# the sentence it prints. Which enemy has which is GoalEnemyData.abilities, and
# what one DOES is GameLoop2 — see AbilityData for why that split exists.

func get_ability(id: StringName) -> AbilityData:
	return _abilities.get(id)

func all_abilities() -> Array:
	return _abilities.values()

# --- reward pools ----------------------------------------------------------
#
# The catalogs never change after _ready, so the reward pools — and the by-rarity
# buckets a weighted roll wants — are built once on first use instead of on every
# draw (a chest roll asks for a bucket up to a hundred times).
#
# The returned arrays are the CACHED ones: treat them as read-only and duplicate
# before mutating.
var _reward_pool_cache: Dictionary = {}    # "items" | "items2" | "items2:boss" -> Array[ItemData]
var _reward_bucket_cache: Dictionary = {}  # "items2:2" -> Array[ItemData]

# The games-first (2.0) reward pool — the items2.0 relics that drop from a
# defeated enemy (docs/games-first-redesign.md §8 "the item table IS the reward
# economy"). Excludes anything a random draw must not produce (Burning Blood, the
# Boss relics, the Event relics). The RewardScreen rolls this by rarity.
func reward_item2_pool() -> Array:
	return _reward_pool("items2", _items2)

# LOCKED LOOT (docs/achievements.md, the owner, 29 Nov 2026): a piece an open
# achievement names is never rolled. Every random draw of a relic, a card or a
# trinket comes through the pools here, so the filter is written once — in
# `_reward_pool` and the boss pool for relics, `unlocked_only` for the rest.
#
# THE POOLS ARE CACHED, and a lock can open in the middle of a run, so the cache is
# keyed on what is locked: `_lock_stamp` names the locked set, and a pool built
# under a different one is thrown away. A handful of achievements, so the stamp is
# cheap enough to read on every draw.
var _pools_lock_stamp: String = ""

func _lock_stamp() -> String:
	var keys: Array = Achievements.locked_loot().keys()
	keys.sort()
	return ",".join(PackedStringArray(keys))

func _refresh_pools_for_locks() -> void:
	var stamp: String = _lock_stamp()
	if stamp != _pools_lock_stamp:
		_pools_lock_stamp = stamp
		_reward_pool_cache.clear()
		_reward_bucket_cache.clear()

# `pool` with every locked piece taken out — the same array back when nothing is
# locked, so the common case costs nothing.
func unlocked_only(pool: Array) -> Array:
	var locked: Dictionary = Achievements.locked_loot()
	if locked.is_empty():
		return pool
	return pool.filter(func(d): return not locked.has(Achievements.def_key(d)))

# THE ONE CHEST ROLLER. `count` distinct items for one chest, off `rng`.
#
# There were two. The banked-chest screen rolled its own (RewardScreen), with the
# Sacred Orb's re-draw of low rarities and no boss pool; every other chest came
# from DropQueue, with the boss pool and no Sacred Orb. So one relic worked on
# some chests and not others, and nothing said which. Every chest in the game is
# rolled here now, and re-rolled here (a Reroll charge asks this same question
# again), so a rule about what a chest offers is written once.
#
#   from_boss  the boss pool, drawn flat: nothing rolls INTO it, so there is no
#              rarity ladder to climb and nothing for the Sacred Orb to re-draw.
#   pool       a TAGGED chest (docs/locations-design.md §3): only what carries the
#              word as a tag or a pool, drawn by the location's lean. A word
#              nothing rollable carries rolls the ordinary chest instead.
#   otherwise  a rarity off the 75/20/4/1 ladder (Luck included), then a leaned
#              pick from that rarity; the Sacred Orb re-draws every Common until
#              it is not one (`orb_filter`; the owner, 20 Nov 2026).
#
# Distinct is a preference and not a rule: two of the same relic side by side is
# not a choice, but a thin pool still owes a chest, so the draw gives up after a
# bounded number of tries rather than looping. Fewer than `count` only when the
# pool cannot fill it.
const CHEST_ROLL_TRIES := 100

func roll_chest(rng: RandomNumberGenerator, count: int, pool: String = "",
		from_boss: bool = false) -> Array:
	var out: Array = []
	var want: int = maxi(1, count)
	var boss_pool: Array = boss_item2_pool() if from_boss else []
	var tagged: Array = reward_item2_pool_tagged(pool) if pool != "" and boss_pool.is_empty() else []
	var plain: bool = boss_pool.is_empty() and tagged.is_empty()
	if plain and reward_item2_pool().is_empty():
		return out
	var orb: bool = plain and GameState.has_low_rarity_reroll() \
		and not orb_filter(reward_item2_pool()).is_empty()
	var tries: int = 0
	while out.size() < want and tries < CHEST_ROLL_TRIES:
		tries += 1
		var item: ItemData = null
		if not boss_pool.is_empty():
			item = Locations.pick(boss_pool, rng)
		elif not tagged.is_empty():
			item = Locations.pick(orb_filter(tagged), rng)
		else:
			item = Locations.pick(reward_item2_pool_of(roll_item_rarity(rng)), rng)
			if orb and item != null:
				if int(item.rarity) == ItemData.Rarity.COMMON:
					continue
		if item == null:
			break
		var dup: bool = false
		for had in out:
			if (had as ItemData).id == item.id:
				dup = true
				break
		if not dup:
			out.append(item)
	return out

# SACRED ORB (The Binding of Isaac: Rebirth; the owner, 20 Nov 2026): while one is
# owned, every random relic that would come up COMMON is rerolled until it is not —
# which is the same as drawing from the pool with its Commons taken out. Uncommons
# are left alone. So every random relic draw passes its pool through here: chests,
# shop shelves, an event's random relic, the Relic Trader's offers, Calling Bell's
# Common. A pool with nothing BUT Commons is returned whole, so a draw is never
# left empty by the Orb.
func orb_filter(pool: Array) -> Array:
	if not GameState.has_low_rarity_reroll():
		return pool
	var kept: Array = pool.filter(func(it):
		return not (it is ItemData) or int((it as ItemData).rarity) != ItemData.Rarity.COMMON)
	return pool if kept.is_empty() else kept

# A rolled relic rarity, rerolled while the Orb says Common (`orb_filter`), for the
# draws that roll a rung first (a shop shelf).
func orb_rarity(rarity: int, rng: RandomNumberGenerator) -> int:
	if not GameState.has_low_rarity_reroll() or orb_filter(reward_item2_pool()).is_empty():
		return rarity
	var tries: int = 0
	while rarity == ItemData.Rarity.COMMON and tries < CHEST_ROLL_TRIES:
		rarity = roll_item_rarity(rng)
		tries += 1
	return rarity

# The BOSS relics — what beating a boss pays instead of a normal drop (§7.1).
# A separate pool rather than a rarity bucket for the same reason `boss` is a flag
# rather than a rung: nothing rolls into it, one thing rolls out of it.
func boss_item2_pool() -> Array:
	_refresh_pools_for_locks()
	if not _reward_pool_cache.has("items2:boss"):
		var out: Array = []
		for it in unlocked_only(_items2.values()):
			if it is ItemData and it.boss:
				out.append(it)
		_reward_pool_cache["items2:boss"] = out
	return _reward_pool_cache["items2:boss"]

# The 2.0 pool narrowed to one ItemData.Rarity, or the whole pool when that rarity
# has no items — the fallback every weighted draw wants.
func reward_item2_pool_of(rarity: int) -> Array:
	_refresh_pools_for_locks()
	var key: String = "items2:%d" % rarity
	if not _reward_bucket_cache.has(key):
		var pool: Array = reward_item2_pool()
		var bucket: Array = pool.filter(func(it): return int(it.rarity) == rarity)
		_reward_bucket_cache[key] = pool if bucket.is_empty() else bucket
	return _reward_bucket_cache[key]

# THE 2.0 POOL NARROWED TO ONE WORD — the items carrying it as a TAG or a POOL,
# the same either-or a shopkeeper's Pool column reads. What a tagged chest draws
# from (the Dark Room's devilish chest, docs/locations-design.md §3). Empty when
# nothing rollable carries the word; the chest then falls back to the ordinary
# pool rather than offering nothing.
func reward_item2_pool_tagged(word: String) -> Array:
	var key: String = "items2:tag:%s" % word
	_refresh_pools_for_locks()
	if not _reward_pool_cache.has(key):
		_reward_pool_cache[key] = reward_item2_pool().filter(
			func(it): return (it as ItemData).tags.has(word) or (it as ItemData).pools.has(word))
	return _reward_pool_cache[key]

func _reward_pool(key: String, catalog: Dictionary) -> Array:
	_refresh_pools_for_locks()
	if not _reward_pool_cache.has(key):
		var out: Array = []
		for it in unlocked_only(catalog.values()):
			if it is ItemData and it.is_rollable():
				out.append(it)
		_reward_pool_cache[key] = out
	return _reward_pool_cache[key]

func all_games() -> Array:
	return _games.values()

# How many games there are, without building the 900-entry array to count.
func game_count() -> int:
	return _games.size()
