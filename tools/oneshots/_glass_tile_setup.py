#!/usr/bin/env python3
"""One-shot: the GLASS tile (Mewgenics; the owner, 6 Dec 2026: "enemies that walk
through or attack on it should get 1 bleed").

    tiles   a Glass row:
              Effect  enemy_enters: apply_status bleed 1;
                      enemy_attacks: apply_status bleed 1
              Decay   3 Games, as Fire
              Draw    blank — a strip over the body, as Fire ("above the enemy
                      image similar to fire"), standing on the square's bottom edge
    art     images2.0/tiles/Glass.png — Mewgenics' Glass Tile Icon. The wiki's
            original is an SVG (104.69 x 55.94, `TILE Glass Tile Icon.svg`), which
            icon_research.py cannot rasterise; it was drawn by headless Chromium at
            512 px across (transparent, no margin) and that PNG is copied here.

`enemy_attacks` is new in the tile vocabulary (tools/generate_tile_tres.py): it
fires for a body standing on the cell that swung (GameLoop2._fire_attack_cells),
AFTER the swing's own Bleed has been rolled and worn, so a body fighting on glass
carries one stack into each swing.

The research (the 11 glass tiles from other games compared on the board, and why
Mewgenics' won) is in the session that added it; the originals are kept in
.research_work/icons/ (gitignored) as mewgenics--TILE_Glass_Tile_Icon.{svg,png}.

Through _xlsx_surgery's set_cells; refuses to add a row that is there.

Afterwards:
    python3 tools/generate_tile_tres.py
    godot --headless --editor --quit        # import the new PNG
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
ORIGINAL = os.path.join(ROOT, ".research_work", "icons", "mewgenics--TILE_Glass_Tile_Icon.png")
ART = os.path.join(ROOT, "images2.0", "tiles", "Glass.png")

GLASS = {
    "Name": "Glass",
    "Description": "Apply +1 Bleed to enemies who enter this tile or attack while "
                   "standing on it",
    "Effect": "enemy_enters: apply_status bleed 1; enemy_attacks: apply_status bleed 1",
    "Decay": "3 Games",
    "Img": "Glass",
}


def sheet():
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["tiles"].iter_rows(values_only=True))
    head = [str(h) if h is not None else "" for h in rows[0]]
    body = [r for r in rows[1:] if r and r[0]]
    if any(r[0] == "Glass" for r in body):
        print("= tiles: Glass is already there")
        return
    n = len(body) + 2
    edits = {}
    for i, h in enumerate(head):
        if GLASS.get(h, "") != "":
            edits["%s%d" % (col_name(i), n)] = GLASS[h]
    with Workbook(XLSX) as wb:
        wb.set_cells("tiles", edits)
        wb.grow_table("tiles", head, "%s%d" % (col_name(len(head) - 1), n))
    print("+ tiles: Glass (row %d)" % n)


def art():
    im = Image.open(ORIGINAL).convert("RGBA")
    box = im.split()[-1].getbbox()
    if box is None:
        raise SystemExit("the render is empty")
    # No transparent margin: the board stands the art's own bottom edge on the
    # square's, so padding under it would float it.
    im = im.crop(box)
    im.save(ART, optimize=True)
    print("wrote", os.path.relpath(ART, ROOT), im.size)


if __name__ == "__main__":
    sheet()
    art()
