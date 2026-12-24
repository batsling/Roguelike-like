#!/usr/bin/env python3
"""
Generate Godot KeywordData .tres from the `keywords` sheet of
tools/Roguelikes.xlsx into data/keywords/ (docs/text-pass.md §0).

  keywords: Name | Also Matches | Text | Icon

  Name          what the keyword chip reads, and the word a description uses.
                Its id is the slug (`Temporary Shield` -> temporary_shield).
  Also Matches  other spellings a description uses, comma-separated
                ("Shields", "Charges, Chargeable"). Optional.
  Text          the hover text. {buffs} and {debuffs} are filled in from the
                status data in game (KeywordData.text()).
  Icon          optional art: images2.0/keywords/<Icon>.png.

A keyword may not share a name with a status, a tile or a unit: those are
keywords already, explained by their own sheets, and two chips answering one
word would be two answers to one question. This script refuses such a row.

The output folder is REWRITTEN, not added to: a row deleted from the sheet takes
its keyword with it.

  python3 tools/generate_keyword_tres.py          # write data/keywords/*.tres
  python3 tools/generate_keyword_tres.py --list   # print, write nothing
"""

import argparse
import glob
import os
import re
import sys

import openpyxl
from _sheet import (  # noqa: E402  (tools/_sheet.py: the generators' one copy)
    clean as _clean,
    filled_rows as rows,
    gd_str,
    slugify,
    XLSX_PATH,
)

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)
OUT_DIR = os.path.join(PROJECT_ROOT, "data", "keywords")
ICON_DIR = os.path.join(PROJECT_ROOT, "images2.0", "keywords")
SHEET = "keywords"
# The folders whose display names are keywords already (scripts/ui/Keywords.gd).
TAKEN_DIRS = ("statuses2.0", "tiles2.0", "units2.0")


def taken_names() -> dict:
    """lower-cased display name -> the folder that already owns it."""
    out = {}
    for folder in TAKEN_DIRS:
        for path in glob.glob(os.path.join(PROJECT_ROOT, "data", folder, "*.tres")):
            with open(path, encoding="utf-8") as f:
                m = re.search(r'^display_name = "(.*)"$', f.read(), re.M)
            if m:
                out[m.group(1).lower()] = folder
    return out


def split_aliases(cell) -> list:
    return [a.strip() for a in (_clean(cell) or "").split(",") if a.strip()]


def keyword_tres(row: dict, order: int, taken: dict) -> tuple:
    name = _clean(row.get("Name"))
    if not name:
        raise ValueError("keywords: a row has no Name")
    text = _clean(row.get("Text"))
    if not text:
        raise ValueError("keywords %s: no Text — it is what the hover says" % name)
    aliases = [a for a in split_aliases(row.get("Also Matches")) if a.lower() != name.lower()]
    for word in [name] + aliases:
        if word.lower() in taken:
            raise ValueError("keywords %s: %r is already a keyword in data/%s"
                             % (name, word, taken[word.lower()]))
    icon = _clean(row.get("Icon")) or ""
    icon_path = ""
    if icon:
        icon = os.path.splitext(icon)[0]
        if not os.path.exists(os.path.join(ICON_DIR, icon + ".png")):
            raise ValueError("keywords %s: no images2.0/keywords/%s.png" % (name, icon))
        icon_path = "res://images2.0/keywords/%s.png" % icon
    kid = slugify(name)
    lines = [
        '[gd_resource type="Resource" script_class="KeywordData" load_steps=2 '
        'format=3 uid="uid://keyword_%s"]' % kid,
        "",
        '[ext_resource type="Script" path="res://scripts/resources/KeywordData.gd" id="1_kw"]',
        "",
        "[resource]",
        'script = ExtResource("1_kw")',
        'id = &"%s"' % kid,
        'display_name = "%s"' % gd_str(name),
        "aliases = PackedStringArray(%s)" % ", ".join('"%s"' % gd_str(a) for a in aliases),
        'description = "%s"' % gd_str(text),
        'icon_path = "%s"' % icon_path,
        "order = %d" % order,
    ]
    return kid, "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", action="store_true", help="print, do not write")
    args = ap.parse_args()

    wb = openpyxl.load_workbook(XLSX_PATH, data_only=True)
    if SHEET not in wb.sheetnames:
        raise SystemExit("%s has no %r sheet — run tools/oneshots/_keywords_sheet.py"
                         % (XLSX_PATH, SHEET))
    taken = taken_names()
    out = {}
    words = {}
    for i, row in enumerate(rows(wb[SHEET])):
        kid, text = keyword_tres(row, (i + 1) * 10, taken)
        if kid in out:
            raise ValueError("keywords: two rows are called %r" % kid)
        for word in [_clean(row.get("Name"))] + split_aliases(row.get("Also Matches")):
            if word.lower() in words and words[word.lower()] != kid:
                raise ValueError("keywords: %r matches both %s and %s"
                                 % (word, words[word.lower()], kid))
            words[word.lower()] = kid
        out[kid] = text
    if args.list:
        for kid, text in out.items():
            print("=== %s ===\n%s" % (kid, text))
        return
    os.makedirs(OUT_DIR, exist_ok=True)
    for stale in glob.glob(os.path.join(OUT_DIR, "*.tres")):
        if os.path.splitext(os.path.basename(stale))[0] not in out:
            os.remove(stale)
    for kid, text in out.items():
        with open(os.path.join(OUT_DIR, kid + ".tres"), "w", encoding="utf-8") as f:
            f.write(text)
    print("Wrote %d keywords to %s" % (len(out), OUT_DIR))


if __name__ == "__main__":
    main()
