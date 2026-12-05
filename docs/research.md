# Research — every game, for everything it could give this one

The project is a graph of real games, and each of them has more to give than its
place on the map: who it influenced, what it is about, and the monsters, items,
events, heroes, statuses and places this game can borrow. Research is how that
gets found. It is organised as **ten kinds**, one system, one entry point
(`tools/research.py`), one review workbook (`tools/Research.xlsx`) and one ledger.

| kind | the question asked of a game | rows land on | how it is researched |
|---|---|---|---|
| connections | which chart games influenced it, in its developer's words | `connections` | `tools/influence_research.py`, then by hand: **[influence-research.md](influence-research.md)** |
| tags | which of the sheet's themes it carries | `games` (Tags) | `tools/tag_research.py`, from Steam; nothing by hand |
| goals | which enemies and bosses would carry a good goal | `enemies`, `bosses` (and `goals`) | its wiki, by hand: §6.1, and **[goal-enemy-candidates.md](goal-enemy-candidates.md)** |
| loot | which items could become loot, and of which kind, **always including its weapons and any evolutions** | `items`, `trinkets`, `cards`, `weapons`, `evolutions`, `bags`, `wands`, `potions`, `scrolls` | its wiki, by hand: §6.2 |
| events | which events or encounters could become an event | `events` | its wiki, by hand: §6.3 |
| characters | which playable characters could become a character | `characters` | its wiki, by hand: §6.4 |
| statuses | which status effects and curses could become one here | `statuses`, `curses` | its wiki, by hand: §6.5 |
| locations | which places or map objects could become a location or object | `locations`, `objects` | its wiki, by hand: §6.6 |
| location effects | what a location could DO, from this game's own content — not from any one source game | `locations` (Description, Effect) | by hand from the project, not a wiki: §6.7 |
| icons | which of its own pictures (a heart, a coin, a key…) could be worn as an icon here | `images2.0/icons/<Kind>/` — an art folder, not a sheet | **when the owner asks**, with `tools/icon_research.py`: §6.8 |
| win rates | what share of its Steam players have ever won it, and the page that says so | `games` (Win %, Win Proof, Win Note) — **written by the script**, as the owner asked | `tools/win_rate_research.py`, from Steam's achievement figures, plus the researched wins in `research/win_achievements.csv`: §6.9 |

**The rule that does not change:** nothing goes into `tools/Roguelikes.xlsx`
until the owner has said `yes` to it. (Win rates are the one exception, and the
owner made it: they asked for the figures on the games sheet, §6.9.) `Research.xlsx` is a **brainstorming
sheet**: research produces candidates, and the owner decides which become
content and copies them across by hand.

---

## 1. Where things are

| path | what | checked in |
|---|---|---|
| `research/<kind>.csv` | the candidates, one file per kind. **The source of truth.** | yes |
| `research/ledger.json` | `{game: {kind: "date[: note]"}}`: what has been researched | yes |
| `research/wikis.json` | each game's wiki, how sure the match is, and how much it documents per kind | yes |
| `research/.gdignore` | keeps Godot from importing the CSVs as translation tables | yes |
| `tools/Research.xlsx` | where the owner reviews: a sheet per kind, built from the CSVs | yes |
| `docs/new-roguelikes.md` | Steam roguelikes with 100+ reviews that are not on the chart, whose own pages name a chart game (Oct 2026), for the owner to pick from | yes |
| `.research_work/` | cached wiki reads and per-game briefs | no |
| `.influence_work/` | the influence scans' and tag research's caches | no |

`Research.xlsx` sheets: `about` (how to review), `status` (coverage and what is
next), one per candidate kind, then `tag suggestions` / `new tag ideas` /
`vocabulary` / `tags about` from the tag research. A hidden `_built` sheet and a
hidden `_base` column are how `sync` tells the owner's edits apart (§3).

## 2. The columns

Every candidate kind uses **the target sheet's own columns**, so a ticked row
copies across as it is, then the same idea and staging columns:

| column | holds |
|---|---|
| `What it is there` | the thing in its own game, in a sentence: what it does, where it shows up |
| `Why it fits` | the case for the row: how it would play here, and what gap it fills |
| `Builds on` | the system of THIS game it plugs into: `Fire tile`, `coin trinkets`, `add_goal event`, `Stun`, `Undying ability`, `vampire tag`… |
| `Needs` | blank if it rides what the game can already do; otherwise `new: ` and the mechanic it would take (`new: a Poison tile`, `new: keys open locked paths`) |
| `Clones` | the ideas this row beat: other candidates, from any game, whose mechanic or goal overlaps it, as `Name (Game): how it differs`, split by `; ` (so no `;` inside one) (§6, rule 3). `check` holds each to that shape and to a real game |
| `Source` | the exact page it came from (a wiki article, a store page) |
| `Confidence` | `ok`, or `check` when it was written from a summary or a detail could not be confirmed (`?` in the goal file means the same) |
| `Status` | where the row stands: `to review`, `waiting for game row`, `lead`, `source check`, `not an influence`, `nothing found`, `on sheet` |
| `Owner`, `Owner Notes` | the owner's: `yes` / `no`, and anything they want to say |
| `ID` | a stable key, assigned by `build`. Never edit it |

`Effect` cells are left blank on purpose: the owner writes the mechanics.

