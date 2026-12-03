#!/usr/bin/env python3
"""Generate Godot EvolutionData .tres from the `evolutions` sheet of
tools/Roguelikes.xlsx into data/evolutions2.0/ (docs/loot-passives.md §13).

  evolutions: Name | Requirement 1 | Requirement 2 | Outcome

  Name           the weapon it makes (a row of `weapons`) — or a row of
                 `trinkets` (Ice Armor; the owner, 1 Dec 2026)
  Requirement 1  the weapon that evolves (a row of `weapons`, or of `trinkets`:
                 Leather Armor); it always turns
                 — or `Any Item or Loot with "<tag>"`: ANY piece carrying the
                 tag turns into Name, whichever game it is from (Soul Eater:
                 either Garlic; the owner, 29 Nov 2026)
  Requirement 2  Any [N] Item(s) or Trinket(s) with "<tag>" (or `... Item(s)
                 or Loot with ...`: the same, any kind of loot counting)
                 — or the NAME of one item or trinket (Thunder Loop's
                 `Duplicator`), checked against `items` and `trinkets`
  Outcome        Consume All  — the N tagged things are used up
                 Consume None — they are kept

Both names are checked against the `weapons` sheet, then `trinkets`, so a typo
is a refusal here rather than an Evolve button that never lights. A name both
sheets carry is read as the weapon.

  python3 tools/generate_evolution_tres.py            # regenerate
  python3 tools/generate_evolution_tres.py --list     # print, write nothing
"""

import argparse
import os
import re
import sys

import openpyxl

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import item_dsl as items  # noqa: E402
from generate_weapon_tres import slugify, rows, _clean  # noqa: E402

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)
XLSX_PATH = os.environ.get(
    "EVOLUTIONS_XLSX", os.path.join(PROJECT_ROOT, "tools", "Roguelikes.xlsx"))
OUT_DIR = os.path.join(PROJECT_ROOT, "data", "evolutions2.0")

NEED_RE = re.compile(
    r'^any\s+(?:(\d+)\s+)?items?\s+or\s+(?:trinkets?|loot)\s+with\s+["“”]([^"“”]+)["“”]$',
    re.I)
# Requirement 1 as a tag rather than a weapon: any one piece carrying it.
BASE_RE = re.compile(r'^any\s+items?\s+or\s+loot\s+with\s+["“”]([^"“”]+)["“”]$', re.I)
OUTCOMES = {"consume all": True, "consume none": False}


def parse_need(name, need, things):
    """(count, tag, need_id) for Requirement 2: a tag phrase, or one thing by name."""
    m = NEED_RE.match(need)
    if m:
        return int(m.group(1) or 1), m.group(2).strip().lower(), ""
    if slugify(need) in things:
        return 1, "", slugify(need)
    raise ValueError('evolution %r: Requirement 2 %r is not `Any [N] Item(s) or '
                     'Trinket(s) with "<tag>"`, nor the name of a row of `items` '
                     'or `trinkets`' % (name, need))


def _kind(name, label, wid, raw, weapons, trinkets):
    """"weapon" or "trinket": which sheet names `wid` (weapons first)."""
    if wid in weapons:
        return "weapon"
    if wid in trinkets:
        return "trinket"
    raise ValueError("evolution %r: %s %r is not a row of `weapons` or `trinkets`"
                     % (name, label, raw))


def evolution_tres(row, weapons, things=frozenset(), trinkets=frozenset()) -> tuple:
    name = str(row["Name"]).strip()
    result = slugify(name)
    base_name = _clean(row.get("Requirement 1"))
    tagged = BASE_RE.match(base_name)
    base_tag = tagged.group(1).strip().lower() if tagged else ""
    base = "" if tagged else slugify(base_name)
    result_type = _kind(name, "Name", result, name, weapons, trinkets)
    base_type = "weapon" if tagged \
        else _kind(name, "Requirement 1", base, base_name, weapons, trinkets)
    need = _clean(row.get("Requirement 2"))
    count, tag, need_id = parse_need(name, need, things)
    outcome = (_clean(row.get("Outcome")) or "").lower()
    if outcome not in OUTCOMES:
        raise ValueError("evolution %r: Outcome %r is not Consume All or Consume None"
                         % (name, row.get("Outcome")))
    lines = [
        '[gd_resource type="Resource" script_class="EvolutionData" load_steps=2 '
        'format=3 uid="uid://evolution2_%s"]' % result,
        "",
        '[ext_resource type="Script" '
        'path="res://scripts/resources/EvolutionData.gd" id="1_evolution"]',
        "",
        "[resource]",
        'script = ExtResource("1_evolution")',
        'id = &"%s"' % result,
        'result = &"%s"' % result,
        'result_type = "%s"' % result_type,
        'base = &"%s"' % base,
        'base_type = "%s"' % base_type,
        'base_tag = "%s"' % items.gd_str(base_tag),
        "need_count = %d" % count,
        'need_tag = "%s"' % items.gd_str(tag),
        'need_id = &"%s"' % need_id,
        "consumes = %s" % ("true" if OUTCOMES[outcome] else "false"),
    ]
    return result, "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", action="store_true", help="print, do not write")
    args = ap.parse_args()

    wb = openpyxl.load_workbook(XLSX_PATH, data_only=True)
    weapons = {slugify(r["Name"]) for r in rows(wb["weapons"])}
    trinkets = {slugify(r["Name"]) for r in rows(wb["trinkets"])}
    things = {slugify(r["Name"]) for r in rows(wb["items"])} | trinkets
    os.makedirs(OUT_DIR, exist_ok=True)
    written = []
    for row in rows(wb["evolutions"]):
        eid, text = evolution_tres(row, weapons, things, trinkets)
        if args.list:
            print("=== %s ===\n%s" % (eid, text))
            continue
        with open(os.path.join(OUT_DIR, eid + ".tres"), "w", encoding="utf-8") as f:
            f.write(text)
        written.append(eid)
    if not args.list:
        print("Wrote %d evolution .tres to %s" % (len(written), OUT_DIR))
        for e in written:
            print("  -", e)


if __name__ == "__main__":
    main()
