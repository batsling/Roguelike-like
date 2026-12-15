extends GutTest

# PLAYERS (docs/players-design.md; the owner, 13 Nov 2026): the first pick of a
# run, carrying its mechanics and the Fracture ladder. Two to start — the basic
# player (the game as it is) and Retro Bat (Hunger and Unidentified Equipment, locked
# behind 20 traditional roguelikes). The ladder's own tests are in
# test_fracture.gd; this file is the players, Hunger and the weapon roll.

const Fixtures := preload("res://test/helpers/fixtures.gd")

const RETRO_BAT := &"retro_bat"
const BATSAAC := &"batsaac"
const RING := &"lightning_ring"   # a 1x1 weapon, Stun 1

func before_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	SaveSystem.cancel_pending_resume()

# Zagreus starts with an empty pack, so slot 0 is free for what a test puts there.
func _start(player: StringName) -> void:
	GameLoop2.start_run(Data.get_character2(&"zagreus"), player)

# --- the roster ---------------------------------------------------------------

func test_the_three_players_load_basic_first() -> void:
	var ids: Array = Data.all_players().map(func(p): return p.id)
	assert_eq(ids, [&"basic", RETRO_BAT, BATSAAC], "the sheet's order")
	assert_eq(Data.all_players().size(), Fixtures.tres_count("res://data/players/"))

func test_basic_has_no_mechanics_and_no_art() -> void:
	var basic: PlayerData = Data.get_player(Data.BASIC_PLAYER)
	assert_true(basic.mechanics.is_empty(), "the game as it is")
	assert_null(basic.portrait, "no art yet: the picker says its name instead")

func test_retro_bat_has_hunger_and_unidentified_equipment_and_crisp_art() -> void:
	var bat: PlayerData = Data.get_player(RETRO_BAT)
	assert_eq(bat.mechanics, [&"hunger", &"unidentified_equipment"] as Array[StringName])
	assert_not_null(bat.portrait)
	# Stored at its true pixel size (its empty border trimmed); the screens scale
	# it up without smoothing.
	assert_eq(bat.portrait.get_size(), Vector2(10, 15))
	for m in bat.mechanics:
		assert_ne(PlayerData.mechanic_line(m), "", "%s says what it does" % m)

# THE `mechanics` SHEET (the owner, 14 Nov 2026): a mechanic's name and sentence
# are a row there, and a player's Mechanics cell is a mix of those rows.
func test_every_mechanic_is_a_row_of_the_mechanics_sheet_and_has_a_rule() -> void:
	assert_eq(Data.all_mechanics().size(), Fixtures.tres_count("res://data/mechanics/"))
	for d in Data.all_mechanics():
		assert_ne(d.display_name, "", "%s has a name" % d.id)
		assert_ne(d.description, "", "%s says what it does" % d.id)
		assert_true(PlayerData.MECHANICS.has(d.id), "%s has a rule in code" % d.id)
	for m in PlayerData.MECHANICS:
		assert_not_null(Data.get_mechanic(m), "%s is on the sheet" % m)
	for pl in Data.all_players():
		for m in pl.mechanics:
			assert_not_null(Data.get_mechanic(m), "%s carries a real mechanic" % pl.display_name)
	assert_eq(PlayerData.mechanic_name(&"unidentified_equipment"), "Unidentified Equipment")

# Hunger's numbers are typed into its sentence on the sheet; the rules are code.
func test_hungers_sentence_says_the_numbers_the_rules_use() -> void:
	var line: String = PlayerData.mechanic_line(&"hunger")
	assert_string_contains(line, "Start with %d Hunger" % HungerSystem.START)
	assert_string_contains(line, "at most %d" % HungerSystem.MAX)
	assert_string_contains(line, "lose %d Health" % HungerSystem.STARVE_DAMAGE)

# Batsaac's art is painted, not pixel art: kept at its full size (the transparent
# margin trimmed). His one mechanic is the Devil and Angel Deals (the owner, 21 Nov
# 2026; docs/deal-rooms-design.md, test_deal_rooms.gd).
func test_batsaac_is_painted_art_with_the_deal_rooms() -> void:
	var bat: PlayerData = Data.get_player(BATSAAC)
	assert_not_null(bat)
	assert_eq(bat.mechanics, [&"devil_and_angel_deals"] as Array[StringName])
	assert_not_null(bat.portrait)
	assert_gt(bat.portrait.get_height(), 500, "full resolution, not a thumbnail")
	assert_null(Achievements.for_player(BATSAAC), "nothing locks him yet")

