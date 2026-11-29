#!/usr/bin/env python3
"""One-shot: Garlic (Vampire Survivors), Soul Eater, and the double-name rule
(the owner, 29 Nov 2026).

  goals        ~ Whip and Bloody Tear take Antonio's goal, "Beat a game while
                 having defeated a vampire" (an evolution keeps its base's goal)
               + Garlic (Vampire Survivors) and Soul Eater take Poe's, "Beat a
                 game while being stinky"
  weapons      + Garlic (Vampire Survivors): Common, 1x1, aims itself, the whole
                 front column, Stun 1, tagged garlic
               + Soul Eater: Rare, 1x1, the front two columns, Stun 2, +1 Health
                 for each enemy hit (Bloody Tear's passive)
  evolutions   + Soul Eater: ANY garlic-tagged piece (either Garlic) + any
                 heart-tagged item or loot, the heart kept
  characters   ~ Poe Ratcho starts with Garlic (Vampire Survivors), not Pummarola
  achievements + Poe Ratcho unlocks on evolving a Soul Eater
  trinkets     ~ Garlic -> Garlic (Backpack Battles)
  items        ~ Fanny Pack -> Fanny Pack (The Binding of Isaac: Rebirth)
  bags         ~ Fanny Pack -> Fanny Pack (Backpack Battles)

THE DOUBLE-NAME RULE: two things from different games that share a name both
carry their game in parentheses. The parenthesis is not part of the id
(tools/_names.py), so every renamed row keeps its id, its art and its saves.

After it: python3 tools/apply_goals_sheet.py, then the generators.

Through _xlsx_surgery rather than openpyxl: a round-trip of this workbook drops
its charts. Running it twice changes nothing.

    python3 tools/oneshots/_garlic_soul_eater_setup.py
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

ANTONIO = "Beat a game while having defeated a vampire"
POE = "Beat a game while being stinky"
GARLIC_VS = "Garlic (Vampire Survivors)"

WEAPONS = [
    {"Name": GARLIC_VS, "Rarity": "Common", "Size": "1x1", "Aim": "none",
     "Area": "column", "Effect": "stun 1", "Type": "Melee", "Passive": "N/A",
     "Passive Effect": "", "Goal": POE, "Charge": 3, "Tag": "garlic",
     "Game": "Vampire Survivors", "Image": "Garlic"},
    {"Name": "Soul Eater", "Rarity": "Rare", "Size": "1x1", "Aim": "none",
     "Area": "2 columns", "Effect": "stun 2", "Type": "Melee",
     "Passive": "Gain +1 Health for each enemy hit",
     "Passive Effect": "weapon_hit if_self: gain_hp 1", "Goal": POE, "Charge": 3,
     "Tag": "", "Game": "Vampire Survivors", "Image": "SoulEater"},
]
EVOLUTION = ["Soul Eater", 'Any Item or Loot with "garlic"',
             'Any Item or Loot with "heart"', "Consume None"]
ACHIEVEMENT = ["Characters", "Poe Ratcho", "Evolve a Garlic into Soul Eater.",
               "all runs", "evolve Soul Eater", 1]
RENAMES = [
    ("trinkets", "Garlic", "Garlic (Backpack Battles)"),
    ("items", "Fanny Pack", "Fanny Pack (The Binding of Isaac: Rebirth)"),
    ("bags", "Fanny Pack", "Fanny Pack (Backpack Battles)"),
]


def _sorted_insert(grid, row, key=lambda r: str(r[0]).lower()):
    body = grid[1:]
    at = next((i for i, r in enumerate(body) if key(r) > key(row)), len(body))
    grid.insert(at + 1, row)


def goals(wb):
    grid = wb.read_grid("goals")
    head = grid[0]
    col = {h: i for i, h in enumerate(head)}
    owners = {(r[col["Owner Sheet"]], r[col["Owner"]]) for r in grid[1:]}
    moved = [r for r in grid[1:] if r[col["Owner Sheet"]] == "weapon"
             and r[col["Owner"]] in ("Whip", "Bloody Tear") and r[col["Goal"]] != ANTONIO]
    for r in moved:
        # Re-filed under its new wording, since the sheet is one list sorted by goal.
        grid.remove(r)
        r[col["Goal"]] = ANTONIO
        _sorted_insert(grid, r)
        print("~ goals: %s -> %r" % (r[col["Owner"]], ANTONIO))
    for owner in (GARLIC_VS, "Soul Eater"):
        if ("weapon", owner) in owners:
            continue
        row = [""] * len(head)
        row[col["Goal"]] = POE
        row[col["Type"]] = "Bounty"
        row[col["Owner Sheet"]] = "weapon"
        row[col["Owner"]] = owner
        row[col["Relation"]] = "has"
        row[col["Ticked"]] = "any time"
        _sorted_insert(grid, row)
        print("+ goals: %s" % owner)
    wb.write_grid("goals", grid)


def weapons(wb):
    grid = wb.read_grid("weapons")
    head = grid[0]
    have = {str(r[0]) for r in grid[1:]}
    for w in WEAPONS:
        if w["Name"] in have:
            continue
        _sorted_insert(grid, [w.get(h, "") for h in head])
        print("+ weapons: %s" % w["Name"])
    wb.write_grid("weapons", grid)


def evolutions(wb):
    grid = wb.read_grid("evolutions")
    if not any(str(r[0]) == EVOLUTION[0] for r in grid[1:]):
        grid.append((EVOLUTION + [""] * len(grid[0]))[:len(grid[0])])
        print("+ evolutions: Soul Eater")
    wb.write_grid("evolutions", grid)


def characters(wb):
    grid = wb.read_grid("characters")
    head = grid[0]
    i = head.index("Starting loadout")
    for r in grid[1:]:
        if r[0] == "Poe Ratcho" and r[i] != GARLIC_VS:
            r[i] = GARLIC_VS
            print("~ characters: Poe Ratcho starts with %s" % GARLIC_VS)
    wb.write_grid("characters", grid)


def achievements(wb):
    grid = wb.read_grid("achievements")
    if not any(len(r) > 1 and r[1] == "Poe Ratcho" for r in grid[1:]):
        # With the other Characters rows, before the Players tab.
        at = max(i for i, r in enumerate(grid) if r[0] == "Characters")
        grid.insert(at + 1, ACHIEVEMENT)
        print("+ achievements: Poe Ratcho")
    wb.write_grid("achievements", grid)


def renames(wb):
    for sheet, old, new in RENAMES:
        grid = wb.read_grid(sheet)
        for r in grid[1:]:
            if r[0] == old:
                r[0] = new
                print("~ %s: %r -> %r" % (sheet, old, new))
        wb.write_grid(sheet, grid)


def main():
    with Workbook(XLSX) as wb:
        renames(wb)
        goals(wb)
        weapons(wb)
        evolutions(wb)
        characters(wb)
        achievements(wb)


if __name__ == "__main__":
    main()
