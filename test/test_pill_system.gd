extends GutTest

const Fixtures := preload("res://test/helpers/fixtures.gd")

# Tests for the games-first (2.0) PILL system (docs/games-first-redesign.md §4.3):
# the per-run colour deal, horse doses, colour-scoped identification, the ten
# pills' effects, Bad Trip's health-dependent name, Lucky Foot's reroll, Bonus
# the Shields that stay, and Echo Chamber's replay through LootSystem. No UI —
# movement surfaces as a `request` the tests assert on, as the scrolls' do.

const PILL_IDS := [
	"luck_up", "luck_down", "telepills", "48_hour_energy", "health_up",
	"health_down", "bad_trip", "full_health", "balls_of_steel", "amnesia",
]

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	# A lost run's random body (§3.2) is not what this suite is about.
	GameLoop2.lost_run_spawn_ladder = [0.0]

func _entry(id: StringName, horse: bool = false) -> Dictionary:
	return {"type": "pill", "id": id, "horse": horse}

func _take(id: StringName, horse: bool = false) -> Dictionary:
	return PillSystem.take_pill(_entry(id, horse), {"rng": Fixtures.rng()})

# --- Data ------------------------------------------------------------------

func test_all_pills_load() -> void:
	assert_eq(Data.all_pills().size(), PILL_IDS.size())
	for id in PILL_IDS:
		var p: PillData = Data.get_pill(StringName(id))
		assert_not_null(p, "pill %s loads" % id)
		if p == null:
			continue
		assert_ne(p.display_name, "", "%s is named" % id)
		assert_false(p.effect.is_empty(), "%s does something" % id)
		assert_false(p.horse_effect.is_empty(), "%s has a horse dose" % id)

func test_every_colour_in_the_list_is_on_disk_with_its_horse_twin() -> void:
	# The const list is what the deal draws from, so art that isn't in it is art no
	# run can ever show — and a name in it with no file behind it is a broken tile.
	for color in PillSystem.COLORS:
		assert_true(ResourceLoader.exists("res://images2.0/pills/%s.png" % color),
			"%s.png ships" % color)
		assert_true(ResourceLoader.exists("res://images2.0/pills/%sHorse.png" % color),
			"%sHorse.png ships beside it" % color)

func test_the_horse_dose_is_the_bigger_one() -> void:
	# Not a rule the code enforces — it is a content claim, and it is the whole
	# reason the 5% roll is worth anything. Checked on the four pills that are a
	# NUMBER; the other four say something the normal dose can't.
	for id in ["luck_up", "luck_down", "health_up", "health_down", "bad_trip",
			"balls_of_steel"]:
		var p: PillData = Data.get_pill(StringName(id))
		assert_gt(int(p.horse_effect[0].get("value", 0)), int(p.effect[0].get("value", 0)),
			"the horse %s hits harder" % id)

# --- The colour deal -------------------------------------------------------

func test_every_pill_is_dealt_a_distinct_colour() -> void:
	PillSystem.ensure_colors()
	var seen := {}
	for id in PILL_IDS:
		var color: String = PillSystem.color_for(StringName(id))
		assert_ne(color, "", "%s wears a capsule" % id)
		assert_false(seen.has(color), "%s is not sharing %s" % [id, color])
		seen[color] = true

func test_three_colours_sit_out_every_run() -> void:
	# The fact the whole design rests on: nine known colours do not tell you what
	# the tenth is, because three of the thirteen mean nothing at all.
	PillSystem.ensure_colors()
	assert_eq(PillSystem.unused_colors().size(),
		PillSystem.COLORS.size() - PILL_IDS.size())

func test_the_deal_is_stable_within_a_run_and_redealt_between_them() -> void:
	PillSystem.ensure_colors()
	var first: Dictionary = GameState.pill_color_map.duplicate()
	PillSystem.ensure_colors()
	assert_eq(GameState.pill_color_map, first, "a second call changes nothing")
	# A reload must not redeal underneath a player who spent the run learning it.
	var differs: bool = false
	for _i in range(12):
		GameState.pill_color_map.clear()
		PillSystem.ensure_colors()
		if GameState.pill_color_map != first:
			differs = true
			break
	assert_true(differs, "a fresh run deals a different alphabet")

func test_a_colour_reads_back_to_its_pill() -> void:
	var color: String = PillSystem.color_for(&"luck_up")
	var back: PillData = PillSystem.pill_for_color(color)
	assert_not_null(back)
	assert_eq(back.id, &"luck_up")

# --- The horse dose is DRAWN oversized (§4.3) ------------------------------
#
# "Because the art is visibly oversized, the player always knows a horse pill is a
# horse pill." That was true of the art files and false of everything that drew
# them: every surface fitted loot into a FIXED box, which renders a 19px capsule
# and a 25px one at identical size. These are about the tell surviving the UI.

func test_a_horse_dose_reports_a_bigger_art_scale_than_a_normal_one() -> void:
	assert_eq(PillSystem.art_scale(_entry(&"luck_up")), 1.0,
		"a normal dose draws at the size it is asked for")
	assert_gt(PillSystem.art_scale(_entry(&"luck_up", true)), 1.0,
		"and a horse dose draws BIGGER — the one tell you can always read")

func test_the_horse_scale_is_measured_from_the_art_rather_than_hardcoded() -> void:
	var color: String = PillSystem.color_for(&"luck_up")
	var normal: Texture2D = load("res://images2.0/pills/%s.png" % color)
	var horse: Texture2D = load("res://images2.0/pills/%sHorse.png" % color)
	assert_not_null(normal)
	assert_not_null(horse)
	if normal == null or horse == null:
		return
	assert_almost_eq(PillSystem.art_scale(_entry(&"luck_up", true)),
		float(horse.get_height()) / float(normal.get_height()), 0.001,
		"the ratio comes from the two files, so redrawing the art bigger "
		+ "draws it bigger")

