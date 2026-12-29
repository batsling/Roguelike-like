# Performance & streamlining backlog

Findings from a read-only efficiency pass over the whole codebase (2026-08-18).

**Fixed since, and out of this file:** the four measured *atlas* findings (see the
CHANGELOG entry "The star chart stopped doing the same work twice"); then the
star-chart double sweep, the uncached route DAG and the three dead functions
("Two hot paths that were doing the work twice"); then the overworld's full-page
`_refresh` ("The page stopped redrawing things that had not changed"); and then
the glyph shaping cost that one uncovered, by shipping the fonts ("The UI stopped
asking the host what a ⚔ looks like").

**A second pass (2026-09-07)** measured the screens rather than the code, booting
the real scenes headless (script time, no rendering) and under Xvfb. It found the
catalog-sized screens paying for the whole catalog and the run screens in good
shape — `Overworld2` is 154 nodes, `BattlefieldView.refresh()` is 4.5 ms, and
every screen idles at the loop floor with nothing redrawing per frame. **All six
of its findings are fixed** — the compendium's three in §3, the run graph's in §4,
and the screen-fit pair in §5. What that pass left behind is in §6.

**Two items are left from the first pass**, below. §1 is in progress — a fourth
split has landed and the seam table has been re-measured, because the old one had
gone badly stale; §2 is fixed and kept for the shape of it. Each states what is
wrong, why it is wrong, what the fix looks like, and how to know it worked.

**Two measurements worth keeping** from the passes that emptied the rest of this
file, both because they say something about where to look next:

*The quadratic loop that wasn't.* The `Array.has()` edge loop in
`RunGraph.shortest_path_dag` measured **flat** — A/B'd against the same route in
the same process it was 0.322 ms with `Array.has()` and 0.308 ms with a
`Dictionary` set per layer, which is noise. The layers of a real route are two or
three games wide, not the 15+ the degree curve suggested, so the linear scan was
never scanning anything. The set went in anyway (strictly better, measured no
worse) but the memo beside it was the entire win.

*Where the time in a rebuild actually went.* Not, as this file had assumed, in
the offering cards or the pack strip — those are ~1.5 ms and ~0.3 ms. It was in
**five small verb chips, at 10.9 ms**, because every Label carrying one of the
UI's symbol glyphs was making Godot search the host's fonts for it, uncached.
Both times the thing that looked expensive was cheap and something unremarkable
next to it was not. Measure first.

*And the fix for that was not where it looked either.* Declaring the shipped
subsets as theme fallbacks only took 15.4 ms to 12.4 — because the BASE font runs
its own system search on a miss, and runs it BEFORE the fallbacks. Turning that
off and putting a system font at the END of the chain got 4.5 ms with nothing
lost. Then the subsets' own vertical metrics grew every line in the game by 9px,
because Godot takes a font's height as the max over the whole chain; they are
rescaled onto the base font's exact em grid now, which `test_display_settings.gd`
checks at every size the UI uses. Three separate traps in one two-line change.

---

## 1. `Overworld2.gd` is 6022 lines

**This entry said 4260 and had said so for a while.** The file was 5623 when that
number was last true enough to write down, and 6114 by the time anyone re-measured
— so the three splits below did their 24% and then accretion put it all back and
more. That is the finding, not the line count: **a seam table goes stale the
moment it stops being re-run**, and this one was quoted as current for months
while the file grew past its own pre-split size.

**AND THEN IT HAPPENED AGAIN, INSIDE ONE RELEASE.** This entry was re-measured at
5826 with the drop queue out, and read 6135 the next time anyone ran the numbers —
**+309 lines against a table that had just been called current**. So the rule
holds twice over: re-run the table, never quote it. Down to 6034 with the Dash
filter bar out (`DashFilterBar.gd`, below) — holding the run loop, the routing
notes, the map plumbing, the save/restore of view state, and `_build_ui`.

**IT IS NOT THE BIGGEST FILE IN THE REPO, AND THIS ENTRY SAID IT WAS.**
`GameLoop2.gd` is 6869. It was 6704 when this entry was written claiming
`Overworld2.gd` at 5825 was the biggest — so the sentence was wrong by nine
hundred lines on the day it was typed, in the document whose whole point is that
numbers go stale. The comparison it reached for (`MapView.gd` is 2794) is the
biggest file *in `scripts/ui/`*, which is how the mistake reads from the inside:
the measurement was real, the set it was measured over was not the one the
sentence claimed. **`GameLoop2.gd` has never had a seam table.** It is the run
loop and the board — the thing the page is a view OVER — and nothing in this
document has looked at it.

**Where the growth actually went**, measured against the last commit this file was
re-read at: +405 lines of a region that did not exist then (*arriving somewhere you
did not choose* — card teleports, detours, the stay-or-return question, item
aiming) and +138 of card/item actions, against a diffuse +30 or so spread over
everything else. A new mechanic landed in the page rather than beside it. That is
the pattern worth watching: this file does not creep, it absorbs.

**And the +309 says the same thing a second time.** +146 of it was one region the
table had never seen at all — the Dash panel's search / filter / sort, shipped
straight into the page — with +63 on offering construction and +43 on save/restore
behind it. Same shape, same cause: a new mechanic landed in the page rather than
beside it. **When a feature lands here, its seam is the thing to write down while
it is still small**; the Dash bar was 146 lines and four scattered fragments a
month after it shipped.

**The seam table, re-measured.** *Genuinely shared state* is vars the region
touches that are also touched outside it, ignoring `_build_ui` (the assembler
touches everything and stays behind either way). *Forwards* is how many of the
region's functions are called from the rest of the page or straight off `_ui` in
`test_overworld2.gd`, which is the boilerplate a split leaves behind.

| seam | lines | funcs | genuinely shared state | forwards |
|---|---|---|---|---|
| ~~item strip + charge chips~~ | ~~293~~ | | ~~2~~ | **done — `PackStrip.gd`** |
| ~~report checklist~~ | ~~776~~ | | ~~2~~ | **done — `ReportChecklist.gd`** |
| ~~offering cards + preview~~ | ~~506~~ | | ~~3~~ | **done — `OfferingCards.gd`** |
| ~~kill-drops + floor loot~~ | ~~498~~ | ~~22~~ | ~~11~~ | **done — `DropQueue.gd`** |
| ~~the Dash panel's search / filter / sort~~ | ~~146~~ | ~~8~~ | ~~3~~ | **done — `DashFilterBar.gd`** |
| routing + the report verb | 615 | 11 | 17 | 8 |
| `_build_ui` | 524 | 1 | 37 | 1 |
| save/restore view state | 510 | 14 | 23 | 8 |
| arriving somewhere you did not choose | 405 | 16 | 17 | 9 |
| the header, pinned to the screen | 328 | 16 | 12 | 14 |
| the stats that moved out of the HUD | 282 | 12 | 13 | 7 |
| the road walked, across the top | 235 | 7 | 17 | 5 |
| escaping a game you can't beat | 191 | 7 | 4 | 6 |
| throwing a potion at the board | 183 | 8 | 6 | 7 |

**The next cut is `arriving somewhere you did not choose`** (405 lines, 16 funcs) —
it is the region that grew, it is a mechanic rather than a layout, and its 17
shared vars are mostly the modal handles it puts up and takes down again. After
that, *the header* — but read the warning below first.

**Cut it as TWO, though, and the banners already say which two.** Its last five
functions (`obtain_any_item`, `use_item`, `aim_item`, `_on_item_aimed`,
`_on_item_aimed_at_cell`) are item use and aiming, not arrival at all — while the
banner 300 lines above them, *overworld card / item actions*, claims item actions
and holds seven teleport functions and no items. The two were regrouped under
honest banners (*card teleports* / *using and aiming an item*) so that the split,
when it comes, cuts a mechanic instead of a region.

**Three of these should NOT be split, for three different reasons.**
`capture_view_state`/`restore_view_state` touches 22 shared vars because touching
everything *is* its job. `_build_ui` is the assembler; extracting it moves the
tangle behind a node dictionary and buys nothing. And *routing + the report verb*
is not one seam at all — the banner says routing, but everything under it as far as
the next banner is the run loop (`report` alone is 284 lines), which is what this
file is FOR. Splitting on a banner rather than on a mechanic is how you get a class
called `Routing` that owns `report()`.

**The header is the same trap, smaller.** Its 328 lines are three unrelated things
under one banner — mounting the bar, the shop pointer, the attempt tracker — plus
four page-wide helpers (`_section`, `_panel_label`, `_clear`, `_mini_button`) that
merely happen to sit at the bottom of the file. Cut it as a mechanic, not as a
region, or don't cut it.

**The constraint that shapes all of it.** `test/test_overworld2.gd` is 8695 lines
and reads privates straight off the instance. The extracted piece therefore
**cannot take those names with it**: they stay declared on `Overworld2`, with the
class owning the state under a public name and the page publishing a view of it.

**The pattern the five splits established**, for anything that follows:

- A `RefCounted` holding the page, constructed in `_build_ui` beside the
  containers it fills — or in `_init`, if it owns state the page publishes and a
  test could reach for that state before `_ready` has run (`DropQueue` does).
- **Type the back-reference as `Node`, not `Overworld2`.** Overworld2 names both
  classes, and two `class_name`s that name each other are a cyclic reference
  Godot resolves badly.
- **Pass phase in, don't read it out.** `PackStrip.rebuild(reporting: bool)`
  rather than reaching for `_phase`. `DropQueue` does the same thing a third way:
  the page answers four small questions for it (`drops_are_done`,
  `drops_are_held`, `offer_loot_to_open_screen`, `drag_pack_anchor`) so the class
  needs to know nothing about `Phase`, `_resolving`, or which screens are up.
  `DashFilterBar` takes `dash_mode` in on all three entry points, and where its
  own widgets have to re-check it they read **their own bar's visibility** rather
  than the page — a control on a hidden bar cannot be pressed, so that is both the
  truth the callback needs and the only part of the phase the class should know.
- **A const the page still uses moves with the class**, and the page names it.
- Leave the old entry points as one-line forwards. Zero call-site churn, in the
  page or in the tests. Some forwards end up with no caller left in the page and
  exist only for the tests, which is fine and worth a comment saying so.
- **A Godot virtual cannot move.** `_notification` stays on the Node and hands
  both ends of the drag to the extracted class.
- **For state the tests read, leave a read-only property behind**, not a copy:

  ```gdscript
  var _drop_queue: Array:
      get: return _drops.queue if _drops != null else []
  ```

  The extracted class owns the state under a public name; the page publishes a
  view of it under the name the tests already use. **Check for assignment first:**
  a getter-only property cannot be assigned to, and `_drop_modal` needed a setter
  because the tests stand a modal up by hand (`_ui._drop_modal = modal`) where they
  only ever *mutate* the queue array.
- **A new `class_name` needs `godot --headless --editor --quit`** before the
  suite can see it, per `CLAUDE.md`. Every split has hit this; it reads as
  "Could not find type X" and takes the whole page down with it.

**Re-run the measurement before trusting this table.** The script is in the
CHANGELOG entry that produced it; it takes seconds and it is the only thing that
keeps this section from going stale again.

---

## 1b. `GameLoop2.gd` is 6896 lines — its first seam table

Written the first time anyone measured this file. The entry above spent months
calling `Overworld2.gd` the biggest file in the repo while this one was nine
hundred lines longer and had never been looked at.

**AND THE OVERWORLD2 METRIC DOES NOT TRANSFER. Read this before using the table.**
§1 ranks seams by *genuinely shared state*, because `Overworld2` is a page: 116
member vars, and a region that touches twenty of them is welded in. `GameLoop2`
is the opposite shape — **300 functions over 38 member vars** — so almost every
region scores low on shared state and the column cannot tell a clean seam from a
welded one. What discriminates here is **behavioural coupling: how many distinct
functions in the rest of the file the region calls, and at how many sites.** The
first draft of this table did not have that column, recommended the abilities
block on the strength of "6 shared vars across 1,182 lines", and was wrong.

| seam | lines | funcs | shared | back-calls | sites |
|---|---|---|---|---|---|
| ENEMY ABILITIES §7.6 (whole tail) | 1182 | 53 | 6 | **30** | 90 |
| Resolving a game | 657 | 15 | 12 | — | — |
| save / load | 515 | 22 | 33 | — | — |
| the ground: tiles + units §17 | 514 | 29 | 6 | — | — |
| grid model §grid | 374 | 22 | 2 | **13** | 39 |
| a lost run + its snapshots §3 | 325 | 12 | 35 | — | — |
| Statuses 2.0 §13 | 321 | 16 | 1 | — | — |
| INTENTS | 320 | 12 | 2 | — | — |

**The bar this repo has actually set is 4–8 back-calls.** `DropQueue` asks the
page four questions, `PackStrip` three, `DashFilterBar` eight. At 30 distinct
back-calls over 90 sites, the abilities block is not a seam — it is a *layer*
that would spend its life calling home, and every one of its 1,182 lines would
carry a `_loop.` prefix to say so. The grid model at 13/39 is better and still
over the bar; four of its thirteen are the board's own dimensions
(`grid_cols`, `grid_rows`, `offgrid_col`, `spawn_col`), which would have to come
with it.

**What IS clean is a subset, and the measurement found it — `BodyFacts.gd`, done.**
Of the abilities block's 53 functions, **22 touch no member var and make no
back-call at all**. Seventeen of those are one coherent thing — the queries over a
body `Dictionary`: `entry_goal`, `entry_goal_type`, `entry_image`, `entry_phase`,
`phase_note`, `entry_hidden`, `entry_tags`, `entry_has_tag`, `grant_tag`,
`ability_lines`, `resists_status` and the rest of the `entry_ability_*` family.
That is the half the SCREENS call — `BattlefieldView`, `EnemyInfoCard`,
`ReportChecklist`, `GameChoiceModal`, `OfferingCards`, `ObsCompanion` — and it
needs no back-reference of any kind, so it is a file of `static` functions rather
than a thing that holds the loop. GameLoop2 keeps a forward apiece, so no call
site in the repo changed.

**Do not read that as 57 lines saved, because that is not what it bought.**
GameLoop2 went 6896 -> 6840, and the point was never the count: it is that the
question "what is this body?" now has an answer that does not involve the run
loop at all, and that the line between the two halves is written down where the
next person will meet it. `grant_ability` sits immediately below the forwards and
deliberately did NOT move — it looks a body up and emits `loop_changed`, which is
exactly the boundary.

The other 31 functions are ability *behaviour* (`_body_died` calls six loop
functions and touches four vars; `_flee` calls nine), and they belong where they
are.

**Its runtime cost, measured for the first time: not a problem.** It is an
autoload, so it compiles at boot rather than on the way into a run. Its own
compile (a copy, dependencies warm, best of three) is **157 ms for 7,545
lines**, against ~390 ms for the page's 7,084, so it is about 2.5x cheaper per
line. Boot to the first scene is **~2.2 s**, and the 29 autoloads' own compiles
sum to ~1.75 s of it, spread flat: `GameLoop2` 157, `DevTools` 143 (915 lines),
`EventSystem` 128, `ObsCompanion` 125, `GameState` 110, and the rest around
60–100 each. Nothing stands out enough to be the next fix. If boot time ever
matters, the per-file floor looks like the lever, not any one file.

**So the honest reading of this file is that it is not Overworld2.** Overworld2
was a page with mechanics accreted onto it, and the mechanics came off. This is a
loop, and its regions are layers of one machine rather than passengers on it. The
cut worth making is the query surface, not the machine.

---

## 2. Tests that skip in silence

Fixed, and left here because the shape of it generalises. ~250 tests guard
themselves against a run that did not reach their case — `if pin == &"": return`,
`if _ui._fulfil_checks.is_empty(): return` — and GUT only reports **Risky** when a
test asserts *nothing at all*. A test that asserted once and then bailed reported
green, so there was no way to tell "2092 passing" from "1997 passing and 95
shrugging", and `CLAUDE.md` claimed the Risky problem was solved while the pattern
that produces it was alive in twelve files.

Every one of those guards now calls `pending("why")` before returning, which GUT
counts separately and prints as **Risky/Pending** in the totals. The skips are a
number you can watch. Treat it as a budget: a guard that fires often is a case the
suite has stopped covering, and the fix is to ARRANGE the state rather than hope
for it.

---

## 3. The Collection was paying for the whole catalog — fixed

Three findings from the 2026-09-07 pass, all in the compendium, all fixed
together because they are the same screen and the first two are the same bug seen
from two ends. Kept here for the numbers and for what they say about where to
look next.

### 3.1 A decoded cover was held for the life of the process

`GameData.cover_path` → `cover_image` (§ the lazy-load note in that file) fixed
**startup** and moved the cost to *the first time you browse*. `_cover` was then
held forever, and nothing bounded how many were held.

| | |
|---|---|
| reading all 857 `cover_image` | **7.35 s**, and texture memory 316 MB → **1304 MB** |
| scrolling the Games tab top to bottom | 16.9 s, and every one of the 857 read |
| after the fix, same scroll | texture memory 316 MB → **614 MB**, i.e. exactly the 256-cover budget |

Fixed with a shared, bounded, least-recently-used set on `GameData`
(`COVER_BUDGET`, `_cover_lru`). **The budget is sized off what a screen can
actually want at once, and that was measured rather than guessed**: the star
chart never draws more than **19** covers at any zoom (swept over the whole
range), and the Collection's grid keeps a few dozen cells near the viewport. So
the cap only bites on a walk across the catalog, which is the case it exists for,
and nothing thrashes.

**Evicting drops a reference, not a picture** — a cover still mounted in a
`TextureRect` stays alive until that node is freed. That is what makes it safe to
evict art that is on screen, and it is why 3.2 below is the half that actually
releases the memory.

### 3.2 The Games tab built 6,896 nodes

857 cells at eight nodes each. **3.29 s to open the tab headless**, with no
rendering in the way at all.

**The cost is entering the tree, not the flow container sorting.** A/B'd three
ways in the same process, adding the same 857 cells:

| where | |
|---|---|
| into a `Control` **outside** the tree | 2.3 ms |
| into a bare **mounted** `Control` (no sorting) | 1,091 ms |
| into the real `HFlowContainer` | 1,097 ms |

So "fill it detached and re-attach", the usual trick, buys nothing — measured at
1,104 ms vs 1,136 ms end to end. The only fix is not to make them.

The flow now holds all 857 cells as **empty panels of exactly the size they will
be filled at**, and only the ones near the viewport carry their contents
(`_cell_slots`, `_stream_cells`, `_fill_cell` / `_empty_cell`). The scrollbar and
the scroll position are the full catalog's either way.

| | before | after |
|---|---|---|
| Collection subtree | 6,896 nodes | **2,024** |
| open the Games tab (headless) | 3,290 ms | **1,011 ms** |
| `_populate_games()` alone | 1,425 ms | **138 ms** |
| cells carrying contents at once | 857 | **~20** |

**What it cost, and it is a real cost**: a cell can only be sized before it is
filled if every cell is the same height, so the name is clamped to `NAME_LINES`
(2) with an ellipsis past it. The median game name is 13 characters and fits one
line; about one in twenty runs past two and is now trimmed. The full name is on
the cell's tooltip, and the grid gains even rows in exchange for a ragged flow
that never lined up.

### 3.3 Every keystroke rebuilt the tab

`_search_box` wired `text_changed` straight to `_populate()`. Typing `bala` cost
**688 ms** across its four keystrokes and clearing the box back to 857 games cost
**1,347 ms** in `_populate` alone — every rebuild but the last thrown away by the
next letter.

One `Timer` at the single connect site (`SEARCH_DEBOUNCE`, `_populate_soon`)
covers all eight tabs. **The text is still stored on the keystroke and only the
rebuild is deferred**, so a sort button, a filter or a test reading `_search` in
between sees what has actually been typed.

| | before | after |
|---|---|---|
| typing `bala` (4 keystrokes) | 688 ms | **293 ms**, one rebuild |
| clearing the box back to 857 | 1,347 ms | **103 ms** |

---

## 4. The run graph stopped running a BFS per candidate — fixed

`pick_amulet_and_starts` scores every game in the band as a possible Amulet, and
then every eligible game as a possible start. Both loops asked their question one
candidate at a time, and the question needed a whole-catalog BFS each.

| | before | after |
|---|---|---|
| `pick_amulet_and_starts`, graph warm | 764 ms | **29 ms** |
| `Overworld2` add_child, cold (median of 3) | 2,188 ms | **1,301 ms** |
| `Overworld2` add_child, warm | 442 ms | **175 ms** |
| BFS memo after one boot | 669 origins / 509,778 entries | **4 / 3,048** |

**The obvious inversion does not work, and this is the part worth keeping.** The
score only looks at nodes within `EARLY_LAYERS_FOR_SCORE` (3) hops of the
reference, so "one BFS per early node instead of one per candidate" looks like the
fix. Measured on the shipping catalog it is **1.29x**: this graph is small-world,
the ball within 3 hops is 184–415 games, and the band shell it would replace is
343–562. An hour of writing for nothing. Measure the two set sizes before
believing a swap like that.

**What works is not doing the traversals at all.** The condition the score counts
— `d_from[n] + d(n, A) == d_from[A]` — is exactly "n reaches A in the
shortest-path DAG rooted at the start", because every DAG edge steps the depth by
one, so any DAG path from n to A has length `d[A] - d[n]` and that is therefore
the true distance. Both directions hold, and the graph is undirected. So every
candidate's score falls out of **one sweep in BFS order**, carrying down each node
the set of early-layer ancestors that can reach it — capped at two, which is all
the score can read, so what a node carries never grows with the graph.

The start half is the mirror image (`dag_branch_scores_to`): hold the Amulet
still, and a node counted at layer j out of the start is an ancestor of that start
exactly j levels above it in the Amulet-rooted DAG. So that sweep carries
**relative** depths where the first carries absolute ones. It also removed a BFS
that was never needed at all — `bfs_distances(start)[amulet]` is just
`d_to_amulet[start]` on an undirected graph.

Both are equivalences argued rather than refactors, so `test_run_graph_scoring.gd`
checks each against the per-candidate function **over every reachable game**, and
checks the two sweeps against each other. That test is what lets the fast paths be
trusted; if it fails, they are wrong and the slow one is the answer.

**And the memo is bounded now** (`BFS_CACHE_MAX`, emptied wholesale over the cap,
the rule `DAG_CACHE_MAX` beside it already used). The sweeps took the growth away
on their own, but "small in practice" is not a bound and what made it grow was a
call site nobody had noticed.

---

## 5. Every screen is measured against its canvas — fixed

**The Constellations view laid out at 1291×720 in a 1280 canvas**, which put the
header's own `✕ Close` a pixel off the right edge.

**The first diagnosis was wrong, and the way it was wrong is the point.** It read
as the legend: that row grows with what is on the sky, and the catalog view draws
two chips the run view does not. The legend was made an `HFlowContainer` and the
page was **still 1291**. Measuring the rows' minimum widths directly named the
real culprit — the **filter bar**, at 1275, because it carries a Region dropdown
and an `OptionButton` is as wide as its widest item, which here are the full
display names of the baked sky's capitals. So the page's width was a fact about
which games happen to be hubs. Both rows are flows now; the legend change was
right for the wrong reason and is kept, since it is the row that grows next.

`test_screens_fit.gd` is the general guard: walk a screen, compare every visible
Control's global rect to the canvas, skip `ScrollContainer`s. It measures against
**`Settings.canvas_width`, not a literal 1280**, because `request_canvas_width`
lets a screen that needs room ask for it — a screen that asks is fitting, not
overflowing.

**It found a broken harness before it found a broken screen.** A headless GUT run
gives the root window **1280×1280**, so every screen laid itself out 560px taller
than it ships and the first run reported 560px of overflow on all fourteen — with
the one real finding buried in it. The file pins the window to `CANVAS_BASE` and
asserts that the pinning took, so that failure can only happen once.

Covered: MainMenu, the character picker, the custom-run screen, the manual, the
tier list, run history, settings, all eight Collection tabs, and the star chart in
both its views. All fit.

---

## 6. Still open

**FIXED: the Events tab (was 909 ms).** Re-measured headless before fixing: 473 ms
to open cold, 307 ms warm. The warm number was the tell, since sixteen cells should
not cost 300 ms twice. Bisected cell by cell, **225 ms of every 254 was
`_event_art`**. The art ships at up to 1616x1616 and is drawn at 80px (132 in
the detail pane). Freeing the previous tab's cells released the textures, and the
resource cache let them go, so every rebuild decoded all sixteen again.

It was hard to see because a driver that built the cells again **without freeing
the old ones first** measured 1.5 ms. The textures were still referenced, so
nothing reloaded. Measure the sequence the player causes (switch away, switch
back), not the function on its own.

Fixed in `Collection`: each picture is decoded **once a session**, shrunk to
`EVENT_ART_MAX` (264, twice the detail pane) and kept in a static cache, about
4 MB for all sixteen. The first visit loads the originals on a **thread**
(`ResourceLoader.load_threaded_request`), so the cells go up at once with empty
frames of the right size and each picture lands as it arrives.

**The first version of the fix froze for 663 ms in one frame**, the frame the
thread delivered, because the shrink was a single Lanczos pass from 1616px:
**571 ms** for the sixteen. Halving with `shrink_x2` (a box filter) to within 2x
and finishing bilinear is **51 ms** and reads the same at 80px.

| | before | after |
|---|---|---|
| open the tab, first visit (headless) | 473 ms | **53 ms** |
| open it again | 307 ms | **~40 ms** |
| worst frame while the art arrives | — | **18 ms** |
| open, real renderer (OpenGL, Xvfb) | 909 ms (the original report) | **~100 ms** |

**FIXED, MOSTLY: compiling `Overworld2.gd` was the biggest number in starting a
run.** Re-measured at **~1.4 s** cold (1,354–1,524 ms over four runs; the file
had grown from 5,825 to 7,084 lines since the ~1.05 s above was taken). And the
premise under this entry turned out to be wrong: the file's OWN compile is only
**~390 ms** (a copy compiled with its dependencies already loaded). The other
~1 s was the **49 scripts it compiles first**, because a class named anywhere in
a script, or a `preload`, is compiled before that script can be. Most of those
were screens a run may never open.

So the "superlinearity" this entry could not find was mostly not in the file. It
was the dependency graph. Listed with `ResourceLoader.has_cached` over every
script before and after a cold `load()`, which was the measurement that settled
it.

**What changed:**
- The page reaches its **on-demand screens by path** at the moment they open
  (`Overworld2.*_SCRIPT` consts, `load()` at the call). The Collection, Settings,
  the manual, the tier list, the history and run-over screens, the event and
  reward modals, the map window, and the two popups. The vars holding them are
  untyped.
- Three second-hand chains to the 2,800-line star chart: the route ladder's card
  art moved to `UITheme.card_art` (MapView forwards); the road strip's arrow
  moved out of `RunHistoryScreen` into `RouteArrow.gd`; and `PostCombatScreen`
  loads the tier list at the click.

| | before | after |
|---|---|---|
| cold `load("…/Overworld2.gd")` | ~1,435 ms | **~880 ms** (−39%) |
| scripts compiled with it | 49 | **33** |

The 33 left are the page's own first-frame pieces (board, offering, pack, loot,
shop, the post-game screen), which it needs to draw at all.

