#!/usr/bin/env python3
"""Win rates: the share of a game's Steam players who have ever won it, read off
its achievements — and the two `games` columns that hold it.

WHY. The owner asked (5 Dec 2026) whether a game's difficulty could be looked up
somewhere, then for this research pass and "two new columns for the win
percentage and then the proof link" on the games sheet. The test bot reads the
figure as how often it beats that game (scripts/dev/PlayBot.gd, `_game_odds`).

WHERE IT COMES FROM. Every game with achievements on Steam has a public page,
https://steamcommunity.com/stats/<app>/achievements/, listing each achievement
with the share of the game's owners who have earned it. Most roguelikes have
one for winning a run ("Win a Run", "Beat the game", "Clear an escape attempt"),
often one per character or difficulty too. Every one of those is a LOWER BOUND
on "has ever won": nobody earns "beat the game with the Silent" without having
beaten the game. So the figure is the HIGHEST share among the achievements that
mean winning a whole run, whatever their condition, and that page is the proof.

What counts as winning a run is judged from each achievement's name and
description (`judge`): a verb of winning (win, beat, complete, finish, clear…)
applied to the whole thing (a run, the game, a campaign, an escape attempt), a
victory, an ending, the final boss, the final battle or floor, the credits.
Winning a battle, a floor, an act or a daily challenge's single fight is not;
nor is anything a tutorial, a demo or an easy mode hands out, since those would
overstate it.

RESEARCHED WINS. A game whose win is named only by its last boss ("Beat the Hand
of the King") or its last place ("Escape Tartarus") is not found by the rule.
Those were looked up one by one (5 Dec 2026), in each game's wiki where it has
one, and written to research/win_achievements.csv: the game, the achievement,
what it is (`the final boss`, `the ending`…), the source and the evidence. An
achievement listed there counts as a plain win. Add a row to fix a game the
rule misses; the next run picks it up.

THE EASIEST WIN, AND THE NOTE. With no plain win, the figure is the EASIEST win
the game has an achievement for, whatever its condition: the highest share, so
the nearest to "ever won" (the owner: "Easiest one and then add a note column
for it"). The `Win Note` column says what the figure is, blank for a plain win:
"No plain win; the easiest is "Ruby": Beat the game with the Ironclad", or
"The final boss: "The last rampart falls...": Beat the Hand of the King".

READ IT AS: of everyone who owns the game on Steam, this share has won at least
once. It is not a chance per attempt, and it counts owners who barely played,
so it runs low; what it is good for is telling hard games from easy ones.

WHAT IT WRITES.
    research/win_rates.csv   one row per game: the figure, the achievement it came
                             from and its condition, the other wins found, the
                             proof, Status, and the owner's columns. The source of
                             truth, checked in.
    tools/Research.xlsx      the `win rates` sheet, built from the CSV, for review.
    tools/Roguelikes.xlsx    with --apply: `games` columns K `Win %`, L
                             `Win Proof` (a link) and M `Win Note`, then
                             import-games-godot.py, which carries all three into
                             data/games/ (GameData .win_rate / .win_proof /
                             .win_note).
It reads research/win_achievements.csv (above), which is written by hand.

THE OWNER'S COLUMNS. In `win rates`, write `no` in Owner to keep a game's figure
off the games sheet, `yes` to let a row marked `to check` onto it, or overwrite
its Win %, Achievement, Proof or Note to correct the pick. The next run reads the
sheet FIRST: a row whose cells differ from what was built is the owner's, and
is never recomputed after that (`Picked By` = owner).

    python3 tools/win_rate_research.py               # sync, fetch what isn't cached, pick, write CSV + Research.xlsx
    python3 tools/win_rate_research.py --apply       # ...then the games sheet's three columns, then re-import
    python3 tools/win_rate_research.py --offline     # no fetching: rebuild from the cache
    python3 tools/win_rate_research.py --game Hades  # one game's achievements, each with how it was judged

Pages are cached in `.influence_work/wins/<app>.json` (gitignored). A first run
reads ~730 pages and takes about fifteen minutes; reruns fetch only games with
no cached page. `--refresh` fetches every page again (the figures move as
people play). `tools/research.py new` runs this for games just ported.
"""

import argparse
import concurrent.futures as cf
import csv
import datetime
import json
import os
import re
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

import openpyxl  # reads Roguelikes.xlsx read-only; the write goes through _xlsx_surgery

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import research_book  # noqa: E402
from _xlsx_surgery import Workbook, col_name  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
XLSX = os.path.join(ROOT, "tools", "Roguelikes.xlsx")
CSV = os.path.join(ROOT, "research", "win_rates.csv")
CACHE = os.path.join(ROOT, ".influence_work", "wins")
SHEET = "win rates"
UA = "Mozilla/5.0 (research script)"

COLUMNS = ["Game", "Type", "Win %", "Achievement", "Description", "Condition", "Other Wins",
           "Achievements", "Status", "Proof", "Note", "Picked By", "Owner", "Owner Notes"]
# The cells the owner may correct, and the `games` columns three of them land in.
PICK = ["Win %", "Achievement", "Proof", "Note"]
GAMES_HEAD = ["Name", "Year", "Type", "Connected?", "Influencer?", "Tags", "File", "Owned",
              "File Location", "Steam Page"]
