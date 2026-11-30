#!/usr/bin/env python3
"""One-shot: the ICE tile (the owner, 30 Nov 2026), a second way to freeze.

    tiles   a new `Draw` column — blank (a strip across the bottom of the square,
            over the body: Fire, Web) or `Floor` (the whole square, UNDER the body,
            as Crypt of the NecroDancer draws its floors) — and an Ice row:
              Effect  enemy_enters: apply_status freeze 1; slide
              Decay   3 Games, as Fire
              Draw    Floor
    art     images2.0/tiles/Ice.png — Crypt of the NecroDancer's floor ice, the
            wiki's original (`icon_research.py best`: Floor_ice.png, 48 px), which
            is its 24 px tile at 2x; stored at its native 24 px, one texel per art
            pixel, so the board can draw it at a whole multiple of the square.

`slide` is new in the tile vocabulary (tools/generate_tile_tres.py): a body that
enters the square carries on the way it came until something blocks it or it is
off the ice (GameLoop2._move_entry). A frozen body pushed onto ice slides too.

Through _xlsx_surgery's set_cells; refuses to add a row that is there.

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
from PIL import Image  # noqa: E402
from _xlsx_surgery import Workbook, col_name  # noqa: E402

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")
ORIGINAL = os.path.join(ROOT, ".research_work", "icons", "crypt-of-the-necrodancer--Floor_ice.png")
ART = os.path.join(ROOT, "images2.0", "tiles", "Ice.png")

ICE = {
    "Name": "Ice",
    "Description": "Enemies who enter this tile gain +1 Freeze and slide the way they "
                   "came until something stops them or they leave the ice. A frozen "
                   "body pushed onto it slides too",
    "Effect": "enemy_enters: apply_status freeze 1; slide",
    "Decay": "3 Games",
    "Img": "Ice",
    "Draw": "Floor",
}


def sheet():
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["tiles"].iter_rows(values_only=True))
    head = [str(h) if h is not None else "" for h in rows[0]]
    body = [r for r in rows[1:] if r and r[0]]
    edits = {}
    if "Draw" not in head:
        edits["%s1" % col_name(len(head))] = "Draw"
        head = head + ["Draw"]
    if any(r[0] == "Ice" for r in body):
        print("= tiles: Ice is already there")
    else:
        n = len(body) + 2
        for i, h in enumerate(head):
            if ICE.get(h, "") != "":
                edits["%s%d" % (col_name(i), n)] = ICE[h]
        print("+ tiles: Ice (row %d)" % n)
    if not edits:
        return
    last = len(body) + (1 if "Ice" not in [r[0] for r in body] else 0) + 1
    with Workbook(XLSX) as wb:
        wb.set_cells("tiles", edits)
        wb.grow_table("tiles", head, "%s%d" % (col_name(len(head) - 1), last))


def art():
    im = Image.open(ORIGINAL).convert("RGBA")
    if im.size != (48, 48):
        raise SystemExit("expected the 48 px original, got %s" % (im.size,))
    # Every art pixel is a 2x2 block in the original: take one texel of each.
    native = im.resize((24, 24), Image.NEAREST)
    if native.resize((48, 48), Image.NEAREST).tobytes() != im.tobytes():
        raise SystemExit("the original is not an exact 2x of a 24 px tile")
    native.save(ART, optimize=True)
    print("wrote", os.path.relpath(ART, ROOT), native.size)


if __name__ == "__main__":
    sheet()
    art()
