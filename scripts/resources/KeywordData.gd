class_name KeywordData
extends Resource

# ONE RULE KEYWORD (docs/text-pass.md §0; the owner, 20 Dec 2026): a rule that
# several cards write out, written once. A description names it ("Gain +1
# Temporary Shield") and the keyword strip under the card explains it on hover
# (scripts/ui/Keywords.gd).
#
# Statuses, tiles and units are keywords too, but each is explained by its own
# sheet. These are the plain RULES that have no content row of their own.
#
# GENERATED from the `keywords` sheet by tools/generate_keyword_tres.py.

@export var id: StringName = &""
# What the chip reads.
@export var display_name: String = ""
# Other spellings a description uses ("Shields", "Chargeable"). The name itself
# always matches and is not repeated here.
@export var aliases: PackedStringArray = PackedStringArray()
# The hover text. {buffs} and {debuffs} are filled in from the status data by
# `text()`, so the list never goes stale.
@export_multiline var description: String = ""
# Art under images2.0/keywords/. LAZY, by path (CLAUDE.md: boot loads every
# content file, so a content file never embeds its picture). "" for none.
@export var icon_path: String = ""
# The sheet's order: the order the strip shows them in.
@export var order: int = 0

var icon: Texture2D:
	get:
		return ArtCache.load_art(icon_path) if icon_path != "" else null

# The hover text with its {buffs} / {debuffs} lists filled in.
func text() -> String:
	var out: String = description
	if out.contains("{buffs}"):
		out = out.replace("{buffs}", _status_names(true))
	if out.contains("{debuffs}"):
		out = out.replace("{debuffs}", _status_names(false))
	if out.contains("{structures}"):
		out = out.replace("{structures}", _structure_names())
	return out

# Every trinket tagged `structure` (docs/loot-passives.md §21), "A, B and C".
static func _structure_names() -> String:
	var names: Array = []
	for t in Data.all_trinkets():
		if (t as TrinketData).tags.has("structure"):
			names.append(t.display_name)
	names.sort()
	if names.size() <= 1:
		return "".join(names)
	return "%s and %s" % [", ".join(names.slice(0, -1)), names[-1]]

static func _status_names(buffs: bool) -> String:
	var names: PackedStringArray = PackedStringArray()
	for status in Data.all_statuses():
		if (status.is_buff() if buffs else status.is_debuff()):
			names.append(status.display_name)
	names.sort()
	return ", ".join(names)
