#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 1 (docs/text-pass.md).

The combat era's wording, left in 32 cells of the live sheets, said in the
games-first build's terms. Approved row by row by the owner, 20 Dec 2026:

  "At the start of combat"            -> "At the start of a game"
  "After Combat ends" / "At the end
   of combat" (all `game_beaten`)     -> "When you beat a game"   (the owner: "it
                                         makes it easier to keep track of if the
                                         mechanics use you having to beat the game
                                         instead of escaping")
  "until the end of the next combat"  -> "until the next game ends" (a timed status
                                         runs out when a game is resolved)
  "for the rest of combat"            -> "for the rest of the game"
  Fading, Undying (abilities)         -> games, not combats

Only the columns a player reads are touched (Description, On Player, On Tile).
`items`' Sorting column ("Combat" for Censer and Ripple Basin) is a category and
is left alone.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_combat_wording.py
"""

import os
import re
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")
SHEETS = ("items", "trinkets", "bags", "potions", "abilities")
COLUMNS = ("Description", "On Player", "On Tile")

# Applied in order to every cell that says "combat".
SWAPS = [
    ("Gain +1 Potion at the end of combat", "When you beat a game, Gain +1 Potion"),
    ("At the start of combat", "At the start of a game"),
    ("After Combat ends", "When you beat a game"),
    ("At the end of combat", "When you beat a game"),
    ("until the end of the next combat", "until the next game ends"),
    ("for the rest of combat", "for the rest of the game"),
    ("at the end of X amount of combats", "at the end of X games"),
    ("at the start of the next combat X times", "at the start of the next game, X times"),
]


def main():
    changed = 0
    with Workbook(XLSX) as wb:
        for sheet in SHEETS:
            grid = wb.read_grid(sheet)
            header = grid[0]
            edits = {}
            for r, row in enumerate(grid[1:], start=2):
                for c, value in enumerate(row):
                    if c >= len(header) or header[c] not in COLUMNS:
                        continue
                    if not isinstance(value, str) or "combat" not in value.lower():
                        continue
                    new = value
                    for old, repl in SWAPS:
                        new = new.replace(old, repl)
                    new = new.rstrip()
                    if re.search(r"combat", new, re.I):
                        raise SystemExit("%s %s: no swap for %r" % (sheet, row[0], value))
                    edits["%s%d" % (col_name(c), r)] = new
                    print("%s / %s / %s:\n   %s\n-> %s" % (sheet, row[0], header[c], value, new))
            if edits:
                changed += wb.replace_cells(sheet, edits)
    print("%d cells changed" % changed)


if __name__ == "__main__":
    main()