func test_every_surface_sizes_loot_art_through_one_rule() -> void:
	# LootSystem.art_box is what the window, both modals and the card all call.
	var base: int = 40
	assert_eq(LootSystem.art_box(_entry(&"luck_up"), base), base)
	assert_gt(LootSystem.art_box(_entry(&"luck_up", true), base), base,
		"the horse dose comes back bigger wherever it is drawn")
	assert_eq(LootSystem.art_box({"type": "scroll", "id": &"scroll_of_fire"}, base), base,
		"a scroll has one size and is unaffected")

# --- Spending a piece that is not in the pack (§4.3) ------------------------

func test_a_loose_piece_can_be_used_without_a_slot_to_spend_it_from() -> void:
	# The drop modal's offer, taken where you stand. Everything about spending it is
	# the carried path minus the slot there was never anything in.
	GameState.loot_items.clear()
	GameState.add_pill_loot(&"luck_up")
	var held: int = GameState.loot_items.size()
	var luck: int = GameState.luck
	var out: Dictionary = LootSystem.use_entry(
		{"type": "pill", "id": &"health_up", "horse": false}, {"rng": Fixtures.rng()})
	assert_eq(GameState.loot_items.size(), held,
		"the pack is untouched — nothing was carried and nothing was spent from it")
	assert_false(out.get("logs", []).is_empty(), "but the pill really fired")
	assert_eq(GameState.luck, luck, "and it fired as ITSELF, not as the pill in the pack")

func test_a_loose_use_identifies_and_is_remembered_like_any_other() -> void:
	# It is a use: the colour is learned, and Echo Chamber will copy it next time.
	GameState.loot_items.clear()
	assert_false(PillSystem.is_identified(&"health_up"))
	LootSystem.use_entry({"type": "pill", "id": &"health_up", "horse": false}, {"rng": Fixtures.rng()})
	assert_true(PillSystem.is_identified(&"health_up"), "spending it teaches the colour")
	var memory: Array = LootSystem.used_memory()
	assert_false(memory.is_empty(), "and it enters the memory the echo reads")
	assert_eq(StringName((memory[memory.size() - 1] as Dictionary).get("id", "")),
		&"health_up")

func test_a_loose_use_can_be_made_with_a_completely_full_pack() -> void:
	# Which is the entire point of it.
	GameState.loot_items.clear()
	for i in range(GameState.LOOT_CAPACITY):
		GameState.add_pill_loot(&"luck_up")
	assert_true(GameState.loot_is_full())
	var out: Dictionary = LootSystem.use_entry(
		{"type": "pill", "id": &"health_up", "horse": false}, {"rng": Fixtures.rng()})
	assert_false(out.get("logs", []).is_empty(), "a full pack does not stop it")
	assert_true(GameState.loot_is_full(), "and it is still full afterwards")

# --- Identification --------------------------------------------------------

func test_a_pill_starts_unknown_and_is_learned_by_taking_it() -> void:
	assert_false(PillSystem.is_identified(&"luck_up"))
	assert_eq(PillSystem.display_name(_entry(&"luck_up")), "Unidentified Pill")
	_take(&"luck_up")
	assert_true(PillSystem.is_identified(&"luck_up"), "taking it teaches it")
	assert_eq(PillSystem.display_name(_entry(&"luck_up")), "Luck Up")

func test_identification_belongs_to_the_colour_so_either_dose_teaches_both() -> void:
	_take(&"luck_up", true)                       # take the HORSE dose
	assert_true(PillSystem.is_identified(&"luck_up"))
	assert_eq(PillSystem.display_name(_entry(&"luck_up")), "Luck Up",
		"the normal dose is known too")
	assert_eq(PillSystem.display_name(_entry(&"luck_up", true)), "Horse Luck Up")

func test_an_unknown_pill_shows_its_capsule_but_not_its_preference() -> void:
	# Unlike a scroll, a pill never hides its ART — the capsule is the thing being
	# learned. What it hides is the name and the Preference.
	assert_not_null(PillSystem.art_texture(_entry(&"bad_trip")), "the capsule shows")
	assert_eq(PillSystem.preference(_entry(&"bad_trip")), "", "its flavour does not")
	_take(&"bad_trip")
	assert_eq(PillSystem.preference(_entry(&"bad_trip")), "Negative")

func test_the_horse_dose_wears_the_same_colour_at_a_bigger_size() -> void:
	var color: String = PillSystem.color_for(&"telepills")
	var horse: Texture2D = PillSystem.art_texture(_entry(&"telepills", true))
	assert_not_null(horse)
	assert_eq(horse.resource_path, "res://images2.0/pills/%sHorse.png" % color)

# --- The ten pills ---------------------------------------------------------

func test_luck_up_and_down_move_the_stat_both_ways() -> void:
	GameState.luck = 0
	_take(&"luck_up")
	assert_eq(GameState.luck, 1)
	_take(&"luck_up", true)
	assert_eq(GameState.luck, 3, "the horse dose is +2")
	_take(&"luck_down")
	assert_eq(GameState.luck, 2)
	_take(&"luck_down", true)
	assert_eq(GameState.luck, 0, "and -2")

func test_health_up_arrives_full_and_health_down_takes_only_the_room() -> void:
	GameState.max_hp = 10
	GameState.hp = 10
	_take(&"health_up")
	assert_eq(GameState.max_hp, 12)
	assert_eq(GameState.hp, 12, "the container arrives full (§3)")
	GameState.hp = 5
	_take(&"health_down")
	assert_eq(GameState.max_hp, 10)
	assert_eq(GameState.hp, 5, "losing the cap does not cost Health while it fits")

func test_health_down_only_moves_health_when_it_no_longer_fits() -> void:
	GameState.max_hp = 10
	GameState.hp = 10
	_take(&"health_down", true)                   # -4 Max Health
	assert_eq(GameState.max_hp, 6)
	assert_eq(GameState.hp, 6, "Health follows the cap down only when it must")

