extends Node

# Canonical run-persistent state. Survives between floors, resets on new run.
# Transient per-combat state lives in DeckbuilderCombat (and equivalents)
# and is not stored here.

signal hp_changed(new_hp: int, new_max: int)
signal gold_changed(new_gold: int)
signal stats_changed
signal deck_changed
signal inventory_changed
# Fired when a card permanently evolves into another (EvolutionSystem): carries
# the old + new card ids so id-keyed buff systems can follow the identity change.
signal card_evolved(from_id: StringName, to_id: StringName)
signal current_game_changed(game_id: StringName)
# A status on the PLAYER was applied, ticked, or removed (§13). The checklist and
# the HUD strip rebuild off this; enemy-side statuses ride GameLoop2.loop_changed.
signal player_statuses_changed
# Event goals gained, ticked, resolved or expired.
signal event_goals_changed
# HUNGER moved (docs/players-design.md §4): the header's bar repaints off this.
signal hunger_changed(hunger: int)

# === Identity / progression ===
var character_id: StringName = &""
# The PLAYER this run is played as (docs/players-design.md): picked before the
# character, it carries the run's mechanics (has_mechanic) and the Fracture
# ladder. Saved with the run; a save from before players is the basic player.
var player_id: StringName = &"basic"
# HUNGER (docs/players-design.md §4), 0..HungerSystem.MAX, for a player who has the
# mechanic; 0 and unread for one who does not. The rules are HungerSystem's.
var hunger: int = 0
# True while a run's STARTING kit is being handed over (the character's loadout,
# the genre's starting gear): a weapon made then was not found, so it is not
# rolled unidentified (WeaponSystem.new_entry, docs/players-design.md §5).
var granting_start_kit: bool = false
# The Fracture this run is played at (docs/fracture-design.md), 0..Fracture.MAX.
# Set once, at GameLoop2.start_run, from the player's remembered pick, and
# saved with the run so a Continue resumes at the same level. Read it through
# Fracture.level() / Fracture.at_least().
var fracture: int = 0
# SHOPKEEPERS (docs/games-first-redesign.md §14.6). `donation_best` is the profile's
# best Donation Machine bank as this run STARTED, so a donation counts from the
# next run; `shop_sales` are the percent cuts beaten keepers left (Charon's 20),
# multiplied into every price for the rest of the run, keyed by keeper id so one
# keeper's cut lands once.
var donation_best: int = 0
var shop_sales: Dictionary = {}
var save_name: String = ""
var current_game_id: StringName = &""
var start_game_id: StringName = &""
# Whether this run has been handed its STARTING GEAR yet (START_GEAR, below). Set
# the moment the first game is committed, saved with the run, so a save loaded
# after the start never pays it a second time.
var start_gear_given: bool = false
# A CHARACTER'S STARTING CHOICE still to be asked (CharacterData.starting_loot's
# `choose`, Zagreus's "Choose 1 of 3 Random Weapons"): each entry is an Array of
# rolled pack entries, one of which the player keeps. Rolled at run start by
# grant_starting_loot, asked as the first game is set up (Overworld2.
# _offer_start_choices), saved with the run until then.
var pending_start_choices: Array = []
# Whether starting gear is paid at all. Always on in the game; the GUT suite turns
# it off in `test/pre_run_hook.gd`, because a random chest or weapon riding on
# whichever genre card 0 rolled is noise in every test that is not about the kit,
# and `test_start_panel.gd` turns it back on for the tests that are. Not part of
# the run, so `reset_run` leaves it alone.
var start_gear_enabled: bool = true
var amulet_game_id: StringName = &""
# FRACTURE 10's COLLAPSE (docs/fracture-design.md §7): the Amulet game has been
# beaten and the run is carrying it back to the start. From then on the start is
# the run's destination — read it through goal_game_id(), never amulet_game_id,
# which stays the game the run was a search for (its trophy, its name).
var carrying_amulet: bool = false
var visited_games: Array[StringName] = []
# The run's WALK, in order, with the repeats left in — every game the player has
# stood on, appended the moment they arrive, ending on the game under their feet.
#
# `visited_games` is a SET with an order: it drops a game the second time the run
# reaches it, because its job is "which nodes has this run touched" (the map's
# trail, the atlas's history segments). That makes it the wrong list for drawing
# the road as a JOURNEY — a run that doubles back over a hub four times walked a
# road with four stops on it, and the strip that drew it from `visited_games`
# showed one. This is the list with the doubling-back still in it.
var path_taken: Array[StringName] = []
# WHAT HAPPENED AT EACH STOP, one entry per entry in `path_taken`.
#
# `beaten_games` cannot answer this and never could: it is a SET of ids, so a
# game the run went back to reads as beaten at BOTH stops the moment it is
# beaten at either — and the road draws a stop per visit, which is exactly the
# case that matters. A run that escaped Isaac, came back and cleared it wants two
# different colours on those two covers.
#
# `false` on arrival (see set_current_game), `true` when that visit's game is
# actually beaten (note_game_beaten). Anything still false when the run moves on
# is a stop the player walked away from — a missed goal, an escape, or a
# teleport that passed straight through without playing at all.
var path_beaten: Array[bool] = []
# WHAT WAS ON OFFER AT EACH STOP, one entry per entry in `path_taken`: the games
# the player chose that stop from, in the order they stood (an Array of
# StringName), or [] for a stop that was not chosen from an offering — the start,
# a teleport, a save from before this was kept. The Optimal Path draws the road
# behind you with it, each game in the spot it was picked from (the owner,
# 15 Dec 2026).
var path_offers: Array = []
var beaten_games: Array[StringName] = []
# Every game the run has actually PLAYED — one entry per game, added the moment
# it is reported, whatever the report said. Beaten, failed or walked away from:
# you went there and you played it.
#
# Not the same list as either of its neighbours above, and the difference is the
# point. `visited_games` is the road behind you, written when you LEAVE a game,
# so the game under your feet is never on it. `beaten_games` is your record —
# only the ones you actually cleared. This is "have I been here before", which is
# what the returning-to-a-game Dash is paid for (Overworld2._grant_repeat_dash).
var played_games: Array[StringName] = []
var total_games_beaten: int = 0
# Every game BEATEN since the last camp (scripts/runtime/Camp.gd), one entry per
# win, repeats included: what earns a camp, and what its second card is dealt
# from. Emptied when a camp is made.
var games_beaten_since_camp: Array[StringName] = []
# The camp's cards once they have been dealt (Camp.current_deal), kept until one
# is taken, so backing out of the camp and making it again shows the same two
# rather than a fresh deal. [{id, game}] as Strings; empty when none is dealt.
var camp_deal: Array = []
# Where the run's records stood when this SESSION began — at the run's start
# (empty) or at the last camp (Camp.mark_session). The camp screen reads what
# this session did as the difference.
var session_mark: Dictionary = {}
# Count of games the player has *played* (entered + resolved, win or
# lose), as opposed to beaten.
#
# IT NO LONGER DRIVES THE DIFFICULTY TIER — `spawn_events` does (§19.6). It is
# not vestigial for that: RunOverScreen and the OBS overlay report it,
# EventSystem gates requirements on "games", and SaveSystem derives the autosave
# seed from it. It ticks at every game.
var games_played: int = 0
# HOW MANY GAMES IN A ROW THIS RUN WERE ESCAPED, back to the last one handed in any
# other way (Overworld2.report). What the Abandon Hat asks for: five
# (the `achievements` sheet's Hats row; docs/customization.md §7).
var escape_streak: int = 0
# SPAWN EVENTS — one per game arrival that landed bodies, one per failure spawn,
# regardless of how many bodies each put down (§19.6). This is what the tier
# ladder reads now (RunDifficulty.current_tier).
#
# The point of moving it off `games_played` is that difficulty becomes a
# CONSEQUENCE rather than a clock. A player who clears goals promptly keeps a
# small board and a low tier for far longer than the old count allowed; one who
# fights everything climbs faster than it ever did. (While the node kinds lasted,
# Event and Shop nodes never ticked it; §19.10 retired them.) The ladder used to be something the
# player rode. It is something they steer now, in both directions.
#
# It also means THE TIER CAN STEP MID-GAME, which `games_played` never could: a
# failure spawn is a spawn event and happens on a lost run, so the counter can
# cross a boundary with a game still in play. GameLoop2 grows the board at the
# spawn rather than waiting for the report — see sync_grid_bounds there.
var spawn_events: int = 0
# One number that identifies THIS run, drawn at reset_run and saved with it.
# Anything that has to be stable for a run but different between runs hashes
# against it — the offering's per-slot enemies are the first such thing,
# and it has to survive a save/load, not just an offering redraw.
var run_seed: int = 0

# Combats won this run. Drives the enemy-spawn budget: the first combat of a run
# (count 0) gets the gentle opening budget; see EnemySpawner. Bumped on victory
# via TriggerBus.combat_ended.
var total_combats_completed: int = 0

# Character level. Starts at 1; bumped when the player meets their
# character's level_up_condition on the verification modal (see Overworld's
# level-up flow and CharacterData level-up fields).
var player_level: int = 1

# Whether the most recently beaten game was "perfected" (beaten without
# losing a run). Set by the perfect-game verification step; read by
# perfect-aware items / future systems. Transient — not saved.
var last_game_perfected: bool = false

# === Player vitals ===
var max_hp: int = 75
var hp: int = 75
var max_energy: int = 3

# === Stats ===
# Strength / Dexterity / Intelligence / Charisma drive the derived
# combat statuses (Power / Defense / Arcane / Persistence) and the
# event-roll bonuses. Constitution is roll-only for now. Speed is
# mode-interpreted (extra cards / move speed / tile-move speed) and
# starts at 0 — gained via items / level-up only.
var strength: int = 0
var dexterity: int = 0
var intelligence: int = 0
var charisma: int = 0
var constitution: int = 0
var luck: int = 0
var speed: int = 0

# Harvesting: after beating a game, the player gains gold equal to this
# stat (paid out by Stats on TriggerBus.game_beaten). Item-granted.
var harvesting: int = 0

# === Economy ===
# Gold (docs/games-first-redesign.md §14). RUN-SCOPE: it is never carried between
# runs, so what a run opens with is entirely the character's `start_gold` (3
# across the roster today — exactly one Common item). It is earned a coin at a
# time off defeated enemies (1, or 3 for a boss) and spent at the shops.
#
# The numbers are deliberately tiny. This started at 99 with shop prices in the
# tens, inherited from the combat build; the whole HUD is designed to stay
# glanceable for the OBS companion window (§9), and a purse that fits in one
# digit is the version of that a viewer can read without pausing.
var gold: int = 0

# === Deck / items ===
# Each entry is a CardInstance (runtime wrapper around CardData) — see
# CardInstance.gd in scripts/runtime/. For Phase 1a we'll allow raw
# CardData here too and upgrade to wrappers when upgrades land.
var deck: Array = []
var inventory: Array = []                # Array[ItemData] — each entry is a duplicated Resource (see add_item)
var equipped_weapon: ItemData = null     # Also a duplicated Resource

# Cached sum of every inventory + equipped item's effective_stat_bonuses().
# Stats.get_value() reads this so consumers see base + item bonuses
# without each call site adding the bonus manually. Refreshed by
# _recompute_item_bonuses() whenever inventory mutates or an item is
# upgraded/downgraded. Excludes the health bucket — see _applied_item_*.
var item_stat_bonus: Dictionary = {}

# Fast guard for Stats.get_value: true while any owned item declares a
# stat_mirror (Paper Bag). Refreshed by _recompute_item_bonuses so the hot
# stat-read path can skip the inventory scan entirely when no mirror is owned.
var stat_mirror_active: bool = false

# Rock Bottom: stat-floor machinery. While any owned item declares a
# stat_floor list, the named stats can never read below the highest EFFECTIVE
# value they've ever reached this run (Isaac-style — a temporary buff that
# raises the value gets locked in permanently). stat_floor_active is the cheap
# guard for Stats.get_value's hot path; stat_floor_stats is the union set of
# floored stat ids (String -> true); stat_high_water records the running peaks
# (String -> int) and is persisted across saves.
var stat_floor_active: bool = false
var stat_floor_stats: Dictionary = {}
var stat_high_water: Dictionary = {}

# Cricket's Head: multiplicative stat scaling. While any owned item declares a
# stat_multipliers map, the product of every matching multiplier is applied to
# that stat's effective value (last, after flats/mirror/floor). stat_multiplier_active
# is the cheap hot-path guard; stat_multiplier maps stat id (String) -> float
# product. Rebuilt by _recompute_item_bonuses.
var stat_multiplier_active: bool = false
var stat_multiplier: Dictionary = {}

# Health-bucket stats (max_hp, max_energy) are applied as direct
# deltas to the GameState fields — never through item_stat_bonus — so
# reads of GameState.max_hp / max_energy stay authoritative without
# layering. The _applied_item_* fields remember our running
# contribution so a recompute moves only the delta.
var _applied_item_max_hp: int = 0
var _applied_item_max_energy: int = 0
# Per-verb delta this inventory currently applies to the games-first board verbs
# (a passive +1 Bash). The 2.0 verbs (bash/transmute/scramble/bombs/keys/
# dash/shields) are plain fields the loop spends directly — not read through
# Stats.get_value — so a passive stat_bonus on one is folded straight into the
# field and reversed when the item leaves, tracked here like _applied_item_max_hp.
var _applied_item_verbs: Dictionary = {}
const _ITEM_VERB_STATS := ["bash", "transmute", "scramble", "bombs", "keys", "dash", "shields",
	"block", "push", "game_choices"]

# Jelly (and any future SCALING rule that outputs max_hp): tracked exactly
# like _applied_item_max_hp above, but separately, since it's recomputed by a
# different pass (see _recompute_item_bonuses). Kept apart so a save's base
# max_hp can subtract both contributions independently.
var _applied_scaling_max_hp: int = 0

# Handcuffs: live max_hp ceiling while any owned item has caps_max_hp = true.
# -1 = no cap. Rebuilt every _recompute_item_bonuses call: set to the current
# max_hp the moment a capping item is (or becomes, e.g. on load) owned, held
# fixed while the item stays, cleared the moment none remain. Enforced in
# set_max_hp and the vitals pass below, so it covers every source of max_hp
# growth (level-ups, cards, potions, item scaling) uniformly.
var max_hp_cap: int = -1

# Monotonic id source for ItemData.instance_id. Each call to add_item
# bumps this so duplicated weapon Resources can be paired with their
# granted CardInstance (CardInstance.source_weapon_id) — and so save /
# load can rehydrate the link without name collisions across slots.
var _next_item_instance_id: int = 1

# Run-scope loot counters for the NON-itemized kinds (keys for now). Potions
# and scrolls are concrete entries in `loot_items` below; their counts are
# derived from it by get_loot_count so cards like Alchemize (add_loot "potion")
# and the Backpack keep working unchanged.
var loot: Dictionary = {
	"key": 0,
}

# Concrete loot the player is carrying, in pickup order. Each entry is a
# Dictionary:
#   potion: {"type": "potion", "id": StringName, "rarity": String}
#   scroll: {"type": "scroll", "rarity": String}   (inert stub — the scroll
#           system isn't ported yet, so these list but can't be used)
# Potions are usable only in combat (drink / throw). See PotionSystem.
#
# THE ARRAY IS PICKUP ORDER; WHERE A PIECE SITS IN THE 3x3 IS `pack_slot`
# (docs/games-first-redesign.md §4.3). The two used to be the same thing — slot i
# drew `loot_items[i]` — which meant an arrangement the player could make had to be
# one a dense array could hold, so a piece dragged into the middle of an empty pack
# slid back to the end. An entry now carries the slot it was PUT IN, and the array
# stays the order things were picked up in, which is what `loot_scrolls()`,
# `_drop_loot_of_type` and the toggle's peek all read. See `loot_layout`.
var loot_items: Array = []

# Identification is GLOBAL per potion type (StringName ids). Drinking, throwing,
# or paying to identify a potion reveals EVERY copy of that type for the rest of
# the run. Persisted with the save.
var identified_potion_types: Array[StringName] = []

# Sibling of identified_potion_types for SCROLLS. Reading a scroll (or a Scroll
# of Identify) reveals every copy of that type for the rest of the run; Scroll of
# Amnesia can un-identify them. Unidentified scrolls all share one mystery art
# (scrolls/Unidentified.png) — the art is the same for every scroll, and it is
# the NAME that tells two unknown scrolls apart (scroll_name_map, below). See
# ScrollSystem. Persisted with the save.
var identified_scroll_types: Array[StringName] = []

# Per-run label assignment for UNIDENTIFIED scrolls: scroll id (String) -> the
# meaningless title it introduces itself by this run ("ZELGO MER", "ah bloto
# festr"). Built lazily by ScrollSystem.ensure_names off data/scroll_names.tres,
# which the `scrolls2.0` sheet generates.
#
# THIS IS THE SCROLL'S WHOLE MASK, where a potion's is a bottle colour and a
# pill's is a capsule. Every unidentified scroll wears the same parchment, so
# without a per-run name the pack showed a row of identical "Unidentified Scroll"
# entries and the only way to tell them apart was to read one. Persisted, so a
# reloaded run keeps the labels the player has been learning.
var scroll_name_map: Dictionary = {}

# Per-run bottle-colour assignment for UNIDENTIFIED potions: potion id (String)
# -> an "Unidentified_<Color>" art base. Built lazily by PotionSystem so an
# unknown potion always shows the same mystery bottle within a run (and a
# different one next run). Persisted so a reloaded run keeps its colours.
var potion_color_map: Dictionary = {}

# Per-run MATERIAL assignment for UNIDENTIFIED wands: wand id (String) -> one of
# WandSystem.MATERIALS ("Oak_NetHack"). The potions' rule at a wider ratio — 28
# sticks over 4 wands, so 24 are dealt to nothing and knowing three tells you
# nothing about the fourth. Built lazily by WandSystem and persisted, so a reloaded
# run keeps the alphabet the player has been learning.
var wand_material_map: Dictionary = {}

# ECHO CHAMBER'S MEMORY (§4.3): the loot entries the player has USED, oldest
# first. Run state rather than item state on purpose — the relic reads this, it
# does not carry it, so two Echo Chambers see one history and picking one up
# mid-run reads what the run already did. Written by LootSystem, which is also
# where the ordering rule (nothing echoes itself) lives.
var loot_used_memory: Array = []

# Sibling of identified_scroll_types for PILLS (§4.3). Taking a pill reveals its
# COLOUR for the rest of the run — both doses of it, in both directions, since a
# horse pill is the same capsule at a bigger size. Amnesia's horse dose clears
# this. Persisted with the save.
var identified_pill_types: Array[StringName] = []

# Sibling of identified_potion_types for WANDS (docs/wands-design.md §6.5). One zap
# reveals the type for the rest of the run and covers EVERY charge left in it —
# which is what makes the first zap of an unknown stick worth taking, since the
# five behind it are the reward. Amnesia can clear this like any other alphabet.
# Persisted with the save.
var identified_wand_types: Array[StringName] = []

# THE RUN'S ALPHABET: pill id (String) -> the art base under images2.0/pills/
# ("BlueCyan", whose horse dose is "BlueCyanHorse"). Dealt once per run by
# PillSystem from the 13 colours on disk, which leaves THREE colours unbound —
# the reason a pill can't be deduced by elimination once the other nine are
# known. Persisted, so a reloaded run keeps the alphabet it taught you.
var pill_color_map: Dictionary = {}

# === Temporary (consumable) buffs ===
# Layers on top of base + item bonuses in Stats.get_value(). Populated by
# the `temp_stat` effect when a pill is used; lasts one combat
# (deckbuilder/strategy), one room (action), or until an event closes — then
# cleared by clear_temp_buffs() at the matching boundary.
var temp_stat_bonus: Dictionary = {}

# Live overworld scene, registered while the player is on the map. Lets
# overworld_usable items (Winged Boots) route their item_used effect to the map
# so they can be fired from the backpack / overworld HUD. Null off the map.
var overworld_scene = null

# === Run-scope resources ===
# Skip is removed from the stat set — the only "skip" is the
# verification-screen "didn't play the real game" choice with the
# fixed HP penalty.
var dash_charges: int = 0
var reroll_charges: int = 0
var fov_bonus: int = 0
var discovery: int = 0

# === Games-first redesign (2.0) run-scope resources ===
# The no-combat rework's board-manipulation verbs + consumables (§4) and the
# carry-over Block (§3), all rendered as small ints on the OBS HUD (§9). In a
# 2.0 run, Health / Max Health reuse hp / max_hp (set from the character's
# base_max_hp at run start) and Dash reuses dash_charges above; only these are
# new. Granted via CharacterData start_* loadout, item effects (gain_stat),
# and level-up rewards. All default 0, so combat runs are unaffected.
# TEMPORARY SHIELDS — the armour the game you're playing granted (§3). A game
# hands you GameLoop2.shields_for_game() of them the moment you select it (3, or
# 5 for a Traditional game), and EACH ONE STOPS ONE INSTANCE OF DAMAGE: a
# 3-damage swing breaks one and lands for nothing, and so does a 1-damage one
# (GameLoop2._take_hit). Losing a run does NOT spend them — that costs a turn of
# the board instead (GameLoop2.log_attempt) — so what you carry into the report
# step is what the followers have to get through.
#
# Then they EXPIRE, which is the whole of what the word TEMPORARY is for: they do
# not carry into the next game (GameLoop2.beat_game clears them after the enemies
# have struck and advanced), unless Barricade banks the survivors into
# `bonus_shields` below. No cap.
#
# THE FIELD IS STILL `shields`, and deliberately: it is the key every save is
# written with and the stat name authored content grants (`gain_stat shields 1`
# is Anchor). Renaming it would flip the meaning of that word inside every
# existing save and every .tres that says it — and `bonus_shields` would have to
# take the name it just gave up, so a single missed site would silently fill the
# wrong pool. The player-facing names live in TEMP_SHIELD_NAME / SHIELD_NAME
# below, and every screen reads its words from there.
var shields: int = 0
# SHIELDS — the pool that is not per-game (§4.3). Gained off the board (Balls of
# Steel, horse Full Health) or banked out of a resolved game by Barricade, and
# unlike the temporary ones they do NOT expire: they stay until something breaks
# them, which is what makes one worth saving for the game after next.
#
# Spent LAST: a hit breaks a temporary shield first and only reaches these once
# those are gone. Drawn closest to the player — nearest the portrait on the
# board's hero, and on the header's Health chip, since a pool gained on the
# overworld has to be readable when no board is on screen.
var bonus_shields: int = 0

# ECHO FORM, HELD (docs/loot-passives.md §8): the FIRST piece of loot used in each
# game plays an additional copy for every Echo Form at work in the pack. What that
# needs from the run is how many copyable pieces this game has spent so far, which
# is this — counted by LootSystem._spend (a zap included: it is copied like any
# other use, docs/loot-passives.md §9), zeroed as the game resolves
# (GameLoop2), and saved, so a mid-game reload does not hand the copy out twice.
var loot_uses_this_game: int = 0

# CARDS PLAYED THIS GAME (Finisher, Stack: "for each other card used this game").
# Counted by CardSystem.notify_used — once per card that resolved, a copy from Echo
# Form, Echo Chamber or a Blueprint included — zeroed beside `loot_uses_this_game`
# as the game resolves, and saved with it.
var cards_used_this_game: int = 0

# USABLE ACTIONS TAKEN THIS GAME, for NORMALITY (docs/loot-passives.md §18): every
# relic active fired and piece of pack loot used (a wand's zap and a weapon's swing
# included). The board verbs are NOT actions (the owner, 14 Nov 2026: "let's have
# verbs not count as actions, it's a little complicated").
# Counted whether or not Normality is carried (it may arrive mid-game), zeroed
# beside `loot_uses_this_game` as the game resolves (GameLoop2), and saved.
var actions_this_game: int = 0

# EVERYTHING DESTROYED THIS RUN, oldest first: each piece binned out of the pack or
# off the floor, and each one an effect destroyed (a card's, an enemy's Degradation,
# a scroll burning). One list because destroying a piece IS binning it (the owner,
# 18 Oct 2026). Exhume brings any one of them back. Stored as plain entries without
# a slot, so a piece comes back the way it dropped.
var destroyed_loot: Array = []

# NIGHTMARE'S COPIES, owed at the start of the next game (Slay the Spire's "next
# turn"). Each is an EXACT copy of the piece the card destroyed — upgrades,
# charges, identified or not (the owner, 21 Nov 2026) — kept without a slot, as
# the destroyed pile keeps its pieces. `Overworld2._begin_game` hands them over
# right after starting gear and empties this; saved with the run.
var nightmare_copies: Array = []

# Owe `count` exact copies of `entry` at the start of the next game. A curse is
# never copied (it could not have been destroyed to get here anyway).
func owe_nightmare_copies(entry: Dictionary, count: int) -> void:
	if entry.is_empty() or count <= 0 or is_curse_entry(entry):
		return
	var kept: Dictionary = entry.duplicate(true)
	kept.erase("pack_slot")
	kept.erase("pack_cells")
	kept.erase("rot")
	for i in range(count):
		nightmare_copies.append(kept.duplicate(true))

# Hand over every copy Nightmare owes: the list, emptied here so it pays once.
func take_nightmare_copies() -> Array:
	var out: Array = nightmare_copies.duplicate(true)
	nightmare_copies.clear()
	return out

# How many EXTRA copies of the piece being used are owed right now. Its own reader
# so the loot path never touches the pack directly — the same shape
# `banks_shields()` gives Barricade.
#
# IT IS NOT ECHO CHAMBER. The relic replays THE LAST THREE PIECES USED, a history
# read off the shelf (`loot_echo_depth`); Echo Form copies THE PIECE IN YOUR HAND,
# once a game. Two held Echo Forms (or one and a Blueprint beside it) owe two.
func extra_loot_copies() -> int:
	if loot_uses_this_game > 0:
		return 0
	return LootPassives.total("echo_first_loot")

# THE TWO POOLS' PLAYER-FACING NAMES (§3.2), in one place because they are told
# apart by exactly one fact — whether they survive the game — and a screen that
# invented its own word for either would be describing a third thing.
#
#   `shields`        -> "Temporary Shield"   granted per game, expires with it
#   `bonus_shields`  -> "Shield"             kept until something breaks it
#
# The mapping reads backwards from the field names, which is the cost of not
# renaming the fields (see `shields` above). Everything the player reads goes
# through the helpers below, so the two can never drift apart on screen.
const TEMP_SHIELD_NAME := "Temporary Shield"
const SHIELD_NAME := "Shield"

# "1 Temporary Shield" / "3 Temporary Shields", and the same for the pool that
# stays. `n` is the count; the plural agrees with it.
static func temp_shields_text(n: int) -> String:
	return Plural.count(n, TEMP_SHIELD_NAME)

static func shields_text(n: int) -> String:
	return Plural.count(n, SHIELD_NAME)
var bash: int = 0
# Push (Manager's signature verb, from Raccoin): spend a charge to shove a
# following enemy back one space, delaying its next attack by a game (§7.2) —
# the same timing relief Stun gives, but player-triggered from a charge.
var push: int = 0
var transmute: int = 0
var scramble: int = 0
var bombs: int = 0
var keys: int = 0
# Extra game cards the overworld offers on top of Overworld2.BASE_OFFER_COUNT (the
# base 3 selections, §7). Items / level-ups / future effects raise this through the
# normal stat plumbing ("game_choices"), so widening the offering is a granted
# bonus rather than a rebuilt UI.
var game_choice_bonus: int = 0

# === Statuses 2.0 (docs/games-first-redesign.md §13) ===
# Statuses ON THE PLAYER, as status id -> stack count (X). A BUFF here is an extra
# standing goal on the checklist that pays its reward every game you satisfy it; a
# DEBUFF here bolts its clause onto EVERY enemy's goal and sheds a stack each game
# you complete one. Enemy-side statuses are not here — they belong to a body on the
# board, so they ride on the GameLoop2 stack entry (and its save blob) instead.
#
# Run-scope: cleared by reset_run, saved by SaveSystem. Never write this directly —
# apply_status / remove_status keep the zero-stack entries pruned so "is it on me?"
# is just a `has`.
#
# THESE ARE THE PERMANENT STACKS. Anything with a clock on it lives in the timed
# layer below and is summed on top for every read.
var player_statuses: Dictionary = {}

# THE TIMED LAYER (docs/potions-design.md §5.4) — stacks that expire on their own,
# as [{id: StringName, stacks: int, games: int, shield: int}] in the order they
# were applied. A potion drunk "until the end of the next combat" is a row here
# with `games` 1; `GameLoop2.beat_game` ticks every row down and drops the ones
# that run out, exactly where it burns the tiles down (§17).
#
# A LAYER RATHER THAN A CLOCK ON THE STACK COUNT, because a status can be half
# permanent and half borrowed: a run holding a Dexterity from an item and then
# drinking a Speed Potion has 2 that stay and 5 that go, and one integer cannot
# say that. So every read — status_stacks, status_list, combat_totals — asks
# `effective_statuses()` for permanent + timed, and a row expires WHOLE.
#
# `shield` is what that row's application handed out (§5.5). It is always 0 here:
# Dexterity on the PLAYER hands out nothing when it lands — its player side adds
# to each Shield gain instead (§13.4, `shield_gain_bonus`). The field is on both
# holders' rows so the two layers stay one shape.
var timed_statuses: Array = []

# The instance counter the timed rows are numbered from. EVERY TEMPORARY
# APPLICATION IS ITS OWN THING (§5.4): drinking two potions under Reptile Trinket
# is two borrowed Strengths, not one of six — they each keep their own clock, and
# each is its own row on the checklist, paying its own reward. The number is what
# holds them apart, because the status id cannot: it is the same status twice.
#
# Run-scope, and SAVED with the rows so a claim key written before a reload still
# names the row it named. Never reused within a run — a fresh number per row, so a
# stale key from an expired instance can never land on a new one.
var _next_timed_instance: int = 1

# ---------------------------------------------------------------------------
# Event goals (docs/event-sheet-authoring.md §5)
#
# The objective an EVENT can leave behind after its modal closes. Run-scope, it
# ticks down one per game played, and it lives here rather than on GameLoop2's
# stack because it is not attached to an enemy — an enemy goal is a debt that
# follows you, an event goal is a bonus.
#
#   event_goals  {event, condition, games_left, effects, effects_text}
#                Meet it -> pays `effects`, and it is done. Let it run out ->
#                nothing happens. Removed when met or when games_left hits 0.
#
# There were CURSE GOALS beside it until 14 Nov 2026 — a checklist row you were
# trying not to complete. A curse is a CARD in the pack now (§18 of
# docs/loot-passives.md, and `add_curse_card` below).
# ---------------------------------------------------------------------------
var event_goals: Array = []
# event id -> times fired this run. Events have no per-run cap any more; this is
# the lifetime-of-the-run tally the Collection reads and the shuffle bag's record
# of what has come up.
var events_fired: Dictionary = {}
# THE BAG (EventSystem.roll_for_arrival). event id -> true for every event drawn
# since that rarity last reshuffled — an event does not come round again until
# every other one of its rarity has been seen. Drawing marks an event seen even
# if the player walks straight back out of it: seeing it is what was spent.
var events_seen: Dictionary = {}
# The last event drawn, so a reshuffle cannot hand back the one that just
# emptied the bag. The single thing a fresh bag is not allowed to open on.
var last_event_id: StringName = &""
# game id -> true once that game has paid its event. An event fires after every
# game, but each GAME only ever pays one: walking a loop between two nodes would
# otherwise be an event faucet at a game a pull.
var event_nodes_fired: Dictionary = {}
# DEVIL AND ANGEL DEALS (scripts/runtime/DealRooms.gd, docs/deal-rooms-design.md):
# the Health enemies took this game and this run, the floors and their bosses, the
# deal doors seen, whether a deal was ever paid for, and the room standing open.
# Saved with the event bag (serialize_event_goals).
var deals: Dictionary = DealRooms.fresh()

# ---------------------------------------------------------------------------
# SHOPS (docs/games-first-redesign.md §14). The logic lives in ShopSystem; this
# is the run-scope state it reads and writes, on the same split EventSystem uses.
#
#   WHERE the shops are is the keys of `shops`: a shop stands at a node only
#   once the player has opened one there off a full shop bar (§19.10). It was the
#   ten HUB games, then the Shop node kind; both are retired.
#
#   shops       NODE id -> that node's shop, and it PERSISTS for the whole run:
#                 {"stock": [{item, price, sold}, …], "seen": bool}
#               Buying marks a slot sold rather than removing it, so what is left
#               can be listed on the card's popup next time the node comes around
#               (§14) — a returning player is shopping from the same shelf they
#               left. `seen` is what separates "a shop is here" from "here is
#               what's in it": stock is only quoted once the player has stood in
#               it, so the first visit is still a discovery.
# ---------------------------------------------------------------------------
var shops: Dictionary = {}

# THE SHOP BAR (§19.10). Every enemy defeated fills it by one; when it reaches
# `ShopSystem.bar_target()` the player may open a shop at any game that has none,
# and opening one empties it. Kills past a full bar are lost. Run-scope, saved
# with the shelves.
var shop_bar: int = 0

# THE RUN'S RIFTS (docs/rifts-design.md): [{game, a, b, kind}] as Strings, dealt at
# run start and frozen. The graph lays them
# (RunGraph.set_rifts); this is the copy the save carries. Empty for a run with
# rifts off and for any save written before rifts existed.
var rifts: Array = []

# THE GAMES RIFT KEY CARDS HAVE ALREADY BEEN DEALT THIS RUN: game id (String) ->
# the offering seed that dealt it. A key card's game is never dealt again at
# ANOTHER table this run (the owner, 5 Nov 2026: "i kept getting abyss odyssey"
# — the rift rotation puts the least-used game first, so the same one led every
# table). The seed is kept so a redraw of the SAME table deals the same cards.
# Run-scope, saved.
var key_rift_dealt: Dictionary = {}

# === Phase ===
enum Phase { MENU, OVERWORLD, EVENT, COMBAT, DEAD, ESCAPE, WIN }
var phase: Phase = Phase.MENU

# ---------------------------------------------------------------------------
# Curse-card lifecycles (run scope)
# ---------------------------------------------------------------------------

func _ready() -> void:
	# GameState is the FIRST autoload, so TriggerBus doesn't exist yet during
	# _ready. Defer the connect until every autoload has been added.
	_connect_lifecycle_hooks.call_deferred()

