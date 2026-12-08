#!/usr/bin/env python3
"""One-shot: Bleed STUNS instead of damaging (the owner, 6 Dec 2026: "let's have
it not kill, but stun 1").

    statuses   Bleed's `Combat` prose and `Enemy Combat Effect`:
                 50% chance to take 1 Damage when attacking / recoil +1 chance=50
               -> 50% chance to be Stunned 1 when attacking / recoil_stun +1 chance=50

Nearly every enemy has 1 Health, so each Bleed was a coin flip to die on its next
attack. Each is now a coin flip to lose its next turn (`recoil_stun`, a new
combat field: GameLoop2._pay_recoil). Still one roll per stack, and a stack still
wears off per attack. The goal bonus (+chests if you didn't heal) is untouched.

Through _xlsx_surgery's set_cells; a second run changes nothing.

Afterwards:
    python3 tools/generate_status_tres.py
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

WANT = {
    "Combat": "50% chance to be Stunned 1 when attacking",
    "Enemy Combat Effect": "recoil_stun +1 chance=50",
}


def main():
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["statuses"].iter_rows(values_only=True))
    head = [str(h) if h is not None else "" for h in rows[0]]
    edits = {}
    for i, r in enumerate(rows[1:]):
        if r and r[0] == "Bleed":
            for col, val in WANT.items():
                j = head.index(col)
                if r[j] != val:
                    edits["%s%d" % (col_name(j), i + 2)] = val
    if not edits:
        print("= statuses: Bleed already stuns")
        return
    with Workbook(XLSX) as wb:
        wb.set_cells("statuses", edits)
    for ref, v in sorted(edits.items()):
        print("  %s = %r" % (ref, v))


if __name__ == "__main__":
    main()
