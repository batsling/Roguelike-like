#!/usr/bin/env python3
"""One-shot: Backpack Battles' Ice Armor recipe (the owner, 1 Dec 2026).

    trinkets    Snowball (Backpack Battles), Uncommon 1x1 — at the start of combat
                a random enemy gains +2 Freeze.
                Leather Armor, Uncommon 3x2 (Backpack Battles' own shape: three
                tall, two wide) — at the start of combat, +3 Temporary Shield.
                Ice Armor, Rare 3x2 — at the start of combat, +4 Temporary Shield
                and a random enemy gains +3 Freeze.
    evolutions  Ice Armor = Leather Armor + any item or trinket with "snowball",
                Consume All — the game's own recipe uses both up. The first
                evolution whose base and result are TRINKETS (docs/loot-passives.md
                §13).
    items       Snowball (Brotato) — the existing item, renamed with its game now
                that two games share the name (CLAUDE.md; `_names.py` strips the
                parenthesis, so its id, art and saves do not move), and given the
                `snowball` tag so it counts for Ice Armor too.

Both Freeze pieces fire on `game_started` (once the picked game's bodies are on
the board, which `game_selected` is not); Leather Armor's shield is on
`game_selected`, as Protective Purse's and Anchor's are.

Art: the wiki's originals (backpackbattles.wiki.gg, via
`tools/icon_research.py best`), trimmed to what is painted.

Afterwards:
    python3 tools/generate_trinket2_tres.py
    python3 tools/generate_item2_tres.py   (or whichever writes items2.0)
    python3 tools/generate_evolution_tres.py
"""

import os as _os, sys as _sys
_sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
__file__ = _os.path.join(_os.path.dirname(_os.path.dirname(_os.path.abspath(__file__))),
                         _os.path.basename(__file__))

import io
import os
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import openpyxl  # noqa: E402  (READ only — a save would drop the charts)
from PIL import Image  # noqa: E402
from _xlsx_surgery import Workbook, col_name  # noqa: E402

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

ROWS = {
    ("trinkets", "Table54"): [
        {"Name": "Snowball (Backpack Battles)", "Rarity": "Uncommon", "Size": "1x1",
         "Type": "Passive",
         "Description": "At the start of combat, a random enemy gains +2 Freeze",
         "Effect": "game_started: apply_status freeze 2 target=random",
         "Tag": "ice, snow, snowball", "Game": "Backpack Battles", "Image": "Snowball"},
        {"Name": "Leather Armor", "Rarity": "Uncommon", "Size": "3x2", "Type": "Passive",
         "Description": "At the start of combat, Gain +3 Temporary Shield",
         "Effect": "game_selected: gain_stat shields 3",
         "Tag": "armor, leather", "Game": "Backpack Battles", "Image": "LeatherArmor"},
        {"Name": "Ice Armor", "Rarity": "Rare", "Size": "3x2", "Type": "Passive",
         "Description": "At the start of combat, Gain +4 Temporary Shield and a random "
                        "enemy gains +3 Freeze",
         "Effect": "game_started: gain_stat shields 4; apply_status freeze 3 target=random",
         "Tag": "armor, ice", "Game": "Backpack Battles", "Image": "IceArmor"},
    ],
    ("evolutions", "Table59"): [
        {"Name": "Ice Armor", "Requirement 1": "Leather Armor",
         "Requirement 2": 'Any Item or Trinket with "snowball"', "Outcome": "Consume All"},
    ],
}

WIKI = "https://backpackbattles.wiki.gg/images/"
ART = [
    (WIKI + "Snowball.png", "images2.0/trinkets/Snowball.png"),
    (WIKI + "LeatherArmor.png", "images2.0/trinkets/LeatherArmor.png"),
    (WIKI + "IceArmor.png", "images2.0/trinkets/IceArmor.png"),
]


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "icon-research/1.0"})
    return urllib.request.urlopen(req, timeout=60).read()


def art():
    for url, rel in ART:
        out = os.path.join(ROOT, rel)
        im = Image.open(io.BytesIO(fetch(url))).convert("RGBA")
        box = im.split()[-1].getbbox()
        if box:
            im = im.crop(box)
        im.save(out, optimize=True)
        print("art:", rel, im.size)


def append(wb, sheet, table, rows_in):
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)[sheet].iter_rows(values_only=True))
    head = [str(h) if h is not None else "" for h in rows[0]]
    body = [r for r in rows[1:] if r and r[0]]
    have = {r[0] for r in body}
    n = len(body) + 1
    edits = {}
    for row in rows_in:
        if row["Name"] in have:
            print("= %s: %s is already there" % (sheet, row["Name"]))
            continue
        unknown = set(row) - set(head)
        if unknown:
            raise SystemExit("%s: no column %s" % (sheet, sorted(unknown)))
        n += 1
        for i, h in enumerate(head):
            if row.get(h, "") not in ("", None):
                edits["%s%d" % (col_name(i), n)] = row[h]
        print("+ %s: %s (row %d)" % (sheet, row["Name"], n))
    if edits:
        wb.set_cells(sheet, edits)
        wb.resize_table(table, "A1:%s%d" % (col_name(len(head) - 1), n))


def brotato_snowball(wb):
    rows = list(openpyxl.load_workbook(XLSX, read_only=True)["items"].iter_rows(values_only=True))
    head = [str(h) if h is not None else "" for h in rows[0]]
    for n, r in enumerate(rows[1:], start=2):
        if r[0] in ("Snowball", "Snowball (Brotato)") and r[head.index("Reference")] == "Brotato":
            tags = [t.strip() for t in str(r[head.index("tags")] or "").split(",") if t.strip()]
            if "snowball" not in tags:
                tags.append("snowball")
            wb.set_cells("items", {"A%d" % n: "Snowball (Brotato)",
                                   "%s%d" % (col_name(head.index("tags")), n): ", ".join(tags)})
            print("~ items: Snowball (Brotato), tags %s (row %d)" % (", ".join(tags), n))
            return
    raise SystemExit("items: no Brotato Snowball row")


def main():
    art()
    with Workbook(XLSX) as wb:
        for (sheet, table), rows in ROWS.items():
            append(wb, sheet, table, rows)
        brotato_snowball(wb)


if __name__ == "__main__":
    main()
