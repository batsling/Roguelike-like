extends GutTest

# ENEMY ABILITIES (docs/games-first-redesign.md §7.6) — the second half of what an
# enemy is: what it does with a turn, what rides its swing, and what it leaves
# behind when it dies.
#
# Four layers, in the order one passes through them:
#   1. the CONTENT — the `abilities` sheet loads, every id it authors is one
#      GameLoop2 implements, and every ability an enemy carries is one the sheet
#      has heard of;
#   2. the PARSE — the comma-and-brackets grammar of the enemy `Ability` column,
#      and the arguments it hands the runtime;
#   3. the BOARD — each ability's rule, one test each;
#   4. the WIRING — phases, the graveyard, save/load, and what the screens show.
#
# Every body here is SYNTHETIC. The roster changes, and a test that reached for
# "the enemy with Ranged on it" would be a test about the spreadsheet.

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameState.max_hp = 40
	GameState.hp = 40
	GameState.shields = 0
	GameState.bonus_shields = 0

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

# A synthetic goal-enemy carrying `abilities`, so nothing here moves when the
# sheet does. `abilities` is written the way the generator writes it.
func _enemy(abilities: Array = [], health: int = 1, damage: int = 1) -> GoalEnemyData:
	var e := GoalEnemyData.new()
	e.id = &"synthetic"
	e.display_name = "Synthetic"
	e.goal = "Beat it"
	e.goal_type = &"feat"
	e.damage = damage
	e.health = health
	e.difficulty = GoalEnemyData.Difficulty.LOW
	e.abilities = abilities
	return e

static func _ability(id: StringName, amount: int = 0, arg: StringName = &"",
		text: String = "") -> Dictionary:
	return {"id": id, "amount": amount, "arg": arg, "text": text}

# Put one body on the board at a known cell, with nothing else standing anywhere.
# `spawn_to_stack` rather than `choose_game`, because choose_game also rolls an
# escort out of the authored roster and a stranger in these assertions would make
# them tests about the spreadsheet.
func _put(enemy: GoalEnemyData, cell: Vector2i = Vector2i(1, 0)) -> Dictionary:
	var inst: int = GameLoop2.spawn_to_stack(enemy)
	var entry: Dictionary = GameLoop2.entry_for(inst)
	entry["col"] = cell.x
	entry["row"] = cell.y
	return entry

# One turn of the board, the same beat a lost run buys (§3.2).
func _turn() -> Dictionary:
	return GameLoop2.attempt_turn()

# An enemy off the authored roster with NO abilities of its own — for the two
# tests that need a body `Data` can still find after a save/load round trip, and
# that must not bring a sheet ability into an assertion about a granted one.
func _a_real_enemy() -> GoalEnemyData:
	for e in Data.all_goal_enemies():
		if (e as GoalEnemyData).abilities.is_empty():
			return e
	return Data.all_goal_enemies()[0]

# A selector that names ONE KNOWN ONE-CELL BODY, for the tests whose subject is
# what happens AFTER something is laid.
#
# `tier:low` rolls a RANDOM low-tier body, and `_brood_cell` asks `fits_at`, which
# is about the FOOTPRINT (§7.3): a rolled 1x2 does not fit the single square in
# front of a spawner, so nothing is laid and the turn passes. That is correct
# behaviour — "a spawner with no space simply does not spawn this turn" — but it
# made every assertion here only USUALLY true, failing on roughly the seeds that
# rolled a wide body. The roll itself is not the subject of those tests; the
# payout is. The "nowhere to lay it" case gets its own test below.
#
# Picked out of the roster by shape rather than hardcoded, so a renamed body in
# the sheet doesn't take these tests down with it. No abilities of its own, so a
# sheet ability can never wander into an assertion about a spawned one.
func _one_cell_selector() -> StringName:
	for e in Data.all_goal_enemies():
		var enemy: GoalEnemyData = e
		if (enemy.footprint_rows() == 1 and enemy.footprint_cols() == 1
				and enemy.abilities.is_empty()):
			return StringName("enemy:" + String(enemy.id))
	return &"tier:low"


# === 1. the content =========================================================

func test_the_abilities_sheet_loads() -> void:
	assert_gt(Data.all_abilities().size(), 20, "the catalogue is served")
	var ranged: AbilityData = Data.get_ability(&"ranged")
	assert_not_null(ranged, "and an ability answers to its id")
	assert_eq(ranged.kind, &"attack", "carrying the sheet's Type")
	assert_eq(Array(ranged.params), ["range"], "and its argument shape")

# THE ONE ASSERTION THAT KEEPS THE SPLIT HONEST. The catalogue is data and the
# behaviour is code (see AbilityData), so a row added to the sheet without an
# implementation would ship as a promise on an enemy card that the board never
# keeps. This is what stops that being a silent failure.
func test_every_authored_ability_is_one_the_loop_implements() -> void:
	var missing: Array = []
	for a in Data.all_abilities():
		if not GameLoop2.ABILITY_IDS.has((a as AbilityData).id):
			missing.append(String((a as AbilityData).id))
	assert_eq(missing, [],
		"GameLoop2 implements every row of the abilities sheet — unimplemented: %s"
		% str(missing))

func test_every_ability_the_loop_implements_is_one_the_sheet_authors() -> void:
	var orphans: Array = []
	for id in GameLoop2.ABILITY_IDS:
		if Data.get_ability(id) == null:
			orphans.append(String(id))
	assert_eq(orphans, [],
		"nothing is implemented that has no name, type or description: %s" % str(orphans))

# And the other direction again, one step out: every ability any ENEMY carries is
# one the catalogue can describe. A typo in the sheet's Ability column would
# otherwise draw a blank row on the card.
func test_every_ability_on_the_roster_is_in_the_catalogue() -> void:
	var unknown: Array = []
	for e in Data.all_goal_enemies() + Data.all_bosses():
		for id in (e as GoalEnemyData).ability_ids():
			if Data.get_ability(id) == null and not unknown.has(String(id)):
				unknown.append(String(id))
	assert_eq(unknown, [], "every authored ability resolves: %s" % str(unknown))

func test_a_description_fills_its_arguments_in() -> void:
	var infliction: AbilityData = Data.get_ability(&"infliction")
	var text: String = infliction.describe(2, "Burn")
	assert_eq(text, "On hit: applies 2 Burn to you", "X and Y are substituted")
	assert_false(text.contains(" X "), "and no placeholder survives")

# RANGED (N/A) SAYS "ANY RANGE", not "0 tiles away". The sheet writes N/A where a
# body fires down the whole lane and the generator stores it as 0, so the plain
# substitution printed the rule inverted — a Psychic Horf's card claimed it could
# not reach anything, when in fact nothing is out of its reach.
func test_an_unlimited_range_describes_itself_as_unlimited() -> void:
	var ranged: AbilityData = Data.get_ability(&"ranged")
	var text: String = ranged.describe(0)
	assert_true(text.to_lower().contains("any range"),
		"Ranged (N/A) reads as unlimited: %s" % text)
	assert_false(text.contains("0"), "and never quotes a range of zero: %s" % text)
	assert_eq(ranged.describe(2), "Can attack from up to 2 tiles away",
		"a bracketed range still says the number")

# --- the card adapts to the sheet's numbers (the owner, 20 Dec 2026) -------------

func test_a_plural_follows_the_count() -> void:
	var ranged: AbilityData = Data.get_ability(&"ranged")
	assert_eq(ranged.describe(1), "Can attack from up to 1 tile away", "not \"1 tiles\"")
	assert_string_contains(ranged.describe(3), "3 tiles")

func test_a_tag_reads_as_the_thing_itself() -> void:
	var spawner: AbilityData = Data.get_ability(&"nested_spawner")
	var text: String = spawner.describe(1, "fly tag")
	assert_string_contains(text, "summons 1 fly ")
	assert_false(text.contains("tag"), "the owner: summons 1 fly, not 1 fly tag")

func test_a_tier_says_it_is_a_difficulty() -> void:
	var illusionist: AbilityData = Data.get_ability(&"illusionist")
	assert_eq(illusionist.describe(1, "Random Medium"),
		"Spends its first turn summoning 1 random Medium difficulty enemy, which has Illusion")
	assert_string_contains(illusionist.describe(2, "Random Medium"),
		"2 random Medium difficulty enemies, which have Illusion")

func test_unlimited_range_is_one_short_line() -> void:
	assert_eq(Data.get_ability(&"ranged").describe(0), "Can attack from any range")

func test_bolster_names_its_status() -> void:
	var bolster: AbilityData = Data.get_ability(&"bolster")
	assert_eq(bolster.describe(3, "Speed"), "All other enemies have +3 Speed while it lives")

