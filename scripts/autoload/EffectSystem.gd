extends Node

# Centralized dispatch for structured item effects (post games-first cut, §11).
# The simulated-combat effect handlers (dmg / block / status / draw / energy /
# card manipulation) are gone with the combat scenes; what remains is the
# SCENE-LESS handler set the games-first item layer uses — the effects that fire
# on game_beaten / item_acquired / item_used and mutate the run state directly
# (docs/games-first-redesign.md §8.1).
#
# An effect is a Dictionary like { "type": "gain_hp", "value": 1 }, applied via
#   EffectSystem.apply(effect, ctx)   /   EffectSystem.apply_all(effects, ctx)
# `ctx` carries { source, target, scene, card } but the surviving handlers are
# scene-less, so those are effectively unused. Unknown effect types (e.g. a
# legacy combat handler on a 1.0 item surfaced in a 2.0 run) warn and no-op
# rather than crash.

var _handlers: Dictionary = {}  # type: String -> Callable
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _ready() -> void:
	# SEEDED OUT OF THE GLOBAL STREAM, NOT OFF THE CLOCK. `randomize()` reads the
	# system time, which would leave this generator the one part of a seeded run
	# that a seed could not reproduce. Drawing its seed with `randi()` instead
	# makes it a branch of whatever stream is running: unseeded at boot (the global
	# stream is clock-seeded then, so this is as random as it ever was), and fixed
	# to the run the moment `GameState.reset_run` seeds the global stream and the
	# systems are re-seeded behind it.
	_rng.seed = randi()
	_register_defaults()

# Put this system's private stream back on the run's seed. Called by
# GameState.reset_run through `GameState.reseed_run_streams` — a generator made at
# boot has a boot-time seed, and a run started afterwards needs it on the run's.
func reseed(from: int) -> void:
	_rng.seed = from

func register(effect_type: String, handler: Callable) -> void:
	_handlers[effect_type] = handler

func apply(effect: Dictionary, ctx: Dictionary) -> void:
	var t: String = effect.get("type", "")
	if t == "":
		push_warning("EffectSystem.apply: missing type in effect %s" % effect)
		return
	var h: Callable = _handlers.get(t, Callable())
	if not h.is_valid():
		# A legacy combat effect type on a 1.0 item shown in a 2.0 run — no combat
		# scene to act on, so it silently no-ops.
		return
	h.call(effect, ctx)
	# Opt-in player-facing notification, authored as a `notify` field on the
	# effect dict (on the INNER effect for a chance-wrapped proc).
	if effect.has("notify"):
		Notifications.notify(String(effect["notify"]), Color(0.6, 1.0, 0.7))

func apply_all(effects: Array, ctx: Dictionary) -> void:
	for e in effects:
		apply(e, ctx)

# Resolves an effect amount that may be dynamic: when `from_key` is present its
# value names a live tally and the amount is that count times `mult_key`
# (default 1); otherwise the static `base_key` is used.
func _dyn_amount(effect: Dictionary, base_key: String, from_key: String, mult_key: String) -> int:
	if effect.has(from_key):
		return _dynamic_count(String(effect[from_key])) * int(effect.get(mult_key, 1))
	return int(effect.get(base_key, 0))

# Live count for a dynamic effect source. "curses" = the curse cards in the pack
# right now (docs/loot-passives.md §18).
func _dynamic_count(source: String) -> int:
	match source:
		"curses":
			return GameState.curse_count()
	push_warning("EffectSystem: unknown dynamic count source '%s'" % source)
	return 0

# ---------------------------------------------------------------------------
# Scene-less handlers (games-first item layer)
# ---------------------------------------------------------------------------

func _register_defaults() -> void:
	register("gain_hp", _h_gain_hp)
	register("gain_max_hp", _h_gain_max_hp)
	register("gain_empty_max_hp", _h_gain_empty_max_hp)
	register("gain_stat", _h_gain_stat)
	register("gain_gold", _h_gain_gold)
	register("gain_chest", _h_gain_chest)
	register("chest_reward", _h_chest_reward)
	register("lose_hp", _h_lose_hp)
	register("take_damage", _h_take_damage)
	register("lose_max_hp", _h_lose_max_hp)
	register("lose_stat", _h_lose_stat)
	register("lose_gold", _h_lose_gold)
	register("heal_full", _h_heal_full)
	register("gain_scroll", _h_gain_scroll)
	register("gain_pill", _h_gain_pill)
	register("gain_potion", _h_gain_potion)
	register("gain_loot", _h_gain_loot)
	register("drop_loot", _h_drop_loot)
	register("none", _h_none)
	register("if_hp", _h_if_hp)
	register("chance", _h_chance)
	register("one_of", _h_one_of)
	register("counter", _h_counter)
	register("forge", _h_forge)
	register("reroll_enemies", _h_reroll_enemies)
	register("teleport_type", _h_teleport_type)
	register("obtain_item", _h_obtain_item)
	register("random_item_choice", _h_random_item_choice)
	register("mask_choice", _h_mask_choice)
	register("apply_status", _h_apply_status)
	register("apply_tile", _h_apply_tile)
	register("apply_unit", _h_apply_unit)
	register("gain_item", _h_gain_item)
	register("lose_item", _h_lose_item)
	register("remove_enemy", _h_remove_enemy)
	register("lift_curses", _h_lift_curses)
	register("note_for_yourself", _h_note_for_yourself)
	register("upgrade_loot", _h_upgrade_loot)
	register("gain_item_per_rarity", _h_gain_item_per_rarity)
	register("add_curse", _h_add_curse)
	register("spawn_enemy", _h_spawn_enemy)
	register("spawn_boss", _h_spawn_boss)
	register("trade_relic", _h_trade_relic)
	register("gain_random_item", _h_gain_random_item)
	register("lose_potion", _h_lose_potion)
	register("lose_card", _h_lose_card)
	register("lose_relic", _h_lose_relic)
	# Objects (docs/object-sheet-authoring.md).
	register("gain_pickups", _h_gain_pickups)
	register("gain_item_of", _h_gain_item_of)
	register("donate_gold", _h_donate_gold)
	register("bank_payout", _h_bank_payout)
	register("jam_object", _h_jam_object)
	register("destroy_object", _h_destroy_object)
	register("spawn_object", _h_spawn_object)
	register("enter_deal_room", _h_enter_deal_room)
	register("spend_bomb", _h_spend_bomb)
	# The loot-passive verbs (docs/loot-passives.md §3).
	register("gain_card", _h_gain_card)
	register("bump", _h_bump)
	register("charge_random", _h_charge_random)
	register("drop_copy", _h_drop_copy)
	# Potion Belt's two payouts (docs/loot-passives.md §6).
	register("gain_random_buff", _h_gain_random_buff)
	register("remove_random_debuff", _h_remove_random_debuff)
	register("gain_top_buff", _h_gain_top_buff)
	register("break_into", _h_break_into)
	register("remove_self", _h_remove_self)
	register("place_in_row", _h_place_in_row)
	register("lose_hp_per_loot", _h_lose_hp_per_loot)
	register("smelt", _h_smelt)

# Scene-less heal straight to the run HP pool. Caps at max_hp via change_hp.
func _h_gain_hp(effect: Dictionary, _ctx: Dictionary) -> void:
	var v: int = int(effect.get("value", 0))
	if v != 0:
		GameState.change_hp(v)

