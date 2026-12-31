#!/usr/bin/env python3
"""Find influences missing from the `connections` sheet, with first-hand sources.

WHY THIS EXISTS. The chart is only as good as its edges, and an edge is only as
good as its source. The `connections` sheet's own Source column shows the
problem: hundreds of rows say `check folder`, `look at it` or nothing at all.
The rule for new rows is stricter — a DIRECT, FIRST-HAND source: the developer
saying it, in an interview, a devlog, a store page they wrote, or a post with
their name on it. A reviewer saying "it's like Isaac" is not one.

This script is the mechanical half of that research. It never writes the
workbook. It produces candidates; a person reads each quote and approves it,
and only approved rows go into the sheet (see `docs/influence-research.md` for
the whole method, what each source is worth, and the traps).

SUBCOMMANDS (all write into --work, default `.influence_work/`, gitignored):

    python3 tools/influence_research.py targets   # games with no influences / no connections
    python3 tools/influence_research.py devs      # Steam appid + developer for every game (~6 min)
    python3 tools/influence_research.py samedev   # same-developer pairs the sheet doesn't connect
    python3 tools/influence_research.py studio G  # G's developer's other Steam games, roguelike or not
    python3 tools/influence_research.py steam     # store pages + dev announcements -> triage.md
    python3 tools/influence_research.py cues      # wider read of those pages for the degree-1 games
    python3 tools/influence_research.py wanted FILE  # games not on the chart yet: find edges to it
    python3 tools/influence_research.py lang      # each studio's own language (+ --forums for subforums)
    python3 tools/influence_research.py forums    # Steam forum search, in English + the studio's language
    python3 tools/influence_research.py devcheck  # keep only forum posts with Steam's developer badge
    python3 tools/influence_research.py xsources  # who posted each X/Twitter source the sheet cites
    python3 tools/influence_research.py media     # interview videos + podcasts to listen to -> docs/influence-media.md
    python3 tools/influence_research.py status    # which candidates are in the sheet now (--tick marks them)
    python3 tools/influence_research.py retest    # the next games for the hand search (--mark GAME... when done)
    python3 tools/influence_research.py titles    # each game's Japanese/Chinese/Korean title, so CJK text is read
    python3 tools/influence_research.py itch      # itch.io pages + devlogs -> itch.md
    python3 tools/influence_research.py site      # studio websites + press kits -> site.md
    python3 tools/influence_research.py reddit    # developer AMAs/launch posts + r/roguelikedev -> reddit.md
    python3 tools/influence_research.py kickstarter  # campaign pages -> kickstarter.md (run on your own machine)
    python3 tools/influence_research.py radio     # Roguelike Radio episodes -> docs/influence-media.md section 3
    python3 tools/influence_research.py new       # every pass above that works from here, over the games
                                                  # added since the last research -> new_games.md; --mark after

NEW GAMES. `research/ledger.json` (checked in; the `connections` entry of each
game) records the games that have been researched. A game on the sheet without
one is NEW: `new` runs the cloud-friendly passes over just those games and writes
one report per game. Importing games is not finished until their findings are
rows in `research/connections.csv` and `new --mark` has recorded them;
`import-games-godot.py` prints the games still waiting. This is one of the eight
kinds of research `tools/research.py` organises (docs/research.md).

`devs` must run before everything after it, and `steam` before `lang` (it reads
the cached announcements). The three forum steps are rate-limited and resumable;
`--games targets` (the default) is the no-influence games, `--games all` is ~5x longer.
"""

import argparse
import bisect
import concurrent.futures as cf
import html
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import openpyxl  # read-only here. NEVER save the workbook with it: it drops the charts.

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
XLSX = os.path.join(ROOT, "tools", "Roguelikes.xlsx")
RETEST = os.path.join(ROOT, "research", "retest.json")  # the hand search's progress
LEGACY = os.path.join(ROOT, "tools", "legacy_games.txt")  # one name a line, `#` comments
# A full browser string: some studio sites (Grid Sage Games, for Cogmind)
# answer 406 to the bare "Mozilla/5.0" that bots send.
UA = {"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) "
                    "Chrome/130.0 Safari/537.36",
      # Not application/json: itch.io answers a devlog URL with its comment
      # widget's JSON when the request says it would take JSON.
      "Accept": "text/html,*/*;q=0.8"}

# Chart game names that are also ordinary words (or a status/class name inside
# other games). They are matched case-sensitively and still produce noise:
# "Haste now affects…" in patch notes, "the Rogue class", "Roll the dice".
AMBIGUOUS = {
    "Rogue", "Hack", "Roll", "Crawl", "Omega", "Haste", "Rounds", "Ringer",
    "Morsels", "Gnomes", "Underdogs", "Drapline", "Wireworks", "Overworld",
    "Powder", "Talented", "Eldritch", "Cataclysm", "Sil", "Convoy", "Ragnarok",
    "From The Top", "Neophyte", "Heading Out", "Diablo", "Moria", "Larn",
}

# A sentence must say something like this to count as an influence claim.
CLAIM = re.compile(
    r"inspir|influenc|homage|love letter|\btribute|spiritual successor|big fans? of|"
    r"heavily based|took (?:a lot )?from|borrow|in the vein|cues from|blend of|"
    r"mix of|\bmeets\b|cross between|"
    # The same pitch said with a verb: "blends elements of FTL, Isaac, and Dota",
    # "combines the deep theory-crafting… of classic ARPGs like Diablo". Nine
    # off-chart store pages said it this way and none of them was read.
    r"\bblends?\b|\bblending\b|\bcombin(?:es|ing)\b|\bfusion of\b|"
    # Developers outside the English-speaking world often post in their own
    # language even on an English store page. Japanese, Chinese, Korean,
    # German, French, Spanish/Portuguese, Polish and Russian. The game they
    # name is often still written in Latin script, so the name match below works.
    r"影響|インスパイア|インスピレーション|触発|参考に|オマージュ|影响|灵感|启发|啟發|靈感|致敬|借鉴|"
    r"영감|영향|오마주|inspiriert|beeinflusst|inspiré|influencé|hommage|"
    r"inspirad|influenciad|homenaje|homenagem|inspiracj|inspirowan|ispirat|"
    r"вдохнов|влияни|отсылк|натхн|esinlen", re.I)

# Sentences that name other games for reasons that are not influence. Crossovers
# ("X x Y"), bundles and sales are the bulk of what a Steam announcement scan
# finds, and none of them say anything about where a game came from.
NOISE = re.compile(
    r"bundle|% off|\bsale\b|discount|festival|wishlist|check out|award|nominat|"
    r"curator|streamer|showcase|publisher|our friends|fellow|alongside|Next Fest|"
    r"crossover|collab", re.I)


# ── workbook ────────────────────────────────────────────────────────────────

def load_sheet():
    wb = openpyxl.load_workbook(XLSX, read_only=True, data_only=True)
    games = [r for r in list(wb["games"].iter_rows(values_only=True))[1:] if r[0]]
    conns = [r for r in list(wb["connections"].iter_rows(values_only=True))[1:] if r[0]]
    return games, conns


def connected(conns):
    return {(r[0], r[1]) for r in conns}


# ── helpers ─────────────────────────────────────────────────────────────────

def get(url, timeout=40):
    req = urllib.request.Request(url, headers=UA)
    return urllib.request.urlopen(req, timeout=timeout).read().decode("utf8", "replace")


def clean(text):
    # BBCode and HTML. Only lowercase tags ([b], [url=…], [h2], [*]) are markup: a
    # bracketed name like "[Dream Quest]" or "[REDACTED]" is a game, and stripping
    # every bracket is how Night of Full Moon's "inspiration came from [Dream Quest]" went unread.
    text = re.sub(r"\[/?[a-z][a-z0-9]*(?:[ =][^\]]*)?\]|\[\*\]|<[^>]+>", " ", text)
    return re.sub(r"\s+", " ", html.unescape(text)).strip()


def name_patterns(names, aliases=None):
    """(chart name, pattern) for every game, plus one per native title in
    `aliases` (from `titles`), which answers to the chart name it belongs to.

    A native title is matched as a plain substring: Japanese and Chinese put no
    spaces between words, so the word boundaries the Latin names need would
    never match inside a sentence.
    """
    # Between words, a space, a colon or a dash are all the same: people write
    # "Dungeon Crawl: Stone Soup" and "Cataclysm Dark Days Ahead" for the
    # sheet's "Dungeon Crawl Stone Soup" and "Cataclysm: Dark Days Ahead".
    gap = r"[\s:\-–—]+"
    # An apostrophe is typed straight or curly: Niche's store page lists "Don’t
    # Starve" among the games that inspired it, and every pass read past it.
    word = lambda w: re.escape(w).replace("'", "['’‘]")
    pats = [(g, re.compile(r"(?<![\w])" + gap.join(map(word, re.split(gap, g))) + r"(?![\w])",
                           0 if g in AMBIGUOUS else re.I))
            for g in names if len(g) > 2]
    names = set(names)
    for g, alts in (aliases or {}).items():
        if g in names:
            pats += [(g, re.compile(re.escape(a))) for a in alts]
    return pats


def named_in(sentence, pats, own):
    """The chart games a sentence names, other than `own`.

    `g in own` drops "Hades" from a Hades II sentence and the like. A name
    found only INSIDE another chart game's name is dropped too: "Crawl" in
    "Dungeon Crawl Stone Soup", "Omega" in "Omega Labyrinth". A game matched by
    its English name and its native one is listed once.
    """
    spans = {}
    for g, p in pats:
        if g != own and g not in own:
            spans.setdefault(g, []).extend(m.span() for m in p.finditer(sentence))
    found = [(g, s) for g, ss in spans.items() for s in ss]
    inside = lambda g, a, b: any(h != g and x <= a and b <= y and (x, y) != (a, b) for h, (x, y) in found)
    return [g for g, ss in spans.items() if any(not inside(g, a, b) for a, b in ss)]


# Sentences end at . ! ? followed by a space, or at 。！？ with nothing after:
# Japanese and Chinese don't space between sentences, and splitting on spaces
# alone left a whole CJK post as one "sentence", too long to be read at all.
SENTENCE = re.compile(r"(?<=[.!?])\s+|(?<=[。！？])")


def sentences(text):
    return [x for x in SENTENCE.split(text) if x.strip()]


def wpath(args, name):
    os.makedirs(args.work, exist_ok=True)
    return os.path.join(args.work, name)


def load_devs(args):
    path = wpath(args, "devs.json")
    if not os.path.exists(path):
        sys.exit("run `devs` first")
    return json.load(open(path))


# Words that make up an edition, not a game: "豪华版" (deluxe edition) is in
# a dozen localised titles and would name all of them.
EDITION = re.compile(r"^(?:豪华版|豪華版|完全版|決定版|完整版|中文版|日本語版|한국어판|디럭스|デラックス|"
                     r"エディション|版|원작|에디션)$")
# A genre word in a localised title ("Orbital Bullet – 360° ローグライト") is not
# the game's name: it would match every Japanese page about a roguelite.
GENRE_WORD = re.compile(r"^(?:ローグ|ローグライク|ローグライト|ローグライクゲーム|로그라이크|로그라이트|"
                        r"肉鸽|类Rogue|动作肉鸽|ローグライクアクション|デッキ構築|ダンジョン)$")


def native_aliases(title):
    """The parts of a localised title a developer would write in a sentence.

    A title that is wholly non-Latin ("不思议的皇冠") is used whole. A mixed one
    ("杀戮尖塔 Slay the Spire") gives its non-Latin runs, since the Latin part
    is the English name already matched. Runs under three letters are
    dropped: Skul's 小骨 is also just the words "small bone".

    A katakana name stays whole across its ・, and is also tried without it:
    split there, ループ・ヒーロー gave Loop Hero the aliases ループ ("loop") and
    ヒーロー ("hero"), and スーパー, ランダム and マスター answered for three
    other games. A sequel keeps its number (ローグ・レガシー 2), or it would
    share ローグレガシー with the first game and the rule in load_titles would
    drop it from both; "ローグレガシー2" in a sentence still means only the
    sequel, since named_in drops a name found inside another one.
    """
    runs = re.findall(r"[^\x00-\u024f\s:：\-–—!！?？()（）「」『』【】,，.。/／]{3,}"
                      r"(?:\s?[0-9０-９ⅡⅢⅣⅤ]+(?![0-9]))?", title)
    out = []
    for r in runs:
        for v in (r, r.replace("・", ""), re.sub(r"\s", "", r), re.sub(r"[・\s]", "", r)):
            v = v.strip("・")
            if len(v) >= 3 and not EDITION.match(v) and not GENRE_WORD.match(v) and v not in out:
                out.append(v)
    return out


def load_titles(args):
    """{chart name: [native titles]} from `titles` (Steam's and Wikidata's), or
    {} if it hasn't run.

    An alias two games share is dropped from both: it can't say which one a
    sentence means.
    """
    raw = {}
    for f in ("titles.json", "titles_wikidata.json"):
        if os.path.exists(wpath(args, f)):
            for g, titles in json.load(open(wpath(args, f))).items():
                raw[g] = list(dict.fromkeys((raw.get(g) or []) + (titles or [])))
    owners = {}
    for g, titles in raw.items():
        for a in {a for t in titles or [] for a in native_aliases(t)}:
            owners.setdefault(a, set()).add(g)
    out = {}
    for a, gs in owners.items():
        if len(gs) == 1:
            out.setdefault(next(iter(gs)), []).append(a)
    return out


# ── targets ─────────────────────────────────────────────────────────────────

def cmd_targets(args):
    """Games with nothing pointing at them, oldest-added first.

    Git history was squashed, so "added a while ago" is approximated by the old
    web build's game list: a game in it was on the chart before the Godot port.
    """
    games, conns = load_sheet()
    incoming, outgoing = {}, {}
    for r in conns:
        outgoing[r[0]] = outgoing.get(r[0], 0) + 1
        incoming[r[1]] = incoming.get(r[1], 0) + 1
    legacy = set()
    if os.path.exists(LEGACY):
        legacy = {ln.strip() for ln in open(LEGACY, encoding="utf-8")
                  if ln.strip() and not ln.startswith("#")}
    out = []
    for r in games:
        if incoming.get(r[0]):
            continue
        out.append({"name": r[0], "year": r[1], "steam": r[9],
                    "isolated": not outgoing.get(r[0]), "legacy": r[0] in legacy})
    json.dump(out, open(wpath(args, "targets.json"), "w"), indent=1)
    print(f"{len(out)} games with no influences; "
          f"{sum(x['isolated'] for x in out)} with no connections at all; "
          f"{sum(x['legacy'] for x in out)} were in the legacy build")


# ── devs ────────────────────────────────────────────────────────────────────

def cmd_devs(args):
    """Steam appid and developer for every game. Cached; reruns only fill gaps."""
    games, _ = load_sheet()
    path = wpath(args, "devs.json")
    cache = json.load(open(path)) if os.path.exists(path) else {}
    norm = lambda s: re.sub(r"[^a-z0-9]", "", s.lower())

    def one(r):
        name, url = r[0], r[9]
        if name in cache and "err" not in cache[name]:
            return name, cache[name]
        try:
            m = re.search(r"/app/(\d+)", url or "")
            if m:
                aid = m.group(1)
            else:  # no Steam Page in the sheet: exact-name store search, or nothing
                s = json.loads(get("https://store.steampowered.com/api/storesearch/?cc=us&l=en&term="
                                   + urllib.parse.quote(name)))
                hit = [i for i in s.get("items", []) if norm(i["name"]) == norm(name)]
                if not hit:
                    return name, {"aid": None}
                aid = str(hit[0]["id"])
            d = json.loads(get("https://store.steampowered.com/api/appdetails?l=english"
                               "&filters=basic,developers,publishers&appids=" + aid))[aid]
            if not d.get("success"):
                return name, {"aid": aid, "fail": 1}
            d = d["data"]
            return name, {"aid": aid, "steamname": d.get("name"),
                          "devs": d.get("developers", []), "pubs": d.get("publishers", [])}
        except Exception as e:
            return name, {"err": str(e)}

    with cf.ThreadPoolExecutor(4) as ex:
        for name, v in ex.map(one, games):
            cache[name] = v
    json.dump(cache, open(path, "w"), indent=0)
    print(f"{len(cache)} games, {sum(1 for v in cache.values() if v.get('devs'))} with a developer")


# ── samedev ─────────────────────────────────────────────────────────────────