func test_no_card_shows_a_placeholder() -> void:
	# Every ability as a real enemy carries it: no X, Y or {a|b} reaches the card.
	var re := RegEx.new()
	re.compile("\\b[XY]\\b|\\bXth\\b|[{}|(]")
	for list in [Data.all_goal_enemies(), Data.all_bosses()]:
		for e in list:
			for row in e.abilities:
				var ad: AbilityData = Data.get_ability(StringName(row.get("id", "")))
				if ad == null:
					continue
				var text: String = ad.describe(int(row.get("amount", 0)),
					String(row.get("text", "")))
				assert_null(re.search(text), "%s's %s: %s" % [e.display_name, ad.id, text])

# Every rider in the roster is worded "attacks and deals damage", and that wording
# IS the rule (see _attack_riders). Read off the sentence rather than a list of
# ids, so this is what would catch a new rider authored without it.
func test_the_riders_all_require_the_hit_to_land() -> void:
	for id in [&"infliction", &"hexer", &"lacerator", &"degradation", &"theft",
			&"devour_whole", &"drain"]:
		var a: AbilityData = Data.get_ability(id)
		assert_true(a.needs_damage(), "%s only fires on a hit that lands" % id)


# === 2. the parse ===========================================================
#
# The grammar lives in tools/generate_ability_tres.py, so what is checked here is
# its OUTPUT — the arrays the generator actually wrote into data/.

func test_a_multi_ability_enemy_parsed_into_separate_rows() -> void:
	var dragon: GoalEnemyData = Data.get_boss(&"dragon")
	assert_not_null(dragon, "the Dragon is in the roster")
	assert_eq(dragon.ability_ids(), [&"ranged", &"fireproof", &"infliction"],
		"'Ranged (2), Fireproof, Infliction (1, Burn)' is three abilities")
	assert_eq(dragon.ability_amount(&"ranged", -1), 2, "and the bracketed number is its own")
	assert_eq(dragon.ability_arg(&"infliction"), &"burn", "…as is the status it names")

func test_a_comma_inside_brackets_is_an_argument_and_not_a_second_ability() -> void:
	var slime: GoalEnemyData = Data.get_goal_enemy(&"spike_slime_l")
	assert_eq(slime.ability_ids(), [&"split"], "'Split (2, slime tag)' is ONE ability")
	assert_eq(slime.ability_amount(&"split", -1), 2)
	assert_eq(slime.ability_arg(&"split"), &"tag:slime", "the tag selector is prefixed")

func test_an_omitted_count_is_one_and_an_omitted_range_is_unlimited() -> void:
	# "Hexer" with no brackets deals one curse; "Ranged (N/A)" fires down the whole
	# lane. Those are opposite defaults for the same empty cell, which is exactly
	# why the generator reads the slot rather than the blank.
	var chosen: GoalEnemyData = Data.get_goal_enemy(&"chosen")
	assert_eq(chosen.ability_amount(&"hexer", -1), 1, "a bare Hexer is one curse")
	var horf: GoalEnemyData = Data.get_goal_enemy(&"psychic_horf")
	assert_true(horf.has_ability(&"ranged"), "Psychic Horf is Ranged")
	assert_eq(horf.ability_amount(&"ranged", -1), 0, "and its N/A range parses as 0")


# === 3. the board ===========================================================

# --- buffs ----------------------------------------------------------------

func test_tanky_spawns_with_more_health() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"tanky", 8)]))
	assert_eq(int(entry["health"]), 9, "1 authored + 8 = nine goals to put it down")
	assert_eq(GameLoop2.entry_max_health(entry), 9, "and the ceiling moved with it")

func test_haste_spawns_with_speed() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"haste", 2)]))
	assert_eq(GameLoop2.entry_status_stacks(entry, &"speed"), 2, "two stacks of Speed")
	assert_eq(GameLoop2.enemy_tile_move(entry), 2, "which is two extra columns a step")

func test_invisibility_hides_a_body_until_it_swings() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"invisibility")]))
	assert_true(GameLoop2.entry_hidden(entry), "it lands unseen")
	_turn()
	assert_false(GameLoop2.entry_hidden(entry), "and gives itself away by swinging")
	assert_lt(GameState.hp, 40, "the swing was real either way")

func test_bolster_is_an_aura_that_dies_with_the_body_granting_it() -> void:
	var bishop: Dictionary = _put(_enemy([_ability(&"bolster", 1, &"dexterity", "Dexterity")]),
		Vector2i(2, 0))
	var plain: Dictionary = _put(_enemy(), Vector2i(1, 1))
	assert_eq(GameLoop2.entry_status_stacks(plain, &"dexterity"), 0,
		"the aura is not stacks ON the body…")
	assert_eq(int(GameLoop2.entry_statuses_effective(plain).get(&"dexterity", 0)), 1,
		"…but every reader sees it")
	assert_eq(int(GameLoop2.entry_statuses_effective(bishop).get(&"dexterity", 0)), 0,
		"and a Bolsterer never buffs itself")
	GameLoop2.despawn(int(bishop["instance"]))
	assert_eq(int(GameLoop2.entry_statuses_effective(plain).get(&"dexterity", 0)), 0,
		"kill it and the board loses the aura at once")

# A READ OF THE WHOLE BOARD holds the auras (GameLoop2.hold_auras): the givers are
# found once rather than once a body, which was O(n²) and a quarter-second repaint
# at 92 bodies. Inside the hold the answer is the same, a board that loses a body
# is looked at again, and outside it nothing is kept.
func test_a_held_read_sees_the_same_auras_and_lets_go_after() -> void:
	var bishop: Dictionary = _put(_enemy([_ability(&"bolster", 1, &"dexterity", "Dexterity")]),
		Vector2i(2, 0))
	var plain: Dictionary = _put(_enemy(), Vector2i(1, 1))
	var other: Dictionary = _put(_enemy(), Vector2i(3, 2))
	GameLoop2.hold_auras()
	GameLoop2.hold_auras()   # nested, as the page's repaint holds around the board's
	assert_eq(int(GameLoop2.entry_statuses_effective(plain).get(&"dexterity", 0)), 1,
		"held, the aura is still there")
	assert_eq(int(GameLoop2.entry_statuses_effective(bishop).get(&"dexterity", 0)), 0,
		"and still not on the Bolsterer")
	GameLoop2.despawn(int(bishop["instance"]))
	assert_eq(int(GameLoop2.entry_statuses_effective(plain).get(&"dexterity", 0)), 0,
		"a board that changed size inside the hold is read again")
	GameLoop2.release_auras()
	GameLoop2.release_auras()
	assert_eq(GameLoop2._aura_givers_size, -1, "the last release lets go")
	# Outside a hold, a body that BECOMES a Bolsterer (no change in the board's size)
	# lends its aura on the very next read.
	assert_eq(int(GameLoop2.entry_statuses_effective(other).get(&"strength", 0)), 0)
	GameLoop2.grant_ability(int(plain["instance"]), &"bolster", 2, &"strength", "Strength")
	assert_eq(int(GameLoop2.entry_statuses_effective(other).get(&"strength", 0)), 2)

# A hold is for reads. A body that GAINS an aura inside one leaves the board the
# same size, so the hold would keep answering without it: the release says so.
func test_an_aura_changed_inside_a_hold_is_reported_when_it_ends() -> void:
	var plain: Dictionary = _put(_enemy(), Vector2i(1, 1))
	var other: Dictionary = _put(_enemy(), Vector2i(3, 2))
	GameLoop2.hold_auras()
	assert_eq(int(GameLoop2.entry_statuses_effective(other).get(&"strength", 0)), 0,
		"no aura yet, and the hold keeps that")
	GameLoop2.grant_ability(int(plain["instance"]), &"bolster", 2, &"strength", "Strength")
	GameLoop2.release_auras()
	assert_push_error("an aura hold kept the givers", "the stale hold is reported")

func test_a_hold_with_nothing_changed_in_it_is_quiet() -> void:
	_put(_enemy([_ability(&"bolster", 1, &"dexterity", "Dexterity")]), Vector2i(2, 0))
	var other: Dictionary = _put(_enemy(), Vector2i(3, 2))
	GameLoop2.hold_auras()
	assert_eq(int(GameLoop2.entry_statuses_effective(other).get(&"dexterity", 0)), 1)
	GameLoop2.release_auras()
	assert_push_error_count(0, "a hold that only read says nothing")

# --- resistance ------------------------------------------------------------

func test_fireproof_refuses_burn_and_nothing_else() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"fireproof")]))
	GameLoop2.apply_status_to(int(entry["instance"]), &"burn", 3)
	assert_eq(GameLoop2.entry_status_stacks(entry, &"burn"), 0, "Burn will not stick")
	GameLoop2.apply_status_to(int(entry["instance"]), &"strength", 2)
	assert_eq(GameLoop2.entry_status_stacks(entry, &"strength"), 2,
		"but it is not immune to everything")

# --- attack ----------------------------------------------------------------

