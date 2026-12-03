#!/usr/bin/env python3
"""One-shot: Burn and Freeze CANCEL, and fire melts a frozen body (the owner,
29 Nov 2026).

    statuses   a new `Cancels` column: the statuses this one cancels out when
               either lands on an ENEMY carrying the other. Freeze cancels Burn
               and Burn cancels Freeze — both come off, neither stays.
    units      Frozen Body's Interactions: `tile fire: remove_unit` — a frozen
               body that gets Burn (fire on its square) thaws and leaves the
               grid. Its Description says so.

Through _xlsx_surgery's set_cells (`statuses` carries a formula, so read_grid
refuses it), and every cell is checked against what it says now.

Afterwards:
    python3 tools/generate_status_tres.py
    python3 tools/generate_unit_tres.py
"""

import os as _os, sys as _sys
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
__file__ = _os.path.join(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))),
                         _os.path.basename(__file__))

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import openpyxl  # noqa: E402  (READ only — a save would drop the charts)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Roguelikes.xlsx")

CANCELS = {"Burn": "Freeze", "Freeze": "Burn"}

OLD_DESC = ("A beaten enemy, frozen where it stood. Blocks the enemy's path and only "
            "enemies can damage it. You can push it once, for free, in any direction")
NEW_DESC = ("A beaten enemy, frozen where it stood. Blocks the enemy's path and only "
            "enemies can damage it. You can push it once, for free, in any direction. "
            "Fire melts it")


def rows_of(sheet):
    ws = openpyxl.load_workbook(XLSX, read_only=True)[sheet]
    rows = list(ws.iter_rows(values_only=True))
    return [str(h) if h is not None else "" for h in rows[0]], rows


def main():
    head, rows = rows_of("statuses")
    edits = {}
    if "Cancels" in head:
        col = head.index("Cancels")
    else:
        col = len(head)
        edits["%s1" % col_name(col)] = "Cancels"
    for n, r in enumerate(rows[1:], start=2):
        if r and r[0] in CANCELS:
            edits["%s%d" % (col_name(col), n)] = CANCELS[r[0]]
    uhead, urows = rows_of("units")
    uedits = {}
    for n, r in enumerate(urows[1:], start=2):
        if r and r[0] == "Frozen Body":
            d, i = uhead.index("Description"), uhead.index("Interactions")
            if r[d] not in (OLD_DESC, NEW_DESC):
                raise SystemExit("units / Frozen Body: Description moved: %r" % r[d])
            uedits["%s%d" % (col_name(d), n)] = NEW_DESC
            uedits["%s%d" % (col_name(i), n)] = "tile fire: remove_unit"
    if len(uedits) != 2 or len(edits) < 2:
        raise SystemExit("rows not found")
    with Workbook(XLSX) as wb:
        wb.set_cells("statuses", edits)
        if "Cancels" not in head:
            wb.grow_table("statuses", head + ["Cancels"],
                          "%s%d" % (col_name(col), len(rows)))
        wb.set_cells("units", uedits)
    print("statuses:", edits)
    print("units:", uedits)


if __name__ == "__main__":
    main()
