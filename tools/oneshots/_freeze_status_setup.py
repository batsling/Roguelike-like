#!/usr/bin/env python3
"""One-shot: add FREEZE to the `statuses` sheet and the FROZEN BODY it leaves to
`units` (the owner, 29 Nov 2026).

    On the player   You must not freeze or lock anything, or take 3 Damage.
                    Lasts X games (Decrease: Each Game), like Burn and Bleed.
    On an enemy     every game it stands, a row to tick — "you didn't freeze or
                    lock anything this game" — which gives the body 1 Stun when
                    the game is handed in, and, if its goal is beaten while the
                    row is ticked, freezes it where it stood instead of taking it
                    off the board. The kill pays as usual.
    Frozen Body     what is left: 1 Health, blocks the lane like a poop, only
                    enemies can damage it, and the player can push it once, free,
                    in any direction.

The enemy side is a new mode, `every_game` (tools/generate_status_tres.py), and
its reward is two new pieces of the reward DSL: `apply_status stun 1
target=enemy` (the body the row hangs off) and `freeze_body`.

Through _xlsx_surgery rather than openpyxl: a round-trip of this workbook drops
the charts on `Map Analysis`. Refuses to add a row that is already there.

Afterwards, regenerate in the same commit:
    python3 tools/generate_status_tres.py
    python3 tools/generate_unit_tres.py
"""

# Resolve paths as if this sat in tools/, with both folders importable.
import os as _os, sys as _sys
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
__file__ = _os.path.join(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))),
                         _os.path.basename(__file__))

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Roguelikes.xlsx")

STATUS = {
    "Name": "Freeze",
    "Type": "Debuff",
    "On Player": 'Gain "You must not freeze or lock anything or take 3 Damage. '
                 'This lasts for X games."',
    "On Player Effect": 'demand "not freeze or lock anything" else -> take_damage 3',
    "On Enemy": 'Gains "tick if you didn\'t freeze or lock anything this game: it '
                'gains 1 Stun, and if it is beaten it freezes" — a frozen body has '
                '1 Health, blocks the lane, only enemies can damage it, and you can '
                'push it once in any direction',
    "On Enemy Effect": 'every_game "you didn\'t freeze or lock anything this game" '
                       '-> apply_status stun 1 target=enemy; freeze_body',
    "Decrease": "Each Game",
    "Stackable": "Intensity",
    "Image": "Freeze",
}

UNIT = {
    "Name": "Frozen Body",
    "Type": "Inanimate",
    "Description": "A beaten enemy, frozen where it stood. Blocks the enemy's path "
                   "and only enemies can damage it. You can push it once, for free, "
                   "in any direction",
    "Effect": "block",
    "Health": 1,
    "Tag": "frozen",
    "Img": "FrozenBody",
}


# Freeze's player side is a goal, and every goal is authored in `goals`
# (tools/apply_goals_sheet.py splices it back into the `On Player` prose).
GOAL = ["not freeze or lock anything", "", "", "status", "Freeze", "on player",
        "modifies", "game beaten", "", ""]


def _existing(sheet):
    """(header, data rows) read-only — `statuses` carries a formula (the Speed
    row), which `read_grid` refuses, and this only needs to count and look."""
    import openpyxl
    ws = openpyxl.load_workbook(XLSX, read_only=True, data_only=True)[sheet]
    rows = [r for r in ws.iter_rows(values_only=True)]
    head = [str(h) if h is not None else "" for h in rows[0]]
    return head, [r for r in rows[1:] if r and r[0] not in (None, "")]


def goals(wb):
    grid = wb.read_grid("goals")
    if any(r[3] == "status" and r[4] == "Freeze" for r in grid[1:]):
        print("= goals: Freeze is already there")
        return
    key = lambda r: str(r[0]).lower()  # noqa: E731
    body = grid[1:]
    at = next((i for i, r in enumerate(body) if key(r) > key(GOAL)), len(body))
    grid.insert(at + 1, GOAL + [""] * (len(grid[0]) - len(GOAL)))
    wb.write_grid("goals", grid)
    print("+ goals: %r (Freeze)" % GOAL[0])


def append(wb, sheet, table, row):
    head, body = _existing(sheet)
    grid = [head] + body
    if any(r[0] == row["Name"] for r in body):
        print("= %s: %s is already there" % (sheet, row["Name"]))
        return
    unknown = set(row) - set(head)
    if unknown:
        raise SystemExit("%s: no column %s" % (sheet, sorted(unknown)))
    r = len(grid) + 1
    wb.set_cells(sheet, {"%s%d" % (col_name(i), r): row.get(h, "")
                         for i, h in enumerate(head) if row.get(h, "") != ""})
    wb.resize_table(table, "A1:%s%d" % (col_name(len(head) - 1), r))
    print("+ %s: %s (row %d)" % (sheet, row["Name"], r))


def main():
    with Workbook(XLSX) as wb:
        append(wb, "statuses", "Table37", STATUS)
        append(wb, "units", "Table42", UNIT)
        goals(wb)


if __name__ == "__main__":
    main()