**Two findings, because they cost time.** (1) **`load("res://literal.gd")` is
lazy.** I assumed the analyzer resolved a literal path at compile time, wrote a
comment saying so, and measured it before shipping: 39 scripts either way. It is
`preload` and a class NAME that make a dependency eager. (2) **An experiment on a
copy of the page was contaminated by the page.** The copy still loaded the real
`Overworld2.gd`, because `GameChoiceModal` names the class for two constants, and
the real file pulled everything back in. The experiment had to run on the real
file (backed up) to mean anything.

`test/test_page_load.gd` guards the cause, since a cold compile cannot be timed
inside a GUT run: none of the page's first-frame files may name or preload an
on-demand screen, and every `*_SCRIPT` path must exist.

**A methodology note, because it cost an hour.** An earlier draft of this file
claimed wall-clock here swings 70%, on the evidence of "identical code measuring
1,194 ms and 2,019 ms". That was wrong and the fault was mine: the two drivers
timed different things — one called `instantiate()` *before* starting the clock
and the other inside it, so the second was carrying the ~1.05 s script compile
above and the first was not. Repeated properly, the same measurement lands within
about 7%. **When two runs of "the same thing" disagree by that much, suspect the
harness before the machine**: read what is inside the timed region first.

---


## 7. The test suite: where its 25 minutes went (19 Oct 2026)

