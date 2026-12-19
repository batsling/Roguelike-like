class_name GoalEnemyData
extends ContentData

# Static definition of a GOAL-ENEMY — the games-first redesign's replacement for
# the combat enemy stat block (docs/games-first-redesign.md §7). One goal-enemy
# is rolled per game the player picks, filtered by the game's Type and the run's
# Difficulty tier (reusing EnemySpawner's tier logic). It is NOT a combatant:
# there is no simulated combat. Instead it carries a single GOAL the player must
# accomplish while actually playing that real roguelike. Meeting the goal defeats
# the enemy and drops its item; failing to meet it stacks the enemy, which then
# hits the player for `damage` after each game beaten until its goal is fulfilled.
#
# Source-of-truth content lives in the `enemies2.0` sheet of
# tools/Roguelikes.xlsx and is generated into data/enemies2.0/*.tres by
# tools/generate_goal_enemy_tres.py. This is a distinct resource from the combat
# EnemyData (which is slated for the archive cut, §11) so goal-enemies carry none
# of the dead combat fields.

# id, display_name and file are ContentData's.

# The game TYPE this enemy spawns on — Action / Deckbuilder / Traditional /
# Strategy (§6.1). Determines which type's goal pool it was rolled from. Stored
# lowercased for stable matching against GameData's type.
@export var game_type: StringName = &""

# Tier gate — Low / Medium / High / Insane (mapped to the shared RunDifficulty
# tiers so it reuses the tier logic). This is WHEN the enemy appears, separate
# from whether it's a boss (see `boss` below) — bosses carry their own tier too.
enum Difficulty { LOW, MEDIUM, HIGH, INSANE }
@export var difficulty: Difficulty = Difficulty.LOW

# True for bosses2.0 content — a heavier enemy that appears on a difficulty-tier
# change (§7.1): more damage (above the 1-3 band), a tighter goal, and immune to
# bombs (only its goal removes it). Normal goal-enemies leave this false.
@export var boss: bool = false

# The real roguelike this enemy references (the sheet's Game column, e.g.
# "Slay the Spire", "Brotato"). Informational / flavour on the HUD.
@export var source_game: String = ""

# Enemy HP — 1 across the current roster, so a single Bomb removes one normal
# enemy (§4). Bosses will be bomb-immune (handled by the boss layer, not here).
@export var health: int = 1

# Per-game hit dealt while this enemy is stacked (unfulfilled), tracking the tier
# (Low 1 / Medium 2 / High 3, §3). Absorbed by Block, then Health.
@export var damage: int = 1

# Goal Type — Bounty (defeat a specific in-game enemy) / Restriction (a
# self-imposed rule) / Discovery (witness/experience something). See §7.
@export var goal_type: StringName = &""
# The challenge text shown to the player and the OBS viewer (§9).
@export var goal: String = ""

# WHEN THE GOAL CAN BE ANSWERED (§7.7) — the sheet's `Ticked` column, and the
# reason a restriction stopped being tickable the moment it was handed out.
#
#   &"any_time"      the tick can be made at any point while the game is in play
#                    and resolves on the spot: the body takes its hit, its loot
#                    lands on the board, and you carry on playing. 99 of the 134
#                    goals, and what every goal used to be.
#   &"game_beaten"   the goal is only settled by FINISHING the real video game,
#                    so it cannot honestly be answered mid-game. "Beat a game
#                    without using magic" is true only once the game is beaten,
#                    and a box you could tick in the first five minutes was
#                    asking you to promise rather than to report. These rows move
#                    to the winning-run review inside the "Completed Game"
#                    confirm, beside the status and level-up rows that were
#                    always settled there.
#
# Authored in the `goals` sheet, which is the source for every goal in the game
# (tools/apply_goals_sheet.py pushes it into `enemies` / `bosses`). Defaulted to
# `any_time` so a body from an older save, or one whose cell was never filled,
# behaves exactly as it did before this column existed.
const TICK_ANY_TIME := &"any_time"
const TICK_GAME_BEATEN := &"game_beaten"
@export var ticked: StringName = TICK_ANY_TIME

