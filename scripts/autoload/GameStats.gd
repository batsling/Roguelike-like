extends Node

# Cross-run, lifetime per-game play stats — the Godot port of the HTML build's
# `gameStats` localStorage record (collection.js getGameStats/incrementGameBeaten).
# Like TierList, this persists in a single global file that outlives any run.
#
# Two counters per game:
#   beaten  — times the player beat the game AND verified it (played the real
#             game). Skipping the verification does NOT count, by design.
#   amulets — times the game was the run's amulet and the run was won. A win
#             also bumps `beaten` (reaching the amulet means you beat it),
#             matching the HTML's incrementGameBeaten(name, true).
#
# Also tracks which DECKS each character has won a run with (the HTML build's
# `deckWins` localStorage record, its main.js recordDeckWin).
# Drives the "Beaten With Deck" checklist on character select + Collection.
#
# Persisted shape (user://game_stats.json):
#   { "games": { "hades": {"beaten": 3, "amulets": 1, "perfects": 1}, ... },
#     "deck_wins": { "ironclad": ["Random", "Silent"], ... },
#     "enemy_log": { "<game>": { "<enemy>": {"beaten": 2, "note": "…"} } },
#     "levelup_log": { "<game>": { "<character>": {"levels": 1, "note": "…"} } },
#     "status_goal_log": { "<game>": { "<status>": {"note": "…"} } },
#     "character_enemy_log": { "<character>": { "<enemy>": {"beaten": 4} } },
#     "character_game_log": { "<character>": { "<game>": {"beaten": 2,
#                                                "amulets": 0, "perfects": 1} } },
#     "character_goal_log": { "<character>": { "<kind>": { "<key>":
#                                                {"done": 1, "label": "…"} } } } }
# (Older files were the bare games dictionary; load_data migrates them, and a
# file predating any of the three logs just starts that log empty.)

signal changed

# Per-profile (see Profiles): a function, not a const, because the answer moves
# when the player switches profile.
static func save_path() -> String:
	return Profiles.path("game_stats.json")

# game-id String -> {"beaten": int, "amulets": int}
var stats: Dictionary = {}

# character-id String -> Array[String] of DeckCatalog deck ids won with
var deck_wins: Dictionary = {}

# Finished runs, newest first. Each is the route the player actually walked:
#   {"path": [game ids], "amulet": id, "won": bool, "character": id,
#    "at": unix seconds, "beaten": int}
# Capped, because this file is rewritten on every run and nobody needs a
# thousand of them.
const MAX_RUNS := 40
var runs: Array = []
# Every run recorded and every one won, for good: `runs` forgets past MAX_RUNS.
# A profile from before these were kept starts them at what its history holds.
var runs_played: int = 0
var runs_won: int = 0

# Which enemies have been beaten ON which game, and the player's own notes about
# how. Keyed game id -> enemy id -> {"beaten": int, "note": String}.
#
# A note belongs to the PAIR, not to the enemy: the same goal-enemy shows up on
# many games and how you cleared it is a fact about that combination.
var enemy_log: Dictionary = {}

# The same record for LEVEL-UPS: which characters levelled at which game, and
# what the player wrote about doing it. Keyed game id -> character id ->
# {"levels": int, "note": String}.
#
# The pairing matches enemy_log for the same reason. A character's level-up is a
# standing condition ("Unlock a new Item", "Collect 3+ types of currency") that
# reads completely differently game to game, so how you satisfied it is a fact
# about the (game, character) combination, not about the character alone.
var levelup_log: Dictionary = {}

# The player's notes on the WINNING-RUN STATUS GOALS, keyed game id -> status id
# -> {"note": String}. `levelup_log` for the other half of that section of the
# checklist (see ReportChecklist's winning-run block), and paired the same way and
# for the same reason: "beat every boss without getting hit" is a standing
# condition that reads completely differently game to game, so how you were
# getting on with it is a fact about the (game, status) combination.
#
# NOTE ONLY, with no count beside it. A level-up is a thing that HAPPENS at a game
# and is worth tallying; a status goal is a claim about the run, and how many
# times it has been ticked at one game is not a fact anyone reads.
var status_goal_log: Dictionary = {}

# Which goal-enemies each CHARACTER has beaten, across every run and every game
# they were beaten at. Keyed character id -> enemy id -> {"beaten": int}.
#
# Deliberately not keyed by game as well: this is the character's own trophy
# shelf, the roster-side counterpart to "enemies beaten in <game>". Which game
# each fell at is already in enemy_log.
var character_enemy_log: Dictionary = {}

# Which GAMES each character has beaten, playing as them. Keyed character id ->
# game id -> {"beaten": int}. The character page's "Games beaten". Started
# empty when it was added: no older record says which character beat which game,
# and the owner chose an empty list over a guessed one.
var character_game_log: Dictionary = {}

# EVERY OTHER KIND OF GOAL, per CHARACTER (character ranks,
# docs/games-first-redesign.md §20.9): what goal_log is to a game, keyed by who
# was playing. Keyed character id -> kind -> goal key -> {"done", "label"}.
# Enemies and bosses are not written here — character_enemy_log already has
# them — and nor is a character's OWN level-up from before this log existed,
# which levelup_log still answers (`character_goals` reads all three).
var character_goal_log: Dictionary = {}

# EVERY OTHER KIND OF GOAL, per game: the weapons charged, the standing status
# goals met, the bonus clauses paid and the curses followed. Keyed game id -> kind -> goal key -> {"done": int, "label": String}.
#
# The enemies and the level-ups keep their own logs above (they carry notes and
# predate this); `goals_at` reads all three as one list, which is what the
# Collection's game page draws and what Roguelike Radio counts towards a game's
# songs, one for every five (docs/roguelike-radio.md).
var goal_log: Dictionary = {}

# THE KINDS, IN THE ORDER A GAME'S PAGE LISTS THEM: who you are, what you fought
# (bosses after the rest), what you carried, what you were holding yourself to,
# what an enemy's clause paid, and last the curses you followed. Every one of
# them counts towards "complete X distinct goals".
#
# CURSE is a RETIRED kind: a curse is a card in the pack since 14 Nov 2026 and has
# no goal to follow, so nothing writes one any more. It stays on the list so a
# record from before then still counts and still draws.
#
# A BONUS is keyed by its STATUS, not by the enemy it rode on: Burn paid on two
# different enemies is one goal, the same rule that makes five Monkeys one.
#
# EVENT GOALS ARE NOT ON THIS LIST, on purpose (the owner's call): there is one
# of them in the game and it is not worth a section. `record_goal` refuses the
# kind, so none are written, and `goals_at` drops any an older save holds.
const GOAL_KINDS := ["character", "enemy", "boss", "weapon", "status", "bonus",
	"curse"]
const GOAL_KIND_NAMES := {
	"character": "Character", "enemy": "Enemies", "boss": "Bosses",
	"weapon": "Weapons", "status": "Statuses", "bonus": "Bonuses",
	"curse": "Curses",
}

func _ready() -> void:
	load_data()
	_watch_achievements.call_deferred()

# --- achievements (docs/achievements.md) -------------------------------------
#
# What this profile has done toward each achievement:
#   id -> {"best": int, "done": bool, "held": [keys]}
# `best` is the most a SINGLE-RUN achievement ever reached in one run and `held`
# what that run was holding; a lifetime one is read off the stats instead, and
# only its `done` is kept. Never unset once done.
signal achievement_unlocked(id: StringName)
var achievements: Dictionary = {}

func achievement_record(id) -> Dictionary:
	var r = achievements.get(String(id))
	return r if r is Dictionary else {}

# Write down where an achievement stands; true when this is what finished it.
# Saves only when something moved, so it can be asked on every change of the pack.
func note_achievement(id, value: int, goal: int, held: Array = []) -> bool:
	var rec: Dictionary = achievement_record(id)
	if bool(rec.get("done", false)):
		return false
	var best: int = int(rec.get("best", 0))
	var done: bool = value >= goal
	if value <= best and not done:
		return false
	achievements[String(id)] = {"best": maxi(best, value), "done": done,
		"held": held.duplicate() if value > best else rec.get("held", [])}
	save_data()
	if done:
		achievement_unlocked.emit(StringName(id))
	return done

