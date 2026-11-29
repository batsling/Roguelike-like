#!/usr/bin/env python3
"""One-shot sheet editor: the first LOOT achievements (the owner, 29 Nov 2026).

Five pieces that are unlocks in their own games are locked here too, each behind
a condition close to the original (docs/achievements.md):

  Red Candle      Isaac: donate 400 coins to the Donation Machine
  Ancient Recall  Isaac: use cards or runes 20 times      -> 20 loot uses
  Hairpin         Isaac: recharge with Lil' Batteries 20x  -> 20 effect charges
  Crown           Vampire Survivors: reach level 10 as any character
  Blueprint       Balatro: win 1 run

A new `Loot` tab, so the rows go at the end of the sheet. Skips a row the sheet
already has, so running it twice adds nothing.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_achievements_loot_unlocks.py
"""

import os as _os, sys as _sys
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
__file__ = _os.path.join(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))),
                         _os.path.basename(__file__))

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from _xlsx_surgery import Workbook  # noqa: E402

XLSX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Roguelikes.xlsx")

ROWS = [
    ["Loot", "Red Candle", "Donate 400 gold to the Donation Machine.",
     "all runs", "donate gold", 400],
    ["Loot", "Ancient Recall", "Use 20 pieces of loot.",
     "all runs", "use loot", 20],
    ["Loot", "Hairpin", "Charge something with an effect 20 times.",
     "all runs", "charge by effects", 20],
    ["Loot", "Crown", "Reach level 10 in one run.",
     "one run", "reach level", 10],
    ["Loot", "Blueprint", "Win a run.",
     "all runs", "win runs", 1],
]


def main():
    with Workbook(XLSX) as wb:
        grid = wb.read_grid("achievements")
        have = {(str(r[0]), str(r[1])) for r in grid if len(r) > 1}
        added = 0
        for row in ROWS:
            if (row[0], row[1]) in have:
                continue
            grid.append(row)
            added += 1
        if added:
            wb.write_grid("achievements", grid)
        print("achievements: %d row(s) added" % added)


if __name__ == "__main__":
    main()
