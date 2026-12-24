#!/usr/bin/env python3
"""One-shot sheet editor: create the `keywords` sheet (docs/text-pass.md §0).

KEYWORDS (the owner, 19-20 Dec 2026): a rule that several cards write out goes
here once, and the keyword strip under a card explains it on hover
(scripts/ui/Keywords.gd). Statuses, tiles and units were keywords already, each
explained by its own sheet; this sheet holds the plain RULES that have no
content row of their own. The nine rows and their wording are the owner's.

  Name          what the chip reads, and the word a description uses
  Also Matches  other spellings a description uses, comma-separated
  Text          the hover text. {buffs} and {debuffs} are filled in from the
                status data, so the list never goes stale
  Icon          optional art under images2.0/keywords/

tools/generate_keyword_tres.py writes the sheet out to data/keywords/.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_keywords_sheet.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from _xlsx_surgery import Workbook  # noqa: E402
from _mechanics_sheet_and_abandon_hat import move_after  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

KEYWORDS = [
    ["Name", "Also Matches", "Text", "Icon"],
    ["Shield", "Shields",
     "Blocks one hit, however big. Stays until something breaks it. While you "
     "have one, 0 Health doesn't end the run.", ""],
    ["Temporary Shield", "Temporary Shields",
     "A Shield that lasts for the duration of the current game. Hits break this "
     "first.", ""],
    ["Charge", "Charges, Chargeable",
     "Some items or loot need Charges before it becomes usable. Charges can be "
     "gained for items at the end of combat or completing goals for weapons, "
     "alongside various other sources.", ""],
    ["Upgrade", "Upgraded, Upgrades",
     "+1 to a Stat on a weapon or card, for weapons or attack card it is usually "
     "+1 Stun.", ""],
    ["Buff", "Buffs", "A status that helps whoever has it: {buffs}.", ""],
    ["Debuff", "Debuffs", "A status that hurts whoever has it: {debuffs}.", ""],
    ["Unmovable", "", "Can't be moved, and neither can the bag it's in.", ""],
    ["Eternal", "",
     "Can't be destroyed, not even by a Scroll of Remove Curse.", ""],
    ["Ethereal", "", "Goes away on its own after 3 games, win or lose.", ""],
]


def main():
    with Workbook(XLSX) as wb:
        wb.add_sheet("keywords")
        wb.write_grid("keywords", KEYWORDS)
        move_after(wb, "keywords", "mechanics")
    print("keywords: created with %d rows" % (len(KEYWORDS) - 1))


if __name__ == "__main__":
    main()