# Counted again whenever what the run holds changes, and whenever the stats do
# (Achievements.check). Deferred from _ready: GameState is up, but a check reads
# Settings and Notifications, which load after this.
func _watch_achievements() -> void:
	Achievements.check(false)
	GameState.inventory_changed.connect(func() -> void: Achievements.check())
	changed.connect(func() -> void: Achievements.check())

# ---------------------------------------------------------------------------
# Reads
# ---------------------------------------------------------------------------

func get_stats(id) -> Dictionary:
	var key := String(id)
	if not stats.has(key):
		return {"beaten": 0, "amulets": 0}
	return stats[key]

# The two counts read `stats` DIRECTLY rather than going through get_stats, and
# that is a performance decision rather than a style one.
#
# get_stats returns a fresh `{"beaten": 0, "amulets": 0}` for a game with no
# record — which is most games — so every ask for a count on an unplayed game
# allocated a Dictionary and threw it away. The Atlas's catalog view asks for both
# counts on every star of an 852-star sky on every redraw (MapView's
# star_record_color), so a pan across the chart was minting thousands of
# throwaway dictionaries a frame for two integers that are almost always zero.
# Measured over the whole sky: ~1.0 ms a pass, all of it garbage.
#
# get_stats keeps its contract for anything that wants the record as a whole —
# it hands back a private copy, which is what a caller that might mutate it
# needs.
func beaten_count(id) -> int:
	var row: Variant = stats.get(String(id))
	return int((row as Dictionary).get("beaten", 0)) if row is Dictionary else 0

func amulet_wins(id) -> int:
	var row: Variant = stats.get(String(id))
	return int((row as Dictionary).get("amulets", 0)) if row is Dictionary else 0

# How many visits beat this game with no lost run on that visit — PERFECTED it
# (game ranks, docs/games-first-redesign.md §20.1). Started at 0 when it was
# added: nothing before it recorded a perfect, so none can be backfilled.
func perfect_count(id) -> int:
	var row: Variant = stats.get(String(id))
	return int((row as Dictionary).get("perfects", 0)) if row is Dictionary else 0

# How many runs have put this game in a rift (docs/rifts-design.md §3.3). The
# rotation hands out the least-seen first.
func rift_count(id) -> int:
	var row: Variant = stats.get(String(id))
	return int((row as Dictionary).get("rifts", 0)) if row is Dictionary else 0

# The rift games of the most recent run, which the next run's rotation saves for
# last so two runs in a row never share them.
var last_rifts: Array = []

func last_rift_games() -> Array:
	return last_rifts

# Records a run's rift games: one more appearance each, and the list the next run
# avoids. Called once, when the run is dealt its rifts.
func record_rifts(ids: Array) -> void:
	last_rifts = []
	for id in ids:
		var e := _entry(String(id))
		e["rifts"] = int(e.get("rifts", 0)) + 1
		last_rifts.append(String(id))
	save_data()

# THE PREVIOUS RUN'S START PANEL — all three cards, whichever was picked — which
# the next panel keeps off itself (RunGraph, NO REPEATS). One list for every
# character and save slot, written when a panel is SHOWN, so a run abandoned on
# the start screen still counts as having seen it.
var last_starts: Array = []

func last_start_panel() -> Array:
	return last_starts

func record_start_panel(ids: Array) -> void:
	last_starts = []
	for id in ids:
		last_starts.append(String(id))
	save_data()

# A NOTE FOR YOURSELF (Slay the Spire's event): the card one run left behind
# the loose brick for a later run to take. One card for the whole profile, kept
# here rather than on GameState for the reason the donation bank is: reset_run
# wipes the run, and a note the next run cannot read is no note. Empty means the
# brick has never been opened, and it holds Iron Wave, as Spire's first one does.
#
# Only what makes the card ITSELF is kept (NOTE_KEYS): its id and rarity, its
# upgrade (the owner, 20 Nov 2026: the upgrade is kept, as in Spire) and a Retro
# Bat roll with whether it is known and lifted. Nothing about where it sat.
const NOTE_DEFAULT := &"iron_wave"
const NOTE_KEYS := ["id", "rarity", "stun_bonus", "roll", "roll_known", "uncursed"]
var note_card: Dictionary = {}

# The card waiting in the note, as a fresh pack entry.
func note_card_entry() -> Dictionary:
	var entry: Dictionary = {"type": "card"}
	if note_card.is_empty():
		var c: CardData = Data.get_card(NOTE_DEFAULT)
		entry["id"] = NOTE_DEFAULT
		entry["rarity"] = c.rarity if c != null else "Common"
		return entry
	for key in NOTE_KEYS:
		if note_card.has(key):
			entry[key] = note_card[key]
	entry["id"] = StringName(String(entry.get("id", NOTE_DEFAULT)))
	return entry

# Leave `entry` in the note for the next run, and save at once: the run that
# left it may never reach its end.
func store_note_card(entry: Dictionary) -> void:
	note_card = {}
	for key in NOTE_KEYS:
		if entry.has(key):
			note_card[key] = String(entry[key]) if key == "id" else entry[key]
	save_data()

# A Rift Key opened a rift mid-run (docs/rifts-design.md §8): one more appearance
# for the rotation, without touching last run's list, which is the dealt rifts'.
func record_key_rift(id) -> void:
	var e := _entry(String(id))
	e["rifts"] = int(e.get("rifts", 0)) + 1
	save_data()

# ---------------------------------------------------------------------------
# Writes
# ---------------------------------------------------------------------------

# Records a verified beat. Called when the player confirms the "play the real
# game" verification — NOT on skip.
func record_beaten(id) -> void:
	var e := _entry(String(id))
	e["beaten"] += 1
	_note_win_fracture(e)
	save_data()
	emit_signal("changed")

# Records a won run keyed to its amulet game. Bumps both amulets and beaten so
# an amulet-only win still shows in the beaten tally.
#
# A CUSTOM run's Amulet win is counted apart (`custom_amulets`): it pays the
# Amulet's XP like any other (GameRanks), but it is practice, so it puts no 🏆 on
# the game and no number on one (docs/fracture-design.md §5). `amulet_wins`, which
# every trophy and "Skip won amulets" read, counts the others only.
func record_amulet_win(id) -> void:
	var e := _entry(String(id))
	e["beaten"] += 1
	_note_win_fracture(e)
	if Fracture.run_counts():
		e["amulets"] += 1
		e["amulet_best"] = maxi(int(e.get("amulet_best", -1)), Fracture.level())
	else:
		e["custom_amulets"] = int(e.get("custom_amulets", 0)) + 1
	save_data()
	emit_signal("changed")

# A COLLAPSE WON (docs/fracture-design.md §7.6): the run carried the Amulet back
# to the start. The Amulet game was already recorded as BEATEN when it fell, like
# any game, so this is only what the run's end adds: the Amulet win, its trophy
# number, and the character's Amulet. Custom runs are held apart, as ever.
func record_collapse_win(amulet_id, character_id) -> void:
	var e := _entry(String(amulet_id))
	if Fracture.run_counts():
		e["amulets"] += 1
		e["amulet_best"] = maxi(int(e.get("amulet_best", -1)), Fracture.level())
	else:
		e["custom_amulets"] = int(e.get("custom_amulets", 0)) + 1
	var c := String(character_id)
	var g := String(amulet_id)
	if c != "" and g != "":
		if not character_game_log.has(c):
			character_game_log[c] = {}
		var entry: Dictionary = character_game_log[c].get(g, {"beaten": 0})
		var field: String = "amulets" if Fracture.run_counts() else "custom_amulets"
		entry[field] = int(entry.get(field, 0)) + 1
		character_game_log[c][g] = entry
	save_data()
	emit_signal("changed")