# Permanent Max Health bump, and the Health to fill it: "+2 Max Health" hands you
# a container that arrives FULL, which is what the phrase means to anyone who has
# played one of the games this one is a graph of. The heal is the size of the
# bump that actually landed, not the size asked for — Handcuffs' max_hp_cap can
# swallow part of a raise, and healing the requested amount there would hand out
# Health the cap just refused to make room for.
func _h_gain_max_hp(effect: Dictionary, _ctx: Dictionary) -> void:
	var v: int = GameState.max_hp_gain(int(effect.get("value", 0)))
	if v == 0:
		return
	var before: int = GameState.max_hp
	GameState.set_max_hp(before + v, false)
	var landed: int = GameState.max_hp - before
	if landed > 0:
		# Tagged as the CONTAINER'S fill rather than a heal, which is what keeps
		# Rejuvenation Rack off it — see GameState.HEALTH_SOURCE_MAX_HP_FILL.
		GameState.change_hp(landed, GameState.HEALTH_SOURCE_MAX_HP_FILL)

# The other half of the split: the container WITHOUT the Health in it. Authored
# as `gain_empty_max_hp` so an item that wants the bare cap says so out loud,
# rather than the heal being a thing every other author has to remember to add.
func _h_gain_empty_max_hp(effect: Dictionary, _ctx: Dictionary) -> void:
	var v: int = GameState.max_hp_gain(int(effect.get("value", 0)))
	if v != 0:
		GameState.set_max_hp(GameState.max_hp + v, false)

# Permanent run-scope stat/verb grant (Anchor +1 Shield, a level-up's +1 Dash, …).
# Routes ability verbs (bash/transmute/scramble/block/…) to their backing field.
func _h_gain_stat(effect: Dictionary, ctx: Dictionary) -> void:
	var stat: String = String(effect.get("stat", ""))
	var value: int = int(effect.get("value", 0))
	# Sized by the run, as gain_gold is (`per=N of=<what>`). One `of` is not a stat:
	# `unidentified_in_bag` is the unidentified pieces in the BAG firing this
	# (Holdall, docs/loot-passives.md §6) — `ctx.loot_bag`, set by the runner.
	#
	# The count rides to grant_run_stat as `times` rather than being multiplied in
	# here, so Dexterity grows each UNIT — Brick's "+1 Temporary Shield for each
	# adjacent Structure" is +1+X per Structure, the number its text then shows.
	var times: int = 1
	if effect.has("per"):
		var per: int = maxi(1, int(effect["per"]))
		var of: String = String(effect.get("of", ""))
		var have: int = 0
		if of == "unidentified_in_bag":
			have = GameState.unidentified_in_bag(int(ctx.get("loot_bag", -1)))
		elif LootPassives.STRUCTURE_COUNTS.has(of):
			# The structures around the piece firing (Brick, Brick Wall, Roof — §21).
			have = LootPassives.structures_counted(ctx.get("loot_entry"), of).size()
		else:
			have = int(GameState.get(of))
		@warning_ignore("integer_division")
		times = have / per
	if stat == "" or value == 0 or times <= 0:
		return
	GameState.grant_run_stat(stat, value, times)

# --- the cost half of the vocabulary (docs/event-sheet-authoring.md §5) ------
# Events charge for things, so every grant above has a mirror here rather than a
# second code path with its own rounding.

# Max Health down. Floors at 0: a Max Health of 0 is a run that lives on its
# Shields, and ends when they are gone (GameState.out_of_health).
#
# Losing the cap does NOT cost Health: the mirror of `gain_max_hp` is deliberately
# not symmetrical, because a full container is a gift and an emptied one is a
# second punishment on top of the one the event already charged. set_max_hp only
# clamps, so Health moves solely when it no longer FITS — 20/30 losing 5 is
# 20/25, while 30/30 losing 5 is 25/25 and there is nowhere else for it to go.
func _h_lose_max_hp(effect: Dictionary, _ctx: Dictionary) -> void:
	var v: int = int(effect.get("value", 0))
	if v != 0:
		GameState.set_max_hp(maxi(0, GameState.max_hp - v), false)

func _h_lose_stat(effect: Dictionary, _ctx: Dictionary) -> void:
	var stat: String = String(effect.get("stat", ""))
	var value: int = int(effect.get("value", 0))
	if stat == "" or value == 0:
		return
	GameState.grant_run_stat(stat, -value)

# `lose_gold all` empties the purse. The price names a POOL rather than a number,
# which is the whole point of it — an event can charge everything you are carrying
# without the sheet knowing how much that is, and the trade stays honest whether
# the player walked in with 3 gold or 30.
func _h_lose_gold(effect: Dictionary, _ctx: Dictionary) -> void:
	if bool(effect.get("all", false)):
		GameState.set_gold(mini(0, GameState.gold))   # a debt is not "all you have"
		return
	var v: int = int(effect.get("value", 0))
	if v != 0:
		GameState.change_gold(-v)

func _h_heal_full(_effect: Dictionary, _ctx: Dictionary) -> void:
	GameState.set_hp(GameState.max_hp)

# LOOT is a category, not a synonym for scroll — and since pills arrived (§4.3)
# the difference is real: `gain_scroll`, `gain_pill` and `gain_potion` name a
# kind, `gain_loot` is the kind-BLIND grant that rolls per unit. That last one is what beating
# a game pays, and it is why the widening this comment promised is a rolled coin
# rather than a rename.
func _h_gain_scroll(effect: Dictionary, _ctx: Dictionary) -> void:
	_grant_loot("scroll", int(effect.get("value", 1)))

func _h_gain_pill(effect: Dictionary, _ctx: Dictionary) -> void:
	_grant_loot("pill", int(effect.get("value", 1)))

func _h_gain_potion(effect: Dictionary, _ctx: Dictionary) -> void:
	_grant_loot("potion", int(effect.get("value", 1)))

func _h_gain_loot(effect: Dictionary, _ctx: Dictionary) -> void:
	_grant_loot("loot", int(effect.get("value", 1)))

# A named card (Deck of Cards) — the card arm of the three named grants above.
func _h_gain_card(effect: Dictionary, _ctx: Dictionary) -> void:
	_grant_loot("card", int(effect.get("value", 1)))

# `drop_loot N` — N pieces rolled and PUT ON THE BATTLEFIELD FLOOR, not into the
# pack (Fanny Pack: "50% chance to spawn 1 random loot on the grid when losing
# health"). Its sibling `gain_loot` hands the piece over; this one leaves it lying
# on a square, which the player has to reach and pick up before the report sweeps
# the floor (§18) — the same terms every drop a defeated body leaves is on.
#
# THAT DIFFERENCE IS THE ITEM. A relic that paid loot straight into the pack every
# time you were hit would be a flat income; one that puts it on the ground turns
# being hit into a reason to walk somewhere, and a board too full to hold it pays
# nothing (`drop_loot_anywhere` answers OFF_FIELD, and this quietly drops it).
func _h_drop_loot(effect: Dictionary, _ctx: Dictionary) -> void:
	for _i in maxi(0, int(effect.get("value", 1))):
		GameLoop2.drop_loot_anywhere(GameState.roll_loot_entry("loot"))

# A grant of loot ASKS when there is a screen to ask on (§4.3). Mom's Coin Purse
# is four pills at once, and Sacred Bark doubles what a grant pays: pushed straight
# into the pack, that fills the nine-piece cap without a word and silently throws
# away whatever does not fit — which is the one thing the cap exists to make into a
# decision. `offer_loot` rolls the pieces and hands them to whoever is listening,
# falling back to the direct grant when nobody is (headless runs, PlaySession2, the
# tests), so this stays a pure state change wherever there is no UI.
#
# A NEGATIVE grant is a loss, not an offer — nobody is asked which pills to be
# robbed of — so it goes straight through as it always did.
func _grant_loot(kind: String, n: int) -> void:
	if n > 0:
		GameState.offer_loot(kind, n)
	elif n < 0:
		GameState.add_loot(kind, n)

