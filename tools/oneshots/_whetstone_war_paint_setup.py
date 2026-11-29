#!/usr/bin/env python3
"""One-shot: Slay the Spire's Whetstone and War Paint, skill tags, and Poe's goal
read in the past (the owner, 29 Nov 2026).

  items     + Whetstone (Slay the Spire): Common, one use — Upgrade 2 random
              attacks (attack cards and weapons). Tagged `whetstone`, so it
              counts for Wooden Sword -> Hero Sword and Hero Sword -> Hero
              Longsword like the Backpack Battles one
            + War Paint: Common, one use — Upgrade 2 random skill cards
  trinkets  ~ Whetstone -> Whetstone (Backpack Battles) (the double-name rule,
              tools/_names.py: the id stays `whetstone`)
  cards     ~ `skill` added to the Tags of every Slay the Spire SKILL, as the
              wiki types them (the powers and attacks are left alone)
  goals     ~ "Beat a game while being stinky" -> "... while having been stinky",
              so it does not read as stinky at the moment the game is won
              (Poe Ratcho, Garlic, Soul Eater)

After it: python3 tools/apply_goals_sheet.py, then the generators.

Through _xlsx_surgery rather than openpyxl: a round-trip of this workbook drops
its charts. Running it twice changes nothing.

    python3 tools/oneshots/_whetstone_war_paint_setup.py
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

OLD_GOAL = "Beat a game while being stinky"
NEW_GOAL = "Beat a game while having been stinky"

ITEMS = [
    {"Name": "Whetstone (Slay the Spire)", "Rating": "Common", "Type": "Usable, 1",
     "Description": "Upgrade 2 random attacks (attack cards or weapons)",
     "Effect": "item_used: upgrade_loot 2 random attack",
     "Reference": "Slay the Spire", "tags": "stone, whetstone", "pools": "",
     "File": "Whetstone", "Sorting": "Offense"},
    {"Name": "War Paint", "Rating": "Common", "Type": "Usable, 1",
     "Description": "Upgrade 2 random skill cards",
     "Effect": "item_used: upgrade_loot 2 random skill",
     "Reference": "Slay the Spire", "tags": "paint", "pools": "",
     "File": "WarPaint", "Sorting": "Defense"},
]

# Slay the Spire's own card type, off slaythespire.wiki.gg: these are SKILLS.
# (After Image, Barricade, Echo Form, Envenom, Noxious Fumes, Furnace and Seeking
# Edge are Powers; the rest are Attacks and already tagged `attack`.)
SKILLS = ["Alchemize", "Bloodletting", "Bouncing Flask", "Bulwark", "Deadly Poison",
          "Exhume", "Nightmare", "Offering", "Prepared", "Second Wind", "Shrug it Off",
          "Stack"]


def _sorted_insert(grid, row):
    key = lambda r: str(r[0]).lower()  # noqa: E731
    body = grid[1:]
    at = next((i for i, r in enumerate(body) if key(r) > key(row)), len(body))
    grid.insert(at + 1, row)


def items(wb):
    grid = wb.read_grid("items")
    head = grid[0]
    have = {str(r[0]) for r in grid[1:]}
    for it in ITEMS:
        if it["Name"] not in have:
            _sorted_insert(grid, [it.get(h, "") for h in head])
            print("+ items: %s" % it["Name"])
    wb.write_grid("items", grid)


def trinkets(wb):
    grid = wb.read_grid("trinkets")
    for r in grid[1:]:
        if r[0] == "Whetstone":
            r[0] = "Whetstone (Backpack Battles)"
            print("~ trinkets: Whetstone -> Whetstone (Backpack Battles)")
    wb.write_grid("trinkets", grid)


def cards(wb):
    grid = wb.read_grid("cards")
    head = grid[0]
    t = head.index("Tags")
    done = set()
    for r in grid[1:]:
        if r[0] in SKILLS:
            tags = [x.strip() for x in str(r[t] or "").split(",") if x.strip()]
            done.add(r[0])
            if "skill" not in tags:
                r[t] = ", ".join(tags + ["skill"])
                print("~ cards: %s + skill" % r[0])
    missing = set(SKILLS) - done
    if missing:
        raise SystemExit("cards: no row for %s" % ", ".join(sorted(missing)))
    wb.write_grid("cards", grid)


def goals(wb):
    grid = wb.read_grid("goals")
    moved = [r for r in grid[1:] if r[0] == OLD_GOAL]
    for r in moved:
        grid.remove(r)
        r[0] = NEW_GOAL
        _sorted_insert(grid, r)
        print("~ goals: %s -> %r" % (r[4], NEW_GOAL))
    wb.write_grid("goals", grid)


def main():
    with Workbook(XLSX) as wb:
        items(wb)
        trinkets(wb)
        cards(wb)
        goals(wb)


if __name__ == "__main__":
    main()
