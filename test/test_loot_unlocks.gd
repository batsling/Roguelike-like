extends GutTest

# LOOT UNLOCKS (docs/achievements.md, the owner, 29 Nov 2026): five pieces that are
# unlocks in their own games are locked here too. A locked piece is never ROLLED,
# each is counted its own way, and in the Collection a locked piece not yet seen
# carries a lock on its silhouette.
#
# The suite runs with `Achievements.bypass` ON (test/pre_run_hook.gd), which is
# also what keeps these pieces in every other file's rolls; this file turns it off.

const Fixtures := preload("res://test/helpers/fixtures.gd")

const PIECES := {
	"item/red_candle": "donated",
	"card/ancient_recall": "loot_uses",
	"trinket/hairpin": "effect_charges",
	"item/crown": "level",
	"card/blueprint": "runs_won",
}

var _saved_achievements: Dictionary
var _saved: Dictionary
var _saved_seen: Dictionary

func before_each() -> void:
	_saved_achievements = GameStats.achievements.duplicate(true)
	_saved_seen = GameStats.seen.duplicate(true)
	_saved = {"uses": GameStats.loot_uses_total, "charges": GameStats.effect_charges_total,
		"bank": GameStats.donation_bank_total, "best": GameStats.donation_best_total,
		"ladder": GameStats.player_fracture_log.duplicate(true),
		"legacy": GameStats.fracture_log.duplicate(true),
		"unlock": Settings.unlock_everything}
	GameStats.achievements = {}
	GameStats.loot_uses_total = 0
	GameStats.effect_charges_total = 0
	GameStats.donation_bank_total = 0
	GameStats.donation_best_total = 0
	GameStats.player_fracture_log = {}
	GameStats.fracture_log = {}
	Settings.unlock_everything = false
	Achievements.bypass = false
	GameState.reset_run()
	Notifications.clear()

func after_each() -> void:
	Achievements.bypass = true
	GameStats.seen_bypass = true
	GameState.reset_run()
	GameStats.achievements = _saved_achievements
	GameStats.seen = _saved_seen
	GameStats.loot_uses_total = _saved["uses"]
	GameStats.effect_charges_total = _saved["charges"]
	GameStats.donation_bank_total = _saved["bank"]
	GameStats.donation_best_total = _saved["best"]
	GameStats.player_fracture_log = _saved["ladder"]
	GameStats.fracture_log = _saved["legacy"]
	Settings.unlock_everything = _saved["unlock"]
	GameStats.save_data()

func _ach(key: String) -> AchievementData:
	return Achievements.for_loot(key)

func _done(key: String) -> void:
	var a: AchievementData = _ach(key)
	GameStats.note_achievement(a.id, a.goal, a.goal)

# --- the data ---------------------------------------------------------------------

func test_each_piece_is_named_by_one_loot_achievement_counted_its_own_way() -> void:
	for key in PIECES:
		var a: AchievementData = _ach(key)
		assert_not_null(a, "%s has an achievement" % key)
		if a == null:
			continue
		assert_eq(a.tab, "Loot", "%s is under the Loot tab" % key)
		assert_eq(a.metric, PIECES[key], "%s is counted by %s" % [key, PIECES[key]])
		assert_not_null(Achievements.loot_def_for(key), "%s is real loot" % key)
		assert_true(Achievements.loot_locked(key), "%s starts locked" % key)
	assert_eq([_ach("item/red_candle").goal, _ach("card/ancient_recall").goal,
		_ach("trinket/hairpin").goal, _ach("item/crown").goal, _ach("card/blueprint").goal],
		[400, 20, 20, 10, 1], "the owner's numbers")
	assert_true(_ach("item/crown").is_run_scope(), "level 10 in ONE run")

func test_a_definition_and_its_pack_entry_share_a_key() -> void:
	assert_eq(Achievements.def_key(Data.get_item2(&"red_candle")), "item/red_candle")
	assert_eq(Achievements.def_key(Data.get_card(&"blueprint")), "card/blueprint")
	assert_eq(Achievements.def_key(Data.get_trinket(&"hairpin")), "trinket/hairpin")

func test_nothing_is_locked_under_the_suite_switch_or_unlock_everything() -> void:
	Achievements.bypass = true
	assert_true(Achievements.locked_loot().is_empty())
	Achievements.bypass = false
	Settings.unlock_everything = true
	assert_true(Achievements.locked_loot().is_empty())
	assert_false(Achievements.loot_locked("card/blueprint"))

# --- locked loot is never rolled ---------------------------------------------------

func test_a_locked_relic_is_in_no_relic_pool() -> void:
	var ids: Array = Data.reward_item2_pool().map(func(it): return it.id)
	assert_false(ids.has(&"red_candle"), "Red Candle is locked out of the pool")
	assert_false(ids.has(&"crown"), "and Crown")
	for rarity in range(4):
		assert_false(Data.reward_item2_pool_of(rarity).any(
			func(it): return it.id == &"red_candle" or it.id == &"crown"))
	var rng := Fixtures.rng(11)
	for _i in 60:
		for it in Data.roll_chest(rng, 3):
			assert_false((it as ItemData).id in [&"red_candle", &"crown"], "never in a chest")

