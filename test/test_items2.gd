extends GutTest

const Page := preload("res://test/helpers/run_page.gd")

const Fixtures := preload("res://test/helpers/fixtures.gd")

# Games-first (2.0) item + reward wiring: the items2.0 relics that drop from
# defeated enemies must actually DO something. Covers the reward pool, the
# "after beating a game" trigger (Anchor / Burning Blood / Meat on the Bone),
# the status-granting stat relics (Vajra / Oddly Smooth Stone, §13), the
# board-verb pickups, the chest choice-count queue, and the
# active-item effect handlers (Unstable Genome's random_item_choice +
# destroy_self). See docs/games-first-redesign.md §8.

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	# A lost run's random body (§3.2) is not what this suite is about.
	GameLoop2.lost_run_spawn_ladder = [0.0]

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

# --- reward pool ----------------------------------------------------------

func test_reward_pool_is_items2_without_starters() -> void:
	var pool: Array = Data.reward_item2_pool()
	assert_gt(pool.size(), 0, "the 2.0 reward pool is populated")
	for it in pool:
		assert_true(it is ItemData)
		assert_false(it.starter, "%s is not a starter" % it.id)
	# Burning Blood is a Starter -> excluded; Anchor is Common -> included.
	var ids: Array = pool.map(func(it): return it.id)
	assert_does_not_have(ids, &"burning_blood", "starters never drop")
	assert_has(ids, &"anchor", "a normal relic is in the pool")

# --- "when a game is selected" / "after beating a game" triggers ----------

# Anchor pays its shield at SELECTION time (§3) — the point of the item is an
# extra try at the game you're about to play, so it can't wait for the report.
func test_anchor_grants_a_shield_on_game_selected() -> void:
	var anchor: ItemData = Data.get_item2(&"anchor")
	assert_eq(String(anchor.triggers[0].get("on", "")), "game_selected",
		"Anchor hangs on the selection hook")
	Fixtures.give(self, &"anchor")
	var before: int = GameState.shields
	TriggerBus.game_beaten.emit({"game_id": &"rogue"})
	assert_eq(GameState.shields, before, "beating a game is not when Anchor pays")
	TriggerBus.game_selected.emit({"game_id": &"rogue", "shields": 3})
	assert_eq(GameState.shields, before + 1, "Anchor: +1 Shield when a game is selected")

func test_burning_blood_heals_on_game_beaten() -> void:
	Fixtures.give(self, &"burning_blood")
	GameState.max_hp = 10
	GameState.hp = 5
	TriggerBus.game_beaten.emit({"game_id": &"rogue"})
	assert_eq(GameState.hp, 7, "Burning Blood: +2 Health after beating a game")

func test_meat_on_the_bone_heals_only_when_low() -> void:
	Fixtures.give(self, &"meat_on_the_bone")
	GameState.max_hp = 10
	# Above 50% -> no heal.
	GameState.hp = 8
	TriggerBus.game_beaten.emit({"game_id": &"rogue"})
	assert_eq(GameState.hp, 8, "Meat on the Bone: no heal above 50%")
	# At/below 50% -> +2.
	GameState.hp = 5
	TriggerBus.game_beaten.emit({"game_id": &"rogue"})
	assert_eq(GameState.hp, 7, "Meat on the Bone: +2 Health at/below 50%")

# --- pickup grants (Vajra / Oddly Smooth Stone) --------------------------

# The two Slay the Spire stat relics grant STATUSES (§13) rather than board verbs:
# in the game they are lifted from, Vajra gives Strength and Oddly Smooth Stone
# gives Dexterity, and both of those are statuses here. Each is a PICKUP, so the
# grant is made once on acquisition and is not a stat_bonus that unwinds if the
# item leaves.
func test_vajra_pickup_grants_the_strength_status_permanently() -> void:
	var v: ItemData = Fixtures.give(self, &"vajra")
	assert_eq(GameState.status_stacks(&"strength"), 1, "Vajra: +1 Strength on pickup")
	GameState.remove_item(v)
	assert_eq(GameState.status_stacks(&"strength"), 1,
		"a pickup's grant is kept, not rented")

func test_oddly_smooth_stone_grants_the_dexterity_status() -> void:
	Fixtures.give(self, &"oddly_smooth_stone")
	assert_eq(GameState.status_stacks(&"dexterity"), 1, "+1 Dexterity on pickup")

func test_the_two_stat_relics_stack_by_intensity() -> void:
	# Two Vajras are one Strength at 2, not two separate Strengths (§13).
	Fixtures.give(self, &"vajra")
	Fixtures.give(self, &"vajra")
	assert_eq(GameState.status_stacks(&"strength"), 2)
	assert_eq(GameState.status_list().size(), 1, "still one status")

# --- chest choice-count queue (§8.2) -------------------------------------

func test_chest_choice_queue_tracks_sizes() -> void:
	GameState.grant_chest(1, 3)   # a Large chest (3 choices)
	GameState.grant_chest(1)      # a default chest (0 = screen default)
	assert_eq(GameState.pending_chests, 2, "two chests banked")
	assert_eq(GameState.take_pending_chest(), 3, "first out is the Large chest")
	assert_eq(GameState.take_pending_chest(), 0, "second is the default chest")
	assert_eq(GameState.take_pending_chest(), -1, "empty -> -1")

# --- Unstable Genome: random_item_choice + destroy_self -------------------

func test_unstable_genome_destroys_self_and_banks_a_chest() -> void:
	var genome: ItemData = Fixtures.give(self, &"unstable_genome")
	var chests_before: int = GameState.pending_chests
	EffectSystem.apply(
		{"type": "random_item_choice", "count": 3, "destroy_self": true},
		{"item": genome})
	assert_eq(GameState.pending_chests, chests_before + 1, "banks one chest")
	assert_eq(GameState.take_pending_chest(), 3, "offering 3 items")
	assert_false(GameState.inventory.has(genome), "the source item is consumed")

# --- Alien Baby: enemies take an extra goal completion to kill -------------

func test_alien_baby_makes_enemies_take_two_goal_completions() -> void:
	Fixtures.give(self, &"alien_baby")
	assert_eq(GameState.enemy_health_bonus(), 1, "Alien Baby: +1 enemy Health")
	var enemy: GoalEnemyData = Data.all_goal_enemies()[0]
	assert_eq(GameLoop2.effective_health(enemy), 2, "the enemy now needs two hits")
	# Spawn it and beat its goal once: it survives with 1 Health, still following.
	Fixtures.choose_solo(enemy)
	var res1: Dictionary = GameLoop2.beat_game(true)
	assert_eq(GameLoop2.stack_size(), 1, "one goal completion doesn't kill it yet")
	assert_eq(int(res1.get("drops", 0)), 0, "no drop until it dies")
	assert_eq(int(GameLoop2.stack[0]["health"]), 1, "it has one Health left")
	# Fulfil its goal a second time on the next game: now it dies and drops.
	var inst: int = int(GameLoop2.stack[0]["instance"])
	var res2: Dictionary = GameLoop2.beat_game(false, [inst])
	assert_eq(GameLoop2.stack_size(), 0, "the second goal completion defeats it")
	assert_eq(int(res2.get("drops", 0)), 1, "and it drops its relic (inline)")

func test_alien_baby_survivor_still_attacks_when_goal_missed() -> void:
	Fixtures.give(self, &"alien_baby")
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.shields = 0
	var enemy: GoalEnemyData = Data.all_goal_enemies()[0]
	Fixtures.choose_solo(enemy)
	GameLoop2.beat_game(true)                 # first hit -> survives, follows @ spawn col
	assert_eq(GameLoop2.stack_size(), 1)
	# March it to the front — it only strikes from column 1 (§grid) — with TURNS,
	# since a reported game moves nobody out here (§7.4).
	_march_to_front(int(GameLoop2.stack[0].get("instance", 0)))
	var hp_before: int = GameState.hp
	GameLoop2.attempt_turn()                  # a lost run's turn: the front line swings
	assert_lt(GameState.hp, hp_before, "the surviving enemy attacks from the front")

# --- a pickup reports what it changed, immediately -------------------------
#
# A Pickup's whole payload is its item_acquired effects, and they used to land
# silently: the numbers moved with nothing saying so. add_item now diffs the run
# resources across the pickup and posts the result.

func test_pickup_effects_land_and_are_reported_on_acquire() -> void:
	GameState.max_hp = 10
	GameState.hp = 10
	var before_history: int = Notifications.history.size()
	Fixtures.give(self, &"lunch")                               # +2 Max Health and +2 Health
	assert_eq(GameState.max_hp, 12, "Lunch's Max Health lands on acquire")
	assert_eq(GameState.hp, 12, "and so does the Health")
	assert_gt(Notifications.history.size(), before_history, "the pickup posted a notification")
	var texts: Array = []
	for entry in Notifications.history.slice(before_history):
		texts.append(String(entry.get("text", "")))
	var joined: String = "\n".join(texts)
	assert_true(joined.contains("+2 Max Health"), "the report names the Max Health gain: %s" % joined)
	assert_true(joined.contains("+2 Health"), "and the Health gain: %s" % joined)

func test_pickup_reports_its_verb_bonus() -> void:
	# Blood Bombs' +1 Bomb arrives through an item_acquired effect; the snapshot
	# straddles the recompute, so it is reported like any other resource move.
	var before_history: int = Notifications.history.size()
	Fixtures.give(self, &"blood_bombs")
	var texts: Array = []
	for entry in Notifications.history.slice(before_history):
		texts.append(String(entry.get("text", "")))
	var joined: String = "\n".join(texts)
	assert_true(joined.contains("+1 Bomb"), "Blood Bombs' Bomb gain is named: %s" % joined)

# --- the Max Health split -------------------------------------------------
#
# "+4 Max Health" hands over a container that arrives FULL, because that is what
# the phrase means everywhere the games on this map came from. The item that
# wants the room without the Health in it says so in the sheet, with its own
# verb, so the healing is never a thing an author has to remember to add.

func test_max_health_arrives_full() -> void:
	GameState.max_hp = 20
	GameState.hp = 8
	Fixtures.give(self, &"mango")                               # gain_max_hp 4
	assert_eq(GameState.max_hp, 24, "Mango raises the cap by 4")
	assert_eq(GameState.hp, 12, "and fills the room it just made")

func test_an_empty_container_raises_the_cap_and_nothing_else() -> void:
	GameState.max_hp = 20
	GameState.hp = 8
	Fixtures.give(self, &"hollow_heart")                        # gain_empty_max_hp 4
	assert_eq(GameState.max_hp, 24, "Hollow Heart raises the cap by 4")
	assert_eq(GameState.hp, 8, "and leaves it empty — that is the whole item")

func test_the_two_kinds_of_max_health_are_told_apart_on_the_card() -> void:
	# Two items with the same number and different rules have to read
	# differently, or the only place the split exists is the .tres.
	var hollow: ItemData = Data.get_item2(&"hollow_heart")
	var mango: ItemData = Data.get_item2(&"mango")
	assert_string_contains(hollow.description.to_lower(), "empty")
	assert_false(mango.description.to_lower().contains("empty"),
		"a healing Max Health item does not claim to be empty: %s" % mango.description)