WIN_COL, PROOF_COL, NOTE_COL = "Win %", "Win Proof", "Win Note"
# The games sheet's columns past GAMES_HEAD, with their widths.
GAMES_EXTRA = [(WIN_COL, 8), (PROOF_COL, 58), (NOTE_COL, 80)]
# RESEARCHED WINS: the achievement that means winning a game whose achievements
# never say so — its final boss's name, its last act — found in its wiki or
# elsewhere and written down with the source (docs/research.md §6.9). Read by
# `pick`, which counts each as a plain win.
RESEARCHED = os.path.join(ROOT, "research", "win_achievements.csv")
RESEARCHED_COLUMNS = ["Game", "Achievement", "Kind", "Source", "Evidence"]
# A row whose figure is the owner's to check (a guess, or a win under a condition
# so strict it sits far below "ever won"): on the games sheet only with their yes.
CHECK = "to check"

# ── judging an achievement ───────────────────────────────────────────────────

_VERB = r"(?:win|wins|won|winning|beat|beats|beaten|beating|complete|completes|completed|completing|" \
        r"finish|finishes|finished|finishing|clear|clears|cleared|clearing|conquer|conquered|" \
        r"defeat(?:ed)?|survive|survived|escape|escaped)"
_WHOLE = r"(?:run|runs|game|games|campaign|campaigns|expedition|expeditions|journey|adventure|playthrough|" \
         r"descent|ascent|climb|escape attempt|main quest|odyssey|voyage|crusade|pilgrimage|heist)"
# A verb of winning applied to the whole thing: "Win a run", "Beat the game",
# "complete your first run", "finish a full game", "Clear an escape attempt".
# Not "the game mode", "the game over screen".
_NEXT = r"(?:on|in|with|without|as|using|while|after|before|by|for|and|but|or|of|at|within|under|" \
        r"below|once|twice|again|from|to|into|through|until|till|having|when|where|which|that|who|" \
        r"solo|alone|together|is|was|\w+ing|\w+-free|\w+less|\d+)"
# What may come after it: the end, punctuation, or a word that starts what
# narrows it ("on hard", "with every class", "for the first time"). Anything
# else means the word was part of a bigger noun: "a Steamy Games poster
# collection", "a post game dungeon", "the game mode", "the game over screen".
WIN_WHOLE = re.compile(
    rf"\b{_VERB}\s+(?:(?:a|an|the|your|one|any|first|their|its|this)\s+){{0,2}}(?:[\w-]+\s+){{0,2}}?"
    rf"{_WHOLE}\b(?!['’]s)(?=\s*(?:$|[^\w\s-]|{_NEXT}\b))(?!\s*(?:over|plus|mode)\b)", re.I)
WIN_OTHER = [
    # The story only as the game's own: "Finish the story", not "Clear the Upper Story".
    re.compile(rf"\b{_VERB}\s+(?:the|your|its|main)\s+(?:main\s+)?story\b", re.I),
    # The last of anything is the end of the game: "Win the Final Battle", "Complete the
    # final mission", "Purge the final circle", "Complete the finale". Before victory,
    # so "Achieve victory in the final encounter" is read as the final encounter.
    re.compile(rf"\b(?:{_VERB}|purge|purged)\s+(?:in\s+)?(?:the|your)\s+(?:very\s+)?(?:final|last)\s+"
               r"(?:battle|fight|encounter|showdown|floor|stage|level|area|zone|mission|circle|act|chapter)\b", re.I),
    re.compile(r"\bvictor(?:y|ious)\s+(?:in|at)\s+the\s+(?:final|last)\s+(?:battle|fight|encounter|showdown)\b", re.I),
    re.compile(rf"\b{_VERB}\s+the\s+(?:grand\s+)?finale\b", re.I),
    # Victory only as winning the whole thing ("Achieve victory", "First Victory"),
    # never a boss's "Flawless victory" over one fight.
    re.compile(r"\b(?:achieve|achieved|claim|claimed|earn|earned|secure|secured|reach|reached|obtain|"
               r"obtained|win|won|your|a|first|final|true|total|ultimate)\s+(?:first |final |true |total )?"
               r"victor(?:y|ies)\b", re.I),
    re.compile(r"^\W*(?:first |final |true |total |ultimate )?victor(?:y|ious)\W*$", re.I),
    re.compile(r"\b(?:see|saw|seen|reach|reached|get|got|unlock|unlocked|achieve|achieved|complete|"
               r"completed|witness|witnessed|experience|view|watch)\s+(?:\w+\s+){0,2}endings?\b", re.I),
    re.compile(r"\b(?:defeat|defeated|beat|beaten|kill|killed|slay|slain|destroy|destroyed|vanquish|"
               r"vanquished|overcome)\s+(?:the |your |a )?(?:final|last|true final) boss\b", re.I),
    re.compile(r"\b(?:final|last) boss (?:has been |was |is )?(?:defeated|beaten|slain|killed|destroyed)\b", re.I),
    re.compile(r"\b(?:reach|reached|get to|got to|make it to|made it to) the end of the game\b", re.I),
    re.compile(r"\b(?:roll|rolled|see|saw|reach|reached|watch|watched) (?:the )?(?:ending |end |final )?credits\b",
               re.I),
    # Survivor-likes: "Survive the full 20 minutes", "Survive the night".
    re.compile(r"\bsurviv(?:e|ed)\s+(?:the (?:full|whole|entire)\b|the night\b|until (?:dawn|the end)\b|"
               r"(?:all|the full) \d+ (?:minutes|waves|nights|days)\b)", re.I),
]
# What makes a "win" not a win of the whole game: a part of a run, a single
# fight, a mode that hands it out, or the game's own tutorial.
NOT_WHOLE = re.compile(
    r"\b(?:battle|battles|combat|combats|fight|fights|duel|duels|round|rounds|match|matches|encounter|"
    r"encounters|floor|floors|stage|stages|level|levels|area|areas|act|acts|chapter|chapters|wave|waves|"
    r"room|rooms|zone|zones|biome|biomes|sector|sectors|world|worlds|dungeon|dungeons|hand|hands|"
    r"turn|blind|ante|mission|missions|bounty|bounties|contract|contracts|quest|quests|trial|trials|"
    r"tournament|minigame|mini-game|puzzle|puzzles|race|races|day|season|event|events|"
    r"multiplayer|pvp|versus|online|co-?op|ranked|opponent|opponents)\b", re.I)