def cmd_samedev(args):
    """Same-studio pairs that aren't connected — candidates for Dev/Series Relation.

    Same developer is NOT itself a source. Use a pair only when the newer game's
    own page says so ("From the Creators of…"). Non-Latin developer names
    normalise to nothing and match each other, so read every pair.
    """
    games, conns = load_sheet()
    devs = load_devs(args)
    year = {r[0]: r[1] for r in games}
    have = connected(conns)
    norm = lambda s: re.sub(r"\b(inc|llc|ltd|games|studios?|co|gmbh|entertainment|interactive)\b",
                            "", re.sub(r"[^a-z0-9 ]", "", s.lower())).strip()
    by = {}
    for n, v in devs.items():
        for dv in v.get("devs") or []:
            if norm(dv):
                by.setdefault(norm(dv), set()).add(n)
    seen = set()
    for group in by.values():
        for a in group:
            for b in group:
                if a == b or (year.get(a) or 0) > (year.get(b) or 0):
                    continue
                if (a, b) in have or (b, a) in have or (b, a) in seen:
                    continue
                seen.add((a, b))
                print(f"{a} ({year.get(a)}) -> {b} ({year.get(b)})  dev={devs[a].get('devs')}")


# ── studio: the developer's other games (dev relation) ──────────────────────

# Steam's own word for a roguelike or roguelite is a user tag, so a game counts
# when any of its tags says "rogue" (Roguelike, Roguelite, Action Roguelike,
# Roguelike Deckbuilder, Traditional Roguelike, Roguevania).
ROGUE_TAG = re.compile(r"rogue", re.I)
# Store entries that are not another game: a demo, a soundtrack, a playtest, a
# server, an art book.
NOT_A_GAME = re.compile(r"\b(demo|soundtrack|ost|playtest|prologue|dedicated server|artbook|art book|"
                        r"wallpapers?|supporter pack|dlc)\b", re.I)


def studio_games(dev, cache):
    """[{name, aid}] for every Steam store entry under developer `dev`, cached.

    The store search's `developer=` filter is the developer's own catalog page
    in JSON. The app id is read out of each capsule's URL, which is the only
    place the search puts it."""
    fn = os.path.join(cache, re.sub(r"[^a-z0-9]+", "_", dev.lower()).strip("_") + ".json")
    if os.path.exists(fn):
        return json.load(open(fn))
    try:
        j = json.loads(get("https://store.steampowered.com/search/results/?json=1&count=100&developer="
                           + urllib.parse.quote(dev)))
    except Exception:
        return []  # not cached, so a rerun asks again
    out = []
    for it in j.get("items", []):
        m = re.search(r"/apps/(\d+)/", it.get("logo", ""))
        if m and not NOT_A_GAME.search(it.get("name", "")):
            out.append({"name": it["name"], "aid": m.group(1)})
    json.dump(out, open(fn, "w"), indent=0)
    return out


def cmd_studio(args):
    """Every new game's developer's OTHER games, and which are roguelikes.

    A game by the same developer as one on the chart is a Dev/Series relation
    to put to the owner (the owner's call, 14 Oct 2026): on the chart and not
    connected, a `to review` row marked Dev/Series; a roguelike off the chart, a
    `lead`. Writes --work/studio.json, which the `new` report reads."""
    import tag_research  # its Steam tag reader and cache
    games, _ = load_sheet()
    names = {r[0] for r in games}
    only = getattr(args, "only", None) or args.game or unresearched(games)
    devs = load_devs(args)
    by_aid = {str(v.get("aid")): n for n, v in devs.items() if v.get("aid")}
    cache = wpath(args, "studio")
    os.makedirs(cache, exist_ok=True)
    os.makedirs(tag_research.CACHE, exist_ok=True)
    path = wpath(args, "studio.json")
    found = json.load(open(path)) if os.path.exists(path) else {}
    for g in only:
        v = devs.get(g) or {}
        mine = str(v.get("aid") or "")
        rows, seen = [], {mine}
        for dev in v.get("devs") or []:
            for it in studio_games(dev, cache):
                if it["aid"] in seen:
                    continue
                seen.add(it["aid"])
                chart = by_aid.get(it["aid"])
                rec = tag_research.store_page(it["aid"]) or {}
                tags = [t[0] for t in rec.get("tags", [])]
                rows.append({"name": chart or it["name"], "aid": it["aid"], "dev": dev,
                             "on_chart": chart in names if chart else False,
                             "roguelike": any(ROGUE_TAG.search(t) for t in tags),
                             "tags": [t for t in tags if ROGUE_TAG.search(t)][:3]})
        found[g] = rows
        print("%-45s %d other game(s), %d roguelike" % (g[:45], len(rows), sum(r["roguelike"] for r in rows)),
              flush=True)
    json.dump(found, open(path, "w"), indent=1)


# ── steam ───────────────────────────────────────────────────────────────────

def steam_pages(aid, cache):
    """A game's store text and its developer's own announcements, cached on disk.

    Store text and `steam_community_announcements` are written by the developer,
    which is what makes a hit in them first-hand. Returns [(kind, url, text)].
    """
    fn = os.path.join(cache, f"{aid}.json")
    if os.path.exists(fn):
        return json.load(open(fn))
    docs, failed = [], False
    try:
        s = json.loads(get(f"https://store.steampowered.com/api/appdetails?l=english&appids={aid}"))[aid]
        if s.get("success"):
            docs.append(("store", f"https://store.steampowered.com/app/{aid}/",
                         clean(s["data"].get("about_the_game", "") + " . "
                               + s["data"].get("short_description", ""))))
    except Exception:
        failed = True
    try:
        j = json.loads(get("https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/"
                           f"?appid={aid}&count=400&maxlength=0"))
        for it in j.get("appnews", {}).get("newsitems", []):
            # Only the developer's own posts; the feed also carries press articles.
            if it.get("feedname") == "steam_community_announcements":
                # The feed's gid is NOT the id the store's news page uses, so a
                # store.steampowered.com/news/app/<aid>/view/<gid> link is dead.
                # Its own url redirects to the real announcement; cite where it lands.
                docs.append(("news", it["url"],
                             clean(it["title"] + " . " + it["contents"])))
    except Exception:
        failed = True
    # A rate-limited fetch is not an empty page: cache it and the game's text
    # is missing from every later run. Leave it uncached so a rerun fetches it.
    if not failed:
        json.dump(docs, open(fn, "w"))
    return docs


def cmd_steam(args):
    """Every chart game's store page and developer announcements, scanned for
    sentences that make an influence claim AND name another chart game.

    Store text and `steam_community_announcements` are written by the developer,
    so a hit is first-hand — but only once a person has read the sentence: most
    hits are crossovers, sales, or a game's name used as an ordinary word.
    """
    games, conns = load_sheet()
    devs = load_devs(args)
    have = connected(conns)
    pats = name_patterns([r[0] for r in games], load_titles(args))
    cache = wpath(args, "pages")
    os.makedirs(cache, exist_ok=True)

    def one(item):
        name, v = item
        aid = v.get("aid")
        if not aid:
            return []
        docs = steam_pages(aid, cache)
        out = []
        for kind, url, text in docs:
            for s in sentences(text):
                if len(s) > 600 or not CLAIM.search(s) or NOISE.search(s):
                    continue
                for g in named_in(s, pats, name):
                    if (g, name) not in have and (name, g) not in have:
                        out.append((name, g, kind, url, s[:500]))
        return out

    hits = []
    with cf.ThreadPoolExecutor(8) as ex:
        for o in ex.map(one, devs.items()):
            hits += o
    first = {}
    for h in hits:
        first.setdefault((h[0], h[1]), h)
    path = wpath(args, "steam_triage.md")
    with open(path, "w") as f:
        f.write("# Steam text candidates — the sentence names another chart game; "
                "direction is NOT decided, read each one\n\n")
        for (src, other), h in sorted(first.items()):
            f.write(f"## {src} mentions {other} [{h[2]}]\n   {h[4]}\n   {h[3]}\n")
    print(f"{len(first)} unconnected pairs -> {path}")


# ── cues ────────────────────────────────────────────────────────────────────

# Wider than CLAIM: the phrasings a store page or devlog uses for a lineage
# without the word "inspired" — "from the creators of", "sequel to", "if you
# liked", "similar to". This is what found Despotism 3k -> Slime 3K and Luck be
# a Landlord -> Maze Mice, which `steam` missed because neither says "inspired".
CUE = re.compile(
    r"creators? of|makers? of|developers? (?:of|behind)|brought you|sequel to|"
    r"studio behind|team behind|same (?:solo )?developer|predecessors?|same universe|"
    r"continues the|if you (?:like|liked|enjoy|enjoyed|love|loved)|fans? of|"
    r"similar to|akin to|approach|touchstone|reference", re.I)


def degree_one(games, conns):
    deg = {}
    for a, b, *_ in conns:
        deg[a] = deg.get(a, 0) + 1
        deg[b] = deg.get(b, 0) + 1
    return [r[0] for r in games if deg.get(r[0]) == 1]


def cmd_cues(args):
    """A wider read of the pages `steam` cached, for pairs where one game is held
    on the map by a single edge (or --games all).

    Same text, looser net: CLAIM or CUE, next to another chart game's name, and
    the pair not already connected. It finds more noise than `steam` does, so it
    is pointed at the games where an extra edge matters most. Run `steam` first.
    Output: cues.md, for a person to read.
    """
    games, conns = load_sheet()
    devs = load_devs(args)
    have = connected(conns)
    pats = name_patterns([r[0] for r in games], load_titles(args))
    # A leaf's lineage is as often on the OTHER game's page (Slime 3K's store
    # page is where Despotism 3k gets its second edge), so every page is read and
    # a hit is kept when either end of it is a leaf.
    leaves = set(degree_one(games, conns)) if args.games == "leaves" else None
    out = []
    for name in (r[0] for r in games):
        fn = wpath(args, os.path.join("pages", f"{devs.get(name, {}).get('aid')}.json"))
        if not os.path.exists(fn):
            continue
        for kind, url, text in json.load(open(fn)):
            for s in sentences(text):
                if len(s) > 700 or not (CUE.search(s) or CLAIM.search(s)) or NOISE.search(s):
                    continue
                for g in named_in(s, pats, name):
                    if leaves is not None and name not in leaves and g not in leaves:
                        continue
                    if (g, name) not in have and (name, g) not in have:
                        out.append(f"## {name} <- {g} [{kind}] {url}\n   {s.strip()[:500]}\n")
    path = wpath(args, "cues.md")
    with open(path, "w") as f:
        f.write("# Wider cue scan — read every line; most are noise\n\n" + "".join(dict.fromkeys(out)))
    print(f"{len(set(out))} hits -> {path}")


# ── wanted ──────────────────────────────────────────────────────────────────

def cmd_wanted(args):
    """Games the owner wants on the chart but has no edge for yet.

    Takes a text file, one name per line ("#" starts a comment). Each name is
    looked up in the Steam store search, its store page and announcements are
    read the way `steam` reads a chart game's, and every sentence that makes a
    claim (CLAIM or CUE) next to a chart game's name is written to wanted.md.
    A name that matches no Steam app, or matches loosely, says so: the store
    search returns the nearest title, and a wrong game is worse than none.
    """
    games, _ = load_sheet()
    pats = name_patterns([r[0] for r in games], load_titles(args))
    cache = wpath(args, "pages")
    os.makedirs(cache, exist_ok=True)
    norm = lambda s: re.sub(r"[^a-z0-9]", "", s.lower())
    names = [l.split("#")[0].strip() for l in open(args.file, encoding="utf8")]
    names = list(dict.fromkeys(n for n in names if n))

    def one(name):
        try:
            s = json.loads(get("https://store.steampowered.com/api/storesearch/?cc=us&l=en&term="
                               + urllib.parse.quote(name)))
        except Exception as e:
            return name, None, f"search failed: {e}", []
        items = s.get("items", [])
        exact = [i for i in items if norm(i["name"]) == norm(name)]
        pick = (exact or items[:1] or [None])[0]
        if pick is None:
            return name, None, "not on Steam", []
        note = "" if exact else f"closest match: {pick['name']}"
        out = []
        for kind, url, text in steam_pages(str(pick["id"]), cache):
            for sent in sentences(text):
                if len(sent) > 700 or not (CLAIM.search(sent) or CUE.search(sent)) or NOISE.search(sent):
                    continue
                for g in named_in(sent, pats, pick["name"]):
                    out.append((g, kind, url, sent.strip()[:500]))
        return name, pick, note, out

    path = wpath(args, "wanted.md")
    found = 0
    with cf.ThreadPoolExecutor(6) as ex, open(path, "w") as f:
        f.write("# Wanted games: sentences naming a chart game — read every one\n\n")
        for name, pick, note, out in ex.map(one, names):
            app = f"https://store.steampowered.com/app/{pick['id']}/" if pick else "-"
            f.write(f"## {name}  ({app}{'; ' + note if note else ''})\n")
            seen = set()
            for g, kind, url, sent in out:
                if (g, sent[:80]) in seen:
                    continue
                seen.add((g, sent[:80]))
                f.write(f"- **{g}** [{kind}] {url}\n  {sent}\n")
            found += bool(out)
            f.write("\n")
    print(f"{len(names)} games, {found} with a hit -> {path}")


# ── steamcommunity.com (forums) ─────────────────────────────────────────────

class Community:
    """One request at a time to steamcommunity.com, `delay` seconds apart.

    RATE LIMIT. It answers "You've made too many requests recently" long before
    the store API complains. 8 s between requests held for about 40 games and
    then degraded; 15 s is the setting to use. On a limit it backs off a minute
    per attempt, up to six.
    """

    def __init__(self, delay):
        self.delay, self.last = delay, 0.0

    def get(self, url):
        for attempt in range(6):
            wait = self.delay - (time.time() - self.last)
            if wait > 0:
                time.sleep(wait)
            self.last = time.time()
            try:
                t = get(url)
            except Exception:
                t = ""
            if t and "too many requests" not in t:
                return t
            time.sleep(60 * (attempt + 1))
        return ""


def game_order(args, games, conns=None):
    if args.games == "new":
        # The games `new` is researching: the ledger's gaps, or its --game list.
        return getattr(args, "only", None) or unresearched(games)
    if args.games == "few":
        # `--max-degree` connections or fewer (default 1), fewest first: the
        # games an edge matters most for, and the set `media` searches.
        deg = {}
        for r in conns or load_sheet()[1]:
            deg[r[0]] = deg.get(r[0], 0) + 1
            deg[r[1]] = deg.get(r[1], 0) + 1
        top = getattr(args, "max_degree", 1)
        return sorted((r[0] for r in games if deg.get(r[0], 0) <= top),
                      key=lambda n: (deg.get(n, 0), n.lower()))
    if args.games == "targets":
        tpath = wpath(args, "targets.json")
        if not os.path.exists(tpath):
            sys.exit("run `targets` first")
        return [x["name"] for x in json.load(open(tpath))]
    return [r[0] for r in games]


def resumable(path):
    """Games already in a jsonl output (error rows excepted, so they get redone)."""
    done = set()
    if os.path.exists(path):
        for line in open(path):
            rec = json.loads(line)
            if not rec.get("err"):
                done.add(rec["game"])
    return done


# ── lang ────────────────────────────────────────────────────────────────────

# What to search a studio's forum for, by language. Steam's forum search stems
# English ("inspired" also finds inspiration/inspiring) but not CJK, so those
# get two or three forms. Each term is one more rate-limited request per game.
SEARCH_TERMS = {
    "en": ["inspired", "influenced"],
    "ja": ["影響", "インスパイア", "参考"],
    "zh": ["灵感", "影响", "啟發"],
    "ko": ["영감", "영향"],
    "de": ["inspiriert", "beeinflusst"],
    "fr": ["inspiré", "influencé"],
    "es": ["inspirado", "influenciado"],
    "pt": ["inspirado", "influenciado"],
    "pl": ["inspirowany", "inspiracja"],
    "ru": ["вдохнов", "влияни"],
}

# Subforum names a studio creates for its home players.
SUBFORUM = [
    ("ja", r"日本語|日本"), ("zh", r"中文|简体|繁體|繁体|华语|華語"), ("ko", r"한국어|한국"),
    ("de", r"Deutsch"), ("fr", r"Français|Francais"), ("es", r"Español|Espanol"),
    ("pt", r"Português|Portugues|Brasil"), ("pl", r"Polski"), ("ru", r"Русский|Россия"),
]

