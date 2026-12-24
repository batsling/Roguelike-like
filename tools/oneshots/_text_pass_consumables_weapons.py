#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 4's last batch: potions,
wands, scrolls, pills and weapon passives (docs/text-pass.md). Approved by the
owner 21 Dec 2026, with a new keyword:

  Temporary  "until the next game ends" said once: "Gain +5 Temporary
             Dexterity". Temporary Shield keeps its own card (the longer name
             wins). Reptile Trinket used the same phrase and reads the same way.

Typos fixed with it: "Sheilds", "all everything", "Lose -2 Health".

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py. One replace_cells
per sheet: a second on the same sheet would drop the first one's cells.

Run once: python3 tools/oneshots/_text_pass_consumables_weapons.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

# sheet -> (key column, {column: {row name: text}})
EDITS = {
    "potions": ("Name", {
        "On Player": {
            "Speed Potion": "Gain +5 Temporary Dexterity",
            "Flex Potion": "Gain +5 Temporary Strength",
            "Dexterity Potion": "Gain +2 Temporary Dexterity",
            "Strength Potion": "Gain +2 Temporary Strength",
            "Fysh Oil": "Gain +1 Temporary Strength and +1 Temporary Dexterity",
            "Potion of Haste Self": "Gain +2 Temporary Speed",
            "Potion of Uselessness": "Does nothing",
        },
        "On Tile": {
            "Block Potion": "Apply +2 Shields",
            "Fire Potion": "Apply the Fire tile and +3 Burn to everything in the 3x3 around this tile",
            "Speed Potion": "Apply +5 Temporary Dexterity",
            "Flex Potion": "Apply +5 Temporary Strength",
            "Dexterity Potion": "Apply +1 Temporary Dexterity",
            "Strength Potion": "Apply +1 Temporary Strength",
            "Explosive Ampoule": "Deal 1 Damage to everything on this tile and its row",
            "Fysh Oil": "Apply +1 Temporary Strength and +1 Temporary Dexterity",
            "Potion of Haste Self": "Apply +2 Temporary Speed",
            "Potion of Uselessness": "Does nothing",
            "Potion of Frost": "Apply +5 Freeze to the enemy on this tile, then the Ice tile",
        },
    }),
    "wands": ("Name", {"Description": {
        "Wand of Cancellation": "Target Unit loses its abilities",
        "Wand of Create Monster": "Spawn 1 random enemy on the board",
        "Wand of Fire": "Apply +3 Burn to the Unit on target Tile, and make it a Fire Tile",
        "Wand of Nothing": "Does nothing",
        "Wand of Plenty": "Target Unit splits in two, each with half its Max Health, if it can",
        "Wand of Teleportation": "Target Unit moves to a random Tile",
        "Wand of Death": "Target Unit dies",
    }}),
    "scrolls": ("Scrolls", {"Description": {
        "Scroll of Create Monster": "Spawn a random enemy of the current Difficulty",
        "Scroll of Teleportation": "Teleport to a random game about as far from the Amulet Game (2 more or less)",
        "Scroll of Fire": "Gain +3 Burn. Apply the Fire Tile and +3 Burn to everything in the first column",
        "Scroll of Remove Curse": "Remove 1 Curse you pick",
        "Scroll of Identify": "Choose 1 Loot to identify",
    }}),
    "pills": ("Name", {
        "Description": {
            "48 Hour Energy": "Give 3 Charges to random Chargeable Items or Loot",
            "Amnesia": "Gain a random Curse and forget 1 random identified Loot",
            "Bad Trip": "Lose 2 Health",
            "Health Down": "Lose 2 Max Health",
            "Luck Down": "Lose 1 Luck",
            "Full Health": "Heal to full Health",
            "Telepills": "Teleport to a random game about as far from the Amulet Game (2 more or less)",
        },
        "Horse Description": {
            "48 Hour Energy": "Fully Charge 3 random Chargeable Items or Loot",
            "Amnesia": "Gain a random Curse and forget all identified Loot",
            "Bad Trip": "Lose 4 Health",
            "Health Down": "Lose 4 Max Health",
            "Luck Down": "Lose 2 Luck",
            "Full Health": "Heal to full Health and Gain +3 Shields",
            "Telepills": "Teleport to a random game 1 to 3 away from the Amulet Game",
        },
    }),
    "weapons": ("Name", {"Passive": {
        "Hero Sword": "Weapons touching this Gain +1 Stun",
        "Hero Longsword": "Weapons touching this Gain +2 Stun",
        "King Bomber": "Gain +1 Gold for each enemy it Stuns",
        "Lightning Ring": "After each use: +1 Replay, up to 4",
        "Thunder Loop": "After each use: +1 Replay, up to 4",
        "Stankus' Toothpick": "+1 Stun for every 2 Food touching it",
    }}),
    "items": ("Name", {"Description": {
        "Reptile Trinket": "When you drink or throw a potion: Gain +3 Temporary Strength",
    }}),
}

TEMPORARY = ["Temporary", "",
             "Lasts until the game ends, or the next one if you're between games.", ""]


def main():
    with Workbook(XLSX) as wb:
        for sheet, (key, columns) in EDITS.items():
            grid = wb.read_grid(sheet)
            k = grid[0].index(key)
            edits = {}
            for column, rows in columns.items():
                c = grid[0].index(column)
                for name, text in rows.items():
                    r = next(i for i, row in enumerate(grid) if row and row[k] == name)
                    edits["%s%d" % (col_name(c), r + 1)] = text
            print("%s: %d" % (sheet, wb.replace_cells(sheet, edits)))
        kw = wb.read_grid("keywords")
        if not any(row and row[0] == "Temporary" for row in kw):
            wb.write_grid("keywords", kw + [TEMPORARY])
            print("keywords: Temporary added")


if __name__ == "__main__":
    main()