# An authored no-op, so "this choice does nothing" is a thing the sheet can say
# rather than a blank cell that reads as unfinished.
func _h_none(_effect: Dictionary, _ctx: Dictionary) -> void:
	pass

# A payout can be SIZED by the run (docs/loot-passives.md §3):
#   per=N of=<stat>  -> value for every N of the stat, rounded down (To the Moon:
#                       +1 per 5 Gold held — read BEFORE this payout lands)
#   plus_counter     -> value + the counter on the piece whose passive this is
#                       (Rocket's payout, grown by `bump`)
func _h_gain_gold(effect: Dictionary, ctx: Dictionary) -> void:
	var v: int = int(effect.get("value", 0))
	if effect.has("per"):
		var per: int = maxi(1, int(effect["per"]))
		@warning_ignore("integer_division")
		# Interest is on what you HAVE: a purse in debt (Credit Card) earns none.
		v *= maxi(0, int(GameState.get(String(effect.get("of", "gold"))))) / per
	if bool(effect.get("plus_counter", false)):
		var src = ctx.get("loot_source")
		if src is Dictionary:
			v += int(src.get("counter", 0))
	if v != 0:
		GameState.change_gold(v)

# Grants N chests (item rewards, §8.2), banked in GameState for the RewardScreen.
func _h_gain_chest(effect: Dictionary, _ctx: Dictionary) -> void:
	var n: int = _dyn_amount(effect, "value", "value_from", "value_mult")
	if not effect.has("value") and not effect.has("value_from"):
		n = 1
	# `choices` is the SIZE — small 1, medium 2, large 3, huge 5 — and dropping it
	# was why a "small chest" offered two items: grant_chest's 0 means "take the
	# reward screen's own default", which is BASE_ITEM_CHOICES plus Discovery.
	# A sized chest has to carry its size all the way to the screen.
	GameState.grant_chest(n, int(effect.get("choices", 0)))

# A [chest reward] (§8.2): `value` chest POINTS spent on the size ladder rather
# than a count of identically-sized chests. Data owns the equation — 3 points is
# one Large, 6 is a Huge and a Medium — and the chests it names are banked in ONE
# grant, so a reward the player was promised as a single line arrives as a single
# line rather than as one toast per chest.
func _h_chest_reward(effect: Dictionary, _ctx: Dictionary) -> void:
	var points: int = _dyn_amount(effect, "value", "value_from", "value_mult")
	if not effect.has("value") and not effect.has("value_from"):
		points = 1
	GameState.grant_chests(Data.chest_reward_sizes(points))

# Applies a STATUS (§13) — the hook a location, item, or scroll uses to reach into
# the run's goals without knowing anything about them. `target` picks the SIDE the
# status acts through, and what that side does is the sheet's business, not this
# handler's:
#   player                  -> the status's On Player side (Vajra's +1 Strength)
#   current | all | random  -> its On Enemy side, via GameLoop2's targeting
# Defaults to the player, since that is the side a pickup usually lands on.
func _h_apply_status(effect: Dictionary, ctx: Dictionary) -> void:
	var status_id := StringName(String(effect.get("status", "")))
	if status_id == &"":
		return
	var stacks: int = int(effect.get("value", 1))
	if stacks == 0:
		return
	# HOW LONG FOR (docs/potions-design.md §5.1). 0 is permanent, which is what
	# every apply_status written before potions meant and still means; a positive
	# `games` lands the stacks in the timed layer instead. It rides through here
	# rather than through a second path, because a second path for a borrowed stack
	# is the mistake that layer was built early to prevent — both sides of the
	# board already take it (GameState.apply_status / GameLoop2.apply_status_to)
	# and this was the one caller that dropped it on the floor.
	var games: int = int(effect.get("games", 0))
	var target: String = String(effect.get("target", "player")).to_lower()
	if target == "player" or target == "self":
		GameState.apply_status(status_id, stacks, games)
		return
	# `target=enemy` is the sheet asking for a body to be POINTED AT rather than
	# named by a rule (Staff of Flame). The instance rides `ctx.target`, put there
	# by whoever did the aiming — GameState.use_item passes it through — so a
	# firing with nobody picked lands on nothing rather than falling through to
	# "current" and burning whatever happens to be standing closest.
	# On an enemy it is the PLAYER'S doing — an item fired it (The Necronomicon,
	# Ceremonial Dagger) — so Strength on you adds to a stun (GameLoop2.player_stun).
	stacks = GameLoop2.player_stun(status_id, stacks)
	if target == "enemy":
		var aimed: Variant = ctx.get("target")
		if not (aimed is int) or int(aimed) <= 0:
			push_warning("EffectSystem.apply_status: target=enemy fired with no body aimed")
			return
		GameLoop2.apply_status_to(int(aimed), status_id, stacks, games)
		return
	var hit: int = GameLoop2.apply_enemy_status(status_id, stacks, target, games)
	# A chest opens over the board (the haul screen, the pack), so what its hook did
	# to a body out of sight is said in the toast.
	var hook = ctx.get("hook")
	if hit > 0 and hook is Dictionary and hook.has("chest"):
		_did(ctx, "%d %s on a random enemy" % [stacks, Data.get_status(status_id).display_name]
			if target == "random" else "%d %s" % [stacks, Data.get_status(status_id).display_name])

# TILE EFFECTS AND UNITS (§17) — the two ways an item or a scroll reaches the
# GROUND rather than a body. Both take the same target vocabulary, and the split
# in it is the same one `apply_status` has: a word that names a RULE (`front`,
# `all`, `back`, `random_empty`) resolves itself, while `tile` is the sheet asking
# for a cell to be POINTED AT, with the pick riding `ctx.target` exactly as an
# aimed body does. A firing with nothing picked lays nothing rather than falling
# through to a rule and covering ground the player never chose.
func _h_apply_tile(effect: Dictionary, ctx: Dictionary) -> void:
	var tile_id := StringName(String(effect.get("tile", "")))
	if tile_id == &"":
		return
	for cell in _effect_cells(effect, ctx, "apply_tile"):
		GameLoop2.apply_tile(cell, tile_id)

func _h_apply_unit(effect: Dictionary, ctx: Dictionary) -> void:
	var unit_id := StringName(String(effect.get("unit", "")))
	if unit_id == &"":
		return
	for cell in _effect_cells(effect, ctx, "apply_unit"):
		GameLoop2.apply_unit(cell, unit_id)

# Which cells a ground effect covers. Shared by the two handlers above so a target
# word cannot mean one thing for a tile and another for a unit.
func _effect_cells(effect: Dictionary, ctx: Dictionary, what: String) -> Array:
	var target: String = String(effect.get("target", "tile")).to_lower()
	if target == "tile" or target == "cell":
		var aimed: Variant = ctx.get("target")
		if not (aimed is Vector2i):
			push_warning("EffectSystem.%s: target=tile fired with no cell aimed" % what)
			return []
		# The reach the sheet authored (Red Candle's `cols=2-3`) is enforced HERE
		# as well as in the board's aiming highlight, so a cell that arrived some
		# other way — a test, DevTools, a future keyboard target — obeys the same
		# fence the mouse does.
		var cell: Vector2i = aimed
		var lo: int = int(effect.get("col_min", 0))
		var hi: int = int(effect.get("col_max", 0))
		if lo > 0 and (cell.x < lo or cell.x > hi):
			push_warning("EffectSystem.%s: column %d is outside the authored %d-%d"
				% [what, cell.x, lo, hi])
			return []
		return [cell]
	if target == "random_empty":
		var free: Vector2i = GameLoop2.random_empty_cell()
		# A board with nothing free lays nothing. Landmines quietly skipping a game
		# where every cell is occupied is the honest outcome — there is no ground
		# for a mine to be on.
		return [free] if free.x <= GameLoop2.grid_cols() else []
	return GameLoop2.target_cells(target)

