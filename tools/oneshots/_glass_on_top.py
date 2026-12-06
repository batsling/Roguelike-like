#!/usr/bin/env python3
"""One-shot: Glass lies ON TOP of the ground (the owner, 6 Dec 2026: "it should
work on top of both ice and fire").

    tiles   a new `Layer` column — blank (the ground: Fire, Web and Ice, which
            replace or cancel each other as before) or `Top` (a tile that lies over
            whatever the ground is and leaves it there, both biting:
            GameLoop2.tiles_top) — with Glass `Top`, and Glass's Description
            saying so.

Through _xlsx_surgery's set_cells + grow_table; a second run changes nothing.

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

DESCRIPTION = ("Apply +1 Bleed to enemies who enter this tile or attack while "
               "standing on it. Lies on top of Fire, Ice and Web, and both work")


def main():
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["tiles"].iter_rows(values_only=True))
    head = [str(h) if h is not None else "" for h in rows[0]]
    body = [r for r in rows[1:] if r and r[0]]
    edits = {}
    if "Layer" not in head:
        edits["%s1" % col_name(len(head))] = "Layer"
        head = head + ["Layer"]
    layer = head.index("Layer")
    desc = head.index("Description")
    for i, r in enumerate(body):
        if r[0] != "Glass":
            continue
        n = i + 2
        cur = r[layer] if layer < len(r) else None
        if cur != "Top":
            edits["%s%d" % (col_name(layer), n)] = "Top"
        if r[desc] != DESCRIPTION:
            edits["%s%d" % (col_name(desc), n)] = DESCRIPTION
    if not edits:
        print("= tiles: nothing to change")
        return
    with Workbook(XLSX) as wb:
        wb.set_cells("tiles", edits)
        wb.grow_table("tiles", head, "%s%d" % (col_name(len(head) - 1), len(body) + 1))
    for ref, v in sorted(edits.items()):
        print("  %s = %r" % (ref, v))


if __name__ == "__main__":
    main()
