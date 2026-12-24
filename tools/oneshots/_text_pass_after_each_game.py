#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, the pieces on `game_beaten`
(docs/text-pass.md).

`game_beaten` fires after EVERY game seen through, won or lost (only an escape
skips it); `game_won` is the narrower beaten game. Section 1 wrote "When you beat
a game" on both. The owner, 21 Dec 2026: keep the rule, and say "After each
game" on the wider ones.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_after_each_game.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

EDITS = {
    ("items", "Name"): {
        "Burning Blood": "After each game: Gain +2 Health",
        "Pummarola": "After each game: Gain +1 Health",
        "Candy Bag": "After each game: Gain +1 Bash, Dash, Push, Transmute or Scramble, and 10% chance to spawn a Boss",
        "Knight Cap": "After each game with a Shield left: Gain +1 Health",
        "Landmines": "After each game: put a Landmine on a random empty Tile",
        "Meat on the Bone": "After each game at 50% Health or less: Gain +2 Health",
        "Unstable Genome": "After each game: 33% chance this is destroyed and you choose 1 of 3 random items",
        "White Beast Statue": "After each game: Gain +1 Potion",
    },
    ("trinkets", "Name"): {
        "Masonry Tools": "After each game: add a Brick to a random empty space in this row",
    },
    ("curses", "Curse"): {
        "Debt": "After each game: Lose 2 Gold",
    },
}


def main():
    with Workbook(XLSX) as wb:
        for (sheet, key), rows in EDITS.items():
            grid = wb.read_grid(sheet)
            k = grid[0].index(key)
            c = grid[0].index("Description")
            edits = {}
            for name, text in rows.items():
                r = next(i for i, row in enumerate(grid) if row and row[k] == name)
                edits["%s%d" % (col_name(c), r + 1)] = text
            print("%s: %d" % (sheet, wb.replace_cells(sheet, edits)))


if __name__ == "__main__":
    main()