OVERSTATES = re.compile(
    r"\b(?:tutorial|demo|practice|training|prologue|easy|easiest|story mode|casual|exploration mode|"
    r"explore mode|sandbox|first (?:act|floor|area|stage|level|world|chapter|boss|zone|biome)|"
    r"act (?:1|one|i)\b|chapter (?:1|one)\b|halfway|half way|midway)\b", re.I)
# A condition on the win: still a win, so still a lower bound, but not the plain one.
CONDITION = re.compile(
    r"\b(?:with|without|using|as|under|within|less than|fewer|only|no|never|on|at|in \d+|in a row|"
    r"times|twice|thrice|all|every|each|both|streak|perfect|flawless|deathless|hitless|speed|minutes?|"
    r"seconds?|turns?|days?|daily|weekly|challenge|mode|hard|harder|hardest|nightmare|expert|insane|"
    r"hell|heroic|legendary|true|secret|alternate|alternative|second|another|good|bad|difficulty|"
    r"ascension|stake|heat|torment|curse|cursed|level \d+|\d+|two|three|four|five|ten|after|while|"
    r"before|but|don['’]?t|hardcore|multiplayer|co-?op|group|quick|quickplay|fifth|fourth|third)\b", re.I)
# Inside the match itself ("Win 10 runs", "Complete your first Ascension run"):
# a count or a harder mode. "first", "full" and "1" are not conditions.
COND_IN_HIT = re.compile(
    r"\b(?:[2-9]|\d{2,}|two|three|four|five|ten|hundred|thousand|ascension|hard|harder|hardest|hardcore|nightmare|"
    r"expert|insane|heroic|legendary|daily|weekly|challenge|ironman|endless|new game\+?|ng\+?)\b", re.I)
# A condition so strict the figure sits FAR below "ever won": several wins, every
# character, no damage, a time limit, a hard mode. Such a row is the owner's to
# check (it reaches the games sheet only with their yes), unless a milder win
# of the same game is there to use instead. "Beat the game with every class" at
# 0.8% would make Haque look like the hardest game on the chart.
STRICT = re.compile(
    r"\b(?:[2-9]|\d{2,}|two|three|four|five|ten|hundred|thousand|every|all|each|both|without|never|"
    r"in a row|consecutive|streak|perfect|flawless|deathless|hitless|no damage|under \d|within|less than|"
    r"fewer|times|twice|thrice|hard|harder|hardest|hardcore|nightmare|expert|insane|heroic|legendary|"
    r"ascension(?! (?:0|1)\b)|torment|ironman|don['’]?t|do not|after|while|but|"
    r"(?:second|third|fourth|fifth|\w+th) time)\b", re.I)
_FINAL = re.compile(r"\b(?:the|your)\s+(?:very\s+)?(?:final|last)\s+(?:battle|fight|encounter|showdown|floor|stage|"
                    r"level|area|zone|mission|circle|act|chapter)\b", re.I)
# "Survive the full 20 minutes", "Survive all 30 waves": the number is the game's
# own length, not a condition on the win.
_LENGTH = re.compile(r"^\s*(?:all\s+|the\s+full\s+)?\d+\s+(?:minutes|waves|nights|days)\b", re.I)
_ANY = re.compile(r"\b(?:on|at|with|as|in|using|of|for)?\s*any\s+[\w-]+(?:\s+(?:level|difficulty|mode|"
                  r"character|class|hero|length|setting|seed))?\b", re.I)
# Something other than winning that also earns it: "Play three runs or beat the game".
_ELSE = re.compile(r"^\s*(?:play|reach|get|kill|collect|unlock|find|buy|die|lose|spend|earn|obtain|discover|"
                   r"visit|open|start|enter|use|deal|have)\b", re.I)


