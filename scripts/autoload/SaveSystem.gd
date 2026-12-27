extends Node

# Save system. Two-layer storage:
#   * Numbered slots (slot_<N>.json) — slot AUTOSAVE_SLOT is the run's own
#     recovery point, rewritten by the overworld every time the run's position
#     changes and cleared when the run ends.
#   * Named saves (named/<sanitized>.json) — the player names a run from the
#     overworld's Save button and picks it back up from the menu's Continue list.
#     Each named save also tracks its display name and a last-modified timestamp.
#
# A save carries THREE things, and a resumable run needs all three:
#   1. GameState — the run's identity, vitals, verbs, inventory, and the games it
#      has visited / beaten.
#   2. GameLoop2 — the enemy stack, the destroyed (bashed) games, the attempt
#      tracker, and whether the run is already over.
#   3. The overworld's VIEW — which cards are on the table, which game is in play,
#      which kill-drops are still unanswered. Collected from the mounted overworld
#      (capture_view_state) rather than reached into from here.
# Loading applies 1 and 2 immediately; 3 is handed to the overworld if one is
# mounted, and otherwise parked in pending_view_state for the next one to boot
# (which is how the menu's Continue works — load, change scene, restore).

# Saves live under the ACTIVE PROFILE (see Profiles), so these are functions
# rather than the constants they used to be — the answer changes when the player
# switches profile, and a const would have baked the first one in for the session.
static func save_dir() -> String:
	return Profiles.path("saves/")

static func named_save_dir() -> String:
	return Profiles.path("saves/named/")
const NUM_SLOTS := 5
# The slot the run's own recovery point lives in.
const AUTOSAVE_SLOT := 0
# Bumped when the payload shape changes. 1 = the pre-2.0 combat-era shape (no
# games-first loop state); 2 = the games-first run; 3 = the same with node kinds
# and spawn events on it (§19); 4 = node kinds gone again, shops opened off the
# shop bar (§19.10).
const SAVE_VERSION := 4

# The oldest version this build will RESUME. It tracks SAVE_VERSION because both
# retirements so far were for the same reason: a run whose shape cannot be
# invented after the fact.
#
# Version 2 goes at §19.7. A version-2 run has no node kinds, and kinds are
# frozen at run start (§19.2) — so any value chosen at load is a badge appearing
# on a map the player was already walking, and "frozen at run start" becomes
# true-except-once. Retiring the run keeps it literally true. THE SAVE FILE IS
# NOT LOST: only the in-flight run inside it, the way version 1 was retired at
# the 2.0 cut. A file below this simply does not appear in the Continue list.
#
# Version 3 goes at §19.10 for the mirror-image reason: its map has Shop nodes
# whose shelves were never opened off a bar, and kind badges the player was
# routing on that no longer mean anything.
const MIN_RESUMABLE_VERSION := 4

# The overworld view state of a just-loaded save, waiting for an overworld to boot
# and claim it (see take_pending_view_state). Empty when nothing is pending.
var pending_view_state: Dictionary = {}
var _resume_pending: bool = false

func _ready() -> void:
	_ensure_dirs()
	# A switch lands in a directory that may never have held a save before, and a
	# wipe deletes the one we were using out from under us.
	Profiles.profile_switched.connect(_ensure_dirs)
	Profiles.profile_wiped.connect(_ensure_dirs)

func _ensure_dirs() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_dir()))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(named_save_dir()))

# --- resume handshake ------------------------------------------------------

# True while a loaded save is waiting for an overworld to restore itself from.
func has_pending_resume() -> bool:
	return _resume_pending

# Claim the pending view state, clearing the flag. Returns {} for a save written
# outside the overworld (or a version-1 save), which the overworld treats as "just
# rebuild the offering where the run stands".
func take_pending_view_state() -> Dictionary:
	var view: Dictionary = pending_view_state
	pending_view_state = {}
	_resume_pending = false
	return view

# Drop a parked resume without consuming it — what starting a FRESH run does, so
# a load the player then backed out of can't hijack the new run's boot.
func cancel_pending_resume() -> void:
	pending_view_state = {}
	_resume_pending = false

# --- the autosave slot -----------------------------------------------------

func autosave() -> bool:
	return save(AUTOSAVE_SLOT)

func has_autosave() -> bool:
	return has_save(AUTOSAVE_SLOT)

func clear_autosave() -> void:
	delete_slot(AUTOSAVE_SLOT)

func load_autosave() -> bool:
	return load_slot(AUTOSAVE_SLOT)

func slot_path(slot: int) -> String:
	return save_dir() + "slot_%d.json" % slot

func has_save(slot: int) -> bool:
	return FileAccess.file_exists(slot_path(slot))

