extends GutTest

const Page := preload("res://test/helpers/run_page.gd")

# Smoke test for the Collection compendium: every tab builds and populates against
# the real Data autoload without runtime errors, search/filter narrows results,
# and the detail panels fill in on selection. The compendium tracks the shipping
# games-first (2.0) content — Items/Characters/Enemies come from the *2.0 sets —
# so the counts assert against Data.all_items2 / all_characters2 / the goal-enemy
# + boss sets, not the archived combat sheets.

func _new_collection() -> Collection:
	var col := Collection.new()
	add_child_autofree(col)
	return col

# `Collection._input` asks the InputMap for "backpack" on every event, so if the
# action is missing the compendium spams an error per keystroke and Tab stops
# closing it. It went missing once already: project.godot comments are ';', and
# the two '#' lines above the action were parsed as part of its NAME, leaving the
# action registered as "#Thegames-firstbuild…backpack".
func test_the_backpack_action_is_registered() -> void:
	assert_true(InputMap.has_action("backpack"),
		"project.godot must define the action Collection._input listens for")
	var keys: Array = []
	for e in InputMap.action_get_events("backpack"):
		if e is InputEventKey:
			keys.append((e as InputEventKey).keycode)
	assert_true(keys.has(KEY_TAB), "and bind it to Tab")

func test_the_fullscreen_toggle_is_registered() -> void:
	# Settings._unhandled_input listens for this on every screen, and it is the
	# only way out of a borderless fullscreen window that doesn't involve finding
	# the settings menu first.
	assert_true(InputMap.has_action("toggle_fullscreen"),
		"project.godot must define the window-mode toggle")
	var keys: Array = []
	for e in InputMap.action_get_events("toggle_fullscreen"):
		if e is InputEventKey:
			keys.append((e as InputEventKey).keycode)
	assert_true(keys.has(KEY_F11), "and bind it to F11, not %s" % str(keys))

func test_no_action_name_carries_a_comment() -> void:
	for action in InputMap.get_actions():
		assert_false(String(action).begins_with("#"),
			"'%s' is a comment that was parsed as an action name" % action)

func test_games_is_the_landing_tab() -> void:
	var col := _new_collection()
	assert_eq(col._tab, Collection.Tab.GAMES)
	assert_not_null(col._grid)
	assert_gt(col._grid.get_child_count(), 0, "the game catalog renders")

func test_items_tab_shows_the_2_0_set_and_detail_fills() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.ITEMS)
	assert_eq(col._grid.get_child_count(), Data.all_items2().size(), "every 2.0 item shows")
	assert_gt(Data.all_items2().size(), 0, "there is a 2.0 item roster")
	col._show_item_detail(Data.all_items2()[0])
	assert_gt(col._detail_box.get_child_count(), 1, "item detail populated")

func test_items_type_filter_applies() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.ITEMS)
	col._items_type = ItemData.ItemKind.PICKUP
	col._refresh()
	var expected := 0
	for it in Data.all_items2():
		if int(it.kind) == ItemData.ItemKind.PICKUP:
			expected += 1
	assert_eq(col._grid.get_child_count(), maxi(expected, 1), "type filter narrows to matching items (or the empty-state label)")

# The character page carries the same two records the game page does — the
# enemies that fell to them, and where they managed their level-up — so it has
# to survive both a blank record and a filled one.
func test_character_detail_draws_the_trophy_shelf_and_level_up_log() -> void:
	var trophies: Dictionary = GameStats.character_enemy_log.duplicate(true)
	var levels: Dictionary = GameStats.levelup_log.duplicate(true)
	GameStats.character_enemy_log.clear()
	GameStats.levelup_log.clear()
	var ch: CharacterData = Data.all_characters2()[0]
	var enemy: GoalEnemyData = Data.all_goal_enemies()[0]
	var game: GameData = Data.all_games()[0]

	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._show_character_detail(ch)
	# Counted over the whole panel: the page is a header and three sub-pages now,
	# so a new row lands inside a page rather than beside the others.
	var empty_rows: int = _descendants(col._detail_box)
	assert_gt(empty_rows, 1, "the page draws with nothing recorded")

	GameStats.record_character_enemy(ch.id, enemy.id)
	GameStats.record_level_up(game.id, ch.id)
	GameStats.set_level_up_note(game.id, ch.id, "did it on the first run")
	col._show_character_detail(ch)
	assert_gt(_descendants(col._detail_box), empty_rows,
		"a trophy and a level-up both add rows to the page")

	GameStats.character_enemy_log = trophies
	GameStats.levelup_log = levels

# THE CHARACTER'S GOALS ARE TILES, like a game's: the whole enemy roster with
# the beaten ones first and the rest dimmed, each with a HoverCard.
func test_character_page_draws_every_enemy_as_a_tile_with_a_card() -> void:
	var trophies: Dictionary = GameStats.character_enemy_log.duplicate(true)
	GameStats.character_enemy_log.clear()
	var ch: CharacterData = Data.all_characters2()[0]
	var enemy: GoalEnemyData = Data.all_goal_enemies()[0]
	GameStats.record_character_enemy(ch.id, enemy.id)
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._show_character_detail(ch)
	var tiles: Array = col._detail_box.find_children("*", "HoverPanel", true, false) \
		.filter(func(t): return t.has_meta(&"goal_key"))
	var enemy_ids: Dictionary = {}
	for e in Data.all_goal_enemies():
		enemy_ids[String(e.id)] = true
	var enemy_tiles: Array = tiles.filter(func(t): return enemy_ids.has(String(t.get_meta(&"goal_key"))))
	assert_eq(enemy_tiles.size(), Data.all_goal_enemies().size(), "the whole roster is drawn")
	var first: Control = enemy_tiles[0]
	assert_eq(String(first.get_meta(&"goal_key")), String(enemy.id), "the beaten one first")
	assert_eq(first.modulate.a, 1.0, "at full strength")
	assert_lt((enemy_tiles[1] as Control).modulate.a, 1.0, "the rest dimmed")
	var card: Control = HoverCard.of(first)
	assert_not_null(card, "its hover is a card, not plain text")
	if card != null:
		card.free()
	GameStats.character_enemy_log = trophies

# The character's games are COVERS, like an influence list: a tile per game,
# its page on a click — and a masked level-up is not one of them.
func test_character_page_draws_its_games_as_covers() -> void:
	var saved_games: Dictionary = GameStats.character_game_log.duplicate(true)
	var levels: Dictionary = GameStats.levelup_log.duplicate(true)
	GameStats.character_game_log.clear()
	GameStats.levelup_log.clear()
	var ch: CharacterData = Data.all_characters2()[0]
	var games: Array = Data.all_games()
	GameStats.record_character_game(ch.id, games[0].id)
	GameStats.record_level_up(games[1].id, ch.id)
	GameStats.record_level_up(games[2].id, ch.id, true)
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._show_character_detail(ch)
	var ids: Array = []
	_game_tiles(col._detail_box, ids)
	assert_has(ids, games[0].id, "the game beaten is a cover tile")
	assert_has(ids, games[1].id, "so is the game levelled up at")
	assert_does_not_have(ids, games[2].id, "a masked level is not this character's")
	GameStats.character_game_log = saved_games
	GameStats.levelup_log = levels

func _game_tiles(node: Node, out: Array) -> void:
	if node.has_meta(&"game_id"):
		out.append(node.get_meta(&"game_id"))
	for c in node.get_children():
		_game_tiles(c, out)

func test_game_detail_lists_who_levelled_up_there() -> void:
	var levels: Dictionary = GameStats.levelup_log.duplicate(true)
	GameStats.levelup_log.clear()
	var ch: CharacterData = Data.all_characters2()[0]
	var game: GameData = Data.all_games()[0]

	var col := _new_collection()
	col._show_game_detail(game)
	var before: int = col._detail_box.get_child_count()
	GameStats.record_level_up(game.id, ch.id)
	col._show_game_detail(game)
	assert_gt(col._detail_box.get_child_count(), before,
		"the game page gains the level-up section once something is logged")

	GameStats.levelup_log = levels

func test_characters_tab_shows_the_2_0_roster() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	assert_eq(col._grid.get_child_count(), Data.all_characters2().size(), "every 2.0 character shows")
	if Data.all_characters2().size() > 0:
		col._show_character_detail(Data.all_characters2()[0])
		assert_gt(col._detail_box.get_child_count(), 1, "character detail populated")

func test_enemies_tab_shows_only_goal_enemies() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.ENEMIES)
	assert_eq(col._grid.get_child_count(), Data.all_goal_enemies().size(), "the Enemies tab shows the normal goal-enemies only")
	assert_gt(Data.all_goal_enemies().size(), 0, "there is a goal-enemy roster")
	col._show_enemy_detail(Data.all_goal_enemies()[0])
	assert_gt(col._detail_box.get_child_count(), 1, "enemy detail populated")

func test_bosses_tab_shows_only_bosses() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.BOSSES)
	assert_eq(col._grid.get_child_count(), Data.all_bosses().size(), "the Bosses tab shows the boss roster only")
	if Data.all_bosses().size() > 0:
		col._show_enemy_detail(Data.all_bosses()[0])
		assert_gt(col._detail_box.get_child_count(), 1, "boss detail populated")

