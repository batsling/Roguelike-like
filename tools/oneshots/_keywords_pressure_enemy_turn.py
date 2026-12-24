#!/usr/bin/env python3
"""One-shot sheet editor: two run-page rules become keywords (the owner, 24 Dec
2026), so their hovers explain them the way Harvest and Fragile do.

  Pressure    — how many enemies arrive at the end of a game ("☠ Pressure
                rises — 1 enemy per game" on each game in the Optimal Path)
  Enemy Turn  — what a lost run does to the board ("+1 Enemy Turn" on the Lost
                a run button)

Idempotent: a row already there is left alone.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from _xlsx_surgery import Workbook  # noqa: E402

XLSX = str(Path(__file__).resolve().parents[1] / "Roguelikes.xlsx")
ROWS = [
    ["Pressure", "",
     "How many enemies arrive at the back of the board when a game ends. "
     "It rises as you get closer to the Amulet.", ""],
    ["Enemy Turn", "Enemy Turns",
     "Enemies in the front column strike you; the rest step 1 column closer. "
     "Losing a run gives the enemies a turn.", ""],
]


def main():
    with Workbook(XLSX) as wb:
        grid = wb.read_grid("keywords")
        have = {row[0] for row in grid if row}
        added = [row for row in ROWS if row[0] not in have]
        if added:
            wb.write_grid("keywords", grid + added)
        print("keywords: %d added" % len(added))


if __name__ == "__main__":
    main()
