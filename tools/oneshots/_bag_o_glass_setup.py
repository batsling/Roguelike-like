#!/usr/bin/env python3
"""One-shot: Mewgenics' BAG O' GLASS as a weapon (the owner, 6 Dec 2026: "add the
bag o glass from mewgenics as a weapon with the goal 'collect 10 shards'. It
inflicts 1 stun and puts a glass tile to an adjacent square").

    weapons   Bag o' Glass, Uncommon (the wiki's rarity) 1x1, Melee, glass —
              aimed at the FRONT column, one square: Stun 1 and the Glass tile on
              that square. Mewgenics' own: "Spawn Glass on an adjacent tile" — it
              targets a tile next to the user, deals 1 damage there and lays Glass
              on it; here the squares next to you are the front column. Effect
              `stun 1, tile glass`, the new `tile <id>` word
              (tools/generate_weapon_tres.py). Its 5% chance to break on use is
              left out: the owner did not ask for it, and no weapon breaks.
    goals     "Collect 10 shards" (Feat, any time), in the sorted list.

Art: the wiki's original `ITEM Bag o' Glass.svg` (88 x 69), drawn by headless
Chromium at 800 px on the long side, as Shard of Glass and Rusty Razor were; the
render is kept in .research_work/icons/ (gitignored) and copied here.

Afterwards:
    python3 tools/apply_goals_sheet.py
    python3 tools/generate_weapon_tres.py
    godot --headless --editor --quit        # import the new PNG
"""

import os as _os, sys as _sys
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
__file__ = _os.path.join(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))),
                         _os.path.basename(__file__))

import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import openpyxl  # noqa: E402  (READ only — a save would drop the charts)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")
RENDER = os.path.join(ROOT, ".research_work", "icons", "mewgenics--ITEM_Bag_o'_Glass.png")
ART = os.path.join(ROOT, "images2.0", "weapons", "BagOGlass.png")

WEAPON = {"Name": "Bag o' Glass", "Rarity": "Uncommon", "Size": "1x1", "Aim": "front",
          "Area": "1x1", "Effect": "stun 1, tile glass", "Type": "Melee",
          "Passive": "N/A", "Goal": "Collect 10 shards", "Charge": 3, "Tag": "glass",
          "Game": "Mewgenics", "Image": "BagOGlass"}
GOAL = ["Collect 10 shards", "Feat", "", "weapon", "Bag o' Glass", "", "has", "any time",
        "", ""]


def art():
    if os.path.exists(ART):
        print("= art: %s is already there" % os.path.relpath(ART, ROOT))
        return
    shutil.copyfile(RENDER, ART)
    print("art:", os.path.relpath(ART, ROOT))


def weapon(wb):
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["weapons"].iter_rows(values_only=True))
    head = [str(h) if h is not None else "" for h in rows[0]]
    body = [r for r in rows[1:] if r and r[0]]
    if any(r[0] == WEAPON["Name"] for r in body):
        print("= weapons: %s is already there" % WEAPON["Name"])
        return
    n = len(body) + 2
    edits = {}
    for i, h in enumerate(head):
        if WEAPON.get(h, "") not in ("", None):
            edits["%s%d" % (col_name(i), n)] = WEAPON[h]
    wb.set_cells("weapons", edits)
    wb.resize_table("Table58", "A1:%s%d" % (col_name(len(head) - 1), n))
    print("+ weapons: %s (row %d)" % (WEAPON["Name"], n))


def goal(wb):
    grid = wb.read_grid("goals")
    if any(r[3] == "weapon" and r[4] == GOAL[4] for r in grid[1:]):
        print("= goals: %s is already there" % GOAL[4])
        return
    key = lambda r: str(r[0]).lower()  # noqa: E731
    body = grid[1:]
    at = next((i for i, r in enumerate(body) if key(r) > key(GOAL)), len(body))
    grid.insert(at + 1, GOAL + [""] * (len(grid[0]) - len(GOAL)))
    wb.write_grid("goals", grid)
    print("+ goals: %r (%s)" % (GOAL[0], GOAL[4]))


def main():
    art()
    with Workbook(XLSX) as wb:
        weapon(wb)
        goal(wb)


if __name__ == "__main__":
    main()
