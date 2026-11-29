#!/usr/bin/env python3
"""
Generate Godot CharacterData .tres for the games-first redesign (2.0) roster,
from the `characters2.0` sheet of tools/Roguelikes.xlsx into data/characters2.0/.

The 2.0 roster reuses the existing CharacterData resource and the project's
level-up mechanic
(docs/games-first-redesign.md §3.1). The columns left of `Level Up` are the
character's STARTING loadout; `Level Up` is the per-game honour-system challenge
and `Reward` is what meeting it grants (parsed into level_up_stats +
level_up_reward_type here).

  characters: Name | Game | Health | Gold | Level Up | Reward |
              Description | Starting loadout | File

Health -> base_max_hp (a 2.0 run's tiny Health/Max Health reuse hp/max_hp).
Gold -> start_gold, the run's starting purse (§14).
A character gives no STARTING stats (docs/players-design.md §3, 13 Nov 2026): the
starting verb columns (Bash … Keys, Random) were taken off the sheet. A level-up
Reward may pay a verb again ("+1 Dash"): the owner put Minä's Transmute and Zoe's
Dash back on the sheet the day after (14 Nov 2026).
Reward -> level_up_stats (Max Health / Gold / a verb) + level_up_reward_type
          (a sized Chest -> item, with level_up_reward_chest_choices set from
          the size — Small 1 / Medium 2 / Large 3 / Huge 5; Random Sized Chest
          -> random_sized_chest; Scroll -> scroll).
Starting loadout -> comma-separated things the run opens holding. Each is
          a NAME — a relic (items) goes to starting_items; a weapon, trinket,
          card, wand, scroll, potion, pill or bag to starting_loot as
          {type, id}, optionally counted ("1 Scroll of Identify" is N copies)
          — or `N random [<tag>] <kind>` ("1 random joker card",
          "1 random wand"), which is rolled at run start as {type, count[,
          tag]}. A name no sheet has is a refusal. (The column was `Starting
          items` and is still read under that name.) `loot` is any kind, so
          "1 random Coin Loot" is a piece of any kind tagged `coin`. And
          `Choose 1 of N Random [<tag>] <kind>s` rolls N different pieces and
          asks which ONE to keep as the first game is set up ({type, count,
          choose: 1[, tag]}, Zagreus).

Art resolves from the File column (§10.1, matching the enemy/item sheets): the
full portrait from images2.0/characters/Full/<File>.png and the round in-world
icon from images2.0/characters/Icon/<File>.png (case-insensitive). File falls
back to the de-spaced Name for rows that leave it blank. Missing art just leaves
that field unset (placeholder later).

Game -> source_game and music_games. One game, or several separated by `;`
          (Isaac: "The Binding of Isaac; The Binding of Isaac: Rebirth").
          source_game is the card's "From:" line, the names joined by ", ";
          music_games is every one of them that is on the chart, as ids — the
          soundtracks the character's RANKS draw songs from (§20.9). This was a
          separate `Radio` column until the owner folded it into Game (Oct 2026):
          a character's songs are its games' songs.

  python3 tools/generate_character2_tres.py            # regenerate the 2.0 roster
  python3 tools/generate_character2_tres.py --list      # print, write nothing
"""

import argparse
import os as _os_names, sys as _sys_names
_sys_names.path.insert(0, _os_names.path.dirname(_os_names.path.abspath(__file__)))
import _names  # noqa: E402
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import openpyxl

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)
XLSX_PATH = os.environ.get(
    "CARDS_XLSX", os.path.join(PROJECT_ROOT, "tools", "Roguelikes.xlsx"))
OUT_DIR = os.path.join(PROJECT_ROOT, "data", "characters2.0")
# Portrait art lives in images2.0/characters/Full/, the round in-world token in
# images2.0/characters/Icon/ (both keyed by the character Name).
CHAR_FULL_DIR = os.path.join(PROJECT_ROOT, "images2.0", "characters", "Full")
CHAR_ICON_DIR = os.path.join(PROJECT_ROOT, "images2.0", "characters", "Icon")


