#!/usr/bin/env python3
"""One-shot: Mewgenics' Coven and Tormentor, and Isaac's The Battery (the owner,
6 Dec 2026).

  abilities + Transformation Ritual (Transform, Amount): at the end of its Xth
              turn the body becomes its next phase where it stands
              (`passive: transform_after X`, GameLoop2._finish_rituals)
  enemies   + two columns, `Phases` and `Phase Names`, the shape `bosses`
              already has for `Phases` — an ENEMY can be several bodies deep now
            + Coven: Strategy, 3-High, 3x3, Mewgenics, Health 1, Damage 3,
              two phases. Phase 1 the Coven (Transformation Ritual (3)), phase 2
              the Tormentor (Devour Whole). Its Tag is left for the owner: the
              wiki types it Humanoid, Tumor, and no tag on the sheet says either
  goals     + "Summon a demon" (Coven, phase 1 of 2) and
              "Ally yourself with a devil" (Coven, phase 2 of 2)
  items     + The Battery (The Binding of Isaac: Rebirth): Uncommon, Passive,
              tagged `battery` — everything that runs on Charge holds one extra
              use's worth past full, and each Battery held adds one more

The goal cells on `enemies` are written by tools/apply_goals_sheet.py from the
`goals` rows, so run it after this, then the generators.

Through _xlsx_surgery rather than openpyxl: a round-trip of this workbook drops
its charts. Running it twice changes nothing.

    python3 tools/oneshots/_coven_battery_setup.py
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

ABILITY = {
    "Name": "Transformation Ritual", "Type": "Transform", "Variables": "Amount",
    "Description": "At the end of its Xth turn, it transforms into its next phase "
                   "where it stands",
    "Effect": "passive: transform_after X",
}

NEW_ENEMY_COLUMNS = ["Phases", "Phase Names"]

COVEN = {
    "Name": "Coven", "Type": "Strategy", "Difficulty": "3-High", "Size": "3x3",
    "Game": "Mewgenics", "Health": 1, "Damage": 3,
    # Written over by apply_goals_sheet.py from the two `goals` rows below; set
    # here so the row reads right before that runs.
    "Goal Type": "Feat/Feat", "Goal": "Summon a demon/Ally yourself with a devil",
    "Ability": "Transformation Ritual (3)/Devour Whole",
    "File": "TheCoven, Tormentor", "Tag": "", "Ticked": "any time", "Count": "",
    "Phases": 2, "Phase Names": "Coven/Tormentor",
}

GOALS = [
    {"Goal": "Summon a demon", "Type": "Feat", "Difficulty": "3-High",
     "Owner Sheet": "enemy", "Owner": "Coven", "Owner Detail": "phase 1 of 2",
     "Relation": "has", "Ticked": "any time"},
    {"Goal": "Ally yourself with a devil", "Type": "Feat", "Difficulty": "3-High",
     "Owner Sheet": "enemy", "Owner": "Coven", "Owner Detail": "phase 2 of 2",
     "Relation": "has", "Ticked": "any time"},
]

BATTERY = {
    "Name": "The Battery", "Rating": "Uncommon", "Type": "Passive",
    "Description": "Items, wands and weapons that run on Charge can be charged past "
                   "full, holding one extra use's worth. Each Battery adds one more",
    "Effect": "overcharge 1",
    "Reference": "The Binding of Isaac: Rebirth", "tags": "battery", "pools": "",
    "File": "TheBattery", "Sorting": "Items",
}


def _sorted_insert(grid, row, key=lambda r: str(r[0]).lower()):
    body = grid[1:]
    at = next((i for i, r in enumerate(body) if key(r) > key(row)), len(body))
    grid.insert(at + 1, row)


def abilities(wb):
    grid = wb.read_grid("abilities")
    head = grid[0]
    if any(r[0] == ABILITY["Name"] for r in grid[1:]):
        return
    _sorted_insert(grid, [ABILITY.get(h, "") for h in head])
    wb.write_grid("abilities", grid)
    print("+ abilities: %s" % ABILITY["Name"])


def enemies(wb):
    grid = wb.read_grid("enemies")
    head = grid[0]
    for col in NEW_ENEMY_COLUMNS:
        if col not in head:
            head.append(col)
            for r in grid[1:]:
                r.append("")
            print("+ enemies: column %s" % col)
    if not any(r[0] == COVEN["Name"] for r in grid[1:]):
        # The sheet runs by Type, then tier, then name.
        tiers = {"1-Low": 1, "2-Medium": 2, "3-High": 3, "4-Insane": 4}
        t, d = head.index("Type"), head.index("Difficulty")
        key = lambda r: (str(r[t]), tiers.get(str(r[d]), 9), str(r[0]).lower())  # noqa: E731
        _sorted_insert(grid, [COVEN.get(h, "") for h in head], key)
        print("+ enemies: %s" % COVEN["Name"])
    wb.write_grid("enemies", grid)


def goals(wb):
    grid = wb.read_grid("goals")
    head = grid[0]
    have = {(str(r[0]), str(r[head.index("Owner")])) for r in grid[1:]}
    for g in GOALS:
        if (g["Goal"], g["Owner"]) not in have:
            _sorted_insert(grid, [g.get(h, "") for h in head])
            print("+ goals: %s (%s, %s)" % (g["Goal"], g["Owner"], g["Owner Detail"]))
    wb.write_grid("goals", grid)


def items(wb):
    grid = wb.read_grid("items")
    head = grid[0]
    if any(r[0] == BATTERY["Name"] for r in grid[1:]):
        return
    _sorted_insert(grid, [BATTERY.get(h, "") for h in head])
    wb.write_grid("items", grid)
    print("+ items: %s" % BATTERY["Name"])


def main():
    with Workbook(XLSX) as wb:
        abilities(wb)
        enemies(wb)
        goals(wb)
        items(wb)


if __name__ == "__main__":
    main()