func test_a_run_is_the_basic_player_unless_told_otherwise() -> void:
	GameLoop2.start_run(Data.all_characters2()[0])
	assert_eq(GameState.player_id, Data.BASIC_PLAYER)
	_start(&"nobody")
	assert_eq(GameState.player_id, Data.BASIC_PLAYER, "an unknown id falls back")

func test_the_player_and_hunger_survive_a_save() -> void:
	_start(RETRO_BAT)
	GameState.hunger = 1
	var payload: Dictionary = SaveSystem._build_payload()
	GameState.reset_run()
	SaveSystem._apply_save_data(payload)
	assert_eq(GameState.player_id, RETRO_BAT)
	assert_eq(GameState.hunger, 1)

func test_a_save_from_before_players_is_the_basic_player() -> void:
	_start(RETRO_BAT)
	var payload: Dictionary = SaveSystem._build_payload()
	payload.erase("player_id")
	payload.erase("hunger")
	SaveSystem._apply_save_data(payload)
	assert_eq(GameState.player_id, Data.BASIC_PLAYER)
	assert_eq(GameState.hunger, 0)

# --- Hunger -------------------------------------------------------------------

func test_hunger_starts_at_three_for_retro_bat_and_is_off_for_basic() -> void:
	_start(RETRO_BAT)
	assert_true(HungerSystem.active())
	assert_eq(GameState.hunger, HungerSystem.START)
	_start(Data.BASIC_PLAYER)
	assert_false(HungerSystem.active())
	assert_eq(GameState.hunger, 0)
	assert_eq(HungerSystem.feed(1), 0, "a player without it is never fed")
	var hp: int = GameState.hp
	HungerSystem.game_finished()
	assert_eq(GameState.hp, hp, "nor starved")

func test_each_game_finished_costs_one_and_the_one_that_empties_you_is_free() -> void:
	_start(RETRO_BAT)
	var hp: int = GameState.hp
	for want in [2, 1, 0]:
		assert_eq(HungerSystem.game_finished(), 0, "no Health while there was food")
		assert_eq(GameState.hunger, want)
	assert_eq(GameState.hp, hp, "reaching 0 does not hurt")

func test_a_game_finished_already_empty_costs_two_health() -> void:
	_start(RETRO_BAT)
	GameState.hunger = 0
	var hp: int = GameState.hp
	assert_eq(HungerSystem.game_finished(), HungerSystem.STARVE_DAMAGE)
	assert_eq(GameState.hp, hp - HungerSystem.STARVE_DAMAGE)
	assert_eq(GameState.hunger, 0, "and stays empty")

func test_a_lost_run_costs_health_only_when_already_empty() -> void:
	_start(RETRO_BAT)
	var hp: int = GameState.hp
	assert_eq(HungerSystem.run_lost(), 0, "fed: a lost run costs no Health")
	assert_eq(GameState.hunger, HungerSystem.START, "nor Hunger")
	GameState.hunger = 0
	assert_eq(HungerSystem.run_lost(), HungerSystem.STARVE_DAMAGE)
	assert_eq(GameState.hp, hp - HungerSystem.STARVE_DAMAGE)

func test_starving_to_zero_health_ends_the_run() -> void:
	_start(RETRO_BAT)
	GameState.hunger = 0
	GameState.set_hp(HungerSystem.STARVE_DAMAGE)
	HungerSystem.game_finished()
	assert_true(GameLoop2.run_over, "the run is lost there and then")

func test_hunger_is_capped_at_five() -> void:
	_start(RETRO_BAT)
	assert_eq(HungerSystem.feed(10), HungerSystem.MAX - HungerSystem.START)
	assert_eq(GameState.hunger, HungerSystem.MAX)
	assert_true(HungerSystem.is_full())

func test_drinking_a_potion_feeds_one() -> void:
	_start(RETRO_BAT)
	GameState.hunger = 1
	var potion: PotionData = Data.all_potions()[0]
	PotionSystem.quaff_potion({"type": "potion", "id": potion.id}, {"rng": Fixtures.rng()})
	assert_eq(GameState.hunger, 2)