Kinds that land on several sheets carry a `Sheet` column naming which one
(`loot`, `statuses`, `locations`, `goals`). `loot` spans eight sheets with
different columns, so it keeps the ones they share and puts a single sheet's
own fields in `Extra` as `key=value; key=value` (a wand's `Charges=3`, a
weapon's `Aim=front; Area=3x1; Type=Melee; Goal=…; Charge=3`, an evolution's
`Requirement 1=…; Requirement 2=…; Outcome=Consume All`). `check` refuses a
weapon or evolution row missing one of its keys.

`connections` keeps its old doc's lines whole: `Text` is the line as it was
written (quote, attribution and all), `Heading` the section it sat under, and
one row per pair the line proposes, so a three-game quote can be ticked pair by
pair.

## 3. The review loop

1. A session writes rows into `research/<kind>.csv`, runs `research.py check`
   and `research.py build`, and commits the CSV with the rebuilt workbook.
2. The owner opens `tools/Research.xlsx`, writes `yes` or `no` in the yellow
   `Owner` column, and may correct any other cell too (a goal's wording, a
   rarity). They upload the workbook back to the same path.
3. The next session runs **`python3 tools/research.py sync`** before anything
   else. It brings the owner's edits into the CSVs and rebuilds.

`sync` works row by row through a hidden `_base` column: the hash of each row as
it was last built. If only the owner changed a row, their version wins. If only
the CSV changed (a session edited it since the build), the CSV wins. If both
did, the owner's `Owner` and `Owner Notes` are taken, the CSV's other cells are
kept, and the clash is printed with both versions so a person settles it. A row
the owner adds without an `ID` becomes a new candidate. A row they delete is
reported and kept: the way to turn one down is `no`, so the idea isn't proposed
again.

A `yes` row waits in the workbook until the owner copies it into
`Roguelikes.xlsx` by hand. From then on, `build` sees it there and sets its
Status to `on sheet` by itself, for every kind (for connections, when the pair
is a row). Nothing pastes automatically.

**The check runs on its own after every upload.** `import-games-godot.py`, which
runs whenever the owner's workbook arrives, ends with `research.py sync`. That
means sync (taking any ticks waiting in `Research.xlsx`) and then build, so
connections the owner has added are ticked off without anyone asking. Things it
must not decide alone are listed instead, in the `status` sheet under **Needs a
look**, in `build`'s output and as notes from `check` (which CI runs): a pair
added the other way round, and a pair on the sheet whose row says `not an
influence`, `nothing found` or `lead`. For the other kinds, a candidate whose
name is on its target sheet from a different game is flagged the same way. (`tools/_candidates_to_sheet.py` can
paste `yes` goal rows if the owner ever asks, but it has a known gap: see its
docstring.)

## 4. Commands

```bash
python3 tools/research.py sync                # FIRST, if the owner has uploaded Research.xlsx
python3 tools/research.py status              # coverage per kind; -v also lists what is next
python3 tools/research.py next loot -n 5      # the next games for a kind
python3 tools/research.py wikis               # find wikis for games not looked for yet
python3 tools/research.py wikis "Some Game"   # look again for one (after renaming it, say)
python3 tools/research.py brief "Hades"       # a game's dossier -> .research_work/briefs/hades.md
python3 tools/research.py page "Hades" "Charon" "Megaera"           # pages as plain text
python3 tools/research.py page "Hades" --category "Boons" --chars 400   # a whole category, briefly
python3 tools/research.py mark loot "Hades" --note "9 rows"         # after writing a game's rows
python3 tools/research.py check               # CI runs this
python3 tools/check_goal_candidates.py         # CI runs this too: goal tiers are 1-Low/2-Medium/3-High/4-Insane, unsure is `?`
python3 tools/research.py build               # CSVs -> Research.xlsx
python3 tools/research.py new                 # every kind, for games just added (§7)
```

`brief` puts everything about one game in one file: its row on the games
sheet, what it already gives the game (every sheet), what is already a
candidate, and for each kind the wiki's list articles and categories with
every page title in them. Read it first. Then read the pages with `page`, which
fetches 50 at a time and keeps an infobox's `key: value` lines (where a wiki
keeps a monster's health or an item's effect).

## 5. Which games, in what order

The owner chose **owned games first, best-documented first**. `next <kind>`
applies that: games not yet in the ledger for that kind, owned before not
owned, then by how many pages the game's wiki keeps in that kind's categories
(plus a little per list article), then the oldest. `--unowned` widens it to the
whole chart once the owned games are done.

Research **by game, not by kind**. One game's wiki answers all six wiki kinds,
so a session takes a game, reads its brief once, writes its rows for every kind
it has something for, and marks each kind:

```bash
python3 tools/research.py mark goals  "Hades" --note "6 rows"
python3 tools/research.py mark loot   "Hades" --note "11 rows"
python3 tools/research.py mark events "Hades" --note "nothing usable: its encounters are fights"
```

A kind with nothing is still marked, with a note saying why, so it is not
searched again. The ledger is the only record of "searched, nothing found" for
the wiki kinds: it is cheap, which is the point.

A ledger entry that starts `redo:` is on the record but **not done**: `next`
offers the game again and `status` doesn't count it. The 80 games of the old
goal passes are marked that way for `goals`, because their 307 rows were
written from search summaries while the wikis were unreachable. The owner chose
**check, fix, then add** for them: read each existing row against the wiki,
correct a wrong name or fact in place, mark a row `check` (in `Confidence`) when
the creature can't be found, then add what the old pass missed. Nothing old is
deleted. The brief lists each of the game's goal rows in full for this.