**831 tests build the whole game page**, 579 of them in `test_overworld2`, and that
setup was ~918 ms a test before anything was tested: ~250 ms building the page's
UI, ~430 ms dealing a run (`RunGraph.pick_amulet_and_starts`), ~270 ms playing the
opening game out. Timed step by step from a temporary test inheriting the file's
own helpers, since a guess here had been wrong before.

**FIXED: dealing a run.** Nearly all of it was `route_slack`, asked once per
eligible start per Amulet tried, each ask a full BFS from the start (~900 games)
that also thrashed the 320-entry BFS cache. It walks the route corridor off the
Amulet's one distance map now (the map is undirected, so "on a shortest route" is
"reachable by steps that each come one closer"). Same answer on 20,412 pairs.
Dealing: 425 -> 194 ms. Page + opening: 1,086 -> 651 ms. Suite: ~25 -> 15.7 min.

**TRIED AND REVERTED: one page per test file.** `before_all` built the page and
each test restarted it with `start_run` (which `_reboot` already did). 64 of
`test_overworld2`'s 579 tests failed, and the file got SLOWER (10.5 min), so the
shared page carries state between tests that a fresh one never has — open windows,
a loot grid mid-layout — and seems to accumulate. Not worth chasing 64 leaks for a
saving that may not survive them. If it is tried again, start from the failures in
the loot-window, map and playback tests; they were most of the 64.

