class_name WeaponData
extends LootData

# Static definition of a WEAPON — the eighth games-first loot kind
# (docs/loot-passives.md §12). Source-of-truth content lives in the `weapons`
# sheet of tools/Roguelikes.xlsx and is generated into data/weapons2.0/*.tres by
# tools/generate_weapon_tres.py.
#
# A WEAPON IS A PIECE YOU SWING, AND ITS GOAL IS WHAT LOADS IT. It sits in the
# pack like a trinket (it has a footprint and neighbours), it is used like a wand
# (it is aimed at the board and not spent), and it charges off its own GOAL: while
# a game is in play, ticking the weapon's goal is +1 Charge, at most once per game
# played — and a LOST game still pays it, because the goal was still done. At
# `max_charges` it can be swung, and a swing spends them all.
#
# Anything else that charges loot charges it too (Charged Penny, Hairpin, 48 Hour
# Energy, a Fanny Pack) — GameState.chargeable_things.

# id, display_name, file (art under res://images2.0/weapons/) and rarity are
# LootData's.
# Pack footprint as Vector2i(columns, rows), unturned. The sheet writes "HxW",
# ROWS FIRST, as trinkets and bags do: Hero Sword's "2x1" is (1, 2), standing.
@export var size: Vector2i = Vector2i.ONE

# --- the swing ------------------------------------------------------------------
# WHERE IT MAY BE AIMED (the sheet's `Aim`): "any", "front", "back", "column",
# "enemy", "none", "random" or "ray". "column" carries its number in
# `aim_column`; "random" needs no click — each strike picks a random enemy on the
# board; "ray" is a line from you through any square clicked, and its Area lands
# on every enemy the line strikes (RayAim).
@export var aim: String = "any"
@export var aim_column: int = 0
# How many times a "ray" bounces before it stops — off a wall or an enemy, mirrored
# like a ball (`bounce N` in the sheet). 0 stops at the first thing it meets.
@export var bounce: int = 0
# WHAT IT HITS, measured from the square aimed at (the sheet's `Area`), kept as
# authored and read by WeaponArea: a word (cell, row, col, cross, 3x3, 5x5,
# board, plus, diagonals), a rectangle "RxC", or a drawn shape ".#./#O#/.#.".
@export var area: String = "cell"
# Stun laid on every enemy the area covers, ONCE per enemy however many of its
# squares are covered. Before the pack's bonuses (WeaponSystem.stun_for).
@export var stun: int = 0
# The Stun lands only on the enemies the swing STRUCK — a ray's impacts, or the
# body on the aimed square — while `statuses` still cover the whole area. Glacier
# (Ball x Pit; the owner, 2 Dec 2026): `stun 1 on hit, freeze 1` stuns what its
# ball hits and freezes the 3x3 round it.
@export var stun_on_hit: bool = false
# STATUSES laid with the Stun, on every enemy covered, once each — status id ->
# stacks, in the order the sheet's Effect writes them (Rusty Razor's
# `stun 1, poison 1, bleed 1` is {"poison": 1, "bleed": 1}). They land after the
# Stun and before any push, as the player's (GameLoop2.player_stun: Empty Syringe
# adds to each). Not grown by an upgrade or a roll, which move the Stun only.
@export var statuses: Dictionary = {}
# A TILE the swing lays on every square it covers, an enemy there or not (`tile
# <id>` in the Effect; &"" for none) — Bag o' Glass's `tile glass` (Mewgenics; the
# owner, 6 Dec 2026). After the Stun and the statuses and before any push, so
# glass laid under a body cuts it on the spot (GameLoop2.apply_tile).
@export var tile: StringName = &""
# After the Stun, every enemy covered is shoved `push` squares toward `push_dir`
# ("right" away from you, "left" toward you, "up", "down") — Hero Longsword's
# `push right 1`. Free, and as far as it fits (GameLoop2.shove). 0 for no push.
@export var push_dir: String = ""
@export var push: int = 0
# The sheet's `Type`: "melee" or "ranged".
@export var weapon_type: String = "melee"

# --- charging -------------------------------------------------------------------
# The goal that charges it — the sheet's `Goal` column, which `goals` writes
# (tools/apply_goals_sheet.py). Shown on the report checklist while it is carried.
@export var goal: String = ""
# Charges a swing needs, and spends.
@export var max_charges: int = 3

# --- the passive, in ItemData's shape (see TrinketData) --------------------------
# The sheet's `Passive` is the prose; `Passive Effect` is compiled into these.
@export_multiline var description: String = ""
@export var triggers: Array = []
@export var stat_bonuses: Dictionary = {}
@export var status_bonuses: Dictionary = {}
# The Hero swords: weapons in these directions swing with +amount Stun.
@export var weapon_stun: Dictionary = {}
# Stankus' Toothpick: +amount Stun on its OWN swing for every `per` foods touching it.
@export var stun_per_food: Dictionary = {}
# Lightning Ring / Thunder Loop: every swing leaves it +amount Replay, up to `max`
# ({amount, max}). Each Replay is one more strike per swing; the count is kept on
# the pack entry (`replays`), so it rides an evolution.
@export var replay_gain: Dictionary = {}
# Carried so a weapon could author Duplicator's rule too (TrinketData's shape).
@export var weapon_retrigger: Dictionary = {}
# Carried so the passive shape is the one LootPassives reads everywhere.
@export var copy_neighbour: String = ""
@export var bank_shields: bool = false
@export var echo_first_loot: int = 0

@export var source_game: String = ""
@export var tags: PackedStringArray = PackedStringArray()


# Whether any roll can find it — a drop, a chest, a shop, a starting kit. N/A is
# the sheet's word for a weapon only something specific makes (Sovereign Blade:
# the Regent's start and Forge, scripts/runtime/Forge.gd).
func is_findable() -> bool:
	return rarity.strip_edges().to_upper() != "N/A"


# Whether it does anything from its slot beyond being swung. Lil' Bomber does not.
func is_passive() -> bool:
	return not triggers.is_empty() or not stat_bonuses.is_empty() \
		or not status_bonuses.is_empty() or not weapon_stun.is_empty() \
		or not stun_per_food.is_empty() or not replay_gain.is_empty() \
		or not weapon_retrigger.is_empty()