func test_a_full_pool_still_gains_the_cap() -> void:
	# The heal is capped by the pool it just widened, so a player at full Health
	# ends at full Health — not above it, and not with the gain silently dropped.
	GameState.max_hp = 20
	GameState.hp = 20
	Fixtures.give(self, &"mango")
	assert_eq(GameState.max_hp, 24)
	assert_eq(GameState.hp, 24, "topped up to the new cap, not past it")

func test_resource_gain_report_names_only_what_moved() -> void:
	var before: Dictionary = GameState.run_resource_snapshot()
	assert_eq(GameState.describe_resource_gains(before), "", "an unchanged run reports nothing")
	GameState.dash_charges += 2
	assert_eq(GameState.describe_resource_gains(before), "+2 Dash", "a verb gain is named")

# --- charged actives recharge per game beaten ----------------------------

func test_charged_item_recharges_on_game_beaten() -> void:
	var d6: ItemData = Fixtures.give(self, &"d6")
	assert_true(d6.is_charged())
	d6.current_charge = 0
	TriggerBus.game_beaten.emit({"game_id": &"the_binding_of_isaac"})
	assert_eq(d6.current_charge, 1, "a beaten game adds one charge tick")

# --- the three off-ladder classes (§7.1, §8) ------------------------------
#
# Starter / Boss / Event are not rungs on the rarity ladder — they say where an
# item comes from, and each of them means "never rolled at random". The whole
# point of the Boss relics is that beating a boss is the only way to see one, so
# the pool boundary is the thing worth guarding.

func test_only_rollable_items_are_in_the_reward_pool() -> void:
	var ids: Array = Data.reward_item2_pool().map(func(it): return it.id)
	var classes: Dictionary = {}
	for it in Data.all_items2():
		classes[it.item_class()] = true
		if it.is_rollable():
			assert_has(ids, it.id, "%s is an ordinary relic and should roll" % it.id)
		else:
			assert_does_not_have(ids, it.id,
				"%s is a %s relic — nothing random may produce it" % [it.id, it.class_label()])
	# The guard only means something while all three classes are authored.
	for cls in [ItemData.ItemClass.STARTER, ItemData.ItemClass.BOSS, ItemData.ItemClass.EVENT]:
		assert_true(classes.has(cls),
			"the roster still carries a %s item" % ItemData.CLASS_NAMES[cls])

func test_the_boss_pool_is_exactly_the_boss_relics() -> void:
	var pool: Array = Data.boss_item2_pool()
	assert_gt(pool.size(), 0, "there are Boss relics to drop")
	for it in pool:
		assert_true(it.boss, "%s is a Boss relic" % it.id)
		assert_eq(it.class_label(), "Boss", "and says so on its card")

# --- Sacred Bark: every loot consumable at double -------------------------

func test_sacred_bark_doubles_what_a_scroll_does() -> void:
	var aggravate: ScrollData = Data.get_scroll(&"scroll_of_aggravate_monsters")
	assert_not_null(aggravate, "scrolls2.0 has Aggravate Monsters")
	assert_eq(GameState.loot_multiplier(), 1, "nothing owned yet, so nothing doubles")
	Fixtures.choose_solo(Data.all_goal_enemies()[0])
	ScrollSystem.read_scroll(aggravate)
	assert_eq(int((GameLoop2.arrival()["statuses"] as Dictionary).get(&"strength", 0)), 1,
		"authored at +1 Strength")

	Fixtures.give(self, &"sacred_bark")
	assert_eq(GameState.loot_multiplier(), 2, "the Bark doubles loot")
	GameLoop2.reset()
	Fixtures.choose_solo(Data.all_goal_enemies()[0])
	ScrollSystem.read_scroll(aggravate)
	assert_eq(int((GameLoop2.arrival()["statuses"] as Dictionary).get(&"strength", 0)), 2,
		"and doubles the BAD scrolls too — that is what makes it a decision")

func test_sacred_bark_does_not_widen_a_teleport() -> void:
	# `spread` is how far a Teleportation scroll's landing may VARY. Doubling it
	# is not twice the scroll, so the multiplier is authored per op rather than
	# sprayed over every integer in the dict.
	Fixtures.give(self, &"sacred_bark")
	var effect: Dictionary = {"op": "teleport", "dir": "same", "spread": 1}
	assert_eq(int(ScrollSystem._scaled(effect).get("spread", 0)), 1, "spread is left alone")

# --- Calling Bell: the curse and the three relics -------------------------

func test_calling_bell_pays_one_item_per_rarity_and_a_permanent_curse() -> void:
	var before: int = GameState.inventory.size()
	Fixtures.give(self, &"calling_bell")
	# The Bell itself, plus one Common, one Uncommon and one Rare.
	assert_eq(GameState.inventory.size(), before + 4,
		"the Bell and its three relics")
	var rarities: Dictionary = {}
	for it in GameState.inventory:
		if it is ItemData and it.is_rollable():
			rarities[int(it.rarity)] = true
	for rung in [ItemData.Rarity.COMMON, ItemData.Rarity.UNCOMMON, ItemData.Rarity.RARE]:
		assert_true(rarities.has(int(rung)),
			"one relic off the %s rung" % UITheme.rarity_name(int(rung)))
	assert_true(GameState.has_curse_card(&"curse_of_the_bell"),
		"and the curse card rides in with it")
	assert_false(Data.get_curse_card(&"curse_of_the_bell").destroyable,
		"one nothing can destroy")

# --- Golden Idol: +1 Gold off every body ----------------------------------

func test_the_golden_idol_pays_on_top_of_every_drop() -> void:
	var enemy := GoalEnemyData.new()
	enemy.id = &"synthetic"
	enemy.display_name = "Synthetic"
	enemy.health = 1
	enemy.damage = 1
	enemy.difficulty = GoalEnemyData.Difficulty.LOW

	GameState.gold = 0
	Fixtures.choose_solo(enemy)
	GameLoop2.beat_game(true)
	var plain: int = GameState.gold
	assert_eq(plain, GameLoop2.GOLD_PER_ENEMY, "a body is worth its base gold")

	Fixtures.give(self, &"golden_idol")
	GameState.gold = 0
	Fixtures.choose_solo(enemy)
	GameLoop2.beat_game(true)
	assert_eq(GameState.gold, plain + 1, "and one more while the Idol is held")


# ==========================================================================
# The Isaac seven (§8) — Piggy Bank, There's Options, The Mark, Stigmata,
# Charm of the Vampire, D10, Wooden Nickel.
# ==========================================================================

# --- Piggy Bank: a coin for every point of Health that leaves ------------
#
# It pays on HEALTH, not on damage, which is the whole reason the card was
# reworded: the Shields absorb first (§3), and a swing they eat whole has to be
# worth nothing.

func test_piggy_bank_pays_when_health_actually_goes_down() -> void:
	Fixtures.give(self, &"piggy_bank")
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.gold = 0
	GameState.change_hp(-3)
	assert_eq(GameState.gold, 1, "one loss, one coin — not one per point")

func test_piggy_bank_ignores_a_hit_the_shields_ate() -> void:
	Fixtures.give(self, &"piggy_bank")
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.shields = 5
	GameState.gold = 0
	var res: Dictionary = {}
	GameLoop2._take_hit(3, res)
	assert_eq(GameState.hp, 10, "the shields took the whole swing")
	assert_eq(GameState.gold, 0, "damage taken is not Health lost")

func test_piggy_bank_pays_on_the_hit_no_shield_was_left_for() -> void:
	Fixtures.give(self, &"piggy_bank")
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.shields = 1
	GameState.bonus_shields = 0
	GameState.gold = 0
	var res: Dictionary = {}
	GameLoop2._take_hit(3, res)
	assert_eq(GameState.hp, 10, "the one shield stopped the whole 3")
	assert_eq(GameState.gold, 0, "and a hit that never reached Health pays nothing")
	GameLoop2._take_hit(3, res)
	assert_eq(GameState.hp, 7, "the next one has nothing in front of it")
	assert_eq(GameState.gold, 1, "and the loss paid once")

func test_piggy_bank_pays_off_the_map_too() -> void:
	# "Anytime you lose Health" — an event's bill is not a battlefield hit, and
	# the relic must not care which.
	Fixtures.give(self, &"piggy_bank")
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.gold = 0
	EffectSystem.apply({"type": "lose_hp", "value": 1}, {})
	assert_eq(GameState.gold, 1, "an event's Health cost pays too")

func test_a_lost_try_pays_and_undoing_it_takes_the_coin_back() -> void:
	# The one Health loss in the game that can be taken back. Without the refund
	# the undo button is a coin press: tick, untick, tick, untick.
	Fixtures.give(self, &"piggy_bank")
	var a: int = Fixtures.choose_solo(_fighter(1))
	GameLoop2.beat_game(false)        # released as a follower, so the next pick keeps it
	_march_to_front(a)
	Fixtures.choose_solo(_fighter(0))         # a game in play, with nothing of its own to add
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.gold = 0
	assert_eq(GameLoop2.log_attempt(), "turn", "no shields left, so the board takes a turn")
	assert_eq(GameState.hp, 9, "which is where the Health went")
	assert_eq(GameState.gold, 1, "the lost try paid a coin")
	GameLoop2.undo_attempt()
	assert_eq(GameState.hp, 10, "the Health came back")
	assert_eq(GameState.gold, 0, "and so did the coin")

func test_every_undone_try_gives_back_its_own_winnings() -> void:
	# The undo is a stack — three ticks can be taken back one at a time — and each
	# gives back its own winnings rather than the most recent one's. A lost run
	# pays Piggy Bank through the TURN it now buys (§3): the front line swings, the
	# Health comes off, and the relic pays on the loss like any other.
	Fixtures.give(self, &"piggy_bank")
	var a: int = Fixtures.choose_solo(_fighter(1))
	GameLoop2.beat_game(false)        # released as a follower, so the next pick keeps it
	_march_to_front(a)
	Fixtures.choose_solo(_fighter(0))         # a game in play, with nothing of its own to add
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.gold = 0
	GameLoop2.log_attempt()
	GameLoop2.log_attempt()
	GameLoop2.log_attempt()
	assert_eq(GameState.hp, 7, "three lost tries, three swings")
	assert_eq(GameState.gold, 3, "three coins")
	GameLoop2.undo_attempt()
	GameLoop2.undo_attempt()
	GameLoop2.undo_attempt()
	assert_eq(GameState.gold, 0, "and every undo gave one back")
	assert_eq(GameState.hp, 10, "with the Health where it started")

func test_a_try_whose_turn_took_no_health_leaves_the_purse_alone() -> void:
	# Piggy Bank pays on HEALTH LOST, and a turn that reaches nobody takes none:
	# the tick still happened, the board still moved, and the purse is untouched.
	Fixtures.give(self, &"piggy_bank")
	Fixtures.choose_solo(_fighter(2))         # spawns at the back, so it walks rather than swings
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameState.gold = 4
	assert_eq(GameLoop2.log_attempt(), "turn")
	assert_eq(GameState.gold, 4, "nothing was lost, so nothing was paid")
	GameLoop2.undo_attempt()
	assert_eq(GameState.gold, 4, "and nothing is clawed back")

# --- There's Options: the boss's chest goes up a size --------------------

func test_theres_options_is_a_chest_point_and_sums() -> void:
	assert_eq(GameState.boss_chest_bonus(), 0, "nothing owned, nothing added")
	Fixtures.give(self, &"theres_options")
	assert_eq(GameState.boss_chest_bonus(), 1)
	Fixtures.give(self, &"theres_options")
	assert_eq(GameState.boss_chest_bonus(), 2, "a second copy is a second rung")