func _connect_lifecycle_hooks() -> void:
	# Guilty (destroy_after_games) and any future game-count lifecycle ticks
	# fire on game_beaten — run-scope, so it counts in every combat mode.
	if not TriggerBus.game_beaten.is_connected(_on_game_beaten):
		TriggerBus.game_beaten.connect(_on_game_beaten)
	# "When a game is selected" — the hook the shield economy hangs on (Anchor's
	# +1 Shield, §3/§8). Run-scope and scene-less, like game_beaten below.
	if not TriggerBus.game_selected.is_connected(_on_game_selected):
		TriggerBus.game_selected.connect(_on_game_selected)
	# Run-scope curse triggers. These fire OUTSIDE combat (a curse is gained on
	# the verification screen, removed in the backpack/an event), so they can't
	# ride the per-combat ItemTriggers path. Route them through the scene-less
	# run-trigger runner instead (Vitality Orb on curse_applied; Golden Beetle
	# on curse_removed / curse_card_removed).
	if not TriggerBus.curse_applied.is_connected(_on_curse_applied):
		TriggerBus.curse_applied.connect(_on_curse_applied)
	if not TriggerBus.curse_removed.is_connected(_on_curse_removed):
		TriggerBus.curse_removed.connect(_on_curse_removed)
	if not TriggerBus.curse_card_removed.is_connected(_on_curse_card_removed):
		TriggerBus.curse_card_removed.connect(_on_curse_card_removed)
	# Potion use is a run-scope hook (fired from PotionSystem in any combat mode),
	# so route it through the scene-less runner like the curse_* hooks (Toy
	# Ornithopter heals on potion_used).
	if not TriggerBus.potion_used.is_connected(_on_potion_used):
		TriggerBus.potion_used.connect(_on_potion_used)
	# Spending a Bomb is a battlefield hook with no combat scene behind it
	# (GameLoop2 is scene-free), so it rides the same run-scope runner as the
	# hooks above — Blood Bombs' +1 Health lands on every bomb thrown.
	if not TriggerBus.bomb_used.is_connected(_on_bomb_used):
		TriggerBus.bomb_used.connect(_on_bomb_used)
	# Two more scene-less battlefield/run hooks on the same runner: a body being
	# defeated (Charm of the Vampire counts them) and the player's Health going
	# down (Piggy Bank pays on it). Both fire outside any combat scene, so the
	# effects behind them must be scene-free — which the 2.0 item set is.
	if not TriggerBus.enemy_killed.is_connected(_on_enemy_killed):
		TriggerBus.enemy_killed.connect(_on_enemy_killed)
	if not TriggerBus.health_lost.is_connected(_on_health_lost):
		TriggerBus.health_lost.connect(_on_health_lost)
	# The purse going UP and a card entering the pack are the same shape of hook
	# again — no scene, one event per payout / per card, and Dragon Fruit's Max
	# Health and Lucky Fysh's Gold on the other end of them (§8.1).
	if not TriggerBus.gold_gained.is_connected(_on_gold_gained):
		TriggerBus.gold_gained.connect(_on_gold_gained)
	if not TriggerBus.card_obtained.is_connected(_on_card_obtained):
		TriggerBus.card_obtained.connect(_on_card_obtained)
	# A logged lost run (§3) is the same shape of hook: no scene, one press of the
	# button, and Ripple Basin's shield on the other end of it.
	if not TriggerBus.run_lost.is_connected(_on_run_lost):
		TriggerBus.run_lost.connect(_on_run_lost)
	# The loot-passive hooks (docs/loot-passives.md §3). Same runner, same shape:
	# no scene, one event per moment, and whatever is held — relic or pack piece —
	# answers from the far end.
	for hook in ["game_won", "shop_entered", "boss_spawned", "loot_used", "card_binned", "card_used",
			"weapon_stunned", "weapon_hit", "weapon_charged", "game_perfected",
			# Envenom's and Noxious Fumes' hooks (22 Nov 2026).
			"enemy_stunned", "enemy_turn_started",
			# Pain, Decay and Regret's hooks (docs/loot-passives.md §18).
			"action_taken", "game_ending",
			# Bundle of Fireworks' (27 Dec 2026).
			"chest_opened"]:
		var sig: Signal = TriggerBus.get(hook)
		# One Callable per hook, kept, so is_connected can recognise it on a second
		# pass (a fresh lambda is a fresh Callable and would connect twice).
		if not _loot_hook_callables.has(hook):
			_loot_hook_callables[hook] = func(ctx: Dictionary): fire_run_item_triggers(hook, ctx)
		if not sig.is_connected(_loot_hook_callables[hook]):
			sig.connect(_loot_hook_callables[hook])
	# THE PACK'S PASSIVES ARE HELD UP BY WHERE THEY SIT (docs/loot-passives.md §4).
	# Every change to the pack — a take, a move, a swap, a use, a bin — already says
	# so on this one signal, so the stat and status grants the pack is holding up are
	# re-derived from it rather than put up and taken down at a dozen write sites.
	if not inventory_changed.is_connected(_on_pack_changed):
		inventory_changed.connect(_on_pack_changed)
	# Combats-won tally drives the enemy-spawn budget (first fight is gentler).
	if not TriggerBus.combat_ended.is_connected(_on_combat_ended_tally):
		TriggerBus.combat_ended.connect(_on_combat_ended_tally)
	# Jelly (deck_tag scaling) keys its max_hp bonus off deck weapon-card
	# count, which isn't covered by the inventory-mutation call sites that
	# already call _recompute_item_bonuses directly. deck_changed fires on
	# every deck mutation (add/remove/weapon pairing), so hook it here once.
	if not deck_changed.is_connected(_recompute_item_bonuses):
		deck_changed.connect(_recompute_item_bonuses)

func _on_combat_ended_tally(ctx: Dictionary) -> void:
	# Dev test combats are exempt so testing never skews the run's spawn budget.
	if bool(ctx.get("dev", false)):
		return
	if bool(ctx.get("victory", false)):
		total_combats_completed += 1

# A game was selected and its shields granted (§3). Owned items hooked on
# "game_selected" fire here — Anchor's +1 Shield lands on top of the grant, so the
# extra try is available for the runs you're about to play.
func _on_game_selected(ctx: Dictionary) -> void:
	fire_run_item_triggers("game_selected", ctx)

func _on_game_beaten(_ctx: Dictionary) -> void:
	# Games-first redesign (2.0): "after beating a game" is the dominant item
	# trigger (Burning Blood +1 Health, Meat on the Bone's conditional heal,
	# docs/games-first-redesign.md §8). game_beaten fires outside any combat
	# scene, so route owned items' game_beaten triggers through the scene-less
	# runner — only scene-free effects (gain_hp / gain_max_hp / gain_chest /
	# gain_stat) are valid here, which is exactly what the 2.0 items use.
	fire_run_item_triggers("game_beaten", _ctx)
	# Charged actives (D6, D10, Red Candle) "recharge over N beats" (§8) — with no
	# combat scenes in the 2.0 loop, a beaten game is the recharge tick.
	#
	# WANDS ARE DELIBERATELY NOT IN THIS (docs/wands-design.md §7). A relic's bar
	# refilling on its own is what makes it a relic — you own it for the run and the
	# only question is how often it fires. A wand's charges are the whole of what
	# you found, and a wand that topped itself up every game would be an infinite
	# one: six Wands of Fire for the price of a slot, and no reason ever to spend
	# the last charge. What DOES reach them is content that deliberately charges
	# things — 48 Hour Energy and anything after it — because that is a cost the run
	# paid for rather than a tick of the clock.
	charge_all_items(1)

func _on_curse_applied(ctx: Dictionary) -> void:
	fire_run_item_triggers("curse_applied", ctx)

func _on_curse_removed(ctx: Dictionary) -> void:
	fire_run_item_triggers("curse_removed", ctx)

func _on_curse_card_removed(ctx: Dictionary) -> void:
	fire_run_item_triggers("curse_card_removed", ctx)

func _on_potion_used(ctx: Dictionary) -> void:
	fire_run_item_triggers("potion_used", ctx)

func _on_bomb_used(ctx: Dictionary) -> void:
	fire_run_item_triggers("bomb_used", ctx)

func _on_enemy_killed(ctx: Dictionary) -> void:
	fire_run_item_triggers("enemy_killed", ctx)

func _on_run_lost(ctx: Dictionary) -> void:
	fire_run_item_triggers("run_lost", ctx)

# The one run hook that can pay in its own currency, so it is the one that has to
# refuse to re-enter: an item answering `gold_gained` with gold of its own would
# otherwise fire itself forever. The grant still lands — it is the second round of
# TRIGGERS that is dropped, not the gold.
var _in_gold_gained := false
func _on_gold_gained(ctx: Dictionary) -> void:
	if _in_gold_gained:
		return
	_in_gold_gained = true
	fire_run_item_triggers("gold_gained", ctx)
	_in_gold_gained = false

func _on_card_obtained(ctx: Dictionary) -> void:
	fire_run_item_triggers("card_obtained", ctx)

func _on_health_lost(ctx: Dictionary) -> void:
	fire_run_item_triggers("health_lost", ctx)
	# The deal rooms' gate: did an ENEMY take Health this game (DealRooms)?
	DealRooms.note_health_lost(ctx)
	# Fortune Necklace and friends shatter here rather than in _take_hit, so the
	# rule holds wherever an enemy's damage is applied from — and so the Shields
	# get their say first: this hook only runs on Health that actually came off.
	if String(ctx.get("source", "")) == HEALTH_SOURCE_ENEMY_ATTACK:
		_destroy_fragile_items()

# Every owned item flagged `destroyed_by_enemy_damage` goes at once — one swing
# that gets through breaks the whole set of trinkets, not the topmost one. Walked
# backwards so removing a slot doesn't shuffle the ones not yet looked at.
func _destroy_fragile_items() -> void:
	for i in range(inventory.size() - 1, -1, -1):
		var it = inventory[i]
		if it is ItemData and it.destroyed_by_enemy_damage:
			Notifications.notify("%s was destroyed." % it.display_name,
				Color(1.0, 0.55, 0.35))
			GameLog.add("%s was destroyed by the hit." % it.display_name,
				Color(1.0, 0.55, 0.35))
			remove_item_at(i)

# Fires every owned item's triggers whose `on:` matches `trigger_name`, with a
# scene-less context (source/target/scene/card = null). The run-scope sibling
# of ItemTriggers.fire — used for hooks that happen outside any combat scene
# (item_acquired, the curse_* hooks). Only scene-free effect handlers
# (gain_max_hp, gain_hp, gain_gold, gain_chest, …) are valid here; combat
# effects (dmg, block, …) silently no-op without a scene.
#
# THE PACK'S PASSIVES ANSWER HERE TOO (docs/loot-passives.md). After the relics,
# every trinket and passive card at work in the pack fires through the very same
# per-trigger code — LootPassives hands each one over as a relic-shaped source —
# so a hook, a gate or an effect means one thing wherever it is written.
#
# GOLD A TRIGGER PAID DOES NOT ROLL THE PACK'S COINS. A Counterfeit Penny doubling
# a Swallowed Penny's coin, or two Counterfeits feeding each other, would make the
# pennies a loop rather than a bonus; so `gold_gained` reached from INSIDE another
# trigger is answered by relics (Dragon Fruit keeps its designed chain off Lucky
# Fysh, §8.1) and by no piece of loot. Only gold the run itself paid — a report, a
# body, an event, a shop, a spent pill — reaches the pennies.
var _trigger_depth: int = 0
var _loot_hook_callables: Dictionary = {}

func fire_run_item_triggers(trigger_name: String, ctx_extras: Dictionary = {}) -> void:
	var nested: bool = _trigger_depth > 0
	_trigger_depth += 1
	# Only the relics that answer this hook, in pack order: the rest have no
	# trigger to fire (_items_answering).
	for item in _items_answering(trigger_name):
		_fire_source_triggers(item, trigger_name, ctx_extras, {})
	if equipped_weapon is ItemData:
		_fire_source_triggers(equipped_weapon, trigger_name, ctx_extras, {})
	if not (nested and trigger_name == "gold_gained"):
		for passive in LootPassives.active():
			_fire_source_triggers(passive["item"], trigger_name, ctx_extras, passive)
	_trigger_depth -= 1
	if _trigger_depth == 0 and _pack_change_owed:
		_pack_change_owed = false
		inventory_changed.emit()

# THE HELD RELICS WITH A TRIGGER ON `trigger_name`, in pack order (the test bot,
# 10 Dec 2026). A hook used to walk every relic held and ask each one; at 2,000
# relics an Old Coin taken with 511 Ultra Duplicators fired gold_gained 512 times,
# a million relics asked to answer a hook a handful of them have. Which relics
# answer which hook is content, fixed before a relic is taken, so it is kept in
# the pack memo until what is held changes. The list is the memo's own: walk it,
# never change it. A relic taken mid-hook is not in it, as it was not in the copy
# of the pack the walk used to take.
func _items_answering(trigger_name: String) -> Array:
	var key: String = "on:" + trigger_name
	if _pack_memo_has(key):
		return _pack_memo[key]
	var out: Array = []
	for it in inventory:
		if not (it is ItemData):
			continue
		for trig in (it as ItemData).triggers:
			if String(trig.get("on", "")) == trigger_name:
				out.append(it)
				break
	_pack_memo_keep(key, out)
	return out

# AN UPGRADE MADE INSIDE A TRIGGER CHAIN SAYS SO ONCE, when the chain is over
# (the test bot, 10 Dec 2026). Warped Tongs upgrades a piece every time a game is
# picked, and each upgrade sent its own `inventory_changed`, whose listeners
# work the whole pack out again (bonuses, pack statuses, ready foods, the page's
# chips): ~16 ms a send at 3,199 relics. A run holding 1,414 Tongs (Rummage
# taken with 511 Ultra Duplicators) froze for 27 s picking a game. Nothing later
# in the chain reads what those listeners work out (a Tongs rolls from the pieces
# themselves, and the pack's passives are read fresh), so the pack says it changed
# once, at the end of the outermost chain. An upgrade made outside any chain (the
# Ominous Forge, the Camp) says so at once, as before.
var _pack_change_owed: bool = false

func note_pack_upgraded() -> void:
	if _trigger_depth > 0:
		_pack_change_owed = true
		return
	inventory_changed.emit()

# One held thing's answer to one hook. `loot` is {} for a relic, or the
# LootPassives.active() row for a piece of the pack (whose `item` is `item`).
func _fire_source_triggers(item: ItemData, trigger_name: String, ctx_extras: Dictionary,
		loot: Dictionary) -> void:
	for trig in item.triggers:
		if String(trig.get("on", "")) != trigger_name:
			continue
		if not _trigger_gates_pass(trig, ctx_extras):
			continue
		if not _loot_gates_pass(trig, ctx_extras, loot):
			continue
		if bool(trig.get("once_per_game", false)) and not _claim_once_per_game(item, loot, trigger_name):
			continue
		if int(trig.get("every", 0)) > 1 \
				and not _count_every(item, loot, trig, LootPassives.every_for(trig, loot)):
			continue
		_run_trigger(item, trig, ctx_extras, loot)

# One trigger that has passed its gates and its count, RUN: the log line, the
# effects, the toast. Split out so a CHARGE landing on a food from outside any hook
# (Charged Penny, 48 Hour Energy) pays through exactly the lines a defeated enemy
# makes it pay through (`charge_loot_entry`).
func _run_trigger(item: ItemData, trig: Dictionary, ctx_extras: Dictionary,
		loot: Dictionary) -> void:
	# A Blueprint copying a Rocket is the BLUEPRINT firing — it is the piece in
	# the player's pack that did something — so it is named and pictured as
	# itself, with what it copied beside the name.
	var label: String = item.display_name
	var art: Texture2D = item.image
	if bool(loot.get("copy", false)):
		var copier: ItemData = LootPassives.proxy(loot["copier"])
		label = "%s (%s)" % [copier.display_name, item.display_name]
		art = copier.image
	if not bool(trig.get("silent", false)):
		GameLog.add("(%s triggers)" % label, Color(0.85, 0.9, 0.7))
	# A hook that names a BODY on the board (Envenom's `enemy_stunned`) hands it on
	# as the effect's target, so `apply_status … target=enemy` lands on that body.
	var hook_target = ctx_extras.get("target")
	var fx_ctx := {
		"source": null, "target": hook_target if hook_target is int else null, "scene": null,
		"card": ctx_extras.get("card"),
		# The owning item — lets a self-referential effect (Unstable
		# Genome's destroy_self) find and remove itself.
		"item": item,
		# What the hook itself said (the entry a loot_used spent, the enemy an
		# enemy_killed defeated), for an effect that answers about it.
		"hook": ctx_extras,
	}
	if not loot.is_empty():
		fx_ctx["loot_entry"] = loot["entry"]
		fx_ctx["loot_source"] = loot["source"]
		fx_ctx["loot_copy"] = bool(loot.get("copy", false))
		if loot.has("bag"):
			fx_ctx["loot_bag"] = int(loot["bag"])
	# AN UPGRADED PASSIVE CARD (After Image, LootUpgrade) grows its trigger's numbers
	# as a played card grows its clauses, and an unidentified one (Retro Bat) is
	# identified the first time it fires — the passive's version of being played.
	# Cards only: a weapon's passive (King Bomber's gold) is not what its upgrade grows.
	var piece = loot.get("entry") if not bool(loot.get("copy", false)) else null
	if not LootUpgrade.is_upgradeable_card(piece):
		piece = null
	if piece != null and WeaponSystem.has_roll(piece):
		WeaponSystem.reveal(piece)
	_begin_trigger_report()
	for effect in trig.get("effects", []):
		EffectSystem.apply(LootUpgrade.grown(piece, effect) if piece != null
			else effect, fx_ctx)
	_end_trigger_report(label, art, fx_ctx)

# The gates about the PIECE a hook names (docs/loot-passives.md §6), both Potion
# Belt's: `if_loot_type` — the spent piece was of this kind — and `if_in_bag` —
# it was spent from one of the cells of the bag doing the firing. `loot` is the
# LootPassives.active() row, which carries `bag` (its index in `pack_bags`) only
# for a bag; anything else asking `if_in_bag` has no cells to be inside, and
# refuses. `ctx.slot` is where the piece was when it was spent (LootSystem._spend).
func _loot_gates_pass(trig: Dictionary, ctx: Dictionary, loot: Dictionary) -> bool:
	if trig.has("if_loot_type"):
		var entry = ctx.get("entry", {})
		if not (entry is Dictionary) \
				or String(entry.get("type", "")) != String(trig["if_loot_type"]):
			return false
	if bool(trig.get("if_in_bag", false)):
		if not loot.has("bag"):
			return false
		# Any bag the piece was in: a big one across two bags is inside each.
		var spent: int = int(ctx.get("slot", -1))
		if spent < 0 or not bags_of_slot(spent).has(int(loot["bag"])):
			return false
	# `if_self` (King Bomber's `weapon_stunned if_self:`): the hook is about THIS
	# piece — the slot it names is this piece's. A relic has no slot and refuses.
	if bool(trig.get("if_self", false)):
		if loot.is_empty() or int(loot.get("slot", -1)) < 0 \
				or int(ctx.get("slot", -2)) != int(loot["slot"]):
			return false
	return true

# `every=N` (Potion Belt's fourth potion, a food's sixth enemy defeated): this
# firing counts, and only every Nth goes through. Counted AFTER every other gate, so
# only the firings that qualified are counted. The count is kept where
# `once_per_game`'s claim is — on the piece doing the firing, so it rides the save
# and carries from game to game — and per trigger, keyed by its position.
#
# `n` is the N this firing counts to, which a food beside other food has lowered
# (LootPassives.every_for). The count is PROGRESS, reset when it pays, rather than
# a remainder: moving a Carrot beside a Cheese turns 4 into 3, and a piece already
# 3 along then pays on this firing rather than wrapping round to zero.
func _count_every(item: ItemData, loot: Dictionary, trig: Dictionary, n: int = 0) -> bool:
	if n <= 0:
		n = int(trig["every"])
	var key: String = LootPassives.count_key(
		"%s#%d" % [String(trig.get("on", "")), item.triggers.find(trig)], loot)
	var holder: Dictionary = loot.get("entry", {}) if not loot.is_empty() else {}
	var counts: Dictionary = holder.get("every_count", {}) if not loot.is_empty() \
		else (item.get_meta("every_count") if item.has_meta("every_count") else {})
	var at: int = int(counts.get(key, 0)) + 1
	# A FOOD'S COUNT IS ITS CHARGES (docs/loot-passives.md §11), so a Fanny Pack it
	# sits in can land this one twice (§12) — the same bonus a charge from outside
	# gets in `charge_loot_entry`.
	if bool(trig.get("charges", false)) and not loot.is_empty() and at < n:
		at += _bag_charge_bonus(int(loot.get("slot", -1)))
	counts[key] = 0 if at >= n else at
	if not loot.is_empty():
		holder["every_count"] = counts
	else:
		item.set_meta("every_count", counts)
	return at >= n

# `once_per_game` (Trading Card): the first firing at a game claims it, and every
# later one at the same game is refused. The claim is kept on the piece DOING the
# firing — a Blueprint copying Trading Card has a once-a-game of its own — and on
# the pack entry, so it rides the save. A relic (Permafrost) keeps it as metadata on
# its slot, one {hook: game serial} the save and the undo both carry.
# "A game" is `games_played`, which ticks once per report.
func _claim_once_per_game(item: ItemData, loot: Dictionary, hook: String) -> bool:
	if not loot.is_empty():
		var entry: Dictionary = loot["entry"]
		var once: Dictionary = entry.get("once_game", {})
		var claim: String = LootPassives.count_key(hook, loot)
		if int(once.get(claim, -1)) == games_played:
			return false
		once[claim] = games_played
		entry["once_game"] = once
		return true
	var claims: Dictionary = relic_claims(item).duplicate()
	if int(claims.get(hook, -1)) == games_played:
		return false
	claims[hook] = games_played
	set_relic_claims(item, claims)
	return true

const RELIC_CLAIMS_META := &"once_game"

static func relic_claims(item: ItemData) -> Dictionary:
	return item.get_meta(RELIC_CLAIMS_META) if item.has_meta(RELIC_CLAIMS_META) else {}

static func set_relic_claims(item: ItemData, claims: Dictionary) -> void:
	if not claims.is_empty():
		item.set_meta(RELIC_CLAIMS_META, claims)
	elif item.has_meta(RELIC_CLAIMS_META):
		item.remove_meta(RELIC_CLAIMS_META)

# --- the picture a trigger leaves (the toast) ------------------------------------
#
# EVERY TRIGGER THAT DID SOMETHING SAYS SO, WITH ITS ART (docs/loot-passives.md §5).
# What it did is read off the run rather than authored: the run resources are
# snapshotted around the effects and the difference is the sentence ("Bloody Penny:
# +1 Health"), plus anything an effect that moves no resource wrote into
# `ctx.did` ("Hairpin: D6 charged"). A trigger that did nothing — a chance that
# missed, a payout of 0 — leaves no toast, which is what keeps a 25% penny from
# announcing itself on the three golds it did nothing for.
#
# NESTED TRIGGERS REPORT ONLY THEIR OWN. Swallowed Penny's coin fires Dragon Fruit
# from inside it; the fruit's toast says "+1 Max Health", and the penny's must not
# say it again, so each report subtracts whatever the reports inside it claimed.
var _trigger_reports: Array = []

func _begin_trigger_report() -> void:
	_trigger_reports.append({"before": run_resource_snapshot(), "inner": {}})

func _end_trigger_report(label: String, art: Texture2D, fx_ctx: Dictionary) -> void:
	var frame: Dictionary = _trigger_reports.pop_back()
	var now: Dictionary = run_resource_snapshot()
	var total: Dictionary = {}
	var parts: Array = []
	for key in now.keys():
		var delta: int = int(now[key]) - int(frame["before"].get(key, now[key]))
		total[key] = delta
		var own: int = delta - int(frame["inner"].get(key, 0))
		if own != 0:
			parts.append("%s%d %s" % ["+" if own > 0 else "", own, key])
	for line in fx_ctx.get("did", []):
		parts.append(String(line))
	if not _trigger_reports.is_empty():
		var parent: Dictionary = _trigger_reports[-1]["inner"]
		for key in total.keys():
			parent[key] = int(parent.get(key, 0)) + int(total[key])
	if parts.is_empty():
		return
	Notifications.notify("%s: %s" % [label, ", ".join(PackedStringArray(parts))],
		Color(0.85, 0.9, 0.7), art, label)

# The gates a run-scope trigger can carry, read against the context the hook was
# fired with. Only `if_goals_met` today (Ripple Basin's `if_goals=0`, §3): the item
# pays out at a game where nothing has been ticked off yet, and not at one where
# the player already has a beat in the bag.
#
# A GATE WHOSE CONTEXT KEY IS ABSENT REFUSES. A gate is a narrowing, so the safe
# reading of "this hook can't answer that question" is "not now" — the alternative
# would have every gated trigger fire freely from any hook that forgot to say.
func _trigger_gates_pass(trig: Dictionary, ctx: Dictionary) -> bool:
	if trig.has("if_goals_met"):
		if not ctx.has("goals_met"):
			return false
		if int(ctx["goals_met"]) != int(trig["if_goals_met"]):
			return false
	# Rocket's `enemy_killed if_boss:` — the defeat was a boss's.
	if bool(trig.get("if_boss", false)) and not bool(ctx.get("boss", false)):
		return false
	# Knight Cap's `game_beaten if_shields:` — a Shield was still standing as the
	# game ended (`shields_left`, put in the context by the report).
	if bool(trig.get("if_shields", false)) and int(ctx.get("shields_left", 0)) <= 0:
		return false
	return true

# --- Curse cards (docs/loot-passives.md §18) --------------------------------
#
# A CURSE IS A CARD IN THE PACK since 14 Nov 2026 (the owner: "get rid of curse
# goals. These curses will now count as cards"). It is a passive piece that does
# whatever its row says from its cell — the first three do nothing but take the
# room — and these are the rules that make it a curse rather than a card:
#
#   * it is never in the ordinary loot drop (Data.roll_card); it arrives only
#     through `add_curse_card`, which puts it on the loot modal to be PLACED;
#   * the player can never take it out of the pack — no bin, no putting it down
#     on the board, no trading it for a piece off the floor, no handing it to an
#     event or a thief (`can_leave_pack`);
#   * one whose row says it is not Movable is PINNED where it was placed, exactly
#     as a cursed weapon is, and the bag it sits in with it (Poor Sleep);
#   * one whose row says it is not Destroyable survives every effect that destroys
#     loot, the Scroll of Remove Curse included (Curse of the Bell).

# --- Normality: the action limit ------------------------------------------------
#
# While a curse with an `action_limit` is carried, the player may take no more than
# that many USABLE ACTIONS each game: relic actives and all pack loot, 3 in total,
# per game. The board verbs were in it for one commit and came out (the owner,
# 14 Nov 2026). Two of them carried is the smaller limit, not the sum.
#
# Every door asks `can_take_action` BEFORE it spends anything (so a refused press
# costs nothing) and calls `note_action` once the action has gone through.
# `refuse_action` is the asking with the toast attached, for the doors a player
# presses.

# The limit in force: the smallest carried `action_limit`, or 0 for none.
func action_limit() -> int:
	var limit: int = 0
	for e in loot_items:
		var c: CardData = curse_def(e)
		if c != null and c.action_limit > 0:
			limit = c.action_limit if limit == 0 else mini(limit, c.action_limit)
	return limit

func can_take_action() -> bool:
	var limit: int = action_limit()
	return limit <= 0 or actions_this_game < limit

func note_action() -> void:
	actions_this_game += 1
	# Pain's moment (docs/loot-passives.md §18): every usable action, Normality or
	# not.
	TriggerBus.action_taken.emit({})
	# The Use buttons and the relic strip grey out on the action that reaches the
	# limit, so the pack has to redraw.
	if action_limit() > 0:
		emit_signal("inventory_changed")

# The words for "no", shared by the toast and the greyed buttons' tooltips.
func action_limit_text() -> String:
	return "Normality: no more than %d actions this game." % action_limit()

# True — and a toast — when the limit is reached; false when the action may go.
func refuse_action() -> bool:
	if can_take_action():
		return false
	Notifications.notify(action_limit_text(), UITheme.CURSE)
	return true

# The CardData behind a carried entry when it is a curse card, else null.
func curse_def(entry) -> CardData:
	if not (entry is Dictionary) or String((entry as Dictionary).get("type", "")) != "card":
		return null
	var card: CardData = Data.get_card(StringName(String((entry as Dictionary).get("id", ""))))
	return card if card != null and card.is_curse() else null

func is_curse_entry(entry) -> bool:
	return curse_def(entry) != null

# THE KINDS OF CURSE (the owner, 14 Nov 2026: "multiple types of curses that all
# count as curses"). A curse CARD (the `curses` sheet, Type `Card`) and a CURSED
# WEAPON (Retro Bat's Unidentified Equipment, WeaponSystem.is_cursed) are both
# curses: both are counted here, both are listed under Curses, and the Scroll of
# Remove Curse lifts either. Whether a piece is one of them is `is_curse`.
func is_curse(entry) -> bool:
	return is_curse_entry(entry) or WeaponSystem.is_cursed(entry)

# How many curses the pack is carrying, of every kind. The `curses` dynamic source
# (EffectSystem.value_from) counts these.
func curse_count() -> int:
	var n: int = 0
	for e in loot_items:
		if is_curse(e):
			n += 1
	return n

# The curse CARDS alone.
func curse_card_count() -> int:
	var n: int = 0
	for e in loot_items:
		if is_curse_entry(e):
			n += 1
	return n

func has_curse_card(curse_id: StringName) -> bool:
	for e in loot_items:
		if is_curse_entry(e) and StringName(String(e.get("id", ""))) == curse_id:
			return true
	return false

# The carried curse cards an effect is allowed to lift (the Scroll of Remove
# Curse), by index into `loot_items`: every curse that is Destroyable.
func removable_curse_indices() -> Array:
	var out: Array = []
	for i in range(loot_items.size()):
		var c: CardData = curse_def(loot_items[i])
		if c != null and c.destroyable:
			out.append(i)
	return out

# Whether an EFFECT may destroy this piece — a destroying card, an enemy's
# Degradation, the Hunger eating it. Everything except a curse whose row says it
# cannot be destroyed (Curse of the Bell).
func can_destroy(entry) -> bool:
	var c: CardData = curse_def(entry)
	return c == null or c.destroyable

# Whether the piece may leave the pack by any route that is not destruction: the
# bin, the floor, a trade off the floor, an event or a thief taking it. A curse
# never does, and neither does a pinned piece.
func can_leave_pack(entry) -> bool:
	return not is_curse_entry(entry) and not is_pinned(entry)

# A curse card as a carried loot entry. It is a CARD (`type: card`) so every
# surface that draws, names or describes loot already knows how to show it.
static func curse_entry(curse_id: StringName) -> Dictionary:
	return {"type": "card", "id": curse_id, "rarity": "Curse"}

# A curse card is on its way into the pack and has to be PLACED: the page answers
# with the loot modal (Overworld2 -> DropQueue), which will not close until it is
# in. With no listener (headless, tests) `add_curse_card` places it itself.
signal curse_offered(entry: Dictionary)

# The curse cards handed out and NOT YET PLACED, oldest first. A curse waits here,
# rather than in the page's drop queue, for two reasons: the haul screen takes that
# queue over at a report and lets the player walk away from what is on it, which a
# curse must never allow; and it is saved with the run, so a reload asks again
# instead of losing the curse. It leaves the list when it is in the pack
# (`curse_placed`).
var pending_curses: Array = []

# The placement modal put `entry` in the pack: off the waiting list.
func curse_placed(entry: Dictionary) -> void:
	for i in range(pending_curses.size()):
		if StringName(String(pending_curses[i].get("id", ""))) == StringName(String(entry.get("id", ""))):
			pending_curses.remove_at(i)
			return

# HAND OUT A CURSE CARD — every source comes through here: an event's `add_curse`,
# the Calling Bell, Amnesia, the Hexer and the Lacerator. Returns whether a curse
# was dealt (false only for an id that is not a curse, or, headless, a pack with no
# room that cannot be made).
func add_curse_card(curse_id: StringName) -> bool:
	var card: CardData = Data.get_curse_card(curse_id)
	if card == null:
		push_warning("GameState.add_curse_card: unknown curse '%s'" % curse_id)
		return false
	var entry: Dictionary = curse_entry(card.id)
	# The run-wide "a curse landed" hook (the OBS ticker's "Cursed — …").
	TriggerBus.curse_applied.emit({"curse": card})
	if has_connections("curse_offered"):
		pending_curses.append(entry.duplicate(true))
		curse_offered.emit(entry)
		return true
	return place_curse_headless(entry)

# Put a curse card in the pack with nobody to ask: the first free cell, and if the
# pack is full, the LAST piece that is allowed to leave it makes the room (it is
# destroyed — the player "needs to drop something to fit it"). False when every
# cell holds something that cannot leave (other curses, pinned pieces).
func place_curse_headless(entry: Dictionary) -> bool:
	if take_loot_entry(entry):
		return true
	for i in range(loot_items.size() - 1, -1, -1):
		if can_leave_pack(loot_items[i]):
			var piece: String = LootSystem.display_name(loot_items[i])
			destroy_loot_at(i)
			GameLog.add("%s was dropped to make room for %s." % [
				piece, LootSystem.display_name(entry)], UITheme.CURSE)
			return take_loot_entry(entry)
	return false

# A curse card that has RUN ITS COURSE leaves the pack on its own terms — Guilty,
# after five defeated enemies (`remove_self`). Unlike `lift_curse_card` this
# ignores Eternal: the keyword says nothing ELSE can destroy a curse. Not binned
# (no Exhume, no Trading Card). Returns the entry, or {}.
func expire_curse_card(index: int) -> Dictionary:
	if index < 0 or index >= loot_items.size():
		return {}
	var card: CardData = curse_def(loot_items[index])
	if card == null:
		return {}
	var entry: Dictionary = (loot_items[index] as Dictionary).duplicate(true)
	remove_loot_at(index)
	Notifications.notify("%s is gone." % card.display_name, UITheme.CURSE)
	GameLog.add("%s ran its course and left your pack." % card.display_name, UITheme.CURSE)
	TriggerBus.curse_removed.emit({"curse": card})
	return entry

# Lift the curse card at `index` off the run — the Scroll of Remove Curse. Only a
# Destroyable curse comes off; it is not binned (no destroyed pile for Exhume to
# hand back, no Trading Card), because lifting a curse is not throwing a card
# away. Returns the entry that came off, or {}.
func lift_curse_card(index: int) -> Dictionary:
	if index < 0 or index >= loot_items.size():
		return {}
	var card: CardData = curse_def(loot_items[index])
	if card == null or not card.destroyable:
		return {}
	var entry: Dictionary = (loot_items[index] as Dictionary).duplicate(true)
	remove_loot_at(index)
	TriggerBus.curse_removed.emit({"curse": card})
	return entry

# === Chests (item rewards) =================================================
# A "chest" is the project's parlance for an item-reward — the gold-less
# item-choice screen the player opens to pick one item (docs/games-first-
# redesign.md §8.2). Every defeated enemy banks one (GameLoop2._defeat), and
# other sources (Golden Beetle on curse removal, level-up rewards, Unstable
# Genome) grant them too; the overworld redeems them into RewardScreens when
# it's idle, one screen per chest — so beating several enemies in one game pops
# several reward screens in a row.
var pending_chests: int = 0

# Per-chest choice count, one entry per pending chest, in grant order (§8.2:
# Small = 1 / Regular = 2 / Large = 3 / Legendary = 5 items offered). Kept in lock-step with
# pending_chests so the RewardScreen knows how many items to roll for the chest
# it's opening. `pending_chests` stays the authoritative count (tests read it).
var pending_chest_choices: Array[int] = []
# …and the POOL each one draws from, in the same lock-step: "" is the ordinary
# reward pool, a word is a chest only items carrying that tag or pool can come
# out of (the Dark Room's `devil_room` chest, docs/locations-design.md §3). Read off
# `last_chest_pool` by whoever just called take_pending_chest.
var pending_chest_pools: Array[String] = []
var last_chest_pool: String = ""

# MYSTERIOUS MASK (§3.1): the characters whose Level Up condition the player has
# taken on IN ADDITION to their own, in the order they were chosen. Each one is a
# second level-up row on the report, and meeting it pays THAT character's stats
# and reward (grant_level_up's `ch`), not the hero's. Run state, saved with it.
var masked_characters: Array[StringName] = []

# Masks picked up but not yet chosen from. A mask's choice is a popup, and a
# pickup can land somewhere a popup cannot open (a chest on the haul screen, a
# shop mid-report), so it banks here the way a chest banks in pending_chests and
# the overworld opens the choice when it is next idle (Overworld2._redeem_pending_masks).
var pending_masks: int = 0

