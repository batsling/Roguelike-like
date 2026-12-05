#!/usr/bin/env python3
"""
Import games and connections from tools/Roguelikes.xlsx into Godot resources.

Generates one GameData .tres per row in the `games` sheet under
data/games/, pointing each at its cover image in images2.0/games/ —
the single home for cover art (there is no staging copy any more; drop
new covers straight in there, named after the sheet's File column).
Connections from the `connections` sheet are baked into each game's
`games_influenced` array using the same id slug.

Began as a port of the old web build's import-games.py, writing Godot
.tres files instead of a JS object.
"""

import json
import openpyxl
import os
import re
import subprocess
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)

XLSX_PATH = os.path.join(PROJECT_ROOT, "tools", "Roguelikes.xlsx")
# Cover art lives in images2.0/games/ with the rest of the 2.0 art — it is both
# the source and the imported location, so nothing is copied around.
COVERS_DIR = os.path.join(PROJECT_ROOT, "images2.0", "games")
COVERS_DIR_RES = "res://images2.0/games/"
GAMES_OUT_DIR = os.path.join(PROJECT_ROOT, "data", "games")

# GameData.GameType enum order — ACTION, STRATEGY, DECKBUILDER, TRADITIONAL.
TYPE_MAP = {
    "action": 0,
    "strategy": 1,
    "deckbuilder": 2,
    "deckbuilding": 2,
    "traditional": 3,
}


def _slug(name: str, sep: str) -> str:
    name = re.sub(r"[\[\]]", "", name)
    name = re.sub(r"[^a-zA-Z0-9\s]", " ", name)
    parts = [p.lower() for p in name.split() if p]
    return sep.join(parts)


def id_for(name: str) -> str:
    return _slug(name, "_")


def default_filename(name: str) -> str:
    return _slug(name, "-")


def find_cover(file_col: str | None, name: str) -> str | None:
    """Return the cover's filename inside images2.0/games/, or None if missing."""
    base = (file_col or "").strip() or default_filename(name)
    for ext in (".jpg", ".png"):
        if os.path.exists(os.path.join(COVERS_DIR, base + ext)):
            return base + ext
    return None


def _stringname_array(ids: list[str]) -> str:
    if not ids:
        return "Array[StringName]([])"
    quoted = ", ".join(f"&\"{i}\"" for i in ids)
    return f"Array[StringName]([{quoted}])"


def _packed_string_array(strings: list[str]) -> str:
    # Escaped: source notes are free text off a spreadsheet and a stray quote or
    # backslash would otherwise produce a .tres Godot can't parse.
    if not strings:
        return "PackedStringArray()"
    quoted = ", ".join(f"\"{_escape(s)}\"" for s in strings)
    return f"PackedStringArray({quoted})"


def _escape(s: str) -> str:
    return s.replace("\\", "\\\\").replace("\"", "\\\"")


def _truthy(cell) -> bool:
    """Interpret a spreadsheet cell as a yes/no flag (e.g. the Owned column)."""
    if cell is None:
        return False
    if isinstance(cell, bool):
        return cell
    return str(cell).strip().lower() in ("yes", "y", "true", "1", "owned", "x")


def write_game_tres(game: dict) -> None:
    out_path = os.path.join(GAMES_OUT_DIR, f"{game['id']}.tres")
    # The cover is written as a PATH, not an ext_resource: GameData.cover_image
    # loads it lazily, so Data.gd's startup pass doesn't decode every cover in
    # images2.0/games/. A game with no art gets an empty cover_path, and the UI
    # already draws a name-only card when cover_image is null.
    cover_asset = game.get("cover_asset")
    lines = [
        '[gd_resource type="Resource" script_class="GameData" load_steps=2 format=3 uid="uid://game_%s"]'
        % game["id"],
        "",
        '[ext_resource type="Script" path="res://scripts/resources/GameData.gd" id="1_game"]',
    ]
    lines += [
        "",
        "[resource]",
        'script = ExtResource("1_game")',
        f'id = &"{game["id"]}"',
        f'display_name = "{_escape(game["display_name"])}"',
        f'year = {game["year"]}',
        f'type = {game["type"]}',
        f'games_influenced = {_stringname_array(game["games_influenced"])}',
        f'influence_sources = {_packed_string_array(game["influence_sources"])}',
        f'influence_relations = {_packed_string_array(game["influence_relations"])}',
        f'tags = {_packed_string_array(game["tags"])}',
        "enemy_pool = Array[StringName]([])",
        "item_pool = Array[StringName]([])",
        "special_effects = PackedStringArray()",
        f'cover_path = "{COVERS_DIR_RES + cover_asset if cover_asset else ""}"',
    ]
    lines += [
        f'owned = {"true" if game["owned"] else "false"}',
        f'file_location = "{_escape(game["file_location"])}"',
        f'steam_page = "{_escape(game["steam_page"])}"',
    ]
    # Win % / Win Proof (tools/win_rate_research.py): only when the sheet has a
    # figure, so a game without one keeps GameData's -1 and its file is unchanged.
    if game["win_rate"] is not None:
        lines += [f'win_rate = {game["win_rate"]:g}', f'win_proof = "{_escape(game["win_proof"])}"']
        if game["win_note"]:
            lines.append(f'win_note = "{_escape(game["win_note"])}"')
    lines += [""]
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


