extends GutTest

# RULE KEYWORDS (docs/text-pass.md §0): the `keywords` sheet's plain rules —
# Shield, Charge, Unmovable... — matched in a description and explained on hover
# by the same strip that explains statuses, tiles and units (scripts/ui/Keywords.gd).

func _names(text: String) -> Array:
	return Keywords.found_in(text).map(func(k): return String(k["name"]))

# --- the data ---------------------------------------------------------------

func test_the_sheets_keywords_are_loaded() -> void:
	var names: Array = Data.all_keywords().map(func(k): return k.display_name)
	for want in ["Shield", "Temporary Shield", "Charge", "Upgrade", "Buff",
			"Debuff", "Unmovable", "Eternal", "Ethereal"]:
		assert_has(names, want, "%s is a keyword" % want)

func test_every_keyword_says_something() -> void:
	for keyword in Data.all_keywords():
		assert_ne(keyword.text().strip_edges(), "", "%s has hover text" % keyword.display_name)

func test_buff_and_debuff_list_the_statuses_from_the_data() -> void:
	# {buffs} / {debuffs} are filled in from the statuses, so a new status joins
	# the list without the sheet being touched.
	var buff: String = Data.get_keyword(&"buff").text()
	var debuff: String = Data.get_keyword(&"debuff").text()
	assert_false(buff.contains("{"), "the placeholder is filled in")
	for status in Data.all_statuses():
		if status.is_buff():
			assert_string_contains(buff, status.display_name)
		elif status.is_debuff():
			assert_string_contains(debuff, status.display_name)

func test_no_keyword_shares_a_word_with_a_status_tile_or_unit() -> void:
	# Two chips answering one word would be two answers to one question. The
	# generator refuses such a row; this holds the data it wrote.
	var taken: Dictionary = {}
	for status in Data.all_statuses():
		taken[status.display_name.to_lower()] = true
	for tile in Data.all_tiles():
		taken[tile.display_name.to_lower()] = true
	for unit in Data.all_units():
		taken[unit.display_name.to_lower()] = true
	for keyword in Data.all_keywords():
		var words: Array = [keyword.display_name]
		words.append_array(Array(keyword.aliases))
		for word in words:
			assert_false(taken.has(String(word).to_lower()),
				"%s is not already a status, tile or unit" % word)

const PAGE_KEYWORDS := ["Pressure"]

func test_every_keyword_is_used_by_some_content() -> void:
	# A keyword nothing names is a chip no player can ever see.
	var texts: Array = []
	for list in [Data.all_items2(), Data.all_trinkets(), Data.all_cards_and_curses(),
			Data.all_bags(), Data.all_potions(), Data.all_wands(), Data.all_weapons(),
			Data.all_evolutions(), Data.all_scrolls(), Data.all_pills(),
			Data.all_characters2(), Data.all_locations(), Data.all_abilities()]:
		for content in list:
			var text = content.get("description")
			if text is String and text != "":
				texts.append(text)
	for keyword in Data.all_keywords():
		# Named by the run page's own lines rather than by content: Pressure is on
		# each game's pace line and the board's difficulty card
		# (test_pressure_and_enemy_turn_are_keywords holds that).
		if keyword.display_name in PAGE_KEYWORDS:
			continue
		var used: bool = texts.any(func(t): return keyword.display_name in _names(t))
		assert_true(used, "some description names %s" % keyword.display_name)

# --- the matching -----------------------------------------------------------

func test_a_rule_keyword_is_found_and_described() -> void:
	var found: Array = Keywords.found_in("Give 2 Charges to selected Chargeable Items")
	assert_eq(found.size(), 1, "Charges and Chargeable are one keyword")
	assert_eq(String(found[0]["kind"]), "rule")
	assert_eq(Keywords.describe(found[0]), Data.get_keyword(&"charge").text())

func test_the_longer_name_wins_over_the_name_inside_it() -> void:
	# "Temporary Shield" contains "Shield"; the strip must not explain both.
	var names: Array = _names("At the start of the game, Gain +1 Temporary Shield")
	assert_has(names, "Temporary Shield")
	assert_does_not_have(names, "Shield", "the Shield inside it is not a second keyword")

func test_both_are_found_when_both_are_named() -> void:
	var names: Array = _names("Unspent Temporary Shields become Shields")
	assert_has(names, "Temporary Shield")
	assert_has(names, "Shield")

func test_rule_keywords_match_whole_words_only() -> void:
	assert_does_not_have(_names("Shieldbearer"), "Shield")
	assert_does_not_have(_names("Recharged"), "Charge")

func test_the_old_kinds_still_match_alongside_the_rules() -> void:
	var names: Array = _names("Apply +3 Burn and the Fire Tile, then Gain +1 Shield")
	assert_has(names, "Burn")
	assert_has(names, "Fire Tile")
	assert_has(names, "Shield")
	assert_does_not_have(names, "Fire", "Fire Tile is one keyword, not two")

# --- inside a hover card: explained after a rest (the owner, 20 Dec 2026) ----

func _hover(lines: Array, keywords: bool = true) -> Control:
	var card: Control = HoverCard.build({"title": "Test", "lines": lines,
		"keywords": keywords})
	add_child_autofree(card)
	return card

func test_a_hover_card_holds_its_keyword_cards_hidden_at_first() -> void:
	var card: Control = _hover(["Gain +1 Temporary Shield"])
	var box: Control = card.get_node_or_null("KeywordCards")
	assert_not_null(box, "the keyword cards are built with the hover")
	if box == null:
		return
	assert_false(box.visible, "but not shown on the way past")
	assert_eq(box.get_child_count(), 1, "one card: Temporary Shield, not also Shield")