# A NAMED item, handed straight over (the Golden Idol event's `gain_item
# golden_idol`). The counterpart to the random draws above: an authored reward
# whose whole point is which item it is.
func _h_gain_item(effect: Dictionary, _ctx: Dictionary) -> void:
	var template: ItemData = Data.get_item2(StringName(String(effect.get("item", ""))))
	if template == null:
		push_warning("EffectSystem.gain_item: no items2.0 item '%s'" % effect.get("item", ""))
		return
	GameState.add_item(template)

# `gain_item`'s other half: the NAMED relic leaves the shelf (the Forgotten Altar
# takes the Golden Idol). The first copy carried; none carried is nothing done,
# which the event's `needs item` gate keeps off the screen anyway.
func _h_lose_item(effect: Dictionary, _ctx: Dictionary) -> void:
	var id := StringName(String(effect.get("item", "")))
	for item in GameState.inventory:
		if item is ItemData and item.id == id:
			GameState.remove_item(item)
			return

# LIFT EVERY CURSE (the Divine Fountain's Drink): Scroll of Remove Curse's `all`,
# through the same door (ScrollSystem.lift_every_curse) — Destroyable curse cards
# leave, cursed weapons lose their curse, Eternal curses stay.
func _h_lift_curses(_effect: Dictionary, ctx: Dictionary) -> void:
	var line: String = ScrollSystem.lift_every_curse()
	GameLog.add(line, UITheme.ACCENT)
	_did(ctx, line.trim_suffix("."))

# A NOTE FOR YOURSELF (Slay the Spire's event; GameStats.note_card): take the card
# an earlier run left behind the brick — Iron Wave the first time — and leave one
# of yours for the next run. The card left is the one the player PICKED in the
# pack (`ctx.note_chosen`, EventModal2 runs the pick); with none chosen (a test,
# a press with no page) one is rolled. Only a card that may leave the pack can be
# left (no curse, nothing pinned). With none, the note is not touched at all:
# Spire's Take and Give is a trade, and a take with no give is not one.
#
# The card left goes first, so the one taken has its cell to land in. It comes
# as it was left, upgrade and all, and is NOT rolled again for Retro Bat: it was
# found once already.
func _h_note_for_yourself(_effect: Dictionary, ctx: Dictionary) -> void:
	var pool: Array = note_candidates()
	if pool.is_empty():
		return
	var left: Dictionary = {}
	for c in ctx.get("note_chosen", []):
		if pool.any(func(p): return is_same(p, c)):
			left = c
			break
	if left.is_empty():
		left = pool[_rng.randi_range(0, pool.size() - 1)]
	var found: Dictionary = GameStats.note_card_entry()
	var left_name: String = LootSystem.display_name(left)
	GameState.remove_loot_at(GameState.loot_index_of(left))
	GameStats.store_note_card(left)
	GameState.offer_loot_entries([found])
	var line: String = "Took %s from the note, left %s for next time" \
		% [LootSystem.display_name(found), left_name]
	GameLog.add(line + ".", UITheme.ACCENT)
	_did(ctx, line)

# The cards A Note For Yourself could be left: every carried card that may leave
# the pack. What its pick lights and what its `cards` gate counts.
func note_candidates() -> Array:
	return GameState.loot_cards().filter(func(e): return GameState.can_leave_pack(e))

# REMOVE N NON-BOSS ENEMIES (the Old Beggar's purification): each simply stops
# following — `GameLoop2.despawn`, so NO defeat, no gold, no drop, no
# `enemy_killed` (the owner, 15 Nov 2026), and its goal leaves the checklist with
# it. `mode` `pick`: the player chose them on the board, and they come in
# `ctx.remove_chosen` (EventModal2 runs the pick); with none chosen (a test, a
# press with no board) it rolls. `random` always rolls. A boss is never taken.
func _h_remove_enemy(effect: Dictionary, ctx: Dictionary) -> void:
	var count: int = maxi(1, int(effect.get("value", 1)))
	var pool: Array = GameLoop2.non_boss_instances()
	var targets: Array = []
	if String(effect.get("mode", "pick")) == "pick":
		for c in ctx.get("remove_chosen", []):
			if pool.has(int(c)) and not targets.has(int(c)) and targets.size() < count:
				targets.append(int(c))
	pool = pool.filter(func(i): return not targets.has(i))
	while targets.size() < count and not pool.is_empty():
		targets.append(pool.pop_at(_rng.randi_range(0, pool.size() - 1)))
	for inst in targets:
		var entry: Dictionary = GameLoop2.entry_for(inst)
		var name: String = (entry.get("enemy") as GoalEnemyData).display_name \
			if entry.get("enemy") is GoalEnemyData else "An enemy"
		if GameLoop2.despawn(inst):
			var line: String = "%s stopped following you" % name
			GameLog.add(line + ".", UITheme.ACCENT)
			_did(ctx, line)

# UPGRADE N LOOT (LootUpgrade; docs/loot-passives.md §19): +1 Stun on `value`
# attacks or weapons, each. `mode` says which:
#   pick    the player chose them (the Ominous Forge). The chosen entries come in
#           `ctx.upgrade_chosen`; EventModal2 runs the pick in the pack before it
#           resolves the choice. With nothing chosen (a test, a press with no page
#           to pick on) it falls back to a random one, as the Camp's Study does.
#   random  rolled from what is carried (Warped Tongs).
# `lasts` is `run` or `game` (Warped Tongs' "for the rest of combat"). Nothing
# upgradeable carried is nothing done.
func _h_upgrade_loot(effect: Dictionary, ctx: Dictionary) -> void:
	var count: int = maxi(1, int(effect.get("value", 1)))
	var lasts: String = String(effect.get("lasts", LootUpgrade.LASTS_RUN))
	var targets: Array = []
	if String(effect.get("mode", "pick")) == "pick":
		for c in ctx.get("upgrade_chosen", []):
			if LootUpgrade.can_upgrade(c) and targets.size() < count:
				targets.append(c)
	# `of` narrows what it lands on: Whetstone's attacks, War Paint's skills.
	# DIFFERENT pieces, as Slay the Spire's "2 random Attacks" are two cards: a
	# pool of one is one upgrade, not the same card twice.
	var pool: Array = LootUpgrade.upgradeable_of(String(effect.get("of", ""))).filter(
		func(e): return not targets.any(func(t): return is_same(t, e)))
	while targets.size() < count and not pool.is_empty():
		targets.append(pool.pop_at(_rng.randi_range(0, pool.size() - 1)))
	for entry in targets:
		LootUpgrade.upgrade(entry, 1, lasts)
		var line: String = LootUpgrade.did_line(entry, lasts)
		GameLog.add(line + ".", UITheme.ACCENT)
		_did(ctx, line)

# Calling Bell: `count` items, ONE PER RARITY off the bottom of the ladder —
# Common, then Uncommon, then Rare. Not `count` rolls: a rarity roll is 75%
# Common, so three of them are three Commons most of the time, and the relic is
# supposed to be a boss's payout rather than a handful of change. Prefers what the
# player does not already own, the same preference a shop shelf has.
func _h_gain_item_per_rarity(effect: Dictionary, _ctx: Dictionary) -> void:
	var count: int = clampi(int(effect.get("count", 3)), 1, int(ItemData.Rarity.LEGENDARY) + 1)
	var taken: Dictionary = {}
	for rarity in range(count):
		var bucket: Array = Data.reward_item2_pool_of(rarity)
		# Sacred Orb: the Common slot is rerolled into something that is not one.
		if rarity == ItemData.Rarity.COMMON and GameState.has_low_rarity_reroll():
			bucket = Data.orb_filter(Data.reward_item2_pool())
		if bucket.is_empty():
			continue
		var fresh: Array = bucket.filter(func(it):
			return not taken.has(it.id) and not GameState.has_item(it.id))
		var pick_from: Array = fresh if not fresh.is_empty() else bucket
		var pick: ItemData = Locations.pick(pick_from, _rng)
		taken[pick.id] = true
		GameState.add_item(pick)