**What stays slow:** the ~250 ms page build and the ~270 ms opening game per test,
and `test_overworld2` alone being most of the suite. `tools/gut.sh <file> [name]`
runs one file or one test in seconds, which is what to use while working.

---

## 8. Load times (5 Nov 2026) — what was slow, and what now guards it

The owner: "things are a lot slower now in general" — at boot, on the main
menu, on the run map, opening screens and reporting a game. Nothing slow had
been WRITTEN; content had grown past what the code assumed. Measured with
temporary timers (the recipe below), headless for script work and under
`xvfb-run` for frames. Frame numbers are software rendering, so read them as
before/after on one machine, not as what a player sees.

| what | before | after | the fix |
|---|---|---|---|
| a `GameStats.changed` (a report fires **5**) | ~320 ms | ~19 ms | `RankRewards.batch`: one pass over songs and logo pieces per refresh, not one per game |
| boot to first frame | ~2.95 s | ~2.3 s | enemy/boss art by path (`GoalEnemyData.image`), songs in one file (then a `.tres`; columns in `data/songs.json` since 27 Nov) |
| main menu → run page | ~1.8 s | ~0.7 s | `MainMenu._warm_run_page` loads the page on a worker thread |
| first open of a run screen | +1.7 s of compile across them | ~0 | `Overworld2._warm_screens` compiles them on worker threads once the page is up |
| building headings and buttons | +65 ms / 900 controls | +25 ms | Rogue's font applied as a control enters, settled at the end of the frame |
| the radio: open / ★ (all 3,112 songs unlocked) | 19 s / 10 s | 0.4 s / 50 ms | rows a screenful at a time; a ★ rebuilds its own row |

**Boot, broken down** (headless, after the fixes): ~160 ms is the engine;
~770 ms compiling the 30 autoload scripts and what they preload; Data ~400 ms,
of which games (1,004 files) ~150–220 ms and songs (one file) ~200 ms. A built
copy exported with GDScript as binary tokens compiles faster than the editor
does; not measured here.

**The guard is a count, not a timer.** `tools/check_boot_load.py` (CI) counts
what `Data._ready` loads — files, KB of .tres, and pictures named as an
ExtResource, per source — against `tools/boot_budget.json` (recorded with a
quarter's headroom on files, a tenth on art, so ordinary uploads do not trip
it), and fails any content folder that newly embeds its art. Timings were too
noisy to fail a build on; every regression above was visible in these counts.
`--report` prints them; `--update` re-records the budget, in the same commit as
whatever moved it, with the reason in the message.