# WHICH FRACTURE EACH WIN WAS AT, kept as the two numbers the XP needs rather
# than as a list: the sum of every win's level, and the level of the FIRST win,
# which is the one win whose XP the level does not touch (only the base repeat
# win's 50 grows, §5). `beaten` has already been bumped when this runs, so 1
# means this is the first. Wins from before Fractures existed are in `beaten`
# and in neither number, which reads them as Fracture 0 — what they were.
func _note_win_fracture(e: Dictionary) -> void:
	var f: int = Fracture.level()
	e["fracture_sum"] = int(e.get("fracture_sum", 0)) + f
	# The highest level it has been beaten at, for the Stats page's "beaten on
	# Fracture 10" (docs/achievements.md). Custom runs are practice and do not set it.
	if Fracture.run_counts():
		e["fracture_best"] = maxi(int(e.get("fracture_best", 0)), f)
	if int(e["beaten"]) == 1:
		e["first_fracture"] = f

# The Fracture levels summed over this game's REPEAT wins: what GameRanks pays
# Fracture.XP_PER_LEVEL per point of.
func repeat_win_fractures(id) -> int:
	var row: Variant = stats.get(String(id))
	if not (row is Dictionary):
		return 0
	return maxi(0, int(row.get("fracture_sum", 0)) - int(row.get("first_fracture", 0)))

# The highest Fracture this game has been BEATEN at, -1 for one never beaten.
# Only kept since the Stats page asked for it (10 Nov 2026), so for older wins it
# is the most the record can prove: the Amulet's best, or the first win's level.
func game_fracture_best(id) -> int:
	var row: Variant = stats.get(String(id))
	if not (row is Dictionary) or int(row.get("beaten", 0)) <= 0:
		return -1
	return maxi(maxi(int(row.get("fracture_best", 0)), amulet_best(id)),
		int(row.get("first_fracture", 0)))

# The highest Fracture this game has been beaten at AS THE AMULET, outside custom
# runs: the number on its 🏆. -1 for a game never won as the Amulet; a win from
# before Fractures existed reads as 0.
func amulet_best(id) -> int:
	var row: Variant = stats.get(String(id))
	if not (row is Dictionary) or int(row.get("amulets", 0)) <= 0:
		return -1
	return maxi(0, int(row.get("amulet_best", 0)))

# Amulet wins from CUSTOM runs: XP, no trophy (see record_amulet_win).
func custom_amulet_wins(id) -> int:
	var row: Variant = stats.get(String(id))
	return int((row as Dictionary).get("custom_amulets", 0)) if row is Dictionary else 0

# Records a PERFECTED visit: the game won with no lost run logged on it (§20.1).
# Called beside record_beaten / record_amulet_win, never instead of them.
func record_perfect(id) -> void:
	var e := _entry(String(id))
	e["perfects"] = int(e.get("perfects", 0)) + 1
	save_data()
	emit_signal("changed")

func _entry(key: String) -> Dictionary:
	if not stats.has(key):
		stats[key] = {"beaten": 0, "amulets": 0}
	return stats[key]

# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

# Write a finished run to history. Called from GameLoop2._finish_run, which is
# the only way a run ends. A run that never moved anywhere is not recorded —
# there's no route to show.
func record_run(did_win: bool) -> void:
	var path: Array = []
	# The walk, repeats included (GameState.walked_path) — a run that went back to
	# a game twice is a different run from one that passed it once, and the history
	# it is filed under should be able to tell them apart.
	for id in GameState.walked_path():
		path.append(String(id))
	last_run_unlocked = -1
	# THE UNLOCK (docs/fracture-design.md §1): a win at the PLAYER's highest level
	# opens the next one (docs/players-design.md §2 — the ladder was per character
	# until 13 Nov 2026). Before the route check below, so a win is never lost to
	# a history row there was nothing to draw for. Custom runs never unlock: they
	# are practice.
	var c := String(GameState.character_id)
	var p := String(GameState.player_id)
	if did_win and p != "" and Fracture.run_counts():
		var before: int = player_fracture_unlocked(p)
		var prec: Dictionary = _player_record(p)
		prec["best"] = maxi(player_fracture_best(p), Fracture.level())
		# How many runs were won at each level, for the player's stats (§6).
		var key := "won_%d" % Fracture.level()
		prec[key] = int(prec.get(key, 0)) + 1
		if player_fracture_unlocked(p) > before:
			last_run_unlocked = player_fracture_unlocked(p)
	# The CHARACTER keeps the highest level a run was won at as them, for their
	# 🏆 — a fact about their wins, not a ladder: nothing is unlocked by it.
	if did_win and c != "" and Fracture.run_counts():
		var rec: Dictionary = _fracture_record(c)
		rec["best"] = maxi(fracture_best(c), Fracture.level())
	if did_win and Fracture.run_counts():
		save_data()
	if path.size() < 2:
		return
	runs.push_front({
		"path": path,
		"amulet": String(GameState.amulet_game_id),
		"won": did_win,
		"character": String(GameState.character_id),
		"player": String(GameState.player_id),
		"at": int(Time.get_unix_time_from_system()),
		"beaten": int(GameState.total_games_beaten),
		# Which level it was played at, and whether it was a custom run, for the
		# run history (§6) and so a custom win is never read back as a trophy.
		"fracture": Fracture.level(),
		"custom": not Fracture.run_counts(),
	})
	while runs.size() > MAX_RUNS:
		runs.pop_back()
	# The history above is capped; these are not (the Stats page's run records).
	runs_played += 1
	if did_win:
		runs_won += 1
	save_data()
	changed.emit()

# Record that `enemy_id` was beaten while playing `game_id`. Idempotent per
# clear — the count is how many times, so a re-clear is visible.
func record_enemy_beaten(game_id, enemy_id) -> void:
	var g := String(game_id)
	var e := String(enemy_id)
	if g == "" or e == "":
		return
	if not enemy_log.has(g):
		enemy_log[g] = {}
	var entry: Dictionary = enemy_log[g].get(e, {"beaten": 0, "note": ""})
	entry["beaten"] = int(entry.get("beaten", 0)) + 1
	enemy_log[g][e] = entry
	save_data()
	changed.emit()

# The player's note on how they beat `enemy_id` at `game_id`. Storing a note for
# a pair that was never beaten is allowed — you might write it before ticking.
func set_enemy_note(game_id, enemy_id, note: String) -> void:
	var g := String(game_id)
	var e := String(enemy_id)
	if g == "" or e == "":
		return
	if not enemy_log.has(g):
		enemy_log[g] = {}
	var entry: Dictionary = enemy_log[g].get(e, {"beaten": 0, "note": ""})
	entry["note"] = note
	enemy_log[g][e] = entry
	save_data()
	changed.emit()

# Erase the note for a pair, keeping how many times the enemy fell there — that
# is a record of fact rather than something the player wrote.
func clear_enemy_note(game_id, enemy_id) -> void:
	var g := String(game_id)
	var e := String(enemy_id)
	if not enemy_log.has(g) or not enemy_log[g].has(e):
		return
	enemy_log[g][e]["note"] = ""
	save_data()
	changed.emit()

# The inverse of enemies_for(): every GAME this enemy has been beaten at, most
# beaten first, as [{"id": String, "beaten": int, "note": String}]. Drives the
# Collection's enemy detail.
func games_for_enemy(enemy_id) -> Array:
	var target := String(enemy_id)
	var out: Array = []
	for g in enemy_log.keys():
		var entry: Dictionary = enemy_log[g].get(target, {})
		if entry.is_empty() or int(entry.get("beaten", 0)) <= 0:
			continue
		out.append({"id": String(g), "beaten": int(entry.get("beaten", 0)),
			"note": String(entry.get("note", ""))})
	out.sort_custom(func(a, b):
		if int(a["beaten"]) != int(b["beaten"]):
			return int(a["beaten"]) > int(b["beaten"])
		return String(a["id"]) < String(b["id"]))
	return out

func enemy_note(game_id, enemy_id) -> String:
	return String(enemy_log.get(String(game_id), {}).get(String(enemy_id), {}).get("note", ""))

func enemy_beaten_count(game_id, enemy_id) -> int:
	return int(enemy_log.get(String(game_id), {}).get(String(enemy_id), {}).get("beaten", 0))

