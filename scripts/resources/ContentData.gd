class_name ContentData
extends Resource

# What every piece of content WITH A PICTURE shares: an id, the name the player
# reads, and the base name its art is filed under. Fourteen resource classes —
# the seven loot kinds (through LootData: scrolls, potions, cards, weapons,
# wands, bags, trinkets), characters, objects, tile effects, events,
# goal-enemies, statuses and units — each declared these three fields and the
# same `art_file()` word for word, so the art-name rule now lives here once
# (the owner, 3 Dec 2026). A subclass's header says which folder its art is in.
#
# The generators write these fields like any other (`id = &"..."`,
# `display_name = "..."`, `file = "..."`); a property inherited from here loads
# from a `.tres` exactly as one declared on the subclass did.

@export var id: StringName
@export var display_name: String
# Art base name, the sheet's File column (Image or Img on a few sheets): the
# picture is <the kind's folder>/<file>.png. Blank on most rows, which then fall
# back to the display name (art_file).
@export var file: String = ""


# The picture's base name: `file`, or the display name with its spaces and
# apostrophes taken out when the sheet left File blank ("Erratic Deck" ->
# ErraticDeck). A name that resolves to no picture is the caller's to handle — a
# potion or a wand keeps its run-dealt look, a card or an enemy shows a hole.
func art_file() -> String:
	return file if file != "" else display_name.replace(" ", "").replace("'", "")
