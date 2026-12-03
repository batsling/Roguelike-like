class_name EvolutionData
extends Resource

# One EVOLUTION (docs/loot-passives.md §13): a weapon that becomes a better one
# when the run is holding what it asks for. Source-of-truth content is the
# `evolutions` sheet of tools/Roguelikes.xlsx, generated into
# data/evolutions2.0/*.tres by tools/generate_evolution_tres.py.
#
#   evolutions: Name | Requirement 1 | Requirement 2 | Outcome
#
# `Requirement 1` is the weapon that evolves — it ALWAYS turns into `result`. Both
# may instead be TRINKETS (`result_type` / `base_type`): Leather Armor + a snowball
# becomes Ice Armor (Backpack Battles' recipe; the owner, 1 Dec 2026).
# `Requirement 2` is "Any [N] Item(s) or Trinket(s) with \"<tag>\"": N things the
# run holds carrying the tag, whether a relic on the shelf (Crown) or a piece in
# the pack (Garlic, Whetstone). Where they are does not matter. It may instead
# NAME one item or trinket (Thunder Loop's `Duplicator`), held in `need_id`.
# `Outcome` says whether those N are used up (`Consume All`) or kept
# (`Consume None`, King Bomber keeps its Crown).

# The weapon it makes — also the row's id.
@export var id: StringName
@export var result: StringName
# What kind of loot `result` is: "weapon" (every evolution until 1 Dec 2026) or
# "trinket" (Ice Armor).
@export var result_type: String = "weapon"
# The weapon that evolves — or the trinket, when `base_type` says so.
@export var base: StringName
@export var base_type: String = "weapon"
# …or, instead of one weapon, ANY piece carrying this tag — a weapon, a trinket,
# any loot (`Any Item or Loot with "garlic"`: either Garlic becomes Soul Eater;
# the owner, 29 Nov 2026). `base` is empty when this is set.
@export var base_tag: String = ""
# How many tagged things it needs, and the tag.
@export var need_count: int = 1
@export var need_tag: String = ""
# One item or trinket by id instead of a tag, or &"" for a tag requirement.
@export var need_id: StringName = &""
# Whether the tagged things are used up.
@export var consumes: bool = true