# One save's headline, shared by the slot list, the named list, and the Continue
# list so all three describe a run the same way. `slot` is -1 for a named save.
func _summary(data: Dictionary, display_name: String, slot: int = -1) -> Dictionary:
	return {
		"name": display_name,
		"slot": slot,
		"autosave": slot == AUTOSAVE_SLOT,
		"character_id": String(data.get("character_id", "")),
		"player_id": String(data.get("player_id", "basic")),
		"current_game": String(data.get("current_game_id", "")),
		"hp": int(data.get("hp", 0)),
		"max_hp": int(data.get("max_hp", 0)),
		"gold": int(data.get("gold", 0)),
		"games_beaten": int(data.get("total_games_beaten", 0)),
		"fracture": int(data.get("fracture", 0)),
		"games_played": int(data.get("games_played", 0)),
		"saved_at": int(data.get("saved_at", 0)),
		"version": int(data.get("save_version", 1)),
		# A CUSTOM RUN, described without loading it. The Continue list reads this
		# summary and nothing else, so a run built out of a chosen set of games would
		# otherwise be indistinguishable from an ordinary one until it was resumed —
		# and the one thing you want to know before picking a save off a list of them
		# is which run it is.
		"run_config": (data.get("run_config", {}) as Dictionary).duplicate(true),
	}

# One line describing the custom run behind a save summary, or "" for an ordinary
# one. Read off the SAVED block rather than off the live RunConfig, which is
# describing whatever run is loaded now — not the one on the row being drawn.
static func describe_run_config(entry: Dictionary) -> String:
	var raw = entry.get("run_config", {})
	if not (raw is Dictionary):
		return ""
	var words: String = RunConfig.describe(raw)
	return ("⚙  " + words) if words != "" else ""

# The Continue list: the run's own recovery point first (it's the most recent
# thing that happened by definition), then every named save, newest first. A
# save below MIN_RESUMABLE_VERSION is skipped — version 1 (the pre-2.0 combat
# era) has no games-first run in it to resume; versions 2 and 3 are the two
# sides of the node-kind era (see MIN_RESUMABLE_VERSION).
func list_resumable() -> Array:
	var out: Array = []
	if has_autosave():
		var auto_data := _read(AUTOSAVE_SLOT)
		if not auto_data.is_empty() \
				and int(auto_data.get("save_version", 1)) >= MIN_RESUMABLE_VERSION:
			out.append(_summary(auto_data, "Autosave", AUTOSAVE_SLOT))
	for entry in list_named():
		if int(entry.get("version", 1)) >= MIN_RESUMABLE_VERSION:
			out.append(entry)
	return out

func save(slot: int) -> bool:
	var path := slot_path(slot)
	return _write_save(path)

