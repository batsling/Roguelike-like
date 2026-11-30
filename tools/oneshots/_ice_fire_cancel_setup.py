#!/usr/bin/env python3
"""One-shot: Fire and Ice cancel on the ground (the owner, 30 Nov 2026).

    tiles   Fire's and Ice's `Interactions`: each names the other with
            `remove_tile` — fire laid on ice (or ice on fire) melts it and leaves
            the square bare (GameLoop2.apply_tile).
            Ice's Description: a BURNING enemy that enters it loses 1 Burn instead
            of gaining Freeze, and the ice melts (GameLoop2._ground_cancels).

Through _xlsx_surgery's set_cells, each cell checked against what it says now.

Afterwards:
    python3 tools/generate_tile_tres.py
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

ICE_DESC_OLD = ("Enemies who enter this tile gain +1 Freeze and slide the way they came "
                "until something stops them or they leave the ice. A frozen body pushed "
                "onto it slides too")
ICE_DESC_NEW = ("Enemies who enter this tile gain +1 Freeze and slide the way they came "
                "until something stops them or they leave the ice. A frozen body pushed "
                "onto it slides too. A burning enemy loses 1 Burn instead and melts it; "
                "fire melts it too, leaving nothing")

WANT = {
    ("Fire", "Interactions"): (None, "tile ice: remove_tile"),
    ("Ice", "Interactions"): (None, "tile fire: remove_tile"),
    ("Ice", "Description"): (ICE_DESC_OLD, ICE_DESC_NEW),
}


def main():
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["tiles"].iter_rows(values_only=True))
    head = list(rows[0])
    edits = {}
    for (name, col), (old, new) in WANT.items():
        i = head.index(col)
        for n, r in enumerate(rows[1:], start=2):
            if r and r[0] == name:
                now = r[i] or None
                if now == new:
                    break
                if now != old:
                    raise SystemExit("tiles / %s / %s moved: %r" % (name, col, now))
                edits["%s%d" % (col_name(i), n)] = new
                break
        else:
            raise SystemExit("tiles: no %s row" % name)
    if edits:
        with Workbook(XLSX) as wb:
            wb.set_cells("tiles", edits)
    print("~ tiles", edits)


if __name__ == "__main__":
    main()