## 6. Writing a candidate

**Read the inventory before the first game of a session:**
`python3 tools/research.py inventory` (also written to
`.research_work/inventory.md`). It lists everything the game already has, by
system: every enemy, relic, piece of loot, status, curse, ability, tile, unit,
object, event, location, character and evolution; the enemy tags and loot tags
with their counts; the effect language in use; where the content comes from;
and the thin areas. Every decision below is made against it. A brief marks
every wiki title the game already has (or that is a candidate already, from any
game) as `[HAVE: …]`.

### What a candidate has to pass

The owner's choices (October 2026) are written into these, in this order:

1. **Recognisable.** A real thing from that game, under its own name and with
   its own flavour, so a fan of the game knows it. The mechanics are
   translated; the identity is not. (The live Slay the Spire events are the
   model: their prompts are the game's.)
2. **It works on top of any game.** This game is played on top of other games:
   the run is a map of real games, a "fight" is going off and playing one, and
   everything reads back through goals, chests, health, gold, shields, the
   board and the verbs (Bash, Dash, Push, Transmute, Scramble). A goal has to be
   possible in whatever game of that Type the player picked, not only in its
   source game.
3. **Not a duplicate.** Nothing the inventory already has, from any game. When
   the same thing exists in several games (a healing potion, a mimic), there is
   **one row, from the game that made it most famous**, with the other games
   named in `What it is there`.
   **When two candidates overlap** (the same goal, or a mechanic that plays the
   same, even with different names and from different games), **keep the more
   interesting one as the row and put the other in its `Clones` column**
   (owner's rule, October 2026): `Name (Game): how it differs`, so the idea is
   on record and the owner can still swap them. "More interesting" means a
   stronger identity, a goal more games can host, or a better fit for a gap.
   If the existing row already has the owner's `yes` or `no`, it stays the row
   whatever the comparison says, and the new idea goes in its `Clones`. If the
   new idea wins over a row the owner hasn't decided, the new idea becomes the
   row, and the old row's name, game and difference move into its `Clones`.
   An idea that repeats *live* content has no row to sit on: leave it out and
   say so in the ledger note, as before. Rows written before this rule (the
   first seven batches) keep their ledger notes and haven't been folded in
   yet. Compare by meaning, not wording: the batch-seven repeats ("Destroy an
   egg before it hatches" twice, a half-price voucher twice) shared few words.
4. **Fills a gap or plugs in.** Prefer what fills a thin area (the inventory's
   list) or joins an existing family (the coin trinkets, the food trinkets, the
   whetstone-to-weapon evolutions, the Fire and Web tiles, the arcade objects, a
   thin enemy tag). Say which in `Builds on`.
5. **New mechanics are allowed, and flagged.** Most rows ride what exists. A
   strong idea that needs something the game can't do yet is still a candidate,
   with `Needs` saying what (`new: …`). The owner reads that column to tell a
   cheap idea from an expensive one.
6. **Effect is left blank.** Describe the intent in `Description` (or `Result
   N` for events) in the sheet's voice ("Gain +1 Shield…"). The mechanic is the
   owner's.
7. **`File` / `Image` is the PascalCase of the Name**, where its art will hang.

### How many

**The best few per kind**, up to about three, **and more for a large game**:
one whose wiki documents hundreds of monsters or items (the brief's category
sizes say so) can give six to ten in a kind. Fewer is fine. "Nothing usable" is
an answer, and is marked in the ledger like any other.

### Where a row comes from

**The wiki first** (`brief`, `page`). Where there is no wiki, or it lacks the
thing: the Steam page, the game's manual, or a guide, cited in `Source`. A row
written from memory of the game, with no page to point at, is allowed but is
`Confidence: check` and says so in `Why it fits`.

### What to look for, kind by kind

| kind | look for | where it plugs in |
|---|---|---|
| goals | creatures whose behaviour translates into something a player does in any game ("make an enemy flee"); bodies for thin enemy tags; Traditional and Deckbuilder bodies (the thinnest types) | enemy tags, abilities, the goal types |
| loot | items that join a family (coins, food, whetstone/weapon, bombs, tarot); wands, scrolls and potions from roguelikes other than Rogue and NetHack; bags; anything that grants or spends **keys**; **a card game's own cards** (§6.2) | the pack, its neighbours and charges; the identify gamble |
| events | the game's own decision screens: shrines, altars, gambles, strangers, offers with a price. Not from Slay the Spire unless exceptional (13 of 16 live events are) | `add_goal`, chests, curses, gold, loot |
| characters | its starting classes or heroes: a stat spread and a level-up goal that say who they are | the verbs and stats |
| statuses | effects that rewrite a goal (Terrified, Lovesick) or change a body on the board; conditions to avoid, for curses | statuses' goal modes, curses' `spawn_enemy` |
| locations | themed areas, written as what they DO to the run and the board (no goal: [locations-design.md](locations-design.md)); machines and features you stand at (fountains, altars, slot machines, forges); shopkeepers for the planned named shops | a location's arrive / while / action effects and its tag lean, objects' choices, `ShopPanel2`'s `shopkeeper` |
| board | hazards and placed things for the battlefield (acid, oil, ice, spikes, a turret): `research/locations.csv` with `Sheet` `tiles` or `units`. A wand or item that LAYS one is loot, and names the tile in `Needs` | the Fire and Web tiles, the Landmine unit |

### 6.1 goals → `research/goals.csv`

The rules are in [goal-enemy-candidates.md](goal-enemy-candidates.md) ("How a
row is judged") and `tools/check_goal_candidates.py` enforces the mechanical
ones. In short: **it must be a creature**; **the goal is attempted in whatever
game of that Type the player picked**, so it has to make sense there, not only
in its source game; bosses are the tier-change slot (about two per game, never
over three); Health `1`; Damage `1/2/3/4` by tier (`3/5/7/9` for bosses);
`Ability` is `N/A` (abilities are their own pass). `Ticked` is blank (`any
time`) or `game beaten`; `Count` is blank or 2+, enemies only. Every goal is
authored in the `goals` sheet once a row is pasted (CLAUDE.md).

**Weapons have goals too** (the owner's reminder, 12 Oct 2026). A weapon
candidate's `Goal=` in `Extra` is not flavour: it is what charges the weapon,
once per game, and when the row is pasted it becomes a row of the `goals` sheet
like any enemy's (always `any time`, because a lost game still charges it). So
write it to the same test as an enemy goal: something a player does **in
whatever game they picked**, checkable on the honour system, and the weapon's
idea in a sentence ("Plant a mine or a trap", "Build a structure that fights
for you"). `research.py check` refuses a weapon row with no Goal, and
`tools/check_goal_candidates.py` (in CI) refuses a weapon on the sheet or in
`research/loot.csv` without one, and a weapon candidate whose goal repeats a goal
from another game.

**When two goals would be the same, tell them apart with the game's own theme —
but only when one would otherwise go to waste** (the owner, 12 Oct 2026). The
model is Ball x Pit's skeletons: "Defeat a skeleton" was taken, so theirs are
defeated "with a ball", because Ball x Pit is a game about balls. So a candidate
whose goal is already live, or already another candidate's, keeps its idea and
gains a qualifier from ITS game: Brimstone fires "a laser of blood" (Isaac), One
Step From Eden's Guillotine beheads "with a spell", Darkest Dungeon 2's Bone Saw
bleeds an enemy to death "in the dark", Dreamscaper's Umbrella is an improvised
weapon "in a dream". The live goal, and the first candidate to claim it, keep the
plain wording. Don't decorate a goal that collides with nothing.

Two goals FROM THE SAME GAME may stay identical: they are a family, not a waste
(Vorpal Blade beheads NetHack's own Jabberwock; Mewgenics' Bear Traps and Spider
Kitten both trap an enemy in place; Jupiter Hell's Love and Hate are dual-wielded),
and so may a weapon and what it evolves into (Lightning Ring, Thunder Loop). The
check knows both exceptions.

### 6.2 loot → `research/loot.csv`

Pick the sheet by how the thing is USED in its game:

| it is… | sheet | notes |
|---|---|---|
| an always-on pickup, a relic, a passive item | `items` (relics) | Rarity is the sheet's `Rating`: Common / Uncommon / Rare, or Boss / Event / Starter. Type: Passive, Triggered, Pickup, `Charged, N`, `Usable, N` |
| small, positional, coin-like, or caring about its neighbours | `trinkets` | Type Passive or Charged; Size `1x1` usually ([loot-passives.md](loot-passives.md)) |
| played once, or a held card | `cards` | Type Usable or Passive. **A card game's cards are card loot** (the owner, 12 Oct 2026): a deckbuilder's or card battler's own cards (Slay the Spire, Balatro's jokers and tarots, Inscryption, Monster Train, Ratropolis…) are candidates for this sheet as they stand — a card you play once is Usable, a card that sits and works is Passive. Look for them in every card game researched from now on |
| a weapon you swing or fire | `weapons` | aimed like a thrown potion, charged by its own goal: `Extra` gives Aim, Area, Type, Goal, Charge. Description is the swing (`Stun N`, a push) and any passive |
| a weapon turning into a better one | `evolutions` | Name is what it becomes; `Extra` gives Requirement 1 (the weapon that turns: a live one or a weapon candidate), Requirement 2 (`Any [N] Item(s) or Trinket(s) with "tag"`, or one named piece), Outcome (`Consume All` / `Consume None`). Description is what the new weapon does. If the evolved weapon needs its own stats, give it a `weapons` row too |
| something that holds other things | `bags` | Size is its shape |
| a charged zapper | `wands` | `Extra`: Charges; Type Ray / Non-Directional / Random |
| a drink or a thrown flask | `potions` | Preference Positive / Negative / Neutral |
| read once, for an effect | `scrolls` | Preference as potions |

Rarity is Common / Uncommon / Rare (`Legendary` exists on wands only). Map the
source game's rarity rather than inventing one.

**Weapons and evolutions are asked of every game.** The brief has a standing
section, *Weapons and evolutions*, that finds a wiki's weapon and synergy /
fusion / recipe pages by name. A game whose fighting is done with weapons
gets weapon rows. A game with a way for one weapon to become another
(Vampire Survivors' evolutions, Gungeon's synergies, Ball x Pit's fusions,
Isaac's transformations) gets evolution rows. A game with neither says so
in its `loot` ledger note. The live rules are
[loot-passives.md](loot-passives.md) §12 (weapons: Aim, Area, `stun N`, a goal
that charges once per game) and §13 (evolutions: Requirement 1 is always the
weapon that turns). Read them before writing either. `Tags` are the themes the piece
belongs to (`coin`, `food`, `blood`), as on the live rows.

### 6.3 events → `research/events.csv`

An event fires after **every** game the run plays and is worth about one game's
reward ([event-sheet-authoring.md](event-sheet-authoring.md) §1.1). Good
candidates are the source game's own events: a prompt, two to four choices, and
a tension between them (a cost for a gain, a gamble, a "leave it alone"). Fill
`Event`, `Game`, `Rarity` (`Common` unless it is special), `Prompt` (the
situation, in the game's voice), and per choice `Choice N` (the button) and
`Result N` (what happens, in words). `Tier` is `All` and `Trigger` `After`, as
on every live row. `Effect N` stays blank. An event that is really a fight, a
shop or a rest site is not an event here.

### 6.4 characters → `research/characters.csv`

A character is a run's hero. Copy the live rows' scale: Health 7–8, Gold 3, and
about two points of verbs (Bash, Dash, Push, Transmute, Scramble, Bombs, Keys,
Random) that say what the hero is like. `Level Up` is a goal attempted in a
winning game ("Beat a game while …", always `game beaten`). `Reward` is its
payout (a chest), `Description` the game's own one-line pitch, and `Starting
loadout` names a piece of loot, live or a candidate.

### 6.5 statuses → `research/statuses.csv`

Two sheets. A **status** (`Sheet` statuses, Type Buff or Debuff) changes a goal:
`On Player` says what it does to the goal you carry ("You must beat a game while
… or take 3 Damage"), `On Enemy` what it does to a body's, and `Combat` what it
does on the board. A **curse** (`Sheet` curses) has a `Condition` ("you go below
half health"), a `Penalty`, and a `Timer`. `What it is there` holds the source
game's own rule, so the translation can be judged against it.

### 6.6 locations → `research/locations.csv`

Five sheets. A **tile** or a **unit** (`Sheet` tiles / units) is something on
the battlefield: terrain that does something to whatever stands in it, or a
placed thing with Health. A **shopkeeper** (`Sheet` shopkeepers) is a named
shop for `ShopPanel2`. A **location** (`Sheet` locations) is a place the run is
dealt at a difficulty up, and it has **no goal** (the owner, 23 Oct 2026;
[locations-design.md](locations-design.md)). Its `Description` says what it does
in the owner's style ("When entered, spawn 2 random bug tagged Enemies"), its
`Effect` is that in the location grammar where the grammar can say it (blank
otherwise, with `Needs` naming what is missing), and `Tag` / `Tag % Up` are its
lean (`fire`, `0.2`). Every row is checked against the grammar before it is
written: `python3 tools/generate_location_tres.py`'s `parse_effect` must read
it. An **object** (`Sheet` objects) is
something standing in an event, with choices (an arcade machine, a shrine):
`Tag` groups it (`arcade`), and `Choices` lists its buttons and what each does,
in words.

### 6.7 location effects → `research/location_effects.csv`

Not research into a game: a pool of things a location could DO, each built out
of what this game already has (its tiles, units, statuses, curses, verbs,
shops, machines, events and rules), for the owner to MATCH to locations. So the
rows have no `Game`, are in no ledger and have no wiki. `Kind` is when it
happens (`arrive`, `while`, `action`, `leave`), `Tier` the difficulty it suits,
`Built from` the content it reuses, `Suits` the kind of place it fits, and
`Needs` either `ready` (the `Effect` cell is valid location grammar today) or
the one piece of code it is waiting for. The owner reads them in the `location_effects`
sheet of `Research.xlsx` beside `locations`, or grouped on one page in
[location-effects.md](location-effects.md) (written from the CSV; regenerate it
when the CSV changes).

A location effect has no sheet of its own to land on, so it can't be found on
the sheet by name the way other candidates are. Instead `build` (and `sync`)
turn a `to review` row to `on sheet` once some location on the `locations`
sheet already does ALL of it: every clause of its Effect, read with its kind
(`arrive:`, `while:`, `action 4:`), is a clause of that location's Effect
(`research.effect_clauses`). Free Passage is The Void's `while: offering_rift 1`,
so it is not asked about again.

### 6.8 icons → `research/icons.csv`

The one kind that is **asked for**, never swept: it is not in the ledger and
not part of `research.py new`. The owner names a game, a kind of icon, or just
"find me some coins", and gets pictures back to say yes or no to.

A row is one picture a game draws for something this game also has: `Kind` is
the art folder it would go in (`Health`, `Damage`, `Gold`, `Shields`, `Luck`,
`Keys`, `Bombs`, `Chests`, `Difficulties`, `Hunger`, `Timer`, `Locks`, and one kind per status,
`Statuses/<Status>`, since a status's folder sits inside `Statuses/`), `File` the name it would carry there
(`<Name>_<Game>`, the form [customization.md](customization.md) §2 reads the
game out of), `Size` its real pixel size and `Source` the page it came from.
The picture itself waits in `research/icons/<Kind>/<File>.png`, which Godot
never imports (`research/.gdignore`).

```bash
python3 tools/icon_research.py best "Brotato" Max_HP.png      # the wiki's ORIGINAL and every look-alike, largest first
python3 tools/icon_research.py add Health "Max HP" "Brotato" brotato--Max_HP.png --what "The Max HP stat" --page <url>
python3 tools/research.py check && python3 tools/research.py build
python3 tools/icon_research.py sheet                           # a numbered contact sheet, to show the owner in chat
python3 tools/icon_research.py answer 1, 4, 13-16              # the owner's numbers off that picture: yes, the rest no
python3 tools/icon_research.py apply                           # after the owner's yes / no (and `research.py sync`)
```

- **Always the best version** (`best`): the original file rather than a
  thumbnail, lossless rather than WebP, and the other files of the same name
  looked at. Bigger with a frame or a background is a different icon, so the
  choice is made by looking, not by pixel count. Never upscale.
- **What makes a candidate**: it reads at 16–24 px on a dark panel, it has a
  transparent background, it is the game's own drawing for that thing (its
  Health, its currency) and not a screenshot crop, and no icon of that kind from
  that game is already in the folder.
- **Two ways to review.** `Research.xlsx`'s `icons` sheet shows each picture on
  a dark tile beside the yellow `Owner` column. Or `sheet` writes one numbered
  image to show in the conversation, and the owner answers by number.
- **The owner reads the numbers off the PICTURE, so the picture is the only
  numbering there is.** `sheet` records which candidate each number is, and
  `answer` takes the owner's numbers against that record (`--skip` leaves some
  waiting, for a game they have not played). It refuses if a candidate was
  added, dropped or renamed since the sheet was drawn: draw a new sheet, send
  the new picture and ask again. Never type the answers into the CSV by hand,
  and never send a list or table whose numbers were worked out separately from
  the picture. Finish every change to the candidates BEFORE the sheet that is
  sent. (13 Nov 2026: a row was dropped between two drawings of one sheet, nobody
  could say afterwards which drawing the owner had answered from, and five
  right icons were swapped out for five wrong ones before the picture was
  looked at again.) **A batch the owner has seen whole but answers in parts
  keeps its numbers**: answer the first part with `--skip` for the rest, then
  `sheet --start <n>` draws what is left numbered from where it was (26 Nov
  2026: 49-188 stayed 49-188 after 1-48 were answered). After
  `answer`, read the yes list back to the owner by name.
- **`apply`** moves every `yes` into `images2.0/icons/<Kind>/` and rebuilds
  `data/cosmetics.json`; a `no` loses its picture and keeps its row, so it is
  not proposed twice. `build` then reads a moved row as `on sheet`.
- **An SVG on the wiki is rendered here**, its longer side at 256 px (cairosvg),
  the size Mewgenics' earlier icons came in at: the wiki serves the raw SVG, which
  `best` cannot read.
- **Status icons (22-23 Nov 2026).** The owner's answers widened "what makes a
  candidate" for statuses: an icon drawn on its own tile or square (Moonlighter,
  Halls of Torment, Tales of Maj'Eyal, Elden Ring Nightreign), one with a stack
  number drawn in (Griftlands) and spell art (Spellmasons) were all taken. What
  was turned down: the wiki's tinted-monster pictures (Isaac, Gungeon), framed
  skill icons, cards, items and characters. Offer the tiles; drop the rest.
- **A game's lasting and temporary shields are ONE set** (the owner, 25 Nov
  2026: Cobalt Core's Shield and Temp Shield, Across the Obelisk's Shield and
  Block). The lasting one's `File` ends `_0-0`, the temporary one's `_1-1`
  (customization.md §4), so they are paired without asking; say so on the sheet.
- **A picture with a background is cleaned before it is offered as final.**
  Loop Hero's chest came on black: the background was flood-filled away from
  the border at the art's native size, keeping the 1px outline.

### 6.9 win rates → `research/win_rates.csv` and the `games` sheet

**The one kind that writes `Roguelikes.xlsx` itself**, because the owner asked
for exactly that (5 Dec 2026): "Do this research pass and then give each game on
the excel sheet two new columns for the win percentage and then the proof link".
`tools/win_rate_research.py` reads each Steam game's public achievements page
(`https://steamcommunity.com/stats/<app>/achievements/`), which lists every
achievement with the share of the game's owners who have earned it, and picks
the achievements that mean **winning the whole game**: a verb of winning applied
to a run, the game, a campaign or an escape attempt, a victory, an ending, the
final boss, the credits. Not a battle, a floor, an act or one fight; not
anything a tutorial, a demo or an easy mode hands out. Every such achievement is
a lower bound on "has ever won" (nobody beats the game with the Silent without
beating it), so the figure is the **highest** of them, condition or not.

The columns: `games` K **`Win %`** (a number, 71.4 = 71.4%), L **`Win Proof`**
(a link to that page) and M **`Win Note`** (what the figure is; blank for a
plain win). They reach the game as `GameData.win_rate` (-1 for none),
`win_proof` and `win_note`, and the test bot reads the rate
(`PlayBot._beat_chance`: a rank, not a chance, since the figure counts owners
who barely played). Read the figure as "of everyone who owns it on Steam, this
share has won at least once".

**When there is no plain win, the figure is the EASIEST win there is** (the
owner, 5 Dec 2026, asked to research the real win of every game whose
achievements don't say "beat the game", or else to use the lowest "win as X",
then: "Easiest one and then add a note column for it"). Easiest means the
highest share: "Beat the game with the Ironclad" at 56% rather than "with the
Defect" at 44%, since that is the nearest to "ever won". The note says so —
`No plain win; the easiest is "Ruby": Beat the game with the Ironclad` — and
adds "a strict condition, so the real rate is higher" when even the easiest is
something like "Beat the game five times".

**Researched wins: `research/win_achievements.csv`.** A game whose win is named
only by its last boss ("Beat the Hand of the King"), its last place ("Escape
Tartarus", "Complete Mayor Village") or its ending's own name is invisible to the
rule. Those were looked up one by one, in the game's wiki where it has one
(`research/wikis.json`; a search of it for "final boss", "last boss", "true
ending" and "credits"), else from the whole achievement list read in order, and
each is a row: `Game`, `Achievement` (its exact name), `Kind` (`the final boss`,
`the ending`, `the final boss, on Normal`…), `Source` (the wiki page, or the
game's own Steam achievements) and `Evidence` (the words that settle it). An
achievement listed there counts as a plain win, and its note is its kind:
`The final boss: "The last rampart falls...": Beat the Hand of the King`. **To fix
a game the rule misses, add a row**; the next run picks it up. The rules used in
choosing:

- the end of the game the way most players reach it: the final boss of a normal
  run, not the true ending behind it (Dead Cells' Hand of the King, not the
  Collector; Returnal's Ophion, where the credits roll, not Act 3);
- where every character or region has its own copy, the most common one
  (Absolum's Azra beaten as Galandra);
- never an easy mode, for the same reason the rule leaves them out (FTL's
  Federation Victory on Normal, not on Easy);
- a game left alone when its achievements could not settle which boss is last
  (Moon Hunters, Star of Providence, Rogue Legacy 2): it keeps the easiest
  conditioned win, or none.

Review in `Research.xlsx`'s `win rates` sheet: one row per game with the
achievement it came from, its `Condition` (blank for a plain "Win a run"), the
other wins found, the `Note`, and a `Status` (`found`, `found (researched)`,
`found (a condition: a lower bound)`, `found (a strict condition: far below)`,
`to check: …`, `no win achievement`, `no achievements`, `no Steam page`).

**A `to check` row reaches the games sheet only with the owner's `yes`** in
`Owner`. Two kinds, both guesses:

- *the last numbered act found*: no achievement says winning, but a series does
  ("Finish Act I", "Finish Act II", "Finish ACT IV"), and the highest may be the
  end. It may not be (a DLC act is never taken, but an optional one could be).
- *the name says winning, the description a part*: "Victory — Win a match".

(A win under a strict condition — Haque's only one is "Beat the game with every
class", at 0.8% — used to be a third kind. It is a true lower bound, and the
owner chose the easiest win over none, so it is written now, with its note.)

The rules also turn down, outright: a minigame ("Win a game of Knucklebones",
"3 games against Thomas"), a sports game's match ("the mercy rule"), an
achievement another way earns too ("Play three runs or beat the game"), and a
whole-game word that is part of a bigger noun ("a Steamy Games poster
collection", "a post game dungeon"). `--game <name>` shows how each achievement
of one game was judged. **To correct one** in the sheet, overwrite its `Win %`,
`Achievement`, `Proof` or `Note`: the next run reads the sheet first, takes it
as `Picked By` owner and never recomputes that row. **To keep one off the games
sheet**, write `no` in `Owner`.

```bash
python3 tools/win_rate_research.py               # sync, fetch what isn't cached, pick, write CSV + Research.xlsx
python3 tools/win_rate_research.py --apply       # ...and the games sheet's three columns, then re-import
python3 tools/win_rate_research.py --game Hades  # one game's achievements, each with how it was judged
python3 tools/win_rate_research.py --refresh     # every page again: the figures move as people play
```

A game with no Steam page has no figure: most Traditional games. NetHack's and
Crawl's public servers publish wins per game played, which is a different
measure and is not mixed into this column.

## 7. When games are added

CLAUDE.md's porting steps hand off to one command:

```bash
python3 tools/research.py new
```

It takes every game with no ledger entry, runs `influence_research.py new`
(connections), `tag_research.py` (tags) and `win_rate_research.py --apply` (win
rates, §6.9: straight onto the games sheet), finds the new games' wikis, writes
a brief for each, and prints the hand work left. Then, for each new game:

1. **connections**: read `.influence_work/new_games.md`, search the web per game
   ([influence-research.md](influence-research.md)), write what holds up as
   rows in `research/connections.csv`, then `influence_research.py new --mark`.
   **Check the developer's other roguelikes too** (the owner, 14 Oct 2026): the
   report's *The developer's other games* lists every Steam game by the same
   developer and says what each asks for. One on the chart and not connected is
   a `to review` row with Dev/Series `yes`; a roguelike the chart lacks is a
   `lead`. A game off Steam (itch, a website) has no such list, so search the
   developer's other games by hand and apply the same rule.
2. **goals, loot, events, characters, statuses, locations**: read its brief and
   the pages it lists, write rows, then `research.py mark <kind> <game>` for
   every kind, rows or not.
3. `research.py check && check_goal_candidates.py && research.py build`, and commit the CSVs, the ledger,
   `wikis.json` and `Research.xlsx` together.

`new` does not write the ledger. Each kind is marked once its rows are written,
so a session cut short leaves the gap visible in `status`.

## 8. Wikis

`wikis` finds a game's wiki by trying the addresses a community would pick:
`<title>.fandom.com` and `<title>.wiki.gg`, with and without "the", the
title before a subtitle, and the series name for a sequel (Spelunky 2 shares
Spelunky's wiki). Fandom's own search is behind Cloudflare and can't be used
from here, which is why it guesses. The first full run (October 2026) found a
wiki for **333 of the 921 games**: 204 on Fandom, 125 on wiki.gg, and the four
communities on their own domains listed in `KNOWN_WIKIS`.

A guessed address finds whatever owns the name, so each find is judged twice:

- **by name**: `match: sure` when the wiki is named after the game, subtitle
  and all; `check` when one name only contains the other: a series wiki
  ("Spelunky Wiki" for Spelunky 2) or the game a subtitle hangs off ("Dragon
  Quest Wiki", 17,000 articles, for Young Yangus). Read a `check` wiki's pages
  knowing they may be about another game in the series.
- **by main page**: a name match is kept `sure` only if the main page says
  roguelike (or -lite) or the release year, or the wiki keeps at least five
  pages of enemies or items. Otherwise it drops to `check`. This is what caught
  `ragnarok.fandom.com` (a Ragnarök fan wiki), `ringer.fandom.com` (a TV
  series) and `omega.fandom.com` (a web series), now set by hand to no wiki.
  The page-count test can be fooled: `archons.fandom.com` passed as `sure`
  on 178 item pages, and is the wiki of a tabletop game called Archons, not
  the 2024 roguelike. A brief whose categories read like another genre
  (spells, talents, potion ingredients for a twin-stick shooter) is worth a
  look at the main page before any rows are written.
  `blurb` holds the first lines of the main page for a person to judge by;
  `signal` records what it said (`null` when it could not be read).

Each record also holds `counts` (pages in each kind's categories, which is what
`next` ranks by), `categories` (the ones that matched, biggest first) and
`pages` (the list articles that exist, such as "Status Effects": statuses
rarely get a category of their own).

**A brief is not the whole wiki.** It only shows the categories and list pages
whose names match a kind, so loot a wiki files under its own word goes unseen:
Dreamscaper's 100-odd keepsakes ("Category:Keepsakes") never appeared in its
brief and were found by searching. Before writing "nothing usable", or "no
page" for an old row, run the wiki's own search (`R.api(base, action="query",
list="search", srsearch=...)` from `tools/research.py`) for the game's word for
its items, and for the row's name. A list page built from a template or a Lua
module reads as empty in `page`. HASTE's "Items List" is one; its items are in
`Module:Items/data`, which `page --raw` reads.

To correct a game by hand, edit its entry and add `"set": "by hand"` (with a
`note` saying why), which every later run leaves alone.

**"No wiki found" usually means no wiki under the game's own name.** The
owned games with no wiki (October 2026, batches 23 and 24) mostly had one
somewhere else, or a better source than a wiki:

- **One wiki, a namespace per game.** The Mystery Dungeon Wiki
  (`https://mysterydungeonwiki.com/api.php`) covers every Torneko and Shiren
  game, Nightmare of Druaga and the Pokémon Mystery Dungeon games, each in its
  own namespace (`Torneko 1:`, `Shiren 1 SFC:`, `Moonlight Village GB:`,
  `Magic Castle GBC:`, `Asuka the Swordswoman PC:` …; list them with
  `meta=siteinfo&siprop=namespaces`). Pages are titled `Shiren 1 SFC:Mamel`,
  and the series-wide `Shiren:` pages carry the lore the game pages lack.
  StrategyWiki (`https://strategywiki.org/w/api.php`) has a handful of old
  games as `Game/Monsters`, `Game/Items` subpages.
- **Series wikis.** The Final Fantasy Wiki has the Chocobo games' item and
  enemy lists, the Dragon Quest Wiki Torneko's; read them with `page --api`.
- **The game's own source, which beats a wiki.** Rogue, Moria (umoria), Larn
  and Hack are on GitHub or in the BSDs; Zangband is on
  `sources.debian.org/api/src/zangband/`. Monster and item tables are in one or
  two files (`extern.c`, `data_creatures.cpp`, `data.c`, `tables.c`).
- **Sega Retro refuses scripts** (an Anubis challenge); don't work around it.
- **A wiki with no API can still be read.** IVAN's wiki (`https://attnam.com/wiki`)
  has no `api.php` that answers, but any MediaWiki serves a page's source at
  `<page>?action=raw` and its index at `Special:AllPages`. The record in
  `research/wikis.json` says so in its `note`, since `page` can't fetch it.

`page --api <url>` reads any of these.

**Go gently.** The first run fired eight threads at Fandom unpaced, and Fandom
rate-limited this client for a while (HTTP 429, and a Cloudflare challenge on
`action=parse`). `fetch` now paces every request per host family (one per
`PACE` seconds across all threads) and sleeps as long as a 429 asks. Reading a
page goes through `action=query` (raw wikitext), never `action=parse`.
Wikipedia also rate-limits and PCGamingWiki refuses the cloud container, but
neither describes a game's contents anyway.

## 9. What is not built yet

- **Main-page blurbs are missing for some wikis.** Fandom was rate-limiting
  this client when they were first read. A re-read on 26 Oct 2026 took them
  from 291 of 534 wikis to 413 (and the `signal` from 93 to 260); the other
  121 are still judged by name alone. `research.py wikis --blurbs` reads them
  again without rediscovering anything.

- **Pills are not researched, on purpose** (the owner, 12 Oct 2026). The pill
  system is modelled closely on Isaac's, and few other games have anything
  shaped like it, so the loot kind does not look for them. `research.py` reads
  the `pills` sheet only to flag a duplicate name.

- **Tags** stay in the workbook only (no CSV): they are regenerated from Steam
  on every run and the owner's marks are carried by `tag_research.py` itself, as
  before.
