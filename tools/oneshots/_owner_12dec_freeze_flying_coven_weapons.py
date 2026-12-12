#!/usr/bin/env python3
"""One-shot: the owner's four workbook asks of 12 Dec 2026.

  1. WEAPON AIMS, TIDIED ("make sure that weapon aims are organized and
     proper"; the owner picked "tidy the wording"). One spelling per shape in
     Area — a single square is `1x1` (as the owner has written it since 25 Nov,
     and as Size writes a footprint; Freeze Ball's `cell` was the odd one out),
     one column is `1 column` (Garlic, beside its evolution Soul Eater's
     `2 columns`). The sheet is sorted by Name, as the last eight rows had been
     appended out of order. generate_weapon_tres.py now refuses the second
     spellings (SYNONYMS).
  2. THE COVEN IS A BOSS ("the coven should be a boss not an enemy"). Its row
     moves from `enemies` to `bosses` unchanged, `bosses` gains the
     `Phase Names` column `enemies` already had (the Coven's second body is the
     Tormentor), and its two `goals` rows now name `boss` as their owner sheet.
     Its art moved with it: TheCoven.png to images2.0/bosses/, Tormentor.png to
     images2.0/boss_variants/ (where a boss's later phases live).
  3. FREEZE ON THE BOARD ("if there's nothing there, have it be a luck based
     10% chance to not take their turn which increases by another 10% for each
     stack"): Combat and Enemy Combat Effect `skip_chance +{10*X}`.
  4. FLYING: the owner's row fixed ("Geound" -> "Ground") and given its Effect,
     `passive: flying`. The owner tagged Ice, Web and Glass `Ground` in `tiles`;
     the Landmine is tagged `ground` here in `units` ("mines" were on the
     owner's list, and units carry their own Tag column).

Through _xlsx_surgery (openpyxl drops the workbook's charts). Afterwards run
apply_goals_sheet.py and the generators (check_data_sync.py lists them).

    python3 tools/oneshots/_owner_12dec_freeze_flying_coven_weapons.py
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
sys.path.insert(0, TOOLS)

from _xlsx_surgery import Workbook  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

AREA_FIXES = {"Freeze Ball": "1x1", "Garlic (Vampire Survivors)": "1 column"}
SYNONYMS = {"cell": "1x1", "col": "1 column", "column": "1 column", "all": "board"}


def _col(header, name):
    return [str(h).strip() for h in header].index(name)


def weapons(wb):
    grid = wb.read_grid("weapons")
    header, rows = grid[0], [r for r in grid[1:] if str(r[0]).strip()]
    area = _col(header, "Area")
    for r in rows:
        name = str(r[0]).strip()
        if name in AREA_FIXES:
            r[area] = AREA_FIXES[name]
        low = str(r[area]).strip().lower()
        if low in SYNONYMS:
            r[area] = SYNONYMS[low]
    rows.sort(key=lambda r: str(r[0]).strip().lower())
    wb.write_grid("weapons", [header] + rows)


def coven(wb):
    enemies = wb.read_grid("enemies")
    eh = [str(h).strip() for h in enemies[0]]
    keep, moved = [enemies[0]], None
    for r in enemies[1:]:
        if str(r[0]).strip() == "Coven":
            moved = dict(zip(eh, r))
        else:
            keep.append(r)
    if moved is None:
        print("enemies: no Coven row (already moved?)")
        return
    wb.write_grid("enemies", keep)

    bosses = wb.read_grid("bosses")
    bh = [str(h).strip() for h in bosses[0]]
    if "Phase Names" not in bh:
        bosses[0] = list(bosses[0]) + ["Phase Names"]
        bh.append("Phase Names")
        for r in bosses[1:]:
            r.append("")
    bosses.append([moved.get(h, "") for h in bh])
    wb.write_grid("bosses", bosses)

    goals = wb.read_grid("goals")
    gh = [str(h).strip() for h in goals[0]]
    sheet_c, owner_c = gh.index("Owner Sheet"), gh.index("Owner")
    from _xlsx_surgery import col_name
    edits = {}
    for i, r in enumerate(goals[1:], start=2):
        if str(r[owner_c]).strip() == "Coven" and str(r[sheet_c]).strip() == "enemy":
            edits["%s%d" % (col_name(sheet_c), i)] = "boss"
    wb.replace_cells("goals", edits)
    print("Coven: moved to bosses; %d goal row(s) repointed" % len(edits))


def freeze(wb):
    grid = wb.read_grid("statuses")
    h = [str(x).strip() for x in grid[0]]
    from _xlsx_surgery import col_name
    for i, r in enumerate(grid[1:], start=2):
        if str(r[0]).strip() == "Freeze":
            wb.set_cells("statuses", {
                "%s%d" % (col_name(h.index("Combat")), i):
                    "10% chance per stack to skip their turn (rolled with Luck)",
                "%s%d" % (col_name(h.index("Enemy Combat Effect")), i):
                    "skip_chance +{10*X}",
            })
            return
    raise SystemExit("statuses: no Freeze row")


def flying(wb):
    from _xlsx_surgery import col_name
    grid = wb.read_grid("abilities")
    h = [str(x).strip() for x in grid[0]]
    for i, r in enumerate(grid[1:], start=2):
        if str(r[0]).strip() == "Flying":
            wb.set_cells("abilities", {
                "%s%d" % (col_name(h.index("Description")), i):
                    "Ground tagged tiles and units have no effect on this enemy",
                "%s%d" % (col_name(h.index("Effect")), i): "passive: flying",
            })
            break
    else:
        raise SystemExit("abilities: no Flying row")
    grid = wb.read_grid("units")
    h = [str(x).strip() for x in grid[0]]
    for i, r in enumerate(grid[1:], start=2):
        if str(r[0]).strip() == "Landmine":
            wb.set_cells("units", {"%s%d" % (col_name(h.index("Tag")), i): "ground"})
            return
    raise SystemExit("units: no Landmine row")


def main():
    with Workbook(XLSX) as wb:
        weapons(wb)
        coven(wb)
        freeze(wb)
        flying(wb)
    print("done")


if __name__ == "__main__":
    main()
