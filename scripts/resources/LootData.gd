class_name LootData
extends ContentData

# A piece of LOOT dropped off the shared rarity ladder: a scroll, potion, card,
# weapon, wand, bag or trinket. Each stored its rarity as the sheet's word and
# answered `rarity_index()` the same way, so the field and the answer live here
# (the owner, 3 Dec 2026). Pills carry no rarity (a pill's look is the run's);
# events, objects and shopkeepers name a rarity but are not loot, and keep
# their own field.

# "Common" | "Uncommon" | "Rare" | "Legendary" — the sheet's string, mapped to
# the shared 0-3 ordering by rarity_index() for every drop roller (75/20/4/1, no
# per-kind weighting). A weapon's can be "N/A": made, never found
# (WeaponData.is_findable).
@export var rarity: String = "Common"


# Shared 0-3 rarity ordering (Common/Uncommon/Rare/Legendary).
func rarity_index() -> int:
	return RarityStyle.index_of(rarity)
