#!/usr/bin/env python3
"""One-shot: Ball x Pit's Freeze and Glacier balls (the owner, 2 Dec 2026).

    weapons     Freeze Ball, Common 1x1 — fired like Earthquake (a ray, 1 bounce):
                Stun 1 and +1 Freeze to every enemy it hits. Goal "Use a ball of
                ice". Named Freeze BALL, as the owner called it, so the weapon is
                never read as the Freeze status.
                Glacier, Rare 2x2 — the same ball with Earthquake's 3x3 round every
                enemy it hits, and the 3x3 lays the FREEZE, not the hit: Stun 1 on
                what the ball struck, +1 Freeze on every enemy in the 3x3 (the
                struck one included, once). Effect `stun 1 on hit, freeze 1`, the
                new `on hit` word (tools/generate_weapon_tres.py). Goal "Form a
                structure with ice".
    evolutions  Glacier = Freeze Ball + anything with "rock" (Earthquake, today),
                Consume All — Ball x Pit fuses Freeze with Earthquake (or Stone);
                the owner chose the Earthquake used up. Glacier still drops as
                loot too, as every evolution result does.
    goals       both goals, in the sorted list every goal is authored in.

Art: the wiki's originals (ballxpit.wiki.gg, `tools/icon_research.py best`),
50 px as Earthquake's is.

Afterwards:
    python3 tools/apply_goals_sheet.py
    python3 tools/generate_weapon_tres.py
    python3 tools/generate_evolution_tres.py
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
    ("weapons", "Table58"): [
        {"Name": "Freeze Ball", "Rarity": "Common", "Size": "1x1", "Aim": "ray",
         "Area": "cell", "Effect": "stun 1, freeze 1, bounce 1", "Type": "Ranged",
         "Passive": "N/A", "Goal": "Use a ball of ice", "Charge": 3, "Tag": "ice, ball",
         "Game": "Ball x Pit", "Image": "FreezeBall"},
        {"Name": "Glacier", "Rarity": "Rare", "Size": "2x2", "Aim": "ray",
         "Area": "3x3", "Effect": "stun 1 on hit, freeze 1, bounce 1", "Type": "Ranged",
         "Passive": "N/A", "Goal": "Form a structure with ice", "Charge": 3,
         "Tag": "ice, ball", "Game": "Ball x Pit", "Image": "Glacier"},
    ],
    ("evolutions", "Table59"): [
        {"Name": "Glacier", "Requirement 1": "Freeze Ball",
         "Requirement 2": 'Any Item or Loot with "rock"', "Outcome": "Consume All"},
    ],
}

GOALS = [
    ["Use a ball of ice", "Feat", "", "weapon", "Freeze Ball", "", "has", "any time", "", ""],
    ["Form a structure with ice", "Feat", "", "weapon", "Glacier", "", "has", "any time", "", ""],
]

WIKI = "https://ballxpit.wiki.gg/images/"
ART = [
    (WIKI + "Freeze.png", "images2.0/weapons/FreezeBall.png"),
    (WIKI + "Glacier.png", "images2.0/weapons/Glacier.png"),
]


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "icon-research/1.0"})
    return urllib.request.urlopen(req, timeout=60).read()


def art():
    for url, rel in ART:
        out = os.path.join(ROOT, rel)
        im = Image.open(io.BytesIO(fetch(url))).convert("RGBA")
        im.save(out, optimize=True)
        print("art:", rel, im.size)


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
    key = lambda r: str(r[0]).lower()  # noqa: E731
    for goal in GOALS:
        if any(r[3] == "weapon" and r[4] == goal[4] for r in grid[1:]):
            print("= goals: %s is already there" % goal[4])
            continue
        body = grid[1:]
        at = next((i for i, r in enumerate(body) if key(r) > key(goal)), len(body))
        grid.insert(at + 1, goal + [""] * (len(grid[0]) - len(goal)))
        print("+ goals: %r (%s)" % (goal[0], goal[4]))
    wb.write_grid("goals", grid)


def main():
    art()
    with Workbook(XLSX) as wb:
        for (sheet, table), rows in ROWS.items():
            append(wb, sheet, table, rows)
        goals(wb)


if __name__ == "__main__":
    main()