func _build_payload() -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"save_name": GameState.save_name,
		"saved_at": Time.get_unix_time_from_system(),
		"character_id": String(GameState.character_id),
		"player_id": String(GameState.player_id),
		"hunger": GameState.hunger,
		"fracture": GameState.fracture,
		"donation_best": GameState.donation_best,
		"shop_sales": GameState.shop_sales.duplicate(),
		"carrying_amulet": GameState.carrying_amulet,
		"current_game_id": String(GameState.current_game_id),
		"start_game_id": String(GameState.start_game_id),
		"start_gear_given": GameState.start_gear_given,
		"pending_start_choices": GameState.pending_start_choices.duplicate(true),
		"amulet_game_id": String(GameState.amulet_game_id),
		"visited_games": _stringnames_to_strings(GameState.visited_games),
		"path_taken": _stringnames_to_strings(GameState.path_taken),
		"path_beaten": GameState.path_beaten.duplicate(),
		"path_offers": GameState.path_offers.map(func(o): return _stringnames_to_strings(o)),
		"beaten_games": _stringnames_to_strings(GameState.beaten_games),
		"played_games": _stringnames_to_strings(GameState.played_games),
		"total_games_beaten": GameState.total_games_beaten,
		"games_played": GameState.games_played,
		"escape_streak": GameState.escape_streak,
		"spawn_events": GameState.spawn_events,
		"player_level": GameState.player_level,
		# Save the BASE vitals (without item contribution). The item
		# bonuses are re-applied on load through _recompute_item_bonuses,
		# which would otherwise double-count whatever max_hp/max_energy
		# items grant. Jelly's scaling contribution is tracked separately
		# (_applied_scaling_max_hp) and must be subtracted too.
		"max_hp": GameState.max_hp - GameState._applied_item_max_hp - GameState._applied_scaling_max_hp,
		"hp": GameState.hp,
		"max_energy": GameState.max_energy - GameState._applied_item_max_energy,
		"strength": GameState.strength,
		"dexterity": GameState.dexterity,
		"intelligence": GameState.intelligence,
		"charisma": GameState.charisma,
		"constitution": GameState.constitution,
		"luck": GameState.luck,
		"speed": GameState.speed,
		"harvesting": GameState.harvesting,
		"gold": GameState.gold,
		# Per-slot entries preserve upgrade_level so two copies of the
		# same item keep their independent state across save/load.
		# inventory_ids kept for legacy reads.
		"inventory": _serialize_inventory(GameState.inventory),
		"inventory_ids": _item_ids(GameState.inventory),
		"equipped_weapon_id": String(GameState.equipped_weapon.id) if GameState.equipped_weapon != null else "",
		"equipped_weapon_level": GameState.equipped_weapon.upgrade_level if GameState.equipped_weapon != null else 0,
		"equipped_weapon_instance_id": GameState.equipped_weapon.instance_id if GameState.equipped_weapon != null else 0,
		"equipped_weapon_lvl": GameState.equipped_weapon.weapon_level if GameState.equipped_weapon != null else 1,
		# Persist the id counter so newly-added items after a load don't
		# collide with weapon instance_ids on cards still in the deck.
		"next_item_instance_id": GameState._next_item_instance_id,
		# Run-wide Attack tally for incremental items (Nunchaku / Pen Nib);
		# per-turn / per-combat counters are combat-scoped and not saved.
		"dash": GameState.dash_charges,
		"reroll": GameState.reroll_charges,
		"fov_bonus": GameState.fov_bonus,
		"discovery": GameState.discovery,
		# Rock Bottom's per-stat high-water marks. Floor itself is rebuilt from
		# inventory on load; the peaks must survive so they aren't lost.
		"stat_high_water": GameState.stat_high_water.duplicate(),
		# Loot (potions): concrete carried entries + global per-type identification
		# + this run's mystery-bottle colour assignment.
		"loot_items": GameState.loot_items.duplicate(true),
		# The bags attached to the pack (docs/loot-passives.md §6): where each one
		# sits and how it is turned. The pieces inside them need nothing extra —
		# their `pack_slot` already names the bag's cell.
		"pack_bags": GameState.pack_bags.duplicate(true),
		"identified_potion_types": _stringnames_to_strings(GameState.identified_potion_types),
		"identified_scroll_types": _stringnames_to_strings(GameState.identified_scroll_types),
		"potion_color_map": GameState.potion_color_map.duplicate(),
		# …and the scrolls' half of the same idea: which meaningless title each
		# scroll wears this run. Saved for the reason the colour maps are — a
		# reloaded run that redealt the labels would wipe out everything the player
		# had worked out about them.
		"scroll_name_map": GameState.scroll_name_map.duplicate(),
		# Pills (§4.3): the colours learned, and THE RUN'S ALPHABET — which capsule
		# means which pill. The map has to persist or a reloaded run would redeal
		# the colours underneath a player who had spent the run learning them.
		"identified_pill_types": _stringnames_to_strings(GameState.identified_pill_types),
		"pill_color_map": GameState.pill_color_map.duplicate(),
		# Wands (docs/wands-design.md): the sticks learned, and this run's alphabet
		# of materials. The CHARGES need nothing here — they ride on the entries in
		# `loot_items` above, which is saved whole, so a half-spent Wand of Fire
		# comes back half-spent for free.
		"identified_wand_types": _stringnames_to_strings(GameState.identified_wand_types),
		"wand_material_map": GameState.wand_material_map.duplicate(),
		# Echo Chamber's memory of what has been used (§4.3). Saved with the run
		# because the relic reads the RUN's history: a reload that came back with an
		# empty memory would quietly cost the player their next three echoes.
		"loot_used_memory": GameState.loot_used_memory.duplicate(true),
		"loot_keys": int(GameState.loot.get("key", 0)),
		# === games-first (2.0) run state ===
		# The board verbs and the per-game shields are stored WITHOUT the bonus
		# owned items contribute (base_verb_value), exactly like max_hp above: the
		# load restores the base and _recompute_item_bonuses re-applies the item
		# half, so a passive (+1 Bash) can't compound across save/load cycles.
		"shields": GameState.base_verb_value("shields"),
		# The pool that does not expire — the plain Shields of §4.3, as against the
		# Temporary ones above. Stored raw rather than through base_verb_value:
		# nothing in the pack contributes a standing bonus to it — one is granted
		# once, by a pill or by Barricade banking a resolved game, and subtracting
		# an item half would eat what was granted.
		"bonus_shields": GameState.bonus_shields,
		# How many copyable pieces this game has spent (docs/loot-passives.md §8).
		# Echo Form copies the FIRST one, so a reload mid-game must not hand the
		# copy out a second time.
		"loot_uses_this_game": GameState.loot_uses_this_game,
		"actions_this_game": GameState.actions_this_game,
		"cards_used_this_game": GameState.cards_used_this_game,
		"bash": GameState.base_verb_value("bash"),
		"push": GameState.base_verb_value("push"),
		"transmute": GameState.base_verb_value("transmute"),
		"scramble": GameState.base_verb_value("scramble"),
		"bombs": GameState.base_verb_value("bombs"),
		"keys": GameState.base_verb_value("keys"),
		"game_choice_bonus": GameState.base_verb_value("game_choices"),
		# Statuses on the PLAYER (§13). The enemy-side ones ride the bodies they are
		# on, so they save inside GameLoop2.serialize() below rather than here.
		"player_statuses": GameState.serialize_statuses(),
		# The stacks with a clock on them (docs/potions-design.md §5.4). Its own key
		# rather than a shape change to the one above, so an older save restores its
		# permanent statuses and simply has no borrowed ones.
		"timed_statuses": GameState.serialize_timed_statuses(),
		"event_goals": GameState.serialize_event_goals(),
		# Every shop's remaining shelf (§14) and the shop bar (§19.10).
		"shops": GameState.serialize_shops(),
		# The run's rifts, dealt at run start and frozen. Absent from a
		# save written before rifts, which loads as a run without any.
		"rifts": GameState.rifts.duplicate(true),
		"key_rift_dealt": GameState.key_rift_dealt.duplicate(),
		"run_seed": GameState.run_seed,
		"pending_chests": GameState.pending_chests,
		"pending_chest_choices": Array(GameState.pending_chest_choices),
		"pending_chest_pools": Array(GameState.pending_chest_pools),
		# Mysterious Mask: the characters worn and the choices still to make.
		"masked_characters": Array(GameState.masked_characters).map(func(id): return String(id)),
		"pending_masks": GameState.pending_masks,
		# Camp (scripts/runtime/Camp.gd): the games beaten since the last one. Absent
		# from an older save, which loads with no camp earned yet.
		"games_beaten_since_camp": Array(GameState.games_beaten_since_camp).map(func(id): return String(id)),
		"camp_deal": GameState.camp_deal.duplicate(true),
		"session_mark": GameState.session_mark.duplicate(),
		# Smelter: the pieces taken out of the pack that work as relics.
		"smelted_loot": GameState.smelted_loot.duplicate(true),
		"destroyed_loot": GameState.destroyed_loot.duplicate(true),
		# Nightmare: copies owed at the start of the next game.
		"nightmare_copies": GameState.nightmare_copies.duplicate(true),
		# Curse cards handed out and not yet placed (docs/loot-passives.md §18).
		"pending_curses": GameState.pending_curses.duplicate(true),
		"total_combats_completed": GameState.total_combats_completed,
		# The enemy stack, the destroyed games, the attempt tracker.
		"loop": GameLoop2.serialize(),
		# The speedrun clock: the run's elapsed time, the split for the game in
		# play, and every game already finished. A run played over three evenings
		# is one run, so its clock has to survive the save the way its gold does.
		"timer": RunTimer.serialize(),
		# A CUSTOM RUN's filters are the run: the graph is built from them, so a save
		# resumed without them comes back on a different map, with the saved position
		# standing on a node the new graph may not even have.
		"run_config": RunConfig.serialize(),
		# What the overworld has on screen, when one is mounted to ask.
		"overworld": _capture_view_state(),
	}