# HOW MANY TIMES THE GOAL HAS TO BE DONE (§7.7) — the sheet's `Count` column.
#
# 0 (the default, and 127 of the 134 goals) means a plain tick box: one answer,
# done. 2 or more means the row is a COUNTER instead — a `+` button starting at
# 0 with the target beside it — and reaching the target is what does whatever the
# tick box would have done. "Defeat 3 bugs" is three presses, not one.
#
# Never 1: a counter that is finished on its first press is a tick box with extra
# steps, and `apply_goals_sheet.py` rejects it at the sheet rather than letting
# one through to here.
@export var goal_count: int = 0

# Whether this enemy's goal is settled by beating the game rather than answered
# on the spot.
func settled_by_beating() -> bool:
	return ticked == TICK_GAME_BEATEN

# Whether this enemy's goal is counted up to rather than ticked once — in phase
# `phase` (0-based) for a boss whose phases count differently (`phase_counts`).
func is_counted(phase: int = 0) -> bool:
	return count_at(phase) >= 2

# The target for a counted goal, or 1 for a plain tick box — so a caller that
# just wants "how many answers finish this" needs no special case.
func count_target(phase: int = 0) -> int:
	return count_at(phase) if is_counted(phase) else 1

# The authored Count for phase `n`: its own when the phases differ, otherwise
# the one `goal_count` every phase shares.
func count_at(n: int) -> int:
	if n >= 0 and n < phase_counts.size():
		return phase_counts[n]
	return goal_count

# === Abilities (§7.6) =====================================================
#
# What this enemy does BEYOND walking and swinging: how far it can strike from,
# what rides its hits, what it leaves behind when it dies. Authored in the sheet's
# `Ability` column as a comma list with optional arguments — "Ranged (2),
# Fireproof, Infliction (1, Burn)" — and parsed by
# tools/generate_ability_tres.py into one dictionary per ability:
#
#   {"id": &"infliction", "amount": 2, "arg": &"burn", "text": "Burn"}
#
# `amount` is the numeric argument (a count, a stack size, or a grid range; 0
# where the ability takes none, and 0 on Ranged specifically means UNLIMITED).
# `arg` is the second argument normalised for code — a statuses2.0 id, a tiles2.0
# id, `gold`/`item`/`loot`, or a pool selector (`tag:slime`, `tier:medium`,
# `enemy:spider`, `self`). `text` is the sheet's own wording for it, which is what
# the cards print so the description reads the way it was written.
#
# The CATALOGUE is AbilityData (data/abilities2.0), which owns the name, the type
# and the sentence; this array is only which of them this enemy has and with what
# arguments. GameLoop2 owns what each one DOES.
#
# It is an untyped Array rather than Array[Dictionary] because a .tres literal of
# typed dictionaries does not round-trip cleanly through Godot's resource parser.
@export var abilities: Array = []

# The sheet's `Ability` cell verbatim ("Ruthless, Devour Whole"), for the places
# that want to show what was authored rather than re-assemble it from the parse.
@export var ability_text: String = ""

# Whether this enemy is authored with `id` (ignoring any argument).
func has_ability(id: StringName) -> bool:
	for a in abilities:
		if StringName(a.get("id", &"")) == id:
			return true
	return false

# The whole row for `id`, or {} when it doesn't carry it.
func ability_row(id: StringName) -> Dictionary:
	for a in abilities:
		if StringName(a.get("id", &"")) == id:
			return a
	return {}

# The numeric argument on `id`, or `fallback` when the enemy doesn't carry it.
# Note the difference from a zero: Ranged's 0 is "unlimited" and is a real answer,
# so a caller that needs to tell "no Ranged" from "unlimited Ranged" asks
# has_ability first.
func ability_amount(id: StringName, fallback: int = 0) -> int:
	var row: Dictionary = ability_row(id)
	return int(row.get("amount", fallback)) if not row.is_empty() else fallback

# The named argument on `id` — a status id, a tile id, a goods kind or a pool
# selector — or &"" when there is none.
func ability_arg(id: StringName) -> StringName:
	return StringName(ability_row(id).get("arg", &""))

# Every ability id this enemy is authored with, in sheet order.
func ability_ids() -> Array:
	var out: Array = []
	for a in abilities:
		out.append(StringName(a.get("id", &"")))
	return out