func test_full_health_heals_and_its_horse_dose_also_banks_shields() -> void:
	GameState.max_hp = 10
	GameState.hp = 3
	_take(&"full_health")
	assert_eq(GameState.hp, 10)
	assert_eq(GameState.bonus_shields, 0)
	GameState.hp = 3
	_take(&"full_health", true)
	assert_eq(GameState.hp, 10)
	assert_eq(GameState.bonus_shields, 3, "+3 Shields on the horse dose — the pool that stays")

func test_balls_of_steel_pays_the_pool_that_does_not_expire() -> void:
	_take(&"balls_of_steel")
	assert_eq(GameState.bonus_shields, 2)
	assert_eq(GameState.shields, 0, "not the per-game tries")
	_take(&"balls_of_steel", true)
	assert_eq(GameState.bonus_shields, 6)

func test_bad_trip_costs_health() -> void:
	GameState.max_hp = 10
	GameState.hp = 10
	_take(&"bad_trip")
	assert_eq(GameState.hp, 8)
	_take(&"bad_trip", true)
	assert_eq(GameState.hp, 4)

func test_bad_trip_becomes_full_health_when_it_would_kill_you() -> void:
	GameState.max_hp = 10
	GameState.hp = 2                              # the dose is 2 — this is lethal
	var out: Dictionary = _take(&"bad_trip")
	assert_eq(GameState.hp, 10, "it heals to full instead of killing you")
	assert_true(str(out["logs"]).contains("full"), "and says so: %s" % str(out["logs"]))

func test_bad_trip_names_itself_from_your_health() -> void:
	# The label follows what the pill would DO right now, which is why two colours
	# can both claim to be Full Health.
	PillSystem.identify(&"bad_trip")
	GameState.max_hp = 10
	GameState.hp = 10
	assert_eq(PillSystem.display_name(_entry(&"bad_trip")), "Bad Trip")
	GameState.hp = 2
	assert_eq(PillSystem.display_name(_entry(&"bad_trip")), "Full Health",
		"in death range it says what it would do")
	GameState.hp = 3
	assert_eq(PillSystem.display_name(_entry(&"bad_trip")), "Bad Trip",
		"and stops the moment the dose stops being lethal")

func test_the_horse_dose_moves_bad_trips_threshold_with_it() -> void:
	PillSystem.identify(&"bad_trip")
	GameState.max_hp = 10
	GameState.hp = 3
	assert_eq(PillSystem.display_name(_entry(&"bad_trip")), "Bad Trip",
		"3 Health survives a 2-Health dose")
	assert_eq(PillSystem.display_name(_entry(&"bad_trip", true)), "Horse Full Health",
		"but not a 4-Health one")

func test_telepills_asks_the_overworld_to_move_you() -> void:
	var out: Dictionary = _take(&"telepills")
	assert_eq(out["requests"].size(), 1)
	var req: Dictionary = out["requests"][0]
	assert_eq(String(req["kind"]), "teleport")
	assert_eq(String(req["dir"]), "same")
	assert_eq(int(req["spread"]), 2)

func test_the_horse_telepills_lands_by_distance_from_the_amulet() -> void:
	var out: Dictionary = _take(&"telepills", true)
	var req: Dictionary = out["requests"][0]
	assert_eq(String(req["dir"]), "amulet", "the only movement that can reach the goal")
	assert_eq(int(req["min"]), 1)
	assert_eq(int(req["max"]), 3)

func test_amnesia_hands_out_a_curse_card() -> void:
	var before: int = GameState.curse_count()
	_take(&"amnesia")
	assert_eq(GameState.curse_count(), before + 1)

func test_the_horse_amnesia_hands_out_two_curses() -> void:
	# The owner, 21 Dec 2026: two random curses on the horse dose.
	var before: int = GameState.curse_count()
	_take(&"amnesia", true)
	assert_eq(GameState.curse_count(), before + 2)

func test_the_horse_amnesia_forgets_every_identified_piece_of_loot() -> void:
	ScrollSystem.identify(&"scroll_of_identify")
	PillSystem.identify(&"luck_up")
	PillSystem.identify(&"health_up")
	_take(&"amnesia", true)
	assert_false(ScrollSystem.is_identified(&"scroll_of_identify"), "scrolls too")
	assert_false(PillSystem.is_identified(&"luck_up"))
	assert_false(PillSystem.is_identified(&"health_up"))
	# Forgetting is not redealing: the capsule still means what it meant, and taking
	# one is how you find out again.
	assert_ne(PillSystem.color_for(&"luck_up"), "", "the alphabet is intact")

func test_the_horse_amnesia_forgets_itself_too() -> void:
	# "Every identified piece of loot" includes the lesson taking it just taught:
	# the dose that erases the run's knowledge erases its own name with it. So the
	# horse dose can never leave itself known, and the colour is learned from the
	# NORMAL dose instead — which forgets a curse's worth of other things and not
	# this.
	PillSystem.identify(&"luck_up")
	_take(&"amnesia", true)
	assert_false(PillSystem.is_identified(&"amnesia"), "it takes its own name with it")
	assert_false(PillSystem.is_identified(&"luck_up"), "along with everything else")
	_take(&"amnesia")
	assert_true(PillSystem.is_identified(&"amnesia"),
		"the normal dose is how the colour is learned")

func test_48_hour_energy_charges_relics_and_says_so_when_there_are_none() -> void:
	var out: Dictionary = _take(&"48_hour_energy")
	assert_true(str(out["logs"]).contains("charge"), "an empty pack says so: %s" % str(out["logs"]))
	GameState.add_item(Data.get_item2(&"d6"))
	var d6: ItemData = GameState.inventory[GameState.inventory.size() - 1]
	d6.current_charge = 0
	_take(&"48_hour_energy")
	assert_eq(d6.current_charge, d6.max_charge(),
		"three separate charges all land somewhere — here, on the only relic there is")