# SORT BY ABILITY. "Which of these has a trick" is the question the roster is
# browsed with — it is the one thing about a body that isn't a number — and the
# tab could sort by every number it has and not by that. Bodies carrying more
# abilities come first; the plain ones fall to the bottom, in A-Z as ever.
func test_enemies_can_be_sorted_by_whether_they_have_an_ability() -> void:
	for tab in [Collection.Tab.ENEMIES, Collection.Tab.BOSSES]:
		var col := _new_collection()
		col._set_tab(tab)
		col._enemies_sort = "ability"
		col._populate_enemies()
		var source: Array = col._enemy_source()
		if source.is_empty():
			continue
		# Read the order back off the grid by name, and check it never climbs.
		var counts: Array = []
		var by_name: Dictionary = {}
		for e in source:
			by_name[(e as GoalEnemyData).display_name] = (e as GoalEnemyData).abilities.size()
		for cell in col._grid.get_children():
			# A boss cell wears a ☠ in front of its name (Collection._enemy_cell).
			var label: String = _first_label_text(cell).replace("☠ ", "").strip_edges()
			if by_name.has(label):
				counts.append(int(by_name[label]))
		assert_gt(counts.size(), 0, "the grid is showing the roster")
		var ok := true
		for i in range(1, counts.size()):
			if counts[i] > counts[i - 1]:
				ok = false
		assert_true(ok, "everything with an ability sorts above everything without: %s"
			% str(counts.slice(0, 12)))

# The first piece of text inside a grid cell — the cell is a card of art and
# labels and the name is the first of them.
func _first_label_text(node: Node) -> String:
	if node is Label:
		return (node as Label).text
	if node is Button:
		return (node as Button).text
	for c in node.get_children():
		var found: String = _first_label_text(c)
		if found != "":
			return found
	return ""

func test_enemies_search_filters_on_goal_text() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.ENEMIES)
	var target: String = Data.all_goal_enemies()[0].display_name.substr(0, 3).to_lower()
	col._search["enemies"] = target
	col._populate_enemies()
	var expected := 0
	for e in Data.all_goal_enemies():
		if target in e.display_name.to_lower() or target in e.goal.to_lower() or target in e.source_game.to_lower():
			expected += 1
	assert_eq(col._grid.get_child_count(), maxi(expected, 1), "search corpus matches")

# --- Loot tab (scrolls + pills) --------------------------------------------
#
# One tab with two sub-tabs, because scrolls and pills are one thing to the run:
# one 50/50 payout, one nine-piece pack, one window. The tab opens on Scrolls,
# which is where it stood when it was a tab of its own.

func test_the_loot_tab_opens_on_the_scrolls_and_renders_all_of_them() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	assert_eq(col._loot_sub, Collection.LOOT_SCROLLS, "Loot opens on the scrolls")
	assert_eq(col._grid.get_child_count(), Data.all_scrolls().size(), "every 2.0 scroll shows")

func test_the_pills_sub_tab_renders_every_pill() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	col._loot_sub = Collection.LOOT_PILLS
	col._refresh()
	assert_eq(col._grid.get_child_count(), Data.all_pills().size(), "every 2.0 pill shows")

# A pill is ONE resource with TWO effects, and the 5% horse roll is the same
# colour and the same identification — so a page that showed only the normal
# dose would be describing half of what taking one can do (§4.3). The words are
# in the popup now, the way an item's are.
func test_a_pills_page_carries_both_doses() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	col._loot_sub = Collection.LOOT_PILLS
	col._refresh()
	var at: int = -1
	var pill: PillData = null
	var pills: Array = Data.all_pills().filter(func(p): return p is PillData)
	pills.sort_custom(func(a, b): return a.display_name.to_lower() < b.display_name.to_lower())
	for i in pills.size():
		if String(pills[i].horse_description).strip_edges() != "":
			pill = pills[i]
			at = i
			break
	assert_not_null(pill, "some pill has a horse dose authored")
	if pill == null:
		return
	assert_true(pill.display_name in Page.text_of(col._grid), "the grid names it")
	col._select(at)
	var text: String = Page.text_of(col._detail_box)
	assert_true(pill.display_name in text, "the popup is that pill's")
	assert_true(String(pill.description) in text, "its normal dose is described")
	assert_true(String(pill.horse_description) in text, "and so is its horse dose")

# EVERY LOOT KIND IS A GRID OF PICTURES that opens a popup, the way items are.
func test_every_loot_sub_tab_is_a_grid_that_opens_a_popup() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	for sub in [Collection.LOOT_SCROLLS, Collection.LOOT_PILLS, Collection.LOOT_POTIONS,
			Collection.LOOT_CARDS, Collection.LOOT_WANDS, Collection.LOOT_TRINKETS,
			Collection.LOOT_BAGS, Collection.LOOT_WEAPONS, Collection.LOOT_EVOLUTIONS]:
		col._loot_sub = sub
		col._refresh()
		assert_not_null(col._detail_box, "%s has a popup" % sub)
		assert_eq(col._nav.size(), col._grid.get_child_count(), "every %s cell opens" % sub)
		if col._nav.is_empty():
			continue
		col._select(0)
		assert_true(col._detail_panel.visible, "a click on a %s opens it" % sub)
		assert_gt(col._detail_box.get_child_count(), 2, "and fills it: %s" % sub)

# A PIECE WITH NO ART OF ITS OWN LOOPS THROUGH THE RUN'S DISGUISES: a pill the
# capsules, a wand the sticks, an artless potion the vials. One fixed stand-in
# would teach an association the game deals at random every run.
func test_an_artless_piece_loops_its_disguises() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	for pair in [[Collection.LOOT_PILLS, "res://images2.0/pills/"],
			[Collection.LOOT_WANDS, "res://images2.0/wands_unidentified/"]]:
		col._loot_sub = pair[0]
		col._refresh()
		for cell in col._grid.get_children():
			assert_eq(_all_of_type(cell, "Timer").size(), 1, "%s cell loops" % pair[0])
			for tr in _all_of_type(cell, "TextureRect"):
				assert_true(String(tr.texture.resource_path).begins_with(pair[1]),
					"wearing one of the run's own: %s" % tr.texture.resource_path)
	col._loot_sub = Collection.LOOT_POTIONS
	col._refresh()
	var looping: int = 0
	var still: int = 0
	for cell in col._grid.get_children():
		if _all_of_type(cell, "Timer").is_empty():
			still += 1
		else:
			looping += 1
	assert_gt(looping, 0, "an artless potion loops the vials")
	assert_gt(still, 0, "and one with its own bottle keeps it")

func test_a_loop_steps_to_another_disguise() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	col._loot_sub = Collection.LOOT_WANDS
	col._refresh()
	var cell: Node = col._grid.get_child(0)
	var tr: TextureRect = _all_of_type(cell, "TextureRect")[0]
	var before: Texture2D = tr.texture
	(_all_of_type(cell, "Timer")[0] as Timer).timeout.emit()
	assert_ne(tr.texture, before, "the stick changes")

# THE CRASH: every sort button and sub-tab rebuilds the tab it sits in from
# inside its own `pressed`, and the rebuild used to `free()` the button mid-emit
# — "freed or unreferenced while a signal is being emitted from it". The button
# is now taken off the page at once and freed once its signal is done.
func test_a_sort_button_survives_its_own_press() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	var pressed: Array = []
	for b in _all_of_type(col._content, "Button"):
		if (b as Button).text.begins_with("💊"):
			pressed.append(b)
	assert_eq(pressed.size(), 1, "the Pills sub-tab is on the page")
	if pressed.is_empty():
		return
	var b: Button = pressed[0]
	b.pressed.emit()
	assert_eq(col._loot_sub, Collection.LOOT_PILLS, "the press did its job")
	assert_true(is_instance_valid(b), "the button outlives its own signal")
	assert_false(b.is_inside_tree(), "but is already off the page")
	await get_tree().process_frame
	assert_false(is_instance_valid(b), "and is gone by the next frame")

# Every node of a type under `node`, for the tests that want the pictures rather
# than the words. (`Page.text_of`, in test/helpers/run_page.gd, is the one for the words.)
func _all_of_type(node: Node, type_name: String) -> Array:
	var out: Array = []
	if node.is_class(type_name):
		out.append(node)
	for c in node.get_children():
		out.append_array(_all_of_type(c, type_name))
	return out

# --- Events tab ------------------------------------------------------------
#
# Events were the one 2.0 set the compendium didn't carry, and they are the set
# it helps most: an event fires once, mid-run, inside a modal you answer under
# pressure, and the options you didn't take are then gone for good.

func test_events_tab_shows_every_2_0_event() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.EVENTS)
	assert_eq(col._grid.get_child_count(), Data.all_events2().size(),
		"every event in data/events2.0 has a cell")
	assert_gt(Data.all_events2().size(), 0, "and there are some to show")

# The Events tab opens on its GRID, like every other tab: an entry is a popup over
# it now, and one that opened by itself would be covering the grid you came to see.
func test_the_events_tab_opens_on_its_grid_and_a_click_fills_the_popup() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.EVENTS)
	assert_not_null(col._detail_box, "the events tab has a detail popup")
	assert_false(col._detail_panel.visible, "which is not up until something is picked")
	if col._nav.is_empty():
		pending("no events to click")
		return
	col._select(0)
	assert_true(col._detail_panel.visible, "a click opens it")
	assert_gt(col._detail_box.get_child_count(), 0, "filled in")

# The Objects tab follows the same rule. It used to open the first object's popup
# on every build — opening the tab, typing in the search, changing the sort — a
# leftover from when the detail was a pane beside the grid.
func test_the_objects_tab_opens_on_its_grid_too() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.OBJECTS)
	assert_not_null(col._detail_box, "the objects tab has a detail popup")
	assert_false(col._detail_panel.visible, "which is not up until something is picked")
	if col._nav.is_empty():
		pending("no objects to click")
		return
	col._select(0)
	assert_true(col._detail_panel.visible, "a click opens it")

# SHOPKEEPERS HAVE A TAB (the owner, 24 Oct 2026): every keeper in the roster is a
# card, and its detail puts the sheet's rule columns into words.
# The suite runs with the roster EMPTY (pre_run_hook.gd), so this puts the real one
# back for itself and takes it away again.
func test_the_shopkeepers_tab_lists_every_keeper_with_their_rules() -> void:
	var real: Dictionary = Data.get_meta("all_shopkeepers", {})
	var was: Dictionary = Data._shopkeepers.duplicate()
	Data._shopkeepers.merge(real)
	_check_shopkeepers_tab()
	Data._shopkeepers.clear()
	Data._shopkeepers.merge(was)