signal mask_granted

# How many characters a mask offers to choose from.
const MASK_CHOICES := 3

# Bank one mask choice (the `mask_choice` effect).
func grant_mask(count: int = 1) -> void:
	if count <= 0:
		return
	pending_masks += count
	mask_granted.emit()

# The characters a mask offers: random characters who are not the hero and not
# already worn, and who have a condition to give. Fewer than `count` when the
# roster runs short; empty when there is nobody left to offer.
func mask_offer(count: int = MASK_CHOICES, rng: RandomNumberGenerator = null) -> Array:
	var pool: Array = []
	for ch in Data.all_characters2():
		if ch == null or ch.id == character_id or masked_characters.has(ch.id):
			continue
		if ch.level_up_condition.strip_edges() == "":
			continue
		pool.append(ch)
	var r: RandomNumberGenerator = rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.randomize()
	var out: Array = []
	while out.size() < count and not pool.is_empty():
		out.append(pool.pop_at(r.randi() % pool.size()))
	return out

# The player picked `id` off a mask: its condition joins the hero's for the rest
# of the run. Spends one pending mask.
func wear_mask(id: StringName) -> void:
	pending_masks = maxi(0, pending_masks - 1)
	var ch: CharacterData = Data.get_character2(id)
	if ch == null or masked_characters.has(id) or id == character_id:
		return
	masked_characters.append(id)
	Notifications.announce("Mysterious Mask: you can now level up as %s too." % ch.display_name,
		Color(1.0, 0.85, 0.4))
	GameLog.add("Took on %s's Level Up — %s" % [ch.display_name, ch.level_up_condition],
		Color(1.0, 0.85, 0.4))
	stats_changed.emit()

# A mask whose choice found nobody to offer is spent without a pick.
func discard_mask() -> void:
	pending_masks = maxi(0, pending_masks - 1)

# The masked characters as CharacterData, skipping any id the roster lost.
func masked_character_data() -> Array:
	var out: Array = []
	for id in masked_characters:
		var ch: CharacterData = Data.get_character2(id)
		if ch != null and ch.level_up_condition != "":
			out.append(ch)
	return out

# SMELTER (docs/loot-passives.md §16): passive pieces taken OUT of the pack that
# keep working as relics — no slot, no neighbours, saved with the run. Each is the
# pack entry as it was (its counts and once-a-game claims ride along), and
# LootPassives.active() runs it after the bags.
var smelted_loot: Array = []

# The piece the overworld picked for the Smelter about to fire. Set just before
# the item is used and read by its `smelt` effect, so the charge is spent only
# once a piece has been chosen (a cancelled pick costs nothing).
var smelt_target = null

# Whether a piece can go in the Smelter: loot whose passive works ON ITS OWN. A
# piece that works through where it sits (Blueprint's copy, the Whetstone's and
# Duplicator's auras) has no neighbours once it is off the grid, so it would be
# smelted into nothing, and is refused. A weapon is swung, not held.
func can_smelt(entry) -> bool:
	if not LootPassives.is_passive(entry) or LootSystem.is_bag(entry) or is_pinned(entry):
		return false
	# A CURSE IS NEVER SMELTED (the owner, 14 Nov 2026): it would leave the pack and
	# the Smelter would become a way to be rid of one.
	if is_curse_entry(entry):
		return false
	var def: Resource = LootPassives.def_for(entry)
	if LootPassives.copies(def) != "":
		return false
	for field in ["weapon_stun", "weapon_retrigger", "stun_per_food"]:
		var v = def.get(field)
		if v is Dictionary and not (v as Dictionary).is_empty():
			return false
	return true

# The pieces in the pack that could be smelted right now, in slot order.
func smeltable_loot() -> Array:
	var out: Array = []
	for index in LootPassives.carried():
		if can_smelt(loot_items[index]):
			out.append(loot_items[index])
	return out

# Take `entry` out of the pack and keep it working as a relic. False when it is
# not in the pack or cannot be smelted.
func smelt_loot(entry) -> bool:
	if not can_smelt(entry):
		return false
	var index: int = -1
	for i in range(loot_items.size()):
		if is_same(loot_items[i], entry):
			index = i
			break
	if index < 0:
		return false
	loot_items.remove_at(index)
	(entry as Dictionary).erase("pack_slot")
	(entry as Dictionary).erase("pack_cells")
	(entry as Dictionary).erase("rot")
	smelted_loot.append(entry)
	var piece: String = LootSystem.display_name(entry)
	Notifications.notify("Smelter: %s works like a relic now." % piece, Color(1.0, 0.7, 0.35),
		LootPassives.art_for(LootPassives.def_for(entry)))
	GameLog.add("Smelted %s — it works from the shelf now, not the pack." % piece,
		Color(1.0, 0.7, 0.35))
	emit_signal("inventory_changed")
	return true

# Grants `count` chests (item rewards), each offering `choices` items to pick
# from (0 = the RewardScreen's default of BASE_ITEM_CHOICES + Discovery). Banks
# them and announces via chest_granted so the overworld can open the item-choice
# screens.
func grant_chest(count: int = 1, choices: int = 0, pool: String = "") -> void:
	if count <= 0:
		return
	_align_chest_pools()
	pending_chests += count
	for _i in range(count):
		pending_chest_choices.append(choices)
		pending_chest_pools.append(pool)
	Notifications.notify("Gained %d %s%s!" % [count,
		(pool.capitalize() + " ") if pool != "" else "", Plural.word(count, "Chest")],
		Color(1.0, 0.85, 0.4))
	TriggerBus.emit_signal("chest_granted", {"count": count})

# Banks chests whose choice counts were already rolled, one entry a chest, as one
# grant: one toast, one chest_granted (grant_level_ups' rolled sizes).
func _bank_chest_choices(choices: Array) -> void:
	if choices.is_empty():
		return
	_align_chest_pools()
	pending_chests += choices.size()
	for c in choices:
		pending_chest_choices.append(int(c))
		pending_chest_pools.append("")
	Notifications.notify("Gained %d %s!" % [choices.size(),
		Plural.word(choices.size(), "Chest")], Color(1.0, 0.85, 0.4))
	TriggerBus.emit_signal("chest_granted", {"count": choices.size()})

# Banks several chests of DIFFERENT sizes as one grant — what a `[chest reward]`
# pays out (§8.2), where "1 Huge and 1 Small" is one reward rather than two.
# grant_chest takes a single size for the whole batch, so calling it per chest
# would toast the player once per chest and fire chest_granted once per chest for
# something they were promised as one line. Announced once, at the size the reward
# actually was.
func grant_chests(sizes: Array) -> void:
	if sizes.is_empty():
		return
	_align_chest_pools()
	pending_chests += sizes.size()
	for size in sizes:
		pending_chest_choices.append(int(Data.CHEST_SIZE_CHOICES[int(size)]))
		pending_chest_pools.append("")
	Notifications.notify("Gained %s!" % Data.chest_sizes_text(sizes),
		Color(1.0, 0.85, 0.4))
	TriggerBus.emit_signal("chest_granted", {"count": sizes.size()})

# Consumes one banked chest, returning its choice count (0 = screen default),
# or -1 if none were pending. The overworld calls this as it opens each
# item-reward screen.
func take_pending_chest() -> int:
	last_chest_pool = ""
	if pending_chests <= 0:
		return -1
	_align_chest_pools()
	pending_chests -= 1
	if not pending_chest_pools.is_empty():
		last_chest_pool = String(pending_chest_pools.pop_front())
	return int(pending_chest_choices.pop_front()) if not pending_chest_choices.is_empty() else 0

# The pools list is newer than the choices list, and a save (or a test) that set
# the choices alone has no pools to go with them: pad the front with ordinary
# chests so the two stay in step, rather than letting one chest's pool slide onto
# the next.
func _align_chest_pools() -> void:
	while pending_chest_pools.size() < pending_chest_choices.size():
		pending_chest_pools.push_front("")
	while pending_chest_pools.size() > pending_chest_choices.size():
		pending_chest_pools.pop_front()

# Put every private random stream in the game back onto the run's seed.
#
# Most of the game rolls off Godot's GLOBAL stream, which `reset_run` seeds
# directly — but a handful of systems keep a `RandomNumberGenerator` of their own,
# and one made at boot carries a boot-time seed that a run starting later cannot
# reach. Each of them now takes its seed from the global stream, so all this has
# to do is draw them a fresh number in a fixed order once the run's seed is set.
#
# NOT INCLUDED, ON PURPOSE: `Overworld2._rng`. The page owns that one because a
# save restores it (`capture_view_state`), so it is seeded where the run is
# started rather than here — reseeding it from this end would talk over a resume.
func reseed_run_streams() -> void:
	EffectSystem.reseed(randi())

# WHERE THE RUN IS GOING: the Amulet, or the start once the Collapse has the
# player carrying it home. Every route, distance, pressure and goal card asks this.
func goal_game_id() -> StringName:
	return start_game_id if carrying_amulet else amulet_game_id

# The goal in words, for lines like "3 from the Amulet".
func goal_word() -> String:
	return "the start" if carrying_amulet else "the Amulet"

# ---------------------------------------------------------------------------
# Mutation API — UI and combat scenes go through these so signals fire.
# ---------------------------------------------------------------------------

# The run's player, and whether it carries mechanic `m` (PlayerData.MECHANICS).
# Every player rule asks this rather than the player's id, so a second player
# with Hunger needs no code.
func player() -> PlayerData:
	return Data.get_player(player_id)

func has_mechanic(m: StringName) -> bool:
	var p: PlayerData = player()
	return p != null and p.has_mechanic(m)

func reset_run() -> void:
	character_id = &""
	player_id = &"basic"
	hunger = 0
	fracture = 0
	donation_best = 0
	shop_sales = {}
	carrying_amulet = false
	save_name = ""
	current_game_id = &""
	start_game_id = &""
	start_gear_given = false
	pending_start_choices.clear()
	amulet_game_id = &""
	visited_games.clear()
	path_taken.clear()
	path_beaten.clear()
	path_offers.clear()
	beaten_games.clear()
	played_games.clear()
	total_games_beaten = 0
	games_beaten_since_camp.clear()
	camp_deal = []
	session_mark = {}
	games_played = 0
	escape_streak = 0
	spawn_events = 0
	# THE RUN'S SEED, AND THE STREAM IT DEALS. `run_seed` has existed and been
	# saved since the shops needed something stable to hash their stock against,
	# but nothing else read it: every other roll in the game came off Godot's
	# GLOBAL random stream, which is seeded from the clock at boot. So the number
	# in the save described one shop shelf and nothing else, and two runs on the
	# same seed had nothing in common.
	#
	# `seed()` below fixes the global stream to the run's number, which is what
	# turns the seed into the run: `randi()`, `randf()`, `pick_random()` and
	# `shuffle()` are what GameLoop2's enemy rolls, the event bag, the pill and
	# scroll alphabets, the shop stock and the loot tables all draw from. The
	# overworld seeds its own `_rng` from the same number (Overworld2.start_run),
	# and the three systems that keep a private generator seed theirs OUT of the
	# global stream rather than off the clock — so one number reproduces the map,
	# the offering, the drops, the level-ups and the alphabets together.
	#
	# RunConfig hands over the number: the custom-start screen's, or a fresh roll
	# when the player named none. Rolled BEFORE the seeding, since a fresh one has
	# to come off the old stream to be new.
	#
	# This reaches two autoloads registered AFTER this one (RunConfig, and
	# EffectSystem through `reseed_run_streams`), which is safe only because
	# `reset_run` is never called during boot — see the note on `_ready` above,
	# where the same ordering is why the lifecycle hooks are deferred. Do not call
	# this from an autoload's `_ready`.
	run_seed = RunConfig.seed_for_run()
	seed(run_seed)
	reseed_run_streams()
	total_combats_completed = 0
	player_level = 1
	last_game_perfected = false
	max_hp = 75
	hp = 75
	max_energy = 3
	strength = 0
	dexterity = 0
	intelligence = 0
	charisma = 0
	constitution = 0
	luck = 0
	speed = 0
	harvesting = 0
	# Zeroed, not defaulted to a purse: apply_character2 puts the character's
	# start_gold in immediately after, and a run booted without a character
	# should hold nothing rather than a stale number.
	gold = 0
	deck.clear()
	inventory.clear()
	equipped_weapon = null
	_reset_item_tracking()
	loot = {"key": 0}
	loot_items.clear()
	pending_curses.clear()
	pack_bags.clear()
	identified_potion_types.clear()
	identified_scroll_types.clear()
	identified_pill_types.clear()
	identified_wand_types.clear()
	loot_used_memory.clear()
	potion_color_map.clear()
	wand_material_map.clear()
	# …and so are the scrolls' titles, for the same reason: ZELGO MER meant Fire
	# last run and means nothing at all in this one.
	scroll_name_map.clear()
	# The run's pill alphabet is dealt fresh (§4.3) — the same ten pills wear
	# different capsules next run, which is the whole reason learning one is worth
	# anything.
	pill_color_map.clear()
	temp_stat_bonus.clear()
	# overworld_scene is NOT cleared here. It is a SCENE-LIFECYCLE registration
	# (Overworld2 registers on mount and clears it in _exit_tree), not run state —
	# and a run reset happens while that scene is still mounted, since booting a run
	# is the first thing the overworld does. Clearing it here left the whole run
	# with no registered overworld: nothing able to move the run (can_use_scrolls),
	# overworld actives unusable (Ride the Bus), and a save unable to find the
	# screen to capture. The guarded clear_overworld_context is what ends the registration.
	dash_charges = 0
	reroll_charges = 0
	fov_bonus = 0
	discovery = 0
	# Games-first (2.0) resources.
	shields = 0
	bonus_shields = 0
	loot_uses_this_game = 0
	cards_used_this_game = 0
	actions_this_game = 0
	bash = 0
	push = 0
	transmute = 0
	scramble = 0
	bombs = 0
	keys = 0
	game_choice_bonus = 0
	stat_high_water.clear()
	stat_floor_active = false
	stat_floor_stats.clear()
	stat_multiplier_active = false
	stat_multiplier.clear()
	player_statuses.clear()
	timed_statuses.clear()
	_next_timed_instance = 1
	event_goals.clear()
	events_fired.clear()
	events_seen.clear()
	last_event_id = &""
	event_nodes_fired.clear()
	deals = DealRooms.fresh()
	# The machines go with the run too — the jams, what was blown up, what has
	# been spawned. Not the Donation Machine's bank, which is the one thing here
	# that outlives a run on purpose (GameStats).
	ObjectSystem.reset_run()
	# The shops go with the run.
	shops.clear()
	shop_bar = 0
	# The rifts go with the run that was dealt them — the graph goes back to the
	# bare influence map for the next one.
	set_rifts([])
	key_rift_dealt.clear()
	pending_chests = 0
	pending_chest_choices.clear()
	pending_chest_pools.clear()
	masked_characters.clear()
	pending_masks = 0
	smelted_loot.clear()
	destroyed_loot.clear()
	nightmare_copies.clear()
	smelt_target = null
	Notifications.clear()
	phase = Phase.MENU

# Games-first redesign (2.0) run-start loadout applier. A character brings a tiny
# Health, a purse and its starting loot — no stats (docs/players-design.md §3).
# Health / Max Health reuse hp / max_hp. Starting items are acquired through the
# normal add_item path so pickups (Hollow Heart, Lunch, …) fire their
# item_acquired effects. Callers should reset_run() first (GameLoop2.start_run
# does), so this only sets the loadout, not the whole run.
func apply_character2(char_data: CharacterData) -> void:
	if char_data == null:
		return
	character_id = char_data.id
	max_hp = maxi(1, char_data.base_max_hp)
	hp = max_hp
	shields = 0
	bonus_shields = 0
	# The run's whole starting purse (§14) — gold never carries between runs, so
	# there is nothing else for this to add to. Set BEFORE the starting items, so
	# an item that reads gold on pickup sees what the run actually opens holding.
	set_gold(char_data.start_gold)
	# A character brings NO verbs (docs/players-design.md §3): Bash, Dash, Push and
	# the rest open at the 0 reset_run left them at, and come only from what the
	# run finds.

	inventory.clear()
	_reset_item_tracking()
	granting_start_kit = true
	for item_id in char_data.starting_items:
		add_item(Data.get_item2(item_id))
	grant_starting_loot(char_data)
	granting_start_kit = false
	# Pickups may have raised Max Health; open the run at the new full pool.
	hp = max_hp
	emit_signal("stats_changed")
	emit_signal("hp_changed", hp, max_hp)
	emit_signal("inventory_changed")

# STARTING GEAR BY GENRE: what the GAME the run opens on hands over, on top of
# whatever the character starts with. The panel's three genres are therefore
# three different kits, and each start card says which (start_gear_text).
#
#   Action       1 random weapon (empty, as one found is: it loads by playing)
#   Deckbuilder  2 random cards
#   Traditional  3 random unidentified loot and a Scroll of Identify (the
#                owner, 19 Dec 2026), the scroll already known by name: the
#                kit is three mysteries and the one way to solve one of them
#   Strategy     an item chest — pick 1 of 3, the chest a body drops
#
# Every piece is rolled the ordinary way (roll_loot_entry), so starting gear is
# never better than a find. "Unidentified" is not a list of kinds: a piece is
# rolled as ordinary loot and kept only if LootSystem.is_identified says no, so
# a kind added later that starts hidden joins the pool without touching this.
const START_GEAR := {
	GameData.GameType.ACTION: {"loot": "weapon", "count": 1},
	GameData.GameType.DECKBUILDER: {"loot": "card", "count": 2},
	GameData.GameType.TRADITIONAL: {"loot": "unidentified", "count": 3,
		"scroll": IDENTIFY_SCROLL},
	GameData.GameType.STRATEGY: {"chest": 3},
}

# How many rolls an unidentified piece gets before the gear gives up on it. Most
# kinds start hidden, so one roll in ~1.5 lands; 50 is "the catalogue has none".
const UNIDENTIFIED_TRIES := 50

# The kit's line on a start card: "+1 weapon", "+2 cards", …
static func start_gear_text(game_type: int) -> String:
	var g: Dictionary = START_GEAR.get(game_type, {})
	if g.has("chest"):
		return "+1 item chest (pick 1 of %d)" % int(g["chest"])
	if not g.has("loot"):
		return ""
	var n: int = int(g.get("count", 1))
	var text: String
	match String(g["loot"]):
		"weapon": text = "+%s" % Plural.count(n, "weapon")
		"card": text = "+%s" % Plural.count(n, "card")
		"unidentified": text = "+%d unidentified loot" % n
		_: text = "+%d %s" % [n, String(g["loot"])]
	var scroll: ScrollData = Data.get_scroll(g.get("scroll", &""))
	if scroll != null:
		text += ", +1 %s" % scroll.display_name
	return text

# The scroll this genre's kit hands over already known by name, or &"" for none.
# Its type is identified when the kit is given (Overworld2), not when rolled.
static func start_gear_scroll(game_type: int) -> StringName:
	return StringName((START_GEAR.get(game_type, {}) as Dictionary).get("scroll", &""))

# The size of the item chest this genre's kit opens, or 0 for none.
static func start_gear_chest(game_type: int) -> int:
	return int((START_GEAR.get(game_type, {}) as Dictionary).get("chest", 0))

# The kit's loot pieces, rolled — not yet given; the caller seats them.
func roll_start_gear(game_type: int) -> Array:
	var g: Dictionary = START_GEAR.get(game_type, {})
	var out: Array = []
	if not g.has("loot"):
		return out
	for _i in range(maxi(1, int(g.get("count", 1)))):
		var entry: Dictionary = roll_unidentified_entry() \
			if String(g["loot"]) == "unidentified" else roll_loot_entry(String(g["loot"]))
		if entry.is_empty():
			continue
		if String(entry.get("type", "")) == "wand":
			WandSystem.ensure_materials()
		if String(entry.get("type", "")) == "potion":
			PotionSystem.ensure_colors()
		out.append(entry)
	var scroll: ScrollData = Data.get_scroll(g.get("scroll", &""))
	if scroll != null:
		out.append({"type": "scroll", "id": scroll.id, "rarity": scroll.rarity})
	return out

# One piece of ordinary loot that the run does not know yet, or {} if none rolls.
func roll_unidentified_entry() -> Dictionary:
	for _try in range(UNIDENTIFIED_TRIES):
		var entry: Dictionary = roll_loot_entry("loot")
		if not entry.is_empty() and not LootSystem.is_identified(entry):
			return entry
	return {}

# THE LOOT HALF OF A STARTING LOADOUT (CharacterData.starting_loot): a named
# piece ({type, id}) or a fresh roll ({type, count[, tag]} — "1 random joker
# card", "1 random wand"). A weapon starts EMPTY, as one found does: it is loaded
# by playing. Into the pack the ordinary way, so it takes the first free slot.
func grant_starting_loot(char_data: CharacterData) -> void:
	for spec in char_data.starting_loot:
		if not (spec is Dictionary):
			continue
		var kind: String = String(spec.get("type", ""))
		if spec.has("id"):
			var id := StringName(spec["id"])
			match kind:
				"weapon": add_weapon_loot(id, 0)
				"trinket": add_trinket_loot(id)
				"card": add_card_loot(id)
				"wand": add_wand_loot(id)
				"scroll": add_scroll_loot(id)
				"potion": add_potion_loot(id)
				"pill": add_pill_loot(id)
				"bag": add_bag_loot(id)
			continue
		# A CHOICE ("Choose 1 of 3 Random Weapons"): `count` different pieces rolled
		# now, asked about when the first game is set up (pending_start_choices).
		if spec.has("choose"):
			var offer: Array = []
			var ids: Array = []
			for _try in range(maxi(1, int(spec.get("count", 3))) * 10):
				if offer.size() >= maxi(1, int(spec.get("count", 3))):
					break
				var pick: Dictionary = _roll_start_entry(kind, String(spec.get("tag", "")))
				if pick.is_empty() or ids.has(pick.get("id")):
					continue
				ids.append(pick.get("id"))
				offer.append(pick)
			if not offer.is_empty():
				pending_start_choices.append(offer)
			continue
		for _i in range(maxi(1, int(spec.get("count", 1)))):
			var entry: Dictionary = _roll_start_entry(kind, String(spec.get("tag", "")))
			if entry.is_empty():
				continue
			var got: String = String(entry.get("type", kind))
			if got == "wand":
				WandSystem.ensure_materials()
			if got == "potion":
				PotionSystem.ensure_colors()
			if got == "bag":
				auto_place_bag(entry)
				continue
			loot_items.append(_seated(entry))
			_note_loot_gained(loot_items[-1])
	emit_signal("inventory_changed")

# One rolled piece for a starting loadout: `kind` is a loot kind or "loot" (any
# kind), `tag` narrows it to pieces whose sheet row carries that tag ("1 random
# joker card", the Manager's "1 random Coin Loot"). {} when nothing qualifies.
func _roll_start_entry(kind: String, tag: String) -> Dictionary:
	if tag == "":
		return roll_loot_entry(kind)
	if kind == "card":
		return CardSystem.roll_card_loot(null, tag)
	return roll_tagged_loot_entry(tag, kind)

# A piece of loot whose sheet row is tagged `tag`, of `kind` ("loot" for any kind
# that has tags: trinkets, cards, weapons, bags), rarity-weighted over everything
# that qualifies. A weapon no roll may find (Sovereign Blade) and a curse never do.
func roll_tagged_loot_entry(tag: String, kind: String = "loot") -> Dictionary:
	var pool: Array = []
	var any: bool = kind == "loot"
	if any or kind == "trinket":
		pool.append_array(Data.all_trinkets())
	if any or kind == "card":
		pool.append_array(Data.all_cards().filter(func(c): return not c.is_curse()))
	if any or kind == "weapon":
		pool.append_array(Data.all_weapons().filter(func(w): return w.is_findable()))
	if any or kind == "bag":
		pool.append_array(Data.all_bags())
	# Nor a piece an achievement still locks (docs/achievements.md).
	pool = Data.unlocked_only(pool)
	pool = pool.filter(func(d):
		var tags = d.get("tags")
		return tags is PackedStringArray and (tags as PackedStringArray).has(tag))
	if pool.is_empty():
		return {}
	var def: Resource = Data.roll_from_pool(pool)
	if def is WeaponData:
		return WeaponSystem.new_entry(def)
	if def is CardData:
		return WeaponSystem.roll_new({"type": "card", "id": def.id, "rarity": def.rarity})
	if def is BagData:
		return {"type": "bag", "id": def.id, "rarity": def.rarity}
	return {"type": "trinket", "id": def.get("id"), "rarity": def.get("rarity")}

# Clears the bookkeeping that tracks item-granted bonuses and instance ids.
# Shared by reset_run() and apply_character() so the two can't drift apart.
func _reset_item_tracking() -> void:
	item_stat_bonus = {}
	_applied_item_max_hp = 0
	_applied_item_max_energy = 0
	_applied_item_verbs = {}
	_applied_scaling_max_hp = 0
	_flat_item_totals = {}
	_scaling_sources = []
	_applied_pack_statuses = {}
	_applied_conditional_statuses = {}
	max_hp_cap = -1
	_next_item_instance_id = 1
	_gold_spent_accum = 0

# === Incremental-item counter API ===
# Called from ItemTriggers.fire so every combat mode keeps the same counters.

# === Streak API (Dead Eye) ===
# Shared by every combat mode through EffectSystem's streak_hit / streak_reset
# handlers and each scene's attack path. A landed player attack grows the
# streak against the hit target; switching targets or whiffing resets it; the
# streak's count is folded into outgoing player attacks vs the same target.

func set_current_game(id: StringName, offered: Array = []) -> void:
	# Record the game we're leaving so the map's journey trail can show where the
	# player has been (mirrors the old web build's gameState.visitedGames). The
	# first placement (current_game_id == "") and no-op re-sets add nothing.
	if current_game_id != &"" and current_game_id != id and not visited_games.has(current_game_id):
		visited_games.append(current_game_id)
	# The walk, repeats and all (see path_taken). Written on ARRIVAL rather than on
	# departure, so the game under the player's feet is always the last entry and
	# the strip that draws it needs no "…and here" fix-up on the end.
	if id != &"" and current_game_id != id:
		path_taken.append(id)
		# Arriving somewhere is arriving UNBEATEN. It stays that way unless this
		# visit's game is actually beaten, which is what makes a walk-out, a
		# missed goal and a teleport that only passed through all read alike on
		# the road — because to the road they are the same thing.
		path_beaten.append(false)
		# Kept in step with the walk: a save from before this list leaves it
		# short, and it is padded with "not chosen from an offering".
		while path_offers.size() < path_taken.size() - 1:
			path_offers.append([])
		var offer: Array = []
		for o in offered:
			offer.append(StringName(o))
		path_offers.append(offer)
	current_game_id = id
	emit_signal("current_game_changed", id)

# Records that the player BEAT `game_id` this run and reports whether that was a
# REPEAT — a game already on `beaten_games`. Revisiting is legal (the offering is
# drawn from the neighbours of wherever you stand, so a game can come back
# around), and beating one again is worth a Dash (see Overworld2.report).
func note_game_beaten(game_id: StringName) -> bool:
	if game_id == &"":
		return false
	total_games_beaten += 1
	games_beaten_since_camp.append(game_id)
	# THIS VISIT, not this game. The stop being reported is always the one under
	# the player's feet, which is the last entry on the walk — so a game beaten on
	# the second trip leaves the first trip's cover exactly as unbeaten as it was.
	var last: int = path_taken.size() - 1
	if last >= 0 and path_taken[last] == game_id and last < path_beaten.size():
		path_beaten[last] = true
	if beaten_games.has(game_id):
		return true
	beaten_games.append(game_id)
	return false

# True once `game_id` has been beaten at least once this run.
func has_beaten_game(game_id: StringName) -> bool:
	return beaten_games.has(game_id)

# Records that the run PLAYED `game_id` and reports whether it had played it
# before. Called for every report — a missed goal and a walk-out are both games
# you went and played.
func note_game_played(game_id: StringName) -> bool:
	if game_id == &"":
		return false
	if played_games.has(game_id):
		return true
	played_games.append(game_id)
	return false

# True once the run has played `game_id` at all — so the offering can flag it as
# a return, and its Dash bonus, before the player commits.
#
# PLAYED, not beaten. Going back to a game you failed is the same journey back as
# going to one you cleared, and the Dash is paid for making it: what has to be
# earned on the return trip is the goal, not the trip.
func has_played_game(game_id: StringName) -> bool:
	return played_games.has(game_id)

# THE ROAD WALKED, oldest stop first and ending on the game under the player's
# feet — one implementation, because four screens draw this same picture (the
# header strip, the end-of-run verdict, Run History's saved runs, the Atlas) and
# a run that reads as five stops in one place and seven in another is a bug in
# whichever of them the player looked at second.
#
# REPEATS INCLUDED. `path_taken` is the walk; the fall-back below rebuilds the
# best road available from `visited_games` for a save written before the walk was
# recorded, which necessarily has the repeats already dropped.
func walked_path() -> Array[StringName]:
	if not path_taken.is_empty():
		return path_taken.duplicate()
	var out: Array[StringName] = []
	for id in visited_games:
		out.append(StringName(id))
	if current_game_id != &"" and (out.is_empty() or out[out.size() - 1] != current_game_id):
		out.append(current_game_id)
	return out

# WHICH STOPS ON `walked_path()` WERE BEATEN, index for index. Beside it for the
# same reason it exists: several screens draw this road, and a stop that is green
# on one and orange on another is a bug in whichever the player looked at second.
#
# The fall-back is deliberately the weaker answer rather than no answer. A save
# written before per-visit outcomes existed has only `beaten_games` to go on,
# which cannot tell one visit from another — so a game beaten on the second trip
# lights up on the first as well. That is wrong in exactly one case, on old saves
# only, and it beats drawing a whole road as unbeaten.
func walked_outcomes() -> Array[bool]:
	var road: Array[StringName] = walked_path()
	var out: Array[bool] = []
	if not path_taken.is_empty() and path_beaten.size() == path_taken.size():
		out.assign(path_beaten)
		return out
	for id in road:
		out.append(beaten_games.has(id))
	return out

func set_max_hp(new_max: int, heal_to_full: bool = false) -> void:
	# Routes through Stats so Constitution auto-gain fires off the
	# delta. Pass heal_to_full=true to restore HP to the new max
	# (e.g., on level-up). Otherwise current HP is just clamped.
	var old_max: int = max_hp
	var capped_max: int = new_max
	if max_hp_cap >= 0:
		capped_max = mini(capped_max, max_hp_cap)
	# FLOORS AT 0, NOT 1 (the owner, 21 Nov 2026, with the Devil Deals): a run can
	# be down to no Max Health at all and still be alive, standing on its Shields
	# the way Isaac stands on soul hearts. Whether it IS alive is `out_of_health`'s
	# question, asked by GameLoop2's death checks — never by a floor here.
	max_hp = maxi(0, capped_max)
	if heal_to_full:
		hp = max_hp
	else:
		hp = mini(hp, max_hp)
	Stats.note_max_hp_change(max_hp, old_max)
	_sync_conditional_statuses()
	emit_signal("hp_changed", hp, max_hp)
	# SCALING items keyed off max_hp (Beefy Ring) need a refresh whenever
	# the pool moves outside of the inventory-recompute path. Guarded by
	# old_max != max_hp so a no-op set doesn't churn the cache — and, as
	# set_gold is, by there being such an item at all: every Lunch an Ultra
	# Duplicator copied re-added the whole pack's bonuses through here, ~9 ms
	# each in a pack of 3,700 (5 Dec 2026), for a rule no relic carries.
	if old_max != max_hp and scales_with("max_hp"):
		_recompute_item_bonuses()

func change_max_hp(delta: int) -> void:
	set_max_hp(max_hp + delta)

func set_hp(new_hp: int) -> void:
	hp = clamp(new_hp, 0, max_hp)
	_sync_conditional_statuses()
	emit_signal("hp_changed", hp, max_hp)

# `source` names WHAT took the Health, and is passed through to the health_lost
# ctx. Almost nothing needs it — Piggy Bank pays on any loss, which is what
# "whenever" means — but the destructible trinkets (§8.1) break only on an enemy
# attack, and a signal that says "Health went down by 2" cannot tell a swing from
# the bill an event just handed you. HEALTH_SOURCE_ENEMY_ATTACK is the only tag
# with a rule behind it today; the default of "" reads as "some other drain".
const HEALTH_SOURCE_ENEMY_ATTACK := "enemy_attack"
# Damage a STATUS charged (Burn's 3 at the end of a game it went unpaid, §13). It
# resolves on the battlefield like a swing — the tries absorb it, the player's own
# statuses scale it — but nothing swung it, so the destructible trinkets (§8.1)
# survive a burn. A relic that breaks "when an enemy hits you" should not be
# destroyed by a bill the player ran up themselves.
const HEALTH_SOURCE_STATUS := "status"
# DAMAGE THE PLAYER DID TO THEMSELVES that still resolves like a hit (a Shield
# stops it, statuses scale it): a potion quaffed (Explosive Ampoule, Potion of
# Self-Mutilation) and a `take_damage` effect off a card, a curse or a relic
# (Decay). Neither a swing nor a status's bill, so Batsaac's clean game
# (DealRooms) is not spoiled by it — before this tag it rode HEALTH_SOURCE_STATUS
# and a drunk potion shut the deal door as surely as an enemy's hit.
const HEALTH_SOURCE_SELF := "self_damage"
# The Health that comes WITH a bigger pool — the fill half of `gain_max_hp`, which
# hands you a container that arrives full. `source` is otherwise only ever read on
# a LOSS, and this is the one tag on a gain: it is what keeps Rejuvenation Rack
# from doubling it. A container is not a heal (see ItemData.heal_multiplier), and
# a Rack that paid 4 Health for a "+2 Max Health" relic would be an item about
# Max Health items rather than one about healing.
const HEALTH_SOURCE_MAX_HP_FILL := "max_hp_fill"

# IS THE RUN OUT OF HEALTH? Health at 0 is no longer the whole answer (the owner,
# 21 Nov 2026): a player at 0 Health — or at 0 MAX Health, after a Devil Deal took
# the last of it — is still alive while they hold permanent Shields, exactly as
# Isaac lives on soul hearts with no red ones left. Temporary Shields do not count:
# they go at the end of the game whatever happens. Every death check in the run
# asks this, so the rule is one line.
func out_of_health() -> bool:
	return hp <= 0 and bonus_shields <= 0

# How much a Health BILL can take before the run ends: the Health, then the
# Shields behind it (change_hp's fall-through). What EventSystem.is_lethal and the
# deal rooms measure a price against.
func health_and_shields() -> int:
	return maxi(0, hp) + maxi(0, bonus_shields)

