#!/usr/bin/env python3
"""One-shot: a frozen body's one push slides it up to 3 squares (the owner, 30 Nov
2026: "Push 3, meaning it goes up to 3 tiles"), and the sheet's wording says so.

    units      Frozen Body's Description
    statuses   Freeze's On Enemy prose

The rule is GameLoop2.FROZEN_PUSH_TILES. Through _xlsx_surgery's set_cells, each
cell checked against what it says now.

Afterwards:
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

EDITS = [
    ("units", "Frozen Body", "Description",
     "You can push it once, for free, in any direction. Fire melts it",
     "You can push it once, for free: it slides up to 3 squares in any direction. "
     "Fire melts it"),
    ("statuses", "Freeze", "On Enemy",
     "and you can push it once in any direction",
     "and you can push it once, up to 3 squares, in any direction"),
]


def main():
    wb_r = openpyxl.load_workbook(XLSX, read_only=True)
    plan = {}
    for sheet, name, col, old, new in EDITS:
        rows = list(wb_r[sheet].iter_rows(values_only=True))
        i = list(rows[0]).index(col)
        for n, r in enumerate(rows[1:], start=2):
            if r and r[0] == name:
                text = str(r[i])
                if new in text:
                    print("= %s / %s: already says so" % (sheet, name))
                    break
                if old not in text:
                    raise SystemExit("%s / %s / %s moved: %r" % (sheet, name, col, text))
                plan.setdefault(sheet, {})["%s%d" % (col_name(i), n)] = text.replace(old, new)
                break
        else:
            raise SystemExit("%s: no %s row" % (sheet, name))
    with Workbook(XLSX) as wb:
        for sheet, edits in plan.items():
            wb.set_cells(sheet, edits)
            print("~", sheet, edits)


if __name__ == "__main__":
    main()