func test_ranged_strikes_across_the_gap_it_names() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"ranged", 2)]), Vector2i(3, 0))
	assert_true(GameLoop2.can_strike(entry), "two tiles of gap reaches column 3")
	var far: Dictionary = _put(_enemy([_ability(&"ranged", 2)]), Vector2i(4, 1))
	assert_false(GameLoop2.can_strike(far), "but not column 4")
	var plain: Dictionary = _put(_enemy(), Vector2i(2, 2))
	assert_false(GameLoop2.can_strike(plain), "and a body with no Ranged still walks in")

# A SHOT HITS THE POOP IN FRONT OF IT (docs/locations-design.md §5; the owner,
# 15 Nov 2026): a ranged body with a wall in its lane breaks the wall, not you.
func test_a_ranged_shot_hits_the_poop_in_front_of_it() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"ranged", 3)]), Vector2i(4, 0))
	(entry["enemy"] as GoalEnemyData).damage = 2
	GameLoop2.apply_unit(Vector2i(1, 0), &"poop")
	GameLoop2.apply_unit(Vector2i(2, 0), &"golden_poop")
	var near: int = int(GameLoop2.units[Vector2i(2, 0)]["health"])
	var res := _turn()
	assert_eq(GameState.hp, 40, "the shot never reached you")
	assert_eq(int(GameLoop2.units[Vector2i(2, 0)]["health"]), near - 2,
		"the poop nearest the shooter took it, for what it hits you for")
	assert_true(GameLoop2.units.has(Vector2i(1, 0)), "the one behind it is untouched")
	var walled := false
	for a in res.get("attacks", []):
		walled = walled or bool(a.get("walled", false))
	assert_true(walled, "the turn says where the shot went")

func test_a_ranged_shot_in_another_lane_is_not_stopped() -> void:
	_put(_enemy([_ability(&"ranged", 3)]), Vector2i(4, 0))
	GameLoop2.apply_unit(Vector2i(2, 1), &"poop")
	_turn()
	assert_lt(GameState.hp, 40, "a wall in the next lane is not in the way")

func test_an_unlimited_range_fires_from_the_back_column() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"ranged", 0)]),
		Vector2i(GameLoop2.grid_cols(), 0))
	assert_true(GameLoop2.can_strike(entry), "Ranged (N/A) is the whole lane")
	_turn()
	assert_lt(GameState.hp, 40, "so it is dangerous from the moment it spawns")

# A ranged body gets ONE action a turn like everything else: it shoots OR it
# steps. Before §7.6 the mover ran over everything that had not reached column 1,
# which would have let a sniper swing and close in the same beat.
func test_a_body_that_shot_does_not_also_step() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"ranged", 3)]), Vector2i(4, 0))
	_turn()
	assert_lt(GameState.hp, 40, "it shot")
	assert_eq(int(entry["col"]), 4, "so it did not also walk")

func test_infliction_puts_its_status_on_the_player() -> void:
	_put(_enemy([_ability(&"infliction", 2, &"burn", "Burn")]))
	_turn()
	assert_eq(GameState.status_stacks(&"burn"), 2, "two stacks of Burn came with the hit")

func test_a_shield_stops_the_rider_as_well_as_the_damage() -> void:
	GameState.shields = 1
	_put(_enemy([_ability(&"infliction", 2, &"burn", "Burn")]))
	_turn()
	assert_eq(GameState.hp, 40, "the shield ate the instance")
	assert_eq(GameState.status_stacks(&"burn"), 0,
		"and the rider went with it — that is what 'deals damage' means")

func test_lacerator_hands_over_the_injury_curse() -> void:
	_put(_enemy([_ability(&"lacerator")]))
	_turn()
	assert_true(GameState.has_curse_card(&"injury"), "an Injury card landed in the pack")

func test_hexer_deals_curses_the_run_is_not_already_carrying() -> void:
	_put(_enemy([_ability(&"hexer", 2)]))
	_turn()
	assert_eq(GameState.curse_count(), 2, "two curse cards")
	var ids: Dictionary = {}
	for e in GameState.loot_items:
		ids[String(e.get("id", ""))] = true
	assert_eq(ids.size(), 2, "two distinct ones: %s" % str(ids.keys()))

func test_degradation_destroys_carried_loot() -> void:
	GameState.add_loot("scroll", 3)
	var before: int = GameState.loot_items.size()
	_put(_enemy([_ability(&"degradation", 2)]))
	_turn()
	assert_eq(GameState.loot_items.size(), before - 2, "two pieces eaten")

func test_devour_whole_ends_the_run_and_a_shield_is_the_answer() -> void:
	GameState.shields = 1
	_put(_enemy([_ability(&"devour_whole")]))
	_turn()
	assert_false(GameLoop2.run_over, "a shield stops the instance, so it stops this")
	GameState.shields = 0
	_turn()
	assert_true(GameLoop2.run_over, "past one, no amount of Health matters")

# --- drain -----------------------------------------------------------------
#
# The one rider that takes something killing the body does not give back.

func test_drain_takes_a_verb_off_the_run_for_good() -> void:
	GameState.bash = 3
	_put(_enemy([_ability(&"drain", 2, &"bash", "Bash")]))
	_turn()
	assert_eq(GameState.bash, 1, "two points off, and no body to kill for them back")

func test_drain_reaches_a_verb_that_does_not_live_under_its_own_name() -> void:
	# "Dash" is `dash_charges` on GameState. The drain goes through the same field
	# map the grants do, or it would take two off a field that isn't there.
	GameState.dash_charges = 4
	_put(_enemy([_ability(&"drain", 1, &"dash", "Dash")]))
	_turn()
	assert_eq(GameState.dash_charges, 3)

func test_drain_on_max_health_moves_the_ceiling_and_the_floor_with_it() -> void:
	GameState.max_hp = 20
	GameState.hp = 20
	_put(_enemy([_ability(&"drain", 5, &"max_health", "Max Health")]), Vector2i(1, 0))
	_turn()
	assert_eq(GameState.max_hp, 15, "the ceiling came down")
	assert_lte(GameState.hp, 15, "and Health was clamped under it, not left hanging over")

func test_drain_never_takes_a_run_below_the_floor() -> void:
	# A stat already at 0 is drained for 0 — the rider reports nothing rather than
	# writing a negative — and Max Health stops at 0, never below: a run at 0 Max
	# Health lives on its Shields (GameState.out_of_health, the owner, 21 Nov 2026;
	# it stopped at 1 before that).
	GameState.luck = 0
	GameState.max_hp = 3
	GameState.hp = 3
	_put(_enemy([_ability(&"drain", 9, &"luck", "Luck")]), Vector2i(1, 0))
	_turn()
	assert_eq(GameState.luck, 0, "nothing to take, nothing taken")
	GameLoop2.reset()
	_put(_enemy([_ability(&"drain", 99, &"max_health", "Max Health")]), Vector2i(1, 0))
	_turn()
	assert_eq(GameState.max_hp, 0, "and Max Health bottoms out at zero")

func test_drain_only_fires_on_a_hit_that_lands() -> void:
	# The same contract every other rider keeps — the sheet's wording is "attacks
	# AND DEALS DAMAGE", and a shield means it dealt none.
	GameState.shields = 5
	GameState.bash = 3
	_put(_enemy([_ability(&"drain", 2, &"bash", "Bash")]))
	_turn()
	assert_eq(GameState.bash, 3, "the swing was eaten, so nothing was drained")

# --- entry summon -----------------------------------------------------------

func test_entry_summon_lays_its_escort_on_its_first_turn_and_then_walks() -> void:
	var gate: Dictionary = _put(
		_enemy([_ability(&"entry_summon", 2, _one_cell_selector(), "One Cell")]),
		Vector2i(3, 1))
	var col: int = int(gate["col"])
	_turn()
	assert_eq(GameLoop2.stack_size(), 3, "two escorts, laid beside it")
	assert_eq(int(GameLoop2.entry_for(int(gate["instance"]))["col"]), col,
		"and the first turn was spent on them rather than on closing")
	# …and the SECOND turn is an ordinary one: this is not a spawner, and it does
	# not print a second escort or stand still forever.
	var standing: int = GameLoop2.stack_size()
	_turn()
	assert_eq(GameLoop2.stack_size(), standing, "nothing more is summoned")