func test_a_locked_card_or_trinket_never_rolls() -> void:
	var rng := Fixtures.rng(5)
	for _i in 400:
		var c: CardData = Data.roll_card(rng)
		assert_false(c.id in [&"blueprint", &"ancient_recall"], "no locked card")
		var t: TrinketData = Data.roll_trinket(rng)
		assert_ne(t.id, &"hairpin", "no locked trinket")
	for _i in 100:
		# Blueprint is a joker: a "random joker card" leaves it out too.
		var j: CardData = Data.roll_card(rng, "joker")
		if j != null:
			assert_ne(j.id, &"blueprint")

func test_an_unlocked_piece_rolls_again_at_once() -> void:
	assert_false(Data.reward_item2_pool().any(func(it): return it.id == &"red_candle"))
	_done("item/red_candle")
	assert_false(Achievements.loot_locked("item/red_candle"))
	assert_true(Data.reward_item2_pool().any(func(it): return it.id == &"red_candle"),
		"the cached pool notices the lock opening, mid-run")
	assert_false(Data.reward_item2_pool().any(func(it): return it.id == &"crown"),
		"and only that one")

# --- the counts ---------------------------------------------------------------------

func test_red_candle_counts_the_donation_machines_bank() -> void:
	var a: AchievementData = _ach("item/red_candle")
	GameStats.donation_best_total = 399
	Achievements.check(false)
	assert_false(Achievements.is_done(a))
	assert_eq(Achievements.progress(a), 399)
	GameStats.donation_best_total = 400
	Achievements.check(false)
	assert_true(Achievements.is_done(a), "400 gold in the machine")

func test_ancient_recall_counts_a_piece_of_loot_used_once_and_not_a_relic() -> void:
	assert_true(GameState.take_loot_entry_at({"type": "potion", "id": &"potion_of_uselessness"}, 0))
	LootSystem.use_loot(GameState.loot_index_at_slot(0))
	await wait_frames(1)
	assert_eq(GameStats.loot_uses_total, 1, "a potion drunk is one use")
	assert_eq(Achievements.progress(_ach("card/ancient_recall")), 1)
	# A relic's active is not loot (the owner, 29 Nov 2026).
	var before: int = GameStats.loot_uses_total
	GameState.note_action()
	assert_eq(GameStats.loot_uses_total, before, "an action is not a loot use by itself")

func test_ancient_recall_opens_at_twenty() -> void:
	GameStats.loot_uses_total = 19
	GameStats.note_loot_use()
	await wait_frames(1)
	assert_true(Achievements.is_done(_ach("card/ancient_recall")))

func test_hairpin_counts_an_effect_once_however_many_charges_it_puts_on() -> void:
	assert_true(GameState.take_loot_entry_at({"type": "wand", "id": &"wand_of_nothing",
		"charges": 0}, 0))
	var wand: Dictionary = Fixtures.at(0)
	if WandSystem.max_charges(wand) < 3:
		pending("Wand of Nothing holds fewer than 3 charges")
		return
	CardSystem.charge_chosen(wand, 3)
	assert_eq(WandSystem.charges_of(wand), 3, "three charges landed")
	assert_eq(GameStats.effect_charges_total, 1, "one effect is one time (the owner)")
	# Full: the effect charged nothing, so it is not counted.
	wand["charges"] = WandSystem.max_charges(wand)
	CardSystem.charge_chosen(wand, 1)
	assert_eq(GameStats.effect_charges_total, 1, "a charge that landed nowhere")

func test_hairpin_leaves_out_the_charges_that_are_not_effects() -> void:
	assert_true(GameState.take_loot_entry_at({"type": "wand", "id": &"wand_of_nothing",
		"charges": 0}, 0))
	# The charge every game hands out at its end, and the door a weapon's own goal
	# and a food's count come through.
	GameState.charge_all_items(1)
	GameState.charge_loot_entry(Fixtures.at(0), 1)
	assert_eq(GameStats.effect_charges_total, 0)
	# What does count: a random charge from an effect (a penny, a Hairpin).
	Fixtures.at(0)["charges"] = 0
	EffectSystem._h_charge_random({"type": "charge_random", "value": 1}, {})
	assert_eq(GameStats.effect_charges_total, 1)

func test_crown_counts_the_heros_level_in_one_run() -> void:
	var a: AchievementData = _ach("item/crown")
	GameState.character_id = Data.all_characters2()[0].id
	GameState.player_level = 1
	for _i in 8:
		GameState.grant_level_up()
	assert_eq(GameState.player_level, 9)
	assert_false(Achievements.is_done(a), "level 9 is not 10")
	assert_eq(Achievements.progress(a), 9, "the best run is remembered")
	GameState.reset_run()
	assert_eq(Achievements.progress(a), 9, "and kept once the run is over")
	GameState.character_id = Data.all_characters2()[0].id
	GameState.player_level = 9
	GameState.grant_level_up()
	assert_true(Achievements.is_done(a), "level 10 in a run")

