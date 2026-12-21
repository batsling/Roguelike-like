#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, "for 1 game" (docs/text-pass.md).

The owner, 21 Dec 2026: a stat that lasts a set number of games reads
"Gain +5 Dexterity for 1 game", the duration said in the line, and needs no
keyword. So the Temporary keyword added that morning comes back out, and every
`games=1` status line says "for 1 game". (Temporary Shield is a different rule
and keeps its keyword.)

With it, Horse Amnesia gives TWO random curses (`add_curse random 2`).

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py. One
replace_cells per sheet per session.

Run once: python3 tools/oneshots/_text_pass_for_one_game.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

EDITS = {
    "potions": ("Name", {
        "On Player": {
            "Speed Potion": "Gain +5 Dexterity for 1 game",
            "Flex Potion": "Gain +5 Strength for 1 game",
            "Dexterity Potion": "Gain +2 Dexterity for 1 game",
            "Strength Potion": "Gain +2 Strength for 1 game",
            "Fysh Oil": "Gain +1 Strength and +1 Dexterity for 1 game",
            "Potion of Haste Self": "Gain +2 Speed for 1 game",
        },
        "On Tile": {
            "Speed Potion": "Apply +5 Dexterity for 1 game",
            "Flex Potion": "Apply +5 Strength for 1 game",
            "Dexterity Potion": "Apply +1 Dexterity for 1 game",
            "Strength Potion": "Apply +1 Strength for 1 game",
            "Fysh Oil": "Apply +1 Strength and +1 Dexterity for 1 game",
            "Potion of Haste Self": "Apply +2 Speed for 1 game",
        },
    }),
    "items": ("Name", {"Description": {
        "Dumb Bell": "When you Charge a Weapon: Gain +1 Strength for 1 game",
        "Reptile Trinket": "When you drink or throw a potion: Gain +3 Strength for 1 game",
        "The Book of Belial": "Gain 4 Strength for 1 game. While held: +12.5% Devil Deal chance.",
    }}),
    "pills": ("Name", {
        "Horse Description": {
            "Amnesia": "Gain 2 random Curses and forget all identified Loot",
        },
        "Horse Effect": {
            "Amnesia": "add_curse random 2; forget loot all",
        },
    }),
}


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
        kept = [row for row in kw if not (row and row[0] == "Temporary")]
        if len(kept) != len(kw):
            wb.write_grid("keywords", kept)
            print("keywords: Temporary taken out")


if __name__ == "__main__":
    main()
