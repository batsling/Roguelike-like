#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 4, the HARVEST keyword
(docs/text-pass.md).

The five foods that charge on a defeated enemy (Backpack Battles' food) read
"Harvest N: <what it pays>", and the `keywords` sheet explains Harvest once.
Approved by the owner 21 Dec 2026 ("make the new food ability something called
harvest, and have that on the loot that use it"). Food itself is not a keyword:
Bag Lunch is food that never charges. The card shows the tag as plain text.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_harvest.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

NEW = {
    "Broccoli": "Harvest 6: Gain +2 Luck",
    "Carrot": "Harvest 3: lose 1 random Debuff",
    "Cheese": "Harvest 4: Gain +5 Empty Max Health and +1 random Buff",
    "Cupcake": "Harvest 6: Gain +5 Health and +1 of the Buff you have most of",
    "Garlic (Backpack Battles)": "Harvest 4: Gain +3 Temporary Shield",
}

HARVEST = ["Harvest", "",
           "Gains +1 Charge for every enemy you defeat. At N Charges it pays, then "
           "starts again. Each different Food touching it needs 1 fewer Charge.", ""]


def main():
    with Workbook(XLSX) as wb:
        grid = wb.read_grid("trinkets")
        c = grid[0].index("Description")
        edits = {}
        for name, text in NEW.items():
            r = next(i for i, row in enumerate(grid) if row and row[0] == name)
            edits["%s%d" % (col_name(c), r + 1)] = text
        print("trinkets: %d cells changed" % wb.replace_cells("trinkets", edits))
        kw = wb.read_grid("keywords")
        if not any(row and row[0] == "Harvest" for row in kw):
            wb.write_grid("keywords", kw + [HARVEST])
            print("keywords: Harvest added")


if __name__ == "__main__":
    main()