func test_a_chest_point_ladder_turns_the_bonus_into_choices() -> void:
	# The relic buys POINTS; Data owns what a point is worth. 1 = Small (1 of 1),
	# 2 = Medium (1 of 2), 3 = Large (1 of 3).
	assert_eq(Data.chest_reward_sizes(1), [Data.ChestSize.SMALL] as Array[int])
	assert_eq(Data.CHEST_SIZE_CHOICES[Data.ChestSize.SMALL], 1, "a body's drop is 1 of 1")
	assert_eq(Data.CHEST_SIZE_CHOICES[Data.chest_reward_sizes(2)[0]], 2,
		"one There's Options makes a boss's drop 1 of 2")

# --- the gold in a chest: +1 per rung ---------------------------------------

func test_a_chest_holds_a_gold_per_rung() -> void:
	assert_eq(Data.chest_gold(1), 1, "Small")
	assert_eq(Data.chest_gold(2), 2, "Medium")
	assert_eq(Data.chest_gold(3), 3, "Large")
	assert_eq(Data.chest_gold(5), 4, "Huge")
	assert_eq(Data.chest_gold(4), 3, "between rungs is paid at the rung below")
	assert_eq(Data.chest_gold(0), 2, "the screen's default chest is a Medium's")

func test_a_chest_pays_its_gold_as_it_opens_taken_or_not() -> void:
	var before: int = GameState.gold
	var screen = load("res://scripts/ui/RewardScreen.gd").new()
	add_child_autofree(screen)
	screen.setup_chests([1, 5], ["", ""], Data.chest_gold(1) + Data.chest_gold(5))
	assert_eq(GameState.gold, before + 5, "a Small and a Huge: 1 + 4, before any pick")

# --- Mom's Key: the WIN's chest goes up a size ---------------------------

func test_moms_key_raises_the_point_a_beaten_game_is_worth() -> void:
	assert_eq(GameState.base_chest_bonus(), 0, "nothing owned, nothing added")
	var keys_before: int = GameState.keys
	Fixtures.give(self, &"moms_key")
	assert_eq(GameState.keys, keys_before + 1, "Mom's Key: +1 Key on pickup")
	assert_eq(GameState.base_chest_bonus(), 1)
	var chests: Array = GameLoop2.claim_chests(true)
	assert_eq(chests.size(), 1)
	assert_eq(int((chests[0] as Dictionary)["points"]), 2,
		"a clear-board win is a Medium chest instead of a Small one")

func test_moms_key_buys_nothing_for_a_game_you_did_not_beat() -> void:
	Fixtures.give(self, &"moms_key")
	assert_true(GameLoop2.claim_chests(false).is_empty(),
		"the base point is a reward for beating the game, and so is the bonus on it")

func test_moms_key_leaves_a_boss_chest_alone() -> void:
	Fixtures.give(self, &"moms_key")
	assert_eq(GameState.boss_chest_bonus(), 0, "that is There's Options' job")

# --- Latch Key / Book of Revelations: the Shield that stays ---------------

func test_latch_key_pays_a_key_and_a_shield_and_holds_a_luck() -> void:
	var keys_before: int = GameState.keys
	var shields_before: int = GameState.bonus_shields
	var latch: ItemData = Fixtures.give(self, &"latch_key")
	assert_eq(GameState.keys, keys_before + 1, "+1 Key")
	assert_eq(GameState.bonus_shields, shields_before + 1, "+1 Shield — the pool that stays")
	assert_eq(int(latch.stat_bonuses.get("luck", 0)), 1, "+1 Luck while it is held")

func test_book_of_revelations_is_a_three_charge_shield() -> void:
	var book: ItemData = Fixtures.give(self, &"book_of_revelations")
	assert_true(book.is_charged())
	assert_eq(book.max_charge(), 3)
	var before: int = GameState.bonus_shields
	assert_true(GameState.use_item(book))
	assert_eq(GameState.bonus_shields, before + 1, "a Shield, not a Temporary Shield")
	assert_eq(book.current_charge, 0, "and the bar is spent")

# --- The Book of Sin: one of five, at random -----------------------------

func test_one_of_applies_exactly_one_option() -> void:
	var effect := {"type": "one_of", "effects": [
		{"type": "gain_stat", "stat": "bombs", "value": 1},
		{"type": "gain_stat", "stat": "keys", "value": 1},
		{"type": "gain_gold", "value": 1}]}
	var seen := {}
	for n in range(40):
		EffectSystem.reseed(n)
		var b: int = GameState.bombs
		var k: int = GameState.keys
		var g: int = GameState.gold
		EffectSystem.apply(effect, {})
		var moved: Array = []
		if GameState.bombs != b: moved.append("bombs")
		if GameState.keys != k: moved.append("keys")
		if GameState.gold != g: moved.append("gold")
		assert_eq(moved.size(), 1, "one option lands, never two and never none")
		if moved.size() == 1:
			seen[moved[0]] = true
	assert_eq(seen.size(), 3, "and over forty uses every option comes up")

func test_the_book_of_sin_is_a_two_charge_pick_of_five() -> void:
	var book: ItemData = Fixtures.give(self, &"the_book_of_sin")
	assert_eq(book.max_charge(), 2)
	var effect: Dictionary = book.triggers[0]["effects"][0]
	assert_eq(String(effect["type"]), "one_of")
	var kinds: Array = (effect["effects"] as Array).map(
		func(e): return "%s %s" % [e["type"], e.get("stat", "")])
	assert_eq(kinds, ["gain_gold ", "gain_hp ", "gain_stat bombs", "gain_stat keys",
		"gain_loot "], "Gold, Health, a Bomb, a Key or a piece of Loot")

# --- The Mark / Stigmata: the two board-verb pickups ---------------------

# Strength rather than a Bash since 21 Nov 2026 (the owner: "+1 power like the
# Vajra"), with the Speed it always gave.
func test_the_mark_grants_strength_and_the_speed_status() -> void:
	var bash_before: int = GameState.bash
	var strength_before: int = GameState.status_stacks(&"strength")
	Fixtures.give(self, &"the_mark")
	assert_eq(GameState.status_stacks(&"strength"), strength_before + 1,
		"The Mark: +1 Strength, as the Vajra gives")
	assert_eq(GameState.bash, bash_before, "and no Bash any more")
	assert_eq(GameState.status_stacks(&"speed"), 1, "and +1 Speed, the 2.0 status")

func test_stigmata_fills_the_container_it_adds_and_pays_a_bash() -> void:
	GameState.max_hp = 10
	GameState.hp = 10
	var before: int = GameState.bash
	Fixtures.give(self, &"stigmata")
	assert_eq(GameState.max_hp, 12, "+2 Max Health")
	assert_eq(GameState.hp, 12, "which arrives full — +2 Health")
	assert_eq(GameState.bash, before + 1, "and +1 Bash")

# Stigmata's sheet row spells out BOTH halves — `gain_max_hp 2; gain_hp 2` — and
# is generated literally. The raise fills its own container (§3) and the heal
# lands on top of that, so a wounded player gets four Health out of it and a full
# one gets two: the second half has nowhere to go when the pool is already full,
# which is why the test above still reads 12.
func test_stigmatas_heal_is_on_top_of_the_container_it_fills() -> void:
	GameState.max_hp = 10
	GameState.hp = 5
	Fixtures.give(self, &"stigmata")
	assert_eq(GameState.max_hp, 12, "+2 Max Health")
	assert_eq(GameState.hp, 9, "the raise heals 2 and the authored +2 Health follows it")

# --- Ban Hammer: two Bashes on pickup ------------------------------------

func test_ban_hammer_pays_two_bashes() -> void:
	var before: int = GameState.bash
	Fixtures.give(self, &"ban_hammer")
	assert_eq(GameState.bash, before + 2, "Ban Hammer: +2 Bashes")

# --- the Mewgenics trinkets: passive grants that break on a hit (§8.1) ----
#
# Three items with one rule between them: what they give is RENTED (it unwinds
# when the item leaves the pack, which is what PASSIVE means here) and an enemy
# attack that costs Health takes the item away. The Mark is the control case
# above — a Pickup, so its Speed is kept whatever happens to the item.

func test_lucky_hat_rents_its_luck() -> void:
	var before: int = Stats.get_value(&"luck")
	var hat: ItemData = Fixtures.give(self, &"lucky_hat")
	assert_eq(Stats.get_value(&"luck"), before + 1, "Lucky Hat: +1 Luck while worn")
	GameState.remove_item(hat)
	assert_eq(Stats.get_value(&"luck"), before, "and the luck goes with the hat")

func test_bionic_face_plating_rents_the_speed_status() -> void:
	var plating: ItemData = Fixtures.give(self, &"bionic_face_plating")
	assert_eq(GameState.status_stacks(&"speed"), 3, "+3 Speed while it is bolted on")
	GameState.remove_item(plating)
	assert_eq(GameState.status_stacks(&"speed"), 0, "and none of it once it is off")

func test_a_passive_status_grant_only_takes_back_its_own_share() -> void:
	# The Mark's Speed is a pickup and is not the plating's to take away, and a
	# second plating stacks with the first rather than replacing it.
	Fixtures.give(self, &"the_mark")
	var first: ItemData = Fixtures.give(self, &"bionic_face_plating")
	Fixtures.give(self, &"bionic_face_plating")
	assert_eq(GameState.status_stacks(&"speed"), 7, "1 kept + 3 + 3 rented")
	GameState.remove_item(first)
	assert_eq(GameState.status_stacks(&"speed"), 4, "one plating's worth comes off")

func test_fortune_necklace_pays_a_gold_on_selection() -> void:
	Fixtures.give(self, &"fortune_necklace")
	GameState.gold = 0
	TriggerBus.game_beaten.emit({"game_id": &"rogue"})
	assert_eq(GameState.gold, 0, "beating a game is not when it pays")
	TriggerBus.game_selected.emit({"game_id": &"rogue", "shields": 3})
	assert_eq(GameState.gold, 1, "Fortune Necklace: +1 Gold when a game is selected")

func test_an_enemy_attack_destroys_every_fragile_trinket_at_once() -> void:
	var hat: ItemData = Fixtures.give(self, &"lucky_hat")
	var necklace: ItemData = Fixtures.give(self, &"fortune_necklace")
	var luck_before: int = Stats.get_value(&"luck")
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.change_hp(-1, GameState.HEALTH_SOURCE_ENEMY_ATTACK)
	assert_false(GameState.inventory.has(hat), "the hat is gone")
	assert_false(GameState.inventory.has(necklace), "and so is the necklace")
	assert_eq(Stats.get_value(&"luck"), luck_before - 1, "the luck went with it")

func test_health_lost_to_anything_else_leaves_the_trinkets_alone() -> void:
	var hat: ItemData = Fixtures.give(self, &"lucky_hat")
	GameState.max_hp = 10
	GameState.hp = 10
	# The Health a failed try charges, an event's bill, a curse's drain: all of
	# them are Health lost and none of them are an attack.
	GameState.change_hp(-1)
	assert_true(GameState.inventory.has(hat), "a Health cost is not a hit")
	assert_eq(GameState.hp, 9, "and it still cost the Health")