# Every enemy logged against a game, most-beaten first then by name, as
# [{"id": String, "beaten": int, "note": String}]. Used by the Atlas card.
func enemies_for(game_id) -> Array:
	var out: Array = []
	for e in enemy_log.get(String(game_id), {}).keys():
		var entry: Dictionary = enemy_log[String(game_id)][e]
		out.append({"id": String(e), "beaten": int(entry.get("beaten", 0)),
			"note": String(entry.get("note", ""))})
	out.sort_custom(func(a, b):
		if int(a["beaten"]) != int(b["beaten"]):
			return int(a["beaten"]) > int(b["beaten"])
		return String(a["id"]) < String(b["id"]))
	return out

# One goal of a kind enemy_log and levelup_log do not cover, completed at a
# game. `key` is what makes two completions the SAME goal (a weapon's id, a
# status's id, a curse's id); `label` is how the game's page names it.
func record_goal(game_id, kind: String, key: String, label: String) -> void:
	var g := String(game_id)
	if g == "" or key == "" or not (kind in GOAL_KINDS):
		return
	if not goal_log.has(g):
		goal_log[g] = {}
	if not goal_log[g].has(kind):
		goal_log[g][kind] = {}
	var entry: Dictionary = goal_log[g][kind].get(key, {"done": 0, "label": label})
	entry["done"] = int(entry.get("done", 0)) + 1
	if label != "":
		entry["label"] = label
	goal_log[g][kind][key] = entry
	# …and on the record of whoever was playing (§20.9).
	_add_character_goal(String(GameState.character_id), kind, key, label)
	save_data()
	changed.emit()

# EVERY goal completed at a game, grouped by kind in GOAL_KINDS order:
# kind -> [{"key", "label", "done", "note"}], each kind sorted by label. Kinds
# with nothing done are left out.
func goals_at(game_id) -> Dictionary:
	var g := String(game_id)
	var out: Dictionary = {}
	for e in enemy_log.get(g, {}).keys():
		var entry: Dictionary = enemy_log[g][e]
		if int(entry.get("beaten", 0)) <= 0:
			continue
		var is_boss: bool = Data.get_boss(StringName(e)) != null
		var enemy: GoalEnemyData = Data.get_goal_enemy_any(StringName(e))
		_add_goal(out, "boss" if is_boss else "enemy", String(e),
			enemy.display_name if enemy != null else String(e).capitalize(),
			int(entry.get("beaten", 0)), String(entry.get("note", "")))
	for c in levelup_log.get(g, {}).keys():
		var entry: Dictionary = levelup_log[g][c]
		if int(entry.get("levels", 0)) <= 0:
			continue
		var ch: CharacterData = Data.get_character2(StringName(c))
		_add_goal(out, "character", String(c),
			ch.display_name if ch != null else String(c).capitalize(),
			int(entry.get("levels", 0)), String(entry.get("note", "")))
	var rest: Dictionary = goal_log.get(g, {})
	for kind in rest.keys():
		for key in rest[kind].keys():
			var entry: Dictionary = rest[kind][key]
			var note: String = status_goal_note(g, key) if kind == "status" else ""
			_add_goal(out, String(kind), String(key), String(entry.get("label", key)),
				int(entry.get("done", 0)), note)
	var ordered: Dictionary = {}
	for kind in GOAL_KINDS:
		if out.has(kind):
			var rows: Array = out[kind]
			rows.sort_custom(func(a, b): return String(a["label"]) < String(b["label"]))
			ordered[kind] = rows
	return ordered

func _add_goal(out: Dictionary, kind: String, key: String, label: String,
		done: int, note: String) -> void:
	if not out.has(kind):
		out[kind] = []
	out[kind].append({"key": key, "label": label, "done": done, "note": note})

# The DISTINCT goals completed at a game, each counted once however often it was
# done again. Roguelike Radio draws a song at a game for every five of these.
func distinct_goals_count(game_id) -> int:
	var n: int = 0
	var all: Dictionary = goals_at(game_id)
	for kind in all.keys():
		n += (all[kind] as Array).size()
	return n

func has_enemy_log(game_id) -> bool:
	return not enemy_log.get(String(game_id), {}).is_empty()

# ---------------------------------------------------------------------------
# Level-ups: the (game, character) pair, mirroring enemy_log
# ---------------------------------------------------------------------------

# Record that `character_id` levelled up while playing `game_id`. One call per
# level gained, so a Crown-chained double level counts twice.
#
# `masked`: the level was a MYSTERIOUS MASK's — `character_id`'s condition met
# while playing someone else. It is still a goal done at this game (the game's
# page lists it and Roguelike Radio counts it), so it lands in `levels` like any
# other; `masked` counts how many of those were borrowed, so the character's own
# page (games_for_character) lists only the games they levelled up at themselves.
func record_level_up(game_id, character_id, masked: bool = false) -> void:
	var g := String(game_id)
	var c := String(character_id)
	if g == "" or c == "":
		return
	if not levelup_log.has(g):
		levelup_log[g] = {}
	var entry: Dictionary = levelup_log[g].get(c, {"levels": 0, "note": ""})
	entry["levels"] = int(entry.get("levels", 0)) + 1
	if masked:
		entry["masked"] = int(entry.get("masked", 0)) + 1
	levelup_log[g][c] = entry
	# …and on the PLAYER's record (§20.9): a level is a goal of the character
	# being played, and a masked one is `c`'s level taken by someone else.
	_add_character_goal(String(GameState.character_id) if masked else c,
		"character", c, _character_name(c))
	save_data()
	changed.emit()

# The player's note on how they hit `character_id`'s level-up at `game_id`.
# Writable before the level is ever taken, exactly like an enemy note.
func set_level_up_note(game_id, character_id, note: String) -> void:
	var g := String(game_id)
	var c := String(character_id)
	if g == "" or c == "":
		return
	if not levelup_log.has(g):
		levelup_log[g] = {}
	var entry: Dictionary = levelup_log[g].get(c, {"levels": 0, "note": ""})
	entry["note"] = note
	levelup_log[g][c] = entry
	save_data()
	changed.emit()

# Erase the note, keeping how many times the level was taken there — that is a
# record of fact rather than something the player wrote.
func clear_level_up_note(game_id, character_id) -> void:
	var g := String(game_id)
	var c := String(character_id)
	if not levelup_log.has(g) or not levelup_log[g].has(c):
		return
	levelup_log[g][c]["note"] = ""
	save_data()
	changed.emit()

func level_up_note(game_id, character_id) -> String:
	return String(levelup_log.get(String(game_id), {}).get(String(character_id), {}).get("note", ""))

# ---------------------------------------------------------------------------
# Winning-run status goals: the (game, status) pair, mirroring levelup_log
# ---------------------------------------------------------------------------

func set_status_goal_note(game_id, status_id, note: String) -> void:
	var g := String(game_id)
	var sid := String(status_id)
	if g == "" or sid == "":
		return
	if not status_goal_log.has(g):
		status_goal_log[g] = {}
	status_goal_log[g][sid] = {"note": note}
	save_data()
	changed.emit()

func status_goal_note(game_id, status_id) -> String:
	return String(status_goal_log.get(String(game_id), {})
		.get(String(status_id), {}).get("note", ""))

func level_up_count(game_id, character_id) -> int:
	return int(levelup_log.get(String(game_id), {}).get(String(character_id), {}).get("levels", 0))

# Every character logged against a game, most levels first then by id, as
# [{"id": String, "levels": int, "note": String}]. Drives the game detail.
func characters_for_game(game_id) -> Array:
	var out: Array = []
	for c in levelup_log.get(String(game_id), {}).keys():
		var entry: Dictionary = levelup_log[String(game_id)][c]
		out.append({"id": String(c), "levels": int(entry.get("levels", 0)),
			"note": String(entry.get("note", ""))})
	_sort_log(out, "levels")
	return out