func test_eating_a_food_relic_destroys_it_for_one() -> void:
	_start(RETRO_BAT)
	GameState.hunger = 1
	var lunch: ItemData = Fixtures.give(self, &"lunch")
	assert_true(HungerSystem.edible().has(lunch), "a food-tagged relic is edible")
	assert_true(HungerSystem.can_eat())
	assert_true(HungerSystem.eat(lunch))
	assert_eq(GameState.hunger, 2)
	assert_false(GameState.inventory.has(lunch), "and it is gone")

func test_eating_a_food_piece_destroys_it_for_one() -> void:
	_start(RETRO_BAT)
	GameState.hunger = 1
	var garlic: Dictionary = Fixtures.trinket(self, &"garlic", 0)
	assert_true(HungerSystem.edible().any(func(e): return is_same(e, garlic)))
	assert_true(HungerSystem.eat(garlic))
	assert_eq(GameState.hunger, 2)
	assert_false(GameState.loot_items.any(func(e): return is_same(e, garlic)))

func test_nothing_is_eaten_when_full() -> void:
	_start(RETRO_BAT)
	GameState.hunger = HungerSystem.MAX
	var lunch: ItemData = Fixtures.give(self, &"lunch")
	assert_false(HungerSystem.can_eat(), "the button greys out")
	assert_false(HungerSystem.eat(lunch))
	assert_true(GameState.inventory.has(lunch), "the food is not wasted")

func test_what_is_not_food_cannot_be_eaten() -> void:
	_start(RETRO_BAT)
	GameState.hunger = 1
	var w: Dictionary = GameState.add_weapon_loot(RING)
	assert_false(HungerSystem.edible().any(func(e): return is_same(e, w)))
	assert_false(HungerSystem.eat(w))

# --- Unidentified equipment -------------------------------------------------------

func test_retro_bat_finds_weapons_rolled_and_unknown() -> void:
	_start(RETRO_BAT)
	var w: Dictionary = GameState.add_weapon_loot(RING)
	assert_true(WeaponSystem.has_roll(w), "a found weapon is rolled")
	assert_between(WeaponSystem.roll_of(w), -2, 2)
	assert_false(WeaponSystem.roll_known(w))
	assert_eq(LootSystem.display_name(w), "Lightning Ring +?")
	assert_false(LootSystem.is_identified(w), "Identify can be spent on it")

func test_the_basic_player_finds_plain_weapons() -> void:
	_start(Data.BASIC_PLAYER)
	var w: Dictionary = GameState.add_weapon_loot(RING)
	assert_false(WeaponSystem.has_roll(w))
	assert_eq(LootSystem.display_name(w), "Lightning Ring")

func test_a_starting_weapon_is_never_rolled() -> void:
	var antonio: CharacterData = Data.get_character2(&"antonio_belpaese")
	GameLoop2.start_run(antonio, RETRO_BAT)
	var whips: Array = GameState.loot_items.filter(func(e): return WeaponSystem.is_weapon(e))
	assert_eq(whips.size(), 1, "Antonio starts with his Whip")
	assert_false(WeaponSystem.has_roll(whips[0]), "the kit is not a find")

func test_the_roll_follows_the_owners_weights() -> void:
	var counts: Dictionary = {}
	var rng := Fixtures.rng(11)
	for _i in range(5000):
		var r: int = WeaponSystem.roll_modifier(rng)
		counts[r] = int(counts.get(r, 0)) + 1
	assert_eq(counts.keys().filter(func(k): return k < -2 or k > 2), [])
	assert_almost_eq(float(counts[0]) / 5000.0, 0.40, 0.04, "unchanged 40%")
	assert_almost_eq(float(counts[1]) / 5000.0, 0.20, 0.03, "+1 20%")
	assert_almost_eq(float(counts[-2]) / 5000.0, 0.10, 0.03, "-2 10%")

func _rolled(roll: int) -> int:
	_start(RETRO_BAT)
	var w: Dictionary = GameState.add_weapon_loot(RING)
	w["roll"] = roll
	w["roll_known"] = false
	return Fixtures.index_of(w)

