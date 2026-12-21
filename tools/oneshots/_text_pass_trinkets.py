#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 4 batch 1, trinkets
(docs/text-pass.md).

The `trinkets` sheet's Description column, shortened and approved by the owner
21 Dec 2026. Each line opens with WHEN it fires, in the "On hit:" style of the
abilities ("Start of game:", "When you gain Gold:", "When you lose Health:"),
and the five charged foods read "Food: every N Charges, ...".

Two rows join the `keywords` sheet with them:

  Food       the charge rule every food shares, said once. A piece tagged
             `food` names the keyword on its card whether or not its sentence
             says "Food" (Bag Lunch, the owner: "make sure bag lunch has food tag")
  Structure  {structures} is filled in from the trinkets tagged `structure`, so
             the list never goes stale (like {buffs})

"Gain +N Temporary Shield" is kept word for word: LiveNumbers colours that
number when Dexterity or an upgrade moves it, and it looks for that phrase.
Duplicator, Goat Hoof, Lucky Toe and Whetstone are unchanged.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_trinkets.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

NEW = {
    "Bag Lunch": "When you lose Health: 5% chance this turns into a Lunch",
    "Bloody Penny": "When you gain Gold: 25% chance to Gain +1 Health",
    "Brick": "Start of game: Gain +1 Temporary Shield per adjacent Structure",
    "Brick Wall": "Start of game: Gain +1 Temporary Shield per adjacent or diagonal Structure",
    "Broccoli": "Food: every 6 Charges, Gain +2 Luck",
    "Burnt Penny": "When you gain Gold: 25% chance to Gain +1 Bomb",
    "Carrot": "Food: every 3 Charges, lose 1 random Debuff",
    "Charged Penny": "When you gain Gold: 16% chance to give +1 Charge to a random Chargeable Item or Loot",
    "Cheese": "Food: every 4 Charges, Gain +5 Empty Max Health and +1 random Buff",
    "Counterfeit Penny": "When you gain Gold: 50% chance to Gain +1 more Gold",
    "Cupcake": "Food: every 6 Charges, Gain +5 Health and +1 of the Buff you have most of",
    "Endless Nameless": "When you use loot: 25% chance a copy of it appears on the board",
    "Flat Penny": "When you gain Gold: 25% chance to Gain +1 Key",
    "Garlic (Backpack Battles)": "Food: every 4 Charges, Gain +3 Temporary Shield",
    "Gecko Gi": "Burn doesn't damage you",
    "Hairpin": "When a Boss spawns: fully Charge a random Chargeable Item or Loot",
    "Isaac's Fork": "When you beat a game: 25% chance to Gain +1 Health",
    "Masonry Tools": "When you beat a game: add a Brick to a random empty space in this row",
    "Roof": "Start of game: Gain +1 Temporary Shield per Structure below this",
    "Swallowed Penny": "When you lose Health: Gain +1 Gold",
    "Wish Bone": "When you lose Health: 5% chance this turns into a random Item",
    "Wooden Cross": "Start of game: Gain +1 Temporary Shield",
    "Ice Cube": "Start of game: 20% chance a random enemy gains +1 Freeze",
    "Ring of Frost": "When an enemy hits you: 25% chance it gains +1 Freeze",
    "Snowball (Backpack Battles)": "Start of game: a random enemy gains +2 Freeze",
    "Leather Armor": "Start of game: Gain +3 Temporary Shield",
    "Ice Armor": "Start of game: Gain +4 Temporary Shield, and a random enemy gains +3 Freeze",
}

KEYWORDS = [
    ["Food", "",
     "Gains +1 Charge for every enemy you defeat, and pays each time its "
     "Charges fill. Each different Food touching it pays 1 Charge sooner.", ""],
    ["Structure", "Structures",
     "{structures} are Structures. Some pieces count the Structures beside them.", ""],
]


def main():
    with Workbook(XLSX) as wb:
        grid = wb.read_grid("trinkets")
        c = grid[0].index("Description")
        edits = {}
        for name, text in NEW.items():
            r = next(i for i, row in enumerate(grid) if row and row[0] == name)
            edits["%s%d" % (col_name(c), r + 1)] = text
        print("trinkets: %d cells changed" % wb.replace_cells("trinkets", edits))

        kw = wb.read_grid("keywords")
        have = {row[0] for row in kw if row}
        added = [row for row in KEYWORDS if row[0] not in have]
        if added:
            wb.write_grid("keywords", kw + added)
        print("keywords: %d rows added" % len(added))


if __name__ == "__main__":
    main()