**Still open, measured:**
- ~~`items2.0` and `characters2.0` still embed their art~~ — **fixed 27 Nov
  2026**: both name their pictures by path (`ItemData.image_path`,
  `CharacterData.portrait_path` / `icon_path`, written so by `item_dsl.py` and
  `generate_character2_tres.py`) and load them on first read. Boot's eager art
  went from 3,412 KB to 153 KB, and a headless cold start from ~2,715 ms to
  ~2,430 ms.
- **Fixed 27 Nov 2026, two more off the boot:** the songs are columns in
  `data/songs.json`, not a `.tres` of 3,112 sub-resources (~190 ms → ~20 ms), and
  the developer panel is no longer an autoload (`DevTools` is a stub that loads
  `scripts/dev/DevPanel.gd` on the first backtick, ~170 ms of compiling saved).
- The `games` catalog grows with every upload (~0.2 ms a file). One combined
  file would halve it, at the cost of the per-file `grep` the tools and docs
  rely on; the budget will say when it starts to matter.
- ~~A report's five `GameStats.changed` each refresh Radio and TitleUnlocks~~
  — **fixed 27 Nov 2026**: Radio, TitleUnlocks and Cosmetics mark their unlocks
  dirty on the signal and refresh once at the end of the frame
  (`_queue_unlocks`); every read catches up first (`_flush_unlocks`), so code
  that asks on the line after the signal still sees what it earned. Five
  changes went from ~240 ms to ~56 ms of refreshing.
- ~~Art loaded on first read was kept for the rest of the session~~ — **fixed
  4 Dec 2026**: loading it lazily kept boot fast, but every resource then held
  its picture, and so did the three caches of pictures made from them (UITheme's
  smoothed / enlarged / shrunk copies, CosmeticCatalog's costumes, HatArt's
  hats). The play bot watched a session climb 12–18 MB a game with no ceiling
  but the whole art folder (~3.8 GB decoded). All of it is kept in
  `scripts/runtime/ArtCache.gd` now, under one byte budget (256 MB), dropping
  the coldest picture first; a dropped picture still on screen stays there, and
  the next read loads it again. The covers keep their own count budget
  (`GameData.COVER_BUDGET`, §3.1). Tests `test_art_cache.gd`.
- ~~A burst of state signals rebuilt the page once per signal~~ — **fixed 4 Dec
  2026**: one act (a blast, a coin payout with Dragon Fruit owned, a pack
  reshuffle, ten chests at once) could send a signal hundreds of times in a frame,
  and each answer rebuilt its part of the page — up to 100,000 nodes in a frame,
  which overflows Godot's message queue and crashes. Every repaint a signal asks
  for is once a frame now, the first at once and the rest owed to the frame's end
  (`_on_loop_changed`, `_on_inventory_changed`, `refresh_board`, `_once_a_frame`),
  the reward table takes its chests in one add, and the checklist owes one
  rebuild however many ask. Tests `test_page_repaints.gd`.
- **Measured 4 Dec 2026, the session's memory ceiling.** Eight bot runs back to
  back (seed 301): what is left after the two picture budgets stays flat at
  160–170 MB from run to run, so nothing outside them climbs. The budgets are the
  ceiling: ArtCache's 256 MB (mipmaps counted, `ArtCache.bytes_of`) and the
  covers' 256 covers, ~1.4 MB each decoded with mipmaps, ~350 MB. A long session
  tops out near 800 MB; lowering `GameData.COVER_BUDGET` is the cheap lever if
  that is ever too much. A held picture measured 1.34× its width × height × 4,
  which is what the mipmaps cost.
- **Fixed for the board, 4 Dec 2026: a Label carrying a symbol costs ~0.6–1.5 ms
  to build**, against ~0.05–0.08 ms for plain text: anything drawn through the
  Noto subsets (♥ ⚔ 🛡 ☠ ▲), whichever way the chain is set (host search off on
  the subsets, or no SystemFont at the end, measured the same). Used on its own,
  a subset is slower still (1–3 ms). It was most of what a crowded board cost.
  The cost is the Label SHAPING ITS OWN TEXT each time one is made, not the font:
  a self-drawn control building the same "♥3" measured ~0.07 ms. The board's
  badges are `BadgeText` now (`scripts/ui/BadgeText.gd`), which shapes each
  (text, font, size) once into a shared TextLine — board repaint on 33 bodies
  ~38 ms → ~14 ms under Xvfb, pixel-identical (CHANGELOG, 4 Dec). STILL OPEN
  where the same cost repeats: the checklist rows (a goal line with ⚔ or ♥ in it,
  one Label each, rebuilt when the board changes) — how much of picking a game
  on a crowded board they account for is not yet measured. They are wrapped prose rather than
  one-line badges, so BadgeText does not fit them as it is; measure before
  choosing between a cached-paragraph control and merging the symbols into
  `VT323-UI.ttf` (keeping the em grid the font section of CLAUDE.md asks for).
- The first open of the map and the Collection still builds ~300–500 ms of
  content (865 stars, covers) — content, not loading.
- **Fixed 5 Dec 2026, three freezes the bot found in a long run, each a loop
  inside a loop that content had grown into** (CHANGELOG, 5 Dec):
  - *Ultra Duplicator's copies* each went through `add_item` — the whole pack's
    bonuses re-added twice a copy. At 255 Duplicators and 3,226 items a pickup
    took 2.4–5 s. Now `GameState._add_copies` mints them in one pass, and the
    copies' pickups share one look at the pack (`_pack_memo`). Lunch 5,085 ms →
    57 ms; a plain item 2,396 → ~45 ms.
  - *9 Dec 2026, the memo left on.* It only covered the Duplicator's batch, and
    the next freeze came from outside it. One Fruit Juice on a pack of 3,321
    relics took 8–13 s: 258 Dragon Fruits each walked the pack four times for
    their +1 Max Health, and a Charged Penny sized up ~1,300 relics, each asking
    `overcharge_uses()` for its own walk of the pack. `_pack_memo` is now keyed
    on the inventory's hash (12 µs at 3,321) and always on, and it holds the pack
    it answered from, because an object hashes by its address and a replaced
    piece came back at the freed one's address 200 times out of 200. One Max
    Health gain went from 7.25 ms to 0.04 ms, a Penny from 930 to 500 ms, and the
    quaff to 2.6–3.2 s. What is left grows with the pack rather than with its
    square: `GameState._on_pack_changed` (30 ms at 3,321) for every relic a
    charge lands on, and the page's repaint (470 ms, once a frame).
  - *A change to the pack asked every piece whether its food was ready*, and each
    question laid the whole pack out once per passive row
    (`LootPassives.kill_progress` → `loot_index_at_slot`): 18 ms a piece, 0.9 s a
    change in a pack of 52 pieces in 20 bags. A 48 Hour Energy changed it 18 times
    — a 17 s freeze. The pack is laid out once a call now, and `_note_ready_foods`
    hands it in for every piece: 905 ms → 2.5 ms a change.
  - *A body's statuses ask every other body whether it is a Bolsterer*
    (`GameLoop2._bolster_auras`), so reading the board is O(n²): 14 ms a pass at
    92 bodies, and a repaint makes a dozen passes. The page's repaint, the board's
    paint and the checklist's builds hold the auras for their length
    (`hold_auras` / `release_auras`); the turn and every test still derive them
    fresh. A repaint at 92 bodies 269 ms → 129 ms; the 48 Hour Energy as a whole
    18 s → ~0.65 s.
- **Fixed 9 Dec 2026: the pack's layout was worked out from scratch every time
  anything asked.** `GameState.loot_layout()` walks every piece's footprint
  through its bag's frame: 6.5 ms for 103 pieces in 32 bags (the test bot's
  session P, seed 205008, run 9). The 5 Dec fix above handed it in for one
  caller. But the pack grid asks per cell (`loot_space` for each empty one,
  `kill_progress` and the hover card for each piece), and the hover card asks
  three more times inside (`_carried_slot`, `loot_index_at_slot`). One
  `LootGrid.rebuild()` took 7.7 s, and the page rebuilds it on every `_refresh`
  while the loot window is open. Measured on the save: the haul screen 8.9 s,
  `pick(0)` 33 s, a dash or a scramble 7.7 s. The bot's run got slower game by
  game as its pack grew, and it looked like a leak until it was timed. Now the
  layout is kept against `[loot_items, pack_bags].hash()` (~10 µs here), each
  caller gets a copy, and `kill_progress` without the rows reads only the
  piece's own anchor (`LootPassives._rows_at`) instead of `active()`, the whole
  pack's passives at ~4 ms. After: a rebuild 197 ms, the haul 0.84 s, `pick(0)`
  0.9 s, a dash 0.28 s. The rows of `active()` are NOT cached: they hold live
  references to the pieces, and a content hash cannot tell two equal pieces
  apart.