func test_the_trinkets_survive_an_attack_the_shields_eat():
	var hat: ItemData = Fixtures.give(self, &"lucky_hat")
	GameState.max_hp = 10
	GameState.hp = 10
	var inst: int = Fixtures.choose_solo(_fighter(2))
	GameLoop2.beat_game(false)
	_march_to_front(inst)
	GameState.shields = 3
	GameState.bonus_shields = 0
	GameLoop2.attempt_turn()
	assert_eq(GameState.hp, 10, "the shield stopped the swing")
	assert_true(GameState.inventory.has(hat), "so nothing broke")

func test_a_swing_that_gets_past_the_shields_breaks_them() -> void:
	var hat: ItemData = Fixtures.give(self, &"lucky_hat")
	GameState.max_hp = 10
	GameState.hp = 10
	var inst: int = Fixtures.choose_solo(_fighter(2))
	GameLoop2.beat_game(false)
	_march_to_front(inst)
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameLoop2.attempt_turn()
	assert_eq(GameState.hp, 8, "the swing landed on Health")
	assert_false(GameState.inventory.has(hat), "which is what breaks the hat")

# A body with real damage, and the march that walks it into striking range —
# the same shape test_gameloop2.gd uses for its shields-then-Health assertions.
func _fighter(dmg: int) -> GoalEnemyData:
	var e: GoalEnemyData = _synthetic(&"synthetic", &"action", GoalEnemyData.Difficulty.LOW)
	e.damage = dmg
	return e

func _march_to_front(instance: int) -> void:
	for _i in range(GameLoop2.grid_cols() + 2):
		var col: int = -1
		for entry in GameLoop2.stack:
			if int(entry["instance"]) == instance:
				col = int(entry.get("col", -1))
		if col <= 1:
			return
		# ONE TURN of the board, which is what a lost run buys (§3.2). Reporting a
		# game hands the board nothing out here (§7.4), so a march built on
		# beat_game would stand still.
		GameLoop2.attempt_turn()

# --- Charm of the Vampire: the first incremental relic -------------------

func _kill_one() -> void:
	TriggerBus.enemy_killed.emit({"enemy": null})

func test_charm_of_the_vampire_counts_to_three_then_heals() -> void:
	var charm: ItemData = Fixtures.give(self, &"charm_of_the_vampire")
	GameState.max_hp = 10
	GameState.hp = 5
	_kill_one()
	assert_eq(charm.counter_value, 1, "the counter climbs on the first body")
	assert_eq(GameState.hp, 5, "and pays nothing yet")
	_kill_one()
	assert_eq(charm.counter_value, 2)
	assert_eq(GameState.hp, 5)
	_kill_one()
	assert_eq(GameState.hp, 6, "the third body is +1 Health")
	assert_eq(charm.counter_value, 0, "and the counter rolls back to zero")

func test_the_counter_is_per_copy_not_per_run() -> void:
	# Slay the Spire's rule: two of the same relic each keep their own count.
	# A copy taken later starts at zero rather than inheriting a tally it was
	# not there for.
	var first: ItemData = Fixtures.give(self, &"charm_of_the_vampire")
	GameState.max_hp = 10
	GameState.hp = 1
	_kill_one()
	_kill_one()
	var second: ItemData = Fixtures.give(self, &"charm_of_the_vampire")
	assert_eq(first.counter_value, 2, "the first copy has been counting")
	assert_eq(second.counter_value, 0, "the second starts fresh")
	_kill_one()
	assert_eq(GameState.hp, 2, "the first copy pays out on its own third body")
	assert_eq(second.counter_value, 1, "the second is only one in")

func test_the_relic_says_what_it_is_counting() -> void:
	var charm: ItemData = Data.get_item2(&"charm_of_the_vampire")
	assert_true(charm.is_incremental(), "Charm of the Vampire is an incremental relic")
	assert_eq(int(charm.incremental_spec()["every"]), 3, "every third body")
	assert_false(Data.get_item2(&"anchor").is_incremental(),
		"an ordinary triggered relic has no counter")

# --- D10: reroll the board -----------------------------------------------

func _synthetic(id: StringName, typ: StringName, tier: int, boss := false) -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = id
	e.display_name = String(id)
	e.health = 1
	e.damage = 1
	e.game_type = typ
	e.difficulty = tier
	e.boss = boss
	return e

func test_d10_rerolls_the_board_keeping_difficulty_and_type() -> void:
	var body: GoalEnemyData = _synthetic(&"synthetic", &"action", GoalEnemyData.Difficulty.LOW)
	Fixtures.choose_solo(body)
	var swapped: int = GameLoop2.reroll_enemies()
	assert_eq(swapped, 1, "the one body on the board was re-rolled")
	var now: GoalEnemyData = GameLoop2.stack[0]["enemy"]
	assert_ne(now.id, body.id, "it is a different enemy")
	assert_eq(now.game_type, body.game_type, "of the same game type")
	assert_eq(now.tier_index(), body.tier_index(), "at the same difficulty")

func test_d10_leaves_bosses_alone() -> void:
	var boss: GoalEnemyData = _synthetic(&"synthetic_boss", &"action",
		GoalEnemyData.Difficulty.LOW, true)
	Fixtures.choose_solo(boss)
	assert_eq(GameLoop2.reroll_enemies(), 0, "a boss shrugs off the die")
	assert_eq(GameLoop2.stack[0]["enemy"], boss, "and is still standing there")

func test_d10_resets_health_to_the_new_bodys_own() -> void:
	# Health here is goal completions, and the goal just changed — carrying a hit
	# over would credit a goal that is no longer on the board.
	var body: GoalEnemyData = _synthetic(&"synthetic", &"action", GoalEnemyData.Difficulty.LOW)
	var inst: int = Fixtures.choose_solo(body)
	GameLoop2.entry_for(inst)["health"] = 0
	GameLoop2.reroll_enemies()
	assert_eq(int(GameLoop2.stack[0]["health"]),
		GameLoop2.effective_health(GameLoop2.stack[0]["enemy"]),
		"the fresh body needs its own goal done in full")

func test_the_d10_is_a_two_charge_active_that_spends_its_bar() -> void:
	var d10: ItemData = Fixtures.give(self, &"d10")
	assert_true(d10.is_charged(), "the D10 is a charged active")
	assert_eq(d10.max_charge(), 2)
	assert_eq(d10.current_charge, 2, "and arrives full")
	Fixtures.choose_solo(_synthetic(&"synthetic", &"action", GoalEnemyData.Difficulty.LOW))
	assert_true(GameState.use_item(d10), "it fires")
	assert_eq(d10.current_charge, 0, "and empties its bar")

# --- Wooden Nickel: a coin flip for a coin -------------------------------

func test_wooden_nickel_is_a_one_charge_coin_flip() -> void:
	var nickel: ItemData = Fixtures.give(self, &"wooden_nickel")
	assert_eq(nickel.max_charge(), 1, "one beat between flips")
	var effect: Dictionary = nickel.triggers[0]["effects"][0]
	assert_eq(String(effect["type"]), "chance")
	assert_eq(int(effect["percent"]), 50, "a coin flip")
	assert_eq(String(effect["effect"]["type"]), "gain_gold")
	assert_eq(int(effect["effect"]["value"]), 1, "for one gold")

func test_wooden_nickel_pays_at_most_one_gold_per_flip() -> void:
	var nickel: ItemData = Fixtures.give(self, &"wooden_nickel")
	GameState.gold = 0
	assert_true(GameState.use_item(nickel))
	assert_true(GameState.gold == 0 or GameState.gold == 1,
		"the flip either paid a coin or it didn't")
	assert_eq(nickel.current_charge, 0, "either way the charge is spent")

# --- Staff of Flame: the first relic that has to be pointed at something ---
#
# Every other active fires where it stands. This one asks WHICH body, which is
# the whole of what `target=enemy` means in the sheet: the pack arms it, the
# board aims it, and the click is what spends the charge. The UI half of that
# lives in test_statuses.gd beside the rest of Burn; these are the rules under it.

# The Necronomicon: no aim, every body on the board.
func test_the_necronomicon_stuns_every_body() -> void:
	var book: ItemData = Fixtures.give(self, &"the_necronomicon")
	assert_eq(book.max_charge(), 3, "three games per firing")
	assert_false(book.wants_target(), "nothing to aim")
	var first: int = Fixtures.choose_solo(_synthetic(&"synthetic", &"action", GoalEnemyData.Difficulty.LOW))
	GameLoop2.beat_game(false)                 # it walks onto the board
	var second: int = Fixtures.choose_solo(_synthetic(&"other", &"action", GoalEnemyData.Difficulty.LOW))
	assert_true(GameState.use_item(book), "fired")
	for inst in [first, second]:
		assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), 1,
			"Stun 1 on body %d" % inst)

func test_the_staff_is_a_charged_active_that_aims_at_a_body() -> void:
	var staff: ItemData = Fixtures.give(self, &"staff_of_flame")
	assert_true(staff.is_charged(), "a charged active")
	assert_eq(staff.max_charge(), 2, "two games beaten per firing")
	assert_true(staff.wants_target(),
		"and it declares that it needs a target picked")
	assert_eq(staff.target_kind(), &"enemy",
		"a BODY specifically — the tile-aimed items say `tile` here (§17)")

func test_the_staff_burns_the_body_it_was_pointed_at() -> void:
	var staff: ItemData = Fixtures.give(self, &"staff_of_flame")
	var aimed: int = Fixtures.choose_solo(_synthetic(&"synthetic", &"action", GoalEnemyData.Difficulty.LOW))
	GameLoop2.beat_game(false)                 # it walks onto the board
	var other: int = Fixtures.choose_solo(_synthetic(&"other", &"action", GoalEnemyData.Difficulty.LOW))
	assert_true(GameState.use_item(staff, aimed), "fired at the body it was given")
	assert_eq(int((GameLoop2.entry_for(aimed)["statuses"] as Dictionary).get(&"burn", 0)), 3,
		"+3 Burn on that one")
	assert_eq(int((GameLoop2.entry_for(other).get("statuses", {}) as Dictionary).get(&"burn", 0)), 0,
		"and nothing on the one it wasn't pointed at")
	assert_eq(staff.current_charge, 0, "the firing spent the bar")

func test_the_staff_fired_at_nobody_burns_nobody() -> void:
	# The guard behind the picker: `target=enemy` with no body aimed must not fall
	# through to "current" and set light to whatever is standing closest.
	var staff: ItemData = Fixtures.give(self, &"staff_of_flame")
	var inst: int = Fixtures.choose_solo(_synthetic(&"synthetic", &"action", GoalEnemyData.Difficulty.LOW))
	GameState.use_item(staff)
	assert_eq(int((GameLoop2.entry_for(inst).get("statuses", {}) as Dictionary).get(&"burn", 0)), 0,
		"nothing was burned")

func test_the_staff_can_be_pointed_at_a_boss() -> void:
	# Same rule as a bomb: a boss is a legal target. Burn's halving is what lands —
	# its way out of the goal is refused on a boss (§13), which is a rule about the
	# goal rather than about what can be set alight.
	var staff: ItemData = Fixtures.give(self, &"staff_of_flame")
	var boss: int = Fixtures.choose_solo(
		_synthetic(&"synthetic_boss", &"action", GoalEnemyData.Difficulty.LOW, true))
	assert_true(GameState.use_item(staff, boss))
	assert_eq(int((GameLoop2.entry_for(boss)["statuses"] as Dictionary).get(&"burn", 0)), 3,
		"the boss is burning")
	assert_eq(GameLoop2.alternatives_for(GameLoop2.entry_for(boss)).size(), 0,
		"and still has no way out of its goal")

