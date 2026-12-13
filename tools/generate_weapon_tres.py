#!/usr/bin/env python3
"""Generate Godot WeaponData .tres from the `weapons` sheet of
tools/Roguelikes.xlsx into data/weapons2.0/.

Weapons are the EIGHTH loot kind (docs/loot-passives.md §12): pieces that sit in
the pack like a trinket, are aimed at the board like a thrown potion, and charge
off their own goal.

  weapons: Name | Rarity | Size | Aim | Area | Effect | Type | Passive |
           Passive Effect | Goal | Charge | Tag | Game | Image

  Size            "HxW", ROWS FIRST, as trinkets and bags write a footprint.
  Aim             WHERE the swing may be aimed (one word; the owner tidied the
                  wording on 12 Dec 2026):
                    any         any square on the board (blank means this)
                    front       a square in the front column
                    back        a square in the back column
                    column N    a square in column N
                    enemy       any square an enemy stands on
                    enemy N     an enemy standing in the front N columns (Ice
                                Cubes' `enemy 3`, the owner, 1 Dec 2026)
                    random      no click: each strike lands on a random enemy
                                standing on the board (and whiffs on an empty one)
                    none        no click: the Area is laid from the front column,
                                around you (Garlic's aura)
                    ray         a line from you (the left of the board) through
                                ANY square the player clicks, Ball x Pit's ball:
                                it carries on past that square, stops at the first
                                enemy or wall it meets, and its Area lands on
                                every enemy it struck (see RayAim.gd). `ray,
                                bounce N` lets it bounce N times first — the
                                bounce may equally be written in Effect.
  Area            WHAT it hits, measured from the aimed square. One spelling
                  per shape: `cell`, `col`, `column` and `all` are refused in
                  favour of `1x1`, `1 column` and `board` (SYNONYMS) — the
                  owner writes one square as 1x1, as Size writes a footprint.
                    1x1         the aimed square alone (blank means this)
                    plus        it and the four squares beside it
                    diagonals   it and the four squares on its corners
                    cross       its whole row and its whole column
                    row         its whole row
                    N column(s) the whole height of N columns, from its column
                                AWAY from you (Garlic's `1 column`, Soul Eater's
                                `2 columns`)
                    3x3, 5x5    a square CENTRED on it (the words potions use)
                    RxC         a rectangle, rows first: its rows CENTRED on the
                                aimed square (an even height puts the extra row
                                below), its columns running AWAY from you starting
                                at it
                    board       every square
                    a drawing   rows split by "/", "#" a square it hits, "." one
                                it skips, "O" the aimed square (hit). Left is
                                toward you: ".#./#O#/.#." is a plus.
  Effect          comma-separated swing verbs, in the order they land:
                    stun N              N Stun on every enemy covered (required)
                    stun N on hit       N Stun on the enemies the swing STRUCK
                                        only (a `ray`'s impacts, or the aimed
                                        square); its statuses still cover the
                                        whole Area — Glacier's `stun 1 on hit,
                                        freeze 1` freezes the 3x3, stuns the hit
                    push <dir> N        then shove each enemy covered N squares
                                        toward <dir> — right (away from you),
                                        left (toward you), up or down — free,
                                        as far as it fits (GameLoop2.shove)
                    bounce N            a `ray` bounces N times, mirrored off
                                        each wall or enemy it meets, before it
                                        stops (refused on any other Aim)
                    <status> N          N stacks of a status (any id in
                                        data/statuses2.0/: poison, bleed...) on
                                        every enemy covered, after the Stun
                    tile <id>           then lay that tile (any id in
                                        data/tiles2.0/: glass, fire...) on every
                                        square the swing covers, an enemy on it
                                        or not, before any push — Bag o' Glass's
                                        `stun 1, tile glass` (the owner, 6 Dec
                                        2026)
                  Anything else refuses.
  Type            Melee | Ranged — what kind of weapon it is (blank: Melee).
  Passive         the prose the player reads.
  Passive Effect  that prose in the loot-passive grammar
                  (item_dsl.parse_loot_passive); blank for none.
  Goal            written by tools/apply_goals_sheet.py from `goals` — edit it
                  there, never here.
  Charge          charges a swing needs and spends.

  python3 tools/generate_weapon_tres.py            # regenerate every weapon
  python3 tools/generate_weapon_tres.py --list     # print, write nothing
"""