# The inverse: every GAME this character has levelled up at, AS THEMSELVES —
# a level taken through a Mysterious Mask is not counted here (`masked`), since
# the character page is about games played as that character. Drives the
# character detail.
func games_for_character(character_id) -> Array:
	var target := String(character_id)
	var out: Array = []
	for g in levelup_log.keys():
		var entry: Dictionary = levelup_log[g].get(target, {})
		if entry.is_empty():
			continue
		# A note with no level yet still lists (a plan written before the level
		# was taken) — unless the only level there is a masked one, whose note is
		# about the game played as someone else.
		var own: int = int(entry.get("levels", 0)) - int(entry.get("masked", 0))
		if own <= 0 and (int(entry.get("masked", 0)) > 0
				or String(entry.get("note", "")).strip_edges() == ""):
			continue
		out.append({"id": String(g), "levels": own,
			"note": String(entry.get("note", ""))})
	_sort_log(out, "levels")
	return out

# ---------------------------------------------------------------------------
# The character's trophy shelf: which enemies fell to whom
# ---------------------------------------------------------------------------

# Record that `character_id` beat `enemy_id`. Called alongside
# record_enemy_beaten, so the two records can never disagree about a defeat.
func record_character_enemy(character_id, enemy_id) -> void:
	var c := String(character_id)
	var e := String(enemy_id)
	if c == "" or e == "":
		return
	if not character_enemy_log.has(c):
		character_enemy_log[c] = {}
	var entry: Dictionary = character_enemy_log[c].get(e, {"beaten": 0})
	entry["beaten"] = int(entry.get("beaten", 0)) + 1
	character_enemy_log[c][e] = entry
	save_data()
	changed.emit()

# Every enemy this character has beaten, most-beaten first then by id, as
# [{"id": String, "beaten": int}].
func enemies_for_character(character_id) -> Array:
	var out: Array = []
	for e in character_enemy_log.get(String(character_id), {}).keys():
		var entry: Dictionary = character_enemy_log[String(character_id)][e]
		out.append({"id": String(e), "beaten": int(entry.get("beaten", 0))})
	_sort_log(out, "beaten")
	return out

func character_enemy_count(character_id, enemy_id) -> int:
	return int(character_enemy_log.get(String(character_id), {}).get(String(enemy_id), {}).get("beaten", 0))

# ---------------------------------------------------------------------------
# The games a character has beaten, playing as them
# ---------------------------------------------------------------------------

# Record that `game_id` was beaten while playing `character_id`. Called beside
# record_beaten / record_amulet_win, so this and the game's own tally agree.
#
# `amulet` and `perfect` say the win was also the run's Amulet, or a perfected
# visit (§20.1): the character's rank pays for each once, like the game's does.
func record_character_game(character_id, game_id, amulet: bool = false,
		perfect: bool = false) -> void:
	var c := String(character_id)
	var g := String(game_id)
	if c == "" or g == "":
		return
	if not character_game_log.has(c):
		character_game_log[c] = {}
	var entry: Dictionary = character_game_log[c].get(g, {"beaten": 0})
	entry["beaten"] = int(entry.get("beaten", 0)) + 1
	if amulet:
		# A custom run's Amulet is counted apart, as on the game (record_amulet_win).
		var field: String = "amulets" if Fracture.run_counts() else "custom_amulets"
		entry[field] = int(entry.get(field, 0)) + 1
	if perfect:
		entry["perfects"] = int(entry.get("perfects", 0)) + 1
	character_game_log[c][g] = entry
	# The character's own wins carry their Fracture the way a game's do, for the
	# character's XP: summed, with the first win's level kept apart.
	var rec: Dictionary = _fracture_record(c)
	var f: int = Fracture.level()
	rec["fracture_sum"] = int(rec.get("fracture_sum", 0)) + f
	if character_wins(c) == 1:
		rec["first_fracture"] = f
	save_data()
	changed.emit()

# Every game this character has beaten, most-beaten first then by id, as
# [{"id": String, "beaten": int}].
func games_beaten_by(character_id) -> Array:
	var out: Array = []
	for g in character_game_log.get(String(character_id), {}).keys():
		var entry: Dictionary = character_game_log[String(character_id)][g]
		out.append({"id": String(g), "beaten": int(entry.get("beaten", 0))})
	_sort_log(out, "beaten")
	return out

# ---------------------------------------------------------------------------
# A character's own record, for its rank (§20.9)
# ---------------------------------------------------------------------------

# Every game won playing as `character_id`, however many times each.
func character_wins(character_id) -> int:
	return _character_game_sum(character_id, "beaten")

func character_perfects(character_id) -> int:
	return _character_game_sum(character_id, "perfects")

# Amulet wins as `character_id`. The count only started with character ranks, so
# the run history (which has always said who won) is read as well when the count
# is still 0: a won run in it was an Amulet win. The history is capped, so this
# is a backfill for old saves, not a second count.
#
# Custom runs are left out of both halves (docs/fracture-design.md §5): their
# Amulet wins are `custom_amulets`, and their history rows say `custom`.
func character_amulet_wins(character_id) -> int:
	var n: int = _character_game_sum(character_id, "amulets")
	if n > 0:
		return n
	for r in runs:
		if r is Dictionary and bool(r.get("won", false)) \
				and not bool(r.get("custom", false)) \
				and String(r.get("character", "")) == String(character_id):
			n += 1
	return n

func character_custom_amulet_wins(character_id) -> int:
	return _character_game_sum(character_id, "custom_amulets")

# ---------------------------------------------------------------------------
# Fractures as a character played them (docs/fracture-design.md)
# ---------------------------------------------------------------------------
#
# character id -> {"best": int, "pick": int, "fracture_sum": int,
#                  "first_fracture": int}
#   best            the highest Fracture a run was WON at as them, custom runs
#                   aside. What their 🏆 shows. It UNLOCKED the next level until
#                   the ladder moved to players (player_fracture_log, below);
#                   now it is a record, and the basic player's backfill.
#   pick            the level last chosen for them, from the old ladder — read
#                   only as the basic player's backfill.
#   fracture_sum /  their game wins' levels, for their XP, exactly as a game's
#   first_fracture  (see _note_win_fracture).
# Stored rather than read off `runs` because that history is capped at
# MAX_RUNS, and an unlock must not be forgotten when its run scrolls off.
var fracture_log: Dictionary = {}

# ---------------------------------------------------------------------------
# SEEN — what the Collection may show (the owner, 8 Nov 2026)
# ---------------------------------------------------------------------------
#
# Everything in the Collection is a dark silhouette called "???" until the player
# has seen it on screen in a run: a game offered, an enemy or boss on the board,
# an item or a piece of loot shown to them (a pill, scroll, potion or wand only
# once IDENTIFIED — its capsule or vial is not what it is), an event or machine
# met, a keeper behind a counter, a location entered, a character in the picker.
# `Settings.unlock_everything` reads every one as seen without writing any.
#
# kind -> {id: true}. The kinds are SEEN_KINDS. Started from nothing on purpose
# (the owner's call): older records do not backfill it.
const SEEN_KINDS := ["game", "item", "character", "enemy", "boss", "scroll", "pill",
	"potion", "card", "wand", "trinket", "bag", "weapon", "evolution", "event",
	"object", "shopkeeper", "location"]
var seen: Dictionary = {}
# THE SUITE'S SWITCH (test/pre_run_hook.gd): everything reads as seen and nothing
# is recorded, because the suite shares user:// with the real game and two
# thousand tests opening Collection panels must not find them blank.
var seen_bypass: bool = false
var _seen_save_due: bool = false

func is_seen(kind: String, id) -> bool:
	if seen_bypass or Settings.unlock_everything:
		return true
	var ids = seen.get(kind)
	return ids is Dictionary and (ids as Dictionary).has(String(id))

# Record a sighting. Cheap when it is not new, and a new one is written on the
# next frame rather than at once, so a board standing ten bodies up is one write.
#
# `announce` false records it QUIETLY and returns whether it was new: a chest's
# choices are seen the moment they are offered, but announcing them would name
# what is inside before the player picks (the owner, 22 Nov 2026). The chest
# announces the one taken instead (`announce_seen`). Returns true for a new sighting.
func mark_seen(kind: String, id, announce: bool = true) -> bool:
	var key: String = String(id)
	if seen_bypass or key == "" or not SEEN_KINDS.has(kind):
		return false
	if not seen.has(kind):
		seen[kind] = {}
	if (seen[kind] as Dictionary).has(key):
		return false
	seen[kind][key] = true
	if not _seen_save_due:
		_seen_save_due = true
		_flush_seen.call_deferred()
	if announce:
		announce_seen(kind, id)
	return true