# Calling Bell's other half: a CURSE CARD (docs/loot-passives.md §18) from an
# ITEM rather than from an event — Curse of the Bell, which cannot be destroyed,
# is exactly what a Boss relic with a downside should cost. `random` draws one the
# way an event's `add_curse random` does. A curse card is placed on the loot modal
# the page opens for it (GameState.add_curse_card).
func _h_add_curse(effect: Dictionary, _ctx: Dictionary) -> void:
	var cid := StringName(String(effect.get("curse", "")))
	if cid == &"random":
		cid = EventSystem.roll_random_curse()
	if cid != &"":
		GameState.add_curse_card(cid)

# A fresh enemy at the run's current difficulty, put straight onto the following
# stack. Same conjuring the Scroll of Create Monster does (§4.1).
#
# roll_conjured_enemy and not roll_enemy: the difficulty is the whole of what a
# conjured body is priced on, so it is not allowed to widen into the rest of the
# roster the way an offering's roll may.
#
# An optional `tag` narrows the roll to the enemies carrying it — Punch Off's
# robots — so an event can conjure a body that belongs to the scene it just
# described rather than whatever the roster happened to hand over.
func _h_spawn_enemy(effect: Dictionary, _ctx: Dictionary) -> void:
	var tag := StringName(String(effect.get("tag", "")))
	var names: Array = []
	for _i in range(maxi(1, int(effect.get("value", 1)))):
		var enemy: GoalEnemyData = GameLoop2.roll_conjured_enemy(-1, tag)
		if enemy == null:
			break
		GameLoop2.spawn_to_stack(enemy)
		names.append(enemy.display_name)
	if names.is_empty():
		return
	Notifications.notify("%s starts following you." % ", ".join(PackedStringArray(names)),
		UITheme.CURSE)
	GameLog.add("%s joined the stack." % ", ".join(PackedStringArray(names)), UITheme.CURSE)

# Candy Bag's price: a boss of the game in play's type, at the run's tier, walks
# onto the board (GameLoop2.summon_boss — The Emperor's door, CardSystem). An
# UNWANTED effect, so the `10% chance` in front of it is steered down by Luck.
func _h_spawn_boss(_effect: Dictionary, ctx: Dictionary) -> void:
	var boss: GoalEnemyData = GameLoop2.summon_boss()
	if boss == null:
		return
	var line: String = "%s walks onto the board." % boss.display_name
	_did(ctx, line)
	GameLog.add(line, UITheme.DANGER)
	GameLoop2.loop_changed.emit()

# The Relic Trader's swap. The pairing lives on EventSystem, which rolled it when
# the event opened — this handler only names the slot the button belongs to.
func _h_trade_relic(effect: Dictionary, _ctx: Dictionary) -> void:
	EventSystem.resolve_trade(int(effect.get("slot", 1)))


# `gain_random_item N` — N relics off the rollable pool, straight into the pack.
# The sibling of `gain_item` for a payout that names nothing, and NOT a chest:
# Ranwid hands the relic over where he stands, and a chest would put a screen and
# a walk between the gift and the giving.
#
# Prefers what the player does not already own, the same preference a shop shelf
# and the Calling Bell have, and never pays the same relic twice in one call.
# Names what it rolled into `ctx` so the prose can say what appeared ({ITEM}).
func _h_gain_random_item(effect: Dictionary, ctx: Dictionary) -> void:
	var count: int = maxi(1, int(effect.get("value", 1)))
	# What this very choice took off the player, if anything (see _h_lose_relic).
	# Never paid back as a "new" relic: a trade that returns what you traded is not
	# a trade, and it is the shape `prefer what you don't own` falls into the
	# instant the cost is charged before the payout.
	var given := StringName(ctx.get("given_item", &""))
	var names: Array = []
	var ids: Array = []
	for _i in range(count):
		var pool: Array = Data.reward_item2_pool().filter(
			func(it): return not GameState.has_item(it.id) and it.id != given)
		if pool.is_empty():
			pool = Data.reward_item2_pool().filter(func(it): return it.id != given)
		if pool.is_empty():
			break
		# Sacred Orb: no Common while it is owned (Data.orb_filter).
		var pick: ItemData = Locations.pick(Data.orb_filter(pool), _rng)
		GameState.add_item(pick)
		names.append(pick.display_name)
		ids.append(pick.id)
	if names.is_empty():
		return
	ctx["granted_item_name"] = " and ".join(PackedStringArray(names))
	# What THIS effect paid, as ids. The pack's size is not the same claim: a relic
	# paid here can bring more of its own (Ultra Duplicator copies the next one,
	# Calling Bell brings three), so a count of the pack over-reads the payout.
	ctx["granted_item_ids"] = ids


# The two prices paid in KIND. Which potion and which relic was rolled when the
# event opened and is held on EventSystem, so the bottle taken here is the bottle
# the button named — see EventSystem's offering block.
func _h_lose_potion(_effect: Dictionary, _ctx: Dictionary) -> void:
	EventSystem.take_offered_potion()


func _h_lose_card(_effect: Dictionary, _ctx: Dictionary) -> void:
	EventSystem.take_offered_card()


# Written into `ctx` so a payout in the SAME choice cannot hand it straight back.
# Ranwid eats your relic and pays two; without this, one of the two could be the
# relic he just ate, because the moment it leaves the pack it is a relic you do
# not own and so the payout's "prefer what you don't have" rule prefers it.
func _h_lose_relic(_effect: Dictionary, ctx: Dictionary) -> void:
	var eaten: StringName = EventSystem.take_offered_relic()
	if eaten != &"":
		ctx["given_item"] = eaten

# DAMAGE, as against `lose_hp`'s bill: it resolves on the battlefield, so the tries
# absorb it first and the player's own statuses scale it (Burn's "or take 3
# Damage", §13). GameLoop2 owns that arithmetic and is the one place damage reaches
# the player, so this hands off to it rather than reaching for Health itself.
#
# GameLoop2 bills a missed `demand` through the same function directly, with the
# resolve's summary to write into; a `take_damage` authored anywhere else lands
# here and simply has no summary to bill.
func _h_take_damage(effect: Dictionary, ctx: Dictionary) -> void:
	var v: int = int(effect.get("value", 0))
	if v <= 0:
		return
	# Fired from a report's hook (Decay's `game_ending`), the hit goes into that
	# report, so the game's damage and blocks count it like the status bills.
	var hook = ctx.get("hook")
	var res = (hook as Dictionary).get("res") if hook is Dictionary else null
	# Self-inflicted (HEALTH_SOURCE_SELF): a status's own bill goes through
	# GameLoop2's demand path, not here, so nothing landing here is an enemy's or a
	# status's doing — and Batsaac's clean game (DealRooms) must not count it.
	if res is Dictionary:
		GameLoop2.damage_player(v, res, GameState.HEALTH_SOURCE_SELF)
	else:
		GameLoop2.damage_player(v, {}, GameState.HEALTH_SOURCE_SELF)

func _h_lose_hp(effect: Dictionary, _ctx: Dictionary) -> void:
	var v: int = int(effect.get("value", 0))
	if v <= 0:
		return
	if bool(effect.get("non_lethal", false)):
		v = mini(v, maxi(0, GameState.hp - 1))
	GameState.change_hp(-v)