func _check_shopkeepers_tab() -> void:
	if Data.all_shopkeepers().is_empty():
		pending("no shopkeepers authored")
		return
	var col := _new_collection()
	col._set_tab(Collection.Tab.SHOPKEEPERS)
	assert_eq(col._nav.size(), Data.all_shopkeepers().size(), "a card per keeper")
	for k in Data.all_shopkeepers():
		var rules: Array = Collection.shopkeeper_rules(k)
		assert_true(String(rules[0]).begins_with("Shelf: "), "%s says what is on the shelf" % k.id)
		for line in rules:
			assert_false(String(line).contains("_"),
				"%s: no raw token in '%s'" % [k.id, line])
	var charon: ShopkeeperData = Data.get_shopkeeper(&"charon")
	if charon == null:
		pending("Charon is not in the roster")
		return
	var words: String = " ".join(Collection.shopkeeper_rules(charon))
	assert_string_contains(words, "Steals 4 gold")
	assert_string_contains(words, "20% off")

# An object's "If a roll lands" prose carries an {ITEM} hole the run fills with
# the relic it rolled. The reference has no roll, so the hole must not show raw.
func test_an_objects_roll_prose_never_shows_its_item_hole() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.OBJECTS)
	var checked: int = 0
	for i in col._nav.size():
		col._select(i)
		for c in col._detail_box.get_children():
			if c is Label:
				assert_false((c as Label).text.contains(EventSystem.ITEM_HOLE),
					"no raw hole: %s" % (c as Label).text)
				checked += 1
	if checked == 0:
		pending("no object detail had any labels to read")

# The Loot tab's own count is every piece its sub-tabs list, not only the first
# two (it said 18 — scrolls and pills — over 65 pieces).
func test_the_loot_tab_counts_every_kind_it_lists() -> void:
	var col := _new_collection()
	var want: int = Data.all_scrolls().size() + Data.all_pills().size() \
		+ Data.all_potions().size() + Data.all_cards().size() + Data.all_wands().size() \
		+ Data.all_trinkets().size() + Data.all_bags().size() + Data.all_weapons().size()
	var btn: Button = col._tab_buttons[Collection.Tab.LOOT]
	assert_eq(btn.text, "Loot (%d)" % want)

# Trinkets, bags, weapons and evolutions were in the game and nowhere in the
# compendium. Each is a sub-tab of Loot now, with a cell for every one.
func test_the_pack_pieces_each_have_a_loot_sub_tab() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	for pair in [[Collection.LOOT_TRINKETS, Data.all_trinkets().size()],
			[Collection.LOOT_BAGS, Data.all_bags().size()],
			[Collection.LOOT_WEAPONS, Data.all_weapons().size()],
			[Collection.LOOT_EVOLUTIONS, Data.all_evolutions().size()]]:
		col._loot_sub = pair[0]
		col._refresh()
		assert_gt(int(pair[1]), 0, "%s has content to show" % pair[0])
		assert_eq(col._grid.get_child_count(), int(pair[1]), "a cell for every one: %s" % pair[0])

func test_a_loot_sub_tab_search_narrows_it() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	col._loot_sub = Collection.LOOT_WEAPONS
	col._search["weapons"] = "zzzznotathing"
	col._refresh()
	assert_eq(col._grid.get_child_count(), 0, "nothing matches nonsense")
	col._search["weapons"] = ""
	col._refresh()
	assert_eq(col._grid.get_child_count(), Data.all_weapons().size())

# Reading a weapon's page must not touch the run's dice: the Collection opens
# mid-run, and WeaponSystem.new_entry would roll a uid off the global stream.
func test_the_weapons_page_does_not_move_the_random_stream() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOOT)
	seed(1234)
	var expected: int = randi()
	seed(1234)
	col._loot_sub = Collection.LOOT_WEAPONS
	col._refresh()
	assert_eq(randi(), expected, "the stream is where it was")

func test_a_gate_on_one_of_something_is_singular() -> void:
	var col := _new_collection()
	assert_eq(col._event_gate_text({"resource": "bombs", "value": 1}), "needs 1 bomb")
	assert_eq(col._event_gate_text({"resource": "bombs", "value": 2}), "needs 2 bombs")
	assert_eq(col._event_gate_text({"resource": "gold", "value": 1}), "needs 1 gold")

# ◀ ▶ WALK THE GRID, and the lit cell follows. The popup covers the middle of the
# screen, so the cell it is about has to say so on its own.
func test_the_arrows_step_through_the_grid_and_light_the_cell_they_land_on() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.ENEMIES)
	if col._nav.size() < 3:
		pending("the roster is too small to step through")
		return
	col._select(1)
	assert_eq(col._nav_index, 1)
	var lit: StyleBoxFlat = (col._nav[1]["panel"] as PanelContainer).get_theme_stylebox("panel")
	assert_eq(lit.border_width_left, 4, "the picked cell wears the thick rim")
	assert_false(col._nav_prev.disabled, "there is one before it")
	col._step_detail(1)
	assert_eq(col._nav_index, 2, "▶ moves on one")
	var was: StyleBoxFlat = (col._nav[1]["panel"] as PanelContainer).get_theme_stylebox("panel")
	assert_eq(was.border_width_left, 2, "and the cell it left goes back to plain")
	col._step_detail(-1)
	col._step_detail(-1)
	assert_eq(col._nav_index, 0, "◀ walks back")
	assert_true(col._nav_prev.disabled, "and stops at the first")
	col._close_detail()
	assert_eq(col._nav_index, -1, "closing lets go of the selection")
	var plain: StyleBoxFlat = (col._nav[0]["panel"] as PanelContainer).get_theme_stylebox("panel")
	assert_eq(plain.border_width_left, 2, "and unlights the cell")

# A STEP SLIDES THE NEXT CARD IN SIDEWAYS, and only once it has been fitted. It
# used to show at the cap and shrink, which on a centred card read as the next
# entry dropping in from above. Whatever the animation, it has to end visible.
func test_a_step_ends_with_the_card_shown_and_at_rest() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.ENEMIES)
	if col._nav.size() < 2:
		pending("the roster is too small to step through")
		return
	col._select(0)
	assert_eq(col._detail_panel.modulate.a, 0.0, "hidden until it has been measured")
	await wait_seconds(0.4)
	var rest_x: float = col._detail_panel.position.x
	col._step_detail(1)
	col._step_detail(1)
	await wait_seconds(0.4)
	assert_almost_eq(col._detail_panel.modulate.a, 1.0, 0.001, "the stepped-to card is shown")
	assert_almost_eq(col._detail_panel.position.x, rest_x, 1.0, "and slid back to where cards rest")
	col._close_detail()

# The detail panel is the whole point of the tab: it has to lay out EVERY event's
# choices, gates, goals and curses without tripping over an optional field.
func test_every_event_renders_its_choices_in_full() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.EVENTS)
	for ev in Data.all_events2():
		col._show_event_detail(ev)
		assert_gt(col._detail_box.get_child_count(), 0,
			"%s renders a detail panel" % ev.display_name)
		var text: String = Page.text_of(col._detail_box)
		assert_true(text.contains(ev.display_name), "which names %s" % ev.display_name)
		for c in ev.choices:
			# Through the name holes, the way the panel draws it: outside a run
			# there is no pack to fill `<potion>` / `<give>` from, so the
			# catalogue shows "Give a potion" rather than the angle brackets.
			var label: String = EventSystem.fill_name_holes(String(c.get("text", "")), c)
			if label != "":
				assert_true(text.contains(label),
					"and lists %s's option '%s'" % [ev.display_name, label])

# A RANDOM CURSE IS NAMED "Random". `add_curse random` names no row (the curse is
# rolled when the option fires), and the option's line used to read a bare
# "Curse:" — Golden Monkey's, which the owner caught. No line may end there.
func test_an_options_random_curse_reads_random() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.EVENTS)
	var found: bool = false
	for ev in Data.all_events2():
		col._show_event_detail(ev)
		var text: String = Page.text_of(col._detail_box)
		for line in text.split("\n"):
			assert_false(line.strip_edges() == "Curse card:",
				"%s has a curse line with no curse named" % ev.display_name)
		for c in ev.choices:
			if c.get("curse") is Dictionary and bool((c["curse"] as Dictionary).get("random", false)):
				found = true
				assert_true(text.contains("Curse card: Random"),
					"%s's random curse reads 'Curse card: Random'" % ev.display_name)
	if not found:
		pending("no event authors a random curse any more")

# THE ART ARRIVES, SMALL (docs/performance-backlog.md §6). The tab used to decode
# every event's art at up to 1616px on the frame it opened, and again on every
# rebuild. Now each picture comes in off a thread, shrunk once, and every cell
# whose event has art ends up showing it.
func test_every_event_cell_gets_its_art_and_it_is_kept_small() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.EVENTS)
	var frames: int = 0
	while not col._event_art_waiting.is_empty() and frames < 600:
		await wait_frames(1)
		frames += 1
	assert_true(col._event_art_waiting.is_empty(), "every picture arrived (%d frames)" % frames)
	var with_art: int = 0
	for ev in Data.all_events2():
		if col._has_event_art(ev):
			with_art += 1
	var filled: int = 0
	for r in col._grid.find_children("*", "TextureRect", true, false):
		var tex: Texture2D = (r as TextureRect).texture
		if tex == null:
			continue
		filled += 1
		assert_lte(maxi(tex.get_width(), tex.get_height()), Collection.EVENT_ART_MAX,
			"a grid picture is the shrunk copy, not the original")
	assert_eq(filled, with_art, "every event with art shows it")