# The "New in the Collection" toast for one sighting.
func announce_seen(kind: String, id) -> void:
	var key: String = String(id)
	# A FIRST SIGHTING IS NEWS (the owner, 18 Nov 2026): one of the few things
	# that still pops up rather than only going to History (Notifications).
	var res = _seen_resource(kind, StringName(key))
	var shown: String = String(res.get("display_name")) if res != null \
		and res.get("display_name") != null else key.capitalize()
	var pic: Texture2D = null
	if res != null:
		for prop in ["icon", "image"]:
			var v = res.get(prop)
			if v is Texture2D:
				pic = v
				break
	Notifications.announce("📖  New in the Collection: %s" % shown,
		Color(0.55, 0.80, 0.95), pic)

# The resource a SEEN_KINDS id names, for the discovery line's name and picture.
func _seen_resource(kind: String, id: StringName):
	match kind:
		"game": return Data.get_game(id)
		"item": return Data.get_item2(id)
		"character": return Data.get_character2(id)
		"enemy", "boss": return Data.get_goal_enemy_any(id)
		"scroll": return Data.get_scroll(id)
		"pill": return Data.get_pill(id)
		"potion": return Data.get_potion(id)
		"card": return Data.get_card(id)
		"wand": return Data.get_wand(id)
		"trinket": return Data.get_trinket(id)
		"bag": return Data.get_bag(id)
		"weapon", "evolution": return Data.get_weapon(id)
		"event": return Data.get_event2(id)
		"object": return Data.get_object2(id)
		"shopkeeper": return Data.get_shopkeeper(id)
		"location": return Data.get_location(id)
	return null

func _flush_seen() -> void:
	if not _seen_save_due:
		return
	_seen_save_due = false
	save_data()

func seen_count(kind: String) -> int:
	var ids = seen.get(kind)
	return (ids as Dictionary).size() if ids is Dictionary else 0

# A piece of loot as the pack holds it ({type, id, ...}). A pill, scroll, potion
# or wand counts only once the run has identified it.
func see_loot(entry) -> void:
	if not (entry is Dictionary):
		return
	var t: String = String(entry.get("type", ""))
	var id: StringName = StringName(String(entry.get("id", "")))
	match t:
		"pill":
			# A golden pill is not one of the ten the Collection counts.
			if PillSystem.is_golden(entry) or not PillSystem.is_identified(id):
				return
		"scroll":
			if not ScrollSystem.is_identified(id):
				return
		"potion":
			if not PotionSystem.is_identified(id):
				return
		"wand":
			if not WandSystem.is_identified(id):
				return
		"weapon", "trinket":
			# An evolved weapon (or trinket: Ice Armor) is that kind too, but it is
			# the evolution that the Collection lists it under.
			for evo in Data.all_evolutions():
				if evo != null and evo.result == id and evo.result_type == t:
					mark_seen("evolution", evo.id)
	mark_seen(t, id)

# An enemy body's GoalEnemyData: a boss is filed under bosses.
func see_enemy(e) -> void:
	if e is GoalEnemyData:
		mark_seen("boss" if (e as GoalEnemyData).is_boss() else "enemy", e.id)

# The run that just ended unlocked this level for its character, or -1. Set by
# record_run for the winning screen to announce (§5), and cleared by the next.
var last_run_unlocked: int = -1

func _fracture_record(c: String) -> Dictionary:
	if not fracture_log.has(c):
		fracture_log[c] = {}
	return fracture_log[c]

# The highest Fracture `character_id` has won a run at, or -1 for none. A win
# from before Fractures existed counts as Fracture 0 (§8): the character has
# beaten the game, and making them do it again to open Fracture 1 would be a
# chore rather than a step.
func fracture_best(character_id) -> int:
	var rec: Dictionary = fracture_log.get(String(character_id), {})
	if rec.has("best"):
		return int(rec["best"])
	return 0 if character_amulet_wins(character_id) > 0 else -1

# --- the ladder, per PLAYER (docs/players-design.md §2) ---------------------------
#
# player id -> {"best": int, "pick": int, "won_<level>": int}
#   best   the highest Fracture a run was WON at as this player, custom runs aside.
#          What unlocks the next level and what the player's 🏆 shows.
#   pick   the level last chosen for them, which the next run starts at.
#   won_N  runs won at level N, for the stats.
#
# THE BASIC PLAYER INHERITS THE OLD LADDER. Until 13 Nov 2026 each character had
# its own; a profile from then has the basic player start at the highest level
# ANY character had unlocked (the owner's call), read lazily off the character
# records until the basic player's own first win writes a record of its own.
var player_fracture_log: Dictionary = {}
# The player the last run was started as, so the player select opens on them.
var last_player: String = ""

func _player_record(p: String) -> Dictionary:
	if not player_fracture_log.has(p):
		player_fracture_log[p] = {}
	return player_fracture_log[p]

# The highest Fracture `player_id` has won a run at, or -1 for none.
func player_fracture_best(player_id) -> int:
	var rec: Dictionary = player_fracture_log.get(String(player_id), {})
	if rec.has("best"):
		return int(rec["best"])
	if StringName(player_id) == Data.BASIC_PLAYER:
		return _legacy_ladder_best()
	return -1

# The best any CHARACTER reached on the old per-character ladder, the backfill for
# the basic player. A won run from before Fractures counts as 0 (fracture_best).
func _legacy_ladder_best() -> int:
	var best: int = -1
	for c in _legacy_character_ids():
		best = maxi(best, fracture_best(c))
	return best

# Every character an old ladder could be on: the ones with a record, and the
# roster (whose won runs in the history count at Fracture 0 without one).
func _legacy_character_ids() -> Array:
	var ids: Dictionary = {}
	for c in fracture_log.keys():
		ids[String(c)] = true
	for ch in Data.all_characters2():
		ids[String(ch.id)] = true
	return ids.keys()

# The highest level `player_id` may start a run at: one past their best win, or 0
# before their first. A test profile (Settings.unlock_everything) has every level.
func player_fracture_unlocked(player_id) -> int:
	if Settings.unlock_everything:
		return Fracture.MAX
	return mini(player_fracture_best(player_id) + 1, Fracture.MAX)

# The level the next run as `player_id` starts at: the last one picked, held to
# what is unlocked. The basic player's first read falls back to the highest pick
# any character had.
func player_fracture_pick(player_id) -> int:
	var p := String(player_id)
	var rec: Dictionary = player_fracture_log.get(p, {})
	var pick: int = int(rec.get("pick", 0))
	if not rec.has("pick") and StringName(p) == Data.BASIC_PLAYER:
		for c in fracture_log.keys():
			pick = maxi(pick, int((fracture_log[c] as Dictionary).get("pick", 0)))
	return clampi(pick, 0, player_fracture_unlocked(p))

func set_player_fracture_pick(player_id, level: int) -> void:
	var p := String(player_id)
	if p == "":
		return
	_player_record(p)["pick"] = clampi(level, 0, player_fracture_unlocked(p))
	save_data()
	changed.emit()

# Runs won as `player_id`, by Fracture: {level: count}. The basic player, until
# it has a record of its own, adds up the characters' old ones.
func player_fracture_wins(player_id) -> Dictionary:
	var out: Dictionary = {}
	var p := String(player_id)
	var rec: Dictionary = player_fracture_log.get(p, {})
	if rec.is_empty() and StringName(p) == Data.BASIC_PLAYER:
		for c in _legacy_character_ids():
			var w: Dictionary = fracture_wins(c)
			for lv in w:
				out[lv] = int(out.get(lv, 0)) + int(w[lv])
		return out
	for key in rec.keys():
		if String(key).begins_with("won_"):
			out[int(String(key).substr(4))] = int(rec[key])
	return out

# Runs won as `character_id` on the OLD per-character ladder, by Fracture:
# {level: count}. Only the basic player's backfill reads it now. Wins from before
# Fractures existed count at 0, the history's own count of them.
func fracture_wins(character_id) -> Dictionary:
	var out: Dictionary = {}
	var rec: Dictionary = fracture_log.get(String(character_id), {})
	for key in rec.keys():
		if String(key).begins_with("won_"):
			out[int(String(key).substr(4))] = int(rec[key])
	if out.is_empty() and character_amulet_wins(character_id) > 0:
		out[0] = character_amulet_wins(character_id)
	return out

