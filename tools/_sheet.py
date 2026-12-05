"""What every generator does with a cell of `tools/Roguelikes.xlsx`, in one place.

WHY THIS EXISTS. Each `generate_*_tres.py` used to carry its own copy of these
helpers, and the copies had drifted (3 Dec 2026): `slugify` came in five
variants, and only nine of the sixteen took a game's name off the end
(`Garlic (Vampire Survivors)` -> `garlic`, tools/_names.py). Abilities, pills,
statuses, mechanics and players did not, nor did events, objects, curses and
shopkeepers, which borrowed the status sheet's copy, so the owner's rule for
names two games share held in some sheets and not others. The workbook override
was read from six different environment variables. Generators that wanted a
helper imported ANOTHER generator for it (`generate_song_tres` loaded the
1,300-line status DSL for `_clean`).

Two id rules, kept apart on purpose: `slugify` for a piece of content's display
name, and `plain_slug` for everything else — a song's id, which every player's
unlocks are keyed on, must not start stripping game names out of track titles.

Now there is one copy of each, and a generator imports what it uses under the
name it already called it (`from _sheet import clean as _clean`), so no call site
moved and `dsl._clean` still answers for the scripts that reach through a
neighbour. `tools/check_data_sync.py` is the proof that nothing changed: every
generator over the checked-in workbook, zero drift, before and after.
"""

import os
import re

import _names

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)

# The workbook every generator reads. `ROGUELIKES_XLSX` points them all somewhere
# else at once (a scratch copy, a test fixture); `CARDS_XLSX` is the name ten of
# them used to read, still honoured.
XLSX_PATH = os.environ.get("ROGUELIKES_XLSX") or os.environ.get(
    "CARDS_XLSX", os.path.join(PROJECT_ROOT, "tools", "Roguelikes.xlsx"))


def clean(v) -> str:
    """Trim a cell; blank, `N/A` and `None` all mean the cell is empty."""
    s = ("" if v is None else str(v)).strip()
    return "" if s.upper() in ("", "N/A", "NONE") else s


def plain_slug(text) -> str:
    """Lower case, apostrophes gone, every other run of non-alphanumerics one
    underscore. The id rule for anything that is NOT a piece of content's
    display name — a song's `title artist`, above all, whose ids are saved in
    every player's unlocks and must never move (`What's in the Box?` is
    `whats_in_the_box_chipzel`, and stays it)."""
    s = ("" if text is None else str(text)).strip().lower().replace("'", "")
    return re.sub(r"[^a-z0-9]+", "_", s).strip("_")


def slugify(name) -> str:
    """A CONTENT id from a display name: the name's game comes off first
    (`Garlic (Vampire Survivors)` -> `garlic`, tools/_names.py), then
    `plain_slug`. Cards add one rule of their own on top (`? Card` ->
    `question_mark_card`, generate_card2_tres.slugify); it stays theirs, because
    the event `This or That?` has been `this_or_that` since it was written."""
    return plain_slug(_names.strip_game(name))


def gd_str(s) -> str:
    """`s` escaped for the inside of a GDScript string literal, on one line."""
    s = "" if s is None else str(s)
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", " ")


def gd_value(v) -> str:
    """A Python value as a GDScript literal (bool, number, string, list, dict)."""
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, str):
        return '"%s"' % gd_str(v)
    if isinstance(v, list):
        return "[" + ", ".join(gd_value(x) for x in v) + "]"
    if isinstance(v, dict):
        return "{" + ", ".join('"%s": %s' % (gd_str(k), gd_value(val)) for k, val in v.items()) + "}"
    raise TypeError(type(v))


def to_int(v, default=0) -> int:
    """A cell as an int (`3`, `3.0`, `"3"`), or `default` when it is not one."""
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return default


def _headers(sheet) -> list:
    return [str(c.value).strip() if c.value is not None else "" for c in sheet[1]]


def rows(sheet):
    """Each data row as {header: value}, skipping any row whose FIRST cell is
    empty — the key column, so a row with no name is not a row."""
    headers = _headers(sheet)
    for r in sheet.iter_rows(min_row=2, values_only=True):
        if not r or r[0] is None:
            continue
        yield dict(zip(headers, r))


def filled_rows(sheet):
    """Each data row as {header: value}, skipping only rows that are blank
    THROUGHOUT. A row with a value somewhere but no name still comes through, so
    the generator can refuse it out loud instead of dropping it in silence (the
    achievements, mechanics and players sheets read this way)."""
    headers = _headers(sheet)
    for r in sheet.iter_rows(min_row=2, values_only=True):
        if not r or all(v is None or str(v).strip() == "" for v in r):
            continue
        yield dict(zip(headers, r))
