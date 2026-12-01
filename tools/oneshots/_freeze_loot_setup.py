#!/usr/bin/env python3
"""One-shot: the four freeze pieces the owner took from research (1 Dec 2026).

    trinkets  Ice Cube (The Binding of Isaac: Rebirth) — when a game is chosen, a
              20% chance (rolled through Luck) that a random enemy gains +1 Freeze.
              Ring of Frost (Mewgenics) — when an enemy hits you, a 25% chance
              (rolled through Luck) that it gains +1 Freeze.
    weapons   Ice Cubes (Mewgenics) — at an enemy in the front 3 columns: Stun 1,
              Freeze 1. Its goal, "Use an ice cube", goes in `goals` (the sheet
              every goal is authored in; apply_goals_sheet.py writes it out).
    potions   Potion of Frost (Shattered Pixel Dungeon), Rare — drunk, +5 Freeze to
              you; thrown, +5 Freeze to the enemy on the square and THEN the Ice
              tile on it, in that order, so the Freeze cancels any Burn first and
              the ice is laid on a body no longer burning. No identified art, as
              the Rogue and ADOM potions have none.

Art, from each game's wiki, the originals: Isaac's 32 px trinket sprite; the two
Mewgenics SVGs drawn at 256 px on their longer side (docs/research.md §6.8).

Rows appended through _xlsx_surgery's set_cells (each sheet's table grown to
match); `goals` is a plain grid, sorted, through read_grid / write_grid.

Afterwards:
    python3 tools/apply_goals_sheet.py --check
    python3 tools/generate_trinket2_tres.py
    python3 tools/generate_weapon_tres.py
    python3 tools/generate_potion2_tres.py
"""

import os as _os, sys as _sys
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
__file__ = _os.path.join(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))),
                         _os.path.basename(__file__))

import io
import os
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import openpyxl  # noqa: E402  (READ only — a save would drop the charts)
from PIL import Image  # noqa: E402
from _xlsx_surgery import Workbook, col_name  # noqa: E402

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

ROWS = {
    ("trinkets", "Table54"): [
        {"Name": "Ice Cube", "Rarity": "Uncommon", "Size": "1x1", "Type": "Passive",
         "Description": "When a game is chosen, 20% chance a random enemy gains +1 Freeze",
         "Effect": "game_started: 20% chance apply_status freeze 1 target=random",
         "Tag": "ice", "Game": "The Binding of Isaac: Rebirth", "Image": "IceCube"},
        {"Name": "Ring of Frost", "Rarity": "Rare", "Size": "1x1", "Type": "Passive",
         "Description": "When an enemy hits you, 25% chance it gains +1 Freeze",
         "Effect": "enemy_hit_you: 25% chance apply_status freeze 1 target=enemy",
         "Tag": "ring, ice", "Game": "Mewgenics", "Image": "RingOfFrost"},
    ],
    ("weapons", "Table58"): [
        {"Name": "Ice Cubes", "Rarity": "Uncommon", "Size": "1x1", "Aim": "enemy 3",
         "Area": "1x1", "Effect": "stun 1, freeze 1", "Type": "Ranged", "Passive": "N/A",
         "Goal": "Use an ice cube", "Charge": 3, "Tag": "ice", "Game": "Mewgenics",
         "Image": "IceCubes"},
    ],
    ("potions", "Table45"): [
        {"Name": "Potion of Frost", "Rarity": "Rare", "Preference": "Negative",
         "On Player": "Gain +5 Freeze", "On Player Effect": "apply_status freeze 5 player",
         "On Tile": "Apply +5 Freeze to the enemy on this tile, then the Ice tile",
         "On Tile Effect": "apply_status freeze 5 area=cell; apply_tile ice area=cell",
         "Tags": "ice", "Reference": "Shattered Pixel Dungeon", "File": ""},
    ],
}

GOAL = ["Use an ice cube", "", "", "weapon", "Ice Cubes", "", "has", "any time", "", ""]

ART = [
    ("https://bindingofisaacrebirth.wiki.gg/images/Trinket_Ice_Cube_icon.png",
     "images2.0/trinkets/IceCube.png"),
    ("https://mewgenics.wiki.gg/images/ITEM_Ring_of_Frost.svg",
     "images2.0/trinkets/RingOfFrost.png"),
    ("https://mewgenics.wiki.gg/images/ITEM_Ice_Cubes.svg",
     "images2.0/weapons/IceCubes.png"),
]


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "icon-research/1.0"})
    return urllib.request.urlopen(req, timeout=60).read()


def art():
    for url, rel in ART:
        out = os.path.join(ROOT, rel)
        data = fetch(url)
        if url.endswith(".svg"):
            import cairosvg
            png = cairosvg.svg2png(bytestring=data)
            w, h = Image.open(io.BytesIO(png)).size
            scale = 256.0 / max(w, h)
            data = cairosvg.svg2png(bytestring=data, output_width=round(w * scale),
                                    output_height=round(h * scale))
        Image.open(io.BytesIO(data)).convert("RGBA").save(out, optimize=True)
        print("art:", rel, Image.open(out).size)


def append(wb, sheet, table, rows_in):
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)[sheet].iter_rows(values_only=True))
    head = [str(h) if h is not None else "" for h in rows[0]]
    body = [r for r in rows[1:] if r and r[0]]
    have = {r[0] for r in body}
    n = len(body) + 1
    edits = {}
    for row in rows_in:
        if row["Name"] in have:
            print("= %s: %s is already there" % (sheet, row["Name"]))
            continue
        unknown = set(row) - set(head)
        if unknown:
            raise SystemExit("%s: no column %s" % (sheet, sorted(unknown)))
        n += 1
        for i, h in enumerate(head):
            if row.get(h, "") not in ("", None):
                edits["%s%d" % (col_name(i), n)] = row[h]
        print("+ %s: %s (row %d)" % (sheet, row["Name"], n))
    if edits:
        wb.set_cells(sheet, edits)
        wb.resize_table(table, "A1:%s%d" % (col_name(len(head) - 1), n))


def goals(wb):
    grid = wb.read_grid("goals")
    if any(r[3] == "weapon" and r[4] == "Ice Cubes" for r in grid[1:]):
        print("= goals: Ice Cubes is already there")
        return
    key = lambda r: str(r[0]).lower()  # noqa: E731
    body = grid[1:]
    at = next((i for i, r in enumerate(body) if key(r) > key(GOAL)), len(body))
    grid.insert(at + 1, GOAL + [""] * (len(grid[0]) - len(GOAL)))
    wb.write_grid("goals", grid)
    print("+ goals: %r (Ice Cubes)" % GOAL[0])


def main():
    art()
    with Workbook(XLSX) as wb:
        for (sheet, table), rows in ROWS.items():
            append(wb, sheet, table, rows)
        goals(wb)


if __name__ == "__main__":
    main()