STOPWORDS = {
    "en": "the and is of to in that it for with this you are",
    "de": "der die das und ist nicht ich wir mit für auch ein eine zu",
    "fr": "le la les et est des une pour avec nous dans que pas",
    "es": "el la los las y es que para con una por del nuestro",
    "pt": "não que para com uma nosso nossa são também mais você",
    "pl": "i w nie się na jest że to z do jak już",
}


def detect_language(text, min_letters=100):
    """Best guess at a text's language, by script first and then by stopwords.

    Returns (code, share) where share is how much of the text supports it. Kana
    means Japanese even beside kanji; hanzi without kana means Chinese.
    """
    if not text:
        return None, 0.0
    letters = [c for c in text if c.isalpha()]
    # Too short to say: "中文版即将推出" (Chinese version coming soon) is a
    # Japanese studio announcing a translation, and a one-line gif link once
    # read as Portuguese.
    if len(letters) < max(min_letters, 1):
        return None, 0.0
    n = len(letters)
    kana = sum(1 for c in letters if "぀" <= c <= "ヿ")
    hangul = sum(1 for c in letters if "가" <= c <= "힯")
    han = sum(1 for c in letters if "一" <= c <= "鿿")
    cyr = sum(1 for c in letters if "Ѐ" <= c <= "ӿ")
    if kana / n > 0.05:
        return "ja", (kana + han) / n
    if hangul / n > 0.1:
        return "ko", hangul / n
    if han / n > 0.1:
        return "zh", han / n
    if cyr / n > 0.2:
        return "ru", cyr / n
    words = re.findall(r"[a-zà-ÿąćęłńóśźż]+", text.lower())
    if len(words) < 30:
        return None, 0.0
    counts = {lang: sum(1 for w in words if w in set(sw.split())) for lang, sw in STOPWORDS.items()}
    best = max(counts, key=counts.get)
    # A non-English language has to out-score English in the same text: short
    # shared words ("de", "a", "con") otherwise turn English patch notes Spanish.
    if best != "en" and counts[best] <= counts["en"]:
        best = "en"
    return best, counts[best] / len(words)


def cmd_lang(args):
    """Work out each studio's language, so it can be searched in that language.

    The signals, strongest first:
      1. the developer's OWN writing: their Steam announcements (already cached
         by `steam`) and any developer-badged forum post `devcheck` has opened.
         A studio posting patch notes in Japanese is a Japanese studio;
      2. a forum subforum named for a language (日本語, 中文讨论区, 한국어…),
         which the studio or publisher sets up for its home players;
      3. the developer's name written in a non-Latin script.
    Players' thread titles are NOT used: Chinese and Russian players post on
    nearly every popular game's forum, so their titles say who plays it, not
    who made it.

    `--forums` adds signal 2 at one rate-limited request per game.
    """
    games, _ = load_sheet()
    devs = load_devs(args)
    order = game_order(args, games)
    cache = wpath(args, "pages")
    dev_posts = {}
    dpath = wpath(args, "devcheck.jsonl")
    if os.path.exists(dpath):
        for line in open(dpath):
            r = json.loads(line)
            for h in r.get("hits", []):
                if h.get("developer"):
                    dev_posts.setdefault(r["game"], []).append(h.get("dev_text", ""))
    out = wpath(args, "lang.json")
    result = json.load(open(out)) if os.path.exists(out) else {}
    community = Community(args.delay) if args.forums else None
    for name in order:
        v = devs.get(name, {})
        aid = v.get("aid")
        ev = []
        # 1. the developer's own writing
        own = []
        fn = os.path.join(cache, f"{aid}.json") if aid else ""
        if fn and os.path.exists(fn):
            own += [t for kind, url, t in json.load(open(fn)) if kind == "news"]
        own += dev_posts.get(name, [])
        tally = {}
        for t in own:
            lang, share = detect_language(t)
            if lang and lang != "en" and share > (0.15 if lang in ("ja", "zh", "ko", "ru") else 0.08):
                tally[lang] = tally.get(lang, 0) + 1
        # Developers mostly post English on Steam, so even a few native-language
        # posts mean something. A studio that LOCALISES (patch notes in five
        # languages) shows as a sprinkle well under 5%.
        for lang, k in tally.items():
            # Measured: a Chinese studio posted 8 of 102 in Chinese, a Japanese one
            # 1 of 12 in Japanese; Red Hook's 3 Korean posts of 329 are localisation.
            if k / len(own) >= 0.05:
                ev.append((lang, 3 if k >= 2 else 2, f"{k} of the developer's {len(own)} posts are in it"))
        # 2. a subforum named for a language
        if community and aid and not result.get(name, {}).get("forum_checked"):
            page = community.get(f"https://steamcommunity.com/app/{aid}/discussions/")
            names = [clean(m) for m in re.findall(
                r'href="https://steamcommunity.com/app/\d+/discussions/\d+/"[^>]*>(.*?)</a>', page, re.S)]
            for lang, pat in SUBFORUM:
                if any(re.search(pat, n) for n in names):
                    ev.append((lang, 2, "a subforum is named for it"))
        elif result.get(name, {}).get("subforum"):
            ev.append((result[name]["subforum"], 2, "a subforum is named for it"))
        # 3. the developer's name
        for dname in v.get("devs") or []:
            lang, share = detect_language(dname, min_letters=1)
            if lang in ("ja", "zh", "ko", "ru") and share > 0.3:
                ev.append((lang, 1, f"developer name '{dname}'"))
        score = {}
        for lang, w, _ in ev:
            score[lang] = score.get(lang, 0) + w
        best = max(score, key=score.get) if score else "en"
        result[name] = {"lang": best, "evidence": [e[2] + f" ({e[0]})" for e in ev],
                        "forum_checked": bool(community) or result.get(name, {}).get("forum_checked", False),
                        "subforum": next((e[0] for e in ev if e[1] == 2), None)}
        if best != "en":
            print(f"{name}: {best} — " + "; ".join(result[name]["evidence"]), flush=True)
        json.dump(result, open(out, "w"), indent=1, ensure_ascii=False)
    print(f"{sum(1 for r in result.values() if r['lang'] != 'en')} of {len(result)} games look non-English -> {out}")


# ── forums ──────────────────────────────────────────────────────────────────

def parse_search(page):
    res = []
    for block in page.split('class="post_searchresult"')[1:]:
        title = re.search(r"forum_topic_name[^>]*>(.*?)</div>", block, re.S)
        author = re.findall(r'class="whiteLink"[^>]*>([^<]+)', block)
        for m in re.finditer(r'href="([^"]+discussions/[^"]+)"\s*>\s*<div class="forum_searchresult_reply_borderfix">'
                             r'</div>\s*<div class="forum_searchresult_reply_inner">(.*?)</div>', block, re.S):
            res.append({"url": m.group(1), "snippet": clean(m.group(2))[:600],
                        "author": author[0] if author else "",
                        "title": clean(title.group(1)) if title else ""})
    return res


def cmd_forums(args):
    """Steam discussion search per game, for posts that name a chart game.

    Searches in English AND in the studio's own language when `lang` found one
    (SEARCH_TERMS). Appends one line per game to forums.jsonl and skips games
    already there, so it can be stopped and resumed at any point — and has to
    be, across container restarts.

    Almost every hit is a PLAYER ("take inspiration from Peglin", "it's probably
    inspired by Inscryption"). Run `devcheck` next: it keeps only the posts with
    Steam's developer badge.
    """
    games, _ = load_sheet()
    devs = load_devs(args)
    pats = name_patterns([r[0] for r in games], load_titles(args))
    order = game_order(args, games)
    lpath = wpath(args, "lang.json")
    langs = json.load(open(lpath)) if os.path.exists(lpath) else {}
    out = wpath(args, "forums.jsonl")
    done = resumable(out)
    community = Community(args.delay)
    with open(out, "a") as f:
        for name in order:
            if name in done:
                continue
            aid = devs.get(name, {}).get("aid")
            lang = langs.get(name, {}).get("lang", "en")
            rec = {"game": name, "aid": aid, "lang": lang, "hits": []}
            terms = [(q, 2 if q == "inspired" else 1) for q in SEARCH_TERMS["en"]]
            if lang != "en":
                terms += [(q, 1) for q in SEARCH_TERMS.get(lang, [])]
            if aid:
                for q, pages in terms:
                    for p in range(1, pages + 1):
                        page = community.get(f"https://steamcommunity.com/app/{aid}/discussions/search/"
                                             f"?q={urllib.parse.quote(q)}&p={p}")
                        if not page:
                            rec["err"] = 1
                            break
                        for hit in parse_search(page):
                            hit["named"] = named_in(hit["snippet"], pats, name)
                            hit["query"] = q
                            if hit["named"] and hit["url"] not in {h["url"] for h in rec["hits"]}:
                                rec["hits"].append(hit)
                        if f"&p={p + 1}" not in page:
                            break
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
            f.flush()
            print(name, lang, len(rec["hits"]), flush=True)


# ── devcheck ────────────────────────────────────────────────────────────────

def cmd_devcheck(args):
    """Open every forum hit and keep the ones written by the developer.

    Steam marks a developer's reply with the CSS class
    `commentthread_author_developer` on its author link. A hit URL ending in
    `#c<id>` is a reply, found by that id; one without is the thread's opening
    post. This is what turns "someone on the forum said" into a first-hand
    source. Output: devcheck.jsonl, one line per game, resumable.
    """
    fpath = wpath(args, "forums.jsonl")
    if not os.path.exists(fpath):
        sys.exit("run `forums` first")
    out = wpath(args, "devcheck.jsonl")
    done = resumable(out)
    community = Community(args.delay)
    pages = {}
    with open(out, "a") as f:
        for line in open(fpath):
            rec = json.loads(line)
            if rec["game"] in done or not rec["hits"]:
                continue
            for h in rec["hits"]:
                thread = h["url"].split("#")[0]
                if thread not in pages:
                    pages[thread] = community.get(thread)
                page = pages[thread]
                if not page:
                    rec["err"] = 1
                    continue
                m = re.search(r"#c(\d+)", h["url"])
                i = page.find(f'id="comment_{m.group(1)}"') if m else page.find("forum_op_header")
                block = ""
                if i >= 0:
                    # End at the next comment, or a badge further down the
                    # thread would be credited to this post.
                    j = page.find('id="comment_', i + 20)
                    block = page[i:j if j > 0 else i + 6000]
                h["developer"] = "_author_developer" in block
                body = re.search(r'class="(?:commentthread_comment_text|forum_op)[^"]*"[^>]*>(.*?)</div>', block, re.S)
                h["dev_text"] = clean(body.group(1))[:1500] if (h["developer"] and body) else ""
            rec["hits"] = [h for h in rec["hits"] if h.get("developer")] if not rec.get("err") else rec["hits"]
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
            f.flush()
            for h in rec["hits"]:
                if h.get("developer"):
                    print(f"{rec['game']} <- {h['named']} by {h['author']}: {h['url']}", flush=True)


# ── X / Twitter ─────────────────────────────────────────────────────────────

# The X searches each new game's brief asks for by hand. A search engine indexes
# tweets but does not stem them, so "inspired" never finds a developer writing
# "our inspiration was…" — which is how Enter the Chronosphere's Hades and
# NetHack were found (the owner, 22 Oct 2026). Both words, every time.
def x_searches(g):
    return (f'site:x.com "{g}" inspiration', f'site:x.com "{g}" inspired')


def read_tweet(url):
    """Author, date and text of one tweet, without logging in.

    x.com itself serves an empty JavaScript shell to anything not logged in, and
    profiles and timelines can't be read at all. The two embed endpoints that
    websites use to show a tweet still answer, so a tweet whose URL is known can
    be read and attributed. FINDING tweets has to go through a web search
    restricted to x.com, which indexes individual tweets with their text.
    """
    m = re.search(r"(?:x|twitter)\.com/([^/]+)/status(?:es)?/(\d+)", url or "")
    if not m:
        return None
    handle, tid = m.groups()
    try:
        j = json.loads(get(f"https://cdn.syndication.twimg.com/tweet-result?id={tid}&token=a", timeout=20))
        if j.get("__typename") == "TweetTombstone":
            # A deleted or withheld tweet answers with a tombstone, not an error.
            return {"handle": handle, "name": "", "date": "", "text": "",
                    "err": clean(j.get("tombstone", {}).get("text", {}).get("text", "deleted"))}
        user = j.get("user", {})
        return {"handle": user.get("screen_name", handle), "name": user.get("name", ""),
                "date": j.get("created_at", "")[:10], "text": clean(j.get("text", ""))}
    except Exception:
        pass
    try:
        j = json.loads(get("https://publish.twitter.com/oembed?omit_script=1&url="
                           + urllib.parse.quote(f"https://x.com/{handle}/status/{tid}"), timeout=20))
        body = re.search(r"<p[^>]*>(.*?)</p>", j.get("html", ""), re.S)
        date = re.findall(r">([A-Z][a-z]+ \d+, \d{4})</a>", j.get("html", ""))
        return {"handle": j.get("author_url", "").rsplit("/", 1)[-1], "name": j.get("author_name", ""),
                "date": date[-1] if date else "", "text": clean(body.group(1)) if body else ""}
    except Exception:
        return {"handle": handle, "name": "", "date": "", "text": "", "err": "unreadable (deleted or private?)"}


def cmd_xsources(args):
    """Read every X/Twitter source the `connections` sheet already cites.

    For each row it prints who posted the tweet and whether the text names the
    influencer. The question it answers: is this the developer talking, or a fan?
    A fan's tweet is not first-hand. A deleted tweet means the row needs a new
    source. Output: xsources.md, for a person to read.
    """
    _, conns = load_sheet()
    devs = json.load(open(wpath(args, "devs.json"))) if os.path.exists(wpath(args, "devs.json")) else {}
    rows = [r for r in conns if re.search(r"(?:x|twitter)\.com/[^/]+/status", str(r[4] or ""))]
    out = wpath(args, "xsources.md")
    with open(out, "w") as f:
        f.write("# X/Twitter sources in `connections`: who posted them\n\n")
        for r in rows:
            t = read_tweet(str(r[4])) or {}
            words = [w for w in re.findall(r"\w{4,}", r[0]) if w.lower() not in ("the", "with")]
            names_it = any(w.lower() in t.get("text", "").lower() for w in words) if words else False
            studio = ", ".join(devs.get(r[1], {}).get("devs") or [])
            f.write(f"## {r[0]} → {r[1]}\n"
                    f"- posted by **@{t.get('handle', '?')}** ({t.get('name', '')}), {t.get('date', '')}"
                    f"{' — ' + t['err'] if t.get('err') else ''}\n"
                    f"- influencee's Steam developer: {studio or 'unknown'}\n"
                    f"- names the influencer: {'yes' if names_it else '**no**'}\n"
                    f"- text: {t.get('text', '')[:400]}\n- {r[4]}\n\n")
            time.sleep(0.5)
    print(f"{len(rows)} X/Twitter sources -> {out}")


# ── media (interview videos and podcasts) ───────────────────────────────────

MEDIA = os.path.join(ROOT, "docs", "influence-media.md")
# A source that isn't a link is a connection the owner believes in but can't
# point at yet: `check folder`, `look at it`, a note about a Discord. Those are
# the "suspected" rows, and an interview is the likeliest place to confirm one.
def _placeholder(row):
    src = str(row[4] or "").strip()
    return not src.startswith("http") and str(row[3] or "").strip().lower() != "yes"

# What makes a result worth a listen. A title has to name the game AND say one
# of these; "Dome Keeper gameplay" names the game and says nothing.
MEDIA_CUE = re.compile(
    r"interview|developer|\bdevs?\b|creator|designer|director|founder|"
    r"\bq ?& ?a\b|\bama\b|post-?mortem|\bgdc\b|making of|behind the|devlog|"
    r"talks? (?:to|with)|chat(?:ting)? with|sits? down|joins us|joined by|guest|\bfeat\.|\bft\.|"
    r"インタビュー|開発者|인터뷰|개발자|采访|访谈|开发者|entrevista|wywiad|интервью|разработчик", re.I)
# Words that mean a player, not a developer, is talking. Dropped unless the
# title is ALSO an interview ("Dev reacts to my run" survives).
MEDIA_NOISE = re.compile(
    r"gameplay|let'?s play|walkthrough|\breview\b|trailer|tier list|first look|"
    r"guide|tips|speedrun|\bmod\b|#shorts|playthrough|\bep\.? ?\d|\bpart \d|\bday \d|\brun \d",
    re.I)