func test_blueprint_counts_runs_won_and_not_custom_ones() -> void:
	var a: AchievementData = _ach("card/blueprint")
	assert_eq(GameStats.runs_won_counted(), 0)
	GameStats.player_fracture_log = {"basic": {"best": 0, "won_0": 1}}
	Achievements.check(false)
	assert_true(Achievements.is_done(a), "a run won")

func test_a_finished_loot_achievement_says_which_piece() -> void:
	GameStats.donation_best_total = 400
	Achievements.check(true)
	var said: String = ""
	for n in Notifications.history:
		said += String(n.get("text", "")) + "\n"
	assert_string_contains(said, "New loot: Red Candle")

# --- the lock on the silhouette --------------------------------------------------------

func _collection_at(kind: String, id) -> Collection:
	var col := Collection.new()
	add_child_autofree(col)
	col._open_entry(kind, id)
	return col

func _cell(col: Collection, kind: String, id) -> Control:
	for entry in col._nav:
		var panel = entry["panel"]
		if is_instance_valid(panel) and String(panel.get_meta(&"entry", "")) \
				== "%s:%s" % [kind, String(id)]:
			return panel
	return null

func test_a_locked_piece_not_seen_has_a_lock_on_its_silhouette() -> void:
	GameStats.seen_bypass = false
	GameStats.seen = {}
	var col := _collection_at("card", &"blueprint")
	var cell: Control = _cell(col, "card", &"blueprint")
	assert_not_null(cell, "Blueprint's cell")
	if cell == null:
		return
	assert_true(cell.has_meta(&"unseen") and cell.has_meta(&"locked"))
	var lock := cell.find_child("LockBadge", true, false) as Label
	assert_not_null(lock, "a lock on the silhouette")
	if lock != null:
		assert_eq(lock.text, UITheme.LOCK_GLYPH)
		var pic := lock.get_parent() as TextureRect
		assert_eq(pic.self_modulate, Collection.UNSEEN_ART, "the picture is still black")
		assert_eq(pic.modulate, Color.WHITE, "and the lock is not")
	# Its page says what opens it.
	var text: String = ""
	for l in col._detail_box.find_children("*", "Label", true, false):
		text += (l as Label).text + "\n"
	assert_string_contains(text, "Locked")
	assert_string_contains(text, _ach("card/blueprint").description)

func test_an_unseen_piece_nothing_locks_has_no_lock() -> void:
	GameStats.seen_bypass = false
	GameStats.seen = {}
	var col := _collection_at("card", &"bloodletting")
	var cell: Control = _cell(col, "card", &"bloodletting")
	if cell == null:
		pending("no Bloodletting card")
		return
	assert_true(cell.has_meta(&"unseen"))
	assert_null(cell.find_child("LockBadge", true, false), "unseen, not locked")

func test_an_unlocked_piece_loses_its_lock() -> void:
	GameStats.seen_bypass = false
	GameStats.seen = {}
	_done("card/blueprint")
	var col := _collection_at("card", &"blueprint")
	var cell: Control = _cell(col, "card", &"blueprint")
	assert_not_null(cell)
	if cell != null:
		assert_null(cell.find_child("LockBadge", true, false), "still unseen, no longer locked")

func test_a_locked_unseen_character_has_a_lock_too() -> void:
	GameStats.seen_bypass = false
	GameStats.seen = {}
	var col := _collection_at("character", &"zoe")
	var cell: Control = _cell(col, "character", &"zoe")
	assert_not_null(cell, "Zoe's cell")
	if cell != null:
		assert_not_null(cell.find_child("LockBadge", true, false), "Zoe is locked and unseen")

# THE LOCK IS AN ICON TO EARN (the owner, 29 Nov 2026): the 🔒 is a glyph like the
# others, so a worn lock icon stands in for it wherever it is written — the
# silhouette's badge included, which is a 🔒 Label.
func test_the_lock_is_an_icon_kind_and_a_worn_glyph() -> void:
	assert_true(CosmeticCatalog.KINDS.has("lock"))
	assert_eq(String(Cosmetics.GLYPHS.get(UITheme.LOCK_GLYPH, "")), "lock")
	assert_true(CustomizeScreen.KIND_NAMES.has("lock") and CustomizeScreen.KIND_GLYPHS.has("lock"))
	var art := TextureRect.new()
	art.texture = PlaceholderTexture2D.new()
	autofree(art)
	var badge: Label = UITheme.lock_silhouette(art)
	assert_eq(badge.text, UITheme.LOCK_GLYPH, "the badge is the glyph, which a worn icon swaps")