# THE PLACEMENT RULE ON ITS OWN, asked of the chooser rather than of the board.
#
# Read off `_adjacent_cells` because by the time a turn has finished resolving, an
# escort laid beside the summoner may already have taken a step of its own — it is
# an ordinary body from the moment it lands, and the board's mover reaches it in
# the same pass on some orders. That is correct, and it makes "is it still next to
# the summoner?" a question about the mover rather than about this ability.
func test_entry_summon_only_ever_offers_squares_next_to_the_summoner() -> void:
	var escort: GoalEnemyData = _enemy()
	var gate: Dictionary = _put(
		_enemy([_ability(&"entry_summon", 1, _one_cell_selector(), "One Cell")]),
		Vector2i(3, 1))
	var at := Vector2i(int(gate["col"]), int(gate["row"]))
	var spots: Array = GameLoop2._adjacent_cells(gate, escort)
	assert_false(spots.is_empty(), "a body in open board has somewhere to lay one")
	for cell in spots:
		assert_lte(absi(int(cell.x) - at.x), 1, "within a column of the summoner")
		assert_lte(absi(int(cell.y) - at.y), 1, "and within a row of it")
		assert_ne(cell, at, "never the square it is standing on")
		assert_true(GameLoop2.fits_at(escort, int(cell.y), int(cell.x), 0),
			"and never one the body would not fit in")

func test_entry_summon_will_not_lay_a_body_on_an_occupied_neighbour() -> void:
	# "If there is space", one square at a time: the cell in front is taken, so it
	# is not among the ones offered, and the escort goes somewhere else.
	var escort: GoalEnemyData = _enemy()
	_put(_enemy([_ability(&"immobile")]), Vector2i(2, 1))
	var gate: Dictionary = _put(
		_enemy([_ability(&"entry_summon", 1, _one_cell_selector(), "One Cell")]),
		Vector2i(3, 1))
	var spots: Array = GameLoop2._adjacent_cells(gate, escort)
	assert_false(spots.has(Vector2i(2, 1)), "the taken square is not on offer")
	assert_false(spots.is_empty(), "and the rest of the ring still is")

func test_an_entry_summon_boxed_in_lays_what_it_can_and_no_more() -> void:
	# "If there is space", applied to a ring rather than to a single square: a body
	# in the back corner has three neighbours, so a summoner asked for five escorts
	# lays three and stops. The turn is spent either way — the intent took it.
	var gate: Dictionary = _put(
		_enemy([_ability(&"entry_summon", 5, _one_cell_selector(), "One Cell")]),
		Vector2i(GameLoop2.grid_cols(), 0))
	var col: int = int(gate["col"])
	_turn()
	assert_lt(GameLoop2.stack_size(), 6, "the corner could not hold five")
	assert_gt(GameLoop2.stack_size(), 1, "but it held some")
	assert_eq(int(GameLoop2.entry_for(int(gate["instance"]))["col"]), col,
		"and the turn went on them regardless")

# --- theft -----------------------------------------------------------------

func test_theft_takes_gold_and_then_runs_for_the_back_edge() -> void:
	GameState.gold = 10
	var entry: Dictionary = _put(_enemy([_ability(&"theft", 2, &"gold", "Gold")]))
	_turn()
	assert_eq(GameState.gold, 8, "two coins gone")
	assert_true(bool(entry["fleeing"]), "and it has stopped being interested in you")
	var was: int = int(entry["col"])
	_turn()
	assert_gt(int(entry["col"]), was, "the getaway is toward the back edge")

func test_killing_a_thief_puts_the_haul_back() -> void:
	GameState.gold = 10
	var entry: Dictionary = _put(_enemy([_ability(&"theft", 3, &"gold", "Gold")]))
	_turn()
	assert_eq(GameState.gold, 7, "it took three")
	GameLoop2.fulfill(int(entry["instance"]))
	# At LEAST the ten it started with, not exactly: clearing a goal also pays the
	# body's own gold (§14), so the haul coming back is the floor here and the
	# kill's own payout sits on top of it.
	assert_gte(GameState.gold, 10, "the three it was holding came back with it")

# A relic leaves the inventory and STOPS WORKING while the thief holds it, and
# comes back when the thief goes down. The lookup on the way back has to reach the
# 2.0 table, which is where every relic a run actually carries lives.
func test_a_stolen_relic_leaves_the_inventory_and_comes_back() -> void:
	# NOT a fragile trinket (§8.1). Those are destroyed the moment an enemy's swing
	# costs the player Health — which is the same swing the theft rides — so the
	# relic would already be gone by the time the thief reached for it, and the
	# test would be measuring the trinket rule instead. (That interaction is
	# correct and rather good: a Lucky Hat cannot be stolen because it does not
	# survive the hit that would have stolen it.)
	#
	# AND NOT A RELIC THAT CHANGES THE BOARD EITHER. This used to take the first
	# non-fragile relic in catalog order and nothing more, which worked only for as
	# long as that happened to be an inert one — and "catalog order" was the order
	# the filesystem handed back `data/items2.0/`, so which relic this test ran on
	# was never the same question twice and was never anybody's decision. Sorting
	# the loader made it Alien Baby, whose `stat_bonuses` give every enemy +1
	# Health: the one `fulfill` below then no longer finishes the thief, so it never
	# died, never dropped its haul, and the test read a live enemy as a broken
	# hand-back. The relic here has to be inert on the board or this is a test about
	# the relic instead of about the theft.
	var template: ItemData = null
	for it in Data.all_items2():
		var relic := it as ItemData
		if not relic.destroyed_by_enemy_damage and relic.stat_bonuses.is_empty():
			template = relic
			break
	assert_not_null(template, "the 2.0 set has an inert relic that survives a hit")
	GameState.add_item(template)
	var held: int = GameState.inventory.size()
	var entry: Dictionary = _put(_enemy([_ability(&"theft", 1, &"item", "Item")]))
	_turn()
	assert_eq(GameState.inventory.size(), held - 1, "it took a relic off you")
	GameLoop2.fulfill(int(entry["instance"]))
	assert_eq(GameState.inventory.size(), held, "and put it back when it went down")

func test_a_thief_that_reaches_the_edge_leaves_with_it() -> void:
	GameState.gold = 10
	var entry: Dictionary = _put(_enemy([_ability(&"theft", 4, &"gold", "Gold")]))
	_turn()                                  # in the front column, so it steals
	assert_eq(GameState.gold, 6, "four coins gone")
	assert_true(bool(entry["fleeing"]), "and it turns to run")
	# Stood on the back column, so the next step is off the board entirely — the
	# same square its getaway would have walked it to over three ordinary turns.
	entry["col"] = GameLoop2.grid_cols()
	_turn()
	assert_eq(GameLoop2.stack_size(), 0, "it got away")
	assert_eq(GameState.gold, 6, "with the money")

# --- movement --------------------------------------------------------------

func test_immobile_never_closes() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"immobile")]), Vector2i(4, 0))
	_turn()
	assert_eq(int(entry["col"]), 4, "a turret stays where it was put")

# The blocker stands in the FRONT COLUMN, where it strikes rather than steps. That
# matters: the mover walks the board front-first, so a blocker anywhere else
# simply gets out of the way on its own and the test would pass without the
# ability ever running.
func test_trample_shoves_a_blocker_out_of_the_way_and_walks_through() -> void:
	var blocker: Dictionary = _put(_enemy(), Vector2i(1, 0))
	var big: Dictionary = _put(_enemy([_ability(&"trample")]), Vector2i(2, 0))
	_turn()
	assert_eq(int(big["col"]), 1, "the trampler took the cell")
	assert_true(int(blocker["col"]) != 1 or int(blocker["row"]) != 0,
		"and whatever was in it is somewhere else now")

func test_a_body_without_trample_stalls_behind_the_same_blocker() -> void:
	_put(_enemy(), Vector2i(1, 0))
	var stuck: Dictionary = _put(_enemy(), Vector2i(2, 0))
	_turn()
	assert_eq(int(stuck["col"]), 2, "a body in the way is still a wall to everything else")

func test_agile_slips_into_the_next_lane_when_the_way_ahead_is_blocked() -> void:
	_put(_enemy(), Vector2i(1, 0))
	var thief: Dictionary = _put(_enemy([_ability(&"agile")]), Vector2i(2, 0))
	_turn()
	assert_eq(int(thief["col"]), 1, "it still went forward…")
	assert_ne(int(thief["row"]), 0, "…but round the outside")

func test_agile_walks_straight_ahead_when_it_can() -> void:
	# "If necessary" is the whole of it: a clear lane is walked down, not danced
	# across, or the two thieves would wander off their own lanes for no reason.
	var thief: Dictionary = _put(_enemy([_ability(&"agile")]), Vector2i(3, 1))
	_turn()
	assert_eq(int(thief["col"]), 2)
	assert_eq(int(thief["row"]), 1, "same lane")

# --- intents ---------------------------------------------------------------

func test_defensive_stance_spends_the_first_turn_on_dexterity() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"defensive_stance", 2)]), Vector2i(3, 0))
	_turn()
	assert_eq(GameLoop2.entry_status_stacks(entry, &"dexterity"), 2, "it braced")
	assert_eq(int(entry["col"]), 3, "instead of moving")
	assert_eq(GameState.hp, 40, "or attacking")
	_turn()
	assert_eq(int(entry["col"]), 2, "and walks normally from the next turn")