def judge(name, desc, title=""):
    """(counts, condition, why, check) for one achievement. `counts`: it is a win
    of the whole game. `condition`: the words that narrow it, or "" for a plain
    win. `check`: why the owner should look before it is used ("" when there is
    nothing to look at). `title` is the game's own name, so "Win a game of Dead
    Finger Dice" is a win of Dead Finger Dice and "Win a game of Knucklebones" is
    a minigame."""
    text = f"{name}. {desc}".strip()
    m = WIN_WHOLE.search(desc) or WIN_WHOLE.search(name)
    hit = m.group(0) if m else ""
    if not hit:
        for rx in WIN_OTHER:
            m = rx.search(desc) or rx.search(name)
            if m:
                hit = m.group(0)
                break
    if not hit:
        return False, "", "no win", ""
    if OVERSTATES.search(text):
        return False, "", f"overstates: {OVERSTATES.search(text).group(0)}", ""
    # "Win a battle", "Complete a floor": the thing won is a part. Judged on the
    # words around the match, so "Beat the game without losing a battle" stays.
    around = desc if hit.lower() in desc.lower() else name
    head = around[:around.lower().find(hit.lower()) + len(hit) + 25]
    # ...but "the final battle", "the last floor" is the end of the whole thing.
    whole, head = _FINAL.sub(" ", hit), _FINAL.sub(" ", head)
    if re.match(r"surviv", hit, re.I):  # "Survive all 30 waves" is the whole game
        whole, head = (re.sub(r"\b\d+\s+(?:minutes|waves|nights|days)\b", " ", s, flags=re.I) for s in (whole, head))
    if NOT_WHOLE.search(whole) or (not WIN_WHOLE.search(hit) and NOT_WHOLE.search(head)):
        part = NOT_WHOLE.search(whole) or NOT_WHOLE.search(head)
        return False, "", f"a part, not the whole: {part.group(0)}", ""
    # "a game of Knucklebones", "3 games against Thomas": another game, played
    # inside this one.
    rest = around[around.lower().find(hit.lower()):]
    if re.search(r"\bgames?\s+(?:against|versus|vs)\b", rest, re.I):
        return False, "", "a game inside the game: against someone", ""
    # A sports game's "game" is one match of its season: "Win an elite game with
    # the mercy rule", "Win a game with the lower score".
    if re.search(r"\b(?:score|scored|mercy rule|margin|elite (?:game|team)|overtime|penalt(?:y|ies)|"
                 r"half-?time|season)\b", text, re.I):
        return False, "", "a match of a sports season", ""
    of = re.search(r"\bgames? of\s+([\w'’&:-]+)", rest, re.I)
    if of and title:
        first = re.sub(r"[^\w]", "", title.split()[0].lower()) if title.split() else ""
        if re.sub(r"[^\w]", "", of.group(1).lower()) != first and of.group(1).lower() not in ("the", "a"):
            return False, "", f"a game inside the game: {of.group(0)}", ""
    if re.search(r"\bor\b", desc):
        for alt in re.split(r"\bor\b", desc):
            if _ELSE.search(alt) and not (WIN_WHOLE.search(alt) or any(rx.search(alt) for rx in WIN_OTHER)):
                return False, "", f"earned without winning: {alt.strip()[:40]}", ""
    # The name says winning ("Victory") but the description wins a PART ("Win a
    # match", "Finish act three"): the last act, or one fight. The owner's call.
    if around is name and desc and NOT_WHOLE.search(desc) and not WIN_WHOLE.search(desc):
        return True, desc.strip(" .!")[:60], f"win: {hit}", "the name says winning, the description a part"
    # The condition: in the match ("Win 10 runs"), else what follows the win in
    # its sentence, else what leads up to it — always read in the description
    # when there is one, since a name ("Victory...?") says little.
    survive = re.match(r"surviv", hit, re.I)
    inner = None if survive else COND_IN_HIT.search(hit)
    if inner:
        words = (hit[inner.start():] + around[around.lower().find(hit.lower()) + len(hit):]).strip(" .!,")[:60]
    else:
        src = desc if desc else name
        at = src.lower().find(hit.lower())
        after, before = (src[at + len(hit):], src[:at]) if at >= 0 else (src, "")
        words = ""
        for part in (after, before):
            # "on any difficulty", "(any length)": no narrower than the plain win.
            part = _ANY.sub(" ", part)
            if survive:
                part = _LENGTH.sub(" ", part)
            cond = CONDITION.search(part)
            if cond:
                words = part[cond.start():].strip(" .!,()")[:60]
                break
    strict = STRICT.search(words) if words else None
    return True, words, f"win: {hit}", f"a strict condition ({strict.group(0)}), far below" if strict else ""


# THE LAST ACT, as a guess: a game with no achievement that says winning but a
# numbered series of acts ("Defeat Act 1", "Defeat Act 2", "Defeat Act 3") may end
# at its highest. It may not, so the guess is the owner's to confirm: it reaches
# the games sheet only with their `yes`.
_ACT = re.compile(rf"\b{_VERB}\s+(?:the\s+)?(act|chapter|world|zone|biome|stage|area)\s+"
                  rf"(\d+|i{{1,3}}|iv|v|one|two|three|four|five|six)\b(?!\s*-)", re.I)