# 22 Sacred Barks made one 48 Hour Energy 12.6 million single charges, and the
# pill never came back (the test bot, 10 Dec 2026). Once every thing in the pool
# has refused a charge, the rest land nowhere, so the loop stops there.
func test_millions_of_charges_stop_once_everything_is_full() -> void:
	GameState.add_item(Data.get_item2(&"d6"))
	var d6: ItemData = GameState.inventory[GameState.inventory.size() - 1]
	d6.current_charge = 0
	var out := {"logs": [], "requests": []}
	var t0 := Time.get_ticks_msec()
	var took: bool = PillSystem._charge({"op": "charge", "mode": "random",
		"count": 12_582_912, "full": false}, out, Fixtures.rng())
	assert_lt(Time.get_ticks_msec() - t0, 500, "stops once the D6 is full")
	assert_true(took)
	assert_eq(d6.current_charge, d6.max_charge(), "and it is full")
	assert_eq(str(out["logs"]).count("D6"), 1, "named once")

func test_the_horse_48_hour_energy_fills_the_relics_it_picks() -> void:
	GameState.add_item(Data.get_item2(&"d6"))
	var d6: ItemData = GameState.inventory[GameState.inventory.size() - 1]
	d6.current_charge = 0
	_take(&"48_hour_energy", true)
	assert_eq(d6.current_charge, d6.max_charge())

# --- What a dose says it did (§4.3) ----------------------------------------
#
# These lines are what the player reads to find out what an unknown capsule was,
# so a stray space in one is not nobody's problem. They go to the run log
# (LootUseModal._on_read), which is the whole account of a use now that the
# acknowledge-and-press-Done screen is gone.

func test_a_stat_dose_signs_the_number_not_the_verb() -> void:
	var out: Dictionary = PillSystem.take_pill(
		{"type": "pill", "id": &"luck_up", "horse": false}, {"rng": Fixtures.rng()})
	assert_true(str(out["logs"]).contains("gain +1 Luck"),
		"the sign belongs to the number: %s" % str(out["logs"]))
	assert_false(str(out["logs"]).contains("+ 1"),
		"not to the verb, with the number a word away from it")

func test_a_negative_stat_dose_reads_the_same_way_round() -> void:
	var out: Dictionary = PillSystem.take_pill(
		{"type": "pill", "id": &"luck_down", "horse": false}, {"rng": Fixtures.rng()})
	assert_true(str(out["logs"]).contains("lose 1 Luck"),
		"both directions of one verb, phrased alike: %s" % str(out["logs"]))

func test_every_dose_of_every_pill_says_something_about_itself() -> void:
	# THE SWEEP. "All loot tells the player what it did" is a claim about twenty
	# doses, and a pill that resolves in silence reaches the player as a bare
	# "nothing happens" toast.
	# Both doses, because the horse side is authored separately and can grow an op
	# the normal one never had.
	for pill in Data.all_pills():
		for horse in [false, true]:
			GameState.reset_run()
			GameState.set_max_hp(30, true)
			GameState.add_item(Data.get_item2(&"d6"))   # something a charge can land on
			var out: Dictionary = PillSystem.take_pill(
				{"type": "pill", "id": pill.id, "horse": horse}, {"rng": Fixtures.rng()})
			var said: bool = not (out["logs"] as Array).is_empty()
			# A teleport is the one op that resolves in the overworld, so its line
			# comes back from the fulfilment rather than from here — the request IS
			# what it has to say for itself at this layer.
			var asked: bool = not (out["requests"] as Array).is_empty()
			assert_true(said or asked, "%s%s reports what it did" % [
				"horse " if horse else "", pill.display_name])

# --- Shields, the pool that stays (§4.3) -----------------------------------

func test_a_lost_run_spends_neither_pool() -> void:
	# A tick costs a turn of the board and nothing else (§3.2) — the shields are
	# armour now, so failing at a game does not thin the wall you meet the stack
	# with.
	var a: int = Fixtures.choose_solo(Fixtures.enemy(1))
	GameState.shields = 1
	GameState.bonus_shields = 2
	var col: int = Fixtures.col_of(a)
	assert_eq(GameLoop2.log_attempt(), "turn")
	assert_eq(GameState.shields, 1, "the per-game pool is untouched")
	assert_eq(GameState.bonus_shields, 2, "and so is the bonus pool")
	assert_eq(Fixtures.col_of(a), col - 1, "what the tick moved was the board")

func test_undoing_a_try_puts_the_board_back() -> void:
	var a: int = Fixtures.choose_solo(Fixtures.enemy(1))
	GameState.shields = 0
	GameState.bonus_shields = 1
	var col: int = Fixtures.col_of(a)
	GameLoop2.log_attempt()
	assert_eq(Fixtures.col_of(a), col - 1)
	GameLoop2.undo_attempt()
	assert_eq(Fixtures.col_of(a), col, "the body walks back to where it stood")
	assert_eq(GameState.bonus_shields, 1, "and the pool it never spent is still there")

func test_bonus_shields_block_after_the_per_game_pool() -> void:
	# Straight through the resolver every hit on the player goes through, rather
	# than through a game: an enemy does not swing on the game it spawned at (§7.2),
	# so a beat_game here would be testing the timing model instead of the order.
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.shields = 1
	GameState.bonus_shields = 1
	GameLoop2.damage_player(3)
	assert_eq(GameState.shields, 0, "this game's shield went first — it expires anyway")
	assert_eq(GameState.bonus_shields, 1, "the pool that survives is spent last")
	assert_eq(GameState.hp, 10, "and one shield stopped the whole 3")
	GameLoop2.damage_player(3)
	assert_eq(GameState.bonus_shields, 0, "then the bonus one")
	assert_eq(GameState.hp, 10)
	GameLoop2.damage_player(3)
	assert_eq(GameState.hp, 7, "with both pools gone, the third instance lands whole")

func test_bonus_shields_survive_the_game_that_did_not_spend_them() -> void:
	GameState.bonus_shields = 2
	var _a: int = Fixtures.choose_solo(Fixtures.enemy(0))
	GameState.shields = 3
	GameLoop2.beat_game(true)
	assert_eq(GameState.shields, 0, "the game's own armour expires with it")
	assert_eq(GameState.bonus_shields, 2, "the bonus pool does not")