func test_the_staffs_burn_stops_at_the_status_cap() -> void:
	# No status is capped since Burn lost its Max (22 Nov 2026); the RULE stays for
	# any that authors one, so the cap is lent for the length of the test.
	var burn_sd: StatusData = Data.get_status(&"burn")
	burn_sd.max_stacks = 3
	var staff: ItemData = Fixtures.give(self, &"staff_of_flame")
	var inst: int = Fixtures.choose_solo(_synthetic(&"synthetic", &"action", GoalEnemyData.Difficulty.LOW))
	GameLoop2.apply_status_to(inst, &"burn", 2)
	assert_true(GameState.use_item(staff, inst))
	assert_eq(int((GameLoop2.entry_for(inst)["statuses"] as Dictionary).get(&"burn", 0)), 3,
		"2 + 3 is still Max: 3")
	burn_sd.max_stacks = 0

# --- the obtain-any picker (RewardScreen.setup_obtain) ---------------------
#
# Reaching into the whole catalogue is a different screen from opening a chest,
# and it used to be drawn as the same one: three of fifty items visible at a time.
# These are about the room it takes and the search that makes fifty scannable.
#
# THE SCREEN OUTLIVED THE RELIC THAT OPENED IT. This was the Wand of Wishing's
# picker; the wand is a WAND now (docs/wands-design.md §5.2) and hands back an
# `obtain_item` request that lands on this same screen. Nothing about the screen
# moved, which is why these tests did not either — only the words around them.

func _obtain_screen() -> RewardScreen:
	var screen := RewardScreen.new()
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child_autofree(screen)
	screen.setup_obtain(Data.reward_item2_pool())
	return screen

func test_the_picker_offers_the_whole_catalog_at_once() -> void:
	var screen: RewardScreen = _obtain_screen()
	assert_eq(screen._choices_box.get_child_count(), Data.reward_item2_pool().size(),
		"every rollable item is on the screen, not a rolled handful")

func test_the_pickers_panel_takes_the_viewport() -> void:
	var screen: RewardScreen = _obtain_screen()
	var chest := RewardScreen.new()
	add_child_autofree(chest)
	chest.setup_chest(2)
	assert_gt(screen._panel.custom_minimum_size.x, chest._panel.custom_minimum_size.x,
		"the catalog is wider than a chest")
	assert_gt(screen._panel.custom_minimum_size.y, chest._panel.custom_minimum_size.y,
		"and taller")
	# …and never past the edge of whatever it is being drawn in. Compared against
	# the design size too, since that is the floor the widening will not go under.
	var room: Vector2 = screen.get_viewport_rect().size.max(RewardScreen.PANEL_SIZE)
	assert_lte(screen._panel.custom_minimum_size.x, room.x, "and still inside the window")
	assert_lte(screen._panel.custom_minimum_size.y, room.y)

func test_the_catalog_is_ordered_rarest_first() -> void:
	var screen: RewardScreen = _obtain_screen()
	# The hover card seeds a plain tooltip of "<name>\n<first line>", so the first
	# line of it is the item's name exactly — matched whole rather than by prefix,
	# since one relic's name can be the start of another's.
	var rarity_of: Dictionary = {}
	for item in Data.reward_item2_pool():
		rarity_of[item.display_name] = int(item.rarity)
	var last: int = 99
	for tile in screen._choices_box.get_children():
		var named: String = String((tile as Control).tooltip_text).split("\n")[0]
		assert_true(rarity_of.has(named), "every tile names an item: %s" % named)
		var here: int = int(rarity_of.get(named, -1))
		assert_true(here <= last, "rarity never climbs back up the list")
		last = here

func test_the_search_narrows_the_catalog_on_name_and_on_description() -> void:
	var screen: RewardScreen = _obtain_screen()
	var whole: int = screen._choices_box.get_child_count()
	screen._filter = "bomb"
	screen._refresh()
	var narrowed: int = screen._choices_box.get_child_count()
	assert_gt(narrowed, 0, "'bomb' finds something")
	assert_lt(narrowed, whole, "and it is fewer than everything")
	# The description counts too: this phrase is in one relic's text and in no
	# relic's name, so a hit can only have come from the description.
	screen._filter = "reroll all non-boss enemies"
	screen._refresh()
	assert_eq(screen._choices_box.get_child_count(), 1,
		"a phrase out of a description finds the one relic that says it")

func test_a_search_that_matches_nothing_says_so_rather_than_going_blank() -> void:
	var screen: RewardScreen = _obtain_screen()
	screen._filter = "zzzznothing"
	screen._refresh()
	assert_eq(screen._choices_box.get_child_count(), 1, "one line, not an empty panel")
	assert_true(screen._choices_box.get_child(0) is Label)

func test_clicking_a_catalog_tile_takes_the_item() -> void:
	var screen: RewardScreen = _obtain_screen()
	var want: ItemData = Data.get_item2(&"anchor")
	assert_not_null(want)
	screen._on_take(want)
	var ids: Array = GameState.inventory.map(func(it): return it.id)
	assert_true(ids.has(&"anchor"), "the wish landed in the pack: %s" % str(ids))

func test_a_chest_is_still_a_chest() -> void:
	# The obtain-any layout must not leak into the ordinary reward screen.
	var chest := RewardScreen.new()
	add_child_autofree(chest)
	chest.setup_chest(2)
	assert_lt(chest._panel.custom_minimum_size.x, RewardScreen.PANEL_SIZE.x,
		"a chest's panel is the pop-up's width, not the catalog's")
	assert_false(chest._search.visible, "no search over two rolled cards")
	assert_eq(chest._sections.size(), 1, "one chest on the screen")
	assert_eq(chest._sections[0]._cards.size(), 2, "two choices, as asked for")

# The owner, 11 Nov 2026: "show the amount of charges on an item when in a chest".
func test_an_item_in_a_chest_wears_its_charges() -> void:
	var charged: ItemData = null
	var plain: ItemData = null
	for it in Data.all_items2():
		if (it as ItemData).is_charged() and charged == null:
			charged = it
		elif not (it as ItemData).is_charged() and (it as ItemData).max_uses <= 0 and plain == null:
			plain = it
	assert_not_null(charged, "the catalogue has a charged item")
	if charged == null:
		return
	assert_eq(ItemDropModal.charge_count(charged), charged.max_charge())
	var badge: Control = ItemDropModal.charge_badge(charged)
	assert_not_null(badge, "a charged item gets the pip")
	assert_true((badge.get_child(0) as Label).text.contains(str(charged.max_charge())),
		"carrying how many charges it holds")
	badge.free()
	assert_null(ItemDropModal.charge_badge(plain), "an item with no charges gets none")

# --- one chest, drawn one way -------------------------------------------------
#
# A chest used to be drawn three ways: the pop-up's cards, this screen's own
# bracketed tiles under "Choose a Reward", and picture-only tiles on the haul.
# They are all `ItemDropModal` now, under one heading.

func test_every_chest_is_named_by_its_size_under_the_gift() -> void:
	assert_eq(ItemDropModal.chest_heading(1), "🎁  Small Chest")
	assert_eq(ItemDropModal.chest_heading(2), "🎁  Medium Chest — take 1 of 2")
	assert_eq(ItemDropModal.chest_heading(3), "🎁  Large Chest — take 1 of 3")
	assert_eq(ItemDropModal.chest_heading(5), "🎁  Huge Chest — take 1 of 5")
	assert_eq(ItemDropModal.chest_heading(4), "🎁  Chest of 4 — take 1 of 4",
		"a count that is no rung of the ladder says the count")
	assert_eq(ItemDropModal.chest_heading(1, "devil_room"), "🎁  Devil Room Small Chest")

# --- one roller, and a reroll on every chest ------------------------------------

func test_the_one_roller_fills_a_chest_with_distinct_items() -> void:
	var got: Array = Data.roll_chest(Fixtures.rng(3), 5)
	assert_eq(got.size(), 5)
	var ids: Dictionary = {}
	for it in got:
		ids[(it as ItemData).id] = true
	assert_eq(ids.size(), 5, "no relic twice in one chest")

func test_a_boss_chest_rolls_only_boss_relics() -> void:
	if Data.boss_item2_pool().is_empty():
		pending("no boss relics authored")
		return
	for it in Data.roll_chest(Fixtures.rng(5), 2, "", true):
		assert_true((it as ItemData).boss, "%s came out of the boss pool" % it.display_name)

func test_the_sacred_orb_reaches_every_chest_through_the_one_roller() -> void:
	# It used to apply on the banked-chest screen alone, which rolled its own.
	# No relic in the catalogue carries the flag today, so one is made for the test.
	var orb := ItemData.new()
	orb.id = &"__orb__"
	orb.reroll_low_rarity = true
	GameState.inventory.append(orb)
	var rng := Fixtures.rng(11)
	for i in range(20):
		for it in Data.roll_chest(rng, 2):
			assert_ne(int((it as ItemData).rarity), ItemData.Rarity.COMMON,
				"a Common is re-drawn, whichever chest asked")
	GameState.inventory.erase(orb)

func test_a_pop_up_chest_spends_a_reroll_and_opens_again_in_place() -> void:
	var kept: int = GameState.reroll_charges
	GameState.reroll_charges = 1
	var pool: Array = Data.reward_item2_pool()
	var asked := [0]
	var host := Control.new()
	add_child_autofree(host)
	var chest := ItemDropModal.open(host, [pool[0], pool[1]], func():
		asked[0] += 1
		return [pool[2], pool[3]])
	assert_not_null(chest._reroll_btn, "a rolled chest has a Reroll button")
	assert_false(chest._reroll_btn.disabled)
	chest._on_reroll()
	assert_eq(asked[0], 1)
	assert_eq(GameState.reroll_charges, 0, "the charge is spent")
	assert_eq(chest.offer(), [pool[2], pool[3]], "and the chest offers what was rolled")
	assert_eq(chest._cards.size(), 2)
	assert_true(chest._reroll_btn.disabled, "nothing left to spend")
	chest._on_reroll()
	assert_eq(asked[0], 1, "no charge, no roll")
	chest.leave()
	GameState.reroll_charges = kept

func test_a_chest_of_named_items_has_no_reroll() -> void:
	var host := Control.new()
	add_child_autofree(host)
	var chest := ItemDropModal.open(host, [Data.reward_item2_pool()[0]])
	assert_null(chest._reroll_btn, "there was no roll to repeat")
	chest.leave()

func test_a_chest_wears_a_star_per_rung_of_its_size() -> void:
	assert_eq(ItemDropModal.chest_rank(1), 0)
	assert_eq(ItemDropModal.chest_rank(2), 1)
	assert_eq(ItemDropModal.chest_rank(3), 2)
	assert_eq(ItemDropModal.chest_rank(4), 2, "between two rungs is the rung below")
	assert_eq(ItemDropModal.chest_rank(5), 3)
	var pool: Array = Data.reward_item2_pool()
	var slot := VBoxContainer.new()
	add_child_autofree(slot)
	var small := ItemDropModal.embed(self, slot, [pool[0]])
	var huge := ItemDropModal.embed(self, slot, pool.slice(0, 5))
	assert_eq(small._stars.size(), 1, "a Small chest has one star")
	assert_eq(huge._stars.size(), 4, "a Huge chest has four")
	small.discard()
	huge.discard()