# Only the FIRST turn is spent. Every turn after, the +1 rides a turn the body
# also walks or swings on — a Ritual that spent every turn stacking would never
# attack, and the Strength it was piling up would never be spent on anything.
func test_ritual_spends_its_first_turn_and_then_grows_while_it_walks() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"ritual")]), Vector2i(3, 0))
	_turn()
	assert_eq(GameLoop2.entry_status_stacks(entry, &"strength"), 0, "the first turn is nothing")
	assert_eq(int(entry["col"]), 3, "and it stands still to do it")
	_turn()
	assert_eq(GameLoop2.entry_status_stacks(entry, &"strength"), 1, "then +1 a turn…")
	assert_eq(int(entry["col"]), 2, "…on a turn it also closes on you")
	_turn()
	assert_eq(GameLoop2.entry_status_stacks(entry, &"strength"), 2)
	assert_eq(GameLoop2.enemy_damage(entry), 3, "which is what the Strength is for")

func test_a_spawner_puts_a_body_in_front_of_it_and_never_moves() -> void:
	var carcass: Dictionary = _put(
		_enemy([_ability(&"nested_spawner", 1, _one_cell_selector(), "One Cell")]),
		Vector2i(3, 0))
	_turn()
	assert_eq(GameLoop2.stack_size(), 2, "one body laid")
	assert_eq(int(carcass["col"]), 3, "and the spawner stayed where it was")

# The other half of the same rule, asserted on purpose rather than met by accident
# on the seeds that rolled a wide body: "in the row in front of it, IF THERE IS
# SPACE". Here the square in front is already taken, so there is nowhere to lay
# anything and the turn passes — the spawner still does not move, because the
# intent spent it either way (§7.4).
func test_a_spawner_with_nowhere_to_lay_a_body_lays_nothing() -> void:
	# The blocker is Immobile so it is still standing in that square when the
	# spawner takes its turn, whichever order the board walks the two bodies in.
	_put(_enemy([_ability(&"immobile")]), Vector2i(2, 0))
	var carcass: Dictionary = _put(
		_enemy([_ability(&"nested_spawner", 1, _one_cell_selector(), "One Cell")]),
		Vector2i(3, 0))
	_turn()
	assert_eq(GameLoop2.stack_size(), 2, "the square in front was taken, so nothing was laid")
	assert_eq(int(carcass["col"]), 3, "and a spawner never moves")

func test_necromancy_raises_this_runs_dead_and_marks_them_undead() -> void:
	var victim: GoalEnemyData = _enemy()
	victim.id = &"the_dead"
	victim.display_name = "The Dead"
	var body: Dictionary = _put(victim, Vector2i(1, 1))
	GameLoop2.fulfill(int(body["instance"]))
	assert_eq(GameLoop2.graveyard.size(), 1, "something has died")

	var morana: Dictionary = _put(_enemy([_ability(&"necromancy", 1)]), Vector2i(3, 0))
	_turn()
	assert_eq(GameLoop2.stack_size(), 2, "and it came back")
	for entry in GameLoop2.stack:
		if int(entry["instance"]) == int(morana["instance"]):
			continue
		assert_eq((entry["enemy"] as GoalEnemyData).id, &"the_dead", "the same body")
		assert_true(GameLoop2.entry_has_tag(entry, &"undead"), "raised as undead")

func test_necromancy_on_an_empty_graveyard_does_nothing_at_all() -> void:
	var morana: Dictionary = _put(_enemy([_ability(&"necromancy", 1)]), Vector2i(3, 0))
	_turn()
	assert_eq(GameLoop2.stack_size(), 1, "nothing has died, so nothing is raised")
	assert_eq(int(morana["col"]), 3, "and it still spends the turn standing there")

func test_an_illusionist_makes_copies_that_die_with_it() -> void:
	var obscura: Dictionary = _put(
		_enemy([_ability(&"illusionist", 2, _one_cell_selector(), "One Cell")]), Vector2i(3, 0))
	_turn()
	assert_eq(GameLoop2.stack_size(), 3, "two illusions stood up")
	for entry in GameLoop2.stack:
		if int(entry["instance"]) != int(obscura["instance"]):
			assert_true(GameLoop2.entry_has_ability(entry, &"illusion"),
				"and each of them knows what it is")
	GameLoop2.fulfill(int(obscura["instance"]))
	assert_eq(GameLoop2.stack_size(), 0, "kill the real one and the copies pop")

func test_melee_ally_buff_walks_to_an_ally_and_buffs_it() -> void:
	var friend: Dictionary = _put(_enemy(), Vector2i(2, 0))
	var bot: Dictionary = _put(_enemy([_ability(&"melee_ally_buff", 1, &"speed", "Speed")]),
		Vector2i(2, 1))
	assert_eq(GameLoop2.entry_status_stacks(friend, &"speed"), 0)
	_turn()
	assert_eq(GameLoop2.entry_status_stacks(friend, &"speed"), 1, "standing next to it, it buffs")
	assert_eq(int(bot["col"]), 2, "and spends its turn doing it")

# --- ruthless --------------------------------------------------------------

# Both bodies stand BACK from the front line, so nothing in this test can swing at
# the player and the only thing that happens is the one being tested.
func test_ruthless_eats_through_its_own_side_to_get_at_you() -> void:
	var victim: Dictionary = _put(_enemy(), Vector2i(2, 0))
	_put(_enemy([_ability(&"ruthless"), _ability(&"devour_whole")], 1, 3), Vector2i(3, 0))
	_turn()
	assert_true(GameLoop2.entry_for(int(victim["instance"])).is_empty(),
		"the body in front is gone")
	assert_eq(GameState.hp, 40, "and it spent the turn on that, not on you")

func test_a_body_eaten_by_another_pays_nothing() -> void:
	var gold: int = GameState.gold
	_put(_enemy(), Vector2i(2, 0))
	_put(_enemy([_ability(&"ruthless"), _ability(&"devour_whole")]), Vector2i(3, 0))
	_turn()
	assert_eq(GameState.gold, gold, "no gold — the same rule as a bombed body")
	assert_eq(GameLoop2.chest_points, 0, "and no chest point")

func test_ruthless_swings_at_the_player_when_it_can_reach_them() -> void:
	_put(_enemy([_ability(&"ruthless"), _ability(&"devour_whole")]), Vector2i(1, 0))
	_turn()
	assert_true(GameLoop2.run_over, "nothing was in the way, so it came for you")

# --- death -----------------------------------------------------------------

func test_aftermath_leaves_its_tile_on_the_square_it_died_on() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"aftermath", 0, &"fire", "Fire")]),
		Vector2i(2, 1))
	GameLoop2.fulfill(int(entry["instance"]))
	var tile: TileEffectData = GameLoop2.tile_at(Vector2i(2, 1))
	assert_not_null(tile, "there is fire where it fell")
	assert_eq(tile.id, &"fire")

func test_split_puts_new_bodies_up_when_it_goes_down() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"split", 2, &"tier:low", "Random Low")]),
		Vector2i(2, 1))
	GameLoop2.fulfill(int(entry["instance"]))
	assert_eq(GameLoop2.stack_size(), 2, "two took its place")

# "…that don't have Split" (the sheet, 23 Oct): what a Split spawns is never an
# enemy that splits, so a slime never comes apart into more splitters.
func test_a_split_never_spawns_a_splitter() -> void:
	for _i in range(20):
		GameLoop2.reset()
		var entry: Dictionary = _put(_enemy([_ability(&"split", 2, &"tag:slime", "slime tag")]),
			Vector2i(2, 1))
		GameLoop2.fulfill(int(entry["instance"]))
		assert_gt(GameLoop2.stack_size(), 0, "it split into slimes")
		for piece in GameLoop2.stack:
			assert_false((piece["enemy"] as GoalEnemyData).ability_ids().has(&"split"),
				"%s does not split" % (piece["enemy"] as GoalEnemyData).display_name)

func test_a_split_naming_itself_spawns_nothing() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"split", 2, &"self", "Itself")]),
		Vector2i(2, 1))
	GameLoop2.fulfill(int(entry["instance"]))
	assert_eq(GameLoop2.stack_size(), 0, "a splitter can only spawn more splitters, so none")

# A bomb never reaches `_defeat`, which is why the death abilities hang off the
# damage resolver instead. A bombed slime still splits.
func test_the_death_abilities_fire_for_a_bomb_too() -> void:
	GameState.bombs = 1
	var entry: Dictionary = _put(_enemy([_ability(&"split", 1, &"tier:low", "Random Low")]),
		Vector2i(2, 1))
	GameLoop2.bomb(int(entry["instance"]))
	assert_eq(GameLoop2.stack_size(), 1, "the bomb killed it and the split still happened")