# --- Lucky Foot ------------------------------------------------------------

func test_lucky_foot_rerolls_a_negative_pill_into_a_positive_one() -> void:
	GameState.max_hp = 10
	GameState.hp = 10
	GameState.add_item(Data.get_item2(&"lucky_foot"))
	var out: Dictionary = _take(&"bad_trip")
	# NOT `hp == 10`. The Foot rerolls into a RANDOM Positive pill, and two of the
	# five in that pool move Health on purpose — Health Up raises the ceiling and
	# the container arrives full, so the honest outcome of a lucky Bad Trip can be
	# 12. Asserting the number back meant asserting that the reroll landed on one
	# of the three pills that happen not to touch Health, which is a fact about the
	# roster rather than about the relic. What "the negative dose never landed"
	# means is that Bad Trip's `lose_hp 2` did not: Health went anywhere except
	# down.
	assert_true(GameState.hp >= 10,
		"Bad Trip's 2 damage never landed (hp %d, started at 10)" % GameState.hp)
	assert_true(str(out["logs"]).contains("Lucky Foot"),
		"and it says what happened: %s" % str(out["logs"]))

func test_lucky_foot_leaves_the_colour_identified_as_what_it_really_is() -> void:
	# The relic changes the OUTCOME, never the fact — any other reading starts
	# lying to the player the moment the Foot leaves the pack.
	GameState.add_item(Data.get_item2(&"lucky_foot"))
	_take(&"luck_down")
	assert_true(PillSystem.is_identified(&"luck_down"))
	assert_eq(PillSystem.display_name(_entry(&"luck_down")), "Luck Down")

func test_lucky_foot_leaves_neutral_pills_alone() -> void:
	GameState.add_item(Data.get_item2(&"lucky_foot"))
	var out: Dictionary = _take(&"telepills")
	assert_eq(out["requests"].size(), 1, "Telepills still teleports")
	assert_false(str(out["logs"]).contains("Lucky Foot"),
		"a Neutral pill is not an upgrade waiting to happen")

func test_lucky_foot_rerolls_a_horse_dose_into_a_horse_dose() -> void:
	# The size of the capsule is what you were handed; the Foot is not holding a
	# smaller one. Balls of Steel is the only Positive that pays a countable pool,
	# so run it until the reroll lands there and check the number is the big one.
	GameState.add_item(Data.get_item2(&"lucky_foot"))
	var horse_sized: bool = false
	for _i in range(40):
		GameState.bonus_shields = 0
		PillSystem.take_pill(_entry(&"luck_down", true))
		if GameState.bonus_shields == 4:
			horse_sized = true
			break
		assert_ne(GameState.bonus_shields, 2, "a horse pill never pays the small dose")
	assert_true(horse_sized, "the reroll pays the horse dose of whatever it rolled")

# --- Sacred Bark -----------------------------------------------------------

func test_sacred_bark_doubles_a_pill() -> void:
	GameState.luck = 0
	_take(&"luck_up")
	assert_eq(GameState.luck, 1)
	GameState.add_item(Data.get_item2(&"sacred_bark"))
	_take(&"luck_up")
	assert_eq(GameState.luck, 3, "the second one landed for two")

func test_sacred_bark_doubles_the_negative_rows_too() -> void:
	GameState.add_item(Data.get_item2(&"sacred_bark"))
	GameState.max_hp = 20
	GameState.hp = 20
	_take(&"bad_trip")
	assert_eq(GameState.hp, 16, "a relic that only doubled the upside would break the gamble")

# Copies multiply: 14 Barks are x16,384, and a test bot run echoed an Amnesia
# into that many curses, one placement screen each, freezing the game for 145 s
# (9 Dec 2026). A curse never leaves the pack, so no more can land than it has
# cells, and none are handed out past that.
func test_stacked_sacred_barks_curse_no_more_than_the_pack_holds() -> void:
	for _i in range(14):
		GameState.add_item(Data.get_item2(&"sacred_bark"))
	assert_eq(GameState.loot_multiplier(), 16384, "fourteen doublings")
	# Listened to, as the run page does: each curse is OFFERED, a screen apiece.
	var offers: Array = []
	var listen := func(entry: Dictionary) -> void: offers.append(entry)
	GameState.curse_offered.connect(listen)
	_take(&"amnesia")
	GameState.curse_offered.disconnect(listen)
	GameState.pending_curses.clear()
	assert_between(offers.size(), 1, GameState.loot_capacity(),
		"some curses offered, and never more than the pack has cells")

func test_sacred_bark_does_not_double_a_teleports_spread() -> void:
	GameState.add_item(Data.get_item2(&"sacred_bark"))
	var out: Dictionary = _take(&"telepills")
	assert_eq(int(out["requests"][0]["spread"]), 2,
		"doubling how far a landing may VARY is not twice the pill, it is a worse one")

# --- The pack --------------------------------------------------------------

func test_the_pack_holds_nine() -> void:
	GameState.add_loot("pill", 20)
	assert_eq(GameState.loot_items.size(), GameState.LOOT_CAPACITY)
	assert_true(GameState.loot_is_full())
	assert_eq(GameState.loot_space(), 0)

func test_a_kind_blind_grant_rolls_between_all_three() -> void:
	# THREE now, not two (docs/potions-design.md §8, decision #4). Same income,
	# one more kind, so scrolls and pills each got rarer — which is the intended
	# cost of a third alphabet rather than a side effect of one.
	var kinds := {}
	for _i in range(90):
		GameState.loot_items.clear()
		GameState.add_loot("loot", 1)
		if not GameState.loot_items.is_empty():
			kinds[String(GameState.loot_items[0].get("type", ""))] = true
	assert_true(kinds.has("scroll"), "scrolls come up")
	assert_true(kinds.has("pill"), "and so do pills")
	assert_true(kinds.has("potion"), "and so do potions")