# The mounted overworld's view of the run, or {} when the save is taken from
# somewhere else (the menu, a test). Guarded on the method so any future screen
# that registers as the overworld context isn't required to implement it.
func _capture_view_state() -> Dictionary:
	var ow = GameState.overworld_scene
	if ow == null or not is_instance_valid(ow) or not ow.has_method("capture_view_state"):
		return {}
	return ow.capture_view_state()

# WRITTEN BESIDE, THEN MOVED OVER. `FileAccess.WRITE` on the real path TRUNCATES
# it before a single byte of the new payload is written, so every save used to
# have a window in which the file on disk was neither the old run nor the new one
# — and anything that went wrong inside that window (the process dying, a full
# disk, a payload that fails to stringify) left a truncated file that `_read_path`
# can only parse as `{}`. To the player that is not a corrupt save, it is the run
# vanishing.
#
# The autosave is rewritten every time the run's position changes, so that window
# was being opened dozens of times a run, on the one file the player never chose
# to write and would never think to keep a copy of.
#
# So: build the payload FIRST (a stringify that throws takes nothing with it),
# write it to `<path>.tmp`, and only then rename over the real path. A rename
# within a directory is atomic on every platform this ships to — the save is
# either wholly the old one or wholly the new one, and never the gap between.
func _write_save(path: String) -> bool:
	# Built before the file is touched: if anything here fails, the existing save
	# is still sitting on disk untouched.
	var payload: String = JSON.stringify(_build_payload(), "  ")
	if payload == "":
		push_error("[SaveSystem] refusing to write an empty payload to '%s'" % path)
		return false
	var tmp_path: String = path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("[SaveSystem] could not open '%s' for write (%d)" % [
			tmp_path, FileAccess.get_open_error()])
		return false
	f.store_string(payload)
	# store_string returns nothing, so a full disk is silent unless it is asked
	# for: get_error() carries the last failure on THIS handle, and it has to be
	# read before the close that invalidates it.
	var wrote := f.get_error()
	# Closed explicitly rather than on scope exit: the rename below has to see a
	# flushed file, and the Continue list re-reads a save the same frame it was
	# written (the autosave), so that read must see the whole thing.
	f.close()
	if wrote != OK:
		push_error("[SaveSystem] write to '%s' failed (%d)" % [tmp_path, wrote])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))
		return false
	var err := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp_path),
		ProjectSettings.globalize_path(path))
	if err != OK:
		push_error("[SaveSystem] could not move '%s' over '%s' (%d)" % [tmp_path, path, err])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))
		return false
	return true

func load_slot(slot: int) -> bool:
	var data := _read(slot)
	if data.is_empty():
		return false
	_apply_save_data(data)
	return true