# The character's wins summed over their REPEAT wins' levels, for their XP.
func character_repeat_win_fractures(character_id) -> int:
	var rec: Dictionary = fracture_log.get(String(character_id), {})
	return maxi(0, int(rec.get("fracture_sum", 0)) - int(rec.get("first_fracture", 0)))

func _character_game_sum(character_id, field: String) -> int:
	var n: int = 0
	var games: Dictionary = character_game_log.get(String(character_id), {})
	for g in games.keys():
		n += int((games[g] as Dictionary).get(field, 0))
	return n

# EVERY distinct goal beaten playing as `character_id`, wherever it was beaten,
# grouped by kind in GOAL_KINDS order the way goals_at groups a game's:
# kind -> [{"key", "label", "done"}], sorted by label. Read from three records,
# so an older save counts what it already holds: the enemies and bosses
# (character_enemy_log), the character's own level-ups (levelup_log, which has
# always said who levelled where), and everything since character ranks
# (character_goal_log).
func character_goals(character_id) -> Dictionary:
	var c := String(character_id)
	var out: Dictionary = {}
	if c == "":
		return out
	for e in character_enemy_log.get(c, {}).keys():
		var beaten: int = int(character_enemy_log[c][e].get("beaten", 0))
		if beaten <= 0:
			continue
		var is_boss: bool = Data.get_boss(StringName(e)) != null
		var enemy: GoalEnemyData = Data.get_goal_enemy_any(StringName(e))
		_add_goal(out, "boss" if is_boss else "enemy", String(e),
			enemy.display_name if enemy != null else String(e).capitalize(), beaten, "")
	var logged: Dictionary = character_goal_log.get(c, {})
	for kind in logged.keys():
		for key in logged[kind].keys():
			var entry: Dictionary = logged[kind][key]
			_add_goal(out, String(kind), String(key), String(entry.get("label", key)),
				int(entry.get("done", 0)), "")
	# The character's own level-ups from before character_goal_log: levelup_log
	# has always kept them, so an old save's count. Once, like any goal.
	var own: int = 0
	for g in levelup_log.keys():
		var entry: Dictionary = levelup_log[g].get(c, {})
		own += int(entry.get("levels", 0)) - int(entry.get("masked", 0))
	var logged_own: bool = (logged.get("character", {}) as Dictionary).has(c)
	if own > 0 and not logged_own:
		_add_goal(out, "character", c, _character_name(c), own, "")
	var ordered: Dictionary = {}
	for kind in GOAL_KINDS:
		if out.has(kind):
			var rows: Array = out[kind]
			rows.sort_custom(func(a, b): return String(a["label"]) < String(b["label"]))
			ordered[kind] = rows
	return ordered

# One goal on `c`'s record. Enemies and bosses are character_enemy_log's, so
# they are never written here.
func _add_character_goal(c: String, kind: String, key: String, label: String) -> void:
	if c == "" or key == "" or not (kind in GOAL_KINDS) or kind == "enemy" or kind == "boss":
		return
	if not character_goal_log.has(c):
		character_goal_log[c] = {}
	if not character_goal_log[c].has(kind):
		character_goal_log[c][kind] = {}
	var entry: Dictionary = character_goal_log[c][kind].get(key, {"done": 0, "label": label})
	entry["done"] = int(entry.get("done", 0)) + 1
	if label != "":
		entry["label"] = label
	character_goal_log[c][kind][key] = entry

func _character_name(c: String) -> String:
	var ch: CharacterData = Data.get_character2(StringName(c))
	return ch.display_name if ch != null else c.capitalize()

# Shared ordering for the log lists: the biggest tally first, ties by id, so the
# panels read the same way whichever log they are drawn from.
func _sort_log(rows: Array, key: String) -> void:
	rows.sort_custom(func(a, b):
		if int(a[key]) != int(b[key]):
			return int(a[key]) > int(b[key])
		return String(a["id"]) < String(b["id"]))

func run_count() -> int:
	return runs.size()

func save_data() -> bool:
	var f := FileAccess.open(save_path(), FileAccess.WRITE)
	if f == null:
		push_error("[GameStats] could not open '%s' for write" % save_path())
		return false
	f.store_string(JSON.stringify(
		{"games": stats, "deck_wins": deck_wins, "runs": runs,
		 "enemy_log": enemy_log, "levelup_log": levelup_log,
		 "status_goal_log": status_goal_log,
		 "character_enemy_log": character_enemy_log, "goal_log": goal_log,
		 "character_game_log": character_game_log,
		 "character_goal_log": character_goal_log,
		 "donation_bank": donation_bank_total, "donation_best": donation_best_total,
		 "last_rifts": last_rifts,
		 "last_starts": last_starts, "note_card": note_card,
		 "fracture_log": fracture_log,
		 "player_fracture_log": player_fracture_log, "last_player": last_player,
		 "seen": seen,
		 "achievements": achievements,
		 "runs_played": runs_played, "runs_won": runs_won,
		 "loot_uses": loot_uses_total, "effect_charges": effect_charges_total,
		 "evolutions": evolutions}, "  "))
	return true

# --- the Donation Machine's bank -------------------------------------------
#
# Gold fed to a Donation Machine (docs/object-sheet-authoring.md), and the only
# number in this build that is deliberately NOT about the current run. It lives
# here rather than on GameState for exactly that reason: GameState.reset_run
# wipes the run, and a bank you can empty by starting a new one is not a bank.
#
# Isaac's works the same way, and the machine's 999 ceiling is the reason to have
# a lifetime counter at all — at a coin a time it is a number you fill over many
# runs, or blow up for pocket change in one.
var donation_bank_total: int = 0
# The highest the bank has ever stood. What Isaac's shop unlocks by (§14.6): a
# level reached stays reached, so bombing the bank back down takes nothing away.
var donation_best_total: int = 0


func donation_bank() -> int:
	return donation_bank_total

func donation_best() -> int:
	return donation_best_total


# Add (or, with a negative amount, take) and persist immediately. Written on
# every coin because the alternative is losing the bank to a crash, and a bank
# that sometimes forgets is worse than no bank.
func add_to_donation_bank(amount: int) -> void:
	if amount == 0:
		return
	donation_bank_total = maxi(0, donation_bank_total + amount)
	donation_best_total = maxi(donation_best_total, donation_bank_total)
	save_data()
	changed.emit()


# --- lifetime counts for the loot achievements (docs/achievements.md) ---------
#
# Two numbers nothing else keeps, both added for an achievement (the owner, 29 Nov
# 2026): how many pieces of LOOT have been used (Ancient Recall), and how many times
# an EFFECT has charged something (Hairpin). Saved deferred, once a frame, the way
# a sighting is (`_flush_seen`): a use is a press, and a press should not write the
# whole stats file twice.
var loot_uses_total: int = 0
var effect_charges_total: int = 0
var _counts_save_due: bool = false

# One piece of loot used — a card, potion, scroll, wand or weapon from the pack
# (LootSystem.use_loot's three doors). Not a relic active, and not an echo.
func note_loot_use() -> void:
	loot_uses_total += 1
	_counts_changed()

# One EFFECT that charged something, however many charges it put on (the owner,
# 29 Nov 2026: Bloodletting's three is one time). Its four doors are the effects
# that charge a thing — CardSystem.charge_chosen (a card, the Camp),
# EffectSystem's charge_random (a penny, a Hairpin), PillSystem's `charge` op and
# the loot modal's charge picker. The charge every game hands out at its end, a
# weapon's own goal and a food's count are not effects and do not come here.
func note_effect_charge() -> void:
	effect_charges_total += 1
	_counts_changed()

# How many times each weapon has been MADE by an evolution, by the weapon's id
# (`soul_eater` -> 2). What "Evolve into Soul Eater" counts (Poe Ratcho's unlock,
# the owner, 29 Nov 2026). Counted from 29 Nov 2026 on.
var evolutions: Dictionary = {}