# …and a second visit decodes nothing: the pictures are already there when the
# cells are built, with nothing left waiting on the thread.
func test_a_second_visit_to_the_events_tab_waits_on_nothing() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.EVENTS)
	var frames: int = 0
	while not col._event_art_waiting.is_empty() and frames < 600:
		await wait_frames(1)
		frames += 1
	col._set_tab(Collection.Tab.ITEMS)
	col._set_tab(Collection.Tab.EVENTS)
	assert_true(col._event_art_waiting.is_empty(), "the cache answered every cell at once")

# Searching an event by a word from one of its OPTIONS, not its title — the way
# anyone actually remembers one.
func test_events_search_reaches_the_choice_text() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.EVENTS)
	var total: int = Data.all_events2().size()
	col._search["events"] = "zzzznotathing"
	col._populate_events()
	assert_eq(col._grid.get_child_count(), 1,
		"a search that matches nothing shows the empty note only")
	col._search["events"] = ""
	col._populate_events()
	assert_eq(col._grid.get_child_count(), total, "and clearing it brings them all back")

# --- grid thumbnails -------------------------------------------------------
#
# The compendium's job is to let you SCAN a set — 833 games — and the grid was
# fitting three covers across. Shrinking the art is what bought the extra columns,
# so the sizes are pinned: a cell is its art plus padding, never a fixed number
# that can drift away from the art it is sized for.
#
# The second pass gave the picture back most of the width it had been sharing
# with its caption. That is the pair of properties below, and the two pull against
# each other: the art has to stay well under what the DETAIL panel shows (or there
# is no reason to open one) while owning most of its own CELL (or the compendium
# is a wall of captions with thumbnails). Both are asserted; neither number is
# written down twice.

func test_the_grid_art_is_smaller_than_the_art_you_open_to_look_at() -> void:
	assert_lt(Collection.GRID_COVER_W, Collection.DETAIL_ITEM_SIZE,
		"the grid thumbnail is smaller than the one you open to look at")
	assert_lt(Collection.GRID_ITEM_SIZE, Collection.DETAIL_ITEM_SIZE, "items")
	assert_lt(Collection.GRID_PORTRAIT_SIZE, Collection.DETAIL_PORTRAIT_SIZE, "characters")
	assert_lt(Collection.GRID_ENEMY_SIZE, Collection.DETAIL_ENEMY_SIZE, "enemies")

# THE CELL IS MOSTLY PICTURE. An item cell was 110px wide around 50px of art — a
# caption with a thumbnail on it. The art is what the tab is for, so it takes the
# majority of the width every cell reserves; `CELL_TEXT_SLACK` is the only slack
# beyond the art and the panel's own chrome, and it is the number that used to be
# 34 and quietly set the width on its own.
func test_a_cell_spends_most_of_its_width_on_the_artwork() -> void:
	for pair in [[Collection.GRID_ITEM_SIZE, "items"],
			[Collection.GRID_PORTRAIT_SIZE, "characters"],
			[Collection.GRID_ENEMY_SIZE, "enemies"],
			[Collection.GRID_EVENT_SIZE, "events"]]:
		var art: int = pair[0]
		var cell: int = art + Collection.CELL_PAD + Collection.CELL_TEXT_SLACK
		assert_gt(float(art) / float(cell), 0.6,
			"%s: %dpx of art in a %dpx cell" % [pair[1], art, cell])

# And it did not buy that by growing the cell: the whole point of the halving was
# the number of columns a row fits, and a cell that grew would hand it straight
# back.
func test_the_cells_did_not_grow_to_make_room_for_the_bigger_art() -> void:
	for pair in [[Collection.GRID_ITEM_SIZE, 110, "items"],
			[Collection.GRID_PORTRAIT_SIZE, 120, "characters"],
			[Collection.GRID_ENEMY_SIZE, 118, "enemies"],
			[Collection.GRID_EVENT_SIZE, 118, "events"]]:
		var cell: int = int(pair[0]) + Collection.CELL_PAD + Collection.CELL_TEXT_SLACK
		assert_lte(cell, int(pair[1]),
			"%s: %dpx cell, against the %dpx it was before the art grew"
				% [pair[2], cell, int(pair[1])])

func test_a_game_cell_is_no_wider_than_its_cover_needs() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.GAMES)
	assert_gt(col._grid.get_child_count(), 0, "there are games to measure")
	var cell: Control = col._grid.get_child(0)
	assert_lte(cell.custom_minimum_size.x,
		float(Collection.GRID_COVER_W + Collection.CELL_PAD),
		"a cell is its cover plus padding — %s" % cell.custom_minimum_size)
	# The old cell was 212 wide; anything near that is the halving having silently
	# come undone.
	assert_lt(cell.custom_minimum_size.x, 150.0, "and well under the 212 it used to be")

# --- what a tile says ------------------------------------------------------
#
# A grid tile's caption is the picture's NAME and at most one line of the thing
# you would sort the tab by. Everything else is in the detail panel — and every
# line these tests forbid was once on the tile, stacking up under art that had
# been shrunk to make room for it.

func _tile_text_for(tab: int, grid_index: int) -> String:
	var col := _new_collection()
	col._set_tab(tab)
	if col._grid.get_child_count() <= grid_index:
		return ""
	return Page.text_of(col._grid.get_child(grid_index))

func test_an_enemy_tile_says_type_and_tier_and_nothing_else() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.ENEMIES)
	assert_gt(col._grid.get_child_count(), 0, "there are enemies to read")
	var big: GoalEnemyData = null
	for e in Data.all_goal_enemies():
		if e is GoalEnemyData and (e.footprint_rows() > 1 or e.footprint_cols() > 1):
			big = e
			break
	if big == null:
		pending("no multi-cell enemy in the roster to check the footprint line against")
		return
	# The one with a footprint worth printing, so this cannot pass by picking an
	# enemy that never had the line to begin with.
	var text: String = Page.text_of(col._enemy_cell(big))
	assert_true(text.contains(big.display_name), "the name is there")
	assert_true(text.contains(_tier_word(big)), "and its tier: %s" % text)
	assert_false(text.contains("dmg"), "damage is detail-panel material: %s" % text)
	assert_false(text.contains("▦"), "and so is the footprint, drawn as a board: %s" % text)

func _tier_word(e: GoalEnemyData) -> String:
	return Collection.ENEMY_TIER_NAMES[clampi(e.tier_index(), 0, 3)]

func test_a_character_tile_is_a_portrait_and_a_name() -> void:
	var text: String = _tile_text_for(Collection.Tab.CHARACTERS, 0)
	assert_ne(text, "", "there is a character to read")
	assert_false(text.contains("♥"), "health belongs to the detail panel: %s" % text)

func test_an_event_tile_says_its_rarity_but_not_how_many_choices() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.EVENTS)
	assert_gt(col._grid.get_child_count(), 0, "there are events to read")
	var ev: EventData2 = Data.all_events2()[0]
	var text: String = Page.text_of(col._event_cell(ev))
	assert_true(text.contains(ev.rarity.to_upper()), "the rarity is there: %s" % text)
	assert_false(text.contains("choice"), "the choice count is not: %s" % text)

# Items KEEP their rarity — it is the one thing the tab sorts and filters by, and
# the colour on the border says it only to someone who already knows the code.
func test_an_item_tile_keeps_its_rarity() -> void:
	var col := _new_collection()
	col._set_tab(Collection.Tab.ITEMS)
	assert_gt(Data.all_items2().size(), 0, "there is an item roster")
	var it: ItemData = Data.all_items2()[0]
	var text: String = Page.text_of(col._item_cell(it))
	assert_true(text.contains(it.display_name), "the name is there")
	assert_true(text.contains(col._item_rarity_label(it).to_upper()),
		"and the rarity it is sorted by: %s" % text)

# --- the Steam shortcut ----------------------------------------------------
#
# `GameData.launch()` prefers the local install and only falls back to the store
# page, which is right for "play this" and means that for every game with a
# file_location the Steam page has no way in at all. It is offered as its own
# button wherever a game is being READ rather than played — the Collection's
# detail panel and the Atlas's star card.

func test_a_steam_page_is_recognised_only_when_it_is_a_url() -> void:
	var g := GameData.new()
	assert_false(g.has_steam_page(), "nothing authored, nothing to open")
	g.steam_page = "check folder"
	assert_false(g.has_steam_page(), "a note pointing at evidence is not a link")
	g.steam_page = "https://store.steampowered.com/app/1145360/Hades/"
	assert_true(g.has_steam_page(), "a store URL is")
	assert_eq(g.steam_app_id(), "1145360", "and its app id reads off it")

func test_a_publisher_page_still_opens_without_an_app_id() -> void:
	var g := GameData.new()
	g.steam_page = "https://www.gog.com/game/nethack"
	assert_true(g.has_steam_page(), "any http(s) page is openable")
	assert_eq(g.steam_app_id(), "", "it just isn't a Steam app link")

func test_the_game_detail_offers_the_steam_page() -> void:
	var with_page: GameData = null
	for g in Data.all_games():
		if g is GameData and g.has_steam_page():
			with_page = g
			break
	if with_page == null:
		pass_test("no game in the catalog carries a store page")
		return
	var col := _new_collection()
	col._show_game_detail(with_page)
	assert_true(Page.text_of(col._detail_box).contains("Steam page"),
		"the detail panel carries the shortcut")

func test_a_game_with_no_store_page_gets_no_steam_button() -> void:
	var bare := GameData.new()
	bare.id = &"__no_store_page__"
	bare.display_name = "Nowhere In Particular"
	var col := _new_collection()
	col._show_game_detail(bare)
	assert_false(Page.text_of(col._detail_box).contains("Steam page"),
		"and a game without one stays clean")

# --- the detail pane is a pane, not a page ----------------------------------
#
# It was 380px wide and it opened, on the Games tab, with 320px of box art — so
# the first screen of a game's entry was a picture and the first line of a name,
# and every FACT about the game (the year, the record, the ranking, the enemies
# beaten there) started below the scroll line. The pane is narrower, the cover is
# half the size and stands beside the name rather than over it, and the record is
# a line instead of a heading and two rows.