func _apply_save_data(data: Dictionary) -> void:
	GameState.reset_run()
	GameState.save_name = String(data.get("save_name", ""))
	GameState.character_id = StringName(data.get("character_id", ""))
	# A save from before players existed was played as the basic player.
	GameState.player_id = StringName(data.get("player_id", String(Data.BASIC_PLAYER)))
	GameState.hunger = clampi(int(data.get("hunger", 0)), 0, HungerSystem.MAX)
	# A save from before Fractures existed has no level and was played at 0.
	GameState.fracture = clampi(int(data.get("fracture", 0)), 0, Fracture.MAX)
	GameState.donation_best = int(data.get("donation_best", 0))
	GameState.shop_sales = {}
	var sales = data.get("shop_sales", {})
	if sales is Dictionary:
		for k in sales.keys():
			GameState.shop_sales[String(k)] = int(sales[k])
	GameState.carrying_amulet = bool(data.get("carrying_amulet", false))
	GameState.current_game_id = StringName(data.get("current_game_id", ""))
	GameState.start_game_id = StringName(data.get("start_game_id", ""))
	# A save from before starting gear existed is a run already under way: it has
	# had its opening, and loading it must not pay a kit it never asked for.
	GameState.start_gear_given = bool(data.get("start_gear_given", true))
	var choices = data.get("pending_start_choices", [])
	GameState.pending_start_choices = (choices as Array).duplicate(true) \
		if choices is Array else []
	GameState.amulet_game_id = StringName(data.get("amulet_game_id", ""))
	# A save from before pinning was removed may still carry `route_waypoint`;
	# it is simply not read.
	GameState.visited_games = _strings_to_stringnames(data.get("visited_games", []))
	# The walk with its repeats. A save written before it existed has no record of
	# the doubling-back, so it is left empty and GameState.walked_path falls back to
	# rebuilding the road from `visited_games` — the same picture that save's run
	# was drawn with while it was live.
	GameState.path_taken = _strings_to_stringnames(data.get("path_taken", []))
	# Per-visit outcomes, and a save from before they existed has none. Left EMPTY
	# rather than guessed at here: GameState.walked_outcomes falls back to
	# `beaten_games` on its own, and does it in one place where the loss of
	# per-visit resolution is written down.
	var walk_won: Array[bool] = []
	for v in data.get("path_beaten", []):
		walk_won.append(bool(v))
	# Cleared rather than assigned `[]`: an untyped empty array cannot be assigned
	# to the typed field, and the error stopped the load halfway down this function
	# on exactly the saves this branch is for.
	if walk_won.size() == GameState.path_taken.size():
		GameState.path_beaten = walk_won
	else:
		GameState.path_beaten.clear()
	# What each stop was chosen from; a save from before has none (every stop then
	# reads as not chosen from an offering).
	GameState.path_offers.clear()
	var offers: Array = data.get("path_offers", [])
	if offers.size() == GameState.path_taken.size():
		for o in offers:
			GameState.path_offers.append(Array(_strings_to_stringnames(o)))
	GameState.beaten_games = _strings_to_stringnames(data.get("beaten_games", []))
	# A save written before this list existed falls back to the games it BEAT,
	# which is the part of "where have I been" that old save knew about.
	GameState.played_games = _strings_to_stringnames(
		data.get("played_games", data.get("beaten_games", [])))
	GameState.total_games_beaten = data.get("total_games_beaten", 0)
	GameState.games_played = data.get("games_played", 0)
	GameState.escape_streak = int(data.get("escape_streak", 0))
	GameState.spawn_events = data.get("spawn_events", 0)
	GameState.player_level = data.get("player_level", 1)
	GameState.max_hp = data.get("max_hp", 75)
	GameState.hp = data.get("hp", GameState.max_hp)
	GameState.max_energy = data.get("max_energy", 3)
	GameState.strength = data.get("strength", 0)
	GameState.dexterity = data.get("dexterity", 0)
	GameState.intelligence = data.get("intelligence", 0)
	GameState.charisma = data.get("charisma", 0)
	GameState.constitution = data.get("constitution", 0)
	GameState.luck = data.get("luck", 0)
	GameState.speed = data.get("speed", 0)
	GameState.harvesting = data.get("harvesting", 0)
	GameState.gold = data.get("gold", 0)
	# Prefer the new per-slot inventory; fall back to legacy id list.
	if data.has("inventory"):
		GameState.inventory = _resolve_inventory(data.get("inventory", []))
	else:
		GameState.inventory = _resolve_items(data.get("inventory_ids", []))
	var weapon_id := String(data.get("equipped_weapon_id", ""))
	if weapon_id != "":
		var w_tpl: ItemData = _lookup_item(StringName(weapon_id))
		if w_tpl != null:
			GameState.equipped_weapon = w_tpl.duplicate(true)
			GameState.equipped_weapon.upgrade_level = int(data.get("equipped_weapon_level", 0))
			GameState.equipped_weapon.instance_id = int(data.get("equipped_weapon_instance_id", 0))
			GameState.equipped_weapon.weapon_level = int(data.get("equipped_weapon_lvl", 1))
		else:
			GameState.equipped_weapon = null
	else:
		GameState.equipped_weapon = null
	# Restore the item instance-id counter.
	GameState._next_item_instance_id = maxi(1, int(data.get("next_item_instance_id", 1)))
	# The BASE run verbs go in before the recompute below, which is what re-applies
	# the item half on top of them (a passive +1 Bash). Setting them afterwards would
	# either wipe the item contribution or bake it in twice, depending on the verb.
	GameState.dash_charges = int(data.get("dash", 0))
	GameState.shields = int(data.get("shields", 0))
	GameState.bonus_shields = int(data.get("bonus_shields", 0))
	# A save from before Echo Form was held has none, and 0 is the honest answer.
	# (Its old one-game flags — bank_shields_next, echo_loot_next_game — are read
	# by nothing now: both cards are passives, and a run that had one armed has
	# the card itself to hold instead.)
	GameState.loot_uses_this_game = int(data.get("loot_uses_this_game", 0))
	GameState.actions_this_game = int(data.get("actions_this_game", 0))
	GameState.cards_used_this_game = int(data.get("cards_used_this_game", 0))
	GameState.bash = int(data.get("bash", 0))
	GameState.push = int(data.get("push", 0))
	GameState.transmute = int(data.get("transmute", 0))
	GameState.scramble = int(data.get("scramble", 0))
	GameState.bombs = int(data.get("bombs", 0))
	GameState.keys = int(data.get("keys", 0))
	GameState.game_choice_bonus = int(data.get("game_choice_bonus", 0))
	GameState.restore_statuses(data.get("player_statuses", {}))
	GameState.restore_timed_statuses(data.get("timed_statuses", []))
	GameState.restore_event_goals(data.get("event_goals", {}))
	GameState.restore_shops(data.get("shops", {}))
	var saved_rifts = data.get("rifts", [])
	GameState.set_rifts(saved_rifts if saved_rifts is Array else [])
	var saved_key_dealt = data.get("key_rift_dealt", {})
	GameState.key_rift_dealt = (saved_key_dealt as Dictionary).duplicate() \
			if saved_key_dealt is Dictionary else {}
	GameState.run_seed = int(data.get("run_seed", 0))
	# AND PUT THE GLOBAL STREAM BACK WHERE THE SAVE LEFT IT — deterministically,
	# which is the only sense in which it can be "put back" at all.
	#
	# `_apply_save_data` opens with `GameState.reset_run()`, which seeds the global
	# stream for a FRESH run. Left at that, everything drawn from it after a load —
	# an enemy roll, an event, a shop shelf — would come off a stream seeded from
	# whatever the reset happened to draw, so loading the same save twice would deal
	# two different runs and reloading would be a reroll button for all of it.
	#
	# Godot's global stream exposes `seed()` but no readable state, so it cannot be
	# saved and resumed the way `Overworld2._rng` is (which IS saved, exactly, in the
	# view state). What it can be is a deterministic FUNCTION of the saved run: the
	# run's own seed, mixed with how far the run has got. Two loads of one save land
	# on the same stream, and playing on moves it — which is the pair of properties
	# that matter. It jumps rather than continues at the moment of the load, and that
	# is the honest limit of seeding a stream that will not tell you where it is.
	seed(GameState.run_seed ^ (GameState.games_played * 0x9E3779B9))
	GameState.reseed_run_streams()
	# Reset the running item contribution so _recompute starts fresh
	# against the saved base stats (which already had bonuses applied
	# when the save was written, but we save the base — see below).
	GameState._applied_item_max_hp = 0
	GameState._applied_item_max_energy = 0
	GameState._applied_scaling_max_hp = 0
	GameState._applied_item_verbs = {}
	GameState.item_stat_bonus = {}
	GameState._flat_item_totals = {}
	GameState._scaling_sources = []
	GameState._recompute_item_bonuses()
	GameState.reroll_charges = data.get("reroll", 0)
	GameState.fov_bonus = data.get("fov_bonus", 0)
	GameState.discovery = data.get("discovery", 0)
	# Restore Rock Bottom's high-water marks after the floor set is rebuilt
	# above by _recompute_item_bonuses. Coerce keys/values to String/int so a
	# JSON-decoded dict slots straight into the live read path.
	GameState.stat_high_water = {}
	var hw_saved: Dictionary = data.get("stat_high_water", {})
	for k in hw_saved.keys():
		GameState.stat_high_water[String(k)] = int(hw_saved[k])
	# Loot: rehydrate carried potion/scroll entries (coercing the JSON string
	# ids back to StringName), the global identification set, and the run's
	# mystery-bottle colour map.
	GameState.loot_items.clear()
	for entry in data.get("loot_items", []):
		if not (entry is Dictionary):
			continue
		var e: Dictionary = entry.duplicate()
		if e.has("id"):
			e["id"] = StringName(e["id"])
		GameState.loot_items.append(e)
	# Before anything reads the pack's shape — the statuses below are re-derived
	# from it. JSON hands the numbers back as floats, so they are coerced here.
	GameState.pack_bags.clear()
	for bag in data.get("pack_bags", []):
		if not (bag is Dictionary):
			continue
		var b: Dictionary = bag.duplicate(true)
		b["id"] = StringName(b.get("id", ""))
		for k in ["x", "y", "rot"]:
			b[k] = int(b.get(k, 0))
		GameState.pack_bags.append(b)
	# The statuses restored above already carry whatever the pack's passives were
	# holding up (Goat Hoof's Speed), so the pack ADOPTS them rather than granting
	# them again when the inventory_changed below re-derives its grants.
	GameState.adopt_pack_statuses()
	# …and so do the relics whose statuses are held only while a condition holds
	# (Whore of Babylon at 2 Health or less).
	GameState.adopt_conditional_statuses()
	var ident: Array[StringName] = []
	for s in data.get("identified_potion_types", []):
		ident.append(StringName(s))
	GameState.identified_potion_types = ident
	var sident: Array[StringName] = []
	for s in data.get("identified_scroll_types", []):
		sident.append(StringName(s))
	GameState.identified_scroll_types = sident
	GameState.potion_color_map = {}
	var cm: Dictionary = data.get("potion_color_map", {})
	for k in cm.keys():
		GameState.potion_color_map[String(k)] = String(cm[k])
	# A save written before the scrolls had titles has no map, and leaving it empty
	# is exactly right: ScrollSystem.ensure_names deals one on the next read, and
	# an older run picks up labels rather than breaking.
	GameState.scroll_name_map = {}
	var nm: Dictionary = data.get("scroll_name_map", {})
	for k in nm.keys():
		GameState.scroll_name_map[String(k)] = String(nm[k])
	var pident: Array[StringName] = []
	for s2 in data.get("identified_pill_types", []):
		pident.append(StringName(s2))
	GameState.identified_pill_types = pident
	GameState.pill_color_map = {}
	var pm: Dictionary = data.get("pill_color_map", {})
	for k in pm.keys():
		GameState.pill_color_map[String(k)] = String(pm[k])
	var wident: Array[StringName] = []
	for s3 in data.get("identified_wand_types", []):
		wident.append(StringName(s3))
	GameState.identified_wand_types = wident
	# A save written before wands existed has no map, and leaving it empty is right:
	# WandSystem.ensure_materials deals one the first time a wand is looked at, so an
	# older run picks the alphabet up rather than breaking on it.
	GameState.wand_material_map = {}
	var wm: Dictionary = data.get("wand_material_map", {})
	for k in wm.keys():
		GameState.wand_material_map[String(k)] = String(wm[k])
	GameState.loot_used_memory.clear()
	for e in data.get("loot_used_memory", []):
		if e is Dictionary:
			GameState.loot_used_memory.append((e as Dictionary).duplicate(true))
	GameState.loot["key"] = int(data.get("loot_keys", 0))
	GameState.pending_chests = int(data.get("pending_chests", 0))
	GameState.pending_chest_choices.clear()
	for n in data.get("pending_chest_choices", []):
		GameState.pending_chest_choices.append(int(n))
	GameState.pending_chest_pools.clear()
	for pool in data.get("pending_chest_pools", []):
		GameState.pending_chest_pools.append(String(pool))
	GameState.masked_characters.clear()
	for id in data.get("masked_characters", []):
		GameState.masked_characters.append(StringName(String(id)))
	GameState.pending_masks = int(data.get("pending_masks", 0))
	GameState.games_beaten_since_camp.clear()
	for id in data.get("games_beaten_since_camp", []):
		GameState.games_beaten_since_camp.append(StringName(String(id)))
	var deal = data.get("camp_deal", [])
	GameState.camp_deal = (deal as Array).duplicate(true) if deal is Array else []
	var mark = data.get("session_mark", {})
	GameState.session_mark = (mark as Dictionary).duplicate() if mark is Dictionary else {}
	GameState.destroyed_loot.clear()
	for e in data.get("destroyed_loot", []):
		if e is Dictionary:
			GameState.destroyed_loot.append((e as Dictionary).duplicate(true))
	GameState.nightmare_copies.clear()
	for e in data.get("nightmare_copies", []):
		if e is Dictionary:
			GameState.nightmare_copies.append((e as Dictionary).duplicate(true))
	GameState.pending_curses.clear()
	for e in data.get("pending_curses", []):
		if e is Dictionary:
			GameState.pending_curses.append((e as Dictionary).duplicate(true))
	GameState.smelted_loot.clear()
	for e in data.get("smelted_loot", []):
		if e is Dictionary:
			GameState.smelted_loot.append((e as Dictionary).duplicate(true))
	GameState.total_combats_completed = int(data.get("total_combats_completed", 0))
	GameState.phase = GameState.Phase.OVERWORLD
	# BEFORE the loop and the view: this rebuilds the run graph (RunGraph's
	# adjacency cache is the map), and everything restored after it — the position,
	# the offering, the route — is read against that map.
	RunConfig.restore(data.get("run_config", {}))
	# The games-first enemy stack, destroyed games and attempt tracker. Order-free
	# against the GameState half above: the loop reads GameState.shields when it
	# RESOLVES a game, never while restoring itself.
	GameLoop2.restore(data.get("loop", {}))
	# A save written before the clock existed has no "timer" key, and restores as
	# a run with no recorded time rather than as an error (see RunTimer.restore).
	RunTimer.restore(data.get("timer", {}))
	GameState.emit_signal("hp_changed", GameState.hp, GameState.max_hp)
	GameState.emit_signal("gold_changed", GameState.gold)
	GameState.emit_signal("stats_changed")
	GameState.emit_signal("deck_changed")
	GameState.emit_signal("inventory_changed")
	GameState.emit_signal("current_game_changed", GameState.current_game_id)
	# The overworld's own view. A live overworld takes it now (an in-run reload);
	# otherwise it waits for the next one to boot, which is how the menu's Continue
	# hands a run to a freshly-loaded Overworld2 scene.
	var view: Dictionary = data.get("overworld", {})
	var ow = GameState.overworld_scene
	if ow != null and is_instance_valid(ow) and ow.has_method("resume_run"):
		pending_view_state = {}
		_resume_pending = false
		ow.resume_run(view)
	else:
		pending_view_state = view
		_resume_pending = true

