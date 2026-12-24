#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 3 (docs/text-pass.md).

The `abilities` sheet's Description column, shortened and approved by the owner
20 Dec 2026. Abilities that ride a hit now open with the trigger tag "On hit:".

Five rows were BROKEN on the card, not only long: Bolster wrote "X amount of X
Status" (the status never showed: "Grants 1 amount of 1 Status"), Transformation
Ritual wrote "Xth" (not a whole-word X, so "its Xth turn" reached the card), Drain
and Theft carried the authoring list "(Max Health, Luck, ...)" onto the card, and
Melee Ally Buff had no verb. The owner: abilities on the card should adapt to the
variables the sheet puts in. So:

  X, Y        filled in by AbilityData.describe, as before
  {one|many}  NEW: picked by X ("up to X {tile|tiles} away" -> "up to 1 tile")
  a tag       the card drops " tag": "summons 1 fly" (the owner), not "1 fly tag"

AbilityData.needs_damage now reads the effect's `hit:` trigger, since the words
"deals damage" it used to look for are gone from the sentences.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_abilities.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

NEW = {
    "Aftermath": "On death, leaves the X Tile where it died",
    "Bolster": "All other enemies have +X Y while it lives",
    "Defensive Stance": "Spends its first turn gaining X Dexterity",
    "Degradation": "On hit: destroys X random Loot of yours",
    "Devour Whole": "On hit: whatever it hits is eaten whole, you included",
    "Drain": "On hit: you lose X Y",
    "Entry Summon": "Spends its first turn summoning X Y beside it",
    "Fading": "Dies at the end of X {game|games}",
    "Fireproof": "Can't be Burned",
    "Hexer": "On hit: gives you X random {curse|curses}",
    "Illusion": "Dies when its Illusionist does",
    "Illusionist": "Spends its first turn summoning X Y, which {has|have} Illusion",
    "Immobile": "Can't move",
    "Infliction": "On hit: applies X Y to you",
    "Invisibility": "Spawns invisible, and shows itself when it attacks",
    "Lacerator": "On hit: gives you the Injury curse",
    "Melee Ally Buff": "Spends its turns moving to the nearest enemy, and gives it X Y on contact",
    "Necromancy": "Doesn't move. Each turn, raises X defeated {enemy|enemies} in the square "
                  "in front of it, if there's room. They become Undead",
    "Nested Spawner": "Doesn't move. Each turn, summons X Y in the square in front of it, "
                      "if there's room",
    "Predatory Scent": "Takes an extra turn whenever you miss a status goal",
    "Ranged": "Can attack from up to X {tile|tiles} away",
    "Ritual": "Spends its first turn idle, then gains +1 Strength every turn",
    "Ruthless": "Attacks enemies in its way to reach you",
    "Split": "On death, splits into X Y, which can't Split",
    "Tanky": "Spawns with +X Max Health",
    "Theft": "On hit: steals X Y, then runs for the back column and escapes there. "
             "Defeat it first and it drops what it stole",
    "Trample": "Pushes other units aside or behind it to move forward",
    "Transformation Ritual": "At the end of turn X, becomes its next phase where it stands",
    "Undying": "On death, comes back in the back column at the start of the next game, "
               "X {time|times}",
    "Restless Remains": "When its Health runs out, it leaves a corpse with 1 Max Health that "
                        "revives where it lies when the game ends, unless the corpse is "
                        "destroyed too",
    "Flying": "Ground tiles and units don't affect it",
}


def main():
    with Workbook(XLSX) as wb:
        grid = wb.read_grid("abilities")
        c = grid[0].index("Description")
        edits = {}
        for name, text in NEW.items():
            r = next(i for i, row in enumerate(grid) if row and row[0] == name)
            edits["%s%d" % (col_name(c), r + 1)] = text
        print("%d cells changed" % wb.replace_cells("abilities", edits))


if __name__ == "__main__":
    main()