func test_the_detail_pane_still_fits_its_biggest_picture() -> void:
	# The pane is sized off the ART, which is the thing that must not shrink: the
	# enemy portrait is the largest of them, and it has to clear its frame, the
	# frame's padding and the scrollbar with room to spare. This is the assertion
	# that stops the next narrowing from silently clipping a picture.
	var widest: int = maxi(Collection.DETAIL_ENEMY_SIZE,
		maxi(Collection.DETAIL_PORTRAIT_SIZE, Collection.DETAIL_ITEM_SIZE))
	var usable: int = Collection.DETAIL_PANEL_W - 52
	assert_gt(usable, widest + Collection.DETAIL_IMAGE_PAD * 2,
		"the pane's content width (%d) clears its biggest picture (%d + padding)"
			% [usable, widest])

func test_the_games_cover_is_half_what_it_was_and_the_others_did_not_move() -> void:
	assert_lte(Collection.GAME_DETAIL_COVER, 120,
		"box art in the pane is about half the 240 it was")
	# 3:4, so this is the height it costs the top of the pane.
	assert_lt(roundi(Collection.GAME_DETAIL_COVER * 4.0 / 3.0), 200,
		"which is a header, not a first screen")
	# The other tabs' art is NOT part of this change: an item you opened the pane
	# to look at is the one thing that should not have got smaller.
	assert_eq(Collection.DETAIL_ITEM_SIZE, 132, "the item art is untouched")
	assert_eq(Collection.DETAIL_PORTRAIT_SIZE, 152, "and the portrait")
	assert_eq(Collection.DETAIL_ENEMY_SIZE, 176, "and the enemy")

func test_a_games_facts_are_on_the_first_screen_of_its_entry() -> void:
	var g: GameData = Data.all_games()[0]
	var col := _new_collection()
	col._show_game_detail(g)
	await wait_frames(2)
	# The identity block is BESIDE the cover, so the name shares the cover's rows
	# rather than starting under them.
	var head: HBoxContainer = null
	for child in col._detail_box.get_children():
		if child is HBoxContainer:
			head = child
			break
	assert_not_null(head, "the entry opens on a cover-and-identity row")
	if head == null:
		return
	assert_gte(head.get_child_count(), 1, "with the identity column in it")
	var text: String = Page.text_of(head)
	assert_string_contains(text, g.display_name, "the name is in that first row")
	assert_string_contains(text, "⚔", "and so is the lifetime record")
	# …which is a LINE now, not a section: "📊 Tracked Stats" over "Beaten … 3"
	# over "Amulet wins … 1" was a heading and two rows to say two numbers.
	assert_false(Page.text_of(col._detail_box).contains("Tracked Stats"),
		"the record needs no heading of its own any more")

func test_the_owned_toggle_is_still_a_direct_child_of_the_pane() -> void:
	# `_owned_toggle_of` below does not recurse, and neither does the player's eye:
	# tucking the tick into one of the new rows would lose it from both.
	var g: GameData = Data.all_games()[0]
	var col := _new_collection()
	col._show_game_detail(g)
	var found: bool = false
	for child in col._detail_box.get_children():
		if child is CheckButton or child is Label and String((child as Label).text).contains("own"):
			found = true
	assert_true(found, "the ownership control is a row of the pane itself")

# --- the Games tab's streamed cells -----------------------------------------
#
# 857 games, and a cell is eight nodes. Building them all was 6,896 Controls
# entering the tree, which measured 3.29s to open the tab with no rendering in the
# way — and the cost is ENTERING THE TREE, so filling the grid detached and
# re-attaching it (measured, both ways) buys nothing.
#
# So the flow holds all 857 cells, each an empty panel of exactly the size it will
# be filled at, and only the ones near the viewport carry their contents. The
# scrollbar and the scroll position are the full catalog's either way; a dozen
# cells are drawn and the rest are a scroll away.

func _filled_count(col: Collection) -> int:
	var n: int = 0
	for slot in col._cell_slots:
		if bool((slot as Dictionary).get("filled", false)):
			n += 1
	return n

func test_the_games_tab_opens_without_building_every_cell() -> void:
	var col := _new_collection()
	assert_gt(col._grid.get_child_count(), 100, "the whole catalog is in the grid")
	assert_eq(col._cell_slots.size(), col._grid.get_child_count(),
		"every cell in it has a slot")
	assert_lt(_filled_count(col), 100,
		"but only a window of them is carrying its contents")
	assert_gt(_filled_count(col), 0,
		"and the top of the list is drawn on the frame it appears")

func test_an_empty_cell_still_takes_up_a_filled_cell_s_room() -> void:
	# The whole scheme rests on this: if an empty cell were shorter than a filled
	# one, the grid's height would depend on which cells happened to be drawn and
	# the scrollbar would move under the player as they used it.
	var col := _new_collection()
	await wait_frames(4)
	var filled: Control = null
	var empty: Control = null
	for slot in col._cell_slots:
		var d: Dictionary = slot
		if bool(d.get("filled", false)):
			if filled == null:
				filled = d["cell"]
		elif empty == null:
			empty = d["cell"]
	if filled == null or empty == null:
		pending("this run's grid had no filled and empty cell to compare")
		return
	assert_eq(empty.size.y, filled.size.y,
		"an empty cell is exactly as tall as a filled one")

func test_the_cells_on_screen_are_the_ones_that_get_filled() -> void:
	var col := _new_collection()
	await wait_frames(4)
	var window: int = _filled_count(col)
	assert_gt(window, 0, "the cells that landed on screen carry their contents")
	assert_lt(window, col._cell_slots.size(),
		"and the hundreds below the fold are still empty")
	for slot in col._cell_slots:
		var d: Dictionary = slot
		if not bool(d.get("filled", false)):
			assert_eq((d["cell"] as Control).get_child_count(), 1,
				"an unfilled cell is its empty box, not a broken one")
			break

func test_scrolling_past_a_cell_gives_its_contents_back() -> void:
	# The half that actually releases memory: a cover held by a cell that is three
	# screens above the viewport is a cover the run is paying for and nobody can
	# see. Covers are freed by dropping the last reference to them, so the cell
	# letting go is what lets GameData's cache let go too.
	var col := _new_collection()
	await wait_frames(4)
	var top_slot: Dictionary = col._cell_slots[0]
	assert_true(bool(top_slot.get("filled", false)), "the first cell starts filled")
	var bar: VScrollBar = col._grid_scroll.get_v_scroll_bar()
	if bar.max_value <= col._grid_scroll.size.y:
		pending("this run's grid fits the viewport, so nothing is ever scrolled past")
		return
	bar.value = bar.max_value
	await wait_frames(4)
	assert_false(bool((col._cell_slots[0] as Dictionary).get("filled", false)),
		"scrolling to the bottom empties the cells at the top")
	assert_gt(_filled_count(col), 0, "and fills the ones that arrived")
	bar.value = 0.0
	await wait_frames(4)
	assert_true(bool((col._cell_slots[0] as Dictionary).get("filled", false)),
		"and scrolling back up fills them in again")

func test_a_filter_that_empties_the_grid_drops_the_cells_it_was_tracking() -> void:
	var col := _new_collection()
	await wait_frames(2)
	col._search["games"] = "__nothing matches this__"
	col._refresh()
	assert_eq(col._cell_slots.size(), 0,
		"the slots point at cells that no longer exist — they go with them")

# --- typing does not rebuild the tab per letter -----------------------------
#
# `text_changed` used to run `_populate()` directly, which on this tab is the
# whole catalog torn down and built again: clearing the box back to 857 games cost
# 1,347ms in _populate alone, and every rebuild but the last was thrown away by
# the next letter.

func test_a_keystroke_records_the_text_without_rebuilding_the_grid() -> void:
	var col := _new_collection()
	await wait_frames(2)
	var before: int = col._grid.get_child_count()
	var box: LineEdit = _search_box_of(col)
	assert_not_null(box, "the tab has a search box")
	box.text = "zzzznotathing"
	box.text_changed.emit("zzzznotathing")
	assert_eq(col._search["games"], "zzzznotathing",
		"the text is recorded on the keystroke, so anything reading it is current")
	assert_eq(col._grid.get_child_count(), before,
		"but the grid has not been rebuilt yet")

func test_the_grid_catches_up_once_the_typing_stops() -> void:
	var col := _new_collection()
	await wait_frames(2)
	var box: LineEdit = _search_box_of(col)
	box.text = "zzzznotathing"
	box.text_changed.emit("zzzznotathing")
	await wait_seconds(Collection.SEARCH_DEBOUNCE + 0.25)
	assert_eq(col._grid.get_child_count(), 1,
		"the debounce fires and the grid shows the empty note")

func _search_box_of(col: Collection) -> LineEdit:
	var stack: Array = [col]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is LineEdit:
			return n
		for c in n.get_children():
			stack.append(c)
	return null

# --- ticking games off as owned ---------------------------------------------
#
# The per-game half of the ownership setting (see test_ownership.gd for the
# store behind it). It is only live while the player's own list is the source:
# under the catalog's list the toggle shows what the catalog says and refuses
# the click, since a tick nothing reads would look like it had worked.

func _owned_toggle_of(box: Control) -> CheckButton:
	for child in box.get_children():
		if child is CheckButton:
			return child
	return null

func test_the_game_page_offers_an_owned_toggle() -> void:
	var was: int = Ownership.source
	Ownership.set_source(Ownership.Source.MANUAL)
	var game: GameData = Data.all_games()[0]
	var col := _new_collection()
	col._show_game_detail(game)
	var chk: CheckButton = _owned_toggle_of(col._detail_box)
	assert_not_null(chk, "the detail panel carries the toggle")
	assert_false(chk.disabled, "and it is live on the player's own list")
	assert_eq(chk.text, "I own this", "phrased as the player's own claim")
	assert_eq(chk.button_pressed, Ownership.is_owned(game))
	chk.button_pressed = true
	assert_true(Ownership.is_owned(game), "pressing it marks the game owned")
	Ownership.set_manual_owned(game.id, false)
	Ownership.set_source(was)