MEDIA_STRONG = re.compile(r"interview|\bq ?& ?a\b|\bama\b|post-?mortem|\bgdc\b|developer|"
                          r"インタビュー|인터뷰|采访|访谈|entrevista|wywiad|интервью", re.I)


def _short_name(name):
    """`Slime 3K: Rise Against Despot` is said aloud as `Slime 3K`."""
    head = re.split(r"\s*[:\-–]\s+", name)[0]
    return head if len(head) >= 4 and head != name else None


def _mentions(text, name):
    flags = 0 if name in AMBIGUOUS else re.I
    for n in filter(None, (name, _short_name(name))):
        if re.search(r"(?<![\w])" + re.escape(n) + r"(?![\w])", text, flags):
            return True
    return False


def _yt_search(query):
    """YouTube's own results page; the data is a JSON blob in the HTML. No key."""
    page = get("https://www.youtube.com/results?hl=en&search_query=" + urllib.parse.quote(query))
    m = re.search(r"var ytInitialData = (\{.*?\});</script>", page)
    if not m:
        return []
    out = []
    def walk(o):
        if isinstance(o, dict):
            v = o.get("videoRenderer")
            if v and v.get("videoId"):
                txt = lambda k: "".join(r.get("text", "") for r in (v.get(k) or {}).get("runs", [])) \
                    or (v.get(k) or {}).get("simpleText", "")
                snip = " ".join("".join(r.get("text", "") for r in s.get("snippetText", {}).get("runs", []))
                                for s in v.get("detailedMetadataSnippets", []))
                out.append({"url": "https://www.youtube.com/watch?v=" + v["videoId"],
                            "title": txt("title"), "by": txt("ownerText"),
                            "length": txt("lengthText"), "when": txt("publishedTimeText"),
                            "text": snip})
                return
            for x in o.values():
                walk(x)
        elif isinstance(o, list):
            for x in o:
                walk(x)
    walk(json.loads(m.group(1)))
    return out


class _Paced:
    """Apple's search API allows about 20 calls a minute; go a little under."""
    def __init__(self, delay):
        self.delay, self.last = delay, 0.0

    def get(self, url):
        wait = self.last + self.delay - time.time()
        if wait > 0:
            time.sleep(wait)
        self.last = time.time()
        for attempt in range(4):
            try:
                return get(url)
            except Exception as e:
                if "403" not in str(e) and "429" not in str(e):
                    raise
                time.sleep(60 * (attempt + 1))
        raise RuntimeError("rate limited")


