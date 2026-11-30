#!/usr/bin/env python3
"""One-shot: Ice lasts until something removes it (the owner, 30 Nov 2026: "ice
tiles have an unlimited lifetime until something gets rid of it").

    tiles   Ice's Decay: 3 Games -> Until Removed (generate_tile_tres.parse_decay:
            no clock at all). Fire on it, or a burning body crossing it, still
            melts it.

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


def main():
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["tiles"].iter_rows(values_only=True))
    i = list(rows[0]).index("Decay")
    for n, r in enumerate(rows[1:], start=2):
        if r and r[0] == "Ice":
            if r[i] == "Until Removed":
                print("= tiles: Ice already lasts until removed")
                return
            if r[i] != "3 Games":
                raise SystemExit("tiles / Ice / Decay moved: %r" % r[i])
            with Workbook(XLSX) as wb:
                wb.set_cells("tiles", {"%s%d" % (col_name(i), n): "Until Removed"})
            print("~ tiles: Ice Decay 3 Games -> Until Removed")
            return
    raise SystemExit("tiles: no Ice row")


if __name__ == "__main__":
    main()