import argparse
import os
import re
import sys

import openpyxl

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import item_dsl as items  # noqa: E402
from _sheet import (  # noqa: E402  (tools/_sheet.py: the generators' one copy)
    clean as _clean,
    rows,
    slugify,
    XLSX_PATH,
)

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)
OUT_DIR = os.path.join(PROJECT_ROOT, "data", "weapons2.0")
IMG_DIR = os.path.join(PROJECT_ROOT, "images2.0", "weapons")

SIZE_RE = re.compile(r"^\s*(\d+)\s*[xX×]\s*(\d+)\s*$")
AREA_WORDS = {"cell", "row", "col", "column", "cross", "3x3", "5x5", "board", "all",
              "plus", "diagonals"}
AIM_WORDS = {"any", "front", "back", "enemy", "none", "random", "ray"}
# Area spellings the board reads as another word's squares -> the word the sheet
# writes instead (check_area).
SYNONYMS = {"cell": "1x1", "col": "1 column", "column": "1 column", "all": "board"}
BOUNCE_RE = re.compile(r"bounce\s+(\d+)")
PUSH_DIRS = ("right", "left", "up", "down")
WEAPON_TYPES = ("melee", "ranged")


def parse_size(raw, name):
    m = SIZE_RE.match(_clean(raw) or "1x1")
    if not m or int(m.group(1)) < 1 or int(m.group(2)) < 1:
        raise ValueError("weapon %r: Size %r is not HxW" % (name, raw))
    return int(m.group(2)), int(m.group(1))


def parse_aim(raw, name):
    """(aim, aim_column, bounce) from `any`, `column N`, `ray, bounce N`..."""
    # Not through _clean: it reads a bare "none" as an empty cell, and `none` is
    # an Aim word of its own (no click), not a blank one (`any`).
    text = ("" if raw is None else str(raw)).strip().lower()
    if text in ("", "n/a"):
        text = "any"
    parts = [p.strip() for p in text.split(",") if p.strip()]
    text = parts[0] if parts else "any"
    bounce = None
    for extra in parts[1:]:
        m = BOUNCE_RE.fullmatch(extra)
        if m is None or bounce is not None:
            raise ValueError("weapon %r: Aim %r — %r is not `bounce N`" % (name, raw, extra))
        bounce = int(m.group(1))
    m = re.fullmatch(r"col(?:umn)?\s+(\d+)", text)
    if m:
        return "column", int(m.group(1)), bounce
    # `enemy N`: an enemy within the front N columns — its reach rides aim_column.
    m = re.fullmatch(r"enemy\s+(\d+)", text)
    if m and int(m.group(1)) > 0:
        return "enemy", int(m.group(1)), bounce
    if text not in AIM_WORDS:
        raise ValueError("weapon %r: Aim %r is not one of any, front, back, "
                         "column N, enemy, enemy N, none, random, ray" % (name, raw))
    return text, 0, bounce


def check_area(raw, name):
    """The Area as authored, refused unless WeaponArea / GameLoop2.area_cells
    can read it. Kept as text: the board it lands on is only known at runtime."""
    text = (_clean(raw) or "1x1").strip()
    low = text.lower()
    # ONE SPELLING PER MEANING (the owner, 12 Dec 2026: "weapon aims organized
    # and proper"). The board reads these as the same thing, so the sheet writes
    # only the first of each pair and a second spelling is refused.
    if low in SYNONYMS:
        raise ValueError("weapon %r: Area %r — write %r (the same squares)"
                         % (name, raw, SYNONYMS[low]))
    # `N columns`: the whole height of N columns (Soul Eater's `2 columns`).
    if re.fullmatch(r"[1-9]\d* columns?", low):
        return low
    if low in AREA_WORDS or re.fullmatch(r"\d+x\d+", low):
        if re.fullmatch(r"\d+x\d+", low) and "0" in low.split("x"):
            raise ValueError("weapon %r: Area %r has an empty side" % (name, raw))
        return low
    rows = text.split("/")
    if any(set(r) - set("#.O") for r in rows) or "".join(rows).count("O") != 1:
        raise ValueError("weapon %r: Area %r is not a word, an RxC rectangle, or a "
                         "drawing of # . and exactly one O split by /" % (name, raw))
    return text