def _png_map(dir_path):
    """Lowercased stem -> actual on-disk PNG stem, so a Name resolves to its art
    case-insensitively (matching the item/enemy generators)."""
    out = {}
    if os.path.isdir(dir_path):
        for fn in os.listdir(dir_path):
            if fn.lower().endswith(".png"):
                out[fn[:-4].lower()] = fn[:-4]
    return out

# The verbs a level-up Reward may grant: each is its own level_up_stats key
# (GameState.apply_level_up_stats). Refused for one day (13 Nov 2026, when the
# starting verbs came off the sheet) and back the next, when the owner wrote
# Minä's "+1 Transmute" and Zoe's "+1 Dash" into the Reward column again.
STAT_VERBS = ["dash", "bash", "push", "transmute", "scramble", "bombs", "keys"]
# A named chest SIZE -> how many items it offers to choose one from. Mirrors
# Data.CHEST_SIZE_CHOICES; keep the two in step. Ordered biggest-word-first so
# "Large Chest" can't be read as a bare "Chest".
CHEST_SIZE_CHOICES = {"Small": 1, "Medium": 2, "Large": 3, "Huge": 5}


def slugify(name: str) -> str:
    # A name two games share carries its game (tools/_names.py); the id does not.
    name = _names.strip_game(name)
    s = str(name).strip().lower().replace("'", "")
    s = re.sub(r"[^a-z0-9]+", "_", s)
    return s.strip("_")


def gd_str(s) -> str:
    s = "" if s is None else str(s)
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", " ")


def _int(v, default=0):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return default


def _clean(v):
    """Trim a cell; treat blank / N/A as empty."""
    s = ("" if v is None else str(v)).strip()
    return "" if s.upper() in ("", "N/A", "NONE") else s


def _find_amt(s, label):
    """First '+N <label>' amount in the reward string (0 if absent)."""
    m = re.search(r"\+\s*(\d+)\s+" + label, s, re.I)
    return int(m.group(1)) if m else 0


def parse_reward(raw):
    """characters2.0 Reward -> (level_up_stats, reward_type, amount, chest_choices).

    Max Health / verb gains go into level_up_stats (applied by
    GameState.apply_level_up_stats — max_hp both raises the cap and heals). A
    Chest -> the &"item" reward flow, carrying how many items it offers when the
    cell names a SIZE (CHEST_SIZE_CHOICES below, mirroring Data.CHEST_SIZE_CHOICES
    — Small = 1, Large = 3 for Zagreus); a Random Sized Chest -> the
    &"random_sized_chest" flow (the Vampire Survivors characters — the chest's
    SIZE is rolled at runtime, see Data.roll_chest_size_choices); a Scroll -> a
    &"scroll" reward.
    A character whose whole reward is a stat gain has reward_type &"none".
    """
    s = ("" if raw is None else str(raw)).strip()
    stats = {}
    max_hp = _find_amt(s, r"Max Health")
    if max_hp:
        stats["max_hp"] = max_hp
    # Gold is a reward a level-up can pay (the Manager's "+1 Gold").
    # It is not one of STAT_VERBS: gold maps onto no
    # same-named GameState field, and gold has to go through change_gold so the
    # purse readout hears about it.
    gold = _find_amt(s, r"Gold")
    if gold:
        stats["gold"] = gold
    for verb in STAT_VERBS:
        n = _find_amt(s, verb + r"\b")
        if n:
            stats[verb] = n
    # LOOT FIRST, before the chest and scroll branches. It is the KIND-BLIND
    # payout — a piece of loot whose kind (scroll / pill / potion) is rolled on
    # use, GameState.add_loot("loot") — and it has to be read before `Scroll`
    # so a reward naming both cannot be filed as the narrower one.
    #
    # WITHOUT THIS BRANCH the generator quietly downgrades Rodney: his sheet cell
    # reads "+1 Loot", nothing here matched it, and a regeneration rewrote his
    # `level_up_reward_type` from &"loot" to &"none" — a level-up that pays a
    # stat and nothing else. The .tres in the repo was right and the generator
    # that is supposed to produce it was not, which is the exact failure mode
    # CLAUDE.md warns about: the next regeneration silently reverts you.
    loot = _find_amt(s, r"Loot")
    if loot:
        return stats, "loot", loot, 0
    # A CARD, drawn off the reward pool. `CharacterData.level_up_reward_type`
    # has documented &"card" all along and nothing here could ever produce it —
    # so the Erratic Deck's "Gain +1 Random Card" parsed as no reward at all and
    # a regeneration wrote her `level_up_stats` back to {} with `reward_type`
    # &"none", which is Rodney's "+1 Loot" bug over again (see the note above it).
    #
    # "Random" is the adjective a full-pool draw is written with, not a second
    # reward: matched here so "+1 Random Card" and a bare "+1 Card" are the same
    # thing. A card drawn from ONE class's pool is `level_up_card_tag`, which no
    # row asks for yet and which this would need a column to say.
    card = _find_amt(s, r"(?:Random\s+)?Card")
    if card:
        return stats, "card", card, 0
    random_chest = _find_amt(s, r"Random Sized Chest")
    if random_chest:
        return stats, "random_sized_chest", random_chest, 0
    for size, choices in CHEST_SIZE_CHOICES.items():
        n = _find_amt(s, size + r"\s+Chest")
        if n:
            return stats, "item", n, choices
    chest = _find_amt(s, r"Chest")
    if chest:
        return stats, "item", chest, 0
    scroll = _find_amt(s, r"Scroll")
    if scroll:
        return stats, "scroll", scroll, 0
    return stats, "none", 0, 0