func test_the_chests_gold_is_one_total_over_them_and_skipping_keeps_it() -> void:
	var before: int = GameState.gold
	var total: int = Data.chest_gold(1) + Data.chest_gold(3)
	var chest := RewardScreen.new()
	add_child_autofree(chest)
	chest.setup_chests([1, 3], [], total)
	assert_true(chest._gold_line.visible, "the gold is said once, over the chests")
	assert_eq(chest._gold_line.text, ItemDropModal.gold_text(total, 2))
	# The PAYOUT's words ("+3 gold"), not the word: a relic in the chest may say
	# gold itself. Dragon Fruit does ("Whenever you obtain any amount of gold"),
	# and a chest that rolled it failed this in CI.
	var payout := RegEx.create_from_string("\\+\\d+ gold")
	for section in chest._sections:
		assert_null(payout.search(Page.text_of(section._body)), "and not again on each chest")
	chest._on_skip()
	assert_eq(GameState.gold, before + total, "a skipped chest still paid its gold")
	GameState.gold = before

func test_a_taken_chest_says_what_was_taken_where_it_stood() -> void:
	var pool: Array = Data.reward_item2_pool()
	var slot := VBoxContainer.new()
	add_child_autofree(slot)
	var chest := ItemDropModal.embed(self, slot, [pool[0]])
	chest.take()
	assert_eq(slot.get_child_count(), 1, "the chest is gone and a line stands in its place")
	assert_string_contains((slot.get_child(0) as Label).text, pool[0].display_name)

func test_the_banked_chest_screen_draws_the_pop_ups_chest() -> void:
	var chest := RewardScreen.new()
	add_child_autofree(chest)
	chest.setup_chests([1, 3])
	assert_eq(chest._sections.size(), 2, "a section per chest")
	for section in chest._sections:
		assert_true(section is ItemDropModal, "each one is the pop-up's own chest")
	assert_eq(chest._sections[0]._cards.size(), 1)
	assert_eq(chest._sections[1]._cards.size(), 3)
	assert_eq(chest._sections[1]._heading(), ItemDropModal.chest_heading(3))

func test_taking_from_one_banked_chest_leaves_the_others_open() -> void:
	var chest := RewardScreen.new()
	add_child_autofree(chest)
	chest.setup_chests([1, 2])
	var closed := [false]
	chest.closed.connect(func(): closed[0] = true)
	var before: int = GameState.inventory.size()
	var second = chest._sections[1]
	chest._sections[0].take()
	assert_eq(GameState.inventory.size(), before + 1, "the relic landed")
	assert_false(closed[0], "one chest is still unanswered")
	assert_false(second.answered_already(), "and it is the same chest it was")
	second.take()
	assert_eq(GameState.inventory.size(), before + 2)
	assert_true(closed[0], "the last answer closes the screen")

func test_a_reroll_replaces_only_the_chests_still_open() -> void:
	var chest := RewardScreen.new()
	add_child_autofree(chest)
	chest.setup_chests([1, 1])
	chest._sections[0].take()
	var charges: int = GameState.reroll_charges
	GameState.reroll_charges = 1
	chest._on_reroll()
	assert_null(chest._sections[0], "the answered chest stays answered")
	assert_not_null(chest._sections[1], "the open one is dealt again")
	assert_eq(chest._sections[1]._cards.size(), 1)
	GameState.reroll_charges = charges

# --- Dragon Fruit / Lucky Fysh: the purse and the pack --------------------
#
# Two relics on two hooks that did not exist before them (§8.1). Both are
# "whenever", so what each test is really pinning is WHICH events count: a payout
# but not a spend for Dragon Fruit, a card entering the pack but not any other
# piece of loot for Lucky Fysh.

func test_dragon_fruit_pays_once_per_payout_not_per_coin() -> void:
	Fixtures.give(self, &"dragon_fruit")
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.change_gold(5)
	assert_eq(GameState.max_hp, 11, "one payout, one Max Health — not five")
	assert_eq(GameState.hp, 11, "and the new point comes filled, like every gain_max_hp")

# Which relics answer a hook is kept until what is held changes
# (GameState._items_answering; the test bot, 10 Dec 2026: every hook asked all
# 2,000 relics of a big pack). A relic taken after the hook was last asked answers
# it the next time, and one that has gone no longer does.
func test_a_relic_answers_a_hook_from_when_it_is_taken_until_it_goes() -> void:
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.change_gold(5)
	assert_eq(GameState.max_hp, 10, "no Fruit held, nothing answers")
	var fruit: ItemData = Fixtures.give(self, &"dragon_fruit")
	GameState.change_gold(5)
	assert_eq(GameState.max_hp, 11, "taken after the hook was asked, it answers")
	GameState.remove_item(fruit)
	var now: int = GameState.max_hp
	GameState.change_gold(5)
	assert_eq(GameState.max_hp, now, "and gone, it no longer does")

func test_dragon_fruit_ignores_gold_going_the_other_way() -> void:
	Fixtures.give(self, &"dragon_fruit")
	GameState.max_hp = 10
	GameState.gold = 20
	GameState.spend_gold(5)
	assert_eq(GameState.max_hp, 10, "spending is not obtaining")
	GameState.change_gold(0)
	assert_eq(GameState.max_hp, 10, "and neither is a payout of nothing")

func test_dragon_fruit_does_not_pay_for_gold_that_was_only_put_back() -> void:
	# `set_gold` is the setter the opening purse and the undo's restore both go
	# through. Neither is gold the player obtained, and a relic that paid on them
	# would turn the undo button into a Max Health press.
	Fixtures.give(self, &"dragon_fruit")
	GameState.max_hp = 10
	GameState.set_gold(50)
	assert_eq(GameState.max_hp, 10, "a number written back is not a payout")

func test_lucky_fysh_pays_when_a_card_enters_the_pack() -> void:
	Fixtures.give(self, &"lucky_fysh")
	GameState.gold = 0
	var card: Dictionary = CardSystem.roll_card_loot()
	if card.is_empty():
		pending("no cards loaded to put in the pack")
		return
	assert_true(GameState.take_loot_entry(card), "the pack had room for it")
	assert_eq(GameState.gold, 1, "Lucky Fysh: +1 Gold for the card")

func test_lucky_fysh_ignores_the_other_four_kinds_of_loot() -> void:
	Fixtures.give(self, &"lucky_fysh")
	GameState.gold = 0
	for kind in ["scroll", "pill", "potion", "wand"]:
		var entry: Dictionary = GameState.roll_loot_entry(kind)
		if entry.is_empty():
			continue
		GameState.take_loot_entry(entry)
	assert_eq(GameState.gold, 0, "a card is a card, and a potion is not one")

func test_lucky_fysh_pays_nothing_for_a_card_the_pack_had_no_room_for() -> void:
	Fixtures.give(self, &"lucky_fysh")
	GameState.gold = 0
	while not GameState.loot_is_full():
		GameState.add_loot("scroll", 1)
	var card: Dictionary = CardSystem.roll_card_loot()
	if card.is_empty():
		pending("no cards loaded to refuse")
		return
	assert_false(GameState.take_loot_entry(card), "the pack is full")
	assert_eq(GameState.gold, 0, "a piece you never took pays nothing")

func test_a_card_can_pay_a_coin_that_pays_a_max_health_but_no_further() -> void:
	# The two relics chain — the card's coin IS a gold gain — and the chain has to
	# stop there. `_on_gold_gained` refuses to re-enter, so a relic that answered
	# gold with gold could not run away with the run.
	Fixtures.give(self, &"lucky_fysh")
	Fixtures.give(self, &"dragon_fruit")
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.gold = 0
	var card: Dictionary = CardSystem.roll_card_loot()
	if card.is_empty():
		pending("no cards loaded to put in the pack")
		return
	GameState.take_loot_entry(card)
	assert_eq(GameState.gold, 1, "the card paid its coin")
	assert_eq(GameState.max_hp, 11, "and the coin paid its Max Health, once")

# --- Rejuvenation Rack / Infusion: the two halves of the Health pool -------
#
# One doubles what arrives IN the container, the other hands over container with
# nothing in it, and the pair is worth testing together because the interesting
# question is where the line between them falls. A heal is Health arriving in a
# pool that already exists; the fill that comes WITH a bigger pool is not one.

func test_the_rack_doubles_a_heal() -> void:
	GameState.max_hp = 40
	GameState.hp = 10
	assert_eq(GameState.heal_multiplier(), 1, "nothing owned yet, so nothing doubles")
	GameState.change_hp(3)
	assert_eq(GameState.hp, 13, "the bare heal is what was asked for")

	Fixtures.give(self, &"rejuvenation_rack")
	assert_eq(GameState.heal_multiplier(), 2, "the Rack doubles healing")
	GameState.change_hp(3)
	assert_eq(GameState.hp, 19, "and 3 lands as 6")

func test_the_rack_reaches_a_heal_it_has_never_heard_of() -> void:
	# Read at GameState.change_hp, the one point every gain in the run funnels
	# through — which is the whole reason a pill, a potion and a relic's report
	# payout all double without knowing the Rack exists.
	Fixtures.give(self, &"rejuvenation_rack")
	GameState.max_hp = 40
	GameState.hp = 10
	EffectSystem.apply({"type": "gain_hp", "value": 4}, {})
	assert_eq(GameState.hp, 18, "an effect-driven heal doubles like any other")

func test_the_rack_leaves_damage_alone() -> void:
	Fixtures.give(self, &"rejuvenation_rack")
	GameState.max_hp = 40
	GameState.hp = 20
	GameState.change_hp(-4)
	assert_eq(GameState.hp, 16, "a doubler of healing is not a doubler of harm")

func test_the_rack_does_not_double_the_health_a_container_arrives_with() -> void:
	# "+4 Max Health" hands over a pool that comes full (§3). That fill is the
	# container, not a heal — a Rack that paid 8 for it would quietly be an item
	# about Max Health relics rather than one about healing.
	Fixtures.give(self, &"rejuvenation_rack")
	GameState.max_hp = 20
	GameState.hp = 8
	Fixtures.give(self, &"mango")                               # gain_max_hp 4
	assert_eq(GameState.max_hp, 24, "the cap rose by what the item said")
	assert_eq(GameState.hp, 12, "and filled the room it made, once")

func test_the_rack_cannot_heal_past_the_pool() -> void:
	Fixtures.give(self, &"rejuvenation_rack")
	GameState.max_hp = 20
	GameState.hp = 18
	GameState.change_hp(2)
	assert_eq(GameState.hp, 20, "doubling into a full pool is still a full pool")

func test_two_racks_quadruple_rather_than_double_twice() -> void:
	# The Sacred Bark rule, for the same reason: "double the effect" applied
	# twice is quadruple, and summing the copies would make the second one the
	# weaker buy.
	Fixtures.give(self, &"rejuvenation_rack")
	Fixtures.give(self, &"rejuvenation_rack")
	assert_eq(GameState.heal_multiplier(), 4)
	GameState.max_hp = 40
	GameState.hp = 10
	GameState.change_hp(2)
	assert_eq(GameState.hp, 18)