func test_undying_brings_a_body_back_at_the_start_of_the_next_game() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"undying", 1)]), Vector2i(1, 0))
	GameLoop2.fulfill(int(entry["instance"]))
	assert_eq(GameLoop2.stack_size(), 0, "it went down…")
	assert_eq(GameLoop2.pending_revivals.size(), 1, "…owing the board one")
	GameLoop2.choose_game(_enemy())
	var back: Array = GameLoop2.stack.filter(
		func(e): return (e["enemy"] as GoalEnemyData).has_ability(&"undying"))
	assert_eq(back.size(), 1, "and stood back up when the next game started")
	assert_eq(int(back[0]["revives"]), 0, "having spent its last revive")

func test_fading_dies_when_its_combats_run_out() -> void:
	_put(_enemy([_ability(&"fading", 2)]), Vector2i(4, 0))
	GameLoop2.beat_game()
	assert_eq(GameLoop2.stack_size(), 1, "one game gone")
	GameLoop2.beat_game()
	assert_eq(GameLoop2.stack_size(), 0, "and the second is the last of it")

func test_a_faded_body_pays_nothing() -> void:
	var gold: int = GameState.gold
	_put(_enemy([_ability(&"fading", 1)]), Vector2i(4, 0))
	GameLoop2.beat_game()
	assert_eq(GameState.gold, gold, "nobody did its goal, so nothing was earned")

# --- predatory scent -------------------------------------------------------

func test_predatory_scent_takes_an_extra_turn_on_an_unmet_status_goal() -> void:
	# Marked is the roster's claimable player-side row (§13), so carrying one is
	# what "if they have one" means.
	GameState.apply_status(&"marked", 1)
	assert_false(GameState.status_objectives().is_empty(), "there is a goal to miss")
	var entry: Dictionary = _put(_enemy([_ability(&"predatory_scent")]), Vector2i(3, 0))
	GameLoop2.beat_game(false, [], {"status_goals": []})
	assert_eq(int(entry["col"]), 2, "the extra turn walked it one column closer")

func test_nothing_is_hunted_when_the_player_has_no_status_goal_at_all() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"predatory_scent")]), Vector2i(3, 0))
	GameLoop2.beat_game(false, [], {"status_goals": []})
	assert_eq(int(entry["col"]), 3,
		"out in the wilds a reported game hands the board nothing (§7.4)")


# === 4. the wiring ==========================================================

func test_a_summoned_body_is_an_ordinary_body_and_pays_out() -> void:
	var spawner: Dictionary = _put(
		_enemy([_ability(&"nested_spawner", 1, _one_cell_selector(), "One Cell")]),
		Vector2i(3, 0))
	_turn()
	var brood: Dictionary = {}
	for entry in GameLoop2.stack:
		if int(entry["instance"]) != int(spawner["instance"]):
			brood = entry
	assert_false(brood.is_empty(), "something was laid")
	var gold: int = GameState.gold
	GameLoop2.fulfill(int(brood["instance"]))
	assert_gt(GameState.gold, gold, "and clearing its goal paid like anything else")

func test_the_graveyard_records_every_death_however_it_happened() -> void:
	GameState.bombs = 1
	var goal: Dictionary = _put(_enemy(), Vector2i(1, 0))
	var bombed: Dictionary = _put(_enemy(), Vector2i(1, 1))
	GameLoop2.fulfill(int(goal["instance"]))
	GameLoop2.bomb(int(bombed["instance"]))
	assert_eq(GameLoop2.graveyard.size(), 2,
		"a goal and a bomb both put a face in the list")

func test_a_body_that_merely_leaves_the_board_is_not_dead() -> void:
	var entry: Dictionary = _put(_enemy(), Vector2i(1, 0))
	GameLoop2.despawn(int(entry["instance"]))
	assert_eq(GameLoop2.graveyard.size(), 0, "despawning is not dying")

func test_phases_carry_their_own_goal_and_their_own_picture() -> void:
	var boss: GoalEnemyData = Data.get_boss(&"guillatina")
	assert_not_null(boss, "the multi-phase boss is in the roster")
	assert_eq(boss.phase_count(), 3, "three bodies deep")
	assert_ne(boss.goal_at(0), boss.goal_at(1), "each phase asks for something else")
	assert_not_null(boss.image_at(2), "and looks like something else")

func test_a_revived_boss_steps_to_the_next_phase() -> void:
	var boss: GoalEnemyData = Data.get_boss(&"guillatina")
	if boss == null:
		pending("the run did not reach this case (boss == null)")
		return
	var entry: Dictionary = _put(boss, Vector2i(1, 0))
	assert_eq(GameLoop2.entry_goal(entry), boss.goal_at(0), "it starts as itself")
	GameLoop2.fulfill(int(entry["instance"]))
	GameLoop2.choose_game(_enemy())
	var back: Dictionary = {}
	for e in GameLoop2.stack:
		if (e["enemy"] as GoalEnemyData).id == boss.id:
			back = e
	assert_false(back.is_empty(), "it came back")
	assert_eq(GameLoop2.entry_phase(back), 1, "one phase on")
	assert_eq(GameLoop2.entry_goal(back), boss.goal_at(1), "asking for the next thing")

# Granted abilities are what makes the save interesting: an Illusion was never
# authored on the body carrying it, so a reload that rebuilt from the sheet would
# resurrect the summoner's copies as ordinary enemies that outlive it.
func test_the_runtime_ability_list_survives_a_save() -> void:
	# A REAL enemy, because a save names a body by id and looks it up again on load
	# — the synthetic ones the rest of this file uses have no row in the catalogue
	# to come back from, which is correct and is not what this test is about.
	var entry: Dictionary = _put(_a_real_enemy(), Vector2i(2, 0))
	GameLoop2.grant_ability(int(entry["instance"]), &"illusion")
	var saved: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	GameLoop2.restore(saved)
	assert_eq(GameLoop2.stack_size(), 1)
	assert_true(GameLoop2.entry_has_ability(GameLoop2.stack[0], &"illusion"),
		"the granted ability came back with it")

func test_the_graveyard_and_what_undying_owes_survive_a_save() -> void:
	var entry: Dictionary = _put(_a_real_enemy(), Vector2i(1, 0))
	# Granted rather than authored, so this stays a test about the SAVE and not
	# about which enemy the sheet happens to have put Undying on.
	GameLoop2.grant_ability(int(entry["instance"]), &"undying", 1)
	GameLoop2.fulfill(int(entry["instance"]))
	var saved: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	GameLoop2.restore(saved)
	assert_eq(GameLoop2.graveyard.size(), 1, "the dead are still dead")
	assert_eq(GameLoop2.pending_revivals.size(), 1, "and one of them is still owed back")

# --- what the screens say ---------------------------------------------------

func test_the_board_marks_a_body_that_has_an_ability() -> void:
	assert_true(GameLoop2.entry_has_abilities(_put(_enemy([_ability(&"ranged", 2)]))),
		"⚠ goes on this one")
	assert_false(GameLoop2.entry_has_abilities(_put(_enemy(), Vector2i(1, 1))),
		"and not on this one")

# SCROLLING THE FALLEN IS NOT DISMISSING IT. The panel closes on a click on its
# dimmer, and a mouse WHEEL is an InputEventMouseButton too — so once the list
# stopped scrolling (the bottom of a long graveyard, or a short one that never
# scrolled at all) the wheel fell through to the dimmer and shut the panel under
# the player mid-read.
func test_the_fallen_panel_does_not_close_when_you_scroll_to_the_bottom() -> void:
	var goal: Dictionary = _put(_a_real_enemy(), Vector2i(1, 0))
	GameLoop2.fulfill(int(goal["instance"]))
	var panel := GraveyardPanel.new()
	add_child_autofree(panel)
	panel.setup()
	await wait_frames(1)

	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	panel.gui_input.emit(wheel)
	await wait_frames(1)
	assert_true(is_instance_valid(panel), "the wheel left the panel standing")

	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	panel.gui_input.emit(click)
	await wait_frames(2)
	assert_false(is_instance_valid(panel), "and a real click still closes it")

func test_the_hover_and_the_card_read_the_abilities_off_the_body() -> void:
	var entry: Dictionary = _put(_enemy([_ability(&"ranged", 3)]))
	GameLoop2.grant_ability(int(entry["instance"]), &"illusion")
	var lines: Array = GameLoop2.ability_lines(entry)
	assert_eq(lines.size(), 2, "the authored one and the granted one")
	var names: Array = []
	for row in lines:
		names.append(String(row["name"]))
	assert_true(names.has("Illusion"),
		"an illusion is named, which is the whole point of naming them: %s" % str(names))
	assert_true(String(lines[0]["text"]).contains("3"), "and the arguments are filled in")


# === 8. the sheet's Effect column is the behaviour ==========================
#
# The column was empty in all 31 rows and every ability was a branch keyed by id,
# which made abilities the one content type whose behaviour was not authored
# upstream. These pin the new contract from both sides: nothing may be authored
# that the loop cannot run, and nothing may be run that the sheet did not author.