func test_a_hidden_roll_still_lands_on_the_swing() -> void:
	var i: int = _rolled(2)
	assert_eq(WeaponSystem.stun_for(i), 3, "1 + the hidden +2")
	assert_eq(WeaponSystem.stun_parts(i).size(), 1, "but the breakdown does not show it")

func test_a_minus_cannot_take_the_stun_below_zero() -> void:
	var i: int = _rolled(-2)
	assert_eq(WeaponSystem.stun_for(i), 0)

func test_the_first_swing_identifies_it() -> void:
	var i: int = _rolled(1)
	var w: Dictionary = GameState.loot_items[i]
	w["charges"] = WeaponSystem.max_charges(w)
	LootSystem.use_loot(i, {"target": GameLoop2.OFF_FIELD})
	assert_true(WeaponSystem.roll_known(w))
	assert_eq(LootSystem.display_name(w), "Lightning Ring +1")
	assert_false(WeaponSystem.is_cursed(w))

func test_identify_reveals_it_too() -> void:
	var i: int = _rolled(-1)
	var w: Dictionary = GameState.loot_items[i]
	assert_true(LootSystem.carried_unidentified().any(func(e): return is_same(e, w)))
	assert_true(LootSystem.identify(w))
	assert_eq(LootSystem.display_name(w), "Lightning Ring -1")
	assert_true(WeaponSystem.is_cursed(w), "a known minus is cursed")

func test_an_unknown_minus_can_still_be_moved_and_dropped() -> void:
	var i: int = _rolled(-2)
	assert_false(GameState.is_pinned(GameState.loot_items[i]), "nobody knows to be stuck yet")
	var w: Dictionary = GameState.loot_items[i]
	GameState.discard_loot_at(i)
	assert_false(GameState.loot_items.has(w))

func test_a_cursed_weapon_is_stuck_where_it_sits() -> void:
	var i: int = _rolled(-1)
	var w: Dictionary = GameState.loot_items[i]
	WeaponSystem.reveal(w)
	var slot: int = GameState.loot_slot_of(i)
	assert_true(GameState.is_pinned(w))
	assert_false(GameState.move_loot(slot, slot + 1), "it does not move")
	assert_false(GameState.can_move_loot(slot, slot + 1))
	assert_false(GameState.turn_loot(i, 1), "or turn")
	GameState.discard_loot_at(i)
	assert_true(GameState.loot_items.has(w), "or go in the bin")

func test_another_piece_cannot_shove_a_cursed_one_aside() -> void:
	var i: int = _rolled(-1)
	var w: Dictionary = GameState.loot_items[i]
	WeaponSystem.reveal(w)
	var garlic: Dictionary = Fixtures.trinket(self, &"garlic", GameState.loot_slot_of(i) + 1)
	assert_false(GameState.move_loot(GameState.loot_slot_of(Fixtures.index_of(garlic)),
		GameState.loot_slot_of(i)), "a swap would move the cursed weapon")

func test_remove_curse_frees_it_and_holds_its_stun_to_one() -> void:
	var i: int = _rolled(-2)
	var w: Dictionary = GameState.loot_items[i]
	WeaponSystem.reveal(w)
	assert_eq(ScrollSystem.cursed_weapons(), [w], "Remove Curse offers it")
	ScrollSystem.remove_curse_chosen([], [w])
	assert_false(WeaponSystem.is_cursed(w))
	assert_false(GameState.is_pinned(w), "it can move and be dropped again")
	assert_eq(WeaponSystem.stun_for(GameState.loot_items.find(w)), 1, "and lays at least 1")
	assert_eq(LootSystem.display_name(w), "Lightning Ring -2", "the minus is still its own")

func test_remove_curse_all_lifts_weapons_too() -> void:
	var i: int = _rolled(-1)
	var w: Dictionary = GameState.loot_items[i]
	WeaponSystem.reveal(w)
	var out := {"logs": [], "requests": []}
	assert_true(ScrollSystem._remove_curse("all", 1, Fixtures.rng(), out))
	assert_false(WeaponSystem.is_cursed(w))