func test_a_rolled_drop_is_sometimes_a_horse_pill() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var horses: int = 0
	for _i in range(400):
		if bool(PillSystem.roll_pill_loot(rng).get("horse", false)):
			horses += 1
	assert_gt(horses, 0, "the 5% roll happens")
	assert_lt(horses, 80, "and it is a 5% roll, not a coin")

func test_a_full_pack_refuses_a_taken_drop_rather_than_swallowing_it() -> void:
	GameState.add_loot("pill", GameState.LOOT_CAPACITY)
	assert_false(GameState.take_loot_entry(GameState.roll_loot_entry("pill")))
	assert_eq(GameState.loot_items.size(), GameState.LOOT_CAPACITY)

# --- LootSystem: spending, and Echo Chamber --------------------------------

func test_using_loot_consumes_it() -> void:
	GameState.add_pill_loot(&"luck_up")
	GameState.luck = 0
	LootSystem.use_loot(0, {"rng": Fixtures.rng()})
	assert_eq(GameState.loot_items.size(), 0, "the pill is gone")
	assert_eq(GameState.luck, 1, "and it did what it says")

func test_echo_chamber_replays_the_last_three_used() -> void:
	GameState.luck = 0
	for _i in range(3):
		GameState.add_pill_loot(&"luck_up")
	LootSystem.use_loot(0)                       # 1st: nothing to echo yet
	LootSystem.use_loot(0)                       # 2nd
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	assert_eq(GameState.luck, 2, "two ordinary uses so far")
	LootSystem.use_loot(0)                       # 3rd, now with the relic
	assert_eq(GameState.luck, 5,
		"the use itself plus the two it remembers")

# --- Echo Form, the CARD, which is a different mechanic --------------------
#
# Held, since docs/loot-passives.md §8: the first piece used in each game plays an
# additional copy. The card sits in the pack beside the pill; `use_loot(0)` is the
# pill, which went in first.

func test_echo_form_uses_the_piece_in_your_hand_a_second_time() -> void:
	# The card copies THIS piece; the relic replays the last three. Luck Up is the
	# clean measurable — one use is +1, so a doubled one is +2 with nothing else in
	# the pack and nothing in the memory to confuse it with.
	GameState.add_pill_loot(&"luck_up")
	GameState.luck = 0
	GameState.add_card_loot(&"echo_form")
	LootSystem.use_loot(0)
	assert_eq(GameState.luck, 2, "the use, and the additional copy the card owes")

func test_echo_form_needs_no_memory_at_all() -> void:
	# The sharpest difference from Echo Chamber: the relic's first use on an empty
	# memory is just itself, because there is nothing yet to replay. The card has
	# nothing to replay either and still doubles, because what it copies is the
	# piece being spent.
	GameState.add_pill_loot(&"luck_up")
	GameState.luck = 0
	assert_true(LootSystem.used_memory().is_empty(), "a fresh run remembers nothing")
	GameState.add_card_loot(&"echo_form")
	LootSystem.use_loot(0)
	assert_eq(GameState.luck, 2, "and it doubles anyway")

func test_echo_form_and_echo_chamber_both_land() -> void:
	# Holding both is one use, one card copy, and three replays: 5 in total. They
	# stack because they are separate promises about separate things, and a player
	# who has spent a Rare on top of the relic should be able to see it.
	for _i in range(3):
		GameState.add_pill_loot(&"luck_up")
	LootSystem.use_loot(0)
	LootSystem.use_loot(0)
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	GameState.luck = 0
	GameState.add_card_loot(&"echo_form")
	# Echo Form copies the FIRST piece of a game, and the two uses above were this
	# game's — so the use below is the first of the next one.
	GameLoop2.beat_game(false)
	GameState.luck = 0
	LootSystem.use_loot(0)
	assert_eq(GameState.luck, 4,
		"the use, the card's extra copy, and the relic's two remembered ones")

func test_an_echo_form_copy_is_not_remembered_either() -> void:
	# The same rule the relic's copies follow: a copy is not a use, so it does not
	# join the history the relic reads. Otherwise one doubled pill would deepen the
	# memory twice and the two cards would compound.
	GameState.add_pill_loot(&"luck_up")
	GameState.add_card_loot(&"echo_form")
	LootSystem.use_loot(0)
	assert_eq(LootSystem.used_memory().size(), 1, "one use, one memory")

func test_echo_form_copies_a_zap_too() -> void:
	# Every copy ability copies a zap (docs/loot-passives.md §9); the charge still
	# comes off once. test_wand_system.gd measures what the copy does.
	var wand: WandData = Data.get_wand(&"wand_of_nothing")
	if wand == null:
		pending("no Wand of Nothing in the catalog")
		return
	GameState.add_wand_loot(wand.id)
	GameState.add_card_loot(&"echo_form")
	var full: int = WandSystem.charges_of(GameState.loot_items[0])
	var out: Dictionary = LootSystem.use_loot(0)
	assert_true(out.has("charges_left"), "it went down the wand path")
	assert_eq(int(out["charges_left"]), full - 1, "one charge, copy or not")
	assert_eq(GameState.loot_uses_this_game, 1, "and it was the game's first use")

func test_nothing_echoes_itself() -> void:
	# Isaac's ordering: the copies fire off the memory as it stood BEFORE this use,
	# and only then does this use join it. Without that, one pill on a fresh memory
	# would already be two.
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	GameState.add_pill_loot(&"luck_up")
	GameState.luck = 0
	LootSystem.use_loot(0)
	assert_eq(GameState.luck, 1, "the first use with an empty memory is just itself")

func test_an_echoed_copy_is_not_itself_remembered() -> void:
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	for _i in range(2):
		GameState.add_pill_loot(&"luck_up")
	LootSystem.use_loot(0)
	LootSystem.use_loot(0)
	assert_eq(LootSystem.used_memory().size(), 2,
		"two uses, two memories — the echo did not add a third")

func test_the_echo_memory_is_the_runs_and_survives_a_second_relic() -> void:
	GameState.add_pill_loot(&"luck_up")
	LootSystem.use_loot(0)
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	assert_eq(GameState.loot_echo_depth(), 3,
		"two Echo Chambers are one three-deep memory, not six")