func _read(slot: int) -> Dictionary:
	return _read_path(slot_path(slot))

func delete_slot(slot: int) -> void:
	if has_save(slot):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(slot_path(slot)))

# ---------------------------------------------------------------------------
# Named saves — used by the HTML-parity Continue list. The on-disk
# filename is a sanitized version of the display name; the original
# display name is stored inside the payload (`save_name`) so list_named()
# can render it as the player typed it.
# ---------------------------------------------------------------------------

func _sanitize_save_name(save_name: String) -> String:
	var s := save_name.strip_edges().to_lower()
	var out := ""
	for i in s.length():
		var c := s[i]
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
		elif c == " " or c == "-" or c == "_":
			out += "_"
	if out == "":
		out = "save"
	return out

func named_save_path(save_name: String) -> String:
	return named_save_dir() + _sanitize_save_name(save_name) + ".json"

func save_named(save_name: String) -> bool:
	GameState.save_name = save_name
	return _write_save(named_save_path(save_name))

func load_named(save_name: String) -> bool:
	var data := _read_path(named_save_path(save_name))
	if data.is_empty():
		return false
	_apply_save_data(data)
	return true

func delete_named(save_name: String) -> void:
	var path := named_save_path(save_name)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

# Returns a sorted-by-recency list of {name, character_id, current_game,
# hp, gold, games_beaten, saved_at}. Empty list if no named saves yet.
func list_named() -> Array:
	var out: Array = []
	var dir := DirAccess.open(named_save_dir())
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json"):
			var data := _read_path(named_save_dir() + fname)
			if not data.is_empty():
				out.append(_summary(data, String(data.get("save_name", fname.get_basename()))))
		fname = dir.get_next()
	out.sort_custom(func(a, b): return int(a["saved_at"]) > int(b["saved_at"]))
	return out