func change_hp(delta: int, source: String = "") -> void:
	# Rejuvenation Rack (§8.1): a heal lands at its multiple. Applied HERE, at the
	# one point every gain in the run passes through, so the doubling reaches a
	# pill, a potion, an event's payment and a relic's report payout without any
	# of them knowing the Rack exists. It scales what was ASKED for and lets
	# set_hp cap it as usual, so doubling into a full pool is still a full pool.
	if delta > 0 and source != HEALTH_SOURCE_MAX_HP_FILL:
		delta *= heal_multiplier()
	var before: int = hp
	# A BILL THAT RUNS PAST THE HEALTH COMES OFF THE SHIELDS (the owner, 21 Nov
	# 2026): Isaac's Blood Donation Machine takes a soul heart once the red ones are
	# gone, and so does every self-inflicted loss here — an event's price, a pill,
	# Hunger, a deal. One Shield per point, since a bill is points rather than an
	# instance of damage. An enemy's hit and a status's charge are NOT bills: they
	# met the Shields first in GameLoop2._take_hit, and what got past them (Pierce)
	# is meant to land on Health and nowhere else.
	if delta < 0 and hp + delta < 0 and bonus_shields > 0 \
			and source != HEALTH_SOURCE_ENEMY_ATTACK and source != HEALTH_SOURCE_STATUS \
			and source != HEALTH_SOURCE_SELF:
		var past: int = -(hp + delta)
		var taken: int = mini(past, bonus_shields)
		bonus_shields -= taken
		emit_signal("stats_changed")
	set_hp(hp + delta)
	# "You lost Health" (Piggy Bank, §8.1) — fired on what ACTUALLY came off,
	# not on what was asked for, so a 5-point drain against 2 Health left is one
	# loss of 2 and a drain against 0 is no event at all. Every Health loss in
	# the run funnels through here (an enemy swing's overflow past the Shields,
	# the Health a failed try costs, an event's bill, IV Bag), which is why the
	# hook lives at this choke point rather than on the battlefield: the relic
	# says "whenever", and the overworld is a place Health is lost too.
	if hp < before:
		TriggerBus.health_lost.emit({"amount": before - hp, "source": source})

# GOLD CAN BE NEGATIVE ONLY THROUGH A SHOP (Credit Card, `gold_debt_limit`): a
# purchase passes `debt_ok` and may take it below 0. Everything else stops at 0 —
# or, already in debt, where the debt stands: a loss cannot deepen it and `lose_gold
# all` cannot wipe it. A gain pays it down. A restore (undo) passes `debt_ok` too,
# so it puts back exactly what it saved.
func set_gold(new_gold: int, debt_ok: bool = false) -> void:
	var before: int = gold
	gold = new_gold if debt_ok else max(mini(0, gold), new_gold)
	# A relic that SCALES off Gold (Padding: +1 Max Health per 10 Gold) moves with
	# the purse, both ways, as Brotato's does. Only rescaled when one is owned, and
	# only the scaling: Gold changes nothing else a relic gives.
	if gold != before and scales_with("gold"):
		_rescale_item_bonuses()
	emit_signal("gold_changed", gold)

# Does any owned relic have a `scaling` rule read off run stat `stat`?
func scales_with(stat: String) -> bool:
	var key: String = "scales:" + stat
	if _pack_memo_has(key):
		return _pack_memo[key]
	var found: bool = false
	for it in inventory:
		if found:
			break
		if it is ItemData:
			for rule in (it as ItemData).scaling:
				if String(rule.get("of", "")) == stat:
					found = true
					break
	_pack_memo_keep(key, found)
	return found

# What one `scaling` rule is worth right now (Padding's "+1 max_hp per 10 gold"
# at 25 Gold is 2). The one sum, read by the recompute and by the number drawn on
# the relic, so the two cannot disagree.
func scaling_contribution(rule: Dictionary) -> int:
	var per: int = int(rule.get("per", 0))
	var src_stat: String = String(rule.get("of", ""))
	if per <= 0 or src_stat == "":
		return 0
	var src_amount: int
	if src_stat.begins_with("deck_tag:"):
		src_amount = _count_deck_cards_with_tag(src_stat.substr(9))
	else:
		# Never below 0: a purse in debt (Credit Card) counts as empty, so Padding
		# takes nothing away rather than giving negative Max Health.
		src_amount = maxi(0, int(get(src_stat)))
	@warning_ignore("integer_division")
	return int(rule.get("value", 0)) * (src_amount / per)

# What a scaling relic is giving RIGHT NOW, per stat it scales: its flat bonus to
# that stat plus every rule's worth — Padding at 25 Gold is {max_hp: 3}. What its
# pip on the relic strip shows (PackStrip). {} for a relic with no scaling.
func scaling_now(it: ItemData) -> Dictionary:
	var out: Dictionary = {}
	if it == null or it.scaling.is_empty():
		return out
	var flat: Dictionary = it.effective_stat_bonuses()
	for rule in it.scaling:
		var stat: String = String(rule.get("stat", ""))
		if stat == "":
			continue
		if not out.has(stat):
			out[stat] = int(flat.get(stat, 0))
		out[stat] = int(out[stat]) + scaling_contribution(rule)
	return out

# CREDIT CARD (Balatro, the owner 17 Nov 2026): how far below 0 a shop purchase may
# take Gold — the `gold_debt` of every working piece, summed (a Blueprint beside one
# counts again). 0 without one.
func gold_debt_limit() -> int:
	return LootPassives.total("gold_debt")

func change_gold(delta: int) -> void:
	var before: int = gold
	set_gold(gold + delta)
	# "You obtained gold" (Dragon Fruit, §8.1) — the mirror of the health_lost hook
	# above, and fired on what the purse ACTUALLY took: a payout is one event
	# whatever its size, and a spend is none at all. It lives on `change_gold`
	# rather than on `set_gold` for the same reason health_lost lives on
	# `change_hp`: the run's opening purse and an undo's restore both go through
	# the setter, and neither is gold the player obtained.
	if gold > before:
		TriggerBus.gold_gained.emit({"amount": gold - before})

# Gold-on-hit rider (King Bomber evolution): an attack effect carrying
# gold_on_hit_min/max grants a random amount in that range when it connects with
# an enemy. Shared by all three combat modes so the roll + log live in one place.
# `rng` lets each mode pass its seeded generator; null falls back to a global one.

# Gold the player actively SPENDS (shop purchases, card removal, …). Deducts
# and counts toward Keeper's Sack. Use this — NOT change_gold — wherever the
# player chooses to pay: gold lost to events / curses must not count as
# "spending."
# `into_debt`: the shop's spends, which Credit Card lets go below 0 (ShopSystem
# checks the limit before it calls this).
func spend_gold(amount: int, into_debt: bool = false) -> void:
	if amount <= 0:
		return
	if into_debt:
		set_gold(gold - amount, true)
	else:
		change_gold(-amount)
	_track_gold_spent(amount)

# Keeper's Sack: accumulate gold spent and grant +1 to a random core stat for
# every `gold_spend_stat_per` gold crossed. Cumulative so small spends add up.
var _gold_spent_accum: int = 0

func _track_gold_spent(amount: int) -> void:
	var per: int = _gold_spend_stat_per()
	if per <= 0 or amount <= 0:
		return
	@warning_ignore("integer_division")
	var before: int = _gold_spent_accum / per
	_gold_spent_accum += amount
	@warning_ignore("integer_division")
	var after: int = _gold_spent_accum / per
	var gains: int = after - before
	if gains > 0:
		apply_level_up_stats({"random": gains})
		Notifications.notify("Keeper's Sack: +%d random stat!" % gains, Color(1.0, 0.85, 0.3))

# Smallest positive gold-spend threshold among owned items (Keeper's Sack: 10).
# 0 when no such item is owned.
func _gold_spend_stat_per() -> int:
	var best: int = 0
	for item in inventory:
		if item is ItemData and item.gold_spend_stat_per > 0:
			if best == 0 or item.gold_spend_stat_per < best:
				best = item.gold_spend_stat_per
	return best

# Combined Little Knife multiplier: the player's attacks deal this much extra
# to lower-HP targets. 1.0 when no such item is owned. Read by resolve_damage.
func lower_hp_damage_mult() -> float:
	var mult: float = 1.0
	for item in inventory:
		if item is ItemData and item.lower_hp_damage_mult > 1.0:
			mult *= item.lower_hp_damage_mult
	return mult

# ---------------------------------------------------------------------------
# Level-up
# ---------------------------------------------------------------------------

# Core stats that live as direct GameState fields and can be levelled.
const _LEVEL_UP_DIRECT_STATS := [
	"strength", "dexterity", "intelligence", "charisma",
	"constitution", "luck", "speed",
]
# Ability keys that map onto a differently-named run-scope field.
const _LEVEL_UP_ABILITY_FIELDS := {
	"dash": "dash_charges",
	"reroll": "reroll_charges",
	"fov": "fov_bonus",
	"discovery": "discovery",
	# Games-first (2.0) verbs — map onto same-named GameState fields so both the
	# level-up reward path (apply_level_up_stats) and item grants (grant_run_stat)
	# route "+1 Transmute" etc. correctly (docs/games-first-redesign.md §3.1/§4).
	"bash": "bash",
	"push": "push",
	"transmute": "transmute",
	"scramble": "scramble",
	"bombs": "bombs",
	"keys": "keys",
	# Shields are the per-game tries (§3). "block" is kept as an alias so item
	# Effect columns authored against the old name still land on the right field.
	"shields": "shields",
	"block": "shields",
	# The pool that does not expire (§4.3). Its own field rather than an alias of
	# `shields`, because the two differ in exactly the way that matters: one dies
	# with the game that granted it and one does not.
	"bonus_shields": "bonus_shields",
	# "+1 Game Choices" widens the overworld offering past its base 3 cards (§7).
	"game_choices": "game_choice_bonus",
}
# Stats eligible for the "random" allocation bucket.
const _LEVEL_UP_RANDOM_POOL := ["strength", "dexterity", "intelligence", "charisma"]

# Applies a level-up stat block (see CharacterData.level_up_stats). Returns a
# list of human-readable "+N Stat" strings for logging / notifications. Stat
# changes emit stats_changed; max_hp routes through set_max_hp and heals the
# new pool so a level-up always feels like a full top-up of the gained HP.
#
# `times` pays the block that many times over in one go (grant_level_ups). Every
# stat but Gold is a plain sum, so it is added once, `times` over. GOLD is paid a
# level at a time, because a gain of gold is an EVENT (Dragon Fruit: +1 Max Health
# whenever you obtain gold), and N levels are N gains. The random picks are rolled
# one by one as before and their lines summed per stat. `times` 1 is the block
# exactly as it always was.
func apply_level_up_stats(stats: Dictionary, times: int = 1) -> Array:
	var applied: Array = []
	var touched: bool = false
	times = maxi(1, times)
	for stat in _LEVEL_UP_DIRECT_STATS:
		var v: int = int(stats.get(stat, 0))
		if v != 0:
			if v > 0:
				v += stat_gain_bonus_for(stat)  # Snowball amplifies positive gains
			set(stat, int(get(stat)) + v * times)
			applied.append("+%d %s" % [v * times, _pretty_stat(stat)])
			touched = true
	for key in _LEVEL_UP_ABILITY_FIELDS.keys():
		var av: int = int(stats.get(key, 0))
		if av != 0:
			var field: String = _LEVEL_UP_ABILITY_FIELDS[key]
			set(field, int(get(field)) + av * times)
			applied.append("+%d %s" % [av * times, _pretty_stat(key)])
			touched = true
	var hp_gain: int = max_hp_gain(int(stats.get("max_hp", 0))) * times
	if hp_gain != 0:
		change_max_hp(hp_gain)
		change_hp(hp_gain, HEALTH_SOURCE_MAX_HP_FILL)
		applied.append("+%d Max HP" % hp_gain)
	# Gold gets its own branch rather than a row in _LEVEL_UP_ABILITY_FIELDS: that
	# loop writes its field with set(), and gold has to go through change_gold so
	# gold_changed fires and the purse on screen keeps up.
	var gold_gain: int = int(stats.get("gold", 0))
	if gold_gain != 0:
		for _i in range(times):
			change_gold(gold_gain)
		applied.append("+%d Gold" % (gold_gain * times))
	var random_n: int = int(stats.get("random", 0))
	var picked: Dictionary = {}     # stat -> total, for `times` over 1
	for _i in range(maxi(0, random_n) * times):
		var pick: String = _LEVEL_UP_RANDOM_POOL[randi() % _LEVEL_UP_RANDOM_POOL.size()]
		var amt: int = 1 + stat_gain_bonus_for(pick)  # Snowball amplifies the pick
		set(pick, int(get(pick)) + amt)
		if times == 1:
			applied.append("+%d %s (random)" % [amt, _pretty_stat(pick)])
		else:
			picked[pick] = int(picked.get(pick, 0)) + amt
		touched = true
	for pick in picked:
		applied.append("+%d %s (random)" % [int(picked[pick]), _pretty_stat(pick)])
	if touched:
		emit_signal("stats_changed")
	return applied

# ONE LEVEL, paid in full: the level counter, the character's stat block, and the
# character's own reward type. Returns apply_level_up_stats' "+N Stat" strings.
#
# THE CONDITION IS NOT CONSULTED HERE. Whether a level was EARNED is the caller's
# question — Overworld2 asks it when a game is reported, and Potion of Raise Level
# does not ask it at all (potions-design §7.3, decision #7). That is the whole
# point of the split: a Rare potion pays the run's biggest single reward by firing
# the ordinary path rather than by inventing a payout of its own, and it can only
# do that if the payout is reachable without the condition attached to it.
#
# It also does not roll a BONUS level. Chaining is Overworld2's rule about earning
# several at once, not part of what one level is worth.
#
# `ch` is whose level it is: the hero by default, or a character worn off a
# Mysterious Mask, whose own stats and reward a masked level pays.
func grant_level_up(rng: RandomNumberGenerator = null, ch: CharacterData = null) -> Array:
	if ch == null:
		ch = Data.get_character2(character_id)
	if ch == null:
		return []
	player_level += 1
	# A level is something an achievement counts (Crown: level 10 in one run), and
	# a level-up need not move the pack or the stats, so it asks itself.
	Achievements.check()
	# History only (the owner, 18 Nov 2026): XP landing is shown by the rank bars
	# sliding up from the corner (XpPopup), not by a toast.
	Notifications.notify("▲  %s reached level %d" % [ch.display_name, player_level],
		Color(1.0, 0.80, 0.40), ch.shown_icon() if ch.has_method("shown_icon") else null)
	var applied: Array = apply_level_up_stats(ch.level_up_stats)
	_pay_level_rewards(ch, 1, rng)
	return applied

# MANY LEVELS AT ONCE, paid exactly as that many grant_level_up calls would pay
# them: the same level, the same stats, the same chests and loot. Potion of Raise
# Level under Sacred Bark (×2 per Bark, which the owner keeps: 9 Dec 2026) asks
# for tens of thousands, and the test bot's session AP (seed 505004, Zagreus,
# ×32,768) froze for over 20 s and grew by 5 GB doing them one at a time: an
# achievement check, two toasts, a chest_granted signal and a log line PER LEVEL.
# Here the counter moves once, the achievements are checked once against the
# level reached (every one of them reads the run as it stands, so the last check
# is the one that counts), the toast and the stats_changed signal are said once,
# and the rewards are banked or offered in one go. Returns the stats' lines,
# summed (apply_level_up_stats' `times`).
#
# The potion calls this only past MAX_LOOPED_LEVELS. Below it, each level is its
# own grant_level_up, so an ordinary run's levels read as they always have.
const MAX_LOOPED_LEVELS := 16

func grant_level_ups(levels: int, rng: RandomNumberGenerator = null,
		ch: CharacterData = null) -> Array:
	if ch == null:
		ch = Data.get_character2(character_id)
	if ch == null or levels <= 0:
		return []
	player_level += levels
	Achievements.check()
	Notifications.notify("▲  %s reached level %d" % [ch.display_name, player_level],
		Color(1.0, 0.80, 0.40), ch.shown_icon() if ch.has_method("shown_icon") else null)
	var applied: Array = apply_level_up_stats(ch.level_up_stats, levels)
	_pay_level_rewards(ch, levels, rng)
	return applied

# The character's own level-up reward, `levels` times over: what one level pays,
# by its reward type, banked or offered as one grant rather than `levels` of them.
func _pay_level_rewards(ch: CharacterData, levels: int,
		rng: RandomNumberGenerator = null) -> void:
	var amount: int = maxi(1, ch.level_up_reward_amount)
	match String(ch.level_up_reward_type):
		"item", "chest":
			# A sized chest (Zagreus' Large -> 3) carries its own choice count; an
			# unsized one passes 0 and takes the screen's default.
			grant_chest(amount * levels, maxi(0, ch.level_up_reward_chest_choices))
		# OFFERED, NOT SHOVELLED IN. Both loot arms above go through `offer_loot`
		# rather than `add_loot`, which puts them on the haul screen's own table
		# beside the chest and the game's drop (§4.3) instead of appearing silently
		# in the pack — and, when the pack is already full, asks about the surplus
		# instead of dropping it. A level taken mid-game by Potion of Raise Level
		# still asks; it simply asks there and then.
		"random_sized_chest":
			# Vampire Survivors characters: the chest's SIZE is rolled instead of
			# fixed — Small..Huge on the same odds as every other rarity draw. One
			# size a level, so many levels bank a list of sizes in one grant.
			var r: RandomNumberGenerator = rng
			if r == null:
				r = RandomNumberGenerator.new()
				r.randomize()
			if levels == 1:
				grant_chest(amount, Data.roll_chest_size_choices(r))
			else:
				var choices: Array = []
				for _i in range(levels):
					var c: int = Data.roll_chest_size_choices(r)
					for _j in range(amount):
						choices.append(c)
				_bank_chest_choices(choices)
		"scroll":
			offer_loot("scroll", amount * levels)
		"card":
			# A CARD OFF THE REWARD POOL — `roll_loot_entry("card")` goes to
			# CardSystem.roll_card_loot, the same draw a card reward takes
			# anywhere else. &"card" has been documented on CharacterData since
			# the type was written and this arm was never here, so the Erratic
			# Deck's "+1 Random Card" fell through to `_: pass` and her level-up
			# paid nothing at all.
			offer_loot("card", amount * levels)
		"loot":
			# The KIND-BLIND payout: a piece of loot, and which kind it is comes off
			# the same roll a defeated body's drop takes (roll_loot_kind) — scroll,
			# pill or potion. Rodney's level used to name a SCROLL specifically,
			# which is a narrower reward than the sheet ever meant: "1 Loot" is one
			# of the three, not one of the one.
			offer_loot("loot", amount * levels)
		_:
			pass

# A run verb's value WITHOUT the contribution owned items currently make to it.
# This is what a save stores, exactly like max_hp: the load restores the base and
# then _recompute_item_bonuses re-applies the item bonuses, so a passive in the pack
# can't add its +1 Bash again on every save/load round-trip. Aliased stat names
# ("shields" / "block" both being the shields field) are summed once per FIELD, so
# an item declaring either is accounted for exactly once.
func base_verb_value(stat: String) -> int:
	var field: String = _LEVEL_UP_ABILITY_FIELDS.get(stat, stat)
	var applied: int = 0
	for verb in _ITEM_VERB_STATS:
		if String(_LEVEL_UP_ABILITY_FIELDS.get(verb, verb)) == field:
			applied += int(_applied_item_verbs.get(verb, 0))
	return int(get(field)) - applied

func _pretty_stat(stat: String) -> String:
	# "block" is the legacy authoring name for the per-game pool, and `shields` is
	# its field name — both of them are what the player reads as TEMPORARY SHIELDS
	# (§3.2). `bonus_shields` is the pool that stays, and is simply Shields.
	if stat == "block" or stat == "shields":
		return TEMP_SHIELD_NAME + "s"
	if stat == "bonus_shields":
		return SHIELD_NAME + "s"
	return stat.capitalize()

# Alien Baby: extra Health every goal-enemy spawns with — i.e. how many EXTRA
# goal completions it takes to defeat one (docs/games-first-redesign.md §8).
# Summed across owned items' stat_bonuses["enemy_health"] so copies stack.
func enemy_health_bonus() -> int:
	var bonus: int = 0
	for it in inventory:
		if it is ItemData and not it.stat_bonuses.is_empty():
			bonus += int(it.stat_bonuses.get("enemy_health", 0))
	if equipped_weapon is ItemData and not equipped_weapon.stat_bonuses.is_empty():
		bonus += int(equipped_weapon.stat_bonuses.get("enemy_health", 0))
	return bonus

# The held relics' `stat`, summed from their stat_bonuses as authored — what
# DealRooms.item_bonus reads for Book of Revelations' deal_chance. Kept in the
# pack memo like the questions round it: which relics are held is all it depends
# on. The deal chip beside the stats asked it three times a paint and repainted on
# every `loop_changed`; on the test bot's run of 13,015 relics (10 Dec 2026) that
# was 19 ms a paint, and a chain of mines that changed the board 1,889 times in
# one shove froze a game pick for 33 s.
func held_stat_bonus(stat: String) -> float:
	var key: String = "bonus:" + stat
	if _pack_memo_has(key):
		return _pack_memo[key]
	var total: float = 0.0
	for it in inventory:
		if it is ItemData and not (it as ItemData).stat_bonuses.is_empty():
			total += float((it as ItemData).stat_bonuses.get(stat, 0.0))
	_pack_memo_keep(key, total)
	return total

# Snowball: total flat bonus owned items add whenever the player gains a
# permanent point of `stat`. Summed across the inventory so duplicate Snowballs
# stack. 0 for the common no-amplifier case.
func stat_gain_bonus_for(stat: String) -> int:
	var key: String = "gain:" + stat
	if _pack_memo_has(key):
		return _pack_memo[key]
	var bonus: int = 0
	for it in inventory:
		if it is ItemData and not it.stat_gain_bonus.is_empty():
			bonus += int(it.stat_gain_bonus.get(stat, 0))
	_pack_memo_keep(key, bonus)
	return bonus

# Salt Shaker: a Max Health GAIN of `v` as it actually lands — `v` plus every
# held `stat_gain_bonus` for max_hp, the field Snowball uses for Transmute. Asked
# by every site that raises the cap as a gain (an effect, a pill, a potion, a
# level-up), never by what a held item's passive holds up: that is not gained.
func max_hp_gain(v: int) -> int:
	return v + stat_gain_bonus_for("max_hp") if v > 0 else v

# Permanent run-scope stat grant used by the `gain_stat` effect (Secret
# Technique Instructions: +1 Dash on a perfected game). Resolves ability stats
# (dash/reroll/fov/discovery) to their backing field, applies Snowball-style
# amplifiers to positive gains, and broadcasts the change.
# The LIVE value of a board verb by its stat name — the read to grant_run_stat's
# write, resolving "dash" to dash_charges through the same field map so the two
# can't disagree about where a verb lives. Unlike base_verb_value this is the
# number the run actually has, item bonuses folded in.
func verb_value(stat: String) -> int:
	var field: String = _LEVEL_UP_ABILITY_FIELDS.get(stat, stat)
	var v: Variant = get(field)
	return int(v) if v != null else 0

#
# Returns what it was asked for PLUS every amplifier that landed with it, so a log
# line can say "+3 Shields" when Dexterity made a +1 into a 3.
#
# `times` is a `for each` clause's count (Stack's "+1 Temporary Shield for each
# other Card used", Brick's "for each adjacent Structure"): `value` is ONE unit,
# and Dexterity grows each unit rather than the total (the owner, 20 Nov 2026), so
# the number the card prints is exactly what each one lands for. Snowball's bonus
# is per GAIN, as it always was, and lands once.
func grant_run_stat(stat: String, value: int, times: int = 1) -> int:
	if value == 0 or times <= 0:
		return 0
	var unit: int = value
	var field: String = _LEVEL_UP_ABILITY_FIELDS.get(stat, stat)
	# DEXTERITY ON YOU (§13.4): every Shield gain that comes through here — and
	# every one loot hands out does: items, cards, potions, pills, events — gets
	# +X, on whichever pool it lands in. The grant for selecting a game, Camp's
	# Brace and Barricade's banking write the pools directly and are not gains
	# from loot, which is the line the owner drew.
	if value > 0 and field in SHIELD_FIELDS:
		unit += shield_gain_bonus()
	var amt: int = unit * times
	if value > 0:
		amt += stat_gain_bonus_for(stat)
	var now: int = int(get(field)) + amt
	# A SHIELD TAKEN AWAY (a downgraded Shield card, LootUpgrade) stops at none.
	if amt < 0 and field in NON_NEGATIVE_RUN_STATS:
		now = maxi(0, now)
	set(field, now)
	emit_signal("stats_changed")
	return amt

# The two Shield pools, by field: what Dexterity's `shields_gained` adds to.
const SHIELD_FIELDS := ["shields", "bonus_shields"]

# The run stats a loss stops at 0 rather than running into debt.
const NON_NEGATIVE_RUN_STATS := ["shields", "bonus_shields"]

# ---------------------------------------------------------------------------
# Statuses 2.0 on the PLAYER (§13)
#
# Stacks are INTENSITY, not duration: applying Marked twice is one Marked at 2,
# which is why every call here adds into the existing count instead of appending.
# A status may author a CEILING on that (Burn's "Max: 3") and apply_status is where
# the player's side of it is enforced.
# An id with no StatusData behind it is refused rather than stored — a status the
# catalog can't describe would show up on the checklist as a blank goal.
# ---------------------------------------------------------------------------

# The one status this file knows by name, because it does something to the PACK
# and not only to the checklist — see `_burn_a_carried_scroll`.
const BURN := &"burn"

# How often a Burn that lands takes a scroll with it (§13.1). A quarter, rolled
# once per application rather than once per stack: Scroll of Fire's "+3 Burn" is
# one fire, not three chances at one.
const BURN_SCROLL_CHANCE := 0.25

# Add `stacks` of `status_id` to the player. Returns the new stack count (0 when
# the id is unknown). A negative `stacks` ticks it down, same as remove_status.
#
# `games` > 0 makes the application TEMPORARY (§5.4 of docs/potions-design.md): it
# becomes a row in the timed layer instead of permanent stacks, and expires whole
# after that many games are resolved. The default of 0 is permanent, so every
# existing caller means exactly what it always meant.
func apply_status(status_id: StringName, stacks: int = 1, games: int = 0) -> int:
	# FIRE EATS PAPER (§13.1). Every time Burn actually LANDS on the player there is
	# a one-in-four chance that one scroll in the pack goes up with it — see
	# `_burn_a_carried_scroll`. It hangs here rather than on any of the things that
	# deal Burn (Scroll of Fire, the Fire tile, a burning enemy's clause) because
	# there is nothing special about where the fire came from: this is what being on
	# fire does to the paper you are carrying.
	#
	# ON THE GAIN ONLY, and only on a gain that moved the number. A decay is
	# `apply_status(id, -1)` and must not set anything alight, and Burn caps at 3
	# (§13) — a fourth stack that the ceiling eats is not a fourth fire.
	var burning: bool = stacks > 0 and status_id == BURN
	var burn_before: int = status_stacks(status_id) if burning else 0
	var after: int = _apply_status_stacks(status_id, stacks, games)
	if burning and after > burn_before:
		_burn_a_carried_scroll()
	return after

# The application itself. Split out of `apply_status` so the Burn clause above has
# a single "what the stacks ended up at" to test against, whichever of the two
# paths (timed row / permanent count) the call took.
func _apply_status_stacks(status_id: StringName, stacks: int, games: int) -> int:
	if stacks == 0:
		return status_stacks(status_id)
	var status: StatusData = Data.get_status(status_id)
	if status == null:
		push_warning("GameState.apply_status: no status '%s' in the catalog" % status_id)
		return 0
	# A timed application is a new row rather than an addition to an old one: two
	# potions drunk before one game are two clocks, and each has to be able to run
	# out on its own. Only a GAIN can be timed — a negative `stacks` is a decay and
	# goes down the permanent path, where remove_status spends the timed rows first.
	if games > 0 and stacks > 0:
		timed_statuses.append({
			"id": status_id, "stacks": stacks, "games": games, "shield": 0,
			"instance": _alloc_timed_instance(),
		})
		player_statuses_changed.emit()
		return status_stacks(status_id)
	var total: int = int(player_statuses.get(status_id, 0)) + stacks
	# The authored ceiling (Burn's "Max: 3"), applied on the way UP only: a status
	# already over its cap — from a save written before the cap, or from a cap the
	# sheet lowered — still ticks down normally rather than being frozen there.
	if stacks > 0:
		total = maxi(int(player_statuses.get(status_id, 0)), status.cap_stacks(total))
	if total <= 0:
		player_statuses.erase(status_id)
		total = 0
	else:
		player_statuses[status_id] = total
	player_statuses_changed.emit()
	return status_stacks(status_id)

# One-in-four: the fire takes a random SCROLL out of the pack (§13.1).
#
# SCROLLS AND NOT LOOT GENERALLY, which is the whole point of it. A pill is a
# capsule, a potion is a bottle and a card is a card; a scroll is a sheet of paper,
# and the four kinds sitting in one nine-slot pack (§4.3) have until now been
# interchangeable in every way except what they do. This is the first thing that
# tells them apart while they are still in the bag, and it gives Burn a cost that
# is felt the moment it lands rather than only at the next checklist.
#
# It is silent when there is nothing to burn — a run carrying no scrolls is not
# owed a toast about a fire that found no fuel — and NAMED when there is, using
# the same mask the pack draws (LootSystem.display_name), so an unread scroll
# burns as "ZELGO MER" and the player is left with exactly the knowledge they had
# before: one fewer mystery and no idea which one it was.
#
# LUCK KEEPS THE SCROLL SAFE (the owner, 3 Dec 2026): the burn is the bad outcome,
# so it is rolled Favour.LOW — at positive Luck it happens only if every roll
# says so, and negative Luck makes it likelier.
func _burn_a_carried_scroll() -> void:
	if not Stats.roll_chance(Stats.run_rng(), BURN_SCROLL_CHANCE * 100.0, Stats.Favour.LOW):
		return
	var candidates: Array = []
	for i in range(loot_items.size()):
		if loot_items[i] is Dictionary and String(loot_items[i].get("type", "")) == "scroll":
			candidates.append(i)
	if candidates.is_empty():
		return
	var index: int = int(candidates[randi() % candidates.size()])
	# Named BEFORE it is removed, for the reason ScrollSystem.stun_enemies_chosen
	# reads its names first: the entry is gone by the time the line is shown.
	var burned: String = LootSystem.display_name(loot_items[index])
	destroy_loot_at(index)
	Notifications.notify("%s burns to ash!" % burned, ScrollSystem.SCROLL_COLOR)

# Tick `stacks` off a player status (default 1), removing it at zero. Returns what
# is left. This is the decay path for a decaying side completed this game.
#
# THE TIMED ROWS GO FIRST, soonest expiry first — a stack that is leaving anyway is
# the one to spend on a decay, and taking the permanent one instead would let a
# borrowed status quietly eat a status the run actually owns.
func remove_status(status_id: StringName, stacks: int = 1) -> int:
	var left: int = absi(stacks)
	for row in _timed_rows_for(status_id):
		if left <= 0:
			break
		var take: int = mini(left, int(row["stacks"]))
		row["stacks"] = int(row["stacks"]) - take
		left -= take
	_prune_timed()
	if left > 0 and player_statuses.has(status_id):
		return apply_status(status_id, -left)
	player_statuses_changed.emit()
	return status_stacks(status_id)

# Permanent + timed, which is what every status question about the player means.
#
# THE CEILING IS APPLIED TO WHAT THE TIMED LAYER ADDS, never to the permanent
# count underneath it. Burn's "Max: 3" is a rule about the way UP (§13.1): stacks
# already over it — from a save written before the cap, or a cap the sheet lowered
# — tick down one at a time rather than being frozen there, and a read that
# clamped them would freeze exactly the case the permanent path is careful about.
# So a borrowed stack cannot lift a status past its cap, and cannot lower it
# either.
func status_stacks(status_id: StringName) -> int:
	var permanent: int = int(player_statuses.get(status_id, 0))
	var total: int = permanent
	for row in timed_statuses:
		if StringName(row.get("id", &"")) == status_id:
			total += int(row.get("stacks", 0))
	if total <= permanent:
		return maxi(0, total)
	var status: StatusData = Data.get_status(status_id)
	return maxi(permanent, status.cap_stacks(total)) if status != null else total

# The stacks of `status_id` that are NOT going anywhere. The wording rules read
# this: a clause is only "this game only" when nothing permanent is holding it up
# (§5.3).
func permanent_stacks(status_id: StringName) -> int:
	return int(player_statuses.get(status_id, 0))

# How many games until this status leaves the player entirely — 0 for one that is
# not going anywhere (no timed rows, or permanent stacks underneath it), otherwise
# the soonest row's clock. This is the number the goal line and the pip quote.
func status_games_left(status_id: StringName) -> int:
	if int(player_statuses.get(status_id, 0)) > 0:
		return 0
	var soonest: int = 0
	for row in timed_statuses:
		if StringName(row.get("id", &"")) != status_id:
			continue
		var games: int = int(row.get("games", 0))
		if games > 0 and (soonest == 0 or games < soonest):
			soonest = games
	return soonest

# Every status on the player as id -> effective stacks. The dictionary the two
# aggregate readers (status_list, combat_totals) work from, so neither of them has
# to know the timed layer exists.
func effective_statuses() -> Dictionary:
	var out: Dictionary = {}
	for id in player_statuses.keys():
		out[id] = status_stacks(id)
	for row in timed_statuses:
		var id: StringName = StringName(row.get("id", &""))
		if id != &"" and not out.has(id):
			out[id] = status_stacks(id)
	return out

# The timed rows carrying `status_id`, soonest expiry first.
func _timed_rows_for(status_id: StringName) -> Array:
	var rows: Array = timed_statuses.filter(
		func(r): return StringName(r.get("id", &"")) == status_id)
	rows.sort_custom(func(a, b): return int(a.get("games", 0)) < int(b.get("games", 0)))
	return rows

# Drop the rows a decay emptied. Rows are dictionaries held by reference, so the
# subtraction above lands on the real ones and this only clears the husks.
func _prune_timed() -> void:
	timed_statuses = timed_statuses.filter(func(r): return int(r.get("stacks", 0)) > 0)

# One game has been resolved: tick every timed row down and drop what ran out.
# Returns the dropped rows so the caller can report them — `GameLoop2.beat_game`
# does, beside the tiles that went out in the same pass (§17).
func tick_timed_statuses() -> Array:
	var expired: Array = []
	var kept: Array = []
	for row in timed_statuses:
		row["games"] = int(row.get("games", 0)) - 1
		if int(row["games"]) <= 0:
			expired.append(row)
		else:
			kept.append(row)
	timed_statuses = kept
	if not expired.is_empty():
		player_statuses_changed.emit()
	return expired

func has_status(status_id: StringName) -> bool:
	return status_stacks(status_id) > 0

# Every status on the player as [{status: StatusData, stacks: int}], in catalog
# order so the HUD strip and the checklist don't reshuffle between frames the way
# a raw Dictionary iteration would. Statuses whose resource has gone missing are
# skipped rather than yielding a null row.
func status_list() -> Array:
	var held: Dictionary = effective_statuses()
	var out: Array = []
	for s in Data.all_statuses():
		var sd: StatusData = s
		if held.has(sd.id):
			# `games` rides every row so the surfaces that draw one — the checklist,
			# the hero's pips, the HUD chip — can say it is temporary without each
			# of them going back to the timed layer to ask (§5.3).
			out.append({"status": sd, "stacks": int(held[sd.id]),
				"games": status_games_left(sd.id)})
	return out