func test_the_toggle_is_read_only_while_the_catalog_is_the_source() -> void:
	var was: int = Ownership.source
	Ownership.set_source(Ownership.Source.SPREADSHEET)
	var game: GameData = Data.all_games()[0]
	var col := _new_collection()
	col._show_game_detail(game)
	var chk: CheckButton = _owned_toggle_of(col._detail_box)
	assert_not_null(chk)
	assert_true(chk.disabled, "the catalog's column is not the player's to edit")
	assert_eq(chk.button_pressed, game.owned, "it shows what the catalog says")
	assert_true(chk.text.contains("catalog"), "and says whose answer it is showing")
	Ownership.set_source(was)

func test_a_cell_gains_its_owned_tick_without_the_grid_being_rebuilt() -> void:
	# Rebuilding would lose the scroll position, which on 849 games means losing
	# your place on every tick — exactly while working down a list of them.
	var was: int = Ownership.source
	Ownership.set_source(Ownership.Source.MANUAL)
	var col := _new_collection()
	col._set_tab(Collection.Tab.GAMES)
	assert_gt(col._owned_marks.size(), 0, "the cells registered their ticks")
	var id: StringName = col._owned_marks.keys()[0]
	Ownership.set_manual_owned(id, false)
	col._paint_owned_mark(id)
	var badge: Button = col._owned_marks[id]
	assert_eq(badge.text, "", "an unowned cell wears an empty box")
	var cells_before: int = col._grid.get_child_count()
	Ownership.set_manual_owned(id, true)
	col._paint_owned_mark(id)
	assert_eq((col._owned_marks[id] as Button).text, "✔", "ticking it marks the cell")
	assert_eq(col._grid.get_child_count(), cells_before, "and the grid is the same grid")
	assert_same(col._owned_marks[id], badge, "the same badge, repainted in place")
	Ownership.set_manual_owned(id, false)
	Ownership.set_source(was)

func test_the_tick_sits_clear_of_the_cover_art() -> void:
	# THE OPPOSITE OF WHAT THIS USED TO ASSERT, on purpose. The tick was a child of
	# the cover's own box, inset into its top-left — the one piece of state a cell
	# carries, drawn over the one thing that identifies the game, on 865 cells
	# (`docs/layout-review-backlog.md` §3b). It is on the stat line under the cover
	# now, so what has to stay true is that it is NOT in with the art, and that the
	# art is whole.
	var col := _new_collection()
	col._set_tab(Collection.Tab.GAMES)
	var with_art: StringName = &""
	for id in col._owned_marks.keys():
		var g: GameData = Data.get_game(id)
		if g != null and g.cover_path != "":
			with_art = id
			break
	assert_ne(with_art, &"", "the grid is showing games that have art")
	var badge: Button = col._owned_marks[with_art]
	var row: Node = badge.get_parent()
	for sib in row.get_children():
		assert_false(sib is TextureRect,
			"nothing in the tick's row is a cover — it is not over the art any more")
	# It is still IN the cell, under the cover rather than beside the grid: the
	# cover's plate and the tick's row are both children of the same cell box.
	var cell_box: Node = row.get_parent()
	# Searched for rather than walked: the plate sits inside the rank badge's
	# holder (RankBadge.wrap), and inside the tier badge's wrapper too on a ranked
	# game, so its depth varies.
	var cover_found: bool = false
	for child in cell_box.get_children():
		if child == row:
			continue
		if not (child as Node).find_children("*", "TextureRect", true, false).is_empty():
			cover_found = true
	assert_true(cover_found, "the cover is in the same cell, one row above the tick")

func test_the_cover_sits_on_a_plate_that_fills_the_cell_evenly() -> void:
	# §3c: covers are 4:3, square and tall in roughly equal measure, and every one
	# is letterboxed into the same 3:4 box. The plate behind the art is what turns
	# the leftover into a frame instead of a gap, so every cell shows the same
	# rectangle whatever shape its cover is.
	var col := _new_collection()
	col._set_tab(Collection.Tab.GAMES)
	var plates: Array = []
	for slot in col._cell_slots:
		if not bool(slot.get("filled", false)):
			continue
		# The plate is the clipping PanelContainer under the cell, at whatever
		# depth the badges' holders put it.
		for p in (slot["box"] as Node).find_children("*", "PanelContainer", true, false):
			if (p as PanelContainer).clip_contents:
				plates.append(p)
	assert_gt(plates.size(), 0, "the filled cells have cover plates")
	var want := Vector2(Collection.GRID_COVER_W, roundi(Collection.GRID_COVER_W * 4.0 / 3.0))
	for plate in plates:
		assert_eq((plate as PanelContainer).custom_minimum_size, want,
			"every plate is the same 3:4 box, whatever its cover's aspect ratio")
		assert_true((plate as PanelContainer).clip_contents,
			"and clips, so a square cover cannot poke past its rounded corners")

func test_clicking_the_tick_marks_the_game_on_the_players_own_list() -> void:
	var was: int = Ownership.source
	Ownership.set_source(Ownership.Source.MANUAL)
	var col := _new_collection()
	col._set_tab(Collection.Tab.GAMES)
	var id: StringName = col._owned_marks.keys()[0]
	var badge: Button = col._owned_marks[id]
	assert_false(Ownership.owns_id(id))
	badge.emit_signal("pressed")
	assert_true(Ownership.owns_id(id), "one click marks it, without opening the game")
	assert_eq(badge.text, "✔", "and the tick repaints itself")
	badge.emit_signal("pressed")
	assert_false(Ownership.owns_id(id), "clicking again unmarks it")
	Ownership.set_source(was)

func test_the_tick_is_visible_but_lets_clicks_through_on_the_catalogs_list() -> void:
	# Not merely disabled: a disabled button still swallows the click, which would
	# make its corner of the cell a dead spot that won't open the game. (It used to
	# be the top-left corner of every COVER, which is what made this matter enough
	# to test; the tick sits on the stat line now, and the rule is the same.)
	var was: int = Ownership.source
	Ownership.set_source(Ownership.Source.SPREADSHEET)
	var col := _new_collection()
	col._set_tab(Collection.Tab.GAMES)
	var owned_id: StringName = &""
	for id in col._owned_marks.keys():
		var g: GameData = Data.get_game(id)
		if g != null and g.owned:
			owned_id = id
			break
	assert_ne(owned_id, &"", "the catalog marks games owned")
	var badge: Button = col._owned_marks[owned_id]
	assert_eq(badge.text, "✔", "the catalog's answer is still shown")
	assert_eq(badge.mouse_filter, Control.MOUSE_FILTER_IGNORE,
		"and a click on it opens the game instead of doing nothing")
	Ownership.set_source(was)

# --- the tier badge on a cover ----------------------------------------------
#
# A game the player has ranked wears its tier in the corner of its box art
# (UITheme.attach_tier_badge). The collection is the screen it matters most on:
# it is 865 covers, most of them games the player has an opinion about, and
# before this it was the one screen that knew about the tier list and said
# nothing.

func _badge_in(node: Node) -> Control:
	for c in node.get_children():
		if c is PanelContainer:
			for l in (c as Control).find_children("*", "Label", true, false):
				if TierList.tier_names.has((l as Label).text):
					return c
		var deeper: Control = _badge_in(c)
		if deeper != null:
			return deeper
	return null

func test_a_ranked_games_detail_cover_wears_its_tier() -> void:
	var game: GameData = Data.all_games()[0]
	var was_tier: int = TierList.tier_of(game.id)
	TierList.place(game.id, 0)
	var col := _new_collection()
	col._show_game_detail(game)
	assert_not_null(_badge_in(col._detail_box),
		"the cover says which tier the player put this game in")
	TierList.place(game.id, was_tier)

func test_an_unranked_games_cover_says_nothing() -> void:
	var game: GameData = Data.all_games()[1]
	var was_tier: int = TierList.tier_of(game.id)
	TierList.place(game.id, -1)          # the Unranked tray
	var col := _new_collection()
	col._show_game_detail(game)
	assert_null(_badge_in(col._detail_box),
		"no opinion recorded, so no badge — it is not a blank pill on every cover")
	TierList.place(game.id, was_tier)

# --- a game's page: wider, and drawn in pictures ------------------------------

func test_a_games_page_is_wider_and_the_other_tabs_are_not() -> void:
	var col := _new_collection()
	col._show_game_detail(Data.get_game(&"hades"))
	await wait_frames(2)
	assert_eq(col._detail_panel.custom_minimum_size.x, float(Collection.GAME_DETAIL_PANEL_W))
	col._show_item_detail(Data.all_items2()[0])
	await wait_frames(2)
	assert_eq(col._detail_panel.custom_minimum_size.x, float(Collection.DETAIL_PANEL_W),
		"an item's card keeps the narrow measure")

func test_enemy_boss_and_event_pages_are_as_wide_as_a_games() -> void:
	var col := _new_collection()
	col._show_enemy_detail(Data.all_goal_enemies()[0])
	await wait_frames(2)
	assert_eq(col._detail_panel.custom_minimum_size.x, float(Collection.GAME_DETAIL_PANEL_W), "an enemy")
	col._show_enemy_detail(Data.all_bosses()[0])
	await wait_frames(2)
	assert_eq(col._detail_panel.custom_minimum_size.x, float(Collection.GAME_DETAIL_PANEL_W), "a boss")
	var events: Array = Data.all_events2()
	if events.is_empty():
		pending("no events in this catalog")
		return
	col._show_event_detail(events[0])
	await wait_frames(2)
	assert_eq(col._detail_panel.custom_minimum_size.x, float(Collection.GAME_DETAIL_PANEL_W), "an event")