func test_an_evolution_keeps_the_roll() -> void:
	var i: int = _rolled(2)
	var old: Dictionary = GameState.loot_items[i]
	var evo: EvolutionData = null
	for e in Data.all_evolutions():
		if e.base == RING:
			evo = e
	if evo == null:
		pending("no evolution of the Lightning Ring in the catalog")
		return
	var grown: Dictionary = WeaponSystem.new_entry(Data.get_weapon(evo.result))
	# What evolve() carries across, by the same keys.
	for key in ["roll", "roll_known", "uncursed"]:
		grown.erase(key)
		if old.has(key):
			grown[key] = old[key]
	assert_eq(WeaponSystem.roll_of(grown), 2)

# --- the player select ----------------------------------------------------------

func _picker() -> PlayerPicker:
	var host := Control.new()
	add_child_autofree(host)
	return PlayerPicker.open(host)

func test_the_picker_lists_both_and_says_basic_where_there_is_no_art() -> void:
	var picker := _picker()
	assert_not_null(picker.find_child("Tile_basic", true, false))
	assert_not_null(picker.find_child("Tile_retro_bat", true, false))
	var name_art: Label = picker.find_child("Tile_basic", true, false).find_child(
		"NameArt", true, false) as Label
	assert_not_null(name_art, "the basic player's tile is its name")
	assert_eq(name_art.text, "Basic")

func test_a_locked_retro_bat_cannot_be_picked() -> void:
	# The suite shares user:// with the game: stand on a profile that has not
	# unlocked Retro Bat for real.
	var kept = GameStats.achievements.get("player_retro_bat")
	GameStats.achievements.erase("player_retro_bat")
	Achievements.bypass = false
	var picker := _picker()
	picker.select_player(RETRO_BAT)
	var next: Button = picker.find_child("Next", true, false) as Button
	assert_true(next.disabled, "20 traditional roguelikes first")
	Achievements.bypass = true
	if kept != null:
		GameStats.achievements["player_retro_bat"] = kept

func test_next_hands_the_player_on() -> void:
	var picker := _picker()
	picker.select_player(RETRO_BAT)
	watch_signals(picker)
	(picker.find_child("Next", true, false) as Button).pressed.emit()
	assert_signal_emitted_with_parameters(picker, "chosen", [RETRO_BAT])
	assert_eq(GameStats.last_player, "retro_bat", "and it opens on them next time")

func test_the_picker_lists_retro_bat_s_mechanics() -> void:
	var picker := _picker()
	picker.select_player(RETRO_BAT)
	assert_not_null(picker.find_child("Mechanic_hunger", true, false))
	assert_not_null(picker.find_child("Mechanic_unidentified_equipment", true, false))

# --- on the run page -------------------------------------------------------------

const Page := preload("res://test/helpers/run_page.gd")

func test_handing_a_game_in_costs_hunger_and_the_header_shows_it() -> void:
	var ui = Page.build(self)
	ui.start_run(&"zagreus", RETRO_BAT)
	assert_eq(GameState.player_id, RETRO_BAT)
	assert_true(ui._hunger_chip.visible, "the bar is up for a player with Hunger")
	if not Page.play_opening(ui):
		pending("the opening start put no game in play")
		return
	assert_eq(GameState.hunger, HungerSystem.START - 1, "the opening game cost 1")
	# Five Hunger icons, a full one per point and a ghost for the rest.
	assert_eq(ui._hunger_pips.size(), HungerSystem.MAX)
	var lit: int = ui._hunger_pips.filter(func(p): return p.modulate == Color.WHITE).size()
	assert_eq(lit, GameState.hunger, "a full icon per point")
	# …shrunk properly from the big picture, the same texture for all five.
	for p in ui._hunger_pips:
		assert_eq(p.texture, UITheme.shrunk(Cosmetics.hunger_art(), ui.hunger_pip_pixels()),
			"every one is the Hunger icon")

func test_the_eat_button_shows_only_with_food_and_the_basic_player_has_no_bar() -> void:
	var ui = Page.build(self)
	ui.start_run(&"zagreus", RETRO_BAT)
	assert_false(ui._eat_btn.visible, "nothing to eat yet")
	Fixtures.give(self, &"lunch")
	assert_true(ui._eat_btn.visible, "food in the pack: Eat")
	ui.start_run(&"zagreus", Data.BASIC_PLAYER)
	assert_false(ui._hunger_chip.visible, "no Hunger, no bar")
	assert_false(ui._eat_btn.visible)

# --- the board: the character, with the player on it (docs/players-design.md §6) --

