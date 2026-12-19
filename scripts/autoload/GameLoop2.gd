extends Node

# GameLoop2 (autoload) — the games-first redesign's core loop resolver
# (docs/games-first-redesign.md §2 / §7). This is the no-combat replacement for
# the combat scenes: it owns the ENEMY STACK and turns "I chose a game / I beat
# it / did I meet the goal?" into drops, damage, and defeats. It is deliberately
# SCENE-FREE and UI-free so it can be unit-tested headless and later driven by
# both the main overworld window and the OBS companion HUD (§9), which just read
# this autoload + GameState.
#
# The tiny run resources it moves live on GameState (hp / max_hp = Health /
# Max Health, shields = the per-game armour, and the verb/consumable counts); this
# node owns only the enemy-stack state machine on top of them.
#
# THE TWO HALVES OF §3, and they are separate things that used to be one:
#
#   A LOST RUN GIVES THE ENEMIES A TURN. Every run of the game you lose is one
#   tick of the ATTEMPT TRACKER (log_attempt), and the whole of what a tick costs
#   is one turn of the board (attempt_turn): the front line swings, everything
#   behind it closes a column, the ground burns whoever is standing on it. There
#   is no limit on how many times you may fail — only a board that is a turn
#   closer every time you do.
#
#   A SHIELD STOPS ONE INSTANCE OF DAMAGE. Selecting a game grants
#   shields_for_game() of them, and each one blocks one hit outright, whatever its
#   size — a 3-damage swing breaks a shield and lands for nothing, and so does a
#   1-damage one (_take_hit). Whatever is left when you report the game expires
#   with it, unless Barricade banks it (§4.3): shields do not carry into the next
#   game on their own.
#
# The two were the same resource until now — shields were the tries AND the
# armour, so every failed attempt at the real game was also a hole in the wall
# you were about to meet the stack with. Splitting them makes each one legible:
# the tracker is about the board's distance and the shields are about the board's
# damage, and "how many tries do I get" stops having an answer that punishes you
# twice.
#
# Lifecycle of one game (§7.2):
#   choose_game(enemy)  — the enemy SPAWNS ONTO THE BOARD when you pick its game,
#     and an ESCORT spawns with it (§7.5): a second body rolled from the very pool
#     that enemy came out of — another enemy that could have been waiting there.
#     Both are ordinary bodies on the stack from that moment, standing at the back
#     column, and NEITHER OF THEM BELONGS TO THE GAME. There is no such thing as
#     "this game's enemy": what a card advertises is what will walk on if you take
#     it, and once it has walked on it is a follower like every other body — it can
#     be bombed, it can be pushed, and its goal is one row among the rest of the
#     checklist. (It used to wait in the off-field lane and only walk on once its
#     game was reported, which is what the "one-game grace" was: the grace still
#     exists, but it is now the plain consequence of spawning at the back of the
#     board and having to walk.)
#   beat_game(clear_advertised, fulfilled) — you played & beat the real game:
#     1. Goals you met this game deal one hit each — every body in `fulfilled`,
#        whether it walked on this game or three games ago. Defeated + item drop at
#        0 Health; a survivor (e.g. an Alien-Baby-buffed two-Health enemy) stays on
#        the board and holds its fire for the whole game, because it was engaged.
#     2. Nobody moves (§7.4): a game handed in takes no turn. The board's turns
#        come one at a time, off the runs you lose at the game (§3.2) — each one
#        the front column attacking for its damage (shields, then hp), everything
#        behind it stepping a column closer, and a stun costing one turn of either.
#     3. Any shields still standing expire — they belonged to that game.
#     4. The end of the game FILLS the board (§19.5): the Amulet pressure's 0 / 1
#        / 2 bodies walk on at the back, +1 if nothing went down here, +1 always
#        on an escape — shoving a full lane forward to make room.
# Reach & clear the Amulet game (clear_amulet) to win; hp <= 0 to lose.

signal loop_changed()                 # stack / arrivals / run-state mutated (HUD hook)
# A GoalEnemyData was defeated, and WHERE it fell (§8.2) — the cell its loot is
# to be laid on. OFF_FIELD for a body that was not standing anywhere (one waiting
# in the off-grid queue), which sends its loot straight to the haul screen.
signal enemy_defeated(enemy, cell)
signal player_hit(damage, blocked)    # a stacked enemy landed a hit this resolve
# A try at the current game was logged or taken back. `cost` is "turn" — the one
# thing a tick costs — or, from a save written before that was true, "shield" or
# "bonus". `undone` is true when it was reversed. The board animates off this, so
# it fires once per tick.
signal attempt_logged(cost: String, undone: bool)
signal run_lost()
signal run_won()
# A LOCATION WAS DEALT (docs/locations-design.md): the run's start, or a
# difficulty up. The page shows its popup off this.
signal location_changed(location_id: StringName)

# Shields granted when a game is SELECTED — the hits you get to not take at it
# (§3). A Traditional roguelike is the long haul, so it grants more.
const SHIELDS_PER_GAME: int = 3
const SHIELDS_TRADITIONAL: int = 5
# How many turns the board takes for one lost run (§3). One: the same beat the
# stack takes per turn of a reported game, so a try and a game are measured in the
# same unit and "how much did that cost me" is a question about the board rather
# than about two different currencies.
const ATTEMPT_TURNS: int = 1

# What the player's two ways of hurting an enemy are worth, in the damage unit
# `_damage_enemy` resolves. Both are 1: an enemy's Health is a count of goals it
# takes to put down (§7.2) and a bomb is worth exactly one of them. They are named
# rather than written as bare 1s because a status can now multiply them, so "how
# much is a goal worth" is a question with an answer somewhere.
const GOAL_HIT: int = 1
const BOMB_HIT: int = 1
# Brimstone Bombs: the Stun its rays lay on every body they cross outside the
# blast's centre (§4). The centre still takes BOMB_HIT.
const BRIMSTONE_STUN: int = 1

# What a goal hit that does NOT finish its body costs it instead: this many turns
# of Stun (§7.2). It replaced Staggered, which held the survivor for the rest of
# the game — one way of sitting a turn out rather than two, with one countdown.
# Two is roughly what the rest of a game used to buy.
const GOAL_HIT_STUN: int = 2

# The battlefield is a Mega-Man-Battle-Network-style grid: the player sits on the
# left, and following enemies occupy a grid_cols() x grid_rows() grid on the right.
# An enemy SPAWNS ON the grid, positioned so its RIGHTMOST cell sits on the back
# column (grid_cols()) — so a wide enemy's front edge starts closer to the player
# and reaches you in fewer games — in a RANDOM row among those with the clearest
# run at the player (enemies never change lanes ON THEIR OWN, so a row with
# bodies parked in it is a row it may never strike from — a PUSH is the one thing
# that moves a body sideways, see `push`). Each run you LOSE every enemy takes
# a turn, and each turn it either strikes — once ANY of its cells is in the front
# column (col 1) — or closes one column toward the player. A spawn with no room
# at the back SHOVES a lane forward (_shove_plan); only when every lane is packed
# does it wait OFF-GRID (offgrid_col()) and slide in as space frees.
#
# Each entry carries `row` (0-based, the TOP row of its footprint) and `col`
# (1-based, the LEFTMOST/frontmost column of its footprint): 1 = melee/front,
# grid_cols() = the back of the board, offgrid_col() = the off-grid holding queue
# (never attacks). An enemy is not a single cell — it covers its GoalEnemyData
# footprint (see `size` on the sheet), and every solid cell of that footprint has
# to be free for it to stand or move there. That is what makes a big enemy a WALL:
# a 2x3 L plugs lanes a 1x1 would otherwise slip through.
#
# The board is 4 x 4 by DEFAULT, not by definition: it grows a column and a row
# per DIFFICULTY TIER (RunDifficulty.grid_growth_for — 4x4 Low through 7x7
# Insane) and another per copy of Mine-r Construction owned (§7.3), so every
# dimension is asked for at the moment it is used rather than baked into a const.
#
# A bigger board is the counterweight to the amulet-pressure ladder below: the
# tier that makes the enemies heavier also gives you more ground to lose before
# they are on you, which is what stops "3 turns a game" from being an instant
# loss at the high tiers.
const BASE_GRID_COLS: int = 4     # distance columns (back at 4, melee at 1)
const BASE_GRID_ROWS: int = 4     # rows -> up to grid_rows() enemies abreast

# GOLD (§14) — what a defeated enemy is worth. A normal enemy pays 1 and a boss
# 3, which sets the whole economy's scale. Measured (tools/measure_run_gold.gd,
# spec §14.1): a run that answers every goal earns about 47 gold, 4.6 a game
# played; half of them, about 27 — against shop prices of 4 to 13.
const GOLD_PER_ENEMY: int = 1
const GOLD_PER_BOSS: int = 3

# Every source of board growth added up: the run's difficulty tier, plus each
# Mine-r Construction in the pack. Asked for in one place so the two can't drift.
func grid_growth() -> int:
	return RunDifficulty.current_grid_growth() + GameState.grid_growth()

# Distance columns on the board right now. Column 1 is melee, grid_cols() the
# back. Columns get the LENGTH-only growth on top of the square growth above:
# Philosophers Stone and Runic Dome buy distance without buying a lane, so the
# board gets deeper without the front line getting wider (§7.3).
#
# Both item counts come from ONE pack read (`GameState.grid_item_counts`), not one
# each through grid_growth() and grid_length_growth(): a read checks whether the
# pack moved, which hashes the whole inventory (38 µs at 13,015 relics), and the
# board asks its size for every cell it looks at (the test bot, 10 Dec 2026).
func grid_cols() -> int:
	var items: Vector2i = GameState.grid_item_counts()
	return BASE_GRID_COLS + RunDifficulty.current_grid_growth() + items.x + items.y

# Lanes on the board right now, 0-based rows 0..grid_rows() - 1. A Fracture adds
# a lane and no depth (docs/fracture-design.md §3): more bodies abreast at the
# front, none of them spawning any closer or further.
func grid_rows() -> int:
	return BASE_GRID_ROWS + grid_growth() + Fracture.extra_rows()

# The back column — where an enemy's rightmost cell lands when it spawns.
func spawn_col() -> int:
	return grid_cols()

# The off-grid holding queue, one step past the board's back edge. Anything at a
# column ABOVE grid_cols() is off the board, so a stale value from before the
# board grew still reads as off-grid (sync_grid_bounds re-parks it).
func offgrid_col() -> int:
	return grid_cols() + 1

# The board dimensions the stack's positions were last reconciled against, so a
# growth / loss of Mine-r Construction can tell which entries were parked
# off-grid under the OLD bounds. See sync_grid_bounds.
var _bounds_cols: int = BASE_GRID_COLS
var _bounds_rows: int = BASE_GRID_ROWS

# The bodies that walked on when the game in play was taken: the enemy the card
# advertised, and the second body beside it (§19.4). Instance handles, the advertised
# one first; empty when no game is in play.
#
# THERE IS NO SUCH THING AS "THIS GAME'S ENEMY" ANY MORE. This used to be a
# `current` pointer into the stack, held for the whole game and treated as the
# game's own: it could not be bombed or pushed, it had its own emphasised box at
# the top of the report checklist, and "did you beat the game" was the question
# that cleared it. Everything about that tie is gone. Enemies simply ARRIVE, and
# from the moment they land they are followers like every other body — bombable,
# pushable, and listed in the same checklist as the rest.
#
# What is left is the record of which bodies arrived with the game in play, which
# exists for exactly two jobs:
#
#   * SUPERSESSION. Choosing a game again before the last one is reported (which
#     is what Scramble is) takes the pair that arrived with the superseded game
#     back off the board — they were never played for. Without it the charge is a
#     spawn button: one press, one free body.
#   * SAYING WHAT LANDED. "⚠ Carcass walked on beside it" on a card, and the
#     text harness's one-line summary, both need to know what just walked on.
#
# Cleared the moment the game is REPORTED (beat_game). From then on those bodies
# are ordinary followers and nothing may reach back for them.
#
# IT IS NOT A FLAG FOR "A GAME IS IN PLAY" — use `game_in_play` for that. The two
# look interchangeable because choosing a game fills this list and reporting one
# empties it, but a BODY can leave the board without the game being handed in:
# a wand, a bomb, a mine, a goal ticked mid-game. Kill both arrivals and this
# list is empty while the game is still very much in play. That read cost the
# player the "Lost a run" button — see game_in_play.
var arrivals: Array[int] = []

# Whether a game has been chosen and not yet reported (§3). The game in play as a
# piece of RUN STATE, which is what the question "is a game in play" is actually
# about — set by choose_game, cleared by beat_game (escaping a game goes through
# the same report), by clear_amulet, and by reset.
#
# IT EXISTS BECAUSE `arrivals` WAS BEING ASKED THIS AND ANSWERING IT WRONG. The
# two agree right up until a body leaves the board some way other than the report
# — and clearing the board is a thing the player is actively encouraged to do.
# Magic Missile both of a node's bodies and `arrivals` empties, at
# which point can_log_attempt() said no game was in play, "Lost a run" went dead
# with no explanation, and the game could not be handed in. The board being empty
# is explicitly NOT a reason to refuse the tick (see log_attempt: a cleared stack
# simply has nothing to charge), so the gate had to stop being a fact about
# bodies and become a fact about the run.
var game_in_play: bool = false

# Undefeated enemies following the player (§2). Each entry:
#   {"instance": int, "enemy": GoalEnemyData, "health": int, "max_health": int,
#    "shield": int, "col": int, "row": int, "statuses": {id: stacks},
#    "timed_statuses": [ … ]}
# `max_health`, `shield` and `timed_statuses` were missing from this list until
# `BODY_KEYS` below was written and the two were compared — see the note there.
# `max_health` is what the body walked on with (§4.6), `shield` is the unspent
# pool (§13.4, a POOL rather than a reading of the Dexterity stacks), and
# `timed_statuses` are the stacks carrying a clock (potions-design §5.4).
# `instance` is a unique per-spawn handle so two games rolling the same enemy
# type stay distinct; bomb / stun / push / fulfil target by instance. THERE IS NO
# `stun` FIELD: losing a turn is the Stun STATUS like everything else (§13.2), and
# it lives in `statuses` with the rest. `health` is
# the remaining goal completions needed to defeat it (Alien Baby raises it, §8).
# `col` is the FRONT (leftmost) column of its footprint (1..grid_cols() on-grid,
# offgrid_col() off-grid) and `row` the TOP row of its footprint (0-based).
#
# ABILITIES (§7.6) hang several more keys off an entry, all optional and all
# defaulted by the readers, so a body from an older save is still a legal body:
#   "abilities"   the RUNTIME list — the sheet's, plus anything granted since
#                 (an Illusionist hands `illusion` to what it summons)
#   "turns"       turns this body has taken, so "on its first turn" has an answer
#   "phase"       0-based phase index for a multi-phase boss
#   "revives"     Undying charges left
#   "fades"       games left before Fading kills it (-1 = it isn't fading)
#   "hidden"      Invisibility, until it swings
#   "illusionist" the instance whose death takes this body with it
#   "stolen"      what Theft has taken and still owes back
#   "fleeing"     Theft has its haul and is running for the back edge
#   "tags"        tags granted at runtime (Necromancy's `undead`)
#   "corpse"      Restless Remains left this body lying where it fell: it neither
#                 moves nor swings, and it gets back up when the game is completed
#   "corpse_revive" WHEN it gets back up ("game_end"), off the ability's own
#                 `leave_corpse` op, so a later corpse on another clock does not
#                 need a second flag
#   "progress"    how far up a COUNTED goal this body has been ticked (§7.7).
#                 0 or absent on the 127 goals that are a plain tick box; on
#                 "Defeat 3 bugs" it is how many of the three have been reported.
#                 It lives ON THE BODY rather than in a per-game tally because
#                 the body itself is what persists: a goal can be answered across
#                 any number of later games (§2), and a counter that reset every
#                 time you walked to the next game would be a counter nobody
#                 could ever finish.
#   "rift"        the body walked on at a RIFT GAME (docs/rifts-design.md §6): it
#                 hits for RIFT_MULT times its damage and pays RIFT_MULT times the
#                 loot and chest points, for as long as it stands, wherever it
#                 follows you. Absent on every body that did not.
var stack: Array = []

# THE LIST ABOVE, AS SOMETHING THE GAME CAN CHECK.
#
# WHY THIS EXISTS. A body is a bare Dictionary, and until this const the only
# statement of what a body legally contains was the paragraph above it — a
# comment, which nothing verifies and which had therefore already drifted. It
# listed 16 keys where the code used 19, and the three it had lost (`max_health`,
# `shield`, `timed_statuses`) are not obscure: two of them are written by
# `_add_to_grid`, the one constructor every body on this board is born in, in this
# same file. Nobody did that on purpose. It is what happens when a contract cannot
# be checked — each of the three arrived with a feature that updated the code and
# not the paragraph, and nothing existed that could have noticed.
#
# THE BUG THIS CATCHES is a mistyped WRITE, which is silent in a way a mistyped
# read is not. Reads are almost all `entry.get("key", default)`, and rightly so:
# a body restored from an older save legitimately lacks the newer keys, so a
# missing one has to mean "the default". The cost of that is that
#
#     entry["revive"] = 2          # meant "revives"
#
# is not an error anywhere. It writes a key nothing reads, the real key keeps
# answering 0, and the symptom is an Undying enemy that dies on the first hit —
# a content bug, found in the ability system, three files from the typo.
#
# WHY A SET AND NOT A CLASS. A `BoardBody` class with typed fields would make the
# whole class of mistake a parse error, and it is the better destination. It is
# also 256 read sites plus both of the big test files, which read entries as
# dictionaries throughout — a branch of its own, not a change to make in passing.
# This gets most of the protection for a fraction of the risk, and it makes that
# later conversion mechanical rather than archaeological, because after this the
# list of what a body contains is enforced rather than remembered.
const BODY_KEYS := {
	"instance": true, "enemy": true, "health": true, "max_health": true,
	"shield": true, "col": true, "row": true, "statuses": true,
	"timed_statuses": true, "abilities": true, "turns": true, "phase": true,
	"revives": true, "fades": true, "hidden": true, "illusionist": true,
	"stolen": true, "fleeing": true, "tags": true,
	"corpse": true, "corpse_revive": true, "progress": true,
	"rift": true,
	# Poison's TRIGGER rows ticked against this body: {status id (String): true}.
	# Its combat side counts only once ticked (`set_triggered`, `enemy_combat`).
	"triggered": true,
}

# The keys every body has from birth. The rest are the ability fields (§7.6),
# which are optional by design — "all optional and all defaulted by the readers,
# so a body from an older save is still a legal body" — so their absence is legal
# and only their MISSPELLING is not.
const BODY_REQUIRED := ["instance", "enemy", "health", "max_health", "shield",
	"col", "row", "statuses"]

# Check one body against the two lists. Debug builds only: this runs on every
# spawn, every load and once per turn over the whole stack, and a shipped build
# has nothing to do with the answer — `OS.is_debug_build()` is true in the editor
# and in a headless GUT run, false in an exported game.
#
# It REPORTS rather than refuses. A body with a stray key is still a playable
# body, and a boot that halted over one would be worse than the bug; what was
# missing was anybody saying so. The message names the offending key, where the
# body was checked, and — the part that makes it actionable — the legal key it is
# one edit away from, since that is nearly always the answer.
func _check_body(entry: Dictionary, where: String) -> void:
	if not OS.is_debug_build():
		return
	for key in entry.keys():
		var k := String(key)
		if BODY_KEYS.has(k):
			continue
		var suggestion: String = _nearest_body_key(k)
		push_error("[GameLoop2] body at %s carries the unknown key '%s'%s — nothing reads it, and whatever should have been written is still at its default." % [
			where, k, ("; did you mean '%s'?" % suggestion) if suggestion != "" else ""])
	for req in BODY_REQUIRED:
		if not entry.has(req):
			push_error("[GameLoop2] body at %s is missing '%s', which every body has from birth." % [where, req])

# The legal key `typo` is closest to, or "" when nothing is close enough to be
# worth saying.
#
# THE THRESHOLD IS MEASURED, AND THE TWO FILTERS HAVE TO BE MEASURED TOGETHER.
# `String.similarity` is a bigram score. Across the bare key list the closest two
# DIFFERENT legal keys come is 0.714 — `health` and `max_health` — which argues
# for a high bar. But those two are already ruled out by the LENGTH GUARD below
# (six letters against ten), and once that guard is applied the worst any two
# legal keys score against each other is **0.286**. The bar only ever had to
# clear that.
#
# Set at 0.8 first, it was quietly missing real typos: a single substitution
# scores 0.500–0.800 (`fadez`/`fades` 0.750, `turms`/`turns` 0.500,
# `phose`/`phase` 0.500) and a transposition 0.600 (`healht`/`health`), so most
# of the mistakes worth catching fell under it while the margin above the real
# false-positive ceiling went unused. 0.4 sits between the two measured
# populations — 0.114 above the worst confusion, 0.100 below the weakest real
# typo — and catches every case in the sample, transpositions included.
#
# A wrong suggestion is cheap anyway: the message names the offending key and the
# site regardless, and the "did you mean" is a hint on top of a report that is
# already actionable.
func _nearest_body_key(typo: String) -> String:
	var best: String = ""
	var best_score: float = 0.4
	for k in BODY_KEYS.keys():
		var legal := String(k)
		# Off by more than one letter is a different word, not a slip — and this is
		# what keeps `health` from ever being offered for `max_health`.
		if absi(legal.length() - typo.length()) > 1:
			continue
		var score: float = legal.similarity(typo)
		if score >= best_score:
			best_score = score
			best = legal
	return best

# The whole board, checked at once. Called at the turn and game boundaries rather
# than at each of the ~49 sites that write to a body: a stray key written anywhere
# is still on the body when the turn ends, so one sweep of a stack that is never
# more than a handful of bodies catches every write site — including the ones that
# do not exist yet.
func _check_stack(where: String) -> void:
	if not OS.is_debug_build():
		return
	for entry in stack:
		if entry is Dictionary:
			_check_body(entry, where)

# THIS RUN'S DEAD, oldest first: [{"enemy": GoalEnemyData, "game": StringName}].
# Necromancy raises from it (§7.6) and the board's graveyard panel lists it. Every
# body that leaves the board dead is in here however it died — a goal, a bomb, a
# bigger enemy eating it — because "what has died" is a fact about the run and not
# a reward for how it happened.
var graveyard: Array = []

# EVERY GOAL THIS RUN HAS ANSWERED, oldest first:
# [{"kind": String, "text": String, "game": StringName}].
#
# The checklist beside the board is a list of what is still OWED — an answered row
# locks, sinks to the bottom, and then goes entirely when the game is handed in
# (_clear_game_record). That is right for the panel and wrong for the run: a
# player eight games deep has no way at all to see what they have actually done,
# and the honour system is exactly the game that ought to be able to show its
# working. So every confirm writes a line here as well, and it lasts the run.
#
# WHAT IT KEEPS IS WHAT THE ROW SAID — the finished sentence, not the live
# objective it was rendered from. The status behind it may have expired, the body
# may be off the board, the event goal is off the run the moment it is claimed:
# a record that had to look any of those up again would be a record that rots.
# `kind` is only what the panel tints and groups by; `game` is where it was done.
#
# Written by ReportChecklist (record_completed_goal) at the moment a row resolves,
# because that is the one place every kind of row passes through.
var completed_goals: Array = []

# Bodies Undying owes the board, paid at the START of the next game (§7.6). Each
# is {"enemy": GoalEnemyData, "phase": int, "revives": int, "statuses": {}} — a
# body that died this game does not come back inside it.
var pending_revivals: Array = []

# TILE EFFECTS on the board (§17), as Vector2i(col, row) -> {"id": StringName,
# "games": int}. `games` is how many more games this one survives, counted down
# once per game RESOLVED (see beat_game) — not per turn, because how many turns a
# game buys is read off the distance to the Amulet (§7.4) and a tile measured in
# turns would be worth three times as much out in the wilds as it is on the
# doorstep. 0 games left is a tile that has gone out; a tile authored with no
# decay at all never counts down.
#
# Keyed by CELL rather than held on the entry standing there, because that is the
# whole difference between a tile effect and a status: a status rides the body and
# goes where it goes, a tile effect stays where it was put and bites whatever
# walks in next.
var tiles: Dictionary = {}

# THE TILE ON TOP (Glass, the owner, 6 Dec 2026: "it should work on top of both
# ice and fire"), the same shape as `tiles`. A tile whose sheet `Layer` is `Top`
# (TileEffectData.is_top) lies OVER the ground rather than replacing it: shards
# on a burning or frozen square, both of them biting. So a cell holds at most one
# ground tile (`tiles`, where Fire, Web and Ice replace or cancel each other as
# they always did) and one top tile (here), and every trigger fires the ground's
# list first and then the top's (`_fire_cell_triggers`). `tile_at` is still the
# GROUND's: a caller asking "is this square on fire" means the ground.
var tiles_top: Dictionary = {}

# UNITS on the board (§17), as Vector2i(col, row) -> {"id": StringName,
# "health": int}. A unit is a body of the PLAYER's — the Landmine is the whole
# roster today — and it layers ON TOP of a tile effect rather than competing with
# one for the cell. It does not block an enemy: a body walks into the cell and the
# unit reacts, which for the mine means going off — unless the unit says it
# BLOCKS (the poops), and then it is a wall the stack has to break.
var units: Dictionary = {}

# THE LOCATION THE RUN IS STANDING IN (docs/locations-design.md). Dealt a Low one
# at the start and a new one at every difficulty up; nobody chooses it. Kept here
# rather than on GameState because what it does lands on this board.
#   location_id     the LocationData id, or &"" (an empty roster, or a test)
#   location_tier   the tier it was dealt FOR — a difficulty up is "the tier is
#                   higher than this". -2 is a save from before locations: it
#                   adopts the run's tier at the next check rather than dealing
#                   one on the spot.
#   location_uses   how many times each of its actions has been taken, by index
var location_id: StringName = &""
var location_tier: int = -1
var location_uses: Array = []
# Dealt by a DIFFICULTY UP and not yet opened: the page's location chip glows off
# this until the player clicks it (the owner, 22 Nov 2026), and opening the
# location clears it. The run's first location is never flagged: the entrance
# screen previews it instead (StartPicker). Saved, so a location dealt by the
# spawn that ended a session still glows when the run is picked up again.
var location_unseen: bool = false
# Dealt, and its "when entered" not yet run: a location's ARRIVE effects wait for
# the next game the player picks (the owner, 23 Oct 2026), so a difficulty up
# that lands mid-game never drops bodies into a game already being played, and
# the run's first location arrives with its first game rather than onto an empty
# board before it. Cashed once, by `_land_location_arrival`.
var location_arrival_due: bool = false

# Games removed from the pool by Bash (§4) — destroyed outright, never offered
# again this run. The overworld consults is_bashed() when drawing games.
var bashed: Array[StringName] = []

# Games PASTED over a map node by Transmute (§4), as node id -> replacement id.
# The node keeps its place on the graph — its routes to the Amulet are unchanged
# — but it now plays a different game, for the rest of the run. Keyed by the
# node, so a transmute sticks to the SPOT rather than to one offering.
var transmuted: Dictionary = {}

# THE FLOOR (§8.2). Cell -> the loot a defeated body left where it fell:
#   {"loot": {type, id, …}, "boss": bool}
#
# The loop owns WHERE a piece is, because the loop is the thing that walks bodies
# over it — a body stepping onto a cell shoves the piece out of the way
# (_displace_drop), and with nowhere left to shove it the piece goes OFF FIELD and
# is banked for the screen the game ends on. The loop does not own what a piece
# IS: the entry is rolled by the overworld through `GameState.roll_loot_entry` and
# stored here whole, which is what keeps this file scene-free and the save
# JSON-safe.
var drops: Dictionary = {}

# Where a piece goes when the board has no room left for it: not a cell, and not
# lost either — the overworld sweeps these onto the haul screen (§18).
const OFF_FIELD := Vector2i(-1, -1)

# --- THE CHEST THE REPORT OWES (§8.2) --------------------------------------
#
# Relics are not on the floor any more. A defeated body pays LOOT where it fell
# and banks CHEST POINTS here, and the points are spent in one go on the screen
# the game ends on — so the run's relic income scales with the whole evening's
# fighting rather than arriving one Small chest at a time.
#
# WHAT A BODY IS WORTH is its own authored difficulty, not the tier the run has
# climbed to: Low 1, Medium 2, High 3, Insane 4 (`chest_points_for`). A Low enemy
# in an Insane run is still a Low enemy, and paying for the run's progress rather
# than for the thing you actually fought would make the reward stop describing the
# fight.
#
# Bosses are NOT in this pool. A boss has its own chest and always did (§7.1, and
# There's Options buys points on it), so it banks one of its own below — otherwise
# the boss round would pay for the boss twice and the ladder would swallow the
# relic that only a boss drops.

# Chest points from NON-BOSS bodies defeated since the last report. Spent, with
# the base point a win is worth, by `claim_chests`.
var chest_points: int = 0

# WHO PAID THOSE POINTS, oldest first: one {enemy, points} row per non-boss body
# banked since the last report. The sum is `chest_points` and is kept in step with
# it — both are filled in `_defeat` and both are emptied by `claim_chests`.
#
# It exists for the haul screen, which shows the player the arithmetic behind the
# chest they were handed (PostCombatScreen's chest_reason): a row of the faces
# that fell with what each was worth. That breakdown has to be the REAL one, and
# `res["defeats"]` is not it — a body killed by a mine during a lost run is
# defeated inside `attempt_turn`, so it lands in the ATTEMPT's result and never
# appears in the report's, while its points sit in the pool all the same. A
# screen that reconstructed the sum from the report's defeats would quietly
# under-count exactly the bodies the player is proudest of.
var chest_point_sources: Array = []

# One entry per BOSS chest banked since the last report, each the point value that
# boss's chest is worth (1, plus There's Options). A list rather than a sum
# because two bosses are two chests, and folding them together would quietly
# promote a pair of Small ones into a Large.
var boss_chests: Array = []

# The point value one defeated body adds to the pool, off its own difficulty.
# Low 1 / Medium 2 / High 3 / Insane 4 — the enum is 0-based, so it is the tier
# plus one. A boss adds nothing here; see `boss_chests`.
func chest_points_for(enemy: GoalEnemyData) -> int:
	if enemy == null or enemy.is_boss():
		return 0
	return clampi(int(enemy.difficulty), 0, GoalEnemyData.Difficulty.INSANE) + 1

# What the report owes, as one {points, boss} row per chest, and the pool emptied.
#
# `beaten` is the gate the kill pool sits behind, and only the kill pool: the
# relics a game's fighting earned are paid for BEATING it, so a report that missed
# the goal or walked away banks nothing from the bodies — the loot they already
# dropped on the floor is what a lost evening keeps (§8.2). A BOSS chest is paid
# either way, because it was never a reward for the game: it is the thing that
# boss drops, and it dropped the moment the boss fell.
#
# THE WIN IS WORTH A POINT ON ITS OWN — one Small chest for a game beaten with
# nothing standing on the board — and every body defeated makes that same chest
# bigger, up the ladder and into a second one past Huge (`Data.chest_reward_sizes`
# does the spending). Returns [] when there is nothing to pay.
#
# `boss` rides each row because the two chests are not rolled out of the same
# pool: a boss relic is a thing only a boss drops (§7.1) and has no rarity ladder
# to walk, so the caller has to know which chest it is filling.
# The breakdown behind the kill pool, as {enemy, points} rows oldest first — what
# the haul screen shows the player instead of asserting a chest size at them. Read
# BEFORE claim_chests, which empties it along with the pool it explains.
func chest_point_breakdown() -> Array:
	return chest_point_sources.duplicate()

# WHAT BEATING THE GAME WOULD PAY RIGHT NOW (the owner, 18 Nov 2026: "a visual
# indicator at the bottom of the grid that shows what the reward will be"): the
# chest sizes `claim_chests(true)` would hand over, plus one row per boss chest,
# and the loot lying on the board. Reads, never spends — the same arithmetic as
# claim_chests, so the board and the haul can never disagree.
func reward_preview() -> Dictionary:
	var base: int = 1 + GameState.base_chest_bonus()
	if RunGraph.is_rift_game(GameState.current_game_id):
		base *= RIFT_MULT
	var loot: Array = []
	for cell in drops:
		var held = drops[cell]
		if held is Dictionary and (held as Dictionary).get("loot") is Dictionary:
			loot.append((held as Dictionary)["loot"])
	return {"chests": Data.chest_reward_sizes(base + chest_points),
		"boss_chests": boss_chests.size(), "loot": loot}

func claim_chests(beaten: bool) -> Array:
	var out: Array = []
	if beaten:
		# THE WIN'S OWN POINT doubles on a rift game (docs/rifts-design.md §6); the
		# bodies' points were already doubled as each rift body fell.
		# Mom's Key raises that point before the rift doubles it, the way There's
		# Options raises a boss chest before a rift body's multiplier does.
		var base: int = 1 + GameState.base_chest_bonus()
		if RunGraph.is_rift_game(GameState.current_game_id):
			base *= RIFT_MULT
		out.append({"points": base + chest_points, "boss": false})
	for points in boss_chests:
		out.append({"points": int(points), "boss": true})
	chest_points = 0
	# Emptied with the pool it explains — a breakdown that outlived its points
	# would show the next report the faces that paid for the last one.
	chest_point_sources.clear()
	boss_chests.clear()
	return out

var run_over: bool = false
var won: bool = false
var defeated_count: int = 0
var games_beaten: int = 0

# --- what the player has already ANSWERED FOR, this game (§2.1) -------------
#
# A goal ticked on the checklist is confirmed and resolves ON THE SPOT now: the
# enemy takes its hit while you are still playing, its loot lands on the board,
# a reward is paid the moment it is earned. That is the whole change — the report
# used to be the only moment anything could happen, which meant a kill you had
# already made sat there unpaid for the rest of the evening.
#
# It leaves the report with a bookkeeping job, and these four are it. Everything
# here is scoped to ONE GAME and cleared when the next is chosen or this one is
# handed in, because every question they answer is "what happened during THIS
# game".

# Bodies whose goal was met mid-game, instance -> true. A survivor among them is
# ENGAGED: it holds its fire for every turn of the report, exactly as one cleared
# at the report would (see beat_game step 2). Defeated ones stay in the record —
# harmless, and cheaper than pruning.
var cleared_this_game: Dictionary = {}

# The same for bodies cleared the OTHER way (§13, Burn's `instead`). Engagement,
# yes; a completed goal, no — the enemy's own condition was never set.
var instead_this_game: Dictionary = {}

# --- what this game has answered for, counted and remembered (§2.1) ---------

# Player-side objectives already claimed this game, status id -> true. A `demand`
# bites at the report for every game it went unanswered, and it must not bill a
# player who answered it an hour ago (_resolve_status_demands).
var answered_this_game: Dictionary = {}

# How many goals were actually MET mid-game. The player's clauses tick once for a
# game in which any goal was completed (_tick_player_clauses), and "any" has to
# include the ones already resolved.
var goals_met_this_game: int = 0

# How many bodies were DEFEATED during this game — the count that waives the
# end-of-game +1, an escape's included (end_of_game_price, §19.5). It is a count of KILLS, not of goals: a body that
# took its goal hit and lived is not on it, and a body finished off by a mine or a
# bottle is. What it deliberately does NOT count is a BOMB, which takes the body
# off the board through `_take_off_board` without ever reaching `_defeat` — buying
# a goal away must not also buy the door out of the game.
var defeated_this_game: int = 0

# Bodies DEFEATED this game, instance -> the entry they were, so their optional
# bonus objectives can still be claimed afterwards. The report always resolved
# bonuses BEFORE goals for this reason ("an enemy you failed can still pay its
# bonus"); with the goal resolving the moment it is ticked, the order is the
# player's rather than the code's, and killing a body first must not silently
# forfeit the bonus you had already earned off it.
var _ghosts: Dictionary = {}

# --- the checklist's ledger: rows answered, bonuses armed, goals claimed -----
#
# What the report screen has already resolved, kept HERE rather than on the
# checklist because the checklist is rebuilt on every repaint and a tick the
# player cannot take back must not be something a repaint can lose. The five
# small readers below it are the only way anything else touches these.

# Checklist rows answered mid-game that the four records above have no room for:
# an enemy BONUS claimed, a CURSE followed, the character's LEVEL-UP taken. Keys
# are the checklist's own ("bonus:12:burn", "curse:0", "levelup"), because this is
# the one thing the loop stores purely so a row can be drawn already-answered — it
# does no work of its own with them.
#
# It lives here rather than on the checklist for the reason all of the above does:
# the checklist is rebuilt whenever the page repaints, and a tick the player can
# never take back must not be something a repaint can lose. It rides the save for
# the same reason.
var answered_rows: Dictionary = {}

# BONUS ROWS THE PLAYER HAS TICKED BUT THAT HAVE NOT PAID YET, as "instance:status"
# -> true. The checklist's optional objectives hang off a BODY, and a body's own
# row is the thing that says the body is done — so a bonus is *armed* by ticking
# it and *claimed* when the enemy it belongs to is cleared, rather than paying out
# the instant it is clicked.
#
# WHY THIS IS A HOLDING PEN RATHER THAN A CLAIM. A bonus is earned by something you
# did in the real game, and the enemy's own row is where you say the enemy is
# finished with. Paying the bonus first meant a player could bank every optional
# reward on the board and then never tick a single enemy — and it meant the two
# halves of one body resolved at two different moments, which is what made the
# checklist read as a flat list of unrelated boxes.
#
# It is ARMED rather than answered, so it is takeable back: an armed row has done
# nothing yet, and unticking it simply disarms it. `answered_rows` is the opposite
# — that is what a row that has RESOLVED is remembered by, and those never come
# back. Cleared with the rest of the per-game record, and saved for the reason
# `answered_rows` is: a repaint must not lose a tick, and neither must a reload.
var armed_bonuses: Dictionary = {}

# THE WINNING-RUN ROWS THE PLAYER HAS TICKED, as the checklist's own row key ->
# true. `armed_bonuses` for the other half of the list that arms instead of
# resolving: the player's standing status goals (§13) and the character's
# level-up, which since the winning-run rework wait for the report exactly as a
# bonus waits for the body it hangs off.
#
# WHY THEY WAIT. What those rows ask for is not settled by the hour spent at the
# game — "when beating a game, beat every boss without getting hit" is a claim
# about the run that WINS, and the moment there is an answer to it is the moment
# the game is handed in. So the box goes on and off freely while you play, like an enemy's bonus box,
# and the report is what cashes it (_resolve_status_claims, and the `leveled`
# branch in Overworld2's report). There is no confirm on one and nothing to take
# back: an armed row has done nothing yet.
#
# Saved, and cleared with the rest of the per-game record, for `armed_bonuses`'
# reasons — a repaint must not lose a tick, and neither must a reload.
var armed_rows: Dictionary = {}

# FREEZE'S EVERY-GAME ROWS THE PLAYER HAS TICKED (the owner, 29 Nov 2026), as
# "<instance>:<status id>" -> true. Armed like a bonus — the box goes on and off
# freely while you play — but cashed by the REPORT rather than by the body being
# cleared: "you didn't freeze or lock anything this game" has its answer when the
# game is handed in (_pay_every_game_rows). And while one is armed, a body whose
# goal is beaten freezes where it stood instead of coming off the board
# (_freeze_remains). Saved, and cleared with the rest of the per-game record.
var armed_every_game: Dictionary = {}

# The bodies frozen THIS GAME, instance -> true: what unticking the row that
# froze one takes back (disarm_every_game). Cleared with the per-game record, so
# a body frozen last game stays ice whatever is ticked now.
var frozen_this_game: Dictionary = {}

# EVENT GOALS CLAIMED THIS GAME, as the handful of display fields their row is
# drawn from: [{condition, effects_text, event}, …].
#
# Claiming an event goal takes it off the run (GameState.claim_event_goal) — it is
# met, and it is done — which used to take its checklist row with it on the next
# repaint. Every other answered row stays on the list, ticked, so the player can
# see what they have already dealt with; an event goal vanishing was the one row
# that left the player wondering whether they had imagined ticking it. So the
# LOOP remembers what it looked like, for exactly as long as the game lasts.
#
# The display fields rather than the goal itself: nothing here is ever paid out
# again, so what is kept is what a row needs to be drawn and nothing that could be
# mistaken for live state.
var claimed_event_goals: Array = []

# The entry a body defeated THIS GAME used to be, or {} — what a checklist row
# about it still reads (§2.1). Only for the game in play: the record goes when the
# game is handed in.
func ghost_for(instance: int) -> Dictionary:
	var held = _ghosts.get(instance)
	return held if held is Dictionary else {}

# Has this checklist row already been answered this game? Keys are the caller's.
func row_answered(key: String) -> bool:
	return answered_rows.has(key)

# Record one, once it has actually resolved.
func mark_row_answered(key: String) -> void:
	answered_rows[key] = true

# HOW A SETTLED-AT-THE-END ROW NAMES THE MOMENT IT WAS SETTLED, in one place.
#
# The checklist's section header, the status ledger line and the level-up ledger
# line all said "On a winning run" as three separate literals. They are one fact
# — these rows are answered by BEATING A GAME — and the wording is now the
# player-facing translation of it, so it is a const that all three read rather
# than three strings that can drift into three different claims.
#
# "run" was the word before, and it was doing two jobs: the run you WIN (this
# one) and the run you happen to be playing when you do a goal (an enemy-side
# status clause, which can be any run at all). Naming the first one after the
# thing that actually settles it is what keeps them apart.
const BEATING_A_GAME := "When beating a game"

# Write one answered row into the run's ledger (see `completed_goals`). Called as
# a row RESOLVES, so it records the thing that happened rather than a tick that
# might still be taken back — there are no take-backs on this list, and the one
# thing that does undo a resolution (a turn's snapshot) carries the ledger with it.
#
# `text` is the row's own finished sentence. Blank text records nothing: a line
# with no words in it is a line the panel cannot say anything with.
#
# `key` and `label`, when given, ALSO put the goal on the game's lifetime record
# (GameStats.record_goal) — the kinds enemy_log and levelup_log do not already
# cover: weapons, statuses, bonuses, events and curses. `key` is what makes two
# completions the same goal; `label` is how the game's Collection page names it.
func record_completed_goal(kind: String, text: String, key: String = "",
		label: String = "") -> void:
	if text.strip_edges() == "":
		return
	completed_goals.append({
		"kind": kind,
		"text": text,
		"game": GameState.current_game_id,
	})
	if key != "" and GameState.current_game_id != &"":
		GameStats.record_goal(GameState.current_game_id, kind, key,
			label if label != "" else text)

# --- the attempt tracker's state (§3) ---------------------------------------
#
# Its VERBS are further down, under `a lost run: the turn it buys`.

# The attempt tracker for the game currently being played (§3). One entry per try
# the player has logged, in order, holding what that try spent: "shield", "bonus"
# or "turn". The list is the undo record — a mistaken tick gives back exactly what
# it took — and its size is the attempt count. Cleared when a new game is chosen.
var attempt_costs: Array = []

# Gold each logged try minted on its way through, parallel to `attempt_costs`.
# Kept for a save written when a try could cost Health directly and Piggy Bank
# paid on it; nothing mints into it now (a turn's winnings are inside the
# snapshot the undo restores wholesale), and undo_attempt still hands back what
# an OLD save recorded here.
#
# A parallel LIST rather than one "last payout" int, because the undo is a stack:
# a player can untick three tries in a row, and each has to give back its own
# winnings rather than the most recent one's.
var _attempt_payouts: Array[int] = []

# What a try that cost the board a TURN is taken back to, parallel to
# `attempt_costs` — {} for a try that merely spent a shield (that one is undone
# by handing the shield back). See _run_snapshot for what one holds and why an
# enemy turn needs one at all.
#
# RUNTIME ONLY, deliberately: a snapshot names ItemData by reference and is a
# whole second copy of the board, and neither belongs in a save file — a save is
# a place the run is resumed from, not a place its undo history lives. So a run
# reloaded mid-game cannot take back a turn it wasn't there for, which
# can_undo_attempt says out loud and the button reads off (Overworld2).
var _attempt_snapshots: Array = []

# The turn a lost run just cost the player, in the same shape beat_game's result
# carries it ({attacks, turn_frames, damage_taken, blocked, …}) — because it IS
# one of those turns, and the board replays it with the same animate_resolve the
# end of a game uses. {} until a try has cost one.
var last_attempt_turn: Dictionary = {}

# THE ESCAPE GATE (§3.2): true once an enemy's attack has taken HEALTH off the
# player during the game in play. Set by _take_hit on the one source that counts
# (a swing, not a status's bill and not an event's price), and cleared when a game
# is chosen and when one is reported — it is a fact about the game you are in.
#
# It is what the Escape button waits for. A lost run hands the board a turn, the
# turn swings, a shield stops the first swings outright — so the moment this goes
# true is the moment the game has actually started costing you something no
# resource of yours could absorb, which is the moment walking away stops being a
# discount and starts being the point.
var hurt_this_game: bool = false

# THE GAME'S XP WHEN IT WAS PICKED (game ranks, docs/games-first-redesign.md
# §20.4): {"game": id, "xp": int}. The end-of-game screen fills the rank bar from
# here to where the game's XP ends up, so a goal ticked mid-game — whose XP landed
# the moment it was ticked — still shows as this game's. Saved with the run, so a
# reload mid-game fills from the right place.
var rank_start: Dictionary = {}

# WHAT THE LAST SWING HIT, for the board to show (§12): {label, strikes:
# [{cells, instances}]}, one strike per entry in the order they landed — a
# Lightning Ring's random strikes are numbered on the board by it. Set by a weapon
# swing and by a Brimstone blast; cleared the moment the board moves on its own (a
# lost run's turn, a game chosen or reported), so it never describes a board that
# has since changed under it. Runtime only — it is a picture, not a fact of the run.
var last_strike: Dictionary = {}

func set_last_strike(label: String, strikes: Array) -> void:
	last_strike = {"label": label, "strikes": strikes}

func note_strike(cells: Array, instances: Array, label: String) -> void:
	set_last_strike(label, [{"cells": cells.duplicate(), "instances": instances.duplicate()}])

# THE LOST-RUN SPAWN (§3.2). Every lost run has a chance to stand one body up at
# the back column, rolled from the game in play's type at the run's tier — and the
# chance CLIMBS with each lost run that stood nothing up: 25%, 50%, 75%, then
# certain. A spawn drops it back to the bottom, and so does the end of the game
# (`_clear_attempts`). So a long bad evening averages about one body per two lost
# runs at 0 Luck, never one per run. THE FIRST LOST RUN IS NOT FREE: it used to
# start at 0%, which left Luck nothing to do on the most common lost run there
# is, a game's first. Starting at 25% is what gives every point of Luck work on
# every lost run. `lost_run_spawn_step` is the
# rung, 0-based. LUCK lowers each rung's odds the way it lowers every bad roll
# (see `_roll_lost_run_spawn`); the ladder itself is the chance at 0 Luck.
const LOST_RUN_SPAWN_CHANCES: Array = [0.25, 0.5, 0.75, 1.0]
var lost_run_spawn_step: int = 0
# The ladder in force — LOST_RUN_SPAWN_CHANCES, put back by every reset(). A suite
# whose subject is something else a lost run does sets it to [0.0] in before_each,
# the way test_overworld2 disarms the board, so a random body cannot walk into a
# test about Health or shields.
var lost_run_spawn_ladder: Array = LOST_RUN_SPAWN_CHANCES.duplicate()

# Summary of the most recent beat_game(), for the log / HUD / tests. Rebuilt each
# resolve; see beat_game for its shape.
var last_result: Dictionary = {}

var _next_instance: int = 1

# ---------------------------------------------------------------------------

func _ready() -> void:
	# The board's size is a function of the inventory (Mine-r Construction), so
	# every pickup and loss is a chance for it to have changed shape under the
	# bodies standing on it. The OTHER source of growth — the difficulty tier —
	# moves when games_played does, and the overworld calls sync_grid_bounds
	# itself at that moment (see Overworld2.report) because it also has a banner
	# to raise about it.
	GameState.inventory_changed.connect(sync_grid_bounds)
	# DEATH, from wherever it comes. The loop used to check for it at the two
	# places it knew about — a lost try paid in Health, and an enemy's hit — which
	# left every other way to spend Health unable to end the run: reaching into
	# Scrap Ooze on 1 Health, one dip too many in Abyssal Baths, the Blood
	# Donation Machine's lever. Those all go through EffectSystem, which moves the
	# number and says nothing, so the player was left standing at 0 Health with
	# the run carrying on around them.
	GameState.hp_changed.connect(_on_hp_changed)
	# …and the Shields, since a run at 0 Health is alive only while it holds one
	# (GameState.out_of_health). An event that spends the last Shield at 0 Health
	# moves no Health at all, so the Health signal alone would never notice.
	GameState.stats_changed.connect(func(): _check_death.call_deferred())

func reset() -> void:
	arrivals.clear()
	_crashes.clear()
	_sat_out_stunned.clear()
	game_in_play = false
	stack.clear()
	graveyard.clear()
	# The ledger is the RUN's, not the game's, so it is dropped here and nowhere
	# else — _clear_game_record deliberately leaves it alone.
	completed_goals.clear()
	pending_revivals.clear()
	tiles.clear()
	tiles_top.clear()
	units.clear()
	drops.clear()
	location_id = &""
	location_tier = -1
	location_uses = []
	location_unseen = false
	location_arrival_due = false
	chest_points = 0
	chest_point_sources.clear()
	boss_chests.clear()
	_clear_attempts()
	_clear_game_record()
	last_attempt_turn = {}
	hurt_this_game = false
	rank_start = {}
	lost_run_spawn_ladder = LOST_RUN_SPAWN_CHANCES.duplicate()
	bashed.clear()
	transmuted.clear()
	run_over = false
	won = false
	defeated_count = 0
	games_beaten = 0
	last_result = {}
	_next_instance = 1
	_bounds_cols = grid_cols()
	_bounds_rows = grid_rows()
	loop_changed.emit()

# Re-seat the stack after the board changed size (Mine-r Construction gained or
# lost, §7.3). Anything that was waiting OFF-grid under the old bounds, and
# anything whose footprint no longer stands on a legal, unoccupied square (a
# shrink can pull the ground out from under a body), is parked in the queue and
# then walked back on the normal way — through _admit_offgrid, so it picks a
# lane by the same clearest-run rule a fresh spawn does rather than landing
# wherever its stale coordinates happened to point.
#
# Idempotent: with the board unchanged this returns before touching anything,
# so it is safe to hang off `inventory_changed` (which fires for every pickup).
func sync_grid_bounds() -> void:
	var cols: int = grid_cols()
	var rows: int = grid_rows()
	if cols == _bounds_cols and rows == _bounds_rows:
		return
	var was_offgrid_from: int = _bounds_cols
	_bounds_cols = cols
	_bounds_rows = rows
	# The furniture goes with the ground it was on: a board that shrank loses the
	# tile effects and units standing off its new edge (§17), the same way it
	# loses the bodies.
	_prune_offboard_cells()
	_reseat_stack(was_offgrid_from)
	loop_changed.emit()

# Park every body that is no longer standing on legal, unoccupied ground and walk
# the queue back on. Shared by the two things that can pull the floor out from
# under the stack without moving anything itself: the board changing SIZE
# (sync_grid_bounds above) and a body changing SHAPE (reroll_enemies, where a 1x1
# can come back as a 2x2). `was_offgrid_from` is the old off-grid threshold, which
# only the size change has; a shape change passes the current one.
func _reseat_stack(was_offgrid_from: int = -1) -> void:
	var threshold: int = was_offgrid_from if was_offgrid_from >= 0 else _bounds_cols
	for entry in stack:
		var col: int = int(entry.get("col", offgrid_col()))
		if col > threshold or col > grid_cols() or not fits_at(
				entry.get("enemy"), int(entry.get("row", 0)), col,
				int(entry.get("instance", 0))):
			entry["col"] = offgrid_col()
			entry["row"] = 0
	_admit_offgrid()

# Full run start for the games-first loop: wipes run state, sets the PLAYER
# (docs/players-design.md), applies the chosen character's 2.0 loadout (Health,
# gold, starting loot), and clears the enemy stack. The single entry point a
# menu / new-run flow calls to begin a 2.0 run.
func start_run(character: CharacterData, player_id: StringName = Data.BASIC_PLAYER) -> void:
	GameState.reset_run()
	# The player first: its mechanics are switched on before the character's
	# starting loot is handed over (Hunger starts full; a starting weapon is not
	# rolled either way — docs/players-design.md §5).
	GameState.player_id = player_id if Data.get_player(player_id) != null else Data.BASIC_PLAYER
	HungerSystem.begin_run()
	GameState.apply_character2(character)
	# The level this run is played at: the PLAYER's remembered pick, which
	# GameStats already holds to what they have unlocked (docs/fracture-design.md
	# §4, the ladder per player since docs/players-design.md §2). A custom run may
	# use any level unlocked in ordinary runs, so the same pick serves both.
	GameState.fracture = GameStats.player_fracture_pick(GameState.player_id)
	# What a Donation Machine has unlocked, as of now (§14.6): this run's gold
	# counts from the next one.
	GameState.donation_best = GameStats.donation_best()
	# A test profile's machine has paid out its top tier (Settings.unlock_everything).
	if Settings.unlock_everything:
		GameState.donation_best = maxi(GameState.donation_best, int(ShopSystem.DONATION_TIERS[0][0]))
	# The speedrun clock back to zero. Here rather than in the overworld because
	# this is the one door into a fresh run, and a clock that kept the last run's
	# splits would be wrong from its first frame.
	RunTimer.begin_run()
	# A look worn as Random is rolled again for every run (docs/customization.md).
	Cosmetics.roll_random()
	reset()
	# THE RUN'S FIRST FLOOR (docs/locations-design.md §2): a Low location, dealt
	# here so the board the opening game walks onto is already the location's.
	_location_if_due()

# --- save / load ----------------------------------------------------------
#
# The loop's whole state as plain JSON-safe data, and back again. Enemies are
# stored by id plus which pool they came from (a goal-enemy and a boss can share
# neither catalog nor lookup), and everything else is already ints/strings. Written
# and read by SaveSystem — nothing else should be reaching in here.

func serialize() -> Dictionary:
	var stacked: Array = []
	for entry in stack:
		stacked.append(_serialize_entry(entry))
	var bashed_ids: Array = []
	for gid in bashed:
		bashed_ids.append(String(gid))
	return {
		# What arrived with the game in play are bodies in `stack` (§7.2), so they
		# are written as HANDLES rather than as second copies of themselves — two
		# copies is how a load ends up with the same enemy standing on the board
		# twice. A Scramble taken after a reload then still supersedes everything
		# that arrived together instead of leaving the second one behind (§19.4).
		"arrivals": arrivals.duplicate(),
		# Whether that game has been handed in, which `arrivals` cannot be read for
		# (see game_in_play) — a save taken on a board the player has just cleared
		# would otherwise come back with the game silently over.
		"game_in_play": game_in_play,
		# Read by OLDER builds, which want the advertised body under its old names.
		# A current build prefers `arrivals` and only falls back to these (see
		# restore), but writing them keeps a save readable by the build before this
		# one — including "current" as a whole entry, which is what the build before
		# THAT wrote when the body waited off the board instead of standing on it.
		"current_instance": int(arrival().get("instance", 0)),
		"current": _serialize_entry(arrival()),
		"current_escort": second_body_instance(),
		"stack": stacked,
		# The board's FURNITURE (§17), written as flat lists rather than as the
		# Vector2i-keyed dictionaries they are at runtime: the save goes through
		# JSON, which has no key type but string, and a "(2, 1)" key parsed back
		# out is a string-munging bug waiting to happen. Absent from an older save,
		# which restores as a board with nothing on the ground — correct, since
		# there was nothing to put there.
		"tiles": _serialize_cells(tiles, "games"),
		# The tile on top (Glass). Absent from an older save: nothing was on top.
		"tiles_top": _serialize_cells(tiles_top, "games"),
		# THE LOCATION (docs/locations-design.md): which, for what tier, and how much
		# of its actions is spent. Absent from an older save, which comes back with
		# no location and adopts the run's tier (location_tier -2, see restore).
		"location_id": String(location_id),
		"location_tier": location_tier,
		"location_uses": location_uses.duplicate(),
		"location_unseen": location_unseen,
		"location_arrival_due": location_arrival_due,
		"units": _serialize_cells(units, "health"),
		"drops": _serialize_drops(),
		# The chest the report owes (§8.2) — banked at the kill and paid at the
		# report, so a run saved mid-game must come back still owing it.
		"chest_points": chest_points,
		# …and WHO paid them, as ids — the rows hold GoalEnemyData, which a save
		# file cannot. Rehydrated on load; a row whose enemy has since left the
		# sheet is dropped there rather than here (see the restore).
		"chest_point_sources": _serialize_chest_sources(),
		"boss_chests": boss_chests.duplicate(),
		"bashed": bashed_ids,
		"transmuted": _transmuted_ids(),
		"run_over": run_over,
		"won": won,
		"defeated_count": defeated_count,
		"games_beaten": games_beaten,
		"attempt_costs": attempt_costs.duplicate(),
		"attempt_payouts": _attempt_payouts.duplicate(),
		"hurt_this_game": hurt_this_game,
		"rank_start": rank_start.duplicate(),
		"lost_run_spawn_step": lost_run_spawn_step,
		# What the game in play has already been answered for (§2.1). Saved with
		# the tracker and for the same reason: a run reloaded mid-game must not
		# offer a goal the player already resolved, nor bill a demand they paid.
		# JSON has no int keys, so the instance sets go as lists.
		"cleared_this_game": cleared_this_game.keys(),
		"instead_this_game": instead_this_game.keys(),
		"answered_this_game": _string_keys(answered_this_game),
		"goals_met_this_game": goals_met_this_game,
		"defeated_this_game": defeated_this_game,
		"answered_rows": _string_keys(answered_rows),
		"armed_bonuses": _string_keys(armed_bonuses),
		"armed_rows": _string_keys(armed_rows),
		"armed_every_game": _string_keys(armed_every_game),
		"frozen_this_game": frozen_this_game.keys(),
		"claimed_event_goals": claimed_event_goals.duplicate(true),
		# THIS RUN'S DEAD and what Undying still owes (§7.6). Both as ids — the rows
		# hold GoalEnemyData, which a save file cannot — and both rehydrated on load,
		# dropping anything whose enemy has since left the sheet.
		"graveyard": _serialize_graveyard(),
		"pending_revivals": _serialize_revivals(),
		# WHAT THE RUN HAS DONE (see `completed_goals`). Plain strings all the way
		# down — it is a record of sentences, not of live content — so it rides the
		# save as it stands, and a reloaded run can still show its working.
		"completed_goals": _serialize_completed_goals(),
		"next_instance": _next_instance,
	}

func _serialize_completed_goals() -> Array:
	var out: Array = []
	for row in completed_goals:
		if not (row is Dictionary):
			continue
		out.append({
			"kind": String((row as Dictionary).get("kind", "")),
			"text": String((row as Dictionary).get("text", "")),
			"game": String((row as Dictionary).get("game", &"")),
		})
	return out

func _restore_completed_goals(raw) -> void:
	completed_goals.clear()
	if not (raw is Array):
		return
	for row in raw:
		if not (row is Dictionary):
			continue
		completed_goals.append({
			"kind": String((row as Dictionary).get("kind", "")),
			"text": String((row as Dictionary).get("text", "")),
			"game": StringName((row as Dictionary).get("game", "")),
		})

func _serialize_graveyard() -> Array:
	var out: Array = []
	for row in graveyard:
		var e: GoalEnemyData = row.get("enemy")
		if e != null:
			out.append({"enemy": String(e.id), "game": String(row.get("game", &"")),
				"phase": int(row.get("phase", 0))})
	return out

func _restore_graveyard(raw) -> void:
	graveyard.clear()
	if not (raw is Array):
		return
	for row in raw:
		if not (row is Dictionary):
			continue
		var e: GoalEnemyData = Data.get_goal_enemy_any(StringName(row.get("enemy", "")))
		if e != null:
			graveyard.append({"enemy": e, "game": StringName(row.get("game", &"")),
				"phase": int(row.get("phase", 0))})

func _serialize_revivals() -> Array:
	var out: Array = []
	for row in pending_revivals:
		var e: GoalEnemyData = row.get("enemy")
		if e != null:
			out.append({"enemy": String(e.id), "phase": int(row.get("phase", 0)),
				"revives": int(row.get("revives", 0)),
				"statuses": _serialize_statuses(row.get("statuses", {}))})
	return out

func _restore_revivals(raw) -> void:
	pending_revivals.clear()
	if not (raw is Array):
		return
	for row in raw:
		if not (row is Dictionary):
			continue
		var e: GoalEnemyData = Data.get_goal_enemy_any(StringName(row.get("enemy", "")))
		if e != null:
			pending_revivals.append({"enemy": e, "phase": int(row.get("phase", 0)),
				"revives": int(row.get("revives", 0)),
				"statuses": _deserialize_statuses(row.get("statuses", {}))})

# A StringName-keyed set as plain strings, for the save.
func _string_keys(set: Dictionary) -> Array:
	var out: Array = []
	for k in set.keys():
		out.append(String(k))
	return out

func restore(data: Dictionary) -> void:
	reset()
	if data.is_empty():
		return
	for raw in data.get("stack", []):
		var entry: Dictionary = _deserialize_entry(raw)
		if not entry.is_empty():
			# The other way a body enters the game. `_deserialize_entry` builds its
			# own literal rather than copying the save's keys across, so a save
			# carrying a stray key is already filtered by the time it gets here —
			# this catches the literal itself drifting from BODY_KEYS.
			_check_body(entry, "load")
			stack.append(entry)
	# `arrivals` are HANDLES into the stack, so they are restored by finding the
	# bodies the save named rather than by rebuilding them — and only ever bodies
	# that are actually standing there. A handle whose body was bombed between the
	# save and the load names nothing, and must not be left behind for the next
	# Scramble to chase.
	arrivals.clear()
	var saved: Array = data.get("arrivals", [])
	if saved.is_empty():
		# An OLDER save, from when the advertised body and the second were two
		# separate fields. A save older still carries the whole entry and no handle
		# at all: that body is not in the stack, so it is walked onto the board
		# here, which is exactly where the old build would have put it on the next
		# report.
		saved = []
		var cur_inst: int = int(data.get("current_instance", 0))
		if cur_inst <= 0 and data.has("current"):
			var legacy: Dictionary = _deserialize_entry(data.get("current", {}))
			if not legacy.is_empty():
				_add_to_grid(int(legacy.get("instance", 0)), legacy.get("enemy"),
					int(legacy.get("health", 1)), legacy.get("statuses", {}), false)
				cur_inst = int(stack[stack.size() - 1].get("instance", 0))
		if cur_inst > 0:
			saved.append(cur_inst)
		var esc: int = int(data.get("current_escort", 0))
		if esc > 0:
			saved.append(esc)
	for handle in saved:
		if _index_of(int(handle)) >= 0:
			arrivals.append(int(handle))
	# Whether a game is in play is its own fact now (see game_in_play). An OLDER
	# save has no such key, and the best it can be asked is the question that build
	# was already answering — did anything arrive and is it still standing. That is
	# the pre-fix reading, which is right for every old save except one taken on a
	# board the player had just cleared, and nothing in an old save tells those two
	# apart.
	game_in_play = bool(data.get("game_in_play", not arrivals.is_empty()))
	# The ground, restored before anything else reads it. A row naming a tile or a
	# unit the catalog no longer knows is DROPPED, for the same reason a missing
	# enemy id drops a whole entry: a cell carrying something undescribable would
	# draw as a blank badge and trigger nothing.
	tiles = _deserialize_cells(data.get("tiles", []), "games", func(id): return Data.get_tile(id) != null)
	tiles_top = _deserialize_cells(data.get("tiles_top", []), "games", func(id): return Data.get_tile(id) != null)
	units = _deserialize_cells(data.get("units", []), "health", func(id): return Data.get_unit(id) != null)
	location_id = StringName(String(data.get("location_id", "")))
	if location_id != &"" and Data.get_location(location_id) == null:
		location_id = &""        # a location since deleted from the sheet
	location_tier = int(data.get("location_tier", -2))
	location_uses = (data.get("location_uses", []) as Array).duplicate()
	location_unseen = bool(data.get("location_unseen", false)) and location_id != &""
	location_arrival_due = bool(data.get("location_arrival_due", false)) and location_id != &""
	_restore_drops(data.get("drops", []))
	chest_points = int(data.get("chest_points", 0))
	_restore_chest_sources(data.get("chest_point_sources", []))
	boss_chests.clear()
	for points in data.get("boss_chests", []):
		boss_chests.append(int(points))
	bashed.clear()
	for gid in data.get("bashed", []):
		bashed.append(StringName(gid))
	transmuted.clear()
	for node in data.get("transmuted", {}).keys():
		var replacement: StringName = StringName(data["transmuted"][node])
		if Data.get_game(replacement) != null:
			transmuted[StringName(node)] = replacement
	run_over = bool(data.get("run_over", false))
	won = bool(data.get("won", false))
	defeated_count = int(data.get("defeated_count", 0))
	games_beaten = int(data.get("games_beaten", 0))
	# A save from before the combat expansion carries `enemy_damage_bonus` /
	# `enemy_damage_bonus_games`, the temporary run-wide buff Aggravate Monsters
	# used to arm. There is no such field any more — the scroll hands out Strength
	# stacks, which ride the bodies and are already in each entry's `statuses` — so
	# those two keys are read past rather than restored.
	attempt_costs.clear()
	for cost in data.get("attempt_costs", []):
		attempt_costs.append(String(cost))
	# Absent in a save written before Piggy Bank existed, which leaves the list
	# empty and every undo after loading refunding no gold — the safe direction
	# to be wrong in. Forced to the same length as `attempt_costs`, since undo
	# pops both together and a short list would misalign the pair: a short one is
	# padded at the FRONT, so it is the OLDEST tries whose winnings are unknown.
	_attempt_payouts.clear()
	for paid in data.get("attempt_payouts", []):
		_attempt_payouts.append(maxi(0, int(paid)))
	while _attempt_payouts.size() > attempt_costs.size():
		_attempt_payouts.remove_at(0)
	while _attempt_payouts.size() < attempt_costs.size():
		_attempt_payouts.insert(0, 0)
	# Absent from a save written before the escape gate existed, which loads as
	# "this game has not hurt you yet" — the safe direction: the button is offered
	# again the first time a swing gets through, rather than being open on a run
	# that never earned it.
	hurt_this_game = bool(data.get("hurt_this_game", false))
	var rs: Variant = data.get("rank_start", {})
	rank_start = (rs as Dictionary).duplicate() if rs is Dictionary else {}
	lost_run_spawn_step = int(data.get("lost_run_spawn_step", 0))
	# What the game in play was already answered for (§2.1). Absent from an older
	# save, which loads as "nothing has been ticked yet" — the same safe direction
	# the gate above takes.
	for inst in data.get("cleared_this_game", []):
		cleared_this_game[int(inst)] = true
	for inst in data.get("instead_this_game", []):
		instead_this_game[int(inst)] = true
	# A LEGACY STAGGER IS FOLDED IN AS A GOAL HIT'S STUN (§7.2). Saves written
	# before Staggered was retired name the survivors in a set of their own; each
	# gets the stun its goal hit would hand it now, so a body the player answered
	# for does not load walking again.
	for inst in data.get("staggered_this_game", []):
		_stun_survivor(int(inst))
	for sid in data.get("answered_this_game", []):
		answered_this_game[StringName(sid)] = true
	goals_met_this_game = maxi(0, int(data.get("goals_met_this_game", 0)))
	# Absent from a save written before the kill gate existed, which loads as "no
	# bodies down yet" — the same safe direction the hit gate above takes.
	defeated_this_game = maxi(0, int(data.get("defeated_this_game", 0)))
	for key in data.get("answered_rows", []):
		answered_rows[String(key)] = true
	# Absent from a save written before bonuses were armed rather than claimed,
	# which loads as "nothing ticked yet" — the safe direction, since an armed row
	# has not paid and the player can simply tick it again.
	armed_bonuses.clear()
	for key in data.get("armed_bonuses", []):
		armed_bonuses[String(key)] = true
	armed_rows.clear()
	for key in data.get("armed_rows", []):
		armed_rows[String(key)] = true
	armed_every_game.clear()
	for key in data.get("armed_every_game", []):
		armed_every_game[String(key)] = true
	frozen_this_game.clear()
	for inst in data.get("frozen_this_game", []):
		frozen_this_game[int(inst)] = true
	for raw in data.get("claimed_event_goals", []):
		if raw is Dictionary:
			claimed_event_goals.append((raw as Dictionary).duplicate(true))
	# Never hand out an instance handle something on the board already holds.
	_restore_graveyard(data.get("graveyard", []))
	_restore_completed_goals(data.get("completed_goals", []))
	_restore_revivals(data.get("pending_revivals", []))
	_next_instance = maxi(1, int(data.get("next_instance", 1)))
	for entry in stack:
		_next_instance = maxi(_next_instance, int(entry.get("instance", 0)) + 1)

	# The saved columns were written against the saved inventory's board, and
	# SaveSystem restores that inventory too — so the bounds already agree and
	# nothing needs re-seating. Recording them keeps the next real change honest.
	_bounds_cols = grid_cols()
	_bounds_rows = grid_rows()
	loop_changed.emit()

func _serialize_entry(entry: Dictionary) -> Dictionary:
	if entry.is_empty():
		return {}
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return {}
	return {
		"instance": int(entry.get("instance", 0)),
		"enemy": String(enemy.id),
		"boss": enemy.is_boss(),
		"health": int(entry.get("health", 1)),
		# What this body STARTED with (docs/potions-design.md §4.6). Stored rather
		# than recomputed from `effective_health`, because a Fruit Juice thrown at
		# it has since raised the ceiling and the sheet knows nothing about that.
		"max_health": entry_max_health(entry),
		# NO `stun` FIELD ANY MORE (§13.2). It was the board's own counter and it is
		# the Stun STATUS now, so it saves and loads inside `statuses` below like
		# every other one. A save written before that still carries the field, and
		# the loader folds it in — see `_deserialize_entry`.
		# Shield points still unspent (§13.4). Written separately from the statuses
		# that granted them because it is a POOL, not a reading of the stack count:
		# a Dexterity 2 body that has already soaked one hit holds two stacks and
		# one shield, and a load that recomputed it from the stacks would hand the
		# soaked point back.
		"shield": int(entry.get("shield", 0)),
		"col": int(entry.get("col", offgrid_col())),
		"row": int(entry.get("row", 0)),
		"statuses": _serialize_statuses(entry.get("statuses", {})),
		# The stacks with a clock on them (docs/potions-design.md §5.4), each with
		# the shield it handed out so a reload can still take back what it owes.
		"timed_statuses": _serialize_timed(entry.get("timed_statuses", [])),
		# ABILITIES (§7.6), written as the RUNTIME list rather than left to be read
		# back off the sheet: an Illusion was never authored on the body carrying
		# it, and a save that rebuilt from `enemy.abilities` would resurrect the
		# summoner's copies as ordinary enemies that outlive it.
		"abilities": _serialize_abilities(entry_abilities(entry)),
		"turns": int(entry.get("turns", 0)),
		"phase": int(entry.get("phase", 0)),
		"revives": int(entry.get("revives", 0)),
		"fades": int(entry.get("fades", -1)),
		# Lying on the board, and when it gets back up. Written rather than
		# re-derived: a corpse is a body whose health was deliberately knocked to
		# 1, and a load that rebuilt it from the sheet would stand it up whole.
		"corpse": bool(entry.get("corpse", false)),
		"corpse_revive": String(entry.get("corpse_revive", "")),
		"hidden": bool(entry.get("hidden", false)),
		"illusionist": int(entry.get("illusionist", 0)),
		# What a thief is holding, so a reload still owes it back (§7.6). The rows
		# are already JSON-safe: a loot entry is a plain dict and an item is its id.
		"stolen": (entry.get("stolen", []) as Array).duplicate(true),
		"fleeing": bool(entry.get("fleeing", false)),
		"tags": _string_keys_of(entry.get("tags", [])),
		# How far up a counted goal this body has been ticked (§7.7). Written like
		# `shield` and for the same reason — it is a tally the player built up, not
		# something that can be recomputed from the sheet, and a load that dropped
		# it would take back two of the three bugs they had already gone and killed.
		"progress": int(entry.get("progress", 0)),
		# Off a rift (docs/rifts-design.md §6): the doubling rides the body.
		"rift": bool(entry.get("rift", false)),
	}

# The ability rows as plain strings — StringName survives a JSON round trip as a
# string either way, and writing them as one keeps the save honest about it.
func _serialize_abilities(rows: Array) -> Array:
	var out: Array = []
	for a in rows:
		out.append({
			"id": String(a.get("id", &"")),
			"amount": int(a.get("amount", 0)),
			"arg": String(a.get("arg", &"")),
			"text": String(a.get("text", "")),
		})
	return out

func _deserialize_abilities(raw) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for a in raw:
		if not (a is Dictionary):
			continue
		out.append({
			"id": StringName(a.get("id", &"")),
			"amount": int(a.get("amount", 0)),
			"arg": StringName(a.get("arg", &"")),
			"text": String(a.get("text", "")),
		})
	return out

# A list of StringNames as plain strings, for the save.
func _string_keys_of(list) -> Array:
	var out: Array = []
	if list is Array:
		for v in list:
			out.append(String(v))
	return out

# An entry whose enemy no longer exists in the catalog is DROPPED rather than
# restored as a null-enemy body, which every board query would then trip over.
func _deserialize_entry(raw) -> Dictionary:
	if not (raw is Dictionary) or (raw as Dictionary).is_empty():
		return {}
	var d: Dictionary = raw
	var enemy: GoalEnemyData = Data.get_goal_enemy_any(StringName(d.get("enemy", "")))
	if enemy == null:
		return {}
	return {
		"instance": int(d.get("instance", 0)),
		"enemy": enemy,
		"health": maxi(1, int(d.get("health", 1))),
		# Absent from a save written before §4.6: the body's current Health is the
		# honest ceiling to restore it at, since nothing had ever raised one.
		"max_health": maxi(1, int(d.get("max_health", maxi(1, int(d.get("health", 1)))))),
		"shield": maxi(0, int(d.get("shield", 0))),
		"col": int(d.get("col", offgrid_col())),
		"row": int(d.get("row", 0)),
		# A LEGACY `stun` COUNTER IS FOLDED IN AS STACKS (§13.2). Saves written
		# before Stun became a status carry the number in a field of its own, and a
		# load that dropped it would hand the player back a board where the thing
		# they had just scared is walking again.
		"statuses": _restore_statuses(d),
		# NO "quiet_stun" any more: it split a body's Stun into stacks that paid
		# Stun's bonus row and stacks that did not, and Stun has no goal sides now
		# (§13.2). An older save's field is simply not read back.
		"timed_statuses": _deserialize_timed(d.get("timed_statuses", [])),
		# A save written before §7.6 has no ability list; the enemy's own is the
		# right answer there, because nothing had ever granted one.
		"abilities": _deserialize_abilities(d.get("abilities", enemy.abilities)),
		"turns": int(d.get("turns", 0)),
		"phase": int(d.get("phase", 0)),
		"revives": int(d.get("revives", 0)),
		"fades": int(d.get("fades", -1)),
		# A save written before Restless Remains has neither key, and `false` /
		# "" is the right answer there: nothing in it was ever lying down.
		"corpse": bool(d.get("corpse", false)),
		"corpse_revive": StringName(d.get("corpse_revive", "")),
		"hidden": bool(d.get("hidden", false)),
		"illusionist": int(d.get("illusionist", 0)),
		"stolen": (d.get("stolen", []) as Array).duplicate(true),
		"fleeing": bool(d.get("fleeing", false)),
		"tags": _names_of(d.get("tags", [])),
		# A save written before §7.7 has no tally, and 0 is the right answer there:
		# no goal in it was ever counted.
		"progress": maxi(0, int(d.get("progress", 0))),
		# A save written before rifts has no key, and no body in it came off one.
		"rift": bool(d.get("rift", false)),
	}

func _names_of(list) -> Array:
	var out: Array = []
	if list is Array:
		for v in list:
			out.append(StringName(v))
	return out

# A body's timed rows, JSON-safe and back. Absent from an older save, which
# restores as a body carrying nothing borrowed — correct, since it wasn't.
func _serialize_timed(rows: Array) -> Array:
	var out: Array = []
	for row in rows:
		out.append({
			"id": String(row.get("id", "")),
			"stacks": int(row.get("stacks", 0)),
			"games": int(row.get("games", 0)),
			"shield": int(row.get("shield", 0)),
		})
	return out

func _deserialize_timed(raw) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for item in raw:
		if not (item is Dictionary):
			continue
		var id := StringName(item.get("id", ""))
		var stacks: int = int(item.get("stacks", 0))
		var games: int = int(item.get("games", 0))
		if stacks <= 0 or games <= 0 or Data.get_status(id) == null:
			continue
		out.append({"id": id, "stacks": stacks, "games": games,
			"shield": int(item.get("shield", 0))})
	return out

# The cell dictionaries (`tiles`, `units`) as a JSON-safe list of flat rows, and
# back. `count_key` is the one number the kind carries — a tile's games left, a
# unit's health — so the pair reads the same for both without either learning the
# other's field names.
func _serialize_cells(cells: Dictionary, count_key: String) -> Array:
	var out: Array = []
	for cell in cells.keys():
		var held: Dictionary = cells[cell]
		var row := {
			"col": int(cell.x), "row": int(cell.y),
			"id": String(held.get("id", "")),
			count_key: int(held.get(count_key, 0)),
		}
		# A FROZEN BODY's own fields (_freeze_remains): which enemy it was, the
		# group its cells share, and whether its one push is spent.
		for key in FROZEN_KEYS:
			if held.has(key):
				row[key] = held[key]
		out.append(row)
	return out

func _deserialize_cells(raw, count_key: String, known: Callable) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Array):
		return out
	for row in raw:
		if not (row is Dictionary):
			continue
		var id := StringName(row.get("id", ""))
		if id == &"" or not known.call(id):
			continue
		var cell := Vector2i(int(row.get("col", 0)), int(row.get("row", 0)))
		if not _on_board(cell.x, cell.y):
			continue
		out[cell] = {"id": id, count_key: int(row.get(count_key, 0))}
		for key in FROZEN_KEYS:
			if row.has(key):
				out[cell][key] = String(row[key]) if key == "enemy" else int(row[key])
	return out

# A body's statuses as JSON-safe String -> int, and back. A status id the catalog
# no longer knows is DROPPED on the way in, for the same reason a missing enemy id
# drops the whole entry: a status that can't be described would render as a blank
# clause welded onto a real goal.
func _serialize_statuses(statuses) -> Dictionary:
	var out: Dictionary = {}
	if not (statuses is Dictionary):
		return out
	for id in (statuses as Dictionary).keys():
		out[String(id)] = int((statuses as Dictionary)[id])
	return out

# The status bag a saved body comes back with, plus whatever a pre-status save
# recorded as a bare stun. Written as its own function rather than inline so the
# migration has somewhere to be explained and somewhere to be deleted from.
func _restore_statuses(d: Dictionary) -> Dictionary:
	var held: Dictionary = _deserialize_statuses(d.get("statuses", {}))
	var legacy: int = int(d.get("stun", 0))
	if legacy > 0:
		held[&"stun"] = int(held.get(&"stun", 0)) + legacy
	return held

func _deserialize_statuses(raw) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	for key in (raw as Dictionary).keys():
		var id := StringName(key)
		var stacks: int = int((raw as Dictionary)[key])
		if stacks > 0 and Data.get_status(id) != null:
			out[id] = stacks
	return out

# --- Spawning -------------------------------------------------------------

# Rolls a goal-enemy for a game of `game_type` at `tier` (0 Low / 1 Med / 2 High;
# -1 = the run's current tier). Filters Data's goal-enemy pool by type + tier and
# widens the filter step-by-step so a roll always returns something while content
# is thin (§7) — DOWN the tier ladder first, so the body a game advertises reflects
# the difficulty the run has climbed to. See _pick_by_type_tier.
# Returns null only when no goal-enemies exist at all.
func roll_enemy(game_type: StringName = &"", tier: int = -1,
		without: StringName = &"") -> GoalEnemyData:
	var pool: Array = _without_ability(Data.all_goal_enemies(), without)
	if pool.is_empty():
		return null
	if tier < 0:
		tier = mini(RunDifficulty.current_tier(), GoalEnemyData.Difficulty.HIGH)
	return _pick_by_type_tier(pool, StringName(String(game_type).to_lower()), tier)

# A CONJURED enemy: the bill a curse pays, a Scroll of Create Monster's monster.
# No game is being chosen here, so there is no type to match — only the run's
# difficulty, and that is the one thing this roll may not trade away. roll_enemy
# widens a thin bucket to "anything in the pool", which is right for an offering
# (a game must always get an enemy) and wrong here: it is how a Low run gets a
# High body dropped on the board by a curse, which is not what the row said and
# not something the player did.
#
# The one widening it allows is DOWNWARD, to the nearest tier that has anything
# authored, since the tiers grow as the run does and the top of the ladder may be
# empty (nothing is authored at Insane today). Never upward: a run whose own tier
# is unstocked has not earned something heavier than it asked for.
#
# `tag` narrows the pool to the enemies carrying that synergy tag (Punch Off's
# robots) before any of the above happens. A tag with nothing authored behind it
# would otherwise silently conjure an untagged body, which is not what the row
# said either — so a tag that empties the pool rolls NOTHING and the caller says
# so, rather than substituting a stranger.
func roll_conjured_enemy(tier: int = -1, tag: StringName = &"",
		without: StringName = &"") -> GoalEnemyData:
	var pool: Array = _without_ability(Data.all_goal_enemies(), without)
	if tag != &"":
		pool = pool.filter(func(e): return e is GoalEnemyData and e.has_tag(tag))
	if pool.is_empty():
		return null
	if tier < 0:
		tier = RunDifficulty.current_tier()
	for step in range(clampi(tier, 0, GoalEnemyData.Difficulty.INSANE), -1, -1):
		var bucket: Array = pool.filter(func(e): return e is GoalEnemyData and e.tier_index() == step)
		if not bucket.is_empty():
			return Locations.pick(bucket)
	# A tagged pool is a handful of bodies and may have none at or below the run's
	# tier at all (every robot is Medium; a Low run asking for one finds nothing
	# under it). Rather than pay the bill with an untagged enemy, widen UPWARD
	# within the tag — the tag is what the row promised, the tier is the part it
	# can afford to lose.
	if tag != &"":
		var above: Array = pool.filter(func(e): return e is GoalEnemyData)
		if not above.is_empty():
			return Locations.pick(above)
	return null

# The pool less every enemy authored with ability `id` (none left out for &"").
# What a Split rolls is drawn from this with `split` left out.
func _without_ability(pool: Array, id: StringName) -> Array:
	if id == &"":
		return pool
	return pool.filter(func(e): return e is GoalEnemyData \
		and not (e as GoalEnemyData).ability_ids().has(id))

# THE ESCORT (§7.5): the second body that spawns alongside the enemy of the game
# you just picked. It is rolled from the SAME pool, by the same type+tier filter
# with the same widening — the point of it is that it is another enemy that could
# have been waiting at that game, not a stranger dropped in from somewhere else.
# That is also why the caller passes the GAME's type and the RUN's tier rather
# than letting this read them off `alongside`: when the game's own roll had to
# widen (nothing authored at that type), the second body must widen with it and come
# out of the same bucket, not out of whatever bucket the widened pick landed in.
#
# `alongside` is the enemy it is spawning next to, and it is kept OUT of the roll:
# two of the same body means two identical rows on the report checklist, which
# reads as a duplicated line rather than as two enemies. Preference, not a rule —
# a bucket holding nothing else still owes a second body, so the second roll allows
# the twin rather than spawning nothing.
func roll_second_body(game_type: StringName = &"", tier: int = -1,
		alongside: GoalEnemyData = null) -> GoalEnemyData:
	var pool: Array = Data.all_goal_enemies()
	if pool.is_empty():
		return null
	if tier < 0:
		tier = mini(RunDifficulty.current_tier(), GoalEnemyData.Difficulty.HIGH)
	var typ: StringName = StringName(String(game_type).to_lower())
	var pick: GoalEnemyData = _pick_by_type_tier(pool, typ, tier, alongside)
	if pick == null:
		pick = _pick_by_type_tier(pool, typ, tier)
	return pick

# Picks one enemy from `pool` preferring an exact type+tier match, and widening
# from there so a roll always returns something while content is thin. Shared by
# roll_enemy + roll_boss + roll_second_body.
#
# THE TIER WIDENS DOWNWARD, NEVER UP OR SIDEWAYS. This used to fall from
# "type+tier" straight to "type, ANY tier", which quietly made the difficulty
# ladder stop meaning anything: the top of the ladder is thinly stocked (nothing
# at all is authored at Insane, and Traditional has one body per tier), so a run
# that had climbed to High or Insane dropped into the type's whole roster and
# drew Low bodies about as often as anything else. A run at Hard that keeps
# meeting easy enemies is a run whose difficulty is a label rather than a fact.
#
# So the walk is: this tier, then the nearest tier BELOW it that has anything
# authored for the type — the same rule roll_conjured_enemy already used, and for
# the same reason. That is what "unless the type doesn't have any" comes to: a
# type with a body at the run's tier always spawns one, and a type without one
# steps down rather than reaching for a stranger, because the GOAL is written
# against the genre and a deckbuilder goal on an action game is not a goal at all.
#
# Only once the type is exhausted at and below the tier does the type itself give
# way: whatever else that type has (bodies ABOVE the tier — a run that has not
# earned them, but the type is what the goal needs), then the tier across every
# type, then anything. Those last three are the "always returns something"
# guarantee, and on today's roster nothing reaches them.
#
# `exclude` is dropped from every bucket, including the widest one, so a caller
# asking for "something other than this" gets null rather than the thing it asked
# not to have.
func _pick_by_type_tier(pool: Array, typ: StringName, tier: int,
		exclude: GoalEnemyData = null) -> GoalEnemyData:
	var by_type: Array = []            # right type, any tier
	var by_tier: Array = []            # right tier, any type
	var anything: Array = []
	var type_tiers: Dictionary = {}    # right type, keyed by tier index
	for e in pool:
		# BY ID, NOT BY OBJECT. "The same enemy" means the same id, and nothing
		# guarantees one object per id at a body: anything that hands a body a
		# `duplicate()` of its enemy — the test harness strips a goal's `ticked`
		# and `count` that way — leaves an `exclude` that is equal to nothing in
		# the pool, so the one thing this argument exists to keep out comes
		# straight back. Identity happened to hold in the shipping paths, which is
		# exactly why it would have failed quietly the first time one of them
		# stopped serving Data's own object.
		if not (e is GoalEnemyData) or (exclude != null and e.id == exclude.id):
			continue
		anything.append(e)
		var t: int = e.tier_index()
		if t == tier:
			by_tier.append(e)
		if typ != &"" and e.game_type != typ:
			continue
		by_type.append(e)
		var bucket: Array = type_tiers.get(t, [])
		bucket.append(e)
		type_tiers[t] = bucket
	# The run's tier, then down the ladder one rung at a time.
	for step in range(clampi(tier, 0, GoalEnemyData.Difficulty.INSANE), -1, -1):
		var rung: Array = type_tiers.get(step, [])
		if not rung.is_empty():
			# Leaned by the location (docs/locations-design.md §4): its tagged bodies
			# weigh more WITHIN the bucket the type and tier already chose, so a lean
			# never trades the genre or the difficulty away.
			return Locations.pick(rung)
	# Nothing this type has is at or below the tier asked for. `by_type` holds only
	# what is ABOVE it now, every rung at or below having just been looked at.
	var fallback: Array = by_type
	if fallback.is_empty():
		fallback = by_tier
	if fallback.is_empty():
		fallback = anything
	return Locations.pick(fallback) if not fallback.is_empty() else null

# Rolls an enemy for a game of `game_type` at `tier` and chooses it in one step
# (the common overworld path: pick a game -> its enemy spawns). Returns the
# rolled GoalEnemyData, or null when the pool is empty.
func choose_game_of_type(game_type: StringName = &"", tier: int = -1) -> GoalEnemyData:
	var enemy: GoalEnemyData = roll_enemy(game_type, tier)
	if enemy != null:
		# The type + tier are handed on so the second body comes out of the bucket the
		# game asked for rather than the one this roll may have widened into (§7.5).
		choose_game(enemy, game_type, tier)
	return enemy

# Rolls a BOSS for a difficulty-tier change (§7.1). Bosses are a heavier, bomb-
# immune pool that appears when the tier changes; unlike normal enemies they may
# reach the Insane tier. Filters Data's boss pool by type + tier with the same
# widening as roll_enemy. `tier` -1 = the run's current tier (up to Insane).
# Returns null only when no bosses exist.
func roll_boss(game_type: StringName = &"", tier: int = -1) -> GoalEnemyData:
	var pool: Array = Data.all_bosses()
	if pool.is_empty():
		return null
	if tier < 0:
		tier = mini(RunDifficulty.current_tier(), GoalEnemyData.Difficulty.INSANE)
	return _pick_by_type_tier(pool, StringName(String(game_type).to_lower()), tier)

# Roll + choose a boss in one step (the overworld's tier-change entry point).
func choose_boss(game_type: StringName = &"", tier: int = -1) -> GoalEnemyData:
	var boss: GoalEnemyData = roll_boss(game_type, tier)
	if boss != null:
		# The round's own type and tier are handed on for the second body, exactly as
		# choose_game_of_type hands on the game's: a boss may be authored at a tier
		# the goal-enemy roster does not reach, and the second roll widens DOWNWARD
		# from what it is asked for (_pick_by_type_tier) rather than out of whatever
		# bucket the boss itself came from.
		choose_game(boss, game_type, tier)
	return boss

# Stands the enemy the chosen game advertised ON THE BOARD (§7.2) at the back
# column, exactly where a conjured or a surviving enemy enters — with an ESCORT
# beside it (§7.5). Returns the unique instance handle of the advertised one; both
# are on `arrivals`. Bodies that arrived with a game that was never reported are
# dropped from the board when a new game supersedes it — that is what Scramble is.
#
# "The enemy the game advertised" is all this is: from the moment it lands it is a
# follower like any other, and nothing about it is owned by the game that rolled
# it (see `arrivals`).
#
# `escort_type` / `escort_tier` are the GAME's type and the run's tier, for the
# second-body roll only — see roll_second_body for why it may not just read them off
# `enemy`. Left out (the tests' path, and Scramble's) they fall back to the
# enemy's own type and tier, which is the same bucket whenever the game's roll
# did not have to widen.
#
# `with_second_body` says whether a second body walks on beside the first. Every
# game stands two; the Amulet stands its boss alone, with its ordinary chest and
# nothing beside it (§19.10 — the node kinds that used to decide it are retired).
# It defaults to true because Scramble, the dev panel and the tests all commit a
# game without having a node in hand.
#
# `is_arrival` is what tells a node ARRIVAL from a REPLACEMENT. Scramble comes
# through here too — it supersedes what arrived, with a new instance — and §19.2
# is explicit that a Scramble is not a way to buy your way out of a fight. If it
# ticked the spawn counter it would be a way to buy your way INTO one: a charge
# spent, the same bodies standing there, and the tier a third of a step higher.
func choose_game(enemy: GoalEnemyData, escort_type: StringName = &"",
		escort_tier: int = -1, with_second_body: bool = true,
		is_arrival: bool = true, rift: bool = false) -> int:
	# A new game means a fresh tracker — whatever was logged against the last one
	# is closed out — and a fresh escape gate with it: this game has not hurt you
	# yet, whatever the last one did (§3.2). The same for what the last game's
	# checklist answered (§2.1): those goals were that game's.
	_clear_attempts()
	_clear_game_record()
	hurt_this_game = false
	# …and the deal rooms' record of what enemies took from you THIS game.
	DealRooms.note_game_started()
	# The superseded bodies leave the board rather than lingering on it as ones
	# nobody chose: they were never played for. Both of them — the second one only ever
	# stood there because the game it came with did.
	_clear_arrivals()
	if enemy == null:
		# Nothing was chosen, so nothing is in play — and whatever WAS in play has
		# just been superseded off the board above.
		game_in_play = false
		loop_changed.emit()
		return 0
	# From here the game is in play until it is handed in, whatever becomes of the
	# bodies below (see game_in_play).
	game_in_play = true
	# ONE SPAWN EVENT, however many bodies are about to walk on (§19.6): two
	# bodies or the Amulet's boss alone count once alike. COUNTED BEFORE
	# ANYTHING IS PLACED, because counting it can grow the board, and the bodies
	# below belong on the back column of the board they walk onto rather than the
	# one they left (see note_spawn_event). The capstone it may owe lands after
	# them, at the bottom of this function.
	if is_arrival:
		_count_spawn_event()
	# A NEW COMBAT, so Undying pays up (§7.6): anything that died last game and had
	# a revive left walks back on at the rightmost column, one phase further on.
	# Before the game's own enemy, so the board it arrives onto is the real one.
	_pay_revivals()
	var inst: int = _next_instance
	_next_instance += 1
	_add_to_grid(inst, enemy, effective_health(enemy), _spawn_statuses())
	arrivals = [inst]
	# A game's second body (§19.4), plus one more on a Fracture
	# (docs/fracture-design.md §3) — which is also what gives the Amulet's boss a
	# body beside it there. Rolled the same way, so they are ordinary arrivals.
	var others: int = (1 if with_second_body else 0) + Fracture.extra_bodies()
	for _i in range(others):
		var second_inst: int = _spawn_second_body(enemy, escort_type, escort_tier)
		if second_inst > 0:
			arrivals.append(second_inst)
	# A RIFT GAME'S BODIES (docs/rifts-design.md §6): both of them, marked on the
	# body so the doubling follows them off the rift. Not the capstone below, which
	# is the road's pressure rather than anything this game stood up.
	if rift:
		for a in arrivals:
			var idx: int = _index_of(int(a))
			if idx >= 0:
				stack[idx]["rift"] = true
	# The other half of this arrival's spawn event, counted above: the every-third
	# capstone, on top of the bodies that just walked on.
	if is_arrival:
		_capstone_if_due(escort_type, escort_tier)
		# …and a location's "when entered", if one is waiting for this pick.
		land_location_arrival()
	loop_changed.emit()
	return inst

# A SPAWN EVENT HAPPENED (§19.6): a node arrival that landed bodies, or an end-of-game
# spawn. One per event, not one per body — two bodies on a game and the Amulet's
# boss alone are the same single step up the ladder, because what the tier
# measures is how often the run is putting things on the board rather than how
# crowded it got.
#
# The board is grown HERE rather than at the report, which is the first thing in
# the build to resize it mid-game. The tier is what SIZED this spawn's arrivals,
# so holding the board at its old size until the report would crowd new bodies
# onto a grid the rule says has already grown — the one state §7.3's off-grid
# queue exists to avoid rather than to absorb.
#
# The spawns in this file do it in TWO HALVES round the placing, rather than
# through this: `_count_spawn_event` before any body is put down, so the board
# they walk onto is the grown one and they land on its real back column, and
# `_capstone_if_due` after, so the capstone lands on top of them. Growing the
# board after placing left every body of a tier-crossing spawn a column in front
# of the back — a spawn at the front, where every other spawn is at the back.
func note_spawn_event(type_key: StringName = &"", tier: int = -1) -> void:
	_count_spawn_event()
	_capstone_if_due(type_key, tier)

func _count_spawn_event() -> void:
	GameState.spawn_events += 1
	sync_grid_bounds()

func _capstone_if_due(type_key: StringName = &"", tier: int = -1) -> void:
	if RunDifficulty.is_boss_spawn(GameState.spawn_events):
		# A difficulty up is a new FLOOR for the deal rooms (DealRooms), and its
		# boss is that floor's boss.
		DealRooms.note_new_floor()
		_land_capstone_boss(type_key, tier)
	# …and the difficulty up's third half: a NEW LOCATION (docs/locations-design.md
	# §2), after the boss, so what it stands up arrives on top of everything the
	# spawn already put down. Every spawn path ends here, which is why it lives here.
	_location_if_due()

# THE EVERY-THIRD-SPAWN CAPSTONE (§19.6): a boss, on top of whatever else this
# spawn event was already putting down.
#
# It does not call note_spawn_event itself, and that is not an oversight. A
# capstone is not a spawn event of its own — it is part of the one that triggered
# it — and counting it would make every third event count double and the ladder
# accelerate away from the rule that describes it.
#
# `type_key` is the game the spawn belongs to, passed down rather than read off
# GameState, because an arrival commits the board before the run has finished
# travelling and "where the player is standing" is briefly the game they left.
# Empty falls back to the current game, which is right for an end-of-game spawn.
# IV - THE EMPEROR (docs/loot-passives.md §7): a random boss of the game in play's
# TYPE and the run's current difficulty TIER walks on, exactly as the capstone
# above lands one — through spawn_to_stack, at the back — and like the capstone it
# is not a spawn event of its own, so it does not move the tier ladder. Returns
# the boss, or null when the roster has none to give.
func summon_boss() -> GoalEnemyData:
	var key: StringName = game_type_key(Data.get_game(GameState.current_game_id))
	var boss: GoalEnemyData = roll_boss(key, RunDifficulty.current_tier())
	if boss == null or spawn_to_stack(boss) <= 0:
		return null
	return boss

func _land_capstone_boss(type_key: StringName = &"", tier: int = -1) -> void:
	var key: StringName = type_key
	if key == &"":
		key = game_type_key(Data.get_game(GameState.current_game_id))
	var boss: GoalEnemyData = roll_boss(key, tier if tier >= 0 else RunDifficulty.current_tier())
	if boss == null:
		return          # an empty boss roster: the band closes without one
	var boss_inst: int = spawn_to_stack(boss)
	if boss_inst <= 0:
		return
	DealRooms.note_floor_boss(boss_inst)
	# On a Fracture the capstone does not walk on alone (docs/fracture-design.md
	# §3): a body of the same game type and tier comes with it, landed the way the
	# boss was, so it is no more an arrival than the boss is.
	for _i in range(Fracture.extra_bodies()):
		var with_it: GoalEnemyData = roll_second_body(key,
			tier if tier >= 0 else RunDifficulty.current_tier(), boss)
		if with_it != null:
			spawn_to_stack(with_it)
	# NOT an arrival, for the same reason an end-of-game spawn is not one: it did not
	# come with the game, so a Scramble must not be able to scrub it off.
	var msg: String = "%s closes the band — a boss walks on." % boss.display_name
	GameLog.add(msg, UITheme.DANGER)
	Notifications.notify(msg, UITheme.DANGER)
	loop_changed.emit()

# --- the end of a game fills the board (§19.5) ------------------------------
#
# Every game that ends stands bodies up on the back column: the Amulet pressure's
# count (§7.4), plus one when nothing was defeated there, plus one always on an
# escape. It is the half of the board's pressure a report owns — a lost run moves
# the board (§3.2), the end of a game fills it — and it replaced both the extra
# turns a report used to hand the board and the bodies a lost run used to stand
# up, so nothing spawns mid-game any more.
#
# HOW MANY THE END OF THIS GAME STANDS UP, with its REASON — what the battlefield
# strip reads (§19.8), and what beat_game prices the hand-in with. `bodies` is
# the count; `why` names what is waiving it when that is 0 (empty when there is
# simply no game in play). One function for both so the strip can never promise
# a price the spawn does not charge.
#
#   * THE AMULET owes nothing: there is no next game for anything to walk into.
#   * BEATING A GOAL this game waives the +1, and only the +1 — the reward for
#     answering the board. A bomb, wand, mine or another body killing one does
#     not (see _defeat's `goal_kill`).
#   * AN ESCAPE with no goal beaten pays the +1 and never less than
#     ESCAPE_MIN_BODIES. An escape AFTER a body went down to its goal pays what
#     handing the game in would: the player answered the board, and the door is
#     already gated behind escape_after_lost_runs() lost runs, so it is not the
#     cheap way out of a game they simply did not fancy.
#
# A game with a shop is NOT exempt: the evening still ended, and the road still
# charges for where it ended. (While the node kinds lasted, this was said of the
# Event and Shop nodes, which stood nothing on the board.)
#
# `defeated_this_game` is the counter and the distinction it draws is load-
# bearing. It moves in `_defeat` and nowhere else, so two things that look like
# progress are correctly NOT progress here: stepping a counted goal up by one
# (§7.7 — `advance_goal` moves a tally and never reaches `_defeat`), and meeting
# a goal against a body with more Health than the single hit it deals, which
# leaves it stunned rather than down (§7.2). `goals_met_this_game` is the
# tempting field and it is the wrong one: it ticks for both.
# The least an escape ever stands up. Out in the wilds the ladder's 0 + 1 made
# walking out of a game cost a single body, which made skipping any game you did
# not fancy close to free; two is a price.
const ESCAPE_MIN_BODIES := 2

# How many runs of the game in play have to be LOST before the door out of it
# opens (Overworld2.can_escape). Per game: the count is `attempts()`, which every
# game starts at zero. Without it escape was the answer to any game that looked
# hard — walk out before trying — and the whole run is built on trying.
const ESCAPE_AFTER_LOST_RUNS := 3
# …and ONE at a Traditional game (the owner, 20 Oct 2026). A lost run of NetHack
# or Caves of Qud can be a whole evening, so three of them was days before the
# door opened; a lost Spelunky run is three minutes, which is why the others keep
# three. The same split, for the same reason, as SHIELDS_TRADITIONAL.
const ESCAPE_AFTER_LOST_RUNS_TRADITIONAL := 1

# The gate for `game`, defaulting to the game in play — read this, not either
# constant, so the button, its hint and the manual all ask the same question.
func escape_after_lost_runs(game: GameData = null) -> int:
	if game == null:
		game = Data.get_game(GameState.current_game_id)
	if game != null and game.type == GameData.GameType.TRADITIONAL:
		return ESCAPE_AFTER_LOST_RUNS_TRADITIONAL
	return ESCAPE_AFTER_LOST_RUNS

func end_of_game_price(escaped: bool = false) -> Dictionary:
	if not game_in_play or run_over:
		return {"bodies": 0, "why": ""}
	var here: StringName = GameState.current_game_id
	if here == &"":
		return {"bodies": 0, "why": ""}
	# The Amulet owes nothing because nothing comes after it — except in a
	# Collapse (docs/fracture-design.md §7), where the walk home does, and the
	# Amulet game is the doorstep it is.
	if here == GameState.amulet_game_id and not collapse_due():
		return {"bodies": 0, "why": "nothing follows you past the Amulet"}
	var bodies: int = pressure()
	if defeated_this_game <= 0:
		bodies += 1
		if escaped:
			bodies = maxi(bodies, ESCAPE_MIN_BODIES)
	return {"bodies": bodies,
		"why": "" if bodies > 0 else "a body went down to its goal here, out in the wilds"}

# HOW MANY OF THE END-OF-GAME BODIES WOULD PUSH INTO YOU if the game were
# completed now (owner, 6 Nov 2026: a small "X enemies pushing" by the Completed
# Game button). The bill (`end_of_game_price`) less the room the board has for
# them — every bare square, after the bodies already queued beside the board
# have taken theirs. An ESTIMATE, and a fair one: the bodies are rolled when they
# land, so a 2x2 among them needs more room than this counts, and a board that
# grows at the spawn has more.
#
# `owed` overrides the bill: a LOST RUN stands up one body (on its chance, see
# lost_run_spawn_chance), and the board's packing survives the turn before it —
# a full board's bodies have nowhere to step — so the same count answers it.
func pushes_due(owed: int = -1) -> int:
	if owed < 0:
		owed = int(end_of_game_price(false).get("bodies", 0))
	if owed <= 0:
		return 0
	var free: int = grid_cols() * grid_rows() - occupancy().size()
	for entry in stack:
		if int(entry.get("col", 0)) > grid_cols():
			free -= 1
	return maxi(0, owed - maxi(0, free))

# WHICH BODIES THOSE PUSHES WOULD DRIVE INTO YOU (owner, 6 Nov 2026: "have the
# enemy get a red outline"): the front-line body of every lane `_crash_into_player`
# could pick — the shortest chain, ties all counted, since it picks among them at
# random — planned for a one-cell newcomer, because the real ones are not rolled
# until the game ends. A stunned body sits the push out and is left off. Empty
# when nothing is due to push. `_crash_chain` only reads the board.
func push_targets(owed: int = -1) -> Array:
	if pushes_due(owed) <= 0:
		return []
	var probe := GoalEnemyData.new()
	var col: int = spawn_col_for(probe)
	var best_n: int = 1 << 30
	var fronts: Array = []
	for row in range(grid_rows()):
		var plan: Dictionary = _crash_chain(probe, row, col, 0)
		if plan.is_empty():
			continue
		var n: int = (plan["chain"] as Array).size()
		if n < best_n:
			best_n = n
			fronts = []
		if n == best_n:
			for inst in plan["front"]:
				if not fronts.has(int(inst)):
					fronts.append(int(inst))
	return fronts.filter(func(inst):
		var e: Dictionary = entry_for(int(inst))
		return not e.is_empty() and not is_stunned(e))

# Stand `want` end-of-game bodies on the board, already priced. Returns how many
# actually landed.
#
# They roll from the GAME IN PLAY's type at the run's current tier — the same
# roll a game's own arrival makes, with the same widening — so a body that turns up
# because you ended an evening at a Deckbuilder is a Deckbuilder body. The board
# goes on describing where you were standing; the road changes how MANY walk on
# rather than what kind of place this is.
#
# THEY NEVER JOIN `arrivals`. They did not come with a game, so a Scramble
# cannot scrub them off the board.
func _land_end_of_game_bodies(want: int, escaped: bool = false) -> int:
	if want <= 0:
		return 0
	var game: GameData = Data.get_game(GameState.current_game_id)
	var type_key: StringName = game_type_key(game)
	var tier: int = RunDifficulty.current_tier()
	# ROLLED FIRST, placed second. The spawn event grows the board when it crosses
	# a tier (§19.6), and it has to do that BEFORE anything is placed: a body put
	# down on the old back column and then left there by the growth is standing a
	# column in front of the new one, which is a spawn at the front rather than the
	# back. So: who is coming, then the board they walk onto, then the walk.
	var rolled: Array = []
	for _i in range(want):
		var enemy: GoalEnemyData = roll_enemy(type_key, tier)
		if enemy == null:
			break        # an empty roster: the spawn is free rather than fatal
		rolled.append(enemy)
	if rolled.is_empty():
		return 0
	# ONE spawn event for the whole end of the game, not one per body (§19.6) —
	# and it can be the step that crosses a tier band, which is why the board
	# grows at the spawn.
	_count_spawn_event()
	var landed := 0
	var names: Array = []
	for enemy in rolled:
		if spawn_to_stack(enemy) > 0:
			landed += 1
			names.append(enemy.display_name)
	if landed > 0:
		# SAID OUT LOUD, in the log and as a notification (§19.8). These are the
		# one arrival the player did not choose, so the notice names what walked
		# on AND why: a body that appears because of something you did needs
		# saying, or the board simply grows.
		var where: String = game.display_name if game != null else "this game"
		var msg: String = ("%s walked on as you left %s." if escaped
			else "%s walked on as %s ended.") % [
				", ".join(PackedStringArray(names)), where]
		GameLog.add(msg, UITheme.DANGER)
		Notifications.notify(msg, UITheme.DANGER)
	# …and the capstone, AFTER the bodies it lands on top of (§19.6).
	_capstone_if_due(type_key, tier)
	loop_changed.emit()
	return landed

# THE SECOND OF A GAME'S TWO BODIES (§19.4). Returns its instance
# handle, or 0 when there is nothing to roll — an empty goal-enemy roster, where
# the game still gets its first one.
#
# It used to be THE ESCORT, and the difference is not only the name. An escort
# was a companion: a body attached to the game's own enemy, rolled because that
# enemy had arrived. §19.4 keeps the number and drops the relationship — two
# bodies walk on at the back column, both carry their own goal, both are old
# goals from the moment they land, and beating the game answers for neither of
# them on its own. What used to be "the enemy and its escort" is "the two bodies
# this node stands up".
#
# THE AMULET'S BOSS GETS NONE OF THIS (a Champion node's didn't either, until
# §19.10 retired the node kinds), which reverses the old boss-escort rule.
# That rule was taken when every ordinary game put two bodies down and a solo
# boss made the run's biggest round its emptiest board; §19.4 overrules it,
# because a boss of the current tier is a heavy enough board on its own and the
# every-third-spawn capstone already puts bosses onto boards carrying other
# things. `choose_game`'s `with_second_body` is what decides it.
#
# Either body is a body like any other from the moment it lands: it walks,
# strikes, takes a bomb, carries its own goal, and drops its own item when that
# goal is cleared.
func _spawn_second_body(primary: GoalEnemyData, game_type: StringName, tier: int) -> int:
	if primary == null:
		return 0
	var typ: StringName = game_type if game_type != &"" else primary.game_type
	var t: int = tier if tier >= 0 else primary.tier_index()
	var second: GoalEnemyData = roll_second_body(typ, t, primary)
	if second == null:
		return 0
	var inst: int = _next_instance
	_next_instance += 1
	# Same spawn as everything else, so a body that cannot fit at the back column
	# waits off-grid and walks on as space frees — a big enemy taking the whole
	# back row delays the second one rather than teleporting it past.
	_add_to_grid(inst, second, effective_health(second), _spawn_statuses())
	return inst

# Take the bodies that arrived with the game in play back off the board.
#
# Only ever called where that game is SUPERSEDED, never where it is reported:
# from the report on they are ordinary followers, and reaching back for them
# would delete bodies the player now owes goals to.
func _clear_arrivals() -> void:
	# A COPY, because _take_off_board erases the handle it just removed from
	# `arrivals` — walking the live array skips every other handle, which left the
	# second body standing exactly where a Scramble was supposed to take it.
	for inst in arrivals.duplicate():
		var idx: int = _index_of(int(inst))
		if idx >= 0:
			_take_off_board(idx)
	arrivals.clear()

# --- shields = the armour a game grants (§3) -------------------------------

# How many shields selecting `game` grants: the long haul of a Traditional
# roguelike is worth more cover than anything else.
#
# A Fracture cuts it (docs/fracture-design.md §3): here, so the choosing card,
# the selection screen and the grant itself cannot disagree.
func shields_for_game(game: GameData) -> int:
	if game != null and game.type == GameData.GameType.TRADITIONAL:
		return Fracture.shields(SHIELDS_TRADITIONAL)
	return Fracture.shields(SHIELDS_PER_GAME)

# Selecting a game hands the player their armour for it. Adds the grant on top of
# whatever is carried (a shield from Anchor bought before this point still
# counts), then announces the selection so items hooked on "when a game is
# selected" — Anchor's +1 Shield — land on top of the grant. Returns the base
# grant, before those items add to it.
func grant_selection_shields(game: GameData) -> int:
	var n: int = shields_for_game(game)
	GameState.shields += n
	TriggerBus.game_selected.emit({"game_id": game.id if game != null else &"",
		"shields": n})
	loop_changed.emit()
	return n

# --- a lost run: the turn it buys, and taking it back (§3) ------------------
#
# THE BANNER ABOVE USED TO COVER ALL OF THIS. `shields = the armour a game
# grants` sat over two shield functions and then thirteen more that are the
# ATTEMPT system — the tick, the turn it buys, the snapshots, the undo — which
# is why the seam table read 35 shared vars against a heading about armour: a
# snapshot touches everything, and that is its job rather than a sign of
# tangle. Shields and lost runs used to BE the same mechanic (three ticks and
# your shields were gone); they were separated in §3 and the heading never
# was. Its state is declared under `the attempt tracker's state` above.

# The lost runs logged against the game in play.
func attempts() -> int:
	return attempt_costs.size()

# Whether a lost run can be logged at all: there has to be a game in play to be
# losing runs of, and a run still going to lose them in. Asked by the overworld so
# the board can be ready to animate before the tick lands.
#
# THE BOARD HAS NO SAY IN THIS. It used to read `arrivals`, which made an empty
# board an empty answer: clear the two bodies a game walked on with — a wand does
# it in one zap — and the button went dead mid-game with nothing said. An empty
# stack is a turn in which nobody acts (see log_attempt), not a refusal.
func can_log_attempt() -> bool:
	return not run_over and game_in_play

# ONE LOST RUN at the game being played (§3): THE ENEMIES TAKE A TURN. That is
# the whole cost — they swing and close in, which can kill, same as an enemy hit
# at the end of a game. Refused when no game is in play or the run is already
# over. Returns "turn", or "" when nothing was logged.
#
# IT DOES NOT SPEND A SHIELD. Shields used to be the tries themselves — three
# ticks and they were gone — which made them two things at once: a count of
# attempts and a wall against damage. They are only the wall now (see _take_hit),
# and a lost run is only a turn. So there is no limit on how many times you may
# fail at a game; what there is, is a board that is one turn closer every time you
# do, and the tries you never spent are the armour you meet it with.
#
# A BOARD WITH NOTHING ON IT CHARGES NOTHING, and that is the design rather than
# an oversight: the turn is the cost, so a stack that has been cleared has nothing
# to take. The tick is still logged — it is what the escape hatch counts (§3) and
# what the tracker draws — it simply resolves to a turn in which nobody acts.
func log_attempt() -> String:
	if not can_log_attempt():
		return ""
	# Taken BEFORE anything swings, because everything the turn is about to do —
	# the Health, the ground it walks onto, a trinket the hit shatters — is what
	# the undo has to put back (see _run_snapshot).
	_attempt_snapshots.append(_run_snapshot())
	_sat_out_stunned.clear()
	# One entry per tick, all of them "turn" now that there is only one thing a
	# tick can cost. Kept as the list rather than collapsed to a count because it
	# is what a save writes and what an older save reads back — and because the
	# three attempt lists are indexed in lockstep (see _clear_attempts).
	attempt_costs.append("turn")
	# Nothing to record: what a turn minted is inside the snapshot the undo
	# restores. Kept in step all the same, and an old save's payouts are still
	# read back into it.
	_attempt_payouts.append(0)
	# THE ITEM HOOK, before the board takes its turn: what an item hands out for a
	# lost run (Ripple Basin's Temporary Shield) is armour against the swing this
	# very tick is about to buy, not a consolation after it. Inside the snapshot
	# taken above, so an undone try takes the grant back with it.
	#
	# IT USED TO FIRE AFTER THE TURN while this comment said before, so the shield
	# only ever covered the NEXT lost run's swing. The owner ruled for the comment
	# (docs/turn-order.md §3); test_potion_items pins it with a body in reach.
	TriggerBus.run_lost.emit({
		"attempt": attempt_costs.size(), "goals_met": goals_met_this_game,
	})
	last_attempt_turn = attempt_turn()
	# …and then the chance of a body walking on (§3.2). AFTER the turn, so it walks
	# on at the back and acts from the next lost run like any other arrival.
	if not run_over:
		last_attempt_turn["lost_run_spawn"] = _roll_lost_run_spawn()
	# HUNGER (docs/players-design.md §4): a run lost on an empty stomach costs
	# Health too. After the turn, so the board's blow lands first. ☠
	if not run_over:
		HungerSystem.run_lost()
	_sat_out_stunned.clear()
	attempt_logged.emit("turn", false)
	loop_changed.emit()
	return "turn"

# The chance the NEXT lost run stands a body up (§3.2), 0..1 — LUCK INCLUDED, so the
# number the tracker button and the boss warning quote is the number that gets
# rolled (Stats.effective_chance, the same promise the event buttons keep).
func lost_run_spawn_chance() -> float:
	return Stats.effective_chance(lost_run_spawn_rung() * 100.0, Stats.Favour.LOW) / 100.0

# The ladder's own chance on the rung the next lost run stands on, before Luck.
func lost_run_spawn_rung() -> float:
	if lost_run_spawn_ladder.is_empty():
		return 0.0
	return float(lost_run_spawn_ladder[clampi(lost_run_spawn_step, 0,
		lost_run_spawn_ladder.size() - 1)])

# ROLL THE LOST-RUN SPAWN (§3.2): on a hit, one body of the game in play's type at
# the run's tier walks on at the back column and the chance drops back to its
# first rung; on a miss the chance climbs a rung. Returns the new body's instance,
# or 0 when nothing walked on.
#
# IT IS A SPAWN EVENT, like every other spawn (§19.6): it ticks the ladder, and
# when it is the fourth the tier steps, the board grows OUTWARD (a back column and
# a bottom row — every body keeps its square) and a boss walks on with it, mid-
# game. The board says so in advance: the strip above the grid warns while the
# next spawn is a difficulty up (BattlefieldView._refresh_pressure). Rolled first,
# placed second, as `_land_end_of_game_bodies` does, so the body lands on the
# grown board's back column. Not one of `arrivals`: a Scramble cannot scrub it.
#
# LUCK LEANS ON IT (Stats.roll_chance, Favour.LOW — a body walking on is the bad
# outcome): each point of Luck is a coin, each heads one more roll, and the body
# only walks on if EVERY roll hits. So 2 Luck turns the 50% rung into about 28%,
# and the opening 25% into about 10%.
# Negative Luck points the same machine the other way. The guaranteed last rung
# stays guaranteed — every roll of a certainty hits — so Luck shortens a bad
# evening's streak of free losses but never removes the ladder's ceiling. The rng
# is seeded off the global one so a test that seeds `seed()` still gets one answer
# (Stats.run_rng).
func _roll_lost_run_spawn() -> int:
	var rng: RandomNumberGenerator = Stats.run_rng()
	if not Stats.roll_chance(rng, lost_run_spawn_rung() * 100.0, Stats.Favour.LOW):
		lost_run_spawn_step = mini(lost_run_spawn_step + 1, maxi(0, lost_run_spawn_ladder.size() - 1))
		return 0
	lost_run_spawn_step = 0
	var game: GameData = Data.get_game(GameState.current_game_id)
	var type_key: StringName = game_type_key(game)
	var tier: int = RunDifficulty.current_tier()
	var enemy: GoalEnemyData = roll_enemy(type_key, tier)
	if enemy == null:
		return 0
	_count_spawn_event()
	var inst: int = spawn_to_stack(enemy)
	if inst > 0:
		var msg: String = "%s walked on after the lost run." % enemy.display_name
		GameLog.add(msg, UITheme.DANGER)
		Notifications.notify(msg, UITheme.DANGER)
	# …and the capstone, AFTER the body it lands on top of (§19.6).
	_capstone_if_due(type_key, tier)
	return inst

# Whether a lost run right now could be the spawn that brings the next boss —
# the next spawn event is a difficulty up, a game is in play, and the rung the
# next lost run stands on can spawn at all. What the board's warning reads.
func lost_run_may_bring_boss() -> bool:
	return game_in_play and not run_over \
		and RunDifficulty.spawns_to_boss(GameState.spawn_events) == 1

# THE TURN A LOST RUN COSTS (§3), in the same shape and through the same resolver
# one turn of a reported game uses — because it is one of those turns, and a
# second implementation of "the front line swings and the field closes up" is a
# second place for Strength, stuns, fire tiles and the off-grid queue to be
# handled differently.
#
# Only the STUNNED hold their fire — among them any body whose goal the player
# already met this game and which lived through the hit (§7.2). Every other body
# in the front column swings — and the
# shields standing at that moment stop what they stop (§3), exactly as they would
# at the end of a reported game.
#
# Public because the dev panel and the text harness want the same beat without
# having to fake a tracker tick around it.
func attempt_turn() -> Dictionary:
	var res := {
		"attacks": [], "turn_frames": [], "defeats": [], "drops": 0,
		"damage_taken": 0, "blocked": 0, "hp": GameState.hp,
		"turns": ATTEMPT_TURNS, "attempt": true,
		"intents": [], "riders": [], "thefts": [], "escapes": [], "faded": [],
		# …and `risen` is a Restless Remains corpse getting back up, which the
		# player must not have to infer from the board having changed.
		"risen": [],
	}
	# WHOEVER YOU HAVE ALREADY ANSWERED FOR AND LEFT STANDING IS STUNNED (§7.2), and
	# a stunned body neither swings nor walks. The stun was laid the moment the goal
	# was ticked, so `_resolve_enemy_turn` has nothing extra to ask.
	# The board is about to move, so the picture of the last swing goes now.
	last_strike = {}
	for turn in range(ATTEMPT_TURNS):
		if run_over:
			break
		_resolve_enemy_turn(turn, res)
		(res["turn_frames"] as Array).append(_board_snapshot())
	res["hp"] = GameState.hp
	res["run_over"] = run_over
	# THE SWEEP THAT COVERS EVERY WRITE SITE. A turn is where bodies are mutated
	# most — walked, hit, stunned, faded, stolen from, summoned beside — and a
	# stray key written by any of it is still sitting on the body now. Checking the
	# stack here rather than at each of the ~49 assignment sites costs one pass
	# over a handful of bodies and catches the sites that do not exist yet.
	_check_stack("end of turn")
	return res

# Everything an enemy turn can move, held so a mis-ticked try can be put back.
#
# A turn is not a number that can be handed back the way a shield is: it walks
# bodies across the board, burns the ground under them, breaks the trinkets that
# break on a hit (§8.1) and pays out whatever losing Health pays out. So the undo
# is a RESTORE rather than a refund, and this is its scope: the board in full
# (GameLoop2's own serialize, which is what a save is written from), and the
# handful of run resources a swing reaches — Health, the purse it may have minted,
# both shield pools, the chests a trigger banked, the player's own statuses, and
# the inventory the hit may have thinned.
#
# `inventory` holds the ItemData REFERENCES, not ids: they are the same shared
# resources `Data` serves, so putting the array back is putting the items back,
# and _recompute_item_bonuses re-derives everything they were contributing.
func _run_snapshot() -> Dictionary:
	return {
		"loop": _loop_snapshot(),
		"state": GameState.snapshot_run_resources(),
	}

func _restore_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	# The board first: restoring the run's resources re-derives the item bonuses,
	# and sync_grid_bounds rides that — so the bodies want to be back on the board
	# before anything can resize it under them.
	_restore_loop_snapshot(snap.get("loop", {}))
	GameState.restore_run_resources(snap.get("state", {}))
	# The spawn counter came back with the loop; the board's size follows it.
	sync_grid_bounds()

# The loop's own state, copied IN MEMORY rather than through serialize/restore.
# The same fields the save writes, but each held as the object it is: a save
# names an enemy by id and looks it up again on load, which is right for a file
# and wrong for an undo — a body the catalog has stopped serving would vanish
# rather than come back, and a round trip through JSON shapes is work an undo
# does not need to do. `duplicate(true)` copies the nested containers and leaves
# the GoalEnemyData references alone, which is exactly the split wanted: the
# entry is a new dictionary, the enemy in it is the same enemy.
func _loop_snapshot() -> Dictionary:
	var bodies: Array = []
	for entry in stack:
		bodies.append((entry as Dictionary).duplicate(true))
	return {
		"stack": bodies,
		"arrivals": arrivals.duplicate(),
		# Carried for completeness rather than because a turn can change it: a turn
		# never hands a game in. Left out, an undo would still restore the right
		# value; kept in, the snapshot is the whole of the game-in-play state and
		# nothing has to remember which half of it a turn is allowed to touch.
		"game_in_play": game_in_play,
		"tiles": tiles.duplicate(true),
		"tiles_top": tiles_top.duplicate(true),
		"units": units.duplicate(true),
		"drops": drops.duplicate(true),
		# Undoing a turn that killed something has to un-bank what it earned, or the
		# undo would mint chest points out of a fight that no longer happened. The
		# breakdown rides along for the same reason and in the same breath: a face
		# left in the list after its kill was taken back is a haul screen crediting
		# a body that is standing on the board again.
		"chest_points": chest_points,
		"chest_point_sources": chest_point_sources.duplicate(),
		"boss_chests": boss_chests.duplicate(),
		"bashed": bashed.duplicate(),
		"transmuted": transmuted.duplicate(),
		"run_over": run_over,
		"won": won,
		"defeated_count": defeated_count,
		"games_beaten": games_beaten,
		"attempt_costs": attempt_costs.duplicate(),
		"attempt_payouts": _attempt_payouts.duplicate(),
		"hurt_this_game": hurt_this_game,
		"lost_run_spawn_step": lost_run_spawn_step,
		# A lost run's spawn ticks the tier ladder (§3.2), so taking the turn back
		# takes the tick back — and with it any board growth it caused.
		"spawn_events": GameState.spawn_events,
		# What the checklist has already answered for (§2.1). A lost run's turn can
		# kill a body a confirmed goal had engaged, so undoing the turn has to put
		# the record back alongside the board.
		"cleared_this_game": cleared_this_game.duplicate(),
		"instead_this_game": instead_this_game.duplicate(),
		"answered_this_game": answered_this_game.duplicate(),
		"goals_met_this_game": goals_met_this_game,
		"defeated_this_game": defeated_this_game,
		"answered_rows": answered_rows.duplicate(),
		"armed_rows": armed_rows.duplicate(),
		"claimed_event_goals": claimed_event_goals.duplicate(true),
		"ghosts": _ghosts.duplicate(true),
		# A lost run's turn can kill a body, which puts a face in the graveyard and
		# may leave Undying owing one back (§7.6). Undoing the turn has to take both
		# away again, or the undone kill would still be raisable by a Necromancer.
		"graveyard": graveyard.duplicate(),
		"pending_revivals": pending_revivals.duplicate(true),
		# The ledger goes back with `answered_rows`, for the same reason: a turn
		# undone is a resolution undone, and a line about a goal the run no longer
		# holds as met would be the panel telling the player something untrue.
		"completed_goals": completed_goals.duplicate(true),
		"next_instance": _next_instance,
		"last_result": last_result.duplicate(true),
	}

func _restore_loop_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	stack.clear()
	for entry in snap.get("stack", []):
		stack.append((entry as Dictionary).duplicate(true))
	arrivals = (snap.get("arrivals", []) as Array).duplicate()
	game_in_play = bool(snap.get("game_in_play", game_in_play))
	tiles = (snap.get("tiles", {}) as Dictionary).duplicate(true)
	tiles_top = (snap.get("tiles_top", {}) as Dictionary).duplicate(true)
	units = (snap.get("units", {}) as Dictionary).duplicate(true)
	drops = (snap.get("drops", {}) as Dictionary).duplicate(true)
	chest_points = int(snap.get("chest_points", 0))
	chest_point_sources = (snap.get("chest_point_sources", []) as Array).duplicate()
	boss_chests = (snap.get("boss_chests", []) as Array).duplicate()
	bashed = (snap.get("bashed", []) as Array).duplicate()
	transmuted = (snap.get("transmuted", {}) as Dictionary).duplicate()
	run_over = bool(snap.get("run_over", false))
	won = bool(snap.get("won", false))
	defeated_count = int(snap.get("defeated_count", 0))
	games_beaten = int(snap.get("games_beaten", 0))
	attempt_costs = (snap.get("attempt_costs", []) as Array).duplicate()
	_attempt_payouts.clear()
	for paid in snap.get("attempt_payouts", []):
		_attempt_payouts.append(int(paid))
	# The escape gate goes back with the swing that opened it: undoing the tick
	# whose turn first got through has to close the door again, or the undo would
	# leave the player holding a way out they no longer paid for (§3.2).
	hurt_this_game = bool(snap.get("hurt_this_game", false))
	lost_run_spawn_step = int(snap.get("lost_run_spawn_step", 0))
	GameState.spawn_events = int(snap.get("spawn_events", GameState.spawn_events))
	cleared_this_game = (snap.get("cleared_this_game", {}) as Dictionary).duplicate()
	instead_this_game = (snap.get("instead_this_game", {}) as Dictionary).duplicate()
	answered_this_game = (snap.get("answered_this_game", {}) as Dictionary).duplicate()
	goals_met_this_game = int(snap.get("goals_met_this_game", 0))
	# …and the kill gate with it: undoing the turn that felled the third body has to
	# close the door again, exactly as it closes the hit gate above.
	defeated_this_game = int(snap.get("defeated_this_game", 0))
	answered_rows = (snap.get("answered_rows", {}) as Dictionary).duplicate()
	armed_rows = (snap.get("armed_rows", {}) as Dictionary).duplicate()
	claimed_event_goals = (snap.get("claimed_event_goals", []) as Array).duplicate(true)
	_ghosts = (snap.get("ghosts", {}) as Dictionary).duplicate(true)
	graveyard = (snap.get("graveyard", []) as Array).duplicate()
	completed_goals = (snap.get("completed_goals", []) as Array).duplicate(true)
	pending_revivals = (snap.get("pending_revivals", []) as Array).duplicate(true)
	# The instance counter goes back too: a body defeated by the turn is about to
	# stand on the board again, and an id handed out since would then be a second
	# body wearing the same one.
	_next_instance = int(snap.get("next_instance", _next_instance))
	last_result = (snap.get("last_result", {}) as Dictionary).duplicate(true)

# Whether the last logged try can be taken back. A turn can only be taken back by
# the session that played it: its snapshot is runtime-only (see
# `_attempt_snapshots`), so a run reloaded mid-game answers false here rather than
# half-undoing something. Nothing on the page offers the take-back any more — the
# overworld's undo button is gone (§3) — so this is the loop's own guard.
#
# An OLD save may carry ticks that cost a shield, from when a try spent one. Those
# are refundable without a snapshot, and undo_attempt still hands the shield back.
func can_undo_attempt() -> bool:
	if run_over or attempt_costs.is_empty():
		return false
	if String(attempt_costs[attempt_costs.size() - 1]) != "turn":
		return true
	return not _attempt_snapshots.is_empty() and not (
		_attempt_snapshots[_attempt_snapshots.size() - 1] as Dictionary).is_empty()

# Take back the last logged try, putting back exactly what it did — the tracker is
# a hand-driven counter, so a mis-click has to be reversible. Refused once the run
# is over (a run ended by that tick stays ended), and refused for a turn there is
# no snapshot of (can_undo_attempt). Returns the cost it undid.
func undo_attempt() -> String:
	if not can_undo_attempt():
		return ""
	var cost: String = String(attempt_costs.pop_back())
	# Only an OLD save records anything in these two: a payout from when a try
	# could cost Health directly, and a shield from when a try spent one. A tick
	# logged by this build costs a turn, and everything a turn did rides its
	# snapshot. Popped alongside the cost either way, so a try's winnings can only
	# ever be clawed back once and only by its own undo.
	var payout: int = int(_attempt_payouts.pop_back()) if not _attempt_payouts.is_empty() else 0
	var snap: Dictionary = _attempt_snapshots.pop_back() if not _attempt_snapshots.is_empty() else {}
	if cost == "shield":
		GameState.shields += 1
	elif cost == "bonus":
		GameState.bonus_shields += 1
	else:
		# The snapshot was taken before the try was logged, so it also rewinds the
		# tracker itself — which is why the pops above are the same lists this is
		# about to overwrite with identical, one-shorter copies. The SNAPSHOT list
		# is deliberately not in it: the tries before this one still have theirs,
		# and undoing the second of two turns must not make the first un-undoable.
		_restore_snapshot(snap)
		last_attempt_turn = {}
	if payout > 0:
		GameState.change_gold(-payout)
	attempt_logged.emit(cost, true)
	loop_changed.emit()
	return cost

# The three attempt lists, dropped as one. They are indexed in lockstep by
# log_attempt and popped in lockstep by undo_attempt, so anything that closes out
# a game's tries has to drop all three — a payout or a snapshot left behind
# outlives the try it belonged to and is then handed to the NEXT one's undo.
func _clear_attempts() -> void:
	attempt_costs.clear()
	_attempt_payouts.clear()
	_attempt_snapshots.clear()
	lost_run_spawn_step = 0
	last_strike = {}

# Close the book on what was answered during a game (§2.1). SEPARATE from
# _clear_attempts, and deliberately so: the tracker is finished the moment the
# enemies have swung, but this record is still being read after that — step 3
# asks it whether any goal was completed — so it is cleared at the very end of
# beat_game rather than in the middle of it.
func _clear_game_record() -> void:
	cleared_this_game.clear()
	instead_this_game.clear()
	answered_this_game.clear()
	goals_met_this_game = 0
	defeated_this_game = 0
	answered_rows.clear()
	# ARMED BUT NEVER CLAIMED. A bonus ticked against a body whose own row was
	# never ticked expires with the game, which is the point of arming rather than
	# paying: the reward is for a body you finished with, and you did not.
	armed_bonuses.clear()
	# The winning-run rows go with them, and by the time this runs the report has
	# already read and cashed whatever was armed (_resolve_status_claims). A tick
	# is a claim about the game just handed in; the next game asks again.
	armed_rows.clear()
	# Freeze's rows were paid at step 1b; the ice they left stays.
	armed_every_game.clear()
	frozen_this_game.clear()
	claimed_event_goals.clear()
	_ghosts.clear()

# --- how much a body has to be answered for --------------------------------

# How many goal completions it takes to defeat `enemy`: its sheet Health (1 for
# all current content) plus the player's enemy_health item bonus (Alien Baby +1,
# so its enemies need TWO goal completions). At least 1.
func effective_health(enemy: GoalEnemyData) -> int:
	if enemy == null:
		return 1
	return maxi(1, int(enemy.health) + GameState.enemy_health_bonus())

# --- amulet pressure: how fast the stack moves (§7.4) ----------------------

# Hops from where the player stands to the Amulet over the map AS IT STANDS, or
# -1 when there is no route (or no amulet yet — every headless test starts
# there). The AMULET PRESSURE is priced on this, and the board's difficulty
# strip, each card's route badge and pace row (Overworld2.steps_to_amulet) and
# the overlay read the same BFS, so the number the board shows and the number
# the loop resolves on are one number.
#
# A BASHED GAME IS NOT A WAY THROUGH (the owner, 11 Dec 2026: "It's not on the
# map so why would it count"). It is never offered again, so a road through it
# is one the run cannot walk, and the pressure measures how far the run really
# is. Bashing a game on the shortest road makes the road longer and eases the
# pressure with it; bashing every road shut reads as no route, and so Distant.
func hops_to_amulet() -> int:
	# The GOAL: the start, once a Collapse has the Amulet being carried home.
	var amulet: StringName = GameState.goal_game_id()
	var here: StringName = GameState.current_game_id
	if amulet == &"" or here == &"":
		return -1
	if here == amulet:
		return 0
	var dist: Dictionary = RunGraph.open_distances(amulet, here)
	return int(dist[here]) if dist.has(here) else -1

# The AMULET PRESSURE where the run is standing (§7.4): how many bodies the end
# of a game stands up here before the defeated-nothing and escape surcharges — 0
# out in the wilds, up to 2 on the Amulet's doorstep (see RunDifficulty for the
# ladder and why it exists). end_of_game_price is the whole bill.
func pressure() -> int:
	return RunDifficulty.pressure_for_hops(hops_to_amulet())

# Where every body on the board stands right now, as instance -> Vector2i(col,
# row). Snapshotted after each turn so the board can play the turns back one at a
# time instead of teleporting everyone to their final square (see
# BattlefieldView.animate_resolve).
func _board_snapshot() -> Dictionary:
	var out: Dictionary = {}
	for entry in stack:
		out[int(entry.get("instance", 0))] = Vector2i(
			int(entry.get("col", offgrid_col())), int(entry.get("row", 0)))
	return out

# --- Resolving a game -----------------------------------------------------

# Resolves beating the game in play. `fulfilled_instances` are the bodies whose
# goals you cleared while playing it — all of them, whether they walked on this
# game or ten ago (§2). `claims` carries the STATUS side of
# the same self-report (§13), and is optional so every pre-status call site still
# reads correctly:
#   {"status_goals": [objective_key, ...],                   player buffs met
#                                        one key per ROW ticked, which is a status
#                                        id for the permanent bucket and "id#N" for
#                                        one borrowed application of it (§5.4)
#    "bonuses": [{"instance": int, "status": status_id}, …]   enemy bonuses claimed
#    "instead": [{"instance": int, "status": status_id}, …]}  goals met the OTHER
#                                                            way (§13, Burn)
# An `instead` claim clears the body like a met goal does — same hit, same drop —
# but it is a SEPARATE list because the enemy's own condition was never set: the
# caller must not record it as a beat, and a player clause riding that goal was not
# satisfied by it. Keeping the two apart is what makes both of those the default.
# Returns last_result:
#   {beaten, defeats:[enemy...], drops:int,
#    attacks:[{instance, turn, damage|stunned|goal_hit}],
#    turns:int, turn_frames:[{instance: Vector2i(col,row)}, ...],
#    damage_taken, blocked, hp, shields, shields_expired, attempts, stack_size,
#    status_rewards:int, statuses_ticked:[status_id...],
#    instead_cleared:[instance...], status_penalties:[{status, damage, blocked}],
#    run_over, won}
# `blocked` is what the unspent shields absorbed; `shields_expired` is what was
# left over afterwards and went away with the game (§3); `shields_left` is every
# Shield still standing as the game ended, Temporary or not (Knight Cap). `turns` is how many
# turns the board took at the end of the game — 0, since a report moves nobody
# (§7.4); only Predatory Scent's extra turn (§7.6) lands one — while
# `turn_frames` holds the board after each so the view can replay them in order.
# `end_spawns` is how many bodies the end of the game stood up (§19.5).
# `clear_advertised` is a convenience for callers that have no report checklist to
# read — the text harness, and the tests that just want "and I did the goal of the
# thing that walked on here". It adds the body the card ADVERTISED (arrivals[0])
# to `fulfilled_instances`, and only that one: the node's second body is a second
# goal you owe (§19.4), and a flag that cleared it too would hand the player a
# free kill for every game played.
#
# The overworld passes false and lists everything itself, because on its checklist
# the arrivals are ordinary rows it cannot tell from the followers — which is the
# whole point.
# `road_spawns` is the ONE thing that can waive step 5 below — the bodies the end
# of a game stands up (§19.5). It is false for exactly one report: a teleport off
# a game in play (Overworld2.loot_teleport). Everything else about that report is
# unchanged — the game is still not credited — because what the loot bought was
# the DOOR, and a door you are pulled through is not a game handed in. See the
# escape's own comment for why the ordinary escape still pays, and pays more.
#
# It does not touch 2a: Predatory Scent is a body's own ability reacting to an
# evening you did nothing with (§7.6), not the road's price for the road.
#
# `won` says the game's own goal was met, which is half of what the Fracture's
# extra turn needs (an escape is the other half, docs/fracture-design.md §3).
# False by default, so a caller that does not say is never charged one.
func beat_game(clear_advertised: bool = false, fulfilled_instances: Array = [],
		claims: Dictionary = {}, road_spawns: bool = true,
		escaped: bool = false, won: bool = false) -> Dictionary:
	var res := {
		"beaten": true, "defeats": [], "drops": 0, "attacks": [],
		"turns": 0, "turn_frames": [],
		"damage_taken": 0, "blocked": 0, "hp": GameState.hp,
		"shields": GameState.shields, "shields_expired": 0, "shields_left": 0,
		"attempts": attempts(), "stack_size": stack.size(),
		"status_rewards": 0, "statuses_ticked": [], "every_game_paid": [],
		"instead_cleared": [], "status_penalties": [], "tiles_expired": [],
		"statuses_worn": [],
		"statuses_expired": [],
		# What the ABILITIES did with the turns below (§7.6), each in its own list
		# so the resolve log can say it in the right words: `intents` is a body
		# spending its turn on something other than you, `riders` what a landed
		# swing dragged along with it, `thefts` what left your pockets, `escapes` a
		# thief that got away with it, `faded` a body whose clock ran out.
		"intents": [], "riders": [], "thefts": [], "escapes": [], "faded": [],
		"run_over": run_over, "won": won,
	}
	if run_over:
		last_result = res
		return res
	_sat_out_stunned.clear()
	games_beaten += 1

	# 0. STATUS PAYOUTS, before anything is removed from the board. An enemy bonus
	#    is claimed against a body that step 1 or step 3 may be about to defeat, so
	#    the claim has to be resolved while that body still exists — otherwise
	#    clearing an enemy's goal and its bonus in the same game would silently
	#    swallow the bonus.
	res["status_rewards"] = _resolve_status_claims(claims)

	# 1. GOALS MET THIS GAME, all of them, in one pass. Each takes one hit; a body
	#    is defeated (and drops) only when its Health reaches 0, and a survivor (an
	#    Alien-Baby-buffed enemy on its first of two hits) stays on the board but —
	#    its goal engaged this game — holds its fire for every turn of step 2.
	#
	#    ONE LIST, no special case. The bodies that arrived with this game are in
	#    it on exactly the same terms as a follower you have owed since three games
	#    ago, because that is what they are (§7.2, `arrivals`): clearing a goal is
	#    clearing a goal, whatever walked on when.
	var to_hit: Array = []
	if clear_advertised and not arrivals.is_empty():
		to_hit.append(int(arrivals[0]))
	for inst in fulfilled_instances:
		if not to_hit.has(int(inst)):
			to_hit.append(int(inst))
	# GOALS MET THE OTHER WAY (§13, Burn's `instead`). They take the same hit off
	# the same list — a body cleared by skipping items in the real game is as
	# cleared as one whose goal you did — but they are counted separately, because
	# the enemy's own condition was never set: nothing about this is a fact about
	# the goal, so it must not tick a player clause that rode it (step 3) and the
	# caller must not bank it as a beat.
	#
	# What it IS is engagement: a survivor is STUNNED exactly as one whose goal you
	# did would be, because the player paid something real for the hit either way.
	var instead_cleared: Array = _resolve_instead_claims(claims)
	res["instead_cleared"] = instead_cleared
	# A GOAL ALREADY ANSWERED FOR COUNTS (§2.1). Ticking one mid-game resolves it
	# on the spot, so by the time the report runs there is nothing left of it to
	# hit — but the game is still one in which a goal was completed, and a clause
	# riding that goal has to tick for it.
	var goals_completed: bool = not to_hit.is_empty() or goals_met_this_game > 0
	for inst in instead_cleared:
		if not to_hit.has(int(inst)):
			to_hit.append(int(inst))

	# …and a survivor of one is STUNNED (§7.2). Everything ticked mid-game was
	# stunned when it was ticked (`fulfill`); the loop below stuns whatever survives
	# its hit at the report, in time for any extra turn that follows (2a). Those
	# stacks are what the next game's first lost runs are spent against.
	for inst in to_hit:
		var idx: int = _index_of(int(inst))
		if idx < 0:
			continue
		# GOAL_HIT is one point of damage — the unit every hit in this game is
		# measured in — put through the same resolver a bomb uses, so a Marked
		# enemy dies to a goal it would otherwise have survived and a Dexterity
		# one spends a shield instead of dying.
		var e: GoalEnemyData = stack[idx]["enemy"]
		# Where it is standing, read BEFORE the hit: a lethal one takes the body off
		# the board, and the square it fell in is where its loot goes (§8.2).
		var fell: Vector2i = _drop_cell_of(stack[idx])
		var rift: bool = is_rift_body(stack[idx])
		if _damage_enemy(idx, GOAL_HIT):
			_defeat(e, true, res, fell, true, rift)
			# Its goal BEATEN — not cleared Burn's way, which is not a beat — with
			# Freeze's row ticked: it freezes where it stood.
			if fulfilled_instances.has(inst) or not instead_cleared.has(inst):
				_freeze_remains(int(inst))
		else:
			_stun_survivor(int(inst))
	# 1b. FREEZE'S EVERY-GAME ROWS PAY (the owner, 29 Nov 2026): each body still
	#     standing with its row ticked takes its Stun now, in time to sit out any
	#     extra turn below (2a, 2a').
	_pay_every_game_rows(res)
	# WHAT THE END OF THIS GAME STANDS UP (§19.5), priced HERE and paid at step 5.
	# Here because it is the last moment the game is still in play —
	# `end_of_game_price` answers 0 for a game that is not, and the line below is
	# what ends it — and after step 1, whose defeats are what waive the
	# defeated-nothing surcharge.
	var spawns_owed: int = (int(end_of_game_price(escaped)["bodies"])
		if road_spawns else 0)
	# The game is over, so whatever arrived with it is released: those bodies
	# survived the game they spawned at, and are now ordinary followers that the
	# NEXT game's Scramble may not touch. The game itself stops being in play at
	# the same beat — this is the hand-in, and escaping a game comes through here
	# too (Overworld2.escape_game reports).
	arrivals.clear()
	game_in_play = false

	# 2. NO TURNS (§7.4). Handing a game in does not move the board — the only
	#    thing that does is losing runs at it (attempt_turn, §3.2). What closing on
	#    the Amulet costs is BODIES, stood up at step 5, not turns: the extra turns
	#    this step used to run are retired.
	#
	# 2a. PREDATORY SCENT (§7.6). A body that smells a bad evening takes ONE MORE
	#     turn — and only when the player had a status goal to meet and met none of
	#     them. Both halves are the ability: a run carrying no status goals is not
	#     being punished for failing at one, and meeting any of them calls the dogs
	#     off for the whole game.
	#
	#     It runs as a turn of its own rather than by bumping `turns`, because it
	#     is not the board's pace changing — it is two or three specific bodies
	#     getting a free swing, and the resolve animation has to be able to say so.
	var hunters: Array = _predators(claims)
	if not hunters.is_empty() and not run_over:
		res["predators"] = hunters.duplicate()
		res["turns"] = 1
		# An EXTRA turn, so a Censer holds the front line out of it (§8.2).
		_resolve_enemy_turn(0, res, hunters, true)
		(res["turn_frames"] as Array).append(_board_snapshot())

	# 2a'. THE FRACTURE'S EXTRA TURN (docs/fracture-design.md §3): from Fracture 8
	#     the whole board takes one more turn after a game BEATEN or ESCAPED — not
	#     one missed, and not a teleport out, which is not a game handed in (the
	#     same reason it skips step 5). An EXTRA turn, so the Censer holds the
	#     front line out of it like any other.
	if Fracture.extra_turn() and (won or escaped) and road_spawns and not run_over:
		res["fracture_turn"] = true
		res["turns"] = int(res["turns"]) + 1
		_resolve_enemy_turn(int(res["turns"]) - 1, res, [], true)
		(res["turn_frames"] as Array).append(_board_snapshot())

	# 2b. THE STATUSES' OWN BILL, once the enemies have finished swinging. Burn's 3
	#     damage lands at the END of the game and after the attacks (§13) — it is
	#     what a burn costs for a game you spent taking every item offered, and it
	#     arrives while the shields are still standing, so one of them stops it
	#     outright before it reaches Health.
	_resolve_status_demands(claims, res)

	# 2c. THE CURSES' OWN BILL (docs/loot-passives.md §18), at the same moment and
	#     for the same reason as 2b: the game's Temporary Shields still stand, so
	#     Decay's 1 damage is a hit one of them can stop. Regret's Health it costs
	#     is not a hit. Not on an escape — an escape is not a game finished.
	if not escaped:
		TriggerBus.game_ending.emit({"res": res})

	# A NEW GAME GETS A NEW FIRST PIECE (docs/loot-passives.md §8). Echo Form copies
	# the first loot used in each game, so the count of pieces this game spent goes
	# back to zero on the beat the game ends — however it ended.
	GameState.loot_uses_this_game = 0
	GameState.cards_used_this_game = 0
	# …and Normality's count of usable actions (docs/loot-passives.md §18).
	GameState.actions_this_game = 0
	# …and Warped Tongs' upgrade, which was "for the rest of combat" (§19).
	LootUpgrade.clear_game_bonuses()
	# The tracker went with it: `res` already carries the count for the log, and the
	# board must not keep counting a finished game's lost runs. The escape gate is
	# the same kind of per-game fact and goes at the same moment — the swings above
	# may well have opened it, and they opened it on a game that is now over.
	_clear_attempts()
	hurt_this_game = false

	# 3. The player's clauses tick for the game just played. A clause rides every
	#    enemy's goal, so completing ANY goal this game satisfied it once.
    #    A FREE game is not a completion: a goal nobody set can't have carried a
	#    clause, so this counts the goals actually hit rather than the ticks asked
	#    for. Nor is a goal cleared the OTHER way (Burn's `instead`): its condition
	#    was never set either, so it carried nothing to satisfy.
	res["statuses_ticked"] = _tick_player_clauses(goals_completed)

	# 3b. AND THE ONES MEASURED IN GAMES WEAR OFF (§13.2), whatever happened in
	#     them. Bleed and Stun say "This lasts for X games" on the player's side,
	#     which is the SAME Decrease column that sheds a stack per attack or per
	#     turn on a body — the player has neither, and the game is the unit they
	#     count in. Unconditional where step 3 above is not: a `clause` sheds by
	#     being SATISFIED, and a duration sheds by elapsing.
	res["statuses_worn"] = _wear_player_statuses()

	# 4. THE GROUND BURNS DOWN (§17). A tile effect is measured in GAMES, and this
	#    is where one ends: beaten or missed, escaped or fought to a standstill,
	#    the evening was spent and the fire is a game closer to going out. Last,
	#    so a tile laid this game and a tile that expires this game have both had
	#    their say on the turns above before the count moves.
	res["tiles_expired"] = _decay_tiles()

	# 4b. AND THE FADING GO OUT WITH IT (§7.6). A Fading body is measured in
	#     combats, and a combat is a game — so its clock ticks beside the ground's
	#     and the borrowed statuses', for the same reason all three are here: what
	#     they were counting was this evening, and this evening is over. A body that
	#     runs out DIES, so its own Aftermath fires and its face joins the
	#     graveyard; it pays nothing, because nobody did its goal.
	res["faded"] = _tick_fading()

	#    AND WHAT WAS LYING ON THE BOARD GETS BACK UP. The same beat as the fading
	#    clock and its exact opposite: a Fading body's evening is over, and a
	#    Restless Remains corpse's is just beginning. It rises AFTER the fade tick
	#    so a corpse cannot be raised and expired in the same breath.
	res["risen"] = _raise_corpses()

	# 5. AND THE BORROWED STATUSES RUN OUT (docs/potions-design.md §5.1), in the
	#    same breath and for the same reason: a potion's buff is measured in games
	#    too. AFTER the tiles and after step 3, so a status that expires this game
	#    has had its full say on the goals, the clauses and the damage above —
	#    what it bought you was this game, and this game is only over now.
	res["statuses_expired"] = _expire_timed_statuses()

	# 5. AND THE END OF THE GAME FILLS THE BOARD (§19.5): the Amulet pressure's
	#    bodies, +1 when nothing was defeated here, +1 always on an escape. AFTER
	#    the resolve above, so the bodies that just walked on do not take a turn
	#    this report was paying for — they arrived as the game was handed in and
	#    act from the next lost run, on §7.2's ordinary terms.
	#
	#    The count was taken before the game stopped being in play (see
	#    `spawns_owed`).
	res["end_spawns"] = (_land_end_of_game_bodies(spawns_owed, escaped)
		if not run_over else 0)

	# THE LEFTOVER SHIELDS GO LAST (owner, 6 Nov 2026), after the end-of-game
	# bodies have walked on. A body that lands on a packed board shoves its lane
	# into you (§7.3a), and that crash used to come after the shields had already
	# expired — so the armour the player could still see standing never stopped
	# it. Now what this game left of its shields blocks those pushes, and only
	# then expires (or banks, under Barricade).
	# The enemies have struck and moved, so this game is over — and with it go the
	# shields it granted (§3). They are TEMPORARY SHIELDS (GameState): the armour of
	# ONE game, so what the front line didn't get through expires here rather than
	# banking into the next, which is what stops a quiet game from arming you for a
	# loud one.
	#
	# What was still standing as the game ended, before any of it expires or banks:
	# the Temporary Shields the swings left plus the Shields. Knight Cap's
	# `if_shields` reads it off game_beaten's context.
	res["shields_left"] = GameState.shields + GameState.bonus_shields
	# Barricade (§4.3) BANKS them instead: the survivors become ordinary Shields —
	# the pool that stays. Not "they stop expiring", which quietly made the
	# temporary pool a second permanent one with its own spend order; there is one
	# permanent pool, and banked shields join it and are therefore used LAST from
	# here on. A small buff and the right one: the relic is about the cover you
	# didn't need.
	if GameState.shields > 0:
		if GameState.banks_shields():
			res["shields_banked"] = GameState.shields
			# The picture of the rule working (docs/loot-passives.md §5): the
			# Barricade that did it, saying how many it kept.
			var keeper: Array = LootPassives.holders("bank_shields")
			if not keeper.is_empty():
				LootPassives.announce(keeper[0], "kept %s as %s" % [
					Plural.count(GameState.shields, GameState.TEMP_SHIELD_NAME),
					Plural.word(GameState.shields, GameState.SHIELD_NAME)])
			GameState.bonus_shields += GameState.shields
			GameState.shields = 0
		else:
			res["shields_expired"] = GameState.shields
			GameState.shields = 0

	# Last of all, and after step 3 has read it: the game is over, so what its
	# checklist answered stops being true of anything (§2.1).
	_clear_game_record()

	res["hp"] = GameState.hp
	res["shields"] = GameState.shields
	res["stack_size"] = stack.size()
	res["run_over"] = run_over
	res["won"] = won
	last_result = res
	# The other boundary. A game resolving is where the keys a turn never touches
	# move — `fades` counting down, `revives` being spent, a phase advancing — so
	# the board is answered for here as well as at the end of a turn.
	_check_stack("end of game")
	_sat_out_stunned.clear()
	loop_changed.emit()
	return res

# ONE turn of the stack, the atomic unit a lost run buys (§3.2). Every enemy
# acts once: the ones touching the front column STRIKE, everything behind it
# STEPS a column closer. A STUNNED body does neither, and one stack of its stun
# ticks off at the end of the turn — one lost run, worth the same wherever on the
# road you stand. That includes a body that survived its goal's hit, which is
# stunned for it (§7.2).
# `only` narrows the turn to a named set of bodies — Predatory Scent's extra turn
# (§7.6) is a free swing for two or three specific enemies and not another beat of
# the whole board, and the ground's own turn-start triggers do not fire twice for
# it either. Empty (the default) is every body, which is what a real turn is.
# `extra` marks an EXTRA turn — one a body gets on top of the lost runs that are
# the board's only ordinary clock (Predatory Scent's, today; §7.6). The Censer
# (§8.2) is read against it: while one is owned, a body standing in its front
# columns (two, for the Censer) sits every extra turn out. A lost run's own turn is never extra — the
# player bought it by failing, and the item is about the turns nobody paid for.
func _resolve_enemy_turn(turn: int, res: Dictionary, only: Array = [],
		extra: bool = false) -> void:
	var censed_cols: int = GameState.censer_columns() if extra else 0
	# a0. THE GROUND, before anything swings (§17). A body that has been parked on
	#     a fire tile takes its stack of Burn now — so the halved damage is already
	#     on it when it strikes this turn rather than a turn late — and this is
	#     also what stops standing still on burning ground being free.
	if only.is_empty():
		_fire_turn_start_cells()
		# a0'. …and then the run's own turn-start hook (Noxious Fumes).
		TriggerBus.enemy_turn_started.emit({"turn": turn})
	# ONE ACTION PER BODY PER TURN, and that is the rule the whole beat is built
	# around (§7.4). `spent` is who has already used this one — an intent, a swing,
	# a stun sat out — so the step below cannot hand the same body a second go.
	# Ranged made that bookkeeping necessary: a body that shoots from four columns
	# back used to swing AND close, which is two actions and a board that arrives
	# twice as fast as the ladder says it does.
	var spent: Dictionary = {}
	# Who sat THIS turn out stunned — the only bodies whose Stun the turn wears
	# (step c). A body stunned after it acted (Bleed's roll on its own swing, a web
	# it stepped into at b) has lost nothing yet, and keeps the stack for the turn
	# it costs.
	var sat_out: Dictionary = {}
	# a. INTENTS AND STRIKES. An enemy attacks once its leading edge is within its
	#    reach of the front column — which is column 1 for almost everything, and
	#    further out for anything Ranged (§7.6). Iterate a copy so a lethal hit
	#    ending the run mid-loop is safe.
	for entry in stack.duplicate():
		if run_over:
			return
		# The ground above may have taken a body off the board (a mine going off
		# under it, §17) — and `stack.duplicate()` is a snapshot, so a dead entry
		# is still in it, still carrying the column it died on. Without this it
		# would strike from beyond the grave.
		var inst: int = int(entry.get("instance", 0))
		if _index_of(inst) < 0:
			continue
		if not only.is_empty() and not only.has(inst):
			continue
		if is_stunned(entry):
			res["attacks"].append({"instance": inst, "turn": turn,
				"stunned": true})
			spent[inst] = true
			sat_out[inst] = true
			_sat_out_stunned[inst] = true
			continue
		# FROZEN STIFF (Freeze, the owner, 12 Dec 2026): a CHANCE to lose the turn,
		# 10% a stack, rolled here once per turn through Luck. A body that loses it
		# is spent exactly as a stunned one is — no swing, no step, no crash into
		# you later this turn — but it is not STUNNED, so it has no Stun to wear.
		if _frozen_out(entry):
			res["attacks"].append({"instance": inst, "turn": turn,
				"stunned": true, "frozen": true})
			spent[inst] = true
			_sat_out_stunned[inst] = true
			continue
		# THE CENSER (§8.2). Read off the body's own column rather than off a set
		# built before the loop, because the loop MOVES bodies: something that
		# stepped into the front line earlier this same turn is in reach now, and a
		# list drawn up beforehand would let it swing on the turn it arrived. It is
		# logged like a stun — a turn that visibly did not happen, so the resolve
		# can say which body the incense held off rather than showing a gap.
		if censed_cols > 0 and int(entry.get("col", offgrid_col())) <= censed_cols:
			res["attacks"].append({"instance": inst, "turn": turn,
				"censed": true})
			spent[inst] = true
			continue
		# THE INTENT COMES FIRST (§7.6). A body with one spends its whole turn on
		# it — a Cultist stacking Strength does not also step, a Carcass laying a
		# fly does not also close — which is what keeps "a turn is one action"
		# true of the abilities as well as of the ordinary bodies.
		# IT IS TAKING A TURN, whatever it decides to do with it. Counted here and
		# nowhere else, so "on its first turn" means the first turn this body
		# actually acted on — a turn it sat out stunned is not one.
		var taken: int = int(entry.get("turns", 0))
		entry["turns"] = taken + 1
		if _take_intent(entry, res, taken):
			spent[inst] = true
			continue
		if not can_strike(entry):
			# RUTHLESS (§7.6): it cannot reach you, so it goes through whatever is
			# in the way. Only when something IS in the way — otherwise it walks
			# like anything else.
			if entry_has_op(entry, &"strike_through") and _ruthless_strike(entry, res):
				spent[inst] = true
			continue
		# A SHOT FROM RANGE HITS THE POOP IN FRONT OF IT (docs/locations-design.md §5;
		# the owner, 15 Nov 2026). A body swinging from beyond column 1 fires down
		# its own rows, and the first blocking unit in them takes the shot — for what
		# it would have hit you for, as a body walking into one does (`_walk_one`).
		var wall: Array = _shot_blocked_by(entry)
		if not wall.is_empty():
			_reveal(entry)
			spent[inst] = true
			for cell in wall:
				damage_unit(cell, maxi(1, enemy_damage(entry)))
			res["attacks"].append({"instance": inst, "turn": turn, "walled": true})
			_wear_statuses(entry, &"attack")
			_fire_attack_cells(entry)
			continue
		# It swung, so an invisible body has just given itself away (§7.6).
		_reveal(entry)
		spent[inst] = true
		# Strength rides the BODY, so its bonus is per HIT: a three-turn game is
		# three buffed hits, and the status gets the same amplification from the
		# pace of the board that everything else does (§13.4).
		# The swing is what the STRIKER's statuses make it; what it lands for is
		# what the TARGET's make of that (Marked doubles it). The log and the
		# animation quote the landed number, so the board shows the hit the player
		# actually took rather than the one the enemy threw.
		var hit: Dictionary = _take_hit(enemy_damage(entry), res)
		res["attacks"].append({"instance": inst, "turn": turn,
			"damage": int(hit["damage"]), "blocked": int(hit["blocked"])})
		player_hit.emit(int(hit["damage"]), int(hit["blocked"]))
		_enemy_hit_you(inst, hit)
		# WHAT SWINGING COSTS THE BODY ITSELF — Bleed (§13.2). Rolled after the hit
		# has landed, so a body that bleeds out on its own swing has already dealt
		# the damage it was swinging for, which is the honest ordering: it did
		# attack. Then the attack-scoped stacks wear off, whether or not any roll
		# bit — swinging is the trigger, not the coin flip.
		_pay_recoil(entry, res)
		_wear_statuses(entry, &"attack")
		# …then what the GROUND it swung from charges for swinging (§17: Glass adds
		# a Bleed). After the wear, so it is the next swing's: a body fighting on
		# glass carries one stack into every swing rather than rolling twice.
		_fire_attack_cells(entry)
		# …and everything that rides a hit that LANDED (§7.6): the curses, the
		# statuses, the theft, and the one that ends the run. A swing a shield ate
		# fires none of them, which is what makes cover an answer to a rider and
		# not only to the damage.
		_attack_riders(entry, hit, res)

	# b. THE STEP. Everything that didn't spend its turn above closes one column
	#    toward the player, but only into a free row — the front column caps
	#    attackers at grid_rows(), so the queue stalls behind a full column and the
	#    off-grid queue slides in only as cells free. Stunned enemies stay put.
	_advance_stack(spent if only.is_empty() else _all_but(only))

	# c. One stun ticks off for the turn that elapsed — a real turn only. A
	#    narrowed one is a free swing handed to a few bodies, not time passing, so
	#    it must not burn everybody else's stun down with it.
	if only.is_empty():
		for entry in stack:
			# THE STATUS IS THE CLOCK (§13.2). `Decrease: Each Turn` and "it loses
			# its next turn" are one sentence read from the sheet and from the board,
			# so a Stun stack is worn off by the turn that elapsed — and this is the
			# only place a stun ticks down, where it used to be two.
			#
			# …BY A TURN IT LOST. A stun laid after the body acted (Bleed, 6 Dec
			# 2026; a web it walked into) used to be worn off by the very turn it
			# arrived in, which it had already taken, so it cost nothing at all.
			_wear_statuses(entry, &"turn", sat_out.has(int(entry.get("instance", 0))))

	# d. RITUALS COMPLETE (§7.6). A body whose Transformation Ritual has counted
	#    its turns becomes its next phase where it stands — at the END of the turn,
	#    so its last turn as itself was a whole one. On a narrowed turn too: the
	#    count is of turns the BODY took, and an extra turn it was handed is one.
	_finish_rituals(res)

# Every body on the board EXCEPT `only`, as the spent-set `_advance_stack` reads.
# A narrowed turn moves the bodies it named and nobody else.
# Append one row to a named list on the resolve summary, making the list if the
# caller did not. `beat_game` and `attempt_turn` both pre-make all of them, but a
# res built anywhere else — a scroll firing its own effect, a test — must not
# crash the turn resolver for the want of a key.
func _note(res: Dictionary, key: String, row: Dictionary) -> void:
	if not res.has(key):
		res[key] = []
	(res[key] as Array).append(row)

func _all_but(only: Array) -> Dictionary:
	var out: Dictionary = {}
	for entry in stack:
		var inst: int = int(entry.get("instance", 0))
		if not only.has(inst):
			out[inst] = true
	return out

# Fulfil a stacked enemy's goal outside a beat_game call (e.g. a scroll/UI path):
# deals it one hit. Defeats it and drops its item only when its Health reaches 0
# (an Alien-Baby-buffed enemy needs two). Returns true if it was on the stack.
#
# THIS IS ALSO THE CHECKLIST'S PATH NOW (§2.1). A goal ticked and confirmed while
# the game is still being played resolves here, on the spot — the enemy dies now
# and its loot lands on the board now (§8.2) — rather than waiting for the
# report. `record` is what makes the two ends agree afterwards: the body counts as
# ENGAGED for the rest of the game (it holds its fire through every turn left,
# exactly as one cleared at the report would) and the game counts as one where a
# goal was completed, so a player clause riding it still ticks. A caller that is
# not the self-report (a scroll firing off its own effect) passes false and
# changes neither.
func fulfill(instance: int, record: bool = false) -> bool:
	var idx: int = _index_of(instance)
	if idx < 0:
		return false
	var e: GoalEnemyData = stack[idx]["enemy"]
	var fell: Vector2i = _drop_cell_of(stack[idx])
	var rift: bool = is_rift_body(stack[idx])
	if record:
		cleared_this_game[instance] = true
		goals_met_this_game += 1
	if _damage_enemy(idx, GOAL_HIT):
		var res := {"defeats": [], "drops": 0}
		_defeat(e, true, res, fell, record, rift)
		# BEATEN WHILE FREEZE'S ROW IS TICKED, it freezes where it stood (the
		# owner, 29 Nov 2026). Only on the player's own answer: a goal hit an
		# effect fired is not the player beating it.
		if record:
			_freeze_remains(instance)
		_admit_offgrid()
	else:
		# A COUNTED GOAL STARTS ITS TALLY OVER (§7.7). `health` is how many more
		# goal completions this body needs, so a 2-Health body carrying "Defeat 3
		# bugs" is six bugs in two rounds of three — and a tally left at 3 would
		# make the second round already finished. The reset is on the survival
		# branch because a body that died has nothing left to count.
		if idx >= 0 and idx < stack.size():
			stack[idx]["progress"] = 0
		if record:
			# It took the hit and lived — so it is STUNNED (§7.2). Only on the
			# reporting path: a scroll firing a goal hit off its own effect (`record`
			# false) changes nothing about the game the player is in the middle of,
			# and that includes this.
			_stun_survivor(instance)
	loop_changed.emit()
	return true

# === Counted goals (§7.7) ==================================================
#
# "Defeat 3 bugs" is not three goals, and it is not one goal you tick when you
# feel you have done enough of it. It is ONE goal answered three times, and the
# checklist draws it as a `+` counter rather than a box for exactly that reason:
# the number on the row is the honest report, and only the press that reaches the
# target does what a tick box would have done.
#
# The tally lives on the body (`progress` in BODY_KEYS), so it survives the walk
# to the next game the way the body does — a goal can be answered in ANY later
# game (§2), and the three bugs need not all be in one.

# How far up its goal this body has been counted. 0 for a body carrying a plain
# tick box, which never counts at all.
func goal_progress(instance: int) -> int:
	return int(entry_for(instance).get("progress", 0))

# How many answers finish this body's goal: its authored `Count`, or 1 for the
# 127 goals that are a plain tick box. Reading this rather than the resource
# directly is what lets a caller treat both kinds the same.
func goal_target(instance: int) -> int:
	var entry: Dictionary = entry_for(instance)
	var e: GoalEnemyData = entry.get("enemy")
	return e.count_target(int(entry.get("phase", 0))) if e != null else 1

# Whether this body's goal is counted rather than ticked once.
func goal_is_counted(instance: int) -> bool:
	var entry: Dictionary = entry_for(instance)
	var e: GoalEnemyData = entry.get("enemy")
	return e != null and e.is_counted(int(entry.get("phase", 0)))

# One press of `+`: step the tally up by one and say whether that FINISHED it.
#
# It does not fulfil anything itself. Reaching the target is what the caller then
# acts on — the checklist raises its confirm there and only there, so the "did you
# really?" that guards an irreversible resolution is asked once, at the press that
# resolves, rather than on each of three presses that do not.
func advance_goal(instance: int) -> bool:
	var idx: int = _index_of(instance)
	if idx < 0:
		return false
	var target: int = goal_target(instance)
	var at: int = mini(target, int(stack[idx].get("progress", 0)) + 1)
	stack[idx]["progress"] = at
	loop_changed.emit()
	return at >= target

# One press of `−`: step the tally back down, never below zero.
#
# THE COUNTER IS THE ONE THING ON THIS LIST THAT CAN BE TAKEN BACK, and only
# while it is still short of its target. Every other answer resolves the moment it
# is confirmed and locks (see ReportChecklist's "there are no take-backs"), which
# is right for something that has already dealt a hit and dropped loot. A partial
# count has dealt nothing: it is a note of how far along you are, and a stray
# press on a row you will be pressing three times is a misclick rather than a
# decision. Once the target is reached the goal resolves and the row locks with
# the rest, so there is nothing here to undo.
func retreat_goal(instance: int) -> bool:
	var idx: int = _index_of(instance)
	if idx < 0:
		return false
	var at: int = int(stack[idx].get("progress", 0))
	if at <= 0:
		return false
	stack[idx]["progress"] = at - 1
	loop_changed.emit()
	return true

# A body took its goal's hit and lived: it is STUNNED for GOAL_HIT_STUN turns
# (§7.2). Only ever called on a survivor; a defeated body is off the board and has
# nothing left to hold still.
#
# NOT the player's stun, so Strength adds nothing to it (§13.4): the player aimed
# a goal, not this, and a +X on it would be +X a game on every body standing.
func _stun_survivor(instance: int) -> void:
	stun(instance, GOAL_HIT_STUN, false)

# The same hit for a goal met THE OTHER WAY (§13, Burn's `instead`): the player did
# the alternative rather than the condition, so the body clears and is engaged, but
# nothing about its own goal was ever true — no beat is recorded and no player
# clause is satisfied by it. Refused, like every `instead`, on a boss.
func fulfill_instead(instance: int, status_id: StringName) -> bool:
	if not claim_enemy_alternative(instance, status_id):
		return false
	var idx: int = _index_of(instance)
	if idx < 0:
		return true
	var e: GoalEnemyData = stack[idx]["enemy"]
	var fell: Vector2i = _drop_cell_of(stack[idx])
	var rift: bool = is_rift_body(stack[idx])
	instead_this_game[instance] = true
	if _damage_enemy(idx, GOAL_HIT):
		var res := {"defeats": [], "drops": 0}
		_defeat(e, true, res, fell, true, rift)
		_admit_offgrid()
	else:
		_stun_survivor(instance)
	loop_changed.emit()
	return true

# Bomb a stacked enemy (§4). One bomb deals 1 damage to every body in its blast:
# a normal enemy that hits 0 Health is removed with NO drop, while a BOSS takes
# no bomb damage at all (§7.1) — but a boss is still a legal target, and that is
# what makes Sticky Bombs (which stun whatever the blast fails to destroy) worth
# spending a charge on. Brimstone Bombs widen the blast from one body to the
# target's whole row and column. Spends the bomb; returns true when it went off.
func bomb(instance: int) -> bool:
	if GameState.bombs <= 0:
		return false
	var idx: int = _index_of(instance)
	if idx < 0:
		return false
	var entry: Dictionary = stack[idx]
	GameState.bombs -= 1
	# The blast itself is `_explode`, shared with the Landmine (§17) — a mine is a
	# PROXY BOMB, so everything the pack has done to bombs has to reach it, and the
	# only way to guarantee that is for there to be one blast in this file.
	_explode(entry_cells(entry), instance, entry["enemy"])
	loop_changed.emit()
	return true

# Bomb a CELL rather than a body: the blast goes off on the ground, hitting
# whatever its cells cover (nothing at all, on an empty board) and leaving a tile
# effect behind when Hot Bombs is owned. Same charge, same `_explode`, same
# `bomb_used` trigger — the only difference is that there is no `direct_instance`,
# because the player aimed at a square and not at anybody.
#
# This is what makes a bomb worth spending on empty ground: with Hot Bombs it is
# how fire gets laid where the stack is ABOUT to walk, and with Brimstone it is
# how a cross is aimed down a lane rather than off whoever happens to be standing
# in it.
func bomb_cell(cell: Vector2i) -> bool:
	if GameState.bombs <= 0 or not _on_board(cell.x, cell.y):
		return false
	GameState.bombs -= 1
	_explode([cell])
	loop_changed.emit()
	return true

# ONE BLAST, wherever it came from: the Bomb verb above and a Landmine going off
# under someone both land here. `origin` is the cells at the centre of it (a
# body's whole footprint for a bomb, the mine's one cell for a mine), and
# `direct_instance` is the body the blast was AIMED at, which is hit even when it
# is standing off the board and so fills no cells at all. Returns
# {hits, destroyed} for the caller's log.
#
# Everything that modifies a bomb is applied here and therefore applies to both:
# Brimstone throws a STUN down the whole row and column of `origin`, Hot Bombs and Sticky Bombs
# leave a TILE on every cell the blast covered (Fire and Web — §17), and the one
# `bomb_used` trigger at the end is what pays Blood Bombs.
#
# STICKY BOMBS USED TO STUN FROM HERE, off a `bomb_stun` flag and a counter of its
# own. It lays Web instead, which stuns whatever is standing in it through the tile
# layer and the Stun status (§13.2) — the same outcome by the route every other
# piece of content takes, and one fewer way for a body to lose a turn.
func _explode(origin: Array, direct_instance: int = 0,
		target: GoalEnemyData = null) -> Dictionary:
	var cells: Array = _blast_cells(origin)
	var destroyed: Array = []
	var hits: int = 0
	# Resolve to instances first: the blast is measured on the board as it stands,
	# so a body removed mid-loop can't shift who else was in the cross.
	#
	# BRIMSTONE'S RAYS STUN, THEY DO NOT DAMAGE. The centre — the target and
	# whatever stands on the blast's own cells — takes the bomb's point as ever;
	# every OTHER body the rays cross takes 1 Stun instead, bosses included (a
	# boss shrugs off the damage, not the stun). Out of every row and column the
	# centre covers, so a wide target throws a ray off each side it has.
	var centre: Array = _blast_instances(origin, direct_instance)
	var rays: Array = _blast_instances(cells).filter(func(i): return not centre.has(i)) \
		if cells.size() > origin.size() else []
	var stunned: Array = []
	for inst in rays:
		if stun(int(inst), BRIMSTONE_STUN):
			stunned.append(int(inst))
	if GameState.bombs_cardinal() and not cells.is_empty():
		note_strike(cells, centre + stunned, "Brimstone Bomb")
	for inst in centre:
		var i: int = _index_of(inst)
		if i < 0:
			continue
		hits += 1
		var enemy: GoalEnemyData = stack[i]["enemy"]
		# A boss shrugs off the damage; everything else takes its one point,
		# through the same resolver a goal hit uses — so a bomb is worth double on
		# a Marked body and is what a Dexterity shield is there to eat. No
		# `_defeat`: a bombed enemy is destroyed, not defeated, and leaves neither
		# a drop nor gold behind (§4).
		if not enemy.is_boss():
			if _damage_enemy(i, BOMB_HIT):
				destroyed.append(enemy)
				continue
	# THE GROUND TAKES THE BLAST TOO (docs/potions-design.md §4.7). A mine in the
	# blast is a thing with Health standing in an explosion, and a Health nothing
	# can damage is a number carried for decoration. After the bodies for the
	# ordering reason above; BEFORE Hot Bombs' fire, so the mine has already gone
	# up under its own steam rather than being lit by the tile this blast leaves.
	# Only the CENTRE's ground: Brimstone's rays stun rather than damage.
	damage_ground(origin, BOMB_HIT)
	# HOT BOMBS (§17): the ground the blast covered is left carrying a tile effect.
	# After the damage, so a body the blast killed is already gone and the fire is
	# laid for whatever walks in next rather than burning a corpse — and last,
	# because laying it can set off another mine standing in the same cross.
	var leaves: StringName = GameState.bomb_tile()
	if leaves != &"":
		for cell in cells:
			apply_tile(cell, leaves)
	# Clearing a body can open the space a waiting enemy needs to walk on.
	if not destroyed.is_empty():
		_admit_offgrid()
	# One bomb, one trigger — however many bodies the blast touched — so a
	# per-bomb payout (Blood Bombs' +1 Health) can't be multiplied by Brimstone.
	TriggerBus.bomb_used.emit({
		"instance": direct_instance, "enemy": target,
		"hits": hits, "destroyed": destroyed.size()})
	return {"hits": hits, "destroyed": destroyed.size(), "stunned": stunned.size()}

# What a bomb aimed at `enemy` would actually do, as one line for the board's
# bomb button and the enemy card. Lives here rather than in the two UI scripts so
# the promise and the rule above can't drift apart.
func bomb_hint(enemy: GoalEnemyData) -> String:
	if enemy == null:
		return "Arm the Bomb, then click any square of the board."
	if GameState.bombs <= 0:
		return "No Bombs left."
	var splash: String = (" The blast stuns everything down its whole row and column."
		if GameState.bombs_cardinal() else "")
	if enemy.is_boss():
		# WHAT THE BLAST LEAVES BEHIND IS STILL SOMETHING (§17). A boss is immune to
		# the damage and not to the ground: Sticky Bombs lays Web under it, which
		# stuns it, and Hot Bombs lays Fire, which burns it. Named by the TILE rather
		# than by the item, so the hint keeps working for whatever lays what next —
		# which is how this line survived Sticky Bombs changing what it does.
		var leaves: StringName = GameState.bomb_tile()
		var tile: TileEffectData = Data.get_tile(leaves) if leaves != &"" else null
		if tile != null:
			return "%s is a boss — the blast can't hurt it, but it leaves %s under it.%s" % [
				enemy.display_name, tile.display_name, splash]
		return "%s is a boss — bombs can't hurt it.%s" % [enemy.display_name, splash]
	return "Deal 1 damage to %s (no drop if it dies).%s" % [enemy.display_name, splash]

# The same promise for a bomb aimed at GROUND (`bomb_cell`), as the tooltip on one
# lit square of the picker. Says what the blast will actually find there, because
# an empty cell is a legal target and a player who cannot see why would read the
# lit square as a mistake.
func bomb_cell_hint(cell: Vector2i) -> String:
	if GameState.bombs <= 0:
		return "No Bombs left."
	var where: String = "column %d, row %d" % [cell.x, cell.y + 1]
	var splash: String = (" The blast stuns everything down its whole row and column."
		if GameState.bombs_cardinal() else "")
	var leaves: StringName = GameState.bomb_tile()
	var tile: TileEffectData = Data.get_tile(leaves) if leaves != &"" else null
	var after: String = " Leaves %s behind." % tile.display_name if tile != null else ""
	return "Bomb the ground at %s — nothing is standing there.%s%s" % [where, splash, after]

# WHICH CELLS a blast centred on `origin` covers. Just those cells normally; with
# Brimstone Bombs the whole row and column of each of them — the blast runs down
# the board's four cardinal directions from the centre's own footprint, so a wide
# enemy sweeps correspondingly more. An off-grid target has no cells, so its blast
# covers no ground at all and only ever hits the target itself.
func _blast_cells(origin: Array) -> Array:
	if not GameState.bombs_cardinal():
		return origin.duplicate()
	var rows: Dictionary = {}
	var cols: Dictionary = {}
	for cell in origin:
		cols[cell.x] = true
		rows[cell.y] = true
	var out: Array = []
	var board_rows: int = grid_rows()
	for col in range(1, grid_cols() + 1):
		for row in range(board_rows):
			if rows.has(row) or cols.has(col):
				out.append(Vector2i(col, row))
	return out

# Which stacked instances a blast over `cells` hits, in stack order. `always` is
# the body it was aimed at, included whether or not it is standing on any of them
# — an off-grid target fills no cells and is still what the bomb was spent on.
func _blast_instances(cells: Array, always: int = 0) -> Array:
	var out: Array = []
	if always > 0:
		out.append(always)
	if cells.is_empty():
		return out
	var covered: Dictionary = {}
	for cell in cells:
		covered[cell] = true
	for entry in stack:
		var inst: int = int(entry.get("instance", 0))
		if inst == always:
			continue
		for cell in entry_cells(entry):
			if covered.has(cell):
				out.append(inst)
				break
	return out

# ---------------------------------------------------------------------------
# Tile effects and units (docs/games-first-redesign.md §17)
#
# Two things can sit on a cell that are not a body: a TILE EFFECT (something done
# to the ground) and a UNIT (something of the player's standing on it). They
# LAYER — a unit stands on a tile effect — which is why they are two dictionaries
# rather than one, and what happens when a particular pair meets is authored in
# the content (`TileEffectData.interactions` / `UnitData.interactions`) rather than
# written here. Fire and a Landmine annihilate each other; that fact lives in the
# sheet, and this file only knows how to carry out `detonate_unit` and
# `remove_tile`.
#
# Neither blocks a body. An enemy walks into the cell and whatever is there
# REACTS, which is the whole difference between this and the footprint rules
# above: `occupancy` is about who cannot stand where, and this is about what it
# costs to stand there. The one place the two meet is routing — a mined lane
# scores worse than a clear one (`path_blockers`), so the stack walks AROUND a
# minefield rather than being unable to cross it.

# The triggers a tile effect or a unit may hang an effect on (the sheets' own
# words, so a cell reads the same in the .tres and here).
const ON_ENTER := &"enemy_enters"
const ON_TURN_START := &"enemy_turn_start"
# The third word (docs/potions-design.md §4.7, decision #24): the thing standing
# on the cell has taken enough damage to spend its Health. A Landmine authors
# `damaged: detonate`, so a mine caught in a thrown Ampoule's row — or in a bomb
# blast, or in anything else that ever damages ground — goes up, instead of only
# ever going off under somebody who stepped on it.
#
# It is a TRIGGER rather than a rule hardcoded to "0 Health runs your detonate"
# because the next unit will want to react to damage differently: a barrel that
# simply breaks, a totem that fires something off when shot. The trigger says
# WHAT happens; the Health column says HOW MUCH IT TAKES.
const ON_DAMAGED := &"damaged"
# The fourth (Glass, the owner, 6 Dec 2026: "enemies that walk through or attack
# on it should get 1 bleed"): a body standing on the cell SWUNG — at you, at a
# poop in its way, or shoved into you by a full board (`_crash_into_player`; the
# owner: "pushes should also count as attacks"). The three places `attack`
# statuses wear are the three that fire it (`_fire_attack_cells`). A tile that bit only on entry would be free to fight
# from, and turn start (Fire's answer) would bite a body that is not fighting.
const ON_ATTACK := &"enemy_attacks"

# How deep a chain of detonations may run before it is cut off. A chain is already
# finite — every detonation spends the unit that caused it, and there are finitely
# many units — but Hot Bombs makes a blast lay fire, and fire sets off mines, so a
# board packed with both can run a long way from one press. This is the belt to
# that braces.
const MAX_CHAIN: int = 16
var _chain_depth: int = 0

# THE SQUARE A BODY'S CHEST IS LAID ON: its leading cell — the one nearest the
# player — so a long enemy leaves its loot at the end you were looking at rather
# than somewhere behind its own art. OFF_FIELD for a body that is not standing on
# the board at all (one still waiting in the off-grid queue), whose chest has
# nowhere to fall and goes to the haul screen instead.
func _drop_cell_of(entry: Dictionary) -> Vector2i:
	var cells: Array = entry_cells(entry)
	if cells.is_empty():
		return OFF_FIELD
	var best: Vector2i = cells[0]
	for cell in cells:
		if int(cell.x) < best.x:
			best = cell
	return best

# --- the floor: loot lying where its body fell (§8.2) -----------------------
#
# A defeated body drops A PIECE OF LOOT ON THE SQUARE IT DIED IN, and it stays
# there until the player picks it up or the game is reported. That is the whole of
# what makes a kill worth making mid-game: the reward is on the table in front of
# you rather than banked behind a screen you have not reached yet.
#
# It is loot rather than a relic because a relic is a QUESTION and loot is a
# THING. A scroll lying on the board can be drawn as itself — its own art, on its
# own square — while a chest could only ever be a glyph standing in for an offer
# the board is not allowed to show you (§8.2, "its card does not say what is
# inside"). The relics moved to the reward screen, where the choosing belongs, and
# the floor kept the half a board can actually depict.
#
# Loot never blocks anybody. `fits_at` does not consult this dictionary, so a
# body walks onto the square and the piece is SHOVED OUT OF THE WAY instead
# (_displace_drop, from _move_entry) — which is the rule that keeps the board's
# movement honest: loot can be pushed around by the fight but never stops it.

# What is lying on `cell`, or {} for bare ground.
func drop_at(cell: Vector2i) -> Dictionary:
	var held = drops.get(cell)
	return held if held is Dictionary else {}

func has_drop(cell: Vector2i) -> bool:
	return drops.has(cell)

# Every square with something on it — what the board draws tokens for.
func drop_cells() -> Array:
	return drops.keys()

# Put a piece of loot on the board at `cell`. Something already lying there (or a
# cell off the board) sends it looking for room the same way a body walking in
# would (_free_drop_cell), and a board with no room at all sends it OFF FIELD.
# Returns where it actually landed, or OFF_FIELD.
#
# `loot` is a loot ENTRY — the same {type, id, …} dictionary the pack, the
# LootDropModal and `GameState.roll_loot_entry` all deal in. It is stored whole
# rather than as an id because the roll on it has already happened (a pill's
# colour, a horse dose), and a save that kept only the id would come back as a
# different piece than the one lying on the board.
func place_drop(cell: Vector2i, loot: Dictionary, from_boss: bool = false) -> Vector2i:
	if loot.is_empty():
		return OFF_FIELD
	var at: Vector2i = cell
	if not _on_board(at.x, at.y) or drops.has(at):
		at = _free_drop_cell(cell)
	if at == OFF_FIELD:
		return OFF_FIELD
	drops[at] = {"loot": loot.duplicate(true), "boss": from_boss}
	loop_changed.emit()
	return at

# Move what is lying on `from` to the bare square `to` — the player dragged it
# across the board (owner, 5 Nov 2026: loot can move "from grid space to grid
# space"). Only onto a square with nothing on it: no body, no unit, no other
# piece. Same piece, same boss weight; true when it moved.
func move_drop(from: Vector2i, to: Vector2i) -> bool:
	if from == to or not drops.has(from) or drops.has(to) or not _on_board(to.x, to.y):
		return false
	if occupancy().has(to) or units.has(to):
		return false
	drops[to] = drops[from]
	drops.erase(from)
	loop_changed.emit()
	return true

# Take what is on `cell` — the player picked it up. Returns the payload, or {}.
func take_drop(cell: Vector2i) -> Dictionary:
	if not drops.has(cell):
		return {}
	var held: Dictionary = drops[cell]
	drops.erase(cell)
	loop_changed.emit()
	return held

# Sweep the floor: everything still lying on the board, taken off it. Called when
# a game is reported — whatever the player did not pick up during the game goes
# onto the haul screen instead of vanishing with the board (§18).
func sweep_drops() -> Array:
	var out: Array = []
	for cell in drops.keys():
		out.append(drops[cell])
	drops.clear()
	if not out.is_empty():
		loop_changed.emit()
	return out

# A body is moving onto `cell` and something is lying there: shove it to the
# NEAREST FREE SQUARE, preferring one FURTHER FROM THE PLAYER when two are equally
# close. Loot drifts back toward the wilds rather than into your lap, so a
# contested board makes reaching a piece worth something. Returns where it went,
# or OFF_FIELD when the board has no room left for it.
func _displace_drop(cell: Vector2i) -> Vector2i:
	if not drops.has(cell):
		return cell
	var held: Dictionary = drops[cell]
	drops.erase(cell)
	# NEVER back onto the square it is being shoved off. In the live path the body
	# has already moved in, so `occupancy` rules the cell out anyway — but "get out
	# of the way" must not depend on the caller having moved first, or the rule
	# reads as "sometimes".
	var to: Vector2i = _free_drop_cell(cell, cell)
	if to != OFF_FIELD:
		drops[to] = held
	return to

# The nearest square to `from` that a chest can lie on: no body standing in it, no
# unit on it, no other chest, and on the board. Ties break TOWARD THE BACK (the
# higher column), which is away from the player. OFF_FIELD when there is none.
# `avoid` is one more square that is out of bounds for this search — the one a
# chest is being shoved OFF (see _displace_drop).
#
# Distance is measured in squares walked (Manhattan), not in a straight line: the
# board is a grid the bodies cross a column at a time, and "nearest" should mean
# the same thing to the loot as it does to them.
func _free_drop_cell(from: Vector2i, avoid: Vector2i = OFF_FIELD) -> Vector2i:
	var taken: Dictionary = occupancy()
	var best: Vector2i = OFF_FIELD
	var best_key: Array = []
	var board_rows: int = grid_rows()
	for col in range(1, grid_cols() + 1):
		for row in range(board_rows):
			var cell := Vector2i(col, row)
			if cell == avoid or taken.has(cell) or drops.has(cell) or units.has(cell):
				continue
			# distance first, then the FURTHEST column, then the nearest row — so a
			# tie is broken away from the player and then stably.
			var key: Array = [absi(col - from.x) + absi(row - from.y), -col,
				absi(row - from.y)]
			if best == OFF_FIELD or _key_before(key, best_key):
				best = cell
				best_key = key
	return best

# Put a piece of loot down SOMEWHERE — a random free square of the battlefield,
# for loot that came from nowhere in particular (Fanny Pack, §8.2: a piece shaken
# loose by a hit rather than dropped by a body that fell). Returns where it landed,
# or OFF_FIELD when the floor is full and there was nowhere to put it.
#
# RANDOM, not the nearest free cell, and that is the difference between this and
# every other call into `place_drop`. Loot dropped by a defeat belongs on the
# square that body fell in — the drop is a fact ABOUT that square. This one has no
# such square, and always laying it at the front of the board would make it a free
# pickup rather than something the player has to go and stand on. A cell is picked
# at random and `place_drop` does the rest, so a square that turns out to be taken
# still finds room the way a displaced drop does.
func drop_loot_anywhere(loot: Dictionary) -> Vector2i:
	if loot.is_empty():
		return OFF_FIELD
	var cell: Vector2i = random_free_cell()
	if cell == OFF_FIELD:
		return OFF_FIELD
	return place_drop(cell, loot)

# A random square nothing stands or lies on, or OFF_FIELD when there is none.
# Public for the screens that put a piece down "somewhere" (FullInventory's floor).
#
# THE BOARD'S HEIGHT IS READ ONCE, NOT ONCE A COLUMN (the test bot, 10 Dec 2026),
# here and in every scan of the whole board: `grid_rows()` asks the relics held,
# and a 111-column board asked it 111 times a scan. Nothing a scan does moves it.
func random_free_cell() -> Vector2i:
	var free: Array = []
	var taken: Dictionary = occupancy()
	var board_rows: int = grid_rows()
	for col in range(1, grid_cols() + 1):
		for row in range(board_rows):
			var cell := Vector2i(col, row)
			if taken.has(cell) or drops.has(cell) or units.has(cell):
				continue
			free.append(cell)
	if free.is_empty():
		return OFF_FIELD
	return free[randi() % free.size()]

# Whether `drop_loot_anywhere` has a square to put a piece on.
func floor_has_room() -> bool:
	var taken: Dictionary = occupancy()
	var board_rows: int = grid_rows()
	for col in range(1, grid_cols() + 1):
		for row in range(board_rows):
			var cell := Vector2i(col, row)
			if not (taken.has(cell) or drops.has(cell) or units.has(cell)):
				return true
	return false

# Lexicographic "is a closer match than", for _free_drop_cell's sort key.
func _key_before(a: Array, b: Array) -> bool:
	for i in range(mini(a.size(), b.size())):
		if int(a[i]) != int(b[i]):
			return int(a[i]) < int(b[i])
	return false

# The floor as JSON-safe rows, and back. A loot entry is already JSON-safe (it is
# what the pack itself is saved as), so it rides across whole — no catalogue
# lookup on the way back in, because the roll it carries IS the piece. A row with
# nothing on it is dropped, the same rule a stale enemy id gets.
#
# A save written while the floor still held RELIC CHESTS (`items`) is read as an
# empty floor rather than as an error: those chests are the reward screen's now,
# and there is no square on the new board that means the same thing.
func _serialize_drops() -> Array:
	var out: Array = []
	for cell in drops.keys():
		var held: Dictionary = drops[cell]
		var loot = held.get("loot")
		if not (loot is Dictionary) or (loot as Dictionary).is_empty():
			continue
		out.append({"col": int(cell.x), "row": int(cell.y),
			"loot": (loot as Dictionary).duplicate(true),
			"boss": bool(held.get("boss", false))})
	return out

func _restore_drops(raw) -> void:
	drops.clear()
	if not (raw is Array):
		return
	for row in raw:
		if not (row is Dictionary):
			continue
		var cell := Vector2i(int(row.get("col", 0)), int(row.get("row", 0)))
		if not _on_board(cell.x, cell.y):
			continue
		var loot = row.get("loot")
		if not (loot is Dictionary) or (loot as Dictionary).is_empty():
			continue
		drops[cell] = {"loot": (loot as Dictionary).duplicate(true),
			"boss": bool(row.get("boss", false))}

# The chest-point breakdown, as ids rather than resources (see the payload). The
# POINTS are written down rather than re-derived from the enemy on load: a row is
# a record of what was actually banked, and re-reading it off a sheet that has
# since been re-tuned would make a saved run's chest disagree with the faces
# beside it.
func _serialize_chest_sources() -> Array:
	var out: Array = []
	for row in chest_point_sources:
		if not (row is Dictionary):
			continue
		var enemy: GoalEnemyData = (row as Dictionary).get("enemy")
		if enemy == null:
			continue
		out.append({"enemy": String(enemy.id), "points": int(row.get("points", 0))})
	return out

# …and back. A row whose enemy is no longer in the catalog is DROPPED, and its
# points with it — the pool it explains is restored from `chest_points` on its
# own, so the arithmetic on the haul screen would stop adding up. Better a
# breakdown that says nothing than one that says the wrong sum, and
# PostCombatScreen.chest_reason falls back to plain words when the rows do not
# account for the pool.
func _restore_chest_sources(raw) -> void:
	chest_point_sources.clear()
	if not (raw is Array):
		return
	for row in raw:
		if not (row is Dictionary):
			continue
		var enemy: GoalEnemyData = Data.get_goal_enemy_any(StringName(row.get("enemy", "")))
		if enemy == null:
			continue
		chest_point_sources.append({"enemy": enemy, "points": int(row.get("points", 0))})

# --- the ground: tile effects and units (§17) -------------------------------

# What is on `cell`, or null. The two lookups are separate because the two things
# are: a caller asking "is this cell on fire" must not have to know that a mine
# might be standing in it.
func tile_at(cell: Vector2i) -> TileEffectData:
	var held = tiles.get(cell)
	return Data.get_tile(StringName(held["id"])) if held != null else null

func unit_at(cell: Vector2i) -> UnitData:
	var held = units.get(cell)
	return Data.get_unit(StringName(held["id"])) if held != null else null

# The tile lying ON TOP of `cell`'s ground (Glass), or null. See `tiles_top`.
func top_tile_at(cell: Vector2i) -> TileEffectData:
	var held = tiles_top.get(cell)
	return Data.get_tile(StringName(held["id"])) if held != null else null

# Every tile on `cell`, the ground's first and then the one on top: the order the
# board fires them in and the card lists them in.
func tiles_on(cell: Vector2i) -> Array:
	var out: Array = []
	for t in [tile_at(cell), top_tile_at(cell)]:
		if t != null:
			out.append(t)
	return out

# The layer a tile of that kind is kept in.
func _tile_layer(top: bool) -> Dictionary:
	return tiles_top if top else tiles

# How many more GAMES the tile effect on `cell` survives (0 for a bare cell, or
# for one carrying a tile that never decays). `top` asks about the tile on top.
func tile_games_left(cell: Vector2i, top: bool = false) -> int:
	var held = _tile_layer(top).get(cell)
	return int(held.get("games", 0)) if held != null else 0

# Lay a tile effect on `cell`. Refuses ground that is off the board and a tile the
# catalog doesn't know; RE-lays one that is already there, which is what makes a
# second Scroll of Fire on the same column a refresh rather than a waste. Returns
# true when the cell is carrying the tile afterwards — false when the interaction
# it triggered took it straight back off again (fire laid onto a mine).
func apply_tile(cell: Vector2i, tile_id: StringName) -> bool:
	var tile: TileEffectData = Data.get_tile(tile_id)
	if tile == null or not _on_board(cell.x, cell.y):
		return false
	# A TILE ON TOP (Glass) lies over whatever the ground is and leaves it be: it
	# replaces only the tile on top before it. Nothing on the ground cancels it, and
	# it settles nothing with a unit (no top tile names one).
	if tile.is_top():
		tiles_top[cell] = {"id": tile_id, "games": tile.starting_life()}
		_fire_tile_on_standing(cell, true)
		loop_changed.emit()
		return tiles_top.has(cell)
	# TWO TILES THAT CANCEL (the sheet's tile-to-tile `Interactions`: Fire and Ice,
	# the owner, 30 Nov 2026 — "putting a fire tile on top of an ice tile will melt
	# the ice and leave nothing there"): either naming the other with `remove_tile`
	# leaves the square bare.
	var old: TileEffectData = tile_at(cell)
	if old != null and old.id != tile_id and (
			old.interaction_with(&"tile", tile_id).has("remove_tile")
			or tile.interaction_with(&"tile", old.id).has("remove_tile")):
		tiles.erase(cell)
		loop_changed.emit()
		return false
	tiles[cell] = {"id": tile_id, "games": tile.starting_life()}
	_settle_cell(cell)
	# The ground arriving UNDER a body bites it now (see _fire_tile_on_standing).
	# After _settle_cell, so fire laid onto a mine has already annihilated with it
	# and never bills anyone for a tile that is no longer there.
	_fire_tile_on_standing(cell)
	loop_changed.emit()
	return tiles.has(cell)

# A TILE EFFECT THAT LANDS ON AN OCCUPIED CELL FIRES ON THE SPOT. Walking into
# fire burns you and so does standing in it when it is lit under you — a Red
# Candle aimed at the square an enemy is on would otherwise be a click that did
# nothing visible until the enemy's next turn, which reads as the item having
# missed.
#
# It runs the tile's `enemy_enters` list and NOT the cell's unit's: the body did
# not step on anything, the ground changed around it, so the mine it was already
# standing on has no more reason to go off now than it had a moment ago.
#
# A body pays once per cell of its footprint, exactly as walking in does — a 2x2
# lit up across two of its squares takes two stacks. `top`: the tile just laid is
# the one on top (Glass), and only it bites — the ground under it was already
# there.
#
# THE BOARD'S SIZE IS READ ONCE, AND AGAIN ONLY AFTER SOMETHING HAS BURNED. Asking
# every body where it stands asked the size for each (see grid_cols); a Brimstone
# blast lays fire on its whole row and column, and each mine it catches lays
# another. On the test bot's run of 13,015 relics and 33 bodies (10 Dec 2026), one
# body shoved onto a mine froze the game for 15 s. Between two bodies nothing
# runs but these reads, so the size cannot move; only an effect can change the
# pack (a kill's payout) and with it the board, so the size is read again after one.
func _fire_tile_on_standing(cell: Vector2i, top: bool = false) -> void:
	var layer: Dictionary = _tile_layer(top)
	var tile: TileEffectData = top_tile_at(cell) if top else tile_at(cell)
	if tile == null or not tile.has_trigger(ON_ENTER):
		return
	var cols: int = grid_cols()
	var rows: int = grid_rows()
	for entry in stack.duplicate():
		if run_over or not layer.has(cell):
			return
		var instance: int = int(entry.get("instance", 0))
		if _index_of(instance) < 0 or not _entry_cells_in(entry, cols, rows).has(cell):
			continue
		if tile.is_ground() and is_flying(entry):
			continue
		for effect in tile.effects_for(ON_ENTER):
			if _index_of(instance) < 0:
				break
			_run_cell_effect(effect, cell, instance, top)
		cols = grid_cols()
		rows = grid_rows()

# Stand a unit on `cell`. Same rules as apply_tile, and the same return: false
# when what was already there consumed it on arrival.
func apply_unit(cell: Vector2i, unit_id: StringName) -> bool:
	var unit: UnitData = Data.get_unit(unit_id)
	if unit == null or not _on_board(cell.x, cell.y):
		return false
	units[cell] = {"id": unit_id, "health": maxi(1, unit.health)}
	_settle_cell(cell)
	loop_changed.emit()
	return units.has(cell)

# `top`: take off the tile on top (Glass) rather than the ground.
func remove_tile(cell: Vector2i, top: bool = false) -> bool:
	var layer: Dictionary = _tile_layer(top)
	if not layer.has(cell):
		return false
	layer.erase(cell)
	loop_changed.emit()
	return true

func remove_unit(cell: Vector2i) -> bool:
	if not units.has(cell):
		return false
	units.erase(cell)
	loop_changed.emit()
	return true

# Every cell of `col`, for the scrolls and items that cover a whole column.
func column_cells(col: int) -> Array:
	var out: Array = []
	if col < 1 or col > grid_cols():
		return out
	for row in range(grid_rows()):
		out.append(Vector2i(col, row))
	return out

# The cells an `apply_tile` / `apply_unit` effect means by its target word.
# `front` is column 1 (the strip that strikes next), `back` the spawn column, and
# `all` the whole board. An unknown word covers nothing rather than covering
# everything — a typo that blanketed the board would be a very expensive one.
func target_cells(target: String) -> Array:
	match target:
		"front":
			return column_cells(1)
		"back":
			return column_cells(grid_cols())
		"all":
			var out: Array = []
			for col in range(1, grid_cols() + 1):
				out.append_array(column_cells(col))
			return out
		_:
			return []

# THE SHAPE AN `area=` TOKEN NAMES, resolved relative to an AIMED cell
# (docs/potions-design.md §4.3). A thrown potion picks a square and its clauses
# say how far out from that square they reach; this is the whole of what those
# words mean, and it lives here for `target_cells`' reason — the board owns what
# a shape is, exactly as it owns what `front` means.
#
#   cell    the square that was clicked (the default, and what an unknown word
#           falls back to — a typo that blanketed the board would be expensive)
#   row     every column of that square's row
#   col     every row of that square's column
#   3x3     the square and its eight neighbours
#   5x5     the same, two out — Sacred Bark's widening of a 3x3 (§8.2)
#   cross   that row AND that column — the Bark's widening of a row or a column,
#           and deliberately the shape Brimstone already gives a bomb
#   board   every square
#   plus    the square and its four neighbours (docs/loot-passives.md §12)
#   diagonals  the square and its four diagonal neighbours
#   RxC     a rectangle, ROWS FIRST as an enemy's Size is: its rows CENTRED on the
#           square (an even height puts the extra row below), its columns running
#           AWAY from you starting at it — "1x2" is the square and the one behind
#           it. 3x3 and 5x5 are NOT read this way: they were words first (a centred
#           square), and potions rely on them.
#   a drawing  rows split by "/", "#" a square it hits, "." one it skips, "O" the
#           aimed square (hit). Left is toward you, so ".#./#O#/.#." is a plus.
#
# CLIPPED, NEVER WRAPPED. A 3x3 centred on the corner of a 4x4 board is four
# squares, and that is a real cost of aiming at the edge rather than something to
# be quietly refunded on the far side. An aimed cell that is off the board covers
# nothing at all.
func area_cells(cell: Vector2i, area: String = "cell") -> Array:
	if not _on_board(cell.x, cell.y):
		return []
	match area.to_lower():
		"row":
			var out: Array = []
			for col in range(1, grid_cols() + 1):
				out.append(Vector2i(col, cell.y))
			return out
		"col", "column":
			return column_cells(cell.x)
		"cross":
			var cross: Array = []
			var board_rows: int = grid_rows()
			for col in range(1, grid_cols() + 1):
				for row in range(board_rows):
					if row == cell.y or col == cell.x:
						cross.append(Vector2i(col, row))
			return cross
		"3x3":
			return _square_cells(cell, 1)
		"5x5":
			return _square_cells(cell, 2)
		"board", "all":
			return target_cells("all")
		"plus":
			return shape_cells(cell, ".#./#O#/.#.")
		"diagonals":
			return shape_cells(cell, "#.#/.O./#.#")
	var rect := RegEx.create_from_string("^(\\d+)x(\\d+)$").search(area.to_lower())
	if rect != null:
		return rect_cells(cell, int(rect.get_string(1)), int(rect.get_string(2)))
	# "N columns": the whole height of N columns, from `cell`'s AWAY from you
	# (Soul Eater's front two, the owner 29 Nov 2026). Clipped like a rectangle.
	var cols := RegEx.create_from_string("^(\\d+) columns?$").search(area.to_lower())
	if cols != null:
		var block: Array = []
		for col in range(cell.x, cell.x + maxi(1, int(cols.get_string(1)))):
			block.append_array(column_cells(col))
		return block
	if area.contains("O"):
		return shape_cells(cell, area)
	return [cell]

# An RxC rectangle laid from `cell` (see area_cells): `rows` centred on it, the
# extra row of an even height below; `cols` from it AWAY from you. Clipped.
func rect_cells(cell: Vector2i, rows: int, cols: int) -> Array:
	var out: Array = []
	@warning_ignore("integer_division")
	var top: int = cell.y - (rows - 1) / 2
	for col in range(cell.x, cell.x + maxi(1, cols)):
		for row in range(top, top + maxi(1, rows)):
			if _on_board(col, row):
				out.append(Vector2i(col, row))
	return out

# A DRAWN shape laid with its "O" on `cell` (see area_cells). Clipped; a drawing
# with no "O" covers nothing, since there is nowhere to lay it.
func shape_cells(cell: Vector2i, drawing: String) -> Array:
	var lines: PackedStringArray = drawing.split("/")
	var origin := Vector2i(-1, -1)
	for r in range(lines.size()):
		var c: int = lines[r].find("O")
		if c >= 0:
			origin = Vector2i(c, r)
			break
	if origin.x < 0:
		return []
	var out: Array = []
	for r in range(lines.size()):
		for c in range(lines[r].length()):
			var ch: String = lines[r][c]
			if ch != "#" and ch != "O":
				continue
			var at := Vector2i(cell.x + c - origin.x, cell.y + r - origin.y)
			if _on_board(at.x, at.y):
				out.append(at)
	return out

# The clipped square of `radius` around `cell`, in the board's own column-major
# order so two areas of the same shape always list their cells the same way.
func _square_cells(cell: Vector2i, radius: int) -> Array:
	var out: Array = []
	for col in range(cell.x - radius, cell.x + radius + 1):
		for row in range(cell.y - radius, cell.y + radius + 1):
			if _on_board(col, row):
				out.append(Vector2i(col, row))
	return out

# THE BODIES AN AREA COVERS, deduped — the second half of §4.3's rule that an area
# resolves TWICE and the two lists are not the same. The tile clauses want cells;
# anything aimed at a body wants instances, ONCE EACH however many of the squares
# that body is standing on (decision #26). A 2x2 under a 3x3 throw takes 1 damage
# and +3 Burn, not 4 and 12.
#
# That follows the BOMB rather than the tile, and the difference between them is
# the difference between a thing that happens once and ground that keeps
# happening: `_blast_instances` dedupes, a fire tile bills per cell every turn
# (§17.2). A thrown potion is the first kind — and the fire it leaves behind is
# still the second, so a wide body pays for being wide on the clock instead.
func area_instances(cells: Array) -> Array:
	return _blast_instances(cells)

# The cells nothing at all is on: no body's footprint, no unit, and no tile
# effect. This is "a random empty Tile" in the Landmines item's own words, and it
# is deliberately the strictest reading — a mine dropped onto burning ground would
# go off on the spot and the item's whole payout for that game with it.
func empty_cells() -> Array:
	var taken: Dictionary = occupancy()
	var out: Array = []
	var board_rows: int = grid_rows()
	for col in range(1, grid_cols() + 1):
		for row in range(board_rows):
			var cell := Vector2i(col, row)
			if taken.has(cell) or units.has(cell) or tiles.has(cell) \
					or tiles_top.has(cell):
				continue
			out.append(cell)
	return out

# One random empty cell, or a cell off the board when there is none — a caller
# checks with `_on_board` (or just passes it to apply_unit, which refuses it).
func random_empty_cell() -> Vector2i:
	var free: Array = empty_cells()
	if free.is_empty():
		return Vector2i(offgrid_col(), 0)
	return free[randi() % free.size()]

# WHAT A TILE EFFECT AND A UNIT DO TO EACH OTHER when they end up sharing a cell.
# Called after either one lands, from either direction, so a mine dropped into
# fire and fire laid onto a mine are the same event resolved by the same code.
#
# BOTH SIDES of a pairing author the outcome (§17) and the two lists are UNIONED,
# so an interaction written on one sheet only still resolves — a tile that knows
# about a unit the unit has never heard of still fires.
func _settle_cell(cell: Vector2i) -> void:
	var tile: TileEffectData = tile_at(cell)
	var unit: UnitData = unit_at(cell)
	if tile == null or unit == null:
		return
	var outcomes: Dictionary = {}
	for token in tile.interaction_with(&"unit", unit.id):
		outcomes[token] = true
	for token in unit.interaction_with(&"tile", tile.id):
		outcomes[token] = true
	if outcomes.is_empty():
		return
	# The pieces come off the board BEFORE the blast resolves. A detonation with
	# Hot Bombs owned lays fire back over its own cell, and a mine that was still
	# sitting there would be set off by the fire it just caused.
	if outcomes.has("remove_tile"):
		tiles.erase(cell)
	if outcomes.has("remove_unit"):
		# A FROZEN BODY MELTS WHOLE (Frozen Body's `tile fire: remove_unit`): fire
		# on any square of the block thaws all of it, and it leaves the grid.
		if is_frozen_at(cell):
			var e: GoalEnemyData = frozen_enemy_at(cell)
			_shatter(frozen_group_at(cell))
			GameLog.add("The frozen %s thaws in the fire." % (
				e.display_name if e != null else "body"), UITheme.TEXT_DIM)
		units.erase(cell)
	if outcomes.has("detonate_unit"):
		detonate_unit(cell)

# Set off the unit standing on `cell`: it is spent, and then it goes off as a
# PROXY BOMB — no Bomb charge is paid, but every bomb modifier in the pack reads
# it (see `_explode`). Returns true when there was something there to set off.
func detonate_unit(cell: Vector2i) -> bool:
	if not units.has(cell):
		return false
	if _chain_depth >= MAX_CHAIN:
		# Ran out of rope. The unit is still spent, so the chain shortens rather
		# than looping — a board that hit this is a board with sixteen mines going
		# off on it, and the seventeenth quietly not exploding is the least
		# surprising way to stop.
		units.erase(cell)
		return false
	units.erase(cell)
	_chain_depth += 1
	_explode([cell])
	_chain_depth -= 1
	loop_changed.emit()
	return true

# DAMAGE THE THING STANDING ON `cell` (§4.7). Its Health comes down, and when that
# runs out its `damaged:` list runs and it comes off the board. Returns true when
# this is the blow that spent it.
#
# THE LIST RUNS WITH THE UNIT STILL STANDING THERE, and it is taken off afterwards
# only if the list left it there. `detonate` in the list puts it back through
# `detonate_unit` — which is where the spend, the chain guard and every bomb
# modifier live, and which refuses a cell with nothing on it — so a mine erased
# ahead of its own trigger would quietly fail to go off. What comes back is the
# MINE's blast, carrying Brimstone, Sticky, Hot Bombs and `bomb_used`, while the
# damage that set it off stays the potion's own and un-upgraded.
#
# NOBODY TRIGGERED IT, so the effects run with no instance: a `damaged:
# apply_status` has no body to put a status on and lands on nothing, which is the
# honest answer rather than a guess at who was nearby.
func damage_unit(cell: Vector2i, amount: int = 1) -> bool:
	var held = units.get(cell)
	if held == null or amount <= 0:
		return false
	var unit: UnitData = unit_at(cell)
	var left: int = int(held.get("health", 1)) - amount
	if left > 0:
		held["health"] = left
		loop_changed.emit()
		return false
	if unit != null:
		for effect in unit.effects_for(ON_DAMAGED):
			_run_cell_effect(effect, cell, 0)
	# Spent either way. A unit whose Health ran out and whose list did NOT take it
	# off the board is still destroyed — the Health column is what it takes to
	# break the thing, and a `damaged:` list is what breaking it sets off.
	#
	# A FROZEN BODY BREAKS WHOLE: a 2x2 enemy frozen solid is one block of ice
	# across four cells, and one blow on any of them shatters all four.
	if held.has("group"):
		_shatter(int(held["group"]))
	units.erase(cell)
	if unit != null:
		_unit_destroyed(unit, cell)
	loop_changed.emit()
	return true

# WHAT A BROKEN UNIT LEAVES (UnitData.on_destruction): every `always` outcome, then
# one weighted draw from `one_of`. After it is off the board, so a drop can lie on
# the square it stood on. Who broke it does not matter — a body's swing pays out
# the same as the player's bomb.
func _unit_destroyed(unit: UnitData, cell: Vector2i) -> void:
	var table: Dictionary = unit.on_destruction
	for outcome in table.get("always", []):
		_run_destruction(outcome, cell, unit)
	var one_of: Array = table.get("one_of", [])
	if not one_of.is_empty():
		var weights: Array = []
		for o in one_of:
			weights.append(float((o as Dictionary).get("chance", 0.0)))
		var got = Locations.pick_weighted(one_of, weights)
		if got is Dictionary:
			_run_destruction(got, cell, unit)

func _run_destruction(outcome: Dictionary, cell: Vector2i, unit: UnitData) -> void:
	var what: String = unit.display_name
	match String(outcome.get("op", "")):
		"loot":
			place_drop(cell, GameState.roll_loot_entry())
		"give":
			var entry: Dictionary = _loot_entry_for(String(outcome.get("kind", "")),
				StringName(String(outcome.get("id", ""))))
			if not entry.is_empty():
				place_drop(cell, entry)
		"spawn_enemy":
			# OUT OF THE UNIT, not in at the back: the body stands on the square the
			# unit stood on, or the nearest one its shape fits — a fly that crawled
			# out of a poop in the front column and appeared five columns away was
			# not the poop's fly. Only a board with no room for it at all walks it
			# on the ordinary way.
			var e: GoalEnemyData = roll_conjured_enemy(RunDifficulty.current_tier(),
				StringName(String(outcome.get("tag", ""))))
			if e != null and summon(e, nearest_open_cell(e, cell)) > 0:
				loop_changed.emit()
				var msg: String = "%s crawled out of the %s." % [e.display_name, what]
				GameLog.add(msg, UITheme.DANGER)
				Notifications.notify(msg, UITheme.DANGER)
		"gold":
			GameState.change_gold(int(outcome.get("value", 0)))
			GameLog.add("The %s paid %d Gold." % [what, int(outcome.get("value", 0))], UITheme.GOLD)
		"heal":
			GameState.change_hp(int(outcome.get("value", 0)))
			GameLog.add("The %s healed you for %d." % [what, int(outcome.get("value", 0))],
				UITheme.GOLD)

# A pack entry for one named piece of loot, or {} for an id the catalog lacks.
func _loot_entry_for(kind: String, id: StringName) -> Dictionary:
	var def: Resource = null
	match kind:
		"trinket": def = Data.get_trinket(id)
		"scroll": def = Data.get_scroll(id)
		"potion": def = Data.get_potion(id)
		"card": def = Data.get_card(id)
		"wand": def = Data.get_wand(id)
		"bag": def = Data.get_bag(id)
		"weapon":
			var w: WeaponData = Data.get_weapon(id)
			return WeaponSystem.new_entry(w) if w != null else {}
	if def == null:
		return {}
	return {"type": kind, "id": id, "rarity": def.get("rarity")}

# The same blow across a list of cells — what a thrown potion's `deal_damage` and
# a bomb blast both do to the GROUND they cover, after they have finished with the
# bodies standing on it. Returns how many units it spent.
#
# ORDER MATTERS and it is the caller's (§4.7): bodies first, ground second, the
# same ordering `_explode` already uses when it lays Hot Bombs' fire after its
# damage — so a body killed by the bottle is gone before the mine's blast looks
# for targets. The cells are snapshotted because a detonation moves the board out
# from under the walk.
func damage_ground(cells: Array, amount: int = 1) -> int:
	var spent: int = 0
	for cell in cells.duplicate():
		# ONLY ENEMIES CAN DAMAGE A FROZEN BODY (the owner, 29 Nov 2026). This is
		# the player's way of hitting ground — a bomb, a thrown potion, a wand —
		# so it passes the ice by; an enemy's swing comes through damage_unit.
		if is_frozen_at(cell):
			continue
		if damage_unit(cell, amount):
			spent += 1
	return spent

# Fire whatever is on `cells` at the body `entry` — the one place a tile effect or
# a unit acts on somebody. `trigger` is ON_ENTER, ON_TURN_START or ON_ATTACK.
#
# The body may not survive it (a mine goes off under a 1-Health follower), so this
# returns whether it is STILL ON THE BOARD, and every caller that was going to
# keep moving it checks that before doing so.
func _fire_cell_triggers(entry: Dictionary, cells: Array, trigger: StringName) -> bool:
	var instance: int = int(entry.get("instance", 0))
	# FLYING (the owner, 12 Dec 2026): `ground`-tagged tiles and units do nothing
	# to this body — Ice, Web, Glass, a Landmine. Fire is not ground and burns it.
	var flying: bool = is_flying(entry)
	for cell in cells:
		if _index_of(instance) < 0:
			return false
		# The unit first, then the ground under it: a mine going off is the louder
		# event, and resolving it first means a body the blast kills is never also
		# billed for the fire it was standing on.
		var unit: UnitData = unit_at(cell)
		if unit != null and not (flying and unit.has_tag(&"ground")):
			for effect in unit.effects_for(trigger):
				_run_cell_effect(effect, cell, instance)
		if _index_of(instance) < 0:
			return false
		# The ground, then the tile on top of it (Glass over fire or ice): both
		# bite, in that order — so a body that slid onto glass-covered ice has its
		# Freeze before its Bleed, and a burning body melts the ice under the glass
		# and is still cut by it.
		for top in [false, true]:
			if _index_of(instance) < 0:
				return false
			var tile: TileEffectData = top_tile_at(cell) if top else tile_at(cell)
			# FLYING passes over the ground — no Freeze, no slide, no web caught,
			# no cut; a web it flew over is still there for the next body.
			if tile == null or (flying and tile.is_ground()):
				continue
			for effect in tile.effects_for(trigger):
				_run_cell_effect(effect, cell, instance, top)
			# A ONE-SHOT TILE GOES OUT THE MOMENT IT CATCHES SOMETHING (§17). Web is
			# the roster's first: you walk into it once. It is taken off HERE rather
			# than in `_decay_tiles`, because its clock is measured in bites and not
			# in games — a web nobody steps in is still there three games later,
			# where a fire nobody steps in is not.
			#
			# The check is whether the LAYER still has the cell rather than the tile
			# it fired: an interaction may already have cleared the square (fire onto
			# a mine), and clearing an empty cell twice is one wasted signal rather
			# than a bug.
			if tile.decay_on_trigger and _tile_layer(top).has(cell):
				remove_tile(cell, top)
	return _index_of(instance) >= 0

# One effect out of a tile's or a unit's authored list. Deliberately a short
# vocabulary: `apply_status` puts something on the body that triggered it, and
# `detonate` sets the cell's unit off. Anything else is content the code hasn't
# grown yet, and says so rather than failing silently.
# `top`: the effect is the tile on top's (Glass), so a status it cancels spends
# that tile rather than the ground under it.
func _run_cell_effect(effect: Dictionary, cell: Vector2i, instance: int,
		top: bool = false) -> void:
	match String(effect.get("op", "")):
		"apply_status":
			# THE GROUND MEETING THE STATUS IT CANCELS (the owner, 30 Nov 2026: "an
			# enemy with burn will [lose] 1 Burn for each tile they go over, since
			# freeze cancels out burn, and that will also melt away the ice, leaving
			# nothing"). A tile's status landing on a body that carries one it cancels
			# (the sheet's `Cancels`: Freeze and Burn) takes ONE stack off it, lands
			# nothing, and the tile is spent — ice melts under a burning body, fire
			# goes out under a frozen one. Stack for stack here, where a status given
			# any other way clears the whole of the other (_add_status_to).
			var sid := StringName(effect.get("status", ""))
			if _ground_cancels(sid, cell, instance, top):
				return
			apply_status_to(instance, sid, maxi(1, int(effect.get("value", 1))))
		"detonate":
			detonate_unit(cell)
		"slide":
			# Read by `_move_entry` once the square's effects are done: the slide
			# needs the way the body came, which only the move knows.
			if instance > 0:
				_slide_wanted[instance] = true
		_:
			push_warning("GameLoop2: unknown tile/unit effect %s" % effect)

# THE START OF AN ENEMY TURN, for the ground everyone is standing on. Fires before
# anything swings, so a body that has been parked on fire all game is burning
# before it strikes rather than after — and a mine it was somehow sitting on takes
# it out before it gets the swing at all.
#
# A body pays PER CELL, so a 2x2 standing on two fire tiles takes two stacks. That
# is the same rule footprints follow everywhere else on this board: a big body
# covers more ground and more ground is more of everything.
# Does this body FLY (the Flying ability's `flying` op)? It passes over every
# `ground`-tagged tile and unit (_fire_cell_triggers, _fire_tile_on_standing).
func is_flying(entry: Dictionary) -> bool:
	return entry_has_op(entry, &"flying")

# The same question about an enemy not yet on the board (its authored abilities),
# for routing a body before it has an entry.
func _enemy_flies(enemy: GoalEnemyData) -> bool:
	if enemy == null:
		return false
	for row in enemy.abilities:
		var a: AbilityData = Data.get_ability(StringName((row as Dictionary).get("id", &"")))
		if a != null and a.has_op(&"flying"):
			return true
	return false

func _fire_turn_start_cells() -> void:
	for entry in stack.duplicate():
		if run_over:
			return
		if _index_of(int(entry.get("instance", 0))) < 0:
			continue
		_fire_cell_triggers(entry, entry_cells(entry), ON_TURN_START)

# A BODY THAT SWUNG, for the ground it swung from (ON_ATTACK). Per cell of its
# footprint, the turn-start rule: a 2x2 fighting from two squares of glass takes
# two stacks. Nothing for a body its own swing already killed (Bleed's recoil).
func _fire_attack_cells(entry: Dictionary) -> void:
	if run_over or _index_of(int(entry.get("instance", 0))) < 0:
		return
	_fire_cell_triggers(entry, entry_cells(entry), ON_ATTACK)

# MOVE ONE BODY and pay whatever the ground it just covered charges. THE one place
# an on-board entry changes cells — a step, a spawn, a push, a board that grew
# under it all come through here — so there is nowhere for "does walking into fire
# burn you?" to be answered twice.
#
# Returns whether the body is still on the board afterwards.
func _move_entry(entry: Dictionary, row: int, col: int) -> bool:
	var before: Dictionary = {}
	for cell in entry_cells(entry):
		before[cell] = true
	var from := Vector2i(int(entry.get("col", offgrid_col())), int(entry.get("row", 0)))
	entry["row"] = row
	entry["col"] = col
	var entered: Array = []
	for cell in entry_cells(entry):
		if not before.has(cell):
			entered.append(cell)
	if entered.is_empty():
		return true
	# ANYTHING LYING THERE GETS OUT OF THE WAY (§8.2). Before the ground's own
	# triggers, because a chest is not part of the ground: it is loot on the floor,
	# and a body walking over it shoves it aside rather than setting it off.
	for cell in entered:
		if drops.has(cell):
			_displace_drop(cell)
	var inst: int = int(entry.get("instance", 0))
	_slide_wanted.erase(inst)
	var alive: bool = _fire_cell_triggers(entry, entered, ON_ENTER)
	# ICE (the owner, 30 Nov 2026): a square it entered said `slide`, so it carries
	# on the way it came — a square at a time, each an arrival of its own (so the
	# next square of ice adds its Freeze and says `slide` again) — until something
	# is in the way or the square it lands on does not slide it. Only a STEP has a
	# way it came: a body put down somewhere (a teleport, a split's brood landing
	# where its parent fell) does not slide. A body WALKING ONTO THE BOARD does (the
	# owner, 30 Nov 2026): it comes on from beyond the back column, whatever lane it
	# waited beside, so its way is forward.
	if alive and _slide_wanted.has(inst):
		_slide_wanted.erase(inst)
		var dir := Vector2i(col, row) - from
		if from.x > grid_cols():
			dir = PUSH_FORWARD
		if absi(dir.x) <= 1 and absi(dir.y) <= 1 \
				and dir != Vector2i.ZERO and _slide_depth < MAX_SLIDE \
				and _slide_fits(entry, row + dir.y, col + dir.x):
			_slide_depth += 1
			alive = _move_entry(entry, row + dir.y, col + dir.x)
			_slide_depth -= 1
	return alive

# AN ENEMY'S SWING REACHED YOU (the `enemy_hit_you` item trigger, Ring of Frost, the
# owner, 1 Dec 2026): what you carry answers with the body that swung as its
# target, so `apply_status … target=enemy` lands on whoever hit you. Once per swing,
# whether shields took it or not; not once the run is over.
func _enemy_hit_you(instance: int, hit: Dictionary) -> void:
	if run_over or entry_for(instance).is_empty():
		return
	GameState.fire_run_item_triggers("enemy_hit_you", {"target": instance,
		"damage": int(hit.get("damage", 0)), "blocked": int(hit.get("blocked", 0))})

# A tile's `status_id` meeting, on body `instance`, a status it cancels: one stack
# of that comes off, and the tile on `cell` is spent — the ground's, or the one on
# top's when `top`. Whether that happened.
func _ground_cancels(status_id: StringName, cell: Vector2i, instance: int,
		top: bool = false) -> bool:
	var incoming: StatusData = Data.get_status(status_id)
	var entry: Dictionary = entry_for(instance)
	if incoming == null or entry.is_empty():
		return false
	for other in incoming.cancels:
		var oid := StringName(other)
		if entry_status_stacks(entry, oid) <= 0:
			continue
		_spend_one_stack(entry, oid)
		var tile: TileEffectData = top_tile_at(cell) if top else tile_at(cell)
		var gone: StatusData = Data.get_status(oid)
		_tile_layer(top).erase(cell)
		GameLog.add("%s on %s: -1 %s, and the %s is gone." % [
			incoming.display_name, _entry_name(entry),
			gone.display_name if gone != null else String(oid),
			tile.display_name.to_lower() if tile != null else "tile"], UITheme.TEXT_DIM)
		loop_changed.emit()
		return true
	return false

# One stack of `status_id` off `entry`: an owned one first, else a borrowed one.
func _spend_one_stack(entry: Dictionary, status_id: StringName) -> void:
	if int((entry.get("statuses", {}) as Dictionary).get(status_id, 0)) > 0:
		_add_status_to(entry, status_id, -1)
		return
	var rows: Array = entry.get("timed_statuses", [])
	for i in range(rows.size()):
		var row: Dictionary = rows[i]
		if StringName(row.get("id", &"")) != status_id:
			continue
		row["stacks"] = int(row.get("stacks", 0)) - 1
		if int(row["stacks"]) <= 0:
			rows.remove_at(i)
		entry["timed_statuses"] = rows
		return

# The bodies a square they just entered told to SLIDE (`slide`, Ice), read by
# `_move_entry` once that square's effects have run. And how deep a slide is
# running, so a board paved with ice cannot slide a body round forever.
var _slide_wanted: Dictionary = {}
var _slide_depth: int = 0
const MAX_SLIDE := 32

# Whether `entry` could slide to (row, col): every cell of it on the board, none
# of them taken by another body or a blocking unit.
func _slide_fits(entry: Dictionary, row: int, col: int) -> bool:
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return false
	for c in footprint_at(enemy, row, col):
		if not _on_board(c.x, c.y):
			return false
	return fits_at(enemy, row, col, int(entry.get("instance", 0)))

# Does the ground on `cell` slide what enters it (a tile with `slide`, Ice)?
func slides_at(cell: Vector2i) -> bool:
	var tile: TileEffectData = tile_at(cell)
	return tile != null and tile.slides()

# The tile effects burn down by one GAME. Called once from beat_game, when the
# game the player reported is finished with — beaten or not, since the ground
# burns for the time spent rather than for the result (§17). Returns the cells
# that went out, for the resolve log.
# One game has been resolved, so every BORROWED status is a game closer to gone
# (docs/potions-design.md §5.1). Runs for the player and for every body on the
# board in one pass, because a thrown potion and a quaffed one are the same clock
# pointed at different holders — and beside `_decay_tiles` for the same reason
# that one is where it is: the ground and the buff both measure their lives in
# games played, beaten or missed.
#
# Returns what ran out, as [{status, stacks, who}], for the resolve log.
func _expire_timed_statuses() -> Array:
	var out: Array = []
	for row in GameState.tick_timed_statuses():
		var sd: StatusData = Data.get_status(StringName(row.get("id", &"")))
		if sd != null:
			out.append({"status": sd, "stacks": int(row.get("stacks", 0)), "who": "player"})
	for entry in stack:
		for row in _tick_entry_timed(entry):
			var sd: StatusData = Data.get_status(StringName(row.get("id", &"")))
			if sd != null:
				out.append({"status": sd, "stacks": int(row.get("stacks", 0)),
					"who": String((entry.get("enemy") as GoalEnemyData).display_name)})
	if not out.is_empty():
		loop_changed.emit()
	return out

# Tick one body's timed rows, dropping what ran out and TAKING BACK the shields
# those rows handed over (§5.5). The claw-back is `min(granted, pool)`: shields the
# body already spent are gone and are not billed twice, and a pool something else
# refilled is not raided to pay a debt this row no longer has.
#
# This is the one place a shield is removed by anything other than a hit, and it is
# deliberately narrow: only what a TIMED row granted, only when that row expires.
# A permanent Dexterity's shields behave exactly as §13.4 says they always did.
func _tick_entry_timed(entry: Dictionary) -> Array:
	var rows: Array = entry.get("timed_statuses", [])
	if rows.is_empty():
		return []
	var expired: Array = []
	var kept: Array = []
	for row in rows:
		row["games"] = int(row.get("games", 0)) - 1
		if int(row["games"]) <= 0:
			expired.append(row)
		else:
			kept.append(row)
	entry["timed_statuses"] = kept
	for row in expired:
		var owed: int = int(row.get("shield", 0))
		if owed > 0:
			entry["shield"] = maxi(0, int(entry.get("shield", 0)) - owed)
	return expired

# Both layers, each tile on its own clock: glass over a fire outlasts the fire
# when it was laid later, and the reverse.
func _decay_tiles() -> Array:
	var out: Array = []
	for layer in [tiles, tiles_top]:
		var gone: Array = []
		for cell in layer.keys():
			var held: Dictionary = layer[cell]
			var left: int = int(held.get("games", 0))
			if left <= 0:
				continue          # authored with no decay: it stays until something clears it
			left -= 1
			if left <= 0:
				gone.append(cell)
			else:
				held["games"] = left
		for cell in gone:
			layer.erase(cell)
			if not out.has(cell):
				out.append(cell)
	return out

# Take the ground off any cell the board no longer has. Runs with the stack's own
# re-seating (sync_grid_bounds), because a board that shrank has to lose its
# furniture for the same reason it has to lose the bodies standing off the edge:
# a tile at column 6 of a 5-wide board is one nothing can ever walk into and
# nothing can ever draw.
func _prune_offboard_cells() -> void:
	for layer in [tiles, tiles_top]:
		for cell in layer.keys():
			if not _on_board(cell.x, cell.y):
				layer.erase(cell)
	for cell in units.keys():
		if not _on_board(cell.x, cell.y):
			units.erase(cell)

# Stun a stacked enemy (Scroll of Scare Monster, §4.1): it loses its next TURN,
# neither striking nor stepping, and the stun ticks off with it. That is a whole
# game out in the wilds and a third of one on the Amulet's doorstep (§7.4).
# Stacks additively. Returns true if the target is on the stack.
#
# IT IS THE STATUS, and there is nothing else (§13.2). This used to write its own
# `entry["stun"]` counter, because Stun the mechanic predated Stun the status by a
# long way — and the two then sat side by side doing the same thing under two
# names, with two countdowns, two save fields and two ways to be drawn. Everything
# that stuns anything now goes through here and here goes through `apply_status_to`,
# so a body that has lost a turn has lost it for exactly one reason.
#
# What that buys beyond tidiness: the sheet's Stun row applies in full. Its
# `Decrease: Each Turn` is the countdown and its `skip_turn` is the lost turn — and
# that is ALL it is. Stun has no goal sides (§13.2): it once hung a "beat the game
# twice in a row" bonus off a stunned body, which asked for two wins on a status
# that wears off a stack a turn, and the owner cut it. So a goal hit's stun and a
# scroll's are the same stacks, with nothing to tell apart.
#
# `stacks` is how many turns it sits out. `by_player` says the PLAYER caused it —
# a weapon, a scroll, a bomb — which every caller but the goal hit's
# `_stun_survivor` does, so Strength's bonus lands (`player_stun`).
func stun(instance: int, stacks: int = 1, by_player: bool = true) -> bool:
	if entry_for(instance).is_empty():
		return false
	apply_status_to(instance, &"stun", player_stun(&"stun", stacks) if by_player else stacks)
	return true

# STRENGTH ON YOU (§13.4): `stacks` of `status_id` as they land when the PLAYER
# lays them on an enemy. Stun alone grows — on the player, Stun is the damage —
# by `GameState.stun_dealt_bonus()`, once per body per application, so a Cleave
# down a lane of three is three bodies each getting +X, the way Slay the Spire's
# Strength adds to every enemy a multi-target attack hits.
#
# Every place the player stuns asks here: `stun` above (weapons, scrolls, bombs),
# a card's `_hit_enemies`, and an item's or a scroll's `apply_status` aimed at the
# board. The ground does not (a Web's tile stun is the tile's, every turn, and +X
# a turn would hold a body in place for good), and neither does the goal hit.
#
# EMPTY SYRINGE (22 Nov 2026) is the same funnel for every OTHER status: a relic's
# `status_amplify` (+1 Bleed, +1 Poison) adds to each application the player lays
# on a body, so a thrown potion, a wand zap, a card's bounce and a weapon's Poison
# all ask here too (`GameState.status_amplify_bonus`).
func player_stun(status_id: StringName, stacks: int) -> int:
	if stacks <= 0:
		return stacks
	if status_id != &"stun":
		return stacks + GameState.status_amplify_bonus(status_id)
	return stacks + GameState.stun_dealt_bonus()

# How many turns `entry` is going to sit out. The one place the number is read off
# a body, so nothing has to know it is a status rather than a field.
func stun_stacks(entry: Dictionary) -> int:
	return entry_status_stacks(entry, &"stun")

# --- the location (docs/locations-design.md) --------------------------------
#
# The floor the run stands on between two difficulty steps. Dealt, never chosen:
# a Low one at the start (start_run), a new one of the new tier at every
# difficulty up (_capstone_if_due). What it does is LocationData's; the three
# halves below are what doing it means on this board.

# DEAL A NEW LOCATION if the run's tier has climbed past the one the current
# location was dealt for. Idempotent between steps, so every spawn path can ask.
func _location_if_due() -> void:
	var tier: int = RunDifficulty.current_tier()
	if location_tier == -2:
		# A save from before locations: adopt the tier it is at, and let the next
		# step be the first one that deals.
		location_tier = tier
		return
	if tier <= location_tier:
		return
	# The run's FIRST deal (start_run, tier -1 before it) is previewed on the
	# entrance screen, so it is not flagged for the chip to glow.
	var opening: bool = location_tier < 0
	location_tier = tier
	var loc: LocationData = Locations.deal(tier, null, location_id)
	if loc == null:
		return        # an empty roster: the run carries on with no floor
	enter_location(loc, not opening)

# Stand the run in `loc`: it replaces whatever was there and its actions start
# fresh at once, but its ARRIVE effects wait for the next game picked
# (`location_arrival_due`). Public so the dev panel and the tests can put a run
# anywhere. `flag` is whether the chip should glow for it (`location_unseen`).
func enter_location(loc: LocationData, flag: bool = true) -> void:
	if loc == null:
		return
	GameStats.mark_seen("location", loc.id)
	location_id = loc.id
	location_unseen = flag
	location_arrival_due = not loc.arrive.is_empty()
	location_uses = []
	for _a in loc.actions:
		location_uses.append(0)
	var msg: String = "You enter %s." % loc.display_name
	GameLog.add(msg, UITheme.GOLD)
	location_changed.emit(location_id)
	loop_changed.emit()

# "WHEN ENTERED": the location's arrive effects, ONCE, as the player enters it —
# which is the first game picked there. Called by every node arrival
# (choose_game), after that arrival's own bodies and
# capstone, so a location dealt by this very arrival lands with it. Public for
# the tests and the dev panel.
func land_location_arrival() -> void:
	if not location_arrival_due:
		return
	location_arrival_due = false
	var loc: LocationData = location()
	if loc == null:
		return
	for effect in loc.arrive:
		if effect is Dictionary:
			_run_location_effect(effect)
	loop_changed.emit()

func location() -> LocationData:
	return Locations.current()

# One ARRIVE effect. A short vocabulary on purpose (the sheet's grammar lives in
# tools/generate_location_tres.py); anything else says so rather than failing
# silently.
func _run_location_effect(effect: Dictionary) -> void:
	var n: int = maxi(1, int(effect.get("count", 1)))
	match String(effect.get("op", "")):
		"spawn_enemy":
			# Conjured, the way a curse's bill is: the run's tier, widening only
			# DOWN, and the tag is the promise — nothing is substituted for it.
			var tag := StringName(String(effect.get("tag", "")))
			var names: Array = []
			for _i in range(n):
				var e: GoalEnemyData = roll_conjured_enemy(RunDifficulty.current_tier(), tag)
				if e == null:
					break
				if spawn_to_stack(e) > 0:
					names.append(e.display_name)
			if not names.is_empty():
				var msg: String = "%s walked on." % ", ".join(PackedStringArray(names))
				GameLog.add(msg, UITheme.DANGER)
				Notifications.notify(msg, UITheme.DANGER)
		"place_tile":
			var tile_id := StringName(String(effect.get("tile", "")))
			for cell in _random_empty_cells(n):
				apply_tile(cell, tile_id)
		"place_unit":
			for cell in _random_empty_cells(n):
				var unit: UnitData = _roll_location_unit(effect)
				if unit != null:
					apply_unit(cell, unit.id)
		"effect":
			# Anything an item can do, in the item grammar (generate_location_tres.py).
			var inner = effect.get("effect", {})
			if inner is Dictionary:
				EffectSystem.apply(inner, {"source": "location"})
		_:
			push_warning("GameLoop2: unknown location effect %s" % effect)

# `n` distinct empty squares, at random — fewer when the board has fewer.
func _random_empty_cells(n: int) -> Array:
	var free: Array = empty_cells()
	free.shuffle()
	return free.slice(0, mini(n, free.size()))

# One unit of the effect's tag. `favour` takes `favour_pct` of the draw and the
# others share the rest evenly (Dross: an 80% plain Poop); each is then leaned by
# the location like any other roll.
func _roll_location_unit(effect: Dictionary) -> UnitData:
	var tag := StringName(String(effect.get("tag", "")))
	var pool: Array = Data.all_units().filter(func(u): return (u as UnitData).has_tag(tag))
	pool.sort_custom(func(a, b): return String(a.id) < String(b.id))
	if pool.is_empty():
		return null
	var favour := StringName(String(effect.get("favour", "")))
	var pct: float = clampf(float(effect.get("favour_pct", 0)), 0.0, 100.0)
	var others: int = pool.filter(func(u): return (u as UnitData).id != favour).size()
	var weights: Array = []
	for u in pool:
		var w: float = 1.0
		if favour != &"":
			if (u as UnitData).id == favour:
				w = pct if others > 0 else 100.0
			else:
				w = (100.0 - pct) / float(maxi(1, others))
		weights.append(w * Locations.weight_of(u))
	return Locations.pick_weighted(pool, weights)

# --- the location's actions: a button on its card, a few times per stay -------

func location_action_used(index: int) -> int:
	return int(location_uses[index]) if index >= 0 and index < location_uses.size() else 0

# Why action `index` cannot be taken right now, or "" when it can. Greyed rather
# than hidden on the card, like a machine's buttons: the reason is the text.
func location_action_blocked(index: int) -> String:
	var loc: LocationData = location()
	if loc == null or index < 0 or index >= loc.actions.size():
		return "Nothing here"
	if run_over:
		return "The run is over"
	var action: Dictionary = loc.actions[index]
	if location_action_used(index) >= int(action.get("limit", 1)):
		return "Used up"
	var cost: Dictionary = action.get("cost", {})
	var n: int = int(cost.get("value", 1))
	match String(cost.get("op", "")):
		"lose_max_hp":
			# Never the last of it: a button that kills you outright is not a trade.
			if GameState.max_hp - n < 1:
				return "Not enough Max Health"
		"spend":
			var stat: String = String(cost.get("stat", ""))
			if int(GameState.get(stat)) < n:
				return "Needs %d %s" % [n, stat.capitalize()]
	return ""

# Take action `index`: pay its cost, bank its payout. Returns false (and changes
# nothing) when it is blocked.
func use_location_action(index: int) -> bool:
	if location_action_blocked(index) != "":
		return false
	var loc: LocationData = location()
	var action: Dictionary = loc.actions[index]
	var cost: Dictionary = action.get("cost", {})
	var n: int = int(cost.get("value", 1))
	match String(cost.get("op", "")):
		"lose_max_hp":
			GameState.change_max_hp(-n)
		"spend":
			var stat: String = String(cost.get("stat", ""))
			if stat == "gold":
				GameState.change_gold(-n)
			else:
				GameState.set(stat, int(GameState.get(stat)) - n)
	var pay: Dictionary = action.get("pay", {})
	match String(pay.get("op", "")):
		"gain_chest":
			var size: int = int(pay.get("size", 0))
			GameState.grant_chest(1, int(Data.CHEST_SIZE_CHOICES.get(size, 1)),
				String(pay.get("pool", "")))
		"effect":
			var inner = pay.get("effect", {})
			if inner is Dictionary:
				EffectSystem.apply(inner, {"source": "location"})
	while location_uses.size() <= index:
		location_uses.append(0)
	location_uses[index] = location_action_used(index) + 1
	GameLog.add("%s: %s." % [loc.display_name,
		Locations.action_text(action, location_action_used(index))], UITheme.GOLD)
	GameState.emit_signal("inventory_changed")
	loop_changed.emit()
	return true

# --- push (§grid) ----------------------------------------------------------
#
# A push shoves one body ONE CELL, in any of the four cardinal directions, as a
# (column, row) delta. It used to be back-only, which made it a pure delay: buy a
# game or two of walking and nothing else. Four directions makes it a positioning
# verb instead, because the grid's own rules give each direction a different use:
#
#   BACK    the original — farther from the player, and off the front line.
#   UP/DOWN a LANE CHANGE, which is the one thing enemies can never do for
#           themselves. Shoving a body into a lane that already has something
#           parked in it puts it behind that body for good (path_blockers), and
#           shoving it out of one clears the lane it was blocking.
#   FORWARD closer to the player. Legal, and the player's own business: it hands
#           an enemy a free step, and it is also the only way to unjam a column
#           when the space you need is in front of the thing that is in the way.
#
# BACK stays the default, so every caller that predates the directions (the info
# card's one button, DevTools, the headless harness) keeps meaning what it meant.
const PUSH_BACK := Vector2i(1, 0)
const PUSH_FORWARD := Vector2i(-1, 0)
const PUSH_UP := Vector2i(0, -1)
const PUSH_DOWN := Vector2i(0, 1)
const PUSH_DIRECTIONS := [PUSH_BACK, PUSH_FORWARD, PUSH_UP, PUSH_DOWN]

# Whether `instance` can be shoved one cell in `dir`: a shove needs somewhere real
# to land, so the target must be on the grid and its WHOLE footprint must fit in
# the destination — still on the board, and clear of every other enemy. A target
# against the edge it is being shoved towards, or with something parked in the
# way, can't be shoved that way.
func can_push(instance: int, dir: Vector2i = PUSH_BACK) -> bool:
	var idx: int = _index_of(instance)
	if idx < 0:
		return false
	if not PUSH_DIRECTIONS.has(dir):
		return false
	var entry: Dictionary = stack[idx]
	if int(entry.get("col", offgrid_col())) > grid_cols():
		return false          # off-grid: nothing to shove it across
	return fits_at(entry.get("enemy"), int(entry.get("row", 0)) + dir.y,
		int(entry.get("col", spawn_col())) + dir.x, instance)

# Every direction `instance` could actually be shoved in right now, in
# PUSH_DIRECTIONS order. This is what the board draws its arrows from, so a
# direction the rules refuse is never offered rather than offered and refused.
func push_directions(instance: int) -> Array:
	var out: Array = []
	for dir in PUSH_DIRECTIONS:
		if can_push(instance, dir):
			out.append(dir)
	return out

# Push a following enemy one cell (Manager's verb, from Raccoin): spends a
# GameState.push charge to shove the target in `dir` — back, buying the games it
# takes to close in again and freeing the attack row it was holding; forward; or
# across into another lane, which is movement the enemy itself can never make.
# Requires room in the destination (see can_push), so a jammed board can't be
# untangled by shoving into an occupied space. Returns true (and spends the
# charge) only when a charge is available and the shove has somewhere to land.
func push(instance: int, dir: Vector2i = PUSH_BACK) -> bool:
	if GameState.push <= 0:
		return false
	if not can_push(instance, dir):
		return false
	var idx: int = _index_of(instance)
	GameState.push -= 1
	# Through _move_entry: a shove is a way of arriving in a cell, so shoving a
	# body onto a mine or into a fire costs it exactly what walking there would
	# (§17). That is what makes a Push a way to USE the ground you have laid.
	_move_entry(stack[idx], int(stack[idx].get("row", 0)) + dir.y,
		int(stack[idx].get("col", spawn_col())) + dir.x)
	# THE MOON (Locations.push_mult): the cells past the first ride free, on
	# shove's terms — as far as there is room, each one an arrival.
	if _index_of(instance) >= 0 and Locations.push_mult() > 1:
		_shove_cells(instance, dir, Locations.push_mult() - 1)
	# Shoving a body off the front line can open the gap a waiting enemy needs.
	_admit_offgrid()
	loop_changed.emit()
	return true

# SHOVE a body up to `squares` cells toward `dir` for FREE — a weapon's push
# (Hero Longsword), not the Push verb, so no charge is spent. Step by step, each
# step on can_push's terms, stopping at the first that has nowhere to land — a
# body against the edge or behind another simply goes as far as it can. Each step
# is an arrival (`_move_entry`), so shoving into fire or onto a mine costs what
# walking there would. Returns how many squares it moved.
func shove(instance: int, dir: Vector2i, squares: int = 1) -> int:
	return _shove_cells(instance, dir, squares * Locations.push_mult())

# The steps themselves, at face value — Push's own extra cells come through here
# so The Moon multiplies them once rather than twice.
func _shove_cells(instance: int, dir: Vector2i, squares: int) -> int:
	var moved: int = 0
	for _i in range(maxi(0, squares)):
		if not can_push(instance, dir):
			break
		var idx: int = _index_of(instance)
		_move_entry(stack[idx], int(stack[idx].get("row", 0)) + dir.y,
			int(stack[idx].get("col", spawn_col())) + dir.x)
		moved += 1
		if _index_of(instance) < 0:
			break        # the ground it was shoved onto took it off the board
	if moved > 0:
		_admit_offgrid()
	return moved

# Add a fresh enemy directly to the following stack (Scroll of Create Monster,
# §4.1). Unlike choose_game it does not go on `arrivals` — nothing superseded it
# onto the board, so a Scramble must not take it off again. Returns its unique
# instance handle, or 0 if enemy is null.
#
# EVERY SPAWN STARTS AT THE BACK. `_add_to_grid` walks it onto the spawn column
# like anything else, and a spawn column with a body already standing in every row
# SHOVES a lane forward to make room (see _shove_plan) — only when every lane is
# packed to the front does it wait in the off-grid queue beside the board, from
# which it walks on as room frees — the same as the bodies a node lands. An end-of-game spawn, the capstone boss
# and a conjured monster all come through here.
#
# It used to fall back to the NEAREST square the body fitted in when the back
# column was full (docs/wands-design.md §5.4), on the reasoning that a conjured
# monster sent to a holding pen was a charge spent on nothing. What that did in
# play was drop bodies into the middle of the board — or next to the player, on a
# board crowded at the back — when every other spawn in the game enters at the
# back. The queue is drawn on the board, so a queued body is still a body the
# player can see coming.
func spawn_to_stack(enemy: GoalEnemyData) -> int:
	if enemy == null:
		return 0
	var inst: int = _next_instance
	_next_instance += 1
	_add_to_grid(inst, enemy, effective_health(enemy), _spawn_statuses())
	loop_changed.emit()
	return inst

# The statuses a body ARRIVES carrying — Philosophers Stone's +1 Strength on
# everything that spawns while it is owned (§13.4). Asked at the two places a new
# enemy is actually minted rather than inside _add_to_grid, which also runs on the
# legacy restore path: a save reloaded twice must not hand the same body two
# Strength stacks for one relic.
func _spawn_statuses() -> Dictionary:
	return GameState.spawn_statuses()

# Scramble (§4, granted by the D6 item): reroll what the game in play put on the
# board. Spends one scramble charge and replaces the arrivals with a freshly-
# rolled enemy of the same type + tier (a new instance). Returns the new enemy, or
# null if no game is in play or there is no charge. Bodies that were already
# following you are untouched — scramble is an escape from what just landed, not
# a reset of the board.
#
# It rerolls BOTH BODIES (§19.4), because choose_game supersedes everything that
# arrived together. That is the whole reason `arrivals` holds both: a Scramble
# that swapped one and left the other standing would be a way to BUY bodies with
# D6 charges, one per press.
func scramble() -> GoalEnemyData:
	var entry: Dictionary = arrival()
	if entry.is_empty() or GameState.scramble <= 0:
		return null
	var old: GoalEnemyData = entry["enemy"]
	var fresh: GoalEnemyData = roll_enemy(old.game_type, old.tier_index())
	if fresh == null:
		return null
	GameState.scramble -= 1
	# NOT an arrival: this supersedes what arrived, with a new instance, so it must
	# not tick the spawn counter (§19.2).
	choose_game(fresh, &"", -1, true, false,
		RunGraph.is_rift_game(GameState.current_game_id))
	return fresh

# D10 (§8): re-roll every NON-BOSS body on the battlefield where it stands.
# Returns how many were swapped.
#
# The opposite shape of Scramble, and the two are worth reading together. Scramble
# is about the game you just took: it supersedes what arrived, spends a charge for
# a different pair, and never touches the followers. The D10 is about the crowd
# you are already carrying — it reaches everything EXCEPT what makes the crowd
# dangerous, since a boss shrugs it off the same way it shrugs off a bomb (§7.1).
#
# EACH BODY IS RE-ROLLED AGAINST ITSELF: same tier, same game type, so the board
# keeps its weight and only its faces change. This is the whole point of the
# relic — the stack is a list of GOALS, and a goal you cannot or will not do is
# the thing being escaped. It is not a way to make a High board into a Low one.
#
# What survives the swap is THE SLOT, not the body: the grid square, and the
# statuses hung on it (they ride the position the same way they ride a body walking
# on, see _add_to_grid). Health resets to the new enemy's own, because Health here
# is goal completions and the goals just changed — carrying a hit over would credit
# the player for solving a goal that is no longer on the board.
func reroll_enemies() -> int:
	var pool: Array = Data.all_goal_enemies()
	var swapped: int = 0
	for entry in stack:
		var old: GoalEnemyData = entry.get("enemy")
		if old == null or old.is_boss():
			continue
		# The old body is EXCLUDED from its own re-roll, which is the one place
		# this differs from Scramble's draw. A die that can hand back the exact
		# goal you spent a charge escaping is a die the player will stop pressing,
		# and _pick_by_type_tier already knows how to leave one out. When the
		# bucket holds nothing else, it returns null and the body simply stays —
		# "there is nothing else it could be" is the honest answer there.
		var fresh: GoalEnemyData = _pick_by_type_tier(
			pool, StringName(String(old.game_type).to_lower()), old.tier_index(), old)
		# Again by id: a re-roll that hands back the same enemy as a different
		# object would count as a swap and change nothing the player can see.
		if fresh == null or fresh.id == old.id:
			continue
		entry["enemy"] = fresh
		entry["health"] = effective_health(fresh)
		# The ceiling goes with the Health for the same reason: the goals changed,
		# so a Fruit Juice thrown at the body that used to stand in this slot is
		# not a fact about the one standing in it now.
		entry["max_health"] = maxi(1, int(entry["health"]))
		swapped += 1
	if swapped > 0:
		# A re-rolled body can be a different SHAPE (a 2x2 where a 1x1 stood), so
		# the board is re-seated rather than trusted: sync_grid_bounds' own rule —
		# anything no longer standing on legal, unoccupied ground goes back to the
		# queue and walks on again — is exactly what a footprint change needs, and
		# it is a no-op for the common case where every swap fits where it landed.
		_reseat_stack()
		loop_changed.emit()
	return swapped

# ---------------------------------------------------------------------------
# WAND VERBS ON A UNIT (docs/wands-design.md §5.5)
#
# A UNIT is anything standing on a cell of the battlefield: an enemy, a boss, or
# one of the player's own bodies (§17). The word used to mean only the last of
# those, which is why `units` below is the mine dictionary and not the stack —
# but every wand in the roster aims at a "Unit", and a player reading "Target
# Unit loses its ability" on a card is reading it about the thing they pointed
# the stick at. So the wand verbs here take an ENEMY INSTANCE, `unit_kind_at`
# says which of the two kinds a cell is holding, and the sheets, the cards and
# the docs all say Unit.
#
# A BOSS IS A UNIT LIKE ANY OTHER, and these five reach one. That is a real
# change from the rest of the board — a bomb and the D10 both refuse a boss — and
# it is bought with the one rule that keeps a boss a boss: A BOSS NEVER LOSES ITS
# LAST POINT OF HEALTH TO ANYTHING BUT ITS GOAL. `_damage_enemy` floors it at 1,
# so Magic Missile and Fire chip a boss and stall there. The single exception is
# Wand of Death, the Legendary with one charge, which is the only thing in the
# game that takes a boss off the board without its goal being done.
# ---------------------------------------------------------------------------

# Every enemy instance the given cells hold — the enemy half of "the units on
# this square". The unit half is `unit_at`, and `unit_kind_at` is how a caller
# that wants either asks which it has.
func unit_kind_at(cell: Vector2i) -> StringName:
	for entry in stack:
		if entry_cells(entry).has(cell):
			return &"enemy"
	return &"unit" if units.has(cell) else &""

# CANCELLATION — the body forgets everything it knows how to do. Its runtime
# ability list is emptied rather than filtered, so a granted Illusion goes with
# the authored Ranged: "loses its ability" is the whole of it.
#
# The list is emptied on the ENTRY, which is why this survives at all — abilities
# are read off the entry and never off the resource (see entry_abilities), so a
# cancelled Spitter is one body rather than every Spitter in the run.
func cancel_abilities(instance: int) -> bool:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty() or entry_abilities(entry).is_empty():
		return false
	entry["abilities"] = []
	loop_changed.emit()
	return true

# DEATH — off the board, now, whatever it is. Shields are drained rather than
# spent one at a time: a Legendary wand with a single charge that a Dexterity pip
# could eat would be a wand whose worth the player cannot read off its card.
#
# Through `_damage_enemy` WITHOUT the boss floor — the one call in the game that
# leaves it off while aiming at a boss — so a killed body still runs its death
# list: a Split still splits, an Aftermath still burns the square, an Undying
# boss still owes the board its next phase. "Instantly killed" is a way of dying,
# not a way of being deleted.
#
# It does NOT go through `_damage_enemy`, and that is deliberate rather than a
# shortcut: that function scales what it is handed by the target's own modifiers,
# and a Wand of Death that a damage-halving status could survive would be a
# Legendary whose one charge is a coin flip. This kills, then runs the same tail —
# where it fell, off the board, `_body_died` — so the death is the same event.
func kill_instance(instance: int) -> bool:
	var idx: int = _index_of(instance)
	if idx < 0:
		return false
	var entry: Dictionary = stack[idx]
	entry["shield"] = 0
	entry["health"] = 0
	var fell: Vector2i = _drop_cell_of(entry)
	_take_off_board(idx)
	_body_died(entry, fell)
	_admit_offgrid()
	loop_changed.emit()
	return true

# POLYMORPH — the same slot, a different body. What survives is the SQUARE and
# the statuses hung on it; Health resets to the new enemy's own, exactly as the
# D10's reroll does and for the same reason (Health here is goal completions, and
# the goal just changed).
#
# "Of the same difficulty" is the TIER and nothing else — any game type, unlike
# the D10, which re-rolls a body against itself. A wand aimed at one square is
# not the die that rerolls the crowd, and the surprise is the point of it.
#
# Returns the body it became, or null when nothing else could be rolled.
func polymorph_instance(instance: int) -> GoalEnemyData:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty():
		return null
	var old: GoalEnemyData = entry.get("enemy")
	if old == null:
		return null
	# BOSSES ARE OFF THE RESULT LIST, never off the target list. A wand may be
	# pointed at a boss (see the block above), but a Rare stick that could TURN a
	# body into one would be a piece of loot that loses runs by being used.
	var pool: Array = Data.all_goal_enemies().filter(
		func(e): return e is GoalEnemyData and not e.is_boss())
	var fresh: GoalEnemyData = _pick_by_type_tier(pool, &"", old.tier_index(), old)
	if fresh == null or fresh.id == old.id:
		return null
	entry["enemy"] = fresh
	entry["health"] = effective_health(fresh)
	entry["max_health"] = maxi(1, int(entry["health"]))
	# The new body's OWN abilities, and only those: what it could do was a fact
	# about the thing it used to be. Through the spawn path so a polymorphed body
	# arrives as complete as one that walked on.
	entry["abilities"] = []
	_apply_spawn_abilities(entry)
	# It may be a different SHAPE, so the board is re-seated rather than trusted —
	# `_reseat_stack`'s own rule (anything no longer on legal, unoccupied ground
	# goes back to the queue) is exactly what a footprint change needs.
	_reseat_stack()
	loop_changed.emit()
	return fresh

# PLENTY — one body becomes two of itself, each with half the Max Health of the
# one that was standing there. The total is unchanged, which is what makes a
# Neutral wand neutral: it buys you two easier goals for one hard one, and it
# buys the board a second body to walk at you.
#
# "IF POSSIBLE" IS THE SHEET'S OWN WORDING and it is two conditions, both real:
# a body already down to one point of Max Health has nothing to halve, and a
# board with nowhere for the twin to stand has nowhere to put it. Either way
# nothing happens and the charge reports the fizzle.
#
# Returns the twin's instance handle, or 0.
func split_unit(instance: int) -> int:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty():
		return 0
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return 0
	var half: int = int(entry.get("max_health", 1)) / 2
	if half < 1:
		return 0
	var at: Vector2i = nearest_open_cell(enemy,
		Vector2i(int(entry.get("col", spawn_col())), int(entry.get("row", 0))), instance)
	if at == OFF_FIELD:
		return 0
	var twin: int = summon(enemy, at)
	if twin == 0:
		return 0
	# BOTH halves, and the original SECOND — `summon` can set off the ground the
	# twin lands on, and a body that took the original off the board with it
	# leaves nothing here to halve.
	var twin_entry: Dictionary = entry_for(twin)
	if not twin_entry.is_empty():
		twin_entry["max_health"] = half
		twin_entry["health"] = mini(int(twin_entry.get("health", half)), half)
	var still: Dictionary = entry_for(instance)
	if not still.is_empty():
		still["max_health"] = half
		still["health"] = mini(int(still.get("health", half)), half)
	loop_changed.emit()
	return twin

# TELEPORTATION — the body is somewhere else. A random square it FITS in, which
# is the only constraint: forward is as legal as back, so this is a gamble rather
# than a way to push, and a wide body simply has fewer places it can land.
#
# Through `_move_entry`, so arriving by teleport costs the ground exactly what
# arriving on foot does (§17) — a body dropped onto a mine sets it off.
func teleport_unit(instance: int, rng: RandomNumberGenerator = null) -> bool:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty():
		return false
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return false
	var was := Vector2i(int(entry.get("col", spawn_col())), int(entry.get("row", 0)))
	var spots: Array = []
	var board_rows: int = grid_rows()
	for col in range(1, grid_cols() + 1):
		for row in range(board_rows):
			if Vector2i(col, row) != was and fits_at(enemy, row, col, instance):
				spots.append(Vector2i(col, row))
	if spots.is_empty():
		return false
	var pick: Vector2i = spots[(rng.randi() if rng != null else randi()) % spots.size()]
	_move_entry(entry, pick.y, pick.x)
	# A body that left the front line can free the space a queued one was waiting
	# for, exactly as a Push does.
	_admit_offgrid()
	loop_changed.emit()
	return true

# The nearest square `enemy` fits in, measured from `to` — Manhattan, because the
# board is a grid and a body walks it in steps. OFF_FIELD when the board has no
# room for this shape at all.
#
# TIES BREAK TOWARD THE BACK, the same way `place_drop` breaks its own: two cells
# equally close to where a conjured body wanted to stand are not equally fair, and
# the further one from the player is the one that gives them a turn to answer it.
func nearest_open_cell(enemy: GoalEnemyData, to: Vector2i, exclude: int = 0) -> Vector2i:
	var best: Vector2i = OFF_FIELD
	var best_score := Vector2i(1 << 30, 1 << 30)
	var board_rows: int = grid_rows()
	for col in range(1, grid_cols() + 1):
		for row in range(board_rows):
			if not fits_at(enemy, row, col, exclude):
				continue
			var score := Vector2i(absi(col - to.x) + absi(row - to.y), -col)
			if score.x < best_score.x or (score.x == best_score.x and score.y < best_score.y):
				best_score = score
				best = Vector2i(col, row)
	return best

# The player reached & played the Amulet game — win the run (§2). Called by the
# overworld once that game has been reported.
#
# It takes NOTHING off the board. It used to defeat the enemy standing at the
# Amulet, back when that body was the game's own and beating the game answered
# for it; there is no such body now (see `arrivals`), and whatever is standing
# there was already dealt with by the report that got us here — ticked or not,
# like every other enemy. The run is simply over.
# --- FRACTURE 10: THE COLLAPSE (docs/fracture-design.md §7) -----------------

# Whether beating the Amulet game, right now, starts the walk home rather than
# winning the run.
func collapse_due() -> bool:
	return Fracture.at_least(Fracture.MAX) and not GameState.carrying_amulet

# THE TURNAROUND. The Amulet is picked up and every game the run stood on, the
# start aside, is transmuted into a game the player has not played: the map
# keeps its shape (a transmuted node keeps its connections), so the road home is
# exactly as long as the road out, and "do not go back through games you
# played" holds without a rule for it. Free — no Transmute charge.
#
# Returns what changed, in the order walked, as [{node, from, to}] for the
# screen that shows it happening.
func begin_collapse() -> Array:
	GameState.carrying_amulet = true
	var taken: Dictionary = {}
	for id in RunGraph.map_ids():
		taken[id] = true
	for id in transmuted.values():
		taken[StringName(id)] = true
	for id in GameState.played_games:
		taken[StringName(id)] = true
	var changed: Array = []
	var seen: Dictionary = {}
	for node in GameState.walked_path():
		if node == GameState.start_game_id or seen.has(node):
			continue
		seen[node] = true
		var was: GameData = game_at(node)
		var repl: GameData = _collapse_replacement(node, taken)
		if repl == null:
			continue
		taken[repl.id] = true
		transmuted[node] = repl.id
		changed.append({"node": node, "from": was.id if was != null else node, "to": repl.id})
	GameLog.add("The Amulet is yours — and the way you came fractures behind you.",
		Fracture.COLOR)
	loop_changed.emit()
	return changed

# What one walked node becomes. The verb's own pools first — a rift slot's from
# the rift pool, anything else's off the map — and, since off-map games are the
# only ones in the run's filter not already on it, the whole catalogue last, so
# a run that has used up its off-map games still never holds one game twice.
func _collapse_replacement(node: StringName, taken: Dictionary) -> GameData:
	var pools: Array = []
	if RunGraph.is_rift_game(node):
		pools.append(_rift_refill_pool(node, taken))
	var off: Array = []
	for id in RunGraph.off_map_ids():
		var g: GameData = Data.get_game(id)
		if g != null and not taken.has(g.id) and not is_bashed(g.id):
			off.append(g)
	pools.append(off)
	var anywhere: Array = []
	for g in Data.all_games():
		if g is GameData and not taken.has(g.id) and not is_bashed(g.id):
			anywhere.append(g)
	pools.append(anywhere)
	for pool in pools:
		if not (pool as Array).is_empty():
			(pool as Array).sort_custom(func(a, b): return a.id < b.id)
			return pool[randi() % (pool as Array).size()]
	return null

func clear_amulet() -> void:
	if run_over:
		return
	arrivals.clear()
	game_in_play = false
	loop_changed.emit()
	_finish_run(true)

# --- Board verbs on the game pool (Bash / Transmute, §4) ------------------

# Effective 2.0 game type key (§6.1). All four types — Action, Deckbuilder,
# Traditional, Strategy — are now authored directly on GameData.type, so this
# just maps the enum onto the lowercase key the overworld + enemy-roll use.
# (Deckbuilder and Traditional were previously carried as tags on Strategy
# games; the spreadsheet type-promotion pass moved them onto the enum and this
# adapter's tag-promotion bridge was retired.)
func game_type_key(game: GameData) -> StringName:
	if game == null:
		return &""
	match game.type:
		GameData.GameType.ACTION:
			return &"action"
		GameData.GameType.DECKBUILDER:
			return &"deckbuilder"
		GameData.GameType.TRADITIONAL:
			return &"traditional"
		_:
			return &"strategy"

func _transmuted_ids() -> Dictionary:
	var out: Dictionary = {}
	for node in transmuted.keys():
		out[String(node)] = String(transmuted[node])
	return out

# Health moved. DEFERRED, because a choice's effects are applied as a batch and
# the dip in the middle of one is not where it leaves you: an effect cell that
# spends Health and gives it back would otherwise be read as fatal on the frame
# between the two. By the time this runs the batch has settled and `hp` is the
# number the player is actually standing on.
func _on_hp_changed(_hp: int, _max_hp: int) -> void:
	_check_death.call_deferred()

# Ends the run if Health has actually run out. Guarded on there BEING a run: the
# menus, a run being torn down and a character being applied all move Health
# around, and none of them is a death.
func _check_death() -> void:
	if run_over or not GameState.out_of_health() or GameState.character_id == &"":
		return
	_finish_run(false)

# The single exit from a run. Everything that ends one comes through here, so
# the run can never finish without being written to history.
func _finish_run(did_win: bool) -> void:
	run_over = true
	won = did_win
	GameStats.record_run(did_win)
	if did_win:
		run_won.emit()
	else:
		run_lost.emit()

# --- "how much of this is left" denominators -------------------------------
#
# Both stats read x/y, and y is every pairing that COULD be recorded — which is
# all of them, because the pairing is not decided by the roll.
#
# It looks like it should be: an enemy is ROLLED for a game of its own type
# (_pick_by_type_tier), so an Action goal-enemy never spawns AT a Deckbuilder
# game, and these two counts used to be filtered by game_type on exactly that
# reasoning. But spawning is not the only way an enemy is beaten at a game.
# An enemy that survives FOLLOWS the player (§2), and it keeps following across
# games of every type — so clearing its old goal while playing anything at all
# records that enemy against THAT game (see Overworld2.report -> _record_defeat).
# An Action enemy beaten while the player was playing a Deckbuilder is an
# ordinary event, not an anomaly, and it was being counted against a denominator
# that excluded it — which is why both call sites had to guard with
# maxi(possible, actual) to stop the display reading 5 / 3.
#
# So the honest denominator is the whole catalog on both sides: any enemy can be
# beaten at any game, given a board that carries it there.

# Ids of every goal-enemy and boss that can be beaten at `game` — the whole
# roster, since a follower can be carried to any game and cleared there.
func possible_enemies_at(game: GameData) -> Array:
	if game == null:
		return []
	var out: Array = []
	for e in Data.all_goal_enemies() + Data.all_bosses():
		if e is GoalEnemyData:
			out.append(e.id)
	return out

# How many games `enemy` could be beaten at — the whole catalog, for the same
# reason: it spawns at its own type, but it can be carried anywhere.
func possible_games_for(enemy: GoalEnemyData) -> int:
	if enemy == null:
		return 0
	return Data.game_count()

func is_bashed(game_id: StringName) -> bool:
	return bashed.has(game_id)

# The game actually played at a map node: the transmuted replacement if one has
# been pasted there, otherwise the node's own game. Everything that asks "what
# game is here?" should go through this.
func game_at(node_id: StringName) -> GameData:
	var replacement: StringName = transmuted.get(node_id, &"")
	if replacement != &"":
		var repl: GameData = Data.get_game(replacement)
		if repl != null:
			return repl
	return Data.get_game(node_id)

func is_transmuted(node_id: StringName) -> bool:
	return transmuted.has(node_id)

# The game that USED to be at a transmuted node — what the replacement was
# pasted over. Null when nothing was.
func original_at(node_id: StringName) -> GameData:
	return Data.get_game(node_id) if is_transmuted(node_id) else null

# Bash (§4): destroy a game outright — removed from the pool for the rest of the
# run, never offered again. Spends a bash charge. Returns true on success. This
# records the exclusion so every future draw skips the game; the SLOT it vacated
# is a separate question the overworld answers (Overworld2.bash_choice refills it
# from the games connected to where the player stands, and leaves it empty when
# that node has nothing left to give).
# THE GAMES A RIFT CAN BE REFILLED WITH (docs/rifts-design.md §7): the rift pool
# (connectionless games of any genre, not laid this run), less the game standing in
# this rift now, anything on the offering, and anything bashed. Sorted, so a
# seeded run refills the same way twice.
func _rift_refill_pool(slot: StringName, on_map: Dictionary = {}) -> Array:
	var inside: StringName = StringName(transmuted.get(slot, slot))
	var pool: Array = []
	for rift_id in RunGraph.rift_pool():
		var rg: GameData = Data.get_game(rift_id)
		if rg == null or rg.id == slot or rg.id == inside or on_map.has(rg.id) or is_bashed(rg.id):
			continue
		pool.append(rg)
	pool.sort_custom(func(a, b): return a.id < b.id)
	return pool

# BASH ON A RIFT (docs/rifts-design.md §7): the rift stays and the game inside it
# is replaced by another rift game, so the route keeps the width its card
# promised. Spends a Bash charge. The game knocked out leaves the pool for the
# rest of the run, as any bashed game does — unless it is the rift's own game,
# which is the node itself and is retired by being painted over instead.
#
# Returns the new game, or null with nothing spent when there is no charge or the
# pool is empty; the caller then bashes the rift shut like any other game.
func bash_rift(slot: StringName) -> GameData:
	if GameState.bash <= 0 or not RunGraph.is_rift_game(slot):
		return null
	var pool: Array = _rift_refill_pool(slot)
	if pool.is_empty():
		return null
	var inside: StringName = StringName(transmuted.get(slot, slot))
	GameState.bash -= 1
	if inside != slot and not bashed.has(inside):
		bashed.append(inside)
	var replacement: GameData = pool[randi() % pool.size()]
	transmuted[slot] = replacement.id
	loop_changed.emit()
	return replacement

func bash_game(game_id: StringName) -> bool:
	if GameState.bash <= 0 or is_bashed(game_id):
		return false
	if Data.get_game(game_id) == null:
		return false
	GameState.bash -= 1
	bashed.append(game_id)
	loop_changed.emit()
	return true

# Transmute (§4): turn a game into a random game, of ANY type, that is genuinely
# OFF THE MAP — outside the run graph's main group, so no route could reach it —
# and that is neither currently on the map (`connected`) nor bashed. Spends a
# transmute charge. Returns the replacement GameData, or null if there's no charge, the
# source is unknown, or no off-map candidate is available. The overworld passes
# the ids currently on the map and swaps the node to the returned game.
#
# This is the ONLY way an off-map game is ever played. The influence graph is not
# one piece — on the owned catalog 76 games sit in sequel pairs and lone stars
# outside the 395-game mainland — and rather than being dead weight they are
# exactly what this verb spends its charge on. It empties as the run bashes and
# visits, and returns null rather than a charge wasted on nothing when it runs dry.
#
# THE TYPE IS NOT KEPT (the owner's call, October 2026). It used to be: a game
# transmuted into another of its own type, with a setting that let Traditional
# out of its type. But the off-map pool is small and lopsided by type (owned:
# Action 41, Strategy 23, Traditional 7, Deckbuilder 5), so a Deckbuilder
# transmute repeated itself almost at once, and Fracture 10's Collapse
# (docs/fracture-design.md §7) transmutes every game a run played in one go. The
# roll is flat across every off-map game, so the deeper types come up more often.
func transmute_game(game_id: StringName, connected: Array = []) -> GameData:
	if GameState.transmute <= 0:
		return null
	var src: GameData = Data.get_game(game_id)
	if src == null:
		return null
	var on_map := {}
	for c in connected:
		on_map[StringName(c)] = true
	# The pool is the OFF-MAP catalog: games inside the run's filter that fall
	# outside the main group, so no route could ever have reached them (see
	# RunGraph._prune_to_main_component). That is what "not connected to the map"
	# means in §Transmute — the verb is the only way these games are ever played,
	# and drawing from the mainland instead would hand back a game the run could
	# simply have walked to.
	var pool: Array = []
	# A RIFT GAME transmutes into another rift game: a random connectionless game
	# of ANY genre, the pool rifts are filled from (docs/rifts-design.md §7). The
	# slot keeps its two rift links; only the game inside the rift changes.
	if RunGraph.is_rift_game(game_id):
		pool = _rift_refill_pool(game_id, on_map)
	else:
		for off_id in RunGraph.off_map_ids():
			var g: GameData = Data.get_game(off_id)
			if g == null:
				continue
			if g.id == game_id or on_map.has(g.id) or is_bashed(g.id):
				continue
			pool.append(g)
	# Deterministic order regardless of how the set enumerated, so a seeded run
	# transmutes the same way twice.
	pool.sort_custom(func(a, b): return a.id < b.id)
	if pool.is_empty():
		return null
	GameState.transmute -= 1
	var replacement: GameData = pool[randi() % pool.size()]
	# Pasted onto the SPOT, not onto this offering: the node plays the new game
	# for the rest of the run, and the map shows it there.
	transmuted[game_id] = replacement.id
	loop_changed.emit()
	return replacement

# --- HUD / query helpers --------------------------------------------------

# How many times `entry` strikes across `turns` turns of the board. Its distance
# from the front is turns it spends WALKING, its stun is turns it spends frozen,
# and whatever is left over is swings (§7.4). `turns` defaults to ATTEMPT_TURNS —
# what ONE LOST RUN buys the enemies — because that is the threat the board is
# read against now: reporting a game moves nobody out in the wilds, and the
# number a player is deciding about is what happens if they go and fail again.
#
# Assumes every step it wants is free. A jam in front of it can only make the
# real number smaller, never larger, so this is the worst case — which is the
# number worth putting in front of the player.
func attacks_in_turns(entry: Dictionary, turns: int = ATTEMPT_TURNS) -> int:
	if entry.get("enemy") == null:
		return 0
	if int(entry.get("col", offgrid_col())) > grid_cols():
		return 0       # off-grid: it isn't even on the board to walk in from
	return maxi(0, turns - _turns_owed(entry))

# The turns this enemy must spend before it can swing at all: one per column
# between its leading edge and the front line, plus one per stack of stun.
func _turns_owed(entry: Dictionary) -> int:
	# RANGED shortens the walk rather than replacing it (§7.6): a body that can
	# shoot two columns away owes two fewer steps before its first swing, and one
	# that shoots down the whole lane owes none at all. Read here so the board's
	# threat colours, the ⚔ badge and the resolver cannot disagree about when a
	# ranged body becomes dangerous.
	return maxi(0, _front_col(entry) - 1 - strike_range(entry)) + stun_stacks(entry)

# How many LOST RUNS away this enemy's first strike is: 0 means it swings the very
# next time you tick one, 1 means the tick after that. Off-grid bodies report -1 —
# they aren't on the board to start walking yet.
#
# This is the number the board's threat colours are read off, and it is why they
# can't just be read off the column: a body three columns back is three failures
# from your face, and how many failures you have in you is the actual question.
func lost_runs_until_strike(entry: Dictionary) -> int:
	if entry.get("enemy") == null:
		return -1
	if int(entry.get("col", offgrid_col())) > grid_cols():
		return -1
	@warning_ignore("integer_division")
	var runs: int = _turns_owed(entry) / maxi(1, ATTEMPT_TURNS)
	return runs

# lost_runs_until_strike in words — the COUNTDOWN a body's hover and card carry
# (§7.4). Not on the board itself: there the column is the countdown, and a
# number over every body would cover the art that identifies it. One phrasing so
# the hover and the card cannot disagree.
func strike_countdown_text(entry: Dictionary) -> String:
	var runs: int = lost_runs_until_strike(entry)
	if runs < 0:
		return "off field — walks on when there is room"
	if runs == 0:
		return "strikes on your next lost run"
	return "strikes after %s" % [Plural.count(runs, "more lost run")]

# Total damage the stack would deal for ONE LOST RUN — the "how bad is this going
# to be" number for the board's strip and the HUD (§9). The front line and
# whatever a single turn walks into range, which at ATTEMPT_TURNS = 1 is the front
# line alone.
func damage_per_lost_run() -> int:
	var total: int = 0
	for entry in stack:
		total += attacks_in_turns(entry) * enemy_damage(entry)
	return total

# Number of enemies waiting off the grid's edge (overflow queue) — never attacks,
# slides in as cells free. Exposed for the battlefield UI / HUD.
func offgrid_count() -> int:
	return _count_in_col(offgrid_col())

# Number of enemies touching the front column — the ones that strike next game.
func front_count() -> int:
	var n: int = 0
	for entry in stack:
		if can_strike(entry):
			n += 1
	return n

func stack_size() -> int:
	return stack.size()

# Whether a game is in play with something still standing from it. Not a question
# about ownership — see `arrivals` — just "did this game put anything on the board
# and is it still there".
#
# ASK `game_in_play` INSTEAD if the question is whether a game is in play at all.
# This one goes false the moment the last arrival leaves the board by any route
# (a wand, a bomb, a goal ticked), which is a different and much earlier moment
# than the report, and reading it as the game being over is the bug that killed
# the "Lost a run" button.
func has_arrivals() -> bool:
	return not arrivals.is_empty()

# The stack entry of the body the game in play ADVERTISED — the enemy named on
# the card you took — or {} when there is none. Nothing about that body is
# special; this is here so the screens can name what they promised without
# digging through the stack, and so a test can reach the thing it just spawned.
func arrival() -> Dictionary:
	if arrivals.is_empty():
		return {}
	var idx: int = _index_of(arrivals[0])
	return stack[idx] if idx >= 0 else {}

# THERE IS NO ESCORT ANY MORE (§19.4). A game lands TWO BODIES, and the
# second one is not a companion to the first: both walk on at the back column,
# both carry their own goal, both are old goals from the moment they land, and
# beating the game answers for neither of them on its own. The escort was a rule
# about one body being attached to another; it is a NUMBER on the game now.
#
# What survives is the handle, because callers still need to name the second
# arrival to act on it — bomb it, despawn it, ask what it is. `arrivals` is
# ordered, so this is "the second thing that walked on with this game" and
# nothing more than that.
func second_body_instance() -> int:
	return arrivals[1] if arrivals.size() > 1 else 0

# The second body this game landed, or null when it landed only one — a Champion
# node (§19.1), or a game whose second body has already been bombed off.
func second_body() -> GoalEnemyData:
	var idx: int = _index_of(second_body_instance())
	return stack[idx]["enemy"] if idx >= 0 else null

# --- internals ------------------------------------------------------------

#
# `goal_kill` is whether the PLAYER'S answer to a goal did it — a row ticked on
# the checklist, or claimed at the report. Only those count toward
# `defeated_this_game`, the tally that waives the end-of-game +1 (§19.5): it is
# the reward for beating a goal. A goal-hit fired off an effect (fulfill with
# `record` false — the dev panel today) still drops, and does not count.
func _defeat(enemy: GoalEnemyData, drop: bool, res: Dictionary,
		fell: Vector2i = OFF_FIELD, goal_kill: bool = true, rift: bool = false) -> void:
	# A rift body pays RIFT_MULT times over: its loot and its chest points (§6).
	var mult: int = RIFT_MULT if rift else 1
	defeated_count += 1
	# The per-game half of the same tally — what waives the end-of-game +1.
	if goal_kill:
		defeated_this_game += 1
	if res.has("defeats"):
		res["defeats"].append(enemy)
	if drop:
		# Every defeated enemy drops a piece of LOOT (§8.2). On the grid battlefield
		# the drop is presented INLINE — the enemy vanishes and its scroll, pill or
		# potion appears on the square it fell in, as itself — which the overworld
		# drives off enemy_defeated. We only tally the drop so this headless core
		# stays scene-free and unit-testable.
		if res.has("drops"):
			res["drops"] = int(res.get("drops", 0)) + mult
		# …and the RELIC half is banked, not dropped: chest points, spent in one go
		# on the screen the game ends on. A body is worth its own difficulty; a boss
		# banks a chest of its own instead, on its own terms (see `boss_chests`).
		#
		# Banked HERE, under `drop`, for the same reason the gold is: a bombed body
		# never reaches this function at all, so buying your way out of a goal must
		# not buy a bigger chest either.
		if enemy != null and enemy.is_boss():
			boss_chests.append((1 + GameState.boss_chest_bonus()) * mult)
		else:
			var worth: int = chest_points_for(enemy) * mult
			chest_points += worth
			# Kept in step with the sum above, never derived from it later — see
			# chest_point_sources for why the report's own defeat list will not do.
			chest_point_sources.append({"enemy": enemy, "points": worth})
		# GOLD (§14) rides the DROP, which is why it is paid inside this branch
		# rather than beside it.
		#
		# Everything that reaches here pays on the same terms: a body cleared on the
		# game it walked on, and one whose goal you fulfilled games later (§2).
		# Late is not worth less — the goal was the price either way,
		# and taxing the player for solving it slowly would argue against the stack
		# mechanic the whole run is built on.
		#
		# What does NOT pay is a BOMBED enemy, and note how it doesn't: `bomb`
		# takes the body off the stack itself and never comes through here at all,
		# so this needs no exception for it. A bomb is an escape from a goal you
		# couldn't or wouldn't do — it buys the removal and nothing else, and
		# letting it mint currency would make bombing the cheapest way to farm the
		# shops. Sitting the payout under `drop` rather than at the top of the
		# function is what keeps that true for any future no-drop defeat too.
		# Golden Idol adds to whatever the body was worth, boss or not — "all
		# enemies drop +1 Gold" is a rate on the whole table, not a fifth tier.
		var coins: int = GOLD_PER_BOSS if enemy != null and enemy.is_boss() else GOLD_PER_ENEMY
		coins += GameState.enemy_gold_bonus()
		GameState.change_gold(coins)
		res["gold"] = int(res.get("gold", 0)) + coins
		# …and the SHOP BAR (§19.10), on the same terms and for the same reason: a
		# bombed body never reaches here, so a bomb cannot fill it either. A boss
		# is one kill like any other.
		ShopSystem.add_kill()
	# GASOLINE lays its ground on the square the body fell in (§17), and it is laid
	# OUTSIDE the `drop` branch above: what this reads is a defeat, not a payout, so
	# a body cleared by a goal met games later burns exactly as one cleared at the
	# report does. The bomb is still the exception, and needs no exception written
	# here — a bombed body never reaches this function at all (see `bomb`), so
	# buying your way out of a goal lays Hot Bombs' ground or none, never this.
	#
	# `fell` is where the loot goes (§8.2), so the tile lands under the drop rather
	# than instead of it. OFF_FIELD means the body was never standing anywhere —
	# an off-grid arrival (§7.3) — and there is no square to set alight.
	var death_ground: StringName = GameState.death_tile()
	if death_ground != &"" and fell != OFF_FIELD:
		# Before the announcements, so anything that reacts to the defeat reads a
		# board that has already settled. apply_tile does the rest of the work: it
		# bites a NEIGHBOUR standing in the cell it lit (a 2x2 overlapping the
		# square), and annihilates with a mine already there, exactly as any other
		# way of laying that tile would.
		apply_tile(fell, death_ground)
	# Two announcements, and they are not the same one twice. `enemy_defeated` is
	# the BOARD's: the overworld hangs the drop question off it. `enemy_killed` is
	# the ITEM layer's hook (Charm of the Vampire counting bodies), fired through
	# the same run-scope runner every other scene-less item trigger uses. Both
	# sit here, under the same rule about what counts as a defeat: a bombed body
	# never reaches this function (see `bomb`), so it feeds neither.
	# `boss` is what an `if_boss` gate reads (Rocket, docs/loot-passives.md §3).
	TriggerBus.enemy_killed.emit({"enemy": enemy,
		"boss": enemy != null and enemy.is_boss()})
	# The drop queue reads how many pieces this defeat pays off `defeat_loot`; none
	# at all when the defeat paid no drop.
	defeat_loot = mult if drop else 0
	enemy_defeated.emit(enemy, fell)
	defeat_loot = 1

# Applies `damage` to the player. ONE SHIELD STOPS ONE INSTANCE OF DAMAGE (§3) —
# the whole of it, whatever its size — and with no shield left it comes off
# Health. Ends the run on hp <= 0.
#
# A SHIELD IS A BLOCK, NOT A POINT. A 3-damage swing breaks one shield and lands
# for nothing; so does a 1-damage one. That is a deliberately blunt rule and it is
# what makes the pool readable: three shields is three hits you don't take, and
# the arithmetic of "which hits do these five points cover" never has to be done.
# It also means a big hit is the one you WANT a shield to meet — the same shield
# spent on a chip hit is the worse trade, which is a decision the board can be
# played around (a Push, a Stun) rather than a sum.
#
# The player's own statuses are folded in here, and this is where the promise that
# a DEBUFF is felt by whoever carries it gets paid: Marked doubles what lands and
# takes it straight past the shields the player was counting on to stop it, which
# is the same rule the enemy side of `_damage_enemy` runs. `_take_hit` is the only
# way damage reaches the player, so there is nowhere for that rule to be missed.
# A `lose_hp` bill (an event's price, §8) is not damage and never was: it does not
# come through here and shields do not stop it.
#
# Returns {damage, blocked} — what the hit ACTUALLY landed for after the statuses
# had their say, and how much of that the shields ate (all of it, or none of it).
# Both, rather than just the blocked count, because the attack log and the board's
# resolve animation quote this number: a hit that reads "⚔2" while Health drops by
# four is a UI that is lying about the rule it just applied.
#
# `source` names what threw it, for the health_lost hook alone (see
# GameState.HEALTH_SOURCE_STATUS): a swing is the default because every caller but
# one is an enemy taking its turn.
func _take_hit(damage: int, res: Dictionary,
		source: String = GameState.HEALTH_SOURCE_ENEMY_ATTACK) -> Dictionary:
	if damage <= 0:
		return {"damage": 0, "blocked": 0}
	var totals: Dictionary = GameState.combat_totals()
	damage = StatusData.apply_damage_mods(
		damage, int(totals["damage_taken"]), float(totals["damage_taken_mult"]))
	if damage <= 0:
		return {"damage": 0, "blocked": 0}
	# THE TEMPORARY POOL BLOCKS FIRST (§4.3): those expire with this game whether or
	# not anything hits them, so breaking a Shield that STAYS while one of them is
	# still standing would be spending the pool that survives to save the one that
	# doesn't. Pierce takes both past.
	#
	# ONE shield, whichever pool it comes out of, and the instance is gone.
	var absorbed: int = 0
	# Which pool the shield came out of, so a replay can wind the right row back.
	var pool: String = ""
	if not bool(totals["pierce_shields"]):
		if GameState.shields > 0:
			GameState.shields -= 1
			absorbed = damage
			pool = "temp"
		elif GameState.bonus_shields > 0:
			GameState.bonus_shields -= 1
			absorbed = damage
			pool = "bonus"
	var overflow: int = damage - absorbed
	if overflow > 0:
		# Tagged as what threw it: this is the ONLY path damage reaches Health by on
		# the battlefield, which is what lets the destructible trinkets (§8.1) break
		# on an attack and survive both the Health a failed try charges and a
		# status's own bill.
		GameState.change_hp(-overflow, source)
		# …and the same tag opens the escape hatch (§3.2). A SWING that got through
		# is the gate; a status's bill and an event's price are not, because those
		# are not the game in front of you refusing to go down.
		if source == GameState.HEALTH_SOURCE_ENEMY_ATTACK:
			hurt_this_game = true
	res["blocked"] = int(res.get("blocked", 0)) + absorbed
	res["damage_taken"] = int(res.get("damage_taken", 0)) + overflow
	# Alive at 0 Health while a Shield stands (GameState.out_of_health) — and a hit
	# that breaks the LAST one with no Health behind it is the one that kills.
	if GameState.out_of_health() and not run_over:
		_finish_run(false)
	return {"damage": damage, "blocked": absorbed, "pool": pool}

# LOSE Health outright — no shield stops it, no status scales it — and end the run
# if it ran out. For a bill that is not a hit at all: Hunger's starving loss
# (docs/players-design.md §4). Synchronous, unlike the deferred _check_death,
# because the report that bills it asks `run_over` on the next line.
func lose_health(amount: int, source: String = "") -> void:
	if amount <= 0:
		return
	GameState.change_hp(-amount, source)
	if GameState.out_of_health() and not run_over and GameState.character_id != &"":
		_finish_run(false)

# Damage the player from something that is NOT an enemy's swing — a status's
# penalty (Burn's 3, §13), a `take_damage` effect from anywhere. Goes through the
# same resolver a swing does, deliberately: a shield stops it exactly as it stops
# a swing and the player's own statuses scale it, because "take 3 Damage" has to
# mean on the battlefield what it means everywhere else.
# `res` is the resolve's own summary when there is one to bill it to.
# `source` is a status's bill by default; a hit the player dealt themselves (a
# potion, a curse's or a relic's `take_damage`) passes HEALTH_SOURCE_SELF.
func damage_player(amount: int, res: Dictionary = {},
		source: String = GameState.HEALTH_SOURCE_STATUS) -> Dictionary:
	return _take_hit(amount, res, source)

# Take a body off the board with NO defeat and NO drop — it simply stops
# following. Distinct from fulfill() (which defeats and drops) and from bomb()
# (which destroys and spends a charge): this is the "it was never here" removal
# the dev panel needs, and the shape any future banish effect would want.
# Returns true when something was removed.
#
# One branch, not two: everything is on the board on the same terms (§7.2), so
# despawning what just arrived is the same removal as any other — and
# _take_off_board is what drops its handle off `arrivals` along with the body.
func despawn(instance: int) -> bool:
	var idx: int = _index_of(instance)
	if idx < 0:
		return false
	_take_off_board(idx)
	_admit_offgrid()
	loop_changed.emit()
	return true

# Every body on the board that is NOT a boss, by instance — what the Old Beggar
# can purify away (his `remove_enemy`, which `despawn`s it) and what his event's
# `enemies` Requirement counts. A boss is never on offer: it is the run's wall,
# not a follower to be talked out of following.
func non_boss_instances() -> Array:
	var out: Array = []
	for entry in stack:
		var enemy = entry.get("enemy")
		if enemy is GoalEnemyData and not (enemy as GoalEnemyData).is_boss():
			out.append(int(entry["instance"]))
	return out

# Take the body at `idx` off the board. THE ONE WAY a body leaves `stack`, because
# `arrivals` holds handles into it (§7.2) and a removal that doesn't drop them
# leaves a Scramble chasing a body that is not on the field.
func _take_off_board(idx: int) -> void:
	if idx < 0 or idx >= stack.size():
		return
	var inst: int = int(stack[idx].get("instance", 0))
	# A floor boss leaving the board is its floor's boss fight won (DealRooms).
	DealRooms.note_off_board(inst)
	# Kept for the rest of the game so its optional bonus can still be claimed off
	# it (§2.1, see claim_enemy_bonus). A copy, because the entry is about to stop
	# existing and the claim reads its statuses.
	_ghosts[inst] = (stack[idx] as Dictionary).duplicate(true)
	stack.remove_at(idx)
	# A body bombed off the board before its game is reported must not leave a
	# handle behind for the next Scramble to chase.
	arrivals.erase(inst)

func _index_of(instance: int) -> int:
	for i in range(stack.size()):
		if int(stack[i]["instance"]) == instance:
			return i
	return -1

# ---------------------------------------------------------------------------
# Statuses 2.0 (docs/games-first-redesign.md §13)
#
# A status never touches a number on this node. It rewrites GOALS, which is the
# only currency the games-first loop has. Each status names a MODE per side, and
# the mode is the whole of what that side does (StatusData):
#
#   enemy  `clause`  -> that enemy's goal gains "and <clause>"  (required)
#   player `clause`  -> EVERY enemy's goal gains it (required), and one stack falls
#                       off each game you complete one
#   enemy  `bonus`   -> that enemy grows an OPTIONAL row, claimable for its reward
#                       alongside (or instead of) its goal
#   enemy  `instead` -> that enemy's goal gains "or instead <clause>": a SECOND WAY
#                       to clear the body, whose condition is not the goal's, so
#                       clearing it that way banks no record of the beat. Never on
#                       a boss (alternatives_for).
#   player `goal` / `bonus` / `demand` -> not here at all: standing objectives of
#                       the player's own, served by GameState.status_objectives().
#                       The one part that lands on this node is the PRICE of a
#                       missed `demand`, billed at the end of the game by
#                       _resolve_status_demands.
#
# So `goal_text_for` is the one function the UI and the OBS HUD should ask for a
# goal line — never `enemy.goal` directly, which is only ever the unmodified stem.
# ---------------------------------------------------------------------------

# Apply `stacks` of `status_id` to enemies. `target` is one of:
#   "current" — the enemy on the game being played right now (the default)
#   "all"     — every body on the board AND the current enemy
#   "random"  — one body picked at random from that same set
#   "front"   — everything touching the front column: the bodies that strike next
# Returns how many enemies it landed on. An unknown status id lands on none.
func apply_enemy_status(status_id: StringName, stacks: int = 1,
		target: String = "current", games: int = 0) -> int:
	if stacks == 0 or Data.get_status(status_id) == null:
		if stacks != 0:
			push_warning("GameLoop2.apply_enemy_status: no status '%s'" % status_id)
		return 0
	var targets: Array = _status_targets(target)
	for entry in targets:
		_add_status_to(entry, status_id, stacks, games)
	if not targets.is_empty():
		loop_changed.emit()
	return targets.size()

# The bodies a `target` word names. "current" means the body the game in play
# ADVERTISED — the one the card you took named — which stands on the board with
# the rest (§7.2), so `stack` already holds it and "all" must not append it a
# second time or a status would land on it twice.
func _status_targets(target: String) -> Array:
	var everyone: Array = stack.duplicate()
	match target.to_lower():
		"all":
			return everyone
		"random":
			return [] if everyone.is_empty() else [everyone[randi() % everyone.size()]]
		"front":
			# The bodies already in your face — whatever touches the front column,
			# which is the same test the strike uses (`in_front`), so "the ones
			# about to hit me" and "the ones this lands on" are one list. A long
			# body counts as soon as any part of it reaches; an off-grid one never
			# does. Scroll of Fire's half of the board.
			var near: Array = []
			for entry in everyone:
				if in_front(entry):
					near.append(entry)
			return near
		"front2":
			# The TWO columns nearest you (Noxious Fumes, the owner, 22 Nov 2026):
			# any body with part of itself in column 1 or 2.
			var close: Array = []
			for entry in everyone:
				if _front_col(entry) <= 2 and int(entry.get("col", offgrid_col())) <= grid_cols():
					close.append(entry)
			return close
		_:
			var landed: Dictionary = arrival()
			return [] if landed.is_empty() else [landed]

# `games` > 0 lands the stacks in the body's TIMED LAYER instead of on it for good
# (docs/potions-design.md §5.4) — a thrown potion's buff, which is gone after the
# next game is resolved. Default 0 is permanent, so a scroll, an item or a location
# means what it always meant.
func _add_status_to(entry: Dictionary, status_id: StringName, stacks: int,
		games: int = 0) -> void:
	# FIREPROOF (§7.6) — "cannot be Burned". Refused here rather than at the call
	# sites so every route a Burn can arrive by is covered at once: a fire tile
	# under it, a Scroll of Fire, an Infliction from another enemy. Only a GAIN is
	# refused; taking stacks off a body is always allowed, so a resistance granted
	# mid-game cannot strand what is already on it.
	if stacks > 0 and resists_status(entry, status_id):
		return
	# BURN AND FREEZE CANCEL (the owner, 29 Nov 2026; the sheet's `Cancels`). A
	# status landing on a body that carries one it cancels takes that one off and
	# does not land itself: both are gone. Here, for the reason Fireproof is —
	# every route a Burn arrives by (a fire tile, a scroll, an enemy's Infliction)
	# comes through this one door.
	if stacks > 0:
		var incoming: StatusData = Data.get_status(status_id)
		if incoming != null:
			for other in incoming.cancels:
				var oid := StringName(other)
				if entry_status_stacks(entry, oid) > 0:
					_clear_status(entry, oid)
					var gone: StatusData = Data.get_status(oid)
					GameLog.add("%s and %s cancel out on %s." % [incoming.display_name,
						gone.display_name if gone != null else String(oid), _entry_name(entry)],
						UITheme.TEXT_DIM)
					return
	var before: int = entry_status_stacks(entry, status_id)
	var timed: Dictionary = {}
	if games > 0 and stacks > 0:
		# A row of its own, like the player's: two thrown potions are two clocks.
		var rows: Array = entry.get("timed_statuses", [])
		timed = {"id": status_id, "stacks": stacks, "games": games, "shield": 0}
		rows.append(timed)
		entry["timed_statuses"] = rows
	else:
		var held: Dictionary = entry.get("statuses", {})
		var total: int = int(held.get(status_id, 0)) + stacks
		# The authored ceiling (Burn's "Max: 3"), the body's half of the rule
		# GameState.apply_status enforces for the player. On the way UP only, so a
		# body carrying more than the cap still ticks down one stack at a time.
		var status: StatusData = Data.get_status(status_id)
		if stacks > 0 and status != null:
			total = maxi(int(held.get(status_id, 0)), status.cap_stacks(total))
		if total <= 0:
			held.erase(status_id)
			# Worn off: a fresh application has to be ticked again.
			(entry.get("triggered", {}) as Dictionary).erase(String(status_id))
		else:
			held[status_id] = total
		entry["statuses"] = held
	var gained: int = _grant_shield_for(entry, status_id, before,
		entry_status_stacks(entry, status_id))
	# What a TIMED application handed out is remembered on its own row, because the
	# clock has to be able to take back what has not been spent (§5.5).
	if gained > 0 and not timed.is_empty():
		timed["shield"] = gained

# Every stack of `status_id` off `entry`, owned and borrowed alike — what a cancel
# does (Burn and Freeze). A row the player had ticked for it is untied too, so a
# Freeze cancelled mid-game cannot still freeze the body it left.
func _clear_status(entry: Dictionary, status_id: StringName) -> void:
	var held: Dictionary = entry.get("statuses", {})
	held.erase(status_id)
	held.erase(String(status_id))
	entry["statuses"] = held
	var kept: Array = []
	for row in entry.get("timed_statuses", []):
		if StringName(row.get("id", &"")) != status_id:
			kept.append(row)
	entry["timed_statuses"] = kept
	(entry.get("triggered", {}) as Dictionary).erase(String(status_id))
	armed_every_game.erase(_bonus_key(int(entry.get("instance", 0)), status_id))

# A shield-granting status (Dexterity) HANDS OUT its shield when it lands, rather
# than being read as one. The difference is the whole of how the shield behaves:
# it is a pool the body spends absorbing hits and does not get back, so a second
# application tops it up by the difference and losing stacks never claws back a
# point the body already spent. Nothing is granted when a status is removed.
# Returns what was handed out, so a timed application can record its own debt.
func _grant_shield_for(entry: Dictionary, status_id: StringName,
		before: int, after: int) -> int:
	if after <= before:
		return 0
	var status: StatusData = Data.get_status(status_id)
	if status == null or not status.combat_applies(StatusData.ENEMY):
		return 0
	var gained: int = status.combat_bonus(&"shield", after) \
		- status.combat_bonus(&"shield", before)
	if gained > 0:
		entry["shield"] = int(entry.get("shield", 0)) + gained
	return maxi(0, gained)

# Apply `stacks` of a status to ONE body, named by instance — the aimed version of
# apply_enemy_status, for when the caller already knows which enemy it means (the
# dev panel, and any future effect that targets a picked body). Returns the new
# stack count, or 0 when nothing holds that instance.
func apply_status_to(instance: int, status_id: StringName, stacks: int = 1,
		games: int = 0) -> int:
	if stacks == 0 or Data.get_status(status_id) == null:
		return 0
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty():
		return 0
	_add_status_to(entry, status_id, stacks, games)
	loop_changed.emit()
	return entry_status_stacks(entry, status_id)

# Tick a status off one enemy, by instance. Returns what is left on it.
func remove_enemy_status(instance: int, status_id: StringName, stacks: int = 1) -> int:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty():
		return 0
	_add_status_to(entry, status_id, -absi(stacks))
	loop_changed.emit()
	return entry_status_stacks(entry, status_id)

# The board entry holding `instance`, or {} when nothing does. The current game's
# enemy needs no special case: it is on the board like every other body (§7.2).
func entry_for(instance: int) -> Dictionary:
	var idx: int = _index_of(instance)
	return stack[idx] if idx >= 0 else {}

# The statuses on one enemy as [{status: StatusData, stacks: int, games: int}],
# catalog-ordered so a card redrawn between frames doesn't reshuffle its pips.
# `games` is 0 for a status that is not going anywhere and the soonest clock
# otherwise, which is what the goal line and the pips quote (§5.3).
func enemy_statuses(entry: Dictionary) -> Array:
	var held: Dictionary = entry_statuses_effective(entry)
	var out: Array = []
	if held.is_empty():
		return out
	for s in Data.all_statuses():
		var sd: StatusData = s
		if held.has(sd.id):
			out.append({"status": sd, "stacks": int(held[sd.id]),
				"games": entry_status_games_left(entry, sd.id)})
	return out

# PERMANENT + TIMED for one body — the same merge `GameState.effective_statuses`
# does for the player, and for the same reason: a status can be half owned and half
# borrowed, and every reader wants the total (docs/potions-design.md §5.4).
func entry_statuses_effective(entry: Dictionary) -> Dictionary:
	var timed: Array = entry.get("timed_statuses", [])
	var held: Dictionary = entry.get("statuses", {})
	# …AND THE AURAS (§7.6). Bolster is not stacks on this body — it is stacks a
	# body STANDING SOMEWHERE ELSE is lending it, for exactly as long as that body
	# is alive. Folded in here because this is the one funnel every reader goes
	# through, so the damage, the shield, the movement and the pips all account for
	# an aura without any of them having to know it exists.
	var aura: Dictionary = _bolster_auras(int(entry.get("instance", 0)))
	if timed.is_empty() and aura.is_empty():
		return held
	var out: Dictionary = held.duplicate()
	for row in timed:
		var id: StringName = StringName(row.get("id", &""))
		if id != &"":
			out[id] = entry_status_stacks(entry, id)
	for id in aura.keys():
		# A resistance refuses a lent status exactly as it refuses a given one.
		if not resists_status(entry, id):
			out[id] = int(out.get(id, 0)) + int(aura[id])
	return out

# One status's effective stacks on a body. The ceiling applies to what the timed
# layer ADDS and never to the permanent count under it — the same rule, and the
# same reason, as GameState.status_stacks.
func entry_status_stacks(entry: Dictionary, status_id: StringName) -> int:
	var permanent: int = int((entry.get("statuses", {}) as Dictionary).get(status_id, 0))
	var total: int = permanent
	for row in entry.get("timed_statuses", []):
		if StringName(row.get("id", &"")) == status_id:
			total += int(row.get("stacks", 0))
	if total <= permanent:
		return maxi(0, total)
	var status: StatusData = Data.get_status(status_id)
	return maxi(permanent, status.cap_stacks(total)) if status != null else total

# Games until `status_id` leaves this body entirely: 0 when permanent stacks hold
# it up (or nothing is timed), the soonest row's clock otherwise.
func entry_status_games_left(entry: Dictionary, status_id: StringName) -> int:
	if int((entry.get("statuses", {}) as Dictionary).get(status_id, 0)) > 0:
		return 0
	var soonest: int = 0
	for row in entry.get("timed_statuses", []):
		if StringName(row.get("id", &"")) != status_id:
			continue
		var games: int = int(row.get("games", 0))
		if games > 0 and (soonest == 0 or games < soonest):
			soonest = games
	return soonest

# Every clause that must ALSO be satisfied before `entry`'s goal counts as met:
# the enemy's own clauses, then the player's (which are on every enemy at
# once). Each row is {status, stacks, source}, `source` being "enemy" or "player"
# — the UI tints them differently, and only the player-sourced ones decay.
func required_clauses_for(entry: Dictionary) -> Array:
	var out: Array = []
	for row in enemy_statuses(entry):
		if (row["status"] as StatusData).is_clause(StatusData.ENEMY):
			out.append({"status": row["status"], "stacks": row["stacks"],
				"games": int(row.get("games", 0)), "source": "enemy"})
	for row in GameState.status_clauses():
		out.append({"status": row["status"], "stacks": row["stacks"],
			"games": int(row.get("games", 0)), "source": "player"})
	return out

# The OPTIONAL bonus objectives hanging off `entry`. Claiming one pays its reward;
# ignoring one costs nothing, which is the whole difference between a `bonus` on an
# enemy and a `clause` on one.
func bonus_objectives_for(entry: Dictionary) -> Array:
	var out: Array = []
	for row in enemy_statuses(entry):
		if (row["status"] as StatusData).is_bonus(StatusData.ENEMY):
			out.append(row)
	return out

# The ALTERNATIVES to `entry`'s goal — the `instead` sides on it (Burn, §13). Each
# is a second way to clear this body: do the thing it asks and the goal counts as
# met without its own condition ever having been set, which is why clearing one
# this way banks no record of the beat (see Overworld2.report).
#
# A BOSS is exempt, and that is the one place this list is narrower than the
# statuses on the body. A boss's goal is the whole of what the boss is (§7.1,
# where bombs already can't touch one), so a way around it would be a way around
# the run's own gates rather than a way out of a debt.
func alternatives_for(entry: Dictionary) -> Array:
	var out: Array = []
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null or enemy.is_boss():
		return out
	for row in enemy_statuses(entry):
		if (row["status"] as StatusData).is_alternative(StatusData.ENEMY):
			out.append(row)
	return out

# The alternatives a BOSS is carrying and ignoring (§7.1). A boss's goal is the
# only way it comes off the board, so an `instead` on one does nothing —
# `claim_enemy_alternative` refuses it and `alternatives_for` never offers it.
#
# It has to be SAID, though, and that is what this is for. A player who burns a
# boss can see the pip on it and had no way to find out the way-out it promises
# is void: the checklist drew no row, the card drew no line, and the tick that
# would have cleared an ordinary body simply did not exist. Silence there reads
# as a bug in the burn, not as a rule about bosses.
#
# Empty for everything that is not a boss, so a caller can ask about any body.
func nullified_alternatives_for(entry: Dictionary) -> Array:
	var out: Array = []
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null or not enemy.is_boss():
		return out
	for row in enemy_statuses(entry):
		if (row["status"] as StatusData).is_alternative(StatusData.ENEMY):
			out.append(row)
	return out

# THE goal line for one enemy: its authored goal plus every required clause, joined
# with "and", and then every alternative to the whole of it, joined with "or
# instead". Ask for this rather than `enemy.goal` anywhere a player or a viewer
# reads it — the stem alone is a goal the run is no longer scored against.
#
# The alternatives come LAST because that is what they are alternatives to: the
# goal and its clauses as one, not the last clause on the pile.
func goal_text_for(entry: Dictionary) -> String:
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return ""
	# THE PHASE'S goal, not the sheet row's first one (§7.6): a Guillatina on its
	# second body is asking for a different thing than it asked for on its first,
	# and this is the line every screen quotes.
	var text: String = entry_goal(entry)
	for addon in goal_addons_for(entry):
		# The BONUS add-ons are deliberately not here: they are optional, so they
		# were never part of the sentence describing what has to be done. They are on
		# `goal_addons_for` because the screens that draw the add-ons as rows draw all
		# three kinds, and the difference between them is what the colour is FOR.
		if String(addon["kind"]) == "bonus":
			continue
		text += " %s %s" % [addon["joiner"], addon["text"]]
	return text

# IS `entry`'s GOAL ANSWERED ON THE SPOT (§7.7 `Ticked: any time`) rather than by
# beating the game? Which way a status's clause or bonus is WORDED on it hangs off
# this (StatusData.condition_text): "the game must be beaten in 3 hours" is a
# promise on a body cleared mid-game, so Speed reads "within 3 hours of starting
# the game" there instead. An empty entry (no body to ask) reads as the authored,
# end-of-game wording.
static func answered_any_time(entry: Dictionary) -> bool:
	var e: GoalEnemyData = entry.get("enemy") as GoalEnemyData
	return e != null and not e.settled_by_beating()

# --- a goal's ADD-ONS, as rows rather than as a sentence --------------------
#
# A goal picks up clauses. A status on the body tightens it, a status on the
# PLAYER tightens every body's, a Burn opens a second way out of one, and an
# enemy bonus hangs a free objective off it. `goal_text_for` reads all of that as
# one run-on sentence — "Defeat 10+ bugs and you must beat 2 bosses without
# getting hit or instead skip or trash 3 items/upgrades" — which is exactly as
# readable as it looks, and says nothing about which half of it HURTS.
#
# So the parts are also available as rows. Each is:
#
#   {status, stacks, games, kind, source, required, joiner, text}
#
# `kind` is &"clause" / &"instead" / &"trigger" / &"every_game" / &"bonus"; `required` is the one bit the
# screens colour on — a clause is a condition ADDED to the goal (red: the goal got
# harder), an `instead` or a `bonus` is something OFFERED (green: a way out, or a
# free reward). `joiner` is the word the sentence form uses, so a screen drawing
# rows and a screen drawing the sentence cannot word the same add-on differently.
#
# `text` is the finished phrase for that side, clock suffix included — a borrowed
# clause says how long it lasts right where it is read (docs/potions-design.md
# §5.3), because a player who cannot tell a thrown potion's tax from a permanent
# one will route around a tax that is about to lift.
func goal_addons_for(entry: Dictionary) -> Array:
	var out: Array = []
	var any_time: bool = answered_any_time(entry)
	for clause in required_clauses_for(entry):
		var sd: StatusData = clause["status"]
		var which: StringName = StatusData.PLAYER if clause["source"] == "player" \
			else StatusData.ENEMY
		out.append({
			"status": sd, "stacks": int(clause["stacks"]),
			"games": int(clause.get("games", 0)),
			"kind": "clause", "source": String(clause["source"]), "required": true,
			"joiner": "and",
			"text": "%s%s" % [sd.clause_text(which, int(clause["stacks"]), any_time),
				StatusData.clock_suffix(int(clause.get("games", 0)))],
		})
	for alt in alternatives_for(entry):
		var asd: StatusData = alt["status"]
		out.append({
			"status": asd, "stacks": int(alt["stacks"]),
			"games": int(alt.get("games", 0)),
			"kind": "instead", "source": "enemy", "required": false,
			"joiner": "or instead",
			"text": "%s%s" % [asd.alternative_text(StatusData.ENEMY, int(alt["stacks"]), any_time),
				StatusData.clock_suffix(int(alt.get("games", 0)))],
		})
	for trig in trigger_objectives_for(entry):
		var tsd: StatusData = trig["status"]
		out.append({
			"status": tsd, "stacks": int(trig["stacks"]),
			"games": int(trig.get("games", 0)),
			"kind": "trigger", "source": "enemy", "required": false,
			"joiner": "",
			"text": tsd.objective_text(StatusData.ENEMY, int(trig["stacks"]), any_time),
		})
	# FREEZE'S EVERY-GAME ROW (the owner, 29 Nov 2026), offered like a bonus and
	# coloured like one: it is something the player is glad to tick.
	for eg in every_game_objectives_for(entry):
		var esd: StatusData = eg["status"]
		out.append({
			"status": esd, "stacks": int(eg["stacks"]),
			"games": int(eg.get("games", 0)),
			"kind": "every_game", "source": "enemy", "required": false,
			"joiner": "",
			"text": "%s%s" % [esd.objective_text(StatusData.ENEMY, int(eg["stacks"]), any_time),
				StatusData.clock_suffix(int(eg.get("games", 0)))],
		})
	for bonus in bonus_objectives_for(entry):
		var bsd: StatusData = bonus["status"]
		out.append({
			"status": bsd, "stacks": int(bonus["stacks"]),
			"games": int(bonus.get("games", 0)),
			"kind": "bonus", "source": "enemy", "required": false,
			# NO JOINER. A bonus's own wording already opens with one —
			# `objective_text` writes "and if you get 2 achievements, gain +1 Medium
			# Chest", because a row that pays has to advertise what skipping it
			# forfeits — so a joiner here would say "and if" twice.
			"joiner": "",
			"text": "%s%s" % [bsd.objective_text(StatusData.ENEMY, int(bonus["stacks"]), any_time),
				StatusData.clock_suffix(int(bonus.get("games", 0)))],
		})
	return out

# --- statuses in combat (§13.4) -------------------------------------------
#
# Everything above this line is a status rewriting GOALS. Below it is the other
# half of the mechanic: the four numbers a status moves on the board.
#
#   Strength   +X to the damage this body's hits land for
#   Dexterity  +X shield points, spent one per point of damage absorbed
#   Speed      +X columns closed per step
#   Marked     x2 the damage this body TAKES, straight through its shields
#
# The PLAYER's side is its own cell (`StatusData.player_combat`): Marked does the
# same there, while Strength and Dexterity do the player's version of their job —
# +X Stun on every stun the player causes (`player_stun`), +X on every Shield
# gain from loot (`GameState.grant_run_stat`). Every one of these totals is worked
# out by StatusData.combat_totals, which the player side calls too, so the two
# holders cannot end up disagreeing about the arithmetic.

# What every status on `entry` adds up to in combat.
func enemy_combat(entry: Dictionary) -> Dictionary:
	var held: Dictionary = entry_statuses_effective(entry)
	# A TRIGGER status (Poison) does nothing on the board until its row is ticked
	# against this body (the owner, 22 Nov 2026).
	var untriggered: Array = []
	for id in held:
		var sd: StatusData = Data.get_status(StringName(id))
		if sd != null and sd.is_trigger(StatusData.ENEMY) and not is_triggered(entry, sd.id):
			untriggered.append(id)
	if not untriggered.is_empty():
		held = held.duplicate()
		for id in untriggered:
			held.erase(id)
	return StatusData.combat_totals(held, StatusData.ENEMY)

# --- trigger rows (Poison, the owner, 22 Nov 2026) --------------------------
#
# A `trigger` side is a row on an ENEMY's goal the player may tick ANY TIME, the
# body still standing: "Tick when you defeat an enemy using a status effect: it
# deals X less damage". Ticking switches the status's combat side on for that body
# (`enemy_combat`); unticking switches it off; the status wearing away clears it.

func trigger_objectives_for(entry: Dictionary) -> Array:
	var out: Array = []
	for row in enemy_statuses(entry):
		if (row["status"] as StatusData).is_trigger(StatusData.ENEMY):
			out.append(row)
	return out

func is_triggered(entry: Dictionary, status_id: StringName) -> bool:
	return bool((entry.get("triggered", {}) as Dictionary).get(String(status_id), false))

func set_triggered(instance: int, status_id: StringName, on: bool = true) -> bool:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty() or int((entry.get("statuses", {}) as Dictionary).get(status_id, 0)) <= 0:
		return false
	var done: Dictionary = entry.get("triggered", {})
	if on:
		done[String(status_id)] = true
	else:
		done.erase(String(status_id))
	entry["triggered"] = done
	loop_changed.emit()
	return true

# --- Stun (§13.2, §13.4) --------------------------------------------------

# DOES THIS BODY ACT? One question, one answer, one place it comes from: the
# `skip_turn` flag on the statuses it is carrying.
#
# It used to read two books — this flag AND a bare `entry["stun"]` counter the
# board kept for itself — because the mechanic predated the status. They agreed
# about everything a player could see and disagreed about everything else: two
# countdowns, two save fields, two ways to be drawn, and a scroll whose stun looked
# nothing like a tile's. The counter is gone, and `stun(instance)` now applies the
# status like everything else does.
#
# It asks the FLAG rather than the Stun id, so a second status that skips a turn
# would work the day it is authored — the question the board has is "does this act",
# and the sheet's answer to it is a column rather than a name.
func is_stunned(entry: Dictionary) -> bool:
	return bool(enemy_combat(entry)["skip_turn"])

# The percent chance this body loses its turn to its statuses (Freeze's 10% a
# stack), capped at 100 — the authored odds, before Luck.
func skip_chance(entry: Dictionary) -> int:
	return clampi(int(enemy_combat(entry).get("skip_chance", 0)), 0, 100)

# ROLL IT: does this body lose this turn? Luck leans toward yes (Favour.HIGH —
# the body sitting out is the player's good outcome). Logged when it bites.
func _frozen_out(entry: Dictionary) -> bool:
	var chance: int = skip_chance(entry)
	if chance <= 0:
		return false
	if not Stats.roll_chance(Stats.run_rng(), float(chance), Stats.Favour.HIGH):
		return false
	GameLog.add("%s is frozen stiff and loses its turn." % _entry_name(entry),
		UITheme.CURSE)
	return true

# --- how a status is worn away by the board (§13.2) ------------------------

# Tick one stack off every status on `entry` whose Decrease column says this is the
# moment: `&"attack"` after it swings (Bleed), `&"turn"` at the end of a turn it
# was on the board for (Stun).
#
# It reads the OWNED stacks through `_add_status_to`, which is the same path an
# expiring timed stack takes, so a status that is half owned and half borrowed
# wears the owned half and leaves the loan alone — a borrowed stack belongs to
# whatever lent it and is not this body's to spend.
#
# `sat_out` (a turn's wear only): did this body lose the turn to a stun? A stun
# (`skips_turn`) is worn only by a turn it cost; the other turn-measured statuses
# (Poison) wear either way.
func _wear_statuses(entry: Dictionary, when: StringName, sat_out: bool = true) -> void:
	var held: Dictionary = entry.get("statuses", {})
	if held.is_empty():
		return
	for id in held.keys():
		var status: StatusData = Data.get_status(StringName(id))
		if status == null or int(held[id]) <= 0:
			continue
		if when == &"turn" and not sat_out and status.skips_turn():
			continue
		var due: bool = status.wears_on_attack() if when == &"attack" \
			else status.wears_per_turn()
		if due:
			_add_status_to(entry, StringName(id), -1)

# --- Bleed's recoil (§13.2) ------------------------------------------------

# WHAT SWINGING COSTS THE BODY ITSELF. One roll per stack, each for the authored
# damage at the authored odds — three Bleed is three coin flips for 1 rather than
# one flip for 3, which is the curve the status wants (see StatusData.recoil_rolls).
#
# A `recoil` (damage) goes through `_damage_enemy` rather than subtracting Health,
# so a body killed by it pays out, drops its loot and fires its death abilities
# exactly as one killed by a bomb does — a second way to die would be a second set
# of rules about what dying means.
#
# BLEED STUNS (the owner, 6 Dec 2026: "let's have it not kill, but stun 1"): its
# rolls are `recoil_stun`, and each that bites lays 1 Stun on the body. It is laid
# after the body has acted, so it costs the body its NEXT turn — step c of the
# turn wears only the stun of a body that sat the turn out (`_resolve_enemy_turn`).
func _pay_recoil(entry: Dictionary, res: Dictionary) -> void:
	var held: Dictionary = entry_statuses_effective(entry)
	if held.is_empty():
		return
	var inst: int = int(entry.get("instance", 0))
	for id in held.keys():
		var status: StatusData = Data.get_status(StringName(id))
		if status == null or status.recoil_rolls(int(held[id])) <= 0:
			continue
		if not status.combat_applies(StatusData.ENEMY):
			continue
		var bit: int = 0
		for _roll in range(status.recoil_rolls(int(held[id]))):
			if randi() % 100 < status.recoil_chance():
				bit += 1
		if bit <= 0:
			continue
		if _index_of(inst) < 0:
			return
		var dazed: int = bit * status.recoil_stun()
		if dazed > 0:
			apply_status_to(inst, &"stun", dazed)
			_note(res, "recoil", {"instance": inst, "status": status.id,
				"stun": dazed, "damage": 0, "killed": false})
			GameLog.add("%s is stunned by its %s: it loses its next turn%s." % [
				_entry_name(entry), status.display_name,
				"" if dazed == 1 else " and %d more" % (dazed - 1)], UITheme.CURSE)
		var bled: int = bit * status.recoil_damage()
		if bled <= 0:
			continue
		var idx: int = _index_of(inst)
		if idx < 0:
			return
		var name: String = _entry_name(entry)
		var killed: bool = _damage_enemy(idx, bled)
		_note(res, "recoil", {"instance": inst, "status": status.id,
			"damage": bled, "killed": killed})
		GameLog.add("%s takes %d damage from %s." % [name, bled, status.display_name],
			UITheme.CURSE)
		if killed:
			return

# The words a body answers to in a log line, falling back to the bare kind when a
# hand-built entry has no enemy on it.
func _entry_name(entry: Dictionary) -> String:
	var name: String = BodyFacts.entry_name(entry)
	return name if name != "" else "The enemy"

# What one body's hit lands for: its authored damage plus what its statuses say.
# Ask for this rather than `entry["enemy"].damage` anywhere a hit is dealt or
# previewed — the bare stat is what the enemy was worth before anything happened
# to it.
func enemy_damage(entry: Dictionary) -> int:
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return 0
	var totals: Dictionary = enemy_combat(entry)
	var hit: int = StatusData.apply_damage_mods(
		base_damage(enemy), int(totals["damage_dealt"]), float(totals["damage_dealt_mult"]))
	# A RIFT BODY HITS TWICE AS HARD (docs/rifts-design.md §6), after everything
	# else has had its say: the rift doubles what this body would have dealt.
	return hit * RIFT_MULT if is_rift_body(entry) else hit

# An enemy's damage BEFORE its statuses: the authored stat with this run's
# Fracture steps on it (docs/fracture-design.md §3). The number a preview shows
# for an enemy that is not on the board yet, and the base enemy_damage builds on.
func base_damage(enemy: GoalEnemyData) -> int:
	return Fracture.damage(int(enemy.damage)) if enemy != null else 0

# RIFTS (docs/rifts-design.md §6). A body that walked on at a rift game deals
# RIFT_MULT times its damage and pays RIFT_MULT times the loot and chest points,
# and keeps both for as long as it stands, wherever it follows you.
const RIFT_MULT := 2

func is_rift_body(entry: Dictionary) -> bool:
	return bool(entry.get("rift", false))

# How many pieces of loot the defeat being announced pays: RIFT_MULT for a rift
# body, else one. Set by `_defeat` just before `enemy_defeated` fires, for the drop
# queue to read off the same announcement (the signal's shape is shared with
# listeners that only count).
var defeat_loot: int = 1

# Shield points `entry` still has to spend. Public because the board draws them.
func enemy_shield(entry: Dictionary) -> int:
	return maxi(0, int(entry.get("shield", 0)))

# WHAT THIS BODY STARTED WITH (docs/potions-design.md §4.6). An entry from before
# the field existed — an old save, a hand-built test body — falls back to the
# Health it is holding, which is the honest answer for a body nothing has ever
# healed or grown.
func entry_max_health(entry: Dictionary) -> int:
	return maxi(1, int(entry.get("max_health", maxi(1, int(entry.get("health", 1))))))

# HEAL a body, capped at its own ceiling (Potion of Healing, thrown). Returns how
# much actually went in — 0 on a body that is already whole, which is a wasted
# potion and a line the outcome screen has to be able to say (§4.5).
func grant_enemy_health(instance: int, amount: int) -> int:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty() or amount <= 0:
		return 0
	var ceiling: int = entry_max_health(entry)
	var healed: int = mini(amount, ceiling - int(entry.get("health", 1)))
	if healed <= 0:
		return 0
	entry["health"] = int(entry.get("health", 1)) + healed
	loop_changed.emit()
	return healed

# RAISE a body's ceiling and its current pool together (Fruit Juice, thrown). A
# full-Health body stays full and a damaged one keeps the damage it has taken —
# a 1-Health goblin becomes a 3-Health goblin, which is three bombs instead of
# one and the price of a misthrown Rare bottle (§4.6).
func grant_enemy_max_health(instance: int, amount: int) -> int:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty() or amount <= 0:
		return 0
	entry["max_health"] = entry_max_health(entry) + amount
	entry["health"] = int(entry.get("health", 1)) + amount
	loop_changed.emit()
	return amount

# HAND a body shield points, into the same pool Dexterity fills (§13.4) — spent
# absorbing hits and never given back. Straight onto the entry rather than through
# `_grant_shield_for`, which converts a STATUS's stacks into points; a thrown
# Block Potion is the points themselves, with no stack behind them to expire.
func grant_enemy_shield(instance: int, amount: int) -> int:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty() or amount <= 0:
		return 0
	entry["shield"] = enemy_shield(entry) + amount
	loop_changed.emit()
	return amount

# DEAL `amount` damage to one body by instance, as a THROWN POTION does and NOT as
# a bomb does (§4.4). It goes through `_damage_enemy` — the one place a hit on an
# enemy lands — rather than through `_explode`, and three things follow, all of
# them wanted: no `bomb_used` fires, so Blood Bombs is not paid by a bottle;
# Brimstone does not widen it and Sticky does not stun through it, because the
# potion's own `area=` is its whole geometry; and it costs no Bomb charge, because
# it costs a bottle.
#
# What it DOES inherit is the fairness half of the bomb rules: a body killed this
# way is DESTROYED, not defeated — no drop, no gold (§4) — and A BOSS TAKES NO
# DAMAGE, the same shrug it gives a bomb (§7.1). A Rare bottle that one-shot a
# boss's Health would make that section a suggestion.
#
# Returns true when the body was destroyed.
func damage_enemy_instance(instance: int, amount: int) -> bool:
	var idx: int = _index_of(instance)
	if idx < 0 or amount <= 0:
		return false
	# A BOSS USED TO REFUSE THE HIT ENTIRELY. It takes it now and stops at one
	# point of Health (see `_damage_enemy`'s floor), which is what a Unit-targeting
	# wand needs to mean something when it is pointed at the biggest Unit on the
	# board — and it still cannot be finished off by anything but its goal, so what
	# a boss is has not moved. `_explode` keeps its own, blunter refusal: a bomb is
	# the thing a boss is famous for shrugging off (§7.1).
	var killed: bool = _damage_enemy(idx, amount, true)
	if killed:
		# Clearing a body can open the space a waiting enemy needs to walk on —
		# the same tidy-up `_explode` does after its own kills.
		_admit_offgrid()
	loop_changed.emit()
	return killed

# Extra columns `entry` closes per step — 0 for anything without Speed.
func enemy_tile_move(entry: Dictionary) -> int:
	return maxi(0, int(enemy_combat(entry)["tile_move"]))

# DEAL `amount` damage to the body at `idx`, statuses and all. The one place a hit
# on an enemy resolves, so a goal met, a bomb and a scroll all get the same
# arithmetic: the target's own modifiers scale the hit (Marked doubles it), its
# shields absorb what is left unless the hit pierces them (Marked's second half),
# and the remainder comes off Health.
#
# Returns true when the body dropped to 0 Health, having already been taken off
# the board. What that removal MEANS is the caller's to say and deliberately not
# decided here: a met goal is a defeat that drops, a bomb kill leaves nothing
# behind and never fires `_defeat` at all (§4). Three callers, three answers, one
# damage rule.
#
# `boss_floor` stops a boss's Health going below 1 (§7.1). It is OPT-IN and off by
# default, which is the important half: the goal hit resolves through this very
# function, so a floor that defaulted on would make a boss unkillable by the one
# thing that is supposed to kill it. Exactly one caller asks for it —
# `damage_enemy_instance`, the outside-hit path a thrown potion and a zapped wand
# both come in through — and Wand of Death is the one that comes in without it.
func _damage_enemy(idx: int, amount: int, boss_floor: bool = false) -> bool:
	if idx < 0 or idx >= stack.size() or amount <= 0:
		return false
	var entry: Dictionary = stack[idx]
	var totals: Dictionary = enemy_combat(entry)
	var dmg: int = StatusData.apply_damage_mods(
		amount, int(totals["damage_taken"]), float(totals["damage_taken_mult"]))
	if dmg <= 0:
		return false
	# ONE SHIELD, ONE INSTANCE — the same rule the player's side runs (_take_hit).
	# Every hit in this game is worth exactly 1 today, so it costs a Dexterity body
	# nothing extra right now; it is written this way so that the day something
	# hits for more, both sides of the board still answer "what does a shield do"
	# the same way.
	if not bool(totals["pierce_shields"]) and enemy_shield(entry) > 0:
		entry["shield"] = enemy_shield(entry) - 1
		return false
	# THE BOSS FLOOR. A boss takes the chip and keeps its last point: its goal is
	# the only thing that finishes it, which is the whole of what §7.1 promises.
	var floored: bool = boss_floor and (entry.get("enemy") as GoalEnemyData) != null \
		and (entry.get("enemy") as GoalEnemyData).is_boss()
	entry["health"] = maxi(1 if floored else -(1 << 30), int(entry.get("health", 1)) - dmg)
	if int(entry["health"]) > 0:
		return false
	# WHERE IT FELL, read before it comes off the board — a Split's brood and an
	# Aftermath's fire both land on the square it was standing on.
	var fell: Vector2i = _drop_cell_of(entry)
	_take_off_board(idx)
	# EVERY DEATH, however it happened (§7.6). Deliberately here and not in
	# `_defeat`: `_defeat` is the DROP path and a bombed body never reaches it, but
	# a bombed Guillatina still owes the board a second phase and a bombed Spike
	# Slime still splits.
	_body_died(entry, fell)
	return true

# --- claiming a status reward ---------------------------------------------

# Pay out one side's reward at `stacks`, through the ordinary effect pipeline so a
# chest granted by a status is the same chest an item grants.
func _pay_status_reward(status: StatusData, which: StringName, stacks: int) -> void:
	if status == null or stacks <= 0:
		return
	EffectSystem.apply_all(status.reward_effects(which, stacks), {"status": status})

# A standing objective on the PLAYER side was met this game (§13): pay it, and shed
# a stack if that side decays. A `goal` on a buff typically does not — it IS the
# reward, and a timer would only make it a worse item — but that is the sheet's
# call now, not a rule baked in here.
func claim_player_objective(key: String) -> bool:
	# ANSWERED FIRST, and whatever else happens (§2.1). Both callers of this are
	# "the player ticked this row", and what a `demand` charges at the end of the
	# game is decided by whether the row was ticked — not by whether ticking it
	# also paid out. The report reads its own ticks the same way
	# (_resolve_status_demands); this is where the mid-game ones are recorded.
	#
	# `key` names ONE ROW, not one status (GameState.status_objectives): the
	# permanent bucket, or one borrowed application of it. A run holding a status
	# both ways has two rows to tick, each paying for the stacks behind it — and a
	# bare status id is still the permanent bucket's key, so a report or a save
	# written before the split still means what it said.
	answered_this_game[StringName(key)] = true
	var parts: Array = GameState.split_objective_key(key)
	var status_id: StringName = parts[0]
	var instance: int = int(parts[1])
	var stacks: int = GameState.objective_stacks(status_id, instance)
	if stacks <= 0:
		return false
	var status: StatusData = Data.get_status(status_id)
	if status == null or not status.is_claimable(StatusData.PLAYER):
		return false
	_pay_status_reward(status, StatusData.PLAYER, stacks)
	if status.decays(StatusData.PLAYER):
		# The stack comes off THE ROW THAT PAID. `remove_status` spends the timed
		# rows first — right for a decay that names no row, wrong here, where a
		# claimed permanent stack would otherwise be taken out of a borrowed one.
		GameState.remove_status_instance(status_id, instance, 1)
	return true

# An enemy's bonus objective was claimed on `instance`: pay it, then shed a stack
# if that side decays, since the bonus was for doing the thing once.
func claim_enemy_bonus(instance: int, status_id: StringName) -> bool:
	var entry: Dictionary = entry_for(instance)
	# A BODY YOU ALREADY KILLED THIS GAME STILL PAYS (§2.1). The report always
	# resolved bonuses before goals for exactly this reason; now that a goal
	# resolves the moment it is ticked, the order is the player's, and clearing an
	# enemy before claiming the bonus you earned off it must not forfeit it.
	if entry.is_empty():
		entry = _ghosts.get(instance, {})
	if entry.is_empty():
		return false
	var held: Dictionary = entry.get("statuses", {})
	var stacks: int = int(held.get(status_id, 0))
	if stacks <= 0:
		return false
	var status: StatusData = Data.get_status(status_id)
	if status == null or not status.is_bonus(StatusData.ENEMY):
		return false
	_pay_status_reward(status, StatusData.ENEMY, stacks)
	if status.decays(StatusData.ENEMY):
		_add_status_to(entry, status_id, -1)
	loop_changed.emit()
	return true

# --- arming a bonus, and cashing it when the body is done -------------------

# IS THIS BODY FINISHED WITH THIS GAME? Either way of clearing one counts: its goal
# was met (`cleared_this_game`, set by `fulfill`) or it was cleared the other way
# (`instead_this_game`, set by `fulfill_instead`).
#
# It asks the LOOP rather than the checklist's `answered_rows`, and that distinction
# is the whole of a bug this function exists to have fixed: a goal row is not
# recorded in `answered_rows` at all — `_arm_row` locks it and `fulfill` records the
# body — so a bonus that waited on "was the goal row ticked" waited forever on a
# body that was already dead.
func body_finished_this_game(instance: int) -> bool:
	return cleared_this_game.has(instance) or instead_this_game.has(instance)

func _bonus_key(instance: int, status_id: StringName) -> String:
	return "%d:%s" % [instance, status_id]

# The player ticked a bonus row. Nothing is paid: the row is held until the body
# it hangs off is cleared (`claim_armed_bonuses`).
func arm_bonus(instance: int, status_id: StringName) -> void:
	armed_bonuses[_bonus_key(instance, status_id)] = true

# They unticked it. An armed row has done nothing yet, so taking it back costs
# nothing — which is the whole reason a bonus is armed rather than claimed.
func disarm_bonus(instance: int, status_id: StringName) -> void:
	armed_bonuses.erase(_bonus_key(instance, status_id))

func bonus_armed(instance: int, status_id: StringName) -> bool:
	return armed_bonuses.has(_bonus_key(instance, status_id))

# The same three, for a WINNING-RUN row (see `armed_rows`). Keyed by the
# checklist's own row key, so one function serves the status rows and the
# level-up without either needing a shape of its own.
func arm_row(key: String) -> void:
	armed_rows[key] = true

func disarm_row(key: String) -> void:
	armed_rows.erase(key)

func row_armed(key: String) -> bool:
	return armed_rows.has(key)

# THE BODY IS DONE, so everything armed against it pays now. Returns what actually
# paid out as [{status: StringName, stacks: int}], so the checklist can say what the
# tick just bought — the STACKS read before the claim, since claiming is what sheds
# them and the sentence is about the objective that was met.
#
# Called from the two rows that finish a body: its goal row, and the `instead` row
# that clears it the other way. Both are "the enemy's box got checked off", which
# is the moment a bonus was waiting for.
#
# The key is cleared whether or not the claim was good for anything — a bonus that
# could not pay (the status is gone, the stacks were shed) is spent all the same,
# and leaving it armed would have it try again on the next repaint.
func claim_armed_bonuses(instance: int) -> Array:
	var paid: Array = []
	for key in armed_bonuses.keys():
		var parts: PackedStringArray = String(key).split(":")
		if parts.size() != 2 or int(parts[0]) != instance:
			continue
		armed_bonuses.erase(key)
		var sid := StringName(parts[1])
		var stacks: int = entry_status_stacks(entry_for(instance), sid)
		if stacks <= 0:
			stacks = entry_status_stacks(_ghosts.get(instance, {}), sid)
		if claim_enemy_bonus(instance, sid):
			paid.append({"status": sid, "stacks": maxi(1, stacks)})
	return paid

# --- Freeze: the every-game row and the frozen body (the owner, 29 Nov 2026) ---
#
# Freeze on an enemy is a row offered EVERY GAME the body stands: "Tick if you
# didn't freeze or lock anything this game: it gains 1 Stun, and if it is beaten,
# it freezes". Two things ride the one tick:
#
#   * the STUN, paid by the report (step 1b of beat_game) to the body if it is
#     still standing — the condition is about the whole game, so the game being
#     handed in is when it has an answer;
#   * the FREEZE: a body whose goal is BEATEN while the row is ticked does not
#     come off the board. Its kill pays as any kill does (loot, gold, the goal
#     counted), and what is left where it stood is a FROZEN BODY unit — the
#     enemy's own picture in ice, over its whole footprint: 1 Health, blocks the
#     lane like a poop, only enemies can damage it (damage_ground passes it by),
#     and the player can push it once, free, in any direction (push_frozen).
#
# The tick and the goal can come in either order, as a bonus's can (§2.1): a
# body cleared first and the row ticked after freezes from its ghost, and
# unticking a row that froze something this game thaws it again.

const FROZEN_UNIT := &"frozen_body"
# The fields a frozen body's cells carry beyond a unit's id and Health:
#   enemy   the GoalEnemyData id it was (the board draws its picture)
#   group   the instance it was — every cell of one body shares it, so one blow
#           shatters them all and one push moves them all
#   pushes  pushes left (1, then 0)
const FROZEN_KEYS := ["enemy", "group", "pushes"]

func every_game_objectives_for(entry: Dictionary) -> Array:
	var out: Array = []
	for row in enemy_statuses(entry):
		if (row["status"] as StatusData).is_every_game(StatusData.ENEMY):
			out.append(row)
	return out

func every_game_armed(instance: int, status_id: StringName) -> bool:
	return armed_every_game.has(_bonus_key(instance, status_id))

# Ticked. A body already BEATEN this game freezes from its ghost on the spot.
func arm_every_game(instance: int, status_id: StringName) -> void:
	armed_every_game[_bonus_key(instance, status_id)] = true
	if cleared_this_game.has(instance) and _index_of(instance) < 0:
		_freeze_remains(instance)

# Unticked: nothing is paid, and a body this row froze THIS GAME thaws — the ice
# was what the tick bought, and the tick is being taken back.
func disarm_every_game(instance: int, status_id: StringName) -> void:
	armed_every_game.erase(_bonus_key(instance, status_id))
	if frozen_this_game.has(instance) and not _freeze_armed(instance):
		frozen_this_game.erase(instance)
		_shatter(instance)
		loop_changed.emit()

# Is any row armed on `instance` one that freezes it — with the status still on
# the body (or on its ghost)?
func _freeze_armed(instance: int) -> bool:
	var body: Dictionary = entry_for(instance)
	if body.is_empty():
		body = _ghosts.get(instance, {})
	for key in armed_every_game.keys():
		var parts: PackedStringArray = String(key).split(":")
		if parts.size() != 2 or int(parts[0]) != instance:
			continue
		var sd: StatusData = Data.get_status(StringName(parts[1]))
		if sd != null and sd.freezes_when_beaten(StatusData.ENEMY) \
				and entry_status_stacks(body, sd.id) > 0:
			return true
	return false

# BEATEN, so if a freezing row is armed on it, it freezes where it stood. Reads
# the GHOST (the copy `_take_off_board` keeps), so it is the same call whether the
# goal or the row came second. Each cell of its footprint that is still free —
# on the board, no body, no unit — takes a Frozen Body cell; one the kill's own
# aftermath has filled (a Split's brood) is skipped. Returns the cells frozen.
func _freeze_remains(instance: int) -> Array:
	if frozen_this_game.has(instance) or not _freeze_armed(instance):
		return []
	var ghost: Dictionary = _ghosts.get(instance, {})
	var enemy: GoalEnemyData = ghost.get("enemy") as GoalEnemyData
	if enemy == null or Data.get_unit(FROZEN_UNIT) == null:
		return []
	var taken: Dictionary = occupancy()
	var frozen: Array = []
	for cell in entry_cells(ghost):
		if not _on_board(cell.x, cell.y) or taken.has(cell) or units.has(cell):
			continue
		units[cell] = {"id": FROZEN_UNIT, "health": 1, "enemy": String(enemy.id),
			"group": instance, "pushes": 1}
		frozen.append(cell)
	if frozen.is_empty():
		return []
	frozen_this_game[instance] = true
	GameLog.add("%s freezes where it stood." % enemy.display_name, UITheme.ACCENT)
	# The whole block is laid before the ground answers, so ice frozen onto fire
	# melts whole rather than a cell at a time.
	for cell in frozen:
		_settle_cell(cell)
	loop_changed.emit()
	return frozen

# Every cell of frozen body `group`, in board order.
func frozen_cells(group: int) -> Array:
	var out: Array = []
	for cell in units.keys():
		if int((units[cell] as Dictionary).get("group", 0)) == group \
				and StringName((units[cell] as Dictionary).get("id", &"")) == FROZEN_UNIT:
			out.append(cell)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or (a.y == b.y and a.x < b.x))
	return out

func is_frozen_at(cell: Vector2i) -> bool:
	var held = units.get(cell)
	return held is Dictionary and StringName((held as Dictionary).get("id", &"")) == FROZEN_UNIT

# The frozen body standing on `cell`: its group, or 0.
func frozen_group_at(cell: Vector2i) -> int:
	return int((units.get(cell, {}) as Dictionary).get("group", 0)) if is_frozen_at(cell) else 0

# The enemy a frozen body was, or null.
func frozen_enemy_at(cell: Vector2i) -> GoalEnemyData:
	if not is_frozen_at(cell):
		return null
	return Data.get_goal_enemy_any(StringName(String((units[cell] as Dictionary).get("enemy", ""))))

func frozen_pushes_left(cell: Vector2i) -> int:
	return int((units.get(cell, {}) as Dictionary).get("pushes", 0)) if is_frozen_at(cell) else 0

# Take every cell of frozen body `group` off the board.
func _shatter(group: int) -> void:
	for cell in frozen_cells(group):
		units.erase(cell)

# HOW FAR ITS ONE PUSH SLIDES IT (the owner, 30 Nov 2026: "Push 3, meaning it goes
# up to 3 tiles"): the block slides this many cells in the direction chosen, or
# until the next cell has no room — whichever comes first.
const FROZEN_PUSH_TILES := 3

# Whether the frozen body on `cell` can be pushed `dir` at all: it has its push
# left, and it can take at least the first step.
func can_push_frozen(cell: Vector2i, dir: Vector2i) -> bool:
	var group: int = frozen_group_at(cell)
	if group == 0 or frozen_pushes_left(cell) <= 0 or not PUSH_DIRECTIONS.has(dir):
		return false
	return _frozen_step_fits(group, dir)

# Whether frozen body `group` can move one cell `dir`: every cell it would move
# into is on the board, with no body on it and no unit but its own ice.
func _frozen_step_fits(group: int, dir: Vector2i) -> bool:
	var cells: Array = frozen_cells(group)
	if cells.is_empty():
		return false
	var taken: Dictionary = occupancy()
	for from in cells:
		var to: Vector2i = from + dir
		if not _on_board(to.x, to.y) or taken.has(to):
			return false
		if units.has(to) and frozen_group_at(to) != group:
			return false
	return true

# Is any cell of frozen body `group` on a square that slides (Ice)?
func _frozen_on_slide(group: int) -> bool:
	for c in frozen_cells(group):
		if slides_at(c):
			return true
	return false

# How many cells a push `dir` would slide the block on `cell` (0 when it cannot
# go that way) — what its arrow promises.
func frozen_push_reach(cell: Vector2i, dir: Vector2i) -> int:
	if not can_push_frozen(cell, dir):
		return 0
	var group: int = frozen_group_at(cell)
	var n: int = 0
	# Walked on a copy of the block's cells rather than on the board: a question
	# about how far it would go must not move it.
	var at: Array = frozen_cells(group)
	var taken: Dictionary = occupancy()
	while n < FROZEN_PUSH_TILES + MAX_SLIDE:
		# Past its own three squares it goes on only while it stands on ice.
		if n >= FROZEN_PUSH_TILES:
			var on_ice: bool = false
			for c: Vector2i in at:
				if slides_at(c):
					on_ice = true
			if not on_ice:
				break
		var next: Array = []
		var ok: bool = true
		for c: Vector2i in at:
			var to: Vector2i = c + dir
			if not _on_board(to.x, to.y) or taken.has(to) \
					or (units.has(to) and frozen_group_at(to) != group):
				ok = false
				break
			next.append(to)
		if not ok:
			break
		at = next
		n += 1
	return n

func frozen_push_directions(cell: Vector2i) -> Array:
	var out: Array = []
	for dir in PUSH_DIRECTIONS:
		if can_push_frozen(cell, dir):
			out.append(dir)
	return out

# PUSH A FROZEN BODY `dir` — free, no Push charge, once (the owner, 29 Nov 2026),
# sliding up to FROZEN_PUSH_TILES cells and stopping at the first that has no
# room. The whole block moves together, a cell at a time, and each cell is an
# arrival: slid into fire it melts there and goes no further. Returns how many
# cells it moved (0: it did not).
func push_frozen(cell: Vector2i, dir: Vector2i) -> int:
	if not can_push_frozen(cell, dir):
		return 0
	var group: int = frozen_group_at(cell)
	var moved: int = 0
	# Up to FROZEN_PUSH_TILES — and ON ICE, further (the owner, 30 Nov 2026): a
	# block that has slid onto a square that slides keeps going until something is
	# in the way or it is off the ice, as a body walking onto it does.
	while _frozen_step_fits(group, dir) and (moved < FROZEN_PUSH_TILES \
			or _frozen_on_slide(group)) and moved < FROZEN_PUSH_TILES + MAX_SLIDE:
		var moving: Dictionary = {}
		for from in frozen_cells(group):
			moving[from] = units[from]
			units.erase(from)
		for from in moving.keys():
			var held: Dictionary = moving[from]
			held["pushes"] = 0
			units[from + dir] = held
		moved += 1
		# Into fire, it melts — the whole block, once it has all arrived.
		for from in moving.keys():
			_settle_cell(from + dir)
		if frozen_cells(group).is_empty():
			break
	# Ice moved out of a lane can open the gap a waiting enemy needs.
	_admit_offgrid()
	loop_changed.emit()
	return moved

# STEP 1b of the report: every armed every-game row on a body still standing pays
# its reward on that body (Freeze's 1 Stun). A body that froze is off the board
# and is skipped — its row bought the ice instead.
func _pay_every_game_rows(res: Dictionary) -> void:
	for key in armed_every_game.keys():
		var parts: PackedStringArray = String(key).split(":")
		if parts.size() != 2:
			continue
		var inst: int = int(parts[0])
		var entry: Dictionary = entry_for(inst)
		var sd: StatusData = Data.get_status(StringName(parts[1]))
		if entry.is_empty() or sd == null or not sd.is_every_game(StatusData.ENEMY):
			continue
		var stacks: int = entry_status_stacks(entry, sd.id)
		if stacks <= 0:
			continue
		EffectSystem.apply_all(sd.payable_reward_effects(StatusData.ENEMY, stacks),
			{"status": sd, "target": inst})
		(res["every_game_paid"] as Array).append({"instance": inst, "status": sd.id})
		GameLog.add("%s on %s: %s." % [sd.display_name, _entry_name(entry),
			sd.reward_at(StatusData.ENEMY, stacks).get_slice(",", 0)], UITheme.GOLD)


# A body's goal was met THE OTHER WAY (§13): the player did the `instead` side's
# condition — skipped the items Burn asked for — rather than the goal itself. Sheds
# a stack if that side decays, and answers whether the claim was good for anything.
#
# Refused for a BOSS, matching `alternatives_for`: the row is never offered on one,
# and a claim arriving for one anyway (a stale checklist, a caller of its own) must
# not be the way around it.
func claim_enemy_alternative(instance: int, status_id: StringName) -> bool:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty():
		return false
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null or enemy.is_boss():
		return false
	var held: Dictionary = entry.get("statuses", {})
	var stacks: int = int(held.get(status_id, 0))
	if stacks <= 0:
		return false
	var status: StatusData = Data.get_status(status_id)
	if status == null or not status.is_alternative(StatusData.ENEMY):
		return false
	if status.decays(StatusData.ENEMY):
		_add_status_to(entry, status_id, -1)
	return true

# The `instead` half of a self-report: which bodies the player cleared the other
# way. Returns their instances, for `beat_game` to hit alongside the goals proper.
#
# One claim per body however many alternatives it carries: clearing a goal is
# clearing a goal, and two burns on one enemy are not two hits.
func _resolve_instead_claims(claims: Dictionary) -> Array:
	var out: Array = []
	for raw in claims.get("instead", []):
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var inst: int = int(d.get("instance", 0))
		if not claim_enemy_alternative(inst, StringName(d.get("status", ""))):
			continue
		if not out.has(inst):
			out.append(inst)
	return out

# THE PRICE OF A MISSED DEMAND (§13). Every `demand` side on the player is answered
# by the report: the ones the player ticked were claimed at step 0 (paid out, a
# stack shed), and every one they did NOT tick bites here — Burn's "or take 3
# Damage".
#
# Read off the TICKS rather than off what is still on the player, because a claimed
# demand may have shed its last stack and left: "did you answer this" is a question
# about the report, and only the report has the answer.
func _resolve_status_demands(claims: Dictionary, res: Dictionary) -> void:
	# A run the enemies just ended has no end-of-game left to bill: the burn comes
	# AFTER the swings (§13), and there is nothing after the swing that killed you.
	if run_over:
		return
	var answered: Dictionary = {}
	for raw in claims.get("status_goals", []):
		answered[StringName(raw)] = true
	# Including the ones answered HOURS AGO (§2.1). A demand ticked mid-game was
	# paid the moment it was confirmed and is not in this report's claims at all;
	# billing it here would charge a player for the one thing they did do.
	for sid in answered_this_game:
		answered[StringName(sid)] = true
	# ONE BILL PER ROW (§5.4), the same rows the checklist offered: a demand held
	# permanently and a borrowed one on top of it are two obligations, each ticked
	# — or missed — on its own. Merging them would let one tick pay off both.
	for row in GameState.status_objectives():
		var sd: StatusData = row["status"]
		if not sd.is_demand(StatusData.PLAYER) or answered.has(StringName(row["key"])):
			continue
		var stacks: int = int(row["stacks"])
		for eff in sd.penalty_effects(StatusData.PLAYER, stacks):
			var d: Dictionary = eff
			if String(d.get("type", "")) == "take_damage":
				# WARDED (Gecko Gi, docs/loot-passives.md §17): the bill is still
				# read and still announced, as nothing — the player who skipped the
				# items should see why the bar did not move.
				var ward: Dictionary = LootPassives.warding(sd.id)
				if not ward.is_empty():
					(res["status_penalties"] as Array).append({
						"status": sd.id, "damage": 0, "blocked": 0,
						"warded_by": String(LootPassives.proxy(ward["def"]).display_name)})
					continue
				# Through the board's own resolver, so a shield can stop it like any
				# other instance of damage and a lethal burn ends the run where every
				# other lethal hit does.
				var hit: Dictionary = damage_player(int(d.get("value", 0)), res)
				(res["status_penalties"] as Array).append({
					"status": sd.id, "damage": int(hit["damage"]),
					"blocked": int(hit["blocked"])})
				continue
			# Anything else a demand charges is an ordinary effect pointed the other
			# way (`lose_gold`, `lose_stat`), so the ordinary pipeline pays it.
			EffectSystem.apply_all([d], {"status": sd})
		if run_over:
			return

# The `claims` half of a beat_game self-report: pay every standing objective met
# and every enemy bonus claimed. Returns how many paid out, for the report log.
func _resolve_status_claims(claims: Dictionary) -> int:
	if claims.is_empty():
		return 0
	var paid: int = 0
	for raw in claims.get("status_goals", []):
		# BANKED WHETHER OR NOT IT PAID. A ticked winning-run row is a thing the
		# player says they did, and the run's ledger is the record of what was done
		# — a `demand` answered buys no reward and is still the row that stopped the
		# bill, so it belongs on the list beside the goals that paid.
		#
		# Recorded HERE and not on the checklist because the checklist no longer
		# resolves these rows: they arm and wait for the report (§13, and see
		# ReportChecklist._arm_winning_row), and this is the report.
		_record_player_objective(String(raw))
		if claim_player_objective(String(raw)):
			paid += 1
	for raw in claims.get("bonuses", []):
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		if claim_enemy_bonus(int(d.get("instance", 0)), StringName(d.get("status", ""))):
			paid += 1
	return paid

# One ticked winning-run row, in the wording the run's ledger keeps — the status's
# name, the stacks behind it, and what it asked for. Built from the row rather
# than from the checklist's label so the record reads the same whether the tick
# came from the overworld or from a headless caller: the row on screen leads with
# a SYMBOL, and the ledger is a line of text on another screen.
func _record_player_objective(key: String) -> void:
	var parts: Array = GameState.split_objective_key(key)
	var status: StatusData = Data.get_status(parts[0])
	if status == null:
		return
	var stacks: int = GameState.objective_stacks(parts[0], int(parts[1]))
	if stacks <= 0:
		return
	record_completed_goal("status", "%s ×%d — %s, %s" % [
		status.display_name, stacks, BEATING_A_GAME,
		status.objective_text(StatusData.PLAYER, stacks)], String(status.id),
		"%s — %s" % [status.display_name, status.objective_text(StatusData.PLAYER, stacks)])

# The player's decaying CLAUSES shed a stack for the game just resolved, when a
# goal carrying one was actually completed. A player clause sits on EVERY enemy's
# goal, so meeting any goal at all means it was met — that is the same "and" the
# checklist row asserted when it was ticked. Once per game, not once per goal: the
# sheet's "decrease stack by 1 when completed" is a per-game count, and a game
# where you cleared four followers would otherwise wipe the status whole.
# ONE STACK OFF EVERY PLAYER STATUS WHOSE CLOCK IS THE GAME (§13.2). The board's
# `_wear_statuses` at the player's end of it, and the same Decrease column read for
# the holder that has neither turns nor attacks.
#
# It reads the OWNED stacks only, exactly as the board's does: a borrowed stack has
# a clock of its own (`_expire_timed_statuses`, step 5) and wearing it here would
# charge a potion's three-game buff twice for the same evening.
func _wear_player_statuses() -> Array:
	var worn: Array = []
	for id in GameState.player_statuses.keys():
		var sd: StatusData = Data.get_status(StringName(id))
		if sd == null or not sd.wears_per_game() \
				or int(GameState.player_statuses[id]) <= 0:
			continue
		GameState.remove_status(sd.id, 1)
		worn.append(sd.id)
	return worn

func _tick_player_clauses(any_goal_completed: bool) -> Array:
	var ticked: Array = []
	if not any_goal_completed:
		return ticked
	for row in GameState.status_clauses():
		var sd: StatusData = row["status"]
		if not sd.decays(StatusData.PLAYER):
			continue
		GameState.remove_status(sd.id, 1)
		ticked.append(sd.id)
	return ticked

# --- grid model (§grid) ---------------------------------------------------
#
# Everything below works in FOOTPRINTS, not single cells: an enemy's
# GoalEnemyData carries a bounding box plus a mask of the cells it actually
# fills (its sheet `Size`), and a placement is legal only when every one of those
# cells is on the board and unoccupied. That single rule gives all the behaviour
# the board needs — a big enemy blocks smaller ones from slipping past it, an L
# leaves exactly the gap its notch describes, and a jam stalls the queue behind.

# The solid cells `enemy` would fill standing at (`row`, `col`), as
# Vector2i(column, row) with 1-based columns and 0-based rows. Empty when the
# placement runs off the board, so callers can treat "no cells" as "won't fit".
#
# THE BOARD'S SIZE IS READ ONCE A QUESTION, NOT ONCE A CELL (the test bot, 10 Dec
# 2026). grid_cols() and grid_rows() each ask the relics how far the board has
# grown, and that hashes the whole pack every time: ~4 µs at 900 relics, and this
# used to ask four of them for every cell. 128 Mine-r Constructions taken at once
# grew a board to 151x137, and the three bodies waiting off it scored every lane
# by walking every column of it: ~100,000 cells and 3 s of a frozen game. So the
# questions asked over the whole board (`occupancy`, `_open_rows`, `path_blockers`)
# read the size once and lay footprints out with `_cells_at`, which asks nothing,
# and a caller asking about every lane works out who stands where once
# (`taken`), not once a lane.
func footprint_at(enemy: GoalEnemyData, row: int, col: int) -> Array:
	return _cells_at(_footprint_offsets(enemy), row, col, grid_cols(), grid_rows())

# An enemy's solid cells as offsets from its top-left; a missing enemy is one cell.
static func _footprint_offsets(enemy: GoalEnemyData) -> Array:
	return enemy.footprint_cells() if enemy != null else [Vector2i.ZERO]

# footprint_at's rule on a board `cols` x `rows`: the cells, or [] off the board.
static func _cells_at(offsets: Array, row: int, col: int, cols: int, rows: int) -> Array:
	var out: Array = []
	for off in offsets:
		var cell := Vector2i(col + off.x, row + off.y)
		if cell.x < 1 or cell.x > cols or cell.y < 0 or cell.y >= rows:
			return []
		out.append(cell)
	return out

func _on_board(col: int, row: int) -> bool:
	return col >= 1 and col <= grid_cols() and row >= 0 and row < grid_rows()

# The cells an on-grid stack entry currently fills. Off-grid entries fill none.
#
# The board's size is read once each, not four times: `entry.get("col",
# offgrid_col())` works its default out even when the key is there, and
# footprint_at reads both sizes again. At 13,015 relics that was 266 µs a body
# (see grid_cols), and a fire laid on a cell asks it of every body.
func entry_cells(entry: Dictionary) -> Array:
	return _entry_cells_in(entry, grid_cols(), grid_rows())

# entry_cells on a board `cols` x `rows` the caller has already read.
static func _entry_cells_in(entry: Dictionary, cols: int, rows: int) -> Array:
	var col: int = int(entry.get("col", cols + 1))
	if col > cols:
		return []
	return _cells_at(_footprint_offsets(entry.get("enemy")), int(entry.get("row", 0)),
		col, cols, rows)

# Which instance holds each occupied cell: Vector2i(column, row) -> instance.
# `exclude` skips one instance, so a move can be tested against everyone else.
func occupancy(exclude: int = 0) -> Dictionary:
	var cols: int = grid_cols()
	var rows: int = grid_rows()
	var out: Dictionary = {}
	for entry in stack:
		var inst: int = int(entry.get("instance", 0))
		if inst == exclude:
			continue
		# entry_cells, with the board's size read once for the whole stack.
		var col: int = int(entry.get("col", cols + 1))
		if col > cols:
			continue
		for cell in _cells_at(_footprint_offsets(entry.get("enemy")),
				int(entry.get("row", 0)), col, cols, rows):
			out[cell] = inst
	return out

# Can `enemy` stand at (`row`, `col`) — fully on the board, with every solid cell
# clear of every other enemy? `taken` is occupancy(exclude), handed in by a caller
# asking about many spots at once (`_open_rows`); null means "work it out".
func fits_at(enemy: GoalEnemyData, row: int, col: int, exclude: int = 0,
		taken = null) -> bool:
	var cells: Array = footprint_at(enemy, row, col)
	if cells.is_empty():
		return false
	var held: Dictionary = taken if taken is Dictionary else occupancy(exclude)
	for cell in cells:
		if held.has(cell) or blocks_at(cell):
			return false
	return true

# Whether a BLOCKING unit stands on `cell` (UnitData.blocks — the poops). Asked by
# fits_at, so every way a body can come to stand somewhere — a step, a spawn, a
# push, a shove — treats it as taken.
func blocks_at(cell: Vector2i) -> bool:
	var unit: UnitData = unit_at(cell)
	return unit != null and unit.blocks

# Every row `enemy` could stand in at column `col` right now.
func _open_rows(enemy: GoalEnemyData, col: int, exclude: int = 0) -> Array:
	var rows: Array = []
	var taken: Dictionary = occupancy(exclude)
	for row in range(grid_rows()):
		if fits_at(enemy, row, col, exclude, taken):
			rows.append(row)
	return rows

# Everything standing between `enemy` at (`row`, `col`) and the player: walk its
# footprint forward column by column and collect what it would run into. Enemies
# never change lanes, so this is the complete list of what a body must get past to
# ever land a hit. Returns {"enemies": int, "cells": int, "mines": int} — how many
# distinct enemies are in the way, how many cell-crossings they cost, and how many
# UNITS (§17) the lane makes it walk over.
#
# The units are counted but kept as their own number rather than folded into the
# other two, because they are a different kind of obstacle: a body parked in the
# lane is a wall that may never move, while a mine is a toll — it costs a point of
# Health and then it is gone. Which of those matters more is the caller's to
# decide, and `_spawn_rows` decides it by ranking a wall above a toll.
#
# `taken` is occupancy(exclude), handed in by a caller scoring every lane
# (`_spawn_rows`, `_queue_lane`); null means "work it out".
func path_blockers(enemy: GoalEnemyData, row: int, col: int, exclude: int = 0,
		taken = null) -> Dictionary:
	var held: Dictionary = taken if taken is Dictionary else occupancy(exclude)
	var cols: int = grid_cols()
	var rows: int = grid_rows()
	var offsets: Array = _footprint_offsets(enemy)
	var who: Dictionary = {}
	var cells: int = 0
	var mines: int = 0
	# A FLYER pays no toll to the ground (a Landmine is `ground`), so it routes as
	# if those squares were bare.
	var flies: bool = _enemy_flies(enemy)
	for c in range(col, 0, -1):
		for cell in _cells_at(offsets, row, c, cols, rows):
			if held.has(cell):
				who[int(held[cell])] = true
				cells += 1
			if units.has(cell):
				if flies:
					var u: UnitData = unit_at(cell)
					if u != null and u.has_tag(&"ground"):
						continue
				mines += 1
	return {"enemies": who.size(), "cells": cells, "mines": mines}

# Can `enemy`, standing at (`row`, `col`), march all the way to the front with
# nothing in its way? "A path to hit the player" in one call.
func has_clear_path(enemy: GoalEnemyData, row: int, col: int, exclude: int = 0) -> bool:
	return int(path_blockers(enemy, row, col, exclude).get("enemies", 0)) == 0

# The rows `enemy` should consider entering at `col`: the ones with the CLEAREST
# run at the player. A row it can't stand in is out; of the rest they are ranked
# on three numbers in order — the fewest BODIES in the way, then the fewest MINES
# to walk over, then the fewest cells those bodies block. Ties come back together
# so the caller still picks randomly among equally good lanes.
#
# This matters most for a big enemy, which has several rows' worth of lane to get
# through: an all-or-nothing "is this lane clear?" test would call every option
# equally bad the moment one body sits on the board, and drop it into a lane
# jammed behind two enemies when one row up it only had to outlive one.
#
# MINES RANK BELOW BODIES ON PURPOSE (§17). A body in the lane is a wall that may
# never move; a mine is a toll — one point of Health, paid once, and then the lane
# is clear. An enemy that treated the two as equally bad would rather queue
# forever behind a boss than step on a mine, which is not caution, it is a bug
# that reads as one. So the stack routes around a minefield when it has anywhere
# else to be, and walks straight through it when it doesn't. That is what makes
# Landmines an item that SHAPES the board rather than one that seals it.
func _spawn_rows(enemy: GoalEnemyData, col: int, exclude: int = 0) -> Array:
	var best: Array = []
	var best_score := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var taken: Dictionary = occupancy(exclude)
	for row in _open_rows(enemy, col, exclude):
		var blockers: Dictionary = path_blockers(enemy, int(row), col, exclude, taken)
		var score := Vector3i(int(blockers["enemies"]), int(blockers["mines"]),
			int(blockers["cells"]))
		if _better_lane(score, best_score):
			best_score = score
			best = [row]
		elif score == best_score:
			best.append(row)
	return best

# Lexicographic on (enemies, mines, cells) — the ranking _spawn_rows explains.
static func _better_lane(a: Vector3i, b: Vector3i) -> bool:
	if a.x != b.x:
		return a.x < b.x
	if a.y != b.y:
		return a.y < b.y
	return a.z < b.z

# The column an enemy ENTERS on: far enough back that its rightmost cell lands on
# the board's back column, so a wide enemy starts with its front edge already
# closer to the player (and strikes sooner). Clamped to 1 for anything as wide as
# the board.
func spawn_col_for(enemy: GoalEnemyData) -> int:
	var w: int = enemy.footprint_cols() if enemy != null else 1
	return maxi(1, grid_cols() - w + 1)

# The frontmost column this enemy actually occupies — its footprint's left edge
# plus however far in the first solid cell sits. This is what "reached the front"
# means, so a shape with a notch on its leading edge isn't counted early.
func _front_col(entry: Dictionary) -> int:
	var col: int = int(entry.get("col", offgrid_col()))
	if col > grid_cols():
		return col
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return col
	var best: int = grid_cols() + 1
	for off in enemy.footprint_cells():
		best = mini(best, col + int(off.x))
	return best if best <= grid_cols() else col

# Is this enemy in the front column — i.e. does any of its body touch column 1,
# the strip next to the player? Those are the enemies that strike each game.
func in_front(entry: Dictionary) -> bool:
	return _front_col(entry) <= 1 and int(entry.get("col", offgrid_col())) <= grid_cols()

# How many enemies currently START in grid column `col` (or wait in the
# offgrid_col() queue). Used for the off-grid tally; front-line counting goes
# through in_front so multi-cell bodies are judged by their leading edge.
func _count_in_col(col: int) -> int:
	var n: int = 0
	for e in stack:
		if int(e.get("col", spawn_col())) == col:
			n += 1
	return n

# Place a (surviving) enemy on the board at its spawn column, in a RANDOM row
# among the ones with the clearest run at the player (see _spawn_rows) — a lane
# with bodies parked in it leaves the new arrival stuck behind a wall it can't
# get past, so the emptiest lane wins and ties break randomly. When nothing fits
# at all — the back of the board is walled off, or the enemy is taller than the
# grid — it waits in the off-grid queue and slides on later (see _admit_offgrid).
# `fresh` is what tells a body being MINTED from one being walked back onto the
# board by a legacy restore: the spawn abilities (§7.6) hand out Tanky Health and
# Haste's Speed, and a reload that applied them again would grow the body every
# time the save was opened.
#
# `shove` lets a full back column be pushed forward to make room (_shove_plan).
# Only a fresh body walking on at the back does it: a legacy restore is putting
# back a board that already existed, and a summon aimed at a cell of its own
# (summon's `at`) is only passing through here on its way to that cell.
func _add_to_grid(instance: int, enemy: GoalEnemyData, health: int,
		statuses: Dictionary = {}, fresh: bool = true, shove: bool = true) -> void:
	# Stood on the board is seen, for the Collection (GameStats.seen).
	GameStats.see_enemy(enemy)
	# Statuses ride the BODY, not the board slot: a status hung on the current
	# game's enemy has to still be on it when it walks on as a follower, or every
	# enemy-side status would evaporate the moment it mattered.
	# `max_health` is seeded HERE, from what the body walks on with (§4.6). It is
	# the number the enemy health bar has been drawing a fraction against without
	# ever being told, and it is what `grant_health` heals up to and
	# `grant_max_health` raises.
	var entry := {"instance": instance, "enemy": enemy,
		"health": health, "max_health": maxi(1, health), "shield": 0,
		"col": offgrid_col(), "row": 0, "statuses": {}}
	# Every body on this board is born here, so this is where the shape is first
	# answered for (see BODY_KEYS). Debug builds only.
	_check_body(entry, "spawn")
	stack.append(entry)
	# Statuses go on THROUGH _add_status_to rather than being copied into the
	# entry, so a body that walks on already carrying Dexterity is granted the
	# shield that comes with it. A dict assigned straight into the entry would
	# have the stacks and none of what they pay for.
	for id in statuses.keys():
		_add_status_to(entry, StringName(id), int(statuses[id]))
	# …and what the body's own ABILITIES make of it (§7.6) — its runtime ability
	# list, and everything that is true of it from the moment it lands. Before
	# _place_on_spawn, so an invisible body is already invisible when it walks in.
	if fresh:
		_apply_spawn_abilities(entry)
	_place_on_spawn(entry, fresh and shove)
	# A BOSS WALKED ON (Hairpin, docs/loot-passives.md §3). Here because every body
	# is born here, whatever put it there; only a FRESH one, because a save load
	# re-standing the board is not a boss arriving.
	if fresh and enemy != null and enemy.is_boss():
		TriggerBus.boss_spawned.emit({"enemy": enemy, "instance": instance})

# Try to move an off-grid entry onto its spawn column in a random open row.
# Returns true when it made it onto the board.
#
# `shove`: when no lane has room at the back, push the lane that needs the least
# pushing forward to make some (_shove_plan); when none can go forward, step the
# body in the way one lane sideways (_side_shove_plan); only then queue. The queue's
# own admissions never shove — a body already waiting walks on as room frees, and
# a queue that pushed the board every turn would be a second clock.
#
# `waiting`: the body is walking on out of the QUEUE, where it has been standing
# beside one lane (its `row`, see below). It takes that lane when it is open.
func _place_on_spawn(entry: Dictionary, shove: bool = false, waiting: bool = false) -> bool:
	var enemy: GoalEnemyData = entry.get("enemy")
	var col: int = spawn_col_for(enemy)
	var inst: int = int(entry.get("instance", 0))
	var rows: Array = _spawn_rows(enemy, col, inst)
	if waiting and rows.has(int(entry.get("row", 0))):
		rows = [int(entry.get("row", 0))]
	if rows.is_empty() and shove:
		# FORWARD FIRST, and only when no lane can go forward, SIDEWAYS (§7.3).
		var plan: Dictionary = _shove_plan(enemy, col, inst)
		if not plan.is_empty():
			_apply_shove(plan)
			# The shove can set off a mine under a shoved body (§17), which only
			# ever frees cells — so the lane it cleared is still clear.
			rows = [int(plan["row"])]
		else:
			var side: Dictionary = _side_shove_plan(enemy, col, inst)
			if not side.is_empty():
				_apply_side_shove(side)
				rows = [int(side["row"])]
	if rows.is_empty():
		entry["col"] = offgrid_col()
		# …AND WHEN NOTHING WILL MOVE, IT SHOVES ANYWAY, INTO YOU (§7.3a). Only a
		# fresh spawn, for the same reason only a fresh spawn shoves at all.
		var lane: int = _crash_into_player(entry, col) if shove else -1
		# A WAITING BODY WAITS BESIDE ITS LANE (the owner, Oct 2026). Its `row`,
		# which says nothing while it is off the board, is the lane it will walk
		# into: the lane it just leaned on, or the one it was already waiting by,
		# or the clearest one it fits. The board draws it to the right of that
		# lane, and hovering it lights the squares it wants (BattlefieldView).
		if lane < 0:
			lane = int(entry.get("row", 0)) if waiting and not footprint_at(
				enemy, int(entry.get("row", 0)), col).is_empty() else _queue_lane(enemy, col, inst)
		entry["row"] = lane
		return false
	# Through _move_entry, so walking onto the board pays the ground's tolls like
	# every other way of arriving in a cell (§17): an enemy that spawns onto a
	# mined back column sets it off on the way in.
	_move_entry(entry, int(rows[randi() % rows.size()]), col)
	return true

# The lane a body that cannot get on waits beside: of the lanes its footprint fits
# at the spawn column, the one with the least in the way of its walk to the front
# (`path_blockers`, the ranking _spawn_rows uses), ties at random.
func _queue_lane(enemy: GoalEnemyData, col: int, exclude: int = 0) -> int:
	var best: Array = []
	var best_score := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var taken: Dictionary = occupancy(exclude)
	for row in range(grid_rows()):
		if footprint_at(enemy, row, col).is_empty():
			continue
		var blockers: Dictionary = path_blockers(enemy, row, col, exclude, taken)
		var score := Vector3i(int(blockers["enemies"]), int(blockers["mines"]),
			int(blockers["cells"]))
		if _better_lane(score, best_score):
			best_score = score
			best = [row]
		elif score == best_score:
			best.append(row)
	return int(best[randi() % best.size()]) if not best.is_empty() else 0

# The cells a waiting body wants: its footprint on the spawn column in the lane
# it is waiting beside. Empty for a body on the board.
func queue_target_cells(entry: Dictionary) -> Array:
	if int(entry.get("col", offgrid_col())) <= grid_cols():
		return []
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return []
	return footprint_at(enemy, int(entry.get("row", 0)), spawn_col_for(enemy))

# THE SPAWN SHOVE (§7.3). A body walking onto a back column with no room in any
# lane pushes a lane forward instead of waiting off the board: whatever stands in
# its footprint is shoved one column toward the player, whatever THAT lands on is
# shoved in turn — a chain — and the whole thing repeats until the footprint is
# clear. A body spanning two lanes is shoved as one piece, so it pushes both.
#
# A SPAWNER THAT NEVER ATTACKS IS NOT SHOVED FORWARD (_is_anchored): a lane with
# one in the way cannot be pushed past it, and the newcomer takes another lane,
# a sideways step, or the queue.
#
# Returns the cheapest lane's plan — {"row", "steps": {instance: columns}, "cost"}
# — where cost is the total columns shoved, so "the lane that needs the least
# pushing" wins and ties break randomly. Empty when every lane is packed to the
# front: a shove that would push a body off column 1 is refused, and the spawn
# queues as it always did.
#
# It is PLANNED against a copy of the board and only then applied (_apply_shove),
# because it has to try every lane before it may touch any of them.
func _shove_plan(enemy: GoalEnemyData, col: int, exclude: int = 0) -> Dictionary:
	var best: Array = []
	var best_cost: int = 1 << 30
	# The board's size read once for the whole plan: planning moves nothing, so it
	# cannot change, and reading it per cell was most of the plan's cost on a big
	# pack (see grid_cols; 60–77 ms a plan at 13,015 relics, 2–4 ms read once).
	var cols: int = grid_cols()
	var rows: int = grid_rows()
	var offsets: Array = _footprint_offsets(enemy)
	for row in range(rows):
		if _cells_at(offsets, row, col, cols, rows).is_empty():
			continue          # the newcomer does not fit on the board in this lane
		var plan: Dictionary = _shove_lane(enemy, row, col, exclude, cols, rows)
		if plan.is_empty():
			continue
		var cost: int = int(plan["cost"])
		if cost < best_cost:
			best_cost = cost
			best = [plan]
		elif cost == best_cost:
			best.append(plan)
	if best.is_empty():
		return {}
	return best[randi() % best.size()]

# One lane's shove, simulated: {"row", "steps", "cost"}, or {} when it cannot be
# done. Each pass shoves everything the newcomer's footprint (or a body already
# shoved this pass) overlaps by ONE column; passes repeat until the footprint is
# clear, which is what a 3-wide newcomer needing three columns of room takes.
func _shove_lane(enemy: GoalEnemyData, row: int, col: int, exclude: int,
		cols: int = -1, rows: int = -1) -> Dictionary:
	if cols < 0:
		cols = grid_cols()
	if rows < 0:
		rows = grid_rows()
	var pos: Dictionary = {}        # instance -> front column in the plan
	var lane: Dictionary = {}       # instance -> its row
	var shape: Dictionary = {}      # instance -> its footprint's offsets
	var anchored: Dictionary = {}   # instance -> true for the unshovable spawners
	for e in stack:
		var inst: int = int(e.get("instance", 0))
		var c: int = int(e.get("col", cols + 1))
		if inst == exclude or c > cols:
			continue
		pos[inst] = c
		lane[inst] = int(e.get("row", 0))
		shape[inst] = _footprint_offsets(e.get("enemy"))
		if _is_anchored(e):
			anchored[inst] = true
	var newcomer: Array = _cells_at(_footprint_offsets(enemy), row, col, cols, rows)
	# A blocking unit is a wall a shove cannot move: a lane with one where the
	# newcomer would stand, or where a shoved body would go, cannot be shoved.
	for cell in newcomer:
		if blocks_at(cell):
			return {}
	var steps: Dictionary = {}
	var cost: int = 0
	for _pass in range(cols):
		var taken: Dictionary = {}
		for inst in pos:
			for cell in _cells_at(shape[inst], lane[inst], pos[inst], cols, rows):
				taken[cell] = inst
		var moved: Dictionary = {}
		var frontier: Array = newcomer.duplicate()
		while not frontier.is_empty():
			var cell: Vector2i = frontier.pop_back()
			if not taken.has(cell):
				continue
			var inst: int = int(taken[cell])
			if moved.has(inst):
				continue
			if anchored.has(inst):
				return {}     # a spawner that never attacks holds its ground
			moved[inst] = true
			var cells: Array = _cells_at(shape[inst], lane[inst], pos[inst] - 1, cols, rows)
			if cells.is_empty():
				return {}     # it would be shoved off the front edge: lane is full
			for c in cells:
				if blocks_at(c):
					return {}
			frontier.append_array(cells)
		if moved.is_empty():
			return {"row": row, "steps": steps, "cost": cost}
		for inst in moved:
			pos[inst] = int(pos[inst]) - 1
			steps[inst] = int(steps.get(inst, 0)) + 1
			cost += 1
	return {}

# A body the FORWARD spawn shove may not move: one that spends EVERY turn
# summoning (a `turn: summon_*` op — Nested Spawner, Necromancy) and so never
# attacks. Shoving it forward would only walk a spawner up to the player's face
# for nothing; printing bodies from where it stands is its whole threat. It can
# still be stepped SIDEWAYS (_side_shove_lane), which moves it no closer.
#
# Immobile (`no_move`) and a corpse are NOT anchored: they cannot move by
# themselves, and being shoved is not moving by itself — the same as the Push verb.
func _is_anchored(entry: Dictionary) -> bool:
	for row in entry_ops_at(entry, &"turn"):
		if String((row as Dictionary).get("op", "")).begins_with("summon"):
			return true
	return false

# THE SIDEWAYS SHOVE (§7.3) — what a spawn does when no lane can be pushed
# FORWARD (every one is packed to the front, or held by an anchored body). The
# body standing where the newcomer needs to land steps ONE lane up or down, into
# cells that are free; no chain. Every body in the way has to find such a step,
# and the lane asking the fewest of them to move wins, ties at random.
#
# Returns {"row", "moves": {instance: Vector2i(col, row)}} or {} when no lane can
# be cleared that way — and then the newcomer queues.
func _side_shove_plan(enemy: GoalEnemyData, col: int, exclude: int = 0) -> Dictionary:
	var best: Array = []
	var best_n: int = 1 << 30
	for row in range(grid_rows()):
		var plan: Dictionary = _side_shove_lane(enemy, row, col, exclude)
		if plan.is_empty():
			continue
		var n: int = (plan["moves"] as Dictionary).size()
		if n < best_n:
			best_n = n
			best = [plan]
		elif n == best_n:
			best.append(plan)
	if best.is_empty():
		return {}
	return best[randi() % best.size()]

func _side_shove_lane(enemy: GoalEnemyData, row: int, col: int, exclude: int) -> Dictionary:
	var newcomer: Array = footprint_at(enemy, row, col)
	if newcomer.is_empty():
		return {}
	var taken: Dictionary = occupancy(exclude)
	var blockers: Array = []
	for cell in newcomer:
		if taken.has(cell) and not blockers.has(int(taken[cell])):
			blockers.append(int(taken[cell]))
	# Cells nothing may step into: the newcomer's own, and each blocker's
	# destination once it has one.
	var claimed: Dictionary = {}
	for cell in newcomer:
		claimed[cell] = true
	var moves: Dictionary = {}
	for inst in blockers:
		var entry: Dictionary = entry_for(inst)
		if entry.is_empty():
			return {}
		var e: GoalEnemyData = entry.get("enemy")
		var r: int = int(entry.get("row", 0))
		var c: int = int(entry.get("col", 1))
		var dirs: Array = [-1, 1]
		dirs.shuffle()
		var placed := false
		for dy in dirs:
			if not fits_at(e, r + dy, c, inst):
				continue
			var cells: Array = footprint_at(e, r + dy, c)
			var clash := false
			for cell in cells:
				if claimed.has(cell):
					clash = true
					break
			if clash:
				continue
			for cell in cells:
				claimed[cell] = true
			moves[inst] = Vector2i(c, r + dy)
			placed = true
			break
		if not placed:
			return {}
	return {"row": row, "moves": moves}

# THE SHOVE THAT HITS YOU (§7.3a). A newcomer that could push no lane forward and
# step nobody sideways still shoves: the lane it leans on is packed to the front,
# so the push has nowhere to go but into the player, and the body at the FRONT of
# that chain — the one shoved into you — strikes once for its own damage (the
# owner, Oct 2026; it was every body in the chain for a day). Nobody moves, and
# the newcomer queues as it always did, beside the lane it leaned on — so a packed board is something the player feels on every spawn
# it refuses, rather than a queue growing quietly off the edge.
#
# The lane is the one whose chain is SHORTEST (fewest bodies to swing), ties at
# random, the same "least pushing" rule the forward shove picks by. A lane with a
# spawner that never attacks in its chain cannot be leaned through (_is_anchored:
# it holds its ground). A STUNNED body is shoved along without swinging — and so is
# one that sat this action's turn out stunned and has just worn the stun off
# (`_sat_out_stunned`) — and one whose swing is 0 lands nothing, exactly as on its
# own turn.
#
# Each crash is recorded in `_crashes` for the board to play back (the shove, then
# the hits): see `take_crashes` and BattlefieldView.play_crashes.
var _crashes: Array = []

# Bodies that sat a turn out STUNNED during the action being resolved right now —
# a lost run, or a game handed in — cleared at either end of it. A stun of one
# stack is worn off by the very turn it costs (step c of `_resolve_enemy_turn`),
# and a lost run's spawn lands AFTER that turn: so without this, the body the
# player watched sit the turn out stunned was shoved into them a beat later and
# swung, stun gone. The owner (18 Oct 2026): a stunned enemy cannot attack even
# when it is bumped into you. The turn it lost and the bump are one action.
var _sat_out_stunned: Dictionary = {}

# Every crash since the last call, oldest first, and forget them: the board plays
# each one once.
func take_crashes() -> Array:
	var out: Array = _crashes
	_crashes = []
	return out

func has_crashes() -> bool:
	return not _crashes.is_empty()

# The chain one lane would drive into the player — {"chain": every body it
# shoves, back to front; "front": the ones standing on the front line, which are
# the ones shoved INTO the player} — or {} when that lane does not reach the player (a gap stops it, or it
# runs into an anchored spawner). Read off the board as it stands: bodies the
# newcomer's footprint overlaps, then whatever stands one column in front of each
# of THEM, and so on — the same chain the forward shove would have moved.
func _crash_chain(enemy: GoalEnemyData, row: int, col: int, exclude: int) -> Dictionary:
	var newcomer: Array = footprint_at(enemy, row, col)
	if newcomer.is_empty():
		return {}
	var taken: Dictionary = occupancy(exclude)
	var chain: Array = []
	var front: Array = []
	var frontier: Array = newcomer.duplicate()
	while not frontier.is_empty():
		var cell: Vector2i = frontier.pop_back()
		if not taken.has(cell):
			continue
		var inst: int = int(taken[cell])
		if chain.has(inst):
			continue
		var entry: Dictionary = entry_for(inst)
		if entry.is_empty() or _is_anchored(entry):
			return {}
		chain.append(inst)
		var ahead: Array = footprint_at(entry.get("enemy"), int(entry.get("row", 0)),
			int(entry.get("col", 1)) - 1)
		if ahead.is_empty():
			front.append(inst)   # it stands on the front line: the push lands on you
			continue
		frontier.append_array(ahead)
	if front.is_empty():
		return {}
	chain.sort_custom(func(a, b): return int(entry_for(a).get("col", 1)) > int(entry_for(b).get("col", 1)))
	return {"chain": chain, "front": front}

# Returns the lane it leaned on, or -1 when no lane reaches the player.
func _crash_into_player(entry: Dictionary, col: int) -> int:
	if run_over:
		return -1
	var enemy: GoalEnemyData = entry.get("enemy")
	var inst: int = int(entry.get("instance", 0))
	var best: Array = []
	var best_n: int = 1 << 30
	for row in range(grid_rows()):
		var plan: Dictionary = _crash_chain(enemy, row, col, inst)
		if plan.is_empty():
			continue
		var n: int = (plan["chain"] as Array).size()
		plan["row"] = row
		if n < best_n:
			best_n = n
			best = [plan]
		elif n == best_n:
			best.append(plan)
	if best.is_empty():
		return -1
	var pick: Dictionary = best[randi() % best.size()]
	# ONLY THE BODY SHOVED INTO YOU SWINGS (the owner, Oct 2026): the one on the
	# front line at the end of the chain. The rest are pushed and shown pushed.
	var hits: Array = []
	var scratch: Dictionary = {}
	var total: int = 0
	# Named before anyone swings: a front body can bleed out on its own swing below.
	var names: Dictionary = {}
	for body in pick["front"]:
		var e: Dictionary = entry_for(int(body))
		if e.is_empty():
			continue
		var fg: GoalEnemyData = e.get("enemy")
		names[int(body)] = fg.display_name if fg != null else "a body"
		var row_hit := {"instance": int(body), "damage": 0, "blocked": 0}
		if not is_stunned(e) and not _sat_out_stunned.has(int(body)) and not run_over:
			_reveal(e)
			var hit: Dictionary = _take_hit(enemy_damage(e), scratch)
			row_hit["damage"] = int(hit["damage"])
			row_hit["blocked"] = int(hit["blocked"])
			row_hit["pool"] = String(hit.get("pool", ""))
			total += int(hit["damage"]) - int(hit["blocked"])
			if int(hit["damage"]) > 0:
				player_hit.emit(int(hit["damage"]), int(hit["blocked"]))
				_enemy_hit_you(int(body), hit)
			# A SHOVE INTO YOU IS AN ATTACK (the owner, 6 Dec 2026: "pushes should
			# also count as attacks"). What swinging costs a body on its own turn it
			# costs here, in the same order (§7 steps 6 and 6′): Bleed's roll, the
			# stacks swinging wears, then the ground it swung from — Glass cuts a
			# body shoved into you off it. Not the riders, which a crash never had.
			if not run_over:
				_pay_recoil(e, scratch)
				_wear_statuses(e, &"attack")
				_fire_attack_cells(e)
		else:
			row_hit["stunned"] = true
		hits.append(row_hit)
	_crashes.append({"instance": inst, "row": int(pick["row"]),
		"chain": (pick["chain"] as Array).duplicate(), "hits": hits})
	var who: String = enemy.display_name if enemy != null else "A newcomer"
	var front_names: Array = []
	var stunned_names: Array = []
	for h in hits:
		var fname: String = String(names.get(int(h["instance"]), "a body"))
		if bool(h.get("stunned", false)):
			stunned_names.append(fname)
		else:
			front_names.append(fname)
	var msg: String = "%s had no room and shoved its lane into you" % who
	if not front_names.is_empty():
		msg += ": %s hit you for %d" % [" and ".join(PackedStringArray(front_names)), total]
	if not stunned_names.is_empty():
		msg += "%s %s %s stunned and could not swing" % [
			"," if not front_names.is_empty() else ", but",
			" and ".join(PackedStringArray(stunned_names)),
			"was" if stunned_names.size() == 1 else "were"]
	msg += "."
	GameLog.add(msg, UITheme.DANGER)
	Notifications.notify(msg, UITheme.DANGER)
	return int(pick["row"])

# Carry out a _side_shove_plan through _move_entry, so the ground a shoved body
# steps onto charges it exactly as a Push would (§17). Not a turn.
func _apply_side_shove(plan: Dictionary) -> void:
	var moves: Dictionary = plan.get("moves", {})
	for inst in moves:
		var idx: int = _index_of(int(inst))
		if idx < 0:
			continue
		var to: Vector2i = moves[inst]
		_move_entry(stack[idx], to.y, to.x)

# Carry out a _shove_plan, one column at a time and front-first, each step through
# _move_entry — the same path the Push verb takes — so a body shoved onto a mine
# or into a fire pays for it exactly as a pushed one does (§17). Being shoved is
# not a turn: nothing strikes, and nobody's turn is spent.
func _apply_shove(plan: Dictionary) -> void:
	var steps: Dictionary = plan.get("steps", {})
	var most: int = 0
	for inst in steps:
		most = maxi(most, int(steps[inst]))
	for k in range(1, most + 1):
		var movers: Array = []
		for inst in steps:
			if int(steps[inst]) < k:
				continue
			var idx: int = _index_of(int(inst))
			if idx >= 0:
				movers.append(stack[idx])
		movers.sort_custom(func(a, b): return int(a.get("col", 1)) < int(b.get("col", 1)))
		for entry in movers:
			if _index_of(int(entry.get("instance", 0))) < 0:
				continue      # a mine earlier in this same step took it
			_move_entry(entry, int(entry.get("row", 0)), int(entry.get("col", 1)) - 1)

# Close the grid up by one column. Enemies step forward FRONT-FIRST, so a cell
# freed at the front pulls the whole queue along in the same pass, and each one
# moves only when its entire footprint clears — a big body that can't fit stays
# put and everything stuck behind it stalls with it. Stunned enemies hold
# position. Anything still waiting off-grid then tries to walk on.
func _advance_stack(spent: Dictionary = {}) -> void:
	var movers: Array = stack.filter(func(e): return int(e.get("col", offgrid_col())) <= grid_cols())
	movers.sort_custom(func(a, b): return int(a.get("col", 1)) < int(b.get("col", 1)))
	for entry in movers:
		var inst: int = int(entry.get("instance", 0))
		# ALREADY ACTED THIS TURN (§7.6): it struck, or it spent the turn on an
		# intent. One action per turn, and it has had it.
		if spent.has(inst):
			continue
		# A stunned body neither strikes nor steps (§13.2) — the same `skip_turn`
		# the strike loop asks about, asked again here because a body can be
		# stunned between the two.
		if is_stunned(entry):
			continue
		# IMMOBILE (§7.6) — "cannot Move". A Host is a turret: it never closes, and
		# it is dangerous anyway because it is also Ranged down the whole lane.
		if entry_has_op(entry, &"no_move") or bool(entry.get("corpse", false)):
			continue
		# A body earlier in this same pass may have been taken off the board by
		# something it walked into — a Landmine going off under it, or the blast
		# from one that went off under somebody else (§17). `movers` is a snapshot,
		# so a dead entry is still in it and must not be marched on.
		if _index_of(inst) < 0:
			continue
		# Speed buys EXTRA columns, taken one at a time (§13.4). Walking them
		# singly rather than jumping straight to col - 1 - speed is what keeps a
		# fast enemy honest about the board: it stops at the first column its
		# footprint doesn't fit in, so it queues behind a full front line like
		# everything else instead of teleporting through it.
		for _step in range(1 + enemy_tile_move(entry)):
			var col: int = int(entry.get("col", spawn_col()))
			var row: int = int(entry.get("row", 0))
			if col <= 1:
				break
			if not _walk_one(entry, row, col):
				break
	_admit_offgrid()

# ONE STEP FORWARD for `entry`, and everything §7.6 lets it do to take that step
# when the square in front is not simply free. Returns false when it could not
# move at all, which stops the Speed loop above.
#
# Three answers to a blocked lane, in the order a body tries them:
#   1. walk in, if the cell is clear (what every body has always done);
#   2. TRAMPLE — shove whatever is standing there out of the way and walk in;
#   3. AGILE — slip diagonally into the next lane instead.
# Everything else stops, which is still the common case and still what makes a big
# body a wall.
func _walk_one(entry: Dictionary, row: int, col: int) -> bool:
	var enemy: GoalEnemyData = entry.get("enemy")
	var inst: int = int(entry.get("instance", 0))
	if fits_at(enemy, row, col - 1, inst):
		# The step itself, and whatever the cell it lands in charges for it. A body
		# that doesn't survive the landing stops walking here.
		return _move_entry(entry, row, col - 1)

	# TRAMPLE — "when moving forward, it will push other units to the side or
	# behind it to go forward". It shoves for FREE, unlike the player's Push verb,
	# and it shoves in the same three directions that verb offers: aside into
	# either lane, or back the way it came. A body with nowhere to be shoved to
	# stays, and the trampler stops behind it like anything else.
	if entry_has_op(entry, &"push_through"):
		var shoved: bool = false
		for blocker in _blockers_at(enemy, row, col - 1, inst):
			if _shove_aside(blocker):
				shoved = true
		if shoved and fits_at(enemy, row, col - 1, inst):
			return _move_entry(entry, row, col - 1)

	# AGILE — "can move diagonally if necessary". IF NECESSARY is the whole of it:
	# it walks straight ahead like everything else and only cuts across a lane when
	# straight ahead is blocked, which is what lets the two thieves slip in, take
	# something and slip back out again (§7.6). It is the one exception to §7.3's
	# rule that enemies never change lanes, and it is deliberately the smallest one
	# — a single diagonal, still forward, still one cell.
	if entry_has_op(entry, &"move_diagonal"):
		for dr in _agile_rows(entry):
			if fits_at(enemy, row + dr, col - 1, inst):
				return _move_entry(entry, row + dr, col - 1)

	# A WALL IN THE WAY IS STRUCK (docs/locations-design.md §5). A blocking unit —
	# a poop — stops the step, and the body spends it hitting the thing instead,
	# for EXACTLY WHAT IT WOULD HIT YOU FOR (`enemy_damage`: Strength, Burn's
	# halving, a Fracture, a rift), once per blocking unit its footprint would
	# have walked into. That is how the stack chews through a wall the player left
	# standing, and why a poop is worth breaking yourself before they do (its drop
	# lands either way). A body that would hit for 0 still dents it for 1: a wall
	# nothing can wear down would seal the lane for good.
	var hit: int = maxi(1, enemy_damage(entry))
	var struck: bool = false
	for cell in footprint_at(enemy, row, col - 1):
		if blocks_at(cell):
			damage_unit(cell, hit)
			struck = true
	if struck:
		loop_changed.emit()
	return false

# The two lanes an Agile body will try, nearest-to-the-middle first so it drifts
# toward the open board rather than always favouring one side.
func _agile_rows(entry: Dictionary) -> Array:
	var row: int = int(entry.get("row", 0))
	var middle: float = (grid_rows() - 1) * 0.5
	return [-1, 1] if float(row) > middle else [1, -1]

# Every body whose footprint overlaps where `enemy` wants to stand.
func _blockers_at(enemy: GoalEnemyData, row: int, col: int, exclude: int) -> Array:
	if enemy == null:
		return []
	var wanted: Dictionary = {}
	for off in enemy.footprint_cells():
		wanted[Vector2i(col + int(off.x), row + int(off.y))] = true
	var out: Array = []
	for other in stack:
		if int(other.get("instance", 0)) == exclude:
			continue
		for cell in entry_cells(other):
			if wanted.has(cell):
				out.append(other)
				break
	return out

# Shove one body out of a trampler's way — aside into either lane, or back. Uses
# the same geometry the player's Push verb does (fits_at, then _move_entry, so the
# ground it lands on still charges it), and costs nothing, because a Trample is
# the enemy's own weight and not a charge the player is spending.
func _shove_aside(blocker: Dictionary) -> bool:
	var enemy: GoalEnemyData = blocker.get("enemy")
	var inst: int = int(blocker.get("instance", 0))
	var row: int = int(blocker.get("row", 0))
	var col: int = int(blocker.get("col", spawn_col()))
	for dir in [PUSH_UP, PUSH_DOWN, PUSH_BACK]:
		if fits_at(enemy, row + dir.y, col + dir.x, inst):
			_move_entry(blocker, row + dir.y, col + dir.x)
			return true
	return false

# Walk waiting enemies onto the board, oldest first, as space at the spawn column
# opens up.
func _admit_offgrid() -> void:
	# Over a SNAPSHOT, and re-checking membership each time: walking a body on can
	# set off a mine (§17), and the blast can take other waiting bodies — or this
	# one — off the stack while the loop is still holding them.
	for entry in stack.duplicate():
		if _index_of(int(entry.get("instance", 0))) < 0:
			continue
		# Walking on IS moving, so a body stunned while it was still queued waits out
		# its stun where it stands. The queue behind it is not held up: the loop
		# simply goes on to the next one, and the cell it declined is theirs.
		if is_stunned(entry):
			continue
		if int(entry.get("col", offgrid_col())) > grid_cols():
			_place_on_spawn(entry, false, true)

# ---------------------------------------------------------------------------
# ENEMY ABILITIES (docs/games-first-redesign.md §7.6)
#
# An ability is the second half of what an enemy is. The first half — Health,
# Damage, Size, a goal — says what it is worth and how much board it takes; this
# says what it DOES with a turn, what rides its swing, and what it leaves behind.
#
# THE CATALOGUE IS DATA AND THE BEHAVIOUR IS HERE. data/abilities2.0 owns each
# ability's name, type, argument shape and sentence (AbilityData); this file owns
# what happens. That split is not the usual one in this codebase and it is
# deliberate: an ability reaches into the turn resolver, the mover, the spawner
# and the death path at once, which is more than a per-row effect string can say,
# while its wording is content like every other line of text in the game.
#
# The consequence is that `abilities` sheet + GameLoop2 have to agree, so
# test_enemy_abilities.gd asserts every authored id is one this file implements.
# A row added upstream without an implementation fails the suite rather than
# shipping as a promise on an enemy card that the board never keeps.
#
# EVERY ABILITY IS READ OFF THE ENTRY, never off the enemy resource: an Illusion
# was granted to a body at runtime and a phase-2 boss is a different picture of
# the same sheet row. `entry_abilities` is the one way in.

# Every ability id this file knows how to run. Ordered as the sheet's Type column
# groups them, which is also roughly the order they fire in a turn.
const ABILITY_IDS := [
	# buffs — true from the moment it lands
	&"haste", &"tanky", &"invisibility", &"bolster",
	# resistance
	&"fireproof",
	# intents — spend the whole turn
	&"defensive_stance", &"ritual", &"illusionist", &"melee_ally_buff", &"theft",
	# summoners — spend the turn and never move
	&"necromancy", &"nested_spawner",
	# …and the one that spends only its FIRST turn, and walks like anything else
	# afterwards. It is grouped with the summoners because that is what the sheet
	# calls it, not because it behaves like a wall.
	&"entry_summon",
	# attack
	&"ranged", &"ruthless", &"devour_whole", &"degradation", &"hexer",
	&"infliction", &"lacerator", &"drain",
	# movement
	&"immobile", &"trample", &"agile", &"predatory_scent", &"flying",
	# death
	&"aftermath", &"split", &"undying", &"fading", &"illusion",
	&"restless_remains",
	# transformation — the body becomes its next phase where it stands
	&"transformation_ritual",
]

# EVERY OP THE SHEET MAY AUTHOR, and this list is the contract between the two.
#
# `tools/generate_ability_tres.py` holds the same list as `OPS` and REFUSES to
# write a row naming anything outside it, so an ability cannot ship promising
# something the turn resolver never does. `test_enemy_abilities.gd` checks the
# two agree from this side as well, because a drift either way is invisible on
# the board: the ability simply does nothing, and its card goes on saying it
# does.
#
# THIS IS THE SEAM TO ADD TO. An ability built out of ops that are already here
# is a sheet row and nothing else — no GDScript at all. One that needs a new
# primitive adds the op here with its implementation and to the generator's list,
# which is a much smaller and better-marked surface than "somewhere in the turn
# resolver". Grouped by the trigger each is authored under.
const ABILITY_OPS := [
	# spawn — true from the moment the body lands
	&"gain_status", &"gain_max_health", &"hide", &"set_revives", &"set_fades",
	# intents and summoners — spend the turn
	&"idle", &"summon_brood", &"summon_adjacent", &"summon_lane",
	&"buff_nearest_ally",
	# attack riders — every one needs the hit to LAND
	&"devour", &"destroy_loot", &"add_curse", &"apply_status", &"drain_stat",
	&"steal",
	# death
	&"apply_tile", &"summon_here", &"revive_next_game", &"dies_with_illusionist",
	&"leave_corpse",
	# passives — rules this file QUERIES rather than events it runs
	&"reach", &"strike_through", &"no_move", &"push_through", &"move_diagonal",
	&"immune", &"aura_status", &"flee_when_carrying",
	&"extra_turn_on_unmet_status_goal", &"transform_after",
	# Flying — `ground` tiles and units do nothing to it (_fire_cell_triggers)
	&"flying",
]

# --- reading a body's abilities -------------------------------------------
#
# ALL OF THE PURE READERS ARE `BodyFacts` (docs/performance-backlog.md §1b). They
# answer questions about one body Dictionary and touch nothing on this node, so
# they are static functions in a file of their own; what stays here is a forward
# apiece, because seven other files and the tests already call them off GameLoop2.
# `grant_ability` below is NOT one of them — it looks a body up and rings the
# loop's bell, which is exactly the line between the two halves.

func entry_abilities(entry: Dictionary) -> Array:
	return BodyFacts.entry_abilities(entry)

func entry_ability_row(entry: Dictionary, id: StringName) -> Dictionary:
	return BodyFacts.entry_ability_row(entry, id)

func entry_has_ability(entry: Dictionary, id: StringName) -> bool:
	return BodyFacts.entry_has_ability(entry, id)

func entry_ability_amount(entry: Dictionary, id: StringName, fallback: int = 0) -> int:
	return BodyFacts.entry_ability_amount(entry, id, fallback)

func entry_ability_arg(entry: Dictionary, id: StringName) -> StringName:
	return BodyFacts.entry_ability_arg(entry, id)

# The sheet's Effect column, read off a body — see BodyFacts for what each does.
func entry_ops_at(entry: Dictionary, when: StringName) -> Array:
	return BodyFacts.ops_at(entry, when)

func entry_has_op(entry: Dictionary, op: StringName) -> bool:
	return BodyFacts.has_op(entry, op)

func entry_op_row(entry: Dictionary, op: StringName) -> Dictionary:
	return BodyFacts.op_row(entry, op)

# Hang an ability on a body that was not authored with one — an Illusionist
# handing `illusion` to what it summons is the only user today. Refuses a
# duplicate, so a body cannot end up carrying the same ability twice.
func grant_ability(instance: int, id: StringName, amount: int = 0,
		arg: StringName = &"", text: String = "") -> bool:
	var entry: Dictionary = entry_for(instance)
	if entry.is_empty() or entry_has_ability(entry, id):
		return false
	var rows: Array = entry_abilities(entry).duplicate(true)
	rows.append({"id": id, "amount": amount, "arg": arg, "text": text})
	entry["abilities"] = rows
	# AND WHATEVER IT IS TRUE OF THE BODY RIGHT NOW. Appending the row alone left
	# the five spawn-time abilities implemented at the spawn and nowhere else — a
	# body zapped with the Wand of Invisibility carried the ability and went on
	# being drawn, because nothing spawns twice. See _ability_takes_hold.
	_ability_takes_hold(entry, id)
	loop_changed.emit()
	return true

func entry_has_tag(entry: Dictionary, wanted: StringName) -> bool:
	return BodyFacts.entry_has_tag(entry, wanted)

func entry_tags(entry: Dictionary) -> Array:
	return BodyFacts.entry_tags(entry)

func grant_tag(entry: Dictionary, tag: StringName) -> void:
	BodyFacts.grant_tag(entry, tag)

# --- what a body is, for the screens --------------------------------------

func entry_has_abilities(entry: Dictionary) -> bool:
	return BodyFacts.entry_has_abilities(entry)

func ability_lines(entry: Dictionary) -> Array:
	return BodyFacts.ability_lines(entry)

# --- INVISIBILITY ----------------------------------------------------------
#
# "Spawns invisible to the player and will become visible again when it attacks."
# It is a real body doing everything a body does — it walks, it blocks a lane, it
# takes a bomb aimed at the square it is standing on — and the ONLY thing that is
# different is that the board does not draw it. Its goal is still on the report
# checklist, because you were told what walked on; what you were not told is
# where. Hovering that checklist row lights up nothing, since nothing on the board
# is admitting to being it.
func is_hidden(instance: int) -> bool:
	return bool(entry_for(instance).get("hidden", false))

func entry_hidden(entry: Dictionary) -> bool:
	return BodyFacts.entry_hidden(entry)

# It swung, so it is there. Called from the strike path — every strike, including
# the one it throws at another enemy under Ruthless, because a body eating your
# follower has stopped being a secret either way.
func _reveal(entry: Dictionary) -> void:
	if bool(entry.get("hidden", false)):
		entry["hidden"] = false
		loop_changed.emit()

# --- BOLSTER ---------------------------------------------------------------
#
# "Grants X amount of Y Status to all other Enemies and Bosses until death."
#
# A LIVE AURA, and that is the whole of the design: while a Bishop is standing,
# every other body carries its Dexterity — including bodies that walk on later —
# and the moment the Bishop dies the board loses it at once. So it is derived on
# read rather than handed out as stacks: stacks handed out could not be taken back
# cleanly (a shield the aura paid for may already have been spent, and clawing it
# back would be a rule nobody could see), while a derived aura is exactly as alive
# as the body granting it.
#
# It layers ON TOP of whatever the body owns, through the same effective-stacks
# funnel every other reader uses — so a Bolstered enemy's damage, shield and
# movement all account for it, and its pips draw it, without any of them knowing
# the aura exists.
#
# DERIVED ON READ IS O(n) A BODY, so a whole board read is O(n²): every body's
# statuses ask every other body whether it is a Bolsterer. Nothing at 10 bodies; at
# the 92 a test-bot run reached (5 Dec 2026) it was 14 ms a pass, and one repaint
# of the page reads the board a dozen times over — a quarter of a second for every
# click, and seconds for a pill that changed the pack 18 times. So a READ of the
# whole board (the page's repaint, the checklist's signature) holds the auras for
# its length — `hold_auras` / `release_auras`, nested by a count — and inside it
# the givers are found once. Outside a hold nothing is kept: the turn, a spawn, a
# re-roll and every test still derive it fresh, exactly as before. A board that
# changes size inside a hold is looked at again.
var _aura_holds: int = 0
var _aura_givers: Array = []         # [{instance, id, stacks}] for this hold
var _aura_givers_size: int = -1      # stack.size() when taken; -1 = not taken

func hold_auras() -> void:
	_aura_holds += 1

func release_auras() -> void:
	_aura_holds = maxi(0, _aura_holds - 1)
	if _aura_holds == 0:
		_check_aura_hold()
		_aura_givers = []
		_aura_givers_size = -1

# THE HOLD IS CHECKED AS IT ENDS, in a debug build: the givers it kept are found
# again and compared. A hold is for READS, and the size test catches a body added
# or taken; this catches what it cannot — a body that gained or lost its aura, or
# whose stacks changed, inside the hold with the board the same size. Once per
# hold, so the hold keeps its speed. (A board that changed size since the givers
# were taken is not checked: the next read would have found them again anyway.)
func _check_aura_hold() -> void:
	if not OS.is_debug_build() or _aura_givers_size < 0 or _aura_givers_size != stack.size():
		return
	var now: Array = _aura_givers_now()
	if now != _aura_givers:
		push_error(("[GameLoop2] an aura hold kept the givers %s, but the board now has %s: "
			+ "something changed a body's aura inside a hold, which is meant for reads "
			+ "only (hold_auras).") % [_aura_givers, now])

func _bolster_auras(exclude: int) -> Dictionary:
	var givers: Array
	if _aura_holds > 0 and _aura_givers_size == stack.size():
		givers = _aura_givers
	else:
		givers = _aura_givers_now()
		if _aura_holds > 0:
			_aura_givers = givers
			_aura_givers_size = stack.size()
	var out: Dictionary = {}
	for g in givers:
		if int(g["instance"]) == exclude:
			continue          # "all OTHER enemies" — a Bolsterer never buffs itself
		var id: StringName = g["id"]
		out[id] = int(out.get(id, 0)) + int(g["stacks"])
	return out

# Every body on the board lending an aura, as [{instance, id, stacks}].
func _aura_givers_now() -> Array:
	var givers: Array = []
	for entry in stack:
		# `aura_status Y X` — the status it hands out, and how many stacks of it.
		var row: Dictionary = entry_op_row(entry, &"aura_status")
		if row.is_empty():
			continue
		var args: Array = row.get("args", [])
		if args.size() < 2:
			continue
		var id: StringName = StringName(args[0])
		if id == &"":
			continue
		givers.append({"instance": int(entry.get("instance", 0)), "id": id,
			"stacks": maxi(1, int(args[1]))})
	return givers

# --- FIREPROOF -------------------------------------------------------------

func resists_status(entry: Dictionary, status_id: StringName) -> bool:
	return BodyFacts.resists_status(entry, status_id)

# --- RANGED ----------------------------------------------------------------
#
# "Can Attack from X tiles away." X is the GAP it can shoot across, so Ranged (2)
# strikes from column 3 — two empty columns between it and the player. A body with
# no Ranged has a gap of zero and strikes from column 1, which is the rule §7.3
# always had.
#
# Ranged (N/A) parses to 0, which means UNLIMITED: Psychic Horf and Host fire down
# the whole lane and are dangerous from the moment they spawn. Nothing has to be
# closed with them; they are answered by Push, Stun, a bomb, or their goal.
func strike_range(entry: Dictionary) -> int:
	var row: Dictionary = entry_op_row(entry, &"reach")
	if row.is_empty():
		return 0
	var args: Array = row.get("args", [])
	var gap: int = int(args[0]) if not args.is_empty() else 0
	return grid_cols() if gap <= 0 else gap

# Can this body swing at the player right now? Its leading edge within its reach
# of the front column, and standing on the board at all.
func can_strike(entry: Dictionary) -> bool:
	if int(entry.get("col", offgrid_col())) > grid_cols():
		return false
	# A CORPSE DOES NOT SWING. It is lying on the square it fell on waiting for the
	# game to end, and the whole point of the thing is that it is a body you may
	# either finish off or walk past — a corpse that still hit you would be Undying
	# with extra steps (see `_leave_corpse`).
	if bool(entry.get("corpse", false)):
		return false
	return _front_col(entry) <= 1 + strike_range(entry)

# The blocking units a shot from `entry` hits instead of the player: in each row
# its footprint stands in, the first one between its leading edge and the
# player's side (the nearest to the body). Empty for a body swinging from column
# 1, which has nothing in front of it, or a lane with no wall in it.
func _shot_blocked_by(entry: Dictionary) -> Array:
	var front: int = _front_col(entry)
	if front <= 1 or front > grid_cols():
		return []
	var rows: Dictionary = {}
	for cell in entry_cells(entry):
		rows[int(cell.y)] = true
	var out: Array = []
	for row in rows:
		for col in range(front - 1, 0, -1):
			var cell := Vector2i(col, int(row))
			if blocks_at(cell):
				out.append(cell)
				break
	return out

# THE SAME QUESTION AS `can_strike`, SOLVED FOR TURNS: how many of them before
# this body's leading edge is within its own reach of the front column. 0 when it
# can swing now, -1 when it never closes from where it stands (off the grid, or
# `immobile` — a turret is dangerous where it is or not at all).
#
# It lives here rather than in the caller because it is `can_strike`'s inequality
# rearranged, and the two must not drift: a body reaches you when
# `_front_col <= 1 + strike_range`, so it is short by `_front_col - 1 -
# strike_range` columns and closes `1 + tile_move` of them a turn (§13.4). Written
# anywhere else it would have to reach for `_front_col`, and the next change to
# how a footprint's leading edge is measured would fix one of them and not the
# other.
#
# A FLOOR, NOT A SCHEDULE. Everything the board can do to this number makes the
# wait longer — a blocked lane stalls a body short of where this says it will be
# (`_walk_one`), an ability can spend its turn on something other than walking
# (§7.6), a stun costs it the step. Nothing makes it shorter for a body already
# counted. The OBS overlay is the caller and words it as "at least".
func turns_until_strike(entry: Dictionary) -> int:
	if int(entry.get("col", offgrid_col())) > grid_cols():
		return -1
	var short: int = _front_col(entry) - 1 - strike_range(entry)
	if short <= 0:
		return 0
	if entry_has_op(entry, &"no_move") or bool(entry.get("corpse", false)):
		return -1
	return int(ceil(float(short) / float(1 + enemy_tile_move(entry))))

# --- summoning -------------------------------------------------------------
#
# Every ability that puts a body on the board comes through here, so a summoned
# enemy is minted exactly like one the player walked into: a fresh instance, the
# spawn statuses the inventory hands out, and its own abilities applied.
#
# A SUMMONED BODY IS AN ORDINARY BODY. It carries a goal, and clearing that goal
# pays its loot, its gold and its chest point like anything else. That is a real
# cost on the summoners — a Carcass left alone is a fly a turn — and a real
# opportunity, which is the trade the player is being offered: the spawner is
# printing threats AND rewards, and which of those it is depends entirely on
# whether you are keeping up with the goals.
#
# `at` places it on a chosen cell (a spawner drops its brood in the row in front
# of it); OFF_FIELD lets it walk on the ordinary way, back column and clearest
# lane. Returns the new instance, or 0 when there was nothing to spawn.
func summon(enemy: GoalEnemyData, at: Vector2i = OFF_FIELD) -> int:
	if enemy == null or run_over:
		return 0
	var inst: int = _next_instance
	_next_instance += 1
	_add_to_grid(inst, enemy, effective_health(enemy), _spawn_statuses(), true,
		at == OFF_FIELD)
	if at != OFF_FIELD:
		var entry: Dictionary = entry_for(inst)
		if not entry.is_empty() and fits_at(enemy, at.y, at.x, inst):
			_move_entry(entry, at.y, at.x)
	return inst

# Roll one enemy out of the pool an ability's `Enemy Type` argument names. Four
# spellings, and the prefix is what tells them apart (see the generator):
#   tag:slime     anything carrying that tag, at the summoner's tier or below
#   tier:medium   anything at that tier
#   tier:         anything at the SUMMONER's tier
#   enemy:spider  that one enemy, by name
#   self          another copy of the summoner
# An empty selector rolls the summoner's own type and tier, which is what a bare
# summoner ability should mean.
#
# `without` leaves out every enemy carrying that ability — a Split's pieces are
# rolled `without` split — and a named enemy or `self` that carries it is no
# roll at all (null).
func roll_ability_enemy(selector: StringName, source: GoalEnemyData,
		without: StringName = &"") -> GoalEnemyData:
	var sel: String = String(selector)
	var tier: int = source.tier_index() if source != null else 0
	if sel == "self" or sel.begins_with("enemy:"):
		var named: GoalEnemyData = source if sel == "self" \
			else Data.get_goal_enemy_any(StringName(sel.substr(6)))
		if named != null and without != &"" and named.ability_ids().has(without):
			return null
		return named
	if sel.begins_with("tag:"):
		return roll_conjured_enemy(tier, StringName(sel.substr(4)), without)
	if sel.begins_with("tier:"):
		var name: String = sel.substr(5)
		if name != "":
			tier = RunDifficulty.tier_from_name(name)
		return roll_conjured_enemy(tier, &"", without)
	return roll_enemy(source.game_type if source != null else &"", tier, without)

# The cell a spawner drops a body into: the row in front of it, in its own lane.
# OFF_FIELD when there is no such cell (it is already at the front) or something
# is standing in it — "if there is space" is the sheet's own wording, and a
# spawner with no space simply does not spawn this turn.
func _brood_cell(entry: Dictionary, enemy: GoalEnemyData) -> Vector2i:
	var col: int = int(entry.get("col", offgrid_col())) - 1
	var row: int = int(entry.get("row", 0))
	if col < 1 or col > grid_cols():
		return OFF_FIELD
	if not fits_at(enemy, row, col, 0):
		return OFF_FIELD
	return Vector2i(col, row)

# --- INTENTS: what a body does INSTEAD of stepping and swinging ------------
#
# An intent spends the WHOLE turn — one action per turn is the rule §7.4 is built
# on, so a body that rituals does not also walk, and a spawner that spawns does
# not also close. Returns true when the turn was spent, which is what keeps the
# striker and the mover below from acting on the same body twice.
#
# `taken` is how many turns this body had already acted on BEFORE this one, so
# "on its first turn" has an answer that survives a save, a reload and a lost run.
# Passed in rather than read off the entry, because the caller has already counted
# this turn by the time it asks.
func _take_intent(entry: Dictionary, res: Dictionary, taken: int) -> bool:
	var inst: int = int(entry.get("instance", 0))

	# THEFT'S GETAWAY (§7.6). A thief that has something is not interested in you
	# any more: it turns round and runs for the back edge, and off the board it
	# goes with the haul. This is checked before every other intent because it
	# overrides them — a fleeing body has stopped doing whatever it was for.
	if bool(entry.get("fleeing", false)):
		_flee(entry, res)
		return true

	# A CORPSE INTENDS NOTHING. It keeps its ability list so that the body which
	# gets back up is the body that went down (see `_leave_corpse`) — which means
	# a felled Illusionist would otherwise go on summoning from the floor.
	if bool(entry.get("corpse", false)):
		return false

	# THE INTENTS, off the sheet. `first_turn:` ops are offered only while the body
	# has taken none (`taken == 0`) and `turn:` ops on every turn, which is exactly
	# the distinction the two triggers were named for.
	#
	# RETURNING TRUE MEANS THE TURN IS SPENT. Most intents do — that is what makes
	# them intents — but Ritual's `turn: gain_status strength 1` and a Melee Ally
	# Buff with nobody to walk to deliberately do not, so each op below says so for
	# itself rather than the loop assuming it.
	for entry_op in entry_ops_at(entry, &"first_turn"):
		if taken != 0:
			break                  # the whole trigger is about the first turn only
		var spec: Dictionary = entry_op
		if _run_intent_op(entry, res, inst, StringName(spec.get("id", &"")),
				StringName(spec.get("op", &"")), spec.get("args", [])):
			return true
	for entry_op2 in entry_ops_at(entry, &"turn"):
		var spec2: Dictionary = entry_op2
		if _run_intent_op(entry, res, inst, StringName(spec2.get("id", &"")),
				StringName(spec2.get("op", &"")), spec2.get("args", [])):
			return true

	return false

# ONE INTENT OP. Returns whether it SPENT the body's turn.
func _run_intent_op(entry: Dictionary, res: Dictionary, inst: int,
		aid: StringName, op: StringName, args: Array) -> bool:
	match op:
		&"gain_status":
			# Two abilities share this op and they are not the same rule, which is
			# the trigger's doing rather than the op's: Defensive Stance authors it
			# under `first_turn` and spends the turn standing still, while Ritual
			# authors `first_turn: idle` and then `turn: gain_status strength 1`, so
			# its +1 rides a turn it also walks or swings on.
			#
			# THAT SECOND READING IS THE LOAD-BEARING ONE. Every turn spent stacking
			# would make the Strength pointless, because a body that never attacks
			# never spends it — what the ability is FOR is a swing that gets worse
			# the longer you leave it, and that needs the swing.
			#
			# `free` is how the sheet says which of the two it means. Without it the
			# gain COSTS the turn, because that is what an intent is; Ritual's `turn:
			# gain_status strength 1 free` is the one row that wants the other.
			if args.size() >= 2:
				_add_status_to(entry, StringName(args[0]), maxi(1, int(args[1])))
			_note(res, "intents", {"instance": inst, "ability": aid})
			return not args.has("free")
		&"idle":
			# Spend the turn on nothing at all. Ritual's opening beat: the cost is
			# paid up front and the payout starts on the turn after.
			_note(res, "intents", {"instance": inst, "ability": aid})
			return true
		&"summon_brood":
			# ILLUSIONIST — "will spend its first turn Summoning X of Y Enemies and
			# gives the Illusion Ability to Enemies Summoned". The copies are
			# ordinary bodies with ordinary goals and ordinary payouts; what they
			# are not is permanent.
			_summon_illusions(entry, res)
			return true
		&"summon_adjacent":
			# ENTRY SUMMON — the Illusionist's shape (a one-turn intent) with the
			# spawners' payload, and it is neither of them: a Nested Spawner is a
			# wall that prints bodies forever, and this one pays its whole cost up
			# front and then walks at you like anything else. What it buys is the
			# ESCORT — a Gatekeeper is a body you have to reach through the
			# skeletons it opened with.
			#
			# NOT §7.5's escort, which §19.4 retired: that one was the second body
			# an ordinary game stood up, and it is a number on the node now
			# (_spawn_second_body). This is an authored ABILITY of one enemy, and
			# it is the only thing in this file still called an escort.
			#
			# ADJACENT, not the row in front: `_brood_cell` is the spawners' single
			# square and this one is authored to scatter, so a full lane in front of
			# it does not stop it dead the way it stops a Nested Spawner.
			_summon_escort(entry, res)
			return true
		&"summon_lane":
			# NECROMANCY and NESTED SPAWNER — "will not move, but each turn will
			# Summon…". Never anything else, ever: these two are walls that print
			# bodies, and the whole reason they are worth walking up to is that they
			# cannot walk to you. `defeated` in the first argument is Necromancy's
			# pool — bodies this game has already put down — and anything else is an
			# ordinary selector.
			if not args.is_empty() and StringName(args[1] if args.size() > 1 else &"") == &"defeated":
				_raise_dead(entry, res)
			else:
				_spawn_brood(entry, res)
			return true
		&"buff_nearest_ally":
			# MELEE ALLY BUFF — "if there is an Enemy present, this Enemy will use
			# its turn and movement to move towards the nearest Enemy and if in
			# contact, will [give] X of Y Status to them". Alone on the board it has
			# nothing to do, so it falls through and behaves like an ordinary body.
			return _buff_nearest_ally(entry, res)
	return false

# A thief runs RIGHT — away from the player, toward the back edge — and vanishes
# with everything it stole the moment it steps off. It is not defeated and pays
# nothing; it got away, which is the price of having let it touch you.
func _flee(entry: Dictionary, res: Dictionary) -> void:
	var inst: int = int(entry.get("instance", 0))
	var col: int = int(entry.get("col", spawn_col()))
	var enemy: GoalEnemyData = entry.get("enemy")
	var row: int = int(entry.get("row", 0))
	# Past the rightmost column its footprint can stand in = off the board.
	if col + 1 > spawn_col_for(enemy):
		_note(res, "escapes", {"instance": inst, "enemy": enemy,
			"stolen": (entry.get("stolen", []) as Array).duplicate(true)})
		var idx: int = _index_of(inst)
		if idx >= 0:
			_take_off_board(idx)
		_admit_offgrid()
		return
	if fits_at(enemy, row, col + 1, inst):
		_move_entry(entry, row, col + 1)
		return
	# Boxed in behind — an Agile thief slips a lane to get round it (§7.6), which
	# is exactly what the ability was given to the two thieves for.
	for dr in _agile_rows(entry):
		if fits_at(enemy, row + dr, col + 1, inst):
			_move_entry(entry, row + dr, col + 1)
			return

# Illusionist's first turn. Every copy is granted `illusion`, which is what ties
# it to this body: kill the Illusionist and the copies go with it.
func _summon_illusions(entry: Dictionary, res: Dictionary) -> void:
	var inst: int = int(entry.get("instance", 0))
	var source: GoalEnemyData = entry.get("enemy")
	var selector: StringName = entry_ability_arg(entry, &"illusionist")
	var made: Array = []
	for _i in range(maxi(1, entry_ability_amount(entry, &"illusionist", 1))):
		var copy: GoalEnemyData = roll_ability_enemy(selector, source)
		if copy == null:
			continue
		var born: int = summon(copy, _brood_cell(entry, copy))
		if born <= 0:
			continue
		grant_ability(born, &"illusion")
		var made_entry: Dictionary = entry_for(born)
		if not made_entry.is_empty():
			made_entry["illusionist"] = inst
			# AN ILLUSION CANNOT CONJURE ILLUSIONS. `Illusionist (N, Self)` is a legal
			# way to author "it copies itself", and every copy would then spend ITS
			# first turn making copies — a board that doubles every turn from one
			# enemy. The copy keeps everything else it is; it just cannot do this.
			var rows: Array = []
			for a in entry_abilities(made_entry):
				if StringName(a.get("id", &"")) != &"illusionist":
					rows.append(a)
			made_entry["abilities"] = rows
		made.append(born)
	_note(res, "intents", {"instance": inst, "ability": &"illusionist",
		"summoned": made})

# Necromancy's turn: X bodies out of THIS RUN'S GRAVEYARD, raised in the row in
# front of it, each granted the `undead` tag. An empty graveyard is an idle turn —
# nothing has died yet, so there is nothing to raise, and inventing a body would
# make a Morana on turn one indistinguishable from a Nested Spawner.
func _raise_dead(entry: Dictionary, res: Dictionary) -> void:
	var inst: int = int(entry.get("instance", 0))
	var made: Array = []
	for _i in range(maxi(1, entry_ability_amount(entry, &"necromancy", 1))):
		if graveyard.is_empty():
			break
		var dead: GoalEnemyData = graveyard[randi() % graveyard.size()].get("enemy")
		if dead == null:
			continue
		var at: Vector2i = _brood_cell(entry, dead)
		if at == OFF_FIELD:
			break              # "if there is space", and there isn't
		var born: int = summon(dead, at)
		if born <= 0:
			continue
		var raised: Dictionary = entry_for(born)
		if not raised.is_empty():
			grant_tag(raised, &"undead")
		made.append(born)
	_note(res, "intents", {"instance": inst, "ability": &"necromancy",
		"summoned": made})

# Nested Spawner's turn: X of the authored type, in the row in front of it.
func _spawn_brood(entry: Dictionary, res: Dictionary) -> void:
	var inst: int = int(entry.get("instance", 0))
	var source: GoalEnemyData = entry.get("enemy")
	var selector: StringName = entry_ability_arg(entry, &"nested_spawner")
	var made: Array = []
	for _i in range(maxi(1, entry_ability_amount(entry, &"nested_spawner", 1))):
		var brood: GoalEnemyData = roll_ability_enemy(selector, source)
		if brood == null:
			continue
		var at: Vector2i = _brood_cell(entry, brood)
		if at == OFF_FIELD:
			break
		var born: int = summon(brood, at)
		if born > 0:
			made.append(born)
	_note(res, "intents", {"instance": inst, "ability": &"nested_spawner",
		"summoned": made})

# THE CELLS AROUND A BODY that `enemy` could be laid in — the eight neighbours of
# every square of its own footprint, minus its own squares and anything that does
# not FIT (§7.3: a two-cell body needs two cells, and "adjacent" is about where its
# leading square goes). Board order rather than ring order, so a list of candidates
# is the same list every time and only the pick is random.
func _adjacent_cells(entry: Dictionary, enemy: GoalEnemyData) -> Array:
	var mine: Dictionary = {}
	for cell in entry_cells(entry):
		mine[cell] = true
	if mine.is_empty():
		return []
	var seen: Dictionary = {}
	var out: Array = []
	for cell in mine.keys():
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var at := Vector2i(int(cell.x) + dx, int(cell.y) + dy)
				if mine.has(at) or seen.has(at):
					continue
				seen[at] = true
				if at.x < 1 or at.x > grid_cols() or at.y < 0 or at.y >= grid_rows():
					continue
				if not fits_at(enemy, at.y, at.x, 0):
					continue
				out.append(at)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.x != b.x else a.y < b.y)
	return out

# Entry Summon's one turn: X of the authored type, each on a random free square
# next to the summoner.
#
# THE SQUARE IS ROLLED PER BODY and re-rolled from the board as it stands, not
# picked once and counted off — the first summoned body takes a cell, and the next has
# to be laid somewhere that is still free. A body with nowhere left to go is
# simply not laid, exactly as a spawner with no room lays nothing; that is the
# authored "if there is space" applied to a ring instead of to a single square.
func _summon_escort(entry: Dictionary, res: Dictionary) -> void:
	var inst: int = int(entry.get("instance", 0))
	var source: GoalEnemyData = entry.get("enemy")
	var selector: StringName = entry_ability_arg(entry, &"entry_summon")
	var made: Array = []
	for _i in range(maxi(1, entry_ability_amount(entry, &"entry_summon", 1))):
		var escort: GoalEnemyData = roll_ability_enemy(selector, source)
		if escort == null:
			continue
		# Re-read the entry: a body laid last time round moved the occupancy this
		# is asking about, and `entry` is a copy of the summoner rather than the
		# board.
		var spots: Array = _adjacent_cells(entry_for(inst), escort)
		if spots.is_empty():
			break
		var born: int = summon(escort, spots[randi() % spots.size()])
		if born > 0:
			made.append(born)
	_note(res, "intents", {"instance": inst, "ability": &"entry_summon",
		"summoned": made})

# Melee Ally Buff: walk toward the nearest other body and, standing next to it,
# hand it the status. Returns false when there is nobody to walk to, so the body
# falls back to behaving normally rather than standing still forever.
func _buff_nearest_ally(entry: Dictionary, res: Dictionary) -> bool:
	var inst: int = int(entry.get("instance", 0))
	var target: Dictionary = _nearest_body(entry)
	if target.is_empty():
		return false
	var status: StringName = entry_ability_arg(entry, &"melee_ally_buff")
	var stacks: int = maxi(1, entry_ability_amount(entry, &"melee_ally_buff", 1))
	if _adjacent(entry, target):
		if status != &"" and Data.get_status(status) != null:
			_add_status_to(target, status, stacks)
		_note(res, "intents", {"instance": inst, "ability": &"melee_ally_buff",
			"target": int(target.get("instance", 0)), "status": status})
		return true
	# Not in contact yet: spend the turn closing on it, one cell, preferring the
	# axis it is furthest away on so it actually arrives.
	_step_toward(entry, target)
	_note(res, "intents", {"instance": inst, "ability": &"melee_ally_buff",
		"target": int(target.get("instance", 0))})
	return true

# The nearest OTHER body on the board, by grid distance between footprints.
func _nearest_body(entry: Dictionary) -> Dictionary:
	var inst: int = int(entry.get("instance", 0))
	var best: Dictionary = {}
	var best_d: int = 1 << 30
	for other in stack:
		if int(other.get("instance", 0)) == inst:
			continue
		if int(other.get("col", offgrid_col())) > grid_cols():
			continue
		var d: int = _body_distance(entry, other)
		if d < best_d:
			best_d = d
			best = other
	return best

# Manhattan distance between the two closest cells of two bodies.
func _body_distance(a: Dictionary, b: Dictionary) -> int:
	var best: int = 1 << 30
	for ca in entry_cells(a):
		for cb in entry_cells(b):
			best = mini(best, absi(ca.x - cb.x) + absi(ca.y - cb.y))
	return best

func _adjacent(a: Dictionary, b: Dictionary) -> bool:
	return _body_distance(a, b) <= 1

# One cell toward `target`, on whichever axis the gap is bigger. Falls back to the
# other axis when the first is blocked, so a body does not jam itself against a
# wall it could have walked round.
func _step_toward(entry: Dictionary, target: Dictionary) -> bool:
	var col: int = int(entry.get("col", spawn_col()))
	var row: int = int(entry.get("row", 0))
	var dx: int = signi(int(target.get("col", col)) - col)
	var dy: int = signi(int(target.get("row", row)) - row)
	var enemy: GoalEnemyData = entry.get("enemy")
	var inst: int = int(entry.get("instance", 0))
	var tries: Array = []
	if absi(int(target.get("col", col)) - col) >= absi(int(target.get("row", row)) - row):
		tries = [Vector2i(dx, 0), Vector2i(0, dy)]
	else:
		tries = [Vector2i(0, dy), Vector2i(dx, 0)]
	for d in tries:
		if d == Vector2i.ZERO:
			continue
		if fits_at(enemy, row + d.y, col + d.x, inst):
			_move_entry(entry, row + d.y, col + d.x)
			return true
	return false

# --- RUTHLESS: swinging at your own followers ------------------------------
#
# "Will attack enemies in front of it to make space to hit the player." So it only
# does it when it CANNOT reach you — a Ruthless body with a clear line swings at
# the player like anything else. What it hits is whatever is standing in the cells
# directly in front of its own footprint, and it hits for its ordinary damage.
#
# A BODY KILLED THIS WAY PAYS NOTHING (the same rule as a bomb, §4): no loot, no
# gold, no chest point. The stack getting eaten is a mercy — the goal comes off
# your checklist and you did not do it — and paying for it would make a Ruthless
# boss the best farm in the run.
func _ruthless_strike(entry: Dictionary, res: Dictionary) -> bool:
	var inst: int = int(entry.get("instance", 0))
	var victim: Dictionary = _body_in_front_of(entry)
	if victim.is_empty():
		return false
	_reveal(entry)
	var vinst: int = int(victim.get("instance", 0))
	var eaten: bool = entry_has_ability(entry, &"devour_whole")
	var idx: int = _index_of(vinst)
	var fell: Vector2i = _drop_cell_of(victim)
	var killed: bool = false
	if idx >= 0:
		# DEVOUR WHOLE takes it off the board outright — no damage roll, no shield,
		# no Health left over. That is what "the target is eaten and dies" says, and
		# it is why the two abilities are authored together on the two bodies that
		# have them: Ruthless clears the lane, Devour Whole makes the clearing total.
		if eaten:
			_take_off_board(idx)
			_body_died(victim, fell)
			killed = true
		else:
			# _damage_enemy fires the death hook itself, so this branch must not.
			killed = _damage_enemy(idx, enemy_damage(entry))
	_note(res, "attacks", {"instance": inst, "target": vinst,
		"ruthless": true, "devoured": eaten, "killed": killed})
	if killed:
		_admit_offgrid()
	return true

# The body standing in the cells immediately in front of this one, or {}.
func _body_in_front_of(entry: Dictionary) -> Dictionary:
	var wanted: Dictionary = {}
	for cell in entry_cells(entry):
		wanted[Vector2i(cell.x - 1, cell.y)] = true
	var inst: int = int(entry.get("instance", 0))
	for other in stack:
		if int(other.get("instance", 0)) == inst:
			continue
		for cell in entry_cells(other):
			if wanted.has(cell):
				return other
	return {}

# --- attack riders ---------------------------------------------------------
#
# Everything that hangs off a swing that LANDS. All of them are worded "when this
# Enemy attacks and deals damage" in the sheet, and that wording is the rule: a
# swing a shield ate fires nothing at all. AbilityData.needs_damage reads it off
# the sentence rather than listing ids, so the next rider gets the behaviour its
# own description promises.
#
# `hit` is what _take_hit handed back: `blocked` > 0 means a shield stopped the
# whole instance, so nothing here runs.
func _attack_riders(entry: Dictionary, hit: Dictionary, res: Dictionary) -> void:
	if int(hit.get("blocked", 0)) > 0 or int(hit.get("damage", 0)) <= 0:
		return
	var inst: int = int(entry.get("instance", 0))
	var fired: Array = []

	# THE RIDERS, IN THE ORDER THE BODY'S OWN ABILITY LIST WRITES THEM. Each is an
	# op the sheet authored under `hit:`, so a new rider is a sheet row wherever
	# the op already exists — "hit: apply_status burn 2" needs nothing here.
	#
	# `fired` still records the ABILITY's id rather than the op's, because that is
	# what the board's log and the replay name to the player: they say a Hexer
	# cursed you, not that an `add_curse` ran.
	for entry_op in entry_ops_at(entry, &"hit"):
		var spec: Dictionary = entry_op
		var aid: StringName = StringName(spec.get("id", &""))
		var args: Array = spec.get("args", [])
		match StringName(spec.get("op", &"")):
			&"devour":
				# DEVOUR WHOLE — "the target is eaten and dies, including the
				# player". A shield is the answer and the only answer: stop the
				# instance and you are not eaten. Past one, no amount of Health
				# matters — and nothing after it can fire, because the run is over.
				fired.append(aid)
				res["devoured"] = true
				GameState.hp = 0
				if not run_over:
					_finish_run(false)
				_note(res, "riders", {"instance": inst, "fired": fired})
				return
			&"apply_status":
				# X stacks of a status onto the player.
				if args.size() >= 2:
					var status: StringName = StringName(args[0])
					var stacks: int = maxi(1, int(args[1]))
					if status != &"" and Data.get_status(status) != null:
						GameState.apply_status(status, stacks)
						fired.append(aid)
			&"add_curse":
				# CURSE CARDS (docs/loot-passives.md §18), each placed in the pack on
				# the loot modal. Hexer deals X RANDOM ones, preferring curses the
				# pack has not got; Lacerator names one and STACKS it, because it is
				# one named curse and cutting you twice is cutting you twice.
				# `random` is the spelling that means the spread, and anything else
				# is an id.
				if args.size() >= 2:
					var which: StringName = StringName(args[0])
					var count: int = maxi(1, int(args[1]))
					if which == &"random":
						if _deal_curses(count) > 0:
							fired.append(aid)
					elif GameState.add_curse_card(which):
						fired.append(aid)
			&"destroy_loot":
				var burned: int = _destroy_loot(maxi(1, int(args[0]) if not args.is_empty() else 1))
				if burned > 0:
					fired.append(aid)
					res["loot_destroyed"] = int(res.get("loot_destroyed", 0)) + burned
			&"drain_stat":
				# Take X off one of the player's own numbers, permanently.
				if args.size() >= 2:
					var stat: StringName = StringName(args[0])
					var took: int = _drain_stat(stat, maxi(1, int(args[1])))
					if took > 0:
						fired.append(aid)
						res["drained"] = {"stat": stat, "amount": took}
			&"steal":
				# Take X of the named goods and RUN — `_steal` reads the body's own
				# Theft row for both, and sets the fleeing flag that the mover then
				# sees through the `flee_when_carrying` passive.
				if _steal(entry, res):
					fired.append(aid)

	if not fired.is_empty():
		_note(res, "riders", {"instance": inst, "fired": fired})

# X random curse cards, preferring ones the pack is not already carrying. Returns
# how many landed.
#
# FRESH FIRST, then anything. A Hexer reaches for a curse you have not got — but
# the catalogue is three rows deep, and a rule that ONLY dealt fresh ones would
# make the ability fizzle to nothing a few curses into a run, which is exactly
# when a Corrupt Heart is swinging at you.
func _deal_curses(count: int) -> int:
	var fresh: Array = []
	var all: Array = []
	for c in Data.all_curse_cards():
		var cd: CardData = c
		# Only the curses the sheet tags `random` are in a random deal (Tag column).
		if cd == null or not cd.is_random_curse():
			continue
		all.append(cd.id)
		if not GameState.has_curse_card(cd.id):
			fresh.append(cd.id)
	var dealt: int = 0
	while dealt < count:
		var pool: Array = fresh if not fresh.is_empty() else all
		if pool.is_empty():
			break
		var pick: int = randi() % pool.size()
		if GameState.add_curse_card(pool[pick]):
			dealt += 1
		pool.remove_at(pick)
	return dealt

# Destroy `count` random pieces of the player's carried loot. Destroyed, not
# dropped: Degradation is the Rust Monster eating your scrolls, and there is
# nothing to pick back up.
func _destroy_loot(count: int) -> int:
	var gone: int = 0
	for _i in range(count):
		# Only what CAN be destroyed: a curse that cannot be (Curse of the Bell) is
		# not on the menu (docs/loot-passives.md §18).
		var can: Array = []
		for i in range(GameState.loot_items.size()):
			if GameState.can_destroy(GameState.loot_items[i]):
				can.append(i)
		if can.is_empty():
			break
		# Destroyed, which is binned (GameState.destroy_loot_at): Exhume can bring it
		# back, and a card burned this way pays Trading Card.
		GameState.destroy_loot_at(int(can[randi() % can.size()]))
		gone += 1
	return gone

# --- DRAIN -----------------------------------------------------------------
#
# "When this Enemy attacks and deals damage, decrease by X the player's Y (Max
# Health, Luck, Scramble, Bash, Dash, Transmute)."
#
# The one rider on the list that takes something the run cannot get back by
# killing the body that took it. A thief holds its haul and gives it up when it
# dies; Degradation burns loot, which the next chest replaces. Drain takes a POINT
# — and a point of Max Health or of Bash is the run's floor moving, permanently.
# That is what the ability is worth and why the sheet has it on one enemy.
#
# NOTHING GOES BELOW ZERO, and Max Health never goes below 1: the run is lost by
# the player's Health reaching 0, not by their ceiling doing it, and a body that
# could drain a run to a max of 0 would be killing the player with a rule that is
# not the death rule. What is actually taken is returned, so a stat already at the
# floor reports 0 and the rider does not claim to have fired — the same contract
# `_destroy_loot` and `_steal` keep.
func _drain_stat(stat: StringName, amount: int) -> int:
	if amount <= 0:
		return 0
	match String(stat):
		"max_health":
			# Through `set_max_hp`, which is what clamps current Health to the new
			# ceiling and tells Stats the pool moved — a bare write to `max_hp` would
			# leave a player standing on more Health than they have room for.
			# Down to 0, not 1: a run at 0 Max Health lives on its Shields and ends
			# when they are gone (GameState.out_of_health, the owner, 21 Nov 2026).
			var before: int = GameState.max_hp
			GameState.set_max_hp(maxi(0, before - amount))
			return before - GameState.max_hp
		"luck", "scramble", "bash", "dash", "transmute":
			# `verb_value` reads through the same field map `grant_run_stat` writes
			# through, so "dash" finds `dash_charges` and the two cannot disagree
			# about where a verb lives.
			var have: int = GameState.verb_value(String(stat))
			var take: int = mini(maxi(0, have), amount)
			if take > 0:
				GameState.grant_run_stat(String(stat), -take)
			return take
	push_warning("GameLoop2: Drain names no stat this run has ('%s')" % stat)
	return 0

# --- THEFT -----------------------------------------------------------------
#
# "While attacking, it will steal X amount of Y (Gold, Items, Loot) until defeated
# in which it will drop stolen goods on the battlefield, and then will start
# moving to the right and if they reach the last column they disappear."
#
# Three kinds of goods and one rule for all of them: what it takes is REAL — gold
# leaves the purse, a relic leaves the inventory and stops working, a scroll
# leaves the pack — and it is held on the thief until either you kill it (the haul
# lands on the square it fell in, yours again) or it reaches the back edge and
# takes it out of the run.
#
# That is what makes a thief a decision rather than a damage source: the swing is
# incidental, and the clock starts the moment it lands one.
func _steal(entry: Dictionary, res: Dictionary) -> bool:
	var kind: String = String(entry_ability_arg(entry, &"theft"))
	var count: int = maxi(1, entry_ability_amount(entry, &"theft", 1))
	var haul: Array = entry.get("stolen", [])
	var took: Array = []
	match kind:
		"gold":
			var coins: int = mini(count, GameState.gold)
			if coins > 0:
				GameState.change_gold(-coins)
				took.append({"kind": "gold", "amount": coins})
		"item":
			for _i in range(count):
				if GameState.inventory.is_empty():
					break
				var idx: int = randi() % GameState.inventory.size()
				var relic: ItemData = GameState.inventory[idx]
				GameState.remove_item_at(idx)
				if relic != null:
					took.append({"kind": "item", "id": String(relic.id)})
		_:
			for _i in range(count):
				# A curse card is never carried off (docs/loot-passives.md §18).
				var can: Array = []
				for i in range(GameState.loot_items.size()):
					if GameState.can_leave_pack(GameState.loot_items[i]):
						can.append(i)
				if can.is_empty():
					break
				var at: int = int(can[randi() % can.size()])
				var piece: Dictionary = GameState.loot_items[at]
				GameState.loot_items.remove_at(at)
				took.append({"kind": "loot", "loot": piece.duplicate(true)})
			if not took.is_empty():
				GameState.emit_signal("inventory_changed")
	if took.is_empty():
		return false           # nothing left to take: the swing was just a swing
	haul.append_array(took)
	entry["stolen"] = haul
	# It has what it came for. From the next turn it is running (see _flee).
	entry["fleeing"] = true
	_note(res, "thefts", {"instance": int(entry.get("instance", 0)),
		"took": took.duplicate(true)})
	return true

# Everything a defeated thief was holding, put back where it fell. Gold goes
# straight to the purse (a coin is not a thing that can lie on a square), a relic
# goes straight back into the inventory, and loot lands on the board as an
# ordinary floor piece for the player to walk over and pick up (§8.2).
func _drop_stolen(entry: Dictionary, fell: Vector2i) -> void:
	var haul: Array = entry.get("stolen", [])
	if haul.is_empty():
		return
	for row in haul:
		match String(row.get("kind", "")):
			"gold":
				GameState.change_gold(int(row.get("amount", 0)))
			"item":
				var relic: ItemData = Data.get_item2(StringName(row.get("id", "")))
				if relic != null:
					GameState.add_item(relic)
			_:
				var piece: Dictionary = row.get("loot", {})
				if not piece.is_empty() and fell != OFF_FIELD:
					place_drop(fell, piece.duplicate(true))
	entry["stolen"] = []

# --- DEATH -----------------------------------------------------------------
#
# One hook, fired for EVERY body that leaves the board dead however it died — a
# goal met, a bomb, a thrown bottle, a bigger enemy eating it. That is the whole
# reason it sits here rather than in `_defeat`: `_defeat` is the DROP path and a
# bombed body never reaches it (§4), while Aftermath's fire and Split's brood are
# facts about dying and not about being defeated.
#
# `fell` is the square it was standing on, read before it came off the board.
func _body_died(entry: Dictionary, fell: Vector2i) -> void:
	if entry.is_empty():
		return
	var enemy: GoalEnemyData = entry.get("enemy")
	var inst: int = int(entry.get("instance", 0))
	# THE GRAVEYARD (§7.6): what has died this run, for Necromancy to raise and for
	# the board's own panel to list. Recorded first, so an Aftermath or a Split
	# firing below cannot get in front of it.
	if enemy != null:
		# …with the PHASE it died as, so a Tormentor is remembered as the Tormentor.
		graveyard.append({"enemy": enemy, "game": GameState.current_game_id,
			"phase": BodyFacts.entry_phase(entry)})
	# A THIEF DROPS ITS HAUL. Before anything else — a Split that puts a body on
	# this square must not land on top of the loot the player just won back.
	_drop_stolen(entry, fell)
	# Guard the chain the same way the detonations are guarded: a Split whose brood
	# splits is finite, but nothing here should be able to run away from us.
	if _chain_depth >= MAX_CHAIN:
		return
	_chain_depth += 1

	# THE DEATH OPS, off the sheet. `fell` is the square it came off, or OFF_FIELD
	# when it was never on the board — several of these are about that square and
	# simply do not happen without one.
	for entry_op in entry_ops_at(entry, &"death"):
		var spec: Dictionary = entry_op
		var args: Array = spec.get("args", [])
		match StringName(spec.get("op", &"")):
			&"apply_tile":
				# AFTERMATH — leave a tile effect on the square it died on.
				if fell != OFF_FIELD and not args.is_empty():
					var tile: StringName = StringName(args[0])
					if tile != &"" and Data.get_tile(tile) != null:
						apply_tile(fell, tile)
			&"summon_here":
				# SPLIT — X new bodies of the named type. The first takes the square
				# it fell on when that square is free; the rest walk on the ordinary
				# way.
				#
				# NOTHING IT SPAWNS HAS SPLIT (the sheet's own wording, 23 Oct): the
				# pieces are rolled from the enemies NOT authored with Split, so a
				# slime never comes apart into slimes that come apart again. A
				# selector that can only name a splitter (`self`, a named one) spawns
				# nothing.
				if args.size() >= 2:
					var selector: StringName = StringName(args[1])
					for i in range(maxi(1, int(args[0]))):
						var spawn: GoalEnemyData = roll_ability_enemy(selector, enemy, &"split")
						if spawn == null:
							continue
						var at: Vector2i = OFF_FIELD
						if i == 0 and fell != OFF_FIELD and fits_at(spawn, fell.y, fell.x, 0):
							at = fell
						summon(spawn, at)
			&"revive_next_game":
				# UNDYING — owe the board this body back at the start of the next
				# game, one PHASE further on. It is not put back now: "revive at the
				# rightmost column at the start of the next combat" is a whole game
				# of respite, and it is the only thing separating a three-phase boss
				# from a body with three times the Health.
				#
				# The COUNTER is read off the entry, where `set_revives` wrote it at
				# the spawn, so it survives a save rather than being re-read off the
				# sheet every time it is asked for.
				var revives: int = int(entry.get("revives",
					entry_ability_amount(entry, &"undying", 0)))
				if revives > 0:
					pending_revivals.append({
						"enemy": enemy,
						"phase": int(entry.get("phase", 0)) + 1,
						"revives": revives - 1,
						# The statuses ride the body through the death, which is what
						# makes clearing a Bolster off a phase-1 boss worth doing.
						"statuses": (entry.get("statuses", {}) as Dictionary).duplicate(),
					})
			&"leave_corpse":
				_leave_corpse(entry, enemy, fell, args)

	# ILLUSION — every copy this body made goes with it. They were never really
	# there. No payout: an illusion that pops because you killed the illusionist is
	# a goal you did not do, the same as a bombed body.
	for other in stack.duplicate():
		if int(other.get("illusionist", 0)) != inst:
			continue
		var idx: int = _index_of(int(other.get("instance", 0)))
		if idx < 0:
			continue
		var where: Vector2i = _drop_cell_of(other)
		_take_off_board(idx)
		_body_died(other, where)
	_chain_depth -= 1
	_admit_offgrid()

# Put back everything Undying owes, at the START of a game (called from
# choose_game). The rightmost column, per the ability's own wording — so a revived
# boss has the whole board to walk back across, and the phase you have not seen
# yet arrives with its own goal and its own picture.
func _pay_revivals() -> Array:
	if pending_revivals.is_empty():
		return []
	var owed: Array = pending_revivals.duplicate(true)
	pending_revivals.clear()
	var back: Array = []
	for row in owed:
		var enemy: GoalEnemyData = row.get("enemy")
		if enemy == null:
			continue
		var inst: int = _next_instance
		_next_instance += 1
		_add_to_grid(inst, enemy, effective_health(enemy), row.get("statuses", {}))
		var entry: Dictionary = entry_for(inst)
		if entry.is_empty():
			continue
		entry["phase"] = mini(int(row.get("phase", 0)), enemy.phase_count() - 1)
		# A phase with abilities of its own walks back on with THEM, not the
		# first body's — `_add_to_grid` dealt it phase 1's.
		if enemy.has_phase_abilities():
			_take_phase_abilities(entry)
		entry["revives"] = int(row.get("revives", 0))
		back.append(inst)
	if not back.is_empty():
		loop_changed.emit()
	return back

# --- PHASES ----------------------------------------------------------------
#
# A multi-phase boss is one sheet row and several bodies: each Undying revive
# steps it to the next phase, which is a new goal and a new picture. Everything
# that reads a goal or a portrait off a body asks these, not the resource, so the
# phase a boss is actually in is the one the player is shown.
func entry_phase(entry: Dictionary) -> int:
	return BodyFacts.entry_phase(entry)

func entry_goal(entry: Dictionary) -> String:
	return BodyFacts.entry_goal(entry)

func entry_goal_type(entry: Dictionary) -> StringName:
	return BodyFacts.entry_goal_type(entry)

func entry_image(entry: Dictionary) -> Texture2D:
	return BodyFacts.entry_image(entry)

func phase_note(entry: Dictionary) -> String:
	return BodyFacts.phase_note(entry)

func entry_name(entry: Dictionary) -> String:
	return BodyFacts.entry_name(entry)

func ritual_turns_left(entry: Dictionary) -> int:
	return BodyFacts.ritual_turns_left(entry)

# --- TRANSFORMATION RITUAL ------------------------------------------------
#
# "At the end of its Xth turn, it transforms into its next phase where it stands."
# The Coven's (Mewgenics; the owner, 6 Dec 2026): three turns in, it becomes the
# Tormentor — its own name, goal, picture and abilities, on the same squares.
#
# A TURN IS ONE IT TOOK. `turns` counts the turns a body acted on (a stunned one
# is not), and the board takes turns only when a run is lost (§7.4) or hands out
# an extra one — so finishing games is how a ritual is outpaced, and putting the
# body down first is how it is stopped: a Coven killed before its third turn ends
# is gone, and the Tormentor never comes (Mewgenics' own rule, and the owner's).
#
# Runs at the end of `_resolve_enemy_turn`. Returns the bodies it changed.
func _finish_rituals(res: Dictionary) -> Array:
	var changed: Array = []
	for entry in stack.duplicate():
		if run_over:
			break
		var inst: int = int(entry.get("instance", 0))
		if _index_of(inst) < 0 or BodyFacts.ritual_turns_left(entry) != 0:
			continue
		var was: String = _entry_name(entry)
		_enter_phase(entry, BodyFacts.entry_phase(entry) + 1)
		var now: String = _entry_name(entry)
		changed.append(inst)
		_note(res, "transformed", {"instance": inst, "from": was, "to": now})
		var line: String = "%s completes its ritual and becomes %s!" % [was, now]
		GameLog.add(line, UITheme.DANGER)
		Notifications.notify(line, UITheme.DANGER)
	if not changed.is_empty():
		loop_changed.emit()
	return changed

# STEP ONE BODY TO PHASE `phase` WHERE IT STANDS: its goal, name and picture follow
# the phase (they are read off it), and so do its abilities when the phase has its
# own. It is a NEW BODY in every way that matters to the player — whole Health, a
# goal nobody has started (a counted goal's progress back to 0), a turn count from
# zero — but the statuses on it stay, as they ride an Undying body through its
# death, and so does its place on the board.
func _enter_phase(entry: Dictionary, phase: int) -> void:
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return
	entry["phase"] = clampi(phase, 0, enemy.phase_count() - 1)
	var health: int = effective_health(enemy)
	entry["health"] = health
	entry["max_health"] = maxi(1, health)
	entry["progress"] = 0
	entry["turns"] = 0
	if enemy.has_phase_abilities():
		_take_phase_abilities(entry)
	_check_body(entry, "phase")

# The body's runtime ability list becomes its phase's, and whatever is true of a
# body from the moment it holds an ability (a spawn op: Haste's Speed, Undying's
# count) takes hold as it would at a spawn.
func _take_phase_abilities(entry: Dictionary) -> void:
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return
	entry["abilities"] = enemy.abilities_at(BodyFacts.entry_phase(entry)).duplicate(true)
	for row in entry_abilities(entry):
		if row is Dictionary:
			_ability_takes_hold(entry, StringName((row as Dictionary).get("id", &"")))

# --- FADING ----------------------------------------------------------------
#
# "Will die at the end of X amount of combats." A combat is a GAME, so the clock
# is ticked once per report — and a body that runs out simply stops being there.
# It is a DEATH like any other (its own Aftermath fires, its graveyard row is
# written), and it pays nothing, because nobody did its goal.
#
# Called at the end of beat_game. Returns what expired, for the resolve log.
func _tick_fading() -> Array:
	var gone: Array = []
	for entry in stack.duplicate():
		if not entry_has_ability(entry, &"fading"):
			continue
		var left: int = int(entry.get("fades", entry_ability_amount(entry, &"fading", 1)))
		left -= 1
		entry["fades"] = left
		if left > 0:
			continue
		var idx: int = _index_of(int(entry.get("instance", 0)))
		if idx < 0:
			continue
		var fell: Vector2i = _drop_cell_of(entry)
		var enemy: GoalEnemyData = entry.get("enemy")
		_take_off_board(idx)
		_body_died(entry, fell)
		gone.append({"instance": int(entry.get("instance", 0)), "enemy": enemy})
	return gone

# --- RESTLESS REMAINS ------------------------------------------------------
#
# "On Health depletion, will leave a corpse with 1 Max Health that will revive in
# its current tile on game completion unless fully defeated."
#
# IT IS NOT UNDYING, and the difference is the whole ability. Undying owes the
# board a body back at the START OF THE NEXT GAME, at the rightmost column and a
# phase further on — a whole game of respite and then a fresh problem at the far
# end of the board. This leaves something lying WHERE IT FELL, right now, that
# gets back up when you finish the game unless you spend the turns to put it down
# properly first. Undying is a delay; this is a decision.
#
# THE CORPSE IS INERT. It neither moves (`enemy_steps` and `turns_to_strike` read
# the flag alongside the `no_move` op) nor swings (`can_strike`), because a corpse
# that still hit you would be Undying with extra steps. What it does do is take up
# its square and answer to goals like any other body, which is what makes finishing
# it off a real use of a turn.
#
# IT KEEPS ITS ABILITY LIST so that a body which gets back up is the body that went
# down, granted abilities and all — the `corpse` flag is what makes it harmless,
# not an emptied list. `leave_corpse` itself is not re-run when the corpse dies,
# for the obvious reason: the flag is checked on the way in.
func _leave_corpse(entry: Dictionary, enemy: GoalEnemyData, fell: Vector2i,
		args: Array) -> void:
	if enemy == null:
		return
	# NO SQUARE, NO CORPSE. A body that was never on the board — bombed off-grid,
	# or killed before it walked on — has no tile to lie in, and "revive in its
	# current tile" has no answer for it.
	if fell == OFF_FIELD:
		return
	# "UNLESS FULLY DEFEATED": putting the corpse down is what ends it. Without
	# this a Skeleton Cat could never be killed at all, only knocked over.
	if bool(entry.get("corpse", false)):
		return
	var hp: int = maxi(1, int(args[0]) if not args.is_empty() else 1)
	var when: StringName = &"game_end"
	for a in args:
		var text: String = String(a)
		if text.begins_with("revive="):
			when = StringName(text.substr(len("revive=")))
	var inst: int = summon(enemy, fell)
	if inst <= 0:
		return
	var corpse: Dictionary = entry_for(inst)
	if corpse.is_empty():
		return
	corpse["health"] = hp
	corpse["max_health"] = hp
	corpse["corpse"] = true
	corpse["corpse_revive"] = when
	# The runtime list, not the sheet's, for the same reason a save stores the
	# runtime list: an Illusion granted to this body has to go down with it and
	# come back up with it.
	corpse["abilities"] = (entry_abilities(entry) as Array).duplicate(true)
	_check_body(corpse, "_leave_corpse")

# Everything lying on the board gets back up, at the end of the game it fell in.
# Called from beat_game beside `_tick_fading`, which is the same beat: the game is
# over, and what is still standing carries on to the next one.
#
# Returns what rose, for the resolve log — a corpse getting up is exactly the kind
# of thing a player must not have to infer from the board having changed.
func _raise_corpses() -> Array:
	var risen: Array = []
	for entry in stack:
		if not bool(entry.get("corpse", false)):
			continue
		if StringName(entry.get("corpse_revive", &"game_end")) != &"game_end":
			continue
		var enemy: GoalEnemyData = entry.get("enemy")
		if enemy == null:
			continue
		entry.erase("corpse")
		entry.erase("corpse_revive")
		# BACK TO WHAT IT WAS. Health is re-read off the enemy rather than restored
		# from a number written down at death, so a body that gets up is as hard to
		# put down as one that walked on — the corpse's 1 was the price of leaving
		# it lying there, not a permanent wound.
		entry["max_health"] = effective_health(enemy)
		entry["health"] = entry_max_health(entry)
		risen.append({"instance": int(entry.get("instance", 0)), "enemy": enemy})
	return risen

# --- PREDATORY SCENT -------------------------------------------------------
#
# "Will take an extra turn if the player doesn't complete a status goal if they
# have one." Both halves matter: a player carrying no status goals at all is not
# being hunted for failing to meet one, and a player who met any of them is safe
# for the game. It is the one ability the PLAYER's own report decides.
#
# Returns the bodies that get the extra turn, so beat_game can run it.
func _predators(claims: Dictionary) -> Array:
	var out: Array = []
	# `status_objectives` is the claimable rows the player's own statuses are
	# offering — the same list the report checklist draws and the same keys it
	# ticks back in `claims.status_goals`, so "had one" and "met one" are read off
	# the two halves of one thing and cannot drift apart.
	if not GameState.status_objectives().is_empty() \
			and (claims.get("status_goals", []) as Array).is_empty():
		for entry in stack:
			if entry_has_op(entry, &"extra_turn_on_unmet_status_goal"):
				out.append(int(entry.get("instance", 0)))
	return out

# --- spawn-time abilities --------------------------------------------------
#
# What is true about a body from the moment it lands. Applied at the MINT sites
# rather than inside _add_to_grid for the same reason `_spawn_statuses` is asked
# there: a legacy save being walked back onto the board must not be handed its
# Tanky Health a second time for one relic's worth of arithmetic.
func _apply_spawn_abilities(entry: Dictionary) -> void:
	var enemy: GoalEnemyData = entry.get("enemy")
	if enemy == null:
		return
	# The RUNTIME list starts as a copy of the sheet's, so granting one later
	# cannot write into the shared resource every copy of this enemy is reading.
	entry["abilities"] = enemy.abilities.duplicate(true)
	entry["turns"] = 0
	entry["phase"] = 0
	entry["fades"] = -1

	for row in entry_abilities(entry):
		if row is Dictionary:
			_ability_takes_hold(entry, StringName((row as Dictionary).get("id", &"")))

# WHAT ONE ABILITY DOES THE INSTANT THE BODY HAS IT. Five of them are true from
# the moment they are held rather than being consulted on some later turn, and
# this is the one place that says so.
#
# IT IS SHARED WITH `grant_ability`, which is the whole reason it is a function.
# An ability handed to a body mid-game — the Wand of Invisibility is the one that
# does it today — used to be appended to the runtime list and nothing else, so a
# body zapped invisible went on being drawn: "spawns invisible" was implemented
# only at the spawn, and a body already standing there never spawns again. A
# granted ability arrives complete now, exactly as a spawned one does.
func _ability_takes_hold(entry: Dictionary, id: StringName) -> void:
	var ability: AbilityData = Data.get_ability(id)
	if ability == null:
		return
	for op in ability.ops_on(&"spawn"):
		var spec: Dictionary = op
		_run_spawn_op(entry, StringName(spec.get("op", &"")),
			BodyFacts.resolve_op_args(entry, id,
				spec.get("args", PackedStringArray())))

# ONE SPAWN OP. Split out from the loop above so the op vocabulary is a flat
# `match` on the AUTHORED name rather than on the ability's id — which is what
# lets a second ability reuse one. "spawns with X Speed" is `gain_status speed X`
# whether the row is called Haste or something written next year.
func _run_spawn_op(entry: Dictionary, op: StringName, args: Array) -> void:
	match op:
		&"gain_max_health":
			# "spawns with X More Max Health". Health here is GOAL COMPLETIONS, so
			# Transient's Tanky (8) is nine goals to put it down, and that is the
			# joke: you are not meant to kill it. Its Fading (3) is the answer to it.
			var more: int = int(args[0]) if not args.is_empty() else 0
			if more > 0:
				entry["max_health"] = entry_max_health(entry) + more
				entry["health"] = int(entry.get("health", 1)) + more
		&"gain_status":
			# Haste's "spawns with X Speed" is extra columns per step (§13.4), and
			# the op is the general one: a status and a stack count.
			if args.size() >= 2:
				var stacks: int = int(args[1])
				if stacks > 0:
					_add_status_to(entry, StringName(args[0]), stacks)
		&"hide":
			# INVISIBILITY — the board does not draw it until it swings.
			entry["hidden"] = true
		&"set_revives":
			# UNDYING and FADING start their counters here, so the numbers survive a
			# save rather than being re-read off the sheet every time they are asked
			# for.
			var revives: int = int(args[0]) if not args.is_empty() else 0
			if revives > 0:
				entry["revives"] = revives
		&"set_fades":
			var fades: int = int(args[0]) if not args.is_empty() else 0
			if fades > 0:
				entry["fades"] = fades
