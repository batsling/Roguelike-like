#!/usr/bin/env python3
"""One-shot: the `devilish` tag goes, and the Dark Room's chest draws from the
Devil Room's item pool instead (the owner, 27 Dec 2026).

  items      ~ `devilish` off The Book of Belial, The Mark and Whore of Babylon
  locations  ~ Dark Room: `gain_chest small devil_room`; its +20% lean towards
               devilish things goes too, with nothing left to lean towards

After it: generate_item2_tres.py and generate_location_tres.py. Running it twice
changes nothing.

    python3 tools/oneshots/_devilish_tag_to_devil_room_pool.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")


def main():
    with Workbook(XLSX) as wb:
        grid = wb.read_grid("items")
        t = grid[0].index("tags")
        for r in grid[1:]:
            tags = [x.strip() for x in str(r[t] or "").split(",") if x.strip()]
            if "devilish" in tags:
                r[t] = ", ".join(x for x in tags if x != "devilish")
                print("~ items: %s" % r[0])
        wb.write_grid("items", grid)

        grid = wb.read_grid("locations")
        head = grid[0]
        for r in grid[1:]:
            if r[0] == "Dark Room":
                for col, old, new in (("Description", "Devilish Small Chest", "Devil Room Small Chest"),
                                      ("Effect", "small devilish", "small devil_room")):
                    i = head.index(col)
                    r[i] = str(r[i]).replace(old, new)
                r[head.index("Tag Type")] = ""
                r[head.index("Tag % Up")] = ""
                print("~ locations: Dark Room")
        wb.write_grid("locations", grid)


if __name__ == "__main__":
    main()