func test_the_influence_chart_is_covers_that_open_their_game() -> void:
	var g: GameData = Data.get_game(&"hades")
	if g == null or g.games_influenced.is_empty():
		pending("hades influences nothing in this catalog")
		return
	var col := _new_collection()
	col._show_game_detail(g)
	await wait_frames(2)
	var tiles: Array = col._detail_box.find_children("*", "PanelContainer", true, false) \
		.filter(func(n): return n.has_meta(&"game_id"))
	assert_gte(tiles.size(), g.games_influenced.size(), "one cover per influenced game")
	var first: Control = tiles[0]
	var other: GameData = Data.get_game(first.get_meta(&"game_id"))
	assert_string_contains(first.tooltip_text, other.display_name, "the name is on the hover")
	# The covers fill in a few a frame; give them the frames and they are all up.
	await wait_process_frames(ceili(tiles.size() / float(Collection.COVERS_PER_FRAME)) + 2)
	var bare: Array = tiles.filter(func(t): return is_instance_valid(t) \
		and (t.get_meta(&"art") as TextureRect).texture \
			!= Data.get_game(t.get_meta(&"game_id")).cover_image)
	assert_eq(bare.size(), 0, "every cover has arrived")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	first.gui_input.emit(click)
	await wait_frames(1)
	assert_eq(col._detail_game, other, "a click opens that game's page")

func test_a_goal_is_a_picture_with_its_count_and_its_story_on_the_hover() -> void:
	var saved: Array = [GameStats.enemy_log.duplicate(true),
		GameStats.levelup_log.duplicate(true), GameStats.goal_log.duplicate(true)]
	GameStats.enemy_log["hades"] = {"monkey": {"beaten": 3, "note": "round the pillar"}}
	GameStats.levelup_log.erase("hades")
	GameStats.goal_log.erase("hades")
	var col := _new_collection()
	col._show_game_detail(Data.get_game(&"hades"))
	await wait_frames(2)
	var tiles: Array = col._detail_box.find_children("*", "PanelContainer", true, false) \
		.filter(func(n): return n.has_meta(&"goal_key"))
	GameStats.enemy_log = saved[0]
	GameStats.levelup_log = saved[1]
	GameStats.goal_log = saved[2]
	assert_eq(tiles.size(), 1)
	var tile: Control = tiles[0]
	var monkey: GoalEnemyData = Data.get_goal_enemy_any(&"monkey")
	# The hover is a HoverCard now: name, "beaten ×3", the goal and the note.
	var card: Control = HoverCard.of(tile)
	assert_not_null(card, "the hover is a card")
	var said: String = ""
	if card != null:
		for l in card.find_children("*", "Label", true, false):
			said += (l as Label).text + "\n"
		card.free()
	assert_string_contains(said, monkey.display_name)
	assert_string_contains(said, "beaten ×3")
	assert_string_contains(said, monkey.goal, "the goal itself")
	assert_string_contains(said, "Note: round the pillar")
	var badges: Array = tile.find_children("*", "PanelContainer", true, false) \
		.filter(func(n): return n.has_meta(&"count_badge"))
	assert_eq(badges.size(), 1, "a number in the corner")
	assert_eq((badges[0].get_child(0) as Label).text, "3")
	assert_eq(tile.find_children("*", "TextureRect", true, false).size(), 1,
		"a picture, not a name")

# ◀ ▶ through game pages tears a page down while its covers are still loading a
# few a frame. The loader woke up holding freed tiles and put one in a typed
# `Control` variable before checking it — a script error per stale tile.
func test_the_cover_loader_stops_quietly_on_a_torn_down_page() -> void:
	var col := _new_collection()
	var g: GameData = null
	for one in Data.all_games():
		if one is GameData:
			g = one
			break
	assert_not_null(g, "some game to draw")
	if g == null:
		return
	var tile := Control.new()
	tile.free()
	await col._fill_covers([[tile, g]])
	assert_true(true, "no error raised over a freed tile")

func _descendants(node: Node) -> int:
	var n: int = 0
	for c in node.get_children():
		n += 1 + _descendants(c)
	return n

# --- character sub-pages -----------------------------------------------------

func _char_pages(col: Collection) -> Dictionary:
	var out: Dictionary = {}
	for c in col._detail_box.get_children():
		if c.has_meta(&"char_page"):
			out[String(c.get_meta(&"char_page"))] = c
	return out

# THE CHARACTER PAGE IS A HEADER AND THREE PAGES, one shown at a time, and the
# page picked stays picked while you step to the next character.
func test_character_detail_is_split_into_three_pages_one_shown() -> void:
	if Data.all_characters2().size() < 2:
		pending("needs two characters")
		return
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._char_page = "overview"
	col._show_character_detail(Data.all_characters2()[0])
	var pages: Dictionary = _char_pages(col)
	assert_eq(pages.keys().size(), 3, "overview, progress and games are all built")
	assert_true((pages["overview"] as Control).visible, "overview opens first")
	assert_false((pages["progress"] as Control).visible, "the others wait")
	assert_false((pages["games"] as Control).visible)
	var games_btn: Button = null
	for b in col._detail_box.find_children("*", "Button", true, false):
		if (b as Button).text == "Games":
			games_btn = b
	assert_not_null(games_btn, "a Games sub-tab button")
	games_btn.pressed.emit()
	assert_true((pages["games"] as Control).visible, "pressing it shows the games")
	assert_false((pages["overview"] as Control).visible)
	col._show_character_detail(Data.all_characters2()[1])
	assert_true((_char_pages(col)["games"] as Control).visible,
		"the next character opens on the same page")
	col._char_page = "overview"

# The stats are tiles: Health and Gold. A character gives no verbs.
func test_character_overview_draws_health_and_gold_tiles() -> void:
	var ch: CharacterData = Data.all_characters2()[0]
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._show_character_detail(ch)
	var grids: Array = (_char_pages(col)["overview"] as Node).find_children("*", "GridContainer", true, false)
	assert_eq(grids.size(), 1, "one stat grid")
	assert_eq((grids[0] as Node).get_child_count(), 2, "Health and Gold")

# --- Locations tab -----------------------------------------------------------
#
# The suite runs with the roster EMPTY (test/pre_run_hook.gd); the real one is on
# Data's meta, and these put it back for the test and take it away after.

func _with_locations() -> void:
	var all: Dictionary = Data.get_meta("all_locations", {})
	for id in all:
		Data._locations[id] = all[id]

func _without_locations() -> void:
	Data._locations.clear()

func test_locations_tab_shows_every_location() -> void:
	_with_locations()
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOCATIONS)
	var cells: Array = col._grid.get_children().filter(func(c): return c.has_meta(&"location_id"))
	assert_eq(cells.size(), Data.all_locations().size(), "a tile per location, none hidden")
	assert_gt(cells.size(), 0, "the real roster has some")
	_without_locations()

func test_locations_tab_sorts_by_tier_first() -> void:
	_with_locations()
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOCATIONS)
	var tiers: Array = []
	for c in col._grid.get_children():
		if c.has_meta(&"location_id"):
			tiers.append(Data.get_location(c.get_meta(&"location_id")).tier)
	var sorted: Array = tiers.duplicate()
	sorted.sort()
	assert_eq(tiers, sorted, "Low first, Insane last")
	_without_locations()

func test_locations_search_finds_a_lean_tag() -> void:
	_with_locations()
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOCATIONS)
	col._search["locations"] = "fire"
	col._populate()
	var ids: Array = col._grid.get_children().filter(func(c): return c.has_meta(&"location_id")) \
		.map(func(c): return c.get_meta(&"location_id"))
	assert_has(ids, &"burning_basement", "the floor that leans fire")
	assert_does_not_have(ids, &"the_chest")
	col._search["locations"] = ""
	_without_locations()

func test_location_detail_says_what_it_does_and_what_it_favours() -> void:
	_with_locations()
	var loc: LocationData = Data.get_location(&"burning_basement")
	if loc == null:
		_without_locations()
		pending("no Burning Basement in the roster")
		return
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOCATIONS)
	col._show_location_detail(loc)
	var text: String = Page.text_of(col._detail_box)
	assert_string_contains(text, "Burning Basement")
	assert_string_contains(text, "When you arrive")
	assert_string_contains(text, "fire-tagged enemy walks on")
	assert_string_contains(text, "Fire Tags up 20%")
	var fav: Array = Collection.location_favours(loc)
	if not fav.is_empty():
		assert_string_contains(text, "Favoured here")
		assert_string_contains(text, String(fav[0]["names"][0]))
	_without_locations()

func test_location_detail_words_standing_rules_and_actions() -> void:
	_with_locations()
	var loc: LocationData = Data.get_location(&"the_chest")
	if loc == null:
		_without_locations()
		pending("no The Chest in the roster")
		return
	var col := _new_collection()
	col._set_tab(Collection.Tab.LOCATIONS)
	col._show_location_detail(loc)
	var text: String = Page.text_of(col._detail_box)
	assert_string_contains(text, "While you are here")
	assert_string_contains(text, "Damage you take is ×2")
	assert_string_contains(text, "up to 4 times")
	_without_locations()

func test_location_favours_only_lists_things_with_its_tags() -> void:
	_with_locations()
	var loc: LocationData = Data.get_location(&"burning_basement")
	if loc == null:
		_without_locations()
		pending("no Burning Basement in the roster")
		return
	for e in Data.all_goal_enemies():
		var named: bool = false
		for g in Collection.location_favours(loc):
			if g["kind"] == "Enemies" and (g["names"] as Array).has(e.display_name):
				named = true
		if named:
			assert_true(Locations.tags_of(e).has("fire"), "%s carries fire" % e.display_name)
	_without_locations()