func test_the_board_draws_the_character_with_the_player_badge() -> void:
	var ui = Page.build(self)
	ui.start_run(&"isaac", BATSAAC)
	ui._board.refresh_hero()
	assert_eq(ui._board._hero_icon.texture, Data.get_character2(&"isaac").shown_portrait(),
		"the frame is the character going through the level")
	assert_true(ui._board._hero_badge.visible, "the player rides on it")
	assert_eq(ui._board._hero_badge.player, Data.get_player(BATSAAC))
	assert_true(ui._board._hero_frame.get_meta(&"character_card", false),
		"hovering the frame is the character's card")

func test_the_basic_player_leaves_the_frame_to_the_character() -> void:
	var ui = Page.build(self)
	ui.start_run(&"isaac", Data.BASIC_PLAYER)
	ui._board.refresh_hero()
	assert_eq(ui._board._hero_icon.texture, Data.get_character2(&"isaac").shown_portrait())
	assert_false(ui._board._hero_badge.visible, "no badge: the frame already is them")

func test_the_character_card_carries_the_full_portrait_and_what_matters() -> void:
	GameLoop2.start_run(Data.get_character2(&"isaac"), BATSAAC)
	var card: Control = CharacterBadge.card(Data.get_character2(&"isaac"))
	add_child_autofree(card)
	assert_not_null(card.find_child("Portrait", true, false), "the full picture")
	var text: String = Page.text_of(card)
	for want in ["Isaac", "Level 1", "Health", "LEVELS UP BY", "Small Chest", "STARTED WITH", "D6"]:
		assert_string_contains(text, want)

# --- the header: the player's token left of the character's ---------------------

func test_each_player_has_the_token_the_owner_asked_for() -> void:
	assert_eq(Data.get_player(RETRO_BAT).icon, Data.get_player(RETRO_BAT).portrait,
		"Retro Bat's token is its own picture")
	var face: Texture2D = Data.get_player(BATSAAC).icon
	assert_not_null(face)
	assert_ne(face, Data.get_player(BATSAAC).portrait, "Batsaac's is his face, cut out")
	assert_eq(face.get_size(), Vector2(52, 52), "stored at twice the 26px chip")
	assert_null(Data.get_player(Data.BASIC_PLAYER).icon, "Basic has none")

func test_the_header_shows_the_player_left_of_the_character() -> void:
	var ui = Page.build(self)
	ui.start_run(&"isaac", BATSAAC)
	var chip: TextureRect = ui._player_chip
	assert_true(chip.visible)
	assert_eq(chip.texture, Data.get_player(BATSAAC).icon)
	assert_eq(chip.get_index() + 1, ui._character_chip.get_index(), "immediately to its left")
	assert_eq(chip.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS, "a painted face is smoothed")
	ui.start_run(&"isaac", Data.BASIC_PLAYER)
	assert_false(chip.visible, "no token for a player with no art")

# THE BASIC HUNGER ICON is the 🍗, drawn; a worn one replaces it (docs/customization.md).
func test_hunger_is_an_icon_kind_with_a_drawn_default() -> void:
	assert_true(CosmeticCatalog.KINDS.has("hunger"))
	assert_true(CustomizeScreen.KIND_NAMES.has("hunger") and CustomizeScreen.KIND_GLYPHS.has("hunger"))
	var games: Array = CosmeticCatalog.icons_of("hunger").map(func(e): return String(e["game"]))
	for g in ["mewgenics", "vampire_survivors", "loop_hero"]:
		assert_has(games, g, "the owner's yes from %s" % g)
	assert_eq(Cosmetics.hunger_art(), UITheme.HUNGER_ART, "unworn: the basic 🍗")

# A big painted icon drawn at 18px is shrunk with Lanczos first, not sampled: no
# mipmaps, so sampling broke Mewgenics' outline into dots (the owner, 14 Nov 2026).
func test_a_big_icon_is_shrunk_properly_before_it_is_drawn_small() -> void:
	var big: Texture2D = load("res://images2.0/icons/Hunger/Food_Mewgenics.png")
	var small: Texture2D = UITheme.shrunk(big, 18)
	assert_eq(maxi(small.get_width(), small.get_height()), 18, "exactly the screen size it is drawn at")
	assert_eq(UITheme.shrunk(big, 18), small, "made once and kept")
	var tiny: Texture2D = load("res://images2.0/icons/Hunger/Food_Supply_Loop_Hero.png")
	assert_eq(UITheme.shrunk(tiny, 18), tiny, "pixel art (128px or under) is never softened")