func test_every_ability_authors_an_effect() -> void:
	var blank: Array = []
	for a in Data.all_abilities():
		var ability: AbilityData = a
		if ability.effect.strip_edges() == "" or ability.triggers.is_empty():
			blank.append(String(ability.id))
	assert_eq(blank, [],
		"an ability with an empty Effect is one the board does nothing for: %s"
		% str(blank))

# THE SEAM, CHECKED. The generator refuses to WRITE an op outside its own list;
# this is the same check from the engine's side, so the two lists cannot drift
# apart without the suite saying which way.
func test_every_authored_op_is_one_the_loop_implements() -> void:
	var unknown: Array = []
	for a in Data.all_abilities():
		var ability: AbilityData = a
		for when in ability.triggers:
			for spec in (ability.triggers[when] as Array):
				var op: StringName = StringName((spec as Dictionary).get("op", &""))
				if not GameLoop2.ABILITY_OPS.has(op) and not unknown.has(String(op)):
					unknown.append(String(op))
	assert_eq(unknown, [],
		"an op nothing implements is a silent no-op on the board: %s" % str(unknown))

func test_every_trigger_is_one_the_loop_fires() -> void:
	var known := [&"spawn", &"first_turn", &"turn", &"hit", &"death", &"passive"]
	var stray: Array = []
	for a in Data.all_abilities():
		for when in (a as AbilityData).triggers:
			if not known.has(StringName(when)) and not stray.has(String(when)):
				stray.append(String(when))
	assert_eq(stray, [], "a trigger nothing fires never runs: %s" % str(stray))

# X AND Y ARE THE BODY'S, NOT THE CATALOGUE'S. One authored row has to serve
# "Infliction (2, Burn)" and "Infliction (1, Stun)", which is the whole reason the
# substitution happens at the body.
func test_an_effects_arguments_come_off_the_body_carrying_it() -> void:
	var burn: Dictionary = _put(_enemy([_ability(&"infliction", 2, &"burn", "Burn")]))
	var ops: Array = GameLoop2.entry_ops_at(burn, &"hit")
	assert_eq(ops.size(), 1, "one hit op")
	assert_eq((ops[0] as Dictionary)["op"], &"apply_status")
	assert_eq((ops[0] as Dictionary)["args"], [&"burn", 2],
		"Y became this body's status and X its count")
	var stun: Dictionary = _put(_enemy([_ability(&"infliction", 1, &"stun", "Stun")]),
		Vector2i(2, 0))
	var other: Array = GameLoop2.entry_ops_at(stun, &"hit")
	assert_eq((other[0] as Dictionary)["args"], [&"stun", 1],
		"and the SAME authored row reads differently on a different body")

# The passives are asked as "does this body declare the op", not "is it this
# ability" — which is what makes a second ability that also stops a body moving a
# sheet row and nothing else.
func test_a_passive_is_read_off_the_op_and_not_off_the_id() -> void:
	var host: Dictionary = _put(_enemy([_ability(&"immobile")]))
	assert_true(GameLoop2.entry_has_op(host, &"no_move"), "Immobile declares no_move")
	var walker: Dictionary = _put(_enemy([]), Vector2i(2, 0))
	assert_false(GameLoop2.entry_has_op(walker, &"no_move"),
		"and a body with no abilities declares nothing")


# === 9. Restless Remains ====================================================
#
# "On Health depletion, will leave a corpse with 1 Max Health that will revive in
# its current tile on game completion unless fully defeated."
#
# It is NOT Undying, and every test here is about that difference: Undying owes
# the board a body back next game at the far column, while this leaves something
# lying where it fell that gets up when you finish — unless you put it down.

func _restless() -> GoalEnemyData:
	return _enemy([_ability(&"restless_remains")], 1, 1)

func test_a_felled_body_leaves_a_corpse_where_it_stood() -> void:
	var at := Vector2i(2, 0)
	var body: Dictionary = _put(_restless(), at)
	GameLoop2.fulfill(int(body.get("instance", 0)))
	assert_eq(GameLoop2.stack_size(), 1, "something is still standing there")
	var corpse: Dictionary = GameLoop2.stack[0]
	assert_true(bool(corpse.get("corpse", false)), "and it is a corpse")
	assert_eq(int(corpse.get("col", -1)), at.x, "on the square it fell on")
	assert_eq(int(corpse.get("row", -1)), at.y)
	assert_eq(int(corpse.get("max_health", 0)), 1, "with 1 Max Health, as authored")

# A CORPSE IS INERT. It neither closes nor swings — a corpse that still hit you
# would be Undying with extra steps.
func test_a_corpse_neither_moves_nor_swings() -> void:
	var body: Dictionary = _put(_restless(), Vector2i(1, 0))
	GameLoop2.fulfill(int(body.get("instance", 0)))
	var corpse: Dictionary = GameLoop2.stack[0]
	assert_false(GameLoop2.can_strike(corpse),
		"it is at the front line and still does not swing")
	var col_before: int = int(corpse.get("col", 0))
	var hp_before: int = GameState.hp
	_turn()
	assert_eq(int(GameLoop2.stack[0].get("col", 0)), col_before, "it did not close")
	assert_eq(GameState.hp, hp_before, "and it did not hit you")

func test_a_corpse_gets_back_up_when_the_game_is_completed() -> void:
	# TWO GOALS TO PUT IT DOWN, so "back to full" is a number that can be told
	# apart from the corpse's 1. On a one-health body both are 1 and the assertion
	# below would pass on a corpse that never healed.
	var tough: GoalEnemyData = _enemy([_ability(&"restless_remains")], 2, 1)
	var body: Dictionary = _put(tough, Vector2i(2, 0))
	var inst: int = int(body.get("instance", 0))
	GameLoop2.fulfill(inst)
	GameLoop2.fulfill(inst)
	assert_true(bool(GameLoop2.stack[0].get("corpse", false)), "lying down")
	assert_eq(int(GameLoop2.stack[0].get("max_health", 0)), 1,
		"and knocked down to the corpse's 1")
	var res: Dictionary = GameLoop2.beat_game()
	assert_eq((res.get("risen", []) as Array).size(), 1,
		"the resolve log says it got up rather than leaving it to be noticed")
	var risen: Dictionary = GameLoop2.stack[0]
	assert_false(bool(risen.get("corpse", false)), "it is a body again")
	# BACK TO FULL. The corpse's 1 was the price of leaving it lying there, not a
	# permanent wound — a body that gets up is as hard to put down as one that
	# walked on.
	assert_eq(int(risen.get("max_health", 0)), GameLoop2.effective_health(tough),
		"back to what it walked on with, not still on the corpse's 1")

func test_a_corpse_that_is_fully_defeated_does_not_come_back() -> void:
	var body: Dictionary = _put(_restless(), Vector2i(2, 0))
	GameLoop2.fulfill(int(body.get("instance", 0)))
	var corpse: Dictionary = GameLoop2.stack[0]
	# "Unless fully defeated" — putting the corpse down is what ends it, and it
	# must not leave a corpse of its own or a Skeleton Cat could never be killed.
	GameLoop2.fulfill(int(corpse.get("instance", 0)))
	assert_eq(GameLoop2.stack_size(), 0, "nothing is left lying there")
	GameLoop2.beat_game()
	assert_eq(GameLoop2.stack_size(), 0, "and nothing gets up at the end of the game")

# A body killed before it ever stood anywhere has no tile to lie in, and "revive
# in its current tile" has no answer for it.
func test_a_body_that_never_reached_the_board_leaves_nothing() -> void:
	var inst: int = GameLoop2.spawn_to_stack(_restless())
	var entry: Dictionary = GameLoop2.entry_for(inst)
	entry["col"] = GameLoop2.offgrid_col()
	GameLoop2.fulfill(inst)
	assert_eq(GameLoop2.stack_size(), 0, "no square, no corpse")

# --- TRANSFORMATION RITUAL (the Coven, Mewgenics; the owner, 6 Dec 2026) -----
#
# "At the end of its Xth turn, it transforms into its next phase where it stands."
# Counted in turns the BODY took (a stunned one is not one), finished at the END
# of the turn, and stopped for good by putting the body down first.

# A synthetic two-phase body: a Caster whose ritual makes it a Devil, each with
# its own goal, its own name and its own abilities — the Coven's shape, off the
# sheet so the sheet can move.
func _ritualist(after: int = 3) -> GoalEnemyData:
	var e := _enemy([_ability(&"transformation_ritual", after)])
	e.phases = 2
	e.phase_goals = PackedStringArray(["Summon it", "Ally with it"])
	e.phase_goal_types = PackedStringArray(["feat", "feat"])
	e.phase_names = PackedStringArray(["Caster", "Devil"])
	e.phase_abilities = [[_ability(&"transformation_ritual", after)],
		[_ability(&"ranged", 0)]]
	return e