func test_infusion_widens_the_pool_on_every_body() -> void:
	# The container WITHOUT the Health in it, paid per kill — so Infusion is a
	# pool that grows all run and never fills itself, which is what makes it a
	# relic that wants a healer beside it.
	Fixtures.give(self, &"infusion")
	GameState.max_hp = 20
	GameState.hp = 20
	TriggerBus.enemy_killed.emit({"enemy": null})
	assert_eq(GameState.max_hp, 21, "one body, one point of room")
	assert_eq(GameState.hp, 20, "and it arrives empty")
	TriggerBus.enemy_killed.emit({"enemy": null})
	assert_eq(GameState.max_hp, 22, "it pays again on the next body")

func test_infusion_pays_for_a_body_beaten_on_the_board() -> void:
	Fixtures.give(self, &"infusion")
	GameState.max_hp = 20
	# A synthetic one-Health body, so the test is about the payout rather than
	# about whatever the enemies2.0 sheet last set the first roster entry to.
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.goal = "Beat it"
	e.health = 1
	e.damage = 1
	e.difficulty = GoalEnemyData.Difficulty.LOW
	var inst: int = Fixtures.choose_solo(e)
	assert_true(GameLoop2.fulfill(inst, true), "the goal was met and the body cleared")
	assert_eq(GameState.max_hp, 21, "a real defeat pays it, not just the signal")

func test_the_rack_can_fill_the_room_infusion_made() -> void:
	# The two relics are the halves of one pool, and the pair only works because
	# Infusion's room is empty: the Rack doubles the heal that fills it.
	Fixtures.give(self, &"infusion")
	Fixtures.give(self, &"rejuvenation_rack")
	GameState.max_hp = 20
	GameState.hp = 20
	TriggerBus.enemy_killed.emit({"enemy": null})
	TriggerBus.enemy_killed.emit({"enemy": null})
	assert_eq(GameState.max_hp, 22, "two bodies, two points of room")
	assert_eq(GameState.hp, 20, "still standing at what it was")
	GameState.change_hp(1)
	assert_eq(GameState.hp, 22, "and one point of healing fills both of them")

# ==========================================================================
# The two Isaac relics added after the seven — Censer and Fanny Pack (§8).
# ==========================================================================

# --- Censer: the front line sits out every extra turn -----------------------
#
# "Enemies in the 2 leftmost columns take no extra turns". An EXTRA turn is one a
# body gets on top of the lost runs that are the board's only clock (§3.2) —
# Predatory Scent's is the one on the roster today (§7.6) — so every test here
# stands a hunter on the board and hands in a game with a status goal unmet.

# One Predatory Scent body at `col`, and a status goal the report will leave
# unmet — the two halves the hunt needs. Returns its instance.
func _hunter_at(col: int) -> int:
	var e: GoalEnemyData = _fighter(2)
	e.abilities = [{"id": &"predatory_scent", "amount": 0, "arg": &"", "text": ""}]
	var inst: int = GameLoop2.spawn_to_stack(e)
	var entry: Dictionary = _entry_of(inst)
	entry["col"] = col
	entry["row"] = 0
	GameState.apply_status(&"marked", 1)
	GameState.hp = 20
	GameState.shields = 0
	GameState.bonus_shields = 0
	return inst

func _hunt(inst: int, res: Dictionary) -> Dictionary:
	var out := {"censed": 0, "swings": 0}
	for a in res["attacks"]:
		if int((a as Dictionary).get("instance", 0)) != inst:
			continue
		if bool((a as Dictionary).get("censed", false)):
			out["censed"] = int(out["censed"]) + 1
		if (a as Dictionary).has("damage"):
			out["swings"] = int(out["swings"]) + 1
	return out

func test_the_censer_holds_the_front_line_out_of_an_extra_turn() -> void:
	var inst: int = _hunter_at(1)
	Fixtures.give(self, &"censer")
	var res: Dictionary = GameLoop2.beat_game(false, [], {"status_goals": []})
	assert_false((res.get("predators", []) as Array).is_empty(), "the hunt was on")
	var seen: Dictionary = _hunt(inst, res)
	assert_eq(int(seen["censed"]), 1, "the body in the front column sat its extra turn out")
	assert_eq(int(seen["swings"]), 0, "and never swung")

func test_without_the_censer_that_same_turn_is_a_swing() -> void:
	# The other half, and the reason the test above is not just describing the
	# board being quiet: the SAME setup without the relic is a hit.
	var inst: int = _hunter_at(1)
	var before: int = GameState.hp
	var res: Dictionary = GameLoop2.beat_game(false, [], {"status_goals": []})
	assert_eq(int(_hunt(inst, res)["swings"]), 1, "the extra turn was a swing")
	assert_lt(GameState.hp, before, "and the player paid for it")

func test_the_censer_leaves_the_bodies_behind_the_front_line_alone() -> void:
	# It is armour, not a global slow: a body still crossing the board spends its
	# extra turn WALKING, and the Censer only reaches the front column.
	var inst: int = _hunter_at(3)
	Fixtures.give(self, &"censer")
	GameLoop2.beat_game(false, [], {"status_goals": []})
	assert_eq(int(_entry_of(inst).get("col", -1)), 2,
		"a body back down the board still closed on the player")

func test_the_censer_reaches_the_second_column_too() -> void:
	# `front_column_slow 2`: the column a body steps into the front line from is
	# held as well, so its extra turn is not a free step into reach.
	assert_eq(Data.get_item2(&"censer").front_column_slow, 2)
	var inst: int = _hunter_at(2)
	Fixtures.give(self, &"censer")
	var res: Dictionary = GameLoop2.beat_game(false, [], {"status_goals": []})
	assert_eq(int(_hunt(inst, res)["censed"]), 1,
		"the body in column 2 sat its extra turn out rather than stepping into reach")

func test_the_censer_does_not_touch_a_lost_runs_turn() -> void:
	# A lost run's turn is the board's own clock, not an extra one.
	Fixtures.give(self, &"censer")
	var inst: int = Fixtures.choose_solo(_fighter(2))
	var entry: Dictionary = _entry_of(inst)
	entry["col"] = 1
	GameState.hp = 20
	GameState.shields = 0
	GameState.bonus_shields = 0
	GameLoop2.attempt_turn()
	assert_eq(GameState.hp, 18, "the front line swung on the lost run as it always does")

# --- Fanny Pack: loot shaken loose onto the floor -------------------------
#
# "50% chance to spawn 1 random loot on the grid when losing health". Two facts
# worth pinning apart: it fires on HEALTH lost (never on a swing the shields ate,
# the same line Piggy Bank walks), and what it pays lands ON THE BOARD rather than
# in the pack — a piece you have to go and stand on.

func test_the_fanny_pack_puts_its_loot_on_the_board_not_in_the_pack() -> void:
	Fixtures.give(self, &"fanny_pack")
	Fixtures.choose_solo(_fighter(1))        # a board to drop onto
	GameState.max_hp = 40
	GameState.hp = 40
	var pack_before: int = GameState.loot.size()
	# 50% a hit, so hit it until the coin lands rather than asserting on one flip.
	var dropped: bool = false
	for _i in range(40):
		GameState.change_hp(-1)
		if not GameLoop2.drop_cells().is_empty():
			dropped = true
			break
	assert_true(dropped, "losing Health enough times shook something loose")
	assert_eq(GameState.loot.size(), pack_before,
		"and it landed on the floor, not in the pack")
	var cell: Vector2i = GameLoop2.drop_cells()[0]
	var held: Dictionary = GameLoop2.drop_at(cell)
	assert_false((held.get("loot", {}) as Dictionary).is_empty(),
		"the square is holding a real piece of loot")

func test_the_fanny_pack_ignores_a_swing_the_shields_ate() -> void:
	Fixtures.give(self, &"fanny_pack")
	Fixtures.choose_solo(_fighter(1))
	GameState.max_hp = 40
	GameState.hp = 40
	GameState.shields = 99
	GameState.bonus_shields = 0
	var res: Dictionary = {}
	for _i in range(40):
		GameLoop2._take_hit(1, res)
	assert_eq(GameState.hp, 40, "the shields took every one of them")
	assert_true(GameLoop2.drop_cells().is_empty(),
		"damage taken is not Health lost, so nothing was shaken loose")

func test_nothing_is_paid_onto_a_board_with_no_room_for_it() -> void:
	# `drop_loot_anywhere` answers OFF_FIELD on a full floor and the grant is
	# quietly dropped. The relic must not throw, and must not put two pieces on
	# one square.
	Fixtures.give(self, &"fanny_pack")
	Fixtures.choose_solo(_fighter(1))
	GameState.max_hp = 80
	GameState.hp = 80
	for _i in range(60):
		GameState.change_hp(-1)
	var cells: Array = GameLoop2.drop_cells()
	assert_eq(cells.size(), _unique(cells).size(), "one piece per square, never two")
	assert_lte(cells.size(), GameLoop2.grid_cols() * GameLoop2.grid_rows(),
		"and never more squares than the board has")

func _unique(cells: Array) -> Array:
	var seen: Array = []
	for c in cells:
		if not seen.has(c):
			seen.append(c)
	return seen

# A stacked body's whole entry (col / row / health), or {} once it is gone — the
# same one-liner test_gameloop2.gd keeps, for the same reason: the stack is a list
# of bare Dictionaries and there is no lookup on the loop that answers by instance.
func _entry_of(instance: int) -> Dictionary:
	for e in GameLoop2.stack:
		if int(e["instance"]) == instance:
			return e
	return {}

# --- identical relics share a tile (PackStrip.stacks) ------------------------
#
# The owner, 5 Dec 2026: "stack identical ones with a ×N count". Every copy is
# still its own item; only the strip draws them as one. A copy with something of
# its own to show — a charge bar, a counter, an upgrade — stays alone. A usable
# relic with no charge stacks by its uses left (the owner, 11 Dec 2026).

func _ids(groups: Array) -> Array:
	return groups.map(func(g): return [String(g[0].id), g.size()])

func test_identical_relics_are_one_stack_in_the_order_first_taken() -> void:
	var heart_a: ItemData = Fixtures.give(self, &"hollow_heart")
	Fixtures.give(self, &"anchor")
	Fixtures.give(self, &"hollow_heart")
	Fixtures.give(self, &"hollow_heart")
	var groups: Array = PackStrip.stacks(GameState.inventory)
	assert_eq(_ids(groups), [["hollow_heart", 3], ["anchor", 1]])
	assert_true(is_same(groups[0][0], heart_a), "the stack is drawn as its first copy")
	var held: int = 0
	for g in groups:
		held += (g as Array).size()
	assert_eq(held, GameState.inventory.size(), "every copy is in exactly one stack")

func test_copies_with_something_of_their_own_never_stack() -> void:
	Fixtures.give(self, &"d6")                      # a charge bar each
	Fixtures.give(self, &"d6")
	Fixtures.give(self, &"charm_of_the_vampire")    # a counter each
	Fixtures.give(self, &"charm_of_the_vampire")
	assert_eq(PackStrip.stacks(GameState.inventory).size(), GameState.inventory.size(),
		"four copies, four tiles")
	var plain: ItemData = Fixtures.give(self, &"hollow_heart")
	var better: ItemData = Fixtures.give(self, &"hollow_heart")
	better.upgrade_level = 1
	assert_eq(PackStrip.stack_key(better), "", "an upgraded copy is a different item now")
	assert_ne(PackStrip.stack_key(plain), "")
	assert_eq(PackStrip.stacks(GameState.inventory).size(), GameState.inventory.size())