# THE COPIES ARE KEPT PER PICTURE, NOT PER LOAD (the play bot, 4 Dec 2026). A
# picture nothing holds any more is freed, and the next load of it is a new object;
# keyed by that object's id, every reload made and KEPT another copy — about 45 MB
# a game. By path it is the one copy however often the picture is loaded.
func test_a_picture_loaded_again_reuses_its_copies() -> void:
	var path := "res://images2.0/icons/Hunger/Food_Mewgenics.png"
	var first: Texture2D = load(path)
	var id: int = first.get_instance_id()
	var smooth: Texture2D = UITheme.smooth_copy(first)
	var small: Texture2D = UITheme.shrunk(first, 18)
	var count: int = UITheme.kept_copy_count()
	# A RELOAD, made one: anything else on the page holding this picture keeps the
	# cached object alive, and a plain `load` then hands that same object back.
	var again: Texture2D = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_ne(again.get_instance_id(), id, "a new object for the same picture")
	assert_eq(again.resource_path, path)
	assert_eq(UITheme.smooth_copy(again), smooth, "the same mipmapped copy")
	assert_eq(UITheme.shrunk(again, 18), small, "the same shrunk copy")
	assert_eq(UITheme.kept_copy_count(), count, "and nothing new is kept")

# A picture with no path (composed at runtime) carries its own copies, so they go
# when it does rather than piling up in the cache.
func test_a_picture_with_no_path_keeps_its_copies_on_itself() -> void:
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	var made := ImageTexture.create_from_image(img)
	var count: int = UITheme.kept_copy_count()
	var smooth: Texture2D = UITheme.smooth_copy(made)
	assert_ne(smooth, made, "a copy was made")
	assert_eq(UITheme.smooth_copy(made), smooth, "and kept")
	assert_eq(UITheme.kept_copy_count(), count, "on the picture, not in the cache")


# EVERY PICTURE IS IMPORTED WITH MIPMAPS, and smoothed art reads them (the owner,
# 14 Nov 2026: make as much as possible look good). Without them a big painted
# picture drawn small is sampled and its lines break into dots.
func test_pictures_are_imported_with_mipmaps_and_drawn_with_them() -> void:
	var defaults = ProjectSettings.get_setting("importer_defaults/texture", {})
	assert_true(bool((defaults as Dictionary).get("mipmaps/generate", false)),
		"project.godot's [importer_defaults] turns mipmaps on")
	# Viewport's enum, not CanvasItem's: a 3 here would be NEAREST with mipmaps.
	assert_eq(int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter")),
		Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS, "and the canvas reads them by default")
	assert_eq(get_viewport().canvas_item_default_texture_filter,
		Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)
	var cover: Texture2D = load("res://images2.0/icons/Hunger/Food_Mewgenics.png")
	assert_true(cover.get_image().has_mipmaps(), "an imported picture carries them")

# --- Unidentified ATTACKS (the owner, 15 Nov 2026) --------------------------------
# An attack card is the other kind of loot that lays Stun on purpose, so Retro Bat
# finds those rolled too: hidden until played or identified, cursed when a minus.

func _rolled_attack(roll: int) -> Dictionary:
	_start(RETRO_BAT)
	GameState.add_card_loot(&"cleave")
	var c: Dictionary = GameState.loot_items[-1]
	c["roll"] = roll
	c["roll_known"] = false
	return c

func test_retro_bat_finds_attacks_rolled_and_unknown() -> void:
	_start(RETRO_BAT)
	GameState.add_card_loot(&"cleave")
	var c: Dictionary = GameState.loot_items[-1]
	assert_true(WeaponSystem.has_roll(c), "a found attack is rolled")
	assert_false(WeaponSystem.roll_known(c))
	assert_eq(LootSystem.display_name(c), "Cleave +?")
	assert_false(LootSystem.is_identified(c), "Identify can be spent on it")

func test_a_card_with_no_upgrade_type_is_never_rolled() -> void:
	_start(RETRO_BAT)
	for id in [&"vi_the_lovers", &"barricade", &"echo_form"]:
		GameState.add_card_loot(id)
		assert_false(WeaponSystem.has_roll(GameState.loot_items[-1]),
			"%s has no Upgrade Type, so nothing to roll" % id)

