#!/usr/bin/env python3
"""One-shot: four relics the owner asked for on 27 Dec 2026.

  items  + Goat Head: a deal door is certain after every difficulty up
         + Bundle of Fireworks: each chest opened stuns a random enemy (the new
           `chest_opened` hook)
         + Permafrost: the first defeat of each game pays a Temporary Shield
         + Stone Calendar: every 7 lost runs, 2 Stun to the whole board

After it: python3 tools/generate_item2_tres.py. Through _xlsx_surgery rather than
openpyxl: a round-trip of this workbook drops its charts. Running it twice
changes nothing: a row already there is written as it is below.

    python3 tools/oneshots/_items_goat_head_fireworks_permafrost_calendar.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

ITEMS = [
    {"Name": "Goat Head", "Rating": "Rare", "Type": "Passive",
     "Description": "After each difficulty up: a Devil or Angel Room always opens",
     "Effect": "passive: +1 deal_guaranteed",
     "Reference": "The Binding of Isaac: Rebirth", "tags": "goat",
     "pools": "devil_room", "File": "GoatHead", "Sorting": "Special"},
    {"Name": "Bundle of Fireworks", "Rating": "Common", "Type": "Triggered",
     "Description": "When you open a chest: Apply 1 Stun to a random enemy",
     "Effect": "chest_opened: apply_status stun 1 target=random",
     "Reference": "Risk of Rain 2", "File": "BundleOfFireworks", "Sorting": "Offense"},
    {"Name": "Permafrost", "Rating": "Common", "Type": "Triggered",
     "Description": "The first time you defeat an enemy each game: Gain +1 Temporary Shield",
     "Effect": "enemy_killed once_per_game: gain_stat shields 1",
     "Reference": "Slay the Spire 2", "tags": "snow", "File": "Permafrost",
     "Sorting": "Defense"},
    {"Name": "Stone Calendar", "Rating": "Rare", "Type": "Triggered, Incremental",
     "Description": "Every 7 runs you lose: Apply 2 Stun to all enemies",
     "Effect": "run_lost: counter key=runs_lost every=7 -> apply_status stun 2 target=all",
     "Reference": "Slay the Spire", "tags": "stone", "File": "StoneCalendar",
     "Sorting": "Offense"},
]


def main():
    with Workbook(XLSX) as wb:
        grid = wb.read_grid("items")
        head = grid[0]
        have = {str(r[0]) for r in grid[1:]}
        for it in ITEMS:
            if it["Name"] in have:
                row = next(r for r in grid if r[0] == it["Name"])
                row[:] = [it.get(h, "") for h in head]
                continue
            at = next((i for i in range(1, len(grid))
                       if str(grid[i][0]).lower() > it["Name"].lower()), len(grid))
            grid.insert(at, [it.get(h, "") for h in head])
            print("+ items: %s" % it["Name"])
        wb.write_grid("items", grid)


if __name__ == "__main__":
    main()