_ROMAN = {"i": 1, "ii": 2, "iii": 3, "iv": 4, "v": 5,
          "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6}


def last_act(achievements):
    """(pct, achievement, "Act N") for the highest of a numbered series of at
    least three, or None."""
    series = {}
    for a in achievements:
        # A DLC's act is past the game's own end (NecroDancer's zone 5 is Amplified's).
        if a.get("pct") is None or a.get("dlc") or re.search(r"\bdlc\b", a["desc"], re.I):
            continue
        m = _ACT.search(a["desc"]) or _ACT.search(a["name"])
        if not m or re.search(r"\b(?:without|under|within|in \d|times|hard|only|no )\b", a["desc"], re.I):
            continue
        n = m.group(2).lower()
        n = int(n) if n.isdigit() else _ROMAN[n]
        series.setdefault(m.group(1).lower(), {}).setdefault(n, a)
    best = None
    for kind, acts in series.items():
        if len(acts) >= 3 and max(acts) >= 3:
            top = max(acts)
            a = acts[top]
            if best is None or top > best[2]:
                best = (a["pct"], a, top, kind)
    return (best[0], best[1], f"{best[3].title()} {best[2]}") if best else None


# ── Steam ────────────────────────────────────────────────────────────────────

_pace = threading.Lock()
_last = [0.0]


def get(url, timeout=40, tries=5):
    """GET with a polite pace (one request every 0.6 s across threads) and a
    long wait on 429. Returns (status, text)."""
    for attempt in range(tries):
        with _pace:
            wait = 0.6 - (time.time() - _last[0])
            if wait > 0:
                time.sleep(wait)
            _last[0] = time.time()
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en"})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.status, r.read().decode("utf-8", "ignore")
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503, 504):
                time.sleep(20 * (attempt + 1))
                continue
            return e.code, ""
        except Exception:
            time.sleep(5 * (attempt + 1))
    return 0, ""


def proof_url(aid):
    return f"https://steamcommunity.com/stats/{aid}/achievements/"


def _parse_page(page):
    """The achievements on a community stats page: [{key, api, name, desc,
    hidden, dlc, pct}], or None when the page carries no achievement data."""
    m = re.search(r'id="valve-ssr-data"[^>]*>(.*?)</script>', page, re.S)
    if not m:
        return None
    try:
        q = json.loads(json.loads(m.group(1))["renderContext"]["queryData"])
    except (ValueError, KeyError, TypeError):
        return None
    schema, pct = None, {}
    for qu in q.get("queries", []):
        key, data = qu.get("queryKey", []), (qu.get("state") or {}).get("data")
        if not key or not isinstance(data, dict):
            continue
        if key[-1] == "schema_v2":
            schema = data
        elif key[-1] == "globalpercentages":
            pct = data.get("percentages") or {}
    if schema is None:
        return None
    out = []
    for g in schema.get("groups", []):
        for a in g.get("achievements", []):
            p = pct.get(str(a.get("internal_key")))
            out.append({"key": a.get("internal_key"), "api": a.get("api_name", ""),
                        "name": a.get("name", ""), "desc": a.get("description", ""),
                        "hidden": bool(a.get("hidden")), "dlc": int(g.get("dlcappid") or 0),
                        "pct": round(float(p), 1) if p is not None else None})
    return out


def fetch(aid, refresh=False):
    """A game's achievements, cached: {"aid", "fetched", "achievements": [...]}.
    An empty list is a game with none. None when Steam would not say (not
    cached, so a rerun tries again)."""
    os.makedirs(CACHE, exist_ok=True)
    fn = os.path.join(CACHE, f"{aid}.json")
    if os.path.exists(fn) and not refresh:
        return json.load(open(fn, encoding="utf8"))
    status, page = get(proof_url(aid) + "?l=english")
    ach = _parse_page(page) if status == 200 else None
    if ach is None:
        # No achievement data on the page: the Web API tells a game that has
        # none (403, or an empty list) from a page that failed to load.
        st, body = get("https://api.steampowered.com/ISteamUserStats/"
                       f"GetGlobalAchievementPercentagesForApp/v0002/?gameid={aid}&format=json")
        if st == 403:
            ach = []
        elif st == 200:
            try:
                listed = json.loads(body)["achievementpercentages"]["achievements"]
            except (ValueError, KeyError, TypeError):
                listed = []
            if listed:
                return None  # it has some, the page just didn't show them: try again later
            ach = []
        else:
            return None
    rec = {"aid": aid, "fetched": datetime.date.today().isoformat(), "achievements": ach}
    json.dump(rec, open(fn, "w", encoding="utf8"), ensure_ascii=False)
    return rec


# ── the games ────────────────────────────────────────────────────────────────

def load_games():
    wb = openpyxl.load_workbook(XLSX, read_only=True, data_only=True)
    rows = list(wb["games"].iter_rows(values_only=True))
    head = [str(h or "").strip() for h in rows[0]]
    if head[:len(GAMES_HEAD)] != GAMES_HEAD:
        sys.exit(f"games headers are {head[:len(GAMES_HEAD)]}, expected {GAMES_HEAD}: the sheet's "
                 "shape moved; update this script")
    out = []
    for r in rows[1:]:
        if not r or not r[0]:
            continue
        steam = str(r[9] or "").strip()
        m = re.search(r"store\.steampowered\.com/app/(\d+)", steam)
        out.append({"name": str(r[0]).strip(), "type": str(r[2] or "").strip(),
                    "aid": m.group(1) if m else None})
    return out


def load_researched():
    """{game: {achievement name (lowercase): row}} from research/win_achievements.csv."""
    out = {}
    if os.path.exists(RESEARCHED):
        with open(RESEARCHED, newline="", encoding="utf8") as f:
            for r in csv.DictReader(f):
                out.setdefault(r["Game"].strip(), {})[r["Achievement"].strip().lower()] = r
    return out


def _quote(a):
    """An achievement as the note names it: its name, then what it asks."""
    name, desc = a["name"].strip(), a["desc"].strip().rstrip(".!")
    if len(desc) > 130:
        desc = desc[:127] + "..."
    return f'"{name}": {desc}' if desc and desc.lower() != name.lower() else f'"{name}"'


