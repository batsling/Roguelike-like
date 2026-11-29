#!/usr/bin/env python3
"""No two things from DIFFERENT games share a name without saying which game.

THE RULE (the owner, 29 Nov 2026): when two things share a name, both carry
their game in parentheses — `Garlic (Vampire Survivors)` the weapon beside
`Garlic (Backpack Battles)` the trinket. tools/_names.py takes the parenthesis
off again before an id is made, so the rename moves no id.

What this reads: the display name and source game of every content row in
data/ that a player can meet by name — relics, every kind of loot, characters,
enemies, bosses, events, objects, shopkeepers, locations and curses. A double
inside ONE game (Isaac the character and Isaac the boss, the Golden Idol event
and relic) is left alone: a game in parentheses would not tell those apart.
Stats and statuses are left out: Strength the stat and Strength the status are
one idea, not a double.

  python3 tools/check_name_doubles.py      # exit 0 clean, 1 with findings
"""

import collections
import glob
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _names  # noqa: E402

ROOT = _names.ROOT
FOLDERS = ["items2.0", "trinkets2.0", "weapons2.0", "cards2.0", "bags2.0", "potions2.0",
           "scrolls2.0", "wands2.0", "curses2.0", "characters2.0", "enemies2.0",
           "bosses2.0", "events2.0", "objects2.0", "shopkeepers", "locations"]
NAME = re.compile(r'^display_name = "((?:[^"\\]|\\.)*)"', re.M)
GAME = re.compile(r'^source_game = "((?:[^"\\]|\\.)*)"', re.M)


def rows():
    for folder in FOLDERS:
        for path in sorted(glob.glob(os.path.join(ROOT, "data", folder, "*.tres"))):
            with open(path, encoding="utf-8") as f:
                head = f.read(4096)
            n, g = NAME.search(head), GAME.search(head)
            if n:
                yield (n.group(1), g.group(1) if g else "", os.path.relpath(path, ROOT))


def _games(game: str) -> set:
    """A row's games: `source_game` can list several ("The Binding of Isaac, The
    Binding of Isaac: Rebirth"), which are one game's versions, not two games."""
    return {g.strip().lower() for g in game.split(",") if g.strip()}


def findings() -> list:
    groups = collections.defaultdict(list)
    for name, game, path in rows():
        groups[_names.strip_game(name).strip().lower()].append((name, game, path))
    out = []
    for key, members in sorted(groups.items()):
        for name, game, path in members:
            mine = _games(game)
            # A row with no game (a shopkeeper, a Rogue potion) cannot be told apart
            # by one, and rows sharing a game are one game's double.
            others = [(n, g) for n, g, p in members if p != path
                      and mine and _games(g) and not (mine & _games(g))]
            if not others:
                continue
            if _names.game_of(name).lower() not in mine:
                out.append("%s: %r is also a name in %s — call it %r"
                           % (path, name, ", ".join(sorted({g for _, g in others})),
                              "%s (%s)" % (_names.strip_game(name), game.split(",")[0].strip())))
    return out


def main():
    found = findings()
    for line in found:
        print(line)
    if found:
        print("\n%d name(s) shared between games without their game in parentheses "
              "(tools/_names.py). Rename them in their sheet." % len(found))
        return 1
    print("ok — no name is shared between two games without saying which")
    return 0


if __name__ == "__main__":
    sys.exit(main())