def main() -> int:
    if not os.path.exists(XLSX_PATH):
        print(f"ERROR: {XLSX_PATH} not found", file=sys.stderr)
        return 1

    wb = openpyxl.load_workbook(XLSX_PATH)
    if "games" not in wb.sheetnames or "connections" not in wb.sheetnames:
        print(f"ERROR: required sheets missing. Got {wb.sheetnames}", file=sys.stderr)
        return 1

    # Pass 1: read games + build name→id map.
    games: list[dict] = []
    name_to_id: dict[str, str] = {}  # case-preserving display name → id
    lower_to_id: dict[str, str] = {}  # lowercase display name → id (fuzzy fallback)

    for row in wb["games"].iter_rows(min_row=2, values_only=True):
        name = row[0]
        if not name:
            continue
        name = str(name).strip()
        year_cell = row[1]
        type_cell = row[2]
        tags_cell = row[5] if len(row) > 5 else None
        file_cell = row[6] if len(row) > 6 else None
        # Optional launch columns added after "Owned" (cols 7/8/9). Missing
        # columns just mean "no launch target yet".
        owned_cell = row[7] if len(row) > 7 else None
        file_location_cell = row[8] if len(row) > 8 else None
        steam_page_cell = row[9] if len(row) > 9 else None
        # Win %, Win Proof and Win Note (cols 10/11/12), written by
        # tools/win_rate_research.py.
        win_cell = row[10] if len(row) > 10 else None
        proof_cell = row[11] if len(row) > 11 else None
        note_cell = row[12] if len(row) > 12 else None

        gid = id_for(name)
        type_key = (str(type_cell).strip().lower() if type_cell else "traditional")
        type_val = TYPE_MAP.get(type_key, 3)

        tags: list[str] = []
        if tags_cell:
            tags = [t.strip() for t in str(tags_cell).split(",") if t.strip()]

        year = int(year_cell) if isinstance(year_cell, (int, float)) else 0

        games.append({
            "id": gid,
            "display_name": name,
            "year": year,
            "type": type_val,
            "tags": tags,
            "file_col": (str(file_cell).strip() if file_cell else None),
            "owned": _truthy(owned_cell),
            "file_location": (str(file_location_cell).strip() if file_location_cell else ""),
            "steam_page": (str(steam_page_cell).strip() if steam_page_cell else ""),
            "win_rate": (round(float(win_cell), 1) if isinstance(win_cell, (int, float)) else None),
            "win_proof": (str(proof_cell).strip() if proof_cell else ""),
            "win_note": (str(note_cell).strip() if note_cell else ""),
            "games_influenced": [],  # filled in pass 2
            "influence_sources": [],   # index-aligned with games_influenced
            "influence_relations": [],
            "cover_asset": None,     # filled below
        })
        name_to_id[name] = gid
        lower_to_id[name.lower()] = gid

    # Pass 2: connections → games_influenced (deduped, deterministic order).
    seen: dict[str, set[str]] = {g["id"]: set() for g in games}
    games_by_id: dict[str, dict] = {g["id"]: g for g in games}
    unresolved: set[str] = set()
    skipped = 0
    # Columns: Influencer | Influencee | Influencer Time | Dev/Series Relation | Source.
    # The last two used to be dropped on the floor; they are the evidence behind
    # each claim and the thing that tells a sequel apart from an influence, so
    # they now ride along index-aligned with games_influenced.
    for row in wb["connections"].iter_rows(min_row=2, values_only=True):
        a, b = row[0], row[1]
        if not a or not b:
            continue
        a_name, b_name = str(a).strip(), str(b).strip()
        a_id = name_to_id.get(a_name) or lower_to_id.get(a_name.lower())
        b_id = name_to_id.get(b_name) or lower_to_id.get(b_name.lower())
        if a_id is None:
            unresolved.add(a_name); skipped += 1; continue
        if b_id is None:
            unresolved.add(b_name); skipped += 1; continue
        if b_id in seen[a_id]:
            continue
        seen[a_id].add(b_id)
        relation = "dev/series" if _truthy(row[3] if len(row) > 3 else None) else ""
        source = str(row[4]).strip() if len(row) > 4 and row[4] not in (None, "") else ""
        games_by_id[a_id]["games_influenced"].append(b_id)
        games_by_id[a_id]["influence_sources"].append(source)
        games_by_id[a_id]["influence_relations"].append(relation)

    # Pass 3: resolve covers in place (images2.0/games/ is the only cover home).
    os.makedirs(COVERS_DIR, exist_ok=True)
    os.makedirs(GAMES_OUT_DIR, exist_ok=True)

    missing_cover = 0
    for g in games:
        g["cover_asset"] = find_cover(g["file_col"], g["display_name"])
        if g["cover_asset"] is None:
            missing_cover += 1

    # Wipe stale .tres files (so removed games don't linger) — but keep the
    # README if there ever is one.
    for fname in os.listdir(GAMES_OUT_DIR):
        if fname.endswith(".tres"):
            os.remove(os.path.join(GAMES_OUT_DIR, fname))

    # Pass 4: write .tres files.
    for g in games:
        write_game_tres(g)

    total_connections = sum(len(g["games_influenced"]) for g in games)
    with_source = sum(1 for g in games for src in g["influence_sources"] if src)
    dev_series = sum(1 for g in games for rel in g["influence_relations"] if rel)
    print(f"[import-games-godot] {len(games)} games written to {os.path.relpath(GAMES_OUT_DIR, PROJECT_ROOT)}")
    print(f"[import-games-godot] {total_connections} connections baked in")
    print(f"[import-games-godot] {with_source} connections carry a source, "
          f"{dev_series} are a sequel / same devs")
    print(f"[import-games-godot] covers resolved from {os.path.relpath(COVERS_DIR, PROJECT_ROOT)}")
    print(f"[import-games-godot] {missing_cover} games have no cover art (written without one)")
    if unresolved:
        print(f"[import-games-godot] {skipped} connection rows skipped — unresolved names: {sorted(unresolved)}")

    # (The computed Atlas star chart that used to be re-baked here is gone, 28 Nov
    # 2026: the map is the owner's drawing, tools/bake_drawio_map.py, which a new
    # game reaches only once the drawio has it.)
    _research_reminder(games)
    _refresh_research()
    return 0