# --- the character header (the owner, 8 Nov 2026) ----------------------------

func _all_text(node: Node) -> String:
	var out: String = ""
	for l in node.find_children("*", "Label", true, false):
		out += (l as Label).text + "\n"
	return out

func test_character_header_quotes_the_description_and_has_no_about_card() -> void:
	var ch: CharacterData = null
	for c in Data.all_characters2():
		if c.description != "":
			ch = c
			break
	if ch == null:
		pending("no character has a description")
		return
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._show_character_detail(ch)
	var quote: Label = col._detail_box.find_child("Quote", true, false)
	assert_not_null(quote)
	assert_eq(quote.text, "“%s”" % ch.description.strip_edges(), "in quotation marks")
	var text: String = _all_text(col._detail_box)
	assert_false(text.contains("About\n"), "no About heading")
	assert_false(text.contains("Fractures"), "no Fractures card: the trophy carries it")

func test_character_header_has_a_rank_bar_with_xp_under_it() -> void:
	var ch: CharacterData = Data.all_characters2()[0]
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._show_character_detail(ch)
	var p: Dictionary = GameRanks.character_progress(ch.id)
	var box: Node = col._detail_box.find_child("RankBar", true, false)
	assert_not_null(box)
	var bars: Array = box.find_children("*", "ProgressBar", true, false)
	assert_eq(bars.size(), 1)
	assert_eq(int((bars[0] as ProgressBar).value), int(p["into"]))
	var text: String = _all_text(box)
	assert_string_contains(text, "Rank %d" % int(p["rank"]))
	assert_string_contains(text, "%d/%d xp" % [int(p["into"]), GameRanks.XP_PER_RANK])
	assert_false(text.contains("song"), "the reward is the hover, not the panel")
	assert_ne((bars[0] as ProgressBar).tooltip_text, "")

func test_beaten_goals_say_the_xp_they_gave() -> void:
	var trophies: Dictionary = GameStats.character_goal_log.duplicate(true)
	var ch: CharacterData = Data.all_characters2()[0]
	var enemy: GoalEnemyData = Data.all_goal_enemies()[0]
	GameStats.record_character_enemy(ch.id, enemy.id)
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._show_character_detail(ch)
	var lines: Array = col._detail_box.find_children("GoalXp", "Label", true, false)
	var said: Array = lines.map(func(l): return (l as Label).text)
	assert_has(said, "+%d xp" % GameRanks.goal_xp("enemy", String(enemy.id)))
	assert_has(said, " ", "an unbeaten goal keeps a blank line, not an xp figure")
	GameStats.character_goal_log = trophies

# --- the overview's order and its loadout (the owner, 8 Nov 2026) -------------

func _char_with_loadout() -> CharacterData:
	for c in Data.all_characters2():
		if not c.starting_items.is_empty() or c.starting_loot.any(func(s): return s is Dictionary and s.has("id")):
			return c
	return null

func test_overview_puts_level_up_first_and_loadout_beside_stats() -> void:
	var ch: CharacterData = _char_with_loadout()
	if ch == null or ch.level_up_condition == "":
		pending("no character with both a loadout and a level-up")
		return
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._char_page = "overview"
	col._show_character_detail(ch)
	var page: Node = null
	for c in col._detail_box.get_children():
		if String(c.get_meta(&"char_page", "")) == "overview":
			page = c
	var first: String = _all_text(page.get_child(0))
	assert_string_contains(first, "Level Up", "the level-up goal is the first card")
	var row: Node = page.find_child("StatsAndLoadout", true, false)
	assert_not_null(row, "stats and loadout share a row")
	var row_text: String = _all_text(row)
	assert_string_contains(row_text, "Base Stats")
	assert_string_contains(row_text, "Starting Loadout")

func test_loadout_tiles_have_a_card_and_open_their_page() -> void:
	var ch: CharacterData = _char_with_loadout()
	if ch == null:
		pending("no character starts with a named piece")
		return
	var col := _new_collection()
	col._set_tab(Collection.Tab.CHARACTERS)
	col._char_page = "overview"
	col._show_character_detail(ch)
	var tiles: Array = col._detail_box.find_children("Loadout_*", "", true, false) \
		.filter(func(t): return not String(t.get_meta(&"loadout", "")).ends_with(":"))
	assert_gt(tiles.size(), 0, "a picture per named piece")
	var tile: Control = tiles[0]
	var card: Control = HoverCard.of(tile)
	assert_not_null(card, "its hover is a card")
	if card != null:
		card.free()
	var key: String = String(tile.get_meta(&"loadout"))
	var kind: String = key.get_slice(":", 0)
	var id: String = key.get_slice(":", 1)
	col._open_entry(kind, StringName(id))
	assert_ne(col._nav_index, -1, "a cell was selected")
	var panel: Control = col._nav[col._nav_index]["panel"]
	assert_eq(String(panel.get_meta(&"entry")), key, "and it is that piece's own cell")
	if kind == "item":
		assert_eq(col._tab, Collection.Tab.ITEMS)
	else:
		assert_eq(col._tab, Collection.Tab.LOOT)
		assert_eq(col._loot_sub, Collection.LOOT_SUB_OF[kind])
	col._loot_sub = Collection.LOOT_SCROLLS

# PLAYERS, right before Characters in the bar (the owner, 15 Nov 2026), a cell for
# each, and a page that names its mechanics.
func test_players_have_a_tab_before_characters() -> void:
	var col := _new_collection()
	var bar: Node = col._tab_buttons[Collection.Tab.PLAYERS].get_parent()
	var players: int = col._tab_buttons[Collection.Tab.PLAYERS].get_index()
	assert_eq(players + 1, col._tab_buttons[Collection.Tab.CHARACTERS].get_index(),
		"Players sits right before Characters")
	assert_eq(bar, col._tab_buttons[Collection.Tab.CHARACTERS].get_parent())
	col._set_tab(Collection.Tab.PLAYERS)
	assert_gt(Data.all_players().size(), 0, "there are players")
	assert_eq(col._grid.get_child_count(), Data.all_players().size(), "a cell for every player")
	for pl in Data.all_players():
		if not (pl as PlayerData).mechanics.is_empty():
			col._show_player_detail(pl)
			var said := ""
			for l in col._detail_box.find_children("*", "Label", true, false):
				said += (l as Label).text + "\n"
			assert_string_contains(said, PlayerData.mechanic_name(pl.mechanics[0]))

# CURSES ARE A TAB OF THEIR OWN (the owner, 15 Nov 2026: "some curses in the
# future won't be loot"), not a Loot sub-tab.
func test_curses_are_their_own_tab() -> void:
	var col := _new_collection()
	assert_true(col._tab_buttons.has(Collection.Tab.CURSES), "a Curses tab in the bar")
	col._set_tab(Collection.Tab.CURSES)
	assert_gt(Data.all_curse_cards().size(), 0, "there are curses to list")
	assert_eq(col._grid.get_child_count(), Data.all_curse_cards().size(), "a cell for every curse")
	col._set_tab(Collection.Tab.LOOT)
	assert_false(Page.text_of(col._content).contains("Curses ("), "and no Curses sub-tab under Loot")


# SHOW ON MAP (the owner, 28 Nov 2026): a game the drawn map has gets a button on
# its page that opens the map on it — zoomed to its box, its card up — and a game
# the drawing lacks gets none.
func test_a_game_page_shows_its_game_on_the_map() -> void:
	var lay: MapLayout = MapView.load_drawn_map()
	if lay == null:
		pending("the drawn map is not baked — run tools/bake_drawio_map.py")
		return
	var on_map: GameData = null
	var off_map: GameData = null
	for g in Data.all_games():
		if lay.index_of(g.id) >= 0:
			if on_map == null:
				on_map = g
		elif off_map == null:
			off_map = g
	var col := _new_collection()
	col._show_game_detail(on_map)
	await wait_frames(1)
	var btn: Button = col._detail_box.find_child("ShowOnMap", true, false)
	assert_not_null(btn, "a game on the map has the button")
	var was: bool = MapView.owned_only_menu
	MapView.owned_only_menu = true
	var view: MapView = col.show_on_map(on_map)
	await wait_frames(2)
	assert_not_null(view, "it opens the map")
	if view != null:
		var i: int = view.layout.index_of(on_map.id)
		assert_eq(view.selected_index(), i, "on that game, selected")
		assert_false(view.hidden(i), "and drawn, even with Owned on")
		assert_true(Rect2(Vector2.ZERO, view._canvas_size()).has_point(
			view.to_screen(view.layout.position_of(i))), "and framed in view")
		view.queue_free()
	MapView.owned_only_menu = was
	if off_map != null:
		col._show_game_detail(off_map)
		await wait_frames(1)
		assert_null(col._detail_box.find_child("ShowOnMap", true, false),
			"a game the drawing lacks has no button")

# RARE IS PURPLE (the owner, 4 Dec 2026). The page coloured events, objects and
# shopkeepers off a palette of its own whose Rare was blue, while the items,
# trinkets, bags and weapons on the next tab were purple. One palette now.
func test_a_rarity_word_is_the_same_colour_as_an_item_of_that_rarity() -> void:
	var col := _new_collection()
	for i in range(UITheme.RARITY_NAMES.size()):
		var word: String = UITheme.RARITY_NAMES[i]
		assert_eq(col._rarity_color_by_name(word), UITheme.rarity_color(i),
			"%s matches the shared palette" % word)
		assert_eq(col._rarity_color_by_name(word), UITheme.ITEM_CLASS_COLORS[i],
			"and an item of that rarity")
	var rare: Color = col._rarity_color_by_name("Rare")
	assert_gt(rare.r, rare.g, "Rare is purple: more red than green")
	assert_gt(rare.b, rare.g, "and more blue than green")
	assert_eq(col._rarity_color_by_name("Rare"), RarityStyle.color(2),
		"the same purple the trinket, bag and weapon cards use")