# The statuses whose PLAYER side is claimable — a `goal` or a `bonus` (§13). These
# are the extra checklist rows, each paying its own reward when ticked. Selected on
# the side's MODE, not on Buff/Debuff: what a side does is what the sheet says it
# does, and nothing stops a debuff from offering the player a way to earn.
#
# ONE ROW PER INSTANCE, not one per status (§5.4): the stacks the run OWNS are one
# objective, and every BORROWED application is another beside it. A permanent
# Strength 1 with a Reptile Trinket's +3 on top is two rows — "Strength 1" that is
# not going anywhere, and "Strength 3, this game only" — because they are two
# offers with two deadlines and two payouts, and one merged row could only quote
# one of them. The HUD is the other way round and stays that way: on the player
# they are one icon with one number (status_list), since what a stack DOES is felt
# as a total.
#
# Each row carries a `key` that names it for the whole claim path — the checklist
# row, `answered_this_game`, the report's `claims.status_goals`. The permanent
# bucket's key is the bare status id, so a save written before instances existed
# reads back as the permanent row it meant.
func status_objectives() -> Array:
	var out: Array = []
	for s in Data.all_statuses():
		var sd: StatusData = s
		if not sd.is_claimable(StatusData.PLAYER):
			continue
		var permanent: int = int(player_statuses.get(sd.id, 0))
		if permanent > 0:
			out.append({"status": sd, "stacks": permanent, "games": 0,
				"instance": 0, "key": String(sd.id)})
		for row in timed_statuses:
			if StringName(row.get("id", &"")) != sd.id:
				continue
			var inst: int = int(row.get("instance", 0))
			out.append({"status": sd, "stacks": int(row.get("stacks", 0)),
				"games": int(row.get("games", 0)), "instance": inst,
				"key": objective_key(sd.id, inst)})
	return out

# The name one claimable row answers to. `instance` 0 is the permanent bucket, and
# its key is the bare id — which is exactly what every caller passed before the
# rows were split, so an old save's ticks still land.
static func objective_key(status_id: StringName, instance: int) -> String:
	return String(status_id) if instance <= 0 else "%s#%d" % [status_id, instance]

# The other direction: a key back to [status_id, instance].
static func split_objective_key(key: String) -> Array:
	var cut: int = key.find("#")
	if cut < 0:
		return [StringName(key), 0]
	return [StringName(key.substr(0, cut)), int(key.substr(cut + 1))]

# The stacks standing behind one objective row — the permanent bucket, or the one
# borrowed row `instance` names. 0 when that row has since expired, which is the
# answer that stops a stale tick paying out.
func objective_stacks(status_id: StringName, instance: int) -> int:
	if instance <= 0:
		return int(player_statuses.get(status_id, 0))
	for row in timed_statuses:
		if int(row.get("instance", 0)) == instance \
				and StringName(row.get("id", &"")) == status_id:
			return int(row.get("stacks", 0))
	return 0

# Shed `stacks` from ONE objective row. A decay belongs to the row that was
# claimed: paying out a borrowed Strength must not take the stack the run owns,
# and vice versa — which is the one thing `remove_status` (which spends the timed
# rows first, deliberately, for a decay that names no row) cannot express.
func remove_status_instance(status_id: StringName, instance: int,
		stacks: int = 1) -> int:
	if instance <= 0:
		return apply_status(status_id, -absi(stacks))
	for row in timed_statuses:
		if int(row.get("instance", 0)) != instance \
				or StringName(row.get("id", &"")) != status_id:
			continue
		row["stacks"] = maxi(0, int(row.get("stacks", 0)) - absi(stacks))
		_prune_timed()
		player_statuses_changed.emit()
		break
	return status_stacks(status_id)

# The next unused instance number, and a run that has loaded a save carries on
# past the highest number that save wrote.
func _alloc_timed_instance() -> int:
	var n: int = _next_timed_instance
	_next_timed_instance += 1
	return n

# What the player's statuses add up to IN COMBAT (§13.4) — the other half of the
# status mechanic, the half that moves a number instead of a goal.
#
# Each status says what it does to the player in its own cell
# (`StatusData.player_combat`, the sheet's `Player Combat Effect`): Marked doubles
# the damage the player takes and takes it past their Shields, Strength adds Stun
# to every stun they cause, Dexterity adds to every Shield loot gives them. Same
# aggregator as an enemy's, so the arithmetic can't drift.
func combat_totals() -> Dictionary:
	var out: Dictionary = StatusData.combat_totals(effective_statuses(), StatusData.PLAYER)
	# THE LOCATION'S HALF (docs/locations-design.md §3): Dark Room and The Chest
	# double every hit that lands on you. Folded in HERE so the swing, a status's
	# bill and every preview of them (the board's strip, the overlay) read one
	# number rather than three places each remembering to ask.
	var loc_mult: float = Locations.damage_taken_mult()
	if loc_mult != 1.0:
		out["damage_taken_mult"] = float(out.get("damage_taken_mult", 1.0)) * loc_mult
	return out

# STRENGTH ON YOU: how much more Stun every stun the player causes lands
# (GameLoop2.player_stun). 0 with no Strength.
func stun_dealt_bonus() -> int:
	return maxi(0, int(combat_totals().get("stun_dealt", 0)))

# DEXTERITY ON YOU: how many more Shields every Shield gain from loot lands
# (grant_run_stat). 0 with no Dexterity.
func shield_gain_bonus() -> int:
	return maxi(0, int(combat_totals().get("shields_gained", 0)))

# The statuses whose PLAYER side is a `clause` — the requirements that get ANDed
# onto every enemy's goal.
func status_clauses() -> Array:
	var out: Array = []
	for row in status_list():
		if (row["status"] as StatusData).is_clause(StatusData.PLAYER):
			out.append(row)
	return out

# Save blob for the player's statuses: plain String -> int, JSON-safe.
# --- event goals: the run-scope API -----------------------------------------

# Take on an event goal. `games` is the window in games played; 0 or less reads
# as one game, since a goal with no window is a goal you can never meet.
func add_event_goal(event_id: StringName, condition: String, games: int,
		effects: Array, effects_text: String) -> void:
	event_goals.append({
		"event": event_id,
		"condition": condition,
		"games_left": maxi(1, games),
		"effects": effects.duplicate(true),
		"effects_text": effects_text,
	})
	event_goals_changed.emit()

# The player ticked an event goal on the checklist: pay it and retire it.
# Returns the goal that was claimed, or {} when the index is stale.
func claim_event_goal(index: int) -> Dictionary:
	if index < 0 or index >= event_goals.size():
		return {}
	var goal: Dictionary = event_goals[index]
	event_goals.remove_at(index)
	for eff in goal.get("effects", []):
		EffectSystem.apply(eff, {})
	event_goals_changed.emit()
	return goal

# One game has been played. Ticks the event goals and drops whatever ran out.
# Returns the EXPIRED ones so the caller can print their "missed" line.
func tick_event_goals() -> Array:
	var expired: Array = []
	var kept: Array = []
	for goal in event_goals:
		goal["games_left"] = int(goal.get("games_left", 0)) - 1
		if int(goal["games_left"]) <= 0:
			expired.append(goal)
		else:
			kept.append(goal)
	event_goals = kept
	event_goals_changed.emit()
	return expired

func serialize_event_goals() -> Dictionary:
	return {
		"goals": event_goals.duplicate(true),
		"fired": events_fired.duplicate(true),
		# The bag has to ride the save or a reload would re-offer an event the run
		# had already spent, which is the one thing the bag exists to prevent.
		"seen": events_seen.keys(),
		"last": String(last_event_id),
		"nodes": event_nodes_fired.keys(),
		"objects": ObjectSystem.to_save(),
		"deals": deals.duplicate(true),
	}

func restore_event_goals(data: Dictionary) -> void:
	event_goals.clear()
	events_fired.clear()
	events_seen.clear()
	event_nodes_fired.clear()
	for g in data.get("goals", []):
		if g is Dictionary:
			event_goals.append(g.duplicate(true))
	# A save from before 14 Nov 2026 carries `curses` (the retired curse GOALS).
	# They are not read: a curse is a card in the pack now, and a goal row has no
	# cell to be placed in.
	for k in data.get("fired", {}).keys():
		events_fired[StringName(k)] = int(data["fired"][k])
	for k in data.get("seen", []):
		events_seen[StringName(k)] = true
	for k in data.get("nodes", []):
		event_nodes_fired[StringName(k)] = true
	last_event_id = StringName(data.get("last", ""))
	ObjectSystem.from_save(data.get("objects", {}))
	# A save from before the deal rooms has none: a fresh record, every key filled.
	# Through DealRooms.from_save, which puts the save's numbers back as ints.
	deals = DealRooms.from_save(data.get("deals", {}))

# --- shops (§14) -----------------------------------------------------------
#
# Every shop's shelf, as JSON-safe data. It has to ride the save: re-rolling the
# stock would hand a player who reloaded a different shop from the one they
# walked out of.

# Replace the run's rifts and lay them on the graph.
func set_rifts(list: Array) -> void:
	rifts = []
	for r in list:
		if r is Dictionary:
			rifts.append({"game": String(r.get("game", "")), "a": String(r.get("a", "")),
				"b": String(r.get("b", "")), "kind": String(r.get("kind", "world"))})
	RunGraph.set_rifts(rifts)

func serialize_shops() -> Dictionary:
	var shelves: Dictionary = {}
	for gid in shops.keys():
		shelves[String(gid)] = (shops[gid] as Dictionary).duplicate(true)
	return {"shops": shelves, "bar": shop_bar}

func restore_shops(data: Dictionary) -> void:
	shops.clear()
	shop_bar = int(data.get("bar", 0))
	var shelves: Dictionary = data.get("shops", {})
	for key in shelves.keys():
		var shelf = shelves[key]
		if shelf is Dictionary:
			shops[StringName(key)] = (shelf as Dictionary).duplicate(true)
	event_goals_changed.emit()

func serialize_statuses() -> Dictionary:
	var out: Dictionary = {}
	for id in player_statuses.keys():
		out[String(id)] = int(player_statuses[id])
	return out

# Restore from that blob. Ids the catalog no longer knows are DROPPED rather than
# restored as blank goals — the same call a stale enemy id gets in GameLoop2.
func restore_statuses(data: Dictionary) -> void:
	player_statuses.clear()
	for key in data.keys():
		var id := StringName(key)
		var stacks: int = int(data[key])
		if stacks > 0 and Data.get_status(id) != null:
			player_statuses[id] = stacks
	player_statuses_changed.emit()

# The TIMED layer's own blob (§5.4 of docs/potions-design.md), as a list rather
# than a dict: two rows can carry the same status id on two different clocks, so
# there is no key to hold them apart. A row whose status the catalog no longer
# knows is dropped, like the permanent ones above.
func serialize_timed_statuses() -> Array:
	var out: Array = []
	for row in timed_statuses:
		out.append({
			"id": String(row.get("id", "")),
			"stacks": int(row.get("stacks", 0)),
			"games": int(row.get("games", 0)),
			"shield": int(row.get("shield", 0)),
			"instance": int(row.get("instance", 0)),
		})
	return out

func restore_timed_statuses(rows) -> void:
	timed_statuses.clear()
	# The counter is NEVER WOUND BACK by a restore, only forward: an undone try puts
	# an older set of rows back (see restore_run_resources), and a number this run
	# has already handed out must not be handed out again to a different row.
	# reset_run is the one place it starts over, because that is a different run.
	if not (rows is Array):
		return
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var id := StringName(raw.get("id", ""))
		var stacks: int = int(raw.get("stacks", 0))
		var games: int = int(raw.get("games", 0))
		if stacks <= 0 or games <= 0 or Data.get_status(id) == null:
			continue
		# A row from a save written before instances existed gets a fresh number
		# here rather than a 0 shared with every other one of them: the checklist
		# needs them told apart, and a save is restored once.
		var inst: int = int(raw.get("instance", 0))
		if inst <= 0:
			inst = _alloc_timed_instance()
		else:
			_next_timed_instance = maxi(_next_timed_instance, inst + 1)
		timed_statuses.append({
			"id": id, "stacks": stacks, "games": games,
			"shield": int(raw.get("shield", 0)), "instance": inst,
		})
	player_statuses_changed.emit()

# --- the undo snapshot (§3) ------------------------------------------------
#
# What a lost run's ENEMY TURN can reach, captured and put back as one — the undo
# behind GameLoop2's attempt tracker, which cannot refund a turn the way it
# refunds a shield (see GameLoop2._run_snapshot for the whole of that argument).
#
# The board itself is GameLoop2's; this is the run RESOURCES half: the Health a
# swing took, the purse losing it minted (Piggy Bank), both shield pools, the
# chests a trigger banked on the way through, the player's own statuses, and the
# inventory the hit may have thinned (the trinkets that shatter on an enemy
# attack, §8.1).
#
# The inventory is held by REFERENCE. add_item mints a distinct copy per slot, so
# the array is the pack: putting the same objects back is putting the same items
# back, with their charges and instance ids intact, and _recompute_item_bonuses
# re-derives everything they were contributing to the run's numbers.
func snapshot_run_resources() -> Dictionary:
	return {
		"hp": hp,
		# The BASE ceiling, with what the pack is contributing subtracted out —
		# exactly as a save writes it (SaveSystem._build_payload), and for the same
		# reason: the restore below re-derives the pack's share, and a stored total
		# would be that share counted twice.
		"base_max_hp": max_hp - _applied_item_max_hp - _applied_scaling_max_hp,
		"gold": gold,
		"shields": shields,
		"bonus_shields": bonus_shields,
		"pending_chests": pending_chests,
		"pending_chest_choices": pending_chest_choices.duplicate(),
		"pending_chest_pools": pending_chest_pools.duplicate(),
		"statuses": serialize_statuses(),
		# The BORROWED stacks too, not only the owned ones: a turn can hand out a
		# timed status (a fire tile, a body's swing) as readily as a permanent one,
		# and an undo that put half the layer back would leave the run holding a
		# clock nothing granted.
		"timed_statuses": serialize_timed_statuses(),
		"inventory": inventory.duplicate(),
		"tallies": _relic_tallies(),
	}

# What the held relics are COUNTING, slot by slot. The inventory above is held by
# reference, so a count that moved during the turn would survive the undo: Stone
# Calendar, counting lost runs, would charge on lose, undo, lose, undo.
func _relic_tallies() -> Array:
	return inventory.map(func(it): return {
		"counter": it.counter_value, "claims": relic_claims(it).duplicate(),
	} if it is ItemData else {})