func test_echoes_carry_their_requests_back_too() -> void:
	# A doubled Telepills has to ask the overworld to move you twice; a path that
	# merged only the logs would silently drop half of what it just did.
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	for _i in range(2):
		GameState.add_pill_loot(&"telepills")
	LootSystem.use_loot(0)
	var out: Dictionary = LootSystem.use_loot(0)
	assert_eq(out["requests"].size(), 2, "the use and its echo both want to move you")

func test_sacred_bark_and_echo_chamber_compose() -> void:
	# One pill, both relics: two doses of it plus one echo at two doses. It is
	# deliberately a lot — a Boss relic meeting a Rare one.
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	GameState.luck = 0
	GameState.add_pill_loot(&"luck_up")
	GameState.add_pill_loot(&"luck_up")
	LootSystem.use_loot(0)                       # +1, memory now holds one
	GameState.add_item(Data.get_item2(&"sacred_bark"))
	LootSystem.use_loot(0)
	assert_eq(GameState.luck, 5, "1, then a doubled use (2) and a doubled echo (2)")

func test_loot_of_either_kind_goes_through_one_door() -> void:
	GameState.add_scroll_loot(&"scroll_of_teleportation")
	var out: Dictionary = LootSystem.use_loot(0, {"rng": Fixtures.rng()})
	assert_eq(out["requests"].size(), 1, "a scroll still resolves through LootSystem")
	assert_eq(GameState.loot_items.size(), 0)

func test_a_pill_echoing_a_scroll_fires_the_scrolls_own_effect() -> void:
	GameState.add_item(Data.get_item2(&"echo_chamber"))
	GameState.add_scroll_loot(&"scroll_of_teleportation")
	GameState.add_pill_loot(&"luck_up")
	GameState.luck = 0
	LootSystem.use_loot(0, {"rng": Fixtures.rng()})      # the scroll
	var out: Dictionary = LootSystem.use_loot(0, {"rng": Fixtures.rng()})   # the pill
	assert_eq(GameState.luck, 1, "the pill landed")
	assert_eq(out["requests"].size(), 1, "and the scroll it echoed asked to move you")

# --- Naming for the window -------------------------------------------------

func test_loot_names_and_art_come_back_for_both_kinds() -> void:
	var scroll := {"type": "scroll", "id": &"scroll_of_identify", "rarity": "Common"}
	# An unread scroll wears the meaningless title this run dealt it — "ZELGO MER",
	# "ah bloto festr" — rather than the flat "Unidentified Scroll" every scroll used
	# to share (ScrollSystem.ensure_names). What matters here is that it is not the
	# real name; which title it is belongs to test_scroll_system2.gd.
	assert_eq(LootSystem.display_name(scroll), ScrollSystem.name_for(&"scroll_of_identify"))
	assert_ne(LootSystem.display_name(scroll), "Scroll of Identify")
	assert_eq(LootSystem.glyph(scroll), "📜")
	assert_eq(LootSystem.display_name(_entry(&"luck_up", true)), "Unidentified Horse Pill")
	assert_eq(LootSystem.glyph(_entry(&"luck_up")), "💊")
	assert_not_null(LootSystem.art_texture(_entry(&"luck_up")))

func test_the_dev_panel_grants_a_pill_without_giving_the_answer_away() -> void:
	# A debug grant that identified what it handed over could not be used to test
	# the finding out, which is the only thing a pill does.
	DevTools._grant_horse = true
	GameState.add_pill_loot(&"bad_trip", DevTools._grant_horse)
	assert_eq(GameState.loot_pills().size(), 1)
	assert_true(bool(GameState.loot_pills()[0].get("horse", false)), "at the dose asked for")
	assert_false(PillSystem.is_identified(&"bad_trip"), "and still a mystery")
	DevTools._grant_horse = false

# --- Save / load -----------------------------------------------------------

func test_the_alphabet_and_what_is_known_survive_a_save() -> void:
	PillSystem.ensure_colors()
	_take(&"luck_up")
	GameState.bonus_shields = 3
	var alphabet: Dictionary = GameState.pill_color_map.duplicate()
	var payload: Dictionary = {
		"identified_pill_types": ["luck_up"],
		"pill_color_map": alphabet.duplicate(),
		"bonus_shields": 3,
	}
	GameState.reset_run()
	assert_eq(GameState.bonus_shields, 0, "a fresh run holds none of it")
	# The restore path's own reading of those three keys, without booting a whole
	# run around them.
	GameState.bonus_shields = int(payload["bonus_shields"])
	for id in payload["identified_pill_types"]:
		GameState.identified_pill_types.append(StringName(id))
	for k in payload["pill_color_map"].keys():
		GameState.pill_color_map[String(k)] = String(payload["pill_color_map"][k])
	assert_eq(GameState.pill_color_map, alphabet, "the same capsules mean the same pills")
	assert_true(PillSystem.is_identified(&"luck_up"))
	assert_eq(GameState.bonus_shields, 3)

# --- Golden pills (The Binding of Isaac: Repentance) ----------------------
#
# Not one of the ten: every time it is taken it does a RANDOM pill's dose, it stays
# in the pack unless a 10% roll uses it up, and it teaches no colour. Isaac's own
# rule (only effects outside the run's pill pool) would leave nothing to roll here,
# since every run deals all ten pills a colour — so it rolls from all ten.

# Take golden pills on seed after seed until one acts as `want`, returning that
# use's result (or {} if none did). Each try starts from a fresh run, so whatever
# the dose did is the only thing that moved.
func _golden_until(want: StringName, horse: bool = false, tries: int = 300) -> Dictionary:
	for s in range(tries):
		GameState.reset_run()
		GameState.max_hp = 10
		GameState.hp = 10
		GameState.luck = 0
		var out: Dictionary = PillSystem.take_pill(PillSystem.golden_entry(horse),
			{"rng": Fixtures.rng(s + 1)})
		if StringName(out.get("golden_as", &"")) == want:
			return out
	return {}