# Conditional on the player's current HP fraction (Meat on the Bone heals when
# at/below 50%). `below: f` -> hp <= max*f; `above: f` -> hp > max*f.
func _h_if_hp(effect: Dictionary, ctx: Dictionary) -> void:
	if GameState.max_hp <= 0:
		return
	var inner: Dictionary = effect.get("effect", {})
	if inner.is_empty():
		return
	var frac: float = float(GameState.hp) / float(GameState.max_hp)
	var ok: bool = true
	if effect.has("below"):
		ok = frac <= float(effect["below"])
	elif effect.has("above"):
		ok = frac > float(effect["above"])
	if ok:
		apply(inner, ctx)

# Rolls once (luck-weighted) and dispatches the inner effect on success.
#
# Which way Luck points is read off the INNER effect: a proc that hands you
# something is one you want to fire, and a proc that jams the machine or takes
# something off you is one Luck should be steering you away from. Reading it
# from the payload rather than authoring a direction per clause keeps the sheet
# free of a field whose right answer is always derivable.
func _h_chance(effect: Dictionary, ctx: Dictionary) -> void:
	var percent: float = float(effect.get("percent", 0.0))
	var inner: Dictionary = effect.get("effect", {})
	if inner.is_empty():
		return
	if not Stats.roll_chance(_rng, percent, favour_of(inner)):
		return
	apply(inner, ctx)


# `one_of A | B | C` — ONE of the listed effects, picked at random each time it
# fires (The Book of Sin). Favour.NONE on WHICH, as with gain_pickups: Gold is not
# a better answer than a Key, it is a different one, so Luck does not get a say.
func _h_one_of(effect: Dictionary, ctx: Dictionary) -> void:
	var options: Array = effect.get("effects", [])
	if options.is_empty():
		return
	var pick = options[_rng.randi_range(0, options.size() - 1)]
	if pick is Dictionary:
		apply(pick, ctx)


# The INCREMENTAL wrapper: "every Nth time this happens, do the thing" (Charm of
# the Vampire's third body). Bumps the owning relic's counter and fires the nested
# `effects` only on the tick that trips it, then rolls the count back to zero.
#
# The count lives on the ITEM (ItemData.counter_value), which the run-scope trigger
# runner hands over as ctx.item — one counter per inventory slot, so two copies each
# count the same body once and each pay out on their own third, and a copy picked up
# mid-run starts at zero. That is the difference from the combat-era `counter`, which
# read a shared GameState tally and needed the tally bumped centrally to stop two
# copies double-counting one event. The counter drawn on the item's art is this
# number (see PackStrip._counter_badge).
#
# Fires nothing without an item to count on — a counter with no owner is a counter
# with no memory, and silently paying out every time would be worse than not firing.
func _h_counter(effect: Dictionary, ctx: Dictionary) -> void:
	var item = ctx.get("item")
	if not (item is ItemData):
		return
	var every: int = maxi(1, int(effect.get("every", 1)))
	var inner: Array = effect.get("effects", [])
	if inner.is_empty():
		return
	item.counter_value = int(item.counter_value) + 1
	if item.counter_value < every:
		GameState.emit_signal("inventory_changed")
		return
	item.counter_value = 0
	var label: String = String(effect.get("label", item.display_name))
	GameLog.add("%s reaches %d — it pays out." % [label, every], Color(0.85, 0.9, 0.7))
	apply_all(inner, ctx)
	GameState.emit_signal("inventory_changed")


# `bump N` — grow the counter on the piece of loot whose passive this is (Rocket:
# +2 payout per boss). A COPY never bumps: a Blueprint beside a Rocket pays what the
# Rocket pays, and letting it also grow the Rocket would make one boss worth two
# steps. The count rides the pack entry, so it survives a save and is drawn on the
# piece's art like a relic's counter.
func _h_bump(effect: Dictionary, ctx: Dictionary) -> void:
	if bool(ctx.get("loot_copy", false)):
		return
	var src = ctx.get("loot_source")
	if not (src is Dictionary):
		return
	var by: int = int(effect.get("value", 1))
	src["counter"] = int(src.get("counter", 0)) + by
	_did(ctx, "payout %+d" % by)
	GameState.emit_signal("inventory_changed")

# `charge_random N` / `charge_random full` — top up ONE relic or wand, picked at
# random from those with room (Charged Penny, Hairpin). The pool is the pill
# `charge` op's (GameState.chargeable_things), filtered to things a charge would
# actually move, so a full D6 cannot eat the whole proc.
func _h_charge_random(effect: Dictionary, ctx: Dictionary) -> void:
	var pool: Array = GameState.chargeable_things().filter(
		func(t): return GameState.charge_thing_room(t) > 0)
	if pool.is_empty():
		return
	var thing = pool[_rng.randi_range(0, pool.size() - 1)]
	var amount: int = GameState.charge_thing_room(thing) if bool(effect.get("full", false)) \
		else maxi(1, int(effect.get("value", 1)))
	if GameState.charge_thing(thing, amount):
		_did(ctx, "%s charged" % GameState.charge_thing_name(thing))
		GameStats.note_effect_charge()

# `gain_random_buff N` — N random Buffs, ONE STACK EACH, every one drawn afresh
# from the statuses the sheet marks Buff (StatusData.kind). "Gain a random buff" is
# one stack of one buff; two of them are two draws, which may land on the same
# status or on two. Permanent, like every apply_status without `games`. Said in the
# toast, because a status is not one of the run resources the trigger report diffs.
func _h_gain_random_buff(effect: Dictionary, ctx: Dictionary) -> void:
	var pool: Array = Data.all_statuses().filter(
		func(sd): return sd is StatusData and (sd as StatusData).is_buff())
	if pool.is_empty():
		return
	for _i in range(maxi(1, int(effect.get("value", 1)))):
		var sd: StatusData = pool[_rng.randi_range(0, pool.size() - 1)]
		if GameState.apply_status(sd.id, 1) > 0:
			_did(ctx, "+1 %s" % sd.display_name)

# `remove_random_debuff N` — N random Debuffs the player is carrying lose ONE STACK
# EACH ("lose a random debuff" is one stack of one debuff, never the whole pile).
# Each stack is its own draw over what is still carried, so a player holding
# Bleed 2 and Poison 1 may lose one of each or both Bleeds. Nothing carried,
# nothing done, and no toast.
func _h_remove_random_debuff(effect: Dictionary, ctx: Dictionary) -> void:
	for _i in range(maxi(1, int(effect.get("value", 1)))):
		var held: Array = []
		# From the catalog rather than `player_statuses`, which holds only the
		# permanent layer: a timed debuff is carried just as surely.
		for sd in Data.all_statuses():
			if sd is StatusData and sd.is_debuff() and GameState.status_stacks(sd.id) > 0:
				held.append(sd)
		if held.is_empty():
			return
		var pick: StatusData = held[_rng.randi_range(0, held.size() - 1)]
		# remove_status takes a borrowed (timed) stack before a permanent one.
		GameState.remove_status(pick.id, 1)
		_did(ctx, "-1 %s" % pick.display_name)

# `gain_top_buff N` — N stacks of the Buff the player carries the MOST of
# (Cupcake). A tie goes to the first in catalog order, so the same pile always
# answers the same way. Carrying no buff at all, it pays nothing — "the one you
# have the most of" names a buff you have.
func _h_gain_top_buff(effect: Dictionary, ctx: Dictionary) -> void:
	var best: StatusData = null
	var most: int = 0
	for sd in Data.all_statuses():
		if not (sd is StatusData and sd.is_buff()):
			continue
		var n: int = GameState.status_stacks(sd.id)
		if n > most:
			most = n
			best = sd
	if best == null:
		return
	var amount: int = maxi(1, int(effect.get("value", 1)))
	if GameState.apply_status(best.id, amount) > most:
		_did(ctx, "+%d %s" % [amount, best.display_name])