func record_evolution(weapon_id) -> void:
	var key := String(weapon_id)
	evolutions[key] = int(evolutions.get(key, 0)) + 1
	_counts_changed()

func evolution_count(weapon_id) -> int:
	return int(evolutions.get(String(weapon_id), 0))

func _counts_changed() -> void:
	if not _counts_save_due:
		_counts_save_due = true
		_flush_counts.call_deferred()

func _flush_counts() -> void:
	if not _counts_save_due:
		return
	_counts_save_due = false
	save_data()
	changed.emit()

# Runs WON, custom runs left out — they are practice, and practice unlocks nothing
# (the Fracture ladder's rule). Read off every player's ladder, which the basic
# player backfills from the old per-character one, so an old profile's wins count.
func runs_won_counted() -> int:
	var n: int = 0
	var ids: Array = []
	for p in Data.all_players():
		ids.append(String((p as PlayerData).id))
	for p in player_fracture_log.keys():
		if not ids.has(String(p)):
			ids.append(String(p))
	for p in ids:
		for lv in player_fracture_wins(p).values():
			n += int(lv)
	return n


func load_data() -> void:
	stats = {}
	deck_wins = {}
	runs = []
	enemy_log = {}
	levelup_log = {}
	status_goal_log = {}
	character_enemy_log = {}
	character_game_log = {}
	character_goal_log = {}
	goal_log = {}
	donation_bank_total = 0
	donation_best_total = 0
	last_rifts = []
	last_starts = []
	note_card = {}
	fracture_log = {}
	player_fracture_log = {}
	last_player = ""
	seen = {}
	achievements = {}
	runs_played = 0
	runs_won = 0
	loot_uses_total = 0
	effect_charges_total = 0
	evolutions = {}
	if not FileAccess.file_exists(save_path()):
		return
	var f := FileAccess.open(save_path(), FileAccess.READ)
	if f == null:
		return
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return
	# Current shape nests games under "games"; older files were the bare
	# game dictionary. Both parse — a game will never be named "games".
	if json.data.has("runs") and typeof(json.data["runs"]) == TYPE_ARRAY:
		runs = json.data["runs"]
	runs_played = maxi(runs.size(), int(json.data.get("runs_played", 0)))
	var won_in_history: int = runs.filter(func(r) -> bool:
		return r is Dictionary and bool(r.get("won", false))).size()
	runs_won = maxi(won_in_history, int(json.data.get("runs_won", 0)))
	# Counted from 29 Nov 2026 on: an older profile starts them at 0.
	loot_uses_total = maxi(0, int(json.data.get("loot_uses", 0)))
	effect_charges_total = maxi(0, int(json.data.get("effect_charges", 0)))
	if typeof(json.data.get("evolutions")) == TYPE_DICTIONARY:
		for wid in json.data["evolutions"].keys():
			evolutions[String(wid)] = maxi(0, int(json.data["evolutions"][wid]))
	if json.data.has("enemy_log") and typeof(json.data["enemy_log"]) == TYPE_DICTIONARY:
		enemy_log = json.data["enemy_log"]
	# Both added after the file format existed, so an older save simply has
	# neither key and starts them empty rather than migrating.
	if json.data.has("levelup_log") and typeof(json.data["levelup_log"]) == TYPE_DICTIONARY:
		levelup_log = json.data["levelup_log"]
	if json.data.has("status_goal_log") and typeof(json.data["status_goal_log"]) == TYPE_DICTIONARY:
		status_goal_log = json.data["status_goal_log"]
	if json.data.has("character_enemy_log") and typeof(json.data["character_enemy_log"]) == TYPE_DICTIONARY:
		character_enemy_log = json.data["character_enemy_log"]
	if json.data.has("character_game_log") and typeof(json.data["character_game_log"]) == TYPE_DICTIONARY:
		character_game_log = json.data["character_game_log"]
	if json.data.has("character_goal_log") and typeof(json.data["character_goal_log"]) == TYPE_DICTIONARY:
		character_goal_log = json.data["character_goal_log"]
	if json.data.has("goal_log") and typeof(json.data["goal_log"]) == TYPE_DICTIONARY:
		goal_log = json.data["goal_log"]
	donation_bank_total = maxi(0, int(json.data.get("donation_bank", 0)))
	# A profile from before the best was kept: the bank is the best it can prove.
	donation_best_total = maxi(donation_bank_total, int(json.data.get("donation_best", 0)))
	if typeof(json.data.get("fracture_log")) == TYPE_DICTIONARY:
		for ck in json.data["fracture_log"].keys():
			var rec = json.data["fracture_log"][ck]
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			var clean: Dictionary = {}
			for key in rec.keys():
				clean[String(key)] = int(rec[key])
			fracture_log[String(ck)] = clean
	last_player = String(json.data.get("last_player", ""))
	if typeof(json.data.get("player_fracture_log")) == TYPE_DICTIONARY:
		for pk in json.data["player_fracture_log"].keys():
			var rec = json.data["player_fracture_log"][pk]
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			var clean: Dictionary = {}
			for key in rec.keys():
				clean[String(key)] = int(rec[key])
			player_fracture_log[String(pk)] = clean
	if typeof(json.data.get("seen")) == TYPE_DICTIONARY:
		for kind in json.data["seen"].keys():
			var ids = json.data["seen"][kind]
			if typeof(ids) != TYPE_DICTIONARY or not SEEN_KINDS.has(String(kind)):
				continue
			var clean: Dictionary = {}
			for id in ids.keys():
				clean[String(id)] = true
			seen[String(kind)] = clean
	if typeof(json.data.get("achievements")) == TYPE_DICTIONARY:
		for aid in json.data["achievements"].keys():
			var rec = json.data["achievements"][aid]
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			var held: Array = []
			if typeof(rec.get("held")) == TYPE_ARRAY:
				for k in rec["held"]:
					held.append(String(k))
			achievements[String(aid)] = {"best": int(rec.get("best", 0)),
				"done": bool(rec.get("done", false)), "held": held}
	if typeof(json.data.get("last_rifts")) == TYPE_ARRAY:
		for id in json.data["last_rifts"]:
			last_rifts.append(String(id))
	if typeof(json.data.get("last_starts")) == TYPE_ARRAY:
		for id in json.data["last_starts"]:
			last_starts.append(String(id))
	# JSON reads every number back as a float; the note's are whole.
	if typeof(json.data.get("note_card")) == TYPE_DICTIONARY \
			and Data.get_card(StringName(String(json.data["note_card"].get("id", "")))) != null:
		for key in NOTE_KEYS:
			var v = json.data["note_card"].get(key)
			if v == null:
				continue
			note_card[key] = int(v) if typeof(v) == TYPE_FLOAT else v
	var games: Dictionary = json.data
	if json.data.has("games") and typeof(json.data["games"]) == TYPE_DICTIONARY:
		games = json.data["games"]
		var dw = json.data.get("deck_wins", {})
		if typeof(dw) == TYPE_DICTIONARY:
			for ck in dw.keys():
				if typeof(dw[ck]) == TYPE_ARRAY:
					var ids: Array = []
					for d in dw[ck]:
						ids.append(String(d))
					deck_wins[String(ck)] = ids
	for k in games.keys():
		var r: Dictionary = games[k]
		stats[String(k)] = {
			"beaten": int(r.get("beaten", 0)),
			"amulets": int(r.get("amulets", 0)),
			"rifts": int(r.get("rifts", 0)),
			# Kept since game ranks (§20.1) count it. It used to be dropped here,
			# so every perfect was forgotten the next time the file loaded.
			"perfects": int(r.get("perfects", 0)),
		}
		# Fractures (docs/fracture-design.md). Copied only when present, so an
		# older file loads to exactly the record it had.
		for key in ["fracture_sum", "first_fracture", "amulet_best", "custom_amulets",
				"fracture_best"]:
			if r.has(key):
				stats[String(k)][key] = int(r[key])
	# A profile switched to (Profiles calls this) may already have what a lifetime
	# achievement asks for. Not on the first load, which _ready follows up itself.
	if is_node_ready():
		Achievements.check(false)