STATUS_DIR = os.path.join(PROJECT_ROOT, "data", "statuses2.0")


def status_ids():
    """Every status id the game has, from data/statuses2.0/ (generated first)."""
    if not os.path.isdir(STATUS_DIR):
        return set()
    return {f[:-5] for f in os.listdir(STATUS_DIR) if f.endswith(".tres")}


TILE_DIR = os.path.join(PROJECT_ROOT, "data", "tiles2.0")


def tile_ids():
    """Every tile effect id, from data/tiles2.0/ (generated before the weapons)."""
    if not os.path.isdir(TILE_DIR):
        return set()
    return {f[:-5] for f in os.listdir(TILE_DIR) if f.endswith(".tres")}


def parse_effect(raw, name):
    """(stun, push_dir, push, bounce, statuses, stun_on_hit, tile) from
    `stun N [on hit][, <status> N...][, tile <id>][, push <dir> N][, bounce N]`."""
    stun = None
    on_hit = False
    push_dir, push = "", 0
    bounce = None
    statuses = {}
    tile = ""
    known = status_ids()
    for part in [p.strip() for p in (_clean(raw) or "").lower().split(",") if p.strip()]:
        m = re.fullmatch(r"stun\s+(\d+)(\s+on\s+hit)?", part)
        if m and stun is None:
            stun = int(m.group(1))
            on_hit = bool(m.group(2))
            continue
        m = re.fullmatch(r"push\s+(right|left|up|down)\s+(\d+)", part)
        if m and not push:
            push_dir, push = m.group(1), int(m.group(2))
            continue
        m = BOUNCE_RE.fullmatch(part)
        if m and bounce is None:
            bounce = int(m.group(1))
            continue
        m = re.fullmatch(r"tile\s+([a-z_]+)", part)
        if m and not tile:
            if m.group(1) not in tile_ids():
                raise ValueError("weapon %r: Effect %r — %r is not a tile in "
                                 "data/tiles2.0/" % (name, raw, m.group(1)))
            tile = m.group(1)
            continue
        m = re.fullmatch(r"([a-z_]+)\s+(\d+)", part)
        if m and m.group(1) in known and m.group(1) != "stun" \
                and m.group(1) not in statuses and int(m.group(2)) > 0:
            statuses[m.group(1)] = int(m.group(2))
            continue
        raise ValueError("weapon %r: Effect %r — %r is not `stun N [on hit]`, `<status> N`, "
                         "`tile <id>`, `push right|left|up|down N` or `bounce N`"
                         % (name, raw, part))
    if stun is None:
        raise ValueError("weapon %r: Effect %r has no `stun N`" % (name, raw))
    if on_hit and not statuses:
        raise ValueError("weapon %r: Effect %r — `stun N on hit` needs a status for "
                         "the rest of the Area, or it is just `stun N` on a smaller "
                         "Area" % (name, raw))
    return stun, push_dir, push, bounce, statuses, on_hit, tile


def parse_type(raw, name):
    text = (_clean(raw) or "melee").lower()
    if text not in WEAPON_TYPES:
        raise ValueError("weapon %r: Type %r is not Melee or Ranged" % (name, raw))
    return text


