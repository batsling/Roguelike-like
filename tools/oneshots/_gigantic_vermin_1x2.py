#!/usr/bin/env python3
"""One-shot: the Gigantic Vermin is two squares wide and one high (the owner,
29 Nov 2026).

    enemies    Gigantic Vermin's Size 2x2 -> 1x2 (rows-first: one tall, two wide)
    art        images2.0/enemies/GiganticVermin.png cropped to its drawing and
               padded out to exactly 2:1, so it fills a 1x2 footprint rather
               than standing in the middle of a square with empty sky above it

Through _xlsx_surgery's set_cells, the cell checked against what it says now.

Afterwards:
    python3 tools/generate_goal_enemy_tres.py
"""

import os as _os, sys as _sys
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
__file__ = _os.path.join(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))),
                         _os.path.basename(__file__))

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import openpyxl  # noqa: E402  (READ only — a save would drop the charts)
from PIL import Image  # noqa: E402
from _xlsx_surgery import Workbook, col_name  # noqa: E402

TOOLS = os.path.dirname(os.path.abspath(__file__))
XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")
ART = os.path.join(os.path.dirname(TOOLS), "images2.0", "enemies", "GiganticVermin.png")


def sheet():
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["enemies"].iter_rows(values_only=True))
    size = list(rows[0]).index("Size")
    for n, r in enumerate(rows[1:], start=2):
        if r and r[0] == "Gigantic Vermin":
            if r[size] == "1x2":
                print("= enemies: already 1x2")
                return
            if r[size] != "2x2":
                raise SystemExit("enemies / Gigantic Vermin: Size is %r, not 2x2" % r[size])
            with Workbook(XLSX) as wb:
                wb.set_cells("enemies", {"%s%d" % (col_name(size), n): "1x2"})
            print("~ enemies: Gigantic Vermin 2x2 -> 1x2")
            return
    raise SystemExit("enemies: no Gigantic Vermin row")


def art():
    im = Image.open(ART).convert("RGBA")
    if abs(im.width - 2 * im.height) <= 1:
        print("= art: already 2:1 (%dx%d)" % im.size)
        return
    body = im.crop(im.getbbox())
    w = max(body.width, 2 * body.height)
    h = w // 2
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out.alpha_composite(body, ((w - body.width) // 2, (h - body.height) // 2))
    out.save(ART, optimize=True)
    print("~ art: %dx%d -> %dx%d" % (im.width, im.height, w, h))


if __name__ == "__main__":
    sheet()
    art()