# === Phases (§7.6) ========================================================
#
# How many bodies deep this enemy is. One for everything but a multi-phase body:
# Guillatina's 3 means three goals and three pictures, and each time Undying
# brings it back it steps to the next of both; the Coven's 2 steps when its
# Transformation Ritual completes. `goal_type` / `goal` / `image` / `abilities`
# hold PHASE 1, so everything that predates phases still reads correctly.
@export var phases: int = 1
@export var phase_goal_types: PackedStringArray = PackedStringArray()
@export var phase_goals: PackedStringArray = PackedStringArray()
# Each phase's Count, only when they differ (Coven: 4 demons, then a tick box).
# Empty means every phase counts to `goal_count`; read it through `count_at`.
@export var phase_counts: PackedInt32Array = PackedInt32Array()
@export var phase_files: PackedStringArray = PackedStringArray()
# What each phase is CALLED, when a phase is somebody else (the Coven's second body
# is the Tormentor). Empty = every phase answers to `display_name`.
@export var phase_names: PackedStringArray = PackedStringArray()
# Each phase's own abilities, when the sheet split the Ability cell by phase — one
# array per phase, in the shape `abilities` holds. Empty = every phase shares
# `abilities` (Guillatina's Trample and Undying are true of all three bodies).
@export var phase_abilities: Array = []
@export var phase_ability_texts: PackedStringArray = PackedStringArray()
# Each phase's picture by PATH, loaded on first read (`phase_images`) — see `image`.
@export var phase_image_paths: PackedStringArray = PackedStringArray()
# Read through ArtCache every time rather than kept on the resource (see `image`).
var _phase_images: Array = []
var _phase_images_set: bool = false      # assigned in code, not loaded by path
var phase_images: Array:
	get:
		if _phase_images_set:
			return _phase_images
		var out: Array = []
		for p in phase_image_paths:
			out.append(_load_art(p))
		return out
	set(value):
		_phase_images = value
		_phase_images_set = true

func phase_count() -> int:
	return maxi(1, phases)

# The goal text for phase `n` (0-based), falling back to the plain `goal` for an
# enemy with no phase list — which is every enemy but the one boss.
func goal_at(n: int) -> String:
	if n >= 0 and n < phase_goals.size():
		return phase_goals[n]
	return goal

func goal_type_at(n: int) -> StringName:
	if n >= 0 and n < phase_goal_types.size():
		return StringName(phase_goal_types[n])
	return goal_type

func image_at(n: int) -> Texture2D:
	if n >= 0 and n < phase_images.size() and phase_images[n] != null:
		return phase_images[n]
	return image

func name_at(n: int) -> String:
	if n >= 0 and n < phase_names.size() and phase_names[n] != "":
		return phase_names[n]
	return display_name

# Does each phase carry abilities of its own? Only then does stepping a phase
# change what the body can do.
func has_phase_abilities() -> bool:
	return not phase_abilities.is_empty()

func abilities_at(n: int) -> Array:
	if n >= 0 and n < phase_abilities.size() and phase_abilities[n] is Array:
		return phase_abilities[n]
	return abilities

func ability_text_at(n: int) -> String:
	if n >= 0 and n < phase_ability_texts.size():
		return phase_ability_texts[n]
	return ability_text

# Synergy tag linking the enemy to items/goals sharing it (e.g. `alien` ties the
# Baby Alien enemy to the Alien Baby item and an "defeat an alien" bounty, §7).
# The sheet's Tag column is a COMMA LIST for the enemies that are more than one
# thing ("cat, robot"), and it is stored here verbatim — `has_tag` is what reads
# it as a set, so nothing has to know the separator.
@export var tag: StringName = &""

# Whether this enemy carries `wanted`, matched against the comma list in `tag`.
# Case- and space-insensitive, so an event's `spawn_enemy tag=robot` finds
# Robo-Cat ("cat, robot") as readily as Love Bot ("robot").
func has_tag(wanted: StringName) -> bool:
	var want: String = String(wanted).strip_edges().to_lower()
	if want == "":
		return false
	for t in String(tag).to_lower().split(",", false):
		if t.strip_edges() == want:
			return true
	return false

# Every tag on this enemy, split out of the sheet's comma list. Empty when it
# carries none.
func tag_list() -> PackedStringArray:
	var out := PackedStringArray()
	for t in String(tag).to_lower().split(",", false):
		var clean: String = t.strip_edges()
		if clean != "":
			out.append(clean)
	return out

