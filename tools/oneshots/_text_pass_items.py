#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 4 batch 2, items
(docs/text-pass.md).

The `items` sheet's Description column, shortened and approved by the owner
21 Dec 2026, in the trinkets' style: each line opens with WHEN it fires.

The `keywords` sheet with it:

  Fragile    NEW: "Breaks the first time you take damage." for the three items
             that said "but this is destroyed when taking damage"
  Food,      TAKEN OUT again (the owner: "it feels like adding more than is
  Structure  needed"; Bag Lunch is food without charging, so one definition did
             not fit every food). A food says its own charge rule on its card.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_items.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

NEW = {
    "Anchor": "Start of game: Gain +1 Temporary Shield",
    "Royal Poison": "Start of game: Lose 1 Health",
    "Fortune Necklace": "Fragile. Start of game: Gain +1 Gold",
    "Warped Tongs": "Start of game: Upgrade 1 random Loot until the game ends",
    "Bionic Face Plating": "Fragile. Gain +3 Speed",
    "Lucky Hat": "Fragile. Gain +1 Luck",
    "Burning Blood": "When you beat a game: Gain +2 Health",
    "Pummarola": "When you beat a game: Gain +1 Health",
    "Candy Bag": "When you beat a game: Gain +1 Bash, Dash, Push, Transmute or Scramble, and 10% chance to spawn a Boss",
    "Knight Cap": "When you beat a game with a Shield left: Gain +1 Health",
    "Landmines": "When you beat a game: put a Landmine on a random empty Tile",
    "Meat on the Bone": "When you beat a game at 50% Health or less: Gain +2 Health",
    "Unstable Genome": "When you beat a game: 33% chance this is destroyed and you choose 1 of 3 random items",
    "White Beast Statue": "When you beat a game: Gain +1 Potion",
    "Bloody Idol": "When you gain Gold: Gain +1 Health",
    "Dragon Fruit": "When you gain Gold: Gain +1 Max Health",
    "Habit": "When you lose Health: give +1 Charge to a random Chargeable Item or Loot",
    "Piggy Bank": "When you lose Health: Gain +1 Gold",
    "Fanny Pack (The Binding of Isaac: Rebirth)": "When you lose Health: 50% chance to drop 1 random Loot on the board",
    "Ceremonial Dagger": "When an enemy is defeated: Apply 1 Stun to a random enemy",
    "Gasoline": "When an enemy is defeated: the Tile it died on becomes Fire",
    "Infusion": "When you defeat an enemy: Gain +1 Empty Max Health",
    "Charm of the Vampire": "Every 3 enemies you defeat: Gain +1 Health",
    "Courier's Board": "Every 2 games you Perfect: Gain +1 Dash",
    "Performance Based Health Insurance": "When you Perfect a game: Gain +2 Health",
    "Bee Stinger": "When your Weapon or Attack Stuns an enemy: it gains +1 Poison",
    "Blood Bombs": "Gain +1 Bomb. When you use a Bomb: Gain +1 Health",
    "Brimstone Bombs": "Gain +1 Bomb. Bombs also apply 1 Stun in all 4 directions",
    "Hot Bombs": "Gain +1 Bomb. Bombs Apply the Fire Tile",
    "Sticky Bombs": "Gain +1 Bomb. Bombs Apply the Web Tile",
    "Crown": "When you Level Up: 50% chance to Level Up again",
    "Dumb Bell": "When you Charge a Weapon: Gain +1 Temporary Strength",
    "Well-Done Steak": "When you Charge a Weapon: Gain +1 Health",
    "Echo Chamber": "When you use Loot: also use copies of the last 3 Loot you used since you got this",
    "Empty Syringe": "When you apply Bleed or Poison to an enemy: apply +1 more",
    "Lucky Fysh": "When you gain a Card: Gain +1 Gold",
    "Reptile Trinket": "When you drink or throw a potion: Gain +3 Strength until the next game ends",
    "Salt Shaker": "When you gain Max Health: Gain +1 more",
    "Snowball (Brotato)": "When you gain Transmute: Gain +1 more",
    "Sacred Orb": "When a random Item spawns Common: reroll it",
    "Ultra Duplicator": "When you gain an Item: gain an extra copy",
    "Calling Bell": "Gain Curse of the Bell and 3 random items: one Common, one Uncommon, one Rare",
    "Lucky Foot": "Gain +1 Luck and +1 Pill. Negative pills become positive",
    "Mine-r Construction": "The board grows 1 longer and 1 wider",
    "Philosophers Stone": "The board grows 1 longer, but enemies spawn with +1 Strength",
    "Runic Dome": "The board grows 1 longer, but you can't see which enemies will spawn",
    "Mysterious Mask": "Choose 1 of 3 characters and gain their Level Up goal",
    "Padding": "Gain +1 Max Health, and +1 more for every 10 Gold you have",
    "Red Candle": "Put a Fire Tile on any tile in column 2 or 3",
    "Sacred Bark": "Doubles the effect of consumable Loot (Scrolls, Potions, etc.)",
    "The Battery": "Anything that runs on Charge can hold one extra use past full. Each Battery adds one more",
    "Whore of Babylon": "At 2 Health or less: +3 Strength and +1 Speed",
}

DROP_KEYWORDS = {"Food", "Structure"}
ADD_KEYWORDS = [["Fragile", "", "Breaks the first time you take damage.", ""]]


def main():
    with Workbook(XLSX) as wb:
        grid = wb.read_grid("items")
        c = grid[0].index("Description")
        edits = {}
        for name, text in NEW.items():
            r = next(i for i, row in enumerate(grid) if row and row[0] == name)
            edits["%s%d" % (col_name(c), r + 1)] = text
        print("items: %d cells changed" % wb.replace_cells("items", edits))

        kw = [row for row in wb.read_grid("keywords") if not (row and row[0] in DROP_KEYWORDS)]
        have = {row[0] for row in kw if row}
        kw += [row for row in ADD_KEYWORDS if row[0] not in have]
        wb.write_grid("keywords", kw)
        print("keywords: %d rows" % (len(kw) - 1))


if __name__ == "__main__":
    main()