def pick(game, rec, researched=None):
    """The row for one game, from its cached achievements. `researched` is
    load_researched()'s: an achievement listed there for this game counts as a
    plain win whatever its words say."""
    row = {c: "" for c in COLUMNS}
    row.update({"Game": game["name"], "Type": game["type"], "Picked By": "script"})
    if not game["aid"]:
        row["Status"] = "no Steam page"
        return row
    if rec is None:
        row["Status"] = "fetch failed"
        return row
    ach = [a for a in rec["achievements"] if a.get("pct") is not None]
    row["Achievements"] = str(len(rec["achievements"]))
    if not rec["achievements"]:
        row["Status"] = "no achievements"
        return row
    known = (researched or {}).get(game["name"], {})
    wins = []
    for a in ach:
        found = known.get(a["name"].strip().lower())
        if found:
            wins.append((a["pct"], a, "", "", found))
            continue
        counts, cond, _why, check = judge(a["name"], a["desc"], game["name"])
        if counts:
            wins.append((a["pct"], a, cond, check, None))
    row["Proof"] = proof_url(game["aid"])
    if not wins:
        guess = last_act(ach)
        if guess is None:
            row["Status"] = "no win achievement"
            return row
        pct, a, act = guess
        row.update({"Win %": f"{pct:.1f}", "Achievement": a["name"].strip(), "Description": a["desc"].strip(),
                    "Condition": act, "Status": f"{CHECK}: the last numbered {act.split()[0].lower()} found",
                    "Note": f"The last {act.split()[0].lower()}, a guess: {_quote(a)}"})
        return row
    # Every win is a lower bound on "ever won", so the highest is the best figure,
    # and the row is the owner's to check when that highest one needs it. A win
    # only the NAME calls one ("Victory — Win a match") is used only when there
    # is no other.
    sure = [w for w in wins if not w[3].startswith("the name")]
    wins = sure or wins
    wins.sort(key=lambda w: (-w[0], bool(w[2]), w[4] is None))
    best, a, cond, check, found = wins[0]
    row.update({"Win %": f"{best:.1f}", "Achievement": a["name"].strip(), "Description": a["desc"].strip(),
                "Condition": cond})
    # THE NOTE, for the games sheet's `Win Note`: blank for a plain win, else
    # what the figure is. With no plain win the figure is the EASIEST win the
    # game has an achievement for (the owner, 5 Dec 2026: "Easiest one and then
    # add a note column for it") — the highest share, so the nearest to "ever won".
    if found:
        kind = found["Kind"].strip() or "the win"
        row["Condition"] = kind
        row["Status"] = "found (researched)"
        row["Note"] = f"{kind[0].upper()}{kind[1:]}: {_quote(a)}"
    elif check.startswith("a strict"):
        row["Status"] = "found (a strict condition: far below)"
        row["Note"] = f"No plain win; the easiest is {_quote(a)} (a strict condition, so the real rate is higher)"
    elif check:
        row["Status"] = f"{CHECK}: {check}"
    elif cond:
        row["Status"] = "found (a condition: a lower bound)"
        row["Note"] = f"No plain win; the easiest is {_quote(a)}"
    else:
        row["Status"] = "found"
    row["Other Wins"] = "; ".join(f"{w[1]['name']} {w[0]:.1f}%" for w in wins[1:5])
    return row


# ── the CSV and the review sheet ─────────────────────────────────────────────

def read_csv():
    if not os.path.exists(CSV):
        return {}
    with open(CSV, newline="", encoding="utf8") as f:
        return {r["Game"]: {c: r.get(c, "") for c in COLUMNS} for r in csv.DictReader(f)}


def write_csv(rows):
    os.makedirs(os.path.dirname(CSV), exist_ok=True)
    with open(CSV, "w", newline="", encoding="utf8") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS, lineterminator="\n")
        w.writeheader()
        for r in rows:
            w.writerow(r)


def sync(old):
    """The owner's edits in Research.xlsx, into `old` (the CSV's rows): Owner and
    Owner Notes always, and a changed Win % / Achievement / Proof as the owner's
    pick. Returns how many rows the owner changed."""
    if not os.path.exists(research_book.BOOK):
        return 0
    _, sheet = research_book.read_sheet(research_book.open_book(), SHEET)
    changed = 0
    for s in sheet:
        r = old.get(s.get("Game", ""))
        if r is None:
            continue
        for c in ("Owner", "Owner Notes"):
            if s.get(c, "") != r.get(c, ""):
                r[c] = s.get(c, "")
                changed += 1
        if any(_same(s.get(c, ""), r.get(c, ""), c) is False for c in PICK):
            for c in PICK:
                r[c] = s.get(c, "")
            r["Picked By"] = "owner"
            r["Status"] = "the owner's pick"
            changed += 1
    return changed


def _same(a, b, col):
    # The sheet hands a cell back stripped: "Dungeon 1 Victory! " is unchanged.
    a, b = str(a or "").strip(), str(b or "").strip()
    if col == "Win %":
        try:
            return abs(float(a or -1) - float(b or -1)) < 0.05
        except ValueError:
            return a == b
    return a == b