func test_a_ritual_completes_at_the_end_of_its_third_turn() -> void:
	var entry: Dictionary = _put(_ritualist(3), Vector2i(4, 1))
	var inst: int = int(entry["instance"])
	assert_eq(GameLoop2.entry_name(entry), "Caster", "it walks on as itself")
	assert_eq(GameLoop2.ritual_turns_left(entry), 3, "three of its turns to go")
	_turn()
	_turn()
	assert_eq(GameLoop2.entry_phase(entry), 0, "two turns in, still itself")
	assert_eq(GameLoop2.ritual_turns_left(entry), 1, "one to go")
	var res: Dictionary = _turn()
	var after: Dictionary = GameLoop2.entry_for(inst)
	assert_false(after.is_empty(), "the SAME body — no new instance")
	assert_eq(GameLoop2.entry_phase(after), 1, "the third turn ended it")
	assert_eq(GameLoop2.entry_name(after), "Devil", "it is called its phase's name")
	assert_eq(GameLoop2.entry_goal(after), "Ally with it", "and asks for its phase's goal")
	assert_true(GameLoop2.entry_has_ability(after, &"ranged"), "with its phase's abilities")
	assert_false(GameLoop2.entry_has_ability(after, &"transformation_ritual"),
		"and not the ritual it has finished")
	assert_eq(GameLoop2.ritual_turns_left(after), -1, "no ritual under way any more")
	assert_eq(int(after.get("turns", -1)), 0, "a new body's turns count from zero")
	assert_eq((res.get("transformed", []) as Array).size(), 1,
		"the resolve says it happened rather than leaving it to be noticed")

func test_the_transformed_body_stands_where_the_ritual_did() -> void:
	var entry: Dictionary = _put(_ritualist(1), Vector2i(1, 1))
	var inst: int = int(entry["instance"])
	entry["health"] = 1
	entry["progress"] = 1
	var where := Vector2i(int(entry["col"]), int(entry["row"]))
	_turn()
	var after: Dictionary = GameLoop2.entry_for(inst)
	assert_eq(Vector2i(int(after["col"]), int(after["row"])), where,
		"it is on the squares it finished the ritual on")
	assert_eq(int(after["health"]), GameLoop2.effective_health(after["enemy"]),
		"at whole Health")
	assert_eq(int(after.get("progress", 0)), 0, "with a goal nobody has started")

func test_a_stunned_turn_does_not_count_toward_a_ritual() -> void:
	var entry: Dictionary = _put(_ritualist(2), Vector2i(4, 1))
	var inst: int = int(entry["instance"])
	GameLoop2.stun(inst, 1, false)
	_turn()
	assert_eq(GameLoop2.ritual_turns_left(GameLoop2.entry_for(inst)), 2,
		"a turn sat out stunned is not one of its turns")
	_turn()
	assert_eq(GameLoop2.entry_phase(GameLoop2.entry_for(inst)), 0, "one turn taken")
	_turn()
	assert_eq(GameLoop2.entry_phase(GameLoop2.entry_for(inst)), 1, "and the second ends it")

func test_a_ritualist_killed_first_never_becomes_its_next_phase() -> void:
	var entry: Dictionary = _put(_ritualist(3), Vector2i(4, 1))
	_turn()
	_turn()
	GameLoop2.fulfill(int(entry["instance"]))
	assert_eq(GameLoop2.stack_size(), 0, "it is dead")
	assert_eq(GameLoop2.pending_revivals.size(), 0, "and nothing is owed back")
	GameLoop2.beat_game()
	assert_eq(GameLoop2.stack_size(), 0, "no Devil walks on at the end of the game either")
	assert_eq(int((GameLoop2.graveyard.back() as Dictionary).get("phase", -1)), 0,
		"it is buried as what it died as")

func test_a_transformed_body_is_buried_as_its_phase() -> void:
	var entry: Dictionary = _put(_ritualist(1), Vector2i(4, 1))
	var inst: int = int(entry["instance"])
	_turn()
	GameLoop2.fulfill(inst)
	assert_eq(int((GameLoop2.graveyard.back() as Dictionary).get("phase", -1)), 1,
		"the graveyard remembers the Devil, not the Caster")

func test_the_ritual_counts_down_in_words_on_the_hover() -> void:
	var entry: Dictionary = _put(_ritualist(3), Vector2i(4, 1))
	assert_string_contains(BattlefieldView.ritual_text(entry), "Devil")
	assert_string_contains(BattlefieldView.ritual_text(entry), "3 more of its turns")
	_turn()
	_turn()
	assert_string_contains(BattlefieldView.ritual_text(entry), "its next turn")
	_turn()
	assert_eq(BattlefieldView.ritual_text(GameLoop2.stack[0]), "",
		"a finished ritual says nothing")

func test_the_coven_is_a_high_tier_three_by_three_with_the_tormentor_behind_it() -> void:
	# A BOSS since 12 Dec 2026 (the owner: "the coven should be a boss not an enemy").
	var coven: GoalEnemyData = Data.get_boss(&"coven")
	assert_not_null(coven, "the Coven is in the boss roster")
	assert_null(Data.get_goal_enemy(&"coven"), "and no longer an ordinary enemy")
	if coven == null:
		return
	assert_eq(coven.source_game, "Mewgenics", "from Mewgenics")
	assert_eq(int(coven.difficulty), GoalEnemyData.Difficulty.HIGH, "a High-tier body")
	assert_true(coven.is_boss(), "a boss")
	assert_eq([coven.footprint_rows(), coven.footprint_cols()], [3, 3], "three by three")
	assert_eq(coven.phase_count(), 2, "two bodies deep")
	assert_eq([coven.name_at(0), coven.name_at(1)], ["Coven", "Tormentor"])
	assert_eq(coven.goal_at(0), "Summon 4 demons")
	assert_eq(coven.goal_at(1), "Ally yourself with a devil")
	var first: Array = coven.abilities_at(0).map(func(a): return [a["id"], int(a.get("amount", 0))])
	assert_eq(first, [[&"transformation_ritual", 3]], "phase 1 runs a three-turn ritual")
	var second: Array = coven.abilities_at(1).map(func(a): return a["id"])
	assert_eq(second, [&"devour_whole"], "and phase 2 devours")
	assert_not_null(coven.image_at(1), "the Tormentor has its own picture")
	assert_ne(coven.image_at(0), coven.image_at(1), "a different one")

# COUNT IS PER PHASE for the Coven (the owner, 19 Dec 2026: "summon 4 demons").
# Phase 1 is a counter to 4; the Tormentor behind it is a plain tick box again,
# and walks on with its tally back at 0.
func test_the_coven_counts_four_demons_and_the_tormentor_is_one_tick() -> void:
	var coven: GoalEnemyData = Data.get_boss(&"coven")
	if coven == null:
		pending("the roster has no Coven")
		return
	assert_eq([coven.count_target(0), coven.count_target(1)], [4, 1])
	assert_eq([coven.is_counted(0), coven.is_counted(1)], [true, false])
	_put(coven, Vector2i(4, 0))
	var inst: int = int(GameLoop2.stack[0]["instance"])
	assert_eq(GameLoop2.goal_target(inst), 4, "the Coven counts to four")
	assert_true(GameLoop2.goal_is_counted(inst))
	GameLoop2.stack[0]["progress"] = 2
	_turn()
	_turn()
	_turn()
	var tormentor: Dictionary = GameLoop2.stack[0]
	assert_eq(GameLoop2.entry_name(tormentor), "Tormentor")
	inst = int(tormentor["instance"])
	assert_eq(GameLoop2.goal_target(inst), 1, "the Tormentor is one tick")
	assert_false(GameLoop2.goal_is_counted(inst))
	assert_eq(int(tormentor.get("progress", 0)), 0, "and starts with no tally")

func test_a_ritual_under_way_survives_a_save() -> void:
	var coven: GoalEnemyData = Data.get_boss(&"coven")
	if coven == null:
		pending("the roster has no Coven")
		return
	_put(coven, Vector2i(4, 0))
	_turn()
	var saved: Dictionary = GameLoop2.serialize()
	GameLoop2.reset()
	GameLoop2.restore(saved)
	assert_eq(GameLoop2.stack_size(), 1)
	assert_eq(GameLoop2.ritual_turns_left(GameLoop2.stack[0]), 2,
		"the turns it has already taken came back with it")
	_turn()
	_turn()
	var tormentor: Dictionary = GameLoop2.stack[0]
	assert_eq(GameLoop2.entry_name(tormentor), "Tormentor")
	assert_true(GameLoop2.entry_has_ability(tormentor, &"devour_whole"))
	saved = GameLoop2.serialize()
	GameLoop2.reset()
	GameLoop2.restore(saved)
	assert_eq(GameLoop2.entry_name(GameLoop2.stack[0]), "Tormentor",
		"and a Tormentor reloads as the Tormentor, devouring")
	assert_true(GameLoop2.entry_has_ability(GameLoop2.stack[0], &"devour_whole"))
