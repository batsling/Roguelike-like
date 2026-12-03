#!/usr/bin/env python3
"""
Generate the songs of ROGUELIKE RADIO (docs/roguelike-radio.md) from the `radio`
sheet of tools/Roguelikes.xlsx into ONE file, data/songs.json: the songs as
COLUMNS (one array per field, row i of each is song i), which Data turns into a
SongData per song. One file, not one per song: 3,112 separate .tres were the
biggest single cost of the game's boot. Columns in JSON, not a .tres of
sub-resources: a SongLibrary of 3,112 SongData sub-resources took ~190 ms to
parse at every boot, the columns ~20 ms to parse and build (27 Nov 2026,
docs/performance-backlog.md §8). The script keeps its old name.

  radio: Name | Artist | Album | Year | Game | File | Tags

The audio is the player's own and is never in the repo; `File` only names it.
`Game` may be a game's display name or its id, and must be a game in the
catalog: a song is unlocked by playing that game, drawn at random from its songs
still locked (Radio.earned has the rule). A row with no `Game` is never drawn.
The sheet once had `Unlock` and `Count` columns, one rule per song; they were
taken off in October 2026 (tools/oneshots/_radio_random_unlocks_setup.py), and a sheet
that still has them is refused rather than silently ignored, and so is one
missing any of the seven columns. It also once had an `Image` column for album
art; the owner took it off on 12 Oct 2026, because a song's picture is its
game's cover and nothing else, so that is what the radio shows.
A `menu` tag marks the game's menu song: the first song a game gives is its
menu song, if it has one (docs/roguelike-radio.md §3).

The file is REWRITTEN whole: a row deleted from the sheet takes its song with
it, so the example row the sheet was created with goes away the moment it is
deleted. (The old data/songs/ folder is removed if it is still there.)

  python3 tools/generate_song_tres.py           # write data/songs.json
  python3 tools/generate_song_tres.py --list    # print the parse, write nothing
"""

import argparse
import glob
import json
import os
import re
import shutil
import sys

import openpyxl

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_status_tres as dsl  # noqa: E402  (PROJECT_ROOT, XLSX_PATH, rows)
from _sheet import clean as _clean, plain_slug  # noqa: E402  (tools/_sheet.py: the generators' one copy)

PROJECT_ROOT = dsl.PROJECT_ROOT
XLSX_PATH = dsl.XLSX_PATH
OUT_PATH = os.path.join(PROJECT_ROOT, "data", "songs.json")
OLD_LIBRARY = os.path.join(PROJECT_ROOT, "data", "songs.tres")  # a SongLibrary, before 27 Nov 2026
# The columns, in the order the file lists them. Data reads them by name.
COLUMNS = ("id", "title", "artist", "album", "year", "game_id", "file", "tags")
OLD_DIR = os.path.join(PROJECT_ROOT, "data", "songs")   # one .tres per song, before Nov 2026
GAMES_DIR = os.path.join(PROJECT_ROOT, "data", "games")
SHEET = "radio"

# The columns songs no longer have, and what to do about one still there (see
# the docstring).
RETIRED = {
    "Unlock": "songs are drawn at random now; run tools/oneshots/_radio_random_unlocks_setup.py",
    "Count": "songs are drawn at random now; run tools/oneshots/_radio_random_unlocks_setup.py",
    "Image": "every song shows its game's cover; delete the column",
}
# Every column the generator reads. A missing one is refused by name: read as
# blank on every row instead, a renamed `Tags` would quietly take every song off
# its stations and out of the `menu` rule (docs/roguelike-radio.md §3).
HEADERS = ("Name", "Artist", "Album", "Year", "Game", "File", "Tags")
AUDIO = (".mp3", ".ogg", ".wav")


def game_index() -> dict:
    """lower-cased display name AND id -> id, read off data/games/*.tres.

    Only the two fields are read, by regex — the generator never loads a game.
    """
    out = {}
    for path in glob.glob(os.path.join(GAMES_DIR, "*.tres")):
        with open(path, encoding="utf-8") as f:
            head = f.read(2048)
        gid = re.search(r'^id = &"([^"]+)"', head, re.M)
        name = re.search(r'^display_name = "((?:[^"\\]|\\.)*)"', head, re.M)
        if not gid:
            continue
        out[gid.group(1).lower()] = gid.group(1)
        if name:
            out[name.group(1).replace('\\"', '"').lower()] = gid.group(1)
    return out