# === Battlefield footprint (the sheet's Size column) ======================
# How many grid cells this enemy takes up on the battlefield. Most enemies are a
# single cell; bigger ones cover a rectangle, and a few cover a NON-rectangular
# shape inside that rectangle (Skeletal Bastion's "2x3 L 90 CC" — an L rotated a
# quarter turn counter-clockwise). A wider enemy spawns with its rightmost cell
# on the back column, so its front edge starts closer to the player and it
# strikes sooner; its whole footprint has to be clear to advance, so a big enemy
# also plugs the lanes behind it (GameLoop2 §grid).
#
# `size` keeps the raw sheet text for display; `shape_rows` x `shape_cols` is the
# BOUNDING BOX (rows first, matching the sheet's "HxW" reading) and `shape_mask`
# says which cells inside it are actually solid: one int per row, bit `c` set
# when column `c` of that row is occupied. A 2x3 L is [0b100, 0b111]:
#
#     . . #
#     # # #
#
# The art is always drawn across the full bounding box so the parts that stick
# out of the solid rows aren't cropped; only the mask blocks movement.
@export var size: String = "1x1"
@export var shape_rows: int = 1
@export var shape_cols: int = 1
@export var shape_mask: PackedInt32Array = PackedInt32Array([1])

# The art base name (`file`, ContentData) resolves to
# images2.0/enemies/<file>.png; falls back to a placeholder when missing (§10.1).

# THE PICTURE LOADS ON FIRST READ, from `image_path`. It used to be an exported
# Texture2D, which Godot resolves the moment the .tres loads: every enemy's and
# every boss's art (22 MB of PNG, bosses at up to 520x720) was decoded at boot
# whether a run ever showed it or not — the biggest single cost in Data's start
# after the songs. The same fix the game covers had (GameData.cover_image).
# Assigning `image` still works, for tests and for code that builds an enemy.
@export var image_path: String = ""
#
# …AND IT IS NOT KEPT HERE. A picture read by path is ArtCache's, under its one
# budget, so a long session cannot pin every enemy it has ever stood up (the
# owner, 4 Dec 2026). One ASSIGNED in code is this resource's own, null included
# (an enemy built without art stays without it).
var _image: Texture2D = null
var _image_set: bool = false
var image: Texture2D:
	get:
		if _image_set:
			return _image
		return _load_art(image_path)
	set(value):
		_image = value
		_image_set = true

# A content picture by path, or null when there is none: what every lazily-loaded
# art field here, on ItemData and on CharacterData, reads through.
static func load_art(path: String) -> Texture2D:
	return _load_art(path)

static func _load_art(path: String) -> Texture2D:
	return ArtCache.load_art(path)

# Shared 0-3 tier ordering (Low/Medium/High/Insane), matching RunDifficulty.Tier
# so a game's tier and an enemy's tier compare directly.
func tier_index() -> int:
	match difficulty:
		Difficulty.MEDIUM:
			return 1
		Difficulty.HIGH:
			return 2
		Difficulty.INSANE:
			return 3
		_:
			return 0

func is_boss() -> bool:
	return boss


# --- footprint helpers ----------------------------------------------------

# Bounding-box height in grid cells (at least 1, so unauthored content still
# behaves like a plain 1x1).
func footprint_rows() -> int:
	return maxi(1, shape_rows)

# Bounding-box width in grid cells (at least 1).
func footprint_cols() -> int:
	return maxi(1, shape_cols)

# Whether the cell at (`r`, `c`) inside the bounding box is solid. Rows the mask
# doesn't cover fall back to "the whole row is solid", so a rectangle needs no
# mask at all.
func occupies(r: int, c: int) -> bool:
	if r < 0 or c < 0 or r >= footprint_rows() or c >= footprint_cols():
		return false
	if r >= shape_mask.size():
		return true
	return (int(shape_mask[r]) & (1 << c)) != 0

# Every solid cell as a Vector2i(column offset, row offset) from the footprint's
# top-left corner — what the grid model tests for collisions and the battlefield
# draws frames under.
func footprint_cells() -> Array:
	var out: Array = []
	for r in range(footprint_rows()):
		for c in range(footprint_cols()):
			if occupies(r, c):
				out.append(Vector2i(c, r))
	return out
