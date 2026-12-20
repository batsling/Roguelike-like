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