- **Fixed 9 Dec 2026: a Dash decoded every connected game's cover at once.**
  Slay the Spire has 176 connections, and the Dash panel lists them all. Each
  card read `cover_image`, ~8 ms of PNG decode on the main thread, so it took
  1.5–1.8 s (measured under Xvfb), Vampire Survivors (104) ~1 s and Isaac (89)
  0.6–0.9 s. Building the 176 cards themselves is 19 ms, and putting them in the
  tree 146 ms. The decode was the rest, and the 256-cover LRU doesn't hold a hub's
  list once other screens have walked the catalog. Above
  `LateCovers.SYNC` (12) cards, covers come off a loader thread, as in the
  Collection: opening it takes 0.2 s, and covers land in 0.5–1 s with no
  frame over ~145 ms. **Again on 29 Dec 2026**, on the Optimal Path that had
  replaced the cards: its rows and boxes read `cover_image` too, and `_unbend`
  built the whole map once per zoom it tried. `scripts/ui/LateCovers.gd` is the
  one loader both use, the zooms are tried on a map measured and not built
  (`RouteLadder.build`'s `measure`), and a click redraws the two rows it changes.
- **Fixed 9 Dec 2026: every Ultra Duplicator copy offered its loot on its own,
  and the drawn game crashed.** The test bot's session AB (seed 349002, run 3)
  took a Cauldron off the haul screen with 63 Duplicators held. The Cauldron and
  its 63 copies each offered 5 potions on `loot_offered`, and the haul screen,
  which is listening while it is open, rebuilt its whole growing table for each of
  the 64 offers. The pickup took 23.1 s headless. Drawn, it took 20.3 s with a
  5 s frame, then the engine's message queue ran out of room (Godot prints its
  `CALL` statistics) and the process died. `GameState._add_copies` now holds the
  copies' offers (`_holding_offers` / `_offers_held`) and sends them in one
  `loot_offered`, so the Cauldron makes 2 offers instead of 64. The same 369
  potions reach the table. The pickup now takes 0.83 s headless, or 1.3 s drawn
  with no frame over 1.5 s and no overflow.
  - *The same crash at 4,095 Duplicators, 10 Dec 2026* (session AU, seed
    565019): one offer now, but of 4,096 pills, and the table drew a cell for
    each, twice. The overflow dump was ~400,000 controls waiting on their first
    size and draw. The table draws `LootDropModal.MAX_OFFER_CELLS` (48) and says
    how many more wait; 192 pills on it are 587 nodes rather than 2,170.
- **Still open at 92 bodies** (the save from that run): the report checklist's
  rebuild — 301 rows built again whenever the play panel's signature moves (a
  weapon charged is enough). The board's paint is ~86 ms. Both are well under
  the bot's 2 s mark.
  - *Re-measured 5 Dec 2026*, the median of ten after two warm-ups, before and
    after alternately (single runs ranged 280–430 ms, so one of each says
    nothing): the build ~340 ms, the layout the next frame ~120–160 ms (not 400;
    that was one bad sample).
  - *Quick wins taken, 5 Dec 2026, ~10% off the build* (342 → 305 ms median,
    299 → 264 ms best): the tick box and the finish flag were drawn into a fresh
    Image for every row (`_round_box`, 0.58 ms a row); `UITheme.check_icon` and
    `finish_flag` keep one texture per look now. And ~460 status hover cards
    were composed per build, most of them the same Burn or Poison on body after
    body; `ReportChecklist._status_card` keeps them for one build. Less than the
    15–25% hoped for, because neither was where most of the time goes.
  - *Where the rest goes:* **nodes**. 301 rows are ~2,900 nodes, and about half
    the build is each node entering the tree, which taking the list out of the
    tree while it builds does not save (putting it back costs the same).
    Per row: `goal_text_for` 0.11 ms, `_buff_strip` 0.22, `verify_row` 0.44,
    `_add_row` ~0.26. So the lever is FEWER ROWS, and there is an obvious one:
    **196 of the 301 rows are clause rows, and most are the same clause under
    every body** — "you must be playing on a harder difficulty than normal" ×92,
    "in a run where you beat a boss without getting hit" ×73, "you must beat a
    boss without getting hit" ×19, "you must do it within an hour of starting the
    game" ×12 (`_add_clause_rows`, 123 ms of the build). Saying a clause every
    body shares once would take ~190 rows off. That changes what the list SHOWS,
    so it waits for the owner. Incremental rows (keep the rows whose body did
    not change) is the other fix, and the larger one.
- **Fixed 10 Dec 2026: a loop per unit of something Sacred Bark multiplies.**
  The owner keeps Bark's doubling (9 Dec 2026: "once I add more items, getting
  the same item multiple times will be more rare"). So a rule that does one thing
  per unit has to stop when the units stop mattering, or do them in one step;
  it can't be capped. The test bot's session AH (seed 409003, 22 Barks, so
  ×4,194,304) found two:
  - *Luck*: 8.4 million of it looped every roll ~4 million times (8.4 s for one
    rarity roll). Past `Stats.MAX_LOOPED_REROLLS` (256) the best of the rerolls
    is drawn from its closed form.
  - *48 Hour Energy*: 12.6 million single charges. `PillSystem._charge` stops
    once every thing in the pool has refused one.

  **Still open, by the owner's choice (9 Dec 2026):**
  - a Create Monster (or a Wand of Create Monster) spawns `count` bodies one by
    one (`ScrollSystem._spawn_enemy`, `WandSystem._zap_spawn`).

  A food in a 48 Hour Energy's pool is the second: it counts every charge and
  pays every N, so millions of charges are millions of payouts. Each of these
  freezes in proportion to the multiplier, and the bot will find them when a run
  multiplies one.
- **Fixed 10 Dec 2026 (in part): a counted goal's `+` on a 100-body board.** The
  bot's session BF (Batsaac, Fracture 6, seed 697001, run 2: an ordinary pack,
  100 bodies on a 12x12 board) filed Skeletal Bastion's presses as 2.3 s frames.
  Rebuilt in a test with 100 bodies and timed:

  | one press of `+` | before | after |
  |---|---|---|
  | the page's repaint, at once (`_refresh`: board 93 ms, checklist 206 ms) | ~320 ms | ~320 ms |
  | the checklist rebuilt again, deferred (`_rebuild_soon`) | ~206 ms | **0** |
  | the frame after (freeing and laying out ~200 rows) | ~250 ms | ~250 ms |

  The second rebuild is gone (`ReportChecklist._rebuild_if_behind`). STILL OPEN:
  a tally step moves one number and the page repaints the whole board and
  rebuilds every row for it. Repainting the one row and the one body would make
  a press cheap; the checklist is built as a whole today, so that is a change to
  how it is built rather than a guard.