def string_name_array(ids) -> str:
    inner = ", ".join('&"%s"' % gd_str(i) for i in ids)
    return "Array[StringName]([%s])" % inner


# The loot kinds a starting loadout may name, by the sheet each is authored on.
LOADOUT_SHEETS = {"weapon": "weapons", "trinket": "trinkets", "card": "cards",
                  "wand": "wands", "scroll": "scrolls", "potion": "potions",
                  "pill": "pills", "bag": "bags"}
# `loot` is any kind (the Manager's "1 random Coin Loot": a piece of any kind whose
# row is tagged `coin`, GameState.roll_tagged_loot_entry).
RANDOM_KINDS = "|".join(list(LOADOUT_SHEETS) + ["loot"])
RANDOM_LOOT_RE = re.compile(
    r"^(\d+)\s+random\s+(?:([a-z_ ]+?)\s+)?(%s)s?$" % RANDOM_KINDS, re.I)
# "Choose 1 of 3 Random Weapons" (Zagreus, 25 Nov 2026): N different pieces rolled
# at run start, ONE kept — asked on the drop screen as the first game is set up
# (GameState.pending_start_choices). Only 1 is a choice the screen can ask.
CHOOSE_LOOT_RE = re.compile(
    r"^choose\s+(\d+)\s+of\s+(\d+)\s+random\s+(?:([a-z_ ]+?)\s+)?(%s)s?$" % RANDOM_KINDS,
    re.I)


def _norm(name) -> str:
    """A name compared across sheets (each sheet's own slug rules differ on `?`)."""
    return re.sub(r"[^a-z0-9]+", "", str(name).lower())