func test_the_keyword_cards_appear_after_the_delay() -> void:
	var card: Control = _hover(["Gain +1 Shield"])
	var box: Control = card.get_node_or_null("KeywordCards")
	if box == null:
		pending("no keyword cards were built")
		return
	await wait_seconds(Keywords.REVEAL_DELAY + 0.3)
	assert_true(box.visible, "resting on the card shows them")

func test_a_keyword_card_says_what_the_keyword_means() -> void:
	var card: Control = _hover(["Gain +1 Shield"])
	Keywords.reveal(card)
	var text: String = _all_text(card)
	assert_string_contains(text, Data.get_keyword(&"shield").text())

func test_a_hover_that_does_not_opt_in_is_unchanged() -> void:
	var card: Control = _hover(["Gain +1 Shield"], false)
	assert_true(card is PanelContainer, "the plain card, with nothing wrapped round it")
	assert_null(card.get_node_or_null("KeywordCards"))

func test_a_hover_naming_no_keyword_is_unchanged() -> void:
	var card: Control = _hover(["Nothing to explain here"])
	assert_true(card is PanelContainer)

func test_a_curse_cards_keyword_in_its_subtitle_is_explained() -> void:
	# A curse card names its keywords beside its type ("Curse · Eternal").
	var card: Control = HoverCard.build({"title": "Curse", "subtitle": "Curse Card  ·  Eternal",
		"lines": ["Lose 1 Health"], "keywords": true})
	add_child_autofree(card)
	Keywords.reveal(card)
	assert_string_contains(_all_text(card), Data.get_keyword(&"eternal").text())

func test_loot_hovers_opt_in() -> void:
	var entry: Dictionary = {"type": "trinket", "id": String(Data.all_trinkets()[0].id)}
	assert_true(bool(LootSystem.hover_card(entry).get("keywords", false)))

# --- on a fixed panel: chips --------------------------------------------------

func test_a_chip_lets_a_click_through_to_the_card_under_it() -> void:
	# A smelter or loot-table card is a Button; a chip on it must not eat the click.
	var host := VBoxContainer.new()
	add_child_autofree(host)
	Keywords.attach(host, "Gain +1 Shield")
	var strip: Control = host.get_node_or_null("KeywordStrip")
	assert_not_null(strip)
	if strip == null:
		return
	assert_eq(strip.get_child(0).mouse_filter, Control.MOUSE_FILTER_PASS)

func test_a_curse_cards_keywords_are_scanned_with_its_text() -> void:
	for curse in Data.all_curse_cards():
		if curse.keywords.is_empty():
			continue
		var text: String = Keywords.loot_text({"type": "card", "id": String(curse.id)})
		for k in curse.keywords:
			assert_string_contains(text, k, "%s's keyword %s is scanned" % [curse.display_name, k])

func _all_text(node: Node) -> String:
	var out: String = ""
	if node is Label:
		out += (node as Label).text + "\n"
	elif node is RichTextLabel:
		out += (node as RichTextLabel).get_parsed_text() + "\n"
	for child in node.get_children():
		out += _all_text(child)
	return out


# --- Harvest, and the plain tags it points at (the owner, 21 Dec 2026) ----------

func _trinket_hover(id: StringName) -> Dictionary:
	return LootSystem.hover_card({"type": "trinket", "id": id, "rarity": "Common"})

func test_every_food_that_charges_on_a_kill_says_harvest() -> void:
	for t in Data.all_trinkets():
		var def: TrinketData = t
		var on_kill: bool = def.triggers.any(func(tr): return String(tr.get("on", "")) == "enemy_killed")
		if def.is_food() and on_kill:
			assert_true(def.description.begins_with("Harvest "), "%s says Harvest" % def.display_name)

func test_a_food_and_a_structure_say_what_they_are() -> void:
	assert_string_contains(String(_trinket_hover(&"bag_lunch")["subtitle"]), "Food")
	assert_string_contains(String(_trinket_hover(&"brick")["subtitle"]), "Structure")
	assert_false(String(_trinket_hover(&"wooden_cross")["subtitle"]).contains("Food"))

func test_a_food_that_never_charges_has_no_charge_line() -> void:
	assert_false((_trinket_hover(&"bag_lunch")["lines"] as Array).has(LootSystem.FOOD_RULE))

func test_temporary_shield_is_one_keyword() -> void:
	var names: Array = Keywords.found_in("Gain +1 Temporary Shield").map(
		func(k): return String(k.get("name", "")))
	assert_eq(names, ["Temporary Shield"], "the longer name wins: no Shield beside it")

# --- the run page's two rules (the owner, 24 Dec 2026) ---------------------------

func test_pressure_and_enemy_turn_are_keywords() -> void:
	var names: Array = Keywords.found_in("☠ Pressure rises — 1 enemy per game").map(
		func(e): return String(e.get("name", "")))
	assert_has(names, "Pressure", "the path row's line names Pressure: %s" % [names])
	names = Keywords.found_in("+1 Enemy Turn.").map(func(e): return String(e.get("name", "")))
	assert_has(names, "Enemy Turn", "the Lost a run card names Enemy Turn: %s" % [names])

func test_a_pressure_line_hovers_as_a_card_with_keywords() -> void:
	var l: Control = HoverCard.line("☠ Pressure rises — 1 enemy per game", Color.RED,
		"Pressure", "Closing on the Amulet fills the board faster.")
	add_child_autofree(l)
	var cfg: Dictionary = l.get_meta(HoverCard.META)
	assert_true(bool(cfg.get("keywords", false)), "keywords on")
	assert_eq(cfg.get("lines", [])[0], "Pressure rises — 1 enemy per game",
		"the line itself is the card's first fact, without the ☠")