func clear_all_saves() -> void:
	for i in range(NUM_SLOTS):
		delete_slot(i)
	var dir := DirAccess.open(named_save_dir())
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(named_save_dir() + fname))
		fname = dir.get_next()

func _read_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK:
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		return {}
	return json.data

# ---------------------------------------------------------------------------

func _stringnames_to_strings(arr: Array) -> Array:
	var out: Array = []
	for s in arr:
		out.append(String(s))
	return out

func _strings_to_stringnames(arr: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for s in arr:
		out.append(StringName(s))
	return out

func _item_ids(inv: Array) -> Array:
	var out: Array = []
	for it in inv:
		if it is ItemData:
			out.append(String(it.id))
	return out

# Resolve a saved item id against the 2.0 pool (the run's item economy).
func _lookup_item(id: StringName) -> ItemData:
	return Data.get_item2(id)

func _resolve_items(ids: Array) -> Array:
	# Legacy id-list path. Each entry becomes a fresh duplicate at
	# upgrade_level 0 so the per-slot contract still holds when loading
	# pre-upgrade saves.
	var out: Array = []
	for s in ids:
		var it: ItemData = _lookup_item(StringName(s))
		if it != null:
			out.append(it.duplicate(true))
	return out

func _serialize_inventory(inv: Array) -> Array:
	# Per-slot save: {id, upgrade_level, instance_id, weapon_level}.
	# instance_id is the pairing key for CardInstance.source_weapon_id;
	# both must round-trip together for weapon coupling to survive load.
	var out: Array = []
	for it in inv:
		if it is ItemData:
			out.append({
				"id": String(it.id),
				"upgrade_level": it.upgrade_level,
				"instance_id": it.instance_id,
				"weapon_level": it.weapon_level,
				"current_charge": it.current_charge,
				"counter_value": it.counter_value,
			})
			var claims: Dictionary = GameState.relic_claims(it)
			if not claims.is_empty():
				out[-1]["once_game"] = claims.duplicate()
	return out

func _resolve_inventory(entries: Array) -> Array:
	var out: Array = []
	for e in entries:
		if not (e is Dictionary):
			continue
		var tpl: ItemData = _lookup_item(StringName(e.get("id", "")))
		if tpl == null:
			continue
		var inst: ItemData = tpl.duplicate(true)
		inst.upgrade_level = int(e.get("upgrade_level", 0))
		inst.instance_id = int(e.get("instance_id", 0))
		inst.weapon_level = int(e.get("weapon_level", 1))
		# Charged actives: restore the bar (default to full for legacy saves).
		if inst.is_charged():
			inst.current_charge = int(e.get("current_charge",
				inst.max_charge() if inst.starts_charged else 0))
		# Incremental relics: the per-slot tally toward the next payout (Charm of
		# the Vampire's third body). Absent in a save written before it existed,
		# which reads as a fresh count — the same place a newly-taken copy starts.
		if inst.is_incremental():
			inst.counter_value = maxi(0, int(e.get("counter_value", 0)))
		# Once-a-game claims (Permafrost), so a reload cannot pay one twice.
		var claims = e.get("once_game", {})
		if claims is Dictionary:
			GameState.set_relic_claims(inst, claims.duplicate())
		out.append(inst)
	return out