def _int(raw, what: str, name: str) -> int:
    s = _clean(raw)
    if not s:
        return 0
    try:
        return int(float(s))
    except ValueError:
        raise ValueError("radio %s: %s %r is not a number" % (name, what, raw))


def song_row(row, games: dict) -> tuple:
    name = _clean(row.get("Name"))
    artist = _clean(row.get("Artist"))
    if not name:
        raise ValueError("radio: a row has no Name")
    sid = plain_slug("%s %s" % (name, artist) if artist else name)

    game_raw = _clean(row.get("Game"))
    game_id = games.get(game_raw.lower(), "") if game_raw else ""
    if game_raw and not game_id:
        raise ValueError("radio %s: Game %r is not a game in the catalog "
                         "(use its name as the games sheet spells it, or its id)"
                         % (name, game_raw))


    file = _clean(row.get("File"))
    if file and os.path.splitext(file)[1].lower() not in AUDIO:
        raise ValueError("radio %s: File %r must be one of %s"
                         % (name, file, " ".join(AUDIO)))

    tags = [t.strip().lower() for t in _clean(row.get("Tags")).split(",") if t.strip()]
    for t in tags:
        if t.startswith("*"):
            raise ValueError("radio %s: tag %r may not start with * (the radio keeps "
                             "those for its own stations, like *favorites)" % (name, t))

    return sid, {
        "id": sid,
        "title": name,
        "artist": artist,
        "album": _clean(row.get("Album")),
        "year": _int(row.get("Year"), "Year", name),
        "game_id": game_id,
        "file": file,
        "tags": tags,
    }


def library_json(songs: dict) -> str:
    """The whole library as columns, in id order (the order Data always listed
    songs in, so every list of songs keeps its order). One line per column, so a
    diff of the file still says which field moved."""
    ids = sorted(songs)
    lines = ['{"format": 1, "count": %d,' % len(ids)]
    for i, col in enumerate(COLUMNS):
        values = [songs[sid][1][col] for sid in ids]
        tail = "," if i < len(COLUMNS) - 1 else ""
        lines.append(' "%s": %s%s' % (col, json.dumps(values, ensure_ascii=False), tail))
    lines.append("}")
    return "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", action="store_true", help="print, do not write")
    args = ap.parse_args()

    wb = openpyxl.load_workbook(XLSX_PATH, data_only=True)
    if SHEET not in wb.sheetnames:
        raise SystemExit("%s has no %r sheet — run tools/oneshots/_radio_sheet_setup.py"
                         % (XLSX_PATH, SHEET))
    header = [str(c.value).strip() if c.value is not None else "" for c in wb[SHEET][1]]
    stale = [h for h in RETIRED if h in header]
    if stale:
        raise SystemExit("radio: the sheet still has %s — %s"
                         % (" and ".join(stale), RETIRED[stale[0]]))
    missing = [h for h in HEADERS if h not in header]
    if missing:
        raise SystemExit("radio: the sheet is missing %s (the columns are %s)"
                         % (" and ".join(missing), " | ".join(HEADERS)))
    games = game_index()
    songs = {}
    for row in dsl.rows(wb[SHEET]):
        sid, text = song_row(row, games)
        if sid in songs:
            raise ValueError("radio: two rows make the song id %r — give them "
                             "different names or artists" % sid)
        songs[sid] = (row, text)

    if args.list:
        for sid, (_row, text) in songs.items():
            print("=== %s ===\n%s" % (sid, json.dumps(text, ensure_ascii=False, indent=1)))
        return

    with open(OUT_PATH, "w", encoding="utf-8") as f:
        f.write(library_json(songs))
    if os.path.isdir(OLD_DIR):
        shutil.rmtree(OLD_DIR)
    if os.path.exists(OLD_LIBRARY):
        os.remove(OLD_LIBRARY)
    print("Wrote %d songs to %s" % (len(songs), OUT_PATH))
    for sid in songs:
        print("  -", sid)


if __name__ == "__main__":
    main()