- **Fixed 10 Dec 2026: one Pain on a 3,600-relic run took 10.5 s a Health.**
  The bot's session BD (Retro Bat, seed 673019, run 20: 139 Piggy Banks, 196
  Fanny Packs, 108 Dragon Fruits, 8 Habits, 60 bodies on a 111x45 board) froze
  for 20 s playing a Question Mark Card. Using it was an action, the pack's Pain
  (and a Blueprint's copy of it) took 1 Health each, and 343 relics answer
  `health_lost`. Profiled with every function on the chain timed:

  | where one Health went | calls | before | after |
  |---|---|---|---|
  | Fanny Packs' drops: the kind roll (`roll_loot_kind`) | 173 | 4.8 s | ~0 |
  | …finding a free square (`random_free_cell`, `grid_rows` once a column) | 196 | 0.7 s | 0.3 s |
  | Piggy Banks' Gold → Dragon Fruits' +1 Max Health | 15,228 | 2.1 s | 2.1 s |
  | the page repainting, once a frame | — | ~1.8 s | ~1.8 s |
  | one Health lost, all of it | 1 | 10.5–10.7 s | **4.7–4.9 s** |

  The kind roll asked each of the eight kinds' weight twice, and each ask walked
  the pack for Smelters: sixteen walks a drop. The eight weights are kept in the
  pack memo now (`GameState._loot_kind_weights`). The board's height was re-read
  on every column of every whole-board scan, and is read once a scan in all
  eight of them. Health, Max Health, Gold, the pack and the drops' squares come
  out the same; which kinds dropped varies from run to run in both versions,
  from a roll this probe does not seed.

  STILL OPEN: the Dragon Fruits are the rule (139 Gold payouts, each answered by
  108 Fruits), at ~0.12 ms a Fruit. About half of that is the pack memo's check
  that the pack has not moved: an `inventory.hash()` (12.5 µs at 4,485 relics)
  four times a Fruit (`stat_gain_bonus_for`, `scales_with`,
  `_sync_conditional_statuses` twice). A counter bumped on every change to
  `inventory` would make the check free, but the code and the tests write
  `GameState.inventory` directly, and a write that skipped the counter would
  serve a stale answer, so it was not done here. On the same run a Full Health
  pill (with its echoes) still took 17–21 s and the frame after it 6–8 s, after
  this fix: 715 Gold payouts, so 77,220 Fruits.

- **Fixed 10 Dec 2026: a game pick on a 13,015-relic run took 59–75 s.** The
  bot's session AY (Retro Bat, Fracture 5, seed 613003: 1,044 Brimstone Bombs,
  515 Landmines, 523 Books of Revelations, 33 bodies on an 81x9 board) froze
  picking Balatro. Timed step by step with the page up:

  | step of the pick | before | after |
  |---|---|---|
  | the second bodies walking on (`_spawn_second_body` x2) | 33.8–56 s | **1.5 s** |
  | `game_selected` (four Fortune Necklaces) | 5.6–6.4 s | 6.0 s |
  | the whole pick | 59–75 s | **12.8 s** |

  One body found no room and shoved another onto a mine. The mine's Brimstone
  blast laid fire down its whole row and column, every mine that fire caught
  went off in turn (217 of them), and the board said `loop_changed` 1,889 times.
  Two things ran per square or per notice, and each read the whole pack:
  - *The board's size* is read from the pack (`GameState._grid_item_counts`), and
    a read hashes the inventory (38 µs at 13,015 relics). Fire laid on a square
    asked every body where it stood (`_fire_tile_on_standing` → `entry_cells`),
    seven size reads a body. Now `grid_cols` makes one pack read, not two;
    `entry_cells` reads each size once; the fire reads the size once a square,
    and again only after something burned (an effect is the only thing that can
    change the pack). The shove planner reads it once a plan (60–77 → 2–4 ms).
    Without the page, four spawns on AY's save: 15.9 s → 1.1 s, with the board,
    tiles, Health, Gold and pack identical after.
  - *The deal chip* repaints on every `loop_changed`, and each paint summed the
    relics' `deal_chance` three times over the whole pack (19 ms a paint). The
    sum is a pack-memo question now (`GameState.held_stat_bonus`): 0.3 ms.

  STILL OPEN: the 6 s of `game_selected` is the rule. Each Fortune Necklace's
  +1 Gold fires 614 Dragon Fruits (+1 Max Health each, 0.24 ms a Fruit), and the
  first Gold of the pick also repaints the page. And a repaint is 2.3 s on this
  save (`_refresh_items`: 2,262 tiles in the relic strip, a tile per usable
  relic), so the pick has two of those and the frame after it four more seconds.
  Rebuilding the strip only when the pack moves would be the next step.

  Also measured and left open, session AX (Fracture 7, seed 601013, run 14:
  1,303 relics): *take the payout* froze for 20 s. Taking a payout of 44 pieces
  took 3.2 s and 88 took 5.3 s on its save, about 70 ms a take with no single
  listener large (`_on_pack_changed` 3.4 ms, the deal chip 1.2 ms, the page's
  repaint once a frame). The payout that froze must have been several hundred
  pieces; the save does not hold it.
- **Fixed 10 Dec 2026: a Calling Bell and 128 Mine-r Constructions in a
  900-relic run.** The bot's session AR (Fracture 0, seed 529008: 530 relics,
  127 of them Ultra Duplicators, 167 pieces of loot in 45 bags, a Link Cable)
  froze for 20 s taking from a chest. Every relic on AR's save, taken one at a
  time, found four slow pickups. With the run's hooks connected, as in a game:
  Calling Bell 29–31 s, Mine-r Construction 2.6 s, Philosopher's Stone and
  Runic Dome ~0.46 s. A bell's 127 copies each place a curse and hand over three
  relics (510 more), and growing the board by 128 seated three waiting bodies.
  Seven fixes, all the same answer computed less often:
  - *The pack's share* (`GameState._on_pack_changed`): the pack's statuses and
    the ready-food check are skipped when the pieces, bags, smelted pieces and
    Link Cable hash as they did last time, and the records they keep are the
    same objects. A relic moves neither. 42 ms a relic on AR's pack.
  - *`LootPassives.active()`* is kept against the same hash and the pieces'
    identity (a load swaps every piece for an equal one). The stat recompute,
    the statuses and the food check each asked it; 1.3 ms a time.
  - *Each piece's food* (`LootPassives._pack_foods`): under Link Cable every
    piece is beside every other, so each food asked each piece what food it was.
    37 ms → 2.5 ms for the ready-food check, with its rows found per piece in one
    pass (`GameState._rows_by_piece`).
  - *Link Cable's flag* (`_any_item_flag`) is a pack-memo question: 20 µs a time
    walking 530 relics with `get`, asked once a piece by every neighbour rule.
  - *A one-cell piece's cells* (`piece_slots`) are its anchor, answered before
    the walk that finds its bag: laying out the pack 8.7 ms → 1.2 ms.
  - *The recompute* walks its sources once (cap, bonuses, scaling) and its
    switches once, not six times.
  - *The board's size* is read once a question (`GameLoop2.footprint_at`,
    `occupancy`, `path_blockers`), not four times a cell (each a hash of the
    pack), and lane scoring works out who stands where once
    (`_spawn_rows`, `_queue_lane`). Seating three bodies on a 151x137 board:
    2,987 → 98 ms.

  | AR's save, hooks connected | before | after |
  |---|---|---|
  | Calling Bell | 29–31 s | **4.8–5.8 s** |
  | Mine-r Construction | 2.6 s | **0.11 s** |
  | Philosopher's Stone, Runic Dome | ~0.46 s | **~0.06 s** |

  The game's state after each of the four (and a Lucky Hat) was compared field
  by field, before against after: the same relics, pack, bags, statuses, stats,
  Max Health, Health, Gold, board and bodies. STILL OPEN: the bell's 5 s is 640
  relics each recomputing a pack of up to 1,400 (2–3 ms a time, twice a relic:
  `add_item` and `inventory_changed`) plus 250 real changes of the pack. Both
  are the rule as written; batching them needs a hook-by-hook check that no
  effect in the chain reads the stats in between.

  **Measured again at 511 Duplicators (session AS, seed 541006).** A bell there
  is 1,537 single pickups into a pack growing from 1,521 relics to 5,102, and it
  froze for 38 s. Each step of `add_item`, timed over those pickups:

  | step | time |
  |---|---|
  | `_recompute_item_bonuses` in `add_item` | 13.0 s |
  | `inventory_changed` (its listener recomputes again) | 15.9 s |
  | the relics' own pickup effects | 2.7 s |
  | minting the copies | 0.45 s |
  | everything else in `add_item` | < 0.1 s |
  | outside `add_item` (512 curses placed, the rolls) | ~5.5 s |

  Half of each recompute was `_note_item_switches` walking the whole pack a
  second time; the first walk now picks out the few relics it needs (a
  recompute of 5,102 relics: 9.0 → 5.4 ms). The bell is 26–27 s after it, and
  still a freeze. The rest is the shape of the rule, and two ways on:
  - *Skip the listener's recompute while the copies are made* (`_on_pack_changed`
    when `_duplicating`): measured at 39 → 24.5 s on its own, before the walk was
    halved. Exact only if nothing between a pickup's own recompute and the next
    pickup's reads what the second recompute would have changed, which is the
    hook-by-hook check above.
  - *Batch the relics the copies hand over*, as the copies themselves were on 5
    Dec (mint all, recompute once, then each one's statuses and pickup effects in
    order). This is the asymptotic answer, but it moves each granted relic's
    pickup effects after every copy's rather than between them, which reorders
    the dice and lets Max Health land before healing. The owner agreed to that
    for the copies themselves. **For the grants they said no (11 Dec 2026)**:
    the relics a Calling Bell or a shop purchase hands out stay one at a time,
    in order, and this way is closed. Only the first way above is still open.