def _podcasts(paced, name):
    d = json.loads(paced.get("https://itunes.apple.com/search?media=podcast&entity=podcastEpisode"
                             "&limit=50&term=" + urllib.parse.quote(_short_name(name) or name)))
    out = []
    for r in d.get("results", []):
        ms = r.get("trackTimeMillis") or 0
        out.append({"url": r.get("trackViewUrl", "").split("&uo=")[0],
                    "title": r.get("trackName", ""), "by": r.get("collectionName", ""),
                    "length": "%d min" % (ms // 60000) if ms else "",
                    "when": (r.get("releaseDate") or "")[:10],
                    "text": clean(r.get("description") or r.get("shortDescription") or "")[:600]})
    return out


def _near(text, name, span=150):
    """A cue within `span` characters of the game's name: in a podcast blurb that
    covers six games, "joined by the developer" belongs to the one beside it."""
    flags = 0 if name in AMBIGUOUS else re.I
    for n in filter(None, (name, _short_name(name))):
        for m in re.finditer(r"(?<![\w])" + re.escape(n) + r"(?![\w])", text, flags):
            if MEDIA_CUE.search(text[max(0, m.start() - span):m.end() + span]):
                return True
    return False


def _keep(hit, name, devs):
    """A hit worth listing, and why. None to drop it.

    The cue has to be in the title or the channel/show name ("Shacknews
    Interviews"), or right beside the game's name in the description, or the
    studio has to be named. A cue anywhere in a description is not enough: fan
    podcasts and Let's Plays say "dev" somewhere in nearly every blurb.
    """
    head = hit["title"]
    body = head + " " + hit["text"]
    # The game in the title, or beside a cue in the description. A show that
    # merely shares the name ("Dice With Death - A Dungeons & Dragons podcast")
    # names it in every blurb and is never about the game.
    if not (_mentions(head, name) or _near(hit["text"], name)) or _mentions(hit["by"], name):
        return None
    dev = any(d and len(d) > 3 and re.search(r"(?<![\w])" + re.escape(d) + r"(?![\w])",
                                              body + " " + hit["by"], re.I) for d in devs)
    cue = MEDIA_CUE.search(head) or MEDIA_CUE.search(hit["by"]) or _near(hit["text"], name)
    if not (cue or dev):
        return None
    if MEDIA_NOISE.search(head) and not MEDIA_STRONG.search(head):
        return None
    # "Episode 204: Rise & Shine / Undertale / Thumper / …" is a roundup.
    if len(re.findall(r" / |, | \| | & ", head)) >= 2 and not MEDIA_STRONG.search(head):
        return None
    why = sorted({m.group(0).lower() for m in MEDIA_CUE.finditer(head + " " + hit["by"])})[:3]
    if dev:
        why.append("names the developer")
    elif not why:
        why.append("cue in the description")
    hit["why"] = why
    hit["score"] = (2 * bool(MEDIA_STRONG.search(head)) + 2 * dev
                    + bool(MEDIA_CUE.search(head)) + bool(_mentions(head, name)))
    return hit


def media_targets(games, conns, max_degree):
    """Games worth an interview hunt: few connections, or a connection whose
    source is a placeholder. Returns {name: {"degree", "suspected": [...]}}."""
    deg, sus = {}, {}
    for r in conns:
        deg[r[0]] = deg.get(r[0], 0) + 1
        deg[r[1]] = deg.get(r[1], 0) + 1
        if _placeholder(r):
            # The influencee is the one who would have said it.
            sus.setdefault(r[1], []).append((r[0], str(r[4] or "").strip()))
    out = {}
    for r in games:
        n = r[0]
        if deg.get(n, 0) <= max_degree or n in sus:
            out[n] = {"year": r[1], "degree": deg.get(n, 0), "suspected": sus.get(n, [])}
    return out


def cmd_media(args):
    """Interview videos and podcast episodes to listen to, per game.

    Nobody can read a video, so this does the searching and leaves the listening
    to a person: for each game with `--max-degree` connections or fewer, or with
    a connection whose Source is a placeholder (`check folder`, `look at it`), it
    searches YouTube and Apple Podcasts and keeps results whose title or
    description names the game AND reads like the developer talking (interview,
    podcast, Q&A, postmortem, GDC, devlog, or the studio's own name). It writes
    `docs/influence-media.md`, a checklist that says what to listen for.

    Results are cached in --work/media.jsonl and the run resumes, because Apple's
    API allows about 20 calls a minute (`--delay`, default 3.5 s) and 600 games
    is over half an hour. YouTube is searched in parallel and isn't paced.
    `devs` first is optional but helps: the studio's name in a result is the
    best sign the developer is in it.
    """
    games, conns = load_sheet()
    targets = media_targets(games, conns, args.max_degree)
    dpath = wpath(args, "devs.json")
    devs = json.load(open(dpath)) if os.path.exists(dpath) else {}
    out = wpath(args, "media.jsonl")
    done = resumable(out)
    todo = [n for n in sorted(targets, key=lambda n: (targets[n]["degree"], n.lower())) if n not in done]
    if args.limit:
        todo = todo[:args.limit]
    if args.write_only:
        return write_media_doc(targets, out, devs, args.per_game)
    paced = _Paced(args.delay)
    print(f"{len(targets)} games to search, {len(done)} cached, {len(todo)} to go", flush=True)

    def videos(name):
        q = name + (" roguelike" if name in AMBIGUOUS else "")
        hits, seen = [], set()
        try:
            for query in (f'"{q}" developer interview', f'"{q}" podcast'):
                for h in _yt_search(query):
                    if h["url"] not in seen:
                        seen.add(h["url"])
                        hits.append(h)
        except Exception as e:
            return hits, str(e)
        return hits, None

    apple_refused = None
    with cf.ThreadPoolExecutor(3) as ex, open(out, "a") as f:
        futures = {n: ex.submit(videos, n) for n in todo}
        for name in todo:
            names = _studio(devs, name)
            rec = {"game": name, "videos": [], "podcasts": []}
            vids, err = futures[name].result()
            try:
                if apple_refused:
                    raise RuntimeError(apple_refused)
                if getattr(args, "no_podcasts", False):
                    # Recorded as an error on purpose: the row is redone by the
                    # next run that can reach Apple, videos and all.
                    raise RuntimeError("podcasts not searched (--no-podcasts)")
                pods = _podcasts(paced, name)
            except Exception as e:
                pods, err = [], err or str(e)
                # A refusal that outlasts _Paced's retries (~10 minutes) is Apple
                # blocking this machine, not one busy minute: from the cloud
                # container it answers 403 to everything. Stop asking for the
                # rest of the run; the error rows get redone by the next one.
                if "rate limited" in str(e):
                    apple_refused = "Apple Podcasts refused this machine; rerun `media` later or from your own computer"
            if err:
                rec["err"] = err
            # Raw results are cached and filtered when the doc is written, so
            # the filter can be tuned (`media --write-only`) without searching again.
            rec["videos"], rec["podcasts"] = vids, pods
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
            f.flush()
            v, p = _filtered(rec, name, names, args.per_game)
            print("%-45s %d videos, %d podcasts%s" % (name[:45], len(v), len(p),
                                                     "  (error: %s)" % err[:60] if err else ""), flush=True)
    write_media_doc(targets, out, devs, args.per_game)


def _media_line(kind, h, heard=()):
    meta = " · ".join(x for x in (h["by"], h["length"], h["when"]) if x)
    why = (" — " + ", ".join(h["why"])) if h.get("why") else ""
    title = h["title"].replace("[", "(").replace("]", ")").replace("|", "/")
    return "- [%s] %s [%s](%s) — %s%s" % ("x" if h["url"] in heard else " ", kind, title, h["url"], meta, why)


def _studio(devs, name):
    """The developer's names. Not the publisher: "Devolver" is in a hundred
    podcasts that never mention this game's developer."""
    return [d for d in (devs.get(name) or {}).get("devs") or [] if len(d) > 4]


def _filtered(rec, name, names, per_game):
    pick = lambda hits: sorted(filter(None, (_keep(dict(h), name, names) for h in hits)),
                               key=lambda h: -h["score"])[:per_game]
    return pick(rec["videos"]), pick(rec["podcasts"])


def write_media_doc(targets, jsonl, devs, per_game):
    recs = {}
    if os.path.exists(jsonl):
        for line in open(jsonl):
            r = json.loads(line)
            if r["game"] in targets:
                v, p = _filtered(r, r["game"], _studio(devs, r["game"]), per_game)
                recs[r["game"]] = dict(r, videos=v, podcasts=p)  # a rerun's line replaces the old one
    found = {n: r for n, r in recs.items() if n in targets and (r["videos"] or r["podcasts"])}
    # The doc is rewritten on every run, and the owner ticks lines in it as they
    # listen. Carry those ticks over by URL, or a resumed search would undo them.
    heard = set()
    if os.path.exists(MEDIA):
        heard = set(re.findall(r"^- \[x\] \w+ \[.*?\]\((\S+?)\)", open(MEDIA, encoding="utf8").read(), re.M))
    sus = sorted((n for n in found if targets[n]["suspected"]), key=str.lower)
    low = sorted((n for n in found if not targets[n]["suspected"]),
                 key=lambda n: (targets[n]["degree"], n.lower()))
    lines = [
        "# Interviews and podcasts to listen to",
        "",
        "Videos and podcast episodes where a developer may say what inspired their game, found by "
        "`python3 tools/influence_research.py media`. Nothing here has been watched: each line is a search "
        "result whose title or description names the game and reads like the developer talking. "
        "Expect some misses (a fan podcast, a different game with the same name).",
        "",
        "**How to use it.** Pick a game, listen, and if the developer names an influence, add the row to "
        "`connections` with the video or episode as the Source, and a timestamp if you can "
        "(`youtube.com/watch?v=…&t=754`). Tick the line either way, so the next pass knows it was heard. "
        "The rules for what counts are in `docs/influence-research.md`.",
        "",
        "| | games | results |",
        "|---|---|---|",
        "| 1. Confirm a suspected connection | %d | %d |" % (len(sus), sum(len(found[n]["videos"]) + len(found[n]["podcasts"]) for n in sus)),
        "| 2. Games with %s connection%s | %d | %d |" % (
            "few", "s", len(low), sum(len(found[n]["videos"]) + len(found[n]["podcasts"]) for n in low)),
        "",
        "Searched %d of the %d games that qualify%s; %d had nothing that looked like the developer talking." % (
            len(recs), len(targets),
            "" if len(recs) >= len(targets) else
            " (fewest connections first; `media` picks up where it stopped, see `docs/influence-research.md`)",
            len(recs) - len(found)),
        "",
        "---",
        "",
        "## 1. Confirm a suspected connection",
        "",
        "The sheet connects these, but the Source is a note rather than a link. Listen for the game named.",
        "",
    ]
    def block(n):
        t, r = targets[n], found[n]
        out = ["### %s (%s) — %d connection%s" % (n, t["year"] or "?", t["degree"], "" if t["degree"] == 1 else "s"), ""]
        if t["suspected"]:
            out.append("Listen for: " + "; ".join('**%s** (sheet says "%s")' % (a, s or "nothing")
                                                for a, s in t["suspected"]))
            out.append("")
        out += [_media_line("video", h, heard) for h in r["videos"]]
        out += [_media_line("podcast", h, heard) for h in r["podcasts"]]
        return out + [""]
    for n in sus:
        lines += block(n)
    lines += ["## 2. Games with few connections", "",
              "Held on the map by one connection or none. Listen for any game on the chart.", ""]
    for n in low:
        lines += block(n)
    # Section 3 belongs to `radio`; carry it over untouched.
    radio = _doc_section(open(MEDIA, encoding="utf8").read(), RADIO_SECTION) if os.path.exists(MEDIA) else ""
    text = "\n".join(lines).rstrip() + "\n"
    open(MEDIA, "w", encoding="utf8").write(text + ("\n" + radio if radio else ""))
    print("wrote %s: %d games with something to listen to" % (os.path.relpath(MEDIA, ROOT), len(found)))


# ── transcripts (run on your own computer) ─────────────────────────────────

# How games are said out loud, beside their chart names. Auto-captions are
# often lower case and drop "The", so these are matched without case.
SPOKEN = {
    "The Binding of Isaac": ["Binding of Isaac", "Isaac"], "Enter the Gungeon": ["Gungeon"],
    "Spelunky Classic": ["Spelunky"], "FTL": ["Faster Than Light"], "Vampire Survivors": ["Vampire Survivor"],
    "Risk of Rain 2": ["Risk of Rain two"], "Slay the Spire": ["Slay the Spire", "StS"],
    "Dungeon Crawl Stone Soup": ["Stone Soup"], "Ancient Domains of Mystery": ["ADOM"],
    "Tales of Maj'Eyal": ["ToME", "Maj Eyal"],
}
# Chart names too common as words to match in lower-case speech at all.
UNSPOKEN = {"Rogue", "Hack", "Roll", "Crawl", "Rounds", "Haste", "Powder", "Convoy", "Overworld",
            "From The Top", "Heading Out", "Talented", "Ringer", "Morsels", "Underdogs", "Neophyte",
            "Gnomes", "Omega", "Sil", "Cataclysm", "Eldritch", "Ragnarok", "StS", "ToME"}
SAID = re.compile(r"inspir|influenc|\blove[ds]?\b|favou?rite|big fans?|fans? of|played (?:a lot|so much|tons|a ton)|"
                  r"based on|took (?:a lot )?from|borrow|homage|tribute|reference|ripped off|stole|"
                  r"grew up|obsessed|addicted|\bthe idea\b|started (?:with|from)", re.I)


def _spoken_patterns(names):
    out, chart = [], set(names)
    for g in names:
        # A short name that is a word or another chart game ("Rogue" for
        # Rogue: Genesia) would credit every mention of that one to this one.
        short = _short_name(g)
        short = [short] if short and short not in UNSPOKEN and short not in chart else []
        for n in [g] + SPOKEN.get(g, []) + short:
            if len(n) > 2 and n not in UNSPOKEN and g not in UNSPOKEN:
                out.append((g, re.compile(r"(?<![\w])" + r"[\s:\-–—]+".join(
                    map(re.escape, re.split(r"[\s:\-–—]+", n))) + r"(?![\w])", re.I)))
            elif n in UNSPOKEN and n[0].isupper():
                out.append((g, re.compile(r"(?<![\w])" + re.escape(n) + r"(?![\w])")))  # case-sensitive
    return out


def _media_items(sections, include_heard):
    """(game, kind, title, url) for each line of docs/influence-media.md."""
    items, game, sec = [], None, None
    for line in open(MEDIA, encoding="utf8"):
        if line.startswith("## "):
            sec = line[3]
        elif line.startswith("### "):
            game = re.sub(r"\s+(?:\(\d{4}|\(\?|—).*", "", line[4:].strip())
        else:
            m = re.match(r"- \[( |x)\] (video|podcast) \[(.*?)\]\((\S+?)\)", line)
            if m and game and sec in sections and (include_heard or m.group(1) == " "):
                items.append((game, m.group(2), m.group(3), m.group(4)))
    return items


def _yt_captions(url, cookies):
    """[(ms, text)] from a video's captions: manual English first, then the
    auto-captions in the video's own language (a German interview's names
    survive in German), then auto English."""
    import yt_dlp
    opts = {"skip_download": True, "quiet": True, "no_warnings": True}
    if cookies:
        opts["cookiesfrombrowser"] = (cookies,)
    with yt_dlp.YoutubeDL(opts) as ydl:
        info = ydl.extract_info(url, download=False)
        manual, auto = info.get("subtitles") or {}, info.get("automatic_captions") or {}
        pick = ([k for k in manual if k.startswith("en")] and ("manual", manual, [k for k in manual if k.startswith("en")][0])) \
            or ([k for k in auto if k.endswith("-orig")] and ("auto", auto, [k for k in auto if k.endswith("-orig")][0])) \
            or ("en" in auto and ("auto", auto, "en")) \
            or (manual and ("manual", manual, next(iter(manual))))
        if not pick:
            return None, info.get("title")
        kind, tracks, lang = pick
        fmt = next((f for f in tracks[lang] if f.get("ext") == "json3"), None)
        if not fmt:
            return None, info.get("title")
        data = json.loads(ydl.urlopen(fmt["url"]).read().decode("utf8"))
    segs = []
    for ev in data.get("events", []):
        text = "".join(s.get("utf8", "") for s in ev.get("segs") or []).replace("\n", " ").strip()
        if text:
            segs.append((int(ev.get("tStartMs", 0)), text))
    return {"source": f"{kind} captions ({lang})", "segments": segs}, info.get("title")


def _podcast_audio(url):
    """The audio file behind an Apple Podcasts episode link or a Roguelike Radio post."""
    if "roguelikeradio.com" in url:
        m = re.search(r'https?://[^"\'<>\s]+\.mp3', get(url))
        return m.group(0) if m else None
    m = re.search(r"/id(\d+)\?i=(\d+)", url)
    if not m:
        return None
    found = json.loads(get(f"https://itunes.apple.com/lookup?id={m.group(1)}&entity=podcastEpisode&limit=300"))
    for r in found.get("results", []):
        if str(r.get("trackId")) == m.group(2):
            return r.get("episodeUrl")
    return None


def _whisper(audio_url, work, model_name):
    """[(ms, text)] from a speech-to-text pass over a podcast episode."""
    from faster_whisper import WhisperModel
    path = os.path.join(work, "episode.audio")
    req = urllib.request.Request(audio_url, headers=UA)
    with urllib.request.urlopen(req, timeout=120) as r, open(path, "wb") as f:
        while chunk := r.read(1 << 20):
            f.write(chunk)
    try:
        model = _whisper.model = getattr(_whisper, "model", None) or WhisperModel(model_name, compute_type="int8")
        segments, info = model.transcribe(path, vad_filter=True)
        return {"source": f"whisper {model_name} ({info.language})",
                "segments": [(int(s.start * 1000), s.text.strip()) for s in segments]}
    finally:
        os.remove(path)


def _hits(segments, pats, own, span=200):
    """Each chart game named in a transcript, with the words around it and the
    moment it is said. A name said several times within a minute is one hit."""
    text, starts, pos = "", [], []
    for ms, t in segments:
        pos.append(len(text))
        starts.append(ms)
        text += t + " "
    found = [(g, m) for g, p in pats if g != own and g not in own for m in p.finditer(text)]
    # "Hades" inside "Hades II", "Isaac" inside "The Binding of Isaac": only the longer name counts.
    inside = lambda g, m: any(h != g and n.start() <= m.start() and m.end() <= n.end()
                              and n.span() != m.span() for h, n in found)
    out, last = [], {}
    for g, m in sorted(found, key=lambda x: x[1].start()):
        if not inside(g, m):
            i = max(0, bisect.bisect_right(pos, m.start()) - 1)
            ms = starts[i]
            if ms - last.get(g, -10 ** 9) < 60000:
                continue
            last[g] = ms
            window = text[max(0, m.start() - span):m.end() + span]
            out.append({"game": g, "ms": ms, "said": sorted({x.lower() for x in SAID.findall(window)}),
                        "text": re.sub(r"\s+", " ", window).strip()})
    return sorted(out, key=lambda h: h["ms"])


def cmd_transcripts(args):
    """Read the videos (and, with --podcasts, the episodes) in
    docs/influence-media.md for every chart game they name, so nobody has to
    listen to two hours to find the thirty seconds that matter.

    RUN THIS ON YOUR OWN COMPUTER. YouTube asks the cloud container to sign in
    and every caption mirror is refused too. `pip install yt-dlp`, and pass
    `--cookies-from-browser firefox` (or chrome, edge…) if YouTube asks you to
    sign in as well. For podcasts, `pip install faster-whisper`; it transcribes
    on your CPU, roughly an hour of audio in ten to twenty minutes with the
    `small` model, so pick games with --game or cap it with --limit.

    Each transcript is cached in --work/transcripts.jsonl and a rerun resumes.
    The output, --work/transcripts.md, lists each game a video names, with the
    moment (a link that starts the video there) and the words around it,
    influence words first ("inspired", "loved", "based on"). A hit is a place
    to listen, not a source: auto-captions mishear names, and a developer
    naming a game is not saying it shaped theirs. A pair already on the sheet
    is marked, since a clip of that moment would prove it.
    """
    games, conns = load_sheet()
    have = connected(conns)
    pats = _spoken_patterns([r[0] for r in games])
    items = _media_items(args.sections, args.include_heard)
    kinds = {"video"} | ({"podcast"} if args.podcasts else set())
    items = [it for it in items if it[1] in kinds and (not args.game or it[0] in args.game)]
    out = wpath(args, "transcripts.jsonl")
    done = set()
    if os.path.exists(out):
        for line in open(out):
            r = json.loads(line)
            if not r.get("err") or "Private video" in r["err"] or "unavailable" in r["err"]:
                done.add(r["url"])
    todo = [it for it in items if it[3] not in done]
    print(f"{len(items)} items, {len(items) - len(todo)} cached, {len(todo)} to read"
          + (f" (this run: {args.limit})" if args.limit and args.limit < len(todo) else ""), flush=True)
    if args.limit:
        todo = todo[:args.limit]
    if todo and not args.write_only:
        with open(out, "a") as f:
            for game, kind, title, url in todo:
                rec = {"game": game, "kind": kind, "title": title, "url": url}
                try:
                    if kind == "video":
                        got, real = _yt_captions(url, args.cookies_from_browser)
                        rec["title"] = real or title
                    else:
                        audio = _podcast_audio(url)
                        got = _whisper(audio, args.work, args.model) if audio else None
                    if got:
                        rec.update(got)
                    else:
                        rec["err"] = "no captions" if kind == "video" else "no audio found"
                except Exception as e:
                    rec["err"] = str(e)[:300]
                    if "Sign in to confirm" in rec["err"] and not args.cookies_from_browser:
                        sys.exit("YouTube wants a signed-in browser: rerun with --cookies-from-browser firefox "
                                 "(or chrome, edge, safari). Transcripts read so far are saved.")
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
                f.flush()
                print("%-35s %-7s %s" % (game[:35], kind, rec.get("err") or "%d lines" % len(rec["segments"])),
                      flush=True)
                time.sleep(args.delay)
    recs = {}
    for line in open(out) if os.path.exists(out) else []:
        r = json.loads(line)
        recs[r["url"]] = r
    by_game, n = {}, 0
    for r in recs.values():
        if r.get("segments"):
            hits = _hits(r["segments"], pats, r["game"])
            if hits:
                by_game.setdefault(r["game"], []).append((r, hits))
    path = wpath(args, "transcripts.md")
    with open(path, "w", encoding="utf8") as f:
        f.write("# Chart games named in the interviews\n\nFrom `influence_research.py transcripts`. Each line is "
                "a moment to listen to, not a source: check what is said, and that it is the developer saying it. "
                "Lines with influence words nearby come first.\n\n")
        for game in sorted(by_game, key=str.lower):
            f.write(f"## {game}\n\n")
            for r, hits in by_game[game]:
                f.write(f"### [{r['title']}]({r['url']}) — {r['source']}\n\n")
                for h in sorted(hits, key=lambda h: (not h["said"], h["ms"])):
                    s = h["ms"] // 1000
                    at = (f"{r['url']}{'&' if '?' in r['url'] else '?'}t={s}" if r["kind"] == "video" else r["url"])
                    on = " *(on the sheet already: a clip of this would prove it)*" \
                        if (h["game"], game) in have else ""
                    said = f" — near: {', '.join(h['said'])}" if h["said"] else ""
                    f.write(f"- **{h['game']} → {game}?** at [{s // 3600}:{s // 60 % 60:02d}:{s % 60:02d}]({at})"
                            f"{said}{on}\n  …{h['text']}…\n")
                    n += 1
                f.write("\n")
    print(f"{sum(1 for r in recs.values() if r.get('segments'))} transcripts read, {n} moments -> {path}")


# ── titles (native-script names) ────────────────────────────────────────────

TITLE_LANGS = ("japanese", "schinese", "tchinese", "koreana")


def _non_latin(text):
    return any(c.isalpha() and c > "ɏ" for c in text)


def cmd_titles(args):
    """Each game's title on its Steam page in Japanese, Chinese and Korean.

    A Japanese developer writing in Japanese names 風来のシレン, not "Shiren the
    Wanderer", and the name patterns only knew the English one, so every CJK
    sentence naming a chart game went unread. Steam serves a game's localised
    name when the page is asked for in that language (Crown Trick is
    不思议的皇冠 in Chinese). Only names with non-Latin letters are kept; a page
    that isn't localised answers with the English name. `steam`, `cues`,
    `wanted`, `forums` and the scans below read titles.json when it exists.

    Four requests a game. The store API rate-limits after a few hundred; a
    game that failed is left out of the cache and retried on the next run.
    """
    devs = load_devs(args)
    path = wpath(args, "titles.json")
    cache = json.load(open(path)) if os.path.exists(path) else {}

    def one(item):
        name, v = item
        aid = v.get("aid")
        if not aid or name in cache:
            return name, cache.get(name, [])
        found = []
        for lang in TITLE_LANGS:
            try:
                d = json.loads(get(f"https://store.steampowered.com/api/appdetails?l={lang}"
                                   f"&filters=basic&appids={aid}"))[aid]
            except Exception:
                return name, None
            t = (d.get("data") or {}).get("name", "") if d.get("success") else ""
            if t and _non_latin(t) and t not in found:
                found.append(t)
        return name, found

    with cf.ThreadPoolExecutor(4) as ex:
        for name, found in ex.map(one, devs.items()):
            if found is not None:
                cache[name] = found
    json.dump(cache, open(path, "w"), indent=0, ensure_ascii=False)
    missing = sum(1 for n, v in devs.items() if v.get("aid") and n not in cache)
    print(f"{sum(1 for v in cache.values() if v)} of {len(cache)} games have a native-script title"
          + (f"; {missing} failed, run again for them" if missing else "") + f" -> {path}")
    wd_path = wpath(args, "titles_wikidata.json")
    try:
        wd = wikidata_titles(devs)
    except Exception as e:
        print(f"Wikidata didn't answer ({e}); {wd_path} left as it was")
        return
    json.dump(wd, open(wd_path, "w"), indent=0, ensure_ascii=False)
    print(f"{len(wd)} games have a native name on Wikidata -> {wd_path}")


# Wikimedia asks scripts to say who they are; a browser User-Agent gets throttled.
WIKIMEDIA_UA = {"User-Agent": "RoguelikeLikeResearch/1.0 (https://github.com/batsling/Roguelike-like)"}
# Native names that are also ordinary words, and would match every page:
# witch (Noita), isolation (Sundered), famine (Don't Starve), "log" (Rogue).
# And one that is wrong: Rogue's Chinese label on Wikidata is its co-author,
# Michael Toy.
WIKIDATA_SKIP = {"女巫", "隔离", "饥荒", "로그", "迈克尔·托依"}


def wikidata_titles(devs):
    """Native-script names from Wikidata's labels and aliases, by Steam app id.

    Steam only knows a localised title when the store page is localised, so
    the name a Japanese or Chinese developer actually writes is often missing
    from titles.json: TOKOYO's developer credits ローグレガシー (Rogue Legacy),
    which Steam has no Japanese title for. Wikidata has it. One query.
    """
    ids = {str(v["aid"]): n for n, v in devs.items() if v.get("aid")}
    q = ("SELECT ?app ?l WHERE { VALUES ?app { %s } ?g wdt:P1733 ?app . "
         "{ ?g rdfs:label ?l } UNION { ?g skos:altLabel ?l } FILTER(LANG(?l) IN (%s)) }"
         % (" ".join(f'"{a}"' for a in ids),
            ",".join(f'"{l}"' for l in ("ja", "zh", "zh-hans", "zh-hant", "zh-cn", "zh-tw", "zh-hk", "ko"))))
    req = urllib.request.Request("https://query.wikidata.org/sparql",
                                 data=urllib.parse.urlencode({"query": q}).encode(),
                                 headers={**WIKIMEDIA_UA, "Accept": "application/sparql-results+json"})
    out = {}
    for r in json.loads(urllib.request.urlopen(req, timeout=180).read())["results"]["bindings"]:
        # "小丑牌 (电子游戏)": the bracket is Wikipedia's "(video game)", and left
        # in, native_aliases would make 电子游戏 a name for Balatro.
        t = re.sub(r"\s*[(（][^)）]*[)）]", "", r["l"]["value"]).strip()
        if _non_latin(t) and t not in WIKIDATA_SKIP:
            out.setdefault(ids[r["app"]["value"]], set()).add(t)
    # A sequel labelled without its number (Rogue Legacy 2 is ローグ・レガシー on
    # Wikidata) would share the first game's name, and load_titles drops a
    # shared name from both. It stays with the first game.
    key = lambda t: re.sub(r"[・\s]", "", t)
    for n in list(out):
        base = re.sub(r"\s+(?:2|3|4|II|III|IV)$", "", n)
        if base != n and base in out:
            out[n] -= {t for t in out[n] if key(t) in {key(b) for b in out[base]}}
    return {n: sorted(v) for n, v in sorted(out.items()) if v}


# ── first-hand pages beyond Steam: itch, Kickstarter, Reddit, studio sites ──
#
# All four work the same way. A fetch step reads one game's pages and appends
# them RAW to <source>.jsonl (resumable, like `forums`), and the triage step
# writes <source>.md from that cache: every sentence that makes a claim (CLAIM
# or CUE) beside another chart game's name, for a pair the sheet doesn't have.
# Keeping the raw text means the filter can change without fetching again
# (`--write-only`).

def page_text(page):
    """A web page's readable text: scripts, styles and site chrome dropped."""
    page = re.sub(r"<(script|style|nav|header|footer|noscript)\b[^>]*>.*?</\1>", " ", page, flags=re.S | re.I)
    return clean(page)


def scan_docs(docs, pats, name, have):
    out = []
    for kind, url, text in docs:
        for sent in sentences(text):
            if len(sent) > 700 or not (CLAIM.search(sent) or CUE.search(sent)) or NOISE.search(sent):
                continue
            for g in named_in(sent, pats, name):
                if (g, name) not in have and (name, g) not in have:
                    out.append((g, kind, url, sent.strip()[:500]))
    return out


def collect(args, source, fetch, threads=1):
    """Run `fetch(name) -> {"docs": [(kind, url, text)], ...}` over the games
    and append each result to <source>.jsonl, skipping games already there."""
    games, conns = load_sheet()
    out = wpath(args, f"{source}.jsonl")
    done = resumable(out)
    todo = [n for n in game_order(args, games, conns) if n not in done]
    if args.limit:
        todo = todo[:args.limit]
    print(f"{len(done)} cached, {len(todo)} to go", flush=True)

    def safe(name):
        try:
            return fetch(name)
        except Exception as e:
            return {"docs": [], "err": str(e)[:200]}

    with cf.ThreadPoolExecutor(threads) as ex, open(out, "a") as f:
        try:
            for name, rec in zip(todo, ex.map(safe, todo)):
                rec["game"] = name
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
                f.flush()
                print("%-45s %d page(s)%s" % (name[:45], len(rec.get("docs", [])),
                                              "  " + (rec.get("note") or rec.get("err", ""))[:80]
                                              if rec.get("note") or rec.get("err") else ""), flush=True)
        except BaseException:
            # A source that gives up (reddit's sys.exit after five minutes of
            # "slow down") must not leave the rest of the queue to run: the
            # executor's exit would wait for every queued game, each of which
            # sits out the same five minutes. Ninety minutes for 18 games, once.
            ex.shutdown(wait=False, cancel_futures=True)
            raise


def write_triage(args, source, title, intro):
    games, conns = load_sheet()
    have = connected(conns)
    pats = name_patterns([r[0] for r in games], load_titles(args))
    recs = {}
    jsonl = wpath(args, f"{source}.jsonl")
    if os.path.exists(jsonl):
        for line in open(jsonl):
            r = json.loads(line)
            recs[r["game"]] = r  # a rerun's line replaces the old one
    path = wpath(args, f"{source}.md")
    n = 0
    with open(path, "w") as f:
        f.write(f"# {title}\n\n{intro}\n\n")
        for name in sorted(recs, key=str.lower):
            r = recs[name]
            seen, lines = set(), []
            for g, kind, url, sent in scan_docs(r.get("docs", []), pats, name, have):
                if (g, sent[:80]) not in seen:
                    seen.add((g, sent[:80]))
                    lines.append(f"- **{name}** mentions **{g}** [{kind}] {url}\n  {sent}\n")
            if lines:
                n += len(lines)
                f.write(f"## {name}" + (f"  ({r['who']})" if r.get("who") else "") + "\n" + "".join(lines) + "\n")
    print(f"{len(recs)} games read, {n} sentences to check -> {path}")


def _norm(s):
    return re.sub(r"[^a-z0-9]", "", html.unescape(s or "").lower())


def _cut(page, start, stops, cap=40000):
    """The text from the tag carrying `start` to the first of `stops`."""
    i = page.find(start)
    if i < 0:
        return ""
    i = page.find(">", i) + 1
    ends = [j for j in (page.find(s, i) for s in stops) if j > 0]
    return page_text(page[i:min(ends + [i + cap])])


def cmd_itch(args):
    """A game's itch.io page and devlog, for the small games nothing else finds.

    An itch page and its devlog posts are written by whoever uploaded the game,
    which for a jam game or a solo developer's first release is the only place
    they ever wrote about it. The comments under a post are players and are
    cut off. The game is found by exact title in itch's search; several
    uploads can share a title (a tileset called "Brogue", a fan port), so the
    itch account is printed beside the Steam developer and a mismatch says so.
    """
    devs = json.load(open(wpath(args, "devs.json"))) if os.path.exists(wpath(args, "devs.json")) else {}

    def fetch(name):
        page = get("https://itch.io/search?q=" + urllib.parse.quote(name))
        # The title link's attributes come in a different order from one
        # response to the next, so the tag is read attribute by attribute.
        exact = []
        for tag, title in re.findall(r'<a\b([^>]*\btitle game_link\b[^>]*)>([^<]+)<', page):
            m = re.search(r'href="(https://([\w-]+)\.itch\.io/[^"]+)"', tag)
            if m and _norm(title) == _norm(name) and m.groups() not in exact:
                exact.append(m.groups())
        if not exact:
            return {"docs": [], "note": "not on itch"}
        studio = [_norm(d) for d in (devs.get(name) or {}).get("devs") or []]
        same = lambda user: any(_norm(user) and (_norm(user) in d or d in _norm(user)) for d in studio if d)
        url, user = sorted(exact, key=lambda x: not same(x[1]))[0]
        who = f"itch user {user}; Steam developer {', '.join((devs.get(name) or {}).get('devs') or []) or 'unknown'}"
        if studio and not same(user):
            who += " — NOT the same name, check it is the developer's upload"
        docs = [("itch page", url, _cut(get(url), 'class="formatted_description',
                                        ['class="more_information_toggle"', 'class="game_info_panel_widget"']))]
        try:
            rss = get(url + "/devlog.rss")
        except Exception:
            rss = ""  # a game without a devlog answers 404
        for post in re.findall(r"<item>.*?<link>([^<]+)</link>", rss, re.S)[:args.max_posts]:
            body = _cut(get(post), "user_formatted post_body", ["community_post_list_widget", 'class="footer"'])
            docs.append(("itch devlog", post, body))
            time.sleep(0.5)
        return {"docs": docs, "who": who}

    if not args.write_only:
        collect(args, "itch", fetch, threads=3)
    write_triage(args, "itch", "itch.io pages and devlogs — read every line",
                 "Written by whoever uploaded the game. Check the itch account beside each game is the developer.")


def cmd_kickstarter(args):
    """A game's Kickstarter campaign page, where developers list their inspirations.

    A campaign is written by the people asking for the money, and its story
    very often has an "Inspirations" heading or a "fans of X and Y will…"
    line, since that is how a pitch explains itself. Found through
    Kickstarter's own discover search; a campaign counts when its name starts
    with the game's.

    KICKSTARTER REFUSES CLOUD MACHINES (403 to every request from the Claude
    Code container, October 2026). Run this one from your own computer. It
    stops at the first refusal rather than recording 500 failures.
    """
    def fetch(name):
        try:
            j = json.loads(get("https://www.kickstarter.com/discover/advanced?format=json&sort=magic&term="
                               + urllib.parse.quote(name)))
        except urllib.error.HTTPError as e:
            if e.code == 403:
                sys.exit("Kickstarter answered 403: it refuses this machine. Run `kickstarter` from your own computer.")
            raise
        hits = [p for p in j.get("projects", []) if _norm(p.get("name")).startswith(_norm(name))]
        if not hits:
            return {"docs": [], "note": "no campaign"}
        p = hits[0]
        url = (p.get("urls", {}).get("web", {}).get("project") or "").split("?")[0]
        time.sleep(args.delay)
        return {"docs": [("kickstarter", url, page_text(get(url + "/description")))],
                "who": f"campaign by {(p.get('creator') or {}).get('name', '?')}, {p.get('state', '')}"}

    if not args.write_only:
        collect(args, "kickstarter", fetch)
    write_triage(args, "kickstarter", "Kickstarter campaigns — read every line",
                 "Written by the campaign's creator. Check the creator is the game's developer.")


# Reddit itself refuses cloud machines, but the Arctic Shift archive serves
# the same posts and comments without a key. Its search needs a subreddit.
ARCTIC = "https://arctic-shift.photon-reddit.com/api"
REDDIT_SUBS = ["roguelikes", "roguelites", "roguelikedev", "IndieGaming", "IndieDev", "gamedev", "Games", "IAmA"]
# A post the game's developer wrote about their own game. Only these threads
# are read; "what game is like X?" threads are players.
OWN_POST = re.compile(r"\bAMA\b|ask me anything|\bI(?:'ve| have)? (?:made|released|launched|finished)\b|"
                      r"\bwe(?:'ve| have)? (?:made|released|launched|finished)\b|\bmy (?:first |indie )?game\b|"
                      r"\bour (?:first |indie )?game\b|\bdevs? (?:here|of)\b|\bdeveloper of\b|devlog|post-?mortem|"
                      r"\bsolo dev", re.I)


def cmd_reddit(args):
    """Developers on Reddit: AMAs and launch posts, and r/roguelikedev.

    Two searches per game, through the Arctic Shift archive:
      1. posts in REDDIT_SUBS whose title names the game AND reads like its
         developer posting (an AMA, "I made", "our game", a postmortem). The
         post's own text and the original poster's replies in that thread are
         read; other people's replies are not.
      2. r/roguelikedev comments naming the game. Most are Sharing Saturday,
         where developers write about their own projects, but a comment can be
         one developer mentioning another's game, so read who wrote it.
    Neither proves the account is the developer. The account is in each line's
    label; check it against the studio before taking a quote.
    """
    paced = _Paced(args.delay)

    def arctic(path, **params):
        # Its rate limit answers 422 with {"error": "Timeout. Maybe slow down a
        # bit"}, the same as a search that really ran out of time. Both mean wait.
        for attempt in range(4):
            try:
                j = json.loads(paced.get(f"{ARCTIC}/{path}?" + urllib.parse.urlencode(params)))
            except urllib.error.HTTPError as e:
                if e.code != 422:
                    raise
                j = json.loads(e.read().decode("utf8", "replace") or "{}")
                if "timeout" not in str(j.get("error", "")).lower():
                    raise RuntimeError(j.get("error") or str(e))
            if not j.get("error"):
                return j.get("data") or []
            time.sleep(30 * (attempt + 1))
        # Five minutes of refusals is the archive throttling this machine, not
        # one slow search: carrying on costs ~45 min a game and records nothing.
        sys.exit("Arctic Shift kept answering 'slow down' for five minutes; stopped. Games done so far "
                 "are saved and a rerun resumes. Try later, with a larger --delay, or from your own computer.")

    def fetch(name):
        q = _short_name(name) or name
        docs = []
        for sub in REDDIT_SUBS:
            for p in arctic("posts/search", subreddit=sub, title=q, limit=50,
                            fields="id,title,author,selftext"):
                if not (_mentions(p["title"], name) and OWN_POST.search(p["title"])):
                    continue
                url = f"https://www.reddit.com/r/{sub}/comments/{p['id']}/"
                op = p["author"]
                docs.append((f"r/{sub} post by u/{op}", url, clean(p["title"] + " . " + (p.get("selftext") or ""))))
                if op in ("[deleted]", "AutoModerator"):
                    continue
                for c in arctic("comments/search", link_id=p["id"], author=op, limit=100, fields="id,body"):
                    docs.append((f"r/{sub} reply by OP u/{op}", f"{url}_/{c['id']}/", clean(c["body"])))
        for c in arctic("comments/search", subreddit="roguelikedev", body=q, limit=100,
                        fields="id,author,body,link_id"):
            if _mentions(c["body"], name):
                docs.append((f"r/roguelikedev comment by u/{c['author']}",
                             f"https://www.reddit.com/r/roguelikedev/comments/{c['link_id'][3:]}/_/{c['id']}/",
                             clean(c["body"])))
        return {"docs": docs}

    if not args.write_only:
        collect(args, "reddit", fetch)
    write_triage(args, "reddit", "Reddit posts by developers — read every line",
                 "Each label names the account. Neither search proves it is the developer: check before quoting.")


# ── bluesky, substack, patreon ─────────────────────────────────────────────

BSKY = "https://api.bsky.app/xrpc/"  # public.api.bsky.app answers 403 from the cloud container
# A post that reads like the person who made the game: "our game", "I made".
OWN_WORDS = re.compile(r"\b(?:our|my) (?:new |next |first |upcoming |indie )?(?:game|roguelike|roguelite|"
                       r"deckbuilder|project)\b|\bI(?:'m| am)? (?:made|making|developing|working on)\b|"
                       r"\bwe(?:'re| are)? (?:made|making|developing|working on)\b|\bdevlog\b|"
                       r"\bwishlist\b", re.I)


def _matches_studio(text, names):
    t = _norm(text)
    return any(n and len(n) >= 4 and n in t for n in names)


def cmd_bluesky(args):
    """Developers on Bluesky: their own accounts, read back through.

    For each game: find the studio's account (an actor search for the Steam
    developer's name and for the game, kept when the account's name, handle or
    bio carries one of them), read its posts and replies, and add a post
    search for the game's name. Posts from the matched accounts are read
    whole; a post from anyone else is kept only when it reads like whoever
    made the game ("our game", "I'm making", "devlog") and says which account
    it is, so check that account before quoting it. Bluesky is where many
    studios moved from X in 2024-25, and a developer's own feed answers "what
    inspired it?" in replies that no search for the game's name ever finds.
    """
    devs = json.load(open(wpath(args, "devs.json"))) if os.path.exists(wpath(args, "devs.json")) else {}
    paced = _Paced(args.delay)

    def call(method, **params):
        # The API resets the connection now and then under steady use; a short
        # wait and a retry is enough, and a game that still fails is redone next run.
        for attempt in range(4):
            try:
                return json.loads(paced.get(BSKY + method + "?" + urllib.parse.urlencode(params)))
            except (urllib.error.URLError, ConnectionError) as e:
                if attempt == 3 or isinstance(e, urllib.error.HTTPError):
                    raise
                time.sleep(5 * (attempt + 1))

    def link(post):
        return "https://bsky.app/profile/%s/post/%s" % (post["author"]["handle"], post["uri"].rsplit("/", 1)[-1])

    def fetch(name):
        studio = (devs.get(name) or {}).get("devs") or []
        keys = [_norm(s) for s in studio] + [_norm(name), _norm(_short_name(name) or "")]
        accounts = {}
        for q in dict.fromkeys(studio + [name]):
            for a in call("app.bsky.actor.searchActors", q=q, limit=10).get("actors", []):
                who = " ".join((a.get("displayName") or "", a["handle"].split(".")[0], a.get("description") or ""))
                if _matches_studio(who, keys):
                    accounts[a["did"]] = a
        accounts = dict(list(accounts.items())[:3])
        docs, seen = [], set()
        for did, a in accounts.items():
            cursor, label = None, f"bluesky post by @{a['handle']} ({a.get('displayName') or ''})"
            for _ in range(args.max_pages):
                params = dict(actor=did, limit=100, filter="posts_with_replies")
                if cursor:
                    params["cursor"] = cursor
                page = call("app.bsky.feed.getAuthorFeed", **params)
                for item in page.get("feed", []):
                    p = item["post"]
                    if item.get("reason") or p["author"]["did"] != did or p["uri"] in seen:
                        continue  # a repost is someone else's words
                    seen.add(p["uri"])
                    docs.append((label, link(p), clean(p["record"].get("text", ""))))
                cursor = page.get("cursor")
                if not cursor:
                    break
        for p in call("app.bsky.feed.searchPosts", q=f'"{_short_name(name) or name}"', limit=100).get("posts", []):
            text = clean(p["record"].get("text", ""))
            if p["uri"] in seen or not _mentions(text, name):
                continue
            if p["author"]["did"] in accounts or OWN_WORDS.search(text):
                seen.add(p["uri"])
                docs.append((f"bluesky post by @{p['author']['handle']} (found by search; check it is the developer)",
                             link(p), text))
        who = ", ".join("@" + a["handle"] for a in accounts.values()) or "no account found"
        return {"docs": docs, "who": who}

    if not args.write_only:
        collect(args, "bluesky", fetch, threads=2)
    write_triage(args, "bluesky", "Bluesky posts by developers — read every line",
                 "Each game's heading names the accounts read. Lines found by search say so: "
                 "check that account is the developer before quoting it.")


def cmd_substack(args):
    """Developers' newsletters on Substack.

    Substack's own search (`top/search`, the one its site uses) for the game's
    name; a post is read in full when its title or blurb names the game and the
    post is public. Most hits are someone writing ABOUT the game, so each line
    names the newsletter and its author, and a quote counts only when the
    newsletter is the developer's. "Brogue" is also a shoe: the name match on
    the post itself keeps most of that out, not all.
    """
    paced = _Paced(args.delay)

    def fetch(name):
        q = _short_name(name) or name
        found = json.loads(paced.get("https://substack.com/api/v1/top/search?" +
                                     urllib.parse.urlencode({"query": f"{q} game", "page": 0})))
        docs = []
        for item in found.get("items", []):
            p = item.get("post") or {}
            url = p.get("canonical_url") or ""
            if item.get("type") != "post" or not url or p.get("audience") not in (None, "everyone"):
                continue
            if not _mentions(" ".join((p.get("title") or "", p.get("subtitle") or "",
                                       p.get("truncated_body_text") or "", p.get("description") or "")), name):
                continue
            m = re.match(r"(https://[^/]+)/p/([^/?#]+)", url)
            if not m:
                continue
            try:
                body = json.loads(paced.get(f"{m.group(1)}/api/v1/posts/{m.group(2)}")).get("body_html") or ""
            except Exception:
                continue  # a custom domain that doesn't answer the API
            users = (item.get("context") or {}).get("users") or []
            by = ", ".join(u.get("name") or "" for u in users) or "unknown"
            docs.append((f"substack {urllib.parse.urlparse(url).netloc} by {by}", url, page_text(body)))
        return {"docs": docs}

    if not args.write_only:
        collect(args, "substack", fetch)
    write_triage(args, "substack", "Substack posts naming the game — read every line",
                 "Most are written about the game, not by its developer. Check the newsletter is theirs.")


def cmd_patreon(args):
    """Which studios have a Patreon. The posts themselves can't be read here.

    Patreon's API lists a campaign's posts but returns their text empty without
    a login, and its post pages answer 403 to the cloud container. So this only
    finds the campaign (searched by the Steam developer's name and the game's,
    kept when the campaign's name or "creating …" line carries one of them)
    and lists its public post titles that name a chart game, for reading in a
    browser where you are logged in.
    """
    devs = json.load(open(wpath(args, "devs.json"))) if os.path.exists(wpath(args, "devs.json")) else {}
    paced = _Paced(args.delay)
    games, conns = load_sheet()
    pats = name_patterns([r[0] for r in games])

    def fetch(name):
        studio = (devs.get(name) or {}).get("devs") or []
        keys = [_norm(s) for s in studio] + [_norm(name), _norm(_short_name(name) or "")]
        camps = {}
        for q in dict.fromkeys(studio + [name]):
            for c in json.loads(paced.get("https://www.patreon.com/api/search?" +
                                          urllib.parse.urlencode({"q": q}))).get("data", []):
                a = c.get("attributes") or {}
                if c.get("type") == "campaign-document" and _matches_studio(
                        (a.get("name") or "") + " " + (a.get("creation_name") or ""), keys):
                    camps[c["id"].split("_")[-1]] = a
        out = []
        for cid, a in list(camps.items())[:2]:
            titles, url = [], ("https://www.patreon.com/api/posts?" + urllib.parse.urlencode({
                "filter[campaign_id]": cid, "filter[is_by_creator]": "true", "sort": "-published_at",
                "page[size]": 50, "fields[post]": "title,url,current_user_can_view"}))
            for _ in range(args.max_pages):
                page = json.loads(paced.get(url))
                for p in page.get("data", []):
                    t = (p.get("attributes") or {}).get("title") or ""
                    if named_in(t, pats, name):
                        titles.append({"title": t, "url": p["attributes"].get("url"),
                                       "public": p["attributes"].get("current_user_can_view")})
                url = (page.get("links") or {}).get("next")
                if not url:
                    break
            out.append({"url": a.get("url"), "name": a.get("name"), "creating": a.get("creation_name"),
                        "titles": titles})
        return {"docs": [], "campaigns": out}

    if not args.write_only:
        collect(args, "patreon", fetch)
    recs = {}
    for line in open(wpath(args, "patreon.jsonl")):
        r = json.loads(line)
        recs[r["game"]] = r
    path = wpath(args, "patreon.md")
    with open(path, "w") as f:
        f.write("# Studios with a Patreon\n\nRead these logged in: the text isn't visible from here.\n\n")
        for name in sorted(recs, key=str.lower):
            for c in recs[name].get("campaigns") or []:
                f.write(f"- **{name}**: [{c['name']}]({c['url']}) — creating {c['creating']}\n")
                for t in c["titles"]:
                    f.write(f"  - [{t['title']}]({t['url']}){'' if t['public'] else ' (patrons only)'}\n")
    print(f"{sum(bool(r.get('campaigns')) for r in recs.values())} of {len(recs)} games have a campaign -> {path}")


# A Steam page's "website" is often not a website.
NOT_A_SITE = re.compile(r"(?:^|\.)(?:twitter|x|facebook|discord|youtube|youtu|instagram|steampowered|"
                        r"steamcommunity|reddit|tiktok|twitch|linktr|bsky|patreon|itch)\.", re.I)
SITE_LINK = re.compile(r"press|about|devlog|blog|news|story|faq|history", re.I)


def cmd_site(args):
    """The studio's own website, and its press kit.

    A press kit is written by the studio for journalists, and its History or
    Background section says where the game came from. The site is the
    `website` on the game's Steam page; from its home page this follows up to
    eight links on the same site whose address or text says press, about,
    devlog, blog, news, story, FAQ or history, and tries /presskit, /press and
    /press-kit when none says press. A studio site covers several games, so a
    sentence can be about a different one of theirs: read which.
    """
    devs = load_devs(args)

    def fetch(name):
        aid = (devs.get(name) or {}).get("aid")
        if not aid:
            return {"docs": [], "note": "no Steam page"}
        d = json.loads(get(f"https://store.steampowered.com/api/appdetails?l=english&filters=basic&appids={aid}"))[aid]
        site = ((d.get("data") or {}).get("website") or "").strip() if d.get("success") else ""
        host = urllib.parse.urlparse(site).netloc.lower()
        if not host or NOT_A_SITE.search(host):
            return {"docs": [], "note": "no website" if not host else f"website is {host}"}
        home = get(site)
        docs = [("studio site", site, page_text(home))]
        bare = host.removeprefix("www.")
        links = []
        for href, text in re.findall(r'<a\b[^>]*href="([^"#]+)"[^>]*>(.*?)</a>', home, re.S):
            u = urllib.parse.urljoin(site, html.unescape(href))
            if urllib.parse.urlparse(u).netloc.lower().removeprefix("www.") == bare \
                    and SITE_LINK.search(href + " " + clean(text)) and u not in links and u.rstrip("/") != site.rstrip("/"):
                links.append(u)
        if not any("press" in u.lower() for u in links):
            links += [urllib.parse.urljoin(site, p) for p in ("/presskit", "/press", "/press-kit")]
        for u in links[:8]:
            try:
                docs.append(("press kit" if "press" in u.lower() else "studio site", u, page_text(get(u))))
            except Exception:
                pass  # the guessed press-kit addresses mostly 404
        return {"docs": docs, "who": f"website {host}"}

    if not args.write_only:
        collect(args, "site", fetch, threads=4)
    write_triage(args, "site", "Studio websites and press kits — read every line",
                 "Written by the studio. A studio site covers several games: check which one each sentence is about.")


# ── new: research the games added since the last pass ─────────────────────

# Which games have been researched, and when. Checked in, unlike .influence_work/,
# because it has to outlive the container: it is how the next session knows
# which games on the sheet nobody has looked into yet. The games that were on
# the chart before it existed are recorded as "before 2026-10-07": the October
# degree passes (docs/influence-research.md) had covered them.
# The ledger every kind of research shares, {game: {kind: date}}; this script
# reads and writes the `connections` kind of it.
LEDGER = os.path.join(ROOT, "research", "ledger.json")
MEDIA_CACHE = os.path.join(ROOT, "tools", "influence_research_media.jsonl")
NEW_PASSES = ("steam", "itch", "site", "reddit", "bluesky", "media")
# A claim word in a sentence about the players or the patch, not the game's
# origins: "changes inspired by community feedback" heads every patch note some
# studios write, and buried the one line in Crab God's thirty that mattered.
NOT_ORIGINS = re.compile(r"feedback|patch notes?|influencers?|\bbugs?\b|\bfix(?:ed|es)?\b|expectations?|"
                         r"inspired? (?:by )?(?:you|our players|the community|players|people)|"
                         r"\w-inspired (?:design|lighting|sprites|theme)", re.I)


def load_ledger():
    """{game: date researched} for connections."""
    full = json.load(open(LEDGER, encoding="utf8")) if os.path.exists(LEDGER) else {}
    return {g: k["connections"] for g, k in full.items() if "connections" in k}


def unresearched(games):
    """Games on the sheet the ledger has no date for, in sheet order."""
    led = load_ledger()
    return [r[0] for r in games if r[0] not in led]


def _sub_args(args, **kw):
    """The Namespace one of the other passes expects, pointed at the new games."""
    base = dict(work=args.work, games="new", only=args.only, limit=0, write_only=False,
                max_degree=1, max_posts=40, max_pages=10, per_game=4)
    base.update(kw)
    return argparse.Namespace(**base)


def _apple_answers():
    """One podcast search, no retries: from the cloud container Apple answers 403."""
    try:
        get("https://itunes.apple.com/search?media=podcast&entity=podcastEpisode&limit=1&term=roguelike", timeout=20)
        return True
    except Exception:
        return False


def _jsonl(args, source):
    recs = {}
    path = wpath(args, f"{source}.jsonl")
    if os.path.exists(path):
        for line in open(path, encoding="utf8"):
            r = json.loads(line)
            recs[r["game"]] = r  # a rerun's line replaces the old one
    return recs


def cmd_new(args):
    """Research the games that are on the sheet but not in the ledger.

    Runs, over just those games: their Steam store text and developer
    announcements (`steam`), `itch`, `site`, `reddit`, `bluesky`, and the
    YouTube half of `media` (Apple Podcasts too when it answers), then writes
    --work/new_games.md: per game, every first-hand sentence that names a chart
    game the sheet doesn't connect it to, the influence claims that name NO
    chart game (where a roguelike missing from the chart turns up), same-studio
    games on the chart, the developer's other Steam games and which of them are
    roguelikes (`studio`: dev relations), other chart games' cached Steam text naming it, and the
    videos worth a listen. `media` also folds the new games into
    docs/influence-media.md and its cache into tools/, as a full `media` run does.

    What it can't do is the half that needs a person or a search engine: an
    interview search per game, and reading every line. Do that, put what holds
    up in research/connections.csv (never in the sheet), then
    `new --mark` to record the games as researched.
    """
    games, conns = load_sheet()
    names = {r[0] for r in games}
    if args.game:
        missing = [g for g in args.game if g not in names]
        if missing:
            sys.exit("not on the games sheet: " + ", ".join(missing))
    args.only = args.game or unresearched(games)
    if args.mark:
        import research
        today = time.strftime("%Y-%m-%d")
        research.mark(args.only, "connections")
        print(f"marked {len(args.only)} game(s) researched on {today}: " + ", ".join(args.only))
        return
    if not args.only:
        print("every game on the sheet is in the research ledger; nothing new to research")
        return
    print(f"{len(args.only)} game(s) to research: " + ", ".join(args.only), flush=True)
    skip = {x.strip() for x in args.skip.split(",") if x.strip()}
    failed = {}
    if not args.write_only:
        # Every game's developer: the same-studio check and the media filter
        # both read the whole catalog's, not just the new games'. Cached.
        print("\n== devs (every game, cached after the first run)", flush=True)
        cmd_devs(args)
        devs = load_devs(args)
        if "steam" not in skip:
            print("\n== steam store pages and announcements", flush=True)
            cache = wpath(args, "pages")
            os.makedirs(cache, exist_ok=True)
            for g in args.only:
                aid = (devs.get(g) or {}).get("aid")
                print("%-45s %s" % (g[:45], f"{len(steam_pages(aid, cache))} page(s)" if aid else "no Steam page"),
                      flush=True)
        if "studio" not in skip:
            print("\n== studio (the developer's other games: dev relations)", flush=True)
            try:
                cmd_studio(args)
            except (Exception, SystemExit) as e:
                failed["studio"] = str(e)[:200]
                print(f"studio stopped: {failed['studio']}", flush=True)
        passes = {"itch": (cmd_itch, {}), "site": (cmd_site, {}), "reddit": (cmd_reddit, {"delay": 2.0}),
                  "bluesky": (cmd_bluesky, {"delay": 0.3})}
        for name, (fn, kw) in passes.items():
            if name in skip:
                continue
            print(f"\n== {name}", flush=True)
            try:
                fn(_sub_args(args, **kw))
            except (Exception, SystemExit) as e:  # one source refusing must not stop the rest
                failed[name] = str(e)[:200]
                print(f"{name} stopped: {failed[name]}", flush=True)
        if "media" not in skip:
            print("\n== media (YouTube%s)" % ("" if _apple_answers() else "; Apple Podcasts refuses this machine"),
                  flush=True)
            # The cache is checked in (the doc is rewritten from all of it), so
            # seed the work copy from it and hand the result back.
            work = wpath(args, "media.jsonl")
            if not os.path.exists(work) and os.path.exists(MEDIA_CACHE):
                open(work, "w", encoding="utf8").write(open(MEDIA_CACHE, encoding="utf8").read())
            try:
                cmd_media(_sub_args(args, delay=3.5, no_podcasts=not _apple_answers()))
                open(MEDIA_CACHE, "w", encoding="utf8").write(open(work, encoding="utf8").read())
            except (Exception, SystemExit) as e:
                failed["media"] = str(e)[:200]
                print(f"media stopped: {failed['media']}", flush=True)
    write_new_report(args, games, conns, failed)


def write_new_report(args, games, conns, failed):
    have = connected(conns)
    year = {r[0]: r[1] for r in games}
    pats = name_patterns([r[0] for r in games], load_titles(args))
    dpath = wpath(args, "devs.json")
    devs = json.load(open(dpath)) if os.path.exists(dpath) else {}
    cache = wpath(args, "pages")
    sources = {s: _jsonl(args, s) for s in ("itch", "site", "reddit", "bluesky")}
    media = _jsonl(args, "media")
    spath = wpath(args, "studio.json")
    studio = json.load(open(spath)) if os.path.exists(spath) else {}
    norm = lambda s: re.sub(r"\b(inc|llc|ltd|games|studios?|co|gmbh|entertainment|interactive)\b",
                            "", re.sub(r"[^a-z0-9 ]", "", s.lower())).strip()
    # Other chart games' Steam text, where `steam` has cached it: an older game's
    # developer announcing a sequel or a friend's game names the new one there.
    others = []
    if os.path.isdir(cache):
        by_aid = {str(v.get("aid")): n for n, v in devs.items() if v.get("aid")}
        for fn in os.listdir(cache):
            n = by_aid.get(fn[:-5])
            if n and n not in args.only:
                others.append((n, json.load(open(os.path.join(cache, fn)))))
    lines = ["# New games — research report", "",
             f"Written by `influence_research.py new` on {time.strftime('%Y-%m-%d')} for {len(args.only)} game(s). "
             "Nothing here is a source until a person has read it: check who wrote each page, then put what holds "
             "up in research/connections.csv (docs/research.md) and run `new --mark`.", ""]
    if failed:
        lines += ["**Passes that stopped:** " + "; ".join(f"{k}: {v}" for k, v in failed.items()), ""]
    for g in args.only:
        v = devs.get(g) or {}
        rows = [f"{a} → {b}" for a, b, *_ in conns if g in (a, b)]
        lines += [f"## {g} ({year.get(g) or '?'})", "",
                  "- Steam: " + (f"https://store.steampowered.com/app/{v['aid']}/ — developer "
                                 f"{', '.join(v.get('devs') or []) or 'unknown'}" if v.get("aid") else "no page found"),
                  "- On the sheet: " + ("; ".join(rows) if rows else "**no connections**")]
        docs = []
        if v.get("aid") and os.path.exists(os.path.join(cache, f"{v['aid']}.json")):
            docs += [(k, u, t) for k, u, t in json.load(open(os.path.join(cache, f"{v['aid']}.json")))]
        for s, recs in sources.items():
            r = recs.get(g) or {}
            if r.get("who"):
                lines.append(f"- {s}: {r['who']}")
            docs += [tuple(d) for d in r.get("docs", [])]
        hits, seen = [], set()
        for other, kind, url, sent in scan_docs(docs, pats, g, have):
            if (other, sent[:80]) not in seen:
                seen.add((other, sent[:80]))
                hits.append(f"- **{other}** ({year.get(other)}) [{kind}] {url}\n  {sent}")
        lines += ["", f"**Names a chart game it isn't connected to ({len(hits)}):**", ""] + (hits or ["- none"])
        # First-hand claims naming nothing on the chart: a roguelike the chart
        # lacks (rule 3), or an influence from outside the genre.
        bare, seen = [], set()
        for kind, url, text in docs:
            if not (kind.startswith(("store", "news", "itch", "press", "studio"))):
                continue  # Reddit and Bluesky lines may be anyone's
            for sent in sentences(text):
                if len(sent) < 700 and CLAIM.search(sent) and not NOISE.search(sent) \
                        and not NOT_ORIGINS.search(sent) and not named_in(sent, pats, g) and sent[:80] not in seen:
                    seen.add(sent[:80])
                    bare.append(f"- [{kind}] {url}\n  {sent.strip()[:400]}")
        lines += ["", f"**Influence claims naming no chart game — look for roguelikes the chart lacks ({len(bare)}):**",
                  ""] + (bare[:15] or ["- none"])
        mine = {norm(d) for d in v.get("devs") or [] if norm(d)}
        same = sorted(n for n, w in devs.items() if n != g and mine & {norm(d) for d in w.get("devs") or []})
        lines += ["", "**Same studio on the chart:** " + (", ".join(
            f"{n} ({year.get(n)})" + (" — connected" if (n, g) in have or (g, n) in have else "")
            for n in same) or "none")]
        # THE DEVELOPER'S OTHER GAMES (dev relation, the owner's call 14 Oct 2026):
        # every game under the same developer on Steam, roguelike or not, and what
        # each one asks for. The chart's own same-studio match above only sees the
        # chart; this sees the roguelikes the chart lacks too.
        sdev = studio.get(g)
        if sdev is None:
            lines += ["", "**The developer's other games:** not looked up (run `studio`)"]
        else:
            dl = []
            for r in sdev:
                n = r["name"]
                if r["on_chart"]:
                    todo = "connected" if (n, g) in have or (g, n) in have else \
                        "on the chart, not connected: a `to review` row, Dev/Series `yes`"
                elif r["roguelike"]:
                    todo = "a roguelike the chart lacks (%s): a `lead` row" % ", ".join(r["tags"])
                else:
                    todo = "not a roguelike: nothing"
                dl.append(f"- **{n}** (https://store.steampowered.com/app/{r['aid']}/, {r['dev']}) — {todo}")
            lines += ["", f"**The developer's other games ({len(sdev)}) — dev relations:**", ""] + (dl or ["- none on Steam"])
        own_pat = [(g, p) for n, p in pats if n == g]
        back = []
        for n, odocs in others:
            for kind, url, text in odocs:
                for sent in sentences(text):
                    if len(sent) < 600 and any(p.search(sent) for _, p in own_pat) and not NOISE.search(sent) \
                            and (n, g) not in have and (g, n) not in have:
                        back.append(f"- **{n}** [{kind}] {url}\n  {sent.strip()[:400]}")
        if others:
            lines += ["", f"**Other chart games' Steam text naming it ({len(back)}):**", ""] + (back[:10] or ["- none"])
        r = media.get(g)
        if r:
            vids, pods = _filtered(r, g, _studio(devs, g), 4)
            lines += ["", "**Videos and podcasts to listen to:**", ""] + (
                [_media_line("video", h) for h in vids] + [_media_line("podcast", h) for h in pods] or ["- none found"])
        q = urllib.parse.quote
        lines += ["", "**By hand:** search the web for "
                  + ", ".join(f"[{t}](https://duckduckgo.com/?q={q(t)})" for t in
                              (f'"{g}" inspired by', f'"{g}" developer interview', f'"{g}" devlog'))
                  + "; search X for "
                  + ", ".join(f"[{t}](https://duckduckgo.com/?q={q(t)})" for t in x_searches(g))
                  + "; read the Steam page's \"About\" and the developer's replies in its forum.", ""]
    path = wpath(args, "new_games.md")
    open(path, "w", encoding="utf8").write("\n".join(lines))
    print(f"\nwrote {path}")


# ── Roguelike Radio ─────────────────────────────────────────────────────────

RADIO_FEED = "https://www.roguelikeradio.com/feeds/posts/default?alt=json&max-results=150&start-index={}"
RADIO_SECTION = "## 3. Roguelike Radio"


def _doc_section(text, heading):
    """The block from `heading` to the next `## ` heading, or ""."""
    i = text.find("\n" + heading)
    if i < 0:
        return ""
    j = text.find("\n## ", i + 1)
    return text[i + 1:j if j > 0 else len(text)].rstrip() + "\n"


def cmd_radio(args):
    """Roguelike Radio episodes that name a chart game, as section 3 of
    `docs/influence-media.md`.

    Roguelike Radio has interviewed roguelike developers since 2012, often one
    game an episode with its developer as the guest, which is exactly where a
    developer says what they took from what. The whole archive is one feed
    (about 180 episodes, two requests). An episode is listed under every chart
    game its title or show notes name, fewest connections first. The show
    notes are the hosts' summary, not a source: the developer has to say it in
    the episode. `media` keeps this section when it rewrites the doc, and
    ticks are kept by URL, the same as the rest of the doc.
    """
    entries, start = [], 1
    while True:
        feed = json.loads(get(RADIO_FEED.format(start)))["feed"]
        page = feed.get("entry", [])
        entries += page
        if len(page) < 150:
            break
        start += 150
    games, conns = load_sheet()
    deg = {}
    for r in conns:
        deg[r[0]] = deg.get(r[0], 0) + 1
        deg[r[1]] = deg.get(r[1], 0) + 1
    pats = name_patterns([r[0] for r in games], load_titles(args))
    by_game = {}
    for e in entries:
        title = e["title"]["$t"]
        notes = re.sub(r"Read more\s*»", "", clean(e.get("content", {}).get("$t", "")))
        url = next((l["href"] for l in e["link"] if l["rel"] == "alternate"), "")
        in_title = set(named_in(title, pats, ""))
        for g in named_in(title + " . " + notes, pats, ""):
            by_game.setdefault(g, []).append({
                "url": url, "title": title, "by": "Roguelike Radio", "length": "",
                "when": e.get("published", {}).get("$t", "")[:10],
                "why": ["in the title" if g in in_title else "in the show notes"],
                "first": g in in_title})
    old = open(MEDIA, encoding="utf8").read() if os.path.exists(MEDIA) else ""
    heard = set(re.findall(r"^- \[x\] \w+ \[.*?\]\((\S+?)\)", old, re.M))
    lines = [RADIO_SECTION, "",
             "Episodes of [Roguelike Radio](https://www.roguelikeradio.com) whose title or show notes name a "
             "game on the chart, from `python3 tools/influence_research.py radio`. The show often has the "
             "game's developer as the guest. The notes are the hosts' words; listen for the developer naming "
             "an influence. Games with the fewest connections come first.", ""]
    for g in sorted(by_game, key=lambda n: (deg.get(n, 0), n.lower())):
        eps = sorted(by_game[g], key=lambda h: (not h["first"], h["when"]))
        lines += ["### %s — %d connection%s" % (g, deg.get(g, 0), "" if deg.get(g, 0) == 1 else "s"), ""]
        lines += [_media_line("podcast", h, heard) for h in eps] + [""]
    section = "\n".join(lines).rstrip() + "\n"
    if _doc_section(old, RADIO_SECTION):
        new = old.replace(_doc_section(old, RADIO_SECTION), section)
    else:
        new = old.rstrip() + "\n\n" + section
    open(MEDIA, "w", encoding="utf8").write(new)
    print(f"{len(entries)} episodes, {len(by_game)} chart games named -> {os.path.relpath(MEDIA, ROOT)} section 3")


# ── status ──────────────────────────────────────────────────────────────────


def cmd_retest(args):
    """The hand search, a batch at a time: which games still need one this round.

    The scans read every game in one go; a web search per game can't, so the
    games it has reached are kept in `research/retest.json` (game -> date and
    what came of it) and this prints the next ones. Owned games come first, then
    the ones that influenced the most others: a game people followed is a game
    whose developer got interviewed. Every `look at it` row was searched in
    October 2026, so a missing source is flagged here but doesn't set the order.
    """
    import research
    done = research.load_json(RETEST, {})
    games = research.catalog()
    if args.mark:
        unknown = [g for g in args.mark if g not in games]
        if unknown:
            sys.exit(f"not a game on the sheet: {', '.join(unknown)}")
        for g in args.mark:
            done[g] = research.TODAY + (f": {args.note}" if args.note else "")
        research.save_json(RETEST, done)
    todo = [g for g in games if g not in done]
    print(f"{len(games) - len(todo)} of {len(games)} games searched by hand this round, {len(todo)} to go")
    if args.mark:
        return
    into, out = {}, {}
    for r in load_sheet()[1]:
        into.setdefault(str(r[1]).lower(), []).append(r)
        out[str(r[0]).lower()] = out.get(str(r[0]).lower(), 0) + 1
    # A row whose proof is a file in the folder, or whose better source is already
    # written up for the owner, needs nothing more from a search.
    proofs = {os.path.splitext(f)[0] for f in os.listdir(os.path.join(ROOT, "images2.0", "proof"))}
    noted = {(r["Influencer"].lower(), r["Influencee"].lower()) for r in research.read_rows("connections")
             if r["Status"] == "source check" and r["Source"]}
    weak = {g: [r for r in into.get(g.lower(), []) if weak_source(r) and str(r[5] or "") not in proofs
                and (str(r[0]).lower(), g.lower()) not in noted] for g in todo}
    todo.sort(key=lambda g: (not games[g]["owned"], -out.get(g.lower(), 0), len(into.get(g.lower(), [])), g.lower()))
    for g in todo[:args.n]:
        print(f"\n{g} ({games[g]['year']}{', owned' if games[g]['owned'] else ''})")
        for r in into.get(g.lower(), []):
            print(f"  <- {r[0]}: {'Dev/Series' if r[3] else r[4] or 'no source'}"
                  + ("   ** needs a better source" if r in weak[g] else ""))


def weak_source(row):
    """A `connections` row with no first-hand source written down: a placeholder,
    nothing, or a wiki. A Dev/Series row needs none."""
    src = str(row[4] or "").strip().lower()
    return not row[3] and (src in ("", "look at it", "check folder") or "wikipedia.org" in src or "roguebasin" in src)


def cmd_status(args):
    """Which candidates in `research/connections.csv` are in the sheet now.

    The owner adds approved rows to `connections` by hand, so the candidate list
    falls behind the sheet. A `to review` row whose pair is a row now is
    reported, and with --tick moved to `on sheet` (and the workbook rebuilt) —
    which `research.py build` also does on every run. A row waiting for a game
    the sheet now has goes back to `to review`.
    """
    import research
    games = research.catalog()
    rows = research.read_rows("connections")
    moved = research.refresh_status("connections", rows, pairs=research.connection_pairs(), names=set(games),
                                    verbose=True)
    open_rows = [r for r in rows if r["Status"] == "to review"]
    unknown = [r for r in open_rows if r["Influencer"] not in games or r["Influencee"] not in games]
    for r in unknown:
        print("name?  %s → %s: not spelled as the sheet spells it" % (r["Influencer"], r["Influencee"]))
    print("%d row(s) moved; %d still to review, %d naming a game the sheet spells differently, %d waiting "
          "for a game row" % (len(moved), len(open_rows), len(unknown),
                              sum(r["Status"] == "waiting for game row" for r in rows)))
    if args.tick and moved:
        research.write_rows("connections", rows)
        research.build()
        print("wrote research/connections.csv and rebuilt tools/Research.xlsx")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--work", default=os.path.join(ROOT, ".influence_work"))
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("targets")
    sub.add_parser("devs")
    sub.add_parser("samedev")
    sp = sub.add_parser("studio")
    sp.add_argument("game", nargs="*", help="games to look up (default: the unresearched ones)")
    sub.add_parser("steam")
    sub.add_parser("xsources")
    sub.add_parser("wanted").add_argument("file", help="text file, one game name per line")
    sub.add_parser("cues").add_argument("--games", choices=["leaves", "all"], default="leaves")
    mp = sub.add_parser("media")
    mp.add_argument("--max-degree", type=int, default=1, help="search games with this many connections or fewer")
    mp.add_argument("--per-game", type=int, default=4, help="results kept per game, each of videos and podcasts")
    mp.add_argument("--delay", type=float, default=3.5, help="seconds between Apple Podcasts searches")
    mp.add_argument("--write-only", action="store_true", help="rewrite the doc from the cache, no searching")
    mp.add_argument("--limit", type=int, default=0, help="stop after this many games (0 = all)")
    mp.add_argument("--no-podcasts", action="store_true",
                    help="YouTube only (Apple Podcasts refuses the cloud container); the rows are redone later")
    np_ = sub.add_parser("new")
    np_.add_argument("--game", action="append", help="research this game whatever the ledger says (repeat for more)")
    np_.add_argument("--mark", action="store_true",
                     help="record the games as researched in research/ledger.json, after their "
                          "findings are rows in research/connections.csv")
    np_.add_argument("--skip", default="", help="comma-separated passes to leave out: "
                                                "steam,studio,itch,site,reddit,bluesky,media")
    np_.add_argument("--write-only", action="store_true", help="rewrite new_games.md from the caches, no fetching")
    sub.add_parser("status").add_argument("--tick", action="store_true",
                                          help="tick the candidate lines that are in the sheet now")
    rp = sub.add_parser("retest")
    rp.add_argument("-n", type=int, default=20, help="how many games to list")
    rp.add_argument("--mark", nargs="+", metavar="GAME", help="these games have been searched")
    rp.add_argument("--note", default="", help="with --mark: what came of it")
    sub.add_parser("titles")
    sub.add_parser("radio")
    tp = sub.add_parser("transcripts")
    tp.add_argument("--cookies-from-browser", default=None,
                    help="firefox, chrome, edge, safari…: the browser you are signed in to YouTube with")
    tp.add_argument("--podcasts", action="store_true", help="also transcribe podcast episodes (needs faster-whisper)")
    tp.add_argument("--model", default="small", help="faster-whisper model for podcasts (tiny, base, small, medium)")
    tp.add_argument("--sections", default="123", help="which sections of docs/influence-media.md to read")
    tp.add_argument("--game", action="append", help="only this game's lines (repeat for more)")
    tp.add_argument("--include-heard", action="store_true", help="read ticked lines too")
    tp.add_argument("--delay", type=float, default=2.0, help="seconds between videos")
    tp.add_argument("--limit", type=int, default=0, help="stop after this many (0 = all)")
    tp.add_argument("--write-only", action="store_true", help="rewrite transcripts.md from the cache")
    for name, delay in (("itch", 0.0), ("kickstarter", 3.0), ("reddit", 2.0), ("site", 0.0),
                        ("bluesky", 0.3), ("substack", 1.0), ("patreon", 1.0)):
        sp = sub.add_parser(name)
        sp.add_argument("--games", choices=["few", "targets", "all", "new"], default="few",
                        help="few = one connection or none (the default); targets = no influences; "
                             "new = not in the research ledger yet")
        sp.add_argument("--max-degree", type=int, default=1,
                        help="with --games few: games with this many connections or fewer")
        sp.add_argument("--delay", type=float, default=delay, help="seconds between requests")
        sp.add_argument("--limit", type=int, default=0, help="stop after this many games (0 = all)")
        sp.add_argument("--write-only", action="store_true", help="rewrite the triage from the cache, no fetching")
    sub.choices["itch"].add_argument("--max-posts", type=int, default=40, help="devlog posts read per game")
    for name in ("bluesky", "patreon"):
        sub.choices[name].add_argument("--max-pages", type=int, default=10,
                                       help="pages of an account's posts read (100 a page on Bluesky, 50 on Patreon)")
    for name in ("lang", "forums", "devcheck"):
        sp = sub.add_parser(name)
        sp.add_argument("--games", choices=["targets", "all"], default="targets")
        sp.add_argument("--delay", type=float, default=15.0)
    sub.choices["lang"].add_argument("--forums", action="store_true",
                                     help="also read each game's forum index for language subforums")
    args = ap.parse_args()
    {"targets": cmd_targets, "devs": cmd_devs, "samedev": cmd_samedev, "studio": cmd_studio, "steam": cmd_steam,
     "lang": cmd_lang, "forums": cmd_forums, "devcheck": cmd_devcheck, "xsources": cmd_xsources, "status": cmd_status,
     "retest": cmd_retest,
     "cues": cmd_cues, "wanted": cmd_wanted, "media": cmd_media, "titles": cmd_titles,
     "itch": cmd_itch, "kickstarter": cmd_kickstarter, "reddit": cmd_reddit, "site": cmd_site,
     "radio": cmd_radio, "bluesky": cmd_bluesky, "substack": cmd_substack, "patreon": cmd_patreon,
     "transcripts": cmd_transcripts, "new": cmd_new}[args.cmd](args)


if __name__ == "__main__":
    main()