def parse_loadout(name, raw, catalog):
    """(item ids, loot list) for a character's Starting loadout cell.

    `catalog` maps a kind ("item" or a LOADOUT_SHEETS key) to {normalised name: id}.
    """
    items, loot = [], []
    for term in [t.strip() for t in _clean(raw).split(",") if t.strip()]:
        m = CHOOSE_LOOT_RE.match(term)
        if m:
            keep, of = int(m.group(1)), int(m.group(2))
            if keep != 1 or of < 2:
                raise ValueError("character %r: %r — a starting choice is `Choose 1 of N` "
                                 "with N of 2 or more" % (name, term))
            entry = {"type": m.group(4).lower(), "count": of, "choose": 1}
            if m.group(3):
                entry["tag"] = m.group(3).strip().lower().replace(" ", "_")
            loot.append(entry)
            continue
        m = RANDOM_LOOT_RE.match(term)
        if m:
            entry = {"type": m.group(3).lower(), "count": int(m.group(1))}
            if m.group(2):
                entry["tag"] = m.group(2).strip().lower().replace(" ", "_")
            loot.append(entry)
            continue
        # A named piece may carry a count, "1 Scroll of Identify" (the owner's
        # wording for Rodney, 18 Nov 2026): N copies of that one piece. The bare
        # name is tried first so a name that itself starts with a number stays
        # whole.
        count = 1
        key = _norm(term)
        cm = re.match(r"^(\d+)\s+(.+)$", term)
        if cm and not any(key in catalog.get(k, {}) for k in ["item", *LOADOUT_SHEETS]):
            count, key = int(cm.group(1)), _norm(cm.group(2))
        if key in catalog.get("item", {}):
            items.extend([catalog["item"][key]] * count)
            continue
        for kind in LOADOUT_SHEETS:
            if key in catalog.get(kind, {}):
                loot.extend({"type": kind, "id": catalog[kind][key]} for _ in range(count))
                break
        else:
            raise ValueError("character %r: Starting loadout %r is not a relic, a piece "
                             "of loot by name, `N random [tag] <kind>` or `Choose 1 of N "
                             "random [tag] <kind>s`" % (name, term))
    return items, loot


def _loot_value(entries) -> str:
    def one(e):
        return "{" + ", ".join('"%s": %s' % (k, ('"%s"' % gd_str(v)) if isinstance(v, str)
                                             else v) for k, v in e.items()) + "}"
    return "[" + ", ".join(one(e) for e in entries) + "]"


def load_catalog(wb):
    """kind -> {normalised name: id}, ids slugged the way each kind's generator does."""
    import generate_card2_tres  # its slug spells out `?` ("? Card")

    def names(sheet):
        # The first column is the name (`scrolls` heads it "Scrolls", not "Name").
        return [str(next(iter(r.values()))).strip() for r in rows(wb[sheet])]

    cat = {"item": {_norm(n): slugify(n) for n in names("items")}}
    for kind, sheet in LOADOUT_SHEETS.items():
        if sheet in wb.sheetnames:
            slug = generate_card2_tres.slugify if kind == "card" else slugify
            cat[kind] = {_norm(n): slug(n) for n in names(sheet)}
    return cat


def game_ids(wb) -> dict:
    """games sheet Name -> game id, the way import-games-godot.py ids them."""
    import importlib
    games = importlib.import_module("import-games-godot")
    return {_norm(r["Name"]): games.id_for(str(r["Name"]))
            for r in rows(wb["games"]) if r.get("Name")}


def game_names(row) -> list:
    """The Game column as names: one game, or several separated by `;` (Isaac is
    both The Binding of Isaac and its Rebirth)."""
    return [g.strip() for g in _clean(row.get("Game")).split(";") if g.strip()]


def music_games(name, row, games) -> list:
    """Every game in the Game column, as game ids. A name the chart does not have
    is skipped rather than refused: a character can come from a game that is not
    a node, and it just has no songs from it to give."""
    out = []
    for g in game_names(row):
        gid = games.get(_norm(g))
        if gid is not None and gid not in out:
            out.append(gid)
    return out