- **Fixed 10 Dec 2026: Gold and the hooks in a 2,000-relic pack.** The bot's
  session AS (Batsaac, Fracture 1, seed 541006: 1,521 relics, 511 Ultra
  Duplicators, 2 Paddings) took an Old Coin: 512 copies, each +6 Gold. Each
  `set_gold` re-added the whole pack (`_recompute_item_bonuses`, 6 ms headless,
  16 ms with the page's listeners), and each `gold_gained` walked all 2,000
  relics for the few with that trigger. Now a move of Gold reruns the scaling
  pass alone (`_rescale_item_bonuses`, off the flat pass the last full
  recompute kept), and a hook walks only the relics that answer it
  (`_items_answering`, in the pack memo). 2,537 → 46 ms headless; 5,293 →
  646 ms with the page; under Xvfb 3,168 → 1,205 ms before the hook index.
  What was left with the page was `LootPassives.active()`, rebuilt for every
  hook (`fire_run_item_triggers`), and the triggers' own effects; `active()` is
  kept until the pack changes since the entry below.
- **Fixed 10 Dec 2026: Potion of Raise Level under Sacred Bark** (the third of
  the list above). The bot's session AP (Zagreus, seed 505004, 15 Barks, so
  ×32,768) drank three, and the first froze for over 20 s while the process
  grew from 2.4 to 7.8 GB. Each level ran `Achievements.check()` (0.24 ms, most
  of a level's 0.27 ms), two toasts, a `chest_granted` signal and a log line.
  Past `GameState.MAX_LOOPED_LEVELS` (16) the levels are now paid in one step
  (`GameState.grant_level_ups`): the counter moves once, achievements are
  checked once at the level reached, one toast, one `stats_changed`, the chests
  banked in one grant, the loot offered in one go. Gold is still paid a level at
  a time, because each gain is an event (Dragon Fruit). One quaff on AP's save:
  8,545 ms → 3 ms headless; rendered under Xvfb, quaff plus 30 frames 12.0 s →
  3.4 s, and the 1.3 s left is the potion screen's first frame, the same as at
  ×1. The 5 GB the bot saw did not reproduce outside it (peak ~1 GB either
  way). STILL OPEN: a character whose level pays LOOT (Rodney, the Erratic Deck)
  still rolls one piece a level onto the haul table, so 32,768 levels are
  32,768 pieces to lay out. That is the rule, and it is the haul table's size
  that would need work.
- **Fixed 10 Dec 2026: Warped Tongs' upgrades each said the pack changed.** The
  measurement below was left open on 9 Dec. The next day the bot's session AF
  (Batsaac, Fracture 1, seed 385006) took Rummage, which gives a Warped Tongs,
  three times while holding 511 Ultra Duplicators. With 1,414 Tongs and 3,199
  relics, picking a game took 27.4 s: ~16 ms of `inventory_changed` listeners a
  Tongs. An upgrade made inside a trigger chain now owes the signal, and the
  outermost `fire_run_item_triggers` sends it once when it finishes
  (`GameState.note_pack_upgraded`). On AF's save the pick takes 1.1 s; on AB's it
  loses the 0.17 s worked out below. The check the note called for: no hook later
  in the chain reads what the listeners work out. A Tongs rolls from the pieces
  themselves, and `LootPassives.active()` is read fresh.
- **Measured 9 Dec 2026: picking a game on a 1,404-item run takes ~1.1 s.** The
  save is the test bot's session AB, seed 349002, run 3 (63 Ultra Duplicators,
  36 bodies, 18 pieces of loot). Measured headless with four bot sessions
  loading the machine, so read the numbers as relative. Breakdown:
  - `_begin_game` ~0.8 s:
    - `TriggerBus.game_selected` 0.4–0.54 s;
    - `_commit_board` 0.18 s.
  - `_populate_play_panel` 0.14 s.
  - `_refresh` 0.17 s.

  Most of `game_selected` is 32 Warped Tongs. Each one upgrades a piece and sends
  its own `inventory_changed`, and the listeners on that signal take ~5 ms a
  send at this size: `_on_pack_changed` 3 ms, the hunger chip 1.5 ms, the deal
  chip 0.7 ms. Walking the 1,404 items for triggers is nearly free. Holding
  `inventory_changed` until the outermost `fire_run_item_triggers` finishes
  would save ~0.17 s. It is not done yet: a later trigger in the same chain could
  read what `_on_pack_changed` sets (the foods that have become ready), so it
  needs checking hook by hook first. The bot's 2–3 s frames on this run were
  these numbers inflated by the machine's load.
- **Fixed 11 Dec 2026: a board of 382 bodies built 961 checklist rows.** The
  bot's session VK (Batsaac, Fracture 1, everything, seed 997000, run 2) reached
  game 29 with 382 bodies on an 18×11 board (127 Cosmivores, 117 Gatekeepers,
  112 Stem Cats) and 303 relics, and filed a slow frame on nearly every action
  that touches the board. Every one of the 382 carried statuses (Strength 1 and
  Stun 74 on all of them, Burn on 119), and `ReportChecklist.groupable` kept a
  statused body on a row of its own, so the list was 961 rows at ~0.9 ms each.
  The owner chose the first of the two ways on: **bodies with identical
  statuses share a row too, and a tick on a group's row asks which body on the
  board** (the Old Beggar's pick). `group_key` now holds everything a body's
  rows are read off — each status at its stacks and on its clock, and whatever
  has been ticked against it — so two bodies with the same key draw the same
  rows word for word; a tick splits the body it was for off onto rows of its
  own. Each body keeps its own box, hidden and OFF the scene tree
  (`_group_boxes`: a CheckBox costs ~0.17 ms to enter the tree and ~0.03 ms not
  to, which was 95 ms of the first cut for 569 boxes nobody sees). On VK's
  autosave, the same probe before and after:

  | | before | after |
  |---|---|---|
  | checklist rows | 961 | **202** (64 groups) |
  | `_populate_play_panel` | 887 ms | **325 ms** |
  | the frame after it (layout) | 646 ms | **212 ms** |

  What is left is 202 real rows and `group_key` itself (~45 ms for 382 bodies,
  most of it `goal_text_for`). `_repaint_for_pack` (333 ms), `_refresh`
  (273 ms) and `_board.refresh()` (201 ms) were not touched by this and stay
  as measured.

---

## The dead-code scan

Three functions were found unreferenced and deleted (`GameLoop2._pull_from_stack`,
`Collection._item_rarity_color`, `Collection._all_enemies`). The scan that found
them is worth re-running after any large change — a private function whose name
appears exactly once in its own file and nowhere else in `scripts/` or `test/`.
It caught a fourth last time that a refactor had just orphaned. A heuristic, not
a proof: Godot's virtuals (`_ready`, `_draw`, …) fall out only because they also
appear in other files, and a name reached through `call()` would be a false
positive — so read what it prints before deleting. It is clean as of this
commit:

```bash
for f in $(git ls-files '*.gd' | grep -v addons/); do
  grep -oP '^func \K_\w+' "$f" | while read -r fn; do
    [ "$(grep -c "\b$fn\b" "$f")" -eq 1 ] \
      && ! grep -rqF "$fn" --include='*.gd' scripts test --exclude="$(basename "$f")" \
      && echo "$f: $fn"
  done
done
```

---

## How to measure any of this

`.claude/skills/verify/` is the recipe: a temporary `test/_verify_driver.gd` +
`.tscn`, run headless (or under `xvfb-run` if you need frames), printing
`Time.get_ticks_usec()` deltas. Delete both files before committing. The atlas
numbers in the CHANGELOG were taken that way — 10 passes over the whole sky,
divided out — and that is enough resolution for everything here.
