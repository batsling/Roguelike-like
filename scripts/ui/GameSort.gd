extends RefCounted

# GameSort — how a list of games is sorted and narrowed, wherever a player is
# handed one: the Collection's Games tab and a Dash (DashFilterBar). One list of
# orders and one of statuses, so the two screens cannot come to offer different
# ones (the owner, 30 Dec 2026: a Dash gets "the same sorting options as the
# collection screen").
#
# Reached by path, not a class name: the run page must not pull the Collection in
# to sort a list (test_page_load.gd).

const SORTS := [[&"name", "A-Z"], [&"year", "Year"], [&"beaten", "Beaten"], [&"rank", "Rank"]]

const TYPES := ["Action", "Strategy", "Deckbuilder", "Traditional"]

const STATUSES := [
	["All", "all"], ["Completed", "completed"],
	["Not Completed", "uncompleted"], ["Amulet Won", "amulet"],
]

# Whether `game` is one the three filters leave in. `term` is matched against the
# name, whatever its case; `type` is a GameData.GameType or -1 for every one.
static func matches(game: GameData, term: String, type: int, status: String) -> bool:
	if game == null or (type >= 0 and int(game.type) != type):
		return false
	match status:
		"completed":
			if GameStats.beaten_count(game.id) <= 0:
				return false
		"uncompleted":
			if GameStats.beaten_count(game.id) > 0:
				return false
		"amulet":
			if GameStats.amulet_wins(game.id) <= 0:
				return false
	return term == "" or term.to_lower() in game.display_name.to_lower()

# `list` put in order, in place: A-Z, or newest, most beaten or highest rank first
# with A-Z between equals. `game_of` hands back an entry's GameData.
static func sort(list: Array, key: StringName, game_of: Callable) -> void:
	# What an entry is sorted on is read once each, not once a comparison: a rank's
	# XP over a thousand games is not a lookup to repeat ten thousand times.
	var keyed: Array = []
	for entry in list:
		var g: GameData = game_of.call(entry)
		var n: int = 0
		if g != null:
			match key:
				&"year":
					n = g.year
				&"beaten":
					n = GameStats.beaten_count(g.id)
				&"rank":
					n = GameRanks.xp(g.id)
		keyed.append([n, g.display_name if g != null else "", entry])
	keyed.sort_custom(func(a, b):
		return a[0] > b[0] if a[0] != b[0] else String(a[1]).naturalnocasecmp_to(b[1]) < 0)
	for i in keyed.size():
		list[i] = keyed[i][2]
