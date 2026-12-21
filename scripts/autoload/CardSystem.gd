extends Node

# CardSystem (autoload) — the games-first (2.0) CARD brain (docs/cards-design.md).
#
# A card is the fourth loot consumable and the first one that is NOT A GAMBLE.
# Scrolls, pills and potions all sell the same trade — spend it to find out what
# it was — and three alphabets of that trade is two more than the run needs. A
# card is spent for what is printed on it: one use, one effect, no identification,
# no Preference, no run-dealt disguise.
#
# WHAT IT WITHHOLDS IS WHICH CARD, AND ONLY WHILE IT IS ON THE FLOOR (§3). A piece
# lying on a battlefield square is face down, and what shows is its SET — the tarot
# deck, the playing cards, the Ironclad's rares. Thirteen cards wear five icons —
# two decks of five and three decks of one — so a face-down arcanum narrows the
# guess to five without ever answering it. (The three one-card decks do name theirs;
# see docs/cards-design.md §3 for why that is the roster's shape rather than a hole
# in the mask.) Pick it up and it turns over for good: the pack draws the face,
# names it, prints its line, and nothing about it is hidden again.
#
# That is why this file has no `identify`, no colour map and no `unidentify`, where
# the other three systems have all three — and why LootSystem's knowledge section
# answers for a card without ever asking here. A card is always known; what changes
# is where it is.
#
# THE OPS ARE ITS OWN. Cards do not reuse EffectSystem's `type`-keyed event
# vocabulary, for the reason scrolls and pills do not: a loot effect returns
# { logs, requests } so the piece can be echoed, replayed and reported on one
# screen, and an EffectSystem handler returns nothing at all. The three verbs that
# genuinely need the map — the teleports — hand back a REQUEST and are finished,
# exactly as Scroll of Teleportation does.
#
# Content lives in the `cards` sheet of tools/Roguelikes.xlsx, generated into
# data/cards2.0/*.tres by tools/generate_card2_tres.py.

const CARD_COLOR := Color(0.86, 0.72, 0.44)

# The word a face-down card answers to when the run has to name one in a log line.
# It is not "Card": a floor token already says WHICH DECK it is, and a log that
# said less than the token would be the one place the run withheld something it
# had already shown.
const FACE_DOWN_NAME := "Card"


# ===========================================================================
# Rolling one
# ===========================================================================

# One card as a carried loot entry — roll_potion_loot's twin. `rarity` rides on
# the entry the way it does for every other kind, so the drop modal can chip it
# without loading the resource.
func roll_card_loot(rng: RandomNumberGenerator = null, tag: String = "") -> Dictionary:
	var card: CardData = Data.roll_card(rng, tag)
	if card == null:
		return {}
	# An ATTACK found by Retro Bat is unidentified (WeaponSystem.roll_new).
	return WeaponSystem.roll_new({"type": "card", "id": card.id, "rarity": card.rarity})


func data_for(entry: Dictionary) -> CardData:
	return Data.get_card(StringName(entry.get("id", "")))


# ===========================================================================
# Spending one
# ===========================================================================

# THE SINGLE CHOKE POINT for "a card was spent" (TriggerBus.card_used), beside
# PotionSystem.notify_used and hit by nothing else. A card that fizzled — a
# teleport with nowhere to go, a copy with nothing to copy — was still spent, so
# this fires for those too.
func notify_used(card: CardData) -> void:
	if card == null:
		return
	# Counted HERE, after the card's own ops have read the count, so "each OTHER
	# card used this game" (Finisher, Stack) never counts the card being played —
	# and a copy (Echo Form, Echo Chamber, a Blueprint) counts like any card.
	GameState.cards_used_this_game += 1
	TriggerBus.card_used.emit({"card": card.id})