# UNIDENTIFIED EQUIPMENT (the owner, 17 Nov 2026: "make sure it works on all
# upgradable things including the new cards that aren't attacks").
func test_every_upgradeable_card_is_found_rolled() -> void:
	var n: int = 0
	for c in Data.all_cards():
		var card: CardData = c
		if card.upgrade_types.is_empty():
			continue
		_start(RETRO_BAT)
		GameState.add_card_loot(card.id)
		var e: Dictionary = GameState.loot_items[-1]
		assert_true(WeaponSystem.has_roll(e), "%s is rolled" % card.id)
		assert_false(WeaponSystem.roll_known(e), "%s is hidden" % card.id)
		assert_string_ends_with(LootSystem.display_name(e), " +?")
		n += 1
	assert_gt(n, 6, "the attacks and the other upgradeable cards")

func test_the_mechanic_is_called_unidentified_equipment() -> void:
	assert_eq(PlayerData.mechanic_name(&"unidentified_equipment"), "Unidentified Equipment")
	_start(RETRO_BAT)
	assert_true(GameState.has_mechanic(&"unidentified_equipment"))

func test_a_rolled_shield_card_lays_its_roll_and_identifies_it() -> void:
	_start(RETRO_BAT)
	GameState.add_card_loot(&"shrug_it_off")
	var c: Dictionary = GameState.loot_items[-1]
	c["roll"] = 2
	c["roll_known"] = false
	GameState.shields = 0
	# The card Shrug it Off deals is held back: an offer someone listens for is
	# theirs to place. A dealt After Image would pay Shields on this play, and
	# under Retro Bat its own hidden roll decides how many, so counting it out
	# is not enough (docs/test-flakes.md).
	var hold := func(_entries: Array) -> void: pass
	GameState.loot_offered.connect(hold)
	LootSystem.use_loot(GameState.loot_items.find(c), {})
	GameState.loot_offered.disconnect(hold)
	assert_true(WeaponSystem.roll_known(c), "played, it is known")
	assert_eq(GameState.shields, 3, "Shrug it Off's 1 and the +2")

func test_a_cursed_charge_card_is_pinned_like_a_weapon() -> void:
	_start(RETRO_BAT)
	GameState.add_card_loot(&"bloodletting")
	var c: Dictionary = GameState.loot_items[-1]
	c["roll"] = -1
	c["roll_known"] = false
	assert_true(LootSystem.identify(c))
	assert_eq(LootSystem.display_name(c), "Bloodletting -1")
	assert_true(GameState.is_pinned(c), "a known minus is cursed and stuck")

func test_the_basic_player_finds_plain_attacks() -> void:
	_start(Data.BASIC_PLAYER)
	GameState.add_card_loot(&"cleave")
	assert_false(WeaponSystem.has_roll(GameState.loot_items[-1]))
	assert_eq(LootSystem.display_name(GameState.loot_items[-1]), "Cleave")

func test_playing_an_attack_lays_its_roll_and_identifies_it() -> void:
	var c := _rolled_attack(2)
	var inst: int = Fixtures.body(Vector2i(1, 0))
	LootSystem.use_loot(GameState.loot_items.find(c), {"target": Vector2i(1, 0)})
	assert_true(WeaponSystem.roll_known(c), "played, it is known")
	assert_eq(GameLoop2.stun_stacks(GameLoop2.entry_for(inst)), 3, "Cleave's 1 and the +2")

func test_identify_reveals_an_attack_and_a_minus_curses_it() -> void:
	var c := _rolled_attack(-1)
	assert_true(LootSystem.carried_unidentified().any(func(e): return is_same(e, c)))
	assert_true(LootSystem.identify(c))
	assert_eq(LootSystem.display_name(c), "Cleave -1")
	assert_true(WeaponSystem.is_cursed(c), "a known minus is cursed")
	assert_true(GameState.is_pinned(c), "and stuck where it sits")
	assert_true(GameState.is_curse(c), "a curse like any other")
	ScrollSystem.remove_curse_chosen([], [c])
	assert_false(GameState.is_pinned(c), "Remove Curse frees it")