def write_sheet(rows):
    wb = research_book.open_book()
    ws = research_book.replace_sheet(wb, SHEET)
    ws.append(COLUMNS)
    for r in rows:
        vals = [r[c] for c in COLUMNS]
        vals[COLUMNS.index("Win %")] = float(r["Win %"]) if r["Win %"] else None
        vals[COLUMNS.index("Achievements")] = int(r["Achievements"]) if r["Achievements"] else None
        ws.append(vals)
        if r["Proof"]:
            cell = ws.cell(ws.max_row, COLUMNS.index("Proof") + 1)
            cell.hyperlink = r["Proof"]
            cell.style = "Hyperlink"
    research_book.style_table(ws, {"Game": 34, "Type": 11, "Win %": 7, "Achievement": 28, "Description": 60,
                                   "Condition": 22, "Other Wins": 60, "Achievements": 8, "Status": 22,
                                   "Proof": 52, "Note": 60, "Picked By": 9, "Owner": 7, "Owner Notes": 30},
                              owner_col="Owner")
    research_book.save(wb)


# ── the games sheet ──────────────────────────────────────────────────────────

def apply(rows, do_import=True):
    """`games` columns K (`Win %`), L (`Win Proof`, a link) and M (`Win Note`),
    from the CSV. A row the owner said `no` to, one with nothing found, and one
    `to check` the owner has not said `yes` to are left blank. Only those columns
    are written; the rest of the sheet, its formulas and its other links are
    copied through (_xlsx_surgery)."""
    by_name = {r["Game"]: r for r in rows}
    wb_ro = openpyxl.load_workbook(XLSX, read_only=True, data_only=True)
    names = [str(r[0]).strip() if r and r[0] else "" for r in wb_ro["games"].iter_rows(values_only=True)]
    k, l, m = (col_name(len(GAMES_HEAD) + i) for i in range(3))
    cells, links = {f"{k}1": WIN_COL, f"{l}1": PROOF_COL, f"{m}1": NOTE_COL}, {}
    written = 0
    for n, name in enumerate(names[1:], 2):
        r = by_name.get(name)
        owner = (r or {}).get("Owner", "").lower()
        ok = r is not None and r["Win %"] and owner != "no" and (not r["Status"].startswith(CHECK) or owner == "yes")
        cells[f"{k}{n}"] = float(r["Win %"]) if ok else ""
        cells[f"{l}{n}"] = r["Proof"] if ok else ""
        cells[f"{m}{n}"] = r.get("Note", "") if ok else ""
        if ok:
            links[f"{l}{n}"] = r["Proof"]
            written += 1
    last = len(names)
    with Workbook(XLSX) as wb:
        wb.set_cells("games", cells)
        _widen_games(wb, last, links)
    print(f"games: {k} `{WIN_COL}`, {l} `{PROOF_COL}` and {m} `{NOTE_COL}` written, {written} games with a figure")
    if do_import:
        subprocess.check_call([sys.executable, os.path.join(ROOT, "tools", "import-games-godot.py")])


def _widen_games(wb, last, links):
    """The bookkeeping `set_cells` leaves to its caller: the sheet's dimension,
    row spans and column widths, Table1's range and columns, and a hyperlink
    (with its relationship) on every proof cell, styled like the Steam Page links."""
    width = len(GAMES_HEAD) + len(GAMES_EXTRA)
    l, last_col = col_name(len(GAMES_HEAD) + 1), col_name(width - 1)
    part, table = wb.sheet_parts("games")
    xml = wb._by_name[wb._dirty.get(part) and part or part]
    xml = (wb._dirty.get(part) or xml).decode("utf-8")
    xml = re.sub(r'<dimension ref="A1:[A-Z]+(\d+)"/>', rf'<dimension ref="A1:{last_col}\1"/>', xml, count=1)
    xml = re.sub(r'spans="1:\d+"', f'spans="1:{width}"', xml)
    for i, (_head, w) in enumerate(GAMES_EXTRA):
        at = len(GAMES_HEAD) + 1 + i
        if f'<col min="{at}"' not in xml:
            xml = xml.replace("</cols>", f'<col min="{at}" max="{at}" width="{w}" customWidth="1"/></cols>', 1)
    # The proof cells take the Steam Page links' style (the Hyperlink cell style).
    style = re.search(r'<c r="J\d+" s="(\d+)" t="s">', xml)
    if style:
        xml = re.sub(rf'<c r="({l}\d+)"(?! s=)', rf'<c r="\1" s="{style.group(1)}"', xml)
        xml = re.sub(rf'<c r="({l}1)" s="\d+"', r'<c r="\1"', xml)
    # Hyperlinks: drop any old ones on the proof column, then one per cell.
    rels_part = part.replace("worksheets/", "worksheets/_rels/") + ".rels"
    rels = wb._by_name[rels_part].decode("utf-8")
    old = re.findall(rf'<hyperlink ref="{l}\d+" r:id="(rId\d+)"[^>]*/>', xml)
    xml = re.sub(rf'<hyperlink ref="{l}\d+" r:id="rId\d+"[^>]*/>', "", xml)
    for rid in old:
        rels = re.sub(rf'<Relationship Id="{rid}"[^>]*/>', "", rels)
    used = {int(x) for x in re.findall(r'Id="rId(\d+)"', rels)}
    nxt = max(used, default=0) + 1
    new_links, new_rels = [], []
    for ref, url in sorted(links.items(), key=lambda kv: int(kv[0][len(l):])):
        rid = f"rId{nxt}"
        nxt += 1
        new_links.append(f'<hyperlink ref="{ref}" r:id="{rid}"/>')
        esc = url.replace("&", "&amp;").replace('"', "&quot;")
        new_rels.append('<Relationship Id="%s" Type="http://schemas.openxmlformats.org/officeDocument/2006/'
                        'relationships/hyperlink" Target="%s" TargetMode="External"/>' % (rid, esc))
    xml = xml.replace("</hyperlinks>", "".join(new_links) + "</hyperlinks>", 1)
    rels = rels.replace("</Relationships>", "".join(new_rels) + "</Relationships>", 1)
    wb._dirty[part] = xml.encode("utf-8")
    wb._dirty[rels_part] = rels.encode("utf-8")
    # Table1: over the new columns.
    t = (wb._dirty.get(table) or wb._by_name[table]).decode("utf-8")
    # The table's own range, its filter's and its sort's; not the sort CONDITION,
    # which stays on the column it sorts by.
    t = re.sub(r'(<(?:table|autoFilter|sortState)\b[^>]*?\bref="A\d+:)[A-Z]+(\d+)"', rf'\g<1>{last_col}\2"', t)
    for head, _w in GAMES_EXTRA:
        if f'name="{head}"' not in t:
            n = int(re.search(r'<tableColumns count="(\d+)"', t).group(1))
            ids = [int(x) for x in re.findall(r'<tableColumn id="(\d+)"', t)]
            t = t.replace("</tableColumns>", f'<tableColumn id="{max(ids) + 1}" name="{head}"/></tableColumns>', 1)
            t = t.replace(f'<tableColumns count="{n}"', f'<tableColumns count="{n + 1}"', 1)
    wb._dirty[table] = t.encode("utf-8")


