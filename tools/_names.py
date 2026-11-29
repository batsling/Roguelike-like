"""Names shared by two games (the owner, 29 Nov 2026).

WHEN TWO THINGS FROM DIFFERENT GAMES SHARE A NAME, BOTH CARRY THEIR GAME IN
PARENTHESES: `Garlic (Vampire Survivors)` the weapon and `Garlic (Backpack
Battles)` the trinket, `Fanny Pack (The Binding of Isaac: Rebirth)` the relic and
`Fanny Pack (Backpack Battles)` the bag. The parenthesis is part of the NAME — what
the player reads, and what other sheets type to point at the row — but not of the
ID: `strip_game` takes it off before an id is made, so `garlic` stays `garlic`
(saves, art and the Collection's record keep working) and the weapon is the
`garlic` among weapons, as the trinket is among trinkets. Only a parenthesis that
names a GAME is taken off; `Spike Slime (L)` and `Shopkeeper (Isaac)` keep theirs.

`tools/check_name_doubles.py` (CI) fails a double that has not been given its
game.
"""

import glob
import os
import re

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
_GAMES = None
_TRAILING = re.compile(r"^(.*\S)\s*\(([^()]+)\)\s*$")
_NAME_RE = re.compile(r'^display_name = "((?:[^"\\]|\\.)*)"', re.M)


def game_names() -> set:
    """Every game's display name, lower-cased, off data/games/."""
    global _GAMES
    if _GAMES is None:
        _GAMES = set()
        for path in glob.glob(os.path.join(ROOT, "data", "games", "*.tres")):
            with open(path, encoding="utf-8") as f:
                m = _NAME_RE.search(f.read(4096))
            if m:
                _GAMES.add(m.group(1).replace('\\"', '"').strip().lower())
    return _GAMES


def game_of(name) -> str:
    """The game a name's trailing parenthesis names, or ""."""
    m = _TRAILING.match(str(name or ""))
    if m and m.group(2).strip().lower() in game_names():
        return m.group(2).strip()
    return ""


def strip_game(name) -> str:
    """`name` without a trailing `(<a game>)`; unchanged otherwise."""
    text = "" if name is None else str(name)
    m = _TRAILING.match(text)
    if m and m.group(2).strip().lower() in game_names():
        return m.group(1)
    return text
