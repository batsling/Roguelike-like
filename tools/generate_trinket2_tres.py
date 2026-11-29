#!/usr/bin/env python3
"""Generate Godot TrinketData .tres from the `trinkets` sheet of
tools/Roguelikes.xlsx into data/trinkets2.0/.

Trinkets are the SIXTH loot kind (docs/loot-passives.md): pieces that sit in the
pack and work from there rather than being spent.

  trinkets: Name | Rarity | Size | Type | Description | Effect | Tag | Game | Image

`Type` is `Passive` or `Charged` — shown on the piece as a chip, so the
Description says what it does and not what kind of thing it is. A Charged
trinket is one whose Effect counts CHARGES (`charges=N`, the foods), and the
generator refuses a Type that disagrees with its Effect.

`Effect` is authored in the RELIC grammar (docs/games-first-redesign.md §8.1) and
compiled by item_dsl.parse_loot_passive, the one implementation shared
with passive cards — so `gold_gained: 25% chance gain_hp 1` means exactly what it
means on a relic. A blank Effect raises: a trinket's whole pitch is the line on
it, and one that compiles to nothing is an authoring hole, not a design.

`Size` is "HxW" — ROWS FIRST, unturned — as the enemies and bags sheets write a
footprint, and as the art is painted: Broccoli's "2x1" is two tall and one wide,
and so is its picture. The foods are 2x1 and 1x2, and the pack places any
rectangle (docs/loot-passives.md §10). The .tres keeps `size` as Vector2i(columns,
rows), so only this parse knows the sheet's order.

  python3 tools/generate_trinket2_tres.py            # regenerate every trinket
  python3 tools/generate_trinket2_tres.py --list     # print, write nothing
"""

import argparse
import os as _os_names, sys as _sys_names
_sys_names.path.insert(0, _os_names.path.dirname(_os_names.path.abspath(__file__)))
import _names  # noqa: E402
import os
import re
import sys

import openpyxl

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import item_dsl as items  # noqa: E402

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)
XLSX_PATH = os.environ.get(
    "TRINKETS_XLSX", os.path.join(PROJECT_ROOT, "tools", "Roguelikes.xlsx"))
OUT_DIR = os.path.join(PROJECT_ROOT, "data", "trinkets2.0")
IMG_DIR = os.path.join(PROJECT_ROOT, "images2.0", "trinkets")

SIZE_RE = re.compile(r"^\s*(\d+)\s*[xX×]\s*(\d+)\s*$")


def slugify(name: str) -> str:
    # A name two games share carries its game (tools/_names.py); the id does not.
    name = _names.strip_game(name)
    s = str(name).strip().lower().replace("'", "")
    s = re.sub(r"[^a-z0-9]+", "_", s)
    return s.strip("_")


def _clean(v):
    s = ("" if v is None else str(v)).strip()
    return "" if s.upper() in ("", "N/A", "NONE") else s


def parse_size(raw, name):
    text = _clean(raw) or "1x1"
    m = SIZE_RE.match(text)
    if not m:
        raise ValueError("trinket %r: Size %r is not HxW" % (name, text))
    h, w = int(m.group(1)), int(m.group(2))
    if w < 1 or h < 1:
        raise ValueError("trinket %r: Size %r has an empty side" % (name, text))
    return w, h


def trinket_tres(row) -> tuple:
    name = str(row["Name"]).strip()
    tid = slugify(name)
    rarity = _clean(row.get("Rarity")) or "Common"
    description = _clean(row.get("Description"))
    effect = _clean(row.get("Effect"))
    if not effect:
        raise ValueError("trinket %r has no Effect authored" % name)
    passive = items.parse_loot_passive(name, effect)
    loot_type = _clean(row.get("Type")) or "Passive"
    charged = any(t.get("charges") for t in passive["triggers"])
    if loot_type not in ("Passive", "Charged"):
        raise ValueError("trinket %r: Type %r is not Passive or Charged" % (name, loot_type))
    if charged != (loot_type == "Charged"):
        raise ValueError("trinket %r: Type is %s but its Effect %s count charges=N"
                         % (name, loot_type, "does" if charged else "does not"))
    w, h = parse_size(row.get("Size"), name)
    file = _clean(row.get("Image"))
    if file and not os.path.exists(os.path.join(IMG_DIR, file + ".png")):
        raise ValueError("trinket %r: no art at images2.0/trinkets/%s.png" % (name, file))
    tags = [t.strip() for t in _clean(row.get("Tag")).split(",") if t.strip()]

    gd = items.gd_value
    lines = [
        '[gd_resource type="Resource" script_class="TrinketData" load_steps=2 '
        'format=3 uid="uid://trinket2_%s"]' % tid,
        "",
        '[ext_resource type="Script" '
        'path="res://scripts/resources/TrinketData.gd" id="1_trinket"]',
        "",
        "[resource]",
        'script = ExtResource("1_trinket")',
        'id = &"%s"' % tid,
        'display_name = "%s"' % items.gd_str(name),
        'rarity = "%s"' % items.gd_str(rarity),
        "size = Vector2i(%d, %d)" % (w, h),
        'description = "%s"' % items.gd_str(description),
        'source_game = "%s"' % items.gd_str(_clean(row.get("Game"))),
        "tags = %s" % items.packed(tags),
        'file = "%s"' % items.gd_str(file),
        'loot_type = "%s"' % items.gd_str(loot_type),
        "triggers = %s" % gd(passive["triggers"]),
        "stat_bonuses = %s" % gd(passive["stat_bonuses"]),
        "status_bonuses = %s" % gd(passive["status_bonuses"]),
    ]
    if passive["copy_neighbour"]:
        lines.append('copy_neighbour = "%s"' % passive["copy_neighbour"])
    if passive["weapon_area"]:
        raise ValueError("trinket %r: weapon_area is a card's rule (Seeking Edge)" % name)
    if passive["gold_debt"]:
        raise ValueError("trinket %r: gold_debt is a card's rule (Credit Card) — "
                         "TrinketData has no field for it" % name)
    if passive["bank_shields"]:
        lines.append("bank_shields = true")
    if passive["echo_first_loot"]:
        lines.append("echo_first_loot = %d" % passive["echo_first_loot"])
    if passive["weapon_stun"]:
        lines.append("weapon_stun = %s" % gd(passive["weapon_stun"]))
    if passive["weapon_retrigger"]:
        lines.append("weapon_retrigger = %s" % gd(passive["weapon_retrigger"]))
    if passive["harmless_statuses"]:
        lines.append("harmless_statuses = %s" % items.packed(passive["harmless_statuses"]))
    return tid, "\n".join(lines) + "\n"


def rows(sheet):
    headers = [str(c.value).strip() if c.value is not None else "" for c in sheet[1]]
    for r in sheet.iter_rows(min_row=2, values_only=True):
        if not r or r[0] is None:
            continue
        yield dict(zip(headers, r))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", action="store_true", help="print, do not write")
    args = ap.parse_args()

    wb = openpyxl.load_workbook(XLSX_PATH, data_only=True)
    os.makedirs(OUT_DIR, exist_ok=True)
    written = []
    for row in rows(wb["trinkets"]):
        tid, text = trinket_tres(row)
        if args.list:
            print("=== %s ===\n%s" % (tid, text))
            continue
        with open(os.path.join(OUT_DIR, tid + ".tres"), "w", encoding="utf-8") as f:
            f.write(text)
        written.append(tid)
    if not args.list:
        print("Wrote %d trinket .tres to %s" % (len(written), OUT_DIR))
        for t in written:
            print("  -", t)


if __name__ == "__main__":
    main()
