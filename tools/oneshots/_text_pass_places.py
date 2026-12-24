#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 6, locations and mechanics
(docs/text-pass.md). Approved by the owner 21 Dec 2026.

A location's line marks its parts GOOD and BAD ("the enemies spawning are red
while the tile effects are green"): [good]...[/good] and [bad]...[/bad], drawn
green and red by LocationData.rich_description. The Void has neither: a rift is a
different choice, not a better or worse one. Dark Room's and The Chest's trades
are a button usable up to 4 times while there, not an arrival, and now say so.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_places.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

EDITS = {
    "locations": {
        "Burning Basement": "When you arrive: [bad]spawn 1 random fire enemy[/bad] and [good]2 Fire tiles[/good]",
        "Dross": "When you arrive: place [good]2 random Poops[/good] (80% chance each is a normal Poop)",
        "The Hive": "When you arrive: [bad]spawn 2 random bug enemies[/bad]",
        "Caves": "When you arrive: [bad]spawn 2 random spider enemies[/bad] and [good]3 Web tiles[/good]",
        "Dark Room": "[bad]Damage taken here is doubled[/bad]. Up to 4 times while here: [bad]lose 2 Max Health[/bad] for [good]+1 Devilish Small Chest[/good]",
        "The Chest": "[bad]Damage taken here is doubled[/bad]. Up to 4 times while here: [bad]spend a Key[/bad] for [good]+1 Small Chest[/good]",
        "The Moon": "When you arrive: [bad]spawn 1 random alien enemy[/bad]. [good]Push is tripled here[/good]",
        "The Void": "1 game in each offering is a random Game Rift",
    },
    "mechanics": {
        "Hunger": "Start with 3 Hunger (max 5). Each game you finish costs 1; a potion or food gives +1. At 0, finishing a game or losing a run costs 2 Health",
        "Unidentified Equipment": "Upgradeable weapons and cards roll -2 to +2 when found, unknown until first used. A minus is Cursed: stuck in place until the curse is lifted",
        "Devil and Angel Deals": "After a game no enemy took Health in, a Devil or Angel Room may open: 1%, +35% if the floor's boss fell that game, +99% if no enemy dealt damage until then. Less right after a door opens, and never on the first game",
    },
}


def main():
    with Workbook(XLSX) as wb:
        for sheet, rows in EDITS.items():
            grid = wb.read_grid(sheet)
            c = grid[0].index("Description")
            edits = {}
            for name, text in rows.items():
                r = next(i for i, row in enumerate(grid) if row and row[0] == name)
                edits["%s%d" % (col_name(c), r + 1)] = text
            print("%s: %d" % (sheet, wb.replace_cells(sheet, edits)))


if __name__ == "__main__":
    main()
