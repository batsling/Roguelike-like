#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 2 (docs/text-pass.md).

Tiles and units, shortened, approved by the owner 20 Dec 2026. Each hover already
adds its own lines ("Health 1.", "Meeting Fire puts this out."), so sentences
saying the same again were cut. Ice and Glass are in the owner's own words. The
Frozen Body says it works like a Poop and has Health, and that its push slides
as far as it can: the owner changed that rule in the same pass (it was up to 3
squares, GameLoop2.push_frozen), so the Freeze status's prose follows it.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_tiles_units.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

# sheet -> (column header, row name) -> new text
NEW = {
    "tiles": {
        ("Description", "Fire"):
            "Apply +1 Burn to enemies who enter or start their turn here",
        ("Description", "Web"):
            "Apply +1 Stun to enemies who enter or start their turn here",
        ("Description", "Ice"):
            "Anything that enters this tile gains +1 Freeze and slides the way it "
            "came until something stops it or it leaves the ice. A burning enemy "
            "loses 1 Burn instead and melts it.",
        ("Description", "Glass"):
            "Apply +1 Bleed to enemies who enter or attack from this tile.",
    },
    "units": {
        ("Description", "Frozen Body"):
            "A beaten enemy, frozen where it stood. Like a Poop, it blocks the lane "
            "and has Health, but only enemies can damage it. You can push it once, "
            "for free: it slides in any direction until something stops it.",
        ("Description", "Poop"):
            "Blocks the lane. You and enemies can both damage it. May drop loot or "
            "spawn a fly.",
        ("Description", "Golden Poop"):
            "Blocks the lane. You and enemies can both damage it. May drop gold or a "
            "Counterfeit Penny.",
        ("Description", "Rainbow Poop"):
            "Blocks the lane. You and enemies can both damage it. Heals you when "
            "destroyed.",
        ("Description", "Landmine"):
            "Explodes when an enemy steps on it or it takes damage, and triggers your "
            "bomb effects.",
    },
}

# The Freeze status's prose names the old push distance.
FREEZE_OLD = "you can push it once, up to 3 squares, in any direction"
FREEZE_NEW = "you can push it once, sliding it in any direction until something stops it"


def main():
    with Workbook(XLSX) as wb:
        for sheet, rows in NEW.items():
            grid = wb.read_grid(sheet)
            header = grid[0]
            edits = {}
            for (column, name), text in rows.items():
                c = header.index(column)
                r = next(i for i, row in enumerate(grid) if row and row[0] == name)
                print("%s / %s:\n   %s\n-> %s" % (sheet, name, grid[r][c], text))
                edits["%s%d" % (col_name(c), r + 1)] = text
            wb.replace_cells(sheet, edits)
        grid = wb.read_grid("statuses")
        header = grid[0]
        c = header.index("On Enemy")
        r = next(i for i, row in enumerate(grid) if row and row[0] == "Freeze")
        old = grid[r][c]
        if FREEZE_OLD not in old:
            raise SystemExit("statuses / Freeze: the push wording moved: %r" % old)
        wb.replace_cells("statuses", {"%s%d" % (col_name(c), r + 1):
                                      old.replace(FREEZE_OLD, FREEZE_NEW)})
        print("statuses / Freeze / On Enemy: push wording updated")


if __name__ == "__main__":
    main()