# ── running it ───────────────────────────────────────────────────────────────

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--apply", action="store_true", help="write the games sheet's three columns, then re-import")
    ap.add_argument("--no-import", action="store_true", help="with --apply: skip import-games-godot.py")
    ap.add_argument("--offline", action="store_true", help="no fetching: the cache only")
    ap.add_argument("--refresh", action="store_true", help="fetch every page again")
    ap.add_argument("--threads", type=int, default=3)
    ap.add_argument("--game", help="print one game's achievements and how each was judged")
    args = ap.parse_args()

    games = load_games()
    if args.game:
        g = next((x for x in games if x["name"].lower() == args.game.lower()), None)
        if g is None or not g["aid"]:
            sys.exit(f"{args.game}: no such game, or no Steam page")
        rec = fetch(g["aid"], args.refresh)
        for a in sorted((rec or {}).get("achievements", []), key=lambda a: -(a["pct"] or 0)):
            counts, cond, why, check = judge(a["name"], a["desc"], g["name"])
            mark = ("WIN " if counts else "    ") + (f"[{cond}] " if cond else "") + (f"<check: {check}> " if check else "")
            print(f"{a['pct'] or 0:5.1f}%  {mark}{a['name']} — {a['desc']}   ({why})")
        print(pick(g, rec, load_researched()))
        return

    old = read_csv()
    n = sync(old)
    if n:
        print(f"took {n} edits from the owner's `{SHEET}` sheet")
    recs = {}
    todo = [g["aid"] for g in games if g["aid"]]
    if args.offline:
        for aid in todo:
            fn = os.path.join(CACHE, f"{aid}.json")
            recs[aid] = json.load(open(fn, encoding="utf8")) if os.path.exists(fn) else None
    else:
        fresh = [a for a in todo if args.refresh or not os.path.exists(os.path.join(CACHE, f"{a}.json"))]
        if fresh:
            print(f"fetching {len(fresh)} achievement pages ({len(todo) - len(fresh)} cached)", flush=True)
        done = 0
        with cf.ThreadPoolExecutor(max_workers=max(1, args.threads)) as ex:
            futs = {ex.submit(fetch, aid, args.refresh and aid in fresh): aid for aid in todo}
            for f in cf.as_completed(futs):
                recs[futs[f]] = f.result()
                done += 1
                if fresh and done % 50 == 0:
                    print(f"  {done}/{len(todo)}", flush=True)
    researched = load_researched()
    rows = []
    for g in games:
        prev = old.get(g["name"])
        if prev and prev.get("Picked By") == "owner":
            prev.update({"Type": g["type"]})
            rows.append(prev)
            continue
        r = pick(g, recs.get(g["aid"]) if g["aid"] else None, researched)
        if prev:
            r["Owner"], r["Owner Notes"] = prev.get("Owner", ""), prev.get("Owner Notes", "")
        rows.append(r)
    write_csv(rows)
    write_sheet(rows)
    count = lambda s: sum(1 for r in rows if r["Status"].startswith(s))
    print(f"{len(rows)} games: {count('found')} with a win figure ({count('found (')} not a plain win: "
          f"{sum(1 for r in rows if 'researched' in r['Status'])} researched, {count('found (a condition')} "
          f"under a condition, {count('found (a strict')} under a strict one), {count(CHECK)} for the owner to "
          f"check (a guess), {count('no win')} with achievements but none that says winning, "
          f"{count('no achievements')} with none, {count('no Steam')} with no Steam page, "
          f"{count('fetch')} not fetched, {count('the owner')} the owner's pick")
    print(f"wrote {os.path.relpath(CSV, ROOT)} and the `{SHEET}` sheet of {os.path.relpath(research_book.BOOK, ROOT)}")
    if args.apply:
        apply(rows, not args.no_import)


if __name__ == "__main__":
    main()