# A game is not finished arriving until it has been researched: what
# influenced it, its tags, and what its enemies, items, events, characters,
# statuses and places could give this game. `research.py new` starts all of it
# for every game missing from this ledger; it is checked in so the next session
# knows which games those are.
RESEARCH_LEDGER = os.path.join(SCRIPT_DIR, "..", "research", "ledger.json")


def _refresh_research() -> None:
    """A new upload of the workbook can carry connections (and any other row)
    the owner copied across from the research sheet, so the research sheet is
    brought up to date with it: `sync` takes any edits waiting in
    Research.xlsx first and then rebuilds, which marks what is now on the sheet
    as `on sheet` and lists anything the two disagree about. Never fatal: the
    import has already succeeded by the time this runs."""
    script = os.path.join(SCRIPT_DIR, "research.py")
    try:
        rc = subprocess.call([sys.executable, script, "sync"])
    except OSError as e:
        rc = str(e)
    if rc:
        print(f"[import-games-godot] research.py sync did not finish ({rc}); run it by hand")


def _research_reminder(games: list[dict]) -> None:
    try:
        with open(RESEARCH_LEDGER, encoding="utf8") as f:
            done = json.load(f)
    except (OSError, ValueError):
        done = {}
    waiting = [g["display_name"] for g in games if g["display_name"] not in done]
    if not waiting:
        return
    print(f"[import-games-godot] {len(waiting)} game(s) not researched yet: {', '.join(waiting)}")
    print("[import-games-godot]   python3 tools/research.py new   (every kind of research, over just these games;")
    print("[import-games-godot]   it prints the hand work left. docs/research.md has the steps)")


if __name__ == "__main__":
    sys.exit(main())