func test_the_golden_capsules_ship_and_the_deal_never_hands_one_out() -> void:
	assert_true(ResourceLoader.exists("res://images2.0/pills/Gold.png"), "Gold.png ships")
	assert_true(ResourceLoader.exists("res://images2.0/pills/GoldHorse.png"),
		"and its horse twin beside it")
	assert_false(PillSystem.COLORS.has(PillSystem.GOLDEN_ART),
		"the gold is not a colour a pill can be dealt")
	var gold: Dictionary = PillSystem.golden_entry()
	assert_not_null(PillSystem.art_texture(gold), "a golden pill wears the gold")
	assert_gt(PillSystem.art_scale(PillSystem.golden_entry(true)), 1.0,
		"and a golden horse pill draws bigger, as every horse pill does")

func test_a_golden_pill_says_what_it_is_and_hides_nothing() -> void:
	var gold: Dictionary = PillSystem.golden_entry()
	assert_eq(LootSystem.display_name(gold), "Golden Pill")
	assert_eq(LootSystem.display_name(PillSystem.golden_entry(true)), "Golden Horse Pill")
	assert_eq(LootSystem.kind_name(gold), "Golden Pill")
	assert_true(LootSystem.is_identified(gold),
		"there is nothing to identify: it is a random pill every time")
	assert_true(LootSystem.description(gold).contains("random pill"),
		"its card says so: %s" % LootSystem.description(gold))

func test_a_golden_pill_does_a_random_pills_dose_and_says_which() -> void:
	var seen: Dictionary = {}
	for s in range(60):
		var out: Dictionary = PillSystem.take_pill(PillSystem.golden_entry(),
			{"rng": Fixtures.rng(s + 1)})
		var as_id: StringName = StringName(out.get("golden_as", &""))
		assert_not_null(Data.get_pill(as_id), "it acted as a real pill (%s)" % as_id)
		assert_true(String(out["logs"][0]).begins_with("The golden pill acts as"),
			"and the first line says which: %s" % str(out["logs"]))
		seen[as_id] = true
	assert_gt(seen.size(), 4, "over 60 uses it is not the same pill every time")

func test_a_golden_pill_teaches_no_colour() -> void:
	for s in range(40):
		PillSystem.take_pill(PillSystem.golden_entry(), {"rng": Fixtures.rng(s + 1)})
	# Amnesia rolled in there forgets nothing that was never learned, and nothing
	# else is learned at all.
	assert_eq(GameState.identified_pill_types.size(), 0,
		"no colour was identified by the gold: %s" % str(GameState.identified_pill_types))

func test_a_golden_pill_does_the_normal_dose_and_a_golden_horse_the_horse_one() -> void:
	var normal: Dictionary = _golden_until(&"health_up")
	assert_false(normal.is_empty(), "some seed rolls Health Up")
	assert_eq(GameState.max_hp, 12, "the normal dose: +2 Max Health")
	var horse: Dictionary = _golden_until(&"health_up", true)
	assert_false(horse.is_empty(), "some seed rolls Health Up for the horse gold")
	assert_eq(GameState.max_hp, 14, "a golden horse pill does the horse dose: +4")

func test_lucky_foot_works_on_a_golden_pills_roll() -> void:
	# Isaac: "Items such as PHD or Lucky Foot which alter pill effects also work on
	# the effects of this pill."
	var found: bool = false
	for s in range(300):
		GameState.reset_run()
		GameState.add_item(Data.get_item2(&"lucky_foot"))
		GameState.max_hp = 10
		GameState.hp = 10
		var out: Dictionary = PillSystem.take_pill(PillSystem.golden_entry(),
			{"rng": Fixtures.rng(s + 1)})
		var rolled: PillData = Data.get_pill(StringName(out.get("golden_as", &"")))
		if rolled == null or not rolled.is_negative():
			continue
		found = true
		assert_true(str(out["logs"]).contains("Lucky Foot"),
			"a negative roll is turned by the Foot: %s" % str(out["logs"]))
		assert_true(String(out["logs"][0]).contains(rolled.display_name),
			"and the gold still says what it rolled first: %s" % str(out["logs"]))
		break
	assert_true(found, "some seed rolls a negative pill")

func test_a_golden_pill_stays_in_the_pack_unless_its_tenth_comes_up() -> void:
	var rng := Fixtures.rng(11)
	var stayed: int = 0
	var gone: int = 0
	for _i in range(300):
		# A fresh run each time: a rolled Amnesia lays a curse card in the pack, and a
		# rolled Normality would cap the uses this loop can make.
		GameState.reset_run()
		GameState.luck = 0
		GameState.loot_items.append(PillSystem.golden_entry())
		var out: Dictionary = LootSystem.use_loot(0, {"rng": rng})
		if GameState.loot_items.any(func(e): return e is Dictionary and PillSystem.is_golden(e)):
			stayed += 1
			assert_true(str(out["logs"]).contains("still in your pack"), str(out["logs"]))
		else:
			gone += 1
			assert_true(str(out["logs"]).contains("crumbles away"), str(out["logs"]))
	assert_gt(gone, 0, "the 10% comes up sometimes")
	assert_gt(stayed, 240, "and it is a tenth, not a coin (%d of 300 stayed)" % stayed)

func test_golden_pills_drop_at_isaacs_odds() -> void:
	GameState.luck = 0
	var rng := Fixtures.rng(5)
	var golden: int = 0
	var golden_horse: int = 0
	var n: int = 40000
	for _i in range(n):
		var e: Dictionary = PillSystem.roll_pill_loot(rng)
		if PillSystem.is_golden(e):
			golden += 1
			if bool(e.get("horse", false)):
				golden_horse += 1
	# 0.76% of 40,000 is 304: a wide band either side, so the test pins "rare, not
	# never and not common" rather than a seed.
	assert_between(golden, 180, 450, "about 0.76%% of pill drops are golden (%d)" % golden)
	assert_lt(golden_horse, golden / 3, "and the horse gold is the rarer of the two")