# THE USABLE RELICS WITH NO CHARGE (IV Bag, War Paint, Whetstone) stack: their
# Use is always ready, so one button on the stack loses nothing. Copies with
# different uses left are different tiles.
func test_a_usable_relic_with_no_charge_stacks_by_its_uses_left() -> void:
	for id in [&"iv_bag", &"iv_bag", &"war_paint", &"war_paint", &"whetstone", &"whetstone"]:
		Fixtures.give(self, id)
	assert_eq(_ids(PackStrip.stacks(GameState.inventory)),
		[["iv_bag", 2], ["war_paint", 2], ["whetstone", 2]])
	var worn: ItemData = GameState.inventory[2]
	worn.max_uses = 0
	assert_ne(PackStrip.stack_key(worn), PackStrip.stack_key(GameState.inventory[3]),
		"a copy with fewer uses left is not the same item")

func test_the_stacks_one_use_button_spends_one_copy() -> void:
	var ui = Page.build(self)
	Page.open_at_first_offering(ui)
	GameState.inventory.clear()
	var first: ItemData = Fixtures.give(self, &"war_paint")
	Fixtures.give(self, &"war_paint")
	ui._refresh_items()
	await wait_process_frames(2)
	var uses: Array = ui._items_box.find_children("*", "Button", true, false).filter(
		func(b): return b.text.begins_with("Use"))
	assert_eq(uses.size(), 1, "two War Paints, one tile, one Use")
	(uses[0] as Button).pressed.emit()
	await wait_process_frames(2)
	assert_eq(GameState.inventory.filter(func(it): return it.id == &"war_paint").size(), 1,
		"one press spends one copy")
	assert_false(GameState.inventory.has(first), "the copy the tile is drawn as went first")
	assert_eq(PackStrip.stacks(GameState.inventory).size(), 1)

func test_a_stacked_tile_says_how_many_it_stands_for() -> void:
	var pip: Control = PackStrip.count_badge(12)
	var label: Label = pip.find_children("*", "Label", true, false)[0]
	assert_eq(label.text, "×12")
	assert_eq(pip.anchor_top, 0.0, "the TOP-right corner — the bottom-right is the item's own number")
	assert_eq(pip.anchor_right, 1.0)

# --- the counter on the tile ------------------------------------------------
#
# An incremental relic's count is drawn on its own art in the pack (PackStrip,
# Slay the Spire's relic counters, same corner and same reason). What is worth
# pinning is that the badge FITS: it was a rounded plate of 10px text inside a
# 3px margin and a 1px border — about 20px tall on a 34px tile, so the footnote
# covered better than half the picture it was a footnote to.

func _pip_on(item: ItemData) -> Control:
	var strip := PackStrip.new(null, null)
	return strip._counter_badge(item)

func test_only_an_incremental_relic_carries_a_counter() -> void:
	var charm: ItemData = Fixtures.give(self, &"charm_of_the_vampire")
	assert_not_null(_pip_on(charm), "it counts to three, so it shows how far it is")
	# Almost every item, this one: a badge reading 0 on a relic that counts
	# nothing would be a number with no meaning.
	for item in Data.all_items2():
		if not item.is_incremental():
			assert_null(_pip_on(item),
				"%s counts nothing and must draw nothing" % item.id)
			break

func test_the_counter_says_the_number_it_is_on() -> void:
	var charm: ItemData = Fixtures.give(self, &"charm_of_the_vampire")
	_kill_one()
	_kill_one()
	var label: Label = _pip_on(charm).find_children("*", "Label", true, false)[0]
	assert_eq(label.text, "2", "the count, not '2/3' — the threshold is in the text")

func test_the_counter_is_a_pip_the_art_can_afford() -> void:
	var charm: ItemData = Fixtures.give(self, &"charm_of_the_vampire")
	var pip: Control = _pip_on(charm)
	assert_lt(pip.custom_minimum_size.y, float(PackStrip.ITEM_TOKEN) * 0.5,
		"the badge is a footnote to the picture, not half of it")
	assert_eq(pip.custom_minimum_size.x, pip.custom_minimum_size.y,
		"…and a single-digit count is round, not oblong")
	var box: StyleBoxFlat = pip.get_theme_stylebox("panel")
	assert_eq(box.corner_radius_top_left, PackStrip.COUNTER_PIP / 2,
		"a pip is a circle: the radius is half its height")
	assert_eq(box.content_margin_left, 0.0,
		"the plate is the glyph and a hairline, not the glyph and 8px of padding")

func test_the_counter_hangs_off_the_corner_rather_than_standing_on_the_art() -> void:
	var pip: Control = _pip_on(Fixtures.give(self, &"charm_of_the_vampire"))
	assert_eq(pip.anchor_bottom, 1.0, "pinned to the bottom of the tile")
	assert_eq(pip.anchor_right, 1.0, "…and the right of it")
	assert_gt(pip.offset_bottom, 0.0,
		"and pushed PAST that corner, into the tile's own padding")
	assert_eq(pip.offset_right, pip.offset_bottom, "by the same amount both ways")

func test_the_digit_is_centred_in_the_pip() -> void:
	# "The number sits too high" was a Label's line box being taller than its
	# glyph — a left-and-top-aligned Label in a plate that had grown around it.
	var label: Label = _pip_on(Fixtures.give(self, &"charm_of_the_vampire")).find_children(
		"*", "Label", true, false)[0]
	assert_eq(label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER)
	assert_eq(label.vertical_alignment, VERTICAL_ALIGNMENT_CENTER)


# --- Candy Bag (Brotato) -----------------------------------------------------

func _verbs() -> int:
	return GameState.bash + GameState.dash_charges + GameState.push \
		+ GameState.transmute + GameState.scramble

func test_candy_bag_gives_one_verb_after_every_game() -> void:
	var bag: ItemData = Data.get_item2(&"candy_bag")
	assert_not_null(bag)
	assert_eq(String(bag.triggers[0].get("on", "")), "game_beaten", "After Combat ends")
	Fixtures.give(self, &"candy_bag")
	var before: int = _verbs()
	TriggerBus.game_beaten.emit({"game_id": &"rogue"})
	assert_eq(_verbs(), before + 1, "+1 Bash, Dash, Push, Transmute or Scramble")

func test_candy_bags_boss_is_an_unwanted_roll() -> void:
	var bag: ItemData = Data.get_item2(&"candy_bag")
	var roll: Dictionary = bag.triggers[0]["effects"][1]
	assert_eq(String(roll.get("type", "")), "chance")
	assert_eq(int(roll.get("percent", 0)), 10)
	assert_eq(EffectSystem.favour_of(roll["effect"]), Stats.Favour.LOW,
		"Luck makes the boss LESS likely, as it does every bad roll")

func test_spawn_boss_walks_a_boss_onto_the_board() -> void:
	var before: int = GameLoop2.stack.filter(
		func(e): return (e["enemy"] as GoalEnemyData).is_boss()).size()
	EffectSystem.apply({"type": "spawn_boss"}, {})
	var after: int = GameLoop2.stack.filter(
		func(e): return (e["enemy"] as GoalEnemyData).is_boss()).size()
	assert_eq(after, before + 1)

# A CHEST'S CHOICES ARE NOT NEWS UNTIL ONE IS TAKEN (the owner, 22 Nov 2026): the
# "New in the Collection" toast used to name every choice the moment the chest
# opened. They still go into the Collection, quietly; the one taken is announced.
func test_a_chest_announces_only_the_item_taken() -> void:
	var saved_bypass: bool = GameStats.seen_bypass
	var saved_seen: Dictionary = GameStats.seen.duplicate(true)
	GameStats.seen_bypass = false
	GameStats.seen.erase("item")
	var said: Array = []
	var catch := func(text, _c, _i, _k): said.append(String(text))
	Notifications.notified.connect(catch)
	var host := Control.new()
	add_child_autofree(host)
	var pool: Array = Data.reward_item2_pool()
	var chest := ItemDropModal.open(host, [pool[0], pool[1]])
	await wait_frames(2)
	assert_true(said.filter(func(t): return t.contains("New in the Collection")).is_empty(),
		"opening the chest names nothing")
	assert_true(GameStats.is_seen("item", (pool[1] as ItemData).id), "but both are in the Collection")
	chest.take()
	await wait_frames(2)
	var news: Array = said.filter(func(t): return t.contains("New in the Collection"))
	assert_eq(news.size(), 1, "the one taken is announced")
	if news.size() == 1:
		assert_string_contains(String(news[0]), (pool[0] as ItemData).display_name)
	Notifications.notified.disconnect(catch)
	GameStats.seen = saved_seen
	GameStats.seen_bypass = saved_bypass

# PAPER BAG, ROCK BOTTOM, CRICKET'S HEAD: what an owned relic turns on for the
# stats (`stat_mirror`, `stat_floor`, `stat_multipliers`). No relic in the
# catalogue carries one today, so they are made here. The recompute picks them out
# in its one walk of the pack (the test bot, 10 Dec 2026: a second walk for them
# was a third of every recompute in a 5,000-relic run), among relics that turn
# nothing on, and copies multiply.
func test_the_relics_that_turn_a_stat_rule_on_are_found_among_the_rest() -> void:
	var plain: Array = Data.reward_item2_pool().slice(0, 3)
	for it in plain:
		GameState.inventory.append((it as ItemData).duplicate(true))
	GameState._recompute_item_bonuses()
	assert_false(GameState.stat_mirror_active or GameState.stat_floor_active
		or GameState.stat_multiplier_active, "plain relics turn nothing on")
	var floor_relic := ItemData.new()
	floor_relic.id = &"__floor__"
	floor_relic.stat_floor = PackedStringArray(["luck"])
	var mirror := ItemData.new()
	mirror.id = &"__mirror__"
	mirror.stat_mirror = {"luck": ["gold"]}
	var double := ItemData.new()
	double.id = &"__double__"
	double.stat_multipliers = {"luck": 2.0}
	var half_again := ItemData.new()
	half_again.id = &"__half_again__"
	half_again.stat_multipliers = {"luck": 1.5}
	var made: Array = [floor_relic, mirror, double, half_again]
	for it in made:
		GameState.inventory.insert(1, it)
	GameState._recompute_item_bonuses()
	assert_true(GameState.stat_floor_active, "Rock Bottom's floor is on")
	assert_true(GameState.stat_floor_stats.has("luck"), "for the stat it names")
	assert_true(GameState.stat_mirror_active, "Paper Bag's mirror is on")
	assert_true(GameState.stat_multiplier_active, "Cricket's Head's multiplier is on")
	assert_almost_eq(float(GameState.stat_multiplier.get("luck", 0.0)), 3.0, 0.0001,
		"two of them multiply: x2 and x1.5")
	for it in made:
		GameState.inventory.erase(it)
	GameState._recompute_item_bonuses()
	assert_false(GameState.stat_mirror_active or GameState.stat_floor_active
		or GameState.stat_multiplier_active, "and they go off with the relics")
	assert_true(GameState.stat_floor_stats.is_empty() and GameState.stat_multiplier.is_empty())