def character_tres(row, catalog=None, games=None) -> tuple:
    name = str(row["Name"]).strip()
    cid = slugify(name)

    raw = row.get("Starting loadout", row.get("Starting items"))
    if catalog is None:
        # No workbook to resolve against (a test feeding one row): every name is
        # read as a relic, the old behaviour.
        items = [slugify(t) for t in _clean(raw).split(",") if t.strip()]
        loot = []
    else:
        items, loot = parse_loadout(name, raw, catalog)

    level_up_stats, reward_type, reward_amount, chest_choices = parse_reward(
        row.get("Reward"))

    # Art keys off the File column; a blank File falls back to the de-spaced Name
    # (which is what every pre-File row resolved by anyway).
    file = _clean(row.get("File")) or name.replace(" ", "").replace("'", "")
    full_stem = _png_map(CHAR_FULL_DIR).get(file.lower())
    icon_stem = _png_map(CHAR_ICON_DIR).get(file.lower())
    portrait = ("res://images2.0/characters/Full/%s.png" % full_stem) if full_stem else None
    icon = ("res://images2.0/characters/Icon/%s.png" % icon_stem) if icon_stem else None

    # The pictures are named by PATH and loaded on first read (CharacterData's
    # portrait / icon), not ExtResources Data would decode at boot
    # (performance-backlog §8).
    ext = ['[ext_resource type="Script" '
           'path="res://scripts/resources/CharacterData.gd" id="1_char"]']

    lines = []
    lines.append(
        '[gd_resource type="Resource" script_class="CharacterData" '
        'load_steps=%d format=3 uid="uid://char2_%s"]' % (len(ext) + 1, cid))
    lines.append("")
    lines.extend(ext)
    lines.append("")
    lines.append("[resource]")
    lines.append('script = ExtResource("1_char")')
    lines.append('id = &"%s"' % cid)
    lines.append('display_name = "%s"' % gd_str(name))
    lines.append('description = "%s"' % gd_str(row.get("Description")))
    # Several games read as one line on the card ("From: A, B").
    lines.append('source_game = "%s"' % gd_str(", ".join(game_names(row))))
    lines.append("source_games = PackedStringArray(%s)" % ", ".join(
        '"%s"' % gd_str(g) for g in game_names(row)))
    # Whose songs the character's ranks draw (§20.9). Without a games table (a
    # test feeding one row) there is nothing to resolve names against.
    lines.append("music_games = %s" % string_name_array(
        music_games(name, row, games) if games is not None else []))
    # Health / Max Health reuse hp / max_hp; the 2.0 Health column is both.
    lines.append("base_max_hp = %d" % _int(row.get("Health"), 5))
    # The run's starting purse. Gold is run-scope (never carried between runs),
    # so this column is all a run opens with.
    lines.append("start_gold = %d" % _int(row.get("Gold")))
    lines.append("starting_items = %s" % string_name_array(items))
    lines.append("starting_loot = %s" % _loot_value(loot))
    lines.append('starting_weapon = &""')
    lines.append('level_up_condition = "%s"' % gd_str(row.get("Level Up")))
    lines.append('level_up_reward = "%s"' % gd_str(row.get("Reward")))
    stat_lines = ",\n".join('"%s": %d' % (k, level_up_stats[k])
                            for k in sorted(level_up_stats))
    if stat_lines:
        lines.append("level_up_stats = {\n%s\n}" % stat_lines)
    else:
        lines.append("level_up_stats = {}")
    lines.append('level_up_reward_type = &"%s"' % reward_type)
    lines.append("level_up_reward_amount = %d" % reward_amount)
    if chest_choices:
        lines.append("level_up_reward_chest_choices = %d" % chest_choices)
    lines.append('file = "%s"' % gd_str(file))
    if portrait:
        lines.append('portrait_path = "%s"' % portrait)
    if icon:
        lines.append('icon_path = "%s"' % icon)
    return cid, "\n".join(lines) + "\n"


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
    catalog = load_catalog(wb)
    games = game_ids(wb)
    os.makedirs(OUT_DIR, exist_ok=True)
    written = []
    for row in rows(wb["characters"]):
        cid, text = character_tres(row, catalog, games)
        if args.list:
            print("=== %s ===\n%s" % (cid, text))
            continue
        with open(os.path.join(OUT_DIR, cid + ".tres"), "w", encoding="utf-8") as f:
            f.write(text)
        written.append(cid)
    if not args.list:
        print("Wrote %d character2.0 .tres to %s" % (len(written), OUT_DIR))
        for c in written:
            print("  -", c)


if __name__ == "__main__":
    main()