# `drop_copy` — a duplicate of the piece the hook was about lands on a random free
# square of the battlefield (Endless Nameless, on `loot_used`). Onto the FLOOR, not
# into the pack: the same terms every other piece the board pays is on, and a full
# pack is no reason for the proc to vanish. A board with no free square pays nothing.
func _h_drop_copy(_effect: Dictionary, ctx: Dictionary) -> void:
	var hook: Dictionary = ctx.get("hook", {})
	var used = hook.get("entry")
	if not (used is Dictionary) or (used as Dictionary).is_empty():
		return
	var copy: Dictionary = (used as Dictionary).duplicate(true)
	copy.erase("pack_slot")
	copy.erase("pack_cells")
	copy.erase("echo_target")
	# A WAND'S DUPLICATE IS THE WAND AS IT NOW STANDS, charges and all — but never
	# an empty one. The zap that set this off may have spent the stick's last charge,
	# and a duplicate of that would be a stick with nothing in it: one charge is the
	# least a copy of a wand you just fired can be.
	if String(copy.get("type", "")) == "wand":
		copy["charges"] = maxi(1, int(copy.get("charges", 0)))
	var cell: Vector2i = GameLoop2.drop_loot_anywhere(copy)
	if cell != GameLoop2.OFF_FIELD:
		_did(ctx, "a copy of %s lands on the board" % LootSystem.display_name(copy))

# `break_into <item_id>` / `break_into random_item` — Isaac's breaking trinkets
# (Bag Lunch -> Lunch, Wish Bone -> a random relic). The piece of loot doing the
# firing LEAVES THE PACK and a relic takes its place on the shelf. A Blueprint
# copying one is the piece that fired, so it is the Blueprint that breaks: the
# rule that it "fires as itself" (docs/loot-passives.md §2) holds for the cost too.
func _h_break_into(effect: Dictionary, ctx: Dictionary) -> void:
	var entry = ctx.get("loot_entry")
	if not (entry is Dictionary):
		return
	var index: int = GameState.loot_index_of(entry)
	if index < 0:
		return
	var what: String = String(effect.get("item", ""))
	if what != "random_item" and Data.get_item2(StringName(what)) == null:
		push_warning("EffectSystem.break_into: no items2.0 item '%s'" % what)
		return
	var piece: String = LootSystem.display_name(entry)
	GameState.remove_loot_at(index)
	if what == "random_item":
		_h_gain_random_item({"value": 1}, ctx)
		_did(ctx, "%s broke into %s" % [piece, ctx.get("granted_item_name", "a relic")])
	else:
		_h_gain_item({"item": what}, ctx)
		_did(ctx, "%s broke into %s" % [piece, Data.get_item2(StringName(what)).display_name])

# `remove_self` — the piece of loot doing the firing LEAVES THE PACK and nothing
# takes its place (docs/loot-passives.md §18). Guilty's way out: five enemies
# defeated and the curse is gone. A curse leaves through
# GameState.expire_curse_card, which ignores Eternal — that keyword is about what
# other things can do to a curse, not about the curse's own terms. Like
# break_into, a Blueprint copying it is the piece that fired, so it is the
# Blueprint that goes.
func _h_remove_self(_effect: Dictionary, ctx: Dictionary) -> void:
	var entry = ctx.get("loot_entry")
	if not (entry is Dictionary):
		return
	for i in range(GameState.loot_items.size()):
		if is_same(GameState.loot_items[i], entry):
			var piece: String = LootSystem.display_name(entry)
			if GameState.is_curse_entry(entry):
				GameState.expire_curse_card(i)
			else:
				GameState.remove_loot_at(i)
			_did(ctx, "%s is gone" % piece)
			return

# `place_in_row <trinket>` — Masonry Tools (docs/loot-passives.md §21): a NEW piece
# of that trinket lands in a random empty cell of the ROW the firing piece sits in,
# as the pack is drawn — bags beside it included, since a row is a row on screen.
# A full row places nothing. The row is the screen's whichever way the tools are
# turned. A Blueprint copying it is the piece that fired, so its row is used.
func _h_place_in_row(effect: Dictionary, ctx: Dictionary) -> void:
	var entry = ctx.get("loot_entry")
	var t: TrinketData = Data.get_trinket(StringName(String(effect.get("trinket", ""))))
	if not (entry is Dictionary) or t == null:
		return
	var me: int = GameState.loot_index_of(entry)
	var slot: int = GameState.loot_slot_of(me) if me >= 0 else -1
	if slot < 0:
		return
	var row: int = GameState.pack_cell_of(slot).y
	var layout: Array = GameState.loot_layout()
	var cells: Array = GameState.pack_cells()
	var free: Array = []
	for s in range(cells.size()):
		if (cells[s] as Vector2i).y == row and s < layout.size() and int(layout[s]) < 0:
			free.append(s)
	if free.is_empty():
		return
	var at: int = int(free[_rng.randi_range(0, free.size() - 1)])
	if GameState.take_loot_entry_at({"type": "trinket", "id": t.id, "rarity": t.rarity}, at):
		_did(ctx, "+1 %s" % t.display_name)

# `lose_hp_per_loot N` — Regret (docs/loot-passives.md §18): 1 Health for every N
# pieces of loot the player has, counted in the pack (curses included, Regret
# itself among them) and lying on the board, rounded down. Health, not a hit: no
# Shield stops it.
func _h_lose_hp_per_loot(effect: Dictionary, ctx: Dictionary) -> void:
	var per: int = maxi(1, int(effect.get("per", 2)))
	var pieces: int = GameState.loot_items.size() + GameLoop2.drop_cells().size()
	var cost: int = pieces / per
	if cost <= 0:
		return
	GameState.change_hp(-cost)
	_did(ctx, "lost %d Health for %d pieces of loot" % [cost, pieces])

# `smelt` — Smelter's use: the piece the overworld picked (GameState.smelt_target)
# leaves the pack and keeps working as a relic (docs/loot-passives.md §16). The
# overworld only fires the Smelter once a piece is picked, so a missing target is
# a test or a driver firing it bare, and does nothing.
func _h_smelt(_effect: Dictionary, ctx: Dictionary) -> void:
	var target = GameState.smelt_target
	GameState.smelt_target = null
	if target == null:
		return
	if GameState.smelt_loot(target):
		_did(ctx, "smelted %s" % LootSystem.display_name(target))

# What an effect that moves no run resource did, for the trigger's toast (see
# GameState._end_trigger_report). Resource changes are read off the run and need
# no line here.
# `forge N` — Slay the Spire 2's Forge (Furnace): the rule is Forge.gd's.
func _h_forge(effect: Dictionary, ctx: Dictionary) -> void:
	var line: String = Forge.forge(int(effect.get("value", 1)))
	if line != "":
		_did(ctx, line)

func _did(ctx: Dictionary, line: String) -> void:
	var lines: Array = ctx.get("did", [])
	lines.append(line)
	ctx["did"] = lines

# D10: re-roll every non-boss body on the battlefield at its own difficulty and
# game type (GameLoop2.reroll_enemies owns the rule; this is only the wiring).
# Says so even when it changes nothing, because a charge was spent either way and
# a silent active reads as a broken one.
func _h_reroll_enemies(_effect: Dictionary, _ctx: Dictionary) -> void:
	var swapped: int = GameLoop2.reroll_enemies()
	if swapped > 0:
		GameLog.add("The board is re-rolled — %d enem%s changed."
			% [swapped, "y" if swapped == 1 else "ies"], Color(0.6, 0.75, 1.0))
		Notifications.notify("Re-rolled %d enem%s."
			% [swapped, "y" if swapped == 1 else "ies"], Color(0.6, 0.75, 1.0))
	else:
		GameLog.add("Nothing on the board could be re-rolled.", Color(0.8, 0.8, 0.8))
		Notifications.notify("Nothing to re-roll.", Color(0.8, 0.8, 0.8))