# Play `entry` ({type, id}). Returns { "logs": Array[String],
# "requests": Array[Dictionary] } — the contract ScrollSystem.read_scroll,
# PillSystem.take_pill and PotionSystem.quaff_potion all answer with, so one
# caller can spend any of the four.
#   ctx (optional): { "rng": RandomNumberGenerator, "target": Vector2i (the square
#   an aimed card was pointed at), "card_slot": int (the pack slot it was played
#   out of, -1 for one played off the floor) }
func play_card(entry: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var out := {"logs": [], "requests": []}
	var card: CardData = data_for(entry)
	if card == null:
		return out
	# A PASSIVE CARD IS NEVER PLAYED (docs/loot-passives.md §1) — it works from its
	# slot and has no Use button. Refused here as well, so an echo or a copy that
	# reached one through some other door does nothing rather than "spending" it.
	#
	# EXCEPT A PASSIVE CARD'S ONE USE (Seeking Edge, CardData.use_once), which
	# LootSystem.use_loot plays with `once_use` set and only while it is unspent.
	if card.is_passive() and not (card.use_once and bool(ctx.get("once_use", false))):
		return out
	var rng: RandomNumberGenerator = ctx.get("rng")
	# An ATTACK card's Stun is what Envenom answers (`enemy_stunned`), so the play
	# carries whether this is one down to the clause that lands it.
	ctx["attack"] = card.tags.has("attack")
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	# WHAT THIS PLAY HAS DONE SO FAR, for the clauses that count it ("for each loot
	# destroyed", "for each enemy hit"). One card's clauses run in order and a later
	# one reads what an earlier one left here; nothing outlives the play.
	var tally := {"destroyed": 0, "hit": 0,
		"cards_used": GameState.cards_used_this_game}
	# AN UPGRADED CARD (LootUpgrade): +1 per upgrade to each clause its Upgrade Type
	# grows, BEFORE `per` multiplies it — an upgraded Fiend Fire is Stun 2 for each
	# loot destroyed (the owner, 14 Nov 2026), an upgraded Stack 2 Shield per card.
	# AN UNIDENTIFIED CARD'S ROLL (Retro Bat, docs/players-design.md §5) moves the
	# same numbers, known or not, -2..+2 — and can take a Shield clause below 0
	# (LootUpgrade.grown has the floors).
	for e in card.effect:
		if e is Dictionary:
			_apply_one(LootUpgrade.grown(entry, e), out, rng, ctx, tally)
	notify_used(card)
	return out


# `per=` on a clause: the clause happens that many times over (its value
# multiplied), counted off `tally`. No `per` is once. A count of 0 is nothing at
# all — Finisher played as the game's first card stuns no one.
static func _times(effect: Dictionary, tally: Dictionary) -> int:
	var per := String(effect.get("per", ""))
	if per == "":
		return 1
	return maxi(0, int(tally.get(per, 0)))


func _apply_one(effect: Dictionary, out: Dictionary,
		rng: RandomNumberGenerator, ctx: Dictionary = {}, tally: Dictionary = {}) -> void:
	var op := String(effect.get("op", ""))
	if effect.has("per"):
		var times: int = _times(effect, tally)
		if times <= 0:
			return
		effect = effect.duplicate()
		effect.erase("per")
		# A STUN OR A SHIELD KEEPS ITS UNIT and carries the count beside it, because
		# Strength and Dexterity on you grow each UNIT (the owner, 20 Nov 2026):
		# Fiend Fire under 2 Strength, destroying three, is (1 + 2) x 3. Everything
		# else is the plain product it always was.
		if op in ["stun", "apply_status", "gain_stat"]:
			effect["times"] = times
		else:
			effect["value"] = int(effect.get("value", 1)) * times
	match op:
		"gain_hp":
			_gain_hp(effect, out, rng)
		"lose_hp":
			_lose_hp(effect, out)
		"gain_stat":
			_gain_stat(effect, out)
		"stun", "apply_status":
			_hit_enemies(effect, out, ctx, tally)
		"destroy_row":
			_destroy_row(out, ctx, tally)
		"destroy_pick":
			# A downgrade can bring the count to 0: nothing to destroy.
			if int(effect.get("value", 1)) > 0:
				out["requests"].append({"kind": "destroy_loot",
					"count": int(effect.get("value", 1)),
					"candidates": GameState.loot_items.duplicate()})
		"nightmare":
			# NIGHTMARE: Prepared's pick of exactly one piece, and the piece comes back
			# as `value` exact copies at the start of the next game (destroy_chosen
			# owes them, Overworld2._begin_game pays them).
			if int(effect.get("value", 0)) > 0:
				out["requests"].append({"kind": "destroy_loot", "count": 1,
					"copies": int(effect.get("value", 0)),
					"candidates": GameState.loot_items.duplicate()})
		"charge_pick":
			if int(effect.get("value", 1)) > 0:
				out["requests"].append({"kind": "charge_loot",
					"amount": int(effect.get("value", 1)),
					"candidates": GameState.chargeable_things()})
			else:
				out["logs"].append("No charges to give.")
		"exhume":
			out["requests"].append({"kind": "exhume"})
		"double_stat":
			_double_stat(effect, out)
		"gain_loot":
			_gain_loot(effect, out)
		"spawn_object":
			_spawn_object(effect, out)
		"teleport_type":
			# The three teleports are the overworld's to fulfil, for the reason
			# Scroll of Teleportation's is: moving the run can mean escaping the
			# game in play, and only whoever moved you can say where you ended up.
			out["requests"].append({"kind": "card_teleport", "dest": "type",
				"game_type": String(effect.get("game_type", ""))})
		"teleport_shop":
			out["requests"].append({"kind": "card_teleport", "dest": "shop"})
		"teleport_start":
			out["requests"].append({"kind": "card_teleport", "dest": "start"})
		"copy_item":
			out["requests"].append({"kind": "copy_item",
				"candidates": copyable_items()})
		"spawn_boss":
			_spawn_boss(out)
		"forge":
			# Wrought in War, Bulwark, Seeking Edge's use (Forge.gd has the rule).
			var line: String = Forge.forge(int(effect.get("value", 1)))
			if line != "":
				out["logs"].append(line + ".")
		_:
			push_warning("CardSystem: unknown effect op '%s'" % op)


# IV - The Emperor: a boss of the game in play's type, at the run's current tier,
# walks onto the board (GameLoop2.summon_boss). Isaac's card sends you to the boss
# room; here the boss comes to you, which is the same bargain — a boss's chest for
# a boss's fight, taken when YOU choose rather than when the ladder says.
func _spawn_boss(out: Dictionary) -> void:
	var boss: GoalEnemyData = GameLoop2.summon_boss()
	if boss == null:
		out["logs"].append("Nothing answers the summons.")
		return
	out["logs"].append("%s walks onto the board." % boss.display_name)


# The Lovers is a flat amount; Queen of Hearts is a roll between two. Both are the
# same op, because "gain Health" is one thing and the range is how much — and a
# card that authored two ops for that would be two lines on a screen that has room
# for one.
#
# THE ROLL IS FAVOURED, like every other range in the project (Stats.roll_range):
# Luck is what makes a Queen of Hearts worth holding rather than spending, and a
# uniform 1-20 would be the one number on the board that Luck could not reach.
func _gain_hp(effect: Dictionary, out: Dictionary, rng: RandomNumberGenerator) -> void:
	var amount: int = int(effect.get("value", 0))
	if effect.has("min") or effect.has("max"):
		amount = Stats.roll_range(rng, int(effect.get("min", 1)),
			int(effect.get("max", 1)), Stats.Favour.HIGH)
	if amount == 0:
		return
	var before: int = GameState.hp
	GameState.change_hp(amount)
	var landed: int = GameState.hp - before
	# WHAT LANDED, not what was asked for. Health is capped by Max Health, and a
	# Queen of Hearts that rolled 18 into a run three short of full has given you
	# three — saying "+18 Health" over a bar that moved by three is the screen
	# lying about the card the player just spent.
	if landed <= 0:
		out["logs"].append("You are already as healthy as you can get.")
	elif landed < amount:
		out["logs"].append("+%d Health — %d of the %d rolled fits."
			% [landed, landed, amount])
	else:
		out["logs"].append("+%d Health." % landed)


# Bloodletting, Offering: Health paid as a price. NOT damage — no shield stops it
# and no status scales it, the same as an event's `lose_hp` bill — and it CAN be the
# Health that ends the run (the owner, 18 Oct 2026): the card says what it costs.
func _lose_hp(effect: Dictionary, out: Dictionary) -> void:
	var amount: int = maxi(0, int(effect.get("value", 0)))
	if amount <= 0:
		return
	GameState.change_hp(-amount)
	out["logs"].append("You lose %d Health." % amount)


# STUN OR A STATUS, laid on enemies. Where depends on `area`:
#   (none)  the one body on the square the card was aimed at (Pommel Strike).
#   row     every body in the lane of the square it was aimed at (Cleave).
#   board   every body on the board, no aiming (Reaper).
# Each body counts once however many squares of it are covered, and the bodies hit
# are added to `tally.hit` (Reaper's Health).
func _hit_enemies(effect: Dictionary, out: Dictionary, ctx: Dictionary,
		tally: Dictionary) -> void:
	var stacks: int = maxi(0, int(effect.get("value", 1)))
	if stacks <= 0:
		return
	var status := StringName(String(effect.get("status", "stun")))
	if String(effect.get("op", "")) == "stun":
		status = &"stun"
	var sdata: StatusData = Data.get_status(status)
	var area := String(effect.get("area", "cell"))
	var cells: Array = []
	# BOUNCING FLASK (the owner, 22 Nov 2026): `bounces` times, a body picked at
	# random takes the clause, and the same body can be picked again.
	if area == "random":
		_bounce(status, stacks, maxi(1, int(effect.get("bounces", 1))), out, tally, rng_of(ctx))
		return
	if area == "board":
		cells = GameLoop2.area_cells(Vector2i(1, 0), "board")
	elif ctx.get("target") is Vector2i:
		cells = GameLoop2.area_cells(ctx["target"], area)
	var bodies: Array = GameLoop2.area_instances(cells)
	if area == "cell" and bodies.size() > 1:
		bodies = bodies.slice(0, 1)
	var landed: int = 0
	# Strength on you adds to a stun (GameLoop2.player_stun) — to each UNIT of a
	# `for each` clause, before the count multiplies it (`times`, _apply_one).
	var lands: int = GameLoop2.player_stun(status, stacks) \
		* maxi(1, int(effect.get("times", 1)))
	for inst in bodies:
		if GameLoop2.apply_status_to(int(inst), status, lands) > 0:
			landed += 1
			if status == &"stun" and bool(ctx.get("attack", false)):
				TriggerBus.enemy_stunned.emit({"instance": int(inst),
					"target": int(inst), "source": "attack"})
	if landed <= 0:
		out["logs"].append("No enemy is there to take it.")
		return
	tally["hit"] = int(tally.get("hit", 0)) + landed
	var word: String = sdata.display_name if sdata != null else String(status).capitalize()
	out["logs"].append("%d enem%s gain%s +%d %s." % [landed,
		"y" if landed == 1 else "ies", "s" if landed == 1 else "", lands, word])


func rng_of(ctx: Dictionary) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = ctx.get("rng")
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	return rng

# `bounces` random hits of `stacks` of `status`, each on any body on the board.
func _bounce(status: StringName, stacks: int, bounces: int, out: Dictionary,
		tally: Dictionary, rng: RandomNumberGenerator) -> void:
	var sdata: StatusData = Data.get_status(status)
	var word: String = sdata.display_name if sdata != null else String(status).capitalize()
	var hits: int = 0
	# Each bounce is its own application, so Empty Syringe adds to every one.
	stacks = GameLoop2.player_stun(status, stacks)
	for _i in range(bounces):
		var bodies: Array = GameLoop2.stack.filter(func(e):
			return int(e.get("col", GameLoop2.offgrid_col())) <= GameLoop2.grid_cols())
		if bodies.is_empty():
			break
		var inst: int = int(bodies[rng.randi_range(0, bodies.size() - 1)].get("instance", 0))
		if GameLoop2.apply_status_to(inst, status, stacks) > 0:
			hits += 1
	if hits <= 0:
		out["logs"].append("No enemy is there to take it.")
		return
	tally["hit"] = int(tally.get("hit", 0)) + hits
	out["logs"].append("It bounces %s: +%d %s each." % [Plural.count(hits, "time"), stacks, word])

# Fiend Fire, Second Wind: "destroy all OTHER loot in this row" — every piece with
# a cell in the pack row the card was played out of (the card has already left
# it). A card played off the floor has no row, and destroys nothing. Under Link
# Cable every piece counts as touching every other (docs/loot-passives.md §15), so
# the row is the whole pack. Destroyed is binned (GameState.destroy_loot_at); the
# count goes to `tally.destroyed`.
func _destroy_row(out: Dictionary, ctx: Dictionary, tally: Dictionary) -> void:
	var slot: int = int(ctx.get("card_slot", -1))
	if slot < 0:
		out["logs"].append("Played off the floor, it has no row to burn.")
		return
	# An indestructible curse in the row is left standing (docs/loot-passives.md
	# §18), and is not counted as burned.
	var victims: Array = pieces_in_row(slot).filter(func(e): return GameState.can_destroy(e))
	for entry in victims:
		GameState.destroy_loot_at(GameState.loot_index_of(entry))
	tally["destroyed"] = int(tally.get("destroyed", 0)) + victims.size()
	if victims.is_empty():
		out["logs"].append("Nothing else is in its row.")
	else:
		out["logs"].append("Destroyed %s in its row." % [
			Plural.count(victims.size(), "piece of loot", "pieces of loot")])


# The carried pieces with a cell in the same pack row as `slot` (live entries, in
# pack order). The 3x3 and every bag share one grid of cells, so a row runs across
# bags too. Linked (Link Cable): every carried piece.
func pieces_in_row(slot: int) -> Array:
	var out: Array = []
	if LootPassives.linked():
		for e in GameState.loot_items:
			if e is Dictionary:
				out.append(e)
		return out
	var y: int = GameState.pack_cell_of(slot).y
	var layout: Array = GameState.loot_layout()
	for s in range(layout.size()):
		var index: int = int(layout[s])
		if index < 0 or GameState.pack_cell_of(s).y != y:
			continue
		var entry = GameState.loot_items[index]
		if not out.any(func(e): return is_same(e, entry)):
			out.append(entry)
	return out


# PREPARED's pick: destroy exactly these carried pieces (live entries). Returns the
# line to report.
#
# NIGHTMARE's too, with `copies` > 0: each piece that really was destroyed is owed
# back as that many exact copies at the start of the next game. A piece the destroy
# refused (a curse that cannot be destroyed) owes nothing.
func destroy_chosen(entries: Array, copies: int = 0) -> String:
	var names: Array = []
	for entry in entries:
		for i in range(GameState.loot_items.size()):
			if is_same(GameState.loot_items[i], entry):
				var name: String = LootSystem.display_name(entry)
				var gone: Dictionary = GameState.destroy_loot_at(i)
				if not gone.is_empty():
					names.append(name)
					GameState.owe_nightmare_copies(gone, copies)
				break
	if names.is_empty():
		return "Nothing was destroyed."
	var line: String = "Destroyed %s." % ", ".join(PackedStringArray(names))
	if copies > 0:
		line += " %d copies of it arrive at the start of your next game." % copies
	return line


# BLOODLETTING / OFFERING's pick: put `amount` charges into one chargeable thing —
# a relic, a wand, a weapon or a food. A bar fills to its top and no further (the
# owner, 18 Oct 2026); what does not fit is lost.
func charge_chosen(thing, amount: int) -> String:
	var name: String = GameState.charge_thing_name(thing)
	if not GameState.charge_thing(thing, amount):
		return "%s is already full." % name
	# One effect that charged something (Hairpin's count, docs/achievements.md).
	GameStats.note_effect_charge()
	return "%s takes %s." % [name, Plural.count(amount, "Charge")]


# EXHUME's pick: the piece at `at` on the run's destroyed pile comes back.
func exhume_chosen(at: int) -> String:
	var entry: Dictionary = GameState.exhume_loot(at)
	if entry.is_empty():
		return "Nothing comes back."
	return "%s comes back." % LootSystem.display_name(entry)


# THE SQUARES AN AIMED CARD MAY BE POINTED AT (CardData.aim): a body's squares for
# a card that hits one enemy, any square for one that hits a lane (the click picks
# the row). Empty for a card that does not aim.
func aim_cells(entry: Dictionary) -> Array:
	var card: CardData = data_for(entry)
	if card == null:
		return []
	match card.aim():
		"enemy":
			return GameLoop2.occupancy().keys()
		"row":
			return GameLoop2.target_cells("all")
	return []


func needs_target(entry: Dictionary) -> bool:
	var card: CardData = data_for(entry)
	return card != null and card.aim() != ""


# What an aimed card would cover from `cell`, for the board's preview: the lane for
# a row card, the square for the rest.
func preview_cells(entry: Dictionary, cell: Vector2i) -> Array:
	var card: CardData = data_for(entry)
	if card != null and card.aim() == "row":
		return GameLoop2.area_cells(cell, "row")
	return [cell]


func _gain_stat(effect: Dictionary, out: Dictionary) -> void:
	var stat := String(effect.get("stat", ""))
	var value: int = int(effect.get("value", 0))
	if stat == "" or value == 0:
		return
	var times: int = maxi(1, int(effect.get("times", 1)))
	if stat == "gold":
		# Gold's own setter, for the reason _double_stat gives (VIII - Justice).
		value *= times
		GameState.change_gold(value)
	else:
		# A DOWNGRADED Shield card takes Shield away (LootUpgrade) — what is had,
		# and no further.
		var before: int = int(GameState.get(stat)) if stat in GameState else 0
		var got: int = GameState.grant_run_stat(stat, value, times)
		if value < 0:
			var lost: int = before - (int(GameState.get(stat)) if stat in GameState else 0)
			out["logs"].append("-%d %s." % [lost, _stat_word(stat)] if lost > 0
				else "You have no %s to lose." % _stat_word(stat))
			return
		# What LANDED, Snowball and Dexterity included, rather than the card's own
		# number: the log is where the player sees the bonus at work.
		value = got
	out["logs"].append("%+d %s." % [value, _stat_word(stat)])


# WHAT THE THREE TWOS DO. Double what you are holding; where you are holding none,
# a `floor` is what you get instead — which is the sheet's "if you have no Bombs
# then Gain +2", and the whole reason the card is not dead in the hand of a player
# who spent everything.
#
# 2 of Hearts AUTHORS NO FLOOR, and that is the roster's one asymmetry: a run at 0
# Health is a run that is over, so the case the floor exists for cannot happen.
func _double_stat(effect: Dictionary, out: Dictionary) -> void:
	var stat := String(effect.get("stat", ""))
	var have: int = _stat_value(stat)
	if have < 0:
		push_warning("CardSystem: cannot double unknown stat '%s'" % stat)
		return
	var gain: int = have
	if have == 0:
		gain = int(effect.get("floor", 0))
		if gain == 0:
			out["logs"].append("You have no %s to double." % _stat_word(stat))
			return
	if stat == "hp":
		var before: int = GameState.hp
		GameState.change_hp(gain)
		var landed: int = GameState.hp - before
		out["logs"].append("Health doubles — +%d." % landed if landed > 0
			else "Your Health is already full.")
		return
	if stat == "gold":
		# GOLD HAS ITS OWN SETTER and needs it: `set_gold` is what emits
		# `gold_changed`, which is the signal the header's purse is drawn off.
		# `grant_run_stat` would move the number and leave the screen showing the
		# old one until something else happened to repaint it.
		GameState.change_gold(gain)
		out["logs"].append("+%d Gold%s." % [gain, "" if have > 0 else " — you had none"])
		return
	gain = GameState.grant_run_stat(stat, gain)
	out["logs"].append("+%d %s%s." % [gain, _stat_word(stat),
		"" if have > 0 else " — you had none"])


# The pools `double_stat` may read, and the ONE place the word maps to the field.
# -1 means "not something this card can double", which is louder than 0: 0 is a
# legitimate answer that the `floor` clause is written for.
func _stat_value(stat: String) -> int:
	match stat:
		"gold":
			return GameState.gold
		"bombs":
			return GameState.bombs
		"keys":
			return GameState.keys
		"hp":
			return GameState.hp
	return -1


# What a stat is called in front of a player. EventSystem's table rather than a
# second one here, and rather than PillSystem's `capitalize()`: The Hierophant
# grants `bonus_shields`, which capitalises to "Bonus Shields" — a pool by a name
# no other screen in the game uses for it (GameState.SHIELD_NAME is "Shield").
func _stat_word(stat: String) -> String:
	return String(EventSystem.GATE_STAT_NAMES.get(stat, stat.capitalize()))


# Ancient Recall: three more cards, OFFERED rather than granted (§4.3). The pack
# holds nine and the run may be carrying eight — `offer_loot` is the call that asks
# instead of silently swallowing the surplus, and it falls back to a direct grant
# where nothing is listening, which is what keeps this working headless.
#
# `identify` (Alchemize): the pieces are rolled HERE and identified before they are
# offered, so the offer already shows a potion the player can read. Learnt even if
# the pack has no room for it — the card taught the name, and turning the bottle
# down does not unteach it.
func _gain_loot(effect: Dictionary, out: Dictionary) -> void:
	var kind := String(effect.get("kind", "loot"))
	var count: int = int(effect.get("count", 1))
	if count <= 0:
		return
	if bool(effect.get("identify", false)):
		_gain_identified_loot(kind, count, out)
		return
	# AFTER THE PICKERS, when the card has any (Prepared, Offering). The offer opens
	# its own screen over everything, and handed over now it would cover the
	# picker the player still has to answer. Queued as a request, it is offered
	# once the choices before it are made — in the order the card reads.
	if not (out["requests"] as Array).is_empty():
		out["requests"].append({"kind": "offer_loot", "loot_kind": kind, "count": count})
		return
	GameState.offer_loot(kind, count)
	var what: String = "card" if kind == "card" else "piece"
	out["logs"].append("%d more %s." % [count, Plural.word(count, what)])


func _gain_identified_loot(kind: String, count: int, out: Dictionary) -> void:
	var entries: Array = []
	var names: Array = []
	for _i in range(count):
		# A potion the run already knows would teach nothing: roll an unknown one.
		var entry: Dictionary = PotionSystem.roll_potion_loot(null, true) \
			if kind == "potion" else GameState.roll_loot_entry(kind)
		if entry.is_empty():
			continue
		LootSystem.identify(entry)
		entries.append(entry)
		names.append(LootSystem.display_name(entry))
	if entries.is_empty():
		return
	# After the pickers, for the reason above.
	if not (out["requests"] as Array).is_empty():
		out["requests"].append({"kind": "offer_loot", "entries": entries})
	else:
		GameState.offer_loot_entries(entries)
	out["logs"].append("%s — identified." % ", ".join(names))


# Temperance: put a named machine under the board. NAMED, where an event's
# `spawn_object` rolls one off a tag — an arcade is a room full of whatever
# cabinets it has, and a tarot card is a promise about which one you get.
#
# It goes through ObjectSystem like every other spawn, so the machine lands under
# the battlefield the way a hub's shop does (Overworld2._sync_object_panel), is
# pressable while a game is in play, and is gone when the run travels on.
func _spawn_object(effect: Dictionary, out: Dictionary) -> void:
	var id := StringName(String(effect.get("object", "")))
	var obj: ObjectData = Data.get_object2(id)
	if obj == null:
		push_warning("CardSystem: no object named '%s' to spawn" % id)
		return
	var inst: Dictionary = ObjectSystem.spawn(id)
	if inst.is_empty():
		# Blown off the run, or at its run limit. The card was still spent, so this
		# says the nothing that happened rather than reporting a machine that is
		# not there.
		out["logs"].append("The %s does not come — this run is done with it."
			% obj.display_name)
		return
	out["logs"].append("A %s stands at this game. It is here until you travel on."
		% obj.display_name)


# ? Card: the USABLE relics in the pack, as the picker's candidates.
#
# USABLE ONLY, and charged actives are deliberately not in the list: a charged
# relic's cost is its bar, and a card that fired one for free would be a card that
# reads "skip the only cost that item has". A USABLE's cost is a use, and copying
# one spends none — which is the whole of what "copy" means here.
func copyable_items() -> Array:
	var out: Array = []
	for it in GameState.inventory:
		if it is ItemData and it.kind == ItemData.ItemKind.USABLE and not it.is_charged():
			out.append(it)
	return out


# Fire one copied relic's `item_used` triggers, spending NOTHING. The ctx is
# GameState.use_item's, minus everything that belongs to actually using it: no
# `consume_item_use`, no `item_used` on the bus (the relic was not used — a card
# was), no charge drained.
func copy_item(item: ItemData) -> String:
	if item == null or GameState.inventory.find(item) == -1:
		return ""
	var on_overworld: bool = item.overworld_usable and GameState.overworld_scene != null
	var ctx := {
		"source": null,
		"target": null,
		"scene": GameState.overworld_scene if on_overworld else null,
		"card": null,
		"item": item,
	}
	for trig in item.triggers:
		if String(trig.get("on", "")) != "item_used":
			continue
		EffectSystem.apply_all(trig.get("effects", []), ctx)
	return "The card copies %s." % item.display_name


# ===========================================================================
# Describing one
# ===========================================================================

# The name a card answers to. `face_up` is the one axis a card has: in the pack it
# is itself, and on the floor it is a card of its deck and nothing more.
func display_name(entry: Dictionary, face_up: bool = true) -> String:
	var card: CardData = data_for(entry)
	if card == null:
		return FACE_DOWN_NAME
	if face_up:
		return card.display_name
	return set_label(card)


# "Major Arcana", "Playing Cards", "Ironclad Rare" — what a face-down card says it
# is. Falls back to the bare word when a row ships without an icon, which shows the
# player less than the design intends rather than a blank token.
func set_label(card: CardData) -> String:
	if card == null or card.set_name == "":
		return FACE_DOWN_NAME
	return card.set_name


# What the card does, in words — the sheet's own prose, and only face up. A card on
# the floor answers with its deck, which is the whole of what a face-down card is
# telling you.
func description(entry: Dictionary, face_up: bool = true) -> String:
	var card: CardData = data_for(entry)
	if card == null:
		return ""
	if face_up:
		return card.description
	if card.source_game != "":
		return "A face-down %s card from %s. Pick it up to see which."\
			% [set_label(card), card.source_game]
	return "A face-down card. Pick it up to see which."


# The face, or the back. The two art folders are the two sides, and this is the one
# place either is loaded — every surface that draws a card goes through LootSystem,
# which goes through here, so the floor and the pack can never disagree about which
# side is showing.
func art_texture(entry: Dictionary, face_up: bool = true) -> Texture2D:
	var card: CardData = data_for(entry)
	if card == null:
		return null
	if not face_up:
		var back: Texture2D = _load_art("cards_icons", card.icon_file())
		if back != null:
			return back
		# A set with no icon on disk shows its face rather than nothing. It leaks
		# what the design would rather withhold, and a blank square on the board
		# leaks that something is broken, which is worse.
	return _load_art(card.art_folder, card.art_file())


func _load_art(folder: String, base: String) -> Texture2D:
	if base == "":
		return null
	var path := "res://images2.0/%s/%s.png" % [folder, base]
	if not ResourceLoader.exists(path):
		return null
	return load(path)