# Put one back. Through the setters where there is one (set_hp, set_gold) so the
# HUD hears about it — an undo that leaves the Health line reading the number the
# hit took it to would be worse than no undo at all.
func restore_run_resources(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	# The ceiling, put back as base + WHAT THE PACK IS CURRENTLY CONTRIBUTING, so
	# that _recompute_item_bonuses below — which works in deltas against those same
	# applied totals — lands on base + what the RESTORED pack contributes.
	max_hp = maxi(0, int(snap.get("base_max_hp",
		max_hp - _applied_item_max_hp - _applied_scaling_max_hp))
		+ _applied_item_max_hp + _applied_scaling_max_hp)
	shields = maxi(0, int(snap.get("shields", shields)))
	bonus_shields = maxi(0, int(snap.get("bonus_shields", bonus_shields)))
	pending_chests = maxi(0, int(snap.get("pending_chests", pending_chests)))
	pending_chest_choices.clear()
	for choices in snap.get("pending_chest_choices", []):
		pending_chest_choices.append(int(choices))
	pending_chest_pools.clear()
	for pool in snap.get("pending_chest_pools", []):
		pending_chest_pools.append(String(pool))
	restore_statuses(snap.get("statuses", {}))
	if snap.has("timed_statuses"):
		restore_timed_statuses(snap["timed_statuses"])
	inventory = (snap.get("inventory", inventory) as Array).duplicate()
	var tallies: Array = snap.get("tallies", [])
	for i in mini(tallies.size(), inventory.size()):
		if inventory[i] is ItemData:
			inventory[i].counter_value = int(tallies[i]["counter"])
			set_relic_claims(inventory[i], (tallies[i]["claims"] as Dictionary).duplicate())
	# The bonuses the pack contributes are DERIVED, never stored, so they are
	# re-derived rather than snapshotted: a broken trinket that comes back has to
	# come back with whatever it was granting.
	_recompute_item_bonuses()
	inventory_changed.emit()
	# Health last: max_hp and the item bonuses above are what it is clamped
	# against, so a pack that was carrying +Max Health has to be back on before the
	# number it raised is written.
	set_hp(int(snap.get("hp", hp)))
	set_gold(int(snap.get("gold", gold)), true)

# Whether the pack already holds an item of this id. Ownership is by ID, not by
# instance: add_item duplicates the .tres template into the slot, so the copies
# are distinct Resources that share the id they were minted from. The shops ask
# this to prefer stocking something the player hasn't got (ShopSystem._draw_one).
func has_item(item_id: StringName) -> bool:
	if item_id == &"":
		return false
	for it in inventory:
		if it is ItemData and it.id == item_id:
			return true
	return equipped_weapon is ItemData and equipped_weapon.id == item_id

# How many relics in the pack a random draw could also have produced — the ones
# the Relic Trader will take, the ones a swap may hand back. Starter, Boss and
# Event relics are none of those (ItemData.is_rollable), so an event that gates on
# "five relics" is asking about five he would actually touch rather than about the
# size of the pack.
func tradeable_relic_count() -> int:
	var n: int = 0
	for it in inventory:
		if it is ItemData and it.is_rollable():
			n += 1
	return n

# Sacred Orb: true while any owned item rerolls low-rarity item drops.
func has_low_rarity_reroll() -> bool:
	for it in inventory:
		if it is ItemData and it.reroll_low_rarity:
			return true
	return false

# True while any owned item sets the named ItemData bool. The games-first run-loop
# flags (keep_shields / bomb_cardinal) change a RULE rather than move
# a number, so GameLoop2 reads them off the inventory instead of firing effects.
# A pack question like the others (`_pack_memo_has`): the four flags it is asked
# for are content. Link Cable's is asked once a piece by every neighbour rule, and
# walking 530 relics with `get` for it was 20 µs a time (10 Dec 2026).
func _any_item_flag(field: String) -> bool:
	var key: String = "flag:" + field
	if _pack_memo_has(key):
		return _pack_memo[key]
	var found: bool = false
	for it in inventory:
		if it is ItemData and bool(it.get(field)):
			found = true
			break
	_pack_memo_keep(key, found)
	return found

# Barricade: the Temporary Shields a resolved game left standing become ordinary
# Shields (§4.3) — the pool that stays — instead of expiring with the game that
# granted them.
#
# HELD, NOT SPENT (docs/loot-passives.md §8). It was a one-use card that armed this
# for the next game; it is a passive card now, so the rule holds at the end of
# EVERY game for as long as a Barricade is at work in the pack — which is what the
# relic it once was did too. Asked in one place, answered in one place, so GameLoop2
# never had to learn which of the three it was.
func banks_shields() -> bool:
	return LootPassives.total("bank_shields") > 0

# Lucky Foot: a Negative pill rerolls into a random Positive one (§4.3).
func pills_reroll_positive() -> bool:
	return _any_item_flag("pills_positive")

# Echo Chamber: how many previously-used pieces of loot a use ALSO fires (§4.3),
# or 0 while nothing in the pack echoes. The DEEPEST copy wins rather than the
# sum: two Echo Chambers are the same three-loot memory read twice over, and
# adding them would make the second copy quietly the strongest relic in the game.
func loot_echo_depth() -> int:
	var depth: int = 0
	for it in inventory:
		if it is ItemData:
			depth = maxi(depth, int(it.echo_loot))
	return depth

# Brimstone Bombs: a bomb blasts down the target's whole row and column (§4).
func bombs_cardinal() -> bool:
	return _any_item_flag("bomb_cardinal")

# Hot Bombs: the TILE EFFECT a bomb's blast leaves on every cell it covered (§17),
# or &"" while nothing in the pack does that. An id rather than a bool, so the
# blast lays what the item names; the FIRST one owned wins, since two items each
# wanting to leave different ground behind is a content question rather than a
# runtime one, and stacking them would silently double the ground a bomb hands
# out. Read by GameLoop2._explode — so it reaches a Landmine going off too.
func bomb_tile() -> StringName:
	for it in inventory:
		if it is ItemData and StringName(it.bomb_tile) != &"":
			return StringName(it.bomb_tile)
	return &""

# Gasoline: the TILE EFFECT a defeated enemy leaves on the square it fell in
# (§17), or &"" while nothing in the pack does that. The first one owned wins,
# exactly as in bomb_tile above and for the same reason: two items wanting to
# leave different ground behind is a content question, not a runtime one. Read by
# GameLoop2._defeat — so a bombed body, which never reaches that function, lays
# nothing here and gets bomb_tile's answer instead.
func death_tile() -> StringName:
	for it in inventory:
		if it is ItemData and StringName(it.death_tile) != &"":
			return StringName(it.death_tile)
	return &""

# Mine-r Construction: how many columns AND rows the battlefield has grown by
# (§7.3). This one counts rather than answering a bool — the grid is a number,
# so a second copy is a second column and a second lane. GameLoop2.grid_cols /
# grid_rows add it to their base.
func grid_growth() -> int:
	return _grid_item_counts().x

# THE BOARD'S SIZE IS ASKED ONCE PER CELL, so its two item counts are kept in the
# pack memo (below), not recounted (the test bot, 9 Dec 2026). GameLoop2._on_board
# asks grid_cols() and grid_rows() for every cell it checks, and ranking the lanes
# for ONE spawn (_spawn_rows, _shove_plan, _queue_lane) checks thousands of cells.
# Each ask was three walks of the inventory. On a run holding 252 relics with a
# 7×50 board, every body that walked on cost 100–430 ms, and a report that stood
# up a few bodies froze for seconds.
func _grid_item_counts() -> Vector2i:
	if _pack_memo_has("grid"):
		return _pack_memo["grid"]
	var n := Vector2i.ZERO   # (grid_grow copies, grid_length_grow copies)
	for it in inventory:
		if it is ItemData:
			if it.grid_grow:
				n.x += 1
			if it.grid_length_grow:
				n.y += 1
	_pack_memo_keep("grid", n)
	return n

# Censer: how many columns, counted from the front, whose bodies sit out every
# EXTRA turn (§8.2) — the turns a body gets beyond the lost runs that are the
# board's clock. 0 while nothing censes. The WIDEST copy wins rather than the sum:
# an extra turn is either taken or it is not, so a second Censer has nothing left
# to take. GameLoop2._resolve_enemy_turn reads it.
func censer_columns() -> int:
	var cols: int = 0
	for it in inventory:
		if it is ItemData:
			cols = maxi(cols, int(it.front_column_slow))
	return cols

func censes_extra_turns() -> bool:
	return censer_columns() > 0

# THE BATTERY (The Binding of Isaac: Rebirth; the owner, 6 Dec 2026): how many
# EXTRA USES' worth of charge anything that runs on Charge can hold past full. Each
# Battery held adds one (`overcharge 1` on the sheet), so two hold two.
#
# "One use" is whatever one use of THAT thing costs, which is why this is a count
# of uses and not of charges: a relic's bar is `max_charge()` a use (a D6 holds 8
# with one Battery, 12 with two), a wand spends one charge a zap (+1 each), a
# weapon spends its whole `max_charges` a swing. Each kind turns the count into
# its own ceiling — `relic_charge_cap`, `WandSystem.charge_cap`,
# `WeaponSystem.charge_cap` — and a use takes ONE use's worth off, so an
# overcharged thing is still ready straight after.
#
# Food is not in it: a food "charged" to its number pays and starts again, so it
# has no full to go past. Nor are the verbs' counters (Dash, Reroll): those are
# stats, not charge.
#
# A BATTERY THAT LEAVES TAKES WHAT IT WAS HOLDING (`_trim_overcharge`, from
# `remove_item_at`): every bar comes down to its new ceiling then and there, so
# charge past full is never something the pack holds without a Battery.
#
# KEPT IN THE PACK MEMO, because it is asked once per RELIC: relic_charge_cap
# reads it, and a random charge (Charged Penny, Habit) sizes up every chargeable
# relic in the pack to find the ones with room. On the test bot's pack of 3,321
# relics that was ~1,300 walks of the whole pack, 930 ms for one Penny (9 Dec
# 2026).
func overcharge_uses() -> int:
	if _pack_memo_has("overcharge"):
		return _pack_memo["overcharge"]
	var n: int = 0
	for it in inventory:
		if it is ItemData:
			n += maxi(0, int(it.overcharge))
	_pack_memo_keep("overcharge", n)
	return n

# How much charge one relic's bar can hold: full, plus a use's worth per Battery.
func relic_charge_cap(it: ItemData) -> int:
	return it.max_charge() * (1 + overcharge_uses())

# Philosophers Stone / Runic Dome: how many extra COLUMNS the battlefield has,
# on top of grid_growth's columns-and-rows (§7.3). Length without width: more
# ground to cross, and no extra lane — so the front line still holds grid_rows()
# attackers and the column is bought purely as time.
func grid_length_growth() -> int:
	return _grid_item_counts().y

# Both counts at once — (grid_grow copies, grid_length_grow copies) — for
# GameLoop2.grid_cols, which needs both and asks for every cell it checks: one
# pack read instead of two.
func grid_item_counts() -> Vector2i:
	return _grid_item_counts()

# Runic Dome: whether the enemy behind an OFFERED game is hidden until the game
# is committed to (§7.1). One copy is enough — you cannot be more blind than
# blind — so this answers a bool where the two above count.
func hides_upcoming_enemies() -> bool:
	return _any_item_flag("hide_spawns")

# Philosophers Stone: the statuses every newly spawned enemy arrives carrying, as
# id -> stacks (§13.4). Summed across copies, so two Stones mean +2 Strength on
# each body rather than the second one doing nothing.
func spawn_statuses() -> Dictionary:
	var out: Dictionary = {}
	for it in inventory:
		if not (it is ItemData) or (it as ItemData).spawn_statuses.is_empty():
			continue
		for id in (it as ItemData).spawn_statuses.keys():
			var key := StringName(id)
			out[key] = int(out.get(key, 0)) + int((it as ItemData).spawn_statuses[id])
	return out

# Sacred Bark: what every loot consumable resolves at. MULTIPLIES the copies
# together — "double the effect" applied twice is quadruple, not double — and
# returns 1 when nothing owned changes it, so callers can multiply unconditionally.
func loot_multiplier() -> int:
	var mult: int = 1
	for it in inventory:
		if it is ItemData and it.loot_multiplier > 1:
			mult *= it.loot_multiplier
	return mult

# Rejuvenation Rack: what every heal lands at. MULTIPLIES the copies together for
# the same reason loot_multiplier does, and returns 1 when nothing owned changes
# it. Read by change_hp below, which is the only caller — nothing else should
# multiply a heal itself, or the doubling would land twice on the same points.
# Kept in the pack memo: every heal asks it, and a pack of copies heals hundreds
# of times in one act.
func heal_multiplier() -> int:
	if _pack_memo_has("heal"):
		return _pack_memo["heal"]
	var mult: int = 1
	for it in inventory:
		if it is ItemData and it.heal_multiplier > 1:
			mult *= it.heal_multiplier
	_pack_memo_keep("heal", mult)
	return mult

# Golden Idol: the extra Gold every defeated enemy pays on top of its drop (§14).
# SUMS the copies, because this one is an amount rather than a rate.
func enemy_gold_bonus() -> int:
	var n: int = 0
	for it in inventory:
		if it is ItemData:
			n += it.gold_per_enemy
	return n

# Every percent cut on shop prices this run (§14.6): each held Steam Sale and each
# beaten keeper's sale. ShopSystem.discounted multiplies them and rounds up.
func shop_price_cuts() -> Array:
	var out: Array = []
	for it in inventory:
		if it is ItemData and it.shop_discount > 0:
			out.append(it.shop_discount)
	out.append_array(shop_sales.values())
	return out

# Link Cable: whether every piece in the pack counts as touching every other
# (docs/loot-passives.md §15). One is enough — a piece cannot be more beside
# another than beside it.
func links_loot() -> bool:
	return _any_item_flag("link_loot")

# There's Options: extra chest POINTS on a boss's drop (§8.2). SUMS the copies,
# like enemy_gold_bonus — a second one is a second rung, not a second doubling.
# 0 when nothing owned changes it, which leaves a boss dropping the Small chest
# every body drops.
func boss_chest_bonus() -> int:
	var n: int = 0
	for it in inventory:
		if it is ItemData:
			n += it.boss_chest_bonus
	return n

# Mom's Key: extra chest POINTS on the point a beaten game is worth on its own
# (§8.2). Summed across copies, like boss_chest_bonus; 0 leaves a win worth 1.
func base_chest_bonus() -> int:
	var n: int = 0
	for it in inventory:
		if it is ItemData:
			n += it.base_chest_bonus
	return n

# ---------------------------------------------------------------------------
# Usable consumables + temporary buffs
# ---------------------------------------------------------------------------

# The overworld scene registers itself while the map is up so overworld_usable
# items can route their item_used effect to it (Winged Boots' map jump).
func set_overworld_context(scene) -> void:
	overworld_scene = scene

func clear_overworld_context(scene = null) -> void:
	# Guarded clear: only wipe if the caller is the scene we hold (or no scene
	# given), so a freshly-spawned Overworld registering before the old one's
	# _exit_tree fires can't be clobbered.
	if scene == null or overworld_scene == scene:
		overworld_scene = null

# Whether `item` can be fired right now. USABLE items need a combat/event
# context; CHARGED actives only need a full bar and can be popped from any
# screen (combat, backpack, a reward screen).
func can_fire_item(item: ItemData) -> bool:
	if item == null or inventory.find(item) == -1:
		return false
	# NORMALITY (docs/loot-passives.md §18): a relic active is a usable action.
	if not can_take_action():
		return false
	if item.is_charged():
		return item.is_fully_charged()
	if item.kind == ItemData.ItemKind.USABLE:
		# Overworld actives (Winged Boots) fire only on the map — never in combat,
		# where their effect would no-op and waste a use.
		if item.overworld_usable:
			return overworld_scene != null
		# An ordinary USABLE used to be the inverse — combat/event ONLY — and in the
		# games-first build that is a rule with nothing on the other side of it.
		# There is no combat scene any more, so `can_use_items` is really asking "is
		# an event open", and a relic like the IV Bag (spend 1 Health, take 1 Gold,
		# unlimited uses) sat in the pack with a Use button that would not press
		# except during the seconds an event happened to be up. Its whole point is
		# that you can pump it whenever you want the gold.
		#
		# `overworld_usable` still means something — it is the marker for an active
		# whose EFFECT needs the map (a jump, a teleport, an obtain) and would no-op
		# anywhere else, which is why it is checked first and answered strictly. A
		# plain usable needs nothing in particular, so it fires wherever the player
		# is standing.
		return overworld_scene != null
	return false

# Whether the OVERWORLD is mounted and able to act on a loot effect that needs it.
#
# This used to be the gate on reading a scroll at all — scrolls were an
# overworld-only consumable, on the reasoning that Teleportation only makes sense
# there and the rest carry over into whatever comes next. That is no longer the
# rule (§4.3): every piece of loot can be spent whenever the player wants it, and
# the one op that genuinely needs the map — a teleport — FIZZLES instead of being
# refused, which is a better answer than a Use button that will not press.
#
# What is left is the question `Overworld2.loot_teleport` and the overworld actives
# ask: is there a map here to move on. Kept under its old name because that is what
# it has always meant underneath.
func can_use_scrolls() -> bool:
	return overworld_scene != null

# Activates a USABLE consumable OR a CHARGED active from inventory: fires its
# item_used triggers through EffectSystem (routed into the live combat scene
# when one is registered, else scene-less). A USABLE spends a use and is dropped
# when depleted; a CHARGED active empties its bar to recharge. Returns true if
# the item fired.
func use_item(item: ItemData, target = null) -> bool:
	if not can_fire_item(item):
		return false
	# `target` is the enemy chosen via the targeting arrow for items that aim at
	# an enemy (ItemData.wants_target). Self-aimed effects still route to the
	# source, so a null target just keeps the old self-only behaviour.
	# Off the map combat_scene is null; an overworld active routes its effect to
	# the registered overworld scene instead so it can open its map UI.
	var on_overworld: bool = item.overworld_usable and overworld_scene != null
	var ctx := {
		"source": null,
		"target": target,
		"scene": overworld_scene if on_overworld else null,
		"card": null,
		"item": item,
	}
	for trig in item.triggers:
		if String(trig.get("on", "")) != "item_used":
			continue
		EffectSystem.apply_all(trig.get("effects", []), ctx)
	# Surface the activation as a toast so the outcome of using an item is always
	# visible (individual effects may add their own specific `notify` on top, e.g.
	# Wooden Nickel's "+N gold").
	Notifications.notify("Used %s" % item.display_name, Color(0.8, 0.95, 1.0))
	TriggerBus.emit_signal("item_used", {"item": item})
	if item.is_charged():
		# One USE's worth comes off the bar; it refills via the charging hooks.
		# Without a Battery that empties it, as it always did — with one, the
		# overcharge is what is left, and an active held at two uses fires twice.
		item.current_charge = maxi(0, item.current_charge - item.max_charge())
	elif on_overworld:
		# Deferred: an overworld active opens an async, cancellable picker; the
		# Overworld spends the use (consume_item_use) only once the player commits,
		# so cancelling — or finding nowhere to go — wastes nothing.
		pass
	else:
		consume_item_use(item)
	# A relic active fired is a usable action (Normality, docs/loot-passives.md §18).
	note_action()
	_recompute_item_bonuses()
	emit_signal("inventory_changed")
	return true

# Spends one USABLE charge and drops the item when depleted (clearing the action
# slot if it pointed at the final copy). max_uses == -1 is infinite (no-op). Split
# out of use_item so deferred overworld actives can spend on commit. Refreshes
# bonuses + inventory listeners since the inventory may have changed.
func consume_item_use(item: ItemData) -> void:
	if item == null or item.max_uses <= 0:
		return
	item.max_uses -= 1
	if item.max_uses <= 0:
		inventory.erase(item)
		# A spent item leaves for the same reasons any other does, so it gives
		# back its passive statuses too — this is the one removal path that does
		# not go through remove_item_at.
		_apply_status_bonuses(item, -1)
	_recompute_item_bonuses()
	emit_signal("inventory_changed")

# ---------------------------------------------------------------------------
# Charged-item charging. Items never declare cadence; these are called from the
# central hooks: combat_ended (all modes, +1 to every charged item) and the
# per-turn handlers (deckbuilder = all; action = the equipped active slot only).
# ---------------------------------------------------------------------------

# Adds `amount` charge to every charged item, clamped to each item's cost.
func charge_all_items(amount: int = 1) -> void:
	if amount == 0:
		return
	var changed: bool = false
	for it in inventory:
		if it is ItemData and it.is_charged():
			changed = _charge_item(it, amount) or changed
	if changed:
		emit_signal("inventory_changed")

# Every relic in the pack that runs on charges. The carried copies, not the
# templates, since what a charge lands on is a bar that exists.
func chargeable_items() -> Array:
	return inventory.filter(func(it): return it is ItemData and it.is_charged())

# Every WAND in the pack with room in it (docs/wands-design.md §7). A wand runs on
# charges exactly as a relic does, and a run holding one is holding something a
# charge can land on — so anything that charges items charges these too, and the
# content that does it says so on its card.
#
# THE FULL ONES ARE LEFT OUT, where `chargeable_items` includes them. A relic's
# fullness is on the relic and `charge_item` reports whether the bar moved; a
# wand's is on the pack ENTRY, so the caller needs the entry either way and
# filtering here is what stops 48 Hour Energy spending all three of its charges on
# the one full wand in the pack.
func chargeable_wands() -> Array:
	var out: Array = []
	for entry in loot_items:
		if not (entry is Dictionary) or String(entry.get("type", "")) != "wand":
			continue
		if WandSystem.charges_of(entry) < WandSystem.charge_cap(entry):
			out.append(entry)
	return out

# Every WEAPON in the pack with room in it (docs/loot-passives.md §12) — left out
# when full, as a full wand is, for the same reason.
func chargeable_weapons() -> Array:
	return loot_items.filter(func(e): return WeaponSystem.is_weapon(e) and WeaponSystem.room(e) > 0)

# Every FOOD in the pack (docs/loot-passives.md §11): a piece working a `charges=N`
# trigger — a food, or a Blueprint copying one. Never full: a food charged to its
# number pays and starts again.
func chargeable_foods() -> Array:
	var out: Array = []
	for row in LootPassives.active():
		if int(row.get("slot", -1)) >= 0 and not _charges_trigger(row).is_empty() \
				and not out.any(func(e): return is_same(e, row["entry"])):
			out.append(row["entry"])
	return out

# Everything a charge can land on — CHARGEABLE ITEMS AND LOOT: relics, wands,
# weapons and food. The one list the `charge` op and `charge_random` draw from
# (PillSystem._charge, EffectSystem._h_charge_random). Appended rather than merged
# in some order, and nothing downstream reads the order: the op picks at random.
func chargeable_things() -> Array:
	var out: Array = chargeable_items()
	out.append_array(chargeable_wands())
	out.append_array(chargeable_weapons())
	out.append_array(chargeable_foods())
	return out

# The `charges=N` trigger an active() row works, as {trig, n}, or {}.
func _charges_trigger(row: Dictionary) -> Dictionary:
	var it = row.get("item")
	if not (it is ItemData):
		return {}
	for trig in (it as ItemData).triggers:
		if bool(trig.get("charges", false)):
			return {"trig": trig, "n": LootPassives.every_for(trig, row)}
	return {}

# The active() row for a carried piece, by identity, or {}.
func _passive_row_for(entry) -> Dictionary:
	for row in LootPassives.active():
		if is_same(row["entry"], entry):
			return row
	return {}

# FANNY PACK (docs/loot-passives.md §12): a charge landing on a piece in a bag with
# a `charge_bonus` has that chance to land a second time. 1 when it does, else 0.
#
# A PIECE ACROSS TWO BAGS IS IN BOTH (§10): each bag under it rolls its own
# chance, so two Fanny Packs under one Longsword are two chances at +1 each.
func _bag_charge_bonus(slot: int) -> int:
	if slot < 0:
		return 0
	var landed: int = 0
	for b in bags_of_slot(slot):
		var bdef: BagData = bag_def(pack_bags[b])
		if bdef == null or bdef.charge_bonus_chance <= 0.0:
			continue
		# Luck is for it (Favour.HIGH, the owner, 3 Dec 2026): the extra Charge is
		# the outcome the bag is carried for.
		if not Stats.roll_chance(Stats.run_rng(), bdef.charge_bonus_chance * 100.0, Stats.Favour.HIGH):
			continue
		for r in LootPassives.active():
			if int(r.get("bag", -1)) == b:
				LootPassives.announce(r, "+1 extra Charge")
				break
		landed += 1
	return landed

# CHARGE ONE PIECE OF LOOT by `amount` — a wand, a weapon or a food — and report how
# many charges landed. The one door every source comes through (a goal, a pill, a
# penny, a Hairpin), so a Fanny Pack's extra applies to all of them alike.
#
# A FOOD IS CHARGED BY COUNTING TOWARD ITS PAYOUT, one charge at a time through
# `_count_every`, and pays through `_run_trigger` exactly as a defeated enemy makes
# it pay — so charging a Garlic four times from 0 is +3 Temporary Shield, once.
func charge_loot_entry(entry, amount: int) -> int:
	if not (entry is Dictionary) or amount <= 0:
		return 0
	var slot: int = -1
	for i in range(loot_items.size()):
		if is_same(loot_items[i], entry):
			slot = loot_slot_of(i)
			break
	var landed: int = 0
	if WeaponSystem.is_weapon(entry):
		landed = WeaponSystem.add_charges(entry, amount)
		if landed > 0:
			landed += WeaponSystem.add_charges(entry, _bag_charge_bonus(slot))
			# "When charging a weapon" (Dumb Bell, Well-Done Steak): once per
			# charging that moved the bar, from whatever charged it.
			TriggerBus.weapon_charged.emit({"slot": slot, "amount": landed,
				"weapon": entry.get("id", &"")})
	elif String(entry.get("type", "")) == "wand":
		var before: int = WandSystem.charges_of(entry)
		WandSystem.add_charges(entry, amount)
		if WandSystem.charges_of(entry) > before:
			WandSystem.add_charges(entry, _bag_charge_bonus(slot))
		landed = WandSystem.charges_of(entry) - before
	else:
		var row: Dictionary = _passive_row_for(entry)
		var ct: Dictionary = _charges_trigger(row)
		if ct.is_empty():
			return 0
		for _i in range(amount):
			if _count_every(row["item"], row, ct["trig"], int(ct["n"])):
				_run_trigger(row["item"], ct["trig"], {}, row)
			landed += 1
	if landed > 0:
		emit_signal("inventory_changed")
	return landed

# Top up one thing from `chargeable_things`, whichever kind it is, and report
# whether its bar actually moved. The `charge` op is written against this rather
# than against the two halves, so a relic and a wand can never drift on what
# "charged it" means.
func charge_thing(thing, amount: int) -> bool:
	if thing is ItemData:
		return charge_item(thing, amount)
	# A wand, a weapon or a food. The entry in `loot_items` IS this dictionary (the
	# chargeable_* lists hand back the live rows, not copies), so writing the count
	# writes it into the pack; `charge_loot_entry` emits the signal, since whoever
	# moved the number owns telling the screen about it.
	if thing is Dictionary:
		return charge_loot_entry(thing, amount) > 0
	return false

# What one chargeable thing is CALLED, for the line a charge effect writes. A
# relic answers with its display name; a wand answers with whatever the run knows
# it as, which is its material while it is still a mystery — a pill that charged
# "Wand of Fire" would identify it for free, and the charge is not the gamble.
func charge_thing_name(thing) -> String:
	if thing is ItemData:
		return thing.display_name
	if thing is Dictionary:
		return LootSystem.display_name(thing)
	return ""

# How full one is, and how full it can get — the pair `charge` needs to fill a bar
# to the top without knowing which kind it is holding.
func charge_thing_room(thing) -> int:
	if thing is ItemData:
		return maxi(0, relic_charge_cap(thing) - thing.current_charge)
	if thing is Dictionary and String(thing.get("type", "")) == "wand":
		return maxi(0, WandSystem.charge_cap(thing) - WandSystem.charges_of(thing))
	if WeaponSystem.is_weapon(thing):
		return WeaponSystem.room(thing)
	# A food's "room" is how far it is from paying — fully charging one pays it.
	if thing is Dictionary:
		var row: Dictionary = _passive_row_for(thing)
		var ct: Dictionary = _charges_trigger(row)
		if not ct.is_empty():
			var key: String = LootPassives.count_key("%s#%d" % [String(ct["trig"].get("on", "")),
				(row["item"] as ItemData).triggers.find(ct["trig"])], row)
			var have: int = int((thing.get("every_count", {}) as Dictionary).get(key, 0))
			return maxi(1, int(ct["n"]) - have)
	return 0

# Public front for _charge_item: tops one relic's bar up by `amount` and reports
# whether the bar actually moved, so a caller can tell "charged it" from "it was
# already full" and say the right thing.
func charge_item(it: ItemData, amount: int) -> bool:
	if not (it is ItemData) or not it.is_charged() or amount == 0:
		return false
	var moved: bool = _charge_item(it, amount)
	if moved:
		emit_signal("inventory_changed")
	return moved

# Clamps one item's bar; returns true if its fill actually moved. The ceiling is
# full PLUS a use's worth per Battery (`relic_charge_cap`).
func _charge_item(it: ItemData, amount: int) -> bool:
	var before: int = it.current_charge
	it.current_charge = clampi(it.current_charge + amount, 0, relic_charge_cap(it))
	return it.current_charge != before

func _count_items(id: StringName) -> int:
	var n: int = 0
	for it in inventory:
		if it is ItemData and it.id == id:
			n += 1
	return n

# Wipes consumable buffs. Called at combat end (deckbuilder/strategy), on
# leaving a room (action), and when an event closes.
func clear_temp_buffs() -> void:
	if temp_stat_bonus.is_empty():
		return
	temp_stat_bonus.clear()
	emit_signal("stats_changed")

# ---------------------------------------------------------------------------
# Inventory mutation — every add goes through here so each entry is its
# own duplicated Resource. Two copies of the same item never share state,
# which lets the upgrade/downgrade mechanic (and any future per-item
# interaction) target a single slot without leaking into the others.
# ---------------------------------------------------------------------------

func add_item(template: ItemData) -> ItemData:
	# `template` is the shared Resource loaded from .tres. We duplicate
	# deeply so triggers/tags/stat_bonuses can never alias between slots.
	# Weapon items also append their linked CardInstance to the deck
	# with source_weapon_id set, sealing the bidirectional pair.
	if template != null:
		GameStats.mark_seen("item", template.id)   # in the pack is seen (Collection)
	if template == null:
		return null
	var inst: ItemData = _mint_item(template)
	# Snapshot the run resources BEFORE anything the pickup does lands, so the
	# pickup can REPORT what it changed. An item's payload is its passive
	# stat_bonuses (a passive +1 Bash, folded in by the recompute below) plus its
	# item_acquired effects (Lunch: +2 Max Health, +2 Health) — both used to land
	# silently, so the numbers moved with nothing saying so, which reads as "the
	# item did nothing".
	var before: Dictionary = run_resource_snapshot()
	_recompute_item_bonuses()
	# The status half of the passive grant, put up alongside the stat bonuses the
	# recompute just folded in, and for the same reason: it is held UP by the
	# slot. remove_item_at takes it back down.
	_apply_status_bonuses(inst, 1)
	_fire_item_acquired(inst)
	# Everything the pickup moved — passive stat_bonuses and item_acquired effects
	# alike — in one player-facing line.
	var gained: String = describe_resource_gains(before)
	if gained != "":
		Notifications.notify("%s: %s" % [inst.display_name, gained], Color(0.7, 1.0, 0.7))
		GameLog.add("%s: %s" % [inst.display_name, gained], Color(0.7, 1.0, 0.7))
	TriggerBus.emit_signal("item_acquired", {"item": inst})
	emit_signal("inventory_changed")
	# ULTRA DUPLICATOR: one extra copy per Duplicator held. A copy pays everything
	# the item pays (so a Lunch's +2 Max Health lands twice, as two Lunches would),
	# but it never copies itself — `_duplicating` is the guard — and the Duplicator
	# just picked up does not count toward its own copy.
	# IT COMPOUNDS ON PURPOSE: a Duplicator picked up while holding N arrives with N
	# copies of itself, so the count roughly doubles each time. The test bot's run
	# that reached ~150 of them was raised with the owner, who kept it (4 Dec 2026:
	# "it's supposed to be really strong") — don't cap it.
	if not _duplicating:
		var copies: int = item_duplicates(inst)
		if copies > 0:
			_add_copies(template, copies)
	return inst

# A fresh instance of `template` in the pack, set up the way every pickup starts.
func _mint_item(template: ItemData) -> ItemData:
	var inst: ItemData = _append_item_internal(template, 0)
	# Charged actives start full (Isaac-style) unless the item opts out.
	if inst.is_charged():
		inst.current_charge = inst.max_charge() if inst.starts_charged else 0
	# An incremental relic counts from zero, whenever in the run it is taken —
	# the template's counter is a schema default and never a tally, but a copy
	# minted from a duplicated INSTANCE (Duplicator, the dev panel) would inherit
	# one, so the slot is zeroed here rather than trusted.
	inst.counter_value = 0
	set_relic_claims(inst, {})
	return inst

# Fire item_acquired triggers AFTER the inventory + stat recompute so
# the pickup hook sees the new max_hp (Lunch's +8 HP lands on top of
# the +8 Max HP its stat_bonuses just contributed). Scene-less — only
# handlers that don't need a combat scene (gain_hp, gain_gold, …) are
# valid here.
func _fire_item_acquired(inst: ItemData) -> void:
	for trig in inst.triggers:
		if String(trig.get("on", "")) != "item_acquired":
			continue
		for effect in trig.get("effects", []):
			EffectSystem.apply(effect, {
				"source": null, "target": null, "scene": null, "card": null,
			})

# THE DUPLICATOR'S COPIES, MINTED IN ONE PASS (5 Dec 2026). They used to go
# through add_item one at a time, and every one re-added the bonuses of the whole
# pack — twice, since inventory_changed recomputes too — and raised its own
# "Acquired" toast, overlay note and achievement check. That is nothing at one
# Duplicator and a freeze at the 255 the test bot's run reached: a pack of 3,226
# items took 2.4–5 s a pickup and froze on a chest for over 20 s. Now every copy
# is put in the pack, the bonuses are added up ONCE, and then each copy pays its
# held statuses and its pickup effects, in that order — the copies' Max Health is
# all in before any of their healing lands, which only ever leaves room for it.
# One line says what they brought, one item_acquired carries their number
# (`copies`), and the pack says it changed once. The owner kept the compounding
# and agreed to this (5 Dec 2026): same strength, same end state.
func _add_copies(template: ItemData, copies: int) -> void:
	_duplicating = true
	var before: Dictionary = run_resource_snapshot()
	var made: Array = []
	for _i in range(copies):
		made.append(_mint_item(template))
	_recompute_item_bonuses()
	for c in made:
		_apply_status_bonuses(c, 1)
	# THE COPIES' LOOT IS OFFERED ONCE, all of it together (the test bot, 9 Dec
	# 2026). A Cauldron taken off the haul screen with 63 Duplicators held made 64
	# copies, each offering its potions to the table there, and the table redrew
	# itself whole for every offer: 369 potions, 64 rebuilds of a growing table,
	# 23 s headless. Drawn, the engine's message queue ran out of room and the game
	# crashed. The potions are rolled as they always were and land on the same
	# table, in one offer.
	_holding_offers = true
	for c in made:
		_fire_item_acquired(c)
	_holding_offers = false
	var held: Array = _offers_held
	_offers_held = []
	if not held.is_empty():
		loot_offered.emit(held)
	var shown: String = template.display_name
	var gained: String = describe_resource_gains(before)
	var line: String = "Ultra Duplicator: an extra %s%s!" % [shown,
		(" x%d" % copies) if copies > 1 else ""]
	if gained != "":
		line += " " + gained
		GameLog.add("%s x%d: %s" % [shown, copies, gained], Color(0.7, 1.0, 0.7))
	Notifications.notify(line, Color(0.7, 1.0, 0.7))
	TriggerBus.emit_signal("item_acquired", {"item": made[0], "copies": copies})
	emit_signal("inventory_changed")
	_duplicating = false

# True while add_item is minting Ultra Duplicator copies, so a copy is not copied.
var _duplicating: bool = false
# While the copies' pickups fire, the loot they offer is gathered here and sent
# on as one offer when they are done (see _add_copies).
var _holding_offers: bool = false
var _offers_held: Array = []

# THE PACK'S STANDING ANSWERS, KEPT UNTIL THE PACK CHANGES. A Max Health gain asks
# the whole pack the same four questions: is there a Salt Shaker
# (stat_gain_bonus_for), a relic that scales off Max Health (scales_with), and a
# relic whose statuses wait on Health (twice, once for the cap and once for the
# fill). The board's size asks two more for every cell (_grid_item_counts). The
# answers depend only on WHICH items are held, so they are kept until that changes.
#
# This used to be switched on only around Ultra Duplicator's copies (5 Dec 2026),
# and that was the one batch it covered. The test bot's next freeze (9 Dec 2026)
# came from outside it: a pack of 3,321 relics held 258 Dragon Fruits, one gold
# payout fired all 258, and each one's +1 Max Health walked the pack four times
# (~1.8 ms a walk, 7 ms a Fruit). That is 1.8 s for one payout, and Echo Chamber
# replaying three loot paid out several times: one Fruit Juice froze the game
# for 10 s.
#
# THE KEY IS THE INVENTORY'S HASH, HELD ALIVE. The engine hashes the array natively
# (12 µs for 3,321 relics, against ~1.8 ms for one walk in GDScript), and the hash
# changes on any append, erase, swap, clear or reassignment. So a test or an
# effect that edits `inventory` directly is still answered right. But an object
# hashes by its ADDRESS: a relic that is taken out and freed, then replaced by a
# new one in the same slot, can come back at the same address, and the pack
# hashes the same. Measured, that happened 200 times out of 200. So the memo
# keeps a shallow copy of the pack it worked its answers out from
# (`_pack_memo_held`, copy-on-write, 0.1 µs). Every relic in it stays alive, and
# no new relic can take an old one's address while the answers stand.
#
# What it does NOT see is a field changed on an item already held. Nothing does
# that: an ItemData's stat_gain_bonus, scaling, status condition and grid flags are
# content, set before the item is ever taken.
var _pack_memo: Dictionary = {}
var _pack_memo_key: int = 0
var _pack_memo_held: Array = []

func _pack_memo_has(key: String) -> bool:
	var now: int = inventory.hash()
	if now != _pack_memo_key or _pack_memo_held.size() != inventory.size():
		_pack_memo.clear()
		_pack_memo_key = now
		_pack_memo_held = inventory.duplicate()
		return false
	return _pack_memo.has(key)

func _pack_memo_keep(key: String, value: Variant) -> void:
	_pack_memo[key] = value

# How many extra copies of `obtained` the held Ultra Duplicators owe: one per
# Duplicator in the pack, not counting `obtained` itself.
func item_duplicates(obtained: ItemData = null) -> int:
	var n: int = 0
	for it in inventory:
		if it is ItemData and it != obtained and it.duplicate_items:
			n += 1
	return n

# The run resources a pickup / effect can move, as one flat dictionary. Paired
# with describe_resource_gains to turn "an item was acquired" into "+2 Max
# Health, +2 Health" without every item having to author a `notify` string.
# Keyed by the player-facing name, in HUD order.
func run_resource_snapshot() -> Dictionary:
	return {
		"Health": hp, "Max Health": max_hp, "Shields": shields,
		"Bash": bash, "Dash": dash_charges, "Push": push,
		"Transmute": transmute, "Scramble": scramble, "Bombs": bombs,
		"Keys": keys, "Chests": pending_chests, "Gold": gold,
	}

# Human-readable diff between `before` (from run_resource_snapshot) and now,
# e.g. "+2 Max Health, +2 Health". Empty when nothing moved.
func describe_resource_gains(before: Dictionary) -> String:
	var parts: Array = []
	var now: Dictionary = run_resource_snapshot()
	for key in now.keys():
		var delta: int = int(now[key]) - int(before.get(key, now[key]))
		if delta != 0:
			parts.append("%s%d %s" % ["+" if delta > 0 else "", delta, key])
	return ", ".join(parts)

# True when an owned item makes the player immune to gaining `status_id` (Ginger
# → "weak", Turnip → "frail"). Called from the player actor's add_status so the
# block lands in every combat mode regardless of where the status came from.
func is_status_immune(status_id: StringName) -> bool:
	var key: String = String(status_id)
	for item in inventory:
		if item is ItemData and not item.status_immunity.is_empty():
			if key in item.status_immunity:
				return true
	return false

# Extra stacks every owned relic adds when the PLAYER lays `status_id` on an enemy
# (Empty Syringe: +1 Bleed, +1 Poison). Read by GameLoop2.player_stun, the one
# funnel every player-laid status goes through. 0 for almost every status.
func status_amplify_bonus(status_id: StringName) -> int:
	var key: String = String(status_id)
	var bonus: int = 0
	for item in inventory:
		if item is ItemData and not item.status_amplify.is_empty():
			bonus += int(item.status_amplify.get(key, 0))
	return maxi(0, bonus)

# Flat per-hit damage every owned item grants to the player's attacks of the
# given damage_type (Focus Crystal -> +1 melee). Read by Stats.damage_bonus.
func attack_damage_bonus(damage_type: String) -> int:
	var bonus: int = 0
	for item in inventory:
		if item is ItemData and not item.attack_damage_bonus.is_empty():
			bonus += int(item.attack_damage_bonus.get(damage_type, 0))
	return bonus

# True when any owned item carries leftover energy across turns (Ice Cream).
# Combat scenes gate their per-turn energy carry-over on this.
func has_energy_carryover_item() -> bool:
	for item in inventory:
		if item is ItemData and item.carries_leftover_energy:
			return true
	return false

# Paper Bag (and any future mirror item): the pool of stat ids whose maximum
# `stat_id` reads as while owned, merged across every owned item. Empty when no
# item mirrors this stat. Read by Stats.get_value() on every lookup, so the
# derived value tracks temporary buffs live. Weapon slot can't hold a mirror
# item, so inventory is the only source.
func stat_mirror_pool(stat_id: StringName) -> Array:
	var pool: Array = []
	var key := String(stat_id)
	for item in inventory:
		if not (item is ItemData) or item.stat_mirror.is_empty():
			continue
		if not item.stat_mirror.has(key):
			continue
		for s in item.stat_mirror[key]:
			var sn := StringName(s)
			if not pool.has(sn):
				pool.append(sn)
	return pool

func remove_item_at(index: int) -> void:
	if index < 0 or index >= inventory.size():
		return
	var gone: ItemData = inventory[index] as ItemData
	inventory.remove_at(index)
	if gone != null:
		_apply_status_bonuses(gone, -1)
		if gone.overcharge > 0:
			_trim_overcharge()
	_recompute_item_bonuses()
	emit_signal("inventory_changed")

# A BATTERY LEFT (sold, stolen, eaten, binned): what it was holding goes with it.
# Every bar above its new ceiling comes down to it — a relic's, a wand's, a
# weapon's — so the pack never holds charge past full without a Battery to hold
# it in, and no reader has to know a Battery was ever there.
func _trim_overcharge() -> void:
	for it in inventory:
		if it is ItemData and it.is_charged():
			it.current_charge = mini(it.current_charge, relic_charge_cap(it))
	for entry in loot_items:
		if not (entry is Dictionary):
			continue
		if WeaponSystem.is_weapon(entry):
			entry["charges"] = mini(int(entry.get("charges", 0)), WeaponSystem.charge_cap(entry))
		elif String(entry.get("type", "")) == "wand" and entry.has("charges"):
			entry["charges"] = mini(WandSystem.charges_of(entry), WandSystem.charge_cap(entry))

# Puts an item's `status_bonuses` up (direction 1) or takes them back down (-1).
# apply_status prunes a stack count that reaches zero, so an item leaving cannot
# leave a hollow entry behind; and because it is additive rather than a set, a
# second copy of the same passive stacks and only its own share comes off when it
# goes. Statuses gained any OTHER way (The Mark's pickup, an event) are untouched
# — the item only ever gives back exactly what it put in.
func _apply_status_bonuses(item: ItemData, direction: int) -> void:
	if item == null or item.status_bonuses.is_empty():
		return
	# A grant held only WHILE something is true is the sync's to switch, not the
	# slot's to put up (Whore of Babylon, _sync_conditional_statuses).
	if not item.status_condition.is_empty():
		_sync_conditional_statuses()
		return
	for key in item.status_bonuses.keys():
		var stacks: int = int(item.status_bonuses[key]) * direction
		if stacks != 0:
			apply_status(StringName(key), stacks)

# --- the pack's held-up grants (docs/loot-passives.md §4) -------------------------
#
# A relic puts its status grant up when it arrives and takes it down when it goes.
# A pack piece cannot work that way, because what it holds up depends on WHERE IT
# IS: a Blueprint beside a Goat Hoof holds a point of Speed, and one dragged a slot
# over does not. So the pack's statuses are the difference between what the
# arrangement wants now and what it was holding a moment ago, applied on every
# change — and, like a relic's, only ever its own share: Speed gained any other way
# is never the pack's to take back.
var _applied_pack_statuses: Dictionary = {}

# --- relic statuses held only WHILE a condition holds (ItemData.status_condition) --
#
# Whore of Babylon: +3 Strength and +1 Speed at 2 Health or less. The same diff the
# pack's statuses use: what the held relics whose condition is met want, against
# what was applied a moment ago, re-asked whenever Health or the relics change.
# Only ever its own share, so Strength gained any other way is never taken back.
var _applied_conditional_statuses: Dictionary = {}

func _conditional_statuses_wanted() -> Dictionary:
	var want: Dictionary = {}
	for item in _conditional_status_items():
		if not item.status_condition_met():
			continue
		for k in item.status_bonuses.keys():
			want[String(k)] = int(want.get(String(k), 0)) + int(item.status_bonuses[k])
	return want

# The held relics whose statuses wait on a condition (Whore of Babylon). Which
# ones are held is a pack question; whether each condition is met is asked fresh.
func _conditional_status_items() -> Array:
	if _pack_memo_has("conditional"):
		return _pack_memo["conditional"]
	var items: Array = []
	for it in inventory:
		if it is ItemData and not (it as ItemData).status_condition.is_empty() \
				and not (it as ItemData).status_bonuses.is_empty():
			items.append(it)
	_pack_memo_keep("conditional", items)
	return items

func _sync_conditional_statuses() -> void:
	var want: Dictionary = _conditional_statuses_wanted()
	if want.is_empty() and _applied_conditional_statuses.is_empty():
		return
	var keys: Dictionary = {}
	for k in want.keys():
		keys[k] = true
	for k in _applied_conditional_statuses.keys():
		keys[k] = true
	var before: Dictionary = _applied_conditional_statuses
	_applied_conditional_statuses = want
	for k in keys.keys():
		var delta: int = int(want.get(k, 0)) - int(before.get(k, 0))
		if delta != 0:
			apply_status(StringName(k), delta)

# A save load restores the statuses with this share already in them.
func adopt_conditional_statuses() -> void:
	_applied_conditional_statuses = _conditional_statuses_wanted()

# THE PACK'S SHARE IS ASKED AGAIN ONLY WHEN THE PACK HAS MOVED (the test bot, 10 Dec
# 2026). `inventory_changed` is said for a relic as much as for loot, and a relic
# moves neither the statuses the pack's pieces hold up nor which food is ready:
# both are a function of the pieces (their counts included), the bags, the smelted
# pieces and whether a Link Cable joins them, and nothing else. On a pack of 167
# pieces in 45 bags the two asked 42 ms between them, and a Calling Bell taken with
# 127 Ultra Duplicators hands out 384 relics one by one: 5 s of a frozen game for
# a pack that never moved. So the pair is skipped when that state hashes as it did
# the last time they ran.
#
# …AND WHEN WHAT THEY KEPT IS STILL WHAT THEY LEFT. A new run or a load hands both
# a fresh record (`_applied_pack_statuses`, `_ready_foods`) for a pack that can hash
# exactly as the last one did — the same starting piece in two tests — and a
# skipped sync would then never apply that piece's status. They are compared by
# identity, so any reassignment at all is a reason to ask again.
var _pack_synced_key: int = 0
var _pack_synced_statuses: Dictionary = {}
var _pack_synced_ready: Array = []

func _pack_share_key() -> int:
	return [loot_items, pack_bags, smelted_loot, links_loot()].hash()

func _on_pack_changed() -> void:
	_recompute_item_bonuses()
	if _pack_share_key() == _pack_synced_key \
			and is_same(_pack_synced_statuses, _applied_pack_statuses) \
			and is_same(_pack_synced_ready, _ready_foods):
		return
	_sync_pack_statuses()
	_note_ready_foods()
	# Read AFTER the pair: a status they applied can itself have moved the pack (and
	# answered it in a nested call), and the state to compare with next is this one.
	_pack_synced_key = _pack_share_key()
	_pack_synced_statuses = _applied_pack_statuses
	_pack_synced_ready = _ready_foods

# THE FOOD A MOVE HAS MADE READY (docs/loot-passives.md §11), said out loud.
#
# A food beside more food needs fewer charges — and a move can bring that number
# down to what the piece ALREADY holds. It does not pay on the spot: the count
# only moves on a charge, so it pays on the next one. That is the rule, and a
# piece sitting at "3/3" without having gone off reads like a bug unless the game
# says so the moment it happens. Only a rearrangement can make a food ready (a
# charge that reaches the number pays and starts again), so "newly ready" is
# exactly "a move did this".
var _ready_foods: Array = []

func _note_ready_foods() -> void:
	var now: Array = []
	# Every piece is asked about, so the pack's passives and layout are worked out
	# once for all of them (see LootPassives.kill_progress).
	var rows: Array = LootPassives.active()
	var layout: Array = loot_layout()
	# Each piece's own rows, in their order, found in one pass: kill_progress reads
	# only the rows anchored on the piece it is asked about, and handing it the
	# whole pack made this pieces x rows (25,000 checks on a pack of 167).
	var mine: Dictionary = _rows_by_piece(rows, layout)
	for i in range(loot_items.size()):
		if not mine.has(i):
			continue
		var p: Dictionary = LootPassives.kill_progress(i, mine[i], layout)
		if not p.is_empty() and bool(p.get("ready", false)):
			now.append(loot_items[i])
			if not _ready_foods.any(func(e): return is_same(e, loot_items[i])):
				Notifications.notify(
					"%s is ready — the food beside it lowered its target to %d. It needs one more charge to pay." % [
						LootSystem.display_name(loot_items[i]), int(p["need"])],
					UITheme.ACCENT)
	_ready_foods = now

# active() rows grouped by the piece (index into loot_items) each is anchored on,
# each piece's rows in the order active() gave them. A bag's or a smelted piece's
# row (slot -1) belongs to no piece.
static func _rows_by_piece(rows: Array, layout: Array) -> Dictionary:
	var out: Dictionary = {}
	for row in rows:
		var slot: int = int(row.get("slot", -1))
		if slot < 0 or slot >= layout.size():
			continue
		var index: int = int(layout[slot])
		if index < 0:
			continue
		if not out.has(index):
			out[index] = []
		(out[index] as Array).append(row)
	return out

func _sync_pack_statuses() -> void:
	var want: Dictionary = LootPassives.desired_statuses()
	var keys: Dictionary = {}
	for k in want.keys():
		keys[k] = true
	for k in _applied_pack_statuses.keys():
		keys[k] = true
	for k in keys.keys():
		var delta: int = int(want.get(k, 0)) - int(_applied_pack_statuses.get(k, 0))
		if delta != 0:
			apply_status(StringName(k), delta)
	_applied_pack_statuses = want

# A save load restores the player's statuses WITH the pack's share already in them,
# so the grants are adopted as standing rather than applied a second time.
func adopt_pack_statuses() -> void:
	_applied_pack_statuses = LootPassives.desired_statuses()
	# …and the food it was saved with ready is not news (see _note_ready_foods).
	_ready_foods = []
	var rows: Array = LootPassives.active()
	var layout: Array = loot_layout()
	var mine: Dictionary = _rows_by_piece(rows, layout)
	for i in range(loot_items.size()):
		if mine.has(i) and bool(LootPassives.kill_progress(i, mine[i], layout).get("ready", false)):
			_ready_foods.append(loot_items[i])

# BIN a carried piece — the one place that says a piece was thrown away rather
# than spent or traded (LootWindow and the drop modal both come through here). A
# card binned is Trading Card's moment, so it is announced before the piece goes.
#
# A CURSE CARD is never binned (docs/loot-passives.md §18), and neither is a pinned
# piece: `can_leave_pack` is the one rule for both.
func discard_loot_at(index: int) -> void:
	if index < 0 or index >= loot_items.size() or not can_leave_pack(loot_items[index]):
		return
	var entry = loot_items[index]
	remove_loot_at(index)
	note_loot_binned(entry)

# A piece went into the bin from anywhere — the pack, the battlefield floor, or an
# effect that destroyed it (`destroy_loot_at`). It joins the destroyed pile Exhume
# draws from, and a card is Trading Card's moment.
func note_loot_binned(entry) -> void:
	if not (entry is Dictionary) or (entry as Dictionary).is_empty():
		return
	# A CURSE destroyed by an effect is GONE: not on the pile for Exhume to hand
	# back, and not a card Trading Card pays for (docs/loot-passives.md §18).
	if is_curse_entry(entry):
		return
	var kept: Dictionary = (entry as Dictionary).duplicate(true)
	kept.erase("pack_slot")
	kept.erase("pack_cells")
	kept.erase("rot")
	destroyed_loot.append(kept)
	if String(entry.get("type", "")) == "card":
		TriggerBus.card_binned.emit({"card": entry.get("id", &"")})

# DESTROY the carried piece at `index`: gone from the pack, and binned — destroying
# loot trashes it (the owner, 18 Oct 2026), so it is on the destroyed pile and a
# destroyed card pays Trading Card exactly as one dragged to the bin does. Every
# effect that destroys a piece comes through here (the destroying cards, an enemy's
# Degradation, a scroll catching fire). Returns the entry, or {} for a bad index.
#
# A curse that cannot be destroyed (Curse of the Bell) is refused here, so every
# destroying effect respects it; the ones that PICK a victim also leave it out of
# the pick (`can_destroy`), so they do not waste their shot on it.
func destroy_loot_at(index: int) -> Dictionary:
	if index < 0 or index >= loot_items.size() or not (loot_items[index] is Dictionary):
		return {}
	if not can_destroy(loot_items[index]):
		return {}
	var entry: Dictionary = loot_items[index]
	remove_loot_at(index)
	note_loot_binned(entry)
	return entry

# Take back the piece at `at` on the destroyed pile (Exhume): off the pile and
# OFFERED, like any piece the run hands over, so a full pack asks rather than losing
# it. Returns the entry, or {} when there is nothing there.
func exhume_loot(at: int) -> Dictionary:
	if at < 0 or at >= destroyed_loot.size():
		return {}
	var entry: Dictionary = destroyed_loot[at]
	destroyed_loot.remove_at(at)
	offer_loot_entries([entry.duplicate(true)])
	return entry

# OFFER pieces already rolled, as `offer_loot` offers fresh ones: on `loot_offered`
# when a screen is listening, straight into the pack when not (headless, tests).
func offer_loot_entries(entries: Array) -> void:
	if entries.is_empty():
		return
	if has_connections("loot_offered"):
		if _holding_offers:
			_offers_held.append_array(entries)
			return
		loot_offered.emit(entries)
		return
	for e in entries:
		if e is Dictionary:
			take_loot_entry(e)

# Removes a specific owned item instance by reference (Unstable Genome's
# destroy_self). No-op if it isn't in the inventory.
func remove_item(item: ItemData) -> void:
	var idx: int = inventory.find(item)
	if idx >= 0:
		remove_item_at(idx)

func _append_item_internal(template: ItemData, upgrade_level: int) -> ItemData:
	# Internal: duplicates and appends without firing the recompute /
	# signal. apply_character batches several adds and recomputes once
	# at the end. Always mints a fresh instance_id so weapon coupling
	# survives even when add_item is bypassed.
	var inst: ItemData = template.duplicate(true)
	inst.upgrade_level = upgrade_level
	inst.instance_id = _next_item_instance_id
	_next_item_instance_id += 1
	inventory.append(inst)
	return inst

# Deck-tag card counting backed the combat `of: "deck_tag:<tag>"` item scaling.
# The deck is gone with the combat cut (§11), so this is always 0 now; kept as a
# stub so the item-scaling recompute below stays valid for any legacy 1.0 item.
func _count_deck_cards_with_tag(_tag: String) -> int:
	return 0

# Applies a delta-tracked, Handcuffs-aware contribution to live max_hp.
# `total` is the nominal (uncapped) running total a source wants to
# contribute this recompute; `applied` is how much of it actually landed on
# live max_hp last time. Returns the new `applied` value. When max_hp_cap
# suppresses part of an increase, the returned value under-reports `total` on
# purpose — that gap is what lets a later cap removal (Handcuffs sold) replay
# the missing delta instead of losing it permanently.
func _apply_capped_max_hp_delta(total: int, applied: int) -> int:
	var delta: int = total - applied
	if delta == 0:
		return applied
	var new_max: int = max_hp + delta
	if max_hp_cap >= 0:
		new_max = mini(new_max, max_hp_cap)
	var actual_delta: int = new_max - max_hp
	max_hp = maxi(0, new_max)
	hp = mini(hp, max_hp)
	_sync_conditional_statuses()
	emit_signal("hp_changed", hp, max_hp)
	return applied + actual_delta

# Walks inventory + equipped_weapon and rebuilds item_stat_bonus from
# every effective_stat_bonuses() pass. Vitals (max_hp, max_energy) are
# applied as direct deltas — the _applied_item_* fields track our
# running contribution so an upgrade or remove only moves the change.
func _recompute_item_bonuses() -> void:
	var totals: Dictionary = {}
	var max_hp_total: int = 0
	var max_energy_total: int = 0
	var sources: Array = []
	sources.append_array(inventory)
	if equipped_weapon != null:
		sources.append(equipped_weapon)
	# The pack's passives hold their stat grants up the same way (Lucky Toe's +1
	# Luck, docs/loot-passives.md §4) — one relic-shaped source per piece at work,
	# a Blueprint's copy included, so arranging the pack moves the numbers.
	for passive in LootPassives.active():
		sources.append(passive["item"])

	# ONE PASS over the sources (the test bot, 10 Dec 2026): a Calling Bell taken
	# with 127 Ultra Duplicators adds 384 relics one at a time, each one recomputes
	# a pack of up to 900, and the cap check and the scaling filter were a walk
	# each on top of this one. Nothing in the walk has a side effect, so the cap is
	# settled after it exactly as it was before it.
	#
	# …and a relic that grants no flat stat costs no more than a look (the test
	# bot, 10 Dec 2026): most relics carry no stat_bonuses at all, and asking each
	# for `effective_stat_bonuses()` made a fresh copy of an empty Dictionary per
	# relic per recompute. A Calling Bell with 511 Ultra Duplicators held is 1,537
	# pickups over a pack growing to 5,100 (session AS, seed 541006), and the
	# recomputes were 29 s of its 38. The sum is the same one: an unupgraded relic's
	# effective bonuses ARE its stat_bonuses, read here without the copy.
	var has_cap_item: bool = false
	var scaling_sources: Array = []
	var switch_sources: Array = []
	for it in sources:
		var item := it as ItemData
		if item == null:
			continue
		if item.caps_max_hp:
			has_cap_item = true
		if not item.scaling.is_empty():
			scaling_sources.append(item)
		if not (item.stat_mirror.is_empty() and item.stat_floor.is_empty()
				and item.stat_multipliers.is_empty()):
			switch_sources.append(item)
		var eff: Dictionary = item.stat_bonuses
		if eff.is_empty():
			continue
		if item.upgrade_level != 0:
			eff = item.effective_stat_bonuses()
		for stat in eff:
			var v: int = int(eff[stat])
			if v == 0:
				continue
			if stat == "max_hp":
				max_hp_total += v
			elif stat == "max_energy":
				max_energy_total += v
			else:
				totals[stat] = int(totals.get(stat, 0) + v)

	# Handcuffs: (re)establish the max_hp ceiling. Snapshotting here (rather
	# than only on acquisition) means a fresh pickup locks in the value it
	# owned at the moment it's added, AND a save load — which restores
	# inventory before this runs — locks in the restored base value the same
	# way. Clearing the moment no capping item remains lets max_hp grow again.
	if has_cap_item:
		if max_hp_cap < 0:
			max_hp_cap = max_hp
	else:
		max_hp_cap = -1

	# Vitals are applied as direct deltas (NOT through set_max_hp) so we
	# don't trigger Constitution auto-gain on every inventory mutation
	# or save load. Auto-gain stays reserved for level-up-style events.
	_applied_item_max_hp = _apply_capped_max_hp_delta(max_hp_total, _applied_item_max_hp)

	var en_delta: int = max_energy_total - _applied_item_max_energy
	if en_delta != 0:
		max_energy = maxi(0, max_energy + en_delta)
		_applied_item_max_energy = max_energy_total

	# The flat pass is kept, with the relics that scale, for _rescale_item_bonuses:
	# a move of Gold changes the scaling alone, not what is owned.
	_flat_item_totals = totals.duplicate()
	_scaling_sources = scaling_sources
	_apply_item_scaling(totals)
	# Paper Bag, Rock Bottom, Cricket's Head: what owned relics turn on. Picked
	# out in the walk above, so a pack of 5,000 relics that turn nothing on is not
	# walked a second time for them (it was half of every recompute).
	_note_item_switches(switch_sources)
	emit_signal("stats_changed")

# THE SCALING PASS AGAIN, AND NOTHING ELSE (the test bot, 10 Dec 2026). Gold moved
# and a relic scales off it (Padding: +1 Max Health per 10 Gold); what is owned did
# not move, so the flat pass the last full recompute kept still stands. set_gold
# used to re-add the whole pack's bonuses, and an Old Coin taken with 511 Ultra
# Duplicators held is 512 pickups of +6 Gold each: 512 passes over 2,000 relics,
# a 20 s freeze on the test bot's session AS (Batsaac, seed 541006). The answer is
# the one the full pass gives, since everything it would redo is what was kept.
# Says stats_changed only when the scaling moved something.
func _rescale_item_bonuses() -> void:
	var before: Array = [item_stat_bonus.duplicate(), _applied_scaling_max_hp,
		_applied_item_verbs.duplicate()]
	_apply_item_scaling(_flat_item_totals.duplicate())
	if before != [item_stat_bonus, _applied_scaling_max_hp, _applied_item_verbs]:
		emit_signal("stats_changed")

# The flat pass as the last full recompute left it (stat -> total, vitals apart),
# and the owned relics that scale. Set only by _recompute_item_bonuses.
var _flat_item_totals: Dictionary = {}
var _scaling_sources: Array = []

# Second pass: SCALING items, on top of `totals` (the flat pass), then the result
# is the run's item_stat_bonus and the verbs it carries are folded in.
func _apply_item_scaling(totals: Dictionary) -> void:
	# Second pass: SCALING items. Resolved against the post-vitals state so
	# a Beefy Ring + Alien Baby combo sees the bumped max_hp. Non-vital output
	# goes into item_stat_bonus alongside flat bonuses; reads through Stats see
	# both transparently. max_hp output (Jelly) is tracked separately below,
	# through the same capped-delta path as the flat pass above.
	var scaling_max_hp_total: int = 0
	for it in _scaling_sources:
		if not (it is ItemData) or it.scaling.is_empty():
			continue
		for rule in it.scaling:
			var out_stat: String = String(rule.get("stat", ""))
			var per: int = int(rule.get("per", 0))
			var per_val: int = int(rule.get("value", 0))
			var src_stat: String = String(rule.get("of", ""))
			if out_stat == "" or per <= 0 or per_val == 0 or src_stat == "":
				continue
			if out_stat == "max_energy":
				push_warning("ItemData.scaling: '%s' cannot output max_energy" % it.id)
				continue
			var contribution: int = scaling_contribution(rule)
			if contribution == 0:
				continue
			if out_stat == "max_hp":
				scaling_max_hp_total += contribution
			else:
				totals[out_stat] = int(totals.get(out_stat, 0)) + contribution
	_applied_scaling_max_hp = _apply_capped_max_hp_delta(scaling_max_hp_total, _applied_scaling_max_hp)

	item_stat_bonus = totals
	# Passive board-verb bonuses (a passive +1 Bash): fold the delta into the plain
	# GameState verb field and drop the key from item_stat_bonus so it never also
	# double-counts through Stats.get_value.
	for verb in _ITEM_VERB_STATS:
		var desired: int = int(item_stat_bonus.get(verb, 0))
		var applied: int = int(_applied_item_verbs.get(verb, 0))
		if desired != applied:
			var field: String = _LEVEL_UP_ABILITY_FIELDS.get(verb, verb)
			set(field, maxi(0, int(get(field)) + (desired - applied)))
			_applied_item_verbs[verb] = desired
		item_stat_bonus.erase(verb)

func _note_item_switches(sources: Array) -> void:
	# Cache whether any owned item mirrors a stat onto a pool (Paper Bag), so
	# Stats.get_value can skip the per-read inventory scan in the common case.
	stat_mirror_active = false
	# Rock Bottom: rebuild the union of floored stats so Stats.get_value can
	# gate its high-water clamp on a single bool + dict lookup. high-water
	# marks are NOT cleared here — they persist for the run even if the item
	# is briefly removed and re-added.
	stat_floor_active = false
	stat_floor_stats = {}
	# Cricket's Head: rebuild the product of stat multipliers across owned items
	# (copies stack multiplicatively). Stats.get_value applies these last.
	stat_multiplier_active = false
	stat_multiplier = {}
	# One walk for all three (the test bot, 10 Dec 2026): this runs on every relic
	# taken, and three walks of a pack of 900 were a third of the recompute. It is
	# handed only the relics that carry one of the three, in pack order.
	for it in sources:
		if not (it is ItemData):
			continue
		if not it.stat_mirror.is_empty():
			stat_mirror_active = true
		if not it.stat_floor.is_empty():
			stat_floor_active = true
			for s in it.stat_floor:
				stat_floor_stats[String(s)] = true
		if not it.stat_multipliers.is_empty():
			stat_multiplier_active = true
			for s in it.stat_multipliers.keys():
				var m: float = float(it.stat_multipliers[s])
				stat_multiplier[String(s)] = float(stat_multiplier.get(String(s), 1.0)) * m

# ---------------------------------------------------------------------------
# Loot (scrolls / pills / keys)
# ---------------------------------------------------------------------------

# THE PACK HOLDS NINE (docs/games-first-redesign.md §4.3). Beating a game pays a
# piece of loot and one relic pays four at once, so without a ceiling the window
# that draws them is a list of unbounded height and the drop stops being a
# decision. Nine is a 3x3 grid, which is the shape the window is.
#
# IT IS THE BASE, NOT THE ANSWER (docs/potions-design.md §8.1). Three alphabets now
# share those nine slots and the squeeze is the point — a third kind is what makes
# "leave it" a harder answer — but a relic that hands the run a bigger bag would
# otherwise have to unpick every surface that reads a const. Ask `loot_capacity()`.
const LOOT_CAPACITY := 9

# How much the pack holds RIGHT NOW: the fixed 3x3 plus every cell of every bag
# attached to it (docs/loot-passives.md §6). This is the seam the twelve call
# sites were moved onto before anything could add to it, and bags are the thing
# that finally does — so none of them had to change.
#
# The loot window is fitted to a 720p canvas, and a pack that has grown past the
# 3x3 would not fit it at full size: LootGrid shrinks its cells to fit rather than
# the page making room (LootGrid.fit_scale).
func loot_capacity() -> int:
	return pack_cells().size()

func loot_is_full() -> bool:
	return loot_space() <= 0

# How many more CELLS are free. The drop modal asks with this rather than
# refusing after the fact — "you can't carry this" is an answer the player should
# get before they take it, not a grant that silently evaporates. Counted in cells
# rather than pieces since a piece can cover more than one (docs/loot-passives.md
# §10): with only 1x1 pieces the two are the same number. Whether a BIG piece fits
# is a question about shape, not count — ask `loot_fits`.
func loot_space() -> int:
	return loot_layout().count(-1)

func add_loot(kind: String, amount: int = 1) -> void:
	if amount == 0:
		return
	match kind:
		"scroll", "pill", "potion", "card", "wand", "trinket", "weapon":
			# Each unit becomes a concrete entry. Four of the five are gained
			# UNIDENTIFIED and the owning system resolves identity on use; a card is
			# never unidentified at all (docs/cards-design.md §2), so for that arm
			# the entry is simply what it is.
			if amount > 0:
				for _i in range(amount):
					if loot_is_full():
						break
					match kind:
						"scroll":
							_add_random_scroll_loot()
						"pill":
							_add_random_pill_loot()
						"card":
							_add_random_card_loot()
						"wand":
							_add_random_wand_loot()
						"trinket":
							_add_random_trinket_loot()
						"weapon":
							_add_random_weapon_loot()
						_:
							_add_random_potion_loot()
			else:
				_drop_loot_of_type(kind, -amount)
		"bag":
			# A bag takes no slot — it IS slots — so the cap does not stop one. What
			# stops one is somewhere to put it: a grant with no UI to drag it on is
			# attached wherever it fits best (`auto_place_bag`).
			for _i in range(maxi(0, amount)):
				var bag: Dictionary = roll_bag_entry()
				if bag.is_empty() or not auto_place_bag(bag):
					break
		"loot":
			# The KIND-BLIND grant: beating a game pays "1 loot", and which kind it
			# is comes off `roll_loot_kind()`. Rolled per unit, so +2 loot is two
			# coins rather than two of one thing.
			if amount > 0:
				for _i in range(amount):
					var kind_rolled: String = roll_loot_kind()
					if loot_is_full() and kind_rolled != "bag":
						break
					add_loot(kind_rolled, 1)
				return
			_drop_loot_of_type("scroll", -amount)
		_:
			if not loot.has(kind):
				push_warning("GameState.add_loot: unknown kind '%s'" % kind)
				return
			loot[kind] = maxi(0, int(loot[kind]) + amount)
	emit_signal("inventory_changed")

func get_loot_count(kind: String) -> int:
	match kind:
		"bag":
			return pack_bags.size()
		"scroll", "pill", "potion", "card", "trinket", "weapon":
			var n: int = 0
			for l in loot_items:
				if l is Dictionary and String(l.get("type", "")) == kind:
					n += 1
			return n
		"loot":
			return loot_items.size()
		_:
			return int(loot.get(kind, 0))

# Concrete scroll loot entries the player is carrying, in pickup order.
func loot_scrolls() -> Array:
	return loot_items.filter(func(l): return l is Dictionary and String(l.get("type", "")) == "scroll")

# The same for pills. Each entry carries its own `horse` flag: the 5% roll happens
# at DROP time and belongs to the piece of loot, not to the pill type, so one
# colour can be held both ways at once (§4.3).
func loot_pills() -> Array:
	return loot_items.filter(func(l): return l is Dictionary and String(l.get("type", "")) == "pill")

# And for potions. No per-entry roll of any kind: a potion's rarity is authored
# and its colour belongs to the run, so the entry carries only what it is.
func loot_potions() -> Array:
	return loot_items.filter(func(l): return l is Dictionary and String(l.get("type", "")) == "potion")

# And for cards. Nothing rides on the entry beyond what it is: a card has no dose,
# no colour and no identity to withhold once it is in the pack.
func loot_cards() -> Array:
	return loot_items.filter(func(l): return l is Dictionary and String(l.get("type", "")) == "card")

# A PIECE OF LOOT JUST ENTERED THE PACK — the one place that says so.
#
# Every take funnels through here (the kind-blind grant, the drop modal's drag,
# the trade off the battlefield floor, a named grant), and only a take: a save
# load rebuilds `loot_items` directly and must not re-pay a run's pickups. Cards
# are the only kind with a hook on them today (Lucky Fysh, §8.1); the rest pass
# through so the next one is a line rather than a new choke point.
func _note_loot_gained(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	if String(entry.get("type", "")) == "card":
		TriggerBus.card_obtained.emit({"card": entry.get("id", &"")})

func _add_random_scroll_loot() -> void:
	loot_items.append(roll_loot_entry("scroll"))

func _add_random_pill_loot() -> void:
	var entry: Dictionary = PillSystem.roll_pill_loot()
	if not entry.is_empty():
		loot_items.append(entry)

func _add_random_potion_loot() -> void:
	var entry: Dictionary = PotionSystem.roll_potion_loot()
	if not entry.is_empty():
		loot_items.append(entry)

func _add_random_card_loot() -> void:
	var entry: Dictionary = CardSystem.roll_card_loot()
	if not entry.is_empty():
		loot_items.append(entry)
		_note_loot_gained(entry)

func _add_random_wand_loot() -> void:
	var entry: Dictionary = WandSystem.roll_wand_loot()
	if not entry.is_empty():
		loot_items.append(entry)

func _add_random_trinket_loot() -> void:
	var entry: Dictionary = roll_trinket_entry()
	# A big trinket needs a SHAPE of free cells, not just a free cell: one that fits
	# nowhere is not paid, as a piece into a full pack is not.
	if not entry.is_empty() and loot_fits(entry):
		entry = _seated(entry)
		loot_items.append(entry)
		_note_loot_gained(entry)

func _add_random_weapon_loot() -> void:
	var entry: Dictionary = roll_weapon_entry()
	if not entry.is_empty() and loot_fits(entry):
		entry = _seated(entry)
		loot_items.append(entry)
		_note_loot_gained(entry)

# One weapon as a pack entry, rarity-weighted like every kind — EMPTY, since a
# weapon is charged by playing (docs/loot-passives.md §12).
func roll_weapon_entry() -> Dictionary:
	return WeaponSystem.new_entry(Data.roll_weapon())

# One trinket as a pack entry, rarity-weighted like every kind (Data.roll_trinket).
# Nothing rides on it at the drop: what a trinket carries it earns in the pack — a
# counter, a once-a-game claim (docs/loot-passives.md §4).
func roll_trinket_entry() -> Dictionary:
	var t: TrinketData = Data.roll_trinket()
	if t == null:
		return {}
	return {"type": "trinket", "id": t.id, "rarity": t.rarity}

# One bag as a loot entry, rarity-weighted like every kind (Data.roll_bag). It is
# an entry only until it is placed: then it becomes a row of `pack_bags`.
func roll_bag_entry() -> Dictionary:
	var b: BagData = Data.roll_bag()
	if b == null:
		return {}
	return {"type": "bag", "id": b.id, "rarity": b.rarity}

# WHICH KIND A KIND-BLIND PIECE OF LOOT TURNS OUT TO BE — a WEIGHTED draw
# (docs/loot-passives.md §6).
#
# ONE ROLL, IN ONE PLACE. Two callers ask this question — the grant above and
# `roll_loot_entry` below — and both used to spell `randi() % 2` out for
# themselves, which is two places for the odds to drift apart the day one of them
# is tuned. Every source that pays "a piece of loot" without naming the kind comes
# through here: a game's payout, a defeated body, a kind-blind grant.
#
# IT WAS AN EVEN SPLIT UNTIL BAGS, and the even split's argument still holds for
# the four kinds that keep the full weight: cards are the one kind you can read
# before you spend, and a smaller share would make the run's one legible piece of
# loot the one it rarely sees. Scrolls, pills, potions and cards are the
# CONSUMABLES — each one is gone when it is used — and they stay equals.
#
# THE KINDS THAT STAY GET TWO THIRDS OF THE WEIGHT. Trinkets and bags are never
# spent, and a wand lasts four or six uses: each of those is a piece the run keeps
# for a long time, and each one found changes the pack for the rest of the run
# rather than for one turn. So they are slightly rarer — 2 against 3, which makes
# each of them a ninth of the drop and each consumable a sixth (weights total 18).
#
# WEIGHTS RATHER THAN A LIST OF REPEATS, so a tuning pass changes a number rather
# than the shape of a const. `LOOT_KINDS` is still the list of kinds, in the order
# every other screen names them; the weights are keyed by it.
# WEAPONS ARE THE RAREST FIND (docs/loot-passives.md §12): each is a piece the run
# keeps AND builds toward — its goal, its evolution — so it gets half a trinket's
# weight, and a run sees one in about nineteen drops (weights total 19).
const LOOT_KINDS := ["scroll", "pill", "potion", "card", "wand", "trinket", "bag", "weapon"]
const LOOT_WEIGHTS := {
	"scroll": 3, "pill": 3, "potion": 3, "card": 3,
	"wand": 2, "trinket": 2, "bag": 2, "weapon": 1,
}

func roll_loot_kind() -> String:
	var total: int = 0
	for kind in LOOT_KINDS:
		total += loot_kind_weight(kind)
	var roll: int = randi() % maxi(1, total)
	for kind in LOOT_KINDS:
		roll -= loot_kind_weight(kind)
		if roll < 0:
			return String(kind)
	return String(LOOT_KINDS[0])

# A kind's weight in that roll as the run stands: LOOT_WEIGHTS, times every held
# relic's `loot_kind_weights` for it (Smelter doubles the trinkets found).
#
# KEPT IN THE PACK MEMO, all eight at once (the test bot, 10 Dec 2026). A roll asks
# for every kind twice, and each ask walked the whole pack: sixteen walks a drop. At
# 3,600 relics that was 28 ms a drop, and one Pain on that run lost 1 Health to 139
# Piggy Banks, 196 Fanny Packs and the loot they drop — 4.8 s of the 20 s the game
# froze for. The weights are content, fixed while the relics held stand still.
func loot_kind_weight(kind: String) -> int:
	return int(_loot_kind_weights().get(kind, 0))

func _loot_kind_weights() -> Dictionary:
	if _pack_memo_has("kind_weights"):
		return _pack_memo["kind_weights"]
	var out: Dictionary = {}
	for kind in LOOT_KINDS:
		out[kind] = int(LOOT_WEIGHTS.get(kind, 0))
	for it in inventory:
		if it is ItemData and not it.loot_kind_weights.is_empty():
			for kind in LOOT_KINDS:
				out[kind] *= maxi(1, int(it.loot_kind_weights.get(kind, 1)))
	_pack_memo_keep("kind_weights", out)
	return out

# IDENTIFY IS A FLAT TENTH OF EVERY DROP, and is not in the scroll pool at all.
#
# It used to be an ordinary Common with a `find_weight` of 1.25 (potions-design
# decision #20), which made it 1.25 draws to every other Common's 1 — and, once the
# kind split and the rarity ladder had both taken their cut, about one drop in
# forty. The scroll that exists to tell you what the other alphabets ARE cannot be
# the rarest thing in the pack: a run that never finds one plays the whole pill and
# potion layer blind, which is a worse game than a run that finds two.
#
# CARDS DID NOT CHANGE THIS NUMBER, and could have argued for lowering it: a
# quarter of every drop is now a kind Identify has nothing to say about, so the
# scroll is worth marginally less than it was. It is worth the same to the run that
# needs it, which is the run holding four unknown capsules — and that run's odds of
# finding one should not depend on how many CARDS it happened to draw.
#
# So the odds are stated where a player can feel them — one drop in ten, before
# anything else is rolled — rather than buried three multiplications deep. Identify
# authors a find_weight of 0 so the ordinary scroll roll can never ALSO produce it,
# which is what keeps the tenth an actual tenth.
const IDENTIFY_SCROLL := &"scroll_of_identify"
const IDENTIFY_DROP_CHANCE := 0.10

# Whether this drop is the Identify. False when the catalog has no such scroll —
# a checkout whose generator has not been run gets the ordinary roll rather than
# an entry naming a scroll nothing can look up.
func _rolls_identify() -> bool:
	return Data.get_scroll(IDENTIFY_SCROLL) != null and randf() < IDENTIFY_DROP_CHANCE

# Roll one piece of loot WITHOUT granting it. The per-game drop (§4.3) asks before
# it hands anything over — the pack holds nine and the answer is sometimes no — so
# the roll and the taking are two steps rather than one.
#   kind: "scroll" | "pill" | "potion" | "card" | "wand" | "loot" (the kind-blind fifths)
#
# The Identify tenth is taken off the top of both the kind-blind drop and an
# explicit scroll one, and off none of the explicit pill/potion/card ones: "10% of
# drops" is a statement about what the run FINDS, and an item that promises four
# pills has to pay four pills — or, for Ancient Recall, three cards.
func roll_loot_entry(kind: String = "loot") -> Dictionary:
	var want: String = kind
	if (want == "loot" or want == "scroll") and _rolls_identify():
		return {"type": "scroll", "id": IDENTIFY_SCROLL,
			"rarity": Data.get_scroll(IDENTIFY_SCROLL).rarity}
	if want == "loot":
		want = roll_loot_kind()
	if want == "pill":

		return PillSystem.roll_pill_loot()
	if want == "potion":
		return PotionSystem.roll_potion_loot()
	if want == "card":
		return CardSystem.roll_card_loot()
	if want == "wand":
		return WandSystem.roll_wand_loot()
	if want == "trinket":
		return roll_trinket_entry()
	if want == "bag":
		return roll_bag_entry()
	if want == "weapon":
		return roll_weapon_entry()
	var s: ScrollData = Data.roll_scroll()
	if s == null:
		# No scrolls loaded — keep the old inert stub so counts/UI don't break.
		return {"type": "scroll", "rarity": "Common"}
	return {"type": "scroll", "id": s.id, "rarity": s.rarity}

# Put a rolled entry in the pack. Refuses once the pack is full rather than
# silently dropping it, so the caller can say so.
func take_loot_entry(entry: Dictionary) -> bool:
	if is_bag_entry(entry):
		return auto_place_bag(entry)
	if entry.is_empty() or not loot_fits(entry):
		return false
	loot_items.append(_seated(entry))
	emit_signal("inventory_changed")
	_note_loot_gained(entry)
	return true

# OFFER `n` pieces of loot rather than granting them (§4.3).
#
# The difference matters because of the cap. `add_loot` pushes pieces in until the
# pack is full and then silently drops the rest, which is fine for a payout of one
# into an empty pack and wrong for everything else: Mom's Coin Purse pays four
# pills at once, Sacred Bark doubles a grant, and a run carrying seven pieces would
# have the surplus vanish without ever being told. The cap is the whole reason
# taking loot is a decision, so a grant that runs into it has to ask.
#
# The pieces are rolled HERE, so what the screen offers is what the run actually
# rolled, and handed over on `loot_offered`. When nothing is listening — a headless
# run, PlaySession2, the tests — it falls back to the direct grant, which keeps
# this a pure state change everywhere there is no UI to ask on.
signal loot_offered(entries: Array)

# The same, for RELICS: a payout that hands over a named item (the Blood Donation
# Machine's Blood Bag or IV Bag) is OFFERED on the page's item modal rather than
# slipped into the inventory while the machine that paid it vanishes — the owner,
# 5 Nov 2026: "have it give a popup where the player can get the blood bag
# instead of immediately exiting". No listener (headless, tests) grants it outright.
signal items_offered(items: Array)

func offer_items(items: Array) -> void:
	if items.is_empty():
		return
	if has_connections("items_offered"):
		items_offered.emit(items)
		return
	for it in items:
		if it is ItemData:
			add_item(it)

func offer_loot(kind: String, n: int) -> void:
	if n <= 0:
		return
	if not has_connections("loot_offered"):
		add_loot(kind, n)
		return
	var entries: Array = []
	for _i in range(n):
		var entry: Dictionary = roll_loot_entry(kind)
		if not entry.is_empty():
			entries.append(entry)
	if entries.is_empty():
		return
	if _holding_offers:
		_offers_held.append_array(entries)
		return
	loot_offered.emit(entries)

# Take a rolled entry INTO A CHOSEN SLOT of the 3x3 — the drop modal's drag (§4.3).
# The same refusal as `take_loot_entry` when the pack is full, and the piece lands
# in the slot it was dropped on rather than at the end of the array: `slot` is
# WHERE IT GOES, which is the whole point of dragging it somewhere. A slot that is
# taken (or out of range) falls back to the first free one, so a stale payload puts
# the piece in the pack rather than dropping it on the floor.
func take_loot_entry_at(entry: Dictionary, slot: int) -> bool:
	# A bag has no slot to land in; a caller that only knows slots gets it attached
	# wherever it fits. The grid's own drag places one where it was dropped.
	if is_bag_entry(entry):
		return auto_place_bag(entry)
	if entry.is_empty() or loot_is_full():
		return false
	var layout: Array = loot_layout()
	var rot: int = int(entry.get("rot", 0))
	var cells: Array = piece_slots_from(entry, slot, rot)
	if not _all_free(layout, cells):
		var spot: Dictionary = find_piece_spot(entry, layout)
		if spot.is_empty():
			return false
		cells = spot["cells"]
		rot = int(spot["rot"])
	_freeze_loot_layout(layout)
	var taken: Dictionary = entry.duplicate(true)
	_seat(taken, cells)
	_set_rot(taken, rot)
	loot_items.append(taken)
	emit_signal("inventory_changed")
	_note_loot_gained(taken)
	return true

# TRADE a piece into an OCCUPIED slot, handing back the one it evicts (§8.2).
#
# The one take that can land on a full pack, and the reason it is allowed to is
# that its caller has somewhere to put the loser: a piece dragged in off the
# battlefield floor comes from a square, and the piece it displaces goes back onto
# that square (Overworld2.take_floor_loot). Nothing is destroyed and nothing is
# conjured — the pack's count does not move, which is what makes this a trade
# rather than a hole in the cap.
#
# Replaced IN PLACE rather than removed and appended, so every other piece keeps
# its index (`use_loot` is addressed by them) and its slot.
#
# Returns the evicted piece, or {} when the slot was empty or out of range — an
# empty slot is `take_loot_entry_at`'s job, and the caller falls through to it.
func swap_loot_entry_at(entry: Dictionary, slot: int) -> Dictionary:
	if entry.is_empty() or is_bag_entry(entry) or slot < 0 or slot >= loot_capacity():
		return {}
	var layout: Array = loot_layout()
	# A BIG PIECE TRADES FOR THE ONE PIECE ITS FOOTPRINT LANDS ON (§10 of the doc):
	# every cell it would cover is either free or that piece's. Two pieces under it
	# is no trade — there is one square on the board to put the loser back on.
	var cells: Array = piece_slots_from(entry, slot, int(entry.get("rot", 0)))
	var under: Array = _occupants(layout, cells, -1)
	if cells.is_empty() or under.size() != 1:
		return {}
	var index: int = int(under[0])
	# The piece traded out lands on the board, which a curse never does.
	if not can_leave_pack(loot_items[index]):
		return {}
	_freeze_loot_layout(layout)
	var out: Dictionary = (loot_items[index] as Dictionary).duplicate(true)
	# The slot belongs to the pack, not to the piece leaving it: a traded-out piece
	# lying on the board must not remember a cell of a grid it is no longer in.
	out.erase("pack_slot")
	out.erase("pack_cells")
	var taken: Dictionary = entry.duplicate(true)
	_seat(taken, cells)
	loot_items[index] = taken
	emit_signal("inventory_changed")
	_note_loot_gained(taken)
	return out

# Grant a SPECIFIC scroll id as loot (DevTools grant). Emits so loot UI refreshes.
func add_scroll_loot(id: StringName) -> void:
	var s: ScrollData = Data.get_scroll(id)
	if s == null:
		return
	loot_items.append({"type": "scroll", "id": s.id, "rarity": s.rarity})
	emit_signal("inventory_changed")

# Grant a SPECIFIC pill id as loot, at whichever dose is asked for (DevTools
# grant). Deliberately NOT capped: a debug grant that silently did nothing when
# the pack was full would read as a broken command.
func add_pill_loot(id: StringName, horse: bool = false) -> void:
	var p: PillData = Data.get_pill(id)
	if p == null:
		return
	loot_items.append({"type": "pill", "id": p.id, "horse": horse})
	emit_signal("inventory_changed")

# And a SPECIFIC potion id, uncapped for the same reason. `ensure_colors` first,
# so a granted bottle has a vial to wear even in a run that has never seen one.
func add_potion_loot(id: StringName) -> void:
	var p: PotionData = Data.get_potion(id)
	if p == null:
		return
	PotionSystem.ensure_colors()
	loot_items.append({"type": "potion", "id": p.id, "rarity": p.rarity})
	emit_signal("inventory_changed")

# The same for a named CARD. No `ensure_*` step, because there is no alphabet to
# deal: a card is itself from the moment it exists (docs/cards-design.md §2).
func add_card_loot(id: StringName) -> void:
	var c: CardData = Data.get_card(id)
	if c == null:
		return
	loot_items.append(WeaponSystem.roll_new({"type": "card", "id": c.id, "rarity": c.rarity}))
	emit_signal("inventory_changed")
	_note_loot_gained(loot_items[-1])

# And a SPECIFIC wand, FULL. `ensure_materials` first, so a granted stick has a
# material to wear even in a run that has never seen one — and the charge count
# rides on the entry rather than the resource, which is the whole reason a wand
# grant looks different from every other one here.
func add_wand_loot(id: StringName) -> void:
	var w: WandData = Data.get_wand(id)
	if w == null:
		return
	WandSystem.ensure_materials()
	loot_items.append({"type": "wand", "id": w.id, "rarity": w.rarity,
		"charges": w.starting_charges()})
	emit_signal("inventory_changed")

# And a SPECIFIC trinket (DevTools grant, tests). Uncapped, like the rest here.
func add_trinket_loot(id: StringName) -> void:
	var t: TrinketData = Data.get_trinket(id)
	if t == null:
		return
	loot_items.append(_seated({"type": "trinket", "id": t.id, "rarity": t.rarity}))
	emit_signal("inventory_changed")
	_note_loot_gained(loot_items[-1])

# And a SPECIFIC weapon (DevTools grant, tests), with `charges` in it (0 — empty —
# unless a test wants one ready). Uncapped, like the rest here.
func add_weapon_loot(id: StringName, charges: int = 0) -> Dictionary:
	var entry: Dictionary = WeaponSystem.new_entry(Data.get_weapon(id))
	if entry.is_empty():
		return {}
	entry["charges"] = charges
	entry["charges"] = WeaponSystem.charges_of(entry)
	loot_items.append(_seated(entry))
	emit_signal("inventory_changed")
	_note_loot_gained(loot_items[-1])
	return loot_items[-1]

# And a SPECIFIC bag (DevTools grant, tests), attached wherever it fits best.
# Returns whether it found room — the one grant here that can fail, because a bag
# is a shape and not a count.
func add_bag_loot(id: StringName) -> bool:
	var b: BagData = Data.get_bag(id)
	if b == null:
		return false
	return auto_place_bag({"type": "bag", "id": b.id, "rarity": b.rarity})

# ---------------------------------------------------------------------------
# The 3x3 the loot window draws (§4.3)
# ---------------------------------------------------------------------------
#
# WHERE A PIECE SITS AND WHERE IT IS IN THE ARRAY ARE TWO DIFFERENT FACTS. Indices
# into `loot_items` are what `use_loot` and `remove_loot_at` are addressed by and
# they have to stay dense; slots are what the player arranges and they are allowed
# to have holes in them — an arrangement with a gap in the middle is the arrangement
# somebody wanted, and a pack that quietly closed it up was refusing to be tidied.
#
# So the slot rides on the entry as `pack_slot`, and this is the one place the two
# are put back together: slot -> index into `loot_items`, or -1 for a free slot.
#
# A piece with NO slot of its own — anything `add_loot` or a save from before this
# existed put in the pack — takes the lowest free one, in pickup order. That is
# exactly what the dense array used to do, so a run that never drags anything sees
# the pack it always saw.
#
# A PIECE CAN COVER MORE THAN ONE CELL (docs/loot-passives.md §10). Every cell it
# covers maps to its index here, so "is this slot free" is still `layout[slot] ==
# -1` wherever it is asked; its `pack_slot` is the lowest of them, its ANCHOR.
#
# KEPT UNTIL THE PACK CHANGES (the test bot, 9 Dec 2026). Laying the pack out
# walks every piece's footprint through its bag's frame, 6.5 ms for 103 pieces in
# 32 bags. And it is asked from INSIDE the questions a screen asks once per piece
# (a hover card finds its own slot three times, `loot_space` counts the free cells
# for every empty one), so a haul screen drawing that pack took 8 s and every
# piece of loot used froze the run. The layout is a function of the pieces' contents
# and the bags alone: indices, not references. So it is kept against the hash of
# both (a deep hash, ~0.1 ms here), and a piece moved, turned, taken, dropped or
# replaced changes the hash. Each caller gets its own copy, since some of them
# try a placement on the array they were handed.
var _layout_memo: Array = []
var _layout_memo_key: int = 0
var _layout_memo_n: int = -1

func loot_layout() -> Array:
	var key: int = [loot_items, pack_bags].hash()
	if key != _layout_memo_key or _layout_memo_n != loot_items.size():
		_layout_memo = _lay_out_loot()
		_layout_memo_key = key
		_layout_memo_n = loot_items.size()
	return _layout_memo.duplicate()

func _lay_out_loot() -> Array:
	var layout: Array = []
	layout.resize(loot_capacity())
	layout.fill(-1)
	var homeless: Array = []
	for i in range(loot_items.size()):
		var entry = loot_items[i]
		var slot: int = int(entry.get("pack_slot", -1)) if entry is Dictionary else -1
		var cells: Array = _cells_of(entry, slot) if entry is Dictionary else []
		if _all_free(layout, cells):
			for c in cells:
				layout[c] = i
		else:
			homeless.append(i)
	for i in homeless:
		var entry = loot_items[i]
		var cells: Array = []
		if entry is Dictionary and is_big_piece(entry):
			cells = _first_fit(layout, entry, int(entry.get("rot", 0)))
		# Nowhere its shape fits (a save from before shapes, a debug grant into a
		# crowded pack): SQUEEZED into one free cell rather than not drawn at all, so
		# a piece the run carries is always a piece the player can see and move.
		if cells.is_empty():
			var free: int = layout.find(-1)
			if free < 0:
				break
			cells = [free]
		for c in cells:
			layout[c] = i
	return layout

# Which piece is in a slot (index into `loot_items`), or -1 if it is empty.
func loot_index_at_slot(slot: int) -> int:
	if slot < 0 or slot >= loot_capacity():
		return -1
	return int(loot_layout()[slot])

# Where the piece at `index` is drawn — its ANCHOR, the lowest slot it covers — or
# -1 if it isn't carried.
func loot_slot_of(index: int) -> int:
	return int(loot_layout().find(index))

# Every slot the piece at `index` covers, lowest first.
func loot_slots_of(index: int) -> Array:
	var out: Array = []
	var layout: Array = loot_layout()
	for slot in range(layout.size()):
		if int(layout[slot]) == index:
			out.append(slot)
	return out

# Write the arrangement the grid is currently DRAWING onto the entries themselves.
# Called before any rearrangement, because a piece that was only implicitly in slot
# 2 (by being third in the array) would otherwise slide the moment something else
# claimed a slot ahead of it — the player would drag one piece and watch two move.
# A piece is written ONCE, at the first (lowest) slot it covers: its anchor.
func _freeze_loot_layout(layout: Array) -> void:
	var cells_of: Dictionary = {}
	for slot in range(layout.size()):
		var index: int = int(layout[slot])
		if index >= 0 and index < loot_items.size() and loot_items[index] is Dictionary:
			if not cells_of.has(index):
				cells_of[index] = []
			(cells_of[index] as Array).append(slot)
	for index in cells_of:
		_seat(loot_items[index], cells_of[index])

# ---------------------------------------------------------------------------
# Pieces bigger than one cell (docs/loot-passives.md §10)
# ---------------------------------------------------------------------------
#
# A TRINKET CAN BE 2x1 OR 1x2 (the food from Backpack Battles), and every rule the
# pack had was written for one cell. Four facts make it fit without anything else
# about slots changing:
#
#   * A BIG PIECE CAN SIT ACROSS OWNERS (23 Oct) — the 3x3 and a bag, or two bags —
#     and is then IN each of them: every bag under it gives it that bag's effect,
#     once per bag. Slots are numbered by who owns the cell, so such a piece keeps
#     the slots it covers as a list (`pack_cells`, written by `_seat`), and a bag
#     under it cannot move or turn (`move_bag`), which would tear it in two.
#   * INSIDE ONE OWNER ITS FOOTPRINT IS KEPT IN THE OWNER'S OWN FRAME: its anchor is the top-left of
#     the rectangle in the bag's unturned reading order, and it covers `size`
#     turned by (its turn minus its bag's). So when a bag moves or turns, what is
#     in it comes along whole, exactly as a 1x1 piece always has.
#   * TURNING A BAG TURNS WHAT IS IN IT (`move_bag`), so a piece's `rot` is always
#     the way it faces on screen.
#   * A PLACEMENT FROM THE SCREEN is asked by the CELL a piece's top-left is dropped
#     on (`piece_slots_from`) — what the player sees — and stored by anchor.

# How many cells a piece covers, unturned (columns x rows). Every kind but a
# trinket is one cell; a trinket says so on its sheet row.
func piece_size(entry) -> Vector2i:
	if entry is Dictionary and String(entry.get("type", "")) == "trinket":
		var t: TrinketData = Data.get_trinket(StringName(entry.get("id", "")))
		if t != null:
			return Vector2i(maxi(1, t.size.x), maxi(1, t.size.y))
	# A weapon has a footprint too (docs/loot-passives.md §12): Hero Longsword is 3 tall.
	if WeaponSystem.is_weapon(entry):
		var w: WeaponData = WeaponSystem.def(entry)
		if w != null:
			return Vector2i(maxi(1, w.size.x), maxi(1, w.size.y))
	return Vector2i.ONE

func is_big_piece(entry) -> bool:
	return piece_size(entry) != Vector2i.ONE

# The slots a piece covers with its anchor on `anchor`: its own list when it sits
# across owners (`pack_cells`), else the rectangle in its owner's frame. A list
# that no longer matches the piece's size (a save from another shape) is ignored.
func _cells_of(entry: Dictionary, anchor: int) -> Array:
	var kept = entry.get("pack_cells", null)
	if kept is Array and not (kept as Array).is_empty():
		var size: Vector2i = piece_size(entry)
		if (kept as Array).size() == size.x * size.y:
			var out: Array = []
			for s in kept:
				out.append(int(s))
			out.sort()
			return out
	return piece_slots(entry, anchor, int(entry.get("rot", 0)))

# SEAT a piece on `cells` (lowest first): the anchor always, and the whole list
# only when the cells belong to more than one owner — inside one owner the anchor
# and the turn already say where it is, and moving its bag carries it whole.
func _seat(entry: Dictionary, cells: Array) -> void:
	if cells.is_empty():
		return
	var sorted: Array = cells.duplicate()
	sorted.sort()
	entry["pack_slot"] = int(sorted[0])
	if _owners_of(sorted).size() > 1:
		entry["pack_cells"] = sorted
	else:
		entry.erase("pack_cells")

# The owners under `cells`, each once: -1 for the 3x3, else a bag's index.
func _owners_of(cells: Array) -> Array:
	var out: Array = []
	for s in cells:
		var o: int = bag_at_slot(int(s))
		if not out.has(o):
			out.append(o)
	return out

# EVERY BAG a carried piece is in, each once — one for a piece inside a bag, two
# or more for a big piece across bags, none for the 3x3. Asked by slot (any of
# the piece's cells; a slot with no piece on it answers for its own bag), which is
# what the hooks carry. What a bag does to what is in it (Fanny Pack's extra
# charge, Potion Belt's gate) asks this, so a piece across two bags gets both.
func bags_of_slot(slot: int) -> Array:
	var index: int = loot_index_at_slot(slot)
	var cells: Array = loot_slots_of(index) if index >= 0 else [slot]
	var out: Array = []
	for o in _owners_of(cells):
		if int(o) >= 0:
			out.append(int(o))
	return out

# The frame the slot's owner numbers its cells in: {start, w, h, rot}.
func _slot_frame(slot: int) -> Dictionary:
	if slot < 0 or slot >= loot_capacity():
		return {}
	if slot < LOOT_CAPACITY:
		return {"start": 0, "w": PACK_BASE.x, "h": PACK_BASE.y, "rot": 0}
	var i: int = bag_at_slot(slot)
	var sz: Vector2i = bag_size(pack_bags[i])
	return {"start": bag_slot_start(i), "w": sz.x, "h": sz.y,
		"rot": int(pack_bags[i].get("rot", 0))}

# THE SLOTS A PIECE COVERS with its anchor on `anchor`, turned `rot` — [] when the
# rectangle runs off its owner. Lowest first, so [0] is the anchor again.
#
# A ONE-CELL PIECE IS ITS ANCHOR, asked before the frame (the test bot, 10 Dec 2026):
# the frame finds the anchor's bag with a walk over the bags, and laying out a
# pack of 167 pieces in 45 bags did that walk for every piece — 8.7 ms, on every
# change to the pack. Every slot below the capacity has a frame (the 3x3 or a
# bag), so the answer is the one the frame gave.
func piece_slots(entry, anchor: int, rot: int) -> Array:
	if anchor < 0 or anchor >= loot_capacity():
		return []
	var size: Vector2i = piece_size(entry)
	if size == Vector2i.ONE:
		return [anchor]
	var f: Dictionary = _slot_frame(anchor)
	if f.is_empty():
		return []
	var w: int = int(f["w"])
	var h: int = int(f["h"])
	var ext: Vector2i = bag_extent(size, rot - int(f["rot"]))
	var k: int = anchor - int(f["start"])
	@warning_ignore("integer_division")
	var l := Vector2i(k % w, k / w)
	if l.x + ext.x > w or l.y + ext.y > h:
		return []
	var out: Array = []
	for dy in range(ext.y):
		for dx in range(ext.x):
			out.append(int(f["start"]) + (l.y + dy) * w + l.x + dx)
	return out

# The slots a piece would cover dropped with its TOP-LEFT CELL, as drawn, on slot
# `at`, turned `rot` — [] when any of them is off the pack. They may belong to
# more than one owner (the 3x3 and a bag, two bags). Lowest first, so [0] is the
# anchor to store.
func piece_slots_from(entry, at: int, rot: int) -> Array:
	if at < 0 or at >= loot_capacity():
		return []
	var size: Vector2i = piece_size(entry)
	if size == Vector2i.ONE:
		return [at]
	var ext: Vector2i = bag_extent(size, rot)
	var c0: Vector2i = pack_cell_of(at)
	var out: Array = []
	for dy in range(ext.y):
		for dx in range(ext.x):
			var s: int = pack_slot_at(c0 + Vector2i(dx, dy))
			if s < 0:
				return []
			out.append(s)
	out.sort()
	return out

func _all_free(layout: Array, cells: Array) -> bool:
	if cells.is_empty():
		return false
	for c in cells:
		if int(c) < 0 or int(c) >= layout.size() or int(layout[c]) != -1:
			return false
	return true

# The pieces (indices) on `cells`, other than `except`, each once.
func _occupants(layout: Array, cells: Array, except: int) -> Array:
	var out: Array = []
	for c in cells:
		var i: int = int(layout[c])
		if i >= 0 and i != except and not out.has(i):
			out.append(i)
	return out

# The first anchor (lowest slot) where the piece fits turned `rot`, as its cells.
func _first_fit(layout: Array, entry, rot: int) -> Array:
	for slot in range(layout.size()):
		var cells: Array = piece_slots_from(entry, slot, rot)
		if _all_free(layout, cells):
			return cells
	return []

# WHERE A PIECE WOULD GO if it were put in the pack now: {cells, rot}, or {} when
# its shape fits nowhere. Its own turn first, then a quarter turn — a 2x1 into a
# pack with only a vertical gap goes in standing rather than not at all.
func find_piece_spot(entry, layout: Array = []) -> Dictionary:
	var lay: Array = layout if not layout.is_empty() else loot_layout()
	var rot: int = int(entry.get("rot", 0)) if entry is Dictionary else 0
	var turns: Array = [rot]
	var size: Vector2i = piece_size(entry)
	if size.x != size.y:
		turns.append(posmod(rot + 1, 4))
	for r in turns:
		var cells: Array = _first_fit(lay, entry, r)
		if not cells.is_empty():
			return {"cells": cells, "rot": r}
	return {}

# Would this piece fit in the pack right now? A bag always does (it is more pack),
# a 1x1 piece does while a cell is free, and a big one needs its shape free.
func loot_fits(entry) -> bool:
	if is_bag_entry(entry):
		return true
	if not is_big_piece(entry):
		return not loot_is_full()
	return not find_piece_spot(entry).is_empty()

# Could `entry` be put down with its top-left on slot `at`, turned `rot`, onto
# free cells?
func piece_fits_at(entry, at: int, rot: int) -> bool:
	return _all_free(loot_layout(), piece_slots_from(entry, at, rot))

# A copy of `entry` with a slot and turn chosen for it, when it is a big piece —
# so a piece with a shape never lands homeless and squeezed. A 1x1 piece is left
# slotless, as it always was, and takes the lowest free cell.
func _seated(entry: Dictionary) -> Dictionary:
	var out: Dictionary = entry.duplicate(true)
	if not is_big_piece(out):
		return out
	var layout: Array = loot_layout()
	var spot: Dictionary = find_piece_spot(out, layout)
	if spot.is_empty():
		return out
	_freeze_loot_layout(layout)
	_seat(out, spot["cells"])
	_set_rot(out, int(spot["rot"]))
	return out

static func _set_rot(entry: Dictionary, rot: int) -> void:
	var r: int = posmod(rot, 4)
	if r == 0:
		entry.erase("rot")
	else:
		entry["rot"] = r

# The slot a piece's TOP-LEFT CELL is drawn on, among the slots it covers.
func _drawn_top_left(cells: Array) -> int:
	var best: int = -1
	var at: Vector2i = Vector2i.ZERO
	for s in cells:
		var c: Vector2i = pack_cell_of(int(s))
		if best < 0 or c.y < at.y or (c.y == at.y and c.x < at.x):
			best = int(s)
			at = c
	return best

# Move the piece in slot `from` to slot `to` — the pack grid's drag (§4.3).
#
# ANY SLOT IS A PLACE A PIECE CAN GO. Dropping onto a piece SWAPS the two; dropping
# onto an EMPTY slot puts the piece there and leaves the slot it came from empty,
# wherever in the grid that is. Both arguments are slots in the pack, not indices
# into `loot_items` — see `loot_layout`.
#
# A BIG PIECE lands with its top-left on `to`, turned `rot` (-1 keeps its turn),
# and swaps with the ONE piece in the way, which goes where it came from if it
# fits there. Two pieces in the way, or a loser with nowhere to go, is refused.
#
# Returns whether anything actually moved, so a drag onto a piece's own slot is a
# no-op rather than a redraw.
func move_loot(from: int, to: int, rot: int = -1) -> bool:
	if from < 0 or from >= loot_capacity() or to < 0 or to >= loot_capacity():
		return false
	var layout: Array = loot_layout()
	var moving: int = int(layout[from])
	if moving < 0 or is_pinned(loot_items[moving]):
		return false
	var entry: Dictionary = loot_items[moving]
	var r: int = posmod(rot, 4) if rot >= 0 else int(entry.get("rot", 0))
	if from == to and r == int(entry.get("rot", 0)):
		return false
	var cells: Array = piece_slots_from(entry, to, r)
	if cells.is_empty():
		return false
	var under: Array = _occupants(layout, cells, moving)
	if under.size() > 1 or (under.size() == 1 and is_pinned(loot_items[int(under[0])])):
		return false
	# Where the displaced piece goes: its top-left on the slot the mover was dragged
	# from, into the cells the mover leaves (and nothing it now covers).
	var loser_cells: Array = []
	if under.size() == 1:
		var loser: Dictionary = loot_items[int(under[0])]
		var after: Array = layout.duplicate()
		for c in range(after.size()):
			if int(after[c]) == moving or int(after[c]) == int(under[0]):
				after[c] = -1
		for c in cells:
			after[c] = moving
		loser_cells = piece_slots_from(loser, from, int(loser.get("rot", 0)))
		if not _all_free(after, loser_cells):
			return false
	_freeze_loot_layout(layout)
	_seat(entry, cells)
	_set_rot(entry, r)
	if under.size() == 1:
		_seat(loot_items[int(under[0])], loser_cells)
	emit_signal("inventory_changed")
	return true

# Would `move_loot(from, to, rot)` do anything? The same checks, nothing written —
# what the grid asks while a piece is in the air over a slot.
func can_move_loot(from: int, to: int, rot: int = -1) -> bool:
	if from < 0 or from >= loot_capacity() or to < 0 or to >= loot_capacity():
		return false
	var layout: Array = loot_layout()
	var moving: int = int(layout[from])
	if moving < 0 or is_pinned(loot_items[moving]):
		return false
	var entry: Dictionary = loot_items[moving]
	var r: int = posmod(rot, 4) if rot >= 0 else int(entry.get("rot", 0))
	var cells: Array = piece_slots_from(entry, to, r)
	if cells.is_empty():
		return false
	var under: Array = _occupants(layout, cells, moving)
	if under.size() > 1:
		return false
	if under.is_empty():
		return true
	if is_pinned(loot_items[int(under[0])]):
		return false
	var loser: Dictionary = loot_items[int(under[0])]
	var after: Array = layout.duplicate()
	for c in range(after.size()):
		if int(after[c]) == moving or int(after[c]) == int(under[0]):
			after[c] = -1
	for c in cells:
		after[c] = moving
	return _all_free(after, piece_slots_from(loser, from, int(loser.get("rot", 0))))

# Could a piece off the FLOOR land with its top-left on `at`, turned `rot` — onto
# free cells, or trading for the ONE piece its footprint covers
# (`swap_loot_entry_at`)?
func can_trade_into(entry: Dictionary, at: int, rot: int) -> bool:
	var cells: Array = piece_slots_from(entry, at, rot)
	if cells.is_empty():
		return false
	return _occupants(loot_layout(), cells, -1).size() <= 1

# TURN the piece at `index` to `rot` quarter turns clockwise (docs/loot-passives.md
# §2). Saved on the entry; for a piece that reads a neighbour it changes which one,
# which is why it emits — the pack's passives are re-derived on the signal. A BIG
# piece turns about its top-left cell and only onto free cells: one with no room
# to turn where it stands stays as it was (returns false).
func turn_loot(index: int, rot: int) -> bool:
	if index < 0 or index >= loot_items.size() or not (loot_items[index] is Dictionary):
		return false
	if is_pinned(loot_items[index]):
		return false
	var entry: Dictionary = loot_items[index]
	var r: int = posmod(rot, 4)
	if int(entry.get("rot", 0)) == r:
		return false
	if is_big_piece(entry):
		var layout: Array = loot_layout()
		var mine: Array = loot_slots_of(index)
		var cells: Array = piece_slots_from(entry, _drawn_top_left(mine), r)
		if cells.is_empty() or not _occupants(layout, cells, index).is_empty():
			return false
		_freeze_loot_layout(layout)
		_seat(entry, cells)
	_set_rot(entry, r)
	emit_signal("inventory_changed")
	return true

# Where THIS piece sits in `loot_items` now, or -1 when it has left the pack. By
# IDENTITY (is_same), never by value: two Goat Hoofs picked up the same way are
# equal Dictionaries and still two pieces. An index is only good until the pack
# next changes — anything that holds on to a piece across a wait (an aimed throw,
# a screen left open) keeps the piece and asks this when it needs the slot.
func loot_index_of(entry) -> int:
	if not (entry is Dictionary):
		return -1
	for i in range(loot_items.size()):
		if is_same(loot_items[i], entry):
			return i
	return -1

# Removes the loot entry at `index` (called after a potion is drunk / thrown).
func remove_loot_at(index: int) -> void:
	if index >= 0 and index < loot_items.size():
		loot_items.remove_at(index)
		emit_signal("inventory_changed")

# ---------------------------------------------------------------------------
# Bags: the SHAPE of the pack (docs/loot-passives.md §6)
# ---------------------------------------------------------------------------
#
# THE PACK IS A SET OF CELLS, not a 3x3. The 3x3 is fixed in place at (0,0)-(2,2)
# and is always there; every bag the player has attached adds its own cells beside
# it, wherever it was dropped. Lifted from Backpack Battles, where the bags you own
# ARE your inventory, keeping that game's rules:
#
#   * A BAG ATTACHES EDGE TO EDGE. Every cell of the pack is reachable from the
#     3x3 through cells that share a side — so a new bag has to touch the 3x3 or a
#     bag that already does, and a move or a removal that would leave some other
#     bag hanging in the air is refused. There is no size limit.
#   * WHAT IS IN A BAG MOVES WITH IT, rotation included.
#   * A BAG IS BINNED ONLY EMPTY. Throwing one away with loot in it would be
#     throwing the loot away too, and the bin already asks before it destroys one
#     piece.
#
# SLOTS STAY THE CURRENCY, and that is what makes the second rule free. A slot is
# still an integer (`pack_slot` rides the entry, `loot_layout` maps slot -> piece),
# numbered by WHO OWNS THE CELL rather than where it is: slots 0-8 are the 3x3 in
# reading order, exactly as they always were, and each bag's cells follow in the
# order the bags were attached, each bag's in its own unrotated reading order. So
# moving or turning a bag changes where its cells are drawn and never which slot a
# piece is in — the contents ride along because nothing about them changed.
# Removing a bag is the one change that renumbers, and it renumbers the pieces in
# the bags after it (`remove_bag`).
#
# A row of `pack_bags` is {id, rarity, x, y, rot}: the definition, the cell its
# top-left sits on once turned, and how many quarter turns clockwise. Anything a
# bag's passive earns (a once-a-game claim, an every-N count) rides the same row,
# the way a trinket's rides its pack entry, and is saved with it.
const PACK_BASE := Vector2i(3, 3)

var pack_bags: Array = []

# slot -> cell and cell -> slot, rebuilt only when `pack_bags` changes (keyed by
# its hash, so a test or a load that writes the array directly is still seen).
var _pack_cells_key: int = 0
var _pack_cells_built: bool = false
var _pack_cells: Array = []
var _pack_cell_slots: Dictionary = {}

func is_bag_entry(entry) -> bool:
	return entry is Dictionary and String(entry.get("type", "")) == "bag"

func bag_def(bag) -> BagData:
	if not (bag is Dictionary):
		return null
	return Data.get_bag(StringName(bag.get("id", "")))

# The footprint a bag of `size` covers when turned `rot` quarter turns.
static func bag_extent(size: Vector2i, rot: int) -> Vector2i:
	return size if posmod(rot, 2) == 0 else Vector2i(size.y, size.x)

# Where the bag's own cell `l` (unrotated, from its top-left) lands once the bag is
# turned `rot` quarter turns CLOCKWISE, as an offset from the turned bag's top-left.
static func bag_rotate(l: Vector2i, size: Vector2i, rot: int) -> Vector2i:
	match posmod(rot, 4):
		1:
			return Vector2i(size.y - 1 - l.y, l.x)
		2:
			return Vector2i(size.x - 1 - l.x, size.y - 1 - l.y)
		3:
			return Vector2i(l.y, size.x - 1 - l.x)
	return l

# The cells a bag covers, IN ITS OWN SLOT ORDER: the k-th cell returned is the
# bag's k-th slot, however the bag is turned.
static func bag_cells_at(size: Vector2i, origin: Vector2i, rot: int) -> Array:
	var out: Array = []
	for ly in range(size.y):
		for lx in range(size.x):
			out.append(origin + bag_rotate(Vector2i(lx, ly), size, rot))
	return out

func bag_size(bag) -> Vector2i:
	var def: BagData = bag_def(bag)
	return def.size if def != null else Vector2i.ONE

func bag_origin(bag: Dictionary) -> Vector2i:
	return Vector2i(int(bag.get("x", 0)), int(bag.get("y", 0)))

func bag_cells(bag: Dictionary) -> Array:
	return bag_cells_at(bag_size(bag), bag_origin(bag), int(bag.get("rot", 0)))

func _refresh_pack_cells() -> void:
	var key: int = pack_bags.hash()
	if _pack_cells_built and key == _pack_cells_key:
		return
	_pack_cells_key = key
	_pack_cells_built = true
	_pack_cells = []
	_pack_cell_slots = {}
	for y in range(PACK_BASE.y):
		for x in range(PACK_BASE.x):
			_add_pack_cell(Vector2i(x, y))
	for bag in pack_bags:
		if bag is Dictionary:
			for c in bag_cells(bag):
				_add_pack_cell(c)

func _add_pack_cell(c: Vector2i) -> void:
	_pack_cell_slots[c] = _pack_cells.size()
	_pack_cells.append(c)

# Every cell of the pack, indexed by slot. Read-only: it is a shared cache.
func pack_cells() -> Array:
	_refresh_pack_cells()
	return _pack_cells

# The cell slot `slot` is drawn in.
func pack_cell_of(slot: int) -> Vector2i:
	_refresh_pack_cells()
	if slot < 0 or slot >= _pack_cells.size():
		return Vector2i(-1000000, -1000000)
	return _pack_cells[slot]

# The slot on cell `cell`, or -1 when the pack has no cell there.
func pack_slot_at(cell: Vector2i) -> int:
	_refresh_pack_cells()
	return int(_pack_cell_slots.get(cell, -1))

# The smallest rectangle holding every cell of the pack.
func pack_bounds() -> Rect2i:
	var cells: Array = pack_cells()
	var lo: Vector2i = cells[0]
	var hi: Vector2i = cells[0]
	for c in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	return Rect2i(lo, hi - lo + Vector2i.ONE)

# The first slot of bag `i`.
func bag_slot_start(i: int) -> int:
	var at: int = LOOT_CAPACITY
	for j in range(mini(i, pack_bags.size())):
		at += bag_size(pack_bags[j]).x * bag_size(pack_bags[j]).y
	return at

# Which bag slot `slot` belongs to: its index in `pack_bags`, or -1 for the 3x3
# (and for a slot the pack does not have).
func bag_at_slot(slot: int) -> int:
	if slot < LOOT_CAPACITY:
		return -1
	var at: int = LOOT_CAPACITY
	for i in range(pack_bags.size()):
		at += bag_size(pack_bags[i]).x * bag_size(pack_bags[i]).y
		if slot < at:
			return i
	return -1

# How many UNIDENTIFIED pieces sit in bag `i` (Holdall, docs/loot-passives.md §6) —
# each piece once, however many of the bag's cells it covers. 0 for no such bag.
func unidentified_in_bag(i: int) -> int:
	if i < 0 or i >= pack_bags.size():
		return 0
	var layout: Array = loot_layout()
	var start: int = bag_slot_start(i)
	var end: int = mini(layout.size(), start + bag_size(pack_bags[i]).x * bag_size(pack_bags[i]).y)
	var seen: Dictionary = {}
	var n: int = 0
	for slot in range(start, end):
		var index: int = int(layout[slot])
		if index < 0 or seen.has(index):
			continue
		seen[index] = true
		if loot_items[index] is Dictionary and not LootSystem.is_identified(loot_items[index]):
			n += 1
	return n

# Whether nothing is in any of bag `i`'s cells.
func bag_is_empty(i: int) -> bool:
	if i < 0 or i >= pack_bags.size():
		return true
	var layout: Array = loot_layout()
	var start: int = bag_slot_start(i)
	var n: int = bag_size(pack_bags[i]).x * bag_size(pack_bags[i]).y
	for slot in range(start, mini(start + n, layout.size())):
		if int(layout[slot]) >= 0:
			return false
	return true

# CAN A BAG OF `size` GO HERE? No cell over another cell of the pack, and every
# cell of the result reachable from the 3x3 edge to edge. `moving` is the index of
# a bag being moved (its old cells are ignored), or -1 for a new one — and for a
# move the reachability check is the one that refuses stranding another bag.
func can_place_bag(size: Vector2i, origin: Vector2i, rot: int, moving: int = -1) -> bool:
	var taken: Dictionary = {}
	for y in range(PACK_BASE.y):
		for x in range(PACK_BASE.x):
			taken[Vector2i(x, y)] = true
	for i in range(pack_bags.size()):
		if i == moving or not (pack_bags[i] is Dictionary):
			continue
		for c in bag_cells(pack_bags[i]):
			taken[c] = true
	for c in bag_cells_at(size, origin, rot):
		if taken.has(c):
			return false
		taken[c] = true
	return _pack_connected(taken)

# Is every cell in `cells` reachable from the 3x3 through side-sharing cells?
static func _pack_connected(cells: Dictionary) -> bool:
	var seen: Dictionary = {Vector2i.ZERO: true}
	var todo: Array = [Vector2i.ZERO]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for d in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = c + d
			if cells.has(n) and not seen.has(n):
				seen[n] = true
				todo.append(n)
	return seen.size() == cells.size()

# ATTACH a bag entry at `origin`, turned `rot`. Refuses anything `can_place_bag`
# refuses; the entry becomes a row of `pack_bags`.
func place_bag(entry: Dictionary, origin: Vector2i, rot: int = 0) -> bool:
	var def: BagData = bag_def(entry)
	if def == null or not can_place_bag(def.size, origin, rot):
		return false
	pack_bags.append({"id": def.id, "rarity": def.rarity,
		"x": origin.x, "y": origin.y, "rot": posmod(rot, 4)})
	emit_signal("inventory_changed")
	return true

# MOVE (and/or turn) bag `i`. Its contents come with it for free — see the slot
# numbering above.
func move_bag(i: int, origin: Vector2i, rot: int) -> bool:
	if i < 0 or i >= pack_bags.size():
		return false
	var bag: Dictionary = pack_bags[i]
	if bag_origin(bag) == origin and posmod(int(bag.get("rot", 0)), 4) == posmod(rot, 4):
		return false
	if not can_place_bag(bag_size(bag), origin, rot, i):
		return false
	if bag_is_straddled(i) or bag_holds_pinned(i):
		return false
	# WHAT IS IN A TURNED BAG TURNS WITH IT (docs/loot-passives.md §10): a piece's
	# `rot` is the way it faces on screen, so a Blueprint in a bag given a quarter
	# turn now copies the piece below it, and a 2x1 stays the shape its cells are.
	var turn: int = posmod(rot, 4) - posmod(int(bag.get("rot", 0)), 4)
	if turn != 0:
		var layout: Array = loot_layout()
		_freeze_loot_layout(layout)
		var start: int = bag_slot_start(i)
		var n: int = bag_size(bag).x * bag_size(bag).y
		for e in loot_items:
			if e is Dictionary and int(e.get("pack_slot", -1)) >= start \
					and int(e.get("pack_slot", -1)) < start + n:
				_set_rot(e, int(e.get("rot", 0)) + turn)
	bag["x"] = origin.x
	bag["y"] = origin.y
	bag["rot"] = posmod(rot, 4)
	emit_signal("inventory_changed")
	return true

# Whether bag `i` holds a PINNED piece (a cursed weapon, a curse card that is not
# Movable): the bag stays where it is, since its contents ride along when it moves
# (docs/players-design.md §5, docs/loot-passives.md §18).
func bag_holds_pinned(i: int) -> bool:
	if i < 0 or i >= pack_bags.size():
		return false
	var start: int = bag_slot_start(i)
	var n: int = bag_size(pack_bags[i]).x * bag_size(pack_bags[i]).y
	var layout: Array = loot_layout()
	for slot in range(start, mini(start + n, layout.size())):
		var index: int = int(layout[slot])
		if index >= 0 and is_pinned(loot_items[index]):
			return true
	return false

# A PINNED piece stays exactly where it is in the pack: it cannot be moved, turned,
# swapped out, binned or smelted. Two things pin: a CURSED weapon
# (docs/players-design.md §5), until its curse is lifted, and a curse card whose
# row says it is not Movable — Poor Sleep, locked in the cell it was placed in
# (docs/loot-passives.md §18).
func is_pinned(entry) -> bool:
	if WeaponSystem.is_cursed(entry):
		return true
	var c: CardData = curse_def(entry)
	return c != null and not c.movable

# Whether a piece sits across bag `i` and another owner. Such a bag stays where it
# is — moving or turning it would pull the piece's cells apart — until the piece
# is moved off it.
func bag_is_straddled(i: int) -> bool:
	if i < 0 or i >= pack_bags.size():
		return false
	var start: int = bag_slot_start(i)
	var n: int = bag_size(pack_bags[i]).x * bag_size(pack_bags[i]).y
	var layout: Array = loot_layout()
	for slot in range(start, mini(start + n, layout.size())):
		var index: int = int(layout[slot])
		if index >= 0 and _owners_of(loot_slots_of(index)).size() > 1:
			return true
	return false

# Whether bag `i` can come off: empty, and not holding up another bag.
func can_remove_bag(i: int) -> bool:
	if i < 0 or i >= pack_bags.size() or not bag_is_empty(i):
		return false
	var rest: Dictionary = {}
	for y in range(PACK_BASE.y):
		for x in range(PACK_BASE.x):
			rest[Vector2i(x, y)] = true
	for j in range(pack_bags.size()):
		if j != i:
			for c in bag_cells(pack_bags[j]):
				rest[c] = true
	return _pack_connected(rest)

# TAKE bag `i` off the pack, returning it as a loot entry ({} if it cannot come
# off). Every piece in a later bag moves down a slot number by the size of this
# one, so it stays in the cell it was in.
func remove_bag(i: int) -> Dictionary:
	if not can_remove_bag(i):
		return {}
	var layout: Array = loot_layout()
	_freeze_loot_layout(layout)
	var start: int = bag_slot_start(i)
	var n: int = bag_size(pack_bags[i]).x * bag_size(pack_bags[i]).y
	for entry in loot_items:
		if entry is Dictionary and int(entry.get("pack_slot", -1)) >= start + n:
			entry["pack_slot"] = int(entry["pack_slot"]) - n
		# A piece across owners keeps its own list; the cells past this bag shift
		# the same way (none are IN it — the bag is empty to come off).
		if entry is Dictionary and entry.get("pack_cells", null) is Array:
			var moved: Array = []
			for s in entry["pack_cells"]:
				moved.append(int(s) - n if int(s) >= start + n else int(s))
			entry["pack_cells"] = moved
	var bag: Dictionary = pack_bags[i]
	pack_bags.remove_at(i)
	emit_signal("inventory_changed")
	return {"type": "bag", "id": StringName(bag.get("id", "")),
		"rarity": String(bag.get("rarity", "Common"))}

# Where a bag of `size` fits best, as {origin: Vector2i, rot: int}, or {} when it
# fits nowhere (which, with no size limit, only a missing definition can cause).
#
# "Best" is the placement that grows the pack's bounding box least, so an
# automatic placement keeps the pack compact; ties go right and down before left
# and up, then top to bottom, left to right — the direction the pack reads in.
func find_bag_spot(size: Vector2i) -> Dictionary:
	var bounds: Rect2i = pack_bounds()
	var best: Dictionary = {}
	var best_score: int = 0
	for rot in [0, 1]:
		if rot == 1 and size.x == size.y:
			break
		var ext: Vector2i = bag_extent(size, rot)
		for y in range(bounds.position.y - ext.y, bounds.end.y + 1):
			for x in range(bounds.position.x - ext.x, bounds.end.x + 1):
				var origin := Vector2i(x, y)
				if not can_place_bag(size, origin, rot):
					continue
				var grown: Rect2i = bounds.merge(Rect2i(origin, ext))
				var score: int = grown.get_area() * 1000000 \
					+ (100000 if y < 0 else 0) + (50000 if x < 0 else 0) \
					+ (y - bounds.position.y + ext.y) * 300 + (x - bounds.position.x + ext.x)
				if best.is_empty() or score < best_score:
					best = {"origin": origin, "rot": rot}
					best_score = score
	return best

# Attach a bag entry wherever it fits best — the grant that has nobody to drag it.
func auto_place_bag(entry: Dictionary) -> bool:
	var def: BagData = bag_def(entry)
	if def == null:
		return false
	var spot: Dictionary = find_bag_spot(def.size)
	if spot.is_empty():
		return false
	return place_bag(entry, spot["origin"], int(spot["rot"]))

func _drop_loot_of_type(type: String, count: int) -> void:
	for _i in range(count):
		for j in range(loot_items.size() - 1, -1, -1):
			if loot_items[j] is Dictionary and String(loot_items[j].get("type", "")) == type \
					and can_leave_pack(loot_items[j]):
				loot_items.remove_at(j)
				break