# The effect types a player does NOT want to land. Everything not named here is
# a payout, so Favour.HIGH is the default and a new reward verb inherits the
# right direction without being listed.
const UNWANTED_EFFECTS := [
	"jam_object", "lose_hp", "take_damage", "lose_max_hp", "lose_gold", "lose_stat",
	"add_curse", "spawn_enemy", "spawn_boss", "item_downgrade", "forget",
]

func favour_of(effect: Dictionary) -> int:
	return Stats.Favour.LOW if UNWANTED_EFFECTS.has(String(effect.get("type", ""))) \
		else Stats.Favour.HIGH


# --- objects (docs/object-sheet-authoring.md) ------------------------------
#
# The handlers a MACHINE needs. Each of the five that touch a machine's own state
# reads `ctx.object` — the instance that was pressed — because the choice dict is
# shared by every copy of that machine on screen, and "this one jams" has to mean
# the one under the player's cursor rather than the kind.

# `gain_pickups 2-4 hp|gold` — loose change on the floor. Each pickup is rolled
# independently from `kinds`, so 3 pickups is as likely to be three coins as it
# is two hearts and a coin.
#
# The COUNT is Favour.HIGH (more is better). Which kind each one lands on is
# Favour.NONE: a heart is not better than a coin, it is different, and letting
# Luck pick would be Luck deciding it knows what the player needs.
func _h_gain_pickups(effect: Dictionary, _ctx: Dictionary) -> void:
	var kinds: Array = effect.get("kinds", [])
	if kinds.is_empty():
		return
	var count: int = Stats.roll_range(_rng, int(effect.get("min", 1)),
		int(effect.get("max", 1)), Stats.Favour.HIGH)
	var hearts: int = 0
	var coins: int = 0
	for _i in range(count):
		match String(kinds[_rng.randi_range(0, kinds.size() - 1)]):
			"hp":
				hearts += 1
			"gold":
				coins += 1
	if hearts > 0:
		GameState.change_hp(hearts)
	if coins > 0:
		GameState.change_gold(coins)
	var said: Array = []
	if hearts > 0:
		said.append("%d Health" % hearts)
	if coins > 0:
		said.append("%d Gold" % coins)
	if not said.is_empty():
		Notifications.notify("+%s" % " and ".join(PackedStringArray(said)),
			Color(0.6, 1.0, 0.7))


# `gain_item_of blood_bag|iv_bag` — one named relic at random. Favour.NONE on
# WHICH: neither bag is the better bag, so this is a straight coin flip however
# much Luck the run is carrying.
#
# Writes the name it granted back into `ctx` so the prose can say what appeared
# (EventSystem's {ITEM} hole).
func _h_gain_item_of(effect: Dictionary, ctx: Dictionary) -> void:
	var ids: Array = effect.get("items", [])
	if ids.is_empty():
		return
	var pick: StringName = StringName(String(ids[_rng.randi_range(0, ids.size() - 1)]))
	var template: ItemData = Data.get_item2(pick)
	if template == null:
		push_warning("EffectSystem.gain_item_of: no items2.0 item '%s'" % pick)
		return
	# Offered, not slipped in: the page raises the item modal (Take / Leave) once the
	# machine's card has gone, and a run with no page grants it directly.
	GameState.offer_items([template])
	ctx["granted_item"] = pick
	ctx["granted_item_name"] = template.display_name


func _h_donate_gold(effect: Dictionary, ctx: Dictionary) -> void:
	ObjectSystem.donate(ctx.get("object"), int(effect.get("value", 1)))


func _h_bank_payout(effect: Dictionary, ctx: Dictionary) -> void:
	var want: int = Stats.roll_range(_rng, int(effect.get("min", 1)),
		int(effect.get("max", 1)), Stats.Favour.HIGH)
	ObjectSystem.withdraw(ctx.get("object"), want)


func _h_jam_object(_effect: Dictionary, ctx: Dictionary) -> void:
	ObjectSystem.jam(ctx.get("object"))


func _h_destroy_object(effect: Dictionary, ctx: Dictionary) -> void:
	ObjectSystem.destroy(ctx.get("object"), String(effect.get("scope", "")) == "run")


func _h_spawn_object(effect: Dictionary, _ctx: Dictionary) -> void:
	ObjectSystem.spawn_by_tag(StringName(String(effect.get("tag", ""))),
		int(effect.get("min", 1)), int(effect.get("max", 1)))


# Walk through a Devil or Angel Room's door (DealRooms): the statue replaces the
# door in the event's picture and the room's items are laid out under it.
func _h_enter_deal_room(_effect: Dictionary, _ctx: Dictionary) -> void:
	DealRooms.enter(_rng)


# A Bomb spent somewhere that is not the battlefield. Fires the same bomb_used
# trigger the board does — Blood Bombs says "when using a Bomb" and blowing up a
# vending machine is using one — with no enemy behind it, which every surviving
# listener already tolerates (GameState only forwards it to item triggers).
func _h_spend_bomb(effect: Dictionary, _ctx: Dictionary) -> void:
	var want: int = maxi(1, int(effect.get("value", 1)))
	if GameState.bombs < want:
		return
	GameState.bombs -= want
	GameState.emit_signal("stats_changed")
	TriggerBus.bomb_used.emit({
		"instance": -1, "enemy": null, "hits": 0, "destroyed": 0})

# ---------------------------------------------------------------------------
# Games-first (2.0) active-item effects (docs/games-first-redesign.md §8).
# These are overworld actions, so they route through the mounted Overworld2 via
# GameState.overworld_scene; off the map they no-op rather than crash.
# ---------------------------------------------------------------------------

# Ride the Bus: teleport to a random game of a given type on the map.
func _h_teleport_type(effect: Dictionary, _ctx: Dictionary) -> void:
	var scene = GameState.overworld_scene
	if scene == null or not scene.has_method("teleport_to_type"):
		return
	scene.teleport_to_type(StringName(String(effect.get("game_type", "")).to_lower()))

# Wand of Wishing: obtain any one item — opens the overworld's full-catalog
# item picker.
func _h_obtain_item(_effect: Dictionary, _ctx: Dictionary) -> void:
	var scene = GameState.overworld_scene
	if scene == null or not scene.has_method("obtain_any_item"):
		return
	scene.obtain_any_item()

# Unstable Genome: gain 1 of N random items — banked as one chest offering
# `count` choices (§8.2 Large chest), redeemed by the overworld's RewardScreen.
# `destroy_self` consumes the source item that fired the trigger.
# Mysterious Mask: bank a choice of characters whose Level Up condition the
# player takes on beside their own. The popup is the overworld's
# (Overworld2._redeem_pending_masks); this only banks it, so it fires the same
# from a chest, a shop or an event.
func _h_mask_choice(effect: Dictionary, _ctx: Dictionary) -> void:
	GameState.grant_mask(maxi(1, int(effect.get("count", 1))))

func _h_random_item_choice(effect: Dictionary, ctx: Dictionary) -> void:
	var count: int = maxi(1, int(effect.get("count", 3)))
	GameState.grant_chest(1, count)
	if bool(effect.get("destroy_self", false)):
		var item = ctx.get("item")
		if item is ItemData:
			GameState.remove_item(item)