def weapon_tres(row) -> tuple:
    name = str(row["Name"]).strip()
    wid = slugify(name)
    # N/A IS A RARITY HERE, not a blank: a weapon no roll can find — Sovereign
    # Blade, which only the Regent's start and a Forge make (WeaponData.is_findable).
    raw_rarity = str(row.get("Rarity") or "").strip()
    rarity = "N/A" if raw_rarity.upper() == "N/A" else (_clean(raw_rarity) or "Common")
    w, h = parse_size(row.get("Size"), name)
    aim, aim_col, aim_bounce = parse_aim(row.get("Aim"), name)
    area = check_area(row.get("Area"), name)
    stun, push_dir, push, fx_bounce, statuses, stun_on_hit, tile = parse_effect(
        row.get("Effect"), name)
    if aim_bounce is not None and fx_bounce is not None and aim_bounce != fx_bounce:
        raise ValueError("weapon %r: bounce %d in Aim but bounce %d in Effect"
                         % (name, aim_bounce, fx_bounce))
    bounce = aim_bounce if aim_bounce is not None else (fx_bounce or 0)
    if bounce and aim != "ray":
        raise ValueError("weapon %r: bounce %d on Aim %r — only a `ray` bounces"
                         % (name, bounce, aim))
    wtype = parse_type(row.get("Type"), name)
    passive_text = _clean(row.get("Passive Effect"))
    passive = items.parse_loot_passive(name, passive_text, allow_empty=True)
    if (passive["copy_neighbour"] or passive["bank_shields"] or passive["echo_first_loot"]
            or passive["harmless_statuses"] or passive["gold_debt"]
            or passive["weapon_area"]):
        raise ValueError("weapon %r: copy_right / bank_shields / echo_first_loot / "
                         "harmless_status "
                         "are not weapon passives" % name)
    goal = _clean(row.get("Goal"))
    if not goal:
        raise ValueError("weapon %r has no Goal — it could never charge. Author it "
                         "in `goals` (Owner Sheet `weapon`) and run "
                         "tools/apply_goals_sheet.py" % name)
    charge = _clean(row.get("Charge")) or "3"
    if not re.fullmatch(r"\d+", charge) or int(charge) < 1:
        raise ValueError("weapon %r: Charge %r is not a whole number >= 1" % (name, charge))
    file = _clean(row.get("Image"))
    if file and not os.path.exists(os.path.join(IMG_DIR, file + ".png")):
        raise ValueError("weapon %r: no art at images2.0/weapons/%s.png" % (name, file))
    tags = [t.strip().lower() for t in _clean(row.get("Tag")).split(",") if t.strip()]

    gd = items.gd_value
    lines = [
        '[gd_resource type="Resource" script_class="WeaponData" load_steps=2 '
        'format=3 uid="uid://weapon2_%s"]' % wid,
        "",
        '[ext_resource type="Script" '
        'path="res://scripts/resources/WeaponData.gd" id="1_weapon"]',
        "",
        "[resource]",
        'script = ExtResource("1_weapon")',
        'id = &"%s"' % wid,
        'display_name = "%s"' % items.gd_str(name),
        'rarity = "%s"' % items.gd_str(rarity),
        "size = Vector2i(%d, %d)" % (w, h),
        'aim = "%s"' % aim,
        "aim_column = %d" % aim_col,
        "bounce = %d" % bounce,
        'area = "%s"' % items.gd_str(area),
        "stun = %d" % stun,
    ] + (["stun_on_hit = true"] if stun_on_hit else []) \
      + (["statuses = %s" % gd(statuses)] if statuses else []) \
      + (['tile = &"%s"' % tile] if tile else []) + [
        'push_dir = "%s"' % push_dir,
        "push = %d" % push,
        'weapon_type = "%s"' % wtype,
        'goal = "%s"' % items.gd_str(goal),
        "max_charges = %d" % int(charge),
        'description = "%s"' % items.gd_str(_clean(row.get("Passive"))),
        "triggers = %s" % gd(passive["triggers"]),
        "stat_bonuses = %s" % gd(passive["stat_bonuses"]),
        "status_bonuses = %s" % gd(passive["status_bonuses"]),
        "weapon_stun = %s" % gd(passive["weapon_stun"]),
        "stun_per_food = %s" % gd(passive["stun_per_food"]),
        "replay_gain = %s" % gd(passive["replay_gain"]),
        "weapon_retrigger = %s" % gd(passive["weapon_retrigger"]),
        'source_game = "%s"' % items.gd_str(_clean(row.get("Game"))),
        "tags = %s" % items.packed(tags),
        'file = "%s"' % items.gd_str(file),
    ]
    return wid, "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", action="store_true", help="print, do not write")
    args = ap.parse_args()

    wb = openpyxl.load_workbook(XLSX_PATH, data_only=True)
    os.makedirs(OUT_DIR, exist_ok=True)
    written = []
    for row in rows(wb["weapons"]):
        wid, text = weapon_tres(row)
        if args.list:
            print("=== %s ===\n%s" % (wid, text))
            continue
        with open(os.path.join(OUT_DIR, wid + ".tres"), "w", encoding="utf-8") as f:
            f.write(text)
        written.append(wid)
    if not args.list:
        print("Wrote %d weapon .tres to %s" % (len(written), OUT_DIR))
        for w in written:
            print("  -", w)


if __name__ == "__main__":
    main()
